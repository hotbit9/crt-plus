// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// ↑ and ↓ in the box of a pane's Chat View go through the prompts the person
// sent before in its conversation (ai-standin.zsh), its slash commands too:
// one sent twice in a row once, none of another AI tool's, each with its caret
// at its end and no list of commands; past the newest what was written comes
// back. Over one of several lines too, until its caret is moved: then ↑ and ↓
// move in it and go on from its first and last line alone. A selection or a
// modifier keeps the keys the text's; a change ends the walk, and so does
// going to the terminal, which gets what was written. The words slide and the
// box grows with them, and with Reduce Motion only fade: drawn into PICTURES,
// when set. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "bbbbbbbb-cccc-4ddd-8eee-ffffffffffff"
    patience: 15000
    property var ai: null
    property var box: null
    property var sending: ["quick one", "quick two", "quick two", "/compact", "quick three\nmiddle\nlast"]
    property int sent: 0
    property real low: 0

    readonly property string pictures: probe.env("PICTURES")
    function up(held) { probe.press(a, "\uF700", "\uF700", 126, held || 0) }
    function down() { probe.press(a, "\uF701", "\uF701", 125, 0) }
    function picture(name) {
        if (pictures !== "") probe.pictureOfWindow(a, 0, a.height - 200, a.width, 200, pictures + "/history-" + name + ".png")
    }
    function prompts() { return view._promptsBefore().join(" | ") }
    function sendNext() {
        box.text = sending[sent++]
        view.send()
        until(function() { return view.sentPrompts.count === 0 && !view._works }, "sent: " + sending[sent - 1])
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 1500 100 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view.promptBox.activeFocus }, "its Chat View, the box with the keyboard")
        },
        function() {
            box = view.promptBox
            box.text = "mine"
            up()
            same(box.text, "mine", "nothing sent yet: ↑ is the text's")
            sendNext()
        },
        function() { sendNext() },
        function() { sendNext() },
        function() { sendNext() },
        function() { sendNext() },
        function() {
            ai.terminal.sendPrompt("[CRT Plus: instruction from an AI tool in another tab] quick theirs")
            until(function() { return view.turnRows.get(view.turnRows.count - 1).text.indexOf("theirs") > 0 && !view._works }, "one of another AI tool's")
        },
        function() {
            same(prompts(), "quick one | quick two | /compact | quick three\nmiddle\nlast", "the person's, each once")
            // ---- back and forth
            box.text = "a draft"
            view._pictures = ({ 1: "/a.png" })
            view._nextPicture = 2
            up()
            same(box.text, "quick three\nmiddle\nlast", "↑: the newest")
            same(box.cursorPosition, box.length, "its caret at the end")
            same(view._nextPicture, 1, "none of the draft's pictures")
            up()
            same(box.text, "/compact", "↑ again, over all its lines: the one before")
            check(!view.slashShown, "no list of commands")
            up()
            same(box.text, "quick two", "sent twice in a row: once")
            up()
            up()
            up()
            same(box.text, "quick one", "the oldest: no further")
            down()
            down()
            down()
            same(box.text, "quick three\nmiddle\nlast", "↓: the newest again")
            down()
            same(box.text, "a draft", "past it, what was written")
            same(view._pictures[1] + view._nextPicture, "/a.png2", "with its pictures")
            down()
            same(box.text, "a draft", "↓ with no walk: the text's")
            // ---- the caret moved
            up()
            probe.key(a, Qt.Key_Left)
            up()
            same(box.text, "quick three\nmiddle\nlast", "the caret moved: ↑ moves in the text")
            check(box.cursorPosition < 19, "a line up")
            up()
            check(box.cursorPosition < 12, "and another")
            up()
            same(box.text, "/compact", "from its first line: the one before")
            down()
            box.cursorPosition = 0
            down()
            same(box.text, "quick three\nmiddle\nlast", "↓ from the first line: in the text")
            down()
            down()
            same(box.text, "a draft", "from its last line: on")
            // ---- the text's own
            box.selectAll()
            up()
            same(box.text, "a draft", "with a selection: the text's")
            box.cursorPosition = 0
            up(4)
            same(box.text, "a draft", "with ⇧: the text's")
            box.cursorPosition = box.length
            // ---- a change ends it
            up()
            box.insert(box.length, "!")
            down()
            same(box.text, "quick three\nmiddle\nlast!", "changed: it is the box's own")
            same(prompts().indexOf("!"), -1, "those sent as they were")
            // ---- the view goes meanwhile
            box.text = "kept words"
            up()
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "to the terminal")
        },
        function() { until(function() { return ai.terminal.recentText(5).indexOf("kept words") >= 0 }, "what was written is there, not the prompt walked to") },
        function() {
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "the view again")
        },
        function() {
            box = view.promptBox
            view.takeKeyboard()
            box.text = "kept words"
            // ---- as it moves
            low = named(view, "repliesPromptArea").height
            up()
            same(named(view, "repliesPromptArea").height > low + 10, true, "Reduce Motion: as tall as it is at once")
            same(box.transform[0].y, 0, "its words in their place")
            pause(300)
        },
        function() {
            same(box.opacity, 1, "faded in")
            down()
            pause(300)
        },
        function() {
            probe.reduceMotion(false)
            up()
            same(named(view, "repliesWordsLeaving").text, "kept words", "the old words on their way out")
            check(box.transform[0].y < 0, "one sent before: in from above")
            check(named(view, "repliesPromptArea").height < low + 10, "the box about to grow")
            pause(50)
        },
        function() {
            picture("moving")
            pause(400)
        },
        function() {
            same(box.transform[0].y, 0, "in place")
            same(box.opacity, 1, "all there")
            check(named(view, "repliesPromptArea").height > low + 10, "the box as tall as it")
            check(!named(view, "repliesWordsLeaving").visible, "the old words gone")
            picture("after")
            down()
            check(box.transform[0].y > 0, "one sent after: in from below")
            pause(400)
        },
        function() {
            same(box.text, "kept words", "what was written")
            same(named(view, "repliesPromptArea").height, low, "the box as it was")
            probe.reduceMotion(true)
        }
    ]
}
