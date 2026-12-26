module main

struct EditChromeChanges {
	header  bool
	footer  bool
	outline bool
	paragraph_layout bool
}

fn (mut app Desktop) apply_visual_input(window &DesktopWindow, before string) {
	app.use_visual_selection(false)
	window.record_revision_or_restore(mut app)
	app.update_slash_edit(before, true)
}
