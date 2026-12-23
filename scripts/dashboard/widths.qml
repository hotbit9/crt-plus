// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// How wide a card of a pane's Chat View is, for what it says, in a
// wide pane (a feed over 1700 px), a very wide one (over 2560 px), one where
// 80% of the feed is less than 75 characters, and a narrow one. In the wide
// ones the view reads as one column (readingColumn), 80% of the feed, its
// lines as long as that makes them, past 120 characters: a short reply hugs
// its text; every one whose text wraps is the column's width, all ending
// where the others do; a code block's line, a table's row and a long link
// hug their text within the column, or are their length past it, up to
// 92% of the feed, wrapping nowhere when they fit that; a list of short
// lines hugs its longest; a prompt of the person's is as wide as a reply of
// the same text, on the right, all starting where the others do. A reply
// whose text grows as it is read again only ever widens, to the column.
// Where 80% of the feed is less than about 75 characters (readableWidth), the
// column is those 75, and a code block's line past it goes on to 92% of the
// feed. In the narrow pane, every card is at most 92% of it, one that wraps
// that wide. A selected reply's tools stand beside it, within the view, in
// the wide ones. The cards are put into the view as its reads of a transcript
// put them; its AI tool is ai-standin.zsh, which nothing is sent to. In each
// of the three looks, the very wide pane is drawn into PICTURES, when set,
// from its top, its middle, its end and its table. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "77777777-8888-4aaa-8bbb-dddddddddddd"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    property var view: null
    property string lookWas: ""
    property int feedWas: 0

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }

    // ---- the cards' texts, synthetic
    readonly property var vocabulary: ["the", "pane", "keeps", "its", "session", "while", "a", "reply", "is", "read",
                                       "again", "and", "every", "card", "shows", "what", "was", "said", "about", "code"]
    function words(n, seed) {
        var out = []
        for (var i = 0; i < n; i++) out.push(vocabulary[(i * 7 + (seed || 0) * 3 + Math.floor(i / 5)) % vocabulary.length])
        return out.join(" ")
    }
    function paragraphs(count, each) {
        var out = []
        for (var i = 0; i < count; i++) out.push(words(each, i) + ".")
        return out.join("\n\n")
    }
    readonly property string shortText: "Done."
    readonly property string mediumText: words(90, 1) + "."
    readonly property string longText: paragraphs(5, 100)
    readonly property string veryLongText: paragraphs(20, 150)
    readonly property string codeLine: "    const widthOfTheLongestLine = cards.map(card => card.body.implicitWidth).reduce((a, b) => Math.max(a, b), 0) + 2 * view._textInset"
    readonly property string codeText: "The change:\n```js\nfunction widest(cards) {\n" + codeLine + "\n    return widthOfTheLongestLine\n}\n```\nThat is all."
    readonly property string tableText: "| Name | Where it is read | What it is | Notes |\n|---|---|---|---|\n"
                                        + "| readableWidth | RepliesView.qml | about 75 characters of the font at its size | the least a card that wraps keeps to, in a pane wide enough |\n"
                                        + "| readingColumn | RepliesView.qml | 80% of the feed, no narrower than readableWidth | the width of a card that wraps, whatever the pane |\n"
                                        + "| widest | the Bubble | 92% of the feed | so that each side keeps its gutter |"
    readonly property string linkText: "See:\nhttps://example.com/a/very/long/path/that/does/not/break/anywhere/at/all/because/it/has/no/spaces/in/it/whatsoever/index.html"
    function listText() {
        var out = []
        for (var i = 1; i <= 20; i++) out.push("- item " + i + ": " + words(8, i))
        return out.join("\n")
    }
    // Each case a reply of the tool's; long and code also a prompt of the person's.
    readonly property var cases: [
        { name: "short", text: shortText }, { name: "medium", text: mediumText }, { name: "long", text: longText },
        { name: "very long", text: veryLongText }, { name: "code", text: codeText }, { name: "table", text: tableText },
        { name: "link", text: linkText }, { name: "list", text: listText() }
    ]
    readonly property var prompts: [ { name: "long prompt", text: "You: " + longText }, { name: "code prompt", text: "You: " + codeText },
                                     { name: "medium prompt", text: "You: " + mediumText } ]
    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "" })
    }
    function bubbleOf(text) {
        return all(view, function(i) { return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer") && i.visible && i.text === text }, true)[0] || null
    }
    function cardOf(text) { var b = bubbleOf(text); return b ? named(b, "repliesCard") : null }
    function bodyOf(text) { var b = bubbleOf(text); return b ? named(b, "repliesBody") : null }
    function linesOf(text) { return text.split("\n").length }
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    function near(a, b, what) { return check(Math.abs(a - b) <= 0.5, what + (Math.abs(a - b) <= 0.5 ? "" : ": " + a + " / " + b)) }
    /// How many characters of prose a line of a card `width` wide holds.
    function charactersIn(width) {
        var each = (view._widthOfCharacters(1000) - 2 * view._textInset) / 1000
        return (width - 2 * view._textInset) / each
    }
    /// `text`'s card's lines, each whole: its text's and its code blocks'
    /// (CodePart), none of which scrolls.
    function unwrapped(text) {
        var b = bubbleOf(text)
        var lines = all(b, function(i) { return (i.objectName === "repliesBody" || i.objectName === "repliesCodeText") && i.visible }, false)
        var codes = all(b, function(i) { return i.objectName === "repliesCode" && i.visible }, false)
        return lines.length > 0 && lines.every(function(x) { return x.lineCount === linesOf(x.text) })
               && codes.every(function(x) { return !x.scrolls })
    }
    /// A card of a text that should not wrap: hugging it within the column,
    /// or as wide as its longest such line past it, up to the widest; that
    /// line whole where it fits.
    function rigidCard(text, name, room, widest, at) {
        var b = bubbleOf(text), c = cardOf(text), wants = b._rigid + 2 * view._textInset
        if (c.needs <= room) near(c.width, c.needs, name + ": hugs its text, within the column" + at)
        else near(c.width, Math.min(widest, Math.max(room, wants)), name + ": its longest line past the column, within the widest" + at)
        if (wants <= widest) check(unwrapped(text), name + ": no line of it wrapped" + at)
        return c.width
    }

    /// Every case in a wide pane, its feed at least `least` wide, as the rule has it.
    function wide(least, at) {
        var b = bubbleOf(shortText), room = b.room, widest = b.widest, feed = b.width
        check(feed >= least, "a feed at least " + least + " px wide" + at + ": " + Math.round(feed))
        near(room, feed * 0.8, "the column: 80% of the feed" + at)
        check(charactersIn(room) > 125, "past 120 characters" + at + ": " + Math.round(charactersIn(room)))
        near(widest, feed * 0.92, "the widest card 92% of the feed" + at)
        var c = cardOf(shortText)
        check(Math.abs(c.width - c.needs) <= 0.5 && c.width < room - 40, "short: hugs its text" + at + ": " + Math.round(c.width))
        // Every reply that wraps, the column's width, ending where the others do.
        var wraps = ["medium", "long", "very long"], edges = []
        for (var i = 0; i < wraps.length; i++) {
            var k = cases.filter(function(x) { return x.name === wraps[i] })[0]
            c = cardOf(k.text)
            check(c.needs > room && bodyOf(k.text).lineCount > linesOf(k.text), wraps[i] + ": wraps" + at)
            near(c.width, room, wraps[i] + ": the column's width" + at)
            edges.push(Math.round(c.mapToItem(view, c.width, 0).x * 2) / 2)
        }
        same(edges.filter(function(e) { return e === edges[0] }).length, edges.length, "they all end at one edge" + at + ": " + edges.join(" "))
        var body = bodyOf(veryLongText)
        check(body.contentWidth > body.width * 0.9 && body.contentWidth <= body.width + 0.5, "a long one's lines as long as the column holds" + at
              + ": " + Math.round(body.contentWidth) + " of " + Math.round(body.width))
        // Lines that should not wrap: the column, or past it to their length, up to the widest.
        var rigid = [{ name: "code", text: codeText }, { name: "link", text: linkText }]
        for (i = 0; i < rigid.length; i++) rigidCard(rigid[i].text, rigid[i].name, room, widest, at)
        // A table, a grid: the card hugging it within the column, no cell wrapped.
        c = cardOf(tableText)
        var grid = named(bubbleOf(tableText), "repliesTable")
        check(grid && !grid.fit.scrolls && c.needs <= room, "table: a grid, within the column" + at + ": " + Math.round(c.needs))
        near(c.width, c.needs, "table: hugs its grid" + at)
        var cells = all(grid, function(x) { return x.objectName === "repliesCell" })
        same(cells.length + " " + cells.filter(function(x) { return x.lineCount === 1 }).length, "16 16", "table: no cell wrapped" + at)
        c = cardOf(listText())
        check(Math.abs(c.width - c.needs) <= 0.5 && c.width < room, "list: hugs its longest line" + at + ": " + Math.round(c.width))
        same(bodyOf(listText()).lineCount, 20, "list: a line each" + at)
        // The person's mirrored: on the right, as wide as the reply of the same
        // text, those that wrap all starting where the others do.
        for (i = 0; i < prompts.length; i++) {
            var p = cardOf(prompts[i].text), r = cardOf(prompts[i].text.substring(5)), pb = bubbleOf(prompts[i].text)
            check(Math.abs(p.width - r.width) < 30, prompts[i].name + ": as wide as the reply of its text" + at + ": "
                  + Math.round(p.width) + " / " + Math.round(r.width))
            near(p.mapToItem(pb, p.width, 0).x, pb.width, prompts[i].name + ": on the right" + at)
        }
        near(cardOf(prompts[0].text).width, room, "long prompt: the column's width" + at)
        p = cardOf(prompts[2].text)
        near(p.width, room, "a second long prompt: the column's width" + at)
        near(p.mapToItem(view, 0, 0).x, cardOf(prompts[0].text).mapToItem(view, 0, 0).x, "both starting at one edge" + at)
    }
    /// A selected reply that wraps: its tools beside it, within the view.
    function toolsBeside(at) {
        var b = bubbleOf(longText)
        view.selectCard(b)
        var tools = named(b, "repliesCardTools"), c = cardOf(longText)
        var right = tools.mapToItem(view, tools.width, 0).x
        check(tools.visible && tools.outside && tools.mapToItem(view, 0, 0).x >= c.mapToItem(view, c.width, 0).x
              && right <= view.width - 10, "a selected reply's tools beside it, within the view" + at + ": to "
              + Math.round(right) + " of " + view.width)
        view.selectCard(null)
    }
    /// Where 80% of the feed is less than 75 characters: the column those
    /// 75, a code block's line past it to 92% of the feed.
    function between(at) {
        var b = bubbleOf(shortText), feed = b.width, room = b.room
        check(feed * 0.8 < view.readableWidth && feed * 0.92 > view.readableWidth, "80% of the feed under 75 characters, 92% over" + at
              + ": " + Math.round(feed))
        near(room, view.readableWidth, "the column: 75 characters" + at)
        near(cardOf(longText).width, room, "long: the column's width" + at)
        check(rigidCard(codeText, "code", room, b.widest, at) > room + 20, "code: past the column" + at)
    }
    function narrow(at) {
        var b = bubbleOf(shortText), most = b.width * 0.92
        check(most < view.readableWidth, "a pane narrower than the readable measure" + at + ": " + Math.round(b.width))
        var all = cases.concat(prompts), fits = true
        for (var i = 0; i < all.length; i++) fits = fits && cardOf(all[i].text).width <= most + 0.5
        check(fits, "every card at most 92% of it" + at)
        var names = ["medium", "long", "very long", "code", "table", "link"]
        for (i = 0; i < names.length; i++) {
            var k = cases.filter(function(x) { return x.name === names[i] })[0]
            near(cardOf(k.text).width, most, names[i] + ": 92% of it" + at)
        }
        var grid = named(bubbleOf(tableText), "repliesTable"), text = cardOf(tableText).width - 2 * view._textInset
        check(grid && grid.width <= text + 0.5, "table: its grid within the card" + at + ": " + (grid ? Math.round(grid.width) : "none")
              + " of " + Math.round(text))
        var c = cardOf(shortText)
        check(Math.abs(c.width - c.needs) <= 0.5 && c.width < most - 40, "short: hugs its text" + at)
    }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/widths-" + name + ".png"
        view.grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    /// The wide pane in `look` checked, and drawn from its top, its middle and its end.
    function inLook(look, what) {
        return [
            function() { pickLook(look); pause(300) },
            function() { wide(2560, what); view.feed.contentY = 0; pause(300) },
            function() { picture(look + "-1"); pause(300) },
            function() { view.feed.contentY = (view.feed.contentHeight - view.feed.height) / 2; pause(300) },
            function() { picture(look + "-2"); pause(300) },
            function() { view.scrollToEnd(false); pause(300) },
            // A picture is taken of the next frame: the view moved only after.
            function() { picture(look + "-3"); pause(300) },
            function() { view.feed.contentY = Math.max(0, laidOut(cardOf(tableText)).mapToItem(view.feed.contentItem, 0, 0).y - 20); pause(300) },
            function() { picture(look + "-table"); pause(300) }
        ]
    }
    readonly property var looks: ["crtPlus", "profileColors", "profileFont"]
    function pickLook(look) { a.paneActions.repliesLookActions[looks.indexOf(look)].trigger() }

    steps: [
        function() { a = app.windows[0]; a.width = 2640; a.height = 1000; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 300\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            lookWas = app.appSettings.repliesLook
            pickLook("profileColors")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            for (var i = 0; i < cases.length; i++) put(1000 * (i + 1), 1000 * (i + 1) + 1, false, cases[i].text)
            for (i = 0; i < prompts.length; i++) put(20000 + 1000 * i, -1, true, prompts[i].text)
            until(function() { return !!bubbleOf(listText()) && !!bubbleOf(prompts[1].text) }, "the cards")
        },
        function() { pause(300) }
    ].concat(inLook("profileColors", ", a very wide pane, Profile Colors"), inLook("crtPlus", ", the Standard look"),
             inLook("profileFont", ", the terminal's font"), [
        function() {
            pickLook("profileColors")
            // ---- a reply read again as it is written: it only widens
            var at = 40000, text = "", widths = []
            for (var n = 20; n <= 1500; n += 40) {
                text = words(n, 5)
                put(at, at + 1, false, text)
                widths.push(cardOf(text).width)
            }
            var grows = true
            for (var i = 1; i < widths.length; i++) grows = grows && widths[i] >= widths[i - 1]
            check(grows, "a growing reply never narrower: " + widths.map(Math.round).join(" "))
            near(widths[widths.length - 1], bubbleOf(shortText).room, "and the column's width at its end")
            // ---- a wide pane, not as wide
            a.width = 1800
            until(function() { var b = bubbleOf(shortText); return !!b && b.width >= 1700 && b.width < 1800 }, "a wide pane")
        },
        function() { pause(300) },
        function() {
            wide(1700, ", a wide pane")
            toolsBeside(", a wide pane")
            // ---- 80% of the feed under 75 characters
            var b = bubbleOf(shortText)
            t.feedWas = Math.round(view.readableWidth / 0.86)
            a.width += t.feedWas - b.width
            until(function() { var b = bubbleOf(shortText); return !!b && Math.abs(b.width - t.feedWas) <= 1 }, "a pane of a feed of " + t.feedWas)
        },
        function() { pause(300) },
        function() {
            between(", a feed of " + t.feedWas)
            // ---- a narrow pane
            a.width = 480
            until(function() { var b = bubbleOf(shortText); return !!b && b.width * 0.92 < view.readableWidth }, "a narrow pane")
        },
        function() { pause(300) },
        function() {
            narrow(", a narrow pane")
            a.width = 2640
            until(function() { var b = bubbleOf(shortText); return !!b && b.width >= 2560 }, "the very wide pane again")
        },
        function() { pause(300) },
        function() {
            wide(2560, ", very wide again")
            toolsBeside(", very wide again")
            app.appSettings.repliesLook = lookWas
        }
    ])
}
