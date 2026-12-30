#!/usr/bin/env python3
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# A stand-in for the daemon, for the tests of harness.sh alone: the app's own
# would be the one that runs the sessions of whoever runs the test.
#   standin.py <folder>
#
# Serves the app on <folder>/sessiond.sock and the crtplus helper on
# <folder>/utility.sock: sessions with a shell in a pty of their own, the tab
# list made of what the app said of them, notes, and the requests of AI tools
# passed on to the app. Who asks, and what is theirs, comes from
# <folder>/who.json ({"from": session, "owned": [sessions]}); the sessions a
# remote client has control of, from <folder>/remote.json ({session: its name});
# those handed over to an AI tool, from <folder>/handovers.json ({session: its
# owner's}), told the app as it connects too, as the daemon does; the turns an
# AI tool's hooks report, from <folder>/turns.json ({session: whether one is
# under way}); a tab's owner reading it, clearing its badge, from
# <folder>/reads.json ({session: a count, each new one a read}); and an AI tool
# naming a pane, from <folder>/names.json ({session: [the tool's session, the
# name]}); one tab acting on or writing to another, from
# <folder>/links.json ({a count: [from, to, kind]}, each new one told once); an
# AI tool's request in a browser, simulator or file pane, from
# <folder>/tools.json ({a count: [the tool's session, the pane, the action, its
# arguments, the ms it may take]}); and the person's answer on a remote client
# to an ask of the app's own, from <folder>/answers.json ({a count: [the app's
# number for it, 1 or 0]}).
# It grants the app every capability, or those of STANDIN_CAPS2, a number, as
# a daemon from before one of them would. <folder>/drops.json ({a count: what
# is granted in TLV_CAPS3 from then on, 0 for a daemon from before that}) ends
# the app's connection, which the app makes again.
# What the app says goes into <folder>/log, a line a message.
# Ends when the app goes, or with STANDIN_STAY set, as the daemon keeps its
# sessions for the next launch, when <folder>/stop is there. The app going with
# <folder>/restart there ends every session and forgets it, as a daemon started
# again between two launches does; the file is taken away.
# With <folder>/lateend there, a replay's end comes 0.4 s after its rows.
import errno, fcntl, json, os, pty, selectors, signal, socket, struct, sys, termios, time, uuid

CREATE, CREATE_OK, ATTACH, ATTACH_OK, REPLAY_DATA, REPLAY_END = 0x01, 0x02, 0x03, 0x04, 0x05, 0x06
DETACH, DETACH_OK, DESTROY, DESTROY_OK, RESIZE, INPUT, OUTPUT = 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D
LIST, LIST_OK, ERROR, EXITED, HELLO, HELLO_OK = 0x0E, 0x0F, 0x10, 0x11, 0x12, 0x13
FG_QUERY, FG_INFO, FG_UPDATE, PING, PONG = 0x14, 0x15, 0x19, 0x1A, 0x1B
META, CREATE_SCROLLBACK, NOTE, NOTE_STATE = 0x27, 0x41, 0x55, 0x56
TAB_LIST_REQ, TAB_LIST_RESP = 0x69, 0x6A
BROWSER_REQ, BROWSER_RESP, TAB_ACTION_REQ, TAB_ACTION_RESP = 0x9E, 0x9F, 0xA0, 0xA1
CONTROL_STATUS, RESTORE_CONTROL = 0x3C, 0x3D
HANDOVER_STATE, HANDOVER_REVOKE, TURN = 0x7A, 0x7B, 0xA8
TAB_READ_RESP, TAB_READ_ACK_REQ = 0x5C, 0x83
TAB_ACTION_RENAME_PANE = 0x02
TAB_LINK = 0xB0
TAB_NOTICE = 0xA7
PANE_ASK, PANE_ANSWER, PANE_ASK_DONE = 0x77, 0x78, 0x79   # MSG_TAB_HANDOVER_*, of the app's own asks
NAMES = {v: k for k, v in list(globals().items()) if k.isupper() and isinstance(v, int)}
TLV_CAPS2, TLV_CAPS3 = 0x02, 0x03
CAPS2 = int(os.environ.get('STANDIN_CAPS2', 0xFFFFFFFF))
CAPS3 = 0xFFFFFFFF
CAP2_ORCHESTRATOR = 1 << 31
NOTE_SET, NOTE_APPEND, NOTE_GET, NOTE_MIGRATE, NOTE_DELETE, NOTE_GC, NOTE_ADOPT = range(1, 8)
SESSION, WINDOW, TAB = 1, 2, 3
NONE = b'\0' * 36

folder = sys.argv[1]
sel = selectors.DefaultSelector()
log_file = open(os.path.join(folder, 'log'), 'w', buffering=1)
sessions, by_fd, notes, waiting = {}, {}, {}, {}
app = None
next_id = 1
said = {}
dropped = False


def log(*parts): log_file.write(' '.join(str(p) for p in parts) + '\n')
def s16(b): b = b if isinstance(b, bytes) else b.encode(); return struct.pack('<H', len(b)) + b


class Peer:
    def __init__(self, sock, kind):
        self.sock, self.kind, self.got, self.out = sock, kind, b'', b''

    def send(self, kind, payload=b''):
        self.out += struct.pack('<BI', kind, len(payload)) + payload
        self.flush()

    def flush(self):
        try:
            while self.out:
                n = self.sock.send(self.out[:65536])
                self.out = self.out[n:]
        except BlockingIOError:
            pass
        except OSError:
            self.out = b''
        sel.modify(self.sock, selectors.EVENT_READ | (selectors.EVENT_WRITE if self.out else 0), self)


class Reader:
    def __init__(self, b): self.b, self.at = b, 0
    def take(self, n): v = self.b[self.at:self.at + n]; assert len(v) == n; self.at += n; return v
    def u8(self): return self.take(1)[0]
    def u16(self): return struct.unpack('<H', self.take(2))[0]
    def u32(self): return struct.unpack('<I', self.take(4))[0]
    def str(self): return self.take(self.u16())
    def left(self): return len(self.b) - self.at


def who():
    try:
        with open(os.path.join(folder, 'who.json')) as f: return json.load(f)
    except (OSError, ValueError): return {'from': '', 'owned': []}


def control(sid, name):
    app.send(CONTROL_STATUS, sid.encode() + struct.pack('<B', name is not None) + s16(name or '') + bytes([name is not None]))


def load(name):
    """What <folder>/<name>.json holds; None when it is not there."""
    try:
        with open(os.path.join(folder, name + '.json')) as f: return json.load(f)
    except (OSError, ValueError): return None


def changed(name):
    """What <folder>/<name>.json holds now and held before; None when it is no other."""
    now = load(name)
    if now is None: return None
    before, said[name] = said.get(name, {}), now
    return (now, before) if now != before else None


def tell_handovers(handovers):
    # No flag: each was handed over to its owner, not opened by it.
    flags = b'\0' if CAPS2 & CAP2_ORCHESTRATOR else b''
    app.send(HANDOVER_STATE, struct.pack('<H', len(handovers)) + b''.join(
        target.encode() + owner.encode() + s16('its owner') + flags for target, owner in handovers.items()))


def tell_changes():
    global next_id, CAPS3, dropped
    if change := changed('remote'):
        now, before = change
        for sid in set(before) | set(now):
            if before.get(sid) != now.get(sid): control(sid, now.get(sid))
    if change := changed('handovers'): tell_handovers(change[0])
    if change := changed('turns'):
        now, before = change
        for sid in now:
            if before.get(sid) != now[sid]: app.send(TURN, sid.encode() + bytes([now[sid]]))
    if change := changed('reads'):
        now, before = change
        for sid in now:
            if before.get(sid) != now[sid]:
                app.send(TAB_READ_ACK_REQ, struct.pack('<I', next_id) + sid.encode() + struct.pack('<H', 0))
                next_id += 1
    if change := changed('links'):
        now, before = change
        for n in now:
            if n in before: continue
            sender, to, kind = now[n]
            app.send(TAB_LINK, sender.encode() + to.encode() + bytes([kind]) + struct.pack('<Q', int(time.time() * 1000)))
    if change := changed('tools'):
        now, before = change
        for n in now:
            if n in before: continue
            requester, pane, action, args, ms = now[n]
            args = json.dumps(args).encode()
            app.send(BROWSER_REQ, struct.pack('<I', next_id) + requester.encode() + pane.encode()
                     + struct.pack('<BII', action, ms, len(args)) + args)
            next_id += 1
    if change := changed('answers'):
        now, before = change
        for n in now:
            if n not in before: app.send(PANE_ANSWER, struct.pack('<IB', *now[n]))
    if change := changed('drops'):
        CAPS3, dropped = list(change[0].values())[-1], True
        app.sock.shutdown(socket.SHUT_RDWR)
    if change := changed('names'):
        now, before = change
        for sid in now:
            if before.get(sid) == now[sid] or not sessions.get(sid, {}).get('tab'): continue
            requester, name = now[sid]
            tab = sessions[sid]['tab']
            panes = [x['id'] for x in sessions.values() if x['tab'] == tab]
            owned = {t for t, o in said.get('handovers', {}).items() if o == requester}
            facts = (1 if sid in owned else 0) | (2 if all(p in owned for p in panes) else 0) \
                | (4 if sid == requester else 0) | (8 if requester in panes else 0)
            args = json.dumps({'name': name}).encode()
            app.send(TAB_ACTION_REQ, struct.pack('<I', next_id) + requester.encode() + sid.encode() + tab.encode()
                     + bytes([facts, TAB_ACTION_RENAME_PANE]) + struct.pack('<IH', 5000, len(panes))
                     + ''.join(panes).encode() + struct.pack('<I', len(args)) + args)
            next_id += 1


def set_size(fd, rows, cols): fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack('HHHH', rows, cols, 0, 0))


def create(r, scrollback):
    shell = r.str()
    args = [r.str() for _ in range(r.u16())]
    env = dict(e.split(b'=', 1) for e in (r.str() for _ in range(r.u16())) if b'=' in e)
    cwd, rows, cols = r.str(), r.u16(), r.u16()
    if scrollback: r.take(r.u32())
    sid = str(uuid.uuid4())
    env[b'CRT_SESSION_ID'] = sid.encode()
    pid, fd = pty.fork()
    if pid == 0:
        try: os.chdir(cwd or b'/')
        except OSError: pass
        full = dict(os.environb); full.update(env)
        os.execve(shell, [args[0] if args else shell] + args[1:], full)
    set_size(fd, rows, cols)
    os.set_blocking(fd, False)
    s = sessions[sid] = dict(id=sid, pid=pid, fd=fd, pending=b'', rows=rows, cols=cols, window='', tab='', index=0,
                             count=1, ring=b'', attached=True, tab_index=0, title='', window_title='', auto='', name='', place='', main=0, alive=True)
    by_fd[fd] = s
    sel.register(fd, selectors.EVENT_READ, s)
    log('CREATE', sid, rows, cols)
    app.send(CREATE_OK, sid.encode() + struct.pack('<Q', int(time.time())))
    tell_program(s)


def program(s):
    """The process group in the foreground of the session's terminal."""
    try: return os.tcgetpgrp(s['fd'])
    except OSError: return s['pid']


def tell_program(s):
    if s['alive'] and s.get('program') != program(s):
        s['program'] = program(s)
        app.send(FG_UPDATE, s['id'].encode() + struct.pack('<I', s['program']))


def note_key(sid, scope):
    s = sessions.get(sid)
    if scope == TAB: return (TAB, sid)
    if scope == WINDOW: return (WINDOW, s['window'] if s else '')
    return (SESSION, sid)


def note_state(sid, scope, req=0, status=0):
    text, rev = notes.get(note_key(sid, scope), (b'', 0))
    app.send(NOTE_STATE, sid.encode() + struct.pack('<BBIIH', scope, status, rev, req, len(text)) + text)


def note(r):
    sid, op, scope, rev, req = r.take(36).decode(), r.u8(), r.u8(), r.u32(), r.u32()
    text = r.str()
    key = note_key(sid, scope)
    log('NOTE', sid, op, scope, rev, req, text.decode())
    changed = op in (NOTE_SET, NOTE_DELETE)
    if changed: notes[key] = (text if op == NOTE_SET else b'', notes.get(key, (b'', 0))[1] + 1)
    note_state(sid, scope, req)
    if changed and scope == WINDOW:
        for other in sessions.values():
            if other['window'] == key[1] and other['id'] != sid: note_state(other['id'], WINDOW)


def meta(r):
    sid = r.take(36).decode()
    s = sessions.get(sid)
    r.u32(); tab_index = r.u16()
    title, window_title, shown = r.str(), r.str(), r.str()
    r.take(6)
    if not s: log('META', sid, 'UNKNOWN'); return
    before = s['window']
    s.update(tab_index=tab_index, custom=title.decode(), window_title=window_title.decode(), title=shown.decode())
    founder = ''
    if r.left() >= 2:
        s['window'] = r.str().decode()
        founder = r.str().decode()
    if r.left() >= 2:
        b = Reader(r.str())
        if b.left():
            s['tab'] = b.take(36).decode()
            s['index'], s['count'] = b.u16(), b.u16()
            s['place'], s['name'], s['auto'] = b.str().decode(), b.str().decode(), b.str().decode()
            s['main'] = b.u8()
    log('META', sid, s['window'], 'row', tab_index, 'tab', s['tab'], '%d/%d' % (s['index'], s['count']),
        'founder', founder or '-', 'window-title', json.dumps(s['window_title']),
        'title', json.dumps(s['title']))
    if before != s['window']: note_state(sid, WINDOW)


def from_app(kind, payload):
    r = Reader(payload)
    if kind == HELLO:
        app.send(HELLO_OK, struct.pack('<BII', 3, 0xFFFFFFFF, os.getpid()) + s16(b'') + struct.pack('<HH', 2, 2)
                 + struct.pack('<BBI', TLV_CAPS2, 4, CAPS2) + (struct.pack('<BBI', TLV_CAPS3, 4, CAPS3) if CAPS3 else b''))
        log('HELLO')
        said['handovers'] = load('handovers') or {}
        tell_handovers(said['handovers'])
    elif kind in (CREATE, CREATE_SCROLLBACK): create(r, kind == CREATE_SCROLLBACK)
    elif kind == PING: app.send(PONG, payload)
    elif kind == META: meta(r)
    elif kind == NOTE: note(r)
    elif kind == INPUT:
        s = sessions.get(r.take(36).decode())
        if s and s['alive']: s['pending'] += r.take(r.left()); feed(s)
    elif kind == RESIZE:
        sid = r.take(36).decode(); s = sessions.get(sid); rows, cols = r.u16(), r.u16()
        log('RESIZE', sid, rows, cols)
        if s and s['alive']: set_size(s['fd'], rows, cols); s.update(rows=rows, cols=cols)
    elif kind in (ATTACH, DETACH, DESTROY):
        sid = r.take(36).decode(); s = sessions.get(sid)
        log(NAMES[kind], sid)
        if kind == ATTACH:
            if not s: app.send(ERROR, b'\x01' + s16('no such session')); return
            s['attached'] = True
            app.send(ATTACH_OK, sid.encode() + struct.pack('<HHIQ', s['rows'], s['cols'], len(s['ring']), 1))
            if s['ring']: app.send(REPLAY_DATA, sid.encode() + s['ring'])
            if os.path.exists(os.path.join(folder, 'lateend')): time.sleep(0.4)
            app.send(REPLAY_END, sid.encode())
        elif kind == DETACH:
            if s: s['attached'] = False
            app.send(DETACH_OK, sid.encode())
        else:
            if s: end(s); sessions.pop(sid, None)
            app.send(DESTROY_OK, sid.encode())
    elif kind == LIST:
        app.send(LIST_OK, struct.pack('<H', len(sessions)) + b''.join(
            x['id'].encode() + struct.pack('<BHH', x['alive'], x['rows'], x['cols']) + s16('/bin/zsh') + s16('')
            + struct.pack('<QQB', 1, 0, x['attached']) for x in sessions.values()))
    elif kind == RESTORE_CONTROL:
        sid = r.take(36).decode()
        log('RESTORE_CONTROL', sid)
        control(sid, None)
    elif kind == FG_QUERY:
        sid = r.take(36).decode(); s = sessions.get(sid)
        if s and s['alive']:
            app.send(FG_INFO, sid.encode() + struct.pack('<I', program(s)) + s16('zsh') + s16(os.path.expanduser('~')))
    elif kind == HANDOVER_REVOKE:
        sid = r.take(36).decode()
        log('HANDOVER_REVOKE', sid)
        left = {t: o for t, o in said.get('handovers', {}).items() if t != sid}
        with open(os.path.join(folder, 'handovers.json.part'), 'w') as f: json.dump(left, f)
        os.replace(f.name, os.path.join(folder, 'handovers.json'))
    elif kind == TAB_READ_RESP: log('TAB_READ_RESP', r.u32(), r.u8())
    elif kind == TAB_NOTICE: log('TAB_NOTICE', r.take(36).decode(), json.dumps(r.str().decode()))
    elif kind == PANE_ASK:
        ask = dict(id=r.u32(), seconds=r.u32(), asker=r.take(36).decode(), noTab=r.take(36) == NONE)
        for text in ('askerTitle', 'askerAi', 'targetTitle', 'command', 'cwd', 'reason'): ask[text] = r.str().decode()
        ask.update(kind=r.u8(), flags=r.u8())
        for text in ('showing', 'holderAi', 'holderTitle'): ask[text] = r.str().decode()
        log('PANE_ASK', json.dumps(dict(ask, left=r.left())))
    elif kind == PANE_ASK_DONE: log('PANE_ASK_DONE', r.u32(), r.u8(), r.left())
    elif kind in (TAB_ACTION_RESP, BROWSER_RESP):
        request = r.u32()
        asked = waiting.pop(request, None)
        log(NAMES[kind], request, payload[4], payload[9:].decode())
        if asked: asked[0].send(kind, struct.pack('<I', asked[1]) + payload[4:])
    else: log('other', hex(kind), len(payload))


def feed(s):
    try:
        while s['pending']:
            n = os.write(s['fd'], s['pending'][:4096]); s['pending'] = s['pending'][n:]
    except OSError as e:
        if e.errno not in (errno.EAGAIN, errno.EIO): raise


def tab_list(peer, request):
    me = who()['from']
    rows = b''
    for s in sessions.values():
        flags = (1 if s['id'] == me else 0) | (2 if s['alive'] else 0) | 0x20
        owner = me.encode() if s['id'] in who()['owned'] and me else NONE
        block = (s['tab'].encode() + struct.pack('<HH', s['index'], s['count']) + s16(s['place']) + s16(s['name'])
                 + s16(s['auto'])) if s['tab'] else b''
        rows += (s['id'].encode() + (s['window'].encode() or NONE) + struct.pack('<HB', s['tab_index'], flags) + owner
                 + struct.pack('<H', 0) + s16(s['title']) + s16('') + s16('zsh') + s16(s['window_title'])
                 + struct.pack('<B', s['main']) + s16(block))
    peer.send(TAB_LIST_RESP, struct.pack('<IBH', request, 0, len(sessions)) + rows)


def from_helper(peer, kind, payload):
    global next_id
    r = Reader(payload)
    if kind == HELLO:
        peer.send(HELLO_OK, struct.pack('<BII', 3, 0xFFFFFFFF, os.getpid()) + s16(b'') + s16(b'')
                  + struct.pack('<BBI', TLV_CAPS2, 4, 0xFFFFFFFF))
    elif kind == TAB_LIST_REQ: tab_list(peer, r.u32())
    elif kind == TAB_ACTION_REQ:
        request = r.u32(); assert r.take(36) == NONE
        target, tab = r.take(36).decode(), r.take(36).decode()
        rest = r.take(r.left())
        me, owned = who()['from'], who()['owned']
        panes = [s['id'] for s in sessions.values() if s['tab'] == tab]
        facts = (1 if target in owned else 0) | (2 if panes and all(p in owned for p in panes) else 0) \
            | (4 if target == me else 0) | (8 if me in panes else 0)
        waiting[next_id] = (peer, request)
        app.send(TAB_ACTION_REQ, struct.pack('<I', next_id) + (me.encode() or NONE) + target.encode() + tab.encode()
                 + bytes([facts]) + rest[:5] + struct.pack('<H', len(panes)) + ''.join(panes).encode() + rest[5:])
        next_id += 1
    elif kind == BROWSER_REQ:
        request = r.u32(); assert r.take(36) == NONE
        waiting[next_id] = (peer, request)
        app.send(BROWSER_REQ, struct.pack('<I', next_id) + (who()['from'].encode() or NONE) + r.take(r.left()))
        next_id += 1
    else: peer.send(ERROR, b'\x05' + s16('the stand-in does not know 0x%02x' % kind))


def end(s):
    if not s['alive']: return
    s['alive'] = False
    sel.unregister(s['fd']); os.close(s['fd'])
    for sig in (signal.SIGHUP, signal.SIGKILL):
        try: os.kill(s['pid'], sig)
        except ProcessLookupError: break
        for _ in range(20):
            if os.waitpid(s['pid'], os.WNOHANG)[0]: return
            time.sleep(0.01)


def listen(name):
    path = os.path.join(folder, name)
    sock = socket.socket(socket.AF_UNIX)
    sock.bind(path); sock.listen(8); sock.setblocking(False)
    sel.register(sock, selectors.EVENT_READ, name)


for name in ('sessiond.sock', 'utility.sock'): listen(name)
log('ready')
deadline = time.time() + float(os.environ.get('STANDIN_LIMIT', '180'))
try:
    running = True
    while running and time.time() < deadline and not os.path.exists(os.path.join(folder, 'stop')):
        if app:
            tell_changes()
            for s in sessions.values(): tell_program(s)
        for key, events in sel.select(0.1):
            what = key.data
            if isinstance(what, str):
                conn, _ = key.fileobj.accept(); conn.setblocking(False)
                peer = Peer(conn, 'app' if what == 'sessiond.sock' else 'helper')
                sel.register(conn, selectors.EVENT_READ, peer)
                if peer.kind == 'app': app = peer
            elif isinstance(what, dict):
                if not what['alive']: continue
                try: data = os.read(what['fd'], 65536)
                except BlockingIOError: continue
                except OSError: data = b''
                if data:
                    what['ring'] += data
                    if app and what['attached']: app.send(OUTPUT, what['id'].encode() + data)
                else:
                    log('EXITED', what['id'])
                    end(what)
                    if app: app.send(EXITED, what['id'].encode() + struct.pack('<I', 0))
            else:
                if events & selectors.EVENT_WRITE: what.flush()
                if not events & selectors.EVENT_READ: continue
                try: data = what.sock.recv(1 << 20)
                except BlockingIOError: continue
                except OSError: data = b''
                if not data:
                    sel.unregister(what.sock); what.sock.close()
                    waiting = {k: v for k, v in waiting.items() if v[0] is not what}
                    if what is app:
                        log('app gone'); app = None
                        for s in sessions.values(): s['attached'] = False
                        if os.path.exists(os.path.join(folder, 'restart')):
                            os.unlink(os.path.join(folder, 'restart'))
                            for s in sessions.values(): end(s)
                            sessions.clear()
                            log('restarted')
                        running = 'STANDIN_STAY' in os.environ or dropped
                        dropped = False
                    continue
                what.got += data
                while len(what.got) >= 5:
                    kind, n = struct.unpack('<BI', what.got[:5])
                    if len(what.got) < 5 + n: break
                    payload, what.got = what.got[5:5 + n], what.got[5 + n:]
                    if what.kind == 'app': from_app(kind, payload)
                    else: from_helper(what, kind, payload)
finally:
    for s in list(sessions.values()): end(s)
    for name in ('sessiond.sock', 'utility.sock'):
        try: os.unlink(os.path.join(folder, name))
        except OSError: pass
