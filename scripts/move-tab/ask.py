#!/usr/bin/env python3
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Asks one tool of the crtplus helper, as an AI tool does:
#   ask.py <helper> <socket folder> <answer file> <tool> <json arguments>
import json, os, subprocess, sys
helper, folder, out, tool, arguments = sys.argv[1:]
env = {k: v for k, v in os.environ.items() if not k.startswith('CRT_')}
env['CRT_SESSIOND_SOCKET_DIR'] = folder
p = subprocess.Popen([helper, 'mcp'], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env, text=True)
def ask(n, method, params):
    p.stdin.write(json.dumps({'jsonrpc': '2.0', 'id': n, 'method': method, 'params': params}) + '\n'); p.stdin.flush()
    return json.loads(p.stdout.readline())
ask(1, 'initialize', {'protocolVersion': '2025-06-18', 'capabilities': {}, 'clientInfo': {'name': 'x', 'version': '1'}})
r = ask(2, 'tools/call', {'name': tool, 'arguments': json.loads(arguments)})
r = r.get('result') or {'isError': True, 'content': [{'text': json.dumps(r)}]}
with open(out + '.part', 'w') as f: f.write(('REFUSED ' if r.get('isError') else 'OK ') + r['content'][0]['text'])
os.rename(out + '.part', out)
p.stdin.close(); p.wait(5)
