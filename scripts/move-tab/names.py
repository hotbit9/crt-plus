#!/usr/bin/env python3
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Checks the sources for what would tie a tab's panes to the window they were
# made in: a tab is moved to another with its panes as they are (TabPane.qml).
#   names.py <repository>
#
# A name a pane's file does not declare itself is looked up in the files it is
# made in, up to TabPane.qml and main.qml, and no longer in TerminalWindow.qml
# or TerminalTabs.qml: one taken from there is found nowhere, which nothing
# says before that line runs.
import json, os, re, subprocess, sys

repo = sys.argv[1]
qml = os.path.join(repo, "app/qml")
files = {f[:-4]: os.path.join(d, f) for d, _, fs in os.walk(qml) for f in fs if f.endswith(".qml")}
text = {name: open(path, encoding="utf-8").read() for name, path in files.items()}
failures = 0


def check(ok, what, found=()):
    global failures
    failures += not ok
    print(("[PASS] " if ok else "[FAIL] ") + what + "".join("\n         " + str(f) for f in ([] if ok else found)))


def without_comments(s):
    return re.sub(r"//[^\n]*|/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group()), s, flags=re.S)


code = {name: without_comments(t) for name, t in text.items()}


def declared(name):
    """Every id of the file, and the properties, functions and signals of its objects."""
    t = code[name]
    names = set(re.findall(r"\bid:\s*(\w+)", t))
    names |= set(re.findall(r"^\s*(?:(?:readonly|default|required)\s+)*property\s+[\w.<>]+\s+(\w+)", t, flags=re.M))
    return names | set(re.findall(r"^\s*(?:function|signal)\s+(\w+)", t, flags=re.M))


# The files of a pane, and for each those it is made in.
uses = {n: {m for m in re.findall(r"\b([A-Z]\w*)\s*\{", t) if m in files and m != n} for n, t in code.items()}
panes, todo = set(), ["SplitPane"]
while todo:
    n = todo.pop()
    if n not in panes:
        panes.add(n)
        todo += uses[n]
made_in = {n: {n} for n in panes}
changed = True
while changed:
    changed = False
    for n in panes:
        for m in uses[n]:
            if not made_in[n] <= made_in[m]:
                made_in[m] |= made_in[n]
                changed = True

with open(os.path.join(repo, "app/main.cpp"), encoding="utf-8") as f:
    context = set(re.findall(r'setContextProperty\(\s*"(\w+)"', f.read()))
everywhere = declared("TabPane") | declared("main") | context
window = declared("TerminalWindow") | declared("TerminalTabs")

lost = []
for n in sorted(panes):
    out = subprocess.run(["qmllint", "--json", "-", files[n]], capture_output=True, text=True).stdout
    known = everywhere.union(*(declared(m) for m in made_in[n]))
    lines = text[n].split("\n")
    for w in (w for f in json.loads(out)["files"] for w in f["warnings"]):
        if w.get("id") != "unqualified" or not w["message"].startswith("Unqualified access"):
            continue
        if any("member of a parent" in s["message"] for s in w["suggestions"]):
            continue
        at = lines[w["line"] - 1]
        name = at[w["column"] - 1:w["column"] - 1 + w["length"]]
        if name in window and name not in known:
            lost.append("%s.qml:%d takes %s" % (n, w["line"], name))

check(len(panes) > 10 and {"TerminalContainer", "PreprocessedTerminal", "BurnInEffect"} <= panes,
      "the files of a pane: %d" % len(panes), sorted(panes))
check(not lost, "no pane's file takes a name from TerminalWindow or TerminalTabs but by TabPane.qml", lost)

# Bound, an id made by the window would be made anew as terminalTabs changes.
minted = ["%s.qml:%d" % (n, t[:m.start()].count("\n") + 1) for n, t in code.items() if n in panes
          for m in re.finditer(r":\s*(?:terminalTabs|terminalWindow)\.\w*mint\w*\(", t, flags=re.I)]
check(not minted, "no pane's id is bound to one the window makes", minted)

# One made as the value of a property is in no window as it is given its
# source, and then holds the source's item in its window for good. A Loader's
# is its child.
inline = ["%s.qml:%d" % (n, t[:m.start()].count("\n") + 1) for n, t in code.items() if n in panes
          for m in re.finditer(r"\b(?!sourceComponent\b)\w+:\s*ShaderEffectSource\s*\{", t)]
check(not inline, "every picture of a pane's item is made inside the pane", inline)

# move_tab's numbers are in tab_move.h, apart from the daemon's others.
with open(os.path.join(repo, "shared/tab_move.h"), encoding="utf-8") as f:
    moves = dict(re.findall(r"(\w+)\s*=\s*(0x[0-9A-Fa-f]+);", f.read()))
with open(os.path.join(repo, "shared/local_protocol.h"), encoding="utf-8") as f:
    local = f.read()
for name, enum in (("TAB_ACTION_MOVE_TAB", "TabAction"), ("PANE_TAB_MOVE", "BrowserAction")):
    body = re.search(r"enum\s+(?:class\s+)?%s\b[^{]*\{(.*?)\};" % enum, local, flags=re.S)
    taken = {int(v, 16) for v in re.findall(r"=\s*(0x[0-9A-Fa-f]+)", body.group(1))} if body else set()
    check(name in moves and bool(taken) and int(moves[name], 16) not in taken,
          "%s is a number of its own among those of %s" % (name, enum), [moves.get(name), sorted(map(hex, taken))])

sys.exit(1 if failures else 0)
