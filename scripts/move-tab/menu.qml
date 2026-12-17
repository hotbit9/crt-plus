// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Move Tab to New Window, from the menu bar and from the tab's own menu: off with
// one tab, and asked while another tab is being added it waits for that.
import QtQuick
Driver {
    id: t
    property var a; property string tab; property string pidThen
    function itemNamed(root, text) {
        var out = null
        function walk(o) { if (out || !o) return; if (o.text === text && o.triggered !== undefined) { out = o; return }
            var kids = []; try { for (var i = 0; i < (o.count || 0); i++) kids.push(o.itemAt ? o.itemAt(i) : null) } catch (e) {}
            for (var k of kids) { if (k && k.subMenu) walk(k.subMenu); walk(k) } }
        walk(root); return out
    }
    steps: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return leaves(a, 0).length === 1 && pid(leaves(a, 0)[0]) > 0 }, "the first shell") },
        function() {
            check(a.menuBar !== null, "the window's menu bar")
            var bar = null, m = a.menuBar
            for (var i = 0; i < m.count && !bar; i++) bar = itemNamed(m.menuAt(i), "Move Tab to New Window")
            check(bar !== null, "the item in the menu bar")
            t.bar = bar
            check(!bar.enabled, "off with one tab")
            tabsOf(a).addTab()
            until(function() { return a.tabCount === 2 && leaves(a, 1).length === 1 && pid(leaves(a, 1)[0]) > 0 }, "a second tab")
        },
        function() {
            check(t.bar.enabled, "on with two")
            tabsOf(a).currentIndex = 1
            tab = rows(a)[1]; pidThen = String(pid(leaves(a, 1)[0]))
            t.bar.action.trigger()
            until(function() { return app.windows.length === 2 }, "a window of its own")
        },
        function() {
            var b = app.windows[1]
            same(rows(b).join(), tab, "the tab in front went")
            same(String(pid(leaves(b, 0)[0])), pidThen, "its shell runs on")
            check(!t.bar.enabled, "off again with one tab left")
            same(tabsOf(a).tabsModel.count, 1, "one left")
            b.x = 500
            tabsOf(a).addTab()
            // Asked while that tab is being added, as a nested event loop lets it be.
            tabsOf(a)._appending = true
            tab = rows(a)[0]
            tabsOf(a).moveTabToNewWindow(0)
            pause(300)
        },
        function() {
            same(app.windows.length, 2, "it waits while a tab is being added")
            tabsOf(a)._appending = false
            tabsOf(a)._runAfterAppend()
            until(function() { return app.windows.length === 3 }, "and goes once it is")
        },
        function() { same(rows(app.windows[2]).join(), tab, "that tab") }
    ]
    property var bar: null
}
