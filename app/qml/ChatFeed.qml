// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's chat with its AI tool, told to the remote clients that show it
// (MSG_CHAT_FEED): the turns of its transcript, what the tool is doing, the
// prompts sent and a question waiting; and what a remote client asks for in
// it, carried out (carryOut). Read and answered with the same parts as the
// pane's Chat View (TurnFollower, SentPrompts, QuestionAnswer), of its own, so
// that it goes on whether or not that view is shown. Draws nothing. Made by
// TerminalContainer while a remote client has the chat open.
import QtQuick
import "AiCatalog.js" as AiCatalog
import "LastTurn.js" as LastTurn
import "PictureMarks.js" as PictureMarks
import "ToolFooter.js" as ToolFooter
import "ToolPrompt.js" as ToolPrompt
import "ToolQuestion.js" as ToolQuestion

Item {
    id: feed
    visible: false

    /// The pane's terminal (a TerminalContainer).
    property QtObject terminal: null
    /// Whether the pane is one that needs the person (SplitPane.agentNeedsPerson).
    property bool needsPerson: false
    /// Sends one message: function(kind, epoch, seq, json), whether it went.
    property var publish: null

    // ChatFeedKind
    readonly property int _state: 1
    readonly property int _turns: 2
    readonly property int _sent: 3
    readonly property int _question: 4
    readonly property int _gone: 5
    // MSG_CHAT_ACTION's action (carryOut)
    readonly property int _doSend: 1
    readonly property int _doStop: 2
    readonly property int _doPick: 3
    readonly property int _doTick: 4
    readonly property int _doWrite: 5
    readonly property int _doSkip: 6
    readonly property int _doGoOn: 7
    readonly property int _doOpenQuestion: 8
    readonly property int _doEarlier: 9
    readonly property int _doSendNow: 10

    /// The bytes a message's JSON may take, short of the protocol's limit.
    property int mostBytes: 240 * 1024
    // What a message of several turns grows to, so that the first ones show soon.
    readonly property int _batchBytes: 48 * 1024
    readonly property int _mostEarlier: 50
    readonly property int _mostPictures: 6

    /// Whether a remote client shows it. Not, it tells nothing, but a prompt
    /// taken on goes all the way, and what became of it is told at the next
    /// open().
    property bool active: false
    property real epoch: 0
    property int _seq: 0
    readonly property string tool: terminal && terminal.repliesEligible ? terminal.aiTool : ""
    readonly property bool _takesPictures: AiCatalog.pictureMark(tool) !== null

    /// Start the feed, or start it afresh, `earlier` turns before the last one
    /// in it: everything told again under a new epoch. With no tool known, as
    /// before the first look at the pane's processes, once one is; ended, if
    /// none is by then (toolGone).
    function open(earlier) {
        _earlier = Math.max(0, Math.min(_mostEarlier, Math.floor(earlier) || 0))
        active = true
        _toolWas = tool
        if (tool === "") toolGone.start()
        else _restart()
    }
    function _restart() {
        // Not an epoch it had before, nor one from before the app was started.
        epoch = Math.max(epoch + 1, Math.floor(Date.now() / 1000) % 0xf0000000)
        _seq = 0
        _told = ({})
        _toldState = _toldSent = _toldQuestion = _toldCommands = ""
        _loaded = false
        _loadedClock = _seenIdle = false
        _hasEarlier = false
        _note = ""
        _noteAt = -1
        _noteKept = -1
        _notesTurn = null
        _wokenWhen = -1
        _turnRests = false
        _lastReplyAt = -1
        _askedFor = ""
        turnRows.clear()
        follower.reset()
        asker.readAsking()
        // Or _tick would read first, and the turns go before the state.
        _askedAt = Date.now()
        _tick()
        _tellState()
        _tellSent()
        _tellQuestion()
        _readAll()
    }
    function _end(reason) {
        if (!active) return
        _tell(_gone, { reason: reason })
        active = false
    }
    function _tell(kind, body) {
        if (!active || !publish) return false
        if (!publish(kind, epoch, _seq, JSON.stringify(body))) return false
        _seq++
        return true
    }

    // The tool quit, or another one runs: not at once, as a look at the
    // pane's processes can miss it once.
    onToolChanged: {
        if (!active) return
        if (tool === "") toolGone.restart()
        else {
            toolGone.stop()
            if (tool !== _toolWas) _restart()
        }
        if (tool !== "") _toolWas = tool
    }
    property string _toolWas: ""
    Timer {
        id: toolGone
        interval: 3000
        onTriggered: if (feed.tool === "") feed._end("ended")
    }

    // ---- the transcript's turns

    readonly property string _session: {
        var s = terminal ? terminal.aiSession : null
        return s && s.sessionId && s.program === AiCatalog.processOf(tool) ? s.program + ":" + s.sessionId : ""
    }
    on_SessionChanged: {
        if (!active || tool === "") return
        prompts.otherSession()
        _restart()
    }
    property int _earlier: 20
    property bool _loaded: false
    property bool _hasEarlier: false
    // The session a read was asked for, when, and with how many earlier turns.
    property string _askedFor: ""
    property real _askedAt: 0
    property int _askedEarlier: 0
    // What was told of each turn and command, by its place: its JSON.
    property var _told: ({})
    // The last note, told with the state while Now would say it; then with the
    // turns, as those before it, and no more with the state (as
    // RepliesView._keepNote): where it is in the transcript, the last one so
    // told, and the turn they are of.
    property string _note: ""
    property real _noteAt: -1
    property real _noteKept: -1
    property var _notesTurn: null
    readonly property bool _noteStands: _working && prompts.compactFrom <= 0 && !(prompts.onItsWay && !_works)
    on_NoteStandsChanged: if (!_noteStands) _keepNote()
    function _keepNote() {
        if (_note === "" || !_notesTurn) return
        _noteKept = _noteAt
        _note = ""
        _tellTurns(_notesOf(_notesTurn))
        _soon()
    }
    // The most notes of a turn told, the last ones.
    readonly property int _mostNotes: 50
    // The most characters of one.
    readonly property int _noteMost: 4000
    // What `turn`'s tool said on its way, but the note the state tells: each
    // told once, never changed, right after its turn.
    function _notesOf(turn) {
        return (turn.notes || []).slice(-_mostNotes).filter(function(n) { return feed._note === "" || n.at !== feed._noteAt })
            .map(function(n) {
                return { key: "n" + n.at, at: turn.at, note: { turn: turn.at, at: n.at, when: feed._when(n), text: feed._cutTo(n.text, feed._noteMost) } }
            })
    }
    property real _wokenWhen: -1
    property bool _turnRests: false
    property real _lastReplyAt: -1
    property var _usage: ({})
    // The rows SentPrompts settles by, as RepliesView's.
    ListModel { id: turnRows }

    function _readAll() {
        _askedAt = Date.now()
        if (_session === "") {
            // None until its first prompt (Codex, Antigravity CLI).
            _loaded = true
            _tell(_turns, { loaded: true })
            return
        }
        _askedEarlier = _earlier
        follower.readNow(_earlier)
    }

    TurnFollower {
        id: follower
        terminal: feed.terminal
        tabs: typeof terminalTabs !== "undefined" ? terminalTabs : null
        active: feed.active && feed.tool !== ""
        cardWorks: feed._cardWorks
        expects: prompts.compactFrom > 0
        // Until the read with the earlier ones came, any other has them too.
        earlier: feed._askedEarlier
        reader: "feed " + appRoot.mintUuid()
        onRead: function(transcript, history) {
            if (transcript === null) {
                feed._askedFor = feed._session
                return
            }
            if (feed.active && feed._session !== "" && feed._askedFor === feed._session) feed._take(transcript)
        }
    }

    function _when(read) { return typeof read.when === "number" && read.when > 0 ? read.when : -1 }
    function _row(at, replyAt, mine, text, command) {
        for (var i = turnRows.count - 1; i >= 0; i--) {
            var row = turnRows.get(i)
            if (row.at === at && row.replyAt === replyAt) return
            if (row.at < at || (row.at === at && row.replyAt < replyAt)) break
        }
        turnRows.insert(i + 1, { at: at, replyAt: replyAt, mine: mine, text: text, command: command })
    }
    function _take(transcript) {
        var list = transcript.turns || [], commands = transcript.commands || []
        var last = list.length > 0 ? list[list.length - 1] : null
        var notes = last && last.notes || []
        _notesTurn = last
        _noteAt = notes.length > 0 ? notes[notes.length - 1].at : -1
        _note = _noteAt >= 0 && _noteAt === _noteKept ? "" : transcript.note || ""
        _wokenWhen = last && typeof last.wokenWhen === "number" && last.wokenWhen > 0 ? last.wokenWhen : -1
        _turnRests = !!last && !!last.ended && _wokenWhen < 0
        _usage = { read: transcript.read, written: transcript.written, context: transcript.context,
                   contextWindow: transcript.contextWindow }
        if (_askedEarlier > 0) {
            _hasEarlier = list.length > _askedEarlier && _askedEarlier < _mostEarlier
            _askedEarlier = 0
        }
        _takeWithdrawn(transcript.withdrawn || [])

        var newest = _lastReplyAt, newTurn = -1, news = [], i, j
        var lastWas = _lastTurnAt()
        for (i = 0; i < list.length; i++) {
            var t = list[i], from = LastTurn.fromOf(t.prompt), replies = []
            if (_told["t" + t.at] === undefined) newTurn = t.at
            _row(t.at, -1, true, from.text, false)
            for (j = 0; j < (t.replies || []).length; j++) {
                var r = t.replies[j]
                newest = Math.max(newest, r.at)
                replies.push({ at: r.at, when: _when(r), text: r.text || "", woken: !!r.woken, cut: false })
            }
            news.push({ key: "t" + t.at, at: t.at, turn: { at: t.at, when: _when(t), prompt: from.text,
                        sender: from.from === "" ? "" : LastTurn.fromLabel(from.from, from.name),
                        note: _cutTo(LastTurn.noteOf(from), _noteMost), ended: !!t.ended, cut: false,
                        replies: replies } })
            news = news.concat(_notesOf(t))
        }
        for (i = 0; i < commands.length; i++) {
            var c = commands[i]
            _row(c.at, -1, true, c.line, true)
            news.push({ key: "c" + c.at, at: c.at, command: { at: c.at, when: _when(c), line: c.line,
                        output: c.output || "", done: c.outAt >= 0 } })
        }
        if (_loaded && newest > _lastReplyAt) _startClock(-1)
        _lastReplyAt = newest
        _tellTurns(news)
        toolCommands.ask()
        _tellCommands()
        prompts.queueCompacts = (transcript.queued || []).indexOf("") >= 0
        prompts.settle(transcript.queued || [], transcript.queuedAt || [], transcript.commandTaken || "")
        if (!_loadedClock) {
            _loadedClock = true
            if (_working && !_seenIdle) _startClock(prompts.compactFrom > 0 ? prompts.compactFrom : _workingSince())
        }
        _soon()
        Qt.callLater(function() { if (!feed._noteStands) feed._keepNote() })
        // The end of the turn before a new last one, which the read of the
        // last alone leaves out (RepliesView._take).
        if (lastWas >= 0 && newTurn > lastWas) follower.readNow(1)
    }
    property bool _loadedClock: false
    function _lastTurnAt() {
        for (var i = turnRows.count - 1; i >= 0; i--)
            if (!turnRows.get(i).command) return turnRows.get(i).at
        return -1
    }

    function _bytes(json) { return sessionManager.chatBytes(json) }
    // `text` cut to `most` characters, not inside a pair of them.
    function _cutTo(text, most) {
        if (text.length <= most) return text
        var last = text.charCodeAt(most - 1)
        return text.substring(0, last >= 0xd800 && last < 0xdc00 ? most - 1 : most)
    }
    // A turn or a command in at most mostBytes: its longest texts cut, and
    // then, of a turn's many replies, the oldest left out.
    function _fit(item) {
        var most = mostBytes - 64
        var json = JSON.stringify(item)
        for (var limit = 60000; _bytes(json) > most && limit >= 200; limit = Math.floor(limit / 2)) {
            var small = JSON.parse(json)
            var parts = small.replies ? [[small, "prompt"]] : [[small, "output"], [small, "line"]]
            for (var r = 0; small.replies && r < small.replies.length; r++) parts.push([small.replies[r], "text"])
            for (var i = 0; i < parts.length; i++) {
                var whole = parts[i][0][parts[i][1]], cut = _cutTo(whole, limit)
                if (cut !== whole) {
                    parts[i][0][parts[i][1]] = cut
                    parts[i][0].cut = true
                }
            }
            json = JSON.stringify(small)
        }
        while (_bytes(json) > most) {
            var fewer = JSON.parse(json)
            if (!fewer.replies || fewer.replies.length < 2) break
            fewer.replies.splice(0, Math.ceil(fewer.replies.length / 2))
            fewer.cut = true
            json = JSON.stringify(fewer)
        }
        return json
    }
    // Those of `news` that are new or read otherwise than told, the newest
    // first, in messages of a size that shows soon.
    function _tellTurns(news) {
        news.sort(function(a, b) { return b.at - a.at })
        var turns = [], commands = [], notes = [], size = 0, keys = [], went = true
        function send(last) {
            if (!went || (keys.length === 0 && !last)) return
            var body = {}
            if (turns.length > 0) body.turns = turns
            if (commands.length > 0) body.commands = commands
            if (notes.length > 0) body.notes = notes
            if (last) body.loaded = true
            went = feed._tell(feed._turns, body)
            for (var k = 0; went && k < keys.length; k++) feed._told[keys[k][0]] = keys[k][1]
            turns = []
            commands = []
            notes = []
            keys = []
            size = 0
        }
        for (var i = 0; i < news.length; i++) {
            var item = news[i].turn || news[i].command || news[i].note
            var whole = JSON.stringify(item)
            if (_told[news[i].key] === whole) continue
            var json = _fit(item), bytes = _bytes(json)
            if (size > 0 && size + bytes > _batchBytes) send(false)
            if (news[i].turn) turns.push(JSON.parse(json))
            else if (news[i].command) commands.push(JSON.parse(json))
            else notes.push(JSON.parse(json))
            keys.push([news[i].key, whole])
            size += bytes
        }
        send(!_loaded)
        if (went) _loaded = true
    }

    // ---- the tool's slash commands, for a remote client's list of them

    ToolCommands {
        id: toolCommands
        tool: feed.tool
        session: feed.terminal ? feed.terminal.aiSession : null
        onListed: feed._tellCommands()
    }
    property string _toldCommands: ""
    // Once they are read and after the first turns; again when they changed.
    function _tellCommands() {
        if (!_loaded || !toolCommands.read) return
        var list = _commandsIn(200)
        if (_bytes(JSON.stringify(list)) > mostBytes - 64) list = _commandsIn(0)
        var json = JSON.stringify(list)
        if (json !== _toldCommands && _tell(_turns, { slash: list })) _toldCommands = json
    }
    // Each with at most `most` characters of what it does.
    function _commandsIn(most) {
        return toolCommands.all.map(function(c) {
            return { name: c.name, hint: c.hint || "", about: _cutTo(c.about || "", most), from: c.from || "", opens: !!c.opens }
        })
    }

    // ---- a prompt the tool gave back (TurnFollower._givenBack)

    function _takeWithdrawn(list) {
        for (var i = 0; i < list.length; i++) {
            var gone = list[i], key = "w" + gone.at
            if (_told[key] !== undefined) continue
            var known = _told["t" + gone.at] !== undefined
            _told[key] = ""
            prompts.withdraw(gone)
            for (var r = turnRows.count - 1; r >= 0; r--)
                if (turnRows.get(r).at === gone.at && !turnRows.get(r).command) turnRows.remove(r)
            delete _told["t" + gone.at]
            // Stopped from the remote client: the words go back to its box,
            // out of the tool's own prompt, where the next would go after them.
            if (terminal.stoppedByRemote() && _takeToolDraft(gone.at, gone.prompt)) continue
            if (known) _tell(_turns, { withdrawn: [{ at: gone.at }] })
        }
    }
    property var _draftWait: null
    function _takeToolDraft(at, prompt) {
        if (_draftWait || terminal.sendingParts || asker.asking) return false
        var draft = ToolPrompt.draftOf(terminal.styledScreen(), tool)
        if (!draft || !draft.atEnd || !ToolPrompt.givenBack(draft, prompt)) return false
        terminal.sendKeys(new Array(draft.keys + 1).join("\x7f"))
        follower.takenDraft = draft
        _draftWait = { at: at, text: LastTurn.fromOf(prompt).text, until: Date.now() + 1500 }
        return true
    }
    Timer {
        interval: 100
        repeat: true
        running: feed._draftWait !== null
        onTriggered: {
            var wait = feed._draftWait
            var now = ToolPrompt.draftOf(feed.terminal.styledScreen(), feed.tool)
            var empty = !!now && now.text === ""
            if (!empty && Date.now() < wait.until) return
            feed._draftWait = null
            feed._withdrawnDrafts = feed._withdrawnDrafts.concat([empty ? { at: wait.at, draft: wait.text } : { at: wait.at }])
            feed._tellDrafts()
        }
    }
    // Those taken out of the tool's prompt, until they are told: at the next
    // open(), when no remote client shows the chat any more.
    property var _withdrawnDrafts: []
    function _tellDrafts() {
        if (_loaded && _withdrawnDrafts.length > 0 && _tell(_turns, { withdrawn: _withdrawnDrafts })) _withdrawnDrafts = []
    }

    // ---- what the tool is doing

    property bool _cardWorks: false
    property var _footer: null
    function _readFooter() { if (terminal) _footer = terminal.toolFooter() }
    readonly property bool _works: follower.works === true
    readonly property var _caption: ToolFooter.caption(_footer)
    // As RepliesView's: its turn over, only agents in the background at work.
    readonly property bool _onlyBackground: AiCatalog.turnsForAgents(tool) && _turnRests && ToolFooter.agentsWork(_footer)
    readonly property bool _working: !asker.asking && ((_works && !_onlyBackground) || prompts.onItsWay)
    // What it left running, as RepliesView's waitingShown.
    LeftRunning {
        id: leftRunning
        tool: feed.tool
        session: feed.terminal ? feed.terminal.aiSessionId : ""
        footer: feed._footer
        shown: feed._turnRests && !feed._working && !asker.asking
        onWordsChanged: if (shown) feed._soon()
    }
    property real _since: 0
    property bool _seenIdle: false
    on_WorkingChanged: {
        if (!_working) {
            _seenIdle = !asker.asking || _seenIdle
            _readFooter()
        } else _startClock(prompts.compactFrom > 0 ? prompts.compactFrom
                         : _seenIdle || prompts.onItsWay || !_loaded ? -1 : _workingSince())
        _soon()
    }
    function _startClock(from) {
        var now = Date.now()
        _since = from > 0 && from <= now ? from : now
    }
    // When the turn it works on began, last had a reply, or it was woken.
    function _workingSince() {
        return Math.max(_lastTurnWhen(), _wokenWhen)
    }
    function _lastTurnWhen() {
        var at = _lastTurnAt()
        var told = at >= 0 ? _told["t" + at] : ""
        if (!told) return -1
        var turn = JSON.parse(told), since = turn.when
        if (turn.ended && _wokenWhen < 0) return -1
        for (var i = 0; i < turn.replies.length; i++) since = Math.max(since, turn.replies[i].when)
        return since
    }

    Timer {
        interval: 1000
        repeat: true
        running: feed.active && feed.tool !== ""
        onTriggered: feed._tick()
    }
    property int _ticks: 0
    function _tick() {
        var t = terminal
        asker.readAsking()
        _cardWorks = AiCatalog.stateInPane(needsPerson, t.aiState, t.title, Date.now() - t.lastOutputMs()) === "working"
        follower.follow()
        if (!_working && follower.works === false) _seenIdle = true
        prompts.tick(_works)
        if (_ticks++ % 2 === 0) _readFooter()
        _tellDrafts()
        // A read that never came.
        if (!_loaded && Date.now() - _askedAt > 4000) _readAll()
        var kept = _failed.filter(function(f) { return Date.now() - f.failedAt < 60000 })
        if (kept.length !== _failed.length) _failed = kept
        _tellState()
        _tellSent()
        _tellQuestion()
    }
    // What changed told together, once the change is whole.
    property bool _due: false
    function _soon() {
        if (_due) return
        _due = true
        Qt.callLater(_tellAll)
    }
    function _tellAll() {
        _due = false
        if (!active || tool === "") return
        _tellState()
        _tellSent()
        _tellQuestion()
    }

    property string _toldState: ""
    // What of the profile's words for Now is told.
    readonly property int _wordsMost: 200
    // Whether the last state had none of the tool's words.
    property bool _wordless: false
    function _hex(c) { return String(c).replace(/^#[0-9a-f]{2}([0-9a-f]{6})$/i, "#$1") }
    function _tellState() {
        var p = terminal.profileSettings, look = terminal.repliesLookShown
        var body = {
            v: 1,
            features: _takesPictures ? ["pictures"] : [],
            tool: AiCatalog.processOf(tool),
            toolName: tool,
            working: _working,
            canStop: AiCatalog.interruptKeys(tool) !== "" && !asker.asking && (_works || prompts.onItsWay),
            canSendNow: AiCatalog.sendNowKeys(tool) !== "" && prompts.queuedCount > 0 && !prompts.compacting && !asker.asking,
            look: look === "crtPlus" ? "crtPlus" : look === "profileFont" ? "colorsAndFont" : "colors",
            maxPictures: _takesPictures ? _mostPictures : 0,
            hasEarlier: _hasEarlier
        }
        if (_working) {
            body.since = _since
            body.note = prompts.compactFrom > 0 ? _cutTo(terminal.nowWords.compacting, _wordsMost)
                                                : prompts.onItsWay && !_works ? "" : _cutTo(_note, _noteMost)
        }
        var wordless = _working && body.note === ""
        if (wordless && !_wordless) terminal.nowWords.pickNext(feed)
        _wordless = wordless
        if (wordless && terminal.nowWords.own !== "") body.thinking = _cutTo(terminal.nowWords.own, _wordsMost)
        if (leftRunning.shown && leftRunning.words !== "") body.rest = leftRunning.words
        for (var key in _usage)
            if (typeof _usage[key] === "number" && _usage[key] > 0) body[key] = _usage[key]
        if (_caption.work !== "" || _caption.left !== "")
            body.caption = { work: _caption.work, left: _caption.left,
                             low: !!_footer && _footer.left >= 0 && _footer.left <= 10 }
        if (p) {
            body.fg = _hex(p.fontColor)
            body.bg = _hex(p.backgroundColor)
        }
        var json = JSON.stringify(body)
        if (json !== _toldState && _tell(_state, body)) _toldState = json
    }

    // ---- the prompts sent

    SentPrompts {
        id: prompts
        terminal: feed.terminal
        tool: feed.tool
        session: feed._session
        turns: turnRows
        onOnItsWayChanged: feed._soon()
        onQueuedCountChanged: feed._soon()
        onSettled: feed._soon()
        onDropped: feed._soon()
        onCompactStarted: function(from) { feed._startClock(from) }
        onCompactEnded: feed._startClock(-1)
    }
    // Its own ids of the prompts sent, and how many pictures each has, by when
    // it was sent (SentPrompts.model's since).
    property var _known: ({})
    // The one being typed: { id, text, since, pictures }.
    property var _sending: null
    // Those the tool was not given: the same, with a reason, and failedAt.
    property var _failed: []
    on_SendingChanged: _soon()
    on_FailedChanged: _soon()
    property string _toldSent: ""
    function _tellSent() {
        var list = [], i, most = 60000
        for (i = 0; i < _failed.length; i++) {
            var f = _failed[i]
            list.push({ id: f.id, text: _cutTo(f.text, most), since: f.since, pictures: f.pictures, state: "failed", reason: f.reason })
        }
        for (i = 0; i < prompts.model.count; i++) {
            var e = prompts.model.get(i)
            if (!_known[e.since]) _known[e.since] = { id: appRoot.mintUuid(), pictures: 0 }
            list.push({ id: _known[e.since].id, text: _cutTo(PictureMarks.numbered(e.text), most), since: e.since, pictures: _known[e.since].pictures,
                        state: e.queued ? "queued" : "onItsWay", reason: "" })
        }
        if (_sending)
            list.push({ id: _sending.id, text: _cutTo(_sending.text, most), since: _sending.since,
                        pictures: _sending.pictures, state: "sending", reason: "" })
        var json = JSON.stringify(list)
        if (json === (_toldSent || "[]")) return
        while (_bytes(JSON.stringify({ sent: list })) > mostBytes && most > 100) {
            most = Math.floor(most / 2)
            for (i = 0; i < list.length; i++) list[i].text = _cutTo(list[i].text, most)
        }
        if (_tell(_sent, { sent: list })) _toldSent = json
    }
    // One sent from the pane's own Chat View.
    Connections {
        target: feed.terminal
        enabled: feed.active
        function onPromptGiven(text, by) {
            if (by === feed) return
            prompts.add(text)
            follower.afterSend()
            feed._soon()
        }
        function onRepliesLookShownChanged() { feed._soon() }
    }

    // ---- the question waiting

    QuestionAnswer {
        id: asker
        terminal: feed.terminal
        sentAt: feed.terminal ? feed.terminal.promptSentAt : 0
        onWordsWanted: {
            var words = feed._words
            feed._words = ""
            if (words !== "") Qt.callLater(asker.answerWords, words)
            feed._soon()
        }
        onAskingChanged: feed._soon()
        onQuestionChanged: feed._nameQuestion()
        onAnsweringChanged: feed._soon()
        onAnswerNoteChanged: {
            if (answerNote !== "") feed._words = ""
            feed._soon()
        }
        onWritingInChanged: feed._soon()
    }
    // The question's id, a new one for another question or the same asked
    // again; and the words an answer waits to type.
    property string questionId: ""
    property var _named: null
    property string _words: ""
    function _nameQuestion() {
        var q = asker.question
        if (!asker.listed) {
            if (!q.asked) {
                _named = null
                questionId = ""
                _words = ""
            }
        } else if (!_named || !ToolQuestion.sameQuestion(q, _named)) {
            _named = q
            questionId = appRoot.mintUuid()
        }
        _soon()
    }
    property string _toldQuestion: ""
    function _tellQuestion() {
        var q = asker.question, body = {}
        if (asker.listed) {
            if (questionId === "") _nameQuestion()
            var free = ToolQuestion.writeIn(q), ticks = ToolQuestion.ticks(q)
            body = {
                id: questionId, text: _cutTo(q.text || "", 40000),
                options: q.options.map(function(o, i) {
                    var out = { title: _cutTo(o.title || o.label || "", 2000), note: _cutTo(o.note || "", 2000),
                                lasting: ToolQuestion.lasting(o) }
                    if (ticks) out.checked = o.checked === true
                    if (i === free) out.words = true
                    return out
                }),
                first: ToolQuestion.firstChoice(q), ticks: ticks, canSkip: asker.skipKeys !== "",
                skipWord: ToolQuestion.skipWord(q), goesOn: ToolQuestion.goesOn(q), writing: asker.writingIn,
                answering: asker.answering || _words !== "", answerNote: asker.answerNote
            }
        } else if (q.asked) {
            body = { menu: true }
        } else if (q.closed) {
            body = { closed: q.closed }
        }
        var json = JSON.stringify(body)
        if (json !== (_toldQuestion || "{}") && _tell(_question, body)) _toldQuestion = json
    }

    // ---- what a remote client asks for

    /// Carry out `action` (_doSend and those after it) with `args`, its JSON read;
    /// answer(outcome) once, as main.qml's _remoteActionStatus takes it. What
    /// comes of it later is told in the feed.
    function carryOut(action, args, answer) {
        if (!active || tool === "" || !terminal.aiRunningNow()) {
            answer("gone")
            return
        }
        switch (action) {
        case _doSend: _send(args, answer); return
        case _doStop: _stop(answer); return
        case _doPick:
        case _doTick:
        case _doWrite:
        case _doSkip:
        case _doGoOn: _answerQuestion(action, args, answer); return
        case _doOpenQuestion:
            asker.openQuestion()
            answer(asker.answering ? "ok" : "gone")
            return
        case _doEarlier:
            _earlier = Math.max(_earlier, Math.min(_mostEarlier, Math.floor(Number(args.earlier)) || 0))
            if (_session !== "") {
                _askedEarlier = _earlier
                follower.readNow(_earlier)
            }
            answer("ok")
            return
        case _doSendNow: _sendNow(answer); return
        }
        answer("unknown")
    }

    function _answerQuestion(action, args, answer) {
        if (asker.answering || _words !== "" || terminal.sendingParts) {
            answer("busy")
            return
        }
        asker.readAsking()
        if (!asker.listed || questionId === "" || args.question !== questionId) {
            answer("gone")
            return
        }
        var q = asker.question, i = args.option
        var ofOption = action === _doPick || action === _doTick || action === _doWrite
        if (ofOption && !(typeof i === "number" && i % 1 === 0 && i >= 0 && i < q.options.length)) {
            answer("failed")
            return
        }
        if (action === _doPick || action === _doTick) {
            asker.answerQuestion(i)
        } else if (action === _doWrite) {
            var words = ToolQuestion.oneLine(String(args.text === undefined ? "" : args.text))
            if (words === "" || i !== ToolQuestion.writeIn(asker.writingIn && _named ? _named : q)) {
                answer("failed")
                return
            }
            if (asker.writingIn) asker.answerWords(words)
            else {
                _words = words
                asker.answerQuestion(i)
            }
        } else if (action === _doSkip) {
            asker.skipQuestion()
        } else {
            asker.goOn()
        }
        // Not taken up at all: its note says why, in the feed too.
        var up = asker.answering || asker.writingIn || asker.answerNote === ""
        if (!up) _words = ""
        answer(up ? "ok" : "failed")
        _soon()
    }

    // As RepliesView.interrupt(): the tool's own key, never into a question,
    // twice for one that takes it so, once in 1.5 s, after the Return of a
    // prompt just sent.
    function _stop(answer) {
        var keys = AiCatalog.interruptKeys(tool), now = Date.now()
        if (asker.readAsking()) {
            answer("busy")
            return
        }
        if (keys === "") {
            answer("failed")
            return
        }
        answer("ok")
        if (now - terminal.toolStoppedAt < 1500 || !(_works || prompts.onItsWay)) return
        terminal.toolStoppedAt = now
        terminal.remoteStoppedAt = now
        stopKeys.twice = AiCatalog.interruptsTwice(tool)
        stopKeys.interval = Math.max(1, terminal.promptSentAt + terminal.keysDelay - now)
        stopKeys.restart()
    }
    Timer {
        id: stopKeys
        property bool twice: false
        onTriggered: {
            if (feed.tool === "" || asker.readAsking()) return
            feed.terminal.sendKeys(AiCatalog.interruptKeys(feed.tool))
            follower.afterSend()
            if (!twice) return
            twice = false
            interval = 300
            restart()
        }
    }

    // As RepliesView.sendNow(): the tool takes what waits in its queue now.
    // Only with something there, as the keys send a draft of the tool's own
    // too; once in 1.5 s, and after the Return of a prompt just sent.
    property real _sentNowAt: 0
    function _sendNow(answer) {
        var now = Date.now()
        if (AiCatalog.sendNowKeys(tool) === "") {
            answer("failed")
            return
        }
        if (prompts.compacting || asker.readAsking()) {
            answer("busy")
            return
        }
        answer("ok")
        if (now - _sentNowAt < 1500 || prompts.queuedCount === 0) return
        _sentNowAt = now
        sendNowKeys.interval = Math.max(1, terminal.promptSentAt + terminal.keysDelay - now)
        sendNowKeys.restart()
    }
    Timer {
        id: sendNowKeys
        onTriggered: {
            if (feed.tool === "" || !feed.terminal.aiRunningNow() || prompts.compacting
                    || prompts.queuedCount === 0 || asker.readAsking()) return
            feed.terminal.sendKeys(AiCatalog.sendNowKeys(feed.tool))
            follower.afterSend()
        }
    }

    // A prompt, typed only into the tool's own prompt found empty: one the
    // person left there unsent, or a question come meanwhile, keeps it back.
    // Whole or not at all (TerminalContainer.sendPromptWhole). One whose id was
    // taken on before is answered so, and nothing done.
    function _send(args, answer) {
        var id = args.id, given = args.parts, parts = [], text = "", pictures = 0
        if (typeof id !== "string" || !/^[0-9a-f-]{36}$/i.test(id) || !Array.isArray(given) || given.length === 0) {
            answer("failed")
            return
        }
        if (terminal.remotePromptIds.indexOf(id) >= 0) {
            answer("ok")
            return
        }
        for (var i = 0; i < given.length; i++) {
            var part = given[i] || {}
            if (typeof part.picture === "string") {
                var path = _takesPictures ? sessionManager.pastedPicture(part.picture) : ""
                if (path === "" || ++pictures > _mostPictures) {
                    answer("failed")
                    return
                }
                parts.push({ picture: path })
                text += "[Image #" + pictures + "]"
            } else if (typeof part.text === "string") {
                if (part.text !== "") parts.push({ text: part.text })
                text += part.text
            } else {
                answer("failed")
                return
            }
        }
        if (text.trim() === "") {
            answer("failed")
            return
        }
        if (_waiting || _sending) {
            answer("busy")
            return
        }
        _waiting = { id: id, parts: parts, text: text, pictures: pictures, answer: answer, until: Date.now() + 2500 }
        _tryToSend()
    }
    property var _waiting: null
    Timer {
        interval: 100
        repeat: true
        running: feed._waiting !== null
        onTriggered: feed._tryToSend()
    }
    function _tryToSend() {
        var w = _waiting, why = ""
        if (!active || !terminal.aiRunning) {
            _waiting = null
            w.answer("gone")
            return
        }
        var draft = ToolPrompt.draftOf(terminal.styledScreen(), tool)
        if (asker.readAsking() || terminal.sendingParts || _draftWait || Date.now() - terminal.promptSentAt < 600) why = "busy"
        else if (draft && draft.text.trim() !== "") why = "line waiting"
        if (why !== "") {
            if (Date.now() < w.until && !asker.asking) return
            _waiting = null
            w.answer(why)
            return
        }
        _waiting = null
        terminal.rememberRemotePrompt(w.id)
        _failed = _failed.filter(function(f) { return f.id !== w.id })
        _sending = { id: w.id, text: w.text, since: Date.now(), pictures: w.pictures }
        w.answer("ok")
        terminal.sendPromptWhole(w.parts, function() {
            // Return goes now: from here on it is the tool's.
            var since = prompts.add(w.text)
            feed._known[since] = { id: w.id, pictures: w.pictures }
            feed._sending = null
            feed.terminal.promptGiven(w.text, feed)
            follower.afterSend()
        }, function(reason) {
            var was = feed._sending
            feed._sending = null
            feed.terminal.forgetRemotePrompt(w.id)
            feed._failed = feed._failed.concat([{ id: w.id, text: w.text, since: was ? was.since : Date.now(),
                                                  pictures: w.pictures, reason: reason, failedAt: Date.now() }])
        })
    }
}
