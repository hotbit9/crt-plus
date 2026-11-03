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
import QtQuick.Window 2.1
import QtQuick.Controls 2.3

import "menus"

ApplicationWindow {
    id: terminalWindow

    width: 1024
    height: 768

    minimumWidth: 320
    minimumHeight: 240

    visible: false

    property string defaultProfileString: ""
    property string initialWorkDir: ""
    property bool _restoreMode: false
    // True while this window's restore holds back new shells app-wide; see
    // startShellWhenAllowed() in main.qml.
    property bool _holdsShellCreation: false
    // A window closed mid-restore must not keep every other pane waiting.
    Component.onDestruction: {
        if (typeof appRoot !== "undefined" && appRoot)
            appRoot.releaseShellCreation(terminalWindow)
    }
    property bool _wasRestored: false
    property bool _pendingRestoreRefresh: false
    property bool _closeFromAction: false
    // Set for the duration of a close requested by a remote client. That client
    // confirmed with the user already; see TerminalTabs.closeTab().
    property bool _closeFromRemote: false
    property alias profileSettings: profileSettings
    readonly property int badgeCount: terminalTabs.totalBadgeCount
    readonly property int tabCount: terminalTabs.count
    readonly property int windowId: terminalTabs.windowId
    readonly property string customWindowTitle: terminalTabs.customWindowTitle

    function addTabWithWorkDir(workDir) {
        terminalTabs.addTabWithWorkDir(workDir)
    }

    /// See TerminalTabs.canReopenTab() and reopenClosedTab().
    function canReopenTab() {
        return terminalTabs.canReopenTab()
    }
    function reopenClosedTab(record, inFront) {
        return terminalTabs.reopenClosedTab(record, inFront)
    }
    function hasTab(tabId) {
        return terminalTabs.hasTab(tabId)
    }
    /// A closed window put back here (main.qml _reopenClosedWindow): see
    /// TerminalTabs.tabIdAt(), dropFreshTab() and finishReopenedWindow().
    function tabIdAt(index) {
        return terminalTabs.tabIdAt(index)
    }
    function dropFreshTab(tabId) {
        return terminalTabs.dropFreshTab(tabId)
    }
    function finishReopenedWindow(tabId, note) {
        terminalTabs.finishReopenedWindow(tabId, note)
    }
    /// The window's name, "" for none, as Rename Window sets it: for a
    /// closed window put back (main.qml _reopenClosedWindow).
    function setCustomWindowTitle(title) {
        terminalTabs.customWindowTitle = title || ""
    }

    /// Is one of this window's tabs running that daemon session?
    function hasSession(sessionId) {
        return terminalTabs.hasSession(sessionId)
    }

    /// Open a tab named `title` running `command`, and call `done(sessionId,
    /// gone, tabId)` once there is a session id. False when this window could
    /// not open one at all. `inFront`: the tab is selected and takes the
    /// keyboard, as for a tab the person asked for; without it, as an AI
    /// tool's, it opens behind (TerminalTabs.addTabForAgent).
    function openTabForAgent(workDir, command, title, done, inFront) {
        return terminalTabs.addTabForAgent(workDir, command, title, done, inFront)
    }

    /// Split the pane running `paneSessionId` for an AI tool, and call
    /// `answer(outcome, sessionId, tabId)` once (see
    /// TerminalTabs.splitPaneForAgent).
    function openPaneForAgent(paneSessionId, below, folder, command, name, answer, expectedTabId) {
        terminalTabs.splitPaneForAgent(paneSessionId, below, folder, command, name, answer, expectedTabId)
    }

    /// Split the pane running `paneSessionId` for a remote client (see
    /// TerminalTabs.splitPaneForRemote).
    function splitPaneForRemote(paneSessionId, below) {
        terminalTabs.splitPaneForRemote(paneSessionId, below)
    }

    /// A remote client's Resume of a pane's AI session, and its answer to a
    /// pane's question about a new one (see
    /// TerminalTabs.resumeAiSessionForRemote and answerAiSessionChangeForRemote).
    function resumeAiSessionForRemote(paneSessionId, where, aiId, done) {
        terminalTabs.resumeAiSessionForRemote(paneSessionId, where, aiId, done)
    }
    function answerAiSessionChangeForRemote(paneSessionId, update, aiId) {
        return terminalTabs.answerAiSessionChangeForRemote(paneSessionId, update, aiId)
    }

    /// Rearrange panes of this window's tabs for an AI tool, and return the
    /// outcome (see TerminalTabs.arrangePanesForAgent).
    function arrangePanesForAgent(op, paneSessionId, otherSessionId, expectedTabId, percent, axis) {
        return terminalTabs.arrangePanesForAgent(op, paneSessionId, otherSessionId, expectedTabId, percent, axis)
    }

    function holdsTab(tabId) {
        return terminalTabs.holdsTab(tabId)
    }

    function profileTarget(tabId, paneId, scope, paneIds) {
        return terminalTabs.profileTarget(tabId, paneId, scope, paneIds)
    }

    function setPaneLooks(panes, looks, indices) {
        terminalTabs.setPaneLooks(panes, looks, indices)
    }

    function profileHolders() {
        return terminalTabs.profileHolders()
    }

    function remapProfileIndices(removed) {
        terminalTabs.remapProfileIndices(removed)
    }

    /// The id of this window's tab one of whose panes runs `sessionId`, or
    /// null when none does.
    function tabIdOfSession(sessionId) {
        return terminalTabs.tabIdOfSession(sessionId)
    }

    function detachPaneBySessionId(sessionId) {
        terminalTabs.detachPaneToNewTab(sessionId)
    }

    function closePaneBySessionId(sessionId, fromDevice) {
        terminalTabs.closePaneBySessionId(sessionId, fromDevice)
    }

    function closeTabBySessionId(sessionId) {
        terminalTabs.closeTabBySessionId(sessionId)
    }

    function closeTab(tabIndex, fromRemote) {
        terminalTabs.closeTab(tabIndex, fromRemote)
    }

    /// Close without prompting: the remote client that asked has confirmed.
    function closeFromRemote() {
        _closeFromRemote = true
        terminalWindow.close()
        _closeFromRemote = false
    }

    function replaceFirstTab(workDir) {
        terminalTabs.replaceFirstTab(workDir)
    }

    function splitFocusedPane(orientation) {
        _splitGuarded(orientation)
    }

    function renameWindow() {
        terminalTabs.openRenameWindowDialog()
    }

    function resetWindowTitle() {
        terminalTabs.resetWindowTitle()
    }

    function destroyAllSessions() {
        terminalTabs.destroyAllSessions()
    }

    /// See TerminalTabs.notesSettled(). False while this window is still being
    /// rebuilt, which _restoreMode covers before the tabs even exist.
    function notesSettled() {
        if (_restoreMode) return false
        return terminalTabs.notesSettled()
    }

    function saveAllScrollback(dir) {
        terminalTabs.saveAllScrollback(dir)
    }

    function isWorthSaving() {
        if (_wasRestored) return true
        return terminalTabs.isWorthSaving()
    }

    function captureWindowState() {
        var state = terminalTabs.captureState()
        state.geometry = {"x": x, "y": y, "width": width, "height": height}
        state.fullscreen = fullscreen
        state.defaultProfileString = defaultProfileString
        return state
    }

    function restoreTabs(tabs, activeTabIndex, windowTitle, windowUuid, founder) {
        terminalTabs.restoreTabs(tabs, activeTabIndex, windowTitle, windowUuid, founder)
    }

    function refreshAllAutoAnswer() {
        terminalTabs.refreshAllAutoAnswer()
    }

    function refreshAllAutoAnswerPhrases() {
        terminalTabs.refreshAllAutoAnswerPhrases()
    }

    function focusActivePaneLater() {
        _focusActivePaneTimer.restart()
    }

    function _focusActivePaneNow() {
        var root = terminalTabs.currentRootSplitPane()
        if (!root) return
        var leaf = root.focusedLeaf()
        if (!leaf) return

        if (leaf.terminal)
            leaf.terminal.activate()

        if (_pendingRestoreRefresh && leaf.terminal) {
            _pendingRestoreRefresh = false
            Qt.callLater(function() {
                if (leaf.terminal)
                    leaf.terminal.refreshDisplay()
            })
        }
    }

    ProfileSettings {
        id: profileSettings
    }

    property bool fullscreen: false
    onFullscreenChanged: visibility = (fullscreen ? Window.FullScreen : Window.Windowed)

    menuBar: WindowMenu { }

    // Guard against Qt6 shortcut bug: Meta+Shift+D triggers both Meta+Shift+D
    // and Meta+D, causing double splits from a single keypress.
    property real _lastSplitTime: 0
    function _splitGuarded(orientation) {
        var now = Date.now()
        if (now - _lastSplitTime < 300) return
        _lastSplitTime = now
        var root = terminalTabs.currentRootSplitPane()
        if (root) {
            var leaf = root.focusedLeaf()
            if (leaf) {
                leaf.split(orientation)
                terminalTabs.broadcastAllTabMetadata()
            }
        }
    }

    property real normalizedWindowScale: 1024 / ((0.5 * width + 0.5 * height))

    color: "black"

    title: (badgeCount > 0 ? "\u25CF " : "") + terminalTabs.currentTitle + (terminalTabs.currentRemoteControlled && terminalTabs.count === 1 ? " — Shared \u26AF" : "")

    onActiveChanged: {
        if (!terminalTabs._initialized) return
        if (active) {
            appRoot.activeTerminalWindow = terminalWindow
            terminalTabs.loadTabProfile(terminalTabs.currentIndex)
            focusActivePaneLater()
            // Clear badge on the focused pane when window becomes active
            var root = terminalTabs.currentRootSplitPane()
            if (root) {
                var leaf = root.focusedLeaf()
                if (leaf) {
                    leaf._aaCancelIdleBadge()
                    if (leaf.paneBadgeCount > 0) {
                        leaf.paneBadgeCount = 0
                        root.badgeCountChanged()
                    }
                }
            }
        } else {
            terminalTabs.saveCurrentTabProfile(terminalTabs.currentIndex)
        }
    }

    Timer {
        id: _focusActivePaneTimer
        interval: 0
        repeat: false
        onTriggered: {
            if (!terminalWindow.active || !terminalTabs._initialized) return
            terminalWindow._focusActivePaneNow()
        }
    }

    Timer {
        id: _appSettingsSyncTimer
        interval: 0
        onTriggered: {
            if (appRoot.activeTerminalWindow === terminalWindow && !profileSettings._syncing) {
                profileSettings.syncFromAppSettings()
            }
        }
    }

    Component.onCompleted: {
        terminalTabs.windowId = appRoot._nextWindowId++
        var scheduleSync = function() { _appSettingsSyncTimer.restart() }
        var props = [
            "_backgroundColor", "_fontColor", "_frameColor", "flickering",
            "terminalColorScheme", "preserveAnsiColors",
            "horizontalSync", "staticNoise", "chromaColor", "saturationColor",
            "screenCurvature", "glowingLine", "burnIn", "bloom", "jitter",
            "rgbShift", "brightness", "contrast", "highImpedance", "ambientLight",
            "windowOpacity", "_margin", "_frameSize", "_frameTopBottom", "_screenRadius",
            "_frameShininess", "solidFrameColor", "flatFrame", "paneHeaderTitleColor", "paneHeaderTitleSpace",
            "blinkingCursor", "cursorShape", "cursorCharacter", "rasterization", "fontSource",
            "fontName", "fontWidth", "lineSpacing",
            "fontScaling", "useCustomCommand", "customCommand",
            "editorCommand", "remoteEditorCommand", "promptCharacters",
            "currentProfileIndex"
        ]
        for (var i = 0; i < props.length; i++) {
            var sig = appSettings[props[i] + "Changed"]
            if (sig) sig.connect(scheduleSync)
        }
        appSettings.profileChanged.connect(scheduleSync)

        // Font properties are aliases to C++ FontManager — bracket notation
        // doesn't find their changed signals, so connect directly.
        appSettings.fontManager.rasterizationChanged.connect(scheduleSync)
        appSettings.fontManager.fontSourceChanged.connect(scheduleSync)
        appSettings.fontManager.fontNameChanged.connect(scheduleSync)
        appSettings.fontManager.fontWidthChanged.connect(scheduleSync)
        appSettings.fontManager.lineSpacingChanged.connect(scheduleSync)
        appSettings.fontManager.fontScalingChanged.connect(scheduleSync)
    }

    Action {
        id: fullscreenAction
        text: qsTr("Fullscreen")
        enabled: false
        shortcut: StandardKey.FullScreen
        onTriggered: fullscreen = !fullscreen
        checkable: true
        checked: fullscreen
    }
    Action {
        id: minimizeAction
        text: qsTr("Minimize")
        shortcut: "Meta+M"
        onTriggered: terminalWindow.showMinimized()
    }
    Action {
        id: newWindowAction
        text: qsTr("New Window")
        shortcut: "Meta+N"
        onTriggered: appRoot.createWindow()
    }
    Action {
        id: closeWindowAction
        text: qsTr("Close")
        shortcut: StandardKey.Close
        onTriggered: { _closeFromAction = true; terminalWindow.close() }
    }
    Action {
        id: showsettingsAction
        text: qsTr("Settings")
        shortcut: "Meta+,"
        onTriggered: {
            appRoot.settingsOwnerWindow = terminalWindow
            settingsWindow.show()
            settingsWindow.requestActivate()
            settingsWindow.raise()
        }
    }
    Action {
        id: copyAction
        text: qsTr("Copy")
        shortcut: StandardKey.Copy
    }
    Action {
        id: pasteAction
        text: qsTr("Paste")
        shortcut: StandardKey.Paste
    }
    Action {
        id: zoomIn
        text: qsTr("Zoom In")
        shortcut: StandardKey.ZoomIn
        onTriggered: appSettings.incrementScaling()
    }
    Action {
        id: zoomOut
        text: qsTr("Zoom Out")
        shortcut: StandardKey.ZoomOut
        onTriggered: appSettings.decrementScaling()
    }
    Action {
        id: showAboutAction
        text: qsTr("About")
        onTriggered: {
            appRoot.aboutOwnerWindow = terminalWindow
            aboutDialog.show()
            aboutDialog.requestActivate()
            aboutDialog.raise()
        }
    }
    Action {
        id: newTabAction
        text: qsTr("New Tab")
        shortcut: StandardKey.AddTab
        onTriggered: terminalTabs.addTab()
    }
    Action {
        id: reopenClosedTabAction
        text: qsTr("Reopen Closed Tab")
        shortcut: "Meta+Shift+T"
        enabled: appRoot._closedTabs.length > 0
        onTriggered: appRoot.reopenClosedTab()
    }
    // The rename and note actions open a modal window, whose nested event loop
    // would keep a right-click menu open behind it: they open once it has closed.
    Action {
        id: renameTabAction
        text: qsTr("Rename Tab…")
        shortcut: "Meta+R"
        onTriggered: { var i = terminalTabs.currentIndex; Qt.callLater(function() { terminalTabs.openRenameDialog(i) }) }
    }
    Action {
        id: renameWindowAction
        text: qsTr("Rename Window…")
        shortcut: "Meta+Shift+R"
        onTriggered: Qt.callLater(function() { terminalTabs.openRenameWindowDialog() })
    }
    Action {
        id: tabNoteAction
        text: qsTr("Tab Note…")
        shortcut: "Meta+Shift+N"
        onTriggered: { var i = terminalTabs.currentIndex; Qt.callLater(function() { terminalTabs.openNoteDialog(i, false) }) }
    }
    Action {
        id: windowNoteAction
        text: qsTr("Window Note…")
        onTriggered: { var i = terminalTabs.currentIndex; Qt.callLater(function() { terminalTabs.openNoteDialog(i, true) }) }
    }
    Action {
        id: splitHorizontalAction
        text: qsTr("Split Right")
        shortcut: "Meta+D"
        onTriggered: _splitGuarded(Qt.Horizontal)
    }
    Action {
        id: splitVerticalAction
        text: qsTr("Split Down")
        shortcut: "Meta+Shift+D"
        onTriggered: _splitGuarded(Qt.Vertical)
    }
    // The focused pane and its sibling trade places; its parent split turns.
    // _menuPane and _menuPaneInSplit are declared with the name items below.
    Action {
        id: swapPanesAction
        text: qsTr("Swap Panes")
        shortcut: "Meta+Alt+S"
        enabled: _menuPaneInSplit
        onTriggered: terminalTabs.swapFocusedPane()
    }
    Action {
        id: rotateSplitAction
        text: qsTr("Rotate Split")
        shortcut: "Meta+Alt+O"
        enabled: _menuPaneInSplit
        onTriggered: terminalTabs.rotateFocusedSplit()
    }
    Action {
        id: nextPaneAction
        text: qsTr("Next Pane")
        shortcut: "Meta+]"
        onTriggered: {
            var root = terminalTabs.currentRootSplitPane()
            if (root) root.focusNext()
        }
    }
    Action {
        id: previousPaneAction
        text: qsTr("Previous Pane")
        shortcut: "Meta+["
        onTriggered: {
            var root = terminalTabs.currentRootSplitPane()
            if (root) root.focusPrevious()
        }
    }
    Action {
        id: closePaneAction
        text: qsTr("Close Pane")
        shortcut: "Meta+Shift+W"
        onTriggered: {
            var root = terminalTabs.currentRootSplitPane()
            if (root) root.closeFocusedPane()
        }
    }
    // The pane the Pane menu's name and note items act on: the current tab's
    // focused pane. Those items are for the panes of a split tab; a tab that
    // was never split has only its tab name and tab note.
    readonly property var _menuPane: terminalTabs.paneMenuLeaf(terminalTabs.currentIndex)
    readonly property bool _menuPaneInSplit: !!(_menuPane && _menuPane.parentSplitPane)
    Action {
        id: dimPanesAction
        text: qsTr("Dim Unfocused Panes…")
        enabled: _menuPaneInSplit
        onTriggered: terminalTabs.openPaneDimPopup(terminalTabs.currentIndex)
    }
    // The focused pane's header: hidden, it shows while the pointer is over
    // the pane.
    Action {
        id: paneHeaderAction
        text: qsTr("Show Pane Header")
        shortcut: "Meta+Alt+T"
        checkable: true
        checked: _menuPaneInSplit && _menuPane.paneHeaderShown
        enabled: _menuPaneInSplit
        // Triggering a checkable action flips `checked` first, which replaces
        // the binding: take the new value, then bind it again so it follows
        // the focused pane.
        onTriggered: {
            _menuPane.paneHeaderShown = checked
            checked = Qt.binding(function() { return _menuPaneInSplit && _menuPane.paneHeaderShown })
        }
    }
    Action {
        id: renamePaneAction
        text: qsTr("Rename Pane…")
        shortcut: "Meta+Alt+R"
        enabled: _menuPaneInSplit
        onTriggered: Qt.callLater(function() { terminalTabs.openRenamePaneDialog() })
    }
    Action {
        id: resetPaneNameAction
        text: qsTr("Reset Pane Name")
        enabled: _menuPaneInSplit && _menuPane.paneName !== ""
        onTriggered: terminalTabs.resetPaneName()
    }
    Action {
        id: paneNoteAction
        text: qsTr("Pane Note…")
        shortcut: "Meta+Alt+N"
        // Also on a tab's only pane while it still holds the note it kept from
        // a split, so that note can be read or cleared. Only a daemon that
        // keeps tab notes has pane notes.
        enabled: sessionManager.panesSupported
                 && (_menuPaneInSplit
                     || !!(_menuPane && _menuPane.terminal && _menuPane.terminal.hasNote()))
        onTriggered: Qt.callLater(function() { terminalTabs.openPaneNoteDialog() })
    }
    Action {
        id: detachPaneAction
        text: qsTr("Detach Pane to New Tab")
        // Meaningless on a single-pane tab -- that pane already IS the tab.
        enabled: {
            var root = terminalTabs.currentRootSplitPane()
            return root ? root.allLeaves().length > 1 : false
        }
        onTriggered: {
            var root = terminalTabs.currentRootSplitPane()
            if (!root) return
            var leaf = root.focusedLeaf()
            if (leaf && leaf.terminal)
                terminalTabs.detachPaneToNewTab(leaf.terminal.sessionId)
        }
    }
    Action {
        id: nextTabAction
        text: qsTr("Next Tab")
        shortcut: "Meta+Shift+]"
        onTriggered: {
            var c = terminalTabs.count
            if (c > 1)
                terminalTabs.currentIndex = (terminalTabs.currentIndex + 1) % c
        }
    }
    Action {
        id: previousTabAction
        text: qsTr("Previous Tab")
        shortcut: "Meta+Shift+["
        onTriggered: {
            var c = terminalTabs.count
            if (c > 1)
                terminalTabs.currentIndex = (terminalTabs.currentIndex - 1 + c) % c
        }
    }
    Action {
        id: nextWindowAction
        text: qsTr("Next Window")
        shortcut: "Meta+`"
        onTriggered: {
            var wins = appRoot.windows
            if (wins.length < 2) return
            var idx = wins.indexOf(terminalWindow)
            var next = wins[(idx + 1) % wins.length]
            next.show()
            next.raise()
            next.requestActivate()
        }
    }
    TerminalTabs {
        id: terminalTabs
        width: parent.width
        height: (parent.height + Math.abs(y))
        defaultProfileString: terminalWindow.defaultProfileString
    }
    // Dim terminal when window loses focus (lighter than split pane dimming).
    // enabled:false ensures clicks pass through to activate AND reach the terminal.
    Rectangle {
        anchors.fill: terminalTabs
        color: "black"
        opacity: 0.35
        z: 100
        visible: !terminalWindow.active
                 && !(settingsWindow.active && appRoot.settingsOwnerWindow === terminalWindow)
                 && !(aboutDialog.active && appRoot.aboutOwnerWindow === terminalWindow)
        enabled: false
    }
    // Settings > AI was changed from a paired device: a switch, a question an AI
    // tool may answer, or a trigger phrase's default. Said in every window until
    // the person closes it, laid over the top rows of the terminal so that the
    // terminal keeps its size.
    Rectangle {
        visible: appSettings.remoteAIChange !== null
        z: 50
        anchors.horizontalCenter: parent.horizontalCenter
        y: terminalTabs.y + terminalTabs.tabRowHeight + 8
        width: remoteChangeRow.width + 24
        height: remoteChangeRow.height + 16
        radius: 6
        color: palette.window
        border.color: palette.mid
        border.width: 1

        Row {
            id: remoteChangeRow
            anchors.centerIn: parent
            spacing: 10

            Label {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, terminalWindow.width - 88
                                - remoteChangeSettingsButton.width - remoteChangeCloseButton.width)
                wrapMode: Text.WordWrap
                // The device names itself, and the questions and phrases are the
                // person's own: all are shown as typed, never as markup.
                textFormat: Text.PlainText
                // `sentence` with %1, %2... replaced by `values` in one pass, so a
                // "%1" inside a value stays text: chained .arg() calls would read
                // each value again for the markers still to fill.
                function fill(sentence, values) {
                    return sentence.replace(/%([1-9])/g, function(marker, digit) {
                        var i = Number(digit) - 1
                        return i < values.length ? values[i] : marker
                    })
                }
                text: {
                    var change = appSettings.remoteAIChange
                    if (!change) return ""
                    var who = change.device !== "" ? change.device : qsTr("A paired device")
                    var line
                    if (change.kind === "rule") {
                        line = fill(change.on ? qsTr("%3 ticked “%1” with the answer “%2” in Settings > AI.")
                                              : qsTr("%3 unticked “%1” with the answer “%2” in Settings > AI."),
                                    [change.question, change.answer, who])
                    } else if (change.kind === "phrase") {
                        line = fill(change.on ? qsTr("%2 turned on the trigger phrase “%1” in Settings > AI.")
                                              : qsTr("%2 turned off the trigger phrase “%1” in Settings > AI."),
                                    [change.phrase, who])
                    } else {
                        line = fill(change.on ? qsTr("%2 turned on “%1” in Settings > AI.")
                                              : qsTr("%2 turned off “%1” in Settings > AI."),
                                    [appSettings.aiSwitchLabel(change.setting), who])
                    }
                    if (appSettings.remoteAIChangeCount > 1)
                        line += " " + qsTr("(%1 changes)").arg(appSettings.remoteAIChangeCount)
                    return line
                }
            }
            // Neither button takes the keyboard: typing stays with the terminal.
            Button {
                id: remoteChangeSettingsButton
                anchors.verticalCenter: parent.verticalCenter
                focusPolicy: Qt.NoFocus
                text: qsTr("Open Settings")
                onClicked: {
                    appSettings.remoteAIChange = null
                    appSettings.remoteAIChangeCount = 0
                    appRoot.settingsOwnerWindow = terminalWindow
                    settingsWindow.currentTab = settingsWindow.aiTab
                    settingsWindow.show()
                    settingsWindow.requestActivate()
                    settingsWindow.raise()
                }
            }
            Button {
                id: remoteChangeCloseButton
                anchors.verticalCenter: parent.verticalCenter
                focusPolicy: Qt.NoFocus
                text: qsTr("Close")
                onClicked: {
                    appSettings.remoteAIChange = null
                    appSettings.remoteAIChangeCount = 0
                }
            }
        }
    }
    Loader {
        anchors.centerIn: parent
        active: appSettings.showTerminalSize
        sourceComponent: SizeOverlay {
            z: 3
            terminalSize: terminalTabs.terminalSize
        }
    }
    onClosing: function(close) {
        // App quitting (Cmd+Q / dock quit): accept close so Qt's
        // tryCloseAllWindows() succeeds. markQuitting() already saved state.
        if (appRoot._isQuitting) {
            close.accepted = true
            profileSettings.syncToAppSettings()
            appRoot.closeWindow(terminalWindow)
            return
        }
        close.accepted = false
        // Cmd+W (action-triggered): close focused pane if split, else close window
        if (_closeFromAction) {
            _closeFromAction = false
            var root = terminalTabs.currentRootSplitPane()
            if (root && root.hasMultipleLeaves()) {
                root.closeFocusedPane()
                return
            }
        }
        // Only when the sessions are actually going away. A quit, and the last
        // window, both keep them for the next launch -- deleting notes there
        // would throw away something the user is about to get back.
        if (appRoot.windowCloseDestroysSessions(terminalWindow)) {
            var remote = _closeFromRemote
            _closeFromRemote = false
            // A note not known yet, a tab's, a pane's or the window's, is asked
            // for first; the close starts again once it is known
            // (TerminalTabs._retryNoteWaits).
            if (!remote && terminalTabs.waitForWindowNotes())
                return
            if (!remote && !terminalTabs.confirmWindowNoteLoss())
                return
            // Re-checked AFTER the prompt, which runs a nested event loop:
            // another window can close while it is open, making THIS the last
            // one -- whose sessions are preserved, so its notes must not be
            // deleted. Asking and deleting are deliberately separate steps.
            // Kept for Reopen Closed Tab only then, and before its notes go:
            // a window that keeps its sessions comes back at the next launch.
            if (appRoot.windowCloseDestroysSessions(terminalWindow)) {
                terminalTabs.rememberClosedWindow()
                terminalTabs.deleteWindowNotes()
            }
        }

        profileSettings.syncToAppSettings()
        appRoot.closeWindow(terminalWindow)
    }
}
