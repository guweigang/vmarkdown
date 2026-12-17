module vmarkdown

import crypto.sha256
import os

fn test_semantic_workspace_indexes_only_supported_document_types() {
	root := os.join_path(os.temp_dir(), 'vmarkdown-semantic-files-${os.getpid()}')
	defer {
		os.rmdir_all(root) or {}
	}
	nested := os.join_path(root, 'docs')
	hidden := os.join_path(root, '.hidden')
	os.mkdir_all(nested)!
	os.mkdir_all(hidden)!

	mut expected := []string{}
	for name in ['README.MD', 'guide.markdown', 'manual.mdown', 'reference.mkd', 'notes.TXT'] {
		path := os.join_path(nested, name)
		os.write_file(path, 'Searchable text')!
		expected << path
	}
	for name in ['data.json', 'image.png', 'program.v', 'backup.md.bak', 'LICENSE', '.secret.md'] {
		os.write_file(os.join_path(root, name), 'Excluded text')!
	}
	os.write_file(os.join_path(hidden, 'private.txt'), 'Excluded text')!
	$if !windows {
		os.symlink(expected[0], os.join_path(root, 'link.md'))!
		os.symlink(nested, os.join_path(root, 'linked-docs'))!
	}
	expected.sort()
	assert semantic_workspace_files(root)! == expected
}

fn test_semantic_model_fingerprint_matches_sha256_for_streamed_files() {
	path := os.join_path(os.temp_dir(), 'vmarkdown-model-fingerprint-${os.getpid()}.gguf')
	defer {
		os.rm(path) or {}
	}
	for payload in ['', 'model\x00权重'.repeat(65537)] {
		os.write_file(path, payload)!
		assert semantic_model_fingerprint(path)! == sha256.hexhash(payload)
	}
}
