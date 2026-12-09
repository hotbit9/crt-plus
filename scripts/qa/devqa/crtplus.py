# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com
# https://github.com/hotbit9
"""CRT Plus's tools, through its helper's MCP server (`crtplus mcp`, JSON-RPC
over standard input and output, a message a line).

The helper runs in the CRT Plus tab devqa runs in, and CRT Plus knows the tab
from the process tree: a simulator pane the AI in that tab opened is "yours"
to devqa too, and the simulator tools act there alone. One helper process a
run, its calls one at a time."""

import json
import os
import subprocess
import threading

from .util import Fail

DEFAULT_HELPERS = (
    "/Applications/CRT Plus.app/Contents/Helpers/crtplus",
    os.path.expanduser("~/Applications/CRT Plus.app/Contents/Helpers/crtplus"),
)


def find_helper(path=None):
    for candidate in ([path] if path else []) + [os.environ.get("CRTPLUS_HELPER", "")] + list(DEFAULT_HELPERS):
        if candidate and os.access(candidate, os.X_OK):
            return candidate
    raise Fail("CRT Plus's crtplus helper was not found: install CRT Plus, or give its path with --crtplus")


class ToolError(Fail):
    """A tool answered with an error: its words are the message."""


class CrtPlus:
    def __init__(self, path=None, log=None):
        self.path = find_helper(path)
        self._log = log or (lambda who, message: None)
        self._lock = threading.Lock()
        self._next = 0
        self._process = None

    def _start(self):
        self._process = subprocess.Popen([self.path, "mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                         stderr=subprocess.DEVNULL, bufsize=0)
        self._request("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                     "clientInfo": {"name": "devqa", "version": "1.0"}})
        self._send({"jsonrpc": "2.0", "method": "notifications/initialized"})

    def _send(self, message):
        try:
            self._process.stdin.write((json.dumps(message) + "\n").encode("utf-8"))
            self._process.stdin.flush()
        except (BrokenPipeError, OSError):
            raise Fail("CRT Plus's helper stopped")

    def _request(self, method, params):
        self._next += 1
        ident = self._next
        self._send({"jsonrpc": "2.0", "id": ident, "method": method, "params": params})
        while True:
            line = self._process.stdout.readline()
            if not line:
                raise Fail("CRT Plus's helper stopped answering")
            try:
                message = json.loads(line)
            except ValueError:
                continue
            if message.get("id") != ident:
                continue
            if "error" in message:
                raise Fail("CRT Plus's helper: %s" % message["error"].get("message", message["error"]))
            return message.get("result", {})

    def call(self, tool, **arguments):
        """Call `tool`; its JSON answer as a dict (or its text when it is not
        JSON). An error answer is a ToolError with its words."""
        arguments = {key: value for key, value in arguments.items() if value is not None}
        with self._lock:
            if self._process is None or self._process.poll() is not None:
                self._start()
            result = self._request("tools/call", {"name": tool, "arguments": arguments})
        text = "".join(part.get("text", "") for part in result.get("content", []) if part.get("type") == "text")
        if result.get("isError"):
            raise ToolError("%s: %s" % (tool, text))
        try:
            return json.loads(text)
        except ValueError:
            return text

    def close(self):
        with self._lock:
            if self._process and self._process.poll() is None:
                try:
                    self._process.stdin.close()
                    self._process.wait(timeout=5)
                except (OSError, subprocess.TimeoutExpired):
                    self._process.kill()
            self._process = None
