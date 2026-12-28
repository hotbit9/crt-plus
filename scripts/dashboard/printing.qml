// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's Chat View printing a new reply, as its profile says
// (slowPrinting), with the printing sound (printingSound) from the pane that
// has the keyboard. A profile that holds neither loads with both off, in a
// pane and in Settings. The replies read as the view opens print no more than
// those read before; the tool's next reply prints, then stops, the sound with
// it. A long reply prints its first rows at the start speed, then faster, all
// of it within the longest wait, never stopping inside its table or its code
// block, which show whole; one that grows as it prints goes on from where it
// is. What the tool says on its way prints on Now's line the same, as much as
// the line holds, never over a reply. A click in the view or a key typed shows the rest at once, the key in
// the box; Escape does not, and still stops the tool's turn. The sound stops
// as the view loses the keyboard and comes back with it, stops with Mute
// printing sounds, and never plays for a profile without it; what it plays
// is made (PrintingSound, silent here: no audio output). What printing costs,
// in CPU time of this program. Its AI tool is ai-standin.zsh. cocoa only.
import QtQuick
import "../../app/qml/ProfileTools.js" as ProfileTools
import "../../app/qml/MarkdownTable.js" as MarkdownTable
DashboardDriver {
    id: t
    readonly property string aiId: "55555555-6666-4777-8888-999999999999"
    patience: 30000
    property var ai: null
    property var ps: null
    property var box: null
    property var cuts: []
    property var other: null
    property real at: 9e12
    property var used: null
    property real since: 0
    property real before: 0
    property string state: ""

    function press(characters, bare, code, held) { probe.press(a, characters, bare, code, held) }
    function pressEscape() { press("\u001b", "\u001b", 53, 0) }
    function calls() { return printingSound.calls.join("|") }
    function owner() { return view._soundOwner }
    function shownCard() {
        return all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible && i.replyAt === at }, true)[0] || null
    }
    readonly property string longReply: {
        var p = []
        for (var i = 0; i < 12; i++)
            p.push("Paragraph " + (i + 1) + ": the drive is nominal, the crew asleep, the course held as set by the last correction made.")
        return p.slice(0, 4).join("\n\n")
               + "\n\n| Deck | Status | Load |\n|---|---|---:|\n| A | sealed | 12 |\n| B | open | 40 |\n| C | sealed | 7 |\n\n"
               + p.slice(4, 8).join("\n\n")
               + "\n\n```sh\nscan --all\nreport --to bridge\n```\n\n"
               + p.slice(8).join("\n\n")
    }
    /// A new reply, after every other, handed to the view as its reads do.
    function reply(text) {
        at += 10
        view._take({ turns: [{ at: at - 1, prompt: "report", ended: true, replies: [{ at: at, text: text }] }], queued: [] })
    }
    function grow(text) {
        view._take({ turns: [{ at: at - 1, prompt: "report", ended: true, replies: [{ at: at, text: text }] }], queued: [] })
    }
    readonly property string noteText: "Now I look at how the deck report is put together."
    /// What the tool says on its way, no reply yet, as the view's reads do.
    function onItsWay(text) {
        view._take({ turns: [{ at: at, prompt: "report", ended: false, replies: [] }], queued: [], note: text })
        // A turn new to the view has it read its transcript once more: not
        // here, with the tool still at work.
        follower()._request = 0
    }
    /// What reads the view's transcript (TurnFollower).
    function follower() { return Array.prototype.find.call(view.data, function(o) { return o && o.readsLeft !== undefined }) }
    function nowWords() { return all(view, function(i) { return i.objectName === "repliesNowWords" }, true)[0] }
    function typeAndSend(text) {
        view.promptBox.text = text
        probe.key(a, Qt.Key_Return)
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1200; a.height = 800; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            // ---- a profile without the printing keys: both off
            ai = leaves(a, 0)[0]
            ps = ai.terminal.profileSettings
            same([ps.slowPrinting, ps.printingSound, app.appSettings.slowPrinting, app.appSettings.printingSound, app.appSettings.mutePrintingSounds].join(),
                 "false,false,false,false,false", "off as the app starts")
            ps.slowPrinting = true
            ps.printingSound = true
            ps.slowPrintingSpeed = 120
            ps.loadFromString(JSON.stringify({ fontColor: "#ffffff", backgroundColor: "#000000" }))
            same([ps.slowPrinting, ps.printingSound, ps.slowPrintingSpeed, ps.slowPrintingLongest, ps.printingSoundVolume].join(),
                 "false,false,60,6,0.7", "a pane loading a profile with none of them: off, at the defaults")
            app.appSettings.slowPrinting = true
            app.appSettings.printingSound = true
            app.appSettings.loadProfileString(JSON.stringify({ fontColor: "#ffffff" }))
            same([app.appSettings.slowPrinting, app.appSettings.printingSound].join(), "false,false", "Settings loading one: off")
            var saved = JSON.parse(app.appSettings.composeProfileString())
            same([saved.slowPrinting, saved.slowPrintingSpeed, saved.slowPrintingLongest, saved.printingSound, saved.printingSoundVolume].join(),
                 "false,60,6,false,0.7", "a profile saved holds them")
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 6000 100\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() { type(ai, "an earlier question\r"); until(function() { return probe.run("cat ~/.claude/projects/-standin/" + aiId + ".jsonl").indexOf("Answer 1") >= 0 }, "a reply before the view opens") },
        function() {
            app.appSettings.slowPrinting = true
            app.appSettings.printingSound = true
            app.appSettings.printingSoundVolume = 0.5
            until(function() { return ps.slowPrinting && ps.printingSound && ps.printingSoundVolume === 0.5 }, "the pane's profile prints, with its sound")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded && view.feed.contentHeight > 60 }, "its Chat View, read")
        },
        function() {
            box = view.promptBox
            box.forceActiveFocus()
            same(view.printing, false, "the replies read as the view opens: none printing")
            same(calls(), "", "and no sound")
            same(printingSound.silent, true, "the sound silent here: no audio output")
            check(view.activeFocus && view.Window.active, "the view with the keyboard, its window active")
            // ---- the tool's next reply, printed
            typeAndSend("the next question")
            until(function() { return view.printing && !view._printBesides }, "the tool's reply printing")
        },
        function() {
            check(calls().indexOf("start " + owner()) >= 0, "its sound started: " + calls())
            until(function() { return !view.printing }, "and done")
        },
        function() {
            check(calls().indexOf("stop " + owner()) >= 0, "its sound stopped with it: " + calls())
            used = probe.useOfDashboard(a)
            since = Date.now()
            pause(3000)
        },
        function() {
            var now = probe.useOfDashboard(a)
            say("CPU at rest: " + ((now.app - used.app) / (Date.now() - since) * 100).toFixed(1) + "% of a core")
            printingSound.clearCalls()
            // ---- a long one, with a table and a code block
            cuts = []
            view._printShownChanged.connect(function() { if (view.printing) t.cuts.push(view._printCut) })
            used = probe.useOfDashboard(a)
            since = Date.now()
            reply(longReply)
            check(view.printing, "a long reply printing")
            pause(1000)
        },
        function() {
            var n = view._printCut
            check(n >= 30 && n <= 110, "its first rows at the start speed: " + n + " characters at 1 s")
            check(shownCard() && shownCard().text === view._printShown && shownCard().text.length < longReply.length, "its card shows what is printed")
            until(function() { return view._printCut >= longReply.length }, "all of it shown")
        },
        function() {
            var took = (Date.now() - since) / 1000
            check(took <= 6.6, "within the longest wait: " + took.toFixed(2) + " s for " + longReply.length + " characters")
            var now = probe.useOfDashboard(a), cpu = (now.app - used.app) / (Date.now() - since) * 100
            say("CPU while printing " + longReply.length + " characters: " + cpu.toFixed(1) + "% of a core")
            var blocks = MarkdownTable.blocks(longReply), inside = []
            for (var i = 0; i < cuts.length; i++)
                for (var b = 0; b < blocks.length; b++)
                    if (cuts[i] > blocks[b].from && cuts[i] < blocks[b].to) inside.push(cuts[i])
            same(inside.join(), "", "never stopped inside the table or the code block (" + cuts.length + " steps)")
            var c = calls()
            check(c.indexOf("fast " + owner()) >= 0, "the sound ran fast as the printing did")
            check(c.indexOf("paragraph " + owner()) >= 0, "a paragraph's warble")
            until(function() { return !view.printing }, "done, a moment after")
        },
        function() {
            same(shownCard().text, longReply, "the card whole")
            // ---- one that grows as it prints
            cuts = []
            reply(longReply.substring(0, 300))
            pause(1500)
        },
        function() {
            var was = view._printCut
            grow(longReply.substring(0, 1200))
            check(view.printing && view._printCut >= was, "grown: still printing, from where it was (" + was + " → " + view._printCut + ")")
            var back = cuts.filter(function(x, i) { return i > 0 && x < cuts[i - 1] })
            same(back.join(), "", "nothing taken back")
            until(function() { t.state = "printing " + view.printing + ", " + view._printCut + " of " + view._printText.length; return view._printCut >= 1200 }, "all of it shown")
        },
        function() {
            say("grown: " + t.state)
            until(function() { return !view.printing }, "done")
        },
        function() {
            // ---- a click in the view: the rest at once
            reply(longReply)
            pause(500)
        },
        function() {
            var p = view.feed.mapToItem(null, view.feed.width / 2, 20)
            probe.clickInView(a, p.x, p.y, false, 0, 1)
            until(function() { return !view.printing }, "a click: printing over")
        },
        function() {
            same(shownCard().text, longReply, "the card whole at once")
            check(calls().split("|").pop() === "stop " + owner(), "its sound stopped")
            // ---- a key typed
            box.forceActiveFocus()
            box.text = ""
            reply(longReply)
            pause(500)
        },
        function() {
            press("a", "a", 0, 0)
            until(function() { return !view.printing }, "a key typed: printing over")
        },
        function() {
            same(box.text, "a", "the key in the box")
            same(shownCard().text, longReply, "the card whole")
            box.text = ""
            // ---- what the tool says on its way, on Now's line: in a turn
            // that writes nothing while it works, whose own notes would come
            // over those handed in here
            typeAndSend("ponder the deck")
            until(function() { return view._works && probe.run("cat ~/.claude/projects/-standin/" + aiId + ".jsonl").indexOf("ponder the deck") >= 0 }, "the tool at work, its prompt written")
        },
        // Its prompt read. Its record, older than the replies handed in
        // here, never settles the prompt sent: let go by hand.
        function() { pause(700) },
        function() {
            // And its transcript, read every 2 s as it works, would take
            // the notes handed in here away again.
            follower().active = false
            view.sentPrompts.clear()
            until(function() { return view.nowShown && !view._onItsWay && !view.printing }, "Now's line, its turn begun")
        },
        function() {
            printingSound.clearCalls()
            onItsWay(noteText)
            until(function() { return view._printKey === "now" && view._printText === noteText }, "what it says on its way printing")
        },
        function() {
            check(nowWords().text.length < noteText.length, "what it says on its way printing: " + nowWords().text.length + " characters")
            t.before = nowWords().height
            pause(300)
        },
        function() {
            var n = nowWords()
            check(n.text !== "" && noteText.startsWith(n.text) && n.text !== noteText, "so far: " + n.text)
            same(calls(), "start " + owner(), "with its sound")
            until(function() { return nowWords().text === noteText && !printingSound.playing }, "all of it, the sound over")
        },
        function() {
            same(nowWords().height, t.before, "the line as tall from the start")
            // ---- a long one, whole
            onItsWay(longReply)
            until(function() { return view._printText === longReply }, "a long one printing")
        },
        function() {
            view._printFrom -= 5900
            until(function() { return !view.printing }, "all of it, printing over")
        },
        function() {
            check(nowWords().text === longReply && !nowWords().truncated && !printingSound.playing, "the line whole, no sound")
            // ---- "Thinking…" in its place a moment, as for a prompt sent
            // meanwhile, then the same note back: not printed again
            printingSound.clearCalls()
            onItsWay("")
            until(function() { return nowWords().text === qsTr("Thinking…") }, "Thinking… in its place")
        },
        function() {
            onItsWay(longReply)
            pause(200)
        },
        function() {
            same(view.printing, false, "the note back: not printed again")
            same(nowWords().text, longReply, "the note back: whole")
            check(calls().indexOf("start") < 0, "the note back: no sound: " + calls())
            // ---- the profile's own words for "Thinking…"
            ps.thinkingMessages = "ONE…\n\n TWO… "
            onItsWay("")
            var first = view._nowWords
            onItsWay(longReply)
            onItsWay("")
            same([first, view._nowWords].sort().join(), "ONE…,TWO…", "each of the profile's in turn, blank lines left out")
            same(all(view, function(i) { return i.objectName === "repliesNow" }, true)[0].text, qsTr("Now:") + " " + view._nowWords,
                 "a screen reader hears the words shown")
            check(!view._sounds, "the profile's words make no sound")
            ps.thinkingMessages = ""
            same(view._nowWords, qsTr("Thinking…"), "none: the app's words")
            onItsWay(longReply)
            // ---- the session read again from nothing
            view._note = ""
            view._loaded = false
            onItsWay(longReply)
            pause(200)
        },
        function() {
            same(view.printing, false, "the session read again: its note not printed")
            same(nowWords().text, longReply, "the session read again: its note whole")
            // ---- a prompt on its way while the tool works: the note stays
            view.sentPrompts.append({ text: "ok", after: at, since: Date.now(), queued: false, wasQueued: false, leftAt: 0, command: false, pictures: "" })
            check(view._works && view._onItsWay, "a prompt on its way, the tool at work")
            same(nowWords().text, longReply, "the note stays")
            view.sentPrompts.clear()
            // ---- a reply, while Now prints
            onItsWay(noteText)
            until(function() { return view._printText === noteText }, "Now printing again")
        },
        function() {
            reply(longReply)
            check(view.printing && view._printKey !== "now", "a reply: it prints in its place")
            onItsWay("Another note.")
            pause(100)
        },
        function() {
            check(view.printing && view._printText === longReply, "and no note over it")
            // ---- what a command wrote back
            view.skipPrinting()
            view._take({ turns: [], commands: [{ at: 9.1e12, line: "/usage", output: noteText, outAt: 1 }], queued: [] })
            check(view.printing && view._printKey === "output:" + 9.1e12, "a command's output printing")
            view.skipPrinting()
            follower().active = Qt.binding(function() { return view.shown })
            follower().follow()
            until(function() { return !view._works }, "its turn over")
        },
        function() {
            // ---- Escape: the tool's turn stopped, the printing not
            typeAndSend("a long task")
            until(function() { return view._works && view._escapeStops }, "the tool at work again")
        },
        function() {
            view.sentPrompts.clear()
            reply(longReply)
            t.before = view._interruptedAt
            // The click above may have been on a card, which Escape would
            // let go first.
            view.selectCard(null)
            pressEscape()
            until(function() {
                var f = view.Window.activeFocusItem
                t.state = [box.activeFocus, view.activeFocus, view._escapeStops, f ? f.objectName + "/" + f : "none", view._asking, view.selectedCard].join()
                return view._interruptedAt > t.before
            }, "Escape: the tool's turn stopped")
        },
        function() { say("at Escape: " + t.state) },
        function() {
            check(view.printing, "still printing after it")
            // ---- the keyboard elsewhere: the sound stops, the printing not
            printingSound.clearCalls()
            other = Qt.createQmlObject("import QtQuick; Item { focus: true }", a.contentItem)
            other.forceActiveFocus()
            check(!view.activeFocus, "the view without the keyboard")
            same(calls(), "stop " + owner(), "its sound stopped")
            check(view.printing, "printing on")
            pause(300)
        },
        function() {
            same(calls(), "stop " + owner(), "no sound while it has not the keyboard")
            box.forceActiveFocus()
            pause(100)
        },
        function() {
            check(calls().indexOf("start " + owner()) > 0, "the keyboard back: its sound again")
            // ---- muted
            printingSound.clearCalls()
            app.appSettings.mutePrintingSounds = true
            same(calls(), "stop " + owner(), "muted: stopped")
            pause(300)
        },
        function() {
            same(calls(), "stop " + owner(), "and nothing while muted")
            app.appSettings.mutePrintingSounds = false
            view.skipPrinting()
            pause(100)
        },
        function() {
            // ---- a profile with printing and no sound
            app.appSettings.printingSound = false
            until(function() { return !ps.printingSound }, "no sound in the profile")
        },
        function() {
            printingSound.clearCalls()
            reply(longReply)
            pause(800)
        },
        function() {
            check(view.printing, "printing")
            same(calls(), "", "no sound")
            view.skipPrinting()
            // ---- what it plays: made, and quiet once stopped
            // each by its name; one of no name here is the first
            printingSound.render(1)
            var heard = {}
            ProfileTools.PRINTING_SOUNDS.concat("no such").forEach(function(name) {
                printingSound.print("test", 0.7, false, name)
                var slow = printingSound.render(0.5)
                printingSound.print("test", 0.7, true, name)
                printingSound.render(0.4)
                var fast = printingSound.render(0.5)
                printingSound.stop("test")
                printingSound.render(0.8)
                var after = printingSound.render(0.2)
                heard[name] = slow.rms
                check(slow.rms > 0.01 && slow.peak <= 1, name + ", slow: " + JSON.stringify(slow))
                check(fast.rms > 0.01 && fast.peak <= 1, name + ", fast: " + JSON.stringify(fast))
                same(after.peak, 0, name + ": silent once stopped")
            })
            same(heard["no such"], heard.computer, "one of no name here: the first")
            ProfileTools.PROMPT_SOUNDS.forEach(function(name) {
                printingSound.sent("test", 0.7, name)
                var r = printingSound.render(0.5)
                check(name === "none" ? r.peak === 0 : r.rms > 0.01 && r.peak <= 1, "a prompt sent, " + name + ": " + JSON.stringify(r))
            })
            // ---- and none for a profile without printing
            app.appSettings.slowPrinting = false
            until(function() { return !ps.slowPrinting }, "no printing in the profile")
        },
        function() {
            reply("A short reply.")
            same(view.printing, false, "a reply shown whole")
            if (other) other.destroy()
        }
    ]
}
