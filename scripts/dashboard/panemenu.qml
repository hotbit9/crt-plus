// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's menu, with Move to, on a right click (SplitPane.openPaneMenu): on
// the header of every kind of pane; on the frame of a simulator, Android,
// web page and file pane; on the room around the device and the footer of a
// simulator and Android pane; each with that pane focused. Not on the
// device itself, nor inside a page's or a file's frame, nor on a tab's only
// pane. What a right click on a terminal's frame and on a Chat View's frame
// opens. Devices that are not there, as everywhere in the harness; its AI
// tool is ai-standin.zsh. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    patience: 15000
    readonly property var s: app.appSettings
    readonly property string aiId: "77777777-8888-4999-8aaa-eeeeeeeeeee1"
    property string home: probe.run("printf %s \"$HOME\"")
    property var kinds: [
        { what: "a simulator pane", open: { paneKind: "simulator", udid: "00000000-0000-0000-0000-0000000000A4" }, device: true },
        { what: "an Android pane", open: { paneKind: "android", avd: "CRTPlusTestNoSuchAvd" }, device: true },
        { what: "a web page", open: { paneKind: "browser", url: "data:text/html,<h1>page</h1>" } },
        { what: "an editor", open: { paneKind: "file", path: "", line: 1 } }
    ]
    property int k: 0
    property var pane: null
    property var other: null
    // The clicks of the kind tried: { item, x, y, where, menu (expected) }.
    property var clicks: []
    property int c: 0
    property var last: null

    function rightClick(item, x, y) {
        var p = item.mapToItem(null, x, y)
        probe.forgetMenu()
        probe.contextClickInView(a, p.x, p.y, false)
    }
    function menu() { return probe.menuShown().join(" | ") }
    /// The pane menu of `leaf` open (paneHeaderMenu, drawn in the window
    /// with this style), its items' text; "" while it is not.
    function paneMenu(leaf) {
        var l = named(leaf, "paneHeaderMenu")
        if (!l || !l.item || !l.item.visible) return ""
        var out = []
        for (var i = 0; i < l.item.count; i++) { var it = l.item.itemAt(i); if (it && it.visible && it.text) out.push(it.text) }
        return out.join(" | ")
    }
    function closeMenus(leaf) {
        var l = named(leaf, "paneHeaderMenu")
        if (l && l.item) l.item.close()
        var tm = leaf.terminal ? probe.under(leaf.terminal, "PreprocessedTerminal") : null
        if (tm && tm.contextmenu) tm.contextmenu.close()
    }
    /// What a right click opened over `leaf`: a menu the Mac would show, its
    /// terminal's (contextmenu) or its pane menu.
    function opened(leaf) {
        if (menu() !== "") return "the Mac's: " + menu()
        var tm = leaf.terminal ? probe.under(leaf.terminal, "PreprocessedTerminal") : null
        if (tm && tm.contextmenu && tm.contextmenu.visible) return "the terminal's"
        var p = paneMenu(leaf)
        return p !== "" ? "the pane's: " + p : ""
    }
    function frameOf() { return named(pane, "paneFrameMenu") }
    function frameMiddle(leaf) { var f = leaf._frameEdges; return f ? { x: f.left + f.side / 2, y: (f.top + f.bottom) / 2 } : null }

    steps: [
        function() {
            a = app.windows[0]; a.width = 1300; a.height = 900; probe.activate(a)
            s.simulatorFrameSize = 0.5
            s.webFrameSize = 0.5
            s.fileFrameSize = 0.5
            s.chatFrameSize = 0.5
            until(function() { return ready(a, 0) }, "the first shell")
        },
        function() { var only = leaves(a, 0)[0]; rightClick(only, only.width / 2, 8); pause(300) },
        function() {
            var only = leaves(a, 0)[0]
            same(paneMenu(only), "", "a tab's only pane: no pane menu (" + (opened(only) || "none") + ")")
            closeMenus(only)
            leaves(a, 0)[0].split(Qt.Horizontal)
            until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "two terminals")
        },
        function() { leaves(a, 0)[0].paneProfileSettings.frameSize = 0.6; pause(300) },
        function() {
            var l = leaves(a, 0), f = l[0]._frameEdges
            check(!!f && f.side > 2, "a terminal with a frame: " + (f ? f.side : "none"))
            var m = frameMiddle(l[0])
            rightClick(l[0], m.x, m.y)
            pause(300)
        },
        function() {
            var l = leaves(a, 0)
            say("a right click on a terminal's frame: " + (opened(l[0]) || "no menu"))
            check(opened(l[0]) !== "", "a terminal's frame: a menu")
            closeMenus(l[0])
            type(l[0], "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 2000 100\n")
            until(function() { return l[0].terminal.aiRunning }, "an AI tool")
        },
        function() {
            var l = leaves(a, 0)
            l[0].terminal.repliesOnly = true
            until(function() { var v = l[0].terminal.repliesView; return !!v && v.opacity === 1 && !!l[0]._frameEdges && l[0]._frameEdges.side > 2 }, "its Chat View, framed")
        },
        function() { var l = leaves(a, 0), m = frameMiddle(l[0]); rightClick(l[0], m.x, m.y); pause(300) },
        function() {
            var l0 = leaves(a, 0)[0]
            say("a right click on a Chat View's frame: " + (opened(l0) || "no menu"))
            check(opened(l0) !== "", "a Chat View's frame: a menu")
            closeMenus(l0)
            other = leaves(a, 0)[1]
        },
        // ---- each kind beside the second terminal (from here, again for each)
        function() {
            var kind = kinds[k]
            if (kind.open.paneKind === "file") {
                probe.run("printf 'one\\ntwo\\n' > ~/notes.txt")
                kind.open.path = home + "/notes.txt"
            }
            other.split(Qt.Vertical, kind.open, false, true)
            until(function() {
                pane = leaves(a, 0).filter(function(x) { return !!(x.browser || x.fileView || x.simulator || x.android) })[0] || null
                return !!pane && ready(a, 0) && (!pane.browser || !pane.browser.loading) && (!pane.fileView || !pane.fileView.loading)
            }, kind.what)
        },
        function() { pause(600) },
        function() {
            var kind = kinds[k], f = frameOf(), side = pane._paneFrameSide, ends = pane._paneFrameTopBottom
            check(side > 2 && ends > 1, kind.what + ": a frame (" + side.toFixed(1) + ", " + ends.toFixed(1) + ")")
            // The header beside its buttons and a page's address field.
            clicks = [{ item: pane, x: 6, y: pane.paneHeaderHeight / 2, where: "its header", menu: true },
                      { item: f, x: side / 2, y: f.height / 2, where: "its frame's side", menu: true },
                      { item: f, x: f.width / 2, y: ends / 2, where: "its frame's top", menu: true }]
            if (kind.device) {
                clicks.push({ item: f, x: side + 6, y: ends + 6, where: "the room around the device", menu: true })
                clicks.push({ item: pane, x: pane.width - 6, y: pane.height - 6, where: "its footer", menu: true })
                clicks.push({ item: f, x: 0, y: 0, where: "the device", menu: false, device: true })
            } else {
                check(!f._takes(f.width / 2, f.height / 2), kind.what + ": inside its frame, not the pane's")
            }
            c = 0
        },
        // One click a turn: as the view hands it over once the step is over.
        function() {
            var x = clicks[c]
            root(a, 0).focusPane(other)
            if (x.device) {
                // The device drawn: its body in the middle, as a device's is
                // once its screen is up.
                var body = (pane.simulator || pane.android).deviceBody
                body.x = 30; body.y = 30; body.width = 120; body.height = 200; body.visible = true
                var at = body.mapToItem(x.item, 60, 100)
                x.x = at.x; x.y = at.y
            }
            rightClick(x.item, x.x, x.y)
            pause(250)
        },
        function() {
            var x = clicks[c], what = kinds[k].what + ", " + x.where
            if (x.menu) {
                check(paneMenu(pane).indexOf("Move to") >= 0, what + ": the pane's menu (" + opened(pane) + ")")
                same(root(a, 0).focusedLeaf(), pane, what + ": the pane focused")
            } else {
                same(opened(pane), "", what + ": no menu")
                var body = (pane.simulator || pane.android).deviceBody
                body.visible = false
            }
            closeMenus(pane)
            if (++c < clicks.length) t._at -= 2
        },
        function() {
            root(a, 0).closePane(pane)
            until(function() { return leaves(a, 0).length === 2 }, kinds[k].what + " closed")
        },
        function() {
            // Again from the split, for the next kind.
            if (++k < kinds.length) t._at -= 7
        }
    ]
}
