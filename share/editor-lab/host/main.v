module main

import json2
import os
import vmarkdown

struct Mark {
	kind string
	a int
	b int
	level int
}

struct Result {
	blocks []vmarkdown.ReadingBlock
	marks []Mark
}

fn main() {
	if os.args.len != 2 { exit(2) }
	source := os.args[1]
	view := vmarkdown.reading_projection(source)!
	tree := vmarkdown.parse_with_limits(source, vmarkdown.reading_options, vmarkdown.ParseLimits{})!
	mut marks := []Mark{}
	mut out := &marks
	tree.walk(fn [mut out] (visit vmarkdown.AstVisit) bool {
		kind := visit.kind.str()
		node := visit.node
		if kind in ['heading','table','table_cell','table_row','code_block','blockquote','strong','emphasis','strikethrough','code_span'] {
			level := if node is vmarkdown.HeadingNode { node.level } else { 0 }
			out << Mark{kind,visit.span.start,visit.span.end,level}
		}
		return true
	})
	println(json2.encode(Result{view.blocks,marks}))
}
