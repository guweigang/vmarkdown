"""Exercise the bundled helper and run the native desktop integration case."""

import http.server
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import threading
import time
import zlib


def run_helper(helper, script, payload, mode="plugin", command="test", typescript=False):
    request = json.dumps({"script": script, "input": json.dumps(payload), "command": command, "typescript": typescript})
    run = subprocess.run(
        [helper, mode], input=request + "\n", capture_output=True, check=True, text=True, timeout=8
    )
    return json.loads(run.stdout)


def check_helper(helper):
    reply = run_helper(helper, "function run() { for (;;) {} }", {})
    assert "deadline" in reply["error"].lower(), reply
    reply = run_helper(
        helper,
        "function run() { return { globals: [typeof require, typeof fetch, typeof process, typeof os, typeof std] }; }",
        {},
    )
    assert json.loads(reply["result"])["globals"] == ["undefined"] * 5, reply
    reply = run_helper(helper, 'function run() { return import("std"); }', {})
    assert "synchronous JSON object" in reply["error"], reply

    reply = run_helper(
        helper,
        "function run(command: string) { return { globals: [typeof __vjs_host, typeof ts, typeof require, typeof fetch] }; }",
        {},
        typescript=True,
    )
    assert json.loads(reply["result"])["globals"] == ["undefined"] * 4, reply
    reply = run_helper(helper, "function run() {\n  const value: = 1;\n}", {}, typescript=True)
    assert "plugin.ts:2:" in reply["error"], reply
    print("PASS: TypeScript compiler reports source diagnostics and compiler globals stay outside the plugin session.")

    fixture = (Path(__file__).resolve().parent / "web_import.html").read_text(encoding="utf-8")
    fixture = fixture.replace("<article>", '<article id="js_content">')
    fixture = fixture.replace("</head>", '<meta property="og:title" content="WeChat Article"></head>')
    fixture = fixture.replace("Navigation", "This is unrelated page content. " * 100)
    reply = run_helper(helper, "", {"html": fixture, "url": "https://mp.weixin.qq.com/s/fixture"}, mode="web")
    article = json.loads(reply["result"])
    assert article["title"] == "WeChat Article" and "## Notes" in article["markdown"], reply
    assert "unrelated page content" not in article["markdown"], reply


def check_language_service(helper):
    # Use one process and successive snapshots, including a non-BMP character
    # before the caret to exercise the Desktop/TypeScript UTF-16 boundary.
    source = '/* 🇨🇳 */ function run(c: string, context: VMarkdown.Context): VMarkdown.Result { '
    dotted = source + 'context.sna; return {}; }'
    position = len(dotted[:dotted.index('sna;') + 3].encode('utf-16-le')) // 2
    bad = source + 'const invalid: number = context.snapshot; return {}; }'
    bracket = ('function run(c: string, context: VMarkdown.AstContext<"links" | "selected-links">) { '
               'context.ast.queries.sel; return {}; }')
    bracket_position = bracket.index("sel;") + 3
    good = source + 'const count: number = [1, 2].length; return {message: String(count)}; }'
    wire = '\n'.join(json.dumps(dict(script=text, caret=caret)) for text, caret in [
        (dotted, position), (bad, -1), (good, -1), (bracket, bracket_position),
    ])
    process = subprocess.run([helper, "language"], input=wire + "\n", check=True,
                             text=True, capture_output=True, timeout=12)
    replies = [json.loads(line) for line in process.stdout.splitlines()]
    assert len(replies) == 4 and all(not item["error"] for item in replies), replies
    first, second, third, fourth = (json.loads(item["result"]) for item in replies)
    snapshot = next(item for item in first["completions"] if item["name"] == "snapshot")
    assert (snapshot["start"], snapshot["length"], snapshot["text"]) == (position - 3, 3, "snapshot"), snapshot
    assert [item["code"] for item in second["diagnostics"]] == [2322], second
    assert not third["diagnostics"], third
    completion = next(item for item in fourth["completions"] if item["name"] == "selected-links")
    replaced = bracket[:completion["start"]] + completion["text"] + bracket[completion["start"] + completion["length"]:]
    assert 'context.ast.queries["selected-links"];' in replaced, replaced
    print("PASS: The same TypeScript service completed a host field and reported then cleared a semantic error.")


def fixture_png():
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    size = struct.pack(">IIBBBBB", 128, 64, 8, 2, 0, 0, 0)
    rows = (b"\x00" + b"\x44\x88\xcc" * 128) * 64
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", size) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


class ImportFixtureHandler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        fixtures = Path(__file__).resolve().parent
        content_type = "text/html; charset=utf-8"
        if self.path == "/photo.png":
            if (
                self.headers.get("User-Agent") != "Mozilla/5.0 (compatible; Defuddle/1.0; +https://defuddle.md)"
                or self.headers.get("Accept") != "image/*"
            ):
                self.send_error(400, "Expected the shared identity and an image Accept header")
                return
            # Release the delayed image only once the UI can render and inspect
            # the imported article while the download is still in flight.
            deadline = time.monotonic() + 5
            while not self.server.image_gate.exists():
                if time.monotonic() >= deadline:
                    self.send_error(503, "The desktop UI did not release the image")
                    return
                time.sleep(0.02)
            body = fixture_png()
            content_type = "image/png"
        elif self.path == "/verification.html":
            body = (fixtures / "web_import_verification.html").read_bytes()
        elif self.path == "/article.html":
            if (
                self.headers.get("User-Agent") != "Mozilla/5.0 (compatible; Defuddle/1.0; +https://defuddle.md)"
                or self.headers.get("Accept") != "text/html,application/xhtml+xml"
            ):
                self.send_error(400, "Expected the Defuddle CLI request headers")
                return
            # Published articles can have megabytes of additional HTML.
            body = (fixtures / "web_import.html").read_bytes() + b"<!--" + b"x" * (3 * 1024 * 1024) + b"-->"
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def main():
    binary, scratch = (Path(arg).resolve() for arg in sys.argv[1:])
    helper = binary.with_name("vmarkdown-script")
    check_helper(helper)
    check_language_service(helper)
    fixture = scratch / "Plugin Check.md"
    fixture.write_text(
        "# 中文目录\n\n## Details\n\n## Details\n\n"
        "```md\n## Not a heading\n```\n\n[中文   链接](https://example.org)\n\n保留段落。\n\n[Second   link](https://example.net)\n",
        encoding="utf-8",
    )
    second = scratch / "Second Plugin Check.md"
    second.write_text("# Second document\n\n[One   link](https://example.org)\n", encoding="utf-8")
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), ImportFixtureHandler) as server:
        server.image_gate = scratch / "allow-image"
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            subprocess.run(
                [binary, fixture],
                env={
                    **os.environ,
                    "VMD_TEST_CASE": "desktop-scripts",
                    "VMD_TEST_PLUGINS": str(scratch / "test-plugins"),
                    "VMD_TEST_PLUGIN_SECOND_FILE": str(second),
                    "VMD_TEST_IMPORT_URL": f"http://127.0.0.1:{server.server_port}/article.html",
                    "VMD_TEST_VERIFICATION_URL": f"http://127.0.0.1:{server.server_port}/verification.html",
                    "VMD_TEST_IMAGE_URL": f"http://127.0.0.1:{server.server_port}/photo.png",
                    "VMD_TEST_IMAGE_GATE": str(server.image_gate),
                    "NO_PROXY": "127.0.0.1",
                },
                timeout=60,
                check=True,
            )
        finally:
            server.shutdown()


if __name__ == "__main__":
    main()
