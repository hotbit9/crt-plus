// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What its pane being the tab's Orchestrator lets an AI tool do, and not do, to
// panes of every kind and to tabs of them (BrowserTools.js, SimulatorTools.js,
// FileTools.js, PaneTabs.js), and who may give and end that mark (PaneTabs.js).
// Terminal panes are the end-to-end test's (scripts/test-move-tab.sh aipanes).
// Run by scripts/test-ai-panes.sh.

import QtQuick
import QtTest
import "BrowserTools.js" as BrowserTools
import "FileTools.js" as FileTools
import "PaneTabs.js" as PaneTabs
import "SimulatorSharing.js" as SimulatorSharing
import "SimulatorTools.js" as SimulatorTools

TestCase {
    name: "Orchestrator"

    // "lead" is a tab's Orchestrator, "worker" an AI tool like any other; both
    // run in a tab, "ended" in none any more.
    readonly property var statuses: ({ ok: 0, noPane: 3, notHandedOver: 4, notAllowed: 5, failed: 6, timeout: 7, refused: 8 })
    property var said: null
    property var closed: []

    /// What the four kinds of tools read of the app, with one pane.
    function env(pane, more) {
        said = null
        closed = []
        return Object.assign({
            actions: { open: 1, close: 2, ask: 3, list: 4, borrow: 5, orchestrator: 6 }, statuses: statuses,
            answer: function(status, result) { verify(said === null, "answered once"); said = { status: status, error: result.error || "", result: result } },
            tabOf: function(id) { return id === "ended" ? null : "tab of " + id },
            panes: function() { return [pane] },
            tabs: function() { return [{ tab: "t", title: "", customTitle: "", panes: [pane] }] },
            isOrchestrator: function(id) { return id === "lead" },
            atPaneLimit: function(id) { return id === "lead" },
            paneLimit: 3, mayClose: true, mayCloseAny: true, closeLabel: "LET THEM CLOSE", closeAnyLabel: "ANY TAB",
            askLimits: { reasonMax: 200, cooldownMs: 0 },
            close: function(item) { closed.push(item); arguments[arguments.length - 1]("pane") },
            closeTab: function(id, items, done) { closed = closed.concat(items); done("tab") },
            isFile: function() { return true }
        }, more || {})
    }
    function pane(openedBy, handedOver, modified) {
        var item = { modified: !!modified, path: "/x" }
        return { browser: "p", simulator: "p", file: "p", id: "p", kind: "file", tab: "t", title: "", url: "",
                 openedBy: openedBy, openedOrder: 1, handedOver: !!handedOver, item: item, page: item }
    }
    readonly property var tools: ({
        "a web page": BrowserTools, "a simulator": SimulatorTools, "an editor": FileTools, "a tab of panes": PaneTabs
    })
    function request(who, action, args) { return { requester: who, browserId: "p", action: action, timeoutMs: 1000, args: args || {} } }

    // --- closing ---

    function test_close_data() {
        var rows = []
        for (var kind in tools) {
            var its = [
                { tag: "one it opened", who: "lead", by: "lead", ok: true },
                { tag: "one handed over to it", who: "lead", by: "lead", handed: true, says: BrowserTools.orchestratorClosesOwn },
                { tag: "the person's", who: "lead", by: "", says: BrowserTools.orchestratorClosesOwn },
                // Also what the person's Orchestrator has with the switch off (main.qml aiMayClose).
                { tag: "one it opened, with nothing but its own allowed", who: "lead", by: "lead", any: false, ok: true },
                { tag: "one handed over to it, with nothing but its own allowed", who: "lead", by: "lead", handed: true, any: false,
                  says: BrowserTools.orchestratorClosesOwn },
                { tag: "the person's, with nothing but its own allowed", who: "lead", by: "", any: false, says: BrowserTools.orchestratorClosesOwn },
                { tag: "another AI tool's", who: "lead", by: "worker", says: BrowserTools.orchestratorClosesOwn },
                { tag: "one whose AI tool is gone", who: "lead", by: "ended", says: BrowserTools.orchestratorClosesOwn },
                { tag: "one it opened, allowed no close", who: "lead", by: "lead", may: false, status: statuses.notAllowed, says: "LET THEM CLOSE" },
                // Any other AI tool: the switch in Settings alone decides.
                { tag: "one another tool opened itself, allowed no close", who: "worker", by: "worker", may: false, status: statuses.notAllowed,
                  says: "LET THEM CLOSE" },
                { tag: "one handed over, to another tool", who: "worker", by: "worker", handed: true, any: false, ok: true },
                { tag: "the person's, by another tool allowed any", who: "worker", by: "", ok: true },
                { tag: "the person's, by another tool", who: "worker", by: "", any: false, says: "ANY TAB" },
                { tag: "the Orchestrator's, by another tool", who: "worker", by: "lead", any: false, says: "ANY TAB" },
                { tag: "the person's, by a program in no tab", who: "", by: "", any: false, says: "ANY TAB" }
            ]
            its.forEach(function(r) { rows.push(Object.assign({}, r, { tag: kind + ": " + r.tag, kind: kind })) })
        }
        return rows
    }
    function test_close(r) {
        var p = pane(r.by, r.handed)
        tools[r.kind].carryOut(request(r.who, 2, r.kind === "a tab of panes" ? { tab_id: "t" } : {}),
                               env(p, { mayClose: r.may !== false, mayCloseAny: r.any !== false }))
        if (r.ok) {
            compare(said.status, statuses.ok, said.error)
            compare(closed.length, 1)
            verify(closed[0] === p.item)
            return
        }
        compare(said.status, r.status || statuses.notHandedOver, said.error)
        verify(said.error.indexOf(r.says) >= 0, said.error)
        compare(closed.length, 0, "nothing closed")
    }

    function test_closeUnsaved_data() {
        return [ { tag: "an Orchestrator", who: "lead" },
                 { tag: "an Orchestrator, with discard", who: "lead", discard: true, says: "also not with discard" },
                 { tag: "an Orchestrator, as a tab", who: "lead", tab: true },
                 { tag: "another tool", who: "worker", says: "give discard true" },
                 { tag: "another tool, with discard", who: "worker", discard: true, ok: true } ]
    }
    function test_closeUnsaved(r) {
        var args = r.tab ? { tab_id: "t" } : r.discard ? { discard: true } : {}
        var tool = r.tab ? PaneTabs : FileTools
        tool.carryOut(request(r.who, 2, args), env(pane(r.who, false, true)))
        compare(said.status, r.ok ? statuses.ok : statuses.failed, said.error)
        compare(closed.length, r.ok ? 1 : 0)
        verify(!r.says || said.error.indexOf(r.says) >= 0, said.error)
    }

    // --- opening: where, and the limit ---

    function test_where_data() {
        return [ { tag: "nothing named", args: {}, place: "any" }, { tag: "a pane", args: { pane: "x" }, place: "side" },
                 { tag: "a side", args: { direction: "down" }, place: "down" },
                 { tag: "both", args: { pane: "x", direction: "right" }, place: "right" } ]
    }
    function test_where(r) {
        var went = {}
        var open = function(paneId, place) { went.pane = paneId; went.place = place; arguments[arguments.length - 1]("failed", null) }
        BrowserTools.carryOut(request("worker", 1, Object.assign({ url: "about:blank" }, r.args)), env(null, { open: open }))
        compare(went.pane + " " + went.place, (r.args.pane || "worker") + " " + r.place, "a web page")
        FileTools.carryOut(request("worker", 1, Object.assign({ path: "/x" }, r.args)), env(null, { open: open }))
        compare(went.pane + " " + went.place, (r.args.pane || "worker") + " " + r.place, "a file")
        var devices = function(done) { done([{ udid: "u", name: "u", booted: true }], "") }
        SimulatorTools.carryOut(request("worker", 1, Object.assign({ device: "u" }, r.args)), env(null, { open: open, devices: devices }))
        compare(went.pane + " " + went.place, (r.args.pane || "worker") + " " + r.place, "a simulator")
    }
    function test_notOpened_data() { return [ { tag: "limit", says: "as many panes you opened are open as Settings > AI allows, 3" }, { tag: "no room", says: "large enough" } ] }
    function test_notOpened(r) {
        var not = function() { arguments[arguments.length - 1](r.tag, null) }
        var devices = function(done) { done([{ udid: "u", name: "u", booted: true }], "") }
        var its = env(null, { open: not, openTab: not, openAndroid: not, devices: devices, androidDevices: devices, androidLastDevice: "",
                              isAndroidDevice: function() { return false } })
        function refused(what) {
            compare(said.status, statuses.failed, what)
            verify(said.error.indexOf(r.says) >= 0, what + ": " + said.error)
            said = null
        }
        BrowserTools.carryOut(request("lead", 1, { url: "about:blank" }), its); refused("a web page")
        FileTools.carryOut(request("lead", 1, { path: "/x" }), its); refused("a file")
        FileTools.carryOut(request("lead", 1, { path: "/x", new_tab: true }), its); refused("a file in a tab")
        SimulatorTools.carryOut(request("lead", 1, { device: "u" }), its); refused("a simulator")
    }
    /// A device another AI tool holds, wanted by an Orchestrator at its limit: refused before that
    /// tool or the person is asked.
    function test_borrowAtTheLimit() {
        var asked = 0
        var held = { simulator: "p", tab: "t", platform: "ios", title: "", openedBy: "worker", openedOrder: 1, handedOver: false,
                     item: { udid: "u" } }
        var sharing = SimulatorSharing.create({
            now: function() { return 0 }, supported: function() { return true }, notice: function() { asked++; return true },
            panes: function() { return [held] }, devices: function(done) { done([], "") }, open: function() { asked++ },
            close: function() {}, show: function() { asked++ }, drop: function() {}, wake: function() {},
            who: function() { return { title: "x", program: "claude", running: true, lastOutputMs: 0 } } })
        var its = env(held, { sharing: sharing, devices: function(done) { done([{ udid: "u", name: "u", booted: true }], "") },
                              isAndroidDevice: function() { return false } })
        SimulatorTools.carryOut(request("lead", 5, { device: "u" }), its)
        compare(said.status, statuses.failed)
        verify(said.error.indexOf("as many panes you opened are open") >= 0, said.error)
        compare(asked, 0, "nobody asked")
        said = null
        SimulatorTools.carryOut(request("other", 5, { device: "u" }), its)
        compare(said.status, statuses.ok, said.error)
        verify(asked > 0, "asked for another tool")
    }

    // --- the mark ---

    property var set: []
    function mark(who, args, pane) {
        set = []
        PaneTabs.carryOut(request(who, 6, args), env(null, {
            orchestratorRules: function(id) { return id === "lead" ? "THE RULES" : "" },
            terminalPane: function(id) { return pane },
            setOrchestrator: function(id, by) { set.push(id + " " + by) }
        }))
    }
    function terminal(more) { return Object.assign({ setBy: "", tabSetBy: "", holder: "", aiRunning: true }, more) }

    function test_rules() {
        mark("lead", {}, null)
        compare(said.result.rules, "THE RULES")
        mark("worker", {}, null)
        compare(said.result.rules, "")
        mark("", {}, null)
        compare(said.result.rules, "", "a program in no tab")
    }
    function test_mark_data() {
        return [
            // Its own pane.
            { tag: "itself", args: { on: true }, sets: "worker ai" },
            { tag: "itself, seen as no AI tool", args: { on: true }, pane: { aiRunning: false }, sets: "worker ai" },
            { tag: "itself again", args: { on: true }, pane: { setBy: "ai", tabSetBy: "ai" }, sets: "" },
            { tag: "itself no more", args: { on: false }, pane: { setBy: "ai", tabSetBy: "ai" }, sets: "worker " },
            { tag: "itself no more, never marked", args: { on: false }, sets: "" },
            { tag: "itself, one an AI tool marked in its tab", args: { on: true }, pane: { tabSetBy: "ai" }, sets: "worker ai" },
            // What the person set stands.
            { tag: "from the person's", args: { on: true }, pane: { tabSetBy: "person" }, says: "the person made another pane" },
            { tag: "the person's ended", args: { on: false }, pane: { setBy: "person", tabSetBy: "person" }, says: "the person made that pane" },
            { tag: "the person's, asked for again", args: { on: true }, pane: { setBy: "person", tabSetBy: "person" }, sets: "" },
            // Another pane.
            { tag: "one it holds", args: { on: true, pane: "p" }, pane: { holder: "worker" }, sets: "p ai" },
            { tag: "one it holds, no more", args: { on: false, pane: "p" }, pane: { holder: "worker", setBy: "ai", tabSetBy: "ai", aiRunning: false }, sets: "p " },
            { tag: "one it holds, a shell", args: { on: true, pane: "p" }, pane: { holder: "worker", aiRunning: false }, says: "no AI tool runs", status: 6 },
            { tag: "one it holds, from the person's", args: { on: true, pane: "p" }, pane: { holder: "worker", tabSetBy: "person" }, says: "the person made another pane" },
            { tag: "one it holds, the person's mark ended", args: { on: false, pane: "p" }, pane: { holder: "worker", setBy: "person", tabSetBy: "person" }, says: "the person made that pane" },
            { tag: "the person's pane", args: { on: true, pane: "p" }, says: "that pane is the person's" },
            { tag: "another AI tool's pane", args: { on: true, pane: "p" }, pane: { holder: "lead" }, says: "another AI tool's" },
            { tag: "another AI tool's mark ended", args: { on: false, pane: "p" }, pane: { holder: "lead", setBy: "ai", tabSetBy: "ai" }, says: "another AI tool's" },
            // Not a pane, not a request.
            { tag: "no such pane", args: { on: true, pane: "p" }, none: true, says: "no terminal pane", status: 3 },
            { tag: "a program in no tab", who: "", args: { on: true }, none: true, says: "no terminal pane", status: 3 },
            { tag: "on is no word", args: { on: "yes" }, says: "on must be true or false", status: 8 },
            { tag: "a pane without on", args: { pane: "p" }, says: "on must be true or false", status: 8 },
            { tag: "something else", args: { by: "person" }, says: "takes on, pane, not by", status: 8 }
        ]
    }
    function test_mark(r) {
        mark(r.who === undefined ? "worker" : r.who, r.args, r.none ? null : terminal(r.pane))
        compare(set.join(), r.sets || "")
        if (r.says === undefined) {
            compare(said.status, statuses.ok, said.error)
            compare(said.result.changed, r.sets !== "")
            return
        }
        compare(said.status, r.status || statuses.notHandedOver, said.error)
        verify(said.error.indexOf(r.says) >= 0, said.error)
    }
}
