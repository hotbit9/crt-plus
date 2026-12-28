// Copyright (c) 2026 Alex Fabri / https://crtplus.fromhelloworld.com / https://github.com/hotbit9
//
// What is typed in a pane's Chat View box goes with it to the terminal: as
// the view goes, into the AI tool's own prompt as a paste, its picture as a
// picture, and no Return, the box emptied. While the tool's prompt is not
// drawn taking keys (none drawn yet, or a menu of the tool's naming its
// keys), nothing goes to the tool and the box has the text again as the view
// shows, its caret at its end. And back: what is typed in the tool's prompt
// goes into the box as the view shows, taken out of the prompt with one
// Backspace a character and two more, its caret at its end; the box's own
// draft back from there with its picture, which goes again as the view goes
// again, once. With the cursor before the end of what is typed, nothing is
// taken or sent. The tool is ai-standin.zsh, drawing its prompt as Claude
// Code's box, which writes all it reads to a file. With no daemon. cocoa
// only.
import QtQuick
import "../../app/qml/PictureMarks.js" as PictureMarks
DashboardDriver {
    id: t
    readonly property string aiId: "99999999-aaaa-4bbb-8ccc-dddddddddddd"
    property var ai: null
    property string shot: ""
    property string readWas: ""

    function standinRead() { return probe.run("cat ~/.claude/standin-" + aiId + ".input") }
    /// What the stand-in read since `readWas`, its paste marks and escapes shown.
    function readSince() { return standinRead().substring(readWas.length).replace(/\u001b\[200~/g, "{").replace(/\u001b\[201~/g, "}").replace(/\n/g, "⏎").replace(/\x7f/g, "⌫").replace(/\u001b/g, "⎋") }
    function backspaces(n) { return new Array(n + 1).join("⌫") }
    /// The tool's prompt's rows as drawn, from its mark to the rule under
    /// it, its faint text left out.
    function toolPrompt() {
        var screen = ai.terminal.styledScreen(), rows = [], r = screen.lines.length - 1
        while (r > 0 && !/^❯/.test(screen.lines[r])) r--
        for (; r < screen.lines.length && !/^─{20,}/.test(screen.lines[r]); r++) {
            var line = screen.lines[r], style = screen.styles[r], plain = ""
            for (var i = 0; i < line.length; i++)
                if (((style.charCodeAt(i) - 48) & 1) === 0) plain += line[i]
            rows.push(plain)
        }
        return rows.join("⏎").replace(/\s+$/, "")
    }
    function chatView(on) {
        ai.terminal.repliesOnly = on
    }
    function viewIn() { view = ai.terminal.repliesView; return !!view && view.shown && view.opacity === 1 }
    function viewOut() { return !ai.terminal.repliesView }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            shot = probe.run("printf %s \"$HOME\"") + "/shot.png"
            probe.run("printf 'png' > \"$HOME/shot.png\"")
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 300 0 pictures composer\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            chatView(true)
            until(viewIn, "its Chat View")
        },
        function() {
            // ---- the tool's prompt not drawn yet: kept, back in the box
            readWas = standinRead()
            view.promptBox.text = "early words"
            chatView(false)
            until(viewOut, "the terminal")
        },
        function() { pause(800) },
        function() {
            same(readSince(), "", "nothing to the tool, its prompt not drawn")
            same(ai.terminal.repliesDraft ? ai.terminal.repliesDraft.text : "none", "early words", "kept in the pane")
            chatView(true)
            until(viewIn, "the Chat View again")
        },
        function() {
            same(view.promptBox.text, "early words", "the box has it again")
            same(view.promptBox.cursorPosition, view.promptBox.text.length, "its caret at its end")
            same(ai.terminal.repliesDraft, null, "and the pane no longer")
            view.promptBox.text = "quick one"
            view.send()
            until(function() { return /Answer 1: quick one/.test(ai.terminal.recentText(40)) && toolPrompt() === "❯" }, "a turn answered, the tool's prompt drawn under it")
        },
        function() {
            // ---- to the terminal: into the tool's prompt, a picture with it, no Return
            readWas = standinRead()
            view.promptBox.text = "keep going "
            view.promptBox.cursorPosition = view.promptBox.text.length
            view.insertPaths([shot])
            view.promptBox.insert(view.promptBox.text.length, "and more")
            same(view.promptBox.text, "keep going " + PictureMarks.mark(1) + " and more", "a draft with a picture in the box")
            chatView(false)
            until(function() { return viewOut() && /and more\}$/.test(readSince()) }, "the draft in the tool's prompt")
        },
        function() { pause(1000) },
        function() {
            same(readSince(), "{keep going }{" + shot + "}<taken 1>{ and more}", "as pastes, the picture as one taken, no Return")
            same(ai.terminal.repliesDraft, null, "none kept in the pane")
            same(toolPrompt(), "❯ keep going [Image #1] and more", "drawn by the tool, its picture's mark in it")
            // ---- back: the box's own, its picture with it, once
            readWas = standinRead()
            chatView(true)
            until(function() { return viewIn() && view.promptBox.text !== "" }, "the Chat View again, its box with the draft")
        },
        function() { pause(600) },
        function() {
            same(view.promptBox.text, "keep going " + PictureMarks.mark(1) + " and more", "the box has it again, once")
            same(view.promptBox.cursorPosition, view.promptBox.text.length, "its caret at its end")
            same(readSince(), backspaces(30 + 2), "out of the tool's prompt: a Backspace for each character, two more")
            same(toolPrompt(), "❯", "the tool's prompt empty")
            readWas = standinRead()
            chatView(false)
            until(function() { return viewOut() && /and more\}$/.test(readSince()) }, "into the tool's prompt again")
        },
        function() { pause(1000) },
        function() {
            same(readSince(), "{keep going }{" + shot + "}<taken 2>{ and more}", "once more, its picture with it, once")
            same(ai.terminal.repliesDraft, null, "none kept in the pane")
            // ---- what is typed in the tool's prompt: into the box
            ai.terminal.sendKeys("\n")
            until(function() { return /Answer 2: keep going \[Image #2\] and more/.test(ai.terminal.recentText(40)) && toolPrompt() === "❯" }, "that prompt sent from the terminal, answered")
        },
        function() {
            readWas = standinRead()
            ai.terminal.sendKeys("typed there")
            until(function() { return toolPrompt() === "❯ typed there" }, "typed in the tool's prompt")
        },
        function() {
            chatView(true)
            until(function() { return viewIn() && view.promptBox.text !== "" }, "the Chat View, its box with it")
        },
        function() { pause(600) },
        function() {
            same(view.promptBox.text, "typed there", "in the box")
            same(view.promptBox.cursorPosition, view.promptBox.text.length, "its caret at its end")
            same(readSince(), "typed there" + backspaces(11 + 2), "out of the tool's prompt")
            same(toolPrompt(), "❯", "the tool's prompt empty")
            // ---- two lines of it
            view.promptBox.text = ""
            chatView(false)
            until(viewOut, "the terminal")
        },
        function() {
            readWas = standinRead()
            ai.terminal.sendKeys("\u001b[200~line A\nline B\u001b[201~")
            until(function() { return toolPrompt() === "❯ line A⏎  line B" }, "two lines in the tool's prompt")
        },
        function() {
            chatView(true)
            until(function() { return viewIn() && view.promptBox.text !== "" }, "the Chat View, its box with them")
        },
        function() { pause(600) },
        function() {
            same(view.promptBox.text, "line A\nline B", "both lines in the box")
            same(readSince(), "{line A⏎line B}" + backspaces(6 + 1 + 6 + 2), "out of the tool's prompt, the line break too")
            same(toolPrompt(), "❯", "the tool's prompt empty")
            // ---- the cursor before its end: nothing taken, nothing sent
            view.promptBox.text = ""
            chatView(false)
            until(viewOut, "the terminal")
        },
        function() {
            readWas = standinRead()
            ai.terminal.sendKeys("left alone\u001b[D")
            until(function() { return toolPrompt() === "❯ left alone" && ai.terminal.styledScreen().cursorIndex === 2 + 9 }, "typed in the tool's prompt, the cursor one back")
        },
        function() {
            chatView(true)
            until(viewIn, "the Chat View")
        },
        function() { pause(1000) },
        function() {
            same(view.promptBox.text, "", "the box empty")
            same(readSince(), "left alone⎋[D", "nothing sent to the tool")
            same(toolPrompt(), "❯ left alone", "still in the tool's prompt")
            chatView(false)
            until(viewOut, "the terminal")
        },
        function() {
            // The arrow out of the stand-in's line, the cursor at the end again.
            ai.terminal.sendKeys("\x7f\x7f\x7f")
            until(function() { return ai.terminal.styledScreen().cursorIndex === 2 + 10 }, "the cursor after it again")
        },
        function() {
            readWas = standinRead()
            chatView(true)
            until(function() { return viewIn() && view.promptBox.text !== "" }, "the Chat View, its box with it")
        },
        function() { pause(600) },
        function() {
            same(view.promptBox.text, "left alone", "the cursor at its end: in the box")
            same(readSince(), backspaces(10 + 2), "out of the tool's prompt")
            view.promptBox.text = ""
            // ---- a menu of the tool's open: kept
        },
        function() {
            chatView(true)
            until(viewIn, "the Chat View")
        },
        function() {
            view.promptBox.text = "/model"
            view.send()
            until(function() { return viewOut() && /Enter to confirm · Esc to exit/.test(ai.terminal.recentText(40)) }, "the tool's menu, in the terminal")
        },
        function() {
            readWas = standinRead()
            chatView(true)
            until(viewIn, "the Chat View over the menu")
        },
        function() { pause(600) },
        function() {
            same(readSince(), "", "nothing from under the menu, nothing sent")
            view.promptBox.text = "not into the menu"
            chatView(false)
            until(viewOut, "the terminal")
        },
        function() { pause(800) },
        function() {
            same(readSince(), "", "nothing to the tool while its menu names its keys")
            same(ai.terminal.repliesDraft ? ai.terminal.repliesDraft.text : "none", "not into the menu", "kept in the pane")
            chatView(true)
            until(viewIn, "the Chat View again")
        },
        function() {
            same(view.promptBox.text, "not into the menu", "the box has it again")
            same(view.promptBox.cursorPosition, view.promptBox.text.length, "its caret at its end")
        }
    ]
}
