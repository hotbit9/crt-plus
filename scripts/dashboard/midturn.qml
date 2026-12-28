// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A prompt Claude Code takes in while it works (a "queued_command" in its
// transcript) is answered by the first words it says after it, which the
// pane's Chat View shows as that prompt's reply as the tool goes on: words
// before a call of a tool, or a thinking block with words on a record that
// says "thinkingDisplay": "updates", which Claude Code draws as text;
// whichever comes first, also after calls of tools with none. Later ones are
// not replies, but what it says Now. Never a thinking block
// with no words, nor one with words under another display or none (its
// reasoning, summed up), nor one after a prompt of its own (a task's end) or
// after a prompt the person stopped, nor one in a turn begun as a prompt
// (AiSessionLookup.readTurns, on files written as Claude Code writes them).
// Codex takes a prompt in while it works too (Return as it runs a turn): the
// person's message in the turn it runs, after a tool's output; the first
// words it says after it, in the phase "commentary", answer it, the turn
// going on; later ones are what it says Now, and its final answer a reply
// after it. A prompt after its turn ended is a turn as any other, its
// commentary a note, as is one after a task_started whose turn before never
// ended (Codex quit as it worked, then resumed) (on files written as Codex
// 0.179 writes them).
// Then in the view, over ai-standin.zsh working without a word, a prompt sent
// from the box and taken in with ⌃X ⌃S: the first thinking block with words
// after it, past a call of a tool, shows as its reply, Now kept in sight with
// its words, its clock from 0 again; a second does not show; after another
// prompt taken in, a summed-up one does not, and the words before a call that
// come next do. And the view following its end as the feed grows from a
// contentY between two pixels, where its scroll animation leaves it mid-way
// (the Flickable putting it on one as it grows): a reply read, a prompt sent.
// And a Codex pane's Chat View, its CLI a stand-in that holds its session's
// lock (as in codexserver.qml): the prompt taken in as it works, with that
// first commentary as its reply.
// Drawn into PICTURES, when set. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string home: probe.run("printf %s \"$HOME\"")
    readonly property string pictures: probe.env("PICTURES")
    readonly property string aiId: "abababab-1111-4222-8333-444444444444"
    readonly property string firstId: "cdcdcdcd-1111-4222-8333-444444444444"
    readonly property string bothId: "efefefef-1111-4222-8333-444444444444"
    readonly property string noneId: "fafafafa-1111-4222-8333-444444444444"
    readonly property string codexId: "c0dec0de-1111-4222-8333-444444444444"
    property var turns: ({})
    property int asked: 9000
    property int request: 0
    property var ai: null
    property var codexPane: null
    property var seen: []
    property int hidden: 0
    property int before: 0

    // ---- the transcripts
    /// Each record its time, a second after the one before, from 10:00:00.
    function timed(records) {
        return records.map(function(r, i) {
            var o = JSON.parse(JSON.stringify(r))
            o.timestamp = new Date(Date.UTC(2026, 11, 21, 10, 0, i)).toISOString()
            return o
        })
    }
    /// `records` into the transcript of `id`, under HOME.
    function write(id, records) {
        var full = home + "/.claude/projects/-midturn/" + id + ".jsonl"
        probe.run("mkdir -p \"$(dirname '" + full + "')\" && cat > '" + full + "' <<'XXX'\n"
                  + timed(records).map(function(r) { return JSON.stringify(r) }).join("\n") + "\nXXX")
    }
    function asks(text) { return { type: "user", origin: { kind: "human" }, message: { role: "user", content: text } } }
    /// One record of the model's: `block`, the reason its call stopped, and
    /// the display its thinking is under (none for undefined).
    function says(block, stop, display) {
        var r = { type: "assistant", message: { id: "m", content: [block], stop_reason: stop,
                                                usage: { input_tokens: 100, output_tokens: 10 } } }
        if (display !== undefined) r.thinkingDisplay = display
        return r
    }
    function text(words, stop) { return says({ type: "text", text: words }, stop || "tool_use", "updates") }
    function thinking(words, display) { return says({ type: "thinking", thinking: words, signature: "s" }, "tool_use", display) }
    function update(words) { return thinking(words, "updates") }
    function call() { return says({ type: "tool_use", id: "c", name: "Read", input: { file_path: "/work/a.txt" } }, "tool_use", "updates") }
    function result() { return { type: "user", message: { role: "user", content: [{ type: "tool_result", tool_use_id: "c", content: "read" }] } } }
    /// A prompt sent as the tool works, taken in between two of its calls.
    function takenIn(words) {
        return [{ type: "queue-operation", operation: "enqueue", content: words },
                { type: "queue-operation", operation: "remove", content: words },
                { type: "attachment", attachment: { type: "queued_command", prompt: words, origin: { kind: "human" },
                                                    commandMode: "prompt" } }]
    }
    /// The end of a task the tool left running, taken in so.
    function notified(words) {
        return { type: "attachment", attachment: { type: "queued_command", prompt: words, origin: { kind: "task-notification" },
                                                   commandMode: "task-notification" } }
    }
    readonly property var firstRecords: [asks("First ask"), thinking("", "updates"), call(), result()]
        .concat(takenIn("Is it installed?"),
                [thinking("", "updates"), call(), result(), update("Yes, it is installed."), update("Still checking the rest."),
                 text("Looking at the logs."), call()])

    function readAll(id, program) { asked++; aiSessions.readTurns(asked, "midturn", program || "claude", id, "", 10); return asked }
    function read(id, program) { asked++; aiSessions.readTurn(asked, program || "claude", id, ""); return asked }

    // ---- Codex's rollout, its records as Codex 0.179 writes them
    function codexWrite(records) {
        var day = probe.run("date +%Y/%m/%d").trim()
        var full = home + "/.codex/sessions/" + day + "/rollout-2026-12-21T10-00-00-" + codexId + ".jsonl"
        probe.run("mkdir -p \"$(dirname '" + full + "')\" && cat > '" + full + "' <<'XXX'\n"
                  + timed(records).map(function(r) { return JSON.stringify(r) }).join("\n") + "\nXXX")
    }
    function codexEvent(kind, more) {
        var payload = { type: kind }
        for (var k in more || {}) payload[k] = more[k]
        return { type: "event_msg", payload: payload }
    }
    function codexAsks(words) {
        return { type: "response_item", payload: { type: "message", role: "user", content: [{ type: "input_text", text: words }],
                                                   internal_chat_message_metadata_passthrough: { content_item_metadata: [{ provenance: { type: "user" } }] } } }
    }
    function codexSays(phase, words) {
        return { type: "response_item", payload: { type: "message", role: "assistant", phase: phase, content: [{ type: "output_text", text: words }] } }
    }
    function codexRuns(k) {
        return [{ type: "response_item", payload: { type: "custom_tool_call", call_id: "c" + k, name: "exec", input: "sleep 6" } },
                { type: "response_item", payload: { type: "custom_tool_call_output", call_id: "c" + k, output: "done" } }]
    }
    readonly property var codexRecords: [codexEvent("task_started", { turn_id: "t1" }), codexAsks("Run the commands"),
                                         codexSays("commentary", "Running them one at a time.")]
        .concat(codexRuns(1), [codexAsks("What is 2+2?"), codexSays("commentary", "It is 4."),
                               { type: "response_item", payload: { type: "function_call", call_id: "c2", name: "exec", arguments: "{}" } },
                               { type: "response_item", payload: { type: "function_call_output", call_id: "c2", output: "done" } }],
                codexRuns(3), [codexSays("commentary", "Two more to go.")], codexRuns(4))
    Connections {
        target: aiSessions
        function onTurnRead(requestId, turn) { if (requestId > 9000) { var all = t.turns; all[requestId] = turn; t.turns = all } }
    }
    /// The turns read last: "<prompt>: <reply>, <reply>" each.
    function told() {
        return Array.prototype.map.call(turns[request].turns || [], function(turn) {
            return turn.prompt + ": " + Array.prototype.map.call(turn.replies || [], function(r) { return r.text }).join(", ")
        }).join(" | ")
    }
    function lastTurn() { var list = turns[request].turns || []; return list[list.length - 1] }

    // ---- the view
    function nowLine() { return named(view, "repliesNow") }
    function elapsed() { return nowLine().elapsed }
    function seconds() { return parseInt(elapsed(), 10) }
    function follow() {
        var n = nowLine()
        seen = [n.elapsed]
        hidden = 0
        n.elapsedChanged.connect(function() { seen = seen.concat([n.elapsed]) })
        n.visibleChanged.connect(function() { if (!n.visible) hidden++ })
    }
    function typeAndSend(words) {
        view.promptBox.text = words
        probe.key(a, Qt.Key_Return)
    }
    function answers() {
        return all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible }, false).map(function(i) { return i.text })
    }
    function answered(words) { return answers().indexOf(words) >= 0 }
    function prompted(words) {
        return all(view, function(i) { return i.objectName === "repliesYou" && i.visible && i.text === words && !i.queued }, true).length > 0
    }
    function queuedIn(words) {
        for (var i = 0; i < view.sentPrompts.count; i++)
            if (view.sentPrompts.get(i).text === words && view.sentPrompts.get(i).queued) return true
        return false
    }
    function transcript() { return probe.run("cat ~/.claude/projects/-standin/" + aiId + ".jsonl") }
    /// `records` added to the stand-in's transcript, each its time now.
    function append(records) {
        var lines = records.map(function(r) {
            var o = JSON.parse(JSON.stringify(r))
            o.timestamp = new Date().toISOString()
            return JSON.stringify(o)
        }).join("\n")
        probe.run("cat >> ~/.claude/projects/-standin/" + aiId + ".jsonl <<'XXX'\n" + lines + "\nXXX")
    }
    function press(characters, bare, code, held) { probe.press(a, characters, bare, code, held) }
    function controlXS() {
        press("\u0018", "x", 7, 1)
        press("\u0013", "s", 1, 1)
    }
    function atEnd() { return view.feed.contentY >= view.feed.contentHeight - view.feed.height - 4 }
    /// At the end, between two pixels.
    function betweenPixels() { view._setY(view.feed.contentHeight - view.feed.height - 0.4) }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/midturn-" + name + ".png"
        view.grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }

    steps: [
        // ---- what is read
        function() {
            write(firstId, firstRecords)
            request = readAll(firstId)
            until(function() { return turns[request] !== undefined }, "the turns, read as the tool works")
        },
        function() {
            same(told(), "First ask:  | Is it installed?: Yes, it is installed.",
                 "the first thinking block with words after a prompt taken in, past a call of a tool, its reply; not the next one")
            same(lastTurn().ended, false, "its turn not ended: the tool works on")
            same((lastTurn().replies[0] || {}).when, Date.UTC(2026, 11, 21, 10, 0, 10), "the reply's time its record's")
            request = read(firstId)
            until(function() { return turns[request] !== undefined }, "the last turn, for the Dashboard")
        },
        function() {
            same(turns[request].answer, "Yes, it is installed.", "the Dashboard's last answer: that reply")
            same(turns[request].note, "Looking at the logs.", "the words before a call after it: what it says Now, as before")
            write(firstId, firstRecords.concat([text("All done.", "end_turn")]))
            request = readAll(firstId)
            until(function() { return turns[request] !== undefined }, "the turns, read as the tool is done")
        },
        function() {
            same(told(), "First ask:  | Is it installed?: Yes, it is installed., All done.", "its answer as the turn ends, a reply after it")
            same(lastTurn().ended, true, "its turn ended")
            write(bothId, [asks("Second ask"), call(), result()]
                .concat(takenIn("Text first"), [text("The text came first."), update("An update after the text."), call(), result()],
                        takenIn("Update first"), [update("The update came first."), text("Then this text."), call()]))
            request = readAll(bothId)
            until(function() { return turns[request] !== undefined }, "the turns of text and updates in either order")
        },
        function() {
            same(told(), "Second ask:  | Text first: The text came first. | Update first: The update came first.",
                 "whichever comes first, words before a call or a thinking block with words, the reply; the other not")
            same(turns[request].turns.map(function(u) { return u.notes.map(function(n) { return n.text }).join(",") }).join(" | "),
                 " | An update after the text. | Then this text.", "each turn's notes, what it said on its way but its replies")
            request = read(bothId)
            until(function() { return turns[request] !== undefined }, "its last turn")
        },
        function() {
            same(turns[request].note, "Then this text.", "the text after the reply: what it says Now")
            write(noneId, [asks("Third ask"), update("An update in a turn begun as a prompt."), call(), result(),
                           notified("<task-notification>A task ended</task-notification>"), update("An update after a task's end."),
                           call(), result()]
                .concat(takenIn("Summed up"),
                        [thinking("Its reasoning, summed up.", "summarized"), thinking("Its reasoning, under no display."),
                         thinking("", "updates"), call(), result(), text("Third answer.", "end_turn"), asks("Fourth ask"), call(), result()],
                        takenIn("Stopped"),
                        [{ type: "user", message: { role: "user", content: [{ type: "text", text: "[Request interrupted by user]" }] } },
                         update("An update after the stop.")]))
            request = readAll(noneId)
            until(function() { return turns[request] !== undefined }, "the turns with none to show")
        },
        function() {
            same(told(), "Third ask:  | Summed up: Third answer. | Fourth ask:  | Stopped: ",
                 "never a thinking block in a turn begun as a prompt, one summed up or under no display, one with no words,"
                 + " one after a task's end, nor one after a stop")
            // ---- Codex
            codexWrite(codexRecords)
            request = readAll(codexId, "codex")
            until(function() { return turns[request] !== undefined }, "Codex's turns, read as it works")
        },
        function() {
            same(told(), "Run the commands:  | What is 2+2?: It is 4.",
                 "Codex: the first commentary after a prompt taken in while it works, its reply; not the next one")
            same(lastTurn().ended, false, "its turn not ended: Codex works on")
            request = read(codexId, "codex")
            until(function() { return turns[request] !== undefined }, "Codex's last turn, for the Dashboard")
        },
        function() {
            same(turns[request].answer, "It is 4.", "the Dashboard's last answer: that reply")
            same(turns[request].note, "Two more to go.", "the commentary after it: what it says Now")
            codexWrite(codexRecords.concat([codexSays("final_answer", "Done."), codexEvent("task_complete", { last_agent_message: "Done." }),
                                            codexEvent("task_started", { turn_id: "t2" }), codexAsks("Now test it"),
                                            codexSays("commentary", "Running the tests.")]))
            request = readAll(codexId, "codex")
            until(function() { return turns[request] !== undefined }, "Codex's turns, a turn later")
        },
        function() {
            same(told(), "Run the commands:  | What is 2+2?: It is 4., Done. | Now test it: ",
                 "its final answer a reply after it; a prompt after the turn ended, its commentary a note")
            request = read(codexId, "codex")
            until(function() { return turns[request] !== undefined }, "Codex's last turn")
        },
        function() {
            same(turns[request].note, "Running the tests.", "that commentary what it says Now")
            codexWrite([codexEvent("task_started", { turn_id: "t1" }), codexAsks("Look at the logs"), codexSays("commentary", "Reading them.")]
                       .concat(codexRuns(1), [codexEvent("task_started", { turn_id: "t2" }), codexAsks("Look again"),
                                              codexSays("commentary", "Reading them again.")]))
            request = readAll(codexId, "codex")
            until(function() { return turns[request] !== undefined }, "Codex's turns, resumed")
        },
        function() {
            same(told(), "Look at the logs:  | Look again: ",
                 "a prompt after a task_started, the turn before never ended: a turn of its own, its commentary a note")
            // ---- the view
            a = app.windows[0]; a.width = 1000; a.height = 640
            probe.activate(a)
            until(function() { return ready(a, 0) }, "the first shell")
        },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 60000 0 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            typeAndSend("silent first task")
            until(function() { return nowLine().visible && prompted("silent first task") }, "the prompt read, Now shown")
        },
        function() {
            typeAndSend("is it installed?")
            until(function() { return queuedIn("is it installed?") }, "a second prompt, queued")
        },
        function() {
            view.promptBox.forceActiveFocus()
            controlXS()
            until(function() { return transcript().indexOf("queued_command") >= 0 && prompted("is it installed?") }, "⌃X ⌃S: taken in, read as a prompt")
        },
        function() {
            // A call of the tool's after the prompt taken in, and the clock some
            // seconds on.
            var taken = transcript().lastIndexOf("queued_command")
            until(function() { return transcript().indexOf("tool_use", taken) > 0 && seconds() >= 2 }, "a call after it, 2s or more")
        },
        function() {
            follow()
            before = seconds()
            same(answers().join(" | "), "", "no reply yet")
            append([thinking("", "updates"), update("Yes, it is installed.")])
            until(function() { return answered("Yes, it is installed.") }, "the update, read as its reply")
        },
        function() {
            check(nowLine().visible && hidden === 0, "Now kept in sight: hidden " + hidden + " times")
            same(elapsed(), "0s", "its clock from 0 as the reply is read, from " + before + "s (" + seen.join(" ") + ")")
            same(view._nowWords, "Thinking…", "Now's words not the reply")
            picture("reply")
            append([update("Still checking the rest.")])
            pause(4500)
        },
        function() {
            same(answers().join(" | "), "Yes, it is installed.", "a second update: no reply")
            same(view._nowWords, "Still checking the rest.", "but what it says Now")
            append(takenIn("Another, taken in").concat([thinking("Its reasoning, summed up.", "summarized")]))
            until(function() { return prompted("Another, taken in") }, "another prompt taken in, read")
        },
        function() { pause(4500) },
        function() {
            same(answers().join(" | "), "Yes, it is installed.", "a summed-up thinking block: no reply")
            append([text("The words before a call.")])
            until(function() { return answered("The words before a call.") }, "the words before a call, read as its reply")
        },
        function() {
            same(answers().join(" | "), "Yes, it is installed. | The words before a call.", "each prompt taken in its reply, in order")
            check(nowLine().visible, "Now still shown, the tool working")
            picture("replies")
            a.height = 340
            pause(500)
        },
        function() {
            check(view.feed.contentHeight > view.feed.height + 40, "the feed taller than the view: "
                  + Math.round(view.feed.contentHeight) + " over " + Math.round(view.feed.height))
            betweenPixels()
            check(view.following && atEnd(), "following at the end, between two pixels")
            append(takenIn("A third, taken in").concat([text("Its words before a call.")]))
            until(function() { return answered("Its words before a call.") }, "a reply read there")
        },
        function() { pause(500) },
        function() {
            check(view.following && atEnd() && !view.jumpButton.visible, "a reply read: still following, at the end")
            probe.reduceMotion(false)
            betweenPixels()
            typeAndSend("sent from between two pixels")
            until(function() { return queuedIn("sent from between two pixels") }, "a prompt sent there")
        },
        function() { pause(800) },
        function() {
            check(view.following && atEnd() && !view.jumpButton.visible, "a prompt sent: still following, at the end")
            // ---- Codex's view
            a.height = 640
            ai.split(Qt.Horizontal)
            until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it")
        },
        function() {
            codexWrite([{ type: "session_meta", payload: { id: codexId, cwd: home + "/proj" } }].concat(codexRecords))
            probe.run("mkdir -p ~/proj ~/.codex/thread-writer-locks && : > ~/.codex/thread-writer-locks/" + codexId + ".lock")
            codexPane = leaves(a, 0)[1]
            type(codexPane, "cd ~/proj && ARGV0=codex cat 3<~/.codex/thread-writer-locks/" + codexId + ".lock\n")
            until(function() { var s = codexPane.terminal.aiSession; return !!s && s.sessionId === codexId }, "a Codex, its session found")
        },
        function() {
            codexPane.terminal.repliesOnly = true
            until(function() { view = codexPane.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            until(function() { return prompted("What is 2+2?") }, "the prompt taken in, shown")
        },
        function() {
            check(prompted("Run the commands"), "the turn's prompt shown")
            same(answers().join(" | "), "It is 4.", "the first commentary after it, its reply; the next one none")
            picture("codex")
            pause(200)
        }
    ]
}
