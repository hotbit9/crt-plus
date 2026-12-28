// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What is over a table in a reply in a pane's Chat View (RepliesView's
// TablePart and PartHead): its label and Copy, which copies a picture of the
// whole grid as it is shown, what is scrolled out of sight too. Its menu, for
// a press held on Copy and over the table: Copy Image, Copy Text, each
// row a list, its cells after their column's name, and Copy for Confluence,
// an HTML table with the text's styles, links and alignments, and that list
// for an app that takes only text. In a profile of one phosphor,
// Color left of Copy: on, it shows it in color, as a pane of Cupertino Color
// does, Copy then giving that, and is kept as the view is made again; a
// profile of colors shows it in color with Copy alone. A table narrower than
// what is over it is made as wide. Its AI tool is ai-standin.zsh, sent
// nothing. The clipboard is the harness's own. Drawn into PICTURES, when set.
// cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "7ab1e7ab-1111-4222-8333-444444444444"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    property var plain: null
    readonly property string tableText: "The builds:\n\n| Build | Notes | Time | State |\n|---|:---|---:|:---:|\n"
        + "| **74** | See [the page](https://example.com/a?b=1&c=2) | 12 s | `ok` |\n"
        + "| 75 | A < B & *more* | 9 s | ~~late~~ |\n| 76 | | 11 s | Done |"
    readonly property string list: "Build: 74\n\u2022 Notes: See the page (https://example.com/a?b=1&c=2)\n\u2022 Time: 12 s\n\u2022 State: ok\n\n"
        + "Build: 75\n\u2022 Notes: A < B & more\n\u2022 Time: 9 s\n\u2022 State: late\n\nBuild: 76\n\u2022 Time: 11 s\n\u2022 State: Done"
    readonly property string toRight: " style=\"text-align: right\""
    readonly property string toCenter: " style=\"text-align: center\""
    readonly property string html: "<table><thead><tr><th>Build</th><th>Notes</th><th" + toRight + ">Time</th><th" + toCenter + ">State</th></tr></thead><tbody>"
        + "<tr><td><strong>74</strong></td><td>See <a href=\"https://example.com/a?b=1&amp;c=2\">the page</a></td><td" + toRight + ">12 s</td><td" + toCenter + "><code>ok</code></td></tr>"
        + "<tr><td>75</td><td>A &lt; B &amp; <em>more</em></td><td" + toRight + ">9 s</td><td" + toCenter + "><s>late</s></td></tr>"
        + "<tr><td>76</td><td></td><td" + toRight + ">11 s</td><td" + toCenter + ">Done</td></tr></tbody></table>"
    readonly property string tinyText: "Tiny:\n\n| a | b |\n|---|---|\n| 1 | 2 |"
    readonly property string wideText: "Wide:\n\n| Page | Address | More |\n|---|---|---|\n| Home | " + "https://example.com/" + "long-".repeat(40)
        + " | " + "wide-".repeat(40) + " |"

    function bubbleOf(text) { return all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible && i.text === text }, true)[0] || null }
    function tableOf(text) { return named(bubbleOf(text), "repliesTable") }
    function toolOf(text, name) { return named(tableOf(text), "repliesTable" + name) }
    function shownIn(item) { return !!item && item.visible && item.width > 0 && item.parent.visible }
    function put(at, text) {
        view._put({ at: at, replyAt: 1, mine: false, sender: "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function bringIn(text) {
        view.following = false
        var y = laidOut(bubbleOf(text)).mapToItem(view.feed.contentItem, 0, 0).y
        view.feed.contentY = Math.max(0, Math.min(view.feed.contentHeight - view.feed.height, y - 20))
    }
    function clickMiddle(item, right) {
        var p = laidOut(item).mapToItem(null, item.width / 2, item.height / 2)
        probe.forgetMenu()
        probe.clickInView(a, p.x, p.y, right === true, 0, 1)
    }
    function chromaOf(c) { return Math.max(c[0], c[1], c[2]) - Math.min(c[0], c[1], c[2]) }
    function picture(name) {
        if (pictures === "") return
        var r = a.contentItem, path = pictures + "/tabletools-" + name + ".png"
        while (r.parent) r = r.parent
        r.grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    function copied() { return probe.clipboardPicture("public.png").width > 0 }
    /// The picture on the clipboard: the whole grid of `text`'s table, its
    /// header's fill and its card's where they are shown.
    function pictureAs(text, at) {
        var part = tableOf(text), png = probe.clipboardPicture("public.png"), grid = part.fit.width
        say("      " + at + ": " + png.width + "x" + png.height + " px, " + png.pointWidth + "x" + png.pointHeight + " pt, a grid "
            + Math.round(grid) + " wide")
        check(Math.abs(png.pointWidth - grid) <= 1, at + ": as wide as the whole grid")
        check(png.width >= Math.floor(Math.min(grid * a.screen.devicePixelRatio, 7000)), at + ": as sharp as the screen")
        check(!png.alpha, at + ": with no alpha")
        var bytes = new Uint8Array(png.pixels), scale = png.width / png.pointWidth
        function pixel(x, y) {
            var i = 4 * (Math.round(y * scale) * png.width + Math.round(x * scale))
            return [bytes[i + 2], bytes[i + 1], bytes[i]]
        }
        var head = pixel(4, 3), row = pixel(4, named(part, "repliesTableHead").height + 5)
        check(apart(head, rgb(part.headColor)) <= 3, at + ": its header's fill as shown: " + head + " / " + rgb(part.headColor))
        check(apart(row, rgb(part._cardColor)) <= 3, at + ": its rows' ground as shown: " + row + " / " + rgb(part._cardColor))
        check(toolOf(text, "Copy").symbol === "checkmark" && toolOf(text, "Copied").visible, at + ": Copy says Copied")
        return head
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1200; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 60000 0\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            put(100, tableText)
            put(200, tinyText)
            put(300, wideText)
            until(function() { return !!tableOf(tableText) && !!tableOf(tinyText) && !!tableOf(wideText) }, "three tables")
        },
        // With no effects: its pictures' colors are the cards' own.
        function() { loadProfile("CRT Plus"); until(function() { return !view._tube }, "CRT Plus, no effects") },
        function() { bringIn(tableText); pause(400) },
        function() {
            // ---- one phosphor: its label, Color and Copy
            check(shownIn(toolOf(tableText, "Color")) && shownIn(toolOf(tableText, "Copy")),
                  "Color and Copy over it")
            check(!toolOf(tableText, "Color").on, "Color off at first")
            same(toolOf(tableText, "Label").text, "Table", "its label")
            var tiny = tableOf(tinyText), label = toolOf(tinyText, "Label")
            check(tiny.fit.width === tiny.width && tiny.width >= view._partHeadWidth("Table") - 1 && label.width >= label.implicitWidth,
                  "a small table as wide as what is over it: " + Math.round(tiny.width) + " / " + Math.round(view._partHeadWidth("Table")))
            check(!tableOf(tableText)._hued, "in tones of its text")
            picture("default")
            probe.clearClipboard()
            clickMiddle(toolOf(tableText, "Copy"))
            until(copied, "Color off: Copy, a picture")
        },
        function() {
            plain = pictureAs(tableText, "Color off")
            same(probe.clipboardText(), "", "no text with it")
            // ---- its menu
            clickMiddle(named(tableOf(tableText), "repliesCell"), true)
            until(function() { return probe.menuShown().length > 0 }, "the menu over it")
        },
        function() {
            var items = probe.menuShown().filter(function(i) { return i !== "Translate Message" })
            same(items.join("|"), "Copy Image|Copy Text|Copy for Confluence|-|Copy Message|-|Pin Message",
                 "the table's items first, then its card's, which say so")
            check(probe.chooseInMenu("Copy Text"), "Copy Text chosen")
            until(function() { return probe.clipboardText() !== "" }, "text on the clipboard")
        },
        function() {
            same(probe.clipboardText(), list, "each row a list")
            same(probe.clipboardHtml(), "", "no HTML with it")
            // ---- a press held on Copy: the table's items alone
            var copy = toolOf(tableText, "Copy")
            probe.forgetMenu()
            copy.menuWanted()
            until(function() { return probe.menuShown().length > 0 }, "Copy's menu")
        },
        function() {
            same(probe.menuShown().join("|"), "Copy Image|Copy Text|Copy for Confluence", "the table's alone")
            check(probe.chooseInMenu("Copy for Confluence"), "Copy for Confluence chosen")
            until(function() { return probe.clipboardHtml() !== "" }, "HTML on the clipboard")
        },
        function() {
            var got = probe.clipboardHtml()
            check(got.indexOf(html) >= 0, "an HTML table: " + got)
            same(probe.clipboardText(), list, "the list with it")
            // ---- Color
            clickMiddle(toolOf(tableText, "Color"))
            until(function() { return tableOf(tableText)._shownColor }, "Color: in color")
        },
        function() { pause(300) },
        function() {
            var part = tableOf(tableText)
            check(part._hued && chromaOf(rgb(part.headColor)) >= 15, "Color: its header on a fill of a hue: " + rgb(part.headColor))
            check(!tableOf(tinyText)._shownColor, "the others as they were")
            picture("color")
            probe.clearClipboard()
            clickMiddle(toolOf(tableText, "Copy"))
            until(copied, "Color: Copy, a picture")
        },
        function() {
            check(apart(pictureAs(tableText, "Color"), plain) > 10, "Color: another picture than with it off")
            // ---- off again, then on
            clickMiddle(toolOf(tableText, "Color"))
            until(function() { return !tableOf(tableText)._shownColor && !toolOf(tableText, "Color").on }, "a second click: off")
        },
        function() {
            clickMiddle(toolOf(tableText, "Color"))
            until(function() { return tableOf(tableText)._shownColor }, "on again")
        },
        function() {
            // ---- kept as the view is made again
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "the terminal")
        },
        function() {
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "Chat View again")
        },
        function() {
            if (!bubbleOf(tableText)) { put(100, tableText); put(200, tinyText); put(300, wideText) }
            until(function() { return !!tableOf(tableText) && !!tableOf(wideText) }, "the tables again")
        },
        function() {
            check(tableOf(tableText)._shownColor, "still in color")
            bringIn(wideText)
            pause(400)
        },
        function() {
            // ---- one scrolled: whole in the picture
            check(tableOf(wideText).fit.scrolls, "a table too wide, scrolled")
            probe.clearClipboard()
            clickMiddle(toolOf(wideText, "Copy"))
            until(copied, "a scrolled one: Copy, a picture")
        },
        function() {
            pictureAs(wideText, "Scrolled")
            // ---- a profile of colors: in color, Copy alone
            loadProfile("Cupertino Color")
            until(function() { return !shownIn(toolOf(tableText, "Color")) }, "Cupertino Color: Copy alone")
        },
        function() { bringIn(tableText); pause(400) },
        function() {
            check(tableOf(tableText)._hued && tableOf(tinyText)._hued && !tableOf(tinyText)._shownColor, "Cupertino Color: each in its colors")
            picture("cupertino")
            probe.clearClipboard()
            clickMiddle(toolOf(tableText, "Copy"))
            until(copied, "Cupertino Color: Copy, a picture")
        },
        function() { pictureAs(tableText, "Cupertino Color") }
    ]
}
