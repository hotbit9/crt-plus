// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A selected card of a pane's Chat View copied says so: its Copy tool a
// checkmark, in the look's accent, at once, its words "Copied" beside it,
// shown with the pointer on it or not, VoiceOver's name "Copied" too; a
// moment later, about a second and a half, Copy again, the checkmark fading
// out and Copy in, at once with Reduce Motion. So with a click on Copy, ⌘C
// with nothing picked in the card, ⌘C with some of its text picked, and its
// menu's Copy (kept from the Mac's screen, MOVETAB_MENUS); for a reply, a
// prompt of the person's ("Copied" left of it, as its tools are), and a
// reply with a table, its cell's text picked. Another card selected ends it. Drawn into PICTURES, when set, with "Copied" shown. The cards are
// put into the view as its reads of a transcript put them; its AI tool is
// ai-standin.zsh, which nothing is sent to. The clipboard is the harness's
// own. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "77777777-aaaa-4bbb-8ccc-dddddddddddd"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    property var view: null
    property real copiedAt: 0
    // The tool watched as its `done` turned on, and off: its symbol's
    // opacity then (`on`, `off`), when it turned off (`offAt`), when its
    // symbol began to fade (`fadeAt`) and was whole again (`backAt`).
    property var shownAt: ({})
    property var watched: null
    property string picked: ""

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }

    // ---- the cards' texts, synthetic
    readonly property var vocabulary: ["the", "pane", "keeps", "its", "session", "while", "a", "reply", "is", "read",
                                       "again", "and", "every", "card", "shows", "what", "was", "said", "about", "code"]
    function words(n, seed) {
        var out = []
        for (var i = 0; i < n; i++) out.push(vocabulary[(i * 7 + (seed || 0) * 3 + Math.floor(i / 5)) % vocabulary.length])
        return out.join(" ")
    }
    readonly property string replyText: words(120, 1) + "."
    readonly property string promptText: words(24, 2) + "?"
    readonly property string tableText: "The two:\n\n| Name | Kind |\n|---|---|\n| alpha | first one |\n| beta | second |\n\nThat is all."
    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function bubbleOf(text) {
        return all(view, function(i) { return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer") && i.visible && i.text === text }, true)[0] || null
    }
    function bodyOf(text) { return named(bubbleOf(text), "repliesBody") }
    function copyOf(text) { return named(named(bubbleOf(text), "repliesCardTools"), "repliesToolCopy") }
    function symbolOf(tool) { return all(tool, function(i) { return i.source !== undefined && String(i.source).indexOf("image://sfsymbol/") === 0 }, true)[0] || null }
    function cellOf(text, row, column) {
        return all(bubbleOf(text), function(i) { return i.objectName === "repliesCell" && i.row === row && i.column === column }, true)[0] || null
    }
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    function clickAt(item, x, y) {
        var p = laidOut(item).mapToItem(null, x, y)
        probe.clickInView(a, p.x, p.y, false, 0, 1)
    }
    function clickMiddle(item) { clickAt(item, item.width / 2, item.height / 2) }
    /// The pointer moved onto the middle of `item`, from a little left of it.
    function moveOnto(item) {
        var c = laidOut(item).mapToItem(null, item.width / 2, item.height / 2)
        for (var i = 4; i >= 0; i--) probe.mouse(a, 1, c.x - i * 6, c.y)
    }
    /// A tool's own words (CardTool's sideTip).
    function tipOf(item) {
        for (var i = 0; i < item.data.length; i++)
            if (item.data[i] && item.data[i].objectName === "repliesToolTip") return item.data[i]
        return null
    }
    function tipShown(item) {
        var tip = tipOf(item)
        return !!tip && tip.opened && tip.contentItem.parent.visible
    }
    function windowRoot() { var r = a.contentItem; while (r.parent) r = r.parent; return r }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/copied-" + name + ".png"
        windowRoot().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    /// `tool` watched (shownAt) from now.
    function watch(tool) {
        shownAt = {}
        if (watched === tool) return
        watched = tool
        // A view with no such feedback has neither.
        if (!tool.doneChanged || !tool.symbolOpacityChanged) return
        tool.doneChanged.connect(function() {
            if (watched !== tool) return
            shownAt[tool.done ? "on" : "off"] = tool.symbolOpacity
            if (!tool.done) shownAt.offAt = Date.now()
        })
        tool.symbolOpacityChanged.connect(function() {
            if (watched !== tool) return
            if (tool.symbolOpacity < 1 && shownAt.fadeAt === undefined) shownAt.fadeAt = Date.now()
            if (tool.symbolOpacity === 1 && shownAt.fadeAt !== undefined) shownAt.backAt = Date.now()
        })
    }
    function drawn(tool, symbol, color) {
        var source = String(symbolOf(tool).source)
        return source.indexOf("image://sfsymbol/" + symbol + "?") === 0 && source.indexOf("color=" + String(color).substring(1)) > 0
    }
    /// `text`'s card copied as it should say so: Copy a checkmark at once, in
    /// the accent, "Copied" beside it on `side` with the pointer on it or not.
    function saysCopied(text, side, at) {
        var tool = copyOf(text), tip = tipOf(tool), box = tip.contentItem.parent
        check(tool.done && shownAt.on === 1 && symbolOf(tool).opacity === 1, "Copy a checkmark, at once" + at + ": " + shownAt.on)
        check(drawn(tool, "checkmark", view._boxFocusEdge), "the checkmark drawn, in the accent" + at + ": " + symbolOf(tool).source)
        same(tip.text, "Copied", "its words" + at)
        check(tipShown(tool), "shown" + (tool.hovered ? "" : ", the pointer not on it") + at)
        var p = box.mapToItem(null, 0, 0), q = tool.mapToItem(null, 0, 0)
        check(side === "right" ? p.x > q.x + tool.width : p.x + box.width < q.x,
              "beside it, " + side + at + ": " + Math.round(p.x) + "-" + Math.round(p.x + box.width) + ", the tool "
              + Math.round(q.x) + "-" + Math.round(q.x + tool.width))
        check(Math.abs(p.y + box.height / 2 - (q.y + tool.height / 2)) <= 1, "level with it" + at)
        same(tool.Accessible.name, "Copied", "VoiceOver's name" + at)
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 300\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(false)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            put(1000, -1, true, promptText)
            put(1000, 1001, false, replyText)
            put(2000, -1, true, "And a table?")
            put(2000, 2001, false, tableText)
            until(function() { return !!bubbleOf(replyText) && !!bubbleOf(tableText) && !!cellOf(tableText, 1, 0) }, "the cards")
        },
        function() { view.scrollToEnd(false); pause(300) },

        // ---- a reply: a click on Copy
        function() {
            clickMiddle(bodyOf(replyText))
            until(function() { return view.selectedCard === bubbleOf(replyText).selectKey }, "a reply selected")
        },
        function() {
            var tool = copyOf(replyText)
            check(!tool.done && drawn(tool, "doc.on.doc", view._dimColor) && symbolOf(tool).opacity === 1, "Copy as it is, before")
            same(tool.Accessible.name, "Copy", "VoiceOver's name, before")
            watch(tool)
            probe.clearClipboard()
            clickMiddle(tool)
            t.copiedAt = Date.now()
            until(function() { return probe.clipboardText() === replyText && tipShown(tool) && tipOf(tool).text === "Copied" }, "a click on Copy: copied")
        },
        function() {
            saysCopied(replyText, "right", ", a click on Copy")
            picture("reply")
            pause(200)
        },
        function() { until(function() { return !copyOf(replyText).done }, "a moment later, Copy again") },
        function() {
            var tool = copyOf(replyText), after = shownAt.fadeAt - t.copiedAt
            check(after >= 1300 && after <= 2200, "after about a second and a half, the checkmark fading: " + after + " ms")
            check(shownAt.off === 0, "Copy again with the checkmark faded out: " + shownAt.off)
            check(drawn(tool, "doc.on.doc", view._dimColor), "Copy drawn again, dim")
            until(function() { return shownAt.backAt !== undefined && symbolOf(tool).opacity === 1 }, "faded into Copy")
        },
        function() {
            var out = shownAt.offAt - shownAt.fadeAt, back = shownAt.backAt - shownAt.offAt
            check(out >= 80 && out <= 600, "the checkmark faded out in about 150 ms: " + out + " ms")
            check(back >= 80 && back <= 600, "Copy faded in in about 150 ms: " + back + " ms")
        },
        function() {
            var tool = copyOf(replyText)
            same(tipOf(tool).text, "Copy", "its words Copy again, the pointer still on it")
            same(tool.Accessible.name, "Copy", "VoiceOver's name Copy again")
            same(view.selectedCard, bubbleOf(replyText).selectKey, "still selected")
            // ---- ⌘C, the pointer on the card's text, not on Copy
            moveOnto(bodyOf(replyText))
            until(function() { return !tool.hovered && !tipShown(tool) }, "the pointer off Copy: its words gone")
        },
        function() {
            watch(copyOf(replyText))
            bodyOf(replyText).deselect()
            probe.clearClipboard()
            check(probe.shortcut(a, StandardKey.Copy), "⌘C taken")
            until(function() { return probe.clipboardText() === replyText && tipShown(copyOf(replyText)) }, "⌘C: copied")
        },
        function() {
            check(!copyOf(replyText).hovered, "the pointer not on Copy")
            saysCopied(replyText, "right", ", ⌘C")
            // ---- another card selected: over
            clickMiddle(bodyOf(promptText))
            until(function() { return view.selectedCard === bubbleOf(promptText).selectKey }, "the prompt selected")
        },
        function() {
            check(!copyOf(replyText).done && view.copiedCard === "", "another selected: the reply's Copy no longer says Copied")
            // ---- the person's prompt, ⌘C
            watch(copyOf(promptText))
            bodyOf(promptText).deselect()
            probe.clearClipboard()
            check(probe.shortcut(a, StandardKey.Copy), "⌘C taken")
            until(function() { return probe.clipboardText() === promptText && tipShown(copyOf(promptText)) }, "⌘C on the prompt: copied")
        },
        function() {
            saysCopied(promptText, "left", ", a prompt, ⌘C")
            picture("prompt")
            pause(200)
        },
        // ---- a reply with a table: selected, a cell's text picked, ⌘C
        function() {
            clickMiddle(bodyOf(tableText))
            until(function() { return view.selectedCard === bubbleOf(tableText).selectKey }, "the reply with a table selected")
        },
        function() {
            var x = cellOf(tableText, 1, 1), p = laidOut(x).mapToItem(null, 1, x.height / 2), q = x.mapToItem(null, x.implicitWidth - 1, x.height / 2)
            probe.dragInView(a, p.x, p.y, q.x, q.y, 6)
            until(function() { return x.selectedText !== "" && x.activeFocus }, "a drag in a cell: its text picked")
        },
        function() {
            picked = cellOf(tableText, 1, 1).selectedText
            check(view.selectedCard === bubbleOf(tableText).selectKey, "the card still selected")
            watch(copyOf(tableText))
            probe.clearClipboard()
            check(probe.shortcut(a, StandardKey.Copy), "⌘C taken")
            until(function() { return probe.clipboardText() === picked && tipShown(copyOf(tableText)) }, "⌘C in a cell: what is picked copied")
        },
        function() {
            check(picked.length >= 4 && "first one".indexOf(picked) >= 0, "what was picked: " + JSON.stringify(picked))
            saysCopied(tableText, "right", ", a cell's text, ⌘C")
            picture("table")
            pause(200)
        },
        function() { until(function() { return !copyOf(tableText).done && copyOf(tableText).symbolOpacity === 1 }, "Copy again") },

        // ---- Reduce Motion: Copy back at once
        function() {
            probe.reduceMotion(true)
            clickMiddle(bodyOf(replyText))
            until(function() { return view.selectedCard === bubbleOf(replyText).selectKey }, "the reply selected again")
        },
        function() {
            watch(copyOf(replyText))
            probe.clearClipboard()
            clickMiddle(copyOf(replyText))
            until(function() { return probe.clipboardText() === replyText && copyOf(replyText).done }, "Reduce Motion, a click on Copy: copied")
        },
        function() {
            check(shownAt.on === 1, "a checkmark at once")
            until(function() { return !copyOf(replyText).done }, "Copy again")
        },
        function() {
            var tool = copyOf(replyText)
            check(shownAt.off === 1 && shownAt.fadeAt === undefined && drawn(tool, "doc.on.doc", view._dimColor),
                  "Reduce Motion: Copy at once, no fade: " + shownAt.off + ", " + shownAt.fadeAt)
            probe.reduceMotion(false)
            // ---- its menu's Copy
            watch(copyOf(replyText))
            probe.clearClipboard()
            probe.forgetMenu()
            var p = laidOut(bodyOf(replyText)).mapToItem(null, 20, 10)
            probe.clickInView(a, p.x, p.y, true, 0, 1)
            until(function() { return probe.menuShown().indexOf("Copy") >= 0 }, "its menu")
        },
        function() {
            check(probe.chooseInMenu("Copy"), "the menu's Copy chosen")
            view.cardMenu.dismiss()
            until(function() { return probe.clipboardText() === replyText && tipShown(copyOf(replyText)) }, "its menu's Copy: copied")
        },
        function() {
            same(view.selectedCard, bubbleOf(replyText).selectKey, "still selected")
            saysCopied(replyText, "right", ", its menu's Copy")
        }
    ]
}
