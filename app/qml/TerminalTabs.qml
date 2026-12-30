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
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQml.Models
import QtQuick.Dialogs
import "ProfileTools.js" as ProfileTools
import "AiCatalog.js" as AiCatalog
import "Orchestrator.js" as Orchestrator
import "PaneSpot.js" as PaneSpot
import "utils.js" as Utils
import "Components"

Item {
    id: tabsRoot

    property int windowId: 0
    onWindowIdChanged: if (_initialized) broadcastAllTabMetadata()
    property string customWindowTitle: ""
    onCustomWindowTitleChanged: if (_initialized) broadcastAllTabMetadata()
    // When multiple tabs are open, each tab label shows its own title,
    // so the window title stays static to avoid duplication.
    readonly property string currentTitle: {
        if (tabsModel.count > 1) return customWindowTitle !== "" ? customWindowTitle : "CRT Plus"
        var entry = tabsModel.get(currentIndex)
        if (!entry) return customWindowTitle !== "" ? customWindowTitle : "CRT Plus"
        var effectiveCustom = customWindowTitle !== "" ? customWindowTitle : entry.customTitle
        return displayTitle(effectiveCustom, entry.title, entry.currentDir, entry.foregroundProcess, entry.foregroundProcessLabel)
    }
    property alias currentIndex: tabBar.currentIndex
    readonly property alias tabsModel: tabsModel
    readonly property int count: tabsModel.count
    // How far down the terminal starts: the tab row shows only with two tabs or
    // more. For what the window lays over the top of its terminal.
    readonly property real tabRowHeight: tabRow.visible ? tabRow.height : 0
    // In a window the tab strip runs across the top, over the tab sidebar's
    // column too, and the sidebar starts under it while it shows beside the
    // sidebar, at the top as the tabs do while it does not. In full screen,
    // where the title bar and its buttons are gone, the sidebar has a bar of
    // its own as high as the strip, with those buttons on it (TabSidebar),
    // and the strip starts right of it, beside the sidebar as the tabs are.
    readonly property bool _sidebarHasBar: terminalWindow.titleBarHeight <= 0
    readonly property real sidebarBarHeight: _sidebarHasBar ? tabRow.Layout.preferredHeight : 0
    // Where the sidebar's panel starts, from the top of the tabs: the blur
    // under it starts there too (TerminalWindow).
    readonly property real sidebarPanelTop: _sidebarHasBar || (tabsModel.count > 1 && !_stripGoesForSidebar)
        ? tabRow.Layout.preferredHeight : 0
    property size terminalSize: Qt.size(0, 0)
    property int totalBadgeCount: 0

    // How much of the tab sidebar (TabSidebar) is in view, while it shows or
    // slides: the title bar centres the title right of it, and the blur under
    // it is as wide (TerminalWindow).
    readonly property real sidebarVisibleWidth: sidebarLoader.item ? sidebarLoader.width + sidebarLoader.x : 0
    // Whether its color is a dark one: the blur under it (TerminalWindow) is
    // in macOS's dark material then. Read from the setting while the sidebar
    // is not made: the rooms panes leave as they move their own edges have
    // that blur too (paneRoomRects).
    readonly property bool sidebarIsDark: sidebarLoader.item ? sidebarLoader.item.isDark
        : Utils.isDark(appSettings.sidebarColor || appSettings.defaultSidebarColors.sidebarColor)
    // The rooms the current tab's panes leave as they move their own edges
    // (SplitPane's _roomRects), in the window's coordinates: TerminalWindow
    // puts the blurred desktop under them, as under the sidebar, whose
    // background they are drawn in. Each item's x and y up to the window is read, so it
    // follows them; the panes are drawn moved while the sidebar slides
    // (_besideSidebarShift, _stripSlideShift).
    readonly property var paneRoomRects: {
        var root = tabRepeater.count > 0 ? tabRepeater.itemAt(currentIndex) : null
        var rooms = root ? root._roomRects : null
        if (!rooms || rooms.length === 0) return []
        var x = _besideSidebarShift, y = _stripSlideShift
        for (var p = root; p; p = p.parent) {
            x += p.x
            y += p.y
        }
        return rooms.map(function(r) { return Qt.rect(r.x + x, r.y + y, r.width, r.height) })
    }
    // The tab strip goes while the sidebar shows (Settings: Show Tab Bar with
    // Sidebar off): up out of view as the sidebar slides in, back down as it
    // slides out.
    readonly property bool _stripGoesForSidebar: tabsModel.count > 1 && !appSettings.tabBarWithSidebar
    // The split tabs whose panes the sidebar lists, by tab id, set to true.
    // Here rather than in the sidebar so that hiding it keeps them; never saved.
    property var sidebarExpandedTabs: ({})

    // True while the code is repairing tab selection after a structural change
    // (closing a tab, detaching a pane). A selection the user did not make must
    // not clear a badge -- clearing means "you have seen this".
    property bool _structuralSelection: false
    /// A tab the person selected, once it is shown: from the tab strip, Next
    /// Tab or Previous Tab, the sidebar, the bell, or a pane focused from
    /// elsewhere. Not for a selection the code makes (_structuralSelection),
    /// a tab moved (_dragActive), or the window being rebuilt (_restoreMode).
    /// The sidebar opens its card (TabSidebar._openSelectedCard).
    signal tabSelected(int index)
    readonly property bool currentRemoteControlled: {
        var entry = tabsModel.get(currentIndex)
        return entry ? entry.remoteControlled : false
    }

    function _updateTotalBadge() {
        var total = 0
        for (var i = 0; i < tabsModel.count; i++)
            total += tabsModel.get(i).badgeCount
        totalBadgeCount = total
    }

    function currentRootSplitPane() {
        return tabRepeater.itemAt(tabBar.currentIndex)
    }

    /// The bell, on the title bar and on the sidebar's bar (TabSidebar):
    /// selects the next tab, after the current one, that shows a badge, and in
    /// a split tab the pane that asks when it is not the focused one. Selecting
    /// it clears the badge, as a click on the tab does. Nothing happens when no
    /// tab shows one.
    function selectNextBadgedTab() {
        var c = tabsModel.count
        for (var step = 1; step <= c; step++) {
            var i = (currentIndex + step) % c
            if (tabsModel.get(i).badgeCount <= 0) continue
            // Picked before the switch, which clears the focused pane's badge:
            // none when that pane is one that asks.
            var root = tabRepeater.itemAt(i)
            var leaves = root ? root.allLeaves() : []
            var target = null
            for (var k = 0; k < leaves.length; k++) {
                if (leaves[k].shownBadgeCount === 0) continue
                if (leaves[k].isFocused) { target = null; break }
                if (!target) target = leaves[k]
            }
            currentIndex = i
            if (target) root.focusPane(target, true, true)
            return
        }
    }

    /// A tab chosen in the sidebar or the tab strip: the tabs' area
    /// cross-fades from the tab shown to it. The tab shown is drawn once into
    /// a picture over the tabs (tabFade), the switch is made under the
    /// picture once it is drawn, and the picture fades out and goes. `then`
    /// runs once the tab is selected.
    /// A tab chosen while the picture is being drawn takes the place of the
    /// one waiting; one chosen while it fades is selected at once, under it.
    /// The tab waiting closed meanwhile, or another tab chosen meanwhile
    /// without a fade (Next Tab, a new tab, a paired device): the picture
    /// goes once drawn, and the tab shown stays.
    property Item _fadeTo: null
    property var _fadeThen: null
    // The tab shown when the one waiting was chosen.
    property Item _fadeFrom: null
    property real _fadeLeft: 1
    function selectTabFaded(index, then) {
        // Under the Dashboard the tabs are not drawn: nothing to fade. The tab
        // chosen is shown in it, also the one already in front.
        if (dashboardShown && !tabFade.active) {
            currentIndex = index
            showDashboardView(tabIdAt(index))
            if (then) then()
            return
        }
        var target = tabRepeater.itemAt(index)
        // The picture up, not fading yet: the switch waits for it.
        var drawing = tabFade.active && !tabFadeOut.running
        if (target && index !== currentIndex && (drawing || !tabFade.active)) {
            _fadeTo = target
            _fadeThen = then || null
            _fadeFrom = tabRepeater.itemAt(currentIndex)
            if (!drawing) {
                _fadeLeft = 1
                tabFade.active = true
                tabFadeDrawTimer.restart()
            }
            return
        }
        // Back to the tab shown before its picture is drawn: nothing to fade.
        if (drawing) {
            _fadeTo = null
            _fadeThen = null
            _fadeFrom = null
            tabFadeDrawTimer.stop()
            tabFade.active = false
        }
        currentIndex = index
        if (then) then()
    }
    // The picture drawn (or, `drawn` false, not in time: no fade).
    function _fadeSwitch(drawn) {
        tabFadeDrawTimer.stop()
        var target = _fadeTo, then = _fadeThen, from = _fadeFrom
        _fadeTo = null
        _fadeThen = null
        _fadeFrom = null
        if (!drawn) tabFade.active = false
        var index = -1, fromOpen = false
        for (var i = 0; i < tabRepeater.count; i++) {
            if (tabRepeater.itemAt(i) === target) index = i
            if (tabRepeater.itemAt(i) === from) fromOpen = true
        }
        // Gone meanwhile; or another tab chosen meanwhile, as the tab shown
        // then is still open and no longer shown. (One shown in place of a
        // tab that closed was chosen by nobody.)
        var shown = tabRepeater.itemAt(currentIndex)
        if (index < 0 || (fromOpen && shown !== from && shown !== target)) {
            tabFade.active = false
            return
        }
        currentIndex = index
        if (drawn) tabFadeOut.restart()
        if (then) then()
    }
    Timer {
        id: tabFadeDrawTimer
        interval: 100
        onTriggered: tabsRoot._fadeSwitch(false)
    }
    NumberAnimation {
        id: tabFadeOut
        target: tabsRoot
        property: "_fadeLeft"
        from: 1; to: 0
        duration: Utils.tabFadeDuration
        easing.type: Easing.InOutQuad
        onFinished: tabFade.active = false
    }

    // Per-tab profile support
    property int _previousIndex: -1
    property bool _initialized: false
    property bool _isLoadingTabProfile: false
    property string defaultProfileString: ""
    property string _initialWorkDir: ""
    // Set by addTabForAgent for the next addTab(), which then neither selects
    // the new tab nor lets its terminal take the keyboard (the row's
    // openedInBackground). A tab somebody opened by hand is the one they want to
    // be in; a tab an AI opened must not pull them out of the one they are
    // typing in.
    property bool _appendInBackground: false
    // Also for the next addTab(): a name for the row, so a tab opened on request
    // can be followed while tabs are closed and reordered around it.
    property string _pendingOpenToken: ""
    property int _openTokenSerial: 0
    // And the tab's name: a tab an AI opened is titled after what runs in it,
    // so the person can tell a row of them apart.
    property string _pendingOpenTitle: ""
    // Tokens whose tab has been added. A waiter needs it to tell a tab still
    // queued behind another append from one that was added and is gone again --
    // which a command that exits at once can manage between two of its checks.
    property var _addedOpenTokens: ({})
    // Set by addTabForAgent for the next addTab(), and cleared by it, exactly as
    // _initialWorkDir is: the model row is what the new tab actually reads.
    property string _initialCommand: ""

    // Drag-to-reorder state.
    // _dragActive stays true through tabsModel.move() so onCurrentIndexChanged
    // skips profile save/load during reorder. _dragAnimating gates Behavior
    // animations — disabled before the move so transforms snap to 0 instantly.
    property bool _dragActive: false
    property bool _dragAnimating: false
    property int _dragSourceIndex: -1
    property int _dragSlot: -1       // insertion slot (0..count), not final index
    property real _dragGhostX: 0
    property real _dragTabWidth: 0
    property string _dragTabTitle: ""
    // Out of this window, carried (TabCarry): its place here stays empty.
    property bool _dragOut: false

    // Dark mode: by the luma of the window background. The title bar and the
    // tab sidebar's top bar follow it too.
    readonly property bool isDark: Utils.isDark(palette.window)

    // Tab bar theme (macOS Terminal style)
    readonly property color _tabContainerColor: isDark ? "#494C48" : "#E5E5E5"
    readonly property color _tabActiveColor:    isDark ? "#616460" : "#FFFFFF"
    readonly property color _tabHoverColor:     isDark ? "#525551" : "#DBDBDB"
    readonly property color _tabTextColor:      isDark ? "#E0E0E0" : "#333333"
    readonly property color _tabCloseColor:     isDark ? "#AAAAAA" : "#666666"
    readonly property color _tabSeparatorColor: isDark ? "#3A3C38" : "#D0D0D0"
    readonly property color _addBtnColor:       isDark ? "#1A1C19" : "#E5E5E5"
    readonly property color _addBtnHoverColor:  isDark ? "#2A2C28" : "#DBDBDB"
    readonly property color _addBtnShadowColor: isDark ? "#101210" : "#D5D5D5"
    readonly property color _addBtnTextColor:   isDark ? "#AAAAAA" : "#555555"

    property string _homeDir: typeof homeDir !== "undefined" ? homeDir : ""

    function shortDir(path) {
        if (!path || path === "") return ""
        if (_homeDir !== "") {
            if (path === _homeDir)
                return "~"
            if (path.indexOf(_homeDir + "/") === 0)
                return "~/" + path.substring(_homeDir.length + 1)
        }
        return path
    }

    // Build display title from tab state. Title format depends on context:
    //   Local:  dir | dir : appTitle | CustomName — dir [appTitle]
    //   Remote: user@host | user@host: remoteTitle | CustomName — user@host: remoteTitle
    // autoTitle is suppressed at shell prompts to avoid showing stale values from
    // a previous program (the terminal session retains the last escape-sequence title
    // even after the program exits, so onTitleChanged won't re-fire for the same value).
    function displayTitle(customTitle, autoTitle, currentDir, fgProcess, fgLabel) {
        var remote = isRemoteProcess(fgProcess)
        var shell = isShellProcess(fgProcess)
        var label = (fgLabel && fgLabel !== "") ? fgLabel : fgProcess
        var dir = remote ? "" : shortDir(currentDir)
        var title = (shell || !autoTitle) ? "" : autoTitle
        if (customTitle && customTitle !== "") {
            if (remote && title !== "")
                return customTitle + " \u2014 " + remoteTitle(label, title)
            if (remote)
                return customTitle + " \u2014 " + label
            var suffix = title !== "" ? " [" + title + "]" : ""
            if (dir !== "")
                return customTitle + " \u2014 " + dir + suffix
            return customTitle + suffix
        }
        if (remote) {
            if (title !== "")
                return remoteTitle(label, title)
            return label
        }
        if (title !== "") {
            if (dir !== "")
                return dir + " : " + title
            return title
        }
        if (dir !== "")
            return dir
        return "CRT Plus"
    }

    function remoteTitle(label, autoTitle) {
        // If autoTitle already contains the SSH label (e.g. shell set
        // "user@host: ~/path"), use it as-is to avoid redundancy.
        // Otherwise prefix with the label (e.g. "user@host: Claude Code").
        if (autoTitle.indexOf(label) !== -1)
            return autoTitle
        return label + ": " + autoTitle
    }

    function normalizeTitle(rawTitle) {
        if (rawTitle === undefined || rawTitle === null) {
            return ""
        }
        return String(rawTitle).trim()
    }

    /// A pane's automatic title: the tab strip's rule applied to that pane
    /// alone, without its tab's custom title. Its header shows it while the
    /// pane has no name, and the daemon is sent it for the pane's listing.
    function paneAutoTitle(title, currentDir, fgProcess, fgLabel) {
        return displayTitle("", normalizeTitle(title), currentDir, fgProcess, fgLabel)
    }

    readonly property var _shells: ["zsh", "bash", "fish", "sh", "tcsh", "csh", "ksh", "dash", "login"]
    function isShellProcess(name) {
        return _shells.indexOf(name) !== -1
    }

    // Remote processes: hide stale local currentDir, use escape-sequence title instead
    readonly property var _remoteProcesses: ["ssh", "mosh", "telnet", "rlogin"]
    function isRemoteProcess(name) {
        return _remoteProcesses.indexOf(name) !== -1
    }

    // Capture source tab state and enter drag mode.
    function _startDrag(sourceIndex) {
        _dragSourceIndex = sourceIndex
        _dragSlot = sourceIndex
        var item = tabButtonRepeater.itemAt(sourceIndex)
        _dragTabWidth = item ? item.width : 100
        var entry = tabsModel.get(sourceIndex)
        _dragTabTitle = displayTitle(entry.customTitle, entry.title, entry.currentDir,
                           entry.foregroundProcess, entry.foregroundProcessLabel)
        tabBar.currentIndex = sourceIndex
        _dragAnimating = true
        _dragActive = true
        // For Escape, as Move to does (startPaneMove): the pane shown takes
        // the keyboard as it comes to the front.
        dragKeys.forceActiveFocus()
        Qt.callLater(function() { if (_dragSourceIndex >= 0) dragKeys.forceActiveFocus() })
    }

    // Position ghost and find insertion slot by comparing mouse X to tab midpoints.
    // `at` is the pointer on the screen: out of this window, the tab is carried.
    // Nothing once the drag is called off (_cancelDrag).
    function _updateDrag(tabBarX, at) {
        if (_dragSourceIndex < 0) return
        _dragOut = tabCarry.follow(terminalWindow, tabIdAt(_dragSourceIndex), _dragTabTitle, at)
        if (_dragOut) {
            _dragSlot = _dragSourceIndex
            return
        }
        var ghostPos = tabBar.mapToItem(tabRow, tabBarX - _dragTabWidth / 2, 0)
        _dragGhostX = Math.max(0, Math.min(ghostPos.x, tabRow.width - _dragTabWidth))
        _dragSlot = _stripSlotAt(tabBarX)
    }

    function _stripSlotAt(tabBarX) {
        var slot = tabsModel.count
        for (var i = 0; i < tabsModel.count; i++) {
            var item = tabButtonRepeater.itemAt(i)
            if (!item) continue
            if (tabBarX < item.x + item.width / 2) {
                slot = i
                break
            }
        }
        return slot
    }

    /// The place here for a tab carried over this window (TabCarry), the
    /// pointer at `at` on the screen, over the sidebar or the strip; else -1.
    function slotAt(at) {
        var slot = sidebarLoader.item ? sidebarLoader.item.slotAt(at) : -1
        if (slot < 0 && tabRow.visible && tabRow.contains(tabRow.mapFromGlobal(at.x, at.y)))
            slot = _stripSlotAt(tabBar.mapFromGlobal(at.x, at.y).x)
        return slot
    }

    // Commit the reorder. Slot is an insertion point (0..count), so dropping
    // at slot == source or source+1 is a no-op (same position). For forward
    // moves (slot > source), subtract 1 because removing the source shifts
    // subsequent indices left. Called off (_cancelDrag), the release that
    // ends it moves nothing. Out of this window, where the tab is carried to
    // is not here (TabCarry.drop).
    function _endDrag() {
        var from = _dragSourceIndex
        var slot = _dragSlot
        if (from < 0) return

        _dragAnimating = false
        _dragSourceIndex = -1
        _dragSlot = -1
        if (dragKeys.activeFocus) terminalWindow.focusActivePaneLater()

        if (_dragOut) tabCarry.drop()
        else moveTab(from, (slot > from) ? slot - 1 : slot, tabBar)
        _dragOut = false
        _dragActive = false
    }

    // Call off the strip's drag, if one is going on: the tabs are no longer
    // where it found them, so its index and slot would name other tabs. The
    // buttons it shifted or hid are back at once and the ghost is gone; the
    // pointer's moves after it do nothing, and its release (_endDrag) moves
    // nothing and is no click.
    function _cancelDrag() {
        if (_dragSourceIndex < 0) return
        _dragAnimating = false
        _dragSourceIndex = -1
        _dragSlot = -1
        if (_dragOut) tabCarry.stop()
        _dragOut = false
        _dragActive = false
        if (dragKeys.activeFocus) terminalWindow.focusActivePaneLater()
    }
    // The keyboard, while the strip's drag goes on.
    Item {
        id: dragKeys
        Keys.onEscapePressed: tabsRoot._cancelDrag()
    }

    // A tab added or closed while the strip's drag goes on, or moved other
    // than through moveTab (which calls it off at tabMoving): the drag is
    // called off before the views take the change, which then goes as it
    // would with no drag, _dragActive no longer holding off the profile
    // switches of the selection changes it makes.
    Connections {
        target: tabsRoot._dragSourceIndex >= 0 ? tabsModel : null
        function onRowsAboutToBeInserted() { tabsRoot._cancelDrag() }
        function onRowsAboutToBeRemoved() { tabsRoot._cancelDrag() }
        function onRowsAboutToBeMoved() { tabsRoot._cancelDrag() }
        function onModelAboutToBeReset() { tabsRoot._cancelDrag() }
    }

    // A tab moving (moveTab): tabMoving while the tabs are still where they
    // were, tabMoved once they are in their new places. `by` is the view
    // whose drag moves it: the tab strip (tabBar), a TabSidebar, or none (a
    // paired device's move). Every other view of the tabs eases its items
    // from where they were into their new places, the moved tab's over the
    // others; the one dragged has its own drop.
    signal tabMoving(int from, int to, var by)
    signal tabMoved(int from, int to, var by)

    // Move the tab at `from` to `to`: where a drag on the tab strip or on a
    // card in the tab sidebar (TabSidebar) drops it, or where a remote client
    // asks (a tab dragged on a paired device). `by` is the view dragged, if
    // any (tabMoving). False when there is nothing to move.
    //
    // The tab shown stays shown, its index moving with it, worked out before
    // the move: tabsModel.move() moves tabBar.currentIndex along with that
    // tab's button itself, through intermediate values. _dragActive is raised
    // around it, or onCurrentIndexChanged would save and load profiles for
    // tabs the user never selected.
    //
    // broadcastAllTabMetadata() then re-stamps tabIndex on every leaf of every
    // tab and pushes the corrected layout back out. All panes of a tab share
    // one tabIndex, so a split tab travels as a unit.
    function moveTab(from, to, by) {
        if (from < 0 || from >= tabsModel.count) return false
        var dest = Math.max(0, Math.min(tabsModel.count - 1, to))
        if (dest === from) return false
        var shown = _indexAfterMove(tabBar.currentIndex, from, dest)
        tabMoving(from, dest, by)
        _dragActive = true
        tabsModel.move(from, dest, 1)
        tabBar.currentIndex = shown
        _previousIndex = shown
        _dragActive = false
        broadcastAllTabMetadata()
        tabMoved(from, dest, by)
        return true
    }

    // The tab strip's buttons, a tab moved by other than the strip's own
    // drag: each eases from where it is drawn into its new place. Where they
    // were while the tab moves. A drag of the strip's own going on is called
    // off (_cancelDrag), here, before moveTab raises _dragActive for its
    // move: the buttons it shifted ease from where it shifted them, and the
    // one it holds from where its ghost is, over the others as the moved
    // tab's is.
    property var _stripWas: null
    onTabMoving: function(from, to, by) {
        _stripWas = null
        if (by === tabBar) return
        if (tabRow.visible) {
            var was = []
            for (var i = 0; i < tabButtonRepeater.count; i++) {
                var b = tabButtonRepeater.itemAt(i)
                if (!b) continue
                var x = i === _dragSourceIndex ? tabRow.mapToItem(b.parent, _dragGhostX, 0).x
                                               : b.mapToItem(b.parent, 0, 0).x
                was.push({ button: b, x: x, over: i === from || i === _dragSourceIndex })
            }
            _stripWas = was
        }
        _cancelDrag()
    }
    onTabMoved: function(from, to, by) {
        var was = _stripWas
        _stripWas = null
        if (!was) return
        // Laid out now, the buttons in their new places: until the tab
        // bar's list (the Fusion style's ListView) is, each is where it was.
        tabBar.contentItem.forceLayout()
        for (var i = 0; i < was.length; i++)
            was[i].button._slideFrom(was[i].x - was[i].button.x, was[i].over)
    }

    // A tab reorder requested by a remote client. `from` is the tab's current
    // index, `to` the requested one.
    function applyRemoteTabMove(from, to) {
        moveTab(from, to)
    }

    // Where an untouched index lands after moving `from` -> `to`.
    function _indexAfterMove(idx, from, to) {
        if (idx === from) return to
        if (from < to && idx > from && idx <= to) return idx - 1
        if (from > to && idx >= to && idx < from) return idx + 1
        return idx
    }

    // Refuse the close of `leaves`, the pane of `sessionId` or with `wholeTab`
    // its tab, that the AI tool of session `tool` asked for, when it may close
    // none (appRoot.aiMayClose) or is an Orchestrator that did not open every
    // one of them itself (rule 8 of Orchestrator.js, kept here). True once
    // refused. The daemon judged it before sending it here, but the person may
    // have ended the mark, taken the pane back or turned the switch off since.
    function _refuseClose(leaves, tool, sessionId, wholeTab) {
        if (!tool) return false
        if (!appRoot.aiMayClose(tool))
            sessionManager.refuseCloseNotAllowed(sessionId, wholeTab)
        else if (appRoot.isOrchestrator(tool) && !leaves.every(function(l) { return openedByTool(l, tool) }))
            sessionManager.refuseCloseNotOpened(sessionId, wholeTab)
        else
            return false
        return true
    }

    // Close the whole tab one of whose panes holds `sessionId`. Found by the
    // session, not by position: positions shift as tabs close, and a close that
    // arrives before the new ones would take the wrong tab.
    //
    // Nobody is asked here, so whoever wants the close, a person on a paired
    // device (`fromDevice`) or an AI tool, a file pane's changes not saved are
    // never thrown away with the tab: it stays open. `tool`: the AI tool's
    // session, when the daemon says it (_refuseClose).
    function closeTabBySessionId(sessionId, fromDevice, tool) {
        if (!sessionId || sessionId.length === 0) return
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++) {
                if (leaves[j].terminal && leaves[j].terminal.sessionId === sessionId) {
                    if (_refuseClose(leaves, tool, sessionId, true)) return
                    if (leaves.some(function(l) { return !!l.fileView && l.fileView.modified })) {
                        // Only an AI tool waits for an answer.
                        if (!fromDevice) sessionManager.refuseCloseUnsaved(sessionId)
                        return
                    }
                    closeTab(i, true)       // asked for by a client allowed to: no prompt
                    return
                }
            }
        }
    }

    // Close the single pane owning `sessionId`. Walks the same tab -> leaves
    // structure broadcastAllTabMetadata() uses, so it sees exactly the panes the
    // remote was shown.
    //
    // If the pane is the tab's ONLY leaf there is nothing to collapse into, so
    // this closes the tab -- matching SplitPane.closeFocusedPane() in the same
    // situation rather than leaving an empty tab behind.
    //
    // `fromDevice`: a person asked on a paired device and confirmed there;
    // otherwise an AI tool did, or a daemon that does not say who asks. `tool`:
    // as closeTabBySessionId's.
    function closePaneBySessionId(sessionId, fromDevice, tool) {
        if (!sessionId || sessionId.length === 0) return
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++) {
                var term = leaves[j].terminal
                if (!term) continue
                if (term.sessionId !== sessionId) continue
                // Only reached from CLOSE_PANE: a paired device's, confirmed
                // there, or an AI tool's, judged by the daemon.
                if (_refuseClose([leaves[j]], tool, sessionId, false)) return
                if (leaves.length === 1) {
                    // The pane is its tab and closes as its tab, but an AI tool
                    // never closes the last tab of the last window: the daemon
                    // refuses that tab to one only when it sees the pane alone, and
                    // it can still see a split whose other pane the app has closed.
                    // A daemon that says who asks is told, so the tool hears
                    // LAST_WINDOW rather than UNKNOWN.
                    if (!fromDevice && tabsModel.count <= 1 && appRoot.windows.length <= 1) {
                        sessionManager.refusePaneClose(sessionId)
                        return
                    }
                    closeTab(i, true)
                } else if (leaves[j].parentSplitPane) {
                    // Kept for Reopen Closed Tab, as a tab closed from here is.
                    rememberClosedPane(leaves[j])
                    // The session is destroyed, so its note goes with it --
                    // BEFORE removeChild, while the daemon can still resolve it.
                    leaves[j].deleteLeafNotes()
                    leaves[j].parentSplitPane.removeChild(leaves[j], false, /*keepFocus=*/true)
                    broadcastAllTabMetadata()
                }
                return
            }
        }
    }

    // Detach the pane owning `sessionId` into a tab of its own.
    //
    // The pane is only a VIEW; the PTY lives in the daemon. So this does not move
    // any QML item -- it drops the local view (keeping the session alive) and
    // builds a fresh one in a new tab bound to the same uuid, reusing the exact
    // path session restore uses. Reparenting the live terminal was rejected:
    // SplitPane goes out of its way to avoid it because moving a
    // QQuickPaintedItem + ShaderEffect chain corrupts rendering (see the
    // _terminalWrapper comment there).
    //
    // Order matters. The old view is removed BEFORE the new one attaches so the
    // session is never bound to two local views at once, which would leave the
    // daemon's local-client size ownership contested.
    function detachPaneToNewTab(sessionId) {
        if (!sessionId || sessionId.length === 0) return false
        // One change to the tabs at a time (see _appending), and a detach is one
        // until its pane has landed: _pendingDetach holds the only copy of the
        // pane it took, which another detach would replace.
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() { detachPaneToNewTab(sessionId) }])
            return true
        }

        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane) continue
            var leaves = rootPane.allLeaves()
            if (leaves.length < 2) continue      // a lone pane IS its tab already
            for (var j = 0; j < leaves.length; j++) {
                var leaf = leaves[j]
                var term = leaf.terminal
                if (!term || term.sessionId !== sessionId) continue
                if (!leaf.parentSplitPane) return false

                // Serialize with the SAME function persistence uses, so the new
                // pane gets the session id, profile, geometry and created-at that
                // a restored one would.
                var node = leaf.captureSplitTree()
                if (!node || !node.sessionId || node.sessionId.length === 0) return false
                var profile = node.profileString || tabsModel.get(i).profileString || defaultProfileString
                var profIndex = (node.profileIndex !== undefined) ? node.profileIndex : 0
                // The pane's name becomes the new tab's name, and leaves the
                // pane: a lone pane keeping it too would bring it back as a
                // pane name the next time that tab is split.
                var title = node.paneName || ""
                delete node.paneName

                // A new tab, so a new tab id: the source tab keeps its own. The
                // pane's note becomes the new tab's note (TAB_ADOPT, below).
                var tabId = appRoot.mintUuid()
                var sources = _savedNoteSources(node)

                // Drop the local view, keep the daemon session running.
                leaf.parentSplitPane.removeChild(leaf, /*keepSessions=*/true)

                // Suppress the new tab's AUTOMATIC shell creation for the same
                // reason restoreTabs() does. Without it the delegate's
                //   isLeaf && !terminal && !_skipAutoCreate && !_restoreMode
                // arm (SplitPane) spawns a fresh session the moment the Repeater
                // materialises the tab, and the deferred restoreFromTree below
                // then binds the DETACHED session over the top -- leaving the
                // auto-created one orphaned. Cleared in the timer, on every path.
                terminalWindow._restoreMode = true
                // Appending moves currentIndex to the new tab. That is the code
                // placing the detached pane, not the user reading it -- without
                // this the destination tab's restored badge is cleared on arrival.
                _structuralSelection = true
                // Held until the pane has landed, its attach's nested event loop
                // included: _detachTimer lets it go.
                _appending = true
                tabsModel.append({
                    title: "", customTitle: title,
                    currentDir: "", foregroundProcess: "", foregroundProcessLabel: "",
                    badgeCount: 0, remoteControlled: false, hasNote: false, noteUnsaved: false, initialWorkDir: "",
                    initialCommand: "", openedInBackground: false, openToken: "",
                    profileString: profile, profileIndex: profIndex,
                    autoAnswer: tabsModel.get(i).autoAnswer || "inherit",
                    tabUuid: tabId
                })
                _pendingDetach = { tabId: tabId, node: node, title: title, sources: sources }
                // Saved BEFORE the note moves, with the pane in its new tab and
                // the note's sources (see captureState). Once TAB_ADOPT is done,
                // the note is the new tab's, and the pane's own is gone: a crash
                // with the old layout saved would bring the pane back in its old
                // tab, and no tab or pane would show the note. From this layout
                // the next launch builds the new tab and sends the adoption
                // again, which does nothing once it is done.
                appRoot.saveSessionState()
                // Before the pane's restore (the timer) can send a note
                // migration of its own.
                sessionManager.adoptTabNote(tabId, sources)
                _detachTimer.start()
                return true
            }
        }
        return false
    }

    property var _pendingDetach: null

    // The Repeater materializes the new tab's delegate on the next event-loop
    // turn, so the attach has to wait for it -- the same two-stage shape
    // restoreTabs() uses.
    Timer {
        id: _detachTimer
        interval: 0; repeat: false
        onTriggered: {
            if (!_pendingDetach) return
            var d = _pendingDetach
            // By its tab id: a tab before it can have closed since the detach.
            var index = rowForTabUuid(d.tabId)
            var pane = index >= 0 ? tabRepeater.itemAt(index) : null
            if (!pane) {
                _pendingDetach = null
                terminalWindow._restoreMode = false   // never leave it latched
                _appending = false
                _runAfterAppend()
                return
            }
            // Select the tab BEFORE building its pane. The delegate's
            //   shouldHaveFocus: terminalWindow.active && StackLayout.isCurrentItem
            // is what _restoreLeaf reads for autoFocusOnStart, so restoring into a
            // tab that is not yet current produced a pane that never took keyboard
            // focus -- the tab looked selected while typing went elsewhere.
            // restoreTabs() orders it this way for the same reason.
            tabBar.currentIndex = index
            _previousIndex = index

            try {
                pane.restoreFromTree(d.node, {
                    tabIndex: index,
                    windowId: windowId,
                    customTitle: d.title || "",
                    customWindowTitle: customWindowTitle
                })
            } finally {
                // A save until here takes the pane from the detach (captureState):
                // while it attaches it has no session id yet. Nothing changed the
                // tabs meanwhile: that waited in _afterAppend, and runs below.
                _pendingDetach = null
                _appending = false
            }
            terminalWindow._restoreMode = false
            // The detached pane has landed and restored its badge. Selection is
            // the user's own again from here.
            _structuralSelection = false
            // Membership changed in BOTH tabs: recompute so neither the source
            // tab keeps a badge for a session it no longer holds, nor the new tab
            // misses the one it just received.
            _updateTotalBadge()
            broadcastAllTabMetadata()
            refreshAllAutoAnswer()
            // Saved again, now with the pane as built and its scrollback; the
            // layout is the one detachPaneToNewTab saved. The size the pane
            // saves and its scrollback come from this same moment, before the
            // pane takes its new tab's width (below); a restore that needs that
            // scrollback rewraps it to the width the pane then has.
            appRoot.saveSessionState()
            // Reassert focus once the new pane has settled, exactly as restore
            // does -- the terminal is created during restoreFromTree and is not
            // ready to accept focus synchronously.
            _focusActiveTabTimer.start()

            // Re-run the layout repair once the new tab has actually been laid
            // out. The pane attaches while the tab is still sized as it was inside
            // the split, so the one-shot repair syncs the PTY to the OLD width and
            // then disarms itself -- leaving the detached view locked narrow
            // instead of filling the window.
            Qt.callLater(function() {
                var row = rowForTabUuid(d.tabId)
                var p2 = row >= 0 ? tabRepeater.itemAt(row) : null
                if (!p2) return
                var ls = p2.allLeaves()
                for (var k = 0; k < ls.length; k++)
                    if (ls[k].terminal)
                        ls[k].terminal.forceLayoutResync()
            })
            _runAfterAppend()
        }
    }

    function addTabWithWorkDir(workDir) {
        _initialWorkDir = workDir || ""
        addTab()
    }

    /// Is one of these tabs running that daemon session?
    function hasSession(sessionId) {
        return sessionId ? _tabIndexForSession(sessionId) >= 0 : false
    }

    /// The panes of the tab at `index` handed over to an AI tool, as
    /// [{ id, ownerTitle }] in pane order: each terminal that `handovers`,
    /// the daemon's list (sessionManager.handovers), names, and each browser,
    /// simulator, Android or file pane its header marks, as SplitPane.handedOver
    /// gives them. `paneCount` is the tab repeater's count, passed so that
    /// a binding calling this is read again once the tab's panes exist; the
    /// panes, their terminals and session ids are read here, so the binding
    /// follows those as well.
    function handedOverPanes(index, handovers, paneCount) {
        var out = []
        if (!handovers || index < 0 || index >= paneCount) return out
        var rootPane = tabRepeater.itemAt(index)
        if (!rootPane) return out
        var leaves = rootPane.allLeaves()
        for (var j = 0; j < leaves.length; j++) {
            if (leaves[j].browser || leaves[j].simulator || leaves[j].android || leaves[j].fileView) {
                out = out.concat(leaves[j].handedOver)
                continue
            }
            var t = leaves[j].terminal
            var id = t ? t.sessionId : ""
            if (id && handovers[id] !== undefined)
                out.push({ id: id, ownerTitle: handovers[id] })
        }
        return out
    }

    /// What the handed-over marker of a pane, or of a tab with these panes,
    /// says.
    function handoverTooltip(panes) {
        if (!panes || panes.length === 0) return ""
        var owner = panes[0].ownerTitle
        return (owner !== "" ? "Handed over to \"" + owner + "\"."
                             : "Handed over to an AI tool in another tab.")
               + " Click to take " + (panes.length > 1 ? "them" : "it") + " back."
    }

    /// A click on the handed-over marker `glyph`: its menu, under it, to take
    /// these panes (handedOverPanes) back.
    function openHandoverMenu(glyph, panes) {
        handoverMenu.panes = panes.map(function(pane) { return pane.id })
        handoverMenu.popup(glyph, 0, glyph.height + 4)
    }

    /// The tab's context menu, for the tab at `index`: the tab strip's and the
    /// sidebar's.
    function popupTabContextMenu(index) {
        if (index < 0 || index >= tabsModel.count) return
        tabContextMenu.tabIndex = index
        tabContextMenu.hasCustomTitle = (tabsModel.get(index).customTitle !== "")
        // By their ids, as they are now: the menu can stay open while tabs move.
        tabContextMenu.handedOver = handedOverPanes(index, sessionManager.handovers, tabRepeater.count).map(
            function(pane) { return pane.id })
        var menuRoot = tabRepeater.itemAt(index)
        tabContextMenu.splitTab = !!menuRoot && menuRoot.allLeaves().length > 1
        tabContextMenu.popup()
    }

    /// Take these panes back from the AI tools they are handed to, each as
    /// SplitPane.handedOver names it: a terminal by its session, which is the
    /// person's once the daemon's next list says so, any other by its own id,
    /// which is at once.
    function takeBackFromAI(ids) {
        for (var i = 0; i < ids.length; i++) {
            var found = appRoot.dashboardLeaf(ids[i]), leaf = found ? found.leaf : null
            var page = leaf ? leaf.browser || leaf.simulator || leaf.android || leaf.fileView : null
            if (page) appRoot.takeBackPage(page)
            else sessionManager.takeBackTab(ids[i])
        }
    }

    /// Open a tab named `title` (empty lets it name itself) running `command`
    /// (empty for a plain shell), and call `done(sessionId, gone, tabId)` once
    /// the daemon has given the new tab a session id.
    ///
    /// The id cannot be returned: it arrives with CREATE_OK, after the tab has
    /// been built and its PTY created. `done` gets ("", false, "") when none
    /// turns up within _sessionWaitMs -- the tab is open but cannot be named --
    /// and ("", true, "") when the tab is gone before it had one, such as a
    /// command that exits at once.
    ///
    /// Returns false without opening anything while the window is rearranging
    /// panes: a row appended then would get no terminal at all (see the
    /// _restoreMode guard in SplitPane's leaf auto-create), which is a blank tab
    /// nobody asked for.
    ///
    /// `inFront`: the tab is selected and its terminal takes the keyboard, as
    /// for a tab the person opened. Without it the tab opens behind, as an AI
    /// tool's must.
    function addTabForAgent(workDir, command, title, done, inFront) {
        if (terminalWindow._restoreMode)
            return false
        var token = "open-" + (++_openTokenSerial)
        _initialWorkDir = workDir || ""
        _initialCommand = command || ""
        _appendInBackground = !inFront
        _pendingOpenToken = token
        _pendingOpenTitle = title || ""
        addTab()
        var waiter = _sessionWaiter.createObject(tabsRoot, { token: token, done: done })
        waiter.start()
        return true
    }

    /// Whether the AI tool of session `tool` opened the pane `leaf` itself and
    /// still has it: not one the person, or another tool, handed over to it.
    function openedByTool(leaf, tool) {
        if (!tool) return false
        if (leaf.terminal) return sessionManager.openedByItself(tool, leaf.terminal.getDaemonSessionId())
        var shown = leaf.browser || leaf.simulator || leaf.android || leaf.fileView
        return !!shown && shown.openedBy === tool && !shown.handedOver
    }
    /// How many panes of this window that is.
    function panesOpenedByTool(tool) {
        var count = 0
        for (var i = 0; i < tabRepeater.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (rootPane && rootPane._alive)
                count += rootPane.allLeaves().filter(function(l) { return openedByTool(l, tool) }).length
        }
        return count
    }

    /// Where a new pane of the AI tool of session `tool` goes, as { leaf,
    /// below }: the pane to split, and whether under it or to its right; or
    /// { outcome } with no leaf, "limit" when the tool has as many panes open
    /// as it may (main.qml orchestratorAtLimit), or "no room". `leaf` is the
    /// pane the tool named, or its own. `place`: "right" or "down", the side it
    /// named; "side", the better side of `leaf`; or "any", when it named no
    /// pane either: `leaf`, or a pane of the same tab it opened itself, never
    /// the person's. `shape`: the width of the device the new pane shows to its
    /// height, 0 for none. The choice is PaneSpot.js's; a tab's only pane is
    /// split whatever room it has.
    function _spotForAgent(leaf, place, tool, shape) {
        if (appRoot.orchestratorAtLimit(tool)) return { outcome: "limit" }
        if (place === "right" || place === "down") return { leaf: leaf, below: place === "down" }
        var rootPane = leaf._rootPane(), leaves = rootPane.allLeaves(), cell = _cellOf(leaf.terminal)
        var room = _roomsOf(rootPane, leaf)
        if (place === "side" || rootPane.isLeaf)
            return { leaf: leaf, below: PaneSpot.side(room(leaf), shape, cell, rootPane.isLeaf).below }
        var mine = leaves.filter(function(l) { return l === leaf || (openedByTool(l, tool) && !l._splitting) })
        var at = PaneSpot.pick(mine.map(room), shape, cell)
        return at ? { leaf: mine[at.index], below: at.below } : { outcome: "no room" }
    }

    // A character of `terminal`, for the panes too that have none; a usual one
    // before the terminal has a size, or with no terminal.
    function _cellOf(terminal) {
        var grid = terminal ? terminal.grid() : null
        return grid && grid.inView > 1 && grid.rows > 1
               ? { w: terminal.width / grid.inView, h: terminal.height / grid.rows } : { w: 8, h: 17 }
    }
    // A pane of `rootPane` as PaneSpot.js takes it, `own` being the asking
    // tool's, or null: a function of the pane.
    function _roomsOf(rootPane, own) {
        var leaves = rootPane.allLeaves(), shares = paneShares(rootPane)
        return function(l) {
            var share = shares[leaves.indexOf(l)], device = l.simulator || l.android
            return { w: share.w * rootPane.width, h: share.h * rootPane.height, own: l === own,
                     shape: device ? device.screenShape || PaneSpot.PHONE : 0 }
        }
    }
    /// A new terminal pane for the person in the tab `tabId`, where an AI
    /// tool's goes that names no place, but any pane may be split; with room
    /// in none, the largest is. False when the tab is not here.
    function addPaneTo(tabId) {
        var index = -1
        for (var i = 0; i < tabsModel.count && index < 0; i++) if (tabIdAt(i) === tabId) index = i
        var rootPane = index >= 0 && tabId ? tabRepeater.itemAt(index) : null
        if (!rootPane) return false
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() { addPaneTo(tabId) }])
            return true
        }
        var free = rootPane.allLeaves().filter(function(l) { return l._alive && !l._splitting })
        if (terminalWindow._restoreMode || !rootPane._alive || free.length === 0) return true
        var rooms = free.map(_roomsOf(rootPane, null))
        var withTerminal = free.filter(function(l) { return !!l.terminal })[0]
        var cell = _cellOf(withTerminal ? withTerminal.terminal : null)
        var at = rootPane.isLeaf ? null : PaneSpot.pick(rooms, 0, cell)
        if (!at) {
            var largest = PaneSpot.largest(rooms)
            at = { index: largest, below: PaneSpot.side(rooms[largest], 0, cell, rootPane.isLeaf).below }
        }
        _appending = true
        try {
            free[at.index].split(at.below ? Qt.Vertical : Qt.Horizontal)
        } finally {
            _appending = false
        }
        broadcastAllTabMetadata()
        _runAfterAppend()
        return true
    }

    /// Split the pane running `paneSessionId` for an AI tool, the new pane
    /// where `place` says (_spotForAgent), named `name` (empty: automatic), in
    /// `folder` and running `command` (empty: a split's defaults). The focus
    /// stays where it is. `expectedTabId`: the tab the daemon judged the split
    /// in (CAP2_APP_TAB_CHECK), or empty when there is nothing to check.
    /// `tool`: the AI tool's session, or empty for the person's own split.
    /// Calls `answer(outcome, sessionId, tabId)` once: "ok" with the new pane's
    /// session id and its tab's id, "tab changed" when the pane is no longer in
    /// that tab, "refused" when no pane of this window runs that session or it
    /// cannot be split now, "limit" and "no room" (_spotForAgent), "failed"
    /// when the split gave no pane or the pane went before it had a session id,
    /// and "unknown" when no id came within _sessionWaitMs. `focusNew`: the new
    /// pane takes the focus instead, as for a split the person made.
    function splitPaneForAgent(paneSessionId, place, folder, command, name, answer, expectedTabId, tool, focusNew) {
        // One change to the tabs at a time, as for appends (see _appending): a
        // split also builds a terminal that waits for its session in a nested
        // event loop.
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() {
                splitPaneForAgent(paneSessionId, place, folder, command, name, answer, expectedTabId, tool, focusNew)
            }])
            return
        }
        var leaf = _leafOfTerminal(_terminalForSession(paneSessionId))
        // The tab is checked here, as the split is carried out -- a request that
        // waited for an append may find its pane detached to a tab of its own by
        // then -- and before anything of this window's own refuses the split.
        // A pane is in this window's tabs only, so its tab is here if anywhere.
        if (leaf && expectedTabId && tabIdOfSession(paneSessionId) !== expectedTabId) {
            answer("tab changed", "", "")
            return
        }
        if (terminalWindow._restoreMode || !leaf || !leaf.isLeaf || !leaf.terminal || leaf._splitting) {
            answer("refused", "", "")
            return
        }
        var spot = _spotForAgent(leaf, place, tool, 0)
        if (!spot.leaf) {
            answer(spot.outcome, "", "")
            return
        }
        var props = { paneName: name || "", autoFocusOnStart: !!focusNew }
        if (folder) props.initialWorkDir = folder
        if (command) {
            var shell = shellPropsForCommand(command)
            props.shellCommand = shell.shellCommand
            props.shellArgs = shell.shellArgs
        }
        var made = null
        _appending = true
        try {
            made = spot.leaf.split(spot.below ? Qt.Vertical : Qt.Horizontal, props, !focusNew)
        } finally {
            _appending = false
        }
        if (!made || !made.terminal) {
            answer("failed", "", "")
        } else {
            broadcastAllTabMetadata()
            var waiter = _sessionWaiter.createObject(tabsRoot, {
                forPane: true, paneTerminal: made.terminal,
                done: function(id, gone, tabId) {
                    // Both ids or neither: the pane is named by the pair.
                    answer(id && tabId ? "ok" : (gone ? "failed" : "unknown"),
                           id && tabId ? id : "", id && tabId ? tabId : "")
                }
            })
            waiter.start()
        }
        _runAfterAppend()
    }

    /// Split the pane running `paneSessionId` for an AI tool with a browser
    /// pane opening `url`, where `place` says (_spotForAgent). The page is
    /// `openedBy`'s, that tool's session, and the `openedOrder`th an AI tool
    /// opened. The focus stays where it is. Calls `done(outcome, page, tabId)`
    /// once: "ok" with the new page and its tab's id, "no pane" when no pane of
    /// this window runs that session, "refused" when it cannot be split now,
    /// "limit" and "no room" (_spotForAgent), and "failed" when the split gave
    /// no page. A page waits for nothing, but the split still takes its turn
    /// after an append, as splitPaneForAgent's does: the tabs are not changed
    /// while one is being built.
    function splitBrowserForAgent(paneSessionId, place, url, openedBy, openedOrder, done) {
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() {
                splitBrowserForAgent(paneSessionId, place, url, openedBy, openedOrder, done)
            }])
            return
        }
        var leaf = _leafOfTerminal(_terminalForSession(paneSessionId))
        if (!leaf) {
            done("no pane", null, "")
            return
        }
        if (terminalWindow._restoreMode || !leaf.isLeaf || leaf._splitting) {
            done("refused", null, "")
            return
        }
        var spot = _spotForAgent(leaf, place, openedBy, 0)
        if (!spot.leaf) {
            done(spot.outcome, null, "")
            return
        }
        var made = spot.leaf.split(spot.below ? Qt.Vertical : Qt.Horizontal,
                                   { paneKind: "browser", url: url, openedBy: openedBy, openedOrder: openedOrder }, true)
        if (!made || !made.browser) {
            done("failed", null, "")
            return
        }
        // A field the page focuses as it loads leaves the keyboard where it is.
        if (openedBy) made.browser.noteUse()
        broadcastAllTabMetadata()
        done("ok", made.browser, tabIdOfSession(paneSessionId) || "")
    }

    /// Split the pane running `paneSessionId` for an AI tool with a simulator
    /// pane showing device `udid`, booted if it is shut down, where `place`
    /// says (_spotForAgent). The pane is `openedBy`'s, that tool's session, and the
    /// `openedOrder`th simulator pane an AI tool opened. Calls
    /// `done(outcome, simulator, tabId)` once, as splitBrowserForAgent does,
    /// `simulator` the new pane's simulatorComponent item.
    function splitSimulatorForAgent(paneSessionId, place, udid, openedBy, openedOrder, done) {
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() {
                splitSimulatorForAgent(paneSessionId, place, udid, openedBy, openedOrder, done)
            }])
            return
        }
        var leaf = _leafOfTerminal(_terminalForSession(paneSessionId))
        if (!leaf) {
            done("no pane", null, "")
            return
        }
        if (terminalWindow._restoreMode || !leaf.isLeaf || leaf._splitting) {
            done("refused", null, "")
            return
        }
        // By its kind: whether one that folds is open is known once it is shown.
        var device = simulatorDevices.devices.find(function(d) { return d.udid === udid })
        var spot = _spotForAgent(leaf, place, openedBy, device && !device.handheld ? PaneSpot.TABLET : PaneSpot.PHONE)
        if (!spot.leaf) {
            done(spot.outcome, null, "")
            return
        }
        var made = spot.leaf.split(spot.below ? Qt.Vertical : Qt.Horizontal,
                                   { paneKind: "simulator", udid: udid, openedBy: openedBy, openedOrder: openedOrder },
                                   true)
        if (!made || !made.simulator) {
            done("failed", null, "")
            return
        }
        broadcastAllTabMetadata()
        done("ok", made.simulator, tabIdOfSession(paneSessionId) || "")
    }

    /// Split the pane running `paneSessionId` for an AI tool with an Android
    /// pane showing AVD `avd`, its emulator booted if none runs it, where
    /// `place` says, as splitSimulatorForAgent splits it with a simulator
    /// pane: the same simulator tools act in both. Calls `done(outcome,
    /// android, tabId)` once, `android` the new pane's androidComponent item.
    function splitAndroidForAgent(paneSessionId, place, avd, openedBy, openedOrder, done) {
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() {
                splitAndroidForAgent(paneSessionId, place, avd, openedBy, openedOrder, done)
            }])
            return
        }
        var leaf = _leafOfTerminal(_terminalForSession(paneSessionId))
        if (!leaf) {
            done("no pane", null, "")
            return
        }
        if (terminalWindow._restoreMode || !leaf.isLeaf || leaf._splitting) {
            done("refused", null, "")
            return
        }
        var device = androidEmulators.devices.find(function(d) { return d.name === avd })
        var spot = _spotForAgent(leaf, place, openedBy, device && device.shape > 0 ? device.shape : PaneSpot.PHONE)
        if (!spot.leaf) {
            done(spot.outcome, null, "")
            return
        }
        var made = spot.leaf.split(spot.below ? Qt.Vertical : Qt.Horizontal,
                                   { paneKind: "android", avd: avd, openedBy: openedBy, openedOrder: openedOrder }, true)
        if (!made || !made.android) {
            done("failed", null, "")
            return
        }
        broadcastAllTabMetadata()
        done("ok", made.android, tabIdOfSession(paneSessionId) || "")
    }

    /// Open `url` for the pane running `paneSessionId` as a click on a link
    /// in its terminal does (SplitPane._openWebLink): a sign-in page an AI
    /// tool running there opened. The page is the person's. Calls
    /// `done(outcome)` once: "ok", "no pane", "late" or "failed". Takes its
    /// turn after an append, as splitBrowserForAgent does, and shows nothing
    /// once Date.now() is past `deadline` ("late"): the tool is then told it
    /// timed out, and opens the page in the default browser itself.
    function openLinkForAgent(paneSessionId, url, deadline, done) {
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() { openLinkForAgent(paneSessionId, url, deadline, done) }])
            return
        }
        if (Date.now() > deadline) {
            done("late")
            return
        }
        var leaf = _leafOfTerminal(_terminalForSession(paneSessionId))
        if (!leaf || !leaf._alive) {
            done("no pane")
            return
        }
        done(leaf._openWebLink(url) ? "ok" : "failed")
    }

    /// Every browser pane of this window's tabs, in tab and pane order, as
    /// [{ leaf, tabIndex, leafCount }]: its SplitPane, its tab's row, and how
    /// many panes that tab has. None of a tab closing now, and none of a pane
    /// closing.
    function _browserLeaves() {
        var out = []
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane || !rootPane._alive) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++)
                if (leaves[j].isBrowser && leaves[j].browser && leaves[j]._alive)
                    out.push({ leaf: leaves[j], tabIndex: i, leafCount: leaves.length })
        }
        return out
    }

    /// Every browser pane of this window's tabs, in tab and pane order, as
    /// [{ page, tabId }]: for AI tools and remote clients (main.qml
    /// _browserPanes).
    function browserPanes() {
        return _browserLeaves().map(function(found) {
            return { page: found.leaf.browser, tabId: tabsModel.get(found.tabIndex).tabUuid || "" }
        })
    }

    /// Every simulator pane of this window's tabs, in tab and pane order, as
    /// _browserLeaves gives the browser panes.
    function _simulatorLeaves() {
        var out = []
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane || !rootPane._alive) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++)
                if (leaves[j].isSimulator && leaves[j].simulator && leaves[j]._alive)
                    out.push({ leaf: leaves[j], tabIndex: i, leafCount: leaves.length })
        }
        return out
    }

    /// The simulator panes' simulatorComponent items (SplitPane) of this
    /// window's tabs, for main.qml shutDownSimulatorUnlessShown; none of a
    /// tab or a pane being closed.
    function simulatorPanes() {
        return _simulatorLeaves().map(function(found) { return found.leaf.simulator })
    }

    /// The Android panes' androidComponent items (SplitPane) of this
    /// window's tabs, for main.qml shutDownAndroidUnlessShown; none of a
    /// tab or a pane being closed.
    function androidPanes() {
        var out = []
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane || !rootPane._alive) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++)
                if (leaves[j].isAndroid && leaves[j].android && leaves[j]._alive)
                    out.push(leaves[j].android)
        }
        return out
    }

    /// Every simulator and Android pane of this window's tabs, in tab and
    /// pane order, as _simulatorLeaves gives the simulator panes, each with
    /// `item`, its simulatorComponent or androidComponent item: the panes AI
    /// tools' simulator tools act in (SimulatorTools.js).
    function _agentDeviceLeaves() {
        var out = []
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane || !rootPane._alive) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++) {
                var leaf = leaves[j]
                var item = leaf.isSimulator ? leaf.simulator : leaf.isAndroid ? leaf.android : null
                if (item && leaf._alive)
                    out.push({ leaf: leaf, tabIndex: i, leafCount: leaves.length, item: item })
            }
        }
        return out
    }

    /// Those panes as [{ simulator, tabId }], `simulator` each one's
    /// simulatorComponent or androidComponent item, with the id of its tab:
    /// for AI tools (main.qml _simulatorPanes).
    function simulatorPanesWithTabs() {
        return _agentDeviceLeaves().map(function(found) {
            return { simulator: found.item, tabId: tabsModel.get(found.tabIndex).tabUuid || "" }
        })
    }

    /// Close the browser pane showing `page` for an AI tool, as
    /// closePaneBySessionId closes a terminal pane for one: the only pane of
    /// a tab closes as its tab, but never the last tab of the last window.
    /// Calls `done(outcome)` once: "pane", "tab", "last window", or "gone"
    /// when no pane of this window shows the page now. Takes its turn after
    /// an append, as splitBrowserForAgent does.
    function closeBrowserForAgent(page, done) {
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() { closeBrowserForAgent(page, done) }])
            return
        }
        var found = page ? _browserLeaves().filter(function(b) { return b.leaf.browser === page })[0] : null
        if (!found) {
            done("gone")
            return
        }
        var leaf = found.leaf
        if (found.leafCount === 1) {
            if (tabsModel.count <= 1 && appRoot.windows.length <= 1) {
                done("last window")
                return
            }
            closeTab(found.tabIndex, true)
            done("tab")
        } else if (leaf.parentSplitPane) {
            leaf.parentSplitPane.removeChild(leaf, false, /*keepFocus=*/true)
            broadcastAllTabMetadata()
            done("pane")
        } else {
            done("gone")
        }
    }

    /// Close the simulator or Android pane `simulator` (its
    /// simulatorComponent or androidComponent item) for an AI tool, as
    /// closeBrowserForAgent closes a browser pane, with the same outcomes.
    function closeSimulatorForAgent(simulator, done) {
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() { closeSimulatorForAgent(simulator, done) }])
            return
        }
        var found = simulator ? _agentDeviceLeaves().filter(function(d) { return d.item === simulator })[0]
                              : null
        if (!found) {
            done("gone")
            return
        }
        var leaf = found.leaf
        if (found.leafCount === 1) {
            if (tabsModel.count <= 1 && appRoot.windows.length <= 1) {
                done("last window")
                return
            }
            closeTab(found.tabIndex, true)
            done("tab")
        } else if (leaf.parentSplitPane) {
            leaf.parentSplitPane.removeChild(leaf, false, /*keepFocus=*/true)
            broadcastAllTabMetadata()
            done("pane")
        } else {
            done("gone")
        }
    }

    /// Split the pane running `paneSessionId` for an AI tool with a file
    /// pane showing the file at `path` from line `line` (0 for its start),
    /// or a new file not saved yet for a `path` of "", where `place` says
    /// (_spotForAgent). The pane is `openedBy`'s, that tool's session, and the
    /// `openedOrder`th file pane an AI tool opened. Calls
    /// `done(outcome, fileView, tabId)` once, as splitBrowserForAgent does,
    /// `fileView` the new pane's fileComponent item.
    function splitFileForAgent(paneSessionId, place, path, line, openedBy, openedOrder, done) {
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() {
                splitFileForAgent(paneSessionId, place, path, line, openedBy, openedOrder, done)
            }])
            return
        }
        var leaf = _leafOfTerminal(_terminalForSession(paneSessionId))
        if (!leaf) {
            done("no pane", null, "")
            return
        }
        if (terminalWindow._restoreMode || !leaf.isLeaf || leaf._splitting) {
            done("refused", null, "")
            return
        }
        var spot = _spotForAgent(leaf, place, openedBy, 0)
        if (!spot.leaf) {
            done(spot.outcome, null, "")
            return
        }
        var made = spot.leaf.split(spot.below ? Qt.Vertical : Qt.Horizontal,
                                   { paneKind: "file", path: path, line: line, openedBy: openedBy,
                                     openedOrder: openedOrder }, true)
        if (!made || !made.fileView) {
            done("failed", null, "")
            return
        }
        broadcastAllTabMetadata()
        done("ok", made.fileView, tabIdOfSession(paneSessionId) || "")
    }

    /// A tab of its own for an AI tool, behind the one in front, whose one
    /// pane is a file pane showing `path` from line `line`, or a new file for
    /// a `path` of "", built as openFileTab builds one (no shell). The pane is
    /// `openedBy`'s and the `openedOrder`th, as splitFileForAgent's. Calls
    /// `done(outcome, fileView, tabId)` once its pane is built: "ok", or
    /// "refused" while the tabs cannot change (canReopenTab), "limit"
    /// (main.qml orchestratorAtLimit), or "failed".
    function openFileTabForAgent(path, line, openedBy, openedOrder, done) {
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() {
                openFileTabForAgent(path, line, openedBy, openedOrder, done)
            }])
            return
        }
        if (!canReopenTab()) {
            done("refused", null, "")
            return
        }
        if (appRoot.orchestratorAtLimit(openedBy)) {
            done("limit", null, "")
            return
        }
        var leafData = { type: "leaf", kind: "file", path: path, isFocused: true,
                         openedBy: openedBy, openedOrder: openedOrder }
        if (line > 0) leafData.line = line
        var profile = _newTabProfile()
        var tabId = reopenClosedTab({ splitTree: leafData, index: tabsModel.count, customTitle: "",
                                      profileString: profile.string, profileIndex: profile.index,
                                      autoAnswer: "inherit" }, false)
        if (tabId === "") {
            done("failed", null, "")
            return
        }
        // Its pane is built on the next turn (_reopenTimer), which runs what
        // waits in _afterAppend once it has.
        _afterAppend = _afterAppend.concat([function() {
            var row = rowForTabUuid(tabId)
            var rootPane = row >= 0 ? tabRepeater.itemAt(row) : null
            var leaves = rootPane ? rootPane.allLeaves() : []
            var file = leaves.length === 1 && leaves[0].fileView ? leaves[0].fileView : null
            done(file ? "ok" : "failed", file, file ? tabId : "")
        }])
    }

    /// Every file pane of this window's tabs, in tab and pane order, as
    /// _browserLeaves gives the browser panes.
    function _fileLeaves() {
        var out = []
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane || !rootPane._alive) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++)
                if (leaves[j].isFile && leaves[j].fileView && leaves[j]._alive)
                    out.push({ leaf: leaves[j], tabIndex: i, leafCount: leaves.length })
        }
        return out
    }

    /// Those panes as [{ file, tabId, tabIndex }], `file` each one's
    /// fileComponent item, with the id and the place of its tab: for AI tools
    /// and a remote client's close (main.qml _filePanes, _holdsUnsavedFile).
    function filePanesWithTabs() {
        return _fileLeaves().map(function(found) {
            return { file: found.leaf.fileView, tabId: tabsModel.get(found.tabIndex).tabUuid || "",
                     tabIndex: found.tabIndex }
        })
    }

    /// This window's tabs that hold no terminal pane, only browser, simulator,
    /// Android or file panes, for AI tools (main.qml _paneTabs, PaneTabs.js):
    /// they run no session, so the daemon's tab list leaves them out. Each as
    /// { tab, index, window, windowTitle, title, customTitle, panes }: `index`
    /// its place in the tab bar, as a terminal's tabIndex has it
    /// (broadcastAllTabMetadata), `window` this window's id as the terminals'
    /// METAs give it, `title` what the tab bar shows, `customTitle` the name
    /// the person gave the tab, or "", and `panes` [{ kind, item }], `kind`
    /// "file", "browser", "simulator" or "android" and `item` the pane's
    /// fileComponent, page, simulatorComponent or androidComponent item.
    /// With `all`, every tab, a terminal pane as { kind: "terminal", item: its
    /// TerminalContainer, orchestrator }, and each tab with its `layout`
    /// (paneLayout) and `shares` (paneShares); not one with a pane going, whose
    /// panes are not those of its layout.
    function paneTabsForAgent(all) {
        var out = []
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            var entry = tabsModel.get(i)
            if (!rootPane || !rootPane._alive || !entry.tabUuid) continue
            var leaves = rootPane.allLeaves()
            var panes = []
            for (var j = 0; j < leaves.length && panes; j++) {
                var leaf = leaves[j]
                var kind = leaf.isFile ? "file" : leaf.isBrowser ? "browser" : leaf.isSimulator ? "simulator"
                         : leaf.isAndroid ? "android" : ""
                var item = kind === "file" ? leaf.fileView : kind === "browser" ? leaf.browser
                         : kind === "simulator" ? leaf.simulator : leaf.android
                if (item && leaf._alive) panes.push({ kind: kind, item: item })
                else if (kind === "" && !all) panes = null          // a terminal pane: the daemon knows this tab
                else if (kind === "" && leaf.terminal)
                    panes.push({ kind: "terminal", item: leaf.terminal, orchestrator: !!leaf.orchestratorSetBy })
            }
            if (!panes || panes.length === 0 || (all && panes.length !== leaves.length)) continue
            var tab = { tab: entry.tabUuid, index: i, window: windowUuid, windowTitle: customWindowTitle,
                        title: displayTitle(entry.customTitle, entry.title, entry.currentDir, entry.foregroundProcess,
                                            entry.foregroundProcessLabel),
                        customTitle: entry.customTitle, panes: panes }
            if (all) {
                tab.layout = paneLayout(rootPane)
                tab.shares = paneShares(rootPane)
            }
            out.push(tab)
        }
        return out
    }

    /// Close tab `tabId`, one of paneTabsForAgent's, for an AI tool, as
    /// closeFileForAgent closes a file pane alone in its tab: never the last
    /// tab of the last window. `items` are its panes' items as the tool's
    /// right to close it was judged by; a tab whose panes are not those any
    /// more is left open, and so is one with a file pane whose changes are
    /// not saved, which this close would throw away (closeTab asks nothing
    /// for an AI tool). Calls `done(outcome)` once: "tab", "last window",
    /// "changed", "unsaved" or "gone". Takes its turn after an append, as
    /// closeFileForAgent does.
    function closePaneTabForAgent(tabId, items, done) {
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() { closePaneTabForAgent(tabId, items, done) }])
            return
        }
        var row = rowForTabUuid(tabId)
        if (row < 0) {
            done("gone")
            return
        }
        var tab = paneTabsForAgent().filter(function(t) { return t.index === row })[0]
        var same = !!tab && tab.panes.length === items.length
        for (var i = 0; same && i < items.length; i++)
            same = tab.panes[i].item === items[i]
        if (!same) {
            done("changed")
            return
        }
        for (var j = 0; j < tab.panes.length; j++) {
            if (tab.panes[j].kind === "file" && tab.panes[j].item.modified) {
                done("unsaved")
                return
            }
        }
        if (tabsModel.count <= 1 && appRoot.windows.length <= 1) {
            done("last window")
            return
        }
        closeTab(row, true)
        done("tab")
    }

    /// Close the file pane `file` (its fileComponent item) for an AI tool,
    /// as closeBrowserForAgent closes a browser pane, with the same outcomes
    /// and "unsaved": it has changes not saved now, and not `discard`, whether
    /// they may be thrown away (FileTools). Looked at here too, as the person
    /// can type while the close waits for a tab being added. They can take the
    /// pane back then too, or open another file in it: no changes are thrown
    /// away any more.
    function closeFileForAgent(file, discard, done) {
        if (_appending) {
            var holder = file ? file.openedBy : ""
            _afterAppend = _afterAppend.concat([function() {
                closeFileForAgent(file, discard && !!file && file.openedBy === holder, done)
            }])
            return
        }
        var found = file ? _fileLeaves().filter(function(f) { return f.leaf.fileView === file })[0] : null
        if (!found) {
            done("gone")
            return
        }
        if (file.modified && !discard) {
            done("unsaved")
            return
        }
        var leaf = found.leaf
        if (found.leafCount === 1) {
            if (tabsModel.count <= 1 && appRoot.windows.length <= 1) {
                done("last window")
                return
            }
            closeTab(found.tabIndex, true)
            done("tab")
        } else if (leaf.parentSplitPane) {
            leaf.parentSplitPane.removeChild(leaf, false, /*keepFocus=*/true)
            broadcastAllTabMetadata()
            done("pane")
        } else {
            done("gone")
        }
    }

    /// The title of the tab whose pane runs `sessionId`, and the program in
    /// the foreground there, as { title, program }, for the person's
    /// hand-over dialog; null when no pane of this window runs it.
    function askerOfSession(sessionId) {
        var found = sessionId ? _findSessionLeaf(sessionId) : null
        if (!found || !found.terminal) return null
        var entry = tabsModel.get(found.tabIndex)
        return { title: displayTitle(entry.customTitle, entry.title, entry.currentDir, entry.foregroundProcess,
                                     entry.foregroundProcessLabel),
                 program: found.terminal.foregroundProcessName || "" }
    }

    /// The pane running `sessionId` as Simulator Sharing sees its AI tool, or
    /// null when no pane runs it: what askerOfSession gives, with whether an AI
    /// tool was in its foreground at the last look (running) and when the
    /// session last drew anything (lastOutputMs, ms since the epoch).
    function aiActivityOfSession(sessionId) {
        var asker = askerOfSession(sessionId)
        if (!asker) return null
        var activity = _findSessionLeaf(sessionId).terminal.aiActivity()
        asker.running = activity.running
        asker.lastOutputMs = activity.lastOutputMs
        return asker
    }

    /// Split the pane running `paneSessionId` for a remote client
    /// (MSG_PANE_SPLIT), the new pane below it or to its right: a split for an
    /// AI tool with no command and no name, so the focus stays where it is,
    /// nothing in a tab or window that is not in front is activated, and the
    /// tab in front stays in front. The new pane's shell starts in the folder
    /// of the pane split. Nothing is answered; a split that cannot be made now
    /// is not made.
    function splitPaneForRemote(paneSessionId, below) {
        var t = _terminalForSession(paneSessionId)
        splitPaneForAgent(paneSessionId, below ? "down" : "right", t ? t.liveCurrentDir() : "", "", "",
                          function(outcome, sessionId, tabId) {}, "", "")
    }

    /// The props that run `command` in a new terminal through the person's
    /// login shell, exactly as if it had been typed into a new tab. Run
    /// directly, it would get the environment of an app started from the
    /// Finder, whose PATH has no Homebrew in it -- and Codex, Gemini CLI and
    /// Copilot CLI are `#!/usr/bin/env node` scripts, so they died before
    /// drawing a thing. The login flags (Utils.loginShellFlags) match what
    /// every other tab runs, so the command sees the same PATH and set-up
    /// the person's own tabs do.
    ///
    /// When the command exits, the shell carries on at a prompt: an AI CLI that
    /// quits leaves an ordinary tab or pane behind, as it would for a person,
    /// rather than closing it. exec keeps the same process, so the daemon's
    /// session -- and the id an agent holds for it -- is unchanged. A newline
    /// rather than ';', so a command that ends in a comment cannot swallow the
    /// exec.
    function shellPropsForCommand(command) {
        var shell = sessionManager.loginShell()
        var quotedShell = shell.indexOf("'") < 0 ? "'" + shell + "'" : shell
        var flags = Utils.loginShellFlags(shell)
        // csh and tcsh refuse -l beside -c: they run the command without it,
        // reading .cshrc, and the exec'd shell is the login one.
        var commandFlags = flags.length > 1 ? flags.concat(["-c"]) : ["-c"]
        return { shellCommand: shell,
                 shellArgs: commandFlags.concat([command + "\nexec " + quotedShell + " " + flags.join(" ")]) }
    }

    /// The row carrying `token`, wherever it has moved to, or -1 once it is gone.
    function _rowForOpenToken(token) {
        for (var i = 0; i < tabsModel.count; i++)
            if (tabsModel.get(i).openToken === token)
                return i
        return -1
    }

    /// What a tab or pane opened for an AI tool has come to: null while there
    /// is still something to wait for, else { id, gone, tabId } -- its session
    /// id (empty when none came), whether it went before it had one, and its
    /// tab's id. A tab is followed by its open token, a pane by its terminal,
    /// which the waiter holds in an object property that reads null once the
    /// pane is gone.
    function _openedSession(token, forPane, paneTerminal, timedOut) {
        if (forPane) {
            if (!paneTerminal) return { id: "", gone: true, tabId: "" }
            var paneId = paneTerminal.getDaemonSessionId()
            if (paneId || timedOut)
                return { id: paneId || "", gone: false, tabId: paneId ? paneTerminal.tabUuid : "" }
            return null
        }
        var row = _rowForOpenToken(token)
        if (row < 0) {
            // No row: either still queued behind another append, or added and
            // already gone.
            if (_addedOpenTokens[token]) return { id: "", gone: true, tabId: "" }
            // Never added in time: nobody can name it.
            return timedOut ? { id: "", gone: false, tabId: "" } : null
        }
        var pane = tabRepeater.itemAt(row)
        var leaves = pane ? pane.allLeaves() : []
        var id = (leaves.length > 0 && leaves[0].terminal)
                 ? leaves[0].terminal.getDaemonSessionId() : ""
        if (id || timedOut)
            return { id: id || "", gone: false, tabId: id ? tabsModel.get(row).tabUuid : "" }
        return null
    }

    // How long to wait for the new tab's session id: inside the daemon's own
    // deadline for the request, so the app has said its piece before the daemon
    // gives up on it.
    readonly property int _sessionWaitMs: Math.max(1000, sessionManager.tabOpenDeadlineMs() - 1000)

    Component {
        id: _sessionWaiter
        Timer {
            // The tab is followed by the token on its row, never by position.
            // Seconds pass before a session id exists; in that time tabs can be
            // closed or dragged about, and a tab opened next can land where this
            // one was. Following a position would then name that tab's session
            // -- and a tab whose command died at once would never be found at
            // all, so the caller heard "unknown" instead of "failed".
            property string token: ""
            // A pane opened for an AI tool is followed by its terminal instead.
            property bool forPane: false
            property Item paneTerminal: null
            property var done: null
            property int waited: 0
            interval: 100
            repeat: true
            function settle(id, gone, tabId) {
                stop()
                if (token !== "") delete tabsRoot._addedOpenTokens[token]
                if (done) done(id, gone, tabId)
                destroy()
            }
            onTriggered: {
                waited += interval
                var r = tabsRoot._openedSession(token, forPane, paneTerminal, waited >= tabsRoot._sessionWaitMs)
                if (r) settle(r.id, r.gone, r.tabId)
            }
        }
    }

    // Appending a tab is not over when append() returns control to QML: the
    // repeaters build the pane inside it, and the pane's terminal waits for its
    // daemon session in a nested event loop (PersistentPty::start). Anything
    // handled during that wait that appends again lands in the repeaters
    // mid-insert, and they lose track of their panes -- measured with three tab
    // requests at once: three live sessions, one visible tab that could not be
    // closed, and rows saved with no pane. So appends run one at a time: work
    // that arrives during an append -- another tab, or replaceFirstTab, whose
    // remove(0) needs its new tab to exist -- waits in _afterAppend and runs,
    // in order, as soon as the append is over. A pane split for an AI tool
    // builds its terminal the same way, so it takes its turn as well, and so
    // does a detach, whose turn lasts until its pane has landed.
    property bool _appending: false
    property var _afterAppend: []

    function addTab() {
        // Take this tab's one-shot settings now: a queued tab must keep its own,
        // whatever the next caller sets.
        var request = { workDir: _initialWorkDir, command: _initialCommand,
                        background: _appendInBackground, openToken: _pendingOpenToken,
                        title: _pendingOpenTitle }
        _initialWorkDir = ""
        _initialCommand = ""
        _appendInBackground = false
        _pendingOpenToken = ""
        _pendingOpenTitle = ""
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() { _appendTab(request) }])
            return
        }
        _appendTab(request)
        _runAfterAppend()
    }

    /// Whether a tab or pane is being added here, and `act` waits for that.
    function waitForAppend(act) {
        if (_appending) _afterAppend = _afterAppend.concat([act])
        return _appending
    }
    function _runAfterAppend() {
        while (_afterAppend.length > 0 && !_appending) {
            var next = _afterAppend[0]
            _afterAppend = _afterAppend.slice(1)
            next()
        }
    }

    // A new tab's profile: { string, index } (_appendTab, openFileTab,
    // openFileTabForAgent).
    function _newTabProfile() {
        // Resolve the profile string AND its matching index together. The
        // string drives the new tab's appearance; the index is reported via
        // MSG_PROFILE_INDEX so remote clients display the correct
        // profile name. They must agree — using the previously active tab's
        // index here causes the new tab to show the wrong profile remotely.
        var profile
        var profIndex = -1
        if (defaultProfileString !== "") {
            profile = defaultProfileString
            profIndex = appSettings.getProfileIndexByString(defaultProfileString)
        } else if (appSettings.defaultProfileName !== "") {
            profIndex = appSettings.getProfileIndexByName(appSettings.defaultProfileName)
            if (profIndex !== -1)
                profile = appSettings.profilesList.get(profIndex).obj_string
        }
        // Fallback when no default is configured, or the configured default
        // is no longer in the profile list: clone the active tab's profile.
        if (profIndex === -1) {
            profile = terminalWindow.profileSettings.composeProfileString()
            profIndex = terminalWindow.profileSettings.currentProfileIndex
        }
        return { string: profile, index: profIndex }
    }

    function _appendTab(request) {
        var newProfile = _newTabProfile()
        var profile = newProfile.string
        var profIndex = newProfile.index

        var wd = request.workDir
        var cmd = request.command
        var background = request.background
        var openToken = request.openToken
        if (!background && openToken === "") appRoot.dashboardAwaits()
        _appending = true
        try {
            tabsModel.append({ title: "", customTitle: request.title || "", currentDir: "",
                               foregroundProcess: "", foregroundProcessLabel: "",
                               badgeCount: 0, remoteControlled: false, hasNote: false, noteUnsaved: false,
                               initialWorkDir: wd,
                               initialCommand: cmd,
                               openedInBackground: background,
                               openToken: openToken,
                               profileString: profile,
                               profileIndex: profIndex,
                               autoAnswer: "inherit",
                               tabUuid: appRoot.mintUuid() })
        } finally {
            _appending = false
        }
        if (openToken !== "")
            _addedOpenTokens[openToken] = true
        if (!background)
            tabBar.currentIndex = tabsModel.count - 1
        broadcastAllTabMetadata()
        // Resolve + store the effective auto-answer policy on the new leaf now,
        // so the pane's deferred onSessionIdChanged send carries the right value
        // (the session id doesn't exist yet — pushAutoAnswerPolicy just seeds it).
        pushAutoAnswerPolicy(tabsModel.count - 1)
    }

    function replaceFirstTab(workDir) {
        // remove(0) below needs the new tab to exist, and an append under way
        // would only queue it (see addTab) -- so wait for that append instead.
        // On a cold launch this is live: the folder can arrive while the
        // window's first tab is still being created.
        if (_appending) {
            _afterAppend = _afterAppend.concat([function() { replaceFirstTab(workDir) }])
            return
        }
        addTabWithWorkDir(workDir)
        tabsModel.remove(0)
        tabBar.currentIndex = 0
        _previousIndex = 0
        loadTabProfile(0)
        broadcastAllTabMetadata()
    }

    // Explicitly DESTROY all daemon sessions across all tabs
    function destroyAllSessions() {
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (rootPane) rootPane.destroyAllSessions()
        }
    }

    /// As the window is destroyed, before it: the app made its tabs' root
    /// panes (TabPane), and they would go on reading a window that is gone.
    /// Their sessions stay, or end, as they would with the window.
    function destroyPanes() {
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (rootPane) rootPane.destroy()
        }
    }

    /// Each pane's rows to `dir`, after a save of the layout: `layoutSaved`
    /// when that names the panes by their session ids now.
    function saveAllScrollback(dir, layoutSaved) {
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (rootPane) _saveScrollbackForPane(rootPane, dir, layoutSaved)
        }
    }

    function _saveScrollbackForPane(pane, dir, layoutSaved) {
        if (!pane) return
        if (pane.isLeaf) {
            if (pane.terminal) {
                var sid = pane.terminal.getDaemonSessionId()
                if (sid !== "" && pane.terminal.scrollbackDirty()) {
                    // Cell-format save: serialize rendered scrollback rows
                    // (with magic prefix) instead of raw VT bytes. Avoids the
                    // re-feed-through-fresh-emulator duplication that grew
                    // HistoryScroll on every restart cycle.
                    var data = pane.terminal.captureRenderedScrollbackForPersist()
                    if (data && data.byteLength > 0) {
                        scrollbackHelper.saveEncrypted(dir + "/" + sid + ".enc", data)
                        pane.terminal.clearScrollbackDirty()
                    }
                }
                if (layoutSaved) pane.terminal.scrollbackSaved(dir)
            }
        } else {
            _saveScrollbackForPane(pane.child1, dir, layoutSaved)
            _saveScrollbackForPane(pane.child2, dir, layoutSaved)
        }
    }

    function isWorthSaving() {
        if (tabsModel.count > 1) return true
        var rootPane = tabRepeater.itemAt(0)
        if (!rootPane) return false
        if (rootPane.hasMultipleLeaves()) return true
        if (rootPane.hasAnyActivity()) return true
        return false
    }

    // Stable identity for THIS window, minted once and persisted with the
    // session state. window_id cannot serve: it is a counter that restarts at 1
    // on every launch, so last run's window 2 and this run's window 2 are
    // indistinguishable. The daemon keys the window NOTE by this.
    property string windowUuid: ""
    // Chosen once, never reassigned by tab reordering or closing the founder.
    property string windowFounderSession: ""
    property bool _windowFounderChosen: false
    // A window made for a tab of another (main.qml moveTab) has none: the AI in
    // that tab, which may have moved it here itself, would own every tab the
    // person opens beside it. Saved as "none".
    property bool _noFounder: false

    /// One tab as the session state saves it: its row, `entry`, and its
    /// panes, `splitTree`. A closed tab's record starts as one (_closedTabRecord).
    function _tabState(entry, splitTree) {
        return {
            "customTitle": entry.customTitle || "",
            "profileString": entry.profileString || "",
            "profileIndex": entry.profileIndex || 0,
            "autoAnswer": entry.autoAnswer || "inherit",
            "tabUuid": entry.tabUuid || "",
            "splitTree": splitTree
        }
    }

    // Capture full tab state for session persistence
    function captureState() {
        var tabs = []
        var active = 0
        for (var i = 0; i < tabsModel.count; i++) {
            var entry = tabsModel.get(i)
            var rootPane = tabRepeater.itemAt(i)
            // A detached pane's new tab, until its pane is built: saved with
            // the pane the detach took (see detachPaneToNewTab).
            var landing = _pendingDetach && entry.tabUuid === _pendingDetach.tabId ? _pendingDetach : null
            // A row the repeaters have no pane for has nothing to restore; saved
            // as it is, it would come back as a tab with no terminal that cannot
            // be closed. Leave it out, and keep the active tab pointing at the
            // same tab among those that are saved.
            if (!rootPane && !landing) continue
            if (i === currentIndex) active = tabs.length
            var tab = _tabState(entry, landing ? landing.node : rootPane.captureSplitTree())
            // An adoption the daemon has not done yet, sent again by the next
            // launch should this run end first (restoreTabs).
            var adopt = landing ? landing.sources : sessionManager.tabNoteAdoptionSources(tab.tabUuid)
            if (adopt && adopt.length > 0) {
                tab.adoptSources = []
                for (var k = 0; k < adopt.length; k++)
                    tab.adoptSources.push(String(adopt[k]))
            }
            tabs.push(tab)
        }
        return {
            "activeTabIndex": active,
            "customWindowTitle": customWindowTitle,
            "windowUuid": windowUuid,
            "windowFounderSession": _noFounder ? "none" : windowFounderSession,
            "tabs": tabs
        }
    }

    /// Where a pane sits NOW, or -1 if it is gone.
    ///
    /// Every destructive step re-derives its target this way, because the
    /// confirmation runs a nested event loop: a remote reorder or close can move
    /// or remove tabs while the prompt is open, and a numeric index captured
    /// before it can by then name somebody else's tab.
    function _indexOfRootPane(pane) {
        if (!pane) return -1
        for (var i = 0; i < tabsModel.count; i++)
            if (tabRepeater.itemAt(i) === pane) return i
        return -1
    }

    /// Ask before destroying notes, unless the user turned the prompt off.
    /// Returns false only when they said no. `reopenable`: a tab's, a pane's
    /// or a window's close, kept for Reopen Closed Tab until the app quits
    /// (_closedTabRecord, _closedPaneRecord, _closedWindowRecord).
    function _confirmNoteLoss(count, subject, reopenable) {
        if (count <= 0) return true
        if (!appSettings.confirmNoteDeletion) return true
        var body = count === 1
                 ? (reopenable ? qsTr("Closing this %1 deletes its note. Reopen Closed Tab brings it back until CRT Plus quits.")
                               : qsTr("Closing this %1 deletes its note. This cannot be undone.")).arg(subject)
                 : (reopenable ? qsTr("Closing this %1 deletes %2 notes. Reopen Closed Tab brings them back until CRT Plus quits.")
                               : qsTr("Closing this %1 deletes %2 notes. This cannot be undone.")).arg(subject).arg(count)
        return nativeAlert.confirm(qsTr("Delete the note?"), body, qsTr("Close and Delete"))
    }

    /// 1 when the tab at `index` holds a note of its own, else 0. Only a
    /// daemon that keeps tab notes has them; with any other, a tab's note is
    /// its pane's.
    function _tabNoteCountAt(index) {
        if (!sessionManager.panesSupported || index < 0 || index >= tabsModel.count) return 0
        return sessionManager.tabNoteText(tabsModel.get(index).tabUuid) !== "" ? 1 : 0
    }

    /// True when the daemon has not yet said, on this connection, whether the
    /// tab at `index` has a note: _tabNoteCountAt's 0 is then a guess.
    function _tabNoteUnknownAt(index) {
        if (!sessionManager.panesSupported || index < 0 || index >= tabsModel.count) return false
        return !sessionManager.tabNoteKnown(tabsModel.get(index).tabUuid)
    }

    /// Ask about one tab: its own note and its panes'. Deletes NOTHING -- the
    /// caller re-validates its target after this returns and only then commits.
    function confirmTabNoteLoss(rootPane) {
        if (!rootPane) return false
        return _confirmNoteLoss(rootPane.leavesWithNotes().length + _tabNoteCountAt(_indexOfRootPane(rootPane)),
                                qsTr("tab"), true)
    }

    /// Delete the notes of one tab, closed for good: its own, by tab id, then
    /// its panes'. Must be called BEFORE its sessions are destroyed: the daemon
    /// resolves a pane's note through its session, so a delete sent afterwards
    /// answers NOT_FOUND and orphans the record instead.
    function deleteTabNotes(rootPane) {
        if (!rootPane) return
        var index = _indexOfRootPane(rootPane)
        // Sent whatever the cache says: a note written elsewhere may not have
        // reached it. The backend sends nothing without tab notes.
        if (index >= 0) sessionManager.deleteTabNote(tabsModel.get(index).tabUuid)
        rootPane.deleteLeafNotes()
    }

    /// What Reopen Closed Tab needs to put back the tab at `index`, closing
    /// for good. Taken BEFORE deleteTabNotes and destroyAllSessions, while its
    /// notes and panes are still here. The tab as the session state saves it
    /// (_tabState), plus its title, its note, the window it was in and where;
    /// each leaf of splitTree also gets its pane's folder, note and AI
    /// session. A note's text is what the app holds for it, with whether the
    /// daemon has told it yet (tabNoteKnown, paneNoteKnown): "" not known is
    /// no proof there was none. The leaves' sessionIds name sessions that are
    /// about to be destroyed. Its `kind` is "tab"; one pane's is "pane"
    /// (_closedPaneRecord), a window's "window" (_closedWindowRecord), on the
    /// same stack.
    function _closedTabRecord(index) {
        var entry = tabsModel.get(index)
        var rootPane = tabRepeater.itemAt(index)
        var record = _tabState(entry, rootPane.captureSplitTree())
        _forEachLeafOf(rootPane, record.splitTree, _addClosedLeafData)
        record.kind = "tab"
        // As the tab strip shows it: the row's `title` is the last one a
        // program set, which stays after that program has exited. "" for the
        // strip's placeholder, which names no tab: it is what the strip shows
        // of a tab it knows no title or folder of.
        var title = displayTitle(entry.customTitle, entry.title, entry.currentDir,
                                 entry.foregroundProcess, entry.foregroundProcessLabel)
        record.title = title !== displayTitle("", "", "", "", "") ? title : ""
        record.tabNote = _noteText(entry.tabUuid, "t")
        record.tabNoteKnown = !_tabNoteUnknownAt(index)
        record.windowId = windowId
        record.index = index
        return record
    }

    /// What a closed pane's leaf node (captureSplitTree) keeps of the pane
    /// for Reopen Closed Tab: its folder, its note and its AI session.
    function _addClosedLeafData(pane, node) {
        var t = pane.terminal
        node.folder = t ? t.liveCurrentDir() : ""
        node.paneNote = t ? t.noteText() : ""
        node.paneNoteKnown = !!t && t.noteKnown()
        node.aiSession = t ? t.aiSession : ({})
    }

    /// What Reopen Closed Tab needs to put back `leaf`, one pane of a split
    /// tab, closing for good: taken before its note is deleted and its
    /// session destroyed, as _closedTabRecord is for a tab. Its `kind` is
    /// "pane". `leaf`: its leaf node, as _closedTabRecord keeps one. The tab
    /// it was in, by tab id, with that tab's window, place, profile and
    /// auto-answer setting, for a tab of its own should that tab be gone. And
    /// where in the tab it was: `sibling`, the session of the pane beside it
    /// -- when the other side of its split is split itself, of the pane of
    /// that side nearest to it -- and, of the split the two shared,
    /// `orientation`, `first` (the closed pane was its first side) and
    /// `ratio`, its first side's share. Null for a pane of no split here.
    function _closedPaneRecord(leaf) {
        var branch = leaf ? leaf.parentSplitPane : null
        var row = branch ? _indexOfRootPane(leaf._rootPane()) : -1
        if (row < 0) return null
        var entry = tabsModel.get(row)
        var first = branch.child1 === leaf
        var otherSide = first ? branch.child2 : branch.child1
        var others = otherSide ? otherSide.allLeaves() : []
        // The other side's first pane touches its left and top edges, its
        // last its right and bottom ones.
        var beside = others.length > 0 ? others[first ? 0 : others.length - 1] : null
        var node = leaf.captureSplitTree()
        _addClosedLeafData(leaf, node)
        return {
            "kind": "pane",
            "leaf": node,
            "tabUuid": entry.tabUuid || "",
            "windowId": windowId,
            "index": row,
            "profileString": entry.profileString || "",
            "profileIndex": entry.profileIndex || 0,
            "autoAnswer": entry.autoAnswer || "inherit",
            "sibling": beside && beside.terminal ? beside.terminal.getDaemonSessionId() : "",
            "orientation": branch.splitOrientation,
            "first": first,
            "ratio": branch._splitRatio()
        }
    }

    /// Keep `leaf`, one pane of a split tab closing for good, for Reopen
    /// Closed Tab (_closedPaneRecord). Before its note is deleted.
    function rememberClosedPane(leaf) {
        // A browser pane is not kept: it has no session, and its page is
        // opened again in a moment. Nor is a simulator, Android or file
        // pane, for the same reason.
        if (leaf && (leaf.isBrowser || leaf.isSimulator || leaf.isAndroid || leaf.isFile)) return
        var record = _closedPaneRecord(leaf)
        if (record) appRoot.rememberClosedTab(record)
    }

    /// Keep `leaf`, one pane of a split tab whose shell has exited, for
    /// Reopen Closed Tab, as rememberClosedPane keeps one the person closes,
    /// then delete its note, as closePane does: the record holds it now, and
    /// Reopen writes it back. Its note and AI session are still held then,
    /// and its folder is the last one read (liveCurrentDir). Not once this window has gone from
    /// the app's windows, or the app is quitting: a window's close destroys
    /// its sessions after it has kept itself (rememberClosedWindow), and a
    /// shell that finishes then would put its pane after the window on the
    /// stack. Nor while the window is being rebuilt (_restoreMode): a pane
    /// whose session was found gone then is dropped, as before. A pane or
    /// tab the app closes has its pane's connection cut in the same call,
    /// before its session can finish (removeChild, closeTab), and a lost
    /// daemon connection starts a new shell in the same pane without
    /// finishing it (Session::done): none of them comes here.
    function rememberExitedPane(leaf) {
        if (appRoot._isQuitting || terminalWindow._restoreMode
                || appRoot.windows.indexOf(terminalWindow) === -1) return
        rememberClosedPane(leaf)
        leaf.deleteLeafNotes()
    }

    /// What Reopen Closed Tab needs to put back this window, closing for
    /// good: taken before its notes are deleted and its sessions destroyed,
    /// as _closedTabRecord is for a tab. Its `kind` is "window". `tabs`: each
    /// tab's record, as _closedTabRecord takes it, in order, its `index` its
    /// place among them; a row with no pane has nothing to put back and is
    /// left out, as captureState leaves it out. `currentIndex`: which of them
    /// was in front. The window's own note, read as confirmWindowNoteLoss
    /// reads it, with whether the daemon had told the app of it
    /// (windowNoteKnown). Its name, `customWindowTitle`, "" for none, as
    /// Rename Window sets it. And the window's id, `windowId`.
    function _closedWindowRecord() {
        var tabs = []
        var current = 0
        for (var i = 0; i < tabsModel.count; i++) {
            if (!tabRepeater.itemAt(i)) continue
            if (i === currentIndex) current = tabs.length
            var tab = _closedTabRecord(i)
            tab.index = tabs.length
            tabs.push(tab)
        }
        var anchor = _noteTerminal(currentIndex)
        return {
            "kind": "window",
            "tabs": tabs,
            "currentIndex": current,
            "windowNote": anchor ? anchor.windowNoteText() : "",
            "windowNoteKnown": !!anchor && anchor.windowNoteKnown(),
            "customWindowTitle": customWindowTitle,
            "windowId": windowId
        }
    }

    /// Keep this window, closing for good, for Reopen Closed Tab
    /// (_closedWindowRecord). Before its notes are deleted.
    function rememberClosedWindow() {
        var record = _closedWindowRecord()
        if (record.tabs.length > 0) appRoot.rememberClosedTab(record)
    }

    /// Put back a pane closed for good, from its record (_closedPaneRecord),
    /// with a new shell in the folder it was in, its name, profile, AI session
    /// and note. In its tab, while this window has it: split again from the
    /// pane that was beside it, on the side, the way and at the share it had,
    /// or, that pane gone, from the tab's focused pane. Its tab gone, in a tab
    /// of its own, as reopenClosedTab puts back a tab. `inFront`: as
    /// reopenClosedTab's. Returns the id of the tab it is put back in, ""
    /// when none. The caller asks canReopenTab() first: nothing is being
    /// added or split here, so the split is one change to the tabs at a time
    /// (_appending), as splitPaneForAgent's is.
    function _reopenClosedPane(record, inFront) {
        var node = record.leaf
        if (!node) return ""
        var row = rowForTabUuid(record.tabUuid)
        var rootPane = row >= 0 ? tabRepeater.itemAt(row) : null
        if (!rootPane) return reopenClosedTab(_paneTabRecord(record), inFront)
        var target = _leafOfTerminal(_terminalForSession(record.sibling))
        if (!target || target._rootPane() !== rootPane) target = paneMenuLeaf(row)
        if (!target || !(target.terminal || target.browser || target.simulator || target.android
                         || target.fileView) || target._splitting) {
            // Not now: kept for the next try.
            appRoot.rememberClosedTab(record)
            return ""
        }
        // In front, shown first, as a tab the person selects: the new pane
        // takes the focus, and the tab has its size for the split. Behind,
        // the tab in front stays; a tab with no size yet holds the pane's
        // share until it has one (SplitPane.split).
        if (inFront && row !== tabBar.currentIndex) tabBar.currentIndex = row
        // Each a pane's own, not a terminal property (SplitPane.split).
        var props = { paneName: node.paneName || "",
                      paneProfileString: node.profileString || "",
                      paneProfileIndex: node.profileIndex }
        // Behind, its terminal does not take the keyboard as it starts.
        if (!inFront) props.autoFocusOnStart = false
        // As _restoreLeaf: not a folder with a $, which the terminal would
        // expand into another one.
        if (node.folder && node.folder.indexOf("$") === -1)
            props.initialWorkDir = node.folder
        var made = null
        _appending = true
        try {
            made = target.split(record.orientation === Qt.Vertical ? Qt.Vertical : Qt.Horizontal, props, !inFront)
        } finally {
            _appending = false
        }
        // Its shell started in a nested event loop, during which the new pane,
        // or its tab, can have closed.
        var t = (made && made._alive && _indexOfRootPane(rootPane) >= 0) ? made.terminal : null
        if (t) {
            // A split puts the new pane second: Swap Panes moves it, with
            // the focus, to the first side when that was its place.
            if (record.first) rootPane.swapWithSibling(made)
            var placed = _leafOfTerminal(t)
            var branch = placed ? placed.parentSplitPane : null
            if (branch) {
                var ratio = (record.ratio > 0 && record.ratio < 1) ? record.ratio : 0.5
                // A ratio held for a tab with no size yet holds this one.
                if (branch._restoredRatio > 0) branch._restoredRatio = ratio
                branch._applySplitRatio(ratio)
            }
            if (node.isMainPane) {
                var leaves = rootPane.allLeaves()
                for (var i = 0; i < leaves.length; i++)
                    leaves[i].isMainPane = (leaves[i].terminal === t)
            }
            // The tab's Orchestrator again, unless it has another by now:
            // its AI tool, resumed, is then told that it is one no longer.
            if (node.orchestratorSetBy) {
                if (orchestratorOf(rootPane)) _tellOrchestrator(placed, Orchestrator.ended())
                else {
                    placed.orchestratorSetBy = node.orchestratorSetBy
                    placed.orchestratorRules = node.orchestratorRules || ""
                }
            }
            // As _restoreLeaf: kept under the session this pane gets. And
            // resumed in its new shell once that is at its prompt.
            if (node.aiSession && node.aiSession.sessionId) {
                t.aiSession = node.aiSession
                _resumeAiSessionOnceAtPrompt(t, node.aiSession)
            }
            // Sends every pane's META and, on the root, keeps one main pane.
            rootPane.paneLayoutChanged(true)
            if (node.paneNoteKnown && node.paneNote)
                _savePaneNoteOnceStarted(t, node.paneNote)
            if (inFront) _focusActiveTabTimer.start()
        }
        // No `t`: the new pane went -- with its tab, perhaps, whose record
        // then holds it.
        _runAfterAppend()
        return t ? (record.tabUuid || "") : ""
    }

    /// A pane's record (_closedPaneRecord) as the record of a tab of its own,
    /// for reopenClosedTab, in the place its tab had. The pane's name becomes
    /// the tab's, as when a pane is detached to a tab (detachPaneToNewTab).
    function _paneTabRecord(record) {
        var node = record.leaf
        var name = node.paneName || ""
        delete node.paneName
        node.isFocused = true
        return {
            "kind": "tab",
            "customTitle": name,
            "profileString": node.profileString || record.profileString || "",
            "profileIndex": node.profileIndex !== undefined ? node.profileIndex : record.profileIndex,
            "autoAnswer": record.autoAnswer || "inherit",
            "tabUuid": record.tabUuid,
            "splitTree": node,
            "title": "",
            "tabNote": "",
            "tabNoteKnown": false,
            "windowId": record.windowId,
            "index": record.index
        }
    }

    /// Calls fn(pane, node) for each leaf node of `node`, a split tree taken
    /// from `pane` (captureSplitTree) or built into it (restoreFromTree), with
    /// the pane at the same place: both are walked alike, and a node is null
    /// where its pane's child is.
    function _forEachLeafOf(pane, node, fn) {
        if (!pane || !node) return
        if (node.type !== "leaf") {
            _forEachLeafOf(pane.child1, node.child1, fn)
            _forEachLeafOf(pane.child2, node.child2, fn)
            return
        }
        fn(pane, node)
    }

    /// Whether a closed tab or pane can be put back in this window now: not
    /// while it is being rebuilt, nor while a tab or pane is being added to
    /// it, nor while a pane of it is being split, whose new terminal waits
    /// for its session in a nested event loop as well.
    function canReopenTab() {
        if (!_canRearrange()) return false
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (rootPane && rootPane._rearrangeBlocked()) return false
        }
        return true
    }

    /// Whether this window has the tab with this tab id.
    function hasTab(tabId) {
        return rowForTabUuid(tabId) >= 0
    }

    /// The id of the tab at `index`, "" when there is none.
    function tabIdAt(index) {
        return index >= 0 && index < tabsModel.count ? (tabsModel.get(index).tabUuid || "") : ""
    }

    /// Close the tab with id `tabId`, the tab a new window opens with, in
    /// place of which a closed window is put back (main.qml
    /// _reopenClosedWindow): without asking, and not kept for Reopen Closed
    /// Tab. Never this window's only tab, whose close would close the window:
    /// false then, true once it is gone. The caller asks canReopenTab() first.
    function dropFreshTab(tabId) {
        var index = rowForTabUuid(tabId)
        if (index < 0) return true
        if (tabsModel.count <= 1) return false
        closeTab(index, true, true)
        return rowForTabUuid(tabId) < 0
    }

    // A closed tab being put back, until its panes are built (_reopenTimer):
    // { tabId, record, inFront }.
    property var _pendingReopen: null

    /// Put back a tab closed for good, from its record (_closedTabRecord):
    /// at the place it had, or last when there are fewer tabs now, with its
    /// name, profile, auto-answer setting, panes, their names and sizes, and
    /// its notes. Its sessions were destroyed with it, so each pane starts a
    /// new shell in the folder it was in, and the tab gets a new id, its old
    /// one's note having been deleted. Built in two stages, as
    /// detachPaneToNewTab builds its tab, and one change to the tabs at a time
    /// (_appending) until its panes are built. The caller asks canReopenTab()
    /// first. A pane's record goes to _reopenClosedPane. `inFront`: the tab is
    /// selected and the focus moved to it, as for the Mac's own Reopen Closed
    /// Tab; without it, for a remote client, it is built behind, and the tab
    /// in front and the focus stay where they are. Returns the id of the
    /// tab put back, or the pane's tab, "" when there is none.
    function reopenClosedTab(record, inFront) {
        if (record && record.kind === "pane") return _reopenClosedPane(record, inFront)
        if (!record || !record.splitTree) return ""
        // What names the destroyed sessions: an id would be reattached, and a
        // lineage would have the note of a session that is gone moved in. The
        // rest of what a leaf keeps of its session (age, badge, size) is read
        // only for a pane that reattaches.
        var strip = function(node) {
            if (!node) return
            if (node.type === "leaf") {
                delete node.sessionId
                delete node.noteLineageFrom
                return
            }
            strip(node.child1)
            strip(node.child2)
        }
        strip(record.splitTree)
        var tabId = appRoot.mintUuid()
        var shown = currentIndex >= 0 && currentIndex < tabsModel.count ? tabsModel.get(currentIndex).tabUuid : ""
        // No automatic shell in the new tab: restoreFromTree builds its panes
        // (see detachPaneToNewTab). Cleared by the timer, on every path.
        terminalWindow._restoreMode = true
        _appending = true
        try {
            tabsModel.append({
                title: "", customTitle: record.customTitle || "",
                currentDir: "", foregroundProcess: "", foregroundProcessLabel: "",
                badgeCount: 0, remoteControlled: false, hasNote: false, noteUnsaved: false, initialWorkDir: "",
                initialCommand: "", openedInBackground: false, openToken: "",
                profileString: record.profileString || defaultProfileString,
                profileIndex: record.profileIndex || 0,
                autoAnswer: record.autoAnswer || "inherit",
                tabUuid: tabId
            })
            var last = tabsModel.count - 1
            var at = Math.max(0, Math.min(record.index, last))
            if (at < last) {
                // Moved as a drag moves a tab, without the profile switches
                // of the selection changes it makes (_dragActive). The tab
                // in front stays in front, and its profile is saved to its
                // own row when the new tab is selected.
                _dragActive = true
                tabsModel.move(last, at, 1)
                var row = rowForTabUuid(shown)
                if (row >= 0) {
                    tabBar.currentIndex = row
                    _previousIndex = row
                }
                _dragActive = false
            }
            // The tabs after it have moved along: their panes' tab index too.
            broadcastAllTabMetadata()
        } finally {
            _pendingReopen = { tabId: tabId, record: record, inFront: !!inFront }
            _reopenTimer.start()
        }
        return tabId
    }

    // The reopened tab's panes are built on the next event-loop turn, as
    // _detachTimer builds a detached pane in its new tab.
    Timer {
        id: _reopenTimer
        interval: 0; repeat: false
        onTriggered: {
            var r = tabsRoot._pendingReopen
            if (!r) return
            var row = rowForTabUuid(r.tabId)
            var pane = row >= 0 ? tabRepeater.itemAt(row) : null
            try {
                if (pane) {
                    // In front, selected before its panes are built, for the
                    // focus (see _detachTimer). Its profile loads with the
                    // selection. Behind, its panes are built in a tab that is
                    // not showing, and take no keyboard (SplitPane._restoreLeaf).
                    if (r.inFront) {
                        tabBar.currentIndex = row
                        _previousIndex = row
                    }
                    // Each pane waits for its new session in a nested event
                    // loop: changes to the tabs wait in _afterAppend until then.
                    pane.restoreFromTree(r.record.splitTree, {
                        tabIndex: row,
                        windowId: windowId,
                        customTitle: r.record.customTitle || "",
                        customWindowTitle: customWindowTitle
                    })
                }
            } finally {
                _pendingReopen = null
                _appending = false
                terminalWindow._restoreMode = false
            }
            // Found again: the tabs could change while the panes were built.
            row = rowForTabUuid(r.tabId)
            pane = row >= 0 ? tabRepeater.itemAt(row) : null
            if (pane) {
                broadcastAllTabMetadata()
                sendTabPaneMetas(row)
                pushAutoAnswerPolicy(row)
                if (row === tabBar.currentIndex) loadTabProfile(row)
                if (r.inFront) _focusActiveTabTimer.start()
                _writeBackNotes(pane, r.record, r.tabId)
                _resumeBackAiSessions(pane, r.record)
            }
            _runAfterAppend()
        }
    }

    /// The notes of a closed tab put back (reopenClosedTab), saved as the
    /// note editor saves (_saveEditedNote): the tab's under its new id, each
    /// pane's under its new session once it has one. Only a note the daemon
    /// had told the app of, and not empty.
    function _writeBackNotes(rootPane, record, tabId) {
        if (record.tabNoteKnown && record.tabNote)
            _saveRestoredNote(tabId, "t", record.tabNote)
        _forEachLeafOf(rootPane, record.splitTree, function(pane, node) {
            if (node.paneNoteKnown && node.paneNote && pane.isLeaf && pane.terminal)
                _savePaneNoteOnceStarted(pane.terminal, node.paneNote)
        })
    }

    /// The AI sessions of the panes of a closed tab put back (reopenClosedTab),
    /// each resumed in its pane once that pane's new shell is at its prompt
    /// (_resumeAiSessionOnceAtPrompt). Each pane holds its session already:
    /// SplitPane._restoreLeaf set it from the same leaf.
    function _resumeBackAiSessions(rootPane, record) {
        _forEachLeafOf(rootPane, record.splitTree, function(pane, node) {
            if (node.aiSession && node.aiSession.sessionId && pane.isLeaf && pane.terminal)
                _resumeAiSessionOnceAtPrompt(pane.terminal, node.aiSession)
        })
    }

    /// Save `text` as the note of the new pane `t` once it has its session,
    /// which a pane note is kept under. Waits for as long as the pane is there.
    function _savePaneNoteOnceStarted(t, text) {
        var waiter = _sessionWaiter.createObject(tabsRoot, {
            forPane: true, paneTerminal: t,
            done: function(id, gone) {
                if (id) _saveRestoredNote(id, "s", text)
                else if (!gone) _savePaneNoteOnceStarted(t, text)   // no session yet
            }
        })
        waiter.start()
    }

    function _saveRestoredNote(id, scope, text) {
        var gone = _noteGoneTexts(scope)
        _saveEditedNote(id, scope, _noteRevision(id, scope), text, gone.title, gone.text, gone.kept)
    }

    /// The last step of putting back a closed window (main.qml
    /// _reopenClosedWindow), once its tabs are built: the tab with id `tabId`
    /// in front, as a tab the person selects, and `note`, "" for none, saved
    /// as the window's note.
    function finishReopenedWindow(tabId, note) {
        var row = rowForTabUuid(tabId)
        if (row >= 0 && row !== tabBar.currentIndex) tabBar.currentIndex = row
        _focusActiveTabTimer.start()
        if (note) _saveWindowNoteOnceStarted(_noteTerminal(currentIndex), note)
    }

    /// Save `text` as this window's note through the pane `t` once it has its
    /// session: the daemon finds a window note through a session of the
    /// window. A window's note is no pane's own, so with `t` gone it goes
    /// through the pane in front.
    function _saveWindowNoteOnceStarted(t, text) {
        if (!t) return
        var waiter = _sessionWaiter.createObject(tabsRoot, {
            forPane: true, paneTerminal: t,
            done: function(id, gone) {
                if (id) _saveRestoredNote(id, "w", text)
                else _saveWindowNoteOnceStarted(gone ? _noteTerminal(currentIndex) : t, text)
            }
        })
        waiter.start()
    }

    /// Ask about a single pane of a split.
    function confirmPaneNoteLoss() {
        return _confirmNoteLoss(1, qsTr("pane"), true)
    }

    /// Ask about a whole window, including its own note. Once, not once per tab.
    function confirmWindowNoteLoss() {
        var total = 0
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (rootPane) total += rootPane.leavesWithNotes().length
            total += _tabNoteCountAt(i)
        }
        var anchor = _noteTerminal(currentIndex)
        if (anchor && anchor.hasWindowNote()) total++
        return _confirmNoteLoss(total, qsTr("window"), true)
    }

    function deleteWindowNotes() {
        deleteOwnNote()
        for (var j = 0; j < tabsModel.count; j++)
            deleteTabNotes(tabRepeater.itemAt(j))
    }

    /// The window's own note alone.
    function deleteOwnNote() {
        var anchor = _noteTerminal(currentIndex)
        if (anchor && anchor.hasWindowNote()) anchor.deleteNote(true)
    }

    // Closes that would ask about notes and wait first for a note the daemon
    // has not answered for, which must not count as none: each { target, pane,
    // onePane, asked }. The target is a tab's root pane, or terminalWindow;
    // `pane` the terminal of the one pane a pane close is for (onePane), which
    // reads as null once destroyed; `asked` the notes the close asked for: each
    // { scope: "t", id } a tab's, by tab id, or { scope: "s" or "w", terminal }
    // a pane's or, through that pane, its window's. Run again, target found
    // again, once none of those is unknown.
    property var _noteWaits: []

    /// Before a close asks about notes: asks the daemon for those it counts
    /// and does not know yet, and returns true when the close must wait for
    /// them. `target` is a tab's root pane, or terminalWindow; `pane` the
    /// terminal of the one pane of that tab being closed, if that is all.
    /// Never with the prompt off, which asks nothing.
    function _waitForNotes(target, pane) {
        if (!target || !appSettings.confirmNoteDeletion) return false
        pane = pane || null
        var asked = _askForUnknownNotes(target, pane)
        if (asked.length === 0) return false
        var waits = []
        for (var j = 0; j < _noteWaits.length; j++) {
            var w = _noteWaits[j]
            if (w.target !== target || w.onePane !== !!pane || w.pane !== pane) waits.push(w)
        }
        _noteWaits = waits.concat([{ target: target, pane: pane, onePane: !!pane, asked: asked }])
        return true
    }

    /// For TerminalWindow's onClosing: as _waitForNotes, for every tab, their
    /// panes and the window's own note.
    function waitForWindowNotes() {
        return _waitForNotes(terminalWindow, null)
    }

    /// For SplitPane.closePane: as _waitForNotes, for the one pane whose
    /// terminal is `pane`.
    function waitForPaneNote(rootPane, pane) {
        return !!pane && _waitForNotes(rootPane, pane)
    }

    /// Asks the daemon for each note a close of `target`, or of its one pane
    /// `pane`, counts and does not know yet, and returns them (_noteWaits).
    function _askForUnknownNotes(target, pane) {
        var asked = []
        var askPane = function(t) {
            if (!t || t.noteKnown()) return
            asked.push({ scope: "s", terminal: t })
            t.fetchNote(false)
        }
        var askTab = function(index) {
            if (_tabNoteUnknownAt(index)) {
                var id = tabsModel.get(index).tabUuid
                asked.push({ scope: "t", id: id })
                sessionManager.fetchTabNote(id)
            }
            var rootPane = tabRepeater.itemAt(index)
            var leaves = rootPane ? rootPane.allLeaves() : []
            for (var i = 0; i < leaves.length; i++) askPane(leaves[i].terminal)
        }
        if (pane) {
            askPane(pane)
        } else if (target === terminalWindow) {
            for (var i = 0; i < tabsModel.count; i++) askTab(i)
            // The window's note, as confirmWindowNoteLoss reads it.
            var anchor = _noteTerminal(currentIndex)
            if (anchor && !anchor.windowNoteKnown()) {
                asked.push({ scope: "w", terminal: anchor })
                anchor.fetchNote(true)
            }
        } else {
            askTab(_indexOfRootPane(target))
        }
        return asked
    }

    /// Whether a note _askForUnknownNotes asked for is still not known. A pane
    /// that has gone has nothing more to say.
    function _noteStillUnknown(note) {
        if (note.scope === "t") {
            var row = rowForTabUuid(note.id)
            return row >= 0 && _tabNoteUnknownAt(row)
        }
        var t = note.terminal
        return !!t && !(note.scope === "w" ? t.windowNoteKnown() : t.noteKnown())
    }

    /// A note became known, or the connection came or went. On a later turn:
    /// a close's prompt must not open inside a daemon message's handler.
    function _noteWaitsMayGo() {
        if (_noteWaits.length > 0) Qt.callLater(_retryNoteWaits)
    }

    // One prompt at a time: a close's prompt runs a nested event loop, and a
    // wait that becomes ready meanwhile is looked at once it has closed.
    property bool _retryingNoteWaits: false

    function _retryNoteWaits() {
        if (_retryingNoteWaits) return
        _retryingNoteWaits = true
        try {
            for (;;) {
                var waiting = [], ready = []
                for (var i = 0; i < _noteWaits.length; i++) {
                    var w = _noteWaits[i], unknown = false
                    for (var k = 0; k < w.asked.length && !unknown; k++)
                        unknown = _noteStillUnknown(w.asked[k])
                    if (unknown) waiting.push(w)
                    else ready.push(w)
                }
                _noteWaits = waiting
                if (ready.length === 0) break
                // Each close starts again, and asks again for any note unknown by now.
                for (var j = 0; j < ready.length; j++) {
                    var r = ready[j]
                    if (r.target === terminalWindow) {
                        terminalWindow.close()
                    } else if (r.onePane) {
                        var leaf = _leafOfTerminal(r.pane)
                        if (leaf) leaf._rootPane().closePane(leaf)      // else it went meanwhile
                    } else {
                        var index = _indexOfRootPane(r.target)
                        if (index >= 0) closeTab(index)     // else its tab went meanwhile
                    }
                }
            }
        } finally {
            _retryingNoteWaits = false
        }
    }

    /// `fromRemote`: the close was requested by a remote client,
    /// which has already asked the user. Prompting again here would put a modal
    /// on a screen nobody is looking at and leave the close hanging until someone
    /// walks over to the Mac. The notes are still deleted either way.
    /// `unkept`: not kept for Reopen Closed Tab (dropFreshTab).
    function closeTab(index, fromRemote, unkept) {
        if (index < 0 || index >= tabsModel.count)
            return
        if (tabsModel.count <= 1) {
            // The window path owns the prompt from here: closing the last tab
            // closes the window, and asking in both places asks twice.
            if (fromRemote) terminalWindow.closeFromRemote()
            else terminalWindow.close()
            return
        }
        // Hold the PANE, not the number. The prompt below runs a nested event
        // loop and the tab can be moved or closed underneath it.
        var doomedPane = tabRepeater.itemAt(index)
        if (!fromRemote && _waitForNotes(doomedPane, null)) return
        if (!fromRemote && !confirmTabNoteLoss(doomedPane)) return
        // Its files with changes not saved: Save, Don't Save or Cancel each.
        // A remote client's close and an AI tool's ask nothing: where those
        // changes may not go, the close is refused before it comes here.
        if (!fromRemote && doomedPane && !doomedPane.confirmUnsavedFiles()) return
        index = _indexOfRootPane(doomedPane)
        if (index < 0) return          // it went away while we were asking
        if (!unkept) appRoot.rememberClosedTab(_closedTabRecord(index))    // before its notes go
        deleteTabNotes(doomedPane)

        // Everything from here until the index settles is structural: the
        // selection moves because a tab vanished, not because the user chose one.
        _structuralSelection = true
        var wasCurrent = (index === tabBar.currentIndex)

        // DESTROY daemon sessions for the closing tab
        var rootPane = doomedPane
        if (rootPane) {
            rootPane.destroyAllSessions()
            // With no daemon its shell ended there and then, and the tab with it.
            index = _indexOfRootPane(rootPane)
            if (index < 0) return

            // Invalidate all connection tokens and mark panes dead BEFORE
            // the model removal triggers the Repeater's destruction cascade.
            // Without this, property teardowns during destruction fire signal
            // handlers that walk parentSplitPane into partially-destroyed
            // objects (crash when a remote client closes the focused tab).
            var leaves = rootPane.allLeaves()
            for (var i = 0; i < leaves.length; i++) {
                leaves[i]._alive = false
                if (leaves[i].terminal && leaves[i].terminal._connectionToken)
                    leaves[i].terminal._connectionToken.valid = false
                if (leaves[i].browser && leaves[i].browser._connectionToken)
                    leaves[i].browser._connectionToken.valid = false
                if (leaves[i].simulator && leaves[i].simulator._connectionToken)
                    leaves[i].simulator._connectionToken.valid = false
                if (leaves[i].android && leaves[i].android._connectionToken)
                    leaves[i].android._connectionToken.valid = false
                if (leaves[i].fileView && leaves[i].fileView._connectionToken)
                    leaves[i].fileView._connectionToken.valid = false
            }
            rootPane._alive = false
        }

        _removeRow(index, wasCurrent)
    }

    /// Row `index`, the one selected if `wasCurrent`, goes: its tab closed, or
    /// gone to another window. With _structuralSelection set.
    function _removeRow(index, wasCurrent) {
        // The window's profile is that tab's, and its row is gone: saved to
        // the row by its number, it would replace the next tab's
        // (tabBar.onCurrentIndexChanged).
        if (wasCurrent) _previousIndex = -1
        tabsModel.remove(index)
        // Membership changed: the cached per-tab counts that fed totalBadgeCount
        // no longer describe the model, and no surviving pane emits anything.
        _updateTotalBadge()

        // currentIndex is read AFTER the removal, and when the tab being closed
        // was the current one the TabBar has already dropped its selection to -1.
        // Math.min(-1, n) is -1, so the old code wrote that straight back and the
        // window was left with NO tab selected -- reproducible by typing `exit` in
        // the active tab.
        //
        // Only the invalid case is corrected here. When the TabBar has kept a
        // usable index it is left alone: Qt already shifts it for removals below
        // the selection, and second-guessing that would double-count.
        var newIndex = tabBar.currentIndex
        if (newIndex < 0 || newIndex >= tabsModel.count)
            newIndex = Math.min(index, tabsModel.count - 1)   // the tab that took its slot
        newIndex = Math.max(0, newIndex)
        tabBar.currentIndex = newIndex
        _structuralSelection = false
        _previousIndex = newIndex

        // ...and again after the event loop turn. TabBar is a Container that
        // recomputes its OWN currentIndex as the Repeater destroys the removed
        // delegate, which happens after this function returns -- so the value set
        // above is correct for an instant and then discarded, leaving the bar with
        // nothing selected. Reproducible by typing `exit` in the active tab.
        //
        // The deferred pass only acts when the index is INVALID, so it cannot
        // fight a legitimate selection the user or Qt made in between.
        var desired = newIndex
        Qt.callLater(function() {
            if (tabsModel.count <= 0) return
            var fixed = Math.max(0, Math.min(desired, tabsModel.count - 1))
            // MEASURED: closing the CURRENT tab leaves currentIndex numerically
            // unchanged (0 -> 0) because the tab below shifts up into the slot.
            // onCurrentIndexChanged therefore never fires, and TabBar -- a
            // Container that marks its current button on that transition -- never
            // re-marks one against the NEW delegates. The bar renders with nothing
            // selected while the index is perfectly valid and the StackLayout shows
            // the right pane, which is exactly the reported symptom.
            //
            // Force the transition the unchanged value denied us. -1 is a legal
            // Container state (no current item) and the onCurrentIndexChanged
            // handler already guards `currentIndex >= 0` before touching profiles.
            if (tabBar.currentIndex === fixed)
                tabBar.currentIndex = -1
            tabBar.currentIndex = fixed
            _previousIndex = fixed
        })

        if (wasCurrent) {
            loadTabProfile(newIndex)
        }
        broadcastAllTabMetadata()
    }

    // ---- A tab put in another window (main.qml moveTab) ----
    // giveTab() of the window it leaves, takeTab() of the one it goes to, then
    // tabGiven() of the first, in one turn. Its root pane goes as it is, with
    // all that runs in it (TabPane): nothing is closed, attached again or
    // started. Its row goes along, and what the window keeps of the notes of
    // the tab and its panes.

    function moveTabToNewWindow(index) {
        appRoot.moveTabForPerson(terminalWindow, tabIdAt(index), null, -1, null)
    }

    /// Whether tab `index` can go now: not while a tab or pane is being added
    /// here (_canRearrange), or one of its panes split, nor while a change of
    /// the window's note waits for an answer that comes through one of them,
    /// nor, the only tab, before it is known whether the window has a note
    /// (confirmEmptied).
    function canGiveTab(index) {
        var root = tabRepeater.itemAt(index)
        if (!root || !_canRearrange() || root._rearrangeBlocked()) return false
        var anchor = tabsModel.count === 1 ? _noteTerminal(index) : null
        if (anchor && !anchor.windowNoteKnown()) return false
        for (var key in _pendingNotes)
            if (_pendingNotes[key].scope === "w" && _tabIndexForSession(_pendingNotes[key].id) === index)
                return false
        return true
    }

    /// Tab `index`, for the other window's takeTab(). Its row stays until
    /// tabGiven(), and with it the profile this window shows: a pane that has
    /// none of its own, such as an editor, shows its window's on the way too.
    function giveTab(index) {
        var root = tabRepeater.itemAt(index)
        _cancelDrag()
        if (_paneMoveRoot === root) endPaneMove(null)
        if (paneDimPopup.rootPane === root) paneDimPopup.close()
        root._settleSlides()
        // Expanded by this window's lock, not by the person.
        if (expandLocked) root._retractAll(false)
        if (index === tabBar.currentIndex) saveCurrentTabProfile(index)
        var row = {}, entry = tabsModel.get(index)
        for (var role in entry) row[role] = entry[role]
        var given = { row: row, pane: root, expanded: !!sidebarExpandedTabs[row.tabUuid],
                      drafts: {}, pending: {}, windowDraft: null, generation: _draftGeneration }

        var ids = {}, leaves = root.allLeaves()
        ids[row.tabUuid] = true
        for (var i = 0; i < leaves.length; i++)
            if (leaves[i].terminal && leaves[i].terminal.getDaemonSessionId())
                ids[leaves[i].terminal.getDaemonSessionId()] = true
        for (var d in _unsavedDrafts) {
            var bar = d.lastIndexOf("|")
            if (!ids[d.substring(0, bar)]) continue
            if (d.substring(bar + 1) === "w") given.windowDraft = _unsavedDrafts[d]
            else given.drafts[d] = _unsavedDrafts[d]
            delete _unsavedDrafts[d]
        }
        for (var p in _pendingNotes) {
            if (!ids[_pendingNotes[p].id]) continue
            given.pending[p] = _pendingNotes[p]
            delete _pendingNotes[p]
        }

        root.leaveWindow()
        return given
    }

    /// The row of the tab `given`, which another window has taken, goes.
    function tabGiven(given) {
        var index = rowForTabUuid(given.row.tabUuid)
        if (index < 0) return
        _structuralSelection = true
        _removeRow(index, index === tabBar.currentIndex)
        // This window's note stays, its draft reached through a pane still here.
        var anchor = given.windowDraft ? _noteTerminal(currentIndex) : null
        if (anchor) {
            _unsavedDrafts[_draftKey(anchor.getDaemonSessionId(), "w")] = given.windowDraft
            _refreshNoteBadgeAt(currentIndex)
        }
    }

    // The tab takeTab() is adding a row for: the row's place takes its pane
    // in, and makes none (tabHosts).
    property var _arriving: null

    /// The tab another window gave, in row `at` (-1: the last), selected with
    /// `select`. Its row.
    function takeTab(given, at, select) {
        var shown = tabsModel.count > 0 ? tabsModel.get(currentIndex).tabUuid : ""
        // To be shown, it finds its profile here as it comes in, and its panes
        // that show the window's change nothing.
        var loaded = (shown === "" || select) && !!given.row.profileString
        if (loaded) {
            saveCurrentTabProfile(currentIndex)
            _isLoadingTabProfile = true
            _loadWindowProfile(given.row)
            _isLoadingTabProfile = false
        }
        // Added last and then moved, as reopenClosedTab does, the tab in front
        // staying so and no profile switched on the way.
        _dragActive = true
        _arriving = given
        tabsModel.append(given.row)
        _arriving = null
        var last = tabsModel.count - 1
        var row = at < 0 ? last : Math.min(at, last)
        if (row < last) tabsModel.move(last, row, 1)
        var front = shown === "" ? row : rowForTabUuid(shown)
        tabBar.currentIndex = front
        // The profile of the tab in front is saved, and the window's another's.
        _previousIndex = loaded ? -1 : front
        _dragActive = false

        for (var d in given.drafts) _unsavedDrafts[d] = given.drafts[d]
        for (var p in given.pending) _pendingNotes[p] = given.pending[p]
        _draftGeneration = Math.max(_draftGeneration, given.generation)
        if (given.expanded) {
            var expanded = Object.assign({}, sidebarExpandedTabs)
            expanded[given.row.tabUuid] = true
            sidebarExpandedTabs = expanded
        }
        if (shown === "") loadTabProfile(row)
        else if (select) tabBar.currentIndex = row
        _updateTotalBadge()
        _refreshNoteBadgeAt(row)
        broadcastAllTabMetadata()
        sendTabPaneMetas(row)
        if (expandLocked) Qt.callLater(_applyExpandLock)
        return row
    }

    /// Before this window's only tab goes to another, and the window closes:
    /// whether it may. Its note has nowhere to go, and is deleted
    /// (deleteOwnNote) if the person agrees; without `ask`, for an AI tool, it
    /// stays. Deletes nothing itself.
    function confirmEmptied(ask) {
        var anchor = _noteTerminal(currentIndex)
        return !anchor || !anchor.hasWindowNote() || (ask && _confirmNoteLoss(1, qsTr("window"), false))
    }

    // Deferred split-tree data for session restore (consumed by _restoreTimer)
    property var _pendingRestore: null

    function restoreTabs(tabs, activeTabIndex, windowTitle, savedWindowUuid, savedFounder) {
        // Migrate a legacy snapshot once: choose the first saved pane before
        // any reorder, then remap its session id when it is reattached.
        var first = tabs.length ? tabs[0].splitTree : null
        while (first && first.type !== "leaf") first = first.child1
        _noFounder = savedFounder === "none"
        windowFounderSession = _noFounder ? "" : savedFounder || (first ? first.sessionId : "") || ""
        _windowFounderChosen = _noFounder || windowFounderSession !== ""
        customWindowTitle = windowTitle || ""
        // Adopting the saved uuid is what makes a RESTORED window still find its
        // note. Minting a fresh one here would silently orphan it.
        if (savedWindowUuid)
            windowUuid = savedWindowUuid
        else if (windowUuid === "")
            windowUuid = appRoot.mintUuid()   // state saved before windows had one

        // Stage 1: Append all tabs to the model (synchronous — Repeater creates items)
        var used = {}
        var adoptions = []
        for (var i = 0; i < tabs.length; i++) {
            var profile = tabs[i].profileString || defaultProfileString
            // The saved id, so the tab still finds its note. A second tab
            // saved with the same id gets a new one: the note stays with the
            // first.
            var tabId = tabs[i].tabUuid
            if (!_isLowerUuid(tabId)) {
                // Saved before tabs had ids, when the tab's note was its
                // focused pane's. That note becomes the tab note (TAB_ADOPT),
                // and the tab's id is the id it comes from (sources[0]), not a
                // new one: should the app quit before this tab id is saved,
                // the next launch derives the same one and finds the note
                // already moved.
                var sources = _savedNoteSources(tabs[i].splitTree)
                tabId = sources.length > 0 && !used[sources[0]] ? sources[0] : appRoot.mintUuid()
                if (sources.length > 0)
                    adoptions.push({tabId: tabId, sources: sources})
            } else {
                if (used[tabId])
                    tabId = appRoot.mintUuid()
                // An adoption still waiting when this was saved (captureState).
                // The daemon does nothing if it was done.
                var waiting = tabs[i].adoptSources
                if (Array.isArray(waiting) && waiting.length > 0)
                    adoptions.push({tabId: tabId, sources: waiting})
            }
            used[tabId] = true
            tabsModel.append({
                title: "", customTitle: tabs[i].customTitle || "",
                currentDir: "", foregroundProcess: "", foregroundProcessLabel: "",
                badgeCount: 0, remoteControlled: false, hasNote: false, noteUnsaved: false, initialWorkDir: "",
                initialCommand: "", openedInBackground: false, openToken: "",
                profileString: profile, profileIndex: tabs[i].profileIndex || 0,
                autoAnswer: tabs[i].autoAnswer || "inherit",
                tabUuid: tabId
            })
        }

        // Stage 2: Defer split tree restoration to next event loop (items exist now)
        _pendingRestore = {tabs: tabs, activeTabIndex: activeTabIndex, adoptions: adoptions}
        _restoreTimer.start()
    }

    /// Whether `s` is an id as the daemon writes them: a lowercase uuid.
    function _isLowerUuid(s) {
        if (typeof s !== "string" || s.length !== 36) return false
        for (var i = 0; i < 36; i++) {
            var c = s.charAt(i)
            if (i === 8 || i === 13 || i === 18 || i === 23) {
                if (c !== "-") return false
            } else if (!((c >= "0" && c <= "9") || (c >= "a" && c <= "f"))) {
                return false
            }
        }
        return true
    }

    /// The session ids the notes of a saved split tree may be kept under, in
    /// the order TAB_ADOPT prefers them: the focused pane, then every pane in
    /// allLeaves() order. Each pane gives its saved id, then the older ids of a
    /// note migration never confirmed (noteLineageFrom), newest first. Uuids
    /// only, once each, at most 64 (TAB_ADOPT_MAX_SOURCES in local_protocol.h).
    function _savedNoteSources(tree) {
        var leaves = []
        var walk = function(node) {
            if (!node) return
            if (node.type === "leaf") {
                leaves.push(node)
            } else {
                walk(node.child1)
                walk(node.child2)
            }
        }
        walk(tree)
        for (var i = 0; i < leaves.length; i++) {
            if (leaves[i].isFocused) {
                leaves.unshift(leaves.splice(i, 1)[0])
                break
            }
        }
        var sources = []
        var seen = {}
        for (var j = 0; j < leaves.length; j++) {
            var lineage = String(leaves[j].noteLineageFrom || "").split(",").reverse()
            var ids = [leaves[j].sessionId].concat(lineage)
            for (var k = 0; k < ids.length; k++) {
                if (sources.length >= 64) return sources
                if (_isLowerUuid(ids[k]) && !seen[ids[k]]) {
                    seen[ids[k]] = true
                    sources.push(ids[k])
                }
            }
        }
        return sources
    }

    // Stage 2, in two turns of the event loop: the tab in front first, shown
    // and focused, so it can be used while the others are rebuilt; then the
    // others in their order (_restoreRestTimer). A window's restore holds the
    // tabs as they are (_restoreMode refuses rearranging them), and each
    // window takes its own turns, so every window's front tab comes before
    // the rest of the first. The tab items are taken now, as the rows they
    // were made for.
    Timer {
        id: _restoreTimer
        interval: 0; repeat: false
        onTriggered: {
            if (!_pendingRestore) return
            var data = _pendingRestore
            _pendingRestore = null

            // Before any pane is built: a pane sends its note migration as soon
            // as it has a session id, and a migration that went first would
            // copy the note the tab is taking to the new session as well.
            var adoptions = data.adoptions || []
            for (var a = 0; a < adoptions.length; a++)
                sessionManager.adoptTabNote(adoptions[a].tabId, adoptions[a].sources)

            var front = data.activeTabIndex >= 0 && data.activeTabIndex < tabsModel.count ? data.activeTabIndex : -1
            data.roots = []
            for (var i = 0; i < data.tabs.length; i++) data.roots.push(tabRepeater.itemAt(i))
            if (front >= 0) {
                _restoreTabTree(data, front)
                tabBar.currentIndex = front
                loadTabProfile(front)
                _focusActiveTabTimer.start()
            }
            data.front = front
            _restoreRest = data
            _restoreRestTimer.start()
        }
    }
    property var _restoreRest: null
    Timer {
        id: _restoreRestTimer
        interval: 0; repeat: false
        onTriggered: {
            if (!_restoreRest) return
            var data = _restoreRest
            _restoreRest = null
            for (var i = 0; i < data.tabs.length; i++)
                if (i !== data.front) _restoreTabTree(data, i)

            // Stage 3: Finalize — set active tab, clear restore mode
            if (data.activeTabIndex >= 0 && data.activeTabIndex < tabsModel.count)
                tabBar.currentIndex = data.activeTabIndex
            _previousIndex = tabBar.currentIndex
            terminalWindow._restoreMode = false
            terminalWindow._wasRestored = true
            terminalWindow._pendingRestoreRefresh = true
            loadTabProfile(tabBar.currentIndex)
            broadcastAllTabMetadata()
            fetchTabNotes()
            // Seed the restored per-tab auto-answer policy onto every leaf (the
            // daemon defaults each restored session to OFF, so a re-push is
            // mandatory; the per-session send lands on onSessionIdChanged).
            refreshAllAutoAnswer()
            _focusActiveTabTimer.start()
            // Every saved session in this window has now been attached or found
            // gone, so panes waiting to start a new shell may go ahead once the
            // other restoring windows are done too. See startShellWhenAllowed().
            appRoot.releaseShellCreation(terminalWindow)
        }
    }
    /// Tab `i` of a restore (_restoreTimer) rebuilt from its saved tree, in
    /// the tab item made for it; none if that is gone.
    function _restoreTabTree(data, i) {
        var splitTree = data.tabs[i].splitTree
        var rootPane = data.roots[i]
        if (!splitTree || !rootPane) return
        rootPane.restoreFromTree(splitTree, {
            tabIndex: i,
            windowId: windowId,
            customTitle: data.tabs[i].customTitle || "",
            customWindowTitle: customWindowTitle
        })
    }

    // Restore can finish before the active pane gets the final focus handoff.
    // Reassert focus once the restored tabs and panes have settled.
    Timer {
        id: _focusActiveTabTimer
        interval: 100; repeat: false
        onTriggered: {
            terminalWindow.focusActivePaneLater()
        }
    }

    function loadProfileForCurrentTab(profileString) {
        _isLoadingTabProfile = true
        var root = currentRootSplitPane()
        var leaf = root ? root.focusedLeaf() : null
        if (leaf && !leaf.paneProfileSettings) leaf = null
        if (leaf) _keepPaneZoom(leaf)
        terminalWindow.profileSettings.loadFromString(profileString)
        // Apply to the focused pane
        if (leaf) {
            leaf.paneProfileSettings.loadFromString(profileString)
            leaf.paneProfileSettings.currentProfileIndex =
                terminalWindow.profileSettings.currentProfileIndex
            leaf._profileKey = profileString
            leaf._profileKeyIndex = leaf.paneProfileSettings.currentProfileIndex
            // The zoom this pane had in that profile, as it was left, the
            // profile not saved since; as a zoom, the profile then shows
            // as changed.
            var zoom = leaf._profileZooms[profileString]
            if (zoom !== undefined) {
                leaf.paneProfileSettings.fontScaling = zoom
                terminalWindow.profileSettings.fontScaling = zoom
                leaf._zoomed = true
            }
        }
        if (appRoot.activeTerminalWindow === terminalWindow) {
            terminalWindow.profileSettings.syncToAppSettings()
        }
        _isLoadingTabProfile = false
        if (tabBar.currentIndex >= 0 && tabBar.currentIndex < tabsModel.count) {
            tabsModel.setProperty(tabBar.currentIndex, "profileString",
                                  terminalWindow.profileSettings.composeProfileString())
            tabsModel.setProperty(tabBar.currentIndex, "profileIndex",
                                  terminalWindow.profileSettings.currentProfileIndex)
        }
    }

    /// The terminal's zoom of `leaf`, zoomed in the profile it leaves, kept
    /// for that profile (SplitPane._profileZooms); a profile it was not
    /// picked in by a menu here is the one its index names.
    function _keepPaneZoom(leaf) {
        if (!leaf._zoomed) return
        leaf._zoomed = false
        var key = leaf._profileKey
        var list = appSettings.profilesList, index = leaf.paneProfileSettings.currentProfileIndex
        // Another loaded since, from Settings, or its row moved.
        if (index !== leaf._profileKeyIndex) key = ""
        if (key === "" && index >= 0 && index < list.count) key = list.get(index).obj_string
        if (key !== "") leaf._profileZooms[key] = leaf.paneProfileSettings.fontScaling
    }
    /// The text of `terminal`, in one of the panes here, at `scaling`. The
    /// focused pane's goes the way of Zoom In and Zoom Out.
    function zoomTerminal(terminal, scaling) {
        var leaf = terminal._owningPane, root = currentRootSplitPane()
        if (!leaf || !leaf.paneProfileSettings) return
        leaf._zoomed = true
        var focused = !!root && root.focusedLeaf() === leaf
        if (focused && appRoot.activeTerminalWindow === terminalWindow) {
            appSettings.fontScaling = scaling
            terminalWindow.profileSettings.syncFromAppSettings()
        } else if (focused) terminalWindow.profileSettings.fontScaling = scaling
        leaf.paneProfileSettings.fontScaling = scaling
    }
    /// View > Zoom In or Zoom Out, of the terminal's text in the pane focused.
    function terminalZoomed() {
        var root = currentRootSplitPane()
        var leaf = root ? root.focusedLeaf() : null
        if (leaf && leaf.paneProfileSettings) leaf._zoomed = true
    }

    /// Saves the window's profile into tab `index`'s row, or `paneProfile`, for
    /// a tab not shown: the window's is not its own (SplitPane._syncPaneToWindow).
    function saveCurrentTabProfile(index, paneProfile) {
        var ps = paneProfile || terminalWindow.profileSettings
        if (index >= 0 && index < tabsModel.count) {
            tabsModel.setProperty(index, "profileString", ps.composeProfileString())
            tabsModel.setProperty(index, "profileIndex", ps.currentProfileIndex)
        }
    }

    /// The window's profile is the one of `row`, a row of tabsModel.
    function _loadWindowProfile(row) {
        terminalWindow.profileSettings.loadFromString(row.profileString)
        terminalWindow.profileSettings.currentProfileIndex = row.profileIndex
    }

    function loadTabProfile(index) {
        if (index < 0 || index >= tabsModel.count) return
        var entry = tabsModel.get(index)
        if (!entry.profileString || entry.profileString === "") return

        _isLoadingTabProfile = true
        _loadWindowProfile(entry)

        // Push to the focused pane (ensures initial load sets the saved profile)
        var root = tabRepeater.itemAt(index)
        if (root) {
            var leaf = root.focusedLeaf()
            if (leaf && leaf.paneProfileSettings) {
                leaf.paneProfileSettings.loadFromString(entry.profileString)
                leaf.paneProfileSettings.currentProfileIndex = entry.profileIndex
            }
        }

        if (appRoot.activeTerminalWindow === terminalWindow) {
            terminalWindow.profileSettings.syncToAppSettings()
            appSettings._profileSnapshot = appSettings.composeProfileString()
        }
        _isLoadingTabProfile = false
    }

    Connections {
        target: terminalWindow.profileSettings
        function onProfileChanged() {
            if (!tabsRoot._initialized) return
            var idx = tabBar.currentIndex
            if (idx < 0 || idx >= tabsModel.count) return

            if (!tabsRoot._isLoadingTabProfile) {
                tabsRoot.saveCurrentTabProfile(idx)
                // Propagate settings/menu changes to the focused pane
                var root = currentRootSplitPane()
                if (root && !root._syncingPaneProfile) {
                    var leaf = root.focusedLeaf()
                    if (leaf && leaf._alive && leaf.paneProfileSettings
                            && typeof leaf.paneProfileSettings.loadFromString === "function") {
                        leaf.paneProfileSettings.loadFromString(
                            terminalWindow.profileSettings.composeProfileString())
                        leaf.paneProfileSettings.currentProfileIndex =
                            terminalWindow.profileSettings.currentProfileIndex
                    }
                }
            }
        }
    }

    ListModel {
        id: tabsModel
    }

    // The tabs' root panes by row, as a Repeater gives its items: the tab
    // sidebar takes it for one (TabSidebar panes). Each is in its tab's place
    // (tabHosts).
    QtObject {
        id: tabRepeater
        readonly property int count: tabHosts.count
        signal itemAdded(int index, Item item)
        signal itemRemoved(int index, Item item)
        function itemAt(index) {
            var host = tabHosts.itemAt(index)
            return host ? host.pane : null
        }
    }

    function resetCustomTitle(tabIndex) {
        if (tabIndex >= 0 && tabIndex < tabsModel.count) {
            tabsModel.setProperty(tabIndex, "customTitle", "")
        }
        broadcastAllTabMetadata()
    }

    function broadcastAllTabMetadata() {
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane) continue
            var entry = tabsModel.get(i)
            // The daemon and the AI tools know the panes with a session only:
            // browser, simulator, Android and file panes are left out of the
            // count, the indexes and the places, and such a main pane hands
            // its part to the first other.
            var leaves = rootPane.allLeaves().filter(function(l) {
                return !l.isBrowser && !l.isSimulator && !l.isAndroid && !l.isFile
            })
            var places = panePlaceWords(_withoutBrowserPanes(rootPane))
            var mainLeaf = rootPane.mainLeaf()
            if (mainLeaf && (mainLeaf.isBrowser || mainLeaf.isSimulator || mainLeaf.isAndroid || mainLeaf.isFile))
                mainLeaf = leaves.length > 0 ? leaves[0] : null
            for (var j = 0; j < leaves.length; j++) {
                var term = leaves[j].terminal
                if (term) {
                    term.tabIndex = i
                    term.windowId = windowId
                    term.customTitle = entry.customTitle || ""
                    term.customWindowTitle = customWindowTitle
                    // Which tab and which of its panes this is, for the daemon
                    // and the AI tools: the tab by its id, the pane by where it
                    // sits and what the person named it.
                    term.tabUuid = entry.tabUuid || ""
                    term.paneIndex = j
                    term.paneCount = leaves.length
                    term.paneMain = leaves[j] === mainLeaf
                    term.paneOrchestrator = leaves[j].orchestratorSetBy
                    term.panePlace = places[j] || ""
                    term.paneName = leaves[j].paneName || ""
                }
            }
        }
        // Which terminal pane each browser pane belongs to may have changed.
        appRoot.publishBrowserPanesSoon()
    }

    /// Right after a split, every pane of the tab sends its META at once,
    /// with the new count, its index and its place, rather than on a later
    /// turn or the poll. Until those METAs come, the daemon still has the old
    /// count for the other panes, and takes a new pane it has not been told
    /// about for a tab of its own (list_tabs, the whole-tab close). A pane
    /// whose session id has not come yet sends nothing here; it sends when
    /// its id comes.
    function sendTabPaneMetas(tabIndex) {
        var rootPane = tabRepeater.itemAt(tabIndex)
        if (!rootPane) return
        var leaves = rootPane.allLeaves()
        for (var j = 0; j < leaves.length; j++)
            if (leaves[j].terminal)
                leaves[j].terminal.sendMetaNow()
    }

    /// Where each pane of a tab sits, in allLeaves() order: "left",
    /// "top-right", "middle"... A tab's only pane has no place (""). Worked out
    /// from the split structure alone, every split counted as halves, so
    /// dragging a divider never changes a pane's place.
    function panePlaceWords(rootPane) {
        var boxes = []
        function walk(node, x0, y0, x1, y1) {
            if (!node) return
            if (node.isLeaf) { boxes.push([x0, y0, x1, y1]); return }
            if (node.splitOrientation === Qt.Horizontal) {
                walk(node.child1, x0, y0, (x0 + x1) / 2, y1)
                walk(node.child2, (x0 + x1) / 2, y0, x1, y1)
            } else {
                walk(node.child1, x0, y0, x1, (y0 + y1) / 2)
                walk(node.child2, x0, (y0 + y1) / 2, x1, y1)
            }
        }
        // By thirds: centred in the outer third of an axis is that side of it.
        function side(lo, hi, low, high) {
            if (lo === 0 && hi === 1) return ""       // spans the whole axis
            var c = (lo + hi) / 2
            return c < 1 / 3 ? low : (c > 2 / 3 ? high : "middle")
        }
        walk(rootPane, 0, 0, 1, 1)
        var words = []
        for (var i = 0; i < boxes.length; i++) {
            var h = side(boxes[i][0], boxes[i][2], "left", "right")
            var v = side(boxes[i][1], boxes[i][3], "top", "bottom")
            if (h === "middle" && v === "middle") words.push("center")
            else if (h !== "" && v !== "") words.push(v + "-" + h)
            else words.push(v + h)
        }
        return words
    }

    /// How a tab is split, its panes by their place in allLeaves() order from
    /// 0: "|" between those side by side, "/" between one above another, a
    /// split within another in parentheses, as "0|(1/2)".
    function paneLayout(rootPane) {
        var next = 0
        function walk(node, within) {
            if (node.isLeaf) return String(next++)
            var mark = node.splitOrientation === Qt.Horizontal ? "|" : "/"
            var both = walk(node.child1, mark) + mark + walk(node.child2, mark)
            return within === "" || within === mark ? both : "(" + both + ")"
        }
        return walk(rootPane, "")
    }

    /// The part of its tab each pane has, in allLeaves() order, every kind of
    /// pane: { x, y, w, h }, each a share of the tab, 0 to 1, from its left and
    /// top. From the splits as their dividers are (SplitPane._splitRatio),
    /// also in a tab never shown; an expanded pane has the part it has when
    /// it is not.
    function paneShares(rootPane) {
        var shares = []
        function walk(node, x, y, w, h) {
            if (!node) return
            if (node.isLeaf) { shares.push({ x: x, y: y, w: w, h: h }); return }
            var first = node._splitRatio()
            if (node.splitOrientation === Qt.Horizontal) {
                walk(node.child1, x, y, w * first, h)
                walk(node.child2, x + w * first, y, w * (1 - first), h)
            } else {
                walk(node.child1, x, y, w, h * first)
                walk(node.child2, x, y + h * first, w, h * (1 - first))
            }
        }
        walk(rootPane, 0, 0, 1, 1)
        return shares
    }
    /// The rows and columns the panes with these shares (paneShares) are in,
    /// for a grid with a cell for each: [column, its end, row, its end] for
    /// each pane, counted from 1 as a grid's lines are. Edges less than a
    /// twenty-fifth of the tab apart are one line, dividers set about level by
    /// hand, so that these change only as the order of the rows or columns
    /// does; but never both edges of one pane, which would leave it no cell.
    function _gridPlaces(shares) {
        // The line each edge along an axis is on, by the edge.
        function lines(at, size) {
            var starts = [], ends = [], line = {}, count = 0, first = -1
            for (var i = 0; i < shares.length; i++) {
                starts.push(edge(shares[i][at]))
                ends.push(edge(shares[i][at] + shares[i][size]))
            }
            starts.concat(ends).sort(function(a, b) { return a - b }).forEach(function(e) {
                if (line[e] !== undefined) return
                var closes = ends.some(function(end, i) { return end === e && starts[i] >= first })
                if (count === 0 || closes || e - first > 0.04) {
                    count++
                    first = e
                }
                line[e] = count
            })
            return line
        }
        // As the sums of shares come out, to a millionth.
        function edge(share) { return Math.round(share * 1e6) / 1e6 }
        var columns = lines("x", "w"), rows = lines("y", "h")
        return shares.map(function(s) {
            return [columns[edge(s.x)], columns[edge(s.x + s.w)], rows[edge(s.y)], rows[edge(s.y + s.h)]]
        })
    }

    // --- Orchestrator -----------------------------------------------------------
    //
    // One pane of a tab can be its Orchestrator: the AI tool in it gives out
    // the work, to panes it opens or was handed, and does none itself. The
    // mark is the pane's (SplitPane.orchestratorSetBy) and gives the tool no
    // right over any other. In a tab of its own the pane keeps it.

    /// The Orchestrator among `rootPane`'s panes; null when none is.
    function orchestratorOf(rootPane) {
        return rootPane.allLeaves().find(function(l) { return l.orchestratorSetBy !== "" }) || null
    }

    /// Make `leaf`, a terminal pane, its tab's Orchestrator, set by `by`,
    /// "person" or "ai", in place of the one the tab has; or, `by` being "",
    /// no longer. `rules` is the id of its set of rules, the standard one
    /// when left out for a pane that has none. The AI tools whose role it
    /// changes are told so. Whether an AI tool may ask for it is asked
    /// before: nothing is refused here.
    function setOrchestrator(leaf, by, rules) {
        if (!leaf || !leaf.terminal) return
        var had = leaf.orchestratorRules
        if (by === "" || rules === undefined) rules = by === "" ? "" : had
        if (leaf.orchestratorSetBy === by && had === rules) return
        var before = orchestratorOf(leaf._rootPane())
        if (before) {
            before.orchestratorSetBy = ""
            before.orchestratorRules = ""
        }
        leaf.orchestratorSetBy = by
        leaf.orchestratorRules = rules
        broadcastAllTabMetadata()     // the daemon is told of the mark
        var now = by !== "" ? leaf : null
        var limit = appSettings.orchestratorPaneLimit
        var set = Orchestrator.setOf(appSettings.orchestratorRuleSets, rules)
        if (before === now) {         // the same pane: set by another, or other rules
            if (now && had !== rules) _tellOrchestrator(now, Orchestrator.asMessage(Orchestrator.changed(limit, set)))
            return
        }
        if (before) _tellOrchestrator(before, Orchestrator.ended())
        if (now) _tellOrchestrator(now, Orchestrator.asMessage(Orchestrator.begins(by, limit, set)))
    }

    // As a message from CRT Plus: the daemon types one line for it into the
    // pane, once the person does not type there, no question waits and the
    // prompt box holds nothing, and the tool reads the message.
    function _tellOrchestrator(leaf, text) {
        sessionManager.sendCrtPlusNotice(leaf.terminal.getDaemonSessionId(), text)
    }
    /// Tell each tab's Orchestrator what `textFor` gives for the id of its set
    /// of rules, "" for nothing.
    function tellOrchestrators(textFor) {
        for (var i = 0; i < tabRepeater.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            var leaf = rootPane ? orchestratorOf(rootPane) : null
            var text = leaf && leaf.terminal ? textFor(leaf.orchestratorRules) : ""
            if (text !== "") _tellOrchestrator(leaf, text)
        }
    }

    /// `node`'s split tree as panePlaceWords walks it, without its browser
    /// and simulator panes: a split with nothing but such panes on one side
    /// is its other side alone. Null when only such panes are left.
    function _withoutBrowserPanes(node) {
        if (!node) return null
        if (node.isLeaf) return node.isBrowser || node.isSimulator || node.isAndroid || node.isFile ? null : node
        var a = _withoutBrowserPanes(node.child1), b = _withoutBrowserPanes(node.child2)
        if (!a || !b) return a || b
        return { isLeaf: false, splitOrientation: node.splitOrientation, child1: a, child2: b }
    }

    // Auto-answer permission policy (Phase 1 plumbing). The Mac holds the
    // per-tab tri-state (inherit/on/off); the daemon holds one effective bool
    // per session. Resolve the effective bool for a tab and deliver it to every
    // leaf of that tab (splits included). autoAnswerPermissions is a GLOBAL app
    // setting — never route it through the pane-local profileSettings.
    function pushAutoAnswerPolicy(tabIndex) {
        if (tabIndex < 0 || tabIndex >= tabsModel.count) return
        var rootPane = tabRepeater.itemAt(tabIndex)
        if (!rootPane) return
        var tri = tabsModel.get(tabIndex).autoAnswer || "inherit"
        var eff = (tri === "inherit") ? appSettings.autoAnswerPermissions
                                      : (tri === "on")
        var leaves = rootPane.allLeaves()
        for (var j = 0; j < leaves.length; j++) {
            var term = leaves[j].terminal
            if (!term) continue
            // Skip a pane a remote client set explicitly: a bulk re-push (daemon
            // reconnect / global-setting change / session restore) must not stomp
            // a per-pane override. Only setTabAutoAnswer (an explicit LOCAL user
            // action) clears autoAnswerExplicit, so a local menu change still
            // reaches every leaf.
            if (term.autoAnswerExplicit) continue
            term.sendAutoAnswerPolicy(eff)
        }
    }

    // Re-resolve + re-push every tab in THIS window (daemon reconnect,
    // global-setting change, session restore).
    function refreshAllAutoAnswer() {
        for (var i = 0; i < tabsModel.count; i++)
            pushAutoAnswerPolicy(i)
    }

    // Re-seed every leaf in this window from the app-wide trigger-phrase list.
    // Skips panes a REMOTE armed explicitly (autoAnswerPhrasesExplicit): a global
    // settings edit must not silently discard a per-session choice made from
    // another device. autoAnswerExplicit is a different flag guarding a different
    // axis (the ON/OFF policy) and is deliberately not consulted here.
    function refreshAllAutoAnswerPhrases() {
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++) {
                var term = leaves[j].terminal
                if (term && !term.autoAnswerPhrasesExplicit)
                    term.applyAutoAnswerPhrases()
            }
        }
    }

    // Per-tab override change from the tab context menu (explicit LOCAL action).
    function setTabAutoAnswer(index, value) {
        if (index < 0 || index >= tabsModel.count) return
        tabsModel.setProperty(index, "autoAnswer", value)
        // Local intent overrides any remote per-pane overrides: clear the explicit
        // flag on EVERY leaf BEFORE resolving, so the tri-state below reaches all
        // panes (including split leaves a remote client toggled individually) that
        // pushAutoAnswerPolicy would otherwise skip.
        var rootPane = tabRepeater.itemAt(index)
        if (rootPane) {
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++) {
                if (leaves[j].terminal)
                    leaves[j].terminal.autoAnswerExplicit = false
            }
        }
        pushAutoAnswerPolicy(index)
    }

    function openRenameDialog(tabIndex) {
        var entry = tabsModel.get(tabIndex)
        var current = entry.customTitle !== "" ? entry.customTitle : entry.title
        var name = nativeAlert.prompt(qsTr("Rename selected Tab"), qsTr("Enter new name:"), current)
        if (name !== "") {
            tabsModel.setProperty(tabIndex, "customTitle", name)
            broadcastAllTabMetadata()
        }
    }

    function openRenameWindowDialog() {
        var name = nativeAlert.prompt(qsTr("Rename selected Window"), qsTr("Enter new name:"), customWindowTitle || "CRT Plus")
        if (name !== "") {
            customWindowTitle = name
        }
    }

    function resetWindowTitle() {
        customWindowTitle = ""
    }

    // --- Pane names ----------------------------------------------------------
    //
    // A pane's name is the pane's own (SplitPane.paneName), separate from its
    // tab's. Only a split tab offers to set one; a tab's only pane keeps the one
    // it had, unseen, until the tab is split again.

    /// The pane the Pane menu acts on in tab `tabIndex`: its focused pane, else
    /// its first. Without side effects (focusedLeaf() focuses one), so menu
    /// bindings can call it.
    function paneMenuLeaf(tabIndex) {
        var rootPane = tabRepeater.itemAt(tabIndex)
        if (!rootPane) return null
        var leaves = rootPane.allLeaves()
        for (var i = 0; i < leaves.length; i++)
            if (leaves[i].isFocused) return leaves[i]
        return leaves.length > 0 ? leaves[0] : null
    }

    /// The pane showing terminal `t` now, in any tab, or null when it is gone.
    /// A prompt runs a nested event loop, and the pane it was opened for can
    /// close, or become its tab's only pane, before it returns. Its terminal
    /// stays with its session through both, so the pane is found again by it.
    /// `t` can be a browser pane's page too, or a simulator pane's screen,
    /// which goes with its pane the same way.
    function _leafOfTerminal(t) {
        if (!t) return null
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++)
                if (leaves[j].terminal === t || leaves[j].browser === t || leaves[j].simulator === t
                        || leaves[j].android === t || leaves[j].fileView === t)
                    return leaves[j]
        }
        return null
    }

    /// `leaf` is the pane whose header was double-clicked; the menu passes
    /// nothing and means the current tab's focused pane. The Dashboard passes
    /// the name `shown` on its card, and there a tab's only pane has one too:
    /// its tab's, which the new name is given to, and to the pane where its
    /// card does not show the tab's.
    function openRenamePaneDialog(leaf, shown) {
        if (!leaf) leaf = paneMenuLeaf(currentIndex)
        if (!leaf || !(leaf.parentSplitPane || shown !== undefined)
                || !(leaf.terminal || leaf.browser || leaf.simulator || leaf.android || leaf.fileView))
            return
        var t = leaf.terminal || leaf.browser || leaf.simulator || leaf.android || leaf.fileView
        var current = shown || leaf.paneName || leaf.paneHeaderTitle
        var name = nativeAlert.prompt(qsTr("Rename selected Pane"), qsTr("Enter new name:"), current)
        if (name === "") return
        leaf = _leafOfTerminal(t)
        if (!leaf) return
        if (!leaf.parentSplitPane) {
            for (var i = 0; i < tabsModel.count; i++)
                if (tabRepeater.itemAt(i) === leaf) tabsModel.setProperty(i, "customTitle", name)
        }
        if (leaf.parentSplitPane || leaf.paneName !== "" || !leaf.terminal) leaf.paneName = name
        broadcastAllTabMetadata()
    }

    /// Clear History of a pane's terminal (`term`, the pane's or the one
    /// in front), asked first as it cannot be undone. Told instead when the
    /// daemon keeping its history cannot clear it.
    function clearPaneHistory(term) {
        if (!term) {
            var leaf = paneMenuLeaf(currentIndex)
            term = leaf && leaf.terminal
        }
        if (!term) return
        var title = qsTr("Clear this pane's history?")
        if (!term.canClearHistory()) {
            nativeAlert.message(title, qsTr("The session service running now cannot clear the history it keeps. Quit CRT Plus and open it again, then try again."))
            return
        }
        if (!nativeAlert.confirm(title, qsTr("The lines above the screen go for good, also those kept for the next launch. What is on the screen stays, and the program goes on."),
                                 qsTr("Clear History")))
            return
        if (!term.clearHistory())
            nativeAlert.message(title, qsTr("The history could not be cleared: the session service could not be reached. Nothing was cleared."))
    }

    /// Close `leaf`, a pane of this window named `name` on its card in the
    /// Dashboard, once the person has confirmed it: there it is closed unseen,
    /// and one click from the menu's other items. Its note and its file's
    /// changes are asked about after that, as at any close (closePane).
    function closePaneAsking(leaf, name) {
        var only = leaf._rootPane().isLeaf, last = only && tabsModel.count <= 1
        var quits = last && !appRoot.windowCloseDestroysSessions(terminalWindow)
        var says = []
        if (quits) says.push(qsTr("It is the last pane of the last window: CRT Plus quits."))
        else if (last) says.push(qsTr("It is the last pane of its window, which closes too."))
        else if (only) says.push(qsTr("It is the only pane of its tab, which closes too."))
        if (leaf.terminal) says.push(_whatRunsCloses(quits))
        var shown = leaf.terminal || leaf.browser || leaf.simulator || leaf.android || leaf.fileView
        if (!_confirmClose(name, says)) return
        // Its pane as it is by then: the question runs a nested event loop, in
        // which it can go, be split or trade places with another.
        leaf = _leafOfTerminal(shown)
        if (leaf) leaf._rootPane().closePane(leaf)
    }

    /// Close the tab at `index`, named `name` in the Dashboard, with all of its
    /// panes, once the person has confirmed it, as closePaneAsking.
    function closeTabAsking(index, name) {
        var rootPane = tabRepeater.itemAt(index)
        if (!rootPane) return
        var leaves = rootPane.allLeaves(), last = tabsModel.count <= 1
        var quits = last && !appRoot.windowCloseDestroysSessions(terminalWindow)
        var says = [leaves.length > 1 ? qsTr("All of its %1 panes close.").arg(leaves.length) : qsTr("Its pane closes.")]
        if (quits) says.push(qsTr("It is the last tab of the last window: CRT Plus quits."))
        else if (last) says.push(qsTr("It is the last tab of its window, which closes too."))
        if (leaves.some(function(leaf) { return !!leaf.terminal })) says.push(_whatRunsCloses(quits))
        if (!_confirmClose(name, says)) return
        // Where it is by then: the question runs a nested event loop.
        closeTab(_indexOfRootPane(rootPane))
    }
    function _whatRunsCloses(quits) {
        return quits ? qsTr("What runs in it is kept for the next launch.")
                     : qsTr("What runs in it stops. Reopen Closed Tab opens it again until CRT Plus quits.")
    }
    function _confirmClose(name, says) {
        return nativeAlert.confirm(qsTr("Close “%1”?").arg(name), says.join(" "), qsTr("Close"))
    }

    function resetPaneName(leaf) {
        if (!leaf) leaf = paneMenuLeaf(currentIndex)
        if (!leaf || leaf.paneName === "") return
        leaf.paneName = ""
        broadcastAllTabMetadata()
    }

    /// An AI tool names tab `tabId` (MSG_TAB_ACTION_REQ), as Rename Tab does,
    /// an empty name as Reset Tab Title. With `paneIds`, only while the tab's
    /// panes with a session are exactly those. Returns "ok", "tab changed" for
    /// a tab not here or whose panes changed, or "busy" while this window
    /// cannot change (_canRearrange).
    function renameTabForAgent(tabId, paneIds, name) {
        var tabIndex = _rowForListedTab(tabId)
        var rootPane = tabIndex >= 0 ? tabRepeater.itemAt(tabIndex) : null
        if (!rootPane) return "tab changed"
        if (paneIds) {
            var held = []
            var leaves = rootPane.allLeaves()
            for (var i = 0; i < leaves.length; i++)
                if (leaves[i].terminal) held.push(leaves[i].terminal.getDaemonSessionId())
            if (held.sort().join(",") !== paneIds.slice().sort().join(",")) return "tab changed"
        }
        if (!_canRearrange()) return "busy"
        if (name === "") {
            resetCustomTitle(tabIndex)
        } else {
            tabsModel.setProperty(tabIndex, "customTitle", name)
            broadcastAllTabMetadata()
        }
        return "ok"
    }

    /// An AI tool shows tab `tabId` (MSG_TAB_ACTION_REQ). Without the fade a
    /// click has: the tool may photograph it next. Returns "ok", "gone" or "busy".
    function selectTabForAgent(tabId) {
        var tabIndex = _rowForListedTab(tabId)
        if (tabIndex < 0) return "gone"
        if (!_canRearrange()) return "busy"
        currentIndex = tabIndex
        return "ok"
    }

    /// An AI tool puts the tab with id `tabId` in row `to` of this window, its
    /// own already: as a drag of the person's, or past the last as that one.
    /// Returns "ok", "gone" or "busy", or with `to` -1, no place named,
    /// "there already".
    function placeTabForAgent(tabId, to) {
        var row = rowForTabUuid(tabId)
        if (row < 0) return "gone"
        if (to < 0) return "there already"
        if (!_canRearrange()) return "busy"
        moveTab(row, to, null)
        return "ok"
    }

    /// An AI tool names the pane running `paneSessionId` in tab `tabId`
    /// (MSG_TAB_ACTION_REQ), as Rename Pane does: only a pane of a split tab;
    /// an empty name, as Reset Pane Name, any pane. Returns "ok", "gone",
    /// "tab changed", "not split" or "busy".
    function renamePaneForAgent(tabId, paneSessionId, name) {
        var leaf = _leafOfTerminal(_terminalForSession(paneSessionId))
        if (!leaf) return "gone"
        var tabIndex = _rowForListedTab(tabId)
        if (tabIndex < 0 || _tabIndexForSession(paneSessionId) !== tabIndex) return "tab changed"
        if (name !== "" && !leaf.parentSplitPane) return "not split"
        if (!_canRearrange()) return "busy"
        if (name === "") resetPaneName(leaf)
        else {
            leaf.paneName = name
            broadcastAllTabMetadata()
        }
        return "ok"
    }

    /// A remote client named the pane showing terminal `t` (MSG_PANE_RENAME):
    /// applied as the dialog applies a name, so only to a pane of a split tab,
    /// and an empty name as resetPaneName. broadcastAllTabMetadata() hands the
    /// name to the pane's terminal, which sends it in its META; it is saved
    /// with the split tree as the dialog's is.
    function applyRemotePaneName(t, name) {
        var leaf = _leafOfTerminal(t)
        if (!leaf) return
        if (name === "") {
            resetPaneName(leaf)
            return
        }
        if (!leaf.parentSplitPane) return
        leaf.paneName = name
        broadcastAllTabMetadata()
    }

    // --- Browser panes ---------------------------------------------------------
    //
    // A pane can show a web page instead of a terminal (SplitPane.paneKind).
    // The page is a native view drawn over the whole window, so it is frozen,
    // shown as a still picture, while this window draws something over the
    // panes (SplitPane._browserFrozen).

    /// Whether something is drawn over this window's panes now: the tab
    /// strip's menu, the browser button's menu, a simulator pane's device,
    /// audio input or overflow menu, a page's site, address, history or
    /// bookmarks menu, a file pane's menu or Background menu, a terminal's
    /// menu, the sidebar's pane menu, the dim popup, Clear Browsing Data's
    /// question or New Folder's (_askingForPage), or the sidebar sliding in
    /// or out (it moves the panes without moving the page).
    readonly property bool browsersFrozen: tabContextMenu.visible || paneDimPopup.visible || _askingForPage
                                           || browserMenu.visible || simulatorMenu.visible || siteMenu.visible
                                           || addressMenu.visible
                                           || simulatorAudioMenu.visible || androidMenu.visible
                                           || androidAudioMenu.visible || paneHeaderMoreMenu.visible
                                           || fileMenu.visible || fileBackgroundMenu.visible
                                           || historyMenu.visible || bookmarksMenu.visible || bookmarkItemMenu.visible
                                           || !!_paneMenuShown
                                           || (!!sidebarLoader.item && !!sidebarLoader.item.paneMenuShown)
                                           || sidebarSlide._animation.running
    // Clear Browsing Data's question or a new bookmarks folder's
    // (_bookmarkInNewFolder) is up.
    property bool _askingForPage: false
    // The terminal's menu (FullContextMenu) open now, or null: each terminal
    // has its own, which tells of itself through paneMenuShown().
    property QtObject _paneMenuShown: null
    function paneMenuShown(menu, shown) {
        if (shown) _paneMenuShown = menu
        else if (_paneMenuShown === menu) _paneMenuShown = null
    }

    /// Split with Browser: split the current tab's focused pane
    /// `orientation` with a browser pane opening Settings > Web > Home Page;
    /// without one, on its start page (BrowserStartPage), which offers this
    /// computer's server at the port used last, and searches for text that
    /// is no address.
    function openBrowserSplit(orientation) {
        var leaf = paneMenuLeaf(currentIndex)
        if (!leaf || leaf._splitting) return
        if (!leaf._alive || !leaf.isLeaf || _indexOfRootPane(leaf._rootPane()) < 0) return
        var url = appSettings.webHomePage
        if (url !== "") rememberBrowserPort(url)
        if (leaf.split(orientation, { paneKind: "browser", url: url }))
            broadcastAllTabMetadata()
    }

    /// The help, when a pane of this window shows it, in front (main.qml
    /// openHelp): at `topic`, a section or topic's id in it, or where it is
    /// for "". The Dashboard closes, which is drawn over the panes. False
    /// when none does.
    function showHelpPane(topic) {
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            var leaves = rootPane ? rootPane.allLeaves() : []
            for (var j = 0; j < leaves.length; j++) {
                var leaf = leaves[j]
                if (!leaf._alive || !leaf.browser || !Utils.isHelpUrl(leaf.browser.address)) continue
                dashboardShown = false
                selectTabFaded(i, function() {
                    if (!leaf._alive) return
                    leaf._browserButton(function(b) { if (topic) b.openAddress(Utils.helpUrl + "#" + topic) })
                })
                return true
            }
        }
        return false
    }
    /// A tab of the help at `topic`, in front, in the window made for it
    /// (main.qml openHelp). The caller asks canReopenTab() first.
    function openHelpTab(topic) {
        _openPaneTab({ kind: "browser", url: Utils.helpUrl + (topic ? "#" + topic : "") })
    }

    /// A file pane beside the current tab's focused pane, split
    /// `orientation`: the file at `path` from line `line` (1 on; 0 for its
    /// start), or a new file not saved yet for a `path` of "". False when
    /// the pane cannot be split now.
    function openFileSplit(orientation, path, line) {
        var leaf = paneMenuLeaf(currentIndex)
        if (!leaf || leaf._splitting) return false
        if (!leaf._alive || !leaf.isLeaf || _indexOfRootPane(leaf._rootPane()) < 0) return false
        if (!leaf.split(orientation, { paneKind: "file", path: path || "", line: line || 0 })) return false
        broadcastAllTabMetadata()
        return true
    }
    /// Open File…: a file chosen in the Open panel, from the folder of the
    /// focused pane's terminal, in a file pane beside it (openFileSplit).
    function chooseFileSplit(orientation) {
        var leaf = paneMenuLeaf(currentIndex)
        var path = filePanes.chooseFile(leaf && leaf.terminal ? leaf.terminal.currentDir : "")
        if (path !== "") openFileSplit(orientation, path, 0)
    }
    /// Files opened from outside the app (main.qml openFileFromOutside), none
    /// of them in a file pane yet. One file, with the tab in front a terminal
    /// pane alone: beside it, as a file clicked in that terminal opens. Else
    /// each in a tab of its own, the last one in front: a tab split already
    /// would only get a narrower pane.
    function openFilesFromOutside(paths) {
        if (paths.length === 1) {
            var rootPane = tabRepeater.itemAt(currentIndex)
            var leaves = rootPane ? rootPane.allLeaves() : []
            if (leaves.length === 1 && leaves[0].terminal && openFileSplit(Qt.Horizontal, paths[0], 0))
                return
        }
        _fileTabsToOpen = _fileTabsToOpen.concat(paths)
        _fileTabTimer.tries = 0
        _fileTabTimer.start()
    }
    /// The tab and pane showing `path` in a file pane, selected and focused:
    /// false when no file pane here shows it.
    function showFilePane(path) {
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++) {
                var leaf = leaves[j]
                if (!leaf._alive || !leaf.fileView || leaf.fileView.path !== path) continue
                selectTabFaded(i, function() { if (leaf._alive) leaf._rootPane().focusPane(leaf) })
                return true
            }
        }
        return false
    }
    // The files waiting for a tab of their own (openFilesFromOutside), opened
    // one a turn: each tab is built as a closed tab is put back, over two
    // turns, and the tabs change one at a time (canReopenTab). One waits while
    // the tabs cannot change -- a window being restored, a tab being added or
    // a pane split, whose new terminal waits for its session -- for at most
    // 30 s, after which those still waiting are dropped.
    property var _fileTabsToOpen: []
    Timer {
        id: _fileTabTimer
        property int tries: 0
        interval: 50
        repeat: true
        onTriggered: {
            if (tabsRoot._fileTabsToOpen.length === 0 || ++tries > 600) {
                if (tabsRoot._fileTabsToOpen.length > 0)
                    console.warn("File panes not opened, the tabs stayed busy:", tabsRoot._fileTabsToOpen)
                tabsRoot._fileTabsToOpen = []
                stop()
                return
            }
            if (!tabsRoot.canReopenTab()) return
            var path = tabsRoot._fileTabsToOpen[0]
            tabsRoot._fileTabsToOpen = tabsRoot._fileTabsToOpen.slice(1)
            tabsRoot.openFileTab(path)
        }
    }
    /// A tab whose one pane is a file pane showing `path`, in front. The caller
    /// asks canReopenTab() first. Returns the new tab's id, "" when there is
    /// none.
    function openFileTab(path) {
        return _openPaneTab({ kind: "file", path: path })
    }
    // A tab whose one pane is `pane`, one that runs no shell, in front: built
    // from a tree of that pane as a closed tab is put back (reopenClosedTab),
    // so no shell is started for it.
    function _openPaneTab(pane) {
        var profile = _newTabProfile()
        return reopenClosedTab({ splitTree: Object.assign({ type: "leaf", isFocused: true }, pane),
                                 index: tabsModel.count, customTitle: "",
                                 profileString: profile.string, profileIndex: profile.index,
                                 autoAnswer: "inherit" }, true)
    }
    /// Ask about each file with changes not saved in this window's tabs
    /// (SplitPane.confirmUnsavedFiles): false when a question was cancelled.
    function confirmUnsavedFiles() {
        for (var i = 0; i < tabRepeater.count; i++) {
            var root = tabRepeater.itemAt(i)
            if (root && !root.confirmUnsavedFiles()) return false
        }
        return true
    }

    /// Split with Simulator: split the current tab's focused pane
    /// `orientation` with a simulator pane showing device `udid`; without
    /// one, the device the pane picks (SplitPane's simulatorComponent).
    function openSimulatorSplit(orientation, udid) {
        var leaf = paneMenuLeaf(currentIndex)
        if (!leaf || leaf._splitting) return
        if (!leaf._alive || !leaf.isLeaf || _indexOfRootPane(leaf._rootPane()) < 0) return
        if (leaf.split(orientation, { paneKind: "simulator", udid: udid || "" }))
            broadcastAllTabMetadata()
    }

    /// Split with Android Simulator: split the current tab's focused pane
    /// `orientation` with an Android pane showing AVD `avd`; without one,
    /// the AVD the pane picks (SplitPane's androidComponent).
    function openAndroidSplit(orientation, avd) {
        var leaf = paneMenuLeaf(currentIndex)
        if (!leaf || leaf._splitting) return
        if (!leaf._alive || !leaf.isLeaf || _indexOfRootPane(leaf._rootPane()) < 0) return
        if (leaf.split(orientation, { paneKind: "android", avd: avd || "" }))
            broadcastAllTabMetadata()
    }

    // --- The Dashboard -----------------------------------------------------------
    //
    // What every pane of every window does, drawn in place of this window's tabs
    // while it is open (Dashboard.qml): the window bar's button and View > Show
    // Dashboard open and close it. A tab the person chooses meanwhile, in the
    // tab bar, the sidebar (selectTabFaded) or with Next Tab and Previous Tab,
    // is shown in it, as a pane's card is; a tab put in front otherwise, as by
    // a tab closed or moved away, changes nothing there. It opens on the tab
    // in front, the pane focused there picked (dashboardFront).

    property bool dashboardShown: false
    onDashboardShownChanged: {
        if (dashboardShown) dashboardLoader.active = true
        if (dashboardLoader.item) dashboardLoader.item.setOpen(dashboardShown)
        _fadeDashboard(false)
        // The keyboard back to the pane in front, once the tabs show again.
        if (!dashboardShown) terminalWindow.focusActivePaneLater()
    }
    // How far in the Dashboard is: 0 closed, 1 open, between as it fades.
    property real _dashboardIn: 0
    // Its page fades in over the tabs, drawn under it until it is all in, and
    // out over them, drawn again at once; a toggle midway turns back from where
    // it is. A page still loading, which has nothing of its own to show yet,
    // is waited for, a second at most (`waited`). At once with Reduce Motion,
    // or out of sight.
    function _fadeDashboard(waited) {
        var page = dashboardLoader.item, to = dashboardShown ? 1 : 0
        dashboardFade.stop()
        dashboardWait.stop()
        if (!page || !page.mayEase() || to === _dashboardIn) {
            _dashboardIn = to
        } else if (to === 1 && !page.ready && !waited) {
            dashboardWait.start()
        } else {
            dashboardFade.to = to
            dashboardFade.duration = Math.round((dashboardShown ? 260 : 200) * Math.abs(to - _dashboardIn))
            dashboardFade.start()
        }
    }
    NumberAnimation {
        id: dashboardFade
        target: tabsRoot
        property: "_dashboardIn"
        // The page's own (dashboard.js EASE), as its canvas comes and goes.
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [.45, 0, .2, 1, 1, 1]
    }
    Timer {
        id: dashboardWait
        interval: 1000
        onTriggered: tabsRoot._fadeDashboard(true)
    }
    Connections {
        target: dashboardWait.running ? dashboardLoader.item : null
        function onReadyChanged() { if (dashboardLoader.item.ready) tabsRoot._fadeDashboard(true) }
    }
    function toggleDashboard() {
        dashboardShown = !dashboardShown
    }
    /// The Dashboard while it is shown, else null: the window's Zoom In, Zoom
    /// Out and Command-0 are its meanwhile (TerminalWindow._focusedPage).
    readonly property var dashboard: dashboardShown ? dashboardLoader.item : null
    // What it shows: "all", or a tab's id (Dashboard.view).
    property string dashboardView: "all"
    /// What the Dashboard opens on (Dashboard.setOpen): { view, pick }, the
    /// id of the tab in front and of its pane focused, "" when that pane is
    /// none the Dashboard shows; with no pane of that tab one it shows, all
    /// the work: { view: "all", pick: "" }.
    function dashboardFront() {
        var rootPane = tabRepeater.itemAt(currentIndex), tab = tabIdAt(currentIndex)
        var shown = rootPane && rootPane._alive && tab !== ""
                    ? rootPane.allLeaves().filter(function(leaf) { return leaf._alive && dashboardIdOf(leaf) !== "" }) : []
        if (shown.length === 0) return { view: "all", pick: "" }
        var focused = shown.filter(function(leaf) { return leaf.isFocused })[0]
        return { view: tab, pick: focused ? dashboardIdOf(focused) : "" }
    }
    /// Show `view` in the Dashboard, "all" or a tab's id, as the sidebar's
    /// All work does.
    function showDashboardView(view) {
        if (dashboardShown && dashboardLoader.item) dashboardLoader.item.showView(view)
    }
    /// The keyboard to the Dashboard, while it is open: false when it is not.
    function focusDashboard() {
        if (!dashboardShown || !dashboardLoader.item) return false
        dashboardLoader.item.focusPage()
        return true
    }
    /// Show pane `leaf`'s details in the Dashboard, in the view of its tab, as
    /// a click on its card there does: a click on its card in the sidebar.
    function dashboardPick(leaf) {
        if (dashboardShown && dashboardLoader.item && leaf) dashboardLoader.item.pick(dashboardIdOf(leaf))
    }

    /// How many AI tools of this window need the person: the count on the
    /// window bar's Dashboard button, for every window, and the panes the
    /// Dashboard shows as needing them.
    readonly property int agentsWaiting: {
        var n = 0
        for (var i = 0; i < tabRepeater.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (rootPane) n += rootPane.allLeaves().filter(_needsPerson).length
        }
        return n
    }
    // An AI tool there needs the person: one here as SplitPane.agentNeedsPerson
    // says or with a question waiting on its screen (as the Dashboard marks it
    // asking), or one down a remote login, which its title's mark names, that
    // asks for attention and does not say it works.
    function _needsPerson(leaf) {
        if (leaf.agentNeedsPerson) return true
        var t = leaf.terminal
        if (t && t.aiRunning && t.questionWaiting) return true
        return !!t && !t.aiRunning && leaf.shownBadgeCount > 0 && isRemoteProcess(t.foregroundProcessName)
               && AiCatalog.toolOfTitle(t.title) !== "" && AiCatalog.turnOfTitle(t.title) !== 1
    }

    /// The id a pane has in the Dashboard: its terminal's, or the one its page,
    /// file or device was given as it was made.
    function dashboardIdOf(leaf) {
        return leaf.terminal ? leaf.terminal.dashboardId
             : leaf.browser ? leaf.browser.browserId
             : leaf.fileView ? leaf.fileView.fileId
             : leaf.simulator ? leaf.simulator.simulatorId
             : leaf.android ? leaf.android.simulatorId : ""
    }

    /// The pane with this id in the Dashboard, as { tabs, index, tabId, leaf },
    /// this item and its tab's index and id; null when no tab here has it.
    function dashboardLeaf(id) {
        if (!id) return null
        for (var i = 0; i < tabRepeater.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane || !rootPane._alive) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++)
                if (leaves[j]._alive && dashboardIdOf(leaves[j]) === id)
                    return { tabs: tabsRoot, index: i, tabId: tabIdAt(i), leaf: leaves[j] }
        }
        return null
    }

    /// This window's tabs and their panes as the Dashboard shows them, the
    /// window being the `win`th: { tabs: [{ id, name, win }], nodes }, a node
    /// as Dashboard.qml describes it, with `out` and `in` too for a terminal:
    /// when its screen last changed (lastOutputMs) and when the person last
    /// typed there, in ms. A pane is said to work, need the person, be quiet
    /// or done only as far as its terminal and the AI tool in it tell
    /// (aiState, agentNeedsPerson, a question on its screen); a page, file or
    /// device works while it is in `helperAt`, which holds those an AI tool
    /// acted on lately (main.qml dashboardHelperAt).
    function dashboardTabs(win, helperAt, now) {
        var tabs = [], nodes = []
        for (var i = 0; i < tabRepeater.count && i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            var entry = tabsModel.get(i)
            if (!rootPane || !rootPane._alive || !entry.tabUuid) continue
            var name = displayTitle(entry.customTitle, entry.title, entry.currentDir, entry.foregroundProcess,
                                    entry.foregroundProcessLabel)
            tabs.push({ id: entry.tabUuid, name: name, win: win })
            // The Orchestrator's card is above the others, which have the
            // places of a tab without it.
            var leaves = rootPane.allLeaves(), lead = orchestratorOf(rootPane)
            var places = _gridPlaces(paneShares(rootPane).filter(function(share, k) { return leaves[k] !== lead }))
            for (var j = 0; j < leaves.length; j++) {
                var place = leaves[j] !== lead ? places.shift() : undefined
                var node = _dashboardNode(leaves[j], leaves.length === 1 || leaves[j].isMainPane ? name : "",
                                          helperAt, now)
                if (!node) continue
                node.tab = entry.tabUuid
                if (place) node.place = place
                if (appRoot.dashboardNew[node.id]) node.isNew = true
                // Its card's colors (Dashboard._tick).
                node.profile = leaves[j].effectiveProfile
                nodes.push(node)
            }
        }
        return { tabs: tabs, nodes: nodes }
    }
    function _dashboardNode(leaf, tabName, helperAt, now) {
        var id = leaf._alive ? dashboardIdOf(leaf) : ""
        if (!id) return null
        var t = leaf.terminal
        if (!t) {
            var opener = leaf.browser ? leaf.browser.openedBy : leaf.fileView ? leaf.fileView.openedBy
                       : leaf.simulator ? leaf.simulator.openedBy : leaf.android.openedBy
            var helper = { id: id, up: opener || "you", name: leaf.paneHeaderTitle,
                           state: helperAt[id] !== undefined ? "working" : "quiet" }
            if (leaf.browser) {
                var b = leaf.browser
                helper.kind = "web"
                helper.url = Utils.pageLabel(b.address, b.bookmarksShown)
                helper.address = b.bookmarksShown || Utils.isHelpUrl(b.address) ? "" : String(b.address)
            } else if (leaf.fileView) {
                var path = leaf.fileView.path, dot = path.lastIndexOf(".")
                helper.kind = "editor"
                helper.lang = dot > path.lastIndexOf("/") + 1 ? path.substring(dot + 1).toUpperCase().substring(0, 6) : ""
                helper.dir = shortDir(path.substring(0, path.lastIndexOf("/")))
            } else if (leaf.simulator) {
                var sim = leaf.simulator
                helper.kind = "sim"
                helper.app = sim.frontApp !== "" ? sim.frontApp : sim.homeScreen ? qsTr("Home Screen") : sim.shortStatus
            } else {
                helper.kind = "sim"
                helper.app = leaf.android.shortStatus
            }
            return helper
        }
        var remote = isRemoteProcess(t.foregroundProcessName)
        var remoteTool = remote && !t.aiRunning ? AiCatalog.toolOfTitle(t.title) : ""
        var out = t.lastOutputMs()
        var node = { id: id, up: sessionManager.handoverOwners[id] || "you", session: true,
                     name: leaf.paneName || tabName || leaf.paneHeaderTitle,
                     dir: remote ? (t.foregroundProcessLabel || t.foregroundProcessName) : shortDir(t.currentDir),
                     out: out, "in": t.lastTypedMs, prompt: t.lastPromptMs }
        // As on its tab: something of it not looked at yet, whatever it does now.
        if (leaf.shownBadgeCount > 0) node.badge = leaf.shownBadgeCount
        if (leaf.canOrchestrate) {
            node.orchestrator = leaf.orchestratorSetBy !== ""
            node.rules = Orchestrator.setOf(appSettings.orchestratorRuleSets, leaf.orchestratorRules).id
        }
        var turn = AiCatalog.turnOfTitle(t.title)
        if (t.aiRunning) {
            node.kind = "ai"
            node.tool = t.aiTool
            node.service = AiCatalog.serviceOf(t.aiTool)
            // Whose transcript tells what it uses, and of its plan (Dashboard._tick).
            node.ai = { name: t.aiTool, program: AiCatalog.processOf(t.aiTool), session: t.aiSessionId }
            // What the tool's footer says runs in its background.
            var footer = t.toolFooter()
            if (footer && footer.tasks !== "") node.background = footer.tasks
            if (footer && footer.left >= 0 && footer.leftWords === "until auto-compact") node.compactLeft = footer.left
            node.task = t.aiTask
            // A question of the tool's waiting on its screen needs the person,
            // whatever its title's mark says (as RepliesView._asking reads
            // it).
            if (t.questionOnScreen()) node.asking = true
            node.state = node.asking ? "waiting" : AiCatalog.stateInPane(leaf.agentNeedsPerson, t.aiState, t.title, now - out)
        } else if (remoteTool !== "") {
            node.kind = "ai"
            node.tool = qsTr("%1 over %2").arg(remoteTool).arg(t.foregroundProcessName)
            node.service = AiCatalog.serviceOf(remoteTool)
            node.ai = { name: remoteTool, program: "", session: "" }
            node.task = AiCatalog.taskOfTitle(t.title)
            node.state = _needsPerson(leaf) ? "waiting" : turn === 1 ? "working" : "quiet"
        } else {
            node.kind = "shell"
            node.tool = t.foregroundProcessName
            node.state = now - out < 5000 ? "working" : "quiet"
        }
        return node
    }

    /// Show the pane with this id in the Dashboard: its tab selected and the
    /// pane focused, the Dashboard closed. False when no tab here has it.
    function showDashboardPane(id) {
        var found = dashboardLeaf(id)
        if (!found) return false
        dashboardShown = false
        var leaf = found.leaf
        selectTabFaded(found.index, function() { if (leaf._alive) leaf._rootPane().focusPane(leaf) })
        return true
    }

    /// Whether the tab in front has a simulator or Android pane: the window
    /// bar's simulator button is lit then (TitleBar).
    readonly property bool simulatorPaneShown: {
        var shown = tabRepeater.count > 0 ? tabRepeater.itemAt(tabBar.currentIndex) : null
        return !!shown && shown.hasSimulatorPane
    }

    /// Whether the tab in front has a browser pane: the window bar's browser
    /// button is lit then (TitleBar).
    readonly property bool browserPaneShown: {
        var shown = tabRepeater.count > 0 ? tabRepeater.itemAt(tabBar.currentIndex) : null
        return !!shown && shown.hasBrowserPane
    }

    /// Whether the tab in front has a file pane: the window bar's file
    /// button is lit then (TitleBar).
    readonly property bool filePaneShown: {
        var shown = tabRepeater.count > 0 ? tabRepeater.itemAt(tabBar.currentIndex) : null
        return !!shown && shown.hasFilePane
    }

    /// Keep the port of `url`, an address opened in a browser pane, for the
    /// next Split with Browser, when it is on this computer or an IP address.
    function rememberBrowserPort(url) {
        var port = Utils.urlPort(url)
        if (port > 0 && port <= 65535 && Utils.isLocalHost(Utils.urlHost(url)))
            appSettings.browserLastPort = port
    }

    // --- Dim Unfocused Panes ---------------------------------------------------
    //
    // Each pane keeps its own dim (SplitPane.paneDim), which goes with it when
    // it moves; the tab's Dim Unfocused Panes sets every pane of the tab at once.

    /// The dim a tab's slider starts at: its focused pane's.
    function _paneDimOf(rootPane) {
        var leaf = rootPane.focusedLeaf() || rootPane.allLeaves()[0]
        return leaf ? leaf.paneDim : appSettings.unfocusedPaneDim
    }

    function _setPaneDimOf(rootPane, dim) {
        var leaves = rootPane.allLeaves()
        for (var i = 0; i < leaves.length; i++) leaves[i].paneDim = dim
    }

    /// A split tab's Dim Unfocused Panes: a slider over the window, so the
    /// panes change as it moves.
    function openPaneDimPopup(tabIndex) {
        var rootPane = tabRepeater.itemAt(tabIndex)
        if (!rootPane || rootPane.allLeaves().length < 2) return
        paneDimPopup.rootPane = rootPane
        paneDimPopup.open()
    }

    Popup {
        id: paneDimPopup
        // The tab by its pane, not its index: tabs can close or move while it
        // is open. A closed tab's reads as null.
        property Item rootPane: null
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: false
        focus: true
        padding: 16
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onAboutToShow: dimSlider.value = tabsRoot._paneDimOf(rootPane)
        onClosed: rootPane = null
        contentItem: ColumnLayout {
            spacing: 10
            Label { text: qsTr("Dim Unfocused Panes"); font.bold: true }
            SimpleSlider {
                id: dimSlider
                Layout.preferredWidth: 260
                minimumValue: 0
                maximumValue: 0.8
                stepSize: 0.05
                onValueChanged: if (paneDimPopup.opened && paneDimPopup.rootPane)
                                    tabsRoot._setPaneDimOf(paneDimPopup.rootPane, value)
            }
            Button {
                Layout.alignment: Qt.AlignRight
                text: qsTr("Done")
                onClicked: paneDimPopup.close()
            }
        }
    }

    // --- Swap Panes, Rotate Split and divider moves ----------------------------
    //
    // The tab's root pane rearranges its tree in place (SplitPane.swapLeaves,
    // swapWithSibling, rotateSplitOf, sizeSplitOf): every terminal keeps its session and
    // its shell. Its paneLayoutChanged(true) then sends every pane's META at
    // once (onPaneLayoutChanged below). The new layout is saved like any split
    // change, by the next save of the session state.

    /// Swap Panes: the current tab's focused pane trades places with its
    /// sibling, which moves as a whole when it is itself split. True when the
    /// tree changed.
    function swapFocusedPane() {
        var rootPane = tabRepeater.itemAt(currentIndex)
        return !!(rootPane && _canRearrange() && rootPane.swapWithSibling(paneMenuLeaf(currentIndex)))
    }

    // --- Move to ---------------------------------------------------------------
    //
    // Move to (movePaneAction), from a pane's menu: the pane is marked, and
    // the next click on another pane of its tab moves it there, the two
    // trading places (SplitPane.swapLeaves), each pane's own size as a swap
    // keeps it but a shortened place's top and bottom, which stay with the
    // place. The pane under the pointer meanwhile is marked too, lighter
    // (SplitPane's moveMark). A click on the pane itself, or anywhere else in
    // the window, Escape, another tab in front, or any change to the tab's
    // panes ends it, nothing moved. The click is the window's alone: none
    // reaches a pane, nor what it shows.

    /// The pane being moved, or null.
    property Item movingPane: null
    // Ended, or its pane gone: the keyboard goes back to the tab's focused
    // pane, unless it went to one meanwhile.
    onMovingPaneChanged: {
        if (movingPane) return
        movingOver = null
        _paneMoveRoot = null
        if (paneMoveKeys.activeFocus) terminalWindow.focusActivePaneLater()
    }
    /// The pane of its tab under the pointer meanwhile, or null.
    property Item movingOver: null
    // Its tab's root pane, as it began: a pane's own root can change on the
    // way (a pane closed beside it takes it out of its split).
    property Item _paneMoveRoot: null

    /// Move to on pane `leaf`, a pane of a split in the tab in front: false,
    /// nothing begun, for any other, or while panes may not be rearranged.
    function startPaneMove(leaf) {
        if (movingPane || !leaf || !_canRearrange()) return false
        var rootPane = leaf._rootPane()
        if (rootPane !== currentRootSplitPane() || !rootPane._isSplitLeafOfThisTab(leaf)
            || rootPane._rearrangeBlocked())
            return false
        // Every place shows: each expanded pane goes back to its own.
        rootPane._retractAll(true)
        movingOver = null
        _paneMoveRoot = rootPane
        movingPane = leaf
        // For Escape: the terminal takes it before any shortcut. Again once
        // the menu it was chosen in has closed, which can give the keyboard
        // back to the pane.
        paneMoveKeys.forceActiveFocus()
        Qt.callLater(function() { if (movingPane === leaf) paneMoveKeys.forceActiveFocus() })
        return true
    }

    /// Ends Move to: the pane goes to `target`'s place, another pane of its
    /// tab, which takes its place; for null or any other, it stays. The
    /// keyboard goes to the pane moved, else back to the focused pane
    /// (onMovingPaneChanged). True when it moved.
    function endPaneMove(target) {
        // Read first: with no pane being moved, there is no root either.
        var leaf = movingPane, rootPane = _paneMoveRoot
        if (!leaf) return false
        movingPane = null
        if (!target || target === leaf || !rootPane || !_canRearrange()) return false
        if (!rootPane.swapLeaves(leaf, target, true)) return false
        // `target` shows the pane moved now. The keyboard goes with it, as a
        // swap takes it with the focused pane.
        if (!target.isFocused) rootPane.focusPane(target)
        return true
    }

    /// The pane of the tab being moved in whose place point (x, y) of `item`
    /// is, room under or above a shortened pane included, or null.
    function _paneMoveLeafAt(item, x, y) {
        if (!movingPane || !_paneMoveRoot) return null
        var leaves = _paneMoveRoot.allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            var p = leaves[i].mapFromItem(item, x, y)
            if (p.x >= 0 && p.y >= 0 && p.x < leaves[i].width && p.y < leaves[i].height) return leaves[i]
        }
        return null
    }

    // Ended by another tab in front, and by a pane of its tab split, closed,
    // swapped or turned. Its pane gone with its tab, it is over
    // (onMovingPaneChanged).
    onCurrentIndexChanged: if (movingPane && _paneMoveRoot !== currentRootSplitPane()) endPaneMove(null)
    Connections {
        target: tabsRoot._paneMoveRoot
        function onPaneLayoutChanged() { tabsRoot.endPaneMove(null) }
    }
    // The keyboard, meanwhile, for Escape. Any other key does nothing.
    Item {
        id: paneMoveKeys
        Keys.onEscapePressed: tabsRoot.endPaneMove(null)
    }
    // Every click in the window meanwhile, over the title bar too: on a pane
    // of the tab (its place), it moves the pane there; anywhere else, it ends
    // Move to. Over the whole window, so nothing under it gets the click, nor
    // the pointer's hover. The pages are frozen meanwhile
    // (SplitPane._browserFrozen): the window gets the pointer over them.
    MouseArea {
        id: paneMovePointer
        parent: terminalWindow.contentItem.parent
        anchors.fill: parent
        // Over everything in the window, under the popups' layer.
        z: 1000
        visible: !!tabsRoot.movingPane
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: tabsRoot.movingOver && tabsRoot.movingOver !== tabsRoot.movingPane
                     ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPositionChanged: function(mouse) {
            tabsRoot.movingOver = tabsRoot._paneMoveLeafAt(paneMovePointer, mouse.x, mouse.y)
        }
        onExited: tabsRoot.movingOver = null
        // Another button than the left one ends it, wherever it is.
        onClicked: function(mouse) {
            tabsRoot.endPaneMove(mouse.button === Qt.LeftButton
                                 ? tabsRoot._paneMoveLeafAt(paneMovePointer, mouse.x, mouse.y) : null)
        }
    }

    /// Pane > Expand Across Tab, Expand Top to Bottom or Expand Over Whole Tab
    /// (`mode` "wide", "tall" or "whole"), from the menu or its shortcut: the
    /// current tab's focused pane, as a click on its header's expand glyph
    /// (togglePaneExpanded).
    function toggleFocusedPaneExpanded(mode) {
        var leaf = paneMenuLeaf(currentIndex)
        if (leaf) togglePaneExpanded(leaf, mode, leaf.expandedMode)
    }

    /// The expand glyph `mode` ("wide", "tall" or "whole") of pane `leaf`, or
    /// the Pane menu's item or key for it: the pane expanded so, or back in
    /// its place (SplitPane toggleExpanded, which refuses a way that does not
    /// apply). `shownMode` is how it was expanded as it was asked, before a
    /// click focused it: under the expand lock the focus alone expands it.
    /// While the lock is on, the person takes over from it: the lock is let
    /// go, as by its button, and this pane ends up as asked.
    function togglePaneExpanded(leaf, mode, shownMode) {
        if (!leaf || !leaf.parentSplitPane) return
        if (!expandLocked) {
            leaf._rootPane().toggleExpanded(leaf, mode)
            return
        }
        _releaseExpandLock({ leaf: leaf, mode: shownMode === mode ? "" : mode })
    }

    /// Pane > Expand One Pane Left, Right, Up or Down, from the menu or its
    /// shortcut: the current tab's focused pane, as its header's wide
    /// (`horizontal`) or tall glyph clicked with Option, or with Command for
    /// `toEnd` (stepPaneExpanded).
    function stepFocusedPaneExpanded(horizontal, toEnd) {
        var leaf = paneMenuLeaf(currentIndex)
        if (leaf) stepPaneExpanded(leaf, horizontal, toEnd)
    }

    /// The wide (`horizontal`) or tall expand glyph of pane `leaf` clicked
    /// with Option held, toward its start (left, up), or with Command, toward
    /// its end (`toEnd`: right, down), or the Pane menu's item or key for it:
    /// the pane's expansion moves one pane that way (SplitPane._expandStepTo),
    /// which gives a pane back on the other side first; nothing when it
    /// cannot. What it covers the other way stays: one pane right, then one
    /// down, is over both. Under the expand lock, whose pane covers the whole tab, the
    /// step is from the pane's place, and the lock is let go with it, as a
    /// click with no key held lets it go (togglePaneExpanded).
    function stepPaneExpanded(leaf, horizontal, toEnd) {
        if (!leaf || !leaf.parentSplitPane) return
        var root = leaf._rootPane()
        var to = root._expandStepTo(leaf, horizontal, toEnd)
        if (!to) return
        // A step that leaves it covering none puts it back in its place.
        var mode = root._expandModeOf(leaf, to.over)
        if (!expandLocked) root._showExpanded(leaf, mode, to.over, false)
        else _releaseExpandLock({ leaf: leaf, mode: mode, over: to.over })
    }

    /// The name of a step of pane `leaf`'s expansion (stepPaneExpanded) one
    /// pane left (`horizontal`), right (`toEnd` too), up or down, as the Pane
    /// menu's item and the expand glyph's tooltip give it: what the step does
    /// now, one more pane covered that way, or one given back on the other
    /// side (SplitPane._expandStepTo's `back`).
    function expandStepName(leaf, horizontal, toEnd) {
        var step = !leaf ? null : horizontal ? (toEnd ? leaf._expandStepRight : leaf._expandStepLeft)
                                             : (toEnd ? leaf._expandStepDown : leaf._expandStepUp)
        var back = !!step && step.back
        if (horizontal && toEnd) return back ? qsTr("Uncover One Pane on the Left") : qsTr("Expand One Pane Right")
        if (horizontal) return back ? qsTr("Uncover One Pane on the Right") : qsTr("Expand One Pane Left")
        if (toEnd) return back ? qsTr("Uncover One Pane Above") : qsTr("Expand One Pane Down")
        return back ? qsTr("Uncover One Pane Below") : qsTr("Expand One Pane Up")
    }

    /// The wide or tall expand glyph of pane `leaf` clicked with Option and
    /// Command held: the pane back in its place, however far and whichever
    /// way it is expanded, moving there; nothing when it is not expanded.
    /// Another pane expanded stays so. Under the expand lock, the lock is
    /// let go, this pane in its place.
    function restorePaneExpanded(leaf) {
        if (!leaf || !leaf.parentSplitPane) return
        if (!expandLocked) {
            if (leaf.expandedMode !== "") leaf._rootPane()._showExpanded(leaf, "", null, false)
            return
        }
        _releaseExpandLock({ leaf: leaf, mode: "" })
    }

    // ---- The expand lock (the window bar's lock button: TitleBar) ----
    // While it is on, the pane shown takes the whole tab: in every tab of the
    // window, the focused pane is expanded over it ("whole": SplitPane
    // toggleExpanded), as the lock is turned on, as a pane gets the focus,
    // whether from its card in the sidebar, the keyboard or a click, and
    // again once a layout change has put it back in its place; any other
    // pane expanded goes back to its place at once. A tab is so already when
    // it is selected. The sidebar is shown for it, to pick panes from. A
    // pane that cannot be expanded, a tab's only pane, is shown in its
    // place, nothing over it.
    //
    // Only the tab in front, as the lock is turned on, grows to it: every
    // other expansion is at once (SplitPane._expandPane `instant`), not to
    // show the tab as it is laid out on the way. Grown from its place, as
    // without the lock, a pane picked showed the tab so for a moment; and a
    // tab picked in the sidebar is shown, under its fade, from the moment it
    // is selected (_fadeSwitch).
    //
    // Let go, every tab of the window goes back to the panes it had expanded
    // as the lock was turned on, each the same way, if that still can be,
    // and drawn over one another as they were; and the sidebar goes back to
    // how it was, unless the person
    // showed or hid it meanwhile. A pane's expand glyph, or its Pane menu
    // item or key, lets it go too (togglePaneExpanded, stepPaneExpanded,
    // restorePaneExpanded). The window's own, and not saved: a window comes
    // back unlocked, with the sidebar as it was before the lock.
    property bool expandLocked: false
    // What each tab had expanded as the lock was turned on, its panes in
    // the order they are drawn over one another (SplitPane._drawnPanes): the
    // content of each pane (its terminal, page or device's screen), found
    // again by _leafOfTerminal, as a swap moves it to another pane; and how
    // ("wide", "tall", "both" or "whole"), over how many panes each side
    // (SplitPane._expandOver).
    property var _expandLockBefore: []
    // The lock showed the sidebar, and hides it again when let go. Cleared
    // once the person shows or hides it (TerminalWindow.toggleSidebar): their
    // choice stands.
    property bool _expandLockShowedSidebar: false
    // The pane the lock expands in the tab in front: its focused one. A
    // focus set outside SplitPane.focusPane, as a split and a restore set
    // it, and a tab selected, are followed once the turn is over
    // (Qt.callLater): a change of focus sets each pane's isFocused in turn.
    readonly property Item _expandLockTarget: expandLocked ? paneMenuLeaf(currentIndex) : null
    on_ExpandLockTargetChanged: if (expandLocked) Qt.callLater(_applyExpandLock)

    /// The window bar's lock button: the expand lock on, or off.
    function toggleExpandLock() {
        if (expandLocked) {
            _releaseExpandLock(null)
            return
        }
        var before = []
        for (var i = 0; i < tabRepeater.count; i++) {
            var root = tabRepeater.itemAt(i)
            var drawn = root ? root._drawnPanes : []
            for (var d = 0; d < drawn.length; d++) {
                var p = drawn[d]
                var content = p && p.expandedMode !== ""
                              ? (p.terminal || p.browser || p.simulator || p.android || p.fileView) : null
                if (content) before.push({ content: content, mode: p._expandMode, over: p._expandOver })
            }
        }
        _expandLockBefore = before
        _expandLockShowedSidebar = !terminalWindow.sidebarShown
        expandLocked = true
        if (_expandLockShowedSidebar) terminalWindow.slideSidebar(true)
        _applyExpandLock(true)
    }

    /// The expand lock let go: by its button, `asked` null; or by an expand
    /// glyph, menu item or key of pane `asked.leaf` (togglePaneExpanded,
    /// stepPaneExpanded, restorePaneExpanded), which ends up as that asked:
    /// expanded `asked.mode`, over the panes `asked.over` says when given
    /// (SplitPane._expandOver; all of them that way when not), drawn over the
    /// others, or, for "", in its place.
    function _releaseExpandLock(asked) {
        expandLocked = false
        expandLockRetry.stop()
        // Each pane expanded before, where it is now. One gone, or no longer
        // in this window, reads as null: its tab goes back without it.
        var back = []
        for (var j = 0; j < _expandLockBefore.length; j++) {
            var leaf = _leafOfTerminal(_expandLockBefore[j].content)
            if (leaf) back.push({ leaf: leaf, mode: _expandLockBefore[j].mode,
                                  over: _expandLockBefore[j].over })
        }
        if (asked) back.push(asked)
        _expandLockBefore = []
        var shown = currentRootSplitPane()
        for (var k = 0; k < tabRepeater.count; k++) {
            var r = tabRepeater.itemAt(k)
            if (!r) continue
            // The tab's, in their order; the pane asked for last, over them,
            // or, for "", none of them.
            var want = []
            for (var b = 0; b < back.length; b++) {
                var w = back[b]
                if (w.leaf._rootPane() !== r) continue
                want = want.filter(function(x) { return x.leaf !== w.leaf })
                if (w.mode !== "") want.push(w)
            }
            // Moving, in the tab shown; at once in the others. Any other pane
            // goes back first, the lock's among them.
            var instant = r !== shown
            var drawn = r._drawnPanes.slice()
            for (var d = 0; d < drawn.length; d++)
                if (!want.some(function(x) { return x.leaf === drawn[d] })) r._retractPane(drawn[d], !instant)
            for (var n = 0; n < want.length; n++) {
                var to = want[n]
                // The lock has each pane over the whole tab or in its place.
                if (to.mode === "whole" && to.leaf.expandedMode === "whole") r._raiseExpanded(to.leaf)
                else r._showExpanded(to.leaf, to.mode, to.over, instant)
            }
        }
        if (_expandLockShowedSidebar && terminalWindow.sidebarShown) terminalWindow.slideSidebar(false)
        _expandLockShowedSidebar = false
    }

    /// While the expand lock is on: in every tab, the focused pane over the
    /// whole tab, or, when it cannot be, nothing over it. At once, but for
    /// the tab in front with `growFront`, as the lock is turned on. Waits for
    /// the sidebar to be all the way in and the tabs beside it laid out
    /// (sidebarSlide), as it is when the lock has just shown it: expanded
    /// first, a pane's session got the size of the tab the sidebar was still
    /// to narrow, then that one. And, tried again a moment later, while a
    /// tab's panes cannot change: while a tab or pane is being added, or a
    /// pane of the tab split (_canRearrange, SplitPane._rearrangeBlocked).
    function _applyExpandLock(growFront) {
        if (!expandLocked) return
        if (terminalWindow.sidebarShown && !sidebarSlide.laidOut) return
        if (!_canRearrange()) {
            expandLockRetry.restart()
            return
        }
        var front = currentRootSplitPane(), blocked = false
        for (var i = 0; i < tabRepeater.count; i++) {
            var instant = !(growFront === true && tabRepeater.itemAt(i) === front)
            if (!_expandLockTab(i, instant)) blocked = true
        }
        if (blocked) expandLockRetry.restart()
    }
    function _expandLockLaidOut() { _applyExpandLock(true) }

    /// SplitPane.focusPane, under the expand lock: pane `leaf` has the focus,
    /// and is put over its tab at once, here and now. A tab the sidebar
    /// selects is shown from the same turn on (_fadeSwitch, then
    /// TabSidebar._selectPaneCard), and a frame drawn before a later turn
    /// would show it as it was.
    function _expandLockFocused(leaf) {
        if (!expandLocked || !leaf) return
        if (terminalWindow.sidebarShown && !sidebarSlide.laidOut) return
        var root = leaf._rootPane()
        for (var i = 0; i < tabRepeater.count; i++) {
            if (tabRepeater.itemAt(i) !== root) continue
            if (!_canRearrange() || !_expandLockTab(i, true)) expandLockRetry.restart()
            return
        }
    }

    /// Tab `index`'s focused pane over the whole tab, any other pane in its
    /// place at once, or nothing over it when it cannot be: `instant` or
    /// moving. False while the tab's panes cannot change.
    function _expandLockTab(index, instant) {
        var root = tabRepeater.itemAt(index)
        var leaf = paneMenuLeaf(index)
        if (!root || !leaf || !leaf._alive || leaf._rootPane() !== root) return true
        if (root._rearrangeBlocked()) return false
        if (!leaf._canExpandWhole) {
            root._retractAll(!instant)
            return true
        }
        if (leaf.expandedMode === "whole" && root._drawnPanes.length === 1) return true
        root._retractAll(false, leaf)
        if (leaf.expandedMode !== "whole") root._expandPane(leaf, "whole", instant)
        return true
    }
    Timer {
        id: expandLockRetry
        interval: 100
        onTriggered: tabsRoot._applyExpandLock()
    }

    /// Rotate Split: the parent split of the current tab's focused pane turns,
    /// side by side to stacked or back, keeping its ratio. True when it did.
    function rotateFocusedSplit() {
        var rootPane = tabRepeater.itemAt(currentIndex)
        return !!(rootPane && _canRearrange() && rootPane.rotateSplitOf(paneMenuLeaf(currentIndex)))
    }

    /// No tree is rearranged while this window is being rebuilt, nor while a
    /// tab or pane is being added: its terminal waits for its session in a
    /// nested event loop (see _appending), in which a shortcut or a request
    /// can arrive. A pane being split is refused by the root pane itself.
    function _canRearrange() {
        return !terminalWindow._restoreMode && !_appending
    }

    /// Rearrange panes for an AI tool (MSG_PANE_ARRANGE_REQ, PROTOCOL.md
    /// section 13), by `op`: "swap" the panes running `paneSessionId` and
    /// `otherSessionId`, "rotate" the parent split of the pane running
    /// `paneSessionId`, or "size" a split around it, its side getting
    /// `percent` % of the split `axis` names (SplitPane.splitToSizeOf), or
    /// as near to it as the divider goes: it stops where a pane it shrinks
    /// is down to its minimum size (SplitPane.sizeSplitOf).
    /// `expectedTabId` is the tab the daemon has for that pane, or empty.
    /// Checked as it is carried out, in the protocol's order, and returns the
    /// outcome: "refused" for a pane in no tab here, "tab changed" when a pane
    /// is not in that tab (with no tab id, when the two are not in one tab),
    /// "not split" for a rotation of a tab's only pane and for a size with no
    /// such split, "refused" when the tree cannot change now, else "ok" -- by
    /// which time every pane of the tab has sent its META. A size that
    /// stopped short of `percent` is "ok" too: the answer has no room for
    /// the share reached, and no status says so.
    function arrangePanesForAgent(op, paneSessionId, otherSessionId, expectedTabId, percent, axis) {
        if (op !== "swap" && op !== "rotate" && op !== "size") return "refused"
        var swap = op === "swap"
        var tabIndex = _tabIndexForSession(paneSessionId)
        var otherIndex = swap ? _tabIndexForSession(otherSessionId) : tabIndex
        if (tabIndex < 0 || otherIndex < 0) return "refused"
        if (expectedTabId && (tabsModel.get(tabIndex).tabUuid || "") !== expectedTabId) return "tab changed"
        if (otherIndex !== tabIndex) return "tab changed"
        var rootPane = tabRepeater.itemAt(tabIndex)
        if (!rootPane) return "refused"
        var leaf = _leafOfTerminal(_terminalForSession(paneSessionId))
        if (op === "rotate" && rootPane.allLeaves().length < 2) return "not split"
        if (op === "size" && leaf && !rootPane.splitToSizeOf(leaf, axis)) return "not split"
        if (!_canRearrange()) return "refused"
        var done = op === "rotate" ? rootPane.rotateSplitOf(leaf)
                 : op === "size" ? rootPane.sizeSplitOf(leaf, percent / 100, axis) >= 0
                 : rootPane.swapLeaves(leaf, _leafOfTerminal(_terminalForSession(otherSessionId)))
        return done ? "ok" : "refused"
    }

    // --- Profiles for AI tools -------------------------------------------------

    /// The row of tab `tabId` as TAB_LIST shows it: a tab id, or for a tab
    /// without one the session id of its pane. -1 when it is not here.
    function _rowForListedTab(tabId) {
        var row = rowForTabUuid(tabId)
        return row >= 0 ? row : _tabIndexForSession(tabId)
    }

    function holdsTab(tabId) { return !!tabId && _rowForListedTab(tabId) >= 0 }

    /// The pane a tab's own profile follows: its focused pane, else its first
    /// (as focusedLeaf picks, without moving the focus).
    function _profileLeafOf(rootPane) {
        if (!rootPane) return null
        var leaves = rootPane.allLeaves()
        for (var i = 0; i < leaves.length; i++)
            if (leaves[i].isFocused) return leaves[i]
        return leaves.length > 0 ? leaves[0] : null
    }

    /// Whether the pane running `sessionId` is the one tab `tabIndex`'s own
    /// profile follows (_profileLeafOf). A profile chosen for any other pane
    /// is that pane's alone: written to the tab's row, the next
    /// loadTabProfile would give it to the focused pane.
    function tabProfileFollows(tabIndex, sessionId) {
        var leaf = _profileLeafOf(tabRepeater.itemAt(tabIndex))
        return !!sessionId && !!leaf && !!leaf.terminal && leaf.terminal.getDaemonSessionId() === sessionId
    }

    /// The panes an AI tool's profile request reaches (MSG_PROFILE_REQ): the
    /// pane running `paneId` for scope "pane", every pane of tab `tabId` for
    /// "tab", every pane of every tab here for "window". Returns {outcome:
    /// "ok", panes: [{tabIndex, leaf}], shown: the pane a read shows, the one
    /// named or else the tab's focused one}; "tab changed" when the tab or
    /// the pane is gone or they are apart, or when the panes reached are not
    /// exactly `paneIds`, the ones the daemon checked; "refused" while this
    /// window cannot change (_canRearrange).
    function profileTarget(tabId, paneId, scope, paneIds) {
        var tabIndex = _rowForListedTab(tabId)
        if (tabIndex < 0) return { outcome: "tab changed" }
        var leaf = paneId ? _leafOfTerminal(_terminalForSession(paneId)) : null
        if (paneId && (!leaf || _tabIndexForSession(paneId) !== tabIndex)) return { outcome: "tab changed" }
        if (scope === "pane" && !leaf) return { outcome: "tab changed" }
        var first = scope === "window" ? 0 : tabIndex
        var last = scope === "window" ? tabsModel.count - 1 : tabIndex
        var panes = []
        for (var i = first; i <= last; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane) return { outcome: "tab changed" }
            var leaves = scope === "pane" ? [leaf] : rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++)
                panes.push({ tabIndex: i, leaf: leaves[j] })
        }
        var reached = []
        for (var k = 0; k < panes.length; k++) {
            var t = panes[k].leaf.terminal
            if (!t || !panes[k].leaf.paneProfileSettings) return { outcome: "tab changed" }
            reached.push(t.getDaemonSessionId())
        }
        if (reached.sort().join(",") !== paneIds.slice().sort().join(",")) return { outcome: "tab changed" }
        if (!_canRearrange()) return { outcome: "refused" }
        return { outcome: "ok", panes: panes, shown: leaf || _profileLeafOf(tabRepeater.itemAt(tabIndex)) }
    }

    /// Gives each of `panes` (from profileTarget) the look `looks[i]`, chosen
    /// as profile `indices[i]`, as the Profiles menu gives the current tab
    /// one: the tab's own profile follows its focused pane and the window's
    /// its current tab, so a tab switch keeps the new look.
    function setPaneLooks(panes, looks, indices) {
        for (var i = 0; i < panes.length; i++) {
            var ps = panes[i].leaf.paneProfileSettings
            ps.loadFromString(looks[i])
            ps.currentProfileIndex = indices[i]
            var tabIndex = panes[i].tabIndex
            if (_profileLeafOf(tabRepeater.itemAt(tabIndex)) !== panes[i].leaf) continue
            tabsModel.setProperty(tabIndex, "profileString", ps.composeProfileString())
            tabsModel.setProperty(tabIndex, "profileIndex", indices[i])
            if (tabIndex !== tabBar.currentIndex) continue
            _isLoadingTabProfile = true
            terminalWindow.profileSettings.loadFromString(looks[i])
            terminalWindow.profileSettings.currentProfileIndex = indices[i]
            if (appRoot.activeTerminalWindow === terminalWindow)
                terminalWindow.profileSettings.syncToAppSettings()
            _isLoadingTabProfile = false
        }
    }

    /// Profile `index`, as `text` has it, for pane `leaf` of this window: false
    /// when it is none of its.
    function giveProfile(leaf, index, text) {
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane || !rootPane._alive || rootPane.allLeaves().indexOf(leaf) < 0) continue
            if (i === tabBar.currentIndex && leaf.isFocused) {
                terminalWindow.profileSettings.currentProfileIndex = index
                loadProfileForCurrentTab(text)
                return true
            }
            _keepPaneZoom(leaf)
            setPaneLooks([{ tabIndex: i, leaf: leaf }], [text], [index])
            leaf._profileKey = text
            leaf._profileKeyIndex = index
            var zoom = leaf._profileZooms[text]
            if (zoom !== undefined) {
                leaf.paneProfileSettings.fontScaling = zoom
                leaf._zoomed = true
            }
            return true
        }
        return false
    }

    /// Every stored profile index here, for ApplicationSettings.profileUses:
    /// the window's own, and per tab its row's and each of its panes'.
    function profileHolders() {
        var tabs = []
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            var leaves = rootPane ? rootPane.allLeaves() : []
            var panes = []
            for (var j = 0; j < leaves.length; j++)
                if (leaves[j].paneProfileSettings) panes.push(leaves[j].paneProfileSettings.currentProfileIndex)
            tabs.push({ row: tabsModel.get(i).profileIndex, panes: panes })
        }
        return { window: terminalWindow.profileSettings.currentProfileIndex, tabs: tabs }
    }

    /// After profile row `removed` is deleted, every stored index here past
    /// it moves down one, so it still names the profile it named. None names
    /// `removed` itself: a profile in use is not removed (profileUses).
    function remapProfileIndices(removed) {
        var seen = []
        var move = function(ps) {
            if (!ps || seen.indexOf(ps) >= 0) return
            seen.push(ps)
            // Renumbered, not another profile: a pane keeps a frame Size and
            // Radius of its own, which a change of index drops
            // (ProfileSettings).
            var frameSize = ps.paneFrameSize, screenRadius = ps.paneScreenRadius
            ps.currentProfileIndex = ProfileTools.indexAfterRemoval(ps.currentProfileIndex, removed)
            ps.paneFrameSize = frameSize
            ps.paneScreenRadius = screenRadius
        }
        for (var i = 0; i < tabsModel.count; i++) {
            var row = tabsModel.get(i).profileIndex
            var moved = ProfileTools.indexAfterRemoval(row, removed)
            if (moved !== row) tabsModel.setProperty(i, "profileIndex", moved)
            var rootPane = tabRepeater.itemAt(i)
            var leaves = rootPane ? rootPane.allLeaves() : []
            for (var j = 0; j < leaves.length; j++) move(leaves[j].paneProfileSettings)
        }
        move(terminalWindow.profileSettings)
    }

    // --- Notes ---------------------------------------------------------------

    /// The pane a note belongs to: the FOCUSED leaf of the tab, not the tab.
    /// A note is per session, and a split tab holds several.
    function _noteTerminal(tabIndex) {
        var rootPane = tabRepeater.itemAt(tabIndex)
        if (!rootPane) return null
        var leaves = rootPane.allLeaves()
        for (var i = 0; i < leaves.length; i++)
            if (leaves[i].isFocused && leaves[i].terminal) return leaves[i].terminal
        // A browser pane focused, or first: the first pane with a session.
        for (var k = 0; k < leaves.length; k++)
            if (leaves[k].terminal) return leaves[k].terminal
        return null
    }

    // Drafts that have been sent but not answered, keyed by note AND request
    // id (_pendingKey).
    //
    // Not on a timer: a timer cannot tell a slow success from a lost request.
    // Every write carries an id the daemon echoes, so each draft ends exactly
    // once -- accepted, refused, or abandoned when the connection drops.
    property var _pendingNotes: ({})

    // Text the user wrote that the daemon did not store, keyed by note
    // (_draftKey). It survives the pane, the editor and the connection -- but
    // NOT a quit: most of these keys are session ids, which change on restore,
    // so persisting them would mostly resurrect text against sessions that no
    // longer exist, and would put unsaved note content in a third place on
    // disk. The messages that mention it say "until you quit" for that reason.
    //
    // This is deliberately PASSIVE, except that a conflict reopens the editor
    // deferred out of the signal (see _onNoteRejected). A modal driven by a
    // network event is a trap: the disconnect signal fires BEFORE DaemonClient
    // starts reconnecting, so a modal there stops the app reconnecting at all.
    property var _unsavedDrafts: ({})

    /// A note is named by an id and a scope: "s" a pane's note, by its session
    /// id; "w" the window's note, by the session id of the pane it is reached
    /// through; "t" a tab's note, by its tab id. With a daemon that keeps no tab
    /// notes, a tab's note is the "s" note of its focused pane, as it always was.
    function _draftKey(id, scope) {
        return id + "|" + scope
    }

    /// A write sent and not yet answered. Pane and window notes number their
    /// writes per pane and tab notes have a numbering of their own, so one
    /// number is routinely outstanding for several notes at once -- including
    /// a tab note and the note of the pane whose session id became its tab id.
    function _pendingKey(id, scope, requestId) {
        return id + "|" + scope + "|" + requestId
    }

    /// Monotonic, so an acknowledgement can be matched to the draft it answers.
    property int _draftGeneration: 0

    function _keepUnsavedDraft(id, scope, draft, baseRev, reason) {
        _unsavedDrafts[_draftKey(id, scope)] = {
            "draft": draft, "baseRev": baseRev, "reason": reason,
            "generation": ++_draftGeneration
        }
        _refreshNoteBadgeOf(id, scope)
    }

    /// True while ANY note under this tab is unsaved: its own and its panes'.
    /// Recomputed rather than latched: one pane's acknowledgement must not
    /// clear a badge that another pane's unsaved draft is still earning.
    function _tabHasUnsavedDraft(index) {
        var row = index >= 0 && index < tabsModel.count ? tabsModel.get(index) : null
        if (row && row.tabUuid && _unsavedDrafts[_draftKey(row.tabUuid, "t")]) return true
        var rootPane = tabRepeater.itemAt(index)
        if (!rootPane) return false
        var leaves = rootPane.allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            var t = leaves[i].terminal
            if (!t) continue
            var id = t.getDaemonSessionId()
            if (!id) continue
            if (_unsavedDrafts[_draftKey(id, "s")]) return true
            if (_unsavedDrafts[_draftKey(id, "w")]) return true
        }
        return false
    }

    /// The row of the tab with this tab id, or -1 once it is gone.
    function rowForTabUuid(tabId) {
        if (!tabId) return -1
        for (var i = 0; i < tabsModel.count; i++)
            if (tabsModel.get(i).tabUuid === tabId) return i
        return -1
    }

    /// Refresh the glyph of the tab a note belongs to.
    function _refreshNoteBadgeOf(id, scope) {
        var idx = scope === "t" ? rowForTabUuid(id) : _tabIndexForSession(id)
        if (idx >= 0) _refreshNoteBadgeAt(idx)
    }

    function _refreshNoteBadgeAt(idx) {
        if (idx < 0 || idx >= tabsModel.count) return
        var rootPane = tabRepeater.itemAt(idx)
        var unsaved = _tabHasUnsavedDraft(idx)
        // Whether the tab has a note: its own once the daemon keeps tab notes,
        // else the note of any of its panes, as it always has. The tab's note
        // glyph shows on every tab, noted or not; only an unsaved draft
        // (noteUnsaved) changes it.
        var noted = sessionManager.panesSupported
                  ? sessionManager.tabNoteText(tabsModel.get(idx).tabUuid) !== ""
                  : !!(rootPane && rootPane.anyLeafHasNote())
        tabsModel.setProperty(idx, "noteUnsaved", unsaved)
        tabsModel.setProperty(idx, "hasNote", unsaved || noted)
        // Each pane's header badge shows an unsaved draft of its own note.
        var leaves = rootPane ? rootPane.allLeaves() : []
        for (var i = 0; i < leaves.length; i++) {
            var t = leaves[i].terminal
            var id = t ? t.getDaemonSessionId() : ""
            leaves[i].paneNoteUnsaved = !!(id && _unsavedDrafts[_draftKey(id, "s")])
        }
    }

    /// A pending write whose session is gone will never be answered: its
    /// KSession went with the pane, taking the outstanding request set. Move the
    /// text somewhere that outlives the pane rather than leaving it in a map
    /// nothing will ever look at again. A tab note's write is the backend's,
    /// which outlives any tab, so it is still answered and stays where it is.
    function _sweepOrphanedDrafts() {
        for (var key in _pendingNotes) {
            var p = _pendingNotes[key]
            if (!p || p.scope === "t" || _terminalForSession(p.id)) continue
            delete _pendingNotes[key]
            _keepUnsavedDraft(p.id, p.scope, p.draft, p.baseRev,
                              qsTr("That pane closed before this was confirmed, so it may not have been saved."))
        }
    }

    /// Ask the daemon for every tab's note. Nothing sends the app its tab
    /// notes unasked: one it did not write is known only once asked for, or
    /// pushed after a change. Does nothing without a daemon that keeps tab
    /// notes.
    function fetchTabNotes() {
        for (var i = 0; i < tabsModel.count; i++)
            sessionManager.fetchTabNote(tabsModel.get(i).tabUuid)
    }

    /// Show remote clients again every pane's AI session and its question
    /// about a new one (PreprocessedTerminal.publishAiState): a new daemon
    /// connection has heard neither.
    function _publishAiStates() {
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++)
                if (leaves[j].terminal) leaves[j].terminal.publishAiState()
        }
    }

    Connections {
        target: sessionManager
        // A new connection: any tab's note may have changed meanwhile, and it
        // knows nothing of the panes' AI sessions.
        function onDaemonConnected() {
            tabsRoot.fetchTabNotes()
            tabsRoot._publishAiStates()
        }
        function onTabNoteChanged(tabId) {
            tabsRoot._refreshNoteBadgeOf(tabId, "t")
            tabsRoot._noteWaitsMayGo()
        }
        // Answers from an earlier connection will not come; a new one is asked
        // for every tab's note (onDaemonConnected).
        function onTabNotesReset() { tabsRoot._noteWaitsMayGo() }
        function onTabNoteAccepted(requestId, tabId) { tabsRoot._onNoteAccepted(requestId, "t", tabId) }
        function onTabNoteRejected(requestId, status, currentText, tabId) {
            tabsRoot._onNoteRejected(requestId, status, "t", currentText, tabId)
        }
        function onTabNoteWritesAbandoned(requestIds) { tabsRoot._onNoteWritesAbandoned(requestIds, true) }
        // The tab glyphs switch between each tab's own note and its panes'.
        function onPanesSupportedChanged() {
            for (var i = 0; i < tabsModel.count; i++)
                tabsRoot._refreshNoteBadgeAt(i)
        }
    }

    /// The terminal running `sessionId` (a TerminalContainer), or null.
    function terminalOfSession(sessionId) { return sessionId ? _findSessionLeaf(sessionId).terminal : null }

    /// The pane holding `sessionId`, across every tab: its tab index (-1 when no
    /// pane holds it), how many panes that tab has, and its terminal.
    function _findSessionLeaf(sessionId) {
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++) {
                var t = leaves[j].terminal
                if (t && t.getDaemonSessionId() === sessionId)
                    return { tabIndex: i, leafCount: leaves.length, terminal: t }
            }
        }
        return { tabIndex: -1, leafCount: 0, terminal: null }
    }

    function _tabIndexForSession(sessionId) { return _findSessionLeaf(sessionId).tabIndex }

    /// The panes of the tab shown now may each have a question about a new AI
    /// session waiting for that tab (PreprocessedTerminal.aiSessionChange):
    /// offered now rather than at their next poll.
    function _offerAiSessionChanges() {
        var rootPane = tabRepeater.itemAt(currentIndex)
        if (!rootPane) return
        var leaves = rootPane.allLeaves()
        for (var j = 0; j < leaves.length; j++)
            if (leaves[j].terminal) leaves[j].terminal.offerAiSessionChange()
    }

    /// The id of the tab one of whose panes runs `sessionId`, or null when no
    /// tab here holds it. A session runs in one pane at a time (see
    /// detachPaneToNewTab), so this is the only tab that holds it.
    function tabIdOfSession(sessionId) {
        if (!sessionId) return null
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++)
                if (leaves[j].terminal && leaves[j].terminal.sessionId === sessionId)
                    return tabsModel.get(i).tabUuid || ""
        }
        return null
    }

    /// Resolve a pane by its daemon session id, across every tab.
    ///
    /// Not by tab index: a refusal arrives long after the modal closed, and by
    /// then tabs may have been reordered or closed. Reopening against "whatever
    /// is at index 3 now" would let a draft overwrite a different session's note.
    function _terminalForSession(sessionId) { return sessionId ? _findSessionLeaf(sessionId).terminal : null }

    /// "Tab Note": the tab's own note once the daemon keeps tab notes, else the
    /// note of its focused pane, as it always was.
    function openNoteDialog(tabIndex, windowScope) {
        if (!windowScope && sessionManager.panesSupported) {
            _openTabNote(tabIndex)
            return
        }
        _openNoteOf(_noteTerminal(tabIndex), windowScope)
    }

    function _openTabNote(tabIndex) {
        if (tabIndex < 0 || tabIndex >= tabsModel.count) return
        if (!sessionManager.tabNotesAvailable()) {
            nativeAlert.message(qsTr("Notes unavailable"),
                                qsTr("This session is not connected to a daemon that supports notes."))
            return
        }
        _openNoteBy(tabsModel.get(tabIndex).tabUuid, "t")
    }

    /// The note of one pane: a pane of a split tab, or a tab's only pane while
    /// it still holds the note it kept from a split. `leaf` is the pane whose
    /// header badge was clicked; the menu passes nothing and means the current
    /// tab's focused pane. Only a daemon that keeps tab notes has pane notes:
    /// with any other, a pane's note is its tab's.
    function openPaneNoteDialog(leaf) {
        if (!sessionManager.panesSupported) return
        if (!leaf) leaf = paneMenuLeaf(currentIndex)
        if (!leaf || !leaf.terminal) return
        if (!leaf.parentSplitPane && !leaf.terminal.hasNote()) return
        _openNoteOf(leaf.terminal, false)
    }

    function _openNoteOf(t, windowScope) {
        if (!t) return
        if (!t.notesSupported()) {
            nativeAlert.message(qsTr("Notes unavailable"),
                                qsTr("This session is not connected to a daemon that supports notes."))
            return
        }
        var sessionId = t.getDaemonSessionId()
        if (!sessionId) return
        _openNoteBy(sessionId, windowScope ? "w" : "s")
    }

    function _openNoteBy(id, scope) {
        if (!id) return
        // A draft that never reached the daemon wins over the stored value: it is
        // the newer of the two, and it is the one the user would lose.
        var kept = _unsavedDrafts[_draftKey(id, scope)]
        if (kept) {
            _editNote(id, scope, kept.baseRev, kept.draft, kept.reason)
            return
        }
        // The revision the editor OPENS on, passed unchanged to the write.
        // Re-reading it later would defeat the check: an edit arriving from a
        // remote client while the dialog was open would move it forward, and
        // this write would then silently overwrite what was never seen.
        _editNote(id, scope, _noteRevision(id, scope), _noteText(id, scope), "")
    }

    /// A tab note is kept by the backend, by tab id; a pane or window note by
    /// the pane's terminal, which is gone ("" and 0) once the pane is.
    function _noteText(id, scope) {
        if (scope === "t") return sessionManager.tabNoteText(id)
        var t = _terminalForSession(id)
        if (!t) return ""
        return scope === "w" ? t.windowNoteText() : t.noteText()
    }

    function _noteRevision(id, scope) {
        if (scope === "t") return sessionManager.tabNoteRevision(id)
        var t = _terminalForSession(id)
        if (!t) return 0
        return scope === "w" ? t.windowNoteRevision() : t.noteRevision()
    }

    /// Whether what the note belongs to is still here: its tab, or its pane.
    function _noteOwnerExists(id, scope) {
        return scope === "t" ? rowForTabUuid(id) >= 0 : !!_terminalForSession(id)
    }

    /// Send the write; its request id, or 0 when nothing was sent.
    function _writeNote(id, scope, text, baseRev) {
        if (scope === "t") return sessionManager.writeTabNote(id, text, baseRev)
        var t = _terminalForSession(id)
        return t ? t.writeNote(scope === "w", text, baseRev) : 0
    }

    function _noteKind(scope) {
        if (scope === "w") return qsTr("Window Note")
        if (scope === "s" && sessionManager.panesSupported) return qsTr("Pane Note")
        return qsTr("Tab Note")
    }

    /// One remembered editor size per note kind.
    function _noteSizeKey(scope) {
        if (scope === "w") return "window"
        if (scope === "s" && sessionManager.panesSupported) return "pane"
        return "tab"
    }

    /// Guards against a SECOND editor opening inside the first one's modal loop.
    /// Qt's Cocoa dispatcher keeps timers and posted events running during a
    /// modal session, so a deferred rejection can land while one is on screen.
    property bool _noteEditorOpen: false

    /// The name a note is shown under. A tab note, and the note of a
    /// single-pane tab, use exactly the tab strip's text. A pane note uses its
    /// pane's header; without pane notes, a panel in a split uses its OWN
    /// title: the strip shows whichever panel has focus, and this note may
    /// belong to another one. A window note uses the window's title.
    function _noteSubject(id, scope) {
        if (scope === "w") return currentTitle
        var entry
        if (scope === "t") {
            var row = rowForTabUuid(id)
            if (row < 0) return ""
            entry = tabsModel.get(row)
            return displayTitle(entry.customTitle, entry.title, entry.currentDir,
                                entry.foregroundProcess, entry.foregroundProcessLabel)
        }
        var found = _findSessionLeaf(id)
        if (found.tabIndex < 0) return ""
        if (sessionManager.panesSupported) {
            var leaf = _leafOfTerminal(found.terminal)
            return leaf ? leaf.paneHeaderTitle : ""
        }
        entry = tabsModel.get(found.tabIndex)
        if (found.leafCount === 1)
            return displayTitle(entry.customTitle, entry.title, entry.currentDir,
                                entry.foregroundProcess, entry.foregroundProcessLabel)
        var t = found.terminal
        return displayTitle(entry.customTitle, t.title, t.currentDir,
                            t.foregroundProcessName || "", t.foregroundProcessLabel || "")
    }

    /// The terminal whose AI session a note window shows: a pane note's own
    /// pane; for a tab note, the tab's only pane or, in a split tab, its
    /// focused pane -- the one whose title the tab strip shows. A window note
    /// shows none.
    function _noteAiTerminal(id, scope) {
        if (scope === "w") return null
        if (scope === "t") {
            var row = rowForTabUuid(id)
            return row >= 0 ? _noteTerminal(row) : null
        }
        return _terminalForSession(id)
    }

    /// What the note window calls `session`, the AI session last seen in
    /// terminal `t`: its tool's name while that runs there, else that it is
    /// the last one, on this Mac when the pane is connected to another
    /// computer, whose AI tools are not seen here. As of now: each time the
    /// note opens it is looked at again.
    function _noteAiHeading(t, session) {
        if (t.aiRunning && t.aiTool === session.tool) return session.tool
        return (t.runsElsewhereNow() ? qsTr("Last session on this Mac: %1") : qsTr("Last session: %1")).arg(session.tool)
    }

    /// Select the tab of the pane showing terminal `t` and focus that pane.
    /// False when the pane is gone.
    function _showPane(t) {
        for (var i = 0; i < tabsModel.count; i++) {
            var rootPane = tabRepeater.itemAt(i)
            if (!rootPane) continue
            var leaves = rootPane.allLeaves()
            for (var j = 0; j < leaves.length; j++) {
                if (leaves[j].terminal !== t) continue
                if (tabBar.currentIndex !== i)
                    tabBar.currentIndex = i
                rootPane.focusPane(leaves[j], false)
                return true
            }
        }
        return false
    }

    /// The line that resumes `session` at a prompt of `shell` (a name as
    /// AiSessionLookup.shellAtPrompt gives one, or a path), or "" when its
    /// folder cannot be written for that shell. Into the session's folder
    /// first, wherever the command runs: an AI finds its sessions by folder,
    /// and a login shell may start elsewhere. With && the AI does not start
    /// when the folder is gone. The folder is quoted for that shell
    /// (AiSessionLookup.quotedForShell): csh and tcsh read a ! even inside
    /// single quotes, and a new tab or pane expands the $VARIABLEs in its
    /// command before its shell reads it.
    function _resumeLine(session, shell) {
        if (!session.folder) return session.resumeCommand
        var folder = aiSessions.quotedForShell(session.folder, shell)
        return folder !== "" ? "cd " + folder + " && " + session.resumeCommand : ""
    }

    /// Carry out the Resume Session choice of a note window that showed
    /// `session`, the AI session last seen in terminal `t`, in front
    /// (_resumeAiSessionQuietly), saying why when it cannot be done.
    function _resumeAiSession(choice, t, session) {
        _resumeAiSessionQuietly(choice, t, session, true, function(outcome, text) {
            if (text !== "") nativeAlert.message(qsTr("Cannot resume"), text)
        })
    }

    /// Resume `session`, the AI session last seen in terminal `t`, as
    /// `choice` says: "here" types its resume command at the pane's shell
    /// prompt, "tab" runs it in a new tab, "paneRight" and "paneDown" in a new
    /// pane beside that one. `t` reads null once its pane has closed.
    /// `inFront`: the pane, or the new tab or pane, is shown and has the
    /// keyboard, as for a choice the person made; without it, the tab in front
    /// and the focus stay where they are and a new tab opens behind. Says
    /// nothing itself: calls done(outcome, text) once, `done` null for none --
    /// `outcome` "ok", "gone" (no session to resume, or its pane closed), "ai
    /// running", "not at prompt", "busy" (no tab or split can be made now),
    /// "failed" (its folder cannot be quoted, or no new tab or pane came of
    /// it) or "unknown" (the new one had no session id in time), and `text`
    /// what the Mac says when it was not done, "" for nothing.
    function _resumeAiSessionQuietly(choice, t, session, inFront, done) {
        var answered = false
        var finish = function(outcome, text) {
            if (answered) return
            answered = true
            if (done) done(outcome, text)
        }
        if (!session || !session.resumeCommand) {
            finish("gone", "")
            return
        }
        if (t && t.aiRunningNow()) {
            finish("ai running", qsTr("This session is already running an AI session."))
            return
        }
        if (choice !== "tab" && (!t || !_leafOfTerminal(t))) {
            finish("gone", qsTr("The pane this session ran in has closed."))
            return
        }
        // "here" types the line into the pane's own shell, which need not be
        // the login shell, and only while it is at its prompt, read now: what
        // the pane last reported is up to two seconds old. A new tab or pane
        // runs it through the person's login shell (shellPropsForCommand).
        var shell = sessionManager.loginShell()
        if (choice === "here") {
            shell = t.shellAtPrompt()
            if (shell === "") {
                finish("not at prompt", qsTr("A session can only be resumed here at a shell prompt."))
                return
            }
        }
        var line = _resumeLine(session, shell)
        if (line === "") {
            finish("failed", qsTr("The folder of this session cannot be quoted for %1.")
                             .arg(shell.substring(shell.lastIndexOf("/") + 1)))
            return
        }
        if (choice === "here") {
            // Typed before the pane is shown, so that as little as can be
            // comes between the look at its prompt and the line.
            t.runAtPrompt(line)
            if (inFront) _showPane(t)
            finish("ok", "")
            return
        }
        // A new tab or pane starts in the folder too, unless it holds a $: the
        // terminal would expand that (Session::setInitialWorkingDirectory) and
        // start in another folder. The line's cd takes it there all the same.
        var startIn = session.folder && session.folder.indexOf("$") === -1 ? session.folder : ""
        if (choice === "tab") {
            var opened = addTabForAgent(startIn, line, session.tool, function(id, gone) {
                finish(id ? "ok" : (gone ? "failed" : "unknown"), "")
            }, inFront)
            if (!opened)
                finish("busy", qsTr("A tab cannot be opened while panes are being rearranged."))
        } else if (choice === "paneRight" || choice === "paneDown") {
            if (inFront) _showPane(t)
            splitPaneForAgent(t.getDaemonSessionId(), choice === "paneDown" ? "down" : "right",
                              startIn, line, "",
                              function(outcome) {
                                  if (outcome === "ok")
                                      finish("ok", "")
                                  else if (outcome === "refused")
                                      finish("busy", qsTr("The pane could not be split."))
                                  else if (outcome === "failed")
                                      finish("failed", qsTr("The pane could not be split."))
                                  else
                                      finish("unknown", "")
                              }, "", "", inFront)
        } else {
            finish("failed", "")
        }
    }

    /// A remote client's Resume (main.qml resumeAiSessionForRemote) of the AI
    /// session with id `aiId` held by the pane running `paneSessionId`, where
    /// `where` says: "here", "tab", "right" or "down". Read again as the note
    /// window reads it (_editNote), and resumed behind, saying nothing
    /// (_resumeAiSessionQuietly). Calls done(outcome) once: "gone" when no
    /// pane of this window runs that session, or it holds another AI session
    /// now, or one that cannot be resumed; "busy" while a note editor is open,
    /// whose own Resume Session could start the same session again; else the
    /// outcome of the resume.
    function resumeAiSessionForRemote(paneSessionId, where, aiId, done) {
        var t = _terminalForSession(paneSessionId)
        var session = t ? t.aiSessionForNote() : null
        if (!session || !session.resumeCommand || session.sessionId !== aiId) {
            done("gone")
            return
        }
        if (_noteEditorOpen) {
            done("busy")
            return
        }
        var choice = where === "right" ? "paneRight" : (where === "down" ? "paneDown" : where)
        _resumeAiSessionQuietly(choice, t, session, false, function(outcome) { done(outcome) })
    }

    /// A remote client's answer to the question the pane running
    /// `paneSessionId` asks about a new AI session, `aiId`
    /// (PreprocessedTerminal.answerAiSessionChange): `update` keeps the new
    /// session, false quits its AI. Whether the pane was asking that.
    function answerAiSessionChangeForRemote(paneSessionId, update, aiId) {
        var t = _terminalForSession(paneSessionId)
        return !!t && t.answerAiSessionChange(aiId, update)
    }

    /// Resume `session`, the AI session of a pane Reopen Closed Tab has just
    /// put back, once, at the prompt of that pane's new shell, terminal `t`:
    /// as Resume Session "On This Session" of its note window does, saying
    /// nothing and leaving the pane where it is (_resumeAiSessionQuietly), as
    /// soon as the shell is at its prompt. Looked for by a short timer for up
    /// to _resumeAtPromptMs, and given up once anything is typed into the
    /// pane, its shell is replaced, it holds another AI session or it closes
    /// (_tryResumeAtPrompt). A session not resumed stays in the pane's note
    /// window, to be resumed from there.
    function _resumeAiSessionOnceAtPrompt(t, session) {
        if (!t || !session || !session.sessionId) return
        var waiter = _resumeAtPromptWaiter.createObject(tabsRoot, {
            paneTerminal: t, session: session, paneSessionId: t.getDaemonSessionId()
        })
        waiter.start()
    }

    /// One look of a waiter of _resumeAiSessionOnceAtPrompt at its pane:
    /// whether to look again.
    function _tryResumeAtPrompt(waiter) {
        var t = waiter.paneTerminal
        // Closed, or typed into: a line typed now would run with what the
        // person typed.
        if (!t || !_leafOfTerminal(t) || t.typedInto) return false
        var id = t.getDaemonSessionId()
        if (id === "") return true   // its shell has not started yet
        // Another daemon session than the one it started in: the daemon has
        // started its shell again, in its place (sessionReplaced).
        if (waiter.paneSessionId === "") waiter.paneSessionId = id
        else if (id !== waiter.paneSessionId) return false
        if (t.shellAtPrompt() === "") return true
        // The pane still holds the session it was put back with, and that
        // session is checked again as it is typed: what is typed is what
        // AiSessionLookup.savedSession gives of it, kept under the pane's
        // session -- a program it resumes, a UUID, a folder it keeps, the
        // resume command made again from the first two, and a Codex session
        // looked at again (recheck).
        var wanted = waiter.session
        var held = t.aiSession
        var kept = aiSessions.savedSession(id)
        if (held.program !== wanted.program || held.sessionId !== wanted.sessionId
                || kept.program !== wanted.program || kept.sessionId !== wanted.sessionId)
            return false
        _resumeAiSessionQuietly("here", t, kept, false, null)
        return false
    }

    // How long a pane Reopen Closed Tab put back waits for its new shell's
    // prompt to resume its AI session there (_resumeAiSessionOnceAtPrompt).
    readonly property int _resumeAtPromptMs: 15000

    Component {
        id: _resumeAtPromptWaiter
        Timer {
            id: resumeWaiter
            // Followed by its terminal, which reads null once the pane is gone.
            property Item paneTerminal: null
            property var session: null
            // The daemon session its shell started in, "" until it has one.
            property string paneSessionId: ""
            property int waited: 0
            interval: 250
            repeat: true
            onTriggered: {
                waited += interval
                var again = false
                try {
                    again = tabsRoot._tryResumeAtPrompt(resumeWaiter)
                } finally {
                    // Also when the look threw: never looked at again then.
                    if (!again || waited >= tabsRoot._resumeAtPromptMs) {
                        stop()
                        destroy()
                    }
                }
            }
        }
    }

    /// What saving a note says when what it belongs to has gone, as
    /// _saveEditedNote takes it: { title, text, kept }.
    function _noteGoneTexts(scope) {
        if (scope === "t")
            return { title: qsTr("Tab is gone"),
                     text: qsTr("The tab this note belongs to has closed."),
                     kept: qsTr("That tab closed before this could be saved.") }
        if (scope === "s" && sessionManager.panesSupported)
            return { title: qsTr("Pane is gone"),
                     text: qsTr("The pane this note belongs to has closed."),
                     kept: qsTr("That pane closed before this could be saved.") }
        return { title: qsTr("Tab is gone"),
                 text: qsTr("The session this note belongs to has closed."),
                 kept: qsTr("That session closed before this could be saved.") }
    }

    /// `baseRev` is the revision the user's edit is based on and NEVER changes
    /// inside one editing session.
    function _editNote(id, scope, baseRev, seedText, banner) {
        if (_noteEditorOpen) {
            // Already editing. The draft is filed, so the reason will be waiting
            // the next time this note is opened.
            return
        }
        var gone = _noteGoneTexts(scope)
        if (!_noteOwnerExists(id, scope)) {
            nativeAlert.message(gone.title, gone.text)
            return
        }
        var kind = _noteKind(scope)
        var subject = _noteSubject(id, scope)
        var title = subject !== "" ? subject : kind
        var hint = banner !== ""
                 ? banner
                 : qsTr("Closing saves. Paste a URL over selected text to link it.")

        // The AI session the window shows, and offers to resume.
        var aiTerminal = _noteAiTerminal(id, scope)
        var aiSession = aiTerminal ? aiTerminal.aiSessionForNote() : ({})
        var aiSection = aiSession.sessionId ? Object.assign({ heading: _noteAiHeading(aiTerminal, aiSession) }, aiSession) : ({})

        // One remembered size per note kind, not per session: a per-session
        // entry would outlive its session in the preferences.
        _noteEditorOpen = true
        var text = nativeAlert.promptNote(title, hint, seedText, _noteSizeKey(scope),
                                          subject !== "" ? kind : "", aiSection)
        var closeChoice = nativeAlert.lastNoteAction()
        _noteEditorOpen = false

        // The note is saved first, however that ends, and the choice is
        // carried out after.
        _saveEditedNote(id, scope, baseRev, text, gone.title, gone.text, gone.kept)
        if (closeChoice === "setUpAITools")
            appRoot.openAIToolsSetup(terminalWindow)
        else if (closeChoice !== "")
            _resumeAiSession(closeChoice, aiTerminal, aiSession)
    }

    /// Save what the note editor of _editNote returned.
    function _saveEditedNote(id, scope, baseRev, text, goneTitle, goneText, keptReason) {
        // Re-resolve: the modal runs a nested event loop, so the session can be
        // replaced under it (a daemon restart restarts the shell in place), or
        // the tab closed. Writing through what was found before the dialog
        // would reach a uuid that no longer matches the one the pending draft
        // is filed under.
        if (!_noteOwnerExists(id, scope)) {
            // Keep it rather than print it into a dismissable alert: if that
            // session ever comes back -- a restore, a reattach -- the editor
            // will seed from this.
            _keepUnsavedDraft(id, scope, text, baseRev, keptReason)
            nativeAlert.message(goneTitle,
                                goneText + " " + qsTr("Your text is kept until you quit, in case it comes back."))
            return
        }

        // Refusals the daemon would issue anyway, caught here so the answer is
        // immediate. The text is FILED rather than reopened: closing now saves,
        // so reopening on a validation failure would be a window the user cannot
        // get out of without fixing it.
        var problem = ""
        if (_utf8Length(text) > 4096)   // NOTE_MAX_BYTES
            problem = qsTr("A note holds up to 4096 bytes. Yours is longer, so it was not saved.")
        else if (_hasControlChars(text))
            problem = qsTr("A note cannot contain control characters, so it was not saved.")
        if (problem !== "") {
            _keepUnsavedDraft(id, scope, text, baseRev, problem)
            nativeAlert.message(qsTr("Not saved"),
                                problem + "\n\n" + qsTr("Your text is kept until you quit — reopen the note to fix it."))
            return
        }

        if (text === _noteText(id, scope)) return

        // FILED FIRST, always. If the send then fails there is nothing to
        // recover, and if it succeeds the acknowledgement clears this entry.
        _keepUnsavedDraft(id, scope, text, baseRev, qsTr("Saving…"))

        var requestId = _writeNote(id, scope, text, baseRev)
        if (!requestId) {
            // Nothing was sent, so no answer is coming. Do NOT reopen: closing
            // saves, so reopening on a send failure is a window the user cannot
            // leave while the connection is down. The text is already filed.
            _keepUnsavedDraft(id, scope, text, baseRev,
                              qsTr("Not connected — the note was not saved."))
            nativeAlert.message(qsTr("Not saved"),
                                qsTr("There is no connection to the daemon. Your text is kept until you quit — reopen the note to try again."))
            return
        }
        _pendingNotes[_pendingKey(id, scope, requestId)] = {
            "scope": scope, "id": id, "draft": text, "baseRev": baseRev,
            "requestId": requestId,
            "generation": _unsavedDrafts[_draftKey(id, scope)].generation
        }
    }

    /// The write landed. Retire the draft -- there is nothing left to recover.
    function _onNoteAccepted(requestId, scope, id) {
        var key = _pendingKey(id, scope, requestId)
        var p = _pendingNotes[key]
        delete _pendingNotes[key]
        // Only the draft THIS write was carrying. A late acknowledgement must
        // not erase newer text: send A, reopen, file an oversized B, then A's
        // answer arrives.
        var draftKey = _draftKey(id, scope)
        var kept = _unsavedDrafts[draftKey]
        if (kept && p && kept.generation === p.generation)
            delete _unsavedDrafts[draftKey]
        _refreshNoteBadgeOf(id, scope)
    }

    /// The connection dropped with these writes unanswered. EVERY one of them is
    /// kept. `tabScope`: they are tab note writes, which the backend numbers;
    /// otherwise pane and window note writes, which each pane numbers.
    ///
    /// Nothing is reopened here. This runs inside DaemonClient's disconnect
    /// signal, before it starts reconnecting, so anything modal would stall the
    /// reconnect. The drafts wait in _unsavedDrafts instead.
    function _onNoteWritesAbandoned(requestIds, tabScope) {
        for (var i = 0; i < requestIds.length; i++) {
            for (var key in _pendingNotes) {
                var p = _pendingNotes[key]
                if (!p) continue
                if (String(p.requestId) !== String(requestIds[i]) || (p.scope === "t") !== !!tabScope) continue
                delete _pendingNotes[key]
                // Never over newer text: send A, reopen, file B, then the drop
                // arrives for A -- refiling A here would throw B away.
                if (_hasNewerDraft(p)) continue
                // The ORIGINAL base revision. The daemon commits before it
                // replies, so a drop means the outcome is UNKNOWN, not "nothing
                // was stored" -- rebasing onto a newer value the user never saw
                // is how a recovered draft overwrites somebody else's note.
                _keepUnsavedDraft(p.id, p.scope, p.draft, p.baseRev,
                                  qsTr("The connection dropped before this was confirmed, so it may not have been saved."))
            }
        }
    }

    /// A draft was filed AFTER this write went out, so its text is newer than
    /// the write's. An answer to the write must leave it alone.
    function _hasNewerDraft(p) {
        var kept = _unsavedDrafts[_draftKey(p.id, p.scope)]
        return !!(kept && kept.generation > p.generation)
    }

    /// A write came back refused. Keep the draft with the reason; on a conflict,
    /// put it back in the editor so the user can merge rather than retype.
    function _onNoteRejected(requestId, status, scope, currentText, id) {
        // Matched on the REQUEST ID: two writes to one note can be outstanding
        // at once, and the note alone cannot tell them apart.
        var key = _pendingKey(id, scope, requestId)
        var p = _pendingNotes[key]
        if (!p) return
        delete _pendingNotes[key]
        // Newer text was filed since this write went out; it stays as it is.
        if (_hasNewerDraft(p)) return

        var why
        switch (status) {
            case 1:  why = qsTr("Someone else changed this note first."); break   // NOTE_CONFLICT
            case 2:  why = qsTr("The note is too long."); break   // NOTE_TOO_LARGE
            case 3:  why = qsTr("The note contains characters that cannot be stored."); break   // NOTE_BAD_TEXT
            case 4:  why = scope === "t" ? qsTr("That tab is no longer there.")
                                         : qsTr("That session is no longer there."); break   // NOTE_NOT_FOUND
            case 6:  why = qsTr("It could not be saved. Try again."); break   // NOTE_STORE_FAIL
            default: why = qsTr("It was not saved."); break
        }
        var now = currentText === ""
                ? qsTr("It is currently empty.")
                : qsTr("It now reads: %1").arg(currentText)

        // Rebase onto the value THIS refusal delivered, not onto whatever the
        // cache holds by the time the user closes the editor again. The banner
        // shows exactly this text, so authorising an overwrite of it is their
        // decision.
        var rebased = _noteRevision(id, scope)

        // Kept FIRST. Whatever happens to the dialog below -- the pane closes,
        // the user dismisses it, the app quits -- the text is already safe and
        // the editor will seed from it next time.
        _keepUnsavedDraft(id, scope, p.draft, rebased, why + "\n" + now)

        // Only a CONFLICT reopens the editor: there is a winning text to merge
        // against. Any other refusal would fail the same way again when the
        // editor closed -- a store that cannot write reopened it forever. Those
        // wait, filed with their reason, behind the tab's unsaved badge.
        if (status !== 1) return   // NOTE_CONFLICT

        // Deferred out of the signal stack. Opening a native modal from inside a
        // daemon callback re-enters the event loop underneath the code that
        // emitted it.
        Qt.callLater(function() {
            if (typeof tabsRoot === "undefined" || !tabsRoot) return
            var d = tabsRoot._unsavedDrafts[tabsRoot._draftKey(id, scope)]
            if (!d) return   // already resolved or reopened
            tabsRoot._editNote(id, scope, d.baseRev, d.draft, d.reason)
        })
    }

    function _hasControlChars(s) {
        for (var i = 0; i < s.length; i++) {
            var c = s.charCodeAt(i)
            if (c === 0x0A || c === 0x09) continue   // newline and tab are fine
            if (c < 0x20 || (c >= 0x7F && c <= 0x9F)) return true   // C0, DEL and C1 controls
        }
        return false
    }

    function _utf8Length(s) {
        var n = 0
        for (var i = 0; i < s.length; i++) {
            var c = s.charCodeAt(i)
            if (c < 0x80) n += 1
            else if (c < 0x800) n += 2
            else if (c >= 0xD800 && c <= 0xDBFF) { n += 4; i++ }   // surrogate pair
            else n += 3
        }
        return n
    }

    Component.onCompleted: {
        terminalWindow.profileSettings.currentProfileIndex = appSettings.currentProfileIndex
        _initialWorkDir = terminalWindow.initialWorkDir
        // Mint before any tab exists, so the first SESSION_META already carries it.
        //
        // NOT in restore mode: this runs during createObject, which is BEFORE
        // _restoreWindow's deferred restoreTabs() call, so minting here would
        // put a throwaway uuid on disk and the saved one would only replace it
        // at the next periodic save. restoreTabs() owns both steps in that case.
        //
        // The identity becomes durable at the next ordinary session-state save,
        // not here: captureAllState() reads live delegates, and during
        // construction or restore those have no session ids yet, so a save here
        // would replace a good _SESSION_STATE with a half-built one. A crash
        // between creating a window and the next save orphans a note written in
        // that window (the record survives on disk, nothing claims its uuid).
        if (!terminalWindow._restoreMode && windowUuid === "")
            windowUuid = appRoot.mintUuid()
        if (terminalWindow.awaitsTab) {
            // A tab of another window comes next (takeTab).
            _windowFounderChosen = true
            _noFounder = true
            _initialized = true
        } else if (!terminalWindow._restoreMode) {
            addTab()
            _previousIndex = 0
            _initialized = true
            loadTabProfile(0)
            broadcastAllTabMetadata()
        } else {
            _initialized = true
        }
        // window.onActiveChanged may have fired BEFORE this point with
        // `_initialized` still false and bailed. In that case focus is never
        // delivered to the terminal and the user has to click it before
        // typing. Trigger the focus path here once initialization is done.
        if (terminalWindow.active)
            terminalWindow.focusActivePaneLater()
    }

    // The tab sidebar (TabSidebar.qml), on the left while the window shows it.
    // The tabs sit to its right, and the tab strip over it (sidebarPanelTop);
    // the strip hides when Settings say so (_stripGoesForSidebar), as the
    // sidebar lists the tabs. None of the sidebar exists while it is hidden.
    //
    // Show Sidebar and Hide Sidebar slide it in from the left edge or out
    // (TerminalWindow.toggleSidebar); a window opened or restored with it
    // shown has it at once.
    SidebarSlide {
        id: sidebarSlide
        Component.onCompleted: follow(terminalWindow.sidebarShown, false)
        // The expand lock waits for it (_applyExpandLock); once the tabs
        // have their new size, for the pane in front to grow from where it
        // is now. A function of its own: Qt.callLater runs a function once
        // a turn, with the arguments it was last given.
        onLaidOutChanged: if (laidOut && tabsRoot.expandLocked) Qt.callLater(tabsRoot._expandLockLaidOut)
    }
    Connections {
        target: terminalWindow
        function onSidebarShownChanged() {
            sidebarSlide.follow(terminalWindow.sidebarShown, terminalWindow._sidebarSlides)
        }
    }
    Loader {
        id: sidebarLoader
        // In whole pixels while it slides, and the tabs with it.
        x: sidebarSlide.reveal >= 1 ? 0 : Math.round(-width * (1 - sidebarSlide.reveal))
        z: 1
        anchors.top: parent.top
        anchors.topMargin: tabsRoot.sidebarPanelTop - tabsRoot.sidebarBarHeight
        anchors.bottom: parent.bottom
        width: item ? item.implicitWidth : 0
        active: terminalWindow.sidebarShown || sidebarSlide.reveal > 0
        sourceComponent: Component {
            TabSidebar {
                tabs: tabsRoot
                panes: tabRepeater
            }
        }
    }

    // The window bar's browser button's, held down (TitleBar): browser
    // panes' settings. Under the button, which is in the title bar or, in
    // full screen, the sidebar's top bar.
    Menu {
        id: browserMenu
        BlockAdsMenuItem { }
        MenuSeparator { }
        ClearBrowsingDataMenuItem { }
    }
    // The items both browser menus have (browserMenu, siteMenu).
    component BlockAdsMenuItem: MenuItem {
        text: qsTr("Block Ads and Trackers")
        checkable: true
        // A Binding, not a plain one, which a click would break: Settings >
        // Web changes it too.
        Binding on checked { value: appSettings.browserBlockAds }
        onTriggered: appSettings.browserBlockAds = checked
    }
    // Asks once the click that closes the menu is done (Qt.callLater).
    component ClearBrowsingDataMenuItem: MenuItem {
        text: qsTr("Clear Browsing Data…")
        onTriggered: Qt.callLater(tabsRoot.clearBrowsingData)
    }
    /// Clear Browsing Data from a browser menu (appRoot.clearBrowsingData,
    /// which asks first), with the pages frozen while it asks.
    function clearBrowsingData() {
        _askingForPage = true
        try {
            appRoot.clearBrowsingData()
        } finally {
            _askingForPage = false
        }
    }
    /// The browser button's menu, under `button` (TitleBar).
    function showBrowserMenu(button) {
        browserMenu.popup(button, 0, button.height)
    }

    // A simulator pane's device menu, from the device's name in its header
    // (SplitPane): the simulated devices, by name and system, the booted
    // ones marked and the one the pane shows checked. One chosen is shown in
    // the pane, booted if it is shut down, and is the one the window bar's
    // simulator button opens next (simulatorComponent's showDevice). A
    // booted or booting device's row ends with an X, which shuts that
    // device down instead, shown in a pane or not.
    Menu {
        id: simulatorMenu
        // The screen of the pane whose header opened it, which keeps it
        // should the pane be split or swapped meanwhile.
        property Item screen: null
        readonly property string shownUdid: screen ? screen.udid : ""
        // A press on its own pane's device name closes it before that name's
        // click arrives; the click then must not open it again
        // (showSimulatorMenu), so a second click closes it as a toggle does.
        // Closed by a choice (_chosen, set before it closes), the next click
        // on the name opens it.
        property Item _hiddenScreen: null
        property real _hiddenAt: 0
        property bool _chosen: false
        onAboutToHide: {
            _hiddenScreen = _chosen ? null : screen
            _hiddenAt = Date.now()
            _chosen = false
        }
        MenuItem {
            enabled: false
            visible: !simulatorDevices.loaded || simulatorDevices.devices.length === 0
            height: visible ? implicitHeight : 0
            text: !simulatorDevices.loaded ? qsTr("Looking for Devices…")
                : tabsRoot._menuText(simulatorDevices.error || qsTr("No Devices"))
        }
        // Put in place by index, after the item above: a Repeater's items,
        // once its model changed, went below the items that came after it
        // (measured, Qt 6.10, with a separator after it then).
        Instantiator {
            model: simulatorDevices.devices
            MenuItem {
                id: deviceItem
                required property var modelData
                readonly property bool shown: modelData.udid === simulatorMenu.shownUdid
                text: tabsRoot._menuText(modelData.booted
                                         ? qsTr("%1 · %2 · Booted").arg(modelData.name).arg(modelData.os)
                                         : qsTr("%1 · %2").arg(modelData.name).arg(modelData.os))
                // The one the pane shows, in bold: no check boxes.
                font.bold: shown
                readonly property bool canShutDown: modelData.booted || modelData.booting
                // Room for the X after the text.
                rightPadding: padding + (canShutDown ? shutDownMark.width + spacing : 0)
                onTriggered: {
                    if (simulatorMenu.screen) simulatorMenu.screen.showDevice(modelData.udid)
                    simulatorMenu._chosen = true
                }
                // Shuts this device down without showing it, and every
                // simulator pane showing it shows it shut down (main.qml
                // shutDownSimulator). Its MouseArea takes the press, so the
                // row is not chosen.
                Item {
                    id: shutDownMark
                    visible: deviceItem.canShutDown
                    x: deviceItem.width - width - deviceItem.padding
                    anchors.verticalCenter: parent.verticalCenter
                    width: 18
                    height: 18
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Shut Down %1").arg(deviceItem.modelData.name)
                    Accessible.onPressAction: shutDown()
                    function shutDown() {
                        appRoot.shutDownSimulator(deviceItem.modelData.udid)
                        simulatorMenu._chosen = true
                        simulatorMenu.close()
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: tabsRoot.isDark || deviceItem.highlighted ? "#ffffff" : "#000000"
                        opacity: shutDownMouse.pressed ? 0.2 : shutDownMouse.containsMouse ? 0.12 : 0
                    }
                    Image {
                        anchors.centerIn: parent
                        source: shutDownMark.visible
                                ? "image://sfsymbol/xmark?size=9&mono=1"
                                  + (deviceItem.highlighted ? "&color=ffffff" : "&dark=" + (tabsRoot.isDark ? "1" : "0"))
                                : ""
                        sourceSize: Qt.size(18, 18)
                        width: 9
                        height: 9
                        fillMode: Image.PreserveAspectFit
                    }
                    MouseArea {
                        id: shutDownMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: shutDownMark.shutDown()
                    }
                    StyledToolTip {
                        visible: shutDownMouse.containsMouse && !shutDownMouse.pressed
                        delay: 700
                        text: shutDownMark.Accessible.name
                    }
                }
            }
            onObjectAdded: function(index, object) { simulatorMenu.insertItem(index + 1, object) }
            onObjectRemoved: function(index, object) { simulatorMenu.removeItem(object) }
        }
        onAboutToShow: tabsRoot._fitMenuWidth(simulatorMenu, 480)
    }
    Connections {
        target: simulatorDevices
        function onDevicesChanged() {
            if (simulatorMenu.visible) Qt.callLater(tabsRoot._fitMenuWidth, simulatorMenu, 480)
        }
    }
    /// The device menu of simulator pane `pane`, under `button`, the
    /// device's name in its header (SplitPane), with the devices looked up
    /// again; closed instead when it is open, or was closed by the press of
    /// this same click.
    function showSimulatorMenu(button, pane) {
        var screen = pane ? pane.simulator : null
        if (simulatorMenu.visible) {
            simulatorMenu.close()
            return
        }
        if (screen && simulatorMenu._hiddenScreen === screen && Date.now() - simulatorMenu._hiddenAt < 500) {
            simulatorMenu._hiddenScreen = null
            return
        }
        simulatorMenu.screen = screen
        simulatorDevices.refresh()
        simulatorMenu.popup(button, 0, button.height + 4)
    }

    // An Android pane's AVD menu, from the AVD's name in its header
    // (SplitPane): the Android SDK's virtual devices, by name, those whose
    // emulator runs or is starting marked and the one the pane shows in
    // bold. One chosen is shown in the pane, booted if no emulator runs it
    // (androidComponent's showDevice). A running or starting AVD's row ends
    // with an X, which shuts its emulator down instead, shown in a pane or
    // not (main.qml shutDownAndroid). Laid out as simulatorMenu is.
    Menu {
        id: androidMenu
        // The screen of the pane whose header opened it, which keeps it
        // should the pane be split or swapped meanwhile.
        property Item screen: null
        readonly property string shownAvd: screen ? screen.avd : ""
        // As simulatorMenu's: a press on its own pane's AVD name closes it
        // before that name's click arrives, which must not open it again.
        property Item _hiddenScreen: null
        property real _hiddenAt: 0
        property bool _chosen: false
        onAboutToHide: {
            _hiddenScreen = _chosen ? null : screen
            _hiddenAt = Date.now()
            _chosen = false
        }
        MenuItem {
            enabled: false
            visible: !androidEmulators.loaded || androidEmulators.devices.length === 0
            height: visible ? implicitHeight : 0
            text: !androidEmulators.loaded ? qsTr("Looking for Virtual Devices…")
                : tabsRoot._menuText(androidEmulators.error || qsTr("No Virtual Devices"))
        }
        // Put in place by index, as simulatorMenu's rows are.
        Instantiator {
            model: androidEmulators.devices
            MenuItem {
                id: avdItem
                required property var modelData
                readonly property bool shown: modelData.name === androidMenu.shownAvd
                readonly property bool canShutDown: modelData.running || modelData.starting
                text: tabsRoot._menuText(modelData.starting ? qsTr("%1 · Starting").arg(modelData.name)
                                         : modelData.running ? qsTr("%1 · Running").arg(modelData.name)
                                         : modelData.name)
                // The one the pane shows, in bold: no check boxes.
                font.bold: shown
                // Room for the X after the text.
                rightPadding: padding + (canShutDown ? avdShutDownMark.width + spacing : 0)
                onTriggered: {
                    if (androidMenu.screen) androidMenu.screen.showDevice(modelData.name)
                    androidMenu._chosen = true
                }
                // Shuts this AVD's emulator down without showing it. Its
                // MouseArea takes the press, so the row is not chosen.
                Item {
                    id: avdShutDownMark
                    visible: avdItem.canShutDown
                    x: avdItem.width - width - avdItem.padding
                    anchors.verticalCenter: parent.verticalCenter
                    width: 18
                    height: 18
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Shut Down %1").arg(avdItem.modelData.name)
                    Accessible.onPressAction: shutDown()
                    function shutDown() {
                        appRoot.shutDownAndroid(avdItem.modelData.name)
                        androidMenu._chosen = true
                        androidMenu.close()
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: tabsRoot.isDark || avdItem.highlighted ? "#ffffff" : "#000000"
                        opacity: avdShutDownMouse.pressed ? 0.2 : avdShutDownMouse.containsMouse ? 0.12 : 0
                    }
                    Image {
                        anchors.centerIn: parent
                        source: avdShutDownMark.visible
                                ? "image://sfsymbol/xmark?size=9&mono=1"
                                  + (avdItem.highlighted ? "&color=ffffff" : "&dark=" + (tabsRoot.isDark ? "1" : "0"))
                                : ""
                        sourceSize: Qt.size(18, 18)
                        width: 9
                        height: 9
                        fillMode: Image.PreserveAspectFit
                    }
                    MouseArea {
                        id: avdShutDownMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: avdShutDownMark.shutDown()
                    }
                    StyledToolTip {
                        visible: avdShutDownMouse.containsMouse && !avdShutDownMouse.pressed
                        delay: 700
                        text: avdShutDownMark.Accessible.name
                    }
                }
            }
            onObjectAdded: function(index, object) { androidMenu.insertItem(index + 1, object) }
            onObjectRemoved: function(index, object) { androidMenu.removeItem(object) }
        }
        onAboutToShow: tabsRoot._fitMenuWidth(androidMenu, 480)
    }
    Connections {
        target: androidEmulators
        function onDevicesChanged() {
            if (androidMenu.visible) Qt.callLater(tabsRoot._fitMenuWidth, androidMenu, 480)
        }
    }
    /// The AVD menu of Android pane `pane`, under `button`, the AVD's name
    /// in its header (SplitPane), with the AVDs looked up again; closed
    /// instead when it is open, or was closed by the press of this same
    /// click.
    function showAndroidMenu(button, pane) {
        var screen = pane ? pane.android : null
        if (androidMenu.visible) {
            androidMenu.close()
            return
        }
        if (screen && androidMenu._hiddenScreen === screen && Date.now() - androidMenu._hiddenAt < 500) {
            androidMenu._hiddenScreen = null
            return
        }
        androidMenu.screen = screen
        androidEmulators.refresh()
        androidMenu.popup(button, 0, button.height + 4)
    }

    // A simulator pane's Audio Input button's, in its header (SplitPane):
    // which of the Mac's audio inputs the device hears, for its microphone,
    // checked: the Mac's default input, whichever that is at the time, then
    // each of the Mac's inputs. One chosen is the device's from then on,
    // booted or not (simulatorComponent's setAudioInput); the Mac's own
    // default input is left as it is. Looked up again each time it opens;
    // while it is looked up, or when it cannot be, the first row says so
    // and nothing can be chosen. The header's overflow menu has the same as
    // a submenu while the button is left out (paneHeaderMoreMenu).
    component SimulatorAudioMenu: Menu {
        id: audioMenu
        // The screen of the pane whose header opened it, as simulatorMenu's.
        property Item screen: null
        // The lookup waited for (SimulatorDevices::lookUpAudioInput), 0 for
        // none, and what it found: why it could not, the uid of the input
        // heard ("" for the Mac's default) and the Mac's inputs.
        property int _request: 0
        property bool _loaded: false
        property string _error: ""
        property string _input: ""
        property var _inputs: []
        readonly property bool _choosable: _loaded && _error === ""
        // The Mac's default input's name now; "" when it has none.
        readonly property string _macDefaultName: {
            for (var i = 0; i < _inputs.length; i++)
                if (_inputs[i].macDefault) return _inputs[i].name
            return ""
        }
        // The device hears an input the Mac does not have now.
        readonly property bool _heardGone: _choosable && _input !== ""
                                           && !_inputs.some(function(d) { return d.uid === audioMenu._input })
        // As simulatorMenu's: a second click on the button closes it.
        property Item _hiddenScreen: null
        property real _hiddenAt: 0
        property bool _chosen: false
        // An input was chosen: for a menu it is a submenu of.
        signal chosen()
        onAboutToHide: {
            _hiddenScreen = _chosen ? null : screen
            _hiddenAt = Date.now()
            _chosen = false
        }
        function _load() {
            _loaded = false
            _error = ""
            _input = ""
            _inputs = []
            _request = 0
            if (screen && screen.udid !== "") {
                _request = simulatorDevices.lookUpAudioInput(screen.udid)
            } else {
                _loaded = true
                _error = qsTr("No device is shown yet")
            }
        }
        function _choose(uid) {
            if (screen) screen.setAudioInput(uid)
            _chosen = true
            chosen()
        }
        MenuItem {
            enabled: false
            visible: !audioMenu._choosable || audioMenu._heardGone
            height: visible ? implicitHeight : 0
            text: !audioMenu._loaded ? qsTr("Looking for Audio Inputs…")
                : audioMenu._error !== "" ? tabsRoot._menuText(audioMenu._error)
                : qsTr("Hears an Input the Mac No Longer Has")
        }
        MenuItem {
            visible: audioMenu._choosable
            height: visible ? implicitHeight : 0
            text: audioMenu._macDefaultName !== ""
                  ? tabsRoot._menuText(qsTr("Mac's Default Input (%1)").arg(audioMenu._macDefaultName))
                  : qsTr("Mac's Default Input")
            checkable: true
            // A click toggles it, which ends a plain binding: given again at
            // once, so the input the device hears stays the one checked.
            checked: audioMenu._input === ""
            onTriggered: {
                checked = Qt.binding(function() { return audioMenu._input === "" })
                audioMenu._choose("")
            }
        }
        MenuSeparator {
            visible: audioMenu._choosable && audioMenu._inputs.length > 0
            height: visible ? implicitHeight : 0
        }
        // Put in place by index, after the items above, as simulatorMenu's.
        Instantiator {
            model: audioMenu._inputs
            MenuItem {
                id: audioInputItem
                required property var modelData
                text: tabsRoot._menuText(modelData.name)
                checkable: true
                // Given again once clicked, as the Mac's default's.
                checked: audioMenu._input === modelData.uid
                onTriggered: {
                    checked = Qt.binding(function() { return audioMenu._input === audioInputItem.modelData.uid })
                    audioMenu._choose(modelData.uid)
                }
            }
            onObjectAdded: function(index, object) { audioMenu.insertItem(index + 3, object) }
            onObjectRemoved: function(index, object) { audioMenu.removeItem(object) }
        }
        onAboutToShow: tabsRoot._fitMenuWidth(audioMenu, 480)
        Connections {
            target: simulatorDevices
            function onAudioInputFinished(request, udid, ok, error, state) {
                if (request !== audioMenu._request) return
                audioMenu._request = 0
                audioMenu._error = ok ? "" : error
                audioMenu._input = state.input || ""
                audioMenu._inputs = state.inputs || []
                audioMenu._loaded = true
                if (audioMenu.visible) Qt.callLater(tabsRoot._fitMenuWidth, audioMenu, 480)
            }
        }
    }
    SimulatorAudioMenu { id: simulatorAudioMenu }
    /// The audio input menu of simulator pane `pane`, under `button`, the
    /// Audio Input button in its header (SplitPane), with the inputs looked
    /// up again; closed instead when it is open, or was closed by the press
    /// of this same click, as showSimulatorMenu.
    function showSimulatorAudioMenu(button, pane) {
        var screen = pane ? pane.simulator : null
        if (simulatorAudioMenu.visible) {
            simulatorAudioMenu.close()
            return
        }
        if (screen && simulatorAudioMenu._hiddenScreen === screen && Date.now() - simulatorAudioMenu._hiddenAt < 500) {
            simulatorAudioMenu._hiddenScreen = null
            return
        }
        simulatorAudioMenu.screen = screen
        simulatorAudioMenu._load()
        simulatorAudioMenu.popup(button, 0, button.height + 4)
    }

    // The overflow button's, in a pane header too narrow for all its
    // buttons (SplitPane's simulatorMoreButton, androidMoreButton): the
    // buttons left out, in the header's order, each with its symbol and
    // label (the appearance's telling the one set), faint as it is, and
    // doing what a click on it does; Audio Input as a submenu, the menu its
    // button opens.
    Menu {
        id: paneHeaderMoreMenu
        // The screen of the pane whose header opened it, as simulatorMenu's
        // or androidMenu's, and the buttons left out there (SplitPane's
        // simulatorFit.leftOut() or androidFit.leftOut()): the device's
        // controls, Audio Input (null while it is shown) and the bar's
        // others; and the Audio Input submenu of the pane's kind.
        property Item screen: null
        property var _controls: []
        property Item _audio: null
        property var _bar: []
        property Menu _audioMenu: null
        // As simulatorMenu's: a second click on the button closes it.
        property Item _hiddenScreen: null
        property real _hiddenAt: 0
        property bool _chosen: false
        onAboutToHide: {
            _hiddenScreen = _chosen ? null : screen
            _hiddenAt = Date.now()
            _chosen = false
        }
        // The item of each of its submenus, Audio Input for a simulator
        // pane and for an Android pane: the pane's kind's there while the
        // button is left out, with its symbol, and faint as it is. Given
        // before the submenus, which take their items when they are added.
        delegate: MenuItem {
            visible: !!paneHeaderMoreMenu._audio && subMenu === paneHeaderMoreMenu._audioMenu
            height: visible ? implicitHeight : 0
            enabled: !!paneHeaderMoreMenu._audio && paneHeaderMoreMenu._audio.enabled
            icon.source: paneHeaderMoreMenu._audio
                         ? tabsRoot._menuIcon(paneHeaderMoreMenu._audio.symbol, enabled, highlighted) : ""
        }
        // Put in place by index, as simulatorMenu's: the controls before the
        // line and the Audio Input items, the bar's others after them.
        Instantiator {
            model: paneHeaderMoreMenu._controls
            HeaderButtonMenuItem { }
            onObjectAdded: function(index, object) { paneHeaderMoreMenu.insertItem(index, object) }
            onObjectRemoved: function(index, object) { paneHeaderMoreMenu.removeItem(object) }
        }
        MenuSeparator {
            visible: paneHeaderMoreMenu._controls.length > 0
                     && (!!paneHeaderMoreMenu._audio || paneHeaderMoreMenu._bar.length > 0)
            height: visible ? implicitHeight : 0
        }
        // Each given the screen only while it is the pane's kind's
        // (_audioMenu): the Android one reads its screen's audioInputState,
        // which only an Android pane's has.
        SimulatorAudioMenu {
            id: paneHeaderMoreAudioMenu
            title: qsTr("Audio Input")
            screen: paneHeaderMoreMenu._audioMenu === paneHeaderMoreAudioMenu ? paneHeaderMoreMenu.screen : null
            onChosen: paneHeaderMoreMenu._chosen = true
        }
        AndroidAudioMenu {
            id: paneHeaderMoreAndroidAudioMenu
            title: qsTr("Audio Input")
            screen: paneHeaderMoreMenu._audioMenu === paneHeaderMoreAndroidAudioMenu ? paneHeaderMoreMenu.screen : null
            onChosen: paneHeaderMoreMenu._chosen = true
        }
        Instantiator {
            model: paneHeaderMoreMenu._bar
            HeaderButtonMenuItem { }
            onObjectAdded: function(index, object) {
                paneHeaderMoreMenu.insertItem(paneHeaderMoreMenu._controls.length + 3 + index, object)
            }
            onObjectRemoved: function(index, object) { paneHeaderMoreMenu.removeItem(object) }
        }
        onAboutToShow: tabsRoot._fitMenuWidth(paneHeaderMoreMenu, 480)
    }
    // An item of paneHeaderMoreMenu, for a header button left out
    // (SplitPane's BrowserButton, `modelData`): its symbol and label, faint
    // as it is, and a click on it once chosen.
    component HeaderButtonMenuItem: MenuItem {
        required property var modelData
        text: modelData ? modelData.label : ""
        icon.source: modelData ? tabsRoot._menuIcon(modelData.symbol, enabled, highlighted) : ""
        enabled: !!modelData && modelData.enabled
        onTriggered: {
            paneHeaderMoreMenu._chosen = true
            if (modelData) modelData.clicked()
        }
    }
    /// The overflow menu of pane `pane`, under `button`, the overflow
    /// button in its header (SplitPane), for the buttons `leftOut` there
    /// (SplitPane's simulatorFit.leftOut() or androidFit.leftOut()); closed
    /// instead when it is open, or was closed by the press of this same
    /// click, as showSimulatorMenu.
    function showPaneHeaderMoreMenu(button, pane, leftOut) {
        var android = !!pane && !!pane.android
        var screen = pane ? (android ? pane.android : pane.simulator) : null
        if (paneHeaderMoreMenu.visible) {
            paneHeaderMoreMenu.close()
            return
        }
        if (screen && paneHeaderMoreMenu._hiddenScreen === screen && Date.now() - paneHeaderMoreMenu._hiddenAt < 500) {
            paneHeaderMoreMenu._hiddenScreen = null
            return
        }
        paneHeaderMoreMenu.screen = screen
        // The controls first: the bar's others are put in place after them.
        paneHeaderMoreMenu._controls = leftOut.controls
        paneHeaderMoreMenu._audio = leftOut.audio
        paneHeaderMoreMenu._bar = leftOut.bar
        paneHeaderMoreMenu._audioMenu = android ? paneHeaderMoreAndroidAudioMenu : paneHeaderMoreAudioMenu
        // Its inputs looked up or read as they are for the button's menu,
        // as it opens.
        if (leftOut.audio && android) paneHeaderMoreAndroidAudioMenu._inputs = androidMicrophones.inputs()
        else if (leftOut.audio) paneHeaderMoreAudioMenu._load()
        paneHeaderMoreMenu.popup(button, 0, button.height + 4)
    }

    // A menu item with its key at its right, as a macOS menu shows it:
    // `shortcut`, as text ("⇧⌘S"), fainter than the item's name; the
    // style's (Fusion) shows none. Not for a checkable item or one with an
    // icon or a submenu, which keep the style's.
    component ShortcutMenuItem: MenuItem {
        id: shortcutItem
        property string shortcut: ""
        contentItem: Item {
            readonly property color ink: shortcutItem.down || shortcutItem.highlighted
                                         ? shortcutItem.palette.highlightedText : shortcutItem.palette.text
            implicitWidth: itemName.implicitWidth + (itemKeys.text !== "" ? 28 + itemKeys.implicitWidth : 0)
            implicitHeight: Math.max(itemName.implicitHeight, itemKeys.implicitHeight)
            Text {
                id: itemName
                anchors.left: parent.left
                anchors.right: itemKeys.text !== "" ? itemKeys.left : parent.right
                anchors.rightMargin: itemKeys.text !== "" ? 28 : 0
                anchors.verticalCenter: parent.verticalCenter
                text: shortcutItem.text
                font: shortcutItem.font
                color: parent.ink
                elide: Text.ElideRight
            }
            Text {
                id: itemKeys
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: shortcutItem.shortcut
                font: shortcutItem.font
                color: parent.ink
                opacity: shortcutItem.highlighted || !shortcutItem.enabled ? 1.0 : 0.6
            }
        }
    }

    // A file pane's menu, from the button at the right of its header
    // (SplitPane's fileMoreButton): what the file shown has, each item
    // there only for a file it applies to. Each runs once the menu has
    // closed (_run): Save As's panel and the questions are modal, and run
    // a nested event loop. An item's key is the one the pane takes while it
    // has the keyboard (FilePaneView::handleCommandKey), or the window's
    // (TerminalWindow's zoom actions, which a focused file pane has);
    // items with none show none. Open, Save and Share are its header's
    // buttons too, which a narrow header leaves out (SplitPane's fileFit);
    // Show Files is, at its left, always.
    Menu {
        id: fileMenu
        // The pane whose header opened it, its view, kept should the pane be
        // split or swapped meanwhile, and the button it opened from, which
        // Share's menu points at.
        property Item pane: null
        property Item view: null
        property Item button: null
        readonly property string kind: view ? view.kind : ""
        readonly property bool isText: kind === "text"
        readonly property bool isJson: isText && view.language === "json"
        readonly property bool isXml: isText && view.language === "xml"
        readonly property bool zooms: kind === "text" || kind === "pdf" || kind === "image" || kind === "web"
        readonly property bool finds: kind === "text" || kind === "pdf" || kind === "web"
        readonly property bool hasFile: !!view && view.path !== ""
        readonly property bool handedOver: !!pane && pane.handedOver.length > 0
        // As paneHeaderMoreMenu's: a second click on the button closes it.
        property Item _hiddenView: null
        property real _hiddenAt: 0
        property bool _chosen: false
        onAboutToHide: {
            _hiddenView = _chosen ? null : view
            _hiddenAt = Date.now()
            _chosen = false
        }
        function _run(act) {
            _chosen = true
            var v = view
            Qt.callLater(function() { if (v) act(v) })
        }
        // The View submenu's item. Given before the submenu, which takes it
        // when it is added.
        delegate: MenuItem {
            visible: fileMenu.zooms
            height: visible ? implicitHeight : 0
        }
        // A new file beside this one, in a pane of its own.
        MenuItem {
            text: qsTr("New File")
            onTriggered: {
                fileMenu._chosen = true
                var pane = fileMenu.pane
                Qt.callLater(function() {
                    if (pane && pane._alive && pane.isLeaf && _indexOfRootPane(pane._rootPane()) >= 0
                            && pane.split(Qt.Horizontal, { paneKind: "file", path: "" }))
                        broadcastAllTabMetadata()
                })
            }
        }
        MenuItem {
            text: qsTr("Open File…")
            onTriggered: fileMenu._run(function(v) { v.chooseAndOpen() })
        }
        MenuSeparator { }
        ShortcutMenuItem {
            text: qsTr("Save")
            shortcut: "⌘S"
            visible: fileMenu.isText
            height: visible ? implicitHeight : 0
            enabled: !!fileMenu.view && fileMenu.view.editable
                     && (fileMenu.view.modified || fileMenu.view.path === "")
            onTriggered: fileMenu._run(function(v) { v.save() })
        }
        ShortcutMenuItem {
            text: qsTr("Save As…")
            shortcut: "⇧⌘S"
            visible: fileMenu.isText
            height: visible ? implicitHeight : 0
            onTriggered: fileMenu._run(function(v) { v.saveAs() })
        }
        MenuItem {
            text: qsTr("Reload from Disk")
            enabled: fileMenu.hasFile
            onTriggered: fileMenu._run(function(v) { v.reload() })
        }
        MenuSeparator { visible: fileMenu.finds; height: visible ? implicitHeight : 0 }
        ShortcutMenuItem {
            text: qsTr("Find…")
            shortcut: "⌘F"
            visible: fileMenu.finds
            height: visible ? implicitHeight : 0
            onTriggered: fileMenu._run(function(v) { v.showFind(false) })
        }
        ShortcutMenuItem {
            text: qsTr("Find and Replace…")
            shortcut: "⌥⌘F"
            visible: fileMenu.isText
            height: visible ? implicitHeight : 0
            enabled: !!fileMenu.view && fileMenu.view.editable
            onTriggered: fileMenu._run(function(v) { v.showFind(true) })
        }
        ShortcutMenuItem {
            text: qsTr("Go to Line…")
            shortcut: "⌘L"
            visible: fileMenu.isText
            height: visible ? implicitHeight : 0
            onTriggered: fileMenu._run(function(v) { v.goToLine() })
        }
        MenuItem {
            text: fileMenu.isJson ? qsTr("Format JSON") : qsTr("Format XML")
            visible: fileMenu.isJson || fileMenu.isXml
            height: visible ? implicitHeight : 0
            enabled: !!fileMenu.view && fileMenu.view.editable
            onTriggered: fileMenu._run(function(v) { v.formatText() })
        }
        MenuItem {
            text: qsTr("Validate JSON")
            visible: fileMenu.isJson
            height: visible ? implicitHeight : 0
            onTriggered: fileMenu._run(function(v) { v.validateJson() })
        }
        MenuSeparator { }
        MenuItem {
            text: !!fileMenu.view && fileMenu.view.previewShown ? qsTr("Show Source") : qsTr("Show Preview")
            visible: !!fileMenu.view && fileMenu.view.canPreview
            height: visible ? implicitHeight : 0
            onTriggered: fileMenu._run(function(v) { v.togglePreview() })
        }
        // The pane's file explorer, as its header's button.
        ShortcutMenuItem {
            text: !!fileMenu.view && fileMenu.view.explorerShown ? qsTr("Hide Files") : qsTr("Show Files")
            shortcut: "⇧⌘E"
            onTriggered: fileMenu._run(function(v) { v.toggleExplorer() })
        }
        // How the file is shown, for the kinds that zoom: the others have none
        // of it, and no submenu (delegate).
        Menu {
            title: qsTr("View")
            // Bindings, not plain ones, which a click would break.
            MenuItem {
                text: qsTr("Word Wrap")
                visible: fileMenu.isText
                height: visible ? implicitHeight : 0
                checkable: true
                Binding on checked { value: !!fileMenu.view && fileMenu.view.wordWrap }
                onTriggered: { fileMenu._chosen = true; if (fileMenu.view) fileMenu.view.wordWrap = checked }
            }
            MenuItem {
                text: qsTr("Line Numbers")
                visible: fileMenu.isText
                height: visible ? implicitHeight : 0
                checkable: true
                Binding on checked { value: !!fileMenu.view && fileMenu.view.lineNumbers }
                onTriggered: { fileMenu._chosen = true; if (fileMenu.view) fileMenu.view.lineNumbers = checked }
            }
            // The header's Background button's menu, from this menu's button.
            MenuItem {
                readonly property var _choice: fileMenu.view
                                               ? Utils.fileBackgrounds[fileMenu.view.backgroundChoice] : null
                text: qsTr("Background: %1…").arg(_choice ? _choice.name : "")
                visible: fileMenu.isText
                height: visible ? implicitHeight : 0
                onTriggered: {
                    var b = fileMenu.button, p = fileMenu.pane
                    fileMenu._run(function(v) { if (b && p) tabsRoot.showFileBackgroundMenu(b, p) })
                }
            }
            MenuItem {
                text: qsTr("Thumbnails")
                visible: fileMenu.kind === "pdf"
                height: visible ? implicitHeight : 0
                checkable: true
                Binding on checked { value: !!fileMenu.view && fileMenu.view.sidebarShown }
                onTriggered: { fileMenu._chosen = true; if (fileMenu.view) fileMenu.view.sidebarShown = checked }
            }
            MenuSeparator { visible: fileMenu.isText || fileMenu.kind === "pdf"; height: visible ? implicitHeight : 0 }
            ShortcutMenuItem {
                text: qsTr("Zoom In")
                shortcut: "⌘+"
                onTriggered: fileMenu._run(function(v) { v.zoomBy(1) })
            }
            ShortcutMenuItem {
                text: qsTr("Zoom Out")
                shortcut: "⌘−"
                onTriggered: fileMenu._run(function(v) { v.zoomBy(-1) })
            }
            ShortcutMenuItem {
                text: qsTr("Actual Size")
                shortcut: "⌘0"
                onTriggered: fileMenu._run(function(v) { v.actualSize() })
            }
            MenuItem {
                text: qsTr("Zoom to Fit")
                visible: fileMenu.kind === "pdf" || fileMenu.kind === "image"
                height: visible ? implicitHeight : 0
                onTriggered: fileMenu._run(function(v) { v.zoomToFit() })
            }
        }
        MenuSeparator { }
        // The share menu for the file as saved, pointing at the menu's button.
        MenuItem {
            text: qsTr("Share…")
            enabled: fileMenu.hasFile
            onTriggered: {
                var b = fileMenu.button
                fileMenu._run(function(v) { if (b) shareHelper.shareFile(v.path, b, b.width / 2, b.height) })
            }
        }
        MenuItem {
            text: qsTr("Show in Finder")
            enabled: fileMenu.hasFile
            onTriggered: fileMenu._run(function(v) { v.revealInFinder() })
        }
        // In the app the Mac opens it with, as a double click in the Finder.
        MenuItem {
            text: qsTr("Open with Default App")
            enabled: fileMenu.hasFile
            onTriggered: fileMenu._run(function(v) {
                Qt.openUrlExternally(Utils.localFileUrl(v.path))
            })
        }
        MenuItem {
            text: qsTr("Copy Path")
            enabled: fileMenu.hasFile
            onTriggered: { fileMenu._chosen = true; if (fileMenu.view) fileIO.setClipboardText(fileMenu.view.path) }
        }
        // This pane, while an AI tool holds it. The tab bar's menu offers the
        // same, but a window with one tab shows no tab bar.
        MenuSeparator { visible: fileMenu.handedOver; height: visible ? implicitHeight : 0 }
        MenuItem {
            text: qsTr("Take Back from AI")
            visible: fileMenu.handedOver
            height: visible ? implicitHeight : 0
            onTriggered: fileMenu._run(function(v) { v.takeBack() })
        }
        onAboutToShow: tabsRoot._fitMenuWidth(fileMenu, 360)
    }
    /// The menu of file pane `pane`, under `button`, the button at the right
    /// of its header (SplitPane); closed instead when it is open, or was
    /// closed by the press of this same click, as showPaneHeaderMoreMenu.
    function showFileMenu(button, pane) {
        var view = pane ? pane.fileView : null
        if (fileMenu.visible) {
            fileMenu.close()
            return
        }
        if (view && fileMenu._hiddenView === view && Date.now() - fileMenu._hiddenAt < 500) {
            fileMenu._hiddenView = null
            return
        }
        fileMenu.pane = pane
        fileMenu.view = view
        fileMenu.button = button
        fileMenu.popup(button, 0, button.height + 4)
    }

    // A file pane's text background (FilePaneView.backgroundChoice), from
    // its header's Background button (SplitPane fileBackgroundButton) or its
    // menu's: the one it has checked. One chosen is the file's own while
    // the app runs, over its group's in Settings > Editor; Custom… asks for
    // the color (fileBackgroundDialog), the file's present one picked.
    Menu {
        id: fileBackgroundMenu
        property Item view: null
        // As fileMenu's: a second click on the button closes it.
        property Item _hiddenView: null
        property real _hiddenAt: 0
        property bool _chosen: false
        onAboutToHide: {
            _hiddenView = _chosen ? null : view
            _hiddenAt = Date.now()
            _chosen = false
        }
        FileBackgroundItem { choice: "profile" }
        FileBackgroundItem { choice: "dark" }
        FileBackgroundItem { choice: "light" }
        FileBackgroundItem { choice: "auto" }
        FileBackgroundItem { choice: "custom" }
    }
    component FileBackgroundItem: MenuItem {
        id: backgroundItem
        property string choice
        text: choice === "custom" ? qsTr("Custom…") : Utils.fileBackgrounds[choice].name
        checkable: true
        // Given again once clicked, as an audio input's.
        checked: !!fileBackgroundMenu.view && fileBackgroundMenu.view.backgroundChoice === choice
        onTriggered: {
            checked = Qt.binding(function() {
                return !!fileBackgroundMenu.view && fileBackgroundMenu.view.backgroundChoice === backgroundItem.choice
            })
            var v = fileBackgroundMenu.view
            fileBackgroundMenu._chosen = true
            if (!v) return
            if (choice === "custom") {
                // Once the menu has closed: the panel is modal.
                Qt.callLater(function() {
                    fileBackgroundDialog.view = v
                    fileBackgroundDialog.selectedColor = v.customBackground
                    fileBackgroundDialog.open()
                })
            } else {
                v.backgroundChoice = choice
            }
        }
    }
    ColorDialog {
        id: fileBackgroundDialog
        property Item view: null
        title: qsTr("Background Color")
        modality: Qt.ApplicationModal
        onAccepted: if (view) view.customBackground = selectedColor
    }

    function showFileBackgroundMenu(button, pane) {
        var view = pane ? pane.fileView : null
        if (fileBackgroundMenu.visible) {
            fileBackgroundMenu.close()
            return
        }
        if (view && fileBackgroundMenu._hiddenView === view && Date.now() - fileBackgroundMenu._hiddenAt < 500) {
            fileBackgroundMenu._hiddenView = null
            return
        }
        if (!view) return
        fileBackgroundMenu.view = view
        fileBackgroundMenu.popup(button, 0, button.height + 4)
    }

    // An Android pane's Audio Input button's, in its header (SplitPane):
    // which of the Mac's audio inputs the AVD shown hears, for its
    // microphone, checked: none, as an AVD starts out, then each of the
    // Mac's inputs. One chosen is the AVD's from then on, in every pane that
    // shows it and whether its emulator runs or not (androidComponent's
    // setAudioInput), heard by what records on the device while CRT Plus
    // runs; the Mac's own default input is left as it is, and no input is
    // open but the one chosen, and that only while something records. The
    // Mac's inputs are read each time it opens. When the one chosen cannot
    // be heard, the first row says why. The header's overflow menu has the
    // same as a submenu while the button is left out (paneHeaderMoreMenu).
    component AndroidAudioMenu: Menu {
        id: audioMenu
        // The screen of the pane whose header opened it, as androidMenu's.
        property Item screen: null
        // What the AVD shown hears (androidComponent's audioInputState);
        // null for none.
        readonly property var _heard: screen ? screen.audioInputState : null
        readonly property string _input: _heard ? _heard.input : ""
        // The Mac's audio inputs, as they were when it opened.
        property var _inputs: []
        // The AVD hears an input the Mac does not have now.
        readonly property bool _heardGone: _input !== ""
                                           && !_inputs.some(function(d) { return d.uid === audioMenu._input })
        // As androidMenu's: a second click on the button closes it.
        property Item _hiddenScreen: null
        property real _hiddenAt: 0
        property bool _chosen: false
        // An input was chosen: for a menu it is a submenu of.
        signal chosen()
        onAboutToHide: {
            _hiddenScreen = _chosen ? null : screen
            _hiddenAt = Date.now()
            _chosen = false
        }
        function _choose(uid) {
            if (screen) screen.setAudioInput(uid)
            _chosen = true
            chosen()
        }
        MenuItem {
            enabled: false
            visible: audioMenu._heardGone || (!!audioMenu._heard && audioMenu._heard.error !== "")
            height: visible ? implicitHeight : 0
            text: audioMenu._heardGone ? qsTr("Hears an Input the Mac No Longer Has")
                : audioMenu._heard ? tabsRoot._menuText(audioMenu._heard.error) : ""
        }
        MenuItem {
            text: qsTr("No Audio Input")
            checkable: true
            // A click toggles it, which ends a plain binding: given again at
            // once, so the input the AVD hears stays the one checked.
            checked: audioMenu._input === ""
            onTriggered: {
                checked = Qt.binding(function() { return audioMenu._input === "" })
                audioMenu._choose("")
            }
        }
        MenuSeparator {
            visible: audioMenu._inputs.length > 0
            height: visible ? implicitHeight : 0
        }
        // Put in place by index, after the items above, as androidMenu's.
        Instantiator {
            model: audioMenu._inputs
            MenuItem {
                id: androidAudioInputItem
                required property var modelData
                text: tabsRoot._menuText(modelData.name)
                checkable: true
                // Given again once clicked, as No Audio Input's.
                checked: audioMenu._input === modelData.uid
                onTriggered: {
                    checked = Qt.binding(function() {
                        return audioMenu._input === androidAudioInputItem.modelData.uid
                    })
                    audioMenu._choose(modelData.uid)
                }
            }
            onObjectAdded: function(index, object) { audioMenu.insertItem(index + 3, object) }
            onObjectRemoved: function(index, object) { audioMenu.removeItem(object) }
        }
        onAboutToShow: tabsRoot._fitMenuWidth(audioMenu, 480)
    }
    AndroidAudioMenu { id: androidAudioMenu }
    /// The audio input menu of Android pane `pane`, under `button`, the
    /// Audio Input button in its header (SplitPane), with the Mac's inputs
    /// read again; closed instead when it is open, or was closed by the
    /// press of this same click, as showAndroidMenu.
    function showAndroidAudioMenu(button, pane) {
        var screen = pane ? pane.android : null
        if (androidAudioMenu.visible) {
            androidAudioMenu.close()
            return
        }
        if (screen && androidAudioMenu._hiddenScreen === screen && Date.now() - androidAudioMenu._hiddenAt < 500) {
            androidAudioMenu._hiddenScreen = null
            return
        }
        androidAudioMenu.screen = screen
        androidAudioMenu._inputs = androidMicrophones.inputs()
        androidAudioMenu.popup(button, 0, button.height + 4)
    }

    // A browser pane's site button's, at the start of its address field: the
    // page's connection, then what can be done about the site.
    Menu {
        id: siteMenu
        property string address: ""
        readonly property bool secure: /^https:/i.test(address)
        MenuItem {
            enabled: false
            text: siteMenu.secure ? qsTr("Connection Is Secure") : qsTr("Connection Is Not Secure")
        }
        MenuSeparator { }
        BlockAdsMenuItem { }
        MenuItem {
            text: qsTr("Copy Address")
            enabled: siteMenu.address !== ""
            onTriggered: fileIO.setClipboardText(siteMenu.address)
        }
        MenuSeparator { }
        ClearBrowsingDataMenuItem { }
        MenuItem {
            text: qsTr("Web Settings…")
            onTriggered: {
                appRoot.settingsOwnerWindow = terminalWindow
                appRoot.settingsWindow.currentTab = appRoot.settingsWindow.webTab
                appRoot.settingsWindow.show()
                appRoot.settingsWindow.requestActivate()
                appRoot.settingsWindow.raise()
            }
        }
    }
    /// The site menu of the page at `address`, under `button`, the site
    /// button of its toolbar (SplitPane).
    function showSiteMenu(button, address) {
        siteMenu.address = address || ""
        siteMenu.popup(button, 0, button.height + 4)
    }

    // A browser pane's address field's, right clicked (SplitPane): what can
    // be done with the page's address. While the field is typed in and has
    // text chosen, Copy copies that text instead. Share and Open in the
    // browser macOS opens web addresses in take a web address alone.
    Menu {
        id: addressMenu
        // The pane whose field opened it, and, as they were then: the page's
        // address ("" for the bookmarks manager and the help, which have none
        // to give), the text chosen in the field, the point clicked in the
        // field, and the name of the browser macOS opens web addresses in.
        property Item pane: null
        property Item field: null
        property point at: Qt.point(0, 0)
        property string address: ""
        property string selection: ""
        property string browserName: ""
        // The field being typed in when the menu opened over it, which goes
        // on once the menu has closed (SplitPane's addressInput _menuUp).
        property Item pausedField: null
        readonly property bool web: /^https?:\/\//i.test(address)
        onClosed: {
            var paused = pausedField
            pausedField = null
            if (paused) paused.menuClosed()
        }
        MenuItem {
            text: addressMenu.selection !== "" ? qsTr("Copy") : qsTr("Copy Address")
            enabled: addressMenu.selection !== "" || addressMenu.address !== ""
            onTriggered: fileIO.setClipboardText(addressMenu.selection !== "" ? addressMenu.selection
                                                                              : addressMenu.address)
        }
        // The share menu points where the field was clicked, once this menu
        // has closed (Qt.callLater).
        MenuItem {
            text: qsTr("Share…")
            enabled: addressMenu.web
            onTriggered: {
                var address = addressMenu.address, field = addressMenu.field, at = addressMenu.at
                Qt.callLater(function() { if (field) shareHelper.shareUrl(address, field, at.x, at.y) })
            }
        }
        MenuSeparator { }
        // Beside the pane, as Split with Browser opens one: the person's.
        MenuItem {
            text: qsTr("Open in New Pane")
            enabled: addressMenu.address !== ""
            onTriggered: {
                var address = addressMenu.address, pane = addressMenu.pane
                Qt.callLater(function() { if (pane) pane.openAddressInNewPane(address) })
            }
        }
        MenuItem {
            text: addressMenu.browserName !== "" ? qsTr("Open in %1").arg(addressMenu.browserName)
                                                 : qsTr("Open in Default Browser")
            enabled: addressMenu.web
            onTriggered: Qt.openUrlExternally(addressMenu.address)
        }
        MenuSeparator { }
        // The Pane menu's, which act on the current tab's focused pane: the
        // right click that opens this menu focuses the field's pane first.
        // Reset Frame only while the pane has a frame Size or Radius of its
        // own; Move to only in a split tab.
        MenuItem {
            action: resetFrameAction
            visible: resetFrameAction.enabled
            height: visible ? implicitHeight : 0
        }
        MenuItem {
            action: movePaneAction
            visible: movePaneAction.enabled
            height: visible ? implicitHeight : 0
        }
        MenuItem { action: expandPaneWideAction }
        MenuItem { action: expandPaneTallAction }
        MenuItem { action: expandPaneWholeAction }
        MenuItem { action: expandPaneLeftAction }
        MenuItem { action: expandPaneRightAction }
        MenuItem { action: expandPaneUpAction }
        MenuItem { action: expandPaneDownAction }
    }
    /// The address menu of browser pane `pane`, at the point (x, y) of its
    /// address field `field`, where it was right clicked (SplitPane).
    /// The menu can open again before it has closed, over the same field or
    /// another one; it is closed once (Popup's exit is cut short), so a
    /// field waiting for it to close is let go of here.
    function showAddressMenu(pane, field, x, y) {
        var page = pane ? pane.browser : null
        var paused = addressMenu.pausedField
        // Typed in: it has the keyboard, or it is waiting for the menu still.
        var typing = field.activeFocus || (paused === field && field._menuUp)
        if (paused && paused !== field) paused.menuClosed()
        addressMenu.pausedField = typing ? field : null
        field._menuUp = typing
        addressMenu.pane = pane
        addressMenu.field = field
        addressMenu.at = Qt.point(x, y)
        addressMenu.address = page && !page._isManager() && !Utils.isHelpUrl(page.address) ? page.address : ""
        addressMenu.selection = typing ? field.selectedText : ""
        addressMenu.browserName = shareHelper.defaultBrowserName()
        addressMenu.popup(field, x, y)
    }

    // A browser pane's History button's (SplitPane): the pages opened last,
    // in any browser pane, newest first (BrowsingStore.history). One chosen
    // opens in the pane.
    Menu {
        id: historyMenu
        // The pane whose button opened it.
        property Item pane: null
        MenuItem {
            text: qsTr("No History")
            enabled: false
            visible: browsingStore.history.length === 0
            height: visible ? implicitHeight : 0
        }
        Repeater {
            model: browsingStore.history
            PageMenuItem {
                required property var modelData
                pane: historyMenu.pane
                pageUrl: modelData.url
                pageTitle: modelData.title
            }
        }
    }
    /// The history menu of browser pane `pane`, under `button`, its History
    /// button (SplitPane).
    function showHistoryMenu(button, pane) {
        historyMenu.pane = pane
        _fitMenuWidth(historyMenu, pane ? pane.width : historyMenu.implicitWidth)
        historyMenu.popup(button, 0, button.height + 4)
    }

    // A browser pane's Bookmarks button's (SplitPane): Add Bookmark, a
    // submenu of the folders to add the page to (disabled for a page that is
    // no web page, which cannot be bookmarked), or Remove Bookmark and Rename
    // Bookmark… when the page is one; Manage…; then the bookmarks
    // (BrowsingStore), folders as
    // submenus. One chosen opens in the pane. Made again each time it opens
    // (showBookmarksMenu), from the page and the bookmarks as they are then.
    Menu {
        id: bookmarksMenu
        // The pane whose button opened it, and the address its page had then.
        property Item pane: null
        property string address: ""
    }
    // A page in the History or Bookmarks menu: its title, else its address;
    // it opens in `pane`.
    component PageMenuItem: MenuItem {
        id: pageItem
        property Item pane: null
        property string pageUrl
        property string pageTitle
        // A bookmark's id, in the Bookmarks menu: a right click then offers
        // to rename or remove it (bookmarkItemMenu).
        property string bookmarkId: ""
        text: tabsRoot._menuText(pageTitle || pageUrl)
        onTriggered: if (pane) pane.openBrowserAddress(pageUrl)
        // Right button alone: a left click still reaches the item.
        MouseArea {
            anchors.fill: parent
            enabled: pageItem.bookmarkId !== ""
            acceptedButtons: Qt.RightButton
            onClicked: tabsRoot._showBookmarkItemMenu(pageItem.bookmarkId, pageItem.pageTitle || pageItem.pageUrl)
        }
    }

    // A bookmark's in the Bookmarks menu, right clicked: rename or remove it.
    // The Bookmarks menu closes with it, as what it shows changes.
    Menu {
        id: bookmarkItemMenu
        property string bookmarkId: ""
        property string bookmarkTitle: ""
        onClosed: bookmarksMenu.close()
        MenuItem {
            text: qsTr("Rename…")
            // Asks once the click that closes the menu is done.
            onTriggered: {
                var id = bookmarkItemMenu.bookmarkId, title = bookmarkItemMenu.bookmarkTitle
                Qt.callLater(function() { tabsRoot._renameBookmarkItem(id, title) })
            }
        }
        MenuItem {
            text: qsTr("Remove")
            onTriggered: browsingStore.deleteBookmark(bookmarkItemMenu.bookmarkId)
        }
    }
    function _showBookmarkItemMenu(id, title) {
        bookmarkItemMenu.bookmarkId = id
        bookmarkItemMenu.bookmarkTitle = title
        bookmarkItemMenu.popup()
    }
    // What the Bookmarks menu is made of.
    Component { id: menuItemComponent; MenuItem { } }
    Component { id: pageMenuItemComponent; PageMenuItem { } }
    Component { id: submenuComponent; Menu { } }
    Component { id: menuSeparatorComponent; MenuSeparator { } }

    /// The bookmarks menu of browser pane `pane`, under `button`, its
    /// Bookmarks button (SplitPane).
    function showBookmarksMenu(button, pane) {
        var page = pane ? pane.browser : null
        if (!page) return
        bookmarksMenu.close()
        _clearMenu(bookmarksMenu)
        bookmarksMenu.pane = pane
        bookmarksMenu.address = page.address
        if (!browsingStore.canBookmark(page.address)) {
            _addMenuItem(bookmarksMenu, qsTr("Add Bookmark"), null)
        } else if (browsingStore.isBookmarked(page.address)) {
            _addMenuItem(bookmarksMenu, qsTr("Remove Bookmark"), function() {
                browsingStore.removeBookmark(bookmarksMenu.address)
            })
            // Asks once the click that closes the menu is done.
            _addMenuItem(bookmarksMenu, qsTr("Rename Bookmark…"), function() {
                Qt.callLater(tabsRoot._renameBookmark)
            })
        } else {
            // The root first, then every folder, each under the one holding
            // it and set in by its depth.
            var add = _addSubmenu(bookmarksMenu, qsTr("Add Bookmark"))
            _addFolderItem(add, browsingStore.rootName, browsingStore.rootId)
            var folders = browsingStore.folders()
            for (var i = 0; i < folders.length; i++)
                _addFolderItem(add, "\u2003".repeat(folders[i].depth - 1) + _menuText(folders[i].name), folders[i].id)
            _addSeparator(add)
            // Asks once the click that closes the menu is done.
            _addMenuItem(add, qsTr("New Folder…"), function() { Qt.callLater(tabsRoot._bookmarkInNewFolder) })
        }
        _addMenuItem(bookmarksMenu, qsTr("Manage…"), function() {
            var p = bookmarksMenu.pane
            if (p && p.browser) p.openBookmarksManager(p.browser)
        })
        var tree = browsingStore.bookmarkTree()
        if (tree.children.length > 0) {
            _addSeparator(bookmarksMenu)
            _addBookmarkNodes(bookmarksMenu, tree.children)
        }
        _fitMenuWidth(bookmarksMenu, pane.width)
        bookmarksMenu.popup(button, 0, button.height + 4)
    }

    /// Rename Bookmark… of the Bookmarks menu: asks for the bookmark's new
    /// title, starting from the one it has, with the pages frozen while it
    /// asks. Cancel leaves it.
    function _renameBookmark() {
        var url = bookmarksMenu.address
        var title = browsingStore.bookmarkTitle(url)
        if (title === null) return
        var name = _askName(qsTr("Rename Bookmark"), qsTr("Enter a name for the bookmark:"), title || url)
        if (name !== "") browsingStore.renameBookmark(url, name)
    }

    /// Rename… of a bookmark right clicked in the Bookmarks menu: the one
    /// with id `id`, shown as `title`, as _renameBookmark.
    function _renameBookmarkItem(id, title) {
        var url = browsingStore.bookmarkUrl(id)
        if (url === "") return
        var name = _askName(qsTr("Rename Bookmark"), qsTr("Enter a name for the bookmark:"), title || url)
        if (name !== "") browsingStore.editBookmark(id, name, url)
    }

    // A name asked for in a dialog titled `title`, saying `label`, starting
    // from `current`, with the pages frozen while it asks; "" for Cancel or
    // a blank name.
    function _askName(title, label, current) {
        var name = ""
        _askingForPage = true
        try {
            name = nativeAlert.prompt(title, label, current, true)
        } finally {
            _askingForPage = false
        }
        return name.trim() === "" ? "" : name
    }

    // `menu` and its submenus as wide as their widest item, so that a page's
    // title or address shows whole, but no wider than `maxWidth` (the pane),
    // where an item's text is cut off; never narrower than the style's menu.
    function _fitMenuWidth(menu, maxWidth) {
        var widest = 0
        for (var i = 0; i < menu.count; i++) {
            var item = menu.itemAt(i)
            if (!item) continue
            widest = Math.max(widest, item.implicitWidth)
            if (item.subMenu) _fitMenuWidth(item.subMenu, maxWidth)
        }
        var fit = Math.max(menu.implicitBackgroundWidth + menu.leftInset + menu.rightInset,
                           widest + menu.leftPadding + menu.rightPadding)
        menu.width = Math.max(1, Math.min(fit, maxWidth))
    }

    // The page the Bookmarks menu was opened for, as a bookmark of it is made:
    // the address it had then, and its title while it still shows that
    // address and has loaded it. A page starting to load another address
    // still has the old one's title: none is better.
    function _bookmarkedPage() {
        var pane = bookmarksMenu.pane
        var page = pane ? pane.browser : null
        var title = page && page.address === bookmarksMenu.address && !page.loading ? page.title : ""
        return { url: bookmarksMenu.address, title: title }
    }

    /// Bookmark the page the Bookmarks menu was opened for in folder
    /// `folderId`.
    function _bookmarkPage(folderId) {
        var p = _bookmarkedPage()
        if (p.url !== "") browsingStore.addBookmark(p.url, p.title, folderId)
    }

    /// New Folder… of Add Bookmark: asks for the folder's name, with the
    /// pages frozen while it asks, then makes the folder in the root and
    /// bookmarks the page there. Cancel does neither.
    function _bookmarkInNewFolder() {
        var p = _bookmarkedPage()
        if (p.url === "") return
        var name = _askName(qsTr("New Folder"), qsTr("Enter a name for the folder:"), "")
        if (name === "") return
        var id = browsingStore.addFolder(name, browsingStore.rootId)
        if (id !== "") browsingStore.addBookmark(p.url, p.title, id)
    }

    // The bookmarks `nodes` (BrowsingStore.bookmarkTree) into `menu`: a
    // folder as a submenu, an empty one saying so, a bookmark as an item.
    function _addBookmarkNodes(menu, nodes) {
        for (var i = 0; i < nodes.length; i++) {
            var n = nodes[i]
            if (n.type === "folder") {
                var sub = _addSubmenu(menu, _menuText(n.name))
                if (n.children.length > 0) _addBookmarkNodes(sub, n.children)
                else _addMenuItem(sub, qsTr("Empty"), null)
            } else {
                menu.addItem(pageMenuItemComponent.createObject(menu.contentItem, {
                    pane: bookmarksMenu.pane, pageUrl: n.url, pageTitle: n.title, bookmarkId: n.id }))
            }
        }
    }

    // An Add Bookmark item, `text`, bookmarking the page in folder `folderId`.
    function _addFolderItem(menu, text, folderId) {
        _addMenuItem(menu, text, function() { tabsRoot._bookmarkPage(folderId) })
    }

    // An item `text` at the end of `menu`, doing `action` when chosen;
    // disabled without one.
    function _addMenuItem(menu, text, action) {
        var item = menuItemComponent.createObject(menu.contentItem, { text: text, enabled: !!action })
        if (action) item.triggered.connect(action)
        menu.addItem(item)
    }

    // A submenu titled `title` at the end of `menu`, returned to be filled.
    function _addSubmenu(menu, title) {
        var sub = submenuComponent.createObject(menu, { title: title })
        menu.addMenu(sub)
        return sub
    }

    function _addSeparator(menu) {
        menu.addItem(menuSeparatorComponent.createObject(menu.contentItem))
    }

    // Empty `menu`: its items, and its submenus with all they hold, go.
    function _clearMenu(menu) {
        while (menu.count > 0) {
            var item = menu.itemAt(0)
            if (item.subMenu) menu.removeMenu(item.subMenu)
            else menu.removeItem(item)
        }
    }

    /// SF Symbol `symbol` as a menu item's icon, as the header's buttons
    /// draw it: in the menu's grey, white while the item is `highlighted`,
    /// as simulatorMenu's X is, and faint while it is not `enabled`, as a
    /// button that can do nothing is (Utils.disabledOpacity): the menu
    /// greys an item's text, not its icon.
    function _menuIcon(symbol, enabled, highlighted) {
        // The grey `dark` picks (SFSymbolProvider), with an alpha.
        var faint = ("0" + Math.round(Utils.disabledOpacity * 255).toString(16)).slice(-2)
                    + (isDark ? "bfbfbf" : "595959")
        return "image://sfsymbol/" + symbol + "?size=14&mono=1"
               + (!enabled ? "&color=" + faint
                  : highlighted ? "&color=ffffff" : "&dark=" + (isDark ? "1" : "0"))
    }

    /// `s` as a browser menu item shows it: on one line, at most 300
    /// characters, the rest cut off with "…" (the menu, no wider than its
    /// pane, cuts it off sooner, _fitMenuWidth), and a "&" doubled, as a
    /// lone one marks the item's shortcut letter and is not drawn.
    function _menuText(s) {
        s = String(s || "").replace(/\s+/g, " ").trim()
        if (s.length > 300) s = s.substring(0, 299) + "…"
        return s.replace(/&/g, "&&")
    }

    // Of the handed-over marker, on a pane's header, a tab and the sidebar's
    // cards (openHandoverMenu).
    Menu {
        id: handoverMenu
        objectName: "handoverMenu"
        property var panes: []
        // A page is drawn over the whole window: frozen while the menu is open
        // (browsersFrozen), or it would hide it.
        onVisibleChanged: tabsRoot.paneMenuShown(handoverMenu, visible)
        MenuItem {
            text: handoverMenu.panes.length > 1 ? qsTr("Take Back %1 Panes from AI").arg(handoverMenu.panes.length)
                                                : qsTr("Take Back from AI")
            onTriggered: tabsRoot.takeBackFromAI(handoverMenu.panes)
        }
    }

    // A child of the window's tabs rather than of the strip: the sidebar opens
    // it too, while the strip is hidden.
    Menu {
        id: tabContextMenu
        property int tabIndex: -1
        property bool hasCustomTitle: false
        property var handedOver: []
        property bool splitTab: false
        MenuItem {
            text: qsTr("Close Tab")
            onTriggered: tabsRoot.closeTab(tabContextMenu.tabIndex)
        }
        MenuItem {
            text: qsTr("Move Tab to New Window")
            enabled: tabsModel.count > 1
            onTriggered: tabsRoot.moveTabToNewWindow(tabContextMenu.tabIndex)
        }
        MenuSeparator { }
        MenuItem {
            text: qsTr("Rename Tab…")
            onTriggered: tabsRoot.openRenameDialog(tabContextMenu.tabIndex)
        }
        MenuItem {
            text: qsTr("Reset Tab Name")
            visible: tabContextMenu.hasCustomTitle
            height: visible ? implicitHeight : 0
            onTriggered: tabsRoot.resetCustomTitle(tabContextMenu.tabIndex)
        }
        MenuSeparator { }
        MenuItem {
            text: qsTr("Tab Note…")
            onTriggered: tabsRoot.openNoteDialog(tabContextMenu.tabIndex, false)
        }
        MenuItem {
            text: qsTr("Dim Unfocused Panes…")
            enabled: tabContextMenu.splitTab
            onTriggered: tabsRoot.openPaneDimPopup(tabContextMenu.tabIndex)
        }
        MenuItem {
            text: qsTr("Take Back from AI")
            visible: tabContextMenu.handedOver.length > 0
            height: visible ? implicitHeight : 0
            onTriggered: tabsRoot.takeBackFromAI(tabContextMenu.handedOver)
        }
        MenuSeparator { }
        MenuItem {
            text: qsTr("Rename Window…")
            onTriggered: tabsRoot.openRenameWindowDialog()
        }
        MenuItem {
            text: qsTr("Reset Window Name")
            visible: tabsRoot.customWindowTitle !== ""
            height: visible ? implicitHeight : 0
            onTriggered: tabsRoot.resetWindowTitle()
        }
        MenuItem {
            text: qsTr("Window Note…")
            onTriggered: tabsRoot.openNoteDialog(tabContextMenu.tabIndex, true)
        }
        MenuSeparator { }
    }

    // The tabs beside the sidebar: laid out right of it once it is
    // (SidebarSlide.laidOut), moved beside it while it slides, not laid out
    // again. The strip with them in full screen only.
    readonly property real _besideSidebarMargin: sidebarSlide.laidOut ? sidebarLoader.width : 0
    readonly property real _besideSidebarShift: sidebarSlide.laidOut ? 0 : sidebarVisibleWidth
    // The strip going up or coming down with the sidebar: moved, not laid
    // out again.
    readonly property real _stripSlideShift: sidebarSlide.laidOut || !_stripGoesForSidebar ? 0
        : -Math.round(tabRow.Layout.preferredHeight * sidebarSlide.reveal)

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        transform: Translate { y: tabsRoot._stripSlideShift }

        // Tab bar area (macOS Terminal style).
        // Structure: tabRow > rowLayout > [tabContainer > TabBar, addTabButton]
        // The tabContainer is a pill-shaped rounded Rectangle; clip: true
        // gives the tab strip rounded ends. Ghost tab is a sibling of
        // rowLayout so it floats above everything (z: 100).
        Rectangle {
            id: tabRow
            color: palette.window
            Layout.fillWidth: true
            Layout.leftMargin: tabsRoot._sidebarHasBar ? tabsRoot._besideSidebarMargin : 0
            transform: Translate { x: tabsRoot._sidebarHasBar ? tabsRoot._besideSidebarShift : 0 }
            Layout.preferredHeight: rowLayout.implicitHeight + 6
            visible: tabsModel.count > 1 && !(tabsRoot._stripGoesForSidebar && sidebarSlide.laidOut)

            RowLayout {
                id: rowLayout
                anchors.fill: parent
                anchors.topMargin: 3
                anchors.bottomMargin: 3
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 6

                Rectangle {
                    id: tabContainer
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    implicitHeight: tabBar.implicitHeight
                    radius: height / 2
                    color: tabsRoot._tabContainerColor
                    clip: true

                    TabBar {
                        id: tabBar
                        anchors.fill: parent
                        focusPolicy: Qt.NoFocus
                        clip: true
                        spacing: 0
                        background: Item {}

                        onCurrentIndexChanged: {
                            // Hang-watchdog correlation marker (see hangwatchdog.h):
                            // brackets the switch so a captured freeze shows whether a
                            // tab switch preceded it AND how long THIS handler took
                            // (a small delta => the stall is below QML, in present).
                            if (typeof hangProbe !== 'undefined')
                                hangProbe.note("tabSwitch->" + currentIndex)
                            if (!tabsRoot._initialized) return
                            // Skip profile save/load during drag reorder —
                            // tabsModel.move() triggers intermediate index changes.
                            if (tabsRoot._dragActive) return

                            // Save outgoing tab's profile
                            if (tabsRoot._previousIndex >= 0
                                && tabsRoot._previousIndex < tabsModel.count
                                && tabsRoot._previousIndex !== currentIndex) {
                                tabsRoot.saveCurrentTabProfile(tabsRoot._previousIndex)
                            }

                            // Load incoming tab's profile
                            if (currentIndex >= 0 && currentIndex < tabsModel.count) {
                                tabsRoot.loadTabProfile(currentIndex)
                            }

                            // Clear the badge on the newly selected tab -- but ONLY
                            // when the user actually selected it. After a close or a
                            // detach the index moves on its own, and treating that as
                            // "read" erases an unread badge on a tab nobody opened.
                            if (!tabsRoot._structuralSelection) {
                                var root = tabRepeater.itemAt(currentIndex)
                                if (root) {
                                    var leaf = root.focusedLeaf()
                                    if (leaf) leaf.markSeen()
                                }
                            }

                            tabsRoot._previousIndex = currentIndex
                            tabsRoot._offerAiSessionChanges()
                            if (!tabsRoot._structuralSelection && !terminalWindow._restoreMode)
                                tabsRoot.tabSelected(currentIndex)
                            if (typeof hangProbe !== 'undefined')
                                hangProbe.note("tabSwitchDone->" + currentIndex)
                        }

                    Repeater {
                        id: tabButtonRepeater
                        model: tabsModel
                        TabButton {
                            id: tabButton
                            // This tab's panes handed over to an AI tool.
                            readonly property var handedOver:
                                tabsRoot.handedOverPanes(index, sessionManager.handovers, tabRepeater.count)
                            // Source tab is invisible during drag; neighbors see it shift away
                            opacity: (tabsRoot._dragActive && tabsRoot._dragSourceIndex === index) ? 0.0 : 1.0
                            Behavior on opacity {
                                enabled: tabsRoot._dragAnimating
                                NumberAnimation { duration: 150 }
                            }
                            // Shift neighbors to open a gap at the drop slot.
                            // Dragging left: tabs in [slot, source) shift RIGHT to make room.
                            // Dragging right: tabs in (source, slot) shift LEFT to fill the gap.
                            // Then, a tab moved by other than this drag
                            // (tabsRoot.onTabMoved): from where it was into
                            // its new place (_slide).
                            transform: [
                                Translate {
                                    x: {
                                        if (!tabsRoot._dragActive) return 0
                                        var src = tabsRoot._dragSourceIndex
                                        var slot = tabsRoot._dragSlot
                                        if (index === src) return 0
                                        if (slot < src && index >= slot && index < src)
                                            return tabsRoot._dragTabWidth
                                        if (slot > src + 1 && index > src && index < slot)
                                            return -tabsRoot._dragTabWidth
                                        return 0
                                    }
                                    Behavior on x {
                                        enabled: tabsRoot._dragAnimating
                                        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                                    }
                                },
                                Translate { x: tabButton._slide }
                            ]
                            TabCarry.Mark {
                                index: tabButton.TabBar.index
                                count: tabsModel.count
                                dark: tabsRoot.isDark
                                width: 3
                                height: parent.height - 8
                                y: 4
                                // Clear of the strip's rounded ends.
                                x: after ? parent.width - 8 : index === 0 ? 5 : -1.5
                            }
                            property real _slide: 0
                            // The moved tab's over the others while it eases
                            // in. A ListView's items are at 1.
                            property bool _slideOver: false
                            z: _slideOver && _slide !== 0 ? 2 : 1
                            NumberAnimation {
                                id: slideAnimation
                                target: tabButton
                                property: "_slide"
                                to: 0
                                duration: Utils.sidebarMotionDuration
                                easing.type: Easing.OutCubic
                            }
                            function _slideFrom(offset, over) {
                                slideAnimation.stop()
                                _slideOver = over
                                _slide = offset
                                if (offset !== 0) slideAnimation.start()
                            }
                            topPadding: 4
                            bottomPadding: 4
                            leftPadding: 4
                            rightPadding: 12
                            background: Item {
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.topMargin: 3
                                    anchors.bottomMargin: 3
                                    anchors.leftMargin: 2
                                    anchors.rightMargin: 2
                                    radius: height / 2
                                    color: tabButton.checked ? tabsRoot._tabActiveColor
                                         : tabDragArea.containsMouse && !tabsRoot._dragActive
                                           ? tabsRoot._tabHoverColor : "transparent"
                                }
                            }
                            contentItem: RowLayout {
                                spacing: 4

                                ToolButton {
                                    id: closeBtn
                                    focusPolicy: Qt.NoFocus
                                    implicitWidth: 20
                                    implicitHeight: 20
                                    padding: 0
                                    hoverEnabled: true
                                    Layout.alignment: Qt.AlignVCenter
                                    background: Rectangle {
                                        radius: width / 2
                                        color: tabDragArea._hoveringClose
                                            ? Qt.rgba(tabsRoot._tabTextColor.r, tabsRoot._tabTextColor.g, tabsRoot._tabTextColor.b, 0.15)
                                            : "transparent"
                                    }
                                    contentItem: Text {
                                        text: "\u00d7"
                                        color: tabDragArea._hoveringClose ? tabsRoot._tabTextColor : tabsRoot._tabCloseColor
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                }

                                Text {
                                    id: tabTitleLabel
                                    textFormat: Text.PlainText
                                    text: tabsRoot.displayTitle(model.customTitle, model.title, model.currentDir, model.foregroundProcess, model.foregroundProcessLabel)
                                    elide: Text.ElideRight
                                    horizontalAlignment: Text.AlignHCenter
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    color: tabsRoot._tabTextColor
                                }

                                // Remote control indicator (SF Symbol binoculars)
                                Image {
                                    visible: model.remoteControlled
                                    source: visible ? "image://sfsymbol/binoculars.fill?size=14&mono=1&dark=" + (tabsRoot.isDark ? "1" : "0") : ""
                                    sourceSize: Qt.size(28, 28)
                                    Layout.preferredWidth: 14
                                    Layout.preferredHeight: 14
                                    fillMode: Image.PreserveAspectFit
                                    Layout.alignment: Qt.AlignVCenter
                                    opacity: 0.7
                                }

                                // Handed over to an AI tool (SF Symbol sparkles):
                                // the person let an AI in another tab use this
                                // one. Its tooltip names that tab.
                                Image {
                                    id: handoverGlyph
                                    visible: tabButton.handedOver.length > 0
                                    source: visible ? "image://sfsymbol/sparkles?size=14&mono=1&dark=" + (tabsRoot.isDark ? "1" : "0") : ""
                                    sourceSize: Qt.size(28, 28)
                                    Layout.preferredWidth: 14
                                    Layout.preferredHeight: 14
                                    fillMode: Image.PreserveAspectFit
                                    Layout.alignment: Qt.AlignVCenter
                                    opacity: 0.7
                                }

                                // Note button (SF Symbol note.text), on every
                                // tab, with a note or without: the quickest way
                                // to open the tab's note, or to start one, as
                                // Tab Note… does. Drawn as the other glyphs are,
                                // the same whether or not there is a note.
                                Image {
                                    id: noteGlyph
                                    // A different glyph while text is waiting to
                                    // be saved, so an unsaved draft is visible
                                    // without opening anything.
                                    source: "image://sfsymbol/"
                                            + (model.noteUnsaved ? "note.text.badge.plus" : "note.text")
                                            + "?size=14&mono=1&dark=" + (tabsRoot.isDark ? "1" : "0")
                                    sourceSize: Qt.size(28, 28)
                                    Layout.preferredWidth: 14
                                    Layout.preferredHeight: 14
                                    fillMode: Image.PreserveAspectFit
                                    Layout.alignment: Qt.AlignVCenter
                                    // Brightens when the pointer is over it. The
                                    // CLICK is handled by tabDragArea below, not
                                    // here: that MouseArea fills the whole tab and
                                    // is stacked above this one, so a nested
                                    // handler would never see the press.
                                    opacity: tabDragArea.overNoteGlyph ? 1.0 : 0.7
                                }

                                // Bell badge indicator (right side, SF Symbol)
                                Image {
                                    visible: model.badgeCount > 0
                                    source: visible ? "image://sfsymbol/bell.badge.fill?size=14&dark=" + (tabsRoot.isDark ? "1" : "0") : ""
                                    sourceSize: Qt.size(28, 28)
                                    Layout.preferredWidth: 14
                                    Layout.preferredHeight: 14
                                    fillMode: Image.PreserveAspectFit
                                    Layout.alignment: Qt.AlignVCenter
                                }
                            }

                            // Separator between inactive tabs
                            Rectangle {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 1
                                height: parent.height * 0.5
                                color: tabsRoot._tabSeparatorColor
                                visible: !tabButton.checked
                                         && index < tabsModel.count - 1
                                         && (index + 1) !== tabBar.currentIndex
                                         && !tabsRoot._dragActive
                            }

                            // Unified mouse handler: left-drag reorders tabs,
                            // left-click switches or closes, right-click opens context menu.
                            MouseArea {
                                id: tabDragArea
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                hoverEnabled: true

                                /// True while the pointer is over the note glyph,
                                /// which every tab has, noted or not: a click on
                                /// it opens the tab's note (onClicked).
                                ///
                                /// Hit-tested here rather than with a MouseArea on
                                /// the glyph itself: this one fills the tab and is
                                /// declared after the contentItem, so it is stacked
                                /// on top and swallows every press before a nested
                                /// handler could see it.
                                readonly property bool overNoteGlyph: {
                                    if (!noteGlyph.visible || !containsMouse) return false
                                    var p = noteGlyph.mapFromItem(tabDragArea, mouseX, mouseY)
                                    // A little slack: 14px is a small target.
                                    return p.x >= -3 && p.y >= -3
                                        && p.x <= noteGlyph.width + 3
                                        && p.y <= noteGlyph.height + 3
                                }

                                /// True while the pointer is over the handed-over
                                /// marker, hit-tested here for the same reason.
                                readonly property bool overHandoverGlyph: {
                                    if (!handoverGlyph.visible || !containsMouse) return false
                                    var p = handoverGlyph.mapFromItem(tabDragArea, mouseX, mouseY)
                                    return p.x >= -3 && p.y >= -3
                                        && p.x <= handoverGlyph.width + 3
                                        && p.y <= handoverGlyph.height + 3
                                }

                                // The handed-over marker's tooltip. The owner's
                                // title is a tab's own text, drawn as plain text.
                                StyledToolTip {
                                    visible: tabDragArea.overHandoverGlyph && !tabsRoot._dragActive
                                    delay: 500
                                    textFormat: Text.PlainText
                                    text: tabsRoot.handoverTooltip(tabButton.handedOver)
                                }

                                // Full tab title tooltip on hover
                                StyledToolTip {
                                    visible: tabDragArea.containsMouse && !tabDragArea.overHandoverGlyph
                                             && !tabsRoot._dragActive
                                    delay: 2000
                                    textFormat: Text.PlainText
                                    text: tabTitleLabel.text
                                }
                                cursorShape: tabsRoot._dragActive && tabsRoot._dragSourceIndex === index
                                             ? Qt.ClosedHandCursor
                                             : (overNoteGlyph || overHandoverGlyph ? Qt.PointingHandCursor
                                                                                   : Qt.ArrowCursor)

                                property point _pressPos: Qt.point(0, 0)
                                property bool _dragging: false
                                // This press became a drag, even one called off.
                                // Let go inside the tab, the MouseArea still sends
                                // clicked after released, and that must not act on
                                // what is under the pointer (the note glyph).
                                property bool _dragged: false
                                property bool _hoveringClose: containsMouse && _isOverCloseBtn(mouseX, mouseY)

                                function _isOverCloseBtn(localX, localY) {
                                    var cp = closeBtn.mapFromItem(tabDragArea, localX, localY)
                                    return cp.x >= 0 && cp.x <= closeBtn.width
                                        && cp.y >= 0 && cp.y <= closeBtn.height
                                }

                                onPressed: function(mouse) {
                                    if (mouse.button === Qt.RightButton) return
                                    _pressPos = Qt.point(mouse.x, mouse.y)
                                    _dragging = false
                                    _dragged = false
                                }

                                onPositionChanged: function(mouse) {
                                    if (!(mouse.buttons & Qt.LeftButton)) return
                                    if (!_dragging) {
                                        var p = tabDragArea.mapToItem(null, mouse.x, mouse.y)
                                        if (Math.abs(mouse.x - _pressPos.x) > 10 || p.y < 0 || p.y >= terminalWindow.height) {
                                            if (_isOverCloseBtn(_pressPos.x, _pressPos.y))
                                                return
                                            _dragging = true
                                            _dragged = true
                                            tabsRoot._startDrag(index)
                                        }
                                    }
                                    if (_dragging) {
                                        var tbPos = tabDragArea.mapToItem(tabBar, mouse.x, 0)
                                        tabsRoot._updateDrag(tbPos.x, tabDragArea.mapToGlobal(mouse.x, mouse.y))
                                    }
                                }
                                onCanceled: tabsRoot._cancelDrag()

                                onReleased: function(mouse) {
                                    if (mouse.button === Qt.RightButton) return
                                    if (_dragging) {
                                        tabsRoot._endDrag()
                                        _dragging = false
                                    } else if (_isOverCloseBtn(mouse.x, mouse.y)) {
                                        tabsRoot.closeTab(index)
                                    } else {
                                        // Cross-fades, as from the sidebar;
                                        // the keyboard's switches are instant.
                                        tabsRoot.selectTabFaded(index)
                                    }
                                }

                                onClicked: function(mouse) {
                                    if (mouse.button === Qt.RightButton) {
                                        tabsRoot.popupTabContextMenu(index)
                                        return
                                    }
                                    if (_dragged) return
                                    if (overNoteGlyph) tabsRoot.openNoteDialog(index, false)
                                    else if (overHandoverGlyph) tabsRoot.openHandoverMenu(handoverGlyph, tabButton.handedOver)
                                }

                                // A double click on the tab's title renames it,
                                // as Rename Tab… does; not on its close button,
                                // note or handed-over glyph. After the handler,
                                // as the prompt waits in a loop of its own.
                                onDoubleClicked: function(mouse) {
                                    if (mouse.button !== Qt.LeftButton || _dragged
                                            || _isOverCloseBtn(mouse.x, mouse.y)
                                            || overNoteGlyph || overHandoverGlyph)
                                        return
                                    var tabIndex = index
                                    Qt.callLater(function() { tabsRoot.openRenameDialog(tabIndex) })
                                }
                            }
                        }
                    }
                    }
                }

                // Add-tab button. Shadow is faked with two stacked Rectangles:
                // a darker one offset 1px down behind the main circle. Only
                // where no other + shows: the title bar has one, and in full
                // screen the sidebar's bar while the sidebar is shown.
                ToolButton {
                    id: addTabButton
                    visible: tabsRoot._sidebarHasBar && !terminalWindow.sidebarShown
                    text: "+"
                    focusPolicy: Qt.NoFocus
                    implicitWidth: 24
                    implicitHeight: 24
                    padding: 0
                    Layout.alignment: Qt.AlignVCenter
                    onClicked: tabsRoot.addTab()
                    background: Item {
                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 1
                            radius: height / 2
                            color: tabsRoot._addBtnShadowColor
                        }
                        Rectangle {
                            anchors.fill: parent
                            anchors.bottomMargin: 1
                            radius: height / 2
                            color: addTabButton.hovered ? tabsRoot._addBtnHoverColor : tabsRoot._addBtnColor
                        }
                    }
                    contentItem: Text {
                        text: "+"
                        color: tabsRoot._addBtnTextColor
                        font.pixelSize: 18
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        topPadding: -1
                    }
                }
            }

            // Ghost tab (floating pill)
            Rectangle {
                visible: tabsRoot._dragActive && !tabsRoot._dragOut
                x: tabsRoot._dragGhostX
                y: 3
                width: tabsRoot._dragTabWidth
                height: parent.height - 6
                color: tabsRoot._tabActiveColor
                border.color: tabsRoot.isDark ? "#505350" : "#CCCCCC"
                border.width: 1
                radius: height / 2
                opacity: 0.85
                z: 100

                Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: tabsRoot._dragTabTitle
                    elide: Text.ElideRight
                    width: parent.width - 16
                    horizontalAlignment: Text.AlignHCenter
                    color: tabsRoot._tabTextColor
                }
            }
        }

        // The Dashboard, over the tabs' place while it is open (dashboardShown)
        // and as it fades in and out. Made the first time it opens and kept
        // after, hidden, as the person left it.
        // Laid out over the tabs with no height, it covers all of their place
        // from there. With the tabs not drawn, the column has nothing else to
        // fill it, which would leave its top anywhere: it fills their place.
        Item {
            id: dashboardHolder
            Layout.fillWidth: true
            Layout.fillHeight: !stack.visible
            Layout.leftMargin: tabsRoot._besideSidebarMargin
            transform: Translate { x: tabsRoot._besideSidebarShift }
            // Over them too in the scene: its page's picture while frozen.
            z: 1
            Loader {
                id: dashboardLoader
                width: parent.width
                height: tabsRoot.height - dashboardHolder.y
                visible: tabsRoot.dashboardShown || tabsRoot._dashboardIn > 0
                active: false
                sourceComponent: Dashboard {
                    tabs: tabsRoot
                    frozen: tabsRoot.browsersFrozen
                    nativeOpacity: tabsRoot._dashboardIn
                }
            }
        }

        StackLayout {
            id: stack
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: tabsRoot._besideSidebarMargin
            transform: Translate { x: tabsRoot._besideSidebarShift }
            currentIndex: tabBar.currentIndex
            // Under the Dashboard, once it is all in: not drawn, and its pages
            // and devices not in sight, as a tab behind another's are not. Its
            // size stays.
            visible: !tabsRoot.dashboardShown || tabsRoot._dashboardIn < 1

            Repeater {
                id: tabHosts
                model: tabsModel
                onItemAdded: function(index, item) { tabRepeater.itemAdded(index, item.pane) }
                onItemRemoved: function(index, item) { tabRepeater.itemRemoved(index, item.pane) }
                // A tab's place in the window. Its root pane is in it, made by
                // the app, for it may go on to another window's (TabPane).
                Item {
                    id: tabHost
                    property Item pane: null
                    readonly property bool isCurrent: StackLayout.isCurrentItem
                    // Not under the Dashboard.
                    readonly property bool uncovered: stack.visible
                    // The tab's note, for its panes' headers (SplitPane).
                    readonly property bool noted: model.hasNote
                    readonly property bool noteUnsaved: model.noteUnsaved
                    // StackLayout sizes only the current tab and leaves the
                    // others at 0x0, so a tab opened in the background had no
                    // terminal size until it was shown and its program ran at
                    // the PTY's 24x80. Every tab gets the stack's size (the
                    // layout's own sizing of the current one keeps these
                    // bindings), and a hidden tab sets its session's size from
                    // it, once the window is not being rebuilt.
                    width: stack.width
                    height: stack.height
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Component.onCompleted: {
                        if (tabsRoot._arriving) {
                            tabsRoot._arriving.pane.enterWindow(terminalWindow, tabsRoot, tabHost)
                            return
                        }
                        appRoot.tabPaneComponent.createObject(tabHost, {
                            terminalWindow: terminalWindow, terminalTabs: tabsRoot, tabHost: tabHost,
                            initialWorkDir: model.initialWorkDir || "",
                            initialCommand: model.initialCommand || "",
                            openedInBackground: model.openedInBackground || false
                        })
                    }
                    Connections {
                        target: tabHost.pane
                        function onFocusedTitleChanged(title) {
                            tabsModel.setProperty(index, "title", normalizeTitle(title))
                        }
                        function onFocusedCurrentDirChanged(dir) {
                            tabsModel.setProperty(index, "currentDir", dir || "")
                        }
                        function onFocusedForegroundProcessChanged(name, label) {
                            tabsModel.setProperty(index, "foregroundProcess", name)
                            tabsModel.setProperty(index, "foregroundProcessLabel", label)
                        }
                        function onFocusedTerminalSizeChanged(terminalSize) {
                            if (index == 0)
                                tabsRoot.terminalSize = terminalSize
                        }
                        function onTabCloseRequested() { tabsRoot.closeTab(index) }
                        // A pane was split off, closed or detached, or panes were
                        // swapped or a split turned: every pane of the tab may now
                        // have another index, count or place.
                        function onPaneLayoutChanged(sendNow) {
                            tabsRoot.broadcastAllTabMetadata()
                            if (sendNow)
                                tabsRoot.sendTabPaneMetas(index)
                            // The change put the expanded pane back in its place
                            // (SplitPane): the expand lock expands its pane again.
                            if (tabsRoot.expandLocked) Qt.callLater(tabsRoot._applyExpandLock)
                        }
                        function onBadgeCountChanged() {
                            var count = tabHost.pane.totalBadgeCount()
                            tabsModel.setProperty(index, "badgeCount", count)
                            tabsRoot._updateTotalBadge()
                        }
                        function onRemoteControlChanged() {
                            tabsModel.setProperty(index, "remoteControlled", tabHost.pane.hasRemoteControlled())
                        }
                        function onNoteStateChanged() {
                            tabsRoot._refreshNoteBadgeAt(index)
                            tabsRoot._sweepOrphanedDrafts()
                            tabsRoot._noteWaitsMayGo()
                        }
                        function onNoteRejected(requestId, status, windowScope, currentText, sessionId) {
                            tabsRoot._onNoteRejected(requestId, status, windowScope ? "w" : "s", currentText, sessionId)
                        }
                        function onNoteAccepted(requestId, windowScope, sessionId) {
                            tabsRoot._onNoteAccepted(requestId, windowScope ? "w" : "s", sessionId)
                        }
                        function onNoteWritesAbandoned(requestIds) {
                            tabsRoot._onNoteWritesAbandoned(requestIds, false)
                        }
                        function onAutoAnswerPolicyPushed(enabled) {
                            // Receive path: a remote client toggled auto-answer for a
                            // pane in this tab. KSession already applied it to the local
                            // detector and the pane's autoAnswerEffective +
                            // autoAnswerExplicit were set upstream (PreprocessedTerminal
                            // handler). The daemon already holds the value, so send
                            // NOTHING here — routing back through setTabAutoAnswer would
                            // re-send and race: a newer toggle from another client could
                            // be overwritten by this stale echo (lost update). Just
                            // reflect it into the model.
                            //
                            // Mirror the value into the tab tri-state ONLY for a
                            // single-leaf tab; a split tab's single tri-state can't
                            // represent per-pane values, so leave it unchanged (the
                            // per-pane behavior still holds via autoAnswerEffective).
                            var pane = tabHost.pane
                            if (pane.hasMultipleLeaves()) return
                            tabsModel.setProperty(index, "autoAnswer", enabled ? "on" : "off")
                            // Keep the single leaf flagged explicit (already set by the
                            // ksession handler) so a later bulk refresh doesn't stomp it
                            // if the global flips; a plain refresh resolves the same value.
                            if (pane.terminal)
                                pane.terminal.autoAnswerExplicit = true
                        }
                    }
                }
            }
        }

        // The tab shown, drawn once, over the tabs while a switch made from
        // the sidebar or the strip cross-fades (selectTabFaded); nothing at
        // all otherwise.
        // Laid out under the tabs with no height, it draws over them from
        // there, and moves with them as the sidebar slides.
        Item {
            id: tabFadeHolder
            Layout.fillWidth: true
            Layout.maximumHeight: 0
            transform: Translate { x: tabsRoot._besideSidebarShift }
            Loader {
                id: tabFade
                active: false
                x: stack.x - tabFadeHolder.x
                y: stack.y - tabFadeHolder.y
                width: stack.width
                height: stack.height
                sourceComponent: ShaderEffectSource {
                    sourceItem: stack
                    live: false
                    opacity: tabsRoot._fadeLeft
                    onScheduledUpdateCompleted: if (!tabFadeOut.running) tabsRoot._fadeSwitch(true)
                }
            }
        }
    }
}
