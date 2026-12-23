// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// In full screen, with no title bar, the tab sidebar's top bar shows the
// window bar's buttons: there too the Dashboard button stands right of the
// sidebar button, as far from it as the buttons on the right are from each
// other, as high and on the same row, and is no longer among the buttons on
// the right, none of which lies over it. Offscreen, so that no window of the
// Mac's goes full screen, where a window in full screen keeps its title bar's
// room: the window's content is put at its top, as the Mac's full screen puts
// it (TerminalWindow.titleBarHeight, its content's y). As wide as the tab
// sidebar goes, the top bar holds all its buttons; at its default width and
// at its narrowest, those on the right that do not fit right of the
// Dashboard button leave from their right end, a » at its end, none over
// another or out of the bar, and the » menu has a row for each thing the
// buttons left out do, as the menu bar names it, the web button's menu held
// down among them, and no other: its New Tab, Split Right, Block Ads and
// Trackers and Clear Browsing Data… do so. No press is tried: offscreen, the window's own menu
// bar, which the Mac draws apart, lies over the top bar; the » is clicked as
// a press would, and its rows triggered as a choice would. The top bar, and
// the » menu open, are drawn into PICTURES, when set. bar has the title bar.
import QtQuick
DashboardDriver {
    id: t
    readonly property string pictures: probe.env("PICTURES")

    function shown(win, symbol) {
        return all(win.contentItem.parent, function(i) { return i.symbol === symbol && i.lit !== undefined && i.visible }, true)[0] || null
    }
    function edges(i) { var p = i.mapToItem(null, 0, 0); return { x: p.x, y: p.y, right: p.x + i.width, bottom: p.y + i.height } }
    function near(a, b, what) { return check(Math.abs(a - b) <= 0.5, what + (Math.abs(a - b) <= 0.5 ? "" : ": " + a + " / " + b)) }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/bar-" + name + ".png"
        shown(a, "sidebar.left").parent.grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    /// The » menu open, the top of the window under it as it is drawn.
    function pictureOfMenu(name) {
        if (pictures === "") return
        var path = pictures + "/bar-" + name + ".png"
        check(probe.pictureOfWindow(a, 0, 0, 560, 420, path), "drawn: " + path)
    }
    /// The buttons on the right of the top bar, its row: the bell's.
    function trailing() {
        var bell = all(shown(a, "sidebar.left").parent, function(i) { return i.symbol === "bell" }, true)[0]
        return bell ? bell.parent : null
    }
    function more() { var row = trailing(); return row ? all(row, function(i) { return i.symbol === "chevron.right.2" }, true)[0] || null : null }
    function moreMenu() {
        var d = more() ? more().data : []
        for (var i = 0; i < d.length; i++) if (d[i].popup !== undefined && d[i].itemAt !== undefined) return d[i]
        return null
    }
    /// The rows of the » menu shown, by their text.
    function moreRows() {
        var m = moreMenu(), rows = []
        for (var i = 0; m && i < m.count; i++) {
            var it = m.itemAt(i)
            if (it && it.visible && it.text !== undefined && it.text !== "") rows.push(it.text)
        }
        return rows
    }
    /// What each button on the right does, as the » menu has it.
    readonly property var rowsOf: [["Next Tab Asking for Attention"], ["New File", "Open File…"],
                                   ["Split Right with Browser", "Block Ads and Trackers", "Clear Browsing Data…"],
                                   ["Split Right with Simulator", "Split Right with Android Simulator"], ["Lock Full Expand"],
                                   ["Split Right", "Split Down"], ["New Tab"]]
    /// At sidebar width `w`: the buttons on the right clear of the Dashboard
    /// button and within the top bar, nothing over any, and what each left
    /// out does in the » menu. A picture is taken as the top bar is next
    /// drawn: nothing changes before it is.
    function narrow(w) {
        return [
            function() { a.sidebarWidth = w; pause(400) },
            function() {
                same(tabsOf(a).sidebarVisibleWidth, w, "the tab sidebar " + w + " wide")
                var d = shown(a, "crtplus.dashboard"), bar = d.parent, row = trailing(), ed = edges(d), er = edges(row)
                say("      at " + w + ": the buttons on the right from " + Math.round(er.x) + " to " + Math.round(er.right)
                    + ", the Dashboard button's right edge at " + Math.round(ed.right) + "; " + row._shown + " of 7 shown")
                check(ed.right + 8 <= er.x + 0.5, "at " + w + ": clear of the Dashboard button: " + ed.right + " to " + er.x)
                check(er.right <= w - 10 + 0.5 && er.bottom <= tabsOf(a).sidebarBarHeight + 0.5, "at " + w + ": within the top bar")
                var kids = [shown(a, "sidebar.left"), d].concat(all(row, function(i) { return i.symbol !== undefined && i.lit !== undefined && i.visible && i.width > 0 })
                    .filter(function(i) { var p = i.parent; while (p && p !== row) { if (!p.visible) return false; p = p.parent } return true }))
                for (var i = 0; i < kids.length; i++) {
                    var m = kids[i].mapToItem(bar, kids[i].width / 2, kids[i].height / 2), at = bar.childAt(m.x, m.y)
                    while (at && at !== kids[i] && at.childAt) { var q = kids[i].mapToItem(at, kids[i].width / 2, kids[i].height / 2); var n = at.childAt(q.x, q.y); if (!n) break; at = n }
                    same(at, kids[i], "at " + w + ": nothing over " + kids[i].symbol)
                    if (i > 0) check(edges(kids[i - 1]).right <= edges(kids[i]).x + 0.5, "at " + w + ": " + kids[i].symbol + " clear of the one before")
                }
                var hidden = [], wanted = []
                for (var g = 0; row._buttons && g < 7; g++) {
                    if (!row._buttons[g].visible) { hidden.push(g); wanted = wanted.concat(rowsOf[g]) }
                }
                check(hidden.length > 0 && hidden[0] === row._shown && hidden[hidden.length - 1] === 6, "at " + w + ": those left out from the right end: " + hidden)
                check(!!more() && more().visible, "at " + w + ": the »")
                if (more()) same(edges(more()).right, er.right, "at " + w + ": the » at the end")
                t.wanted = wanted
                picture("full-" + w)
                pause(300)
            },
            function() { if (more()) { more().clicked(); until(function() { return moreMenu().opened }, "at " + w + ": the » menu open") } },
            function() { pause(300) },
            function() {
                if (!more()) return
                same(moreRows().join(" | "), t.wanted.join(" | "), "at " + w + ": the » menu's rows")
                var m = moreMenu(), widest = 0
                for (var i = 0; i < m.count; i++) if (m.itemAt(i).visible) widest = Math.max(widest, m.itemAt(i).implicitWidth)
                check(m.width >= widest + m.leftPadding + m.rightPadding, "at " + w + ": the » menu as wide as its widest row: " + m.width + ", " + widest)
                pictureOfMenu("full-" + w + "-more")
                moreMenu().close()
                until(function() { return !moreMenu().visible }, "at " + w + ": the » menu closed")
            }
        ]
    }
    property var wanted: []
    /// The row `text` of the » menu chosen: the menu opened, then the row
    /// clicked.
    function choose(text) {
        return [
            function() { more().clicked(); until(function() { return moreMenu().opened }, "the » menu open") },
            function() {
                var m = moreMenu(), i = 0
                while (i < m.count && !(m.itemAt(i).visible && m.itemAt(i).text === text)) i++
                check(i < m.count, "a row " + text)
                if (i < m.count) m.itemAt(i).click()
                until(function() { return !m.visible }, "the » menu closed by " + text)
            }
        ]
    }

    steps: [
        function() {
            a = app.windows[0]; a.width = 1300; a.height = 720; a.sidebarShown = true; a.sidebarWidth = 360
            probe.activate(a)
            until(function() { return ready(a, 0) && tabsOf(a).sidebarVisibleWidth > 100 && !!shown(a, "crtplus.dashboard") }, "the first shell, the tab sidebar shown")
        },
        function() {
            check(a.titleBarHeight > 0, "a title bar: " + a.titleBarHeight)
            a.fullscreen = true
            until(function() { return a.visibility === Window.FullScreen }, "full screen")
        },
        function() {
            a.contentItem.y = 0
            until(function() { return a.titleBarHeight === 0 && tabsOf(a).sidebarBarHeight > 0 }, "no title bar")
        },
        function() { pause(400) },
        function() {
            check(tabsOf(a).sidebarBarHeight > 0, "the tab sidebar's top bar: " + tabsOf(a).sidebarBarHeight)
            var s = shown(a, "sidebar.left"), d = shown(a, "crtplus.dashboard"), plus = shown(a, "plus")
            check(!!s && !!d && !!plus, "the sidebar, Dashboard and + buttons shown")
            var es = edges(s), ed = edges(d), trailing = plus.parent
            var gap = edges(trailing.children[1]).x - edges(trailing.children[0]).right
            check(ed.x > es.x, "right of the sidebar button: " + es.x + " then " + ed.x)
            near(ed.x - es.right, gap, "next to it, as far as the buttons on the right are apart (" + gap + ")")
            near(ed.y, es.y, "on its row")
            near(d.height, s.height, "as high")
            check(ed.bottom <= tabsOf(a).sidebarBarHeight + 0.5, "within the top bar")
            check(ed.right + 8 <= edges(trailing).x, "clear of the buttons on the right: " + ed.right + " to " + edges(trailing).x)
            same(all(a.contentItem.parent, function(i) { return i.symbol === "crtplus.dashboard" && i.visible }).length, 1, "one shown")
            same(all(trailing, function(i) { return i.symbol === "crtplus.dashboard" }).length, 0, "none among the buttons on the right")
            check(ed.x >= 0 && ed.right <= 360, "within the tab sidebar")
            var bar = s.parent, mid = d.mapToItem(bar, d.width / 2, d.height / 2)
            same(bar.childAt(mid.x, mid.y), d, "nothing of the top bar over it")
            picture("full-360")
            pause(300)
        },
        function() {
            same(trailing()._shown, 7, "at 360: all 7 shown")
            check(!more() || !more().visible, "at 360: no »")
            pause(10)
        }
    ].concat(narrow(240), narrow(180), [
        function() { t.tabsWere = tabsOf(a).tabsModel.count; pause(10) }
    ], choose("New Tab"), [
        function() { until(function() { return tabsOf(a).tabsModel.count === t.tabsWere + 1 }, "its New Tab: a tab more") },
        function() { until(function() { return ready(a, tabsOf(a).tabsModel.count - 1) }, "the new tab's shell") },
        function() { t.panesWere = leaves(a, tabsOf(a).currentIndex).length; pause(10) }
    ], choose("Split Right"), [
        function() { until(function() { return leaves(a, tabsOf(a).currentIndex).length === t.panesWere + 1 }, "its Split Right: a pane more") },
        function() {
            t.adsWere = app.appSettings.browserBlockAds
            nativeAlert.answerWith(false, 0, "")
            nativeAlert.taken()
            pause(10)
        }
    ], choose("Block Ads and Trackers"), [
        function() { until(function() { return app.appSettings.browserBlockAds === !t.adsWere }, "its Block Ads and Trackers: " + (t.adsWere ? "off" : "on")) },
        function() {
            var m = moreMenu(), row = null
            for (var i = 0; i < m.count; i++) if (m.itemAt(i).text === "Block Ads and Trackers") row = m.itemAt(i)
            same(row.checked, !t.adsWere, "its row ticked as it is")
            pause(400)
        }
    ], choose("Block Ads and Trackers"), [
        function() { until(function() { return app.appSettings.browserBlockAds === t.adsWere }, "and back") }
    ], choose("Clear Browsing Data…"), [
        function() { until(function() { return nativeAlert.taken().indexOf("Clear Browsing Data?") >= 0 }, "its Clear Browsing Data…: asked first") }
    ])
    property bool adsWere: false
    property int tabsWere: 0
    property int panesWere: 0
}
