// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A split tab with running shells goes to a window of its own and back into the
// first, which closes the window it leaves empty: the same panes, sessions and
// shells, every row they printed, the same row of the tab list and the same in
// what is saved, drawn where it is, and no shell told a size but its new one.
import QtQuick
Driver {
    id: t
    property var a; property var b
    property var kept: ({})
    property string home: probe.run("printf %s \"$HOME\"")

    function state(leaf) {
        var s = session(leaf)
        return { item: probe.idOf(leaf), terminal: probe.idOf(leaf.terminal), session: probe.idOf(s), pid: pid(leaf),
                 text: probe.historyOf(s), columns: display(leaf).columns, lines: display(leaf).lines,
                 scroll: display(leaf).scrollbarCurrentValue + " of " + display(leaf).scrollbarMaximum,
                 bottom: display(leaf).scrollbarCurrentValue === display(leaf).scrollbarMaximum }
    }
    // The sizes its shell was told, one a line.
    function winch(p) { return probe.readFile(home + "/winch-" + p).split("\n").filter(function(l) { return l !== "" }) }
    function compare(was, now, what) {
        same(now.item, was.item, what + ": the same pane")
        same(now.terminal, was.terminal, what + ": the same terminal")
        same(now.session, was.session, what + ": the same session")
        same(now.pid, was.pid, what + ": the same shell")
        check(probe.alive(now.pid), what + ": its shell runs")
        check(now.bottom === was.bottom && (now.bottom || now.scroll === was.scroll), what + ": the same place in it " + was.scroll + " / " + now.scroll)
        check(now.text === was.text, what + ": the same " + was.text.split("\n").length + " rows"
              + (now.text === was.text ? "" : ", now " + now.text.split("\n").length))
        // A window with one tab has no tab strip, so a pane has a row or two more there.
        check(now.columns === was.columns && Math.abs(now.lines - was.lines) <= 2, what + ": the same size " + was.columns + "x" + was.lines + " / " + now.columns + "x" + now.lines)
    }
    function sameFields(was, now, what) {
        var seen = {}
        for (var k in was) seen[k] = true
        for (k in now) seen[k] = true
        for (k in seen) {
            var x = JSON.stringify(was[k]), y = JSON.stringify(now[k])
            if (x === y) continue
            if (typeof was[k] === "object" && was[k] && now[k]) sameFields(was[k], now[k], what + "." + k)
            else check(false, what + "." + k + ": " + x + " / " + y)
        }
    }
    function looks(win, row, what) {
        var r = root(win, row)
        check(probe.leftBehind(r, win).length === 0, what + ": nothing left behind " + probe.leftBehind(r, win))
        if (!probe.native) return
        var l = r.allLeaves()
        for (var i = 0; i < l.length; i++) {
            var k = probe.inkOf(l[i])
            check(k.colours > 20 && k.ink > 2000, what + ": pane " + (i + 1) + " is drawn (" + k.ink + " of " + k.pixels + ", " + k.colours + " colours)")
        }
    }

    steps: [
        function() {
            a = app.windows[0]
            probe.activate(a)
            until(function() { return leaves(a, 0).length === 1 && pid(leaves(a, 0)[0]) > 0 }, "the first shell")
        },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && leaves(a, 1).length === 1 && pid(leaves(a, 1)[0]) > 0 }, "a second tab") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && leaves(a, 2).length === 1 && pid(leaves(a, 2)[0]) > 0 }, "a third tab") },
        function() {
            tabsOf(a).currentIndex = 1
            until(function() { return tabsOf(a).currentIndex === 1 }, "the second tab in front")
        },
        function() { root(a, 1).split(Qt.Horizontal); until(function() { return leaves(a, 1).length === 2 && pid(leaves(a, 1)[1]) > 0 }, "a split") },
        function() { leaves(a, 1)[1].split(Qt.Vertical); until(function() { return leaves(a, 1).length === 3 && pid(leaves(a, 1)[2]) > 0 }, "another split") },
        function() {
            var l = leaves(a, 1)
            for (var i = 0; i < l.length; i++)
                type(l[i], " TRAPWINCH() { print ${COLUMNS}x$LINES >> ~/winch-$$ }; for i in {1..400}; do print pane" + i + " row $i; done; touch ~/ready-$$\n")
            until(function() { for (var i = 0; i < l.length; i++) if (probe.run("test -e ~/ready-" + pid(l[i]) + " && echo y") === "") return false; return true }, "the shells' rows")
        },
        function() { pause(600) },
        function() {
            kept.tab = rows(a)[1]
            kept.row = JSON.stringify(tabsOf(a).tabsModel.get(1))
            kept.leaves = leaves(a, 1).map(state)
            kept.winch = kept.leaves.map(function(s) { return winch(s.pid) })
            kept.saved = JSON.stringify(a.captureWindowState().tabs[1])
            looks(a, 1, "before")
            same(app.moveTab(a, kept.tab, null, -1, null, true), "ok", "moved to a window of its own")
            b = app.windows[1]
            same(app.windows.length, 2, "two windows")
            same(a.tabCount + " " + b.tabCount, "2 1", "their tabs")
            same(rows(b)[0], kept.tab, "the same tab id")
            same(JSON.stringify(tabsOf(b).tabsModel.get(0)), kept.row, "the same row")
            probe.activate(b)
            pause(1200)
        },
        function() {
            var l = leaves(b, 0)
            same(l.length, 3, "its three panes")
            for (var i = 0; i < l.length; i++) {
                compare(kept.leaves[i], state(l[i]), "pane " + (i + 1))
                var told = winch(pid(l[i])).slice(kept.winch[i].length), shown = display(l[i]).columns + "x" + display(l[i]).lines
                check(told.length === 0 || (told.length === 1 && told[0] === shown), "pane " + (i + 1) + ": its shell is told its new size once, if it has one: '" + told + "' " + shown)
            }
            sameFields(JSON.parse(kept.saved), b.captureWindowState().tabs[0], "saved")
            check(a.windowId !== b.windowId && tabsOf(a).windowUuid !== tabsOf(b).windowUuid && tabsOf(b).windowUuid !== "", "each window its own id")
            looks(b, 0, "own window")
            looks(a, tabsOf(a).currentIndex, "window it left")
            var l0 = leaves(b, 0)
            for (var k = 0; k < l0.length; k++) type(l0[k], " print typed in the new window > ~/typed-$$\n")
            until(function() { for (var i = 0; i < l0.length; i++) if (probe.readFile(home + "/typed-" + pid(l0[i])) === "") return false; return true }, "what is typed there")
        },
        function() { pause(300) },
        function() {
            kept.leaves = leaves(b, 0).map(state)
            same(app.moveTab(b, kept.tab, a, 0, null, false), "ok", "moved back, in the first place")
            same(app.windows.length, 1, "the window left empty is gone")
            same(a.tabCount, 3, "the tabs of the other")
            same(rows(a)[0], kept.tab, "in the first place")
            // On the real platform the test is never the Mac's app in front.
            same(tabsOf(a).currentIndex, probe.native ? 1 : 0, "in front when the person was in the window that closed")
            probe.activate(a)
            tabsOf(a).currentIndex = 0
            pause(1200)
        },
        function() {
            var l = leaves(a, 0)
            for (var i = 0; i < l.length; i++) compare(kept.leaves[i], state(l[i]), "back, pane " + (i + 1))
            looks(a, 0, "back")
            for (i = 0; i < l.length; i++) type(l[i], " exit\n")
            until(function() { for (var i = 0; i < kept.leaves.length; i++) if (probe.alive(kept.leaves[i].pid)) return false; return a.tabCount === 2 }, "its shells ended and the tab closed")
        }
    ]
}
