"""Opt-in RC test. Sends synthetic prompts and tool schemas through the selected local gateway."""
import argparse
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('app', type=Path)
parser.add_argument('--model', required=True)
parser.add_argument('--port', required=True, type=int)
args = parser.parse_args()
helper = args.app / 'Contents/MacOS/markdocx-ai'

cases = [
    ('检查这份采购报告连接的数据源有没有变化', 'check'),
    ('请从原来绑定的文件刷新最新采购报价', 'refresh'),
    ('更新当前已连接的 Excel 数据', 'refresh'),
    ('比较另一份 CSV 和当前采购报告之间的变化，不要修改', 'compare'),
    ('用四月的 Excel 更新这份采购报告', 'change'),
    ('拿下个月的 CSV 来替换这份报价单的数据', 'change'),
    ('换成这份 JSON 再更新一下', 'change'),
    ('用当前模板和报价单生成一份新的采购报告', 'generate'),
    ('请比较文稿表格中三月和四月的采购金额，相差多少？', 'analyze_table'),
    ('把表格 B2 改为 12', 'propose_changes'),
]
failed = 0
for question, action in cases:
    payload = dict(mode=0, model=args.model, port=args.port, select_tool=True, prompt=question)
    result = subprocess.check_output([helper], input=json.dumps(payload), text=True, timeout=90)
    call = json.loads(result)
    expected = (dict(tool=action) if action in ('analyze_table', 'propose_changes')
                else dict(tool='document_data', operation=action))
    ok = call == expected
    print('PASS' if ok else 'FAIL', question, action, call.get('tool'), call.get('operation'), call.get('error'), flush=True)
    failed += not ok
if failed:
    raise SystemExit(f'{failed}/{len(cases)} tool selections failed')
