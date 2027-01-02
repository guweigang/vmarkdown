module main

import os
import ui
import vmarkdown

const desktop_parse_options = vmarkdown.ParseOptions{
	...vmarkdown.reading_options
	no_html_blocks: true
	no_html_spans:  true
}

struct OutlineHeading {
	label         string
	level         int
	range         ui.TextViewRange
	source_offset int = -1
}

struct DesktopPreview {
	doc            ui.TextViewDocument
	layout_patch   ?ScopedLayoutPatch
	visual_blocks  []VisualBlock
	structure      EditStructure
	headings       []OutlineHeading
	underlines     []ui.TextViewRange
	anchors        map[string]ui.TextViewRange
	anchor_source  map[string]int
	image_urls     []string
	center_images  []int
	figure_captions []string
	source_outline []OutlineHeading
	mermaid        []MermaidBlock
	code_syntax    map[int]CodeSyntax
	code_layout    CodeLayoutProjection
	empty_items    EmptyEditLayout
	empty_targets  map[int]EmptyEditTarget
	task_marks     []int
}

fn build_preview(source string) !DesktopPreview {
	$if macos && desktop_perf ? {
		started := C.vmd_perf_begin_preview(source.len)
		defer { C.vmd_perf_end_preview(started) }
		return build_preview_document(source)
	} $else {
		return build_preview_document(source)
	}
}

fn build_preview_document(source string) !DesktopPreview {
	if source.len > desktop_document_bytes {
		return error(tr(.document_size_limit))
	}
	preview := desktop_preview_html(source)!
	ast := MarkdownHost{}.parse_projected(preview.markdown)!
	source_outline := headings_from_ast(ast)
	locations := source_outline.filter(!inside_preview_html_block(it.source_offset,
		it.source_offset, preview.source_blocks))
	// TextView consumes the initial newline in <pre>. Supply that newline
	// outside <code> so a real empty first code line survives.
	mut html := preserve_design_tabs(normalize_task_offsets(preview.html)).replace('<pre><code', '<pre>\n<code')
	mut doc := ui.text_view_html(html)
	markdown := ui.text_view_parse_markdown(preview.markdown, html: false)
	markdown_root := without_preview_html_blocks(markdown.root, preview.source_blocks)
	mut html_blocks := preview.rendered_blocks(html)
	mut rendered_root := without_preview_html_blocks(doc.root, html_blocks)
	if source.contains('\t') {
		if restored := restore_fenced_code_tabs(html, markdown_root, rendered_root) {
			html = restored
			doc = ui.text_view_html(html)
			html_blocks = preview.rendered_blocks(html)
			rendered_root = without_preview_html_blocks(doc.root, html_blocks)
		}
	}
	mut headings := []OutlineHeading{}
	mut underlines := []ui.TextViewRange{}
	mut underline_starts := []int{}
	mut anchors := map[string]ui.TextViewRange{}
	mut cursor := 0
	mut heading_index := 0
	for cursor < html.len {
		open := html.index_after('<', cursor) or { break }
		close := html.index_after('>', open + 1) or { break }
		cursor = close + 1
		tag := html[open + 1..close]
		if tag == 'u' {
			underline_starts << cursor
		} else if tag == '/u' && underline_starts.len > 0 {
			start := underline_starts.pop()
			if range := doc.range_for_source(start, open) {
				underlines << range
			}
		}
		// The raw HTML allowlist omits headings and IDs used by this scan.
		if tag.len == 2 && tag[0] == `h` && tag[1] >= `1` && tag[1] <= `6` {
			location := locations[heading_index] or { OutlineHeading{} }
			heading_index++
			end := html.index_after('</${tag}>', cursor) or { continue }
			range := doc.range_for_source(cursor, end) or { continue }
			label := doc.text[range.start..range.end].fields().join(' ')
			headings << OutlineHeading{
				label:         label
				level:         int(tag[1] - `0`)
				range:         range
				source_offset: location.source_offset
			}
		} else if tag.starts_with('li id="fn-') || (tag.starts_with('a href="#fn-')
			&& tag.contains(' id="fnref-')) {
			id_start := (tag.index(' id="') or { continue }) + 5
			id_end := tag.index_after('"', id_start) or { continue }
			closing := if tag.starts_with('li ') { '</li>' } else { '</a>' }
			end := html.index_after(closing, cursor) or { continue }
			range := doc.range_for_source(cursor, end) or { continue }
			anchors['#' + tag[id_start..id_end]] = range
		}
	}
	mut centered := []int{}
	centered_image_ordinals(doc.root, mut centered, 0)
	mut empty_items := map[int]EmptyEditTarget{}
	inline_markup := if preview.inline_html {
		ui.text_view_parse_markdown(preview.markdown, html: true)
	} else {
		ui.TextViewDocument{}
	}
	mut blocks := visual_blocks(ui.TextViewDocument{ ...markdown, root: markdown_root },
		ui.TextViewDocument{ ...doc, root: rendered_root }, inline_markup, mut empty_items)
	for index, span in html_blocks {
		raw := preview.source_blocks[index]
		if block := visual_html_citation(source[raw.start..raw.end], raw.start, doc, span.start,
			span.end) {
			blocks << block
		}
	}
	if preview.source_blocks.len > 0 {
		blocks.sort(a.range.start < b.range.start)
	}
	if preview.citation_spans.len > 0 {
		root := style_block_citations(doc.root, blocks, preview.citation_spans)
		doc = ui.TextViewDocument{ ...doc, root: root }
	}
	doc = ui.TextViewDocument{ ...doc, root: hinted_table_widths(source, markdown_root, doc.root) }
	mut positions:=footnote_positions(ast)
	field_anchors(source,doc,mut anchors,mut positions)
	figures := linked_figure_captions(source, positions)
	$if macos {
		if figures.len > 0 {
			mut starts := map[int]bool{}
			for id in figures {
				if span := anchors[id] { starts[span.start] = true }
			}
			doc = ui.TextViewDocument{ ...doc, root: ui.TextViewNode{ ...doc.root,
				children: doc.root.children.map(ui.TextViewNode{ ...it, figure_caption: starts[it.rendered_start] })
			} }
		}
	}
	code_layout := project_code_layout(doc)
	empty_layout := project_empty_edit_layout(code_layout, doc.text.len, empty_items)
	return DesktopPreview{
		center_images:  centered
		figure_captions: figures
		mermaid:        mermaid_blocks(doc)
		code_syntax:    document_code_syntax(doc)
		code_layout:    code_layout
		empty_items:    empty_layout
		empty_targets:  empty_items
		task_marks:     preview_task_marks(doc.root, html, preview, source)
		source_outline: source_outline.filter(it.label.len > 0 && it.source_offset >= 0)
		doc:            doc
		visual_blocks:  blocks
		structure:      edit_structure(ast, markdown_root, preview.markdown)
		headings:       headings
		underlines:     underlines
		anchors:        anchors
		anchor_source:  positions
		image_urls:     document_image_urls(doc.root)
	}
}

fn inside_preview_html_block(start int, end int, blocks []vmarkdown.SourceSpan) bool {
	return blocks.any(start >= it.start && start < it.end && end <= it.end)
}

fn without_preview_html_blocks(node ui.TextViewNode, blocks []vmarkdown.SourceSpan) ui.TextViewNode {
	if blocks.len == 0 || node.children.len == 0 {
		return node
	}
	mut children := []ui.TextViewNode{cap: node.children.len}
	for child in node.children {
		// TextView's implicit paragraphs may end at the next block's opening
		// tag. Their own opening position identifies the original fragment.
		end := if child.kind == .paragraph { child.source_start } else { child.source_end }
		if !inside_preview_html_block(child.source_start, end, blocks) {
			children << without_preview_html_blocks(child, blocks)
		}
	}
	return ui.TextViewNode{ ...node, children: children }
}

fn source_headings(source string) ![]OutlineHeading {
	return headings_from_ast(MarkdownHost{}.parse(source)!)
}

fn headings_from_ast(doc vmarkdown.Document) []OutlineHeading {
	mut result := []OutlineHeading{}
	for visit in doc.find_all(.heading) {
		node := visit.node
		if node is vmarkdown.HeadingNode {
			text := vmarkdown.Document{ children: [vmarkdown.BlockNode(node)] }.to_text()
			result << OutlineHeading{
				label:         text.fields().join(' ')
				level:         node.level
				source_offset: node.span.start
			}
		}
	}
	return result
}

fn footnote_positions(doc vmarkdown.Document) map[string]int {
	mut positions := map[string]int{}
	mut occurrences := map[int]int{}
	for visit in doc.find_all(.footnote_reference) {
		if visit.node is vmarkdown.FootnoteReferenceNode {
			number := visit.node.number
			occurrences[number]++
			if visit.span.is_valid() {
				positions['#fnref-${number}-${occurrences[number]}'] = visit.span.start
			}
		}
	}
	for visit in doc.find_all(.footnote_definition) {
		if visit.node is vmarkdown.FootnoteDefinitionNode && visit.span.is_valid() {
			positions['#fn-${visit.node.number}'] = visit.span.start
		}
	}
	return positions
}

struct ReferencePosition {
	scroll_y      f64
	source        int
	anchored      bool
	reader_anchor ?ReaderAnchor
}

enum DesktopMode {
	preview
	edit
	source
}

@[heap]
struct Desktop {
mut:
	blocks_loading bool
	block_generation int
	binding_index BindingIndex
	block_source string
	block_inputs []ui.TextViewCodeBlock
	block_views map[string]vmarkdown.BlockView
	cards map[int]vmarkdown.BlockView
    format_hint_hidden bool
	native_layout NativeLayout
	native_macros []PersonalMacro
	proof_version string
	proof_ignored map[string]bool
	grid_failure ?GridFormulaFailure
	grid_generation u64
	grid_applying bool
	mode_focus_pending      ?ui.TextSelection
	id                      string
	untitled_number         int
	imported_title          string
	path                    string
	directory_entry         string
	original                vmarkdown.MarkdownFile
	source                  string
	last_active             u64
	preview_suspended       bool
	suspended_blank         ?EditBlankPosition
	suspended_read_position ?ReaderAnchor
	preview                 DesktopPreview
	source_outline          []OutlineHeading
	copied_code_block       ?int
	reader_layout           ?ReaderLayout
	blank_reader_layout     ?ReaderLayout
	reader_pages            ReaderPages
	reader_scroll           ?f64
	mode                    DesktopMode
	read_only               bool
	visual                  VisualEditor
	table_menu              ?VisualTableMenu
	paper_options           string
	paged                   bool
	sheets                  SheetLayout
	show_ruler bool
	ruler_offset f64
	ruler_drag ?RulerDrag
	chapter_drag ?ChapterDrag
	paper_zoom int
	two_pages bool
	allow_orphans bool
	margin_click            string
	margin_time             i64
	object_drag             ?ObjectDrag
	image_move              ?ImageMove
	image_hover_frames      []ui.Rect
	image_hover             int = -1
	table_regions           []TableMenuRegion
	table_insertions        []TableInsertionTarget
	table_insert_hover      string
	table_insert_symbol     ?TableInsertionSymbol
	table_axis_selection    ?TableAxisSelection
	table_range_drag        ?TableRangeDrag
	table_axis_drag         ?TableAxisDrag
	table_block_drag        ?TableBlockDrag
	table_fill_edit         ?TableFillEdit
	table_hover             int = -1
	slash_menu              ?SlashMenu
	snippet                 ?MarkdownSnippet
	sidebar_visible         bool = true
	compact_inspector       bool
	compact_override        bool
	inspect_document        bool
	data_inspector          &DataInspector = &DataInspector{}
	inspect_spacing         bool
	inspect_grid_page       int
 chart_draft TableChartDraft
	inspect_image_page      int = 1
	inspect_paper_page      int
	navigation DocumentNavigation
	thumbnail_offset f64
	nav_page int
	nav_view_height f64
	resize_page_pending bool
	sidebar_tab             SidebarTab
	sidebar_offsets         [6]f64
	history_key             string
	native_round string
	version_rows            []VersionEvent
	version_error           string
	agent                   AgentPane
	paint_design ?ParagraphDesign
	outline_resize          SidebarResize
	status                  UiText
	status_detail           string
	plugin_failure          ?PluginRunFailure
	selected                int = -1
	preview_y               f64
	preview_mount_y         f64
	preview_mount_x         f64
	reader_mount_top        f64
	reader_mount_bottom     f64
	preview_source          string
	editor_y                f64
	editor_mount_y          f64
	source_editor_view      ?SourceEditorView
	source_geometry         ?SourceGeometry
	source_restore_offset   ?f64
	source_highlight        ?SourceHighlight
	search_highlight        ?ui.TextViewRange
	editor_selection        ui.TextSelection
	source_vertical         ?SourceVerticalTarget
	reveal_source           bool
	returns                 []ReferencePosition
	images                  map[string]ui.TextViewImage
	mermaid_images          map[int]ui.TextViewImage
	mermaid_doc             ui.TextViewDocument
	image_layout_doc        ui.TextViewDocument
	review                  ReviewPane
	task_history            PreviewTaskHistory
}

fn (app &Desktop) title() string {
	if app.path.len > 0 {
		return os.file_name(app.path)
	}
	if app.imported_title != '' {
		return app.imported_title
	}
	name := tr(.untitled)
	return if app.untitled_number > 1 { '${name} ${app.untitled_number}' } else { name }
}

fn (mut app Desktop) set_status(key UiText, detail string) {
	app.status = key
	app.status_detail = detail
}

fn (app &Desktop) status_text() string {
	return diagnostic(app.status, app.status_detail)
}

fn diagnostic(key UiText, detail string) string {
	label := tr(key)
	return if detail == '' { label } else { '${label} — ${detail}' }
}

fn (app &Desktop) plain_text() !string {
	doc := MarkdownHost{}.parse(app.source)!
	return doc.to_text()
}

fn (mut app Desktop) open_document(path string) ! {
	absolute := os.real_path(path)
	original := read_desktop_document(absolute)!
	app.load_document(absolute, original)!
}

fn (mut app Desktop) load_document(absolute string, original vmarkdown.MarkdownFile) ! {
	preview := build_preview(original.text)!
	app.chart_draft=TableChartDraft{}
 app.path = absolute
	app.reader_pages = ReaderPages{}
	app.original = original
	app.visual.history = VisualEditHistory{}
	app.source = original.text
	app.replace_preview(preview)
	if native_path(absolute) { app.native_load()! }
	app.mode = .edit
	app.preview_y = 0
	app.returns.clear()
	app.set_status(.none, '')
}

fn (app &Desktop) dirty() bool {
	if app.review.tracking {
		return false
	}
	return app.source != app.original.text || app.visual.pending_lines > 0
}

fn (app &Desktop) has_saved_suggestions() bool {
	return app.review.tracking && app.review.entries.any(it.state == .pending && it.author == app.review.author)
}

fn (app &Desktop) can_save() bool {
	return app.id != '' && (app.path == '' || app.dirty() || app.has_saved_suggestions())
}

fn (mut app Desktop) save_document() ! {
	if app.review.tracking && app.source != app.original.text {
		return error(tr(.review_accept_to_save))
	}
	if native_path(app.path) {
		native_store_text(app.path,app.original.text,app.source,app.package_layout(),none,app.native_layout)!
		app.native_layout=app.package_layout()
		app.original=read_desktop_document(app.path)!
		app.set_status(.saved,'')
		return
	}
	vmarkdown.save_markdown_file_if_unchanged(app.path, app.original, app.source)!
	app.original = vmarkdown.read_markdown_file(app.path)!
	app.set_status(.saved, '')
}

fn (mut app Desktop) update_preview() ! {
	app.replace_preview(build_preview(app.source)!)
}

fn (mut app Desktop) replace_preview(preview DesktopPreview) {
	cached := if app.paged || app.cards.len > 0 {
		?ReaderLayout(none)
	} else if old := app.reader_layout {
		if patch := preview.layout_patch {
			if layout := patch.apply(old.layout, preview.doc) {
				?ReaderLayout(ReaderLayout{ ...old, layout: layout })
			} else {
				none
			}
		} else {
			none
		}
	} else {
		none
	}
	app.install_preview(preview)
	app.mermaid_images.clear()
	app.mermaid_doc = ui.TextViewDocument{}
	app.image_layout_doc = ui.TextViewDocument{}
	app.reader_layout = cached
	if preview.doc.root.children.len > reader_page_blocks {
		app.reader_pages.stale = true
	} else {
		app.reader_pages = ReaderPages{}
	}
	app.reader_scroll = none
}

fn (mut app Desktop) install_preview(preview DesktopPreview) {
	app.preview_suspended = false
	app.suspended_blank = none
	app.suspended_read_position = none
	app.copied_code_block = none
	app.table_menu = none
	app.table_axis_selection = none
	app.table_range_drag = none
	app.table_axis_drag = none
	app.table_block_drag = none
	app.table_fill_edit = none
	app.visual.vertical_goal = none
	app.source_vertical = none
	app.visual.selection = VisualSelection{}
	app.search_highlight = none
	if app.block_views.len > 0 {
		app.reindex_cards(preview.doc.code_blocks)
	}
	app.preview = preview
	app.visual.blank = none
	app.blank_reader_layout = none
	app.preview_source = app.source
	app.source_outline = preview.source_outline
	app.selected = -1
	app.returns.clear()
}
