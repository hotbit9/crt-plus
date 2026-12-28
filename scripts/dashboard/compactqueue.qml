// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A prompt sent from a pane's Chat View while a /compact runs, its AI tool a
// stand-in for Claude Code (ai-standin.zsh) that, as Claude Code does, writes
// what is sent meanwhile into its queue with no words, takes it as the compact
// ends, and writes its prompt, named by its time, after the compact's records.
// The card shows Queued, with no Send Now, until the tool takes it, then the
// card of its turn, once, answered. A line typed into the terminal meanwhile
// gets no card while it waits, nor does the /compact take its place. One sent
// from the view while a /compact typed into the terminal runs is Queued with
// no Send Now too. One taken back with Up ("popAll") goes as one taken back
// does, with no turn. Then, handed to the view as a read gives them: a queue
// of one with words and one without marks the prompt of those words and the
// one sent closest before the other went in; not the /compact, nor one sent
// after it went in, nor any for one gone in long after every prompt. And a
// /compact sent while a turn works, out of the queue as it ends, keeps its card
// while it runs, also as a second one is sent, and as it is called off: each has
// its own. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee"
    readonly property string doneText: "Compacted (ctrl+o to see full summary)"
    property var ai: null
    // The /compacts before the last part, each with its command's card.
    readonly property int off: 4

    /// What the view draws, top to bottom: "you: <prompt>", "you (queued):
    /// <prompt>", "ai: <answer>", "command: <line>", "now".
    function drawn() {
        var kinds = { repliesYou: "you", repliesAnswer: "ai", repliesCommand: "command", repliesNow: "now" }
        var items = all(view, function(i) { return kinds[i.objectName] !== undefined && i.visible }, false)
        items.sort(function(x, y) { return x.mapToItem(view, 0, 0).y - y.mapToItem(view, 0, 0).y })
        return items.map(function(i) {
            var kind = kinds[i.objectName]
            if (kind === "now") return kind
            if (kind === "command") return kind + ": " + i.line
            return kind + (i.queued ? " (queued)" : "") + ": " + i.text
        })
    }
    function times(list, item) { return list.filter(function(x) { return x === item }).length }
    function cardsOf(text) { return drawn().filter(function(x) { return x.indexOf(": " + text) > 0 && x.indexOf("you") === 0 }) }
    /// The prompts sent the view keeps, "(queued)" by each that waits.
    function sentTexts() {
        var out = []
        for (var i = 0; i < view.sentPrompts.count; i++) {
            var e = view.sentPrompts.get(i)
            out.push(e.text + (e.queued ? " (queued)" : ""))
        }
        return out.join(", ")
    }
    function bubbleOf(text) {
        return all(view, function(i) { return i.objectName === "repliesYou" && i.visible && i.text === text }, true)[0] || null
    }
    function transcript() { return probe.run("cat ~/.claude/projects/-standin/" + aiId + ".jsonl") }
    function count(text, part) { return text.split(part).length - 1 }
    function wordless() { return count(transcript(), '"operation":"enqueue"}') }
    function compactFor(ms) { probe.run("mkdir -p ~/.claude && printf " + ms + " > ~/.claude/standin-" + aiId + ".compact") }
    function sendBox(text) {
        view.promptBox.text = text
        probe.key(a, Qt.Key_Return)
    }
    function standinRead() { return probe.run("cat ~/.claude/standin-" + aiId + ".input") }
    /// The /compact sent, the stand-in at work on it (its Return read).
    function compactStarted() {
        var before = count(standinRead(), "/compact\u001b[201~\n")
        sendBox("/compact")
        until(function() { return drawn().slice(-2).join(" | ") === "you: /compact | now"
                                  && count(standinRead(), "/compact\u001b[201~\n") === before + 1 }, "the /compact sent and taken, Now")
    }
    function compactsDone(n) {
        patience = 30000
        until(function() { return count(transcript(), "compact_boundary") === n && sentTexts().indexOf("/compact") < 0 && !view.nowShown },
              "compact " + n + " done, its card read")
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            compactFor(9000)
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 1500 300 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view.promptBox.activeFocus }, "its Chat View, the box with the keyboard")
        },
        function() {
            sendBox("quick hello")
            until(function() { return drawn().slice(-1)[0] === "ai: Answer 1: quick hello" && !view.nowShown }, "a turn before, answered")
        },
        // ---- a line typed into the terminal while it compacts: no card
        function() { compactStarted() },
        function() {
            type(ai, "typed meanwhile\r")
            until(function() { return wordless() === 1 }, "the typed line in the queue, with no words")
        },
        function() { pause(4500) },
        function() {
            same(sentTexts(), "/compact", "the typed line: nothing claimed, the /compact not queued")
            same(cardsOf("typed meanwhile").length, 0, "no card for the typed line while it waits")
            same(drawn().filter(function(x) { return x.indexOf("(queued)") >= 0 }).length, 0, "nothing drawn queued")
            compactsDone(1)
        },
        function() {
            patience = 15000
            until(function() { return drawn().slice(-1)[0] === "ai: Answer 2: typed meanwhile" }, "the typed line answered after the compact")
        },
        function() {
            same(times(drawn(), "you: typed meanwhile"), 1, "its turn's card once")
            // ---- a prompt sent from the view while it compacts
            compactFor(9000)
            patience = 10000
            compactStarted()
        },
        function() {
            sendBox("during the compact")
            until(function() { return wordless() === 2 && sentTexts() === "/compact, during the compact (queued)" }, "sent while it compacts: Queued")
        },
        function() {
            var list = drawn()
            same(times(list, "you (queued): during the compact"), 1, "its card drawn Queued, once")
            var b = bubbleOf("during the compact")
            check(!!b && b.queued && !b.sendNowShown, "no Send Now on it while the compact runs")
            var button = named(b, "repliesSendNow")
            check(!button || !button.visible, "its Send Now not drawn")
            pause(3500)
        },
        function() {
            same(sentTexts(), "/compact, during the compact (queued)", "still Queued 3.5 s on")
            compactsDone(2)
        },
        function() {
            patience = 15000
            until(function() { return drawn().slice(-1)[0] === "ai: Answer 3: during the compact" }, "taken as the compact ends, answered")
        },
        function() { pause(1000) },
        function() {
            var list = drawn()
            same(times(list, "you: during the compact"), 1, "its turn's card once")
            same(times(list, "you (queued): during the compact"), 0, "no queued card left")
            same(view.sentPrompts.count, 0, "nothing on its way")
            check(transcript().indexOf('"sentAtMs"') >= 0, "its prompt named by its time")
            // ---- taken back with Up while it compacts
            compactFor(9000)
            patience = 10000
            compactStarted()
        },
        function() {
            sendBox("taken back")
            until(function() { return sentTexts() === "/compact, taken back (queued)" }, "taken back: Queued first")
        },
        function() {
            type(ai, "\u001b[A")
            until(function() { return count(transcript(), '"popAll"') === 1 }, "Up: popAll")
        },
        function() {
            until(function() { return sentTexts() === "/compact" }, "the card gone, as one taken back goes")
        },
        function() {
            same(cardsOf("taken back").length, 0, "no card left for it")
            compactsDone(3)
        },
        function() { pause(2500) },
        function() {
            same(cardsOf("taken back").length, 0, "no turn for it after the compact")
            same(count(transcript(), "Answer 4"), 0, "nothing answered for it")
            // ---- a /compact typed into the terminal, not sent from the view,
            // longer than a prompt waits for a tool which has stopped
            compactFor(38000)
            var before = count(standinRead(), "/compact")
            type(ai, "/compact\r")
            until(function() { return count(standinRead(), "/compact") === before + 1 }, "the /compact typed and taken")
        },
        function() {
            sendBox("during a typed compact")
            until(function() { return wordless() === 4 && sentTexts() === "during a typed compact (queued)" },
                  "sent while a typed /compact runs: Queued")
        },
        function() {
            var b = bubbleOf("during a typed compact")
            check(!!b && b.queued && !b.sendNowShown, "no Send Now on it while the typed /compact runs")
            var button = named(b, "repliesSendNow")
            check(!button || !button.visible, "its Send Now not drawn")
            patience = 40000
            pause(33000)
        },
        function() {
            same(count(transcript(), "compact_boundary"), 3, "33 s on: still compacting")
            same(sentTexts(), "during a typed compact (queued)", "33 s on: still Queued")
            compactsDone(4)
        },
        function() {
            patience = 15000
            until(function() { return drawn().slice(-1)[0] === "ai: Answer 4: during a typed compact" && view.sentPrompts.count === 0 },
                  "taken as the typed compact ends, answered")
        },
        function() {
            // ---- what a read hands the view: one with words, one without
            patience = 10000
            var now = Date.now(), s = view.sentPrompts
            function row(text, since, command) {
                return { text: text, after: 1e15, since: since, queued: false, wasQueued: false, leftAt: 0, command: command }
            }
            s.append(row("/compact", now - 3000, true))
            s.append(row("alpha", now - 2000, false))
            s.append(row("beta", now - 1000, false))
            s.append(row("gamma", now - 500, false))
            view._settleSent(["alpha", "", "", ""], [now - 1990, now - 900, now - 2990, now + 60000])
            same(sentTexts(), "/compact, alpha (queued), beta (queued), gamma",
                 "words: alpha; no words: the one sent closest before (beta), not the /compact, not gamma (sent after), none long after")
            same(view._queuedCount, 2, "two counted queued")
            view._settleSent([""], [now - 400])
            same(sentTexts(), "/compact, alpha, beta, gamma (queued)", "the next read: the one with no words takes gamma")
            s.clear()
            view._settleSent([], [])
            // ---- two of the same words: the one that waits is the later
            s.append(row("again", now - 5000, false))
            s.append(row("again", now - 2000, false))
            view._settleSent(["again"], [now - 1900])
            same(sentTexts(), "again, again (queued)", "one of two of the same words waits: the one sent last before it went in")
            s.clear()
            view._settleSent([], [])
            // ---- a /compact that waited for the turn to end, then another
            compactFor(20000)
            patience = 20000
            sendBox("a lasting task before")
            until(function() { return view._works && view.sentPrompts.count === 0 }, "a turn at work")
        },
        function() {
            sendBox("/compact")
            until(function() { return sentTexts() === "/compact (queued)" }, "the /compact Queued")
        },
        function() { until(function() { return sentTexts() === "/compact" && view._compactFrom > 0 }, "the turn over: the /compact runs") },
        function() { pause(4000) },
        function() {
            sendBox("/compact")
            until(function() { return sentTexts() === "/compact, /compact (queued)" }, "4 s on, another sent: the first still there, the second Queued")
        },
        function() { pause(4000) },
        function() {
            same(sentTexts(), "/compact, /compact (queued)", "8 s on: both still there")
            same(cardsOf("/compact").join(" | "), "you: /compact | you (queued): /compact", "each with its card")
            same(count(transcript(), "compact_boundary"), 4, "the first still runs")
            compactFor(8000)
            type(ai, "\u001b")
            until(function() { return times(drawn(), "command: /compact") === off + 1 && sentTexts() === "/compact" && view._compactFrom > 0 },
                  "called off: its command's card, the second running")
        },
        function() { pause(4000) },
        function() {
            same(sentTexts(), "/compact", "4 s on: the second's card still there")
            check(transcript().indexOf("Compaction canceled.") > 0, "the first called off, in the transcript")
            compactsDone(5)
        },
        function() { same(times(drawn(), "command: /compact"), off + 2, "each its command's card") }
    ]
}
