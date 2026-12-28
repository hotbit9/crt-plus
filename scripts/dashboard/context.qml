// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A right click, or a Control-click, anywhere in a pane's Chat View opens the
// view's menu, or a card's own menu over a card: beside a card narrower than
// the feed, between two cards, under the last one, around the prompt box and
// over the feed's scroll bar; never the menu of the terminal under the view,
// whose menu Terminal View still opens.
// So too a second one in a row, where the first one's menu took the button's
// release, as the Mac's menus do (Probe.contextClickInView): the press after
// it is still the view's, or the card's. Neither has what AppKit adds to a
// context menu, AutoFill and Services (WindowChrome::plainMenus). The menus
// are kept from the Mac's screen (harness.mm, MOVETAB_MENUS).
import QtQuick
import QtQuick.Controls
DashboardDriver {
    id: t
    readonly property string aiId: "99999999-aaaa-4bbb-8ccc-eeeeeeeeeeee"
    /// The view's menu: its look and its pane's profile (named) as
    /// submenus, Orchestrator, an AI tool running there, then its text size.
    function viewMenuRows() {
        var list = app.appSettings.profilesList, i = ai.terminal.profileSettings.currentProfileIndex
        return "Chat View Look | Profile: " + list.get(i).text + " | Orchestrator | - | Zoom In | Zoom Out | Actual Text Size"
    }
    property var ai: null
    property var shell: null
    property var spot: null
    property string lookWas: ""

    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    /// The cards the view shows, top to bottom.
    function cards() {
        var out = all(view, function(i) { return (i.objectName === "repliesAnswer" || i.objectName === "repliesYou") && i.visible }, false)
        out.sort(function(x, y) { return x.mapToItem(view, 0, 0).y - y.mapToItem(view, 0, 0).y })
        return out
    }
    function cardOf(bubble) { return all(bubble, function(i) { return i.objectName === "repliesCard" }, false)[0] }
    function inWindow(item, x, y) { var p = item.mapToItem(null, x, y); return { x: p.x, y: p.y } }
    function menuRows() { return probe.menuShown().join(" | ") }
    /// The terminal's own menu under the view (FullContextMenu), a menu of
    /// Qt's, which menuShown does not see.
    function terminalMenu() {
        var shaded = all(ai.terminal, function(i) { return i.contextmenu !== undefined }, true)[0]
        return shaded ? shaded.contextmenu : null
    }
    /// The menu the click opened: the Mac's (menuShown), with what AppKit
    /// would add to it named after its rows, or the terminal's.
    function opened() {
        var m = terminalMenu()
        if (m && m.visible) return "the terminal's menu"
        var rows = menuRows()
        return rows !== "" && probe.menuTakesPlugIns() ? rows + " | AppKit's AutoFill and Services" : rows
    }
    /// A left click at the feed's top left corner, on no card: what any
    /// click before it left pressed is let go (Qt ends every grab as the
    /// mouse's buttons are all up), each spot tried afresh.
    function settle() {
        var m = terminalMenu()
        if (m && m.visible) m.close()
        var p = inWindow(view.feed, 4, 4)
        probe.clickInView(a, p.x, p.y, false, 0, 1)
    }
    function rightClick(p, control) {
        var m = terminalMenu()
        if (m && m.visible) m.close()
        probe.forgetMenu()
        probe.contextClickInView(a, p.x, p.y, !!control)
    }
    /// The spots of the view now: beside a reply narrower than the feed,
    /// beside a prompt, on a reply, between two cards, under the last one,
    /// around the prompt box and in its text.
    function spots() {
        var f = view.feed, c = cards(), out = {}
        for (var i = 0; i < c.length; i++) {
            var card = cardOf(c[i]), top = card.mapToItem(f, 0, 0).y
            if (top < 10 || top + card.height > f.height - 10) continue
            if (!out.besideReply && c[i].objectName === "repliesAnswer" && card.width < c[i].width - 120)
                out.besideReply = inWindow(card, card.width + (c[i].width - card.width) / 2, card.height / 2)
            if (!out.besideYou && c[i].objectName === "repliesYou" && card.x > 120)
                out.besideYou = inWindow(c[i], card.x / 2, card.height / 2)
            if (!out.onReply && c[i].objectName === "repliesAnswer")
                out.onReply = inWindow(card, 12, card.height / 2)
            if (!out.gap && i + 1 < c.length) {
                var bottom = top + card.height, next = cardOf(c[i + 1]).mapToItem(f, 0, 0).y
                if (next - bottom >= 6 && next < f.height - 10) out.gap = inWindow(f, f.width / 2, (bottom + next) / 2)
            }
        }
        var last = cardOf(c[c.length - 1]), lastBottom = last.mapToItem(f, 0, last.height).y
        if (lastBottom < f.height - 30) out.under = inWindow(f, f.width / 2, (lastBottom + f.height) / 2)
        var area = find(view, "repliesPromptArea")
        out.besideBox = inWindow(area, -view._side / 2, area.height / 2)
        out.underBox = inWindow(area, area.width / 2, area.height + 5)
        out.overBox = inWindow(area, area.width / 2, -3)
        var text = all(area, i => i.placeholderText !== undefined, true)[0]
        out.inBox = inWindow(text, 30, text.height / 2)
        return out
    }
    function viewRows() { return viewMenuRows() }
    function noMenu() { return "" }
    function cardRows() { return cardMenuRows }
    function find(item, name) { return all(item, function(i) { return i.objectName === name }, false)[0] }
    /// Two right clicks at the spot `name` in a row, then a Control-click:
    /// each one opens the menu `rows` gives.
    function twice(name, rows) {
        return [
            function() { settle(); pause(300) },
            function() { check(!!spots()[name], name + ": the spot is in sight"); spot = spots()[name]; rightClick(spot); pause(700) },
            function() { same(opened(), rows(), name + ": a right click, the first"); rightClick(spot); pause(700) },
            function() { same(opened(), rows(), name + ": a second one in a row"); rightClick(spot, true); pause(700) },
            function() { same(opened(), rows(), name + ": a Control-click after them") }
        ]
    }
    // A reply's menu: Copy, Translate where the Mac can, then Pin.
    readonly property string cardMenuRows: "Copy" + (view && view.translator && view.translator.available ? " | Translate" : "") + " | - | Pin"

    steps: [].concat([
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
            a.paneActions.repliesLookActions[0].trigger()
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            put(1000, -1, true, "short one")
            put(1000, 1001, false, "A short reply.")
            put(1010, -1, true, "and another")
            put(1010, 1011, false, "Done, two lines\nof it.")
            until(function() { return cards().length === 4 }, "four short cards, room under them")
        },
        function() { pause(300) },
        function() {
            var s = spots()
            probe.print("spots: " + Object.keys(s).join(" "))
            check(!!s.besideReply && !!s.besideYou && !!s.gap && !!s.under && !!s.onReply, "every spot of a short feed found")
        }
    ], twice("besideReply", viewRows),
       twice("besideYou", viewRows),
       twice("gap", viewRows),
       twice("under", viewRows),
       twice("besideBox", viewRows),
       twice("underBox", viewRows),
       twice("overBox", viewRows),
       // The prompt box's text, which has no menu of its own: none opens.
       twice("inBox", noMenu),
       twice("onReply", cardRows), [
        // A left click between two right clicks, which let go of what the
        // first one left pressed, before as now.
        function() { settle(); pause(300) },
        function() { spot = spots().besideReply; rightClick(spot); pause(700) },
        function() { same(opened(), viewMenuRows(), "a right click beside a reply"); settle(); pause(700) },
        function() { rightClick(spot); pause(700) },
        function() { same(opened(), viewMenuRows(), "after a left click, the next right click there: the view's menu") },
        // A card's menu, then the feed beside it, then the card again.
        function() { settle(); pause(300) },
        function() { spot = spots().onReply; rightClick(spot); pause(700) },
        function() { same(opened(), cardMenuRows, "a card's menu"); rightClick(spots().besideReply); pause(700) },
        function() { same(opened(), viewMenuRows(), "the feed beside it after the card's menu: the view's"); rightClick(spot); pause(700) },
        function() { same(opened(), cardMenuRows, "the card again after the view's menu: the card's") },
        // ---- a feed longer than the view: its scroll bar
        function() {
            for (var i = 0; i < 12; i++) {
                put(2000 + 10 * i, -1, true, "prompt " + i)
                put(2000 + 10 * i, 2001 + 10 * i, false, "Reply " + i + ".")
            }
            until(function() { return cards().length === 28 && view.feed.contentHeight > view.feed.height * 1.5 }, "cards, more than the feed shows")
        },
        function() { view.feed.contentY = (view.feed.contentHeight - view.feed.height) / 2; pause(300) },
        function() { settle(); pause(300) },
        function() {
            var bar = view.feed.ScrollBar.vertical
            check(!!bar && bar.size < 1, "the feed's scroll bar")
            spot = inWindow(bar, bar.width / 2, bar.height / 2)
            rightClick(spot)
            pause(700)
        },
        function() { same(opened(), viewMenuRows(), "over the scroll bar, the first"); rightClick(spot); pause(700) },
        function() { same(opened(), viewMenuRows(), "over the scroll bar, a second one in a row") }
    ], twice("besideReply", viewRows),
       twice("gap", viewRows), [
        // Terminal View again: the terminal's menu, twice in a row.
        function() {
            settle()
            app.appSettings.repliesLook = lookWas
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView || !ai.terminal.repliesView.visible }, "Terminal View")
        },
        function() { spot = inWindow(ai, ai.width / 2, ai.height / 2); rightClick(spot); pause(700) },
        function() { same(opened(), "the terminal's menu", "Terminal View: a right click, the terminal's menu"); rightClick(spot); pause(700) },
        function() { same(opened(), "the terminal's menu", "Terminal View: a second one in a row"); terminalMenu().close(); probe.reduceMotion(false) }
    ])
}
