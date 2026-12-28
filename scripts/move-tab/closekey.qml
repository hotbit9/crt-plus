// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Close (Command-W) takes the least there is: the focused pane of a split tab,
// then the tab in front, the others staying, and the window only with its last
// tab.
import QtQuick
Driver {
    id: t
    property var a; property var b; property var ids
    function close() { a.paneActions.closeWindowAction.trigger(); pause(800) }
    steps: [
        function() { a = app.windows[0]; tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "two tabs") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "three tabs") },
        function() { root(a, 2).split(Qt.Horizontal); until(function() { return leaves(a, 2).length === 2 && ready(a, 2) }, "the last one split") },
        function() { app.createWindow(""); b = app.windows[1]; until(function() { return ready(b, 0) }, "another window") },
        function() { ids = rows(a); close() },
        function() { same(rows(a).join(), ids.join(), "every tab stays"); same(leaves(a, 2).length, 1, "one pane of the split went"); close() },
        function() { same(rows(a).join(), [ids[0], ids[1]].join(), "only the tab in front went"); close() },
        function() { same(a.tabCount, 1, "one tab left"); same(app.windows.length, 2, "both windows open"); close() },
        function() { same(app.windows.length, 1, "the window went with its last tab"); check(app.windows[0] === b, "the other one stays") }
    ]
}
