"""Exercise the bundled VJSX / Pi Durable bridge with synthetic document objects."""

import json
from pathlib import Path
import subprocess
import sys

helper = Path(sys.argv[1]) / "Contents/MacOS/markdocx-ai"


def run(tool):
    payload = dict(mode=0, offline=True, tool=tool, port=8080, model="local",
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
audit = dict(mode=0, offline=True, tool="read_passages", port=8080, model="audit",
             prompt="采购核查 3/3", rows=[
                 dict(line=50, text="付款条件需确认 · 付款凭据"),
                 dict(line=98, text="合同总价1400元 · 合同与明细不一致"),
             ])
result = subprocess.check_output([helper], input=json.dumps(audit), text=True, timeout=10)
assert json.loads(result)["line"] == 98
