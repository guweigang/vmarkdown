module main

import os
import ui

fn test_studio_edits_use_unicode_positions_and_linguistic_context() ! {
	$if macos {
		config := ui.CodeEditorConfig{
			text:      '中🙂abc'
			selection: ui.TextSelection{2, 5}
			language:  .typescript
		}
		edit := plugin_pair_edit(config, `(`) or { panic('expected pair') }
		assert edit.text == '中🙂(abc)'
		assert edit.selection == ui.TextSelection{3, 6}
		assert ui.code_edit_native(config.text, edit).select_location == 4
		closer := plugin_pair_edit(ui.CodeEditorConfig{ ...config, text: '()', selection: ui.TextSelection{1, 1} }, `)`) or { panic('expected skip') }
		assert closer.text == '()' && closer.selection.caret == 2
		assert plugin_pair_edit(ui.CodeEditorConfig{ ...config, text: '// x', selection: ui.TextSelection{4, 4} }, `(`) == none
	}
}

fn test_studio_save_refuses_external_changes_and_supports_save_as() ! {
	$if macos {
		root := os.join_path(os.temp_dir(), 'studio-save-${os.getpid()}')
		os.mkdir(root)!
		defer { os.rmdir_all(root) or {} }
		path := os.join_path(root, '工具.ts')
		other := os.join_path(root, '副本.ts')
		os.write_file(path, 'before')!
		studio := DesktopPluginStudio{ path: path, saved_text: 'before', text: 'const x = "🙂";' }
		studio.write_draft(path)!
		assert os.read_file(path)! == studio.text
		os.write_file(path, 'external')!
		if _ := studio.write_draft(path) {
			assert false
		}
		assert os.read_file(path)! == 'external'
		os.write_file(other, '\uFEFFold')!
		studio.write_draft(other)!
		assert os.read_file(other)! == studio.text
	}
}

fn test_studio_partial_script_has_no_command() {
	$if macos {
		studio := DesktopPluginStudio{ text: 'function run() {' }
		assert studio.selected_command([]DesktopPluginCommand{}) == none
	}
}

fn test_studio_brackets_skip_literals_and_match_in_rune_offsets() {
	$if macos {
		source := '🙂([{"ignored": ")"}]) // {}'
		for pair in [[1, 20], [2, 19], [3, 18]] {
			for pos in pair {
				config := ui.CodeEditorConfig{
					text: source
					selection: ui.TextSelection{pos,pos}
					language: .typescript
				}
				assert studio_brackets(config) == pair
			}
		}
		for code in ['🙂{ 中 }', '🙂( 中 )', '🙂[ 中 ]'] {
			for pos in [1, 2, 5, 6] {
				assert studio_brackets(ui.CodeEditorConfig{
					text: code
					selection: ui.TextSelection{pos, pos}
					language: .javascript
				}) == [1, 5]
			}
		}
		for invalid in ['// ()','"()"','/* () */','([)]'] {
			caret := invalid.index('(') or { panic('missing bracket') }
			assert studio_brackets(ui.CodeEditorConfig{
				text: invalid
				selection: ui.TextSelection{caret,caret}
				language: .javascript
			}).len == 0
		}
	}
}
