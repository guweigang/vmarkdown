module main

$if desktop_native_document ? {
	import strings
	import ui

	fn native_rtf_units(value string) int {
		mut units := 0
		for character in value.runes() {
			units += if character > 0xffff { 2 } else { 1 }
		}
		return units
	}

	fn native_rtf_text(mut rtf strings.Builder, value string) {
		for character in value.runes() {
			match character {
				`\\`, `{`, `}` {
					rtf.write_u8(`\\`)
					rtf.write_u8(u8(character))
				}
				`\r` {}
				`\n` { rtf.write_string(r'\line ') }
				`\t` { rtf.write_string(r'\tab ') }
				else {
					if character <= 0x7f {
						rtf.write_u8(u8(character))
					} else if character <= 0xffff {
						rtf.write_string('\\u${i16(character)}?')
					} else {
						offset := int(character) - 0x10000
						rtf.write_string('\\u${i16(0xd800 + (offset >> 10))}?\\u${i16(0xdc00 + (offset & 0x3ff))}?')
					}
				}
			}
		}
	}

	// Preserve the established document view for blocks without a native
	// representation or where the formatter would change their semantics.
	fn native_rtf_supported(node ui.TextViewNode) bool {
		if node.kind in [.html_block, .frontmatter, .thematic_break, .link, .image, .blockquote]
			|| (node.kind == .list && node.ordered) {
			return false
		}
		for child in node.children {
			if !native_rtf_supported(child) {
				return false
			}
		}
		return true
	}

	// Project a supported Markdown tree onto the native RichEdit document.
	fn native_rtf_node(mut rtf strings.Builder, node ui.TextViewNode) {
		match node.kind {
			.table_row {
				rtf.write_string(r'\trowd\trgaph90')
				for i, _ in node.children {
					rtf.write_string('\\cellx${(i + 1) * 2200}')
				}
				rtf.write_u8(` `)
				for cell in node.children {
					rtf.write_string(r'\pard\intbl ')
					for child in cell.children {
						native_rtf_node(mut rtf, child)
					}
					rtf.write_string(r'\cell ')
				}
				rtf.write_string(r'\row\pard ')
			}
			.heading, .paragraph, .list_item, .code_block {
				rtf.write_u8(`{`)
				match node.kind {
					.heading { rtf.write_string(r'\b\fs34 ') }
					.code_block { rtf.write_string(r'\f1 ') }
					.list_item { rtf.write_string(r'\bullet\tab ') }
					else {}
				}
				if node.children.len == 0 {
					native_rtf_text(mut rtf, node.text)
				} else {
					for child in node.children {
						native_rtf_node(mut rtf, child)
					}
				}
				rtf.write_string(r'}\par ')
			}
			.strong, .emphasis, .strikethrough, .code_span, .link {
				rtf.write_u8(`{`)
				rtf.write_string(match node.kind {
					.strong { r'\b ' }
					.emphasis { r'\i ' }
					.strikethrough { r'\strike ' }
					.code_span { r'\f1\highlight2 ' }
					else { r'\ul\cf1 ' }
				})
				if node.children.len == 0 {
					native_rtf_text(mut rtf, node.text)
				} else {
					for child in node.children {
						native_rtf_node(mut rtf, child)
					}
				}
				rtf.write_u8(`}`)
			}
			.text, .image { native_rtf_text(mut rtf, node.text) }
			.soft_break, .hard_break { rtf.write_string(r'\line ') }
			else {
				for child in node.children {
					native_rtf_node(mut rtf, child)
				}
			}
		}
	}

	fn native_document_rtf(preview DesktopPreview, foreground u32) string {
		mut rtf := strings.new_builder(preview.doc.text.len * 2)
		rtf.write_string(r'{\rtf1\ansi\uc1\deff0{\fonttbl{\f0 Segoe UI;}{\f1 Consolas;}}{\colortbl;\red24\green85\blue165;\red95\green95\blue95;')
		rtf.write_string('\\red${(foreground >> 16) & 255}\\green${(foreground >> 8) & 255}\\blue${foreground & 255};}')
		rtf.write_string(r'\f0\fs24\cf3 ')
		native_rtf_node(mut rtf, preview.doc.root)
		rtf.write_u8(`}`)
		return rtf.str()
	}
}
