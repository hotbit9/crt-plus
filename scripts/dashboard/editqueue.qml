// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// ↑ in the empty box of a pane's Chat View while prompts wait in its AI
// tool's queue (ai-standin.zsh, a turn at work, its prompt drawn empty under
// it): all of them come back into the box to edit, a line each, out of the
// tool's queue and of its own prompt, their cards gone; the box says so
// beforehand. With text in the box, or nothing queued, ↑ goes to the text
// alone. Pictures of several prompts are numbered anew as one, and what the
// tool draws of them, its own marks and folded pastes in it, is known for
// them. A prompt with a picture the tool does not take is not sent without
// it: it comes back into the box, its picture with it, and a notice says why;
// also with the view gone meanwhile, as it is opened again, or made again in
// another place, there. One that goes from a view made again so has one card.
// With no daemon. cocoa only.
import QtQuick
import "../../app/qml/ToolPrompt.js" as ToolPrompt
import "../../app/qml/PictureMarks.js" as PictureMarks
DashboardDriver {
    id: t
    readonly property string aiId: "bbbbbbbb-cccc-4ddd-8eee-ffffffffffff"
    patience: 15000
    property var ai: null
    property var box: null
    property string shot: ""
    // Where the Dashboard's window would show the view (TerminalContainer.setChatHost).
    Item { id: host; parent: a ? a.contentItem : null; width: 600; height: 400 }

    function sentTexts() {
        var out = []
        for (var i = 0; i < view.sentPrompts.count; i++) {
            var e = view.sentPrompts.get(i)
            out.push(e.text + (e.queued ? " (queued)" : ""))
        }
        return out.join(", ")
    }
    function sendBox(text) { box.text = text; probe.key(a, Qt.Key_Return) }
    function attach(text) { box.text = text; box.cursorPosition = text.length; view.insertPaths([shot]) }
    // The view made again in `place`, null for the pane.
    function moveView(place) { ai.terminal.setChatHost(place); view = ai.terminal.repliesView; box = view.promptBox }
    function transcript() { return probe.run("cat ~/.claude/projects/-standin/" + aiId + ".jsonl") }
    // `records` at the transcript's end, as Claude Code writes them.
    function write(records) {
        probe.run("cat >> ~/.claude/projects/-standin/" + aiId + ".jsonl <<'END'\n" + records.map(function(r) {
            return JSON.stringify(Object.assign({ timestamp: new Date().toISOString() }, r))
        }).join("\n") + "\nEND")
    }
    function prompt(content) { return { type: "user", origin: { kind: "human" }, message: { role: "user", content: content } } }
    readonly property var picture: ({ type: "image", source: { type: "base64", media_type: "image/png", data: "" } })
    function ups() { return probe.run("cat ~/.claude/standin-" + aiId + ".input").split("\u001b[A").length - 1 }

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
            sendBox("ponder lasting")
            until(function() { return view._works && view.sentPrompts.count === 0 }, "a turn at work")
        },
        function() {
            same(box.placeholderText, "Ask Claude Code…", "nothing queued: the box asks")
            probe.key(a, Qt.Key_Up)
            pause(300)
        },
        function() {
            same(ups(), 0, "↑ with nothing queued: not to the tool")
            sendBox("first words")
            pause(700)
        },
        function() {
            sendBox("second words")
            until(function() { return sentTexts() === "first words (queued), second words (queued)" }, "two Queued")
        },
        function() {
            same(box.placeholderText, "Press ↑ to edit queued messages", "the box says how to edit them")
            box.text = "a draft"
            probe.key(a, Qt.Key_Up)
            pause(300)
        },
        function() {
            same(ups(), 0, "↑ with text in the box: not to the tool")
            box.text = ""
            probe.key(a, Qt.Key_Up)
            until(function() { return box.text !== "" }, "↑ in the empty box: back in it")
        },
        function() {
            same(box.text, "first words\nsecond words", "both, a line each")
            same(box.cursorPosition, box.text.length, "the caret at their end")
            same(sentTexts(), "", "their cards gone")
            same(ups(), 1, "one ↑ to the tool")
            check(transcript().indexOf('"popAll"') > 0, "out of the tool's queue")
            same(ToolPrompt.draftOf(ai.terminal.styledScreen(), "Claude Code").text, "", "and of its prompt")
            until(function() { return !view._works }, "the turn over")
        },
        function() { pause(2500) },
        function() {
            same(transcript().indexOf('"content":"first words"}}'), -1, "never sent")
            // ---- the view made again in another place as a prompt with a picture goes
            shot = probe.run("f=$HOME/editqueue-shot.png; printf 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==' | base64 -D > $f; printf %s $f")
            attach("quick see ")
            view.send()
            moveView(host)
            same(sentTexts(), "quick see " + PictureMarks.mark(1), "its card there")
            until(function() { return !ai.terminal.sendingParts }, "gone to the tool")
        },
        function() { until(function() { return transcript().indexOf("Answer 2: quick see") > 0 && !view._works }, "answered") },
        function() { pause(2500) },
        function() {
            same(sentTexts(), "", "its turn read: no second card of it left")
            moveView(null)
            until(function() { return view.opacity === 1 && view._loaded }, "the view in the pane again")
        },
        function() {
            // ---- a picture the tool does not take: not sent without it
            view.takeKeyboard()
            box.text = ""
            sendBox("ponder lasting again")
            until(function() { return view._works && view.sentPrompts.count === 0 }, "another turn at work")
        },
        function() {
            ai.terminal._pictureWaitMost = 400
            attach("look ")
            same(box.text, "look " + PictureMarks.mark(1) + " ", "a picture in the box")
            probe.key(a, Qt.Key_Return)
            until(function() { return view.speechNotice !== null }, "not taken: a notice")
        },
        function() {
            same(view.speechNotice.message, "Not sent: Claude Code did not take the picture.", "it says why")
            same(box.text, "look " + PictureMarks.mark(1) + " ", "the prompt back in the box")
            check(view._partsOf(box.text).some(function(p) { return p.picture !== undefined }), "its picture with it")
            same(sentTexts(), "", "no card of it")
            same(transcript().indexOf("look "), -1, "nothing of it sent")
            // ---- the same, the view gone meanwhile
            view.speechNotice = null
            ai.terminal._pictureWaitMost = 700
            view.send()
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "sent again, and to the terminal")
        },
        function() {
            check(ai.terminal.sendingParts, "still going")
            until(function() { return !ai.terminal.sendingParts }, "given up, nothing left to go")
        },
        function() {
            same(ai.terminal.repliesDraft ? ai.terminal.repliesDraft.text : "none", "look " + PictureMarks.mark(1) + " ", "kept in the pane")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 }, "the view again")
        },
        function() {
            box = view.promptBox
            same(box.text, "look " + PictureMarks.mark(1) + " ", "the prompt in its box")
            same(sentTexts(), "", "no card of it")
            // ---- the same, the view made again in another place meanwhile
            view.send()
            moveView(host)
            same(sentTexts(), "look " + PictureMarks.mark(1), "its card there")
            until(function() { return view.speechNotice !== null }, "not taken: a notice there")
        },
        function() {
            same(box.text, "look " + PictureMarks.mark(1) + " ", "the prompt in the box there")
            same(sentTexts(), "", "no card of it")
            check(!ai.terminal.sendingParts, "nothing left to go")
            view.speechNotice = null
            box.text = ""
            moveView(null)
            // ---- several prompts as one
            var one = view._joinDrafts([{ text: "see " + PictureMarks.mark(1) + " and " + PictureMarks.mark(2), pictures: { 1: "/a.png", 2: "/b.png" } },
                                        { text: PictureMarks.mark(1) + " too, not [Image #7]", pictures: { 1: "/c.png" } }])
            same(one.text, "see " + PictureMarks.mark(1) + " and " + PictureMarks.mark(2) + "\n" + PictureMarks.mark(3) + " too, not [Image #7]", "pictures numbered anew")
            same(JSON.stringify(one.pictures) + one.next, '{"1":"/a.png","2":"/b.png","3":"/c.png"}4', "each its file")
            check(ToolPrompt.holds({ text: "see [Image #41] and [Image #42] [Image #43] too, not [Image #7]" }, one.text), "known with the tool's own marks")
            check(ToolPrompt.holds({ text: "run [Pasted text #2 +2 lines] now" }, "run a\nb\nc now"), "known with a paste folded")
            check(!ToolPrompt.holds({ text: "see [Image #41]" }, "look " + PictureMarks.mark(1)), "not for other words")
            same(PictureMarks.numbered(one.text), "see [Image #1] and [Image #2]\n[Image #3] too, not [Image #7]", "a remote client's have their numbers")
            same(PictureMarks.without(one.text), "see and \ntoo, not ", "without them")
            // ---- the tool's prompt with its history's label over it is read
            var rule = new Array(61).join("\u2500"), rows = ["\u2500\u2500\u2500 History 100/100 " + rule, "\u276f sent before", rule + rule]
            same(ToolPrompt.draftOf({ lines: rows, styles: ["", "00" + new Array(12).join("0"), ""], cursorRow: 1, cursorIndex: 13 }, "Claude Code").text, "sent before", "a prompt walked back to")
            check(!ToolPrompt.takesKeys(["\u2500\u2500\u2500 A title " + rule, "text", rule].join("\n")), "no prompt where its mark is not")
            // ---- pictures the tool numbers its own way: each prompt's card
            // gone with its own turn, two read at once too
            until(function() { return !view._works && view._loaded }, "at rest")
        },
        function() {
            ai.terminal.promptGiven("plain words", null)
            ai.terminal.promptGiven("[Image #1]", null)
            same(sentTexts(), "plain words, [Image #1]", "two sent")
            write([prompt("plain words"), { type: "queue-operation", operation: "enqueue", content: "[Image #63]" },
                   { type: "queue-operation", operation: "dequeue" }, prompt([{ type: "text", text: "[Image #63]" }, picture])])
            until(function() { return view.sentPrompts.count === 0 }, "both read: no card left")
        },
        function() {
            ai.terminal.promptGiven("look at [Image #1]", null)
            write([{ type: "queue-operation", operation: "enqueue", content: "look at [Image #64]" }])
            until(function() { return sentTexts() === "look at [Image #1] (queued)" }, "one that waits: Queued")
        },
        function() {
            var drawn = all(view, function(i) { return i.objectName === "repliesYou" && i.visible && /^look at/.test(i.text) }, true).map(function(i) { return i.text })
            same(drawn.join(), "look at [Image]", "its card: no number, the tool's to give")
        },
        function() {
            write([{ type: "queue-operation", operation: "remove", content: "look at [Image #64]" },
                   { type: "attachment", attachment: { type: "queued_command", origin: { kind: "human" },
                                                       prompt: [{ type: "text", text: "look at [Image #64]" }, picture] } }])
            until(function() { return view.sentPrompts.count === 0 }, "taken: no card left")
        }
    ]
}
