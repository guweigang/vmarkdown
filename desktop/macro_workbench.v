module main

import os
import json2
import rand
import vmarkdown

struct PersonalMacro {
	key  string    @[required]
	name string    @[required]
	plan MacroPlan @[required]
}

struct MacroShelf {
	version int = 1 @[required]
mut:
	favorites []string        @[required]
	templates []PersonalMacro @[required]
}

fn read_shelf(path string) !(MacroShelf, string) {
	if !os.exists(path) { return MacroShelf{ version: 1, favorites: [], templates: [] }, '' }
	data := os.read_file(path)!
	shelf := json2.decode[MacroShelf](data, strict: true)!
	if shelf.version != 1 { return error('Unsupported macro library version') }
	mut seen := map[string]bool{}
	for item in shelf.templates {
		if !item.key.starts_with('personal.') || seen[item.key] || item.name.trim_space() == '' {
			return error(tr(.plugin_invalid))
		}
		seen[item.key] = true
		item.plan.body()!
	}
	return shelf, data
}

fn (s MacroShelf) write(path string, original string) ! {
	data := json2.encode(s)
	if original == '' {
		os.mkdir_all(os.dir(path), mode: 0o700)!
		vmarkdown.create_file_exclusive(path, data.bytes())!
	} else {
		baseline := vmarkdown.decode_markdown_bytes(original.bytes(), 'utf-8')!
		vmarkdown.save_markdown_file_if_unchanged(path, baseline, data)!
	}
}

fn (mut s MacroShelf) add_template(name string, plan MacroPlan, zh bool) ! {
	title := name.trim_space()
	if s.templates.any(it.name.to_lower() == title.to_lower()) {
		return error(if zh {
			'已有同名模板，请换一个名称。'
		} else {
			'This template name is already in use.'
		})
	}
	new_visual_macro(title, plan)!
	s.templates << PersonalMacro{ key: 'personal.' + rand.uuid_v4(), name: title, plan: plan }
}

fn (command DesktopPluginCommand) batch_capable() bool {
	return command.automation && command.reads == ['document.text'] && command.writes == ['document.edit']
}
