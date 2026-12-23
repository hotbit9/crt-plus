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

import QMLTermWidget 2.0

import "menus"
import "utils.js" as Utils
import "AiCatalog.js" as AiCatalog

Item{
    id: terminalContainer
    property QtObject profileSettings
    property string initialWorkDir: ""
    property bool autoFocusOnStart: true
    property string shellCommand: ""   // Custom program for split panes (e.g. "ssh")
    property var shellArgs: []         // Arguments for shellCommand (e.g. ["-t", "user@host"])
    property string initialSendText: "" // Text to send after prompt is detected (via sendTextOnceReady)
    property string _attachSessionId: "" // Daemon session UUID to attach to (restore mode)
    property bool _isWindowFounder: false
    property int _savedRows: 0          // Saved terminal rows for scrollback restore
    property int _savedCols: 0          // Saved terminal cols for scrollback restore
    property double _attachCreatedAt: 0 // Saved original creation time (UNIX seconds) for restore
    // The saved scrollback (.enc) this pane's rows were put back from, under
    // the session id the daemon lost (startSession). It goes only once the
    // rows are saved under the new id and a layout naming that id is too
    // (scrollbackSaved): the app ending in between loses nothing.
    property string _restoredFrom: ""
    property bool sessionSizeActive: true
    property bool backgroundSizeActive: false
    property int windowId: 0
    property int tabIndex: 0
    property string customTitle: ""
    property string customWindowTitle: ""
    // Which tab this pane is in, by the tab's id, and which of its panes it
    // is: index among the tab's panes, how many it has, where it sits and the
    // name the person gave it. Set by TerminalTabs.broadcastAllTabMetadata().
    property string tabUuid: ""
    property int paneIndex: 0
    property int paneCount: 1
    // Whether this is its tab's main pane, the one the tab was split from.
    property bool paneMain: false
    property string panePlace: ""
    property string paneName: ""
    signal sessionFinished()
    signal activated()
    signal bellRequested()
    signal activityDetected()
    signal openInSplitRequested(var termProps) // Emitted to open a new split pane with given properties
    // An http or https link opened in the terminal, for a browser pane, while
    // Settings > Web > Open links in a browser pane is on.
    signal webLinkRequested(string url)
    // A file on this Mac, clicked while Settings > Editor > Open files in an
    // editor pane is on, or dropped with Option held: for a file pane beside,
    // at line `line` (1 on; 0 for none).
    signal fileOpenRequested(string path, int line)
    Connections {
        target: kterminal
        function onWebLinkActivated(url) {
            // Cmd+click always opens the default browser.
            if (appSettings.browserOpensLinks && !terminalMouseArea._linkOpensExternally)
                webLinkRequested(String(url))
            else
                Qt.openUrlExternally(url)
        }
    }

    // Tracks whether a DECSCUSR escape sequence has overridden the profile cursor.
    // Reset when the foreground process returns to the shell.
    property bool _cursorOverridden: false

    // Resolved effective auto-answer permission policy for THIS pane, written by
    // TerminalTabs.pushAutoAnswerPolicy (tab tri-state + the global setting).
    // Pane-local so the deferred onSessionIdChanged send reflects the last
    // resolved value and survives daemon reconnect (which re-emits
    // sessionIdChanged). Default false.
    property bool autoAnswerEffective: false
    // True once a remote client set THIS pane's auto-answer value directly (the
    // daemon receive path). Marks the pane as an explicit per-pane override so a
    // bulk refreshAllAutoAnswer (daemon reconnect, global-setting change, session
    // restore) does NOT stomp it back to the tab's resolved tri-state; only an
    // explicit LOCAL user action (setTabAutoAnswer) clears it. Not persisted:
    // panes are recreated on restore with the flag reset to false, so the
    // tri-state rules again (the single-leaf receive path keeps the tri-state in
    // sync). A split-leaf remote override therefore does not survive an app
    // restart — acceptable.
    property bool autoAnswerExplicit: false
    // Set when a REMOTE armed this pane's phrases. Protects the choice from the
    // bulk re-seed that a Mac settings edit triggers, exactly as
    // autoAnswerExplicit protects a remote ON/OFF override.
    property bool autoAnswerPhrasesExplicit: false
    // Re-apply the app-wide trigger-phrase selection to THIS live session. The
    // Mac settings list is the global control, so a change there deliberately
    // resets every open session -- unlike sendAutoAnswerPolicy, this is NOT
    // suppressed by autoAnswerExplicit.
    // This session's currently armed phrase ids. Called at menu-open time, not
    // bound: the getter is Q_INVOKABLE-only with no NOTIFY, so a binding would
    // evaluate once and then go stale.
    function autoAnswerArmedPhrases() {
        return ksession.autoAnswerEnabledPhrases()
    }

    // Arm/disarm ONE phrase for THIS session -- the Mac twin of the client's
    // long-press menu. Read-modify-write of the SESSION's own set rather than
    // rebuilding from the global list, so ids the global list no longer carries
    // stay armed instead of being silently dropped.
    function setAutoAnswerPhraseArmed(phraseId, armed) {
        if (!phraseId) return
        var ids = ksession.autoAnswerEnabledPhrases()
        var i = ids.indexOf(phraseId)
        if (armed) { if (i >= 0) return; ids.push(phraseId) }
        else       { if (i < 0)  return; ids.splice(i, 1) }
        ksession.setAutoAnswerEnabledPhrases(ids)
        // A deliberate per-session choice, exactly like a remote's: protect it
        // from the bulk re-seed a global settings edit triggers. Note the
        // asymmetry with the ON/OFF axis, where setTabAutoAnswer CLEARS its
        // explicit flag -- there local intent is tab-wide, here the choice IS
        // the per-session state and must survive a global edit.
        autoAnswerPhrasesExplicit = true
        kterminal._sendAutoAnswerSessionPhrases()
    }

    function applyAutoAnswerPhrases() {
        ksession.setAutoAnswerEnabledPhrases(appSettings.autoAnswerEnabledPhraseIds())
        // Echo the seed outward so the daemon's stored per-session value is real
        // and a remote receives the Mac's actual set instead of inferring it.
        kterminal._sendAutoAnswerSessionPhrases()
    }

    function sendAutoAnswerPolicy(enabled) {
        autoAnswerEffective = enabled
        // App-side permission-prompt gate. Local to the emulator, so set it
        // unconditionally — independent of the daemon push below, which needs a
        // bound session uuid.
        //
        // This ARMS INJECTION: with it on, a matched box makes KSession send Enter
        // into this session's PTY. (It once only logged, hence the old
        // "LOG-ONLY / no input is ever sent" note here, which was left behind when
        // injection landed.) The daemon-side recognizer is the log-only one.
        ksession.setAutoAnswerEnabled(enabled)
        kterminal._sendAutoAnswerPolicy()
    }
    // Bubbled up when the DAEMON pushes an auto-answer policy change for this
    // session (a remote client toggled it, or the value delivered on attach).
    // Distinct from sendAutoAnswerPolicy above: this is the receive path and
    // never echoes back to the daemon.
    signal autoAnswerPolicyPushed(bool enabled)
    /// The shell was replaced in place by a NEW daemon session; the pane must
    /// drop any unread badge rather than carry it onto a different session.
    signal sessionReplaced()
    /// The AI tool that owns this tab acknowledged its attention (read_tab);
    /// the pane clears its badge as when the person looks at it.
    signal attentionAcknowledged()
    /// A remote client named this pane, or reset its name with an empty one
    /// (MSG_PANE_RENAME). TerminalContainer has TerminalTabs apply it.
    signal paneRenameRequested(string name)
    readonly property var _shellNames: ["zsh", "bash", "fish", "sh", "dash", "ksh", "tcsh", "csh"]

    // The AI session last seen running in this pane, { program, tool,
    // sessionId, folder, resumeCommand } (see AiSessionLookup; tool is the
    // AI's name), or {} when none has been. It stays after the AI exits, so
    // the note window can offer to resume it, until another AI session is
    // found here; one in another folder than aiSession's takes its place only
    // once the person says so (aiSessionChange).
    // It is kept on disk under the pane's daemon session, as the daemon keeps
    // the pane's note, and goes with the note when the pane gets a new
    // session (_takeSavedAiSession()), staying under the old one as the note
    // does: it is still there after the app restarts, also when the daemon
    // restarted meanwhile or the app ended before it saved its layout. In a
    // tab's main pane it is kept under the tab's id too (_keepTabAiSession()).
    // It goes from the disk when the pane closes for good (_forgetAiSession()).
    // Set on a new pane, it is kept under the session the pane gets. Remote
    // clients are shown it under that session too, with whether an AI runs
    // here (_publishAiSession()).
    property var aiSession: ({})
    // Whether an AI program is in the foreground, as of the last look.
    property bool aiRunning: false
    // When the person last typed here, a drop as well (typedInto), in ms
    // since the epoch; 0 not since the pane was made. For the Dashboard.
    property double lastTypedMs: 0
    // The daemon session aiSession was last kept under, "" before it was.
    property string _aiSessionKeptUnder: ""
    // Set once the pane's session has ended: nothing is kept for it after.
    property bool _aiSessionEnded: false
    onAiSessionChanged: _keepAiSession()
    // While an AI tool runs, a repaint of its output that scrolls lines into
    // history a second time is left out of history (Screen.cpp).
    onAiRunningChanged: {
        ksession.setSkipRepaintedHistory(aiRunning)
        _publishAiSession()
        if (!aiRunning) _aiHookTurn = 0
        aiTask = aiRunning ? AiCatalog.taskOfTitle(title) : ""
    }
    // The name of the AI tool last seen in the foreground. It stays once the
    // tool has quit, for the Dashboard.
    property string aiTool: ""
    // What that tool works on, in the words of its title (AiCatalog.taskOfTitle).
    property string aiTask: ""
    // What it does now, as far as it tells: "working"; "done", the turn its
    // hooks reported having ended; "quiet", not working or telling nothing; ""
    // with no AI tool in the foreground. The mark in its title comes before its
    // hooks: a tool that waits in the middle of a turn, for an answer, shows it
    // there alone.
    readonly property string aiState: {
        if (!aiRunning) return ""
        var turn = AiCatalog.turnOfTitle(title)
        if (turn === 1 || (turn === 0 && _aiHookTurn === 1)) return "working"
        return _aiHookTurn === -1 ? "done" : "quiet"
    }
    // Whether it works again after it asked for attention: the mark in its title
    // says that it works, and began to after the badge of its pane was last
    // raised (setAttention). Told only of a tool whose mark rests while it waits
    // for an answer. Its hooks do not count here: they report a turn as under way
    // while it waits for an answer too.
    property bool aiWentOn: false
    readonly property bool _aiMarkWorks: aiRunning && AiCatalog.turnOfTitle(title) === 1
    on_AiMarkWorksChanged: aiWentOn = _aiMarkWorks && AiCatalog.restsToAsk(aiTool)
    // That badge, as setAttention was last told it.
    property int _attention: 0
    // The turn its hooks report: 1 under way, -1 ended, 0 none reported yet.
    // Claude Code alone reports them.
    property int _aiHookTurn: 0
    // Whether anything has been typed into this pane on this Mac since it was
    // built: a key, a paste, a scroll sent as arrow keys (termKeyPressed), or
    // a drop. Never cleared. A pane Reopen Closed Tab puts back resumes its AI
    // session only before (TerminalTabs._resumeAiSessionOnceAtPrompt).
    property bool typedInto: false
    // The question about a new AI session found here while aiSession works in
    // another folder: { old, new, group }, old and new as aiSession holds a
    // session and group the foreground process group new runs in; null when
    // there is none. answerAiSessionChange() answers it; until then aiSession
    // stays old. It goes unanswered when that AI quits or the pane closes.
    property var aiSessionChange: null
    // The last session answered, as "<group>:<sessionId>": not asked about
    // again while it runs in that group.
    property string _aiSessionChangeAnswered: ""
    onAiSessionChangeChanged: {
        if (!aiSessionChange) appRoot.aiSessionChangeGone(terminalContainer)
        _publishAiAsk()
    }
    // A pane closing while its question is asked closes the alert, and the
    // question on remote clients: only this pane could take their answer.
    // What it holds of an AI session stays theirs to see, as its session may
    // live on in another pane, which publishes it again.
    Component.onDestruction: {
        if (aiSessionChange && typeof appRoot !== "undefined")
            appRoot.aiSessionChangeGone(terminalContainer)
        if (aiSessionChange && ksession.sessionId.length > 0 && typeof sessionManager !== "undefined")
            sessionManager.publishPaneAiAsk(ksession.sessionId, null)
    }

    property size virtualResolution: Qt.size(kterminal.totalWidth, kterminal.totalHeight)
    // Fraction of the texture occupied by the unpainted FBO margin on each side.
    // kterminalSource samples a sourceRect that is `margin` cells larger than the
    // painted grid on every edge, leaving a transparent (black) border. The
    // dynamic shader uses this to paint that band with the frame color.
    property size marginFraction: Qt.size(kterminal.margin / kterminal.totalWidth,
                                          kterminal.margin / kterminal.totalHeight)
    property alias mainTerminal: kterminal

    property ShaderEffectSource mainSource: kterminalSource
    property BurnInEffect burnInEffect: burnInEffect
    property real fontWidth: 1.0
    property real screenScaling: 1.0
    property real scaleTexture: 1.0
    // Daemon session id -- needed to address ONE pane from a remote client.
    readonly property alias sessionId: ksession.sessionId
    property alias title: ksession.title
    property alias remoteOwnsSize: ksession.remoteOwnsSize
    property alias remoteWatching: ksession.remoteWatching
    property alias remoteControllerName: ksession.remoteControllerName
    property string currentDir: ""
    property string foregroundProcessName: ""
    property string foregroundProcessLabel: ""
    signal foregroundProcessChanged()
    // The git branch of the repository currentDir is in, for the sidebar's
    // cards and the pane header: read from its HEAD file (fileIO.gitBranch
    // starts no git) when the folder changes and in the folder poll, only
    // while this window's sidebar is shown or gitWanted (the pane has a
    // header), and again when either turns on. Empty with no repository,
    // and while a remote program runs (ssh...): its folder is elsewhere.
    // gitDirty: whether that repository has changes not committed, from the
    // last `git status` fileIO ran for it off this thread; asking is what
    // keeps it checked, so with the sidebar hidden no git runs.
    // gitHost: where that repository is hosted, for the icon before the
    // branch: "github", "bitbucket" or "git" (fileIO.gitHost).
    // gitRemoteUrl: the url of the remote it fetches from, with no password
    // in it (fileIO.gitRemoteUrl); empty with none.
    property string gitBranch: ""
    property bool gitDirty: false
    property string gitHost: ""
    property string gitRemoteUrl: ""
    property bool gitWanted: false
    onGitWantedChanged: _readGitBranch()
    function _readGitBranch() {
        if (!terminalWindow.sidebarShown && !gitWanted) return
        var remote = terminalTabs.isRemoteProcess(foregroundProcessName)
        var b = remote ? "" : fileIO.gitBranch(currentDir)
        if (b !== gitBranch) gitBranch = b
        var h = remote ? "" : fileIO.gitHost(currentDir)
        if (h !== gitHost) gitHost = h
        var u = remote ? "" : fileIO.gitRemoteUrl(currentDir)
        if (u !== gitRemoteUrl) gitRemoteUrl = u
        var d = !remote && fileIO.gitDirty(currentDir)
        if (d !== gitDirty) gitDirty = d
    }
    onCurrentDirChanged: _readGitBranch()
    Connections {
        target: terminalWindow
        function onSidebarShownChanged() { terminalContainer._readGitBranch() }
    }
    Connections {
        target: fileIO
        function onGitDirtyChanged(workTree) { terminalContainer._readGitBranch() }
    }
    function restoreSessionControl() { ksession.restoreSessionControl() }
    onTitleChanged: {
        currentDir = ksession.currentDir
        if (AiCatalog.turnOfTitle(title) !== 0) aiTask = AiCatalog.taskOfTitle(title)
        // Push escape-sequence title changes immediately rather than waiting
        // for the 2s poll — Claude CLI and similar tools update the title
        // continuously and remote clients should track it in real time.
        Qt.callLater(_sendMeta)
    }
    property bool _pendingRestoreLayoutFix: _attachSessionId !== ""

    property string _lastSentMeta: ""
    property bool _receivingMeta: false  // Guard to prevent echo-loop when applying incoming meta
    // Set when a restore could not reattach and had to CREATE instead: the notes
    // are stored against the OLD uuid and have to be moved once the new one is
    // known. Cleared once KSession reports the migration finished, so a later
    // session-id change does not repeat the request.
    property string _pendingNoteMigrationFrom: ""
    function _sendMeta() {
        if (_receivingMeta) return
        if (ksession.sessionId.length === 0) return
        var dt = terminalTabs.displayTitle(customTitle, title, currentDir, foregroundProcessName, foregroundProcessLabel)
        var fg = profileSettings.fontColor
        var bg = profileSettings.backgroundColor
        var fgR = Math.round(fg.r * 255)
        var fgG = Math.round(fg.g * 255)
        var fgB = Math.round(fg.b * 255)
        var bgR = Math.round(bg.r * 255)
        var bgG = Math.round(bg.g * 255)
        var bgB = Math.round(bg.b * 255)
        var frame = metaFrameColor
        var frR = Math.round(frame.r * 255)
        var frG = Math.round(frame.g * 255)
        var frB = Math.round(frame.b * 255)
        // Read straight off the tabs root rather than threading it through every
        // pane construction site: this is the same scope `displayTitle` above
        // comes from, and one source means a split pane can never disagree with
        // its tab about which window it is in.
        var wUuid = terminalTabs.windowUuid || ""
        if (!terminalTabs._windowFounderChosen && !terminalWindow._restoreMode && tabIndex === 0) {
            terminalTabs._windowFounderChosen = true
            terminalTabs.windowFounderSession = ksession.sessionId
        }
        if (_isWindowFounder) {
            terminalTabs.windowFounderSession = ksession.sessionId
        }
        // Restoring the founding pane after a daemon restart gives it a new id.
        // From then on the pane knows it is the founder, so a second restart in
        // the same run follows it too instead of saving a dead id for good.
        if (_attachSessionId !== "" && terminalTabs.windowFounderSession === _attachSessionId) {
            terminalTabs.windowFounderSession = ksession.sessionId
            _isWindowFounder = true
        }
        var founder = terminalTabs.windowFounderSession
        var key = windowId + "|" + tabIndex + "|" + customTitle + "|" + customWindowTitle + "|" + dt
                  + "|" + fgR + "," + fgG + "," + fgB + "|" + bgR + "," + bgG + "," + bgB
                  + "|" + frR + "," + frG + "," + frB
                  + "|" + wUuid + "|" + founder
        // Which tab and pane this is, for a daemon that keeps tab notes. Its
        // own automatic title too: with a custom tab title, dt does not show it.
        var pane = {}
        if (sessionManager.panesSupported) {
            pane = { tabId: tabUuid, index: paneIndex, count: paneCount, main: paneMain, place: panePlace, name: paneName,
                     autoTitle: terminalTabs.paneAutoTitle(title, currentDir, foregroundProcessName,
                                                           foregroundProcessLabel) }
            key += "|" + pane.tabId + "|" + pane.index + "|" + pane.count + "|" + pane.main + "|" + pane.place
                   + "|" + pane.name + "|" + pane.autoTitle
        }
        if (key === _lastSentMeta) return
        var sent = ksession.updateSessionMeta(windowId, tabIndex, customTitle, customWindowTitle, dt,
                                              fgR, fgG, fgB, bgR, bgG, bgB, wUuid, founder, pane,
                                              frR, frG, frB)
        // Only a META that went out stops the next identical one: one that
        // could not be sent is tried again with the next change or poll.
        if (sent > 0)
            _lastSentMeta = key
    }
    /// The META of a pane whose session id has just come, with its tab's.
    /// A pane split off while another window restores starts its shell only
    /// once that restore is done (startShellWhenAllowed in main.qml), after
    /// its split has sent the tab's METAs (sendTabPaneMetas); so the tab's
    /// METAs go again with it, each only if it changed or never went out. A
    /// restoring window sends its tabs' METAs itself once built.
    function _sendMetaForNewId() {
        if (!terminalWindow._restoreMode)
            terminalTabs.sendTabPaneMetas(tabIndex)
        _sendMeta()
    }
    Connections {
        target: terminalTabs
        function onWindowFounderSessionChanged() { Qt.callLater(_sendMeta) }
    }
    Connections {
        target: sessionManager
        function onPanesSupportedChanged() { Qt.callLater(_sendMeta) }
        function onSessionTurn(session, busy) { if (session === ksession.sessionId) _aiHookTurn = busy ? 1 : -1 }
        // The daemon tells the turns under way again, after this.
        function onDaemonConnected() { if (_aiHookTurn === 1) _aiHookTurn = 0 }
    }
    // The frame's colour for remote clients, sent in the META: as TerminalFrame
    // draws it (frameTint, which follows the frame colour, solidFrameColor,
    // ambientLight and the font and background colours), or the screen's
    // background colour when the pane has no frame (frameSize: from the
    // pane's own Size when it has one, else the profile's).
    readonly property color metaFrameColor: profileSettings && profileSettings.frameSize > 0
                                            ? profileSettings.frameTint : profileSettings.backgroundColor
    onMetaFrameColorChanged: Qt.callLater(_sendMeta)
    onWindowIdChanged: Qt.callLater(_sendMeta)
    onTabIndexChanged: Qt.callLater(_sendMeta)
    onCustomTitleChanged: Qt.callLater(_sendMeta)
    onCustomWindowTitleChanged: Qt.callLater(_sendMeta)
    onTabUuidChanged: {
        Qt.callLater(_sendMeta)
        Qt.callLater(_keepTabAiSession)
    }
    // A turn later, as for tabUuid: broadcastAllTabMetadata() sets both.
    onPaneMainChanged: Qt.callLater(_keepTabAiSession)
    onPaneIndexChanged: Qt.callLater(_sendMeta)
    onPaneCountChanged: Qt.callLater(_sendMeta)
    onPanePlaceChanged: Qt.callLater(_sendMeta)
    onPaneNameChanged: Qt.callLater(_sendMeta)

    Timer {
        id: _dirPollTimer
        interval: 2000
        repeat: true
        running: true
        onTriggered: {
            var dir = ksession.currentDir
            if (dir !== "" && dir !== terminalContainer.currentDir)
                terminalContainer.currentDir = dir

            var fg = ksession.foregroundProcessName
            var label = ksession.foregroundProcessLabel
            if (fg !== "" && fg !== terminalContainer.foregroundProcessName) {
                // Restore profile cursor settings when returning to the shell
                // after a DECSCUSR override from an app (e.g. vim, nvim).
                if (terminalContainer._cursorOverridden
                        && terminalContainer._shellNames.indexOf(fg) !== -1) {
                    kterminal.keyboardCursorShape = profileSettings.cursorShape
                    kterminal.blinkingCursor = profileSettings.blinkingCursor
                    terminalContainer._cursorOverridden = false
                }
                terminalContainer.foregroundProcessName = fg
                terminalContainer.foregroundProcessLabel = label
                terminalContainer.foregroundProcessChanged()
            } else if (label !== terminalContainer.foregroundProcessLabel) {
                terminalContainer.foregroundProcessLabel = label
            }
            // A branch switched in the same folder: HEAD changed.
            terminalContainer._readGitBranch()
            refreshAiSession()
            offerAiSessionChange()
            if (aiRunning) questionOnScreen()
            else questionWaiting = false

            // Push composed display title for poll-driven inputs: currentDir,
            // foregroundProcessName, and foregroundProcessLabel have no NOTIFY
            // signals, so this timer is the only path that picks up their
            // changes. OSC title updates are streamed separately via
            // onTitleChanged so they reach remote clients in real time.
            Qt.callLater(terminalContainer._sendMeta)
        }
    }
    property alias kterminal: kterminal

    property size terminalSize: kterminal.terminalSize
    property size fontMetrics: kterminal.fontMetrics

    // ----------------------------------------------------------------------
    // Activity-driven render gating (per pane)
    //
    // The global timeManager advances the `time` uniform that drives the
    // continuously-animated CRT effects and the burn-in decay. Running it
    // forever re-renders the full-screen shader every effects-frame even when
    // idle, starving the GUI thread under CPU contention (typing lag). This pane
    // registers with timeManager (acquire/release) ONLY while it actually needs
    // `time` to keep advancing; otherwise the timer stops and the scene
    // graph goes idle.
    //
    // `time` must keep advancing while ANY of these holds:
    //   (1) recent terminal activity — the window after the last kterminal paint
    //       (imagePainted), so the echo settles and burn-in can begin decaying;
    //   (2) a continuously-time-animated effect is enabled (strength > 0):
    //       flickering, horizontalSync, staticNoise, jitter, glowingLine — the
    //       only terms in terminal_dynamic.{vert,frag} whose output changes with
    //       `time` for identical content;
    //   (3) burn-in is still decaying — within burnInFadeDuration after the last
    //       paint (so we never quiesce mid-fade and freeze a ghost).
    //
    // CORRECTNESS: quiescing only freezes `time`. A keystroke echo / any PTY
    // output repaints kterminal -> its live ShaderEffectSource re-captures and
    // the dynamic shader re-composites with the current (frozen) `time` on that
    // same frame, so the paint is NEVER delayed by the gate. The same
    // imagePainted re-arms the activity window below, which re-acquires and
    // resumes the animation for the burn-in decay that follows. Because an
    // enabled animated effect keeps the pane permanently registered (predicate
    // term 2), `time` only ever freezes when it is irrelevant to output, so the
    // freeze is invisible.
    //
    // A blinking cursor toggles via update(cursorRect) -> paintEvent ->
    // imagePainted every ~0.5-1s; each toggle is an on-demand repaint through
    // the live source. It re-arms the short activity window (term 1) so `time`
    // ticks briefly then re-quiesces between blinks — NOT a continuous full
    // render.
    QtObject {
        id: renderGate

        // (2) any continuously-time-animated effect enabled for this pane.
        readonly property bool hasAnimatedEffect:
            profileSettings.flickering > 0
            || profileSettings.horizontalSync > 0
            || profileSettings.staticNoise > 0
            || profileSettings.jitter > 0
            || profileSettings.glowingLine > 0

        // (1) recent-activity window and (3) burn-in fade window, expressed as
        // the running state of their respective timers.
        property bool activityActive: false
        property bool burnInDecaying: false

        // Combined "this pane needs `time` to keep advancing" predicate. A pane
        // in a tab that is not showing never needs it, so only shown panes keep
        // the shared timer running.
        readonly property bool renderActive:
            terminalContainer.visible
            && (hasAnimatedEffect || activityActive || burnInDecaying)

        // Register/deregister with the single global timeManager on each edge of
        // renderActive. One acquire is paired with exactly one release.
        property bool _registered: false
        function _sync() {
            if (renderActive === _registered) return
            if (renderActive) timeManager.acquire()
            else timeManager.release()
            _registered = renderActive
        }
        onRenderActiveChanged: _sync()
        Component.onCompleted: _sync()
        Component.onDestruction: { if (_registered) { timeManager.release(); _registered = false } }
    }

    // Short window kept alive (re-armed) after every kterminal paint. Long
    // enough to bridge several effectsFrameSkip `time` updates so the echo
    // settles and burn-in starts decaying; short enough that an idle blinking
    // cursor re-quiesces between blinks.
    Timer {
        id: _activityTimer
        interval: 350
        repeat: false
        onRunningChanged: renderGate.activityActive = running
    }

    // Keeps `time` advancing until the burn-in fade fully completes after the
    // last paint. burnInFadeTime = 1 / fadeDurationSeconds (see BurnInEffect),
    // so the fade lasts 1000 / burnInFadeTime ms. A small margin guarantees the
    // final (fully-decayed) frame is rendered past the shader's clamp threshold.
    // Clamped to >= 1ms so the timer never degenerates into the Qt "interval 0 =
    // fire continuously" spin if burnInFadeTime is momentarily huge.
    Timer {
        id: _burnInDecayTimer
        interval: Math.max(1, (1000 / Math.max(burnInEffect.burnInFadeTime, 0.0001)) + 120)
        repeat: false
        onRunningChanged: renderGate.burnInDecaying = running
    }
    // If burn-in is turned off mid-fade, stop holding `time` for a decay that no
    // longer renders (the burn-shader variant is unloaded). Re-arm happens on the
    // next paint once burnIn > 0 again.
    Connections {
        target: profileSettings
        function onBurnInChanged() {
            if (profileSettings.burnIn <= 0)
                _burnInDecayTimer.stop()
        }
    }

    // Re-arm on EVERY real terminal paint. imagePainted fires after the FBO is
    // drawn (keystroke echo, PTY output, scroll, cursor-blink toggle), so this
    // re-acquires immediately with zero added paint latency.
    Connections {
        target: kterminal
        function onImagePainted() {
            _activityTimer.restart()
            if (profileSettings.burnIn > 0)
                _burnInDecayTimer.restart()
        }
    }

    // Manage copy and paste (gated on activeFocus so only focused pane responds)
    Connections {
        target: kterminal.activeFocus ? copyAction : null

        onTriggered: {
            kterminal.copyClipboard()
        }
    }
    Connections {
        target: kterminal.activeFocus ? pasteAction : null

        onTriggered: {
            kterminal.pasteClipboard()
        }
    }

    //When settings are updated sources need to be redrawn.
    Connections {
        target: profileSettings

        onFontScalingChanged: {
            terminalContainer.updateSources()
        }
    }
    Connections {
        target: profileSettings

        onFontWidthChanged: {
            terminalContainer.updateSources()
        }
    }
    // Track effective terminal pixel dimensions to avoid redundant full repaints.
    // Tab title changes can trigger ColumnLayout passes that fire
    // onWidthChanged/onHeightChanged even when the terminal area is unchanged.
    property int _lastEffectiveWidth: 0
    property int _lastEffectiveHeight: 0

    Connections {
        target: terminalContainer

        onWidthChanged: {
            terminalContainer._updateSourcesIfDimensionsChanged()
        }

        onHeightChanged: {
            terminalContainer._updateSourcesIfDimensionsChanged()
        }
    }

    function _updateSourcesIfDimensionsChanged() {
        var ew = Math.floor(width)
        var eh = Math.floor(height)
        if (ew === _lastEffectiveWidth && eh === _lastEffectiveHeight)
            return
        _lastEffectiveWidth = ew
        _lastEffectiveHeight = eh
        kterminal.update()
    }

    function updateSources() {
        kterminal.update()
    }

    function repairRestoreLayout() {
        ksession.syncTerminalSize()
        ksession.refresh()
        terminalContainer.updateSources()
    }

    function canRepairRestoreLayout() {
        // Hidden tabs keep their emulation state up to date, but only the
        // current tab should force a PTY resize/refresh repair.
        return terminalContainer._pendingRestoreLayoutFix
                && terminalContainer.visible
                && terminalContainer.sessionSizeActive
                && terminalContainer.terminalSize.width > 1
                && terminalContainer.terminalSize.height > 1
    }

    function completeRestoreLayoutFix() {
        if (!canRepairRestoreLayout())
            return false
        terminalContainer.repairRestoreLayout()
        terminalContainer._pendingRestoreLayoutFix = false
        return true
    }

    function scheduleRestoreLayoutFix() {
        if (_pendingRestoreLayoutFix)
            _restoreLayoutFixTimer.restart()
    }

    Timer {
        id: _restoreLayoutFixTimer
        interval: 50
        repeat: false
        onTriggered: {
            if (!terminalContainer._pendingRestoreLayoutFix) return
            if (!terminalContainer.visible) return
            if (terminalContainer.terminalSize.width <= 1 || terminalContainer.terminalSize.height <= 1) {
                _restoreLayoutFixTimer.restart()
                return
            }

            terminalContainer.completeRestoreLayoutFix()
        }
    }

    onVisibleChanged: if (visible) scheduleRestoreLayoutFix()
    onTerminalSizeChanged: scheduleRestoreLayoutFix()

    Connections {
        target: kterminal
        function onActiveFocusChanged() {
            if (kterminal.activeFocus)
                terminalContainer.scheduleRestoreLayoutFix()
        }
    }

    QMLTermWidget {
        id: kterminal

        property int textureResolutionScale: profileSettings.fontManager.lowResolutionFont ? Screen.devicePixelRatio : 1

        // Per-pane retro flag → the C++ widget's renderer selector (GPU text path
        // vs legacy QPainter). Bound to the SAME profile signal as
        // textureResolutionScale, so the GPU path is used iff the capture is
        // full-res (crisp profile). Declarative (not imperative in handleFontChanged)
        // so a tab created with a retro profile comes up in legacy mode from frame 1,
        // and a LIVE profile switch updates it immediately; the C++ setter then calls
        // update() to perform the node-family swap. NB: this assigns the C++
        // Q_PROPERTY directly — do NOT redeclare it as a QML `property` (that would
        // shadow the C++ one and the swap would never fire).
        lowResolutionFont: profileSettings.fontManager.lowResolutionFont

        property int margin: profileSettings.margin / screenScaling
        // More grid along the longer axis, so the frame does not stretch glyphs.
        property size frameGridScale: Utils.frameGridScale(profileSettings.frameSize, terminalWindow.normalizedWindowScale, parent.width, parent.height, profileSettings._frameTopBottom)
        property int totalWidth: Math.floor(parent.width / (screenScaling * fontWidth) * frameGridScale.width)
        property int totalHeight: Math.floor(parent.height / screenScaling * frameGridScale.height)

        property int rawWidth: totalWidth - 2 * margin
        property int rawHeight: totalHeight - 2 * margin

        textureSize: Qt.size(width / textureResolutionScale, height / textureResolutionScale)

        width: ensureMultiple(rawWidth, Screen.devicePixelRatio)
        height: ensureMultiple(rawHeight, Screen.devicePixelRatio)

        /** Ensure size is a multiple of factor. This is needed for pixel perfect scaling on highdpi screens. */
        function ensureMultiple(size, factor) {
            return Math.round(size / factor) * factor;
        }

        minimumColumns: appSettings.minimumColumns

        fullCursorHeight: true
        blinkingCursor: profileSettings.blinkingCursor
        keyboardCursorShape: profileSettings.cursorShape
        cursorCharacter: profileSettings.cursorCharacter

        colorScheme: profileSettings.terminalColorScheme !== "" ? profileSettings.terminalColorScheme : "cool-retro-term"
        sessionSizeActive: terminalContainer.sessionSizeActive
        backgroundSizeActive: terminalContainer.backgroundSizeActive

        // For preserveAnsiColors profiles, the profile "Font color" drives BOTH
        // the default (uncolored) text foreground and the cursor color, while
        // explicit ANSI/256/truecolor cells keep their real colors.  When the
        // profile is NOT preserveAnsiColors (CRT profiles) the override is
        // cleared (enabled == false) so the color scheme foreground and the
        // default "use character foreground" cursor behavior are used — CRT
        // profiles must NOT override the scheme fg (that would double-tint
        // through the shader).
        //
        // Validity is controlled by the *Enabled bool, not the color value:
        // a QML `color` is always valid, so C++ uses these bools to decide
        // whether to apply or clear the override.  Both are re-evaluated when
        // preserveAnsiColors toggles, fontColor changes, or colorScheme changes.
        readonly property bool _nativeFgOverrideEnabled: profileSettings.preserveAnsiColors
        defaultForegroundColorEnabled: _nativeFgOverrideEnabled
        defaultForegroundColor: profileSettings.fontColor
        keyboardCursorColorEnabled: _nativeFgOverrideEnabled
        keyboardCursorColor: profileSettings.fontColor

        // Deferred color scheme send — reads current profile colors at
        // execution time, not at queue time.  Qt.callLater deduplicates
        // by function identity, so multiple color-change signals in the
        // same event-loop turn collapse into a single call with the
        // final (correct) values.
        function _sendColorScheme() {
            if (ksession.sessionId.length > 0)
                ksession.sendColorScheme(profileSettings.fontColor,
                                         profileSettings.backgroundColor,
                                         profileSettings.frameColor,
                                         profileSettings.chromaColor,
                                         profileSettings.effectiveBrightness,
                                         profileSettings.effectiveBloom,
                                         profileSettings.preserveAnsiColors)
        }

        // Deferred font info send — same pattern as _sendColorScheme.
        function _sendFontInfo() {
            if (ksession.sessionId.length > 0)
                ksession.sendFontInfo(profileSettings.fontName,
                                      profileSettings.fontManager.baseWidth,
                                      profileSettings.fontWidth,
                                      profileSettings.lineSpacing,
                                      profileSettings.fontManager.lowResolutionFont,
                                      profileSettings.fontManager.pixelSize,
                                      profileSettings.preserveAnsiColors)
        }

        // Deferred font hash send — sends a lightweight hash (name + CRC32)
        // so the remote client can check its cache before requesting full font data.
        // Must be called before _sendFontInfo so the font is available
        // when the client resolves the family name.
        function _sendFontHash() {
            if (ksession.sessionId.length > 0) {
                var source = profileSettings.fontManager.fontFilePath(profileSettings.fontName)
                if (source && source !== "")
                    ksession.sendFontHash(profileSettings.fontName, source)
            }
        }

        // Sends full font file data on demand (when a remote client requests it via
        // MSG_FONT_DATA_REQ after a cache miss on the hash).
        function _sendFontData(fontName) {
            if (ksession.sessionId.length > 0) {
                var source = profileSettings.fontManager.fontFilePath(fontName)
                if (source && source !== "")
                    ksession.sendFontData(fontName, source)
                else
                    console.warn("_sendFontData: no source for font:", fontName)
            }
        }

        // Deferred cursor settings send — same pattern as _sendColorScheme.
        // For preserveAnsiColors profiles the cursor color follows the profile
        // "Font color" (matching the local Mac view); CRT profiles send
        // cursorColorValid == false so remote clients fall back to the default
        // foreground color.
        function _sendCursorSettings() {
            if (ksession.sessionId.length > 0) {
                var useColor = profileSettings.preserveAnsiColors
                ksession.sendCursorSettings(profileSettings.cursorShape,
                                            profileSettings.blinkingCursor,
                                            profileSettings.cursorCharacter,
                                            useColor,
                                            useColor ? profileSettings.fontColor : noColor)
            }
        }
        // Placeholder color passed when the cursor color is not in use.
        readonly property color noColor: "black"

        // Deferred profile index send — same pattern as _sendColorScheme.
        function _sendProfileIndex() {
            if (ksession.sessionId.length > 0 && profileSettings.currentProfileIndex >= 0)
                ksession.sendProfileIndex(profileSettings.currentProfileIndex)
        }

        // Deferred auto-answer policy send — same pattern as _sendProfileIndex.
        // Sends the pane-local resolved value (seeded by pushAutoAnswerPolicy).
        function _sendAutoAnswerSessionPhrases() {
            if (ksession.sessionId.length > 0)
                ksession.sendAutoAnswerSessionPhrases(appSettings._autoAnswerPhraseListVersion)
        }

        function _sendAutoAnswerPolicy() {
            if (ksession.sessionId.length > 0)
                ksession.sendAutoAnswerPolicy(terminalContainer.autoAnswerEffective)
        }

        session: QMLTermSession {
            id: ksession

            onFinished: {
                terminalContainer._forgetAiSession()
                terminalContainer.sessionFinished()
            }
            onBellRequest: terminalContainer.bellRequested()
            onActivity: terminalContainer.activityDetected()
            onTermKeyPressed: {
                terminalContainer.typedInto = true
                terminalContainer.lastTypedMs = Date.now()
            }
            onSessionReplaced: terminalContainer.sessionReplaced()
            onAttentionAcknowledged: terminalContainer.attentionAcknowledged()
            onNoteChanged: terminalContainer.noteStateChanged()
            onWindowNoteChanged: terminalContainer.noteStateChanged()
            onNoteKnownChanged: terminalContainer.noteStateChanged()
            onNoteRejected: function(requestId, status, windowScope, currentText, sessionId) {
                terminalContainer.noteRejected(requestId, status, windowScope, currentText, sessionId)
            }
            onNoteAccepted: function(requestId, windowScope, sessionId) {
                terminalContainer.noteAccepted(requestId, windowScope, sessionId)
            }
            onNoteWritesAbandoned: function(requestIds) {
                terminalContainer.noteWritesAbandoned(requestIds)
            }
            onNoteMigrationFinished: function() {
                // Retries live in KSession, which is the only place that sees
                // both entry points. All that is left here is to stop repeating
                // the request on a later session-id change. On failure the
                // source stays in ksession.pendingNoteMigrationFrom(), which the
                // split tree persists.
                terminalContainer._pendingNoteMigrationFrom = ""
            }
            onSessionIdChanged: {
                if (ksession.sessionId.length > 0) {
                    Qt.callLater(kterminal._sendColorScheme)
                    Qt.callLater(kterminal._sendFontHash)
                    Qt.callLater(kterminal._sendFontInfo)
                    Qt.callLater(kterminal._sendCursorSettings)
                    Qt.callLater(kterminal._sendProfileIndex)
                    Qt.callLater(kterminal._sendAutoAnswerPolicy)
                    Qt.callLater(kterminal._sendAutoAnswerSessionPhrases)
                    terminalContainer._lastSentMeta = ""
                    Qt.callLater(terminalContainer._sendMetaForNewId)
                    if (terminalContainer._pendingNoteMigrationFrom !== "")
                        ksession.migrateNote(terminalContainer._pendingNoteMigrationFrom)
                    terminalContainer._takeSavedAiSession()
                    // The browser panes beside it may now belong to it.
                    appRoot.publishBrowserPanesSoon()
                }
            }
            // Remote client requested full font data (cache miss after receiving hash).
            onFontDataRequested: function(fontName) {
                kterminal._sendFontData(fontName)
            }
            // DECTCEM: runtime cursor visibility changed by the running program.
            onCursorVisibilityRequest: function(visible) {
                ksession.sendCursorVisibility(visible)
            }
            // DECSCUSR: app-requested cursor shape override.
            // Shape 0 means "reset to default" (restore profile settings).
            onCursorShapeRequest: function(shape, blinking) {
                if (shape === 0) {
                    // DECSCUSR(0): reset to profile defaults
                    kterminal.keyboardCursorShape = profileSettings.cursorShape
                    kterminal.blinkingCursor = profileSettings.blinkingCursor
                } else {
                    terminalContainer._cursorOverridden = true
                    kterminal.keyboardCursorShape = shape
                    kterminal.blinkingCursor = blinking
                }
            }
            // Remote client requested a profile change for this session.
            // Apply to THIS terminal's profileSettings (not the active tab),
            // so profile changes target the correct tab even when another tab
            // is active on the Mac.
            onProfileSelectRequested: function(profileIndex, listVersion) {
                if (listVersion !== appSettings._profileListVersion) return
                if (profileIndex < 0 || profileIndex >= appSettings.profilesList.count) return
                var entry = appSettings.profilesList.get(profileIndex)
                if (entry.obj_string === "") return
                profileSettings.loadFromString(entry.obj_string)
                profileSettings.currentProfileIndex = profileIndex
                // The tab's row, and the window's profile while the tab is
                // shown, follow one pane of it (TerminalTabs.tabProfileFollows):
                // another pane's profile stays its own.
                var idx = terminalContainer.tabIndex
                if (!terminalTabs.tabProfileFollows(idx, ksession.sessionId)) return
                // Persist in tabsModel so the profile sticks across tab switches
                terminalTabs.tabsModel.setProperty(idx, "profileString",
                    profileSettings.composeProfileString())
                terminalTabs.tabsModel.setProperty(idx, "profileIndex", profileIndex)
                // If this is the active tab, sync to appSettings too
                if (terminalTabs.currentIndex === idx && appRoot.activeTerminalWindow === terminalWindow)
                    profileSettings.syncToAppSettings()
            }
            // Remote client drag-reordered this session's TAB. Only act when the
            // index actually differs: every rename also carries a tabIndex, and
            // broadcastAllTabMetadata echoes the layout back, so acting on an
            // unchanged value would move tabs on every title edit and could
            // ping-pong with the Mac's own broadcast.
            onTabPositionRequested: function(tabIndex) {
                var from = terminalContainer.tabIndex
                if (from < 0 || tabIndex < 0 || tabIndex === from) return
                if (typeof terminalTabs === "undefined" || !terminalTabs) return
                terminalTabs.applyRemoteTabMove(from, tabIndex)
            }

            // Remote client renamed this session's tab or window title.
            onSessionMetaReceived: function(customTitle, customWindowTitle) {
                terminalContainer._receivingMeta = true
                var idx = terminalContainer.tabIndex
                // Update tab custom title
                terminalContainer.customTitle = customTitle
                if (idx >= 0 && idx < terminalTabs.tabsModel.count)
                    terminalTabs.tabsModel.setProperty(idx, "customTitle", customTitle)
                // Update window custom title
                terminalContainer.customWindowTitle = customWindowTitle
                terminalTabs.customWindowTitle = customWindowTitle
                // Reset guard via callLater so it stays true through the
                // deferred _sendMeta calls queued by onCustomTitleChanged.
                Qt.callLater(function() { terminalContainer._receivingMeta = false })
            }
            // Remote client named this pane, or reset its name. Not set here: the
            // name is the pane's own (SplitPane.paneName). TerminalTabs sets it
            // there and hands it back to paneName, which sends it in the META,
            // as after the Rename Pane dialog.
            onPaneRenameRequested: function(name) { terminalContainer.paneRenameRequested(name) }
            // Daemon pushed a new auto-answer policy for THIS session (a remote
            // client toggled it, or the value delivered on attach). KSession has
            // already applied it to the local detector and did NOT echo to the
            // daemon. Update the pane-local resolved value so the deferred
            // re-send on sessionIdChanged (reconnect) carries the new truth, then
            // bubble up so a single-leaf tab reflects it in its tri-state. Do NOT
            // call sendAutoAnswerPolicy here — that would echo back to the daemon.
            onAutoAnswerPolicyPushed: function(enabled) {
                terminalContainer.autoAnswerEffective = enabled
                // Flag the pane so a later bulk refreshAllAutoAnswer doesn't stomp
                // this remote override (see autoAnswerExplicit).
                terminalContainer.autoAnswerExplicit = true
                terminalContainer.autoAnswerPolicyPushed(enabled)
            }
            onAutoAnswerSessionPhrasesPushed: function(listVersion, ids) {
                // Selection made against an older global list: drop it and re-seed
                // from current settings. That DOES echo, which is intended -- it
                // replaces the daemon's stale set, and the daemon's byte-compare
                // terminates the exchange in one hop.
                if (listVersion !== appSettings._autoAnswerPhraseListVersion) {
                    terminalContainer.applyAutoAnswerPhrases()
                    return
                }
                ksession.setAutoAnswerEnabledPhrases(ids)
                terminalContainer.autoAnswerPhrasesExplicit = true
                // Deliberately NOT echoing: the daemon is the source of this value.
            }
        }

        QMLTermScrollbar {
            id: kterminalScrollbar
            terminal: kterminal
            anchors.margins: width * 0.5
            width: terminal.fontMetrics.width * 0.75
            Rectangle {
                anchors.fill: parent
                anchors.topMargin: 1
                anchors.bottomMargin: 1
                color: "white"
                opacity: 0.7
            }
        }

        // Where the view is in a terminal wider than the pane, shown while the
        // person pans, as the scroll bar is while they scroll.
        Rectangle {
            id: panBar
            readonly property real textWidth: kterminal.columns * kterminal.fontMetrics.width
            visible: kterminal.panRange > 0 && opacity > 0
            anchors.bottom: parent.bottom
            anchors.bottomMargin: height * 0.5
            height: Math.max(2, kterminal.fontMetrics.width * 0.4)
            width: textWidth > 0 ? parent.width * (textWidth - kterminal.panRange) / textWidth : 0
            x: kterminal.panRange > 0 ? (parent.width - width) * kterminal.panOffset / kterminal.panRange : 0
            color: "white"
            opacity: 0

            Behavior on opacity {
                NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
            }
            Connections {
                target: kterminal
                function onPannedByPerson() {
                    panBar.opacity = 0.7
                    panBarHideTimer.restart()
                }
            }
            Timer {
                id: panBarHideTimer
                onTriggered: panBar.opacity = 0
            }
        }

        // In an item of their own to be cut at the sides of a panned terminal, as
        // its text is (TerminalDisplay::updateGpuClip): a tag is at the right end
        // of the columns, which is then past the item's side, and kterminalSource
        // takes in the margin around the item.
        Item {
            anchors.fill: parent
            clip: kterminal.panRange > 0

            // The device's name at the right end of a prompt a paired device typed to
            // Claude Code (TerminalDisplay::promptTags, which also says where). Drawn
            // inside kterminal in the colours of its plain text, so the CRT effects
            // take it as they take the text. The name is plain text, never markup.
            Repeater {
                // A count, not the list: the list is a new one each time a tag
                // moves, so on every scroll, and a Repeater makes all its items
                // anew for a new list but keeps them while the count stays.
                model: kterminal.promptTags.length

                delegate: Rectangle {
                    id: promptTag

                    required property int index
                    // Undefined for a moment when the list gets shorter, until the
                    // Repeater drops this item.
                    readonly property var tag: kterminal.promptTags[index]
                    readonly property color ink: kterminal.plainForegroundColor
                    // The first of the prompt's rows with room for the tag at its
                    // right end, a cell clear of its text; else the line under the
                    // prompt, the tag never covering the prompt's words. Only with
                    // no room there either, its last row.
                    readonly property var row: {
                        if (!tag)
                            return null
                        var rows = tag.rows
                        var room = tag.right - width - kterminal.fontMetrics.width
                        for (var i = 0; i < rows.length; ++i) {
                            if (rows[i].free <= room)
                                return rows[i]
                        }
                        if (tag.below && tag.below.free <= room)
                            return tag.below
                        return rows.length > 0 ? rows[rows.length - 1] : null
                    }

                    visible: row !== null && row.shown
                    height: tag ? Math.max(6, Math.round(tag.height * 0.8)) : 0
                    width: label.width + height
                    radius: height / 2
                    x: tag ? tag.right - width : 0
                    y: row !== null ? row.y + Math.round((tag.height - height) / 2) : 0
                    // Opaque, so text under it (a prompt with no row to spare) does
                    // not show through.
                    color: Qt.tint(kterminal.plainBackgroundColor, Qt.rgba(ink.r, ink.g, ink.b, 0.16))
                    border.width: 1
                    border.color: Qt.rgba(ink.r, ink.g, ink.b, 0.6)

                    Text {
                        id: label
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, Math.max(promptTag.height, kterminal.width * 0.4))
                        text: !promptTag.tag ? ""
                              : promptTag.tag.name !== "" ? promptTag.tag.name
                              : qsTr("Device")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: promptTag.ink
                        font.family: kterminal.font.family
                        font.pixelSize: Math.max(5, Math.round(promptTag.height * 0.7))
                    }
                }
            }
        }

        // Track last applied font parameters to skip redundant recalculations.
        // Profile sync on tab switch re-fires terminalFontChanged even when
        // nothing changed, which would trigger setVTFont → SIGWINCH, causing
        // full-screen apps (Claude CLI, vim, htop) to visibly redraw.
        property string _lastFontFamily: ""
        property int _lastPixelSize: 0
        property int _lastLineSpacing: -1
        property real _lastScreenScaling: -1
        property real _lastFontWidth: -1
        property bool _lastLowRes: false

        function handleFontChanged(fontFamily, pixelSize, lineSpacing, screenScaling, fontWidth, lowResolutionFont) {
            if (!kterminal) return

            if (fontFamily === _lastFontFamily
                && pixelSize === _lastPixelSize
                && lineSpacing === _lastLineSpacing
                && screenScaling === _lastScreenScaling
                && fontWidth === _lastFontWidth
                && lowResolutionFont === _lastLowRes) {
                return
            }
            _lastFontFamily = fontFamily
            _lastPixelSize = pixelSize
            _lastLineSpacing = lineSpacing
            _lastScreenScaling = screenScaling
            _lastFontWidth = fontWidth
            _lastLowRes = lowResolutionFont

            kterminal.lineSpacing = lineSpacing;
            kterminal.antialiasText = !lowResolutionFont;
            kterminal.smooth = !lowResolutionFont;
            kterminal.enableBold = !lowResolutionFont;
            kterminal.enableItalic = !lowResolutionFont;

            kterminal.font = Qt.font({
                family: fontFamily,
                pixelSize: pixelSize
            });

            terminalContainer.fontWidth = fontWidth;
            terminalContainer.screenScaling = screenScaling;
            scaleTexture = Math.max(1.0, Math.floor(screenScaling * appSettings.windowScaling));
        }

        Connections {
            target: appSettings

            onWindowScalingChanged: {
                scaleTexture = Math.max(1.0, Math.floor(terminalContainer.screenScaling * appSettings.windowScaling));
            }
        }

        // Resend the full color scheme to the daemon when the profile's
        // colors change (profile switch, or direct color edit).
        // Qt.callLater deduplicates by function identity, so rapid
        // changes (e.g. profile switch updating all three colors)
        // collapse into a single send with the final values.
        Connections {
            target: profileSettings
            // Color changes trigger both: _sendColorScheme (full palette for the
            // active session) and _sendMeta (fg/bg RGB embedded in session meta
            // so the client session list can tint icons for non-attached sessions).
            // fontColor also drives the cursor color for preserveAnsiColors
            // profiles, so resend cursor settings when it changes.
            onFontColorChanged: { Qt.callLater(kterminal._sendColorScheme); Qt.callLater(kterminal._sendCursorSettings); Qt.callLater(terminalContainer._sendMeta) }
            onBackgroundColorChanged: { Qt.callLater(kterminal._sendColorScheme); Qt.callLater(terminalContainer._sendMeta) }
            onFrameColorChanged: Qt.callLater(kterminal._sendColorScheme)
            onTerminalColorSchemeChanged: Qt.callLater(kterminal._sendColorScheme)
            // preserveAnsiColors toggles whether the cursor color is in use.
            onPreserveAnsiColorsChanged: { Qt.callLater(kterminal._sendColorScheme); Qt.callLater(kterminal._sendFontInfo); Qt.callLater(kterminal._sendCursorSettings) }
            onChromaColorChanged: Qt.callLater(kterminal._sendColorScheme)
            onBrightnessChanged: Qt.callLater(kterminal._sendColorScheme)
            onBloomChanged: Qt.callLater(kterminal._sendColorScheme)
            onFontNameChanged: { Qt.callLater(kterminal._sendFontHash); Qt.callLater(kterminal._sendFontInfo) }
            onFontWidthChanged: Qt.callLater(kterminal._sendFontInfo)
            onLineSpacingChanged: Qt.callLater(kterminal._sendFontInfo)
            onCursorShapeChanged: Qt.callLater(kterminal._sendCursorSettings)
            onBlinkingCursorChanged: Qt.callLater(kterminal._sendCursorSettings)
            onCursorCharacterChanged: Qt.callLater(kterminal._sendCursorSettings)
            onCurrentProfileIndexChanged: Qt.callLater(kterminal._sendProfileIndex)
            onProfileChanged: {
                Qt.callLater(kterminal._sendColorScheme)
                Qt.callLater(kterminal._sendFontHash)
                Qt.callLater(kterminal._sendFontInfo)
                Qt.callLater(kterminal._sendCursorSettings)
                Qt.callLater(kterminal._sendProfileIndex)
                Qt.callLater(terminalContainer._sendMeta)
            }
        }

        function startSession() {
            // Seed THIS session's enabled trigger phrases from the app-wide list's
            // checkbox states. Per-session by design: later edits to the app-wide
            // list do not retro-apply to a session that already exists. Seeding
            // here (rather than letting KSession lazily fall back to the built-in
            // table) is also what lets a USER-ADDED phrase ever fire, since the
            // lazy path only knows the compiled-in ids.
            ksession.setAutoAnswerEnabledPhrases(appSettings.autoAnswerEnabledPhraseIds())

            // The launch's -e command and --workdir folder (main.cpp) are for
            // the new shells of the window opened for them, not for any other
            // window -- a restored one would run the command in each pane
            // whose session was gone -- nor for a pane that came to attach a
            // saved session.
            var commandLine = terminalWindow.commandLineWindow && terminalContainer._attachSessionId === ""

            // Custom command for split pane (e.g. ssh -t user@host)
            if (terminalContainer.shellCommand !== "") {
                ksession.setShellProgram(terminalContainer.shellCommand);
                ksession.setArgs(terminalContainer.shellArgs);
            } else if (commandLine && defaultCmd) {
                // Retrieve the variable set in main.cpp if arguments are passed.
                ksession.setShellProgram(defaultCmd);
                ksession.setArgs(defaultCmdArgs);
            } else if (profileSettings.useCustomCommand) {
                var args = Utils.tokenizeCommandLine(profileSettings.customCommand);
                ksession.setShellProgram(args[0]);
                ksession.setArgs(args.slice(1));
            } else {
                // Default shell parameters for auto login.
                ksession.setArgs(Utils.loginShellFlags(sessionManager.loginShell()));
            }

            // "$HOME": main.cpp's workdir when no --workdir is given.
            var wd = terminalContainer.initialWorkDir !== "" ? terminalContainer.initialWorkDir
                   : commandLine ? workdir : "$HOME"
            if (wd)
                ksession.initialWorkingDirectory = wd;

            // Queue text to send after the shell prompt appears (e.g. cd after SSH login)
            if (terminalContainer.initialSendText !== "")
                ksession.sendTextOnceReady(terminalContainer.initialSendText, profileSettings.promptCharacters)

            // Enable daemon-backed persistent session
            ksession.persistentSession = true

            if (terminalContainer._attachSessionId !== "") {
                var result = ksession.attachToSession(terminalContainer._attachSessionId)
                if (result < 0) {
                    terminalContainer._pendingRestoreLayoutFix = false
                    // The daemon session is gone, so this becomes a CREATE under
                    // a new uuid. Its note is keyed by the old one -- unless an
                    // OLDER lineage was carried in, in which case the record is
                    // under that one and this id never had it.
                    // APPEND, not "only if empty": an intermediate session can
                    // have acquired a note of its own while an older lineage was
                    // stalled, so both sources have to be replayed.
                    if (terminalContainer._pendingNoteMigrationFrom === "")
                        terminalContainer._pendingNoteMigrationFrom = terminalContainer._attachSessionId
                    else if (terminalContainer._pendingNoteMigrationFrom.split(",").indexOf(terminalContainer._attachSessionId) < 0)
                        terminalContainer._pendingNoteMigrationFrom += "," + terminalContainer._attachSessionId
                    // Daemon session gone -- try restoring saved scrollback.
                    // A file whose rows are not put back stays: one that
                    // could not be read (its key unread or another, the
                    // file damaged) or with no saved size to put them back
                    // at. The 7-day cleanup takes it (cleanupStaleFiles).
                    var encName = terminalContainer._attachSessionId + ".enc"
                    var encPath = scrollbackHelper.scrollbackDir() + "/" + encName
                    var savedRows = terminalContainer._savedRows
                    var savedCols = terminalContainer._savedCols
                    if (scrollbackHelper.fileExists(encPath)) {
                        var sized = savedRows > 0 && savedCols > 0
                        var scrollData = sized ? scrollbackHelper.loadDecrypted(encPath) : null
                        if (scrollData && scrollData.byteLength > 0) {
                            ksession.feedScrollback(scrollData, savedRows, savedCols)
                            terminalContainer._restoredFrom = encPath
                        } else {
                            console.warn("Saved history not put back, its file kept: " + encName
                                         + (sized ? " (could not be read)" : " (no saved size)"))
                        }
                    }
                    // Daemon restarted between launches: the recreated session
                    // (via CREATE_WITH_SCROLLBACK) must keep its ORIGINAL creation
                    // time so ordering and uptime reflect true age, not now. 0
                    // (no saved value / fresh) leaves the daemon to stamp now.
                    if (terminalContainer._attachCreatedAt > 0)
                        ksession.setRestoreCreatedAt(terminalContainer._attachCreatedAt)
                    _startShellWhenAllowed()
                } else {
                    // Daemon alive. Its replay can begin after what the .enc
                    // holds: when it was started again since, the .enc's rows
                    // went back into the pane alone, and its ring keeps 8 MB.
                    // Those rows go before the replay; the file stays until the
                    // next save writes it over, so a quit before then keeps them.
                    var keptPath = scrollbackHelper.scrollbackDir() + "/" + terminalContainer._attachSessionId + ".enc"
                    var keptData = scrollbackHelper.loadDecrypted(keptPath)
                    if (keptData && keptData.byteLength > 0)
                        ksession.keepOlderScrollback(keptData)
                }
            } else {
                _startShellWhenAllowed()
            }
            if (terminalContainer.autoFocusOnStart)
                forceActiveFocus();
            terminalContainer.scheduleRestoreLayoutFix()
        }

        // Starting a shell is a CREATE, and a CREATE during a restore destroys
        // the sessions of panes that have not reattached yet -- so it may have
        // to wait; see startShellWhenAllowed() in main.qml. The guard keeps a
        // pane closed while it waited from starting a shell nobody can see.
        property var _shellStartGuard: ({ valid: true })
        function _startShellWhenAllowed() {
            var guard = _shellStartGuard
            appRoot.startShellWhenAllowed(function() {
                if (guard.valid) ksession.startShellProgram()
            })
        }
        Component.onCompleted: {
            // Reserve ownership before starting the first shell. Its session
            // id may arrive after a reorder or even after that pane is closed;
            // no later occupant of index zero gets a second chance to claim it.
            if (!terminalTabs._windowFounderChosen && !terminalWindow._restoreMode && tabIndex === 0) {
                terminalTabs._windowFounderChosen = true
                terminalContainer._isWindowFounder = true
            }
            profileSettings.fontManager.terminalFontChanged.connect(handleFontChanged);
            profileSettings.fontManager.refresh()
            kterminal.setFilePathEditorCommand(profileSettings.editorCommand)
            // A split pane is created with its tab's resolved value already set
            // (SplitPane._splitNow), and nothing pushes the policy to it after,
            // so the detector has to be armed from that value here.
            ksession.setAutoAnswerEnabled(terminalContainer.autoAnswerEffective)
            startSession();
        }
        Component.onDestruction: {
            _shellStartGuard.valid = false
            profileSettings.fontManager.terminalFontChanged.disconnect(handleFontChanged);
        }

    }

    Component {
        id: contextMenuComponent
        FullContextMenu {}
    }

    Loader {
        id: menuLoader
        sourceComponent: contextMenuComponent
    }
    property alias contextmenu: menuLoader.item
    Connections {
        target: contextmenu
        function onClosed() { kterminal.clearHoverHotSpot() }
    }

    MouseArea {
        id: terminalMouseArea
        property real margin: profileSettings.margin
        property size frameSize: Utils.frameSizePerAxis(profileSettings.frameSize, terminalWindow.normalizedWindowScale, width, height, profileSettings._frameTopBottom)
        property bool hoverHotSpotActive: false
        // True between a right-button press that opened the context menu and its
        // release — guards the release/drag from being forwarded to the PTY.
        property bool _rightClickMenuOpen: false
        // While Settings > Web > Open links in a browser pane is on, a plain
        // click on a web link opens it there, and Cmd+click in the default
        // browser. The click is the press and release of the left button
        // without a drag between them; it opens once the time for a double
        // click has passed with no second press, so a double click still
        // selects the link's word.
        property bool _linkOpensExternally: false
        property point _linkPressAt
        property bool _linkClickPending: false
        Timer {
            id: linkClickTimer
            interval: Qt.styleHints.mouseDoubleClickInterval
            property point at
            onTriggered: kterminal.activateHotSpotAt(at.x, at.y, "click-action")
        }
        // While Settings > Editor > Open files in an editor pane is on, a plain
        // click on a file on this Mac opens it in a file pane beside, as a
        // plain click on a web link opens it in a browser pane: once the time
        // for a double click has passed, with no drag. Cmd+click opens it as
        // it always has. A remote session's files are not on this Mac.
        property bool _fileClickPending: false
        Timer {
            id: fileClickTimer
            interval: Qt.styleHints.mouseDoubleClickInterval
            property point at
            onTriggered: {
                var info = terminalMouseArea._fileAt(at)
                if (info) terminalContainer.fileOpenRequested(info.path, info.line > 0 ? info.line : 0)
            }
        }
        // The file on this Mac named by the text under `coord`, read on disk
        // (TerminalDisplay::resolveFilePathInfoAt): { path, line }; null for
        // none, or a folder.
        function _fileAt(coord) {
            var info = kterminal.resolveFilePathInfoAt(coord.x, coord.y)
            return info.path && !info.isDir ? info : null
        }
        function _webLinkAt(coord) {
            if (kterminal.hotSpotTypeAt(coord.x, coord.y) !== 1 /* Link */)
                return false
            return /^(https?:\/\/|www\.)/i.test(kterminal.hotSpotTextAt(coord.x, coord.y))
        }

        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        hoverEnabled: true
        anchors.fill: parent
        cursorShape: hoverHotSpotActive ? Qt.PointingHandCursor : (kterminal.terminalUsesMouse ? Qt.ArrowCursor : Qt.IBeamCursor)
        onWheel: function(wheel) {
            if (wheel.modifiers & Qt.ControlModifier) {
               wheel.angleDelta.y > 0 ? zoomIn.trigger() : zoomOut.trigger();
            } else {
                var angle = wheel.angleDelta
                if (kterminal.panRange > 0) {
                    angle = kterminal.panWithWheel(wheel.pixelDelta, wheel.angleDelta, wheel.modifiers, wheel.phase,
                                                   kterminal.totalWidth * (1 + frameSize.width * 2) / width)
                    if (angle.y === 0)
                        return
                }
                var coord = correctDistortion(wheel.x, wheel.y);
                var delta = Qt.point(angle.x, angle.y * appSettings.scrollSpeed);
                kterminal.simulateWheel(coord.x, coord.y, wheel.buttons, wheel.modifiers, delta);
            }
        }
        onDoubleClicked: function(mouse) {
            // The second press came before this, and its release is to come:
            // not the plain click that opens a link or a file.
            _linkClickPending = false
            _fileClickPending = false
            var coord = correctDistortion(mouse.x, mouse.y);
            kterminal.simulateMouseDoubleClick(coord.x, coord.y, mouse.button, mouse.buttons, mouse.modifiers);
        }
        onPressed: function(mouse) {
            kterminal.forceActiveFocus()
            terminalContainer.activated()
            if (mouse.button === Qt.RightButton) {
                // Right-click ALWAYS opens the local context menu, even when the
                // program has enabled xterm mouse reporting (e.g. a fullscreen TUI
                // like the Claude CLI). Flag the open so the matching release/drag
                // are not forwarded to the PTY (a release with no press glitches
                // ncurses / leaves a stuck mouse state).
                _rightClickMenuOpen = true
                // Check for openable target (file path or URL) under cursor
                var rcoord = correctDistortion(mouse.x, mouse.y);
                var isRemote = _isRemoteSession()
                var hasSelection = kterminal.hasSelection()
                var openTarget = ""
                var isFile = false, isFolder = false, isLink = false
                // For Show in Finder: the target as a file or folder on this
                // Mac, absolute; never a remote session's, whose files are not here
                var finderPath = ""
                if (!hasSelection) {
                    if (!isRemote) {
                        // The longest text under the pointer that names an existing
                        // file or folder, spaces and a leading ~ included. Its text,
                        // not the word under the pointer, is what Copy and Open use.
                        var rinfo = kterminal.resolveFilePathInfoAt(rcoord.x, rcoord.y)
                        if (rinfo.path) {
                            openTarget = rinfo.text
                            finderPath = rinfo.path
                            if (rinfo.isDir)
                                isFolder = true
                            else
                                isFile = true
                        }
                    }
                    if (openTarget === "") {
                        var ht = kterminal.hotSpotTypeAt(rcoord.x, rcoord.y)
                        if (ht === 1 /* Link */) {
                            var linkText = kterminal.hotSpotTextAt(rcoord.x, rcoord.y)
                            if (linkText !== "") {
                                openTarget = linkText
                                // Only these open (TerminalDisplay::openLink)
                                isLink = /^(https?|mailto):/.test(linkText) || linkText.indexOf("://") < 0
                            }
                        } else if (ht === 3 /* FilePath */) {
                            var fileText = kterminal.hotSpotTextAt(rcoord.x, rcoord.y)
                            if (fileText !== "") {
                                if (_looksLikeDomain(fileText)) {
                                    openTarget = fileText; isLink = true
                                } else {
                                    var fullText = _cleanPathText(kterminal.extractPathTextAt(rcoord.x, rcoord.y))
                                    if ((fullText !== "" && fullText.endsWith("/")) || _looksLikeDirectory(fileText.split(":")[0])) {
                                        isFolder = true
                                        openTarget = fullText !== "" ? fullText : fileText
                                    } else {
                                        isFile = true
                                        openTarget = fileText
                                    }
                                    // Matched by its look, not found on disk: shown
                                    // only if it is there. The path is the one Open
                                    // Folder opens (actionOpenFolder), or Open File's
                                    // hotspot (FilePathFilter::HotSpot::activate).
                                    if (!isRemote) {
                                        var spot = isFolder ? null : _hotSpotFileAt(rcoord.x, rcoord.y)
                                        finderPath = _finderPathOf(isFolder ? _cleanPathText(openTarget)
                                                                            : spot ? spot.path : "")
                                    }
                                }
                            }
                        }
                    }
                    if (openTarget === "" && isRemote) {
                        var remotePath = kterminal.extractPathTextAt(rcoord.x, rcoord.y)
                        if (remotePath !== "") {
                            openTarget = remotePath
                            var cleanedRemote = _cleanPathText(remotePath)
                            if (_looksLikeDirectory(cleanedRemote))
                                isFolder = true
                            else
                                isFile = true
                        }
                    }
                }
                contextmenu.openFilePath = openTarget
                contextmenu.openFileCoordX = rcoord.x
                contextmenu.openFileCoordY = rcoord.y
                contextmenu.hasSelection = hasSelection
                contextmenu.isRemoteSession = isRemote
                contextmenu.isFile = isFile
                contextmenu.isFolder = isFolder
                contextmenu.isLink = isLink
                contextmenu.finderPath = finderPath
                if (openTarget !== "")
                    kterminal.updateHoverHotSpot(rcoord.x, rcoord.y, true, isRemote)
                contextmenu.popup();
            } else {
                var coord = correctDistortion(mouse.x, mouse.y);
                // Cmd+click opens file paths and URLs
                var modKey = Qt.MetaModifier
                if (mouse.button === Qt.LeftButton && (mouse.modifiers & modKey)) {
                    var hotType = kterminal.hotSpotTypeAt(coord.x, coord.y)
                    if (hotType > 0) {
                        if (_isRemoteSession() && hotType === 3 /* FilePath */) {
                            _openRemoteFile(coord.x, coord.y)
                        } else if (hotType !== 3 /* FilePath */ || !kterminal.resolveAndOpenFileAt(coord.x, coord.y)) {
                            // A path is opened as checked on disk first: the
                            // pattern match stops at a space
                            _linkOpensExternally = true
                            kterminal.activateHotSpotAt(coord.x, coord.y, "click-action")
                            _linkOpensExternally = false
                        }
                        return
                    }
                    // No regex hotspot — try smart resolve or remote path extraction
                    if (_isRemoteSession()) {
                        var pathText = kterminal.extractPathTextAt(coord.x, coord.y)
                        if (pathText !== "") { _openRemotePathText(pathText); return }
                    } else {
                        if (kterminal.resolveAndOpenFileAt(coord.x, coord.y))
                            return
                    }
                }
                linkClickTimer.stop()
                fileClickTimer.stop()
                _linkClickPending = mouse.button === Qt.LeftButton
                    && mouse.modifiers === Qt.NoModifier
                    && appSettings.browserOpensLinks
                    && _webLinkAt(coord)
                _fileClickPending = !_linkClickPending
                    && mouse.button === Qt.LeftButton
                    && mouse.modifiers === Qt.NoModifier
                    && appSettings.filePaneOpensFiles
                    && !_isRemoteSession()
                    && _fileAt(coord) !== null
                _linkPressAt = Qt.point(mouse.x, mouse.y)
                kterminal.simulateMousePress(coord.x, coord.y, mouse.button, mouse.buttons, mouse.modifiers)
            }
        }
        onReleased: function(mouse) {
            // Swallow the release paired with a right-click that opened the menu,
            // so no dangling right-button release reaches the TUI.
            if (mouse.button === Qt.RightButton && _rightClickMenuOpen) {
                _rightClickMenuOpen = false
                return
            }
            var coord = correctDistortion(mouse.x, mouse.y);
            kterminal.simulateMouseRelease(coord.x, coord.y, mouse.button, mouse.buttons, mouse.modifiers);
            if (_linkClickPending && mouse.button === Qt.LeftButton) {
                _linkClickPending = false
                if (_webLinkAt(coord)) {
                    linkClickTimer.at = coord
                    linkClickTimer.restart()
                }
            }
            if (_fileClickPending && mouse.button === Qt.LeftButton) {
                _fileClickPending = false
                fileClickTimer.at = coord
                fileClickTimer.restart()
            }
        }
        onPositionChanged: function(mouse) {
            var coord = correctDistortion(mouse.x, mouse.y);
            // A drag selects rather than clicks.
            if ((_linkClickPending || _fileClickPending)
                    && Math.abs(mouse.x - _linkPressAt.x) + Math.abs(mouse.y - _linkPressAt.y) > 4) {
                _linkClickPending = false
                _fileClickPending = false
            }
            // Cmd+hover highlights clickable hotspots
            var modKey = Qt.MetaModifier
            var cmdHeld = (mouse.modifiers & modKey) !== 0
            if (cmdHeld) {
                var hotType = kterminal.updateHoverHotSpot(coord.x, coord.y, true, _isRemoteSession())
                terminalMouseArea.hoverHotSpotActive = hotType > 0
            } else if (terminalMouseArea.hoverHotSpotActive) {
                kterminal.clearHoverHotSpot()
                terminalMouseArea.hoverHotSpotActive = false
            }
            // Forward mouse moves when a button is held, or when the program
            // has requested mouse tracking — the latter enables xterm any-motion
            // mode (1003). The emulation layer filters buttonless moves down to
            // the modes that actually asked for motion (1002 drag / 1003 any).
            // While a right-click menu is open, swallow the motion too so a
            // right-drag is not forwarded (would be a dangling right-button drag
            // in the TUI). Left/middle drags and buttonless 1003 look are unchanged.
            if ((mouse.buttons !== Qt.NoButton || kterminal.terminalUsesMouse) && !_rightClickMenuOpen)
                kterminal.simulateMouseMove(coord.x, coord.y, mouse.button, mouse.buttons, mouse.modifiers);
        }
        onExited: {
            if (terminalMouseArea.hoverHotSpotActive) {
                kterminal.clearHoverHotSpot()
                terminalMouseArea.hoverHotSpotActive = false
            }
        }

        function correctDistortion(x, y) {
            x = (x - margin) / width;
            y = (y - margin) / height;

            x = x * (1 + frameSize.width * 2) - frameSize.width;
            y = y * (1 + frameSize.height * 2) - frameSize.height;

            var cc = Qt.size(0.5 - x, 0.5 - y);
            var distortion = (cc.height * cc.height + cc.width * cc.width)
                    * profileSettings.screenCurvature * appSettings.screenCurvatureSize
                    * terminalWindow.normalizedWindowScale;

            return Qt.point((x - cc.width  * (1+distortion) * distortion) * (kterminal.totalWidth),
                           (y - cc.height * (1+distortion) * distortion) * (kterminal.totalHeight))
        }
    }
    /// A left-button press with Option alone on a quarter of the pane, which
    /// the pane held until it knew it was no drag of an edge (SplitPane
    /// edgeGrip), given now as the mouse area above would have
    /// had it: `kind` "press", "doubleClick", "move" or "release", at `point`
    /// in this item. A press is given as the click ends, so an Option-click
    /// moves the shell's cursor (TerminalDisplay) on the release.
    function takeHeldMouse(kind, point) {
        var coord = terminalMouseArea.correctDistortion(point.x, point.y)
        var mods = Qt.AltModifier
        if (kind === "press") {
            kterminal.forceActiveFocus()
            terminalContainer.activated()
            linkClickTimer.stop()
            fileClickTimer.stop()
            terminalMouseArea._linkClickPending = false
            terminalMouseArea._fileClickPending = false
            terminalMouseArea._linkPressAt = point
            kterminal.simulateMousePress(coord.x, coord.y, Qt.LeftButton, Qt.LeftButton, mods)
        } else if (kind === "doubleClick") {
            kterminal.simulateMouseDoubleClick(coord.x, coord.y, Qt.LeftButton, Qt.LeftButton, mods)
        } else if (kind === "move") {
            kterminal.simulateMouseMove(coord.x, coord.y, Qt.NoButton, Qt.LeftButton, mods)
        } else if (kind === "release") {
            kterminal.simulateMouseRelease(coord.x, coord.y, Qt.LeftButton, Qt.NoButton, mods)
        }
    }
    // Files and links dropped on the terminal are typed as their escaped
    // paths, rather than pasted: an AI tool reads a paste of an image's path
    // as that image, attached, and shows no path.
    // Files from a drag with no path (a picture alone, or files promised by
    // Photos or the screenshot thumbnail) are written to a temporary folder
    // first (DropHelper), and their paths typed once written.
    DropArea {
        id: fileDropArea
        anchors.fill: parent
        // The DropHelper request whose paths this pane waits for; 0 for none.
        property int _pendingFilesRequest: 0

        onDropped: function(drop) {
            var files = [], links = [];
            if (drop.hasUrls) {
                for (var i = 0; i < drop.urls.length; i++) {
                    var url = drop.urls[i].toString();
                    if (/^file:\/\//.test(url))
                        files.push(decodeURIComponent(url.replace(/^file:\/\//, "")));
                    else
                        links.push(url);
                }
            }
            // Dropped with Option held: the first file of it, not a folder,
            // opened in a file pane beside instead of its path typed. Without
            // one, the paths are typed as ever.
            if (fileIO.isOptionPressed()) {
                for (var f = 0; f < files.length; f++) {
                    if (!filePanes.isFile(files[f])) continue
                    drop.accept(Qt.CopyAction)
                    terminalContainer.fileOpenRequested(files[f], 0)
                    return
                }
            }
            if (files.length === 0) {
                var request = dropHelper.receiveDroppedFiles()
                if (request > 0) {
                    _pendingFilesRequest = request
                    drop.accept(Qt.CopyAction)
                    return
                }
            }
            var all = files.concat(links)
            if (all.length === 0)
                return
            drop.accept(Qt.CopyAction)
            typePaths(all)
        }

        // Types `paths` at the cursor, escaped for the shell, each followed
        // by a space, as Terminal does: a second drop then starts a new
        // word instead of running on from the last path.
        function typePaths(paths) {
            var escaped = []
            for (var i = 0; i < paths.length; i++)
                escaped.push(escapeShellPath(paths[i]))
            terminalContainer.typedInto = true
            terminalContainer.lastTypedMs = Date.now()
            var text = escaped.join(" ") + " "
            kterminal.followTyping(text)
            ksession.sendText(text)
        }

        // The pane a drop would go to, outlined while the drag is over it.
        Rectangle {
            anchors.fill: parent
            visible: fileDropArea.containsDrag
            color: Qt.rgba(profileSettings.fontColor.r, profileSettings.fontColor.g,
                           profileSettings.fontColor.b, 0.12)
            border.width: 2
            border.color: profileSettings.fontColor
        }

        // DropHelper's written files, typed when they are this pane's last
        // drop: an earlier drop here, or another pane's, is not waited for.
        Connections {
            target: dropHelper
            function onFilesReady(id, paths) {
                if (id !== fileDropArea._pendingFilesRequest)
                    return
                fileDropArea._pendingFilesRequest = 0
                if (paths.length > 0)
                    fileDropArea.typePaths(paths)
            }
        }

        // `path` with every character the shell would read specially escaped
        // with a backslash; control characters are dropped, as typed they are
        // keys: one ends the line and runs it, another wipes what is before it.
        function escapeShellPath(path) {
            path = path.replace(/[\x00-\x1f\x7f-\x9f]/g, '')
            return path.replace(/[ !"#$&'()*,;<>?\\[\]^`{|}~]/g, '\\$&');
        }
    }

    // Keep file path filter working directory in sync
    Connections {
        target: terminalContainer
        onCurrentDirChanged: kterminal.setFilePathWorkDir(terminalContainer.currentDir)
    }
    Connections {
        target: profileSettings
        onEditorCommandChanged: kterminal.setFilePathEditorCommand(profileSettings.editorCommand)
    }

    // --- Notes -------------------------------------------------------------
    // The daemon owns the value; these only read the cache KSession keeps in
    // sync, so the editor always opens on what the daemon last confirmed.
    signal noteStateChanged()
    signal noteRejected(int requestId, int status, bool windowScope, string currentText, string sessionId)
    signal noteAccepted(int requestId, bool windowScope, string sessionId)
    signal noteWritesAbandoned(var requestIds)
    function notesSupported() { return ksession.notesSupported }
    function noteText() { return ksession.note }
    function windowNoteText() { return ksession.windowNote }
    function noteRevision() { return ksession.noteRevision }
    function windowNoteRevision() { return ksession.windowNoteRevision }
    function hasNote() { return ksession.note !== "" }
    function hasWindowNote() { return ksession.windowNote !== "" }
    /// False while the daemon has not said what the note is: hasNote()'s false
    /// is then a guess. fetchNote() asks.
    function noteKnown() { return ksession.noteKnown }
    function windowNoteKnown() { return ksession.windowNoteKnown }
    function fetchNote(windowScope) { ksession.fetchNote(windowScope) }
    /// Returns the request id of the write, or 0 when nothing was sent.
    function writeNote(windowScope, text, expectedRevision) {
        return ksession.setNote(windowScope, text, expectedRevision)
    }
    function deleteNote(windowScope) { ksession.deleteNote(windowScope) }
    /// Non-empty while a note lineage from a previous session id is unconfirmed.
    /// Captured into the saved split tree so a storage failure plus a quit cannot
    /// orphan the note.
    ///
    /// Falls back to the value still staged HERE: if the attach failed and the
    /// daemon never became reachable, no session id ever arrived, so the source
    /// was never handed to KSession at all -- and the saved leaf would otherwise
    /// record an empty session id and no lineage, losing the note entirely.
    function pendingNoteLineage() {
        var fromSession = ksession.pendingNoteMigrationFrom()
        if (fromSession && fromSession !== "") return fromSession
        return terminalContainer._pendingNoteMigrationFrom
    }

    function getDaemonSessionId() { return ksession.sessionId }
    /// The folder the shell is in now, read from its process rather than from
    /// the poll's last value (currentDir), which can be two seconds old; that
    /// value when the process gives none.
    function liveCurrentDir() {
        var dir = ksession.currentDir
        return dir !== "" ? dir : currentDir
    }
    /// Bring aiRunning, aiSession and aiSessionChange up to date with the
    /// foreground process. Beyond reading the program's name, only an AI
    /// program costs anything.
    function refreshAiSession() {
        var group = ksession.foregroundProcessGroup()
        var program = aiSessions.programOf(group)
        var ai = AiCatalog.aiOfProcess(program)
        // Another AI tool than at the last look: that one has quit, also when it
        // did since then.
        if (ai && ai.name !== aiTool) {
            aiRunning = false
            aiTool = ai.name
        }
        aiRunning = ai !== null
        var found = ai ? aiSessions.sessionOf(group, program) : ({})
        var session = found.sessionId
                    ? { program: program, tool: ai.name, sessionId: found.sessionId,
                        folder: found.folder, resumeCommand: found.resumeCommand }
                    : null
        // Another session than aiSession, in another folder than its own:
        // asked about rather than taken.
        var moved = session !== null && !!aiSession.sessionId && !!aiSession.folder
                    && session.sessionId !== aiSession.sessionId && session.folder !== aiSession.folder
        var change = aiSessionChange
        if (change) {
            // Still the question asked while its AI runs in the group it was
            // found in, also when its session cannot be read for a moment.
            if (ai && group === change.group
                    && (!session || (moved && session.sessionId === change["new"].sessionId))) {
                if (session && !_sameAiSession(session, change["new"]))
                    aiSessionChange = { old: change.old, "new": session, group: group }
                return
            }
            // Its AI has quit, or is in another session, or back in aiSession's
            // folder: the question goes unanswered, and what was found is
            // taken as if it had never been asked.
            aiSessionChange = null
        }
        // None, or one that cannot be told yet -- Antigravity CLI names it
        // with the first message, Gemini CLI never does: aiSession stays
        // until one is found.
        if (!session) return
        if (moved) {
            if (_aiSessionChangeAnswered !== group + ":" + session.sessionId)
                aiSessionChange = { old: aiSession, "new": session, group: group }
            return
        }
        if (!_sameAiSession(session, aiSession))
            aiSession = session
    }

    function _sameAiSession(a, b) {
        return a.sessionId === b.sessionId && a.folder === b.folder
               && a.resumeCommand === b.resumeCommand
    }

    /// Answer aiSessionChange, the question about new session `sessionId`.
    /// `accept` makes that session aiSession. Otherwise its AI is asked to
    /// quit, by SIGTERM to its process group, while that group is still in
    /// the foreground here and still runs it (AiSessionLookup.quitAi), and
    /// aiSession keeps the session it had. The first answer wins: one for a
    /// question that has gone, or for another session, does nothing. Returns
    /// whether it was taken.
    function answerAiSessionChange(sessionId, accept) {
        var change = aiSessionChange
        if (!change || change["new"].sessionId !== sessionId) return false
        _aiSessionChangeAnswered = change.group + ":" + sessionId
        aiSessionChange = null
        if (accept)
            aiSession = change["new"]
        else if (ksession.foregroundProcessGroup() === change.group)
            aiSessions.quitAi(change.group, change["new"].program, sessionId)
        return true
    }

    /// Have the Mac's alert ask aiSessionChange, if there is one. It shows
    /// once aiSessionChangeShowable() is true; until then the poll, and a
    /// switch to this pane's tab, offer it again.
    function offerAiSessionChange() {
        if (aiSessionChange) appRoot.offerAiSessionChange(terminalContainer)
    }

    /// Whether aiSessionChange can be shown now: the app is in front and this
    /// pane's tab is the one its window shows.
    function aiSessionChangeShowable() {
        var id = ksession.sessionId
        return !!aiSessionChange && Qt.application.state === Qt.ApplicationActive
               && id !== "" && terminalTabs._tabIndexForSession(id) === terminalTabs.currentIndex
    }

    /// aiSession for a note window: read from the foreground process now
    /// rather than at the last poll, and a Codex session that has ended
    /// looked at again in case its first message was saved after that poll.
    function aiSessionForNote() {
        refreshAiSession()
        if (!aiRunning && aiSession.sessionId && !aiSession.resumeCommand)
            aiSession = aiSessions.recheck(aiSession)
        return aiSession
    }

    /// Keep aiSession on disk under the pane's daemon session, or, when it is
    /// {}, keep nothing there. AiSessionLookup writes only what changed.
    function _keepAiSession() {
        var id = ksession.sessionId
        if (_aiSessionEnded || id.length === 0) return   // _takeSavedAiSession() keeps it once the id comes
        // A new id for the same pane: its shell was replaced when the daemon
        // connection was lost. What was kept under the old one stays, as the
        // note it took along stays there (supersedeSession()).
        if (_aiSessionKeptUnder !== "" && _aiSessionKeptUnder !== id)
            aiSessions.supersedeSession(_aiSessionKeptUnder)
        _aiSessionKeptUnder = id
        if (aiSession.sessionId)
            aiSessions.saveSession(id, aiSession)
        else
            aiSessions.forgetSession(id)
        _keepTabAiSession()
        _publishAiSession()
    }

    /// In the tab's main pane, keep aiSession for the tab too, under the
    /// tab's id (AiSessionLookup.saveTabSession). Never cleared here: a pane
    /// with none yet, as a restored one is before it takes its own, leaves
    /// the tab's as it is. It goes when the tab, or this pane as its main one,
    /// closes for good (_forgetAiSession()).
    function _keepTabAiSession() {
        if (_aiSessionEnded || !paneMain || tabUuid === "" || !aiSession.sessionId) return
        aiSessions.saveTabSession(tabUuid, aiSession)
    }

    /// Show remote clients aiSession, and whether an AI runs here now
    /// (aiRunning), under the pane's daemon session, with since when it has
    /// been kept: SessionManagerBackend.publishPaneAiSession, which makes it
    /// resumable when it has a resume command, and sends only what changed.
    /// Nothing before the pane has a session, as nothing is kept before
    /// (_takeSavedAiSession() keeps and publishes it once it has one), nor
    /// after it has ended (_forgetAiSession() says it holds none).
    function _publishAiSession() {
        var id = ksession.sessionId
        if (_aiSessionEnded || id.length === 0) return
        sessionManager.publishPaneAiSession(id, aiSession, aiRunning, aiSessions.savedAtMs(id))
    }

    /// Show remote clients aiSessionChange, or that there is none, under the
    /// pane's daemon session: SessionManagerBackend.publishPaneAiAsk. Whether
    /// or not the Mac shows it now (aiSessionChangeShowable()): someone away
    /// from the Mac can answer it too, and the first answer wins
    /// (answerAiSessionChange()).
    function _publishAiAsk() {
        var id = ksession.sessionId
        if (id.length === 0) return
        sessionManager.publishPaneAiAsk(id, aiSessionChange)
    }

    /// Both again, as for a new daemon connection, which has heard none of it.
    function publishAiState() {
        _publishAiSession()
        _publishAiAsk()
    }

    /// The pane has a daemon session id: it started, reattached, or had its
    /// shell replaced. An AI session seen in this pane already is kept under
    /// it. Otherwise the one kept for that session before the app last quit
    /// comes back, or, when there is none, the one kept for the newest of the
    /// sessions the pane's note comes from (pendingNoteLineage()) is copied to
    /// it with the note: a restore whose session ended when the daemon did
    /// gave the pane a new one. The copy it comes from stays, as the note's
    /// does: an app that ends before its layout names the new session brings
    /// the pane back under the old one, and finds it there again. A live AI
    /// the poll finds replaces it as usual.
    function _takeSavedAiSession() {
        if (!aiSession.sessionId) {
            var from = [ksession.sessionId].concat(pendingNoteLineage().split(",").reverse())
            for (var i = 0; i < from.length; i++) {
                var saved = from[i] !== "" ? aiSessions.savedSession(from[i]) : ({})
                var ai = saved.sessionId ? AiCatalog.aiOfProcess(saved.program) : null
                if (!ai) continue
                // onAiSessionChanged keeps it under this session.
                aiSession = { program: saved.program, tool: ai.name, sessionId: saved.sessionId,
                              folder: saved.folder, resumeCommand: saved.resumeCommand }
                if (i > 0) aiSessions.supersedeSession(from[i])
                return
            }
        }
        _keepAiSession()
    }

    /// The pane's session has ended: closed with its pane or tab, or its shell
    /// exited. What was kept of its AI session goes, and in the tab's main
    /// pane what was kept for the tab: this is the one place a pane closed for
    /// good drops them, as SplitPane.deleteLeafNotes() drops its note. The
    /// pane made main after it keeps its own for the tab (_keepTabAiSession()).
    /// aiSession stays for the pane's last moments, for whatever keeps a
    /// closed pane's data, and a question about it goes unanswered.
    /// Remote clients hear at once, the first time, that the pane holds none:
    /// closeSession() comes here before its session is closed.
    function _forgetAiSession() {
        var first = !_aiSessionEnded
        _aiSessionEnded = true
        aiSessionChange = null
        if (_aiSessionKeptUnder !== "")
            aiSessions.forgetSession(_aiSessionKeptUnder)
        var id = ksession.sessionId
        if (id.length > 0 && id !== _aiSessionKeptUnder)
            aiSessions.forgetSession(id)
        if (paneMain && tabUuid !== "")
            aiSessions.forgetTabSession(tabUuid)
        if (first && id.length > 0)
            sessionManager.publishPaneAiSession(id, null, false)
    }

    /// The name of the shell at its prompt in the foreground, as
    /// AiSessionLookup.shellAtPrompt tells it now, or "" while a line typed
    /// here would reach something else.
    function shellAtPrompt() {
        return aiSessions.shellAtPrompt(ksession.foregroundProcessGroup())
    }

    /// Type `line` at the shell prompt and run it.
    function runAtPrompt(line) {
        ksession.sendText(line + "\n")
    }

    /// Give `text` to the program in front as a paste of it would, then press
    /// Return: the Dashboard's prompt box, which the person sends. As a paste,
    /// a line break in it does not send what comes before it (bracketed, while
    /// the program asks for that), and of the control characters only tabs and
    /// line breaks go, as TerminalDisplay::emitSelection lets them. Return
    /// comes a moment later, as crt-sessiond's sends press it: an AI tool that
    /// gets it with the paste takes it as part of the text.
    function sendPrompt(text) {
        text = text.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f]/g, "")
                   .replace(/\r\n/g, "\n").replace(/\n/g, "\r")
        if (text === "") return
        if (kterminal.bracketedPasteMode()) text = "\u001b[200~" + text + "\u001b[201~"
        // The Return of the one before first, should it still wait.
        if (_promptReturn.running) {
            _promptReturn.stop()
            ksession.sendText("\r")
        }
        // Not lastTypedMs: the Dashboard notes this line as sent from it.
        terminalContainer.typedInto = true
        ksession.sendText(text)
        _promptReturn.restart()
    }
    Timer {
        id: _promptReturn
        interval: 400
        onTriggered: ksession.sendText("\r")
    }

    /// When the program here last changed what the pane shows, in ms since
    /// the epoch (TerminalDisplay::lastOutputMs): read by the Dashboard and by
    /// Simulator Sharing, which takes an AI tool that drew nothing for a while
    /// as idle; also while the pane is not drawn.
    function lastOutputMs() {
        return kterminal.lastOutputMs()
    }

    /// The last `lines` rows of what the pane shows, the screen and the history
    /// above it, as plain text (KSession::getRecentPlainText): read once, when
    /// the Dashboard shows the pane's details.
    function recentText(lines) {
        return ksession.getRecentPlainText(lines)
    }

    function getDaemonCreatedAt() { return ksession.daemonCreatedAt() }
    function hasActiveProcess() { return ksession.hasActiveProcess }
    function closeSession() {
        _forgetAiSession()
        ksession.closeSession()
    }
    function captureScrollback() { return ksession.captureScrollback() }
    function captureRenderedScrollbackForPersist() { return ksession.captureRenderedScrollbackForPersist() }
    function screenLines() { return ksession.screenLines() }
    /// The screen with its faint and reverse text and the cursor
    /// (KSession::styledScreen): for reading the draft in an AI tool's prompt.
    function styledScreen() { return ksession.styledScreen() }
    /// Whether a question of the program's, a list of options to choose
    /// from, waits on the screen (KSession::questionOnScreen).
    function questionOnScreen() {
        var asked = ksession.questionOnScreen()
        questionWaiting = aiRunning && asked
        return asked
    }
    /// That question as a person is shown it to answer it
    /// (KSession::questionAsked).
    function questionAsked() {
        var question = ksession.questionAsked()
        questionWaiting = aiRunning && !!question.asked
        return question
    }
    /// Whether a question of the AI tool here waits, as the last read of the
    /// screen found: by questionOnScreen() or questionAsked(), and on the
    /// poll below while one runs, so that the window bar's count of the
    /// tools that need the person has it with no view of the pane open.
    property bool questionWaiting: false
    /// The key Up or Down sends as the program asked (KSession::arrowKey).
    function arrowKey(up) { return ksession.arrowKey(up) }
    /// Keys answering that question (KSession::sendQuestionKeys): false when
    /// not sent.
    function sendQuestionKeys(keys) {
        if (!ksession.sendQuestionKeys(keys)) return false
        terminalContainer.typedInto = true
        return true
    }
    function screenColumns() { return ksession.screenColumns() }
    // Rows put back from a saved scrollback are not the session's output,
    // which alone marks it unsaved (Session::feedRenderedScrollback marks
    // nothing): they count as unsaved until saved under its id
    // (scrollbackSaved), so that the first layout naming that id comes with
    // its file even before the shell prints anything.
    function scrollbackDirty() { return ksession.scrollbackDirty() || _restoredFrom !== "" }
    function clearScrollbackDirty() { ksession.clearScrollbackDirty() }
    /// Clear History: the lines above the screen go, with every copy a
    /// relaunch or an attach would bring back: the daemon's (which must be
    /// able to clear it, canClearHistory) and the saved files. The screen
    /// stays and the program goes on. False, changing nothing, when it cannot.
    function canClearHistory() { return ksession.canClearHistory() }
    function clearHistory() {
        if (!ksession.clearHistoryKeepingScreen()) return false
        var dir = scrollbackHelper.scrollbackDir()
        for (var path of [ksession.sessionId !== "" ? dir + "/" + ksession.sessionId + ".enc" : "", _restoredFrom])
            if (path !== "" && scrollbackHelper.fileExists(path)) scrollbackHelper.removeFile(path)
        _restoredFrom = ""
        return true
    }
    /// After a save of the session state whose layout names the pane by its
    /// session id now (TerminalTabs._saveScrollbackForPane), the scrollback
    /// saved to `dir`: once there is a file of that id, the rows put back are
    /// in it, and the one they came from can go.
    function scrollbackSaved(dir) {
        if (_restoredFrom === "" || ksession.sessionId === "") return
        var path = dir + "/" + ksession.sessionId + ".enc"
        if (path === _restoredFrom || !scrollbackHelper.fileExists(path)) return
        scrollbackHelper.removeFile(_restoredFrom)
        _restoredFrom = ""
    }
    // The attention badge of its pane, as a count: for remote clients, which are
    // told whether there is one (KSession::setAttentionFlagged), and for aiWentOn.
    // Told again as the terminal moves to another pane, which raises no badge.
    function setAttention(count) {
        if (count > _attention) aiWentOn = false
        _attention = count
        ksession.setAttentionFlagged(count > 0)
    }

    function _isRemoteSession() {
        var fg = terminalContainer.foregroundProcessName
        return fg === "ssh" || fg === "mosh" || fg === "telnet" || fg === "rlogin"
    }

    // A path as an argument: one that starts with + or - would be taken for an
    // option, and vim runs a command given as one
    function _pathArgument(path) {
        return /^[+-]/.test(path) ? "./" + path : path
    }

    // Single-quoted for a shell, except a leading ~ or ~/, which stays outside
    // the quotes so that the shell it is sent to still expands it: ~/'a b'.
    // A \ is special inside the quotes in fish, and a ! in csh, and a new
    // terminal expands the $VARIABLEs of its command before any shell reads it:
    // all three are escaped outside the quotes, as a ' is.
    function _shellQuotePath(path) {
        if (path === "~" || path === "~/")
            return path
        if (path.startsWith("~/"))
            return "~/'" + path.substring(2).replace(/['\\!$]/g, "'\\$&'") + "'"
        return "'" + _pathArgument(path).replace(/['\\!$]/g, "'\\$&'") + "'"
    }

    // ~ and ~/... as the home folder on this Mac
    function _expandHome(path) {
        if (path === "~")
            return homeDir
        if (path.startsWith("~/"))
            return homeDir + path.substring(1)
        return path
    }

    // A path on this Mac made absolute: ~ is the home folder, and a relative
    // path is in this tab's folder
    function _localAbsPath(path) {
        path = _expandHome(path)
        return path.startsWith("/") ? path : terminalContainer.currentDir + "/" + path
    }

    // A path on this Mac made absolute as _localAbsPath() does, for Show in
    // Finder; "" when nothing is there. Also "" for an empty path, which
    // _localAbsPath() would make this tab's folder, and for a relative one
    // while the tab's folder is not known, which it would put at the top of
    // the disk
    function _finderPathOf(path) {
        path = _expandHome(path)
        if (path === "" || (!path.startsWith("/") && !terminalContainer.currentDir))
            return ""
        path = _localAbsPath(path)
        return shareHelper.canShowInFinder(path) ? path : ""
    }

    function _looksLikeDirectory(path) {
        // Heuristic for paths we can't stat (remote sessions, unresolved hotspots):
        // 1. Trailing slash → always a directory
        // 2. Last component has a dot (ignoring leading dots for hidden files
        //    like .bashrc) → treat as a file
        // 3. No extension at all → treat as a directory (e.g. ~/Projects/myApp)
        if (path.endsWith("/"))
            return true
        var lastComponent = path
        var slashIdx = path.lastIndexOf("/")
        if (slashIdx >= 0)
            lastComponent = path.substring(slashIdx + 1)
        // Strip leading dots so hidden files like .bashrc aren't fooled
        var stripped = lastComponent.replace(/^\.+/, "")
        // If nothing remains after stripping dots (e.g. "." or ".."), it's a dir
        if (stripped === "")
            return true
        // If the remainder contains a dot, it has an extension → file
        return stripped.indexOf(".") < 0
    }

    function _looksLikeDomain(text) {
        // Bare domain names (e.g. fromhelloworld.com) get matched by the
        // FilePathFilter regex because they look like name.extension.
        // Detect them so we can treat them as links instead of files.
        var bare = text.split(":")[0]  // strip :line:col if present
        if (bare.indexOf("/") >= 0) return false  // has path separators → not a bare domain
        var dot = bare.lastIndexOf(".")
        if (dot < 0) return false
        var tld = bare.substring(dot + 1).toLowerCase()
        var tlds = ["com","org","net","io","dev","co","app","me","info","biz",
                     "edu","gov","mil","int","us","uk","de","fr","jp","cn",
                     "au","ca","br","in","ru","nl","se","no","fi","dk","it",
                     "es","pt","pl","cz","ch","at","be","kr","tw","hk","sg",
                     "nz","za","mx","ar","cl","xyz","ai","sh","ly","to","cc"]
        return tlds.indexOf(tld) >= 0
    }

    function _cleanPathText(text) {
        // Strip surrounding quotes
        if (text.length >= 2) {
            var first = text[0], last = text[text.length - 1]
            if ((first === "'" && last === "'") || (first === '"' && last === '"') || (first === '`' && last === '`'))
                text = text.substring(1, text.length - 1)
        }
        // Strip trailing bare punctuation (not part of :line:col)
        text = text.replace(/[:;,]+$/, "")
        return text
    }

    function _getRemoteCwd() {
        var title = ksession.title
        if (!title || title === "") return ""
        // Common formats: "user@host: ~/path", "user@host:/path", "~/path", "/path"
        var path = ""
        var colonIdx = title.indexOf(": ")
        if (colonIdx !== -1) {
            path = title.substring(colonIdx + 2).trim()
        } else {
            // Try "user@host:/path" (no space after colon)
            var atIdx = title.indexOf("@")
            if (atIdx !== -1) {
                var c = title.indexOf(":", atIdx)
                if (c !== -1)
                    path = title.substring(c + 1).trim()
            } else if (title.startsWith("/") || title.startsWith("~")) {
                path = title.trim()
            }
        }
        if (path.startsWith("/") || path.startsWith("~"))
            return path
        return ""
    }

    function _buildSshEditorCommand(path, line, cwd) {
        var info = ksession.sshConnectionInfo()
        if (!info.host || info.host === "") return null
        var editor = profileSettings.remoteEditorCommand || "vim"
        var remoteCmd = ""
        if (cwd && cwd !== "")
            remoteCmd = "cd " + _shellQuotePath(cwd) + " && "
        remoteCmd += editor + " +" + line + " " + _shellQuotePath(path)
        var args = ["-t"]
        if (info.port && info.port !== "")
            args = args.concat(["-p", info.port])
        var target = (info.user && info.user !== "") ? info.user + "@" + info.host : info.host
        args.push(target)
        args.push(remoteCmd)
        return { program: "ssh", args: args }
    }

    // The path and line of the hotspot under (x, y), null for none. The path
    // is all of "path:line:column" before the last two: a quoted name can hold
    // colons, and a part of it taken for the line would reach a shell unquoted.
    function _hotSpotFileAt(x, y) {
        var match = kterminal.hotSpotFilePathAt(x, y).match(/^(.+):(\d+):\d+$/)
        return match ? { path: match[1], line: match[2] } : null
    }

    function _getFileInfo(x, y, pathText) {
        var remote = _isRemoteSession()
        if (!remote) {
            // Checked on disk first: the pattern match below stops at a space
            var rinfo = kterminal.resolveFilePathInfoAt(x, y)
            if (rinfo.path)
                return { path: rinfo.path, line: String(rinfo.line) }
        }
        var spot = _hotSpotFileAt(x, y)
        if (spot)
            return { path: remote ? spot.path : _expandHome(spot.path), line: spot.line }
        if (pathText && pathText !== "") {
            var cleaned = _cleanPathText(pathText)
            var suffixMatch = cleaned.match(/^(.+?):(\d+)(?::(\d+))?$/)
            if (suffixMatch) return { path: remote ? suffixMatch[1] : _expandHome(suffixMatch[1]), line: suffixMatch[2] }
            return { path: remote ? cleaned : _expandHome(cleaned), line: "1" }
        }
        return null
    }

    function actionOpenFile(x, y, pathText) {
        if (_isRemoteSession()) {
            var fi = _getFileInfo(x, y, pathText)
            if (!fi) return
            var editor = profileSettings.remoteEditorCommand || "vim"
            ksession.sendText(editor + " +" + fi.line + " " + _shellQuotePath(fi.path) + "\n")
        } else {
            // The path checked on disk first: the pattern match stops at a space
            if (!kterminal.resolveAndOpenFileAt(x, y))
                kterminal.activateHotSpotAt(x, y, "click-action")
        }
    }

    // Opens a file in a new split pane. For remote sessions, opens via SSH.
    // orientation: Qt.Vertical (below) or Qt.Horizontal (right), defaults to Vertical.
    function actionOpenFileInSplit(x, y, pathText, orientation) {
        var splitDir = orientation !== undefined ? orientation : Qt.Vertical
        var fi = _getFileInfo(x, y, pathText)
        if (!fi) return
        if (_isRemoteSession()) {
            var cwd = fi.path.startsWith("/") ? "" : _getRemoteCwd()
            var cmd = _buildSshEditorCommand(fi.path, fi.line, cwd)
            if (cmd) { openInSplitRequested({ shellCommand: cmd.program, shellArgs: cmd.args, splitOrientation: splitDir }); return }
            var editor = profileSettings.remoteEditorCommand || "vim"
            ksession.sendText(editor + " +" + fi.line + " " + _shellQuotePath(fi.path) + "\n")
        } else {
            openFileInSplit(fi.path, fi.line, splitDir)
        }
    }

    // Opens the file `path` on this Mac at `line` in a new split pane, in the
    // profile's editor: Open File in New Pane, here and in the Chat View.
    function openFileInSplit(path, line, orientation) {
        var localEditor = profileSettings.remoteEditorCommand || "vim"
        openInSplitRequested({ shellCommand: localEditor, shellArgs: ["+" + line, _pathArgument(path)], splitOrientation: orientation })
    }

    function actionOpenFolder(folderPath) {
        folderPath = _cleanPathText(folderPath)
        if (_isRemoteSession()) {
            ksession.sendText("cd " + _shellQuotePath(folderPath) + "\n")
        } else {
            kterminal.openFolder(_localAbsPath(folderPath))
        }
    }

    // Opens a folder in a new split pane. For remote sessions, opens a new SSH
    // connection and sends `cd /path` after the prompt is detected.
    // orientation: Qt.Vertical (below) or Qt.Horizontal (right), defaults to Vertical.
    function actionOpenFolderInSplit(folderPath, orientation) {
        var splitDir = orientation !== undefined ? orientation : Qt.Vertical
        folderPath = _cleanPathText(folderPath)
        if (_isRemoteSession()) {
            var info = ksession.sshConnectionInfo()
            if (info.host && info.host !== "") {
                var sshArgs = ["-t"]
                if (info.port && info.port !== "")
                    sshArgs = sshArgs.concat(["-p", info.port])
                var target = (info.user && info.user !== "") ? info.user + "@" + info.host : info.host
                sshArgs.push(target)
                var cdCmd = " cd " + _shellQuotePath(folderPath) + "\n"
                openInSplitRequested({ shellCommand: "ssh", shellArgs: sshArgs, initialSendText: cdCmd, splitOrientation: splitDir })
                return
            }
            ksession.sendText("cd " + _shellQuotePath(folderPath) + "\n")
        } else {
            openInSplitRequested({ initialWorkDir: _localAbsPath(folderPath), splitOrientation: splitDir })
        }
    }

    function actionOpenLink(x, y) {
        kterminal.activateHotSpotAt(x, y, "click-action")
    }

    function _openRemotePathAndEdit(path, line) {
        if (_looksLikeDirectory(path)) {
            ksession.sendText("cd " + _shellQuotePath(path) + "\n")
            return
        }
        var cwd = path.startsWith("/") ? "" : _getRemoteCwd()
        var cmd = _buildSshEditorCommand(path, line, cwd)
        if (cmd) {
            openInSplitRequested({ shellCommand: cmd.program, shellArgs: cmd.args, splitOrientation: Qt.Vertical })
            return
        }
        var editor = profileSettings.remoteEditorCommand || "vim"
        ksession.sendText(editor + " +" + line + " " + _shellQuotePath(path) + "\n")
    }

    function _openRemoteFile(x, y) {
        var spot = _hotSpotFileAt(x, y)
        if (!spot) return
        // The hotspot regex may match a partial path (e.g. "bitsbytes.jp"
        // looks like a file extension in "/var/.../bitsbytes.jp/dev/cur/").
        // Check the broader text to detect trailing "/" that indicates a directory.
        var fullText = _cleanPathText(kterminal.extractPathTextAt(x, y))
        if (fullText !== "" && fullText.endsWith("/")) {
            ksession.sendText("cd " + _shellQuotePath(fullText) + "\n")
            return
        }
        _openRemotePathAndEdit(spot.path, spot.line)
    }

    function _openRemotePathText(pathText) {
        pathText = _cleanPathText(pathText)
        var suffixMatch = pathText.match(/^(.+?):(\d+)(?::(\d+))?$/)
        var path, line
        if (suffixMatch) {
            path = suffixMatch[1]
            line = suffixMatch[2]
        } else {
            path = pathText
            line = "1"
        }
        if (path.endsWith("/")) {
            ksession.sendText("cd " + _shellQuotePath(path) + "\n")
            return
        }
        _openRemotePathAndEdit(path, line)
    }

    ShaderEffectSource{
        id: kterminalSource
        sourceItem: kterminal
        hideSource: true
        wrapMode: ShaderEffectSource.Repeat
        visible: false
        textureSize: Qt.size(kterminal.totalWidth * scaleTexture, kterminal.totalHeight * scaleTexture)
        sourceRect: Qt.rect(-kterminal.margin, -kterminal.margin, kterminal.totalWidth, kterminal.totalHeight)
    }

    Item {
        id: burnInContainer

        property int burnInScaling: scaleTexture * appSettings.burnInQuality

        width: Math.round(profileSettings.fontManager.lowResolutionFont
               ? kterminal.totalWidth * Math.max(1, burnInScaling)
               : kterminal.totalWidth * scaleTexture * appSettings.burnInQuality)

        height: Math.round(profileSettings.fontManager.lowResolutionFont
                ? kterminal.totalHeight * Math.max(1, burnInScaling)
                : kterminal.totalHeight * scaleTexture * appSettings.burnInQuality)


        BurnInEffect {
            id: burnInEffect
        }
    }
}
