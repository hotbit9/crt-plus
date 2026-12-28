// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What an AI tool does with CRT Plus's own tools is a note among what it says
// on its way: read from the files of Claude Code, Codex, Copilot CLI and
// Antigravity CLI, each written as it writes them; one action after another
// on a page one note; another server's tools none; nothing it types, no
// message's words and no address past its site in one. A call after a prompt
// taken in as the tool works does not answer it, and its answer comes after
// them as ever. Then in a pane's Chat View over ai-standin.zsh: in Now as it
// is called, in the history once it has ended or the next one is called, there
// for good though it is called again; and what CRT Plus types
// there, of a message or an instruction of another AI tool's, notes too, no
// bubble, answered as a prompt is and not among those ↑ brings back. Drawn
// into PICTURES, when set. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string home: probe.run("printf %s \"$HOME\"")
    readonly property string pictures: probe.env("PICTURES")
    readonly property string standinId: "77777777-7777-4888-8999-aaaaaaaaaaaa"
    readonly property string readId: "78787878-7777-4888-8999-aaaaaaaaaaaa"
    patience: 30000
    property var turns: ({})
    property int asked: 9000
    property var ai: null
    property var feedTurns: []

    Connections {
        target: aiSessions
        function onTurnRead(requestId, turn) { if (requestId > 9000) { var all = t.turns; all[requestId] = turn; t.turns = all } }
    }
    function write(path, records) {
        probe.run("mkdir -p \"$(dirname '" + path + "')\" && cat > '" + path + "' <<'XXX'\n"
                  + records.map(function(r) { return JSON.stringify(r) }).join("\n") + "\nXXX")
    }
    function readAs(program, path, records) {
        write(path, records)
        asked++
        aiSessions.readTurns(asked, "toolnotes", program, readId, "", 10)
        until(function() { return turns[asked] !== undefined }, program + "'s turns")
    }
    function last() { var list = turns[asked].turns || []; return list[list.length - 1] || {} }
    function told() { return (last().notes || []).map(function(n) { return n.text }).join(" | ") }
    function replies() { return (last().replies || []).map(function(r) { return r.text }).join(" | ") }

    // ---- Claude Code's records
    function claude(block, stop) {
        return { type: "assistant", timestamp: new Date().toISOString(),
                 message: { id: "m", content: [block], stop_reason: stop || "tool_use", usage: { input_tokens: 100, output_tokens: 10 } } }
    }
    function says(words, stop) { return claude({ type: "text", text: words }, stop) }
    property int call: 0
    function calls(tool, input) { return claude({ type: "tool_use", id: "c" + (++call), name: tool, input: input || {} }) }
    /// What the last call gave.
    function ended() { return { type: "user", message: { role: "user", content: [{ type: "tool_result", tool_use_id: "c" + call, content: "ok" }] } } }
    function crt(tool, input) { return calls("mcp__crt-plus__" + tool, input) }
    function asks(words) { return { type: "user", origin: { kind: "human" }, message: { role: "user", content: words } } }

    function shown(name) { return all(view, function(i) { return i.objectName === name && i.visible }) }
    function now() { var w = shown("repliesNowWords")[0]; return w ? w.text : "" }
    function lines() { return shown("repliesNote").map(function(i) { return i.text }) }
    function texts(name) { return shown(name).map(function(i) { return i.text }) }
    function append(record) {
        probe.run("cat >> ~/.claude/projects/-standin/" + standinId + ".jsonl <<'XXX'\n" + JSON.stringify(record) + "\nXXX")
    }

    steps: [
        function() {
            readAs("claude", home + "/.claude/projects/-toolnotes/" + readId + ".jsonl",
                   [asks("Try the page"), says("I open it first."),
                    crt("open_browser_pane", { url: "http://user:secret@localhost:3000/cart?key=secret" }),
                    crt("browser_click", { selector: "#a" }), crt("browser_type", { text: "secret" }), crt("browser_screenshot"),
                    calls("Read", { file_path: "/work/a.txt" }), calls("mcp__other__open_pane", { name: "Not ours" }),
                    crt("browser_navigate", { go: "back" }), crt("browser_navigate", { go: "example.com/secret" }),
                    crt("open_pane", { ai: "codex", name: "Fix the form", instructions: "secret" }),
                    crt("send_to_pane", { text: "secret" }), crt("post_message_to_pane", { text: "secret" }),
                    crt("save_file", { path: "/work/notes/plan.md", text: "secret" }), crt("a_new_tool")])
        },
        function() {
            same(told(), "I open it first. | Opening a web pane: localhost:3000 | Using the web page | Opening a web page: example.com"
                         + " | Opening a pane: Fix the form | Typing in a pane | Sending a message to a pane | Saving a file: plan.md | Using CRT Plus",
                 "Claude Code: each action in plain words, those on a page one note, another server's none")
            same(turns[asked].note, "Using CRT Plus", "the last what it does Now")
            check(JSON.stringify(turns[asked].turns).indexOf("secret") < 0, "nothing typed, sent or in an address told")
            readAs("claude", home + "/.claude/projects/-toolnotes/" + readId + ".jsonl",
                   [asks("Try the page"), crt("list_tabs"),
                    { type: "attachment", attachment: { type: "queued_command", prompt: "Is it up?", origin: { kind: "human" }, commandMode: "prompt" } },
                    crt("read_pane"), says("Yes, it is up."), crt("read_pane"), says("All done.", "end_turn")])
        },
        function() {
            same(last().prompt, "Is it up?", "a prompt taken in as it works")
            same(replies(), "Yes, it is up. | All done.", "answered by its words, not by the call before them")
            same(told(), "Reading a pane | Reading a pane", "a note before them and one after")
            same(last().ended, true, "its turn ended")
            same(turns[asked].note, undefined, "and nothing Now")
            // ---- Codex: one called from inside its exec tool's script has no other record
            var day = probe.run("date +%Y/%m/%d").trim()
            var event = function(payload) { return { type: "event_msg", payload: payload } }
            var mcp = function(server, tool, input) {
                return event({ type: "item_completed", item: { type: "McpToolCall", id: "c", server: server, tool: tool, arguments: input, status: "completed" } })
            }
            readAs("codex", home + "/.codex/sessions/" + day + "/rollout-2026-12-21T10-00-00-" + readId + ".jsonl",
                   [event({ type: "task_started", turn_id: "t1" }),
                    { type: "response_item", payload: { type: "message", role: "user", content: [{ type: "input_text", text: "Run it" }],
                        internal_chat_message_metadata_passthrough: { content_item_metadata: [{ provenance: { type: "user" } }] } } },
                    mcp("crt-plus", "open_tab", { title: "Tests" }), mcp("cua_repl", "js", { code: "1" }), mcp("crt_plus", "simulator_tap", { x: 1, y: 2 })])
        },
        function() {
            same(told(), "Opening a tab: Tests | Using the simulator", "Codex")
            same(turns[asked].note, undefined, "each written as it has ended, none Now")
            readAs("copilot", home + "/.copilot/session-state/" + readId + "/events.jsonl",
                   [{ type: "user.message", data: { content: "Run it" } },
                    { type: "assistant.message", data: { content: "On it.", toolRequests: [
                        { name: "crt-plus-report", arguments: { text: "secret" }, mcpServerName: "crt-plus", mcpToolName: "report" },
                        { name: "crt-plus-list_tabs", arguments: {}, mcpServerName: "crt-plus", mcpToolName: "list_tabs" },
                        { name: "bash", arguments: { command: "ls" } }] } },
                    { type: "assistant.message", data: { content: "Done.", toolRequests: [] } }])
        },
        function() {
            same(told(), "On it. | Reporting back | Looking at the open tabs", "Copilot CLI")
            var places = last().notes.map(function(n) { return n.at })
            check(places[0] < places[1] && places[1] < places[2] && places[2] < last().replies[0].at,
                  "those of one record each at a place of its own: " + places)
            same(replies(), "Done.", "its answer after them")
            readAs("agy", home + "/.gemini/antigravity-cli/brain/" + readId + "/.system_generated/logs/transcript.jsonl",
                   [{ type: "USER_INPUT", content: "<USER_REQUEST>Run it</USER_REQUEST>" },
                    { type: "PLANNER_RESPONSE", tool_calls: [{ name: "call_mcp_tool",
                        args: { Arguments: "{\"name\":\"Tests\"}", ServerName: "\"crt-plus\"", ToolName: "\"open_pane\"" } }] }])
        },
        function() {
            same(told(), "Opening a pane: Tests", "Antigravity CLI")
            same(turns[asked].note, "Opening a pane: Tests", "what it does Now")
            readAs("agy", home + "/.gemini/antigravity-cli/brain/" + readId + "/.system_generated/logs/transcript.jsonl",
                   [{ type: "USER_INPUT", content: "<USER_REQUEST>Run it</USER_REQUEST>" },
                    { type: "PLANNER_RESPONSE", tool_calls: [{ name: "call_mcp_tool",
                        args: { Arguments: "{}", ServerName: "\"crt-plus\"", ToolName: "\"list_tabs\"" } }] },
                    { type: "GENERIC", content: "ok" }])
        },
        function() {
            same(told() + " / " + turns[asked].note, "Looking at the open tabs / undefined", "its call ended, a note and none Now")
            var call = { type: "assistant.message", data: { content: "", toolRequests: [
                { toolCallId: "c1", name: "crt-plus-list_tabs", arguments: {}, mcpServerName: "crt-plus", mcpToolName: "list_tabs" }] } }
            readAs("copilot", home + "/.copilot/session-state/" + readId + "/events.jsonl",
                   [{ type: "user.message", data: { content: "Run it" } }, call,
                    { type: "tool.execution_complete", data: { toolCallId: "other", success: true } }])
        },
        function() {
            same(turns[asked].note, "Looking at the open tabs", "Copilot CLI: Now while another's call ends")
            probe.run("echo '" + JSON.stringify({ type: "tool.execution_complete", data: { toolCallId: "c1", success: true } })
                      + "' >> ~/.copilot/session-state/" + readId + "/events.jsonl")
            asked++
            aiSessions.readTurns(asked, "toolnotes", "copilot", readId, "", 10)
            until(function() { return turns[asked] !== undefined }, "its turns again")
        },
        function() {
            same(told() + " / " + turns[asked].note, "Looking at the open tabs / undefined", "and none once its own has")
            // ---- the view
            a = app.windows[0]; a.width = 1000; a.height = 640
            probe.activate(a)
            until(function() { return ready(a, 0) }, "the first shell")
        },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + standinId + " 12000 100\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === standinId }, "an AI tool, its session found")
        },
        function() {
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            view.promptBox.text = "ponder the deck"
            view.promptBox.forceActiveFocus()
            probe.key(a, Qt.Key_Return)
            until(function() { return view._works && probe.run("cat ~/.claude/projects/-standin/" + standinId + ".jsonl").indexOf("ponder the deck") >= 0 },
                  "the tool at work, its prompt written")
        },
        function() {
            append(crt("open_pane", { name: "Fix the form" }))
            until(function() { return now() === "Opening a pane: Fix the form" }, "a call of CRT Plus's, in Now")
        },
        function() {
            append(crt("read_pane"))
            until(function() { return now() === "Reading a pane" && lines().indexOf("Opening a pane: Fix the form") >= 0 },
                  "the next one there, the first in the history")
        },
        function() { pause(400) },
        function() {
            same(lines().filter(function(l) { return l === "Reading a pane" }).length, 0, "the one Now says not there too")
            append(ended())
            until(function() { return now() !== "Reading a pane" && lines().indexOf("Reading a pane") >= 0 }, "it has ended: in the history, not in Now")
            check(view._works, "the tool still at work")
        },
        function() {
            append(crt("read_pane"))
            pause(3000)
        },
        function() {
            same(lines().filter(function(l) { return l === "Reading a pane" }).length, 1, "called again, there still, once")
            check(now() !== "Reading a pane", "and not in Now again: " + now())
            // ---- what CRT Plus types
            append(asks("[CRT Plus] Message from pane \"Lead\" (read_messages)"))
            append(says("I read it.", "end_turn"))
            append(asks("[CRT Plus: instruction from an AI tool in another pane of this tab] [CRT Plus: pane \"Mac App\"] Run the tests"))
            append(crt("read_messages"))
            append(says("They pass.", "end_turn"))
            until(function() { return texts("repliesAnswer").indexOf("They pass.") >= 0 }, "two prompts of CRT Plus's, answered")
        },
        function() { pause(400) },
        function() {
            var all = lines()
            check(all.indexOf("Message from pane Lead") >= 0, "the message's a note")
            check(all.indexOf("From pane Mac App: Run the tests") >= 0, "the instruction's too")
            check(all.indexOf("Reading its messages") >= 0, "and what the tool did after it")
            check(texts("repliesAnswer").indexOf("I read it.") >= 0, "its answer a card")
            same(texts("repliesYou").join(" | "), "ponder the deck", "no bubble but the person's")
            same(view._promptsBefore().join(" | "), "ponder the deck", "nor for the up arrow")
            if (pictures !== "") probe.pictureOfWindow(a, 0, 0, a.width, a.height, pictures + "/toolnotes.png")
            // ---- a remote client
            ai.terminal.openChatFeed(20)
            ai.terminal.chatFeed.publish = function(kind, epoch, sequence, json) {
                t.feedTurns = t.feedTurns.concat(JSON.parse(json).turns || [])
                return true
            }
            ai.terminal.chatFeed.open(20)
            until(function() { return feedTurns.length >= 3 }, "the turns, told to a remote client")
        },
        function() {
            var told = feedTurns.map(function(turn) { return turn.note }).sort()
            same(told.join(" | "), " | From pane Mac App: Run the tests | Message from pane Lead", "each with its note, the person's with none")
        }
    ]
}
