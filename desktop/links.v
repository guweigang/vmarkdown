module main

import net.urllib
import os
import ui
import vmarkdown

fn windows_drive_path(path string) bool {
	return path.len >= 3 && path[0].is_letter() && path[1] == `:` && path[2] in [`/`, `\\`]
}

fn local_file_url_path(url urllib.URL) ?string {
	if url.host != '' && url.host.to_lower() != 'localhost' {
		return none
	}
	if user := url.user {
		if user.username != '' || user.password_set {
			return none
		}
	}
	mut path := url.path
	$if windows {
		// The URL parser leaves all three leading slashes when the host is empty.
		if url.host == '' && path.starts_with('///') {
			path = path[2..]
		}
		if path.starts_with('//') {
			return none
		}
		// file:///C:/... has a URI slash before the Windows drive letter.
		if path.starts_with('/') && windows_drive_path(path[1..]) {
			path = path[1..]
		}
	}
	if !os.is_abs_path(path) || path.contains('\x00') {
		return none
	}
	return os.norm_path(path)
}

// A project link can put a relative filename right after file://. Decode
// it as a path, while leaving absolute file URLs to the URL parser.
fn relative_file_markdown_path(href string) ?string {
	scheme := 'file://'
	if href.len <= scheme.len || href[..scheme.len].to_lower() != scheme {
		return none
	}
	suffix := href[scheme.len..]
	if suffix.starts_with('/') || href.trim_space() != href
		|| href.bytes().any(it < 32 || it == 127) {
		return none
	}
	path := (urllib.parse('./' + suffix) or { return none }).path.trim_string_left('./')
	if path == '' || path.starts_with('/') || path.contains('\\') || path.contains(':')
		|| path.bytes().any(it < 32 || it == 127)
		|| (!vmarkdown.is_markdown_file_path(path) && !native_path(path)) {
		return none
	}
	// Dotted first segments followed by a slash are ambiguous with a URL
	// host. An explicit ./ prefix identifies them as local directories.
	first := path.all_before('/')
	if first.to_lower() == 'localhost' || first.contains('@')
		|| (first.len < path.len && first !in ['.', '..'] && first.contains('.')) {
		return none
	}
	return path
}

fn local_markdown_link(href string, document string) ?string {
	if relative := relative_file_markdown_path(href) {
		if document == '' {
			return none
		}
		return os.norm_path(os.join_path(os.dir(document), relative))
	}
	raw_url := $if windows {
		if windows_drive_path(href) { 'file:///' + href.replace('\\', '/') } else { href }
	} $else {
		href
	}
	url := urllib.parse(raw_url) or { return none }
	if url.path == '' || url.path.contains('\x00')
		|| (!vmarkdown.is_markdown_file_path(url.path) && !native_path(url.path)) {
		return none
	}
	if user := url.user {
		if user.username != '' || user.password_set {
			return none
		}
	}
	match url.scheme {
		'' {
			if url.host != '' || href.starts_with('//') {
				return none
			}
		}
		'file' {
			return local_file_url_path(url)
		}
		else { return none }
	}
	if os.is_abs_path(url.path) {
		return os.norm_path(url.path)
	}
	if document == '' {
		return none
	}
	return os.norm_path(os.join_path(os.dir(document), url.path))
}

fn (mut window DesktopWindow) open_markdown_link(href string) bool {
	mut app := window.current()
	path := local_markdown_link(href, app.path) or { return false }
	app.capture_view()
	if !os.is_file(path) {
		app.set_status(.open_failed, path)
		ui.refresh()
		return true
	}
	window.open_tab(path) or {
		app.set_status(.open_failed, err.msg())
		ui.refresh()
		return true
	}
	window.restore_active()
	return true
}

fn (mut window DesktopWindow) navigate_url(href string) {
	if window.open_markdown_link(href) {
		return
	}
	if url := urllib.parse(href) {
		if url.scheme.to_lower() in ['http', 'https', 'mailto'] {
			ui.open_url(href)
			return
		}
	}
	mut app := window.current()
	app.navigate_anchor(href)
}
