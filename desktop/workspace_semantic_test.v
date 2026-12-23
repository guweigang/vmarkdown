module main

import os
import time

fn test_workspace_stamp_detects_same_size_in_place_edit() ! {
	$if macos {
		root := os.join_path(os.temp_dir(), 'vmd-stamp-${os.getpid()}')
		os.mkdir(root)!
		defer { os.rmdir_all(root) or {} }
		path := os.join_path(root, 'doc.md')
		os.write_file(path, 'alpha')!
		before := workspace_semantic_stamp(root)!
		time.sleep(5 * time.millisecond)
		os.write_file(path, 'bravo')!
		assert workspace_semantic_stamp(root)! != before
	}
}

fn test_index_stream_reaps_silent_and_cancelled_helpers() ! {
	$if macos {
		helper := os.join_path(os.temp_dir(), 'vmd-index-helper-${os.getpid()}')
		defer { os.rm(helper) or {} }
		for scenario in ['silent', 'closed', 'cancelled'] {
			script := if scenario == 'closed' { 'exec 1>&- 2>&-\n' } else { '' }
			os.write_file(helper, '#!/bin/sh\n' + script + 'exec /bin/sleep 6\n')!
			os.chmod(helper, 0o700)!
			job := WorkspaceSemanticJob{}
			cancel := scenario == 'cancelled'
			if cancel { job.cancel <- true }
			timer := time.new_stopwatch()
			if _, _ := run_workspace_index_stream(helper, ['--desktop'], job, 350 * time.millisecond) {
				assert false
			} else {
				assert err.msg() == if cancel {
					'indexing cancelled'
				} else {
					'index helper stopped reporting progress'
				}
			}
			assert timer.elapsed() < 4 * time.second
		}
	}
}
