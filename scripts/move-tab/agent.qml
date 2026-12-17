// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What move_tab asks of the app (main.qml's moveTabForAgent): the person keeps
// what they have in front, and what is refused. With nothing in between.
import QtQuick
Driver {
    id: t
    property var a; property var b; property var c
    property string one; property string two; property string three; property string pids
    function ready(win, row) { return leaves(win, row).length === 1 && pid(leaves(win, row)[0]) > 0 }
    function shown(win) { return rows(win)[tabsOf(win).currentIndex] }
    function move(id, beside, at) { return app.moveTabForAgent(id, beside, at) }
    function ok(r, want, what) {
        var got = [r.outcome, r.index, r.tabs, r.emptied].join(" ")
        same(got, want, what)
    }
    steps: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a second") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "a third") },
        function() {
            var r = rows(a); one = r[0]; two = r[1]; three = r[2]
            pids = [0, 1, 2].map(function(i) { return pid(leaves(a, i)[0]) }).join()
            tabsOf(a).currentIndex = 0
            pause(100)
        },
        function() {
            // ---- refused
            windowChrome.setBusy(true)
            same(move(two, "", 0).outcome, "person busy", "not while the person types")
            windowChrome.setBusy(false)
            same(move("00000000-0000-4000-8000-000000000000", "", 0).outcome, "gone", "no such tab")
            same(move(two, "00000000-0000-4000-8000-000000000000", 0).outcome, "no window", "no such window")
            same(move(two, one, 0).outcome, "there already", "in that window already")
            tabsOf(a)._appending = true
            same(move(two, "", 0).outcome, "busy", "not while a tab is being added")
            same(move(two, one, 1).outcome, "busy", "nor to another place there")
            tabsOf(a)._appending = false
            same(rows(a).join(), [one, two, three].join(), "nothing moved")
            same(app.windows.length, 1, "no window made")

            // ---- another place in its window
            ok(move(three, one, 1), "ok 0 3 false", "to the first place")
            same(rows(a).join(), [three, one, two].join(), "there")
            same(shown(a), one, "the tab in front stays in front")
            ok(move(three, two, 99), "ok 2 3 false", "past the end is the last")
            ok(move(three, two, 3), "ok 2 3 false", "where it is already")
            same(rows(a).join(), [one, two, three].join(), "as they were")

            // ---- a window of its own, behind
            ok(move(two, "", 0), "ok 0 1 false", "to a window of its own")
            b = app.windows[1]
            same(app.windows.length, 2, "a new window")
            same(rows(a).join(), [one, three].join(), "gone from the first")
            same(rows(b).join(), two, "in the second")
            check(a.active && !b.active, "the keyboard stays where the person is")
            same(shown(a), one, "with the same tab in front")
            same(move(two, "", 0).outcome, "alone", "alone already")
            pause(300)
        },
        function() {
            if (!probe.native) check(a.active && !b.active, "and stays there")
            probe.activate(a); pause(100)
        },
        function() {
            // ---- and back, its window closing behind
            ok(move(two, three, 2), "ok 1 3 true", "back, between the two")
            same(rows(a).join(), [one, two, three].join(), "there")
            same(app.windows.length, 1, "its window closed")
            same(shown(a), one, "the tab in front stays in front")
            check(a.active, "the keyboard too")
            pause(200)
        },
        function() {
            // ---- the tab the person is in: they go along
            ok(move(one, "", 0), "ok 0 1 false", "the tab in front to a window of its own")
            b = app.windows[1]
            same(rows(b).join(), one, "there")
            pause(300)
        },
        function() {
            // The real platform activates nothing here: the test is no app in the Dock.
            if (!probe.native) check(b.active && app.activeTerminalWindow === b, "its new window is the active one")
            probe.activate(b); pause(200)
        },
        function() {
            check(/Terminal/.test(String(b.activeFocusItem)), "its terminal has the keyboard")
            ok(move(one, three, 1), "ok 0 3 true", "and back to the first place")
            // With another app in front, as always here on the real platform, the
            // person is in none of these windows.
            same(shown(a), Qt.application.state === Qt.ApplicationActive ? one : two, "in front as it was, for one who is there")
            pause(300)
        },
        function() {
            if (!probe.native) check(a.active, "its window active")
            probe.activate(a); pause(200)
        },
        function() {
            check(/Terminal/.test(String(a.activeFocusItem)), "with the keyboard")
            // ---- a tab in front of a window behind
            app.createWindow("")
            c = app.windows[1]
            until(function() { return ready(c, 0) }, "another window's shell")
        },
        function() {
            probe.activate(c); pause(100)
        },
        function() {
            var inC = rows(c)[0]
            ok(move(one, inC, 2), "ok 1 2 false", "a tab shown in a window behind, to the one in front")
            same(shown(c), inC, "the person's stays in front there")
            check(c.active, "and has the keyboard")
            same(shown(a), two, "the window behind shows the next")
            same([leaves(c, 1)[0], leaves(a, 0)[0], leaves(a, 1)[0]].map(function(l) { return pid(l) }).join(), pids,
                 "every shell the same as ever")
            same(move(one.toUpperCase(), two, 0).outcome, "gone", "ids as the daemon gives them, in lower case")
        }
    ]
}
