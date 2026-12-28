// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Chat View's sounds beyond a reply printing in the focused pane
// (printing.qml). A prompt sent from the box buzzes (PrintingSound.sent), once
// for each prompt sent: with Return, the Send button, a command, one queued
// as the tool works; none for one refused, one from a remote client or
// another tool, Escape, with Mute printing sounds, or a profile without its
// sound; after a printing's closing note when it ends with the send. Play
// sounds from panes not in focus, off as shipped: off, a pane without the
// keyboard is silent as its reply prints; on, it sounds, the mute still
// silencing all. Two panes printing at once no louder than one, one ending
// leaving the other's sound on. Silent here (no audio output): what would
// play is rendered and measured. Its AI tools are ai-standin.zsh. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string idOne: "66666666-7777-4888-8999-aaaaaaaaaaa1"
    readonly property string idTwo: "66666666-7777-4888-8999-aaaaaaaaaaa2"
    readonly property var s: app.appSettings
    patience: 30000
    property var ais: []
    property var views: []
    property var box: null
    property real at: 9e12
    property var one: null
    property real before: 0

    function calls() { return printingSound.calls.join("|") }
    function sents(v) { return printingSound.calls.filter(function(c) { return c === "sent " + v._soundOwner }).length }
    function starts(v) { return printingSound.calls.filter(function(c) { return c === "start " + v._soundOwner }).length }
    function press(characters, bare, code, held) { probe.press(a, characters, bare, code, held) }
    function start(leaf, id) { type(leaf, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + id + " 4000 100\n") }
    function typeAndSend(text) { box.text = text; probe.key(a, Qt.Key_Return) }
    function reply(v, text) {
        at += 10
        v._take({ turns: [{ at: at - 1, prompt: "report", ended: true, replies: [{ at: at, text: text }] }], queued: [] })
    }
    readonly property string longReply: {
        var p = []
        for (var i = 0; i < 8; i++) p.push("Paragraph " + (i + 1) + ": the drive is nominal, the crew asleep, the course held as set.")
        return p.join("\n\n")
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1400; a.height = 800; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "two panes") },
        function() {
            ais = leaves(a, 0)
            same(s.soundsFromUnfocusedPanes, false, "Play sounds from panes not in focus: off as shipped")
            start(ais[0], idOne)
            start(ais[1], idTwo)
            until(function() { return ais.every(function(l, i) { return l.terminal.aiRunning && l.terminal.aiSession && l.terminal.aiSession.sessionId === [idOne, idTwo][i] }) }, "an AI tool in each")
        },
        function() {
            // Each pane's profile prints, with its sound.
            for (var i = 0; i < 2; i++) {
                var p = ais[i].terminal.profileSettings
                p.slowPrinting = true
                p.printingSound = true
                p.printingSoundVolume = 0.7
            }
            until(function() { return ais.every(function(l) { var p = l.terminal.profileSettings; return p.slowPrinting && p.printingSound }) }, "both profiles with the sound")
        },
        function() {
            probe.reduceMotion(true)
            ais[0].terminal.repliesOnly = true
            ais[1].terminal.repliesOnly = true
            until(function() {
                t.views = ais.map(function(l) { return l.terminal.repliesView })
                return views.every(function(v) { return !!v && v.opacity === 1 && v._loaded })
            }, "a Chat View in each")
        },
        function() {
            view = views[0]
            box = view.promptBox
            box.forceActiveFocus()
            printingSound.clearCalls()
            // ---- Return
            typeAndSend("quick one")
            same(sents(view), 1, "Return: its buzz")
            until(function() { return !view.printing && !view._works }, "its reply printed")
        },
        function() {
            // ---- the Send button
            printingSound.clearCalls()
            box.text = "quick two"
            var b = named(view, "repliesSend"), p = b.mapToItem(null, b.width / 2, b.height / 2)
            probe.clickInView(a, p.x, p.y, false, 0, 1)
            until(function() { return box.text === "" }, "the Send button: sent")
        },
        function() {
            same(sents(view), 1, "the Send button: its buzz")
            until(function() { return !view.printing && !view._works }, "its reply printed")
        },
        function() {
            // ---- a command
            printingSound.clearCalls()
            typeAndSend("/cost now")
            same(sents(view), 1, "a command: its buzz")
            pause(600)
        },
        function() {
            until(function() { return !view.printing && !view._works }, "the command done")
        },
        function() {
            // ---- one queued as the tool works
            typeAndSend("a long task")
            until(function() { return view._works }, "the tool at work")
        },
        function() {
            printingSound.clearCalls()
            typeAndSend("quick queued")
            same(sents(view), 1, "queued: its buzz")
            // ---- refused: nothing to send
            typeAndSend("   ")
            same(sents(view), 1, "nothing to send: none")
            // ---- from a remote client or another tool
            ais[0].terminal.promptGiven("from elsewhere", null)
            same(sents(view), 1, "a prompt from elsewhere: none")
            // ---- Escape
            box.text = ""
            press("\u001b", "\u001b", 53, 0)
            same(sents(view), 1, "Escape: none")
            // ---- muted
            s.mutePrintingSounds = true
            typeAndSend("quick muted")
            same(sents(view), 1, "muted: none")
            s.mutePrintingSounds = false
            // Not only the first of the two queued: it rests between them.
            until(function() { return !view._works && view._turnRests && view._notesTurn.prompt === "quick muted" }, "the tool's turns over")
        },
        function() { until(function() { return !view.printing }, "and printed") },
        function() {
            // ---- only the prompts muted: the replies still sound
            printingSound.clearCalls()
            s.mutePromptSounds = true
            // Without a word for more than the second Now waits.
            typeAndSend("silent quiet")
            same(sents(view), 0, "prompts muted: none")
            same(view._sendSounds, true, "the replies' sound not muted")
            s.mutePromptSounds = false
            until(function() { return view._printKey === "now" }, "\"Thinking…\" printing")
        },
        function() {
            // ---- the app's own word for the wait: nothing over the buzz
            check(view._printText.startsWith("Thinking") && view._printQuiet, "Now's line: " + view._printText)
            same([view._sounds, starts(view)].join(), "false,0", "it prints with no sound")
            // Its reply may be read a moment after the turn is over.
            until(function() { return starts(view) === 1 }, "its reply with its sound")
        },
        function() { until(function() { return !view._works && !view.printing }, "and printed") },
        function() {
            // ---- the send while a reply prints: the buzz after its closing note
            printingSound.clearCalls()
            reply(view, longReply)
            check(view.printing, "a reply printing")
            pause(400)
        },
        function() {
            // Return as the Mac hands it over, with its text: it skips.
            box.text = "quick while printing"
            press("\r", "\r", 36, 0)
            var c = calls().split("|"), stop = c.indexOf("stop " + view._soundOwner), sent = c.indexOf("sent " + view._soundOwner)
            check(stop >= 0 && sent > stop, "the printing skipped, then the buzz: " + calls())
            var r = printingSound.render(0.6)
            check(r.peak <= 1 && r.rms > 0.005, "closing note and buzz, unclipped: " + JSON.stringify(r))
            until(function() { return !view._works && !view.printing }, "its reply printed")
        },
        function() {
            // ---- a profile without the sound
            ais[0].terminal.profileSettings.printingSound = false
            until(function() { return !view._sendSounds }, "no sound in its profile")
        },
        function() {
            printingSound.clearCalls()
            typeAndSend("quick silent")
            same(sents(view), 0, "a profile without it: none")
            ais[0].terminal.profileSettings.printingSound = true
            until(function() { return !view._works && !view.printing && view._sendSounds }, "the sound back")
        },
        function() {
            // ---- a pane without the keyboard: off, silent
            root(a, 0).focusPane(ais[1])
            views[1].promptBox.forceActiveFocus()
            check(!view.activeFocus && views[1].activeFocus, "the second pane with the keyboard")
            printingSound.clearCalls()
            reply(view, longReply)
            check(view.printing, "the first pane's reply printing")
            pause(300)
        },
        function() {
            same(starts(view), 0, "off: no sound from the pane without the keyboard")
            same(view._sendSounds, false, "nor the buzz")
            // ---- on
            s.soundsFromUnfocusedPanes = true
            pause(300)
        },
        function() {
            same(starts(view), 1, "on: its sound")
            same(view._sendSounds, true, "and its buzz")
            // ---- muted, on or not
            s.mutePrintingSounds = true
            same(calls().split("|").pop(), "stop " + view._soundOwner, "muted: stopped")
            same([view._sounds, view._sendSounds].join(), "false,false", "and none")
            s.mutePrintingSounds = false
            view.skipPrinting()
            pause(200)
        },
        function() {
            // ---- two panes at once, one ending
            printingSound.clearCalls()
            reply(view, longReply + "\n\n" + longReply)
            reply(views[1], longReply + "\n\n" + longReply)
            check(view.printing && views[1].printing, "both printing")
            check(starts(view) === 1 && starts(views[1]) === 1, "both sounding: " + calls())
            view.skipPrinting()
            check(!view.printing && views[1].printing, "the first done, the second printing")
            same(calls().indexOf("stop " + views[1]._soundOwner), -1, "the second's sound on")
            views[1].skipPrinting()
            s.soundsFromUnfocusedPanes = false
            // ---- what plays: two at the level of one, one ending leaving the other's
            // The sounds of the checks above, one after another, played out first.
            printingSound.render(10)
            same(printingSound.render(0.3).peak, 0, "nothing left of them")
            printingSound.print("A", 0.7, false, "computer")
            printingSound.render(0.5)
            var alone = printingSound.render(1)
            printingSound.print("B", 0.7, false, "computer")
            printingSound.render(0.3)
            var both = printingSound.render(1)
            printingSound.stop("A")
            printingSound.render(0.4)
            var after = printingSound.render(1)
            printingSound.stop("B")
            printingSound.render(0.5)
            var quiet = printingSound.render(0.3)
            say("one: " + JSON.stringify(alone) + ", two: " + JSON.stringify(both) + ", one ended: " + JSON.stringify(after))
            check(both.rms <= alone.rms * 1.45 && both.peak < 1, "two no louder than one, unclipped")
            check(after.rms > alone.rms * 0.7 && after.rms < alone.rms * 1.3, "one ended: the other's on, as loud as one")
            same(quiet.peak, 0, "silent once both stopped")
            // ---- the buzz: short, about as loud as the printing
            printingSound.sent("C", 0.7, "buzz")
            var buzz = printingSound.render(0.5)
            var rest = printingSound.render(0.3)
            say("buzz: " + JSON.stringify(buzz))
            check(buzz.peak > 0.05 && buzz.peak <= alone.peak * 1.2, "the buzz heard, not much louder than the printing")
            same(rest.peak, 0, "over within half a second")
        }
    ]
}
