// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Hands-free dictation in a pane's Chat View (RepliesView.handsFree), over the
// harness's stand-in for the Mac's speech: no microphone, no speakers, no
// question to the person; the tool a stand-in for Claude Code
// (ai-standin.zsh). Off at first. The microphone button held, or a right click
// on it, opens its menu, Hands-Free ticked while on; also from the keyboard,
// and as a checkbox for VoiceOver. On: a line over the box says so, with a
// Stop button. What is said is sent once it has not changed for two seconds,
// and a new recognition starts; the last words of the one before, late, go
// nowhere. Nothing said, nothing sent. No speech, and the recognizer's own
// end or time limit: it listens again. A box changed by hand stays until more
// is said, which is added to it. While the tool works a prompt queues; during
// a /compact it is kept in the box until after. A question closes the
// microphone and is never answered by what was said; so does a reply read
// aloud, one that comes in the middle of what is said being read once that is
// sent. No printing or sending sound meanwhile. A prompt that does not go:
// off, its words in the box, not sent again. An error: once more, then off,
// said over the box. Stopped by its button, the microphone's, Escape, the
// menu, the view or its pane gone, and another pane's microphone; and in the
// Dashboard's window on a pane. With no daemon. cocoa only.
//   PICTURES=<folder>   keeps how the line looks
import QtQuick
DashboardDriver {
    id: t
    patience: 15000
    readonly property string pictures: probe.env("PICTURES")
    readonly property string aiId: "aaaaaaaa-bbbb-4ccc-8ddd-ffffffffff01"
    readonly property string otherId: "aaaaaaaa-bbbb-4ccc-8ddd-ffffffffff02"
    property var ai: null
    property var other: null
    property var sent: []
    property real saidAt: 0
    property int heardIn: 0
    property string late: ""
    property int count: 0
    property real token: 0
    property int read: 0

    Connections {
        target: t.ai ? t.ai.terminal : null
        function onPromptGiven(text) { t.sent.push(text) }
    }
    // A recognition's last words, come the moment it is dropped.
    Connections {
        target: speech
        function onDictationStateChanged() {
            if (t.late === "" || speech.dictationState !== "idle") return
            var words = t.late
            t.late = ""
            speechStandIn.heardAll(words)
        }
    }

    function mic(v) { return named(v || view, "repliesMic") }
    function line(v) { var l = named(v || view, "repliesHandsFree"); return l && l.visible && l.height > 0 ? l.text : "" }
    function notice(v) { var n = named(v || view, "repliesSpeechNotice"); return n && n.visible ? named(n, "repliesSpeechNoticeText").text : "" }
    function calls() { return speechStandIn.taken().join(", ") }
    function said() {
        var u = speechStandIn.utterances()
        if (u.length) token = u[u.length - 1].token
        return u.map(function(x) { return x.text }).join(" | ")
    }
    function middle(item) { return item.mapToItem(null, item.width / 2, item.height / 2) }
    function clickItem(win, item) {
        var p = middle(item)
        probe.mouse(win, 1, p.x, p.y)
        probe.mouse(win, 0, p.x, p.y)
        probe.mouse(win, 2, p.x, p.y)
    }
    function menuOf(win, v) {
        var p = middle(mic(v))
        probe.forgetMenu()
        probe.contextClickInView(win, p.x, p.y, false)
        return probe.menuShown().join()
    }
    function press(characters, bare, code, held) { probe.press(a, characters, bare, code, held) }
    function pressEscape() { press("\u001b", "\u001b", 53, 0) }
    function hear(words) { speechStandIn.hear(words); saidAt = Date.now() }
    function hears() { return view.handsFree && view.listening }
    function sends(text, what) { until(function() { return sent[sent.length - 1] === text && view.promptBox.text === "" }, what) }
    function answered(text) {
        return all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible && new RegExp("^Answer \\d+: " + text + "$").test(i.text) }, true).length > 0
    }
    function standinRead() { return probe.run("cat ~/.claude/standin-" + aiId + ".input") }
    function start(id) { return "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + id + " 4000 0 pictures\n" }
    function isTool(leaf, id) { return leaf.terminal.aiRunning && leaf.terminal.repliesEligible && leaf.terminal.aiSession && leaf.terminal.aiSession.sessionId === id }
    function turnOn(what) { calls(); view.startHandsFree(false); until(hears, what) }
    function picture(name) { if (pictures) probe.pictureOfWindow(a, 0, 0, a.width, a.height, pictures + "/handsfree-" + name + ".png") }

    steps: [
        function() { a = app.windows[0]; a.width = 1300; a.height = 720; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "one beside it") },
        function() {
            ai = leaves(a, 0)[0]; other = leaves(a, 0)[1]
            type(ai, start(aiId)); type(other, start(otherId))
            until(function() { return isTool(ai, aiId) && isTool(other, otherId) }, "two AI tools, their sessions found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            other.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && !!other.terminal.repliesView && other.terminal.repliesView.opacity === 1 }, "their Chat Views")
        },
        function() { ai._rootPane().focusPane(ai); view.takeKeyboard(); pause(2500) },
        // ---- off at first; its menu
        function() {
            calls()
            check(app.handsFreeView === null && !view.handsFree && line() === "", "off at first, no line")
            same(menuOf(a), "Hands-Free", "a right click on the microphone: its menu")
            same(probe.menuItemOf("Hands-Free").on, false, "not ticked")
            pause(200)
        },
        function() {
            same(calls(), "", "the microphone not opened by it")
            probe.forgetMenu()
            var p = middle(mic())
            probe.dragInView(a, p.x, p.y, p.x, p.y, 1, 1200)
            same(probe.menuShown().join(), "Hands-Free", "held: the menu")
            pause(200)
        },
        function() {
            same(calls(), "", "let go: not a click")
            probe.closeMenu()
            pause(100)
        },
        function() {
            press("\u0019", "\u0019", 48, 4)
            check(mic().activeFocus, "Shift+Tab in the box: to its own microphone")
            press("\t", "\t", 48, 0)
            check(view.promptBox.activeFocus && view.promptBox.text === "", "Tab: back")
            press("\u0019", "\u0019", 48, 4)
            press("\uf701", "\uf701", 125, 0)
            same(probe.menuShown().join(), "Hands-Free", "↓ on it: the menu")
            check(probe.chooseInMenu("Hands-Free"), "Hands-Free chosen")
            probe.closeMenu()
            until(hears, "listening")
        },
        function() {
            same(calls(), "start system onDevice", "the microphone opened, on this Mac alone")
            check(app.handsFreeView === view, "the app's one")
            check(/^Hands-Free: listening/.test(line()), "a line says so: " + line())
            check(/another pane or app/.test(line()), "and that it goes on")
            check(named(view, "repliesHandsFreeStop").visible, "a Stop button")
            var l = named(view, "repliesHandsFree"), area = named(view, "repliesPromptArea"), feed = named(view, "repliesFeed")
            check(l.mapToItem(view, 0, l.height).y <= area.mapToItem(view, 0, 0).y && feed.mapToItem(view, 0, feed.height).y <= l.mapToItem(view, 0, 0).y,
                  "over the box, the replies over it")
            same(mic().Accessible.name, "Stop hands-free", "the button stops it")
            var box = probe.accessible(a, "Hands-Free")
            same(box.role + " " + box.value, "AXCheckBox 1", "a checkbox of it for VoiceOver, ticked")
            menuOf(a)
            same(probe.menuItemOf("Hands-Free").on, true, "ticked in the menu")
            check(!view.promptBox.readOnly, "the box takes typing")
            picture("listening")
            // ---- sent two seconds after the last word
            hear("quick one")
            pause(1300)
        },
        function() {
            same(view.promptBox.text, "quick one", "what is heard, in the box")
            speechStandIn.hear("quick one")
            pause(300)
        },
        function() { same(sent.length, 0, "not sent yet"); hear("quick one two"); pause(1500) },
        function() {
            same(sent.length, 0, "more said: two seconds from then")
            calls()
            heardIn = speechStandIn.recognitionNow()
            late = "Quick one, two."
            sends("quick one two", "sent")
        },
        function() {
            var after = view._sentAt - saidAt
            check(after >= 1950 && after < 2400, "two seconds after the last word: " + after)
            same(late, "", "its last words came as it was dropped")
            until(hears, "listening again")
        },
        function() {
            same(calls(), "cancel, start system onDevice", "that recognition dropped, a new one started")
            speechStandIn.heardAllOf(heardIn, "Quick one, two.")
            same(view.promptBox.text, "", "its last words, late: not in the box again")
            pause(2600)
        },
        function() {
            same(sent.join("|"), "quick one two", "nor sent twice")
            check(answered("quick one two"), "answered")
            // ---- nothing said
            speechStandIn.hear("")
            speechStandIn.hear("  ")
            pause(2600)
        },
        function() {
            same(sent.length, 1, "nothing said: nothing sent")
            same(calls(), "", "and it goes on listening")
            // ---- no speech; the recognizer's own end
            speechStandIn.heardAll("")
            check(view.handsFree && line() !== "", "no speech: still on")
            until(hears, "listening again after no speech")
        },
        function() {
            same(calls(), "start system onDevice", "started once")
            same(notice(), "", "nothing said of it")
            speechStandIn.heardAll("")
            count = Date.now()
            until(function() { return view.listening }, "again at once")
        },
        function() {
            check(Date.now() - count >= 800, "but never two in a second: " + (Date.now() - count))
            calls()
            speechStandIn.heardAll("quick final"); saidAt = Date.now()
            same(view.promptBox.text, "quick final", "an end with words: in the box")
            sends("quick final", "and sent")
        },
        // ---- changed by hand
        function() { until(hears, "listening") },
        function() { hear("quick draft"); pause(300) },
        function() {
            calls()
            view.takeKeyboard()
            probe.insertText(a, "s")
            same(view.promptBox.text, "quick drafts", "typed into what was said")
            pause(3000)
        },
        function() {
            same(sent.length, 2, "changed by hand: not sent")
            same(calls(), "cancel, start system onDevice", "a new recognition, for what comes after it")
            check(hears(), "listening")
            hear("more")
            same(view.promptBox.text, "quick drafts more", "more said: added to it")
            sends("quick drafts more", "and sent then")
        },
        function() { until(hears, "listening") },
        // ---- while the tool works: queued
        function() { hear("working one"); sends("working one", "a turn of 4 seconds") },
        function() { until(hears, "listening") },
        function() { hear("quick queued"); sends("quick queued", "one more while it works") },
        function() { until(function() { return view._queuedCount === 1 }, "it waits in the tool's queue") },
        function() { until(function() { return answered("quick queued") }, "and is answered") },
        // ---- a /compact: kept until after
        function() {
            probe.run("printf 6000 > ~/.claude/standin-" + aiId + ".compact")
            view.promptBox.text = "/compact"
            view.send()
            until(function() { return view._compacting && hears() && sent[sent.length - 1] === "/compact" }, "compacting")
        },
        function() { count = sent.length; hear("quick kept"); pause(3000) },
        function() {
            check(view._compacting, "still compacting")
            same(view.promptBox.text, "quick kept", "what was said meanwhile: kept in the box")
            same(sent.length, count, "not sent")
            check(hears(), "still listening")
            hear("and more")
            same(view.promptBox.text, "quick kept and more", "more said meanwhile: added")
            sends("quick kept and more", "sent after the compact")
        },
        function() {
            check(!view._compacting, "after it")
            until(function() { return hears() && answered("quick kept and more") }, "answered")
        },
        // ---- a question: closed, and never answered
        function() { calls(); count = sent.length; read = standinRead().length; hear("quick yes"); pause(1700) },
        function() { drawQuestion(ai); until(function() { return view._micPause === "question" }, "a question") },
        function() {
            same(calls(), "cancel", "the microphone closed")
            check(/off until the question is answered/.test(line()), "the line says so: " + line())
            check(mic().symbol === "mic.slash" && mic().on, "the button too")
            picture("question")
            speechStandIn.hear("one")
            pause(3500)
        },
        function() {
            same(standinRead().length, read, "nothing went to the tool")
            same(sent.length, count, "nothing sent")
            same(view.promptBox.text, "quick yes", "what was said before it: in the box")
            check(ai.terminal.questionAsked().asked === true, "the question waits")
            questionGone(ai)
            until(hears, "answered: listening again")
        },
        function() { sends("quick yes", "and what was said before it sent") },
        function() { until(function() { return hears() && answered("quick yes") }, "answered") },
        // ---- a reply read aloud
        function() {
            ai.terminal.repliesAloud = true
            pause(1500)
        },
        function() { said(); calls(); hear("quick aloud"); sends("quick aloud", "one, its reply to be read") },
        function() { until(function() { return speech.speaking && view._micPause === "reading" }, "read aloud") },
        function() {
            same(said(), "Answer 8: quick aloud", "its reply")
            check(!view._dictating && speech.dictationState === "idle", "the microphone closed meanwhile")
            check(/off while a reply is read/.test(line()), "the line says so: " + line())
            calls()
            speechStandIn.begin(token)
            speechStandIn.hear("Answer eight")
            pause(1500)
        },
        function() {
            same(calls(), "", "closed for as long")
            same(view.promptBox.text, "", "what is read is not taken for the person's words")
            speechStandIn.end(token, true)
            until(hears, "read: listening again")
        },
        // One come in the middle of what is said.
        function() {
            view.promptBox.text = "working two"
            view.send()
            until(function() { return view._works && hears() }, "a turn")
        },
        function() {
            count = 0
            until(function() {
                // Words that go on until the reply has come.
                if (Date.now() - saidAt > 700) hear("quick middle" + " and".repeat(++count))
                return answered("working two") && speech.speaking
            }, "its reply, in the middle of what is said")
        },
        function() {
            same(said(), "", "not read yet")
            check(hears(), "still listening")
            read = sent.length
            until(function() { return sent.length > read }, "what is said, sent")
        },
        function() {
            check(/^quick middle( and)+$/.test(sent[sent.length - 1]), "whole: " + sent[sent.length - 1])
            until(function() { return view._micPause === "reading" }, "then the reply is read")
        },
        function() {
            same(said(), "Answer 9: working two", "the one that came")
            speechStandIn.begin(token)
            speechStandIn.end(token, true)
            until(function() { return speechStandIn.utterances().length > 0 || (token = -1) && hears() && !speech.speaking }, "the next one, or none")
        },
        function() {
            ai.terminal.repliesAloud = false
            until(function() { return hears() && !speech.speaking }, "reading off: listening")
        },
        // ---- no sounds of the app's meanwhile
        function() {
            var p = view._profile
            p.printingSound = true
            check(!view._sendSounds, "no printing or sending sound while on")
            view.stopHandsFree()
            check(view._sendSounds, "as before once off")
            p.printingSound = false
            speechStandIn.heardAll("")
            // ---- a prompt that does not go
            turnOn("on again")
        },
        function() {
            count = sent.length
            hear("quick lost")
            until(function() { return ai.terminal.sendingParts }, "on its way")
        },
        function() { drawQuestion(ai); until(function() { return !view.handsFree }, "a question before its Return: hands-free off") },
        function() {
            check(/^Not sent: /.test(notice()), "why: " + notice())
            same(view.promptBox.text, "quick lost", "its words back in the box")
            check(speech.dictationState === "idle" && line() === "", "the microphone closed, no line")
            pause(3000)
        },
        function() {
            same(sent.length, count, "not sent again")
            questionGone(ai)
            // What was typed at the tool's prompt, as the notice says.
            type(ai, "\x7f".repeat("quick lost".length))
            view.speechNotice = null
            until(function() { return !view._asking }, "the question gone")
        },
        // ---- errors
        function() { view.promptBox.text = ""; turnOn("on again") },
        function() {
            calls()
            view._listenedFrom = Date.now() - 60000
            speechStandIn.fail("failed", "Retry")
            until(hears, "the recognizer's time limit: listening again")
        },
        function() {
            view._listenedFrom = Date.now() - 60000
            speechStandIn.fail("failed", "Retry")
            until(hears, "and after the next")
        },
        // Nothing said for long: a new one, before that limit.
        function() {
            calls()
            count = view._listensFor
            check(count < 60000, "less than a minute: " + count)
            view._listensFor = 700
            pause(500)
        },
        function() { same(calls(), "", "not yet"); until(function() { return hears() && calls() === "cancel, start system onDevice" }, "nothing said for that long: a new recognition") },
        function() { view._listensFor = count; hear("quick while"); view._listensFor = 700; pause(1200) },
        function() {
            same(calls(), "", "not in the middle of what is said")
            view._listensFor = count
            view.promptBox.text = ""
            until(hears, "listening")
        },
        function() {
            calls()
            view._listenedFrom = Date.now() - 60000
            speechStandIn.fail("failed", "Retry")
            until(hears, "the time limit once more")
        },
        function() {
            view._listenedFrom = Date.now() - 60000
            speechStandIn.fail("failed", "Retry")
            until(hears, "and again")
        },
        function() {
            same(calls(), "start system onDevice, start system onDevice", "one start each")
            same(notice(), "", "nothing said of it")
            speechStandIn.fail("failed", "Recognition broke.")
            until(hears, "an error at once: once more")
        },
        function() {
            speechStandIn.fail("failed", "Recognition broke.")
            until(function() { return notice() !== "" }, "and again: said")
        },
        function() {
            same(notice(), "Recognition broke.", "as plain dictation says it")
            check(!view.handsFree && line() === "", "and off")
            calls()
            pause(1500)
        },
        function() {
            same(calls(), "", "not started again")
            speechStandIn.failNextStart("noInput", "No microphone is connected.")
            view.startHandsFree(false)
            same(notice(), "", "the notice before gone")
            until(function() { return notice() !== "" }, "the microphone did not open")
        },
        function() {
            same(notice(), "No microphone is connected.", "said")
            check(!view.handsFree, "off at once")
            same(calls(), "start system onDevice", "tried once")
            // ---- a language this Mac can't recognize itself
            speechStandIn.setSupport("en-US", "server")
            view.startHandsFree(false)
            until(function() { return /to Apple/.test(notice()) }, "asked first")
        },
        function() {
            check(!view.handsFree, "off meanwhile")
            calls()
            clickItem(a, named(view, "repliesSpeechNoticeAction"))
            until(hears, "Send to Apple: hands-free, not plain dictation")
        },
        function() { speechStandIn.heardAll(""); until(hears, "listening again") },
        function() {
            same(calls(), "start system server, start system server", "the yes holds until it is off")
            speechStandIn.setSupport("en-US", "onDevice")
            // ---- asked for leave
            view.stopHandsFree()
            speechStandIn.heardAll("")
            speechStandIn.setAccess("undetermined", "undetermined")
            view.startHandsFree(false)
            until(function() { return speech.dictationState === "authorizing" }, "the Mac asks")
        },
        function() {
            check(/macOS asks/.test(line()), "the line says so: " + line())
            speechStandIn.answer("granted", "granted")
            until(hears, "allowed: listening")
        },
        // ---- stopped: its button, the last words still coming
        function() {
            hear("last wor")
            calls()
            count = sent.length
            clickItem(a, named(view, "repliesHandsFreeStop"))
            check(!view.handsFree && line() === "", "Stop: off")
            same(calls(), "finish", "the microphone closed, the last of it asked for")
            speechStandIn.heardAll("last words")
            same(view.promptBox.text, "last words", "in the box, as plain dictation's")
            pause(3000)
        },
        function() {
            same(sent.length, count, "not sent")
            same(calls(), "", "not opened again")
            view.promptBox.text = ""
            turnOn("on again")
        },
        function() {
            clickItem(a, mic())
            check(!view.handsFree, "a click on the microphone: off")
            speechStandIn.heardAll("")
            turnOn("on again")
        },
        function() {
            view.takeKeyboard()
            pressEscape()
            check(!view.handsFree, "Escape: off")
            check(ai.terminal.aiRunning, "the tool goes on")
            speechStandIn.heardAll("")
            turnOn("on again")
        },
        function() {
            menuOf(a)
            probe.chooseInMenu("Hands-Free")
            until(function() { return !view.handsFree }, "its menu: off")
        },
        function() {
            speechStandIn.heardAll("")
            menuOf(a)
            same(probe.menuItemOf("Hands-Free").on, false, "no longer ticked")
            same(probe.accessible(a, "Hands-Free").value, "0", "nor VoiceOver's checkbox")
            check(probe.pressAccessible(a, "Hands-Free"), "pressed with VoiceOver")
            until(hears, "on")
        },
        // Its microphone closed for a question: Escape all the same.
        function() { drawQuestion(ai); until(function() { return view._micPause === "question" }, "a question") },
        function() {
            view.promptBox.forceActiveFocus()
            pressEscape()
            check(!view.handsFree, "Escape while its microphone is closed: off")
            questionGone(ai)
            until(function() { return !view._asking }, "the question gone")
        },
        function() { pause(800) },
        function() { same(speech.dictationState, "idle", "it stays closed"); turnOn("on again") },
        // ---- from plain dictation
        function() { view.stopHandsFree(); speechStandIn.heardAll(""); view.toggleDictation(); until(function() { return view._dictating && !view.handsFree }, "plain dictation") },
        function() {
            hear("said before")
            pause(2600)
        },
        function() {
            same(view.promptBox.text, "said before", "plain dictation sends nothing by itself")
            view.toggleHandsFree()
            until(hears, "hands-free from it")
        },
        function() { hear("quick"); same(view.promptBox.text, "said before quick", "it goes on from there"); view.promptBox.text = ""; pause(300) },
        // ---- another pane's microphone
        function() {
            until(hears, "on")
        },
        function() {
            var o = other.terminal.repliesView
            check(mic(o).enabled, "the other pane's button is free")
            clickItem(a, mic(o))
            check(!view.handsFree && !view._dictating && line() === "", "its dictation ends hands-free here")
            until(function() { return o.listening && !o.handsFree }, "and listens there")
        },
        function() {
            var o = other.terminal.repliesView
            speechStandIn.hear("over there")
            same(o.promptBox.text + "|" + view.promptBox.text, "over there|", "heard there alone")
            o.stopDictation()
            speechStandIn.heardAll("")
            o.promptBox.text = ""
            turnOn("on here again")
        },
        function() {
            var o = other.terminal.repliesView
            menuOf(a, o)
            probe.chooseInMenu("Hands-Free")
            until(function() { return o.handsFree && o.listening }, "hands-free there")
        },
        function() {
            var o = other.terminal.repliesView
            check(!view.handsFree && line() === "" && line(o) !== "", "off here")
            speechStandIn.hear("there")
            same(o.promptBox.text + "|" + view.promptBox.text, "there|", "heard there alone")
            // ---- another pane in front: it goes on
            ai._rootPane().focusPane(ai)
            view.takeKeyboard()
            pause(400)
        },
        function() {
            var o = other.terminal.repliesView
            check(o.handsFree && o.listening, "another pane in front: it goes on")
            o.promptBox.text = ""
            // ---- its pane closed
            ai._rootPane().closePane(other)
            until(function() { return leaves(a, 0).length === 1 && app.handsFreeView === null }, "its pane closed: off")
        },
        function() {
            same(speech.dictationState, "idle", "the microphone closed")
            ai = leaves(a, 0)[0]
            view = ai.terminal.repliesView
            turnOn("on in the pane left")
        },
        // ---- the view gone
        function() {
            calls()
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView || !ai.terminal.repliesView.shown }, "the Chat View left")
        },
        function() {
            same(calls(), "cancel", "the microphone closed")
            check(app.handsFreeView === null && speech.dictationState === "idle", "off")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 }, "the view again")
        },
        function() { pause(1500) },
        function() {
            check(!view.handsFree && calls() === "", "it does not come on by itself")
            // ---- the Dashboard's window on the pane
            tabsOf(a).dashboardShown = true
            until(function() { return dash(a) && dash(a).isOpen && inPage("return " + cardOfPane(ai) + " ? 1 : 0") === "1" }, "the Dashboard")
        },
        function() { pause(1000) },
        function() { click(cardOfPane(ai)); until(function() { return inPage("return document.getElementById('qbtn') ? 1 : 0") === "1" }, "its card picked") },
        function() { pause(600) },
        function() {
            click("document.getElementById('qbtn')")
            until(function() { var p = app.dashboardPanel; view = ai.terminal.repliesView; return p && p.visible && p.chatShown && view && String(probe.windowOf(view) === p) === "true" && view.opacity === 1 }, "the Chat View in the window")
        },
        function() { pause(600) },
        function() {
            calls()
            same(menuOf(app.dashboardPanel), "Hands-Free", "its menu there")
            probe.chooseInMenu("Hands-Free")
            until(hears, "listening there")
        },
        function() { check(line() !== "", "with its line"); hear("quick from the window"); sends("quick from the window", "sent from there") },
        function() { until(hears, "listening again") },
        function() { app.dashboardPanel.close(); until(function() { return app.handsFreeView === null && speech.dictationState === "idle" }, "the window closed: off") }
    ]
}
