// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The question an AI tool asks on its screen, read from it, and the answer to
// it given with the keys the person would press there (ToolQuestion.js). For a
// pane's Chat View (RepliesView), whose card shows it, and for its chat on
// remote clients (ChatFeed).
import QtQuick
import "ToolQuestion.js" as ToolQuestion

Item {
    id: asker
    visible: false

    /// The terminal the tool runs in (a TerminalContainer); null for none.
    property QtObject terminal: null
    /// When a prompt last went to it, ms since the epoch: an answer waits for
    /// its Return.
    property real sentAt: 0
    /// The option for the person's words is chosen: what is written next is
    /// the answer (answerWords).
    signal wordsWanted()
    /// The words given to answerWords() went in.
    signal wordsTaken()

    /// Whether a question of the tool's waits on its screen, a list of
    /// options to choose from (TerminalContainer.questionAsked): read each
    /// second (RepliesView._tick, ChatFeed._tick), and again as a prompt or a
    /// key would go to the tool (readAsking). While one waits, the question
    /// card shows it in Now's place, to answer it from here (answerQuestion),
    /// or Now says so (paused) where its options can't be listed, and for a
    /// menu of the tool's with no numbers (its /model), left to the terminal,
    /// where it was opened; and the box takes nothing and sends nothing, but
    /// the words of an answer (writingIn), nor does
    /// Escape stop the turn: out of sight under the view, Return would choose
    /// the option picked there, and Escape answer No. Read from the screen,
    /// not from the tool's title, whose mark may go on saying that it works
    /// while it asks (as Claude Code's was reported to,
    /// anthropics/claude-code#59522).
    property bool asking: false
    function readAsking() {
        _take(!!terminal && terminal.aiRunning ? terminal.questionAsked() : ({}))
        return asking
    }
    /// The question waiting as KSession::questionAsked reads it
    /// (ToolQuestion.js); {} for none, { closed: n } for Codex's kept closed.
    /// Set only when it reads otherwise, the card laid out again only then.
    property var question: ({})
    property string _read: "{}"
    function _take(q) {
        var read = JSON.stringify(q)
        if (read !== _read) {
            _read = read
            question = q
        }
        asking = !!q.asked
    }

    // ---- the question card: a question of the tool's answered from here
    //
    // Its options as the screen shows them (question), each one a button.
    // A choice goes as the person's keys would in the terminal, one at a
    // time, each after a fresh read of the screen that shows the question
    // still the card's (ToolQuestion.sameQuestion) and the key before it
    // taken: the pointer moved with ↑ or ↓ from where it is, an option at a
    // time, Return once it is on the one chosen; never a digit, which some
    // tools take at once, whatever the pointer is on. Then the question has
    // to leave or change within 3 s, or the card says it was not taken. A
    // box to tick is ticked with Space, and seen ticked; →, where the hints
    // name it, goes on to the next question or to the page that sends them
    // (goOn). The option for the person's own words (ToolQuestion.writeIn)
    // has the pointer put on it (and, for Antigravity, its field opened),
    // then the box takes those words, sent typed, seen on the screen, then
    // Return. Skip sends the key the hints name for it. The keys go through
    // KSession::sendQuestionKeys, which holds the auto-answer meanwhile and
    // refuses them just after it has answered.

    /// Whether the card shows the question: its options could be listed.
    readonly property bool listed: asking && !!question.options && question.options.length > 0
    /// The option the card's keyboard choice is on (↑, ↓ and the digits
    /// while the card has the keyboard; Return or Space takes it).
    property int cardAt: 0
    /// What the card says of the last answer that did not go through; "" for
    /// nothing.
    property string answerNote: ""
    // The question the card showed first, by which a new one is told: as
    // first read, the option for words under its own label, which what is
    // typed takes the place of (ToolQuestion.sameQuestion). Forgotten as it
    // goes, the same question asked again a new one.
    property var _shownFirst: ({})
    onQuestionChanged: {
        var q = question
        if (!q.asked || !q.options || q.options.length === 0) {
            _shownFirst = ({})
            return
        }
        if (ToolQuestion.sameQuestion(q, _shownFirst)) return
        _shownFirst = q
        cardAt = ToolQuestion.firstChoice(q)
        answerNote = ""
        _wordsFor = null
    }
    /// The answer going, its steps (_step); null for none.
    property var _answer: null
    readonly property bool answering: _answer !== null
    Timer {
        interval: 50
        repeat: true
        running: asker._answer !== null
        onTriggered: asker._step(null)
    }
    // The question as the person chose its option for words on it: the box
    // takes them while the pointer is still on that option.
    property var _wordsFor: null
    /// Whether the box takes the words of the answer, sent as that (send()):
    /// their option chosen here, or Antigravity's field for them open.
    readonly property bool writingIn: listed && (ToolQuestion.fieldOpen(question)
        || !!_wordsFor && ToolQuestion.sameQuestion(question, _wordsFor) && question.pointed === ToolQuestion.writeIn(_wordsFor))
    readonly property string skipKeys: ToolQuestion.skipKeys(question)

    /// Answer option `i` of the question the card shows.
    function answerQuestion(i) {
        var q = _readShown()
        if (!q || i < 0 || i >= q.options.length) return
        var ticks = ToolQuestion.ticks(q)
        if (ticks && !ToolQuestion.spaceTicks(q)) {
            answerNote = qsTr("Tick it in the terminal")
            return
        }
        cardAt = i
        _go({ kind: ticks ? "tick" : i === ToolQuestion.writeIn(q) ? "words" : "pick", target: i, snap: q,
              phase: "move", keyAt: 0, from: -1 }, q)
    }
    /// Skip the question, with the key its hints name.
    function skipQuestion() {
        var q = _readShown()
        if (!q) return
        var keys = ToolQuestion.skipKeys(q)
        if (keys === "") return
        _go({ kind: "skip", keys: keys, snap: q, phase: "key", keyAt: 0 }, q)
    }
    /// On to the next of its questions, or to the page that sends them (→).
    function goOn() {
        var q = _readShown()
        if (!q || !ToolQuestion.goesOn(q)) return
        _go({ kind: "next", keys: terminal.arrowKey(true).slice(0, -1) + "C", snap: q, phase: "key", keyAt: 0 }, q)
    }
    /// Codex's question kept closed opened (⇧←), to show here.
    function openQuestion() {
        if (_answer || !terminal) return
        var q = terminal.questionAsked()
        _take(q)
        if (!q.closed) return
        _go({ kind: "open", keys: "\x1b[1;2D", snap: q, phase: "key", keyAt: 0 }, q)
    }
    /// The box's words, written in, no longer the answer's: Antigravity's
    /// field closed, the list taking the keys again.
    function stopWords() {
        _wordsFor = null
        var q = _readShown()
        var keys = q ? ToolQuestion.fieldCloseKeys(q) : ""
        if (keys !== "") _go({ kind: "back", keys: keys, snap: q, phase: "key", keyAt: 0 }, q)
    }
    // `text` from the box, the answer in words.
    function answerWords(text) {
        var words = ToolQuestion.oneLine(text)
        var q = words === "" ? null : _readShown()
        if (!q) return
        var free = ToolQuestion.writeIn(_wordsFor || q)
        if (q.pointed !== free) {
            answerNote = qsTr("The question changed: look again")
            return
        }
        _go({ kind: "words", target: free, text: words, snap: q, phase: "type", keyAt: 0 }, q)
    }
    // The question read again as the card is used, the same as it shows;
    // null, the card told so, when it is not, or an answer still goes.
    function _readShown() {
        if (_answer || !terminal || !terminal.aiRunning) return null
        var shown = question
        var q = terminal.questionAsked()
        _take(q)
        if (!ToolQuestion.sameQuestion(q, shown)) {
            answerNote = qsTr("The question changed: look again")
            return null
        }
        return q
    }
    function _go(answer, q) {
        answerNote = ""
        _answer = answer
        _step(q)
    }
    function _end(note) {
        var a = _answer
        _answer = null
        answerNote = note
        if (note === "" && a && a.kind === "words") wordsTaken()
    }
    function _key(keys) {
        // Refused just after the auto-answer answered (the question read may
        // be the one it took), or behind a prompt still going.
        if (!terminal.sendQuestionKeys(keys)) {
            _end(qsTr("Not sent: look again in a moment"))
            return false
        }
        _answer.keyAt = Date.now()
        return true
    }
    // One step of the answer going, on a read of the screen (`read`, or one
    // made now): the key before it seen taken, then the next key, in the
    // same turn as the read that allows it.
    function _step(read) {
        var a = _answer
        if (!a) return
        if (!terminal || !terminal.aiRunning) {
            _end("")
            return
        }
        var now = Date.now()
        // Not into the Return of a prompt just sent.
        if (now - sentAt < terminal.keysDelay) return
        var q = read
        if (!q) {
            q = terminal.questionAsked()
            _take(q)
        }
        var waited = a.keyAt > 0 && now - a.keyAt > 1500
        var notTaken = qsTr("Not taken: answer it in the terminal")
        if (a.phase === "sent") {
            // Gone or changed: taken.
            if (!ToolQuestion.sameQuestion(q, a.snap)) _end("")
            else if (now - a.keyAt > 3000) _end(notTaken)
            return
        }
        if (a.kind === "open") {
            if (a.keyAt === 0) _key(a.keys)
            else if (q.asked) _end("")
            else if (waited) _end(qsTr("It did not open: press ⇧← in the terminal"))
            return
        }
        if (!ToolQuestion.sameQuestion(q, a.snap)) {
            _end(qsTr("The question changed: look again"))
            return
        }
        switch (a.phase) {
        case "key":
            if (_key(a.keys)) a.phase = a.kind === "back" ? "back" : "sent"
            return
        case "back":
            if (!ToolQuestion.fieldOpen(q)) _end("")
            else if (waited) _end(notTaken)
            return
        case "move":
            if (q.pointed !== a.target) {
                if (a.keyAt > 0 && q.pointed === a.from) {
                    if (waited) _end(notTaken)
                    return
                }
                a.from = q.pointed
                _key(terminal.arrowKey(q.pointed > a.target))
                return
            }
            if (a.kind === "pick") {
                if (_key("\r")) a.phase = "sent"
            } else if (a.kind === "tick") {
                a.was = q.options[a.target].checked
                if (_key(" ")) a.phase = "ticked"
            } else if (ToolQuestion.returnOpensField(q)) {
                if (_key("\r")) a.phase = "field"
            } else {
                _chosen(a.snap)
            }
            return
        case "ticked":
            if (q.options[a.target].checked !== a.was) _end("")
            else if (waited) _end(notTaken)
            return
        case "field":
            if (ToolQuestion.fieldOpen(q)) _chosen(a.snap)
            else if (waited) _end(notTaken)
            return
        case "type":
            // Typed only into what takes words: the pointer on their option,
            // Antigravity's field open.
            if (q.pointed !== a.target || ToolQuestion.returnOpensField(q)) {
                _end(qsTr("The question changed: look again"))
                return
            }
            if (_key(a.text)) a.phase = "typed"
            return
        case "typed":
            if (ToolQuestion.shows(q, a.text)) {
                if (_key("\r")) a.phase = "sent"
            } else if (waited) {
                _end(qsTr("Typed, not sent: press Return in the terminal"))
            }
            return
        }
    }
    // The option for words chosen: the box takes them.
    function _chosen(q) {
        _end("")
        _wordsFor = q
        wordsWanted()
    }
}
