// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The header of a tab's only pane: none at a shell; with an AI tool in it, the
// Chat View's glyph, and the mark of an Orchestrator, which keeps the header
// once the tool has quit; as the person has headers shown or hidden; and one
// header, not two, for the pane left when the one beside it closes.
import QtQuick
Driver {
    id: t
    property var a
    property int full: 0        // the terminal's height with no header
    property var hover: null    // tells whether the person's own pointer rests on the pane, which shows a hidden header
    function leaf() { return leaves(a, 0)[0] }
    function named(name) { return all(root(a, 0), function(i) { return i.objectName === name }).filter(function(i) { return i.visible }) }
    function tall() { return Math.round(leaf().terminal.height) }
    function claude(on) { on ? type(leaf(), "(exec -a claude /bin/bash -c 'read x; echo $x')\n") : type(leaf(), "bye\n") }
    function headed(want, what) {
        same(leaf().paneHeaderVisible, want, what)
        same(named("paneRepliesGlyph").length, want ? 1 : 0, what + ": the Chat View's glyph")
        if (!want || leaf()._paneHeaderOnFrame) return
        same(tall(), full - leaf().paneHeaderHeight, what + ": the terminal under it")
    }
    steps: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return leaves(a, 0).length === 1 && pid(leaf()) > 0 }, "the first shell") },
        function() { pause(500) },
        function() { full = tall(); headed(false, "a shell alone"); claude(true); until(function() { return leaf().terminal.aiRunning }, "the tool") },
        function() { pause(300) },
        function() {
            headed(true, "an AI tool alone")
            same(named("paneHeaderOrchestrator").length, 0, "no Orchestrator yet")
            tabsOf(a).setOrchestrator(leaf(), "person")
            hover = Qt.createQmlObject("import QtQuick; HoverHandler {}", leaf())
            leaf().paneHeaderShown = false
            pause(400)
        },
        function() {
            same(named("paneHeaderOrchestrator").length, hover.hovered ? 1 : 0, "hidden, as the person has it" + (hover.hovered ? ", but for the pointer over it" : ""))
            same(tall(), full, "taking no room")
            leaf().paneHeaderShown = true
            pause(400)
        },
        function() {
            same(named("paneHeaderOrchestrator").length, 1, "the Orchestrator's mark")
            claude(false)
            until(function() { return !leaf().terminal.aiRunning }, "the tool gone")
        },
        function() { headed(true, "the Orchestrator's pane at a shell"); root(a, 0).split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && pid(leaves(a, 0)[1]) > 0 }, "a split") },
        function() { same(named("paneRepliesGlyph").length, 2, "a header each"); root(a, 0).closePane(leaves(a, 0)[1]); until(function() { return leaves(a, 0).length === 1 }, "one left") },
        function() { pause(600) },
        function() {
            headed(true, "the one left")
            same(named("paneHeaderOrchestrator").length, 1, "its mark, once")
            tabsOf(a).setOrchestrator(leaf(), "")
            pause(400)
        },
        function() { headed(false, "no Orchestrator, no tool"); same(tall(), full, "all the room again") }
    ]
}
