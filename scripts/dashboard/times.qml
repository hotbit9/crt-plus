// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The time on each card of a pane's Chat View, at its top right, in
// the card, on its label's line: a prompt's and a reply's the time its record
// in the transcript gives, a prompt sent from the box when it was sent, also
// while it waits in the tool's queue; in the person's locale, its time of day
// alone for today, after its date for another day ("Dec 19, 23:03"), and
// after its year too for another year; a card of today told with its date
// once the day has changed. Nothing on a card is cut: not its label, which
// wraps beside the time, or under it where even a few of its letters would not
// fit there; not its time, on one line; not its text, which starts under them
// both. A card is as wide as its label and time on one line wherever the pane
// has room for that, a short "ok" too. In a wide, a medium, a narrow and the
// narrowest pane, in each of the three looks, each drawn into PICTURES when
// set. Its AI tool is ai-standin.zsh, sent prompts from the box; two turns of
// other days are written into its transcript as Claude Code writes them.
// cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "88888888-9999-4aaa-8bbb-eeeeeeeeeeee"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    property var view: null
    property string lookWas: ""
    property var pinsWere: []
    property real sentFrom: 0
    property real sentTo: 0

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }
    function leftOf(i) { return i.mapToItem(view, 0, 0).x }
    function rightOf(i) { return i.mapToItem(view, i.width, 0).x }
    function topOf(i) { return i.mapToItem(view, 0, 0).y }
    function bottomOf(i) { return i.mapToItem(view, 0, i.height).y }
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    function transcript() { return probe.run("cat ~/.claude/projects/-standin/" + aiId + ".jsonl") }
    /// The records of the transcript, read.
    function records() {
        return transcript().split("\n").map(function(line) {
            try { return JSON.parse(line) } catch (e) { return null }
        }).filter(function(r) { return r !== null })
    }
    /// When the record of `text` was written: a prompt's of the person's, or
    /// an answer's that ended its turn; -1 for none.
    function writtenAt(text, mine) {
        var list = records()
        for (var i = list.length - 1; i >= 0; i--) {
            var r = list[i], m = r.message || {}
            var said = mine ? (r.type === "user" ? m.content : null)
                            : (r.type === "assistant" && m.stop_reason === "end_turn" ? (m.content || [])[0].text : null)
            if (said === text) return Date.parse(r.timestamp)
        }
        return -1
    }
    /// A time as the person's locale tells it, without its date.
    function clock(ms) { return new Date(ms).toLocaleTimeString(Qt.locale(), Locale.ShortFormat) }
    function typeAndSend(text) {
        view.promptBox.text = text
        probe.key(a, Qt.Key_Return)
    }
    readonly property var looks: ["crtPlus", "profileColors", "profileFont"]
    function pickLook(look) { a.paneActions.repliesLookActions[looks.indexOf(look)].trigger() }

    /// The card of `text` drawn: of the turns read (`read`), or sent from the box.
    function bubbleOf(text, read) {
        return all(view, function(i) {
            return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer") && i.visible && i.text === text
                   && (read === undefined || (i.at >= 0) === read)
        }, true)[0] || null
    }
    function timeOf(text, read) { var b = bubbleOf(text, read); var c = b ? named(b, "repliesTime") : null; return c && c.visible ? c.text : "" }
    function labelOf(text, read) { var b = bubbleOf(text, read); var c = b ? named(b, "repliesLabel") : null; return c ? c.text : "" }

    // ---- turns of other days, written into the transcript as Claude Code writes them
    readonly property var yesterday: { var d = new Date(); d.setDate(d.getDate() - 1); d.setHours(23, 3, 0, 0); return d }
    readonly property var lastYear: new Date(new Date().getFullYear() - 1, 11, 19, 9, 12)
    function turnRecords(when, prompt, id) {
        var stamp = when.toISOString(), later = new Date(when.getTime() + 2000).toISOString()
        return "{\"timestamp\":\"" + stamp + "\",\"type\":\"user\",\"origin\":{\"kind\":\"human\"},\"message\":{\"role\":\"user\",\"content\":\""
               + prompt + "\"}}\n{\"timestamp\":\"" + later + "\",\"type\":\"assistant\",\"message\":{\"id\":\"" + id
               + "\",\"content\":[{\"type\":\"text\",\"text\":\"Answer: " + prompt
               + "\"}],\"stop_reason\":\"end_turn\",\"usage\":{\"input_tokens\":7000,\"output_tokens\":50}}}\n"
    }

    /// Every card drawn whole, its time at its top right: as the rule has it,
    /// in the view as it is now. How many cards had a time, a label wrapped,
    /// and room for their label and time on one line.
    function whole(at) {
        var bubbles = all(view, function(i) { return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer") && i.visible }, false)
        var names = ["its label whole", "its time whole", "its text whole", "its text all in its card", "in the pane",
                     "its text under its label and time", "its time shown", "its time at the card's right",
                     "its time at the card's top", "its time on one line", "its label clear of its time",
                     "its label and time on one line where the pane has room"]
        var bad = {}, timed = 0, wrapped = 0, roomy = 0
        function fail(name, b, detail) { if (!(name in bad)) bad[name] = "\"" + b.text.substring(0, 24) + "\"" + (detail ? " " + detail : "") }
        for (var i = 0; i < bubbles.length; i++) {
            var b = bubbles[i], card = laidOut(named(b, "repliesCard")), label = named(b, "repliesLabel")
            var time = named(b, "repliesTime"), body = named(b, "repliesBody")
            if (!label || label.truncated || label.elide !== Text.ElideNone) fail("its label whole", b)
            if (!time || time.truncated || time.elide !== Text.ElideNone) fail("its time whole", b)
            if (body.text !== b.text) fail("its text whole", b)
            if (body.height < body.contentHeight - 0.5 || bottomOf(body) > bottomOf(card) + 0.5) fail("its text all in its card", b)
            if (leftOf(card) < leftOf(view.feed) - 0.5 || rightOf(card) > rightOf(view.feed) + 0.5) fail("in the pane", b)
            if (!label || !time) continue
            if (topOf(body) < Math.max(bottomOf(label), time.visible ? bottomOf(time) : 0) - 0.5) fail("its text under its label and time", b)
            if (b.when > 0) {
                timed++
                if (!time.visible || time.text === "") { fail("its time shown", b); continue }
                var inner = card.width - 2 * view._textInset
                if (Math.abs(rightOf(time) - (rightOf(card) - view._textInset)) > 0.5)
                    fail("its time at the card's right", b, Math.round(rightOf(time)) + " / " + Math.round(rightOf(card) - view._textInset))
                if (Math.abs(topOf(time) - topOf(label.parent)) > 0.5) fail("its time at the card's top", b)
                if (inner >= time.implicitWidth && time.lineCount !== 1) fail("its time on one line", b, time.lineCount)
                var beside = topOf(label) < bottomOf(time) - 0.5
                if (beside && (rightOf(label) > leftOf(time) + 0.5 || leftOf(label) + label.contentWidth > leftOf(time) + 0.5))
                    fail("its label clear of its time", b, Math.round(rightOf(label)) + " / " + Math.round(leftOf(time)))
                if (label.lineCount > 1) wrapped++
            }
            var natural = label.parent.natural + 2 * view._textInset
            if (b.room >= natural) {
                roomy++
                if (label.lineCount !== 1 || card.width < natural - 0.5)
                    fail("its label and time on one line where the pane has room", b, label.lineCount + " lines, " + Math.round(card.width) + " / " + Math.round(natural))
            }
        }
        for (var k = 0; k < names.length; k++) check(!(names[k] in bad), names[k] + at + (bad[names[k]] ? ": " + bad[names[k]] : ""))
        return { cards: bubbles.length, timed: timed, wrapped: wrapped, roomy: roomy }
    }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/times-" + name + ".png"
        view.grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    readonly property var widths: [{ name: "wide", width: 1900 }, { name: "medium", width: 820 }, { name: "narrow", width: 430 },
                                   { name: "narrowest", width: 320 }]
    /// In `look`, at each width: every card whole, drawn from the top and the end.
    function inLook(look) {
        var out = [function() { pickLook(look); pause(300) }]
        widths.forEach(function(w) {
            out.push(function() {
                a.width = w.width
                until(function() { return Math.abs(a.width - w.width) < 1 }, "a " + w.name + " pane")
            }, function() { pause(400) }, function() {
                var at = ", " + w.name + " (" + Math.round(view.feed.width) + " px), " + look
                var n = whole(at)
                check(n.timed >= 12, "the cards with a time" + at + ": " + n.timed + " of " + n.cards)
                if (w.name === "wide") check(n.wrapped === 0 && n.roomy === n.cards, "every label on one line" + at + ": " + n.wrapped + " wrapped, " + n.roomy + " roomy")
                if (w.name === "narrowest") check(n.wrapped > 0, "a long label wrapped" + at)
                view.feed.contentY = 0
                pause(300)
            }, function() { picture(look + "-" + w.name + "-top"); view.scrollToEnd(false); pause(300) },
               function() { picture(look + "-" + w.name + "-end"); pause(300) })
        })
        return out
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1900; a.height = 1000; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            // A turn works ten minutes, but for one that starts "quick" or "later".
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 600000 300 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            lookWas = app.appSettings.repliesLook
            pinsWere = ai.terminal.repliesPins
            pickLook("profileColors")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            // ---- a prompt sent: the time it was sent, until its turn is read
            sentFrom = Date.now()
            typeAndSend("quick first")
            sentTo = Date.now()
            var b = bubbleOf("quick first", false)
            check(!!b, "a prompt sent shows")
            var since = view.sentPrompts.count > 0 ? view.sentPrompts.get(0).since : -1
            check(since >= sentFrom && since <= sentTo, "sent now")
            same(timeOf("quick first", false), clock(since), "its card: the time it was sent")
            // ---- its turn read: the times its records give
            until(function() { return !!bubbleOf("quick first", true) && !!bubbleOf("Answer 1: quick first", true) }, "its turn, read")
        },
        function() {
            var asked = writtenAt("quick first", true), answered = writtenAt("Answer 1: quick first", false)
            check(asked > 0 && answered > 0, "the records' times, read")
            same(bubbleOf("quick first", true).when, asked, "the prompt's card: its record's time")
            same(timeOf("quick first", true), clock(asked), "told as the locale tells it")
            same(bubbleOf("Answer 1: quick first", true).when, answered, "the answer's: its record's")
            same(timeOf("Answer 1: quick first", true), clock(answered), "told so")
            check(/^\d{1,2}:\d{2}( ?[AaPp]\.? ?[Mm]\.?)?$/.test(timeOf("quick first", true)), "of today, its time of day alone: " + timeOf("quick first", true))
            // ---- replies after it, woken in the background: the long label
            typeAndSend("later on")
            until(function() { return !!bubbleOf("Later 1: later on", true) && !!bubbleOf("Later 2: later on", true) }, "the replies after it")
        },
        function() {
            same(labelOf("Later 1: later on", true), "Claude Code · after a background event", "the label of a reply after it")
            var later = writtenAt("Later 2: later on", false)
            same(bubbleOf("Later 2: later on", true).when, later, "its time, its record's")
            same(timeOf("Later 2: later on", true), clock(later), "told so")
            // ---- turns of other days
            probe.run("printf '%s' '" + turnRecords(yesterday, "from yesterday", "y1") + turnRecords(lastYear, "from last year", "y2")
                      + "' >> ~/.claude/projects/-standin/" + aiId + ".jsonl")
            until(function() { return !!bubbleOf("Answer: from yesterday", true) && !!bubbleOf("Answer: from last year", true) }, "the turns of other days")
        },
        function() {
            var day = Qt.locale().toString(yesterday, yesterday.getFullYear() === new Date().getFullYear() ? "MMM d" : "MMM d, yyyy")
            same(bubbleOf("from yesterday", true).when, yesterday.getTime(), "yesterday's: its record's time")
            same(timeOf("from yesterday", true), day + ", " + clock(yesterday.getTime()), "after its date")
            check(timeOf("from yesterday", true).indexOf(clock(yesterday.getTime())) > 0, "its time of day in it: " + timeOf("from yesterday", true))
            same(timeOf("from last year", true), Qt.locale().toString(lastYear, "MMM d, yyyy") + ", " + clock(lastYear.getTime()),
                 "last year's, after its date and year")
            same(timeOf("Answer: from last year", true), Qt.locale().toString(lastYear, "MMM d, yyyy") + ", " + clock(lastYear.getTime() + 2000),
                 "its answer's, its own")
            // ---- the day changes: today's told with its date
            var today = timeOf("quick first", true), dayWas = view._day
            view._day = "Thu Jan 01 2099"
            var told = timeOf("quick first", true)
            view._day = dayWas
            same(told, Qt.locale().toString(new Date(), "MMM d") + ", " + today, "a card of today, the day after")
            // ---- short cards, a long label: as wide as label and time need
            // Placed just after the last turn read, before any the tool writes next.
            var now = Date.now(), last = bubbleOf("Answer: from last year", true).replyAt
            view._put({ at: last + 1, replyAt: last + 2, when: now, mine: false, sender: "", text: "ok", woken: true, ended: true,
                        fresh: false, command: false, output: "" })
            view._put({ at: last + 3, replyAt: -1, when: lastYear.getTime(), mine: true, sender: "From an AI tool in another pane",
                        text: "go", woken: false, ended: true, fresh: false, command: false, output: "" })
            // A pin's mark before a label.
            var pinned = bubbleOf("Answer 1: quick first", true)
            ai.terminal.repliesPins = [{ key: pinned.pinKey, label: pinned.label, mine: false, text: pinned.text, when: 0 }]
            until(function() { return !!bubbleOf("ok", true) && !!bubbleOf("go", true) && named(pinned, "repliesPinMark").visible }, "the short cards, a pin")
        },
        function() {
            // ---- a turn that works, a prompt queued behind it
            typeAndSend("slow one")
            until(function() { return !!bubbleOf("slow one", true) && view.nowShown }, "a turn that works")
        },
        function() {
            sentFrom = Date.now()
            typeAndSend("waiting one")
            until(function() { var b = bubbleOf("waiting one", false); return !!b && b.queued }, "a prompt queued behind it")
        },
        function() {
            var b = bubbleOf("waiting one", false)
            same(labelOf("waiting one", false), "You · Queued", "its label")
            same(timeOf("waiting one", false), clock(b.when), "the time it was sent")
            check(b.when >= sentFrom, "sent now")
        }
    ].concat(inLook("profileColors"), inLook("crtPlus"), inLook("profileFont"), [
        function() {
            a.width = 1900
            ai.terminal.repliesPins = pinsWere
            app.appSettings.repliesLook = lookWas
        }
    ])
}
