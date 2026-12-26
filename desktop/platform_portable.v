module main

import json2
import os
import ui

$if !macos {
	struct PortablePreferences {
		appearance    string
		language      string
		review_author string
	}

	fn portable_config_file(name string) !string {
		root := os.config_dir()!
		return os.join_path(root, 'MarkDocX', name)
	}

	fn load_recent_files() []string {
		path := portable_config_file('recent.json') or { return [] }
		body := os.read_file(path) or { return [] }
		return json2.decode[[]string](body) or { [] }
	}

	fn save_recent_files(paths []string) {
		path := portable_config_file('recent.json') or { return }
		os.mkdir_all(os.dir(path)) or { return }
		os.write_file(path, json2.encode(paths)) or {}
	}

	fn load_desktop_preferences() DesktopPreferences {
		mut prefs := DesktopPreferences{}
		locale := os.getenv_opt('LC_ALL') or { os.getenv_opt('LC_MESSAGES') or { os.getenv('LANG') } }
		if locale.starts_with('zh') {
			prefs.system_language = .chinese
		}
		file := portable_config_file('preferences.json') or { return prefs }
		body := os.read_file(file) or { return prefs }
		config := json2.decode[PortablePreferences](body) or { return prefs }
		prefs.appearance = ui.component_theme_mode_from_name(config.appearance) or { ui.ComponentThemeMode.system }
		prefs.language = DesktopLanguage.from_string(config.language) or { DesktopLanguage.system }
		prefs.review_author = config.review_author
		return prefs
	}

	fn save_desktop_preferences(prefs DesktopPreferences) {
		path := portable_config_file('preferences.json') or { return }
		os.mkdir_all(os.dir(path)) or { return }
		os.write_file(path, json2.encode(PortablePreferences{
			appearance:    prefs.appearance.str()
			language:      prefs.language.str()
			review_author: prefs.review_author
		})) or {}
	}

	fn confirm_discard(title string, text string) bool {
		$if windows {
			return windows_confirm_discard(title, text)
		}
		return ui.confirm(title, text)
	}

	fn confirm_destructive(title string, text string, _ string) bool {
		return confirm_discard(title, text)
	}

	fn desktop_image(path string) ui.TextViewImage {
		size := ui.image_natural_size(path) or { return ui.TextViewImage{} }
		return ui.TextViewImage{ path: path, width: size.width, height: size.height }
	}

	fn highlight_js_tokens(_ string, _ string) []ExternalCodeToken {
		return []
	}

	$if !windows {
		fn render_mermaid_diagram(_ string, _ bool, _ string) {
			mermaid_rendered(0, 0)
		}
	}

	fn visual_has_marked_text() bool {
		return false
	}

	fn set_visual_cursor(_ bool) {}

	fn focus_review_draft(id string) {
		ui.focus(id)
	}

	fn focus_document_preview() {
		$if linux {
			ui.focus('')
		} $else {
			ui.focus(ui.text_view_scroll_id(preview_id))
		}
	}

	fn reveal_review_view(_ string) {}

	fn set_visual_native_selection(id string, position int, length int, _ VisualFieldMetrics) {
		$if linux {
			apply_linux_text_selection(id, position, length)
		} $else {
			ui.focus(id)
			ui.text_area_set_selection(id, position, length)
		}
	}

	// Delete through the control so it emits the same change notification
	// as a normal edit.
	fn delete_desktop_word(direction int) bool {
		app := unsafe { desktop }.current()
		id := ui.focused_text_area_id()
		if id == '' || (id != app.visual_id() && id != app.editor_text_id()
			&& id != app.review_draft_input_id()) {
			return false
		}
		if id == app.editor_text_id() && app.review.tracking {
			return true
		}
		if ui.text_area_selection_length(id) == 0 {
			text := ui.text(id)
			caret := ui.code_editor_selection_from_native(text, ui.text_area_caret(id), 0).caret
			mut editor := ui.text_editor(text)
			editor.set_caret(caret)
			editor.move_word_caret(direction, true)
			start, length := ui.code_editor_selection_to_native(text, editor.selection)
			if length == 0 {
				return true
			}
			ui.text_area_set_selection(id, start, length)
		}
		ui.insert_text_area_text(id, '')
		return true
	}
}
