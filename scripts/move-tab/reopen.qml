// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Reopen Closed Tab after a move: a move is kept as no closed tab or window,
// and what was closed before comes back to its window or tab, wherever that is
// now. And auto-answer stays as it was set for a tab and for each of its panes.
// With the stand-in for the daemon.
import QtQuick
Driver {
    id: t
    patience: 15000
    property var a; property var b; property var c; property var d
    property var ids: []; property string set: ""; property int mark: 0; property string other: ""
    readonly property string dir: probe.env("MOVETAB_DIR")
    function log() { return probe.readFile(dir + "/log").split("\n") }
    function names(win) {
        var m = tabsOf(win).tabsModel, out = []
        for (var i = 0; i < m.count; i++) out.push(m.get(i).customTitle)
        return out.join()
    }
    function closed() { return app._closedTabs.map(function(r) { return r.kind }).join() }
    /// The tab's auto-answer, and each pane's: whether it is on, set by a
    /// remote client, and the phrases it answers.
    function answers(win, row) {
        return tabsOf(win).tabsModel.get(row).autoAnswer + " " + leaves(win, row).map(function(l) {
            return [l.terminal.autoAnswerEffective, l.terminal.autoAnswerExplicit, l.terminal.autoAnswerPhrasesExplicit,
                    l.terminal.autoAnswerArmedPhrases().join("+")].join(" ")
        }).join(" | ")
    }
    steps: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "a1") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a2") },
        function() { root(a, 1).split(Qt.Horizontal); until(function() { return leaves(a, 1).length === 2 && ready(a, 1) }, "a2 split") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "a3") },
        function() { app.createWindow(""); b = app.windows[1]; until(function() { return ready(b, 0) }, "b") },
        function() { app.createWindow(""); c = app.windows[2]; until(function() { return ready(c, 0) }, "c") },
        function() {
            ids = rows(a)
            ;["One", "Two", "Three"].forEach(function(n, i) { tabsOf(a).tabsModel.setProperty(i, "customTitle", n) })
            tabsOf(b).tabsModel.setProperty(0, "customTitle", "B")
            tabsOf(c).tabsModel.setProperty(0, "customTitle", "C")
            // On for the tab; off in the pane a remote client set so, and with
            // a phrase of its own in the other.
            tabsOf(a).setTabAutoAnswer(1, "on")
            var panes = leaves(a, 1)
            panes[0].terminal.sendAutoAnswerPolicy(false)
            panes[0].terminal.autoAnswerExplicit = true
            panes[1].terminal.setAutoAnswerPhraseArmed("claude.only-here", true)
            set = answers(a, 1)
            say("auto-answer: " + set)
            check(/^on false true false .*\| true false true .*claude\.only-here/.test(set), "set for the tab and for each pane")
            tabsOf(a).closeTab(2)
            until(function() { return a.tabCount === 2 && closed() === "tab" }, "Three closed")
        },
        function() {
            mark = log().length
            same(app.moveTab(a, ids[1], null, -1, null, true), "ok", "Two to a window of its own")
            d = app.windows[3]
            same(closed(), "tab", "kept as no closed tab")
            same(answers(d, 0), set, "auto-answer as it was set")
            pause(700)
        },
        function() {
            same(answers(d, 0), set, "and later")
            // MSG_AUTO_ANSWER_POLICY, _PHRASES and _SESSION_PHRASES.
            same(log().slice(mark).filter(function(l) { return /^other 0x(4f|51|52) /.test(l) }).join(), "", "nothing of it said to the daemon anew")
            tabsOf(d).refreshAllAutoAnswer()
            same(answers(d, 0), set, "the same once its new window sets its tabs' again")
            app.reopenClosedTab()
            until(function() { return a.tabCount === 2 && ready(a, 1) }, "Three comes back")
        },
        function() { pause(300) },
        function() {
            same(names(a), "One,Three", "to the window it was closed in")
            same(closed(), "", "and is kept no more")
            tabsOf(a).closeTab(1)
            until(function() { return a.tabCount === 1 && closed() === "tab" }, "closed again")
        },
        function() {
            same(app.moveTab(a, ids[0], b, 0, null, true), "ok", "One, the only tab of its window, to b")
            same(app.windows.indexOf(a), -1, "that window closed")
            same(closed(), "tab", "kept as no closed window")
            probe.activate(c)
            pause(500)
        },
        function() {
            say("in front: " + (app.activeTerminalWindow === c ? "c" : "another"))
            app.reopenClosedTab()
            until(function() { return b.tabCount === 3 && ready(b, 0) && ready(b, 1) && ready(b, 2) }, "Three comes back again")
        },
        function() { pause(300) },
        function() {
            same(names(b), "One,Three,B", "to b, where the window it was in went")
            same(names(c) + " " + names(d), "C Two", "and to no other")
            // A pane, whose tab goes to another window after it closed.
            other = sid(leaves(d, 0)[0])
            root(d, 0).closePane(leaves(d, 0)[1])
            until(function() { return leaves(d, 0).length === 1 && closed() === "pane" }, "a pane of Two closed")
        },
        function() {
            same(app.moveTab(d, ids[1], c, 0, null, true), "ok", "Two to c")
            same(app.windows.indexOf(d), -1, "its window closed")
            same(closed(), "pane", "the pane still kept")
            app.reopenClosedTab()
            until(function() { return leaves(c, 0).length === 2 && ready(c, 0) }, "the pane comes back")
        },
        function() { pause(300) },
        function() {
            same(names(c), "Two,C", "to its tab, in c")
            same(sid(leaves(c, 0)[0]), other, "beside the pane that stayed")
            same(closed(), "", "nothing left to reopen")
            same(app.windows.length, 2, "two windows")
        }
    ]
}
