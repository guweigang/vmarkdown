"""Check streaming before EOF, UTF-8 splits, fallback and failure isolation."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import subprocess
import sys
from threading import Event, Thread

release = Event()


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert body["stream"] and self.path == "/v1/chat/completions"
        self.send_response(200)
        plain = body["model"] == "plain"
        self.send_header("Content-Type", "application/json" if plain else "text/event-stream")
        self.end_headers()
        if plain:
            self.wfile.write(b'{"choices":[{"message":{"content":"{\\"answer\\":\\"1200\\",\\"line\\":86}"}}]}')
            return
        middle = {"cite": "第86行，金额", "invalid": "第99行，金额",
                  "bad_amount": "第86行，金额999或"}.get(body["model"], "金额")
        for i, token in enumerate(['{"answer":"纸箱', middle, '1200","line":86}']):
            event = json.dumps({"choices": [{"delta": {"content": token}}]}, ensure_ascii=False)
            data = ("data: " + event + "\r\n\r\n").encode()
            cut = data.index("纸".encode()) + 1 if i == 0 else len(data) - 10
            self.wfile.write(data[:cut])
            self.wfile.flush()
            self.wfile.write(data[cut:])
            self.wfile.flush()
            if i == 0 and body["model"] == "wait":
                assert release.wait(5), "helper buffered until EOF"
        if body["model"] != "broken":
            self.wfile.write(b"data: [DONE]\n\n")


helper = Path(sys.argv[1]) / "Contents/MacOS/markdocx-ai"
with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
    Thread(target=server.serve_forever, daemon=True).start()
    for model in ("wait", "plain", "broken", "cite", "invalid", "bad_amount"):
        payload = dict(mode=0, stream=True, tool="read_table", port=server.server_port,
                       model=model, prompt="报价", rows=[dict(line=86, text="纸箱 1200")])
        with subprocess.Popen([helper], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, text=True) as proc:
            proc.stdin.write(json.dumps(payload))
            proc.stdin.close()
            if model == "wait":
                assert json.loads(proc.stdout.readline()) == {"draft": "纸箱"}
                release.set()
            messages = [json.loads(line) for line in proc.stdout]
            proc.wait(timeout=10)
            if model == "broken":
                assert proc.returncode and not any("answer" in m for m in messages)
            elif model in ("invalid", "bad_amount"):
                assert not proc.returncode and messages[-1]["excerpt"]
            elif model == "cite":
                assert messages[-1]["answer"] == "纸箱第86行，金额1200"
            else:
                assert not proc.returncode and messages[-1]["answer"].endswith("1200")
    server.shutdown()
print("Live drafts, ordinary JSON and interrupted streams passed")

class Compare(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        requests.append(body)
        answer = "相差 300 元" if len(requests) == 1 or invalid else "预算从 1200 元调整为 1500 元"
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        content = json.dumps(dict(line=1, answer=answer))
        self.wfile.write(json.dumps(dict(choices=[dict(message=dict(content=content))])).encode())

with ThreadingHTTPServer(("127.0.0.1", 0), Compare) as server:
    Thread(target=server.serve_forever, daemon=True).start()
    for invalid in (False, True):
        requests = []
        payload = dict(mode=0, stream=False, tool="read_section", port=server.server_port,
                       model="qa", prompt="核对预算", rows=[dict(line=1, text="1200 元"), dict(line=7, text="1500 元")])
        answer = json.loads(subprocess.check_output([helper], input=json.dumps(payload), text=True, timeout=10))
        assert len(requests) == 2 and requests[0]["messages"][1] == requests[1]["messages"][1]
        assert bool(answer.get("excerpt")) == invalid
        if not invalid:
            assert "1500" in answer["answer"]
    server.shutdown()
print("Cross-section numbers, bounded rephrasing and unsupported number rejection passed.")
