// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The Dashboard's menu, on a right click or a Control-click: the app's own,
// never WebKit's (Reload, AutoFill and the rest). Over a pane's card it has Go
// to This Pane, as the details' button says; chosen, the Dashboard closes
// there, that pane's tab in front and the pane focused: a terminal's card in a
// tab not in front, and a file's. Rename Pane… names the pane, and a tab's only
// one with its tab, its card saying so, the Dashboard staying; no name given,
// nothing changes. Close Pane… asks first: Cancel keeps the
// pane, Close closes it, wherever in its tab it has gone meanwhile, its tab
// with it when it is the only one there, the Dashboard staying. A Control-click
// opens no details. Over the background, New Tab, or in a tab's group or view
// New Pane, put where PaneSpot.js says, the Dashboard staying, and Close Tab…,
// which asks first and closes the tab with all of its panes. In the details,
// over text picked there, Copy, which copies it. The Dashboard opens on the tab
// in front, a pane picked (front.qml): each time, All work is chosen first, so
// that the cards of both tabs are there and none is picked. The menus are kept
// from the Mac's screen (harness.mm, MOVETAB_MENUS), and the clipboard is the
// harness's own. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    property string picked: ""
    property string doomed: ""
    property var asked: []
    property bool traded: false
    function tradePlaces() {
        var l = leaves(a, 1)
        traded = root(a, 1).swapLeaves(l[0], l[1], true)
    }
    function drawer() { return inPage("return document.getElementById('drawer').classList.contains('open') ? document.getElementById('dh').textContent : ''") }
    function shown() { return probe.menuShown().join(" | ") }
    /// The person's right click, or Control-click, in the middle of what
    /// `selector` finds; the menu it opens comes a moment after.
    function contextClick(selector, control) {
        contextClickAt(middleOf(selector), control)
    }
    function contextClickAt(at, control) {
        probe.forgetMenu()
        probe.contextClickDashboard(a, at[0], at[1], !!control)
    }
    /// A point of the group of tab `row`, on none of its cards.
    function inGroup(row) {
        return JSON.parse(inPage("const r = document.querySelector('.group[data-tab=\"" + tabsOf(a).tabIdAt(row) + "\"]').getBoundingClientRect(), x = r.left + 6, y = r.bottom - 6;"
                                 + "return JSON.stringify([x, y])"))
    }
    /// The name on card `id`.
    function nameOn(id) { return inPage("return " + card(id) + ".querySelector('.t').textContent") }
    function menuOpened() { return probe.menuShown().length > 0 }
    /// Nothing drawn on its way anywhere: the cards make room for the details
    /// as those come in from the side (dashboard.js setCovered), and a click
    /// meant for their text would land beside it.
    function settled() {
        return inPage("return document.getAnimations().some(n => n.playState === 'running' && n.animationName !== 'fresh' && n.effect.target.closest"
                      + " && n.effect.target.closest('#content, #drawer') && n.effect.target.tagName !== 'circle') ? 0 : 1") === "1"
    }
    /// The Dashboard shown again over window a, with the first tab in front.
    function openAgain() {
        tabsOf(a).currentIndex = 0
        root(a, 0).focusPane(leaves(a, 0)[0])
        tabsOf(a).toggleDashboard()
        until(function() { return dash(a).shown && dash(a).nativeOpacity === 1 }, "the Dashboard again")
    }
    /// All work chosen, as the sidebar's All work does: every card there, and
    /// no details.
    function allWork() {
        tabsOf(a).showDashboardView("all")
        until(function() { return tabsOf(a).dashboardView === "all" && drawer() === "" && inPage("return " + cardOfPane(leaves(a, 1)[leaves(a, 1).length - 1]) + " ? 1 : 0") === "1" }, "all the work, every card, none picked")
    }
    function closedAt(row, leaf) {
        return !tabsOf(a).dashboardShown && !dash(a).visible && tabsOf(a).currentIndex === row && root(a, row).focusedLeaf() === leaf
    }
    /// Whether this pane's card is the one picked, and stands out as new.
    function standsOut(leaf) {
        return inPage("return [...document.querySelectorAll('.n.picked.fresh')].map(e => e.dataset.id).join()") === leaf.terminal.dashboardId
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1200; a.height = 700; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a second pane beside it") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a second tab") },
        function() {
            probe.run("printf 'notes' > \"$HOME/notes.md\"")
            leaves(a, 1)[0].split(Qt.Horizontal, { paneKind: "file", path: probe.run("printf %s \"$HOME\"") + "/notes.md", line: 1 })
            until(function() { return leaves(a, 1).length === 2 }, "a file pane in it")
        },
        function() {
            tabsOf(a).currentIndex = 0
            root(a, 0).focusPane(leaves(a, 0)[0])
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && dash(a).nativeOpacity === 1 }, "the Dashboard")
        },
        function() { allWork() },
        function() {
            // ---- a terminal's card in a tab not in front: right click
            contextClick(card(leaves(a, 1)[0].terminal.dashboardId))
            until(menuOpened, "a right click on a terminal's card: a menu")
        },
        function() {
            same(shown(), "Go to This Pane | Rename Pane… | - | Close Pane…", "the app's: Go to This Pane, Rename Pane and Close Pane")
            same(drawer(), "", "no details opened")
            check(probe.chooseInMenu("Go to This Pane"), "chosen")
            until(function() { return closedAt(1, leaves(a, 1)[0]) }, "the Dashboard closed, the pane's tab in front, the pane focused")
        },
        function() { openAgain() },
        function() { allWork() },
        function() {
            // ---- a file's card: Control-click
            contextClick(card(leaves(a, 1)[1].fileView.fileId), true)
            until(menuOpened, "a Control-click on a file's card: a menu")
        },
        function() {
            same(shown(), "Go to This Pane | Rename Pane… | - | Close Pane…", "the same there")
            pause(300)
        },
        function() {
            same(drawer(), "", "no details opened by the Control-click")
            check(probe.chooseInMenu("Go to This Pane"), "chosen")
            until(function() { return closedAt(1, leaves(a, 1)[1]) }, "the file's pane focused, in its tab")
        },
        function() { openAgain() },
        function() { allWork() },
        function() {
            // ---- Rename Pane…, of the file's card, and of a shell's in a split
            nativeAlert.taken()
            nativeAlert.answerWith(true, 1, "My notes")
            contextClick(card(leaves(a, 1)[1].fileView.fileId))
            until(menuOpened, "a right click on the file's card")
        },
        function() {
            check(probe.chooseInMenu("Rename Pane…"), "Rename Pane chosen")
            until(function() { return nameOn(leaves(a, 1)[1].fileView.fileId) === "My notes" }, "its card with the new name")
        },
        function() {
            same(nativeAlert.taken().join(), "Rename selected Pane", "asked for, once")
            check(leaves(a, 1)[1].paneName === "My notes" && tabsOf(a).tabsModel.get(1).customTitle === "", "the pane's, not its tab's")
            check(tabsOf(a).dashboardShown, "the Dashboard stays")
            nativeAlert.answerWith(true, 1, "")
            contextClick(cardOfPane(leaves(a, 0)[1]))
            until(menuOpened, "a right click on a shell's card")
        },
        function() {
            check(probe.chooseInMenu("Rename Pane…"), "chosen")
            asked = []
            until(function() { asked = asked.concat(nativeAlert.taken()); return asked.length > 0 }, "asked for a name")
        },
        function() { pause(600) },
        function() {
            same(leaves(a, 0)[1].paneName, "", "none given: as it was")
            leaves(a, 1)[1].paneName = ""
            asked = []
            pause(700)
        },
        function() {
            // ---- Close Pane…, of the file's card: asked first
            nativeAlert.taken()
            nativeAlert.answerWith(false, 1, "")
            doomed = leaves(a, 1)[1].fileView.fileId
            contextClick(card(doomed))
            until(menuOpened, "a right click on the file's card")
        },
        function() {
            check(probe.chooseInMenu("Close Pane…"), "Close Pane chosen")
            until(function() { asked = asked.concat(nativeAlert.taken()); return asked.length > 0 }, "a question")
        },
        function() { pause(600) },
        function() {
            same(asked.join(), "Close “notes.md”?", "naming it, once")
            check(leaves(a, 1).length === 2 && inPage("return " + card(doomed) + " ? 1 : 0") === "1", "Cancel: the pane stays")
            // the two panes trade places while the question is open
            nativeAlert.answerWith(true, 1, "")
            nativeAlert.asking.connect(tradePlaces)
            contextClick(card(doomed))
            until(menuOpened, "once more")
        },
        function() {
            check(probe.chooseInMenu("Close Pane…"), "chosen")
            until(function() { return leaves(a, 1).length === 1 && inPage("return " + card(doomed) + " ? 1 : 0") === "0" }, "Close: the pane gone, its card too")
        },
        function() {
            nativeAlert.asking.disconnect(tradePlaces)
            check(traded && !!leaves(a, 1)[0].terminal, "the file's, though the two traded places meanwhile")
            check(tabsOf(a).dashboardShown && a.tabCount === 2, "the Dashboard stays, and the tab")
            tabsOf(a).addTab()
            until(function() { return a.tabCount === 3 && ready(a, 2) && inPage("return " + cardOfPane(leaves(a, 2)[0]) + " ? 1 : 0") === "1" }, "a tab with one shell")
        },
        function() { pause(800) },
        function() {
            contextClick(cardOfPane(leaves(a, 2)[0]))
            until(menuOpened, "a right click on its card")
        },
        function() {
            nativeAlert.answerWith(true, 1, "Logs")
            check(probe.chooseInMenu("Rename Pane…"), "Rename Pane chosen on a tab's only pane")
            until(function() { return nameOn(leaves(a, 2)[0].terminal.dashboardId) === "Logs" }, "its card with the new name")
        },
        function() {
            same(tabsOf(a).tabsModel.get(2).customTitle + "/" + leaves(a, 2)[0].paneName, "Logs/", "its tab's, which it shows")
            contextClick(cardOfPane(leaves(a, 2)[0]))
            until(menuOpened, "its menu once more")
        },
        function() {
            check(probe.chooseInMenu("Close Pane…"), "chosen")
            until(function() { return a.tabCount === 2 && inPage("return document.querySelectorAll('#groups .group[data-tab]').length") === "2" }, "the only pane of a tab: the tab closed")
        },
        function() { check(tabsOf(a).dashboardShown, "the Dashboard stays"); pause(800) },
        function() {
            // ---- outside the groups, over all the work: New Tab
            var at = JSON.parse(inPage("const r = document.getElementById('canvas').getBoundingClientRect(), x = r.left + 12, y = r.bottom - 12;"
                                       + "return JSON.stringify([x, y, document.elementFromPoint(x, y).closest('.group') ? 1 : 0])"))
            same(at[2], 0, "a point of the background, in no group")
            contextClickAt(at)
            until(menuOpened, "a right click there: a menu")
        },
        function() {
            same(shown(), "New Tab", "New Tab alone")
            check(probe.chooseInMenu("New Tab"), "chosen")
            until(function() { return a.tabCount === 3 && ready(a, 2) && inPage("return document.querySelectorAll('#groups .group[data-tab]').length") === "3" }, "a third tab, its group there")
        },
        function() {
            check(tabsOf(a).dashboardShown && tabsOf(a).dashboardView === "all", "the Dashboard stays, on all the work")
            until(function() { return standsOut(leaves(a, 2)[0]) }, "its card picked, standing out")
        },
        function() { pause(1500) },
        function() {
            check(standsOut(leaves(a, 2)[0]), "and still")
            contextClickAt(inGroup(2))
            until(menuOpened, "a right click in its group, on no card: a menu")
        },
        function() {
            same(shown(), "New Pane | - | Close Tab…", "New Pane and Close Tab")
            check(probe.chooseInMenu("New Pane"), "chosen")
            until(function() { return leaves(a, 2).length === 2 && ready(a, 2) && inPage("return " + cardOfPane(leaves(a, 2)[1]) + " ? 1 : 0") === "1" }, "a second pane, its card there")
        },
        function() { pause(800) },
        function() {
            same(root(a, 2).splitOrientation, Qt.Horizontal, "beside the first, the window being wide")
            check(tabsOf(a).dashboardShown && tabsOf(a).dashboardView === "all", "the Dashboard stays")
            until(function() { return standsOut(leaves(a, 2)[1]) }, "the new pane's card picked, standing out")
        },
        function() {
            same(inPage("return document.querySelectorAll('.n .newpill').length"), "2", "New on it and on the new tab's, neither opened yet")
            click(card(leaves(a, 2)[1].terminal.dashboardId))
            until(function() { return !standsOut(leaves(a, 2)[1]) }, "clicked: it stands out no more")
        },
        function() {
            same(inPage("return document.querySelectorAll('.n .newpill').length"), "2", "and is New still: its details are not the pane")
        },
        function() {
            contextClickAt(inGroup(2))
            until(menuOpened, "once more")
        },
        function() {
            check(probe.chooseInMenu("New Pane"), "chosen")
            until(function() { return leaves(a, 2).length === 3 && ready(a, 2) }, "a third pane")
        },
        function() { pause(800) },
        function() {
            var third = leaves(a, 2).filter(function(l) { return l.parentSplitPane !== root(a, 2) })
            check(third.length === 2 && third[0].parentSplitPane.splitOrientation === Qt.Vertical, "under one of the two: a grid, no third column")
            // ---- in the view of a tab: a pane in that one
            tabsOf(a).showDashboardView(tabsOf(a).tabIdAt(0))
            until(function() { return inPage("return document.querySelectorAll('#groups .group.focus').length") === "1" }, "the first tab's view")
        },
        function() { pause(800) },
        function() {
            contextClickAt(JSON.parse(inPage("const r = document.getElementById('canvas').getBoundingClientRect(); return JSON.stringify([r.left + 12, r.bottom - 12])")))
            until(menuOpened, "a right click on its background")
        },
        function() {
            same(shown(), "New Pane | - | Close Tab…", "the same there")
            check(probe.chooseInMenu("New Pane"), "chosen")
            until(function() { return leaves(a, 0).length === 3 && ready(a, 0) }, "a third pane in that tab")
        },
        function() { allWork() },
        function() { pause(800) },
        function() {
            // ---- Close Tab…, of the last tab's group: asked first
            nativeAlert.taken()
            asked = []
            nativeAlert.answerWith(false, 1, "")
            contextClickAt(inGroup(2))
            until(menuOpened, "a right click in the third tab's group")
        },
        function() {
            check(probe.chooseInMenu("Close Tab…"), "Close Tab chosen")
            until(function() { asked = asked.concat(nativeAlert.taken()); return asked.length > 0 }, "a question")
        },
        function() { pause(600) },
        function() {
            check(asked.length === 1 && /^Close “.+”\?$/.test(asked[0]), "naming the tab, once: " + asked.join())
            same(a.tabCount + " " + leaves(a, 2).length, "3 3", "Cancel: the tab stays, with its panes")
            nativeAlert.answerWith(true, 1, "")
            contextClickAt(inGroup(2))
            until(menuOpened, "once more")
        },
        function() {
            check(probe.chooseInMenu("Close Tab…"), "chosen")
            until(function() { return a.tabCount === 2 && inPage("return document.querySelectorAll('#groups .group[data-tab]').length") === "2" }, "Close: the tab gone, its group too")
        },
        function() { check(tabsOf(a).dashboardShown && leaves(a, 0).length === 3, "the Dashboard stays, and the other tabs' panes"); pause(800) },
        function() {
            // ---- the details: Copy over text picked there
            click(card(leaves(a, 0)[0].terminal.dashboardId))
            until(function() { return drawer() !== "" && settled() }, "a click on a shell's card: its details, the cards still again")
        },
        function() {
            picked = inPage("const h = document.getElementById('dh'), r = document.createRange(); r.selectNodeContents(h);"
                            + "const s = getSelection(); s.removeAllRanges(); s.addRange(r); return s.toString()")
            check(picked.trim() !== "", "its name picked in the details: " + picked)
            contextClickAt(JSON.parse(inPage("const q = getSelection().getRangeAt(0).getClientRects()[0]; return JSON.stringify([q.x + q.width / 2, q.y + q.height / 2])")))
            until(menuOpened, "a right click on it: a menu")
        },
        function() {
            same(shown(), "Copy", "Copy alone")
            check(probe.chooseInMenu("Copy"), "chosen")
            until(function() { return probe.clipboardText().replace(/\s+/g, " ").trim() === picked.replace(/\s+/g, " ").trim() }, "copied")
        }
    ]
}
