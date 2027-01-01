"""Run against an isolated or live endpoint. Fixtures are synthetic and revoked."""
import json, secrets, sys, subprocess, tempfile
cookies=tempfile.NamedTemporaryFile()
from pathlib import Path
base=sys.argv[1]
owner=(Path.home()/'Library/Application Support/MarkDocX/Share.owner').read_text().strip()
token=lambda: secrets.token_hex(32)
id,code=token(),token()
def api(op,status=200,**args):
    data=dict(op=op,id=id,**args)
    authenticated='anonymous' not in data
    data.pop('anonymous',None)
    if op in ('create','update','revoke'):data['expected']='原始管理员'
    out=subprocess.check_output(['curl',*(['-b',cookies.name,'-c',cookies.name] if authenticated else []),'-sS','--max-time','30','-w','%{http_code}',base+'/api','-H','Origin: https://share.markdocx.app','-H','Content-Type: application/json','--data-binary','@-'],input=json.dumps(data,ensure_ascii=False).encode())
    print(op,out[-3:],flush=True)
    assert int(out[-3:])==status
    return json.loads(out[:-3])
doc=dict(title='采购报告 · 流程测试',blocks=[['h1','采购报告'],['table',[['分类','金额'],['包装','1200'],['胶带','100'],['合计','1300']]]])
api('legacy',403,owner=token())
api('legacy',owner=owner)
api('create',400,doc={'title':'x','blocks':[['script','x']]},days=7,code='')
api('create',doc=doc,days=7,code=code)
revision=1
try:
    assert any(r['id']==id and r['locked'] for r in api('list')['rows'])
    api('create',409,doc=doc,days=7,code=code)
    api('read',401)
    api('read',401,code=token())
    assert api('read',code=code)['doc']==doc
    api('update',403,revision=1,anonymous=True,days=1,code='')
    api('update',revision=1,days=1,code='')
    revision=2
    api('update',409,revision=1,days=1,code='')
    assert api('read')['doc']==doc
    api('update',revision=2,days=7,code=token())
    revision=3
    api('check',401,code=code)
finally: api('revoke',revision=revision)
api('read',410)
api('check',410)
api('update',409,revision=4,days=1,code='')
api('logout')
api('list',403)
