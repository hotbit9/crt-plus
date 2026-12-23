// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The pointer resting on a tool of a selected reply of a pane's Chat View, Copy, Translate, Read Aloud or Pin, shows what it does, not at once
// but after a moment: "Copy", "Translate", "Read Aloud" or "Stop Reading",
// "Pin" or "Unpin", beside the tool and level with it, right of it and of the
// tools beside it where the view has room for them there, else left of them,
// all of it in the window, none of it on a tool, on a fill the card's time and
// text under it do not show through. So in a tab of one pane, where they are
// right of it, and in a split one, whose panes' quarters see the pointer for
// an Option-drag of their edges (SplitPane's edgeGrip) and once kept it from
// all that was under them: the prompt box's buttons said nothing either, nor
// had the terminal beside it the pointer. Its quarters still have it, each
// where it is. The pane at the window's right edge, its tools by its right edge (the
// window as wide as puts them there, its reply as wide as a pane that narrow
// has it): their words left of them, not past it; where the pane is too narrow
// for the tools beside a reply, over its label's line, each tool's on the side
// with room. The box's buttons' words are over them, as they were. The pointer
// is moved as Qt is told of the person's moves; the Mac's own moves reach no
// app that is not in front, which the harness is not. Each of the three looks
// drawn into PICTURES, when set, the window whole, with a tool's words shown,
// in the tab of one pane, the split one, by the edge and the narrow pane. The
// cards are put into the view as its reads of a transcript put them; its AI
// tool is ai-standin.zsh, which nothing is sent to; speech is its stand-in.
// cocoa only.
import QtQuick
import QtQuick.Controls
DashboardDriver {
    id: t
    readonly property string aiId: "99999999-aaaa-4bbb-8ccc-dddddddddddd"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    property var view: null
    property string lookWas: ""
    property real hoveredAt: 0

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }
    readonly property var vocabulary: ["the", "pane", "keeps", "its", "session", "while", "a", "reply", "is", "read",
                                       "again", "and", "every", "card", "shows", "what", "was", "said", "about", "code"]
    function words(n, seed) {
        var out = []
        for (var i = 0; i < n; i++) out.push(vocabulary[(i * 7 + (seed || 0) * 3 + Math.floor(i / 5)) % vocabulary.length])
        return out.join(" ")
    }
    readonly property string longText: words(120, 1) + "."
    readonly property string promptText: words(30, 2) + "?"
    /// The translation popover, stood in for, so Translate is there.
    property QtObject translatorStandIn: QtObject {
        property bool available: true
        function show(text, item, x, y) { return true }
    }
    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function bubble() {
        return all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible && i.text === longText }, true)[0] || null
    }
    function tools() { var b = bubble(); return b ? named(b, "repliesCardTools") : null }
    function tool(name) { var k = tools(); return k ? named(k, "repliesTool" + name) : null }
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    function clickMiddle(item) {
        var p = laidOut(item).mapToItem(null, item.width / 2, item.height / 2)
        probe.clickInView(a, p.x, p.y, false, 0, 1)
    }
    /// The pointer moved onto the middle of `item`, from a little left of it.
    function moveOnto(item) {
        var c = laidOut(item).mapToItem(null, item.width / 2, item.height / 2)
        for (var i = 4; i >= 0; i--) probe.mouse(a, 1, c.x - i * 6, c.y)
    }
    /// Off every tool: onto the reply's text.
    function moveOff() { moveOnto(named(bubble(), "repliesBody")) }
    /// A tool's own words (CardTool's sideTip), else the ones Qt's attached
    /// ToolTip shares.
    function tipOf(item) {
        for (var i = 0; i < item.data.length; i++)
            if (item.data[i] && item.data[i].objectName === "repliesToolTip") return item.data[i]
        return item.ToolTip.toolTip
    }
    function tipShown(item) {
        var tip = tipOf(item)
        return tip.opened && tip.parent === item && tip.contentItem.parent.visible
    }
    /// The words shown for `item`, `words`, over it and in the window.
    function shownAsItShould(item, words, at) {
        var tip = tipOf(item), box = tip.contentItem.parent, p = box.mapToItem(null, 0, 0), q = item.mapToItem(null, 0, 0)
        same(tip.text, words, "its words" + at)
        check(p.x >= 0 && p.y >= 0 && p.x + box.width <= a.width && p.y + box.height <= a.height,
              "all of them in the window" + at + ": " + Math.round(p.x) + "," + Math.round(p.y) + " "
              + Math.round(box.width) + "x" + Math.round(box.height) + " of " + a.width + "x" + a.height)
        check(p.y + box.height <= q.y + 0.5 && p.x < q.x + item.width && p.x + box.width > q.x,
              "over the tool" + at + ": " + Math.round(p.y + box.height) + " / " + Math.round(q.y))
    }
    /// A tool's words, `words`, beside it, level with it, on none of the
    /// tools and in the window: right of them where the view has room for
    /// them there (the popup's margins of 6 left at its edge), else left of
    /// them, in the view.
    function besideAsItShould(item, words, at) {
        var tip = tipOf(item), box = tip.contentItem.parent, p = box.mapToItem(null, 0, 0), q = item.mapToItem(null, 0, 0)
        var v = view.mapToItem(null, 0, 0), margins = 6, k = item.parent, g = k.mapToItem(null, 0, 0)
        same(tip.text, words, "its words" + at)
        check(p.x >= 0 && p.y >= 0 && p.x + box.width <= a.width && p.y + box.height <= a.height,
              "all of them in the window" + at + ": " + Math.round(p.x) + "," + Math.round(p.y) + " "
              + Math.round(box.width) + "x" + Math.round(box.height) + " of " + a.width + "x" + a.height)
        var right = p.x > q.x + item.width, left = p.x + box.width < q.x
        check(Math.abs(p.y + box.height / 2 - (q.y + item.height / 2)) <= 1,
              "level with the tool" + at + ": centers " + (p.y + box.height / 2).toFixed(1) + " / " + (q.y + item.height / 2).toFixed(1))
        var on = k.children.filter(function(c) {
            if (!c.visible || c.tip === undefined) return false
            var c0 = c.mapToItem(null, 0, 0)
            return p.x < c0.x + c.width && p.x + box.width > c0.x && p.y < c0.y + c.height && p.y + box.height > c0.y
        })
        check(on.length === 0, "on none of the tools" + at + ": " + on.map(function(c) { return c.tip }).join(", "))
        // They stand on the card's time or text: nothing of it through them.
        check(tip.background.color.a === 1, "on a fill nothing shows through" + at + ": " + tip.background.color)
        var room = g.x + k.width + 6 + box.width <= v.x + view.width - margins
        check(room ? right : left && p.x >= v.x + margins - 0.5,
              (room ? "right of the tool" : "no room right of it in the view: left of the tool, in the view") + at + ": "
              + Math.round(p.x) + "-" + Math.round(p.x + box.width) + ", the tool " + Math.round(q.x) + "-" + Math.round(q.x + item.width)
              + ", the view " + Math.round(v.x) + "-" + Math.round(v.x + view.width))
        sides.push(right ? "right" : left ? "left" : "on it")
    }
    property var sides: []
    /// The sides the words were on since the last call, all of them `side`.
    function allOn(side, at) {
        var seen = sides
        sides = []
        check(seen.length > 0 && seen.every(function(s) { return s === side }), "their words " + side + " of them" + at + ": " + seen.join(" "))
    }
    /// The pointer onto each of `list` ([name, words]) in turn: nothing
    /// shown at once, its words a moment on, gone once the pointer is off.
    function tipsOf(list, at, find) {
        var out = []
        list.forEach(function(entry) {
            var item = function() { return (find || tool)(entry[0]) }
            out.push(function() { moveOff(); pause(150) })
            out.push(function() {
                check(!tipShown(item()), entry[1] + ": nothing shown before" + at)
                moveOnto(item())
                t.hoveredAt = Date.now()
                pause(250)
            })
            out.push(function() {
                check(item().hovered, entry[1] + ": the tool has the pointer" + at)
                check(!tipShown(item()), entry[1] + ": not at once" + at)
                until(function() { return tipShown(item()) }, entry[1] + ": its words, a moment on" + at)
            })
            out.push(function() {
                check(Date.now() - t.hoveredAt >= 500, entry[1] + ": after a moment, " + (Date.now() - t.hoveredAt) + " ms" + at)
                besideAsItShould(item(), entry[1], ", " + entry[1] + at)
                moveOff()
                until(function() { return !tipShown(item()) }, entry[1] + ": gone with the pointer" + at)
            })
        })
        return out
    }
    readonly property var cardTips: [["Copy", "Copy"], ["Translate", "Translate"], ["Speak", "Read Aloud"], ["Pin", "Pin"]]
    readonly property var looks: ["crtPlus", "profileColors", "profileFont"]
    // The AI tool's pane's look, the pane split off beside it focused or not.
    function pickLook(look) { ai.terminal.repliesLook = look }
    /// The window whole, the tool's words in Qt's overlay over the pane.
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/tips-" + name + ".png", root = a.contentItem
        while (root.parent) root = root.parent
        root.grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    /// Each look drawn as `what`, Copy's words shown; a picture is taken of
    /// the next frame, so nothing changes in the step that asks for it.
    function drawn(what) {
        var out = []
        looks.forEach(function(look) {
            out.push(function() { pickLook(look); moveOff(); pause(300) })
            out.push(function() { moveOnto(tool("Copy")); until(function() { return tipShown(tool("Copy")) }, "Copy's words, " + look + ", " + what) })
            out.push(function() { picture(look + "-" + what); pause(300) })
        })
        return out
    }
    function aiLeaf() { return leaves(a, 0).filter(function(l) { return l.terminal && l.terminal.repliesOnly })[0] || null }
    function grips(leaf) {
        return all(leaf, function(i) { return i.upper !== undefined && i._headerBottom !== undefined && i.option !== undefined })
    }
    /// Steps that make the window narrower, 20 at a time, until the tools
    /// beside the reply stand by the view's right edge, with less room right
    /// of them than Copy's words take (edgeWidth).
    property int edgeWidth: 0
    function toTheEdge() {
        var out = []
        for (var w = 1400; w >= 1120; w -= 20) {
            (function(w) {
                out.push(function() {
                    if (t.edgeWidth !== 0) { pause(1); return }
                    a.width = w
                    view.feed.contentY = 0
                    pause(250)
                })
                out.push(function() {
                    var k = tools()
                    if (t.edgeWidth === 0 && !!k && k.visible && k.outside
                        && view.width - 6 - k.mapToItem(view, k.width, 0).x - 6 < tipOf(tool("Copy")).implicitWidth)
                        t.edgeWidth = w
                    pause(1)
                })
            })(w)
        }
        out.push(function() {
            var k = tools()
            check(t.edgeWidth > 0, "a window that puts the tools by the view's right edge: " + t.edgeWidth + " wide, the pane "
                  + Math.round(ai.width) + ", room right of the tools "
                  + (k ? Math.round(view.width - k.mapToItem(view, k.width, 0).x) : "-"))
            pause(10)
        })
        return out
    }
    // Whether a quarter of the upper (else the lower) half of `leaf` has the pointer.
    function halfHovered(leaf, upper) { return grips(leaf).some(function(g) { return g.upper === upper && g.hovered }) }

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
            pickLook("profileColors")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            view.translator = t.translatorStandIn
            put(1000, -1, true, promptText)
            put(1000, 1001, false, longText)
            until(function() { return !!bubble() }, "the cards")
        },
        function() { view.scrollToEnd(false); pause(300) },
        function() {
            clickMiddle(named(bubble(), "repliesBody"))
            until(function() { return view.selectedCard === view.cardKeyOf(1000, 1001) && tools().visible }, "a reply selected, its tools shown")
        },
        function() { check(tools().outside, "its tools beside it, a pane of the whole window"); pause(10) }
    ].concat(tipsOf(cardTips, ", a tab of one pane"), [
        function() { allOn("right", ", a tab of one pane"); pause(10) }
    ], drawn("one"), [
        function() { pickLook("profileColors"); moveOff(); pause(300) },
        function() {
            // ---- a split tab, the pane at the window's right edge
            ai.split(Qt.Horizontal, undefined, false, true)
            until(function() { return leaves(a, 0).length === 2 && ready(a, 0) && !!aiLeaf() }, "a pane split off before it")
        },
        function() {
            ai = aiLeaf()
            view = ai.terminal.repliesView
            view.scrollToEnd(false)
            pause(300)
        },
        function() {
            var p = ai.mapToItem(null, 0, 0)
            check(p.x > 0 && Math.abs(p.x + ai.width - a.width) <= 1, "the AI tool's pane at the window's right edge: " + Math.round(p.x) + "-" + Math.round(p.x + ai.width))
            check(grips(ai).length === 4 && grips(ai).every(function(g) { return g.visible }), "its quarters there, for an Option-drag of its edges")
            if (view.selectedCard === "") clickMiddle(named(bubble(), "repliesBody"))
            until(function() { return view.selectedCard === view.cardKeyOf(1000, 1001) && tools().visible }, "the reply still selected")
        },
        function() { check(tools().outside, "its tools beside it"); pause(10) }
    ], tipsOf(cardTips, ", a split tab"), [
        function() { say("      their words: " + sides.join(" ")); sides = []; pause(10) },
        function() {
            // ---- the tools that change: Stop Reading, Unpin
            speechStandIn.taken()
            view.readAloud(bubble())
            view.cardAction("pin", view._cardTarget(bubble()))
            until(function() { return bubble().reading && bubble().pinned }, "read aloud and pinned")
        }
    ], tipsOf([["Speak", "Stop Reading"], ["Pin", "Unpin"]], ", a split tab"), [
        function() {
            view.cardAction("unpin", view._cardTarget(bubble()))
            speech.stop("")
            until(function() { return !bubble().reading && !bubble().pinned }, "read no more, unpinned")
        },
        function() {
            // ---- the prompt box's buttons, in the same pane
            var mic = named(view, "repliesMic"), aloud = named(view, "repliesAloud")
            check(mic.visible && mic.tip !== "" && aloud.visible && aloud.tip !== "", "the box's Dictate and Read Aloud: " + mic.tip + ", " + aloud.tip)
            moveOff()
            pause(150)
        },
        function() { moveOnto(named(view, "repliesMic")); until(function() { return tipShown(named(view, "repliesMic")) }, "Dictate's words") },
        function() {
            var mic = named(view, "repliesMic")
            shownAsItShould(mic, mic.tip, ", the box's microphone")
            moveOff()
            pause(150)
        },
        function() { moveOnto(named(view, "repliesAloud")); until(function() { return tipShown(named(view, "repliesAloud")) }, "Read Chat Aloud's words") },
        function() {
            var aloud = named(view, "repliesAloud")
            shownAsItShould(aloud, aloud.tip, ", the box's Read Aloud, by the window's right edge")
            // ---- the terminal beside it has the pointer too, and each quarter its own
            var shell = leaves(a, 0).filter(function(l) { return l !== ai })[0]
            var p = shell.mapToItem(null, shell.width / 2, shell.height / 4)
            probe.mouse(a, 1, p.x - 6, p.y)
            probe.mouse(a, 1, p.x, p.y)
            pause(100)
        },
        function() {
            var shell = leaves(a, 0).filter(function(l) { return l !== ai })[0]
            var mouse = all(shell, function(i) { return i.hoverHotSpotActive !== undefined }, true)[0]
            check(mouse.containsMouse, "the terminal beside it has the pointer")
            check(halfHovered(shell, true) && !halfHovered(shell, false), "its upper half has it, its lower not")
            check(!halfHovered(ai, true) && !halfHovered(ai, false), "nor the other pane's quarters")
            var p = shell.mapToItem(null, shell.width / 2, shell.height * 3 / 4)
            probe.mouse(a, 1, p.x, p.y)
            pause(100)
        },
        function() {
            var shell = leaves(a, 0).filter(function(l) { return l !== ai })[0]
            check(!halfHovered(shell, true) && halfHovered(shell, false), "its lower half has it, its upper not")
            moveOff()
            pause(100)
        },
        function() {
            check(grips(ai).filter(function(g) { return g.hovered }).length === 1, "over the reply, one of its own pane's quarters has it")
            pause(10)
        }
    ], drawn("wide"), [
        function() {
            say("      their words: " + sides.join(" "))
            sides = []
            pickLook("profileColors")
            moveOff()
            pause(300)
        }
    ], toTheEdge(), tipsOf(cardTips, ", by the view's right edge"), [
        function() {
            say("      their words: " + sides.join(" "))
            check(sides.indexOf("left") >= 0, "by the view's right edge, words with no room right of their tool left of it")
            sides = []
            pause(10)
        }
    ], drawn("edge"), [
        function() {
            // ---- a pane too narrow for the tools beside a reply: the window
            // narrower, the pane before it keeping its width
            a.width = 1100
            until(function() { return !!bubble() && ai.width > 250 && ai.width < 420 }, "a narrow pane")
        },
        function() { view.feed.contentY = 0; pause(300) },
        function() { check(!tools().outside && tools().visible, "its tools over its label's line, inside it"); pause(10) }
    ], tipsOf(cardTips, ", a narrow pane"), [
        function() { say("      their words: " + sides.join(" ")); sides = []; pause(10) }
    ], drawn("narrow"), [
        function() {
            moveOff()
            a.width = 1500
            app.appSettings.repliesLook = lookWas
            ai.terminal.repliesLook = ""
            speech.stop("")
        }
    ])
}
