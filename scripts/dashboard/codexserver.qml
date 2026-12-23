// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A Codex CLI whose session its shared background server runs ("codex
// app-server"), which holds the session's lock and file, the CLI nothing
// (AiSessionLookup::sessionOf, codexServerSession): its pane finds the session
// made after it started in its folder, and its turns are read from a file
// shaped as the server 0.179 writes them for the CLI 0.172 -- the person's
// prompts, not AGENTS.md; each answer once, not again from the events that
// repeat it. Another Codex in the same folder, started by the time a second
// session's lock is made, could have made that one: it is not taken until
// that one has gone, and then it is, the CLI's last. A CLI that holds its
// session's lock itself is found as before. The servers and the other CLI are
// stand-ins, a small program named codex that keeps its files open and waits.
// With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string home: probe.run("printf %s \"$HOME\"")
    readonly property string day: probe.run("date +%Y/%m/%d").trim()
    readonly property string firstId: "11111111-2222-4333-8444-555555555555"
    readonly property string secondId: "22222222-3333-4444-8555-666666666666"
    readonly property string ownId: "33333333-4444-4555-8666-777777777777"
    property var turns: ({})
    property int asked: 9000
    property int request: 0
    property string otherPid: ""
    /// `records`, one JSON record a line, into `path` under HOME.
    function write(path, records) {
        var full = home + "/" + path
        probe.run("mkdir -p \"$(dirname '" + full + "')\" && cat > '" + full + "' <<'XXX'\n"
                  + records.map(function(r) { return typeof r === "string" ? r : JSON.stringify(r) }).join("\n") + "\nXXX")
    }
    /// A session file of the server's for session `id` in `folder`, two turns
    /// in it, its records as the server writes them, with other words.
    function serverFile(id, folder, prompts) {
        var n = 0
        var rec = function(type, payload) { return { timestamp: "2026-12-20T10:58:0" + (n % 10) + ".000Z", ordinal: n++, type: type, payload: payload } }
        var user = function(texts, kinds, provenances) {
            var r = rec("response_item", { type: "message", id: "msg_u" + n, role: "user", content: texts.map(function(x) { return { type: "input_text", text: x } }),
                                           internal_chat_message_metadata_passthrough: { turn_id: "t", create_time: 1, content_item_kinds: kinds,
                                                                                          content_item_metadata: provenances.map(function(p) { return { provenance: p } }) } })
            r.metadata = { history_sequence: n, sampled_through_sequence: n, client_authored: true }
            return r
        }
        var turn = function(prompt, answer) {
            return [rec("event_msg", { type: "task_started", turn_id: "t", started_at: 1, model_context_window: 258400 }),
                    rec("turn_context", { turn_id: "t", cwd: folder, model: "m" }),
                    user([prompt], ["user.text"], [{ type: "user" }]),
                    rec("event_msg", { type: "item_completed", thread_id: id, turn_id: "t",
                                       item: { type: "UserMessage", id: "i", client_id: "c", content: [{ type: "text", text: prompt, text_elements: [] }] } }),
                    rec("event_msg", { type: "item_completed", thread_id: id, turn_id: "t",
                                       item: { type: "AgentMessage", id: "a", content: [{ type: "Text", text: answer }], phase: "final_answer" } }),
                    rec("response_item", { type: "message", status: "completed", id: "msg_a" + n, role: "assistant", phase: "final_answer",
                                           content: [{ type: "output_text", text: answer, annotations: [], logprobs: [] }],
                                           internal_chat_message_metadata_passthrough: { turn_id: "t", create_time: 1, content_item_kinds: ["unknown"] } }),
                    rec("token_usage_record", { input_tokens: 1 }),
                    rec("event_msg", { type: "token_count", info: { total_token_usage: { input_tokens: 100, output_tokens: 10 },
                                                                     last_token_usage: { input_tokens: 100, output_tokens: 10 }, model_context_window: 258400 } }),
                    rec("event_msg", { type: "task_complete", turn_id: "t", last_agent_message: answer })]
        }
        var records = [rec("session_meta", { session_id: id, id: id, timestamp: "2026-12-20T10:57:52.673Z", cwd: folder, runtime_workspace_roots: [folder],
                                             originator: "codex-tui", cli_version: "0.179.0", source: "vscode", thread_source: "user", model_provider: "openai",
                                             base_instructions: { text: "The model's instructions", provenance: { type: "model", model: "m" } },
                                             history_mode: "paginated" }),
                       rec("event_msg", { type: "task_started", turn_id: "t0" }),
                       rec("response_item", { type: "message", role: "developer", content: [{ type: "input_text", text: "The developer's notes" }] }),
                       rec("world_state", { x: 1 }),
                       user(["# AGENTS.md of the folder", "<environment_context>here</environment_context>"], ["agents_md.instructions", "environment_context"],
                            [{ type: "agents_md" }, { type: "harness", hook: false }])]
        records = records.concat(turn(prompts[0], prompts[1]), [rec("event_msg", { type: "thread_settings_applied", thread_id: id })], turn(prompts[2], prompts[3]))
        write(".codex/sessions/" + day + "/rollout-2026-12-20T10-57-52-" + id + ".jsonl", records)
    }
    /// A server's stand-in, holding the lock of session `id`, made now.
    function serve(id) {
        var lock = home + "/.codex/thread-writer-locks/" + id + ".lock"
        return probe.run("mkdir -p ~/.codex/thread-writer-locks && : > '" + lock + "' && cd ~ && "
                         + "{ ~/bin/codex app-server --listen unix:// 3<'" + lock + "' >/dev/null 2>&1 & } && echo $!").trim()
    }
    function readAll(id) { asked++; aiSessions.readTurns(asked, "codexserver", "codex", id, "", 5); return asked }
    Connections {
        target: aiSessions
        function onTurnRead(requestId, turn) { if (requestId > 9000) { var all = t.turns; all[requestId] = turn; t.turns = all } }
    }
    function told() {
        return Array.prototype.map.call(turns[request].turns || [], function(turn) {
            return turn.prompt + ": " + Array.prototype.map.call(turn.replies || [], function(r) { return r.text }).join(", ")
        }).join(" | ")
    }
    function aiSession(i) { return leaves(a, 0)[i].terminal.aiSession }
    steps: [
        function() {
            // Named codex by its executable, as Codex's own is; it waits up to
            // 30 seconds, or until ~/stop is there.
            same(probe.run("mkdir -p ~/bin ~/proj && cc -x c -o ~/bin/codex - <<'XXX' 2>&1 && echo made\n"
                           + "#include <stdio.h>\n#include <stdlib.h>\n#include <unistd.h>\n"
                           + "int main(void) { char stop[4096]; snprintf(stop, sizeof stop, \"%s/stop\", getenv(\"HOME\"));\n"
                           + "  for (int i = 0; i < 300 && access(stop, F_OK) != 0; i++) usleep(100000); return 0; }\nXXX"), "made\n", "the stand-in")
            serverFile(firstId, home + "/proj", ["Say hi", "Hi! It came through.", "Test again", "Got it again."])
            serverFile(secondId, home + "/proj", ["Start over", "Started over.", "And again", "Again."])
            a = app.windows[0]; a.width = 1200; a.height = 700; probe.activate(a)
            until(function() { return ready(a, 0) }, "the first shell")
        },
        function() {
            type(leaves(a, 0)[0], "cd ~/proj && ARGV0=codex cat\n")
            until(function() { return leaves(a, 0)[0].terminal.aiRunning }, "Codex in it")
        },
        function() {
            same(aiSession(0).sessionId, undefined, "no session yet: none is held")
            check(serve(firstId) !== "", "a server holds the lock of a session it made since")
            until(function() { return aiSession(0).sessionId === firstId }, "its session found through the server")
        },
        function() {
            same(aiSession(0).folder + "|" + aiSession(0).resumeCommand, home + "/proj|codex resume " + firstId, "its folder, as the file names it, and its resume command")
            request = readAll(firstId)
            until(function() { return turns[request] !== undefined }, "its turns")
        },
        function() {
            same(told(), "Say hi: Hi! It came through. | Test again: Got it again.", "its turns: the person's prompts, each answer once")
            otherPid = probe.run("cd ~/proj && { ~/bin/codex >/dev/null 2>&1 & } && echo $!").trim()
            pause(300)
        },
        function() {
            check(serve(secondId) !== "", "another session, made after another Codex started in its folder")
            pause(4500)
        },
        function() {
            same(aiSession(0).sessionId, firstId, "that one not taken: the other could have made it")
            probe.run("kill " + otherPid)
            until(function() { return aiSession(0).sessionId === secondId }, "taken once the other has gone: the last made since it started")
        },
        function() {
            leaves(a, 0)[0].split(Qt.Horizontal)
            until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it")
        },
        function() {
            write(".codex/sessions/" + day + "/rollout-2026-12-20T10-57-52-" + ownId + ".jsonl",
                  [{ type: "session_meta", payload: { id: ownId, cwd: home + "/proj" } }])
            probe.run(": > ~/.codex/thread-writer-locks/" + ownId + ".lock")
            type(leaves(a, 0)[1], "cd ~/proj && ARGV0=codex cat 3<~/.codex/thread-writer-locks/" + ownId + ".lock\n")
            until(function() { return aiSession(1).sessionId === ownId }, "a CLI that holds its lock itself: found as before")
        },
        function() {
            same(aiSession(0).sessionId, secondId, "and the first keeps its own")
            probe.run("touch ~/stop")
        }
    ]
}
