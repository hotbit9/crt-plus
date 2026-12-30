// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The arrow keys at a new shell's first prompt, with the daemon itself
// (WITH_DAEMON): they move the cursor, in each of several shells opened one
// after another, and are not echoed. A shell quick to its first prompt sets
// the terminal's modes for its line editor within moments of its start, and
// the app must not set others over them (PersistentPty::start), however late it
// comes to hear that the shell runs: here it is busy meanwhile. cocoa only.
import QtQuick
Driver {
    id: t
    patience: 30000
    readonly property int shells: 8
    property var a
    property int n: 0
    // Busy for a second from `interval` ms into the start of a tab's shell,
    // which waits for the daemon in an event loop of its own.
    Timer {
        id: busy
        onTriggered: { var end = Date.now() + 1000; while (Date.now() < end) {} }
    }
    function here() { return leaves(a, n)[0] }
    function text() { return probe.historyOf(session(here())) }

    steps: [
        function() { a = app.windows[0]; a.width = 900; a.height = 600; probe.activate(a) },
        function() { until(function() { return ready(a, n) && text().trim() !== "" }, "shell " + (n + 1) + ", its prompt") },
        function() { pause(500) },
        function() {
            type(here(), "print ac")
            display(here()).simulateKeyPress(Qt.Key_Left, 0, true, 0, "")
            type(here(), "b")
            until(function() { return /print a\S*b/.test(text()) }, "typed in it")
        },
        function() { pause(200) },
        function() {
            var line = text().split("\n").filter(function(l) { return l.indexOf("print a") >= 0 })[0] || ""
            check(/print abc\s*$/.test(line), "shell " + (n + 1) + ": Left moved the cursor (" + line.trim() + ")")
            if (++n < shells) { busy.interval = n; busy.start(); tabsOf(a).addTab(); t._at -= 5 }
        }
    ]
}
