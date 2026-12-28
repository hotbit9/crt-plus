// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Escape in a pane's Chat View stops the turn its AI tool (ai-standin.zsh,
// taken for Claude Code) works on, where the keyboard is in the view and
// nothing nearer takes it: in the empty box; in a reply's text, selected by
// a drag; the moment after a prompt's Return, before the tool tells of its
// turn; while a /compact runs (Compacting…), the tool's title at rest. A
// card selected takes the first Escape (let go, the keyboard to the box), the
// second stops; with text in the box the first clears it, Undo bringing it
// back with its pictures, and the second stops; with Shift held it reaches no tool. Dictation and a notice over the box take it first
// from a reply's text too, as in the box. Codex stops with Escape too
// (AiCatalog); Copilot CLI with two, which one Escape sends, the second on
// its own 0.3 s after the first, another press meanwhile sending no more (a
// stand-in named copilot, in a pane beside). While a question of the tool's
// waits on its screen, whether its title rests or says that it works,
// neither Escape nor a prompt's Return reaches the tool, which they would
// answer; the question card shows it in Now's place (question.qml), and the
// box takes nothing, its text kept.
// cocoa only.
import QtQuick
import "../../app/qml/AiCatalog.js" as AiCatalog
DashboardDriver {
    id: t
    readonly property string aiId: "e5c4e5c4-1111-4222-8333-555555555555"
    readonly property string copilotId: "c0c0c0c0-1111-4222-8333-555555555555"
    // The stand-in whose input and transcript are read.
    property string standinId: aiId
    property real firstAt: 0
    property real secondAt: 0
    property var ai: null
    property int escWas: 0
    property int stopWas: 0
    property int task: 0
    property int readWas: 0
    readonly property string pictures: probe.env("PICTURES")
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/escape-" + name + ".png"
        windowRoot().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }

    function standinRead() { return probe.run("cat ~/.claude/standin-" + standinId + ".input") }
    function transcript() { return probe.run("cat ~/.claude/projects/-standin/" + standinId + ".jsonl") }
    function times(text, part) { return text.split(part).length - 1 }
    /// Escapes the stand-in read alone, not those of a paste's marks.
    function escapes() { return (standinRead().match(/\u001b(?!\[20[01]~)/g) || []).length }
    function stops() { return times(transcript(), "[Request interrupted by user]") }
    function pressEscape() { probe.press(a, "\u001b", "\u001b", 53, 0) }
    function working() { return ai.terminal.aiState === "working" }
    function clickAt(p) {
        probe.mouse(a, 1, p.x, p.y)
        probe.mouse(a, 0, p.x, p.y)
        probe.mouse(a, 2, p.x, p.y)
    }
    /// The card of the person's prompt `text`.
    function youOf(text) {
        return all(view, function(i) { return i.objectName === "repliesYou" && i.visible && i.text === text }, true)[0] || null
    }
    /// The last of the tool's replies' text.
    function lastAnswer() {
        var r = all(view, function(i) { return i.objectName === "repliesBody" && i.visible && i.text.indexOf("Answer") === 0 }, true)
        return r[r.length - 1] || null
    }
    /// Some of the last reply's text selected by a drag, the keyboard in it.
    function selectInReply() {
        var body = lastAnswer()
        if (!body) return check(false, "a reply")
        laidOut(body)
        var y = body.height / 2, from = body.mapToItem(null, 2, y), to = body.mapToItem(null, Math.min(body.width - 2, 60), y)
        probe.mouse(a, 1, from.x, from.y)
        probe.mouse(a, 0, from.x, from.y)
        for (var k = 1; k <= 6; k++) probe.mouse(a, 1, from.x + (to.x - from.x) * k / 6, from.y)
        probe.mouse(a, 2, to.x, to.y)
        until(function() { return body.activeFocus && body.selectedText !== "" && view.selectedCard === "" }, "the reply's text selected, the keyboard in it, no card selected")
    }
    function startTurn() {
        task++
        view.promptBox.forceActiveFocus()
        view.promptBox.text = "task " + task
        probe.key(a, Qt.Key_Return)
    }
    /// Its question the last thing on its screen (ai-standin.zsh's "asks").
    function asking() { return /Esc to cancel\s*$/.test(ai.terminal.recentText(ai.terminal.screenLines())) }
    function measure(when) {
        say("      " + when + ": aiState " + ai.terminal.aiState + ", _works " + view._works + ", _onItsWay " + view._onItsWay
            + ", _escapeStops " + view._escapeStops + ", nowShown " + view.nowShown + ", Now \"" + view._nowWords + "\"")
    }
    /// A question asked (ai-standin.zsh's "asks"), its title `mode` ("" at
    /// rest, "turning"). Escape, and a prompt's Return, reach no tool, as
    /// soon as it is drawn and once it has been up 2 s; the question card
    /// shows it, and the box takes nothing until it is answered, keeping
    /// what was in it.
    function aQuestion(mode) {
        var what = mode === "" ? "a question" : "a question, the mark turning"
        return settled(what).concat([
            function() {
                patience = 10000
                probe.run("printf '" + mode + "' > ~/.claude/standin-" + aiId + ".asks")
                check(!ai.terminal.autoAnswerEffective, what + ": no auto-answer")
                view.promptBox.forceActiveFocus()
                view.promptBox.text = "asks to run ls"
                probe.key(a, Qt.Key_Return)
                until(asking, what + " drawn")
            },
            function() {
                measure(what + ", just drawn")
                before()
                readWas = standinRead().length
                pressEscape()
                view.promptBox.text = "for later"
                probe.key(a, Qt.Key_Return)
                pause(600)
            },
            function() {
                same(escapes() - escWas, 0, what + " just drawn: Escape reaches no tool")
                same(standinRead().length - readWas, 0, what + " just drawn: nothing reaches it, Return neither")
                check(asking(), what + ": still waiting")
                same(view.promptBox.text, "for later", what + ": the box keeps its text")
                pause(1500)
            },
            function() {
                measure(what + ", up 2 s")
                check(view.nowShown && view.paused && named(view, "repliesQuestion").visible && !named(view, "repliesNow").visible,
                      what + ": the question card shows it, in Now's place")
                picture(mode === "" ? "question" : "question-turning")
                check(view.promptBox.readOnly && view.promptBox.placeholderText === "Answer Claude Code's question above",
                      what + ": the box takes nothing")
                before()
                readWas = standinRead().length
                pressEscape()
                probe.key(a, Qt.Key_Return)
                pause(600)
            },
            function() {
                same(escapes() - escWas, 0, what + " up 2 s: Escape reaches no tool")
                same(standinRead().length - readWas, 0, what + " up 2 s: nothing reaches it, Return neither")
                check(asking(), what + ": still waiting")
                ai.terminal.sendKeys("1")
                patience = 10000
                until(function() { return !asking() && atRest() && !view.locked }, what + ": answered, the turn ended, the box open")
            },
            function() {
                check(!view.paused, what + ": Now no longer waiting")
                same(view.promptBox.text, "for later", what + ": its text still in the box")
                view.promptBox.text = ""
            }
        ])
    }
    function atRest() { return !working() && !view._works }
    function atWork() { return working() && view._works }
    property string draft: ""
    function before() { escWas = escapes(); stopWas = stops() }
    function stopped() { return stops() > stopWas }
    /// The turn going on at work, Escape in `where`: it stops, the tool
    /// having read one Escape.
    function stopsFrom(where) {
        patience = 4000
        until(stopped, "Escape in " + where + ": the turn stopped")
    }
    function oneEscape(where) {
        patience = 10000
        same(escapes() - escWas, 1, "Escape in " + where + ": one Escape the tool read")
    }
    /// At rest, and past interrupt()'s 1.5 s after the last Escape that stopped.
    function settled(what) {
        return [
            function() { patience = 20000; until(atRest, "at rest before " + what) },
            function() { pause(1600) }
        ]
    }
    /// A turn started, at work.
    function aTurn(what) {
        return settled(what).concat([
            function() { patience = 10000; startTurn(); until(atWork, "at work: " + what) },
            function() { pause(400) }
        ])
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            same(AiCatalog.interruptKeys("Codex"), "\u001b", "Codex: Escape stops its turn")
            same(AiCatalog.interruptKeys("Claude Code"), "\u001b", "Claude Code: Escape stops its turn")
            same(AiCatalog.interruptKeys("Copilot CLI"), "\u001b", "Copilot CLI: Escape stops its turn")
            check(typeof AiCatalog.interruptsTwice === "function"
                  && AiCatalog.interruptsTwice("Copilot CLI") && !AiCatalog.interruptsTwice("Claude Code")
                  && !AiCatalog.interruptsTwice("Codex"), "Copilot CLI alone takes it twice")
            same(AiCatalog.interruptKeys("Antigravity CLI"), "", "Antigravity CLI: none known")
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 8000 300 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view.promptBox.activeFocus }, "its Chat View, the box with the keyboard")
        }
    ].concat(aTurn("the empty box"), [
        // ---- the empty box: Escape with Shift held stops nothing, as before
        function() {
            before()
            probe.press(a, "\u001b", "\u001b", 53, 4)
            pause(500)
        },
        function() {
            same(escapes() - escWas, 0, "Shift-Escape in the empty box reaches no tool")
            check(atWork(), "the turn goes on")
        },
        function() { before(); pressEscape(); stopsFrom("the empty box") },
        function() { oneEscape("the empty box") }
    ], aTurn("a draft"), [
        // ---- a draft in the box: the first Escape clears it, the second stops
        function() {
            view.promptBox.text = ""
            view.promptBox.insert(0, "a draft ")
            probe.copyPicture(32, 24)
            view.paste()
            draft = view.promptBox.text
            check(/^a draft \[Image.*\] $/.test(draft), "a draft with a picture: " + draft)
            picture("draft")
            pause(400)
        },
        function() {
            before()
            pressEscape()
            pause(1000)
        },
        function() {
            same(view.promptBox.text, "", "the first Escape: the box cleared")
            same(escapes() - escWas, 0, "the first Escape reaches no tool")
            check(atWork(), "the turn goes on")
            view.promptBox.undo()
            same(view.promptBox.text, draft, "Undo: the draft back")
            same(view._partsOf(view.promptBox.text).filter(function(p) { return p.picture !== undefined }).length, 1, "its picture with it")
            pressEscape()
            same(view.promptBox.text, "", "cleared again")
            pressEscape()
            stopsFrom("the box just cleared")
        },
        function() { oneEscape("the box just cleared") }
    ], aTurn("a card selected"), [
        // ---- a card selected: the first Escape lets it go, the second stops
        function() {
            var card = youOf("task " + task), body = card ? named(card, "repliesBody") : null
            if (!body) return check(false, "the prompt's card")
            clickAt(laidOut(body).mapToItem(null, 10, body.height / 2))
            until(function() { return view.selectedCard !== "" }, "the card selected")
        },
        function() {
            before()
            pressEscape()
            pause(1000)
        },
        function() {
            same(view.selectedCard, "", "the first Escape: the card let go")
            check(view.promptBox.activeFocus, "the first Escape: the box with the keyboard")
            same(escapes() - escWas, 0, "the first Escape reaches no tool")
            check(atWork(), "the turn goes on")
            pressEscape()
            stopsFrom("the box after the card")
        },
        function() { oneEscape("the box after the card") }
    ], settled("a reply"), [
        // A reply to select in: a turn of 150 ms (ai-standin.zsh), let end.
        function() {
            view.promptBox.forceActiveFocus()
            view.promptBox.text = "quick reply"
            probe.key(a, Qt.Key_Return)
            patience = 10000
            until(function() { return lastAnswer() !== null }, "a reply")
        }
    ], aTurn("a reply's text selected"), [
        // ---- a reply's text selected by a drag: the keyboard in the reply
        function() { selectInReply() },
        function() { before(); pressEscape(); stopsFrom("a reply's text") },
        function() { oneEscape("a reply's text") }
    ], aTurn("dictation, the keyboard in a reply"), [
        // ---- dictation, then a notice, the keyboard in a reply's text: each
        // takes Escape first, as in the box
        function() {
            view.toggleDictation()
            until(function() { return view.listening }, "listening")
        },
        function() { selectInReply() },
        function() {
            before()
            pressEscape()
            until(function() { return speech.dictationState === "finishing" }, "dictation, the keyboard in a reply: Escape closes the microphone")
        },
        function() {
            pause(300)
        },
        function() {
            same(escapes() - escWas, 0, "dictation, the keyboard in a reply: Escape reaches no tool")
            check(atWork(), "the turn goes on")
            speechStandIn.heardAll("")
            until(function() { return !view._dictating }, "dictation over")
        },
        function() {
            view.promptBox.text = ""
            view.speechNotice = { code: "failed", message: "A notice" }
            selectInReply()
        },
        function() {
            before()
            pressEscape()
            pause(300)
        },
        function() {
            same(view.speechNotice, null, "a notice, the keyboard in a reply: Escape lets it go")
            same(escapes() - escWas, 0, "a notice, the keyboard in a reply: Escape reaches no tool")
            check(atWork(), "the turn goes on")
            pressEscape()
            stopsFrom("a reply's text, the notice gone")
        },
        function() { oneEscape("a reply's text, the notice gone") }
    ], settled("Return"), [
        // ---- right after Return: Now shows, the tool not yet telling of its turn
        function() {
            patience = 10000
            view.promptBox.forceActiveFocus()
            task++
            view.promptBox.text = "task " + task
            probe.key(a, Qt.Key_Return)
            check(view.nowShown && !view._works, "right after Return: Now shows, the tool not yet at work")
            before()
            pressEscape()
            stopsFrom("the box right after Return")
        },
        function() { oneEscape("the box right after Return") }
    ], aQuestion(""), aQuestion("turning"), settled("/compact"), [
        // ---- /compact: Compacting…, its title at rest
        function() {
            patience = 10000
            probe.run("printf 4000 > ~/.claude/standin-" + aiId + ".compact")
            view.promptBox.text = "/compact"
            probe.key(a, Qt.Key_Return)
            until(function() { return view.nowShown && view._nowWords === "Compacting…" }, "Compacting… shown")
        },
        function() { pause(800) },
        function() {
            check(!working(), "Compacting…: the tool's title at rest")
            before()
            pressEscape()
            pause(300)
        },
        // Called off, as Claude Code does (measured, 2.1.357).
        function() {
            check(view._interruptedAt > 0 && Date.now() - view._interruptedAt < 1500, "Escape while Compacting…: the tool told to stop")
            patience = 20000
            until(function() { return transcript().indexOf("Compaction canceled.") >= 0 }, "the compact called off")
        },
        function() { pause(800) },
        function() { patience = 10000; same(escapes() - escWas, 1, "Escape while Compacting…: one Escape the tool read")
                       same(transcript().indexOf("compact_boundary"), -1, "nothing compacted") },
        // ---- Copilot CLI: a stand-in by its name, beside
        function() {
            ai.split(Qt.Horizontal)
            until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it")
        },
        function() {
            ai = leaves(a, 0)[1]
            standinId = copilotId
            type(ai, "ARGV0=copilot zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + copilotId + " 8000 300 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiTool === "Copilot CLI" }, "a stand-in taken for Copilot CLI")
        },
        function() {
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view.promptBox.activeFocus }, "its Chat View, the box with the keyboard")
        }
    ], aTurn("Copilot CLI's Escapes"), [
        function() {
            before()
            firstAt = Date.now()
            pressEscape()
            pause(120)
        },
        function() {
            same(escapes() - escWas, 1, "Copilot CLI: the first Escape at once, alone")
            // Another press meanwhile: no more sent.
            pressEscape()
            patience = 4000
            until(function() {
                if (escapes() - escWas < 2) return false
                secondAt = Date.now()
                return true
            }, "Copilot CLI: a second Escape")
        },
        function() {
            check(secondAt - firstAt >= 250, "the second on its own, 0.3 s after the first: " + Math.round(secondAt - firstAt) + " ms")
            pause(1500)
        },
        function() { patience = 10000; same(escapes() - escWas, 2, "two presses in a row: two Escapes, no more") }
    ])
}
