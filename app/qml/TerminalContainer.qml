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
    // Whether anything has been typed into this pane yet (PreprocessedTerminal.typedInto).
    readonly property alias typedInto: terminal.typedInto
    readonly property alias lastTypedMs: terminal.lastTypedMs
    // When its screen last changed (TerminalDisplay::lastOutputMs).
    function lastOutputMs() { return terminal.lastOutputMs() }
    function sendPrompt(text) { terminal.sendPrompt(text) }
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
    function screenColumns() { return terminal.screenColumns() }
    function scrollbackDirty() { return terminal.scrollbackDirty() }
    function clearScrollbackDirty() { terminal.clearScrollbackDirty() }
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

    // Disable terminal input while the overlay is visible (primary input blocking)
    Binding {
        target: terminal.mainTerminal
        property: "enabled"
        value: !mainShader.remoteControlOverlayVisible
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
