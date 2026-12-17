// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A moved tab under the expand lock, and one with a pane a remote client has
// control of, which stays so. With the stand-in for the daemon.
import QtQuick
Driver {
    id: t
    patience: 15000
    property var a; property var b; property string id: ""; property var ls: []; property real share: 0
    readonly property string dir: probe.env("MOVETAB_DIR")
    function log() { return probe.readFile(dir + "/log").split("\n") }
    function modes() { return ls.map(function(l) { return l.expandedMode || "-" }).join() }
    function sizes() { return ls.map(function(l) { return Math.round(l.width) + "x" + Math.round(l.height) }).join() }
    function overlay(l) { return l.terminal.remoteControlOverlayVisible }
    steps: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "a1") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a2") },
        function() { root(a, 1).split(Qt.Horizontal); until(function() { return leaves(a, 1).length === 2 && ready(a, 1) }, "split") },
        function() { app.createWindow(""); b = app.windows[1]; until(function() { return ready(b, 0) }, "b") },
        function() { b.x = 600; b.width = a.width; b.height = a.height; probe.activate(a); pause(600) },
        function() {
            id = rows(a)[1]; ls = leaves(a, 1)
            say("in its place " + sizes())
            share = 0
            tabsOf(a).toggleExpandLock()
            until(function() { return modes().indexOf("whole") >= 0 }, "the lock's pane over the tab")
        },
        function() { pause(700) },
        function() {
            say("locked " + modes() + " " + sizes())
            share = root(a, 1)._splitRatio()
            same(app.moveTab(a, id, b, -1, null, true), "ok", "out of the locked window")
            same(modes(), "-,-", "no pane over the others in a window with no lock")
            pause(700)
        },
        function() {
            say("in b " + modes() + " " + sizes())
            same(modes(), "-,-", "nor later"); check(tabsOf(a).expandLocked && !tabsOf(b).expandLocked, "each window's lock as it was")
            check(Math.abs(root(b, 1)._splitRatio() - share) < 0.01, "both in their places, with the shares they had")
            same(app.moveTab(b, id, a, 0, null, true), "ok", "back into the locked window")
            until(function() { return modes().split("whole").length === 2 }, "one pane over the tab again")
        },
        function() { pause(500) },
        function() {
            say("back " + modes() + " " + sizes())
            tabsOf(a).toggleExpandLock()
            until(function() { return modes() === "-,-" }, "the lock let go")
        },
        function() { pause(700) },
        function() {
            say("unlocked " + modes() + " " + sizes())
            // Expanded by the person, with no lock: it goes along so.
            tabsOf(a).togglePaneExpanded(ls[1], "whole")
            until(function() { return modes() === "-,whole" }, "expanded by the person")
        },
        function() { pause(500) },
        function() {
            same(app.moveTab(a, id, b, -1, null, true), "ok", "with an expanded pane"); same(modes(), "-,whole", "still expanded")
            pause(700)
        },
        function() { same(modes(), "-,whole", "and later"); tabsOf(b).togglePaneExpanded(ls[1], "whole"); until(function() { return modes() === "-,-" }, "and back in its place") },
        function() {
            var now = {}; now[sid(ls[0])] = "Test phone"
            probe.run("cat > '" + dir + "/remote.json' <<'XXX'\n" + JSON.stringify(now) + "\nXXX")
            until(function() { return ls[0].terminal.remoteOwnsSize }, "a remote client has the first pane")
        },
        function() { pause(900) },
        function() {
            same(overlay(ls[0]) + "," + overlay(ls[1]), app.appSettings.lockRemotePanes + ",false", "the first pane is covered")
            same(app.moveTab(b, id, a, 0, null, true), "ok", "moved with it")
            same(ls[0].terminal.remoteControllerName, "Test phone", "still the remote client's")
            same(overlay(ls[0]) + "," + overlay(ls[1]), app.appSettings.lockRemotePanes + ",false", "still covered")
            pause(700)
        },
        function() {
            same(overlay(ls[0]) + "," + overlay(ls[1]), app.appSettings.lockRemotePanes + ",false", "and later")
            ls[0].terminal.restoreSessionControl()
            until(function() { return !ls[0].terminal.remoteOwnsSize && !overlay(ls[0]) }, "control taken back")
        },
        function() {
            same(log().filter(function(l) { return l.indexOf("RESTORE_CONTROL " + sid(ls[0])) === 0 }).length, 1, "asked of the daemon once")
            type(ls[0], "echo typed-$((40+2))\n")
            until(function() { return probe.historyOf(session(ls[0])).indexOf("typed-42") >= 0 }, "and it can be typed in")
        },
        function() { same(log().filter(function(l) { return /^(ATTACH|DETACH|DESTROY|EXITED)/.test(l) }).join(), "", "no session touched") }
    ]
}
