// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A tab dragged by its card in the tab sidebar: up and down its list, out to the
// desktop, into another window's sidebar, onto a title bar, from a tab strip into
// a sidebar, and called off by Escape.
import QtQuick
Driver {
    id: t
    property var a; property var b; property var c; property var n
    property string was; property string went; property string all4
    property var held: null
    function cards(win) { return all(win.contentItem, function(i) { return i.moveItem !== undefined && i._movable !== undefined && i.moveItem }).sort(function(x, y) { return x.moveItem.tabIndex - y.moveItem.tabIndex }) }
    function buttons(win) { return all(win.contentItem, function(i) { return i._slideOver !== undefined && i.checked !== undefined }) }
    function on(win, item, fx, fy) { var p = item.mapToItem(null, item.width * fx, item.height * fy); return Qt.point(win.x + p.x, win.y + p.y) }
    function marks(win) { return all(win.contentItem.parent, function(i) { return i._slot !== undefined && i.after !== undefined && i.visible && i.opacity > 0 }) }
    function grab(win, item) { var p = on(win, item, 0, 0.5); held = win; probe.activate(win); probe.mouse(win, 0, p.x + 6 - win.x, p.y - win.y) }
    function to(x, y) { probe.mouse(held, 1, x - held.x, y - held.y) }
    function let_(x, y) { probe.mouse(held, 2, x - held.x, y - held.y) }
    function everything() { return app.windows.map(function(w) { return rows(w).join("+") }).join() }
    function ready(win, count) { return win.tabCount === count && pid(leaves(win, count - 1)[0]) > 0 }

    steps: [
        function() { a = app.windows[0]; until(function() { return ready(a, 1) }, "a") },
        function() { a.x = 10; a.y = 40; a.width = 800; a.height = 500; a.sidebarShown = true; until(function() { return cards(a).length === 1 && cards(a)[0].width > 50 }, "its card") },
        function() {
            check(!cards(a)[0]._movable, "the only card of the only window stays")
            app.createWindow("")
            until(function() { return app.windows.length === 2 && ready(app.windows[1], 1) }, "b")
        },
        function() {
            b = app.windows[1]; b.x = 900; b.y = 40; b.width = 800; b.height = 500; b.sidebarShown = true
            check(cards(a)[0]._movable, "with another window it goes there")
            tabsOf(a).addTab()
            until(function() { return ready(a, 2) }, "a's second")
        },
        function() { tabsOf(a).addTab(); until(function() { return ready(a, 3) && cards(a).length === 3 && cards(b).length === 1 }, "a's third") },
        function() { tabsOf(b).addTab(); until(function() { return ready(b, 2) && cards(b).length === 2 }, "b's second") },
        function() { pause(400) },
        function() {
            // Up and down its own list, as before.
            was = rows(a).join()
            grab(a, cards(a)[0])
            var p = on(a, cards(a)[0], 0.5, 0.5), q = on(a, cards(a)[2], 0.5, 0.9)
            to(p.x, p.y + 20); to(q.x, q.y)
            var r = was.split(",")
            check(!app.tabCarry.visible && cards(a)[0].moveItem.opacity === 1, "down the list, no pill")
            let_(q.x, q.y)
            same(rows(a).join(), [r[1], r[2], r[0]].join(), "dropped last")
            pause(400)
        },
        function() {
            // Out of the sidebar into its window's content, and back: still its own.
            was = rows(a).join()
            grab(a, cards(a)[0])
            to(a.x + 600, a.y + 200)
            check(!app.tabCarry.visible, "over its own content it is the list's")
            // Out to the desktop.
            to(a.x + 400, a.y + 620)
            check(app.tabCarry.visible && app.tabCarry._lands, "over the desktop it is carried")
            same(cards(a)[0].moveItem.opacity, 0.4, "its card is dimmed")
            same(cards(a)[0].moveItem._follow, 0, "in its place")
            to(a.x + 20, a.y + 200)
            check(!app.tabCarry.visible && cards(a)[0].moveItem.opacity === 1, "back, it is the list's again")
            to(a.x + 400, a.y + 620)
            went = rows(a)[0]
            let_(a.x + 400, a.y + 620)
            until(function() { return app.windows.length === 3 }, "a window of its own")
        },
        function() {
            c = app.windows[2]
            same(rows(c).join(), went, "with that tab")
            c.sidebarShown = false
            c.x = 900; c.y = 600; c.width = 600; c.height = 350
            pause(400)
        },
        function() {
            same(a.tabCount, 2, "two left")
            check(cards(a).length === 2 && cards(a)[0].moveItem.opacity === 1, "their cards as before")
            // Into b's sidebar, between its two.
            was = rows(b).join(); went = rows(a)[1]
            grab(a, cards(a)[1])
            var p = on(b, cards(b)[1], 0.5, 0.2)
            to(a.x + 600, a.y + 620); to(p.x, p.y)
            same(app.tabCarry.slot, 1, "between b's two cards")
            var m = marks(b)
            // In the sidebar and in the tab strip, where that is shown.
            check(m.length >= 1, "marked: " + m.map(function(i) { var q = i.mapToItem(null, 0, 0); return q.x + "," + q.y + " " + i.width + "x" + i.height }).join(" and "))
            var l = on(b, cards(b)[1], 0.5, 0.95)
            to(l.x, l.y); same(app.tabCarry.slot, 2, "after the last")
            var f = on(b, cards(b)[0], 0.5, 0.2)
            to(f.x, f.y); same(app.tabCarry.slot, 0, "before the first")
            to(p.x, p.y)
            let_(p.x, p.y)
            until(function() { return b.tabCount === 3 }, "in b")
        },
        function() {
            var r = was.split(",")
            same(rows(b).join(), [r[0], went, r[1]].join(), "where it was marked")
            same(marks(b).length, 0, "no mark left")
            pause(400)
        },
        function() {
            same(cards(b).length, 3, "its card is there")
            same(cards(b)[1].moveItem.tabUuid, went, "in its place")
            all4 = everything()
            // As a click on it brings a window to the front, before the press.
            probe.activate(b)
            pause(100)
        },
        function() {
            // Escape, carried.
            grab(b, cards(b)[0])
            to(b.x + 400, b.y + 520)
            check(app.tabCarry.visible, "carried")
            probe.key(b, Qt.Key_Escape)
            check(!app.tabCarry.visible && cards(b)[0].moveItem.opacity === 1, "Escape calls it off")
            let_(b.x + 400, b.y + 520)
            pause(300)
        },
        function() {
            same(everything(), all4, "nothing moved")
            check(/Terminal/.test(String(b.activeFocusItem)), "the keyboard is the terminal's again")
            // A's only card on the desktop: nowhere.
            same(a.tabCount, 1, "a has one tab left")
            grab(a, cards(a)[0])
            to(a.x + 400, a.y + 620)
            check(app.tabCarry.visible && !app.tabCarry._lands, "a window's only tab goes nowhere on the desktop")
            let_(a.x + 400, a.y + 620)
            pause(300)
        },
        function() {
            same(everything(), all4, "nothing moved")
            // Onto c's title bar: a closes.
            went = rows(a)[0]; was = rows(c).join()
            t.pidThen = pid(leaves(a, 0)[0])
            grab(a, cards(a)[0])
            to(a.x + 400, a.y + 620); to(c.x + 400, c.y + 8)
            same(app.tabCarry.slot, 1, "on the right half of c's title bar")
            let_(c.x + 400, c.y + 8)
            until(function() { return app.windows.length === 2 && c.tabCount === 2 }, "in c, and a closed")
        },
        function() {
            same(rows(c).join(), [was, went].join(), "after its tab")
            check(probe.alive(t.pidThen), "its shell runs on")
            // From c's strip into b's sidebar, last.
            pause(400)
        },
        function() {
            went = rows(c)[0]; was = rows(b).join()
            var p = on(c, buttons(c)[0], 0.5, 0.5)
            held = c; probe.activate(c); probe.mouse(c, 0, p.x - c.x, p.y - c.y)
            var l = on(b, cards(b)[2], 0.5, 1)
            to(p.x, c.y - 10); to(l.x, l.y + 60)
            same(app.tabCarry.slot, 3, "under b's last card")
            let_(l.x, l.y + 60)
            until(function() { return b.tabCount === 4 }, "in b")
        },
        function() { same(rows(b).join(), was + "," + went, "last"); same(c.tabCount, 1, "c keeps one") }
    ]
    property int pidThen: 0
}
