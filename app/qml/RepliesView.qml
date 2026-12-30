// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's Chat View (Pane > Chat View): the turns of the AI tool
// in its terminal as the tool's transcript keeps them -- each prompt, what the
// tool says on its way while it works (Now), and its answer -- with a box at
// the bottom that sends the tool a prompt, which can be said into it too; the replies can be read aloud as they come. Drawn
// over the terminal (TerminalContainer), which goes on running under it. What
// it shows is the tool's and the person's text: plain text, never markup, but
// for a table of Markdown's, which reads only as a grid (TablePart), and a
// code block, drawn as code (CodePart).
import QtQuick
import QtQuick.Controls
import QtQuick.Window
import CoolRetroTerm 1.0
import "Components"
import "AiCatalog.js" as AiCatalog
import "DroppedPaths.js" as DroppedPaths
import "LastTurn.js" as LastTurn
import "MarkdownTable.js" as MarkdownTable
import "PictureMarks.js" as PictureMarks
import "Printing.js" as Printing
import "SlashCommands.js" as SlashCommands
import "ToolFooter.js" as ToolFooter
import "ToolPrompt.js" as ToolPrompt
import "ToolQuestion.js" as ToolQuestion
import "utils.js" as Utils
import "menus" as Menus

FocusScope {
    id: view

    /// The terminal whose tool's turns are shown (a TerminalContainer).
    property QtObject terminal: null
    /// Its pane (a SplitPane leaf), for whether it needs the person; null
    /// while it has none.
    property var pane: null
    /// Wanted in sight: it fades in and out as this changes, at once with
    /// Reduce Motion, and says faded() once out of sight.
    property bool shown: false
    /// Drawn through the terminal's shaders (ChatScreen): it lies in the
    /// opening of its profile's frame, the profile's having one. Its Chat
    /// Frame is then drawn in `frameHolder`, round the screen, as it is.
    property bool screened: false
    property Item frameHolder: null
    /// Where a point of it is seen then (CurvedPointer).
    property QtObject pointer: null
    /// What it keeps free inside the frame's opening, whose corners are round
    /// (ChatScreen.margin).
    property size screenMargin: Qt.size(0, 0)
    readonly property real sideMargin: _side
    signal faded()
    /// It took the keyboard: its pane is the one the person is in.
    signal activated()
    readonly property alias promptBox: box
    readonly property alias feed: flick
    readonly property alias jumpButton: jump
    readonly property alias frame: chatFrame
    /// The newest is kept in sight as it comes, until the person scrolls up.
    property bool following: true

    readonly property string tool: terminal ? terminal.aiTool : ""
    /// The question of the tool's waiting on its screen, and the answer to
    /// it. While one waits, the box takes nothing but the words of an answer.
    QuestionAnswer {
        id: asker
        terminal: view.terminal
        sentAt: view._sentAt
        onWordsWanted: box.forceActiveFocus()
        onWordsTaken: box.text = ""
    }
    readonly property alias _asking: asker.asking
    property alias question: asker.question
    property alias _questionRead: asker._read
    readonly property alias _cardShown: asker.listed
    readonly property alias _writingIn: asker.writingIn
    readonly property alias _skipKeys: asker.skipKeys
    readonly property alias answering: asker.answering
    readonly property alias answerNote: asker.answerNote
    property alias cardAt: asker.cardAt
    function _readAsking() { return asker.readAsking() }
    function answerQuestion(i) { asker.answerQuestion(i) }
    function skipQuestion() { asker.skipQuestion() }
    function goOn() { asker.goOn() }
    function openQuestion() { asker.openQuestion() }
    function stopWords() { asker.stopWords() }
    readonly property bool locked: _asking && !_writingIn
    readonly property string _pausedWords: question.menu ? qsTr("%1's menu is open in the terminal").arg(tool)
                                                         : qsTr("%1 paused at a question").arg(tool)

    /// The keyboard to the prompt box, unless something in the view has it
    /// (a reply whose text is being selected).
    function takeKeyboard() {
        if (!activeFocus) box.forceActiveFocus()
    }

    // Edit > Copy and Paste, should the menu take ⌘C and ⌘V before the box
    // or a reply does, as a terminal's do (PreprocessedTerminal): what is
    // selected where the keyboard is, else the reply selected it is in; and
    // into the box (paste()), from wherever in the view the keyboard is, as
    // what is typed there goes (_typesIntoBox). The menu bar asks a reply's
    // text about ⌘V alone, and it does not take it, so this is where ⌘V
    // from a reply arrives.
    Connections {
        target: view.activeFocus ? copyAction : null
        function onTriggered() {
            var item = view.Window.activeFocusItem, bubble = view._bubbleOf(item)
            if (item && typeof item.copy === "function" && item.selectedText !== "") {
                // A card's text with code spans, rich text (_richOf), as it
                // is drawn, as plain text alone: copy() would put its HTML
                // there too, the spans' fill and fonts carried into what it
                // is pasted in.
                if (item.textFormat === TextEdit.RichText) fileIO.setClipboardText(MarkdownTable.plain(item.selectedText))
                else item.copy()
                if (bubble) view._copiedFrom(bubble.selectKey)
                return
            }
            if (bubble && bubble.selected) view.cardAction("copy", view._cardTarget(bubble))
        }
    }
    Connections {
        target: view.activeFocus && !view.locked ? pasteAction : null
        function onTriggered() { if (box.activeFocus || view._keyboardToBox()) view.paste() }
    }

    /// Edit > Paste (⌘V), and ⌃V, the key AI tools in a terminal take a
    /// picture with: text goes in as text; a picture alone (a screenshot, an
    /// image copied) as a PNG written for it (DropHelper), as a picture
    /// dropped does (insertPaths).
    function paste() {
        if (locked || _boxTaken) return
        // The words of an answer to a question (_writingIn): text alone.
        if (_asking) {
            box.paste()
            return
        }
        var picture = dropHelper.writePastedPicture()
        if (picture !== "") insertPaths([picture])
        else box.paste()
    }
    /// `paths` into the prompt box at its cursor, as a terminal types a
    /// drop's (DroppedPaths.js), but for a picture, for a tool that takes one
    /// (AiCatalog.pictureMark): that goes in as "[Image]"
    /// (PictureMarks.js), numbered from 1 in each prompt, out of sight, and
    /// goes to the tool as the picture (send()).
    function insertPaths(paths) {
        if (_asking || _boxTaken || paths.length === 0) return
        var words = []
        for (var i = 0; i < paths.length; i++) {
            if (_takesPictures && _nextPicture <= PictureMarks.MOST && dropHelper.isPicture(paths[i])) {
                var n = _nextPicture++
                _pictures[n] = paths[i]
                words.push(PictureMarks.mark(n))
            } else {
                words.push(DroppedPaths.escapeShellPath(paths[i]))
            }
        }
        box.insert(box.cursorPosition, words.join(" ") + " ")
        box.forceActiveFocus()
    }
    readonly property bool _takesPictures: AiCatalog.pictureMark(tool) !== null
    // The pictures put in the box since it was last empty, by their number in
    // it: their paths. One whose mark is no longer in the box is not sent; one
    // whose mark comes back (Undo) is.
    property var _pictures: ({})
    property int _nextPicture: 1
    /// The marks of pictures in the box's text: { start, end, picture }.
    function _pictureMarks(text) {
        return PictureMarks.marksIn(text).filter(function(m) { return _pictures[m.n] !== undefined })
                           .map(function(m) { return { start: m.start, end: m.end, picture: _pictures[m.n] } })
    }
    /// The mark Backspace (`back`) or Delete at `position` takes away whole:
    /// the one it is in or at the edge of, on that side; null for none.
    function _pictureMarkAt(position, back) {
        var marks = _pictureMarks(box.text)
        for (var i = 0; i < marks.length; i++) {
            var m = marks[i]
            if (back ? m.start < position && position <= m.end : m.start <= position && position < m.end) return m
        }
        return null
    }
    /// `text` as the parts sendPromptParts gives the tool: its pictures as
    /// pictures, where their marks are, and the text around them.
    function _partsOf(text) {
        var marks = _pictureMarks(text), parts = [], from = 0
        for (var i = 0; i < marks.length; i++) {
            if (marks[i].start > from) parts.push({ text: text.substring(from, marks[i].start) })
            parts.push({ picture: marks[i].picture })
            from = marks[i].end
        }
        if (from < text.length) parts.push({ text: text.substring(from) })
        return parts
    }

    // ---- the box's text as the view goes and comes
    //
    // Going to the terminal (⌃⌘R, the pane header's glyph, Pane > Chat View),
    // what is in the box goes into the tool's own prompt as a paste of it,
    // its pictures as pictures (TerminalContainer.sendPromptParts), without
    // Return: the person goes on with it there. Only while that prompt is
    // drawn taking keys (ToolPrompt.js): not into a menu or a question of the
    // tool's, which a paste could answer, nor into the shell once the tool
    // has gone. Then the pane keeps it (TerminalContainer.repliesDraft), and
    // the box has it again, its pictures with it, as the view next shows.
    // Coming back, the box takes what the tool's prompt holds (_takeToolDraft).
    function _handDraftOver() {
        _endWalk()
        var text = box.text
        if (text === "" || !terminal) return
        // Its parts first: emptied, the box lets its pictures go.
        var parts = _takesPictures ? _partsOf(text) : [{ text: text }]
        var draft = { text: text, pictures: _pictures, next: _nextPicture }
        box.text = ""
        if (text.trim() !== "" && !_asking && terminal.aiRunningNow()
                && ToolPrompt.takesKeys(terminal.recentText(terminal.screenLines()))) {
            terminal.sendPromptParts(parts, false)
            terminal.repliesHanded = draft
            return
        }
        terminal.repliesDraft = draft
    }
    /// About to be made again in another place (TerminalContainer.setChatHost):
    /// what is in the box waits there for it, not in the tool's own prompt.
    function leavePlace() {
        _keepAll()
        _endWalk()
        if (box.text === "" || !terminal) return
        var draft = { text: box.text, pictures: _pictures, next: _nextPicture }
        box.text = ""
        terminal.repliesDraft = draft
    }
    // ---- the prompts sent before, by ↑ and ↓ in the box
    //
    // ↑ on the text's first line puts the prompt before in the box's place,
    // its caret at the end, and ↓ on the last line the one after, what the
    // person had written there coming back past the newest. While one stands
    // as it was put there, its caret not moved, both keys go on over one of
    // several lines too. Changed or sent, it is the box's own text, and the
    // walk is over.

    // { list: the prompts as the walk began, the oldest first, at: the one in
    // the box, moved: its caret was, draft: { text, pictures, next }, what the
    // box held }; null with no walk.
    property var _walk: null
    property bool _walking: false
    /// The words of the prompts the person sent in this conversation, of those
    /// the view has read, and of its slash commands, the oldest first: one
    /// sent twice in a row once, without the marks of its pictures, and none
    /// so long that its read is cut (AiSessionLookup's kTurnsTextMax).
    function _promptsBefore() {
        var out = [], you = LastTurn.fromLabel("")
        function take(text) {
            text = PictureMarks.without(text)
            if (text.trim() !== "" && text.length <= 20000 && text !== out[out.length - 1]) out.push(text)
        }
        for (var i = 0; i < turns.count; i++) {
            var row = turns.get(i)
            if (row.mine && (row.command || row.sender === you)) take(row.text)
        }
        for (i = 0; i < prompts.model.count; i++) take(prompts.model.get(i).text)
        return out
    }
    /// ↑ (`back`) or ↓ in the box: whether it was taken for the walk.
    function walkPrompts(back) {
        if (box.readOnly || _writingIn || _queueWait || _toolDraftWait || (_queueEdits && box.text === "")
                || box.inputMethodComposing || box.selectionStart !== box.selectionEnd || (!back && !_walk)) return false
        if (!_walk || _walk.moved) {
            var line = box.positionToRectangle(box.cursorPosition).y
            if (back ? line > box.positionToRectangle(0).y : line < box.positionToRectangle(box.length).y) return false
        }
        var walk = _walk
        if (!walk) {
            var list = _promptsBefore()
            if (list.length === 0) return false
            walk = { list: list, at: list.length, moved: false,
                     draft: { text: box.text, pictures: _pictures, next: _nextPicture } }
        }
        var to = walk.at + (back ? -1 : 1)
        if (to < 0) return true
        var own = to === walk.list.length
        promptSlide.go(back)
        _putInBox(own ? walk.draft : { text: walk.list[to], pictures: ({}), next: 1 })
        walk.at = to
        walk.moved = false
        _walk = own ? null : walk
        return true
    }
    function _putInBox(draft) {
        _walking = true
        // A command put there opens no list of them.
        _slashClosedAt = draft.text
        box.text = draft.text
        _pictures = draft.pictures
        _nextPicture = draft.next
        box.cursorPosition = box.length
        _walking = false
    }
    /// The view goes: what the person had written is in the box again, if
    /// anything; the prompt in its place is in the conversation.
    function _endWalk() {
        if (_walk && _walk.draft.text !== "") _putInBox(_walk.draft)
        _walk = null
    }

    // What is typed in the tool's own prompt (ToolPrompt.draftOf), the box
    // empty: taken out of that prompt with Backspaces, one a character, and
    // put into the box once the prompt reads empty, so that it is in one
    // place only. Only where all of it can be read and taken: a tool it was
    // measured on, its prompt taking keys (no menu or question, which a
    // Backspace could work), nothing folded or scrolled away in it, no
    // picture but those the box gave it (repliesHanded, whose files the box
    // still knows), the cursor after its last character (Backspace takes what
    // is before it). Else it stays there, and nothing is sent. The tools take
    // Backspaces while they work too, into the prompt alone. A prompt that
    // does not read empty within 1.5 s gives the box nothing either, nothing
    // more being sent: what is left in it is in one place still. Not while
    // the box's own text still goes into that prompt (sendingParts): only
    // part of it would be read.
    property var _toolDraftWait: null
    function _takeToolDraft() {
        if (!terminal || _asking || box.text !== "" || _toolDraftWait || terminal.sendingParts
                || !terminal.aiRunningNow()) return
        var handed = terminal.repliesHanded
        terminal.repliesHanded = null
        var draft = ToolPrompt.draftOf(terminal.styledScreen(), tool)
        if (!draft || draft.text.trim() === "" || !draft.atEnd) return
        var own = !!handed && ToolPrompt.sameDraft(draft.text, handed.text)
        // Not taken as text where the box's pictures went and their marks
        // are not read back: they would be lost.
        if (!own && (!draft.whole || (handed && PictureMarks.marksIn(handed.text).length > 0))) return
        terminal.sendKeys(new Array(draft.keys + 1).join("\x7f"))
        // What tells, once gone from there, whether it was the tool's prompt
        // given back (TurnFollower._givenBack).
        follower.takenDraft = draft
        _toolDraftWait = { draft: own ? handed : { text: draft.text, pictures: ({}), next: 1 }, until: Date.now() + 1500 }
        toolDraftCheck.start()
    }
    Timer {
        id: toolDraftCheck
        interval: 100
        repeat: true
        onTriggered: {
            var wait = view._toolDraftWait
            if (wait && view._toolPromptEmpty() && !view.shown) {
                // Gone again meanwhile: the pane keeps it for the box.
                view.terminal.repliesDraft = wait.draft
            } else if (wait && view._toolPromptEmpty()) {
                // Before what was typed into the box meanwhile.
                var typed = box.text
                box.text = wait.draft.text + typed
                if (typed === "") {
                    view._pictures = wait.draft.pictures
                    view._nextPicture = wait.draft.next
                }
                box.cursorPosition = box.text.length
            } else if (wait && Date.now() < wait.until) {
                return
            }
            stop()
            view._toolDraftWait = null
        }
    }
    /// `drafts` ({ text, pictures }) as one, a line each or more, their
    /// pictures numbered anew: { text, pictures, next }.
    function _joinDrafts(drafts) {
        var next = 1, pictures = {}, texts = drafts.map(function(d) {
            return PictureMarks.replaced(d.text, function(mark, n) {
                if (d.pictures[n] === undefined) return mark
                pictures[next] = d.pictures[n]
                return PictureMarks.mark(next++)
            })
        })
        return { text: texts.join("\n"), pictures: pictures, next: next }
    }
    // ↑ in the empty box, prompts waiting in the tool's queue: all of them
    // back into the box to edit, as ↑ at the tool's own prompt takes them
    // back there (AiCatalog's editQueue). That key is pressed in the tool,
    // its prompt empty and drawn taking keys; what comes into that prompt is
    // taken out of it as _takeToolDraft does, once it is drawn the same
    // twice. The view's own words for them, when they are what is drawn, have
    // their pictures and the pastes the tool folds. What can not be read
    // stays there, and a notice says so.
    property var _queueWait: null
    readonly property bool _queueEdits: _editQueueKeys !== "" && _queuedCount > 0 && !locked && !_boxTaken
    function editQueue() {
        if (!_queueEdits || box.text !== "" || _asking || _queueWait || _toolDraftWait || !terminal
                || terminal.sendingParts || !terminal.aiRunningNow() || !_toolPromptEmpty()) return false
        _queueWait = { waiting: prompts.waiting(), drawn: "", until: Date.now() + 1500 }
        _press(_editQueueKeys)
        queueCheck.start()
        return true
    }
    /// ↑ in the empty box with prompts queued that editQueue() did not take, the
    /// tool's own prompt holding text or not to be read: a notice says so, true.
    function queueKept() {
        if (!_queueEdits || box.text !== "" || _asking || _queueWait || _toolDraftWait || !terminal || terminal.sendingParts) return false
        speechNotice = { code: "queue", message: qsTr("%1's own prompt is in use, so the queued messages stay in its queue: look in the terminal.").arg(tool) }
        return true
    }
    Timer {
        id: queueCheck
        interval: 100
        repeat: true
        onTriggered: {
            var wait = view._queueWait
            var draft = view.terminal ? ToolPrompt.draftOf(view.terminal.styledScreen(), view.tool) : null
            var drawn = draft ? draft.text : ""
            if (drawn.trim() !== "" && drawn === wait.drawn && draft.atEnd) {
                var known = view._joinDrafts(wait.waiting), own = ToolPrompt.holds(draft, known.text)
                if (own || draft.whole) {
                    stop()
                    view._queueWait = null
                    view.terminal.sendKeys(new Array(draft.keys + 1).join("\x7f"))
                    follower.takenDraft = draft
                    view._toolDraftWait = { draft: own ? known : { text: drawn, pictures: ({}), next: 1 }, until: Date.now() + 1500 }
                    toolDraftCheck.start()
                    prompts.takeOutQueued(own ? known.text : drawn)
                    return
                }
            }
            wait.drawn = drawn
            if (Date.now() < wait.until) return
            stop()
            view._queueWait = null
            if (drawn.trim() !== "")
                view.speechNotice = { code: "queue", message: qsTr("The queued messages are in %1's own prompt: edit them in the terminal.").arg(view.tool) }
        }
    }
    function _toolPromptEmpty() {
        var now = terminal ? ToolPrompt.draftOf(terminal.styledScreen(), tool) : null
        return !!now && now.text === ""
    }
    function _takeDraftBack() {
        var draft = terminal ? terminal.repliesDraft : null
        if (!draft) return
        terminal.repliesDraft = null
        // Before what was typed into the box meanwhile.
        if (box.text !== "") draft = _joinDrafts([draft, { text: box.text, pictures: _pictures }])
        box.text = draft.text
        _pictures = draft.pictures
        _nextPicture = draft.next
        // Not at once as the view is made: the box has its text only once
        // it is complete itself, and takes no caret past its end before.
        Qt.callLater(function() { box.cursorPosition = box.text.length })
    }

    opacity: 0
    visible: opacity > 0
    // Slides up a little as it fades in.
    transform: Translate { y: view.screened ? 0 : (1 - view.opacity) * 4 }
    onShownChanged: {
        _fade()
        if (shown) {
            _takeDraftBack()
            _takeToolDraft()
        } else {
            _quiet()
            _handDraftOver()
        }
    }
    Component.onCompleted: {
        _takeTextLook()
        _still = filePanes.reducesMotion()
        _speechPrefix = terminal ? terminal.repliesSpeechPrefix : ""
        prompts.takeBack()
        _takeDraftBack()
        _takeToolDraft()
        // At once in the Dashboard's window, which turns from pane to pane.
        if (shown && terminal && terminal.chatHost) opacity = 1
        else _fade()
        _readAll()
    }
    // Out of sight, or gone with its pane: its microphone closed, and what it
    // reads aloud stopped.
    Component.onDestruction: _keepAll()
    // Once: the view made after it in its place may have taken what was kept.
    property bool _kept: false
    function _keepAll() {
        if (_kept) return
        _kept = true
        _quiet()
        _keepClock()
        prompts.keep()
        // Gone before the tool's prompt read empty (_takeToolDraft): kept
        // only if it does now.
        if (_toolDraftWait && _toolPromptEmpty()) terminal.repliesDraft = _toolDraftWait.draft
    }
    onActiveFocusChanged: if (activeFocus) activated()

    // Whether what moves moves: read as it is about to, as the person may
    // turn Reduce Motion on or off at any time.
    function _moves() { return !filePanes.reducesMotion() }
    // As _moves() last said, for what moves for as long as it is shown (the
    // spinner): read every second.
    property bool _still: false

    function _fade() {
        fadeAnimation.stop()
        if (!_moves()) {
            opacity = shown ? 1 : 0
            if (!shown) faded()
            return
        }
        fadeAnimation.to = shown ? 1 : 0
        fadeAnimation.start()
    }
    NumberAnimation {
        id: fadeAnimation
        target: view
        property: "opacity"
        duration: 240
        easing.type: Easing.OutCubic
        onFinished: if (!view.shown) view.faded()
    }

    // ---- the turns

    // The turns read (AiSessionLookup.readTurns), a card a row, in the order
    // of the transcript: a turn's prompt, { at, replyAt: -1, mine: true,
    // sender, text, ended }, then each of its replies, { at, replyAt, mine:
    // false, text, woken }, `at` the turn's and `replyAt` the reply's place in
    // the transcript, which name it in every read, `when` the time its record
    // gives (-1 for none); `fresh` for one come since the view opened. And
    // between them, where the transcript has it, each slash command the tool
    // ran itself (its "commands"): { at, replyAt: -1, mine: true, command:
    // true, text: its line, output: what it wrote back, ended once it has (a
    // menu of its closed) }; `command` false, `output` "" for the others. And
    // what the tool said on its way, a row for all it said between two of its
    // replies: { at, replyAt: _notesAfter() of what comes before it, mine:
    // false, note: true, text: its notes, _noteBreak between them }. A prompt
    // CRT Plus typed (LastTurn.noteOf), as of a message, is a note too, in its
    // prompt's place.
    ListModel { id: turns }
    readonly property alias turnRows: turns
    // What the tool says on its way to the last turn's answer, while it works.
    // The last of its notes: once something else takes its place in Now, it is
    // with those before it in the history, and stays there (_keepNote).
    property string _note: ""
    // The note in Now, and the last kept in the history while it could still
    // have been there: where each is in the transcript, -1 for none.
    property real _noteAt: -1
    property real _noteKept: -1
    // The last turn read, for its notes.
    property var _notesTurn: null
    readonly property string _noteBreak: "\u001e"
    // Whether Now says the note, and nothing of its own or a question.
    readonly property bool _noteStands: nowShown && !paused && _compactFrom <= 0 && !(_onItsWay && !_works)
    on_NoteStandsChanged: if (!_noteStands) _keepNote()
    /// Prompts sent from the box, each shown until its turn is read. Those
    /// that wait in the tool's queue are drawn below Now, which is of the turn
    /// before them.
    SentPrompts {
        id: prompts
        terminal: view.terminal
        tool: view.tool
        session: view._session
        turns: view.turnRows
        // Selected, it stays so as the card of its turn, which takes its
        // place; with none, its selection goes with it, or Escape in the box
        // would let go of what is no longer there instead of stopping the
        // tool.
        onSettled: (since, at) => { if (view.selectedCard === view._sentKeyOf(since)) view.selectedCard = view.cardKeyOf(at, -1) }
        onDropped: since => { if (view.selectedCard === view._sentKeyOf(since)) view.selectedCard = "" }
        onCompactStarted: from => { if (view.nowShown) view._startClock(from) }
        onCompactEnded: if (view.nowShown) view._startClock(-1)
    }
    readonly property alias sentPrompts: prompts.model
    property alias _queuedCount: prompts.queuedCount
    readonly property alias _onItsWay: prompts.onItsWay
    readonly property alias _compactFrom: prompts.compactFrom
    readonly property alias _compacting: prompts.compacting
    function _settleSent(queued, queuedAt, commandTaken) { prompts.settle(queued, queuedAt, commandTaken || "") }
    // The first read of a session is done: what comes after it is new, and
    // fades in.
    property bool _loaded: false
    // When something woke the tool after its last turn had ended, as the
    // transcript has it (its "wokenWhen"), while it works on that: -1 for
    // none.
    property real _wokenWhen: -1
    // Whether the last turn read has ended, and nothing woke the tool since.
    property bool _turnRests: false

    // The session whose transcript is read: the running tool's own, not one
    // an older tool in the pane left (TerminalContainer.aiSession stays after
    // its tool quits). "" while it has none yet: Codex and Antigravity CLI
    // name theirs with the first prompt.
    readonly property string _session: {
        var s = terminal ? terminal.aiSession : null
        return s && s.sessionId && s.program === AiCatalog.processOf(tool) ? s.program + ":" + s.sessionId : ""
    }
    // The session a read was asked for.
    property string _askedFor: ""
    on_SessionChanged: {
        _printEnd()
        turns.clear()
        selectedCard = ""
        prompts.otherSession()
        _note = ""
        _noteAt = -1
        _noteKept = -1
        _notesTurn = null
        _loaded = false
        _wokenWhen = -1
        _turnRests = false
        _lastReplyAt = -1
        follower.reset()
        _readAll()
    }
    // As many turns before the last as a view opened on a session shows.
    readonly property int _earlierShown: 20
    function _readAll() {
        if (_session !== "") follower.readNow(_earlierShown)
    }

    // Whether the pane works as its card in the Dashboard would say (not while
    // it needs the person): read every second, as the Dashboard reads its
    // cards.
    property bool _cardWorks: false
    readonly property bool _works: follower.works === true
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: view.shown && !!view.terminal
        onTriggered: view._tick()
    }
    function _tick() {
        _still = !_moves()
        var day = new Date().toDateString()
        if (day !== _day) _day = day
        var t = terminal
        _readAsking()
        var needsPerson = !!pane && pane.agentNeedsPerson === true
        _cardWorks = AiCatalog.stateInPane(needsPerson, t.aiState, t.title, Date.now() - t.lastOutputMs()) === "working"
        follower.follow()
        if (!nowShown && follower.works === false) _seenIdle = true
        prompts.tick(_works)
    }

    TurnFollower {
        id: follower
        terminal: view.terminal
        tabs: typeof terminalTabs !== "undefined" ? terminalTabs : null
        active: view.shown
        cardWorks: view._cardWorks
        expects: view._compactFrom > 0
        // Its own: the Dashboard's reads and this one's drop none of each
        // other's.
        reader: "replies " + appRoot.mintUuid()
        // Given back to the tool's own prompt, the prompt comes into the box,
        // where the person writes: as in the terminal, where it is in the
        // tool's, to send again or change; and a prompt sent from the box
        // meanwhile would go after it.
        // Stopped from a remote client, it goes back to that one's box (ChatFeed).
        onTakenBack: if (view.shown && !view.terminal.stoppedByRemote()) view._takeToolDraft()
        onRead: function(transcript, history) {
            if (transcript === null) {
                view._askedFor = view._session
                return
            }
            if (view._session !== "" && view._askedFor === view._session) view._take(transcript)
        }
    }

    function _rowOf(at, replyAt) {
        for (var i = turns.count - 1; i >= 0; i--) {
            var row = turns.get(i)
            if (row.at === at && row.replyAt === replyAt) return i
        }
        return -1
    }
    // A card into the list: one it has, its words and end brought up to date
    // in place; another, put where its place in the transcript says. Whether
    // it was new.
    function _put(card) {
        if (card.when === undefined) card.when = -1
        if (card.note === undefined) card.note = false
        var i = _rowOf(card.at, card.replyAt)
        if (i >= 0) {
            if (turns.get(i).text !== card.text) turns.setProperty(i, "text", card.text)
            if (turns.get(i).when !== card.when) turns.setProperty(i, "when", card.when)
            if (turns.get(i).ended !== card.ended) turns.setProperty(i, "ended", card.ended)
            if (turns.get(i).output !== card.output) turns.setProperty(i, "output", card.output)
            return false
        }
        var k = turns.count
        while (k > 0 && _placeOf(turns.get(k - 1)) > _placeOf(card)) k--
        turns.insert(k, card)
        return true
    }
    // A card's place in the transcript, the list's order: a command run in the
    // middle of a turn, or a compact, comes before the replies after it.
    function _placeOf(card) { return card.replyAt >= 0 ? card.replyAt : card.at }
    // The place in the list of what the tool said after the reply at `at`, or
    // after the prompt there: right below it. Records are never a byte long.
    function _notesAfter(at) { return at + 0.5 }
    // The notes of `turn` into the list, but the one Now says.
    function _putNotes(turn) {
        var notes = turn.notes || [], replies = turn.replies || [], runs = []
        for (var i = 0, r = 0; i < notes.length; i++) {
            if (_note !== "" && notes[i].at === _noteAt) continue
            while (r < replies.length && replies[r].at < notes[i].at) r++
            var place = _notesAfter(r > 0 ? replies[r - 1].at : turn.at)
            if (runs.length === 0 || runs[runs.length - 1].place !== place)
                runs.push({ place: place, when: _timeIn(notes[i]), said: [] })
            runs[runs.length - 1].said.push(notes[i].text)
        }
        for (i = 0; i < runs.length; i++)
            _put({ at: turn.at, replyAt: runs[i].place, when: runs[i].when, mine: false, sender: "",
                   text: runs[i].said.join(_noteBreak), woken: false, ended: false, fresh: _loaded,
                   command: false, output: "", note: true })
    }
    // The note Now has said goes into the history, for good: Now says it no
    // more, also when what took its place there has gone.
    function _keepNote() {
        if (_note === "" || !_notesTurn) return
        _noteKept = _noteAt
        _note = ""
        _putNotes(_notesTurn)
    }
    // A read's turns into the list.
    function _take(transcript) {
        var withdrawn = transcript.withdrawn || []
        for (var w = 0; w < withdrawn.length; w++) _withdraw(withdrawn[w])
        var list = transcript.turns || []
        var last = list.length > 0 ? list[list.length - 1] : null
        var notes = last && last.notes || []
        _notesTurn = last
        _noteAt = notes.length > 0 ? notes[notes.length - 1].at : -1
        _note = _noteAt >= 0 && _noteAt === _noteKept ? "" : transcript.note || ""
        _wokenWhen = last && typeof last.wokenWhen === "number" && last.wokenWhen > 0 ? last.wokenWhen : -1
        _turnRests = !!last && !!last.ended && _wokenWhen < 0
        var newTurn = -1, wasLoaded = _loaded
        // Replies come since the last read, to be read aloud: after all those
        // read before, not an earlier one only read now (a pin sought).
        var aloud = [], newest = _lastReplyAt, printed = null
        for (var i = 0; i < list.length; i++) {
            var t = list[i]
            var from = LastTurn.fromOf(t.prompt), typed = LastTurn.noteOf(from)
            if (_put({ at: t.at, replyAt: -1, when: _timeIn(t), mine: true, sender: LastTurn.fromLabel(from.from, from.name),
                       text: typed || from.text, woken: false, ended: !!t.ended,
                       fresh: _loaded && !prompts.waitedInQueue(from.text), command: false, output: "", note: typed !== "" }))
                newTurn = t.at
            var replies = t.replies || []
            for (var j = 0; j < replies.length; j++) {
                var reply = replies[j]
                var isNew = _put({ at: t.at, replyAt: reply.at, when: _timeIn(reply), mine: false, sender: "",
                                   text: reply.text || "", woken: !!reply.woken, ended: false, fresh: _loaded,
                                   command: false, output: "" })
                if (isNew && wasLoaded && reply.at > _lastReplyAt) {
                    if (terminal.repliesAloud) aloud.push({ id: _speechIdOf(t.at, reply.at), text: reply.text || "" })
                    printed = { at: t.at, replyAt: reply.at, text: reply.text || "" }
                } else if (!isNew && _printKey !== "" && _printKey === cardKeyOf(t.at, reply.at)) {
                    _printGrew(reply.text || "")
                }
                newest = Math.max(newest, reply.at)
            }
            _putNotes(t)
        }
        if (wasLoaded && newest > _lastReplyAt) _startClock(-1)
        _lastReplyAt = newest
        for (i = 0; i < aloud.length; i++) speech.speak(aloud[i].text, aloud[i].id, false)
        if (printed) _print(cardKeyOf(printed.at, printed.replyAt), printed.text)
        var commands = transcript.commands || []
        for (i = 0; i < commands.length; i++) {
            var wrote = commands[i].output || "", key = _outputKeyOf(commands[i].at)
            if (wasLoaded && wrote !== "" && wrote !== _outputAt(commands[i].at)) _printBeside(key, wrote)
            _put({ at: commands[i].at, replyAt: -1, when: _timeIn(commands[i]), mine: true, sender: "",
                   text: commands[i].line,
                   woken: false, ended: commands[i].outAt >= 0, fresh: _loaded, command: true,
                   output: wrote })
        }
        prompts.queueCompacts = (transcript.queued || []).indexOf("") >= 0
        _settleSent(transcript.queued || [], transcript.queuedAt || [], transcript.commandTaken || "")
        if (!wasLoaded && nowShown && !_seenIdle) _startClock(_clockOnOpen())
        // What it said before the view read it is not printed.
        if (!wasLoaded) _noteSeen = _noteKey()
        _loaded = true
        // One that Now does not say: the tool waits, or has quit. Once all
        // that this read changes has been.
        Qt.callLater(_settleNote)
        seekPinned()
        // A new last turn: the end of the one before, which the read of the
        // last turn alone leaves out; also of one that had ended, which may
        // have answered again since, woken in the background.
        if (wasLoaded && newTurn >= 0 && newTurn === _lastTurnAt() && turns.get(0).at < newTurn)
            follower.readNow(1)
    }
    // Put off, it may come as the view goes (_kept), which has no notes to keep then.
    function _settleNote() { if (!_kept && !_noteStands) _keepNote() }
    // PRINTING ////////////////////////////////////////////////////////////////
    // A reply new since the view read its session, printed as it comes when
    // the pane's profile says so (slowPrinting): its card's text grows
    // (cardRow's `printing`) at the pace Printing.js plans, the rest of the
    // feed untouched; never one read before, nor one the view finds as it
    // opens. Only the newest prints: one still printing as another comes is
    // shown whole. All else the tool shows prints the same: Now's line
    // (its _printKey "now"), a question's words
    // ("question"), its options there at once to answer it, and what a
    // command wrote back (_outputKeyOf); but never over a reply that prints.
    // A click anywhere in the view, or a key that types, shows
    // the rest at once; Escape does not, it is for the tool. With the
    // profile's printingSound, the printing sound plays while the view has
    // the keyboard (its pane focused, its window active), unless Settings >
    // Chat mutes it; a reply caught up a moment waits for more of itself.
    property string _printKey: ""
    property string _printText: ""
    // Its code blocks and tables, printed whole.
    readonly property var _printBlocks: MarkdownTable.blocks(_printText)
    property string _printShown: ""
    property int _printCut: 0
    property var _printPlan: null
    property real _printFrom: 0
    readonly property bool printing: _printKey !== ""
    readonly property string _soundOwner: "replies " + appRoot.mintUuid()
    readonly property bool _sounds: printing && !_printQuiet && _sendSounds
    // What prints makes no sound: "Thinking…" and "Compacting…", the app's
    // words and not the tool's, which come the moment a prompt is sent and
    // would play over its sound.
    property bool _printQuiet: false
    on_SoundsChanged: if (!_sounds) printingSound.stop(_soundOwner)
    // A prompt sent from the box has its sound (PrintingSound.sent) by the
    // same rules, printing or not: from the pane with the keyboard, or with
    // Settings > Chat's Play Sounds from Panes Not in Focus, from any pane in
    // sight, its tab in front and its window not minimized. Each by its own
    // profile.
    // None of either while hands-free is on, in whichever pane: its
    // microphone would be open as they play, and hear them.
    readonly property bool _sendSounds: !!_profile && _profile.printingSound
                                        && !appSettings.mutePrintingSounds && shown && appRoot.handsFreeView === null
                                        && (activeFocus && Window.active
                                            || appSettings.soundsFromUnfocusedPanes && _inSight)
    readonly property bool _inSight: visible && Window.window !== null && Window.window.visible
                                     && Window.window.visibility !== Window.Minimized
    // Lines of the first rows: what prints at the start speed.
    readonly property int _printRows: 3
    // Caught up with a reply still being written: how long it waits for more.
    readonly property real _printWaits: 1
    // Faster than this many times the start speed, the sound runs.
    readonly property real _printFast: 4

    function _print(key, text, quiet) {
        if (!_profile || !_profile.slowPrinting || !shown || text === "") return
        _printEnd()
        _printQuiet = quiet === true
        _printKey = key
        _printText = text
        _printShown = ""
        _printCut = 0
        _printFrom = Date.now()
        _printPlan = Printing.pace(text.length, Printing.firstRows(text, _printColumns(), _printRows),
                                   _profile.slowPrintingSpeed, _profile.slowPrintingLongest)
        printTimer.start()
        _printStep()
    }
    function _printGrew(text) {
        if (text === _printText) return
        if (!text.startsWith(_printText.substring(0, _printCut))) {
            _printEnd()
            return
        }
        var t = (Date.now() - _printFrom) / 1000
        _printPlan = Printing.grown(_printPlan, t, text.length, Printing.firstRows(text, _printColumns(), _printRows),
                                    _profile.slowPrintingSpeed, _profile.slowPrintingLongest)
        _printText = text
    }
    function _printStep() {
        var t = (Date.now() - _printFrom) / 1000
        var cut = Printing.cut(_printText, Math.max(_printCut, Math.floor(Printing.at(_printPlan, t))), _printBlocks)
        var paragraph = Printing.paragraphEnded(_printText, _printCut, cut)
        if (cut !== _printCut) {
            _printCut = cut
            _printShown = _printText.substring(0, cut)
        }
        var caughtUp = cut >= _printText.length
        if (caughtUp && t >= _printPlan.end + _printWaits) {
            _printEnd()
            return
        }
        if (_sounds && !caughtUp) {
            var fast = Printing.speed(_printPlan, t) > _printFast * _profile.slowPrintingSpeed
            printingSound.print(_soundOwner, _profile.printingSoundVolume, fast, _profile.printingSoundName)
            if (paragraph) printingSound.paragraph(_soundOwner)
        } else {
            printingSound.stop(_soundOwner)
        }
    }
    /// What prints shown whole, at once.
    function _printEnd() {
        if (_printKey === "") return
        printTimer.stop()
        printingSound.stop(_soundOwner)
        _printKey = ""
        _printShown = ""
        _printText = ""
        _printPlan = null
    }
    function skipPrinting() { _printEnd() }
    // Something other than a reply: a reply that prints goes on, this whole.
    function _printBeside(key, text, quiet) {
        if (_loaded && (!printing || _printBesides)) _print(key, text, quiet)
    }
    readonly property bool _printBesides: _printKey === "now" || _printKey === "question" || _printKey.startsWith("output:")
    function _printEndOf(key) { if (_printKey === key) _printEnd() }
    function _outputKeyOf(at) { return "output:" + at }
    // What the command at `at` has written back, as the list has it.
    function _outputAt(at) {
        for (var i = turns.count - 1; i >= 0; i--)
            if (turns.get(i).command && turns.get(i).at === at) return turns.get(i).output
        return ""
    }
    // What Now's line and the question card say, "" while they are hidden.
    // Printed once the read or the reading of the screen that changed it is
    // done: a reply it brought goes first. By then the view may be going
    // (_kept), when none of its functions can be called.
    readonly property string _nowSaid: nowLine.visible ? nowWhole.text : ""
    readonly property string _askedText: questionCard.visible ? questionCard.question.text || "" : ""
    on_NowSaidChanged: { _printEndOf("now"); Qt.callLater(_printNow) }
    on_AskedTextChanged: { _printEndOf("question"); Qt.callLater(_printAsked) }
    // The tool's note, or its question, back after something stood in for it,
    // or with the session read again, is seen: not printed again.
    function _printNow() {
        if (_kept || _printKey === "now" || _nowSaid === "") return
        var ours = paused || _nowIsOurs
        if (!ours && _noteKey() === _noteSeen) return
        if (!ours) _noteSeen = _noteKey()
        _printBeside("now", _nowSaid, !paused && _nowIsOurs)
    }
    function _printAsked() {
        if (_kept || _printKey === "question" || _askedText === "") return
        var asked = _lastTurnAt() + ":" + _askedText
        if (asked === _askedSeen) return
        _askedSeen = asked
        _printBeside("question", _askedText)
    }
    // The last note Now said and the last question shown, each with its turn.
    function _noteKey() { return _lastTurnAt() + ":" + _note }
    property string _noteSeen: ""
    property string _askedSeen: ""
    // How many characters a reply's row holds, for its first rows.
    function _printColumns() {
        var ten = _naturalWidth("0000000000", false)
        return Math.max(20, Math.floor((_columnFor(_feedWidth) - 2 * _textInset) / Math.max(1, ten / 10)))
    }
    // Whether `event` types: a key with text, Return, Tab and Backspace
    // among them, but not Escape, an arrow or a key with ⌘ or ⌃.
    function _printSkips(event) {
        if (event.key === Qt.Key_Escape || event.text === "" || (event.modifiers & (Qt.ControlModifier | Qt.MetaModifier)))
            return false
        var c = event.text.charCodeAt(0)
        return !(c >= 0xf700 && c <= 0xf8ff)
    }
    // 30 steps a second: each lays its card's last lines out again, which
    // at 60 cost a long reply's printing more than twice the CPU for two
    // characters a step at the start speed.
    Timer {
        id: printTimer
        interval: 33
        repeat: true
        onTriggered: view._printStep()
    }

    // A prompt the tool gave back (readTurns' "withdrawn"): its card gone, and
    // one sent from the box before the tool wrote it, which no turn of its
    // will settle.
    function _withdraw(gone) {
        for (var i = turns.count - 1; i >= 0; i--) {
            var row = turns.get(i)
            if (row.at !== gone.at || row.command) continue
            if (selectedCard === cardKeyOf(row.at, row.replyAt)) selectedCard = ""
            turns.remove(i)
        }
        prompts.withdraw(gone)
    }
    // Where the last turn read is in the transcript, its slash commands left
    // out; -1 with none.
    function _lastTurnAt() {
        for (var i = turns.count - 1; i >= 0; i--)
            if (!turns.get(i).command) return turns.get(i).at
        return -1
    }

    // The time a read gives one of its turns, replies or commands: -1 for
    // none.
    function _timeIn(read) { return typeof read.when === "number" && read.when > 0 ? read.when : -1 }
    // Today, as a card's time is told: brought up to date each second while
    // the view is shown, so that a card of yesterday says so after midnight.
    property string _day: new Date().toDateString()
    /// A card's time, `ms` since the epoch, in the person's locale: its time
    /// of day ("9:12", "9:12 AM"), after its date when it is not of today
    /// ("Dec 19, 23:03"), and its year when not of this one; "" for none.
    /// `day` is _day, on which the time told depends.
    function _timeOf(ms, day) {
        if (!(ms > 0)) return ""
        var at = new Date(ms), now = new Date(), locale = Qt.locale()
        var time = at.toLocaleTimeString(locale, Locale.ShortFormat)
        if (at.toDateString() === day) return time
        return locale.toString(at, at.getFullYear() === now.getFullYear() ? "MMM d" : "MMM d, yyyy") + ", " + time
    }

    /// Send `box`'s text to the tool as a prompt (TerminalContainer.sendPrompt):
    /// only while the tool still runs, or the shell under it would run it as
    /// a command.
    function send() {
        // Said into the box: sent once the last of it is heard. Hands-free
        // goes on, and what it heard goes as it is.
        if (_boxTaken) {
            _sendWhenHeard = true
            stopDictation()
            if (_dictating) return
            _sendWhenHeard = false
        }
        var text = box.text
        if (_writingIn) {
            asker.answerWords(text)
            return
        }
        if (_readAsking() || text.trim() === "" || !terminal || !terminal.aiRunningNow()) return
        var command = SlashCommands.parse(text)
        var parts = _takesPictures ? _partsOf(text) : [{ text: text }]
        var pictured = parts.some(function(p) { return p.picture !== undefined })
        // Hands-free, no one may be looking: a prompt that did not go is
        // told, and one the tool asks a question under meanwhile is not
        // finished with a Return, which would answer it.
        var whole = pictured || handsFree
        var since = prompts.add(text, pictured ? JSON.stringify(_pictures) : "")
        _sentAt = Date.now()
        terminal.promptSentAt = _sentAt
        // One with pictures goes with all of them or not at all: back in the
        // box then, with why, and hands-free off. A prompt of text alone
        // goes at once (sendPrompt), unless one with pictures still goes,
        // which it follows.
        if (whole) {
            // Told to the view there is by then: this one may have gone, its
            // sent prompts kept by the pane (repliesSent), or been made again
            // in another place with them (TerminalContainer.setChatHost).
            var to = terminal
            to.sendPromptWhole(parts, function() { to.promptGiven(text, to.repliesView) }, function(reason) {
                if (to.repliesView) to.repliesView.notSent(since, reason)
                else if (to.repliesSent) to.repliesSent.rows = to.repliesSent.rows.filter(function(e) { return e.since !== since })
            }, { text: text, pictures: _pictures, next: _nextPicture })
        } else if (parts.length === 1 && parts[0].text !== undefined && !terminal.sendingParts) terminal.sendPrompt(text)
        else terminal.sendPromptParts(parts)
        if (!whole) terminal.promptGiven(text, view)
        if (_sendSounds && !appSettings.mutePromptSounds) printingSound.sent(_soundOwner, _profile.printingSoundVolume, _profile.promptSound)
        box.text = ""
        follower.afterSend()
        following = true
        scrollToEnd(true)
        // A command that opens a menu of the tool's: the terminal, where the
        // person answers it, until it closes.
        var known = command ? SlashCommands.named(toolCommands.all, command.name) : null
        if (known && known.opens && command.args === "")
            terminal.repliesAwayFor(text.trim(), turns.count > 0 ? turns.get(turns.count - 1).at : -1)
    }

    /// The prompt sent at `since` did not go, for `reason`: back in the box
    /// (TerminalContainer.repliesDraft), and hands-free off.
    function notSent(since, reason) {
        if (handsFree) appRoot.handsFreeView = null
        prompts.takeOut(since)
        if (shown) _takeDraftBack()
        speechNotice = { code: "notSent", message: qsTr("Not sent: %1.").arg(reason) }
    }

    // A prompt that went to the tool from a remote client (ChatFeed): on its
    // way here too.
    Connections {
        target: view.terminal
        function onPromptGiven(text, by) {
            if (by === view) return
            prompts.add(text)
            view._sentAt = view.terminal.promptSentAt
            follower.afterSend()
        }
    }

    // ---- the tool's footer: a caption under the box
    //
    // What the tool draws under its prompt in the terminal (ToolFooter.js),
    // read from its screen every two seconds while the view shows, and as the
    // tool comes to rest: the agents of its session at work and how much of
    // its context is left, as one dim line under the box, the context's part
    // in the color of a question waiting at 10% or less. A click on it, or
    // Return or Space with it in focus (↓ from the box), opens the list of its
    // agents, a row each, above it.
    // Nothing while the tool draws none of it.

    /// ToolFooter.read()'s, null for nothing drawn.
    property var footer: null
    property bool footerOpen: false
    function readFooter(text) { footer = ToolFooter.read(tool, text) }
    function _readFooterNow() { if (terminal) footer = terminal.toolFooter() }
    readonly property var caption: ToolFooter.caption(footer)
    readonly property bool captionShown: caption.work !== "" || caption.left !== ""
    readonly property bool captionLow: !!footer && footer.left >= 0 && footer.left <= 10
    readonly property bool _captionOpens: !!footer && footer.agents.length > 0
    on_CaptionOpensChanged: if (!_captionOpens) footerOpen = false
    Timer {
        interval: 2000
        repeat: true
        triggeredOnStart: true
        running: view.shown && !!view.terminal && view.tool !== ""
        onTriggered: view._readFooterNow()
    }

    // ---- slash commands: a list of them as "/" starts the box
    //
    // As the tool's own prompt lists them: the box holding "/" and a name
    // alone, the commands whose name has what follows the "/" show above it,
    // the first marked; ↑ and ↓ mark another, Tab puts the one marked in the
    // box, Return sends it, or puts it in when what it must have after it is
    // still to be typed (a hint of "<…>"), and Escape closes the list. Sent,
    // the tool runs it as it would one typed at its prompt; one that opens a
    // menu of the tool's gives way to the terminal until it closes (send,
    // TerminalContainer.repliesAwayFor). A line that starts with a space is a
    // prompt: no list, and the tool takes it as one.

    /// The tool's commands; the added ones are asked for as "/" is typed.
    readonly property alias commandsKnown: toolCommands
    ToolCommands {
        id: toolCommands
        tool: view.tool
        session: view.terminal ? view.terminal.aiSession : null
    }
    /// What follows the "/" while the box holds a command's name alone, else
    /// null.
    readonly property var slashTyped: {
        var m = /^\/([^\s]*)$/.exec(box.text)
        return m ? m[1] : null
    }
    onSlashTypedChanged: {
        slashAt = 0
        if (slashTyped !== null) toolCommands.ask()
    }
    readonly property var slashMatches: slashTyped === null ? [] : SlashCommands.matching(toolCommands.all, slashTyped, 60)
    // The box's text as Escape closed the list: closed until it changes.
    property string _slashClosedAt: ""
    readonly property bool slashShown: slashMatches.length > 0 && box.activeFocus && !_asking && box.text !== _slashClosedAt
    /// The command marked in the list.
    property int slashAt: 0
    /// Command `i` of the list into the box, "/" and its name, a space after
    /// it when Tab put it there and something may follow it; with `run`,
    /// sent, unless what it must have after it is still to be typed.
    function pickCommand(i, run) {
        var command = slashMatches[i]
        if (!command) return
        var needs = /^</.test(command.hint || "")
        box.text = "/" + command.name + (needs || (!run && (command.hint || "") !== "") ? " " : "")
        box.cursorPosition = box.text.length
        if (run && !needs) send()
    }

    // ---- keys for the tool: its queue taken now, its turn stopped

    readonly property string _sendNowKeys: AiCatalog.sendNowKeys(tool)
    /// `keys` as the Mac names them: a control character as ⌃ and its letter.
    function _keysName(keys) {
        return keys.split("").map(function(c) {
            var code = c.charCodeAt(0)
            return code < 32 ? "\u2303" + String.fromCharCode(code + 64) : c
        }).join(" ")
    }
    readonly property string _editQueueKeys: AiCatalog.editQueueKeys(tool)
    readonly property string _interruptKeys: AiCatalog.interruptKeys(tool)
    readonly property bool _interruptTwice: AiCatalog.interruptsTwice(tool)
    /// Have the tool take what waits in its queue right away (its sendNow
    /// keys), the box's text sent first, as the tool sends its own draft
    /// with them; not while a prompt is being said into the box, which would
    /// go after the keys, nor while a /compact runs (_compacting).
    function sendNow() {
        if (_sendNowKeys === "" || _boxTaken || _compacting || !terminal || !terminal.aiRunningNow()
                || _readAsking()) return
        if (box.text.trim() !== "") send()
        _press(_sendNowKeys)
        follower.afterSend()
    }
    /// Stop the turn the tool works on (its interrupt key), pressed again on
    /// its own 0.3 s later for a tool that takes it twice (Copilot CLI): in
    /// one read the two could be taken for another key. Not again within
    /// 1.5 s, as twice in a row at its prompt Claude Code opens its rewind
    /// menu, out of sight under the view; nor while a question of the tool's
    /// waits on its screen (_asking, read again here), which the key would
    /// answer No.
    function interrupt() {
        var now = Date.now()
        if (_interruptKeys === "" || !terminal || now - Math.max(_interruptedAt, terminal.toolStoppedAt) < 1500
                || _readAsking()) return
        _interruptedAt = now
        terminal.toolStoppedAt = now
        _press(_interruptKeys)
        if (_interruptTwice) {
            // 0.3 s after the first goes, which waits for the Return of a
            // prompt just sent as _press does.
            interruptAgain.interval = Math.max(0, _sentAt + terminal.keysDelay - now) + 300
            interruptAgain.restart()
        }
        follower.afterSend()
    }
    Timer {
        id: interruptAgain
        onTriggered: if (view.terminal && !view._readAsking()) view._press(view._interruptKeys)
    }
    property real _interruptedAt: 0
    /// Whether Escape, where nothing nearer in the view takes it, stops the
    /// tool's turn: while it works, and while a prompt sent is on its way to
    /// it, Now already showing: its title rests through a /compact (Claude
    /// Code's), and it tells of a turn a moment after its Return. Not while a
    /// question waits (_asking); one drawn since it was last read is found by
    /// interrupt(), which then sends nothing.
    readonly property bool _escapeStops: _interruptKeys !== "" && !_asking && !!terminal && (_works || _onItsWay)
    // ⌃X pressed in the box, waiting for ⌃S, for 3 s as the tool's chords do.
    property real _chordAt: 0
    // Keys go once the Return of a prompt just sent has
    // (TerminalContainer.keysDelay); a prompt with pictures still going keeps
    // them for after its own (TerminalContainer.sendKeys).
    property real _sentAt: 0
    property string _keysWaiting: ""
    function _press(keys) {
        var wait = _sentAt + terminal.keysDelay - Date.now()
        if (wait <= 0 && _keysWaiting === "") {
            terminal.sendKeys(keys)
            return
        }
        _keysWaiting += keys
        keysWait.interval = Math.max(1, wait)
        keysWait.restart()
    }
    Timer {
        id: keysWait
        onTriggered: {
            var keys = view._keysWaiting
            view._keysWaiting = ""
            if (view.terminal) view.terminal.sendKeys(keys)
        }
    }

    // ---- the question card (QuestionAnswer)

    // The card's keys, while it has the keyboard: ↑ and ↓ move its choice,
    // a digit puts it on that option, Return or Space takes it, → goes on
    // where the hints say it does, Escape skips the question; ↓ past the
    // last option, the keyboard back to the box.
    function _cardKey(event) {
        if (!_cardShown || (event.modifiers & ~Qt.KeypadModifier)) return false
        var count = question.options.length
        switch (event.key) {
        case Qt.Key_Up:
            cardAt = Math.max(0, cardAt - 1)
            return true
        case Qt.Key_Down:
            if (cardAt >= count - 1) box.forceActiveFocus()
            else cardAt++
            return true
        case Qt.Key_Return:
        case Qt.Key_Enter:
        case Qt.Key_Space:
            answerQuestion(cardAt)
            return true
        case Qt.Key_Right:
            if (!ToolQuestion.goesOn(question)) return false
            goOn()
            return true
        case Qt.Key_Escape:
            if (_skipKeys === "") return false
            skipQuestion()
            return true
        }
        if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9 && event.key - Qt.Key_1 < count) {
            cardAt = event.key - Qt.Key_1
            return true
        }
        return false
    }

    // ---- speech: a prompt said into the box, replies read aloud

    // Dictation (the `speech` service, speechservice.h), one microphone for
    // every view: only the view that opened it takes what it hears, and the
    // others' microphone buttons wait until it is closed. What is heard goes
    // in where the box's cursor (or selection) was as it opened, the whole of
    // it each time, as the service gives it, so the box takes no typing
    // meanwhile. The microphone button, or Escape, closes it, the last of it
    // still coming (dictationFinal); Return or Send closes it and sends once
    // that has come. Hands-free (handsFree) opens it again by itself.
    property bool _dictating: false
    // The box is what is being said, and takes nothing else: plain dictation,
    // or the last words of hands-free, stopped.
    readonly property bool _boxTaken: _dictating && !handsFree
    // What the microphone button and Escape turn off: dictation, or
    // hands-free, whose microphone may be closed for a while.
    readonly property bool _micOn: _dictating || handsFree
    property string _heardBefore: ""
    property string _heardAfter: ""
    property bool _sendWhenHeard: false
    /// Why the last dictation did not start or stopped, said over the box
    /// until dismissed or another starts: { code, message } as
    /// dictationError() gives them; null for none.
    property var speechNotice: null
    readonly property bool listening: _dictating && speech.listening
    // Hands-free elsewhere holds no other button: it ends as another starts.
    readonly property bool _micFree: speech.dictationState === "idle" || appRoot.handsFreeView !== null

    function toggleDictation() {
        if (_micOn) closeMicrophone()
        else _startDictation(false)
    }
    function closeMicrophone() {
        if (handsFree) stopHandsFree()
        else stopDictation()
    }
    // `allowServer`: the person said yes to sending what they say to Apple,
    // for this once (speechNotice "onDeviceUnavailable").
    function _startDictation(allowServer) {
        if (locked || !_micFree) return
        appRoot.handsFreeView = null
        speechNotice = null
        _heardBefore = box.text.slice(0, box.selectionStart)
        _heardAfter = box.text.slice(box.selectionEnd)
        _sendWhenHeard = false
        // Before it is asked: a refusal comes back at once (dictationError).
        _dictating = true
        speech.startDictation(allowServer)
        box.forceActiveFocus()
    }
    function stopDictation() {
        if (!_dictating) return
        speech.stopDictation()
        // Stopped while it still asked for leave: nothing more comes.
        if (speech.dictationState === "idle") _dictating = false
    }
    function _quiet() {
        _printEnd()
        if (handsFree) appRoot.handsFreeView = null
        if (_dictating) {
            _dictating = false
            _sendWhenHeard = false
            speech.cancelDictation()
        }
        if (_speechPrefix !== "") speech.stop(_speechPrefix)
    }
    function _heard(text) {
        var words = String(text).trim()
        // The same again is no more said: the pause that sends goes on.
        if (handsFree && (words === "" || words === _heardNow || _micPause !== "")) return
        _heardNow = words
        var before = _heardBefore, after = _heardAfter
        if (words !== "" && before !== "" && !/\s$/.test(before)) words = " " + words
        if (words !== "" && after !== "" && !/^\s/.test(after)) words += " "
        _hearing = true
        box.text = before + words + after
        _hearing = false
        box.cursorPosition = before.length + words.length
        if (!handsFree) return
        _failedOnce = false
        _saying = true
        holdTimer.stop()
        saidTimer.restart()
    }
    Connections {
        target: speech
        function onDictationPartial(text) { if (view._dictating) view._heard(text) }
        function onDictationFinal(text) {
            if (!view._dictating) return
            view._dictating = false
            if (text !== "") view._heard(text)
            if (view.handsFree) {
                view._listenAgain()
            } else if (view._sendWhenHeard) {
                view._sendWhenHeard = false
                view.send()
            }
        }
        function onDictationError(code, message) {
            if (!view._dictating) return
            view._dictating = false
            view._sendWhenHeard = false
            var handsFree = view.handsFree
            if (handsFree) {
                if (view._goesOnAfter(code)) return
                appRoot.handsFreeView = null
            }
            view.speechNotice = { code: code, message: message, handsFree: handsFree }
        }
    }
    // What a notice offers: the person's yes to Apple's recognition, or the
    // Privacy & Security list where the microphone or speech recognition is
    // allowed.
    function _noticeAction(code) {
        if (code === "onDeviceUnavailable") return qsTr("Send to Apple")
        if (/^microphone|^recognition/.test(code)) return qsTr("Open System Settings")
        return ""
    }
    function _noticeChosen() {
        var code = speechNotice ? speechNotice.code : ""
        var handsFree = !!speechNotice && speechNotice.handsFree === true
        speechNotice = null
        if (code === "onDeviceUnavailable" && handsFree) startHandsFree(true)
        else if (code === "onDeviceUnavailable") _startDictation(true)
        else if (/^microphone/.test(code)) speech.openPrivacySettings("microphone")
        else if (/^recognition/.test(code)) speech.openPrivacySettings("speechRecognition")
    }

    // Hands-free (the microphone button held, or its menu): dictation that
    // goes on until it is stopped. What is said goes in at the end of the
    // box, which takes typing too, and is sent once the person has said
    // nothing more for two seconds; then the microphone listens for the next
    // prompt, in a recognition of its own, so that nothing of the last one
    // comes again. One for the app (main.qml's handsFreeView): turned on in
    // another pane, or another pane's dictation started, it ends here. It
    // goes on while another tab, pane or app is in front, as dictation does;
    // it ends with the view (_quiet).

    /// Whether it is on here, its microphone open or not (_micPause).
    readonly property bool handsFree: appRoot.handsFreeView === view
    /// Why its microphone is closed: "question" while one of the tool's
    /// waits, which what is said must not answer; "reading" while a reply is
    /// read aloud, which it would write down; "" for no reason. One that comes
    /// in the middle of what is said is read once that is sent, the service
    /// holding it while the microphone is open.
    readonly property string _micPause: !handsFree ? "" : _asking ? "question" : speech.speaking && !_saying ? "reading" : ""
    // Words were said that are still in the box, to be sent once the person
    // stops talking: not once the box is changed by hand (_boxEdited).
    property bool _saying: false
    // What this recognition heard so far.
    property string _heardNow: ""
    // The box's text is being set to what is heard.
    property bool _hearing: false
    // When this recognition started, ms since the epoch.
    property real _listenedFrom: 0
    // A recognition failed, and none heard anything since.
    property bool _failedOnce: false
    property bool _allowsServer: false

    function toggleHandsFree() {
        if (handsFree) stopHandsFree()
        else startHandsFree(false)
    }
    // `allowServer` as _startDictation() takes it, until it is turned off.
    // What plain dictation heard here so far stays in the box.
    function startHandsFree(allowServer) {
        if (handsFree || locked || !_dictating && !_micFree) return
        if (_dictating) {
            _dictating = false
            _sendWhenHeard = false
            speech.cancelDictation()
        }
        // The other one's end before this one's start.
        appRoot.handsFreeView = null
        speechNotice = null
        _allowsServer = allowServer
        _failedOnce = false
        appRoot.handsFreeView = view
        box.forceActiveFocus()
    }
    /// As plain dictation is stopped: the last words still come, into the box.
    function stopHandsFree() {
        if (!handsFree) return
        if (_dictating) speech.stopDictation()
        appRoot.handsFreeView = null
    }
    onHandsFreeChanged: {
        if (handsFree) {
            _listenIn(0)
            return
        }
        listenTimer.stop()
        saidTimer.stop()
        holdTimer.stop()
        _saying = false
        if (speech.dictationState !== "finishing") _dropHeard()
    }
    on_MicPauseChanged: {
        if (_micPause !== "") {
            // Once this change is done, nothing being taken meanwhile
            // (_heard): as the microphone closes, the service begins the
            // reading it held, which _micPause goes by.
            Qt.callLater(function() { if (view && view._micPause !== "") view._dropHeard() })
            saidTimer.stop()
            holdTimer.stop()
        } else if (handsFree) {
            // Not onto the end of what was read aloud.
            _listenIn(500)
            if (_saying) saidTimer.restart()
        }
    }
    // The recognition ends here, whatever it would still say: its words so
    // far stay in the box.
    function _dropHeard() {
        _heardNow = ""
        if (!_dictating) return
        _dictating = false
        speech.cancelDictation()
    }
    function _listenIn(ms) {
        listenTimer.interval = ms
        listenTimer.restart()
    }
    // After one that ended by itself (silence, the recognizer's own time
    // limit): never two in a second.
    function _listenAgain() {
        _heardNow = ""
        _listenIn(Math.max(50, _listenedFrom + 1000 - Date.now()))
    }
    // By a timer always: the service says a state has changed before it is
    // done with the change (SpeechService::endDictation).
    Timer {
        id: listenTimer
        onTriggered: {
            if (!view.handsFree || view._dictating || view._micPause !== "") return
            // An input method composing would lose it to what is heard.
            if (box.inputMethodComposing || speech.dictationState !== "idle") {
                view._listenIn(500)
                return
            }
            view._heardNow = ""
            view._heardBefore = box.text
            view._heardAfter = ""
            view._listenedFrom = Date.now()
            view._dictating = true
            speech.startDictation(view._allowsServer)
        }
    }
    // Whether hands-free goes on after `code`: the recognizer failing after a
    // while is its time limit or a connection that ended, told apart by no
    // code of its own; sooner, it is tried once more, a second later. What
    // keeps the microphone from opening at all ends it.
    function _goesOnAfter(code) {
        if (code !== "failed") return false
        var soon = Date.now() - _listenedFrom < 10000
        if (soon && _failedOnce) return false
        _failedOnce = soon
        _listenAgain()
        return true
    }
    // Nothing said for a while: a new recognition, before the minute after
    // which Apple's servers end one, and on the microphone in use by now, as
    // the audio stops, with no word of it, once another is connected.
    property int _listensFor: 55000
    Timer {
        interval: view._listensFor
        running: view.handsFree && view._dictating && speech.listening && view._heardNow === ""
        onTriggered: {
            view._dropHeard()
            view._listenIn(50)
        }
    }
    // Changed by hand, or emptied as it was sent: what is in the box goes by
    // itself only once more is said. What this recognition heard is in it as
    // it was before the change: the next one starts from the box as it is,
    // once the typing rests.
    function _boxEdited() {
        if (_hearing || !handsFree) return
        _saying = false
        saidTimer.stop()
        holdTimer.stop()
        if (_dictating && (_heardNow !== "" || box.inputMethodComposing)) {
            _dropHeard()
            _listenIn(box.text === "" ? 50 : 500)
        } else if (_dictating) {
            _heardBefore = box.text
        } else if (listenTimer.running) {
            listenTimer.restart()
        }
    }
    // Two seconds with nothing more heard: the person has stopped talking.
    Timer {
        id: saidTimer
        interval: 2000
        onTriggered: view._sendSaid()
    }
    // What was said can't go yet: again in a moment.
    Timer {
        id: holdTimer
        interval: 250
        onTriggered: view._sendSaid()
    }
    // What was said, sent as Send does; but for a question, which it would
    // answer (_writingIn), and not into a prompt still going or a /compact:
    // kept in the box until then, more said meanwhile added to it.
    function _sendSaid() {
        if (!handsFree || !_saying || _readAsking() || box.text.trim() === "" || !terminal) return
        if (terminal.sendingParts || _compacting || answering || box.inputMethodComposing
                || Date.now() < Math.max(_sentAt, terminal.promptSentAt) + terminal.keysDelay) {
            if (_heardNow !== "") {
                _dropHeard()
                _listenIn(50)
            }
            holdTimer.restart()
            return
        }
        send()
    }

    // Reading aloud (TerminalContainer.repliesAloud): each reply come while
    // the view shows, queued in the `speech` service by its place in the
    // transcript (_speechIdOf), after what the pane's or another's reads.
    // Never one the view had as it opened. What of the pane's is read or
    // waits stops as the view goes out of sight (_quiet) or the switch is
    // turned off.
    property string _speechPrefix: ""
    // Where the newest reply read is in the transcript, -1 before the first.
    property real _lastReplyAt: -1
    // Closed by ";": speech.stop() takes a prefix, and the reply at 101 of a
    // turn would otherwise stop the one at 1015 with it.
    function _speechIdOf(at, replyAt) { return _speechPrefix + at + ":" + replyAt + ";" }
    function toggleAloud() { if (terminal) terminal.repliesAloud = !terminal.repliesAloud }

    // ---- a card's menu, and pins

    /// A card's name among the pane's pins (TerminalContainer.repliesPins):
    /// the session's and the card's place in its transcript, which name it in
    /// every read; "" for a prompt sent whose turn is not read yet.
    function pinKeyOf(at, replyAt) {
        return _session === "" || at < 0 ? "" : _session + " " + at + " " + replyAt
    }
    // The pane's pins by key, for each card's mark.
    readonly property var _pinned: {
        var keys = ({})
        var pins = terminal ? terminal.repliesPins : []
        for (var i = 0; i < pins.length; i++) keys[pins[i].key] = true
        return keys
    }
    /// The system's translation popover (TranslationPopover), a property so
    /// that another can stand in for it.
    property QtObject translator: typeof translationPopover !== "undefined" ? translationPopover : null

    /// What a card's menu, or its tools, act on: what is selected in its
    /// text, else all of it (`text`); its pin (`pin`), null for a card with
    /// no place in the transcript to pin it by; and the card (`key`, its
    /// selectKey).
    function _cardTarget(bubble) {
        var picked = bubble.selectedText
        return { text: picked !== "" ? picked : bubble.text, key: bubble.selectKey,
                 pin: bubble.pinKey === "" ? null
                      : { key: bubble.pinKey, label: bubble.label, mine: bubble.mine, text: bubble.text, when: 0 } }
    }
    /// The card menu of `bubble`, at (x, y) of the view: over a diagram or a
    /// table drawn in it, Copy Image, and Copy Code or the table's text for
    /// other apps, of that one; over what is
    /// clickable in its text with nothing selected in it, the terminal's
    /// items for a file, a folder or a link (FullContextMenu); Copy and
    /// Translate, of what is selected in the card, else of all of it; Pin or
    /// Unpin, for a card with a place in the transcript. Its items are made
    /// for each opening: a native menu shows every item it has, hidden or
    /// not. Over a diagram or a table, Copy, Translate and Pin say what they
    /// are of, and `partOnly` (a press held on its Copy) has its items alone.
    function openCardMenu(bubble, x, y, partOnly) {
        var target = _cardTarget(bubble)
        cardMenu.text = target.text
        cardMenu.x0 = x
        cardMenu.y0 = y
        cardMenu.pin = target.pin
        cardMenu.key = target.key
        cardMenu.part = _partAt(bubble, x, y)
        cardMenu.target = bubble.selectedText === "" ? _menuTargetAt(bubble, x, y) : null
        cardMenu.optionHeld = view.keyboard.isOptionPressed()
        while (cardMenu.count > 0) cardMenu.takeItem(0).destroy()
        if (cardMenu.part) {
            cardMenu.addItem(cardMenuItem.createObject(null, { choice: "copyimage", text: qsTr("Copy Image") }))
            if (cardMenu.part.table) {
                cardMenu.addItem(cardMenuItem.createObject(null, { choice: "copylist", text: qsTr("Copy Text") }))
                cardMenu.addItem(cardMenuItem.createObject(null, { choice: "copytable", text: qsTr("Copy for Confluence") }))
            } else {
                cardMenu.addItem(cardMenuItem.createObject(null, { choice: "copycode", text: qsTr("Copy Code") }))
            }
            if (partOnly) {
                _popUp(cardMenu, x, y)
                return
            }
            cardMenu.addItem(cardMenuSeparator.createObject(null))
        }
        var place = cardMenu.target
        if (place) {
            var file = place.kind === "file", folder = place.kind === "folder"
            var add = function(choice, text, enabled) {
                cardMenu.addItem(cardMenuItem.createObject(null, { choice: choice, text: text, enabled: enabled }))
            }
            add("openfile", qsTr("Open File"), file)
            add("openfilesplit", Qt.binding(function() { return cardMenu.optionHeld ? qsTr("Open File in New Pane Right") : qsTr("Open File in New Pane") }), file)
            add("openfolder", qsTr("Open Folder"), folder)
            add("openfoldersplit", Qt.binding(function() { return cardMenu.optionHeld ? qsTr("Open Folder in New Pane Right") : qsTr("Open Folder in New Pane") }), folder)
            add("finder", qsTr("Show in Finder"), file || folder)
            add("openlink", qsTr("Open Link"), place.kind === "link" && /^(https?|mailto):/i.test(place.url))
            cardMenu.addItem(cardMenuSeparator.createObject(null))
        }
        var over = !!cardMenu.part, picked = bubble.selectedText !== ""
        cardMenu.addItem(cardMenuItem.createObject(null, { choice: "copy", text: !over ? qsTr("Copy")
                                                           : picked ? qsTr("Copy Selection") : qsTr("Copy Message") }))
        if (translator && translator.available)
            cardMenu.addItem(cardMenuItem.createObject(null, { choice: "translate", text: !over ? qsTr("Translate")
                                                               : picked ? qsTr("Translate Selection") : qsTr("Translate Message") }))
        if (bubble.queued && _sendNowKeys !== "" && !_compacting) {
            cardMenu.addItem(cardMenuSeparator.createObject(null))
            cardMenu.addItem(cardMenuItem.createObject(null, { choice: "sendnow", text: qsTr("Send Now") }))
        }
        if (cardMenu.pin) {
            cardMenu.addItem(cardMenuSeparator.createObject(null))
            var pinned = terminal.isReplyPinned(cardMenu.pin.key)
            cardMenu.addItem(cardMenuItem.createObject(null, { choice: pinned ? "unpin" : "pin",
                                                               text: over ? (pinned ? qsTr("Unpin Message") : qsTr("Pin Message"))
                                                                          : pinned ? qsTr("Unpin") : qsTr("Pin") }))
        }
        _popUp(cardMenu, x, y)
    }
    /// The diagram or table of `bubble` (a ColorPart) at (x, y) of the view,
    /// with its picture shown; null for none.
    function _partAt(bubble, x, y) {
        function under(item) {
            if (!item.visible) return null
            if (item.colorChosen !== undefined) {
                var p = item.mapFromItem(view, x, y)
                return item.pictured && p.x >= 0 && p.y >= 0 && p.x < item.width && p.y < item.height ? item : null
            }
            for (var i = 0; i < item.children.length; i++) {
                var found = under(item.children[i])
                if (found) return found
            }
            return null
        }
        return under(bubble)
    }
    /// What is clickable in the text of `bubble` at (x, y) of the view, as
    /// a click there finds it (_targetAt); null for none.
    function _menuTargetAt(bubble, x, y) {
        function under(item) {
            if (!item.visible) return null
            var p = item.mapFromItem(view, x, y)
            if (p.x < 0 || p.y < 0 || p.x >= item.width || p.y >= item.height) return null
            if (item.linkAt !== undefined && item.positionAt !== undefined) return _targetAt(item, p.x, p.y)
            for (var i = item.children.length - 1; i >= 0; i--) {
                var found = under(item.children[i])
                if (found) return found
            }
            return null
        }
        return under(bubble)
    }
    /// Opens `menu`, one of the view's own, at (x, y) of the view, with none
    /// of what AppKit adds to a context menu (WindowChrome::plainMenus):
    /// AutoFill (Contact…, Passwords…, Credit Card…) and Services.
    function _popUp(menu, x, y) {
        windowChrome.plainMenus(true)
        menu.popup(view, x, y)
        windowChrome.plainMenus(false)
    }
    /// Has `area`, whose press just opened a native menu, let go of that
    /// press. The menu takes the button's release while it shows, and the
    /// window never gets it (QCocoaMenu::showPopup resets the view's buttons
    /// instead), so the area would stay pressed: it refuses a press of a
    /// button it holds already, and the next right click would fall through
    /// to the terminal under the view and open the terminal's menu. A pressed
    /// MouseArea that is hidden lets go (its itemChange ungrabs), and is shown
    /// again at once.
    function _letGo(area) {
        area.visible = false
        area.visible = true
    }
    function _cardChosen(choice) {
        cardAction(choice, { text: cardMenu.text, pin: cardMenu.pin, key: cardMenu.key, part: cardMenu.part,
                             place: cardMenu.target, across: cardMenu.optionHeld }, cardMenu.x0, cardMenu.y0)
    }
    /// `choice` of a card's menu or tools done to `target` (_cardTarget):
    /// Translate's popover pointing at (x, y) of the view; Copy Image, Copy
    /// Code and a table's text to its `part` (a ColorPart); the items for a
    /// file, a folder or a link to what is clickable under the menu
    /// (`place`), a new pane to the right with `across` (Option held), as
    /// the terminal's menu does them.
    function cardAction(choice, target, x, y) {
        if (choice === "copyimage" && target.part) {
            target.part.copyImage()
        } else if (choice === "copycode" && target.part) {
            target.part.copyCode()
        } else if (choice === "copylist" && target.part) {
            target.part.copyList()
        } else if (choice === "copytable" && target.part) {
            target.part.copyTable()
        } else if (choice === "copy") {
            fileIO.setClipboardText(target.text)
            _copiedFrom(target.key)
        } else if (choice === "translate") {
            // Once a menu has closed.
            var translator = view.translator
            if (view.screened) {
                // Where the point is seen, not where the pointer has the view.
                var seen = view.frameHolder.mapFromItem(null, view.pointer.inWindow(view, x, y))
                Qt.callLater(function() { translator.show(target.text, view.frameHolder, seen.x, seen.y) })
                return
            }
            Qt.callLater(function() { translator.show(target.text, view, x, y) })
        } else if (choice === "pin" && target.pin) {
            target.pin.when = Date.now()
            terminal.pinReply(target.pin)
        } else if (choice === "unpin" && target.pin) {
            terminal.unpinReply(target.pin.key)
        } else if (choice === "sendnow") {
            view.sendNow()
        } else if (target.place) {
            var place = target.place, orientation = target.across ? Qt.Horizontal : Qt.Vertical
            if (choice === "openfile" || choice === "openfolder") _openTarget(place, true)
            else if (choice === "openlink") _openTarget(place, false)
            else if (choice === "openfilesplit") opener.fileInSplit(place.path, place.line, orientation)
            else if (choice === "openfoldersplit") opener.folderInSplit(place.path, orientation)
            else if (choice === "finder") opener.showInFinder(place.path)
        }
    }
    /// `code`, a code block's without its fences (CodePart) or a table's as a
    /// list (TablePart), in `bubble`, to the clipboard: the card selected, as
    /// a click anywhere on it selects it, and the part's Copy saying so (`key`).
    function copyCode(bubble, code, key) {
        selectCard(bubble)
        fileIO.setClipboardText(code)
        _copiedFrom(key, bubble.selectKey)
    }
    /// The picture of a diagram in `bubble` (DiagramPart), at `picture` (its
    /// address), to the clipboard as it is shown: the card selected, and the
    /// diagram's Copy saying so (`key`).
    /// `inColor`: shown in color in a pane of one phosphor (Color).
    function copyImage(bubble, picture, key, inColor) {
        selectCard(bubble)
        if (diagrams.copyPicture(picture, _copyLook(inColor))) _copiedFrom(key, bubble.selectKey)
    }
    /// A picture of `item`, a table's grid in `bubble` (TablePart), the same,
    /// once it is drawn, as sharp as the screen, no side longer than can be.
    function copyGrab(bubble, item, key, inColor) {
        selectCard(bubble)
        var width = item.width, card = bubble.selectKey, scale = Math.min(1, 7000 / Math.max(width, item.height))
        item.grabToImage(function(result) {
            if (diagrams.copyImage(result.image, width, _copyLook(inColor))) _copiedFrom(key, card)
        }, Qt.size(Math.round(width * scale), Math.round(item.height * scale)))
    }
    /// `html`, a table's, with `text` for an app that takes only that.
    function copyHtml(bubble, html, text, key) {
        selectCard(bubble)
        fileIO.setClipboardHtml(html, text)
        _copiedFrom(key, bubble.selectKey)
    }
    // What the terminal's shaders make of a picture's colors: the profile's,
    // but for one shown in color.
    function _copyLook(inColor) { return _tube && !inColor ? { font: _fg, back: _bg, chroma: _profile.chromaColor } : {} }
    /// A reply of the tool's read aloud now, what was read or waited
    /// stopped; while it is read, stopped instead.
    function readAloud(bubble) {
        var id = _speechIdOf(bubble.at, bubble.replyAt)
        if (speech.speakingId === id) speech.stop(id)
        else speech.speak(bubble.text, id, true)
    }

    // A card selected with a click (Bubble's TapHandler), a reply of the
    // tool's or a prompt of the person's, by its place in the transcript
    // (cardKeyOf), or, a prompt sent whose turn is not read yet, by when it
    // was sent (_sentKeyOf); "" for none. Its edge lit, its tools beside it
    // (Bubble's cardTools). One at a time: a click on another card moves it;
    // one anywhere else, and Escape, let it go, as a new session does.
    property string selectedCard: ""
    function cardKeyOf(at, replyAt) { return at + ":" + replyAt }
    function _sentKeyOf(since) { return "sent:" + since }
    /// `bubble` selected, and its pane the one with the keyboard: a click
    /// beside its text gives the text none. null lets the one selected go.
    function selectCard(bubble) {
        selectedCard = bubble ? bubble.selectKey : ""
        if (bubble) takeKeyboard()
    }
    // The card selected, copied a moment ago, with its Copy, ⌘C, its menu
    // or from its text: its Copy a checkmark in the accent that says
    // "Copied" (Bubble's copyTool), then Copy again, the one fading out and
    // the other in, at once with Reduce Motion; "" for none. A code block,
    // a diagram or a table in it copied with its own Copy, the same on that
    // one, by its copyKey (CodePart, ColorPart). Another selected, or none,
    // ends it.
    property string copiedCard: ""
    // The card whose Copy fades, and how much of it shows.
    property string _copyFading: ""
    property real _copyShown: 1
    /// Copied, by `key`: a card's selectKey, or the copyKey of a part in it
    /// (CodePart, ColorPart), whose card is `card`.
    function _copiedFrom(key, card) {
        if (key === "" || (card === undefined ? key : card) !== selectedCard) return
        _copiedEnd()
        copiedCard = key
        copiedTimer.restart()
    }
    function _copiedEnd() {
        copiedTimer.stop()
        copyFade.stop()
        _copyShown = 1
        _copyFading = ""
        copiedCard = ""
    }
    Timer {
        id: copiedTimer
        interval: 1500
        onTriggered: {
            if (!view._moves()) {
                view.copiedCard = ""
                return
            }
            view._copyFading = view.copiedCard
            copyFade.start()
        }
    }
    SequentialAnimation {
        id: copyFade
        NumberAnimation { target: view; property: "_copyShown"; to: 0; duration: 150; easing.type: Easing.InQuad }
        ScriptAction { script: view.copiedCard = "" }
        NumberAnimation { target: view; property: "_copyShown"; to: 1; duration: 150; easing.type: Easing.OutQuad }
        ScriptAction { script: view._copyFading = "" }
    }
    onSelectedCardChanged: _copiedEnd()
    // Escape that nothing nearer took (the prompt box's and the caption's own
    // uses of it come first), in the box's order: dictation closed, the
    // notice over the box let go, a card selected let go and the keyboard
    // back to the box; else the tool's turn stopped. What is typed in the box
    // goes before that (its own Keys.onPressed).
    Keys.onEscapePressed: function(event) {
        if (_micOn) {
            closeMicrophone()
        } else if (speechNotice) {
            speechNotice = null
        } else if (selectedCard !== "") {
            selectCard(null)
            box.forceActiveFocus()
        } else if (_escapeStops && !(event.modifiers & ~Qt.KeypadModifier)) {
            interrupt()
        } else {
            event.accepted = false
        }
    }
    /// The card (Bubble) `item` is in, its text or one of its tools; null for
    /// none.
    function _bubbleOf(item) {
        for (var i = item; i && i !== view; i = i.parent)
            if (i.pinKey !== undefined && i.selected !== undefined) return i
        return null
    }
    // The keyboard to the box, for what is typed or pasted where the view
    // has it but the box does not; the card selected let go, as a click in
    // the box lets it go. Not while the box takes nothing (locked, or the
    // microphone open).
    function _keyboardToBox() {
        if (box.readOnly) return false
        box.forceActiveFocus()
        selectCard(null)
        return true
    }
    /// Whether `event` types, or pastes with ⌃V as the box does, where the
    /// view has the keyboard but the box does not: text with no ⌘ or ⌃, a
    /// dead key's (no text, its accent waiting for the next key), but no
    /// Tab, Return, Escape, Backspace, arrow, Page or function key; Space
    /// only from a card's text, a table's cell or a code block's text, a
    /// tool pressing on it.
    function _typesIntoBox(event) {
        if (box.activeFocus || box.readOnly) return false
        if (event.key === Qt.Key_V && (event.modifiers & (Qt.ControlModifier | Qt.MetaModifier | Qt.AltModifier
                                                          | Qt.ShiftModifier)) === Qt.ControlModifier)
            return true
        if (event.modifiers & (Qt.ControlModifier | Qt.MetaModifier)) return false
        if (event.text === "") return event.key > Qt.Key_Space && event.key < 0x01000000
        // The Mac's keys that type nothing have their own code points.
        var c = event.text.charCodeAt(0)
        if (c < 0x20 || c === 0x7f || (c >= 0xf700 && c <= 0xf8ff)) return false
        var item = view.Window.activeFocusItem
        return c !== 0x20 || (!!item && (item.objectName === "repliesBody" || item.objectName === "repliesCell"
                                         || item.objectName === "repliesCodeText"))
    }
    // The macOS key path asks the item with the keyboard whether a key is a
    // shortcut, then, once it says no, who has the keyboard now, before the
    // input method sees the key: moved to the box here, the key goes on to
    // it as if it had had the keyboard all along, a dead key's or an input
    // method's composing in the box, at its caret, and the keys after it
    // straight there. Taken from the shortcuts' reach as the box itself
    // takes its keys (QInputControl::isCommonTextEditShortcut): with no more
    // than Shift held.
    Keys.onShortcutOverride: function(event) {
        if (!_typesIntoBox(event) || !_keyboardToBox()) return
        event.accepted = !(event.modifiers & ~(Qt.ShiftModifier | Qt.KeypadModifier))
    }
    // The macOS menu, as the Dashboard's and the menu bar's are.
    readonly property alias cardMenu: cardMenu
    readonly property alias linkTip: linkTip
    Menu {
        id: cardMenu
        objectName: "repliesCardMenu"
        popupType: Popup.Native
        property string text: ""
        property real x0: 0
        property real y0: 0
        property var pin: null
        property string key: ""
        // The diagram or table under the click, for its own items (_partAt).
        property Item part: null
        // What is clickable under the click (_menuTargetAt), and whether
        // Option is held, for its items' new pane to the right.
        property var target: null
        property bool optionHeld: false
    }
    Timer {
        interval: Utils.modifierPollInterval
        repeat: true
        running: cardMenu.visible
        onTriggered: cardMenu.optionHeld = view.keyboard.isOptionPressed()
    }
    Component {
        id: cardMenuItem
        MenuItem {
            property string choice
            onTriggered: view._cardChosen(choice)
        }
    }
    Component {
        id: cardMenuSeparator
        MenuSeparator { }
    }
    // A right click where nothing else takes it, between the cards or round
    // them, or a Control-click there: the view's look (Pane > Chat View
    // Look), the pane's profile (Window > Profiles) and its text size (View >
    // Zoom In, Zoom Out and Actual Text Size), the window's own actions,
    // their keys and the look in use ticked as the menu bar has them. Those
    // act on the focused pane, as the menu bar's do: the press has given this
    // view's box the keyboard, which focuses its pane (activated).
    Menu {
        id: viewMenu
        objectName: "repliesViewMenu"
        popupType: Popup.Native
        onAboutToShow: viewProfilesMenu.refresh()
        Menu {
            id: viewLookMenu
            objectName: "repliesLookMenu"
            title: qsTr("Chat View Look")
            Instantiator {
                model: repliesLookActions || []
                delegate: MenuItem { action: modelData }
                onObjectAdded: function(index, object) { viewLookMenu.insertItem(index, object) }
                onObjectRemoved: function(index, object) { viewLookMenu.removeItem(object) }
            }
            MenuSeparator { }
            MenuItem { action: repliesEffectsAction }
        }
        Menus.ProfilesMenu {
            id: viewProfilesMenu
            objectName: "repliesProfilesMenu"
            // The focused pane, but in the Dashboard's window.
            leaf: view.terminal && view.terminal.chatHost ? view.pane : null
            profile: view._profile
            nativeNames: true
        }
        MenuItem {
            action: orchestratorAction
            visible: orchestratorAction.enabled
            height: visible ? implicitHeight : 0
        }
        Menus.OrchestratorRulesMenu { host: viewMenu }
        MenuSeparator { }
        MenuItem { action: zoomIn }
        MenuItem { action: zoomOut }
        MenuItem { action: actualPageSizeAction }
    }

    // The microphone button's (openMicMenu).
    Menu {
        id: micMenu
        objectName: "repliesMicMenu"
        popupType: Popup.Native
        MenuItem {
            text: qsTr("Hands-Free")
            checkable: true
            checked: view.handsFree
            // As the window's paneHeaderAction: a choice flips `checked`,
            // which is bound again.
            onTriggered: {
                view.toggleHandsFree()
                checked = Qt.binding(function() { return view.handsFree })
            }
        }
    }
    /// Under the button, clear of the pointer that holds it.
    function openMicMenu() {
        var p = micButton.mapToItem(view, 0, micButton.height + 4)
        _popUp(micMenu, p.x, p.y)
    }

    /// The pinned card the pane asks for (TerminalContainer.repliesSeek)
    /// brought into sight, its edge lit a moment, once the view has read its
    /// turns; one it does not have, its turn no longer read, is let go.
    function seekPinned() {
        var key = terminal ? terminal.repliesSeek : ""
        if (key === "" || !_loaded) return
        terminal.repliesSeek = ""
        for (var i = 0; i < turns.count; i++) {
            var row = turns.get(i)
            if (pinKeyOf(row.at, row.replyAt) !== key) continue
            feedColumn.forceLayout()
            var item = feedRepeater.itemAt(i)
            if (!item) return
            scrollAnimation.stop()
            _setY(Math.max(0, Math.min(flick.contentHeight - flick.height, feedColumn.y + item.y - 10)))
            following = _atEnd()
            item.bubble.flashEdge()
            return
        }
    }

    // ---- what is drawn

    readonly property bool paused: _asking
    // While the tool works on a turn, or a prompt sent waits for its turn.
    readonly property bool nowShown: !!terminal && terminal.aiRunning
                                     && (paused || (_works && !_onlyBackground) || _onItsWay)
    // Whether Now's line may be in sight: a second after a prompt sent from
    // here brought it (nowHold), so that the prompt lands first; at once when
    // anything else did. Its clock starts as it shows, from 0.
    property bool _nowDue: false
    Timer {
        id: nowHold
        onTriggered: {
            view._startClock(-1)
            view._nowDue = true
        }
    }
    // The tool only waits for agents of its own in the background: its turn
    // has ended in the transcript, nothing has woken it since, and the
    // caption under the box shows them. Its title still says it works
    // (AiCatalog's turnsForAgents), which is all _works is then. Their end
    // wakes it, a turn that shows Now again, as does a prompt.
    readonly property bool _onlyBackground: AiCatalog.turnsForAgents(tool) && _turnRests && ToolFooter.agentsWork(footer)
    // In Now's place while only those work, or shells of its own: what its
    // turn ended with, as it says over its prompt, "Waiting for 1 background
    // agent", "1 shell still running" and what that does; calm, with no
    // spinner or clock, as it works on no turn. None while that line is not
    // the last over its prompt.
    LeftRunning {
        id: leftRunning
        tool: view.tool
        session: view.terminal ? view.terminal.aiSessionId : ""
        footer: view.footer
        shown: view.waitingShown
    }
    readonly property string _waitingWords: leftRunning.words
    readonly property bool waitingShown: !!terminal && terminal.aiRunning && _turnRests && !nowShown && ToolFooter.restWords(footer) !== ""
    readonly property string _nowWords: !terminal ? ""
                                        : _compactFrom > 0 ? terminal.nowWords.compacting
                                        : _nowIsOurs ? terminal.nowWords.thinking : _note
    // Another of the profile's each time Now has none of the tool's.
    function _pickThinking() { if (terminal) terminal.nowWords.pickNext(view) }
    on_NowIsOursChanged: if (_nowIsOurs) _pickThinking()
    // A prompt sent while the tool works leaves its note there.
    readonly property bool _nowIsOurs: _compactFrom > 0 || _note === "" || _onItsWay && !_works

    // How long the tool has worked since it last replied, or started, on
    // Now's line (nowLine.elapsed): `_nowElapsed` ms from `_nowFrom`, as of
    // the clock's last tick, set at once so that no reading in between is
    // told. It starts as Now shows and again as a reply is read or the tool
    // goes on after a question; a view opened while the tool works, which
    // has not seen it start, counts from the time its transcript gives the
    // last turn, its last reply, or what woke the tool after it ended
    // (_workingSince); or, opened again in place of a view whose clock ran,
    // with that one's (_clockOnOpen).
    property real _nowFrom: 0
    property real _nowElapsed: 0
    // Whether the view has seen the tool at rest, and so sees it start.
    property bool _seenIdle: false
    onNowShownChanged: {
        if (nowShown && _nowIsOurs) _pickThinking()
        nowHold.interval = Math.max(0, prompts.lastSentAt() + 1000 - Date.now())
        _nowDue = nowShown && nowHold.interval === 0
        if (nowShown && !_nowDue) nowHold.restart()
        else nowHold.stop()
        if (!nowShown) {
            _seenIdle = true
            _readFooterNow()
        } else _startClock(_compactFrom > 0 ? _compactFrom : _seenIdle || _onItsWay ? -1 : _workingSince())
    }
    onPausedChanged: if (!paused && nowShown) _startClock(-1)
    // From `from`, ms since the epoch, or from now for none or one to come.
    function _startClock(from) {
        var now = Date.now()
        _nowFrom = from > 0 && from <= now ? from : now
        _nowElapsed = now - _nowFrom
        // Its ticks on the clock's whole seconds (nowClock), the first one
        // the rest of the second it starts in.
        nowClock.interval = 1000 - _nowElapsed % 1000
        if (nowClock.running) nowClock.restart()
    }
    // When the tool started on the last turn, last replied in it, or was
    // woken after it ended, as the transcript has it, while it works on that
    // turn; -1 when the turn has ended and nothing woke the tool since (what
    // it works on is not in the transcript), or the transcript gives no time.
    function _workingSince() {
        var at = _lastTurnAt(), since = -1
        for (var i = turns.count - 1; i >= 0 && at >= 0; i--) {
            var row = turns.get(i)
            if (row.command || (row.note && row.replyAt >= 0)) continue
            if (row.at < at) break
            if (row.replyAt < 0 && row.ended && _wokenWhen < 0) return -1
            since = Math.max(since, row.when)
        }
        return Math.max(since, _wokenWhen)
    }
    // The clock, kept by the pane for a view made again in this one's place,
    // while it runs (TerminalContainer.repliesClock).
    function _keepClock() {
        if (terminal)
            terminal.repliesClock = nowShown && !paused
                ? { session: _session, turnAt: _lastTurnAt(), replyAt: _lastReplyAt, wokenWhen: _wokenWhen, from: _nowFrom }
                : null
    }
    // Where a view opened as the tool works counts from, once it has read the
    // transcript: the clock the pane kept while the tool works on what that
    // counted, the same turn, last reply and wake, which a view that read
    // them later than the transcript's times would otherwise tell apart, by
    // up to a reading; else the transcript's (_workingSince). A /compact on
    // its way counts from its start (_compactFrom).
    function _clockOnOpen() {
        if (_compactFrom > 0) return _compactFrom
        var kept = terminal ? terminal.repliesClock : null
        if (kept && kept.session === _session && kept.turnAt === _lastTurnAt() && kept.replyAt === _lastReplyAt
                && kept.wokenWhen === _wokenWhen)
            return kept.from
        return _workingSince()
    }
    // "12s", "1m 05s", "1h 02m". A tick may come a little early: 100 ms
    // short of a second counts it.
    function _elapsedOf(ms) {
        var s = Math.floor((ms + 100) / 1000)
        if (s < 60) return qsTr("%1s").arg(s)
        var m = Math.floor(s / 60), h = Math.floor(m / 60)
        function two(n) { return (n < 10 ? "0" : "") + n }
        if (h === 0) return qsTr("%1m %2s").arg(m).arg(two(s % 60))
        return qsTr("%1h %2m").arg(h).arg(two(m % 60))
    }
    // The same to VoiceOver by the minute, so that it is not told every
    // second.
    function _spokenElapsed(ms) {
        var m = Math.floor((ms + 100) / 60000), h = Math.floor(m / 60)
        if (m === 0) return qsTr("for less than a minute")
        var minutes = m % 60 === 1 ? qsTr("1 minute") : qsTr("%1 minutes").arg(m % 60)
        if (h === 0) return qsTr("for %1").arg(minutes)
        var hours = h === 1 ? qsTr("1 hour") : qsTr("%1 hours").arg(h)
        return m % 60 === 0 ? qsTr("for %1").arg(hours) : qsTr("for %1 %2").arg(hours).arg(minutes)
    }

    // ---- its colors

    // The pane's profile's, as its terminal is drawn in (TerminalContainer's
    // profileSettings, the pane's own), as they change: what stands on the
    // view, its background brought some way to its text, or past it; text, as
    // it reads on what it stands on, moved toward white or black as little as
    // it takes where the profile's two colors are closer than WCAG's 4.5:1.
    readonly property QtObject _profile: terminal ? terminal.profileSettings : null
    readonly property color _fg: _profile ? _profile.fontColor : "#e6ece8"
    readonly property color _bg: _profile ? _profile.backgroundColor : "#070b08"
    readonly property bool _fgLighter: Utils.luminance(_fg) >= Utils.luminance(_bg)
    readonly property color _white: _tube ? (_fgLighter ? _fg : _bg) : Qt.rgba(1, 1, 1, 1)
    readonly property color _black: _tube ? (_fgLighter ? _bg : _fg) : Qt.rgba(0, 0, 0, 1)
    // The background `t` of the way to the text. Every color here is opaque
    // (Utils.mix mixes their alpha too).
    function _shade(t) { return Utils.mix(_bg, _fg, t) }
    // Drawn through the terminal's shaders (screened), in a profile that
    // does not keep its ANSI colors, the view is drawn as the terminal's
    // picture is, white text on black, which the shaders turn into the
    // profile's two colors, their light by how far it is from the background
    // to the text (terminal_dynamic.frag, convertWithChroma). The colors are
    // worked out below as they are seen, no lighter or darker than the
    // profile's two, and drawn in the gray that gives them.
    readonly property bool _tube: screened && !!_profile && !_profile.preserveAnsiColors
    // The profile's brightness, by which the shaders draw all of it lighter
    // or darker (ShaderTerminal's screen_brightness).
    readonly property real _light: _tube ? Utils.lint(0.5, 1.5, _profile.effectiveBrightness) : 1
    function _drawn(c) {
        if (!_tube) return c
        var r = _fg.r - _bg.r, g = _fg.g - _bg.g, b = _fg.b - _bg.b, whole = r * r + g * g + b * b
        var t = whole > 0 ? ((c.r - _bg.r) * r + (c.g - _bg.g) * g + (c.b - _bg.b) * b) / whole : 0
        // The text's own color as light as can be, as the terminal's is; the
        // rest less what the brightness adds. 0.97 is what the shader's gray
        // of white comes to.
        t = t > 0.999 ? 1 : Utils.clamp(t / (0.97 * _light), 0, 1)
        return Qt.rgba(t, t, t, 1)
    }
    // Bloom adds to a surface the light around each of its points, which is
    // its own (terminal_static.frag), while text, as light as can be, gets no
    // lighter: a surface, or how far one is brought to the text it carries
    // (`_spread` of it), is drawn that much darker, and seen as worked out.
    readonly property real _spread: _tube ? 1 / (1 + _profile.effectiveBloom * 2.5) : 1
    function _surface(c) { return _tube ? Utils.mix(Qt.rgba(0, 0, 0, 1), _drawn(c), _spread) : c }
    // WCAG's least for text, and a little over it, which a color kept in 8
    // bits a channel can lose.
    readonly property real _wcag: 4.5
    readonly property real _legible: 4.6
    // `plain` here and below: for what is not drawn through the shaders in
    // the profile's two colors (_colorLook), so up to white and black.
    function _readable(c, on, plain) {
        var white = plain ? Qt.rgba(1, 1, 1, 1) : _white, black = plain ? Qt.rgba(0, 0, 0, 1) : _black
        if (Utils.contrast(c, on) >= _wcag) return c
        // Toward white for a color lighter than what it is on, toward black
        // for a darker one, so that light text stays light; the other way
        // where that end does not read on it either.
        var lighter = Utils.luminance(c) >= Utils.luminance(on)
        var to = lighter ? white : black, back = lighter ? black : white
        if (Utils.contrast(to, on) < _wcag && Utils.contrast(back, on) > Utils.contrast(to, on)) to = back
        var near = 0, far = 1
        for (var i = 0; i < 12; i++) {
            var t = (near + far) / 2
            if (Utils.contrast(Utils.mix(c, to, t), on) >= _legible) far = t
            else near = t
        }
        return Utils.mix(c, to, far)
    }
    // CIE L*a*b* (D65), where a distance is about how far apart two colors look.
    function _lab(c) {
        var r = Utils.linear(c.r), g = Utils.linear(c.g), b = Utils.linear(c.b)
        function f(t) { return t > 0.008856 ? Math.cbrt(t) : 7.787 * t + 16 / 116 }
        var x = f((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047)
        var y = f(0.2126 * r + 0.7152 * g + 0.0722 * b)
        var z = f((0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883)
        return [116 * y - 16, 500 * (x - y), 200 * (y - z)]
    }
    // The person's cards and the tool's tell apart at a glance on any profile:
    // CIE76 ΔE at least 18, far past the 2 or so an eye just tells, and their
    // lightness alone at least 10, for a gray profile and for an eye that
    // tells no hue.
    readonly property real _apartE: 18
    readonly property real _apartL: 10
    function _apart(a, b) {
        var p = _lab(a), q = _lab(b)
        return Math.hypot(p[0] - q[0], p[1] - q[1], p[2] - q[2]) >= _apartE && Math.abs(p[0] - q[0]) >= _apartL
    }
    // The smallest t from lo to hi where ok(t), which holds from some t on, by
    // halves; -1 where it holds nowhere.
    function _first(ok, lo, hi) {
        if (ok(lo)) return lo
        if (!ok(hi)) return -1
        for (var i = 0; i < 14; i++) {
            var t = (lo + hi) / 2
            if (ok(t)) hi = t
            else lo = t
        }
        return hi
    }
    // [the tool's card, the person's]. The tool's: the background lifted a
    // little, no hue of the text's. The person's: the background brought
    // toward the text, a fifth of the way at least, until it stands apart
    // from the tool's; no further than where the text, moved to its own end,
    // still reads on it (so that light text is not turned dark). Where that
    // is not enough, the profile's two colors being close, the tool's goes
    // back to the background and past it, then the person's past that point.
    // Those of a profile of text `fg` on `bg`.
    function _cardsOf(fg, bg, plain) {
        var white = plain ? Qt.rgba(1, 1, 1, 1) : _white, black = plain ? Qt.rgba(0, 0, 0, 1) : _black
        var tube = _tube && !plain
        var light = Utils.luminance(fg) >= Utils.luminance(bg)
        var toward = light ? white : black, away = light ? black : white
        function mine(s) { return s <= 1 ? Utils.mix(bg, fg, s) : Utils.mix(fg, toward, s - 1) }
        function tool(v) { return v >= 0 ? Utils.mix(bg, toward, v) : Utils.mix(bg, away, -v) }
        var lift = 0.06
        var stop = _first(function(s) { return Utils.contrast(toward, mine(s)) < _legible }, 0, 1)
        // Through the shaders no color is past the profile's two: where those
        // do not read on each other, neither does anything between them.
        if (tube && stop === 0) return [tool(lift), mine(0.2)]
        var most = stop <= 0 ? 1 : Math.max(0, stop - 1 / 16384)
        var s = _first(function(s) { return _apart(mine(s), tool(lift)) }, Math.min(0.2, most), most)
        if (s >= 0) return [tool(lift), mine(s)]
        var w = _first(function(w) { return _apart(mine(most), tool(lift - w)) }, 0, 1 + lift)
        if (w >= 0) return [tool(lift - w), mine(most)]
        // Nor can the two stand further apart there than its text reads: the
        // person's then has its edge in the text's color (_mineEdge).
        if (tube) return [tool(lift), mine(0.2)]
        s = _first(function(s) { return _apart(mine(s), tool(lift)) }, most, 2)
        return [tool(lift), mine(s >= 0 ? s : 2)]
    }
    // The cards of a profile of text `fg` on `bg`, as above, the text on each,
    // and its labels and hints (toolDim, mineDim; _dimColor below).
    function _paletteOf(fg, bg, plain) {
        var cards = _cardsOf(fg, bg, plain), mineText = _readable(fg, cards[1], plain)
        return { toolCard: cards[0], mineCard: cards[1], toolText: _readable(fg, cards[0], plain), mineText: mineText,
                 toolDim: _readable(_readable(Utils.mix(cards[0], fg, 0.6), cards[0], plain), Utils.mix(bg, fg, 0.05), plain),
                 mineDim: _readable(Utils.mix(cards[1], mineText, 0.6), cards[1], plain) }
    }
    readonly property var _palette: _paletteOf(_fg, _bg)
    // What each part is drawn in, in the look picked for the pane (Pane >
    // Chat View Look, TerminalContainer.repliesLookShown), else in Settings >
    // Chat's: CRT Plus's own, the colors of its design whatever the
    // profile; or the profile's, as above, the system's font or the
    // terminal's (its text, below).
    readonly property string look: terminal ? terminal.repliesLookShown : appSettings.repliesLook
    readonly property bool _ownLook: look === "crtPlus"
    readonly property color _viewColor: _ownLook ? "#070b08" : _drawn(_bg)
    readonly property color _toolCard: _ownLook ? "#0d1610" : _surface(_palette.toolCard)
    readonly property color _mineCard: _ownLook ? "#0d1726" : _surface(_palette.mineCard)
    readonly property color _toolEdge: _ownLook ? "#1d3a26" : Utils.mix(_toolCard, _drawn(_fg), 0.2)
    readonly property color _mineEdge: _ownLook ? "#1d3352" : Utils.mix(_mineCard, _drawn(_fg), _tube && !_apart(_palette.toolCard, _palette.mineCard) ? 1 : 0.3)
    readonly property color _toolText: _ownLook ? "#e6ece8" : _drawn(_palette.toolText)
    // What the terminal draws its ANSI colors from, for a code block's
    // tokens and a diagram's shapes in them where they are of several hues
    // (CodeHighlighter's terminalColors, MermaidRenderer's drawing()); none in
    // CRT Plus's own look. A new one, of a profile, scheme or chroma changed,
    // colors the blocks again once, and draws the diagrams again.
    readonly property var _terminalColors: _ownLook || !_profile ? ({}) : _terminalColorsOf(_profile, _fg, _bg)
    // What they are drawn in: through the terminal's shaders, in its scheme's
    // own colors, which those turn into the profile's.
    readonly property var _drawnTerminalColors: {
        if (!_tube) return _terminalColors
        if (_diagramsMono) return ({})
        var c = _terminalColorsOf(_profile, "#ffffff", "#000000")
        c.asIs = true
        return c
    }
    // Those of profile `p` (ProfileSettings, or a profile's saved settings)
    // whose text and background are `fg` and `bg`.
    function _terminalColorsOf(p, fg, bg) {
        return { scheme: p.terminalColorScheme !== "" ? p.terminalColorScheme : "cool-retro-term",
                 asIs: p.preserveAnsiColors === true, chroma: p.chromaColor, font: fg, back: bg }
    }
    /// The diagrams drawn in tones of the cards' text, not in color: in
    /// CRT Plus's own look, or a profile of one phosphor (drawsInColor).
    readonly property bool _diagramsMono: !diagrams.drawsInColor(_terminalColors)
    /// Color over each diagram and table (ColorPart.offersColor).
    readonly property bool _partsOfferColor: _diagramsMono && _colorLook !== null
    // What a pane of the Cupertino Color profile shows a part in, in the
    // profile's look, for one shown in color in a pane of one phosphor
    // (ColorPart's Color): its cards, their text and labels, its accent,
    // and its terminal's colors, worked out as above from its text and
    // background, which are ProfileSettings' fontColor and backgroundColor
    // of the profile as it is in the list. Null where it is not there.
    readonly property var _colorLook: {
        var list = appSettings.profilesList, s = null
        for (var i = 0; i < list.count && !s; i++) {
            var row = list.get(i)
            if (row.builtin && row.text === "Cupertino Color") s = JSON.parse(row.obj_string)
        }
        // The built-in profile names every one of these.
        if (!s || ["fontColor", "backgroundColor", "saturationColor", "contrast", "terminalColorScheme", "chromaColor"]
                .some(function(k) { return s[k] === undefined }))
            return null
        var saturated = Utils.saturatedColor(s.fontColor, s.saturationColor)
        var fg = Utils.contrasted(s.backgroundColor, saturated, s.contrast)
        var bg = Utils.contrasted(saturated, s.backgroundColor, s.contrast)
        var look = _paletteOf(fg, bg, true)
        look.accent = fg
        look.terminalColors = _terminalColorsOf(s, fg, bg)
        return look
    }
    // The diagrams and tables shown in color, by their names (ColorPart.colorKey):
    // the pane's (TerminalContainer.repliesColorParts).
    readonly property var _colorParts: terminal ? terminal.repliesColorParts : ({})
    function showInColor(key, on) {
        var kept = ({}), was = terminal.repliesColorParts
        for (var k in was)
            if (k !== key) kept[k] = true
        if (on) kept[key] = true
        terminal.repliesColorParts = kept
    }
    readonly property color _mineText: _ownLook ? "#dbe9ff" : _drawn(_palette.mineText)
    readonly property color _boxColor: _ownLook ? "#0f1612" : _surface(_shade(0.05))
    readonly property color _boxEdge: _ownLook ? "#2e4a3a" : _drawn(_shade(0.3))
    readonly property color _boxFocusEdge: _ownLook ? "#4aa8ff" : _drawn(_fg)
    readonly property color _boxText: _ownLook ? "#e6ece8" : _drawn(_readable(_fg, _shade(0.05)))
    readonly property color _sendColor: _ownLook ? "#1f3a2a" : _surface(_shade(0.22))
    readonly property color _sendText: _ownLook ? "#bff0cf" : _drawn(_readable(_fg, _shade(0.22)))
    // Labels and hints: nearer what they stand on than its text is, and, in
    // the profile's colors, readable there: the tool's card, the prompt box
    // and the rest near the background; the person's card's own.
    readonly property color _dimColor: _ownLook ? "#8d978f" : _drawn(_palette.toolDim)
    readonly property color _mineDim: _ownLook ? "#8d978f" : _drawn(_palette.mineDim)
    readonly property color _faintColor: _ownLook ? "#6f7873" : _dimColor
    // As a terminal shows a selection, in the profile's: its colors swapped.
    readonly property color _selection: _ownLook ? "#2b5d94" : _drawn(_fg)
    readonly property color _selectedText: _ownLook ? "#ffffff" : _drawn(_bg)
    readonly property color _scrollColor: _ownLook ? "#2a332d" : _surface(_shade(0.25))
    readonly property color _chipColor: _ownLook ? "#101511" : _surface(_shade(0.04))
    readonly property color _chipEdge: _ownLook ? "#1a241d" : _drawn(_shade(0.14))
    readonly property color _jumpColor: _ownLook ? "#101a14" : _surface(_shade(0.1))
    readonly property color _jumpHover: _ownLook ? "#16241b" : _surface(_shade(0.16))
    readonly property color _jumpEdge: _ownLook ? "#2e4a3a" : _drawn(_shade(0.32))
    readonly property color _jumpText: _ownLook ? "#bff0cf" : _drawn(_readable(_fg, _shade(0.16)))
    readonly property color _dropColor: _ownLook ? "#4aa8ff" : _drawn(_fg)
    // The Now line while the tool works: a little of its tone in the view's
    // color, or the tool's card.
    readonly property color _workColor: _ownLook ? Qt.rgba(61 / 255, 220 / 255, 132 / 255, 1) : _drawn(_fg)
    readonly property color _nowFill: _ownLook ? Utils.mix(_viewColor, _workColor, 0.07) : _toolCard
    readonly property color _nowText: _ownLook ? "#9fe8bd" : _toolText
    // Amber says the person is needed: the Now line's background a little
    // of it, and its text in it where it reads on that.
    readonly property color _amber: Qt.rgba(1, 176 / 255, 32 / 255, 1)
    readonly property color _waitFill: Utils.mix(_viewColor, _amber, 0.08)
    readonly property color _waitColor: _readable(_amber, _waitFill)
    // The text of a question's card, on that.
    readonly property color _waitText: _onWait(_ownLook ? _toolText : _palette.toolText)
    readonly property color _waitDim: _onWait(_ownLook ? _dimColor : _palette.toolDim)
    function _onWait(c) {
        // Its gray as terminal_dynamic.frag's rgb2grey() has it.
        var on = _tube ? _shade(Math.min(1, (0.21 * _waitFill.r + 0.72 * _waitFill.g + 0.04 * _waitFill.b) * _light / _spread)) : _waitFill
        return _drawn(_readable(c, on))
    }

    // ---- its text

    /// The system's font, the prompt box in Menlo, at Settings > Chat > Text
    /// Size (ApplicationSettings.repliesTextSize); or, in the look Profile
    /// Colors and Font, the pane's terminal's, at the terminal's size on the
    /// screen. Either from there until the person zooms it (View > Zoom In and
    /// Zoom Out, a tenth a step while the view is shown, as a notch of the
    /// wheel with Command held does; a trackpad's pinch, or its scroll with
    /// Command held, in between; Actual Text Size, back to it), the system's
    /// font in both looks it is in at once, within what reads and what fits;
    /// in points, a pixel each on the Mac.
    readonly property bool terminalFont: look === "profileFont"
    readonly property string fontFamily: terminalFont && terminal && terminal.textFamily !== ""
                                         ? terminal.textFamily : Qt.application.font.family
    readonly property string boxFontFamily: terminalFont ? fontFamily : "Menlo"
    // A code block's (CodePart): monospace, as the box's, at the text's size.
    readonly property string codeFontFamily: boxFontFamily
    readonly property real _ownSize: !terminalFont ? appSettings.repliesTextSize
                                     : terminal && terminal.textPixelSize > 0 ? terminal.textPixelSize : 13
    readonly property real _smallest: terminalFont ? 10 : 9
    readonly property real _largest: terminalFont ? 48 : 32
    readonly property real _zoom: !terminal ? 0 : terminalFont ? terminal.repliesTerminalZoom : terminal.repliesZoom
    // What one step of zoom multiplies the text's size by.
    readonly property real _zoomStep: 1.1
    readonly property real _zoomedSize: Math.max(_smallest, Math.min(_largest, _ownSize * Math.pow(_zoomStep, _zoom)))
    // The terminal's font in whole pixels, as the terminal draws it: a bitmap
    // font's are crisp there alone; the system's in halves.
    function _round(size) { return terminalFont ? Math.round(size) : Math.round(size * 2) / 2 }
    readonly property real textSize: _round(_zoomedSize)
    // Labels and the rest around the text, in proportion to it.
    function _size(ratio) { return Math.max(_smallest - 1, _round(textSize * ratio)) }
    // A bitmap font has no bold: the terminal draws none, and one made up
    // smears its pixels. Nor has a terminal's font with no bold face of its
    // own, Qt Quick's text making up none.
    readonly property bool _bitmap: terminalFont && !!terminal && terminal.textIsBitmap
    readonly property bool _boldless: _bitmap || terminalFont && !!terminal && !terminal.textHasBold
    readonly property int _strong: _boldless ? Font.Normal : Font.DemiBold
    // A code block's keywords bold (CodeHighlighter) in a terminal's font
    // with no bold face, not a bitmap: drawn as the system draws text, which
    // makes the font's bold up as wide as its regular; Qt Quick's own text
    // makes up none.
    readonly property bool _codeBoldMadeUp: terminalFont && !_bitmap && !!terminal && !terminal.textHasBold
    function zoomBy(steps) {
        if (!terminal || steps > 0 && textSize >= _largest || steps < 0 && textSize <= _smallest) return
        _setZoom(_zoom + steps)
    }
    /// The text at `size` (before _round), within what reads and what fits.
    function zoomToSize(size) {
        if (!terminal) return
        _setZoom(Math.log(Math.max(_smallest, Math.min(_largest, size)) / _ownSize) / Math.log(_zoomStep))
    }
    function actualSize() {
        if (!terminal) return
        _setZoom(0)
    }
    function _setZoom(zoom) {
        if (terminalFont) terminal.repliesTerminalZoom = zoom
        else terminal.repliesZoom = zoom
    }
    // The view reads as one column (readingColumn): 80% of the feed, no
    // narrower than about 75 characters of the cards' font at its size
    // (readableWidth), which reads; in a pane narrower than 75 of them, 92%
    // of the feed. What it leaves beside a reply holds its tools while it is
    // selected (cardTools). A card with little to say hugs its text, its
    // label and its time; one whose text wraps there is the column's width,
    // so that every card of more than a line, the person's on the right and
    // the tool's on the left, ends where the others do. A line that should
    // not wrap (a code block's, a row of pipes that makes no table, a link or
    // a path) widens its card past the column to that line, up to 92% of the
    // feed (_widestShare), so that each side keeps a gutter. A character as
    // wide as one of a line of prose: the font's own average
    // (averageCharacterWidth) is of all its glyphs, wider than text's, and
    // the system's sets larger sizes tighter.
    readonly property int _lineCharacters: 75
    readonly property real _columnShare: 0.8
    readonly property real _widestShare: 0.92
    readonly property string _prose: "the quick brown fox jumps over the lazy dog"
    FontMetrics {
        id: bodyMetrics
        font.family: view.fontFamily
        font.pointSize: view.textSize
    }
    function _widthOfCharacters(count) {
        bodyMetrics.font   // measured again as the font changes
        return Math.ceil(bodyMetrics.advanceWidth(_prose) / _prose.length * count) + 2 * _textInset
    }
    readonly property real readableWidth: _widthOfCharacters(_lineCharacters)
    /// The width `text` takes on its longest line as a card's TextEdit lays
    /// it out (its implicitWidth), measured by one kept for that alone. A
    /// TextEdit whose implicitWidth has been read lays its text out again
    /// with no width each time its width changes, and once more as its height
    /// follows (QQuickTextEdit::updateSize): read from the cards', every one
    /// would do four times the work as the pane's width changes.
    /// A text with code spans or, a reply's (not `mine`), styles, drawn as
    /// rich text (_richOf), by another kept for that, so that the one for
    /// plain text, as most are, never goes from one format to the other.
    function _naturalWidth(text, mine) {
        var rich = _richOf(text, mine)
        if (!_textMeasure) _textMeasure = textMeasure.createObject(view)
        if (rich !== "" && !_richMeasure) _richMeasure = textMeasure.createObject(view, { textFormat: TextEdit.RichText })
        var measure = rich !== "" ? _richMeasure : _textMeasure
        measure.font.family = fontFamily
        measure.font.pointSize = textSize
        measure.text = rich !== "" ? rich : text
        return measure.implicitWidth
    }
    property Item _textMeasure: null
    property Item _richMeasure: null
    /// `text` as rich text that draws its code spans (MarkdownTable.spans)
    /// as code, in the code's font on a fill of the text's color on a card
    /// of the person's (`mine`) or of the tool's, and the rest as plain text
    /// does; a reply's in the styles of its text too (MarkdownTable.styled),
    /// a table's cell's (`cell`) with no headings, what the person typed as
    /// typed. "" for a text with none, drawn as plain text, as most are.
    /// A table in color (`colors`, TablePart._richColors) has its own fill
    /// and colors for them.
    function _richOf(text, mine, cell, colors) {
        var segments = mine ? MarkdownTable.spans(text) : MarkdownTable.styled(text, !cell), look = _textLook
        if (!segments) return ""
        var style = look.style, fill = mine ? look.mineFill : look.toolFill
        if (colors) {
            style = { strongWeight: style.strongWeight, strongFill: style.strongFill !== "" ? colors.fill : "",
                      emColor: style.emColor !== "" ? colors.em : "", linkColor: colors.link }
            fill = colors.fill
        }
        return MarkdownTable.spansHtml(segments, look.codeFamily, look.spanSize, fill, style)
    }
    // How a reply's styles are drawn (MarkdownTable.spansHtml): strong in a
    // table header's weight, or where the font has none (_boldless) on its
    // fill, as a header is; em in italic, or with a bitmap font, which the
    // terminal draws in none either, in the fainter tone of its text a code
    // block's strings are in (CodeHighlighter); a link's text in the text's
    // own color.
    readonly property var _styleLook: ({ strongWeight: _strong, strongFill: _boldless ? String(Utils.mix(_toolCard, _toolText, 0.08 * _spread)) : "",
                                         emColor: _bitmap ? String(Utils.mix(_toolText, _toolCard, 0.25)) : "", linkColor: String(_toolText) })
    // What of those, beside the font, sets how wide a reply's text is drawn,
    // as each measure reads it (_naturalWidth, _styledAdvance): each part as
    // it is now, these following a look's change in no set order.
    readonly property string _styleWidths: [_styleLook.strongWeight, _styleLook.strongFill !== "", _styleLook.emColor !== "",
                                            headMetrics.font.weight, emMetrics.font.italic, strongEmMetrics.font.weight,
                                            strongEmMetrics.font.italic].join(" ")
    // What a card's text is drawn in (_richOf) and measured in (_choose),
    // beside the text's own font: taken whole once all of a change is in
    // (_takeTextLook). A look's change, or a zoom's, changes its parts one at
    // a time, each in a binding of its own, and every card drew and measured
    // its text again for each: in a long chat, seconds for one change. Taken
    // in a queued call, which Qt runs before the window's next frame (macOS
    // asks for that from the main dispatch queue, which the run loop serves
    // after Qt's queued calls): with 150 replies, no frame was drawn between
    // a change and its taking, over 12 looks' changes and 20 zooms.
    readonly property var _textLookNow: ({ codeFamily: codeFontFamily, spanSize: _spanSize, mineFill: String(_mineSpanFill),
                                           toolFill: String(_toolSpanFill), style: _styleLook,
                                           measure: [fontFamily, codeFontFamily, textSize, _spanSize, _codeLabelSize,
                                                     _styleWidths].join(" ") })
    // Bound until the view is complete (Component.onCompleted), then set
    // only by _takeTextLook.
    property var _textLook: _textLookNow
    property string _measureKey: _textLookNow.measure
    on_TextLookNowChanged: Qt.callLater(_takeTextLook)
    function _takeTextLook() {
        _textLook = _textLookNow
        _measureKey = _textLookNow.measure
    }
    // ---- what is clickable in a card's text, as in the terminal

    /// What opens what a card's text names (_openTarget, the card menu), a
    /// property so that another can stand in for it: what the terminal's
    /// click and menu open it with.
    property QtObject opener: QtObject {
        function openUrl(url) { Qt.openUrlExternally(url) }
        function webLink(url) { view.terminal.webLinkRequested(url) }
        function filePane(path, line) { view.terminal.fileOpenRequested(path, line) }
        function openInEditor(path, line, column, editor) { fileIO.openInEditor(path, line, column, editor) }
        function openFolder(path) { fileIO.openFolder(path) }
        function showInFinder(path) { shareHelper.showInFinder(path) }
        function fileInSplit(path, line, orientation) { view.terminal.openFileInSplit(path, line, orientation) }
        function folderInSplit(path, orientation) { view.terminal.actionOpenFolderInSplit(path, orientation) }
    }
    /// What finds what is clickable in a line (FileIO.textTargetAt), a
    /// property so that another can stand in for it.
    property QtObject targetFinder: fileIO
    /// What tells whether Option is held (FileIO.isOptionPressed), for the
    /// card menu's new pane to the right; a property so that another can
    /// stand in for it.
    property QtObject keyboard: fileIO
    // Paths only where the files are this Mac's: not over ssh, as in the
    // terminal (PreprocessedTerminal._isRemoteSession).
    function _localPaths() { return !!terminal && !terminal.isRemoteSession() }
    readonly property var _lineBreak: /[\n\u2028\u2029]/
    /// The character of `edit`, a card's text (a TextEdit), under (x, y) of
    /// it; -1 where there is none.
    function _charAt(edit, x, y) {
        var at = edit.positionAt(x, y)
        if (at > 0 && x < edit.positionToRectangle(at).x) at--
        if (at >= edit.length) return -1
        var box = edit.positionToRectangle(at), next = edit.positionToRectangle(at + 1)
        if (y < box.y || y >= box.y + box.height || x < box.x) return -1
        return next.y === box.y ? (x < next.x ? at : -1) : (x < box.x + box.height ? at : -1)
    }
    /// What is clickable in `edit` at (x, y): a link of its Markdown, its
    /// address meant and not its words, as a link a program marks in the
    /// terminal is (_linkTarget); else a web address or a file or folder
    /// named in its line (targetFinder), as the terminal finds one in its.
    /// { kind, text, url or path, line, column, edit, start, end }, [start,
    /// end) in the text's own positions, none for a Markdown link's. Null
    /// for none.
    function _targetAt(edit, x, y) {
        var link = edit.linkAt(x, y)
        if (link !== "") {
            var linked = _linkTarget(link)
            if (linked) {
                linked.edit = edit
                linked.start = linked.end = 0
            }
            return linked
        }
        var at = _charAt(edit, x, y)
        if (at < 0) return null
        var text = edit.getText(0, edit.length), from = at, to = at
        while (from > 0 && !_lineBreak.test(text.charAt(from - 1))) from--
        while (to < text.length && !_lineBreak.test(text.charAt(to))) to++
        var found = targetFinder.textTargetAt(text.substring(from, to), at - from, terminal ? terminal.currentDir : "", _localPaths())
        if (!found.kind) return null
        found.edit = edit
        found.start += from
        found.end += from
        return found
    }
    /// What the address of a Markdown link (MarkdownTable.spansHtml)
    /// opens, as _targetAt gives it: a web link, or the file or folder a
    /// path names whole; null for none.
    function _linkTarget(address) {
        if (MarkdownTable.WEB.test(address)) return { kind: "link", text: address, url: address }
        if (!_localPaths()) return null
        var found = targetFinder.textTargetAt(address, 0, terminal.currentDir, true)
        return found.kind && found.kind !== "link" && found.start === 0 && found.end === address.length ? found : null
    }
    /// Whether a click with no key held opens `target`, as in the terminal:
    /// a web link while Settings > Web > Open links in a browser pane is on,
    /// a file while Settings > Editor > Open files in an editor pane is on.
    function _opensOnClick(target) {
        return target.kind === "link" ? appSettings.browserOpensLinks && /^https?:/i.test(target.url)
                                      : target.kind === "file" && appSettings.filePaneOpensFiles
    }
    /// Opens `target` (_targetAt) as the terminal opens what is clicked:
    /// with `command` (a Command-click, Open File, Open Link), a link in the
    /// default browser, a file in the editor at its line, a folder in
    /// Finder; else a web link in a browser pane and a file in an editor
    /// pane beside (_opensOnClick). Only web and mail links, as the terminal
    /// opens no other (TerminalDisplay::openLink); never a file run.
    function _openTarget(target, command) {
        if (target.kind === "link") {
            if (!/^(https?|mailto):/i.test(target.url)) return
            if (!command && appSettings.browserOpensLinks && /^https?:/i.test(target.url)) opener.webLink(target.url)
            else opener.openUrl(target.url)
        } else if (target.kind === "folder") {
            opener.openFolder(target.path)
        } else if (!command && appSettings.filePaneOpensFiles) {
            opener.filePane(target.path, target.line)
        } else {
            opener.openInEditor(target.path, target.line, target.column, _profile ? _profile.editorCommand : "")
        }
    }
    // What a click with no key held opens, once the time for a double
    // click has passed with no second one, as in the terminal, so a double
    // click still selects a word.
    Timer {
        id: targetClick
        interval: Qt.styleHints.mouseDoubleClickInterval
        property var target: null
        onTriggered: if (target) view._openTarget(target, false)
    }
    /// A click on `edit`, a card's text, at `point` with `modifiers` held,
    /// the `count`th in a row: what is clickable there opened as a click in
    /// the terminal opens it, at once with Command.
    function _textTapped(edit, point, modifiers, count) {
        targetClick.stop()
        if (count > 1) return
        if (modifiers & Qt.MetaModifier) {
            var target = _targetAt(edit, point.x, point.y)
            if (target) _openTarget(target, true)
        } else if (modifiers === Qt.NoModifier && (appSettings.browserOpensLinks || appSettings.filePaneOpensFiles)) {
            var plain = _targetAt(edit, point.x, point.y)
            if (plain && _opensOnClick(plain)) {
                targetClick.target = plain
                targetClick.restart()
            }
        }
    }
    /// What is clickable under the pointer while Command is held, underlined
    /// (targetLine) under a pointing hand, as in the terminal; null for none.
    property var _hover: null
    property var _hoverAt: null
    /// The pointer over `edit`, a card's text, at (x, y) with `modifiers`
    /// held, or off it (`over` false). Over a Markdown link, its address
    /// shown (linkTip), whatever its words say.
    function _textHovered(edit, x, y, modifiers, over) {
        if (!over) {
            if (linkTip.edit === edit) linkTip.close()
            if (_hoverAt && _hoverAt.edit === edit) {
                _hover = null
                _hoverAt = null
            }
            return
        }
        var link = edit.linkAt(x, y)
        if (link !== "") {
            var p = edit.mapToItem(view, x, y)
            linkTip.edit = edit
            linkTip.text = link
            linkTip.x = Math.max(4, Math.min(p.x + 12, view.width - linkTip.implicitWidth - 4))
            linkTip.y = p.y + 18
            linkTip.open()
        } else if (linkTip.visible) {
            linkTip.close()
        }
        if (!(modifiers & Qt.MetaModifier)) {
            _hover = null
            _hoverAt = null
            return
        }
        var at = link !== "" ? "link " + link : _charAt(edit, x, y)
        if (_hoverAt && _hoverAt.edit === edit && _hoverAt.at === at) return
        _hoverAt = { edit: edit, at: at }
        if (!(_hover && _hover.edit === edit && at >= _hover.start && at < _hover.end))
            _hover = at === -1 ? null : _targetAt(edit, x, y)
    }
    /// Where `target` (_targetAt) is drawn in its text: a box for each of
    /// its lines, in the text's own coordinates.
    function _linesOf(target) {
        var boxes = [], edit = target.edit
        if (!edit) return boxes
        for (var i = target.start; i < target.end; i++) {
            var a = edit.positionToRectangle(i), b = edit.positionToRectangle(i + 1)
            var right = b.y === a.y ? b.x : a.x + a.height / 2
            var last = boxes[boxes.length - 1]
            if (last && last.y === a.y) last.width = right - last.x
            else boxes.push({ x: a.x, y: a.y, width: right - a.x, height: a.height })
        }
        return boxes
    }
    // The underline of what is clickable under the pointer, in its text.
    Repeater {
        id: targetLine
        model: view._hover ? view._linesOf(view._hover) : []
        delegate: Rectangle {
            required property var modelData
            objectName: "repliesTargetLine"
            parent: view._hover ? view._hover.edit : null
            x: modelData.x
            y: modelData.y + modelData.height - 1
            width: modelData.width
            height: 1
            color: parent ? parent.color : "transparent"
        }
    }
    // A Markdown link's address under the pointer: its words can say
    // another, so the one a click opens is shown.
    StyledToolTip {
        id: linkTip
        objectName: "repliesLinkTip"
        parent: view
        delay: 0
        timeout: -1
        // The text it is over.
        property Item edit: null
        onClosed: edit = null
        // An address as it opens: < > & in it shown as they are, not as markup.
        textFormat: Text.PlainText
    }
    // A code span's size. In the system's font, nine tenths of the text's:
    // at its own, Menlo makes some of its lines a pixel higher than the
    // others (measured from 9 to 32 points, the view's sizes); at nine
    // tenths, none. In the terminal's, the text's own: one font, and a
    // bitmap font's is crisp at its size alone.
    readonly property real _spanSize: terminalFont ? textSize : textSize * 0.9
    FontMetrics {
        id: spanMetrics
        font.family: view.codeFontFamily
        font.pointSize: view._spanSize
    }
    // As a code block's panel's (CodePart), a little more: no rule round it.
    readonly property color _toolSpanFill: Utils.mix(_toolCard, _toolText, 0.14 * _spread)
    readonly property color _mineSpanFill: Utils.mix(_mineCard, _mineText, 0.14 * _spread)
    Component {
        id: textMeasure
        TextEdit {
            visible: false
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.Wrap
            readOnly: true
        }
    }
    // The width the feed is laid out in: its own, but held at what it was
    // while its pane moves to or from being expanded, slides or grows
    // (SplitPane._expandMoving, _slideHold), as its terminal holds its
    // session's size. Each step of the way would lay out every card's text
    // again, all of them, not only those in sight, which with a few hundred
    // takes more than a frame's time. Meanwhile the cards stay as they were,
    // the feed showing more room beside them or cutting them at its edge. At
    // the end, those in sight are laid out at once and the others over the
    // frames after (_catchUp), nearest first, each card's row held until its
    // turn at the width it had (`laidFeed`), so that no frame lays out them
    // all. Laid out anew, a view scrolled up keeps the card at its top there,
    // as far into it, as a zoom keeps the one it is at (_anchorZoomAt); one
    // at the end of the feed stays there, not scrolling to it; one the person
    // scrolls keeps the cards in sight where they are in the feed (_pin).
    readonly property bool _paneMoving: !!pane && (pane._expandMoving || pane._slideHold)
    property real _layoutWidth: flick.width
    on_PaneMovingChanged: {
        if (_paneMoving) {
            _layoutWidth = _layoutWidth
            return
        }
        if (!following) {
            var top = flick.mapToItem(view, 0, 0)
            _anchorZoomAt(top.x, top.y)
        }
        _catchingUp = true
        _holdOutOfSight(flick.width / Math.max(1, _layoutWidth))
        _layoutWidth = Qt.binding(function() { return flick.width })
    }
    // The cards' rows still at the width they had, and whether any were
    // since the pane last moved, until the feed has taken in the last one's
    // height.
    property var _heldRows: []
    property bool _catchingUp: false
    /// Holds the rows out of sight at their width, `grow` times the width the
    /// feed is laid out in to come: wider, its cards shorter, those up to as
    /// many views more come into sight, above it at the end of the feed, below
    /// it else.
    function _holdOutOfSight(grow) {
        var reach = flick.height * Math.max(0, grow - 1)
        var top = flick.contentY - feedColumn.y - (following ? reach : 0)
        var bottom = flick.contentY - feedColumn.y + flick.height + (following ? 0 : reach)
        var held = []
        for (var i = 0; i < feedRepeater.count; i++) {
            var row = feedRepeater.itemAt(i)
            if (!row) continue
            if (row.y + row.height < top || row.y > bottom) {
                row.laidFeed = row.laidFeed
                held.push(row)
            } else {
                _release(row)
            }
        }
        _heldRows = held
    }
    function _release(row) { row.laidFeed = Qt.binding(function() { return view._feedWidth }) }
    /// Lays out at the feed's width the held rows in sight, then the others
    /// nearest it for as long as a few milliseconds allow. Those above it
    /// would move what is in sight as they wrap anew: the feed is kept at its
    /// end, at the card at its top (_anchorZoomAt), or, while the person
    /// scrolls, by the column's place in it (_pin).
    function _catchUp() {
        var rows = _heldRows.filter(function(row) { return !!row })
        if (rows.length === 0) {
            _catchingUp = false
            _pin = null
            _unshift()
            return
        }
        var y = flick.contentY - feedColumn.y, h = flick.height
        if (flick.moving) {
            _pin = _rowAtTop(y)
        } else {
            _pin = null
            if (!following && !_zoomAnchor) {
                var top = flick.mapToItem(view, 0, 0)
                _anchorZoomAt(top.x, top.y)
            }
        }
        var off = function(row) { return Math.max(0, y - row.y - row.height, row.y - y - h) }
        rows.sort(function(one, other) { return off(one) - off(other) })
        var start = Date.now(), later = []
        for (var i = 0; i < rows.length; i++) {
            var row = rows[i]
            if (off(row) === 0 || Date.now() - start < 4) _release(row)
            else later.push(row)
        }
        _heldRows = later
        if (_zoomAnchor) zoomAnchorTimer.restart()
    }
    // While the person scrolls, the row whose top is first in sight and where
    // it was in the column, {row, y}; null else. The feed is kept there not by
    // contentY, which the scroll would fight: a trackpad's sets it from where
    // the fingers began, and moves it back on its next event once they lift;
    // a wheel's stops (QQuickFlickable::wheelEvent, setContentY). The column
    // moves instead, by what the rows above it took or gave back as they
    // wrapped (_keepPin), and the top of the scroll with it (topMargin, which
    // a scroll's every step reads anew, QQuickFlickablePrivate::drag): no
    // gap above the first card, none of it out of reach. Its offset is taken
    // into contentY as the scroll ends (_unshift), nothing moving on screen.
    property var _pin: null
    property real _shift: 0
    function _rowAtTop(y) {
        var row = null
        for (var i = 0; i < feedRepeater.count; i++) {
            var r = feedRepeater.itemAt(i)
            if (!r || !r.visible) continue
            row = r
            if (r.y >= y) break
        }
        return row ? { row: row, y: row.y } : null
    }
    function _keepPin() {
        var pin = _pin
        // A row gone reads as null.
        if (!pin || !pin.row || pin.row.y === pin.y) return
        _shift += pin.y - pin.row.y
        _pin = { row: pin.row, y: pin.row.y }
        flick.topMargin = -_shift
    }
    function _unshift() {
        if (flick.moving) return
        _pin = null
        var by = _shift
        if (by === 0) return
        // In the order that keeps contentY inside the feed at each step,
        // which its height or top changing would otherwise pull back at once
        // (QQuickFlickable::setContentHeight, setTopMargin).
        if (by > 0) {
            flick.topMargin = 0
            _setY(Math.max(0, flick.contentY - by))
            _shift = 0
        } else {
            _shift = 0
            _setY(flick.contentY - by)
            flick.topMargin = 0
        }
    }
    FrameAnimation {
        running: view._catchingUp && !view._paneMoving
        onTriggered: view._catchUp()
    }
    // The feed's width, which the cards' rows have.
    readonly property real _feedWidth: Math.max(0, _layoutWidth - 2 * _side)
    readonly property real readingColumn: _columnFor(_feedWidth)
    function _columnFor(feed) { return Math.min(feed * _widestShare, Math.max(readableWidth, feed * _columnShare)) }
    // A word of more characters than this is one too long to wrap
    // (_rigidWidth).
    readonly property int _longWord: 20
    /// The width of `text`'s longest line that should not wrap, in the cards'
    /// font: a row of pipes (a table drawn as a grid, and a code block, are
    /// not given here: Bubble._sizes), or a word too long to (a link, a path).
    function _rigidWidth(text, mine, spansTaken) {
        // A code span's words in the code's font, its backticks not drawn,
        // and in a reply, a style's in its font, its marks not drawn
        // (_richOf); the rest kept, with a space in the place of each.
        var segments = spansTaken ? null : mine ? MarkdownTable.spans(text) : MarkdownTable.styled(text, true)
        if (segments) {
            var rest = "", most = 0
            for (var s = 0; s < segments.length; s++) {
                var seg = segments[s], code = seg.code !== undefined
                if (!code && !seg.strong && !seg.em) {
                    rest += seg.text
                    continue
                }
                rest += " "
                var words = (code ? seg.code : seg.text).split(/\s+/)
                for (var w = 0; w < words.length; w++) {
                    if (words[w].length > _longWord)
                        most = Math.max(most, code ? spanMetrics.advanceWidth(words[w]) : _styledAdvance(words[w], seg, false))
                }
            }
            return Math.max(most, _rigidWidth(rest, mine, true))
        }
        var lines = text.split("\n"), rigid = 0
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i]
            if (/^\s*\|.*\|/.test(line)) rigid = Math.max(rigid, bodyMetrics.advanceWidth(line))
            // A word is broken only when nothing else wraps it: its longest
            // alone measured.
            var words = line.split(/\s+/), longest = ""
            for (var k = 0; k < words.length; k++) if (words[k].length > longest.length) longest = words[k]
            if (longest.length > _longWord) rigid = Math.max(rigid, bodyMetrics.advanceWidth(longest))
        }
        return rigid
    }
    // A table's header, bold as its cells draw it.
    FontMetrics {
        id: headMetrics
        font.family: view.fontFamily
        font.pointSize: view.textSize
        font.weight: view._strong
    }
    // A reply's em, and its strong em (_styleLook): with a bitmap font,
    // which is drawn neither bold nor in italic, as its text.
    FontMetrics {
        id: emMetrics
        font.family: view.fontFamily
        font.pointSize: view.textSize
        font.italic: !view._bitmap
    }
    FontMetrics {
        id: strongEmMetrics
        font.family: view.fontFamily
        font.pointSize: view.textSize
        font.weight: view._strong
        font.italic: !view._bitmap
    }
    /// `text`'s width in the cards' font, in the style of `seg` (a segment
    /// of MarkdownTable.styled()'s, or none for none), strong as a table's
    /// header is with `head`.
    function _styledAdvance(text, seg, head) {
        var strong = head || !!seg && seg.strong, em = !!seg && seg.em
        return (strong && em ? strongEmMetrics : strong ? headMetrics : em ? emMetrics : bodyMetrics).advanceWidth(text)
    }
    // A table's cells this far in from its rules, in proportion to the text.
    readonly property real _cellPadX: Math.round(textSize * 0.6)
    readonly property real _cellPadY: Math.round(textSize * 0.25)
    // A code block's (CodePart): its lines, a tab every this many columns,
    // as far in from its rule as a cell's text, and its language and Copy
    // over them, smaller.
    readonly property int _codeTab: 4
    readonly property real _codePadX: _cellPadX
    readonly property real _codePadY: Math.round(textSize * 0.5)
    readonly property real _codeLabelSize: _size(0.8)
    readonly property real _codeCopySize: Math.round(textSize * 1.6)
    // In its head, between its language and "Copied", and "Copied" and Copy;
    // what the head is measured to take too (_headWidth).
    readonly property real _codeLabelGap: 6
    readonly property real _codeCopiedGap: 2
    readonly property string _tableLabel: qsTr("Table")
    // Between a diagram's or a table's Color and its Copy.
    readonly property real _partToolsGap: 4
    FontMetrics {
        id: codeMetrics
        font.family: view.codeFontFamily
        font.pointSize: view.textSize
    }
    FontMetrics {
        id: codeLabelMetrics
        font.family: view.codeFontFamily
        font.pointSize: view._codeLabelSize
    }
    /// The widths `parts` of a card's text (MarkdownTable.parts) take on one
    /// line in the cards' font, each { width }: a text's longest line's; a
    /// table's grid's or its head's, the wider, with its columns'
    /// (MarkdownTable.measure) for TablePart to fit them into the card; a code block's panel's, its
    /// lines whole, its language and Copy over them (CodePart), with `code`;
    /// a diagram's, once it has been drawn, with `diagram`, as it is drawn
    /// (DiagramPart), its size and the panel's edge: until then, a block of
    /// code's.
    function _sizesOf(parts, mine) {
        bodyMetrics.font   // measured again as the font changes
        headMetrics.font
        emMetrics.font
        strongEmMetrics.font
        codeMetrics.font
        codeLabelMetrics.font
        spanMetrics.font
        // A reply's text and cells in their styles (_richOf).
        var advance = function(text, seg) { return _styledAdvance(text, seg, false) }
        var spanAdvance = function(text) { return spanMetrics.advanceWidth(text) }
        var headAdvance = function(text, seg) { return _styledAdvance(text, seg, true) }
        var codeAdvance = function(text) { return codeMetrics.advanceWidth(text) }
        var cellSegments = mine ? null : function(text) { return MarkdownTable.styled(text, false) }
        var out = []
        for (var i = 0; i < parts.length; i++) {
            var drawn = _isDiagram(parts[i]) ? diagrams.sizeOf(parts[i].code, textSize) : undefined
            if (drawn) {
                out.push({ diagram: true, width: Math.ceil(Math.max(drawn.width + 2, _partHeadWidth(parts[i].lang))),
                           natural: drawn.width,
                           height: drawn.height })
                continue
            }
            if (parts[i].code !== undefined) {
                var code = MarkdownTable.untabbed(parts[i].code, _codeTab), lines = MarkdownTable.longest(code, codeAdvance)
                // With no language, Copy and "Copied" at the end of its first line.
                var head = _headWidth(parts[i].lang !== "" ? codeLabelMetrics.advanceWidth(parts[i].lang)
                                                           : MarkdownTable.longest(code.split("\n")[0], codeAdvance))
                out.push({ code: true, width: Math.ceil(Math.max(lines + 2 * _codePadX, head)) + 2 })
                continue
            }
            if (parts[i].head === undefined) {
                // Its code spans in their font. Not by _naturalWidth(): its
                // measuring TextEdit, read in this binding, would have every
                // card's read again each time another card measures with it,
                // there and then, in the middle of that.
                var segments = mine ? MarkdownTable.spans(parts[i].text) : MarkdownTable.styled(parts[i].text, true)
                out.push({ width: segments ? MarkdownTable.longestSpanned(segments, advance, spanAdvance)
                                           : MarkdownTable.longest(parts[i].text, advance) })
                continue
            }
            var size = MarkdownTable.measure(parts[i], advance, headAdvance, _cellPadX, cellSegments, spanAdvance)
            size.width = Math.max(MarkdownTable.naturalWidth(size), Math.ceil(_partHeadWidth(_tableLabel)))
            out.push(size)
        }
        return out
    }
    /// What a code block's or a diagram's head takes, from its panel's edge,
    /// its label `labelWidth` wide: the label, then "Copied" and Copy.
    function _headWidth(labelWidth) {
        return _codePadX + labelWidth + _codeLabelGap + codeLabelMetrics.advanceWidth(qsTr("Copied"))
               + _codeCopiedGap + _codeCopySize
    }
    /// What a diagram's or a table's head (PartHead) takes, its label
    /// `label`: a code block's (_headWidth), Color where it is offered, and
    /// the panel's edge on both sides.
    function _partHeadWidth(label) {
        return _headWidth(codeLabelMetrics.advanceWidth(label))
               + (_partsOfferColor ? _codeCopySize + _partToolsGap : 0) + 2
    }
    /// Whether a part of a card's text (MarkdownTable.parts) is a ```mermaid
    /// block, which the app's renderer draws (DiagramPart).
    function _isDiagram(part) {
        return part.code !== undefined && /^mermaid$/i.test(part.lang) && typeof diagrams !== "undefined"
    }
    // The replies' cards and the prompt box stand this far in from the
    // view's sides, and their text this far in from their edges: the box
    // lines up with the cards, and what is typed with what they say.
    readonly property real _side: 16
    readonly property real _textInset: 11
    // The least a card's tool (CardTool) is drawn at inside the card.
    readonly property real _leastTool: 16

    Rectangle {
        objectName: "repliesBackground"
        anchors.fill: parent
        color: view._viewColor
    }
    // Settings > Chat > Chat Frame round the view, where the terminal's
    // profile's frame is round the terminal, as Web > Web Frame's is round a
    // browser pane's page (PanelFrame); or the pane's own Size and Radius
    // (TerminalContainer.chatFrameSize, chatFrameRadius), which dragging its
    // corners sets (FrameCorners, which reads it here). Over
    // what the view shows, which is inside it (inside), on the view's
    // color, which hides what would show past its inner corners. Off at
    // Size 0.
    PanelFrame {
        id: chatFrame
        objectName: "repliesFrame"
        // Round the screen where the view is drawn as one, in its place: its
        // size, and its fades.
        readonly property bool around: view.screened && view.frameHolder !== null
        parent: around ? view.frameHolder : view
        opacity: around ? view.opacity : 1
        anchors.fill: parent
        z: 3
        readonly property real _ownSize: view.terminal ? view.terminal.chatFrameSize : -1
        readonly property real _ownRadius: view.terminal ? view.terminal.chatFrameRadius : -1
        // Off where the profile's own frame is round it.
        frameSizeSetting: view.terminal && view.terminal.repliesProfileFramed ? 0 : _ownSize >= 0 ? _ownSize : appSettings.chatFrameSize
        topBottomSetting: appSettings.chatFrameTopBottom
        frameColor: appSettings.chatFrameColor || appSettings.defaultChatFrameColor
        shininessSetting: appSettings.chatFrameShininess
        solid: appSettings.chatFrameSolid
        flat: appSettings.chatFrameFlat
        panelColor: view._ownLook ? view._viewColor : view._bg
        panelDark: Utils.isDark(panelColor)
        radiusSetting: _ownRadius >= 0 ? _ownRadius : appSettings.chatFrameRadius
        backingColor: panelColor
    }
    // Where the replies, the prompt box and what goes with them are: inside
    // the frame.
    Item {
        id: inside
        objectName: "repliesInside"
        anchors.fill: parent
        readonly property real sides: (chatFrame.around ? 0 : chatFrame.frameSide) + view.screenMargin.width
        readonly property real ends: (chatFrame.around ? 0 : chatFrame.frameTopBottom) + view.screenMargin.height
        anchors.leftMargin: sides
        anchors.rightMargin: sides
        anchors.topMargin: ends
        anchors.bottomMargin: ends
    }
    // Nothing reaches the terminal under the view, a pointer that moves
    // included, which a program that asked for mouse reports would be told
    // of. A press where nothing else takes it gives the prompt box the
    // keyboard, also from a reply that had it; a right one opens the view's
    // menu (viewMenu) too, the feed taking the left button alone.
    MouseArea {
        id: backArea
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onPressed: function(mouse) { view.pressedAround(backArea, mouse) }
        onWheel: function(wheel) { wheel.accepted = true }
    }
    /// A press in `area` that nothing of the view takes: backArea, or the
    /// frame round the view (ChatScreen).
    function pressedAround(area, mouse) {
        selectCard(null)
        box.forceActiveFocus()
        if (mouse.button === Qt.RightButton) {
            var p = mapFromItem(area, mouse.x, mouse.y)
            _popUp(viewMenu, p.x, p.y)
            _letGo(area)
        }
    }

    // A prompt or an answer: the person's on the right, the tool's on the left.
    // A right click on one, or a Control-click, opens its menu (openCardMenu).
    component Bubble: Item {
        id: bubble
        property bool mine: false
        property string label: ""
        property string text: ""
        property bool fresh: false
        // Its place in the transcript (the turns' `at` and `replyAt`); -1 for
        // a prompt sent whose turn is not read yet.
        property real at: -1
        property real replyAt: -1
        // Its time (ms since the epoch), at its top right; -1 for none.
        property real when: -1
        readonly property string pinKey: view.pinKeyOf(at, replyAt)
        readonly property bool pinned: pinKey !== "" && view._pinned[pinKey] === true
        // Its text cut where it holds a table or a code block of Markdown's
        // (MarkdownTable.parts): the lines before the first in `body`, each
        // table a grid (TablePart), each code block a panel of code
        // (CodePart), the lines between and after them as `body` draws its
        // own. Null for a text with neither, all of it in `body`, as is the
        // most. Read again only for a new text (_takeParts). While it prints
        // (measured is not its text), a text grown only in its last lines,
        // after its blocks, keeps its parts, those lines in `_lastText`: its
        // tables and code blocks are not made again at each step. Their sizes
        // are not read again either, the card's taken from all of the reply.
        property var _parts: null
        property string _partsText: ""
        property string _lastText: ""
        function _takeParts() {
            if (text === _partsText) return
            var parts = MarkdownTable.parts(text)
            if (measured !== text && _sameBlocks(_parts, parts)) _parts[_parts.length - 1].text = parts[parts.length - 1].text
            else _parts = parts
            _lastText = parts && parts[parts.length - 1].text !== undefined ? parts[parts.length - 1].text : ""
            _partsText = text
            _pickedIn = null
            _pickedText = ""
        }
        // Whether parts `b` are parts `a` but for the text of their last.
        function _sameBlocks(a, b) {
            if (!a || !b || a.length !== b.length || a[a.length - 1].text === undefined || b[b.length - 1].text === undefined)
                return false
            for (var i = 0; i < a.length - 1; i++)
                if (JSON.stringify(a[i]) !== JSON.stringify(b[i])) return false
            return true
        }
        readonly property bool _hasLead: !_parts || _parts[0].text !== undefined
        readonly property var _rest: _parts ? _parts.slice(_hasLead ? 1 : 0) : []
        // A diagram's size comes as it is drawn: read again as a drawing ends,
        // anywhere, in a card with a diagram only.
        readonly property bool _hasDiagrams: _rest.some(function(p) { return view._isDiagram(p) })
        readonly property var _sizes: {
            if (_hasDiagrams) diagrams.revision
            return _parts ? view._sizesOf(_rest, mine) : []
        }
        // What its text needs on one line, each table's grid with its
        // columns as wide as their cells.
        readonly property real _textNeeds: {
            var most = _leadNeeds, sizes = measured === text ? _sizes : _measuredSizes
            for (var i = 0; i < sizes.length; i++) most = Math.max(most, sizes[i].width)
            return most
        }
        // What is selected in its text: in `body`; its text in parts, in the
        // one last picked in, each letting go of its selection as another
        // takes the keyboard (TextEdit.persistentSelection).
        readonly property string selectedText: _parts ? _pickedText : MarkdownTable.plain(body.selectedText)
        property string _pickedText: ""
        property Item _pickedIn: null
        function _picked(item) {
            if (item.selectedText !== "") {
                _pickedIn = item
                _pickedText = MarkdownTable.plain(item.selectedText)
            } else if (_pickedIn === item) {
                _pickedIn = null
                _pickedText = ""
            }
        }
        // A prompt sent that waits in the tool's queue: said so after its
        // label, quietly, by a clock; its card fading gently in and out for as
        // long as it waits, back to whole at once as it leaves it, dimmed and
        // still with Reduce Motion (view._still); and Send Now beside it, for
        // a tool with keys for it (AiCatalog.sendNowKeys).
        property bool queued: false
        // The card's opacity as it comes in (appear) and as it waits (pulse),
        // each running only then: with none waiting, nothing runs.
        property real _shown: 1
        property real _dim: 1
        SequentialAnimation on _dim {
            id: pulse
            running: bubble.queued && view.shown && !view._still
            loops: Animation.Infinite
            NumberAnimation { to: 0.55; duration: 800; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1; duration: 800; easing.type: Easing.InOutSine }
            onRunningChanged: if (!running) bubble._dim = 1
        }
        /// Whether it fades in and out now.
        readonly property bool pulsing: pulse.running
        // Not while a /compact runs: there is no turn to take it into, only
        // the compact, which its keys must not disturb (sendNow()).
        readonly property bool sendNowShown: queued && view._sendNowKeys !== "" && !view._compacting
        // Send Now left of the card, where the person's cards leave room,
        // unless the card as wide as it would be with Send Now not in it
        // leaves too little there: then inside it, before its label.
        readonly property real _plainWidth: _plainNeeds <= room ? _plainNeeds : Math.max(room, wants)
        readonly property real _plainNeeds: Math.max(labelRow.naturalPlain, _textNeeds) + 2 * view._textInset
        readonly property bool sendNowOutside: width - _plainWidth >= sendNowTool.full + cardTools.gap
        // A reply being read aloud now: a speaker after its label.
        readonly property bool reading: !mine && at >= 0 && replyAt >= 0 && speech.speakingId !== ""
                                        && speech.speakingId === view._speechIdOf(at, replyAt)
        // Its name while it is selected (view.selectedCard); "" for a card
        // that cannot be.
        readonly property string selectKey: at >= 0 && (mine || replyAt >= 0) ? view.cardKeyOf(at, replyAt)
                                            : mine && when > 0 ? view._sentKeyOf(when) : ""
        // Selected: its edge lit, its tools beside it.
        readonly property bool selected: selectKey !== "" && view.selectedCard === selectKey
        objectName: mine ? "repliesYou" : "repliesAnswer"
        width: parent ? parent.width : 0
        height: card.height
        // Its card's width (see readingColumn): what its text on one line, its
        // label and time and its Send Now need (`needs`) while that fits the
        // column (`room`); else the column's, or wider, up to `widest`, for a
        // line that should not wrap (`wants`). A table's grid is in what it
        // needs, not in what it wants: its cells wrap, and where even they are
        // too wide it scrolls inside the card (TablePart).
        readonly property real room: view._columnFor(feed)
        readonly property real widest: Math.max(room, feed * view._widestShare)
        // The width of the feed it is laid out for: its row's (laidFeed).
        property real feed: view._feedWidth
        property real wants: 0
        // What its width is chosen for: its text; while it prints, all of the
        // reply, so that it keeps one width as it prints.
        property string measured: text
        // While its text only grows (a reply read again as it is written), so
        // does its width, not jittering with each word; anything else chooses
        // it afresh. Measured again only for a new text or look
        // (view._measureKey): a pane being resized has every card choose
        // again.
        property real _rigid: 0
        // Its text's part of that, outside its code blocks.
        property real _rigidText: 0
        // What `body`'s text takes on one line (view._naturalWidth).
        property real _leadNeeds: 0
        property string _measuredText: ""
        property string _measuredFont: ""
        property string _bounds: ""
        readonly property var _wantsFrom: [text, measured, room, widest, view._measureKey]
        // Not again from inside itself: a new text's parts give new sizes at
        // once, which it reads after.
        property bool _choosing: false
        on_WantsFromChanged: if (!_choosing) _choose()
        // Its code blocks' sizes too: measured in their own font, which can
        // follow the cards' after this has chosen (a look's, a text size's).
        // Only for the text already chosen for: a new one's parts would change
        // these sizes again from inside their own change, a binding loop (as
        // they are first read, while the card is made); a new text has it
        // choose anyway (_wantsFrom, Component.onCompleted).
        // While it prints, its width is chosen from all of the reply's
        // sizes (_measuredSizes), not these.
        on_SizesChanged: if (!_choosing && measured === text && text === _measuredText) _choose()
        // The sizes of the blocks of what it is measured for, while that is
        // not its text.
        property var _measuredSizes: []
        function _choose() {
            _choosing = true
            _takeParts()
            var font = view._measureKey, bounds = room + " " + widest
            var grew = font === _measuredFont && bounds === _bounds
                       && measured.length > _measuredText.length && measured.startsWith(_measuredText)
            var parts = measured === text ? _parts : MarkdownTable.parts(measured)
            if (measured !== _measuredText || font !== _measuredFont) {
                _rigidText = view._rigidWidth(parts ? MarkdownTable.textOf(parts) : measured, mine)
                _leadNeeds = !parts ? view._naturalWidth(measured, mine)
                                    : parts[0].text !== undefined ? view._naturalWidth(parts[0].text, mine) : 0
                _measuredSizes = measured === text || !parts ? []
                                 : view._sizesOf(parts.slice(parts[0].text !== undefined ? 1 : 0), mine)
            }
            // A code block's lines do not wrap either.
            var code = 0, sizes = measured === text ? _sizes : _measuredSizes
            for (var i = 0; i < sizes.length; i++) if (sizes[i].code) code = Math.max(code, sizes[i].width)
            _rigid = Math.max(code, _rigidText)
            var chosen = Math.min(widest, Math.max(room, _rigid + 2 * view._textInset))
            wants = grew ? Math.max(wants, chosen) : chosen
            _measuredText = measured
            _measuredFont = font
            _bounds = bounds
            _choosing = false
        }
        Rectangle {
            id: card
            objectName: "repliesCard"
            readonly property real needs: Math.max(labelRow.natural, bubble._textNeeds) + 2 * view._textInset
            width: needs <= bubble.room ? needs : Math.max(bubble.room, bubble.wants)
            height: cardColumn.implicitHeight + 16
            x: bubble.mine ? bubble.width - width : 0
            opacity: bubble._shown * (!bubble.queued ? 1 : view._still ? 0.7 : bubble._dim)
            radius: 9
            color: bubble.mine ? view._mineCard : view._toolCard
            // Drawn inside its edge: a wider one moves nothing.
            border.width: bubble.selected ? 2 : 1
            border.color: flash.running || bubble.selected ? view._boxFocusEdge : bubble.mine ? view._mineEdge : view._toolEdge
            transform: Translate { id: rise }
            // A click selects the card (view.selectCard); a drag past the
            // system's threshold, which picks text, does not. Its text has a
            // handler of its own: one of the card's is given no press the
            // text has taken.
            TapHandler {
                longPressThreshold: 0
                onTapped: view.selectCard(bubble)
            }
            // Brought into sight from the pane's pins (seekPinned): its edge
            // lit a moment, which moves nothing.
            Timer { id: flash; interval: 1200 }
            Column {
                id: cardColumn
                x: view._textInset
                y: 8
                width: card.width - 2 * view._textInset
                spacing: 3
                // Its label, after its marks (a pin while it is pinned, a clock
                // while it waits in the queue, a speaker while it is read
                // aloud), and its time at the top right; neither is ever cut.
                // Where the two do not fit on a line, the label wraps beside
                // the time; where even a few of its letters would not, it goes
                // on its own lines under it.
                Item {
                    id: labelRow
                    readonly property real spacing: 4
                    readonly property real timeGap: 10
                    readonly property real markRoom: marks.width > 0 ? marks.width + spacing : 0
                    readonly property real timeRoom: timeText.visible ? timeText.width + timeGap : 0
                    // Send Now's, where it is inside the card.
                    readonly property real leadRoom: bubble.sendNowShown && !bubble.sendNowOutside
                                                     ? sendNowTool.inner + spacing : 0
                    // On one line, as wide as the card is when it has room;
                    // and so without Send Now in it.
                    readonly property real naturalPlain: markRoom + labelText.implicitWidth
                                                         + (timeText.visible ? timeGap + timeText.implicitWidth : 0)
                    readonly property real natural: leadRoom + naturalPlain
                    readonly property bool under: timeText.visible
                                                  && width - leadRoom - markRoom - timeRoom
                                                     < Math.min(labelText.implicitWidth, 6 * labelMetrics.averageCharacterWidth)
                    readonly property real labelY: under ? timeText.height : 0
                    width: parent.width
                    height: Math.max(labelY + labelText.height, timeText.visible ? timeText.height : 0)
                    FontMetrics {
                        id: labelMetrics
                        font: labelText.font
                    }
                    Row {
                        id: marks
                        x: labelRow.leadRoom
                        spacing: labelRow.spacing
                        // On the label's first line.
                        y: labelRow.labelY + Math.round((labelMetrics.height - height) / 2)
                        Image {
                            id: pinMark
                            objectName: "repliesPinMark"
                            visible: bubble.pinned
                            readonly property int _size: Math.round(labelText.font.pointSize)
                            source: visible ? "image://sfsymbol/pin.fill?size=" + _size + "&mono=1&color="
                                              + String(labelText.color).substring(1) : ""
                            sourceSize: Qt.size(_size * 2, _size * 2)
                            width: _size
                            height: _size
                            fillMode: Image.PreserveAspectFit
                            Accessible.role: Accessible.Graphic
                            Accessible.name: qsTr("Pinned")
                        }
                        Image {
                            id: clockMark
                            objectName: "repliesQueuedMark"
                            visible: bubble.queued
                            readonly property int _size: Math.round(labelText.font.pointSize)
                            source: visible ? "image://sfsymbol/clock?size=" + _size + "&mono=1&color="
                                              + String(labelText.color).substring(1) : ""
                            sourceSize: Qt.size(_size * 2, _size * 2)
                            width: _size
                            height: _size
                            fillMode: Image.PreserveAspectFit
                            // The label says it in words.
                            Accessible.ignored: true
                        }
                        Image {
                            id: readingMark
                            objectName: "repliesReadingMark"
                            visible: bubble.reading
                            readonly property int _size: Math.round(labelText.font.pointSize)
                            source: visible ? "image://sfsymbol/speaker.wave.2.fill?size=" + _size + "&mono=1&color="
                                              + String(labelText.color).substring(1) : ""
                            sourceSize: Qt.size(_size * 2, _size * 2)
                            width: _size
                            height: _size
                            fillMode: Image.PreserveAspectFit
                            Accessible.role: Accessible.Graphic
                            Accessible.name: qsTr("Being read aloud")
                        }
                    }
                    Text {
                        id: labelText
                        objectName: "repliesLabel"
                        x: labelRow.leadRoom + labelRow.markRoom
                        y: labelRow.labelY
                        width: Math.max(1, labelRow.width - x - (labelRow.under ? 0 : labelRow.timeRoom))
                        text: bubble.queued ? qsTr("%1 · Queued").arg(bubble.label) : bubble.label
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: bubble.mine ? view._mineDim : view._dimColor
                        font.family: view.fontFamily
                        font.pointSize: view._size(0.84)
                    }
                    Text {
                        id: timeText
                        objectName: "repliesTime"
                        anchors.right: parent.right
                        visible: text !== ""
                        // On one line; on two only in a card narrower than it.
                        width: Math.min(implicitWidth, labelRow.width)
                        text: view._timeOf(bubble.when, view._day)
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignRight
                        color: labelText.color
                        font: labelText.font
                    }
                }
                CardText {
                    id: body
                    owner: bubble
                    visible: bubble._hasLead
                    width: parent.width
                    written: !bubble._parts ? bubble.text : bubble._hasLead ? bubble._parts[0].text : ""
                }
                Repeater {
                    model: bubble._rest
                    delegate: Item {
                        id: part
                        required property var modelData
                        required property int index
                        readonly property bool isTable: modelData.head !== undefined
                        readonly property bool isCode: modelData.code !== undefined
                        readonly property bool isDiagram: view._isDiagram(modelData)
                        width: cardColumn.width
                        height: isTable ? (tableLoader.item ? tableLoader.item.height : 0)
                                        : isDiagram ? (diagramLoader.item ? diagramLoader.item.height : 0)
                                        : isCode ? (codeLoader.item ? codeLoader.item.height : 0) : partText.height
                        Loader {
                            id: tableLoader
                            active: part.isTable
                            sourceComponent: Component {
                                TablePart {
                                    table: part.modelData
                                    size: bubble._sizes[part.index]
                                    owner: bubble
                                    copyKey: bubble.selectKey === "" ? "" : bubble.selectKey + " code " + part.index
                                    colorKey: bubble.pinKey === "" ? "" : bubble.pinKey + " " + part.index
                                    room: part.width
                                }
                            }
                        }
                        Loader {
                            id: diagramLoader
                            active: part.isDiagram
                            sourceComponent: Component {
                                DiagramPart {
                                    block: part.modelData
                                    size: bubble._sizes[part.index]
                                    owner: bubble
                                    copyKey: bubble.selectKey === "" ? "" : bubble.selectKey + " code " + part.index
                                    colorKey: bubble.pinKey === "" ? "" : bubble.pinKey + " " + part.index
                                    room: part.width
                                }
                            }
                        }
                        Loader {
                            id: codeLoader
                            active: part.isCode && !part.isDiagram
                            sourceComponent: Component {
                                CodePart {
                                    block: part.modelData
                                    natural: bubble._sizes[part.index] ? bubble._sizes[part.index].width : 0
                                    owner: bubble
                                    copyKey: bubble.selectKey === "" ? "" : bubble.selectKey + " code " + part.index
                                    room: part.width
                                }
                            }
                        }
                        CardText {
                            id: partText
                            owner: bubble
                            visible: !part.isTable && !part.isCode
                            width: parent.width
                            written: part.isTable || part.isCode ? ""
                                     : part.index === bubble._rest.length - 1 ? bubble._lastText : part.modelData.text
                        }
                    }
                }
            }
            // Over the text, which a left press still goes to and selects.
            MouseArea {
                id: cardMenuArea
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onPressed: function(mouse) {
                    var at = mapToItem(view, mouse.x, mouse.y)
                    view.openCardMenu(bubble, at.x, at.y)
                    view._letGo(cardMenuArea)
                }
            }
        }
        // Its tools while it is selected: Copy, Translate, Read Aloud and Pin
        // or Unpin, as its menu has them, a prompt's Copy and Translate alone,
        // outside its edge from its top, a reply's right one, a prompt's left
        // one (the person's cards stand on the right), in as many columns as
        // keep them within its height, so that none stands by the card under
        // it; a prompt waiting in the queue's under its Send Now. Where the
        // feed has no room for them there, in a row over its label's line,
        // left of its time, as small as keeps them off its edge and its text,
        // on the card's own color so no letter shows between them. Shown,
        // they move nothing.
        Rectangle {
            visible: cardTools.visible && !cardTools.outside
            z: 1
            x: cardTools.x - 3
            y: cardTools.y
            width: cardTools.width + 6
            height: cardTools.height
            radius: 7
            color: card.color
        }
        Grid {
            id: cardTools
            objectName: "repliesCardTools"
            readonly property real gap: 6
            readonly property real full: sendButton.height
            // Send Now outside the card, the first place in their first
            // column kept for it (sendNowPlace).
            readonly property bool besideSendNow: bubble.sendNowShown && bubble.sendNowOutside
            readonly property int count: (besideSendNow ? 1 : 0) + 1 + (translateTool.visible ? 1 : 0)
                                         + (speakTool.visible ? 1 : 0) + (pinTool.visible ? 1 : 0)
            readonly property int fit: Math.max(1, Math.min(count, Math.floor((card.height + spacing) / (full + spacing))))
            // The feed's side included; on the right its scroll bar's 10 left
            // out.
            readonly property real room: bubble.mine ? card.x + view._side - gap
                                                     : bubble.width + view._side - card.x - card.width - gap - 10
            readonly property bool outside: Math.ceil(count / fit) * (full + spacing) - spacing <= room
            // Inside, from 3 down (past a lit edge's 2) to a point above
            // where its text starts, or, its time over its label, its label.
            readonly property real lineFoot: cardColumn.y + (labelRow.under ? labelRow.labelY
                                                                            : labelRow.height + cardColumn.spacing)
            readonly property real toolSize: outside ? full : Math.max(view._leastTool, Math.min(full, lineFoot - 4))
            visible: bubble.selected
            z: 1
            spacing: 3
            flow: Grid.TopToBottom
            rows: outside ? fit : 1
            // Left of a prompt, its first column the nearest it.
            layoutDirection: bubble.mine && outside ? Qt.RightToLeft : Qt.LeftToRight
            x: !outside ? Math.max(card.x + 5, card.x + card.width - view._textInset - labelRow.timeRoom - width)
                        : bubble.mine ? card.x - gap - width : card.x + card.width + gap
            y: outside ? 0 : 3
            Item {
                id: sendNowPlace
                visible: cardTools.besideSendNow && cardTools.outside
                width: cardTools.full
                height: cardTools.full
            }
            CardTool {
                id: copyTool
                objectName: "repliesToolCopy"
                height: cardTools.toolSize
                done: view.copiedCard !== "" && view.copiedCard === bubble.selectKey
                symbol: done ? "checkmark" : "doc.on.doc"
                on: done
                symbolOpacity: view._copyFading !== "" && view._copyFading === bubble.selectKey ? view._copyShown : 1
                tip: qsTr("Copy")
                doneTip: qsTr("Copied")
                tipLeft: bubble.mine
                onActivated: view.cardAction("copy", view._cardTarget(bubble))
            }
            CardTool {
                id: translateTool
                objectName: "repliesToolTranslate"
                height: cardTools.toolSize
                visible: !!view.translator && view.translator.available
                symbol: "translate"
                tip: qsTr("Translate")
                tipLeft: bubble.mine
                onActivated: {
                    var at = mapToItem(view, width / 2, height / 2)
                    view.cardAction("translate", view._cardTarget(bubble), at.x, at.y)
                }
            }
            CardTool {
                id: speakTool
                objectName: "repliesToolSpeak"
                height: cardTools.toolSize
                visible: !bubble.mine
                symbol: bubble.reading ? "stop.fill" : "speaker.wave.2"
                on: bubble.reading
                tip: bubble.reading ? qsTr("Stop Reading") : qsTr("Read Aloud")
                onActivated: view.readAloud(bubble)
            }
            CardTool {
                id: pinTool
                objectName: "repliesToolPin"
                height: cardTools.toolSize
                visible: !bubble.mine && bubble.pinKey !== ""
                symbol: bubble.pinned ? "pin.slash" : "pin"
                on: bubble.pinned
                tip: bubble.pinned ? qsTr("Unpin") : qsTr("Pin")
                onActivated: view.cardAction(bubble.pinned ? "unpin" : "pin", view._cardTarget(bubble))
            }
        }
        // Send Now (see sendNowOutside): level with the card's top outside
        // it, its words on its left, away from the card; inside, on the
        // label's first line. Not fading with the card.
        Item {
            visible: bubble.sendNowShown
            z: 1
            x: bubble.sendNowOutside ? card.x - cardTools.gap - width : card.x + view._textInset
            y: bubble.sendNowOutside ? 0 : cardColumn.y + labelRow.labelY + Math.round((labelMetrics.height - height) / 2)
            width: sendNowTool.width
            height: sendNowTool.height
            CardTool {
                id: sendNowTool
                objectName: "repliesSendNow"
                readonly property real full: sendButton.height
                readonly property real inner: Math.max(view._leastTool, Math.min(full, Math.ceil(labelMetrics.height) + 4))
                height: bubble.sendNowOutside ? full : inner
                color: hovered ? Qt.tint(card.color, Qt.rgba(view._boxText.r, view._boxText.g, view._boxText.b, 0.1))
                               : bubble.sendNowOutside ? view._toolCard : card.color
                symbol: "paperplane"
                // In the accent: the one thing to do about a prompt waiting.
                on: true
                tip: qsTr("Send Now (%1)").arg(view._keysName(view._sendNowKeys))
                tipLeft: true
                // Its words past the card's tools beside it, while they are.
                toolsLeft: cardTools.visible && sendNowPlace.visible ? cardTools.x - parent.x : 0
                onActivated: view.sendNow()
                Accessible.name: qsTr("Send Now")
                Accessible.description: qsTr("Have %1 take the prompts waiting in its queue now").arg(view.tool)
            }
        }
        function flashEdge() { flash.restart() }
        Component.onCompleted: {
            _choose()
            // New since the view opened: in from a little below.
            if (fresh) bubble.rise()
        }
        function rise() { if (view._moves()) appear.restart() }
        ParallelAnimation {
            id: appear
            NumberAnimation { target: bubble; property: "_shown"; from: 0; to: 1; duration: 240; easing.type: Easing.OutCubic }
            NumberAnimation { target: rise; property: "y"; from: 8; to: 0; duration: 240; easing.type: Easing.OutCubic }
        }
    }

    // A slash command the tool ran itself, and what it wrote back, once it
    // has (a menu of its closed, a dialog dismissed; none for a skill, which
    // goes on as a prompt): dim and small, as the tool's own lines are, at the
    // side of the person's prompts. A compact the tool did by itself, its line
    // no command's, is at the tool's side.
    component CommandCard: Rectangle {
        id: commandCard
        objectName: "repliesCommand"
        property string line
        property string output
        readonly property bool typed: line.charAt(0) === "/"
        x: typed && parent ? parent.width - width : 0
        width: Math.min(parent ? parent.width * 0.92 : 0, view.readingColumn,
                        Math.max(commandLine.implicitWidth, commandOutput.visible ? commandOutput.implicitWidth : 0) + 20)
        height: commandColumn.height + 10
        radius: 7
        color: view._chipColor
        border.width: 1
        border.color: view._chipEdge
        Column {
            id: commandColumn
            x: 10
            y: 5
            width: commandCard.width - 20
            spacing: 2
            Text {
                id: commandLine
                width: parent.width
                text: commandCard.line
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: view._dimColor
                font.family: view.fontFamily
                font.pointSize: view._size(0.88)
                font.weight: view._strong
            }
            Text {
                id: commandOutput
                objectName: "repliesCommandOutput"
                visible: text !== ""
                width: parent.width
                text: commandCard.output
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 6
                elide: Text.ElideRight
                color: view._faintColor
                font.family: view.fontFamily
                font.pointSize: view._size(0.84)
            }
        }
        Accessible.role: Accessible.StaticText
        Accessible.name: (typed ? qsTr("Command %1").arg(line) : line) + (output !== "" ? ": " + output : "")
    }

    // What the tool said on its way, between two of its cards: quiet lines on
    // the feed itself, the last few, and a line that shows those before them.
    component NotesPart: Column {
        id: notesPart
        objectName: "repliesNotes"
        // The notes, view._noteBreak between them; "" for none.
        property string notes
        property bool open: false
        readonly property var said: notes === "" ? [] : notes.split(view._noteBreak)
        // As many as show of more: one more is shown rather than hidden behind
        // a line as tall.
        readonly property int least: 4
        readonly property int hiddenCount: open || said.length <= least + 1 ? 0 : said.length - least
        readonly property bool folds: said.length > least + 1
        width: Math.min(parent ? parent.width : 0, view.readingColumn)
        spacing: 5
        function toggle() {
            // Those above come into sight where the person looks, not the end.
            if (!open) view.following = false
            open = !open
        }
        Text {
            objectName: "repliesNotesMore"
            visible: notesPart.folds
            x: view._textInset
            text: notesPart.open ? qsTr("Show fewer notes") : qsTr("Show %1 earlier notes").arg(notesPart.hiddenCount)
            textFormat: Text.PlainText
            color: moreMouse.containsMouse ? view._nowText : view._dimColor
            font.family: view.fontFamily
            font.pointSize: view._size(0.84)
            font.underline: moreMouse.containsMouse
            Accessible.role: Accessible.Button
            Accessible.name: text
            Accessible.onPressAction: notesPart.toggle()
            MouseArea {
                id: moreMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: notesPart.toggle()
            }
        }
        Repeater {
            model: notesPart.said.length - notesPart.hiddenCount
            delegate: Text {
                required property int index
                objectName: "repliesNote"
                x: view._textInset
                width: notesPart.width - 2 * view._textInset
                text: notesPart.said[notesPart.hiddenCount + index] || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: view._dimColor
                font.family: view.fontFamily
                font.pointSize: view._size(0.92)
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }
        }
    }

    // A prompt sent from the box (`prompts`): drawn by a Repeater above Now while
    // on its way, by one below it (`below`) while it waits in the queue.
    component SentCard: Item {
        id: sentCard
        required property string text
        required property bool queued
        required property real since
        property bool below: false
        width: parent ? parent.width : 0
        height: sentBubble.height
        visible: queued === below
        Bubble {
            id: sentBubble
            mine: true
            label: qsTr("You")
            text: prompts.unnumbered(sentCard.text)
            queued: sentCard.queued
            when: sentCard.since
            fresh: true
        }
    }

    Flickable {
        id: flick
        objectName: "repliesFeed"
        anchors.left: inside.left
        anchors.right: inside.right
        anchors.top: inside.top
        anchors.bottom: handsFreeLine.top
        anchors.bottomMargin: 6
        clip: true
        contentWidth: width
        contentHeight: feedColumn.y + feedColumn.height + 8
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {
            policy: ScrollBar.AsNeeded
            contentItem: Rectangle {
                implicitWidth: 8
                radius: 4
                color: view._scrollColor
            }
        }
        // Moved by anything but the view itself (_setY): by the person, who
        // wins over the view's own scrolling, and follows again once back at
        // the end. Not by the Flickable rounding it: as its contentHeight or
        // height changes it puts a contentY left between two pixels (the
        // scroll animation's, mid-way) on a whole one, before it says
        // contentHeightChanged (QQuickFlickablePrivate::fixup), so when the
        // feed has just grown past it, which stopped the following. That
        // moves it under a pixel, with no drag, flick, scroll bar or zoom.
        onContentYChanged: {
            var by = flick.contentY - view._seenY
            view._seenY = flick.contentY
            if (view._settingY) return
            if (Math.abs(by) < 1 && !flick.moving && !flick.ScrollBar.vertical.pressed && !view._zoomAnchor) return
            scrollAnimation.stop()
            view.following = view._atEnd()
        }
        onContentHeightChanged: {
            if (view._zoomAnchor) view._keepZoomAnchor()
            else if (view.following) view.scrollToEnd(view._loaded && !view._catchingUp)
        }
        onHeightChanged: {
            if (view._zoomAnchor) view._keepZoomAnchor()
            else if (view.following) view.scrollToEnd(false)
        }
        onMovementStarted: {
            scrollAnimation.stop()
            view._zoomAnchor = null
        }
        onMovementEnded: view._unshift()

        // A press between the replies gives the prompt box the keyboard, and
        // lets a reply selected go; a drag still scrolls.
        MouseArea {
            width: flick.width
            height: Math.max(flick.height, flick.contentHeight)
            onPressed: function(mouse) {
                view.selectCard(null)
                box.forceActiveFocus()
            }
        }

        Column {
            id: feedColumn
            x: view._side
            y: 14 + view._shift
            width: view._feedWidth
            spacing: 10
            onPositioningComplete: view._keepPin()

            Repeater {
                id: feedRepeater
                model: turns
                delegate: Item {
                    id: cardRow
                    required property real at
                    required property real replyAt
                    required property real when
                    required property bool mine
                    required property string sender
                    required property string text
                    required property bool woken
                    required property bool fresh
                    required property bool command
                    required property string output
                    required property bool note
                    // Whether it prints: its text then is what is printed of it.
                    readonly property bool printing: view._printKey !== "" && !mine && !command
                                                     && view._printKey === view.cardKeyOf(at, replyAt)
                    // The feed's width, which it and its card are laid out
                    // for; held a while after the pane moved, out of sight
                    // (view._holdOutOfSight).
                    property real laidFeed: view._feedWidth
                    width: laidFeed
                    height: note ? notesPart.height : command ? commandCard.height : cardBubble.height
                    visible: text !== ""
                    // A text only for a command: hidden, a reply's would still
                    // be laid out on its one line, at every width the feed takes.
                    CommandCard {
                        id: commandCard
                        visible: cardRow.command
                        line: cardRow.command ? cardRow.text : ""
                        output: cardRow.command && view._printKey === view._outputKeyOf(cardRow.at)
                                ? view._printShown : cardRow.output
                    }
                    NotesPart {
                        id: notesPart
                        visible: cardRow.note
                        notes: cardRow.note ? cardRow.text : ""
                    }
                    Bubble {
                        id: cardBubble
                        visible: !cardRow.command && !cardRow.note
                        feed: cardRow.laidFeed
                        mine: cardRow.mine
                        // A reply to something that came after the tool had
                        // answered, not to the prompt above.
                        label: cardRow.mine ? cardRow.sender
                                            : cardRow.woken ? qsTr("%1 · after a background event").arg(view.tool) : view.tool
                        text: cardRow.note ? "" : cardRow.printing ? view._printShown : cardRow.text
                        measured: cardRow.note ? "" : cardRow.text
                        fresh: cardRow.fresh
                        at: cardRow.at
                        replyAt: cardRow.replyAt
                        when: cardRow.when
                    }
                    readonly property alias bubble: cardBubble
                }
            }

            // Prompts sent, on their way to the tool.
            Repeater {
                model: prompts.model
                delegate: SentCard { }
            }

            // A question of the tool's waiting, in Now's place: what it asks
            // and its options, a button each, to answer it from here
            // (view.answerQuestion); the one the tool's pointer is on marked
            // as there (›), one that grants more than this once said so. It
            // takes the keyboard from the box with ↑ (view._cardKey).
            Rectangle {
                id: questionCard
                objectName: "repliesQuestion"
                readonly property var question: view.question
                readonly property var options: view._cardShown ? view.question.options : []
                readonly property bool ticks: ToolQuestion.ticks(question)
                readonly property int writeIn: ToolQuestion.writeIn(question)
                readonly property color words: view._waitText
                readonly property color dim: view._waitDim
                // Skip and Next where its hints name their keys; not while the
                // box takes the words of the answer.
                readonly property bool skips: view._skipKeys !== "" && !view._writingIn
                readonly property bool goesOn: ToolQuestion.goesOn(question) && !view._writingIn
                visible: view._cardShown && view.nowShown
                width: view.readingColumn
                height: cardColumn.height + 20
                radius: 9
                color: view._waitFill
                border.width: activeFocus ? 2 : 1
                border.color: activeFocus ? view._boxFocusEdge
                                          : Qt.rgba(view._waitColor.r, view._waitColor.g, view._waitColor.b, 0.3)
                activeFocusOnTab: visible
                Keys.onPressed: function(event) { event.accepted = view._cardKey(event) }
                // Hidden with the keyboard, its question gone, the box takes
                // it back, whether hiding it took its focus first or not; not
                // as the view itself hides.
                onVisibleChanged: if (!visible && activeFocus && view.visible) box.forceActiveFocus()
                onActiveFocusChanged: if (!activeFocus && !visible && view.visible) box.forceActiveFocus()
                Accessible.role: Accessible.Grouping
                Accessible.name: qsTr("%1 asks: %2").arg(view.tool).arg(question.text || "")
                Column {
                    id: cardColumn
                    x: 12
                    y: 10
                    width: parent.width - 24
                    spacing: 8
                    Text {
                        width: parent.width
                        text: qsTr("Waiting for you:") + " " + qsTr("%1 asks").arg(view.tool)
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: view._waitColor
                        font.family: view.fontFamily
                        font.pointSize: view._size(0.96)
                        font.weight: view._strong
                    }
                    // All of its words, out of sight: the height they have
                    // from the start as they print.
                    Text {
                        id: questionWhole
                        visible: false
                        width: parent.width
                        text: questionCard.question.text || ""
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        font.family: view.fontFamily
                        font.pointSize: view.textSize
                    }
                    // As the tool shows it over its list: its rows kept, a
                    // command's indent too.
                    Text {
                        objectName: "repliesQuestionText"
                        visible: questionWhole.text !== ""
                        width: parent.width
                        height: questionWhole.height
                        text: view._printKey === "question" ? view._printShown : questionWhole.text
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: questionCard.words
                        font.family: view.fontFamily
                        font.pointSize: view.textSize
                    }
                    Column {
                        width: parent.width
                        spacing: 4
                        Repeater {
                            model: questionCard.options
                            delegate: Rectangle {
                                id: optionButton
                                objectName: "repliesQuestionOption"
                                required property var modelData
                                required property int index
                                readonly property bool pointed: index === questionCard.question.pointed
                                readonly property bool lasting: ToolQuestion.lasting(modelData)
                                readonly property bool chosen: questionCard.activeFocus && index === view.cardAt
                                readonly property string title: modelData.title
                                width: parent.width
                                height: optionRow.height + 10
                                radius: 7
                                color: optionMouse.containsMouse && !view.answering
                                       ? Qt.rgba(questionCard.words.r, questionCard.words.g, questionCard.words.b, 0.1)
                                       : Qt.rgba(questionCard.words.r, questionCard.words.g, questionCard.words.b, 0.04)
                                border.width: chosen ? 2 : 1
                                border.color: chosen ? view._boxFocusEdge
                                                     : Qt.rgba(questionCard.words.r, questionCard.words.g, questionCard.words.b, 0.16)
                                opacity: view.answering ? 0.6 : 1
                                Row {
                                    id: optionRow
                                    x: 8
                                    y: 5
                                    spacing: 6
                                    // The tool's pointer, where it is now.
                                    Text {
                                        width: pointerMetrics.width
                                        text: optionButton.pointed ? "\u203a" : ""
                                        textFormat: Text.PlainText
                                        color: view._waitColor
                                        font.family: view.fontFamily
                                        font.pointSize: view.textSize
                                        font.weight: view._strong
                                        TextMetrics {
                                            id: pointerMetrics
                                            font.family: view.fontFamily
                                            font.pointSize: view.textSize
                                            text: "\u203a"
                                        }
                                    }
                                    Text {
                                        id: optionMark
                                        text: optionButton.modelData.checked !== undefined
                                              ? (optionButton.modelData.checked ? "\u2611" : "\u2610")
                                              : optionButton.modelData.number > 0 ? optionButton.modelData.number + "." : "\u2022"
                                        textFormat: Text.PlainText
                                        color: questionCard.dim
                                        font.family: view.fontFamily
                                        font.pointSize: view.textSize
                                    }
                                    Column {
                                        width: optionButton.width - 16 - pointerMetrics.width - optionMark.implicitWidth - 2 * optionRow.spacing
                                        spacing: 2
                                        Text {
                                            width: parent.width
                                            text: optionButton.title
                                            textFormat: Text.PlainText
                                            wrapMode: Text.Wrap
                                            color: questionCard.words
                                            font.family: view.fontFamily
                                            font.pointSize: view.textSize
                                            font.weight: optionButton.pointed ? view._strong : Font.Normal
                                        }
                                        Text {
                                            visible: text !== ""
                                            width: parent.width
                                            text: optionButton.modelData.note
                                            textFormat: Text.PlainText
                                            wrapMode: Text.Wrap
                                            color: questionCard.dim
                                            font.family: view.fontFamily
                                            font.pointSize: view._size(0.9)
                                        }
                                        Text {
                                            visible: optionButton.lasting
                                            width: parent.width
                                            text: qsTr("Grants more than this once")
                                            textFormat: Text.PlainText
                                            wrapMode: Text.Wrap
                                            color: view._waitColor
                                            font.family: view.fontFamily
                                            font.pointSize: view._size(0.84)
                                        }
                                        Text {
                                            visible: optionButton.index === questionCard.writeIn && !questionCard.ticks
                                            width: parent.width
                                            text: view._writingIn ? qsTr("Type your answer in the box below, then Return")
                                                                  : qsTr("Your own words, typed in the box below")
                                            textFormat: Text.PlainText
                                            wrapMode: Text.Wrap
                                            color: questionCard.dim
                                            font.family: view.fontFamily
                                            font.pointSize: view._size(0.84)
                                        }
                                    }
                                }
                                MouseArea {
                                    id: optionMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: !view.answering
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: view.answerQuestion(optionButton.index)
                                }
                                Accessible.role: Accessible.Button
                                Accessible.name: title + (modelData.note !== "" ? ", " + modelData.note : "")
                                                 + (lasting ? ", " + qsTr("grants more than this once") : "")
                                Accessible.onPressAction: if (!view.answering) view.answerQuestion(index)
                            }
                        }
                    }
                    Flow {
                        width: parent.width
                        spacing: 8
                        visible: questionCard.skips || questionCard.goesOn || cardNote.text !== ""
                        NoticeButton {
                            id: skipButton
                            objectName: "repliesQuestionSkip"
                            visible: questionCard.skips
                            enabled: !view.answering
                            // Escape skips it here, whatever key the tool takes.
                            label: ToolQuestion.skipWord(questionCard.question) + " (esc)"
                            onActivated: view.skipQuestion()
                        }
                        NoticeButton {
                            id: nextButton
                            objectName: "repliesQuestionNext"
                            visible: questionCard.goesOn
                            enabled: !view.answering
                            label: qsTr("Next \u2192")
                            onActivated: view.goOn()
                        }
                        Text {
                            id: cardNote
                            objectName: "repliesQuestionNote"
                            text: view.answering ? qsTr("Answering…") : view.answerNote
                            textFormat: Text.PlainText
                            color: view.answering ? questionCard.dim : view._waitColor
                            font.family: view.fontFamily
                            font.pointSize: view._size(0.86)
                            height: skipButton.height
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
            }

            // Codex's question kept closed under its queued inputs while it
            // works on ("? 1 question", "⇧← to answer"), which takes prompts
            // meanwhile: opened from here (view.openQuestion), the card then
            // showing it.
            Rectangle {
                id: closedQuestion
                objectName: "repliesQuestionClosed"
                readonly property int count: view.question.closed || 0
                visible: count > 0 && !!view.terminal && view.terminal.aiRunning
                width: view.readingColumn
                height: closedRow.height + 12
                radius: 9
                color: view._waitFill
                border.width: 1
                border.color: Qt.rgba(view._waitColor.r, view._waitColor.g, view._waitColor.b, 0.3)
                Flow {
                    id: closedRow
                    x: 11
                    y: 6
                    width: view.readingColumn - 22
                    spacing: 8
                    Text {
                        height: showButton.height
                        verticalAlignment: Text.AlignVCenter
                        text: closedQuestion.count === 1 ? qsTr("%1 has a question for you").arg(view.tool)
                                                         : qsTr("%1 has %2 questions for you").arg(view.tool).arg(closedQuestion.count)
                        textFormat: Text.PlainText
                        color: view._waitColor
                        font.family: view.fontFamily
                        font.pointSize: view._size(0.96)
                    }
                    NoticeButton {
                        id: showButton
                        objectName: "repliesQuestionOpen"
                        enabled: !view.answering
                        label: qsTr("Show it")
                        onActivated: view.openQuestion()
                    }
                    Text {
                        visible: text !== ""
                        height: showButton.height
                        verticalAlignment: Text.AlignVCenter
                        text: view.answering ? qsTr("Opening…") : view.answerNote
                        textFormat: Text.PlainText
                        color: view._waitColor
                        font.family: view.fontFamily
                        font.pointSize: view._size(0.86)
                    }
                }
            }

            // Now: what the tool says on its way, updated in place; or that it
            // waits for the person, where the question card can't show what
            // it asks.
            Rectangle {
                id: nowLine
                objectName: "repliesNow"
                readonly property string text: view.paused
                                                ? qsTr("Waiting for you:") + " " + view._pausedWords
                                                : qsTr("Now:") + " " + view._nowWords
                readonly property color tone: view.paused ? view._waitColor : view._workColor
                // How long the tool has worked (view._startClock); not while
                // it waits for the person.
                readonly property string elapsed: view.paused ? "" : view._elapsedOf(view._nowElapsed)
                readonly property bool ticking: nowClock.running
                // The spinner, as tall as about the line's letters.
                readonly property int spin: Math.max(11, Math.round(view._size(0.96) * 0.75))
                visible: view.nowShown && (view._nowDue || view.paused) && !questionCard.visible
                width: Math.min(view.readingColumn, nowRow.implicitWidth + 22)
                height: nowRow.height + 12
                radius: 9
                color: view.paused ? view._waitFill : view._nowFill
                border.width: 1
                border.color: Qt.rgba(tone.r, tone.g, tone.b, view.paused ? 0.3 : 0.2)
                // Its time to VoiceOver by the minute (_spokenElapsed).
                Accessible.role: Accessible.StaticText
                Accessible.name: elapsed === "" ? text : text + ", " + view._spokenElapsed(view._nowElapsed)
                // Once a second, only while it is shown; the one clock of the
                // view's.
                Timer {
                    id: nowClock
                    interval: 1000
                    repeat: true
                    running: view.shown && view.nowShown && !view.paused
                    onTriggered: {
                        view._nowElapsed = Date.now() - view._nowFrom
                        interval = 1000
                    }
                }
                Row {
                    id: nowRow
                    x: 11
                    y: 6
                    spacing: 8
                    Item {
                        width: nowLine.spin
                        height: nowLine.spin
                        anchors.verticalCenter: parent.verticalCenter
                        Canvas {
                            id: spinner
                            anchors.fill: parent
                            readonly property color tone: nowLine.tone
                            readonly property bool paused: view.paused
                            onToneChanged: requestPaint()
                            onPausedChanged: requestPaint()
                            onWidthChanged: requestPaint()
                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.reset()
                                var c = tone, r = width / 2 - 0.8
                                ctx.lineWidth = 1.6
                                ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, paused ? 0.8 : 0.25)
                                ctx.beginPath()
                                ctx.arc(width / 2, height / 2, r, 0, 2 * Math.PI)
                                ctx.stroke()
                                if (paused) return
                                ctx.strokeStyle = c
                                ctx.beginPath()
                                ctx.arc(width / 2, height / 2, r, -0.75 * Math.PI, -0.25 * Math.PI)
                                ctx.stroke()
                            }
                            RotationAnimator on rotation {
                                from: 0
                                to: 360
                                duration: 900
                                loops: Animation.Infinite
                                running: nowLine.visible && !view.paused && !view._still
                            }
                        }
                    }
                    Row {
                        id: nowWords
                        spacing: 4
                        anchors.verticalCenter: parent.verticalCenter
                        transform: Translate { id: nowRise }
                        Text {
                            id: nowHead
                            text: view.paused ? qsTr("Waiting for you:") : qsTr("Now:")
                            textFormat: Text.PlainText
                            color: view.paused ? view._waitColor : view._dimColor
                            font.family: view.fontFamily
                            font.pointSize: view._size(0.96)
                            font.weight: view._strong
                        }
                        // All of its words, out of sight: the size the line
                        // has from the start as they print.
                        Text {
                            id: nowWhole
                            visible: false
                            readonly property real room: view.readingColumn - 22 - nowLine.spin - 8 - nowHead.implicitWidth - 4
                                                         - (nowElapsed.visible ? nowElapsed.implicitWidth + nowWords.spacing : 0)
                            width: Math.min(implicitWidth, room)
                            text: view.paused ? view._pausedWords : view._nowWords
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            font.family: view.fontFamily
                            font.pointSize: view._size(0.96)
                            onTextChanged: if (nowLine.visible && view._moves()) nowChange.restart()
                        }
                        Text {
                            objectName: "repliesNowWords"
                            width: nowWhole.width
                            height: nowWhole.height
                            text: view._printKey === "now" ? view._printShown : nowWhole.text
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: view.paused ? view._waitColor : view._nowText
                            font: nowWhole.font
                        }
                        // As a card's time is, on the first line's
                        // baseline, set off from words that may end in a
                        // number; its digits all as wide, so that the line
                        // does not move as they go.
                        Text {
                            id: nowElapsed
                            objectName: "repliesNowElapsed"
                            visible: nowLine.elapsed !== ""
                            anchors.baseline: nowHead.baseline
                            text: "· " + nowLine.elapsed
                            textFormat: Text.PlainText
                            color: view._dimColor
                            font.family: view.fontFamily
                            font.pointSize: view._size(0.84)
                            font.features: ({ "tnum": 1 })
                        }
                    }
                }
                ParallelAnimation {
                    id: nowChange
                    NumberAnimation { target: nowWords; property: "opacity"; from: 0; to: 1; duration: 200; easing.type: Easing.OutCubic }
                    NumberAnimation { target: nowRise; property: "y"; from: 4; to: 0; duration: 200; easing.type: Easing.OutCubic }
                }
            }

            // In Now's place while the tool waits only for work of its own in
            // the background (view.waitingShown).
            Rectangle {
                id: waitingLine
                objectName: "repliesWaiting"
                readonly property string text: view._waitingWords
                visible: view.waitingShown
                width: Math.min(view.readingColumn, waitingText.implicitWidth + 22)
                height: waitingText.height + 12
                radius: 9
                color: view._toolCard
                border.width: 1
                border.color: Qt.rgba(view._dimColor.r, view._dimColor.g, view._dimColor.b, 0.2)
                Accessible.role: Accessible.StaticText
                Accessible.name: text
                Column {
                    id: waitingText
                    x: 11
                    y: 6
                    Repeater {
                        model: waitingLine.text.split("\n")
                        Text {
                            required property string modelData
                            width: Math.min(implicitWidth, view.readingColumn - 22)
                            text: modelData
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: view._dimColor
                            font.family: view.fontFamily
                            font.pointSize: view._size(0.96)
                        }
                    }
                }
            }

            // Prompts sent that wait in the tool's queue, after the turn it
            // works on.
            Repeater {
                model: prompts.model
                delegate: SentCard { below: true }
            }

            Rectangle {
                objectName: "repliesEmpty"
                readonly property string text: emptyText.text
                visible: turns.count === 0 && prompts.model.count === 0 && !view.nowShown
                width: emptyText.implicitWidth + 18
                height: emptyText.implicitHeight + 6
                radius: 7
                color: view._chipColor
                border.width: 1
                border.color: view._chipEdge
                Text {
                    id: emptyText
                    anchors.centerIn: parent
                    text: qsTr("No turns yet. Type below to start.")
                    textFormat: Text.PlainText
                    color: view._dimColor
                    font.family: view.fontFamily
                    font.pointSize: view._size(0.88)
                }
            }
        }
    }

    // ---- following the newest

    // The view scrolls itself through _autoY: what that does to contentY is
    // not the person's.
    property bool _settingY: false
    property real _autoY: 0
    // contentY as onContentYChanged last saw it, for how far it moved.
    property real _seenY: 0
    on_AutoYChanged: _setY(_autoY)
    function _setY(y) {
        _settingY = true
        flick.contentY = y
        _settingY = false
    }
    function _atEnd() { return flick.contentY >= flick.contentHeight - flick.height - 4 }
    // Where the person zooms, at (x, y) of the view (a pinch's fingers, the
    // pointer), or the top of the feed as its cards are laid out anew after
    // its pane moved (_layoutWidth), kept there as the text grows or shrinks:
    // the card there, or the one above a gap, and how far down it, put back
    // at that height of the feed each time the feed is laid out anew (flick's
    // onContentHeightChanged), its cards wrapping again, until a moment after
    // the last step (zoomAnchorTimer) or the person scrolls. The scroll that
    // takes is the person's: it follows the end again only from there.
    // {card, at, y}; null for none.
    property var _zoomAnchor: null
    function _anchorZoomAt(x, y) {
        zoomAnchorTimer.restart()
        if (_zoomAnchor) return
        var fy = Math.max(0, Math.min(flick.height, mapToItem(flick, x, y).y))
        var cy = flick.contentY + fy - feedColumn.y
        var card = null
        for (var i = 0; i < feedColumn.children.length; i++) {
            var c = feedColumn.children[i]
            if (!c.visible || c.height <= 0) continue
            if (card && c.y > cy) break
            card = c
        }
        if (card) _zoomAnchor = { card: card, at: (cy - card.y) / card.height, y: fy }
    }
    function _keepZoomAnchor() {
        var a = _zoomAnchor
        // A card gone reads as null.
        if (!a.card) {
            _zoomAnchor = null
            return
        }
        scrollAnimation.stop()
        var to = feedColumn.y + a.card.y + a.at * a.card.height - a.y
        flick.contentY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), to))
    }
    Timer {
        id: zoomAnchorTimer
        interval: 400
        onTriggered: view._zoomAnchor = null
    }
    function scrollToEnd(animated) {
        scrollAnimation.stop()
        var to = Math.max(0, flick.contentHeight - flick.height)
        following = true
        if (!animated || !_moves()) {
            _setY(to)
            return
        }
        scrollAnimation.from = flick.contentY
        scrollAnimation.to = to
        scrollAnimation.start()
    }
    NumberAnimation {
        id: scrollAnimation
        target: view
        property: "_autoY"
        duration: 240
        easing.type: Easing.OutCubic
        // What came meanwhile, in sight too.
        onFinished: view.scrollToEnd(false)
    }

    Rectangle {
        id: jump
        objectName: "repliesJump"
        visible: !view.following && flick.contentHeight > flick.height
        anchors.horizontalCenter: flick.horizontalCenter
        anchors.bottom: flick.bottom
        anchors.bottomMargin: 8
        width: jumpText.implicitWidth + 24
        height: Math.max(26, Math.ceil(jumpText.implicitHeight) + 8)
        radius: height / 2
        color: jumpMouse.containsMouse ? view._jumpHover : view._jumpColor
        border.width: 1
        border.color: view._jumpEdge
        Text {
            id: jumpText
            anchors.centerIn: parent
            text: qsTr("↓ Jump to latest")
            textFormat: Text.PlainText
            color: view._jumpText
            font.family: view.fontFamily
            font.pointSize: view._size(0.92)
            font.weight: view._strong
        }
        MouseArea {
            id: jumpMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                view.following = true
                view.scrollToEnd(true)
            }
        }
        Accessible.role: Accessible.Button
        Accessible.name: jumpText.text
    }

    // The list of slash commands (pickCommand), over the replies above the
    // box: up to seven rows, then scrolling; a row a command, its name and
    // what may follow it, what it does, and on the right where it comes
    // from, or that it opens a menu in the terminal. A click picks one as
    // Return does.
    Rectangle {
        id: slashFrame
        objectName: "repliesSlash"
        visible: view.slashShown
        z: 2
        anchors.left: promptArea.left
        anchors.right: promptArea.right
        anchors.bottom: handsFreeLine.top
        anchors.bottomMargin: 6
        readonly property real rowHeight: slashMeasure.implicitHeight + 10
        height: Math.min(7, view.slashMatches.length) * rowHeight + 8
        radius: 10
        color: view._boxColor
        border.width: 1
        border.color: view._boxEdge
        Text {
            id: slashMeasure
            visible: false
            text: "/"
            font.family: view.fontFamily
            font.pointSize: view._size(0.92)
        }
        ListView {
            id: slashList
            objectName: "repliesSlashList"
            anchors.fill: parent
            anchors.margins: 4
            clip: true
            model: view.slashMatches
            currentIndex: view.slashAt
            boundsBehavior: Flickable.StopAtBounds
            delegate: Rectangle {
                id: slashRow
                objectName: "repliesSlashRow"
                required property var modelData
                required property int index
                readonly property string name: modelData.name
                readonly property bool marked: index === view.slashAt
                readonly property string tag: modelData.opens ? qsTr("opens in terminal")
                                              : modelData.from === "project" ? qsTr("project")
                                              : modelData.from === "personal" ? qsTr("personal")
                                              : modelData.from || ""
                width: slashList.width
                height: slashFrame.rowHeight
                radius: 6
                color: marked ? view._sendColor : rowMouse.containsMouse ? view._chipColor : "transparent"
                Text {
                    id: slashName
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, parent.width * 0.45)
                    elide: Text.ElideRight
                    text: "/" + slashRow.name + (slashRow.modelData.hint ? " " + slashRow.modelData.hint : "")
                    textFormat: Text.PlainText
                    color: slashRow.marked ? view._sendText : view._boxText
                    font.family: view.fontFamily
                    font.pointSize: view._size(0.92)
                    font.weight: view._strong
                }
                Text {
                    id: slashTag
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    visible: slashRow.tag !== ""
                    text: slashRow.tag
                    textFormat: Text.PlainText
                    color: view._faintColor
                    font.family: view.fontFamily
                    font.pointSize: view._size(0.8)
                }
                Text {
                    anchors.left: slashName.right
                    anchors.leftMargin: 10
                    anchors.right: slashTag.visible ? slashTag.left : parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    text: slashRow.modelData.about || ""
                    textFormat: Text.PlainText
                    color: view._dimColor
                    font.family: view.fontFamily
                    font.pointSize: view._size(0.86)
                }
                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        view.slashAt = slashRow.index
                        view.pickCommand(slashRow.index, true)
                    }
                }
                Accessible.role: Accessible.ListItem
                Accessible.name: "/" + name + (modelData.about ? ", " + modelData.about : "") + (tag !== "" ? ", " + tag : "")
                Accessible.selected: marked
            }
        }
        Accessible.role: Accessible.List
        Accessible.name: qsTr("Commands")
    }

    // The tool's footer (footer), under the box; the list of its agents,
    // when open, above its line. ↓ on the box's last line gives it the
    // keyboard (box), ↑ or Escape gives it back.
    FocusScope {
        id: captionArea
        objectName: "repliesCaption"
        visible: view.captionShown
        anchors.left: promptArea.left
        anchors.right: promptArea.right
        anchors.leftMargin: view._textInset
        anchors.rightMargin: 8
        anchors.bottom: inside.bottom
        anchors.bottomMargin: 6
        // Laid out by hand, not by a Column or a Row: their sizes come a frame
        // after what is in them shows, and the box above moves by this
        // height.
        readonly property real rowHeight: Math.ceil(captionOpen.implicitHeight)
        readonly property int _rows: view.footerOpen && view.footer ? view.footer.agents.length : 0
        height: (_rows + 1) * rowHeight + _rows * 2
        activeFocusOnTab: view._captionOpens
        readonly property string text: [view.caption.work, view.caption.left].filter(function(part) { return part !== "" }).join(" \u00b7 ")
        function toggle() { if (view._captionOpens) view.footerOpen = !view.footerOpen }
        Repeater {
            model: captionArea._rows > 0 ? view.footer.agents : []
            delegate: Text {
                objectName: "repliesCaptionAgent"
                required property var modelData
                required property int index
                y: index * (captionArea.rowHeight + 2)
                width: captionArea.width
                elide: Text.ElideRight
                text: modelData.name + (modelData.doing !== "" ? ": " + modelData.doing : "")
                      + (modelData.took !== "" ? " \u2014 " + modelData.took : "")
                textFormat: Text.PlainText
                color: view._dimColor
                font.family: view.fontFamily
                font.pointSize: view._size(0.8)
            }
        }
        Item {
            id: captionLine
            y: captionArea.height - height
            width: parent.width
            height: captionArea.rowHeight
            Text {
                id: captionOpen
                visible: view._captionOpens
                text: view.footerOpen ? "\u25be " : "\u25b8 "
                color: view._faintColor
                font.family: view.fontFamily
                font.pointSize: view._size(0.8)
            }
            Text {
                id: captionWork
                objectName: "repliesCaptionWork"
                visible: text !== ""
                x: captionOpen.visible ? captionOpen.implicitWidth : 0
                width: Math.min(implicitWidth, captionLine.width - x - (captionDot.visible ? captionDot.implicitWidth : 0)
                                - (captionLeft.visible ? captionLeft.implicitWidth : 0))
                elide: Text.ElideRight
                text: view.caption.work
                textFormat: Text.PlainText
                color: view._faintColor
                font.family: view.fontFamily
                font.pointSize: view._size(0.8)
            }
            Text {
                id: captionDot
                visible: captionWork.visible && captionLeft.visible
                x: captionWork.x + captionWork.width
                text: " \u00b7 "
                color: view._faintColor
                font.family: view.fontFamily
                font.pointSize: view._size(0.8)
            }
            Text {
                id: captionLeft
                objectName: "repliesCaptionLeft"
                visible: text !== ""
                x: captionDot.visible ? captionDot.x + captionDot.implicitWidth : captionWork.x + (captionWork.visible ? captionWork.width : 0)
                text: view.caption.left
                textFormat: Text.PlainText
                color: view.captionLow ? view._waitColor : view._faintColor
                font.family: view.fontFamily
                font.pointSize: view._size(0.8)
            }
        }
        Rectangle {
            visible: captionArea.activeFocus
            anchors.fill: parent
            anchors.margins: -3
            radius: 4
            color: "transparent"
            border.width: 1
            border.color: view._boxFocusEdge
        }
        MouseArea {
            anchors.fill: parent
            enabled: view._captionOpens
            cursorShape: Qt.PointingHandCursor
            onClicked: captionArea.toggle()
        }
        Keys.onReturnPressed: toggle()
        Keys.onEnterPressed: toggle()
        Keys.onSpacePressed: toggle()
        // Back to the box, which ↓ came from.
        Keys.onEscapePressed: box.forceActiveFocus()
        Keys.onUpPressed: box.forceActiveFocus()
        Accessible.role: view._captionOpens ? Accessible.Button : Accessible.StaticText
        Accessible.name: text
        Accessible.description: view._captionOpens ? (view.footerOpen ? qsTr("Hide the agents") : qsTr("Show the agents")) : ""
        Accessible.onPressAction: toggle()
    }

    // ---- the prompt box

    // A button of the box's before Send: a glyph (an SF Symbol) on a square
    // of Send's height, in `tint` while `on`, dim otherwise.
    component BoxButton: Rectangle {
        id: boxButton
        property string symbol: ""
        property bool on: false
        property color tint: view._boxFocusEdge
        /// Its symbol's color while not `on`.
        property color symbolColor: view._dimColor
        property string tip: ""
        /// Its words come over it; not for one with its own beside it.
        property bool tipOver: true
        signal activated()
        /// It has a menu, which a press held or a right click asks for.
        property bool hasMenu: false
        signal menuWanted()
        readonly property bool hovered: buttonMouse.containsMouse
        width: height
        height: sendButton.height
        radius: 7
        color: buttonMouse.containsMouse && enabled ? Qt.rgba(view._boxText.r, view._boxText.g, view._boxText.b, 0.1)
                                                    : "transparent"
        opacity: enabled ? 1 : 0.4
        // Its symbol's, as it changes (Copy's checkmark, view.copiedCard).
        property real symbolOpacity: 1
        Image {
            readonly property int _size: Math.round(view._size(1))
            anchors.centerIn: parent
            opacity: boxButton.symbolOpacity
            source: "image://sfsymbol/" + boxButton.symbol + "?size=" + _size + "&mono=1&color="
                    + String(boxButton.on ? boxButton.tint : boxButton.symbolColor).substring(1)
            sourceSize: Qt.size(_size * 2, _size * 2)
            width: _size
            height: _size
            fillMode: Image.PreserveAspectFit
        }
        MouseArea {
            id: buttonMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: boxButton.enabled
            acceptedButtons: boxButton.hasMenu ? Qt.LeftButton | Qt.RightButton : Qt.LeftButton
            cursorShape: Qt.PointingHandCursor
            onClicked: boxButton.activated()
            onPressed: function(mouse) { if (mouse.button === Qt.RightButton) _askMenu() }
            // Not taken by a button with no menu, which is clicked as it is
            // let go.
            onPressAndHold: function(mouse) {
                mouse.accepted = boxButton.hasMenu
                if (boxButton.hasMenu) _askMenu()
            }
            function _askMenu() {
                boxButton.menuWanted()
                view._letGo(buttonMouse)
            }
        }
        StyledToolTip {
            objectName: boxButton.tipOver ? "repliesToolTip" : ""
            visible: boxButton.tipOver && buttonMouse.containsMouse && boxButton.tip !== ""
            delay: 600
            text: boxButton.tip
        }
        Accessible.role: Accessible.Button
        Accessible.onPressAction: if (enabled) activated()
    }

    // In a card's text (a TextEdit): the card's click (Bubble's
    // TapHandler), which only watches, the text still picking, and what is
    // clickable in it opened as in the terminal (_textTapped). Given the
    // press before the text, as the text's own.
    component TextTap: TapHandler {
        // Its card (a Bubble).
        property Item owner: null
        longPressThreshold: 0
        onTapped: function(eventPoint, button) {
            view.selectCard(owner)
            view._textTapped(parent, eventPoint.position, point.modifiers, tapCount)
        }
    }
    // In a card's text: what is clickable under the pointer, as in the
    // terminal (_textHovered).
    component TextHover: HoverHandler {
        cursorShape: view._hover && view._hover.edit === parent ? Qt.PointingHandCursor : undefined
        onPointChanged: if (hovered) view._textHovered(parent, point.position.x, point.position.y, point.modifiers, true)
        onHoveredChanged: if (!hovered) view._textHovered(parent, 0, 0, 0, false)
    }

    // A card's text (Bubble's `body`), or a part of it between its tables
    // and code blocks: `written`, or with code spans or, in a reply, styles,
    // rich text that draws them (_richOf), its text then read by getText()
    // and MarkdownTable.plain(), `text` being its HTML. What is clickable
    // in it opens as in the terminal (TextTap).
    component CardText: TextEdit {
        id: cardText
        objectName: "repliesBody"
        // Its card (a Bubble).
        property Item owner: null
        property string written
        readonly property string _rich: view._richOf(written, owner && owner.mine)
        text: _rich !== "" ? _rich : written
        textFormat: _rich !== "" ? TextEdit.RichText : TextEdit.PlainText
        wrapMode: TextEdit.Wrap
        readOnly: true
        selectByMouse: true
        color: owner && owner.mine ? view._mineText : view._toolText
        selectionColor: view._selection
        selectedTextColor: view._selectedText
        font.family: view.fontFamily
        font.pointSize: view.textSize
        // A text in parts is picked from as one (Bubble._picked).
        onSelectedTextChanged: if (owner && owner._parts) owner._picked(cardText)
        TextTap { owner: cardText.owner }
        TextHover {}
    }

    // A part of a card's text drawn on a panel of its own, its tools over it
    // (PartHead): a diagram (DiagramPart) or a table (TablePart). Copy gives
    // the picture of it shown; where it is drawn in tones of the text,
    // Color too, on or off: on, it shows as a pane of Cupertino Color
    // does.
    component ColorPart: Item {
        id: colorPart
        /// Its card (a Bubble), and its name among what says "Copied"
        /// (view.copiedCard); "" for none.
        property Item owner: null
        property string copyKey: ""
        property real room: 0
        // Its picture or its text copied, by Copy or the card's menu.
        readonly property bool copied: copyKey !== "" && view.copiedCard === copyKey
        /// Its name among the pane's parts shown in color (view._colorParts):
        /// its card's pin key and its place in the card; "" in a prompt sent
        /// whose turn is not read yet, which keeps its choice itself.
        property string colorKey: ""
        property bool _ownColor: false
        /// Color on: kept with the pane for as long as the
        /// app runs, through a change of profile too.
        readonly property bool colorChosen: colorKey !== "" ? view._colorParts[colorKey] === true : _ownColor
        function chooseColor(on) {
            if (colorKey !== "") view.showInColor(colorKey, on)
            else _ownColor = on
        }
        /// Color offered: where it is drawn in tones of the text
        /// (view._diagramsMono); a profile of colors draws it in color.
        readonly property bool offersColor: view._partsOfferColor
        // Shown in Cupertino Color's (view._colorLook), which its panel takes
        // on too, not in the pane's own.
        property bool _shownColor: false
        readonly property var _look: _shownColor ? view._colorLook : null
        readonly property bool _mine: !!owner && owner.mine
        function _textIn(look) { return look ? (_mine ? look.mineText : look.toolText) : (_mine ? view._mineText : view._toolText) }
        function _cardIn(look) { return look ? (_mine ? look.mineCard : look.toolCard) : (_mine ? view._mineCard : view._toolCard) }
        readonly property color textColor: _textIn(_look)
        readonly property color _cardColor: _cardIn(_look)
        readonly property color panelColor: Utils.mix(_cardColor, textColor, 0.08 * (_look ? 1 : view._spread))
        readonly property color ruleColor: Utils.mix(_cardColor, textColor, 0.45)
        readonly property color labelColor: _look ? (_mine ? _look.mineDim : _look.toolDim) : (_mine ? view._mineDim : view._dimColor)
        readonly property color symbolColor: _look ? _look.toolDim : view._dimColor
        readonly property color accentColor: _look ? _look.accent : view._boxFocusEdge
        /// A head button's fill: chosen, under the pointer, or none.
        function fillOf(chosen, hovered) {
            return chosen ? Qt.rgba(textColor.r, textColor.g, textColor.b, 0.16)
                 : hovered ? Qt.rgba(textColor.r, textColor.g, textColor.b, 0.1) : "transparent"
        }
    }

    // What is over a part of a card's text (`part`, a ColorPart): its label,
    // "Copied" while it says so, Color, on or off, where it is offered, and
    // Copy. Its items' names in the tests start with `named`.
    component PartHead: Item {
        id: partHead
        property ColorPart part: null
        property string label: ""
        property string named: ""
        property bool copyEnabled: true
        property string copyTip: qsTr("Copy")
        /// Copy has a menu, for a press held.
        property bool copyHasMenu: false
        signal copyWanted()
        signal menuWanted()
        height: headCopy.height
        Text {
            id: headLabel
            objectName: partHead.named + "Label"
            x: view._codePadX
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, (headCopied.visible ? headCopied.x : headTools.x) - x - view._codeLabelGap)
            text: partHead.label
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: partHead.part.labelColor
            font.family: view.codeFontFamily
            font.pointSize: view._codeLabelSize
        }
        Text {
            id: headCopied
            objectName: partHead.named + "Copied"
            anchors.right: headTools.left
            anchors.rightMargin: view._codeCopiedGap
            anchors.verticalCenter: headTools.verticalCenter
            visible: partHead.part.copied
            opacity: headCopy.symbolOpacity
            text: qsTr("Copied")
            textFormat: Text.PlainText
            color: headCopy.tint
            font: headLabel.font
        }
        Row {
            id: headTools
            x: parent.width - width
            spacing: view._partToolsGap
            BoxButton {
                objectName: partHead.named + "Color"
                visible: partHead.part.offersColor
                height: view._codeCopySize
                symbol: "paintpalette"
                on: partHead.part.colorChosen
                tint: partHead.part.accentColor
                symbolColor: partHead.part.symbolColor
                color: partHead.part.fillOf(on, hovered)
                tip: qsTr("Color")
                Accessible.name: tip
                Accessible.checkable: true
                Accessible.checked: on
                onActivated: partHead.part.chooseColor(!on)
            }
            BoxButton {
                id: headCopy
                objectName: partHead.named + "Copy"
                height: view._codeCopySize
                symbol: partHead.part.copied ? "checkmark" : "doc.on.doc"
                on: partHead.part.copied
                enabled: partHead.copyEnabled
                hasMenu: partHead.copyHasMenu
                tint: partHead.part.accentColor
                symbolColor: partHead.part.symbolColor
                color: partHead.part.fillOf(false, hovered && enabled)
                symbolOpacity: view._copyFading !== "" && view._copyFading === partHead.part.copyKey ? view._copyShown : 1
                tip: partHead.copyTip
                Accessible.name: partHead.part.copied ? qsTr("Copied") : tip
                onActivated: partHead.copyWanted()
                onMenuWanted: partHead.menuWanted()
            }
        }
    }

    // A table in a card's text (MarkdownTable.parts), drawn as a grid in the
    // card's colors, as a terminal draws one in box-drawing lines: thin
    // rules in a tone of the text's color, the header bold on a faint fill,
    // each column aligned as its row of dashes says, each cell's text one to
    // select, as the card's text is. Its columns as wide as their cells,
    // within `room`, the card's text's width: the long cells wrapped first
    // (MarkdownTable.fit); where even their longest words do not fit, the
    // grid wider than the room, scrolled sideways inside it, a scroll bar
    // under it. Only sideways: the wheel and a trackpad's scroll up or down
    // go on to the feed, a Flickable taking none along an axis it does not
    // flick (QQuickFlickable::wheelEvent); and a drag picks a cell's text
    // rather than moving it (acceptedButtons). Its tools over it (PartHead);
    // Copy's menu, for a press held on it, and the card's have its text for other
    // apps too. In color, its header is on a fill of the terminal's blue,
    // every other row on a faint one, and its numbers in the yellow.
    component TablePart: ColorPart {
        id: tablePart
        objectName: "repliesTable"
        property var table: null
        // Its columns' widths (Bubble._sizes, MarkdownTable.measure).
        property var size: null
        readonly property int columns: table ? table.head.length : 0
        readonly property int rowCount: table ? table.rows.length + 1 : 0
        readonly property var fit: size ? MarkdownTable.fit(size, room) : { widths: [], width: 0, scrolls: false }
        readonly property real padX: view._cellPadX
        readonly property real padY: view._cellPadY
        readonly property alias flick: tableFlick
        readonly property alias sideBar: sideBar
        _shownColor: colorChosen && offersColor
        // The terminal's colors it is drawn in, none for tones of its text.
        readonly property var _hues: diagrams.palette(_look ? _look.terminalColors : view._drawnTerminalColors)
        readonly property bool _hued: _hues.length > 4
        readonly property color headColor: _hued ? Utils.mix(_cardColor, _hues[4], 0.24) : panelColor
        readonly property color headTextColor: _hued ? view._readable(_hues[4], headColor, !!_look) : textColor
        readonly property color bandColor: Utils.mix(_cardColor, textColor, 0.07)
        readonly property color figureColor: _hued ? view._readable(_hues[3], bandColor, !!_look) : textColor
        readonly property var _richColors: _hued ? { fill: String(Utils.mix(_cardColor, textColor, 0.14)),
                                                     em: String(Utils.mix(textColor, _cardColor, 0.25)),
                                                     link: String(view._readable(_hues[4], bandColor, !!_look)) } : null
        /// Copied as a picture once it is there (view.copyGrab), whole where
        /// it is scrolled too; as a list; as a table (MarkdownTable).
        readonly property bool pictured: grid.width > 0 && grid.height > 0
        function copyImage() { view.copyGrab(owner, grid, copyKey, _shownColor) }
        function copyList() { view.copyCode(owner, MarkdownTable.listed(table, _mine), copyKey) }
        function copyTable() {
            view.copyHtml(owner, MarkdownTable.html(table, _mine), MarkdownTable.listed(table, _mine), copyKey)
        }
        /// Where the rule after column `column` stands.
        function _ruleAt(column) {
            var x = 1
            for (var i = 0; i <= column; i++) x += fit.widths[i] + 1
            return x - 1
        }
        width: Math.min(fit.width, room)
        height: tablePanel.height
        Rectangle {
            id: tablePanel
            width: parent.width
            height: tableFlick.y + tableFlick.height
            color: tablePart._cardColor
            border.width: 1
            border.color: tablePart.ruleColor
            PartHead {
                id: tableHead
                x: 1
                y: 1
                width: parent.width - 2
                part: tablePart
                label: view._tableLabel
                named: "repliesTable"
                copyEnabled: tablePart.pictured
                copyTip: qsTr("Copy (hold for text)")
                copyHasMenu: true
                onCopyWanted: tablePart.copyImage()
                onMenuWanted: {
                    var at = mapToItem(view, width, height)
                    view.openCardMenu(tablePart.owner, at.x - height / 2, at.y, true)
                }
            }
            Flickable {
                id: tableFlick
                y: tableHead.y + tableHead.height
                width: parent.width
                height: grid.height + (tablePart.fit.scrolls ? sideBar.height + 3 : 0)
                contentWidth: grid.width
                contentHeight: height
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                acceptedButtons: Qt.NoButton
                interactive: tablePart.fit.scrolls
                clip: tablePart.fit.scrolls
                ScrollBar.horizontal: ScrollBar {
                    id: sideBar
                    policy: tablePart.fit.scrolls ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                    contentItem: Rectangle {
                        implicitHeight: 6
                        radius: 3
                        color: view._scrollColor
                    }
                }
                Item {
                    id: grid
                    width: tablePart.fit.width
                    height: rows.height + 2
                    Rectangle {
                        objectName: "repliesTableBox"
                        anchors.fill: parent
                        color: tablePart._cardColor
                        border.width: 1
                        border.color: tablePart.ruleColor
                    }
                    Column {
                        id: rows
                        x: 1
                        y: 1
                        Repeater {
                            model: tablePart.rowCount
                            delegate: Column {
                                id: tableRow
                                required property int index
                                readonly property var cells: index === 0 ? tablePart.table.head : tablePart.table.rows[index - 1]
                                Item {
                                    width: grid.width - 2
                                    height: cellsRow.height
                                    Rectangle {
                                        objectName: "repliesTableHead"
                                        visible: tableRow.index === 0 || tablePart._hued && tableRow.index % 2 === 0
                                        anchors.fill: parent
                                        color: tableRow.index === 0 ? tablePart.headColor : tablePart.bandColor
                                    }
                                    Row {
                                        id: cellsRow
                                        spacing: 1
                                        Repeater {
                                            model: tablePart.columns
                                            delegate: Item {
                                                id: cellBox
                                                required property int index
                                                width: tablePart.fit.widths[index] || 0
                                                height: cellText.height + 2 * tablePart.padY
                                                TextEdit {
                                                    id: cellText
                                                    objectName: "repliesCell"
                                                    readonly property int row: tableRow.index
                                                    readonly property int column: cellBox.index
                                                    readonly property string align: tablePart.table.aligns[cellBox.index]
                                                    readonly property string written: tableRow.cells[cellBox.index]
                                                    // A reply's in its styles, as its text is (_richOf).
                                                    readonly property string _rich: tablePart.owner && !tablePart.owner.mine
                                                                                    ? view._richOf(written, false, true, tablePart._richColors) : ""
                                                    x: tablePart.padX
                                                    y: tablePart.padY
                                                    width: parent.width - 2 * tablePart.padX
                                                    text: _rich !== "" ? _rich : written
                                                    textFormat: _rich !== "" ? TextEdit.RichText : TextEdit.PlainText
                                                    wrapMode: TextEdit.Wrap
                                                    horizontalAlignment: align === "right" ? TextEdit.AlignRight
                                                                         : align === "center" ? TextEdit.AlignHCenter : TextEdit.AlignLeft
                                                    readOnly: true
                                                    selectByMouse: true
                                                    color: row === 0 ? tablePart.headTextColor
                                                           : MarkdownTable.isFigure(written) ? tablePart.figureColor : tablePart.textColor
                                                    selectionColor: view._selection
                                                    selectedTextColor: view._selectedText
                                                    font.family: view.fontFamily
                                                    font.pointSize: view.textSize
                                                    font.weight: tableRow.index === 0 ? view._strong : Font.Normal
                                                    onSelectedTextChanged: if (tablePart.owner) tablePart.owner._picked(cellText)
                                                    TextTap { owner: tablePart.owner }
                                                    TextHover {}
                                                }
                                            }
                                        }
                                    }
                                }
                                Rectangle {
                                    objectName: "repliesTableRule"
                                    visible: tableRow.index < tablePart.rowCount - 1
                                    width: grid.width - 2
                                    height: 1
                                    color: tablePart.ruleColor
                                }
                            }
                        }
                    }
                    Repeater {
                        model: Math.max(0, tablePart.columns - 1)
                        delegate: Rectangle {
                            required property int index
                            objectName: "repliesTableRule"
                            x: tablePart._ruleAt(index)
                            y: 1
                            width: 1
                            height: grid.height - 2
                            color: tablePart.ruleColor
                        }
                    }
                }
            }
        }
        // As a diagram in color through the terminal's shaders (OwnColors).
        Loader {
            anchors.fill: tablePanel
            active: tablePart._shownColor && view._tube
            sourceComponent: OwnColors { of: tablePanel }
        }
    }

    // A fenced code block in a card's text (MarkdownTable.parts), drawn as
    // code: its lines as written, indented as they were, none wrapped, in a
    // monospace font (codeFontFamily), in the card's text color on a faint
    // panel inside a thin rule, in the tones of a table's (TablePart); its
    // language small at its top left, where its fence names one, and Copy at
    // its top right, which copies its code alone, its fences not, and says so
    // as the card's Copy does (copyCode). With no language, no band over the
    // code for Copy alone: Copy at the end of its first line, which is
    // measured with room for it and for "Copied" (Bubble._sizes), on the
    // panel's fill where the code scrolls under it. As wide as its longest
    // line within `room`; past that, scrolled sideways inside the card, as a
    // table too wide is: the wheel and a trackpad's scroll up and down go on
    // to the feed, and a drag picks its text, which is selected and copied as
    // the card's is.
    component CodePart: Rectangle {
        id: codePart
        objectName: "repliesCode"
        /// { code, lang } (MarkdownTable.parts).
        property var block: null
        /// Its width with its lines whole (Bubble._sizes).
        property real natural: 0
        /// Its card (a Bubble), and its name among what says "Copied"
        /// (view.copiedCard); "" for none.
        property Item owner: null
        property string copyKey: ""
        property real room: 0
        readonly property bool scrolls: natural > room + 0.5
        readonly property bool copied: copyKey !== "" && view.copiedCard === copyKey
        readonly property color textColor: owner && owner.mine ? view._mineText : view._toolText
        readonly property color _cardColor: owner && owner.mine ? view._mineCard : view._toolCard
        readonly property alias sideBar: codeBar
        readonly property bool headed: !!block && block.lang !== ""
        width: Math.min(natural, room)
        height: codeHead.height + codeFlick.height + 2
        radius: 6
        color: Utils.mix(_cardColor, textColor, 0.08 * view._spread)
        border.width: 1
        border.color: Utils.mix(_cardColor, textColor, 0.45)
        Item {
            id: codeHead
            x: 1
            y: 1
            width: parent.width - 2
            height: codePart.headed ? codeCopy.height : 0
            Text {
                id: codeLang
                objectName: "repliesCodeLang"
                x: view._codePadX
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, codeCopied.x - codeHead.x - x - view._codeLabelGap)
                visible: codePart.headed
                text: codePart.block ? codePart.block.lang : ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: codePart.owner && codePart.owner.mine ? view._mineDim : view._dimColor
                font.family: view.codeFontFamily
                font.pointSize: view._codeLabelSize
            }
        }
        Flickable {
            id: codeFlick
            x: 1
            y: codeHead.y + codeHead.height
            width: parent.width - 2
            height: codeText.y + codeText.height + view._codePadY + (codePart.scrolls ? codeBar.height + 3 : 0)
            contentWidth: codeText.width + 2 * view._codePadX
            contentHeight: height
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            acceptedButtons: Qt.NoButton
            interactive: codePart.scrolls
            clip: codePart.scrolls
            ScrollBar.horizontal: ScrollBar {
                id: codeBar
                policy: codePart.scrolls ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                contentItem: Rectangle {
                    implicitHeight: 6
                    radius: 3
                    color: view._scrollColor
                }
            }
            TextEdit {
                id: codeText
                objectName: "repliesCodeText"
                x: view._codePadX
                y: codePart.headed ? 0 : view._codePadY
                text: codePart.block ? codePart.block.code : ""
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.NoWrap
                renderType: view._codeBoldMadeUp ? TextEdit.NativeRendering : TextEdit.QtRendering
                tabStopDistance: codeMetrics.advanceWidth(" ") * view._codeTab
                readOnly: true
                selectByMouse: true
                color: codePart.textColor
                selectionColor: view._selection
                selectedTextColor: view._selectedText
                font.family: view.codeFontFamily
                font.pointSize: view.textSize
                onSelectedTextChanged: if (codePart.owner) codePart.owner._picked(codeText)
                TextTap { owner: codePart.owner }
                TextHover {}
            }
        }
        // Its keywords, strings and comments in tones of its text's one
        // color, or in the terminal's colors where it draws them in several
        // hues, where its fence names a language CodeHighlighter knows; bold
        // and italic not in a bitmap font, the terminal drawing neither there.
        CodeHighlighter {
            id: codeTones
            objectName: "repliesCodeTones"
            document: codeText.textDocument
            language: codePart.block ? codePart.block.lang : ""
            textColor: codePart.textColor
            backColor: codePart.color
            styled: !view._bitmap
            terminalColors: view._drawnTerminalColors
        }
        Rectangle {
            visible: !codePart.headed && codePart.scrolls
            x: (codeCopied.visible ? codeCopied.x : codeCopy.x) - 4
            y: codeCopy.y
            width: codeCopy.x + codeCopy.width - x
            height: codeCopy.height
            color: codePart.color
        }
        Text {
            id: codeCopied
            objectName: "repliesCodeCopied"
            anchors.right: codeCopy.left
            anchors.rightMargin: view._codeCopiedGap
            anchors.verticalCenter: codeCopy.verticalCenter
            visible: codePart.copied
            opacity: codeCopy.symbolOpacity
            text: qsTr("Copied")
            textFormat: Text.PlainText
            color: codeCopy.tint
            font: codeLang.font
        }
        BoxButton {
            id: codeCopy
            objectName: "repliesCodeCopy"
            x: codePart.width - 1 - width
            // Level with the code's first line, its lines all as tall.
            y: codePart.headed ? 1 : codeFlick.y + codeText.y + (codeText.contentHeight / Math.max(1, codeText.lineCount) - height) / 2
            height: view._codeCopySize
            symbol: codePart.copied ? "checkmark" : "doc.on.doc"
            on: codePart.copied
            symbolOpacity: view._copyFading !== "" && view._copyFading === codePart.copyKey ? view._copyShown : 1
            tip: qsTr("Copy Code")
            Accessible.name: codePart.copied ? qsTr("Copied") : tip
            onActivated: if (codePart.block) view.copyCode(codePart.owner, codePart.block.code, codePart.copyKey)
        }
    }

    // A ```mermaid block (MarkdownTable.parts) drawn as its diagram by the
    // app's one renderer (diagrams, MermaidRenderer): a picture of it on a
    // code block's panel, in the card's text color, its language and its
    // tools over it (PartHead), its source copied from the card's menu. As
    // wide as the diagram within `room`, made smaller past it. Until it has
    // been drawn, and for good where mermaid cannot read it, or it is too long or takes
    // too long, the block as code (CodePart), `size` a code block's then. A
    // drawing in other colors or at another text size is asked for as they
    // change, the one there shown until it comes. The picture is asked for,
    // and held, only near the feed's sight: every card of the feed is there,
    // and a picture can take some MB.
    component DiagramPart: ColorPart {
        id: diagramPart
        /// { code, lang } (MarkdownTable.parts).
        property var block: null
        /// Its Bubble._sizes': { diagram, width, natural, height } once drawn,
        /// a code block's before.
        property var size: null
        readonly property bool drawn: !!size && size.diagram === true
        readonly property string source: block ? block.code : ""
        /// Its picture shown, which Copy copies.
        readonly property bool pictured: drawn && diagramPicture.status === Image.Ready
        function copyImage() {
            if (pictured) view.copyImage(owner, String(diagramPicture.source), copyKey, _shownColor)
        }
        function copyCode() { view.copyCode(owner, source, copyKey) }
        // What it is asked for in (_ask): Cupertino Color's where Color is
        // chosen and offered (view._colorLook), null for the pane's own. What
        // the picture shown was asked for in (_shownColor), the panel round
        // it takes on as that picture comes, not before.
        readonly property var _askLook: colorChosen && offersColor ? view._colorLook : null
        readonly property color askedText: _textIn(_askLook)
        readonly property color askedPanel: Utils.mix(_cardIn(_askLook), askedText, 0.08 * (_askLook ? 1 : view._spread))
        // Its shapes in the terminal's colors, where it has them, as a code
        // block's tokens.
        readonly property var askedColors: _askLook ? _askLook.terminalColors : view._drawnTerminalColors
        // Within a view's height of the feed's sight, by its card's row in
        // the feed's column.
        readonly property Item _row: owner ? owner.parent : null
        readonly property bool near: {
            if (!_row) return false
            var top = _row.y + feedColumn.y - flick.contentY
            return top < 2 * flick.height && top + _row.height > -flick.height
        }
        // The drawing shown (diagrams.drawing), whether its picture was there
        // as it was last asked for, and whether one is on its way.
        property var _shown: null
        property bool _showing: false
        property bool _waiting: false
        function _ask() {
            if (!near || source === "") {
                _showing = false
                _waiting = false
                return
            }
            var d = diagrams.drawing(source, askedText, askedPanel, view.textSize, askedColors)
            if (d.status === "drawn") {
                _shown = d
                _shownColor = _askLook !== null
                _showing = true
            }
            _waiting = d.status === "waiting"
        }
        onNearChanged: _ask()
        onSourceChanged: _ask()
        onAskedTextChanged: _ask()
        onAskedPanelChanged: _ask()
        onAskedColorsChanged: _ask()
        Component.onCompleted: _ask()
        Connections {
            target: view
            function onTextSizeChanged() { diagramPart._ask() }
        }
        // Not while it has its drawing: a picture let go meanwhile is drawn
        // again only as it is next asked for, not as each other one ends.
        Connections {
            target: diagrams
            enabled: diagramPart._waiting
            function onChanged() { diagramPart._ask() }
        }
        width: drawn ? diagramPanel.width : (rawLoader.item ? rawLoader.item.width : 0)
        height: drawn ? diagramPanel.height : (rawLoader.item ? rawLoader.item.height : 0)
        Loader {
            id: rawLoader
            active: !diagramPart.drawn
            sourceComponent: Component {
                CodePart {
                    block: diagramPart.block
                    natural: diagramPart.size ? diagramPart.size.width : 0
                    owner: diagramPart.owner
                    copyKey: diagramPart.copyKey
                    room: diagramPart.room
                }
            }
        }
        Rectangle {
            id: diagramPanel
            objectName: "repliesDiagram"
            visible: diagramPart.drawn
            readonly property real room: diagramPart.room
            readonly property color textColor: diagramPart.textColor
            width: diagramPart.drawn ? Math.min(diagramPart.size.width, diagramPart.room) : 0
            height: diagramHead.height + diagramPicture.height + 2
            radius: 6
            color: diagramPart.panelColor
            border.width: 1
            border.color: diagramPart.ruleColor
            PartHead {
                id: diagramHead
                x: 1
                y: 1
                width: parent.width - 2
                part: diagramPart
                label: diagramPart.block ? diagramPart.block.lang : ""
                named: "repliesDiagram"
                copyEnabled: diagramPart.pictured
                onCopyWanted: diagramPart.copyImage()
            }
            Image {
                id: diagramPicture
                objectName: "repliesDiagramPicture"
                // As drawn at the cards' text size, or as it will be, while a
                // drawing at it is on its way.
                readonly property real natural: diagramPart.drawn ? diagramPart.size.natural : 0
                x: (diagramPanel.width - width) / 2
                y: diagramHead.y + diagramHead.height
                width: Math.min(natural, diagramPanel.width - 2)
                height: natural > 0 ? width * diagramPart.size.height / natural : 0
                source: diagramPart.near && diagramPart._showing ? diagramPart._shown.picture : ""
                // The renderer keeps the pictures (MermaidRenderer); each is
                // asked for once it is there, so at once.
                cache: false
                asynchronous: false
                smooth: true
                mipmap: true
                Accessible.role: Accessible.Graphic
                Accessible.name: qsTr("Diagram")
                // The card's click, as its text's.
                TapHandler {
                    longPressThreshold: 0
                    onTapped: view.selectCard(diagramPart.owner)
                }
            }
        }
        // In color through the terminal's shaders, which draw the rest in
        // the profile's two: the panel again, over itself, marked for them.
        Loader {
            anchors.fill: diagramPanel
            active: diagramPart.drawn && diagramPart._shownColor && view._tube
            sourceComponent: OwnColors { of: diagramPanel }
        }
    }

    // A tool of a selected card's (Bubble's cardTools), or Send Now: a box's
    // button on a card of its own, which Tab reaches, Return and Space doing
    // what a click does.
    component CardTool: BoxButton {
        id: cardTool
        color: hovered && enabled ? Qt.tint(view._toolCard, Qt.rgba(view._boxText.r, view._boxText.g, view._boxText.b, 0.1))
                                  : view._toolCard
        border.width: activeFocus ? 2 : 1
        border.color: activeFocus ? view._boxFocusEdge : view._toolEdge
        activeFocusOnTab: true
        Keys.onReturnPressed: activated()
        Keys.onEnterPressed: activated()
        Keys.onSpacePressed: activated()
        Accessible.name: done && doneTip !== "" ? doneTip : tip
        /// Done a moment ago (Copy, view.copiedCard): its words `doneTip`
        /// ("Copied"), shown then with no pointer on it too.
        property bool done: false
        property string doneTip: ""
        /// Its words left of it rather than right, where there is room.
        property bool tipLeft: false
        /// The left and right edges, from its own, of the tools it stands
        /// among, which its words go past: its parent's.
        property real toolsLeft: -x
        property real toolsRight: parent ? parent.width - x : width
        // Its words beside it (sideTip), not over it as a box's button has
        // them: the tools stand in a column, where over one is on the next.
        tipOver: false
        // Right of it, level with it, past the tools beside it (cardTools'
        // second column, or the rest of their row inside the card), so they
        // cover none of them; left of them where the view has no room for
        // them on the right (the tools by the view's right edge), so they
        // are not pushed onto it by the window's edge (the popup's margins)
        // either. The side is settled as they open, the tools where they
        // then are: they open a moment after the pointer stops on one.
        StyledToolTip {
            id: sideTip
            objectName: "repliesToolTip"
            readonly property real gap: 6
            readonly property real toolsLeft: cardTool.toolsLeft
            readonly property real toolsRight: cardTool.toolsRight
            property bool onLeft: false
            readonly property bool saysDone: cardTool.done && cardTool.doneTip !== ""
            delay: saysDone ? 0 : 600
            text: saysDone ? cardTool.doneTip : cardTool.tip
            visible: saysDone || cardTool.hovered && cardTool.tip !== ""
            x: onLeft ? toolsLeft - gap - implicitWidth : toolsRight + gap
            y: (cardTool.height - implicitHeight) / 2
            onAboutToShow: {
                var pastRight = cardTool.mapToItem(view, toolsRight + gap + implicitWidth, 0).x - (view.width - margins)
                var pastLeft = margins - cardTool.mapToItem(view, toolsLeft - gap - implicitWidth, 0).x
                onLeft = cardTool.tipLeft ? !(pastLeft > 0 && pastRight < pastLeft) : pastRight > 0 && pastLeft < pastRight
            }
        }
    }

    // Why the microphone did not open or closed (speechNotice), over the box
    // as the commands' list is, with what the person may do about it: say
    // yes to Apple's recognition, or open Privacy & Security; or let it go.
    Rectangle {
        id: speechNoticeFrame
        objectName: "repliesSpeechNotice"
        visible: view.speechNotice !== null && !view.slashShown
        z: 2
        anchors.left: promptArea.left
        anchors.right: promptArea.right
        anchors.bottom: handsFreeLine.top
        anchors.bottomMargin: 6
        height: noticeColumn.implicitHeight + 16
        radius: 10
        color: view._waitFill
        border.width: 1
        border.color: view._waitColor
        readonly property string message: view.speechNotice ? view.speechNotice.message : ""
        readonly property string action: view.speechNotice ? view._noticeAction(view.speechNotice.code) : ""
        Column {
            id: noticeColumn
            x: view._textInset
            y: 8
            width: parent.width - 2 * view._textInset
            spacing: 8
            Text {
                objectName: "repliesSpeechNoticeText"
                width: parent.width
                text: speechNoticeFrame.message
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: view._boxText
                font.family: view.fontFamily
                font.pointSize: view._size(0.92)
            }
            Row {
                spacing: 8
                NoticeButton {
                    objectName: "repliesSpeechNoticeAction"
                    visible: speechNoticeFrame.action !== ""
                    label: speechNoticeFrame.action
                    onActivated: view._noticeChosen()
                }
                NoticeButton {
                    objectName: "repliesSpeechNoticeDismiss"
                    label: view.speechNotice && view.speechNotice.code === "onDeviceUnavailable" ? qsTr("Not Now") : qsTr("OK")
                    onActivated: view.speechNotice = null
                }
            }
        }
        Accessible.role: Accessible.AlertMessage
        Accessible.name: message
    }
    // Hands-free is on (handsFree): over the box for as long as it is, what
    // its microphone does, and a button that ends it. The replies, the
    // commands' list and a notice stand on it.
    Rectangle {
        id: handsFreeLine
        objectName: "repliesHandsFree"
        visible: view.handsFree
        anchors.left: promptArea.left
        anchors.right: promptArea.right
        anchors.bottom: promptArea.top
        anchors.bottomMargin: view.handsFree ? 6 : 0
        height: view.handsFree ? Math.max(handsFreeText.implicitHeight, handsFreeStop.height) + 12 : 0
        radius: 10
        color: view._waitFill
        border.width: 1
        border.color: view._waitColor
        readonly property string text: view._micPause === "question" ? qsTr("Hands-Free: the microphone is off until the question is answered.")
                                     : view._micPause === "reading" ? qsTr("Hands-Free: the microphone is off while a reply is read aloud.")
                                     : speech.dictationState === "authorizing" ? qsTr("Hands-Free: macOS asks whether CRT Plus may use the microphone.")
                                     : qsTr("Hands-Free: listening, also while another pane or app is in front. Stop talking for 2 seconds to send.")
        Text {
            id: handsFreeText
            objectName: "repliesHandsFreeText"
            anchors.left: parent.left
            anchors.leftMargin: view._textInset
            anchors.right: handsFreeStop.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: handsFreeLine.text
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: view._boxText
            font.family: view.fontFamily
            font.pointSize: view._size(0.86)
        }
        NoticeButton {
            id: handsFreeStop
            objectName: "repliesHandsFreeStop"
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            label: qsTr("Stop")
            onActivated: {
                view.stopHandsFree()
                box.forceActiveFocus()
            }
            Accessible.name: qsTr("Stop hands-free")
        }
        Accessible.role: Accessible.StaticText
        Accessible.name: text
    }
    component NoticeButton: Rectangle {
        id: noticeButton
        property string label: ""
        signal activated()
        width: noticeText.implicitWidth + 18
        height: Math.ceil(noticeText.implicitHeight) + 8
        radius: height / 2
        color: noticeMouse.containsMouse || activeFocus ? Qt.rgba(view._boxText.r, view._boxText.g, view._boxText.b, 0.12)
                                                         : "transparent"
        border.width: 1
        border.color: activeFocus ? view._boxFocusEdge : view._dimColor
        activeFocusOnTab: true
        Text {
            id: noticeText
            anchors.centerIn: parent
            text: noticeButton.label
            textFormat: Text.PlainText
            color: view._boxText
            font.family: view.fontFamily
            font.pointSize: view._size(0.86)
        }
        MouseArea {
            id: noticeMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: noticeButton.activated()
        }
        Keys.onReturnPressed: activated()
        Keys.onEnterPressed: activated()
        Keys.onSpacePressed: activated()
        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.onPressAction: activated()
    }

    // 8 around what is in it, Send at its foot, and the box
    // growing up as the text runs over more lines, up to five, then
    // scrolling. On one line the text, "Return sends" and Send's label stand
    // on one baseline, and so does the last line over several.
    Rectangle {
        id: promptArea
        objectName: "repliesPromptArea"
        anchors.left: inside.left
        anchors.right: inside.right
        anchors.bottom: inside.bottom
        anchors.leftMargin: view._side
        anchors.rightMargin: view._side
        anchors.bottomMargin: view.captionShown ? captionArea.height + 10 : 12
        height: input.height + 16
        radius: 12
        color: view._boxColor
        border.width: 1
        border.color: box.activeFocus ? view._boxFocusEdge : view._boxEdge

        // A line of the box as its text is laid out, which is taller than
        // FontMetrics says the font is: its height and where its baseline is.
        TextEdit {
            id: boxLine
            visible: false
            font: box.font
            textFormat: TextEdit.PlainText
            text: " "
        }
        // Where Send's label stands, from the top of the row it is the height of.
        readonly property real _sendBaseline: sendText.y + sendText.baselineOffset
        // "Return sends" only while the box keeps room beside it for a few
        // words of the text's size; at a large one the box takes its place.
        readonly property bool _hintFits: width - view._textInset - 8 - sendButton.width - boxButtons._room
                                          - 8 - hint.implicitWidth - 8 >= 8 * view.textSize

        ScrollView {
            id: input
            x: view._textInset
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 8
            width: (hint.visible ? hint.x : boxButtons.x) - 8 - x
            height: Math.min(sendButton.height + 4 * boxLine.contentHeight, Math.max(sendButton.height, box.implicitHeight))
            clip: true
            // With the prompts that change places in it (promptSlide).
            Behavior on height {
                enabled: promptSlide.running && !promptSlide.still
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
            // The style's scroll bars lie over the text, unseen, and take a
            // press there even with nothing to scroll: the foot of the text's
            // last line and its right end would not take the caret. None
            // across (the text wraps), none down until it is taller than
            // the box.
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ScrollBar.vertical.policy: box.implicitHeight > input.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
            TextArea {
                id: box
                readOnly: view.locked || view._boxTaken || view.answering
                placeholderText: view._writingIn ? qsTr("Your answer to %1's question…").arg(view.tool)
                               : view.locked && view._cardShown ? qsTr("Answer %1's question above").arg(view.tool)
                               : view.locked && view.question.menu ? qsTr("Close %1's menu in the terminal first").arg(view.tool)
                               : view.locked ? qsTr("Answer %1's question in the terminal first").arg(view.tool)
                               : view._queueEdits ? qsTr("Press ↑ to edit queued messages")
                               : qsTr("Ask %1…").arg(view.tool)
                placeholderTextColor: view._faintColor
                color: view._boxText
                selectionColor: view._selection
                selectedTextColor: view._selectedText
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                font.family: view.boxFontFamily
                font.pointSize: view.textSize
                // One line is Send's height, its baseline on Send's label's;
                // the style would put the text 4 in, off the replies' text.
                padding: 0
                leftPadding: 0
                topPadding: promptArea._sendBaseline - boxLine.baselineOffset
                bottomPadding: sendButton.height - boxLine.contentHeight - topPadding
                background: null
                transform: Translate { id: boxShift }
                Accessible.name: qsTr("Prompt for %1").arg(view.tool)
                onPressed: view.selectCard(null)
                // Emptied, sent too, it starts a new prompt: its pictures
                // numbered from 1; not while Undo can bring its marks back.
                onTextChanged: {
                    if (text === "" && !canUndo) { view._pictures = ({}); view._nextPicture = 1 }
                    if (!view._walking) view._walk = null
                    view._boxEdited()
                }
                onCursorPositionChanged: if (view._walk && !view._walking) view._walk.moved = true
                onInputMethodComposingChanged: if (inputMethodComposing) view._boxEdited()
                // To its own microphone, not to another pane's; Tab, which
                // types one here, comes back from there.
                KeyNavigation.backtab: micButton
                // Return sends, Shift+Return goes to a new line; and Return
                // ends what an input method is composing first. ⌘V pastes
                // with paste(), a picture too: the box takes the key from
                // Edit > Paste, keeping it for its own paste, which is of text
                // alone. ⌃V does the same, where the box would move a page
                // down (Qt.ControlModifier is the Control key:
                // AA_MacDontSwapCtrlAndMeta, main.cpp). Backspace and Delete
                // take a picture's mark away whole, as Claude Code does.
                // ↑ in the empty box takes the prompts queued back to edit
                // (editQueue), as at the tool's own prompt; else ↑ and ↓ go
                // through the prompts sent before (walkPrompts), ↓ to the
                // caption only once past the newest.
                // ⌃X ⌃S has the tool take its queue now (sendNow), as at its
                // own prompt; Escape lets a reply selected go; with none, it
                // clears what is typed; with nothing typed, it stops the
                // tool's turn while it works (interrupt). The list of slash commands, while
                // it shows, takes ↑, ↓, Tab, Return and Escape first. ↓ on the
                // text's last line, where it moves nothing, gives the keyboard
                // to the caption under the box, when it has agents to list, as
                // ↓ at Claude Code's own prompt goes to its agents ("↓ to
                // manage"). While the microphone is open, Escape closes it,
                // and while a notice of it shows, Escape dismisses that first.
                // While a question the card shows waits, ↑ gives the keyboard
                // to the card; while the box takes the words of its answer,
                // Escape lets them go (stopWords).
                Keys.onPressed: function(event) {
                    if (view.printing && view._printSkips(event)) view.skipPrinting()
                    if (event.key === Qt.Key_Escape && !(event.modifiers & ~Qt.KeypadModifier)) {
                        if (view._micOn) {
                            event.accepted = true
                            view.closeMicrophone()
                            return
                        }
                        if (view.speechNotice) {
                            event.accepted = true
                            view.speechNotice = null
                            return
                        }
                        // The box's words no longer the question's answer.
                        if (view._writingIn && !view.answering) {
                            event.accepted = true
                            view.stopWords()
                            return
                        }
                    }
                    // ↑ from the box, while it takes nothing for a question
                    // the card shows: the keyboard to the card.
                    if (event.key === Qt.Key_Up && !(event.modifiers & ~Qt.KeypadModifier) && view.locked && view._cardShown) {
                        event.accepted = true
                        questionCard.forceActiveFocus()
                        return
                    }
                    if (event.key === Qt.Key_Up && !(event.modifiers & ~Qt.KeypadModifier) && !box.inputMethodComposing && (view.editQueue() || view.queueKept())) {
                        event.accepted = true
                        return
                    }
                    if (view.slashShown && !box.inputMethodComposing && !(event.modifiers & ~Qt.KeypadModifier)) {
                        var count = view.slashMatches.length
                        if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
                            event.accepted = true
                            view.slashAt = (view.slashAt + (event.key === Qt.Key_Down ? 1 : count - 1)) % count
                            slashList.positionViewAtIndex(view.slashAt, ListView.Contain)
                            return
                        }
                        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            event.accepted = true
                            view.pickCommand(view.slashAt, event.key !== Qt.Key_Tab)
                            return
                        }
                        if (event.key === Qt.Key_Escape) {
                            event.accepted = true
                            view._slashClosedAt = box.text
                            return
                        }
                    }
                    if ((event.key === Qt.Key_Up || event.key === Qt.Key_Down) && !(event.modifiers & ~Qt.KeypadModifier)
                            && view.walkPrompts(event.key === Qt.Key_Up)) {
                        event.accepted = true
                        return
                    }
                    if (event.key === Qt.Key_Down && !(event.modifiers & ~Qt.KeypadModifier) && view._captionOpens
                            && box.positionToRectangle(box.cursorPosition).y >= box.positionToRectangle(box.length).y) {
                        event.accepted = true
                        captionArea.forceActiveFocus()
                        return
                    }
                    var modifier = event.key === Qt.Key_Control || event.key === Qt.Key_Shift
                                   || event.key === Qt.Key_Alt || event.key === Qt.Key_Meta
                    var chord = view._chordAt > 0 && Date.now() - view._chordAt <= 3000
                    if (!modifier) view._chordAt = 0
                    if (chord && event.key === Qt.Key_S && event.modifiers === Qt.ControlModifier) {
                        event.accepted = true
                        view.sendNow()
                    } else if (event.key === Qt.Key_X && event.modifiers === Qt.ControlModifier && view._sendNowKeys !== "") {
                        event.accepted = true
                        view._chordAt = Date.now()
                    } else if (event.key === Qt.Key_Escape && event.modifiers === Qt.NoModifier && view.selectedCard !== "") {
                        event.accepted = true
                        view.selectCard(null)
                    } else if (event.key === Qt.Key_Escape && event.modifiers === Qt.NoModifier && box.text !== ""
                            && !box.readOnly && !box.inputMethodComposing) {
                        // What is typed goes first, Undo bringing it back; the
                        // next stops the tool (_escapeStops).
                        event.accepted = true
                        box.remove(0, box.length)
                    } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                            && !(event.modifiers & Qt.ShiftModifier) && !box.inputMethodComposing) {
                        event.accepted = true
                        view.send()
                    } else if (event.matches(StandardKey.Paste)
                               || event.key === Qt.Key_V && (event.modifiers & (Qt.ControlModifier | Qt.MetaModifier
                                                                                | Qt.AltModifier | Qt.ShiftModifier)) === Qt.ControlModifier) {
                        event.accepted = true
                        view.paste()
                    } else if ((event.key === Qt.Key_Backspace || event.key === Qt.Key_Delete)
                               && event.modifiers === Qt.NoModifier && box.selectionStart === box.selectionEnd) {
                        var mark = view._pictureMarkAt(box.cursorPosition, event.key === Qt.Key_Backspace)
                        if (mark) {
                            event.accepted = true
                            box.remove(mark.start, mark.end)
                        }
                    }
                }
            }
        }
        // The words another prompt took the place of (walkPrompts), as they
        // slide out: down for one sent before it, up for one after, the new
        // ones coming in from the other side. With Reduce Motion both fade
        // where they are.
        Item {
            anchors.fill: input
            clip: true
            visible: promptSlide.running
            TextEdit {
                id: wordsLeaving
                objectName: "repliesWordsLeaving"
                width: box.width
                enabled: false
                readOnly: true
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                font: box.font
                topPadding: box.topPadding
                transform: Translate { id: leavingShift }
                Accessible.ignored: true
            }
        }
        ParallelAnimation {
            id: promptSlide
            property bool still: false
            property real side: 1
            /// Before the box's words change, for one sent before (`back`) or after.
            function go(back) {
                complete()
                still = !view._moves()
                side = still ? 0 : back ? 1 : -1
                wordsLeaving.text = box.text !== "" ? box.text : box.placeholderText
                wordsLeaving.color = box.text !== "" ? box.color : box.placeholderTextColor
                wordsLeaving.y = box.mapToItem(input, 0, 0).y
                start()
            }
            NumberAnimation { target: leavingShift; property: "y"; from: 0; to: 16 * promptSlide.side; duration: 120; easing.type: Easing.OutCubic }
            NumberAnimation { target: wordsLeaving; property: "opacity"; from: 1; to: 0; duration: 120; easing.type: Easing.OutCubic }
            NumberAnimation { target: boxShift; property: "y"; from: -16 * promptSlide.side; to: 0; duration: 220; easing.type: Easing.OutCubic }
            NumberAnimation { target: box; property: "opacity"; from: 0; to: 1; duration: 220; easing.type: Easing.OutCubic }
        }
        // A press anywhere in the box but on the rows of its text that show
        // and on its buttons (its margins, the text's own padding, past the
        // text, the hint, between the buttons), as one on the text: the
        // keyboard to it, the caret at the nearest place of what shows of
        // it, and a drag from there picks text as one on it would. The text
        // pads its line to Send's height, and takes a press on that padding
        // as one before its start or after its end.
        MouseArea {
            id: boxMargin
            objectName: "repliesBoxMargin"
            anchors.fill: parent
            cursorShape: Qt.IBeamCursor
            // Its own bounds too: Qt asks a mask alone (QQuickItem::contains).
            containmentMask: QtObject {
                function contains(point: point) : bool {
                    if (!(point.x >= 0 && point.y >= 0 && point.x < boxMargin.width && point.y < boxMargin.height))
                        return false
                    var p = boxMargin.mapToItem(box, point.x, point.y), rows = boxMargin._rows()
                    return !(p.x >= 0 && p.x < box.width && p.y >= rows.top && p.y < rows.bottom)
                }
            }
            // The rows of the text that show, from top to bottom, in the text.
            function _rows() {
                var shown = input.mapToItem(box, 0, 0).y
                return { top: Math.max(box.topPadding, shown),
                         bottom: Math.min(box.topPadding + box.contentHeight, shown + input.height) }
            }
            // A line cut by the box's edge gives its place to the next one
            // in, wholly shown: the caret on it would scroll the text.
            function _nearest(x, y) {
                var p = mapToItem(box, x, y), rows = _rows(), across = Math.max(0, Math.min(box.width - 1, p.x))
                var at = box.positionAt(across, Math.max(rows.top, Math.min(rows.bottom - 1, p.y)))
                var line = box.positionToRectangle(at)
                if (line.y < rows.top - 0.5 && line.y + 2 * line.height <= rows.bottom + 0.5)
                    return box.positionAt(across, line.y + 1.5 * line.height)
                if (line.y + line.height > rows.bottom + 0.5 && line.y - line.height >= rows.top - 0.5)
                    return box.positionAt(across, line.y - 0.5 * line.height)
                return at
            }
            onPressed: function(mouse) {
                view.selectCard(null)
                box.forceActiveFocus()
                box.cursorPosition = _nearest(mouse.x, mouse.y)
            }
            onPositionChanged: function(mouse) {
                if (pressed) box.moveCursorSelection(_nearest(mouse.x, mouse.y))
            }
        }
        Text {
            id: hint
            objectName: "repliesHint"
            visible: promptArea._hintFits
            y: sendButton.y + promptArea._sendBaseline - baselineOffset
            anchors.right: boxButtons.left
            anchors.rightMargin: 8
            text: qsTr("Return sends")
            textFormat: Text.PlainText
            color: view._faintColor
            font.family: view.fontFamily
            font.pointSize: view._size(0.84)
        }
        // The box's buttons before Send, on its foot, 8 from it: the
        // microphone's, which says a prompt into the box, lit while it
        // listens, its ring as loud as what it hears, Hands-Free in its menu;
        // and the speaker's, which turns reading the replies aloud on and off.
        Row {
            id: boxButtons
            objectName: "repliesBoxButtons"
            readonly property real _room: width > 0 ? width + 8 : 0
            anchors.right: sendButton.left
            anchors.rightMargin: width > 0 ? 8 : 0
            anchors.bottom: sendButton.bottom
            height: sendButton.height
            spacing: 2
            BoxButton {
                id: micButton
                objectName: "repliesMic"
                symbol: view._micPause !== "" ? "mic.slash" : view._micOn ? "mic.fill" : "mic"
                on: view._micOn
                tint: view._waitColor
                enabled: view._micOn || !view.locked && view._micFree
                tip: view.handsFree ? qsTr("Stop Hands-Free (Esc)")
                   : view._dictating ? qsTr("Stop Dictating (Esc)") : qsTr("Dictate (hold for Hands-Free)")
                onActivated: view.toggleDictation()
                hasMenu: true
                onMenuWanted: view.openMicMenu()
                // Shift+Tab in the box reaches it, Return and Space do what a
                // click does, and ↓ opens its menu.
                activeFocusOnTab: true
                border.width: activeFocus ? 2 : 0
                border.color: view._boxFocusEdge
                Keys.onReturnPressed: activated()
                Keys.onEnterPressed: activated()
                Keys.onSpacePressed: activated()
                Keys.onDownPressed: view.openMicMenu()
                Accessible.name: view.handsFree ? qsTr("Stop hands-free") : view._dictating ? qsTr("Stop dictating") : qsTr("Dictate")
                Accessible.description: view.handsFree ? handsFreeLine.text
                                      : view._dictating ? qsTr("Listening") : qsTr("Say a prompt into the box")
                Rectangle {
                    objectName: "repliesMicLevel"
                    visible: view.listening && !view._still
                    anchors.centerIn: parent
                    width: parent.width - 4
                    height: width
                    radius: width / 2
                    color: "transparent"
                    border.width: 1 + Math.round(2 * speech.audioLevel)
                    border.color: Qt.rgba(view._waitColor.r, view._waitColor.g, view._waitColor.b, 0.35 + 0.65 * speech.audioLevel)
                }
            }
            BoxButton {
                id: aloudButton
                objectName: "repliesAloud"
                readonly property bool aloud: !!view.terminal && view.terminal.repliesAloud
                symbol: aloud ? "speaker.wave.2.fill" : "speaker.slash"
                on: aloud
                tip: aloud ? qsTr("Stop Reading Chat Aloud") : qsTr("Read Chat Aloud")
                onActivated: view.toggleAloud()
                Accessible.name: qsTr("Read chat aloud")
                Accessible.checkable: true
                Accessible.checked: aloud
            }
        }
        // The microphone button's menu for VoiceOver, which is told of no
        // menu a button of Qt Quick's has: its one item as a checkbox where
        // the button is. Nothing to see or click.
        Item {
            objectName: "repliesHandsFreeAccess"
            x: boxButtons.x + micButton.x
            y: boxButtons.y + micButton.y
            width: micButton.width
            height: micButton.height
            enabled: micButton.enabled
            Accessible.role: Accessible.CheckBox
            Accessible.name: qsTr("Hands-Free")
            Accessible.description: qsTr("Say prompts one after another, each sent when you stop talking")
            Accessible.checkable: true
            Accessible.checked: view.handsFree
            Accessible.onPressAction: view.toggleHandsFree()
            Accessible.onToggleAction: view.toggleHandsFree()
        }
        Rectangle {
            id: sendButton
            objectName: "repliesSend"
            readonly property bool ready: !view.locked && box.text.trim() !== ""
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 8
            width: sendText.implicitWidth + 22
            // A line of the box's, a little over: its text, on Send's
            // baseline, stays inside it at every size.
            height: Math.max(24, Math.ceil(boxLine.contentHeight) + 8)
            radius: 7
            color: view._sendColor
            opacity: ready ? 1 : 0.4
            Text {
                id: sendText
                objectName: "repliesSendLabel"
                anchors.centerIn: parent
                text: qsTr("Send")
                textFormat: Text.PlainText
                color: view._sendText
                font.family: view.fontFamily
                font.pointSize: view._size(0.96)
                font.weight: view._strong
            }
            MouseArea {
                anchors.fill: parent
                enabled: sendButton.ready
                cursorShape: Qt.PointingHandCursor
                onClicked: view.send()
            }
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Send prompt")
        }
    }

    // ---- zooming with a pinch, or the wheel with Command held

    // Over all of the view, the feed and the prompt box with it, above them
    // (z): a trackpad's pinch zooms the text as the fingers spread or close,
    // and the wheel with Command alone held zooms it a step of Zoom In's or
    // Zoom Out's a notch (Qt gives a mouse's as 120), a trackpad's scroll in
    // between; up for in, as a terminal's Control-wheel (PreprocessedTerminal).
    // The feed under it scrolls on no wheel this takes, nor on what a
    // trackpad goes on with once its fingers are off (Qt.ScrollMomentum),
    // which zooms nothing either. Neither handler takes a press, a hover or
    // any other wheel, which go on to what is under them. What the fingers
    // or the pointer are over stays there (_anchorZoomAt).
    Item {
        objectName: "repliesZoomArea"
        anchors.fill: parent
        z: 4
        PinchHandler {
            id: zoomPinch
            target: null
            onScaleChanged: function(delta) {
                view._anchorZoomAt(centroid.position.x, centroid.position.y)
                view.zoomToSize(view._zoomedSize * delta)
            }
        }
        WheelHandler {
            id: zoomWheel
            target: null
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            acceptedModifiers: Qt.MetaModifier
            onWheel: function(event) {
                if (event.phase === Qt.ScrollMomentum) return
                view._anchorZoomAt(zoomWheel.point.position.x, zoomWheel.point.position.y)
                view.zoomBy(event.angleDelta.y / 120)
            }
        }
    }

    // ---- files dropped

    // Files and links dropped anywhere on the view go into the prompt box as
    // a terminal types them (DroppedPaths.js); files from a drag with no path
    // (a picture alone, or files Photos or the screenshot thumbnail promise)
    // are written to a temporary folder first (DropHelper), and their paths
    // put in once written. Over all of the view, so that the terminal under
    // it gets none of a drop; while a question of the tool's waits (_asking),
    // the box takes none, and the drag shows that nothing would drop. Over the frame too, which
    // the outline goes round.
    DropArea {
        id: dropArea
        anchors.fill: parent
        z: 4
        // The DropHelper request whose paths the box waits for; 0 for none.
        property int _pendingFilesRequest: 0

        onEntered: function(drag) {
            if (view._asking) drag.accept(Qt.IgnoreAction)
        }
        onDropped: function(drop) {
            if (view._asking) return
            var got = DroppedPaths.split(drop.hasUrls ? drop.urls : [])
            if (got.files.length === 0) {
                var request = dropHelper.receiveDroppedFiles()
                if (request > 0) {
                    _pendingFilesRequest = request
                    drop.accept(Qt.CopyAction)
                    return
                }
            }
            var all = got.files.concat(got.links)
            if (all.length === 0) return
            drop.accept(Qt.CopyAction)
            view.insertPaths(all)
        }

        // The view outlined while a drag that would drop is over it, as a
        // terminal is, in the color of the box's focus.
        Rectangle {
            objectName: "repliesDropHighlight"
            anchors.fill: parent
            visible: dropArea.containsDrag && !view._asking
            color: Qt.rgba(view._dropColor.r, view._dropColor.g, view._dropColor.b, 0.12)
            border.width: 2
            border.color: view._dropColor
        }

        // DropHelper's written files, when they are the view's last drop: an
        // earlier one, or a terminal's, is not waited for.
        Connections {
            target: dropHelper
            function onFilesReady(id, paths) {
                if (id !== dropArea._pendingFilesRequest)
                    return
                dropArea._pendingFilesRequest = 0
                if (paths.length > 0)
                    view.insertPaths(paths)
            }
        }
    }

    // A press anywhere in the view, while a reply prints, shows the rest of
    // it (skipPrinting). On top of all, holding nothing: the press goes on
    // to what is under it.
    Item {
        anchors.fill: parent
        z: 1000
        PointHandler {
            enabled: view.printing
            acceptedButtons: Qt.AllButtons
            onActiveChanged: if (active) view.skipPrinting()
        }
    }
}
