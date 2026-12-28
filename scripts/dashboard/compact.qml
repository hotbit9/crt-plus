// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// /compact sent from a pane's Chat View, its AI tool a stand-in for Claude
// Code (ai-standin.zsh) that compacts as Claude Code does: a while, its
// title at rest, writing nothing, then the boundary, the summary and the
// command's records at once. The command shows at once as the person's card,
// and Now says "Compacting…", its clock from the send; both stay past the
// 30 s after which a prompt the tool has not taken goes, and through the view
// turned off and on again meanwhile, its clock going on. Once written, the
// card of the command and what it wrote back takes the place of the person's,
// once, Now gone; the boundary and the summary drawn as no card. A second
// one done while the view is off: on again, its command's card once, nothing
// on its way. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "99999999-aaaa-4bbb-8ccc-cccccccccccc"
    readonly property string doneText: "Compacted (ctrl+o to see full summary)"
    readonly property string second: "/compact keep the tests"
    property var ai: null
    property real sentAt: 0
    readonly property string pictures: probe.env("PICTURES")

    /// What the view draws, top to bottom: "you: <prompt>", "ai: <answer>",
    /// "command: <line> → <what it wrote back>", "now".
    function drawn() {
        var kinds = { repliesYou: "you", repliesAnswer: "ai", repliesCommand: "command", repliesNow: "now" }
        var items = all(view, function(i) { return kinds[i.objectName] !== undefined && i.visible }, false)
        items.sort(function(x, y) { return x.mapToItem(view, 0, 0).y - y.mapToItem(view, 0, 0).y })
        return items.map(function(i) {
            var kind = kinds[i.objectName]
            if (kind === "now") return kind
            if (kind === "command") return kind + ": " + i.line + (i.output !== "" ? " → " + i.output : "")
            return kind + ": " + i.text
        })
    }
    function last(n) { return drawn().slice(-n).join(" | ") }
    function times(list, item) { return list.filter(function(x) { return x === item }).length }
    function nowText() { var n = named(view, "repliesNow"); return n && n.visible ? n.text : "" }
    function transcript() { return probe.run("cat ~/.claude/projects/-standin/" + aiId + ".jsonl") }
    function count(text, part) { return text.split(part).length - 1 }
    /// How long the stand-in's next /compact takes (ai-standin.zsh).
    function compactFor(ms) { probe.run("mkdir -p ~/.claude && printf " + ms + " > ~/.claude/standin-" + aiId + ".compact") }
    function sendBox(text) {
        view.promptBox.text = text
        probe.key(a, Qt.Key_Return)
    }
    function shownAgain() {
        ai.terminal.repliesOnly = true
        until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "the view on again, read")
    }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/compact-" + name + ".png"
        windowRoot().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    /// Nothing drawn of the summary, which starts so (ai-standin.zsh).
    function noSummary(at) {
        check(drawn().every(function(x) { return x.indexOf("continued from a previous conversation") < 0 }), "the summary drawn as no card" + at)
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            compactFor(36000)
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 300 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view.promptBox.activeFocus }, "its Chat View, the box with the keyboard")
        },
        function() {
            sendBox("quick hello")
            until(function() { return last(1) === "ai: Answer 1: quick hello" && !view.nowShown }, "a turn before it, answered")
        },
        function() {
            // ---- /compact: at once the person's card, and Now
            sendBox("/compact")
            sentAt = Date.now()
            until(function() { return last(2) === "you: /compact | now" }, "at once: the command as the person's card, then Now")
        },
        function() {
            same(nowText(), "Now: Compacting…", "Now: compacting")
            check(Math.abs(view._nowFrom - sentAt - 1000) < 500, "its clock from its showing, a second after the send: " + Math.round(view._nowFrom - sentAt) + " ms")
            pause(2500)
        },
        function() {
            check(!view._works, "the tool not seen working: the view alone keeps it")
            check(view._nowElapsed >= 2000, "its clock going: " + view._nowElapsed + " ms")
            // ---- the view off and on again
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "the view off")
        },
        function() { pause(1500) },
        function() { shownAgain() },
        function() { picture("on-again"); pause(300) },
        function() {
            same(last(2), "you: /compact | now", "on again: the command's card, then Now")
            same(nowText(), "Now: Compacting…", "on again: Now compacting")
            check(Math.abs(view._nowFrom - sentAt) < 1000, "on again: its clock from the send still: " + Math.round(view._nowFrom - sentAt) + " ms")
            // ---- past the 30 s a prompt not taken waits for
            patience = 40000
            until(function() { return Date.now() - sentAt > 32000 }, "32 s after the send")
        },
        function() {
            same(last(2), "you: /compact | now", "32 s on: still the command's card, then Now")
            same(nowText(), "Now: Compacting…", "32 s on: Now compacting")
            check(transcript().indexOf("compact_boundary") < 0, "nothing written yet")
            patience = 20000
            until(function() { return last(1) === "command: /compact → " + doneText }, "done: its command's card and what it wrote back")
        },
        function() {
            picture("done")
            patience = 10000
            pause(300)
        },
        function() {
            var list = drawn()
            same(times(list, "command: /compact → " + doneText), 1, "its command's card once")
            same(times(list, "you: /compact"), 0, "the person's card gone in its place")
            same(view.sentPrompts.count, 0, "nothing on its way")
            check(list.indexOf("now") < 0 && !view.nowShown, "Now gone")
            check(count(transcript(), "compact_boundary") === 1 && count(transcript(), "isCompactSummary") === 1, "the boundary and the summary written")
            noSummary("")
            // ---- a second one, done while the view is off
            compactFor(4000)
            sendBox(second)
            until(function() { return last(2) === "you: " + second + " | now" && nowText() === "Now: Compacting…" }, "the second: its card, Now compacting")
        },
        function() {
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "the view off")
        },
        function() { until(function() { return count(transcript(), "compact_boundary") === 2 }, "the second written while the view is off") },
        function() { pause(500) },
        function() { shownAgain() },
        function() { pause(1000) },
        function() {
            var list = drawn()
            same(times(list, "command: " + second + " → " + doneText), 1, "on again: its command's card once")
            same(times(list, "you: " + second), 0, "on again: no card of the person's for it")
            same(times(list, "command: /compact → " + doneText), 1, "on again: the first's once")
            same(view.sentPrompts.count, 0, "on again: nothing on its way")
            check(list.indexOf("now") < 0, "on again: no Now")
            noSummary(", on again")
            same(ai.terminal.repliesSent, null, "nothing kept by the pane")
            // ---- one it does by itself, with no command
            probe.run("printf '%s\\n' '" + JSON.stringify({ type: "system", subtype: "compact_boundary", timestamp: new Date().toISOString(),
                       content: "Conversation compacted", compactMetadata: { trigger: "auto", preTokens: 267500, postTokens: 45179 } })
                      + "' >> ~/.claude/projects/-standin/" + aiId + ".jsonl")
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "the view off")
        },
        function() { shownAgain() },
        function() { pause(1000) },
        function() {
            same(last(1), "command: Compacted by itself → From 268k to 45k tokens. Details from earlier may be lost.", "one of its own: told last")
            var card = all(view, function(i) { return i.objectName === "repliesCommand" && i.visible && !i.typed }, true)[0]
            same(card.x, 0, "at the tool's side")
            picture("own")
        },
        function() { pause(300) }
    ]
}
