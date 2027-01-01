// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// How the Dashboard opens and closes: its page fades in over the tabs, which
// are drawn under it until it is all in, once it has loaded the first time,
// its canvas coming in with it; it fades out over them, drawn again at once,
// its canvas going, and kept gone until it opens again. Its page is over the
// native views of panes made after it. A toggle midway turns back from where
// it is, and toggles one after another end open or closed, never half. With
// Reduce Motion, or its window covered, it opens and closes at once, and the
// keyboard ends where it does as it eases in. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    property real was: 0
    property string focusEased: ""
    function toggle() { tabsOf(a).toggleDashboard() }
    function shade() { return dash(a).nativeOpacity }
    /// Whether the tabs are drawn: their StackLayout.
    function tabsDrawn() { return all(a.contentItem, function(i) { return i.pane !== undefined && i.isCurrent !== undefined && i.leaves === undefined }, true)[0].parent.visible }
    /// Its canvas: its opacity, and how many animations it has.
    function canvas() { return inPage("const c = document.getElementById('canvas'); return getComputedStyle(c).opacity + ' ' + c.getAnimations().length") }
    /// Its canvas gone, on a page all clear: on its way to nothing, and all but
    /// there. The page is hidden as the app's own fade ends, which stops the
    /// canvas's where it is, a few hundredths from its end at times.
    function canvasGone() {
        return probe.alphaOfDashboard(a) === 0
               && inPage("const c = document.getElementById('canvas'), m = c.getAnimations(); return m.length === 1 && Number(m[0].effect.getKeyframes().pop().opacity) === 0 && Number(getComputedStyle(c).opacity) < .1 ? 1 : 0") === "1"
    }
    /// Fading: between clear and opaque, as its native view is, which shows
    /// the page all of the Dashboard's size, the page in sight.
    function midway() {
        var v = shade(), d = dash(a)
        return v > 0 && v < 1 && Math.abs(probe.alphaOfDashboard(a) - v) < 1e-6
               && inPage("return document.visibilityState") === "visible"
               && probe.nativeViews(a).some(function(n) {
                   var m = /^CRTWebView ([-\d.e]+),([-\d.e]+) ([-\d.e]+)x([-\d.e]+)$/.exec(n)
                   return m && Number(m[1]) >= 0 && Math.abs(m[3] - d.width) < 2 && Math.abs(m[4] - d.height) < 2
               })
    }
    function allIn() { return shade() === 1 && !tabsDrawn() }
    function allOut() { return !dash(a).visible && shade() === 0 && tabsDrawn() }
    function focused() { return a.activeFocusItem ? probe.idOf(a.activeFocusItem) : "none" }
    steps: [
        function() { a = app.windows[0]; a.width = 1000; a.height = 600; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            toggle()
            check(dash(a) && dash(a).visible && !dash(a).ready && shade() === 0 && tabsDrawn(), "opened the first time: its page over the tabs, loading, not seen, the tabs drawn")
            until(function() { return dash(a).ready && allIn() }, "all in once its page is there, the tabs not drawn")
        },
        function() { pause(300) },
        function() {
            same(canvas(), "1 0", "its canvas in, nothing moving")
            same(probe.alphaOfDashboard(a), 1, "its page opaque")
            toggle()
            check(!tabsOf(a).dashboardShown && tabsDrawn() && dash(a).visible, "closing: the tabs drawn again at once, under its page")
            pause(50)
        },
        function() {
            check(midway(), "fading out: " + shade())
            until(allOut, "closed: its page hidden, the tabs drawn")
        },
        function() {
            same(probe.alphaOfDashboard(a), 0, "its page clear")
            check(canvasGone(), "its canvas gone, and kept so: " + canvas())
            // ---- over a pane's native view made after it
            probe.run("printf 'notes' > \"$HOME/notes.md\"")
            leaves(a, 0)[0].split(Qt.Horizontal, { paneKind: "file", path: probe.run("printf %s \"$HOME\"") + "/notes.md", line: 1 })
            until(function() { return leaves(a, 0).length === 2 && leaves(a, 0)[1].fileView }, "a file pane beside the shell")
        },
        function() {
            check(!probe.dashboardInFront(a), "its native view over the Dashboard's page")
            toggle()
            check(probe.dashboardInFront(a), "opened: its page over every native view")
            pause(50)
        },
        function() {
            check(midway() && tabsDrawn(), "fading in over the tabs, drawn under it: " + shade())
            until(allIn, "all in, the tabs not drawn")
        },
        function() {
            focusEased = focused()
            // ---- toggles midway
            toggle()
            pause(80)
        },
        function() {
            was = shade()
            check(was > 0 && was < 1, "closing: " + was)
            toggle()
            check(Math.abs(shade() - was) < .05, "opened again midway: from where it was, " + shade())
            until(allIn, "all in")
        },
        function() { pause(400) },
        function() {
            same(canvas(), "1 0", "its canvas in, nothing moving")
            toggle()
            pause(60)
        },
        function() { toggle(); pause(60) },
        function() {
            toggle()
            until(function() { return !dash(a).visible }, "three toggles in a row")
        },
        function() {
            check(!tabsOf(a).dashboardShown && allOut(), "closed, not half")
            pause(300)
        },
        function() {
            check(canvasGone(), "its canvas gone: " + canvas())
            // ---- at once
            probe.reduceMotion(true)
            toggle()
            check(allIn() && dash(a).visible, "with Reduce Motion: in at once")
        },
        function() { pause(300) },
        function() {
            same(focused(), focusEased, "the keyboard where it is as it eases in")
            toggle()
            check(allOut(), "and out at once")
            probe.reduceMotion(false)
            probe.cover(a, true)
            toggle()
            check(allIn(), "its window covered: in at once")
            toggle()
            check(allOut(), "and out at once")
            probe.cover(a, false)
        }
    ]
}
