module main

import ui

fn C.vmd_code_sync(voidptr, &int, int, bool, voidptr, voidptr)
fn C.vmd_code_reveal(voidptr, int, int)
fn C.vmd_code_anchor(voidptr, int, &f64, &f64) bool
fn C.vmd_code_tip(int, &char)

fn C.vmd_code_brackets(voidptr, int, int, bool)

fn studio_brackets(config ui.CodeEditorConfig) []int {
	if config.selection.anchor != config.selection.caret { return [] }
	runes := config.text.runes()
	caret := config.selection.caret
	if caret < 0 || caret > runes.len { return [] }
	if (caret < 1 || runes[caret - 1] !in [`(`, `)`, `[`, `]`, `{`, `}`])
		&& (caret >= runes.len || runes[caret] !in [`(`, `)`, `[`, `]`, `{`, `}`]) {
		return []
	}
	pairs := {
		`(`: `)`
		`[`: `]`
		`{`: `}`
	}
	mut stack := []int{}
	tokens := ui.code_tokens(config.text, config.language)
	mut token := 0
	mut match_at := -1
	mut partner := -1
	for i, ch in runes {
		for token < tokens.len && tokens[token].end <= i { token++ }
		if token < tokens.len && tokens[token].start <= i
			&& tokens[token].kind in [.string, .string_escape, .comment, .comment_doc, .code_span] {
			continue
		}
		if ch in pairs {
			stack << i
		} else if ch in [`)`, `]`, `}`] && stack.len > 0 {
			open := stack.pop()
			if pairs[runes[open]] != ch {
				stack.clear()
				continue
			}
			if caret == open || caret == i || (match_at == -1 && (caret == open + 1 || caret == i + 1)) {
				match_at = open
				partner = i
			}
		}
	}
	if match_at < 0 { return [] }
	return [match_at, partner]
}

// Use TextKit's temporary attributes so a caret move changes neither the
// source nor its undo stack. The generic fill blends at just 12% opacity.
fn studio_paint_brackets(editor voidptr, studio DesktopPluginStudio) {
	id := ui.code_editor_text_id(plugin_studio_editor)
	mut left, mut right := -1, -1
	if ui.focused_text_area_id() == id && !visual_has_marked_text() {
		pair := studio_brackets(ui.CodeEditorConfig{
			text: studio.text
			selection: desktop_text_selection(id, studio.text)
			language: if studio.path.ends_with('.js') { .javascript } else { .typescript }
		})
		if pair.len == 2 {
			start, length := ui.code_editor_selection_to_native(studio.text, ui.TextSelection{pair[0], pair[1]})
			left, right = start, start + length
		}
	}
	C.vmd_code_brackets(editor, left, right, desktop_is_dark())
}

fn (mut window DesktopWindow) handle_studio_display(action string) bool {
	mut studio := &window.plugin_studio
	if action == 'plugin-studio:wrap' {
		window.studio_wrap = !window.studio_wrap
		window.install_menus()
	} else if action == 'plugin-studio:expand' {
		studio.folds.clear()
		$if studio_sci ? { C.mdx_expand() }
	} else if action.starts_with(plugin_studio_editor + ':component:') {
		config := window.plugin_studio_editor_config(studio_bounds())
		step := ui.code_editor_update(config, action) or { return false }
		ui.focus(step.focus)
		if step.fold {
			if step.line in studio.folds {
				studio.folds.delete(step.line)
			} else {
				for block in ui.code_fold_ranges(config.text, config.language) {
					if block.start_line != step.line { continue }
					studio.folds[step.line] = block.end_line
					start, end := config.selection.ordered()
					if ui.code_position(config.text, end).line > step.line
						&& ui.code_position(config.text, start).line <= block.end_line {
						location, _ := ui.code_editor_selection_to_native(config.text, step.selection)
						ui.text_area_set_caret(step.focus, location)
					}
					break
				}
			}
		} else {
			location, length := ui.code_editor_selection_to_native(config.text, step.selection)
			ui.text_area_set_selection(step.focus, location, length)
		}
	} else {
		return false
	}
	window.plugin_language.completions = []
	ui.refresh()
	return true
}

// Identify the editor's decorations by source line. TextKit, including its
// fallback fonts for CJK and emoji, is the authority on their vertical offsets.
fn studio_editor_surface(node ui.Element, folds map[int]int, wrap bool, current int) ui.Element {
	mut children := node.children.clone()
	for i, child in children {
		if child.key in ['scroll', 'body', 'gutter'] {
			children[i] = studio_editor_surface(child, folds, wrap, current)
		} else if child.key == 'text' && wrap {
			children[i] = ui.Element{ ...child, frame: ui.Rect{ ...child.frame, width: node.frame.width } }
		} else if child.key == 'active' || child.key.starts_with('g') || child.key.starts_with('d') {
			line := if child.key == 'active' {
				current
			} else {
				child.key[1..].all_before(':').int()
			}
			children[i] = ui.Element{
				...child
				id:    'studio-mark-${node.key}-${child.key}:${line}'
				frame: ui.Rect{
					...child.frame
					width: if wrap && child.key == 'active' {
						node.frame.width
					} else {
						child.frame.width
					}
				}
			}
		} else if child.id.starts_with(plugin_studio_editor + ':component:fold:') {
			line := child.id.all_after_last(':').int()
			closed := line in folds
			title := tr(if closed { .studio_unfold } else { .studio_fold })
			children[i] = ui.Element{
				...child
				tooltip:             title
				accessibility_label: title
				children:            if closed {
					child.children.map(ui.Element{ ...it, image_path: 'symbol:chevron.right' })
				} else {
					child.children
				}
			}
		}
	}
	return ui.Element{
		...node
		key:      if node.id == plugin_studio_editor {
			'studio-code'
		} else {
			node.key
		}
		children: children
	}
}

fn studio_sync_layout(editor voidptr, studio DesktopPluginStudio, wrap bool) {
	mut lines := []int{}
	for first, last in studio.folds {
		lines << first + 1
		lines << last
	}
	C.vmd_code_sync(editor, lines.data, lines.len, wrap, voidptr(studio_hover), voidptr(studio_navigate))
}

// Keep the completion menu at the real prefix even when the declaration
// above it wraps over multiple visual rows or a block has been folded.
fn studio_completion_position(config ui.CodeCompletionConfig) ui.CodeCompletionConfig {
	view := studio_input_view() or { return config }
	editor := config.editor
	prefix := ui.code_completion_prefix(editor.text, editor.selection, ui.code_editor_settings(editor))
	location, _ := ui.code_editor_selection_to_native(editor.text, ui.TextSelection{prefix.start, prefix.start})
	mut x, mut y := 0.0, 0.0
	if !C.vmd_code_anchor(voidptr(view), location, &x, &y) { return config }
	estimated := ui.code_completion_anchor(config)
	return ui.CodeCompletionConfig{
		...config
		origin: ui.Rect{
			...config.origin
			x: config.origin.x + x - estimated.x
			y: config.origin.y + y - estimated.y
		}
	}
}
