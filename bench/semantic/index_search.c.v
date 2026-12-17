module main

import os

fn C.sqlite3_exec(&C.sqlite3, &char, voidptr, voidptr, voidptr) int
fn C.sqlite3_column_blob(&C.sqlite3_stmt, int) voidptr

fn index_read_error(db &C.sqlite3) IError {
	return error(unsafe { cstring_to_vstring(C.sqlite3_errmsg(db)) })
}

fn prepare_index_read(db &C.sqlite3, statement string) !&C.sqlite3_stmt {
	mut stmt := &C.sqlite3_stmt(unsafe { nil })
	if C.sqlite3_prepare_v2(db, &char(statement.str), statement.len, &stmt, unsafe { nil }) != C.SQLITE_OK {
		return index_read_error(db)
	}
	return stmt
}

// The returned string borrows the SQLite row and must be copied to keep it
// after stepping or finalizing the statement.
@[unsafe]
fn index_column_text(stmt &C.sqlite3_stmt, column int) string {
	value := C.sqlite3_column_text(stmt, column)
	return if value == unsafe { nil } { '' } else { unsafe { (&char(value)).vstring() } }
}

fn check_search_metadata(db &C.sqlite3, dims int, model string, root string) ! {
	stmt := prepare_index_read(db, index_metadata_query)!
	defer { C.sqlite3_finalize(stmt) }
	code := C.sqlite3_step(stmt)
	if code == C.SQLITE_DONE {
		return index_metadata_error()
	}
	if code != C.SQLITE_ROW {
		return index_read_error(db)
	}
	values := unsafe {
		[index_column_text(stmt, 0), index_column_text(stmt, 1), index_column_text(stmt, 2),
			index_column_text(stmt, 3)]
	}
	if values != [index_version, root, model, dims.str()] {
		return index_metadata_error()
	}
}

fn search_index(engine voidptr, dims int, model string, root string, path string, query string, limit int) ![]SearchHit {
	if query.trim_space() == '' {
		return error('search query is empty')
	}
	if !os.is_file(path) {
		return error('SQLite index does not exist. Run --sync first')
	}
	mut db := &C.sqlite3(unsafe { nil })
	code := C.sqlite3_open_v2(&char(path.str), &db, C.SQLITE_OPEN_READONLY, unsafe { nil })
	defer {
		if db != unsafe { nil } {
			C.sqlite3_close(db)
		}
	}
	if code != C.SQLITE_OK || C.sqlite3_busy_timeout(db, 5000) != C.SQLITE_OK
		|| C.sqlite3_exec(db, c'BEGIN', unsafe { nil }, unsafe { nil }, unsafe { nil }) != C.SQLITE_OK {
		return index_read_error(db)
	}
	check_search_metadata(db, dims, model, root)!
	vector := embed(engine, dims, 'task: search result | query: ${query}')!
	stmt := prepare_index_read(db, 'SELECT p.path, d.digest, p.start, p.end, p.line, p.col, v.data
		FROM passages p JOIN documents d ON p.path = d.path JOIN vectors v ON p.vector_key = v.key
		ORDER BY p.id')!
	defer { C.sqlite3_finalize(stmt) }
	mut results := []SearchHit{cap: limit + 1}
	mut current_path := ''
	mut digest := ''
	mut source := ''
	for {
		step := C.sqlite3_step(stmt)
		if step == C.SQLITE_DONE {
			break
		}
		if step != C.SQLITE_ROW {
			return index_read_error(db)
		}
		file := unsafe { index_column_text(stmt, 0) }
		if file != current_path {
			current_path = file.clone()
			digest = unsafe { index_column_text(stmt, 1).clone() }
			source = indexed_source(root, current_path, digest)
		}
		start := int(C.sqlite3_column_int64(stmt, 2))
		end := int(C.sqlite3_column_int64(stmt, 3))
		if start < 0 || start >= end || end > source.len {
			continue
		}
		blob := C.sqlite3_column_blob(stmt, 6)
		length := C.sqlite3_column_bytes(stmt, 6)
		score := vector_score(unsafe { blob.vbytes(length) }, vector)!
		if results.len < limit || score > results.last().score {
			results << SearchHit{current_path, digest, start, end, int(C.sqlite3_column_int64(stmt,
				4)), int(C.sqlite3_column_int64(stmt, 5)), score, source[start..end]}
			results.sort(a.score > b.score)
			if results.len > limit {
				results.pop()
			}
		}
	}
	return results
}
