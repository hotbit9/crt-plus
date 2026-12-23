// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The turn of the AI tool in a terminal, followed as the tool works: read from
// its transcript (AiSessionLookup.readTurn, or readTurns for a `reader` of its
// own) as a turn starts, for its prompt; every two seconds while it works, for
// what it says and reads on its way; as it ends, for its answer, and once more
// a moment later, for a tool that writes the end of its turn to its transcript
// after its screen. Only while `active`. For the Dashboard's details and a
// pane's Chat View.
import QtQuick
import "AiCatalog.js" as AiCatalog
import "LastTurn.js" as LastTurn
import "ToolPrompt.js" as ToolPrompt

Item {
    id: follower
    visible: false

    /// The terminal followed (a TerminalContainer); null for none.
    property QtObject terminal: null
    /// The tabs it is in: a tool down a remote login is named by its title.
    property var tabs: null
    property bool active: false
    /// Whether its pane works as its card in the Dashboard says
    /// (AiCatalog.stateInPane), which knows a tool that tells nothing by its
    /// title; set by the one that reads that.
    property bool cardWorks: false
    /// Who reads: "" for readTurn(), whose requests drop each other's; any
    /// other name for readTurns(), with `earlier` turns before the last.
    property string reader: ""
    property int earlier: 0

    /// A turn read: `transcript`, the map readTurn() or readTurns() gives,
    /// {} with no transcript to read, null while it is being read; and what
    /// the pane shows of the last turn (LastTurn.historyTurn), for what the
    /// transcript does not tell.
    signal read(var transcript, var history)
    /// The prompt at `at` in the transcript was given back (_givenBack()).
    signal takenBack(real at)
    /// What the one that reads took out of the tool's own prompt since the
    /// last read (RepliesView._takeToolDraft), a draft as ToolPrompt.draftOf
    /// reads it: what the tool's prompt held, which it holds no more.
    property var takenDraft: null

    /// Whether the terminal works, as `cardWorks` or its AI tool (aiState)
    /// said last: undefined until one of them is read after reset(). Then
    /// the readings still due while it does not.
    property var works
    property int readsLeft: 0
    /// Whether something is waited for that the tool writes without being
    /// seen to work meanwhile (a /compact, RepliesView._compactFrom): read
    /// every two seconds as while it works, until it is read.
    property bool expects: false

    // The read waited for, and what the pane showed as it was asked.
    property int _request: 0
    property var _shown

    /// Forget what was followed: another terminal, or the same one picked
    /// again.
    function reset() {
        _request = 0
        works = undefined
        readsLeft = 0
    }

    /// Read the turn now; `earlierNow`, when given, instead of `earlier`.
    function readNow(earlierNow) {
        var t = terminal
        if (!t) return
        var remote = !!tabs && tabs.isRemoteProcess(t.foregroundProcessName)
        var tool = t.aiRunning ? t.aiTool : remote ? AiCatalog.toolOfTitle(t.title) : ""
        if (tool === "") return
        var history = LastTurn.historyTurn(tool, t.recentText(200))
        var session = t.aiRunning ? t.aiSession : null
        if (session && session.program && session.sessionId) {
            _shown = history
            _request = appRoot.nextTurnRequest()
            if (reader === "")
                aiSessions.readTurn(_request, session.program, session.sessionId, session.folder || "")
            else
                aiSessions.readTurns(_request, reader, session.program, session.sessionId, session.folder || "",
                                     earlierNow !== undefined ? earlierNow : earlier)
            read(null, history)
        } else {
            _request = 0
            read({}, history)
        }
    }

    /// Seen to work or not: by its card, which knows a tool that tells
    /// nothing by its output, but says "waiting" while the badge of its pane
    /// is up, even as the tool works again; or by its AI tool's title and
    /// hooks, told as they change, so that a turn too quick for the card's
    /// reading counts too. Not read as it is first seen after reset(): the one
    /// that reset it reads it.
    function follow() {
        var now = cardWorks || (!!terminal && terminal.aiState === "working")
        if (now === works) return
        var seen = works !== undefined
        works = now
        if (!seen) return
        readNow()
        readsLeft = now ? 0 : 1
        timer.restart()
    }

    /// Something was just sent to it: read a moment after, and once more,
    /// should it not be seen to work on it.
    function afterSend() {
        readsLeft = 2
        timer.restart()
    }

    Connections {
        target: follower.terminal
        enabled: follower.active
        function onAiStateChanged() { follower.follow() }
    }
    Timer {
        id: timer
        interval: 2000
        repeat: true
        running: follower.active && (follower.works === true || follower.readsLeft > 0 || follower.expects)
        onTriggered: {
            if (follower.works !== true && follower.readsLeft > 0) follower.readsLeft--
            follower.readNow()
        }
    }
    Connections {
        target: aiSessions
        function onTurnRead(requestId, turn) {
            if (requestId !== follower._request || requestId === 0) return
            if (!follower._givenBack(turn)) follower.read(turn, follower._shown)
        }
    }
    /// Whether Claude Code gave back the prompt of the turn read: stopped
    /// before anything of its model's was written for it (`untouched`), it
    /// puts the prompt back into its own prompt and writes nothing (measured,
    /// 2.1.354), so only its prompt holding it again tells, or what was taken
    /// out of it. Then the turn is read with that prompt taken back, for
    /// every reader (AiSessionLookup.takeBackPrompt), this read not told.
    /// Escape later in a turn writes that the person stopped it, which ends
    /// it, and the prompt stays.
    function _givenBack(turn) {
        var t = terminal, taken = takenDraft
        takenDraft = null
        var session = t && t.aiRunning ? t.aiSession : null
        if (!turn || turn.untouched !== true || !session || t.aiTool !== "Claude Code" || session.program !== "claude"
                || !session.sessionId) return false
        if (!ToolPrompt.givenBack(ToolPrompt.draftOf(t.styledScreen(), t.aiTool), turn.prompt)
                && !ToolPrompt.givenBack(taken, turn.prompt)) return false
        aiSessions.takeBackPrompt(session.program, session.sessionId, turn.promptAt)
        takenBack(turn.promptAt)
        readNow()
        return true
    }
}
