#!/usr/bin/env python3
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
"""Web pages that try to go to one of the app's own, for "gate" (gate.qml), on
127.0.0.1. `to` is the address they try.

  /page?n=<name>&to=    a page titled "Page <name>", with links and forms to it
  /meta?to=             a refresh to it
  /redirect?code=&to=   a redirect to it
  /frame?to=            a page whose frame moves the page itself to it

Prints its port on its first line, then serves until it is stopped.
"""
import html
import http.server
import urllib.parse


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def _send(self, code, body, headers=None):
        data = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        q = {k: v[0] for k, v in urllib.parse.parse_qs(url.query).items()}
        to = q.get("to", "")
        a = html.escape(to)
        if url.path == "/page":
            self._send(200, f"""<!DOCTYPE html><title>Page {html.escape(q.get("n", ""))}</title>
<a id="link" href="{a}">link</a> <a id="blank" target="_blank" href="{a}">new window</a> <a id="save" download href="{a}">download</a>
<form id="get" action="{a}"></form> <form id="post" action="{a}" method="post"><input name="a" value="b"></form>""")
        elif url.path == "/meta":
            self._send(200, f'<!DOCTYPE html><meta http-equiv="refresh" content="0;url={a}"><title>Meta</title>')
        elif url.path == "/redirect":
            self._send(int(q.get("code", "302")), "", {"Location": to})
        elif url.path == "/frame":
            self._send(200, f'<!DOCTYPE html><title>Frame</title><iframe src="/inner?to={urllib.parse.quote(to, safe="")}"></iframe>')
        elif url.path == "/inner":
            self._send(200, f'<!DOCTYPE html><a id="top" target="_top" href="{a}">x</a>'
                            '<script>setTimeout(() => document.getElementById("top").click(), 50)</script>')
        else:
            self._send(404, "<!DOCTYPE html><title>Not found</title>")


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
print(server.server_address[1], flush=True)
server.serve_forever()
