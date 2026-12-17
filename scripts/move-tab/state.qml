// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Profiles, names, badges, what is expanded and what is saved, as tabs with
// profiles of their own go to another window, in front there or behind.
import QtQuick
Driver {
    id: t
    property var a; property var b; property var c
    property var kept: ({})
    function look(ps) { return ps ? [ps.backgroundColor, ps.fontColor, ps.currentProfileIndex, ps.bloom, ps.screenCurvature].join(" ") : "none" }
    function windowLook(win) { return look(win.profileSettings) }
    function paneLooks(win, row) { return leaves(win, row).map(function(l) { return look(l.paneProfileSettings) }).join(" | ") }
    function addWith(win, profile) { tabsOf(win).defaultProfileString = app.appSettings.profilesList.get(profile).obj_string; tabsOf(win).addTab() }
    function rowLook(win, row) { var r = tabsOf(win).tabsModel.get(row); return r.profileIndex + " " + r.profileString.length }
    steps: [
        function() { a = app.windows[0]; a.width = 800; a.height = 500; until(function() { return ready(a, 0) }, "a1") },
        function() { probe.activate(a); pause(100) },
        function() { addWith(a, 3); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a2") },
        function() { pause(200) },
        function() { root(a, 1).split(Qt.Horizontal); until(function() { return leaves(a, 1).length === 2 && ready(a, 1) }, "a2 split") },
        function() { pause(200) },
        function() {
            // Another profile for the second pane, the one in front.
            app.appSettings.loadProfile(6)
            pause(200)
        },
        function() { addWith(a, 9); until(function() { return a.tabCount === 3 && ready(a, 2) }, "a3") },
        function() { pause(200) },
        function() { app.createWindow(app.appSettings.profilesList.get(1).obj_string); until(function() { return app.windows.length === 2 && ready(app.windows[1], 0) }, "b1") },
        function() { b = app.windows[1]; b.x = 900; b.width = 700; b.height = 400; pause(300) },
        function() {
            for (var i = 0; i < 3; i++) say("a" + (i + 1) + ": " + paneLooks(a, i) + "   row " + rowLook(a, i))
            say("b1: " + paneLooks(b, 0) + "   window " + windowLook(b))
            check(paneLooks(a, 1).split(" | ")[0] !== paneLooks(a, 1).split(" | ")[1], "a2's panes differ")
            kept = { a1: paneLooks(a, 0), a2: paneLooks(a, 1), a3: paneLooks(a, 2), b1: paneLooks(b, 0),
                     id1: rows(a)[0], id2: rows(a)[1], id3: rows(a)[2], idb: rows(b)[0], row2: rowLook(a, 1), row3: rowLook(a, 2), windowB: windowLook(b) }
            // Names, a badge and a pane's name go along.
            tabsOf(a).tabsModel.setProperty(1, "customTitle", "Build")
            leaves(a, 1)[0].paneBadgeCount = 3
            root(a, 1).badgeCountChanged()
            kept.badge = a.badgeCount
            leaves(a, 1)[1].customPaneTitle !== undefined && (leaves(a, 1)[1].customPaneTitle = "Logs")
            kept.saved2 = JSON.stringify(a.captureWindowState().tabs[1])
            // In the background: b keeps its tab in front and its look.
            same(app.moveTab(a, kept.id2, b, 0, null, false), "ok", "a2 to the background of b")
            pause(300)
        },
        function() {
            same(rows(b).join(), [kept.id2, kept.idb].join(), "b's tabs")
            same(tabsOf(b).currentIndex, 1, "b's own is still in front")
            same(windowLook(b), kept.windowB, "b's look is as it was")
            same(paneLooks(b, 1), kept.b1, "its pane's too")
            same(paneLooks(b, 0), kept.a2, "each pane of a2 keeps its profile")
            same(rowLook(b, 0), kept.row2, "its row's too")
            same(b.badgeCount, 3, "its badge is b's now")
            same(a.badgeCount, kept.badge - 3, "and not a's")
            var now = JSON.parse(JSON.stringify(b.captureWindowState().tabs[0])), then = JSON.parse(kept.saved2)
            var differ = Object.keys(then).filter(function(k) { return JSON.stringify(then[k]) !== JSON.stringify(now[k]) })
            same(differ.join(), "", "saved as before")
            if (differ.length) differ.forEach(function(k) { say("  " + k + ": " + JSON.stringify(then[k]) + " / " + JSON.stringify(now[k])) })
            // Selected there, its focused pane's profile is the window's.
            tabsOf(b).currentIndex = 0
            pause(300)
        },
        function() {
            same(paneLooks(b, 0), kept.a2, "selected, each pane still has its own")
            var leaf = root(b, 0).focusedLeaf()
            same(windowLook(b), look(leaf.paneProfileSettings), "the window has its focused pane's")
            same(a.tabCount, 2, "a has two")
            same(tabsOf(a).currentIndex, 1, "a3 still in front there")
            same(windowLook(a), kept.a3, "with its look")
            // The one in front, to a window of its own in front.
            same(app.moveTab(a, kept.id3, null, -1, null, true), "ok", "a3 to a window of its own")
            pause(400)
        },
        function() {
            c = app.windows[2]
            same(paneLooks(c, 0), kept.a3, "a3 keeps its profile")
            same(windowLook(c), kept.a3, "and its window has it")
            same(paneLooks(a, 0), kept.a1, "a1 its own")
            same(windowLook(a), kept.a1, "and a has a1's")
            // Back into a, selected.
            same(app.moveTab(c, kept.id3, a, -1, null, true), "ok", "back into a, in front")
            pause(400)
        },
        function() {
            same(app.windows.length, 2, "c closed")
            same(windowLook(a), kept.a3, "a has a3's look")
            same(paneLooks(a, 0), kept.a1, "a1 its own")
            same(paneLooks(a, 1), kept.a3, "a3 its own")
            tabsOf(a).currentIndex = 0
            pause(200)
        },
        function() {
            same(windowLook(a), kept.a1, "a1 selected: its look")
            same(paneLooks(a, 1), kept.a3, "a3 keeps its own")
            // The expand glyph: an expanded pane goes as it is.
            var r = root(b, 0)
            kept.pane = r.allLeaves()[0]
            r.focusPane(kept.pane)
            tabsOf(b).togglePaneExpanded(kept.pane, "whole", kept.pane.expandedMode)
            pause(600)
        },
        function() {
            same(kept.pane.expandedMode, "whole", "a pane expanded")
            same(app.moveTab(b, kept.id2, a, 1, null, true), "ok", "its tab into a")
            pause(600)
        },
        function() {
            same(rows(a).join(), [kept.id1, kept.id2, kept.id3].join(), "in the middle")
            same(kept.pane.expandedMode, "whole", "still expanded")
            say("the pane " + kept.pane.width + "x" + kept.pane.height + ", its tab " + root(a, 1).width + "x" + root(a, 1).height)
            same(paneLooks(a, 1), kept.a2, "its panes' profiles the same")
            tabsOf(a).togglePaneExpanded(kept.pane, "whole", kept.pane.expandedMode)
            pause(600)
        },
        function() {
            same(kept.pane.expandedMode, "", "and back in its place")
            var s = a.captureWindowState()
            same(s.tabs.length, 3, "three tabs saved in a")
            same(b.captureWindowState().tabs.length, 1, "one in b")
            same(s.tabs[1].customTitle, "Build", "its name saved")
            same(tabsOf(a).tabsModel.get(1).customTitle, "Build", "and shown")
        }
    ]
}
