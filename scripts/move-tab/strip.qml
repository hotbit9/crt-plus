// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A tab dragged by its button in the tab strip: along the strip, out to the
// desktop, into another window's strip, onto the title bar of a window with one
// tab, over another window's content, and called off by Escape, by a tab added
// meanwhile and by its window closing.
import QtQuick
Driver {
    id: t
    property var a; property var b; property var c; property var n
    property string was; property string went
    function buttons(win) { return all(win.contentItem, function(i) { return i._slideOver !== undefined && i.checked !== undefined }) }
    function mid(win, row) { var b = buttons(win)[row]; return b.mapToItem(null, b.width / 2, b.height / 2) }
    function slots(win) {
        return all(win.contentItem.parent, function(i) { return i._slot !== undefined && i.after !== undefined && i.visible && i.opacity > 0 })
    }
    // Presses tab `row` of `win` and moves the pointer to each of `points` on the screen.
    property var held: null
    function grab(win, row) { var p = mid(win, row); held = win; probe.activate(win); probe.mouse(win, 0, p.x, p.y) }
    function to(x, y) { probe.mouse(held, 1, x - held.x, y - held.y) }
    function let_(x, y) { probe.mouse(held, 2, x - held.x, y - held.y) }
    function on(win, row, fraction) { var b = buttons(win)[row]; var p = b.mapToItem(null, b.width * fraction, b.height / 2); return Qt.point(win.x + p.x, win.y + p.y) }
    function focusOf(win) { var i = win.activeFocusItem; return i ? String(i).replace(/_QML.*|\(.*/, "") : "nothing" }

    steps: [
        function() { a = app.windows[0]; until(function() { return leaves(a, 0).length === 1 && pid(leaves(a, 0)[0]) > 0 }, "a") },
        function() {
            a.x = 10; a.y = 40; a.width = 700; a.height = 400
            tabsOf(a).addTab(); tabsOf(a).addTab()
            app.createWindow(""); app.createWindow("")
            until(function() { return app.windows.length === 3 && a.tabCount === 3 && pid(leaves(a, 2)[0]) > 0 && pid(leaves(app.windows[2], 0)[0]) > 0 }, "three windows")
        },
        function() {
            b = app.windows[1]; c = app.windows[2]
            b.x = 800; b.y = 40; b.width = 700; b.height = 400
            c.x = 10; c.y = 500; c.width = 700; c.height = 400
            tabsOf(b).addTab()
            until(function() { return b.tabCount === 2 && pid(leaves(b, 1)[0]) > 0 }, "b's second")
        },
        function() { pause(400) },
        function() {
            was = rows(a).join()
            // Along the strip.
            grab(a, 0)
            var p = on(a, 0, 0.5)
            to(p.x + 30, p.y)
            check(tabsOf(a)._dragActive && !app.tabCarry.visible, "dragged along the strip, no pill on the screen")
            var q = on(a, 2, 0.8)
            to(q.x, q.y)
            check(!app.tabCarry.visible, "nor further on")
            let_(q.x, q.y)
            var r = was.split(",")
            same(rows(a).join(), [r[1], r[2], r[0]].join(), "dropped after the last")
            pause(400)
        },
        function() {
            // Down into its own content: as along the strip.
            was = rows(a).join()
            grab(a, 1)
            var p = on(a, 1, 0.5)
            to(p.x + 12, p.y); to(p.x + 12, p.y + 200)
            check(tabsOf(a)._dragActive && !app.tabCarry.visible, "over its own content it is still the strip's")
            let_(p.x + 12, p.y + 200)
            check(!tabsOf(a)._dragActive, "done")
            pause(300)
        },
        function() {
            // Out to the desktop.
            was = rows(a).join()
            went = rows(a)[0]
            t.pidThen = pid(leaves(a, 0)[0])
            grab(a, 0)
            var p = on(a, 0, 0.5)
            to(p.x, p.y - 20)
            check(!tabsOf(a)._dragActive, "straight up, inside the window, is no drag")
            to(p.x, a.y - 20)
            check(app.tabCarry.visible && tabsOf(a)._dragActive, "out at the top, carried")
            same(app.tabCarry.title, tabsOf(a)._dragTabTitle, "its title on the pill")
            to(745, 470)
            check(app.tabCarry.visible && app.tabCarry._lands && !app.tabCarry.target, "over the desktop, to a window of its own")
            same([app.tabCarry.x + app.tabCarry.width / 2, app.tabCarry.y + app.tabCarry.height / 2].join(), "745,470", "under the pointer")
            same(rows(a).join(), was, "nothing moved yet")
            let_(745, 470)
            check(!app.tabCarry.visible && !tabsOf(a)._dragActive, "let go: no pill")
            until(function() { return app.windows.length === 4 }, "a window of its own")
        },
        function() {
            n = app.windows[3]
            same(rows(n).join(), went, "with that tab")
            same(pid(leaves(n, 0)[0]), t.pidThen, "its shell runs on")
            same(a.tabCount, 2, "gone from the first")
            var room = windowChrome.screenRoomAt(Qt.point(745, 470))
            check(n.x >= room.x && n.y >= room.y && n.x + n.width <= room.x + room.width && n.y + n.height <= room.y + room.height, "its window whole on the display")
            // Into b's strip, before its second tab.
            n.x = 800; n.y = 500; n.width = 600; n.height = 350
            pause(300)
        },
        function() {
            was = rows(b).join(); went = rows(a)[1]
            grab(a, 1)
            var p = on(b, 1, 0.1)
            to(a.x + 400, a.y - 5); to(p.x, p.y)
            same(app.tabCarry.slot, 1, "between b's two tabs")
            check(app.tabCarry.target === b, "b is under it")
            var m = slots(b)
            same(m.length, 1, "one mark")
            same(slots(a).length + slots(c).length, 0, "in b alone")
            let_(p.x, p.y)
            until(function() { return b.tabCount === 3 }, "in b")
        },
        function() {
            var r = was.split(",")
            same(rows(b).join(), [r[0], went, r[1]].join(), "where it was marked")
            same(tabsOf(b).currentIndex, 1, "and in front")
            same(slots(b).length, 0, "no mark left")
            // Onto the title bar of c, with one tab: to the left of it.
            pause(300)
        },
        function() {
            was = rows(c).join(); went = rows(b)[2]
            grab(b, 2)
            to(b.x + 300, b.y - 5); to(c.x + 200, c.y + 10)
            same(app.tabCarry.slot, 0, "on the left half of c's title bar")
            same(slots(c).length, 1, "marked")
            to(c.x + 500, c.y + 10)
            same(app.tabCarry.slot, 1, "on the right half")
            same(slots(c).length, 1, "marked")
            to(c.x + 200, c.y + 10); let_(c.x + 200, c.y + 10)
            until(function() { return c.tabCount === 2 }, "in c")
        },
        function() {
            same(rows(c).join(), [went, was].join(), "before its tab")
            pause(300)
        },
        function() {
            // Over another window's content: nowhere.
            t.all4 = app.windows.map(function(w) { return rows(w).join("+") }).join()
            grab(b, 0)
            to(b.x + 300, b.y - 5); to(c.x + 200, c.y + 250)
            check(app.tabCarry.visible && !app.tabCarry._lands, "over c's content it goes nowhere")
            let_(c.x + 200, c.y + 250)
            check(!app.tabCarry.visible, "let go: no pill")
            pause(300)
        },
        function() {
            same(app.windows.map(function(w) { return rows(w).join("+") }).join(), t.all4, "and nothing moved")
            // Escape, carried.
            grab(b, 0)
            to(b.x + 300, b.y - 5); var p = on(c, 1, 0.2); to(p.x, p.y)
            same(app.tabCarry.slot, 1, "over c's strip")
            pause(100)
        },
        function() {
            probe.key(b, Qt.Key_Escape)
            check(!app.tabCarry.visible && !tabsOf(b)._dragActive, "Escape calls it off")
            same(slots(c).length, 0, "no mark")
            var p = on(c, 1, 0.2)
            to(p.x, p.y); check(!app.tabCarry.visible, "moved on: still off"); let_(p.x, p.y)
            pause(400)
        },
        function() {
            same(app.windows.map(function(w) { return rows(w).join("+") }).join(), t.all4, "nothing moved")
            check(root(b, tabsOf(b).currentIndex).focusedLeaf().terminal === null || /Terminal/.test(focusOf(b)), "the keyboard is the terminal's again: " + focusOf(b))
            // Escape, inside the strip, on a tab not in front.
            tabsOf(b).currentIndex = 0
            pause(300)
        },
        function() {
            grab(b, 1)
            var p = on(b, 0, 0.2)
            to(p.x + 100, p.y); to(p.x, p.y)
            check(tabsOf(b)._dragActive, "dragged along the strip")
            pause(300)
        },
        function() {
            probe.key(b, Qt.Key_Escape)
            check(!tabsOf(b)._dragActive, "Escape calls it off")
            var p = on(b, 0, 0.2)
            let_(p.x, p.y)
            pause(300)
        },
        function() {
            same(app.windows.map(function(w) { return rows(w).join("+") }).join(), t.all4, "nothing moved")
            // A tab added in its window meanwhile.
            grab(b, 0)
            to(b.x + 300, b.y - 5); to(745, 470)
            check(app.tabCarry.visible, "carried")
            tabsOf(b).addTab()
            check(!app.tabCarry.visible && !tabsOf(b)._dragActive, "a tab added in its window calls it off")
            let_(745, 470)
            until(function() { return b.tabCount === 3 && pid(leaves(b, 2)[0]) > 0 }, "that tab")
        },
        function() {
            same(app.windows.length, 4, "no window made")
            // The window under it closes.
            grab(b, 0)
            var p = on(c, 1, 0.2)
            to(b.x + 300, b.y - 5); to(p.x, p.y)
            check(app.tabCarry.target === c, "over c")
            app.closeWindow(c)
            pause(300)
        },
        function() {
            check(!app.tabCarry.target, "c is gone from it")
            let_(100, 560)
            pause(300)
        },
        function() {
            // Its own window closes.
            var w = app.windows[app.windows.length - 1]
            tabsOf(w).addTab()
            t.last = w
            until(function() { return w.tabCount === 2 && pid(leaves(w, 1)[0]) > 0 }, "a second tab")
        },
        function() { until(function() { return buttons(t.last)[0].width > 100 }, "its strip laid out") },
        function() {
            grab(t.last, 0)
            to(t.last.x + 300, t.last.y - 5)
            check(app.tabCarry.visible, "carried")
            app.closeWindow(t.last)
            until(function() { return !app.tabCarry.visible }, "its window closed: no pill left")
        }
    ]
    property var last: null
    property int pidThen: 0
    property string all4: ""
}
