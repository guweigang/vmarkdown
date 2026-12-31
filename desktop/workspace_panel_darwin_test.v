module main

fn test_collaboration_widths_and_state() {
	mut a := Desktop{ sidebar_visible: true }
	b := Desktop{}
	for w in [550.0, 690.0, 1170.0] {
		a.sidebar_tab = .review
		body := a.document_width(w)
		for tab in [SidebarTab.versions, .agent, .review] {
			a.sidebar_tab = tab
			assert a.document_width(w) == body
			assert w - body >= 274 && body >= 230
			a.sidebar_offsets[int(tab)] = f64(int(tab) + 1)
			assert b.sidebar_offsets[int(tab)] == 0
		}
	}
	assert a.sidebar_offsets[int(SidebarTab.review)] != a.sidebar_offsets[int(SidebarTab.versions)]
	assert !SidebarTab.properties.workspace_panel()
}

fn test_markdown_clears_version_rows() {
	mut a := Desktop{ path: '采购报告.md', version_rows: [VersionEvent{ who: '采购主管' }], version_error: '旧版本' }
	a.refresh_versions()
	assert a.version_rows.len == 0
	assert a.version_error == ''
}
