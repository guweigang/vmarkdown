"""Check the installed VJSX helpers with a deterministic loopback model."""
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from threading import Thread
import json
import subprocess
import sys

contents = Path(sys.argv[1]) / 'Contents'
script = (contents / 'Resources/plugins/文稿数据自动化.js').read_text()
commands = json.loads(script.splitlines()[0].split(': ', 1)[1])['commands']


def invoke(name, payload, *args):
    return json.loads(subprocess.check_output(
        [contents / 'MacOS' / name, *args], input=json.dumps(payload),
        text=True, timeout=15))


for command in commands:
    operation = command['id']
    macro = command.get('macro', False)
    request = dict(script=script, command=operation, automation=macro,
                   input=json.dumps(dict(snapshot='session', dataEnabled=macro)))
    reply = invoke('markdocx-script', request, 'plugin')
    assert not reply.get('error'), reply
    assert json.loads(reply['result']) == dict(snapshot='session', dataRequest=operation)
    if macro:
        request['input'] = '{"snapshot":"session"}'
        assert invoke('markdocx-script', request, 'plugin')['error']


class Selector(BaseHTTPRequestHandler):
    def do_POST(self):
        data = self.rfile.read(int(self.headers['Content-Length'])).decode()
        assert 'private-column' not in data
        available = [t['function'] for t in json.loads(data)['tools']]
        schema, = [t['parameters'] for t in available if t['name'] == 'document_data']
        assert list(schema['properties']) == ['operation']
        call = dict(type='function', function=dict(name='document_data',
                    arguments=json.dumps(self.server.args)))
        result = json.dumps(dict(choices=[dict(message=dict(tool_calls=[call]))])).encode()
        self.send_response(200)
        self.send_header('Content-Length', str(len(result)))
        self.send_header('Content-Type', 'application/json')
        self.end_headers()
        self.wfile.write(result)


with HTTPServer(('127.0.0.1', 0), Selector) as server:
    Thread(target=server.serve_forever, daemon=True).start()
    for args in [dict(operation=c['id']) for c in commands] + [dict(operation='apply'), dict(operation='change', path='file.csv')]:
        server.args = args
        reply = invoke('markdocx-ai', dict(mode=0, model='fixture', port=server.server_port,
                       select_tool=True, prompt='核对采购数据', rows=[dict(text='private-column')]))
        if 'path' in args or args['operation'] == 'apply':
            assert reply == dict(error='unavailable'), reply
        else:
            assert reply == dict(tool='document_data', **args), reply
    server.shutdown()
print('PASS bundled macro, plugin and Agent data request boundaries')
