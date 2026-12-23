module main

import os
import rand
import vmarkdown

fn C.vmd_publish_new_document(&char, &char) int

fn create_new_desktop_document(path string, text string) ! {
	temporary := os.join_path(os.dir(path), '.vmarkdown-' + rand.uuid_v4() + '.tmp')
	vmarkdown.create_file_exclusive(temporary, text.bytes())!
	defer { os.rm(temporary) or {} }
	$if desktop_ui_test ? {
		if os.getenv('VMD_TEST_DRAFT_RECOVERY_INTERRUPT') == 'publish' {
			C.vmd_test_interrupt_recovery(true)
		}
	}
	code := C.vmd_publish_new_document(temporary.str, path.str)
	if code == C.ENOTSUP {
		vmarkdown.create_file_exclusive(path, text.bytes())!
	} else if code != 0 {
		return error_with_code('cannot create `${path}`: ${os.posix_get_error_msg(code)}', code)
	}
}

fn (mut window DesktopWindow) load_draft_recovery() {
	folder := $if desktop_ui_test ? {
		os.getenv('VMD_TEST_DRAFT_RECOVERY_DIR')
	} $else {
		os.join_path(os.home_dir(), 'Library', 'Application Support', app_name, 'Draft Recovery')
	}
	if folder != '' {
		window.open_draft_recovery(folder) or {
			eprintln('Cannot open draft recovery: ${err.msg()}')
		}
	}
}

fn run_draft_recovery_checkpoint(_ voidptr) {
	mut window := unsafe { desktop }
	if window.recovery.path == '' { return }
	window.checkpoint_drafts({}, true)
	C.dispatch_after_f(C.dispatch_time(0, 750_000_000), C.dispatch_get_main_queue(),
		unsafe { nil }, run_draft_recovery_checkpoint)
}
