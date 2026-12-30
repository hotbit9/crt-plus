// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The help from a tab in front that has no shell: a web page's, an editor's
// and a simulator's alone, each time in a window of its own, those tabs left
// as they were; and a help the person moved into another tab, or that a
// window kept from before has beside its shell, comes to the front there, the
// Dashboard over it closed.
import QtQuick
HelpDriver {
    id: t
    property int row: 0
    property var terminals: null
    property var kinds: [
        { what: "a web page", open: { paneKind: "browser", url: "data:text/html,<title>w</title>" } },
        { what: "an editor", open: { paneKind: "file", path: "", line: 0 } },
        { what: "a simulator", open: { paneKind: "simulator", udid: "00000000-0000-4000-8000-000000000000" } }
    ]
    function each(kind) {
        return [
            function() { tabsOf(a).addTab(); row = a.tabCount - 1; until(function() { return ready(a, row) }, "a tab") },
            function() { tabsOf(a).currentIndex = row; leaves(a, row)[0].split(Qt.Horizontal, kind.open); until(function() { return leaves(a, row).length === 2 }, kind.what) },
            function() { pause(400) },
            function() { root(a, row).closePane(leaves(a, row)[0]); until(function() { return leaves(a, row).length === 1 && !leaves(a, row)[0].terminal }, kind.what + " alone") },
            function() { pause(600) },
            function() { menu("Keyboard Shortcuts"); until(function() { return app.windows.length === 2 }, "a window, from " + kind.what) },
            function() { a = app.windows[1]; probe.activate(a); until(function() { return a.tabCount === 1 && helps(0).length === 1 && shown(helps(0)[0].browser) }, "the help in it") },
            function() { pause(400) },
            function() {
                same(leaves(terminals, row).length + " " + helps(0)[0].browser.address, "1 " + helpUrl + "#shortcuts", kind.what + " as it was, the help at its topic")
                check(a.active && helps(0)[0].isFocused && helps(0)[0].browser.activeFocus, "with the keyboard")
                app.closeWindow(a)
                a = terminals
                until(function() { return app.windows.length === 1 }, "its window closed")
            },
            function() { probe.activate(a); pause(300) }
        ]
    }
    steps: [first, function() { terminals = a }].concat(each(kinds[0]), each(kinds[1]), each(kinds[2]), [
        function() {
            tabsOf(a).currentIndex = 0
            leaves(a, 0)[0].split(Qt.Horizontal, { paneKind: "browser", url: helpUrl })
            until(function() { return helps(0).length === 1 && shown(helps(0)[0].browser) }, "the help beside a shell")
        },
        function() { tabsOf(a).currentIndex = 1; tabsOf(a).dashboardShown = true; pause(1500) },
        function() {
            menu("Keyboard Shortcuts")
            until(function() { return tabsOf(a).currentIndex === 0 && !tabsOf(a).dashboardShown && tabsOf(a)._dashboardIn === 0 }, "its tab in front, the Dashboard closed")
        },
        function() { pause(600) },
        function() {
            check(helps(0)[0].isFocused && helps(0)[0].browser.activeFocus, "with the keyboard, once the Dashboard has gone")
            same(app.windows.length + " " + leaves(a, 0).length + " " + helps(0)[0].browser.address, "1 2 " + helpUrl + "#shortcuts", "no window more, at the topic")
        }
    ])
}
