module main

import macos

fn review_prompt(title string, hint string, initial string) ?string {
	alert := macos.msg_id(macos.alloc('NSAlert'), 'init')
	defer { macos.release(alert) }
	macos.msg_void1(alert, 'setMessageText:', macos.nsstring(title))
	macos.msg_void1(alert, 'setInformativeText:', macos.nsstring(hint))
	field := macos.msg_id_rect(macos.alloc('NSTextField'), 'initWithFrame:', macos.rect(0, 0, 340, 24))
	defer { macos.release(field) }
	macos.msg_void1(field, 'setStringValue:', macos.nsstring(initial))
	macos.msg_void1(alert, 'setAccessoryView:', field)
	macos.msg_id1(alert, 'addButtonWithTitle:', macos.nsstring(tr(.review_add)))
	cancel := macos.msg_id1(alert, 'addButtonWithTitle:', macos.nsstring(tr(.cancel)))
	macos.msg_void1(cancel, 'setKeyEquivalent:', macos.nsstring('\x1b'))
	window := macos.msg_id(alert, 'window')
	macos.msg_void1(window, 'setInitialFirstResponder:', field)
	if macos.msg_i64(alert, 'runModal') != 1000 {
		return none
	}
	return macos.utf8_string(macos.msg_id(field, 'stringValue'))
}
