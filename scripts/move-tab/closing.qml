// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// With no daemon the shells of a tab that closes end at once, while it closes:
// that tab goes and no other, and a window of three closes beside another one.
import QtQuick
Driver {
    id: t
    property var a; property var b; property var ids; property var pids: []
    steps: [
        function() { a = app.windows[0]; tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "two tabs") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "three tabs") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 4 && ready(a, 3) }, "four tabs") },
        function() { for (var i = 0; i < 4; i++) type(leaves(a, i)[0], "sleep 1000\r"); pause(800) },
        function() { ids = rows(a); tabsOf(a).closeTab(0, true); pause(800) },
        function() { same(rows(a).join(), [ids[1], ids[2], ids[3]].join(), "only the first went"); ids = rows(a); tabsOf(a).closeTab(1, true); pause(800) },
        function() { same(rows(a).join(), [ids[0], ids[2]].join(), "only the middle one went"); tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "three again") },
        function() { root(a, 1).split(Qt.Horizontal); until(function() { return leaves(a, 1).length === 2 && ready(a, 1) }, "one split") },
        function() { app.createWindow(""); b = app.windows[1]; until(function() { return ready(b, 0) }, "another window") },
        function() {
            for (var i = 0; i < 3; i++) leaves(a, i).forEach(function(l) { pids.push(pid(l)) })
            app.closeWindow(a)
            pause(1500)
        },
        function() {
            same(app.windows.length, 1, "one window")
            check(app.windows[0] === b && b.tabCount === 1, "the other, with its tab")
            same(pids.length + " " + pids.filter(function(p) { return probe.alive(p) }).length, "4 0", "the shells of the first ended")
        }
    ]
}
