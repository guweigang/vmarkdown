module vmarkdown

import crypto.sha256
import io
import os

// semantic_model_fingerprint hashes the model contents for index identity.
pub fn semantic_model_fingerprint(path string) !string {
	$if macos {
		return semantic_model_fingerprint_macos(path)
	} $else {
		mut file := os.open(path)!
		defer { file.close() }
		mut digest := sha256.new()
		io.cp(mut file, mut digest)!
		return digest.sum([]u8{}).hex()
	}
}

// semantic_workspace_files enumerates indexable files without following links.
pub fn semantic_workspace_files(root string) ![]string {
	mut dirs := [root]
	mut files := []string{}
	for dirs.len > 0 {
		dir := dirs.pop()
		for name in os.ls(dir)! {
			if name.starts_with('.') {
				continue
			}
			path := os.join_path(dir, name)
			if os.is_link(path) {
				continue
			}
			if os.is_dir(path) {
				dirs << path
			} else if os.is_file(path) && is_markdown_file_path(name) {
				files << path
			}
		}
	}
	files.sort()
	return files
}
