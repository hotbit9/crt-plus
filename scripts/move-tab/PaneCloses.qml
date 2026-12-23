// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What closepane and closepane-daemon check, the one with no daemon, the other
// with its stand-in: the shell's pane beside a file, a web page or a
// simulator closed, the pane that stays is that one, showing what it showed,
// drawn and its own; the shell's pane is kept once for Reopen Closed Tab; and
// so again, that one split anew and the new shell's pane closed. With no
// daemon a shell ends there and then, inside the close. cocoa only.
import QtQuick
Driver {
    id: t
    property var a
    property string home
    // What each kind is opened with, and the item it shows.
    readonly property var kinds: [
        { kind: "file", open: function() { return { paneKind: "file", path: home + "/notes.md", line: 1 } }, item: function(l) { return l.fileView } },
        { kind: "browser", open: function() { return { paneKind: "browser", url: "" } }, item: function(l) { return l.browser } },
        { kind: "simulator", open: function() { return { paneKind: "simulator", udid: "00000000-0000-0000-0000-0000000000A3" } }, item: function(l) { return l.simulator } }
    ]
    /// Closes the shell's pane of tab `row`, the `at`th of its two, and checks
    /// what stays.
    function closeShell(row, at, k, what) {
        var l = leaves(a, row), shell = l[at], stays = k.item(l[1 - at])
        var p = pid(shell), kept = app._closedTabs.length
        root(a, row).closePane(shell)
        l = leaves(a, row)
        same(l.length, 1, what + ": one pane left")
        if (!l.length) return
        check(k.item(l[0]) === stays, what + ": the one that stays, with what it showed")
        same(l[0].paneKind, k.kind, what + ": of its kind")
        check(stays.visible && stays._owningPane === l[0], what + ": drawn, and its pane's")
        same(app._closedTabs.length - kept, 1, what + ": the shell's pane kept once for Reopen Closed Tab")
        if (p > 0) check(!probe.alive(p), what + ": its shell ended")
    }
    function _steps() {
        var out = [
            function() {
                a = app.windows[0]
                home = probe.run("printf %s \"$HOME\"")
                probe.run("printf 'notes' > \"$HOME/notes.md\"")
                until(function() { return ready(a, 0) }, "the first shell")
            }
        ]
        kinds.forEach(function(k, n) {
            var row = n + 1, what = "beside a " + k.kind + " pane"
            out.push(
                function() { tabsOf(a).addTab(); until(function() { return a.tabCount === row + 1 && ready(a, row) }, "a tab for it") },
                function() {
                    leaves(a, row)[0].split(Qt.Horizontal, k.open())
                    until(function() { var l = leaves(a, row); return l.length === 2 && !!k.item(l[1]) }, what)
                },
                function() { pause(300) },
                function() { closeShell(row, 0, k, what) },
                function() {
                    root(a, row).split(Qt.Horizontal)
                    until(function() { return leaves(a, row).length === 2 && ready(a, row) }, what + ": split again")
                },
                function() { pause(300) },
                function() { closeShell(row, 1, k, what + ", split again") })
        })
        return out
    }
    steps: _steps()
}
