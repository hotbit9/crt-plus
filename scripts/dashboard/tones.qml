// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A code block's colors in a pane's Chat View (RepliesView's CodePart, its
// CodeHighlighter): for a language its fence names, its names in the text's
// color, keywords bold and further from the panel than the text where its
// color leaves room for that (a text near white or black leaves none: bold
// alone then), strings nearer the panel, comments nearer still, each a tone
// of the text's one color, no other hue; with no language, all of it in the
// text's color. A diff's added lines further, its removed ones nearer. Each
// drawn so in two looks, the tones following the text's color from one to
// the other; and in a terminal's font with no bold face (Boring's), keywords
// bold still, as wide as the rest. Two long blocks, one colored, one not: a
// look picked colors the first again in one pass over its lines, how long that
// takes said. In a look of the profile's, a profile whose terminal draws ANSI
// colors in several hues (Cupertino Color, 256 Color VGA) has the tokens in
// those colors, as it draws them, each read at 3:1 at least: keywords blue or
// magenta, types cyan, numbers yellow, strings green, comments its bright
// black; a diff's lines added green, taken away red; one profile to the other
// colors the long block again in one pass. One of one phosphor (Amber, CRT
// Plus) keeps the tones, as does the CRT Plus look with a profile of colors.
// The cards are put into the view as its reads of a transcript put them; its
// AI tool is ai-standin.zsh, sent nothing. Drawn into PICTURES, when set.
// cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "77777777-aaaa-4bbb-8ccc-eeeeeeeeeeee"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    property var view: null

    function named(v, name) { return v ? all(v, function(i) { return i.objectName === name }, true)[0] || null : null }

    // ---- the cards' texts, synthetic
    readonly property string phpCode: "<?php\nfunction feedCache(string $path): array {\n    // read it once\n"
                                      + "    return json_decode(file_get_contents($path), true) ?? [\"none\"];\n}"
    readonly property string phpText: "Here is the fix:\n```php\n" + phpCode + "\n```\nDone."
    readonly property string bareText: "And with no language:\n```\n" + phpCode + "\n```\nSame code."
    readonly property string diffText: "The change:\n```diff\n-$old = 1;\n+$new = 2;\n```"
    // A keyword, a type, a comment, a number and a string, for the
    // terminal's colors.
    readonly property string paletteText: "In color:\n```php\nfunction load(Feed $feed) {\n    // keep it short\n"
                                          + "    return 42 ?? \"none\";\n}\n```"

    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function bubbleOf(text) {
        return all(view, function(i) { return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer") && i.visible && i.text === text }, true)[0] || null
    }
    function partOf(text) { return named(bubbleOf(text), "repliesCode") }
    function codeOf(text) { return named(bubbleOf(text), "repliesCodeText") }
    /// Its CodeHighlighter: an object, not an item, among its resources.
    function tonesOf(text) {
        var p = partOf(text)
        if (!p) return null
        for (var i = 0; i < p.resources.length; i++)
            if (p.resources[i].objectName === "repliesCodeTones") return p.resources[i]
        return null
    }
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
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
        var path = pictures + "/tones-" + name + ".png"
        windowRoot().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    function rgb(c) { return [Math.round(c.r * 255), Math.round(c.g * 255), Math.round(c.b * 255)] }
    function apart(x, y) { return Math.max(Math.abs(x[0] - y[0]), Math.abs(x[1] - y[1]), Math.abs(x[2] - y[2])) }
    /// How far `x` is from `y`, all three channels: a tone of one hue can be
    /// as far in its brightest channel and nearer in the others.
    function far(x, y) { return Math.abs(x[0] - y[0]) + Math.abs(x[1] - y[1]) + Math.abs(x[2] - y[2]) }
    function mixed(x, y, k) { return [0, 1, 2].map(function(n) { return Math.round(x[n] + (y[n] - x[n]) * k) }) }

    /// Each pixel over `word` in `code`'s text, as drawn, to `each`.
    function overWord(code, bytes, word, each) {
        var p = code.text.indexOf(word)
        if (p < 0) return false
        var r0 = code.positionToRectangle(p), r1 = code.positionToRectangle(p + word.length)
        var dpr = Math.round(Math.sqrt(bytes.length / 4 / (code.width * code.height)))
        var w = Math.round(code.width * dpr)
        for (var y = Math.floor(r0.y * dpr); y < Math.floor((r0.y + r0.height) * dpr); y++)
            for (var x = Math.floor(r0.x * dpr); x < Math.floor(r1.x * dpr); x++) {
                var i = (y * w + x) * 4
                each([bytes[i + 2], bytes[i + 1], bytes[i]])
            }
        return true
    }
    /// The ink of `word` in `code`'s text as drawn on `back`: of the pixels
    /// over it, the one furthest from the panel, a glyph's core.
    function inkOf(code, bytes, back, word) {
        var best = null
        overWord(code, bytes, word, function(c) { if (!best || far(c, back) > far(best, back)) best = c })
        return best
    }
    /// How many pixels over `word` are at least half as far from `back` as
    /// its core: its strokes' area, whatever its tone, a bold word's larger.
    function strokesOf(code, bytes, back, word) {
        var core = inkOf(code, bytes, back, word), n = 0
        if (!core) return 0
        overWord(code, bytes, word, function(c) { if (far(c, back) * 2 >= far(core, back)) n++ })
        return n
    }
    /// `text`'s card in sight, its code block's pixels as drawn.
    function pixelsOfCode(text) {
        bringIn(bubbleOf(text))
        return new Uint8Array(probe.pixelsOf(laidOut(codeOf(text))))
    }

    /// The checks of a look: each block drawn in its tones, or in none.
    function toned(at) {
        var code = codeOf(phpText), part = partOf(phpText), tones = tonesOf(phpText)
        if (!code || !part) return check(false, "the php block" + at)
        check(!!tones && tones.active, "php: its CodeHighlighter at work" + at)
        var back = rgb(part.color), text = rgb(part.textColor)
        // As CodeHighlighter: away from the panel, white on a dark one (its
        // lightness, HSL's, under a half), black on a light one.
        var toward = (Math.max.apply(null, back) + Math.min.apply(null, back)) / 2 / 255 < 0.5 ? [255, 255, 255] : [0, 0, 0]
        var bytes = pixelsOfCode(phpText)
        var plain = inkOf(code, bytes, back, "feedCache"), keyword = inkOf(code, bytes, back, "function"),
            ret = inkOf(code, bytes, back, "return"), comment = inkOf(code, bytes, back, "read it once"),
            variable = inkOf(code, bytes, back, "$path"), string = inkOf(code, bytes, back, "\"none\"")
        say("      " + at.substring(2) + ": text " + text + " on " + back + "; drawn: plain " + plain + ", keyword " + keyword
            + ", return " + ret + ", $path " + variable + ", string " + string + ", comment " + comment)
        check(apart(plain, text) <= 24, "a name in the text's color: " + plain + " / " + text + at)
        // The keywords' tone, a third of the way from the text to white or
        // black: as far from the text as that leaves room for.
        var room = far(mixed(text, toward, 0.35), back) - far(text, back)
        if (room >= 30)
            check(far(keyword, back) >= far(plain, back) + 30, "a keyword further from the panel than the text: "
                  + far(keyword, back) + " / " + far(plain, back) + at)
        else
            say("      the text " + room + " from as far as it goes: keywords bold alone" + at)
        check(apart(keyword, mixed(text, toward, 0.35)) <= 24 && apart(ret, keyword) <= 24,
              "keywords in the text's tone a third of the way to " + toward + ": " + keyword + ", " + ret + " / " + mixed(text, toward, 0.35) + at)
        check(apart(variable, mixed(text, toward, 0.35)) <= 24, "a variable as far: " + variable + at)
        // A quarter of the way: at least a sixth nearer, whatever the text's distance from the panel.
        check(far(string, back) <= far(plain, back) * 0.85, "a string nearer the panel: " + far(string, back) + " / " + far(plain, back) + at)
        check(apart(string, mixed(text, back, 0.25)) <= 24, "a string in the text's tone a quarter of the way to the panel: "
              + string + " / " + mixed(text, back, 0.25) + at)
        check(far(comment, back) + 60 <= far(plain, back), "a comment nearer the panel: " + far(comment, back) + " / " + far(plain, back) + at)
        check(apart(comment, mixed(text, back, 0.45)) <= 24, "a comment in the text's tone near half way to the panel: "
              + comment + " / " + mixed(text, back, 0.45) + at)

        // Once the block in color is in, the tones there too: a type's name
        // in the text's color, a number as far as a keyword, as before the
        // terminal's colors (and after them, its blocks colored again).
        var inColor = codeOf(paletteText)
        if (inColor) {
            var colorBytes = pixelsOfCode(paletteText), colorBack = rgb(partOf(paletteText).color)
            var type = inkOf(inColor, colorBytes, colorBack, "Feed"), number = inkOf(inColor, colorBytes, colorBack, "42")
            check(apart(type, text) <= 24, "a type's name in the text's color: " + type + " / " + text + at)
            check(apart(number, mixed(text, toward, 0.35)) <= 24, "a number in the keywords' tone: " + number + " / "
                  + mixed(text, toward, 0.35) + at)
        }

        var bare = codeOf(bareText), bareTones = tonesOf(bareText)
        if (!bare) return check(false, "the block with no language" + at)
        check(!bareTones || !bareTones.active, "no language: no CodeHighlighter at work" + at)
        var bareBytes = pixelsOfCode(bareText), bareBack = rgb(partOf(bareText).color)
        var bk = inkOf(bare, bareBytes, bareBack, "function"), bp = inkOf(bare, bareBytes, bareBack, "feedCache"),
            bc = inkOf(bare, bareBytes, bareBack, "read it once")
        check([bk, bp, bc].every(function(c) { return apart(c, text) <= 24 }), "no language: all of it in the text's color: "
              + bk + ", " + bp + ", " + bc + " / " + text + at)
        // Bold, the same word's strokes against those of the block with no
        // language, in the same font: a keyword's wider, a name's as they are.
        var boldK = strokesOf(code, bytes, back, "function"), bareK = strokesOf(bare, bareBytes, bareBack, "function"),
            boldP = strokesOf(code, bytes, back, "feedCache"), bareP = strokesOf(bare, bareBytes, bareBack, "feedCache")
        check(boldK >= bareK * 1.15, "a keyword bold: its strokes " + boldK + " px / " + bareK + " px with no language" + at)
        check(Math.abs(boldP - bareP) <= bareP * 0.08, "a name as it is: its strokes " + boldP + " px / " + bareP + " px with no language" + at)

        var diff = codeOf(diffText)
        if (!diff) return check(false, "the diff" + at)
        var diffBytes = pixelsOfCode(diffText)
        var added = inkOf(diff, diffBytes, back, "new"), removed = inkOf(diff, diffBytes, back, "old")
        check(far(added, back) > far(removed, back) + 60, "a diff: lines added further from the panel than those removed: "
              + added + " / " + removed + at)
        return [keyword, text]
    }

    /// Loads the built-in profile `name` into the pane's tab.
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
    function hueOf(c) {
        var r = c[0] / 255, g = c[1] / 255, b = c[2] / 255, top = Math.max(r, g, b), d = top - Math.min(r, g, b)
        if (d === 0) return -1
        var h = top === r ? ((g - b) / d) % 6 : top === g ? (b - r) / d + 2 : (r - g) / d + 4
        return (h * 60 + 360) % 360
    }
    function hueApart(x, y) { var d = Math.abs(x - y) % 360; return Math.min(d, 360 - d) }
    function contrastOf(x, y) {
        function lum(c) {
            return [0.2126, 0.7152, 0.0722].reduce(function(sum, k, n) {
                var v = c[n] / 255
                return sum + k * (v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4))
            }, 0)
        }
        var a = lum(x), b = lum(y)
        return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05)
    }
    /// The checks of a profile whose terminal draws ANSI colors in several
    /// hues, in a look of the profile's: the tokens in them.
    function inColor(name) {
        var tones = tonesOf(paletteText), code = codeOf(paletteText), part = partOf(paletteText)
        if (!tones || !code || !part) return check(false, name + ": the block in color")
        var palette = (tones.palette || []).map(rgb)
        if (!check(palette.length === 9, name + ": the terminal's colors, of several hues: " + palette.length)) return
        var back = rgb(part.color)
        var bytes = pixelsOfCode(paletteText)
        var ink = { keyword: inkOf(code, bytes, back, "function"), type: inkOf(code, bytes, back, "Feed"),
                    comment: inkOf(code, bytes, back, "keep it short"), number: inkOf(code, bytes, back, "42"),
                    string: inkOf(code, bytes, back, "\"none\"") }
        say("      " + name + ": on " + back + ", the terminal's blue " + palette[4] + ", magenta " + palette[5] + ", green "
            + palette[2] + ", yellow " + palette[3] + ", cyan " + palette[6] + ", bright black " + palette[8] + "; drawn: "
            + Object.keys(ink).map(function(k) { return k + " " + ink[k] + " (" + contrastOf(ink[k], back).toFixed(2) + ":1)" }).join(", "))
        var near = function(what, c, of) {
            return of.some(function(n) { return hueApart(hueOf(c), hueOf(palette[n])) <= 20 })
        }
        check(near("keyword", ink.keyword, [4, 5]), name + ": a keyword in the terminal's blue or magenta: " + hueOf(ink.keyword).toFixed(0)
              + " / " + hueOf(palette[4]).toFixed(0) + ", " + hueOf(palette[5]).toFixed(0))
        check(near("type", ink.type, [6]), name + ": a type in its cyan: " + hueOf(ink.type).toFixed(0) + " / " + hueOf(palette[6]).toFixed(0))
        check(near("number", ink.number, [3]), name + ": a number in its yellow: " + hueOf(ink.number).toFixed(0) + " / " + hueOf(palette[3]).toFixed(0))
        check(near("string", ink.string, [2]), name + ": a string in its green: " + hueOf(ink.string).toFixed(0) + " / " + hueOf(palette[2]).toFixed(0))
        check(apart(ink.comment, ink.keyword) > 40 && apart(ink.comment, ink.string) > 40 && apart(ink.comment, ink.number) > 40,
              name + ": a comment apart from them: " + ink.comment)
        check(hueApart(hueOf(ink.keyword), hueOf(ink.string)) >= 40 && hueApart(hueOf(ink.keyword), hueOf(ink.number)) >= 40
              && hueApart(hueOf(ink.string), hueOf(ink.number)) >= 40, name + ": keyword, string and number of other hues")
        Object.keys(ink).forEach(function(k) {
            check(contrastOf(ink[k], back) >= 2.9, name + ": " + k + " read at 3:1: " + contrastOf(ink[k], back).toFixed(2))
        })
        var diff = codeOf(diffText), diffBytes = pixelsOfCode(diffText), diffBack = rgb(partOf(diffText).color)
        var added = inkOf(diff, diffBytes, diffBack, "new"), removed = inkOf(diff, diffBytes, diffBack, "old")
        check(hueApart(hueOf(added), hueOf(palette[2])) <= 20 && hueApart(hueOf(removed), hueOf(palette[1])) <= 20,
              name + ": a diff's lines added green, taken away red: " + added + " / " + removed)
    }
    /// The profile `name` loaded, its terminal's colors `colored` or not,
    /// the blocks colored again.
    function loadAndWait(name, colored) {
        recolors = 0
        lookPicked = Date.now()
        loadProfile(name)
        until(function() {
            var tones = tonesOf(paletteText)
            return !!tones && ((tones.palette || []).length === 9) === colored && view._profile.chromaColor !== undefined && recolors > 0
        }, name + " loaded, the blocks colored again")
    }
    property var crtPlusTones: null
    // The long php block's passes over its lines since a look was picked.
    property int recolors: 0
    property real lookPicked: 0
    property real recolored: 0
    function countRecolor() { recolors++; recolored = Date.now() }
    function longTones() { return tonesOf("Long:\n```php\n" + longCode(2000) + "\n```") }
    /// `look` picked with the long blocks in the view: how long that takes,
    /// and how long until the php block is colored again.
    function pickTimed(look) {
        recolors = 0
        lookPicked = Date.now()
        pickLook(look)
        say("      " + look + " picked with the long blocks in the view: " + (Date.now() - lookPicked) + " ms")
        until(function() { return recolors > 0 }, "the long php block colored again")
    }
    /// One pass for the look just picked, any other in the 300 ms since counted too.
    function oncePerLook(look) {
        check(recolors === 1, "one pass over the long block's lines for " + look + ": " + recolors
              + ", colored again " + (recolored - lookPicked) + " ms after it was picked")
    }
    /// A block of `lines` lines, of PHP.
    function longCode(lines) {
        var out = []
        for (var i = 0; i < lines; i++) out.push("    $value" + i + " = feedCache('/var/cache/" + i + ".json') ?? [];  // line " + i)
        return out.join("\n")
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 60000 0\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            pickLook("crtPlus")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            put(1000, -1, true, "Fix it?")
            put(1000, 1001, false, phpText)
            put(2000, -1, true, "Plain?")
            put(2000, 2001, false, bareText)
            put(3000, -1, true, "A diff?")
            put(3000, 3001, false, diffText)
            until(function() { return !!codeOf(phpText) && !!codeOf(bareText) && !!codeOf(diffText) }, "the cards in the view")
        },
        function() { bringIn(bubbleOf(phpText)); pause(300) },
        function() { picture("crtplus"); pause(300) },
        function() { crtPlusTones = toned(", CRT Plus look") },
        function() {
            pickLook("profileColors")
            until(function() { return view.look === "profileColors" }, "Profile Colors")
        },
        function() { bringIn(bubbleOf(phpText)); pause(300) },
        function() { picture("profile"); pause(300) },
        function() {
            var now = toned(", Profile Colors")
            if (crtPlusTones && now && apart(crtPlusTones[1], now[1]) > 24)
                check(apart(crtPlusTones[0], now[0]) > 24, "the keywords' tone following the text's color from one look to the other: "
                      + crtPlusTones[0] + " to " + now[0])
            else
                say("      the text's color the same in both looks: " + (crtPlusTones ? crtPlusTones[1] : "?") + " / " + (now ? now[1] : "?"))
            pickLook("crtPlus")
            until(function() { return view.look === "crtPlus" }, "back to CRT Plus")
        },
        function() {
            // ---- a long block, 2,000 lines, colored and not
            var code = longCode(2000)
            put(9000, -1, true, "Long, no language?")
            put(9000, 9001, false, "Long:\n```\n" + code + "\n```")
            put(9100, -1, true, "Long, php?")
            put(9100, 9101, false, "Long:\n```php\n" + code + "\n```")
            until(function() { return !!codeOf("Long:\n```\n" + code + "\n```") && !!codeOf("Long:\n```php\n" + code + "\n```") }, "the long blocks in the view")
        },
        function() {
            var code = longCode(2000), tones = tonesOf("Long:\n```php\n" + code + "\n```"), bare = tonesOf("Long:\n```\n" + code + "\n```")
            check(!!tones && tones.active, "the long php block colored")
            check(!bare || !bare.active, "the long block with no language not")
            if (!tones) return
            // A look sets the text's color and the back's, the back's twice
            // on its way: the blocks colored again once for all of them
            // (CodeHighlighter's recolored()).
            tones.recolored.connect(countRecolor)
            pickTimed("profileColors")
        },
        function() { pause(300) },
        function() { oncePerLook("Profile Colors"); pickTimed("crtPlus") },
        function() { pause(300) },
        function() {
            oncePerLook("CRT Plus")
            // ---- the terminal's colors, in the look Profile Colors
            put(9200, -1, true, "In color?")
            put(9200, 9201, false, paletteText)
            until(function() { return !!codeOf(paletteText) }, "the block in color in the view")
        },
        function() {
            pickTimed("profileColors")
        },
        function() { pause(300) },
        function() { loadAndWait("Cupertino Color", true) },
        function() { pause(300) },
        function() {
            picture("cupertino")
            inColor("Cupertino Color")
            loadAndWait("256 Color VGA", true)
        },
        function() { pause(300) },
        function() {
            oncePerLook("256 Color VGA")
            picture("vga")
            inColor("256 Color VGA")
            // ---- one phosphor: the tones
            loadAndWait("Amber", false)
        },
        function() { pause(300) },
        function() {
            same((tonesOf(paletteText).palette || []).length, 0, "Amber: no colors of the terminal's")
            toned(", Amber")
            recolors = 0
            loadProfile("CRT Plus")
            until(function() { return view._profile.fontColor !== undefined && rgb(partOf(phpText).textColor)[1] > rgb(partOf(phpText).textColor)[0] + 40 },
                  "CRT Plus loaded")
        },
        function() { pause(300) },
        function() {
            same((tonesOf(paletteText).palette || []).length, 0, "CRT Plus: no colors of the terminal's")
            toned(", the profile CRT Plus")
            loadAndWait("Cupertino Color", true)
        },
        function() { pause(300) },
        function() {
            // ---- the look Standard with a profile of colors: the tones
            pickTimed("crtPlus")
        },
        function() { pause(300) },
        function() {
            same((tonesOf(paletteText).palette || []).length, 0, "the look Standard: no colors of the terminal's")
            toned(", CRT Plus look over Cupertino Color")
            longTones().recolored.disconnect(countRecolor)
            check(ai.terminal.aiRunning, "the tool still running")
            // ---- the terminal's font, Boring's, one the app has with no
            // bold face: keywords bold still, as wide
            pickLook("profileFont")
            loadProfile("Boring")
            until(function() { return view.look === "profileFont" && ai.terminal.textFamily.indexOf("JetBrains") === 0
                                      && view.codeFontFamily === ai.terminal.textFamily }, "Profile Colors and Font, Boring loaded")
        },
        function() { bringIn(bubbleOf(phpText)); pause(500) },
        function() {
            picture("profile-font")
            say("      the terminal's font: " + ai.terminal.textFamily + (ai.terminal.textIsBitmap ? ", a bitmap" : "")
                + (ai.terminal.textHasBold ? ", a bold face" : ", no bold face"))
            check(!ai.terminal.textIsBitmap && !ai.terminal.textHasBold, "Boring: a vector font with no bold face")
            // Its colors are the terminal's (Boring's): the strokes alone,
            // as toned() reads them.
            var code = codeOf(phpText), bytes = pixelsOfCode(phpText), back = rgb(partOf(phpText).color)
            var bare = codeOf(bareText), bareBytes = pixelsOfCode(bareText), bareBack = rgb(partOf(bareText).color)
            var boldK = strokesOf(code, bytes, back, "function"), bareK = strokesOf(bare, bareBytes, bareBack, "function")
            check(boldK >= bareK * 1.15, "Boring: a keyword bold: its strokes " + boldK + " px / " + bareK + " px with no language")
            var fm = Qt.createQmlObject("import QtQuick; FontMetrics {}", t)
            fm.font = codeOf(phpText).font
            var regular = fm.advanceWidth("function")
            fm.font.weight = Font.Bold
            same(fm.advanceWidth("function"), regular, "Boring: its keywords as wide as the rest")
            fm.destroy()
            // Each letter where it is in the block with no language, none bold.
            var most = 0
            for (var i = 0; i < phpCode.length; i++)
                most = Math.max(most, Math.abs(code.positionToRectangle(i).x - bare.positionToRectangle(i).x))
            check(most <= 0.5, "Boring: its columns as with no language: " + most.toFixed(2) + " px apart at most")
        }
    ]
}
