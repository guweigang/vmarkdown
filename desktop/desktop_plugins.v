module main

import encoding.utf8
import json2
import net.urllib
import strings
import ui
import vmarkdown

struct PluginHeading {
	label  string
	level  int
	offset int
	anchor string
}

struct DesktopPluginPatch {
	start int    @[required]
	end   int    @[required]
	text  string @[required]
}

const desktop_plugin_manifest_prefix = '// markdocx-plugin:'
const data_operations = ['check','refresh','compare','change','generate']
const desktop_plugin_read_capabilities = ['document.data', 'document.presentation', 'document.text', 'document.selection', 'markdown.ast', 'document.objects']
const desktop_plugin_write_capabilities = ['document.edit', 'review.write']

struct InstalledDesktopPlugin {
	path     string
	manifest DesktopPluginManifest
}

struct DesktopPluginManifest {
	api_version int                    @[json: 'apiVersion']
	id          string                 @[required]
	name        string                 @[required]
	commands    []DesktopPluginCommand
	functions   []DesktopFormulaDeclaration
	blocks []string
	bindings bool
}

struct DesktopPluginCommand {
	shortcut string @[omitempty]
	automation bool @[json: 'macro']
	id      string @[required]
	name    string @[required]
	reads   []string
	writes  []string
	queries map[string]DesktopPluginQuery
 object_kinds []string @[json: 'objectKinds'; omitempty]
}

struct DesktopPluginRange {
	start int @[required]
	end   int @[required]
}

struct DesktopPluginQuery {
	kinds []string
	scope string = 'document'
	range ?DesktopPluginRange
}

struct DesktopPluginSelection {
	start int
	end   int
	text  string
}

struct DesktopPluginAst {
	version int = 1
	queries map[string][]DesktopPluginNode
}

struct DesktopPluginNode {
	kind       string
	path       string
	depth      int
	start      int
	end        int
	attributes map[string]json2.Any @[omitempty]
}

struct DesktopPluginOutcome {
	data_request string @[json: 'dataRequest'; omitempty]
	render RenderPlan @[omitempty]
	slides []int @[omitempty]
	reviews []MacroReview
	snapshot string
	edits    []DesktopPluginPatch
	message  string
}

fn valid_desktop_plugin_id(id string) bool {
	return id.len > 0 && id.len <= 128 && (id[0].is_digit() || (id[0] >= `a` && id[0] <= `z`))
		&& id.bytes().all((it >= `a` && it <= `z`) || it.is_digit() || it in [`.`, `-`, `_`])
}

fn desktop_plugin_manifest(script string) !DesktopPluginManifest {
	header := script.all_before('\n').trim_space().trim_string_left('\uFEFF')
	if !header.starts_with(desktop_plugin_manifest_prefix) {
		return error(tr(.plugin_manifest_required))
	}
	declaration := header.all_after(desktop_plugin_manifest_prefix)
	version := json2.decode[map[string]json2.Any](declaration, strict: true)!
	if (version['apiVersion'] or { json2.Any(0) }).int() != 3 {
		return error('Unsupported MarkDocX plugin API version.')
	}
	manifest := json2.decode[DesktopPluginManifest](declaration, strict: true)!
	if !valid_desktop_plugin_id(manifest.id) || manifest.name.trim_space() == '' {
		return error('A plugin requires a stable ID and a name.')
	}
	if manifest.bindings && manifest.blocks.len == 0 { return error('Bindings require a dedicated block plugin.') }
	if manifest.blocks.len > 0 {
		if manifest.blocks.len != 1 || manifest.functions.len != 0 || manifest.commands.len != 0 {
			return error('Declare one block in a dedicated plugin.')
		}
		mut registry := vmarkdown.BlockRegistry{}
		registry.register(manifest.blocks[0], manifest.id)!
	} else if manifest.functions.len > 0 {
		if manifest.functions.len != 1 || manifest.commands.len != 0 {
			return error('Declare one table function in a dedicated plugin.')
		}
		manifest.functions[0].signature()!
	} else if manifest.commands.len == 0 {
		return error('A plugin requires a command or a table function.')
	}
	mut shortcuts := map[string]bool{}
	mut commands := map[string]bool{}
	for command in manifest.commands {
		if !valid_desktop_plugin_id(command.id) || command.name.trim_space() == '' || commands[command.id] {
			return error('Each command requires a unique stable ID and a name.')
		}
		commands[command.id] = true
		if command.shortcut != '' {
			if !command.automation || !valid_macro_shortcut(command.shortcut) || shortcuts[command.shortcut] {
				return error(tr(.macro_conflict))
			}
			shortcuts[command.shortcut] = true
		}
		if 'document.data' in command.reads && (command.reads.len!=1 || command.writes.len!=0) {
			return error('document.data must be used alone')
		}
		if !command.automation && 'review.write' in command.writes {
			return error('review.write requires macro: true.')
		}
		if ('document.objects' in command.reads) != (command.object_kinds.len>0)
            || (command.object_kinds.len>0 && (command.automation || !valid_object_kinds(command.object_kinds))) {
            return error('document.objects requires explicit, distinct objectKinds on a run command')
        }
        if command.automation && 'markdown.ast' in command.reads {
			return error('Use document.text for macro collections, or run() for named AST queries.')
		}
		if 'document.presentation' in command.reads && (command.automation || command.writes.len > 0 || command.reads.len != 1) {
			return error('Presentation requires a dedicated read-only command.')
		}
		for capability in command.reads {
			if capability !in desktop_plugin_read_capabilities {
				return error('Unknown plugin read capability: ' + capability)
			}
		}
		for capability in command.writes {
			if capability !in desktop_plugin_write_capabilities {
				return error('Unknown plugin write capability: ' + capability)
			}
		}
		if (command.queries.len > 0) != ('markdown.ast' in command.reads) {
			return error('Named AST queries require the markdown.ast capability.')
		}
		for id, query in command.queries {
			if !valid_desktop_plugin_id(id) || query.scope !in ['document', 'selection']
				|| (query.scope == 'selection' && query.range != none) {
				return error('Invalid AST query: ' + id)
			}
			for kind in query.kinds {
				vmarkdown.AstNodeKind.from_string(kind) or { return error('Unknown AST node kind: ' + kind) }
			}
		}
	}
	return manifest
}

fn desktop_plugin_context(command DesktopPluginCommand, source string, selection ?DesktopPluginSelection, snapshot string, answers map[string]string) !string {
	return MarkdownHost{}.plugin_snapshot(command,source,selection,snapshot,answers)!
}

fn (host MarkdownHost) plugin_snapshot(command DesktopPluginCommand, source string, selection ?DesktopPluginSelection, snapshot string, answers map[string]string) !string {
    mut parsed:=?vmarkdown.Document(none)
    mut context := {
        'snapshot': json2.Any(snapshot)
	}
	if 'document.data' in command.reads && command.automation {
		context['dataEnabled'] = json2.Any(true)
	}
	if command.automation && answers.len != 0 {
		context['inputs'] = json2.decode[json2.Any](json2.encode(answers))!
	}
	if 'document.presentation' in command.reads {
		reading := vmarkdown.presentation_projection(source, {})!
		context['presentation'] = json2.decode[json2.Any](json2.encode({'kinds':reading.blocks.map(it.kind)}))!
	}
	if 'document.text' in command.reads {
		context['source'] = json2.Any(source)
		if command.automation {
			doc:=host.parse(source)!
            parsed=doc
            context['model'] = json2.decode[json2.Any](json2.encode(host.model(source,doc)))!
		}
	}
	if 'document.selection' in command.reads {
		context['selection'] = if selected := selection {
			json2.decode[json2.Any](json2.encode(selected))!
		} else {
			json2.Any(json2.null)
		}
	}
	if 'document.objects' in command.reads {
        if !valid_object_kinds(command.object_kinds) { return error('Invalid object grant') }
        objects:=host.inventory(source,command.object_kinds)!
        payload:=json2.encode(objects)
        if payload.len>4*1024*1024 {return error('Object inventory too large. Request fewer kinds.')}
        context['objects']=json2.decode[json2.Any](payload)!
    }
    if 'markdown.ast' in command.reads {
		result := host.query(source,command.queries,selection,parsed)!
		context['ast'] = json2.decode[json2.Any](json2.encode(result))!
	}
	return json2.encode(context)
}

fn desktop_plugin_ast(source string, queries map[string]DesktopPluginQuery, selection ?DesktopPluginSelection) !DesktopPluginAst {
	return MarkdownHost{}.query(source,queries,selection,none)!
}

fn (host MarkdownHost) query(source string,queries map[string]DesktopPluginQuery,selection ?DesktopPluginSelection,parsed ?vmarkdown.Document) !DesktopPluginAst {
    mut answers := map[string][]DesktopPluginNode{}
	mut active := map[string]DesktopPluginQuery{}
	for name, query in queries {
		answers[name] = []
		mut range := query.range
		if query.scope == 'selection' {
			selected := selection or { continue }
			if selected.start == selected.end {
				continue
			}
			range = DesktopPluginRange{ start: selected.start, end: selected.end }
		}
		if bounds := range {
			if bounds.start < 0 || bounds.end < bounds.start || bounds.end > source.len
				|| !plugin_byte_boundary(source, bounds.start) || !plugin_byte_boundary(source, bounds.end) {
				return error('Invalid UTF-8 AST query range: ' + name)
			}
		}
		active[name] = DesktopPluginQuery{ ...query, range: range }
	}
	if active.len == 0 {
		return DesktopPluginAst{ queries: answers }
	}
	doc := parsed or {host.parse(source)!}
	mut headings := map[int]PluginHeading{}
	if active.values().any(it.kinds.len == 0 || 'heading' in it.kinds) {
		for heading in plugin_headings(headings_from_ast(doc)) {
			headings[heading.offset] = heading
		}
	}
	mut target := &answers
	doc.walk(fn [headings, active, mut target] (visit vmarkdown.AstVisit) bool {
		kind := visit.kind.str()
		for name, query in active {
			if query.kinds.len > 0 && kind !in query.kinds {
				continue
			}
			if range := query.range {
				if !visit.span.is_valid() || visit.span.start < range.start || visit.span.end > range.end {
					continue
				}
			}
			projected := desktop_plugin_node(visit, headings)
			unsafe { (*target)[name] << projected }
		}
		return true
	})
	return DesktopPluginAst{ queries: answers }
}

fn desktop_plugin_node(visit vmarkdown.AstVisit, headings map[int]PluginHeading) DesktopPluginNode {
	mut attributes := map[string]json2.Any{}
	node := visit.node
	if node is vmarkdown.HeadingNode {
		attributes['level'] = json2.Any(node.level)
		if heading := headings[visit.span.start] {
			attributes['label'] = json2.Any(heading.label)
			attributes['anchor'] = json2.Any(heading.anchor)
		}
	} else if node is vmarkdown.LinkNode {
		attributes['url'] = json2.Any(node.url)
		if node.text.all(it is vmarkdown.TextNode) {
			attributes['text'] = json2.Any(node.text.map((it as vmarkdown.TextNode).text).join(''))
		}
	}
	return DesktopPluginNode{
		kind:       visit.kind.str()
		path:       visit.path
		depth:      visit.depth
		start:      visit.span.start
		end:        visit.span.end
		attributes: attributes
	}
}

fn desktop_plugin_selection(app &Desktop) ?DesktopPluginSelection {
	mut start := byte_offset(app.source, app.editor_selection.anchor)
	mut end := byte_offset(app.source, app.editor_selection.caret)
	if range := app.rendered_selection() {
		index := block_at_rendered(app.preview.visual_blocks, range.start, range.end)?
		block := app.preview.visual_blocks[index]
		span := block.source_change(VisualChange{
			start: range.start - block.range.start
			end:   range.end - block.range.start
		})?
		start = span.start
		end = span.end
	} else if app.mode == .preview {
		return none
	}
	if start > end {
		start, end = end, start
	}
	if start < 0 || end > app.source.len {
		return none
	}
	return DesktopPluginSelection{ start: start, end: end, text: app.source[start..end] }
}

fn desktop_plugin_outcome(command DesktopPluginCommand, result string, snapshot string) !DesktopPluginOutcome {
	fields := json2.decode[map[string]json2.Any](result, strict: true)!
	if 'document.data' in command.reads {
		if command.reads.len!=1 || command.writes.len!=0 || fields.len!=2 || 'snapshot' !in fields || 'dataRequest' !in fields {return error(tr(.plugin_patch_invalid))}
		request:=json2.decode[DesktopPluginOutcome](result,strict:true)!
		if request.snapshot!=snapshot || request.data_request !in data_operations {return error(tr(.plugin_patch_invalid))}
		return request
	}
	if 'document.presentation' in command.reads {
		if fields.keys().any(it !in ['snapshot','slides','render']) { return error('Only slide boundaries are permitted.') }
		deck := json2.decode[DesktopPluginOutcome](result, strict:true)!
		if deck.snapshot != snapshot || deck.slides.len == 0 || deck.slides.len > 300 || deck.slides[0] != 0 {
			return error('Invalid presentation plan')
		}
		if raw := fields['render'] { deck.render.validate(raw, deck.slides.len)! }
		for i, at in deck.slides {
			if at >= 3000 || (i > 0 && at <= deck.slides[i-1]) { return error('Invalid slide boundary') }
		}
		return deck
	}
	if fields.keys().any(it !in ['snapshot', 'edits', 'message'] && !(it == 'reviews' && command.automation)) {
		return error('Unknown plugin result field.')
	}
	outcome := json2.decode[DesktopPluginOutcome](result, strict: true)!
	if outcome.reviews.len > 0 {
		if !command.automation || 'review.write' !in command.writes {return error('Declare review.write to add comments or suggestions.')}
		if outcome.snapshot != snapshot || outcome.edits.len > 0 {return error(tr(.plugin_patch_invalid))}
	}
	if outcome.edits.len > 0 {
		if 'document.edit' !in command.writes {
			return error('Plugin must declare document.edit to change the document.')
		}
		if outcome.snapshot != snapshot {
			return error('Plugin edits must reference the command document snapshot.')
		}
	}
	return outcome
}

fn plugin_headings(headings []OutlineHeading) []PluginHeading {
	mut taken := map[string]bool{}
	mut suffixes := map[string]int{}
	mut result := []PluginHeading{cap: headings.len}
	for heading in headings {
		mut builder := strings.new_builder(heading.label.len)
		for r in heading.label.to_lower().runes() {
			if utf8.is_letter(r) || utf8.is_number(r) || r in [`-`, `_`] {
				builder.write_rune(r)
			} else if utf8.is_space(r) {
				builder.write_byte(`-`)
			}
		}
		slug := builder.str()
		if slug == '' {
			continue
		}
		mut anchor := slug
		for taken[anchor] {
			suffixes[slug]++
			anchor = slug + '-' + suffixes[slug].str()
		}
		taken[anchor] = true
		result << PluginHeading{
			label:  heading.label
			level:  heading.level
			offset: heading.source_offset
			anchor: anchor
		}
	}
	return result
}

fn (mut app Desktop) apply_desktop_plugin_patches(patches []DesktopPluginPatch) ! {
	if app.read_only { return error(tr(.read_only_mode)) }
	if app.review.tracking {
		return error(tr(.plugin_patch_invalid))
	}
	source, caret := desktop_plugin_apply_to_text(app.source, patches)!
	if source == app.source {
		return
	}
	preview := app.edit_preview(source)!
	if app.mode != .edit {
		app.restore_document_mode(.edit)
		if app.mode != .edit {
			return error(tr(.plugin_patch_invalid))
		}
	}
	app.accept_visual_source(source, preview, caret)
	app.visual.blank = none
	app.visual.selection = VisualSelection{}
	app.slash_menu = none
	app.snippet = none
	app.table_menu = none
}

fn desktop_plugin_apply_to_text(before string, patches []DesktopPluginPatch) !(string, int) {
	mut edits := []vmarkdown.MarkdownTextEdit{cap: patches.len}
	mut replacement_bytes := 0
	mut caret := before.len
	for patch in patches {
		replacement_bytes += patch.text.len
		if replacement_bytes > 2 * 1024 * 1024 {
			return error(tr(.plugin_patch_invalid))
		}
		if patch.start < caret {
			caret = patch.start
		}
		edits << vmarkdown.MarkdownTextEdit{
			span:        vmarkdown.SourceSpan{ start: patch.start, end: patch.end }
			replacement: patch.text
		}
	}
	source := vmarkdown.apply_markdown_edits(before, edits)!
	return source, caret
}

fn plugin_byte_boundary(source string, offset int) bool {
	return offset == source.len || source[offset] & 0xc0 != 0x80
}

fn (mut app Desktop) navigate_heading_fragment(fragment string) {
	anchor := urllib.path_unescape(fragment.trim_string_left('#')) or { return }
	for heading in plugin_headings(app.preview.headings) {
		if heading.anchor == anchor {
			for index, rendered in app.preview.headings {
				if rendered.source_offset == heading.offset && rendered.label == heading.label {
					app.select_heading(index)
					return
				}
			}
		}
	}
}

struct StudioReturnPoint {
	location int
	length int
	x f64
	y f64
}

struct DesktopPluginStudio {
mut:
	number int
	pane string
	log_lines []string
	target string
	target_source string
	panel_hidden bool
	folds map[int]int
	returns []StudioReturnPoint
	search ui.CodeSearchState
	caret int = -1
	selection_length int
	selection_pending bool
	open       bool
	text       string
	saved_text string
	path       string
	command    string
	selection  ?DesktopPluginSelection
	sample     bool = true
	test       ?DesktopPluginTrial
	formula_input string = '[1200]'
	error      string
	line       int
	failure    ?PluginRunFailure
}

struct DesktopPluginTrial {
	origin  string
	path    string
	before  string
	outcome DesktopPluginOutcome
}

struct PluginTypeDiagnostic {
	start   int
	length  int
	line    int
	column  int
	code    int
	message string
}

struct PluginTypeCompletion {
	name   string
	kind   string
	text   string
	start  int
	length int
}

struct PluginLanguageResult {
	info string
	formatted string
	position int = -1
	length int
	diagnostics []PluginTypeDiagnostic
	completions []PluginTypeCompletion
}

struct PluginLanguageState {
mut:
	inspect bool
	info string
	format bool
	started     bool
	timer       bool
	running     bool
	pending     bool
	complete    bool
	revision    u64
	changed_at  u64
	caret       int = -1
	active      int
	diagnostics []PluginTypeDiagnostic
	completions []PluginTypeCompletion
	error       string
}

struct PluginRunFailure {
	file    string
	command string
	line    int
	summary string
	detail  string
}

fn plugin_run_failure(file string, command string, message string) PluginRunFailure {
	first := message.all_before('\n').trim_space()
	mut summary := first
	mut line := 0
	if !file.ends_with('.js') {
		// The helper prefixes mapped TypeScript failures and compiler diagnostics
		// with their original source position. A generated JS line is not a TS line.
		location := first.trim_string_left('Error: ')
		if location.starts_with('plugin.ts:') {
			rest := location.all_after('plugin.ts:')
			line = rest.all_before(':').int()
			if line > 0 {
				summary = rest.all_after(':').trim_space()
				column := summary.all_before(':')
				if column.len > 0 && column.bytes().all(it.is_digit()) {
					summary = summary.all_after(':').trim_space()
				}
			}
		}
	} else {
		for frame in message.all_after('\n').split('\n') {
			stack := frame.trim_space()
			if stack.starts_with('at ') && stack.contains('markdocx-plugin.js:') {
				position := stack.all_after('markdocx-plugin.js:')
				field := position.split_any(':) ')[0] or { continue }
				line = field.int()
				if line > 0 { break }
			}
		}
	}
	return PluginRunFailure{
		file:    file
		command: command
		line:    line
		summary: summary.limit(180)
		detail:  message
	}
}

fn (failure PluginRunFailure) location(name string) string {
	return if failure.line > 0 { '${name}:${failure.line}' } else { name }
}
