// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The styles of Markdown's text in a pane's Chat View (MarkdownTable.styled,
// RepliesView's _richOf): in a reply, **strong** and __strong__, *em* and
// _em_, both, ~~struck~~, <u>underlined</u>, a heading's line without its
// marks, and a link's text underlined, its marks not drawn; a web link
// opened as one in the terminal is, a click on it asking for a browser pane,
// another link not one. Not in a code span, a code block, or a prompt the
// person sent, drawn as typed; no other HTML taken. Drawn as written: names
// (snake_case_names, __init__), sums (2 * 3 * 4), a path's patterns (*.cpp,
// **/*.js), a mark escaped (\*), and a strong mark not closed yet in a reply
// as it grows, the card plain text until it is. In a table's cells. Measured
// as drawn: a card as wide as its line in bold, a table's column as its
// cells in their styles. A pick across them copied without the marks, as
// plain text alone. Seen in every built-in profile, in both looks of the
// profile's: strong bolder, em slanted; where the font draws no bold (a
// bitmap font, or a terminal's font with no bold face) strong on a fill, and
// with a bitmap font, which the terminal draws in no italic either, em in a
// fainter tone; a fill, a code span's too, that ends a line not filling the
// next. The cards are put into the view as its reads of a transcript put
// them; its AI tool is ai-standin.zsh, sent nothing. The clipboard is the
// harness's own. Drawn into PICTURES, when set. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "77777777-aaaa-4bbb-8ccc-eeeeeeeeeeee"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    property var view: null
    property var fm: null
    property var linksAsked: []
    property var profileNames: []
    property int profileAt: 0
    property string lookNow: "profileColors"
    property var seenIn: []
    property real wantsWas: 0

    function named(v, name) { return v ? all(v, function(i) { return i.objectName === name }, true)[0] || null : null }

    // ---- the cards' texts, synthetic, each with what it shows
    readonly property string webLink: "https://127.0.0.1:9/styles-link"
    readonly property string styleText: "A **bold** word, __strong too__, *italic* and _also_, ***both***, ~~struck out~~ and <u>under it</u>."
    readonly property string styleShown: "A bold word, strong too, italic and also, both, struck out and under it."
    readonly property string headText: "# Title\nBody line\n###### Six ##"
    readonly property string headShown: "Title\nBody line\nSix"
    readonly property string linkText: "See [the docs](" + webLink + ") or [a file](file:///etc/hosts) here."
    readonly property string linkShown: "See the docs or a file here."
    readonly property string literalText: "snake_case_names, 2 * 3 * 4, *.cpp, **/*.js and **/*.ts, __init__, \\*escaped\\* and **unclosed"
    readonly property string literalShown: "snake_case_names, 2 * 3 * 4, *.cpp, **/*.js and **/*.ts, __init__, *escaped* and **unclosed"
    readonly property string codeText: "Run `**not bold**` then **bold** and `_x_` now."
    readonly property string codeShown: "Run **not bold** then bold and _x_ now."
    readonly property string blockText: "Before:\n```\n**not bold** *x*\n```\nAfter **bold**."
    readonly property string tableText: "| **Head** | *b* |\n|---|---:|\n| ~~gone cell~~ | `**d**` |\n| [e](" + webLink + ") | plain |"
    readonly property string htmlText: "<b>no</b> <i>no</i> <u onclick=\"x\">no</u> <span style=\"color:red\">no</span> &amp; <script>x</script> **yes**"
    readonly property string htmlShown: "<b>no</b> <i>no</i> <u onclick=\"x\">no</u> <span style=\"color:red\">no</span> &amp; <script>x</script> yes"
    readonly property string mineText: "Please **keep** this *as typed* and `npm test`"
    readonly property string mineShown: "Please **keep** this *as typed* and npm test"
    readonly property string wideText: "**A line in bold, longer than the card's label, measured as it is drawn**"
    readonly property string wideShown: "A line in bold, longer than the card's label, measured as it is drawn"
    readonly property string growText: "Working **on it"
    readonly property string spillText: "A line ending in `code`\nnext line\nand **in bold**\nlast line"
    readonly property string spillShown: "A line ending in code\nnext line\nand in bold\nlast line"
    readonly property string grownText: "Working **on it** now."
    // For the look of each style: a word of upright strokes twice as written,
    // then in two styles, the last at its line's end for an italic's lean;
    // and a phrase in each, with a space inside for what is drawn under or
    // behind it with no glyph there, nothing under the lines' under those.
    // Short lines, so that none wraps in the widest of fonts.
    readonly property string seenText: "llll llll **llll** *llll*\n**bold one** ~~gone one~~\n<u>under one</u> [link one](" + webLink + ")\n."
    readonly property string seenShown: "llll llll llll llll\nbold one gone one\nunder one link one\n."
    readonly property string pickedShown: "bold word, strong too, italic"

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
    function cellsOf(text) { return all(bubbleOf(text), function(i) { return i.objectName === "repliesCell" }, false) }
    function cellAt(text, row, column) { return cellsOf(text).filter(function(c) { return c.row === row && c.column === column })[0] || null }
    /// What `body` shows, as text: a rich text's paragraphs a line each.
    function shownOf(body) { return body ? body.getText(0, body.length).replace(/[\u2028\u2029]/g, "\n") : "" }
    /// The style of the run of `body`'s rich text that holds `word` (its
    /// `n`th), as the text's own HTML gives it; "" for a plain one.
    function styleOf(body, word, n) {
        var html = body.getFormattedText(0, body.length), found = -1
        var run = /<span style="([^"]*)">([^<]*)<\/span>/g, m
        while ((m = run.exec(html)) !== null) {
            if (m[2].indexOf(word) >= 0 && ++found === (n || 0)) return m[1]
        }
        return ""
    }
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    function press(characters, bare, code, held) { probe.press(a, characters, bare, code, held) }
    function bringIn(b) {
        view.following = false
        view.feed.contentY = Math.max(0, Math.min(view.feed.contentHeight - view.feed.height,
                                                  laidOut(b).mapToItem(view.feed.contentItem, 0, 0).y - 20))
    }
    readonly property var looks: ["crtPlus", "profileColors", "profileFont"]
    function pickLook(look) { a.paneActions.repliesLookActions[looks.indexOf(look)].trigger() }
    function windowRoot() { var r = a.contentItem; while (r.parent) r = r.parent; return r }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/styles-" + name + ".png"
        windowRoot().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    function loadProfile(name) {
        var list = app.appSettings.profilesList
        for (var i = 0; i < list.count; i++) {
            if (list.get(i).text === name) {
                tabsOf(a).loadProfileForCurrentTab(list.get(i).obj_string)
                return true
            }
        }
        return check(false, "a built-in profile " + name)
    }
    function rgb(c) { return [Math.round(c.r * 255), Math.round(c.g * 255), Math.round(c.b * 255)] }
    function apart(x, y) { return Math.max(Math.abs(x[0] - y[0]), Math.abs(x[1] - y[1]), Math.abs(x[2] - y[2])) }
    /// `item` drawn: { at(x, y): its color there, as [r, g, b], dpr }.
    function drawn(item) {
        var bytes = new Uint8Array(probe.pixelsOf(item))
        var dpr = Math.round(Math.sqrt(bytes.length / 4 / (item.width * item.height))), w = Math.round(item.width * dpr)
        return { dpr: dpr, at: function(x, y) {
            var i = (Math.floor(y) * w + Math.floor(x)) * 4
            return [bytes[i + 2], bytes[i + 1], bytes[i]]
        } }
    }
    /// The box of the characters of `body` from `p` to `p + n`, on its line;
    /// null where they are not on one.
    function boxOf(body, p, n) {
        var r0 = body.positionToRectangle(p), r1 = body.positionToRectangle(p + n)
        return r0.y !== r1.y ? null : { x: r0.x, y: r0.y, w: r1.x - r0.x, h: r0.height }
    }
    /// `box` with `part` of its width off each side, off its neighbors' ink.
    function inner(box, part) { return { x: box.x + box.w * part, y: box.y, w: box.w * (1 - 2 * part), h: box.h } }
    /// How many pixels of `box` of `pic` are further than `far` from `back`,
    /// in rows `from` to `to` of its height (0 to 1, past 1 under it).
    function inkIn(pic, box, back, far, from, to) {
        var d = pic.dpr, n = 0
        for (var y = Math.ceil((box.y + box.h * from) * d); y < Math.floor((box.y + box.h * to) * d); y++)
            for (var x = Math.ceil(box.x * d); x < Math.floor((box.x + box.w) * d); x++)
                if (apart(pic.at(x, y), back) > far) n++
        return n
    }
    /// How far the inkiest pixel of `box` of `pic` is from `back`.
    function inkiest(pic, box, back) {
        var d = pic.dpr, most = 0
        for (var y = Math.ceil(box.y * d); y < Math.floor((box.y + box.h) * d); y++)
            for (var x = Math.ceil(box.x * d); x < Math.floor((box.x + box.w) * d); x++)
                most = Math.max(most, apart(pic.at(x, y), back))
        return most
    }
    /// How `box`'s ink leans: by least squares, how far the middle of its ink
    /// on each row, each pixel weighed by how inked, moves right for each row
    /// up; an italic's leans right. Its strokes' alone, in the middle of its
    /// height, off a glyph's serifs and feet.
    function leanOf(pic, box, back) {
        var d = pic.dpr, rows = []
        for (var y = Math.ceil(box.y * d); y < Math.floor((box.y + box.h) * d); y++) {
            var sum = 0, n = 0
            for (var x = Math.ceil(box.x * d); x < Math.floor((box.x + box.w) * d); x++) {
                var w = apart(pic.at(x, y), back)
                if (w > 8) { sum += x * w; n += w }
            }
            if (n > 0) rows.push([y, sum / n])
        }
        if (rows.length < 4) return 0
        var top = rows[0][0], tall = rows[rows.length - 1][0] - top
        rows = rows.filter(function(r) { return r[0] >= top + tall * 0.3 && r[0] <= top + tall * 0.7 })
        var ys = rows.map(function(r) { return r[0] }), xs = rows.map(function(r) { return r[1] })
        var my = ys.reduce(function(a, b) { return a + b }, 0) / ys.length, mx = xs.reduce(function(a, b) { return a + b }, 0) / xs.length
        var num = 0, den = 0
        for (var i = 0; i < ys.length; i++) { num += (ys[i] - my) * (xs[i] - mx); den += (ys[i] - my) * (ys[i] - my) }
        return den > 0 ? -num / den : 0
    }
    /// Whether the row of `body` holding its character `p` is unfilled from
    /// just past its text to its end, as `pic` draws it on `back`.
    function unfilledAfter(pic, body, p, back) {
        var r = body.positionToRectangle(p), y = Math.floor((r.y + r.height / 2) * pic.dpr), worst = 0
        for (var x = Math.ceil((r.x + 3) * pic.dpr); x < Math.floor((body.width - 1) * pic.dpr); x++)
            worst = Math.max(worst, apart(pic.at(x, y), back))
        return worst
    }
    function fmWidth(text, weight, italic) {
        fm.font.family = view.fontFamily
        fm.font.pointSize = view.textSize
        fm.font.weight = weight
        fm.font.italic = italic
        return fm.advanceWidth(text)
    }

    /// What strong text's style holds in the look and profile shown.
    function strongStyle() { return view._boldless ? "background-color:" : "font-weight:" + view._strong }
    /// Whether `style` is em's in the look and profile shown.
    function emStyle(style) {
        return view._bitmap ? /(^|[ ;])color:#/.test(style) && style.indexOf("font-style:italic") < 0 : style.indexOf("font-style:italic") >= 0
    }
    /// The checks of each style, in the look and profile shown: drawn as its
    /// HTML says and its marks not drawn.
    function stylesDrawn(at) {
        var body = bodyOf(styleText)
        if (!body) return check(false, "the styles' card" + at)
        check(body.textFormat === TextEdit.RichText, "styles: rich text" + at)
        same(JSON.stringify(shownOf(body)), JSON.stringify(styleShown), "styles: their marks not drawn" + at)
        same(bubbleOf(styleText).text, styleText, "the card's text the Markdown as written" + at)
        var strong = strongStyle()
        ;[["bold", strong], ["strong too", strong], ["struck out", "line-through"], ["under it", "underline"]].forEach(function(c) {
            var s = styleOf(body, c[0])
            check(s.indexOf(c[1]) >= 0, "\"" + c[0] + "\": " + c[1] + ", its style " + JSON.stringify(s) + at)
        })
        ;["italic", "also"].forEach(function(word) {
            var s = styleOf(body, word)
            check(emStyle(s), "\"" + word + "\": em, its style " + JSON.stringify(s) + at)
        })
        var both = styleOf(body, "both")
        check(both.indexOf(strong) >= 0 && emStyle(both), "\"both\" strong and em: " + JSON.stringify(both) + at)
        same(styleOf(body, " word, "), "", "the text between them plain" + at)
        // ---- a heading's line
        var head = bodyOf(headText)
        same(JSON.stringify(shownOf(head)), JSON.stringify(headShown), "headings: their marks not drawn" + at)
        check(styleOf(head, "Title").indexOf(strong) >= 0 && styleOf(head, "Six").indexOf(strong) >= 0, "headings strong" + at)
        same(styleOf(head, "Body line"), "", "the line between them plain" + at)
    }
    /// A line after one ending in a fill, a code span's or strong text's
    /// where it is one, drawn on the card's color past its text.
    function spillSeen(at) {
        var body = bodyOf(spillText), card = cardOf(spillText)
        if (!body || shownOf(body) !== spillShown) return check(false, "the card of lines ending in a fill" + at)
        var pic = drawn(body), back = rgb(card.color), s = shownOf(body)
        var afterCode = unfilledAfter(pic, body, s.indexOf("next line") + 9, back)
        check(afterCode <= 3, "after a line ending in a code span, the next unfilled: " + afterCode + at)
        var afterStrong = unfilledAfter(pic, body, s.indexOf("last line") + 9, back)
        check(afterStrong <= 3, "after one ending in strong text, the next unfilled: " + afterStrong + (view._boldless ? ", strong on a fill" : "") + at)
    }

    /// The look of each style in the profile and look shown, measured.
    function seen(at) {
        var body = bodyOf(seenText), card = cardOf(seenText)
        if (!body || shownOf(body) !== seenShown) return check(false, "the card of the styles' look" + at)
        var pic = drawn(body), back = rgb(card.color), s = shownOf(body), p = []
        for (var i = 0, k = -1; i < 4; i++) p.push(k = s.indexOf("llll", k + 1))
        var words = p.map(function(x) { return boxOf(body, x, 4) })
        function space(word) { var b = boxOf(body, s.indexOf(word) + word.indexOf(" "), 1); return b && inner(b, 0.25) }
        var boxes = { plain: words[0], bold: words[2], italic: words[3], strongSpace: space("bold one"), struckSpace: space("gone one"),
                      underSpace: space("under one"), linkSpace: space("link one"), plainSpace: space("llll llll") }
        var broken = Object.keys(boxes).filter(function(k) { return !boxes[k] })
        if (!check(broken.length === 0, "each on its line: " + (broken.join(", ") || "all") + at)) return
        var under = inkIn(pic, boxes.underSpace, back, 40, 0.55, 1.45), link = inkIn(pic, boxes.linkSpace, back, 40, 0.55, 1.45)
        var struck = inkIn(pic, boxes.struckSpace, back, 40, 0.25, 0.75)
        var line = { profile: profileNames[profileAt] || "", look: view.look, bitmap: view._bitmap, boldless: view._boldless,
                     under: under, link: link, struck: struck }
        check(under > 0 && link > 0, "underlined, a link too: drawn under a space in it: " + under + ", " + link + at)
        check(struck > 0, "struck: a line through a space in it: " + struck + at)
        check(inkIn(pic, boxes.plainSpace, back, 20, 0, 1) === 0, "a plain space: nothing there" + at)
        if (view._boldless) {
            // Behind a space in strong text, its fill.
            var b = boxes.strongSpace, fill = pic.at(Math.floor((b.x + b.w / 2) * pic.dpr), Math.floor((b.y + b.h / 2) * pic.dpr))
            line.fill = apart(fill, back)
            check(line.fill >= 6, "strong, a font with no bold: on a fill: " + fill + " on " + back + at)
        } else {
            var plainInk = inkIn(pic, boxes.plain, back, 60, 0, 1), boldInk = inkIn(pic, boxes.bold, back, 60, 0, 1)
            line.ink = boldInk + "/" + plainInk
            check(boldInk >= plainInk * 1.08, "strong: bolder than the same word plain: " + boldInk + " / " + plainInk + at)
        }
        if (view._bitmap) {
            // Em in a fainter tone of the text: its inkiest pixel nearer the card.
            var plainMost = inkiest(pic, boxes.plain, back), emMost = inkiest(pic, boxes.italic, back)
            line.tone = emMost + "/" + plainMost
            check(emMost > 0 && emMost <= plainMost * 0.85, "em, a bitmap font: in a fainter tone: " + emMost + " / " + plainMost + at)
        } else {
            // The italic's top past its advance: its box as far again right,
            // nothing after it on its line, up to the body's edge (its pixels
            // past that are the next row's).
            var it = boxes.italic, italicBox = { x: it.x, y: it.y, w: Math.min(it.w + it.h * 0.4, body.width - it.x), h: it.h }
            var lean = leanOf(pic, italicBox, back), upright = leanOf(pic, boxes.plain, back)
            line.lean = lean.toFixed(3) + "/" + upright.toFixed(3)
            if (!check(lean >= upright + 0.08, "em: leaning right, the same word plain not: " + lean.toFixed(3) + " / " + upright.toFixed(3) + at))
                picture("lean-" + line.profile.replace(/[^A-Za-z0-9]/g, ""))
        }
        if (line.profile === "Cupertino Color" && view.look === "profileFont")
            check(!view._boldless, "Menlo, which has a bold face: strong drawn in it" + at)
        seenIn.push(line)
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            fm = Qt.createQmlObject("import QtQuick; FontMetrics {}", t)
            ai.terminal.webLinkRequested.connect(function(url) { linksAsked = linksAsked.concat([url]) })
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 60000 0\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            pickLook("profileColors")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            put(1000, -1, true, mineText)
            put(1000, 1001, false, styleText)
            put(1500, -1, true, "Fills?")
            put(1500, 1501, false, spillText)
            put(2000, -1, true, "Headings?")
            put(2000, 2001, false, headText)
            put(3000, -1, true, "Literal?")
            put(3000, 3001, false, literalText)
            put(4000, -1, true, "Code?")
            put(4000, 4001, false, codeText)
            put(4500, -1, true, "A block?")
            put(4500, 4501, false, blockText)
            put(5000, -1, true, "A table?")
            put(5000, 5001, false, tableText)
            put(6000, -1, true, "HTML?")
            put(6000, 6001, false, htmlText)
            put(7000, -1, true, "Wide?")
            put(7000, 7001, false, wideText)
            put(7500, -1, true, "Seen?")
            put(7500, 7501, false, seenText)
            put(8000, -1, true, "Links?")
            put(8000, 8001, false, linkText)
            put(9000, -1, true, "Growing?")
            put(9000, 9001, false, growText)
            until(function() { return !!bubbleOf(styleText) && !!bubbleOf(growText) }, "the cards in the view")
        },
        function() { bringIn(bubbleOf(mineText)); pause(300) },
        function() { picture("normal"); pause(300) },
        function() {
            // ---- the system's font, the profile's colors
            stylesDrawn(", Profile Colors")
            // ---- drawn as written
            var lit = bodyOf(literalText)
            same(JSON.stringify(shownOf(lit)), JSON.stringify(literalShown), "names, sums, patterns, escaped and unclosed marks as written")
            check(lit.getFormattedText(0, lit.length).search(/font-weight:6|font-style:italic|line-through|underline/) < 0,
                  "and in no style")
            var code = bodyOf(codeText)
            same(JSON.stringify(shownOf(code)), JSON.stringify(codeShown), "code spans: their text as written")
            var notBold = styleOf(code, "**not bold**"), bold = styleOf(code, "bold", 1)
            check(notBold.indexOf("font-weight:600") < 0 && notBold.indexOf("font-family:") >= 0, "in a code span, no style: " + JSON.stringify(notBold))
            check(bold.indexOf("font-weight:600") >= 0, "beside it, strong: " + JSON.stringify(bold))
            var block = named(bubbleOf(blockText), "repliesCodeText")
            same(block ? block.text : null, "**not bold** *x*", "a code block: as written")
            var after = bodiesIn(bubbleOf(blockText))
            check(after.length === 2 && shownOf(after[1]) === "After bold." && styleOf(after[1], "bold").indexOf("font-weight:600") >= 0,
                  "the text after it styled: " + (after[1] ? JSON.stringify(shownOf(after[1])) : "none"))
            var html = bodyOf(htmlText)
            same(JSON.stringify(shownOf(html)), JSON.stringify(htmlShown), "other HTML: drawn as written")
            var htmlStyles = html.getFormattedText(0, html.length)
            check(htmlStyles.search(/color:#ff0000|font-style:italic|underline/) < 0 && styleOf(html, "yes").indexOf("font-weight:600") >= 0
                  && styleOf(html, "no").indexOf("font-weight") < 0, "none of it taken, only the Markdown's: " + JSON.stringify(styleOf(html, "no")))
            var mine = bodyOf(mineText)
            same(JSON.stringify(shownOf(mine)), JSON.stringify(mineShown), "a prompt: as typed, but its code span")
            check(mine.getFormattedText(0, mine.length).search(/font-weight:6|font-style:italic/) < 0, "a prompt: in no style")
            // ---- a reply as it grows: a mark not closed, then closed
            var grow = bodyOf(growText)
            check(!!grow && grow.textFormat === TextEdit.PlainText && grow.text === growText, "growing, its mark not closed: plain text, as written")
            wantsWas = bubbleOf(growText).wants
            put(9000, 9001, false, grownText)
            until(function() { return !!bubbleOf(grownText) }, "the reply grown")
        },
        function() {
            var grown = bodyOf(grownText)
            check(!!grown && grown.textFormat === TextEdit.RichText && shownOf(grown) === "Working on it now."
                  && styleOf(grown, "on it").indexOf("font-weight:600") >= 0, "grown, its mark closed: " + (grown ? JSON.stringify(shownOf(grown)) : "none"))
            check(bubbleOf(grownText).wants >= wantsWas, "its card no narrower as it grew: " + bubbleOf(grownText).wants + " / " + wantsWas)
            // ---- measured as drawn
            var wide = bodyOf(wideText), card = cardOf(wideText)
            same(shownOf(wide), wideShown, "a line in bold: its marks not drawn")
            var boldWidth = fmWidth(wideShown, view._strong, false)
            check(wide.lineCount === 1, "on one line: " + wide.lineCount + " lines")
            check(Math.abs(card.width - 2 * view._textInset - boldWidth) <= 3, "the card as wide as its line in bold: "
                  + (card.width - 2 * view._textInset).toFixed(1) + " / " + boldWidth.toFixed(1))
            var table = named(bubbleOf(tableText), "repliesTable")
            same(cellsOf(tableText).map(function(c) { return c.getText(0, c.length) }).join("|"), "Head|b|gone cell|**d**|e|plain",
                 "a table's cells: their marks not drawn, a code span's text as written")
            check(styleOf(cellAt(tableText, 1, 0), "gone cell").indexOf("line-through") >= 0, "a cell struck")
            check(styleOf(cellAt(tableText, 0, 1), "b").indexOf("font-style:italic") >= 0, "a header's cell in italic")
            check(styleOf(cellAt(tableText, 1, 1), "**d**").indexOf("font-weight:600") < 0, "a code span in a cell: no style")
            same(cellAt(tableText, 1, 1).horizontalAlignment, TextEdit.AlignRight, "a styled cell still aligned as its column")
            var pad = view._cellPadX
            var want0 = Math.ceil(Math.max(fmWidth("Head", view._strong, false), fmWidth("gone cell", Font.Normal, false),
                                           fmWidth("e", Font.Normal, false))) + 1 + 2 * pad
            fm.font.family = view.codeFontFamily
            fm.font.pointSize = view._spanSize
            fm.font.weight = Font.Normal
            fm.font.italic = false
            var code = fm.advanceWidth("**d**")
            var want1 = Math.ceil(Math.max(fmWidth("b", view._strong, true), code, fmWidth("plain", Font.Normal, false))) + 1 + 2 * pad
            same(JSON.stringify(table.size.natural), JSON.stringify([want0, want1]), "its columns as wide as their cells as drawn")
            // ---- a pick across the styles
            var body = bodyOf(styleText), s = shownOf(body), from = s.indexOf(pickedShown)
            body.forceActiveFocus()
            body.select(from, from + pickedShown.length)
            same(JSON.stringify(bubbleOf(styleText).selectedText), JSON.stringify(pickedShown), "the card's text selected, as drawn")
            probe.copyText("kept")
            press("c", "c", 8, 8)
            pause(200)
        },
        function() {
            same(JSON.stringify(probe.clipboardText()), JSON.stringify(pickedShown), "⌘C: what was picked, its marks not")
            same(probe.clipboardFormats().join(","), "text/plain", "as plain text alone")
            bodyOf(styleText).deselect()
            var cell = cellAt(tableText, 1, 0)
            cell.forceActiveFocus()
            cell.selectAll()
            same(bubbleOf(tableText).selectedText, "gone cell", "a cell picked: its text as drawn")
            probe.copyText("kept")
            press("c", "c", 8, 8)
            pause(200)
        },
        function() {
            same(JSON.stringify(probe.clipboardText()), JSON.stringify("gone cell"), "⌘C from a cell: its marks not")
            cellAt(tableText, 1, 0).deselect()
            bringIn(bubbleOf(spillText))
            pause(300)
        },
        function() {
            spillSeen(", Profile Colors")
            // ---- seen, in each built-in profile, in both looks of the profile's
            var list = app.appSettings.profilesList, names = []
            for (var i = 0; i < list.count; i++) if (list.get(i).builtin && list.get(i).text.indexOf("----") !== 0) names.push(list.get(i).text)
            profileNames = names
            say("      built-in profiles: " + names.join(", "))
            check(names.length >= 10, "the built-in profiles")
            profileAt = 0
            bringIn(bubbleOf(seenText))
        },
        // ---- the look Standard, then each profile in both looks of the profile's
        function() { pickLook("crtPlus"); pause(400) },
        function() { bringIn(bubbleOf(seenText)); pause(200) },
        function() { seen(", the Standard look") },
        function() { loadProfile(profileNames[profileAt]); pickLook(lookNow); pause(500) },
        function() { bringIn(bubbleOf(seenText)); pause(200) },
        function() {
            seen(", " + profileNames[profileAt] + ", " + view.look)
            if (lookNow === "profileColors") {
                lookNow = "profileFont"
            } else {
                lookNow = "profileColors"
                profileAt++
            }
            // Again from the profile's load, for the next.
            if (profileAt < profileNames.length) _at -= 3
        },
        function() {
            say("      seen: " + JSON.stringify(seenIn))
            // ---- a terminal's font with no bold face, and a picture of it
            var boldless = seenIn.filter(function(l) { return l.look === "profileFont" && !l.bitmap && l.boldless })[0]
            if (!check(!!boldless, "a built-in profile with a font with no bold face")) return
            say("      no bold face: " + boldless.profile)
            loadProfile(boldless.profile)
            pickLook("profileFont")
            until(function() { return view.look === "profileFont" && view._boldless && !view._bitmap }, "a font with no bold face")
        },
        function() { bringIn(bubbleOf(mineText)); pause(500) },
        function() { picture("nobold"); pause(300) },
        function() { stylesDrawn(", a font with no bold face"); bringIn(bubbleOf(spillText)); pause(300) },
        function() {
            spillSeen(", a font with no bold face")
            // ---- a bitmap font, and a picture of it
            var bitmapProfile = seenIn.filter(function(l) { return l.bitmap })[0]
            if (!check(!!bitmapProfile, "a built-in profile with a bitmap font")) return
            say("      bitmap: " + bitmapProfile.profile)
            loadProfile(bitmapProfile.profile)
            pickLook("profileFont")
            until(function() { return view._bitmap }, "a bitmap font")
        },
        function() { bringIn(bubbleOf(mineText)); pause(500) },
        function() { picture("bitmap"); pause(300) },
        function() { stylesDrawn(", a bitmap font"); bringIn(bubbleOf(spillText)); pause(300) },
        function() {
            spillSeen(", a bitmap font")
            // ---- links: a web one asks for a browser pane, another is no link
            pickLook("profileColors")
            loadProfile("CRT Plus")
            pause(400)
        },
        function() { bringIn(bubbleOf(linkText)); pause(300) },
        function() {
            var body = bodyOf(linkText)
            same(JSON.stringify(shownOf(body)), JSON.stringify(linkShown), "links: their marks not drawn")
            var s = shownOf(body), web = boxOf(body, s.indexOf("the docs") + 2, 1), file = boxOf(body, s.indexOf("a file") + 2, 1)
            same(body.linkAt(web.x + web.w / 2, web.y + web.h / 2), webLink, "a web link: a link")
            same(body.linkAt(file.x + file.w / 2, file.y + file.h / 2), "", "another: no link")
            check(styleOf(body, "a file").indexOf("underline") >= 0, "another: underlined all the same")
        },
        function() {
            var body = bodyOf(linkText), s = shownOf(body), web = boxOf(body, s.indexOf("the docs") + 2, 1)
            var p = body.mapToItem(null, web.x + web.w / 2, web.y + web.h / 2)
            linksAsked = []
            check(app.appSettings.browserOpensLinks, "Settings > Web > Open links in a browser pane, on")
            probe.clickInView(a, p.x, p.y, false, 0, 1)
            until(function() { return linksAsked.length > 0 }, "a click on the web link: a browser pane asked for")
        },
        function() {
            same(JSON.stringify(linksAsked), JSON.stringify([webLink]), "the web link's address, once")
            check(view.terminal.aiRunning, "the tool still running")
        }
    ]
}
