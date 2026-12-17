// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Nothing of a tab stays in the window it leaves, though its panes' profiles,
// and with them their effects, changed many times and panes came and went.
import QtQuick
Driver {
    id: t
    patience: 15000
    property var a; property int at: 0; property var panes: []
    function profileStep(i) {
        return function() {
            var p = app.appSettings.profilesList.get(i)
            leaves(a, 1).forEach(function(l) { l.paneProfileSettings.loadFromString(p.obj_string) })
            pause(250)
        }
    }
    function leaveStep(what) {
        return function() {
            var p = root(a, 1), host = p.tabHost
            p.leaveWindow()
            same(probe.stillIn(p), "", what + ": nothing stays behind")
            p.enterWindow(a, tabsOf(a), host)
            pause(500)
        }
    }
    steps: [
        function() { a = app.windows[0]; tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "two tabs") },
        function() { root(a, 1).split(Qt.Horizontal); until(function() { return leaves(a, 1).length === 2 && ready(a, 1) }, "split") },
        function() { leaves(a, 1)[1].split(Qt.Vertical); until(function() { return leaves(a, 1).length === 3 && ready(a, 1) }, "split again") },
        function() {
            var s = steps.slice(0, at = 4)
            for (var i = 0; i < app.appSettings.profilesList.count; i++) if (app.appSettings.profilesList.get(i).obj_string !== "") s.push(profileStep(i))
            s.push(leaveStep("after " + (s.length - 4) + " profiles"))
            s.push(function() { leaves(a, 1)[0]._rootPane().closePane(leaves(a, 1)[0]); until(function() { return leaves(a, 1).length === 2 }, "the first pane closed") })
            s.push(function() { pause(500) })
            s.push(leaveStep("after a pane was closed"))
            s.push(function() { leaves(a, 1)[1]._rootPane().closePane(leaves(a, 1)[1]); until(function() { return leaves(a, 1).length === 1 }, "another closed") })
            s.push(function() { pause(500) })
            s.push(leaveStep("with one pane left"))
            if (Qt.platform.pluginName === "cocoa") s.push(function() { same(probe.inkOf(leaves(a, 1)[0]).ink > 50, true, "and drawn") })
            steps = s
        }
    ]
}
