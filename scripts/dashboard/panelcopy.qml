// Copyright (c) 2027 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Text picked with a drag and copied, in a terminal in the Dashboard's window
// (SessionView): with its menu's Copy, and with Edit > Copy. A drag picks after
// its menu was open as before: the Mac keeps from the view the release of the
// button that opened it. What is picked while a program redraws its rows stays
// picked, and is copied also once other text has taken its place. What a
// program that has the mouse picks itself is copied too (OSC 52), and only when
// asked for. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    property var shell: null
    property var from: null
    function view() { return from ? all(from.contentItem, function(i) { return i.onlooker === true && i.fontMetrics !== undefined }, true)[0] || null : null }
    /// Its row on the screen again, nothing picked, nothing copied.
    function afresh() {
        type(shell, "clear; print alpha beta gamma delta\n")
        probe.clearClipboard()
        pause(600)
    }
    function drag() {
        var v = view(), y = v.fontMetrics.height * .5 + 1
        var p = v.mapToItem(null, 1, y), q = v.mapToItem(null, 10 * v.fontMetrics.width + 1, y)
        probe.activate(from)
        probe.dragInView(from, p.x, p.y, q.x, q.y, 6)
        pause(200)
    }
    /// The program in the shell draws its row again and again, then another in its place.
    function redraws() {
        type(shell, "clear; for i in {1..60}; do printf '\\e[H\\e[2Kalpha beta gamma delta'; sleep .05; done; printf '\\e[H\\e[2Kother words'; sleep 9\n")
        probe.clearClipboard()
        pause(900)
    }
    function mouse(what, column) { view()["simulateMouse" + what]((column + .1) * view().fontMetrics.width, view().fontMetrics.height * .5, what === "Move" ? 0 : 1, what === "Release" ? 0 : 1, 0) }
    function openMenu() {
        var v = view(), p = v.mapToItem(null, 3 * v.fontMetrics.width, v.fontMetrics.height * .5 + 1)
        probe.contextClickInView(from, p.x, p.y, false)
        pause(400)
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the shell") },
        function() { pause(1000) },   // the window at its size, its screen with it
        function() { shell = leaves(a, 0)[0]; type(shell, "PS1='$ '\n"); pause(300) },
        function() { afresh() },
        function() { tabsOf(a).toggleDashboard(); until(function() { return dash(a) && dash(a).shown && inPage("return " + cardOfPane(shell) + " ? 1 : 0") === "1" }, "the Dashboard") },
        function() { pause(500) },
        function() {
            dash(a).asked({ "do": "chat", id: shell.terminal.dashboardId, x: 300, y: 200, w: 160, h: 52, right: 1100 })
            until(function() { from = app.dashboardPanels.filter(function(p) { return p.kind === "terminal" && p.visible })[0] || null; return !!from && !!view() && view().width > 50 }, "the window on the shell")
        },
        function() { pause(900) },
        function() { drag() },
        function() { same(view().selectedText(), "alpha beta", "a drag picks"); openMenu() },
        function() { check(probe.chooseInMenu("Copy"), "its menu's Copy"); pause(300) },
        function() { same(probe.clipboardText(), "alpha beta", "copies it"); afresh() },
        function() { same(view().selectedText(), "", "nothing picked"); drag() },
        function() { same(view().selectedText(), "alpha beta", "a drag picks after its menu too"); check(["off", "none"].indexOf(probe.chooseInMenuBar("Edit", "Copy")) < 0, "Edit > Copy"); pause(300) },
        function() { same(probe.clipboardText(), "alpha beta", "copies it"); redraws() },
        function() { mouse("Press", 0); mouse("Move", 3); pause(300) },
        function() { mouse("Move", 10); mouse("Release", 10); same(view().selectedText(), "alpha beta", "a drag goes on over rows being redrawn"); pause(400) },
        function() {
            same(view().selectedText(), "alpha beta", "still picked")
            if (probe.env("PICTURES")) probe.pictureOfWindow(from, 0, 0, from.width, from.height, probe.env("PICTURES") + "/panelcopy-redrawn.png")
            pause(3000)
        },
        function() { openMenu() },
        function() { check(probe.chooseInMenu("Copy"), "other text in its place: its menu's Copy"); pause(300) },
        function() {
            same(probe.clipboardText(), "alpha beta", "copies what was picked")
            type(shell, "\x03")
            probe.clearClipboard()
            type(shell, "clear; printf '\\e]52;c;dW5hc2tlZA==\\a\\e[?1049h\\e[?1000h\\e[?1006hits own'; sleep 3; printf '\\e]52;c;?\\a\\e]52;c;cGlja2VkIGjDqXJl\\a'; sleep 9\n")
            pause(1200)
        },
        function() { same(view().terminalUsesMouse, true, "a program with the mouse"); same(view().selectedText(), "", "what one without it gave is not taken"); pause(2800) },
        function() { same(probe.clipboardText(), "", "what the program picked is not put on the clipboard"); openMenu() },
        function() { check(probe.chooseInMenu("Copy"), "its menu's Copy"); pause(300) },
        function() { same(probe.clipboardText(), "picked h\u00e9re", "copies it") }
    ]
}
