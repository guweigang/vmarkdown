"""Exercise the bundled VJSX / Pi Durable bridge with synthetic document objects."""

import json
from pathlib import Path
import subprocess
import sys

helper = Path(sys.argv[1]) / "Contents/MacOS/markdocx-ai"


def run(tool):
    payload = dict(mode=0, direct=True, tool=tool, port=8080, model="task",
                   prompt="核对采购报告", rows=[dict(line=86, text="纸箱 1200", score=1)])
    return subprocess.run([helper], text=True, input=json.dumps(payload),
                          capture_output=True, timeout=10)


for name in ("read_passages", "list_headings", "read_table", "list_formulas", "read_reviews"):
    result = run(name)
    result.check_returncode()
    assert json.loads(result.stdout) == dict(tool=name, line=86, answer="L86  纸箱 1200")

denied = run("write_file")
assert denied.returncode and not denied.stdout.strip()
print("Five scoped queries passed. Unregistered write tool denied.")

# The first visible source is also the target of the sidebar's location button.
audit = dict(mode=0, direct=True, tool="read_passages", port=8080, model="audit",
             prompt="采购核查 3/3", rows=[
                 dict(line=50, text="付款条件需确认 · 付款凭据"),
                 dict(line=98, text="合同总价1400元 · 合同与明细不一致"),
             ])
result = subprocess.check_output([helper], input=json.dumps(audit), text=True, timeout=10)
assert json.loads(result)["line"] == 98

# Full outlines dispatch through Pi even when no model is configured. A second
# copy of all labels would exceed the transport limit in the final case.
for count in (0, 1, 164, 2200):
    payload = dict(mode=0, direct=True, outline=True, tool="list_headings",
                   port=8080, model="outline", prompt="查看章节大纲",
                   rows=[dict(line=i + 3, text=f"## 第{i}章 采购报告与合同条款一致性核查")
                         for i in range(count)])
    result = subprocess.check_output([helper], input=json.dumps(payload), text=True, timeout=10)
    assert json.loads(result) == dict(tool="list_headings", outline_count=count,
                                     line=3 if count else 0, last_line=count + 2 if count else 0)
for override in (dict(tool="read_table"), dict(direct=False), dict(rows=[dict(line=1, text="正文")])):
    rejected = subprocess.run([helper], text=True, input=json.dumps({**payload, **override}),
                              capture_output=True, timeout=10)
    assert rejected.returncode and not rejected.stdout.strip()
print("Pi outline scope and ordered heading ranges passed.")

mixed = [dict(line=i+1, text=["# 项目", "## Harness 核查", "### 其他"][i%3]) for i in range(99)]
for level, keyword, expected in [(2, "", (33, 2, 98)), (0, "Harness", (33, 2, 98)), (6, "", (0, 0, 0))]:
    query = {**payload, "rows": mixed, "level": level, "keyword": keyword, "operation": "list"}
    reply = json.loads(subprocess.check_output([helper], input=json.dumps(query), text=True, timeout=10))
    assert (reply["outline_count"], reply["line"], reply["last_line"]) == expected, reply
print("Exact H2, keyword and empty result passed.")

for tool, kind in [("list_objects", "image"), ("find_text", ""), ("list_formulas", ""),
                   ("read_reviews", "comment"), ("check_consistency", "")]:
    rows = [dict(line=i // 2 + 1, text=f"记录 {i}") for i in range(24)]
    query = {**payload, "tool": tool, "kind": kind, "rows": rows, "operation": "list"}
    reply = json.loads(subprocess.check_output([helper], input=json.dumps(query), text=True, timeout=10))
    assert reply == dict(tool=tool, outline_count=24, line=1, last_line=12), reply
print("Exhaustive inventories, multiple objects per line and source order passed.")
