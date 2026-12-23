// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Two launches: two windows of several tabs with history each, the last tab
// of the first window in front, and the second of the other. At the next
// launch the tab that was in front of each window is restored before the
// others, so it can be used at once: how long after the restore began it was
// there, and when all were, is said. Everything ends as it was: tabs, their
// order, panes, histories and the tab in front of each window. The stand-in
// for the daemon keeps the sessions in between.
import QtQuick
Driver {
    id: t
    patience: 30000
    readonly property string home: probe.run("printf %s \"$HOME\"")
    property var want: ({})
    property var a; property var b
    // The restore's start, and when each window's front tab, then all of
    // them, were first seen ready (frontWatch).
    property real begun: 0
    property var frontAt: []
    property real allAt: 0
    readonly property int tabs: 10
    readonly property int lines: 3000
    function state() {
        return app.windows.map(function(w) {
            var m = tabsOf(w)
            return { current: m.currentIndex, tabs: rows(w).map(function(id, i) { return { id: id, panes: leaves(w, i).map(sid) } }) }
        })
    }
    function done(text) { say(t.failures ? "FAILED: " + t.failures : text); t.patience = 20000; probe.quit(); until(function() { return false }, "the quit") }
    // Whether tab `r` of window `i` shows its history: each pane's last row.
    function shown(i, r) {
        var w = app.windows[i]
        return !!w && r < w.tabCount && leaves(w, r).every(function(l, j) {
            return !!l.terminal && probe.historyOf(session(l)).indexOf("row-" + lines + "-" + (i === 0 ? "a" : "b") + r + j + " ") >= 0
        })
    }
    // The front tab of window `i` as saved, in front and showing its history.
    function frontReady(i) {
        var w = app.windows[i], f = want.state[i]
        return !!w && w.tabCount === f.tabs.length && tabsOf(w).currentIndex === f.current && shown(i, f.current)
    }
    function allReady() {
        return app.windows.length === want.state.length
            && want.state.every(function(f, i) { return f.tabs.every(function(x, r) { return shown(i, r) }) })
    }
    Timer {
        id: frontWatch
        interval: 10; repeat: true
        property int ticks: 0
        onTriggered: {
            var now = Date.now()
            for (var i = 0; i < want.state.length; i++)
                if (!frontAt[i] && frontReady(i)) { var f = frontAt.slice(); f[i] = now - begun; frontAt = f }
            // All of them less often: reading every pane's history takes a while.
            if (!allAt && ++ticks % 10 === 0 && allReady()) allAt = now - begun
            if (allAt && frontAt.every(function(x) { return x > 0 })) stop()
        }
    }

    steps: probe.env("MOVETAB_LAUNCH") === "2" ? later : first
    property var first: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "a1") },
        function() {
            for (var i = 1; i < tabs; i++) tabsOf(a).addTab()
            until(function() { return a.tabCount === tabs && rows(a).every(function(id, r) { return ready(a, r) }) }, "the first window's tabs")
        },
        function() { root(a, 3).split(Qt.Horizontal); until(function() { return leaves(a, 3).length === 2 && ready(a, 3) }, "a split tab") },
        function() { app.createWindow(app.appSettings.profilesList.get(3).obj_string); b = app.windows[1]; until(function() { return ready(b, 0) }, "b1") },
        function() {
            tabsOf(b).addTab(); tabsOf(b).addTab()
            until(function() { return b.tabCount === 3 && ready(b, 1) && ready(b, 2) }, "the second window's tabs")
        },
        function() {
            for (var w of [a, b]) rows(w).forEach(function(id, i) { leaves(w, i).forEach(function(l, j) {
                type(l, "for i in $(seq 1 " + lines + "); do echo row-$i-" + (w === a ? "a" : "b") + i + j + " some words to fill the line a little; done\n") }) })
            tabsOf(a).currentIndex = tabs - 1
            tabsOf(b).currentIndex = 1
            pause(4000)
        },
        function() {
            want = { state: state() }
            same(want.state.map(function(w) { return w.current }).join(), (tabs - 1) + ",1", "the tabs in front")
            probe.run("cat > \"$HOME/want.json\" <<'XXX'\n" + JSON.stringify(want) + "\nXXX")
            done("first launch done")
        }
    ]
    property var later: [
        function() {
            want = JSON.parse(probe.readFile(home + "/want.json"))
            begun = Date.now()
            frontAt = want.state.map(function() { return 0 })
            frontWatch.start()
            until(function() { return app.windows.length === want.state.length || app.restoreDialogLoader.active }, "the layout, or the question")
        },
        function() {
            if (app.restoreDialogLoader.active) {
                begun = Date.now()
                app.restoreDialogLoader.item.restoreRequested()
            }
            until(function() { return allAt > 0 && frontAt.every(function(x) { return x > 0 }) }, "every tab restored")
        },
        function() { pause(1500) },
        function() {
            say("TIMING front tabs ready after " + frontAt.join(", ") + " ms; all tabs after " + allAt + " ms")
            check(frontAt.every(function(x) { return x <= allAt }), "each front tab before or with the rest")
            var now = state()
            for (var i = 0; i < want.state.length; i++) same(JSON.stringify(now[i]), JSON.stringify(want.state[i]), "window " + (i + 1) + " as it was")
            // The histories came back: the last row of each pane.
            app.windows.forEach(function(w, i) { rows(w).forEach(function(id, r) { leaves(w, r).forEach(function(l, j) {
                var last = "row-" + lines + "-" + (i === 0 ? "a" : "b") + r + j
                check(probe.historyOf(session(l)).indexOf(last) >= 0, "history of window " + (i + 1) + " tab " + r + " pane " + j)
            }) }) })
            done("PASSED")
        }
    ]
}
