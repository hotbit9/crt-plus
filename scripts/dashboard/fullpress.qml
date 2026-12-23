// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The tab sidebar's top bar, as full screen shows it, pressed as the person
// presses it: each click the Mac's, handed to the window's view. A window of
// the Mac's here, not full screen, which would move it to a Space of its own:
// its content put at its top, as the Mac's full screen puts it
// (TerminalWindow.titleBarHeight, its content's y), the menu bar the Mac's
// own, apart from the window (fullbar, offscreen, has the window's over the
// top bar). Each button shown does what it does: the sidebar button hides
// the tab sidebar, the Dashboard button shows the Dashboard and hides it
// again, the bell goes to the tab asking, the editor and simulator buttons
// open their menus, the web button splits with a web page, the expand lock
// locks and unlocks, the split buttons split and + makes a tab. With the
// tab sidebar at its narrowest, the » opens its menu, and each of its rows
// does what it says: Split Right with Browser, Block Ads and Trackers (and
// back), Clear Browsing Data… (asked, and not done), Lock Full Expand (and
// Unlock), Split Right, Split Down and New Tab; and the editor button's New
// File. Its Open File… and the » menu's two simulator rows would open the
// Mac's Open panel or start a device of this Mac's: each is pressed, the
// press then taken off it and let go out of the menu, and is pressed by
// it.
import QtQuick
DashboardDriver {
    id: t

    /// The top bar's button with `symbol`, shown: the title bar's, of no
    /// height, is not.
    function bar(symbol) {
        var all_ = all(a.contentItem.parent, function(i) { return i.symbol === symbol && i.lit !== undefined && i.visible && i.width > 0 && i.height > 0 })
        for (var k = 0; k < all_.length; k++) {
            var p = all_[k].mapToItem(null, 0, 0)
            if (p.y >= 0 && p.y + all_[k].height <= tabsOf(a).sidebarBarHeight + 0.5) return all_[k]
        }
        return null
    }
    function middle(item) { return item.mapToItem(null, item.width / 2, item.height / 2) }
    /// The person's click in the middle of `item`, in its own window.
    function press(item) {
        var p = middle(item)
        probe.clickInView(probe.windowOf(item), p.x, p.y, false, 0, 1)
    }
    /// A button of the top bar, found and clicked: false, said, when it is not
    /// there.
    function pressBar(symbol) {
        var b = bar(symbol)
        check(!!b, "the top bar's " + symbol + " shown")
        if (!b) return false
        var p = middle(b)
        say("      press " + symbol + " at " + Math.round(p.x) + "," + Math.round(p.y))
        press(b)
        return true
    }
    function menuOf(button) {
        var d = button ? button.data : []
        for (var i = 0; i < d.length; i++) if (d[i].popup !== undefined && d[i].itemAt !== undefined) return d[i]
        return null
    }
    function rowOf(menu, text) {
        for (var i = 0; menu && i < menu.count; i++) {
            var it = menu.itemAt(i)
            if (it && it.visible && it.text === text) return it
        }
        return null
    }
    function panes() { return leaves(a, tabsOf(a).currentIndex).length }

    /// The button with `symbol` pressed, then its menu's row `text`: what it
    /// does checked by `done`.
    function choose(symbol, text, done, what) {
        return [
            function() {
                check(pressBar(symbol), symbol)
                until(function() { return !!menuOf(bar(symbol)) && menuOf(bar(symbol)).opened }, symbol + ": its menu open, pressed")
            },
            function() { pause(300) },
            function() {
                var m = menuOf(bar(symbol)), row = rowOf(m, text)
                check(!!row, "a row " + text)
                if (row) press(row)
                until(function() { return !m.visible }, symbol + ": its menu closed by a press on " + text)
            },
            function() { until(done, what) },
            function() { pause(400) }
        ]
    }
    /// The button with `symbol` pressed, then its menu's row `text` pressed,
    /// the press taken off it and let go out of the menu: pressed, and not
    /// chosen.
    function pressOnly(symbol, text) {
        return [
            function() {
                check(pressBar(symbol), symbol)
                until(function() { return !!menuOf(bar(symbol)) && menuOf(bar(symbol)).opened }, symbol + ": its menu open, pressed")
            },
            function() { pause(300) },
            function() {
                var m = menuOf(bar(symbol)), row = rowOf(m, text)
                check(!!row, "a row " + text)
                if (!row) return
                t.wasPressed = false
                t.row = row
                row.pressedChanged.connect(t.notePressed)
                var p = middle(row), outside = row.mapToItem(null, -row.x - 80, row.height / 2)
                probe.dragInView(probe.windowOf(row), p.x, p.y, outside.x, outside.y, 6)
                // The window takes the Mac's events once this step is done.
                pause(400)
            },
            function() {
                t.row.pressedChanged.disconnect(t.notePressed)
                check(t.wasPressed, text + ": pressed")
                same(panes(), t.panesWere, text + ": not chosen, no pane more")
                var m = menuOf(bar(symbol))
                m.close()
                until(function() { return !m.visible }, symbol + ": its menu closed")
            },
            function() { pause(400) }
        ]
    }

    steps: [
        function() {
            a = app.windows[0]; a.width = 1300; a.height = 720; a.sidebarShown = true; a.sidebarWidth = 360
            probe.activate(a)
            until(function() { return ready(a, 0) && tabsOf(a).sidebarVisibleWidth > 100 }, "the first shell, the tab sidebar shown")
        },
        function() {
            check(a.titleBarHeight > 0, "a title bar: " + a.titleBarHeight)
            a.contentItem.y = 0
            until(function() { return a.titleBarHeight === 0 && tabsOf(a).sidebarBarHeight > 0 && !!bar("plus") }, "no title bar, the top bar's buttons")
        },
        function() { pause(400) },
        function() {
            var shownNow = ["sidebar.left", "crtplus.dashboard", "bell", "doc.text", "globe", "ipodtouch",
                            "arrow.up.left.and.arrow.down.right.rectangle", "rectangle.split.2x1", "rectangle.split.1x2", "plus"]
            for (var i = 0; i < shownNow.length; i++) check(!!bar(shownNow[i]), "at 360: " + shownNow[i] + " in the top bar")
            check(!bar("chevron.right.2"), "at 360: no »")
            t.tabsWere = tabsOf(a).tabsModel.count
            pressBar("plus")
            until(function() { return tabsOf(a).tabsModel.count === t.tabsWere + 1 && tabsOf(a).currentIndex === t.tabsWere }, "+: a tab more, in front")
        },
        function() { until(function() { return ready(a, tabsOf(a).currentIndex) }, "its shell") },
        function() {
            var l = leaves(a, 0)[0]
            l.paneBadgeCount = 1
            l._rootPane().badgeCountChanged()
            until(function() { return a.badgeCount > 0 }, "the first tab asking")
        },
        function() {
            pressBar("bell")
            until(function() { return tabsOf(a).currentIndex === 0 }, "the bell: the tab asking in front")
        },
        function() {
            pressBar("doc.text")
            until(function() { return menuOf(bar("doc.text")).opened }, "the editor button: its menu open")
        },
        function() {
            same(menuOf(bar("doc.text")).itemAt(0).text, "New File", "its New File")
            menuOf(bar("doc.text")).close()
            until(function() { return !menuOf(bar("doc.text")).visible }, "and closed")
        },
        function() {
            pressBar("ipodtouch")
            until(function() { return menuOf(bar("ipodtouch")).opened }, "the simulator button: its menu open")
        },
        function() {
            same(menuOf(bar("ipodtouch")).itemAt(0).text, "iOS Simulator", "its iOS Simulator")
            menuOf(bar("ipodtouch")).close()
            until(function() { return !menuOf(bar("ipodtouch")).visible }, "and closed")
        },
        function() {
            pressBar("arrow.up.left.and.arrow.down.right.rectangle")
            until(function() { return tabsOf(a).expandLocked }, "the expand lock: locked")
        },
        function() { pause(400) },
        function() {
            pressBar("arrow.up.left.and.arrow.down.right.rectangle")
            until(function() { return !tabsOf(a).expandLocked }, "the expand lock: unlocked")
        },
        function() {
            t.panesWere = panes()
            pressBar("rectangle.split.2x1")
            until(function() { return panes() === t.panesWere + 1 }, "Split Right: a pane more")
        },
        function() { pause(400) },
        function() {
            t.panesWere = panes()
            pressBar("rectangle.split.1x2")
            until(function() { return panes() === t.panesWere + 1 }, "Split Down: a pane more")
        },
        function() { pause(400) },
        function() {
            t.panesWere = panes()
            pressBar("globe")
            until(function() { return panes() === t.panesWere + 1 && leaves(a, tabsOf(a).currentIndex).some(function(l) { return !!l.browser }) }, "the web button: a web pane more")
        },
        function() { pause(400) },
        function() {
            pressBar("crtplus.dashboard")
            until(function() { return tabsOf(a).dashboardShown && !!dash(a) && dash(a).shown }, "the Dashboard button: the Dashboard")
        },
        function() { pause(600) },
        function() {
            pressBar("crtplus.dashboard")
            until(function() { return !tabsOf(a).dashboardShown }, "and pressed again, gone")
        },
        function() { pause(600) },
        function() { a.sidebarWidth = 180; pause(400) },
        function() {
            check(!!bar("chevron.right.2") && !bar("globe") && !bar("plus"), "at 180: the », and no web or + button")
            t.panesWere = panes()
            t.adsWere = app.appSettings.browserBlockAds
            nativeAlert.answerWith(false, 0, "")
            nativeAlert.taken()
            pause(10)
        }
    ].concat(choose("chevron.right.2", "Split Right with Browser", function() { return panes() === t.panesWere + 1 }, "Split Right with Browser: a pane more"),
        choose("chevron.right.2", "Block Ads and Trackers", function() { return app.appSettings.browserBlockAds === !t.adsWere }, "Block Ads and Trackers: turned"),
        choose("chevron.right.2", "Block Ads and Trackers", function() { return app.appSettings.browserBlockAds === t.adsWere }, "Block Ads and Trackers: and back"),
        choose("chevron.right.2", "Clear Browsing Data…", function() { return nativeAlert.taken().indexOf("Clear Browsing Data?") >= 0 }, "Clear Browsing Data…: asked first"),
        choose("chevron.right.2", "Lock Full Expand", function() { return tabsOf(a).expandLocked }, "Lock Full Expand: locked"),
        choose("chevron.right.2", "Unlock Full Expand", function() { return !tabsOf(a).expandLocked }, "Unlock Full Expand: unlocked"),
        [function() { t.panesWere = panes(); pause(10) }],
        choose("chevron.right.2", "Split Right", function() { return panes() === t.panesWere + 1 }, "Split Right: a pane more"),
        [function() { t.panesWere = panes(); pause(10) }],
        choose("chevron.right.2", "Split Down", function() { return panes() === t.panesWere + 1 }, "Split Down: a pane more"),
        [function() { t.tabsWere = tabsOf(a).tabsModel.count; pause(10) }],
        choose("chevron.right.2", "New Tab", function() { return tabsOf(a).tabsModel.count === t.tabsWere + 1 }, "New Tab: a tab more"),
        [function() { until(function() { return ready(a, tabsOf(a).currentIndex) }, "its shell") },
         function() { t.panesWere = panes(); pause(10) }],
        pressOnly("chevron.right.2", "Split Right with Simulator"),
        pressOnly("chevron.right.2", "Split Right with Android Simulator"),
        [function() { t.panesWere = panes(); pause(10) }],
        choose("doc.text", "New File", function() { return panes() === t.panesWere + 1 && leaves(a, tabsOf(a).currentIndex).some(function(l) { return !!l.fileView }) }, "New File: a file pane more"),
        [function() { t.panesWere = panes(); pause(10) }],
        pressOnly("doc.text", "Open File…"),
        [
            function() {
                same(nativeAlert.taken().length, 0, "no question since")
                pressBar("sidebar.left")
                until(function() { return !a.sidebarShown }, "the sidebar button: the tab sidebar hidden")
            }
        ])
    property int tabsWere: 0
    property int panesWere: 0
    property bool adsWere: false
    property bool wasPressed: false
    property var row: null
    function notePressed() { if (t.row.pressed) t.wasPressed = true }
}
