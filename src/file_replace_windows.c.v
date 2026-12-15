module vmarkdown

import os

#include <windows.h>

fn C.ReplaceFileW(&u16, &u16, &u16, u32, voidptr, voidptr) int
fn C.GetLastError() u32

fn replace_markdown_file_windows(temporary string, path string) ! {
	if !os.exists(path) {
		os.rename(temporary, path)!
		return
	}
	backup := temporary + '.bak'
	wide_path := os.norm_path(path).to_wide()
	wide_temporary := os.norm_path(temporary).to_wide()
	wide_backup := os.norm_path(backup).to_wide()
	defer {
		unsafe {
			free(wide_path)
			free(wide_temporary)
			free(wide_backup)
		}
	}
	// ReplaceFileW preserves the existing file's metadata and handles Unicode names.
	// A backup keeps the original recoverable even if the final rename fails.
	if C.ReplaceFileW(wide_path, wide_temporary, wide_backup, 0, unsafe { nil }, unsafe { nil }) == 0 {
		code := C.GetLastError()
		if os.exists(backup) && !os.exists(path) {
			os.rename(backup, path) or {
				return error('could not replace `${path}` (Windows error ${code}); the original is in `${backup}`')
			}
		}
		return error('could not replace `${path}` (Windows error ${code})')
	}
	os.rm(backup) or {}
}
