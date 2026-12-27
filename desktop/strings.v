module main

enum UiText {
	none
	file
	quit
	help
	about
	download_cli
	download_cli_failed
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
	import_web
	import_web_url
	import_web_action
	import_web_running
	import_web_browser
	import_web_browser_failed
	import_web_verification
	plugins
	plugin_install
	plugin_studio
	plugin_studio_title
	plugin_studio_close
	plugin_studio_new
	plugin_studio_open
	plugin_studio_save
	studio_untitled
	studio_close_tab
	studio_rebind
	studio_scripts
	studio_console
	studio_clear
	studio_copy
	studio_macro_api
	studio_macro_snippet
	studio_snippet
	studio_types
	studio_installed
	studio_folder
	studio_install
	studio_opened
	studio_empty
	studio_api
	studio_macro
	studio_formula
	studio_formula_arguments
	formula_calculating
	formula_failed
	formula_recalculate
	macro_record
	macro_steps
	macro_workbench
	macro_save_template
	macro_templates
	macro_debug
	macro_no_headings
	macro_steps_unavailable
	macro_properties
	macro_conflict
	macro_empty
	macro_sample_selection
	studio_submit_review
	studio_code
	studio_find
	studio_replace
	studio_next
	studio_previous
	studio_wrap
	studio_expand
	studio_fold
	studio_unfold
	studio_format
	studio_signature
	studio_definition
	studio_back
	studio_missing_definition
	studio_missing_signature
	studio_info
	studio_no_info
	studio_panel
	studio_comment
	studio_indent
	studio_outdent
	studio_duplicate
	studio_line
	studio_conflict
	plugin_studio_sample
	plugin_studio_current
	plugin_studio_result
	plugin_studio_command
	plugin_studio_run
	plugin_studio_apply
	plugin_studio_jump
	plugin_type_errors
	plugin_studio_no_edits
	plugin_studio_bad_file
	plugin_studio_limit
	plugin_studio_discard
	plugin_studio_track
	plugin_studio_draft
	plugin_installed
	plugin_running
	plugin_run_failed
	plugin_error_details
	plugin_message
	plugin_invalid
	plugin_manifest_required
	plugin_install_conflict
	plugin_document_changed
	plugin_document_too_large
	plugin_patch_invalid
	desktop_script_failed
	toggle_files
	hide_files
	show_files
	show_file_in_tree
	workspace_more
	workspace_search
	workspace_text_search
	settings
	settings_close
	settings_model_path
	settings_change_model
	settings_model_download
	settings_model_download_failed
	settings_workspace_index
	workspace_index_scope
	workspace_index_waiting
	workspace_index_preparing
	workspace_index_progress
	workspace_index_files_count
	workspace_index_passage_count
	workspace_index_segments
	workspace_index_committing
	workspace_index_ready
	workspace_index_ready_count
	workspace_index_failed
	workspace_index_show_in_finder
	workspace_semantic_search
	workspace_semantic_choose_model
	workspace_semantic_helper_missing
	workspace_semantic_model_missing
	workspace_semantic_unsaved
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
	passage_candidate_closed
	read_mode
	read_only_mode
	table_insert_row_edge
	table_insert_column_edge
	table_insert_unavailable
	table_select_row
	table_select_column
	read_only_short
	review_tracking_short
	review_unlock_tracking
	draft_recovered
	draft_recovered_copy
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
	discard_tabs_details
	save_close_question
	save_and_close
	discard_and_close
	save_close_failed
	save_close_single_details
	save_close_tabs_details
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
	table_select_all
	table_copy_contents
	table_paste_contents
	table_clear_contents
	table_move_rows_up
	table_move_rows_down
	table_move_columns_left
	table_move_columns_right
	table_fill_boundary
	table_fill_reference
	table_fill_merge
	table_fill_sequence_limit
	table_fill_handle
	table_fill_options
	table_fill_auto
	table_fill_values
	table_fill_series
	table_fill_formulas
	table_fill_no_neighbor
	table_fill_no_space
	table_transfer_boundary
	table_transfer_occupied
	table_transfer_overlap
	table_transfer_grip
	table_transfer_merge
	table_move_boundary
	table_move_reference
	table_move_merge
	table_operation_failed
	table_properties_data
	table_paste_failed
	table_paste_size
	table_paste_protected
	paged_preview
	sheet_short
	sheet_break
	sheet_section
	page_layout
	insert_page_break
	break_position
	resize_picture
	resize_column
	object_boundary
	object_missing
	local_objects
	paste
	select_all
	open_failed
	save_failed
	preview_failed
	editor_failed
	review_previous
	review_next
	review_all_markup
	review_simple
	review_original
	review_final
	review_resolve
	review_reopen
	review_reset_filter
	review_no_match
	review_resolved
	review_draft_pending
	revision_overlap
	revision_batch
	revision_batch_short
	table_set_formula
	formula_diagnostics
	formula_dependencies
	revision_undo
	revision_redo
	revision_empty
	revision_reanchor
	revision_cursor
	revision_history_changed
	review_title
	review_show
	review_tracking
	review_tracking_label
	passage_edit_tracked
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

const review_tracking_en = 'Track Changes'

fn translated(key UiText, chinese bool) string {
	message := match key {
		.none { Translation{'', ''} }
		.file { Translation{'File', '文件'} }
		.quit { Translation{'Quit ${app_name}', '退出 ${app_name}'} }
		.help { Translation{'Help', '帮助'} }
		.about { Translation{'About ${app_name}', '关于 ${app_name}'} }
		.download_cli { Translation{'Download MarkDocX CLI…', '下载 MarkDocX CLI…'} }
		.download_cli_failed {
			Translation{'Could not open the MarkDocX CLI download page.', '无法打开 MarkDocX CLI 下载页面。'}
		}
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
		.import_web { Translation{'Import Web Page…', '从网页导入…'} }
		.import_web_action { Translation{'Import', '导入'} }
		.import_web_url {
			Translation{'Enter an HTTP or HTTPS address.', '请输入 HTTP 或 HTTPS 网址。'}
		}
		.import_web_running { Translation{'Importing web page…', '正在导入网页…'} }
		.import_web_browser {
			Translation{'Open Import Link in Browser', '在浏览器中打开导入链接'}
		}
		.import_web_browser_failed {
			Translation{'Could not open the default browser.', '无法打开默认浏览器。'}
		}
		.import_web_verification {
			Translation{'This site requires verification. Open the link in your browser from the File menu.', '网站要求验证。可在「文件」菜单中用浏览器打开导入链接。'}
		}
		.plugins { Translation{'Plugins', '插件'} }
		.plugin_install { Translation{'Install Local Plugin…', '安装本地插件…'} }
		.plugin_installed { Translation{'Plugin installed', '插件已安装'} }
		.plugin_studio { Translation{'Plugin Development…', '插件开发…'} }
		.plugin_studio_title { Translation{'Plugin Development', '插件开发'} }
		.plugin_studio_close { Translation{'Close Plugin Development', '关闭插件开发'} }
		.plugin_studio_new { Translation{'New from Template', '从模板新建'} }
		.plugin_studio_open { Translation{'Open Script…', '打开脚本…'} }
		.plugin_studio_save { Translation{'Save Script As…', '脚本另存为…'} }
		.studio_untitled { Translation{'Untitled', '未命名'} }
		.studio_close_tab { Translation{'Close Script', '关闭脚本'} }
		.studio_rebind { Translation{'Document changed. Click Current Document to bind again.', '目标已变化，请点击「当前文档」重新绑定。'} }
		.studio_scripts { Translation{'Scripts', '脚本'} }
		.studio_console { Translation{'Console', '控制台'} }
		.studio_copy { Translation{'Copy', '复制'} }
		.studio_macro_api { Translation{'Read through ctx.document or ctx.selection. Set text to queue an edit. Use comment or suggest with review.write. Return a message or nothing.', '用 ctx.document 读取文档，ctx.selection 读取选区。给 text 赋值即可修改。批注和建议需要 review.write。可返回一条消息，也可省略返回值。'} }
		.studio_macro_snippet { Translation{'Examples for main(ctx)', 'main(ctx) 内的示例'} }
		.studio_snippet { Translation{'Examples for run()', 'run() 内的示例'} }
		.studio_types { Translation{'Type declarations', '类型声明'} }
		.studio_clear { Translation{'Clear', '清空'} }
		.studio_installed { Translation{'Installed plugins', '已安装插件'} }
		.studio_folder { Translation{'Show Plugins in Finder', '在访达中显示插件目录'} }
		.studio_install { Translation{'Install This Script', '安装当前脚本'} }
		.studio_opened { Translation{'Open scripts', '已打开的脚本'} }
		.studio_empty { Translation{'Run a command to see its output.', '试运行后在这里查看输出。'} }
		.studio_api { Translation{'Context fields require the corresponding reads permission. Edit ranges use UTF-8 bytes. Return the original snapshot with edits and declare document.edit.', '上下文字段需要相应读取权限。修改范围用 UTF-8 字节表示。提交修改时需声明 document.edit 并返回原始 snapshot。'} }
		.macro_workbench { Translation{'Macro Workbench', '宏工作台'} }
		.macro_save_template { Translation{'Save as Personal Template…', '保存为个人模板…'} }
		.macro_templates { Translation{'Macro Templates', '宏模板中心'} }
		.macro_debug { Translation{'Debug Steps', '逐步调试'} }
		.macro_no_headings { Translation{'Choose a document with editable # headings.', '请选用带有可编辑井号标题的文档。'} }
		.macro_steps { Translation{'Edit Steps…', '编辑步骤…'} }
		.macro_steps_unavailable { Translation{'Only recordings saved with steps and unchanged generated code can be edited here. Start a new recording to create steps.', '只能编辑带步骤记录且生成代码未改动的宏。可用「录制宏」新建步骤，原代码会保留。'} }
		.macro_record { Translation{'Record Macro', '录制宏'} }
		.macro_properties { Translation{'Macro Properties', '宏属性'} }
		.macro_conflict { Translation{'Invalid or duplicate macro shortcut.', '宏快捷键无效或已被占用。'} }
		.macro_sample_selection { Translation{'Sample selection “Project   notes”', '示例选区「Project   notes」'} }
		.macro_empty { Translation{'Select text in your document first.', '请先在文档中选择文字。'} }
		.studio_formula { Translation{'New Table Function', '新建表格函数'} }
		.studio_formula_arguments { Translation{'Test arguments (JSON array)', '试算参数（JSON 数组）'} }
		.formula_calculating { Translation{'Calculating table formulas…', '正在计算表格公式…'} }
		.formula_failed { Translation{'Formula results retained', '已保留上次公式结果'} }
		.formula_recalculate { Translation{'Recalculate the table to update results', '请重新计算整表以更新结果'} }
		.studio_macro { Translation{'New Macro', '新建宏'} }
		.studio_submit_review { Translation{'Add to Review', '提交到审阅'} }
		.studio_code { Translation{'Code', '代码'} }
		.studio_find { Translation{'Find', '查找'} }
		.studio_replace { Translation{'Find and Replace', '查找与替换'} }
		.studio_next { Translation{'Find Next', '查找下一个'} }
		.studio_previous { Translation{'Find Previous', '查找上一个'} }
		.studio_signature { Translation{'Parameter Hints', '参数提示'} }
		.studio_definition { Translation{'Go to Definition', '跳转到定义'} }
		.studio_back { Translation{'Go Back', '返回跳转前位置'} }
		.studio_missing_definition { Translation{'No definition found here.', '未找到此处的定义。'} }
		.studio_missing_signature { Translation{'Place the caret inside a function call.', '请将光标放在函数调用的括号内。'} }
		.studio_info { Translation{'Show Type Information', '查看类型信息'} }
		.studio_no_info { Translation{'Place the cursor on a symbol to see its type.', '请将光标移到标识符上查看类型。'} }
		.studio_panel { Translation{'Toggle Inspector', '显示或隐藏检查器'} }
		.studio_wrap { Translation{'Word Wrap', '自动折行'} }
		.studio_expand { Translation{'Expand All', '全部展开'} }
		.studio_fold { Translation{'Fold Block', '折叠代码块'} }
		.studio_unfold { Translation{'Expand Block', '展开代码块'} }
		.studio_format { Translation{'Format Code', '格式化代码'} }
		.studio_comment { Translation{'Toggle Line Comment', '切换行注释'} }
		.studio_indent { Translation{'Indent', '增加缩进'} }
		.studio_outdent { Translation{'Outdent', '减少缩进'} }
		.studio_duplicate { Translation{'Duplicate Lines', '复制当前行或选中行'} }
		.studio_line { Translation{'Select Line', '选择整行'} }
		.studio_conflict { Translation{'Script changed on disk. Reopen it or use Save As to keep your draft.', '磁盘上的脚本已更改。请重新打开，或另存草稿。'} }
		.plugin_studio_sample { Translation{'Sample document', '示例文档'} }
		.plugin_studio_current { Translation{'Current document', '当前文档'} }
		.plugin_studio_result { Translation{'Trial Result', '试运行结果'} }
		.plugin_studio_command { Translation{'Command', '命令'} }
		.plugin_studio_run { Translation{'Run', '试运行'} }
		.plugin_studio_apply { Translation{'Apply to Document', '应用到文档'} }
		.plugin_type_errors { Translation{'TypeScript Diagnostics', 'TypeScript 诊断'} }
		.plugin_studio_jump { Translation{'Go to Error', '跳到错误'} }
		.plugin_studio_no_edits { Translation{'No document edits.', '没有文档改动。'} }
		.plugin_studio_bad_file {
			Translation{'Choose a TypeScript or JavaScript file under 128 KiB.', '请选择不超过 128 KiB 的 TypeScript 或 JavaScript 文件。'}
		}
		.plugin_studio_limit {
			Translation{'The plugin exceeds 128 KiB.', '插件脚本超过 128 KiB。'}
		}
		.plugin_studio_discard {
			Translation{'Replace the unsaved plugin draft?', '替换未保存的插件草稿？'}
		}
		.plugin_studio_track {
			Translation{'Turn off Track Changes before applying plugin edits.', '关闭修订后才能应用插件改动。'}
		}
		.plugin_studio_draft {
			Translation{'Unsaved TypeScript draft', '未保存的 TypeScript 草稿'}
		}
		.plugin_run_failed { Translation{'Plugin Error', '插件运行错误'} }
		.plugin_error_details { Translation{'Details…', '详情…'} }
		.plugin_running { Translation{'Running plugin…', '正在运行插件…'} }
		.plugin_message { Translation{'Plugin', '插件'} }
		.plugin_invalid {
			Translation{'Select a TypeScript or JavaScript file under 128 KiB.', '请选择不超过 128 KiB 的 TypeScript 或 JavaScript 文件。'}
		}
		.plugin_manifest_required {
			Translation{'Add a MarkDocX plugin declaration on the first line.', '请在脚本首行添加 MarkDocX 插件声明。'}
		}
		.plugin_install_conflict {
			Translation{'A plugin with that name is installed, or the plugin limit has been reached.', '已有同名插件，或安装数量已达到上限。'}
		}
		.plugin_document_changed {
			Translation{'The document changed. Run the plugin again in Edit mode.', '文档已变更。请回到编辑模式重新运行插件。'}
		}
		.plugin_document_too_large {
			Translation{'This plugin API supports documents up to 2 MiB.', '当前插件接口支持不超过 2 MiB 的文档。'}
		}
		.plugin_patch_invalid {
			Translation{'The plugin returned an invalid edit.', '插件返回了无效的编辑范围。'}
		}
		.desktop_script_failed { Translation{'Could not complete the command', '操作未完成'} }
		.toggle_files { Translation{'Toggle Files', '切换文件树'} }
		.hide_files { Translation{'Hide Files', '隐藏文件树'} }
		.show_files { Translation{'Show Files', '显示文件树'} }
		.show_file_in_tree { Translation{'Show in File Tree', '在目录树中显示'} }
		.workspace_more { Translation{'More Workspace Actions', '更多工作区操作'} }
		.workspace_search { Translation{'Search Workspace', '搜索工作区'} }
		.settings { Translation{'Settings…', '设置…'} }
		.settings_close { Translation{'Done', '完成'} }
		.settings_model_path { Translation{'Embedding model', '嵌入模型'} }
		.settings_model_download {
			Translation{'Download models on Hugging Face ↗', '在 Hugging Face 下载模型 ↗'}
		}
		.settings_model_download_failed {
			Translation{'Could not open Hugging Face.', '无法打开 Hugging Face。'}
		}
		.settings_change_model { Translation{'Change Model…', '更换模型…'} }
		.settings_workspace_index { Translation{'Workspace index', '工作区索引'} }
		.workspace_index_scope { Translation{'Workspace · {folder}', '索引范围 · {folder}'} }
		.workspace_index_waiting {
			Translation{'Search will start when the index is ready.', '索引就绪后自动搜索。'}
		}
		.workspace_index_preparing {
			Translation{'Preparing semantic index…', '正在准备语义索引…'}
		}
		.workspace_index_progress {
			Translation{'Indexing {done}/{total} files', '正在建立索引 · {done}/{total} 个文件'}
		}
		.workspace_index_files_count {
			Translation{'{done}/{total} files', '{done}/{total} 个文件'}
		}
		.workspace_index_passage_count {
			Translation{'{done}/{total} passages', '{done}/{total} 个片段'}
		}
		.workspace_index_segments {
			Translation{'{file} · {done}/{total} passages', '{file} · {done}/{total} 个片段'}
		}
		.workspace_index_committing {
			Translation{'Finishing semantic index…', '正在写入索引…'}
		}
		.workspace_index_ready { Translation{'Semantic index ready', '语义索引已就绪'} }
		.workspace_index_ready_count {
			Translation{'Semantic index ready · {total} files', '语义索引已就绪 · {total} 个文件'}
		}
		.workspace_index_show_in_finder {
			Translation{'Show Index in Finder', '在 Finder 中显示索引'}
		}
		.workspace_index_failed {
			Translation{'Semantic index unavailable', '语义索引不可用'}
		}
		.workspace_text_search { Translation{'Text Search', '文本搜索'} }
		.workspace_semantic_search { Translation{'Semantic Search', '语义搜索'} }
		.workspace_semantic_choose_model { Translation{'Choose Model…', '选择模型…'} }
		.workspace_semantic_helper_missing {
			Translation{'Install the MarkDocX semantic search helper.', '请安装 MarkDocX 语义搜索组件。'}
		}
		.workspace_semantic_model_missing {
			Translation{'Choose an EmbeddingGemma GGUF model.', '请选择 EmbeddingGemma GGUF 模型。'}
		}
		.workspace_semantic_unsaved {
			Translation{'Save this tab to navigate to the indexed passage.', '请先保存此标签页，再跳转到已索引的段落。'}
		}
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
		.passage_candidate_closed {
			Translation{'The input method closed its candidates. Type again to replace the selection.', '输入法已关闭候选词，原选区已保留，请重新输入。'}
		}
		.read_only_mode { Translation{'Read Only', '只读'} }
		.table_insert_row_edge { Translation{'Insert Row', '插入行'} }
		.table_insert_column_edge { Translation{'Insert Column', '插入列'} }
		.table_insert_unavailable { Translation{'Cannot insert at this table boundary', '无法在此表格边界插入'} }
		.table_select_row { Translation{'Select row {mark}', '选择第 {mark} 行'} }
		.table_select_column { Translation{'Select column {mark}', '选择 {mark} 列'} }
		.read_only_short { Translation{'Read', '只读'} }
		.review_tracking_short { Translation{'Track', '修订'} }
		.review_unlock_tracking { Translation{'Turn off Read Only to change Track Changes', '关闭只读后可切换修订'} }
		.draft_recovered { Translation{'Unsaved draft recovered', '已恢复未保存草稿'} }
		.draft_recovered_copy { Translation{'Recovered draft of {name}', '{name} 的恢复草稿'} }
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
		.discard_tabs_details {
			Translation{'{action} relative to “{anchor}” ({count} tabs). Unsaved changes in these documents will be discarded.\n\n{names}',
				'以「{anchor}」为基准，{action}（共 {count} 个）。以下文档的未保存更改将被丢弃。\n\n{names}'}
		}
		.save_close_question { Translation{'Save unsaved changes before closing?', '关闭前要保存未保存的更改吗？'} }
		.save_and_close { Translation{'Save and Close', '保存并关闭'} }
		.discard_and_close { Translation{'Discard and Close', '丢弃并关闭'} }
		.save_close_failed {
			Translation{'All tabs are still open. Files already saved keep their changes.', '所有标签都已保留。已成功保存的文件保留本次更改。'}
		}
		.save_close_single_details {
			Translation{'“{name}” has unsaved changes.', '「{name}」有未保存的更改。'}
		}
		.save_close_tabs_details {
			Translation{'{action} relative to “{anchor}” ({count} tabs). These documents have unsaved changes.\n\n{names}',
				'以「{anchor}」为基准，{action}（共 {count} 个）。以下文档有未保存的更改。\n\n{names}'}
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
		.reference { Translation{'Reference', '返回引用'} }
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
		.paged_preview { Translation{'Page View', '分页视图'} }
		.sheet_short { Translation{'Pages','分页'} }
		.sheet_section { Translation{'Section Break (Next Page)','分节符（下一页）'} }
		.sheet_break { Translation{'Page Break','分页符'} }
		.page_layout { Translation{'Page Layout & Print…', '页面布局与打印…'} }
		.insert_page_break { Translation{'Insert Page Break', '插入分页符'} }
		.break_position { Translation{'Place the caret in a paragraph in Edit or Source, with Track Changes off.', '请关闭修订跟踪，在编辑或源码模式下将光标放在正文段落中。'} }
		.resize_picture { Translation{'Drag to resize proportionally (HTML)', '拖动等比缩放图片（使用 HTML）'} }
		.resize_column { Translation{'Drag to resize column', '拖动调整列宽'} }
		.object_boundary { Translation{'Keep the closing delimiter outside the content. Check the formula, fence or image width.', '请检查公式、围栏或图片宽度，内容不能提前闭合。'} }
		.object_missing { Translation{'No editable image, formula or fenced code here. Use Source for complex markup.', '没有可局部编辑的图片、公式或围栏代码。复杂标记请在源码中编辑。'} }
		.local_objects { Translation{'Edit Image, Formula or Code…', '编辑图片、公式或代码…'} }
		.table_select_all { Translation{'Select Entire Table', '选中整张表格'} }
		.table_copy_contents { Translation{'Copy Cells', '复制单元格'} }
		.table_paste_contents { Translation{'Paste Cells', '粘贴单元格'} }
		.table_clear_contents { Translation{'Clear Cell Contents', '清空单元格内容'} }
		.table_move_rows_up { Translation{'Move Rows Up', '上移行'} }
		.table_move_rows_down { Translation{'Move Rows Down', '下移行'} }
		.table_move_columns_left { Translation{'Move Columns Left', '左移列'} }
		.table_move_columns_right { Translation{'Move Columns Right', '右移列'} }
		.table_fill_reference { Translation{'A filled formula would reference outside the table.', '填充后的公式引用超出表格范围。'} }
		.table_fill_merge { Translation{'Split merged cells in the selection and destination before filling.', '选区或目标含有合并单元格，请先拆分。'} }
		.table_fill_boundary { Translation{'Fill within the data rows of the same table.', '请在当前表格的数据行内填充。'} }
		.table_fill_sequence_limit { Translation{'The sequence extends beyond its supported range.', '序列已超出可填充范围。'} }
		.table_fill_handle { Translation{'Drag to fill, double-click to fill down, or right-click for options', '拖动填充，双击向下填充，右键查看填充选项'} }
		.table_fill_options { Translation{'Fill Options', '填充选项'} }
		.table_fill_auto { Translation{'Automatic', '自动判断'} }
		.table_fill_values { Translation{'Copy Values', '复制值'} }
		.table_fill_series { Translation{'Continue Series', '延续序列'} }
		.table_fill_formulas { Translation{'Fill Formulas', '填充公式'} }
		.table_fill_no_neighbor { Translation{'No adjacent data to fill down alongside.', '相邻列没有连续数据可供向下填充。'} }
		.table_fill_no_space { Translation{'The next row contains data, a formula, or a merged cell.', '下一行的目标范围已有数据、公式或合并单元格。'} }
		.table_transfer_boundary { Translation{'Drag the selection within the data rows of the same table.', '请将选区放在当前表格的数据行内。'} }
		.table_transfer_occupied { Translation{'The destination contains data or a formula.', '目标区域有数据或公式。'} }
		.table_transfer_overlap { Translation{'The copy destination overlaps the original selection.', '复制目标和原选区重叠。'} }
		.table_transfer_merge { Translation{'Split merged cells before moving or copying this selection.', '选区或目标包含合并单元格，请先拆分。'} }
		.table_transfer_grip { Translation{'Drag to move. Hold Option to copy.', '拖动以移动，按住 Option 以复制。'} }
		.table_move_boundary { Translation{'The selection cannot move past the table edge or the header row.', '选区无法移到表格外或表头上方。'} }
		.table_move_reference { Translation{'The move would break a formula range.', '移动会打断公式引用的范围。'} }
		.table_move_merge { Translation{'The move would split a merged region.', '移动会拆开合并区域。'} }
		.table_properties_data { Translation{'Table & Data…', '表格属性与数据…'} }
		.table_operation_failed { Translation{'Table operation could not be completed.', '表格操作未完成。'} }
		.table_paste_failed { Translation{'Paste a rectangular grid within the table bounds.', '请粘贴行列整齐且不超出表格范围的数据。'} }
		.table_paste_size { Translation{'Paste a single value or data that matches the selected rows and columns.', '请粘贴一个值，或粘贴行列数与选区一致的数据。'} }
		.table_paste_protected { Translation{'The destination includes a formula or merged cell.', '粘贴区域包含公式或合并单元格。'} }
		.paste { Translation{'Paste', '粘贴'} }
		.select_all { Translation{'Select All', '全选'} }
		.open_failed { Translation{'Could not open the file', '无法打开文件'} }
		.save_failed { Translation{'Could not save the file', '无法保存文件'} }
		.preview_failed { Translation{'Could not render the document', '无法渲染文档'} }
		.editor_failed { Translation{'Could not display the editor', '无法显示编辑器'} }
		.review_previous { Translation{'Previous change', '上一处'} }
		.review_next { Translation{'Next change', '下一处'} }
		.review_all_markup { Translation{'All Markup', '全部标记'} }
		.review_simple { Translation{'Simple', '简单标记'} }
		.review_original { Translation{'Original', '查看原稿'} }
		.review_final { Translation{'Final Preview', '预览最终稿'} }
		.review_resolve { Translation{'Resolve', '解决'} }
		.review_reopen { Translation{'Reopen', '重开'} }
		.review_reset_filter { Translation{'Clear filters', '清除筛选'} }
		.review_no_match { Translation{'No matching items', '没有匹配的条目'} }
		.review_resolved { Translation{'Resolved', '已解决'} }
		.review_draft_pending { Translation{'Post or cancel your draft reply first.', '请先发送或取消当前回复。'} }
		.revision_overlap { Translation{'Overlapping change', '与其他修订重叠'} }
		.revision_batch { Translation{'Review in Batch…', '批量处理…'} }
		.table_set_formula { Translation{'Set Formula…', '设置公式…'} }
		.formula_diagnostics { Translation{'Formula Diagnostics…', '公式诊断…'} }
		.formula_dependencies { Translation{'Formula Dependencies…', '查看公式依赖…'} }
		.revision_batch_short { Translation{'Batch…', '批量处理…'} }
		.revision_undo { Translation{'Undo Review', '撤销审阅'} }
		.revision_redo { Translation{'Redo Review', '重做审阅'} }
		.revision_empty { Translation{'No pending changes match these filters.', '当前筛选中没有待处理的修订。'} }
		.revision_reanchor { Translation{'Relocate to Selection…', '重新定位到选区…'} }
		.revision_cursor { Translation{'Place the caret in Source at the new insertion point.', '请在源码中把光标放到新的插入位置。'} }
		.revision_history_changed { Translation{'The document or discussion changed. This review step can no longer be restored.', '正文或讨论已变化，无法安全恢复这一步。'} }
		.review_title { Translation{'Review', '审阅'} }
		.review_show { Translation{'Show Review', '显示审阅'} }
		.review_tracking { Translation{review_tracking_en, '修订模式'} }
		.review_tracking_label { Translation{review_tracking_en, '修订'} }
		.passage_edit_tracked {
			Translation{'Turn off Track Changes before editing this multi-paragraph selection.', '请关闭修订跟踪后再编辑此跨段选区。'}
		}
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
		.review_section_revisions { Translation{'Revisions', '修订'} }
		.review_section_comments { Translation{'Comments', '评论'} }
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
