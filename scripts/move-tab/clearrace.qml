// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Clear History while a program prints without pause, with the daemon itself
// (WITH_DAEMON), over two launches. The program prints numbered lines, in
// bursts with no wait between their lines, while the pane's history is
// cleared five times. At the next launch, which the daemon kept the program
// for, the pane holds every line from the screen the last clear kept to the
// last one printed, each once and in order.
import QtQuick
Driver {
    id: t
    patience: 30000
    readonly property int last: 30000
    readonly property int clears: 5
    property var a
    property var leaf
    property int cleared: 0
    function done(text) { say(t.failures ? "FAILED: " + t.failures : text); t.patience = 20000; probe.quit(); until(function() { return false }, "the quit") }
    function text() { return probe.historyOf(session(leaf)) }
    // The numbers of the program's lines in the pane, in order.
    function numbers() {
        var out = [], rows = text().split("\n")
        for (var i = 0; i < rows.length; i++) {
            var m = /^n(\d+)\s*$/.exec(rows[i])
            if (m) out.push(parseInt(m[1]))
        }
        return out
    }

    readonly property string program: [
        "stty -echo",
        "IFS= read -r go",
        "i=0",
        "while (( i < " + last + " )); do for j in {1..100}; do (( i++ )); print \"n$i\"; done; sleep 0.02; done",
        "print done-marker",
        "IFS= read -r x"
    ].join("\n") + "\n"

    function clearOnce() {
        nativeAlert.answerWith(true, 0, "")
        tabsOf(a).clearPaneHistory(leaf.terminal)
        nativeAlert.answerWith(false, 0, "")
        if (++cleared === clears) {
            var kept = numbers()
            check(kept.length > 0, "the screen kept at the last clear")
            probe.run("echo " + (kept.length ? kept[0] : 0) + " > \"$HOME/first-kept\"")
        }
        pause(700)
    }

    steps: probe.env("MOVETAB_LAUNCH") === "2" ? later : first
    property var first: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            leaf = leaves(a, 0)[0]
            probe.run("cat > \"$HOME/numbers.zsh\" <<'XXX'\n" + program + "XXX")
            type(leaf, "zsh ~/numbers.zsh\n")
            pause(1500)
        },
        function() {
            type(leaf, "\n")
            until(function() { return /\nn\d+/.test(text()) }, "the first lines")
        },
        function() { pause(300) }
    ].concat([clearOnce, clearOnce, clearOnce, clearOnce, clearOnce]).concat([
        function() {
            check(text().indexOf("done-marker") < 0, "the clears while it printed")
            until(function() { return text().indexOf("done-marker") >= 0 }, "the last line")
        },
        function() { pause(1000) },
        function() { done("first launch done") }
    ])
    property var later: [
        function() { until(function() { return app.windows.length > 0 || app.restoreDialogLoader.active }, "the layout, or the question") },
        function() {
            if (app.restoreDialogLoader.active) app.restoreDialogLoader.item.restoreRequested()
            until(function() { a = app.windows[0]; return !!a && ready(a, 0) && probe.historyOf(session(leaves(a, 0)[0])).indexOf("done-marker") >= 0 }, "the pane back")
        },
        function() { pause(1000) },
        function() {
            leaf = leaves(a, 0)[0]
            var first = parseInt(probe.run("cat \"$HOME/first-kept\"")), got = numbers()
            var gaps = [], doubled = []
            for (var i = 1; i < got.length; i++) {
                if (got[i] === got[i - 1] + 1) continue
                if (got[i] <= got[i - 1]) doubled.push(got[i - 1] + ">" + got[i])
                else gaps.push(got[i - 1] + ">" + got[i])
            }
            check(got.length > 0 && got[0] <= first, "from the screen the last clear kept: " + got[0] + " <= " + first)
            same(got[got.length - 1], last, "to the last line")
            same(gaps.join(" "), "", "no line missing")
            same(doubled.join(" "), "", "no line twice")
            done("PASSED")
        }
    ]
}
