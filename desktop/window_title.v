module main

import ui

$if linux {
	import gg
}

fn set_desktop_window_title(title string) {
	$if linux {
		gg.set_window_title(title)
	} $else {
		ui.set_window_title(title)
	}
}
