// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The details of an AI session in the Dashboard: what each tool's transcript
// keeps of its last turn (AiSessionLookup.readTurn), on files written the way
// each writes them; while a turn goes on, the answer to the prompt before and
// what the tool says on its way as a note, gone as the turn ends; every reply
// of a turn the tool answered again, woken in the background (readTurns), and
// its last one as its answer; then, picked
// in the Dashboard, a session whose transcript cannot be found, told from what
// its pane shows and named by the tool that runs in it, and one whose
// transcript lacks its answer, told from the transcript and the pane together;
// then the git repository of a pane's folder: a terminal's in a repository with
// changes, its branch said to have them, its remote with no user or port; gone
// as the terminal goes to a folder in none; and an editor's file's, in a
// repository with none, its remote with no password; then its Recent list,
// whose row counts the same thing again in place, only its time and count
// glowing, and to which something else adds a row at the top, the rows under it
// kept. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string home: probe.run("printf %s \"$HOME\"")
    readonly property string pictures: probe.env("PICTURES")
    property var turns: ({})
    property int asked: 9000
    /// `records`, one JSON record a line, into `path` under HOME.
    function write(path, records) {
        var full = home + "/" + path
        probe.run("mkdir -p \"$(dirname '" + full + "')\" && cat > '" + full + "' <<'XXX'\n"
                  + records.map(function(r) { return typeof r === "string" ? r : JSON.stringify(r) }).join("\n") + "\nXXX")
    }
    /// `o` as JSON with its keys in order, so maps compare as text. A list
    /// from the app is no Array to JavaScript, but has a length.
    function canon(o) {
        if (o && typeof o === "object" && typeof o.length === "number") return "[" + Array.prototype.map.call(o, canon).join(",") + "]"
        if (o && typeof o === "object") return "{" + Object.keys(o).sort().map(function(k) { return JSON.stringify(k) + ":" + canon(o[k]) }).join(",") + "}"
        return JSON.stringify(o)
    }
    /// Asks for the turn of `id`, kept by `program`; turns[that request] once read.
    function read(program, id, folder) { asked++; aiSessions.readTurn(asked, program, id, folder || ""); return asked }
    Connections {
        target: aiSessions
        function onTurnRead(requestId, turn) { if (requestId > 9000) { var all = t.turns; all[requestId] = turn; t.turns = all } }
    }
    /// The prompt, answer and note of the turn last read.
    function said() {
        var x = turns[request], o = {}, keys = ["prompt", "answer", "note"]
        for (var i = 0; i < keys.length; i++) if (x[keys[i]] !== undefined) o[keys[i]] = x[keys[i]]
        return canon(o)
    }
    /// A record of Claude Code's model: `blocks` of one message, with the
    /// reason it stopped.
    function claudeSays(id, blocks, stop) { return { type: "assistant", message: { id: id, content: blocks, stop_reason: stop } } }
    function claudeAsks(text) { return { type: "user", origin: { kind: "human" }, message: { role: "user", content: text } } }
    readonly property var claudeMid: [
        claudeAsks("First ask"),
        claudeSays("a1", [{ type: "text", text: "Let me look." }], "tool_use"),
        claudeSays("a1", [{ type: "tool_use", name: "Read", input: { file_path: "/work/a.txt" } }], "tool_use"),
        claudeSays("a2", [{ type: "text", text: "The first answer." }], "end_turn"),
        claudeAsks("Second ask"),
        claudeSays("a3", [{ type: "text", text: "Looking at the second." }], "tool_use"),
        claudeSays("a3", [{ type: "tool_use", name: "Read", input: { file_path: "/work/b.txt" } }], "tool_use")
    ]
    readonly property string midId: "88888888-9999-4aaa-8bbb-cccccccccccc"
    readonly property string wokenId: "99999999-aaaa-4bbb-8ccc-dddddddddddd"
    /// Asks for every turn of `id` (readTurns), up to 5 before the last.
    function readAll(program, id) { asked++; aiSessions.readTurns(asked, "details", program, id, "", 5); return asked }
    /// The turns readAll() read last: "<prompt>: <reply>, <reply>", a reply
    /// that came as the tool was woken marked so.
    function told() {
        return Array.prototype.map.call(turns[request].turns || [], function(turn) {
            return turn.prompt + ": " + Array.prototype.map.call(turn.replies || [], function(r) {
                return r.text + (r.woken ? " (woken)" : "")
            }).join(", ")
        }).join(" | ")
    }
    /// Whether each reply is named by a place in the file of its own, past
    /// its turn's.
    function repliesInPlace() {
        return Array.prototype.every.call(turns[request].turns || [], function(turn) {
            var at = turn.at
            return Array.prototype.every.call(turn.replies || [], function(r) { var later = r.at > at; at = r.at; return later })
        })
    }
    function notification(text) { return { type: "user", origin: { kind: "task-notification" }, message: { role: "user", content: "<task-notification>" + text + "</task-notification>" } } }
    /// What the details show, by part.
    function talk() {
        return JSON.parse(inPage("const t = document.getElementById('talk'), last = s => { const e = t.querySelector(s); return e ? e.lastChild.textContent : '' };"
                                 + "return JSON.stringify({ heads: [...t.querySelectorAll('h4')].map(e => e.textContent), prompt: last('.say.you'), answer: last('.say.ai'),"
                                 + "tokens: [...t.querySelectorAll('.tok > div')].map(e => e.textContent), files: [...t.querySelectorAll('.files li')].map(e => e.textContent),"
                                 + "src: t.querySelector('.src') ? t.querySelector('.src').textContent : '' })"))
    }
    /// The details' Git section: its heading, then "name: value" a row, a
    /// branch's note of changes in brackets; "" with none.
    function git() {
        return inPage("const g = document.getElementById('git'), h = g.querySelector('h4');"
                      + "return h ? [h.textContent].concat([...g.querySelectorAll('dt')].map(t => { const d = t.nextElementSibling, n = d.querySelector('.dirty');"
                      + "return t.textContent + ': ' + d.firstChild.textContent + (n ? ' (' + n.textContent + ')' : '') })).join(' | ') : ''")
    }
    readonly property string rule: "────────────────────────────────────────"
    /// A screen of Claude Code's, done with a turn.
    function claudeScreen(prompt, answer) {
        return prompt.concat(["", "⏺ Read(List.swift)", "  ⎿  Read 80 lines", ""], answer,
                             ["", "✻ Cooked for 1m 17s", "", rule, "❯ ", rule, "  ? for shortcuts"]).join("\n")
    }
    property bool reduced: false
    /// The rows of the picked pane's Recent list, after `event` is told the
    /// page when there is one: each as it reads, its time apart, and before
    /// it; the index each had before, -1 for a new one; whether it fades or
    /// moves itself; and the parts of it that are animated, by class or tag.
    function recent(event) {
        return JSON.parse(inPage("const ul = document.getElementById('log'), time = li => li.querySelector('time') ? li.querySelector('time').textContent : '', was = [...ul.children], times = was.map(time);"
            + (event ? "window.dashboard({ events: [" + JSON.stringify(event) + "] });" : "")
            + "const now = [...ul.children], moves = e => e.getAnimations().some(a => a.effect.getKeyframes().some(k => 'opacity' in k || 'transform' in k));"
            + "return JSON.stringify({ rows: now.map(li => li.children.length ? [...li.children].slice(1).map(c => c.textContent).join(' ') : li.textContent),"
            + "kept: now.map(li => was.indexOf(li)), time: now.map(time), times: times, moving: now.map(moves),"
            + "glowing: now.map(li => [...li.querySelectorAll('*')].filter(e => e.getAnimations().length).map(e => e.className || e.localName).join('+')) })"))
    }
    property int request: 0
    // ---- prompts Claude Code gave back (AiSessionLookup's "withdrawn")
    /// A prompt of the person's as Claude Code writes it: its uuid, its
    /// parent's, and its place among the turns, which older versions do not
    /// write (none for `place` 0).
    function claudePrompt(text, parent, place) {
        var r = { type: "user", origin: { kind: "human" }, uuid: "u-" + text, parentUuid: parent, message: { role: "user", content: text } }
        if (place) r.turnPosition = { promptIndex: place, turnIndex: place }
        return r
    }
    /// The records Claude Code writes after a prompt, before its model's,
    /// the last one's uuid "s-<parent>".
    function promptTail(parent) {
        return [{ type: "attachment", uuid: "s-" + parent, parentUuid: parent, attachment: { type: "prompt_snapshot" } },
                { type: "api-request" }, { type: "file-history-snapshot" }]
    }
    readonly property var oldTurn: [claudePrompt("Old ask", null, 1)].concat(promptTail("u-Old ask"),
                                    [{ type: "assistant", uuid: "a0", message: { id: "a0", content: [{ type: "text", text: "Old answer" }], stop_reason: "end_turn" } }])
    /// The cases, each a transcript: [what, records, the turns readTurns
    /// gives (told()), the prompts it gives as withdrawn].
    readonly property var backCases: [
        ["given back, then sent again (no turnPosition, as the version measured in a person's session)",
         oldTurn.concat([claudePrompt("Fix it", "a0", 0)], promptTail("u-Fix it"), [claudePrompt("Fix it", "a0", 0)]),
         "Old ask: Old answer | Fix it: ", "Fix it"],
        ["given back, then sent again edited (turnPosition)",
         oldTurn.concat([claudePrompt("Fix it", "a0", 2)], promptTail("u-Fix it"), [claudePrompt("Fix it now", "a0", 2)]),
         "Old ask: Old answer | Fix it now: ", "Fix it"],
        ["the first prompt given back, then sent again: its parent the last record of the first, its place the same",
         [claudePrompt("First", null, 1)].concat(promptTail("u-First"), [claudePrompt("First, edited", "s-u-First", 1)]),
         "First, edited: ", "First"],
        ["given back twice, sent the third time",
         oldTurn.concat([claudePrompt("Try", "a0", 2)], promptTail("u-Try"), [claudePrompt("Try again", "a0", 2)], promptTail("u-Try again"),
                        [claudePrompt("Try once more", "a0", 2)]),
         "Old ask: Old answer | Try once more: ", "Try, Try again"],
        ["a prompt taken from the queue: the one before its parent, a place of its own",
         oldTurn.concat([claudePrompt("One", "a0", 2)], promptTail("u-One"),
                        [{ type: "queue-operation", operation: "enqueue", content: "Two" }, { type: "queue-operation", operation: "dequeue" },
                         claudePrompt("Two", "s-u-One", 3)]),
         "Old ask: Old answer | One:  | Two: ", ""],
        ["two prompts one after the other, the second's parent the first",
         oldTurn.concat([claudePrompt("Alpha", "a0", 0), claudePrompt("Beta", "u-Alpha", 0)]),
         "Old ask: Old answer | Alpha:  | Beta: ", ""],
        ["the model's record between, the same parent: a turn of each",
         oldTurn.concat([claudePrompt("Retry", "a0", 0)],
                        [{ type: "assistant", message: { id: "a1", content: [{ type: "thinking", thinking: "" }] } }], [claudePrompt("Retry", "a0", 0)]),
         "Old ask: Old answer | Retry:  | Retry: ", ""],
        ["stopped after it began (Escape later in a turn), the same parent and place: a turn of each",
         oldTurn.concat([claudePrompt("Run it", "a0", 2)],
                        [{ type: "assistant", message: { id: "a1", content: [{ type: "tool_use", name: "Bash", input: {} }], stop_reason: "tool_use" } },
                         { type: "user", message: { role: "user", content: [{ type: "text", text: "[Request interrupted by user for tool use]" }] } },
                         claudePrompt("Run it", "a0", 2)]),
         "Old ask: Old answer | Run it:  | Run it: ", ""]
    ]
    function backId(i) { return "b0000000-0000-4000-8000-0000000000" + (10 + i) }
    /// The prompts readTurns gave as withdrawn for `request`.
    function withdrawn(request) {
        return Array.prototype.map.call(turns[request].withdrawn || [], function(w) { return w.prompt }).join(", ")
    }
    property var backRequests: []
    property string claudeId: "11111111-2222-4333-8444-555555555555"
    property string paneId: "55555555-6666-4777-8888-999999999999"
    property int heightBefore: 0

    steps: [
        // ---- each tool's transcript, read
        function() {
            var p = home + "/proj/"
            write(".claude/projects/-proj/" + claudeId + ".jsonl", [
                { type: "user", origin: { kind: "human" }, message: { role: "user", content: "An older prompt" } },
                { type: "assistant", message: { id: "m0", content: [{ type: "text", text: "An older answer" }], usage: { input_tokens: 5, output_tokens: 5 } } },
                { type: "user", origin: { kind: "human" }, message: { role: "user", content: "Make the list faster" } },
                { type: "assistant", message: { id: "m1", content: [{ type: "tool_use", name: "Read", input: { file_path: p + "List.swift" } }],
                                                usage: { input_tokens: 100, cache_read_input_tokens: 600, cache_creation_input_tokens: 10, output_tokens: 20 } } },
                { type: "assistant", message: { id: "m1", content: [{ type: "tool_use", name: "Edit", input: { file_path: p + "List.swift" } }],
                                                usage: { input_tokens: 100, cache_read_input_tokens: 600, cache_creation_input_tokens: 10, output_tokens: 20 } } },
                { type: "user", message: { role: "user", content: [{ type: "tool_result", content: "ok" }] } },
                { type: "user", isSidechain: true, origin: { kind: "human" }, message: { role: "user", content: "An agent's own prompt" } },
                { type: "user", message: { role: "user", content: "<command-name>/cost</command-name>" } },
                { type: "assistant", message: { id: "m2", content: [{ type: "tool_use", name: "Write", input: { file_path: "/elsewhere/notes.txt" } },
                                                                     { type: "text", text: "Made it faster." }],
                                                usage: { input_tokens: 200, output_tokens: 30 } } },
                "{\"type\":\"assistant\",\"message\":{\"id\":\"m3\",\"content\":[{\"type\":\"text\",\"text\":\"Still writ"
            ])
            request = read("claude", claudeId, home + "/proj")
            until(function() { return turns[request] !== undefined }, "Claude Code's turn")
        },
        function() {
            var x = turns[request], ended = x.untouched === false && typeof x.promptAt === "number"
            delete x.untouched
            delete x.promptAt
            check(ended, "Claude Code: where its prompt is, and that its turn has ended")
            same(canon(x), canon({ prompt: "Make the list faster", answer: "Made it faster.", read: 910, written: 50, context: 230,
                                   files: [{ op: "edited", path: "/elsewhere/notes.txt" }, { op: "edited", path: "List.swift" }] }),
                 "Claude Code: its last prompt and answer, each call counted once, the files, last first, a line still being written left out")
            var day = probe.run("date +%Y/%m/%d").trim(), id = "22222222-3333-4444-8555-666666666666"
            var mine = function(text, provenance) { return { type: "response_item", payload: { type: "message", role: "user", content: [{ type: "input_text", text: text }],
                                                     internal_chat_message_metadata_passthrough: { content_item_metadata: [{ provenance: { type: provenance } }] } } } }
            var count = function(inAll, outAll, inLast, outLast) { return { type: "event_msg", payload: { type: "token_count", info: {
                                                     total_token_usage: { input_tokens: inAll, output_tokens: outAll },
                                                     last_token_usage: { input_tokens: inLast, output_tokens: outLast }, model_context_window: 258400 },
                                                     rate_limits: { primary: { used_percent: outAll / 10, window_minutes: 300, resets_at: 4000000000 }, secondary: null } } } }
            write(".codex/sessions/" + day + "/rollout-2026-12-18T00-00-00-" + id + ".jsonl", [
                count(1000, 100, 1000, 100),
                mine("# AGENTS.md of the folder", "system"),
                mine("Rename the flag", "user"),
                { type: "response_item", payload: { type: "custom_tool_call", name: "apply_patch", input: "*** Begin Patch\n*** Update File: src/flag.c\n@@\n-a\n+b\n*** End Patch" } },
                { type: "response_item", payload: { type: "message", role: "assistant", phase: "commentary", content: [{ type: "output_text", text: "Looking." }] } },
                count(3000, 250, 2000, 150),
                { type: "event_msg", payload: { type: "task_complete", last_agent_message: "Renamed it." } }
            ])
            request = read("codex", id)
            until(function() { return turns[request] !== undefined }, "Codex's turn")
        },
        function() {
            same(canon(turns[request]), canon({ prompt: "Rename the flag", answer: "Renamed it.", read: 2000, written: 150, context: 2150, contextWindow: 258400, limits: [{ minutes: 300, used: 25, resetsAt: 4000000000000 }],
                                                files: [{ op: "edited", path: "src/flag.c" }] }),
                 "Codex: the person's prompt, not AGENTS.md; the tokens of the turn, from its running totals; its context window; the file its patch edits")
            var id = "33333333-4444-4555-8666-777777777777"
            write(".copilot/session-state/" + id + "/events.jsonl", [
                { type: "user.message", data: { content: "List the tests" } },
                { type: "session.usage_record", id: "u1", data: { usage: { inputTokens: 500, outputTokens: 40, maxPromptTokens: 128000 } } },
                { type: "assistant.message", data: { content: "Thinking aloud", phase: "commentary" } },
                { type: "assistant.message", data: { content: "There are 12 tests." } }
            ])
            request = read("copilot", id)
            until(function() { return turns[request] !== undefined }, "Copilot CLI's turn")
        },
        function() {
            same(canon(turns[request]), canon({ prompt: "List the tests", answer: "There are 12 tests.", read: 500, written: 40, context: 540, contextWindow: 128000 }),
                 "Copilot CLI: prompt, answer, tokens and the most its prompt may hold")
            var id = "44444444-5555-4666-8777-888888888888"
            write(".gemini/antigravity-cli/brain/" + id + "/.system_generated/logs/transcript.jsonl", [
                { type: "USER_INPUT", content: "<USER_REQUEST>Explain the build</USER_REQUEST>\n<ADDITIONAL_METADATA>x</ADDITIONAL_METADATA>" },
                { type: "PLANNER_RESPONSE", content: "", step_index: 1, input_tokens: 300, cache_read_tokens: 50, output_tokens: 10,
                  tool_calls: [{ name: "view_file", args: { AbsolutePath: "\"/work/Makefile\"" } }] },
                { type: "PLANNER_RESPONSE", content: "It uses qmake.", step_index: 2 }
            ])
            request = read("agy", id)
            until(function() { return turns[request] !== undefined }, "Antigravity CLI's turn")
        },
        function() {
            same(canon(turns[request]), canon({ prompt: "Explain the build", answer: "It uses qmake.", read: 350, written: 10, context: 360,
                                                files: [{ op: "read", path: "/work/Makefile" }] }),
                 "Antigravity CLI: the request inside its tags, the tokens of the steps that have them, the file it read, unquoted")
            // ---- a turn under way, then ended, in each tool's transcript
            write(".claude/projects/-proj/" + midId + ".jsonl", claudeMid)
            request = read("claude", midId)
            until(function() { return turns[request] !== undefined }, "Claude Code mid-turn")
        },
        function() {
            same(said(), canon({ prompt: "Second ask", answer: "The first answer.", note: "Looking at the second." }),
                 "Claude Code mid-turn: the answer to the prompt before, what it said before it called a tool a note")
            check(turns[request].compacted === undefined, "not compacted")
            check(turns[request].compactAt === undefined, "nor known when it would, with no window set")
            check(turns[request].limits === undefined, "nor what is used of its plan, never told")
            probe.run("printf '{\"autoCompactWindow\":300000}' > ~/.claude/settings.json")
            probe.run("mkdir -p ~/Library/Application\\ Support/CRT\\ Plus && printf '{\"at\":1,\"limits\":[{\"minutes\":300,\"used\":12.5,\"resetsAt\":4000000000000}]}' > ~/Library/Application\\ Support/CRT\\ Plus/claude-usage.json")
            write(".claude/projects/-proj/" + midId + ".jsonl", claudeMid.concat([
                { type: "system", subtype: "compact_boundary", timestamp: "2026-12-23T10:00:00.000Z", content: "Conversation compacted",
                  compactMetadata: { trigger: "auto", preTokens: 267500, postTokens: 45179 } }]))
            request = read("claude", midId)
            until(function() { return turns[request] !== undefined }, "Claude Code compacting in its turn")
        },
        function() {
            same(canon(turns[request].limits), canon([{ minutes: 300, used: 12.5, resetsAt: 4000000000000 }]), "what is used of its plan, once its status line told it")
            probe.run("rm ~/Library/Application\\ Support/CRT\\ Plus/claude-usage.json")
            same(turns[request].compactAt, 267000, "when it compacts, with the window its settings give")
            same(canon(turns[request].compacted), canon({ when: Date.parse("2026-12-23T10:00:00.000Z"), from: 267500, to: 45179 }),
                 "Claude Code compacted by itself in the turn: when, and the tokens before and after")
            same(said(), canon({ prompt: "Second ask", answer: "The first answer.", note: "Looking at the second." }), "and the turn goes on")
            write(".claude/projects/-proj/" + midId + ".jsonl", claudeMid.concat([
                { type: "user", message: { role: "user", content: [{ type: "text", text: "[Request interrupted by user for tool use]" }] } }]))
            request = read("claude", midId)
            until(function() { return turns[request] !== undefined }, "Claude Code stopped")
        },
        function() {
            same(said(), canon({ prompt: "Second ask", answer: "The first answer." }), "stopped by the person: no note, and the note that it stopped is no prompt")
            write(".claude/projects/-proj/" + midId + ".jsonl", claudeMid.concat([
                claudeSays("a4", [{ type: "text", text: "The second answer." }], "end_turn")]))
            request = read("claude", midId)
            until(function() { return turns[request] !== undefined }, "Claude Code done")
        },
        function() {
            same(said(), canon({ prompt: "Second ask", answer: "The second answer." }), "done: its answer, no note")
            write(".claude/projects/-proj/" + midId + ".jsonl", claudeMid.concat([
                claudeSays("a4", [{ type: "text", text: "The second answer." }], "end_turn"),
                claudeSays("a5", [{ type: "text", text: "One more check." }], "tool_use")]))
            request = read("claude", midId)
            until(function() { return turns[request] !== undefined }, "Claude Code going on")
        },
        function() {
            same(said(), canon({ prompt: "Second ask", answer: "The second answer.", note: "One more check." }),
                 "going on after its answer, as a hook makes it: that answer, the new words a note")
            write(".claude/projects/-proj/" + midId + ".jsonl", claudeMid.concat([
                claudeSays("a4", [{ type: "text", text: "Cut sh" }], null)]))
            request = read("claude", midId)
            until(function() { return turns[request] !== undefined }, "Claude Code cut short")
        },
        function() {
            same(said(), canon({ prompt: "Second ask", answer: "Cut sh" }), "a reply cut short, with no stop_reason: its words")
            write(".claude/projects/-proj/" + midId + ".jsonl", claudeMid.concat([
                claudeSays("a4", [{ type: "thinking", thinking: "Nothing to add." }], "end_turn")]))
            request = read("claude", midId)
            until(function() { return turns[request] !== undefined }, "Claude Code done, with no words")
        },
        function() {
            same(said(), canon({ prompt: "Second ask", answer: "The first answer." }), "done with no words of its own: the answer before, no note")
            var day = probe.run("date +%Y/%m/%d").trim()
            var codex = function(phase, text) { return { type: "response_item", payload: { type: "message", role: "assistant", phase: phase, content: [{ type: "output_text", text: text }] } } }
            var mine = function(text) { return { type: "response_item", payload: { type: "message", role: "user", content: [{ type: "input_text", text: text }],
                                                 internal_chat_message_metadata_passthrough: { content_item_metadata: [{ provenance: { type: "user" } }] } } } }
            var mid = [mine("Rename it"), codex("final_answer", "Renamed."), { type: "event_msg", payload: { type: "task_complete", last_agent_message: "Renamed." } },
                       mine("Now test it"), codex("commentary", "Running the tests.")]
            write(".codex/sessions/" + day + "/rollout-2026-12-18T00-00-00-" + midId + ".jsonl", mid)
            request = read("codex", midId)
            until(function() { return turns[request] !== undefined }, "Codex mid-turn")
        },
        function() {
            same(said(), canon({ prompt: "Now test it", answer: "Renamed.", note: "Running the tests." }), "Codex mid-turn: the answer before, its commentary a note")
            var day = probe.run("date +%Y/%m/%d").trim(), path = home + "/.codex/sessions/" + day + "/rollout-2026-12-18T00-00-00-" + midId + ".jsonl"
            probe.run("printf '%s\\n' '" + JSON.stringify({ type: "event_msg", payload: { type: "turn_aborted", reason: "interrupted" } }) + "' >> '" + path + "'")
            request = read("codex", midId)
            until(function() { return turns[request] !== undefined }, "Codex stopped")
        },
        function() {
            same(said(), canon({ prompt: "Now test it", answer: "Renamed." }), "stopped: no note")
            write(".copilot/session-state/" + midId + "/events.jsonl", [
                { type: "user.message", data: { content: "Count the tests" } },
                { type: "assistant.message", data: { content: "There are 12.", phase: "final_answer" } },
                { type: "user.message", data: { content: "Run them" } },
                { type: "assistant.message", data: { content: "Running them now.", toolRequests: [{ name: "bash" }] } }
            ])
            request = read("copilot", midId)
            until(function() { return turns[request] !== undefined }, "Copilot CLI mid-turn")
        },
        function() {
            same(said(), canon({ prompt: "Run them", answer: "There are 12.", note: "Running them now." }), "Copilot CLI mid-turn: the answer before, words that call a tool a note")
            var path = home + "/.copilot/session-state/" + midId + "/events.jsonl"
            probe.run("printf '%s\\n' '" + JSON.stringify({ type: "abort", data: { reason: "user_initiated" } }) + "' >> '" + path + "'")
            request = read("copilot", midId)
            until(function() { return turns[request] !== undefined }, "Copilot CLI stopped")
        },
        function() {
            same(said(), canon({ prompt: "Run them", answer: "There are 12." }), "stopped: no note")
            write(".gemini/antigravity-cli/brain/" + midId + "/.system_generated/logs/transcript.jsonl", [
                { type: "USER_INPUT", content: "<USER_REQUEST>Explain the build</USER_REQUEST>" },
                { type: "PLANNER_RESPONSE", content: "It uses qmake.", step_index: 1 },
                { type: "USER_INPUT", content: "<USER_REQUEST>Build it</USER_REQUEST>" },
                { type: "PLANNER_RESPONSE", content: "Building it.", step_index: 3, tool_calls: [{ name: "run_command", args: {} }] }
            ])
            request = read("agy", midId)
            until(function() { return turns[request] !== undefined }, "Antigravity CLI mid-turn")
        },
        function() {
            same(said(), canon({ prompt: "Build it", answer: "It uses qmake.", note: "Building it." }), "Antigravity CLI mid-turn: the answer before, a step's words with its calls a note")
            // ---- a turn answered again, woken in the background
            write(".claude/projects/-proj/" + wokenId + ".jsonl", [
                claudeAsks("Fix the test"),
                claudeSays("w1", [{ type: "text", text: "Running it." }], "tool_use"),
                notification("an earlier task ended"),
                claudeSays("w2", [{ type: "text", text: "Fixed." }], "end_turn"),
                claudeAsks("Watch the build"),
                claudeSays("w3", [{ type: "text", text: "Started it in the background." }], "end_turn"),
                notification("the build ended"),
                claudeSays("w4", [{ type: "text", text: "Reading its log." }], "tool_use"),
                claudeSays("w4", [{ type: "tool_use", name: "Read", input: { file_path: "/work/build.log" } }], "tool_use"),
                claudeSays("w5", [{ type: "text", text: "The build passed." }], "end_turn"),
                { type: "user", isMeta: true, origin: { kind: "peer", from: "lead" }, message: { role: "user", content: "Ship it" } },
                claudeSays("w6", [{ type: "text", text: "Shipped." }], "end_turn")
            ])
            request = readAll("claude", wokenId)
            until(function() { return turns[request] !== undefined }, "Claude Code's turns, read whole")
        },
        function() {
            same(told(), "Fix the test: Fixed. | Watch the build: Started it in the background., The build passed. (woken), Shipped. (woken)",
                 "Claude Code: each reply of a turn, in order, those it gave woken by a task of its own or another agent's message after it answered marked; none a prompt, nor one woken before it answered")
            check(repliesInPlace(), "each reply named by its place in the file")
            request = read("claude", wokenId)
            until(function() { return turns[request] !== undefined }, "Claude Code's last turn, for its card")
        },
        function() {
            same(said(), canon({ prompt: "Watch the build", answer: "Shipped." }), "its answer in the Dashboard: the last reply")
            write(".copilot/session-state/" + wokenId + "/events.jsonl", [
                { type: "user.message", data: { content: "Run the suite" } },
                { type: "assistant.message", data: { content: "Started it.", phase: "final_answer" } },
                { type: "system.notification", data: { content: "<system_notification>done</system_notification>", kind: { type: "shell_completed", exitCode: 0 } } },
                { type: "assistant.message", data: { content: "It passed.", phase: "final_answer" } }
            ])
            request = readAll("copilot", wokenId)
            until(function() { return turns[request] !== undefined }, "Copilot CLI's turns, read whole")
        },
        function() {
            same(told(), "Run the suite: Started it., It passed. (woken)", "Copilot CLI: its reply as a shell it left running ended too")
            var day = probe.run("date +%Y/%m/%d").trim()
            write(".codex/sessions/" + day + "/rollout-2026-12-18T00-00-00-" + wokenId + ".jsonl", [
                { type: "response_item", payload: { type: "message", role: "user", content: [{ type: "input_text", text: "Rename it" }],
                                                    internal_chat_message_metadata_passthrough: { content_item_metadata: [{ provenance: { type: "user" } }] } } },
                { type: "response_item", payload: { type: "message", role: "assistant", phase: "final_answer",
                                                    content: [{ type: "output_text", text: "Renamed.\n\n<directive-tag>\n<item>a</item>\n</directive-tag>" }] } },
                { type: "event_msg", payload: { type: "task_complete", last_agent_message: "Renamed." } }
            ])
            request = readAll("codex", wokenId)
            until(function() { return turns[request] !== undefined }, "Codex's turns, read whole")
        },
        function() {
            same(told(), "Rename it: Renamed.", "Codex: its answer once, as its end gives it again, without the tags")
            // Each read by a reader of its own, which drops none of the others'.
            var asks = []
            for (var i = 0; i < backCases.length; i++) {
                write(".claude/projects/-proj/" + backId(i) + ".jsonl", backCases[i][1])
                asked++
                aiSessions.readTurns(asked, "back " + i, "claude", backId(i), "", 5)
                asks.push(asked)
            }
            backRequests = asks
            until(function() { return backRequests.every(function(r) { return turns[r] !== undefined }) }, "the prompts given back, read")
        },
        function() {
            for (var i = 0; i < backCases.length; i++) {
                request = backRequests[i]
                same(told() + " || " + withdrawn(request), backCases[i][2] + " || " + backCases[i][3], backCases[i][0])
            }
            request = backRequests[1]
            var list = turns[request].turns, last = list[list.length - 1], gone = turns[request].withdrawn[0]
            check(last.at > gone.at && turns[request].promptAt === last.at, "the turn sent again named by its own place in the file, after the one given back")
            same(canon([turns[request].prompt, turns[request].answer, turns[request].untouched]), canon(["Fix it now", "Old answer", true]),
                 "its card in the Dashboard: the prompt sent again, the answer before, nothing written for it yet")
            // ---- given back before the file tells (takeBackPrompt)
            write(".claude/projects/-proj/" + backId(20) + ".jsonl", oldTurn.concat([claudePrompt("Pondering", "a0", 2)], promptTail("u-Pondering")))
            request = read("claude", backId(20))
            until(function() { return turns[request] !== undefined }, "a turn nothing is written for yet")
        },
        function() {
            same(canon([turns[request].prompt, turns[request].answer, turns[request].untouched]), canon(["Pondering", "Old answer", true]),
                 "the last prompt, nothing written for it")
            aiSessions.takeBackPrompt("claude", backId(20), turns[request].promptAt)
            request = read("claude", backId(20))
            until(function() { return turns[request] !== undefined }, "read again, given back")
        },
        function() {
            same(canon([turns[request].prompt, turns[request].answer, turns[request].untouched]), canon(["Old ask", "Old answer", false]),
                 "given back: the Dashboard's last prompt the one before, with its answer")
            request = readAll("claude", backId(20))
            until(function() { return turns[request] !== undefined }, "every turn, given back")
        },
        function() {
            same(told() + " || " + withdrawn(request), "Old ask: Old answer || Pondering", "given back: no turn of its own, among those withdrawn")
            var path = home + "/.claude/projects/-proj/" + backId(20) + ".jsonl"
            probe.run("printf '%s\\n' '" + JSON.stringify(claudeSays("a2", [{ type: "text", text: "Pondered." }], "end_turn")) + "' >> '" + path + "'")
            request = readAll("claude", backId(20))
            until(function() { return turns[request] !== undefined }, "every turn, answered after all")
        },
        function() {
            same(told() + " || " + withdrawn(request), "Old ask: Old answer | Pondering: Pondered. || ",
                 "answered after all: the tool took it, its turn back")
            request = read("claude", "not-an-id")
            until(function() { return turns[request] !== undefined }, "no turn for what is no id")
        },
        function() {
            same(canon(turns[request]), "{}", "nothing for what is no id")
            request = read("claude", "66666666-7777-4888-8999-aaaaaaaaaaaa")
            until(function() { return turns[request] !== undefined }, "no turn for a session with no file")
        },
        function() {
            same(canon(turns[request]), "{}", "nor for a session with no file")
            // ---- picked in the Dashboard
            write("pane.txt", [claudeScreen(["❯ Why does the list jump", "  when it scrolls"], ["⏺ The row height was a guess.", "  I set it to the real one."])])
            write("both.txt", [claudeScreen(["❯ Tidy the parser"], ["⏺ Tidied it, see the diff."])])
            write(".claude/projects/-proj/" + paneId + ".jsonl", [
                { type: "user", origin: { kind: "human" }, message: { role: "user", content: "Tidy the parser" } },
                { type: "assistant", message: { id: "p1", content: [{ type: "tool_use", name: "Edit", input: { file_path: home + "/proj/parser.js" } }],
                                                usage: { input_tokens: 400, output_tokens: 60 } } }
            ])
            a = app.windows[0]; a.width = 1200; a.height = 700; probe.activate(a)
            until(function() { return ready(a, 0) }, "the first shell")
        },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it") },
        function() {
            type(leaves(a, 0)[0], "cat ~/pane.txt; ARGV0=claude cat\n")
            type(leaves(a, 0)[1], "cat ~/both.txt; ARGV0=claude cat\n")
            until(function() { return leaves(a, 0)[0].terminal.aiRunning && leaves(a, 0)[1].terminal.aiRunning }, "Claude Code in both")
        },
        function() {
            var group = session(leaves(a, 0)[1]).foregroundProcessGroup()
            write(".claude/sessions/" + group + ".json", [{ pid: group, sessionId: paneId, cwd: home + "/proj" }])
            until(function() { return leaves(a, 0)[1].terminal.aiSession.sessionId === paneId }, "the second's session found")
        },
        function() {
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && inPage("return " + cardOfPane(leaves(a, 0)[1]) + " ? 1 : 0") === "1" }, "the Dashboard")
        },
        function() { pause(400) },
        function() {
            click(cardOfPane(leaves(a, 0)[0]))
            until(function() { return talk().src !== "" }, "the first's details")
        },
        function() {
            same(canon(talk()), canon({ heads: ["Last prompt", "Last answer"], prompt: "Why does the list jump when it scrolls",
                                        answer: "The row height was a guess.\nI set it to the real one.", tokens: [], files: [],
                                        src: "Read from the text in its pane" }),
                 "no transcript: the prompt and answer its pane shows, no tool's call, nothing else")
            same(inPage("return document.getElementById('dsub').textContent.replace(/ in .*/, ' in')"), "Claude Code in", "the AI tool that runs there, under its name")
            same(inPage("return [...document.querySelectorAll('#dl dt')].map(e => e.textContent).indexOf('Program')"), "-1", "and not again in a row")
            click(cardOfPane(leaves(a, 0)[1]))
            until(function() { return talk().src.indexOf("its transcript") >= 0 }, "the second's details, from its transcript")
        },
        function() {
            same(canon(talk()), canon({ heads: ["Last prompt", "Last answer", "Tokens", "Files it touches"], prompt: "Tidy the parser",
                                        answer: "Tidied it, see the diff.", tokens: ["400read", "60written", "460in context"], files: ["editedparser.js"],
                                        src: "Read from its transcript and the text in its pane" }),
                 "its transcript first; the answer it lacks, from the pane")
            // ---- a long answer: all the room the rest leaves, Recent short
            t.heightBefore = a.height
            a.height = 1100
            pause(700)
        },
        function() {
            inPage("document.querySelector('#talk .say.ai').append('\\n' + 'A line of it.\\n'.repeat(200)); for (let i = 0; i < 12; i++) { const li = document.createElement('li'); li.textContent = 'x'; document.getElementById('log').append(li) } return 1")
            until(function() {
                var room = JSON.parse(inPage("const s = document.querySelector('.drawer .scroll'), b = document.querySelector('#talk .say.ai'); return JSON.stringify([b.offsetHeight, s.scrollHeight - s.clientHeight, document.getElementById('log').offsetHeight])"))
                return room[0] > 160 && room[1] <= 1 && room[2] <= 104
            }, "the answer fills the details, Recent no more than its few rows")
        },
        function() {
            a.height = heightBefore
            pause(700)
        },
        function() {
            same(git(), "", "and no Git: its folder is in no repository")
            // ---- the git repository of a pane's folder
            same(probe.run("cd ~ && mkdir plain repo web && cd repo && git init -q -b feature/dashboard && git remote add origin ssh://me@Example.com:2222/owner/repo.git"
                           + " && echo x > a.txt && cd ../web && git init -q -b main && git remote add origin https://me:secret@example.org/team/site.git"
                           + " && echo '<p>' > index.html && git add -A && git -c user.name=T -c user.email=t@example.com -c commit.gpgsign=false commit -qm one"
                           + " && echo made 2>&1"), "made\n", "two repositories: one with a file not committed, one with none")
            leaves(a, 0)[1].split(Qt.Horizontal)
            until(function() { return leaves(a, 0).length === 3 && ready(a, 0) }, "a third shell")
        },
        function() {
            type(leaves(a, 0)[2], "cd ~/repo\n")
            until(function() { return /\/repo$/.test(leaves(a, 0)[2].terminal.currentDir) && inPage("return " + cardOfPane(leaves(a, 0)[2]) + " ? 1 : 0") === "1" }, "it in the first, its card shown")
        },
        function() {
            click(cardOfPane(leaves(a, 0)[2]))
            until(function() { return git().indexOf("changes not committed") >= 0 }, "its details, the repository's changes checked")
        },
        function() {
            same(git(), "Git | Branch: feature/dashboard (changes not committed) | Remote: example.com/owner/repo",
                 "Git: its branch, said to have changes not committed, and its remote as host/owner/name")
            check(!/me@|2222/.test(inPage("return document.getElementById('drawer').textContent")), "no user or port of the remote's url in the details")
            type(leaves(a, 0)[2], "cd ~/plain\n")
            until(function() { return git() === "" }, "no Git as it goes to a folder in no repository, its details open")
        },
        function() {
            leaves(a, 0)[2].split(Qt.Horizontal, { paneKind: "file", path: home + "/web/index.html", line: 1 })
            until(function() { return leaves(a, 0).length === 4 && inPage("return " + cardOfPane(leaves(a, 0)[3]) + " ? 1 : 0") === "1" }, "an editor pane on a file in the other")
        },
        function() {
            click(cardOfPane(leaves(a, 0)[3]))
            until(function() { return git() !== "" }, "its details")
        },
        function() { pause(1500) },
        function() {
            same(git(), "Git | Branch: main | Remote: example.org/team/site", "Git of the file's folder: its branch, with no changes, and its remote")
            check(!/secret|me@/.test(inPage("return document.getElementById('drawer').textContent")), "no password or user of the remote's url in the details")
            // ---- its Recent list, as what goes in and out goes on
            reduced = inPage("return matchMedia('(prefers-reduced-motion: reduce)').matches ? 'yes' : 'no'") === "yes"
            same(recent().rows.join(" | "), "Nothing has flowed in or out since the dashboard opened.", "nothing in its Recent list yet")
            same(recent({ id: leaves(a, 0)[3].fileView.fileId, d: "o", text: "output" }).rows.join(" | "), "out Output", "a row for what came out")
        },
        // a second apart, for its time to change
        function() { pause(1100) },
        function() {
            var r = recent({ id: leaves(a, 0)[3].fileView.fileId, d: "o", text: "output" })
            same(r.rows.join(" | "), "out Output ×2", "the same again: counted in its row")
            same(r.kept.join(), "0", "the row itself kept")
            check(r.time[0] !== r.times[0], "its time changed: " + r.times[0] + " / " + r.time[0])
            same(r.moving.join(), "false", "the row neither fades nor moves")
            same(r.glowing.join(), reduced ? "" : "time+count", "only its time and count glow, a moment")
            inPage("[...document.querySelectorAll('#log li')].forEach((li, i) => li.mark = i + 1); return ''")
            pause(1300)
        },
        function() {
            same(inPage("return [...document.querySelectorAll('#log li')].map(li => li.mark || 0).join()"), "1", "drawn again each second: the same row")
            var r = recent({ id: leaves(a, 0)[3].fileView.fileId, d: "i", text: "typed" })
            same(r.rows.join(" | "), "in A line typed | out Output ×2", "something else: a row of its own, at the top")
            same(r.kept.join(), "-1,0", "the row before kept, under it")
            same(r.moving.join(), reduced ? "false,false" : "true,true", "the new row comes in, the one under it slides down")
            same(r.glowing.join(), ",", "nothing glows")
            // ---- how near its next compact is, and its plan's use
            var id = leaves(a, 0)[3].fileView.fileId, soon = Date.now() + 3600000
            dash(a).tell({ details: { id: id, prompt: "Hi", context: 200250, compactAt: 267000,
                                      limits: [{ minutes: 300, used: 41.6, resetsAt: soon }, { minutes: 10080, used: 17, resetsAt: soon }] } })
            var resets = "Resets " + inPage("return new Date(" + soon + ").toLocaleString([], { weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' })")
            until(function() { return inPage("return [...document.querySelectorAll('#talk .left, #talk .limits > div')].map(e => e.textContent).join(' | ')")
                                      === "25% left until auto-compact | session42%" + resets + " | week17%" + resets }, "what is left until it compacts, and of its plan used, with the day and time it resets")
            same(inPage("return [...document.querySelectorAll('#talk .limits i')].map(e => Math.round(e.firstChild.offsetWidth / e.offsetWidth * 100)).join()"), "42,17", "each a bar filled as far")
            pause(1000)
        },
        function() {
            if (pictures) probe.pictureOfDashboard(a, pictures + "/details-limits.png")
            var id = leaves(a, 0)[3].fileView.fileId
            dash(a).tell({ details: { id: id, prompt: "Hi", limits: [{ minutes: 300, used: 90, resetsAt: Date.now() - 1000 }] } })
            until(function() { return inPage("return String(document.querySelectorAll('#talk .left, #talk .limits').length)") === "0" }, "none with neither known, nor of a span that has begun anew")
        }
    ]
}
