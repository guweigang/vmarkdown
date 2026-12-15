module main

import os

#include "@VMODROOT/desktop/directory_scan.h"

$if windows {
	fn C.vmd_scan_directory(&u16, int, voidptr, fn (voidptr, &char)) int
} $else {
	fn C.vmd_scan_directory(&char, int, voidptr, fn (voidptr, &char)) int
}

fn collect_directory_name(context voidptr, name &char) {
	mut names := unsafe { &[]string(context) }
	unsafe { names << name.vstring().clone() }
}

fn bounded_directory_names(path string, limit int) !([]string, bool) {
	mut names := []string{}
	count := $if windows {
		pattern := os.join_path(path, '*').to_wide()
		defer { unsafe { free(pattern) } }
		C.vmd_scan_directory(pattern, limit, voidptr(&names), collect_directory_name)
	} $else {
		C.vmd_scan_directory(path.str, limit, voidptr(&names), collect_directory_name)
	}
	if count < 0 {
		return error(path)
	}
	return names, count > limit
}
