module vmarkdown

import os

#include "@VMODROOT/src/c/file_create.h"

$if windows {
	fn C.vmd_write_new(&u16, &u8, uint) int
} $else {
	fn C.vmd_write_new(&char, &u8, uint) int
	fn C.vmd_lock_save(int) int
}

// create_file_exclusive writes a new private file without truncating an existing path.
pub fn create_file_exclusive(path string, bytes []u8) ! {
	code := $if windows {
		wide := os.norm_path(path).to_wide()
		defer { unsafe { free(wide) } }
		C.vmd_write_new(wide, bytes.data, bytes.len)
	} $else {
		C.vmd_write_new(&char(path.str), bytes.data, bytes.len)
	}
	if code != 0 {
		return error_with_code('cannot write `${path}`: ${os.posix_get_error_msg(code)}', code)
	}
}
