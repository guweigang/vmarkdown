module vmarkdown

fn test_block_registry_and_fallback() ! {
	mut r := BlockRegistry{}
	for name in ['mermaid', 'vmd-rendered-mermaid', 'foo-', 'x--b', 'Bad-block', ''] {
		if _ := r.register(name, 'other') {
			assert false
		}
	}
	r.register('acme-risk', 'example')!
	if _ := r.register('acme-risk', 'other') {
		assert false
	}
	source := '## 采购报告\n\n~~~acme-risk opt\n原内容\n~~~\n\n````md\n```acme-risk\n示例\n```\n````\n'
	doc := parse(source)!
	found := r.resolve(doc)
	assert found.len == 1 && found[0].owner == 'example'
	assert found[0].input.content == '原内容'
	assert found[0].span.is_valid()
	raw := reading_projection(source)!
	assert raw.blocks[1].kind == 'pre' && raw.blocks[1].text == '原内容'
	card := BlockView{ typ: 'callout', tone: 'danger', title: '风险', text: '报价偏高' }
	views := {
		found[0].input.key(): card
	}
	rendered := reading_with_blocks(source, views)!
	assert rendered.blocks[1].text == '‼ 风险\n报价偏高'
	assert rendered.blocks[2] == raw.blocks[2]
	if _ := rendered.fields[1].locate(0, 3) {
		assert false
	}
	assert !BlockView{ ...card, typ: 'html' }.valid()
	assert !BlockView{ ...card, tone: 'unknown' }.valid()
}

fn test_composition_rejects_unbalanced_trees_and_invalid_numbers() {
	p := ComponentNode{
		kind:   'columns'
		label:  '天'
		points: [ChartDatum{'甲', '0'}, ChartDatum{'乙', '12.50'}]
	}
	root := ComponentNode{ kind: 'row', count: 2 }
	valid := BlockView{ typ: 'composition', version: 1, nodes: [root, p, p] }
	assert valid.valid()
	for nodes in [[root, p], [p, p], [ComponentNode{ kind: 'html', label: 'x' }],
		[ComponentNode{ kind: 'stack', count: 0 }]] {
		assert !BlockView{ ...valid, nodes: nodes }.valid()
	}
	for value in ['-1', '1e7', 'NaN', '', '2.0.3', '0.12345'] {
		assert !BlockView{ ...valid, nodes: [ComponentNode{ ...p, points: [ChartDatum{'甲', value}] }] }.valid()
	}
}
