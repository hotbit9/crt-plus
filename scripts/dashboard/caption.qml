// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's Chat View shows what its AI tool draws under its prompt
// as one dim line under the box, read from the screen: the tool a stand-in
// for Claude Code (ai-standin.zsh), which draws under the rule below its
// prompt what the test gives it, as Claude Code draws its mode, the agents of
// its session and the context left there. Two agents at work and 6% left:
// "▸ 2 agents working · paul: …" and "6% until auto-compact", the latter in
// the color of a question waiting; a click opens the agents' list above it,
// a row each, and another closes it; ↓ on the box's last line gives it the
// keyboard, where Return opens the list, Space closes it, Escape goes back to
// the box. One agent and
// 40% left: its name and what it does, the 40% dim. Background tasks alone:
// their count, nothing to open. A footer it does not know, or the tool's
// prompt not drawn: no line, the box at its place. Then Codex's footer, and
// Claude Code's of its older versions, read as they are drawn. With no
// daemon. cocoa only.
import QtQuick
import "../../app/qml/ToolFooter.js" as ToolFooter
DashboardDriver {
    id: t
    readonly property string aiId: "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee"
    property var ai: null
    property var view: null
    property real boxBottom: 0
    property int answers: 0

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }
    function caption() { return named(view, "repliesCaption") }
    function shown() { var c = caption(); return !!c && c.visible }
    function work() { var w = named(view, "repliesCaptionWork"); return w && w.visible ? w.text : "" }
    function leftText() { var l = named(view, "repliesCaptionLeft"); return l && l.visible ? l.text : "" }
    function agentRows() {
        var rows = all(view, function(i) { return i.objectName === "repliesCaptionAgent" && i.visible }, false)
        rows.sort(function(x, y) { return x.mapToItem(view, 0, 0).y - y.mapToItem(view, 0, 0).y })
        return rows.map(function(i) { return i.text }).join(" | ")
    }
    function footerFile(text) {
        probe.run("printf '%s' '" + text.replace(/'/g, "'\\''") + "' > ~/.claude/standin-" + aiId + ".footer")
    }
    function ask() {
        answers++
        view.promptBox.text = "quick " + answers
        probe.key(a, Qt.Key_Return)
    }
    function answered() {
        return all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible && i.text === "Answer " + answers + ": quick " + answers }, true).length > 0
    }
    function clickItem(win, item) {
        var p = item.mapToItem(null, item.width / 2, item.height / 2)
        probe.mouse(win, 1, p.x, p.y)
        probe.mouse(win, 0, p.x, p.y)
        probe.mouse(win, 2, p.x, p.y)
    }
    function press(characters, bare, code, held) { probe.press(a, characters, bare, code, held) }
    function promptBottom() { var p = named(view, "repliesPromptArea"); return p.mapToItem(view, 0, p.height).y }
    readonly property string rule: "────────────────────────────────────────"
    readonly property string twoAgents: "  ⏵⏵ auto mode on · 2 background tasks · ↓ to manage                    6% until auto-compact\n\n"
        + "  ⏺ main\n"
        + "  ◯ paul  Writing status to prompt-status.txt                 2h 2m 42s · ↓ 184.2k tokens\n"
        + "  ◯ rio  Reading the session list                               3m 1s · ↓ 12.0k tokens\n"

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 0 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view.promptBox.activeFocus }, "its Chat View, the box with the keyboard")
        },
        function() { pause(2500) },
        function() {
            check(!shown(), "nothing under the box before the tool draws its prompt")
            boxBottom = promptBottom()
            // ---- two agents at work, 6% left
            footerFile(twoAgents)
            ask()
            until(function() { return answered() && shown() }, "answered, a line under the box")
        },
        function() {
            same(work(), "2 agents working · paul: Writing status to prompt-status.txt", "the agents at work, the first's work")
            same(leftText(), "6% until auto-compact", "the context left")
            same("" + named(view, "repliesCaptionLeft").color, "" + view._waitColor, "in the color of a question waiting, at 6%")
            same("" + named(view, "repliesCaptionWork").color, "" + view._faintColor, "the rest dim")
            check(promptBottom() < boxBottom - 8, "the box raised over it: " + promptBottom() + " / " + boxBottom)
            same(caption().Accessible.name, "2 agents working · paul: Writing status to prompt-status.txt · 6% until auto-compact", "its name for VoiceOver")
            same(agentRows(), "", "the agents' list closed")
            // ---- a click opens the list
            clickItem(a, caption())
            until(function() { return agentRows() !== "" }, "the list open")
        },
        function() {
            same(agentRows(), "paul: Writing status to prompt-status.txt — 2h 2m 42s · ↓ 184.2k tokens | "
                 + "rio: Reading the session list — 3m 1s · ↓ 12.0k tokens", "a row an agent, the session itself left out")
            var rows = all(view, function(i) { return i.objectName === "repliesCaptionAgent" && i.visible }, false)
            check(rows.length > 0 && rows[0].mapToItem(view, 0, 0).y < named(view, "repliesCaptionWork").mapToItem(view, 0, 0).y, "above the line")
            clickItem(a, named(view, "repliesCaptionWork"))
            until(function() { return agentRows() === "" }, "closed with another click")
        },
        function() {
            // ---- the keyboard: ↓ from the box, then Return
            view.promptBox.text = "a draft\nof two lines"
            view.promptBox.cursorPosition = 2
            press("\uf701", "\uf701", 125, 0)
            pause(200)
        },
        function() {
            check(view.promptBox.activeFocus && view.promptBox.cursorPosition > 7, "↓ on the first line: the box keeps the keyboard, the cursor a line down")
            press("\uf701", "\uf701", 125, 0)
            pause(200)
        },
        function() {
            check(caption().activeFocus, "↓ on the last line: the line in focus")
            same(view.promptBox.text, "a draft\nof two lines", "the text kept")
            view.promptBox.text = ""
            press("\r", "\r", 36, 0)
            until(function() { return agentRows() !== "" }, "Return: the list open")
        },
        function() {
            press(" ", " ", 49, 0)
            until(function() { return agentRows() === "" }, "Space: closed")
        },
        function() {
            press("\u001b", "\u001b", 53, 0)
            until(function() { return view.promptBox.activeFocus }, "Escape: the box again")
        },
        function() {
            // ---- one agent, 40% left
            footerFile("  ⏵⏵ auto mode on · 1 background task · ↓ to manage        40% until auto-compact\n\n  ⏺ main\n"
                       + "  ◯ gui  Running the tests                     12s · ↓ 1.1k tokens\n")
            ask()
            until(function() { return answered() && leftText() === "40% until auto-compact" }, "read again")
        },
        function() {
            same(work(), "gui: Running the tests", "one agent: its name and its work")
            same("" + named(view, "repliesCaptionLeft").color, "" + view._faintColor, "dim at 40%")
            // ---- background tasks alone
            footerFile("  ⏵⏵ auto mode on · 3 background tasks · ↓ to manage\n")
            ask()
            until(function() { return answered() && work() === "3 background tasks" }, "their count")
        },
        function() {
            same(leftText(), "", "no context said, none shown")
            check(caption().Accessible.role !== Accessible.Button, "nothing to open: not a button")
            clickItem(a, caption())
            pause(200)
        },
        function() {
            same(agentRows(), "", "a click opens nothing")
            // ---- a footer it does not know: nothing
            footerFile("  ⏵⏵ auto mode on (shift+tab to cycle)                    new task? /clear\n  ◐ something else\n")
            ask()
            until(function() { return answered() && !shown() }, "no line")
        },
        function() {
            same(promptBottom(), boxBottom, "the box back at its place")
            // ---- the tool's prompt not drawn: nothing either
            view.readFooter("❯ Select model\n  1. One\n  2. Two\n  6% until auto-compact\n")
            check(!shown(), "no rule below a prompt: nothing")
            view.readFooter("Answer: 6% until auto-compact\n" + rule + "\n❯ \n" + rule + "\n  ? for shortcuts\n")
            check(!shown(), "what the conversation says above the prompt: not read")
            // ---- Codex's and Claude Code's older footers
            var codex = ToolFooter.read("Codex", "› Ask Codex\n\n  2 background terminals running · /ps to view · /stop to close\n  ⏎ send   ⌃J newline   ⌃T transcript   87% context left\n")
            same(JSON.stringify(ToolFooter.caption("Codex", codex)), '{"work":"2 background terminals","left":"87% context left"}', "Codex's")
            var older = ToolFooter.read("Claude Code", "╭" + rule + "╮\n│ > │\n╰" + rule + "╯\n  ? for shortcuts            Context left until auto-compact: 9%\n")
            same(JSON.stringify(ToolFooter.caption("Claude Code", older)), '{"work":"","left":"9% until auto-compact"}', "Claude Code's older")
            same(ToolFooter.read("Copilot CLI", twoAgents), null, "none for a tool whose footer is not known")
        }
    ]
}
