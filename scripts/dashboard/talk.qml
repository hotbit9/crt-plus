// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// One tab acting on or writing to another, as the daemon tells the app
// (MSG_TAB_LINK). Between a tab handed over and its holder, a dot runs along
// their path from the one that acted, either way, the path still otherwise;
// a tab handed over and given its task at once gets its dot on that path, not
// a path of its own. The app leaves the reads and the tasks to the daemon
// then: the handover made and the owner's read, which it sees for itself,
// run nothing. Between any other two, a path of their own, from the one that
// acted, a dot running along it, fades and goes after a while. A kind this
// app does not know, and panes it does not have, draw nothing. The AI tool
// here is `cat` under Claude Code's name. cocoa only, with the stand-in for
// the daemon.
import QtQuick
DashboardDriver {
    id: t
    patience: 26000
    property var s: ({})
    property var told: ({})
    property int count: 0
    property bool reduced: false
    readonly property string dir: probe.env("MOVETAB_DIR")

    function file(name, value) { return "cat > " + dir + "/" + name + ".part <<'XXX'\n" + JSON.stringify(value) + "\nXXX\nmv " + dir + "/" + name + ".part " + dir + "/" + name + ".json\n" }
    function write(name, value) { probe.run(file(name, value)) }
    /// The daemon's word that `from` acted on `to`, as `kind` (a TabLinkKind):
    /// the shell's lines to write it, run by link() or after another's.
    function linkFile(from, to, kind) { told[String(++count)] = [from, to, kind]; return file("links", told) }
    function link(from, to, kind) { probe.run(linkFile(from, to, kind)) }
    function leaf(name) { for (var l of leaves(a, 0).concat(leaves(a, 1))) if (l.terminal && sid(l) === s[name]) return l; return null }
    function node(name) { var id = s[name] || name; return dash(a).model.nodes.filter(function(n) { return n.id === id })[0] }
    function names() { var r = {}; for (var k in s) r[s[k]] = k; return r }
    function dots(want, what) { ran(want, what, names(), reduced) }
    /// The paths of links drawn: "from>to", by the names in `s`.
    function linkPaths() {
        var n = names()
        return inPage("return [...document.querySelectorAll('#wires path.link')].map(p => p.dataset.from + '>' + p.dataset.to).join()")
               .split(",").filter(function(x) { return x }).map(function(x) { return x.split(">").map(function(id) { return n[id] || id }).join(">") }).join()
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1400; a.height = 760; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a pane beside it") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a second tab") },
        function() {
            s = { lead: sid(leaves(a, 0)[0]), near: sid(leaves(a, 0)[1]), far: sid(leaves(a, 1)[0]) }
            type(leaf("lead"), "ARGV0=claude cat\n")
            tabsOf(a).selectTabFaded(0)
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && node("lead") && node("lead").kind === "ai" }, "the Dashboard, with the AI tool")
        },
        function() {
            tabsOf(a).showDashboardView("all")
            reduced = inPage("return matchMedia('(prefers-reduced-motion: reduce)').matches ? 'yes' : 'no'") === "yes"
            // Every path of their own drawn, as it goes.
            inPage("window.linked = new Set(); (function look() { for (const p of document.querySelectorAll('#wires path.link')) linked.add(p.dataset.from + '>' + p.dataset.to); requestAnimationFrame(look) })(); return 1")
            watchFlows()
            // The view drawn in place: a dot for a path still to be drawn would
            // find none.
            pause(1000)
        },
        function() {
            // ---- handed over and given its task at once, as open_tab does
            probe.run(file("handovers", { [s.far]: s.lead }) + linkFile(s.lead, s.far, 7))
            until(function() { return node("far").up === s.lead }, "the other tab handed over to it")
        },
        function() { dots("lead>far from its start", "its task, along the path to it, and nothing for the handover") },
        function() {
            same(inPage("return [...linked].join()"), "", "no path of their own, ever")
            // ---- the owner's read, which the daemon tells when it does
            write("reads", { [s.far]: 1 })
            pause(2000)
        },
        function() {
            same(flows(names()), "", "the owner's read, of which the daemon says nothing here: no dot")
            // ---- the holder types in it
            link(s.lead, s.far, 1)
            dots("lead>far from its start", "a line typed there")
        },
        function() {
            // ---- and the other way: the tab reports to its holder
            link(s.far, s.lead, 5)
            dots("lead>far from its end", "a report back")
        },
        function() { pause(3000) },
        function() {
            same(flows(names()), "", "nothing passes: no dot")
            same(node("far").up, s.lead, "still the tool's")
            // ---- two that are nothing to each other
            link(s.near, s.far, 4)
            until(function() { return linkPaths() === "near>far" }, "a message between two others: a path of their own, from the one that wrote")
        },
        function() {
            same([node("near").up, node("far").up].join(), ["you", s.lead].join(), "neither under the other")
            same(inPage("return document.querySelector('#wires path.link').getAnimations().length"), reduced ? "0" : "1", reduced ? "Reduce Motion: no fading" : "it fades")
            dots("link near>far from its start", "a dot along it")
        },
        function() {
            // ---- what draws nothing
            link(s.near, "00000000-0000-0000-0000-000000000000", 4)
            link(s.lead, s.near, 99)
            pause(1500)
        },
        function() {
            same(flows(names()), "", "a pane it does not have, a kind it does not know: no dot")
            same(linkPaths(), "near>far", "nor a path")
            until(function() { return linkPaths() === "" }, "after a while, gone")
        },
        function() { same(inPage("return document.querySelectorAll('#wires path.link').length"), "0", "no path of their own left") }
    ]
}
