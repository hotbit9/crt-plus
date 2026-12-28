// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What an AI tool says on its way, in the history of a pane's Chat View: the
// note Now says is in it once, only in Now; the next one sends it to the
// history, in the quiet lines between the cards, where it stays as the reply
// comes, after which the turn's next notes are lines of their own. A note
// whose place in Now something else took (a question) goes there too and does
// not come back to Now. Of many, the last few show, with a line that shows
// the rest and hides them again. None of it is a reply: no card, nothing
// printed twice, and the clock goes on counting from the last reply. A compact
// in the middle of the turn shows where it came. Its AI
// tool is ai-standin.zsh. Drawn into PICTURES, when set. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "66666666-7777-4888-8999-aaaaaaaaaaaa"
    readonly property string pictures: probe.env("PICTURES")
    patience: 30000
    property var ai: null
    property real at: 9e12
    property var notes: []
    property var replies: []
    property var commands: []

    /// What reads the view's transcript (TurnFollower).
    function follower() { return Array.prototype.find.call(view.data, function(o) { return o && o.readsLeft !== undefined }) }
    /// The turn as the view's reads hand it over; `standing`: its last note
    /// is what the tool said last.
    function take(standing) {
        view._take({ turns: [{ at: at, prompt: "Fix the build", ended: !standing, replies: replies, notes: notes }], commands: commands, queued: [],
                     note: standing && notes.length > 0 ? notes[notes.length - 1].text : "" })
        // A turn new to the view has it read its transcript once more: not here.
        follower()._request = 0
    }
    function says(text) {
        notes = notes.concat([{ at: at + 10 * (notes.length + replies.length + 1), when: -1, text: text }])
        take(true)
    }
    function replied(text) {
        replies = replies.concat([{ at: at + 10 * (notes.length + replies.length + 1), when: -1, text: text }])
        take(false)
    }
    function shown(name) { return all(view, function(i) { return i.objectName === name && i.visible }) }
    /// The history's notes in sight, top to bottom.
    function lines() {
        return shown("repliesNote").map(function(i) { return { y: i.mapToItem(view, 0, 0).y, text: i.text } })
                                   .sort(function(p, q) { return p.y - q.y }).map(function(l) { return l.text }).join(" | ")
    }
    function now() { var w = shown("repliesNowWords")[0]; return w ? w.text : "" }
    function more() { var m = shown("repliesNotesMore")[0]; return m ? m.text : "" }
    function clickOn(item) {
        var p = item.mapToItem(null, item.width / 2, item.height / 2)
        probe.clickInView(a, p.x, p.y, false, 0, 1)
    }
    function yOf(item) { return item.mapToItem(view.feed.contentItem, 0, 0).y }

    steps: [
        function() { a = app.windows[0]; a.width = 1000; a.height = 800; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 6000 100\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        // ---- at work, in a turn that writes nothing while it is
        function() {
            view.promptBox.text = "ponder the deck"
            view.promptBox.forceActiveFocus()
            probe.key(a, Qt.Key_Return)
            until(function() { return view._works && probe.run("cat ~/.claude/projects/-standin/" + aiId + ".jsonl").indexOf("ponder the deck") >= 0 }, "the tool at work, its prompt written")
        },
        function() { pause(700) },
        function() {
            follower().active = false
            view.sentPrompts.clear()
            until(function() { return view.nowShown && !view._onItsWay }, "Now's line")
        },
        function() {
            says("The project folder has old build files.")
            until(function() { return now() === "The project folder has old build files." }, "the first note in Now")
        },
        function() {
            same(lines(), "", "and not in the history too")
            says("I use a clean copy instead.")
            until(function() { return now() === "I use a clean copy instead." }, "the next one in Now")
        },
        function() {
            same(lines(), "The project folder has old build files.", "the first in the history")
            take(true)
            same(lines(), "The project folder has old build files.", "read again: once")
            // ---- Now for something else, then for the tool's again
            view._keepNote()
            pause(100)
        },
        function() {
            same(lines(), "The project folder has old build files. | I use a clean copy instead.", "its place in Now taken: in the history")
            take(true)
            pause(100)
        },
        function() {
            check(now() !== "I use a clean copy instead.", "and not back in Now: " + now())
            same(lines(), "The project folder has old build files. | I use a clean copy instead.", "but in the history, once")
            replied("The build is fixed.")
            pause(200)
        },
        function() {
            same(lines(), "The project folder has old build files. | I use a clean copy instead.", "they stay as the reply comes")
            var card = shown("repliesAnswer").filter(function(i) { return i.text === "The build is fixed." })[0]
            var part = shown("repliesNotes")[0]
            check(!!card && !!part && yOf(part) < yOf(card), "above it")
            same(shown("repliesAnswer").filter(function(i) { return i.text.indexOf("clean copy") >= 0 || i.text === "" }).length, 0, "no card for a note")
            same(view._lastReplyAt, replies[0].at, "nor a reply")
            // ---- after the reply, and a compact of the tool's own before the next
            commands = [{ at: at + 10 * (notes.length + replies.length) + 5, when: -1, line: "Compacted in the middle of this task",
                          output: "From 271k to 65k tokens.", outAt: 1 }]
            says("One more check.")
            says("It passes.")
            replied("All of it passes.")
            pause(200)
        },
        function() {
            same(shown("repliesNotes").length, 2, "those after the reply on their own")
            same(lines(), "The project folder has old build files. | I use a clean copy instead. | One more check. | It passes.", "in their order")
            same(more(), "", "few: nothing hidden")
            var y = function(text) { return yOf(shown("repliesAnswer").filter(function(i) { return i.text === text })[0]) }
            var compact = shown("repliesCommand")[0]
            check(!!compact && y("The build is fixed.") < yOf(compact) && yOf(compact) < y("All of it passes."),
                  "a compact between the replies it came between")
            // ---- many
            at += 100000
            notes = []
            replies = []
            commands = []
            for (var i = 1; i <= 12; i++) says("Step " + i + ".")
            replied("Twelve steps done.")
            pause(300)
        },
        function() {
            same(more(), "Show 8 earlier notes", "of many, a line for the earlier ones")
            check(/It passes\. \| Step 9\. \| Step 10\. \| Step 11\. \| Step 12\.$/.test(lines()), "and the last few: " + lines())
            if (pictures !== "") probe.pictureOfWindow(a, 0, 0, a.width, a.height, pictures + "/notes-folded.png")
            clickOn(shown("repliesNotesMore")[0])
            until(function() { return more() === "Show fewer notes" }, "clicked")
        },
        function() { pause(200) },
        function() {
            check(/It passes\. \| Step 1\. \| Step 2\. .*Step 12\.$/.test(lines()), "all of them: " + lines())
            if (pictures !== "") probe.pictureOfWindow(a, 0, 0, a.width, a.height, pictures + "/notes-open.png")
            clickOn(shown("repliesNotesMore")[0])
            until(function() { return more() === "Show 8 earlier notes" }, "and hidden again")
        }
    ]
}
