// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The tooltips of the glyphs of a pane's header, the pointer resting on one:
// the repository's address, the expand glyphs', Chat View's, the pins', the note's, the
// handover's and a remote client's. Each opens by its glyph, under it, within
// 20 pixels of it and in the window: not in the middle of the header, which
// in a wide pane is far from a glyph at its end, nor over the tab strip. So
// in a tab split side by side, the pane on the right with each of them shown,
// and once more split top and bottom, in both of its panes.
import QtQuick
DashboardDriver {
    id: t
    patience: 15000
    readonly property string dir: probe.env("MOVETAB_DIR")
    readonly property string pictures: probe.env("PICTURES")
    property var leftPane: null
    property var rightPane: null
    property var lowerPane: null
    property var rightTerminal: null
    property bool lockWas: true
    property var at: null
    property var tested: []

    function write(name, value) {
        probe.run("cat > '" + dir + "/" + name + ".part' <<'XXX'\n" + JSON.stringify(value) + "\nXXX\nmv '" + dir + "/" + name
                  + ".part' '" + dir + "/" + name + ".json'")
    }
    function header(leaf) {
        var replies = all(leaf, function(i) { return i.objectName === "paneRepliesGlyph" }, true)[0]
        return replies ? replies.parent.parent : null
    }
    /// The glyphs of the leaf's header shown, by name.
    function glyphs(leaf) {
        var h = header(leaf), out = {}
        function one(name, test) { var g = all(h, test, true)[0]; if (g && g.visible && g.width > 0) out[name] = g }
        one("repo", function(i) { return i.repoName !== undefined && i.url !== undefined })
        one("wide", function(i) { return i.horizontal === true && i.applies !== undefined })
        one("tall", function(i) { return i.horizontal === false && i.applies !== undefined })
        one("whole", function(i) { return i.symbol === "arrow.up.left.and.arrow.down.right" || i.symbol === "arrow.down.right.and.arrow.up.left" })
        one("chat", function(i) { return i.objectName === "paneRepliesGlyph" })
        one("pins", function(i) { return i.objectName === "panePins" })
        one("handover", function(i) { return i.symbol === "sparkles" })
        one("remote", function(i) { return i.symbol === "binoculars.fill" })
        one("note", function(i) { return i.objectName === "paneNoteGlyph" })
        return out
    }
    /// The tooltips open: Qt's popup items shown in the window's overlay.
    function tips() {
        return all(windowRoot(), function(i) { return String(i).indexOf("QQuickPopupItem") === 0 && i.visible && i.opacity > 0.9 }, false)
    }
    function words(item) {
        return all(item, function(i) { return typeof i.text === "string" && i.visible && i.text !== "" }, false)
            .map(function(i) { return i.text.replace(/\n/g, " / ") }).join(" / ")
    }
    function rect(item) { var p = item.mapToItem(null, 0, 0); return { x: p.x, y: p.y, w: item.width, h: item.height } }
    function moveOff(leaf) {
        var p = leaf.mapToItem(null, leaf.width / 2, leaf.height / 2)
        probe.mouse(a, 1, p.x, p.y)
    }
    /// Steps resting the pointer on each glyph of `which` shown in the leaf's
    /// header, `where` naming the pane, and checking its tooltip.
    function tipsOf(leafOf, which, where) {
        var out = []
        which.forEach(function(name) {
            out.push(function() {
                at = { leaf: leafOf(), name: name, where: where }
                var g = glyphs(at.leaf)[name]
                if (!g) { say("      not shown: " + name + where); pause(10); return }
                at.glyph = g
                var c = g.mapToItem(null, g.width / 2, g.height / 2)
                for (var i = 4; i >= 0; i--) probe.mouse(a, 1, c.x - i * 2, c.y)
                pause(900)
            })
            out.push(function() {
                if (!at.glyph) { pause(10); return }
                var open = tips()
                if (!check(open.length === 1, "one tooltip open, the pointer on " + name + where + ": " + open.length)) { moveOff(at.leaf); pause(400); return }
                var tip = rect(open[0]), g = rect(at.glyph)
                var dx = Math.max(0, tip.x - (g.x + g.w), g.x - (tip.x + tip.w))
                var dy = Math.max(0, tip.y - (g.y + g.h), g.y - (tip.y + tip.h))
                say("      " + name + where + ": glyph " + Math.round(g.x) + "," + Math.round(g.y) + " " + g.w + "x" + g.h
                    + ", its tip " + Math.round(tip.x) + "," + Math.round(tip.y) + " " + Math.round(tip.w) + "x" + Math.round(tip.h)
                    + ": \"" + words(open[0]) + "\"")
                check(dx <= 20 && dy <= 20, name + where + ": its tip by it, " + Math.round(dx) + " px across, " + Math.round(dy) + " px down")
                check(tip.y >= g.y + g.h - 1, name + where + ": under it")
                check(tip.x >= 0 && tip.y >= 0 && tip.x + tip.w <= a.width && tip.y + tip.h <= a.height, name + where + ": in the window")
                same(all(open[0], function(i) { return i instanceof Text && i.visible && i.text !== "" }, false).filter(function(i) { return String(i.color) !== "#ffffff" }).length, 0, name + where + ": its words white")
                tested.push(name + where)
                // Drawn before the pointer leaves: a grab is drawn with the
                // next frame.
                if (name === "chat" || name === "wide") picture(name + where.replace(/^, the /, "-").replace(/ /g, "-"))
                pause(300)
            })
            out.push(function() {
                moveOff(at.leaf)
                until(function() { return tips().length === 0 }, "the tip gone")
            })
        })
        return out
    }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/headtips-" + name + ".png"
        windowRoot().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    readonly property var everyGlyph: ["repo", "wide", "tall", "whole", "chat", "pins", "handover", "remote", "note"]

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            // A repository with a made-up remote, for the header's address.
            probe.run("mkdir -p '" + dir + "/repo' && cd '" + dir + "/repo' && git -c init.defaultBranch=main init -q"
                      + " && git remote add origin https://example.com/test/headtips.git")
            leaves(a, 0)[0].split(Qt.Horizontal)
            until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside the first")
        },
        function() {
            leftPane = leaves(a, 0)[0]
            rightPane = leaves(a, 0)[1]
            type(rightPane, "cd '" + dir + "/repo'\n")
            until(function() { return rightPane.terminal.gitBranch === "main" && rightPane.terminal.gitRemoteUrl !== "" }, "the right pane in the repository")
        },
        function() {
            rightPane.terminal.pinReply({ key: "headtips-1", label: "Paul", mine: false, text: "A reply pinned for the test.", when: Date.now() })
            write("handovers", { [sid(rightPane)]: sid(leftPane) })
            lockWas = app.appSettings.lockRemotePanes
            app.appSettings.lockRemotePanes = false
            write("remote", { [sid(rightPane)]: "Test phone" })
            until(function() { return rightPane.handedOver.length > 0 && rightPane.terminal.remoteOwnsSize }, "handed over, a remote client on it")
        },
        function() {
            var shown = Object.keys(glyphs(rightPane))
            same(shown.join(" "), "repo whole chat pins handover remote note", "the right pane's glyphs shown")
            rightTerminal = rightPane.terminal
            moveOff(leftPane)
            pause(300)
        }
    ].concat(tipsOf(function() { return rightPane }, everyGlyph, ", the right pane"),
             tipsOf(function() { return leftPane }, everyGlyph, ", the left pane"), [
        function() {
            rightPane.split(Qt.Vertical)
            until(function() { return leaves(a, 0).length === 3 && ready(a, 0) }, "the right pane split top and bottom")
        },
        function() {
            // A split leaf holds its terminal in a pane of its own, top or left.
            var ls = leaves(a, 0)
            rightPane = ls[1]
            lowerPane = ls[2]
            same(rightPane.terminal, rightTerminal, "the right pane's terminal on top")
            pause(300)
        }
    ], tipsOf(function() { return rightPane }, everyGlyph, ", the top right pane"),
       tipsOf(function() { return lowerPane }, everyGlyph, ", the bottom right pane"), [
        function() {
            say("      tested: " + tested.join("; "))
            check(tested.length >= 16, "16 tooltips or more: " + tested.length)
            write("remote", {})
            write("handovers", {})
            rightTerminal.unpinAllReplies()
            until(function() { return !rightTerminal.remoteOwnsSize && rightPane.handedOver.length === 0 }, "the right pane let go")
        },
        function() { app.appSettings.lockRemotePanes = lockWas }
    ])
}
