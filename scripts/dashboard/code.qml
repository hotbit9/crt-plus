// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A fenced code block of GitHub's Markdown in a reply in a pane's Chat View,
// drawn as code (MarkdownTable.js, RepliesView's CodePart): its fences
// hidden, its lines as written, indented as they were, none wrapped, in a
// monospace font (Menlo in the looks with the system's font, the terminal's
// in Profile Colors and Font), on a faint panel inside a thin rule; its
// language small at its top left; Copy at its top right, which copies the
// code alone, says "Copied" and its checkmark, then Copy again. The lines
// before and after it as they were. A fence of tildes, with no language; one
// never closed, the rest of the reply code, as a reply still being written
// is. In a narrow pane, a line too long scrolls the panel sideways inside the
// card, a scroll bar under it, a trackpad's swipe to the side moving it and
// the wheel up and down still the feed. The card's own Copy the Markdown as
// written; read aloud, the code not said, "Code block" and its number of
// lines instead. A drag in the code picks its text, which the card's tools
// are given; a key typed there goes to the prompt box, Space too. In each
// font and at a larger size, the card measured again for its code. The cards
// are put into the view as its reads of a transcript put them; its AI tool is
// ai-standin.zsh, sent nothing. The clipboard is the harness's own, speech
// its stand-in. Drawn into PICTURES, when set. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "88888888-aaaa-4bbb-8ccc-dddddddddddd"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    property var view: null
    property real feedWas: 0
    property real sideWas: 0
    property string picked: ""
    property real sizeWas: 0

    function named(v, name) { return v ? all(v, function(i) { return i.objectName === name }, true)[0] || null : null }

    // ---- the replies' texts, synthetic
    // As the person's was: a PHP block of seven indented lines, then a line
    // with code in backticks.
    readonly property string phpCode: "<?php\n"
                                      + "    function feedCache(string $path): array {\n"
                                      + "        if (!is_readable($path)) {\n"
                                      + "            return [];\n"
                                      + "        }\n"
                                      + "        return json_decode(file_get_contents($path), true) ?? [];\n"
                                      + "    }"
    readonly property string phpBefore: "Here is the fix for the feed's cache:\n"
    readonly property string phpAfter: "\nCheck it with `php -l feed.php`, then keep the file `root:www 644`."
    readonly property string phpText: phpBefore + "\n```php\n" + phpCode + "\n```\n" + phpAfter
    // Its first line the longest, which the Copy over it must not cover.
    readonly property string tildeCode: "make -C qmltermwidget -j8\nmake -C app"
    readonly property string tildeText: "Then build:\n~~~\n" + tildeCode + "\n~~~"
    readonly property string openCode: "make -C app\nmake -C daemon"
    readonly property string openText: "Building:\n```sh\n" + openCode
    readonly property string longCode: "for card in cards:\n"
                                       + "    widthOfTheLongestLine = max(card.body.implicitWidth for card in cards) + 2 * inset  # the widest card's text, past the column"
    readonly property string longText: "The long one:\n```python\n" + longCode + "\n```"

    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function bubbleOf(text) {
        return all(view, function(i) { return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer") && i.visible && i.text === text }, true)[0] || null
    }
    function cardOf(text) { return named(bubbleOf(text), "repliesCard") }
    function codesIn(b) { return b ? all(b, function(i) { return i.objectName === "repliesCode" && i.visible }, false) : [] }
    function codeOf(text) { return codesIn(bubbleOf(text))[0] || null }
    function codeTextOf(text) { return named(codeOf(text), "repliesCodeText") }
    function bodiesIn(b) { return b ? all(b, function(i) { return i.objectName === "repliesBody" && i.visible }, false) : [] }
    /// What a card's text shows, as text: a rich text's (one with code
    /// spans) paragraphs a line each.
    function shownOf(body) { return body.getText(0, body.length).replace(/[\u2028\u2029]/g, "\n") }
    function toolOf(text, name) { return named(named(bubbleOf(text), "repliesCardTools"), name) }
    function symbolOf(item) { return all(item, function(i) { return i.source !== undefined && String(i.source).indexOf("image://sfsymbol/") === 0 }, true)[0] || null }
    function drawn(item, symbol) { var s = symbolOf(item); return !!s && String(s.source).indexOf("image://sfsymbol/" + symbol + "?") === 0 }
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    function rectOf(item) {
        var p = laidOut(item).mapToItem(view, 0, 0)
        return { x: p.x, y: p.y, right: p.x + item.width, bottom: p.y + item.height }
    }
    function clickMiddle(item) {
        var p = laidOut(item).mapToItem(null, item.width / 2, item.height / 2)
        probe.clickInView(a, p.x, p.y, false, 0, 1)
    }
    function middleOf(item) { return laidOut(item).mapToItem(null, item.width / 2, item.height / 2) }
    /// `b`'s card in sight, its top a little under the feed's.
    function bringIn(b) {
        view.following = false
        view.feed.contentY = Math.max(0, Math.min(view.feed.contentHeight - view.feed.height,
                                                  laidOut(b).mapToItem(view.feed.contentItem, 0, 0).y - 20))
    }
    function sameColor(x, y) { return Math.abs(x.r - y.r) + Math.abs(x.g - y.g) + Math.abs(x.b - y.b) < 0.01 }
    // As Pane > Chat View Look lists them (ApplicationSettings.repliesLooks).
    readonly property var looks: ["crtPlus", "profileColors", "profileFont"]
    function pickLook(look) { a.paneActions.repliesLookActions[looks.indexOf(look)].trigger() }
    function windowRoot() { var r = a.contentItem; while (r.parent) r = r.parent; return r }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/code-" + name + ".png"
        windowRoot().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    /// Where the first line of `ct`, a code block's text, is in the view, to
    /// the end of its text.
    function firstLine(ct) {
        var end = ct.text.indexOf("\n"), r0 = ct.positionToRectangle(0), r1 = ct.positionToRectangle(end < 0 ? ct.text.length : end)
        var p = laidOut(ct).mapToItem(view, r0.x, r0.y), q = ct.mapToItem(view, r1.x, r1.y)
        return { y: p.y, bottom: p.y + r0.height, right: q.x }
    }
    /// The checks every code block passes: one panel, `code` in it as
    /// written, in the code font at the text's size, its lines whole and
    /// unwrapped; `lang` at its top left, or no language; Copy at its top
    /// right; the panel a faint fill in a thin rule; no fence anywhere.
    function panel(text, code, lang, at) {
        var b = bubbleOf(text), codes = codesIn(b), c = codes[0] || null, ct = codeTextOf(text)
        same(codes.length, 1, "one code block drawn" + at)
        if (!c || !ct) return
        same(JSON.stringify(ct.text), JSON.stringify(code), "its lines as written, indented as they were, no fence" + at)
        check(ct.textFormat === TextEdit.PlainText && ct.wrapMode === TextEdit.NoWrap && ct.lineCount === code.split("\n").length,
              "plain text, a line each, none wrapped: " + ct.lineCount + at)
        check(ct.font.family === view.codeFontFamily && ct.font.pointSize === view.textSize,
              "in the code font at the text's size: " + ct.font.family + " " + ct.font.pointSize + at)
        check(sameColor(ct.color, b.mine ? view._mineText : view._toolText), "in the card's text color" + at)
        check(bodiesIn(b).every(function(x) { return shownOf(x).indexOf("```") < 0 && shownOf(x).indexOf("~~~") < 0 }), "no fence in its text" + at)
        var card = cardOf(text)
        check(!sameColor(c.color, card.color) && c.border.width === 1, "on a faint panel in a thin rule" + at)
        var label = named(c, "repliesCodeLang"), copy = named(c, "repliesCodeCopy"), pr = rectOf(c), tr = rectOf(ct)
        if (lang === "") {
            check(!label.visible, "no language" + at)
        } else {
            check(label.visible && label.text === lang && label.truncated === false, "its language: " + label.text + at)
            var lr = rectOf(label)
            check(lr.x - pr.x <= view._codePadX + 2 && lr.bottom <= tr.y + 1, "at its top left: " + Math.round(lr.x - pr.x) + at)
        }
        var cr = rectOf(copy)
        if (lang !== "") {
            check(copy.visible && pr.right - cr.right <= 3 && cr.bottom <= tr.y + 1, "Copy at its top right, above the code" + at)
        } else {
            // No band for a language: the code from the top, Copy at the end of its first line.
            var first = firstLine(ct)
            check(tr.y - pr.y <= view._codePadY + 1.5, "no band over the code: its text " + Math.round(tr.y - pr.y) + " px down" + at)
            check(copy.visible && pr.right - cr.right <= 3 && Math.abs((cr.y + cr.bottom) / 2 - (first.y + first.bottom) / 2) <= 1.5,
                  "Copy at its top right, level with its first line" + at)
            check(cr.x >= first.right, "Copy past its first line's text: " + Math.round(first.right) + " / " + Math.round(cr.x) + at)
        }
        var cardRect = rectOf(card)
        check(pr.x >= cardRect.x + view._textInset - 0.5 && pr.right <= cardRect.right - view._textInset + 0.5,
              "within the card's text: " + Math.round(pr.x) + "-" + Math.round(pr.right) + " in " + Math.round(cardRect.x) + "-" + Math.round(cardRect.right) + at)
    }

    /// The PHP card measured again for its code in a new font or size: as
    /// wide as the panel its lines whole wants, none scrolled.
    function measuredAgain(at) {
        var b = bubbleOf(phpText), c = codeOf(phpText), sizes = b ? b._sizes.filter(function(x) { return x.code }) : []
        if (!c || sizes.length !== 1) return check(false, "its code block's size" + at)
        check(Math.abs(b._rigid - sizes[0].width) <= 0.5, "the card measured again for its code" + at + ": "
              + Math.round(b._rigid) + " / " + Math.round(sizes[0].width))
        check(!c.scrolls && Math.abs(c.width - c.natural) <= 0.5, "its lines whole in the card" + at + ": "
              + Math.round(c.width) + " of " + Math.round(c.natural))
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 60000 0\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(false)
            pickLook("profileColors")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            put(1000, -1, true, "Fix the feed's cache")
            put(1000, 1001, false, phpText)
            put(2000, -1, true, "And the build?")
            put(2000, 2001, false, tildeText)
            put(3000, -1, true, "Still going?")
            put(3000, 3001, false, openText)
            put(4000, -1, true, "The long one")
            put(4000, 4001, false, longText)
            until(function() { return !!bubbleOf(phpText) && !!bubbleOf(longText) }, "the cards in the view")
        },
        function() { bringIn(bubbleOf(phpText)); pause(300) },
        function() { picture("php"); pause(300) },
        function() {
            // ---- the person's example: a PHP block, then a line with code in backticks
            panel(phpText, phpCode, "php", ", PHP")
            var b = bubbleOf(phpText)
            same(bodiesIn(b).map(function(x) { return JSON.stringify(shownOf(x)) }).join(" + "),
                 JSON.stringify(phpBefore) + " + " + JSON.stringify(phpAfter.replace(/`/g, "")),
                 "the lines before and after it, as they were, its code spans' backticks hidden")
            same(view.codeFontFamily, "Menlo", "the code font Menlo, the look with the system's font")
            var c = codeOf(phpText)
            check(!!c && !c.scrolls && Math.abs(c.width - c.natural) <= 0.5, "its lines whole in the card, not scrolled")
            check(!!c && cardOf(phpText).width < b.room + 0.5, "the card within the column")
            same(b.text, phpText, "the card's text the Markdown as written")
            // ---- Profile Colors and Font: the terminal's font
            pickLook("profileFont")
            until(function() { return view.terminalFont }, "Profile Colors and Font")
        },
        function() {
            var ct = codeTextOf(phpText)
            check(!!ct && ct.font.family === ai.terminal.textFamily && view.codeFontFamily === ai.terminal.textFamily,
                  "Profile Colors and Font: the code in the terminal's font: " + (ct ? ct.font.family : "none") + " / " + ai.terminal.textFamily)
            panel(phpText, phpCode, "php", ", the terminal's font")
            measuredAgain(", the terminal's font")
            pickLook("profileColors")
            until(function() { return !view.terminalFont }, "back to Profile Colors")
        },
        function() {
            measuredAgain(", back to the system's font")
            // ---- a larger text, then back
            sizeWas = view.textSize
            view.zoomBy(3)
            until(function() { return view.textSize > sizeWas }, "three steps larger")
        },
        function() {
            measuredAgain(", three steps larger")
            view.zoomBy(-3)
            until(function() { return view.textSize === sizeWas }, "back to its size")
        },
        function() {
            measuredAgain(", back to its size")
        },
        function() {
            // ---- its Copy: the code alone
            probe.clearClipboard()
            var copy = named(codeOf(phpText), "repliesCodeCopy")
            check(!!copy && drawn(copy, "doc.on.doc") && copy.Accessible.name === "Copy Code", "Copy, before")
            if (copy) clickMiddle(copy)
            until(function() { return probe.clipboardText() === phpCode }, "its Copy: the code alone, no fence")
        },
        function() {
            var b = bubbleOf(phpText), c = codeOf(phpText), copy = named(c, "repliesCodeCopy"), words = named(c, "repliesCodeCopied")
            check(b.selected, "the card selected, as a click on it does")
            check(drawn(copy, "checkmark") && copy.on && String(symbolOf(copy).source).indexOf("color=" + String(view._boxFocusEdge).substring(1)) > 0,
                  "a checkmark, in the accent: " + symbolOf(copy).source)
            check(words.visible && words.text === "Copied" && rectOf(words).right <= rectOf(copy).x + 0.5, "\"Copied\" left of it")
            same(copy.Accessible.name, "Copied", "VoiceOver's name")
            var cardCopy = toolOf(phpText, "repliesToolCopy")
            check(!!cardCopy && !cardCopy.done, "the card's own Copy not")
            until(function() { return !c.copied && copy.symbolOpacity === 1 }, "a moment later, Copy again")
        },
        function() {
            var c = codeOf(phpText), copy = named(c, "repliesCodeCopy")
            check(drawn(copy, "doc.on.doc") && !named(c, "repliesCodeCopied").visible, "Copy again, its words gone")
            // ---- the card's own Copy: the Markdown as written
            toolOf(phpText, "repliesToolCopy").activated()
            until(function() { return probe.clipboardText() === phpText }, "the card's Copy: the Markdown as written")
        },
        function() {
            // ---- read aloud: not the code
            speechStandIn.utterances()
            toolOf(phpText, "repliesToolSpeak").activated()
            until(function() { return speech.speakingId !== "" }, "Read Aloud: it is read")
        },
        function() {
            var u = speechStandIn.utterances(), said = u.length > 0 ? u[0].text : ""
            check(said.indexOf("Code block, 7 lines.") >= 0, "read aloud: \"Code block\" and its lines, once")
            check(said.indexOf("feedCache") < 0 && said.indexOf("json_decode") < 0 && said.indexOf("```") < 0, "not its code, nor its fences")
            check(said.indexOf("Here is the fix") === 0 && said.indexOf("Check it with php -l feed.php") > 0, "the lines around it read")
            say("      read: " + JSON.stringify(said))
            speech.stop()
            // ---- a drag in the code picks its text
            var ct = codeTextOf(phpText), p = ct.mapToItem(null, ct.positionToRectangle(4).x + 1, ct.positionToRectangle(ct.text.indexOf("feedCache")).y + 4)
            var q = ct.mapToItem(null, ct.positionToRectangle(ct.text.indexOf("(string")).x, p.y - ct.mapToItem(null, 0, 0).y)
            probe.dragInView(a, p.x, p.y, q.x, q.y, 6)
            until(function() { return ct.selectedText !== "" }, "a drag in the code: its text picked")
        },
        function() {
            var b = bubbleOf(phpText), ct = codeTextOf(phpText)
            picked = ct.selectedText
            check(picked.length >= 6 && "function feedCache".indexOf(picked.trim()) >= 0, "what was dragged over: " + JSON.stringify(picked))
            same(b.selectedText, picked, "the card's text selected, that")
            same(view._cardTarget(b).text, picked, "what its menu and tools act on")
            // ---- typed from the code's text: into the box, Space too
            check(ct.activeFocus, "the code's text with the keyboard")
            view.promptBox.text = ""
            probe.press(a, " ", " ", 49, 0)
            probe.press(a, "b", "b", 11, 0)
            until(function() { return view.promptBox.activeFocus && view.promptBox.text === " b" }, "Space and B from the code's text: in the box")
        },
        function() {
            same(view.selectedCard, "", "the card let go")
            view.promptBox.text = ""
            view.selectCard(null)
            // ---- tildes, no language; a fence never closed
            panel(tildeText, tildeCode, "", ", tildes")
            same(bodiesIn(bubbleOf(tildeText)).map(shownOf).join(" + "), "Then build:", ", tildes: the line before it")
            panel(openText, openCode, "sh", ", never closed")
            same(bodiesIn(bubbleOf(openText)).map(shownOf).join(" + "), "Building:", ", never closed: the line before it, the rest code")
            bringIn(bubbleOf(tildeText))
            pause(300)
        },
        function() {
            // ---- with no language, its Copy over the code: covering none of it, "Copied" either
            probe.clearClipboard()
            clickMiddle(named(codeOf(tildeText), "repliesCodeCopy"))
            until(function() { return probe.clipboardText() === tildeCode }, "no language: its Copy, the code alone")
        },
        function() {
            var c = codeOf(tildeText), words = named(c, "repliesCodeCopied"), first = firstLine(codeTextOf(tildeText))
            check(c.copied && words.visible && rectOf(words).x >= first.right, "\"Copied\" past its first line's text: "
                  + Math.round(first.right) + " / " + Math.round(rectOf(words).x))
            picture("tilde")
            pause(300)
        },
        function() {
            // ---- a narrow pane: the long line scrolls inside the card
            a.width = 560
            until(function() { return view.width <= 560 && !!bubbleOf(longText) && bubbleOf(longText).room < 520 }, "a narrow pane")
        },
        function() { bringIn(bubbleOf(longText)); pause(300) },
        function() { picture("narrow"); pause(300) },
        function() {
            var b = bubbleOf(longText), c = codeOf(longText), card = cardOf(longText)
            panel(longText, longCode, "python", ", narrow")
            if (!c) return
            say("      feed " + Math.round(b.width) + ", card " + Math.round(card.width) + ", panel " + Math.round(c.width)
                + " of " + Math.round(c.natural))
            check(c.scrolls && card.width <= b.widest + 0.5, "too long for the card: scrolled inside it, the card no wider than its widest")
            var flick = c.sideBar.parent
            check(c.sideBar.visible && c.sideBar.size < 1, "a scroll bar under it")
            sideWas = flick.contentX
            var p = middleOf(flick)
            probe.wheelInView(a, p.x, p.y, -80, 0, true, 2, true)
            until(function() { return flick.contentX > sideWas + 10 }, "a trackpad's swipe to the side over it: it scrolls")
        },
        function() {
            var c = codeOf(longText), flick = c.sideBar.parent, p = middleOf(flick)
            check(flick.contentX <= flick.contentWidth - flick.width + 0.5, "within its ends")
            sideWas = flick.contentX
            view.feed.contentY = Math.max(0, view.feed.contentY - 200)
            feedWas = view.feed.contentY
            probe.wheelInView(a, p.x, p.y, -2, 0, false)
            pause(400)
        },
        function() {
            var flick = codeOf(longText).sideBar.parent
            check(Math.abs(view.feed.contentY - feedWas) > 10, "the wheel up and down over it moves the feed: "
                  + Math.round(feedWas) + " to " + Math.round(view.feed.contentY))
            same(flick.contentX, sideWas, "not the code")
            check(ai.terminal.aiRunning, "the tool still running")
        }
    ]
}
