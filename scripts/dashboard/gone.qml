// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The Dashboard when the process of its page ends, as in a crash: the page is
// loaded again with what it showed, once for each time the Dashboard is shown,
// and not over and over. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    property int was: 0
    function end(what) { was = probe.dashboardProcess(a); check(probe.endDashboardProcess(a), what) }
    /// The page is there, in another process than before, with the AI tool's
    /// card. Not asked while it is gone: a script would start a process for it.
    function again() {
        var now = probe.dashboardProcess(a)
        return now > 0 && now !== was
               && inPage("return [...document.querySelectorAll('#groups .n.ai')].map(e => e.dataset.id).join()") === leaves(a, 0)[0].terminal.dashboardId
    }
    function hide() { tabsOf(a).toggleDashboard(); until(function() { return !dash(a).shown }, "the Dashboard closed") }
    function show() { tabsOf(a).toggleDashboard(); until(function() { return dash(a).shown }, "the Dashboard again") }
    steps: [
        function() { a = app.windows[0]; a.width = 1000; a.height = 600; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            type(leaves(a, 0)[0], "ARGV0=claude cat\n")
            until(function() { return leaves(a, 0)[0].terminal.aiRunning }, "an AI tool")
        },
        function() { tabsOf(a).toggleDashboard(); until(function() { return dash(a) && dash(a).shown && again() }, "the Dashboard, with it") },
        function() { end("its page's process ends"); until(again, "loaded again, with what it showed") },
        function() { end("it ends once more"); pause(2000) },
        function() { same(probe.dashboardProcess(a), 0, "not loaded a second time"); hide() },
        function() { pause(300) },
        function() { same(probe.dashboardProcess(a), 0, "nor while closed"); show() },
        function() { until(again, "but as it is next shown") },
        function() { end("it ends again"); pause(2000) },
        function() { same(probe.dashboardProcess(a), 0, "that was its one time"); hide() },
        show,
        function() { until(again, "there again") },
        hide,
        show,
        function() { end("one that has lasted until it was shown anew ends"); until(again, "loaded again at once") }
    ]
}
