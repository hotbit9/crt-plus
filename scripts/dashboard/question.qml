// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A question of an AI tool's answered from its pane's Chat View: the question
// card (RepliesView), over a stand-in that asks as Antigravity CLI does
// (ai-standin.zsh's "chooses": "Which color do you pick?", Red, Green, Blue,
// Write-in...). The card shows the question and its options in Now's place,
// the one the tool's pointer is on marked, wherever the person put it in the
// terminal; the box takes nothing, and nothing typed there reaches the tool;
// the window bar's count says the pane needs the person. A click on an
// option moves the pointer from where it is, one arrow a key, then Return:
// the pick is the option clicked. ↑ from the box gives the card the
// keyboard: ↑ and ↓ move its choice, a digit too, sending nothing, Return
// takes it, and the box has the keyboard again once it is answered. The
// option for words: chosen, the tool's field for them opened, the box takes
// them, and its Return sends them, typed, seen there, then Return; Escape in
// the box closes that field, and Escape on the card skips the question, as
// Skip does. A question that changed since the card showed it gets no key.
// A menu with no numbers open in the terminal (as Copilot CLI's /model, drawn
// on the tool's screen) gets no card: Now says it is open there, and the box,
// locked, lets nothing typed or sent reach it. Claude Code's /model, numbered,
// gets one, with what it says over its list: that the pick lasts. cocoa only.
import QtQuick
import "../../app/qml/ToolQuestion.js" as ToolQuestion
DashboardDriver {
    id: t
    readonly property string aiId: "a9a9a9a9-1111-4222-8333-555555555555"
    property var ai: null
    property var view: null
    property int readWas: 0
    property int skipsWas: 0
    readonly property string pictures: probe.env("PICTURES")
    function windowRoot() { var r = a.contentItem; while (r.parent) r = r.parent; return r }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/question-" + name + ".png"
        windowRoot().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }
    function card() { return named(view, "repliesQuestion") }
    function cardShown() { var c = card(); return !!c && c.visible && view.question.options && view.question.options.length === 4 }
    function options() { return all(card(), function(i) { return i.objectName === "repliesQuestionOption" }, false) }
    function optionTitled(title) { return options().filter(function(o) { return o.title === title })[0] || null }
    /// What the stand-in read since `readWas` (ai-standin.zsh's input file).
    function readSince() { return probe.run("cat ~/.claude/standin-" + aiId + ".input").slice(readWas) }
    function markRead() { readWas = probe.run("cat ~/.claude/standin-" + aiId + ".input").length }
    function screen() { return ai.terminal.recentText(ai.terminal.screenLines()) }
    function times(text, part) { return text.split(part).length - 1 }
    function onScreen(text) { return screen().indexOf(text) >= 0 }
    function atRest() { return ai.terminal.aiState !== "working" && !view._works }
    function pressEscape() { probe.press(a, "\u001b", "\u001b", 53, 0) }
    /// A menu with no numbers drawn as Copilot CLI's /model is, its search box
    /// between rules under it and its key hints the screen's last row, the
    /// cursor at their end; menuGone() clears it.
    function drawMenu() {
        var rule = " " + "\u2500".repeat(40) + "\\r\\n"
        return drawOn(ai, "\\r\\033[J\\r\\n Select a model\\r\\n\\r\\n \u276f Stand-in \u2713\\r\\n   Stand-in 2\\r\\n"
                          + rule + " \u276f  Search models\u2026\\r\\n" + rule
                          + " \u2191/\u2193 to navigate \u00b7 enter to select \u00b7 esc to cancel")
    }
    function menuGone() { return drawOn(ai, "\\r\\033[8A\\033[J") }
    /// Claude Code's /model as it draws it (2.1.354), the cursor on the
    /// option pointed at; modelGone() clears it.
    function drawModel() {
        return drawOn(ai, "\\r\\033[J\\r\\n" + "\u2500".repeat(60) + "\\r\\n  Select model\\r\\n"
                          + "  Your pick is the default for new sessions. For other models, use --model.\\r\\n\\r\\n"
                          + "  \u276f 1.  Default (recommended) \u2714  Opus 5.6 \u00b7 For complex work and everyday tasks\\r\\n"
                          + "    2.  Opus 5.6                 For complex work and everyday tasks\\r\\n"
                          + "    \u25b8   More models\\r\\n\\r\\n  \u25d0 Medium effort (default) \u2190/\u2192 to adjust\\r\\n\\r\\n"
                          + "  \u2191/\u2193 to navigate \u00b7 s to use this session only \u00b7 enter to save \u00b7 esc to cancel"
                          + "\\033[6A\\033[3G")
    }
    function modelGone() { return drawOn(ai, "\\r\\033[5A\\033[J") }
    /// The middle of `item`, clicked, once it is in sight in the view.
    function clickOn(item, what) {
        if (!item) return check(false, what + ": there")
        var p = item.mapToItem(view, item.width / 2, item.height / 2)
        if (!check(p.x > 0 && p.y > 0 && p.x < view.width && p.y < view.height, what + ": in sight")) return false
        var w = item.mapToItem(null, item.width / 2, item.height / 2)
        probe.mouse(a, 1, w.x, w.y)
        probe.mouse(a, 0, w.x, w.y)
        probe.mouse(a, 2, w.x, w.y)
        return true
    }
    /// `prompt` sent from the box, the tool at rest, and its question shown.
    function asks(prompt) {
        return [
            function() { patience = 20000; until(atRest, "at rest before \"" + prompt + "\"") },
            function() { pause(600) },
            function() {
                same(tabsOf(a).agentsWaiting, 0, "the window bar: none needs you before")
                patience = 10000
                view.promptBox.forceActiveFocus()
                view.promptBox.text = prompt
                probe.key(a, Qt.Key_Return)
                until(cardShown, "\"" + prompt + "\": the question card")
            },
            function() { pause(300) }
        ]
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 700; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 8000 300 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view.promptBox.activeFocus }, "its Chat View, the box with the keyboard")
        }
    ].concat(asks("chooses a color"), [
        // ---- the card, the box locked; a click on an option, the pointer
        // moved in the terminal first
        function() {
            same(view.question.options.map(function(o) { return o.title }).join(", "), "Red, Green, Blue, Write-in...", "its options")
            same(view.question.text, "Question 1/1: Which color do you pick?", "its question")
            same(named(view, "repliesQuestionText").text, "Question 1/1: Which color do you pick?", "the question shown")
            check(!named(view, "repliesNow").visible, "in Now's place")
            check(options()[0].pointed && !options()[1].pointed, "the tool's pointer marked on Red")
            check(view.promptBox.readOnly && view.promptBox.placeholderText === "Answer Claude Code's question above", "the box takes nothing: " + view.promptBox.placeholderText)
            var skip = named(view, "repliesQuestionSkip")
            check(!!skip && skip.visible && skip.label === "Skip (esc)", "Skip, with its key: " + (skip ? skip.label : ""))
            picture("card")
            markRead()
            probe.press(a, "2", "2", 19, 0)
            probe.key(a, Qt.Key_Return)
            patience = 4000
            until(function() { return tabsOf(a).agentsWaiting === 1 }, "the window bar: one needs you")
        },
        function() {
            same(readSince(), "", "a digit and Return in the box reach no tool")
            check(cardShown(), "the question still waits")
            // The person moves the pointer in the terminal: two down, Blue.
            ai.terminal.sendKeys("\u001b[B\u001b[B")
            until(function() { return view.question.pointed === 2 && options()[2].pointed }, "the card follows the pointer: Blue")
        },
        function() {
            markRead()
            clickOn(optionTitled("Green"), "Green")
            until(function() { return onScreen("Picked: Green") && !card().visible }, "Green picked, the card gone")
        },
        function() {
            same(JSON.stringify(readSince()), JSON.stringify("\u001b[A\n"), "one Up from Blue, then Return")
            check(!view.promptBox.readOnly && view.promptBox.activeFocus, "the box takes text again, with the keyboard")
            until(function() { return tabsOf(a).agentsWaiting === 0 }, "the window bar: none needs you")
        }
    ], asks("chooses by keys"), [
        // ---- the keyboard: ↑ from the box to the card
        function() {
            check(options().every(function(o) { return !o.chosen }), "no choice marked while the box has the keyboard")
            probe.key(a, Qt.Key_Up)
            check(card().activeFocus, "↑ in the box: the card has the keyboard")
            same(view.cardAt, 0, "its choice where the pointer is")
            markRead()
            probe.key(a, Qt.Key_Down)
            probe.key(a, Qt.Key_Down)
            same(view.cardAt, 2, "↓ twice: Blue")
            check(options()[2].chosen, "Blue marked")
            probe.press(a, "1", "1", 18, 0)
            same(view.cardAt, 0, "1: Red")
            pause(600)
        },
        function() {
            same(readSince(), "", "arrows and a digit on the card send nothing")
            probe.key(a, Qt.Key_Down)
            probe.key(a, Qt.Key_Down)
            probe.key(a, Qt.Key_Return)
            until(function() { return onScreen("Picked: Blue") && !card().visible }, "Return: Blue picked, the card gone")
        },
        function() {
            same(JSON.stringify(readSince()), JSON.stringify("\u001b[B\u001b[B\n"), "two Downs, then Return")
            check(view.promptBox.activeFocus, "the box has the keyboard again")
        }
    ], asks("chooses words"), [
        // ---- the option for words: the field opened, the box takes them
        function() {
            markRead()
            clickOn(optionTitled("Write-in..."), "Write-in...")
            until(function() { return view._writingIn && !view.answering && view.promptBox.activeFocus && !view.promptBox.readOnly }, "its field open, the box takes the words")
        },
        function() {
            same(JSON.stringify(readSince()), JSON.stringify("\u001b[B\u001b[B\u001b[B\n"), "three Downs, then Return, which opens the field")
            check(ToolQuestion.fieldOpen(view.question), "the tool's field open")
            same(view.promptBox.placeholderText, "Your answer to Claude Code's question…", "the box says so")
            check(!named(view, "repliesQuestionSkip").visible, "no Skip meanwhile")
            picture("words")
            markRead()
            view.promptBox.text = "Teal green"
            probe.key(a, Qt.Key_Return)
            until(function() { return onScreen("Picked: Teal green") && !card().visible }, "the words picked, the card gone")
        },
        function() {
            same(JSON.stringify(readSince()), JSON.stringify("Teal green\n"), "the words, then Return")
            same(view.promptBox.text, "", "the box emptied")
        }
    ], asks("chooses then goes back"), [
        // ---- Escape in the box closes the field; Escape on the card skips
        function() {
            clickOn(optionTitled("Write-in..."), "Write-in...")
            until(function() { return view._writingIn && !view.answering && view.promptBox.activeFocus }, "its field open")
        },
        function() {
            markRead()
            pressEscape()
            until(function() { return !view._writingIn && !ToolQuestion.fieldOpen(view.question) && view.promptBox.readOnly }, "Escape in the box: the field closed, the box locked")
        },
        function() {
            same(JSON.stringify(readSince()), JSON.stringify("\u001b"), "one Escape")
            check(cardShown(), "the question still waits")
            skipsWas = times(screen(), "(skipped)")
            probe.key(a, Qt.Key_Up)
            check(card().activeFocus, "the card has the keyboard")
            pressEscape()
            until(function() { return times(screen(), "(skipped)") > skipsWas && !card().visible }, "Escape on the card: skipped")
        }
    ], asks("chooses one changed"), [
        // ---- a question that changed: no key; then Skip
        function() {
            var changed = JSON.parse(JSON.stringify(view.question))
            changed.text = "Which size do you pick?"
            view._questionRead = JSON.stringify(changed)
            view.question = changed
            markRead()
            view.answerQuestion(0)
            same(view.answerNote, "The question changed: look again", "the card says so")
            check(cardShown() && view.question.text === "Question 1/1: Which color do you pick?", "and shows the question as it is")
            pause(800)
        },
        function() {
            same(readSince(), "", "no key reaches the tool")
            skipsWas = times(screen(), "(skipped)")
            clickOn(named(view, "repliesQuestionSkip"), "Skip")
            until(function() { return times(screen(), "(skipped)") > skipsWas && !card().visible }, "Skip: skipped")
        },
        function() {
            until(function() { return atRest() && !view.locked }, "the turn ended, the box open")
        }
    ], [
        // ---- a menu with no numbers: no card, nothing reaches it
        function() {
            markRead()
            drawMenu()
            until(function() { return view.locked && view.question.menu === true }, "a menu on the tool's screen: read as one")
        },
        function() {
            var now = named(view, "repliesNow")
            check(!card().visible && now.visible, "no card, Now in its place")
            same(now.text, "Waiting for you: Claude Code's menu is open in the terminal", "Now says where it is")
            same(view.promptBox.placeholderText, "Close Claude Code's menu in the terminal first", "and the box")
            view.promptBox.forceActiveFocus()
            probe.press(a, "m", "m", 46, 0)
            same(view.promptBox.text, "", "a key typed: not in the box")
            view.promptBox.text = "gpt"
            probe.key(a, Qt.Key_Return)
            pause(800)
        },
        function() {
            same(JSON.stringify(readSince()), JSON.stringify(""), "neither words nor Return reach the menu")
            check(view.locked, "the box still locked")
            view.promptBox.text = ""
            menuGone()
            until(function() { return !view.locked && !named(view, "repliesNow").visible }, "the menu gone: the box open, no Now")
        },
        // ---- Claude Code's /model: a card, saying the pick lasts
        function() {
            drawModel()
            until(function() { return view.locked && card().visible && options().length === 2 }, "/model: its card")
        },
        function() {
            same(options().map(function(o) { return o.title }).join(" | "),
                 "Default (recommended) \u2714  Opus 5.6 \u00b7 For complex work and everyday tasks | Opus 5.6", "its options")
            var words = named(view, "repliesQuestionText")
            check(words.visible && words.text.indexOf("Your pick is the default for new sessions.") >= 0,
                  "it says the pick lasts: " + words.text)
            same(readSince(), "", "nothing reached the tool")
            modelGone()
            until(function() { return !view.locked && !card().visible }, "/model gone: the box open, no card")
        }
    ])
}
