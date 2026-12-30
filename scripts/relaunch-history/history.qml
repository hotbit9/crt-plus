// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Four launches, the stand-in for the daemon kept in between. The first prints
// rows in each pane, and as it quits the stand-in is started again: its
// sessions end, as when a new build replaces the daemon. The second finds them
// gone and puts each pane's history back from its .enc into a new session (the
// rows that were on the screen are in no .enc), which prints more rows; a tab
// opened then prints its own. The third and the fourth attach to those
// sessions, whose replay begins after the rows of the first launch: every pane
// must have the rows its .enc put back and all those of the second launch, each
// once, in order. The end of a replay comes late in those two (`lateend`), so
// that the save as the restore is done falls between its rows and its end.
import QtQuick
import "../move-tab"
Driver {
    id: t
    patience: 15000
    property var a
    readonly property string dir: probe.env("MOVETAB_DIR")
    readonly property string home: probe.run("printf %s \"$HOME\"")
    readonly property int launch: Number(probe.env("MOVETAB_LAUNCH"))

    function log() { return probe.readFile(dir + "/log").split("\n").filter(function(x) { return x !== "" }) }
    function sinceHello() { var l = log(); return l.slice(l.lastIndexOf("HELLO")).filter(function(x) { return /^(CREATE|ATTACH|DESTROY|EXITED)/.test(x) }) }
    function panes() {
        var out = []
        rows(a).forEach(function(id, i) { leaves(a, i).forEach(function(l) { out.push(l) }) })
        return out
    }
    function printed(leaf) { return probe.historyOf(session(leaf)).match(/^(old|new|fresh)-\d+-\d$/gm) || [] }
    function numbered(word, k, from) { var out = []; for (var i = from || 1; i <= 150; i++) out.push(word + "-" + i + "-" + k); return out }
    function printRows(leaf, word, k) { type(leaf, "for i in $(seq 1 150); do echo " + word + "-$i-" + k + "; done\n") }
    function settled() { return app.windows.length === 1 && rows(app.windows[0]).every(function(id, i) { return ready(app.windows[0], i) }) }
    function done(text) { say(t.failures ? "FAILED: " + t.failures : text); t.patience = 20000; probe.quit(); until(function() { return false }, "the quit") }
    function restored() {
        return [
            function() { until(function() { return app.windows.length === 1 || app.restoreDialogLoader.active }, "the layout, or the question") },
            function() {
                if (app.restoreDialogLoader.active)
                    app.restoreDialogLoader.item.restoreRequested()
                until(settled, "the window with its sessions")
            },
            function() { a = app.windows[0]; pause(2500) }
        ]
    }

    steps: launch === 1 ? first : launch === 2 ? restored().concat(second) : restored().concat(later)
    property var first: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "the first tab") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "the second tab") },
        function() { root(a, 1).split(Qt.Horizontal); until(function() { return leaves(a, 1).length === 2 && ready(a, 1) }, "its split") },
        function() {
            panes().forEach(function(l, k) { printRows(l, "old", k) })
            until(function() { return panes().every(function(l) { return printed(l).length === 150 }) }, "the rows of the first launch")
        },
        function() {
            panes().forEach(function(l, k) { same(printed(l).join(), numbered("old", k).join(), "pane " + k + ": the rows of the first launch") })
            probe.run("touch \"$MOVETAB_DIR/restart\"")
            done("first launch done")
        }
    ]
    property var second: [
        function() {
            same(sinceHello().filter(function(x) { return x.indexOf("CREATE") === 0 }).length, 3, "the daemon started again: new sessions")
            var back = panes().map(printed)
            back.forEach(function(rows, k) {
                check(rows.length >= 100 && rows.join() === numbered("old", k).slice(0, rows.length).join(),
                      "pane " + k + ": its history put back from its .enc (" + rows.length + " rows)")
            })
            probe.run("cat > \"$HOME/back.json\" <<'XXX'\n" + JSON.stringify(back) + "\nXXX")
            panes().forEach(function(l, k) { printRows(l, "new", k) })
            until(function() { return panes().every(function(l, k) { return printed(l).indexOf("new-150-" + k) >= 0 }) }, "the rows of the second launch")
        },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "a tab of the second launch") },
        function() {
            printRows(leaves(a, 2)[0], "fresh", 3)
            until(function() { return printed(leaves(a, 2)[0]).indexOf("fresh-150-3") >= 0 }, "its rows")
        },
        function() {
            probe.run("touch \"$MOVETAB_DIR/lateend\"")
            done("second launch done")
        }
    ]
    property var later: [
        // the rows put before a replay come as it ends, late here
        function() { until(function() { return panes().slice(0, 3).every(function(l, k) { return printed(l)[0] === "old-1-" + k }) }, "the rows of the first launch in each") },
        function() { pause(500) },
        function() {
            same(sinceHello().filter(function(x) { return x.indexOf("ATTACH") !== 0 }).join(), "", "no session begun or ended")
            same(sinceHello().length, 4, "the four of them attached again")
            var back = JSON.parse(probe.readFile(home + "/back.json")), p = panes()
            same(p.length, 4, "the panes")
            for (var k = 0; k < 3; k++) {
                var want = back[k].concat(numbered("new", k))
                same(printed(p[k]).join(), want.join(), "pane " + k + ": the rows of both launches, once each (" + want.length + ")")
            }
            same(printed(p[3]).join(), numbered("fresh", 3).join(), "the pane whose replay has all of it: its rows once")
            done("PASSED")
        }
    ]
}
