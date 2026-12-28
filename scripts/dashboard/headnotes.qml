// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The note glyph in every pane's header, with a note or without: the pane's
// own in a terminal of a split tab, the tab's in a browser pane, a blank sheet
// while there is none. And the header's glyphs growing under the pointer, a
// toolbar's too, and shrinking back. With the stand-in for the daemon. cocoa
// only.
import QtQuick
DashboardDriver {
    id: t
    patience: 15000
    property var terminalPane: null
    property var webPane: null
    property var reload: null
    readonly property string pictures: probe.env("PICTURES")

    function note(leaf) { return named(leaf, "paneNoteGlyph") }
    /// The pointer put on `item`: with each look, for the person's own may move over the window meanwhile.
    function point(item) { var p = item.mapToItem(null, item.width / 2, item.height / 2); probe.mouse(a, 1, p.x - 2, p.y); probe.mouse(a, 1, p.x, p.y) }
    function off() { var p = terminalPane.mapToItem(null, terminalPane.width / 2, terminalPane.height / 2); probe.mouse(a, 1, p.x, p.y) }
    function picture(name) {
        if (pictures === "") return
        var r = a.contentItem; while (r.parent) r = r.parent
        r.grabToImage(function(result) { result.saveToFile(pictures + "/headnotes-" + name + ".png") })
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1300; a.height = 700; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            leaves(a, 0)[0].split(Qt.Horizontal, { paneKind: "browser", url: "data:text/html,<title>N</title>page" })
            until(function() { return leaves(a, 0).length === 2 && leaves(a, 0)[1].browser }, "a browser pane beside it")
        },
        function() {
            terminalPane = leaves(a, 0)[0]
            webPane = leaves(a, 0)[1]
            same(sessionManager.panesSupported, true, "a daemon with pane notes")
            check(note(terminalPane).visible && note(webPane).visible, "a note glyph in both headers, with no note")
            same(note(terminalPane).symbol + " " + note(webPane).symbol, "note note", "blank sheets")
            same(terminalPane.paneNoteOwn + " " + webPane.paneNoteOwn, "true false", "the terminal's own, the page's tab's")
            terminalPane.terminal.writeNote(false, "of the pane", 0)
            until(function() { return note(terminalPane).symbol === "note.text" }, "the terminal's sheet written on")
        },
        function() {
            same(note(webPane).symbol, "note", "the tab's still blank")
            sessionManager.writeTabNote(tabsOf(a).tabsModel.get(0).tabUuid, "of the tab", 0)
            until(function() { return note(webPane).symbol === "note.text" }, "the tab's sheet written on, in the browser pane")
        },
        function() { until(function() { point(note(webPane)); return note(webPane).scale > 1.4 }, "the note glyph grown under the pointer") },
        function() {
            reload = all(webPane, function(i) { return i.symbolScale !== undefined && i.enabled && i.visible && i.width === 28 }, true)[0]
            check(!!reload, "a button of the page's toolbar: " + (reload ? reload.label : ""))
            until(function() { point(reload); return reload.symbolScale > 1.24 && note(webPane).scale === 1 }, "the toolbar's button grown, the note glyph back")
        },
        function() { picture("toolbar"); pause(400) },
        function() { until(function() { point(note(terminalPane)); return note(terminalPane).scale > 1.4 }, "a terminal's note glyph grown") },
        function() { until(function() { off(); return reload.symbolScale === 1 }, "and back") }
    ]
}
