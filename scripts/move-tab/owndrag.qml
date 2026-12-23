// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Option-dragging a pane's own edge (SplitPane's edgeGrip): every edge of a
// pane in a split, the tab's or at a divider, for every kind of pane, the
// half the pointer is in picking the edge and the way the drag goes picking
// up and down or across. Two panes at one divider may both leave their room
// there, and the divider still drags. The room it gives up stays empty, no
// other pane moving; Restore Size gives all of it back, and a tab closed and
// reopened keeps it. The cursor tells the nearest edge: up and down by the
// top or bottom, left and right by a side, four ways around the middle;
// once the drag picks, its way. Pages and editors are pressed where AppKit
// finds them, over Qt's view. A tab's only pane keeps no share. cocoa only.
import QtQuick
Driver {
    id: t
    patience: 15000
    property var a
    property string home: probe.run("printf %s \"$HOME\"")
    property int row: 0
    property var kinds: [
        { what: "a terminal", open: null },
        { what: "a web page", open: { paneKind: "browser", url: "data:text/html,<h1>page</h1>" }, native: true },
        { what: "an editor", open: { paneKind: "file", path: "", line: 1 }, native: true },
        // Devices that are not there, as everywhere in the harness: "" would
        // pick one of the Mac's, whose screen takes Option as a pinch.
        { what: "a simulator pane", open: { paneKind: "simulator", udid: "00000000-0000-0000-0000-0000000000A1" } },
        { what: "an Android pane", open: { paneKind: "android", avd: "CRTPlusTestNoSuchAvd" } }
    ]
    property int k: 0
    // The tab of kind k: [K | T] over C, K the pane tried.
    property var pane: null
    property var beside: null
    property var under: null
    property var sizes: null
    property int tabsBefore: 0
    // The cursor's ways at (fx, fy) of the pane (SplitPane._gripZone): 1 up
    // and down, 2 across, 3 both.
    function zoneAt(leaf, fx, fy) { return leaf._gripZone(Qt.point(leaf.width * fx, leaf.height * fy)) }
    // The zones over a pane: near its top, bottom, left and right edges and
    // in its middle, as the pane tells a page or an editor too.
    function zones(leaf) {
        return [zoneAt(leaf, 0.5, 0.1), zoneAt(leaf, 0.5, 0.9), zoneAt(leaf, 0.04, 0.5), zoneAt(leaf, 0.96, 0.5),
                zoneAt(leaf, 0.5, 0.5)].join()
    }
    function hover(leaf, fx, fy) { var p = point(leaf, fx, fy); probe.mouse(a, 1, p.x, p.y, 2) }
    /// The cursor `leaf`'s quarters give Qt now: the hovered one's.
    function cursorOver(leaf) {
        var shown = all(leaf, function(i) { return i.preventStealing === true && i.containmentMask !== undefined && i.cursorShape !== undefined
                                                   && i.parent && i.parent.hovered === true }, true)[0]
        return shown ? shown.cursorShape : -1
    }
    function shares(leaf) { return [leaf.paneTopShare, leaf.paneHeightShare, leaf.paneLeftShare, leaf.paneWidthShare].join() }

    function point(leaf, fx, fy) { return leaf.mapToItem(null, leaf.width * fx, leaf.height * fy) }
    // An Option-drag from (fx, fy) of the pane, by (dx, dy). Qt's view
    // queues what it is handed, which the app takes once the step is over:
    // Option stays held until the next step after that (letGo).
    function drag(leaf, fx, fy, dx, dy) {
        var p = point(leaf, fx, fy)
        probe.holdKeys(2)
        probe.dragInView(a, p.x, p.y, p.x + dx, p.y + dy, 8, 0, 2, true)
    }
    function letGo() { probe.holdKeys(0) }
    function near(x, want, what) { return check(Math.abs(x - want) < 0.02, what + ": " + x.toFixed(3) + ", about " + want.toFixed(3)) }
    function rectOf(leaf) { var r = leaf.mapToItem(null, 0, 0, leaf.width, leaf.height); return [r.x, r.y, r.width, r.height].map(Math.round).join() }
    function others() { return [beside, under].map(rectOf).join(" ") }

    steps: [
        function() {
            a = app.windows[0]
            probe.activate(a)
            until(function() { return ready(a, 0) }, "the first shell")
        },
        // One tab a kind, each tried in turn.
        function() {
            if (k >= kinds.length) return
            if (k > 0) tabsOf(a).addTab()
            row = k
            until(function() { return a.tabCount === k + 1 && ready(a, row) }, "a tab for " + kinds[k].what)
        },
        function() {
            if (k >= kinds.length) return
            root(a, row).split(Qt.Vertical)
            until(function() { return leaves(a, row).length === 2 && ready(a, row) }, "split down")
        },
        function() {
            if (k >= kinds.length) return
            var kind = kinds[k]
            if (kind.open && kind.open.paneKind === "file") {
                probe.run("printf 'one\\ntwo\\n' > ~/notes.txt")
                kind.open.path = home + "/notes.txt"
            }
            // Its kind first, on the left.
            leaves(a, row)[0].split(Qt.Horizontal, kind.open, false, true)
            until(function() {
                var l = leaves(a, row)
                if (l.length !== 3) return false
                var p = l[0]
                return ready(a, row) && (!kind.open || !!(p.browser || p.fileView || p.simulator || p.android))
                    && (!p.browser || !p.browser.loading) && (!p.fileView || !p.fileView.loading)
            }, kind.what + " beside a terminal")
        },
        function() { if (k < kinds.length) pause(700) },
        function() {
            if (k >= kinds.length) return
            var l = leaves(a, row)
            pane = l[0]; beside = l[1]; under = l[2]
            sizes = others()
            say("tab " + row + ": " + kinds[k].what + " " + rectOf(pane) + ", beside " + rectOf(beside) + ", under " + rectOf(under))
            // Its bottom is at the divider over C, which also borders T.
            drag(pane, 0.5, 0.8, 0, -80)
        },
        function() { if (k < kinds.length) pause(300) },
        function() {
            letGo()
            if (k >= kinds.length) return
            var w = kinds[k].what, h = pane.height
            near(pane.paneHeightShare, (h - 80) / h, w + ": its bottom, at a divider beside a pane, moved up")
            check(pane._heightCut > 70, w + ": the room under it is left (" + pane._heightCut + " px)")
            same(others(), sizes, w + ": no other pane moved")
            // Its top is the tab's.
            drag(pane, 0.5, 0.35, 0, 60)
        },
        function() { if (k < kinds.length) pause(300) },
        function() {
            letGo()
            if (k >= kinds.length) return
            var w = kinds[k].what, h = pane.height
            near(pane.paneTopShare, 60 / h, w + ": its top, the tab's, moved down")
            same(others(), sizes, w + ": no other pane moved")
            // The pane under them: its top, at a divider by it alone, too.
            drag(under, 0.5, 0.35, 0, 60)
        },
        function() { if (k < kinds.length) pause(300) },
        function() {
            letGo()
            if (k >= kinds.length) return
            var w = kinds[k].what, h = under.height
            near(under.paneTopShare, 60 / h, w + ": the top of the pane under them, at a divider by it alone, moved down")
            check(under._topCut > 50, w + ": its room left (" + under._topCut + " px)")
            same(others().split(" ")[0], sizes.split(" ")[0], w + ": the pane beside it as it was")
            under._glideEdges(0, 1, 0, 1)
            same(zones(pane), "1,1,2,2,3", w + ": the cursor by the nearest edge, both ways in the middle")
            // Across from its lower left quarter, which offers both: the way
            // it goes picks the left edge.
            sizes = others()
            drag(pane, 0.15, 0.6, 60, 0)
        },
        function() { if (k < kinds.length) pause(300) },
        function() {
            letGo()
            if (k >= kinds.length) return
            var w = kinds[k].what, wd = pane.width, h = pane.height
            near(pane.paneLeftShare, 60 / wd, w + ": its left edge moved right")
            near(pane.paneHeightShare, (h - 80) / h, w + ": and its bottom stayed")
            same(others(), sizes, w + ": no other pane moved")
            // Across from its lower right quarter, up and down only there.
            drag(pane, 0.85, 0.6, -60, 0)
        },
        function() { if (k < kinds.length) pause(300) },
        function() {
            letGo()
            if (k >= kinds.length) return
            var w = kinds[k].what, wd = pane.width
            near(pane.paneWidthShare, (wd - 60) / wd, w + ": its right edge, at a divider by T alone, moved left")
            same(others(), sizes, w + ": no other pane moved")
            // Restore Size, as the room's menu does.
            pane._glideEdges(0, 1, 0, 1)
            until(function() { return pane.paneTopShare === 0 && pane.paneHeightShare === 1
                                      && pane.paneLeftShare === 0 && pane.paneWidthShare === 1 }, "Restore Size")
        },
        function() {
            if (k >= kinds.length) return
            same(pane._topCut + pane._heightCut + pane._leftCut + pane._widthCut, 0,
                 kinds[k].what + ": Restore Size, whole again")
            k++
            if (k < kinds.length) t._at = 1
        },
        // Two panes stacked alone: the divider between them is theirs.
        function() {
            tabsOf(a).addTab()
            row = kinds.length
            until(function() { return a.tabCount === row + 1 && ready(a, row) }, "a tab of two stacked panes")
        },
        function() {
            root(a, row).split(Qt.Vertical)
            until(function() { return leaves(a, row).length === 2 && ready(a, row) }, "split down")
        },
        function() { pause(300) },
        function() {
            pane = leaves(a, row)[0]
            drag(pane, 0.5, 0.8, 0, -60)
        },
        function() { pause(300) },
        function() {
            letGo()
            var h = pane.height
            near(pane.paneHeightShare, (h - 60) / h, "two stacked: the upper one's bottom, at their divider, moved up")
            // The lower one's top, at the same divider: the two rooms meet.
            drag(leaves(a, row)[1], 0.5, 0.3, 0, 50)
        },
        function() { pause(300) },
        function() {
            letGo()
            var lower = leaves(a, row)[1]
            near(lower.paneTopShare, 50 / lower.height, "two stacked: the lower one's top, at the same divider, moved down")
            check(pane._heightCut > 50 && lower._topCut > 40, "both rooms at their divider")
            // The divider still drags, plainly: found between the rooms.
            sizes = root(a, row)._splitRatio()
            var up = pane.mapToItem(null, 0, 0, pane.width, pane.height), down = lower.mapToItem(null, 0, 0, lower.width, lower.height)
            var x = up.x + up.width / 2, y = (up.y + up.height + down.y) / 2
            probe.dragInView(a, x, y, x, y + 40, 8, 0, 0, true)
        },
        function() { pause(400) },
        function() {
            check(root(a, row)._splitRatio() > sizes + 0.02, "the divider dragged down: " + sizes.toFixed(3) + " to " + root(a, row)._splitRatio().toFixed(3))
            // Their exact case: a simulator over a terminal. The simulator's
            // bottom and the terminal's top, at their divider.
            pane._glideEdges(0, 1, 0, 1)
            leaves(a, row)[1]._glideEdges(0, 1, 0, 1)
            pane.split(Qt.Horizontal, kinds[3].open, false, true)
            until(function() { var l = leaves(a, row); return l.length === 3 && !!l[0].simulator && ready(a, row) }, "a simulator beside the upper one")
        },
        function() {
            // Back to two: the simulator over the terminal.
            root(a, row).closePane(leaves(a, row)[1])
            until(function() { var l = leaves(a, row); return l.length === 2 && !!l[0].simulator }, "a simulator over a terminal")
        },
        function() { pause(500) },
        function() {
            pane = leaves(a, row)[0]
            var sim = pane.simulator
            // How much of the pane is under where a device's screen ends at
            // most, its body's room, the frame and the footer: there Option
            // is the edge's, not a pinch.
            var area = all(sim, function(c) { return c.clip === true && c.contentHeight !== undefined && c.contentX !== undefined }, true)[0]
            if (area) {
                var bottom = area.mapToItem(pane, 0, area.height).y - sim._bodyRoom
                say("simulator pane " + Math.round(pane.width) + "x" + Math.round(pane.height) + ": "
                    + Math.round(pane.height - bottom) + " px under its screen's lowest edge")
            }
            same(zones(pane), "1,1,2,2,3", "the simulator: the cursor by the nearest edge")
            same(zones(leaves(a, row)[1]), "1,1,2,2,3", "the terminal under it: the same")
            drag(pane, 0.5, 0.97, 0, -50)
        },
        function() { pause(300) },
        function() {
            letGo()
            var h = pane.height
            near(pane.paneHeightShare, (h - 50) / h, "the simulator's bottom, from under its screen, moved up")
            drag(leaves(a, row)[1], 0.5, 0.3, 0, 50)
        },
        function() { pause(300) },
        function() {
            letGo()
            var lower = leaves(a, row)[1]
            near(lower.paneTopShare, 50 / lower.height, "the terminal's top, under the simulator, moved down")
            // Two side by side alone: the divider between them is theirs.
            tabsOf(a).addTab()
            row = kinds.length + 1
            until(function() { return a.tabCount === row + 1 && ready(a, row) }, "a tab of two panes side by side")
        },
        function() {
            root(a, row).split(Qt.Horizontal)
            until(function() { return leaves(a, row).length === 2 && ready(a, row) }, "split right")
        },
        function() { pause(300) },
        function() {
            pane = leaves(a, row)[0]
            drag(pane, 0.85, 0.6, -60, 0)
        },
        function() { pause(300) },
        function() {
            letGo()
            var wd = pane.width
            near(pane.paneWidthShare, (wd - 60) / wd, "side by side: the left one's right edge, at their divider, moved left")
            drag(leaves(a, row)[1], 0.15, 0.6, 60, 0)
        },
        function() { pause(300) },
        function() {
            letGo()
            var right = leaves(a, row)[1]
            near(right.paneLeftShare, 60 / right.width, "side by side: the right one's left edge, at the same divider, moved right")
            // A right edge at a divider that also borders a pane under this
            // one: [K over T] beside C.
            tabsOf(a).addTab()
            row = kinds.length + 2
            until(function() { return a.tabCount === row + 1 && ready(a, row) }, "a tab for a side edge beside two")
        },
        function() {
            root(a, row).split(Qt.Horizontal)
            until(function() { return leaves(a, row).length === 2 && ready(a, row) }, "split right")
        },
        function() {
            leaves(a, row)[0].split(Qt.Vertical)
            until(function() { return leaves(a, row).length === 3 && ready(a, row) }, "its left half split down")
        },
        function() { pause(500) },
        function() {
            var l = leaves(a, row)
            pane = l[0]; under = l[1]; beside = l[2]
            check(pane._edgesOwn && under._edgesOwn && beside._edgesOwn, "[K over T] beside C: every edge of each offered")
            sizes = others()
            // Its upper right quarter offers both: across picks the right edge.
            drag(pane, 0.85, 0.3, -80, 0)
        },
        function() { pause(300) },
        function() {
            letGo()
            var wd = pane.width
            near(pane.paneWidthShare, (wd - 80) / wd, "K's right edge, at a divider by T too, moved left")
            same(pane.paneTopShare, 0, "and its top stayed")
            check(pane._widthCut > 70, "the room at its right is left (" + pane._widthCut + " px)")
            same(others(), sizes, "no other pane moved")
            // Up and down from the same quarter, as it is drawn now: its top.
            drag(pane, 0.6, 0.3, 0, 40)
        },
        function() { pause(300) },
        function() {
            letGo()
            near(pane.paneTopShare, 40 / pane.height, "the same quarter, down: K's top moved")
            near(pane.paneWidthShare, (pane.width - 80) / pane.width, "and its right edge stayed")
            // Restore Size gives back both.
            pane._glideEdges(0, 1, 0, 1)
            until(function() { return pane.paneTopShare === 0 && pane.paneWidthShare === 1 }, "Restore Size of both")
        },
        function() {
            same(pane._topCut + pane._widthCut, 0, "Restore Size: K whole again")
            // Saved and restored: the web page's tab, shortened at both
            // edges, closed and reopened.
            row = 1
            tabsOf(a).currentIndex = row
            until(function() { return tabsOf(a).currentIndex === row }, "the web page's tab in front")
        },
        function() { pause(300) },
        function() {
            pane = leaves(a, row)[0]
            drag(pane, 0.5, 0.8, 0, -80)
        },
        function() { pause(300) },
        function() { letGo(); drag(pane, 0.5, 0.35, 0, 50) },
        function() { pause(300) },
        function() { letGo(); drag(pane, 0.15, 0.6, 40, 0) },
        function() { pause(300) },
        function() {
            letGo()
            sizes = { top: pane.paneTopShare, bottom: pane.paneHeightShare, left: pane.paneLeftShare }
            check(sizes.top > 0 && sizes.bottom < 1 && sizes.left > 0,
                  "the web page's top, bottom and left edges moved " + JSON.stringify(sizes))
            tabsBefore = a.tabCount
            tabsOf(a).closeTab(row)
            until(function() { return a.tabCount === tabsBefore - 1 }, "its tab closed")
        },
        function() {
            app.reopenClosedTab()
            until(function() { return a.tabCount === tabsBefore && leaves(a, row).length === 3 && !!leaves(a, row)[0].browser && ready(a, row) }, "its tab reopened")
        },
        function() { pause(500) },
        function() {
            var p = leaves(a, row)[0]
            near(p.paneTopShare, sizes.top, "reopened: its top as it was")
            near(p.paneHeightShare, sizes.bottom, "reopened: its bottom as it was")
            near(p.paneLeftShare, sizes.left, "reopened: its left edge as it was")
            check(p._topCut > 0 && p._heightCut > 0 && p._leftCut > 0, "reopened: the three rooms drawn")
            // Rotate Split of [K | T]: stacked, K's bottom is at the divider
            // over T, and keeps its share there, as its top and left edges
            // keep theirs; turned back, all three as they were.
            pane = p
            same(root(a, row).rotateSplitOf(pane), true, "[K | T] turned to stacked")
        },
        function() { pause(300) },
        function() {
            near(pane.paneHeightShare, sizes.bottom, "turned: its bottom share kept, at the divider over T")
            check(pane._topCut > 0 && pane._heightCut > 0 && pane._leftCut > 0, "turned: its three rooms drawn")
            root(a, row).rotateSplitOf(pane)
        },
        function() { pause(300) },
        function() {
            near(pane.paneHeightShare, sizes.bottom, "turned back: its bottom as it was")
            near(pane.paneTopShare, sizes.top, "turned back: its top as it was")
            near(pane.paneLeftShare, sizes.left, "turned back: its left edge as it was")
            // Moved to a new window, the tab's panes keep their edges.
            tabsBefore = app.windows.length
            tabsOf(a).moveTabToNewWindow(row)
            until(function() { return app.windows.length === tabsBefore + 1 }, "the tab in a new window")
        },
        function() { pause(500) },
        function() {
            var b = app.windows[app.windows.length - 1]
            var p = leaves(b, 0).filter(function(l) { return !!l.browser })[0]
            check(!!p, "moved: its web page there")
            near(p.paneTopShare, sizes.top, "moved: its top as it was")
            near(p.paneHeightShare, sizes.bottom, "moved: its bottom as it was")
            near(p.paneLeftShare, sizes.left, "moved: its left edge as it was")
            check(p._topCut > 0 && p._heightCut > 0 && p._leftCut > 0, "moved: the three rooms drawn")
            // An Android pane's edges, saved and restored: its tab closed and
            // reopened.
            row = -1
            for (var r = 0; r < a.tabCount && row < 0; r++)
                if (leaves(a, r).some(function(l) { return !!l.android })) row = r
            pane = leaves(a, row).filter(function(l) { return !!l.android })[0]
            pane.paneTopShare = 0.1
            pane.paneHeightShare = 0.8
            pane.paneLeftShare = 0.1
            tabsOf(a).currentIndex = row
            until(function() { return pane._topCut > 0 && pane._heightCut > 0 && pane._leftCut > 0 }, "the Android pane's edges moved")
        },
        function() {
            tabsBefore = a.tabCount
            tabsOf(a).closeTab(row)
            until(function() { return a.tabCount === tabsBefore - 1 }, "the Android pane's tab closed")
        },
        function() {
            app.reopenClosedTab()
            until(function() { return a.tabCount === tabsBefore && leaves(a, row).some(function(l) { return !!l.android }) && ready(a, row) }, "its tab reopened")
        },
        function() { pause(500) },
        function() {
            var p = leaves(a, row).filter(function(l) { return !!l.android })[0]
            near(p.paneTopShare, 0.1, "Android reopened: its top as it was")
            near(p.paneHeightShare, 0.8, "Android reopened: its bottom as it was")
            near(p.paneLeftShare, 0.1, "Android reopened: its left edge as it was")
            // [Q | R] over P, Q shortened from its bottom, R closed: Q keeps
            // its share at the divider over P, and split side by side, both
            // halves keep it. P closed then: Q, the tab's only pane, fills
            // it and keeps no share to bring back at a later split.
            tabsOf(a).addTab()
            row = a.tabCount - 1
            until(function() { return ready(a, row) }, "a tab for [Q | R] over P")
        },
        function() {
            root(a, row).split(Qt.Vertical)
            until(function() { return leaves(a, row).length === 2 && ready(a, row) }, "split down")
        },
        function() {
            leaves(a, row)[0].split(Qt.Horizontal)
            until(function() { return leaves(a, row).length === 3 && ready(a, row) }, "its top split right")
        },
        function() { pause(500) },
        function() {
            pane = leaves(a, row)[0]
            drag(pane, 0.5, 0.8, 0, -60)
        },
        function() { pause(300) },
        function() {
            letGo()
            check(pane.paneHeightShare < 1 && pane._heightCut > 0, "Q's bottom moved up")
            root(a, row).closePane(leaves(a, row)[1])
            until(function() { return leaves(a, row).length === 2 }, "R closed")
        },
        function() { pause(300) },
        function() {
            // Q is shown by the pane that held [Q | R] now.
            pane = leaves(a, row)[0]
            sizes = pane.paneHeightShare
            check(sizes < 1 && pane._heightCut > 0, "R closed: Q's bottom share kept, its room drawn")
            pane.split(Qt.Horizontal)
            until(function() { return leaves(a, row).length === 3 && ready(a, row) }, "Q split right")
        },
        function() { pause(300) },
        function() {
            var l = leaves(a, row)
            same([l[0].paneHeightShare, l[1].paneHeightShare].join(), [sizes, sizes].join(), "Q's halves keep its bottom share")
            same(shares(l[2]), "0,1,0,1", "P, never shortened, has none")
            root(a, row).closePane(l[1])
        },
        function() { until(function() { return leaves(a, row).length === 2 }, "a half of Q closed") },
        function() { root(a, row).closePane(leaves(a, row)[1]); until(function() { return leaves(a, row).length === 1 }, "P closed") },
        function() { pause(300) },
        function() {
            var only = leaves(a, row)[0]
            same(shares(only), "0,1,0,1", "the tab's only pane: no share kept")
            only.split(Qt.Vertical)
            until(function() { return leaves(a, row).length === 2 && ready(a, row) }, "split again")
        },
        function() { pause(300) },
        function() {
            var l = leaves(a, row)
            same(shares(l[0]) + " " + shares(l[1]), "0,1,0,1 0,1,0,1", "split again: no share drawn unasked")
            // Over a page, pressed where both edges are offered: the cursor
            // follows the way the drag picks. Then the pane closed with the
            // button still down: Qt has it let go, and the release that
            // comes to the page, out of the window, changes nothing.
            tabsOf(a).addTab()
            row = a.tabCount - 1
            until(function() { return ready(a, row) }, "a tab for [page | T] over C")
        },
        function() {
            root(a, row).split(Qt.Vertical)
            until(function() { return leaves(a, row).length === 2 && ready(a, row) }, "split down")
        },
        function() {
            leaves(a, row)[0].split(Qt.Horizontal, kinds[1].open, false, true)
            until(function() {
                var l = leaves(a, row)
                return l.length === 3 && !!l[0].browser && !l[0].browser.loading && ready(a, row)
            }, "a page beside a terminal")
        },
        function() { pause(700) },
        function() {
            pane = leaves(a, row)[0]
            same(zones(pane), "1,1,2,2,3", "over the page: the cursor by the nearest edge")
            under = leaves(a, row)[2]
            probe.holdKeys(2)
            hover(pane, 0.5, 0.88)
        },
        function() { pause(300) },
        function() { same(cursorOver(pane), Qt.SizeVerCursor, "Option over the page by its bottom: up and down"); hover(pane, 0.04, 0.6) },
        function() { pause(300) },
        function() { same(cursorOver(pane), Qt.SizeHorCursor, "by its left side: left and right"); hover(pane, 0.5, 0.55) },
        function() { pause(300) },
        function() { same(cursorOver(pane), Qt.SizeAllCursor, "in its middle: four ways"); hover(under, 0.5, 0.25) },
        function() { pause(300) },
        function() { same(cursorOver(under), Qt.SizeVerCursor, "over the terminal under it, by its top: up and down"); hover(under, 0.97, 0.6) },
        function() { pause(300) },
        function() {
            same(cursorOver(under), Qt.SizeHorCursor, "by its right side: left and right")
            var p = point(pane, 0.15, 0.6)
            probe.holdKeys(2)
            probe.pressInView(a, p.x, p.y, 2, true)
        },
        function() { pause(200) },
        function() {
            same(probe.resizeCursorShown(), 2, "pressed by the page's left side: left and right, before the drag picks")
            var p = point(pane, 0.15, 0.6); probe.moveInView(a, p.x, p.y - 10, 2)
        },
        function() { var p = point(pane, 0.15, 0.6); probe.moveInView(a, p.x + 1, p.y - 30, 2) },
        function() { pause(200) },
        function() {
            check(pane.paneHeightShare < 1, "the page's bottom follows the drag up (" + pane.paneHeightShare.toFixed(3) + ")")
            same(probe.resizeCursorShown(), 1, "the cursor over the page: up and down, the way the drag picked")
            same(probe.qtButtons(), 1, "Qt has the button down")
            root(a, row).closePane(pane)
            until(function() { return leaves(a, row).length === 2 }, "the page's pane closed mid-drag")
        },
        function() { pause(200) },
        function() {
            same(probe.qtButtons(), 0, "the page's pane closed: Qt has the button let go")
            var p = point(leaves(a, row)[0], 0.5, 0.5)
            probe.releaseInView(a, p.x, p.y, 2)
            letGo()
        },
        function() { pause(200) },
        function() {
            same(probe.qtButtons(), 0, "the release to the closed page: Qt has none down")
        }
    ]
}
