// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A prompt of the person's ("You") in a pane's Chat View selected with a
// click, as a reply is (select.qml): its edge lit in the look's accent, moving
// nothing, and beside it, outside its left edge from its top (the person's
// cards stand on the right), its tools, Copy and Translate alone, none
// reaching past its foot, inside the view, their words left of them, away from
// the card. Copy puts its text on the clipboard, Translate gives it to the
// popover. A key typed takes the keyboard to the prompt box with it, a dead
// key's as it comes, the prompt let go; Escape lets it go, a click between the
// cards too, and one on a reply moves it there. A prompt waiting in the tool's
// queue keeps Send Now where it stood, its tools under it, as many to a column
// as keep them by the card, Send Now's words past them; taken from the queue
// with Send Now, the card of its turn is selected in its place, a key typed
// still going to the box. ⌘C and Edit > Copy on a prompt selected copy its
// text, and its Copy says so. In a narrow pane (a narrow window split), with
// no room beside it, its tools in a row inside it, over its label's line,
// left of its time. A prompt
// sent of which no turn is ever read, its card gone a while after the tool
// stopped, goes selected as it was, nothing left selected. The cards are put
// into the view as its reads of a transcript put them; its AI tool is
// ai-standin.zsh, sent a prompt that works without a word for the queue
// alone, its transcript made read-only for a prompt it writes nothing of.
// The clipboard is the harness's own. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "99999999-aaaa-4bbb-8ccc-dddddddddddd"
    property var ai: null
    property var view: null
    property var box: null
    property var before: null
    property var sendNowWas: null
    property real base: 0
    readonly property string pictures: probe.env("PICTURES")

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
    readonly property string shortPrompt: "Is it installed?"
    readonly property string longPrompt: words(40, 2) + "?"
    readonly property string replyText: words(120, 1) + "."
    readonly property string otherText: words(60, 3) + "."
    readonly property string queuedLong: words(90, 5) + "?"
    readonly property string queuedShort: "waits in the queue"
    readonly property string neverTaken: "quick, and no turn of it read"
    /// The translation popover, stood in for: what it was asked to show.
    property QtObject translatorStandIn: QtObject {
        property bool available: true
        property var asked: []
        function show(text, item, x, y) { asked = asked.concat([text]); return true }
    }
    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function bubbleOf(text) {
        return all(view, function(i) { return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer") && i.visible && i.text === text }, true)[0] || null
    }
    function cardOf(text) { return named(bubbleOf(text), "repliesCard") }
    function bodyOf(text) { return named(bubbleOf(text), "repliesBody") }
    function toolsOf(text) { return named(bubbleOf(text), "repliesCardTools") }
    function tool(text, name) { return named(toolsOf(text), "repliesTool" + name) }
    function sendNowOf(text) { return named(bubbleOf(text), "repliesSendNow") }
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    /// Where `item` is drawn in the view: x, y, right, bottom.
    function rectOf(item) {
        var p = laidOut(item).mapToItem(view, 0, 0)
        return { x: p.x, y: p.y, right: p.x + item.width, bottom: p.y + item.height }
    }
    function shown(r) { return [r.x, r.y, r.right, r.bottom].map(Math.round).join(",") }
    function sameColor(a, b) { return Math.abs(a.r - b.r) + Math.abs(a.g - b.g) + Math.abs(a.b - b.b) < 0.01 }
    function clickAt(item, x, y) {
        var p = laidOut(item).mapToItem(null, x, y)
        probe.clickInView(a, p.x, p.y, false, 0, 1)
    }
    function clickMiddle(item) { clickAt(item, item.width / 2, item.height / 2) }
    /// The pointer moved onto the middle of `item`, from a little right of it.
    function moveOnto(item) {
        var c = laidOut(item).mapToItem(null, item.width / 2, item.height / 2)
        for (var i = 4; i >= 0; i--) probe.mouse(a, 1, c.x + i * 6, c.y)
    }
    /// A tool's own words (CardTool's sideTip).
    function tipOf(item) {
        for (var i = 0; i < item.data.length; i++)
            if (item.data[i] && item.data[i].objectName === "repliesToolTip") return item.data[i]
        return null
    }
    function typeAndSend(text) {
        box.text = text
        probe.key(a, Qt.Key_Return)
    }
    function keyOf(at) { return view.cardKeyOf(at, -1) }
    /// The last place in the transcript a card has.
    function lastAt() {
        var cards = all(view, function(i) { return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer") && i.at >= 0 }, false)
        return Math.max.apply(null, [0].concat(cards.map(function(i) { return Math.max(i.at, i.replyAt) })))
    }
    /// `text`'s card selected: lit, Copy and Translate alone shown outside
    /// its left edge, none past its foot, in the view, the card as `was`.
    function selectedAsItShould(text, was, at) {
        var c = cardOf(text), k = toolsOf(text), card = rectOf(c), tools = rectOf(k)
        check(c.border.width === 2 && sameColor(c.border.color, view._boxFocusEdge), "its edge lit, in the look's accent" + at)
        if (was) same(shown(card), shown(was), "the card not moved, nor resized" + at)
        check(k.visible, "its tools shown" + at)
        same(["Copy", "Translate", "Speak", "Pin"].map(function(n) { var i = tool(text, n); return n + "=" + (!!i && i.visible) }).join(" "),
             "Copy=true Translate=true Speak=false Pin=false", "Copy and Translate alone" + at)
        check(k.outside && tools.right <= card.x - 5 && tools.x >= rectOf(view.feed).x - 0.5,
              "outside its left edge, in the view" + at + ": " + shown(tools) + " / card " + shown(card))
        check(bottomOf(k) <= card.bottom + 0.5, "none past its foot" + at + ": " + Math.round(bottomOf(k)) + " / " + Math.round(card.bottom))
        return k
    }
    function bottomOf(item) { return rectOf(item).bottom }
    function windowRoot() { var r = a.contentItem; while (r.parent) r = r.parent; return r }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/youselect-" + name + ".png"
        windowRoot().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    /// `text`'s card in sight, its top a little under the feed's.
    function bringIn(text) {
        view.following = false
        view.feed.contentY = Math.max(0, Math.min(view.feed.contentHeight - view.feed.height,
                                                  laidOut(bubbleOf(text)).mapToItem(view.feed.contentItem, 0, 0).y - 20))
    }
    function notSelected(text, at) {
        var c = cardOf(text)
        check(c.border.width === 1 && !toolsOf(text).visible, "not lit, no tools" + at)
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 60000 0 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            box = view.promptBox
            view.translator = t.translatorStandIn
        },
        function() {
            // ---- prompts waiting in the queue: Send Now where it stood, the
            // tools under it
            typeAndSend("silent first task")
            until(function() { return ai.terminal.aiState === "working" && !!bubbleOf("silent first task") }, "a turn at work")
        },
        function() {
            typeAndSend(queuedLong)
            until(function() { var b = bubbleOf(queuedLong); return !!b && b.queued }, "a long prompt queued")
        },
        function() {
            typeAndSend(queuedShort)
            until(function() { var b = bubbleOf(queuedShort); return !!b && b.queued }, "a short one queued after it")
        },
        function() { view.scrollToEnd(false); pause(300) },
        function() {
            var b = bubbleOf(queuedLong)
            check(b.sendNowOutside && sendNowOf(queuedLong).visible, "Send Now outside the long one")
            sendNowWas = rectOf(sendNowOf(queuedLong))
            before = rectOf(cardOf(queuedLong))
            clickMiddle(bodyOf(queuedLong))
            until(function() { return bubbleOf(queuedLong).selected }, "a click on it: selected")
        },
        function() { picture("queued-long"); pause(300) },
        function() {
            var text = queuedLong, k = selectedAsItShould(text, before, ", queued, long")
            var now = rectOf(sendNowOf(text)), copy = rectOf(tool(text, "Copy")), tr = rectOf(tool(text, "Translate"))
            same(shown(now), shown(sendNowWas), "Send Now where it stood, long")
            check(k.fit >= 3 && k.rows === k.fit, "one column, for Send Now and the two: " + k.fit + " in its height of " + Math.round(before.bottom - before.y))
            check(Math.abs(copy.right - now.right) <= 0.5 && Math.abs(copy.y - now.bottom - k.spacing) <= 0.5, "Copy under Send Now: " + shown(copy) + " / " + shown(now))
            check(Math.abs(tr.right - now.right) <= 0.5 && Math.abs(tr.y - copy.bottom - k.spacing) <= 0.5, "Translate under Copy: " + shown(tr))
            // ---- a short one: under it, then beside it, none past its foot
            var b = bubbleOf(queuedShort)
            check(b.sendNowOutside && sendNowOf(queuedShort).visible, "Send Now outside the short one")
            sendNowWas = rectOf(sendNowOf(queuedShort))
            before = rectOf(cardOf(queuedShort))
            clickMiddle(bodyOf(queuedShort))
            until(function() { return bubbleOf(queuedShort).selected && !bubbleOf(queuedLong).selected }, "a click on the short one: it selected instead")
        },
        function() {
            var text = queuedShort, k = selectedAsItShould(text, before, ", queued, short")
            var now = rectOf(sendNowOf(text)), tools = rectOf(k)
            same(shown(now), shown(sendNowWas), "Send Now where it stood, short")
            same(k.rows, k.fit, "as many to a column as its height keeps")
            check(k.fit < 3, "fewer than three there: " + k.fit)
            check(Math.abs(tools.right - now.right) <= 0.5 && Math.abs(tools.y - now.y) <= 0.5, "the tools from Send Now's place: "
                  + shown(tools) + " / " + shown(now))
            ;["Copy", "Translate"].forEach(function(n) {
                var r = rectOf(tool(text, n))
                check(r.right <= now.x + 0.5 || r.y >= now.bottom - 0.5, n + " clear of Send Now: " + shown(r))
            })
            // ---- Send Now's words past the tools beside it
            moveOnto(sendNowOf(text))
            until(function() { var tip = tipOf(sendNowOf(text)); return tip && tip.opened && tip.contentItem.parent.visible }, "Send Now's words shown")
        },
        function() { picture("queued-short"); pause(300) },
        function() {
            var item = sendNowOf(queuedShort), tip = tipOf(item), shape = tip.contentItem.parent
            var p = shape.mapToItem(view, 0, 0), q = item.mapToItem(view, 0, 0), k = rectOf(toolsOf(queuedShort))
            check(p.x + shape.width <= k.x && p.x >= 0, "Send Now's words past the tools, in the view: "
                  + Math.round(p.x) + "-" + Math.round(p.x + shape.width) + " / " + Math.round(k.x))
            check(Math.abs(p.y + shape.height / 2 - (q.y + item.height / 2)) <= 1, "level with it")
            moveOnto(cardOf(queuedShort))
            // ---- taken from the queue: the card of its turn selected, the
            // keyboard's keys still to the box
            check(bodyOf(queuedShort).activeFocus, "its text with the keyboard")
            clickMiddle(sendNowOf(queuedShort))
            until(function() { var b = bubbleOf(queuedShort); return !!b && b.at >= 0 && b.selected }, "Send Now: its turn's card selected")
        },
        function() { picture("turn"); pause(300) },
        function() {
            check(view.activeFocus && !box.activeFocus, "the view with the keyboard")
            selectedAsItShould(queuedShort, null, ", its turn's card")
            press("z", "z", 6, 0)
            until(function() { return box.activeFocus && box.text === "z" }, "typed: in the box")
        },
        function() {
            same(view.selectedCard, "", "typed: let go")
            box.text = ""
        },
        function() {
            // ---- cards put after every turn read, as a later read puts them
            base = lastAt() + 1000000
            put(base + 1000, -1, true, shortPrompt)
            put(base + 1000, base + 1001, false, replyText)
            put(base + 2000, -1, true, longPrompt)
            put(base + 2000, base + 2001, false, otherText)
            until(function() { return !!bubbleOf(otherText) && !!bubbleOf(longPrompt) }, "the cards")
        },
        function() { view.scrollToEnd(false); pause(300) },
        function() {
            // ---- a click on a prompt's text: selected
            same(view.selectedCard, "", "none selected at first")
            notSelected(shortPrompt, ", at first")
            before = rectOf(cardOf(shortPrompt))
            clickMiddle(bodyOf(shortPrompt))
            until(function() { return view.selectedCard === keyOf(base + 1000) }, "a click on a prompt: selected")
        },
        function() {
            selectedAsItShould(shortPrompt, before, ", a short prompt")
            notSelected(replyText, ", the reply")
            // ---- its tools' words: left of them, away from the card
            moveOnto(tool(shortPrompt, "Copy"))
            until(function() { var tip = tipOf(tool(shortPrompt, "Copy")); return tip && tip.opened && tip.contentItem.parent.visible }, "Copy's words shown")
        },
        function() { picture("prompt"); pause(300) },
        function() {
            var item = tool(shortPrompt, "Copy"), tip = tipOf(item), shape = tip.contentItem.parent
            var p = shape.mapToItem(view, 0, 0), k = rectOf(toolsOf(shortPrompt))
            same(tip.text, "Copy", "the words shown")
            check(p.x + shape.width <= k.x && p.x >= 0, "left of the tools, away from the card, in the view: "
                  + Math.round(p.x) + "-" + Math.round(p.x + shape.width) + " / " + Math.round(k.x))
            moveOnto(cardOf(replyText))
            // ---- Copy and Translate do what the menu's do
            tool(shortPrompt, "Copy").activated()
            until(function() { return probe.clipboardText() === shortPrompt }, "Copy: its text on the clipboard")
        },
        function() {
            tool(shortPrompt, "Translate").activated()
            until(function() { var s = t.translatorStandIn.asked; return s[s.length - 1] === shortPrompt }, "Translate: its text, to the popover")
        },
        function() {
            // ---- a long prompt: its tools outside it too
            before = rectOf(cardOf(longPrompt))
            clickMiddle(bodyOf(longPrompt))
            until(function() { return view.selectedCard === keyOf(base + 2000) }, "another prompt: selected")
        },
        function() {
            notSelected(shortPrompt, ", the one before")
            selectedAsItShould(longPrompt, before, ", a long prompt")
            // ---- Escape: let go, the keyboard to the box
            check(bodyOf(longPrompt).activeFocus, "its text with the keyboard")
            press("\u001b", "\u001b", 53, 0)
            until(function() { return view.selectedCard === "" && box.activeFocus }, "Escape: let go, the prompt box with the keyboard")
        },
        function() {
            notSelected(longPrompt, ", after Escape")
            // ---- a key typed: to the box, with the keyboard
            box.text = "a"
            box.cursorPosition = 1
            clickMiddle(bodyOf(longPrompt))
            until(function() { return view.selectedCard === keyOf(base + 2000) && bodyOf(longPrompt).activeFocus }, "selected again, its text with the keyboard")
        },
        function() {
            press("b", "b", 11, 0)
            press("c", "c", 8, 0)
            until(function() { return box.activeFocus && box.text === "abc" }, "typed: in the box, at its caret")
        },
        function() {
            same(view.selectedCard, "", "typed: the prompt let go")
            box.text = "x"
            box.cursorPosition = 1
            clickMiddle(bodyOf(shortPrompt))
            until(function() { return view.selectedCard === keyOf(base + 1000) && bodyOf(shortPrompt).activeFocus }, "selected, for a dead key")
        },
        function() {
            // ---- ⌥E on ABC: no text, an accent that waits for the next key
            press("", "e", 14, 2)
            check(box.activeFocus, "⌥E: the box with the keyboard as the key comes")
            same(view.selectedCard, "", "⌥E: the prompt let go")
            probe.markText(a, "\u00b4")
            pause(100)
        },
        function() {
            check(box.inputMethodComposing && box.preeditText === "\u00b4", "⌥E: its accent composing in the box: \"" + box.preeditText + "\"")
            probe.insertText(a, "\u00e9")
            until(function() { return box.activeFocus && box.text === "x\u00e9" }, "⌥E, E: é in the box")
        },
        function() {
            // ---- a click on a reply moves it; one between the cards lets it go
            box.text = ""
            clickMiddle(bodyOf(shortPrompt))
            until(function() { return view.selectedCard === keyOf(base + 1000) }, "the prompt selected")
        },
        function() {
            clickMiddle(bodyOf(replyText))
            until(function() { return view.selectedCard === view.cardKeyOf(base + 1000, base + 1001) }, "a click on a reply: it selected instead")
        },
        function() {
            notSelected(shortPrompt, ", a reply selected")
            clickMiddle(bodyOf(shortPrompt))
            until(function() { return view.selectedCard === keyOf(base + 1000) }, "the prompt selected again")
        },
        function() {
            var c = cardOf(shortPrompt)
            clickAt(c, -300, c.height / 2)
            until(function() { return view.selectedCard === "" }, "a click between the cards: let go")
        },
        function() {
            // ---- ⌘C and Edit > Copy: its text
            clickMiddle(bodyOf(shortPrompt))
            until(function() { return view.selectedCard === keyOf(base + 1000) && bodyOf(shortPrompt).activeFocus }, "the prompt selected, for ⌘C")
        },
        function() {
            // A click where the last one was, a moment before, picks a word.
            bodyOf(shortPrompt).deselect()
            probe.copyText("kept")
            press("c", "c", 8, 8)
            until(function() { return probe.clipboardText() === shortPrompt }, "⌘C on a prompt selected: its text copied")
        },
        function() {
            check(view.selectedCard === keyOf(base + 1000) && box.text === "", "⌘C: still selected, nothing typed")
            check(tool(shortPrompt, "Copy").done, "⌘C: its Copy says so")
            probe.copyText("kept")
            check(probe.fireMenuItem("Edit", "Copy"), "Edit > Copy found")
            pause(200)
        },
        function() {
            same(probe.clipboardText(), shortPrompt, "Edit > Copy on a prompt selected: its text copied")
            // ---- a narrow pane: no room beside a long prompt as wide as may be
            view.selectCard(null)
            a.width = 320
            until(function() { var b = bubbleOf(longPrompt); return !!b && b.width < 320 }, "a narrow window")
        },
        function() {
            ai.split(Qt.Horizontal)
            until(function() { var b = bubbleOf(longPrompt)
                               return leaves(a, 0).length === 2 && ready(a, 0) && view.pane._slideRole === "" && !view._catchingUp && !!b && b.width < 200 }, "a narrow pane")
        },
        function() { pause(500) },
        function() { bringIn(longPrompt); pause(300) },
        function() {
            // Again, should the cards over it have grown since.
            bringIn(longPrompt)
            clickMiddle(bodyOf(longPrompt))
            until(function() { return view.selectedCard === keyOf(base + 2000) }, "the long prompt selected, in the narrow pane")
        },
        function() { picture("narrow"); pause(300) },
        function() {
            var c = rectOf(cardOf(longPrompt)), k = toolsOf(longPrompt), tools = rectOf(k), body = rectOf(bodyOf(longPrompt))
            var time = named(bubbleOf(longPrompt), "repliesTime")
            check(!k.outside, "no room beside it: " + Math.round(view.feed.width) + " px, its card " + Math.round(c.right - c.x))
            same(["Copy", "Translate", "Speak", "Pin"].map(function(n) { var i = tool(longPrompt, n); return n + "=" + (!!i && i.visible) }).join(" "),
                 "Copy=true Translate=true Speak=false Pin=false", "Copy and Translate alone, narrow")
            check(time.visible && time.text !== "", "its time shown")
            // The row's backdrop reaches 3 past it.
            check(k.rows === 1 && tools.x >= c.x && tools.right + 3 <= rectOf(time).x, "in a row inside it, left of its time: "
                  + shown(tools) + " / card " + shown(c) + ", time at " + Math.round(rectOf(time).x))
            check(tools.y >= c.y + 2 && tools.bottom < body.y && tool(longPrompt, "Copy").height >= 16,
                  "over its label's line, off its lit edge and its text: " + Math.round(c.y) + " " + Math.round(tools.y)
                  + "-" + Math.round(tools.bottom) + " " + Math.round(body.y))
            view.selectCard(null)
            root(a, 0).closePane(leaves(a, 0)[1])
            until(function() { return leaves(a, 0).length === 1 && view.pane._slideRole === "" }, "the pane beside it closed")
        },
        function() {
            ai = leaves(a, 0)[0]
            check(ai.terminal.repliesView === view, "the view the same")
            a.width = 1500
            // ---- a prompt of which no turn is ever read: the turn at work
            // stopped, the transcript read-only
            type(ai, "\u001b")
            until(function() { return ai.terminal.aiState !== "working" && view._works === false }, "the tool at rest")
        },
        function() {
            same(probe.run("chmod 444 ~/.claude/projects/-standin/" + aiId + ".jsonl && echo ok").trim(), "ok", "the transcript read-only")
            box.forceActiveFocus()
            typeAndSend(neverTaken)
            until(function() { var b = bubbleOf(neverTaken); return !!b && b.selectKey.indexOf("sent:") === 0 }, "sent: its card, no turn read")
        },
        function() { view.scrollToEnd(false); pause(300) },
        function() {
            clickMiddle(bodyOf(neverTaken))
            until(function() { var b = bubbleOf(neverTaken); return !!b && b.selected && view.selectedCard === b.selectKey }, "selected, before its turn")
        },
        function() {
            // Gone 30 s after it went and the tool stopped (_tick).
            patience = 45000
            until(function() { return !bubbleOf(neverTaken) }, "never taken: its card gone")
        },
        function() {
            patience = 10000
            same(view.selectedCard, "", "nothing left selected")
            probe.run("chmod 644 ~/.claude/projects/-standin/" + aiId + ".jsonl")
        },
        function() { check(ai.terminal.aiRunning, "the tool still running") }
    ]
}
