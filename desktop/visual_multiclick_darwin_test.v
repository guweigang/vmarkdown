module main

fn test_click_logical_line_across_wrap_and_inline_markup() ! {
	for separator in ['\n', '  \n', '\r\n', '\n\n'] {
		source := '上一行' + separator + '采购 **报价** and `total` ' + '自动折行'.repeat(15) + separator + '下一行'
		mut app := Desktop{ source: source, mode: .edit }
		app.update_preview()!
		text := app.preview.doc.text
		for needle in ['上一行', '采购', '报价', 'total', '折行', '下一行'] {
			pos := text.index(needle) or { panic(text) }
			i := block_at_rendered(app.preview.visual_blocks, pos, pos + needle.len) or { panic(needle) }
			range := visual_logical_line(source, text, app.preview.visual_blocks[i], pos) or { panic(needle) }
			expected := if needle in ['上一行', '下一行'] {
				needle
			} else {
				'采购 报价 and total ' + '自动折行'.repeat(15)
			}
			assert text[range.start..range.end] == expected
		}
	}
}

fn test_word_click_utf8() {
	for word in ['采购', 'report', '👨‍👩‍👧‍👦', 'é'] {
		prefix := '📖 中文 '
		text := prefix + word + '。'
		mut start, mut end := 0, 0
		assert C.vmd_visual_word(text.str, text.len, prefix.len, &start, &end)
		assert text[start..end] == word
	}
}
