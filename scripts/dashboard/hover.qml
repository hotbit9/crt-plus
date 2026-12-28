// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The pointer over a card of the Dashboard: the card is marked and has its
// round button, the picked one keeping its own, and one click on that button
// picks the card and opens the Dashboard's window on it. The same while that
// window has the keyboard, when WebKit tells the page nothing of the pointer
// (DashboardView::nativePointer), but not through the window. With
// no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    property var one: null
    property var two: null
    readonly property string pictures: probe.env("PICTURES")
    function idOf(leaf) { return leaf.terminal.dashboardId }
    function over(js) { var p = middleOf(js); probe.hoverDashboard(a, p[0], p[1]) }
    /// The cards marked, those with a button, and the one picked.
    function state() {
        var said = inPage("const of = s => [...document.querySelectorAll(s)].map(e => e.dataset.id).sort().join(), p = document.querySelector('.n.picked');"
                          + "return [of('.n.hover'), of('.qbtn'), p ? p.dataset.id : ''].join('|')")
        return said.split(idOf(one)).join("one").split(idOf(two)).join("two").split("|").map(function(l) { return l.split(",").sort().join() }).join("|")
    }
    function button(leaf) { return "[...document.querySelectorAll('.qbtn')].find(b => b.dataset.id === '" + idOf(leaf) + "')" }
    function win() { return app.dashboardPanel }
    /// The window clear of the cards.
    function aside() { win().x = a.x + 20; win().y = a.y + a.height - 120 }

    steps: [
        function() { a = app.windows[0]; a.width = 1200; a.height = 700; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it") },
        function() {
            one = leaves(a, 0)[0]; two = leaves(a, 0)[1]
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && inPage("return " + cardOfPane(one) + " && " + cardOfPane(two) + " ? 1 : 0") === "1" }, "the Dashboard")
        },
        function() { tabsOf(a).showDashboardView("all"); pause(1000) },
        function() { over("document.getElementById('crumb')"); pause(300) },
        function() { same(state(), "||", "over no card: nothing"); over(cardOfPane(one)); until(function() { return state() === "one|one|" }, "over a card: it is marked, with its button") },
        function() { over(button(one)); pause(300) },
        function() {
            same(state(), "one|one|", "on the button too")
            if (pictures) probe.pictureOfDashboard(a, pictures + "/hover.png")
            click(button(one))
            until(function() { return win() && win().visible && win().terminal === one.terminal }, "a click on the button: the window on that pane")
        },
        function() { pause(900) },
        function() { same(state().split("|").slice(1).join("|"), "one|one", "and its card picked"); aside(); probe.activate(win()); pause(400) },
        function() {
            check(!a.active && win().active, "the window has the keyboard")
            over(cardOfPane(two))
            until(function() { return state() === "two|one,two|one" }, "over the other card: marked, with its button")
        },
        function() { pause(500) },
        function() {
            if (pictures) probe.pictureOfDashboard(a, pictures + "/hover-behind.png")
            var p = middleOf(button(two))
            probe.clickDashboardBehind(a, p[0], p[1])
            until(function() { return win().terminal === two.terminal && state().split("|")[2] === "two" }, "one click there: that card picked, the window on it")
        },
        function() { pause(900) },
        function() { same(state().split("|")[1], "two", "one button"); aside(); probe.activate(win()); pause(400) },
        function() { over(cardOfPane(one)); until(function() { return state() === "one|one,two|two" }, "the first again") },
        function() {
            var h = probe.pageAt(a, win().x + 60, win().y + 60)
            probe.hoverDashboard(a, h.x, h.y)
            until(function() { return state() === "|two|two" }, "the pointer on the window: no card")
        }
    ]
}
