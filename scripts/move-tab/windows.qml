// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Windows in full screen and minimized stay so as tabs come and go, and the
// window made for a tab is an ordinary one, whole on its screen. offscreen only:
// on the Mac's screen full screen takes a space of its own.
import QtQuick
Driver {
    id: t
    property var a; property var b; property var c; property var ids: []
    function size(leaf) { return display(leaf).columns + "x" + display(leaf).lines }
    /// Asks the shell of the pane in front for the size it has. A key first: at
    /// its prompt a shell is told of other rows only once one is pressed
    /// (Session::shouldDeferResizeCommit), with no tab moved too.
    function ask(win, leaf) {
        probe.key(win, Qt.Key_Return)
        type(leaf, "echo size-$(stty size | awk '{ print $2 \"x\" $1 }')-\n")
    }
    function told(leaf) { var m = probe.historyOf(session(leaf)).match(/size-\d+x\d+-/g); return m ? m[m.length - 1].slice(5, -1) : "" }
    function full(win) { return win.fullscreen && win.visibility === Window.FullScreen }
    steps: [
        function() { a = app.windows[0]; a.width = 640; a.height = 420; probe.activate(a); until(function() { return ready(a, 0) }, "a1") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a2") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "a3") },
        function() { app.createWindow(""); b = app.windows[1]; until(function() { return ready(b, 0) }, "b") },
        function() { b.width = 500; b.height = 360; b.showMinimized(); probe.activate(a); pause(400) },
        function() {
            ids = rows(a)
            same(b.visibility, Window.Minimized, "b minimized")
            var r = app.moveTabForAgent(ids[1], rows(b)[0], 0)
            same(r.outcome + " " + r.index + " " + r.tabs, "ok 1 2", "a tab goes there for an AI tool")
            pause(500)
        },
        function() {
            same(b.visibility, Window.Minimized, "which stays minimized")
            check(a.active, "the keyboard stays where it was")
            b.showNormal()
            probe.activate(b)
            tabsOf(b).currentIndex = 1
            pause(600)
        },
        function() {
            var l = leaves(b, 1)[0], beside = leaves(b, 0)[0]
            same(size(l), size(beside), "once it is back, the pane is as large as that of its other tab")
            ask(b, l)
            until(function() { return told(l) !== "" }, "its shell")
        },
        function() {
            same(told(leaves(b, 1)[0]), size(leaves(b, 1)[0]), "and its shell knows")
            probe.activate(a)
            a.fullscreen = true
            pause(500)
        },
        function() {
            check(full(a), "a in full screen")
            same(app.moveTab(a, ids[2], null, -1, null, true), "ok", "a tab of it to a window of its own")
            c = app.windows[2]
            pause(500)
        },
        function() {
            var room = windowChrome.screenRoomAt(Qt.point(0, 0)), bar = windowChrome.titleBarHeight()
            check(!c.fullscreen && c.visibility === Window.Windowed, "an ordinary one")
            same(c.width + "x" + c.height, Math.min(1024, room.width) + "x" + Math.min(768 + bar, room.height), "as large as a new one, where the screen has room")
            // Offscreen puts no window further left or up than 2, for a frame.
            check(c.x >= room.x && c.y >= room.y && c.x - 2 + c.width <= room.x + room.width && c.y + c.height <= room.y + room.height, "whole on the screen")
            check(full(a), "a still in full screen")
            same(app.moveTab(c, ids[2], a, 0, null, true), "ok", "back into it")
            pause(500)
        },
        function() {
            same(app.windows.length, 2, "its window closed")
            same(rows(a).join(), [ids[2], ids[0]].join(), "the tab in its place")
            check(full(a), "a still in full screen")
            ask(a, leaves(a, 0)[0])
            until(function() { return told(leaves(a, 0)[0]) !== "" }, "its shell")
        },
        function() {
            same(told(leaves(a, 0)[0]), size(leaves(a, 0)[0]), "as large as there, and its shell knows")
            same(app.moveTab(a, ids[2], b, -1, null, true), "ok", "out again")
            same(app.moveTab(a, ids[0], b, 0, null, true), "ok", "and the last one after it")
            pause(700)
        },
        function() {
            same(app.windows.length, 1, "the window in full screen closed")
            same(rows(b).length, 4, "b has all four")
            check(!b.fullscreen && b.visibility === Window.Windowed, "and is as it was")
            same([0, 1, 2, 3].filter(function(i) { return probe.alive(pid(leaves(b, i)[0])) }).length, 4, "every shell runs")
        }
    ]
}
