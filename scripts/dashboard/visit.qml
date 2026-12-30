// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A tab's view in the Dashboard draws a pane of another tab that one of its
// panes acted on, or heard from (MSG_TAB_LINK), neither holding the other:
// under all of the tab, as a pane of another tab is drawn there, named by its
// tab, with the path of the two and a dot along it, coming in as the rest
// does, nothing above it moving. It fades with the path, as long as the link
// lasts, and goes with it, those beside it moving to their places; a link
// again keeps it. Each of the two tabs' views draws the other pane; a third's
// draws neither, and all the work draws both as ever. A click on it goes to
// its tab, its details open, with a button back to the tab it was clicked in,
// which a view chosen otherwise has not. Its tab closed, it goes. What it costs while it
// fades. cocoa only, with the stand-in for the daemon.
import QtQuick
DashboardDriver {
    id: t
    patience: 26000
    property var s: ({})
    property var ids: []
    property var told: ({})
    property int count: 0
    property bool reduced: false
    property double linkedThree: 0
    property var from: null
    property double since: 0
    property var at: null
    readonly property string dir: probe.env("MOVETAB_DIR")
    readonly property string pictures: probe.env("PICTURES")

    function link(from, to, kind) {
        told[String(++count)] = [from, to, kind]
        probe.run("cat > " + dir + "/links.part <<'XXX'\n" + JSON.stringify(told) + "\nXXX\nmv " + dir + "/links.part " + dir + "/links.json\n")
    }
    function names() { var r = {}; for (var k in s) r[s[k]] = k; return r }
    function named(list) { var n = names(); return list.split(",").filter(function(x) { return x }).map(function(x) { return x.split(">").map(function(id) { return n[id] || id }).join(">") }) }
    function view() { return tabsOf(a).dashboardView }
    function tabName(id) { return dash(a).model.tabs.filter(function(x) { return x.id === id })[0].name }
    function pill() { return inPage("const b = document.querySelector('#groups .back'); return b ? b.title : ''") }
    function crumbs() { return inPage("return [...document.querySelectorAll('#crumb button')].map(b => b.textContent).join()") }
    /// The panes of other tabs drawn for their links, in their order.
    function visitors() { return named(inPage("return [...document.querySelectorAll('#groups .n[data-away=visit]')].map(e => e.dataset.id).join()")).join() }
    /// The paths of links drawn: "from>to", sorted.
    function linkPaths() { return named(inPage("return [...document.querySelectorAll('#wires path.link')].map(p => p.dataset.from + '>' + p.dataset.to).join()")).sort().join() }
    /// How much of a pane drawn for its links shows, as it fades: 1 in full.
    function shows(name) {
        var f = inPage("const e = document.querySelector('#groups .n[data-away=visit][data-id=\"" + s[name] + "\"]'); return e ? getComputedStyle(e).filter : ''")
        var m = /opacity\(([\d.]+)\)/.exec(f)
        return m ? Number(m[1]) : f === "none" ? 1 : -1
    }
    /// Watches the cards and the paths as one view becomes another, frame by
    /// frame: the widest gap between a path's end and its card, and how far a
    /// card goes from the frame before.
    function watchMove() {
        inPage("const seen = window.moved = []; let was = {}, drawn = false; const start = performance.now();"
               + "const o = new MutationObserver(() => { drawn = true }); o.observe(document.getElementById('wires'), { subtree: true, attributes: true, attributeFilter: ['d'] });"
               + "const off = (p, r) => Math.hypot(Math.max(r.left - p.x, 0, p.x - r.right), Math.max(r.top - p.y, 0, p.y - r.bottom));"
               + "(function look() { setTimeout(() => { const now = performance.now(), at = {}, f = { t: now - start, drawn, gap: 0, step: 0 }; drawn = false;"
               + "for (const e of document.querySelectorAll('#groups .n')) at[e.dataset.id] = at[e.dataset.id] || e.getBoundingClientRect();"
               + "for (const p of document.querySelectorAll('#wires path.wire:not(.use)')) { const a = at[p.dataset.up || p.dataset.from], b = at[p.dataset.id || p.dataset.to]; if (!a || !b) continue;"
               + "const t = p.getScreenCTM(); f.gap = Math.max(f.gap, off(p.getPointAtLength(0).matrixTransform(t), a), off(p.getPointAtLength(p.getTotalLength()).matrixTransform(t), b)) }"
               + "for (const id in at) if (was[id]) f.step = Math.max(f.step, Math.hypot(at[id].left - was[id].left, at[id].top - was[id].top));"
               + "was = at; seen.push(f); if (now - start < 1300) requestAnimationFrame(look); else o.disconnect() }, 0) })(); return 1")
    }
    /// No path left its cards on the way, and no card was still far from its
    /// place as the move ended.
    function movedWell(what) {
        var f = JSON.parse(inPage("return JSON.stringify(window.moved)")), drawn = f.filter(function(x) { return x.drawn }), end = drawn.length ? drawn[drawn.length - 1].t : 0
        function most(list, key) { return Math.max.apply(null, [0].concat(list.map(function(x) { return x[key] }))) }
        var gap = most(drawn, "gap"), jump = most(f.filter(function(x) { return x.t > end - 130 }), "step")
        check(drawn.length > 5 && gap < 6 && jump < 6, what + ": the paths stay on their cards, and nothing jumps at the end (" + [drawn.length, Math.round(end), gap.toFixed(1), jump.toFixed(1)].join() + ")")
    }
    function rectOf(name) { return inPage("const r = " + card(s[name]) + ".getBoundingClientRect(); return [r.left, r.top].map(Math.round).join()") }
    /// What the page animated since asked last: "in:" a card coming in,
    /// "move:" one moving to its place, "fade:" one fading with its links.
    function animated() { return inPage("const r = [...window.seen].sort().join(); window.seen.clear(); return r").split(",").filter(function(x) { return x }).map(function(x) { return x.replace(/:.*/, "") + ":" + names()[x.replace(/^[^:]*:/, "")] }).join() }
    function dots(want, what) { ran(want, what, names(), reduced) }
    function start() { from = probe.useOfDashboard(a); since = Date.now(); pause(5000) }
    function took(what) {
        var now = probe.useOfDashboard(a), ms = (Date.now() - since) / 10, out = {}
        for (var k in now) out[k] = (now[k] - from[k]) / ms
        say(what + ": " + ["app", "page", "drawing"].map(function(k) { return k + " " + out[k].toFixed(2) + "%" }).join(", "))
        return out
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1400; a.height = 800; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a second tab") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "a third tab") },
        function() {
            s = { one: sid(leaves(a, 0)[0]), two: sid(leaves(a, 1)[0]), three: sid(leaves(a, 2)[0]) }
            ids = [tabsOf(a).tabIdAt(0), tabsOf(a).tabIdAt(1), tabsOf(a).tabIdAt(2)]
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown }, "the Dashboard")
        },
        function() {
            tabsOf(a).showDashboardView(ids[0])
            until(function() { return view() === ids[0] && inPage("return " + card(s.one) + " ? 1 : 0") === "1" }, "the first tab's view")
        },
        function() { pause(1000) },
        start,
        function() {
            took("a tab's view, at rest")
            reduced = inPage("return matchMedia('(prefers-reduced-motion: reduce)').matches ? 'yes' : 'no'") === "yes"
            at = rectOf("one")
            // ---- its pane writes to the third tab's
            link(s.one, s.three, 4)
            linkedThree = Date.now()
            until(function() { return visitors() === "three" }, "the third tab's pane, drawn under it")
        },
        function() { pause(1000) },
        start,
        function() {
            var r = took("a tab's view, a pane of another tab fading in it")
            check(r.page + r.drawing < 10, "not much")
            same(rectOf("one"), at, "nothing above it moved")
            same(inPage("const e = " + card(s.three) + "; return e.classList.contains('away') + ' ' + e.querySelector('.tabname').textContent"), "true in " + tabName(ids[2]), "drawn as a pane of another tab is, named by its tab")
            same(linkPaths(), "one>three", "the path of the two")
            same(inPage("return [...document.querySelectorAll('#wires path:not(.link, .use)')].filter(p => p.dataset.id === '" + s.three + "').length"), "0", "and no other path to it")
            var f = shows("three")
            if (reduced) same(f, 1, "Reduce Motion: not fading")
            else check(f > 0.4 && f < 0.85, "fading with the path: " + f)
            // What the page animates, and how much shows of what is drawn
            // for its links, from now on.
            inPage("window.seen = new Set(); window.fade = {}; (function look() { for (const e of document.querySelectorAll('#groups .n')) {"
                   + " for (const an of e.getAnimations()) { if (an instanceof CSSAnimation) continue; const kf = an.effect.getKeyframes();"
                   + "  seen.add((kf.some(f => 'filter' in f) ? 'fade' : kf.some(f => 'opacity' in f) ? 'in' : 'move') + ':' + e.dataset.id) }"
                   + " if (e.dataset.away === 'visit') fade[e.dataset.id] = getComputedStyle(e).filter }"
                   + " requestAnimationFrame(look) })(); return 1")
            watchFlows()
            // ---- the second tab's pane writes to it
            link(s.two, s.one, 4)
            until(function() { return visitors() === "three,two" }, "the second tab's pane beside the third's")
        },
        function() { pause(1200) },
        function() {
            var seen = animated()
            if (reduced) same(seen, "", "Reduce Motion: drawn at once")
            else {
                check(seen.indexOf("in:two") >= 0 && seen.indexOf("fade:two") >= 0, "it comes in, fading: " + seen)
                check(seen.indexOf("move:three") >= 0, "the one beside it moves to its place")
                check(!/:one\b/.test(seen), "not the tab's own pane")
            }
            same(rectOf("one"), at, "nothing above them moved")
            same(linkPaths(), "one>three,two>one", "a path to each")
            dots("link two>one from its start", "a dot from the one that wrote")
        },
        function() {
            // ---- the other two tabs' views, and all the work
            tabsOf(a).showDashboardView(ids[1])
            until(function() { return view() === ids[1] && visitors() === "one" && linkPaths() === "two>one" }, "the second tab's view: the first's pane, which it wrote to")
        },
        function() {
            check(shows("one") < 0.95 || reduced, "as faded as its link")
            tabsOf(a).showDashboardView(ids[2])
            until(function() { return view() === ids[2] && visitors() === "one" && linkPaths() === "one>three" }, "the third tab's view: the first's pane, which wrote to it")
        },
        function() {
            tabsOf(a).showDashboardView("all")
            until(function() { return view() === "all" && linkPaths() === "one>three,two>one" }, "all the work: both paths")
        },
        function() {
            same(visitors(), "", "no pane drawn for its links in all the work")
            tabsOf(a).showDashboardView(ids[0])
            until(function() { return view() === ids[0] && visitors() === "three,two" }, "the first tab's view again")
        },
        function() { pause(1000) },
        function() {
            animated()
            // ---- the third tab's pane's link over
            until(function() { return visitors() === "two" }, "its link over, the third tab's pane goes")
        },
        function() {
            var after = Date.now() - linkedThree
            check(after > 19000, "not before its time: " + after + " ms")
            var last = inPage("return window.fade['" + s.three + "']"), m = /opacity\(([\d.]+)\)/.exec(last)
            if (reduced) same(last, "none", "Reduce Motion: in full until it goes")
            else check(m && Number(m[1]) < 0.1, "faded out first: " + last)
            same(linkPaths(), "two>one", "its path with it")
            pause(1200)
        },
        function() {
            var seen = animated()
            if (reduced) same(seen, "", "Reduce Motion: at once")
            else {
                check(seen.indexOf("move:two") >= 0, "the one left moves to its place: " + seen)
                check(!/\bin:/.test(seen), "nothing comes in")
            }
            same(rectOf("one"), at, "nothing above it moved")
            // ---- written to again: kept
            link(s.one, s.two, 1)
            until(function() { return linkPaths() === "one>two" }, "a line typed in it from the first: its path, from the first")
        },
        function() {
            check(reduced || shows("two") > 0.85, "in full again, to fade from there: " + shows("two"))
            same(visitors(), "two", "drawn once")
            dots("link one>two from its start", "a dot from the first")
        },
        function() {
            // ---- a click on it: its tab, its details, and the way back
            same(crumbs(), "‹  All work", "no way back but to all the work")
            same(pill(), "Back to all tabs", "Back over the cards, to there")
            click(card(s.two))
            until(function() { return view() === ids[1] && tabsOf(a).currentIndex === 1 && inPage("return document.getElementById('drawer').classList.contains('open') ? document.getElementById('drawer').dataset.id : ''") === s.two }, "a click on it: its tab's view, in front, its details")
        },
        function() { pause(800) },
        function() {
            same(crumbs(), "‹  All work,‹" + tabName(ids[0]), "a button back to the first tab")
            same(pill(), "Back to " + tabName(ids[0]), "Back over the cards, to it too")
            if (pictures) probe.pictureOfDashboard(a, pictures + "/visit-back.png")
            click("document.querySelector('#groups .back')")
            until(function() { return view() === ids[0] && tabsOf(a).currentIndex === 0 && visitors() === "two" }, "a click on it: the first tab's view, in front")
        },
        function() { pause(800) },
        function() {
            same(crumbs(), "‹  All work", "that button gone")
            watchMove()
            click(card(s.two))
            until(function() { return view() === ids[1] && crumbs().indexOf(tabName(ids[0])) >= 0 }, "there again")
        },
        function() { pause(1600) },
        function() {
            movedWell("into another tab, its details opening")
        },
        // ---- the card it came from clicked there: back too, not a step on
        function() { click(card(s.one)); until(function() { return view() === ids[0] && tabsOf(a).currentIndex === 0 }, "the first's card clicked: its tab") },
        function() { pause(800) },
        function() {
            same(crumbs(), "‹  All work", "no button to the tab it left")
            same(pill(), "Back to all tabs", "nor Back to it")
            click("document.querySelector('#groups .back')")
            until(function() { return view() === "all" && pill() === "" }, "Back: all the work, with no Back")
        },
        function() { pause(800) },
        function() { tabsOf(a).showDashboardView(ids[1]); until(function() { return view() === ids[1] }, "the second tab again") },
        function() { pause(800) },
        function() {
            tabsOf(a).showDashboardView(ids[0])
            until(function() { return view() === ids[0] && visitors() === "two" && crumbs() === "‹  All work" }, "the first tab chosen in the app: no button back")
        },
        function() {
            // ---- its tab closed
            tabsOf(a).closeTab(1, true)
            until(function() { return a.tabCount === 2 && visitors() === "" && linkPaths() === "" }, "its tab closed: it goes, its path with it")
        },
        function() { same(view(), ids[0], "the first tab's view still") }
    ]
}
