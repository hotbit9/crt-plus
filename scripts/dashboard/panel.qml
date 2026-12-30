// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The Dashboard's window on a pane (DashboardPanel), which the button on a
// picked card opens, beside the card: an AI tool's Chat View, the pane's own,
// with the draft it had, or its terminal, turned to with the button in its
// title bar; a shell's terminal. The pane stays the size it was in columns and
// rows whatever the window's, and what is typed in the window goes to it. The
// look and the profile picked there are that pane's alone, whichever is
// focused. Another card's button turns it to that pane, where it is. Closed by
// its red button, or by File > Close, which closes no terminal window then; it
// goes with the Dashboard and is there again with it, where it was; and it
// closes as its pane does, a pane of another window's tab too. A pane in the
// window with the keyboard is looked at: no badge for it. Each pane has its own
// place, size and text size for the window, saved with the layout. A pinch
// zooms the terminal in it, and in a pane that pane's. With no daemon.
// The menus are kept from the screen. cocoa only.
//   PICTURES=<folder>   keeps what the window shows
import QtQuick
DashboardDriver {
    id: t
    patience: 15000
    readonly property string pictures: probe.env("PICTURES")
    readonly property string aiId: "0d0d0d0d-aaaa-4bbb-8ccc-eeeeeeeeeeee"
    property var ai: null
    property var shell: null
    property var far: null      // a pane of another window
    property var b: null
    property var grids: ({})
    property point at
    property int count: 0
    property var tree: null
    property real size: 0
    property real larger: 0
    property string zooms: ""   // the text sizes of the AI tool's pane
    property var sizes: []

    readonly property var panel: app.dashboardPanel
    function inPanel(name) { return all(panel.contentItem.parent, function(i) { return i.objectName === name }, true)[0] || null }
    function chatSize() { return ai.terminal.repliesView.textSize }
    function sessionView() { return all(panel.contentItem, function(i) { return i.pixelWidth !== undefined && i.zoomBy !== undefined }, true)[0] || null }
    function chat() { return ai.terminal.repliesView }
    function grid(leaf) { return JSON.stringify([display(leaf).sessionSize.width, display(leaf).sessionSize.height]) }
    function press(name) { var i = inPanel(name), p = i.mapToItem(null, i.width / 2, i.height / 2); probe.clickInView(panel, p.x, p.y, false, 0, 1) }
    /// Picks its card, and once that has its button, presses it.
    function openFrom(leaf) {
        probe.activate(a)
        click(cardOfPane(leaf))
        var since = Date.now()
        while (inPage("const b = document.getElementById('qbtn'), c = " + cardOfPane(leaf) + ".getBoundingClientRect(), r = b ? b.getBoundingClientRect() : null;"
                      + "return r && Math.abs(r.left + 16 - c.right) < 8 && Math.abs(r.top + 12 - c.top) < 8 ? 1 : 0") !== "1")
            if (Date.now() - since > 3000) return check(false, "its button on its card")
        click("document.getElementById('qbtn')")
    }
    /// The size kept for a terminal, and what is kept made `text`.
    function kept() { return String(JSON.parse(app.appSettings.storage.getSetting("_DASHBOARD_WINDOW_SIZES") || "{}").terminal) }
    function keep(text) { app.appSettings.storage.setSetting("_DASHBOARD_WINDOW_SIZES", text) }
    /// The window at (x, y) of the one under it, and where it is there.
    function place(x, y, width, height) { panel.x = a.x + x; panel.y = a.y + y; panel.width = width; panel.height = height }
    function placed() { return (panel.x - a.x) + "," + (panel.y - a.y) + " " + panel.width + "x" + panel.height }
    function scaling(leaf) { return leaf.paneProfileSettings.fontScaling }
    function pinch(leaf, steps) { var p = leaf.mapToItem(null, leaf.width / 2, leaf.height / 2); probe.pinchInView(a, p.x, p.y, steps) }
    function picture(name) { if (pictures && panel) probe.pictureOfWindow(panel, 0, 0, panel.width, panel.height, pictures + "/panel-" + name + ".png") }
    /// How much of the terminal in the window is not its background.
    function inkIn() { return probe.inkOf(sessionView().children[1]).ink || 0 }
    function screenOf(leaf) { return leaf.terminal.recentText(leaf.terminal.screenLines()) }

    steps: [
        function() { a = app.windows[0]; a.width = 1300; a.height = 820; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "one beside it") },
        function() {
            ai = leaves(a, 0)[0]; shell = leaves(a, 0)[1]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 300\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.repliesEligible && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool")
        },
        function() { ai.terminal.repliesOnly = true; until(function() { return ai.terminal.repliesShown && chat() }, "its Chat View in the pane") },
        function() { ai._rootPane().focusPane(ai); chat().takeKeyboard(); pause(300) },
        function() { probe.insertText(a, "half a line"); pause(300) },
        function() {
            grids = { ai: grid(ai), shell: grid(shell) }
            tabsOf(a).dashboardShown = true
            until(function() { return dash(a) && dash(a).isOpen && inPage("return " + cardOfPane(ai) + " ? 1 : 0") === "1" }, "the Dashboard")
        },
        function() { pause(1000) },
        // ---- an AI tool's: its Chat View
        function() { openFrom(ai); until(function() { return panel && panel.visible && panel.chatShown && chat() }, "the window, on the Chat View") },
        function() { probe.activate(panel) },
        function() { pause(800) },
        function() {
            var c = JSON.parse(inPage("const r = " + cardOfPane(ai) + ".getBoundingClientRect(); return JSON.stringify([r.left, r.top, r.right, r.bottom])"))
            var o = dash(a).mapToGlobal(0, 0)
            check(panel.x >= o.x + c[2] || panel.x + panel.width <= o.x + c[0], "beside its card: " + [o.x, dash(a).width, c, panel.x, panel.width].join())
            check(panel.active && !a.active, "it has the keyboard")
            same(probe.windowTakes(panel, a).join(), "close,resize,above", "a window to close and resize, kept above the Dashboard's")
            check(!ai.terminal.repliesHere && ai.terminal.repliesOnly, "the pane shows its terminal meanwhile")
            same(String(probe.windowOf(chat()) === panel), "true", "the Chat View is in the window")
            same(grid(ai), grids.ai, "the pane's columns and rows are what they were")
            picture("chat")
            probe.insertText(panel, " more")
            pause(300)
        },
        function() {
            same(ai.terminal.repliesView.draft !== undefined ? ai.terminal.repliesView.draft : all(chat(), function(i) { return i.text !== undefined && String(i.text).indexOf("half a line") === 0 }, true).map(function(i) { return i.text })[0], "half a line more", "the draft came along, and typing goes on with it")
            at = Qt.point(panel.x + 30, panel.y + 25)
            panel.x = at.x; panel.y = at.y; panel.width = 620; panel.height = 500
            pause(500)
        },
        function() { same(grid(ai), grids.ai, "resized: the pane's columns and rows still"); press("panelChatButton"); until(function() { return sessionView() && !panel.chatShown }, "its terminal, with the title bar's button") },
        function() { pause(600) },
        function() {
            same(grid(ai), grids.ai, "the terminal in the window: the pane's columns and rows still")
            check(ai.terminal.repliesOnly, "the pane's own choice is as it was")
            picture("terminal")
            press("panelChatButton")
            until(function() { return panel.chatShown }, "and back")
        },
        // ---- looks and profiles, the shell's pane being the focused one
        function() {
            shell._rootPane().focusPane(shell)
            pause(300)
        },
        function() {
            probe.activate(panel)
            until(function() { return panel.active }, "the window active")
        },
        // ---- the pane in it is one the person looks at
        function() {
            ai.terminal.bellRequested(); shell.terminal.bellRequested()
            same([ai.paneBadgeCount, ai.agentNeedsPerson, shell.paneBadgeCount].join(), "0,false,1", "no badge for the pane in the window, one for the other")
            probe.activate(a)
            until(function() { return a.active && !panel.active }, "the Dashboard's window in front of it")
        },
        function() {
            ai.terminal.bellRequested()
            same([ai.paneBadgeCount, ai.agentNeedsPerson].join(), "1,true", "a badge while the window has not the keyboard")
            probe.activate(panel)
            until(function() { return panel.active }, "the window active again")
        },
        function() { same([ai.paneBadgeCount, ai.agentNeedsPerson, a.badgeCount].join(), "0,false,0", "which goes as the person is back in it") },
        function() {
            a.paneActions.repliesLookActions[1].trigger()
            same(ai.terminal.repliesLook, "profileColors", "the look goes to its pane")
            same(shell.terminal.repliesLook, "", "and to no other")
            var s = app.appSettings, wanted = -1
            for (var i = 0; i < s.profilesList.count; i++) if (i !== shell.paneProfileSettings.currentProfileIndex && !s.profilesList.get(i).lowRes && wanted < 0) wanted = i
            app.giveProfile(ai, wanted, noEffects(s.profilesList.get(wanted).obj_string))
            pause(1500)
        },
        function() {
            check(ai.paneProfileSettings.currentProfileIndex !== shell.paneProfileSettings.currentProfileIndex, "the profile goes to its pane alone")
            picture("profile")
            grids.ai = grid(ai)
            press("panelChatButton")
            until(function() { return !panel.chatShown && sessionView() }, "its terminal, in that profile")
        },
        function() { pause(800) },
        function() {
            var d = sessionView().children[1], p = ai.paneProfileSettings, was = p._backgroundColor
            p._backgroundColor = "#203040"
            same(String(d.defaultBackgroundColor), String(p.backgroundColor), "on its profile's Background, as the pane's")
            p._backgroundColor = was
        },
        function() { picture("profile-terminal"); var ink = inkIn(); check(ink > 1200, "what is on the screen is there at once: " + ink); same(grid(ai), grids.ai, "no new size from the window") },
        // ---- the shell's card
        function() { openFrom(shell); until(function() { return panel.terminal === shell.terminal && sessionView() }, "the shell's card turns it to the shell") },
        function() { probe.activate(panel) },
        function() { until(function() { return panel.active }, "it has the keyboard") },
        function() { pause(500) },
        function() {
            same(panel.x + "," + panel.y, at.x + "," + at.y, "where the person put it")
            check(!ai.terminal.chatHost && ai.terminal.repliesHere, "the Chat View is back in its pane")
            check(!inPanel("panelChatButton").visible, "no Chat View button for a shell")
            probe.insertText(panel, "echo typed-$((40+2))")
            probe.key(panel, Qt.Key_Return)
            until(function() { return screenOf(shell).indexOf("typed-42") >= 0 }, "what is typed there runs in the pane")
        },
        function() { pause(500) },
        // typed over the page: there too, from its first letter
        function() { probe.activate(a); until(function() { return a.active }, "the Dashboard's window in front") },
        function() {
            probe.keyInDashboard(a, "o", 31); probe.keyInDashboard(a, "v", 9)
            probe.activate(panel)   // the Mac's doing, for an app in front
            until(function() { return panel.active && /ov\s*$/.test(screenOf(shell)) }, "typed over the page: at the shell's prompt, the window with the keyboard")
        },
        function() { shell.terminal.sendKeys("\u0015"); pause(300) },
        function() {
            same(grid(shell), grids.shell, "its columns and rows are what they were")
            picture("shell")
            type(shell, "seq 1 200\n")
            pause(800)
        },
        function() {
            var v = sessionView(), d = v.children[1]
            var cell = d.cursorCell(), y = (cell.y + 0.5) * d.fontMetrics.height * v.pixelHeight - v._at.y
            check(y > 0 && y < v.height, "the cursor is in view: " + y + " of " + v.height)
            picture("shell-long")
        },
        // ---- with the Dashboard
        function() { tabsOf(a).dashboardShown = false; until(function() { return !panel.visible }, "gone with the Dashboard") },
        function() { pause(600) },
        function() { tabsOf(a).dashboardShown = true; until(function() { return panel && panel.visible }, "there again with it") },
        function() { pause(500) },
        function() {
            same(panel.x + "," + panel.y + " " + panel.width + "x" + panel.height, at.x + "," + at.y + " 620x500", "where it was")
            check(panel.terminal === shell.terminal, "on the pane it was on")
            same(probe.windowTakes(panel, a).join(), "close,resize,above", "above it again")
            probe.activate(panel)
            until(function() { return panel.active && !a.active }, "active, and not the window under it")
        },
        // ---- closing
        function() {
            count = app.windows.length
            check(probe.fireMenuItem("Shell", "Close"), "the menu bar's Close")
            until(function() { return !app.dashboardPanel }, "File > Close closes it")
        },
        function() { same(app.windows.length, count, "and no terminal window"); check(dash(a).isOpen, "the Dashboard stays"); openFrom(ai); until(function() { return panel && panel.visible && panel.terminal === ai.terminal }, "open again") },
        function() { pause(500) },
        function() { panel.close(); until(function() { return !app.dashboardPanel }, "its red button closes it") },
        function() { check(ai.terminal.repliesHere && !ai.terminal.chatHost, "the Chat View is in its pane again") },
        // ---- a pane of another window, and one that closes
        function() { app.createWindow(""); until(function() { return app.windows.length === 2 && ready(app.windows[1], 0) }, "another window") },
        function() { b = app.windows[1]; far = leaves(b, 0)[0]; probe.activate(a); dash(a).showView("all"); until(function() { return inPage("return " + cardOfPane(far) + " ? 1 : 0") === "1" }, "its pane's card") },
        function() { pause(800) },
        function() { openFrom(far); until(function() { return panel && panel.visible && panel.terminal === far.terminal && sessionView() }, "the window on it") },
        function() { type(far, "exit\n"); until(function() { return !app.dashboardPanel }, "closed as its pane does") },
        function() { openFrom(shell); until(function() { return panel && panel.terminal === shell.terminal }, "open on the shell") },
        function() { type(shell, "exit\n"); until(function() { return !app.dashboardPanel && leaves(a, 0).length === 1 }, "closed as the shell ends") },
        function() {
            check(dash(a).isOpen, "the Dashboard stays")
            // ---- each pane's own place, size and text sizes, saved with it
            ai = leaves(a, 0)[0]
            probe.activate(a)
            until(function() { return a.active }, "its window in front")
        },
        function() { ai._rootPane().split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it again") },
        function() {
            ai = leaves(a, 0).filter(function(l) { return l.terminal.aiRunning })[0]
            shell = leaves(a, 0).filter(function(l) { return l !== ai })[0]
            until(function() { return inPage("return " + cardOfPane(shell) + " ? 1 : 0") === "1" }, "its card")
        },
        function() { pause(1000) },
        function() { openFrom(ai); until(function() { return panel && panel.visible && panel.terminal === ai.terminal }, "open on the AI tool") },
        function() { place(60, 70, 610, 470); pause(700) },
        function() { check(panel.chatShown, "its Chat View"); size = chatSize(); press("panelLargerButton"); until(function() { return chatSize() > size }, "Larger Text: larger there") },
        function() { larger = chatSize(); press("panelLargerButton"); until(function() { return chatSize() > larger }, "again: larger still") },
        function() { press("panelSmallerButton"); until(function() { return chatSize() === larger }, "Smaller Text: a step back") },
        function() { picture("sizes"); press("panelLargerButton"); until(function() { return chatSize() > larger }, "and larger again") },
        function() { press("panelChatButton"); until(function() { return sessionView() }, "its terminal") },
        function() { pause(400) },
        function() { size = sessionView().zoom; press("panelLargerButton"); until(function() { return Math.abs(sessionView().zoom / size - 1.1) < 0.001 }, "the terminal's text too") },
        function() { press("panelSmallerButton"); until(function() { return Math.abs(sessionView().zoom - size) < 0.001 }, "and back") },
        function() { pause(400) },
        function() {
            var v = sessionView(), was = v.zoom
            probe.pinchInView(panel, panel.width / 2, panel.height / 2, [0.1, 0.1, 0.1])
            check(Math.abs(v.zoom / was - 1.331) < 0.02, "a pinch zooms the terminal there: " + v.zoom / was)
            t.zooms = [ai.terminal.repliesZoom, ai.terminal.repliesTerminalZoom, ai.terminal.sessionZoom].join()
            openFrom(shell)
            until(function() { return panel.terminal === shell.terminal && sessionView() }, "turned to the shell")
        },
        function() { pause(400) },
        function() {
            same(placed(), "60,70 610x470", "a pane it was never on: where it is")
            same(sessionView().zoom, 1, "at its own text size")
            place(240, 160, 700, 430)
            pause(700)
        },
        function() { openFrom(ai); pause(900) },
        function() {
            same(placed(), "60,70 610x470", "turned back: the place and size it had there")
            panel.close()
            pause(300)
        },
        function() { openFrom(shell); pause(900) },
        function() {
            same(placed(), "240,160 700x430", "closed, and open on the shell: the shell's")
            panel.close()
            tree = JSON.parse(JSON.stringify(root(a, 0).captureSplitTree()))
            var saved = [], look = function(n) { if (n.type === "leaf") saved.push(n); else { look(n.child1); look(n.child2) } }
            look(tree)
            same(saved.length, 2, "two panes saved")
            var of = function(leaf) { return saved.filter(function(n) { return n.sessionId === leaf.terminal.getDaemonSessionId() && n.dashboardWindow && n.dashboardWindow.width === leaf.dashboardWindow.width })[0] }
            same(JSON.stringify(of(ai).dashboardWindow), '{"x":60,"y":70,"width":610,"height":470}', "saved with the layout")
            same([of(ai).repliesZoom || 0, of(ai).repliesTerminalZoom || 0, of(ai).sessionZoom || 0].join(), t.zooms, "the text sizes too")
            // As after a start.
            shell._restoreOwnFrame({ dashboardWindow: { x: 90, y: 95, width: 640, height: 445 } })
            shell._restoreChatFrame(shell.terminal, { sessionZoom: 3 })
            openFrom(shell)
            pause(900)
        },
        function() {
            same(placed(), "90,95 640x445", "restored: the place and size saved")
            check(Math.abs(sessionView().zoom - 1.331) < 0.001, "and the text size")
            panel.close()
            shell._restoreOwnFrame({ dashboardWindow: { x: 90000, y: 90000, width: 90000, height: 90000 } })
            openFrom(shell)
            pause(900)
        },
        function() {
            var s = panel.screen
            check(panel.x >= s.virtualX && panel.x + panel.width <= s.virtualX + s.width && panel.y + panel.height <= s.virtualY + s.height, "one off the screen and too large: on it")
            panel.close()
            same(shell.dashboardWindow.width + "x" + shell.dashboardWindow.height, "90000x90000", "and still kept for a larger one")
            shell._restoreOwnFrame({ dashboardWindow: { x: "90", y: null } })
            same(shell.dashboardWindow, null, "one that cannot be read: none")
            // ---- a pane it was never on: the size last given to one of its kind
            keep('{"terminal":[700,430]}')
            openFrom(shell)
            pause(900)
        },
        function() { same(panel.width + "x" + panel.height, "700x430", "the size last given to a terminal"); panel.width = 560; pause(700) },
        function() { same(kept(), "560,430", "resized, kept while it is open"); panel.close(); shell.dashboardWindow = null; keep("{\"terminal\":[1,"); pause(300) },
        function() { openFrom(shell); pause(900) },
        function() { check(panel.visible && panel.width >= panel.minimumWidth, "open with one that cannot be read"); panel.close(); tabsOf(a).dashboardShown = false; pause(1200) },
        // ---- a pinch over a pane's terminal
        function() {
            shell._rootPane().focusPane(shell)
            probe.activate(a)
            until(function() { return a.active && shell.isFocused }, "the shell's pane focused")
        },
        function() { pause(500) },
        function() {
            t.sizes = [scaling(shell), scaling(ai)]
            pinch(shell, [0.1, 0.1, 0.1])
            pause(600)
        },
        function() {
            var by = scaling(shell) / t.sizes[0]
            check(by > 1.2 && by <= 1.34, "spread over the focused pane: its text larger by as much, in steps: " + by)
            same(scaling(ai), t.sizes[1], "the other's as it was")
            same(app.appSettings.fontScaling, scaling(shell), "as Zoom In does it")
            t.sizes[0] = scaling(shell)
            pinch(ai, [-0.1, -0.1])
            pause(600)
        },
        function() {
            same(scaling(ai), t.sizes[1], "over a Chat View: the terminal behind it as it was")
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "the terminal there")
        },
        function() { pinch(ai, [-0.1, -0.1]); pause(600) },
        function() {
            check(scaling(ai) < t.sizes[1], "closed over the other: its smaller: " + scaling(ai))
            same(scaling(shell), t.sizes[0], "the focused one's as it was")
            check(shell.isFocused, "which keeps the focus")
            pinch(shell, [1, 1, 1, 1])
            pause(600)
        },
        function() { same(scaling(shell), app.appSettings.maximumFontScaling, "no larger than Zoom In goes") }
    ]
}
