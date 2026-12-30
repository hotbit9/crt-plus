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
// Shortcut arrived in QtQuick 2.5, after the 2.2 imported above; Qt 6 refuses
// it under 2.2 ("Shortcut is not a type"), so it comes in by its own name.
import QtQuick as QQ
import QtQuick.Controls 2.3

import "menus"
import "Orchestrator.js" as Orchestrator
import "utils.js" as Utils

ApplicationWindow {
    id: terminalWindow

    // The content runs under the title bar, which draws only the traffic
    // lights: TitleBar draws the rest. The window's height counts the title
    // bar, so the terminal keeps the 768 it had below it.
    flags: Qt.Window | Qt.ExpandedClientAreaHint | Qt.NoTitleBarBackgroundHint

    width: 1024
    height: 768 + windowChrome.titleBarHeight()

    minimumWidth: 320
    minimumHeight: 240

    visible: false

    // The title bar's height, 0 in full screen: ApplicationWindow moves its
    // contentItem down by the window's safe area, which is the title bar.
    readonly property real titleBarHeight: contentItem.y

    property string defaultProfileString: ""
    property string initialWorkDir: ""
    // The window a launch opened for the -e command and the --workdir folder
    // it was given (main.qml _openCommandLineWindow): its new panes run that
    // command, in that folder, unless they attach a saved session. No other
    // window's do (PreprocessedTerminal startSession).
    property bool commandLineWindow: false
    property bool _restoreMode: false
    // True while this window's restore holds back new shells app-wide; see
    // startShellWhenAllowed() in main.qml.
    property bool _holdsShellCreation: false
    // The saved state a launch restore builds this window from, saved in its
    // place until the restore is done (main.qml captureAllState).
    property var _restoringFrom: null
    // A window closed mid-restore must not keep every other pane waiting.
    Component.onDestruction: {
        if (typeof appRoot !== "undefined" && appRoot)
            appRoot.releaseShellCreation(terminalWindow)
    }
    // Made for a tab of another window (main.qml moveTab) or for the help
    // (openHelp): it opens with none.
    property bool awaitsTab: false
    property bool _wasRestored: false
    property bool _pendingRestoreRefresh: false
    property bool _closeFromAction: false
    // Set for the duration of a close requested by a remote client. That client
    // confirmed with the user already; see TerminalTabs.closeTab().
    property bool _closeFromRemote: false
    property alias profileSettings: profileSettings
    // The actions that the panes' files use: TabPane finds them here.
    readonly property var paneActions: ({
        actualPageSizeAction: actualPageSizeAction, closePaneAction: closePaneAction,
        closeWindowAction: closeWindowAction, copyAction: copyAction,
        detachPaneAction: detachPaneAction, dimPanesAction: dimPanesAction,
        expandPaneDownAction: expandPaneDownAction, expandPaneLeftAction: expandPaneLeftAction,
        expandPaneRightAction: expandPaneRightAction,
        expandPaneTallAction: expandPaneTallAction, expandPaneUpAction: expandPaneUpAction,
        expandPaneWholeAction: expandPaneWholeAction,
        expandPaneWideAction: expandPaneWideAction, movePaneAction: movePaneAction,
        newFilePaneAction: newFilePaneAction, newTabAction: newTabAction,
        newWindowAction: newWindowAction, nextPaneAction: nextPaneAction,
        openFilePaneAction: openFilePaneAction, orchestratorAction: orchestratorAction,
        paneHeaderAction: paneHeaderAction,
        paneNoteAction: paneNoteAction, pasteAction: pasteAction,
        previousPaneAction: previousPaneAction, renamePaneAction: renamePaneAction,
        repliesOnlyAction: repliesOnlyAction, readRepliesAloudAction: readRepliesAloudAction,
        repliesLookActions: [repliesLookOwnAction, repliesLookColorsAction, repliesLookFontAction],
        repliesEffectsAction: repliesEffectsAction,
        renameTabAction: renameTabAction, renameWindowAction: renameWindowAction,
        reopenClosedTabAction: reopenClosedTabAction, resetFrameAction: resetFrameAction,
        resetPaneNameAction: resetPaneNameAction, rotateSplitAction: rotateSplitAction,
        showAboutAction: showAboutAction, showsettingsAction: showsettingsAction,
        splitAndroidDownAction: splitAndroidDownAction,
        splitAndroidRightAction: splitAndroidRightAction,
        splitBrowserDownAction: splitBrowserDownAction,
        splitBrowserRightAction: splitBrowserRightAction,
        splitHorizontalAction: splitHorizontalAction,
        splitSimulatorDownAction: splitSimulatorDownAction,
        splitSimulatorRightAction: splitSimulatorRightAction,
        splitVerticalAction: splitVerticalAction, swapPanesAction: swapPanesAction,
        tabNoteAction: tabNoteAction, windowNoteAction: windowNoteAction, zoomIn: zoomIn,
        zoomOut: zoomOut
    })
    readonly property int badgeCount: terminalTabs.totalBadgeCount
    readonly property int agentsWaiting: terminalTabs.agentsWaiting
    readonly property int tabCount: terminalTabs.count
    readonly property int windowId: terminalTabs.windowId
    readonly property string customWindowTitle: terminalTabs.customWindowTitle

    function addTabWithWorkDir(workDir) {
        terminalTabs.addTabWithWorkDir(workDir)
    }

    /// See TerminalTabs.giveProfile().
    function giveProfile(leaf, index, text) {
        return terminalTabs.giveProfile(leaf, index, text)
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

    /// A tab on its way to another window, and one come from another
    /// (main.qml moveTab): see TerminalTabs.giveTab().
    function canGiveTab(index) {
        return terminalTabs.canGiveTab(index)
    }
    function giveTab(index) {
        return terminalTabs.giveTab(index)
    }
    function tabGiven(given) {
        terminalTabs.tabGiven(given)
    }
    function waitForAppend(act) {
        return terminalTabs.waitForAppend(act)
    }
    function canTakeTab() {
        return terminalTabs._canRearrange()
    }
    function takeTab(given, at, select) {
        return terminalTabs.takeTab(given, at, select)
    }
    function confirmEmptied(ask) {
        return terminalTabs.confirmEmptied(ask)
    }
    function deleteOwnNote() {
        terminalTabs.deleteOwnNote()
    }
    function rowForTabUuid(tabId) {
        return terminalTabs.rowForTabUuid(tabId)
    }
    function isTabShown(index) {
        return terminalTabs.currentIndex === index
    }
    /// The place among this window's tabs for one carried over it (TabCarry),
    /// the pointer at `at` on the screen: over the tab strip, the tab sidebar
    /// or, with one tab and so no strip, the title bar. Elsewhere -1.
    function tabSlotAt(at) {
        if (tabCount === 1 && titleBar.contains(titleBar.mapFromGlobal(at.x, at.y)))
            return at.x < x + width / 2 ? 0 : 1
        return terminalTabs.slotAt(at)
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
    function openPaneForAgent(paneSessionId, place, folder, command, name, answer, expectedTabId, tool) {
        terminalTabs.splitPaneForAgent(paneSessionId, place, folder, command, name, answer, expectedTabId, tool)
    }

    /// Split the pane running `paneSessionId` with a browser pane for an AI
    /// tool, and call `done(outcome, page, tabId)` once (see
    /// TerminalTabs.splitBrowserForAgent).
    function openBrowserForAgent(paneSessionId, place, url, openedBy, openedOrder, done) {
        terminalTabs.splitBrowserForAgent(paneSessionId, place, url, openedBy, openedOrder, done)
    }

    /// Split the pane running `paneSessionId` with a simulator pane for an AI
    /// tool, and call `done(outcome, simulator, tabId)` once (see
    /// TerminalTabs.splitSimulatorForAgent).
    function openSimulatorForAgent(paneSessionId, place, udid, openedBy, openedOrder, done) {
        terminalTabs.splitSimulatorForAgent(paneSessionId, place, udid, openedBy, openedOrder, done)
    }

    /// Split the pane running `paneSessionId` with an Android pane for an AI
    /// tool, and call `done(outcome, android, tabId)` once (see
    /// TerminalTabs.splitAndroidForAgent).
    function openAndroidForAgent(paneSessionId, place, avd, openedBy, openedOrder, done) {
        terminalTabs.splitAndroidForAgent(paneSessionId, place, avd, openedBy, openedOrder, done)
    }

    /// Open a link for the pane running `paneSessionId` as a click in its
    /// terminal would, unless `deadline` has passed by then, and call
    /// `done(outcome)` once (see TerminalTabs.openLinkForAgent).
    function openLinkForAgent(paneSessionId, url, deadline, done) {
        terminalTabs.openLinkForAgent(paneSessionId, url, deadline, done)
    }

    /// This window's browser panes (see TerminalTabs.browserPanes).
    function browserPanes() {
        return terminalTabs.browserPanes()
    }

    /// This window's simulator panes (see TerminalTabs.simulatorPanes).
    function simulatorPanes() {
        return terminalTabs.simulatorPanes()
    }

    /// This window's Android panes (TerminalTabs.androidPanes).
    function androidPanes() {
        return terminalTabs.androidPanes()
    }

    /// This window's simulator and Android panes, with the ids of their tabs
    /// (see TerminalTabs.simulatorPanesWithTabs).
    function simulatorPanesWithTabs() {
        return terminalTabs.simulatorPanesWithTabs()
    }

    /// Close the simulator or Android pane `simulator` for an AI tool, and
    /// call `done(outcome)` once (see TerminalTabs.closeSimulatorForAgent).
    function closeSimulatorForAgent(simulator, done) {
        terminalTabs.closeSimulatorForAgent(simulator, done)
    }

    /// Split the pane running `paneSessionId` with a file pane for an AI
    /// tool, and call `done(outcome, fileView, tabId)` once (see
    /// TerminalTabs.splitFileForAgent).
    function openFileForAgent(paneSessionId, place, path, line, openedBy, openedOrder, done) {
        terminalTabs.splitFileForAgent(paneSessionId, place, path, line, openedBy, openedOrder, done)
    }

    /// A tab of its own with a file pane for an AI tool, and `done(outcome,
    /// fileView, tabId)` once (see TerminalTabs.openFileTabForAgent).
    function openFileTabForAgent(path, line, openedBy, openedOrder, done) {
        terminalTabs.openFileTabForAgent(path, line, openedBy, openedOrder, done)
    }

    /// The file panes of this window's tabs, with their tabs' ids (see
    /// TerminalTabs.filePanesWithTabs).
    function filePanesWithTabs() {
        return terminalTabs.filePanesWithTabs()
    }

    /// Close the file pane `file` for an AI tool, and call `done(outcome)`
    /// once (see TerminalTabs.closeFileForAgent).
    function closeFileForAgent(file, discard, done) {
        terminalTabs.closeFileForAgent(file, discard, done)
    }

    /// This window's tabs of browser, simulator, Android or file panes alone,
    /// or every tab (see TerminalTabs.paneTabsForAgent).
    function paneTabsForAgent(all) {
        return terminalTabs.paneTabsForAgent(all)
    }

    /// Close such a tab for an AI tool, and call `done(outcome)` once (see
    /// TerminalTabs.closePaneTabForAgent).
    function closePaneTabForAgent(tabId, items, done) {
        terminalTabs.closePaneTabForAgent(tabId, items, done)
    }

    /// Close the browser pane showing `page` for an AI tool, and call
    /// `done(outcome)` once (see TerminalTabs.closeBrowserForAgent).
    function closeBrowserForAgent(page, done) {
        terminalTabs.closeBrowserForAgent(page, done)
    }

    /// The tab and program of the pane running `sessionId`, or null (see
    /// TerminalTabs.askerOfSession).
    function askerOfSession(sessionId) {
        return terminalTabs.askerOfSession(sessionId)
    }

    /// The terminal running `sessionId` (TerminalTabs.terminalOfSession).
    function terminalOfSession(sessionId) {
        return terminalTabs.terminalOfSession(sessionId)
    }

    /// The same, with its AI tool's activity (TerminalTabs.aiActivityOfSession).
    function aiActivityOfSession(sessionId) {
        return terminalTabs.aiActivityOfSession(sessionId)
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

    /// Name a tab, or a pane, of this window for an AI tool, and return the
    /// outcome (see TerminalTabs.renameTabForAgent and renamePaneForAgent).
    function renameTabForAgent(tabId, paneIds, name) {
        return terminalTabs.renameTabForAgent(tabId, paneIds, name)
    }
    function renamePaneForAgent(tabId, paneSessionId, name) {
        return terminalTabs.renamePaneForAgent(tabId, paneSessionId, name)
    }

    /// An AI tool resizes this window (WindowChrome.resizeWindow); a side of 0
    /// stays as it is.
    function resizeForAgent(toWidth, toHeight) {
        return windowChrome.resizeWindow(terminalWindow, toWidth || width, toHeight || height)
    }

    /// An AI tool shows tab `tabId` of this window: selected as a click on it
    /// selects it, and the window brought to the front, out of the Dock if it
    /// was there. Returns "ok", or, with
    /// nothing changed, "person busy", "gone" or "busy".
    function showTabForAgent(tabId) {
        if (windowChrome.personIsBusy()) return "person busy"
        var outcome = terminalTabs.selectTabForAgent(tabId)
        if (outcome !== "ok") return outcome
        _bringToFront()
        return "ok"
    }
    // In front of the others, with the keyboard, out of the Dock if it was
    // there.
    function _bringToFront() {
        if (!visible) show()
        else if (visibility === Window.Minimized) visibility = Window.Windowed
        appRoot._activateWindowAndFocus(terminalWindow)
    }

    /// This window's tabs and panes for the Dashboard (TerminalTabs.dashboardTabs).
    function dashboardTabs(win, helperAt, now) {
        return terminalTabs.dashboardTabs(win, helperAt, now)
    }
    /// The pane with this id in the Dashboard, as { tabs, index, tabId, leaf },
    /// or null (TerminalTabs.dashboardLeaf).
    function dashboardLeaf(id) {
        return terminalTabs.dashboardLeaf(id)
    }
    /// A new pane in the tab `tabId`: false when it is not this window's.
    function addPaneTo(tabId) { return terminalTabs.addPaneTo(tabId) }
    /// A pane chosen in a Dashboard, by its id there: its tab selected, the
    /// pane focused and this window brought to the front, its Dashboard
    /// closed. False when it is not this window's.
    function showDashboardPane(id) {
        if (!terminalTabs.showDashboardPane(id)) return false
        _bringToFront()
        return true
    }

    function holdsTab(tabId) {
        return terminalTabs.holdsTab(tabId)
    }

    /// For main.qml moveTabForAgent: the id of the tab TAB_LIST shows as
    /// `tabId` (TerminalTabs._rowForListedTab), and a tab of this window put
    /// in another place of it.
    function listedTabId(tabId) {
        return terminalTabs.tabIdAt(terminalTabs._rowForListedTab(tabId))
    }
    function placeTabForAgent(tabId, to) {
        return terminalTabs.placeTabForAgent(tabId, to)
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

    function closePaneBySessionId(sessionId, fromDevice, tool) {
        terminalTabs.closePaneBySessionId(sessionId, fromDevice, tool)
    }

    function closeTabBySessionId(sessionId, fromDevice, tool) {
        terminalTabs.closeTabBySessionId(sessionId, fromDevice, tool)
    }

    /// How many panes of this window the AI tool of `sessionId` opened itself
    /// (TerminalTabs).
    function panesOpenedByTool(sessionId) {
        return terminalTabs.panesOpenedByTool(sessionId)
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

    function destroyPanes() {
        terminalTabs.destroyPanes()
    }

    function saveAllScrollback(dir, layoutSaved) {
        terminalTabs.saveAllScrollback(dir, layoutSaved)
    }

    function isWorthSaving() {
        if (_wasRestored) return true
        return terminalTabs.isWorthSaving()
    }

    // A saved window's geometry is the area below its title bar, as it was
    // before the content ran under the title bar: a layout saved by either
    // version restores to the same window.
    function captureWindowState() {
        var state = terminalTabs.captureState()
        state.geometry = {"x": x, "y": y + titleBarHeight,
                          "width": width, "height": height - titleBarHeight}
        state.fullscreen = fullscreen
        // As it was before the expand lock showed it: the lock is not saved.
        state.sidebarShown = sidebarShown && !terminalTabs._expandLockShowedSidebar
        state.sidebarWidth = sidebarWidth
        state.defaultProfileString = defaultProfileString
        return state
    }

    /// The geometry captureWindowState() saved, for a window not shown yet.
    function restoreGeometry(geometry) {
        var bar = windowChrome.titleBarHeight()
        x = geometry.x
        y = geometry.y - bar
        width = geometry.width
        height = geometry.height + bar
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

    function tellOrchestrators(textFor) {
        terminalTabs.tellOrchestrators(textFor)
    }

    function focusActivePaneLater() {
        _focusActivePaneTimer.restart()
    }

    function _focusActivePaneNow() {
        // Over the tabs, the Dashboard has the keyboard.
        if (terminalTabs.focusDashboard()) return
        var root = terminalTabs.currentRootSplitPane()
        if (!root) return
        var leaf = root.focusedLeaf()
        if (!leaf) return

        if (leaf.terminal)
            leaf.terminal.activate()
        else if (leaf.browser && !leaf._addressEditing())
            leaf.browser.forceActiveFocus()
        else if (leaf.simulator)
            leaf.simulator.forceActiveFocus()
        else if (leaf.android)
            leaf.android.forceActiveFocus()
        else if (leaf.fileView)
            leaf.fileView.forceActiveFocus()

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

    // Whether this window shows its tab sidebar. It starts as
    // appSettings.sidebarShown, which follows the last one shown or hidden.
    property bool sidebarShown: false
    // Its width, set by dragging its edge (TabSidebar). It starts as
    // appSettings.sidebarWidth, which follows the last one set.
    property real sidebarWidth: appSettings.defaultSidebarWidth
    // True only while slideSidebar() changes sidebarShown: the sidebar then
    // slides in or out (TerminalTabs). Set any other way, as a restore sets
    // it, the sidebar shows or hides at once.
    property bool _sidebarSlides: false
    function toggleSidebar() {
        slideSidebar(!sidebarShown)
        appSettings.sidebarShown = sidebarShown
        // The person's choice, which stands once the expand lock that showed
        // the sidebar is let go (TerminalTabs._releaseExpandLock).
        terminalTabs._expandLockShowedSidebar = false
    }
    /// The sidebar shown or hidden, sliding, as Show Sidebar and Hide Sidebar
    /// do, without making it the one new windows start with: the expand
    /// lock's (TerminalTabs.toggleExpandLock).
    function slideSidebar(shown) {
        _sidebarSlides = true
        sidebarShown = shown
        _sidebarSlides = false
    }

    menuBar: WindowMenu { }

    // Guard against Qt6 shortcut bug: Meta+Shift+D triggers both Meta+Shift+D
    // and Meta+D, causing double splits from a single keypress.
    property real _lastSplitTime: 0
    function _splitGuarded(orientation) {
        var now = Date.now()
        if (now - _lastSplitTime < 300) return
        _lastSplitTime = now
        appRoot.dashboardAwaits()
        var root = terminalTabs.currentRootSplitPane()
        if (root) {
            var leaf = root.focusedLeaf()
            if (leaf) {
                leaf.split(orientation)
                terminalTabs.broadcastAllTabMetadata()
            }
        }
    }
    // Split with Browser, guarded as _splitGuarded is, once the menu or the
    // key that asked for it has been handled.
    function _splitWithBrowserGuarded(orientation) {
        var now = Date.now()
        if (now - _lastSplitTime < 300) return
        _lastSplitTime = now
        appRoot.dashboardAwaits()
        Qt.callLater(function() { terminalTabs.openBrowserSplit(orientation) })
    }
    // The help at `topic`, guarded in the same way (main.qml openHelp).
    function _openHelpGuarded(topic) {
        var now = Date.now()
        if (now - _lastSplitTime < 300) return
        _lastSplitTime = now
        Qt.callLater(function() { appRoot.openHelp(terminalWindow, topic) })
    }
    // A file pane, guarded as _splitGuarded is: a new file, or with `choose`
    // one chosen in the Open panel (TerminalTabs.chooseFileSplit), once the
    // menu that asked for it has closed.
    function _splitWithFileGuarded(orientation, choose) {
        var now = Date.now()
        if (now - _lastSplitTime < 300) return
        _lastSplitTime = now
        appRoot.dashboardAwaits()
        Qt.callLater(function() {
            if (choose) terminalTabs.chooseFileSplit(orientation)
            else terminalTabs.openFileSplit(orientation, "", 0)
        })
    }
    /// Files opened from outside (main.qml openFileFromOutside), each in a
    /// file pane (TerminalTabs.openFilesFromOutside).
    function openFilesFromOutside(paths) {
        terminalTabs.openFilesFromOutside(paths)
    }
    /// The tab and pane of this window showing `path` in a file pane, in
    /// front: false when none does.
    function showFilePane(path) {
        return terminalTabs.showFilePane(path)
    }
    /// The help in this window, and in a tab of it (main.qml openHelp).
    function showHelpPane(topic) {
        return terminalTabs.showHelpPane(topic)
    }
    function openHelpTab(topic) {
        terminalTabs.openHelpTab(topic)
    }
    /// Each of this window's files with changes not saved asked about, for a
    /// quit (main.qml confirmUnsavedFilesForQuit): false when cancelled.
    function confirmUnsavedFiles() {
        return terminalTabs.confirmUnsavedFiles()
    }
    // Split with Simulator, guarded as _splitGuarded is.
    function _splitWithSimulatorGuarded(orientation) {
        var now = Date.now()
        if (now - _lastSplitTime < 300) return
        _lastSplitTime = now
        appRoot.dashboardAwaits()
        Qt.callLater(function() { terminalTabs.openSimulatorSplit(orientation, "") })
    }
    // Split with Android Simulator, guarded as _splitGuarded is.
    function _splitWithAndroidGuarded(orientation) {
        var now = Date.now()
        if (now - _lastSplitTime < 300) return
        _lastSplitTime = now
        appRoot.dashboardAwaits()
        Qt.callLater(function() { terminalTabs.openAndroidSplit(orientation, "") })
    }

    // From the area below the title bar, the whole window before the content
    // ran under it, so the frame and curvature keep their size.
    property real normalizedWindowScale: 1024 / ((0.5 * width + 0.5 * (height - titleBarHeight)))

    // Transparent, so that what WindowChrome.setBackdrop() puts behind the
    // content shows where the content lets it: black, the color this was,
    // and the blurred desktop under the tab sidebar's tint and under a
    // see-through terminal (_blurRect).
    color: "transparent"

    // Settings > Terminal > Translucent when inactive: while another app is
    // the active one, every window draws its terminal's background at
    // Terminal Opacity (ShaderTerminal), over the desktop, blurred; the text,
    // the title bar, the tab strip and the pane headers stay as they are. For the app, not for each
    // window: going from one of its windows to another leaves them opaque.
    readonly property bool _appActive: Qt.application.state === Qt.ApplicationActive
    readonly property bool _translucentNow: appSettings.translucentWhenInactive
        && appSettings.inactiveTerminalOpacity < 1 && !_appActive
    // 0 opaque, 1 see-through, eased between the two. The window's dim and
    // the dim of unfocused panes (SplitPane) fade out as it goes to 1.
    property real translucency: _translucentNow ? 1 : 0
    Behavior on translucency { NumberAnimation { duration: 180; easing.type: Easing.InOutQuad } }
    // How opaque the terminal's background is drawn: 1 while the app is active.
    readonly property real terminalOpacity: 1 - translucency * (1 - Math.max(appSettings.minimumInactiveTerminalOpacity, appSettings.inactiveTerminalOpacity))
    readonly property bool _terminalSeeThrough: terminalOpacity < 1

    // Where the blurred desktop goes, in points from the window's top left:
    // all of the window below the title bar while the terminal is see-through;
    // else the tab sidebar's panel, the part in view under the tab strip or
    // the sidebar's own bar (TerminalTabs.sidebarPanelTop), while Settings >
    // Sidebar > Sidebar Opacity is under 100%; else nowhere.
    readonly property real _panelTop: titleBarHeight + terminalTabs.sidebarPanelTop
    readonly property rect _blurRect: _terminalSeeThrough
        ? Qt.rect(0, titleBarHeight, width, height - titleBarHeight)
        : terminalTabs.sidebarVisibleWidth > 0 && appSettings.sidebarOpacity < 1
        ? Qt.rect(0, _panelTop, terminalTabs.sidebarVisibleWidth, Math.max(0, height - _panelTop))
        : Qt.rect(0, 0, 0, 0)
    // The blur's look, dark or light: under a see-through terminal that of
    // the terminal's background, by the tab sidebar's rule, so that a dark
    // screen shows the desktop through dark glass and a light one through
    // light glass; else the tab sidebar's.
    function _backdropIsDark() {
        if (!_terminalSeeThrough)
            return terminalTabs.sidebarIsDark
        return Utils.isDark(profileSettings.backgroundColor)
    }
    // The rooms panes leave as they move their own edges
    // (TerminalTabs.paneRoomRects), drawn in the sidebar's background: the
    // blurred desktop goes under them too while Sidebar Opacity lets it show. Under a see-through terminal it is under
    // all of the window already.
    readonly property var _roomBlurRects: !_terminalSeeThrough && appSettings.sidebarOpacity < 1
                                          ? terminalTabs.paneRoomRects : []
    function _updateBackdrop() {
        // Gone while the app quits.
        if (windowChrome)
            windowChrome.setBackdrop(terminalWindow, _blurRect, _backdropIsDark(), _terminalSeeThrough,
                                     _roomBlurRects)
    }
    on_BlurRectChanged: _updateBackdrop()
    on_RoomBlurRectsChanged: _updateBackdrop()
    Connections {
        target: terminalTabs
        function onSidebarIsDarkChanged() { terminalWindow._updateBackdrop() }
    }
    Connections {
        target: profileSettings
        function onBackgroundColorChanged() {
            if (terminalWindow._terminalSeeThrough)
                terminalWindow._updateBackdrop()
        }
    }

    title: (badgeCount > 0 ? "\u25CF " : "") + terminalTabs.currentTitle + (terminalTabs.currentRemoteControlled && terminalTabs.count === 1 ? " — Shared \u26AF" : "")

    onActiveChanged: {
        if (!terminalTabs._initialized) return
        if (active) {
            followAppSettings()
            focusActivePaneLater()
            // Clear badge on the focused pane when window becomes active
            var root = terminalTabs.currentRootSplitPane()
            if (root) {
                var leaf = root.focusedLeaf()
                if (leaf) leaf.markSeen()
            }
        } else {
            terminalTabs.saveCurrentTabProfile(terminalTabs.currentIndex)
        }
    }

    /// Makes this the window appSettings follows (appRoot.activeTerminalWindow),
    /// with its current tab's profile: as it is activated, and as the window
    /// that was closes (appRoot.closeWindow), which can activate none.
    function followAppSettings() {
        appRoot.activeTerminalWindow = terminalWindow
        if (terminalTabs._initialized)
            terminalTabs.loadTabProfile(terminalTabs.currentIndex)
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
        windowChrome.hideTitle(terminalWindow)
        // Black behind the content from the start: the window is transparent.
        _updateBackdrop()
        sidebarShown = appSettings.sidebarShown
        sidebarWidth = appSettings.sidebarWidth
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
            "slowPrinting", "slowPrintingSpeed", "slowPrintingLongest", "printingSound", "printingSoundVolume",
            "printingSoundName", "promptSound",
            "thinkingMessages", "compactingMessage",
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
        onTriggered: {
            if (dashboardPanel) {
                dashboardPanel.shut()
                return
            }
            _closeFromAction = true
            terminalWindow.close()
        }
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
        id: sidebarAction
        text: sidebarShown ? qsTr("Hide Sidebar") : qsTr("Show Sidebar")
        shortcut: "Ctrl+Meta+S"
        onTriggered: toggleSidebar()
    }
    // The Dashboard over this window's tabs (TerminalTabs.toggleDashboard), ⌃⌘D.
    Action {
        id: dashboardAction
        text: terminalTabs.dashboardShown ? qsTr("Hide Dashboard") : qsTr("Show Dashboard")
        shortcut: "Ctrl+Meta+D"
        onTriggered: terminalTabs.toggleDashboard()
    }
    // The sidebar's card under or over the one selected, as a click on it
    // selects it (TabSidebar.selectAdjacentCard), only while it is shown.
    Action {
        id: nextCardAction
        text: qsTr("Next Card")
        shortcut: "Ctrl+Meta+Down"
        enabled: sidebarShown
    }
    Action {
        id: previousCardAction
        text: qsTr("Previous Card")
        shortcut: "Ctrl+Meta+Up"
        enabled: sidebarShown
    }
    // Zoom In and Zoom Out: while the Dashboard is shown, in place of the
    // tabs, its drawing's (Dashboard.zoomBy); with a browser pane focused,
    // its page's zoom, in Safari's steps (browserComponent zoomBy), and with
    // a file pane focused, its file's (FilePaneView.zoomBy); with a terminal
    // pane focused that shows its AI tool's replies instead, their text's
    // (RepliesView.zoomBy); else the terminals' text size, as ever. Their
    // keys, Command-+ and Command--, are the same for all, so a terminal
    // keeps them as they were. The pane is looked up as the key comes: the
    // binding of _menuPane may not have followed a focus moved in the same
    // turn. In the Dashboard's window on a pane, what that shows.
    function _focusedPage() {
        if (dashboardPanel) return dashboardPanel
        if (terminalTabs.dashboard) return terminalTabs.dashboard
        var leaf = terminalTabs.paneMenuLeaf(terminalTabs.currentIndex)
        return leaf ? (leaf.browser || leaf.fileView || _repliesOf(leaf)) : null
    }
    function _repliesOf(leaf) { return leaf && leaf.terminal && leaf.terminal.repliesHere ? leaf.terminal.repliesView : null }
    readonly property bool _pageFocused: !!(dashboardPanel || terminalTabs.dashboard || _menuPane && (_menuPane.browser || _menuPane.fileView || _repliesOf(_menuPane)))
    Action {
        id: zoomIn
        text: qsTr("Zoom In")
        shortcut: StandardKey.ZoomIn
        // The Dashboard's page says itself when it can go no further.
        enabled: !!dashboardPanel || !!terminalTabs.dashboard || !_pageFocused || !_menuPane.browser || _menuPane.browser.canZoomIn
        onTriggered: {
            var page = terminalWindow._focusedPage()
            if (page) page.zoomBy(1)
            else {
                appSettings.incrementScaling()
                terminalTabs.terminalZoomed()
            }
        }
    }
    Action {
        id: zoomOut
        text: qsTr("Zoom Out")
        shortcut: StandardKey.ZoomOut
        enabled: !!dashboardPanel || !!terminalTabs.dashboard || !_pageFocused || !_menuPane.browser || _menuPane.browser.canZoomOut
        onTriggered: {
            var page = terminalWindow._focusedPage()
            if (page) page.zoomBy(-1)
            else {
                appSettings.decrementScaling()
                terminalTabs.terminalZoomed()
            }
        }
    }
    // Command-= zooms a page in too, as in Safari: Zoom In's standard key is
    // Command-+, which takes Shift on most keyboards. Only while a browser
    // or file pane is focused, or replies shown, or the Dashboard: a
    // terminal never had it.
    QQ.Shortcut {
        sequence: "Meta+="
        enabled: terminalWindow._pageFocused
        onActivated: zoomIn.trigger()
    }
    // The focused browser pane's page at its actual size, as Safari's Actual
    // Size: the zoom back to Settings > Web > Page Zoom's, and the pinch's
    // magnification to none (browserComponent actualSize); or a file pane's
    // text, picture or page at its own (FilePaneView::actualSize); or, while
    // the Dashboard is shown, all of its drawing in the window
    // (Dashboard.actualSize); or replies shown instead of a terminal, at its
    // text's size (RepliesView.actualSize). Command-0 is no other item's; it
    // does nothing while another pane is focused.
    Action {
        id: actualPageSizeAction
        text: !dashboardPanel && terminalTabs.dashboard ? qsTr("Zoom to Fit")
            : (dashboardPanel ? dashboardPanel.terminal : _repliesOf(_menuPane)) ? qsTr("Actual Text Size")
            : qsTr("Actual Page Size")
        shortcut: "Meta+0"
        enabled: _pageFocused
        onTriggered: {
            var page = terminalWindow._focusedPage()
            if (page) page.actualSize()
        }
    }
    // The help, in a window of its own (main.qml openHelp). No ⌘?: macOS keeps
    // it for its own Show Help Menu, on unless the person turns it off
    // (System Settings > Keyboard), and opens the Help menu, these first in it.
    Action {
        id: showHelpAction
        text: qsTr("CRT Plus Help")
        onTriggered: _openHelpGuarded("")
    }
    Action {
        id: showShortcutsAction
        text: qsTr("Keyboard Shortcuts")
        onTriggered: _openHelpGuarded("shortcuts")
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
    // A web page beside the focused pane: Settings > Web > Home Page, else
    // the start page (TerminalTabs.openBrowserSplit). Not on Cmd+Opt+D,
    // which shows and hides the Dock, nor Ctrl+Cmd+D (Look Up).
    Action {
        id: splitBrowserRightAction
        text: qsTr("Split Right with Browser")
        shortcut: "Meta+Alt+B"
        onTriggered: _splitWithBrowserGuarded(Qt.Horizontal)
    }
    Action {
        id: splitBrowserDownAction
        text: qsTr("Split Down with Browser")
        shortcut: "Meta+Alt+Shift+B"
        onTriggered: _splitWithBrowserGuarded(Qt.Vertical)
    }
    // A simulated device's screen beside the focused pane: the one shown
    // last, else one picked (TerminalTabs.openSimulatorSplit).
    Action {
        id: splitSimulatorRightAction
        text: qsTr("Split Right with Simulator")
        onTriggered: _splitWithSimulatorGuarded(Qt.Horizontal)
    }
    Action {
        id: splitSimulatorDownAction
        text: qsTr("Split Down with Simulator")
        onTriggered: _splitWithSimulatorGuarded(Qt.Vertical)
    }
    // An Android emulator's screen beside the focused pane: the AVD shown
    // last, else one picked (TerminalTabs.openAndroidSplit).
    Action {
        id: splitAndroidRightAction
        text: qsTr("Split Right with Android Simulator")
        onTriggered: _splitWithAndroidGuarded(Qt.Horizontal)
    }
    Action {
        id: splitAndroidDownAction
        text: qsTr("Split Down with Android Simulator")
        onTriggered: _splitWithAndroidGuarded(Qt.Vertical)
    }
    // A file pane beside the focused pane: a new file not saved yet, or one
    // chosen in the Open panel (TerminalTabs.openFileSplit, chooseFileSplit).
    Action {
        id: newFilePaneAction
        text: qsTr("New File")
        onTriggered: _splitWithFileGuarded(Qt.Horizontal, false)
    }
    Action {
        id: openFilePaneAction
        text: qsTr("Open File…")
        onTriggered: _splitWithFileGuarded(Qt.Horizontal, true)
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
    // The focused pane goes to the place of the pane of its tab clicked next
    // (TerminalTabs.startPaneMove). In a pane's own menus: the terminal's,
    // the pane header's and the address field's, which focus it first.
    Action {
        id: movePaneAction
        text: qsTr("Move to…")
        enabled: _menuPaneInSplit
        onTriggered: terminalTabs.startPaneMove(_menuPane)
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
    // The Dashboard's window on a pane while it is the one the person is in:
    // the menu bar is still this window's, and what it has for the Chat View,
    // the profile and the zoom is then for that window and its pane.
    readonly property QtObject dashboardPanel: appRoot.dashboardPanel && appRoot.dashboardPanel.active ? appRoot.dashboardPanel : null
    readonly property var _chatPane: dashboardPanel ? dashboardPanel.leaf : _menuPane
    readonly property QtObject menuProfile: dashboardPanel && dashboardPanel.terminal && dashboardPanel.leaf
                                            ? dashboardPanel.leaf.paneProfileSettings : profileSettings
    readonly property bool _menuPaneInSplit: !!(_menuPane && _menuPane.parentSplitPane)
    Action {
        id: dimPanesAction
        text: qsTr("Dim Unfocused Panes…")
        enabled: _menuPaneInSplit
        onTriggered: terminalTabs.openPaneDimPopup(terminalTabs.currentIndex)
    }
    // The focused pane's header: hidden, it shows while the pointer is over
    // the pane. A browser pane's is its toolbar, always shown, as is a
    // simulator pane's.
    readonly property bool _menuPaneHasHeader: !!_menuPane && _menuPane.paneHeaderVisible
    Action {
        id: paneHeaderAction
        text: qsTr("Show Pane Header")
        shortcut: "Meta+Alt+T"
        checkable: true
        checked: _menuPaneHasHeader && _menuPane.paneHeaderShown
        enabled: _menuPaneHasHeader && !_menuPane.browser && !_menuPane.simulator && !_menuPane.android
                 && !_menuPane.fileView
        // Triggering a checkable action flips `checked` first, which replaces
        // the binding: take the new value, then bind it again so it follows
        // the focused pane.
        onTriggered: {
            _menuPane.paneHeaderShown = checked
            checked = Qt.binding(function() { return _menuPaneHasHeader && _menuPane.paneHeaderShown })
        }
    }
    // The focused pane's Chat View (TerminalContainer.repliesOnly), as its
    // header's glyph turns it: a tab's only pane's too, whose header may be
    // hidden. Only while an AI tool whose replies are read runs there.
    readonly property bool _menuRepliesShown: !!_chatPane && !!_chatPane.terminal && _chatPane.terminal.repliesShown
    Action {
        id: repliesOnlyAction
        text: qsTr("Chat View")
        checkable: true
        checked: _menuRepliesShown
        enabled: !!_chatPane && !!_chatPane.terminal && _chatPane.terminal.repliesEligible
        // ⌃⌘R (Meta is ⌘: AA_MacDontSwapCtrlAndMeta, main.cpp), from the
        // terminal or the view's prompt box; a terminal types no key with ⌘
        // held, so none goes in where it is off.
        shortcut: "Ctrl+Meta+R"
        // As paneHeaderAction: the new value, then the binding again.
        onTriggered: {
            if (dashboardPanel) dashboardPanel.toggleChat()
            else _menuPane.terminal.repliesOnly = checked
            checked = Qt.binding(function() { return _menuRepliesShown })
        }
    }
    // How the focused pane's Chat View looks (Pane > Chat View Look,
    // TerminalContainer.repliesLook): the pane's own from then on, Settings >
    // Chat's being the look of a pane that picked none. The one shown stays
    // ticked, picked again too.
    readonly property string _menuRepliesLook: !!_chatPane && !!_chatPane.terminal ? _chatPane.terminal.repliesLookShown : ""
    component RepliesLookAction: Action {
        required property string look
        checkable: true
        checked: _menuRepliesLook === look
        enabled: !!_chatPane && !!_chatPane.terminal
        onTriggered: {
            _chatPane.terminal.repliesLook = look
            checked = Qt.binding(function() { return _menuRepliesLook === look })
        }
    }
    RepliesLookAction { id: repliesLookOwnAction; look: "crtPlus"; text: qsTr("Standard") }
    RepliesLookAction { id: repliesLookColorsAction; look: "profileColors"; text: qsTr("Profile Colors") }
    RepliesLookAction { id: repliesLookFontAction; look: "profileFont"; text: qsTr("Profile Colors and Font") }
    // Its profile's frame and effects on it (TerminalContainer.repliesEffects),
    // the pane's own too: nothing to turn on in the look Standard, or in a
    // profile with none.
    readonly property bool _menuRepliesEffects: !!_chatPane && !!_chatPane.terminal && _chatPane.terminal.repliesScreened
    Action {
        id: repliesEffectsAction
        text: qsTr("Profile Effects")
        checkable: true
        checked: _menuRepliesEffects
        enabled: !!_chatPane && !!_chatPane.terminal && _chatPane.terminal.repliesEffectsApply
        onTriggered: {
            _chatPane.terminal.repliesEffects = checked
            checked = Qt.binding(function() { return _menuRepliesEffects })
        }
    }
    // The focused pane's replies read aloud as they come while its Chat
    // View shows (TerminalContainer.repliesAloud), as the view's
    // speaker button turns it; the switch is the pane's, whatever it shows.
    readonly property bool _menuRepliesAloud: !!_chatPane && !!_chatPane.terminal && _chatPane.terminal.repliesAloud
    Action {
        id: readRepliesAloudAction
        text: qsTr("Read Chat Aloud")
        checkable: true
        checked: _menuRepliesAloud
        enabled: !!_chatPane && !!_chatPane.terminal && _chatPane.terminal.repliesEligible
        onTriggered: {
            _chatPane.terminal.repliesAloud = checked
            checked = Qt.binding(function() { return _menuRepliesAloud })
        }
    }
    // The focused pane as its tab's Orchestrator (TerminalTabs.setOrchestrator),
    // and, ticked, no longer: only while an AI tool runs there, or it is one.
    readonly property bool _menuOrchestrates: !!_chatPane && _chatPane.orchestratorSetBy !== ""
    /// Its set of rules; null while it is not one. And that pane made the
    /// Orchestrator with the set `id` (menus/OrchestratorRulesMenu.qml).
    readonly property var menuOrchestratorRules: _menuOrchestrates
        ? Orchestrator.setOf(appSettings.orchestratorRuleSets, _chatPane.orchestratorRules).id : null
    function orchestrateWith(id) {
        if (orchestratorAction.enabled) _chatPane._rootPane().terminalTabs.setOrchestrator(_chatPane, "person", id)
    }
    Action {
        id: orchestratorAction
        text: qsTr("Orchestrator")
        checkable: true
        checked: _menuOrchestrates
        enabled: !!_chatPane && _chatPane.canOrchestrate
        // As paneHeaderAction: the new value, then the binding again.
        onTriggered: {
            _chatPane._rootPane().terminalTabs.setOrchestrator(_chatPane, checked ? "person" : "")
            checked = Qt.binding(function() { return _menuOrchestrates })
        }
    }
    // The focused pane's frame back at its profile's Size and Radius
    // (Settings' for a browser or simulator pane, and Settings > Chat's for
    // the frame round the Chat View while it shows), from ones of its own: a
    // tab's only pane's too (SplitPane.hasOwnFrame).
    Action {
        id: resetFrameAction
        text: qsTr("Reset Frame")
        enabled: !!_menuPane && _menuPane.hasOwnFrame
        onTriggered: _menuPane.setPaneFrame(-1, -1)
    }
    // The focused pane over the panes beside it, over the panes above and
    // below it, or over the whole tab, as its header's expand glyphs draw it
    // (SplitPane.toggleExpanded): only where that way applies, and again to
    // put it back; another one turns it that way, and one of the two ways a
    // pane stepped both is expanded puts that way back alone. Each lets the window's
    // expand lock go, as the glyphs do (TerminalTabs.togglePaneExpanded).
    // The whole tab on Shift+Cmd+Return, other terminals' key for a pane over
    // its tab; not Cmd+Return alone, which pages take to send what is typed
    // in them. Across with Option added, top to bottom with Control.
    Action {
        id: expandPaneWideAction
        text: _menuPaneInSplit && _menuPane._expandedWide ? qsTr("Restore Pane Width")
                                                          : qsTr("Expand Across Tab")
        shortcut: "Meta+Alt+Shift+Return"
        enabled: _menuPaneInSplit && (_menuPane._expandedWide || _menuPane._canExpandWide)
        onTriggered: terminalTabs.toggleFocusedPaneExpanded("wide")
    }
    Action {
        id: expandPaneTallAction
        text: _menuPaneInSplit && _menuPane._expandedTall ? qsTr("Restore Pane Height")
                                                          : qsTr("Expand Top to Bottom")
        shortcut: "Ctrl+Meta+Shift+Return"
        enabled: _menuPaneInSplit && (_menuPane._expandedTall || _menuPane._canExpandTall)
        onTriggered: terminalTabs.toggleFocusedPaneExpanded("tall")
    }
    Action {
        id: expandPaneWholeAction
        text: _menuPaneInSplit && _menuPane.expandedMode === "whole" ? qsTr("Restore Pane Size")
                                                                     : qsTr("Expand Over Whole Tab")
        shortcut: "Meta+Shift+Return"
        enabled: _menuPaneInSplit && (_menuPane.expandedMode === "whole" || _menuPane._canExpandWhole)
        onTriggered: terminalTabs.toggleFocusedPaneExpanded("whole")
    }
    // The focused pane's expansion one pane left, right, up or down, as its
    // header's wide or tall glyph clicked with Option or Command held
    // (TerminalTabs.stepPaneExpanded): a pane given back on the other side
    // first, then one more covered that way; what it covers the other way
    // stays. Only while that does
    // something, and named for what it does then: Uncover One Pane on the
    // Right for a step left that gives one back (TerminalTabs.expandStepName).
    // Option, Shift and Command with an arrow: Across's keys with the arrow
    // for Return. Not Control with an arrow, which macOS takes for Mission
    // Control and Spaces, and with Command for the sidebar's cards and the
    // text system's writing direction; nor Option and Command alone, which
    // other terminals give to moving between panes.
    Action {
        id: expandPaneLeftAction
        text: terminalTabs.expandStepName(_menuPane, true, false)
        shortcut: "Meta+Alt+Shift+Left"
        enabled: _menuPaneInSplit && _menuPane._canExpandLeft
        onTriggered: terminalTabs.stepFocusedPaneExpanded(true, false)
    }
    Action {
        id: expandPaneRightAction
        text: terminalTabs.expandStepName(_menuPane, true, true)
        shortcut: "Meta+Alt+Shift+Right"
        enabled: _menuPaneInSplit && _menuPane._canExpandRight
        onTriggered: terminalTabs.stepFocusedPaneExpanded(true, true)
    }
    Action {
        id: expandPaneUpAction
        text: terminalTabs.expandStepName(_menuPane, false, false)
        shortcut: "Meta+Alt+Shift+Up"
        enabled: _menuPaneInSplit && _menuPane._canExpandUp
        onTriggered: terminalTabs.stepFocusedPaneExpanded(false, false)
    }
    Action {
        id: expandPaneDownAction
        text: terminalTabs.expandStepName(_menuPane, false, true)
        shortcut: "Meta+Alt+Shift+Down"
        enabled: _menuPaneInSplit && _menuPane._canExpandDown
        onTriggered: terminalTabs.stepFocusedPaneExpanded(false, true)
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
        id: clearHistoryAction
        text: qsTr("Clear History…")
        enabled: !!(_menuPane && _menuPane.terminal)
        onTriggered: terminalTabs.clearPaneHistory()
    }
    Action {
        id: paneNoteAction
        text: qsTr("Pane Note…")
        shortcut: "Meta+Alt+N"
        // Also on a tab's only pane while it still holds the note it kept from
        // a split, so that note can be read or cleared. Only a daemon that
        // keeps tab notes has pane notes, and only a pane with a session: not
        // a browser or simulator pane.
        enabled: sessionManager.panesSupported
                 && !(_menuPane && (_menuPane.browser || _menuPane.simulator || _menuPane.android
                                    || _menuPane.fileView))
                 && (_menuPaneInSplit
                     || !!(_menuPane && _menuPane.terminal && _menuPane.terminal.hasNote()))
        onTriggered: Qt.callLater(function() { terminalTabs.openPaneNoteDialog() })
    }
    Action {
        id: detachPaneAction
        text: qsTr("Detach Pane to New Tab")
        // Meaningless on a single-pane tab -- that pane already IS the tab --
        // and on a browser or simulator pane, which has no session to move.
        enabled: {
            if (_menuPane && (_menuPane.browser || _menuPane.simulator || _menuPane.android
                              || _menuPane.fileView)) return false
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
            if (c > 1) {
                terminalTabs.currentIndex = (terminalTabs.currentIndex + 1) % c
                terminalTabs.showDashboardView(terminalTabs.tabIdAt(terminalTabs.currentIndex))
            }
        }
    }
    Action {
        id: previousTabAction
        text: qsTr("Previous Tab")
        shortcut: "Meta+Shift+["
        onTriggered: {
            var c = terminalTabs.count
            if (c > 1) {
                terminalTabs.currentIndex = (terminalTabs.currentIndex - 1 + c) % c
                terminalTabs.showDashboardView(terminalTabs.tabIdAt(terminalTabs.currentIndex))
            }
        }
    }
    Action {
        id: moveTabAction
        text: qsTr("Move Tab to New Window")
        enabled: terminalTabs.count > 1
        onTriggered: terminalTabs.moveTabToNewWindow(terminalTabs.currentIndex)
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
            // Not show(): on macOS it is showNormal(), which takes a zoomed
            // window back to its normal size and a full screen one out of
            // full screen. Only a hidden or minimized window is brought back.
            if (!next.visible)
                next.show()
            else if (next.visibility === Window.Minimized)
                next.visibility = Window.Windowed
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
    // In the window's root item: the contentItem starts below the title bar.
    TitleBar {
        id: titleBar
        parent: terminalWindow.contentItem.parent
        width: parent ? parent.width : 0
        height: terminalWindow.titleBarHeight
    }
    // Dim the window's content below the title bar (the terminal, the tab
    // strip and the tab sidebar) when the window loses focus (lighter than
    // split pane dimming). enabled:false ensures clicks pass through to
    // activate AND reach the terminal.
    // Gone while the terminal is see-through, as the app is not active: over
    // the blur it would darken the desktop showing through too.
    Rectangle {
        anchors.fill: terminalTabs
        color: "black"
        opacity: 0.35 * (1 - terminalWindow.translucency)
        z: 100
        visible: !terminalWindow.active
                 && !(settingsWindow.active && appRoot.settingsOwnerWindow === terminalWindow)
                 && !(aboutDialog.active && appRoot.aboutOwnerWindow === terminalWindow)
                 && !(dashboardPanel && dashboardPanel.over === terminalWindow)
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
        // Cmd+W (action-triggered): close the focused pane if split, else the
        // tab, and the window only with its last one
        if (_closeFromAction) {
            _closeFromAction = false
            var root = terminalTabs.currentRootSplitPane()
            if (root && (root.hasMultipleLeaves() || terminalWindow.tabCount > 1)) {
                root.closeFocusedPane()
                return
            }
        }
        // Its files with changes not saved: Save, Don't Save or Cancel each.
        // A remote client's close asks nothing, as for notes below. A quit
        // has asked already (main.qml confirmUnsavedFilesForQuit). Here for
        // the last window, which keeps its sessions but not those; any other
        // is asked below.
        if (!_closeFromRemote && !appRoot.windowCloseDestroysSessions(terminalWindow)
                && !terminalTabs.confirmUnsavedFiles())
            return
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
            // After the wait for the notes, which starts this close again: a
            // Don't Save leaves the file as it is, and would be asked twice.
            if (!remote && !terminalTabs.confirmUnsavedFiles())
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

        appRoot.closeWindow(terminalWindow)
    }
}
