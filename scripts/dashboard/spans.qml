// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Code spans of Markdown's in a pane's Chat View (MarkdownTable.spans,
// RepliesView's Bubble): a run of backticks up to the next run as long, the
// backticks hidden, its code in the code font (Menlo at nine tenths of the
// text's size in the looks with the system's font, the terminal's at its size
// in Profile Colors and Font) on a faint fill, the rest of the text as it
// was, its lines as high as a card's with none.
// Two backticks round one with a backtick in it; a backtick alone, and one
// whose match is past a blank line, left as written; markup in one drawn as
// written. A card with none, as most are, plain text. In a reply, in a prompt
// and in the text after a code block; in a reply as it grows. A long path in
// one measured in the code font: whole on its line where it fits, in a wide
// pane and in a narrow one. A pick across a span and a line break: ⌘C and
// Edit > Copy copy it as drawn, without its backticks, as plain text alone,
// and the card's tools act on that; the card's own Copy the Markdown as
// written. A key typed there goes to the prompt box. In each look and at a
// larger size. The cards are put into the view as its reads of a transcript
// put them; its AI tool is ai-standin.zsh, sent nothing. The clipboard is the
// harness's own. Drawn into PICTURES, when set. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "66666666-aaaa-4bbb-8ccc-eeeeeeeeeeee"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    property var view: null
    property var codeFm: null
    property var textFm: null
    property real sizeWas: 0

    function named(v, name) { return v ? all(v, function(i) { return i.objectName === name }, true)[0] || null : null }

    // ---- the cards' texts, synthetic, each with what it shows
    readonly property string path: "/Users/someone/Projects/feed/app/cache/feedCache.php"
    readonly property string runText: "Run `make -C app -j8` first, then `ls -la` in it.\nThe file is `" + path + "` now.\n\n"
                                      + "Write `<b>bold</b> & co` as it is."
    readonly property string runShown: "Run make -C app -j8 first, then ls -la in it.\nThe file is " + path + " now.\n\n"
                                       + "Write <b>bold</b> & co as it is."
    readonly property string tickText: "Use ``a ` b`` for a backtick, and `` `x` `` too."
    readonly property string tickShown: "Use a ` b for a backtick, and `x` too."
    readonly property string loneText: "A lone ` stays as it is."
    readonly property string blankText: "Start `open\n\nnot closed` here."
    readonly property string plainText: "No code in this one, as most are.\nA second line."
    readonly property string mineText: "Please run `npm test` again."
    readonly property string mineShown: "Please run npm test again."
    readonly property string fenceText: "Before it:\n```sh\nmake\n```\nThen `make install` it."
    // A blank line after the fence: the text after it starts with a line break.
    readonly property string gapText: "Built:\n```sh\nmake\n```\n\nNow `make check` it."
    // Line breaks first and last, and one written CR LF, as a plain text has.
    readonly property string edgeText: "\nFirst `a` line\r\nlast\n"
    readonly property string edgeShown: "\nFirst a line\nlast\n"
    readonly property string growText: "Working on `ma"
    readonly property string grownText: "Working on `make` now."
    readonly property string pickedShown: "app -j8 first, then ls -la in it.\nThe file"

    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function bubbleOf(text) {
        return all(view, function(i) { return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer") && i.visible && i.text === text }, true)[0] || null
    }
    function cardOf(text) { return named(bubbleOf(text), "repliesCard") }
    function bodiesIn(b) { return b ? all(b, function(i) { return i.objectName === "repliesBody" && i.visible }, false) : [] }
    function bodyOf(text) { return bodiesIn(bubbleOf(text))[0] || null }
    function toolOf(text, name) { return named(named(bubbleOf(text), "repliesCardTools"), name) }
    /// What `body` shows, as text: a rich text's paragraphs a line each.
    function shownOf(body) { return body ? body.getText(0, body.length).replace(/[\u2028\u2029]/g, "\n") : "" }
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    function clickMiddle(item) {
        var p = laidOut(item).mapToItem(null, item.width / 2, item.height / 2)
        probe.clickInView(a, p.x, p.y, false, 0, 1)
    }
    function press(characters, bare, code, held) { probe.press(a, characters, bare, code, held) }
    /// `b`'s card in sight, its top a little under the feed's.
    function bringIn(b) {
        view.following = false
        view.feed.contentY = Math.max(0, Math.min(view.feed.contentHeight - view.feed.height,
                                                  laidOut(b).mapToItem(view.feed.contentItem, 0, 0).y - 20))
    }
    // As Pane > Chat View Look lists them (ApplicationSettings.repliesLooks).
    readonly property var looks: ["crtPlus", "profileColors", "profileFont"]
    function pickLook(look) { a.paneActions.repliesLookActions[looks.indexOf(look)].trigger() }
    function windowRoot() { var r = a.contentItem; while (r.parent) r = r.parent; return r }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/spans-" + name + ".png"
        windowRoot().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    /// The color drawn at (x, y) of `item`, as [r, g, b].
    function pixel(item, x, y) {
        var bytes = new Uint8Array(probe.pixelsOf(item))
        var dpr = Math.round(Math.sqrt(bytes.length / 4 / (item.width * item.height)))
        var i = (Math.floor(y * dpr) * Math.round(item.width * dpr) + Math.floor(x * dpr)) * 4
        return [bytes[i + 2], bytes[i + 1], bytes[i]]
    }
    function rgb(c) { return [Math.round(c.r * 255), Math.round(c.g * 255), Math.round(c.b * 255)] }
    function apart(x, y) { return Math.max(Math.abs(x[0] - y[0]), Math.abs(x[1] - y[1]), Math.abs(x[2] - y[2])) }
    /// The color behind the `k`th character of `word` in `body`: halfway
    /// across it, halfway down its line (a space: none of a glyph's).
    function behind(body, word, k) {
        var s = shownOf(body), p = s.indexOf(word) + k
        var r0 = body.positionToRectangle(p), r1 = body.positionToRectangle(p + 1)
        return pixel(body, (r0.x + r1.x) / 2, r0.y + r0.height / 2)
    }
    /// How wide `word` is drawn in `body`, on its line; -1 for broken
    /// across two.
    function drawnWidth(body, word) {
        var s = shownOf(body), p = s.indexOf(word)
        var r0 = body.positionToRectangle(p), r1 = body.positionToRectangle(p + word.length - 1), r2 = body.positionToRectangle(p + word.length)
        return r0.y !== r1.y ? -1 : r1.y === r2.y ? r2.x - r0.x : r1.x + (r1.x - body.positionToRectangle(p + word.length - 2).x) - r0.x
    }
    /// `word`'s width in a span's font: the code's, at nine tenths of the
    /// text's size with the system's font, at its size with the terminal's.
    function codeWidth(word) {
        codeFm.font.family = view.codeFontFamily
        codeFm.font.pointSize = view.terminalFont ? view.textSize : view.textSize * 0.9
        return codeFm.advanceWidth(word)
    }
    function textWidth(word) {
        textFm.font.family = view.fontFamily
        textFm.font.pointSize = view.textSize
        return textFm.advanceWidth(word)
    }
    /// Whether `word` is drawn whole, on one line of `body`.
    function whole(body, word) {
        var s = shownOf(body), p = s.indexOf(word)
        return p >= 0 && body.positionToRectangle(p).y === body.positionToRectangle(p + word.length - 1).y
    }
    /// `body`'s lines, each as high as a line of a card with no span (`h`),
    /// and those a span starts on too.
    function linesEven(body, h, spansAt, at) {
        var s = shownOf(body), starts = [0].concat(spansAt.map(function(w) { return s.indexOf(w) }))
        for (var i = 0; i < s.length; i++) if (s.charAt(i) === "\n") starts.push(i + 1)
        var heights = starts.map(function(p) { return body.positionToRectangle(p).height })
        check(heights.every(function(x) { return Math.abs(x - h) <= 0.25 }), "its lines as high as a card's with none: "
              + heights.join(",") + " / " + h + at)
        check(Math.abs(body.height - body.lineCount * h) <= 0.5, "nothing between them: " + body.height + " for "
              + body.lineCount + " lines" + at)
    }

    /// The checks of every look and size: each card as it should show.
    function drawnAsCode(at) {
        var plain = bodyOf(plainText), run = bodyOf(runText)
        if (!plain || !run) return check(false, "the cards" + at)
        var h = plain.positionToRectangle(0).height
        // ---- the reply's: its spans as code, the rest as it was
        check(run.textFormat === TextEdit.RichText, "a reply with spans: rich text" + at)
        same(JSON.stringify(shownOf(run)), JSON.stringify(runShown), "its backticks hidden, the rest as written, markup too" + at)
        same(bubbleOf(runText).text, runText, "the card's text the Markdown as written" + at)
        linesEven(run, h, ["make -C", "ls -la", path, "<b>"], at)
        ;["make -C app -j8", "ls -la", "<b>bold</b> & co"].forEach(function(w) {
            var d = drawnWidth(run, w), c = codeWidth(w)
            check(Math.abs(d - c) <= 1, "\"" + w + "\" in the code font, " + view.codeFontFamily + ": " + d.toFixed(1) + " / " + c.toFixed(1) + at)
        })
        var dw = drawnWidth(run, "first"), tw = textWidth("first")
        check(Math.abs(dw - tw) <= 1, "the words round them in the text's font: " + dw.toFixed(1) + " / " + tw.toFixed(1) + at)
        var b = bubbleOf(runText)
        if (codeWidth(path) + 2 * view._textInset <= b.widest)
            check(whole(run, path), "the path whole on its line, the card measured for it in the code font" + at)
        // ---- the others
        var tick = bodyOf(tickText)
        check(!!tick && tick.textFormat === TextEdit.RichText && shownOf(tick) === tickShown,
              "two backticks round one: " + JSON.stringify(shownOf(tick)) + at)
        ;[[loneText, "a backtick alone"], [blankText, "a match past a blank line"], [plainText, "no span"]].forEach(function(c) {
            var x = bodyOf(c[0])
            check(!!x && x.textFormat === TextEdit.PlainText && x.text === c[0], c[1] + ": plain text, as written" + at)
        })
        var mine = bodyOf(mineText)
        check(!!mine && mine.textFormat === TextEdit.RichText && shownOf(mine) === mineShown,
              "a prompt with one: " + JSON.stringify(shownOf(mine)) + at)
        var fenced = bodiesIn(bubbleOf(fenceText))
        same(fenced.map(function(x) { return (x.textFormat === TextEdit.RichText ? "rich " : "plain ") + JSON.stringify(shownOf(x)) }).join(" + "),
             "plain \"Before it:\" + rich \"Then make install it.\"", "round a code block: the text after it" + at)
        var gap = bodiesIn(bubbleOf(gapText))[1]
        check(!!gap && shownOf(gap) === "\nNow make check it." && gap.lineCount === 2,
              "after a blank line after a code block, the blank line kept: " + JSON.stringify(gap ? shownOf(gap) : null)
              + ", " + (gap ? gap.lineCount : 0) + " lines" + at)
        var edge = bodyOf(edgeText)
        check(!!edge && edge.textFormat === TextEdit.RichText && shownOf(edge) === edgeShown && edge.lineCount === 4,
              "line breaks first and last kept, a CR LF one: " + JSON.stringify(edge ? shownOf(edge) : null)
              + ", " + (edge ? edge.lineCount : 0) + " lines" + at)
    }
    /// Behind a span, its fill; behind the text round it, the card.
    function filled(text, word, k, outside, l, at) {
        var body = bodyOf(text), card = cardOf(text)
        if (!body) return check(false, "the card" + at)
        var cardRgb = rgb(card.color), inside = behind(body, word, k), out = behind(body, outside, l)
        check(apart(inside, cardRgb) >= 6, "behind \"" + word + "\" a fill: " + inside + " on " + cardRgb + at)
        check(apart(out, cardRgb) <= 2, "behind the text round it the card: " + out + at)
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            codeFm = Qt.createQmlObject("import QtQuick; FontMetrics {}", t)
            textFm = Qt.createQmlObject("import QtQuick; FontMetrics {}", t)
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 60000 0\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            pickLook("crtPlus")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            put(1000, -1, true, mineText)
            put(1000, 1001, false, runText)
            put(2000, -1, true, "And a backtick?")
            put(2000, 2001, false, tickText)
            put(3000, -1, true, "Alone?")
            put(3000, 3001, false, loneText)
            put(4000, -1, true, "Across?")
            put(4000, 4001, false, blankText)
            put(5000, -1, true, "Plain?")
            put(5000, 5001, false, plainText)
            put(6000, -1, true, "Fenced?")
            put(6000, 6001, false, fenceText)
            put(6500, -1, true, "A gap?")
            put(6500, 6501, false, gapText)
            put(6700, -1, true, "Edges?")
            put(6700, 6701, false, edgeText)
            put(7000, -1, true, "Growing?")
            put(7000, 7001, false, growText)
            until(function() { return !!bubbleOf(runText) && !!bubbleOf(growText) }, "the cards in the view")
        },
        function() { bringIn(bubbleOf(mineText)); pause(300) },
        function() { picture("system"); pause(300) },
        function() {
            // ---- the system's font: spans in Menlo
            same(view.codeFontFamily, "Menlo", "the code font Menlo, the look with the system's font")
            drawnAsCode(", the system's font")
            filled(runText, "ls -la", 2, "Run make", 3, ", a reply")
            filled(mineText, "npm test", 3, "Please run", 6, ", a prompt")
            // ---- a reply as it grows: a backtick not matched yet, then matched
            var grow = bodyOf(growText)
            check(!!grow && grow.textFormat === TextEdit.PlainText && grow.text === growText, "growing, its backtick alone so far: plain text")
            put(7000, 7001, false, grownText)
            until(function() { return !!bubbleOf(grownText) }, "the reply grown")
        },
        function() {
            var grown = bodyOf(grownText)
            check(!!grown && grown.textFormat === TextEdit.RichText && shownOf(grown) === "Working on make now.",
                  "grown, its span matched: " + (grown ? JSON.stringify(shownOf(grown)) : "none"))
            // ---- a pick across a span and a line break
            var run = bodyOf(runText)
            clickMiddle(run)
            until(function() { return run.activeFocus }, "the reply's text with the keyboard")
        },
        function() {
            var run = bodyOf(runText), s = shownOf(run), from = s.indexOf("app -j8")
            run.select(from, from + pickedShown.length)
            same(JSON.stringify(bubbleOf(runText).selectedText), JSON.stringify(pickedShown), "the card's text selected, as drawn")
            same(JSON.stringify(view._cardTarget(bubbleOf(runText)).text), JSON.stringify(pickedShown), "what its menu and tools act on")
            probe.copyText("kept")
            press("c", "c", 8, 8)
            pause(200)
        },
        function() {
            same(JSON.stringify(probe.clipboardText()), JSON.stringify(pickedShown), "⌘C: what was picked, as drawn, its line break a line's")
            same(probe.clipboardFormats().join(","), "text/plain", "as plain text alone")
            probe.copyText("kept")
            check(probe.fireMenuItem("Edit", "Copy"), "Edit > Copy found")
            pause(200)
        },
        function() {
            same(JSON.stringify(probe.clipboardText()), JSON.stringify(pickedShown), "Edit > Copy: the same")
            same(probe.clipboardFormats().join(","), "text/plain", "Edit > Copy: plain text alone")
            // ---- typed there: into the box
            var run = bodyOf(runText)
            check(run.activeFocus, "the reply's text still with the keyboard")
            view.promptBox.text = ""
            press(" ", " ", 49, 0)
            press("x", "x", 7, 0)
            until(function() { return view.promptBox.activeFocus && view.promptBox.text === " x" }, "Space and X from the reply's text: in the box")
        },
        function() {
            view.promptBox.text = ""
            // ---- the card's own Copy: the Markdown as written
            bodyOf(runText).deselect()
            view.selectCard(bubbleOf(runText))
            toolOf(runText, "repliesToolCopy").activated()
            until(function() { return probe.clipboardText() === runText }, "the card's Copy: the Markdown as written, its backticks too")
        },
        function() {
            view.selectCard(null)
            // ---- Profile Colors and Font: the terminal's font
            pickLook("profileFont")
            until(function() { return view.terminalFont }, "Profile Colors and Font")
        },
        function() { bringIn(bubbleOf(mineText)); pause(300) },
        function() { picture("terminal"); pause(300) },
        function() {
            same(view.codeFontFamily, ai.terminal.textFamily, "the code font the terminal's")
            drawnAsCode(", the terminal's font")
            filled(runText, "ls -la", 2, "Run make", 3, ", a reply, the terminal's font")
            // ---- Profile Colors, larger, then back
            pickLook("profileColors")
            until(function() { return !view.terminalFont }, "Profile Colors")
        },
        function() {
            drawnAsCode(", Profile Colors")
            sizeWas = view.textSize
            view.zoomBy(3)
            until(function() { return view.textSize > sizeWas }, "three steps larger")
        },
        function() { pause(300) },
        function() {
            drawnAsCode(", three steps larger")
            view.zoomBy(-3)
            until(function() { return view.textSize === sizeWas }, "back to its size")
        },
        function() {
            // ---- a narrow pane: the path still whole, where it fits
            a.width = 560
            until(function() { return view.width <= 560 && !!bubbleOf(runText) && bubbleOf(runText).room < 520 }, "a narrow pane")
        },
        function() { bringIn(bubbleOf(runText)); pause(300) },
        function() { picture("narrow"); pause(300) },
        function() {
            var b = bubbleOf(runText), run = bodyOf(runText)
            say("      feed " + Math.round(b.width) + ", card " + Math.round(cardOf(runText).width) + ", path " + Math.round(codeWidth(path))
                + ", widest " + Math.round(b.widest))
            check(codeWidth(path) + 2 * view._textInset <= b.widest, "the path fits the widest card")
            check(whole(run, path), "narrow: the path whole on its line, the card measured for it in the code font")
            check(ai.terminal.aiRunning, "the tool still running")
        }
    ]
}
