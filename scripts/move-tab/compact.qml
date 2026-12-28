// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A compact Claude Code makes by itself in the middle of a turn, with the
// daemon itself (WITH_DAEMON) and the crtplus helper run as its hooks in the
// pane (hooks.sh): the hook of the tool after it tells the daemon, which says
// an Orchestrator's role again with that hook, once, and tells the app, which
// marks the pane's header -- when, how much, and that the Orchestrator was
// reminded -- until the person's next prompt there, or a click on the mark. A
// compact from before the turn is no news, a pane that is no Orchestrator is
// marked and told nothing, and the person's own /compact is not marked.
// cocoa only (it clicks).
import QtQuick
Driver {
    id: t
    patience: 20000
    property var a
    readonly property string dir: probe.env("MOVETAB_DIR")
    readonly property string roleSaid: "[CRT Plus] You, not your subagents, are this tab's Orchestrator"
    property var id: ({})       // the panes' sessions: lead, the tab's Orchestrator, and side
    property var n: ({ lead: 0, side: 0 })   // the hooks asked of each
    property double at: 0       // when the last compact written was made

    function leafOf(name) { return app.dashboardLeaf(id[name]).leaf }
    function live(row) { return leaves(a, row).length > 0 && leaves(a, row).every(function(l) { return sid(l) !== "" }) }
    /// A stand-in for Claude Code in the pane `name`, in its foreground.
    function claude(name) {
        probe.run("mkdir -p '" + dir + "/" + name + "'")
        type(leafOf(name), "(exec -a claude /bin/bash '" + probe.env("MOVETAB_HERE") + "/hooks.sh' '" + dir + "' '" + dir + "/" + name
                           + "' '" + probe.env("MOVETAB_HELPER") + "')\n")
    }
    /// Its hook of `event` runs; said() is what it printed.
    function hook(name, event) {
        n[name]++
        probe.run("printf %s " + event + " > '" + dir + "/" + name + "/ask" + n[name] + "'")
        until(function() { return said(name) !== "" }, event + " in " + name)
    }
    function said(name) { return probe.readFile(dir + "/" + name + "/said" + n[name]) }
    /// Its transcript holds a compact made `ago` ms ago, by Claude Code itself or for the person's /compact.
    function compacted(name, uuid, ago, trigger) {
        at = Date.now() - ago
        var line = JSON.stringify({ type: "system", subtype: "compact_boundary", content: "Conversation compacted",
                                    timestamp: new Date(at).toISOString(), uuid: uuid,
                                    compactMetadata: { trigger: trigger, preTokens: 267000, postTokens: 45000 } })
        probe.run("printf '%s\\n' '{\"type\":\"user\"}' '" + line + "' '{\"type\":\"user\"}' > '" + dir + "/" + name + "/transcript.jsonl'")
    }
    /// The mark in its header.
    function mark(name) { return all(leafOf(name), function(i) { return i.objectName === "paneHeaderCompacted" }, true)[0] }
    function marked(name) { return mark(name).visible }

    steps: [
        function() { a = app.windows[0]; probe.activate(a); a.width = 1600; a.height = 900; until(function() { return live(0) }, "the first shell") },
        function() { root(a, 0).split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && live(0) }, "a split tab") },
        function() {
            id = { lead: sid(leaves(a, 0)[0]), side: sid(leaves(a, 0)[1]) }
            claude("lead")
            claude("side")
            pause(1500)
        },
        function() { tabsOf(a).setOrchestrator(leafOf("lead"), "person"); pause(500) },

        // --- The Orchestrator's pane ---
        function() { compacted("lead", "cccccccc-0000-4000-8000-000000000001", 60000, "auto"); hook("lead", "UserPromptSubmit") },
        function() { check(said("lead").indexOf(roleSaid) >= 0, "a prompt says the role: " + said("lead")); hook("lead", "PostToolUse") },
        function() { same(said("lead").trim(), "end", "a compact from before the turn: nothing said"); pause(400) },
        function() {
            check(!marked("lead"), "and no mark")
            compacted("lead", "cccccccc-0000-4000-8000-000000000002", 0, "auto")
            hook("lead", "PostToolUse")
        },
        function() {
            check(said("lead").indexOf(roleSaid) >= 0 && said("lead").indexOf("PostToolUse") >= 0, "one in the turn: the role said again, with the tool's hook: " + said("lead"))
            until(function() { return marked("lead") }, "the mark in its header")
        },
        function() {
            var m = mark("lead")
            same(m.text, "Compacted " + new Date(at).toLocaleTimeString(Qt.locale(), Locale.ShortFormat), "the word and when")
            same(m.lines.join(" | "), "Claude compacted this conversation in the middle of its task: from 267k to 45k tokens."
                 + " | Details from earlier may be lost. | It was reminded that it is the Orchestrator.", "what its tooltip says")
            check(!marked("side"), "no mark in the other pane")
            same(leafOf("lead").shownBadgeCount, 0, "no badge")
            hook("lead", "PostToolUse")
        },
        function() { same(said("lead").trim(), "end", "the next tool's hook brings the same compact: said once"); check(marked("lead"), "the mark stays"); hook("lead", "Stop") },
        function() { pause(300) },
        function() { check(marked("lead"), "and over the turn's end"); hook("lead", "UserPromptSubmit") },
        function() { until(function() { return !marked("lead") }, "the mark gone with the person's next prompt") },
        function() { hook("lead", "PostToolUse") },
        function() { same(said("lead").trim(), "end", "that compact is news no more"); pause(400) },
        function() { check(!marked("lead"), "nor marked again") },

        // --- A pane that is no Orchestrator ---
        function() { hook("side", "UserPromptSubmit") },
        function() { same(said("side").trim(), "end", "a prompt there says nothing"); compacted("side", "cccccccc-0000-4000-8000-000000000003", 0, "auto"); hook("side", "PostToolUse") },
        function() { same(said("side").trim(), "end", "nor a compact"); until(function() { return marked("side") }, "its mark all the same") },
        function() {
            same(mark("side").lines.length, 2, "with no word of an Orchestrator")
            var m = mark("side"), p = m.mapToItem(null, m.width / 2, m.height / 2)
            probe.clickInView(a, p.x, p.y, false, 0, 1)
            until(function() { return !marked("side") }, "a click takes it away")
        },
        function() { compacted("side", "cccccccc-0000-4000-8000-000000000004", 0, "manual"); hook("side", "PostToolUse") },
        function() { pause(500) },
        function() { check(!marked("side"), "the person's own /compact: no mark") },
        function() {
            probe.run("printf quit > '" + dir + "/lead/ask" + (n.lead + 1) + "'; printf quit > '" + dir + "/side/ask" + (n.side + 1) + "'")
            pause(500)
        }
    ]
}
