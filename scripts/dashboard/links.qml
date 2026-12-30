// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A tab handed over to an AI tool hangs from it in the Dashboard for as long
// as the handover lasts, its path still but for a dot that runs along it from
// whichever of the two acts on the other. With a daemon from before
// MSG_TAB_LINK, as here, the app sees for itself: the handover made, the tool
// reading the tab as its owner, the tool naming its pane; an AI tool acting on
// a pane it does not hold runs along a path of their own. The tab's screen
// changing runs nothing along its path to the tool. A file pane the tool
// opened keeps its path. The card that moves under the tool, and the paths
// that come and go, are animated. The AI tool here is `cat` under Claude
// Code's name. cocoa only, with the stand-in for the daemon.
import QtQuick
DashboardDriver {
    id: t
    patience: 15000
    property var s: ({})
    property string fileId: ""
    property bool reduced: false
    readonly property string dir: probe.env("MOVETAB_DIR")
    readonly property string home: probe.run("printf %s \"$HOME\"")
    readonly property string pictures: probe.env("PICTURES")

    function write(name, value) { probe.run("cat > " + dir + "/" + name + ".part <<'XXX'\n" + JSON.stringify(value) + "\nXXX\nmv " + dir + "/" + name + ".part " + dir + "/" + name + ".json") }
    function leaf(name) { for (var l of leaves(a, 0).concat(leaves(a, 1))) if (l.terminal && sid(l) === s[name]) return l; return null }
    function node(name) { var id = s[name] || name; return dash(a).model.nodes.filter(function(n) { return n.id === id })[0] }
    function names() { var r = { [fileId]: "file" }; for (var k in s) r[s[k]] = k; return r }
    function named(list) { var n = names(); return list.split(",").filter(function(x) { return x }).map(function(x) { return x.split(">").map(function(id) { return n[id] || id }).join(">") }).sort().join() }
    /// What hangs from what in the page: each path's "up>id", by the names
    /// above, sorted; not the path of two panes that hang from neither.
    function drawn() {
        return named(inPage("return [...document.querySelectorAll('#wires path:not(.link, .use)')].map(p => p.dataset.up + '>' + p.dataset.id).join()"))
    }
    /// The lines that stand out, the picked card's, as in drawn(), those of two
    /// panes that hang from neither too: each wider than the others, over
    /// them all.
    function lit() {
        return named(inPage("const w = p => parseFloat(getComputedStyle(p).strokeWidth), all = [...document.querySelectorAll('#wires path')], on = all.filter(p => p.classList.contains('lit')), off = all.filter(p => !on.includes(p));"
                      + "if (on.some(p => off.some(q => w(q) >= w(p) || all.indexOf(q) > all.indexOf(p)))) return 'no wider, or under another';"
                      + "return on.map(p => (p.dataset.up || p.dataset.from) + '>' + (p.dataset.from ? p.dataset.to : p.dataset.id)).join()"))
    }
    function topOf(id) { return Number(inPage("const e = " + card(id) + "; return e ? e.getBoundingClientRect().top : -1")) }
    /// What the page animated since asked last: cards and paths by their
    /// pane's id, "ghost" for the picture of what leaves.
    function animated() { return inPage("const r = [...window.seen].sort().join(); window.seen.clear(); return r") }
    function dots(want, what) { ran(want, what, names(), reduced) }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 760; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a pane beside it") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a second tab") },
        function() {
            s = { lead: sid(leaves(a, 0)[0]), near: sid(leaves(a, 0)[1]), far: sid(leaves(a, 1)[0]) }
            type(leaf("lead"), "ARGV0=claude cat\n")
            probe.run("printf 'notes' > \"$HOME/notes.md\"")
            leaf("lead").split(Qt.Vertical, { paneKind: "file", path: home + "/notes.md", line: 1, openedBy: s.lead })
            until(function() { fileId = leaves(a, 0).length === 3 ? leaves(a, 0).filter(function(l) { return !!l.fileView })[0].fileView.fileId : ""; return fileId !== "" && leaf("lead").terminal.aiRunning }, "an AI tool, and a file it opened")
        },
        function() {
            tabsOf(a).selectTabFaded(0)
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown }, "the Dashboard")
        },
        function() {
            tabsOf(a).showDashboardView("all")
            until(function() { return node("lead") && node("lead").kind === "ai" && drawn() === "lead>file" }, "all work, a path to the file alone")
        },
        // The view drawn in place: a dot for a path still to be drawn would find
        // none.
        function() { pause(1000) },
        function() {
            same([node("near").up, node("far").up].join(), "you,you", "the panes are the person's")
            // This Mac's Reduce Motion, which the page follows.
            reduced = inPage("return matchMedia('(prefers-reduced-motion: reduce)').matches ? 'yes' : 'no'") === "yes"
            // What the page animates, as it goes, kept for the steps to ask.
            inPage("window.seen = new Set(); (function look() { for (const an of document.getAnimations()) { const e = an.effect && an.effect.target; if (e && e.dataset && e.dataset.id) seen.add((e.tagName === 'path' ? 'path:' : 'card:') + e.dataset.id) }"
                   + " if (document.querySelector('.content:not([id])')) seen.add('ghost'); requestAnimationFrame(look) })(); return 1")
            watchFlows()
            write("handovers", { [s.near]: s.lead, [s.far]: s.lead })
            until(function() { return node("near").up === s.lead && node("far").up === s.lead }, "handed over: it hangs from the tool")
        },
        function() { until(function() { return drawn() === "lead>far,lead>file,lead>near" }, "a path to each") },
        function() {
            check(topOf(s.near) > topOf(s.lead), "the pane beside it under it, in its tab's tree")
            same(inPage("return [...document.querySelectorAll('#wires path:not(.use)')].filter(p => p.dataset.id === '" + s.far + "')[0].classList.contains('cross') ? 1 : 0"), "1", "the other tab's, a path across")
            dots("lead>far from its start,lead>near from its start", "the handover, from the tool")
        },
        function() {
            var seen = animated()
            if (reduced) same(seen, "", "Reduce Motion: drawn at once")
            else {
                check(seen.indexOf("card:" + s.near) < 0, "the card stays in its pane's place: " + seen)
                check(seen.indexOf("path:" + s.near) >= 0 && seen.indexOf("path:" + s.far) >= 0, "the paths come in")
                check(seen.indexOf("path:" + fileId) < 0, "not the file's, which was there")
            }
            // ---- nothing passes for a while
            pause(4000)
        },
        function() {
            same(flows(names()), "", "nothing passes: no dot")
            same([node("near").up, node("far").up].join(), [s.lead, s.lead].join(), "still the tool's")
            same(drawn(), "lead>far,lead>file,lead>near", "their paths, as they were")
            // ---- the details say whose it is
            click(card(s.near))
            until(function() { return inPage("return document.getElementById('dl').textContent").indexOf("Opened by" + node("lead").name) >= 0 }, "its details: the tool's")
        },
        // ---- the lines of the card picked
        function() { pause(400) },
        function() { same(lit(), "lead>near", "picked: its line stands out"); click(card(s.lead)); until(function() { return lit() === "lead>far,lead>file,lead>near" }, "the tool picked: those to all it holds") },
        function() { pause(400) },
        function() { if (pictures) probe.pictureOfDashboard(a, pictures + "/links-lit.png"); click(card(s.near)); until(function() { return lit() === "lead>near" }, "the first again: its own alone") },
        function() {
            // ---- the tool reads the other tab, as its owner
            write("reads", { [s.far]: 1 })
            dots("lead>far from its start", "its owner reads it")
        },
        function() {
            check(probe.readFile(dir + "/log").indexOf("TAB_READ_RESP") >= 0, "the read answered")
            // ---- the tool names the pane beside it
            write("names", { [s.near]: [s.lead, "Near"] })
            dots("lead>near from its start", "it names it")
        },
        function() {
            same(leaf("near").paneName, "Near", "named")
            // ---- the pane beside it names the other tab, which it does not hold
            write("names", { [s.near]: [s.lead, "Near"], [s.far]: [s.near, "Far"] })
            dots("link near>far from its start", "a pane acting on one it does not hold: a path of their own")
        },
        function() {
            same(lit(), "lead>near,near>far", "which stands out too, the pane being the one picked")
            // ---- the other tab's screen changes
            type(leaf("far"), "for i in $(seq 1 8); do echo tick $i; sleep 0.3; done\n")
            pause(4000)
        },
        function() {
            same(flows(names()), "", "its screen changing: no dot on the tool's path")
            // ---- taken back
            write("handovers", {})
            until(function() { return node("far").up === "you" && node("near").up === "you" }, "taken back: no one's")
        },
        function() { until(function() { return drawn() === "lead>file" && lit().indexOf("lead") < 0 }, "the file's path alone, none of the picked one's") },
        function() { pause(1500) },
        function() { same(flows(names()), "", "taken back: no dot") }
    ]
}
