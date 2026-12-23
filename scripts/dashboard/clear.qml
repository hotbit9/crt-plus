// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The details of a pane cover none of the Dashboard's cards for good: while
// they are open, what is drawn is laid out in what they leave of the canvas,
// which scrolls and drags far enough to bring every card clear of them, and
// the card picked is all in sight, the header's counts and buttons clear of
// them, its title shortened first; and nothing moves where nothing drawn is
// under them. A tab of one pane: its card, in sight of the details, stays
// where it is as they close and open again, in its tab and in all the work;
// a second pane, whose card would come under them, laid out with the first in
// what they leave. Then a tab of four panes, too wide for what the
// details leave, its last one focused: the Dashboard opens on that tab, the
// card at the far right picked and in sight at once; every card reached, by
// scrolling and by a drag; a card picked out of sight brought into it in a
// short pan; the details closed, the cards glide back with them, and make
// room again as a click opens them; all the work the same; a window made
// narrower, its title still a few of its characters, then narrower still,
// its title giving those up before a button goes under the details; then,
// the page with Reduce Motion, all of that at once. With no daemon. cocoa
// only.
//   PICTURES=<folder>   keeps the pages as they were drawn
import QtQuick
DashboardDriver {
    id: t
    readonly property string pictures: probe.env("PICTURES")
    property int was: 0
    function picture(name) { if (pictures) check(probe.pictureOfDashboard(a, pictures + "/" + name + ".png"), "a picture: " + name) }
    function idOf(i) { return leaves(a, 0)[i].terminal.dashboardId }
    function open() { return inPage("return document.getElementById('drawer').classList.contains('open') ? 1 : 0") === "1" }
    /// The pane whose details the page shows, "" for none.
    function shown() { return inPage("const d = document.getElementById('drawer'); return d.classList.contains('open') ? d.dataset.id : ''") }
    /// The canvas, where the details start (its right side while they are
    /// closed), its scroll, and each card, by its pane's id, as the window
    /// shows them.
    function geo() {
        return JSON.parse(inPage("const c = document.getElementById('canvas'), d = document.getElementById('drawer'), cr = c.getBoundingClientRect();"
            + "const cards = {}; for (const n of document.querySelectorAll('#groups .n')) { const r = n.getBoundingClientRect(); cards[n.dataset.id] = { l: r.left, r: r.right, t: r.top, b: r.bottom } }"
            + "return JSON.stringify({ left: cr.left, top: cr.top, right: cr.left + c.clientWidth, bottom: cr.top + c.clientHeight,"
            + " edge: d.classList.contains('open') ? d.getBoundingClientRect().left : cr.left + c.clientWidth, x: c.scrollLeft, most: c.scrollWidth - c.clientWidth, cards })"))
    }
    /// The header's back button, title, counts and buttons: those that reach
    /// past where the details start, how many rows the counts take, whether
    /// the title is shortened, how many of its characters it shows (`shows`,
    /// those before its "…" that fit in its width, `title`), and how far
    /// right the furthest reaches.
    function header() {
        return JSON.parse(inPage("const d = document.getElementById('drawer'), edge = d.classList.contains('open') ? d.getBoundingClientRect().left : innerWidth;"
            + " const items = [...document.querySelectorAll('#crumb>*, #counts .k, #reset, .zoom')], t = document.querySelector('#crumb>span');"
            + " const pen = document.createElement('canvas').getContext('2d'); pen.font = getComputedStyle(t).font;"
            + " const shortened = t.scrollWidth > t.clientWidth; let shows = 0;"
            + " while (shows < t.textContent.length && pen.measureText(t.textContent.slice(0, shows + 1) + (shortened ? '\u2026' : '')).width <= t.clientWidth) shows++;"
            + " return JSON.stringify({ under: items.filter(e => e.getBoundingClientRect().right > edge + .5).map(e => e.textContent.trim()).join(' | '),"
            + " rows: new Set([...document.querySelectorAll('#counts .k')].map(e => Math.round(e.getBoundingClientRect().top))).size,"
            + " shortened, shows, title: t.clientWidth, right: Math.max(...items.map(e => e.getBoundingClientRect().right)), edge })"))
    }
    /// Whether the card of `id` is all in sight, clear of the details.
    function inSight(g, id) { var c = g.cards[id]; return !!c && c.l >= g.left - .5 && c.r <= g.edge + .5 && c.t >= g.top - .5 && c.b <= g.bottom + .5 }
    function scrollTo(x) { inPage("document.getElementById('canvas').scrollLeft = " + x + "; return ''") }
    /// Every card brought clear of the details, at one end of the scroll or
    /// the other: "" when so, else the first that is not.
    function unreached() {
        var g = geo(), ids = Object.keys(g.cards), was = g.x
        scrollTo(0); var lo = geo()
        scrollTo(g.most); var hi = geo()
        scrollTo(was)
        for (var i = 0; i < ids.length; i++) {
            var id = ids[i]
            if (lo.cards[id].l < lo.left - .5 && hi.cards[id].l < hi.left - .5) return id + " left of the canvas"
            if (lo.cards[id].r > lo.edge + .5 && hi.cards[id].r > hi.edge + .5) return id + " under the details, at " + Math.round(hi.cards[id].r) + " / " + Math.round(hi.edge)
        }
        return ""
    }
    /// What `js` does, the canvas's scroll and the left of the card of `id`
    /// kept each frame for `ms` from just before it.
    function sampled(js, id, ms) {
        inPage("const c = document.getElementById('canvas'), t0 = performance.now(); window.seen = [];"
               + " const look = () => { const n = [...document.querySelectorAll('#groups .n')].find(e => e.dataset.id === '" + id + "');"
               + " window.seen.push([c.scrollLeft, n ? n.getBoundingClientRect().left : null]); if (performance.now() - t0 < " + ms + ") requestAnimationFrame(look); };"
               + " look(); " + js + "; return ''")
    }
    /// How the values kept went, the scroll's (0) or the card's (1): the
    /// first, the last, how many frames were strictly between the two, and
    /// the biggest step from one frame to the next, as a share of the way.
    function went(which) {
        var values = JSON.parse(inPage("return JSON.stringify(window.seen)")).map(function(s) { return s[which] })
        var a0 = values[0], z = values[values.length - 1], between = 0, step = 0
        for (var i = 0; i < values.length; i++) {
            if (Math.min(a0, z) + .5 < values[i] && values[i] < Math.max(a0, z) - .5) between++
            if (i) step = Math.max(step, Math.abs(values[i] - values[i - 1]))
        }
        return { from: a0, to: z, between: between, step: Math.abs(z - a0) > .5 ? Math.round(step / Math.abs(z - a0) * 100) / 100 : 0 }
    }
    /// What `js` does, the most any card, any tab's box or the canvas's scroll
    /// moves from where it was for `ms` from just before it, kept in
    /// window.moved: by what is drawn, not by which element draws it.
    function watchMoves(js, ms) {
        inPage("const c = document.getElementById('canvas'), t0 = performance.now(); window.moved = 0;"
               + " const at = () => { const o = { scroll: c.scrollLeft + ',' + c.scrollTop };"
               + " for (const e of document.querySelectorAll('#groups .n, #groups .group')) { const r = e.getBoundingClientRect(); o[(e.dataset.id || e.dataset.tab) + e.className] = [r.left, r.top] } return o };"
               + " const first = at(); const look = () => { const now = at(); for (const k in first) { if (k === 'scroll') { if (now.scroll !== first.scroll) window.moved = Math.max(window.moved, 999); continue }"
               + " if (now[k]) window.moved = Math.max(window.moved, Math.abs(now[k][0] - first[k][0]) + Math.abs(now[k][1] - first[k][1])) }"
               + " if (performance.now() - t0 < " + ms + ") requestAnimationFrame(look) }; look(); " + js + "; return ''")
    }
    function moved() { return Number(inPage("return window.moved")) }
    /// The one card of a pane's, and whether it is clear of the details.
    function alone() { var g = geo(); return inSight(g, idOf(0)) }
    /// Picked as the app picks a pane (Dashboard.pick).
    function pick(id) { dash(a).pick(id) }
    function closeDetails() { click("document.getElementById('dx')") }

    steps: [
        function() { a = app.windows[0]; a.width = 1000; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        // ---- one pane: its card in sight of the details, which move nothing
        function() {
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && dash(a).nativeOpacity === 1 && shown() === idOf(0) }, "the Dashboard, the pane picked")
        },
        function() { pause(500) },
        function() {
            check(alone(), "its card clear of the details")
            watchMoves("", 700)
            closeDetails()
            pause(900)
        },
        function() {
            same(shown(), "", "the details closed")
            same(moved(), 0, "in its tab, the details closing: nothing moved")
            watchMoves("", 700)
            click(card(idOf(0)))
            pause(900)
        },
        function() {
            same(shown(), idOf(0), "a click on its card: its details")
            same(moved(), 0, "in its tab, the details opening: nothing moved")
            check(alone(), "its card clear of them")
            closeDetails()
            until(function() { return shown() === "" }, "the details closed again")
        },
        function() {
            tabsOf(a).showDashboardView("all")
            until(function() { return tabsOf(a).dashboardView === "all" }, "all the work")
        },
        function() { pause(800) },
        function() {
            watchMoves("", 700)
            click(card(idOf(0)))
            pause(900)
        },
        function() {
            same(shown(), idOf(0), "all the work: a click on its card, its details")
            same(moved(), 0, "all the work, the details opening: nothing moved")
            check(alone(), "its card clear of them")
            watchMoves("", 700)
            closeDetails()
            pause(900)
        },
        function() {
            same(shown(), "", "the details closed")
            same(moved(), 0, "all the work, the details closing: nothing moved")
            tabsOf(a).showDashboardView(rows(a)[0])
            until(function() { return tabsOf(a).dashboardView === rows(a)[0] }, "its tab again")
        },
        function() { pause(800) },
        function() {
            click(card(idOf(0)))
            until(function() { return shown() === idOf(0) }, "its details")
        },
        function() {
            // ---- a card that comes where they are
            leaves(a, 0)[0].split(Qt.Horizontal)
            until(function() { return leaves(a, 0).length === 2 && ready(a, 0) && inPage("return " + card(idOf(1)) + " ? 1 : 0") === "1" }, "a second pane, its card")
        },
        function() { pause(1200) },
        function() {
            var g = geo()
            check(inSight(g, idOf(0)) && inSight(g, idOf(1)), "a second card come: both clear of the details: " + JSON.stringify(g.cards) + " / " + g.edge)
            same(shown(), idOf(0), "the first still picked")
            tabsOf(a).toggleDashboard()
            until(function() { return !dash(a).visible }, "the Dashboard closed")
        },
        function() { leaves(a, 0)[1].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 3 && ready(a, 0) }, "a third") },
        function() { leaves(a, 0)[2].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 4 && ready(a, 0) }, "a fourth") },
        function() {
            root(a, 0).focusPane(leaves(a, 0)[3])
            until(function() { return leaves(a, 0)[3].isFocused }, "the last one focused")
        },
        function() {
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && dash(a).nativeOpacity === 1 && shown() === idOf(3) }, "the Dashboard, the last pane picked")
        },
        function() { pause(500) },
        function() {
            same(inPage("return matchMedia('(prefers-reduced-motion: reduce)').matches ? 1 : 0"), "0", "the Mac's Reduce Motion off, for the moves to be seen")
            // ---- opened on the tab, the card at the far right picked
            same(tabsOf(a).dashboardView, rows(a)[0], "on the tab in front")
            var g = geo()
            check(inSight(g, idOf(3)), "the card picked, at the far right, all in sight: " + JSON.stringify(g.cards[idOf(3)]) + " / " + g.edge)
            check(g.most > 0, "the canvas scrolls, the cards wider than what the details leave: " + g.most)
            same(header().under, "", "the header's counts and buttons clear of the details")
            same(unreached(), "", "every card reached by scrolling")
            picture("tab-far-right-picked")
            // ---- a drag
            scrollTo(g.most)
            was = geo().x
            probe.dragDashboard(a, g.left + 20, g.bottom - 30, g.most + 60, 0)
            until(function() { return geo().x < was }, "the canvas dragged")
        },
        function() {
            same(geo().x, 0, "dragged as far as it goes")
            check(inSight(geo(), idOf(0)), "the first card in sight")
            check(!inSight(geo(), idOf(3)), "the last card out of sight there")
            same(shown(), idOf(3), "the last still picked")
            // ---- a card picked in sight: no pan; one out of sight: a short pan
            pick(idOf(0))
            until(function() { return shown() === idOf(0) }, "the first picked")
        },
        function() { pause(300) },
        function() {
            same(geo().x, 0, "the first in sight already: no pan")
            sampled("", idOf(3), 600); pick(idOf(3))
            pause(900)
        },
        function() {
            var w = went(0)
            check(w.to > w.from, "panned to the last: " + JSON.stringify(w))
            check(w.between >= 3, "in a short move, frames on the way: " + JSON.stringify(w))
            check(inSight(geo(), idOf(3)), "the last card all in sight")
            // ---- the details closed: the cards glide back with them
            sampled("", idOf(0), 700)
            closeDetails()
            pause(1000)
        },
        function() {
            var g = geo(), w = went(1)
            check(!open(), "the details closed")
            same(g.most, 0, "the cards fit the window again: no scroll")
            var h = header()
            check(h.under === "" && h.right > h.edge - 30, "the header's buttons back at the window's right side: " + JSON.stringify(h))
            check(Object.keys(g.cards).every(function(id) { return inSight(g, id) }), "every card in sight")
            check(Math.abs(w.to - w.from) > 20, "the first card back: " + JSON.stringify(w))
            check(w.between >= 3 && w.step < .6, "gliding, not a jump: " + JSON.stringify(w))
            picture("tab-closed")
            // ---- opened by a click: the cards make room with them
            sampled("", idOf(0), 700)
            click(cardOfPane(leaves(a, 0)[3]))
            pause(1000)
        },
        function() {
            var w = went(1)
            same(shown(), idOf(3), "picked by a click")
            check(Math.abs(w.to - w.from) > 20 && w.between >= 3 && w.step < .6, "the cards make room gliding: " + JSON.stringify(w))
            check(inSight(geo(), idOf(3)), "the card clicked all in sight")
            same(unreached(), "", "every card reached by scrolling")
            // ---- all the work
            tabsOf(a).showDashboardView("all")
            until(function() { return tabsOf(a).dashboardView === "all" && !open() }, "all the work, nothing picked")
        },
        function() { pause(1200) },
        function() {
            click(cardOfPane(leaves(a, 0)[3]))
            until(function() { return shown() === idOf(3) }, "the last card picked there")
        },
        function() { pause(800) },
        function() {
            var g = geo()
            check(inSight(g, idOf(3)), "all the work: the card picked all in sight: " + JSON.stringify(g.cards[idOf(3)]) + " / " + g.edge)
            same(unreached(), "", "all the work: every card reached by scrolling")
            same(header().under, "", "all the work: the header clear of the details")
            picture("all-work-picked")
            // ---- a window made narrower, the details open
            tabsOf(a).showDashboardView(rows(a)[0])
            until(function() { return tabsOf(a).dashboardView === rows(a)[0] }, "the tab again")
        },
        function() { pause(1200) },
        function() {
            pick(idOf(3))
            a.width = 820
            until(function() { return Math.abs(geo().right - geo().left - 820) < 40 && shown() === idOf(3) }, "the window narrower")
        },
        function() { pause(800) },
        function() {
            same(unreached(), "", "narrower: every card reached by scrolling")
            var h = header()
            same(h.under, "", "narrower: the header clear of the details, the title " + (h.shortened ? "shortened" : "whole") + ", the counts in " + h.rows + (h.rows === 1 ? " row" : " rows"))
            check(h.shows >= 4, "narrower: the title still a few of its characters and its \u2026: " + h.shows + " in " + h.title + " px")
            picture("narrow-header")
            pick(idOf(0))
            until(function() { return shown() === idOf(0) }, "the first picked")
        },
        function() { pause(500) },
        function() {
            check(inSight(geo(), idOf(0)), "narrower: the first card picked, all in sight")
            pick(idOf(3))
            until(function() { return shown() === idOf(3) }, "the last picked")
        },
        function() { pause(500) },
        function() {
            check(inSight(geo(), idOf(3)), "narrower: the card at the far right picked, all in sight")
            picture("narrow-far-right-picked")
            // ---- narrower still: the title's last characters given up before
            // a button goes under the details
            a.width = 760
            until(function() { return Math.abs(geo().right - geo().left - 760) < 40 }, "the window narrower still")
        },
        function() { pause(800) },
        function() {
            var h = header()
            same(h.under, "", "narrower still: the header clear of the details, the counts in " + h.rows + " rows, the title " + h.shows + " of its characters in " + h.title + " px")
            // ---- the page with Reduce Motion: loaded again so
            a.width = 1000
            probe.reduceMotionInDashboard(a)
            was = probe.dashboardProcess(a)
            check(probe.endDashboardProcess(a), "its page loaded again")
            until(function() { var now = probe.dashboardProcess(a); return now > 0 && now !== was && shown() === idOf(3) }, "loaded again, the last still picked")
        },
        function() { pause(800) },
        function() {
            same(inPage("return matchMedia('(prefers-reduced-motion: reduce)').matches ? 1 : 0"), "1", "with Reduce Motion")
            check(inSight(geo(), idOf(3)), "the card picked all in sight")
            scrollTo(0); pick(idOf(0))
            until(function() { return shown() === idOf(0) }, "the first picked")
        },
        function() { pause(300) },
        function() {
            check(!inSight(geo(), idOf(3)), "the last card out of sight")
            sampled("", idOf(3), 400); pick(idOf(3))
            pause(700)
        },
        function() {
            var w = went(0)
            check(w.to > w.from && w.between === 0, "with Reduce Motion, panned at once: " + JSON.stringify(w))
            check(inSight(geo(), idOf(3)), "the last card all in sight")
            sampled("", idOf(0), 500)
            closeDetails()
            pause(800)
        },
        function() {
            var w = went(1)
            check(!open(), "the details closed")
            check(Math.abs(w.to - w.from) > 20 && w.between === 0, "with Reduce Motion, the cards back at once: " + JSON.stringify(w))
            sampled("", idOf(0), 500)
            click(cardOfPane(leaves(a, 0)[3]))
            pause(800)
        },
        function() {
            var w = went(1)
            same(shown(), idOf(3), "picked by a click")
            check(Math.abs(w.to - w.from) > 20 && w.between === 0, "with Reduce Motion, the cards make room at once: " + JSON.stringify(w))
            check(inSight(geo(), idOf(3)), "the card clicked all in sight")
        }
    ]
}
