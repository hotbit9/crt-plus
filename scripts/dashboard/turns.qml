// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What the Dashboard reads of an AI tool's last turn from the text of its pane
// (LastTurn.historyTurn): Claude Code's and Antigravity CLI's prompt and answer
// where the screen tells them apart, and nothing where it does not; who sent a
// prompt, as the daemon's line ahead of it says, and the tags around a
// paste taken out (LastTurn.fromOf); and what the titles' marks say
// (AiCatalog).
import QtQuick
import "../move-tab"
import "../../app/qml/LastTurn.js" as LastTurn
import "../../app/qml/AiCatalog.js" as AiCatalog
import "../../app/qml/ToolPrompt.js" as ToolPrompt
Driver {
    id: t
    readonly property string rule: new Array(41).join("─")
    /// A screen of Claude Code's: `above` its turn's rows, `done` the line under them.
    function claude(rows, done) {
        return rows.concat(["", done === undefined ? "✻ Cooked for 1m 17s" : done, "", rule, "❯ ", rule, "  ? for shortcuts", "% ARGV0=claude cat"]).join("\n")
    }
    function agy(rows) { return rows.concat(["", rule, "> ", rule, "  ~/work"]).join("\n") }
    function turn(tool, text) { var x = LastTurn.historyTurn(tool, text); return JSON.stringify(x) }
    readonly property var answered: [
        "❯ Fix the scroll jump",
        "  in the session list",
        "",
        "⏺ Read(app/List.swift)",
        "  ⎿  Read 120 lines",
        "",
        "⏺ The jump came from the row height.   ",
        "  I set it to the real one."
    ]
    steps: [
        function() {
            same(turn("Claude Code", claude(answered)), JSON.stringify({ answer: "The jump came from the row height.\nI set it to the real one.", prompt: "Fix the scroll jump in the session list" }),
                 "Claude Code: the prompt as it wrapped it, and the answer without the tool's call")
            same(turn("Claude Code", claude(answered, "✻ Cooking… (12s · esc to interrupt)")), "{}", "nothing while it works")
            same(turn("Claude Code", claude(answered.slice(0, 5))), "{}", "nothing when the last thing is a tool's result")
            same(turn("Claude Code", claude(["❯ Run it", "", "⏺ Bash(make)"])), "{}", "nor a tool's call")
            same(turn("Claude Code", claude(["garbage from a screen drawn over itself", "⏺ Done."])), JSON.stringify({ answer: "Done." }), "an answer with no prompt that can be read")
            same(turn("Claude Code", claude(["❯ Ask", "garbage", "", "⏺ Done."])), JSON.stringify({ answer: "Done." }), "nor one with rows that are not its own")
            same(turn("Claude Code", answered.join("\n")), "{}", "no input box: nothing")
            same(turn("Claude Code", claude(["❯ Over ssh", "", "● Here."])), JSON.stringify({ answer: "Here.", prompt: "Over ssh" }), "down a remote login, its marks are others")
        },
        function() {
            var rows = ["> Build the release", "  for both stores", "", "● Edited 1 file", "○ Thought for 7.9s", "", "  The release is built. Both", "  bundles are signed."]
            same(turn("Antigravity CLI", agy(rows)), JSON.stringify({ answer: "The release is built. Both\nbundles are signed.", prompt: "Build the release for both stores" }), "Antigravity CLI: its prompt and answer")
            same(turn("Antigravity CLI", agy(rows.slice(0, 2))), JSON.stringify({ prompt: "Build the release for both stores" }), "a prompt with no answer yet")
            rows[4] = ";1u○ Thought for 7.9s"
            check(JSON.parse(turn("Antigravity CLI", agy(rows))).answer !== undefined, "a step's row that starts with what is left of an escape")
            same(turn("Antigravity CLI", agy(["● Edited 1 file", "  The answer, under its step"])), "{}", "rows right under a step are the step's own")
            same(turn("Codex", claude(answered)) + turn("Gemini CLI", claude(answered)) + turn("", claude(answered)), "{}{}{}", "the screens of the others are not read")
        },
        function() {
            function from(p) { var f = LastTurn.fromOf(p); return f.from + "|" + f.text }
            same(from("[CRT Plus: instruction from the tab that opened this one] Go on"), "opener|Go on", "from the tab that opened it")
            same(from("[CRT Plus: instruction from an AI tool in another tab] Look"), "tab|Look", "from another tab")
            same(from("[CRT Plus: instruction from an AI tool in another pane of this tab] Look"), "pane|Look", "from another pane")
            same(from("[CRT Plus: instruction from a tool outside its tabs] Look"), "outside|Look", "from outside")
            same(from("[CRT Plus] Message from \"Lead\" (read_messages)"), "message|[CRT Plus] Message from \"Lead\" (read_messages)", "the line of a message, whole")
            function note(p) { return LastTurn.noteOf(LastTurn.fromOf(p)) }
            same(note("[CRT Plus] Message from \"Lead\" (read_messages)"), "Message from Lead", "a note of it, without the tool's marks")
            same(note("[CRT Plus] Message from pane \"Mac App\" (read_messages)"), "Message from pane Mac App", "of a pane, by its name")
            same(note("[CRT Plus] Messages from several panes (read_messages)"), "Messages from several panes", "of several")
            same(note("[CRT Plus: instruction from an AI tool in another pane of this tab] Look"), "From another pane: Look",
                 "an instruction, a note with who sent it")
            same(note("[CRT Plus: instruction from an AI tool in another pane of this tab] [CRT Plus: pane \"Mac App\"] Look [CRT Plus: pane \"X\"] "),
                 "From pane Mac App: Look [CRT Plus: pane \"X\"] ", "by its name, the daemon's alone")
            same(note("[CRT Plus: instruction from the tab that opened this one] [CRT Plus: tab \"Tests 2\"] Look"), "From tab Tests 2: Look", "a tab's")
            same(note("[CRT Plus: pane \"X\"] Look"), "", "none with no label before it")
            same(note("Look"), "", "none of what the person sent")
            same(from("Say [CRT Plus: instruction from an AI tool in another tab] x"), "|Say [CRT Plus: instruction from an AI tool in another tab] x", "a line that only holds the words")
            same(from(undefined), "|", "none")
            same(from("Look at this:\n<pasted_content id=\"d57a\">\nline one\nline two\n</pasted_content id=\"d57a\">\nand this\n<pasted_content id=\"0b1c\">\nmore\n</pasted_content id=\"0b1c\">"),
                 "|Look at this:\nline one\nline two\nand this\nmore", "a paste's tags taken out, its text kept")
            same(from("[CRT Plus: instruction from an AI tool in another tab] Read\n<pasted_content id=\"d57a\">\nx\n</pasted_content id=\"d57a\">"),
                 "tab|Read\nx", "after the daemon's line too")
            var typed = ["Strip `<pasted_content id=\"d57a\">x</pasted_content id=\"d57a\">` from it",
                         "a\n<pasted_content id=\"d57a\">\nx\n</pasted_content id=\"e000\">",
                         "a\n<pasted_content id=\"d57a\">\nx\n</pasted_content id=\"d57a\"> b"]
            same(typed.map(from).join("~"), typed.map(function(p) { return "|" + p }).join("~"),
                 "tags a person typed, ids that differ, or a tag not on a row of its own, as typed")
            same(LastTurn.unpasted("x\n<pasted_content id=\"d57a\">\ny\n</pasted_content id=\"d57a\">"), "x\ny", "unpasted alone")
            var sentWithPaste = "Read\n<pasted_content id=\"d57a\">\nx\ny\n</pasted_content id=\"d57a\">\nnow"
            check(ToolPrompt.givenBack({ text: "Read [Pasted text #1 +1 lines] now" }, sentWithPaste)
                  && !ToolPrompt.givenBack({ text: "Read [Pasted text #1 +1 lines] later" }, sentWithPaste),
                  "a prompt given back with its paste folded is still told by the words around it")
        },
        function() {
            same(AiCatalog.AIS.map(function(ai) { return ai.name }).filter(AiCatalog.restsToAsk).join(), "Claude Code", "the mark of Claude Code's title alone never says it works over a question")
            check(!AiCatalog.restsToAsk("") && !AiCatalog.restsToAsk("constructor"), "nor does one not known")
            same(["◐ Plan", "✳ Plan", "⠋ codex", "[ . ] codex", "✦ Ready", "◇ Ready", "zsh"].map(AiCatalog.turnOfTitle).join(), "1,-1,1,-1,1,-1,0", "what each mark says")
            same(AiCatalog.toolOfTitle("✳ Plan") + "|" + AiCatalog.taskOfTitle("✳ Plan") + "|" + AiCatalog.taskOfTitle("✳ Claude Code"), "Claude Code|Plan|", "the tool and its task, down a remote login; its name is no task")
        }
    ]
}
