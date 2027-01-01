module main

import os
import json2
import rand

struct WorkEdit {
	line   int
	before string
	after  string
	reason string
}

struct ProposalItem {
	id string
	value string
	kind string
	theme string
	series []string
}

struct WorkflowReceipt {
	action string
	signature string
	summary string
	scalar string
	citations []string
	paragraph string
	result string
	claim string
}

struct ProposalCheckpoint {
	blocked int @[omitempty]
	rows []string @[omitempty]
	version string
	mask int
	formulas []string
}

struct AgentTurn {
	blocked_mask int @[omitempty]
	anchors []EditAnchor @[omitempty]
	proof_digest string @[omitempty]
	relocated bool @[omitempty]
	checkpoints []ProposalCheckpoint @[omitempty]
	resume_version string @[omitempty]
	applied_version string @[omitempty]
	applied_mask int @[omitempty]
	rejected_mask int @[omitempty]
	proposal_rows []string @[omitempty]
	actual_formulas []string @[omitempty]
	flow string @[omitempty]
	flow_port int @[omitempty]
	records []WorkflowReceipt @[omitempty]
	changes []ProposalItem @[omitempty]
	calculation string @[omitempty]
	citations []string @[omitempty]
	outline    bool @[omitempty]
	model_name string @[omitempty]
	question   string
	answer     string
	tool       string
	version    string
	line       int
	edits      []WorkEdit
	model      bool
	plan       []string
	done       int
	issues     int
	refs       []int
	ask        string
	options    []string
	gaps       int
}

struct ChatThread {
	turns []AgentTurn
	draft string
	mode  int
}

struct AgentHistory {
	archives []ChatThread
	key      string
	turns    []AgentTurn
}

struct AgentPane {
mut:
	inventory_progress string
	follow    int
	archives  []ChatThread
	submitted string
	key       string
	turns     []AgentTurn
	draft     string
	notice    string
	ticket    string
	preview   string
	step      int
	mode      int
}

fn agent_key(path string, id string) string {
	return if path == '' { 'draft-' + id } else { review_digest(os.real_path(path)) }
}

fn agent_history_path(key string) string {
	return os.join_path(os.home_dir(), 'Library', 'Application Support', app_name, 'Agent', key + '.json')
}

fn agent_load(key string) ![]AgentTurn { return agent_history(key)!.turns }

fn agent_history(key string) !AgentHistory {
	if key.starts_with('draft-') { return AgentHistory{ key: key } }
	path := agent_history_path(key)
	if !os.exists(path) { return AgentHistory{ key: key } }
	if os.is_link(path) || os.file_size(path) > 2 * 1024 * 1024 * 8 {
		return error('Invalid session')
	}
	saved := json2.decode[AgentHistory](os.read_file(path)!, strict: true)!
	if saved.key != key || saved.turns.len > 30 { return error('Session mismatch') }
	return saved
}

fn agent_store(key string, turns []AgentTurn) ! { save_chats(key, turns, [])! }

fn save_chats(key string, turns []AgentTurn, archives []ChatThread) ! {
	if key.starts_with('draft-') { return }
	path := agent_history_path(key)
	if turns.len == 0 && archives.len == 0 {
		if os.exists(path) { os.rm(path)! }
		return
	}
	dir := os.dir(path)
	os.mkdir_all(dir, mode: 0o700)!
	if os.is_link(dir) || os.is_link(path) { return error('Invalid session path') }
	data := json2.encode(AgentHistory{archives, key, turns})
	if data.len > 2 * 1024 * 1024 * 8 { return error('Session too large') }
	temp := path + '.' + rand.uuid_v4()
	defer { if os.exists(temp) { os.rm(temp) or {} } }
	os.write_file(temp, data)!
	os.chmod(temp, 0o600)!
	os.rename(temp, path)!
}

fn (mut app Desktop) load_agent() {
	key := agent_key(app.path, app.id)
	if app.agent.key == key { return }
	app.agent = AgentPane{ key: key }
	history := agent_history(key) or {
		app.agent.notice = '无法恢复会话 / Cannot restore chat'
		return
	}
	app.agent.turns = history.turns
	app.agent.archives = history.archives
}

fn (pane AgentPane) context(version string) []string {
	mut recent := []string{}
	for turn in pane.turns {
		if turn.version != version || turn.edits.len != 0 || turn.tool in ['read_reviews', 'inventory'] || turn.tool.starts_with('audit:') || turn.tool.starts_with('task:') {
			continue
		}
		recent << agent_clip(turn.question, 100) + ' → ' + agent_clip(turn.answer, 180)
	}
	return if recent.len > 2 { recent[recent.len - 2..].clone() } else { recent }
}

fn agent_clip(value string, n int) string {
	if value.len <= n { return value }
	r := value.runes()
	return if r.len <= n { value } else { r[..n].string() }
}

fn (mut pane AgentPane) switch_chat(index int) ! {
	if pane.ticket != '' { return }
	mut archive := pane.archives.clone()
	mut next := ChatThread{}
	if index >= 0 {
		next = archive[index] or { return }
		archive.delete(index)
	}
	if pane.turns.len > 0 || pane.draft != '' {
		archive.prepend(ChatThread{pane.turns, pane.draft, pane.mode})
	}
	save_chats(pane.key, next.turns, archive)!
	pane = AgentPane{ key: pane.key, turns: next.turns, archives: archive, draft: next.draft, mode: next.mode }
}
