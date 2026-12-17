// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Two launches: tabs are moved and the app quits, and the next launch restores
// both windows and every pane's history. The stand-in for the daemon keeps the
// sessions in between.
import QtQuick
Driver {
    id: t
    patience: 15000
    property var a; property var b; property var c
    readonly property string dir: probe.env("MOVETAB_DIR")
    readonly property string home: probe.run("printf %s \"$HOME\"")
    property var want: ({})
    property int mark: 0
    function log() { return probe.readFile(dir + "/log").split("\n").filter(function(x) { return x !== "" }) }
    function touched(lines) { return lines.filter(function(x) { return /^(CREATE|ATTACH|DETACH|DESTROY|EXITED)/.test(x) }) }
    function state() {
        return app.windows.map(function(w) {
            var m = tabsOf(w)
            return { uuid: m.windowUuid, founder: m._noFounder ? "none" : m.windowFounderSession, name: m.customWindowTitle,
                     size: w.width + "x" + w.height, current: m.currentIndex,
                     tabs: rows(w).map(function(id, i) { return { id: id, name: m.tabsModel.get(i).customTitle, profile: m.tabsModel.get(i).profileIndex,
                         panes: leaves(w, i).map(sid) } }) }
        })
    }
    function histories() {
        var out = {}
        app.windows.forEach(function(w) { rows(w).forEach(function(id, i) { leaves(w, i).forEach(function(l) { if (l.terminal) out[sid(l)] = probe.historyOf(session(l)) }) }) })
        return out
    }
    function settled() { return app.windows.every(function(w) { return rows(w).every(function(id, i) { return ready(w, i) }) }) }
    function done(text) { say(t.failures ? "FAILED: " + t.failures : text); t.patience = 20000; probe.quit(); until(function() { return false }, "the quit") }

    steps: probe.env("MOVETAB_LAUNCH") === "2" ? later : first
    property var first: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "a1") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a2") },
        function() { root(a, 1).split(Qt.Horizontal); until(function() { return leaves(a, 1).length === 2 && ready(a, 1) }, "a2 split") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "a3") },
        function() { app.createWindow(app.appSettings.profilesList.get(3).obj_string); b = app.windows[1]; until(function() { return ready(b, 0) }, "b1") },
        function() {
            b.x = 700; b.width = 820; b.height = 480
            tabsOf(b).customWindowTitle = "Other"
            tabsOf(a).tabsModel.setProperty(1, "customTitle", "Build")
            for (var w of [a, b]) rows(w).forEach(function(id, i) { leaves(w, i).forEach(function(l, j) { type(l, "for i in $(seq 1 120); do echo row-$i-" + (w === a ? "a" : "b") + i + j + "; done\n") }) })
            pause(1500)
        },
        function() {
            var build = rows(a)[1], third = rows(a)[2]
            same(app.moveTab(a, build, b, 0, null, true), "ok", "the split tab to the other window")
            same(app.moveTab(a, third, null, -1, null, true), "ok", "the third to one of its own")
            pause(1200)
        },
        function() {
            want = { state: state(), histories: histories() }
            same(want.state.map(function(w) { return w.tabs.length }).join(), "1,2,1", "the windows")
            same(want.state[2].founder, "none", "the new one has no founder")
            probe.run("cat > \"$HOME/want.json\" <<'XXX'\n" + JSON.stringify(want) + "\nXXX")
            done("first launch done")
        }
    ]
    property var later: [
        function() { want = JSON.parse(probe.readFile(home + "/want.json")); until(function() { return app.windows.length === want.state.length || app.restoreDialogLoader.active }, "the layout, or the question") },
        function() {
            if (app.restoreDialogLoader.active) {
                app.restoreDialogLoader.item.restoreRequested()
            }
            until(function() { return app.windows.length === want.state.length && settled() }, "the windows with their sessions")
        },
        function() { pause(2500) },
        function() {
            var now = state()
            // Offscreen a window comes back one point higher, in the app before too.
            for (var i = 0; i < want.state.length && Qt.platform.pluginName === "offscreen"; i++) now[i].size = now[i].size.replace(/\d+$/, function(h) { return h - 1 })
            for (i = 0; i < want.state.length; i++) same(JSON.stringify(now[i]), JSON.stringify(want.state[i]), "window " + (i + 1) + " as it was")
            var h = histories()
            for (var id in want.histories) {
                var rowsThen = want.histories[id].match(/^row-\d+-\w+/gm), rowsNow = (h[id] || "").match(/^row-\d+-\w+/gm)
                same(rowsNow ? rowsNow.join() : "none", rowsThen.join(), "the history of " + id.slice(0, 8) + " (" + rowsThen.length + " rows)")
            }
            var l = log(); l = l.slice(l.lastIndexOf("HELLO"))
            same(touched(l).filter(function(x) { return x.indexOf("ATTACH") !== 0 }).join(), "", "no session begun or ended")
            same(touched(l).length, 5, "the five of them attached again")
            // And moved once more, as restored.
            a = app.windows[0]; b = app.windows[1]; c = app.windows[2]
            mark = log().length
            var build = rows(b)[0]
            same(app.moveTab(b, build, c, -1, null, true), "ok", "the split tab on to the third")
            same(app.moveTab(a, rows(a)[0], c, 0, null, true), "ok", "and the only one of the first")
            same(app.windows.map(function(w) { return w.tabCount }).join(), "1,3", "two windows now")
            pause(1000)
        },
        function() {
            for (var i = 0; i < 3; i++) type(leaves(c, i)[0], "echo still-$((40+" + i + "))\n")
            until(function() { return [0, 1, 2].every(function(i) { return probe.historyOf(session(leaves(c, i)[0])).indexOf("still-4" + i) >= 0 }) }, "every shell answers")
        },
        function() {
            same(touched(log().slice(mark)).join(), "", "no session touched by the moves")
            done("PASSED")
        }
    ]
}
