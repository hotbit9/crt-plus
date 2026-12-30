// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane made from the Dashboard, its tab under it: its terminal has its
// pane's size at once, as with the tab in sight, and so do the panes made room
// for it; the Dashboard closing changes none of them. The Dashboard's window
// turned from one terminal to another shows that other one, and what is typed
// there goes to it alone. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    property var sizes: []
    function grids() { return leaves(a, 0).map(function(l) { var g = l.terminal.grid(); return g.columns + "x" + g.rows }) }
    function roomy() { return leaves(a, 0).every(function(l) { var g = l.terminal.grid(); return g.inView > 5 && g.rows > 5 }) }
    function view() { return app.dashboardPanel ? all(app.dashboardPanel.contentItem, function(i) { return i.onlooker === true && i.fontMetrics !== undefined }, true)[0] || null : null }
    function shows(leaf) { var v = view(); return !!v && v.session === session(leaf) }
    function screenOf(leaf) { return leaf.terminal.recentText(leaf.terminal.screenLines()) }
    /// `word` typed in the window, on the screen of `leaf` and of no other.
    function typeThere(word) {
        probe.activate(app.dashboardPanel)
        until(function() { return app.dashboardPanel.active && view().activeFocus }, "the window with the keyboard")
        typed = word
    }
    property string typed: ""
    function goesTo(leaf) {
        for (var i = 0; i < typed.length; i++) probe.keyTyped(app.dashboardPanel, typed[i], 0)
        until(function() { return screenOf(leaf).indexOf(typed) >= 0 }, "\"" + typed + "\" typed there, in its pane")
    }
    function alone(leaf) {
        same(leaves(a, 0).filter(function(l) { return l !== leaf && screenOf(l).indexOf(typed) >= 0 }).length, 0, "and in no other")
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1300; a.height = 760; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { tabsOf(a).toggleDashboard(); until(function() { return dash(a) && dash(a).shown && dash(a).nativeOpacity === 1 }, "the Dashboard") },
        function() { app.addPaneTo(tabsOf(a).tabIdAt(0)); until(function() { return leaves(a, 0).length === 2 && leaves(a, 0).every(function(l) { return pid(l) > 0 }) }, "a second pane") },
        function() { app.addPaneTo(tabsOf(a).tabIdAt(0)); until(function() { return leaves(a, 0).length === 3 && leaves(a, 0).every(function(l) { return pid(l) > 0 }) }, "a third") },
        function() { pause(600) },
        function() {
            sizes = grids()
            check(roomy(), "each terminal with its pane's size, under the Dashboard: " + sizes.join())
            // Its columns: a shell at its prompt is told of rows alone with its
            // next command (Session::shouldDeferResizeCommit).
            same(leaves(a, 0).map(function(l) { return probe.run("stty size < /dev/$(ps -o tty= -p " + pid(l) + " | tr -d ' ')").trim().split(" ")[1] }).join(),
                 sizes.map(function(g) { return g.split("x")[0] }).join(), "and its program told")
            dash(a).openBeside(a, leaves(a, 0)[1])
            until(function() { return shows(leaves(a, 0)[1]) }, "the window on the second")
        },
        function() { dash(a).openBeside(a, leaves(a, 0)[2]); until(function() { return shows(leaves(a, 0)[2]) }, "turned to the third: its terminal") },
        function() { typeThere("third") },
        function() { goesTo(leaves(a, 0)[2]) },
        function() { alone(leaves(a, 0)[2]) },
        function() { dash(a).openBeside(a, leaves(a, 0)[0]); until(function() { return shows(leaves(a, 0)[0]) }, "and to the first") },
        function() { typeThere("first") },
        function() { goesTo(leaves(a, 0)[0]) },
        function() { alone(leaves(a, 0)[0]) },
        function() { app.dashboardPanel.shut(); probe.activate(a); tabsOf(a).toggleDashboard(); until(function() { return !tabsOf(a).dashboardShown && dash(a).nativeOpacity === 0 }, "the Dashboard closed") },
        function() { pause(600) },
        function() { same(grids().join(), sizes.join(), "the same sizes in sight") }
    ]
}
