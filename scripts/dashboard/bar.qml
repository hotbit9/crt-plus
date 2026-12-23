// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The window bar's Dashboard button stands right of the sidebar button, as
// far from it as the buttons on the right are from each other, as high and on
// the same row, and is no longer among the buttons on the right; the
// window's title starts past it. So in the title bar, with the tab sidebar
// hidden and shown, in light and in dark, as the window's color sets, the
// Mac's appearance either. A click of the person's on it opens
// the Dashboard and lights it, another closes it; it keeps its badge, its
// tooltip's text with ⌃⌘D, its look as the pointer is over it, and its
// description for VoiceOver. The title bar is drawn into PICTURES, when set. cocoa only:
// fullbar has the tab sidebar's top bar, which shows the buttons in full
// screen.
import QtQuick
DashboardDriver {
    id: t
    readonly property string pictures: probe.env("PICTURES")
    property string windowWas: ""

    /// The button with `symbol` that `win` shows; null for none.
    function shown(win, symbol) {
        return all(win.contentItem.parent, function(i) { return i.symbol === symbol && i.lit !== undefined && i.visible }, true)[0] || null
    }
    function edges(i) { var p = i.mapToItem(null, 0, 0); return { x: p.x, y: p.y, right: p.x + i.width, bottom: p.y + i.height } }
    function near(a, b, what) { return check(Math.abs(a - b) <= 0.5, what + (Math.abs(a - b) <= 0.5 ? "" : ": " + a + " / " + b)) }
    function titleBar() { return shown(a, "sidebar.left").parent }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/bar-" + name + ".png"
        titleBar().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }

    /// Where the Dashboard button is, as `at` has the window.
    function besideSidebar(at) {
        var s = shown(a, "sidebar.left"), d = shown(a, "crtplus.dashboard"), plus = shown(a, "plus")
        check(!!s && !!d && !!plus, "the sidebar, Dashboard and + buttons shown" + at)
        var es = edges(s), ed = edges(d), trailing = plus.parent
        // The buttons on the right: the bell and the file button, the first two.
        var gap = edges(trailing.children[1]).x - edges(trailing.children[0]).right
        check(ed.x > es.x, "right of the sidebar button" + at + ": " + es.x + " then " + ed.x)
        near(ed.x - es.right, gap, "next to it, as far as the buttons on the right are apart (" + gap + ")" + at)
        near(ed.y, es.y, "on its row" + at)
        near(d.height, s.height, "as high" + at)
        same(all(a.contentItem.parent, function(i) { return i.symbol === "crtplus.dashboard" && i.visible }).length, 1, "one shown" + at)
        same(all(trailing, function(i) { return i.symbol === "crtplus.dashboard" }).length, 0, "none among the buttons on the right" + at)
        var title = all(titleBar(), function(i) { return i.elide === Text.ElideRight && i.text === a.title }, true)[0]
        check(!!title && edges(title).x >= ed.right + 8 - 0.5, "the title past it" + at + ": " + (title ? edges(title).x : "none") + " from " + ed.right)
        return d
    }

    steps: [
        function() {
            a = app.windows[0]; a.width = 1300; a.height = 720; a.sidebarShown = false
            probe.activate(a)
            windowWas = String(a.contentItem.parent.palette.window)
            a.contentItem.parent.palette.window = "#ececec"
            until(function() { return ready(a, 0) && !!shown(a, "crtplus.dashboard") }, "the first shell")
        },
        function() { pause(400) },
        function() {
            check(a.titleBarHeight > 0, "a title bar: " + a.titleBarHeight)
            same(tabsOf(a).isDark, false, "in light")
            var d = besideSidebar(", the sidebar hidden, in light")
            same(d.width, Math.max(20, Math.round(all(d, function(i) { return i.paintedWidth !== undefined && i.source !== undefined }, true)[0].paintedWidth) + 12),
                 "its glyph and 6 each side, as every button of the bar")
            check(d._tipText.indexOf("Dashboard") >= 0 && d._tipText.endsWith("(\u2303\u2318D)"), "its tooltip with ⌃⌘D: " + d._tipText)
            same(d.Accessible.description, d.waiting === 0 ? "" : d.waiting === 1 ? "1 agent needs you" : d.waiting + " agents need you",
                 "described for VoiceOver by its count")
            var badge = all(d, function(i) { return i.count !== undefined && i.textColor !== undefined }, true)[0]
            check(!!badge && badge.count === d.waiting && String(badge.color) === "#ffb020", "its badge, the count of AI tools that need the person")
            picture("hidden-light")
        },
        function() { pause(300) },
        function() {
            // A click of the person's in its middle.
            var d = shown(a, "crtplus.dashboard"), at = d.mapToItem(null, d.width / 2, d.height / 2)
            check(!d.lit && !tabsOf(a).dashboardShown, "the Dashboard closed, the button not lit")
            probe.clickInView(a, at.x, at.y, false, 0, 1)
            until(function() { return tabsOf(a).dashboardShown && !!dash(a) && dash(a).visible }, "the Dashboard open, from a click on the button")
        },
        function() { pause(600) },
        function() {
            var d = shown(a, "crtplus.dashboard")
            check(d.lit, "the button lit")
            say("      its glyph: " + all(d, function(i) { return i.paintedWidth !== undefined && i.source !== undefined }, true)[0].source)
            besideSidebar(", the Dashboard open")
            picture("open-light")
            var at = d.mapToItem(null, d.width / 2, d.height / 2)
            probe.clickInView(a, at.x, at.y, false, 0, 1)
            until(function() { return !tabsOf(a).dashboardShown }, "the Dashboard closed, from another click")
        },
        function() { pause(600) },
        function() {
            check(!shown(a, "crtplus.dashboard").lit, "the button not lit")
            a.sidebarShown = true
            until(function() { return tabsOf(a).sidebarVisibleWidth > 100 }, "the tab sidebar shown")
        },
        function() { pause(400) },
        function() {
            besideSidebar(", the sidebar shown, in light")
            picture("shown-light")
            // The pointer over it: the hover look of every button of the bar.
            var d = shown(a, "crtplus.dashboard"), at = d.mapToItem(null, d.width / 2, d.height / 2)
            probe.mouse(a, 1, at.x, at.y)
            until(function() { return d.hovered }, "the pointer over it")
        },
        function() {
            var d = shown(a, "crtplus.dashboard")
            check(String(d.background.color) !== "#00000000", "lit under the pointer: " + d.background.color)
            probe.mouse(a, 1, 600, 400)
            a.contentItem.parent.palette.window = "#1e1e1e"
            pause(400)
        },
        function() {
            same(tabsOf(a).isDark, true, "in dark")
            besideSidebar(", the sidebar shown, in dark")
            picture("shown-dark")
            a.sidebarShown = false
            until(function() { return tabsOf(a).sidebarVisibleWidth === 0 }, "the tab sidebar hidden")
        },
        function() { pause(400) },
        function() {
            besideSidebar(", the sidebar hidden, in dark")
            picture("hidden-dark")
            pause(300)
        },
        function() { a.contentItem.parent.palette.window = windowWas }
    ]
}
