// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's Chat View while its pane moves: expanded "wide" over the two panes
// beside it and put back, split with a new pane sliding in beside it, and
// grown into the room of that pane as it closes. On the way, no card is laid
// out again: the cards keep their widths and their texts their heights, as
// the pane's terminal keeps its session's size (SplitPane._expandMoving,
// _slideHold). As it stops, the cards in sight are laid out at the pane's
// last width at once, the others over the frames after it; then every card
// is. A view at the end of the feed is still there afterwards; one scrolled
// up to read keeps the card it read at its top, as far into it; one scrolled
// up with a trackpad as the motion stops, through the cards not laid out yet,
// moves only with the scroll, the cards in sight not moved by those laid out
// above them, nor as the scroll ends; flung all the way up, it finds the
// first card as far below the top of the scroll as at rest, no gap above it
// and none of it out of reach. How many
// frames each motion and what follows it drew is said, not checked: the
// clock is the Mac's. The cards are put into the view as its reads of a
// transcript put them; its AI tool is ai-standin.zsh, sent nothing. cocoa
// only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "55555555-aaaa-4bbb-8ccc-dddddddddddd"
    readonly property int turnsPut: 60
    property var ai: null
    property var view: null
    property var cards: []
    property int widths: 0
    property int heights: 0
    property int frames: 0
    property int after: 0
    property var atStop: null
    property var reading: null
    // A trackpad's scroll up begun as the motion stops: its events still to
    // send, one a frame; the first card whose top is in sight and where it
    // is in the feed; the frames that moved it but with the scroll, and by
    // how much at most; where it was on screen as the scroll ended, and how
    // far it moved then; how far the feed was scrolled.
    property bool scrollAfter: false
    property int scrollLeft: 0
    property int scrollEvents: 70
    // Flung all the way up instead: whether it got there, and the least and
    // most the first card was below the top of the scroll on the way.
    property bool toTop: false
    property bool reachedTop: false
    property real topLow: 1e9
    property real topHigh: -1e9
    property var ref: null
    property int jumped: 0
    property real worstJump: 0
    property real endedAt: 0
    property real endMoved: 0
    property real scrolledFrom: 0
    property real scrolledBy: 0
    property real shifted: 0
    patience: 20000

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
    function replyText(i) {
        switch (i % 4) {
        case 0: return "Done."
        case 1: return words(90, i) + "."
        case 2: return paragraphs(4, 80)
        default: return "| Name | What |\n|---|---|\n| a | " + words(14, i) + " |\n| b | c |"
        }
    }
    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }

    // ---- what is laid out on the way
    /// The pane holding the view, moving: to or from being expanded, sliding or growing.
    function moving() { var p = view.pane; return !!p && (p._expandMoving || p._slideHold) }
    function hook() {
        cards = all(view, function(i) { return i.objectName === "repliesCard" })
        for (var i = 0; i < cards.length; i++) cards[i].widthChanged.connect(function() { if (moving()) widths++ })
        var texts = all(view, function(i) { return i.objectName === "repliesBody" || i.objectName === "repliesCell" })
        for (i = 0; i < texts.length; i++) texts[i].contentSizeChanged.connect(function() { if (moving()) heights++ })
        a.afterAnimating.connect(function() {
            if (moving()) frames++
            else if (view._catchingUp) after++
            if (wasMoving && !moving() && !view._paneMovingChanged) hasStopped()
            wasMoving = moving()
            if (view.feed.moving) {
                watchJump()
                shifted = Math.max(shifted, Math.abs(view._shift || 0))
                if (toTop) {
                    var below = belowTop()
                    topLow = Math.min(topLow, below)
                    topHigh = Math.max(topHigh, below)
                    if (view.feed.atYBeginning) reachedTop = true
                }
            }
            if (scrollLeft > 0) scrollStep()
        })
        // After the view's own handler, which lays out those in sight; a
        // view that lays out every card all the way has none, its stop seen
        // on the frame after.
        if (view._paneMovingChanged) view._paneMovingChanged.connect(function() { if (!view._paneMoving) hasStopped() })
        // Where the card was as the scroll ends (moving changes first), and
        // after the view's own movementEnded.
        view.feed.movingVerticallyChanged.connect(function() { if (!view.feed.movingVertically && ref && ref.card) endedAt = onScreen(ref.card) })
        view.feed.movementEnded.connect(function() {
            if (ref && ref.card) endMoved = onScreen(ref.card) - endedAt
            scrolledBy = scrolledFrom - view.feed.contentY
            ref = null
        })
    }
    property bool wasMoving: false
    function hasStopped() {
        atStop = stopped()
        if (!scrollAfter) return
        scrollAfter = false
        scrolledFrom = view.feed.contentY
        scrollLeft = scrollEvents
    }
    function begin() {
        widths = 0; heights = 0; frames = 0; after = 0; atStop = null
        ref = null; jumped = 0; worstJump = 0; endedAt = 0; endMoved = 0; scrolledBy = 0; shifted = 0
        scrollEvents = 70; toTop = false; reachedTop = false; topLow = 1e9; topHigh = -1e9
    }
    function flingToTop() { scrollEvents = 260; toTop = true }
    /// How far the first card is below the top the scroll stops at.
    function belowTop() {
        var first = cards.filter(function(c) { return c.visible }).map(inFeed).reduce(function(m, v) { return Math.min(m, v) }, 1e9)
        return first + view.feed.topMargin
    }
    /// The scroll's next event: began, its fingers moving up 120 pixels a
    /// frame, then lifted, slowing down (flung up, not), and ended.
    function scrollStep() {
        var n = scrollEvents - scrollLeft--, p = view.mapToItem(null, view.width / 2, view.height / 2)
        if (n === 0) probe.trackpadStep(a, p.x, p.y, 120, 0)
        else if (n < 40) probe.trackpadStep(a, p.x, p.y, 120, 1)
        else if (scrollLeft > 0) probe.trackpadStep(a, p.x, p.y, toTop ? 300 : Math.max(10, 100 - (n - 40) * 3), 2)
        else probe.trackpadStep(a, p.x, p.y, 0, 3)
    }
    function onScreen(card) { return card.mapToItem(view.feed, 0, 0).y }
    function inFeed(card) { return card.mapToItem(view.feed.contentItem, 0, 0).y }
    /// Each frame of the scroll: whether the card at the top of the last one
    /// moved in the feed (the scroll moves the feed, not its cards).
    function watchJump() {
        if (ref && ref.card) {
            var by = Math.abs(inFeed(ref.card) - ref.y)
            if (by > 0.5) {
                jumped++
                worstJump = Math.max(worstJump, by)
            }
        }
        var y = view.feed.contentY, best = null
        cards.forEach(function(c) {
            var top = inFeed(c)
            if (c.visible && top >= y && (!best || top < best.y)) best = { card: c, y: top }
        })
        ref = best
    }
    function scrolledSteady(what) {
        say("      " + what + ": scrolled " + Math.round(scrolledBy) + " px, " + jumped + " frames moved the cards in sight, the feed's"
            + " column moved by up to " + Math.round(shifted) + " px to keep them")
        check(scrolledBy > view.feed.height * 3 && atStop && atStop.later >= 10,
              what + ": scrolled up past the cards laid out as it stopped: " + Math.round(scrolledBy) + " px")
        check(jumped === 0, what + ": the cards in sight moved only with the scroll, not by those laid out above them: "
              + jumped + " frames moved them, by up to " + worstJump.toFixed(1) + " px")
        check(Math.abs(endMoved) < 0.5, what + ": none moved as the scroll ended: " + endMoved.toFixed(1) + " px")
        if (toTop) {
            var rest = belowTop()
            check(reachedTop, what + ": the top of the feed reached")
            check(Math.abs(topLow - rest) < 0.5 && Math.abs(topHigh - rest) < 0.5,
                  what + ": the first card as far below the top of the scroll all the way as at rest: "
                  + topLow.toFixed(1) + " to " + topHigh.toFixed(1) + " px, at rest " + rest.toFixed(1))
        }
        laidAtColumn(what)
    }
    /// The width of the column the cards whose text wraps take now.
    function column() {
        var feed = view.feed.width - 2 * view._side
        return Math.min(feed * 0.92, Math.max(view.readableWidth, feed * 0.8))
    }
    /// As the motion stops, of the cards whose text wraps at the column: in
    /// sight, and of those laid out at it; out of sight, not yet.
    function stopped() {
        var at = column(), y = view.feed.contentY, h = view.feed.height, out = { inSight: 0, laid: 0, later: 0 }
        cards.forEach(function(c) {
            if (c.needs <= at + 40) return
            var top = c.mapToItem(view.feed.contentItem, 0, 0).y, laid = Math.abs(c.width - at) <= 0.5
            if (top + c.height > y && top < y + h) {
                out.inSight++
                if (laid) out.laid++
            } else if (!laid) {
                out.later++
            }
        })
        return out
    }
    /// Nothing laid out on the way; as it stopped, the cards in sight, the
    /// others after; each at the pane's width since.
    function laidOutOnce(what) {
        say("      " + what + ": " + frames + " frames on the way, " + after + " after it")
        same(widths + " " + heights, "0 0", what + ": no card's width or text's height changed on the way")
        check(!!atStop && atStop.inSight > 0 && atStop.laid === atStop.inSight && atStop.later >= 10,
              what + ": as it stopped, the cards in sight laid out at once, others not yet: "
              + (atStop ? atStop.laid + " of " + atStop.inSight + ", " + atStop.later + " later" : "none"))
        laidAtColumn(what)
    }
    function laidAtColumn(what) {
        var at = column(), wrapped = cards.filter(function(c) { return c.needs > at + 40 })
        check(wrapped.length > 20 && wrapped.every(function(c) { return Math.abs(c.width - at) <= 0.5 }),
              what + ": laid out at its width since, the column's: " + wrapped.length + " cards at "
              + wrapped.map(function(c) { return Math.round(c.width) }).filter(function(w, i, all) { return all.indexOf(w) === i }).join(" ")
              + " for " + Math.round(at))
    }
    function atEnd(what) {
        until(function() { return view.following && view._atEnd() }, what + ": still at the end")
    }
    /// The card at the top of the feed's view, and how far into it, of its height.
    function topCard() {
        var y = view.feed.contentY, best = -1, at = 0
        for (var i = 0; i < cards.length; i++) {
            var top = cards[i].mapToItem(view.feed.contentItem, 0, 0).y
            if (top <= y + 0.5) { best = i; at = (y - top) / cards[i].height }
        }
        return { index: best, at: at }
    }
    function sameReading(what) {
        var now = topCard()
        check(!view.following && now.index === reading.index && Math.abs(now.at - reading.at) < 0.02,
              what + ": the card read still at the top, as far into it: " + reading.index + " " + reading.at.toFixed(3)
              + " / " + now.index + " " + now.at.toFixed(3) + (view.following ? ", following" : ""))
    }

    steps: [
        function() { a = app.windows[0]; a.width = 2400; a.height = 1000; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 60000 0\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() { ai.split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it") },
        // Three side by side: "wide" applies (two alone have "whole" only).
        function() { leaves(a, 0)[1].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 3 && ready(a, 0) }, "a third") },
        function() {
            ai = leaves(a, 0)[0]
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            for (var i = 0; i < turnsPut; i++) {
                put(1000 + i * 10, -1, true, "Prompt " + i + ": " + words(8 + i % 30, i))
                put(1000 + i * 10, 1001 + i * 10, false, replyText(i))
            }
            until(function() { return all(view, function(x) { return x.objectName === "repliesCard" }).length >= turnsPut * 2 }, "the cards")
        },
        function() { view.scrollToEnd(false); hook(); pause(500) },
        function() { check(ai._canExpandWide && Math.abs(view.width - a.width / 2) < 40, "a pane half the window wide, which can expand wide: " + Math.round(view.width)) },

        // ---- expanded wide, at the end of the feed
        function() { begin(); root(a, 0).toggleExpanded(ai, "wide"); until(function() { return ai.expandedMode === "wide" && !moving() && !view._catchingUp }, "expanded") },
        function() {
            check(view.width > a.width - 40, "as wide as the window: " + Math.round(view.width))
            laidOutOnce("expanded")
            atEnd("expanded")
        },
        // ---- and back
        function() { begin(); root(a, 0).toggleExpanded(ai, "wide"); until(function() { return ai.expandedMode === "" && !moving() && !view._catchingUp }, "back") },
        function() {
            check(Math.abs(view.width - a.width / 2) < 40, "back to half the window: " + Math.round(view.width))
            laidOutOnce("back")
            atEnd("back")
        },

        // ---- scrolled up with a trackpad as it stops: expanded, and back
        function() {
            begin()
            scrollAfter = true
            root(a, 0).toggleExpanded(ai, "wide")
            until(function() { return ai.expandedMode === "wide" && !moving() && scrollLeft === 0 && !view.feed.moving && !view._catchingUp }, "expanded, scrolled up")
        },
        function() { pause(300) },
        function() { scrolledSteady("expanded, scrolled up as it stopped"); view.scrollToEnd(false); pause(300) },
        function() {
            begin()
            scrollAfter = true
            root(a, 0).toggleExpanded(ai, "wide")
            until(function() { return ai.expandedMode === "" && !moving() && scrollLeft === 0 && !view.feed.moving && !view._catchingUp }, "back, scrolled up")
        },
        function() { pause(300) },
        function() { scrolledSteady("back, scrolled up as it stopped"); view.scrollToEnd(false); pause(300) },

        // ---- flung up to the top of the feed as it stops: expanded, and back
        function() {
            begin()
            flingToTop()
            scrollAfter = true
            root(a, 0).toggleExpanded(ai, "wide")
            until(function() { return ai.expandedMode === "wide" && !moving() && scrollLeft === 0 && !view.feed.moving && !view._catchingUp }, "expanded, flung up")
        },
        function() { pause(300) },
        function() { scrolledSteady("expanded, flung to the top as it stopped"); view.scrollToEnd(false); pause(300) },
        function() {
            begin()
            flingToTop()
            scrollAfter = true
            root(a, 0).toggleExpanded(ai, "wide")
            until(function() { return ai.expandedMode === "" && !moving() && scrollLeft === 0 && !view.feed.moving && !view._catchingUp }, "back, flung up")
        },
        function() { pause(300) },
        function() { scrolledSteady("back, flung to the top as it stopped"); view.scrollToEnd(false); pause(300) },

        // ---- scrolled up to read
        function() { view.feed.contentY = Math.round(view.feed.contentHeight / 2); pause(500) },
        function() {
            reading = topCard()
            check(!view.following && reading.index > 10, "scrolled up to read: card " + reading.index)
            begin()
            root(a, 0).toggleExpanded(ai, "wide")
            until(function() { return ai.expandedMode === "wide" && !moving() && !view._catchingUp }, "expanded")
        },
        function() { pause(500) },
        function() {
            laidOutOnce("expanded, read")
            sameReading("expanded")
            begin()
            root(a, 0).toggleExpanded(ai, "wide")
            until(function() { return ai.expandedMode === "" && !moving() && !view._catchingUp }, "back")
        },
        function() { pause(500) },
        function() {
            laidOutOnce("back, read")
            sameReading("back")
            view.scrollToEnd(false)
            pause(300)
        },

        // ---- split: a new pane slides in beside it, then closes, its room taken back
        function() { begin(); ai.split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 4 && ready(a, 0) && view.pane._slideRole === "" && !moving() && !view._catchingUp }, "split, slid in") },
        function() {
            check(view.width < a.width / 4 + 40, "a quarter of the window: " + Math.round(view.width))
            laidOutOnce("split")
            atEnd("split")
        },
        function() { begin(); root(a, 0).closePane(leaves(a, 0)[1]); until(function() { return leaves(a, 0).length === 3 && view.pane._slideRole === "" && !moving() && !view._catchingUp }, "closed, grown") },
        function() {
            check(Math.abs(view.width - a.width / 2) < 40, "half the window again: " + Math.round(view.width))
            laidOutOnce("grown")
            atEnd("grown")
        }
    ]
}
