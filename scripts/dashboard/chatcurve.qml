// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
import QtQuick
import QtQuick.Controls
// A Chat View drawn through its profile's shaders (ChatScreen), its screen
// bent as far as a profile can have it, in a thick frame: what the person
// does reaches what is seen (CurvedPointer). Where a thing is seen is read
// from the window's picture (Probe.seenAt), and the Mac's clicks, drags,
// scrolls, pinches and drops go there.
DashboardDriver {
    id: t
    patience: 15000
    readonly property string chatId: "cccccccc-1111-4bbb-8ccc-eeeeeeeeeeee"
    property var pane: null
    property var pointer: null      // the CurvedPointer
    property var spot: null
    property real kept: 0
    property string command: ""
    property string line: "The quick brown fox jumps over the lazy dog"

    function named(name, nth) { var l = all(view, function(i) { return i.objectName === name && i.visible }, nth === undefined); return l[nth === undefined ? 0 : nth < 0 ? l.length + nth : nth] || null }
    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function rounded(p) { return p.x.toFixed(1) + "," + p.y.toFixed(1) }
    /// The middle of `item` as it is seen in the window, and that the pointer
    /// has its edges where they are seen, a pixel or two apart.
    function seen(item, what) {
        var r = probe.seenAt(a, item), at = Qt.point(r.x + r.width / 2, r.y + r.height / 2)
        if (!check(r.width > 0, what + ": seen in the window's picture")) return at
        var x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9
        for (var i = 0; i <= 80; i++) {
            var f = (i % 20) / 20, side = Math.floor(i / 20) % 4, w = item.width, h = item.height
            var p = side === 0 ? pointer.inWindow(item, f * w, 0) : side === 1 ? pointer.inWindow(item, w, f * h)
                  : side === 2 ? pointer.inWindow(item, w - f * w, h) : pointer.inWindow(item, 0, h - f * h)
            x0 = Math.min(x0, p.x); y0 = Math.min(y0, p.y); x1 = Math.max(x1, p.x); y1 = Math.max(y1, p.y)
        }
        var flat = item.mapToItem(view, item.width / 2, item.height / 2)
        say("      " + what + ": seen from " + rounded(r) + " to " + rounded(Qt.point(r.x + r.width, r.y + r.height)) + ", worked out from "
            + rounded(Qt.point(x0, y0)) + " to " + rounded(Qt.point(x1, y1)) + "; not bent its middle would be at "
            + rounded(view.parent.parent.mapToItem(null, view.parent.x + flat.x, view.parent.y + flat.y)))
        check(x0 < r.x + 3 && y0 < r.y + 3 && x1 > r.x + r.width - 3 && y1 > r.y + r.height - 3, what + ": seen where the pointer has it")
        return at
    }
    /// The place of character `i` of `edit`, in the window, as it is seen.
    function letter(edit, i) {
        var r = edit.positionToRectangle(i), n = edit.positionToRectangle(i + 1)
        return pointer.inWindow(edit, n.y === r.y ? r.x + (n.x - r.x) * 0.25 : r.x, r.y + r.height / 2)
    }
    function textOf(needle) {
        return all(view, function(i) { return i.linkAt !== undefined && i.positionToRectangle !== undefined && i.visible
                                              && i.getText(0, i.length).indexOf(needle) >= 0 }, false)[0] || null
    }
    function click(at, count) { probe.clickInView(a, at.x, at.y, false, 0, count || 1) }
    function away() { return Qt.styleHints.mouseDoubleClickInterval + 100 }

    steps: [
        function() { a = app.windows[0]; a.width = 1000; a.height = 800; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            pane = leaves(a, 0)[0]
            type(pane, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + chatId + " 1000 0 pictures\n")
            until(function() { return pane.terminal.aiRunning && pane.terminal.aiSession && pane.terminal.aiSession.sessionId === chatId }, "an AI tool")
        },
        function() {
            probe.reduceMotion(true)
            var p = pane.paneProfileSettings
            p.screenCurvature = 1; p.frameSize = 0.5; p.margin = 10; p._backgroundColor = "#000000"; p._fontColor = "#ffffff"
            p.bloom = 0; p.burnIn = 0; p.staticNoise = 0; p.jitter = 0; p.glowingLine = 0; p.flickering = 0; p.horizontalSync = 0
            p.rgbShift = 0; p.ambientLight = 0; p.chromaColor = 0; p.contrast = 1; p.brightness = 0.5; p.blinkingCursor = false
            pane.terminal.repliesLook = "profileColors"
            pane.terminal.repliesOnly = true
            until(function() { view = pane.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            pointer = view.parent.transform[0]
            check(view.screened, "the view is drawn through its profile's shaders")
            check(pointer !== undefined && pointer.curvature > 0 && pointer.frameSize.width > 0, "bent, in a frame: " + pointer.curvature + ", " + pointer.frameSize)
            put(1000, -1, true, "Where is it?")
            put(1000, 1001, false, "```php\nreturn 42;\n```\nA [link](https://example.com/seen) here, and https://example.com/page too.\n\n" + line + ".")
            pause(500)
        },
        // ---- a button, near the left edge
        function() { probe.clearClipboard(); spot = seen(named("repliesCodeCopy"), "a code block's Copy"); click(spot); pause(200) },
        function() {
            same(probe.clipboardText(), "return 42;", "a click where Copy is seen copies the code")
            spot = seen(named("repliesSend"), "Send, in the bottom right corner")
            click(spot)
            pause(200)
        },
        function() {
            // ---- a Markdown link's address, and a web address's line with
            // Command held
            var e = textOf("link here"), i = e.getText(0, e.length).indexOf("link")
            spot = letter(e, i + 1)
            probe.mouse(a, 1, spot.x, spot.y, 0)
            pause(300)
        },
        function() {
            var tip = Array.prototype.find.call(view.resources, function(o) { return o && o.objectName === "repliesLinkTip" })
            check(!!tip && tip.visible && tip.text === "https://example.com/seen", "the pointer over a link where it is seen: its address shown")
            if (tip) {
                var p = tip.contentItem.parent.mapToItem(null, 0, 0)
                check(p.x > spot.x && p.x < spot.x + 30 && p.y > spot.y && p.y < spot.y + 40, "beside the pointer, " + rounded(p) + " for " + rounded(spot))
            }
            var e = textOf("example.com/page"), i = e.getText(0, e.length).indexOf("example.com/page")
            spot = letter(e, i + 5)
            probe.mouse(a, 1, spot.x, spot.y, 8)
            check(!!view._hover && view._hover.url === "https://example.com/page", "Command held over a web address where it is seen: it is found")
            var under = named("repliesTargetLine")
            check(!!under && under.parent === e, "and underlined")
            probe.mouse(a, 1, spot.x, spot.y, 0)
            // ---- a drag over a card's words
            var e = textOf(line), i = e.getText(0, e.length).indexOf("quick")
            var p = letter(e, i), q = letter(e, i + 15)
            probe.dragInView(a, p.x, p.y, q.x, q.y, 6)
            pause(300)
        },
        function() {
            var e = textOf(line)
            same(e.selectedText, "quick brown fox", "a drag over words as they are seen picks them")
            e.deselect()
            pause(away())
        },
        // ---- the prompt box: its caret, the Mac's candidates, Option-click
        function() { click(seen(named("repliesPromptArea"), "the prompt box")); pause(200) },
        function() {
            check(view.promptBox.activeFocus, "a click on the box where it is seen: the keyboard is its")
            view.promptBox.text = line
            pause(away())
        },
        function() { click(letter(view.promptBox, 10)); pause(200) },
        function() {
            same(view.promptBox.cursorPosition, 10, "a click in its text: the caret where it is seen")
            // The pointer elsewhere, the caret stays where it is seen.
            probe.moveInView(a, 500, 200)
            view.promptBox.cursorPosition = 4
            pause(200)
        },
        function() {
            var r = view.promptBox.positionToRectangle(4), at = pointer.inWindow(view.promptBox, r.x, r.y + r.height / 2)
            var mac = probe.inputMethodCaret(a)
            say("      the caret seen at " + rounded(at) + ", the Mac's at " + mac)
            check(Math.abs(mac.x - at.x) < 3 && Math.abs(mac.y + mac.height / 2 - at.y) < 4, "the Mac shows its candidates at the caret as it is seen")
            // Option held, as the Mac has it.
            var o = letter(view.promptBox, 21)
            probe.holdKeys(2)
            probe.clickInView(a, o.x, o.y, false, 2, 1)
            pause(away())
        },
        function() {
            probe.holdKeys(0)
            same(view.promptBox.cursorPosition, 21, "an Option-click in its text: the caret there")
            view.promptBox.text = ""
            // ---- the commands
            view.promptBox.forceActiveFocus()
            probe.insertText(a, "/")
            until(function() { return view.slashShown && !!named("repliesSlashRow", 2) }, "the commands")
        },
        function() {
            var row = named("repliesSlashRow", 2)
            command = "/" + row.name
            click(seen(row, "a command's row"))
            // Picked: sent, or in the box for what it takes.
            until(function() { return view.promptBox.text.indexOf(command) === 0 || probe.run("cat ~/.claude/standin-" + chatId + ".input").indexOf(command) >= 0 },
                  "a click on " + command + " where it is seen picks it")
        },
        function() {
            view.promptBox.text = ""
            for (var i = 2; i < 30; i++) put(1000 + i * 10, -1, true, "Prompt " + i)
            pause(500)
        },
        // ---- the feed: its scroll bar, the wheel and a pinch, the last on the frame
        function() {
            var bar = view.feed.ScrollBar.vertical
            kept = view.feed.contentY
            var p = pointer.inWindow(bar.contentItem, bar.contentItem.width / 2, bar.contentItem.height / 2)
            var q = pointer.inWindow(bar.contentItem, bar.contentItem.width / 2, bar.contentItem.height / 2 - 200)
            probe.dragInView(a, p.x, p.y, q.x, q.y, 8)
            pause(300)
        },
        function() {
            check(view.feed.contentY < kept - 100, "the scroll bar drags where it is seen: " + kept.toFixed(0) + " to " + view.feed.contentY.toFixed(0))
            kept = view.feed.contentY
            var s = pane.terminal.mapToItem(null, 0, 0)
            probe.wheelInView(a, s.x + 5, s.y + pane.terminal.height / 2, 2, 0, false)
            pause(600)
        },
        function() {
            check(view.feed.contentY < kept - 20, "the wheel over the frame scrolls the feed: " + kept.toFixed(0) + " to " + view.feed.contentY.toFixed(0))
            kept = view.textSize
            probe.pinchInView(a, a.width - 5, 400, [0.1, 0.1, 0.1])
            pause(600)
        },
        function() {
            check(view.textSize > kept, "a pinch over the frame zooms the view: " + kept + " to " + view.textSize)
            view.promptBox.text = ""
            // ---- a file dropped
            spot = pointer.inWindow(named("repliesPromptArea"), 40, 12)
            check(probe.dragOver(a, spot.x, spot.y, ["file:///private/tmp/some%20file.txt"]) > 0, "a file over the box as it is seen is taken")
            pause(200)
        },
        function() { check(probe.drop(a, spot.x, spot.y) > 0, "and dropped"); pause(300) },
        function() {
            check(view.promptBox.text.indexOf("some") >= 0, "its path is written: " + view.promptBox.text)
            view.promptBox.text = ""
            // ---- the menus
            view.feed.contentY = view.feed.contentHeight - view.feed.height
            pause(300)
        },
        function() {
            probe.forgetMenu()
            spot = seen(named("repliesCard", -1), "the last card, by the right edge")
            probe.contextClickInView(a, spot.x, spot.y, false)
            pause(200)
        },
        function() {
            var m = probe.menuShown()
            check(m.indexOf("Copy") >= 0, "a right click on a card where it is seen opens its menu: " + m.slice(0, 4))
            probe.forgetMenu()
            // The frame: the view's menu, the keyboard to its box, nothing to
            // the terminal under it.
            named("repliesFeed").forceActiveFocus()
            probe.contextClickInView(a, a.width - 6, a.height - 6, false)
            pause(200)
        },
        function() {
            var m = probe.menuShown()
            check(m.length > 0 && m.indexOf("Paste") < 0, "a right click on the frame opens the view's menu: " + m.slice(0, 4))
            check(view.promptBox.activeFocus, "a press on the frame gives the box the keyboard")
            if (probe.env("PICTURES") !== "") probe.pictureOfWindow(a, 0, 0, a.width, a.height, probe.env("PICTURES") + "/curved.png")
        }
    ]
}
