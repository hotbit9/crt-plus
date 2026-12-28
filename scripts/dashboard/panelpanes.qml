// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The Dashboard's window (DashboardPanel) on a browser, a file, a simulator and
// an Android pane, from the button on its card, which has a picture of what it
// is: the pane's own page, file or screen, live as it was, with its Back,
// Forward and Reload, its Save and Preview, or its Home and Rotate, in the
// title bar. The page keeps its id, what is typed in it and what an AI tool
// does there; keys and clicks in the window leave the terminal window as it
// was; the zoom is the page's. A file keeps its changes not saved, its undo,
// its caret and its place scrolled to, there and back; closing the window asks
// nothing, and closing its pane asks as ever. What the window shows is back in
// its pane as the window closes, turns to another card's pane or goes with the
// Dashboard; with its pane split, traded with another, promoted, expanded or
// moved to another window the window goes on with it; and with its pane closed
// the window closes. A pane in sight in another window says where its page is.
// With no daemon, and with devices that are not there. cocoa only.
//   PICTURES=<folder>   keeps what the window shows
import QtQuick
import "../../app/qml/BrowserTools.js" as BrowserTools
import "../../app/qml/FileTools.js" as FileTools
DashboardDriver {
    id: t
    patience: 15000
    readonly property string pictures: probe.env("PICTURES")
    readonly property string html: "data:text/html,<title>Notes</title><body style='font:16px sans-serif;background:%23fdf6e3'><h1>Live page</h1><p>Typed: <input id=i autofocus></p><p style='margin-top:900px'>end"
    property var b: null
    property var shell: null
    property var page: null
    property var device: null
    property var android: null
    property var file: null
    property var before: null
    readonly property string folder: probe.run("printf %s \"$HOME\"") + "/panelpanes"
    property var home: null       // the page's place in its pane
    property var focused: null
    property string said: ""
    property point at

    property var pagePanel: null
    readonly property var panel: app.dashboardPanel
    function inPanel(name) { return all(panel.contentItem.parent, function(i) { return i.objectName === name }, true)[0] || null }
    function shows(name) { var i = inPanel(name); return !!i && i.visible }
    function press(name) { var i = inPanel(name), p = i.mapToItem(null, i.width / 2, i.height / 2); probe.clickInView(panel, p.x, p.y, false, 0, 1) }
    function idOf(content) { return content.browserId || content.fileId || content.simulatorId || content.dashboardId }
    function quick() { return inPage("const e = document.getElementById('qbtn'); return e ? (e.querySelector('svg') ? e.querySelector('path').getAttribute('d').slice(0, 6) : e.textContent) + '|' + e.title : ''") }
    /// Picks the card of the pane `content` is in, and presses its button.
    function openFrom(content, face) {
        probe.activate(a)
        click(card(idOf(content)))
        var since = Date.now(), c = card(idOf(content))
        while (inPage("const b = document.getElementById('qbtn'), c = " + c + ".getBoundingClientRect(), r = b ? b.getBoundingClientRect() : null;"
                      + "return r && Math.abs(r.left + 16 - c.right) < 8 && Math.abs(r.top + 12 - c.top) < 8 ? 1 : 0") !== "1")
            if (Date.now() - since > 3000) return check(false, "its button on its card")
        if (face) same(quick().split("|")[0], face, "what the button shows")
        click("document.getElementById('qbtn')")
    }
    /// What the cards marked as a window's show, their buttons lit, and the
    /// picked card's button.
    function marked() {
        var said = inPage("const of = s => [...document.querySelectorAll(s)].map(e => e.dataset.id).sort().join(), q = document.getElementById('qbtn');"
                          + "return [of('.n.windowed'), of('.qbtn.lit'), q ? q.dataset.id : '-'].join(' ')")
        return [page, file, device, shell].reduce(function(text, c) { return c ? text.split(idOf(c)).join(c === page ? "page" : c === file ? "file" : c === device ? "device" : "shell") : text }, said)
                   .split(" ").map(function(l) { return l.split(",").sort().join() }).join(" ")
    }
    function openDashboard() { tabsOf(a).dashboardShown = true }
    function cardThere(content) { return dash(a) && dash(a).isOpen && inPage("return " + card(idOf(content)) + " ? 1 : 0") === "1" }
    function picture(win, name) { if (pictures) probe.pictureOfWindow(win, 0, 0, win.width, win.height, pictures + "/panelpanes-" + name + ".png") }
    /// `content`'s native views in `win` that are not hidden, over its place.
    function natives(win, content) {
        var r = content.mapToItem(null, 0, 0, content.width, content.height)
        return probe.nativeViews(win).filter(function(v) {
            var m = /^(\S+) ([-\d.e]+),([-\d.e]+) ([-\d.e]+)x([-\d.e]+)( hidden)?$/.exec(v)
            return m && !m[6] && Math.abs(m[2] - r.x) < 2 && Math.abs(m[4] - r.width) < 2 && Math.abs(m[5] - r.height) < 2
        }).length
    }
    /// It fills the window, or its place in its pane, and is that pane's.
    function inWindow(content) { return !!panel && panel.visible && panel.shown === content && probe.windowOf(content) === panel && content.width === panel.contentItem.width && content.height === panel.contentItem.height }
    function inPane(content) {
        var pane = content._owningPane, r = pane ? content.mapToItem(pane, 0, 0, content.width, content.height) : null
        return !!pane && !content.place.host && !pane.contentAway && probe.windowOf(content) === pane._rootPane().terminalWindow
            && r.x >= 0 && r.x < 12 && r.y >= pane.paneHeaderHeight && r.y < pane.paneHeaderHeight + 12
            && r.x + r.width <= pane.width && r.x + r.width > pane.width - 12
            && r.y + r.height <= pane.height && r.y + r.height > pane.height - 12 - pane.simulatorFooterHeight
    }
    function placed(content) { var p = content.mapToItem(null, 0, 0); return [p.x, p.y, content.width, content.height].join() }
    /// What is typed in the page, and the mark set in it, which a page loaded
    /// anew would not have.
    function read(what) {
        said = ""
        page.runJavaScript("window.mark + ':' + document.getElementById('i').value", function(value) { said = String(value) })
        until(function() { return said !== "" }, "the page answers" + (what ? ", " + what : ""))
    }
    function live(what) { same(said, "mark:one two", "the page is the one it was" + (what ? ", " + what : "")) }
    /// An AI tool's `action` on its page.
    function ask(action, args) {
        said = ""
        var env = app._browserEnv(function(status, result) { said = (status === env.statuses.ok ? "OK " : "NO ") + JSON.stringify(result) }, "tool")
        BrowserTools.carryOut({ requester: "tool", browserId: page.browserId, action: env.actions[action], timeoutMs: 5000, args: args }, env)
        until(function() { return said !== "" }, "an answer to " + action)
    }
    /// The same on its file.
    function askFile(action, args) {
        said = ""
        var env = app._fileEnv(function(status, result) { said = (status === env.statuses.ok ? "OK " : "NO ") + JSON.stringify(result) }, "tool")
        FileTools.carryOut({ requester: "tool", browserId: file.fileId, action: env.actions[action], timeoutMs: 5000, args: args }, env)
        until(function() { return said !== "" }, "an answer to " + action)
    }
    /// The file's caret, the line at the top of its view, and whether it has
    /// changes; line `n` of its text, in `win`; its font there; and `text`
    /// typed at the start of line 210.
    function place() { var r = file.agentRead(false, 0, 0, 0); return [r.caret.line, r.caret.column, r.visible.first_line, r.dirty].join() }
    function line(win, n) { return (probe.editor(win).text || "").split("\n")[n - 1] }
    function font() { return probe.editor(panel).font.split(" pt")[0] }
    function type(win, text) { probe.typeInEditor(win, text, probe.editor(win).text.split("\n").slice(0, 209).join("\n").length + 1) }
    function text(leaf) { return all(leaf, function(i) { return i.text === "Shown in the Dashboard's window" && i.visible }, true)[0] || null }

    steps: [
        function() { app.appSettings.aiMaySendToTabs = true; a = app.windows[0]; a.width = 1300; a.height = 820; probe.activate(a); until(function() { return ready(a, 0) }, "a shell") },
        function() {
            shell = leaves(a, 0)[0].terminal
            leaves(a, 0)[0].split(Qt.Horizontal, { paneKind: "browser", url: html })
            page = leaves(a, 0)[1].browser
            page.openedBy = "tool"
            until(function() { return !page.loading && page.title === "Notes" }, "a page beside it")
        },
        function() { leaves(a, 0)[0].split(Qt.Vertical, { paneKind: "simulator", udid: "00000000-0000-0000-0000-0000000000A2" }); device = leaves(a, 0)[1].simulator; until(function() { return device && device.visible }, "a simulator pane with no device") },
        function() { shell._owningPane._rootPane().focusPane(shell._owningPane); pause(500) },
        function() {
            home = placed(page)
            check(inPane(page) && inPane(device), "each in its pane: " + home + " " + placed(device))
            page.runJavaScript("window.mark = 'mark'; document.getElementById('i').value = 'one'", function() { said = "set" })
            until(function() { return said === "set" }, "a mark in the page")
        },
        function() { openDashboard(); until(function() { return cardThere(page) && cardThere(device) }, "the Dashboard, with their cards") },
        function() { pause(1000) },
        // ---- a page
        function() {
            focused = shell._owningPane
            openFrom(page, "M8 1.5")
            same(quick().split("|")[1], "Work with " + dash(a).model.nodes.filter(function(n) { return n.id === page.browserId })[0].name + " in a window of its own", "what the button says")
            if (pictures) probe.pictureOfDashboard(a, pictures + "/panelpanes-card.png")
            until(function() { return inWindow(page) }, "the window, on the page")
        },
        function() { probe.activate(panel); pause(500) },
        function() {
            same(panel.width + "x" + panel.height, "720x560", "its size")
            check(panel.page === page && !panel.terminal && !panel.device && page._owningPane.browser === page, "the pane's own page")
            check(natives(panel, page) > 0 && !page.frozen, "live, over all of the window: " + probe.nativeViews(panel).join(" | "))
            check(page._owningPane.contentAway && page.cornerRadius === 0 && page.optionGripAreas.length === 0, "with nothing of its pane")
            check(shows("panelBackButton") && shows("panelForwardButton") && shows("panelReloadButton") && shows("panelGoButton"), "Back, Forward, Reload and Go to Pane")
            check(!shows("panelChatButton") && !shows("panelLookButton") && !inPanel("panelDevice_home"), "and no other button")
            check(!inPanel("panelBackButton").enabled && !inPanel("panelForwardButton").enabled, "nothing to go back or forward to")
            check(panel.active && !a.active && page.activeFocus, "the page has the keyboard")
            page.runJavaScript("document.getElementById('i').focus(); document.execCommand('insertText', false, ' two')", function() { said = "typed" })
            until(function() { return said === "typed" }, "something typed in it")
        },
        function() { read() },
        function() {
            live("in the window")
            page.pageFocused()
            check(page.activeFocus && !a.active && focused.isFocused, "a click in it leaves the terminal window as it was")
            at = Qt.point(page.shownZoomPercent, 0)
            a.paneActions.zoomIn.trigger()
            check(page.shownZoomPercent > at.x, "Zoom In is the page's: " + page.shownZoomPercent)
            same(a.paneActions.actualPageSizeAction.text, "Actual Page Size", "and so is Actual Page Size")
            a.paneActions.actualPageSizeAction.trigger()
            same(page.shownZoomPercent, at.x, "back at its own size")
            ask("read", {})
        },
        // ---- an AI tool's work on it
        function() { check(said.indexOf("OK ") === 0 && said.indexOf("Live page") > 0, "an AI tool reads it: " + said.slice(0, 160)); ask("eval", { script: "document.title" }) },
        function() { check(said.indexOf("OK ") === 0 && said.indexOf("Notes") > 0, "and runs a script in it: " + said.slice(0, 160)); ask("list", {}) },
        function() { check(said.indexOf(page.browserId) > 0, "it is listed as ever"); ask("viewport", { width: 390, height: 700 }) },
        function() { check(said.indexOf("OK ") === 0, "gives it a phone's size: " + said.slice(0, 160)); ask("viewport", { reset: true }) },
        function() { check(said.indexOf("OK ") === 0, "and the window's again: " + said.slice(0, 160)); read() },
        function() { live("after that"); page.forceActiveFocus(); page.runJavaScript("document.getElementById('i').focus(); document.getElementById('i').select()", function() { said = "all" }); until(function() { return said === "all" }, "what is typed selected") },
        function() { probe.clearClipboard(); pause(400) },
        function() { probe.chooseInMenuBar("Edit", "Copy"); until(function() { return probe.clipboardText() === "one two" }, "Edit > Copy is the page's") },
        function() { probe.copyText("pasted"); probe.chooseInMenuBar("Edit", "Paste"); pause(400) },
        function() { read(); },
        // ---- its title bar
        function() {
            same(said, "mark:pasted", "and so is Paste")
            page.url = "data:text/html,<title>Second</title>second"
            until(function() { return page.title === "Second" && page.canGoBack && !page.loading }, "another page in it")
        },
        function() { press("panelBackButton"); until(function() { return page.title === "Notes" && page.canGoForward && !page.loading }, "Back") },
        function() { press("panelForwardButton"); until(function() { return page.title === "Second" && !page.loading }, "Forward") },
        function() { page.runJavaScript("document.title = 'Changed'", function() {}); until(function() { return page.title === "Changed" }, "a page that has changed") },
        function() { press("panelReloadButton"); until(function() { return page.title === "Second" && !page.loading }, "Reload") },
        function() { page.goBack(); until(function() { return page.title === "Notes" && !page.loading }, "back at the first") },
        function() { page.runJavaScript("window.mark = 'mark'; document.getElementById('i').value = 'one two'", function() { said = "set" }); until(function() { return said === "set" }, "its mark again") },
        // ---- with the Dashboard
        function() {
            at = Qt.point(panel.x + 20, panel.y + 15)
            panel.x = at.x; panel.y = at.y; panel.width = 800; panel.height = 600
            pause(400)
        },
        function() { check(inWindow(page) && natives(panel, page) > 0, "it fills the window as that is resized"); tabsOf(a).dashboardShown = false; until(function() { return !panel.visible && inPane(page) }, "gone with the Dashboard, the page in its pane") },
        function() { pause(800) },
        function() { same(placed(page), home, "where it was"); check(natives(a, page) > 0 && !page.frozen && page.nativeOpacity === 1, "live there: " + probe.nativeViews(a).join(" | ")); read() },
        function() { live("in its pane"); openDashboard(); until(function() { return inWindow(page) }, "in the window again with the Dashboard") },
        function() { pause(500) },
        function() { same([panel.x, panel.y, panel.width, panel.height].join(), [at.x, at.y, 800, 600].join(), "where it was, in the size the person gave it"); read() },
        // ---- a terminal's beside it
        function() { live("in the window again"); pagePanel = panel; at = Qt.point(panel.x, panel.y); openFrom(shell, ">_"); until(function() { return panel.terminal === shell && panel !== pagePanel }, "the shell's card opens another window") },
        function() {
            check(pagePanel.visible && probe.windowOf(page) === pagePanel, "the page's stays, with the page")
            same([pagePanel.x, pagePanel.y].join(), [at.x, at.y].join(), "where it was")
            check(!shows("panelBackButton") && shows("panelLookButton"), "with a terminal's buttons")
            read()
        },
        // ---- the cards they are open on are marked, whichever is picked
        function() { live("beside the shell's"); same(marked(), "page,shell page,shell shell", "both cards marked, their buttons lit"); probe.activate(a); click(card(idOf(device))); pause(500) },
        function() {
            same(marked(), "page,shell page,shell device", "another card picked: both still marked")
            if (pictures) probe.pictureOfDashboard(a, pictures + "/panelpanes-marked.png")
            click("document.getElementById('wbtn-" + idOf(page) + "')")
            pause(400)
        },
        function() { check(inWindow(page) && app.dashboardPanels.length === 2, "the page's button brings its window to the front"); tabsOf(a).dashboardShown = false; until(function() { return dash(a) && !dash(a).isOpen }, "the Dashboard closed") },
        function() { check(!app.dashboardPanels.some(function(p) { return p.visible }) && inPane(page), "both windows with it"); pause(800) },
        function() { openDashboard(); until(function() { return inWindow(page) && app.dashboardPanels.length === 2 && app.dashboardPanels[0].visible }, "and both there again, the last one used in front") },
        function() { openFrom(shell); until(function() { return panel.terminal === shell }, "the shell's in front") },
        function() { panel.close(); until(function() { return app.dashboardPanels.length === 1 }, "closed") },
        function() { check(inWindow(page), "the page's stays"); pause(300) },
        function() { same(marked().split(" ")[0], "page", "its card alone marked") },
        // ---- its pane split, traded, promoted and expanded meanwhile
        function() { page._owningPane.split(Qt.Vertical); until(function() { return leaves(a, 0).length === 4 && ready(a, 0) && inWindow(page) }, "its pane split: still in the window") },
        function() { until(function() { return natives(panel, page) > 0 }, "live in it") },
        function() { check(page._owningPane.parentSplitPane.parentSplitPane === root(a, 0), "its pane being the upper half"); read() },
        function() {
            live("its pane split")
            var l = leaves(a, 0)
            check(root(a, 0).swapLeaves(page._owningPane, device._owningPane, true), "its pane traded with another")
            until(function() { return inWindow(page) && page._owningPane === l[1] }, "still in the window")
        },
        function() { read() },
        function() { live("traded"); panel.close(); until(function() { return !app.dashboardPanel && inPane(page) }, "closed: the page in the pane it has now") },
        function() { openFrom(page); until(function() { return inWindow(page) }, "in the window again") },
        function() { same(panel.width + "x" + panel.height, "800x600", "in the size it was closed with"); root(a, 0).swapLeaves(page._owningPane, device._owningPane, true); until(function() { return inWindow(page) }, "and back in its first place") },
        function() { root(a, 0).closePane(leaves(a, 0)[3]); until(function() { return leaves(a, 0).length === 3 && inWindow(page) }, "the pane below it closed, its pane whole again") },
        function() { root(a, 0).toggleExpanded(page._owningPane, "whole"); pause(700) },
        function() { check(inWindow(page), "its pane expanded"); root(a, 0).toggleExpanded(page._owningPane, "whole"); pause(700) },
        function() { check(JSON.stringify(root(a, 0).captureSplitTree()).indexOf("Live page") > 0, "its pane saved with its page"); read() },
        function() { live("through all of that"); shutThen("closed") },
        function() { pause(500) },
        function() { tabsOf(a).dashboardShown = false; until(function() { return dash(a) && !dash(a).isOpen }, "the Dashboard closed") },
        function() { pause(800) },
        function() { same(placed(page), home, "the page where it first was"); check(inPane(page) && natives(a, page) > 0, "live there: " + probe.nativeViews(a).join(" | ")); read() },
        function() { live("at home"); page._owningPane.split(Qt.Vertical); until(function() { return leaves(a, 0).length === 4 && ready(a, 0) }, "and its pane split once more") },
        function() { root(a, 0).closePane(leaves(a, 0)[3]); until(function() { return leaves(a, 0).length === 3 }, "and whole") },
        // ---- devices
        function() { openDashboard(); until(function() { return cardThere(device) }, "the Dashboard again") },
        function() { pause(800) },
        function() { openFrom(device, "M4.5 1"); until(function() { return inWindow(device) }, "the window, on the simulator pane's screen") },
        function() { probe.activate(panel); pause(500) },
        function() {
            var body = Qt.size(panel.width - 44, panel.height - 28 - 44)
            check(Math.abs(body.width / body.height - 0.46) < 0.02, "a phone's shape: " + panel.width + "x" + panel.height)
            check(panel.device === device && device._owningPane.contentAway && device.activeFocus && panel.active, "the pane's own, with the keyboard")
            check(shows("panelDevice_home") && shows("panelDevice_rotateLeft") && shows("panelDevice_rotateRight"), "Home and Rotate")
            check(!inPanel("panelDevice_home").enabled, "not to press with no device")
            same(inPanel("panelTitle").text, "Failed", "what its header says of it")
            device._note = "Rotate Failed"
            same(inPanel("panelTitle").text, "Rotate Failed", "also of a button that failed")
            check(!inPanel("panelTitle").truncated, "all of it")
            device._note = ""
            check(!shows("panelBackButton") && !shows("panelLookButton") && shows("panelGoButton"), "and Go to Pane")
            picture(panel, "simulator")
            focused = page._owningPane._rootPane().focusedLeaf()
            device.pressed()
            check(device.activeFocus && !a.active && focused.isFocused, "a press on it leaves the terminal window as it was")
            device._owningPane.split(Qt.Horizontal)
            until(function() { return leaves(a, 0).length === 4 && ready(a, 0) && inWindow(device) }, "its pane split: still in the window")
        },
        function() { root(a, 0).closePane(leaves(a, 0)[2]); until(function() { return leaves(a, 0).length === 3 && inWindow(device) }, "and whole") },
        function() { shutThen("closed, the screen in its pane", device) },
        // ---- a pane of another window, in sight meanwhile
        function() { app.createWindow(""); until(function() { return app.windows.length === 2 && ready(app.windows[1], 0) }, "another window") },
        function() {
            b = app.windows[1]
            leaves(b, 0)[0].split(Qt.Horizontal, { paneKind: "android", avd: "CRTPlusTestNoSuchAvd" })
            android = leaves(b, 0)[1].android
            probe.activate(a); dash(a).showView("all")
            until(function() { return android && cardThere(android) }, "with an Android pane")
        },
        function() { pause(800) },
        function() { check(!text(android._owningPane), "no word in its pane"); openFrom(android, "M4.5 1"); until(function() { return inWindow(android) }, "the window on it") },
        function() { pause(400) },
        function() {
            var word = text(android._owningPane), p = word ? word.mapToItem(android._owningPane, word.width / 2, 0) : null
            check(word && Math.abs(p.x - android._owningPane.width / 2) < 2, "its pane says where it is")
            check(shows("panelDevice_home"), "with its Home")
            picture(b, "away"); picture(panel, "android")
            var id = rows(b)[0]
            same(app.moveTab(b, id, a, -1, null, true), "ok", "its tab moved to the Dashboard's window")
            until(function() { return a.tabCount === 2 && inWindow(android) }, "still in the window")
        },
        function() { shutThen("closed, the screen in its pane there", android) },
        function() { check(probe.windowOf(android) === a, "in the window its tab is in now"); openFrom(android); until(function() { return inWindow(android) }, "in the window once more") },
        function() { root(a, 1).closePane(android._owningPane); until(function() { return !app.dashboardPanel }, "closed as its pane does") },
        // ---- its pane closed, and all of it
        function() { check(leaves(a, 1).length === 1 && dash(a).isOpen, "the Dashboard and the other pane stay"); openFrom(page); until(function() { return inWindow(page) }, "the page in the window") },
        function() { pause(500) },
        function() { page.frozen = true; pause(1000) },   // a still of it, which a picture of the window has
        function() { picture(panel, "page"); root(a, 0).closePane(page._owningPane); until(function() { return !app.dashboardPanel && leaves(a, 0).length === 2 }, "closed as its pane does") },
        // ---- a file
        function() {
            tabsOf(a).dashboardShown = false
            tabsOf(a).currentIndex = 0
            probe.run("mkdir -p " + folder + "; seq -f 'line %g' 400 > " + folder + "/notes.txt; printf '<h1>A page</h1>' > " + folder + "/page.html")
            shell._owningPane.split(Qt.Vertical, { paneKind: "file", path: folder + "/notes.txt", line: 1, openedBy: "tool", openedOrder: 1 })
            file = leaves(a, 0)[1].fileView
            until(function() { return file && file.kind === "text" && line(a, 400) === "line 400" }, "a file pane")
        },
        function() { pause(800) },
        function() {
            // Without its slide, which no frame moves in a window not on the
            // screen.
            probe.reduceMotion(true)
            file.toggleExplorer()
            pause(500)
        },
        function() {
            same(file.agentShow(210, 1, 0, 0, 0), "", "the caret somewhere")
            type(a, "typed ")
            same(file.agentShow(0, 0, 0, 0, 200), "", "and another line at the top")
            pause(500)
        },
        function() { before = place(); check(file.modified && line(a, 210) === "typed line 210", "with changes not saved: " + before); openDashboard(); until(function() { return cardThere(file) }, "its card") },
        function() { pause(900) },
        function() { openFrom(file, "M1.5 1"); until(function() { return inWindow(file) }, "the window on it") },
        function() { probe.activate(panel); pause(600) },
        function() {
            same(panel.width + "x" + panel.height, "720x560", "its size")
            same(line(panel, 210), "typed line 210", "its changes")
            same(place(), before, "its caret, its place and that it is not saved")
            check(file.explorerShown && natives(panel, file) > 0 && !file.frozen && file.activeFocus, "its explorer, live, with the keyboard: " + probe.nativeViews(panel).join(" | "))
            check(shows("panelSaveButton") && inPanel("panelSaveButton").enabled && inPanel("panelDirtyDot").visible && shows("panelGoButton"), "Save, and the dot")
            check(!shows("panelPreviewButton") && !shows("panelBackButton") && !shows("panelLookButton") && !shows("panelChatButton"), "and no other button")
            check(file._owningPane.contentAway && file.cornerRadius === 0, "with nothing of its pane")
            type(panel, "more ")
            pause(300)
        },
        function() { same(line(panel, 210), "more typed line 210", "typed in there"); press("panelSaveButton"); until(function() { return !file.modified }, "saved") },
        function() {
            same(probe.run("sed -n 210p " + folder + "/notes.txt").trim(), "more typed line 210", "on disk")
            check(!inPanel("panelSaveButton").enabled && !inPanel("panelDirtyDot").visible, "nothing to save, and no dot")
            said = font()
            a.paneActions.zoomIn.trigger()
            check(font() !== said, "Zoom In is the file's: " + font())
            a.paneActions.actualPageSizeAction.trigger()
            same(font(), said, "back at its own size")
            file.agentShow(211, 1, 211, 9, 0)
            probe.chooseInMenuBar("Edit", "Copy")
            same(probe.clipboardText(), "line 211", "Edit > Copy is the file's")
            file.agentShow(212, 1, 212, 9, 0)
            probe.chooseInMenuBar("Edit", "Paste")
            pause(300)
        },
        function() { same(line(panel, 212), "line 211", "and so is Paste"); askFile("read", { text: true, from_line: 210, to_line: 211 }) },
        function() { check(said.indexOf("OK ") === 0 && said.indexOf("more typed line 210") > 0, "an AI tool reads it: " + said.slice(0, 160)); askFile("edit", { current_path: file.path, from_line: 213, to_line: 213, text: "the tool's" }) },
        function() { check(said.indexOf("OK ") === 0 && line(panel, 213) === "the tool's", "and writes in it: " + said.slice(0, 160)); until(function() { return file.modified }, "changed") },
        function() { before = place(); panel.close(); until(function() { return !app.dashboardPanel && inPane(file) }, "closed with changes not saved: back in its pane, nothing asked") },
        function() { tabsOf(a).dashboardShown = false; pause(1000) },
        function() {
            same(place(), before, "its caret, its place and that it is not saved")
            same(line(a, 213), "the tool's", "its changes")
            check(natives(a, file) > 0 && !file.frozen, "live there")
            probe.undoInEditor(a); pause(200)
        },
        function() { same(line(a, 213) + ", " + line(a, 212), "line 213, line 211", "Undo takes back the last"); probe.undoInEditor(a); pause(200) },
        function() { same(line(a, 212) + ", " + line(a, 210), "line 212, more typed line 210", "what was pasted"); probe.undoInEditor(a); pause(200) },
        function() { same(line(a, 210), "typed line 210", "what was typed in the window"); probe.undoInEditor(a); pause(200) },
        function() { same(line(a, 210), "line 210", "and what was typed in the pane"); openDashboard(); until(function() { return cardThere(file) }, "its card again") },
        function() { pause(900) },
        function() { openFrom(file); until(function() { return inWindow(file) }, "the window on it again") },
        function() { check(file.modified, "not saved"); root(a, 0).closePane(file._owningPane); pause(500) },
        function() { check(inWindow(file) && leaves(a, 0).length === 3, "its pane closed: asked about its changes, the pane stays on Cancel"); check(file.save(), "saved"); file.openFile(folder + "/page.html"); until(function() { return file.canPreview && shows("panelPreviewButton") }, "an HTML file in it") },
        function() { pause(500) },
        function() { before = file.previewShown; press("panelPreviewButton"); until(function() { return file.previewShown !== before }, "its preview turned") },
        function() { file.frozen = true; pause(500) },
        function() { picture(panel, "file"); root(a, 0).closePane(file._owningPane); until(function() { return !app.dashboardPanel && leaves(a, 0).length === 2 }, "closed as its pane does, once saved") },
        function() { check(dash(a).isOpen, "the Dashboard stays"); openFrom(device); until(function() { return inWindow(device) }, "the simulator pane's in the window") },
        function() { app.createWindow(""); until(function() { return ready(app.windows[app.windows.length - 1], 0) }, "a window more") },
        function() { a.close(); until(function() { return app.windows.indexOf(a) < 0 && !app.dashboardPanel }, "the terminal window closed with it open") }
    ]
    function shutThen(what, content) { panel.close(); until(function() { return !app.dashboardPanel && (!content || inPane(content)) }, what) }
}
