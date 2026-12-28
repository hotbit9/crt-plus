// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's Chat View shows no Now while Claude Code only waits for an agent
// of its own in the background: its turn ended in the transcript, nothing
// woke it since, its title's mark turning all the same (as Claude Code
// 2.1.353 was measured to keep it), the agent drawn under its prompt and so
// in the caption under the box. Its AI tool is ai-standin.zsh, sent "agent
// …" from the box: Now as the prompt is on its way, its answer read, then
// none for as long as the agent works, the caption showing it and the tool
// working by its title; in Now's place a calm line of what the tool's turn
// ended with over its prompt ("✻ Waiting for 1 background agent to finish"):
// "Waiting for 1 background agent", with no spinner and no clock. The view
// opened again meanwhile shows no Now either, how soon it knows told, and
// the waiting line. The agent's end wakes the tool, a turn that works
// without a word: Now again, the waiting line gone, Now gone as its reply is
// read and its mark rests. A prompt sent while an agent works: Now a second
// after, the waiting line gone at once, Now kept as its turn works past the
// prompt's being read, the agent still in the caption; gone as the turn
// ends. The line's forms read from screens made up: any count and wording
// kept as the tool has it, none for one above a newer turn's, a reply's
// words, a turn's time, or a screen with no box. A shell left running ("✻
// Cooked for 1s · done 11:33 AM · 1 shell still running") in Now's place and
// the caption too, the tool's title at rest, until its footer names it no
// more. Drawn into PICTURES, when set. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    patience: 20000
    readonly property string aiId: "babababa-2222-4333-8444-555555555555"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    // How often Now went from sight and came into it, since follow().
    property int hidden: 0
    property int shown: 0
    property real at: 0
    // The view made again: whether Now was to be in sight as it was made,
    // then each change of it, ms after.
    property var madeShown: undefined
    property real madeAt: 0
    property var changes: []
    // Of the frames prepared since, how many and how many with Now in them.
    property int frames: 0
    property int framesWithNow: 0
    function framed() {
        var v = ai.terminal.repliesView
        if (!v) return
        frames++
        if (v.nowShown) framesWithNow++
    }

    function nowLine() { return named(view, "repliesNow") }
    function nowSeen() { return view.nowShown && nowLine().visible }
    function work() { var w = named(view, "repliesCaptionWork"); return w && w.visible ? w.text : "" }
    // The waiting line in Now's place.
    function waitCard() { return named(view, "repliesWaiting") }
    function waitSeen() { var w = waitCard(); return !!w && w.visible }
    function waitText() { return waitSeen() ? waitCard().text : "" }
    readonly property string rule: "────────────────────────────────────────"
    /// What the view reads of a screen made up of `rows` over Claude Code's
    /// box holding `draft` (rows), its footer with an agent under it: the
    /// waiting line's words, null for nothing read.
    function waitingOf(rows, draft) {
        var box = (draft || ["❯ "]).concat([rule, "  ⏵⏵ auto mode on (shift+tab to cycle) · ↓ to manage", "",
                                            "  ⏺ main", "  ◯ general-purpose  Sleeping                    0s · ↓ 1.2k tokens"])
        view.readFooter(["⏺ Earlier.", ""].concat(rows, ["", rule], box).join("\n"))
        return view.footer ? view.footer.waiting : null
    }
    /// The same of a screen whose footer is `footer`: the words of the line
    /// in Now's place, and the caption's.
    function restOf(rows, footer) {
        view.readFooter(["⏺ Earlier.", ""].concat(rows, ["", rule, "❯ ", rule, footer]).join("\n"))
        return view._waitingWords + " | " + view.caption.work
    }
    function follow() {
        var n = nowLine()
        hidden = 0
        shown = 0
        n.visibleChanged.connect(function() { if (n.visible) shown++; else hidden++ })
    }
    function typeAndSend(words) {
        view.promptBox.text = words
        probe.key(a, Qt.Key_Return)
    }
    function answered(words) {
        return all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible && i.text === words }, true).length > 0
    }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/background-" + name + ".png"
        view.grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    function made() {
        var v = ai.terminal.repliesView
        if (!v || madeShown !== undefined) return
        madeShown = v.nowShown
        madeAt = Date.now()
        changes = []
        v.nowShownChanged.connect(function() { changes = changes.concat([(v.nowShown ? "shown " : "gone ") + (Date.now() - madeAt) + " ms"]) })
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            probe.run("rm -f ~/.claude/standin-" + aiId + ".footer")
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 12000 0 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            follow()
            check(!nowSeen(), "at rest: no Now")
            // ---- an agent left working in the background
            typeAndSend("agent one")
            until(function() { return nowSeen() }, "Now, as the prompt is sent")
        },
        function() {
            until(function() { return answered("Answer 1: agent one") && work() !== "" }, "its answer read, the agent under the box")
        },
        function() {
            at = Date.now()
            pause(3000)
        },
        function() {
            same(work(), "general-purpose: Sleeping", "the caption shows the agent")
            same(ai.terminal.aiState, "working", "the tool works by its title")
            check(!nowSeen(), "no Now while only the agent works, 3 s after the caption showed it (hidden "
                  + hidden + " times)")
            same(waitText(), "Waiting for 1 background agent", "in Now's place, the tool's end line")
            var w = waitCard(), answer = all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible }).pop()
            check(!!w && w.parent === nowLine().parent && !!answer
                  && w.mapToItem(view, 0, 0).y >= answer.mapToItem(view, 0, answer.height).y,
                  "where Now goes: in its column, under the last answer")
            check(!!w && all(w, function(i) { return String(i).indexOf("QQuickCanvasItem") === 0 }).length === 0
                  && all(w, function(i) { return i.text !== undefined && /\d+s\b/.test(i.text) }).length === 0,
                  "calm: no spinner, no clock")
            picture("agent")
            pause(200)
        },
        function() {
            // ---- the view made again meanwhile
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "the view gone")
        },
        function() {
            ai.terminal.repliesViewChanged.connect(made)
            a.afterAnimating.connect(framed)
            ai.terminal.repliesOnly = true
            made()
            until(function() { view = ai.terminal.repliesView; return !!view && view._loaded && view.footer !== null }, "the view again, read")
        },
        function() { pause(300) },
        function() {
            ai.terminal.repliesViewChanged.disconnect(made)
            a.afterAnimating.disconnect(framed)
            say("      made again: Now " + (madeShown ? "" : "not ") + "to be in sight as it was made; then "
                + (changes.length ? changes.join(", ") : "no change"))
            same(framesWithNow, 0, "no frame drawn with Now in it, of the " + frames + " prepared as the view was made again")
            check(!nowSeen() && work() !== "", "made again while the agent works: no Now, the agent under the box")
            same(waitText(), "Waiting for 1 background agent", "made again: the waiting line")
            same(ai.terminal.aiState, "working", "the tool still works by its title")
            follow()
            // ---- the agent's end wakes the tool
            until(function() { return nowSeen() }, "Now, as the agent's end wakes the tool")
        },
        function() {
            say("      woken " + (Date.now() - at) + " ms after the agent was first seen alone")
            same(work(), "", "its box drawn with no agent under it")
            check(!answered("Agent done: agent one"), "Now before the woken turn's reply")
            check(!waitSeen(), "woken: no waiting line")
            picture("woken")
            pause(200)
        },
        function() {
            until(function() { return answered("Agent done: agent one") && !nowSeen() }, "the woken turn's reply, then no Now")
        },
        function() {
            // ---- a prompt sent while an agent works
            typeAndSend("agent two")
            until(function() { return answered("Answer 2: agent two") && work() !== "" }, "the second answer, an agent under the box")
        },
        function() { pause(3000) },
        function() {
            check(!nowSeen(), "no Now while the second agent works")
            same(waitText(), "Waiting for 1 background agent", "the second agent: the waiting line again")
            // ---- the line's forms, from screens made up (read at once, before
            // the next reading of the terminal's)
            same(waitingOf(["✻ Waiting for 2 background agents to finish"]), "2 background agents", "two agents")
            same(waitText(), "Waiting for 2 background agents", "two agents: its words in the view")
            same(waitingOf(["✻ Waiting for 1 background agent and 1 workflow to finish"]), "1 background agent and 1 workflow",
                 "any wording, as the tool has it")
            same(waitingOf(["✻ Waiting for background work to finish"]), "background work", "no count")
            same(waitingOf(["✻ Waiting for 1 background agent to finish"], ["❯ a draft that the person", "  wraps over two rows"]),
                 "1 background agent", "over a draft of two rows in the box")
            same(waitingOf(["✻ Waiting for 1 background agent to finish", "", "⏺ Woken.", "", "✢ Thinking… (3s · esc to interrupt)"]), "",
                 "none for one above a newer turn's")
            check(!waitSeen() && !nowSeen(), "none read: no waiting line")
            same(waitingOf(["⏺ Waiting for CI to finish"]), "", "none for a reply's words")
            same(waitingOf(["✻ Cooked for 1m 17s · done 6:41 PM"]), "", "none for a turn's time")
            view.readFooter("✻ Waiting for 1 background agent to finish\n\n❯ ")
            same(view.footer, null, "nothing read with no box")
            view._readFooterNow()
            same(waitText(), "Waiting for 1 background agent", "the terminal's screen read again")
            follow()
            typeAndSend("silent three")
            at = Date.now()
            check(!nowSeen() && view.nowShown, "no Now at once, as a prompt is sent")
            check(!waitSeen(), "the waiting line gone at once")
            until(function() { return nowSeen() }, "Now, a while after")
        },
        function() {
            check(Date.now() - at >= 950 && Date.now() - at < 1500, "a second after: " + (Date.now() - at) + " ms")
            same(nowLine().elapsed, "0s", "its clock from 0")
            until(function() { return !view._onItsWay }, "the prompt read as its turn")
        },
        function() { pause(2500) },
        function() {
            check(nowSeen() && hidden === 0, "Now kept as its turn works, past the prompt's being read: hidden " + hidden + " times")
            check(!waitSeen(), "no waiting line while its turn works")
            same(work(), "general-purpose: Sleeping", "the agent still under the box")
            same(ai.terminal.aiState, "working", "the tool works by its title")
            until(function() { return answered("Answer 3: silent three") && !nowSeen() }, "its answer, then no Now")
        },
        function() {
            same(ai.terminal.aiState === "working", false, "the tool at rest by its title")
            // The caption read again, its box drawn with no agent under it.
            until(function() { return work() === "" }, "no agent under the box")
        },
        function() {
            check(!nowSeen() && !waitSeen(), "no Now, no waiting line at rest")
            // ---- a shell left running
            var ended = "✻ Cogitated for 2m 59s · done 11:33 AM · "
            same(restOf([ended + "1 shell still running"], "  ⏵⏵ auto mode on · 1 shell · ↓ to manage"), "1 shell still running | 1 shell", "a shell")
            same(restOf([ended + "2 shells still running"], "  ⏵⏵ auto mode on · 2 shells · esc to interrupt · ↓ to manage"),
                 "2 shells still running | 2 shells", "two")
            same(restOf([ended + "1 shell", "  still running"], "  ⏵⏵ auto mode on · 1 shell"), "1 shell still running | 1 shell", "wrapped in a narrow pane")
            same(restOf([ended + "1 shell still running"], "  ⏵⏵ auto mode on (shift+tab to cycle)"), " | ", "none once the shell is gone")
            same(restOf(["⏺ It is · 1 shell still running"], "  ⏵⏵ auto mode on · 1 shell · ↓ to manage"), " | 1 shell", "none for a reply's words")
            same(restOf(["✻ Cooked for 1s"], "  ⏵⏵ auto mode on · 2 background tasks · ↓ to manage"), " | 2 background tasks", "tasks of another kind")
            leaveShell(aiId)
            typeAndSend("shell four")
            until(function() { return answered("Answer 4: shell four") && waitSeen() }, "its answer, a shell left running")
        },
        function() { pause(1500) },
        function() {
            same(waitText() + " | " + work(), "1 shell still running\nServe the page | 1 shell", "in Now's place, with what it does, and under the box")
            check(!nowSeen() && ai.terminal.aiState !== "working", "no Now, the tool at rest by its title")
            picture("shell")
            pause(200)
        },
        function() {
            // ---- a short turn after it, the shell gone
            probe.run("rm ~/.claude/standin-" + aiId + ".footer")
            typeAndSend("quick five")
            until(function() { return answered("Answer 5: quick five") && !nowSeen() }, "a short turn's answer")
        },
        function() { same(waitText() + " | " + work(), " | ", "the shell's line gone with it") }
    ]
}
