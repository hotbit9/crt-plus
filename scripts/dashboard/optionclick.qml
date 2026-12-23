// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Option-click in a pane of a split, where Option alone is the pane's edge's
// (SplitPane's edgeGrip) until the press is known to be a click: in a Chat
// View, the click goes to what is under it, the prompt box's caret put where
// it was clicked, a word of it picked by a double click, a reply selected,
// the pane focused or not, and none of it reaches the terminal under the
// view; at a shell's prompt, the shell's cursor moves to the cell clicked,
// in the upper and the lower half of the pane, focused or not, its header
// shown or hidden; in a file's text, the caret moves to where it was
// clicked. The AI tool is ai-standin.zsh, which nothing is sent to.
// Clicks are the Mac's (Probe.clickInView), Option held as the Mac answers
// who asks (Probe.holdKeys). cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "77777777-8888-4999-8aaa-cccccccccccc"
    property var ai: null
    property var shell: null
    property var view: null
    property var box: null
    property string marker: ""
    property int column: 0

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }
    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    readonly property string replyText: "the pane keeps its session while a reply is read again."
    function body() {
        var b = all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible && i.text === replyText }, true)[0]
        return b ? named(b, "repliesBody") : null
    }
    /// An Option-click, `count` of them in a row, at (x, y) of `item`.
    function optionClick(item, x, y, count) {
        var p = item.mapToItem(null, x, y)
        probe.holdKeys(2)
        probe.clickInView(a, p.x, p.y, false, 2, count || 1)
    }
    /// The middle of character `i` of the prompt box.
    function inBox(i) {
        var r = box.positionToRectangle(i), n = box.positionToRectangle(i + 1)
        return Qt.point((r.x + n.x) / 2, r.y + r.height / 2)
    }
    /// The terminal under the view took nothing: not the keyboard, nothing picked.
    function terminalUntouched(what) {
        var d = display(ai)
        check(!d.activeFocus, what + ": the terminal under the view has no keyboard")
        check(!d.hasSelection(), what + ": nothing picked in it")
    }
    /// The shell's lines; the one of `marker`'s command, as typed.
    function lineOf(text) {
        var lines = probe.historyOf(session(shell)).split("\n").filter(function(l) { return l.indexOf(text) >= 0 })
        return lines.length ? lines[lines.length - 1] : ""
    }
    /// At the shell's prompt, on row `row` of its pane, `text` typed with no
    /// Return; then an Option-click on its column `column`, and a letter
    /// typed: the letter lands there.
    function atPrompt(row, what, focusShell, headerShown) {
        var tag = "q" + row + (focusShell ? "f" : "u") + (headerShown ? "h" : "n")
        return [
            function() {
                shell.paneHeaderShown = headerShown
                // The prompt on `row`: the screen cleared, `row` empty lines.
                type(shell, "clear; PS1='> '; for i in {1.." + row + "}; do echo; done\n")
                pause(600)
            },
            function() {
                marker = tag + "0123456789abcdefghijklmnopqrstuvwxyz"
                type(shell, "echo " + marker)
                until(function() { return lineOf(marker) !== "" }, what + ": the line typed")
            },
            function() {
                if (focusShell) root(a, 0).focusPane(shell)
                else root(a, 0).focusPane(ai)
                pause(200)
            },
            function() {
                // Column 20 of the line, on its row: the display is drawn
                // over the whole terminal, at a scale of its own, its cells
                // from its top left, the room after the last ones left over.
                // Option alone held.
                var d = display(shell), term = shell.terminal
                column = 20
                optionClick(term, (column + 0.5) * d.fontMetrics.width * term.width / d.width,
                            (row + 0.5) * d.fontMetrics.height * term.height / d.height, 1)
                pause(300)
            },
            function() { probe.holdKeys(0); type(shell, "Z"); pause(300) },
            function() {
                var line = lineOf(marker.substr(0, 6))
                var at = line.indexOf("Z")
                check(at >= column - 1 && at <= column + 1, what + ": the letter typed at the cell clicked, column "
                      + column + ", not at the end: \"" + line + "\" (" + at + ")")
                type(shell, "\u0015\n")
                pause(300)
            }
        ]
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1400; a.height = 860; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 300\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            root(a, 0).split(Qt.Vertical)
            until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell under it")
        },
        function() {
            // The AI tool's terminal is in the upper pane now.
            ai = leaves(a, 0)[0]
            shell = leaves(a, 0)[1]
            type(shell, "exec zsh -f\n")
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            box = view.promptBox
            put(100, -1, true, "what does the pane keep?")
            put(100, 101, false, replyText)
            until(function() { return !!body() }, "the cards")
        },
        // ---- the Chat View: the shell focused, then the AI pane
        function() {
            root(a, 0).focusPane(shell)
            box.text = "hello world again"
            box.cursorPosition = box.text.length
            pause(200)
        },
        function() { var p = inBox(3); optionClick(box, p.x, p.y, 1); pause(300) },
        function() {
            probe.holdKeys(0)
            check(box.activeFocus, "Option-click in the box: the box has the keyboard")
            same(box.cursorPosition, 3, "Option-click in the box: its caret where it was clicked")
            terminalUntouched("Option-click in the box")
            var p = inBox(8)
            optionClick(box, p.x, p.y, 2)
            pause(300)
        },
        function() {
            probe.holdKeys(0)
            same(box.selectedText, "world", "Option-double-click in the box: the word picked")
            terminalUntouched("Option-double-click in the box")
            box.deselect()
            var b = body()
            optionClick(b, b.width / 2, b.height / 2, 1)
            pause(300)
        },
        function() {
            probe.holdKeys(0)
            same(view.selectedCard, "100:101", "Option-click on a reply: selected")
            terminalUntouched("Option-click on a reply")
            // The AI pane focused now; the box once more.
            root(a, 0).focusPane(ai)
            box.cursorPosition = box.text.length
            pause(200)
        },
        function() { var p = inBox(13); optionClick(box, p.x, p.y, 1); pause(300) },
        function() {
            probe.holdKeys(0)
            same(box.cursorPosition, 13, "the pane focused: the caret where it was clicked")
            terminalUntouched("the pane focused")
            box.text = ""
        }
    ].concat(
        // ---- at a shell's prompt
        atPrompt(2, "the shell, upper half, unfocused, header shown", false, true),
        atPrompt(2, "focused", true, true),
        atPrompt(9, "lower half, focused", true, true),
        atPrompt(9, "lower half, header hidden, unfocused", false, false),
        [
            // ---- a file's text beside the shell: its caret where it was
            // clicked, the pane unfocused
            function() {
                shell.paneHeaderShown = true
                shell.split(Qt.Horizontal, { paneKind: "file", path: "", line: 1 }, true, false)
                until(function() { var l = leaves(a, 0); return l.length === 3 && !!l[2].fileView && !l[2].fileView.loading }, "an editor beside the shell")
            },
            function() { pause(500) },
            function() {
                probe.typeInEditor(a, "first line of text\nsecond line\n", 0)
                root(a, 0).focusPane(shell)
                pause(300)
            },
            function() {
                same(probe.editor(a).at, 31, "the editor's caret after what was typed")
                var f = leaves(a, 0)[2].fileView
                optionClick(f, f.width * 0.4, 12, 1)
                pause(400)
            },
            function() {
                probe.holdKeys(0)
                var e = probe.editor(a)
                check(e.at > 0 && e.at <= 18, "Option-click on the editor's first line: its caret there (" + e.at + ")")
                same(e.length, 0, "nothing picked")
                check(leaves(a, 0)[2].isFocused, "the editor's pane focused")
            }
        ])
}
