// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's Chat View, its look and its text size, from where the person is
// in it. A right click between its cards, or a Control-click there, opens its
// menu: Pane > Chat View Look's three looks, the one in use ticked, then
// View's Zoom In, Zoom Out and Actual Text Size, with their keys; what is
// picked there does what the menu bar's does, to that pane, though another
// one had the focus. A right click on a card still opens the card's own menu.
// A trackpad's pinch zooms the text as the fingers spread or close, by as
// much, within the sizes Zoom In and Zoom Out keep to; the wheel with Command
// held zooms it a step a notch, a trackpad's scroll with Command held by as
// much as it goes, the scroll it goes on with after zooming nothing; none of
// them scrolls the feed, and the text under the pointer or the fingers stays
// there. The wheel and a trackpad's scroll with no key still scroll the feed,
// and zoom nothing; a pinch over another pane does nothing to the view. The
// size is the pane's: the view shown again has it.
//
// A pinch and a wheel are handed to Qt as Qt's view hands them on from the
// Mac's events (Probe.pinchInView, wheelInView): a magnify event cannot be
// made, and a wheel event made from a CGEvent has no window to read its point
// from.
import QtQuick
import QtQuick.Controls
DashboardDriver {
    id: t
    readonly property string aiId: "99999999-aaaa-4bbb-8ccc-dddddddddddd"
    readonly property var looks: ["crtPlus", "profileColors", "profileFont"]
    readonly property var lookTitles: ["Standard", "Profile Colors", "Profile Colors and Font"]
    property var ai: null
    property var shell: null
    property var view: null
    property string lookWas: ""
    property real size0: 0
    property real y0: 0
    property int moves: 0
    property var anchor: null

    Connections {
        target: t.view ? t.view.feed : null
        function onMovementStarted() { t.moves++ }
    }

    readonly property var vocabulary: ["the", "pane", "keeps", "its", "session", "while", "a", "reply", "is", "read",
                                       "again", "and", "every", "card", "shows", "what", "was", "said", "about", "code"]
    function words(n, seed) {
        var out = []
        for (var i = 0; i < n; i++) out.push(vocabulary[(i * 7 + seed * 3 + Math.floor(i / 5)) % vocabulary.length])
        return out.join(" ")
    }
    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    /// The cards' texts the view shows, top to bottom.
    function cards() {
        var out = all(view, function(i) { return (i.objectName === "repliesAnswer" || i.objectName === "repliesYou") && i.visible }, false)
        out.sort(function(x, y) { return x.mapToItem(view, 0, 0).y - y.mapToItem(view, 0, 0).y })
        return out
    }
    function pickLook(look) { a.paneActions.repliesLookActions[looks.indexOf(look)].trigger() }
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    /// The size Zoom In and Zoom Out give the view `steps` from its own.
    function sizeAt(steps) {
        return view._round(Math.max(view._smallest, Math.min(view._largest, view._ownSize * Math.pow(1.1, steps))))
    }
    /// A point of the window between two cards the feed shows, in its
    /// middle: on neither.
    function gap() {
        var c = cards(), f = view.feed
        for (var i = 0; i + 1 < c.length; i++) {
            var bottom = c[i].mapToItem(f, 0, c[i].height).y, next = c[i + 1].mapToItem(f, 0, 0).y
            if (bottom > 20 && next < f.height - 60 && next - bottom >= 6) {
                var p = f.mapToItem(null, f.width / 2, (bottom + next) / 2)
                return { x: p.x, y: p.y }
            }
        }
        return null
    }
    /// The card nearest the feed's middle, whole in sight.
    function middleCard() {
        var f = view.feed, best = null
        cards().forEach(function(b) {
            var top = b.mapToItem(f, 0, 0).y
            if (top > 30 && top + b.height < f.height - 30
                && (!best || Math.abs(top - f.height / 2) < Math.abs(best.mapToItem(f, 0, 0).y - f.height / 2)))
                best = b
        })
        return best
    }
    function pointOn(card, at) { var p = card.mapToItem(null, card.width / 2, card.height * at); return { x: p.x, y: p.y } }
    /// The text under the point remembered (anchor): how far it has moved in
    /// the window since.
    function anchorMoved() { return Math.abs(pointOn(laidOut(anchor.card), anchor.at).y - anchor.y) }
    function remember(at) {
        var c = laidOut(middleCard())
        var p = pointOn(c, at)
        anchor = { card: c, at: at, x: p.x, y: p.y }
    }
    function openMenuAt(p, right) {
        probe.forgetMenu()
        probe.clickInView(a, p.x, p.y, right, right ? 0 : 1, 1)
    }
    function menuRows() { return probe.menuShown().join(" | ") }
    function ticks() { var rows = probe.submenuShown("Chat View Look"); return lookTitles.map(function(title) { return rows.indexOf(title + " (on)") >= 0 }).join(" ") }
    function keysOf(title) { var m = probe.menuItemOf(title); return m.key + "/" + m.held }
    /// The view's menu: its look and its pane's profile (named) as
    /// submenus, then its text size.
    function viewMenuRows() {
        var list = app.appSettings.profilesList, i = ai.terminal.profileSettings.currentProfileIndex
        return "Chat View Look | Profile: " + list.get(i).text + " | - | Zoom In | Zoom Out | Actual Text Size"
    }
    function middleOfFeed() { var f = view.feed; middle = f.mapToItem(null, 0, 0); f.contentY = Math.max(0, f.contentHeight - f.height) / 2 }
    property var middle: null

    steps: [
        function() { a = app.windows[0]; a.width = 1400; a.height = 820; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 300\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() { ai.split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it") },
        function() {
            ai = leaves(a, 0)[0]
            shell = leaves(a, 0)[1]
            probe.reduceMotion(true)
            lookWas = app.appSettings.repliesLook
            pickLook("profileColors")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            for (var i = 0; i < 9; i++) {
                put(1000 + 10 * i, -1, true, words(8 + i, i))
                put(1000 + 10 * i, 1001 + 10 * i, false, words(40 + 9 * i, i + 1) + ".")
            }
            until(function() { return cards().length === 18 && view.feed.contentHeight > view.feed.height * 2 }, "cards, more than the feed shows")
        },
        function() {
            view.scrollToEnd(false)
            ai._rootPane().focusPane(shell)
            until(function() { return shell.isFocused && !ai.isFocused }, "the shell beside it focused")
        },
        function() { pause(300) },
        // ---- the view's menu
        function() {
            size0 = view.textSize
            same(size0, sizeAt(0), "the view at its own size")
            var g = gap()
            check(!!g, "a gap between two cards")
            openMenuAt(g, true)
            pause(300)
        },
        function() {
            same(menuRows(), viewMenuRows(), "a right click between the cards: the view's menu")
            same(ticks(), "false true false", "the look in use ticked")
            same(keysOf("Zoom In") + " " + keysOf("Zoom Out") + " " + keysOf("Actual Text Size"), "+/8 -/8 0/8",
                 "Zoom In ⌘+, Zoom Out ⌘−, Actual Text Size ⌘0")
            check(ai.isFocused && !shell.isFocused, "its pane focused by the click")
            check(probe.chooseInSubmenu("Chat View Look", "Profile Colors and Font"), "Profile Colors and Font picked")
            pause(200)
        },
        function() {
            same(ai.terminal.repliesLook, "profileFont", "the look picked in the menu: the pane's")
            ai._rootPane().focusPane(shell)
            openMenuAt(gap(), false)
            pause(300)
        },
        function() {
            same(menuRows(), viewMenuRows(), "a Control-click between the cards: the view's menu")
            same(ticks(), "false false true", "the look picked, ticked")
            check(probe.chooseInSubmenu("Chat View Look", "Profile Colors"), "Profile Colors picked")
            pause(200)
        },
        function() {
            same(ai.terminal.repliesLook, "profileColors", "and back")
            same(view.textSize, size0, "the size it had in that look")
            ai._rootPane().focusPane(shell)
            openMenuAt(gap(), true)
            pause(300)
        },
        function() { check(probe.chooseInMenu("Zoom In"), "Zoom In picked"); pause(200) },
        function() {
            same(view.textSize, sizeAt(1), "a step larger, in the pane the menu was opened in, the other one focused before")
            openMenuAt(gap(), true)
            pause(300)
        },
        function() { check(probe.chooseInMenu("Zoom In"), "Zoom In again"); pause(200) },
        function() { same(view.textSize, sizeAt(2), "two steps"); openMenuAt(gap(), true); pause(300) },
        function() { check(probe.chooseInMenu("Zoom Out"), "Zoom Out picked"); pause(200) },
        function() { same(view.textSize, sizeAt(1), "one step back"); openMenuAt(gap(), true); pause(300) },
        function() { check(probe.chooseInMenu("Actual Text Size"), "Actual Text Size picked"); pause(200) },
        function() {
            same(view.textSize, size0, "at its own size again")
            openMenuAt(pointOn(laidOut(middleCard()), 0.5), true)
            pause(300)
        },
        function() { same(probe.menuShown()[0], "Copy", "a right click on a card: the card's menu, " + menuRows()); pause(10) },
        // ---- a pinch
        function() { middleOfFeed(); pause(300) },
        function() {
            check(!view.following, "the feed scrolled up from its end")
            remember(0.4)
            moves = 0
            probe.pinchInView(a, anchor.x, anchor.y, [0.1, 0.1, 0.1])
            pause(300)
        },
        function() {
            same(view.textSize, view._round(Math.min(view._largest, view._ownSize * 1.331)),
                 "a pinch out by a third: the text a third larger, " + size0 + " to " + view.textSize)
            check(Math.abs(view.terminal.repliesZoom - Math.log(1.331) / Math.log(1.1)) < 0.01,
                  "as many steps as that, in between: " + view.terminal.repliesZoom.toFixed(3))
            check(anchorMoved() <= 2, "what the fingers were on still under them: moved " + anchorMoved().toFixed(1) + " px")
            same(moves, 0, "the feed not scrolled by the person")
            probe.pinchInView(a, anchor.x, anchor.y, [1, 1, 1, 1])
            pause(300)
        },
        function() {
            same(view.textSize, view._largest, "a wide pinch: no larger than Zoom In goes, " + view._largest)
            probe.pinchInView(a, anchor.x, anchor.y, [-0.2])
            pause(200)
        },
        function() {
            same(view.textSize, view._round(view._largest * 0.8), "closing from there takes at once: none of the pinch past the largest kept")
            probe.pinchInView(a, anchor.x, anchor.y, [-0.5, -0.5, -0.5, -0.5])
            pause(300)
        },
        function() {
            same(view.textSize, view._smallest, "a narrow pinch: no smaller than Zoom Out goes, " + view._smallest)
            view.actualSize()
            pause(300)
        },
        function() {
            var p = shell.mapToItem(null, shell.width / 2, shell.height / 2)
            probe.pinchInView(a, p.x, p.y, [0.3, 0.3])
            pause(200)
        },
        function() {
            same(view.textSize, size0, "a pinch over the shell beside it: the view as it was")
            middleOfFeed()
            pause(300)
        },
        // ---- the wheel with Command held
        function() {
            remember(0.6)
            moves = 0
            probe.wheelInView(a, anchor.x, anchor.y, 1, 8, false)
            pause(400)
        },
        function() {
            same(view.textSize, sizeAt(1), "a notch up with Command: a step larger, as Zoom In")
            same(moves, 0, "the feed not scrolled")
            check(anchorMoved() <= 2, "what the pointer was on still under it: moved " + anchorMoved().toFixed(1) + " px")
            probe.wheelInView(a, anchor.x, anchor.y, -2, 8, false)
            pause(400)
        },
        function() {
            same(view.textSize, sizeAt(-1), "two notches down: two steps smaller")
            same(moves, 0, "the feed not scrolled")
            check(anchorMoved() <= 2, "still under the pointer: moved " + anchorMoved().toFixed(1) + " px")
            view.actualSize()
            pause(500)
        },
        function() {
            remember(0.5)
            moves = 0
            probe.wheelInView(a, anchor.x, anchor.y, 60, 8, true, 4)
            pause(400)
        },
        function() {
            check(Math.abs(view.terminal.repliesZoom - 1) < 0.001,
                  "a trackpad's scroll with Command, 60 pixels: a step, its momentum none: " + view.terminal.repliesZoom)
            same(moves, 0, "the feed not scrolled")
            check(anchorMoved() <= 2, "still under the pointer: moved " + anchorMoved().toFixed(1) + " px")
            view.actualSize()
            pause(500)
        },
        // ---- the wheel with no key
        function() {
            moves = 0
            y0 = view.feed.contentY
            var p = pointOn(laidOut(middleCard()), 0.5)
            probe.wheelInView(a, p.x, p.y, -2, 0, false)
            pause(600)
        },
        function() {
            check(view.feed.contentY > y0 + 10, "two notches down with no key: the feed scrolled, " + Math.round(y0) + " to " + Math.round(view.feed.contentY))
            check(moves > 0, "as the person's scroll")
            same(view.textSize, size0, "and no zoom")
            y0 = view.feed.contentY
            var p = pointOn(laidOut(middleCard()), 0.5)
            probe.wheelInView(a, p.x, p.y, 90, 0, true, 2)
            pause(600)
        },
        function() {
            check(view.feed.contentY < y0 - 10, "a trackpad's scroll up with no key: the feed scrolled, " + Math.round(y0) + " to " + Math.round(view.feed.contentY))
            same(view.textSize, size0, "and no zoom")
            // ---- the pane keeps it
            view.zoomBy(2)
            pause(100)
        },
        function() {
            same(view.textSize, sizeAt(2), "two steps larger")
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "the view closed")
        },
        function() {
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "and shown again")
        },
        function() {
            same(view.textSize, sizeAt(2), "at the size the pane had it")
            view.actualSize()
            app.appSettings.repliesLook = lookWas
            ai.terminal.repliesOnly = false
            probe.reduceMotion(false)
        }
    ]
}
