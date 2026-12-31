module voffice

import json2

pub enum BlockKind {
	paragraph
	heading
	list_item
	rule
	table
	caption
	directory
	section
}

pub enum RunKind {
	text
	line_break
	page_break
	reference
	page_reference
	image
}

pub struct Run {
pub:
	size_half_points int      @[omitempty]
	reviews          []Review @[omitempty]
	kind             RunKind
	target           int
	wrap             Wrap
	text             string
	link             string
	bold             bool
	italic           bool
	underline        bool
	strike           bool
	code             bool
	highlight        bool
	superscript      bool
	subscript        bool
	// Image index in the host's resource array. Text holds alternative text.
	resource int
	width    f64
	height   f64
}

pub enum Wrap {
	inline_image
	left
	right
}

pub enum Alignment {
	left
	center
	right
}

pub struct Cell {
pub:
	across    int = 1
	down      int = 1
	alignment Alignment
	runs      []Run
}

pub struct Row {
pub:
	header    bool
	no_repeat bool
	cells     []Cell
}

// Distances are twips. Automatic line spacing uses 240 units per line.
pub struct ParagraphLayout {
pub:
	left   int
	first  int
	right  int
	before int
	after  int
	line   int
}

pub struct Block {
pub:
	paragraph  ParagraphLayout @[omitempty]
	kind       BlockKind
	bookmark   int
	page_label string // Formatted page of this bookmark in the host print layout.
	sequence   Sequence
	number     int
	layout     Section
	level      int
	runs       []Run
	rows       []Row
	list_id    int
}

pub struct List {
pub:
	ordered bool
	start   int = 1
	depth   int
}

pub enum Sequence {
	headings
	figure
	table
	equation
}

pub struct Section {
pub:
	header      string
	footer      string
	facing      bool
	even_header string
	even_footer string
	restart     int
	roman       int
}

// Geometry is in twentieths of a point. Text templates use {page} and {pages}.
pub struct Page {
pub:
	width      int = 11906
	height     int = 16838
	left       int = 1440
	top        int = 1440
	right      int = 1440
	bottom     int = 1440
	numbers    int
	hide_first bool
	title      string
	initial    Section
}

pub struct Document {
pub:
	page   Page
	blocks []Block
	lists  []List
}

// The host owns the resource bytes. They never cross the script boundary.
pub struct Resources {
pub:
	return_id string
	images    [][]u8
}

pub struct ExportRequest {
pub:
	version  int    = 1
	format   string = 'docx'
	document Document
}

pub type ExportHook = fn (request string) !string

struct Options {
	version       int
	heading_color string
	table_headers string
}

// Use a synchronous JSON exchange so a host can run the hook in an isolated
// VJSX session. Never accept markup, paths or replacement resources.
pub fn export_with_hook(doc Document, resources Resources, hook ExportHook) ![]u8 {
	request := json2.encode(ExportRequest{ document: doc },
		escape_unicode: true
		time_as_unix:   true
	)
	if request.len > 8 * 1024 * 1024 { return error('Office request too large') }
	response := hook(request)!
	if response.len > 4096 { return error('Office response too large') }
	fields := json2.decode[map[string]json2.Any](response)!
	if fields.keys().any(it !in ['version', 'table_headers', 'heading_color']) {
		return error('Unknown Office option')
	}
	options := json2.decode[Options](response, strict: true)!
	color := options.heading_color
	if options.version != 1 || options.table_headers !in ['', 'repeat', 'omit']
		|| (color != '' && (color.len != 6 || !color.bytes().all(it.is_hex_digit()))) {
		return error('Invalid Office export options')
	}
	return write_docx(doc, resources, options)
}

pub fn export_docx(doc Document, resources Resources) ![]u8 {
	return write_docx(doc, resources, Options{})
}
