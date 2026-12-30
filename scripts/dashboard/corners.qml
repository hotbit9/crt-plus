// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The frame of a terminal in the Dashboard's window (DashboardPanel), dragged by
// its corners as a pane's is (FrameCorners): thicker, rounder with Command
// held, and the profile's again after a double click, each the pane's own. A
// press on the screen inside changes nothing. The same on an AI tool's Chat
// View there with Settings' Chat Frame round it. And a pane's own, which
// takes the keyboard to that pane. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    patience: 15000
    readonly property string pictures: probe.env("PICTURES")
    readonly property string aiId: "0c0c0c0c-aaaa-4bbb-8ccc-eeeeeeeeeeee"
    property var shell: null
    property var ai: null
    property var was: null
    property real side: 0
    property real radius: 0

    readonly property var panel: app.dashboardPanel
    /// The corners dragged: the window's, or with `pane` set that pane's own.
    property var pane: null
    readonly property var win: pane ? a : panel
    readonly property var corners: !win ? null
        : all(pane || panel.contentItem, function(i) { return i.ownRadius !== undefined && i.cornerAt !== undefined }, true)[0] || null
    function own(leaf) { var p = leaf.paneProfileSettings, c = leaf.terminal; return [p.paneFrameSize, p.paneScreenRadius, c.chatFrameSize, c.chatFrameRadius] }
    /// Drags the frame's corner, by (dx, dy), Command held with `keys` 8.
    function dragCorner(right, bottom, dx, dy, keys) {
        var f = corners.frame, p = corners.mapToItem(null, right ? f.right - f.side / 2 : f.left + f.side / 2, bottom ? f.bottom - f.ends / 2 : f.top + f.ends / 2)
        probe.dragInView(win, p.x, p.y, p.x + dx, p.y + dy, 8, 0, keys)
    }
    function doubleClickCorner() {
        var f = corners.frame, p = corners.mapToItem(null, f.right - f.side / 2, f.bottom - f.ends / 2)
        probe.clickInView(win, p.x, p.y, false, 0, 2)
    }
    function picture(name) { if (pictures) probe.pictureOfWindow(win, 0, 0, win.width, win.height, pictures + "/corners-" + name + ".png") }
    /// Thicker, rounder and back, with `at` where its Size is in own(leaf).
    function dragged(leaf, at, name) {
        return [
            function() {
                until(function() { return corners && corners.frame && corners.frame.side > 6 }, name + ": a frame to drag")
            },
            function() { pause(500) },
            function() {
                was = own(leaf); side = corners.frame.side; radius = corners.frame.radius
                same(was[at] + "," + was[at + 1], "-1,-1", name + ": none of its own")
                dragCorner(true, true, -14, -14, 0)
                until(function() { return corners.frame.side > side + 8 }, name + ": thicker, dragged inwards")
            },
            function() {
                check(own(leaf)[at] > 0, name + ": a Size of the pane's own")
                same(own(leaf)[at + 1], -1, name + ": and no Radius")
                side = corners.frame.side; radius = corners.frame.radius
                dragCorner(false, true, 12, -12, 8)
                until(function() { return corners.frame.radius > radius + 8 }, name + ": rounder, with Command held")
            },
            function() {
                same(Math.abs(corners.frame.side - side) < 0.01, true, name + ": as thick as it was")
                picture(name); pause(500)
            },
            function() {
                var now = JSON.stringify(own(leaf)), p = corners.mapToItem(null, corners.width / 2, corners.height / 2)
                probe.dragInView(win, p.x, p.y, p.x + 30, p.y + 20, 5)
                same(JSON.stringify(own(leaf)), now, name + ": a drag on the screen changes nothing")
                pause(600)
            },
            function() { doubleClickCorner(); until(function() { return JSON.stringify(own(leaf)) === JSON.stringify(was) }, name + ": the profile's or Settings' again") }
        ]
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1300; a.height = 820; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "one beside it") },
        function() {
            ai = leaves(a, 0)[0]; shell = leaves(a, 0)[1]
            ai.paneProfileSettings._frameSize = 0.3; shell.paneProfileSettings._frameSize = 0.3
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 300\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.repliesEligible && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool")
        },
        function() { tabsOf(a).dashboardShown = true; until(function() { return dash(a) && dash(a).isOpen && inPage("return " + cardOfPane(shell) + " ? 1 : 0") === "1" }, "the Dashboard") },
        function() { dash(a).openBeside(a, shell); until(function() { return panel && panel.visible && panel.terminal === shell.terminal }, "its window on the shell") }
    ].concat(later("shell", 0, "terminal"), [
        function() { app.appSettings.chatFrameSize = 0.3; app.appSettings.chatFrameRadius = 0.1; ai.terminal.repliesEffects = false; ai.terminal.repliesOnly = true
            dash(a).openBeside(a, ai); until(function() { return panel.terminal === ai.terminal && panel.chatShown && !ai.terminal.repliesProfileFramed }, "its window on the AI tool's Chat View") }
    ], later("ai", 2, "chat"), [
        function() { panel.close(); tabsOf(a).dashboardShown = false; pause(1200) },
        function() { probe.activate(a); shell._rootPane().focusPane(ai); pane = shell; pause(300) }
    ], later("shell", 0, "a pane"), [
        function() { check(shell.isFocused, "its corner pressed, the pane has the keyboard") }
    ])
    /// dragged() of a pane known only once the steps run.
    function later(which, at, name) {
        return dragged(null, at, name).map(function(step, i) { return function() { dragged(t[which], at, name)[i]() } })
    }
}
