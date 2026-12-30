/*******************************************************************************
* Copyright (c) 2026 "Alex Fabri"
* https://crtplus.fromhelloworld.com
* https://github.com/hotbit9
*
* This file is part of CRT Plus.
*
* CRT Plus is free software: you can redistribute it and/or modify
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
import QtQuick

// A tab's root pane.
//
// A tab can be moved to another window with all that runs in it (main.qml
// moveTab), and the window it leaves can close. So the app makes its root
// pane, not the window (main.qml tabPaneComponent): what is made in a window's
// files ends with the window. The files of a pane find the window they are in
// by the names below, which a move sets anew. Any other name they took from
// TerminalWindow or TerminalTabs would be found nowhere
// (scripts/test-move-tab.sh checks).
SplitPane {
    id: tabPane

    // Its tab's place among the window's tabs (TerminalTabs tabHosts), told
    // at once: the first terminal's start runs a nested event loop, in which
    // the tab's pane is asked for.
    property Item tabHost: null
    onTabHostChanged: if (tabHost) tabHost.pane = tabPane

    property QtObject terminalWindow: null
    property QtObject terminalTabs: null

    // Raised while it is put in another window: what would keep hold of the
    // one it leaves lets go meanwhile (BurnInEffect).
    property bool changingWindow: false

    // The size of its place. On its way to another window, and until that one
    // has laid its place out, the one it had: a size of nothing in between
    // would leave one letter of each terminal's picture.
    width: tabHost && tabHost.width > 0 ? tabHost.width : width
    height: tabHost && tabHost.height > 0 ? tabHost.height : height

    shouldHaveFocus: !!tabHost && terminalWindow.active && tabHost.isCurrent
    inBackgroundTab: !!tabHost && !(tabHost.isCurrent && tabHost.uncovered) && !terminalWindow._restoreMode
    onShouldHaveFocusChanged: if (shouldHaveFocus) activateFocused()

    /// Out of its window, with all that runs in it, to go into another
    /// (enterWindow). Until then it belongs to the app.
    function leaveWindow() {
        changingWindow = true
        _holdRatios(tabPane)
        tabHost.pane = null
        tabHost = null
        fileIO.reparentObject(tabPane, appRoot)
        parent = null
    }

    /// Into place `host` of window `window`, whose TerminalTabs is `tabs`.
    function enterWindow(window, tabs, host) {
        terminalWindow = window
        terminalTabs = tabs
        fileIO.reparentObject(tabPane, host)
        parent = host
        tabHost = host
        _settleIn(tabPane)
        changingWindow = false
    }

    // Its splits keep their shares in a window of another size, as a restored
    // tab's do (SplitPane.restoreFromTree).
    function _holdRatios(pane) {
        if (!pane || pane.isLeaf) return
        pane._restoredRatio = pane._splitRatio()
        _holdRatios(pane.child1)
        _holdRatios(pane.child2)
    }

    // Each pane's own profile ends with its window (SplitPane._createProfile),
    // and the founder of one window is not another's.
    function _settleIn(pane) {
        if (!pane) return
        if (pane.paneProfileSettings) fileIO.reparentObject(pane.paneProfileSettings, terminalWindow)
        if (pane.terminal) pane.terminal.isWindowFounder = false
        _settleIn(pane.child1)
        _settleIn(pane.child2)
    }

    // The window's actions that the panes' menus, buttons and keys use.
    readonly property var _actions: terminalWindow ? terminalWindow.paneActions : ({})
    readonly property var actualPageSizeAction: _actions.actualPageSizeAction
    readonly property var closePaneAction: _actions.closePaneAction
    readonly property var closeWindowAction: _actions.closeWindowAction
    readonly property var copyAction: _actions.copyAction
    readonly property var detachPaneAction: _actions.detachPaneAction
    readonly property var dimPanesAction: _actions.dimPanesAction
    readonly property var expandPaneDownAction: _actions.expandPaneDownAction
    readonly property var expandPaneLeftAction: _actions.expandPaneLeftAction
    readonly property var expandPaneRightAction: _actions.expandPaneRightAction
    readonly property var expandPaneTallAction: _actions.expandPaneTallAction
    readonly property var expandPaneUpAction: _actions.expandPaneUpAction
    readonly property var expandPaneWholeAction: _actions.expandPaneWholeAction
    readonly property var expandPaneWideAction: _actions.expandPaneWideAction
    readonly property var movePaneAction: _actions.movePaneAction
    readonly property var newFilePaneAction: _actions.newFilePaneAction
    readonly property var newTabAction: _actions.newTabAction
    readonly property var newWindowAction: _actions.newWindowAction
    readonly property var nextPaneAction: _actions.nextPaneAction
    readonly property var openFilePaneAction: _actions.openFilePaneAction
    readonly property var orchestratorAction: _actions.orchestratorAction
    readonly property var paneHeaderAction: _actions.paneHeaderAction
    readonly property var paneNoteAction: _actions.paneNoteAction
    readonly property var pasteAction: _actions.pasteAction
    readonly property var previousPaneAction: _actions.previousPaneAction
    readonly property var renamePaneAction: _actions.renamePaneAction
    readonly property var renameTabAction: _actions.renameTabAction
    readonly property var renameWindowAction: _actions.renameWindowAction
    readonly property var reopenClosedTabAction: _actions.reopenClosedTabAction
    readonly property var repliesEffectsAction: _actions.repliesEffectsAction
    readonly property var repliesLookActions: _actions.repliesLookActions
    readonly property var resetFrameAction: _actions.resetFrameAction
    readonly property var resetPaneNameAction: _actions.resetPaneNameAction
    readonly property var rotateSplitAction: _actions.rotateSplitAction
    readonly property var showAboutAction: _actions.showAboutAction
    readonly property var showsettingsAction: _actions.showsettingsAction
    readonly property var splitAndroidDownAction: _actions.splitAndroidDownAction
    readonly property var splitAndroidRightAction: _actions.splitAndroidRightAction
    readonly property var splitBrowserDownAction: _actions.splitBrowserDownAction
    readonly property var splitBrowserRightAction: _actions.splitBrowserRightAction
    readonly property var splitHorizontalAction: _actions.splitHorizontalAction
    readonly property var splitSimulatorDownAction: _actions.splitSimulatorDownAction
    readonly property var splitSimulatorRightAction: _actions.splitSimulatorRightAction
    readonly property var splitVerticalAction: _actions.splitVerticalAction
    readonly property var swapPanesAction: _actions.swapPanesAction
    readonly property var tabNoteAction: _actions.tabNoteAction
    readonly property var windowNoteAction: _actions.windowNoteAction
    readonly property var zoomIn: _actions.zoomIn
    readonly property var zoomOut: _actions.zoomOut
}
