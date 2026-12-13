module main

#flag darwin -framework WebKit
#flag darwin -fno-objc-arc
#include "@VMODROOT/desktop/mermaid_webkit_darwin.m"

fn C.vmd_render_mermaid(&char, &char, bool, &char, fn (f64, f64))

fn render_mermaid_diagram(source string, dark bool, path string) {
	C.vmd_render_mermaid(mermaid_resources().str, source.str, dark, path.str, mermaid_rendered)
}
