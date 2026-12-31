module main

import crypto.sha256
import math
import net.http
import net.urllib
import os
import rand
import time
import ui

const max_remote_image_bytes = 24 * 1024 * 1024
const max_image_requests = 4
const max_document_remote_images = 32
const max_cached_remote_images = 128
const max_pending_remote_images = 64

struct ImageDownload {
	url  string
	path string
}

struct RemoteImages {
mut:
	completed map[string]ui.TextViewImage
	budget    CacheBudget
	revision  int
	requested map[string]bool
	queue     []string
	in_flight int
	results   chan ImageDownload = chan ImageDownload{cap: max_image_requests}
}

fn image_reference_count(node ui.TextViewNode) int {
	mut count := if node.kind == .image && node.url != '' { 1 } else { 0 }
	for child in node.children {
		count += image_reference_count(child)
	}
	return count
}

fn document_image_urls(root ui.TextViewNode) []string {
	mut urls := map[string]bool{}
	collect_image_urls(root, mut urls)
	return urls.keys()
}

fn collect_image_urls(node ui.TextViewNode, mut urls map[string]bool) {
	if node.kind == .image && node.url != '' {
		urls[node.url] = true
	}
	for child in node.children {
		collect_image_urls(child, mut urls)
	}
}

fn remote_image_url(src string) bool {
	lower := src.to_lower()
	return lower.starts_with('https://') || lower.starts_with('http://')
}

fn local_image_path(src string, document string) ?string {
	if native_path(document) { return native_cache(document,src) }
	if src == '' {
		return none
	}
	if src.to_lower().starts_with('file:') {
		url := urllib.parse(src) or { return none }
		return local_file_url_path(url)
	}
	if !os.is_abs_path(src) {
		url := urllib.parse(src) or { return none }
		if url.scheme != '' || document == '' {
			return none
		}
	}
	path := urllib.path_unescape(src) or { src }
	if os.is_abs_path(path) {
		return os.norm_path(path)
	}
	return os.norm_path(os.join_path(os.dir(document), path))
}

fn (mut app Desktop) resolve_images() {
	mut window := unsafe { desktop }
	mut resolved := map[string]ui.TextViewImage{}
	mut remote_count := 0
	for url in app.preview.image_urls {
		if remote_image_url(url) {
			if native_path(app.path) { continue }
			if remote_count >= max_document_remote_images || url.len > 4096 {
				continue
			}
			remote_count++
			if image := window.remote_images.completed[url] {
				window.remote_images.budget.touch(url, url.len, max_cached_remote_images, 1024 * 1024)
				resolved[url] = image
			} else {
				window.remote_images.request(url)
			}
		} else if path := local_image_path(url, app.path) {
			cached := app.images[url] or { ui.TextViewImage{} }
			resolved[url] = if cached.path == path {
				cached
			} else {
				desktop_image(path)
			}
		}
	}
	if resolved != app.images {
		app.reader_pages.stale = true
		app.reader_layout = none
		app.blank_reader_layout = none
		app.image_layout_doc = ui.TextViewDocument{}
		app.images = resolved.move()
	}
}

// TextView's resolver gives its dimensions priority over the HTML attributes.
// Resolve the size per node so sites using the same image can size it separately.
fn size_preview_images(node ui.TextViewNode, images map[string]ui.TextViewImage) ui.TextViewNode {
	if node.kind == .image {
		image := images[node.url] or { return node }
		if image.width <= 0 || image.height <= 0 {
			return node
		}
		width := if node.width > 0 {
			node.width
		} else if node.height > 0 {
			math.max(1, node.height * image.width / image.height)
		} else {
			image.width
		}
		height := if node.height > 0 {
			node.height
		} else {
			math.max(1, width * image.height / image.width)
		}
		return ui.TextViewNode{ ...node, width: width, height: height }
	}
	if node.children.len == 0 {
		return node
	}
	return ui.TextViewNode{ ...node, children: node.children.map(size_preview_images(it, images)) }
}

fn (mut images RemoteImages) request(url string) {
	if url in images.requested || images.queue.len >= max_pending_remote_images {
		return
	}
	images.requested[url] = true
	images.queue << url
	$if !macos {
		if images.in_flight == 0 {
			ui.after(0.1, collect_remote_images)
		}
	}
	images.start_requests()
}

fn (mut images RemoteImages) start_requests() {
	for images.in_flight < max_image_requests && images.queue.len > 0 {
		url := images.queue[0]
		images.queue.delete(0)
		images.in_flight++
		spawn fetch_preview_image(url, images.results)
	}
}

fn collect_remote_images() {
	mut window := unsafe { desktop }
	mut images := &window.remote_images
	revision := images.revision
	for {
		select {
			result := <-images.results {
				images.completed[result.url] = desktop_image(result.path)
				for victim in images.budget.touch(result.url, result.url.len, max_cached_remote_images,
					1024 * 1024) {
					images.completed.delete(victim)
					images.requested.delete(victim)
				}
				images.revision++
				images.in_flight--
			}
			else {
				break
			}
		}
	}
	images.start_requests()
	$if macos {
		if images.revision != revision {
			ui.refresh()
		}
	} $else {
		if images.in_flight > 0 {
			ui.after(0.1, collect_remote_images)
		}
	}
}

fn remote_image_ready(_ voidptr) {
	collect_remote_images()
}

fn fetch_preview_image(url string, results chan ImageDownload) {
	path := download_preview_image(url) or { '' }
	results <- ImageDownload{ url: url, path: path }
	$if macos {
		C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, remote_image_ready)
	}
}

fn download_preview_image(url string) !string {
	// The HTTP client counts the initial request in max_retries.
	response := http.fetch(
		url:                          url
		user_agent:                   desktop_http_user_agent
		header:                       http.new_header(
			key:   .accept
			value: desktop_http_image_accept
		)
		read_timeout:                 8 * time.second
		write_timeout:                8 * time.second
		max_retries:                  1
		stop_receiving_limit:         max_remote_image_bytes + 128 * 1024
		stop_copying_limit:           max_remote_image_bytes + 1
		max_total_decompressed_bytes: max_remote_image_bytes
		on_redirect:                  fn (_ &http.Request, _ int, target string) ! {
			if !remote_image_url(target) {
				return error('Image redirects must use HTTP or HTTPS')
			}
		}
	)!
	if response.status_code < 200 || response.status_code >= 300 || response.body.len == 0
		|| response.body.len > max_remote_image_bytes {
		return error('Could not download image')
	}
	dir := os.join_path(os.user_cache_dir()!, 'MarkDocX', 'Markdown Images')
	os.mkdir_all(dir)!
	path := os.join_path(dir, sha256.hexhash(url))
	temporary := path + '.' + rand.uuid_v4()
	defer { os.rm(temporary) or {} }
	os.write_file(temporary, response.body)!
	os.mv(temporary, path)!
	return path
}
