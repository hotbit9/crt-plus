// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Clear History of one pane, with the daemon itself (WITH_DAEMON), over two
// launches. A tab of two panes, each with a history: Cancel on the second
// asks and changes nothing; on the first the history goes, its screen stays
// and its program goes on, the other pane's history untouched. At the next
// launch, which the daemon kept the sessions for, the first pane's history
// is still gone and the second's all there.
// With CLEARHIST_OLD set, the app has a daemon that cannot clear its copy
// (the stand-in, not granting CAP2_CLEAR_HISTORY): it says so, asks nothing,
// and clears nothing, nor at the next launch.
import QtQuick
Driver {
    id: t
    patience: 30000
    readonly property bool old: probe.env("CLEARHIST_OLD") !== ""
    readonly property string question: "Clear this pane's history?"
    readonly property int lines: 300
    property var a
    function done(text) { say(t.failures ? "FAILED: " + t.failures : text); t.patience = 20000; probe.quit(); until(function() { return false }, "the quit") }
    function text(j) { return probe.historyOf(session(leaves(a, 0)[j])) }
    function has(j, what) { return text(j).indexOf(what) >= 0 }
    // The first row pane j's loop printed, and its last, still on the screen.
    function oldest(j) { return "old-1-" + j + "\n" }
    function newest(j) { return "old-" + lines + "-" + j + "\n" }

    steps: probe.env("MOVETAB_LAUNCH") === "2" ? later : first
    property var first: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { root(a, 0).split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a split tab") },
        function() {
            for (var j = 0; j < 2; j++)
                type(leaves(a, 0)[j], "for i in $(seq 1 " + lines + "); do echo old-$i-" + j + "; done; echo screen-" + j + "\n")
            until(function() { return has(0, "\nscreen-0") && has(1, "\nscreen-1") && has(0, oldest(0)) && has(1, oldest(1)) }, "both histories")
        },
        function() {
            var tabs = tabsOf(a)
            nativeAlert.taken()
            if (old) {
                check(!leaves(a, 0)[0].terminal.canClearHistory(), "a daemon that cannot clear: it is known")
                nativeAlert.answerWith(true, 0, "")
                tabs.clearPaneHistory(leaves(a, 0)[0].terminal)
                same(nativeAlert.taken().join(), question, "told, not asked: one message")
                check(has(0, oldest(0)), "nothing cleared")
                done("first launch done")
                return
            }
            check(leaves(a, 0)[0].terminal.canClearHistory(), "the daemon can clear")
            nativeAlert.answerWith(false, 0, "")
            tabs.clearPaneHistory(leaves(a, 0)[1].terminal)
            same(nativeAlert.taken().join(), question, "asked first")
            check(has(1, oldest(1)), "Cancel: the history all there")
            nativeAlert.answerWith(true, 0, "")
            tabs.clearPaneHistory(leaves(a, 0)[0].terminal)
            same(nativeAlert.taken().join(), question, "asked, then cleared")
            check(!has(0, oldest(0)), "the first pane's history gone")
            check(has(0, newest(0)) && has(0, "\nscreen-0"), "its screen as it was")
            check(has(1, oldest(1)) && has(1, newest(1)), "the other pane's history untouched")
            nativeAlert.answerWith(false, 0, "")
            type(leaves(a, 0)[0], "echo after-0\n")
            until(function() { return has(0, "\nafter-0") }, "its program going on")
        },
        function() { pause(1500) },
        function() {
            check(!has(0, oldest(0)), "still gone after more output")
            done("first launch done")
        }
    ]
    property var later: [
        function() { until(function() { return app.windows.length > 0 || app.restoreDialogLoader.active }, "the layout, or the question") },
        function() {
            if (app.restoreDialogLoader.active) app.restoreDialogLoader.item.restoreRequested()
            until(function() { a = app.windows[0]; return !!a && leaves(a, 0).length === 2 && ready(a, 0) && has(1, oldest(1)) }, "the tab, the other pane's history back")
        },
        function() { pause(2000) },
        function() {
            if (old) {
                check(has(0, oldest(0)), "nothing cleared at the next launch either")
                done("PASSED")
                return
            }
            check(has(1, oldest(1)) && has(1, newest(1)), "the other pane's history all there")
            check(!has(0, oldest(0)), "the cleared history still gone")
            check(has(0, "\nscreen-0") && has(0, "\nafter-0"), "the cleared pane's screen back")
            same(text(0).split("\nscreen-0\n").length, 2, "its rows once, not again as history")
            done("PASSED")
        }
    ]
}
