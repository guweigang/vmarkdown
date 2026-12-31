module main

fn test_online_review_reanchors_only_unique_context() {
	t := OnlineThread{ field: '验收合格且收到发票后 30 日内付款。如数量或金额有差异，先由采购组核对。', quote: '30 日内', prefix: '验收合格且收到发票后 ' }
	changed := '## 付款🙂\n\n' + t.field.replace('先由采购组', '由财务')
	a := t.anchor(changed)!
	assert a.start == changed.index(t.quote) or { -1 }
	assert a.exact == t.quote
	if _ := t.anchor(changed + '\n' + changed) {
		assert false
	}
	if _ := t.anchor(changed.replace('30 日内', '60 日内')) {
		assert false
	}
	detached := ReviewAnchor{ ...a, detached: true }
	assert detached.locate(changed) == none
}

fn test_online_review_table_row_identity() {
	t := OnlineThread{ field: '1,200', quote: '200', prefix: '1,', cells: ['纸箱', '10', '1,200'], col: 2 }
	line := '  | 纸箱 | 10 | 1,200 |'
	src := '| 胶带 | 10 | 1,200 |\n' + line
	a := t.anchor(src)!
	assert a.start == src.last_index('200') or { -1 }
	if _ := t.anchor(src + '\n' + line) {
		assert false
	}
	if _ := t.anchor(src.replace('纸箱', '其他')) {
		assert false
	}
}
