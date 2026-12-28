// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What the tests share: steps run one after another, each once what the one
// before waits for is there, and the app's windows, tabs and panes as the steps
// name them. `app` is main.qml's root, `probe` harness.mm's.
import QtQuick
Item {
    id: d
    property var steps: []
    property int failures: 0
    property int patience: 10000    // ms for what a step waits for
    property int _at: 0
    property var _until: null
    property string _what: ""
    property real _since: 0
    // A step that starts a session waits for the daemon in an event loop of its
    // own, in which the timer fires; so does what a step waits for, as it reads
    // the Dashboard's page (probe.inDashboard). Gone into again from there, it
    // would run the steps after it inside the wait, and the wait, ending, would
    // clear the one such a step set: its next step begun unwaited.
    property bool _inStep: false

    function say(s) { probe.print(s) }
    function check(ok, what) { if (!ok) failures++; say((ok ? "ok    " : "FAIL  ") + what); return ok }
    function same(a, b, what) { return check(a === b, what + (a === b ? "" : ": " + a + " / " + b)) }
    function until(cond, what) { _until = cond; _what = what; _since = Date.now() }
    function pause(ms) { var t = Date.now(); until(function() { return Date.now() - t >= ms }, "pause") }

    /// Every item under `item` that `test` takes, itself included; the first alone with `one`.
    function all(item, test, one) {
        var out = []
        function walk(i) {
            if (test(i)) out.push(i)
            for (var n = 0; n < i.children.length && !(one && out.length); n++) walk(i.children[n])
        }
        walk(item)
        return out
    }
    /// The window's TerminalTabs.
    function tabsOf(win) { return all(win.contentItem, function(i) { return i.tabsModel !== undefined && i.addTab !== undefined }, true)[0] }
    /// The root pane of its tab at `row`.
    function root(win, row) {
        var host = all(win.contentItem, function(i) { return i.pane !== undefined && i.isCurrent !== undefined && i.leaves === undefined })[row]
        return host ? host.pane : null
    }
    function leaves(win, row) { var r = root(win, row); return r ? r.allLeaves() : [] }
    /// The ids of its tabs, in order.
    function rows(win) {
        var m = tabsOf(win).tabsModel, out = []
        for (var i = 0; i < m.count; i++) out.push(m.get(i).tabUuid)
        return out
    }
    function session(leaf) { return probe.under(leaf.terminal, "KSession") }
    function display(leaf) { return probe.under(leaf.terminal, "QMLTermWidget") || probe.under(leaf.terminal, "TerminalDisplay") }
    function type(leaf, text) { session(leaf).sendText(text) }
    /// Its shell, 0 with a daemon; its daemon session, "" without one.
    function pid(leaf) { return session(leaf).getShellPID() }
    function sid(leaf) { return leaf.terminal ? leaf.terminal.getDaemonSessionId() : "" }
    /// Every terminal of the tab has its session.
    function ready(win, row) {
        var l = leaves(win, row)
        return l.length > 0 && l.every(function(x) { return !x.terminal || pid(x) > 0 || sid(x) !== "" })
    }
    /// The last step of a launch that ends as the person quits the app: says
    /// `text`, or how many checks failed, and quits.
    function done(text) { say(failures ? "FAILED: " + failures : text); patience = 20000; probe.quit(); until(function() { return false }, "the quit") }

    function _refuseSeen() {
        if (probe.seen() === 0) return false
        say("FAIL  a window can be seen")
        probe.finish(9)
        return true
    }
    Component.onCompleted: {
        // No AI tools' setup in a tab of its own.
        if (!_refuseSeen()) nativeAlert.answerWith(false, 0, "")
    }
    Timer {
        interval: 40; running: true; repeat: true
        onTriggered: {
            if (d._refuseSeen() || d._inStep) return
            if (d._until) {
                var there = false
                d._inStep = true
                try { there = d._until() } catch (e) { d.check(false, "waiting for " + d._what + ": " + e) }
                d._inStep = false
                if (!there) {
                    if (Date.now() - d._since < d.patience) return
                    d.check(false, "in time: " + d._what)
                }
                d._until = null
            }
            if (d._at >= d.steps.length) {
                d.say(d.failures ? "FAILED: " + d.failures : "PASSED")
                running = false
                probe.finish(d.failures ? 1 : 0)
                return
            }
            var step = d.steps[d._at++]
            d._inStep = true
            try { step() } catch (e) {
                // What comes after would only fail too.
                d.check(false, "step " + d._at + " threw " + e + "\n" + String(e.stack).split("\n")[0].replace(/@.*\//, "@"))
                d._at = d.steps.length
            }
            d._inStep = false
        }
    }
}
