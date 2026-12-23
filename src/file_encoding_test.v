module vmarkdown

import os

fn test_markdown_encoding_auto_detects_utf8_and_gbk() {
	utf8_file := decode_markdown_bytes('# 中文\n'.bytes(), 'auto') or { panic(err) }
	assert utf8_file.encoding == .utf8
	assert utf8_file.text == '# 中文\n'

	gbk_file := decode_markdown_bytes([u8(0x23), 0x20, 0xd6, 0xd0, 0xce, 0xc4, 0x0a], 'auto') or {
		panic(err)
	}
	assert gbk_file.encoding == .gbk
	assert gbk_file.text == '# 中文\n'
}

fn test_save_markdown_file_if_unchanged_preserves_encoding_and_detects_conflicts() {
	path := os.join_path(os.temp_dir(), 'vmarkdown-保存-${os.getpid()}.md')
	defer {
		os.rm(path) or {}
	}
	original_bytes := [u8(0xff), 0xfe, 0x23, 0x00, 0x20, 0x00, 0x41, 0x00]
	os.write_file_array(path, original_bytes) or { panic(err) }
	original := read_markdown_file(path) or { panic(err) }
	save_markdown_file_if_unchanged(path, original, '# B') or { panic(err) }
	assert os.read_bytes(path) or { panic(err) } == [u8(0xff), 0xfe, 0x23, 0x00, 0x20, 0x00, 0x42,
		0x00]

	os.write_file(path, '# external') or { panic(err) }
	if _ := save_markdown_file_if_unchanged(path, original, '# C') {
		assert false
	} else {
		assert err.msg().contains('changed on disk')
	}
	assert os.read_file(path) or { panic(err) } == '# external'
}

fn test_markdown_encoding_detects_and_preserves_bom() {
	file := decode_markdown_bytes([u8(0xff), 0xfe, 0x23, 0x00, 0x20, 0x00, 0x41, 0x00], 'auto') or {
		panic(err)
	}
	assert file.encoding == .utf16_le
	assert file.bom
	assert file.text == '# A'
	assert encode_markdown_text(file.text, file.encoding, file.bom) or { panic(err) } == [
		u8(0xff),
		0xfe,
		0x23,
		0x00,
		0x20,
		0x00,
		0x41,
		0x00,
	]
}

fn test_markdown_encoding_auto_detects_gb18030_four_byte_character() {
	text := 'x' + rune(0x3400).str() + 'y'
	encoded := encode_markdown_text(text, .gb18030, false) or { panic(err) }
	file := decode_markdown_bytes(encoded, 'auto') or { panic(err) }
	assert file.encoding == .gb18030
	assert file.text == text
}

fn test_markdown_encoding_detects_and_preserves_utf32_bom() {
	for encoding in [MarkdownEncoding.utf32_le, .utf32_be] {
		encoded := encode_markdown_text('# 中文', encoding, true) or { panic(err) }
		file := decode_markdown_bytes(encoded, 'auto') or { panic(err) }
		assert file.encoding == encoding
		assert file.bom
		assert file.text == '# 中文'
		assert encode_markdown_text(file.text, file.encoding, file.bom) or { panic(err) } == encoded
	}
}

fn test_markdown_encoding_override_and_unrepresentable_save() {
	file := decode_markdown_bytes([u8(0xd6), 0xd0, 0xce, 0xc4], 'cp936') or { panic(err) }
	assert file.encoding == .gbk
	assert file.text == '中文'
	if encoded := encode_markdown_text('中文😀', .gbk, false) {
		assert false, 'GBK unexpectedly encoded ${encoded}'
	} else {
		assert err.msg().contains('cannot be represented')
	}
}

fn test_markdown_encoding_rejects_unknown_override() {
	if decoded := decode_markdown_bytes('text'.bytes(), 'shift-jis') {
		assert false, 'unexpected decode: ${decoded}'
	} else {
		assert err.msg().contains('unsupported')
	}
}

fn test_save_rechecks_after_staging_and_never_truncates_existing_files() ! {
	root := os.join_path(os.temp_dir(), 'vmd-stage-${os.getpid()}')
	os.mkdir(root)!
	defer { os.rmdir_all(root) or {} }
	path := os.join_path(root, 'doc.md')
	stage := os.join_path(root, 'stage')
	create_file_exclusive(path, 'before'.bytes())!
	create_file_exclusive(stage, 'replacement'.bytes())!
	if _ := create_file_exclusive(stage, 'collision'.bytes()) {
		assert false
	}
	assert os.read_file(stage)! == 'replacement'
	os.write_file(path, 'external')!
	if _ := commit_markdown_file(stage, path, 'before'.bytes()) {
		assert false
	} else {
		assert err.msg().contains('changed on disk')
	}
	assert os.read_file(path)! == 'external'
	assert os.read_file(stage)! == 'replacement'
}

fn test_save_preserves_link_and_respects_writer_lock() ! {
	$if macos || linux {
		root := os.join_path(os.temp_dir(), 'vmd-link-${os.getpid()}')
		os.mkdir(root)!
		defer { os.rmdir_all(root) or {} }
		path := os.join_path(root, 'doc.md')
		alias := os.join_path(root, 'alias.md')
		os.write_file(path, 'original')!
		os.symlink('doc.md', alias)!
		original := read_markdown_file(alias)!
		mut held := os.open(path)!
		assert C.vmd_lock_save(held.fd) == 0
		if _ := save_markdown_file_if_unchanged(alias, original, 'busy') {
			assert false
		}
		held.close()
		assert os.ls(root)!.len == 2
		save_markdown_file_if_unchanged(alias, original, 'saved')!
		assert os.is_link(alias)
		assert os.read_file(path)! == 'saved'
	}
}
