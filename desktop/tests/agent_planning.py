"""Validate planner request scope and reject unsupported tools using the bundled helper."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import subprocess
import sys
from threading import Thread

requests = []


class Planner(BaseHTTPRequestHandler):
    def do_POST(self):
        req = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        requests.append(req)
        result = json.dumps({"steps": [req["model"]]})
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps({"choices": [{"message": {"content": result}}]}).encode())


helper = Path(sys.argv[1]) / "Contents/MacOS/markdocx-ai"
with ThreadingHTTPServer(("127.0.0.1", 0), Planner) as server:
    Thread(target=server.serve_forever, daemon=True).start()
    for name in ("contract", "write_file"):
        req = dict(mode=3, prompt="核对合同", port=server.server_port,
                   tool="plan_task", model=name, history=["SECRET"],
                   rows=[dict(line=1, text="contract formulas proof")])
        proc = subprocess.run([helper], input=json.dumps(req), text=True,
                              capture_output=True, timeout=15)
        assert "SECRET" not in json.dumps(requests[-1])
        if name == "contract":
            assert not proc.returncode
            assert json.loads(proc.stdout) == {"tool": "plan_task", "steps": ["contract"]}
        else:
            assert proc.returncode and not proc.stdout.strip()
    server.shutdown()
print("Planner request scope and write rejection passed")

# The model must see all read capabilities and no document data. Changing
# only its tool call must change dispatch, even for an identical prompt.
class Selector(BaseHTTPRequestHandler):
    def do_POST(self):
        req = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        requests.append(req)
        if tool == "quota":
            self.send_response(429)
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        choice = {"function": {"name": tool, "arguments": json.dumps(args)}, "type": "function", "id": "qa"}
        self.wfile.write(json.dumps({"choices": [{"message": {"tool_calls": [choice]}}]}).encode())


with ThreadingHTTPServer(("127.0.0.1", 0), Selector) as server:
    Thread(target=server.serve_forever, daemon=True).start()
    for tool, args in [
        ("list_headings", {"level": 2, "operation": "list"}),
        ("list_headings", {"level": 3, "operation": "count", "keyword": "Harness"}),
        ("read_table", {"query": "纸箱"}),
        ("list_objects", {"kind": "image", "operation": "list"}),
        ("read_section", {"section": "背景", "compare": "结论"}),
        ("find_text", {"keyword": "许可", "operation": "count"}),
        ("unsupported", {}),
        ("list_headings", {"level": 7}),
        ("write_file", {}),
        ("quota", {}),
    ]:
        req = dict(mode=0, select_tool=True, prompt="找出所有二级标题", port=server.server_port,
                   model="qa", history=["SECRET"], rows=[dict(line=1, text="SECRET")])
        result = json.loads(subprocess.check_output([helper], input=json.dumps(req), text=True, timeout=10))
        body = requests[-1]
        assert "SECRET" not in json.dumps(body)
        assert body["tool_choice"] == "auto"
        assert {t["function"]["name"] for t in body["tools"]} == {
            "list_headings", "read_table", "list_formulas", "read_reviews", "read_passages",
            "list_objects", "find_text", "read_section", "suggest_edits", "unsupported", "check_consistency"}
        if tool == "quota":
            assert result == {"error": "quota"}, result
        elif tool == "unsupported":
            assert result == {"error": "unsupported"}
        elif tool == "write_file" or args.get("level") == 7:
            assert not result
        else:
            assert result["tool"] == tool and args.items() <= result.items(), result
    server.shutdown()
print("Model-selected document tools and argument validation passed.")
