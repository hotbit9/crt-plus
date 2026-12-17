// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's context menu is open as its tab goes to another window: it goes along,
// and opens again where the pane is. offscreen only: no menu may come up on the
// Mac's screen.
import QtQuick
Driver {
    id: t
    property var a; property var b; property string id: ""; property var leaf: null; property var menu: null
    function where() { var w = probe.windowOf(menu.contentItem); return (menu.opened ? "open" : menu.visible ? "half open" : "closed") + " in " + (w === a ? "a" : w === b ? "b" : w) }
    steps: [
        function() { a = app.windows[0]; tabsOf(a).addTab(); app.createWindow(""); until(function() { return a.tabCount === 2 && ready(a, 1) && app.windows.length === 2 && ready(app.windows[1], 0) }, "two windows") },
        function() {
            b = app.windows[1]; probe.activate(a); id = rows(a)[1]; leaf = leaves(a, 1)[0]
            menu = probe.under(leaf.terminal, "PreprocessedTerminal").contextmenu
            menu.popup(leaf, 60, 90)
            until(function() { return menu.opened }, "its menu")
        },
        function() { say(where()); pause(300) },
        function() { same(app.moveTab(a, id, b, -1, null, false), "ok", "moved with its menu open"); say("at once: " + where()); pause(800) },
        function() {
            say("later: " + where())
            type(leaf, "echo typed-$((40+2))\n")
            until(function() { return probe.historyOf(session(leaf)).indexOf("typed-42") >= 0 }, "the shell answers")
        },
        function() { same(app.moveTab(b, id, a, -1, null, true), "ok", "and back"); say("back: " + where()); pause(500) },
        function() { say("later: " + where()); menu.close(); pause(500) },
        function() { say("closed: " + where()); menu.popup(leaf, 60, 90); pause(500) },
        function() { same(where(), "open in a", "opened again, in the window it is in"); menu.close(); pause(300) }
    ]
}
