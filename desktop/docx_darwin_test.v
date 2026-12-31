module main

import ui
import os
import compress.szip
import rand
import voffice
import json2

#include "@VMODROOT/desktop/tests/word_return_panel.m"

fn C.mdx_test_structure_panel(&char) bool

fn word_part(data []u8, name string) !string {
	mut z := szip.open_bytes(data)!
	defer { z.close() }
	z.open_entry(name)!
	return z.read_entry_bytes()!.bytestr()
}

fn test_word_purchase_report() ! {
	folder := os.join_path(os.temp_dir(), 'docx-' + rand.uuid_v4())
	os.mkdir_all(folder)!
	defer { os.rmdir_all(folder) or {} }
	for file in ['原图.png', '包装.png', '存档.png'] {
		os.cp(os.join_path(@VMODROOT, 'assets', 'markdocx-128.png'), os.join_path(folder, file))!
	}
	for kind in ['images', 'wrap'] {
		src := os.read_file(os.join_path(@VMODROOT, 'desktop', 'tests', 'purchase-report-' + kind + '.md'))! + '\n\n1. **验收**\n2. [官网](https://markdocx.app/?a=1&b=2)\n\n*确认* ~~退回~~ A & B\n'
		path := os.join_path(folder, '采购报告.md')
		os.write_file(path, src)!
		mut w := WordDocument{ path: path, zh: true }
		body := w.render(src)!
		data := voffice.export_docx(body, w.resources())!
		doc := word_part(data, 'word/document.xml')!
		assert word_part(data, 'word/settings.xml')!.contains('w:val="15"')
		assert doc.contains('Heading1')
		assert doc.contains('w:type="page"')
		assert doc.count('<w:drawing>') == 2
		assert doc.contains('供应商包装图')
		assert !doc.contains('vmd-d1:')
		assert doc.contains('A &amp; B')
		assert doc.contains('<w:numPr>')
		assert doc.contains('<w:strike/>')
		assert word_part(data, 'word/_rels/document.xml.rels')!.contains('a=1&amp;b=2')
		if kind == 'images' {
			assert w.media.len == 1
			assert doc.contains('<w:tblHeader/>')
			assert doc.contains('1200')
		} else {
			assert doc.contains('cx="1905000" cy="952500"')
		}
		copy := os.join_path(folder, '采购报告.docx')
		save_word_copy(copy, data, [path])!
		assert os.read_bytes(copy)! == data
		assert os.read_file(path)! == src
		mut refused := false
		save_word_copy(copy, [u8(1)], [copy]) or { refused = true }
		assert refused
		assert os.read_bytes(copy)! == data
		output := os.getenv('MARKDOCX_TEST_WORD_DIR')
		if output != '' {
			save_word_copy(os.join_path(output, '采购报告-' + kind + '.docx'), data, [path])!
		}
	}
}

fn test_word_export_boundaries() ! {
	mut w := WordDocument{ zh: true }
	snapshot := w.render('![缺图](https://example.com/x.png)\n\n~~~\n<!-- pagebreak -->\n~~~\n\n| A | B |\n|---|---|\n| | 42 |')!
	body := word_part(voffice.export_docx(snapshot, w.resources())!, 'word/document.xml')!
	assert body.contains('未嵌入图片')
	assert !body.contains('w:type="page"')
	assert w.media.len == 0
	assert body.count('<w:tc>') == 4
	formatted := w.render('正文 <u>下划线</u>、<em>斜体</em> 和 <del>删除线</del>')!
	styled := word_part(voffice.export_docx(formatted, w.resources())!, 'word/document.xml')!
	assert styled.contains('<w:u w:val="single"/>') && styled.contains('<w:i/>') && styled.contains('<w:strike/>')
	assert !styled.contains('&lt;u&gt;')
	assert (&Desktop{ read_only: true }).permits_document_action('paper:docx')
}

fn test_word_publication_report() ! {
	folder := os.join_path(os.temp_dir(), 'office-' + rand.uuid_v4())
	os.mkdir_all(folder)!
	defer { os.rmdir_all(folder) or {} }
	for file in ['包装.png', '存档.png'] {
		os.cp(os.join_path(@VMODROOT, 'assets', 'markdocx-128.png'), os.join_path(folder, file))!
	}
	src := os.read_file(os.join_path(@VMODROOT, 'desktop', 'tests', 'purchase-report-office.md'))!
	mut w := WordDocument{ path: os.join_path(folder, '采购报告.md'), title: '采购报告.md', zh: true }
	doc := w.render(src)!
	data := voffice.export_docx(doc, w.resources())!
	output := os.getenv('MARKDOCX_TEST_WORD_DIR')
	if output != '' {
		save_word_copy(os.join_path(output, '高保真采购报告.docx'), data, [])!
	}
	xml := word_part(data, 'word/document.xml')!
	for token in ['w:gridSpan', 'w:vMerge w:val="continue"', 'w:framePr', 'w:xAlign="left"',
		'w:xAlign="right"', 'SEQ 图', 'SEQ 表', 'TOC ', 'PAGEREF MDX', ' REF MDX', '1300'] {
		assert xml.contains(token), token
	}
	assert xml.count('<w:sectPr>') == 2
	copy := os.join_path(folder, '导入.docx')
	os.write_file_array(copy, data)!
	report := word_import_source(copy, true)!
	assert report.headings == 3 && report.tables == 1 && report.images == 2
	assert report.merges == 2 && report.assets.len == 1
	assert report.source.contains('data-vmd-wrap="right"')
	assert report.source.contains('data-vmd-wrap="left"')
	saved := report.publish(folder, '采购副本')!
	for name, bytes in report.assets {
		assert os.read_bytes(os.join_path(os.dir(saved), 'assets', name))! == bytes
	}
	assert report.source.contains('## 验收标准')
	assert report.source.contains('| 合计 |  |  | 1300 |')
	assert !report.source.contains('PAGEREF')
	assert os.read_bytes(copy)! == data
	build_preview(report.source)!
	assert xml.contains('cx="1828800" cy="1219200"')
	assert xml.contains('w:framePr w:w="2880"')
	assert xml.contains('w:framePr w:w="2600"')
	assert xml.contains(' REF MDX3 ')
	assert xml.count(' TOC ') == 3
	assert !xml.contains('w:dirty=')
	assert !word_part(data, 'word/settings.xml')!.contains('updateFields')
	assert !word_part(data, 'word/footer2.xml')!.contains('w:dirty=')
	for key, expected in {
		'_Toc71': '1'
		'_Toc73': '2'
		'_Toc75': '1'
		'_Toc72': '1'
		'_Toc74': '2'
		'_Toc76': '1'
		'MDX6':   '1'
	} {
		cache := xml.all_after('PAGEREF ' + key + ' ').all_before('w:fldCharType="end"')
		assert cache.contains('>' + expected + '</w:t>'), key
	}
	assert xml.contains('w:name="_Toc7')
	assert !xml.contains('w:anchor="MDX')
	assert xml.count('w:name="MDX') == 6
	assert !xml.contains('vmd-')
	assert word_part(data, 'word/header1.xml')!.contains('采购部')
	assert word_part(data, 'word/footer2.xml')!.contains('NUMPAGES')
	assert word_part(data, 'word/header3.xml')!.contains('报价复核')
}

fn test_word_natural_pagination() ! {
	folder := os.join_path(os.temp_dir(), 'flow-' + rand.uuid_v4())
	os.mkdir_all(folder)!
	defer { os.rmdir_all(folder) or {} }
	for file in ['包装.png', '存档.png'] {
		os.cp(os.join_path(@VMODROOT, 'assets', 'markdocx-128.png'), os.join_path(folder, file))!
	}
	mut src := os.read_file(os.join_path(@VMODROOT, 'desktop', 'tests', 'purchase-report-office.md'))!
	src = src.split_into_lines().filter(!it.starts_with('<!-- vmd-s1:') && !it.starts_with('<!-- vmd-grid1:') && it != '<!-- pagebreak -->').join('\n')
	for i, marker in ['<img src="包装', '<!-- vmd-d1:title:acceptance', '<img src="存档',
		'<!-- vmd-d1:title:prices'] {
		mut paragraphs := []string{}
		for j in 1 .. 16 {
			stage := ['需求汇总', '供应商初审', '到货抽验', '成本复核'][i]
			paragraphs << '${stage}第 ${j} 批。采购组对照年度框架协议逐项核查订单编号、计量单位和含税报价。收货记录由仓库与项目负责人共同确认，复核包装强度、运输批次及标签。存在差异时暂停入库，补录照片和检测报告后交给财务重新确认。'
		}
		src = src.replace(marker, paragraphs.join('\n\n') + '\n\n' + marker)
	}
	src = src.replace('| 合计 | | | 1300 |', '| 包装 | 样品 | 1 | 10 |\n'.repeat(55) + '| 合计 | | | 1850 |')
	src += '\n\n包装见第 [PAGE](#vmd-page-pack) 页，存档见第 [PAGE](#vmd-page-archive) 页，验收见第 [PAGE](#vmd-page-acceptance) 页。'
	mut w := WordDocument{ path: os.join_path(folder, '采购报告.md'), title: '采购报告.md', zh: true }
	doc := w.render(src)!
	data := voffice.export_docx(doc, w.resources())!
	xml := word_part(data, 'word/document.xml')!
	assert !xml.contains('w:type="page"') && xml.count('<w:sectPr>') == 1
	assert xml.count('PAGEREF ') == 10
	output := os.getenv('MARKDOCX_TEST_WORD_DIR')
	if output != '' {
		if os.getenv('MARKDOCX_CHECK_WORD_PAGES') == '1' {
			started := C.vmd_word_now()
			checked := word_calibrated(doc, w.resources(), true)!
			println('Word pagination seconds: ${C.vmd_word_now() - started}')
			if os.getenv('MARKDOCX_WORD_FAILURES') == '1' {
				check_word_failures(doc, w.resources(), output)!
				retried := word_calibrated(doc, w.resources(), true)!
				assert word_part(retried, 'word/document.xml')! == word_part(checked, 'word/document.xml')!
				save_word_copy(os.join_path(output, '恢复后校准.docx'), retried, [])!
			}
			save_word_copy(os.join_path(output, '校准采购报告.docx'), checked, [])!
		}
		save_word_copy(os.join_path(output, '自然分页.docx'), data, [])!
		os.write_file(os.join_path(output, '自然分页.md'), src)!
	}
}

fn test_word_calibration_validation() ! {
	doc := voffice.Document{
		blocks: [
			voffice.Block{ bookmark: 3, page_label: '1' },
			voffice.Block{ kind: .section, layout: voffice.Section{ roman: 2, restart: 1 } },
			voffice.Block{ bookmark: 1, page_label: 'i' },
		]
	}
	next := word_apply_pages(doc, ['4', '2'])!
	assert next.blocks.map(it.page_label) == ['4', '', 'ii']
	assert doc.blocks.map(it.page_label) == ['1', '', 'i']
	for invalid in [['4'], ['4', '0'], ['4', '2', '1'], ['4', '2x']] {
		if _ := word_apply_pages(doc, invalid) {
			assert false, 'Unexpected Word page response'
		}
	}
}

fn check_word_failures(doc voffice.Document, resources voffice.Resources, output string) ! {
	source := $embed_file('docx_pages.applescript').to_string()
	expected := word_part(voffice.export_docx(doc, resources)!, 'word/document.xml')!
	for reason in ['denied', 'timeout'] {
		script := if reason == 'denied' {
			source.replace('if exists document tmpName', 'error number -1743\nif exists document tmpName')
		} else {
			source.replace('repaginate d', 'delay 30\nrepaginate d')
		}
		start := C.vmd_word_now()
		word_calibration_run(doc, resources, true, script, 5) or {
			elapsed := C.vmd_word_now() - start
			println('${reason} returned ${err.msg()} after ${elapsed} seconds')
			assert err.msg() == reason && elapsed < 12
			cancelled := word_fallback(doc, resources, '', reason, true, fn (_ string, _ string, _ string) bool {
				return false
			})!
			assert cancelled.len == 0
			direct := word_fallback(doc, resources, '', reason, true, fn (_ string, _ string, action string) bool {
				return action == '直接导出'
			})!
			assert word_part(direct, 'word/document.xml')! == expected
			save_word_copy(os.join_path(output, reason + '.docx'), direct, [])!
			continue
		}
		assert false, 'Expected calibration failure'
	}
}

fn test_word_recovery_only_accepts_private_job_markers() ! {
	root := os.join_path(os.temp_dir(), 'resume-test-' + rand.uuid_v4())
	os.mkdir(root, mode: 0o700)!
	defer { os.rmdir_all(root) or {} }
	id := rand.uuid_v4()
	name := 'mdx-' + id
	folder := os.join_path(root, name)
	os.mkdir(folder, mode: 0o700)!
	marker := os.join_path(folder, 'pending')
	path := os.join_path(folder, id + '.docx')
	assert word_pending_copy(root, name) == none
	os.write_file(marker, '')!
	assert (word_pending_copy(root, name) or { '' }) == path
	assert word_pending_copy(root, 'mdx-not-a-job') == none
	os.write_file(path, 'replacement')!
	assert word_pending_copy(root, name) == none
	assert os.read_file(path)! == 'replacement'
	os.rm(path)!
	os.chmod(folder, 0o755)!
	assert word_pending_copy(root, name) == none
	os.chmod(folder, 0o700)!
	os.write_file(marker, 'untrusted path')!
	assert word_pending_copy(root, name) == none
	os.rm(marker)!
	os.write_file(os.join_path(root, 'other'), '')!
	os.symlink(os.join_path(root, 'other'), marker)!
	assert word_pending_copy(root, name) == none
}

fn test_word_import_invalid_and_real_copies() ! {
	broken := os.join_path(os.temp_dir(), rand.uuid_v4() + '.docx')
	os.write_file(broken, 'not a document')!
	defer { os.rm(broken) or {} }
	if _ := word_import_source(broken, true) {
		assert false
	}
	assert (&Desktop{ read_only: true }).permits_document_action('import-word')
	if dir := os.getenv_opt('MARKDOCX_IMPORT_REPORTS') {
		for name in ['采购报告-高保真验收/采购报告-Word修改后.docx',
			'采购报告-自然分页/增补后.docx'] {
			path := os.join_path(dir, name)
			before := os.read_bytes(path)!
			report := word_import_source(path, true)!
			assert report.headings == 3 && report.images == 2 && report.tables == 1
			assert report.source.contains(if name.starts_with('采购报告-高') {
				'## 验收规范'
			} else {
				'## 验收标准'
			})
			if name.contains('增补后') {
				assert report.source.count('| 样品 |') == 55
				assert report.source.split_into_lines().filter(it.starts_with('| ')).len == 60
				assert report.source.contains('1850')
				assert report.source.contains('包装见第 3 页，存档见第 8 页，验收见第 6 页。')
				if out := os.getenv_opt('MARKDOCX_IMPORT_OUTPUT') {
					os.write_file(os.join_path(out, '长报告导入.md'), report.source)!
				}
			} else {
				assert report.source.contains('加厚纸箱')
			}
			build_preview(report.source)!
			assert before == os.read_bytes(path)!
		}
	}
}

fn test_word_import_displays_results_without_executing_fields() ! {
	path := os.join_path(os.temp_dir(), rand.uuid_v4() + '.docx')
	defer { os.rm(path) or {} }
	xml := '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>' +
		'<w:p><w:del><w:r><w:delText>原报价</w:delText></w:r></w:del>' +
		'<w:ins><w:r><w:rPr><w:b/></w:rPr><w:t>新</w:t></w:r><w:r><w:rPr><w:b/></w:rPr><w:t>报价</w:t></w:r></w:ins></w:p>' +
		'<w:p><w:r><w:instrText>PAGEREF MDX1</w:instrText><w:t>12</w:t></w:r></w:p>' +
		'<w:p><w:r><w:t>![文件](file:///tmp/x)</w:t></w:r></w:p></w:body></w:document>'
	mut z := szip.create_bytes(.best_speed)!
	defer { z.close() }
	z.open_entry('word/document.xml')!
	z.write_entry(xml.bytes())!
	z.close_entry()
	os.write_file_array(path, z.to_bytes()!)!
	report := word_import_source(path, true)!
	assert report.source.starts_with('原报价\n\n12\n\n')
	assert !report.source.contains('新报价') && !report.source.contains('PAGEREF')
	assert report.entries.len == 1
	assert report.entries[0].propose(report.source)!.starts_with('**新报价**')
	preview := build_preview(report.source)!
	assert preview.image_urls.len == 0
}

fn test_word_import_fidelity_roundtrip() ! {
	input := os.getenv('MARKDOCX_FIDELITY_INPUT')
	dir := os.getenv('MARKDOCX_FIDELITY_DIR')
	if input == '' || dir == '' { return }
	before := os.read_bytes(input)!
	report := word_import_source(input, true)!
	path := report.publish(dir, '采购报告')!
	assert report.publish(dir, '采购报告')! != path
	assert report.merges == 2
	assert report.assets.len == 1 && report.images == 2
	assert report.items == 5
	assert report.source.contains('3. 审批流程\n   1. 提交报价\n      1. 核实含税价\n   2. 确认付款\n4. 存档流程')
	store := JsonReviewStore{}
	entries := store.load(path)!.entries
	assert entries.len == 2
	assert entries[0].anchor.exact == '第二批交期'
	assert entries[1].anchor.exact == '七个工作日'
	assert entries[1].replacement == '五个工作日'
	mut app := &Desktop{}
	app.load_document(path, read_desktop_document(path)!)!
	accept_review(store, path, app.original, entries[1].id)!
	app.load_document(path, read_desktop_document(path)!)!
	app.source += '\n\n编辑后复核完成。\n'
	app.save_document()!
	reopened := read_desktop_document(path)!
	app.load_document(path, reopened)!
	assert app.source.contains('五个工作日')
	window := DesktopWindow{ review_store: store }
	window.load_review_entries(mut app)!
	assert app.review.entries.len == 2
	assert app.review.entries[1].state == .accepted
	mut w := WordDocument{ path: path, zh: true }
	doc := w.render(reopened.text)!
	data := voffice.export_docx(doc, w.resources())!
	save_word_copy(os.join_path(dir, 'roundtrip.docx'), data, [path])!
	xml := word_part(data, 'word/document.xml')!
	assert xml.contains('w:gridSpan') && xml.contains('w:vMerge')
	assert xml.count('<w:drawing>') == 2
	assert xml.count('<w:numPr>') == 5
	assert xml.contains('编辑后复核完成')
	assert os.read_bytes(input)! == before
}

fn test_word_import_comment_and_external_media() ! {
	path := os.join_path(os.temp_dir(), rand.uuid_v4() + '.docx')
	defer { os.rm(path) or {} }
	mut z := szip.create_bytes(.best_speed)!
	defer { z.close() }
	for name, part in {
		'document.xml':            '<w:document xmlns:w="urn:w"><w:body><w:p><w:r><w:t>交期</w:t></w:r><w:commentRangeStart w:id="4"/><w:r><w:t>交期</w:t></w:r><w:commentRangeEnd w:id="4"/><w:r><w:drawing><w:inline><w:blip w:embed="bad"/></w:inline></w:drawing></w:r></w:p></w:body></w:document>'
		'comments.xml':            '<w:comments xmlns:w="urn:w"><w:comment w:id="4" w:author="采购"><w:p><w:r><w:t>核对</w:t></w:r></w:p></w:comment></w:comments>'
		'_rels/document.xml.rels': '<Relationships><Relationship Id="bad" Type="urn:w/image" TargetMode="External" Target="media/x.png"/></Relationships>'
	} {
		z.open_entry('word/' + name)!
		z.write_entry(part.bytes())!
		z.close_entry()
	}
	os.write_file_array(path, z.to_bytes()!)!
	report := word_import_source(path, true)!
	assert report.media.len == 0 && report.assets.len == 0 && report.skipped == 1
	assert report.entries.len == 1
	assert report.entries[0].message == '核对'
	assert report.entries[0].author == '采购'
	assert report.entries[0].anchor.start == '交期'.len
	assert report.entries[0].anchor.exact == '交期'
}

fn test_word_native_threads() ! {
	dir := os.join_path(os.temp_dir(), rand.uuid_v4())
	os.mkdir(dir)!
	defer { os.rmdir_all(dir) or {} }
	src := '交期，交期七天。'
	mut w := WordDocument{}
	clean := w.render(src)!
	entries := [
		ReviewEntry{ kind: .comment, author: '采购 & 计划', message: '核对 <日期>', anchor: make_review_anchor(src, ui.TextViewRange{ start: 9, end: 15 })!, replies: [ReviewReply{ author: '法务', text: '收到。' }] },
		ReviewEntry{ kind: .replacement, author: '审批', replacement: '五天', anchor: make_review_anchor(src, ui.TextViewRange{ start: 15, end: 21 })! },
	]
	reviewed := w.reviewed(clean, src, entries)!
	data := voffice.export_docx(reviewed, w.resources())!
	copy := os.join_path(dir, 'review.docx')
	save_word_copy(copy, data, [])!
	back := word_import_source(copy, true)!
	assert back.source.trim_space() == src
	assert back.entries.len == 2
	assert back.entries[0].author == '采购 & 计划'
	assert back.entries[0].anchor.start == 9
	assert back.entries[0].replies[0].author == '法务'
	assert back.entries[1].author == '审批'
	assert back.entries[1].propose(back.source)!.trim_space() == '交期，交期五天。'
	xml := word_part(voffice.export_docx(clean, w.resources())!, 'word/document.xml')!
	assert !xml.contains('commentReference') && !xml.contains('<w:ins ')
	if _ := w.reviewed(clean, '失效', entries) {
		assert false
	}
}

fn test_word_purchase_review_exchange() ! {
	dir := os.getenv('MARKDOCX_REVIEW_DIR')
	if dir == '' { return }
	input := os.getenv('MARKDOCX_FIDELITY_INPUT')
	mut originals := [input]
	for name in ['edit', 'accept', 'reject', 'again'] {
		p := os.join_path(dir, name + '.docx')
		if os.exists(p) { originals << p }
	}
	for i, original in originals {
		report := word_import_source(original, true)!
		assert report.comments == 1
		assert report.entries[0].anchor.exact == '第二批交期'
		assert report.entries[0].author == '采购组'
		assert report.merges == 2 && report.images == 2
		if i > 0 {
			assert report.entries[0].replies[0].author == '财务组'
			assert report.entries[0].replies[0].text == '请确认到货。'
			if original.ends_with('/again.docx') {
				assert report.entries[0].replies.len == 2
				assert report.entries[0].replies[1].text == '已确认，可按新交期发货。'
				assert report.entries[0].replies[1].author != ''
			}
			if original.ends_with('/accept.docx') {
				assert report.source.contains('五个工作日') && report.entries.len == 1
			} else if original.ends_with('/reject.docx') {
				assert report.source.contains('七个工作日') && report.entries.len == 1
			} else {
				assert report.entries.any(it.anchor.exact == '七个工作日' && it.replacement == '五个工作日')
				assert report.entries.len >= 3
			}
		}
		path := report.publish(dir, '审阅采购')!
		store := JsonReviewStore{}
		add_review_reply(store, path, report.entries[0].id, ReviewReply{
			id:     rand.uuid_v4()
			author: if i == 0 {
				'财务组'
			} else {
				'采购组'
			}
			text:   if i == 0 { '请确认到货。' } else { '已核实。' }
		})!
		entries := store.load(path)!.entries
		mut w := WordDocument{ path: path, zh: true }
		source := '采购复核记录\n\n' + report.source
		clean := w.render(source)!
		reviewed := w.reviewed(clean, source, entries)!
		data := voffice.export_docx(reviewed, w.resources())!
		target := os.join_path(dir, 'export-' + os.file_name(original))
		save_word_copy(target, data, [original])!
		back := word_import_source(target, true)!
		assert back.entries.len == entries.len
		assert back.entries[0].replies.map(it.author) == entries[0].replies.map(it.author)
		assert back.entries[0].replies.map(it.text) == entries[0].replies.map(it.text)
		assert back.entries[0].anchor.exact == '第二批交期'
		assert back.entries.map(it.author) == entries.map(it.author)
	}
}

fn test_word_insert_delete_and_resolution() ! {
	src := '货款未结清'
	mut w := WordDocument{}
	doc := w.render(src)!
	entries := [
		ReviewEntry{ kind: .replacement, author: '甲', anchor: make_review_anchor(src, ui.TextViewRange{ start: 6, end: 9 })! },
		ReviewEntry{ kind: .replacement, author: '乙', replacement: '。', anchor: make_review_anchor(src, ui.TextViewRange{ start: 15, end: 15 })! },
		ReviewEntry{ kind: .comment, author: '甲', message: '核对', resolved_by: '乙', anchor: make_review_anchor(src, ui.TextViewRange{ start: 0, end: 6 })! },
	]
	data := voffice.export_docx(w.reviewed(doc, src, entries)!, w.resources())!
	copy := os.join_path(os.temp_dir(), rand.uuid_v4() + '.docx')
	defer { os.rm(copy) or {} }
	save_word_copy(copy, data, [])!
	back := word_import_source(copy, true)!
	assert back.entries.len == 3
	assert back.entries[0].resolved_by == 'Word'
	assert back.entries[1].anchor.exact == '未' && back.entries[1].replacement == ''
	assert back.entries[2].anchor.start == 15 && back.entries[2].replacement == '。'
	conflict := w.reviewed(doc, src, [entries[0], entries[0]])!
	if _ := voffice.export_docx(conflict, w.resources()) {
		assert false
	}
}

fn test_return_merge_roundtrip() ! {
	dir := os.getenv('MARKDOCX_MERGE_DIR')
	if dir == '' { return }
	old_home := os.getenv('HOME')
	os.setenv('HOME', os.join_path(dir, 'home'), true)
	defer { os.setenv('HOME', old_home, true) }
	path := os.join_path(dir, 'gui', '采购报告.md')
	src := os.read_file(path)!
	store := JsonReviewStore{}
	entries := store.load(path)!.entries
	mut w := WordDocument{ path: path, zh: true }
	doc := w.render(src)!
	copy := os.join_path(dir, 'baseline.docx')
	if !os.exists(copy) {
		token := rand.uuid_v4()
		data := voffice.export_docx(w.reviewed(doc, src, entries)!, voffice.Resources{ ...w.resources(), return_id: token })!
		save_word_copy(copy, data, [path])!
	}
	exported := word_import_source(copy, true)!
	save_return_base(path, src, copy, exported.return_id, entries, true)!
	for name in ['baseline', 'edited', 'accepted', 'rejected', 'reply'] {
		p := os.join_path(dir, name + '.docx')
		if !os.exists(p) { continue }
		report := word_import_source(p, true)!
		base := load_return_base(path, report.return_id)!
		before := DecisionPoint{ text: '本地备注\n\n' + src.replace('加厚纸箱', '本地纸箱'), entries: entries }
		plan := compare_return(base, before, report, true)!

		if name == 'baseline' {
			assert plan.items.len == 0
			continue
		}
		result := plan.apply(before, []int{len: plan.items.len, init: 1})!
		assert result.text.contains('本地纸箱')
		assert result.text.starts_with('本地备注')
		if name == 'edited' {
			assert result.text.contains('提交正式报价')
			assert result.text.contains('季度归档')
			assert result.text.contains('本地纸箱')
			assert result.entries[0].anchor.locate(result.text) != none
		}
		if name == 'accepted' {
			assert result.text.contains('五个工作日') && result.entries[1].state == .accepted
		}
		if name == 'rejected' {
			assert result.text == before.text && result.entries[1].state == .rejected
		}
		if name == 'reply' {
			assert result.entries[0].replies.len == 2
		}
	}
}

fn test_return_three_way_conflict_and_undo() ! {
	src := '采购清单\n\n报价 1200 元，交期七天。\n\n复核中。\n'
	local := src.replace('1200', '1300')
	base := ReturnBase{ source: src, word: src, sent: []ReviewEntry{} }
	point := DecisionPoint{ text: local }
	remote := src.replace('七天', '五天').replace('复核中', '复核完成')
	plan := compare_return(base, point, WordImport{ source: remote }, true)!
	assert plan.items.len == 2 && !plan.items[0].conflict
	assert !plan.items[0].batch_safe()
	assert plan.items[1].batch_safe()
	assert plan.apply(point, [1, 2])!.text == local.replace('七天', '五天')
	clash := compare_return(base, point, WordImport{ source: src.replace('1200', '1400') }, true)!
	assert clash.items.len == 1 && clash.items[0].conflict
	mixed := WordImport{ source: src.replace('1200', '1400').replace('复核中', '完成') }
	combined := compare_return(base, point, mixed, true)!
	assert combined.items.map(it.batch_safe()) == [false, true]
	assert combined.apply(point, [0, 1])!.text == local.replace('复核中', '完成')
	decided := combined.apply(point, [2, 1])!
	assert compare_return(base, decided, mixed, true)!.items.len == 0
	shifted := WordImport{ source: src.replace('1200', '120000').replace('复核中', '已签字') }
	both := compare_return(base, point, shifted, true)!
	assert both.items[0].conflict
	partial := both.apply(point, [1, 2])!
	assert partial.text.contains('120000') && !partial.text.contains('130000')
	independent := WordImport{ source: src.replace('七天', '七天内') }
	updated := compare_return(base, point, independent, true)!.apply(point, [1])!
	assert updated.text.contains('1300 元，交期七天内')
	assert compare_return(base, updated, independent, true)!.items.len == 0
	assert compare_return(base, partial, shifted, true)!.items.len == 0
	assert clash.apply(point, [0])! == point
	assert clash.apply(point, [2])!.text == local
	assert clash.apply(point, [1])!.text == src.replace('1200', '1400')
}

fn check_return_resume_history(base ReturnBase, report WordImport, start DecisionPoint, partial DecisionPoint) ! {
	path := os.join_path(os.temp_dir(), rand.uuid_v4() + '.md')
	store := JsonReviewStore{}
	defer {
		os.rm(path) or {}
		os.rm(store.path(path)) or {}
	}
	os.write_file(path, start.text)!
	mut history := DecisionHistory{}
	mut current := start
	initial_count := compare_return(base, start, report, true)!.items.len
	for i, count in [1, 0, 1, initial_count, 1, 0] {
		mut next := DecisionPoint{}
		if i < 2 {
			next = if i == 0 {
				partial
			} else {
				compare_return(base, current, report, true)!.apply(current, [1])!
			}
			history.push(ReviewDecision{ path: path, before: current, after: next })
		} else if i < 4 {
			step := history.undo.pop()
			assert step.after == current
			next = step.before
			history.redo << step
		} else {
			step := history.redo.pop()
			assert step.before == current
			next = step.after
			history.undo << step
		}
		commit_decision(store, path, read_desktop_document(path)!, store.load(path)!, next)!
		current = DecisionPoint{ text: read_desktop_document(path)!.text, entries: store.load(path)!.entries }
		assert current == next
		remaining := compare_return(base, current, report, true)!
		assert remaining.skipped == 0 && remaining.items.len == count
	}
}

fn test_word_table_fixture() ! {
	dir := os.getenv('MARKDOCX_TABLE_DIR')
	if dir == '' { return }
	home := os.getenv('HOME')
	os.setenv('HOME', os.join_path(dir, 'home'), true)
	defer { os.setenv('HOME', home, true) }
	path := os.join_path(dir, 'gui', '采购报告.md')
	copy := os.join_path(dir, 'purchase.docx')
	if !os.exists(copy) {
		text := os.read_file(os.join_path(dir, 'raw.md'))!
		mut g := return_grids(text)![0]
		for r in 1 .. 4 {
			g.execute(r, 4, GridCommand{ op: 'formula', formula: '=C${r + 1}*D${r + 1}' })!
		}
		g.execute(4, 4, GridCommand{ op: 'formula', formula: '=SUM(E2:E4)' })!
		src, _ := g.store(text, 0, 0)!
		os.write_file(path, src)!
		mut w := WordDocument{ path: path, zh: true }
		doc := w.render(src)!
		token := rand.uuid_v4()
		save_word_copy(copy, voffice.export_docx(doc, voffice.Resources{ ...w.resources(), return_id: token })!, [path])!
		save_return_base(path, src, copy, token, [], true)!
	}
	for name in ['purchase', 'price', 'insert', 'delete', 'merge', 'split', 'combo', 'drop', 'bad'] {
		file := os.join_path(dir, name + '.docx')
		if !os.exists(file) { continue }
		report := word_import_source(file, true)!
		mut base := load_return_base(path, report.return_id)!
		if name == 'split' {
			merged := word_import_source(os.join_path(dir, 'merge.docx'), true)!
			initial := DecisionPoint{ text: base.source }
			adopted := compare_return(base, initial, merged, true)!.apply(initial, [1])!
			base = ReturnBase{ source: adopted.text, word: merged.source }
		}
		mut g := return_grids(base.source)![0]
		g.cells[1][3] = '130'
		g.calculate()!
		local, _ := g.store(base.source, 0, 0)!
		before := DecisionPoint{ text: local }
		plan := compare_return(base, before, report, true)!
		eprintln('${name} ${plan.items.map(it.label)} ${plan.skipped}')
		if name == 'purchase' {
			assert plan.items.len == 0
			continue
		}
		assert plan.items.len > 0
		if name == 'bad' {
			if _ := plan.apply(before, []int{len: plan.items.len, init: 1}) {
				assert false
			}
			continue
		}
		after := plan.apply(before, []int{len: plan.items.len, init: 1})!
		result := return_grids(after.text)![0]
		eprintln(result.spec.formulas)
		eprintln(result.cells)
		assert result.spec.valid()
		if name in ['drop', 'delete', 'combo'] {
			repeated := compare_return(base, after, report, true)!
			assert repeated.skipped == 0 && repeated.items.len == 0
		}
		if name == 'insert' || name == 'combo' {
			assert result.spec.formulas['F6'] == '=SUM(F2:F5)'
			assert result.spec.formulas['F4'] == '=D4*E4'
			assert result.cells[5][5] == if name == 'combo' { '1630' } else { '1530' }
		}
		if name == 'combo' {
			assert plan.items.len == 3 && plan.items[2].conflict
			for choices in [[1, 0, 0], [0, 1, 0], [1, 1, 0]] {
				partial := plan.apply(before, choices)!
				remaining := compare_return(base, partial, report, true)!
				assert remaining.skipped == 0
				assert remaining.items.len == choices.filter(it == 0).len
				assert remaining.items.last().conflict
				done := remaining.apply(partial, []int{len: remaining.items.len, init: 1})!
				assert return_grids(done.text)![0].cells == result.cells
				assert return_grids(done.text)![0].spec == result.spec
			}
			kept := plan.apply(before, [1, 1, 2])!
			assert return_grids(kept.text)![0].cells[5][5] == '1530'
			check_return_resume_history(base, report, before, kept)!
			os.write_file(os.join_path(dir, 'local.md'), before.text)!
			os.write_file(os.join_path(dir, 'expected.md'), after.text)!
			mut w := WordDocument{ path: path, zh: true }
			doc := w.render(after.text)!
			save_word_copy(os.join_path(dir, 'merged-report.docx'), voffice.export_docx(doc, w.resources())!, [path])!
		}
		if name == 'drop' {
			assert result.spec.rows == 4 && result.cells[3][4] == '1400'
			assert result.spec.formulas['E4'] == '=SUM(E2:E3)'
		}
		if name == 'delete' {
			assert result.spec.cols == 4 && result.spec.formulas['D2'] == '=B2*C2'
			assert result.cells[4][3] == '1500'
		}
		if name == 'split' {
			assert plan.items.len == 1
			assert result.spec.spans.len == 0
			assert result.cells[1][0] == '加厚纸箱' && result.cells[1][1] == '大号'
		}
		if name == 'price' {
			assert plan.items.any(it.conflict)
			assert result.cells[1][3] == '140' && result.cells[1][4] == '1400'
			assert result.cells[4][4] == '1600'
		}
		if name == 'merge' {
			assert result.spec.spans.len > 0
		}
	}
}

fn test_return_table_three_way() ! {
	src := '| 商品 | 单价 | 数量 | 金额 |\n| --- | --- | --- | --- |\n| 茶 | 120 | 2 | 240 |\n| 咖啡 | 20 | 3 | 60 |\n| 合计 |  |  | 300 |'
	mut g := return_grids(src)![0]
	g.execute(1, 3, GridCommand{ op: 'formula', formula: '=B2*C2' })!
	g.execute(2, 3, GridCommand{ op: 'formula', formula: '=B3*C3' })!
	g.execute(3, 3, GridCommand{ op: 'formula', formula: '=SUM(D2:D3)' })!
	original, _ := g.store(src, 1, 1)!
	g.cells[1][1] = '130'
	g.calculate()!
	local, _ := g.store(src, 1, 1)!
	base := ReturnBase{ source: original, word: src }
	point := DecisionPoint{ text: local }
	remote := '| 商品 | 备注 | 单价 | 数量 | 金额 |\n| --- | --- | --- | --- | --- |\n| 茶 | A | 140 | 2 | 240 |\n| 水 | B | 10 | 1 | 10 |\n| 咖啡 | C | 20 | 3 | 60 |\n| 合计 |  |  |  | 300 |'
	plan := compare_return(base, point, WordImport{ source: remote }, true)!
	assert plan.items.len == 3
	check_return_resume_history(base, WordImport{ source: remote }, point, plan.apply(point, [
		1,
		1,
		0,
	])!)!
	assert plan.items[2].conflict
	assert plan.apply(point, [0, 0, 0])! == point
	full := plan.apply(point, [1, 1, 1])!
	result := return_grids(full.text)![0]
	assert result.cells[4][4] == '350'
	assert result.spec.formulas['E5'] == '=SUM(E2:E4)'
	assert result.spec.formulas['E4'] == '=C4*D4'
	part := return_grids(plan.apply(point, [1, 2, 2])!.text)![0]
	assert part.cells[4][3] == '330'
	for choices in [[1, 0, 0], [0, 1, 0], [1, 1, 0]] {
		partial := plan.apply(point, choices)!
		remaining := compare_return(base, partial, WordImport{ source: remote }, true)!
		assert remaining.items.len == choices.filter(it == 0).len
		assert remaining.items.last().conflict
		done := remaining.apply(partial, []int{len: remaining.items.len, init: 1})!
		assert return_grids(done.text)![0].cells == result.cells
		assert return_grids(done.text)![0].spec == result.spec
	}
	amended := plan.apply(point, [1, 0, 0])!.text.replace('| 水 | 10 |', '| 水 | 12 |')
	recheck := compare_return(base, DecisionPoint{ text: amended }, WordImport{ source: remote }, true)!
	assert recheck.items.any(it.local == '12' && it.remote == '10' && it.conflict && it.base == '')
	for key in ['茶', '本地商品'] {
		unrelated := plan.apply(point, [1, 0, 0])!.text.replace('| 水 |', '| ' + key + ' |')
		unmatched := compare_return(base, DecisionPoint{ text: unrelated }, WordImport{ source: remote }, true)!
		assert unmatched.items.len == 0 && unmatched.skipped == 1
	}
	assert part.spec.formulas['D4'] == '=B4*C4'
	assert return_formula('=SUM(D2:D4)', [0, -1, 1, 2, 3], [0, 1, 2, 3])! == '=SUM(D2:D3)'
	if _ := return_formula('=D2+1', [0, -1, 1, 2, 3], [0, 1, 2, 3]) {
		assert false
	}
}

fn test_return_object_fixture() ! {
	dir := os.getenv('MARKDOCX_OBJECT_DIR')
	if dir == '' { return }
	home := os.getenv('HOME')
	os.setenv('HOME', os.join_path(dir, 'home'), true)
	defer { os.setenv('HOME', home, true) }
	path := os.join_path(dir, '采购报告.md')
	src := os.read_file(os.join_path(@VMODROOT, 'desktop', 'tests', 'purchase-report-office.md'))!
	for name in ['包装.png', '存档.png'] {
		os.cp(os.join_path(@VMODROOT, 'assets', 'markdocx-128.png'), os.join_path(dir, name))!
	}
	os.cp(os.join_path(@VMODROOT, 'assets', 'terminal_preview.png'), os.join_path(dir, '本地.png'))!
	local := src.replace('包装.png', '本地.png')
	os.write_file(path, local)!
	copy := os.join_path(dir, 'out.docx')
	if !os.exists(copy) {
		mut w := WordDocument{ path: path, zh: true }
		doc := w.render(src)!
		token := rand.uuid_v4()
		save_word_copy(copy, voffice.export_docx(doc, voffice.Resources{ ...w.resources(), return_id: token })!, [path])!
		save_return_base(path, src, copy, token, [], true)!
	}
	incoming := os.join_path(dir, 'mdx-object-return.docx')
	if !os.exists(incoming) { return }
	report := word_import_source(incoming, true)!
	save_return_base(path, src, copy, report.return_id, [], true)!
	base := load_return_base(path, report.return_id)!
	before := DecisionPoint{ text: local }
	plan := compare_return_at(base, before, report, true, path)!
	eprintln('OBJECT ${plan.items.map(it.label)} skip ${plan.skipped}')
	assert plan.items.len == 4
	assert plan.items[0].asset != '' && plan.items[0].conflict
	assert plan.items[0].pictures.len == 3 && plan.items[0].pictures.all(it != '')
	choices := [1, 1, 1, 1]
	assert plan.apply(before, [2, 2, 2, 2])! == before
	assert plan.skipped == 0
	first := local_objects(local)!.filter(it.url == '本地.png')[0]
	moved, _ := move_local_image(local, first, local.index('右侧为存档示意图')?, true)!
	shifted := DecisionPoint{ text: moved }
	relocated := compare_return_at(base, shifted, report, true, path)!
	assert relocated.items.len == 4
	output := relocated.apply(shifted, choices)!
	assert output.text.contains('图 2　新版包装')
	assert output.text.contains('参见 [图 1](#vmd-ref-archive)')
	assert output.text.index('存档.png')? < output.text.index('assets/' + plan.items[0].asset)?
	partial := plan.apply(before, [2, 1, 0, 0])!
	assert partial.text.contains('本地.png')
	assert compare_return_at(base, partial, report, true, path)!.items.len == 3
	after := plan.apply(before, choices)!
	plan.publish_images(report, choices, path)!
	assert after.text.contains('assets/' + plan.items[0].asset)
	assert after.text.contains('图 1　新版包装')
	assert after.text.contains('[图 1　新版包装](#vmd-ref-pack)')
	assert after.text.contains('参见 [图 2](#vmd-ref-archive)')
	assert after.text.contains('[PAGE](#vmd-page-archive)')
	assert after.text.contains('存档.png')
	assert after.text.contains('data-vmd-wrap="left"')
	assert compare_return_at(base, after, report, true, path)!.items.len == 0
	os.write_file(os.join_path(dir, 'expected.md'), after.text)!
	mut w := WordDocument{ path: path, zh: true }
	doc := w.render(after.text)!
	os.write_file_array(os.join_path(dir, 'result.docx'), voffice.export_docx(doc, w.resources())!)!
}

fn test_return_standalone_picture() ! {
	dir := os.join_path(os.temp_dir(), 'mdx-object-' + rand.uuid_v4())
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'report.md')
	file := os.join_path(dir, 'photo.png')
	src := '<img src="photo.png" alt="产品外观" width="128">'
	mut imports := []WordImport{}
	for name in ['markdocx-128.png', 'desktop_preview.png'] {
		os.cp(os.join_path(@VMODROOT, 'assets', name), file)!
		mut w := WordDocument{ path: path, zh: true }
		doc := w.render(src)!
		copy := os.join_path(dir, name + '.docx')
		os.write_file_array(copy, voffice.export_docx(doc, w.resources())!)!
		imports << word_import_source(copy, true)!
	}
	os.cp(os.join_path(@VMODROOT, 'assets', 'terminal_preview.png'), file)!
	base := ReturnBase{ source: src, word: imports[0].source }
	point := DecisionPoint{ text: src }
	report := imports[1]
	plan := compare_return_at(base, point, report, true, path)!
	assert plan.items.len == 1 && plan.items[0].conflict
	plan.publish_images(report, [2], path)!
	dest := os.join_path(dir, 'assets', plan.items[0].asset)
	assert !os.exists(dest)
	os.mkdir(os.dir(dest))!
	os.write_file(dest, 'keep')!
	if _ := plan.publish_images(report, [1], path) {
		assert false
	}
	assert os.read_file(dest)! == 'keep'
	os.rm(dest)!
	plan.publish_images(report, [1], path)!
	assert os.read_bytes(dest)! == report.assets[plan.items[0].asset]
	after := plan.apply(point, [1])!
	assert after.text.contains('width="128"')
	assert compare_return_at(base, after, report, true, path)!.items.len == 0
}

fn test_return_reference_conflict() ! {
	src := '<!-- vmd-d1:fig:a:1 -->\n\n图 1　甲\n\n<!-- vmd-d1:fig:b:2 -->\n\n图 2　乙\n\n<!-- vmd-d1:fig:c:3 -->\n\n图 3　丙\n\n见[图 1](#vmd-ref-a)'
	local := src.replace('[图 1](#vmd-ref-a)', '[图 3](#vmd-ref-c)')
	old := WordObject{ pattern: '见\ufffc', codes: [' REF MDX1 '], text: '见图 1' }
	base := ReturnBase{ source: src, word: '见图 1', objects: [old] }
	report := WordImport{
		source:  '见图 1'
		objects: [WordObject{ bookmark: 'MDX1' }, WordObject{ bookmark: 'MDX2' },
			WordObject{ ...old, codes: [' REF MDX2 '] }]
	}
	point := DecisionPoint{ text: local }
	plan := compare_return(base, point, report, true)!
	assert plan.items.len == 1 && plan.items[0].conflict
	assert plan.apply(point, [1])!.text.ends_with('见[图 2](#vmd-ref-b)')
	assert plan.apply(point, [2])! == point
	ambiguous := WordImport{ ...report, objects: report.objects.repeat(2) }
	assert compare_return(base, point, ambiguous, true)!.items.len == 0
}

fn test_structure_purchase_report() ! {
	dir := os.getenv('MARKDOCX_STRUCTURE_DIR')
	if dir == '' { return }
	home := os.getenv('HOME')
	os.setenv('HOME', os.join_path(dir, 'home'), true)
	defer { os.setenv('HOME', home, true) }
	path := os.join_path(dir, '采购报告.md')
	for name in ['包装.png', '存档.png'] {
		os.cp(os.join_path(@VMODROOT, 'assets', 'markdocx-128.png'), os.join_path(dir, name))!
	}
	text := os.read_file(os.join_path(@VMODROOT, 'desktop', 'tests', 'purchase-report-office.md'))!
	src, _ := refresh_fields(text + '\n\n<!-- vmd-d1:title:delivery: -->\n\n## 交付计划\n\n货到后请核验装箱单。\n\n请在三日内签收。\n\n1. 清点货物\n2. 签收确认\n\n<!-- vmd-d1:title:proof: -->\n\n### 随货清单\n\n保留验收记录。\n', 0, '', true)!
	copy := os.join_path(dir, 'out.docx')
	if !os.exists(copy) {
		mut w := WordDocument{ path: path, zh: true }
		doc := w.render(src)!
		token := rand.uuid_v4()
		save_word_copy(copy, voffice.export_docx(doc, voffice.Resources{ ...w.resources(), return_id: token })!, [path])!
	}
	exported := word_import_source(copy, true)!
	// Resolve the same canonical path as the native file picker on the first run.
	if !os.exists(path) { os.write_file(path, src)! }
	save_return_base(path, src, copy, exported.return_id, [], true)!
	os.write_file(os.join_path(dir, 'source.md'), src)!
	incoming := os.join_path(dir, 'mdx-structure-return.docx')
	if !os.exists(incoming) { return }
	report := word_import_source(incoming, true)!
	base := load_return_base(path, report.return_id)!
	moved := reorder_return_chapters(src, ['@acceptance', '@delivery', '@prices'])!
	local, _ := refresh_fields(moved.replace('保留验收记录。', '保留验收记录。\n\n仓库已确认本地备注。'), 0, '', true)!
	os.write_file(path, local)!
	os.write_file(os.join_path(dir, 'local.md'), local)!
	before := DecisionPoint{ text: local }
	plan := compare_return_at(base, before, report, true, path)!
	eprintln('STRUCTURE ${plan.items.map(it.label)} skip ${plan.skipped}')
	for item in plan.items {
		eprintln('${item.label} ${item.local.limit(80)} -> ${item.remote.limit(80)}')
	}
	assert plan.items.len == 5
	assert plan.items[0].conflict
	if os.getenv('MARKDOCX_TEST_RETURN_PANEL') == '1' {
		data := json2.encode(plan.items.map(it.preview()))
		assert C.mdx_test_structure_panel(data.str)
		eprintln('AppKit structure comparison passed')
	}
	keep := plan.apply(before, [2, 1, 1, 1, 1])!
	assert plan.items.map(it.batch_safe()) == [false, true, true, true, true]
	assert plan.apply(before, [0, 1, 1, 1, 1])! == keep
	os.write_file(os.join_path(dir, 'partial.md'), keep.text)!
	assert return_chapters(keep.text)!.map(it.id) == ['report', 'acceptance', 'delivery', 'proof',
		'prices']
	check_return_resume_history(base, report, before, keep)!
	after := plan.apply(before, [1, 1, 1, 1, 1])!
	assert return_chapters(after.text)!.map(it.id) == ['report', 'prices', 'acceptance', 'delivery',
		'proof']
	assert after.text.contains('#### 随货清单')
	assert after.text.contains('仓库已确认本地备注。')
	assert after.text.contains('4. 清点货物\n5. 签收确认')
	assert after.text.contains('<u>***货到后请核验装箱单。***</u>')
	assert after.text.contains('[验收标准](#vmd-ref-acceptance)')
	assert after.text.index('[供应商报价]')? < after.text.index('[验收标准]')?
	assert after.text.index('## 供应商报价')? < after.text.index('| 分类 |')?
	assert after.text.index('## 验收标准')? < after.text.index('存档.png')?
	assert format_notes(after.text).len == 1
	os.write_file(os.join_path(dir, 'expected.md'), after.text)!
	repeated := compare_return_at(base, after, report, true, path)!
	eprintln('AGAIN ${repeated.items.map(it.label)} skip ${repeated.skipped}')
	assert repeated.items.len == 0
	mut w := WordDocument{ path: path, zh: true }
	doc := w.render(after.text)!
	bytes := voffice.export_docx(doc, w.resources())!
	os.write_file_array(os.join_path(dir, 'result.docx'), bytes)!
	xml := word_part(bytes, 'word/document.xml')!
	assert xml.contains(' REF MDX5 ') && xml.contains(' REF MDX6 ') && xml.contains(' PAGEREF MDX4 ')
	assert xml.contains('<w:b/><w:i/><w:u w:val="single"/>')
	assert xml.contains('w:left="480"') && xml.contains('w:sz w:val="28"')
}

fn test_return_order_keeps_local_subtree_and_review() ! {
	src := '# 甲\n\n甲正文\n\n## 子项\n\n子项正文\n\n# 乙\n\n乙正文\n\n# 丙\n\n丙正文'
	local := '# 甲\n\n甲正文\n\n## 子项\n\n仓库备注\n\n# 丙\n\n丙正文\n\n# 乙\n\n乙正文'
	word := '# 乙\n\n乙正文\n\n# 甲\n\n甲正文\n\n## 子项\n\n子项正文\n\n# 丙\n\n丙正文'
	a := WordParagraph{ level: 1, body: '甲', line: '# 甲' }
	b := WordParagraph{ level: 1, body: '乙', line: '# 乙' }
	c := WordParagraph{ level: 1, body: '丙', line: '# 丙' }
	sub := WordParagraph{ level: 2, body: '子项', line: '## 子项' }
	base := ReturnBase{ source: src, word: src, paragraphs: [a, sub, b, c] }
	incoming := WordImport{ source: word, paragraphs: [b, a, sub, c] }
	at := local.index('仓库备注')?
	note := ReviewEntry{ id: 'note', kind: .comment, anchor: make_review_anchor(local, ui.TextViewRange{ start: at, end: at + '仓库备注'.len })! }
	point := DecisionPoint{ text: local, entries: [note] }
	plan := compare_return(base, point, incoming, true)!
	assert plan.items.len == 1 && plan.items[0].conflict
	assert plan.apply(point, [0])! == point
	assert plan.apply(point, [2])! == point
	result := plan.apply(point, [1])!
	assert result.text == word.replace('子项正文', '仓库备注')
	assert result.entries[0].anchor.locate(result.text)?.start == result.text.index('仓库备注')?
	assert compare_return(base, result, incoming, true)!.items.len == 0
}

fn test_return_style_and_font_can_be_chosen_separately() ! {
	src := '交付说明'
	local := ParagraphDesign{ left: 12, after: 10 }.comment() + '\n\n**交付说明**'
	original := WordParagraph{ line: src, body: src }
	target := WordParagraph{ line: '<u>交付说明</u>', body: '<u>交付说明</u>', design: ParagraphDesign{ left: 24, leading: 1.5 } }
	base := ReturnBase{ source: src, word: src, paragraphs: [original] }
	point := DecisionPoint{ text: local }
	report := WordImport{ source: target.line, paragraphs: [target] }
	plan := compare_return(base, point, report, true)!
	assert plan.items.len == 2 && plan.items.all(it.conflict)
	result := plan.apply(point, [2, 1])!
	assert result.text.ends_with('**交付说明**')
	assert format_notes(result.text)[0].design == ParagraphDesign{ left: 24, after: 10, leading: 1.5 }
	both := plan.apply(point, [1, 1])!
	assert both.text.ends_with(target.body)
	assert compare_return(base, both, report, true)!.items.len == 0
}

fn test_bulk_return_guards() {
	cell := ReturnItem{ table: 0, base: '1200', local: '1200', remote: '1400', grid: ReturnGridEdit{ kind: .value } }
	assert cell.batch_safe()
	for kind in [ReturnGridKind.delete_row, .delete_col, .merge, .split, .insert_col, .insert_row] {
		edit := ReturnItem{ ...cell, grid: ReturnGridEdit{ kind: kind } }
		assert !edit.batch_safe()
	}
	for item in [ReturnItem{ ...cell, remote: '' }, ReturnItem{ ...cell, local: '1300' },
		ReturnItem{ ...cell, conflict: true }, ReturnItem{ ...cell, dismiss: true },
		ReturnItem{ ...cell, existing: 'pending' }] {
		assert !item.batch_safe()
	}
	mut plan := ReturnPlan{ zh: true, skipped: 3 }
	plan.checkpoint('导入', 'Import')
	plan.skipped += 2
	plan.checkpoint('表格', 'Tables')
	checks := plan.checks(WordImport{ complex_count: 2, margin_count: 1 })
	assert checks.contains('导入 · 跳过 3 项') && checks.contains('表格 · 跳过 2 项')
	assert checks.contains('页眉') && checks.contains('嵌入对象')
}

fn test_word_flattened_caption_needs_original_identity() {
	prior := WordObject{ bookmark: 'MDX2', text: '图 1　包装', codes: ['SEQ 图'] }
	flat := WordObject{ bookmark: 'MDX2', text: '图 1　新包装' }
	assert (flat.returned_caption(prior) or { '' }) == '新包装'
	for wrong in [WordObject{ ...flat, bookmark: 'MDX4' },
		WordObject{ ...flat, text: '表 1　包装' }, WordObject{ ...flat, text: '图 10　包装' }] {
		assert wrong.returned_caption(prior) == none
	}
}
