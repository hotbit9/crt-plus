// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The Dashboard's menu, on a right click or a Control-click: the app's own,
// never WebKit's (Reload, AutoFill and the rest). Over a pane's card it has Go
// to This Pane, as the details' button says; chosen, the Dashboard closes
// there, that pane's tab in front and the pane focused: a terminal's card in a
// tab not in front, and a file's. A Control-click opens no details. Over the
// background, no menu. In the details, over text picked there, Copy, which
// copies it; in the prompt box, Cut and Copy while some of it is picked, and
// Paste. The Dashboard opens on the tab in front, a pane picked (front.qml):
// each time, All work is chosen first, so that the cards of both tabs are there
// and none is picked. The menus are kept from the Mac's screen (harness.mm,
// MOVETAB_MENUS), and the clipboard is the harness's own. With no daemon.
// cocoa only.
import QtQuick
DashboardDriver {
    id: t
    property string picked: ""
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
    function menuOpened() { return probe.menuShown().length > 0 }
    /// Nothing drawn on its way anywhere: the cards make room for the details
    /// as they open (dashboard.js setCovered), the >_ button with them, and a
    /// click meant for it would land on what is under where it was.
    function settled() {
        return inPage("return document.getAnimations().some(n => n.playState === 'running' && n.effect.target.closest"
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
        until(function() { return tabsOf(a).dashboardView === "all" && drawer() === "" && inPage("return " + card(leaves(a, 1)[1].fileView.fileId) + " ? 1 : 0") === "1" }, "all the work, every card, none picked")
    }
    function closedAt(row, leaf) {
        return !tabsOf(a).dashboardShown && !dash(a).visible && tabsOf(a).currentIndex === row && root(a, row).focusedLeaf() === leaf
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
            same(shown(), "Go to This Pane", "the app's: Go to This Pane alone")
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
            same(shown(), "Go to This Pane", "Go to This Pane there too")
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
            // ---- the background: no menu
            var at = JSON.parse(inPage("const r = document.getElementById('canvas').getBoundingClientRect(), x = r.left + 12, y = r.bottom - 12;"
                                       + "return JSON.stringify([x, y, document.elementFromPoint(x, y).closest('.n') ? 1 : 0])"))
            same(at[2], 0, "a point of the background, on no card")
            contextClickAt(at)
            pause(800)
        },
        function() {
            same(shown(), "", "a right click on the background: no menu at all")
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
        },
        function() {
            // ---- the prompt box: Cut, Copy, Paste
            click("document.getElementById('qbtn')")
            until(function() { return inPage("return document.activeElement === document.querySelector('#qp textarea') ? 1 : 0") === "1" }, "the prompt box")
        },
        function() {
            inPage("const t = document.querySelector('#qp textarea'); t.value = 'words to move'; t.dispatchEvent(new Event('input')); t.select()")
            contextClick("document.querySelector('#qp textarea')")
            until(menuOpened, "a right click in it: a menu")
        },
        function() {
            same(shown(), "Cut | Copy | Paste", "Cut, Copy and Paste")
            check(probe.chooseInMenu("Cut"), "Cut chosen")
            until(function() { return probe.clipboardText() === "words to move" && inPage("return document.querySelector('#qp textarea').value") === "" }, "cut")
        },
        function() {
            contextClick("document.querySelector('#qp textarea')")
            until(menuOpened, "a right click in it again")
        },
        function() {
            same(shown(), "Cut (off) | Copy (off) | Paste", "with nothing picked, Paste alone can be chosen")
            check(probe.chooseInMenu("Paste"), "Paste chosen")
            until(function() { return inPage("return document.querySelector('#qp textarea').value") === "words to move" }, "pasted")
        }
    ]
}
