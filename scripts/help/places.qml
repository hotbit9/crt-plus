// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The help from a tab in front that has no shell: a web page's, an editor's
// and a simulator's alone; each tab has a help of its own; and from the
// Dashboard, which closes.
import QtQuick
HelpDriver {
    id: t
    property int row: 0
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
            function() { menu("Keyboard Shortcuts"); until(function() { return helps(row).length === 1 && shown(helps(row)[0].browser) }, "the help beside " + kind.what) },
            function() { pause(400) },
            function() {
                same(leaves(a, row).length + " " + helps(row)[0].browser.address, "2 " + helpUrl + "#shortcuts", "beside " + kind.what + ", at its topic")
                check(helps(row)[0].isFocused && helps(row)[0].browser.activeFocus, "with the keyboard")
            }
        ]
    }
    steps: [first].concat(each(kinds[0]), each(kinds[1]), each(kinds[2]), [
        function() { tabsOf(a).currentIndex = 0; tabsOf(a).dashboardShown = true; pause(1500) },
        function() {
            menu("CRT Plus Help")
            until(function() { return helps(0).length === 1 && shown(helps(0)[0].browser) && !tabsOf(a).dashboardShown && tabsOf(a)._dashboardIn === 0 }, "the help, the Dashboard closed")
        },
        function() { pause(600) },
        function() {
            check(helps(0)[0].isFocused && helps(0)[0].browser.activeFocus, "with the keyboard, once the Dashboard has gone")
            same([0, 1, 2, 3].map(function(r) { return helps(r).length }).join(), "1,1,1,1", "one in each tab")
        }
    ])
}
