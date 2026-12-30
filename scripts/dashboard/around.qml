// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Many tabs in all the work, two of them held by an AI tool of another, far
// from it: the lines between them go in the gaps between the groups, over no
// other tab's cards or group, and over no group's name (wrong()), clear of
// the groups' edges; so once a tab is moved, and in a narrower window. And how
// much waits unread in a pane, a number at its card's corner and in its name.
// The page given work of its own. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string pictures: probe.env("PICTURES")
    function node(id, tab, place, kind, up, more) { return Object.assign({ id: id, tab: tab, place: place, kind: kind, up: up, name: id, state: "quiet", session: kind === "ai" || kind === "shell" }, more) }
    function tab(id, nodes) { return { id: id, name: id + " tab, ~/Documents/work", win: 1, nodes: nodes } }
    readonly property var work: [
        tab("main", [node("mac", "main", [1, 2, 1, 2], "ai", "", { state: "working", badge: 3 }), node("ios", "main", [1, 2, 2, 3], "ai", "mac", { badge: 1 }), node("web", "main", [2, 3, 1, 2], "web", "mac"),
                     node("phone", "main", [2, 3, 2, 3], "sim", "mac"), node("store", "main", [3, 4, 1, 2], "ai", ""), node("server", "main", [3, 4, 2, 3], "shell", "")]),
        tab("vectrex", [node("v1", "vectrex", [1, 2, 1, 3], "shell", ""), node("v2", "vectrex", [2, 3, 1, 2], "web", ""), node("v3", "vectrex", [2, 3, 2, 3], "shell", "")]),
        tab("ideas", [node("i1", "ideas", [1, 2, 1, 2], "shell", ""), node("i2", "ideas", [1, 2, 2, 3], "shell", "")]),
        tab("arcade", [node("h1", "arcade", [1, 2, 1, 2], "shell", "")]),
        tab("rss", [node("r1", "rss", [1, 2, 1, 2], "shell", ""), node("r2", "rss", [1, 2, 2, 3], "shell", ""), node("spare", "rss", [2, 3, 1, 3], "sim", "mac")]),
        tab("a600", [node("a1", "a600", [1, 2, 1, 2], "shell", ""), node("a2", "a600", [1, 2, 2, 3], "shell", "")]),
        tab("update", [node("u1", "update", [1, 2, 1, 2], "shell", "")]),
        tab("hello", [node("f1", "hello", [1, 2, 1, 2], "shell", "")]),
        tab("moon", [node("m1", "moon", [1, 2, 1, 4], "shell", ""), node("m2", "moon", [2, 3, 1, 2], "shell", ""), node("m3", "moon", [2, 3, 2, 3], "shell", ""), node("m4", "moon", [2, 3, 3, 4], "web", "")]),
        tab("pictures", [node("p1", "pictures", [1, 2, 1, 2], "shell", ""), node("p2", "pictures", [2, 3, 1, 2], "sim", "")]),
        tab("sound", [node("s1", "sound", [1, 2, 1, 2], "shell", "mac"), node("s2", "sound", [2, 3, 1, 2], "web", "mac")]),
        tab("last", [node("l1", "last", [1, 2, 1, 2], "shell", "")])
    ]
    function tellPage(message) { inPage("window.dashboard(" + JSON.stringify(message) + "); return ''") }
    function picture(name) { if (pictures) probe.pictureOfDashboard(a, pictures + "/around-" + name + ".png") }
    /// The lines that run along a group's edge, closer than 14 to it, for more than a corner's way.
    function hugging() {
        return inPage("const k = document.getElementById('content'), b = k.getBoundingClientRect(), z = b.width / k.offsetWidth, out = [];"
            + "const groups = [...document.querySelectorAll('#groups .group[data-tab]')].map(g => { const r = g.getBoundingClientRect(); return { id: g.dataset.tab, l: (r.left - b.left) / z, r: (r.right - b.left) / z, t: (r.top - b.top) / z, b: (r.bottom - b.top) / z }; });"
            + "for (const p of document.querySelectorAll('#wires path')) { const n = p.getTotalLength(), along = {}; let q = p.getPointAtLength(0);"
            + "for (let d = 2; d <= n; d += 2) { const u = p.getPointAtLength(d), down = Math.abs(u.x - q.x) < .1, across = Math.abs(u.y - q.y) < .1; q = u;"
            + "for (const g of groups) if (down && u.y > g.t && u.y < g.b && Math.min(Math.abs(u.x - g.l), Math.abs(u.x - g.r)) < 14 || across && u.x > g.l && u.x < g.r && Math.min(Math.abs(u.y - g.t), Math.abs(u.y - g.b)) < 14) along[g.id] = (along[g.id] || 0) + 2; }"
            + "for (const id in along) if (along[id] > 20) out.push(p.dataset.id + ' along ' + id + ' for ' + along[id]); } return out.join('; ')")
    }
    function badges() { return inPage("return [...document.querySelectorAll('#groups .badge')].map(b => b.closest('.n').dataset.id + ' ' + b.textContent).join()") }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 860; probe.activate(a); until(function() { return ready(a, 0) }, "the shell") },
        function() { tabsOf(a).toggleDashboard(); until(function() { return dash(a) && dash(a).shown && dash(a).model.nodes && dash(a).model.nodes.length === 1 && dash(a).model.nodes[0].state === "quiet" }, "the Dashboard, its one shell quiet") },
        function() { pause(700) },
        function() {
            tellPage({ model: { tabs: work.map(function(w) { return { id: w.id, name: w.name, win: 1 } }), nodes: [].concat.apply([], work.map(function(w) { return w.nodes })) } })
            tellPage({ view: "all" })
            pause(1500)
        },
        function() {
            same(inPage("return [...document.querySelectorAll('#wires path')].map(p => p.dataset.id).filter(i => ['spare', 's1', 's2'].includes(i)).sort().join()"), "s1,s2,spare", "lines to the tabs held")
            same(wrong(), "", "around every other tab, and the names")
            same(hugging(), "", "along no group's edge")
            same(badges(), "mac 3,ios 1", "what waits unread")
            check(inPage("return " + card("mac") + ".getAttribute('aria-label')").indexOf("3 unread") > 0, "and said")
            picture("wide")
            click("document.getElementById('zfit')")
            pause(700)
        },
        function() {
            same(wrong(), "", "all of it in the window: the same")
            picture("fit")
            var at = middleOf("document.querySelector('#groups .group[data-tab=arcade] h3')")
            probe.dragDashboard(a, at[0], at[1], 0, 60)
            pause(900)
        },
        function() {
            same(wrong() + hugging(), "", "a tab moved: the same")
            a.width = 1000
            pause(1500)
        },
        function() { same(wrong() + hugging(), "", "in a narrower window"); picture("narrow") }
    ]
}
