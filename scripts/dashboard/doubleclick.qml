// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A double click on a card of the Dashboard goes to its pane, in another tab
// too, and closes the Dashboard: also where the first click puts the card's
// round button under the second. One on the background, a click after another
// on a different card, and one on the round button go nowhere. One click on
// another card picks it too while the window that button opened has the
// keyboard. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    patience: 15000
    property var page: null
    property string one: ""
    property string two: ""
    readonly property bool open: !!a && !!dash(a) && dash(a).isOpen
    function there(id) { return open && inPage("return " + card(id) + " ? 1 : 0") === "1" }
    /// The person's double click at `at`, the page having drawn between its two.
    function twice(at) {
        probe.clickDashboard(a, at[0], at[1])
        pause(120)
        then(function() { probe.clickDashboard(a, at[0], at[1], 2) })
    }
    property var _then: null
    function then(what) { _then = what }
    /// Its second click, a step of its own.
    function second() { _then(); _then = null }
    function corner(id) { return JSON.parse(inPage("const r = " + card(id) + ".getBoundingClientRect(); return JSON.stringify([r.right - 6, r.top + 6])")) }
    function show() { tabsOf(a).dashboardShown = true; tabsOf(a).showDashboardView("all") }

    steps: [
        function() { a = app.windows[0]; a.width = 1300; a.height = 820; probe.activate(a); until(function() { return ready(a, 0) }, "a shell") },
        function() {
            leaves(a, 0)[0].split(Qt.Horizontal, { paneKind: "browser", url: "data:text/html,<title>N</title>page" })
            page = leaves(a, 0)[1].browser
            tabsOf(a).addTab()
            until(function() { return a.tabCount === 2 && ready(a, 1) && !page.loading }, "a page beside it, and a second tab")
        },
        function() { one = leaves(a, 0)[0].terminal.dashboardId; two = leaves(a, 1)[0].terminal.dashboardId; show(); until(function() { return there(one) && there(two) && there(page.browserId) }, "the Dashboard, with their cards") },
        function() { pause(1000) },
        // ---- go nowhere
        function() { twice(JSON.parse(inPage("const r = document.getElementById('canvas').getBoundingClientRect(); return JSON.stringify([r.left + 12, r.bottom - 12])"))) },
        second,
        function() { pause(500) },
        function() { check(open, "on the background: nothing"); click(card(one)); pause(300) },
        function() { click(card(two)); pause(500) },
        function() { check(open, "a click on one card and then another: the Dashboard stays"); twice(middleOf("document.getElementById('qbtn')")) },
        second,
        function() { until(function() { return !!app.dashboardPanel }, "on the round button: its window") },
        function() { check(open, "and the Dashboard stays"); probe.activate(app.dashboardPanel); until(function() { return app.dashboardPanel.active && !a.active }, "that window has the keyboard") },
        function() { var at = middleOf(card(one)); probe.clickDashboardBehind(a, at[0], at[1]); pause(500) },
        function() {
            same(inPage("return [...document.querySelectorAll('.n.picked')].map(e => e.dataset.id).join()"), one, "one click on another card: picked")
            check(!!app.dashboardPanel, "that window stays")
            app.dashboardPanel.close()
            pause(500)
        },
        // ---- go to the pane
        function() { probe.activate(a); twice(middleOf(card(one))) },
        second,
        function() { until(function() { return !open }, "on a card: the Dashboard closes") },
        function() { check(tabsOf(a).currentIndex === 0 && leaves(a, 0)[0].isFocused, "on its pane, in its tab"); show(); until(function() { return there(page.browserId) }, "the Dashboard again") },
        function() { pause(1000) },
        function() { twice(corner(page.browserId)) },
        second,
        function() { until(function() { return app.dashboardPanel && app.dashboardPanel.page === page }, "on the corner of a page's card, where its button is under the pointer: its window") },
        function() { check(open, "the Dashboard stays"); app.dashboardPanel.close(); until(function() { return !app.dashboardPanel && there(two) }, "closed") },
        function() { pause(1000) },
        function() { twice(middleOf(card(two))) },
        second,
        function() { until(function() { return !open && tabsOf(a).currentIndex === 1 }, "on a card of the other tab: there") }
    ]
}
