module main

import crypto.sha256
import db.sqlite
import encoding.binary
import json2
import math
import os
import rand
import time
import vmarkdown

// Covers the passage splitter, document prompt, and vector representation.
const index_version = '1'
const index_metadata_query = 'SELECT version, root, model, dimensions FROM metadata WHERE id = 1'

struct SyncResult {
mut:
	updated_files   int
	unchanged_files int
	removed_files   int
	new_vectors     int
	reused_vectors  int
}

struct SearchHit {
	path   string
	digest string
	start  int
	end    int
	line   int
	column int
	score  f64
	text   string
}

fn document_prompt(chunk Passage) string {
	title := if chunk.heading == '' { 'none' } else { chunk.heading }
	return 'title: ${title} | text: ${chunk.text}'
}

fn create_index_schema(db &sqlite.DB) ! {
	for statement in [
		'CREATE TABLE IF NOT EXISTS metadata (id INTEGER PRIMARY KEY CHECK (id = 1), version TEXT NOT NULL, root TEXT NOT NULL, model TEXT NOT NULL, dimensions INTEGER NOT NULL)',
		'CREATE TABLE IF NOT EXISTS documents (path TEXT PRIMARY KEY NOT NULL, digest TEXT NOT NULL)',
		'CREATE TABLE IF NOT EXISTS vectors (key TEXT PRIMARY KEY NOT NULL, data BLOB NOT NULL)',
		'CREATE TABLE IF NOT EXISTS passages (id INTEGER PRIMARY KEY, path TEXT NOT NULL REFERENCES documents(path) ON DELETE CASCADE, start INTEGER NOT NULL, end INTEGER NOT NULL, line INTEGER NOT NULL, col INTEGER NOT NULL, vector_key TEXT NOT NULL REFERENCES vectors(key))',
		'CREATE INDEX IF NOT EXISTS passages_path ON passages(path)',
		'CREATE INDEX IF NOT EXISTS passages_vector ON passages(vector_key)',
	] {
		db.exec(statement)!
	}
}

fn check_index_metadata(db &sqlite.DB, dims int, model string, root string, initialize bool) ! {
	expected := [index_version, root, model, dims.str()]
	rows := db.exec(index_metadata_query)!
	if rows.len == 0 && initialize {
		db.exec_param_many('INSERT INTO metadata VALUES (1, ?, ?, ?, ?)', expected)!
		return
	}
	if rows.len != 1 || rows[0].vals != expected {
		return index_metadata_error()
	}
}

fn index_metadata_error() IError {
	return error('index version, workspace, or model differs. Use a new SQLite index file')
}

fn store_vector(db &sqlite.DB, key string, vector []f32) ! {
	mut bytes := []u8{len: vector.len * 4}
	for i, value in vector {
		binary.little_endian_put_u32_at(mut bytes, math.f32_bits(value), i * 4)
	}
	// sqlite.Params binds strings. The generated hexadecimal literal stores
	// the Float32 bytes as a BLOB without a text conversion in SQLite.
	db.exec_param("INSERT INTO vectors VALUES (?, X'${bytes.hex()}')", key)!
}

struct IndexProgress {
	phase     string
	completed int
	total     int = -1
	file      string
	segments  int
	embedded  int
}

fn report_index_progress(path string, progress IndexProgress) {
	if path != '' {
		os.write_file(path, json2.encode(progress)) or {}
	}
}

// Import the previous path-keyed cache only when SQLite confirms its identity.
fn reuse_legacy_index(path string, root string, model string, dims int) {
	if os.exists(path) { return }
	directory := os.dir(path)
	for name in os.ls(directory) or { return } {
		if !name.ends_with('.sqlite') { continue }
		candidate := os.join_path(directory, name)
		if os.is_link(candidate) || !os.is_file(candidate) { continue }
		mut db := sqlite.connect(candidate) or { continue }
		db.busy_timeout(250)
		check_index_metadata(&db, dims, model, root, false) or {
			db.close() or {}
			continue
		}
		temporary := path + '.' + rand.uuid_v4()
		if _ := db.exec_param('VACUUM INTO ?', temporary) {
			os.link(temporary, path) or {}
		}
		os.rm(temporary) or {}
		db.close() or {}
		if os.is_file(path) { return }
	}
}

fn index_owner_exited(owner_pid int) bool {
	return owner_pid > 1 && os.getppid() != owner_pid
}

fn sync_index(engine voidptr, dims int, model string, root string, path string, progress_path string, owner_pid int) !SyncResult {
	mut db := sqlite.connect(path)!
	mut writing := false
	defer {
		if writing {
			db.exec('ROLLBACK') or {}
		}
		db.close() or {}
	}
	db.busy_timeout(5000)
	db.exec('PRAGMA foreign_keys = ON')!
	db.exec('BEGIN IMMEDIATE')!
	writing = true
	create_index_schema(&db)!
	check_index_metadata(&db, dims, model, root, true)!
	db.exec('COMMIT')!
	writing = false
	mut stats := SyncResult{}
	files := vmarkdown.semantic_workspace_files(root)!
	mut indexed := map[string]bool{}
	for i, file in files {
		if index_owner_exited(owner_pid) {
			return error('indexing interrupted because Desktop exited')
		}
		report_index_progress(progress_path, IndexProgress{ phase: 'indexing', completed: i, total: files.len, file: os.file_name(file) })
		// Recheck the file and its indexed digest under the write lock, since
		// a previous helper or another process may have committed it already.
		db.exec('BEGIN IMMEDIATE')!
		writing = true
		if !os.is_file(file) || os.real_path(file) != file {
			db.exec('COMMIT')!
			writing = false
			continue
		}
		source := vmarkdown.read_markdown_file(file)!.text
		digest := sha256.hexhash(source)
		unchanged := db.exec_param2('SELECT 1 FROM documents WHERE path = ? AND digest = ?', file, digest)!
		if unchanged.len > 0 {
			db.exec('COMMIT')!
			writing = false
			indexed[file] = true
			stats.unchanged_files++
			continue
		}
		chunks := passages(source)!
		db.exec_param('DELETE FROM documents WHERE path = ?', file)!
		db.exec_param2('INSERT INTO documents VALUES (?, ?)', file, digest)!
		mut timer := time.new_stopwatch()
		for j, chunk in chunks {
			if index_owner_exited(owner_pid) {
				return error('indexing interrupted because Desktop exited')
			}
			if progress_path != '' && (j == 0 || timer.elapsed() >= 150 * time.millisecond) {
				report_index_progress(progress_path, IndexProgress{'indexing', i, files.len, os.file_name(file), chunks.len, j})
				timer.restart()
			}
			input := document_prompt(chunk)
			key := sha256.hexhash(input)
			existing := db.exec_param('SELECT 1 FROM vectors WHERE key = ?', key)!
			if existing.len == 0 {
				store_vector(&db, key, embed(engine, dims, input)!)!
				stats.new_vectors++
			} else {
				stats.reused_vectors++
			}
			db.exec_param_many('INSERT INTO passages (path, start, end, line, col, vector_key) VALUES (?, ?, ?, ?, ?, ?)',
				[file, chunk.start.str(), chunk.end.str(), chunk.line.str(), chunk.column.str(),
					key])!
		}
		// The digest becomes a resume checkpoint only when every passage and
		// its vectors have been committed with it.
		db.exec('COMMIT')!
		writing = false
		indexed[file] = true
		stats.updated_files++
	}
	report_index_progress(progress_path, IndexProgress{ phase: 'committing', completed: files.len, total: files.len })
	db.exec('BEGIN IMMEDIATE')!
	writing = true
	for row in db.exec('SELECT path FROM documents')! {
		file := row.vals[0]
		// Keep paths added after our scan, including a concurrent helper's
		// newly indexed files. The next sync will check their digests.
		if indexed[file] || (os.is_file(file) && os.real_path(file) == file) {
			continue
		}
		db.exec_param('DELETE FROM documents WHERE path = ?', file)!
		stats.removed_files++
	}
	// Keep vectors available until all new paths have been indexed, so a
	// renamed document can reuse its original embeddings across checkpoints.
	db.exec('DELETE FROM vectors WHERE NOT EXISTS (SELECT 1 FROM passages WHERE vector_key = vectors.key)')!
	db.exec('COMMIT')!
	writing = false
	report_index_progress(progress_path, IndexProgress{ phase: 'ready', completed: files.len, total: files.len })
	return stats
}

fn vector_score(bytes []u8, query []f32) !f64 {
	if bytes.len != query.len * 4 {
		return error('stored vector has the wrong dimensions')
	}
	mut score := 0.0
	for i, weight in query {
		value := math.f32_from_bits(binary.little_endian_u32_at(bytes, i * 4))
		score += f64(weight) * value
	}
	return score
}

fn indexed_source(root string, file string, digest string) string {
	prefix := root.trim_right(os.path_separator) + os.path_separator
	if !file.starts_with(prefix) || os.real_path(file) != file || !os.is_file(file) {
		return ''
	}
	source := vmarkdown.read_markdown_file(file) or { return '' }
	return if sha256.hexhash(source.text) == digest { source.text } else { '' }
}
