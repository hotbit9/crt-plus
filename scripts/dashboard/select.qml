// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A reply of a pane's Chat View selected with a click: its edge lit in
// the look's accent, wider, moving nothing, and beside it, outside its right
// edge from its top, its tools, Copy, Translate, Read Aloud and Pin, none
// reaching past its foot, inside the view. Each does what the card's menu
// does: Copy puts its text on the clipboard, Translate gives it to the
// popover, Read Aloud reads it and then stops it, Pin pins it and Unpin lets
// it go, each saying so to VoiceOver. Tab reaches the tools from the reply's
// text, Return does what a click does, and Escape lets the reply go, the
// prompt box with the keyboard again; so does Escape in the box. A click on
// another reply moves it, as one on a prompt does (youselect.qml); one
// between the cards or in the box lets it go; a drag over its text, which
// picks text, selects none. A reply whose text grows as it is read again
// stays selected, its tools by its edge. In a pane too narrow for them beside
// a card as wide as a card may be, they stand in a row over its label's line,
// inside it, left of its time, which stays in sight; beside a short one, still
// outside. The cards are put into the view as its reads of a transcript put
// them; its AI tool is ai-standin.zsh, which nothing is sent to. Each of the
// three looks, and a light profile, drawn into PICTURES, when set, in the wide
// pane and the narrow one. The clipboard is the harness's own, speech its
// stand-in. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "88888888-9999-4aaa-8bbb-eeeeeeeeeeee"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    property string lookWas: ""
    property string profileWas: ""
    property var before: null

    function leftOf(i) { return i.mapToItem(view, 0, 0).x }
    function rightOf(i) { return i.mapToItem(view, i.width, 0).x }
    function topOf(i) { return i.mapToItem(view, 0, 0).y }
    function bottomOf(i) { return i.mapToItem(view, 0, i.height).y }
    function sameColor(a, b) { return Math.abs(a.r - b.r) + Math.abs(a.g - b.g) + Math.abs(a.b - b.b) < 0.01 }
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
    readonly property string shortText: "Done."
    readonly property string promptText: words(30, 2) + "?"
    readonly property string otherText: words(50, 3) + "."
    readonly property var places: ({ long: [1000, 1001], short: [1000, 1002], other: [2000, 2001] })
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
    function cardOf(text) { var b = bubbleOf(text); return b ? named(b, "repliesCard") : null }
    function bodyOf(text) { var b = bubbleOf(text); return b ? named(b, "repliesBody") : null }
    function toolsOf(text) { var b = bubbleOf(text); return b ? named(b, "repliesCardTools") : null }
    function tool(text, name) { var k = toolsOf(text); return k ? named(k, "repliesTool" + name) : null }
    function keyOf(place) { return view.cardKeyOf(places[place][0], places[place][1]) }
    /// The person's click, as the Mac hands it to the window, at (x, y) of `item`.
    function clickAt(item, x, y, count) {
        var p = laidOut(item).mapToItem(null, x, y)
        probe.clickInView(a, p.x, p.y, false, 0, count || 1)
    }
    function clickMiddle(item) { clickAt(item, item.width / 2, item.height / 2) }
    function pinMarked(text) { var b = bubbleOf(text), m = b ? named(b, "repliesPinMark") : null; return !!m && m.visible }

    /// `text`'s card selected as the rule has it: lit, its tools shown where
    /// they fit, and nothing moved from `was` ({x, width, height}).
    function selectedAsItShould(text, was, at) {
        var c = cardOf(text), k = toolsOf(text)
        check(c.border.width === 2 && sameColor(c.border.color, view._boxFocusEdge), "its edge lit, in the look's accent" + at)
        if (was) same(Math.round(c.x) + " " + Math.round(c.width) + " " + Math.round(c.height),
                      Math.round(was.x) + " " + Math.round(was.width) + " " + Math.round(was.height), "the card not moved, nor resized" + at)
        check(k.visible, "its tools shown" + at)
        var names = ["Copy", "Translate", "Speak", "Pin"], all = true
        for (var i = 0; i < names.length; i++) all = all && tool(text, names[i]).visible
        check(all, "Copy, Translate, Read Aloud and Pin" + at)
        check(leftOf(k) >= 0 && rightOf(k) <= rightOf(view.feed) + 0.5 && topOf(k) >= topOf(c) - 0.5, "within the view, never cut off" + at
              + ": " + Math.round(leftOf(k)) + "-" + Math.round(rightOf(k)) + " of " + Math.round(rightOf(view.feed)))
        return k
    }
    function outsideOf(text, at) {
        var c = cardOf(text), k = toolsOf(text)
        check(k.outside && leftOf(k) >= rightOf(c) && Math.abs(topOf(k) - topOf(c)) <= 0.5, "outside its right edge, from its top" + at
              + ": " + Math.round(leftOf(k)) + " / " + Math.round(rightOf(c)))
        check(bottomOf(k) <= bottomOf(c) + 0.5, "none past its foot, by the card under it" + at + ": " + Math.round(bottomOf(k)) + " / " + Math.round(bottomOf(c)))
        check(rightOf(k) <= rightOf(view.feed) - 10 + 0.5, "clear of the scroll bar" + at)
    }
    function notSelected(text, at) {
        var c = cardOf(text)
        check(c.border.width === 1 && !toolsOf(text).visible, "not lit, no tools" + at)
    }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/select-" + name + ".png"
        view.grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    readonly property var looks: ["crtPlus", "profileColors", "profileFont"]
    function pickLook(look) { a.paneActions.repliesLookActions[looks.indexOf(look)].trigger() }
    /// Each look, and a light profile, drawn as `what`; a picture is taken of
    /// the next frame, so nothing changes in the step that asks for it.
    function drawn(what) {
        var out = []
        looks.forEach(function(look) {
            out.push(function() { pickLook(look); pause(300) })
            out.push(function() { check(toolsOf(longText).visible, "still selected, " + look + ", " + what); picture(look + "-" + what); pause(300) })
        })
        out.push(function() { pickLook("profileColors"); tabsOf(a).loadProfileForCurrentTab(lightProfile()); pause(400) })
        out.push(function() { picture("light-" + what); pause(300) })
        out.push(function() { tabsOf(a).loadProfileForCurrentTab(profileWas); pause(300) })
        return out
    }
    function lightProfile() {
        var o = JSON.parse(profileWas)
        o.backgroundColor = "#f2f2ec"
        o.fontColor = "#101010"
        return JSON.stringify(o)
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
            lookWas = app.appSettings.repliesLook
            profileWas = ai.terminal.profileSettings.composeProfileString()
            pickLook("profileColors")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            view.translator = t.translatorStandIn
            put(1000, -1, true, promptText)
            put(1000, 1001, false, longText)
            put(1000, 1002, false, shortText)
            put(2000, -1, true, "You: " + promptText)
            put(2000, 2001, false, otherText)
            until(function() { return !!bubbleOf(otherText) && !!bubbleOf("You: " + promptText) }, "the cards")
        },
        function() { view.scrollToEnd(false); pause(300) },
        function() {
            // ---- a click on a reply's text: selected
            same(view.selectedCard, "", "none selected at first")
            notSelected(longText, ", at first")
            var c = cardOf(longText)
            before = { x: c.x, width: c.width, height: c.height }
            clickMiddle(bodyOf(longText))
            until(function() { return view.selectedCard === keyOf("long") }, "a click on a reply: selected")
        },
        function() {
            selectedAsItShould(longText, before, ", a wide pane")
            outsideOf(longText, ", a wide pane")
            check(toolsOf(longText).rows === 4, "in a column, the card tall enough: " + toolsOf(longText).rows + " rows")
            same(["Copy", "Translate", "Speak", "Pin"].map(function(n) { return tool(longText, n).Accessible.name }).join(", "),
                 "Copy, Translate, Read Aloud, Pin", "VoiceOver's names")
            notSelected(otherText, ", another")
            // ---- Copy
            probe.clearClipboard()
            clickMiddle(tool(longText, "Copy"))
            until(function() { return probe.clipboardText() === longText }, "Copy: its text on the clipboard")
        },
        function() {
            same(view.selectedCard, keyOf("long"), "still selected after a tool")
            // ---- Translate
            clickMiddle(tool(longText, "Translate"))
            until(function() { var s = t.translatorStandIn.asked; return s[s.length - 1] === longText }, "Translate: its text, to the popover")
        },
        function() {
            // ---- Read Aloud, then stop it
            speechStandIn.taken()
            clickMiddle(tool(longText, "Speak"))
            until(function() { return speech.speakingId === view._speechIdOf(1000, 1001) }, "Read Aloud: it is read")
        },
        function() {
            check(bubbleOf(longText).reading, "its card marked as read")
            same(tool(longText, "Speak").Accessible.name, "Stop Reading", "the tool now stops it")
            clickMiddle(tool(longText, "Speak"))
            until(function() { return speech.speakingId === "" }, "clicked again: stopped")
        },
        function() {
            check(speechStandIn.taken().indexOf("stopSpeaking") >= 0, "the voice told to stop")
            same(tool(longText, "Speak").Accessible.name, "Read Aloud", "and can read it again")
            // ---- Pin, Unpin
            clickMiddle(tool(longText, "Pin"))
            until(function() { return pinMarked(longText) && ai.terminal.repliesPins.length === 1 }, "Pin: pinned")
        },
        function() {
            same(tool(longText, "Pin").Accessible.name, "Unpin", "the tool now unpins it")
            same(ai.terminal.repliesPins[0].text, longText, "its words kept with the pin")
            clickMiddle(tool(longText, "Pin"))
            until(function() { return !pinMarked(longText) && ai.terminal.repliesPins.length === 0 }, "Unpin: let go")
        },
        function() {
            // ---- the keyboard: Tab from its text to the tools, Return, Escape
            clickMiddle(bodyOf(longText))
            until(function() { return bodyOf(longText).activeFocus && view.selectedCard === keyOf("long") }, "clicked again: its text with the keyboard")
        },
        function() {
            press("\t", "\t", 48, 0)
            until(function() { return tool(longText, "Copy").activeFocus }, "Tab: Copy with the keyboard")
        },
        function() {
            press("\t", "\t", 48, 0)
            until(function() { return tool(longText, "Translate").activeFocus }, "Tab: Translate next")
        },
        function() {
            press("\u0019", "\t", 48, 4)
            until(function() { return tool(longText, "Copy").activeFocus }, "Shift-Tab: Copy again")
        },
        function() {
            probe.clearClipboard()
            press("\r", "\r", 36, 0)
            until(function() { return probe.clipboardText() === longText }, "Return: copied")
        },
        function() {
            press("\u001b", "\u001b", 53, 0)
            until(function() { return view.selectedCard === "" && view.promptBox.activeFocus }, "Escape: let go, the prompt box with the keyboard")
        },
        function() {
            notSelected(longText, ", after Escape")
            check(ai.terminal.aiRunning, "the tool still running")
            // ---- another reply: moved
            clickMiddle(bodyOf(longText))
            until(function() { return view.selectedCard === keyOf("long") }, "selected again")
        },
        function() {
            var c = cardOf(shortText)
            before = { x: c.x, width: c.width, height: c.height }
            clickMiddle(bodyOf(shortText))
            until(function() { return view.selectedCard === keyOf("short") }, "a click on another reply: it is selected")
        },
        function() {
            notSelected(longText, ", the one before")
            selectedAsItShould(shortText, before, ", a short one")
            outsideOf(shortText, ", a short one")
            check(toolsOf(shortText).rows < 4, "in more than one column, by a card that short: " + toolsOf(shortText).rows + " rows")
            // ---- a prompt: it selected instead
            clickMiddle(bodyOf(promptText))
            until(function() { return view.selectedCard === view.cardKeyOf(1000, -1) }, "a click on a prompt: it selected instead")
        },
        function() {
            notSelected(shortText, ", a prompt selected")
            // ---- a click on a reply's label, off its text: selected too
            clickMiddle(named(bubbleOf(shortText), "repliesLabel"))
            until(function() { return view.selectedCard === keyOf("short") }, "a click on a reply's label: selected")
        },
        function() {
            same(cardOf(promptText).border.width, 1, "the prompt let go")
            // ---- between the cards: let go
            clickMiddle(bodyOf(otherText))
            until(function() { return view.selectedCard === keyOf("other") }, "the other reply selected")
        },
        function() {
            var c = cardOf(shortText)
            clickAt(c, c.width + 300, c.height / 2)
            until(function() { return view.selectedCard === "" }, "a click between the cards: let go")
        },
        function() {
            // ---- in the prompt box: let go; Escape there too
            clickMiddle(bodyOf(otherText))
            until(function() { return view.selectedCard === keyOf("other") }, "selected")
        },
        function() {
            clickMiddle(view.promptBox)
            until(function() { return view.selectedCard === "" && view.promptBox.activeFocus }, "a click in the prompt box: let go")
        },
        function() {
            clickMiddle(bodyOf(otherText))
            until(function() { return view.selectedCard === keyOf("other") }, "selected")
        },
        function() {
            view.promptBox.forceActiveFocus()
            press("\u001b", "\u001b", 53, 0)
            until(function() { return view.selectedCard === "" }, "Escape in the prompt box: let go")
        },
        function() {
            check(ai.terminal.aiRunning, "the tool still running")
            // ---- a drag over a reply's text picks text, and selects none
            var b = laidOut(bodyOf(longText)), from = b.mapToItem(null, 8, 8), to = b.mapToItem(null, b.width - 20, b.height - 8)
            probe.mouse(a, 0, from.x, from.y)
            for (var i = 1; i <= 10; i++) probe.mouse(a, 1, from.x + (to.x - from.x) * i / 10, from.y + (to.y - from.y) * i / 10)
            probe.mouse(a, 2, to.x, to.y)
            pause(200)
        },
        function() {
            check(bodyOf(longText).selectedText.length > 20, "a drag: text picked, " + bodyOf(longText).selectedText.length + " characters")
            same(view.selectedCard, "", "and no reply selected")
            bodyOf(longText).deselect()
            // ---- a reply read again as it is written: still selected, its tools by its edge
            put(3000, 3001, false, words(10, 4))
            until(function() { return !!bubbleOf(words(10, 4)) }, "a reply being written")
        },
        function() {
            view.scrollToEnd(false)
            pause(200)
        },
        function() {
            clickMiddle(bodyOf(words(10, 4)))
            until(function() { return view.selectedCard === view.cardKeyOf(3000, 3001) }, "selected while it is written")
        },
        function() {
            put(3000, 3001, false, words(200, 4))
            until(function() { return !!bubbleOf(words(200, 4)) }, "more of it")
        },
        function() {
            same(view.selectedCard, view.cardKeyOf(3000, 3001), "still selected")
            selectedAsItShould(words(200, 4), null, ", grown")
            outsideOf(words(200, 4), ", grown")
            // ---- each look, selected, in the wide pane
            view.feed.contentY = 0
            clickMiddle(bodyOf(longText))
            until(function() { return view.selectedCard === keyOf("long") }, "the long reply selected for the pictures")
        }
    ].concat(drawn("wide"), [
        function() {
            // ---- a narrow pane: no room beside a card as wide as may be
            a.width = 320
            until(function() { var b = bubbleOf(longText); return !!b && b.width < 320 }, "a narrow pane")
        },
        function() { view.feed.contentY = 0; pause(300) },
        function() {
            var c = cardOf(longText), k = toolsOf(longText)
            check(!k.outside, "no room beside it: " + Math.round(view.feed.width) + " px, its card " + Math.round(c.width))
            selectedAsItShould(longText, null, ", a narrow pane")
            var time = named(bubbleOf(longText), "repliesTime")
            check(time.visible && time.text !== "", "its time shown")
            // The row's backdrop reaches 3 past it.
            check(k.rows === 1 && leftOf(k) >= leftOf(c) && rightOf(k) + 3 <= leftOf(time), "in a row inside it, left of its time: "
                  + Math.round(rightOf(k)) + " / " + Math.round(leftOf(time)))
            var body = bodyOf(longText)
            check(topOf(k) >= topOf(c) + 2 && bottomOf(k) < topOf(body) && tool(longText, "Copy").height >= 16,
                  "over its label's line, off its lit edge and its text: " + Math.round(topOf(c)) + " " + Math.round(topOf(k))
                  + "-" + Math.round(bottomOf(k)) + " " + Math.round(topOf(body)))
        }
    ], drawn("narrow"), [
        function() {
            view.feed.contentY = 0
            clickMiddle(bodyOf(shortText))
            until(function() { return view.selectedCard === keyOf("short") }, "the short one, in the narrow pane")
        },
        function() {
            selectedAsItShould(shortText, null, ", short, narrow pane")
            outsideOf(shortText, ", short, narrow pane")
            // ---- a pane without the keyboard: a click on a card, beside its
            // text or on it, gives its pane the keyboard
            a.width = 1500
            view.selectCard(null)
            leaves(a, 0)[0].split(Qt.Horizontal)
            until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a second pane")
        },
        function() {
            root(a, 0).focusPane(leaves(a, 0)[1])
            until(function() { return !view.activeFocus && leaves(a, 0)[1].isFocused }, "the other pane with the keyboard")
        },
        function() {
            clickAt(cardOf(shortText), 5, 5)
            until(function() { return view.selectedCard === keyOf("short") && view.activeFocus && leaves(a, 0)[0].isFocused },
                  "a click on a card's edge: selected, its pane with the keyboard")
        },
        function() {
            view.selectCard(null)
            root(a, 0).focusPane(leaves(a, 0)[1])
            until(function() { return !view.activeFocus && leaves(a, 0)[1].isFocused }, "the other pane's again")
        },
        function() {
            clickMiddle(bodyOf(shortText))
            until(function() { return view.selectedCard === keyOf("short") && view.activeFocus && leaves(a, 0)[0].isFocused },
                  "a click on its text: the same")
        },
        function() {
            app.appSettings.repliesLook = lookWas
            speech.stop("")
        }
    ])
}
