// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The Dashboard opens on the tab in front: that tab's view, the pane focused
// there picked, its details shown and read, the sidebar's All work not lit;
// not on the view and the pane it was left with. So with the second of two
// panes of a tab focused, then with another tab in front, and again after
// All work was chosen and the Dashboard closed: All work is a click away, and
// is not kept for the next opening. With no pane of the tab in front one the
// Dashboard shows, it opens on all the work. With no daemon. cocoa only.
//
// No pane can be one the Dashboard does not show: a terminal, a page, a file
// and a device each make their id as they are made. A tab whose root pane
// is going stands in for it (SplitPane._alive false), for that step alone.
import QtQuick
DashboardDriver {
    id: t
    property var ids: []
    function crumb() { return inPage("return document.getElementById('crumb').textContent") }
    function drawer() { return inPage("return document.getElementById('drawer').classList.contains('open') ? document.getElementById('dh').textContent : ''") }
    function pickedCard() { return inPage("const e = document.querySelector('#groups .n.picked'); return e ? e.dataset.id : ''") }
    function sidebar(win) { return all(win.contentItem, function(i) { return i._selectPaneCard !== undefined }, true)[0] }
    function allWork(win) {
        var list = all(sidebar(win), function(i) { return i.headerItem !== undefined && i.header !== undefined }, true)[0]
        return { header: list.headerItem, mouse: all(list.headerItem, function(i) { return i.containsMouse !== undefined }, true)[0] }
    }
    function allWorkLit() { return all(allWork(a).header, function(i) { return i.front !== undefined }, true)[0].front }
    function view() { return tabsOf(a).dashboardView }
    function idOf(leaf) { return leaf.terminal.dashboardId }
    /// Opened on tab `row`, its pane `leaf` picked, as the page and the app
    /// show it.
    function openedOn(row, leaf) {
        return dash(a).shown && dash(a).nativeOpacity === 1 && view() === ids[row] && crumb().indexOf("Tab " + row) >= 0
               && pickedCard() === idOf(leaf) && dash(a)._picked === idOf(leaf) && drawer() !== ""
    }
    function close() {
        button(a).clicked()
        until(function() { return !tabsOf(a).dashboardShown && !dash(a).visible }, "closed")
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1300; a.height = 720; a.sidebarShown = true; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a second tab") },
        function() { leaves(a, 1)[0].split(Qt.Horizontal); until(function() { return leaves(a, 1).length === 2 && ready(a, 1) }, "two panes in it") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "a third tab") },
        function() {
            for (var i = 0; i < 3; i++) tabsOf(a).tabsModel.setProperty(i, "customTitle", "Tab " + i)
            ids = rows(a)
            // ---- the second tab in front, its second pane focused
            tabsOf(a).currentIndex = 1
            root(a, 1).focusPane(leaves(a, 1)[1])
            until(function() { return leaves(a, 1)[1].isFocused && !leaves(a, 1)[0].isFocused }, "the second tab's second pane focused")
        },
        function() {
            button(a).clicked()
            until(function() { return openedOn(1, leaves(a, 1)[1]) }, "opened on the second tab, its focused pane picked, its details shown")
        },
        function() {
            same(allWorkLit(), false, "the sidebar's All work not lit")
            same(tabsOf(a).currentIndex, 1, "the tab still in front")
            close()
        },
        function() {
            // ---- the third tab in front
            tabsOf(a).currentIndex = 2
            until(function() { return leaves(a, 2)[0].isFocused }, "the third tab in front, its pane focused")
        },
        function() {
            button(a).clicked()
            until(function() { return openedOn(2, leaves(a, 2)[0]) }, "opened on the third tab, its pane picked")
        },
        function() {
            // ---- All work chosen: a click away, and not kept for the next opening
            // The view the page eases out as another comes in is a picture
            // of it put over the page (dashboard.js snapshot): counted.
            inPage("window.layers = 0; new MutationObserver(ms => { for (const m of ms) for (const n of m.addedNodes)"
                   + " if (n.nodeType === 1 && n.style.pointerEvents === 'none' && n.style.overflow === 'hidden') window.layers++ })"
                   + ".observe(document.body, { childList: true }); return 1")
            allWork(a).mouse.clicked(null)
            until(function() { return view() === "all" && crumb() === "All work" }, "the sidebar's All work")
        },
        function() {
            until(function() { return inPage("return window.layers") === "1" }, "the tab's view eased out as All work came in, counted")
        },
        function() { pause(400) },
        function() { close() },
        function() {
            inPage("window.layers = 0; return 1")
            button(a).clicked()
            until(function() { return openedOn(2, leaves(a, 2)[0]) }, "opened again on the tab in front, not on all the work")
        },
        function() {
            same(inPage("return window.layers"), "0", "drawn so at once, all the work not eased out")
            pause(10)
        },
        function() {
            close()
        },
        function() {
            // ---- the first pane of the second tab focused
            tabsOf(a).currentIndex = 1
            root(a, 1).focusPane(leaves(a, 1)[0])
            until(function() { return leaves(a, 1)[0].isFocused }, "the second tab's first pane focused")
        },
        function() {
            button(a).clicked()
            until(function() { return openedOn(1, leaves(a, 1)[0]) }, "opened on the second tab, its first pane picked")
        },
        function() {
            same(inPage("return document.querySelectorAll('#groups .n.picked').length"), "1", "one card picked, of those drawn (not of a picture of the view easing out)")
            close()
        },
        function() {
            // ---- no pane of the tab in front one the Dashboard shows
            root(a, 1)._alive = false
            button(a).clicked()
            until(function() { return dash(a).shown && dash(a).nativeOpacity === 1 && view() === "all" && crumb() === "All work" && drawer() === "" }, "opened on all the work, the details it was left with gone")
        },
        function() {
            same(drawer() + "|" + dash(a)._picked + "|" + pickedCard(), "||", "no pane picked")
            same(allWorkLit(), true, "the sidebar's All work lit")
            close()
        },
        function() { root(a, 1)._alive = true }
    ]
}
