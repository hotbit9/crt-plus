/*******************************************************************************
* Copyright (c) 2013-2021 "Filippo Scognamiglio"
* https://github.com/Swordfish90/cool-retro-term
*
* This file is part of cool-retro-term.
*
* cool-retro-term is free software: you can redistribute it and/or modify
* it under the terms of the GNU General Public License as published by
* the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
* GNU General Public License for more details.
*
* You should have received a copy of the GNU General Public License
* along with this program.  If not, see <http://www.gnu.org/licenses/>.
*******************************************************************************/
import QtQuick 2.2
import QtQuick.Controls 2.0
import Qt5Compat.GraphicalEffects

import "utils.js" as Utils
import "AiCatalog.js" as AiCatalog
import "DroppedPaths.js" as DroppedPaths
import "SlashCommands.js" as SlashCommands

ShaderTerminal {
    property string initialWorkDir: ""
    property bool autoFocusOnStart: true
    // Split pane properties — passed via createObject() initial properties
    property string shellCommand: ""    // Program to run instead of default shell
    property var shellArgs: []          // Arguments for shellCommand
    property string initialSendText: "" // Text sent after prompt detection
    property string _attachSessionId: "" // Daemon session UUID to attach to (restore mode)
    // An unconfirmed note lineage carried across a restart (see SplitPane).
    property string _pendingNoteMigrationFrom: ""
    property int _savedRows: 0          // Saved terminal rows for scrollback restore
    property int _savedCols: 0          // Saved terminal cols for scrollback restore
    property double _attachCreatedAt: 0 // Saved original creation time (UNIX seconds) for restore
    property alias windowId: terminal.windowId
    property alias isWindowFounder: terminal._isWindowFounder
    property alias tabIndex: terminal.tabIndex
    property alias customTitle: terminal.customTitle
    property alias customWindowTitle: terminal.customWindowTitle
    property alias tabUuid: terminal.tabUuid
    property alias paneIndex: terminal.paneIndex
    property alias paneCount: terminal.paneCount
    property alias paneMain: terminal.paneMain
    property alias panePlace: terminal.panePlace
    property alias paneName: terminal.paneName
    property var _connectionToken: null  // Used by SplitPane to invalidate stale signal handlers
    // Which SplitPane leaf currently owns this terminal's badge. MUST be declared:
    // QML refuses to assign an undeclared property ("Cannot assign to non-existent
    // property"), and SplitPane sets this first in _connectTerminalToPane, so an
    // undeclared one aborts the whole rebind before any signal is connected.
    property var _owningPane: null
    signal openInSplitRequested(var termProps)
    signal webLinkRequested(string url)
    signal fileOpenRequested(string path, int line)
    property alias title: terminal.title
    property alias currentDir: terminal.currentDir
    property alias foregroundProcessName: terminal.foregroundProcessName
    property alias foregroundProcessLabel: terminal.foregroundProcessLabel
    readonly property alias gitBranch: terminal.gitBranch
    readonly property alias gitDirty: terminal.gitDirty
    readonly property alias gitHost: terminal.gitHost
    readonly property alias gitRemoteUrl: terminal.gitRemoteUrl
    property alias gitWanted: terminal.gitWanted
    property alias terminalSize: terminal.terminalSize
    property alias remoteOwnsSize: terminal.remoteOwnsSize
    property alias remoteWatching: terminal.remoteWatching
    property alias remoteControllerName: terminal.remoteControllerName
    // Resolved effective auto-answer policy for this pane (see
    // TerminalTabs.pushAutoAnswerPolicy). Pane-local so the deferred
    // onSessionIdChanged send always carries the last resolved value.
    property alias autoAnswerEffective: terminal.autoAnswerEffective
    // Explicit per-pane override flag (set by the daemon receive path); read by
    // TerminalTabs.pushAutoAnswerPolicy to avoid stomping remotely-set panes.
    property alias autoAnswerExplicit: terminal.autoAnswerExplicit
    // Set when THIS pane's armed trigger-phrase set was chosen deliberately --
    // by a remote, or from the pane's own context menu. Guards it against the
    // bulk re-seed a global settings edit triggers.
    property alias autoAnswerPhrasesExplicit: terminal.autoAnswerPhrasesExplicit
    readonly property bool remoteControlOverlayVisible: remoteControlLoader.item
                                                     && remoteControlLoader.item.visible
    // Whether a remote client attached to this pane's session locks the pane
    // here: the overlay below covers it and its terminal takes no input, until
    // Restore Control. Settings > Remote Access can leave the pane live instead
    // (appSettings.lockRemotePanes); bound, so turning it either way applies to
    // a pane that already has a client attached.
    readonly property bool remoteLocked: terminal.remoteOwnsSize && appSettings.lockRemotePanes
    property bool sessionSizeActive: true
    property bool backgroundSizeActive: false
    signal sessionFinished()
    signal foregroundProcessChanged()
    signal activated()
    signal bellRequested()
    signal activityDetected()
    // Bubbled from PreprocessedTerminal when the daemon pushes a per-session
    // auto-answer policy change (remote toggle / attach). Receive path only.
    signal autoAnswerPolicyPushed(bool enabled)
    signal sessionReplaced()
    signal attentionAcknowledged()

    profileSettings: terminalWindow.profileSettings

    property bool loadBloomEffect: profileSettings.bloom > 0 || profileSettings._frameShininess > 0

    id: mainShader
    opacity: profileSettings.windowOpacity * 0.3 + 0.7

    source: terminal.mainSource
    burnInEffect: terminal.burnInEffect
    virtualResolution: terminal.virtualResolution
    marginFraction: terminal.marginFraction
    screenResolution: Qt.size(
        mainShader.width * Screen.devicePixelRatio * appSettings.windowScaling,
        mainShader.height * Screen.devicePixelRatio * appSettings.windowScaling
    )
    bloomSource: bloomSourceLoader.item

    PreprocessedTerminal {
        id: terminal
        profileSettings: mainShader.profileSettings
        initialWorkDir: mainShader.initialWorkDir
        autoFocusOnStart: mainShader.autoFocusOnStart
        shellCommand: mainShader.shellCommand
        shellArgs: mainShader.shellArgs
        initialSendText: mainShader.initialSendText
        _attachSessionId: mainShader._attachSessionId
        _pendingNoteMigrationFrom: mainShader._pendingNoteMigrationFrom
        _savedRows: mainShader._savedRows
        _savedCols: mainShader._savedCols
        _attachCreatedAt: mainShader._attachCreatedAt
        sessionSizeActive: mainShader.sessionSizeActive
        backgroundSizeActive: mainShader.backgroundSizeActive
        anchors.fill: parent
        onSessionFinished: mainShader.sessionFinished()
        onForegroundProcessChanged: mainShader.foregroundProcessChanged()
        onActivated: mainShader.activated()
        onBellRequested: mainShader.bellRequested()
        onSessionReplaced: mainShader.sessionReplaced()
        onAttentionAcknowledged: mainShader.attentionAcknowledged()
        // A remote client named this pane: applied to the pane showing this
        // terminal, as the Rename Pane dialog applies a name.
        onPaneRenameRequested: function(name) {
            if (typeof terminalTabs !== "undefined" && terminalTabs)
                terminalTabs.applyRemotePaneName(mainShader, name)
        }
        onNoteStateChanged: mainShader.noteStateChanged()
        onNoteRejected: function(requestId, status, windowScope, currentText, sessionId) {
            mainShader.noteRejected(requestId, status, windowScope, currentText, sessionId)
        }
        onNoteAccepted: function(requestId, windowScope, sessionId) {
            mainShader.noteAccepted(requestId, windowScope, sessionId)
        }
        onNoteWritesAbandoned: function(requestIds) {
            mainShader.noteWritesAbandoned(requestIds)
        }
        onActivityDetected: mainShader.activityDetected()
        onAutoAnswerPolicyPushed: function(enabled) { mainShader.autoAnswerPolicyPushed(enabled) }
        onOpenInSplitRequested: function(termProps) { mainShader.openInSplitRequested(termProps) }
        onWebLinkRequested: function(url) { mainShader.webLinkRequested(url) }
        onFileOpenRequested: function(path, line) { mainShader.fileOpenRequested(path, line) }
    }

    // Deferred repaint after tab activation — catches content that was still
    // rendering when the immediate Qt.callLater(updateSources) ran.
    Timer {
        id: _deferredRepaintTimer
        interval: 100
        repeat: false
        onTriggered: terminal.updateSources()
    }

    function activate() {
        if (repliesShown && repliesLoader.item)
            repliesLoader.item.takeKeyboard()
        else
            terminal.mainTerminal.forceActiveFocus()
        if (!terminal.completeRestoreLayoutFix())
            terminal.scheduleRestoreLayoutFix()
        // Immediate update grabs the current frame.
        Qt.callLater(terminal.updateSources)
        // Deferred second update catches content that was still rendering
        // when the first grab ran (e.g., heavy output from a remote client
        // session that continued while the tab was in the background).
        _deferredRepaintTimer.restart()
    }

    function refreshDisplay() {
        if (!terminal.completeRestoreLayoutFix())
            terminal.repairRestoreLayout()
    }

    function getDaemonSessionId() { return terminal.getDaemonSessionId() }
    // A press its pane held, given (PreprocessedTerminal.takeHeldMouse);
    // `point` in this item, which the terminal fills.
    function takeHeldMouse(kind, point) { terminal.takeHeldMouse(kind, point) }
    function liveCurrentDir() { return terminal.liveCurrentDir() }
    function isRemoteSession() { return terminal._isRemoteSession() }
    function openFileInSplit(path, line, orientation) { terminal.openFileInSplit(path, line, orientation) }
    function actionOpenFolderInSplit(path, orientation) { terminal.actionOpenFolderInSplit(path, orientation) }
    // The AI session of this pane, for its note window (PreprocessedTerminal.aiSession).
    function aiSessionForNote() { return terminal.aiSessionForNote() }
    // ...and as it is held now, without a look at the pane's process. Set
    // on a new pane, a closed tab's put back (SplitPane._restoreLeaf).
    property alias aiSession: terminal.aiSession
    // The AI tool of this pane, for the Dashboard: whether one runs, its name,
    // what it works on and does, and whether it works again after it asked for
    // attention.
    readonly property alias aiRunning: terminal.aiRunning
    readonly property alias aiTool: terminal.aiTool
    readonly property alias aiTask: terminal.aiTask
    readonly property alias aiState: terminal.aiState
    readonly property alias aiWentOn: terminal.aiWentOn

    // ---- Chat View (RepliesView)
    /// The person's switch: the pane shows its AI tool's turns instead of the
    /// terminal, which goes on running under them. Only for a tool whose
    /// replies can be told apart from the rest of its output; it turns itself
    /// off as the tool goes, so that what comes next in the pane (its shell,
    /// another tool) is not hidden.
    property bool repliesOnly: false
    readonly property bool repliesEligible: terminal.aiRunning && AiCatalog.showsReplies(terminal.aiTool)
    readonly property bool repliesShown: repliesOnly && repliesEligible
    /// The view while it is loaded: from on until it has faded out.
    readonly property Item repliesView: repliesLoader.item
    property bool _repliesLoaded: false
    /// The view's text size, in steps from its font's own (RepliesView.zoomBy),
    /// a pinch's and a trackpad's in between (RepliesView.zoomToSize), the
    /// system's and the terminal's apart: here, as the view is made again
    /// each time it is shown, so that the pane keeps them for as long as the
    /// app runs.
    property real repliesZoom: 0
    property real repliesTerminalZoom: 0
    /// The clock of the view's Now line as the view went, while it ran:
    /// { session, turnAt, replyAt, wokenWhen, from } (RepliesView._keepClock),
    /// null for none. Here, so that a view made again goes on with it.
    property var repliesClock: null
    /// What was in the view's prompt box as it went and could not go into
    /// the tool's own prompt (RepliesView._handDraftOver): { text, pictures,
    /// next }, the box's text, its pictures by their number in it and the
    /// number of the next; null for none. The box takes it back as the view
    /// shows again.
    property var repliesDraft: null
    /// What went from the view's box into the tool's own prompt as it went,
    /// as repliesDraft: the box takes it back, its pictures with it, while
    /// that prompt still holds it as it went (RepliesView._takeToolDraft).
    property var repliesHanded: null
    /// The view's prompts sent and not read as turns yet as it went
    /// (RepliesView._keepSent): { session, rows, workedAt }, null for none.
    /// Here, so that a view made again meanwhile still shows them: a /compact
    /// is written only once it is done, a minute or more later.
    property var repliesSent: null
    /// The view's own frame Size and Radius (0 to 1 each), set by dragging
    /// its frame's corners as a browser pane's are (SplitPane.setPaneFrame);
    /// -1 for none: Settings > Chat > Chat Frame's. Here, so that they go
    /// with the terminal, as its profile's frame of its own does; saved in
    /// the split tree (SplitPane._saveOwnFrame). Each until its own in
    /// Settings is changed.
    property real chatFrameSize: -1
    property real chatFrameRadius: -1
    /// How the view looks, picked for this pane (Pane > Chat View Look),
    /// one of ApplicationSettings.repliesLooks; "" for none: Settings >
    /// Chat's (repliesLookShown). Saved in the split tree with the pane
    /// (SplitPane._saveOwnFrame).
    property string repliesLook: ""
    readonly property string repliesLookShown: repliesLook !== "" ? repliesLook : appSettings.repliesLook
    // Not `enabled` while there are none: the QtQuick 2.2 imported here
    // has a Connections without it.
    Connections {
        target: appSettings
        function onChatFrameSizeChanged() { mainShader.chatFrameSize = -1 }
        function onChatFrameRadiusChanged() { mainShader.chatFrameRadius = -1 }
    }
    /// The cards pinned in the view (its card menu), oldest first: { key,
    /// label, mine, text, when }, `key` the card's (RepliesView.pinKeyOf),
    /// `when` the time it was pinned. Here, for as long as the app runs, as
    /// the zoom is; a pin keeps its words after its turn has gone from what
    /// the view reads. The pane header lists them.
    property var repliesPins: []
    function isReplyPinned(key) {
        for (var i = 0; i < repliesPins.length; i++)
            if (repliesPins[i].key === key) return true
        return false
    }
    function pinReply(pin) {
        if (pin.key !== "" && !isReplyPinned(pin.key)) repliesPins = repliesPins.concat([pin])
    }
    function unpinReply(key) {
        repliesPins = repliesPins.filter(function(pin) { return pin.key !== key })
    }
    function unpinAllReplies() { repliesPins = [] }
    /// The diagrams in the view shown in color though the pane's profile is
    /// of one phosphor (RepliesView's DiagramPart, its Color), by their names
    /// (DiagramPart.colorKey): { name: true }. Here, for as long as the app
    /// runs, as the pins are.
    property var repliesColorDiagrams: ({})
    /// The tool's replies read aloud as they come while the view shows
    /// (RepliesView, the `speech` service): the person's switch, the view's
    /// speaker button and Pane > Read Chat Aloud, kept for as long as the
    /// app runs, as the zoom is. Turned off, what of the pane's is read or
    /// waits to be stops.
    property bool repliesAloud: false
    /// What the pane's replies are named by in the speech queue, each
    /// "<this><turn>:<reply>" (RepliesView._speechIdOf): one pane's stopped
    /// leaves the others' (SpeechService.stop, by an id's start).
    readonly property string repliesSpeechPrefix: "replies " + _ownDashboardId + ":"
    onRepliesAloudChanged: if (!repliesAloud) speech.stop(repliesSpeechPrefix)
    /// The pinned card `key` to bring into sight: the view turned on, and
    /// scrolled to it once it has read it (RepliesView.seekPinned). False,
    /// nothing done, while the view cannot be shown.
    property string repliesSeek: ""
    function showPinnedReply(key) {
        if (!repliesEligible) return false
        repliesSeek = key
        repliesOnly = true
        if (repliesLoader.item) repliesLoader.item.seekPinned()
        return true
    }
    /// The terminal's text as the view in its font starts from it
    /// (repliesLookShown): its font's family, and
    /// its height on the screen, a bitmap font's pixels as many times over as
    /// the screen draws them (FontManager's screenScaling; 1 for the others).
    readonly property string textFamily: terminal.mainTerminal.font.family
    readonly property real textPixelSize: terminal.mainTerminal.font.pixelSize * terminal.screenScaling
    readonly property bool textIsBitmap: profileSettings.fontManager.lowResolutionFont
    readonly property bool textHasBold: profileSettings.fontManager.hasBoldFace(textFamily)
    onRepliesEligibleChanged: if (!repliesEligible) {
        repliesOnly = false
        _repliesBack = null
    }
    onRepliesOnlyChanged: {
        if (repliesOnly && !repliesEligible) repliesOnly = false
        if (repliesOnly) _repliesBack = null
    }

    // ---- away from the Chat View for a menu of the tool's (RepliesView.send)
    /// A slash command sent from the view that opens a menu or a dialog of
    /// the tool's (SlashCommands.js `opens`), `line` as it was sent, `after`
    /// where the newest turn was in the transcript then: the terminal shown,
    /// where the person answers it, and the view again once the tool has
    /// written that command and what it said back to its transcript (its
    /// "commands"), which Claude Code does as the menu closes ("Set model to
    /// …", "… dialog dismissed"); also once its session is another (/resume,
    /// /clear). Given up after ten minutes, when the person shows the view
    /// again themselves (⌃⌘R), or as the tool goes. A tool whose transcript
    /// has no commands (SlashCommands.recorded) comes back only with another
    /// session; one whose session is not known, not at all.
    property var _repliesBack: null
    property int _repliesBackRequest: 0
    readonly property int _repliesBackMost: 600000   // ten minutes
    readonly property string _repliesBackReader: "replies back " + appRoot.mintUuid()
    function repliesAwayFor(line, after) {
        var s = terminal.aiSession
        if (!s || !s.program || !s.sessionId) return
        _repliesBack = { line: String(line).replace(/\s+/g, " ").trim(), after: after,
                         program: s.program, sessionId: s.sessionId, folder: s.folder || "", since: Date.now() }
        repliesOnly = false
    }
    function _repliesBackNow() {
        _repliesBack = null
        if (repliesEligible) repliesOnly = true
    }
    Timer {
        interval: 1000
        repeat: true
        running: mainShader._repliesBack !== null
        onTriggered: {
            var back = mainShader._repliesBack
            var s = terminal.aiSession
            if (Date.now() - back.since > mainShader._repliesBackMost) {
                mainShader._repliesBack = null
            } else if (s && s.sessionId && s.sessionId !== back.sessionId) {
                mainShader._repliesBackNow()
            } else if (SlashCommands.recorded(mainShader.aiTool)) {
                mainShader._repliesBackRequest = appRoot.nextTurnRequest()
                aiSessions.readTurns(mainShader._repliesBackRequest, mainShader._repliesBackReader,
                                     back.program, back.sessionId, back.folder, 0)
            }
        }
    }
    Connections {
        target: aiSessions
        function onTurnRead(requestId, turn) {
            var back = mainShader._repliesBack
            if (!back || requestId !== mainShader._repliesBackRequest) return
            var commands = turn.commands || []
            for (var i = 0; i < commands.length; i++) {
                if (commands[i].at > back.after && commands[i].outAt >= 0
                        && String(commands[i].line).replace(/\s+/g, " ").trim() === back.line) {
                    mainShader._repliesBackNow()
                    return
                }
            }
        }
    }
    onRepliesShownChanged: {
        if (repliesShown) {
            _repliesLoaded = true
            // The keyboard to its prompt box when the pane is the one the
            // person is in; the terminal under it takes none meanwhile.
            if (_owningPane && _owningPane.isFocused && repliesLoader.item)
                repliesLoader.item.takeKeyboard()
        } else if (repliesLoader.item && repliesLoader.item.activeFocus) {
            // Back to the terminal, once it takes keys again (the Binding
            // below, which may follow this handler).
            Qt.callLater(function() {
                if (!mainShader.repliesShown) terminal.mainTerminal.forceActiveFocus()
            })
        }
    }
    // Whether anything has been typed into this pane yet (PreprocessedTerminal.typedInto).
    readonly property alias typedInto: terminal.typedInto
    readonly property alias lastTypedMs: terminal.lastTypedMs
    // When its screen last changed (TerminalDisplay::lastOutputMs).
    function lastOutputMs() { return terminal.lastOutputMs() }
    function sendPrompt(text) { terminal.sendPrompt(text) }

    // ---- a prompt with pictures in it (RepliesView)
    /// Give the tool in front `parts` as one prompt, in order, then press
    /// Return, as sendPrompt does a prompt of text alone: { text } as a paste
    /// of it; { picture: path } as a paste of the path alone, escaped as a
    /// terminal types a dropped file's, which the tool takes as that picture,
    /// showing its mark there (AiCatalog.pictureMark). Claude Code takes a
    /// picture in a while (0.7 s for a 5K one, measured) and puts its mark
    /// where the cursor is then, after anything pasted meanwhile, and a Return
    /// before it would go without it: what comes after a picture waits until
    /// the pane shows one mark more, for 10 s at the most. A prompt given while
    /// one still goes follows it. With `enter` false, no Return: a draft put
    /// into the tool's prompt (RepliesView._handDraftOver).
    function sendPromptParts(parts, enter) {
        var queue = _partsQueue.slice()
        for (var i = 0; i < parts.length; i++)
            queue.push(parts[i].picture !== undefined ? { picture: parts[i].picture } : { text: parts[i].text })
        if (enter !== false) queue.push({ enter: true })
        _partsQueue = queue
        terminal.typedInto = true
        _sendParts()
    }
    /// A prompt given with sendPromptParts still goes.
    readonly property bool sendingParts: _partsQueue.length > 0
    /// Keys pressed into the tool in front as they are, not pasted
    /// (AiCatalog.sendNowKeys, interruptKeys): after a prompt that still goes,
    /// whose Return would come after them otherwise.
    function sendKeys(keys) {
        if (keys === "") return
        if (sendingParts) {
            _partsQueue = _partsQueue.concat([{ keys: keys }])
            return
        }
        terminal.typedInto = true
        terminal.kterminal.session.sendText(keys)
    }
    property var _partsQueue: []
    // The rows of the pane read for a picture's mark: the screen and some of
    // what went up from it as the prompt grew.
    readonly property int _marksRows: 300
    // The longest what comes after a picture waits for its mark.
    readonly property int _pictureWaitMost: 10000
    function _pictureMarks(mark) {
        var text = terminal.recentText(_marksRows)
        var re = new RegExp(mark.source, "g"), m, count = 0, top = -1
        while ((m = re.exec(text)) !== null) {
            count++
            if (m[1] !== undefined) top = Math.max(top, parseInt(m[1], 10))
        }
        return { count: count, top: top }
    }
    // As PreprocessedTerminal.sendPrompt pastes: of the control characters
    // only tabs and line breaks, bracketed while the program asks for that.
    function _pastePart(text) {
        text = text.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f]/g, "")
                   .replace(/\r\n/g, "\n").replace(/\n/g, "\r")
        if (text === "") return
        if (terminal.kterminal.bracketedPasteMode()) text = "\u001b[200~" + text + "\u001b[201~"
        terminal.kterminal.session.sendText(text)
    }
    function _sendParts() {
        var queue = _partsQueue
        while (queue.length > 0) {
            var part = queue[0]
            if (part.text !== undefined) {
                _pastePart(part.text)
            } else if (part.keys !== undefined) {
                terminal.kterminal.session.sendText(part.keys)
            } else if (part.picture !== undefined) {
                // A tool whose mark is not known (or none in front) waits for none.
                var mark = AiCatalog.pictureMark(aiTool)
                if (!part.since) {
                    part.marks = mark ? _pictureMarks(mark) : null
                    _pastePart(DroppedPaths.escapeShellPath(part.picture))
                    part.since = Date.now()
                }
                var now = mark && part.marks ? _pictureMarks(mark) : null
                if (now && now.count <= part.marks.count && now.top <= part.marks.top && Date.now() - part.since < _pictureWaitMost) {
                    _partsWait.start()
                    return
                }
            } else {
                // Return a moment after, as sendPrompt's comes.
                if (!part.since) part.since = Date.now()
                if (Date.now() - part.since < 400) {
                    _partsWait.start()
                    return
                }
                terminal.kterminal.session.sendText("\r")
            }
            queue.shift()
        }
        _partsQueue = []
    }
    // A part that waits looks again this often.
    Timer {
        id: _partsWait
        interval: 50
        onTriggered: mainShader._sendParts()
    }
    function recentText(lines) { return terminal.recentText(lines) }
    function aiRunningNow() {
        terminal.refreshAiSession()
        return terminal.aiRunning
    }
    // Whether an AI program was in the foreground at the last look, and when the
    // session last drew anything (TerminalDisplay::lastOutputMs).
    function aiActivity() {
        return { running: terminal.aiRunning, lastOutputMs: terminal.lastOutputMs() }
    }
    // Offer its question about a new AI session, if it has one (PreprocessedTerminal.aiSessionChange).
    function offerAiSessionChange() { terminal.offerAiSessionChange() }
    // Answer that question; whether it was taken (PreprocessedTerminal.answerAiSessionChange).
    function answerAiSessionChange(sessionId, accept) { return terminal.answerAiSessionChange(sessionId, accept) }
    // Show remote clients its AI session and question again (PreprocessedTerminal.publishAiState).
    function publishAiState() { terminal.publishAiState() }
    function shellAtPrompt() { return terminal.shellAtPrompt() }
    function runAtPrompt(line) { terminal.runAtPrompt(line) }
    function getDaemonCreatedAt() { return terminal.getDaemonCreatedAt() }
    function hasActiveProcess() { return terminal.hasActiveProcess() }
    function closeSession() { terminal.closeSession() }
    function restoreSessionControl() { terminal.restoreSessionControl() }
    function captureScrollback() { return terminal.captureScrollback() }
    readonly property alias sessionId: terminal.sessionId
    // Its id in the Dashboard: the session's, by which the daemon names who is
    // handed over to whom, or one of its own while it has no session there.
    readonly property string dashboardId: sessionId || _ownDashboardId
    readonly property string _ownDashboardId: appRoot.mintUuid()
    function captureRenderedScrollbackForPersist() { return terminal.captureRenderedScrollbackForPersist() }
    function screenLines() { return terminal.screenLines() }
    function styledScreen() { return terminal.styledScreen() }
    function questionOnScreen() { return terminal.questionOnScreen() }
    function questionAsked() { return terminal.questionAsked() }
    readonly property alias questionWaiting: terminal.questionWaiting
    function arrowKey(up) { return terminal.arrowKey(up) }
    /// Keys answering the question questionAsked() read (Chat View's
    /// question card): not while a prompt still goes, whose parts and Return
    /// would mix with them. False when not sent.
    function sendQuestionKeys(keys) { return !sendingParts && terminal.sendQuestionKeys(keys) }
    function screenColumns() { return terminal.screenColumns() }
    function scrollbackDirty() { return terminal.scrollbackDirty() }
    function clearScrollbackDirty() { terminal.clearScrollbackDirty() }
    function canClearHistory() { return terminal.canClearHistory() }
    function clearHistory() { return terminal.clearHistory() }
    function scrollbackSaved(dir) { terminal.scrollbackSaved(dir) }
    function setAttention(count) { terminal.setAttention(count) }
    // --- Notes ---
    signal noteStateChanged()
    signal noteRejected(int requestId, int status, bool windowScope, string currentText, string sessionId)
    signal noteAccepted(int requestId, bool windowScope, string sessionId)
    signal noteWritesAbandoned(var requestIds)
    function notesSupported() { return terminal.notesSupported() }
    function noteText() { return terminal.noteText() }
    function windowNoteText() { return terminal.windowNoteText() }
    function noteRevision() { return terminal.noteRevision() }
    function windowNoteRevision() { return terminal.windowNoteRevision() }
    function hasNote() { return terminal.hasNote() }
    function hasWindowNote() { return terminal.hasWindowNote() }
    function noteKnown() { return terminal.noteKnown() }
    function windowNoteKnown() { return terminal.windowNoteKnown() }
    function fetchNote(windowScope) { terminal.fetchNote(windowScope) }
    function writeNote(windowScope, text, expectedRevision) {
        return terminal.writeNote(windowScope, text, expectedRevision)
    }
    function deleteNote(windowScope) { terminal.deleteNote(windowScope) }
    function pendingNoteLineage() { return terminal.pendingNoteLineage() }
    /// Send this pane's META now instead of on the next turn (see
    /// TerminalTabs.sendTabPaneMetas). Unchanged META is still not sent twice.
    function sendMetaNow() { terminal._sendMeta() }
    function sendAutoAnswerPolicy(enabled) { terminal.sendAutoAnswerPolicy(enabled) }
    /// Re-arm the restore layout repair and run it. The repair
    /// (PreprocessedTerminal.repairRestoreLayout -> ksession.syncTerminalSize)
    /// is one-shot: it clears _pendingRestoreLayoutFix the first time it passes
    /// its preconditions. A pane detached into a new tab passes them while the
    /// tab is still at its old width, so the PTY is synced to the pane's size and
    /// the repair then disables itself -- the view stays locked narrow.
    function forceLayoutResync() {
        terminal._pendingRestoreLayoutFix = true
        terminal.scheduleRestoreLayoutFix()
    }
    function applyAutoAnswerPhrases() { terminal.applyAutoAnswerPhrases() }
    function autoAnswerArmedPhrases() { return terminal.autoAnswerArmedPhrases() }
    function setAutoAnswerPhraseArmed(id, armed) { terminal.setAutoAnswerPhraseArmed(id, armed) }

    // Keep the blur/capture tree unloaded unless the remote-control overlay is
    // actually visible. A permanently-instantiated blur source keeps an extra
    // capture path alive for every terminal pane and can destabilize live resize.
    Loader {
        id: remoteControlLoader
        // Live as a sibling of mainShader (both children of the SplitPane /
        // wrapper pane) so the FastBlur's ShaderEffectSource can capture
        // mainShader. Size/position are bound directly to mainShader rather
        // than via `anchors.fill: parent`: anchoring to a parent that was
        // reassigned imperatively (parent: mainShader.parent) is unreliable —
        // the Loader could end up zero-sized, which collapsed the centered
        // Column toward the top-left and made the message render tiny.
        // mainShader itself fills the pane, so matching its geometry exactly
        // covers the full terminal view in both single-pane and split cases.
        parent: mainShader.parent
        x: mainShader.x
        y: mainShader.y
        width: mainShader.width
        height: mainShader.height
        z: 100
        active: mainShader.remoteLocked || (item && item.opacity > 0)
        asynchronous: false

        sourceComponent: Item {
            id: remoteControlHost
            anchors.fill: parent
            visible: false
            opacity: 0

            property real blurRadius: 0

            states: State {
                name: "active"
                when: mainShader.remoteLocked
                PropertyChanges { target: remoteControlHost; visible: true; opacity: 1; blurRadius: 64 }
            }

            transitions: [
                Transition {
                    to: "active"
                    SequentialAnimation {
                        PropertyAction { property: "visible" }
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; duration: 400; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "blurRadius"; duration: 500; easing.type: Easing.OutCubic }
                        }
                    }
                },
                Transition {
                    from: "active"
                    SequentialAnimation {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; duration: 200; easing.type: Easing.InCubic }
                            NumberAnimation { property: "blurRadius"; duration: 200; easing.type: Easing.InCubic }
                        }
                        PropertyAction { property: "visible" }
                    }
                }
            ]

            // In the overlay, not only named as the blur's source: made in no
            // window, it would hold the terminal in this one for good, also
            // when its tab is put in another (TabPane).
            ShaderEffectSource {
                id: remoteControlSource
                visible: false
                sourceItem: mainShader
                live: remoteControlHost.visible
            }
            FastBlur {
                anchors.fill: parent
                source: remoteControlSource
                radius: remoteControlHost.blurRadius
            }

            Rectangle {
                anchors.fill: parent
                color: "#80000000"
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onClicked: function(mouse) { mouse.accepted = true }
                onPressed: function(mouse) { mouse.accepted = true }
                onWheel: function(wheel) { wheel.accepted = true }
            }

            Column {
                anchors.centerIn: parent
                spacing: 12

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    textFormat: Text.PlainText
                    text: terminal.remoteControllerName !== ""
                          ? "Connected to " + terminal.remoteControllerName
                          : "Remote device connected"
                    color: "#FFFFFF"
                    font.pixelSize: 18
                    font.bold: true
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "A remote device is connected to this session. " +
                          "Restore Control will disconnect it."
                    color: "#CCCCCC"
                    font.pixelSize: 13
                    horizontalAlignment: Text.AlignHCenter
                }

                Button {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Restore Control"
                    onClicked: mainShader.restoreSessionControl()
                }
            }
        }
    }

    // The Chat View, over the terminal as the remote-control overlay
    // is (above), under that overlay; loaded only from when it is turned on
    // until it has faded out. The terminal stays where it is, covered.
    Loader {
        id: repliesLoader
        parent: mainShader.parent
        x: mainShader.x
        y: mainShader.y
        width: mainShader.width
        height: mainShader.height
        z: 98
        active: mainShader._repliesLoaded
        asynchronous: false

        sourceComponent: RepliesView {
            terminal: mainShader
            pane: mainShader._owningPane
            shown: mainShader.repliesShown
            // Not from inside its own signal: unloading destroys it.
            onFaded: Qt.callLater(function() {
                if (!mainShader.repliesShown) mainShader._repliesLoaded = false
            })
            onActivated: {
                if (mainShader._owningPane && !mainShader._owningPane.isFocused) mainShader.activated()
            }
        }
    }

    // Disable terminal input while the overlay or the Chat View
    // covers it (primary input blocking)
    Binding {
        target: terminal.mainTerminal
        property: "enabled"
        value: !mainShader.remoteControlOverlayVisible && !mainShader.repliesShown
    }

    //  EFFECTS  ////////////////////////////////////////////////////////////////
    Loader {
        id: bloomEffectLoader
        active: loadBloomEffect
        asynchronous: true
        width: parent.width * appSettings.bloomQuality
        height: parent.height * appSettings.bloomQuality

        sourceComponent: FastBlur {
            radius: Utils.lint(16, 64, appSettings.bloomQuality)
            source: terminal.mainSource
            transparentBorder: true
        }
    }
    Loader {
        id: bloomSourceLoader
        active: loadBloomEffect
        asynchronous: true
        sourceComponent: ShaderEffectSource {
            id: _bloomEffectSource
            sourceItem: bloomEffectLoader.item
            wrapMode: ShaderEffectSource.Repeat
            hideSource: true
            smooth: true
            visible: false
        }
    }
}
