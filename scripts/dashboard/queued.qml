// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A prompt sent from a pane's Chat View while its AI tool works
// (ai-standin.zsh, which queues as Claude Code does) shows below what the tool
// says Now as waiting in the tool's queue: "You · Queued" by a clock, with
// Send Now left of its card, level with its top, in the view, its words
// "Send Now (⌃X ⌃S)" beside it; its card dimmed and still with Reduce
// Motion, else fading in and out between 0.55 and 1 (Send Now not), whole
// and still again as it leaves the queue; a second one below it, the same.
// As the turn ends the tool takes
// the first, which shows as its prompt, the second still queued. ⌃X ⌃S typed
// in the box has the tool take the second at once: the keys reach it as they
// are, nothing goes into the box, and it shows as a prompt, answered. A third,
// queued, goes with a click on its Send Now; a fourth with Send Now in its
// card's menu, which a prompt on its way has not. Two of the tool's tasks
// ending after a turn, the second taken from its queue before the first (as
// Claude Code was measured to): a prompt sent during the Stop hooks after its
// reply waits in the queue, and its card goes as the turn it starts is read,
// none left queued. Escape stops the turn the tool works on, with text in the
// box too, which it keeps, once for two presses in a row. Then reads as they
// may fall, handed to the view: a
// prompt sent right after another, not in the queue yet as the turn of the
// first is read, is not taken for that turn in the next read; one taken from
// the queue whose turn is not read goes 3 s on. In a narrow pane, a queued
// prompt as wide as the pane lets it has Send Now inside its card, before its
// label, which a click on sends too. The keys are pressed as the Mac hands
// them over. Drawn into PICTURES, when set: a queued card with its words
// shown, one at its faintest, and the narrow one. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "88888888-9999-4aaa-8bbb-cccccccccccc"
    property var ai: null
    property var view: null
    property int escapesWere: 0
    property int sendNowsWere: 0
    readonly property string pictures: probe.env("PICTURES")
    property var faded: []
    property real fadedSince: 0

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }
    /// What the view draws, top to bottom: "you: <prompt>", "you (queued):
    /// <prompt>", "ai: <answer>", "now", "empty"; each where the next frame
    /// draws it (laidOut), a card read as it comes in, its turn's taking
    /// the place of the one sent, too.
    function drawn() {
        var kinds = { repliesYou: "you", repliesAnswer: "ai", repliesNow: "now", repliesEmpty: "empty" }
        var items = all(view, function(i) { return kinds[i.objectName] !== undefined && i.visible }, false)
        items.forEach(laidOut)
        items.sort(function(x, y) { return x.mapToItem(view, 0, 0).y - y.mapToItem(view, 0, 0).y })
        return items.map(function(i) {
            var kind = kinds[i.objectName]
            if (kind === "now" || kind === "empty") return kind
            return kind + (i.queued ? " (queued)" : "") + ": " + i.text
        })
    }
    /// The prompts sent the view keeps, "(queued)" by each that waits.
    function sentTexts() {
        var out = []
        for (var i = 0; i < view.sentPrompts.count; i++) {
            var e = view.sentPrompts.get(i)
            out.push(e.text + (e.queued ? " (queued)" : ""))
        }
        return out.join(", ")
    }
    function shows(want) { return drawn().join(" | ") === want.join(" | ") }
    function typeAndSend(text) {
        view.promptBox.text = text
        probe.key(a, Qt.Key_Return)
    }
    function bubbleOf(text) {
        return all(view, function(i) { return i.objectName === "repliesYou" && i.visible && i.text === text }, true)[0] || null
    }
    /// The look of a queued card: its label, its clock and its Send Now.
    function queuedLook(text) {
        var b = bubbleOf(text)
        if (!b) return "none"
        var mark = named(b, "repliesQueuedMark"), button = named(b, "repliesSendNow")
        return [all(b, function(i) { return i.text === "You · Queued" && i.visible }, false).length,
                !!mark && mark.visible, !!button && button.visible].join(" ")
    }
    function standinRead() { return probe.run("cat ~/.claude/standin-" + aiId + ".input") }
    function transcript() { return probe.run("cat ~/.claude/projects/-standin/" + aiId + ".jsonl") }
    function times(text, part) { return text.split(part).length - 1 }
    /// Escapes the stand-in read alone, not those of a paste's marks.
    function escapes() { return (standinRead().match(/\u001b(?!\[20[01]~)/g) || []).length }
    function press(characters, bare, code, held) { probe.press(a, characters, bare, code, held) }
    function controlXS() {
        press("\u0018", "x", 7, 1)
        press("\u0013", "s", 1, 1)
    }
    function pressEscape() { press("\u001b", "\u001b", 53, 0) }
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
    /// All of `item` in the feed's sight.
    function inSight(item) {
        var top = laidOut(item).mapToItem(view.feed, 0, 0).y
        return top >= 0 && top + item.height <= view.feed.height
    }
    function middleOf(item) { return laidOut(item).mapToItem(null, item.width / 2, item.height / 2) }
    function clickItem(win, item) {
        var p = middleOf(item)
        probe.mouse(win, 1, p.x, p.y)
        probe.mouse(win, 0, p.x, p.y)
        probe.mouse(win, 2, p.x, p.y)
    }
    function contextClick(item) {
        probe.forgetMenu()
        var p = middleOf(item)
        probe.clickInView(a, p.x, p.y, true, 0, 1)
    }
    function menuShown() { return probe.menuShown().join(" | ") }
    function cardOf(text) { return named(bubbleOf(text), "repliesCard") }
    function sendNowOf(text) { return named(bubbleOf(text), "repliesSendNow") }
    /// Where `item` is drawn in the view: x, y, right, bottom.
    function rectOf(item) {
        var p = laidOut(item).mapToItem(view, 0, 0)
        return { x: p.x, y: p.y, right: p.x + item.width, bottom: p.y + item.height }
    }
    function shown(r) { return [r.x, r.y, r.right, r.bottom].map(Math.round).join(",") }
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
    function windowRoot() { var r = a.contentItem; while (r.parent) r = r.parent; return r }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/queued-" + name + ".png"
        windowRoot().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    function working() { return ai.terminal.aiState === "working" }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 7000 300 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view.promptBox.activeFocus }, "its Chat View, the box with the keyboard")
        },
        function() {
            typeAndSend("first task")
            until(function() { return working() && shows(["you: first task", "now"]) }, "a turn at work")
        },
        function() {
            // ---- sent while it works: queued, below Now
            typeAndSend("second task")
            until(function() { return shows(["you: first task", "now", "you (queued): second task"]) }, "the second, queued, below Now")
        },
        function() {
            same(queuedLook("second task"), "1 true true", "labeled You · Queued, with a clock and Send Now")
            check(times(transcript(), '"operation":"enqueue"') === 1, "in the tool's queue")
            // ---- its look: dimmed and still with Reduce Motion; Send Now
            // outside it on the left, level with its top, in the view
            same(cardOf("second task").opacity, 0.7, "Reduce Motion: dimmed")
            same(bubbleOf("second task").pulsing, false, "and still")
            var card = rectOf(cardOf("second task")), tool = rectOf(sendNowOf("second task"))
            check(tool.right <= card.x - 5 && tool.x >= 0, "Send Now left of the card, in the view: " + shown(tool) + " / card " + shown(card))
            check(Math.abs(tool.y - card.y) <= 0.5, "level with its top: " + Math.round(tool.y) + " / " + Math.round(card.y))
            same(sendNowOf("second task").tip, "Send Now (⌃X ⌃S)", "its words")
            same(sendNowOf("second task").Accessible.name, "Send Now", "its name for VoiceOver")
            same(sendNowOf("second task").activeFocusOnTab, true, "reached with Tab")
            typeAndSend("quick third")
            until(function() { return shows(["you: first task", "now", "you (queued): second task", "you (queued): quick third"]) }, "a second queued below it")
        },
        function() {
            // ---- with motion: fading in and out, Send Now whole
            probe.reduceMotion(false)
            until(function() { return !view._still && bubbleOf("second task").pulsing }, "fading, Reduce Motion off")
        },
        function() {
            faded = []
            fadedSince = Date.now()
            until(function() {
                var b = bubbleOf("second task")
                faded.push([cardOf("second task").opacity, sendNowOf("second task").opacity * b.opacity])
                if (pictures !== "" && cardOf("second task").opacity < 0.58 && faded.drawn === undefined) {
                    faded.drawn = true
                    picture("faintest")
                }
                return Date.now() - fadedSince > 1800
            }, "a cycle and more of it")
        },
        function() {
            var lows = faded.map(function(f) { return f[0] }), tools = faded.map(function(f) { return f[1] })
            var low = Math.min.apply(null, lows), high = Math.max.apply(null, lows)
            check(low <= 0.6 && low >= 0.55 && high >= 0.95, "its card from " + low.toFixed(2) + " to " + high.toFixed(2) + " in " + faded.length + " frames")
            same(Math.min.apply(null, tools), 1, "Send Now not fading")
            moveOnto(sendNowOf("second task"))
            until(function() { var tip = tipOf(sendNowOf("second task")); return tip && tip.opened && tip.contentItem.parent.visible }, "its words shown")
        },
        function() {
            var item = sendNowOf("second task"), tip = tipOf(item), box = tip.contentItem.parent
            var p = box.mapToItem(view, 0, 0), q = item.mapToItem(view, 0, 0)
            same(tip.text, "Send Now (⌃X ⌃S)", "the words shown")
            check(p.x + box.width < q.x && p.x >= 0, "left of it, away from the card, in the view: " + Math.round(p.x) + "-" + Math.round(p.x + box.width) + " / " + Math.round(q.x))
            check(Math.abs(p.y + box.height / 2 - (q.y + item.height / 2)) <= 1, "level with it")
            picture("wide")
            pause(300)
        },
        function() { moveOnto(named(bubbleOf("first task"), "repliesCard")) },
        function() {
            // ---- the turn ends: the first taken, as its own turn
            until(function() { return shows(["you: first task", "ai: Answer 1: first task", "you: second task", "now", "you (queued): quick third"]) },
                  "the first one queued taken as the turn ends, the other still queued")
        },
        function() {
            same(queuedLook("second task"), "0 false false", "no longer queued")
            same(cardOf("second task").opacity, 1, "whole again at once")
            same(bubbleOf("second task").pulsing, false, "and still")
            same(bubbleOf("quick third").pulsing, true, "the other still fading")
            probe.reduceMotion(true)
            // ---- ⌃X ⌃S in the box: the queue taken now
            controlXS()
            until(function() { return shows(["you: first task", "ai: Answer 1: first task", "you: second task",
                                              "you: quick third", "ai: Answer 3: quick third"]) },
                  "⌃X ⌃S: the other taken at once, and answered")
        },
        function() {
            check(standinRead().indexOf("\u0018\u0013") >= 0, "⌃X ⌃S reached the tool as they are")
            same(view.promptBox.text, "", "nothing typed into the box")
            check(transcript().indexOf('"reason":"absorbed_mid_turn"') >= 0, "taken from the queue in the turn")
            // ---- Send Now on a queued card
            typeAndSend("fourth task")
            until(function() { return working() }, "another turn at work")
        },
        function() {
            typeAndSend("quick fifth")
            until(function() { var b = bubbleOf("quick fifth"); return !!b && b.queued && named(b, "repliesSendNow").visible }, "queued, with Send Now")
        },
        function() {
            clickItem(a, named(bubbleOf("quick fifth"), "repliesSendNow"))
            until(function() { var d = drawn(); return d.slice(-2).join(" | ") === "you: quick fifth | ai: Answer 5: quick fifth" }, "a click on Send Now: taken, and answered")
        },
        function() {
            same(times(standinRead(), "\u0018\u0013"), 2, "⌃X ⌃S sent for it")
            // ---- Send Now in the card's menu
            typeAndSend("sixth task")
            until(function() { return working() }, "a turn at work again")
        },
        function() {
            typeAndSend("quick seventh")
            until(function() { var b = bubbleOf("quick seventh"); return !!b && b.queued }, "queued again")
        },
        function() {
            contextClick(named(bubbleOf("quick seventh"), "repliesCard"))
            until(function() { return menuShown() !== "" }, "its menu")
        },
        function() {
            check(/ \| - \| Send Now$/.test(menuShown()), "Send Now last in its menu: " + menuShown())
            check(probe.chooseInMenu("Send Now"), "Send Now chosen")
            view.cardMenu.dismiss()
            until(function() { var d = drawn(); return d.slice(-2).join(" | ") === "you: quick seventh | ai: Answer 7: quick seventh" }, "taken, and answered")
        },
        function() {
            same(times(standinRead(), "\u0018\u0013"), 3, "⌃X ⌃S sent for it too")
            until(function() { return !working() && sentTexts() === "" }, "that turn over, nothing on its way")
        },
        function() {
            // ---- two tasks ending after a turn: the second taken from the
            // queue first, the first mid-turn after it; a prompt sent during
            // the Stop hooks after the reply waits in the queue, then is taken
            typeAndSend("notified twice")
            until(function() { return drawn().indexOf("ai: Notified: notified twice") >= 0 }, "its reply after the tasks ended")
        },
        function() {
            typeAndSend("quick after the notes")
            until(function() { var b = bubbleOf("quick after the notes"); return !!b && b.queued }, "a prompt sent during its Stop hooks, queued")
        },
        function() {
            patience = 20000
            until(function() {
                return drawn().some(function(d) { return /^ai: Answer \d+: quick after the notes$/.test(d) })
            }, "taken as the hooks ended, answered")
        },
        function() {
            var log = transcript()
            var order = ['"enqueue","content":"<task-notification>Task A', '"enqueue","content":"<task-notification>Task B',
                         '"dequeue"', '"sentAtMs"', 'Notified: notified twice', '"remove","reason":"absorbed_mid_turn","content":"<task-notification>Task A',
                         '"enqueue","content":"quick after the notes"', '"dequeue"', '"stop_hook_summary"',
                         '"promptSource":"queued"']
            var at = log.lastIndexOf('"content":"notified twice"'), seen = true
            for (var i = 0; i < order.length && seen; i++) {
                at = log.indexOf(order[i], at + 1)
                seen = at >= 0
            }
            check(seen, "the transcript as measured of Claude Code: " + (seen ? "in order" : "not from " + order[i - 1]))
            until(function() { var b = bubbleOf("quick after the notes"); return sentTexts() === "" && !!b && !b.queued },
                  "its card no longer queued, nothing on its way")
        },
        function() {
            patience = 10000
            same(drawn().filter(function(d) { return /^you[^:]*: quick after the notes$/.test(d) }).join(" | "),
                 "you: quick after the notes", "one card of it, its turn's")
            // A prompt on its way, not queued: no Send Now in its menu.
            view.sentPrompts.append({ text: "on its way", after: 1e12, since: Date.now(), queued: false, wasQueued: false, leftAt: 0, command: false })
            view.scrollToEnd(false)
            until(function() { var b = bubbleOf("on its way"); return !!b && inSight(named(b, "repliesCard")) }, "a prompt on its way, in sight")
        },
        function() {
            contextClick(named(bubbleOf("on its way"), "repliesCard"))
            until(function() { return menuShown() !== "" }, "its menu")
        },
        function() {
            check(menuShown().indexOf("Send Now") < 0, "no Send Now: " + menuShown())
            view.cardMenu.dismiss()
            view.sentPrompts.clear()
            view._queuedCount = 0
            // ---- Escape: the turn stopped
            typeAndSend("eighth task")
            until(function() { return working() && view._works }, "a turn at work once more")
        },
        function() {
            escapesWere = escapes()
            view.promptBox.text = "a draft"
            pressEscape()
            pressEscape()
            until(function() { return transcript().indexOf("[Request interrupted by user]") >= 0 }, "Escape with text in the box: the turn stopped")
        },
        function() {
            same(escapes(), escapesWere + 1, "one Escape for two in a row")
            same(view.promptBox.text, "a draft", "the text kept")
            view.promptBox.text = ""
            until(function() { return !working() && drawn().indexOf("now") < 0 }, "Now gone")
        },
        function() {
            var d = drawn()
            same(d[d.length - 1], "you: eighth task", "the stopped turn's prompt last, no answer")
            // ---- reads as they may fall, handed to the view as the reader
            // gives them: two prompts sent one after the other, the second
            // not yet in the queue as the turn of the first is read, in that
            // read and the next
            var at = 1e9
            view.sentPrompts.append({ text: "one", after: at, since: Date.now(), queued: false, wasQueued: false, leftAt: 0, command: false })
            view.sentPrompts.append({ text: "two", after: at, since: Date.now(), queued: false, wasQueued: false, leftAt: 0, command: false })
            var read = { turns: [{ at: at + 1, prompt: "one", ended: false, replies: [] }], queued: [] }
            view._take(read)
            same(sentTexts(), "two", "the first gone with its turn read")
            view._take(read)
            same(sentTexts(), "two", "the second still on its way in the next read")
            // Taken from the queue, its turn not read yet: kept 3 s, then gone.
            view._take({ turns: read.turns, queued: ["two"] })
            same(sentTexts(), "two (queued)", "the second in the queue")
            view._take(read)
            same(sentTexts(), "two", "out of the queue, no turn of its own yet: kept")
            pause(3100)
        },
        function() {
            view._take({ turns: [{ at: 1e9 + 1, prompt: "one", ended: false, replies: [] }], queued: [] })
            same(sentTexts(), "", "gone 3 s on: taken back to the tool's prompt")
            same(all(view, function(i) { return i.pulsing === true }, false).length, 0, "none queued: nothing fading")
            // ---- a narrow pane: Send Now inside the card, before its label
            probe.reduceMotion(true)
            a.width = 360
            typeAndSend("ninth task")
            until(function() { return working() && view._works }, "a turn at work, the pane narrow")
        },
        function() {
            typeAndSend("a long one, as wide as the pane lets a card of the person's be, and more words after it")
            until(function() { var b = bubbleOf("a long one, as wide as the pane lets a card of the person's be, and more words after it"); return !!b && b.queued && inSight(cardOf(b.text)) }, "queued, in sight")
        },
        function() {
            var text = "a long one, as wide as the pane lets a card of the person's be, and more words after it"
            var b = bubbleOf(text), card = rectOf(cardOf(text)), tool = rectOf(sendNowOf(text))
            var label = rectOf(all(b, function(i) { return i.objectName === "repliesLabel" }, true)[0])
            same(b.sendNowOutside, false, "no room left of the card")
            check(tool.x >= card.x + 1 && tool.right <= card.right && tool.y >= card.y && tool.bottom <= card.bottom,
                  "Send Now inside the card: " + shown(tool) + " / card " + shown(card))
            check(label.x >= tool.right, "before its label: " + Math.round(tool.right) + " / " + Math.round(label.x))
            var labelItem = all(b, function(i) { return i.objectName === "repliesLabel" }, true)[0]
            var lineMiddle = label.y + labelItem.height / Math.max(1, labelItem.lineCount) / 2
            check(Math.abs((tool.y + tool.bottom) / 2 - lineMiddle) <= 1.5, "on its label's first line: " + ((tool.y + tool.bottom) / 2).toFixed(1) + " / " + lineMiddle.toFixed(1))
            picture("narrow")
            sendNowsWere = times(standinRead(), "\u0018\u0013")
            clickItem(a, sendNowOf(text))
            until(function() { return times(standinRead(), "\u0018\u0013") === sendNowsWere + 1 }, "a click on it: ⌃X ⌃S sent")
        }
    ]
}
