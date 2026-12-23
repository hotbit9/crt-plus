// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The Dashboard over a window's tabs: the window bar's button opens it in
// place of the tabs, lit; it shows every tab of every window with all its
// panes; a tab chosen in the tab bar or the sidebar meanwhile, the one in
// front too, is shown in it, and a pane's card in the sidebar opens its
// details; the sidebar's All work, its own ‹ All work and Esc go back; a
// tab's group chosen in it brings that tab to the front; Go to this pane
// closes it there; it is still with its window covered; a tab moved to
// another window stays in it; closed, the keyboard is back in the pane in
// front; and opened again it is on the tab in front, the pane focused there
// picked, whatever view and details it was left with, all the work a click
// away (front.qml has more of it). The Close button on the sidebar's All work closes it, as the
// window bar's button does, and is there only while it is open; its label
// whole beside it in the narrowest sidebar, in light and dark, as the
// window's color sets them, the Mac's appearance either. With no
// daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    property var b
    property var ids: []
    function crumb() { return inPage("return document.getElementById('crumb').textContent") }
    /// The tabs' groups, "name panes" each, the name without its folder.
    function groups() { return inPage("return [...document.querySelectorAll('#groups .group h3')].map(e => [...e.children].map(c => c.textContent).join(' ')).join(' | ')").replace(/ — [^|]* (\d+ panes?)/g, " $1") }
    function drawer() { return inPage("return document.getElementById('drawer').classList.contains('open') ? document.getElementById('dh').textContent : ''") }
    function esc() { probe.keyInDashboard(a, "\u001b", 53) }
    /// Whether the tabs are drawn: their StackLayout.
    function tabsDrawn(win) { return all(win.contentItem, function(i) { return i.pane !== undefined && i.isCurrent !== undefined && i.leaves === undefined }, true)[0].parent.visible }
    function sidebar(win) { return all(win.contentItem, function(i) { return i._selectPaneCard !== undefined }, true)[0] }
    /// The sidebar's All work, at the top of its list: its MouseArea.
    function allWork(win) {
        var list = all(sidebar(win), function(i) { return i.headerItem !== undefined && i.header !== undefined }, true)[0]
        return { header: list.headerItem, mouse: all(list.headerItem, function(i) { return i.containsMouse !== undefined }, true)[0] }
    }
    /// The Close button on the sidebar's All work, and All work's label.
    function closeButton(win) { return all(allWork(win).header, function(i) { return i.objectName === "dashboardClose" }, true)[0] }
    function allWorkLabel(win) { return all(allWork(win).header, function(i) { return i.elide !== undefined && String(i.text).indexOf("All work") >= 0 }, true)[0] }
    /// All work's label whole, clear of Close, and Close within the bar.
    function fits(win) {
        var c = closeButton(win), l = allWorkLabel(win), bar = c.parent
        return !l.truncated && l.x + l.implicitWidth <= c.x && c.x + c.width <= bar.width && c.y >= 0 && c.y + c.height <= bar.height
    }
    readonly property string pictures: probe.env("PICTURES")
    /// The sidebar as drawn, to "views-<name>.png" with PICTURES.
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/views-" + name + ".png"
        sidebar(a).grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    function view(win) { return tabsOf(win || a).dashboardView }
    /// The pane with the keyboard, as its index in tab `row`'s leaves; -1 for none.
    function keys(row) {
        var l = leaves(a, row)
        for (var i = a.activeFocusItem; i; i = i.parent)
            for (var n = 0; n < l.length; n++) if (i === l[n].terminal || i === l[n].panel) return n
        return -1
    }
    steps: [
        function() { a = app.windows[0]; a.width = 1300; a.height = 720; a.sidebarShown = true; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a second pane beside it") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a second tab") },
        function() {
            probe.run("printf 'notes' > \"$HOME/notes.md\"")
            leaves(a, 1)[0].split(Qt.Horizontal, { paneKind: "file", path: probe.run("printf %s \"$HOME\"") + "/notes.md", line: 1 })
            until(function() { return leaves(a, 1).length === 2 }, "a file pane in it")
        },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "a third tab") },
        function() {
            for (var i = 0; i < 3; i++) tabsOf(a).tabsModel.setProperty(i, "customTitle", "Tab " + i)
            ids = rows(a)
            check(!button(a).lit && !tabsOf(a).dashboardShown, "the button is not lit")
            same(allWork(a).header.height, 0, "the sidebar has no All work")
            tabsOf(a).currentIndex = 1
            button(a).clicked()
            until(function() { return dash(a) && dash(a).shown && dash(a).nativeOpacity === 1 && view(a) === ids[1] && crumb().indexOf("Tab 1") >= 0 }, "the Dashboard all in, on the tab in front")
        },
        function() {
            same(inPage("return document.querySelector('#groups .n.picked').dataset.id"), dash(a)._picked, "its pane focused picked")
            same(dash(a)._picked, leaves(a, 1)[1].fileView.fileId, "the file pane, focused as it opened")
            allWork(a).mouse.clicked(null)
            until(function() { return view(a) === "all" && groups().split(" | ").length === 3 }, "the sidebar's All work: the three tabs")
        },
        function() {
            check(button(a).lit, "the button is lit")
            check(!tabsDrawn(a), "the tabs are not drawn under it")
            var d = dash(a), r = d.mapToItem(null, 0, 0, d.width, d.height), tabs = root(a, 1)
            var under = tabs.mapToItem(null, 0, 0, tabs.width, tabs.height)
            check(Math.abs(r.x - under.x) < 2 && Math.abs(r.y - under.y) < 2 && Math.abs(r.width - under.width) < 2 && Math.abs(r.height - under.height) < 2,
                  "where the tabs are: " + [r.x, r.y, r.width, r.height] + " / " + [under.x, under.y, under.width, under.height])
            check(probe.nativeViews(a).some(function(v) {
                var m = /^(\S*WebView\S*) ([-\d.e]+),([-\d.e]+) ([-\d.e]+)x([-\d.e]+)$/.exec(v)
                return m && Math.abs(m[4] - r.width) < 2 && Math.abs(m[5] - r.height) < 2
            }), "its page is over it")
            same(crumb(), "All work", "all the work, a click away")
            same(groups(), "Tab 0 2 panes | Tab 1 2 panes | Tab 2 1 pane", "each tab with all its panes")
            same(dash(a).model.nodes.map(function(n) { return n.kind }).join(), "shell,shell,shell,editor,shell", "each pane as what it is")
            same(inPage("return [...document.querySelectorAll('#groups .n')].map(e => e.className.split(' ')[1]).join()"), "shell,shell,shell,editor,shell", "and drawn so")
            same(allWork(a).header.height > 0 && allWork(a).header.visible, true, "the sidebar's All work, at its top")
            // ---- a tab chosen in the tab bar
            tabsOf(a).selectTabFaded(2)
            until(function() { return view(a) === ids[2] && crumb().indexOf("Tab 2") >= 0 }, "the tab chosen, shown in it")
        },
        function() {
            same(tabsOf(a).currentIndex, 2, "and in front")
            same(inPage("return document.querySelectorAll('#groups .group.focus').length"), "1", "the tab alone")
            allWork(a).mouse.clicked(null)
            until(function() { return view(a) === "all" && crumb() === "All work" }, "the sidebar's All work")
        },
        function() {
            tabsOf(a).selectTabFaded(2)
            until(function() { return view(a) === ids[2] }, "the tab in front, chosen again: shown too")
        },
        function() {
            // ---- a pane's card in the sidebar
            var l = leaves(a, 0)[1]
            sidebar(a)._selectPaneCard(0, root(a, 0), l)
            until(function() { return view(a) === ids[0] && drawer() !== "" }, "its tab, and the pane's details")
        },
        function() {
            same(tabsOf(a).currentIndex, 0, "its tab in front")
            same(inPage("return document.querySelector('.n.picked').dataset.id"), leaves(a, 0)[1].terminal.dashboardId, "its card picked")
            esc()
            until(function() { return drawer() === "" }, "Esc closes the details")
        },
        function() {
            same(view(a), ids[0], "and only them")
            esc()
            until(function() { return view(a) === "all" && crumb() === "All work" }, "Esc again: all the work")
        },
        function() {
            // ---- a tab's group, then ‹ All work
            click("document.querySelectorAll('#groups .group h3')[1]")
            until(function() { return view(a) === ids[1] && tabsOf(a).currentIndex === 1 }, "a click on a tab's group: that tab, in front")
        },
        function() { pause(900) },
        function() {
            click("document.querySelector('#crumb button')")
            until(function() { return view(a) === "all" }, "‹ All work")
        },
        function() { pause(900) },
        function() {
            // ---- a pane's card, and Go to this pane
            click(card(leaves(a, 1)[1].fileView.fileId))
            until(function() { return drawer().indexOf("notes.md") >= 0 }, "a click on the file pane's card: its details")
        },
        function() {
            same(view(a), "all", "in the view it is in")
            click("document.getElementById('go')")
            until(function() { return !tabsOf(a).dashboardShown && !dash(a).visible && tabsOf(a).currentIndex === 1 }, "Go to this pane: closed, its tab in front")
        },
        function() {
            check(root(a, 1).focusedLeaf() === leaves(a, 1)[1], "the pane focused")
            check(tabsDrawn(a) && !dash(a).visible && !button(a).lit, "the tabs drawn again, the button not lit")
            same(allWork(a).header.height, 0, "no All work in the sidebar")
            tabsOf(a).currentIndex = 0
            root(a, 0).focusPane(leaves(a, 0)[0])
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a).shown && view(a) === ids[0] && crumb().indexOf("Tab 0") >= 0 && drawer() !== "" }, "opened again on the tab in front, not as it was left")
        },
        function() {
            same(inPage("return document.querySelector('#groups .n.picked').dataset.id"), leaves(a, 0)[0].terminal.dashboardId, "its pane focused picked")
            same(dash(a)._picked, leaves(a, 0)[0].terminal.dashboardId, "its details read")
            // ---- covered, and back
            probe.cover(a, true)
            until(function() { return !dash(a).shown }, "not in sight with its window covered")
        },
        function() {
            same(app.dashboardsShown, 0, "nothing read for it")
            check(tabsOf(a).dashboardShown, "still open")
            probe.cover(a, false)
            until(function() { return dash(a).shown && app.dashboardsShown === 1 }, "in sight again")
        },
        function() {
            // ---- a tab moved to a window of its own, not the one in front
            tabsOf(a).selectTabFaded(0)
            allWork(a).mouse.clicked(null)
            until(function() { return view(a) === "all" && crumb() === "All work" }, "all the work, the first tab in front")
        },
        function() {
            nativeAlert.taken()
            same(app.moveTab(a, ids[2], null, -1, null, true), "ok", "the third tab to a window of its own")
            b = app.windows[1]
            until(function() { return groups().indexOf("window 2") >= 0 }, "it, in the other window")
        },
        function() {
            same(groups(), "Tab 0 2 panes · window 1 | Tab 1 2 panes · window 1 | Tab 2 1 pane · window 2", "every window's tabs")
            check(!tabsOf(b).dashboardShown, "not open in the other window")
            same(view(a), "all", "still all the work")
            same(app.moveTab(b, ids[2], a, 2, null, true), "ok", "back, its window closes")
            b = null
            probe.activate(a)
            until(function() { return app.windows.length === 1 && groups().indexOf("window") < 0 }, "one window again")
        },
        function() {
            same(nativeAlert.taken().length, 0, "with no question")
            // ---- closed: the keyboard to the pane in front
            tabsOf(a).currentIndex = 0
            button(a).clicked()
            until(function() { return !tabsOf(a).dashboardShown && !dash(a).visible && keys(0) === 0 }, "closed, the keyboard in the pane in front")
        },
        function() {
            same(app.dashboardsShown, 0, "nothing read")
            until(function() { return inPage("return document.body.classList.contains('asleep')") === "1" }, "and its page asleep, once told it is out of sight")
        },
        function() {
            // ---- opened again on the tab in front, whatever it was left with
            button(a).clicked()
            until(function() { return dash(a).shown && view(a) === ids[0] && drawer() !== "" }, "opened again on the tab in front, not on all the work it was left on")
        },
        function() {
            sidebar(a)._selectPaneCard(1, root(a, 1), leaves(a, 1)[0])
            until(function() { return view(a) === ids[1] && drawer() !== "" }, "the second tab, a shell's details")
        },
        function() { pause(900) },
        function() {
            button(a).clicked()
            until(function() { return !tabsOf(a).dashboardShown && !dash(a).visible }, "closed")
        },
        function() {
            tabsOf(a).currentIndex = 0
            button(a).clicked()
            until(function() { return dash(a).shown && view(a) === ids[0] && crumb().indexOf("Tab 0") >= 0 && drawer() !== "" }, "opened again on the tab in front, not on the tab it was left on")
        },
        function() {
            var id = leaves(a, 0)[0].terminal.dashboardId
            same(inPage("return document.querySelector('#groups .n.picked').dataset.id"), id, "its pane focused picked")
            same(dash(a)._picked, id, "its details read")
            same(all(allWork(a).header, function(i) { return i.front !== undefined }, true)[0].front, false, "the sidebar's All work not lit")
            button(a).clicked()
            until(function() { return !dash(a).visible }, "closed")
        },
        function() {
            root(a, 1).closePane(leaves(a, 1)[0])
            until(function() { return leaves(a, 1).length === 1 }, "the pane closed meanwhile")
        },
        function() {
            tabsOf(a).currentIndex = 1
            button(a).clicked()
            until(function() { return dash(a).shown && view(a) === ids[1] && crumb().indexOf("Tab 1") >= 0 }, "opened on that tab, in front")
        },
        function() { pause(600) },
        function() {
            same(dash(a)._picked, leaves(a, 1)[0].fileView.fileId, "the pane left in it picked, its pane closed gone")
            same(inPage("return [...document.querySelectorAll('#groups .n:not(.you)')].map(e => e.dataset.id).join()"), leaves(a, 1)[0].fileView.fileId, "the pane left in it")
            tabsOf(a).selectTabFaded(2)
            until(function() { return view(a) === ids[2] }, "the third tab")
        },
        function() { pause(900) },
        function() {
            button(a).clicked()
            until(function() { return !dash(a).visible }, "closed")
        },
        function() {
            tabsOf(a).closeTab(2, true)
            until(function() { return a.tabCount === 2 }, "that tab closed meanwhile")
        },
        function() {
            button(a).clicked()
            until(function() { return dash(a).shown && view(a) === tabsOf(a).tabIdAt(tabsOf(a).currentIndex) && view(a) !== ids[2] }, "opened again: its tab gone, on the tab in front")
        },
        function() {
            allWork(a).mouse.clicked(null)
            until(function() { return view(a) === "all" && crumb() === "All work" && groups().split(" | ").length === 2 }, "all the work: two tabs")
        },
        function() {
            // Light whatever the Mac's appearance.
            tabsOf(a).palette.window = "#ececec"
            pause(300)
        },
        function() {
            // ---- the sidebar's Close
            var c = closeButton(a)
            check(!!c && c.visible && c.width > 0 && c.height > 0, "a Close button on the sidebar's All work")
            same(all(c, function(i) { return i.text !== undefined }, true)[0].text, "Close", "named Close")
            check(fits(a), "All work whole beside it")
            same(tabsOf(a).isDark, false, "in light")
            picture("close-light")
            a.sidebarWidth = 100
        },
        function() { pause(300) },
        function() {
            same(sidebar(a).width, sidebar(a).minimumWidth, "the narrowest sidebar")
            check(fits(a), "All work still whole beside it: " + allWorkLabel(a).implicitWidth + " to " + closeButton(a).x)
            // A picture is taken as the sidebar is next drawn: nothing
            // changes before it is.
            picture("close-narrow")
            pause(300)
        },
        function() {
            tabsOf(a).palette.window = "#1e1e1e"
            pause(300)
        },
        function() {
            same(tabsOf(a).isDark, true, "in dark")
            check(fits(a), "and whole in dark")
            picture("close-dark")
        },
        function() { pause(300) },
        function() {
            tabsOf(a).palette.window = "#ececec"
            a.sidebarWidth = 240
            // A tab's view first: a click that went to All work under it would
            // show all the work, not close.
            tabsOf(a).selectTabFaded(0)
            until(function() { return view(a) === ids[0] }, "a tab's view")
        },
        function() { pause(900) },
        function() {
            var c = closeButton(a), p = c.mapToItem(null, c.width / 2, c.height / 2)
            probe.clickInView(a, p.x, p.y, false, 0, 1)
            until(function() { return !tabsOf(a).dashboardShown && !dash(a).visible }, "a click on Close: closed")
        },
        function() {
            same(view(a), ids[0], "not All work's click")
            check(!button(a).lit && tabsDrawn(a), "the tabs drawn again, the window bar's button not lit")
            same(allWork(a).header.height + " " + closeButton(a).visible, "0 false", "no All work, no Close, while it is closed")
            until(function() { return keys(0) >= 0 }, "the keyboard back in the pane in front")
        },
        function() {
            button(a).clicked()
            until(function() { return dash(a).shown && closeButton(a).visible }, "opened again: Close again")
        },
        function() {
            // What VoiceOver's press does.
            closeButton(a).close()
            until(function() { return !tabsOf(a).dashboardShown && !dash(a).visible }, "Close pressed: closed")
        },
        function() {
            closeButton(a).close()
            same(tabsOf(a).dashboardShown, false, "and pressed while closed, not opened again")
        }
    ]
}
