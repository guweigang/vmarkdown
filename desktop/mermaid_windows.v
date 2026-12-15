module main

import encoding.base64
import net.urllib
import os
import strings
import time
import ui

const max_mermaid_dom_bytes = 48 * 1024 * 1024
const mermaid_result_start = '<output id="vmd-diagram">'

fn render_mermaid_diagram(source string, dark bool, path string) {
	renderer := &(unsafe { desktop }).mermaid_renderer
	spawn render_windows_mermaid_job(mermaid_resources(), source, dark, path, renderer.results)
}

fn receive_windows_mermaid() {
	renderer := &(unsafe { desktop }).mermaid_renderer
	mut result := MermaidResult{}
	if renderer.results.try_pop(mut result) == .success {
		mermaid_rendered(result.width, result.height)
	}
}

fn render_windows_mermaid_job(resources string, source string, dark bool, path string, results chan MermaidResult) {
	result := render_windows_mermaid(resources, source, dark, path) or {
		eprintln('Mermaid: ${err.msg()}')
		MermaidResult{}
	}
	results <- result
	ui.request_refresh()
}

fn mermaid_browser() !string {
	for base in [os.getenv('ProgramFiles(x86)'), os.getenv('ProgramFiles'), os.getenv('LOCALAPPDATA')] {
		if base == '' {
			continue
		}
		path := os.join_path(base, 'Microsoft', 'Edge', 'Application', 'msedge.exe')
		if os.is_file(path) {
			return path
		}
	}
	return error('Microsoft Edge is unavailable')
}

fn render_windows_mermaid(resources string, source string, dark bool, output string) !MermaidResult {
	browser := mermaid_browser()!
	dir := os.dir(output)
	page := os.join_path(dir, 'index.html')
	if !os.is_file(page) {
		for name in ['mermaid.min.js', 'render.js'] {
			os.cp(os.join_path(resources, name), os.join_path(dir, name))!
		}
		template := os.read_file(os.join_path(resources, 'index.html'))!
		os.write_file(page, template.replace('</body>', '<script defer src="job.js"></script></body>'))!
	}
	encoded := base64.encode_str(source)
	os.write_file(os.join_path(dir, 'job.js'), "
		const source = new TextDecoder().decode(Uint8Array.from(atob('${encoded}'), c => c.charCodeAt(0)));
		window.renderMermaid(source, ${dark}).then(result => {
			const output = document.createElement('output');
			output.id = 'vmd-diagram';
			output.textContent = [result.width, result.height, result.png].join('|');
			document.body.append(output);
		});
	")!
	segments := page.replace('\\', '/').split('/')
	page_url := 'file:///' + segments[0] + '/' + segments[1..].map(urllib.path_escape(it)).join('/')
	mut process := os.new_process(browser)
	process.create_no_window = true
	process.set_args([
		'--headless',
		'--dump-dom',
		'--timeout=10000',
		'--virtual-time-budget=4000',
		'--disable-background-networking',
		'--disable-background-mode',
		'--disable-extensions',
		'--no-first-run',
		'--no-default-browser-check',
		'--user-data-dir=' + os.join_path(dir, 'edge-profile'),
		page_url,
	])
	process.set_redirect_stdio()
	process.run()
	defer {
		close_windows_process_pipes(process)
		process.close()
	}
	if process.pid <= 0 {
		return error('Could not start the Mermaid renderer')
	}
	data := unsafe { &os.WProcess(process.wdata) }
	deadline := time.ticks() + 16000
	mut dom := strings.new_builder(8192)
	mut diagnostic := ''
	for {
		chunk := read_windows_process_pipe(data.child_stdout_read)
		dom.write_string(chunk)
		stderr := read_windows_process_pipe(data.child_stderr_read)
		if stderr != '' {
			diagnostic = stderr.all_before_last('\n').all_after_last('\n')
		}
		if dom.len > max_mermaid_dom_bytes || time.ticks() > deadline {
			process.signal_kill()
			process.wait()
			return error('Mermaid output exceeded its size or time limit')
		}
		if chunk == '' {
			if !process.is_alive() && !process.is_pending(.stdout) {
				break
			}
			time.sleep(10 * time.millisecond)
		}
	}
	process.wait()
	result := dom.str().all_after(mermaid_result_start).all_before('</output>').split('|')
	if result.len != 3 || result[0].f64() <= 0 || result[1].f64() <= 0 || result[2].len == 0 {
		return error('renderer exited with code ${process.code}, DOM size ${dom.len}: ${diagnostic}')
	}
	png := base64.decode(result[2])
	os.write_file_array(output, png)!
	return MermaidResult{ width: result[0].f64(), height: result[1].f64() }
}
