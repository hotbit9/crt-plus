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
import QtQuick 2.12
import QtQuick.Controls 2.0
import Qt5Compat.GraphicalEffects
import CoolRetroTerm 1.0

import "AiCatalog.js" as AiCatalog
import "DroppedPaths.js" as DroppedPaths
import "SlashCommands.js" as SlashCommands
import "ToolFooter.js" as ToolFooter
import "ToolPrompt.js" as ToolPrompt
import "utils.js" as Utils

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
    property alias paneOrchestrator: terminal.paneOrchestrator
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
    bloomSource: bloomEffect.bloomSource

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

    // A trackpad's pinch zooms this pane's text, focused or not, as the
    // fingers spread or close, by Zoom In's and Zoom Out's steps: each gives
    // the program a new size.
    PinchHandler {
        target: null
        enabled: !mainShader.repliesHere
        property real _reached: 1
        onActiveChanged: if (active) _reached = profileSettings.fontScaling
        onScaleChanged: function(delta) {
            _reached = Utils.clamp(_reached * delta, appSettings.minimumFontScaling, appSettings.maximumFontScaling)
            var steps = Math.trunc((_reached - profileSettings.fontScaling) / appSettings.fontScalingStep + (delta > 1 ? 0.001 : -0.001))
            if (steps !== 0) terminalTabs.zoomTerminal(mainShader, profileSettings.fontScaling + steps * appSettings.fontScalingStep)
        }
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
        if (repliesHere && repliesLoader.item)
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
    function grid() { return terminal.grid() }
    // A press its pane held, given (PreprocessedTerminal.takeHeldMouse);
    // `point` in this item, which the terminal fills.
    function takeHeldMouse(kind, point) { terminal.takeHeldMouse(kind, point) }
    function liveCurrentDir() { return terminal.liveCurrentDir() }
    function isRemoteSession() { return terminal._isRemoteSession() }
    function openFileInSplit(path, line, orientation) { terminal.openFileInSplit(path, line, orientation) }
    function actionOpenFolderInSplit(path, orientation) { terminal.actionOpenFolderInSplit(path, orientation) }
    // The AI session of this pane, for its note window (PreprocessedTerminal.aiSession).
    function aiSessionForNote() { return terminal.aiSessionForNote() }
    function runsElsewhereNow() { return terminal.runsElsewhereNow() }
    // ...and as it is held now, without a look at the pane's process. Set
    // on a new pane, a closed tab's put back (SplitPane._restoreLeaf).
    property alias aiSession: terminal.aiSession
    /// The session id of it; "" for none yet.
    readonly property string aiSessionId: aiSession ? aiSession.sessionId || "" : ""
    // The AI tool of this pane, for the Dashboard: whether one runs, its name,
    // what it works on and does, and whether it works again after it asked for
    // attention.
    readonly property alias aiRunning: terminal.aiRunning
    readonly property alias aiTool: terminal.aiTool
    readonly property alias aiTask: terminal.aiTask
    readonly property alias aiState: terminal.aiState
    readonly property alias aiWentOn: terminal.aiWentOn
    // Its compact in the middle of a turn, for the pane's header to mark; set
    // to null there, when the person clicks the mark.
    property alias compacted: terminal.compacted

    // ---- Chat View (RepliesView)
    /// The person's switch: the pane shows its AI tool's turns instead of the
    /// terminal, which goes on running under them. Only for a tool whose
    /// replies can be told apart from the rest of its output; it turns itself
    /// off as the tool goes, so that what comes next in the pane (its shell,
    /// another tool) is not hidden.
    property bool repliesOnly: false
    readonly property bool repliesEligible: terminal.aiRunning && AiCatalog.showsReplies(terminal.aiTool)
    readonly property bool repliesShown: repliesEligible && (chatHost ? chatHostShows : repliesOnly)
    /// Whether it covers the pane: not while the Dashboard's window has it
    /// (chatHost), the pane then showing its terminal.
    readonly property bool repliesHere: repliesShown && !chatHost
    /// The item of the Dashboard's window (DashboardPanel) that shows the
    /// view meanwhile, in the pane's place; null for none. The one view, so
    /// that its draft, its question and its sounds are one. It is made again
    /// where it goes, as each time it is shown, and goes on with what is kept
    /// here for that. What the pane itself shows, repliesOnly, stays as the
    /// person has it.
    property Item chatHost: null
    /// Whether that window shows it, or the terminal.
    property bool chatHostShows: true
    function setChatHost(host) {
        if (host === chatHost) return
        if (repliesLoader.item) repliesLoader.item.leavePlace()
        _repliesLoaded = false
        chatHost = host
        // Not while a menu of the tool's waits for an answer in its terminal
        // (repliesAwayFor).
        chatHostShows = _repliesBack === null
        if (repliesShown) _repliesLoaded = true
    }
    /// The view while it is loaded: from on until it has faded out.
    readonly property Item repliesView: repliesLoader.item
    property bool _repliesLoaded: false
    /// The view's text size, in steps from its font's own (RepliesView.zoomBy),
    /// a pinch's and a trackpad's in between (RepliesView.zoomToSize), the
    /// system's and the terminal's apart: here, as the view is made again
    /// each time it is shown, so that the pane keeps them, and saved with it.
    property real repliesZoom: 0
    property real repliesTerminalZoom: 0
    /// As much for its terminal in the Dashboard's window (SessionView).
    property real sessionZoom: 0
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
    /// (SentPrompts.keep): { session, rows, workedAt }, null for none.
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
    /// Whether the view has its profile's frame and effects (Pane > Chat View
    /// Look > Profile Effects, repliesScreened). Saved as repliesLook is.
    property bool repliesEffects: true
    /// Whether it has any to show: a profile with some, in a profile's look.
    readonly property bool repliesEffectsApply: repliesLookShown !== "crtPlus" && profileSettings.hasEffects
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
    /// The diagrams and tables in the view shown in color though the pane's
    /// profile is of one phosphor (RepliesView's ColorPart, its Color), by
    /// their names (ColorPart.colorKey): { name: true }. Here, for as long as the app
    /// runs, as the pins are.
    property var repliesColorParts: ({})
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
    /// The terminal as the pane draws it (TerminalDisplay), how many points
    /// one of its pixels takes, and whether what runs there is on another
    /// machine: for one more view of its session (SessionView).
    readonly property Item display: terminal.mainTerminal
    readonly property size textScale: Qt.size(terminal.fontWidth * terminal.screenScaling, terminal.screenScaling)
    readonly property bool runsElsewhere: terminalTabs.isRemoteProcess(foregroundProcessName)
    readonly property bool textIsBitmap: profileSettings.fontManager.lowResolutionFont
    readonly property bool textHasBold: profileSettings.fontManager.hasBoldFace(textFamily)
    onRepliesEligibleChanged: {
        if (repliesEligible) {
            var group = terminal.foregroundGroup()
            _startsInChat = appSettings.repliesAtStart && group !== _chatStartGroup
            _chatStartGroup = group
        } else {
            repliesOnly = false
            _repliesBack = null
            _startsInChat = false
        }
    }
    onRepliesOnlyChanged: {
        if (repliesOnly && !repliesEligible) repliesOnly = false
        if (repliesOnly) _repliesBack = null
        _startsInChat = false
    }

    // ---- Settings > Chat > Always start in Chat View
    /// The view is to show by itself, once for each start of a tool: when its
    /// prompt is drawn, so that a question it starts with is answered in the
    /// terminal, and when the pane is in sight, so that the panes of a
    /// relaunch do not all read their transcripts at once. Off once the view
    /// showed, or the person turned it on or off.
    property bool _startsInChat: false
    // The tool's process group: one stopped and continued has not started.
    property int _chatStartGroup: 0
    Timer {
        interval: 300
        repeat: true
        triggeredOnStart: true
        running: mainShader._startsInChat && appSettings.repliesAtStart && mainShader.visible
        onTriggered: if (ToolPrompt.atPrompt(terminal.recentText(terminal.screenLines()))) mainShader.repliesOnly = true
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
        _repliesBack = { line: String(line).replace(/\s+/g, " ").trim(), after: after, pane: repliesOnly,
                         program: s.program, sessionId: s.sessionId, folder: s.folder || "", since: Date.now() }
        repliesOnly = false
        chatHostShows = false
    }
    function _repliesBackNow() {
        var pane = _repliesBack.pane
        _repliesBack = null
        if (repliesEligible && pane) repliesOnly = true
        chatHostShows = true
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
            // Not while the Dashboard over its tab has it.
            if (!chatHost && !terminalTabs.dashboard && _owningPane && _owningPane.isFocused && repliesLoader.item)
                repliesLoader.item.takeKeyboard()
        } else if (!chatHost && repliesLoader.item && repliesLoader.item.activeFocus) {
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
    readonly property alias lastPromptMs: terminal.lastPromptMs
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
    /// the tool's prompt shows one mark more, for 10 s at the most. A prompt given while
    /// one still goes follows it. With `enter` false, no Return: a draft put
    /// into the tool's prompt (RepliesView._handDraftOver).
    function sendPromptParts(parts, enter) {
        var queue = _partsQueue.slice()
        for (var i = 0; i < parts.length; i++)
            queue.push(parts[i].picture !== undefined ? { picture: parts[i].picture } : { text: parts[i].text })
        if (enter !== false) queue.push({ enter: true })
        _partsQueue = queue
        terminal.noteTyped(enter !== false)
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
    property int _pictureWaitMost: 10000
    // The marks in the tool's own prompt, where that can be read with the
    // cursor in it (not a box left on the screen): those of prompts before,
    // drawn again meanwhile (after a /compact), are none of it. Else in all of
    // those rows. `inPrompt`, when given, where to look.
    function _pictureMarks(mark, inPrompt) {
        var draft = inPrompt !== false ? ToolPrompt.draftOf(terminal.styledScreen(), aiTool) : null
        if (draft && !inPrompt && !draft.atEnd) draft = null
        if (!draft && inPrompt) return { count: -1, top: -1, inPrompt: true }
        var text = draft ? draft.text : terminal.recentText(_marksRows)
        var re = new RegExp(mark.source, "g"), m, count = 0, top = -1
        while ((m = re.exec(text)) !== null) {
            count++
            if (m[1] !== undefined) top = Math.max(top, parseInt(m[1], 10))
        }
        return { count: count, top: top, inPrompt: !!draft }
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
            if (part.whole && !_wholeGoesOn(part)) {
                _dropWhole(part.whole, qsTr("%1 could not take it: look in the terminal").arg(part.whole.tool))
                queue = _partsQueue
                continue
            }
            if (part.clearing) {
                var left = ToolPrompt.draftOf(terminal.styledScreen(), aiTool)
                var empty = !!left && left.text === ""
                if (!empty && Date.now() < part.clearing) {
                    // Again for a mark drawn late, once what went is taken in.
                    if (left && left.atEnd && Date.now() - part.since >= 400) {
                        part.since = Date.now()
                        terminal.kterminal.session.sendText(new Array(left.keys + 1).join("\x7f"))
                    }
                    _partsWait.start()
                    return
                }
                queue.shift()
                if (part.draft) repliesDraft = part.draft
                part.failed(empty || !part.typed ? part.reason : part.reason + ". " + qsTr("Some of it is still in its prompt there"))
                continue
            }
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
                var now = mark && part.marks ? _pictureMarks(mark, part.marks.inPrompt) : null
                if (now && now.count <= part.marks.count && now.top <= part.marks.top) {
                    if (Date.now() - part.since < _pictureWaitMost) {
                        _partsWait.start()
                        return
                    }
                    if (part.whole) {
                        _dropWhole(part.whole, qsTr("%1 did not take the picture").arg(part.whole.tool))
                        queue = _partsQueue
                        continue
                    }
                }
            } else {
                // Return a moment after, as sendPrompt's comes.
                if (!part.since) part.since = Date.now()
                if (Date.now() - part.since < terminal.returnDelay) {
                    _partsWait.start()
                    return
                }
                if (part.whole) {
                    promptSentAt = Date.now()
                    part.whole.going()
                }
                terminal.kterminal.session.sendText("\r")
            }
            queue.shift()
        }
        _partsQueue = []
    }
    /// `parts` as sendPromptParts gives them, from a remote client (ChatFeed)
    /// or the Chat View's box (RepliesView.send), but whole or not at all:
    /// going() just before its Return, or, a picture not taken within
    /// _pictureWaitMost, the tool gone or a question of its come meanwhile, no
    /// Return, what was typed taken out of the tool's prompt again, and
    /// failed(reason). `draft`, if any, is kept for the Chat View's box then
    /// (repliesDraft).
    function sendPromptWhole(parts, going, failed, draft) {
        var whole = { tool: aiTool, going: going, failed: failed, typed: false, draft: draft || null }
        _partsQueue = _partsQueue.concat(parts.map(function(p) {
            return p.picture !== undefined ? { picture: p.picture, whole: whole } : { text: p.text, whole: whole }
        }), [{ enter: true, whole: whole }])
        terminal.noteTyped(true)
        _sendParts()
    }
    function _wholeGoesOn(part) {
        if (!terminal.aiRunning || aiTool !== part.whole.tool || terminal.questionAsked().asked) return false
        if (part.picture !== undefined && !AiCatalog.pictureMark(aiTool)) return false
        part.whole.typed = true
        return true
    }
    function _dropWhole(whole, reason) {
        var rest = _partsQueue.filter(function(p) { return p.whole !== whole })
        var draft = terminal.aiRunning && !terminal.questionAsked().asked
                  ? ToolPrompt.draftOf(terminal.styledScreen(), aiTool) : null
        if (draft && draft.atEnd && draft.text !== "")
            terminal.kterminal.session.sendText(new Array(draft.keys + 1).join("\x7f"))
        rest.unshift({ clearing: Date.now() + (whole.typed && draft ? 1500 : 0), since: Date.now(), typed: whole.typed,
                       reason: reason, failed: whole.failed, draft: whole.draft })
        _partsQueue = rest
    }

    // ---- its chat on remote clients (ChatFeed)

    /// When a prompt last went to the tool, and when it was last told to stop,
    /// from the Chat View or a remote client, ms since the epoch: keys after
    /// either wait for it (RepliesView._press, interrupt).
    property real promptSentAt: 0
    property real toolStoppedAt: 0
    /// How long keys wait after a prompt went, ms: until its Return has gone.
    readonly property int keysDelay: terminal.returnDelay + 50
    /// When a remote client last stopped it: a prompt given back within a
    /// while of that is its own (RepliesView, ChatFeed._takeWithdrawn).
    property real remoteStoppedAt: 0
    readonly property int _givenBackWithin: 8000
    function stoppedByRemote() {
        return chatFeedLoader.item !== null && chatFeedLoader.item.active && Date.now() - remoteStoppedAt < _givenBackWithin
    }
    /// `text` goes to the tool as a prompt, `by` the view or feed it came from.
    signal promptGiven(string text, var by)
    /// The ids of the prompts taken on from remote clients, the last 200: one
    /// that comes again is not sent again, also to a feed opened anew.
    property var remotePromptIds: []
    function rememberRemotePrompt(id) { remotePromptIds = remotePromptIds.concat([id]).slice(-200) }
    function forgetRemotePrompt(id) { remotePromptIds = remotePromptIds.filter(function(i) { return i !== id }) }

    /// What its chats say while its AI tool says nothing.
    readonly property QtObject nowWords: NowWords { profile: mainShader.profileSettings }

    readonly property QtObject chatFeed: chatFeedLoader.item
    function openChatFeed(earlier) {
        chatFeedLoader.active = true
        chatFeedLoader.item.open(earlier)
    }
    function closeChatFeed() { if (chatFeedLoader.item) chatFeedLoader.item.active = false }
    Loader {
        id: chatFeedLoader
        active: false
        sourceComponent: ChatFeed {
            terminal: mainShader
            needsPerson: !!mainShader._owningPane && mainShader._owningPane.agentNeedsPerson === true
            publish: function(kind, epoch, seq, json) {
                return sessionManager.publishChatFeed(mainShader.sessionId, kind, epoch, seq, json)
            }
        }
    }
    // Kept a while after no remote client shows it: a prompt it took on still
    // goes, and one that failed is told when the chat is opened again.
    Timer {
        interval: 70000
        running: chatFeedLoader.item !== null && !chatFeedLoader.item.active && !mainShader.sendingParts
        onTriggered: chatFeedLoader.active = false
    }
    // A new connection to the daemon has none open.
    Connections {
        target: sessionManager
        function onDaemonConnected() { mainShader.closeChatFeed() }
    }

    // A part that waits looks again this often.
    Timer {
        id: _partsWait
        interval: 50
        onTriggered: mainShader._sendParts()
    }
    function recentText(lines) { return terminal.recentText(lines) }
    /// What its AI tool draws under its prompt now (ToolFooter.read).
    function toolFooter() { return ToolFooter.read(aiTool, recentText(Math.max(40, screenLines()))) }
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

    // Where the Chat View goes: over the terminal, or all of its host.
    QtObject {
        id: chatPlace
        readonly property Item parent: mainShader.chatHost || mainShader.parent
        readonly property real x: mainShader.chatHost ? 0 : mainShader.x
        readonly property real y: mainShader.chatHost ? 0 : mainShader.y
        readonly property real width: mainShader.chatHost ? mainShader.chatHost.width : mainShader.width
        readonly property real height: mainShader.chatHost ? mainShader.chatHost.height : mainShader.height
    }

    // The Chat View, over the terminal as the remote-control overlay
    // is (above), under that overlay; loaded only from when it is turned on
    // until it has faded out. The terminal stays where it is, covered.
    Loader {
        id: repliesLoader
        parent: chatPlace.parent
        // In the frame's opening, where it is drawn through the shaders.
        readonly property real borderSide: chatScreenLoader.item ? chatScreenLoader.item.borderSide : 0
        readonly property real borderTopBottom: chatScreenLoader.item ? chatScreenLoader.item.borderTopBottom : 0
        x: (chatScreenLoader.item ? chatScreenLoader.x : chatPlace.x) + borderSide
        y: (chatScreenLoader.item ? chatScreenLoader.y : chatPlace.y) + borderTopBottom
        width: (chatScreenLoader.item ? chatScreenLoader.width : chatPlace.width) - 2 * borderSide
        height: (chatScreenLoader.item ? chatScreenLoader.height : chatPlace.height) - 2 * borderTopBottom
        z: 98
        transform: CurvedPointer {
            id: repliesPointer
            item: repliesLoader
            screen: chatScreenLoader.item ? chatScreenLoader.item.screen : null
            curvature: chatScreenLoader.item ? chatScreenLoader.item.curvature : 0
            frameSize: chatScreenLoader.item ? chatScreenLoader.item.frameSize : Qt.size(0, 0)
        }
        active: mainShader._repliesLoaded
        asynchronous: false

        sourceComponent: RepliesView {
            terminal: mainShader
            screened: !!chatScreenLoader.item
            frameHolder: chatFrameHolder
            pointer: repliesPointer
            screenMargin: chatScreenLoader.item ? chatScreenLoader.item.margin : Qt.size(0, 0)
            pane: mainShader._owningPane
            shown: mainShader.repliesShown
            // Not from inside its own signal: unloading destroys it.
            onFaded: Qt.callLater(function() {
                if (!mainShader.repliesShown) mainShader._repliesLoaded = false
            })
            onActivated: {
                if (!mainShader.chatHost && mainShader._owningPane && !mainShader._owningPane.isFocused) mainShader.activated()
            }
        }
    }

    // The Chat View in the profile's frame and with its effects, under the
    // view, which it draws. Only for a profile that has any, not in the look
    // Standard, which is no profile's, and not where the person has them off.
    readonly property bool repliesScreened: repliesEffectsApply && repliesEffects
    /// Its frame is then the profile's own, where it has one, else Settings >
    /// Chat > Chat Frame's round the screen.
    readonly property bool repliesProfileFramed: repliesScreened && profileSettings.frameSize > 0
    Loader {
        id: chatScreenLoader
        parent: chatPlace.parent
        readonly property var frame: active && repliesLoader.item ? repliesLoader.item.frame : null
        readonly property real frameSide: frame ? frame.frameSide : 0
        readonly property real frameTopBottom: frame ? frame.frameTopBottom : 0
        x: chatPlace.x + frameSide
        y: chatPlace.y + frameTopBottom
        width: chatPlace.width - 2 * frameSide
        height: chatPlace.height - 2 * frameTopBottom
        z: 97
        active: mainShader._repliesLoaded && mainShader.repliesScreened
        sourceComponent: ChatScreen {
            terminal: mainShader
            view: repliesLoader.item
        }
    }
    Item {
        id: chatFrameHolder
        parent: chatPlace.parent
        x: chatPlace.x
        y: chatPlace.y
        width: chatPlace.width
        height: chatPlace.height
        z: 99
    }

    // Disable terminal input while the overlay or the Chat View
    // covers it (primary input blocking)
    Binding {
        target: terminal.mainTerminal
        property: "enabled"
        value: !mainShader.remoteControlOverlayVisible && !mainShader.repliesHere
    }

    //  EFFECTS  ////////////////////////////////////////////////////////////////
    BloomEffect {
        id: bloomEffect
        active: loadBloomEffect
        source: terminal.mainSource
    }
}
