// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A click anywhere in the prompt box of a pane's Chat View gives it
// the keyboard, the caret where the click was nearest to: in its margins
// round the text (its top-left corner, under the text, by its left edge),
// on the text's own padding over and under its line, past the text's end,
// on the hint, between its buttons and round Send; on the foot of the
// text's line and its right end, where the style's scroll bars, unseen,
// once took the click and did nothing with it. Taller than the box, its
// text scrolls, and a click over what shows puts the caret on the nearest
// line wholly shown, scrolling nothing. A click on the text is still the
// text's own, and a drag over it or from under it picks text; its buttons
// still take their clicks, and the list of slash commands still shows for a
// "/" in it. Its text counts clicks by their times, as the Mac gives them: a
// click at its start, or where a word was double-clicked a while before,
// puts the caret there, a drag from there picks letters, not the whole
// paragraph, as a triple click does; and a press held still before its drag
// picks too. The clicks and drags are the person's, as the Mac hands them to
// the window, but for the press held still, the window's. Its AI tool is
// ai-standin.zsh, which nothing is sent to. cocoa only.
import QtQuick
import QtQuick.Controls
DashboardDriver {
    id: t
    readonly property string aiId: "66666666-7777-4888-9999-aaaaaaaaaaaa"
    property var ai: null
    property var view: null
    property real scrolled: 0
    readonly property string oneLine: "hello there, a prompt of one line"
    readonly property string tallText: "first line\nsecond line\nthird line\nfourth line\nfifth line\nsixth line\nseventh line\neighth line\nninth line\nlast line"

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }
    function box() { return view.promptBox }
    function area() { return named(view, "repliesPromptArea") }
    function input() { return box().parent.parent.parent }
    function reply() { return all(view, function(i) { return i.objectName === "repliesBody" && i.visible }, true)[0] }
    function clickAt(item, x, y) { var p = item.mapToItem(null, x, y); probe.clickInView(a, p.x, p.y, false, 0, 1) }
    /// A place of the box, in the prompt area.
    function inArea(item, x, y) { return area().mapFromItem(item, x, y) }
    /// The keyboard taken from the box, by the reply's text, and its caret
    /// put at `caret`, when given.
    function away(caret) {
        return function() {
            if (caret !== null) box().cursorPosition = caret
            clickAt(reply(), 6, 4)
            until(function() { return !box().activeFocus && reply().activeFocus }, "the reply's text with the keyboard")
        }
    }
    /// A click at `where()` ({x, y} in the prompt area): the box with the
    /// keyboard, its caret at `caret()`, when given.
    function clicked(what, where, caret, from) {
        return [
            away(from === undefined ? 3 : from),
            function() { var p = where(); clickAt(area(), p.x, p.y); pause(150) },
            function() {
                var p = where()
                check(box().activeFocus, what + ": the box has the keyboard (at " + Math.round(p.x) + "," + Math.round(p.y) + ")")
                if (caret) same(box().cursorPosition, caret(), what + ": the caret where the click was nearest to")
                same(view.selectedCard, "", what + ": no reply selected")
            }
        ]
    }
    function end() { return box().length }
    /// The foot of the text's line, in the box: where the scroll bar across
    /// the text would lie (Fusion's, 10 high, at the foot of the text's
    /// input).
    function foot() { return box().positionToRectangle(0).y + box().positionToRectangle(0).height - 2 }
    /// A drag at `y` of the box from its text's `from`th place (its start)
    /// to its `to`th (5th).
    function drag(y, from, to) {
        var p = box().mapToItem(null, box().positionToRectangle(from || 0).x + 1, y)
        var q = box().mapToItem(null, box().positionToRectangle(to || 5).x, y)
        probe.dragInView(a, p.x, p.y, q.x, q.y, 6)
    }
    /// The middle of the text's line at its `i`th place, in the window.
    function onText(i) { var r = box().positionToRectangle(i); return box().mapToItem(null, r.x + 2, r.y + r.height / 2) }
    /// Where on the text's line `x` of the box is.
    function onLineAt(x) { return box().positionAt(x, box().positionToRectangle(0).y + 2) }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 300\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            view._put({ at: 1000, replyAt: 1001, mine: false, sender: "", text: "A reply, its text to click.", woken: false, ended: true,
                        fresh: false, command: false, output: "", when: Date.now() })
            box().text = oneLine
            until(function() { return !!reply() }, "a reply")
        },
        function() {
            check(!input().ScrollBar.horizontal.visible && !input().ScrollBar.vertical.visible, "no scroll bar over a text that fits")
            var line = box().positionToRectangle(0)
            say("its line " + Math.round(line.y) + " to " + Math.round(line.y + line.height) + " of " + box().height + ", its foot at " + foot())
            check(foot() > line.y && foot() < line.y + line.height && foot() >= box().height - 10, "the foot of the line, where a scroll bar across would lie")
            pause(10)
        }
    ].concat(
        clicked("its top-left inner corner", function() { return { x: 4, y: 4 } }, function() { return 0 }),
        clicked("by its left edge, at the text's height", function() { return inArea(box(), -view._textInset + 5, box().height / 2) },
                function() { return 0 }),
        clicked("under the text, its margin", function() { return { x: inArea(box(), 60, 0).x, y: area().height - 3 } },
                function() { return onLineAt(60) }),
        clicked("over the text, its margin", function() { return { x: inArea(box(), 90, 0).x, y: 3 } },
                function() { return onLineAt(90) }),
        clicked("past the text's end", function() { return inArea(box(), box().width / 2, box().height / 2) }, end),
        clicked("the text's own padding, under its line", function() { return inArea(box(), 40, box().height - 2) },
                function() { return onLineAt(40) }),
        clicked("the text's own padding, over its line", function() { return inArea(box(), 40, 1) },
                function() { return onLineAt(40) }),
        clicked("on the text's line, its foot", function() { return inArea(box(), 40, foot()) },
                function() { return onLineAt(40) }),
        clicked("the text's line, its right end", function() { return inArea(box(), box().width - 4, box().height / 2) }, end),
        clicked("on the hint", function() { var h = named(view, "repliesHint"); return inArea(h, h.width / 2, h.height / 2) }, end),
        clicked("between the buttons and Send", function() { var s = named(view, "repliesSend"); return inArea(s, -4, s.height / 2) }, end),
        clicked("right of Send", function() { return { x: area().width - 3, y: area().height / 2 } }, end),
        clicked("under Send", function() { var s = named(view, "repliesSend"); return inArea(s, s.width / 2, s.height + 5) }, end), [
        function() {
            // ---- taller than the box: scrolled to its end, a click over it
            // lands in what shows
            box().text = tallText
            box().forceActiveFocus()
            box().cursorPosition = box().length
            pause(300)
        },
        function() {
            check(input().ScrollBar.vertical.visible && !input().ScrollBar.horizontal.visible, "a scroll bar down, the text taller than the box")
            check(input().contentItem.contentY > 0, "scrolled to its end: " + input().contentItem.contentY)
            t.scrolled = input().contentItem.contentY
            pause(10)
        }
    ], clicked("over the text scrolled, its margin", function() { return { x: inArea(box(), 20, 0).x, y: 3 } }, null, null), [
        function() {
            same(input().contentItem.contentY, t.scrolled, "nothing scrolled")
            var line = box().positionToRectangle(box().cursorPosition)
            check(line.y >= t.scrolled - 0.5 && line.y < t.scrolled + line.height,
                  "the caret on the first line wholly shown: " + box().cursorPosition + " at " + Math.round(line.y) + ", " + Math.round(t.scrolled))
            // ---- the buttons keep their clicks
            box().text = oneLine
            check(!ai.terminal.repliesAloud, "replies not read aloud at first")
            var b = named(view, "repliesAloud")
            clickAt(b, b.width / 2, b.height / 2)
            until(function() { return ai.terminal.repliesAloud }, "the speaker's button: replies read aloud")
        },
        function() {
            var b = named(view, "repliesAloud")
            clickAt(b, b.width / 2, b.height / 2)
            until(function() { return !ai.terminal.repliesAloud }, "and again: not")
        },
        function() { clickAt(box(), box().positionToRectangle(5).x, box().height / 2); pause(150) },
        function() {
            same(box().cursorPosition, 5, "a click on the text: the caret where it was")
            drag(box().height + 4)
            pause(150)
        },
        function() {
            same(box().selectedText, oneLine.substring(0, 5), "a drag under the text, in the box's margin: its words picked")
            box().deselect()
            // ---- clicks counted by their times
            drag(box().height / 2)
            pause(150)
        },
        function() {
            same(box().selectedText, oneLine.substring(0, 5), "a drag over the text from its start: its letters picked")
            box().deselect()
            var p = onText(0)
            probe.clickInView(a, p.x - 1, p.y, false, 0, 1)
            pause(150)
        },
        function() {
            same(box().selectedText, "", "a click at the text's start: nothing picked")
            same(box().cursorPosition, 0, "a click at the text's start: the caret there")
            var p = onText(16)
            probe.clickInView(a, p.x, p.y, false, 0, 2)
            pause(150)
        },
        function() {
            same(box().selectedText, "prompt", "a double click on a word: the word")
            // Past the double-click interval.
            pause(Qt.styleHints.mouseDoubleClickInterval + 200)
        },
        function() {
            var p = onText(16)
            probe.clickInView(a, p.x, p.y, false, 0, 1)
            pause(150)
        },
        function() {
            same(box().selectedText, "", "a click where the word was double-clicked, a while after: nothing picked")
            same(box().cursorPosition, 16, "and the caret there")
            // Past the double-click interval again: a press at once would
            // be a double click's second.
            pause(Qt.styleHints.mouseDoubleClickInterval + 200)
        },
        function() { drag(box().height / 2, 16, 19); pause(150) },
        function() {
            same(box().selectedText, "rom", "and a drag from there: its letters, not the paragraph")
            var p = onText(8)
            probe.clickInView(a, p.x, p.y, false, 0, 3)
            pause(150)
        },
        function() {
            same(box().selectedText, oneLine, "a triple click: the paragraph")
            box().deselect()
            var p = onText(6)
            probe.mouse(a, 0, p.x, p.y)
            pause(Qt.styleHints.mousePressAndHoldInterval + 300)
        },
        function() {
            var p = onText(6), q = onText(11)
            for (var i = 1; i <= 6; i++) probe.mouse(a, 1, p.x + (q.x - p.x) * i / 6, p.y)
            probe.mouse(a, 2, q.x, q.y)
            pause(150)
        },
        function() {
            same(box().selectedText, "there", "a press held still, then a drag: its letters picked")
            box().deselect()
            // ---- the slash commands' list, for a "/"
            box().text = "/"
            pause(10)
        }
    ], [away(1), function() { clickAt(area(), 4, 4); pause(150) }], [
        function() {
            check(box().activeFocus && view.slashShown, "a \"/\" in the box, clicked in its margin: the commands' list")
            box().text = ""
        }
    ])
}
