// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Typing with a reply of a pane's Chat View selected, its text or one
// of its tools with the keyboard: the keyboard goes to the prompt box and what
// is typed goes in at the box's caret, the first key included and every key
// typed fast after it, the reply let go. A dead key (⌥E on an ABC layout)
// takes the keyboard to the box as it comes, and what the input method then
// composes goes there; Space from the reply's text types a space, from a tool
// presses it. ⌘V and ⌃V paste into the box, ⌘V from the menu bar, whose key
// the reply's text does not take for itself, and at the view. ⌘C copies the
// text picked in the reply, or, none picked, the reply. Escape lets the reply
// go; Tab, Shift-Tab, Return and Space work the tools; arrow and Page keys
// type nothing. A box that takes nothing (a question waiting, drawn on the
// tool's screen as Claude Code asks one) leaves the keys where they were. The Mac's insertion with no key under it (the Character
// Viewer's) is told, with the reply's text holding the keyboard and with the
// box. Keys are the Mac's (Probe.press); the input method's composing is stood
// in for (Probe.markText, insertText): a key's own does not happen in the
// harness, not even in the box. The cards are put into the view as its reads
// of a transcript put them; its AI tool is ai-standin.zsh, which nothing is
// sent to. The clipboard is the harness's own. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "77777777-8888-4999-8aaa-bbbbbbbbbbbb"
    property var ai: null
    property var view: null
    property var box: null
    property real feedWas: 0

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }
    function press(characters, bare, code, held) { probe.press(a, characters, bare, code, held) }

    // ---- the cards' texts, synthetic
    readonly property var vocabulary: ["the", "pane", "keeps", "its", "session", "while", "a", "reply", "is", "read",
                                       "again", "and", "every", "card", "shows", "what", "was", "said", "about", "code"]
    function words(n, seed) {
        var out = []
        for (var i = 0; i < n; i++) out.push(vocabulary[(i * 7 + (seed || 0) * 3 + Math.floor(i / 5)) % vocabulary.length])
        return out.join(" ")
    }
    readonly property string longText: words(200, 1) + "."
    readonly property string promptText: words(30, 2) + "?"
    readonly property string otherText: words(120, 3) + "."
    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function bubbleOf(text) {
        return all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible && i.text === text }, true)[0] || null
    }
    function body() { var b = bubbleOf(longText); return b ? named(b, "repliesBody") : null }
    function tool(name) { var b = bubbleOf(longText), k = b ? named(b, "repliesCardTools") : null; return k ? named(k, "repliesTool" + name) : null }
    readonly property string replyKey: "1000:1001"
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    function clickMiddle(item) {
        var p = laidOut(item).mapToItem(null, item.width / 2, item.height / 2)
        probe.clickInView(a, p.x, p.y, false, 0, 1)
    }
    /// The box holding `text`, its caret at `caret` (its end when left out),
    /// then a click on the reply's text: selected, its text with the keyboard.
    function selectWith(text, caret, what) {
        return [
            function() {
                box.text = text
                box.cursorPosition = caret === undefined ? text.length : caret
                clickMiddle(body())
                until(function() { return body().activeFocus && view.selectedCard === replyKey }, what + ": the reply selected, its text with the keyboard")
            },
            function() { check(!box.activeFocus, what + ": not the box"); pause(10) }
        ]
    }
    /// The keyboard in the box, `text` in it, its caret at `caret`, the reply let go.
    function inTheBox(text, caret, what) {
        until(function() { return box.activeFocus && box.text === text }, what)
        return function() {
            same(box.cursorPosition, caret, what + ": the caret after it")
            same(view.selectedCard, "", what + ": the reply let go")
            pause(10)
        }
    }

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
            box = view.promptBox
            // Cards before and after it, for a feed that scrolls both ways.
            for (var i = 1; i <= 4; i++) {
                put(i * 100, -1, true, words(20, i) + "?")
                put(i * 100, i * 100 + 1, false, words(90, i + 4) + ".")
            }
            put(1000, -1, true, promptText)
            put(1000, 1001, false, longText)
            put(2000, -1, true, "You: " + promptText)
            put(2000, 2001, false, otherText)
            for (var j = 1; j <= 4; j++) {
                put(3000 + j * 100, -1, true, words(20, j + 8) + "?")
                put(3000 + j * 100, 3000 + j * 100 + 1, false, words(90, j + 12) + ".")
            }
            until(function() { return !!bubbleOf(otherText) && !!body() }, "the cards")
        },
        function() {
            view.feed.contentY = Math.max(0, body().mapToItem(view.feed.contentItem, 0, 0).y - 40)
            view.following = false
            pause(300)
        }
    ].concat(selectWith("ab", 1, "typing fast"), [
        function() {
            // ---- five keys in a row, no wait between them: the first moves
            // the keyboard, the rest find it there
            press("H", "h", 4, 4)
            press("e", "e", 14, 0)
            press("l", "l", 37, 0)
            press("l", "l", 37, 0)
            press("o", "o", 31, 0)
            t.next = inTheBox("aHellob", 6, "typed with the reply's text holding the keyboard: in the box, at its caret")
        }
    ], [function() { t.next() }], selectWith("", undefined, "an empty box"), [
        function() {
            press("w", "w", 13, 0)
            press("o", "o", 31, 0)
            t.next = inTheBox("wo", 2, "typed into an empty box")
        }
    ], [function() { t.next() }], selectWith("x", undefined, "a dead key"), [
        function() {
            // ---- ⌥E on ABC: no text, an accent that waits for the next key
            press("", "e", 14, 2)
            check(box.activeFocus, "⌥E: the box with the keyboard as the key comes")
            same(view.selectedCard, "", "⌥E: the reply let go")
            same(box.text, "x", "⌥E: nothing typed yet")
            probe.markText(a, "\u00b4")
            pause(100)
        },
        function() {
            check(box.inputMethodComposing && box.preeditText === "\u00b4", "⌥E: its accent composing in the box: \"" + box.preeditText + "\"")
            probe.insertText(a, "\u00e9")
            t.next = inTheBox("x\u00e9", 2, "⌥E, E: é in the box")
        }
    ], [function() { t.next() }], selectWith("", undefined, "the tools"), [
        // ---- the tools' keys work them; a letter on one types
        function() { press("\t", "\t", 48, 0); until(function() { return tool("Copy").activeFocus }, "Tab: Copy with the keyboard") },
        function() { press("\t", "\t", 48, 0); until(function() { return tool("Translate").activeFocus }, "Tab: Translate next") },
        function() { press("\u0019", "\t", 48, 4); until(function() { return tool("Copy").activeFocus }, "Shift-Tab: Copy again") },
        function() {
            probe.clearClipboard()
            press(" ", " ", 49, 0)
            until(function() { return probe.clipboardText() === longText }, "Space on Copy: copied")
        },
        function() {
            check(tool("Copy").activeFocus && box.text === "" && view.selectedCard === replyKey, "Space on Copy: no space typed, Copy still with the keyboard")
            probe.clearClipboard()
            press("\r", "\r", 36, 0)
            until(function() { return probe.clipboardText() === longText }, "Return on Copy: copied")
        },
        function() {
            check(tool("Copy").activeFocus && box.text === "", "Return on Copy: nothing typed")
            press("z", "z", 6, 0)
            t.next = inTheBox("z", 1, "a letter on Copy: in the box")
        }
    ], [function() { t.next() }], selectWith("a", undefined, "Space"), [
        function() {
            press(" ", " ", 49, 0)
            press("b", "b", 11, 0)
            t.next = inTheBox("a b", 3, "Space and B from the reply's text: in the box")
        }
    ], [function() { t.next() }], selectWith("", undefined, "⌘C"), [
        function() {
            // ---- ⌘C from the menu bar, which first asks the reply's text
            // whether the key is its own (QNSMenu's menuHasKeyEquivalent:)
            check(!probe.takesMenuKey(body(), Qt.Key_C, 8) && !probe.takesMenuKey(body(), Qt.Key_V, 8),
                  "the menu bar's ⌘C and ⌘V not the reply's text's: Edit's Copy and Paste take them")
            // A click where the last one was, a moment before, picked a word.
            body().deselect()
            probe.copyText("kept")
            check(probe.fireMenuItem("Edit", "Copy"), "Edit > Copy found")
            pause(200)
        },
        function() {
            same(probe.clipboardText(), longText, "Edit > Copy, no text picked: the reply copied")
            check(body().activeFocus && view.selectedCard === replyKey && box.text === "", "Edit > Copy: the keyboard where it was, nothing typed")
            body().select(0, 8)
            check(probe.fireMenuItem("Edit", "Copy"), "Edit > Copy found")
            pause(200)
        },
        function() {
            same(probe.clipboardText(), longText.substring(0, 8), "Edit > Copy, text picked: that text copied")
            // ---- ⌘C at the view
            probe.copyText("kept")
            press("c", "c", 8, 8)
            pause(200)
        },
        function() {
            same(probe.clipboardText(), longText.substring(0, 8), "⌘C at the view, text picked: that text copied")
            body().deselect()
            probe.copyText("kept")
            press("c", "c", 8, 8)
            pause(200)
        },
        function() {
            same(probe.clipboardText(), longText, "⌘C at the view, no text picked: the reply copied")
            check(body().activeFocus && view.selectedCard === replyKey && box.text === "", "⌘C: the keyboard where it was, nothing typed")
            press("\u001b", "\u001b", 53, 0)
            until(function() { return view.selectedCard === "" && box.activeFocus }, "Escape: the reply let go, the box with the keyboard")
        },
        function() { same(box.text, "", "Escape: nothing typed"); pause(10) }
    ], selectWith("", undefined, "Paste from the menu bar"), [
        function() {
            probe.copyText("pasted words")
            check(probe.fireMenuItem("Edit", "Paste"), "Edit > Paste found")
            t.next = inTheBox("pasted words", 12, "Edit > Paste: pasted into the box")
        }
    ], [function() { t.next() }], selectWith("", undefined, "⌘V at the view"), [
        function() {
            press("v", "v", 9, 8)
            t.next = inTheBox("pasted words", 12, "⌘V at the view: pasted into the box, once")
        }
    ], [function() { t.next() }], selectWith("", undefined, "⌃V"), [
        function() {
            probe.copyText("control words")
            press("\u0016", "v", 9, 1)
            t.next = inTheBox("control words", 13, "⌃V: pasted into the box")
        }
    ], [function() { t.next() }], selectWith("", undefined, "arrows"), [
        function() {
            // The reply in sight, the feed with room to scroll either way.
            view.feed.contentY = Math.max(0, body().mapToItem(view.feed.contentItem, 0, 0).y - 40)
            view.following = false
            pause(200)
        },
        function() {
            t.feedWas = view.feed.contentY
            press("\uf701", "\uf701", 125, 0)
            press("\uf72d", "\uf72d", 121, 0)
            pause(300)
        },
        function() {
            say("      ↓, Page Down: the feed at " + Math.round(t.feedWas) + ", then " + Math.round(view.feed.contentY)
                + ", of 0-" + Math.round(view.feed.contentHeight - view.feed.height))
            t.feedWas = view.feed.contentY
            press("\uf700", "\uf700", 126, 0)
            press("\uf72c", "\uf72c", 116, 0)
            pause(300)
        },
        function() {
            say("      ↑, Page Up: the feed at " + Math.round(t.feedWas) + ", then " + Math.round(view.feed.contentY))
            check(body().activeFocus && !box.activeFocus && box.text === "" && view.selectedCard === replyKey,
                  "↓, Page Down, ↑, Page Up: nothing typed, the keyboard where it was")
            pause(10)
        }
    ], [
        function() {
            drawQuestion(ai)
            until(function() { return view.locked }, "a question on the tool's screen: the box locked")
        }
    ], selectWith("", undefined, "a question waiting"), [
        function() {
            press("q", "q", 12, 0)
            pause(200)
        },
        function() {
            check(box.readOnly && box.text === "" && body().activeFocus && view.selectedCard === replyKey,
                  "a question waiting: the box takes nothing, the keyboard where it was")
            questionGone(ai)
            until(function() { return !view.locked }, "the question gone: the box open")
        }
    ], selectWith("", undefined, "the Character Viewer"), [
        function() {
            probe.insertText(a, "\u2605")
            pause(200)
        },
        function() {
            say("      inserted with the reply's text holding the keyboard: box \"" + box.text + "\", box with the keyboard: " + box.activeFocus)
            box.forceActiveFocus()
            probe.insertText(a, "\u2605")
            until(function() { return box.text.indexOf("\u2605") >= 0 }, "inserted with the box holding the keyboard: in the box")
        },
        function() { box.text = ""; pause(10) }
    ])
    property var next: null
}
