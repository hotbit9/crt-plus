// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What the Dashboard costs, in CPU time of this program, the page's process
// and the one that draws WebKit's pages (the Mac's window server is not in
// it): open on a tab of four shells at rest; open with three printing a line
// five times a second and an AI tool at work in the first (ai-standin.zsh,
// its transcript over a megabyte long), their output flowing on its paths;
// the same with the AI tool's details open, its turn read as it goes on; and
// closed with the four still at work, the tab drawn again. cocoa only.
//   SECONDS_EACH=<n>   how long each is measured, 10 by default
import QtQuick
DashboardDriver {
    id: t
    property var from: null; property double since: 0
    readonly property int each: (Number(probe.env("SECONDS_EACH")) || 10) * 1000
    patience: each + 10000
    function states() { return dash(a).model.nodes.map(function(n) { return n.state }).join() }
    function start() { from = probe.useOfDashboard(a); since = Date.now(); pause(each) }
    function took(what) {
        var now = probe.useOfDashboard(a), s = (Date.now() - since) / 10, out = {}
        for (var k in now) out[k] = (now[k] - from[k]) / s
        say(what + ": " + ["app", "page", "drawing"].map(function(k) { return k + " " + out[k].toFixed(2) + "%" }).join(", "))
        return out
    }
    steps: [
        function() { a = app.windows[0]; a.width = 1200; a.height = 700; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "two") },
        function() { leaves(a, 0)[0].split(Qt.Vertical); leaves(a, 0)[1].split(Qt.Vertical); until(function() { return leaves(a, 0).length === 4 && ready(a, 0) }, "four") },
        function() {
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown }, "the Dashboard")
        },
        function() {
            tabsOf(a).showDashboardView(tabsOf(a).tabIdAt(0))
            until(function() { return inPage("return document.querySelectorAll('#wires path:not(.use)').length") === "4" && states() === "quiet,quiet,quiet,quiet" }, "the tab: four paths, all at rest")
        },
        function() { pause(1000) },
        start,
        function() {
            var r = took("open, four at rest")
            check(r.page + r.drawing < 0.5, "nothing drawn with nothing at work")
            for (var i = 1; i < 4; i++) type(leaves(a, 0)[i], "while :; do echo $RANDOM; sleep 0.2; done\n")
            var id = "77777777-8888-4999-8aaa-bbbbbbbbbbbb", old = "{\"type\":\"assistant\",\"message\":{\"id\":\"old\",\"content\":[{\"type\":\"text\",\"text\":\"" + "an earlier answer ".repeat(8) + "\"}]}}"
            probe.run("mkdir -p ~/.claude/projects/-standin && yes '" + old + "' | head -n 6000 > ~/.claude/projects/-standin/" + id + ".jsonl")
            type(leaves(a, 0)[0], "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + id + " 600000 0\n")
            until(function() { var t = leaves(a, 0)[0].terminal; return t.aiRunning && t.aiSession.sessionId === id }, "an AI tool in the first, its session found")
        },
        function() {
            type(leaves(a, 0)[0], "work on\n")
            until(function() { return states() === "working,working,working,working" }, "four at work")
        },
        function() { pause(2000) },
        start,
        function() {
            check(Number(inPage("return document.querySelectorAll('#wires circle').length")) > 0, "their output flows")
            var r = took("open, four at work")
            check(r.page + r.drawing < 10, "not much")
            dash(a).pick(leaves(a, 0)[0].terminal.dashboardId)
            until(function() { return inPage("return document.getElementById('drawer').classList.contains('open')") === "1" }, "one's details")
        },
        function() { pause(1000) },
        start,
        function() {
            var r = took("open, four at work, one's details open")
            check(r.page + r.drawing < 10, "not much")
            tabsOf(a).toggleDashboard()
            until(function() { return !dash(a).shown }, "the Dashboard closed")
        },
        function() { pause(2000) },
        start,
        function() {
            var r = took("closed, four at work")
            check(r.page + r.drawing < 0.5, "nothing drawn of it, closed")
            same(inPage("return document.querySelectorAll('#wires circle').length + ' ' + document.body.classList.contains('asleep')"), "0 true", "no dot left, asleep")
        }
    ]
}
