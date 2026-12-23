// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Clear History keeps the terminal's modes, with the daemon itself
// (WITH_DAEMON), over two launches. A program sets them, on the main screen
// and then on the alternate one, and goes on running, reading lines: those
// that start with "o:" it prints as a printf format, the others as cat -v
// shows them. The pane's history is cleared, and at the next launch, which
// the daemon kept the program for, each mode still holds: bracketed paste,
// cursor keys, mouse reporting, the cursor's shape, the scroll region and
// origin, autowrap, insert and new-line modes, the second character set, and
// the main screen kept under the alternate one. A program's title is not
// checked: a relaunch keeps none, history or not (Session::setUserTitle).
// With CLEARMODES_NOCLEAR set, nothing is cleared: the same checks after a
// relaunch alone, which shows they see the modes.
import QtQuick
Driver {
    id: t
    patience: 30000
    readonly property bool noClear: probe.env("CLEARMODES_NOCLEAR") !== ""
    property var a
    property var leaf
    function done(text) { say(t.failures ? "FAILED: " + t.failures : text); t.patience = 20000; probe.quit(); until(function() { return false }, "the quit") }
    function text() { return probe.historyOf(session(leaf)) }
    function has(what) { return text().indexOf(what) >= 0 }
    function count(what) { return text().split(what).length - 1 }
    // A line for the program; it reads it once its newline comes.
    function line(s) { type(leaf, s + "\n") }
    property int asked: 0
    // Sends `s`, then the program's reading it: a marker after it shows, on
    // a row of its own. The step after it checks what it did.
    function send(s) {
        line(s)
        var mark = "mark-" + (++asked)
        line("o:\\r\\n" + mark)
        until(function() { return has(mark) }, "the program read " + mark)
    }

    readonly property string program: [
        "stty -echo -onlcr",
        "printf 'main-marker\\n'",
        "printf '\\e[?2004h\\e[?1h\\e=\\e[?1000h\\e[?1006h\\e[?1004h\\e[4 q\\e)0'",
        "printf '\\e[?1049h'",
        "printf 'alt-marker'",
        "printf '\\e[3;20r\\e[?6h\\e[?7l\\e[4h\\e[20h'",
        "printf 'ready-marker'",
        "while IFS= read -r l; do case $l in o:*) printf \"${l#o:}\";; *) printf '%s' \"$l\" | cat -v; printf '\\n';; esac; done"
    ].join("\n") + "\n"

    property int cols: 0
    readonly property var checks: [
        function() {
            check(has("alt-marker") && has("ready-marker"), "the alternate screen as it was")
            same(display(leaf).keyboardCursorShape, 1, "the cursor's shape: underline")
            check(display(leaf).terminalUsesMouse, "the program has the mouse")
            probe.copyText("pasted")
            display(leaf).pasteClipboard()
            send("")
        },
        function() {
            check(has("^[[200~pasted^[[201~"), "a paste bracketed")
            display(leaf).simulateKeyPress(Qt.Key_Up, 0, true, 0, "")
            send("")
        },
        function() {
            check(has("^[OA"), "the cursor keys the program's: up as ESC O A")
            display(leaf).simulateMousePress(20, 20, Qt.LeftButton, Qt.LeftButton, 0)
            display(leaf).simulateMouseRelease(20, 20, Qt.LeftButton, 0, 0)
            send("")
        },
        function() {
            check(has("^[[<0;"), "a click reported as SGR")
            // The scroll region and origin: row 1 is the region's top, row 3.
            send("o:\\e[1;1HORIGIN")
        },
        function() {
            var rows = text().split("\n"), at = -1
            for (var i = 0; i < rows.length; i++) if (rows[i].indexOf("ORIGIN") === 0) at = i
            same(at, 2, "origin mode in the region from row 3")
            // Autowrap off: a line longer than the screen stays on its row.
            cols = leaf.terminal.screenColumns()
            var w = ""
            for (var j = 0; j < cols + 10; j++) w += "W"
            send("o:\\e[?6l\\e[23;1H" + w)
        },
        function() {
            same(count("W"), cols, "no wrap: the row keeps " + cols + " of " + (cols + 10))
            send("o:\\e[24;1HABCDEF\\e[24;1HX")
        },
        function() {
            check(has("XABCDEF"), "insert mode")
            // New-line mode: a line feed goes back to the first column too.
            send("o:\\e[21;5HL1\\nL2")
        },
        function() {
            check(has("\nL2"), "new-line mode")
            // The second character set: shifted out, q is a line.
            send("o:\\x0eq\\x0f")
        },
        function() {
            check(has("\u2500"), "the line-drawing set in G1")
            send("o:\\e[?1049l")
        },
        function() {
            check(has("main-marker") && !has("alt-marker"), "the main screen back from under the alternate one")
            done("PASSED")
        }
    ]

    steps: probe.env("MOVETAB_LAUNCH") === "2" ? later : first
    property var first: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            leaf = leaves(a, 0)[0]
            // Run by a copy of zsh with a name of its own, as a shell in front
            // gives the profile's cursor back; signed again, as macOS stops a
            // copy of its own program.
            probe.run("cat > \"$HOME/modes.zsh\" <<'XXX'\n" + program + "XXX\ncp /bin/zsh \"$HOME/modes-program\" && codesign -f -s - \"$HOME/modes-program\"")
            type(leaf, "~/modes-program ~/modes.zsh\n")
            until(function() { return has("ready-marker") }, "the program's modes set")
        },
        function() { pause(500) },
        function() {
            if (noClear) return
            nativeAlert.answerWith(true, 0, "")
            tabsOf(a).clearPaneHistory(leaf.terminal)
            nativeAlert.answerWith(false, 0, "")
            pause(1000)
        },
        function() { done("first launch done") }
    ]
    property var later: [
        function() { until(function() { return app.windows.length > 0 || app.restoreDialogLoader.active }, "the layout, or the question") },
        function() {
            if (app.restoreDialogLoader.active) app.restoreDialogLoader.item.restoreRequested()
            until(function() { a = app.windows[0]; return !!a && ready(a, 0) && probe.historyOf(session(leaves(a, 0)[0])).indexOf("ready-marker") >= 0 }, "the pane back")
        },
        function() { pause(2000) },
        function() { leaf = leaves(a, 0)[0] }
    ].concat(checks)
}
