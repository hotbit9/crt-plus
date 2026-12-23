// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's Chat View: its header's glyph, dimmed with a tooltip that
// says why in a shell's pane, and in a Gemini CLI's ("Raw only"), where a
// click turns nothing on; in an AI tool's (ai-standin.zsh), a click shows the
// view over the terminal, which takes no keys meanwhile, the prompt box with
// the keyboard, and nothing of a turn yet. A prompt typed there and sent with
// Return reaches the tool; the view shows it, then what the tool says on its
// way as Now while it works, then its answer, Now gone; turns after it come
// below. Scrolled up, "Jump to latest" shows, a turn that comes keeps where the
// person is, and a click on it goes back to the newest, as a prompt sent from
// the box does. With Reduce Motion
// the view comes and goes, and Jump to latest goes down, at once; without it,
// the view fades in. Turned off, the terminal is as it was: the same one, in
// the same place, its session the same and still running, all the tool drew
// in it, and the keys again. Pane > Chat View does the same for the
// focused pane, and is off for a shell's; so does ⌃⌘R, from the prompt box or
// the terminal, typing nothing into either, and nothing in a pane it is off
// for. The prompt box lines up with the replies: its edges with their cards',
// its text with theirs, its text, "Return sends" and Send on one baseline,
// Send as far from its top as from its bottom, also over several lines and
// at the most it grows to. Files and links dropped on the view go into the
// box escaped for a shell, as the terminal types them, and none into the
// terminal; the view is outlined while a drag is over it; a picture dragged
// alone goes in as the mark "[Image #<n>]" of a PNG written for it, numbered
// from 1 in an emptied box. A picture pasted, with ⌘V or ⌃V, goes in as the
// mark of a PNG of its own, the person's alone; text pasted with either goes
// in as text. Backspace and Delete take a mark away whole, and Undo brings it
// back. A prompt with pictures in it, one pasted and a file dropped, sent:
// each picture goes to the tool (ai-standin.zsh, taking pictures as Claude
// Code does) as a paste of its path alone, escaped, where its mark was, and
// what comes after it waits until the tool has drawn its mark; the turn shows
// with the tool's marks. In the pane's profile's colors, as they change, every
// text reads on what it stands on, and a prompt's card stands apart from an
// answer's (CIE76 ΔE 18, lightness 10), also on a light, an amber and a grey
// profile; the system's font, the box in Menlo, whatever the profile's. Pane >
// Chat View Look > Profile Colors and Font: the terminal's font at its size; >
// CRT Plus: its design's colors whatever the profile; kept with the app's
// settings. View > Zoom In and Zoom Out, ⌘= and Actual Text Size zoom the
// view, each font from its own size, within its limits, the terminal's text
// left alone, the box lined up at both ends. The keys are pressed as the Mac
// hands them over; the clipboard and the drag pasteboard are the harness's
// own, Qt's reads of them too. With no daemon.
// cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "66666666-7777-4888-9999-aaaaaaaaaaaa"
    property var ai: null
    property var shell: null
    property var view: null
    property var parentWas: null
    property int pidWas: 0
    property string sidWas: ""
    property real topWas: 0
    property string historyWas: ""
    property string readWas: ""
    property var written: []   // the folders of the PNGs written, taken away at the end
    property real oneLine: 0
    property real fiveLines: 0
    property real dropX: 0
    property real dropY: 0
    property var sentPictures: []   // the paths of the pictures of the prompt sent with them

    /// The item under `v` named `name`; null for none.
    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }
    function leftOf(i) { return i.mapToItem(view, 0, 0).x }
    function rightOf(i) { return i.mapToItem(view, i.width, 0).x }
    function topOf(i) { return i.mapToItem(view, 0, 0).y }
    function bottomOf(i) { return i.mapToItem(view, 0, i.height).y }
    function baseOf(i) { return i.mapToItem(view, 0, i.baselineOffset).y }
    /// The baseline of the prompt box's line with its cursor, in the view.
    function cursorBase() {
        var b = view.promptBox
        return b.mapToItem(view, 0, b.cursorRectangle.y + b.baselineOffset - b.topPadding).y
    }
    function near(x, y, what) { return check(Math.abs(x - y) <= 0.25, what + (Math.abs(x - y) <= 0.25 ? "" : ": " + x + " / " + y)) }
    /// The prompt box lined up with the replies, on one line, then on three,
    /// five and eight, a step each; `at` after each check's name.
    function boxOnOne(at) {
        var area = named(view, "repliesPromptArea"), send = named(view, "repliesSend")
        var label = named(view, "repliesSendLabel"), hint = named(view, "repliesHint")
        if (!check(!!area && !!send && !!label && !!hint, "the box, Send, its label and Return sends, found" + at)) {
            view.promptBox.text = ""
            return
        }
        var cards = all(view, function(i) { return i.objectName === "repliesCard" && i.visible }, false)
        var aCard = cards.filter(function(c) { return c.parent && c.parent.objectName === "repliesAnswer" })[0]
        var mCard = cards.filter(function(c) { return c.parent && c.parent.objectName === "repliesYou" })[0]
        if (!check(!!aCard && !!mCard, "an answer's card and a prompt's" + at)) return
        view.promptBox.text = ""
        near(leftOf(area), leftOf(aCard), "the box's left edge on the answers' cards'" + at)
        near(rightOf(area), rightOf(mCard), "its right edge on the prompts' cards'" + at)
        var body = named(aCard, "repliesBody")
        near(leftOf(view.promptBox) + view.promptBox.cursorRectangle.x, leftOf(body), "its text where the answers' starts" + at)
        near(topOf(send) - topOf(area), 8, "Send 8 below the box's top" + at)
        near(bottomOf(area) - bottomOf(send), 8, "and 8 above its bottom" + at)
        near(baseOf(view.promptBox), baseOf(label), "the text on Send's baseline" + at)
        if (hint.visible) near(baseOf(hint), baseOf(label), "Return sends on it too" + at)
        else check(rightOf(view.promptBox) > leftOf(hint) && rightOf(view.promptBox) <= leftOf(send) - 8 + 0.25,
                   "Return sends left out, the box in its room" + at)
        t.oneLine = area.height
        // Over several lines: the box grows up, Send stays at its foot,
        // on the last line's baseline.
        view.promptBox.text = "one\ntwo\nthree"
        view.promptBox.cursorPosition = view.promptBox.length
    }
    function boxOnThree(at) {
        var area = named(view, "repliesPromptArea"), send = named(view, "repliesSend"), label = named(view, "repliesSendLabel")
        if (!area || !send || !label) return
        var line = view.promptBox.cursorRectangle.height
        near(area.height, t.oneLine + 2 * line, "three lines: two more lines tall" + at)
        near(bottomOf(area) - bottomOf(send), 8, "Send still 8 above its bottom" + at)
        near(cursorBase(), baseOf(label), "the last line on Send's baseline" + at)
        view.promptBox.text = "1\n2\n3\n4\n5"
        t.fiveLines = 0
    }
    function boxOnFive(at) {
        t.fiveLines = named(view, "repliesPromptArea") ? named(view, "repliesPromptArea").height : 0
        near(t.fiveLines, t.oneLine + 4 * view.promptBox.cursorRectangle.height, "five lines: four more lines tall" + at)
        view.promptBox.text = "1\n2\n3\n4\n5\n6\n7\n8"
        view.promptBox.cursorPosition = view.promptBox.length
    }
    function boxOnEight(at) {
        var area = named(view, "repliesPromptArea")
        if (area) {
            near(area.height, t.fiveLines, "eight: no taller than five, scrolled" + at)
            near(cursorBase(), baseOf(named(view, "repliesSendLabel")), "its last line on Send's baseline" + at)
        }
        view.promptBox.text = ""
    }
    /// The paths in the prompt box, as the shell reads them: each word, its
    /// backslashes taken off.
    function pathsIn(text) {
        return (text.match(/(?:\\.|[^ ])+/g) || []).map(function(w) { return w.replace(/\\(.)/g, "$1") })
    }
    /// That `path` is a PNG of its own, written for a picture: in a new folder
    /// of the temporary folder, the person's alone.
    function aPicture(path, folder, name, what) {
        var q = "'" + path.replace(/'/g, "'\\''") + "'"
        var dir = path.substring(0, path.lastIndexOf("/"))
        if (dir.indexOf("/" + folder + "/") > 0) written = written.concat([dir])
        same(path.substring(path.lastIndexOf("/") + 1), name, what + ": its name")
        check(dir.indexOf("/" + folder + "/") > 0, what + ": in " + folder + ": " + path)
        same(probe.run("head -c 8 " + q + " | xxd -p").trim(), "89504e470d0a1a0a", what + ": a PNG")
        same(probe.run("stat -f %Lp " + q).trim(), "600", what + ": the person's alone")
        same(probe.run("stat -f %Lp '" + dir.replace(/'/g, "'\\''") + "'").trim(), "700", what + ": its folder too")
    }
    /// That picture `n` of the prompt box is a PNG of its own, as aPicture.
    function pictureFile(n, folder, name, what) {
        var path = view._pictures[n]
        if (check(typeof path === "string", what + ": picture " + n + " kept")) aPicture(path, folder, name, what)
    }
    /// `path` escaped for a shell, as a terminal types a dropped file's.
    function escaped(path) { return path.replace(/[ !"#$&'()*,;<>?\\[\]^`{|}~]/g, "\\$&") }
    /// The paste of `text`, bracketed.
    function pasted(text) { return "\u001b[200~" + text + "\u001b[201~" }
    /// What the stand-in read: ai-standin.zsh's input file.
    function standinRead() { return probe.run("cat ~/.claude/standin-" + aiId + ".input") }
    /// Keys as the Mac hands them over (Probe.press): ⌃ 1, ⌥ 2, ⇧ 4, ⌘ 8.
    function press(characters, bare, code, held) { probe.press(a, characters, bare, code, held) }
    function commandV() { press("v", "v", 9, 8) }
    function controlV() { press("\u0016", "v", 9, 1) }
    function controlCommandR() { press("\u0012", "r", 15, 1 | 8) }

    function glyph(leaf) { return all(leaf, function(i) { return i.objectName === "paneRepliesGlyph" }, true)[0] }
    function rawNote(leaf) { return all(leaf, function(i) { return i.objectName === "paneRepliesNote" }, true)[0] }
    /// The person's click in the middle of `item`, in window `win`.
    function clickItem(win, item) {
        var p = item.mapToItem(null, item.width / 2, item.height / 2)
        probe.mouse(win, 1, p.x, p.y)
        probe.mouse(win, 0, p.x, p.y)
        probe.mouse(win, 2, p.x, p.y)
    }
    /// What the view draws, top to bottom: "you: <prompt>", "ai: <answer>",
    /// "now: <its line>", "empty: <the chip>".
    function drawn(v) {
        var kinds = { repliesYou: "you", repliesAnswer: "ai", repliesNow: "now", repliesEmpty: "empty" }
        var items = all(v, function(i) { return kinds[i.objectName] !== undefined && i.visible }, false)
        items.sort(function(x, y) { return x.mapToItem(v, 0, 0).y - y.mapToItem(v, 0, 0).y })
        return items.map(function(i) { return kinds[i.objectName] + ": " + i.text })
    }
    function shows(want) { return drawn(view).join(" | ") === want.join(" | ") }
    /// Types `text` into the prompt box, as the person does, and presses Return.
    function typeAndSend(text) {
        view.promptBox.text = text
        probe.key(a, Qt.Key_Return)
    }
    function atEnd() { var f = view.feed; return Math.abs(f.contentY - Math.max(0, f.contentHeight - f.height)) < 2 }
    // Short of the 1024 bytes a terminal's line takes (MAX_CANON), which the
    // stand-in reads; with no space at its end, which the view does not show.
    function longPrompt(n) { return "quick long " + n + new Array(41).join(" words that wrap") }
    readonly property var firstTwo: ["you: first question", "ai: Answer 1: first question", "you: quick second", "ai: Answer 2: quick second"]
    function withLong(n) {
        var out = firstTwo.slice()
        for (var i = 1; i <= n; i++) out.push("you: " + longPrompt(i), "ai: Answer " + (i + 2) + ": " + longPrompt(i))
        return out
    }
    // ---- a card's menu, and pins
    readonly property string lastPrompt: "look [Image #1] and [Image #2] now"
    readonly property string lastAnswer: "Answer 9: look [Image #1] and [Image #2] now"
    /// The system's translation popover, stood in for: what it was asked to show.
    property QtObject translatorStandIn: QtObject {
        property bool available: true
        property var asked: []
        function show(text, item, x, y) { asked = asked.concat([text]); return true }
    }
    function bubbleOf(text) {
        return all(view, function(i) { return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer")
                                              && i.visible && i.text === text }, true)[0] || null
    }
    function inBubble(text, name) { var b = bubbleOf(text); return b ? named(b, name) : null }
    function cardOf(text) { return inBubble(text, "repliesCard") }
    function bodyOf(text) { return inBubble(text, "repliesBody") }
    function pinMarked(text) { var m = inBubble(text, "repliesPinMark"); return !!m && m.visible }
    /// `item` placed where it is drawn. A Column places what has just come
    /// into it, or shows again, at the next frame and not at once: until then
    /// a new card reads as at the top of the feed, where a click misses it.
    /// The Columns around it, innermost first, place theirs now (the feed's
    /// following to its end with them).
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    /// A right click in the middle of `item`, or with `control` a Control-click,
    /// as the Mac hands them to the window. The menu it opens is kept from the
    /// screen (MOVETAB_MENUS).
    function contextClick(item, control) {
        probe.forgetMenu()
        var p = laidOut(item).mapToItem(null, item.width / 2, item.height / 2)
        probe.clickInView(a, p.x, p.y, !control, control ? 1 : 0, 1)
    }
    function menuShown() { return probe.menuShown().join(" | ") }
    /// The person's choice of `title` in that menu; then the menu closed, as
    /// the Mac's closes once one is chosen, which the one kept never did.
    function choose(title) {
        check(probe.chooseInMenu(title), "the menu's " + title + " chosen")
        view.cardMenu.dismiss()
    }
    function pinsOf(leaf) { return named(leaf, "panePins") }
    function pinsCount() { var p = pinsOf(ai); return p && p.visible ? named(p, "panePinsCount").text : "none" }
    /// The pane's list of pins (SplitPane's panePinsPopup), found among
    /// what each item holds, a popup too, not only its children.
    function pinsPopup() {
        function walk(o) {
            if (!o) return null
            if (o.objectName === "panePinsPopup") return o
            var d = o.data || []
            for (var n = 0; n < d.length; n++) { var f = walk(d[n]); if (f) return f }
            return null
        }
        return walk(ai)
    }
    function pinsList() { var p = pinsPopup(); return p && p.visible ? named(p.contentItem, "panePinsList") : null }
    function pinRows() {
        var l = pinsList()
        var rows = l ? all(l, function(i) { return i.objectName === "panePinRow" && i.visible }, false) : []
        rows.sort(function(x, y) { return x.mapToItem(null, 0, 0).y - y.mapToItem(null, 0, 0).y })
        return rows
    }
    function rowWords() { return pinRows().map(function(r) { return named(r, "panePinWords").text }).join(" | ") }
    /// The card of `text` at the top of the view, below its padding.
    function seenAtTop(text) {
        var c = cardOf(text)
        return !!c && topOf(c) >= 0 && topOf(c) <= 30 && !view.following
    }

    // ---- colors: WCAG's relative luminance and contrast, as the view's own
    function luminance(c) {
        function linear(v) { return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
    }
    function contrast(a, b) { var x = luminance(a), y = luminance(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05) }
    function sameColor(a, b) { return Math.abs(a.r - b.r) + Math.abs(a.g - b.g) + Math.abs(a.b - b.b) < 0.01 }
    function shown(name) { return all(view, function(i) { return i.objectName === name && i.visible }, false) }
    function colorOf(name) { return shown(name)[0].color }
    property string profileWas: ""
    /// Loads into the pane picked its profile with `changes` made to it.
    function withProfile(changes) {
        var o = JSON.parse(ai.terminal.profileSettings.composeProfileString())
        for (var k in changes) o[k] = changes[k]
        tabsOf(a).loadProfileForCurrentTab(JSON.stringify(o))
    }
    function withColors(background, text) { withProfile({ backgroundColor: background, fontColor: text }) }
    // ---- its text
    property var termWas: null
    /// The terminal's text height on the screen: its font's pixels as many
    /// times over as the screen draws them.
    function terminalSize() {
        var d = display(ai), p = d
        while (p && p.screenScaling === undefined) p = p.parent
        return d.font.pixelSize * p.screenScaling
    }
    /// The view's text size `steps` from its font's own, as it keeps it: the
    /// system's from 12.5, between 9 and 32, in halves; the terminal's from
    /// its size on the screen, between 10 and 48, in whole pixels.
    function stepped(steps) {
        if (view.look !== "profileFont")
            return Math.round(Math.max(9, Math.min(32, 12.5 * Math.pow(1.1, steps))) * 2) / 2
        return Math.round(Math.max(10, Math.min(48, terminalSize() * Math.pow(1.1, steps))))
    }
    /// The view in the system's font, the one a Text has of itself, the prompt
    /// box in Menlo, at their sizes, whatever the profile's font.
    function inSystemFont(at) {
        var body = shown("repliesBody")[0], fresh = Qt.createQmlObject("import QtQuick; Text {}", t)
        var system = fresh.font.family
        fresh.destroy()
        same(view.fontFamily, system, "the system's font" + at)
        check(!!body && body.font.family === system && named(view, "repliesSendLabel").font.family === system
              && named(view, "repliesHint").font.family === system, "in its cards, Send and Return sends" + at)
        same(view.promptBox.font.family, "Menlo", "the box in Menlo" + at)
        same(body.font.pointSize, 12.5, "its cards' text at 12.5" + at)
        same(view.promptBox.font.pointSize, 12.5, "the box's" + at)
        same(named(view, "repliesSendLabel").font.pointSize, 12, "Send's at 12" + at)
        same(named(view, "repliesHint").font.pointSize, 10.5, "Return sends at 10.5" + at)
        same(named(view, "repliesSendLabel").font.weight, Font.DemiBold, "Send in bold" + at)
    }
    /// The view in the terminal's font, at the terminal's size on the screen.
    function inTerminalsFont(at) {
        var d = display(ai), body = shown("repliesBody")[0]
        same(view.fontFamily, d.font.family, "the terminal's font" + at)
        check(!!body && body.font.family === view.fontFamily && view.promptBox.font.family === view.fontFamily
              && named(view, "repliesSendLabel").font.family === view.fontFamily
              && named(view, "repliesHint").font.family === view.fontFamily, "in its cards, its box, Send and Return sends" + at)
        same(view.textSize, Math.round(Math.max(10, Math.min(48, terminalSize()))), "at the terminal's size on the screen" + at)
        same(body.font.pointSize, view.textSize, "its cards' text at it" + at)
        // Sizes in points: a pixel each on the Mac.
        var m = Qt.createQmlObject("import QtQuick; FontMetrics {}", t)
        m.font = body.font
        var high = m.height
        m.font = Qt.font({ family: body.font.family, pixelSize: view.textSize })
        same(m.height, high, "its point a pixel" + at)
        m.destroy()
        same(named(view, "repliesSendLabel").font.weight, ai.terminal.textIsBitmap ? Font.Normal : Font.DemiBold,
             "Send in bold where the font has it" + at)
    }
    /// Zoom In `n` times over, or Zoom Out for `n` under 0.
    function zoomed(n) {
        for (var i = 0; i < Math.abs(n); i++) probe.shortcut(a, n > 0 ? a.paneActions.zoomIn.shortcut : a.paneActions.zoomOut.shortcut)
    }
    function zoomKeys(keys, what) { check(probe.shortcut(a, keys), what + " taken") }
    function terminalUntouched(what) {
        check(display(ai).font.pixelSize === termWas.px && app.appSettings.fontScaling === termWas.scaling
              && ai.terminal.profileSettings.fontScaling === termWas.own, what + ": the terminal's text size left alone")
    }
    /// The view in CRT Plus's own look, its design's colors
    /// (docs/mockups/replies-view), whatever the profile's.
    function inOwnLook(at) {
        same(String(colorOf("repliesBackground")), "#070b08", "its design's background" + at)
        var cards = shown("repliesCard")
        var mine = cards.filter(function(c) { return c.parent && c.parent.objectName === "repliesYou" })[0]
        var tool = cards.filter(function(c) { return c.parent && c.parent.objectName === "repliesAnswer" })[0]
        if (!check(!!mine && !!tool, "a prompt's card and an answer's" + at)) return
        same([tool.color, tool.border.color, named(tool, "repliesBody").color].map(String).join(), "#0d1610,#1d3a26,#e6ece8",
             "an answer's card, its edge and its text" + at)
        same([mine.color, mine.border.color, named(mine, "repliesBody").color].map(String).join(), "#0d1726,#1d3352,#dbe9ff",
             "a prompt's" + at)
        same([named(tool, "repliesBody").selectionColor, named(tool, "repliesBody").selectedTextColor].map(String).join(),
             "#2b5d94,#ffffff", "a selection" + at)
        same([view._dimColor, view._mineDim].map(String).join(), "#8d978f,#8d978f", "the cards' labels" + at)
        var area = named(view, "repliesPromptArea")
        same([area.color, area.border.color, view.promptBox.color, view.promptBox.placeholderTextColor].map(String).join(),
             "#0f1612," + (view.promptBox.activeFocus ? "#4aa8ff" : "#2e4a3a") + ",#e6ece8,#6f7873", "the prompt box" + at)
        same([colorOf("repliesHint"), colorOf("repliesSend"), shown("repliesSendLabel")[0].color].map(String).join(),
             "#6f7873,#1f3a2a,#bff0cf", "Return sends and Send" + at)
        same([view._workColor, view._nowFill, view._nowText, view._waitColor].map(String).join(), "#3ddc84,#0b1a11,#9fe8bd,#ffb020",
             "the Now line's, at work and waiting" + at)
        var p = lab(mine.color), q = lab(tool.color), pe = lab(mine.border.color), qe = lab(tool.border.color)
        say("      CRT Plus look" + at + ": the cards ΔE " + Math.hypot(p[0] - q[0], p[1] - q[1], p[2] - q[2]).toFixed(1)
            + ", lightness " + Math.abs(p[0] - q[0]).toFixed(1) + "; their edges ΔE "
            + Math.hypot(pe[0] - qe[0], pe[1] - qe[1], pe[2] - qe[2]).toFixed(1) + "; Return sends on the box "
            + contrast(colorOf("repliesHint"), area.color).toFixed(2) + ":1, labels on the cards "
            + contrast(view._dimColor, tool.color).toFixed(2) + ":1 and " + contrast(view._mineDim, mine.color).toFixed(2) + ":1")
    }
    /// Every card no wider than a card may be (its bubble's `widest`: 92% of
    /// the feed): one with much to say at least as wide as its room, the
    /// view's reading column (readingColumn), one with little hugging its
    /// text; the person's on the right, the tool's on the left. How wide each
    /// is for what it says, widths.qml.
    function cardWidths(at) {
        var cards = shown("repliesCard"), fits = true, fills = true, hugs = true, sides = true
        var perLine = 1e9, longs = 0, shorts = 0
        for (var i = 0; i < cards.length; i++) {
            var c = cards[i], body = named(c, "repliesBody"), bubble = c.parent
            fits = fits && c.width <= bubble.widest + 0.5
            if (body.text.length > 300) {
                longs++
                fills = fills && c.width >= bubble.room - 0.5
                perLine = Math.min(perLine, body.text.length / body.lineCount)
            } else if (body.text.length < 30) {
                shorts++
                hugs = hugs && c.width < bubble.room - 40
            }
            sides = sides && (bubble.mine ? Math.abs(rightOf(c) - rightOf(bubble)) : Math.abs(leftOf(c) - leftOf(bubble))) <= 0.5
        }
        check(longs > 0 && shorts > 0, "long cards and short ones" + at)
        check(fits, "every card no wider than a card may be" + at)
        check(fills, "a long one at least as wide as its room, " + Math.round(view.readingColumn) + " of " + Math.round(view.width) + at)
        check(hugs, "a short one hugging its text" + at)
        check(sides, "the person's on the right, the tool's on the left" + at)
        return perLine
    }
    /// Pane > Chat View Look's item for `look` picked, as the person does.
    readonly property var looks: ["crtPlus", "profileColors", "profileFont"]
    function pickLook(look) {
        var items = a.paneActions.repliesLookActions
        items[looks.indexOf(look)].trigger()
        same(view.look, look, "Chat View Look: " + items[looks.indexOf(look)].text)
        same(items.map(function(i) { return i.checked }).join(), looks.map(function(l) { return l === look }).join(), "it alone ticked")
    }
    // ---- the cards: CIE L*a*b* (D65) and CIE76 ΔE, apart from the view's own
    function lab(c) {
        function linear(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4) }
        function f(v) { return v > 216 / 24389 ? Math.cbrt(v) : (24389 / 27 * v + 16) / 116 }
        var r = linear(c.r), g = linear(c.g), b = linear(c.b)
        var x = f((0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047)
        var y = f(0.2126729 * r + 0.7151522 * g + 0.0721750 * b)
        var z = f((0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883)
        return [116 * y - 16, 500 * (x - y), 200 * (y - z)]
    }
    /// The person's cards and the tool's apart: ΔE 18 or more, their
    /// lightness alone 10 or more, as drawn; the least of each so far kept.
    property real leastE: 99
    property real leastL: 99
    function cardsApart(what) {
        var cards = shown("repliesCard")
        var mine = cards.filter(function(c) { return c.parent && c.parent.objectName === "repliesYou" })[0]
        var tool = cards.filter(function(c) { return c.parent && c.parent.objectName === "repliesAnswer" })[0]
        if (!check(!!mine && !!tool, what + ": a prompt's card and an answer's")) return
        var p = lab(mine.color), q = lab(tool.color)
        var e = Math.hypot(p[0] - q[0], p[1] - q[1], p[2] - q[2]), l = Math.abs(p[0] - q[0])
        leastE = Math.min(leastE, e)
        leastL = Math.min(leastL, l)
        check(e >= 18 && l >= 10, what + ": a prompt's card apart from an answer's, ΔE " + e.toFixed(1) + ", lightness " + l.toFixed(1)
              + " (" + mine.color + " / " + tool.color + ")")
    }
    /// The view in the colors of `ps`: its background, its text on the
    /// cards (moved from the profile's where `moved`), and every text read on
    /// what it stands on at 4.5:1 or more.
    function inColors(what, ps, moved) {
        check(sameColor(colorOf("repliesBackground"), ps.backgroundColor), what + ": its background")
        var cards = shown("repliesCard"), bodies = shown("repliesBody")
        check(cards.length > 0 && cards.length === bodies.length, what + ": cards")
        var worst = 99, alike = true
        for (var i = 0; i < cards.length; i++) {
            worst = Math.min(worst, contrast(bodies[i].color, cards[i].color))
            alike = alike && sameColor(bodies[i].color, ps.fontColor)
        }
        check(moved ? !alike : alike, what + (moved ? ": its text not the profile's" : ": its text"))
        cardsApart(what)
        var area = colorOf("repliesPromptArea"), send = colorOf("repliesSend")
        // The Now line's, at work and waiting, though it is not shown here.
        var pairs = [[view.promptBox.placeholderTextColor, area], [colorOf("repliesHint"), area],
                     [shown("repliesSendLabel")[0].color, send], [view._dimColor, view._toolCard],
                     [view._mineDim, view._mineCard], [view._toolText, view._toolCard], [view._mineText, view._mineCard],
                     [view._waitColor, view._waitFill]]
        for (var j = 0; j < pairs.length; j++) worst = Math.min(worst, contrast(pairs[j][0], pairs[j][1]))
        check(worst >= 4.5, what + ": every text readable, the least at " + worst.toFixed(2) + ":1")
    }
    readonly property var laterOn: withLong(4).concat(["you: quick last", "ai: Answer 7: quick last", "you: later on",
                                                         "ai: Answer 8: later on", "ai: Later 1: later on", "ai: Later 2: later on"])

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 560; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it") },
        function() {
            ai = leaves(a, 0)[0]
            shell = leaves(a, 0)[1]
            // ---- a shell: the glyph dimmed, and why; a click turns nothing on
            var g = glyph(shell)
            check(!!g && g.visible, "the Chat View glyph in a shell's pane header")
            check(g.opacity < 0.5, "dimmed: " + g.opacity)
            same(shell.terminal.repliesEligible, false, "nothing to filter")
            same(shell.repliesTooltip, "Chat View unavailable\nThere is no AI tool in this pane.", "its tooltip")
            same(rawNote(shell).visible, false, "no Raw only")
            clickItem(a, g)
            pause(300)
        },
        function() {
            same(shell.terminal.repliesOnly, false, "a click turns nothing on")
            same(shell.terminal.repliesView, null, "and shows no view")
            // ---- an AI tool whose replies cannot be told apart
            type(shell, "ARGV0=gemini cat\n")
            until(function() { return shell.terminal.aiRunning && shell.terminal.aiTool === "Gemini CLI" }, "Gemini CLI in the shell's pane")
        },
        function() {
            check(glyph(shell).opacity < 0.5, "dimmed for Gemini CLI")
            same(rawNote(shell).visible, true, "Raw only beside it")
            same(rawNote(shell).text, "Raw only", "worded")
            same(shell.repliesTooltip, "Chat View unavailable\nGemini CLI's replies cannot be told apart from its other output.", "its tooltip")
            clickItem(a, glyph(shell))
            pause(300)
        },
        function() {
            same(shell.terminal.repliesOnly, false, "a click turns nothing on there either")
            // ---- an AI tool whose transcript is read
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 2500 300 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            var g = glyph(ai)
            check(g.opacity > 0.5, "the glyph not dimmed: " + g.opacity)
            same(rawNote(ai).visible, false, "no Raw only")
            same(ai.repliesTooltip, "Chat View (⌃⌘R)\nPane > Chat View", "its tooltip, with its keys")
            parentWas = ai.terminal.parent
            pidWas = pid(ai)
            sidWas = sid(ai)
            probe.reduceMotion(false)
            clickItem(a, g)
            view = ai.terminal.repliesView
            check(!!view && view.opacity < 1, "on: the view comes, fading in")
            until(function() { return view.opacity === 1 }, "the view, faded in")
        },
        function() {
            same(ai.terminal.repliesOnly, true, "on")
            same(ai.repliesTooltip, "Show Terminal (⌃⌘R)\nPane > Chat View (on)", "its tooltip says how to go back")
            check(glyph(ai).tint !== "", "the glyph lit")
            same(display(ai).enabled, false, "the terminal takes no keys")
            check(view.promptBox.activeFocus, "the prompt box has the keyboard")
            same(view.promptBox.placeholderText, "Ask Claude Code…", "worded for its tool")
            same(drawn(view).join(" | "), "empty: No turns yet. Type below to start.", "nothing yet")
            same(view.jumpButton.visible, false, "no Jump to latest")
            typeAndSend("first question")
            until(function() { return probe.historyOf(session(ai)).indexOf("first question") >= 0 }, "sent to the tool")
        },
        function() {
            until(function() { var d = drawn(view); return d[0] === "you: first question" && /^now: Now: Step \d+ of 1$/.test(d[1]) && d.length === 2 }, "the prompt, then what the tool says on its way, as Now")
        },
        function() {
            until(function() { return shows(firstTwo.slice(0, 2)) }, "its answer once its turn ends; no Now")
        },
        function() {
            same(view.promptBox.text, "", "the box emptied")
            typeAndSend("quick second")
            until(function() { return shows(firstTwo) }, "the next turn below it")
        },
        function() {
            // ---- turns enough to scroll
            check(atEnd() && !view.jumpButton.visible, "following the newest")
            typeAndSend(longPrompt(1))
            until(function() { return shows(withLong(1)) }, "a long turn")
        },
        function() { typeAndSend(longPrompt(2)); until(function() { return shows(withLong(2)) }, "another") },
        function() { typeAndSend(longPrompt(3)); until(function() { return shows(withLong(3)) }, "and another") },
        function() {
            check(view.feed.contentHeight > view.feed.height, "taller than the view")
            until(function() { return atEnd() }, "down at the newest")
        },
        function() {
            same(view.jumpButton.visible, false, "no Jump to latest there")
            // The person scrolls up.
            view.feed.contentY = 0
            until(function() { return view.jumpButton.visible }, "Jump to latest, scrolled up")
        },
        function() {
            // A turn from elsewhere than the box: typed into the session, as a
            // remote client does.
            type(ai, longPrompt(4) + "\n")
            until(function() { return shows(withLong(4)) }, "a turn comes meanwhile")
        },
        function() { pause(600) },
        function() {
            same(view.feed.contentY, 0, "it leaves the person where they are")
            same(view.jumpButton.visible, true, "Jump to latest still there")
            clickItem(a, view.jumpButton)
            until(function() { return atEnd() && !view.jumpButton.visible }, "a click on it: the newest, and it goes")
        },
        function() {
            view.feed.contentY = 0
            until(function() { return view.jumpButton.visible }, "scrolled up once more")
        },
        function() {
            typeAndSend("quick last")
            same(view.jumpButton.visible, false, "a prompt sent from the box: down to it")
            until(function() { return shows(withLong(4).concat(["you: quick last", "ai: Answer 7: quick last"])) && atEnd() }, "its turn, in sight")
        },
        function() {
            // ---- a turn the tool answers again, woken in the background
            typeAndSend("later on")
            until(function() { return shows(laterOn) }, "each reply of a turn, in order: its answer, then one for each time it was woken in the background")
        },
        function() { pause(4500) },
        function() {
            check(shows(laterOn), "each once, read after read: " + drawn(view).slice(-4).join(" | "))
            var labels = all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible }, false)
                .sort(function(x, y) { return x.mapToItem(view, 0, 0).y - y.mapToItem(view, 0, 0).y })
                .slice(-3).map(function(i) { return i.label })
            same(labels.join(" | "), "Claude Code | Claude Code · after a background event | Claude Code · after a background event",
                 "the replies after its answer say why they came")
            // ---- the pane's profile's colors, as they change
            profileWas = ai.terminal.profileSettings.composeProfileString()
            same(root(a, 0).focusedLeaf(), ai, "the AI tool's pane is the one picked")
            inColors("its profile", ai.terminal.profileSettings)
            withColors("#f2f2ec", "#101010")
        },
        function() {
            inColors("a light profile, once loaded", ai.terminal.profileSettings)
            check(luminance(colorOf("repliesBackground")) > 0.7, "light")
            withColors("#000000", "#ff8100")
        },
        function() {
            inColors("an amber profile", ai.terminal.profileSettings)
            withColors("#404040", "#7a7a7a")
        },
        function() {
            var ps = ai.terminal.profileSettings
            check(contrast(ps.fontColor, ps.backgroundColor) < 3, "a profile whose text and background are close: " + contrast(ps.fontColor, ps.backgroundColor).toFixed(2))
            inColors("its text moved apart, as little as it takes", ps, true)
            tabsOf(a).loadProfileForCurrentTab(profileWas)
        },
        function() {
            inColors("its profile again", ai.terminal.profileSettings)
            check(leastE >= 18 && leastL >= 10, "the cards apart on every profile: the least ΔE " + leastE.toFixed(1)
                  + ", the least lightness " + leastL.toFixed(1))
            // ---- its text: the system's, the box in Menlo, whatever the profile's
            same(app.appSettings.repliesLook, "profileColors", "the profile's colors and the system's font, at first")
            inSystemFont("")
            withProfile({ fontSource: 0, rasterization: 0, fontName: "COMMODORE_64_SCALED" })
        },
        function() {
            check(ai.terminal.textIsBitmap, "a bitmap font, once loaded")
            inSystemFont(", the profile's a bitmap font")
            // ---- Pane > Chat View Look > Profile Colors and Font: the terminal's, at its size
            pickLook("profileFont")
            same(ai.terminal.repliesLook, "profileFont", "kept as the pane's")
            inTerminalsFont(", a bitmap font")
            tabsOf(a).loadProfileForCurrentTab(profileWas)
        },
        function() {
            inTerminalsFont(", its profile again")
            ai.terminal.repliesLook = ""
            var settings = JSON.parse(app.appSettings.composeSettingsString())
            settings.repliesLook = "profileColors"
            app.appSettings.loadSettingsString(JSON.stringify(settings))
            same(app.appSettings.repliesLook, "profileColors", "and read back with them")
            check(a.paneActions.repliesLookActions[1].checked && !a.paneActions.repliesLookActions[2].checked, "then Profile Colors ticked")
            settings.repliesLook = "something else"
            app.appSettings.loadSettingsString(JSON.stringify(settings))
            same(app.appSettings.repliesLook, "profileColors", "a look it does not know left out")
            inSystemFont(", off again")
            // ---- zoomed, the terminal's own text size left alone
            termWas = { px: display(ai).font.pixelSize, scaling: app.appSettings.fontScaling, own: ai.terminal.profileSettings.fontScaling }
            check(view.promptBox.activeFocus, "the view with the keyboard")
            same(a.paneActions.actualPageSizeAction.text, "Actual Text Size", "Command-0's name, for replies")
            check(a.paneActions.actualPageSizeAction.enabled, "and on")
            zoomKeys(a.paneActions.zoomIn.shortcut, "Zoom In's keys")
            zoomKeys(a.paneActions.zoomIn.shortcut, "Zoom In's keys")
            same(view.textSize, stepped(2), "two steps in, from 12.5")
            same(shown("repliesBody")[0].font.pointSize, view.textSize, "its cards' text")
            same(view.promptBox.font.pointSize, view.textSize, "its box's")
            same(named(view, "repliesSendLabel").font.pointSize, Math.round(view.textSize * 0.96 * 2) / 2, "Send's in proportion")
            terminalUntouched("Zoom In")
            zoomKeys(a.paneActions.zoomOut.shortcut, "Zoom Out's keys")
            same(view.textSize, stepped(1), "a step out")
            zoomKeys("Meta+=", "Command-=")
            same(view.textSize, stepped(2), "Command-=: a step in")
            zoomKeys(a.paneActions.actualPageSizeAction.shortcut, "Command-0")
            same(view.textSize, 12.5, "Command-0: 12.5")
            terminalUntouched("Zoom Out and Command-0")
            zoomKeys(a.paneActions.zoomIn.shortcut, "Zoom In's keys")
            // The terminal's font from its own size, its steps apart.
            pickLook("profileFont")
            same(view.textSize, stepped(0), "the terminal's font at the terminal's size, the system font's step not taken")
            zoomKeys(a.paneActions.zoomIn.shortcut, "Zoom In's keys")
            zoomKeys(a.paneActions.zoomIn.shortcut, "Zoom In's keys")
            same(view.textSize, stepped(2), "two steps in, from the terminal's size")
            same(shown("repliesBody")[0].font.pointSize, view.textSize, "its cards' text, the terminal's font")
            terminalUntouched("Zoom In, the terminal's font")
            zoomKeys(a.paneActions.actualPageSizeAction.shortcut, "Command-0")
            same(view.textSize, stepped(0), "Command-0: the terminal's size")
            zoomKeys(a.paneActions.zoomIn.shortcut, "Zoom In's keys")
            pickLook("profileColors")
            same(view.textSize, stepped(1), "the system's font: its step kept")
            // Kept as the view goes and is made again.
            a.paneActions.repliesOnlyAction.trigger()
            until(function() { return !ai.terminal.repliesView }, "the view gone")
        },
        function() {
            a.paneActions.repliesOnlyAction.trigger()
            until(function() { return ai.terminal.repliesView && ai.terminal.repliesView.promptBox.activeFocus }, "and back, with the keyboard")
        },
        function() {
            view = ai.terminal.repliesView
            until(function() { return shows(laterOn) }, "its turns read again")
        },
        function() {
            same(view.textSize, stepped(1), "its size kept")
            pickLook("profileFont")
            same(view.textSize, stepped(1), "the terminal font's kept too")
            pickLook("profileColors")
            zoomed(20)
            same(view.textSize, 32, "no larger than 32")
            terminalUntouched("at 32")
            boxOnOne(", at 32")
        },
        function() { boxOnThree(", at 32") },
        function() { boxOnFive(", at 32") },
        function() {
            boxOnEight(", at 32")
            zoomed(-40)
            same(view.textSize, 9, "no smaller than 9")
            boxOnOne(", at 9")
        },
        function() { boxOnThree(", at 9") },
        function() { boxOnFive(", at 9") },
        function() {
            boxOnEight(", at 9")
            zoomKeys(a.paneActions.actualPageSizeAction.shortcut, "Command-0")
            same(view.textSize, 12.5, "back to 12.5")
            pickLook("profileFont")
            zoomed(20)
            same(view.textSize, 48, "the terminal's font no larger than 48")
            terminalUntouched("at 48")
            boxOnOne(", the terminal's font at 48")
        },
        function() { boxOnThree(", the terminal's font at 48") },
        function() { boxOnFive(", the terminal's font at 48") },
        function() {
            boxOnEight(", the terminal's font at 48")
            zoomed(-40)
            same(view.textSize, 10, "the terminal's font no smaller than 10")
            boxOnOne(", the terminal's font at 10")
        },
        function() { boxOnThree(", the terminal's font at 10") },
        function() { boxOnFive(", the terminal's font at 10") },
        function() {
            boxOnEight(", the terminal's font at 10")
            zoomKeys(a.paneActions.actualPageSizeAction.shortcut, "Command-0")
            same(view.textSize, stepped(0), "back to the terminal's")
            terminalUntouched("at 10")
            pickLook("profileColors")
            same(view.textSize, 12.5, "and the system's at 12.5")
            // ---- Pane > Chat View Look > Standard: its design's colors and fonts, whatever the profile's
            withProfile({ backgroundColor: "#f2f2ec", fontColor: "#101010", fontSource: 0, rasterization: 0, fontName: "COMMODORE_64_SCALED" })
        },
        function() {
            check(ai.terminal.textIsBitmap, "a light profile in a bitmap font, once loaded")
            pickLook("crtPlus")
            inOwnLook("")
            inSystemFont(", the Standard look")
            zoomed(2)
            same(view.textSize, stepped(2), "the Standard look: two steps in, from 12.5")
            same(shown("repliesBody")[0].font.pointSize, view.textSize, "its cards' text")
            zoomed(20)
            same(view.textSize, 32, "no larger than 32")
            boxOnOne(", the Standard look at 32")
        },
        function() { boxOnThree(", the Standard look at 32") },
        function() { boxOnFive(", the Standard look at 32") },
        function() {
            boxOnEight(", the Standard look at 32")
            zoomKeys(a.paneActions.actualPageSizeAction.shortcut, "Command-0")
            same(view.textSize, 12.5, "back to 12.5")
            tabsOf(a).loadProfileForCurrentTab(profileWas)
        },
        function() {
            inOwnLook(", its profile again")
            pickLook("profileColors")
            inColors("Profile Colors again", ai.terminal.profileSettings)
            // ---- a card's lines as long as read well, in a wide pane too
            check(a.paneActions.expandPaneWholeAction.enabled, "Expand Pane, for the AI tool's pane")
            a.paneActions.expandPaneWholeAction.trigger()
            // Its cards laid out at its width once the pane has stopped moving,
            // those out of sight over the frames after (RepliesView._layoutWidth).
            until(function() { return view.width > 1000 && !view._paneMoving && !view._catchingUp }, "a wide pane")
        },
        function() {
            check(view.readableWidth < view.width * 0.92 - 200, "its cap well under 92% of the view: " + Math.round(view.readableWidth))
            var line = cardWidths(", a wide pane")
            check(line >= 65, "a long one's lines at least about 75 characters: " + line.toFixed(1))
            var was = view.readableWidth
            zoomed(3)
            check(view.readableWidth > was * 1.1, "its cap zoomed with the text: " + Math.round(view.readableWidth))
            line = cardWidths(", zoomed in")
            check(line >= 65, "a long one's lines at least about 75 characters, zoomed in: " + line.toFixed(1))
            zoomKeys(a.paneActions.actualPageSizeAction.shortcut, "Command-0")
            pickLook("profileFont")
            line = cardWidths(", the terminal's font")
            check(line >= 65, "a long one's lines at least about 75 characters, the terminal's font: " + line.toFixed(1))
            pickLook("crtPlus")
            line = cardWidths(", the Standard look")
            check(line >= 65, "a long one's lines at least about 75 characters, the Standard look: " + line.toFixed(1))
            pickLook("profileColors")
            // Its width again, the text zoomed in: the cap wider than the pane.
            a.paneActions.expandPaneWholeAction.trigger()
            zoomed(3)
            until(function() { return view.width * 0.92 < view.readableWidth - 40 && !view._paneMoving && !view._catchingUp }, "a pane narrower than the cap")
        },
        function() {
            cardWidths(", a narrow pane: 92% of it")
            zoomKeys(a.paneActions.actualPageSizeAction.shortcut, "Command-0")
        },
        function() {
            // ---- Reduce Motion: at once
            probe.reduceMotion(true)
            view.feed.contentY = 0
            until(function() { return view.jumpButton.visible }, "scrolled up again")
        },
        function() {
            clickItem(a, view.jumpButton)
            check(atEnd(), "Reduce Motion: down at once")
            clickItem(a, glyph(ai))
            same(ai.terminal.repliesOnly, false, "off")
            check(!ai.terminal.repliesView || !ai.terminal.repliesView.visible, "Reduce Motion: the view gone at once")
            same(display(ai).enabled, true, "the terminal takes keys again")
            clickItem(a, glyph(ai))
            view = ai.terminal.repliesView
            check(!!view && view.visible && view.opacity === 1, "Reduce Motion: back at once")
            probe.reduceMotion(false)
            clickItem(a, glyph(ai))
            pause(600)
        },
        function() {
            // ---- off: the terminal as it was
            same(ai.terminal.repliesOnly, false, "off again")
            check(!ai.terminal.repliesView || !ai.terminal.repliesView.visible, "the view gone")
            same(ai.repliesTooltip, "Chat View (⌃⌘R)\nPane > Chat View", "its tooltip, with its keys")
            check(ai.terminal.parent === parentWas, "the terminal where it was")
            same(pid(ai), pidWas, "its shell the same")
            same(sid(ai), sidWas, "its session the same")
            check(probe.alive(pidWas) && ai.terminal.aiRunning, "the tool still running")
            var h = probe.historyOf(session(ai))
            check(h.indexOf("Answer 1: first question") >= 0 && h.indexOf("Answer 6: " + longPrompt(4).substring(0, 20)) >= 0, "all the tool drew, there")
            same(display(ai).enabled, true, "the keys again")
            check(display(ai).activeFocus, "with the keyboard")
            // ---- Pane > Chat View
            var action = a.paneActions.repliesOnlyAction
            same(action.enabled, true, "Pane > Chat View for the focused AI tool")
            same(action.checked, false, "unchecked")
            action.trigger()
            same(ai.terminal.repliesOnly, true, "turns it on")
            same(action.checked, true, "checked")
            action.trigger()
            same(ai.terminal.repliesOnly, false, "and off")
            tabsOf(a).currentRootSplitPane().focusPane(shell)
            same(a.paneActions.repliesOnlyAction.enabled, false, "off for the shell's pane")
            tabsOf(a).currentRootSplitPane().focusPane(ai)
            a.paneActions.repliesOnlyAction.trigger()
            until(function() { return ai.terminal.repliesShown }, "on once more")
        },
        function() {
            // ---- the prompt box, lined up with the replies
            view = ai.terminal.repliesView
            boxOnOne("")
        },
        function() { boxOnThree("") },
        function() { boxOnFive("") },
        function() {
            boxOnEight("")
            // ---- files dropped: their paths into the box, as the terminal types them
            historyWas = probe.historyOf(session(ai))
            var p = view.mapToItem(null, view.width / 2, view.height / 3)
            t.dropX = p.x
            t.dropY = p.y
            check(probe.dragOver(a, p.x, p.y, ["file:///tmp/My%20Shot%20(1).png", "file:///tmp/a'b$c.txt",
                                              "https://example.com/x?y=1"]) !== 0, "a drag over the view taken")
            var lit = named(view, "repliesDropHighlight")
            check(!!lit && lit.visible, "the view outlined under it")
            probe.dragAway(a)
            check(!lit || !lit.visible, "and not once it has gone")
            probe.dragOver(a, p.x, p.y, ["file:///tmp/My%20Shot%20(1).png", "file:///tmp/a'b$c.txt", "https://example.com/x?y=1"])
            check(probe.drop(a, p.x, p.y) !== 0, "the drop taken")
            same(view.promptBox.text, "/tmp/My\\ Shot\\ \\(1\\).png /tmp/a\\'b\\$c.txt https://example.com/x\\?y=1 ",
                 "their paths and its address, escaped, a space after each")
            same(view.promptBox.cursorPosition, view.promptBox.length, "the cursor after them")
            check(!lit || !lit.visible, "no outline once dropped")
            pause(500)
        },
        function() {
            check(probe.historyOf(session(ai)) === historyWas, "none of it typed into the terminal")
            // A picture dragged alone, out of a browser: written first.
            view.promptBox.text = ""
            probe.dragPicture(64, 48)
            probe.dragOver(a, t.dropX, t.dropY, [])
            check(probe.drop(a, t.dropX, t.dropY) !== 0, "a picture dropped alone taken")
            until(function() { return view.promptBox.text !== "" }, "its path")
        },
        function() {
            same(view.promptBox.text, "[Image #1] ", "the picture dropped: its mark, a space after it")
            pictureFile(1, "Dropped Files", "Dropped Image.png", "the picture dropped")
            // ---- a picture pasted: a PNG of its own, its mark
            view.promptBox.text = ""
            view.promptBox.forceActiveFocus()
            probe.copyPicture(64, 48)
            commandV()
            same(view.promptBox.text, "[Image #1] ", "⌘V: its mark, from 1 again in the emptied box")
            pictureFile(1, "Pasted Images", "Pasted Image.png", "⌘V")
            controlV()
            same(view.promptBox.text, "[Image #1] [Image #2] ", "⌃V: another")
            pictureFile(2, "Pasted Images", "Pasted Image.png", "⌃V")
            check(view._pictures[1] !== view._pictures[2], "a file of its own")
            // Edit > Paste, should the menu bar take ⌘V first
            a.paneActions.pasteAction.trigger()
            same(view.promptBox.text, "[Image #1] [Image #2] [Image #3] ", "Edit > Paste: another")
            pictureFile(3, "Pasted Images", "Pasted Image.png", "Edit > Paste")
            // ---- Backspace and Delete: a mark away whole
            var b = view.promptBox
            b.cursorPosition = b.length
            probe.key(a, Qt.Key_Backspace)
            same(b.text, "[Image #1] [Image #2] [Image #3]", "Backspace after a mark's space: the space")
            probe.key(a, Qt.Key_Backspace)
            same(b.text, "[Image #1] [Image #2] ", "Backspace at a mark's end: the mark")
            b.cursorPosition = 4
            probe.key(a, Qt.Key_Backspace)
            same(b.text, " [Image #2] ", "Backspace in a mark: the mark")
            same(b.cursorPosition, 0, "the cursor where it was")
            b.cursorPosition = 1
            probe.key(a, Qt.Key_Delete)
            same(b.text, "  ", "Delete before a mark: the mark")
            b.undo()
            same(b.text, " [Image #2] ", "Undo: the mark back")
            same(JSON.stringify(view._partsOf(b.text)), JSON.stringify([{ text: " " }, { picture: view._pictures[2] }, { text: " " }]),
                 "and its picture with it")
            // ---- text pasted, with either: as text; the clipboard the
            // harness's, whatever the person's holds, to Qt too
            view.promptBox.text = ""
            probe.clearClipboard()
            same(probe.clipboardFormats().length, 0, "the clipboard emptied: Qt reads nothing on it")
            commandV()
            same(view.promptBox.text, "", "⌘V: nothing")
            probe.copyText("some words")
            same(probe.clipboardFormats().indexOf("text/plain") >= 0, true, "text on it: Qt reads text")
            controlV()
            same(view.promptBox.text, "some words", "⌃V: text as text")
            commandV()
            same(view.promptBox.text, "some wordssome words", "⌘V: text as text")
            // ---- ⌃⌘R: from the prompt box, the terminal back, typing nothing;
            // what is in the box goes into the tool's prompt, once (draft.qml
            // has the rest)
            same(a.paneActions.repliesOnlyAction.shortcut, "Ctrl+Meta+R", "Pane > Chat View's keys: ⌃⌘R")
            view.promptBox.text = "some words"
            readWas = standinRead()
            controlCommandR()
            same(ai.terminal.repliesOnly, false, "⌃⌘R in the box: off")
            same(view.promptBox.text, "", "nothing typed into the box, its text gone from it")
            until(function() { return display(ai).activeFocus }, "the terminal with the keyboard")
        },
        function() {
            until(function() { return /\u001b\[201~$/.test(standinRead().substring(readWas.length)) }, "the box's text in the tool's prompt")
        },
        function() { pause(600) },
        function() {
            same(standinRead().substring(readWas.length), pasted("some words"), "once, as a paste, no Return")
            // Out of the tool's prompt again, for the prompts after.
            ai.terminal.sendKeys(new Array(11).join("\x7f"))
            pause(400)
        },
        function() {
            historyWas = probe.historyOf(session(ai))
            controlCommandR()
            same(ai.terminal.repliesOnly, true, "⌃⌘R in the terminal: on")
            // A view made again: the one before has gone meanwhile.
            until(function() { view = ai.terminal.repliesView; return ai.terminal.repliesShown && !!view && view.promptBox.activeFocus }, "the view, with the keyboard")
        },
        function() {
            view = ai.terminal.repliesView
            pause(300)
        },
        function() {
            check(probe.historyOf(session(ai)) === historyWas, "nothing typed into the terminal")
            view.promptBox.text = ""
            // ---- ⌃⌘R in a pane it is off for: nothing
            tabsOf(a).currentRootSplitPane().focusPane(shell)
            until(function() { return display(shell).activeFocus }, "the Gemini CLI pane with the keyboard")
        },
        function() {
            historyWas = probe.historyOf(session(shell))
            controlCommandR()
            pause(300)
        },
        function() {
            same(shell.terminal.repliesOnly, false, "⌃⌘R where it is off: nothing on")
            check(probe.historyOf(session(shell)) === historyWas, "and nothing typed")
            tabsOf(a).currentRootSplitPane().focusPane(ai)
            until(function() { return view.promptBox.activeFocus }, "back in the view's box")
        },
        function() {
            // ---- a prompt with pictures in it: each a picture to the tool, in its place
            probe.run(": > ~/.claude/standin-" + aiId + ".input")
            var b = view.promptBox
            b.text = ""
            b.insert(0, "look ")
            b.cursorPosition = b.length
            probe.copyPicture(32, 24)
            commandV()
            b.insert(b.length, "and ")
            var pastedOne = view._pictures[1] || ""
            written = written.concat([pastedOne.substring(0, pastedOne.lastIndexOf("/"))])
            var file = probe.run("cp '" + pastedOne.replace(/'/g, "'\\''") + "' \"$HOME/my shot (2).png\" && printf %s \"$HOME/my shot (2).png\"")
            probe.dragOver(a, t.dropX, t.dropY, ["file://" + encodeURI(file)])
            check(probe.drop(a, t.dropX, t.dropY) !== 0, "a picture's file dropped")
            b.insert(b.length, "now")
            same(b.text, "look [Image #1] and [Image #2] now", "a pasted picture's mark and a dropped one's, among words")
            sentPictures = [pastedOne, file]
            same(view._pictures[2], file, "the dropped one's, its file")
            probe.key(a, Qt.Key_Return)
            same(b.text, "", "sent")
            until(function() { return /\n$/.test(standinRead()) }, "Return, at the end")
        },
        function() {
            same(standinRead(), pasted("look ") + pasted(escaped(sentPictures[0])) + "<taken 1>" + pasted(" and ")
                                + pasted(escaped(sentPictures[1])) + "<taken 2>" + pasted(" now") + "\n",
                 "each picture a paste of its path alone, escaped, in its place; what follows after the tool drew its mark")
        },
        function() {
            until(function() { var d = drawn(view); return d.indexOf("you: look [Image #1] and [Image #2] now") >= 0
                                && d.indexOf("ai: Answer 9: look [Image #1] and [Image #2] now") >= 0 }, "the turn, with the tool's marks")
        },
        function() {
            for (var i = 0; i < written.length; i++) probe.run("rm -rf '" + written[i].replace(/'/g, "'\\''") + "'")
            probe.run("rm -f \"$HOME/my shot (2).png\"")
        },
        function() {
            // ---- a card's menu, at a right click: Copy and Translate of all of it, and Pin
            same(view.translator, translationPopover, "Translate: the system's popover")
            view.translator = t.translatorStandIn
            view.scrollToEnd(false)
            contextClick(cardOf(lastAnswer))
            until(function() { return menuShown() !== "" }, "a right click on an answer: its menu")
        },
        function() {
            same(menuShown(), "Copy | Translate | - | Pin", "Copy, Translate and Pin")
            probe.clearClipboard()
            choose("Copy")
            until(function() { return probe.clipboardText() === lastAnswer }, "Copy: the card's text on the clipboard")
        },
        function() {
            contextClick(cardOf(lastAnswer))
            until(function() { return menuShown() !== "" }, "its menu again")
        },
        function() {
            choose("Translate")
            until(function() { return t.translatorStandIn.asked.join(" | ") === lastAnswer }, "Translate: the card's text, to the popover")
        },
        function() {
            // ---- a Control-click on a prompt: the same; Pin
            contextClick(cardOf(lastPrompt), true)
            until(function() { return menuShown() !== "" }, "a Control-click on a prompt: its menu")
        },
        function() {
            same(menuShown(), "Copy | Translate | - | Pin", "the same on a prompt")
            same(pinsCount(), "none", "no pins: none in the pane header")
            choose("Pin")
            until(function() { return pinMarked(lastPrompt) }, "pinned: a pin on the card")
        },
        function() {
            same(pinsCount(), "1", "the pane header: a pin, 1")
            var pin = ai.terminal.repliesPins[0]
            same(pin.text + " / " + pin.mine, lastPrompt + " / true", "its words kept with it")
            check(!pinMarked(lastAnswer), "no pin on the answer")
            contextClick(cardOf(lastPrompt))
            until(function() { return menuShown() !== "" }, "its menu again")
        },
        function() {
            same(menuShown(), "Copy | Translate | - | Unpin", "pinned: Unpin")
            choose("Unpin")
            until(function() { return !pinMarked(lastPrompt) }, "unpinned: the pin gone from the card")
        },
        function() {
            same(pinsCount(), "none", "and from the pane header, with none left")
            contextClick(cardOf(lastPrompt))
            until(function() { return menuShown() !== "" }, "its menu again")
        },
        function() {
            // What is chosen in the Mac's menu comes a moment later.
            choose("Pin")
            until(function() { return pinMarked(lastPrompt) }, "pinned again")
        },
        function() {
            contextClick(cardOf(lastAnswer))
            until(function() { return menuShown() !== "" }, "the answer's menu")
        },
        function() {
            choose("Pin")
            until(function() { return pinsCount() === "2" && pinMarked(lastAnswer) && pinMarked(lastPrompt) }, "both pinned: 2")
        },
        function() {
            // ---- text picked in a card: a word, with a double click; Copy and Translate of it
            var b = bodyOf(lastAnswer)
            var p = b.mapToItem(null, 6, b.height / 2)
            probe.clickInView(a, p.x, p.y, false, 0, 2)
            until(function() { return b.selectedText === "Answer" }, "a double click on a word: the word picked")
        },
        function() {
            probe.clearClipboard()
            check(probe.shortcut(a, StandardKey.Copy), "⌘C taken")
            until(function() { return probe.clipboardText() === "Answer" }, "⌘C: the word on the clipboard")
        },
        function() {
            probe.clearClipboard()
            contextClick(cardOf(lastAnswer))
            until(function() { return menuShown() !== "" }, "a right click over it: the card's menu")
        },
        function() {
            same(menuShown(), "Copy | Translate | - | Unpin", "Copy, Translate and Unpin")
            choose("Copy")
            until(function() { return probe.clipboardText() === "Answer" }, "Copy: what is picked, not all of the card")
        },
        function() {
            same(bodyOf(lastAnswer).selectedText, "Answer", "still picked")
            contextClick(cardOf(lastAnswer))
            until(function() { return menuShown() !== "" }, "its menu again")
        },
        function() {
            choose("Translate")
            until(function() { return t.translatorStandIn.asked[t.translatorStandIn.asked.length - 1] === "Answer" }, "Translate: what is picked")
        },
        function() {
            var b = bodyOf(lastAnswer)
            var p = b.mapToItem(null, 6, b.height / 2)
            probe.clickInView(a, p.x, p.y, false, 0, 3)
            pause(200)
        },
        function() {
            same(bodyOf(lastAnswer).selectedText, lastAnswer, "a triple click: all of its text picked")
            bodyOf(lastAnswer).deselect()
            // ---- a prompt sent, its turn not read yet: no place to pin it by
            view.sentPrompts.append({ text: "a prompt on its way", after: 1e12, since: Date.now(), queued: false, wasQueued: false, leftAt: 0, command: false })
            view.scrollToEnd(false)
            until(function() { var c = cardOf("a prompt on its way"); return !!c && topOf(laidOut(c)) >= topOf(view.feed) && bottomOf(c) <= bottomOf(view.feed) }, "a prompt sent shows")
        },
        function() {
            contextClick(cardOf("a prompt on its way"))
            until(function() { return menuShown() !== "" }, "its menu")
        },
        function() {
            same(menuShown(), "Copy | Translate", "Copy and Translate, no Pin")
            choose("Copy")
            view.sentPrompts.clear()
            until(function() { return probe.clipboardText() === "a prompt on its way" }, "Copy: its text")
        },
        function() {
            // ---- pins in the pane header: a third, from far up; the list
            view.feed.contentY = 0
            until(function() { return !!cardOf("first question") && topOf(cardOf("first question")) >= 0 }, "the first prompt in sight")
        },
        function() {
            contextClick(cardOf("first question"))
            until(function() { return menuShown() !== "" }, "its menu")
        },
        function() {
            choose("Pin")
            until(function() { return pinsCount() === "3" }, "3 pinned")
        },
        function() {
            view.scrollToEnd(false)
            clickItem(a, pinsOf(ai))
            until(function() { return pinRows().length === 3 }, "a click on the header's pin: the list of them")
        },
        function() {
            same(rowWords(), [lastPrompt, lastAnswer, "first question"].join(" | "), "each one's words, the oldest first")
            same(probe.windowOf(pinsList()), a, "in the pane's window")
            clickItem(a, pinRows()[2])
            until(function() { return !pinsList() && seenAtTop("first question") }, "a row clicked: the list closed, its card at the top")
        },
        function() {
            check(sameColor(cardOf("first question").border.color, view._boxFocusEdge), "its edge lit a moment")
            // ---- from the list with the view off: on, and there
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "the view off")
        },
        function() {
            clickItem(a, pinsOf(ai))
            until(function() { return pinRows().length === 3 }, "the list")
        },
        function() {
            clickItem(a, pinRows()[2])
            until(function() { return ai.terminal.repliesShown && !!ai.terminal.repliesView }, "a row clicked: the view on")
        },
        function() {
            view = ai.terminal.repliesView
            until(function() { return seenAtTop("first question") }, "its card at the top, once read")
        },
        function() {
            check(pinMarked("first question") && pinMarked(lastPrompt), "the pins still on their cards")
            // ---- Unpin in the list, and Unpin All
            clickItem(a, pinsOf(ai))
            until(function() { return pinRows().length === 3 }, "the list")
        },
        function() {
            clickItem(a, named(pinRows()[0], "panePinUnpin"))
            until(function() { return pinRows().length === 2 && pinsCount() === "2" }, "Unpin: its row gone, 2 in the header")
        },
        function() {
            same(rowWords(), [lastAnswer, "first question"].join(" | "), "the others left")
            view.scrollToEnd(false)
            until(function() { return !!bubbleOf(lastPrompt) && !pinMarked(lastPrompt) && pinMarked(lastAnswer) }, "its card's pin gone, the other's kept")
        },
        function() {
            clickItem(a, named(pinsPopup().contentItem, "panePinsUnpinAll"))
            until(function() { return !pinsList() && pinsCount() === "none" }, "Unpin All: the list closed, the header's pin gone")
        },
        function() {
            check(!pinMarked(lastAnswer), "no pin on any card")
            same(ai.terminal.repliesPins.length, 0, "none kept")
            // The system's popover, for real: it opens over the view.
            check(translationPopover.available, "the system's translation popover, on this Mac")
            check(translationPopover.show("Bonjour", view, 40, 40), "it opens, over the view")
        },
        function() {
            // ---- the tool gone: the view too
            session(ai).sendText("\u0003")
            until(function() { return !ai.terminal.aiRunning && !ai.terminal.repliesOnly && display(ai).enabled }, "the tool quit: the terminal back")
        }
    ]
}
