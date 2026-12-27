module main

import os
import compress.szip
import rand
import voffice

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
	assert xml.contains('cx="1828800" cy="1219200"')
	assert xml.contains('w:framePr w:w="2880"')
	assert xml.contains('w:framePr w:w="2600"')
	assert xml.contains(' REF MDX3 ')
	assert xml.count(' TOC ') == 3
	assert !xml.contains('w:dirty=')
	assert !word_part(data, 'word/settings.xml')!.contains('updateFields')
	assert !word_part(data, 'word/footer2.xml')!.contains('w:dirty=')
	for key, expected in {'_Toc71': '1', '_Toc73': '2', '_Toc75': '1', '_Toc72': '1', '_Toc74': '2', '_Toc76': '1', 'MDX6': '1'} {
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
	for i, marker in ['<img src="包装', '<!-- vmd-d1:title:acceptance', '<img src="存档', '<!-- vmd-d1:title:prices'] {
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
