module main

enum UiText {
	none
	file
	quit
	help
	about
	about_back
	about_version
	view
	appearance
	language
	system
	light
	dark
	new_tab
	open
	open_recent_files
	clear_recent_files
	document_tab_limit
	document_buffer_limit
	document_size_limit
	document_changed_open
	directory_entry_limit
	directory_depth_limit
	open_directory
	toggle_files
	hide_files
	show_files
	show_file_in_tree
	workspace_more
	workspace_search
	workspace_search_placeholder
	workspace_search_no_folder
	workspace_search_running
	workspace_search_failed
	workspace_search_empty
	workspace_search_count
	workspace_search_hidden_match
	close_search
	directory_tree
	empty_directory
	directory_failed
	save
	close_tab
	close_other_tabs
	close_tabs_left
	close_tabs_right
	source
	rendered_editor
	visual_edit_source
	read_mode
	toggle_sidebar
	back_to_reference
	open_markdown
	save_markdown
	markdown_source
	saved
	copied
	copy_failed
	untitled
	already_open
	discard_question
	discard_details
	discard_window_details
	discard
	cancel
	resize_sidebar
	resize_directory
	hide_sidebar
	show_sidebar
	copy_document
	selection_copy
	selection_bold
	selection_italic
	selection_text_underline
	selection_strike
	selection_code
	selection_comment
	selection_suggest
	selection_underline
	selection_block
	table_actions
	table_row_above
	table_row_below
	table_column_left
	table_column_right
	table_delete_row
	table_delete_column
	unsaved
	unsaved_tab
	character_count
	edit
	reference
	no_headings
	outline
	sidebar
	no_open_document
	next_tab
	previous_tab
	show_outline
	check_task
	uncheck_task
	undo
	redo
	cut
	paste
	select_all
	open_failed
	save_failed
	preview_failed
	editor_failed
	review_title
	review_show
	review_tracking
	review_tracking_label
	review_accept_to_save
	review_changes_saved
	review_select_accepted
	review_record_failed
	review_load_failed
	review_insert
	review_remove
	review_insert_at_caret
	review_add
	review_comment
	review_suggest
	review_author
	review_anonymous
	review_accept
	review_accepted
	review_reject
	review_rejected
	review_reload
	review_section_revisions
	review_section_comments
	review_section_comments_short
	review_section_marks
	review_empty_revisions
	review_empty_comments
	review_empty_marks
	review_reply
	review_post
	review_draft_failed
	review_delete_reply
	review_delete_reply_question
	review_delete_thread_detail
	review_locate
	review_delete
	review_delete_question
	review_delete_detail
	review_unlocated
	review_select
	review_edit_selection
	review_save_first
	review_unavailable
	review_version
	review_conflict
	review_changed
}

fn tr(key UiText) string {
	window := unsafe { desktop }
	return translated(key, window.preferences.chinese())
}

struct Translation {
	en string
	zh string
}

fn translated(key UiText, chinese bool) string {
	message := match key {
		.none { Translation{'', ''} }
		.file { Translation{'File', '文件'} }
		.quit { Translation{'Quit ${app_name}', '退出 ${app_name}'} }
		.help { Translation{'Help', '帮助'} }
		.about { Translation{'About ${app_name}', '关于 ${app_name}'} }
		.about_back { Translation{'Back', '返回'} }
		.about_version { Translation{'Version', '版本'} }
		.view { Translation{'View', '视图'} }
		.appearance { Translation{'Appearance', '外观'} }
		.language { Translation{'Language', '语言'} }
		.system { Translation{'Follow System', '跟随系统'} }
		.light { Translation{'Light', '浅色'} }
		.dark { Translation{'Dark', '深色'} }
		.new_tab { Translation{'New Tab', '新建标签页'} }
		.open { Translation{'Open…', '打开…'} }
		.open_recent_files { Translation{'Open Recent', '打开最近文件'} }
		.clear_recent_files { Translation{'Clear Recent Files', '清除最近记录'} }
		.document_tab_limit {
			Translation{'32 tabs are open. Close a tab to open another.', '已打开 32 个标签页，请关闭一个后再打开。'}
		}
		.document_buffer_limit {
			Translation{'Open documents reached the 32 MiB text budget. Close a tab to free space.', '打开的文档已达到 32 MiB 文本预算，请关闭标签页释放空间。'}
		}
		.document_size_limit {
			Translation{'This Markdown file exceeds the 8 MiB desktop limit.', '此 Markdown 文件超过桌面版的 8 MiB 上限。'}
		}
		.document_changed_open {
			Translation{'The file changed while opening. Try opening it again.', '文件在打开时发生变化，请重新打开。'}
		}
		.directory_entry_limit {
			Translation{'More files available via Open or Search', '更多文件可通过打开或搜索访问'}
		}
		.directory_depth_limit {
			Translation{'The tree reached its depth limit. Open this folder as a workspace.', '目录树已达到层级上限，可将此目录作为工作区打开。'}
		}
		.open_directory { Translation{'Open Folder…', '打开目录…'} }
		.toggle_files { Translation{'Toggle Files', '切换文件树'} }
		.hide_files { Translation{'Hide Files', '隐藏文件树'} }
		.show_files { Translation{'Show Files', '显示文件树'} }
		.show_file_in_tree { Translation{'Show in File Tree', '在目录树中显示'} }
		.workspace_more { Translation{'More Workspace Actions', '更多工作区操作'} }
		.workspace_search { Translation{'Search Workspace', '搜索工作区'} }
		.workspace_search_placeholder {
			Translation{'Search Markdown files', '搜索 Markdown 文件'}
		}
		.workspace_search_no_folder {
			Translation{'Open a folder or a saved document to search.', '打开目录或已保存的文档后即可搜索。'}
		}
		.workspace_search_running { Translation{'Searching…', '正在搜索…'} }
		.workspace_search_failed { Translation{'Search incomplete', '搜索未完成'} }
		.workspace_search_empty { Translation{'No matches', '没有匹配结果'} }
		.workspace_search_count { Translation{'{count} matches', '{count} 处匹配'} }
		.workspace_search_hidden_match {
			Translation{'Match is in Markdown syntax hidden in this view.', '命中在当前视图隐藏的 Markdown 语法中。'}
		}
		.close_search { Translation{'Close', '关闭'} }
		.directory_tree { Translation{'Folder File Tree', '目录文件树'} }
		.empty_directory { Translation{'No visible files', '没有可显示的文件'} }
		.directory_failed { Translation{'Could not open the folder', '无法打开目录'} }
		.save { Translation{'Save', '保存'} }
		.close_tab { Translation{'Close Tab', '关闭标签页'} }
		.close_other_tabs { Translation{'Close Other Tabs', '关闭其他标签页'} }
		.close_tabs_left { Translation{'Close Tabs to the Left', '关闭左侧标签页'} }
		.close_tabs_right { Translation{'Close Tabs to the Right', '关闭右侧标签页'} }
		.source { Translation{'Source', '源码'} }
		.rendered_editor { Translation{'Rendered Markdown', '渲染后正文'} }
		.visual_edit_source {
			Translation{'Use Source to edit this Markdown structure.', '请在源码视图中修改这处 Markdown 结构。'}
		}
		.read_mode { Translation{'Read', '浏览'} }
		.toggle_sidebar { Translation{'Toggle Right Sidebar', '切换右侧面板'} }
		.back_to_reference { Translation{'Back to Reference', '返回脚注引用'} }
		.open_markdown { Translation{'Open Markdown', '打开 Markdown'} }
		.save_markdown { Translation{'Save Markdown', '保存 Markdown'} }
		.markdown_source { Translation{'Markdown source', 'Markdown 源码'} }
		.saved { Translation{'Saved', '已保存'} }
		.copied { Translation{'Copied text', '已复制正文'} }
		.copy_failed { Translation{'Could not copy text', '无法复制正文'} }
		.untitled { Translation{'Untitled', '未命名'} }
		.already_open {
			Translation{'This file is already open in another tab.', '该文件已在另一个标签页中打开。'}
		}
		.discard_question {
			Translation{'Discard unsaved changes?', '要丢弃未保存的更改吗？'}
		}
		.discard_details {
			Translation{'Close {name} and discard its unsaved edits?', '关闭「{name}」并丢弃未保存的更改？'}
		}
		.discard_window_details {
			Translation{'These documents have unsaved changes:\n\n{names}', '以下文档有未保存的更改。\n\n{names}'}
		}
		.discard { Translation{'Discard', '丢弃'} }
		.cancel { Translation{'Cancel', '取消'} }
		.resize_sidebar { Translation{'Resize right sidebar', '调整右侧面板宽度'} }
		.resize_directory { Translation{'Resize file tree', '调整文件树宽度'} }
		.hide_sidebar { Translation{'Hide Right Sidebar', '隐藏右侧面板'} }
		.show_sidebar { Translation{'Show Right Sidebar', '显示右侧面板'} }
		.copy_document { Translation{'Copy document text', '复制正文'} }
		.selection_copy { Translation{'Copy', '复制'} }
		.selection_bold { Translation{'Bold', '加粗'} }
		.selection_italic { Translation{'Italic', '斜体'} }
		.selection_text_underline { Translation{'Underline', '下划线'} }
		.selection_strike { Translation{'Strikethrough', '删除线'} }
		.selection_code { Translation{'Inline Code', '行内代码'} }
		.selection_comment { Translation{'Comment', '评论'} }
		.selection_suggest { Translation{'Suggest', '建议替换'} }
		.selection_underline { Translation{'Underline', '划线'} }
		.selection_block { Translation{'Mark Block', '区块标记'} }
		.table_actions { Translation{'Table', '表格'} }
		.table_row_above { Translation{'Insert Row Above', '在上方插入行'} }
		.table_row_below { Translation{'Insert Row Below', '在下方插入行'} }
		.table_column_left { Translation{'Insert Column Left', '在左侧插入列'} }
		.table_column_right { Translation{'Insert Column Right', '在右侧插入列'} }
		.table_delete_row { Translation{'Delete Row', '删除当前行'} }
		.table_delete_column { Translation{'Delete Column', '删除当前列'} }
		.unsaved { Translation{'Unsaved changes', '有未保存的更改'} }
		.unsaved_tab { Translation{'Unsaved', '未保存'} }
		.character_count { Translation{'{count} characters', '{count} 个字符'} }
		.edit { Translation{'Edit', '编辑'} }
		.reference { Translation{'↶ Reference', '↶ 返回引用'} }
		.no_headings { Translation{'No headings', '没有标题'} }
		.outline { Translation{'Outline', '大纲'} }
		.sidebar { Translation{'Right Sidebar', '右侧面板'} }
		.no_open_document { Translation{'No Document Open', '未打开文档'} }
		.next_tab { Translation{'Next Tab', '下一个标签页'} }
		.previous_tab { Translation{'Previous Tab', '上一个标签页'} }
		.show_outline { Translation{'Show Outline', '显示大纲'} }
		.check_task { Translation{'Complete task', '完成任务'} }
		.uncheck_task { Translation{'Reopen task', '取消完成任务'} }
		.undo { Translation{'Undo', '撤销'} }
		.redo { Translation{'Redo', '重做'} }
		.cut { Translation{'Cut', '剪切'} }
		.paste { Translation{'Paste', '粘贴'} }
		.select_all { Translation{'Select All', '全选'} }
		.open_failed { Translation{'Could not open the file', '无法打开文件'} }
		.save_failed { Translation{'Could not save the file', '无法保存文件'} }
		.preview_failed { Translation{'Could not render the document', '无法渲染文档'} }
		.editor_failed { Translation{'Could not display the editor', '无法显示编辑器'} }
		.review_title { Translation{'Review', '审阅'} }
		.review_show { Translation{'Show Review', '显示审阅'} }
		.review_tracking { Translation{'Track Changes', '修订模式'} }
		.review_tracking_label { Translation{'Track Changes', '修订'} }
		.review_select_accepted {
			Translation{'Select the accepted text in Read mode to review this passage.', '请在浏览模式中选中已接受的文字进行审阅。'}
		}
		.review_accept_to_save {
			Translation{'Accept the suggestion to write it into Markdown.', '接受建议后才会写入 Markdown。'}
		}
		.review_changes_saved {
			Translation{'Suggestions saved', '待审建议已保存'}
		}
		.review_record_failed {
			Translation{'Could not save the revision', '无法保存此次修订'}
		}
		.review_load_failed {
			Translation{'Could not load review entries', '无法加载审阅记录'}
		}
		.review_insert { Translation{'Insert Text', '插入文字'} }
		.review_remove { Translation{'Remove Text', '删除文字'} }
		.review_insert_at_caret { Translation{'Insertion point', '插入位置'} }
		.review_add { Translation{'Confirm', '确认'} }
		.review_comment { Translation{'Add Comment', '添加评论'} }
		.review_suggest { Translation{'Suggest Replacement', '建议替换'} }
		.review_author { Translation{'Set Reviewer Name', '设置审阅人姓名'} }
		.review_anonymous { Translation{'Reviewer', '审阅人'} }
		.review_accept { Translation{'Accept', '接受'} }
		.review_accepted { Translation{'Accepted', '已接受'} }
		.review_reject { Translation{'Reject', '拒绝'} }
		.review_rejected { Translation{'Rejected', '已拒绝'} }
		.review_reload {
			Translation{'Refresh Document and Review Records', '刷新文档与审阅记录'}
		}
		.review_section_revisions { Translation{'Changes', '修订'} }
		.review_section_comments { Translation{'Comments', '评论'} }
		.review_section_comments_short { Translation{'Notes', '评论'} }
		.review_section_marks { Translation{'Marks', '标记'} }
		.review_empty_revisions { Translation{'No suggested changes', '没有修订建议'} }
		.review_empty_comments { Translation{'No standalone comments', '没有正文评论'} }
		.review_empty_marks { Translation{'No text or block marks', '没有划线或区块标记'} }
		.review_reply { Translation{'Reply', '回复'} }
		.review_post { Translation{'Post', '发布'} }
		.review_draft_failed {
			Translation{'Could not open the review editor', '无法打开审阅输入框'}
		}
		.review_delete_reply { Translation{'Delete Reply', '删除回复'} }
		.review_delete_reply_question { Translation{'Delete this reply?', '删除这条回复？'} }
		.review_delete_thread_detail {
			Translation{'This also removes its replies. The Markdown text will be kept.', '随记录一起删除附带的回复，Markdown 正文会保留。'}
		}
		.review_locate { Translation{'Locate', '定位'} }
		.review_delete { Translation{'Delete', '删除'} }
		.review_delete_question {
			Translation{'Delete this review entry?', '删除这条审阅记录？'}
		}
		.review_delete_detail {
			Translation{'The Markdown text will be kept.', 'Markdown 正文会保留。'}
		}
		.review_unlocated { Translation{'Needs relocation', '待重新定位'} }
		.review_select { Translation{'Select text to review.', '先选中要审阅的文字。'} }
		.review_edit_selection {
			Translation{'Select text in Edit to suggest a replacement.', '请在编辑视图中选中文字后提出替换建议。'}
		}
		.review_save_first {
			Translation{'Save the Markdown before reviewing it.', '请先保存 Markdown 文件。'}
		}
		.review_unavailable {
			Translation{'This suggestion is no longer pending.', '该建议当前无法接受。'}
		}
		.review_version {
			Translation{'Unsupported prototype review file version.', '此审阅原型文件的版本不受支持。'}
		}
		.review_conflict {
			Translation{'The original text changed. Resolve the conflict before accepting.', '原文已变更，请先处理冲突。'}
		}
		.review_changed {
			Translation{'The review records changed. Reload them and try again.', '审阅记录已更新，请重新载入后再试。'}
		}
	}
	return if chinese { message.zh } else { message.en }
}
