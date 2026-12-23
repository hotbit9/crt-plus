// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The Now line of a pane's Chat View tells how long its AI tool has
// worked, after its words: "0s" as it shows, a second a tick, none missed nor
// told twice, in each look and at another text size the same clock. A reply
// read as the tool goes on takes it back to 0, Now staying in sight. A view
// opened again while the tool works goes on with the clock of the one it was
// opened in place of; one that has none of it, as the pane's first, which
// did not see the tool start, counts from the time the transcript gives that
// reply. While the tool waits for the person, a question drawn on its screen
// as Claude Code asks one, the question card in Now's place, no time and no
// clock; as it goes on, from 0 again. As the turn ends, Now goes and so does the clock,
// which does not run at rest either. Woken after its turn ended, as Claude
// Code is by a task of its own, the tool works with no word in its
// transcript: a view opened again goes on with the same clock, one with none
// of it counts from the wake, not from 0, and so do the view in another look
// and in another window, its tab moved there.
// "1m 05s" past a minute, "1h 02m" past an hour; VoiceOver is told it by
// the minute. Its AI tool is ai-standin.zsh, sent a prompt from the box; the
// reply is written into its transcript as Claude Code writes one. Each look
// drawn into PICTURES, when set. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "77777777-8888-4999-aaaa-bbbbbbbbbbbb"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    property var view: null
    // The clock's readings as they changed, and how often Now went from
    // sight, since follow().
    property var seen: []
    property int hidden: 0
    property real sentAt: 0
    property real repliedAt: 0
    property string lookWas: ""
    property real sizeWas: 0
    property int before: 0
    property real liveFrom: 0

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }
    function nowLine() { return named(view, "repliesNow") }
    function elapsed() { return nowLine().elapsed }
    function seconds() { return parseInt(elapsed(), 10) }
    function follow() {
        var n = nowLine()
        seen = [n.elapsed]
        hidden = 0
        n.elapsedChanged.connect(function() { seen = seen.concat([n.elapsed]) })
        n.visibleChanged.connect(function() { if (!n.visible) hidden++ })
    }
    function typeAndSend(text) {
        view.promptBox.text = text
        probe.key(a, Qt.Key_Return)
    }
    function answered(text) {
        return all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible && i.text === text }, true).length > 0
    }
    /// A reply of the tool's as it works, in its transcript as Claude Code
    /// writes one: its words, the end of its turn, which the tool's next step
    /// goes on from.
    function reply(text) {
        var record = { timestamp: new Date().toISOString(), type: "assistant",
                       message: { id: "mid", content: [{ type: "text", text: text }], stop_reason: "end_turn",
                                  usage: { input_tokens: 100, output_tokens: 10 } } }
        probe.run("printf '%s\\n' '" + JSON.stringify(record).replace(/'/g, "'\\''") + "' >> ~/.claude/projects/-standin/" + aiId + ".jsonl")
    }
    readonly property var looks: ["crtPlus", "profileColors", "profileFont"]
    function pickLook(look) { a.paneActions.repliesLookActions[looks.indexOf(look)].trigger() }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/elapsed-" + name + ".png"
        view.grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    /// Each look, drawn; a picture is taken of the next frame, so nothing
    /// changes in the step that asks for it.
    /// The view turned off and on as the tool works: the same clock, `what`.
    function openedAgain(what) {
        return [
            function() {
                liveFrom = view._nowFrom
                ai.terminal.repliesOnly = false
                until(function() { return !ai.terminal.repliesView }, "the view gone")
            },
            function() { pause(1500) },
            function() {
                ai.terminal.repliesOnly = true
                until(function() { view = ai.terminal.repliesView; return !!view && view._loaded && nowLine().visible }, "the view again, read, Now shown")
            },
            function() {
                say("      " + what + ": the view as it was counted from " + (liveFrom - sentAt) + " ms after the prompt, opened again from "
                    + (view._nowFrom - sentAt) + " ms")
                same(view._nowFrom - liveFrom, 0, what + ": opened again, the same clock")
                pause(10)
            }
        ]
    }
    function drawn() {
        var out = []
        looks.forEach(function(look) {
            out.push(function() { pickLook(look); pause(200) })
            out.push(function() { check(nowLine().visible && seconds() >= 3, "still counting, " + look + ": " + elapsed()); picture(look); pause(200) })
        })
        return out
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 16000 300 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            lookWas = app.appSettings.repliesLook
            sizeWas = app.appSettings.repliesTextSize
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            // ---- its forms, as told and to VoiceOver
            same([0, 999, 12000, 65000, 3600000, 3720000].map(view._elapsedOf).join(", "), "0s, 1s, 12s, 1m 05s, 1h 00m, 1h 02m",
                 "seconds, minutes and seconds, hours and minutes")
            same([30000, 61000, 125000, 3600000, 3720000, 7380000].map(view._spokenElapsed).join("; "),
                 "for less than a minute; for 1 minute; for 2 minutes; for 1 hour; for 1 hour 2 minutes; for 2 hours 3 minutes",
                 "to VoiceOver by the minute")
            // ---- at rest: no Now, no clock
            follow()
            check(!nowLine().visible && !nowLine().ticking, "at rest: no Now, no clock running")
            typeAndSend("first task")
            sentAt = Date.now()
            until(function() { return nowLine().visible }, "Now, as the prompt is sent")
        },
        function() {
            same(elapsed(), "0s", "0s as it shows")
            check(nowLine().ticking, "its clock running")
            check(named(view, "repliesNowElapsed").visible, "the time drawn after its words")
            check(/, for less than a minute$/.test(nowLine().Accessible.name), "VoiceOver told the time by the minute: " + nowLine().Accessible.name)
            until(function() { return elapsed() === "3s" }, "3s")
        },
        function() {
            same(seen.join(" "), "0s 1s 2s 3s", "a second a tick, none missed nor told twice")
            var late = Date.now() - sentAt
            check(late >= 2900 && late < 4300, "3s some 3 s after the prompt was sent: " + late + " ms")
        }
    ].concat(drawn(), [
        function() {
            // ---- another text size: the same clock
            var was = seconds()
            app.appSettings.repliesTextSize = sizeWas + 4
            pause(300)
            check(seconds() >= was, "at another text size, the same clock: " + was + " then " + elapsed())
            app.appSettings.repliesTextSize = sizeWas
            app.appSettings.repliesLook = lookWas
        },
        function() {
            // ---- a reply read as the tool works: from 0 again, Now kept
            check(seconds() >= 4, "4s or more before the reply: " + elapsed())
            reply("Halfway: first task")
            repliedAt = Date.now()
            until(function() { return answered("Halfway: first task") }, "the reply, read")
        },
        function() {
            check(nowLine().visible && hidden === 0, "Now kept in sight: hidden " + hidden + " times")
            check(elapsed() === "0s", "0s as the reply is read: " + elapsed() + " (" + seen.join(" ") + ")")
            until(function() { return elapsed() === "2s" }, "2s since the reply")
        },
        function() {
            var at = seen.lastIndexOf("0s")
            same(seen.slice(at).join(" "), "0s 1s 2s", "counted again from 0")
        }
    ], openedAgain("after a reply"), [
        function() {
            // ---- with no clock of a view before: from the reply's time
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "the view gone")
        },
        function() {
            ai.terminal.repliesClock = null
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view._loaded && nowLine().visible }, "the view again, read, Now shown")
        },
        function() { pause(1100) },
        function() {
            var sinceReply = Math.floor((Date.now() - repliedAt) / 1000), sincePrompt = Math.floor((Date.now() - sentAt) / 1000)
            check(Math.abs(seconds() - sinceReply) <= 1 && seconds() < sincePrompt - 1,
                  "from the reply's time in the transcript: " + elapsed() + ", " + sinceReply + " s since the reply, " + sincePrompt + " s since the prompt")
            // ---- a question waits: no time, no clock; then from 0
            follow()
            drawQuestion(ai)
            until(function() { return view.paused }, "a question on its screen, read")
        },
        function() {
            check(named(view, "repliesQuestion").visible && !nowLine().visible && elapsed() === "" && !nowLine().ticking,
                  "waiting for the person: the question in Now's place, no time, no clock")
            questionGone(ai)
            until(function() { return !view.paused && nowLine().visible }, "the question gone, Now back")
        },
        function() {
            same(elapsed(), "0s", "going on: from 0")
            check(nowLine().ticking, "its clock running again")
            // ---- the turn ends: Now and its clock gone
            until(function() { return answered("Answer 1: first task") && !nowLine().visible }, "the answer, Now gone")
        },
        function() {
            check(!nowLine().ticking, "no clock running once the turn has ended")
            pause(1500)
        },
        function() {
            check(!nowLine().visible && !nowLine().ticking, "still at rest: no Now, no clock")
            // ---- woken after the turn ended, at work with no word: a view
            // opened again counts from the wake
            typeAndSend("woken task")
            sentAt = Date.now()
            until(function() { return answered("Answer 2: woken task") }, "its answer")
        },
        function() { until(function() { return nowLine().visible && seconds() >= 5 }, "Now, 5s on, woken") }
    ], openedAgain("woken"), [
        function() {
            // ---- with no clock of a view before: from the wake
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "the view gone")
        },
        function() {
            ai.terminal.repliesClock = null
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view._loaded && nowLine().visible }, "the view again, read, Now shown")
        },
        function() { pause(1100) },
        function() {
            // The wake comes some 0.6 s after the prompt: the answer 0.15 s
            // on, written 0.3 s later, the wake 0.1 s after it.
            var since = (Date.now() - sentAt) / 1000
            check(seconds() >= 7 && seconds() <= since, "woken, opened again: from the wake, " + elapsed() + ", "
                  + since.toFixed(1) + " s since the prompt")
            follow()
            before = seconds()
            pickLook("profileColors")
        },
        function() { pause(1100) },
        function() {
            check(seconds() > before && nowLine().ticking, "another look: the same clock, " + before + " then " + elapsed())
            pickLook(lookWas)
            tabsOf(a).addTab()
            until(function() { return a.tabCount === 2 && leaves(a, 1).length === 1 && ready(a, 1) }, "a second tab")
        },
        function() {
            before = seconds()
            tabsOf(a).moveTabToNewWindow(0)
            until(function() { return app.windows.length === 2 }, "its tab in a window of its own")
        },
        function() {
            a = app.windows[1]
            until(function() { view = ai.terminal.repliesView; return !!view && view._loaded && nowLine().visible && leaves(a, 0)[0] === ai },
                  "its view there, Now shown")
        },
        function() { pause(1100) },
        function() {
            var since = (Date.now() - sentAt) / 1000
            check(seconds() > before && seconds() <= since && nowLine().ticking, "in another window: the same clock, " + before
                  + " then " + elapsed() + ", " + since.toFixed(1) + " s since the prompt")
        }
    ])
}
