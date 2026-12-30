// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's chat as remote clients are told it (ChatFeed), and what they ask
// for in it, over ai-standin.zsh taken for Claude Code. Every message is
// taken in as a remote client does: numbered from 0 with none missing, the
// state first, the turns by their place. The first load says when it is
// whole, also with no turn yet; a prompt is on its way, then its turn is
// there with its reply, and the pane's own Chat View shows it too, as one
// sent there shows here. One whose id came before is not sent again; one
// with a picture goes with it, or, the picture not taken, not at all, and
// what was typed is out of the tool's prompt again; with words of the
// person's unsent there nothing goes. A chat closed as its prompt goes: it
// goes all the same. A question is told with its options, answered once by
// a pick and once in words, no prompt goes meanwhile, and one that is gone
// is not answered. A stop ends the turn; one before the tool wrote anything
// brings the prompt back, for the remote client's box, not the pane's.
// Opened again, everything comes afresh; the tool gone, it says so; opened
// with none known, it waits for one a while before it does. With no daemon.
// cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "cfcfcfcf-1111-4222-8333-555555555555"
    readonly property string shotName: "0a0a0a0a-1111-4222-8333-444444444444.png"
    property var ai: null
    property int readWas: 0
    property double since: 0
    property string answer: ""
    property int answers: 0
    property string firstId: ""

    // ---- the remote client's side
    property real epoch: -1
    property int next: 0
    property int wrong: 0
    property int epochs: 0
    property var state: ({})
    property var turns: ({})
    property var commands: ({})
    property var sent: []
    property var question: ({})
    property var withdrawn: []
    property var notes: []
    property string gone: ""
    property bool loaded: false
    property var slash: null
    property int slashes: 0
    property var states: []     // each state a prompt had, "text:state"
    property var thinkings: []  // each `thinking` a state had, one after another
    function take(kind, ep, seq, json) {
        if (ep !== epoch) {
            if (seq !== 0 || kind !== 1 || ep <= epoch) { wrong++; say("      epoch " + ep + ", seq " + seq + ", kind " + kind) }
            epoch = ep
            epochs++
            next = 0
            state = ({}); turns = ({}); commands = ({}); sent = []; question = ({}); withdrawn = []; loaded = false; gone = ""; slash = null
        }
        if (seq !== next) { wrong++; say("      seq " + seq + " for " + next) }
        next = seq + 1
        var b = JSON.parse(json)
        if (kind === 1) {
            state = b
            if (b.thinking !== undefined && b.thinking !== thinkings[thinkings.length - 1]) thinkings = thinkings.concat([b.thinking])
            if (b.thinking !== undefined && (!b.working || b.note !== "")) { wrong++; say("      thinking beside a note, or at rest") }
        }
        else if (kind === 2) {
            var i, all = turns, lines = commands
            for (i = 0; i < (b.turns || []).length; i++) all[b.turns[i].at] = b.turns[i]
            for (i = 0; i < (b.commands || []).length; i++) lines[b.commands[i].at] = b.commands[i]
            for (i = 0; i < (b.withdrawn || []).length; i++) delete all[b.withdrawn[i].at]
            withdrawn = withdrawn.concat(b.withdrawn || [])
            turns = all
            commands = lines
            for (i = 0; i < (b.notes || []).length; i++) {
                if (!all[b.notes[i].turn]) say("      a note before its turn")
                notes = notes.concat([b.notes[i]])
            }
            if (b.loaded) loaded = true
            if (b.slash) { slash = b.slash; slashes++ }
        } else if (kind === 3) {
            sent = b.sent
            for (i = 0; i < sent.length; i++) {
                var now = sent[i].text + ":" + sent[i].state
                if (states.indexOf(now) < 0) states = states.concat([now])
            }
        } else if (kind === 4) question = b
        else if (kind === 5) gone = b.reason
        return true
    }
    function feed() { return ai.terminal.chatFeed }
    function openChat() {
        ai.terminal.openChatFeed(20)
        // Only the first time: it is kept a while.
        if (feed().publish !== take) {
            feed().publish = take
            feed().open(20)
        }
    }
    function act(action, args) {
        answer = ""
        feed().carryOut(action, args, function(outcome) { answers++; answer = outcome })
    }
    function newId() { return app.mintUuid ? app.mintUuid() : probe.run("uuidgen | tr A-F a-f").trim() }
    function sendIt(text) { var id = newId(); act(1, { id: id, parts: [{ text: text }] }); return id }
    function turnOf(text) {
        for (var at in turns) if (turns[at].prompt === text) return turns[at]
        return null
    }
    function answered(text) {
        var turn = turnOf(text)
        return !!turn && turn.ended && turn.replies.length > 0 && going() === 0 && !state.working
    }
    /// The prompts not read as turns yet, but those that failed, kept a minute.
    function going() { return sent.filter(function(s) { return s.state !== "failed" }).length }
    /// What the tool said on its way in the turn of `text`, as told here.
    function notesOf(text) {
        var turn = turnOf(text)
        return notes.filter(function(n) { return !!turn && n.turn === turn.at }).map(function(n) { return n.text }).join(",")
    }
    function count(text) { return Object.keys(turns).filter(function(at) { return turns[at].prompt === text }).length }

    // ---- the tool's
    function startTool() { type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 7000 0 pictures composer\n") }
    function read() { return probe.run("cat ~/.claude/standin-" + aiId + ".input") }
    function readSince() { return read().slice(readWas) }
    function markRead() { readWas = read().length }
    function transcript() { return probe.run("cat ~/.claude/projects/-standin/" + aiId + ".jsonl") }
    function written(text) { return transcript().split("\n").filter(function(l) { return l.indexOf('"kind":"human"') >= 0 && l.indexOf(text) >= 0 }).length }
    function stops() { return transcript().split("[Request interrupted by user]").length - 1 }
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
    function atRest() { return !state.working && going() === 0 && toolPrompt() === "❯" }
    function rest(what) { return function() { patience = 20000; until(atRest, "at rest before " + what) } }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            probe.run("mkdir -p \"$HOME/Library/Application Support/CRT Plus/Image Pastes\" && printf png > \"$HOME/Library/Application Support/CRT Plus/Image Pastes/" + shotName + "\"")
            probe.run("mkdir -p ~/.claude/commands && printf -- '---\\ndescription: Say hello to someone\\nargument-hint: <name>\\n---\\nHello\\n' > ~/.claude/commands/greet.md")
            startTool()
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        // ---- opened, no turn yet
        function() {
            probe.reduceMotion(true)
            openChat()
            until(function() { return loaded && slash }, "the chat opened, its first load whole, and the slash commands")
        },
        function() {
            same(state.v + " " + state.tool + " " + state.toolName, "1 claude Claude Code", "the tool")
            same(state.working, false, "not working")
            same(JSON.stringify(state.features) + state.maxPictures, '["pictures"]6', "it takes pictures")
            check(/^#[0-9a-f]{6}$/i.test(state.fg) && /^#[0-9a-f]{6}$/i.test(state.bg), "its colors: " + state.fg + " " + state.bg)
            check(["crtPlus", "colors", "colorsAndFont"].indexOf(state.look) >= 0, "its look: " + state.look)
            same(Object.keys(turns).length, 0, "no turn")
            var greet = slash.filter(function(c) { return c.name === "greet" })
            same(greet.length + JSON.stringify(greet[0] || null), '1{"name":"greet","hint":"<name>","about":"Say hello to someone","from":"' + (greet[0] || {}).from + '","opens":false}', "a command the person added")
            check(slash.length > 1 && slash[0].name !== "greet", "after the tool's own: " + slash.length)
            same(slashes, 1, "told once")
            // ---- a prompt
            firstId = sendIt("quick hello")
            until(function() { return answered("quick hello") }, "a prompt, its turn and its reply")
        },
        function() {
            same(answer, "ok", "taken on")
            same(turnOf("quick hello").replies[0].text, "Answer 1: quick hello", "its reply")
            check(states.indexOf("quick hello:sending") >= 0 && states.indexOf("quick hello:onItsWay") >= 0, "typed, then on its way: " + states.join(", "))
            check(turnOf("quick hello").when > Date.now() - 60000 && turnOf("quick hello").sender === "", "when, and the person's own")
            // ---- the same id again
            markRead()
            act(1, { id: firstId, parts: [{ text: "quick hello" }] })
            same(answer, "ok", "the same id again: answered as taken on")
            pause(1500)
        },
        function() {
            same(readSince(), "", "and nothing goes")
            // ---- what is no picture of a remote client's
            var bad = ["../../../shot.png", "/etc/hosts", "none.png", "0b0b0b0b-1111-4222-8333-444444444444.png", "../Image Pastes/" + shotName]
            for (var i = 0; i < bad.length; i++) {
                act(1, { id: newId(), parts: [{ picture: bad[i] }, { text: "x" }] })
                same(answer, "failed", "no picture: " + bad[i])
            }
            act(1, { id: "no id", parts: [{ text: "x" }] })
            same(answer, "failed", "no id")
            act(1, { id: newId(), parts: [{ text: "  " }] })
            same(answer, "failed", "no words")
            act(77, {})
            same(answer, "unknown", "no such action")
            same(readSince(), "", "nothing went for any")
        },
        rest("a picture"),
        function() {
            act(1, { id: newId(), parts: [{ text: "quick look at " }, { picture: shotName }, { text: " please" }] })
            until(function() { return written("quick look at ") === 1 && atRest() }, "a prompt with a picture, answered")
        },
        function() {
            check(/<taken 1>/.test(readSince()) && !/early/.test(readSince()), "its mark waited for")
            same(count("quick look at [Image #1] please"), 1, "its turn, with the picture's mark")
            // ---- a picture the tool does not take in time
            markRead()
            ai.terminal._pictureWaitMost = 100
            act(1, { id: newId(), parts: [{ text: "quick drop " }, { picture: shotName }] })
            patience = 8000
            until(function() { return sent.length === 1 && sent[0].state === "failed" }, "a picture not taken: failed")
        },
        function() {
            ai.terminal._pictureWaitMost = 10000
            check(/did not take the picture/.test(sent[0].reason), "why: " + sent[0].reason)
            same(sent[0].pictures, 1, "with its picture counted")
            same(readSince().indexOf("\n"), -1, "no Return")
            same(toolPrompt(), "❯", "out of the tool's prompt again")
            // ---- words of the person's in the tool's prompt
            ai.terminal.sendKeys("my own words")
            until(function() { return toolPrompt() === "❯ my own words" }, "words of the person's in the tool's prompt")
        },
        function() { sendIt("quick over"); until(function() { return answer !== "" }, "a prompt meanwhile, answered") },
        function() {
            same(answer, "line waiting", "not sent over them")
            same(toolPrompt(), "❯ my own words", "which stay")
            ai.terminal.sendKeys(new Array(13).join("\x7f"))
            until(function() { return toolPrompt() === "❯" }, "taken out")
        },
        // ---- the pane's own Chat View beside it
        function() {
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.shown && view.opacity === 1 }, "the pane's Chat View")
        },
        function() {
            states = []
            view.promptBox.text = "quick from the Mac"
            view.send()
            until(function() { return count("quick from the Mac") === 1 && turnOf("quick from the Mac").replies.length > 0 }, "one sent there: its turn here")
        },
        function() {
            check(states.indexOf("quick from the Mac:onItsWay") >= 0, "on its way here too: " + states.join(", "))
            until(function() { return !state.working && toolPrompt() === "❯" }, "at rest")
        },
        function() {
            sendIt("one from afar")
            until(function() { return view.sentPrompts.count === 1 || all(view, function(i) { return i.objectName === "repliesYou" && i.visible && i.text === "one from afar" }).length === 1 }, "one sent here: shown there")
        },
        // ---- a stop
        function() { until(function() { return state.working && state.canStop && !!turnOf("one from afar") }, "at work, and can be stopped") },
        function() { pause(1300) },
        function() {
            check(state.since > Date.now() - 20000 && state.since <= Date.now(), "since when it works")
            act(2, {})
            same(answer, "ok", "a stop taken on")
            act(2, {})
            until(function() { return stops() === 1 && !state.working }, "stopped")
        },
        function() { pause(1500) },
        function() {
            same(stops(), 1, "once, for two")
            same(count("one from afar"), 1, "its turn stays")
        },
        // ---- one queued, sent now; one typed in the terminal first, as the
        // stand-in draws its box again only as a turn ends
        function() { ai.terminal.sendKeys("quick after the stop\n"); until(function() { return answered("quick after the stop") && atRest() }, "at rest before a queue") },
        function() { sendIt("first at work"); until(function() { return state.working && !!turnOf("first at work") }, "at work again") },
        function() {
            same(state.canSendNow, false, "nothing waits yet")
            markRead()
            act(10, {})
            same(answer, "ok", "sent now with nothing waiting")
            pause(800)
        },
        function() {
            same(readSince(), "", "no key goes for it")
            // From the pane's own box: the stand-in draws no empty prompt as
            // it works, without which one sent from here is kept back.
            view.promptBox.text = "quick and waiting"
            view.send()
            until(function() { return states.indexOf("quick and waiting:queued") >= 0 && state.canSendNow }, "one waits, and can be sent now")
        },
        function() {
            check(state.working && !turnOf("first at work").ended, "the first still at work")
            check(!!state.note && notesOf("first at work").split(",").indexOf(state.note) < 0, "what it says now, not among its notes yet: " + state.note + " / " + notesOf("first at work"))
            markRead()
            act(10, {})
            same(answer, "ok", "sent now")
            act(10, {})
            until(function() { return !!turnOf("quick and waiting") && going() === 0 }, "taken from the queue")
        },
        function() {
            same(readSince().split("\u0018\u0013").length - 1, 1, "its keys once, for two")
            same(state.canSendNow, false, "nothing waits any more")
            until(function() { return answered("quick and waiting") }, "and answered")
        },
        function() {
            same(count("quick and waiting"), 1, "once")
            var said = notesOf("first at work").split(",")
            check(said.length >= 2 && said.every(function(n, i) { return n.indexOf("Step " + (i + 1) + " of ") === 0 }),
                  "what the tool said on its way in the turn before, each once, in order: " + said.join(","))
        },
        // ---- a prompt given back; one typed in the terminal first, as the
        // stand-in draws its box again only as a turn ends
        function() { pause(500) },
        function() { ai.terminal.sendKeys("quick typed\n"); until(function() { return answered("quick typed") && atRest() }, "one typed in the terminal: its turn here") },
        // with the profile's own words for "Thinking…"
        function() {
            same(thinkings.length, 0, "a profile with no words of its own: none told")
            ai.terminal.profileSettings.thinkingMessages = "ONE…\n\n TWO… \nTHREE…"
            ai.terminal.profileSettings.compactingMessage = " PACKING… "
        },
        function() { sendIt("ponder this one"); patience = 12000; until(function() { return !!turnOf("ponder this one") && state.working && state.canStop }, "one it only thinks about") },
        function() { pause(3500) },
        function() {
            check(["ONE…", "TWO…", "THREE…"].indexOf(state.thinking) >= 0, "the profile's words told: " + state.thinking)
            same(state.thinking, view._nowWords, "the ones the pane's own Chat View shows")
            same(thinkings.length, 1, "and one line all the while: " + thinkings.join())
        },
        function() { withdrawn = []; act(2, {}); until(function() { return withdrawn.length > 0 }, "stopped: given back") },
        function() { pause(2500) },
        function() {
            same(withdrawn.filter(function(w) { return w.draft === "ponder this one" }).length, 1, "its words for the remote client's box, once")
            same(count("ponder this one"), 0, "its turn gone")
            same(toolPrompt(), "❯", "out of the tool's prompt")
            same(view.promptBox.text, "", "and not in the pane's own box")
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "the terminal")
        },
        // ---- a question, picked
        rest("a question"),
        function() { sendIt("chooses a color"); until(function() { return !!question.options && question.options.length === 4 }, "a question") },
        function() {
            same(question.options.map(function(o) { return o.title }).join(), "Red,Green,Blue,Write-in...", "its options")
            check(/Which color do you pick/.test(question.text) && question.options[3].words === true && !question.options[0].words && question.canSkip, "its text, the one for words, and that it can be skipped")
            check(!state.working && !state.canStop, "not at work meanwhile")
            markRead()
            sendIt("quick over it")
            until(function() { return answer !== "" }, "a prompt meanwhile, answered")
        },
        function() {
            same(answer, "busy", "not sent into it")
            act(2, {})
            same(answer, "busy", "nor a stop")
            act(3, { question: "00000000-0000-4000-8000-000000000000", option: 0 })
            same(answer, "gone", "an answer to another question")
            act(3, { question: question.id, option: 9 })
            same(answer, "failed", "an option it has not")
            same(readSince(), "", "nothing went for any")
            firstId = question.id
            act(3, { question: question.id, option: 1 })
            same(answer, "ok", "Green picked")
            until(function() { return !question.options && /Picked: Green/.test(ai.terminal.recentText(40)) }, "the tool has it, the question gone")
        },
        function() {
            act(3, { question: firstId, option: 1 })
            same(answer, "gone", "answered again: gone")
        },
        // ---- and in words
        rest("a question again"),
        function() { sendIt("chooses once more"); until(function() { return !!question.options && !question.answering }, "a question again") },
        function() {
            check(question.id !== firstId, "another id")
            act(5, { question: question.id, option: 3, text: "a deep\nteal" })
            same(answer, "ok", "an answer in words")
            until(function() { return !question.options && /Picked: a deep teal/.test(ai.terminal.recentText(40)) }, "the tool has it, on one line")
        },
        // ---- closed as its prompt goes, and opened again
        rest("closing"),
        function() {
            markRead()
            sendIt("quick goodbye")
            same(answer, "ok", "a prompt taken on")
            ai.terminal.closeChatFeed()
            until(function() { return written("quick goodbye") === 1 }, "the chat closed at once: the prompt goes all the same")
        },
        function() { pause(1500) },
        function() {
            var was = epoch
            openChat()
            check(epoch > was, "opened again: a new epoch")
            until(function() { return loaded && answered("quick goodbye") }, "everything afresh")
        },
        function() {
            same(count("quick goodbye"), 1, "that prompt once")
            same(turnOf("quick hello") !== null && turnOf("quick from the Mac") !== null, true, "and the ones before")
            same(state.hasEarlier, false, "none earlier")
            act(9, { earlier: 50 })
            same(answer, "ok", "earlier ones asked for")
            // ---- a compact, in the profile's words
            probe.run("echo 3000 > ~/.claude/standin-" + aiId + ".compact")
            sendIt("/compact")
            until(function() { return state.working && state.note === "PACKING…" }, "a compact, in the profile's words")
        },
        function() { patience = 15000; until(function() { return !state.working && going() === 0 }, "compacted") },
        // typed in the terminal, as the stand-in draws its box again only as
        // a turn ends
        function() { ai.terminal.sendKeys("quick after the compact\n"); until(function() { return answered("quick after the compact") && atRest() }, "at rest after it") },
        function() {
            probe.run("rm ~/.claude/standin-" + aiId + ".compact")
            // ---- a shell the tool left running
            same(state.rest, undefined, "nothing left running")
            leaveShell(aiId)
            sendIt("shell left")
            until(function() { return answered("shell left") && !state.working && /\n/.test(state.rest || "") }, "a prompt that leaves a shell running")
        },
        function() {
            same(state.rest + " | " + state.working + " | " + state.caption.work, "1 shell still running\nServe the page | false | 1 shell", "told with what it does, the tool at rest")
            probe.run("rm ~/.claude/standin-" + aiId + ".footer")
            sendIt("quick last")
            until(function() { return state.working && state.rest === undefined }, "not told while it works")
        },
        function() { until(function() { return answered("quick last") }, "its answer") },
        function() {
            same(state.rest, undefined, "nor after it")
            // ---- the tool quits
            type(ai, "\u0003")
            patience = 15000
            until(function() { return gone !== "" }, "the tool quit")
        },
        function() {
            same(gone, "ended", "and it says so")
            same(wrong, 0, "every message in its order, the state first (" + epochs + " epochs)")
            // ---- opened with no tool known: as one the app has not seen yet
            gone = ""
            since = Date.now()
            ai.terminal.openChatFeed(20)
            same(gone, "", "opened with no tool: not over at once")
            until(function() { return gone === "ended" }, "over once none was found")
        },
        function() {
            check(Date.now() - since > 2500, "after a while")
            readWas = epochs
            gone = ""
            loaded = false
            startTool()
            ai.terminal.openChatFeed(20)
            until(function() { ai.terminal.aiRunningNow(); return gone !== "" || epochs > readWas && loaded }, "opened as the tool starts")
        },
        function() {
            same(gone, "", "the chat starts, never said to be over")
            same(wrong, 0, "the state first there too")
            same(state.tool, "claude", "with its tool")
        }
    ]
}
