// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A click in a terminal in the Dashboard's window (SessionView) on a web
// address and on a file, each opened as in the pane: in a pane of the
// terminal's tab, and that one in a window of its own beside the terminal's,
// which stays. A second address goes to the same page. A click opens no
// pane with the settings off, nor one with its second following. No address
// here is reached. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string pictures: probe.env("PICTURES")
    property var shell: null
    property var from: null
    property var web: null
    function view() { return from ? all(from.contentItem, function(i) { return i.onlooker === true && i.fontMetrics !== undefined }, true)[0] || null : null }
    /// A click on the `n`th line printed, at its sixth character, wherever the
    /// terminal in the window has it by now: 0 and 1 the addresses, 2 the file.
    function tap(n, count) {
        var v = view(), rows = v.height / v.fontMetrics.height
        probe.activate(from)
        for (var row = 0; row < rows; row++) {
            var x = 5.5 * v.fontMetrics.width + 1, y = (row + 0.5) * v.fontMetrics.height + 1
            if (n < 2 ? v.hotSpotTextAt(x, y) !== "http://127.0.0.1:9/" + ["one", "two"][n] : !/\/notes\.txt$/.test(v.resolveFilePathInfoAt(x, y).path || "")) continue
            var at = v.mapToItem(null, x, y)
            probe.clickInView(from, at.x, at.y, false, 0, count || 1)
            return
        }
        check(false, "line " + n + " on the screen of the window's terminal")
    }
    function windowOf(kind) { return app.dashboardPanels.filter(function(p) { return p.kind === kind && p.visible })[0] || null }
    function apart(p) { return p.x >= from.x + from.width || p.x + p.width <= from.x || p.y >= from.y + from.height || p.y + p.height <= from.y }
    function kinds() { return leaves(a, 0).map(function(l) { return l.browser ? "web" : l.fileView ? "file" : "shell" }).join() }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the shell") },
        function() { pause(1000) },   // the window at its size, its screen with it
        function() {
            shell = leaves(a, 0)[0]
            app.appSettings.browserOpensLinks = false
            app.appSettings.filePaneOpensFiles = false
            type(shell, "echo a line > ~/notes.txt; PS1='$ '; clear; print see http://127.0.0.1:9/one here; print see http://127.0.0.1:9/two here; print see ~/notes.txt here\n")
            until(function() { return /^see \S+one here\s+see \S+two here\s+see \S+notes\.txt here/m.test(shell.terminal.recentText(shell.terminal.screenLines())) }, "two addresses and a file on its screen")
        },
        function() { tabsOf(a).toggleDashboard(); until(function() { return dash(a) && dash(a).shown && inPage("return " + cardOfPane(shell) + " ? 1 : 0") === "1" }, "the Dashboard") },
        function() { pause(500) },
        function() { dash(a).asked({ "do": "chat", id: shell.terminal.dashboardId, x: 300, y: 200, w: 160, h: 52, right: 1100 }); until(function() { from = windowOf("terminal"); return !!from && !!view() && view().width > 50 }, "the window on the shell") },
        function() { pause(900) },
        function() { if (pictures) probe.pictureOfWindow(from, 0, 0, from.width, from.height, pictures + '/panellinks.png'); tap(0); pause(1200) },
        function() { tap(2); pause(1200) },
        function() { same(kinds(), "shell", "both settings off: a click opens no pane"); app.appSettings.browserOpensLinks = true; app.appSettings.filePaneOpensFiles = true; tap(0, 2); pause(1200) },
        function() { same(kinds(), "shell", "a double click: no pane"); tap(0); until(function() { web = windowOf("page"); return !!web }, "a click on an address: a window on its page") },
        function() { pause(900) },
        function() {
            same(kinds(), "shell,web", "in a pane beside the terminal's")
            same(leaves(a, 0)[1].browser._requestedUrl, "http://127.0.0.1:9/one", "that address")
            check(web.page === leaves(a, 0)[1].browser && windowOf("terminal") === from && !!from.terminal, "the terminal's window stays")
            check(apart(web), "beside it: " + [from.x, from.y, from.width, from.height, web.x, web.y, web.width, web.height].join())
            check(tabsOf(a).dashboardShown, "the Dashboard too")
            tap(1)
            pause(1300)
        },
        function() {
            same(kinds(), "shell,web", "another address: the same pane")
            same(web.page._requestedUrl, "http://127.0.0.1:9/two", "there")
            check(windowOf("page") === web && web.visible, "in the same window")
            tap(2)
            until(function() { return !!windowOf("file") }, "a click on the file: a window on it")
        },
        function() { pause(900) },
        function() {
            var f = windowOf("file")
            same(f.file.path.split("/").pop(), "notes.txt", "that file")
            check(apart(f), "clear of the terminal's: " + [from.x, from.y, from.width, from.height, f.x, f.y, f.width, f.height].join())
            same(app.dashboardPanels.length, 3, "three windows")
            same(inPage("return document.querySelectorAll('.n.windowed').length"), "3", "three cards marked")
        }
    ]
}
