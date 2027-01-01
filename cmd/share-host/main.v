module main

import json2
import os
import vmarkdown

struct Wire {
	version int
	blocks  []vmarkdown.ReadingBlock
	missing int
}

fn main() {
	if os.args.len != 2 { exit(2) }
	view := vmarkdown.reading_projection(os.args[1]) or {
		println(json2.encode({
			'error': err.msg()
		}))
		return
	}
	println(json2.encode(Wire{1, view.blocks, view.missing}))
}
