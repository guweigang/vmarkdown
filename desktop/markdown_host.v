module main

import vmarkdown

// Only the host interprets Markdown. Projections keep source byte positions.
struct MarkdownHost {}

fn (_ MarkdownHost) parse_projected(markdown string) !vmarkdown.Document {
	return vmarkdown.parse_with_limits(markdown, desktop_parse_options, desktop_preview_limits)!
}

fn (host MarkdownHost) parse(source string) !vmarkdown.Document {
	markdown, _ := project_block_citations(source)
	return host.parse_projected(markdown)!
}

// Package metadata is visible to the host, never executed as HTML.
fn (_ MarkdownHost) structure(source string) !vmarkdown.Document {
	return vmarkdown.parse_with_limits(source, vmarkdown.ParseOptions{ ...desktop_parse_options, no_html_blocks: false, no_html_spans: false }, desktop_preview_limits)!
}

fn (_ MarkdownHost) citation_tokens(source string) !vmarkdown.Document {
	return vmarkdown.parse_with_limits(source, vmarkdown.ParseOptions{
		...desktop_parse_options
		no_html_spans: false
	}, desktop_preview_limits)!
}

fn (_ MarkdownHost) objects(source string) !vmarkdown.Document {
	return vmarkdown.parse_with_limits(source, vmarkdown.ParseOptions{
		...desktop_parse_options
		latex_math:     true
		no_html_blocks: false
		no_html_spans:  false
	}, desktop_preview_limits)!
}

fn (_ MarkdownHost) render_html(source string) !string {
	return vmarkdown.render_html_with_limits(source,
		vmarkdown.HtmlRenderOptions{ parser: desktop_parse_options, task_mark_offsets: true },
		vmarkdown.HtmlRenderLimits{ max_input_bytes: desktop_document_bytes + 1024 * 1024, max_output_bytes: 32 * 1024 * 1024 })
}
