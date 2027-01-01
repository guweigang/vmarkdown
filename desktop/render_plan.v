module main

import json2

struct RenderPlan {
	version int
	theme   string
	pages   []RenderPage
}

struct RenderPage {
	layout  string
	widgets []string
}

fn (plan RenderPlan) validate(raw json2.Any, count int) ! {
	if raw !is map[string]json2.Any { return error('Expected render object') }
	if raw.keys().any(it !in ['version', 'theme', 'pages']) || plan.version != 1
		|| plan.theme !in ['paper', 'midnight'] || plan.pages.len != count {
		return error('Invalid render plan')
	}
	items := raw['pages'] or { return error('Missing render pages') }
	if items !is []json2.Any { return error('Invalid render pages') }
	for i, item in items {
		if item !is map[string]json2.Any { return error('Invalid page') }
		page := plan.pages[i]
		if item.keys().any(it !in ['layout', 'widgets']) || page.layout !in ['cover', 'flow', 'columns']
			|| page.widgets.len > 2 || page.widgets.any(it !in ['cards', 'bars'])
			|| (page.widgets.len == 2 && page.widgets[0] == page.widgets[1]) {
			return error('Invalid layout or widget')
		}
	}
}
