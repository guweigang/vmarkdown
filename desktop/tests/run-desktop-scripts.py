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


def run_helper(helper, script, payload, mode="plugin", command="test", typescript=False, automation=False, parameters=()):
    request = json.dumps({"script": script, "input": json.dumps(payload), "command": command, "typescript": typescript, "automation": automation, "parameters": parameters})
    run = subprocess.run(
        [helper, mode], input=request + "\n", capture_output=True, check=True, text=True, timeout=22 if typescript else 8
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

    reply = run_helper(helper, 'function run() { console.log("中🙂", {n:2}); console.warn("end"); throw Error("fail"); }', {})
    assert '中🙂 {"n":2}' in reply["output"] and "end" in reply["output"] and "fail" in reply["error"], reply
    reply = run_helper(helper, 'function run() { for(let i=0;i<500;i++) console.info(i); return {}; }', {})
    assert len(reply["output"].splitlines()) == 40 and json.loads(reply["result"]) == {}, reply
    print("PASS: Bounded console output stays separate from results and survives errors.")

    fixture = (Path(__file__).resolve().parent / "web_import.html").read_text(encoding="utf-8")
    fixture = fixture.replace("<article>", '<article id="js_content">')
    fixture = fixture.replace("</head>", '<meta property="og:title" content="WeChat Article"></head>')
    fixture = fixture.replace("Navigation", "This is unrelated page content. " * 100)
    reply = run_helper(helper, "", {"html": fixture, "url": "https://mp.weixin.qq.com/s/fixture"}, mode="web")
    article = json.loads(reply["result"])
    assert article["title"] == "WeChat Article" and "## Notes" in article["markdown"], reply
    assert "unrelated page content" not in article["markdown"], reply


def check_formula_helper(helper):
    def formula(code, args=(), types=(), ts=False):
        return run_helper(helper, code, args, mode="formula", typescript=ts, parameters=types)

    example = Path(__file__).resolve().parents[2] / "examples" / "plugins" / "阶梯折扣.ts"
    reply = formula(example.read_text(encoding="utf-8"), [1200], ["number"], ts=True)
    assert reply["result"] == "96", reply
    rectangle = {"rows": 2, "cols": 2, "cells": [None, 2, 3, 4]}
    reply = formula("function formula(r) { return r.rows + r.cols + r.cells[2] + Number(r.cells[0] === null); }", [rectangle], ["range"])
    assert reply["result"] == "8", reply
    for code in ("return Infinity;", "return Promise.resolve(1);", "return '42';"):
        reply = formula("function formula() {" + code + "}")
        assert "finite number" in reply["error"], reply
    reply = formula("function formula(n) { return n; }", ["3"], ["number"])
    assert "argument 1" in reply["error"], reply
    reply = formula("function formula() { for (;;) {} }")
    assert "deadline" in reply["error"].lower(), reply
    reply = formula("""
        function formula() {
            return [typeof fetch, typeof require, typeof os, typeof std, typeof process,
                    typeof Date, typeof Math.random].filter(value => value === 'undefined').length;
        }
    """)
    assert reply["result"] == "7", reply
    print("PASS: Formula helper validates numeric and rectangular inputs, finite results, timeouts and isolated globals.")


def check_automation(helper):
    def macro(body, payload):
        return run_helper(helper, "function main(ctx) {" + body + "}", payload, automation=True)

    selection = dict(snapshot="token", selection=dict(start=10, end=17, text="中🙂"))
    reply = macro('ctx.selection.text = "A"; return ctx.selection.text;', selection)
    result = json.loads(reply["result"])
    assert result["message"] == "中🙂" and result["edits"] == [dict(start=10, end=17, text="A")], reply
    assert "document.text" in macro('return ctx.document.text;', selection)["error"]
    assert "synchronously" in macro('return Promise.resolve("done");', selection)["error"]

    source = "🙂登陆 `登陆` | 名称 | ![](x)"
    raw = source.encode()
    one, cell, image = (raw.index(word.encode()) for word in ["登陆", "名称", "![]"])
    model = [dict(kind="text", start=0, end=one+6),
             dict(kind="table", rows=[[dict(start=cell, end=cell+6)]]),
             dict(kind="image", start=image, end=image+3, url="x")]
    doc = dict(snapshot="token", source=source, model=model)
    reply = macro('const d=ctx.document; d.replaceAll("登陆","登录"); d.tables[0].cell(1,1).text="标题";'
                  'd.images[0].replace("示意图");', doc)
    edits = json.loads(reply["result"])["edits"]
    for edit in reversed(edits):
        raw = raw[:edit["start"]] + edit["text"].encode() + raw[edit["end"]:]
    assert raw.decode() == "🙂登录 `登陆` | 标题 | ![示意图](x)", reply
    assert "pipe" in macro('ctx.document.tables[0].cell(1,1).text="a|b";', doc)["error"]
    assert "Separate" in macro('ctx.document.range.comment("why");ctx.document.range.delete();', doc)["error"]
    failed = macro('ctx.document.range.delete();throw Error("stop");', doc)
    assert "stop" in failed["error"] and not failed["result"]
    reviews = json.loads(macro('ctx.document.images[0].comment("alt");ctx.document.find("登陆")[0].suggest("登录");', doc)["result"])["reviews"]
    assert [r["kind"] for r in reviews] == ["comment", "replacement"]
    print("PASS: Macro selection isolation, UTF-8 edits, tables, image alt, review and failure rollback.")


def check_language_service(helper):
    # Use one process and successive snapshots, including a non-BMP character
    # before the caret to exercise the Desktop/TypeScript UTF-16 boundary.
    source = '/* 🇨🇳 */ function run(c: string, context: MarkDocX.Context): MarkDocX.Result { '
    dotted = source + 'context.sna; return {}; }'
    position = len(dotted[:dotted.index('sna;') + 3].encode('utf-16-le')) // 2
    bad = source + 'const invalid: number = context.snapshot; return {}; }'
    bracket = ('function run(c: string, context: MarkDocX.AstContext<"links" | "selected-links">) { '
               'context.ast.queries.sel; return {}; }')
    bracket_position = bracket.index("sel;") + 3
    good = source + 'const count: number = [1, 2].length; return {message: String(count)}; }'
    wire = '\n'.join(json.dumps(dict(script=text, caret=caret)) for text, caret in [
        (dotted, position), (bad, -1), (good, -1), (bracket, bracket_position),
    ])
    raw = '// 中文🙂\nfunction run(){const count=1;return count;}'
    caret = len(raw[:raw.index('count')].encode("utf-16-le")) // 2
    for js in [False, True]:
        wire += "\n" + json.dumps(dict(script=raw, format=True, caret=caret, length=5, javascript=js))
    offset = len(good[:good.index("count") + 1].encode("utf-16-le")) // 2
    wire += "\n" + json.dumps(dict(script=good, inspect=True, caret=offset))
    example = (Path(__file__).resolve().parents[2] / "examples/plugins/文档宏.ts").read_text()
    wire += "\n" + json.dumps(dict(script=example, caret=-1))
    # Signature spans and definition offsets are UTF-16, even across emoji.
    calc = '// 采购🙂\nfunction calc(label: string, rate: number) {}\ncalc("a,b", Math.round(2))'
    def offset16(text, term):
        return len(text[:text.rindex(term) + len(term)].encode("utf-16-le")) // 2
    for text, term, kind in [
        (example, 'doc.find(', 'signature'), (example, 'doc.fi', 'definition'),
        (calc, '"a,b", ', 'signature'), (calc, 'Math.round(', 'signature'),
        (calc, 'cal', 'definition'), (calc, 'Math.rou', 'definition'),
        (calc, '))', 'signature'), (calc, '采购', 'definition'),
    ]:
        wire += "\n" + json.dumps(dict(script=text, caret=offset16(text, term), **{kind: True}))
    process = subprocess.run([helper, "language"], input=wire + "\n", check=True,
                             text=True, capture_output=True, timeout=40)
    replies = [json.loads(line) for line in process.stdout.splitlines()]
    assert len(replies) == 16 and all(not item["error"] for item in replies), replies
    macro, sdk, outer, nested, local, library, outside, comment = [
        json.loads(item["result"]) for item in replies[8:]]
    for result, active in [(macro, "needle: string"), (outer, "rate: number"), (nested, "x: number")]:
        start = result["position"] * 2
        assert result["info"].encode("utf-16-le")[start:start+2*result["length"]].decode("utf-16-le") == active, result
    assert sdk["info"].startswith("markdocx.d.ts:") and "find(" in sdk["info"], sdk
    assert library["info"].startswith("lib.es5.d.ts:"), library
    assert local == {"position": offset16(calc, "function "), "length": 4}, local
    assert not outside and not comment, (outside, comment)
    print("PASS: Nested signature parameters, UTF-16 definition offsets, SDK and standard library declarations.")
    first, second, third, fourth = (json.loads(item["result"]) for item in replies[:4])
    assert "count: number" in json.loads(replies[6]["result"])["info"], replies[6]
    assert not json.loads(replies[7]["result"])["diagnostics"], replies[7]
    for reply in replies[4:6]:
        result = json.loads(reply["result"])
        assert "count = 1" in result["formatted"], result
        start = result["position"] * 2
        assert result["formatted"].encode('utf-16-le')[start:start + result["length"] * 2].decode('utf-16-le') == 'count', result
    print("PASS: TypeScript and JavaScript formatting preserve UTF-16 selections.")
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
    helper = binary.with_name("markdocx-script")
    check_helper(helper)
    check_formula_helper(helper)
    check_automation(helper)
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
                timeout=300,
                check=True,
            )
        finally:
            server.shutdown()


if __name__ == "__main__":
    main()
