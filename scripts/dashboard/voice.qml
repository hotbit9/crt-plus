// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's Chat View with speech (the `speech` service over the
// harness's stand-in for the Mac's: no microphone, no speakers, no question
// to the person), the tool a stand-in for Claude Code (ai-standin.zsh).
// Dictation: the microphone button opens it, what is heard goes into the box
// where its cursor was, the whole of it each time, replaced, the box taking
// no typing meanwhile; the button or Escape closes it, the last of it still
// coming; Return closes it and sends once that has come. A language this Mac
// can't recognize itself: a notice asks first, and a yes sends it to Apple;
// the microphone or speech recognition refused or restricted: a notice opens
// Privacy & Security; another failure, its message; Escape lets a notice go.
// While the person is asked for leave, the button closes that. Dictation
// another opened: the button waits, and nothing heard comes into the box. The
// view out of sight: its microphone closed. Reading aloud: the speaker button
// turns it on, the replies the view had left unread; each reply that comes is
// read, its card marked while it is, the next one waiting for the one before;
// Pane > Read Chat Aloud turns it off, which stops them, and on again; the
// view out of sight stops it too, and the reply it then had is not read as it
// shows again. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee"
    property var ai: null
    property var view: null
    property int answers: 0
    property int sentBefore: 0
    property real token: 0

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }
    function mic() { return named(view, "repliesMic") }
    function aloud() { return named(view, "repliesAloud") }
    function notice() { var n = named(view, "repliesSpeechNotice"); return n && n.visible ? named(n, "repliesSpeechNoticeText").text : "" }
    function noticeButton(name) { var b = named(view, name); return b && b.visible ? b : null }
    function calls() { return speechStandIn.taken().join(", ") }
    function said() {
        var u = speechStandIn.utterances()
        if (u.length) token = u[u.length - 1].token
        return u.map(function(x) { return x.text }).join(" | ")
    }
    function ask() {
        answers++
        view.promptBox.text = "quick " + answers
        probe.key(a, Qt.Key_Return)
    }
    function answerCard(n) {
        return all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible && i.text === "Answer " + n + ": quick " + n }, true)[0] || null
    }
    function clickItem(win, item) {
        var p = item.mapToItem(null, item.width / 2, item.height / 2)
        probe.mouse(win, 1, p.x, p.y)
        probe.mouse(win, 0, p.x, p.y)
        probe.mouse(win, 2, p.x, p.y)
    }
    function press(characters, bare, code, held) { probe.press(a, characters, bare, code, held) }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 0 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view.promptBox.activeFocus }, "its Chat View, the box with the keyboard")
        },
        function() { pause(2500) },
        function() {
            ask()
            until(function() { return !!answerCard(answers) }, "a first answer")
        },
        function() {
            // ---- dictation: the button opens it
            calls()
            check(mic() && mic().visible && mic().enabled, "a microphone button by Send")
            same(mic().Accessible.name, "Dictate", "its name for VoiceOver")
            view.promptBox.text = "Draft:"
            view.promptBox.cursorPosition = 6
            clickItem(a, mic())
            until(function() { return view.listening }, "listening after a click")
        },
        function() {
            same(calls(), "start system onDevice", "the microphone opened, on this Mac alone")
            check(view.promptBox.readOnly, "the box takes no typing meanwhile")
            same(mic().Accessible.name, "Stop dictating", "the button says it stops it")
            speechStandIn.hear("hello there")
            same(view.promptBox.text, "Draft: hello there", "what is heard, where the cursor was, a space before it")
            speechStandIn.hear("hello there friend")
            same(view.promptBox.text, "Draft: hello there friend", "the whole of it each time: replaced, not added")
            same(view.promptBox.cursorPosition, view.promptBox.length, "the cursor after it")
            speechStandIn.level(0.8)
            same(speech.audioLevel, 0.8, "how loud")
            probe.reduceMotion(false)
            until(function() { return !view._still }, "Reduce Motion off")
        },
        function() {
            var ring = named(view, "repliesMicLevel")
            check(ring && ring.visible && ring.border.width === 3, "its ring as loud: " + (ring ? ring.border.width : "none"))
            probe.reduceMotion(true)
            until(function() { return view._still }, "Reduce Motion on")
        },
        function() {
            check(!named(view, "repliesMicLevel").visible, "no ring with Reduce Motion")
            // ---- the button closes it, the last of it still coming
            clickItem(a, mic())
            until(function() { return speech.dictationState === "finishing" }, "closing after another click")
        },
        function() {
            same(calls(), "finish", "the microphone closed, the last of it asked for")
            speechStandIn.heardAll("Hello there, friend.")
            same(view.promptBox.text, "Draft: Hello there, friend.", "the last of it in its place")
            check(!view._dictating && !view.promptBox.readOnly, "the box the person's again")
            // ---- in the middle of the text, then Escape
            view.promptBox.text = "one  three"
            view.promptBox.cursorPosition = 4
            clickItem(a, mic())
            until(function() { return view.listening }, "listening again")
        },
        function() {
            calls()
            speechStandIn.hear("two")
            same(view.promptBox.text, "one two three", "in the middle, the spaces around it kept")
            press("\u001b", "\u001b", 53, 0)
            until(function() { return speech.dictationState === "finishing" }, "Escape closes it")
        },
        function() {
            same(calls(), "finish", "Escape: the last of it asked for")
            check(view.terminal.aiRunning, "the tool still running: Escape went to the microphone, not to it")
            speechStandIn.heardAll("two")
            same(view.promptBox.text, "one two three", "kept")
            // ---- Return: sent once the last of it is heard
            view.promptBox.text = ""
            clickItem(a, mic())
            until(function() { return view.listening }, "listening for a prompt")
        },
        function() {
            calls()
            answers++
            speechStandIn.hear("quick")
            sentBefore = view.sentPrompts.count
            press("\r", "\r", 36, 0)
            until(function() { return speech.dictationState === "finishing" }, "Return closes it")
        },
        function() {
            same(calls(), "finish", "Return: the last of it asked for")
            same(view.sentPrompts.count, sentBefore, "nothing sent before it comes")
            same(view.promptBox.text, "quick", "what was heard still in the box")
            speechStandIn.heardAll("quick " + answers)
            until(function() { return !!answerCard(answers) }, "sent as it came, and answered")
        },
        function() {
            same(view.promptBox.text, "", "the box emptied")
            same(said(), "", "reading aloud off: nothing read")
            // ---- a language this Mac can't recognize itself: asked first
            speechStandIn.setSupport("en-US", "server")
            clickItem(a, mic())
            until(function() { return notice() !== "" }, "a notice")
        },
        function() {
            check(notice().indexOf("send what you say to Apple") >= 0, "it says what would go to Apple: " + notice())
            same(calls(), "", "the microphone not opened")
            check(!view._dictating, "not listening")
            same(noticeButton("repliesSpeechNoticeAction").label, "Send to Apple", "the yes")
            same(noticeButton("repliesSpeechNoticeDismiss").label, "Not Now", "the no")
            clickItem(a, noticeButton("repliesSpeechNoticeAction"))
            until(function() { return view.listening }, "listening after the yes")
        },
        function() {
            same(calls(), "start system server", "this once, by Apple's servers")
            same(notice(), "", "the notice gone")
            clickItem(a, mic())
            until(function() { return speech.dictationState === "finishing" }, "closed")
        },
        function() {
            calls()
            speechStandIn.heardAll("")
            same(view.promptBox.text, "", "nothing heard, nothing put in")
            speechStandIn.setSupport("en-US", "onDevice")
            // ---- the microphone refused: Privacy & Security
            speechStandIn.setAccess("denied", "granted")
            clickItem(a, mic())
            until(function() { return notice() !== "" }, "a notice of the microphone")
        },
        function() {
            check(notice().indexOf("microphone") >= 0, "it says the microphone: " + notice())
            same(noticeButton("repliesSpeechNoticeAction").label, "Open System Settings", "a way to allow it")
            same(noticeButton("repliesSpeechNoticeDismiss").label, "OK", "or let it go")
            same(named(view, "repliesSpeechNotice").Accessible.name, notice(), "said to VoiceOver")
            clickItem(a, noticeButton("repliesSpeechNoticeAction"))
            until(function() { return notice() === "" }, "gone once chosen")
        },
        function() {
            same(calls(), "privacy microphone", "Privacy & Security's Microphone")
            // ---- speech recognition restricted
            speechStandIn.setAccess("granted", "restricted")
            clickItem(a, mic())
            until(function() { return notice() !== "" }, "a notice of speech recognition")
        },
        function() {
            clickItem(a, noticeButton("repliesSpeechNoticeAction"))
            until(function() { return notice() === "" }, "chosen")
        },
        function() {
            same(calls(), "privacy speechRecognition", "Privacy & Security's Speech Recognition")
            // ---- Escape lets a notice go
            speechStandIn.setAccess("denied", "granted")
            clickItem(a, mic())
            until(function() { return notice() !== "" }, "a notice again")
        },
        function() {
            press("\u001b", "\u001b", 53, 0)
            until(function() { return notice() === "" }, "Escape: gone")
        },
        function() {
            check(view.terminal.aiRunning, "the tool still running")
            same(calls(), "", "nothing opened")
            speechStandIn.setAccess("granted", "granted")
            // ---- another failure: its message, nothing to do but OK
            speechStandIn.failNextStart("failed", "The microphone could not be opened.")
            clickItem(a, mic())
            until(function() { return notice() !== "" }, "its message")
        },
        function() {
            same(notice(), "The microphone could not be opened.", "as the service says it")
            check(!noticeButton("repliesSpeechNoticeAction"), "nothing offered")
            clickItem(a, noticeButton("repliesSpeechNoticeDismiss"))
            until(function() { return notice() === "" }, "OK: gone")
        },
        function() {
            calls()
            // ---- asked for leave: the button closes that
            speechStandIn.setAccess("undetermined", "undetermined")
            clickItem(a, mic())
            until(function() { return speech.dictationState === "authorizing" }, "asking the person")
        },
        function() {
            same(calls(), "requestAccess", "the questions asked")
            check(view._dictating && mic().on, "the button lit meanwhile")
            clickItem(a, mic())
            until(function() { return speech.dictationState === "idle" }, "closed while asking")
        },
        function() {
            check(!view._dictating && !view.promptBox.readOnly, "no longer waiting")
            speechStandIn.setAccess("granted", "granted")
            // ---- another's dictation: the button waits, nothing comes in
            speech.startDictation()
            view.promptBox.text = "mine"
            speechStandIn.hear("not for this box")
            same(view.promptBox.text, "mine", "what another's microphone hears stays out")
            // Not to go into the tool's prompt as the view goes below.
            view.promptBox.text = ""
            check(!mic().enabled, "the button waits")
            speech.cancelDictation()
            check(mic().enabled, "free again")
            calls()
            // ---- out of sight: the microphone closed
            clickItem(a, mic())
            until(function() { return view.listening }, "listening")
        },
        function() {
            calls()
            ai.terminal.repliesOnly = false
            until(function() { return speech.dictationState === "idle" }, "closed as the view goes")
        },
        function() {
            same(calls(), "cancel", "canceled, nothing more of it")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view.promptBox.activeFocus }, "the view again")
        },
        function() { pause(1500) },
        function() {
            view.promptBox.text = ""
            // ---- reading aloud: the speaker button
            check(aloud() && aloud().visible, "a speaker button by the microphone's")
            check(!aloud().Accessible.checked && !ai.terminal.repliesAloud, "off at first")
            same(aloud().Accessible.name, "Read chat aloud", "its name for VoiceOver")
            clickItem(a, aloud())
            until(function() { return ai.terminal.repliesAloud }, "on after a click")
        },
        function() { pause(1500) },
        function() {
            check(aloud().Accessible.checked, "said to be on")
            same(said(), "", "the replies it had: not read")
            ask()
            until(function() { return !!answerCard(answers) }, "an answer")
        },
        function() {
            until(function() { return speech.speakingId !== "" }, "being read")
        },
        function() {
            same(said(), "Answer " + answers + ": quick " + answers, "the answer read")
            check(speech.speakingId.indexOf(ai.terminal.repliesSpeechPrefix) === 0, "named after the pane: " + speech.speakingId)
            check(answerCard(answers).reading && named(answerCard(answers), "repliesReadingMark").visible, "its card marked")
            check(!answerCard(answers - 1).reading, "no other card")
            ask()
            until(function() { return !!answerCard(answers) && speech.queuedIds.length === 1 }, "the next one, waiting")
        },
        function() {
            same(said(), "", "not read over the one before")
            speechStandIn.end(token, true)
            until(function() { return speech.speakingId !== "" && answerCard(answers).reading }, "read after it")
        },
        function() {
            same(said(), "Answer " + answers + ": quick " + answers, "the next one read")
            check(!answerCard(answers - 1).reading, "the one before no longer marked")
            calls()
            // ---- Pane > Read Chat Aloud turns it off, which stops it
            check(a.paneActions.readRepliesAloudAction.enabled && a.paneActions.readRepliesAloudAction.checked, "Pane > Read Chat Aloud, ticked")
            a.paneActions.readRepliesAloudAction.trigger()
            until(function() { return !ai.terminal.repliesAloud }, "off from the menu")
        },
        function() {
            same(calls(), "stopSpeaking", "stopped")
            check(!speech.speaking, "nothing waits")
            check(!aloud().on, "the button off")
            ask()
            until(function() { return !!answerCard(answers) }, "an answer while off")
        },
        function() { pause(800) },
        function() {
            same(said(), "", "not read")
            a.paneActions.readRepliesAloudAction.trigger()
            until(function() { return ai.terminal.repliesAloud }, "on from the menu")
        },
        function() {
            check(a.paneActions.readRepliesAloudAction.checked, "ticked again")
            ask()
            until(function() { return !!answerCard(answers) && speech.speakingId !== "" }, "read again")
        },
        function() {
            same(said(), "Answer " + answers + ": quick " + answers, "read")
            calls()
            // ---- out of sight: stopped
            ai.terminal.repliesOnly = false
            until(function() { return !speech.speaking }, "stopped as the view goes")
        },
        function() {
            same(calls(), "stopSpeaking", "its reading stopped")
            check(ai.terminal.repliesAloud, "the switch kept")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && !!answerCard(answers) }, "the view again, the last answer in it")
        },
        function() { pause(1500) },
        function() {
            same(said(), "", "what it had as it opened: not read")
            check(!speech.speaking, "nothing read")
        }
    ]
}
