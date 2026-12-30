// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Two launches: the app quits with the help at a topic in its window, and the
// next launch shows it there again.
import QtQuick
HelpDriver {
    id: t
    patience: 15000
    steps: probe.env("MOVETAB_LAUNCH") === "2" ? later : before
    property var before: [
        first,
        function() { menu("CRT Plus Help"); until(function() { return app.windows.length === 2 }, "a window for the help") },
        function() { a = app.windows[1]; until(function() { return a.tabCount === 1 && helps(0).length === 1 && shown(helps(0)[0].browser) }, "the help") },
        function() { ask(helps(0)[0].browser, "location.hash = '#panes-split'; 1") },
        function() { until(function() { return helps(0)[0].browser.address === helpUrl + "#panes-split" }, "a topic") },
        function() { pause(800) },
        function() { done("first launch done") }
    ]
    property var later: [
        function() { until(function() { return app.windows.length === 2 || app.restoreDialogLoader.active }, "the layout, or the question") },
        function() {
            if (app.restoreDialogLoader.active) app.restoreDialogLoader.item.restoreRequested()
            until(function() { a = app.windows.filter(function(w) { return leaves(w, 0).some(function(l) { return !!l.browser }) })[0] || null; return a && app.windows.length === 2 && helps(0).length === 1 && shown(helps(0)[0].browser) }, "the help put back")
        },
        function() { probe.activate(a); pause(300) },
        function() { ask(helps(0)[0].browser, "document.getElementById('panes').hidden + ',' + document.title") },
        function() {
            same(answer.value, "false,CRT Plus Help", "its page, loaded, at its section")
            same(helps(0)[0].browser.address, helpUrl + "#panes-split", "and topic")
            menu("Keyboard Shortcuts")
            until(function() { return helps(0)[0].browser.address === helpUrl + "#shortcuts" }, "the menu brings it to a topic")
        },
        function() { same(app.windows.length + " " + leaves(a, 0).length, "2 1", "with no window or pane more") }
    ]
}
