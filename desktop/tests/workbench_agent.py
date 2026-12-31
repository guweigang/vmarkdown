"""Optional live smoke test with an already running local chat model."""
import argparse
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("app", type=Path)
parser.add_argument("--port", type=int, default=8080)
parser.add_argument("--model", default="local")
args = parser.parse_args()
helper = args.app / "Contents" / "MacOS" / "markdocx-ai"
report = (Path(__file__).parent / "purchase-report-office.md").read_text().splitlines()
table = next(s for s in report if "纸箱" in s and "1200" in s)
header = next(s for s in report if "| 分类 |" in s)


def request(mode, prompt, rows):
    payload = dict(mode=mode, prompt=prompt, rows=rows, port=args.port, model=args.model)
    process = subprocess.run([helper], input=json.dumps(payload, ensure_ascii=False),
                             text=True, capture_output=True, timeout=65, check=True)
    return json.loads(process.stdout)


line = report.index(table) + 1
answer = request(0, "纸箱的采购金额是多少？", [dict(line=line, text=header + "  " + table)])
assert answer["line"] == line and "1200" in answer["answer"], answer
print("Quoted amount and citation OK")
for mode, prompt, evidence in [
    (1, "精简第96行的表达", [dict(line=96, text="请务必对供应商的交付计划进行确认。")]),
    (2, "", [dict(line=92, text="请请核对采购购金额。"), dict(line=94, text="仓库的的收货登记已完成。")]),
]:
    response = request(mode, prompt, evidence)
    assert any(edit["before"] and edit["after"] and edit["before"] != edit["after"]
               and any(row["line"] == edit["line"] and edit["before"] in row["text"]
                       for row in evidence) for edit in response["edits"]), response
    print("Rewrite" if mode == 1 else "Proofread", "returned a grounded edit")
