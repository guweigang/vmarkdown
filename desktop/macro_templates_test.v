module main

fn test_macro_gallery_items_are_independent_editable_drafts() ! {
	for zh in [true, false] {
		items := macro_templates(zh)
		assert items.len >= 6
		for item in items {
			code := item.draft('Select text')!
			copy := item.draft('Select text')!
			a := desktop_plugin_manifest(code)!
			b := desktop_plugin_manifest(copy)!
			assert a.id != b.id && a.name == item.name
			assert a.commands[0].reads == [if item.headings {
				'document.text'
			} else {
				'document.selection'
			}]
			plan := editable_plan(code)!
			assert plan.steps == item.steps
			assert plan.body()! == code.all_after_first('\n')
			debug := plan.compile_body(true)!
			assert debug.contains('record(current,') && !code.contains('record(current,')
		}
	}
}
