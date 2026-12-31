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
