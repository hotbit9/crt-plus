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

import "menus"
import "ProfileTools.js" as ProfileTools
import "TabActions.js" as TabActions
import "BrowserTools.js" as BrowserTools
import "SimulatorTools.js" as SimulatorTools
import "FileTools.js" as FileTools
import "PaneTabs.js" as PaneTabs
import "SimulatorSharing.js" as SimulatorSharing
import "RemoteBrowser.js" as RemoteBrowser
import "RemoteBrowsing.js" as RemoteBrowsing
import "Orchestrator.js" as Orchestrator

QtObject {
    id: appRoot

    property var windows: []
    // A window opening or closing opens or closes its browser panes.
    onWindowsChanged: publishBrowserPanesSoon()
    property var activeTerminalWindow: null
    property var settingsOwnerWindow: null
    property var aboutOwnerWindow: null
    property var remoteAccessBackendRef: remoteAccessBackend
    property real _launchTime: Date.now()
    property bool _isQuitting: false
    property int _nextWindowId: 1

    // The tabs, single panes of split tabs, and windows closed for good,
    // newest last, for Reopen Closed Tab: each as TerminalTabs._closedTabRecord,
    // _closedPaneRecord or _closedWindowRecord took it, by its `kind`, "tab",
    // "pane" or "window". A window is one record, holding its tabs'. One stack
    // for the app, whichever window it closed in. Kept in memory only, never
    // on disk: it goes when the app quits. A quit, and the last window, close
    // nothing for good: their sessions come back at the next launch. Each
    // record has a `closedId` and a `closedAt` (rememberClosedTab), by which
    // remote clients are shown it and name it (_publishClosedTabs), to reopen
    // it or to remove it for good (deleteClosedTabById).
    property var _closedTabs: []
    readonly property int _closedTabsKept: 20
    // Every change assigns a new array: sent once this turn's changes are done.
    on_ClosedTabsChanged: Qt.callLater(_publishClosedTabs)

    /// Clear Browsing Data, from a browser menu (TerminalTabs.clearBrowsingData)
    /// or Settings > Web: asked first, as every site signs out. The history
    /// goes too; the bookmarks stay (BrowsingStore).
    function clearBrowsingData() {
        if (nativeAlert.confirm(qsTr("Clear Browsing Data?"),
                qsTr("Browser panes forget their history, cookies, caches and site data, and keep their bookmarks. Every site you are signed in to signs you out."),
                qsTr("Clear"))) {
            browsingStore.clearHistory()
            browserData.clear()
        }
    }

    /// Push `record`, dropping the oldest beyond _closedTabsKept. A new array
    /// each time, so that bindings on the stack see it change. A record kept
    /// the first time is given its `closedId`, a uuid, and `closedAt`, the
    /// time in Unix ms; one put back on the stack, and the copies
    /// _retargetClosedPanes and _retargetClosedWindow make, keep theirs.
    function rememberClosedTab(record) {
        if (!record.closedId) record.closedId = mintUuid()
        if (!record.closedAt) record.closedAt = Date.now()
        var list = _closedTabs.concat([record])
        _closedTabs = list.length > _closedTabsKept ? list.slice(list.length - _closedTabsKept) : list
    }

    /// A version 4 uuid: a window's or a tab's id, which the daemon keys its
    /// note by, as positions change and restart; a new record's closedId; or
    /// the id AI tools know a pane's page, file or screen by. Those last are
    /// minted by bindings, which must not read the window: a tab moves to
    /// another, and they would run again.
    function mintUuid() {
        return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, function(c) {
            var r = Math.random() * 16 | 0
            return (c === "x" ? r : (r & 0x3 | 0x8)).toString(16)
        })
    }

    // --- The Dashboard (Dashboard.qml) ----------------------------------------

    /// How many AI tools of every window need the person: the count on every
    /// window's Dashboard button.
    readonly property int agentsWaiting: {
        var n = 0
        for (var w = 0; w < windows.length; w++) n += windows[w].agentsWaiting
        return n
    }
    /// How many Dashboards are open and in sight: what AI tools do in pages,
    /// files and devices is noted for them only meanwhile.
    property int dashboardsShown: 0
    /// When an AI tool last acted on a page, file or device, by its id in the
    /// Dashboard, in ms: it shows as at work for _dashboardHelperWorks after,
    /// and dashboardModel lets go of it then.
    property var dashboardHelperAt: ({})
    readonly property int _dashboardHelperWorks: 10000
    /// Something went into a pane or came out of it, for the Dashboards in
    /// sight: { id, d: "i" or "o", text }.
    signal dashboardEvent(var event)
    /// One tab acted on or wrote to another, for the Dashboards in sight:
    /// { from, to } (sessionManager.tabLinked).
    signal dashboardLink(var link)
    /// The person is about to make a pane, a tab or a window, for the
    /// Dashboards in sight: the one that comes is picked there.
    signal dashboardAwaits()
    /// The panes made there that have not been opened since, by id: their cards
    /// say New (TerminalTabs._dashboardNode) until they are (SplitPane.opened).
    property var dashboardNew: ({})

    /// Every window's tabs and their panes, for the Dashboard: { tabs, nodes }
    /// (TerminalTabs.dashboardTabs), `now` in ms.
    function dashboardModel(now) {
        for (var id in dashboardHelperAt)
            if (now - dashboardHelperAt[id] >= _dashboardHelperWorks) delete dashboardHelperAt[id]
        var tabs = [], nodes = []
        for (var w = 0; w < windows.length; w++) {
            var part = windows[w].dashboardTabs(w + 1, dashboardHelperAt, now)
            tabs = tabs.concat(part.tabs)
            nodes = nodes.concat(part.nodes)
        }
        for (var made in dashboardNew)
            if (!nodes.some(function(n) { return n.id === made })) delete dashboardNew[made]
        return { tabs: tabs, nodes: nodes }
    }
    /// The pane with this id in the Dashboard, in whichever window, as
    /// { tabs, index, tabId, leaf } (TerminalTabs.dashboardLeaf); null when none
    /// has it.
    function dashboardLeaf(id) {
        for (var w = 0; w < windows.length; w++) {
            var found = windows[w].dashboardLeaf(id)
            if (found) return found
        }
        return null
    }
    /// The Dashboards' windows on a pane (DashboardPanel) that the person has
    /// open, one of each kind for every Dashboard, the last one used last.
    property var dashboardPanels: []
    readonly property QtObject dashboardPanel: dashboardPanels.length > 0 ? dashboardPanels[dashboardPanels.length - 1] : null
    /// Such a window opens, or is used.
    function dashboardPanelUsed(panel) {
        if (dashboardPanel !== panel) dashboardPanels = dashboardPanels.filter(function(p) { return p !== panel }).concat([panel])
    }
    function dashboardPanelClosed(panel) {
        if (dashboardPanels.indexOf(panel) >= 0) dashboardPanels = dashboardPanels.filter(function(p) { return p !== panel })
    }
    /// `leaf`, where a link clicked in the terminal `content` opened: in a
    /// window beside the Dashboard's one that has that terminal, while the
    /// person is in it.
    function openBesideDashboardPanel(content, leaf) {
        var from = dashboardPanels.filter(function(p) { return p.active && p.shown === content })[0]
        if (leaf && from) from.dashboard.openBeside(from, leaf)
    }
    /// The Chat View whose hands-free dictation is on (RepliesView.handsFree):
    /// one for the whole app, as the microphone is; null for none. Off at each
    /// start.
    property QtObject handsFreeView: null
    /// Profile `index`, as `text` has it, for the pane `leaf`, whichever is
    /// focused: as Window > Profiles gives the focused one its (TerminalTabs).
    function giveProfile(leaf, index, text) {
        for (var w = 0; w < windows.length; w++)
            if (windows[w].giveProfile(leaf, index, text)) return
    }
    /// A new pane in the tab `tabId`, of whichever window (TerminalTabs).
    function addPaneTo(tabId) {
        dashboardAwaits()
        for (var w = 0; w < windows.length; w++)
            if (windows[w].addPaneTo(tabId)) return
    }
    /// Go to the pane with this id in the Dashboard: its window in front, its
    /// tab selected and the pane focused.
    function showDashboardPane(id) {
        for (var w = 0; w < windows.length; w++)
            if (windows[w].showDashboardPane(id)) return true
        return false
    }
    // AiSessionLookup.readTurn's request ids, one count for every Dashboard.
    property int _turnRequests: 0
    function nextTurnRequest() {
        return ++_turnRequests
    }
    // The id of the page, file or device an AI tool's request is for, as a
    // Dashboard shows it: of the pane `tools` (BrowserTools, SimulatorTools or
    // FileTools) finds the request means, or "" for none.
    function _dashboardHelperOf(tools, env, requester, paneId) {
        var resolved = tools.resolve(env.panes(), requester, env.tabOf(requester), paneId)
        if (!resolved.pane) return ""
        return resolved.pane.browser || resolved.pane.simulator || resolved.pane.file || ""
    }
    // The actions that are on no pane the AI tool names, or on none at all:
    // opening one, listing them, asking for one, and lending a device.
    readonly property var _dashboardPanelessActions: ["open", "list", "ask", "borrow", "shareReply",
                                                      "shareStatus", "return"]
    // The name `action` has in `actions`, an env's (env.actions); "" for none.
    function _actionName(actions, action) {
        for (var name in actions)
            if (actions[name] === action) return name
        return ""
    }

    /// The leaf nodes of `node`, a closed tab's split tree, in order.
    function _closedLeaves(node) {
        if (!node) return []
        if (node.type === "leaf") return [node]
        return _closedLeaves(node.child1).concat(_closedLeaves(node.child2))
    }

    /// What remote clients are shown of `record`, a row of Recently Closed
    /// (SessionManagerBackend.publishClosedTabs): its kind, closedId and
    /// closedAt; how many panes a tab had, tabs a window, 1 for a pane; and
    /// a title, folder and AI program: a pane's name, folder and AI, a tab's
    /// title with its focused pane's folder and AI, a window's of the tab it
    /// had in front, titled by the window's name when it has one.
    function _closedTabSummary(record) {
        var tab = record
        var count = 1
        if (record.kind === "window") {
            var tabs = record.tabs || []
            count = tabs.length
            tab = tabs[record.currentIndex] || tabs[0] || ({})
        }
        var pane = record.leaf || ({})
        var title = pane.paneName || ""
        if (record.kind !== "pane") {
            var leaves = _closedLeaves(tab.splitTree)
            if (record.kind === "tab") count = leaves.length
            pane = leaves.filter(function(leaf) { return leaf.isFocused })[0] || leaves[0] || ({})
            title = (record.kind === "window" && record.customWindowTitle) || tab.customTitle || tab.title || ""
        }
        var ai = pane.aiSession || ({})
        return { closedId: record.closedId, kind: record.kind, closedAt: record.closedAt, count: count,
                 title: title, folder: pane.folder || "", program: ai.program || "" }
    }

    /// Show remote clients Recently Closed, newest first (_closedTabSummary):
    /// an empty list when nothing is kept. The backend sends only a change.
    function _publishClosedTabs() {
        var rows = []
        for (var i = _closedTabs.length - 1; i >= 0; i--)
            rows.push(_closedTabSummary(_closedTabs[i]))
        sessionManager.publishClosedTabs(rows)
    }

    /// Show remote clients every window's browser panes (RemoteBrowser.rows):
    /// an empty list when there are none. The backend sends only a change.
    function _publishBrowserPanes() {
        sessionManager.publishBrowserPanes(RemoteBrowser.rows(_browserPanes(), _paneTree))
    }

    /// _publishBrowserPanes once this turn's changes are done: when a page
    /// opens or closes or its address, title or AI tool changes, a tab's panes
    /// are rearranged, a terminal pane's session comes, or a window opens or
    /// closes.
    function publishBrowserPanesSoon() {
        Qt.callLater(_publishBrowserPanes)
    }

    /// Show remote clients the browser panes' history and bookmarks
    /// (BrowsingStore). The backend sends only a change.
    function _publishBrowsingData() {
        sessionManager.publishBrowsingData(browsingStore.recentVisits(sessionManager.browsingHistoryMax()),
                                           browsingStore.bookmarkTree())
    }

    /// Show remote clients the web settings their pages follow, from
    /// Settings > Web and the window bar's browser button.
    function _publishWebSettings() {
        sessionManager.publishWebSettings(appSettings.webHomePage, appSettings.webSearchEngine,
                                          appSettings.webDefaultZoom, appSettings.browserBlockAds)
    }

    /// Every window's browser panes, in window, tab and pane order, as
    /// [{ page, tabId, leaf, window }] (TerminalTabs.browserPanes): `leaf` is
    /// the SplitPane showing the page, `window` the window it is in. For AI
    /// tools (_browserEnv) and remote clients (_remoteBrowserEnv).
    function _browserPanes() {
        var out = []
        for (var w = 0; w < windows.length; w++) {
            var found = windows[w].browserPanes()
            for (var i = 0; i < found.length; i++)
                out.push({ page: found[i].page, tabId: found[i].tabId, leaf: found[i].page._owningPane,
                           window: windows[w] })
        }
        return out
    }

    // A tab's split tree as RemoteBrowser reads it, from its SplitPanes.
    readonly property var _paneTree: ({
        parent: function(pane) { return pane.parentSplitPane || null },
        children: function(pane) {
            return pane.isLeaf ? [] : [pane.child1, pane.child2].filter(function(child) { return !!child })
        },
        session: function(pane) {
            return pane.isLeaf && !pane.isBrowser && pane.terminal ? (pane.terminal.sessionId || "") : ""
        }
    })

    /// The newest closed tab's record, or null when there is none.
    function peekClosedTab() {
        return _closedTabs.length > 0 ? _closedTabs[_closedTabs.length - 1] : null
    }

    /// Take `record` off the stack, the newest record when none is named, and
    /// return it; null when it is not on the stack.
    function popClosedTab(record) {
        if (record === undefined) record = peekClosedTab()
        var at = record ? _closedTabs.lastIndexOf(record) : -1
        if (at < 0) return null
        var list = _closedTabs.slice()
        list.splice(at, 1)
        _closedTabs = list
        return record
    }

    /// Whether a closed tab, pane or window can be put back now: not while
    /// any window is being rebuilt, or is adding or splitting a tab or pane
    /// (canReopenTab), since building one there and then would append in the
    /// middle of that; nor while a window is being put back.
    function _canReopenNow() {
        if (_reopeningWindow) return false
        for (var i = 0; i < windows.length; i++)
            if (!windows[i].canReopenTab()) return false
        return true
    }

    /// Reopen Closed Tab: the newest closed tab, pane or window comes back,
    /// in front (_reopenRecord). Not while one cannot (_canReopenNow): it
    /// then stays on the stack for the next try.
    function reopenClosedTab() {
        var record = peekClosedTab()
        if (!record || !_canReopenNow()) return
        _reopenRecord(record, true)
    }

    /// The record on the stack whose closedId is `closedId`, or null.
    function _closedTabById(closedId) {
        for (var i = 0; closedId && i < _closedTabs.length; i++)
            if (_closedTabs[i].closedId === closedId) return _closedTabs[i]
        return null
    }

    /// A remote client's Remove of the record with id `closedId`, wherever it
    /// is on the stack: it leaves the stack for good, with the notes and AI
    /// sessions it holds, which nothing else keeps once it is closed, and
    /// nothing can reopen it after. Calls answer(outcome) once: "gone" when no
    /// record has that id -- a window being put back left the stack when that
    /// began -- else "ok", once remote clients have been sent the list without
    /// it, so that the answer never comes before the list it settles.
    function deleteClosedTabById(closedId, answer) {
        var record = _closedTabById(closedId)
        if (!record) {
            answer("gone")
            return
        }
        popClosedTab(record)
        _publishClosedTabs()
        answer("ok")
    }

    /// A remote client's Reopen Closed Tab of the record with id `closedId`,
    /// wherever it is on the stack: put back behind (_reopenRecord). Calls
    /// answer(outcome) once: "gone" when no record has that id, "busy" when
    /// nothing can be put back now (_canReopenNow), else a tab's or pane's
    /// from _reopenRecord, and a window's from _reopenClosedWindow, once its
    /// tabs are back rather than once it is made.
    function reopenClosedTabById(closedId, answer) {
        var record = _closedTabById(closedId)
        if (!record) {
            answer("gone")
            return
        }
        if (!_canReopenNow()) {
            answer("busy")
            return
        }
        if (record.kind === "window")
            _reopenClosedWindow(popClosedTab(record), false, answer)
        else
            answer(_reopenRecord(record, false))
    }

    /// Put back `record`, a record on the stack, taking it off the stack: a
    /// pane in the window that has its tab now; a tab, or a pane whose tab is
    /// gone, in the window it was in while that window is open, else in the
    /// window in front; a window in a new one (_reopenClosedWindow). `inFront`:
    /// brought to the front, as for the Mac's own Reopen Closed Tab; without
    /// it, for a remote client, nothing is, and with no window in front the
    /// newest window takes it. The caller asks _canReopenNow() first. Returns
    /// "ok"; "busy" when it cannot be put back now -- no window to put it in,
    /// or a pane _reopenClosedPane keeps for the next try -- and it stays on
    /// the stack where it was; "failed" when nothing came back. A window is
    /// "ok" once it is made: a remote client's does not come here, and is
    /// answered once its tabs are back (reopenClosedTabById).
    function _reopenRecord(record, inFront) {
        if (record.kind === "window")
            return _reopenClosedWindow(popClosedTab(record), inFront) ? "ok" : "failed"
        var win = null
        if (record.kind === "pane")
            for (var j = 0; j < windows.length && !win; j++)
                if (windows[j].hasTab(record.tabUuid)) win = windows[j]
        win = win || findWindowById(record.windowId) || activeTerminalWindow
        if (!inFront && (!win || windows.indexOf(win) === -1))
            win = windows.length > 0 ? windows[windows.length - 1] : null
        if (!win) return "busy"
        var at = _closedTabs.indexOf(record)
        var above = at >= 0 && at + 1 < _closedTabs.length ? _closedTabs[at + 1] : null
        popClosedTab(record)
        if (inFront && win !== activeTerminalWindow) _activateWindowAndFocus(win)
        var tabId = win.reopenClosedTab(record, inFront)
        // Put back as a new tab, with a new id: the panes closed from the
        // tab it was go back into this one.
        if (tabId && record.tabUuid && tabId !== record.tabUuid)
            _retargetClosedPanes(record.tabUuid, tabId)
        if (tabId) return "ok"
        // A pane kept for the next try is pushed again, as the newest: back
        // under the record that was above it.
        var list = _closedTabs.slice()
        var now = list.indexOf(record)
        if (now === -1) return "failed"
        var place = above ? list.indexOf(above) : -1
        if (place !== -1 && place < now) {
            list.splice(now, 1)
            list.splice(place, 0, record)
            _closedTabs = list
        }
        return "busy"
    }

    /// The closed panes of the tab with id `from` (kind "pane") now go back
    /// to the tab with id `to`.
    function _retargetClosedPanes(from, to) {
        _closedTabs = _closedTabs.map(function(r) {
            if (r.kind !== "pane" || r.tabUuid !== from) return r
            var moved = Object.assign({}, r)
            moved.tabUuid = to
            return moved
        })
    }

    /// The closed tabs and panes (kind "tab" or "pane") of the window with
    /// id `from` now go back to the window with id `to`. A window's id is
    /// never used again, so without this they would go to the window in
    /// front.
    function _retargetClosedWindow(from, to) {
        _closedTabs = _closedTabs.map(function(r) {
            if (r.kind === "window" || r.windowId !== from) return r
            var moved = Object.assign({}, r)
            moved.windowId = to
            return moved
        })
    }

    // A closed window being put back, until its last tab is built
    // (_reopenNextWindowTab): { win, record, next, tabIds, freshTab, busy,
    // answer }. `next` is the index of its next tab to put back, `tabIds` the
    // new ids of those put back so far, in the record's order, "" for one
    // that was not, `freshTab` the id of the tab the new window opened with,
    // "" once it has gone, and `answer` the answer(outcome) of the remote
    // client who asked for it, while it waits for one (_answerReopenedWindow);
    // null once answered, and for the Mac's own Reopen Closed Tab.
    property var _reopeningWindow: null

    /// Put back a window closed for good, from its record
    /// (TerminalTabs._closedWindowRecord): a new window, with its first tab's
    /// profile and the window's name, whose tabs come back in it one at a
    /// time, in order, each once the one before is built, in place of the tab
    /// it opens with; then the tab that was in front, and its note. Each tab
    /// is put back as Reopen Closed Tab puts back a tab, with a new id: the
    /// closed panes of the tab it was go back into it. `inFront`: the new
    /// window is brought to the front; without it, it opens behind
    /// (_createWindow). Whether a window was made. `answer`, for a remote
    /// client: called once with the outcome, "failed" when no window was
    /// made, else when its tabs are back or its window closes first, or by
    /// the app's deadline at the latest (_answerReopenedWindow). A throw
    /// from here is answered by the caller (_carryOutRemoteAction).
    function _reopenClosedWindow(record, inFront, answer) {
        var tabs = record.tabs || []
        if (tabs.length === 0) {
            if (answer) answer("failed")
            return false
        }
        // Set first: the new window's first shell starts in a nested event
        // loop, in which Reopen Closed Tab can be asked again.
        var state = { win: null, record: record, next: 0, tabIds: [], freshTab: "", busy: false,
                      answer: answer || null }
        _reopeningWindow = state
        // From the request on, as the daemon's deadline runs from when it
        // passed the request to the app.
        if (state.answer) _reopenWindowDeadline.restart()
        var win = null
        try {
            win = _createWindow(tabs[0].profileString || "", "", inFront)
        } finally {
            // No window: nothing to wait for, and nothing to hold Reopen
            // Closed Tab back.
            if (!win) {
                _reopeningWindow = null
                _reopenWindowDeadline.stop()
            }
        }
        if (!win) {
            _answerReopenedWindow(state, "failed")
            return false
        }
        state.win = win
        state.freshTab = win.tabIdAt(0)
        // Named before its tabs come back, as a window restored at launch is
        // (TerminalTabs.restoreTabs): each is built with the window's name.
        win.setCustomWindowTitle(record.customWindowTitle || "")
        _retargetClosedWindow(record.windowId, win.windowId)
        _reopenWindowTimer.start()
        return true
    }

    /// One step of _reopenClosedWindow, once its window has built what the
    /// step before asked for (canReopenTab): the tab the window opened with
    /// goes once another is there, so that the window keeps a tab; else the
    /// next of its tabs comes back; else, all back, the tab that was in front
    /// is selected and the window's note written. A window closed meanwhile
    /// takes the tabs not yet back with it. Either end answers the remote
    /// client who asked for it (_answerReopenedWindow).
    function _reopenNextWindowTab() {
        var s = _reopeningWindow
        if (!s) {
            _reopenWindowTimer.stop()
            return
        }
        // Should a step wait in a nested event loop, this timer fires in it.
        if (s.busy) return
        var win = s.win
        if (!win || windows.indexOf(win) === -1) {
            _reopenWindowTimer.stop()
            _reopeningWindow = null
            _answerReopenedWindow(s, "failed")
            return
        }
        if (!win.canReopenTab()) return
        s.busy = true
        try {
            // One change to the window a step: each waits for the one before.
            if (s.freshTab && s.next > 0 && win.dropFreshTab(s.freshTab)) {
                s.freshTab = ""
                return
            }
            var tabs = s.record.tabs
            if (s.next < tabs.length) {
                var tab = tabs[s.next++]
                // In front in its own window, which is in front or not as
                // it opened.
                var tabId = win.reopenClosedTab(tab, true) || ""
                s.tabIds.push(tabId)
                if (tabId && tab.tabUuid && tabId !== tab.tabUuid)
                    _retargetClosedPanes(tab.tabUuid, tabId)
                return
            }
            _reopenWindowTimer.stop()
            _reopeningWindow = null
            var current = s.tabIds[s.record.currentIndex] || ""
            try {
                win.finishReopenedWindow(current, s.record.windowNoteKnown ? (s.record.windowNote || "") : "")
            } finally {
                _answerReopenedWindow(s, "failed")
            }
        } finally {
            s.busy = false
        }
    }

    /// Answer the remote client who asked for the window `s` puts back
    /// (_reopeningWindow), unless none did or it is answered already: "ok"
    /// when one of its tabs is back -- as a tab put back is "ok" once it is
    /// there, before its panes are built -- else `otherwise`: "failed" once
    /// it is over, "unknown" at the app's deadline (_reopenWindowDeadline).
    function _answerReopenedWindow(s, otherwise) {
        var answer = s.answer
        if (!answer) return
        s.answer = null
        _reopenWindowDeadline.stop()
        answer(s.tabIds.some(function(id) { return id !== "" }) ? "ok" : otherwise)
    }

    // Takes _reopenClosedWindow a step at a time while a window is put back.
    property Timer _reopenWindowTimer: Timer {
        interval: 50; repeat: true
        onTriggered: appRoot._reopenNextWindowTab()
    }

    // The app's deadline for answering a remote client's reopen of a window
    // (_answerReopenedWindow): a second inside the daemon's, as
    // TerminalTabs._sessionWaitMs is, so that the answer reaches the daemon
    // before it stops waiting and answers "unknown" itself. A big window can
    // take longer to come back, and goes on coming back: one with a tab back
    // by then is "ok", the rest of its tabs following; one with none yet is
    // "unknown", as it may still come back.
    property Timer _reopenWindowDeadline: Timer {
        interval: Math.max(1000, sessionManager.tabOpenDeadlineMs() - 1000)
        onTriggered: if (appRoot._reopeningWindow) appRoot._answerReopenedWindow(appRoot._reopeningWindow, "unknown")
    }

    // On cold launch, replace the default tab with one at the requested folder.
    // Never a restored window's tab, nor the -e/--workdir window's: the tab
    // replaced leaves its session to the next CREATE, which ends it (at every
    // CREATE the session daemon destroys each session no client is attached to).
    function _replaceFreshWindow(workDir) {
        var justLaunched = (Date.now() - _launchTime) < 5000
        var win = windows.length === 1 ? windows[0] : null
        if (justLaunched && win && win.tabCount === 1 && !win._restoringFrom && !win.commandLineWindow) {
            win.replaceFirstTab(workDir)
            return true
        }
        return false
    }

    property var _savedState: null

    // The browser panes' history and bookmarks, every window's.
    property BrowsingStore browsingStore: BrowsingStore {
        // A bookmark a remote client made has the address it was sent.
        addressForm: function(address) { return sessionManager.remoteBrowserUrl(address) }
        // Every change, to the history or the bookmarks, once this turn's
        // changes are done.
        onChanged: Qt.callLater(appRoot._publishBrowsingData)
    }

    /// Whether browser panes' toolbars are dark, as Settings > Web > Toolbar
    /// says: Dark, Light, or Automatic, as macOS's appearance is. The
    /// bookmarks manager follows it too (SplitPane).
    readonly property bool browserDark: appSettings.webToolbarTheme === "dark" ? true
                                      : appSettings.webToolbarTheme === "light" ? false
                                      : Qt.styleHints.colorScheme === Qt.ColorScheme.Dark

    /// Whether simulator panes' backgrounds and headers are dark, as
    /// Settings > Simulator > Pane says: Dark, Light, or Automatic, as
    /// macOS's appearance is (SplitPane).
    readonly property bool simulatorPaneDark: appSettings.simulatorPaneTheme === "dark" ? true
                                            : appSettings.simulatorPaneTheme === "light" ? false
                                            : Qt.styleHints.colorScheme === Qt.ColorScheme.Dark

    // Devices a simulator pane let go of while booting them, to shut down
    // (shutDownSimulatorUnlessShown).
    property var _simulatorsLeft: []

    /// Shut device `udid` down, whose boot a simulator pane started and let
    /// go of before Apple's tool was done, unless a simulator pane of any
    /// window shows it. Looked at once the pane has moved on: after the
    /// device it shows now is set, or the pane, its tab or its window is
    /// gone, and the panes it closed with are not counted.
    function shutDownSimulatorUnlessShown(udid) {
        if (udid === "" || _simulatorsLeft.indexOf(udid) !== -1) return
        _simulatorsLeft = _simulatorsLeft.concat([udid])
        Qt.callLater(_shutDownSimulatorsLeft)
    }
    function _shutDownSimulatorsLeft() {
        var left = _simulatorsLeft
        _simulatorsLeft = []
        var shown = {}
        for (var w = 0; w < windows.length; w++) {
            var panes = windows[w].simulatorPanes()
            for (var i = 0; i < panes.length; i++)
                shown[panes[i].udid] = true
        }
        for (var j = 0; j < left.length; j++)
            if (!shown[left[j]]) simulatorDevices.shutdown(left[j])
    }

    /// Device `udid` is being shut down, by shutDownSimulator: the simulator
    /// panes showing it say so until Apple's tool is done.
    signal simulatorShuttingDown(string udid)

    /// Shut device `udid` down: from a simulator pane's device menu, or idle
    /// (simulatorIdle). Every simulator pane showing it then shows it shut
    /// down, with its Boot button.
    function shutDownSimulator(udid) {
        if (udid === "") return
        simulatorShuttingDown(udid)
        simulatorDevices.shutdown(udid)
    }

    // AVDs an Android pane let go of while booting their emulators, to shut
    // down (shutDownAndroidUnlessShown).
    property var _androidsLeft: []

    /// Shut AVD `avd`'s emulator down, whose boot an Android pane started
    /// and let go of before it was done, unless an Android pane of any
    /// window shows the AVD; looked at once the pane has moved on, as
    /// shutDownSimulatorUnlessShown does.
    function shutDownAndroidUnlessShown(avd) {
        if (avd === "" || _androidsLeft.indexOf(avd) !== -1) return
        _androidsLeft = _androidsLeft.concat([avd])
        Qt.callLater(_shutDownAndroidsLeft)
    }
    function _shutDownAndroidsLeft() {
        var left = _androidsLeft
        _androidsLeft = []
        var shown = {}
        for (var w = 0; w < windows.length; w++) {
            var panes = windows[w].androidPanes()
            for (var i = 0; i < panes.length; i++)
                shown[panes[i].avd] = true
        }
        for (var j = 0; j < left.length; j++)
            if (!shown[left[j]]) androidEmulators.shutdown(left[j])
    }

    /// AVD `avd`'s emulator is being shut down, by shutDownAndroid: the
    /// Android panes showing it say so until it has ended.
    signal androidShuttingDown(string avd)

    /// Shut AVD `avd`'s emulator down, from an Android pane's AVD menu.
    /// Every Android pane showing it then shows it not running, with its
    /// Boot button.
    function shutDownAndroid(avd) {
        if (avd === "") return
        androidShuttingDown(avd)
        androidEmulators.shutdown(avd)
    }

    /// The devices simulator panes used, shut down once left idle for
    /// Settings > Simulator's time. A pane tells it of each use
    /// (simulatorComponent's _noteUse).
    property SimulatorIdle simulatorIdle: SimulatorIdle {
        idleMinutes: appSettings.simulatorIdleShutdownMinutes
        simulators: simulatorDevices
        onIdle: function(udid) { appRoot.shutDownSimulator(udid) }
    }

    property ApplicationSettings appSettings: ApplicationSettings {
        onInitializedSettings: {
            _orchestratorLimitTold = orchestratorPaneLimit
            _tellOrchestratorRules()
            _tryRestore()
            // Not before: whether it was asked comes with the settings.
            if (!appSettings.aiToolsSetupOffered)
                _aiToolsSetupOfferTimer.start()
        }
        onWebHomePageChanged: Qt.callLater(appRoot._publishWebSettings)
        onWebSearchEngineChanged: Qt.callLater(appRoot._publishWebSettings)
        onWebDefaultZoomChanged: Qt.callLater(appRoot._publishWebSettings)
        onBrowserBlockAdsChanged: Qt.callLater(appRoot._publishWebSettings)
    }

    function _defaultProfile() {
        if (appSettings.defaultProfileName !== "") {
            var defaultIndex = appSettings.getProfileIndexByName(appSettings.defaultProfileName)
            if (defaultIndex !== -1)
                return appSettings.profilesList.get(defaultIndex).obj_string
            return appSettings.composeProfileString()
        }
        return ""
    }

    function _startFresh() {
        _savedState = null
        // Nothing is being restored, so an app ending from here on is not
        // one ending in a restore (_tryRestore).
        appSettings.storage.setSetting("_SESSION_RESTORES_UNFINISHED", "")
        // Destroy orphan daemon sessions left over from a previous launch
        // (e.g. the app crashed before saving state, or state was cleared).
        // Without this, remote clients would show phantom sessions alongside
        // the newly created one.
        sessionManager.destroyOrphanSessions()
        if (!_openCommandLineWindow())
            createWindow(_defaultProfile())
        _settleLaunch()
    }

    /// Open the window for the command (-e) and the folder (--workdir) this
    /// launch was given, if it was given either: its new shells run that
    /// command, in that folder (TerminalWindow.commandLineWindow). False when
    /// there is none to open.
    ///
    /// It is opened after the saved layout is restored (_performRestore), or
    /// as the window a fresh start opens (_startFresh) -- never in place of
    /// the restore or of its question. Starting fresh in their place ended
    /// every saved shell: _startFresh destroys each session no window has, and
    /// so does the session daemon at the new window's first CREATE, for each
    /// session no client is attached to.
    function _openCommandLineWindow() {
        var args = Qt.application.arguments
        if (args.indexOf("-e") < 0 && args.indexOf("--workdir") < 0) return false
        _createWindow(_defaultProfile(), "", true, true)
        return true
    }

    function _tryRestore() {
        var stateJson = appSettings.storage.getSetting("_SESSION_STATE")
        if (!stateJson) { _startFresh(); return }

        try { _savedState = JSON.parse(stateJson) } catch(e) { _startFresh(); return }
        // Its tabs and panes name their profiles by row: by the row each
        // has in this launch's list, which can have rows the saved one had
        // not, as a new built-in profile.
        ProfileTools.remapSavedProfiles(_savedState, ProfileTools.profileRows(appSettings.profilesList))
        if (_savedState.windows) _savedState = _dropUnrestorableTabs(_savedState)
        if (!_savedState.windows || _savedState.windows.length === 0) { _startFresh(); return }

        // The last two launches each ended while restoring this layout
        // (_performRestore): ask before a third try, also with automatic
        // restore on, so a layout whose restore ends the app does not end
        // every launch.
        if (_restoresUnfinished() >= 2) { _showRestoreDialog(); return }

        if (appSettings.autoRestoreSessions) {
            _performRestore()
        } else {
            // Query daemon for alive sessions to decide whether to show dialog
            _daemonQueryTimeout.start()
            sessionManager.queryDaemonSessions()
        }
    }

    /// The saved layout without the tabs that cannot be rebuilt, and without the
    /// windows that leaves empty.
    ///
    /// A tab saved with no split tree has no pane to restore: it came back as a
    /// tab with no terminal, and one that could not even be closed. Only a broken
    /// moment produces such a row (see captureState in TerminalTabs), but a
    /// layout saved before that was guarded against can still hold some.
    function _dropUnrestorableTabs(state) {
        var kept = []
        for (var w = 0; w < state.windows.length; w++) {
            var win = state.windows[w]
            var tabs = []
            var active = 0
            var saved = win.tabs || []
            for (var t = 0; t < saved.length; t++) {
                if (!saved[t].splitTree) continue
                if (t === win.activeTabIndex) active = tabs.length
                tabs.push(saved[t])
            }
            if (tabs.length === 0) continue
            win.tabs = tabs
            win.activeTabIndex = active
            kept.push(win)
        }
        state.windows = kept
        return state
    }

    /// Build the saved layout's windows. The layout stays saved while they
    /// are built, and a save meanwhile keeps each window still being built as
    /// it was saved (captureAllState): an app that ends before the restore is
    /// done -- a crash, or an install replacing it -- finds the whole layout
    /// at its next launch, which attaches the same sessions again. Clearing
    /// it here lost every tab and its shell when a launch ended mid-restore:
    /// the next one found nothing and started fresh (_startFresh), which ends
    /// every session no window has. The restore is counted as unfinished
    /// until it is done (_saveRestoredState).
    function _performRestore() {
        var state = _savedState; _savedState = null
        appSettings.storage.setSetting("_SESSION_RESTORES_UNFINISHED", String(_restoresUnfinished() + 1))
        for (var w = 0; w < state.windows.length; w++)
            _restoreWindow(state.windows[w])
        // Once the restoring windows hold new shells back, so the command
        // line's window starts its shell only after they have attached theirs
        // (startShellWhenAllowed).
        _openCommandLineWindow()
    }

    /// How many launches in a row began restoring the saved layout and ended
    /// before the restore was done, other than by a quit (markQuitting).
    function _restoresUnfinished() {
        var n = parseInt(appSettings.storage.getSetting("_SESSION_RESTORES_UNFINISHED"), 10)
        return n > 0 ? n : 0
    }

    function _restoreWindow(winState) {
        var win = windowComponent.createObject(appRoot, {
            "defaultProfileString": winState.defaultProfileString || "",
            "_restoreMode": true,
            "_restoringFrom": winState
        })
        // Before anything in it can try to start a shell; released by the
        // window's restore once its attaches are done.
        _holdShellCreation(win)
        if (winState.geometry) win.restoreGeometry(winState.geometry)
        if (winState.sidebarShown !== undefined) win.sidebarShown = winState.sidebarShown
        if (winState.sidebarWidth !== undefined) win.sidebarWidth = winState.sidebarWidth
        if (winState.fullscreen) win.fullscreen = true
        win.badgeCountChanged.connect(_updateDockBadge)
        windows = windows.concat([win])
        win.visible = true
        // Again once shown: showing a window whose content runs under the
        // title bar takes 20 points off its width and height (measured with
        // Qt 6 on macOS 26), so one that filled the screen came back short.
        // A size set after it is shown stays.
        if (winState.geometry && !winState.fullscreen) win.restoreGeometry(winState.geometry)
        _activateWindowAndFocus(win)
        Qt.callLater(function() {
            win.restoreTabs(winState.tabs, winState.activeTabIndex, winState.customWindowTitle,
                            winState.windowUuid || "", winState.windowFounderSession || "")
        })
    }

    // ---- New shells during a restore ------------------------------------------
    //
    // Every CREATE makes the session daemon destroy each session no client is
    // attached to. A restore reattaches panes one at a time, window by window and
    // tab by tab, so while it runs the sessions of the panes still to come are
    // exactly such sessions. One pane starting a shell -- a tab saved without a
    // session, or an attach that failed -- destroyed the live shells of every tab
    // after it, and those tabs then failed to attach in turn and came back as
    // new, empty shells.
    //
    // So during a restore a pane that needs a new shell waits until every
    // restoring window has made its attach attempts; the waiting panes then start
    // in the order they asked. Outside a restore nothing waits.
    property int _shellCreationHolds: 0
    property var _deferredShellStarts: []

    function _holdShellCreation(win) {
        if (!win || win._holdsShellCreation) return
        win._holdsShellCreation = true
        _shellCreationHolds++
        _shellCreationWatchdog.restart()
    }

    /// A window's restore has attached everything it is going to, or the window
    /// went away. Idempotent per window.
    function releaseShellCreation(win) {
        if (!win || !win._holdsShellCreation) return
        win._holdsShellCreation = false
        if (_shellCreationHolds > 0) _shellCreationHolds--
        if (_shellCreationHolds === 0) {
            _flushDeferredShellStarts()
            _saveRestoredState()
        }
    }

    // A pane that finds a new AI session in another folder than the one it
    // keeps asks the person which to keep (PreprocessedTerminal.aiSessionChange).
    // One question at a time, asked from here, whose object lives as long as
    // the app: the alert runs a nested event loop, during which the pane, its
    // tab or its window can close. _aiSessionChangeAsked is the pane being
    // asked, null when none is; it reads null too once that pane has closed.
    property var _aiSessionChangeAsked: null
    property var _aiSessionChangeOffers: []

    /// `pane` has a question. It is asked on a later turn, if the pane can
    /// show it then (aiSessionChangeShowable); a pane offers it again at its
    /// next poll, so one that cannot, or that waits behind another, is not
    /// kept.
    function offerAiSessionChange(pane) {
        if (_aiSessionChangeAsked || _isQuitting) return
        if (_aiSessionChangeOffers.indexOf(pane) === -1)
            _aiSessionChangeOffers = _aiSessionChangeOffers.concat([pane])
        Qt.callLater(_askAiSessionChange)
    }

    function _askAiSessionChange() {
        var offers = _aiSessionChangeOffers
        _aiSessionChangeOffers = []
        if (_aiSessionChangeAsked || _isQuitting) return
        for (var i = 0; i < offers.length; i++) {
            var pane = offers[i]
            if (!pane || !pane.aiSessionChangeShowable()) continue
            var saved = pane.aiSessionChange.old
            var found = pane.aiSessionChange["new"]
            // Each folder last in its own string: one holding "%1" stays as it is.
            var text = qsTr("Saved: %1 session %2").arg(saved.tool).arg(saved.sessionId)
                     + "\n" + qsTr("in %1").arg(saved.folder)
                     + "\n\n" + qsTr("New: %1 session %2").arg(found.tool).arg(found.sessionId)
                     + "\n" + qsTr("in %1").arg(found.folder || qsTr("an unknown folder"))
                     + "\n\n" + qsTr("Update saves the new session for this pane. Quit AI quits %1 and keeps the saved one.").arg(found.tool)
            _aiSessionChangeAsked = pane
            var answer = nativeAlert.ask(qsTr("Replace the saved AI session?"), text,
                                         qsTr("Update"), qsTr("Quit AI"))
            _aiSessionChangeAsked = null
            if (answer >= 0 && pane)
                pane.answerAiSessionChange(found.sessionId, answer === 1)
            return
        }
    }

    /// `pane`'s question has gone: answered, dropped, or its pane is closing.
    /// An alert still asking it closes unanswered.
    function aiSessionChangeGone(pane) {
        if (pane && pane === _aiSessionChangeAsked)
            nativeAlert.closeAsk()
    }

    /// The restore is done: every window has attached what it could and the
    /// shells that waited have started. It no longer counts as unfinished,
    /// and the layout is saved as the windows now show it, with the sessions
    /// panes got in place of ones that were gone, rather than a minute later
    /// by the periodic save. Not while a window is still being built, which
    /// only the watchdog lets happen: that window's own release comes here
    /// again.
    function _saveRestoredState() {
        if (_isQuitting || windows.length === 0) return
        for (var i = 0; i < windows.length; i++)
            if (windows[i]._holdsShellCreation) return
        appSettings.storage.setSetting("_SESSION_RESTORES_UNFINISHED", "")
        for (var j = 0; j < windows.length; j++)
            if (windows[j]._restoreMode) return
        saveSessionState()
    }

    function startShellWhenAllowed(start) {
        if (_shellCreationHolds > 0) {
            _deferredShellStarts = _deferredShellStarts.concat([start])
            return
        }
        start()
    }

    function _flushDeferredShellStarts() {
        _shellCreationWatchdog.stop()
        _shellCreationHolds = 0
        var pending = _deferredShellStarts
        _deferredShellStarts = []
        if (_isQuitting) return      // nobody would ever see these shells
        // Each start is a CREATE that waits in a nested event loop. A pane that
        // asks meanwhile finds no hold left and starts at once.
        for (var i = 0; i < pending.length; i++) {
            try { pending[i]() } catch (e) {}
        }
        // The restore is done, or the watchdog gave up on it: the folders
        // opened from outside meanwhile go now.
        _settleLaunch()
    }

    // Last resort, so a restore that never reports back cannot leave panes without
    // a shell. Firing early costs only what every restore cost before.
    property Timer _shellCreationWatchdog: Timer {
        interval: 60000; repeat: false
        onTriggered: appRoot._flushDeferredShellStarts()
    }

    function _discardAndStartFresh() {
        // Destroy orphan daemon sessions and clean up scrollback files
        if (_savedState && _savedState.windows) {
            for (var w = 0; w < _savedState.windows.length; w++) {
                var tabs = _savedState.windows[w].tabs
                if (!tabs) continue
                for (var t = 0; t < tabs.length; t++) {
                    _destroySplitTreeSessions(tabs[t].splitTree)
                    _cleanScrollbackForTree(tabs[t].splitTree)
                }
            }
        }
        appSettings.storage.setSetting("_SESSION_STATE", "")
        _startFresh()
    }

    function _destroySplitTreeSessions(tree) {
        if (!tree) return
        if (tree.type === "leaf") {
            if (tree.sessionId && tree.sessionId !== "")
                sessionManager.destroyDaemonSession(tree.sessionId)
        } else {
            _destroySplitTreeSessions(tree.child1)
            _destroySplitTreeSessions(tree.child2)
        }
    }

    // enableTimer is NOT set here: TimeManager derives it from its active-pane
    // refcount (panes register via acquire()/release() while they need
    // continuous time). Hardwiring it true ran the CRT shader every frame
    // forever, starving the GUI thread under CPU contention. See TimeManager.qml.
    property TimeManager timeManager: TimeManager {}

    // Periodic save for crash protection. It drops no note, and no kept AI
    // session, that no window shows: a launch that started fresh shows none
    // of them, and they are still the person's. Only closing a tab, pane or
    // window for good drops them (deleteTabNotes,
    // PreprocessedTerminal._forgetAiSession).
    property Timer _periodicSaveTimer: Timer {
        interval: 60000; repeat: true
        running: windows.length > 0
        onTriggered: saveSessionState()
    }

    property Timer _daemonQueryTimeout: Timer {
        interval: 3000; repeat: false
        onTriggered: {
            if (!_savedState) return
            // The daemon never answered: restore the layout with fresh shells.
            _performRestore()
        }
    }

    property Connections _sessionManagerConn: Connections {
        target: sessionManager
        function onTabOpenRequested(requestId, originSessionId, folder, command, title, tool) {
            appRoot.openTabForAgent(requestId, originSessionId, folder, command, title, tool)
        }
        function onPaneOpenRequested(requestId, paneSessionId, place, folder, command, name, expectedTabId, tool) {
            appRoot.openPaneForAgent(requestId, paneSessionId, place, folder, command, name, expectedTabId, tool)
        }
        function onPaneSplitRequested(paneSessionId, below) {
            appRoot.splitPaneForRemote(paneSessionId, below)
        }
        // A remote client's Resume of a pane's AI session, its answer to a
        // pane's question about a new one, and its Reopen Closed Tab and
        // Remove of a Recently Closed record: each answered exactly once
        // (_carryOutRemoteAction).
        function onPaneAiResumeRequested(requestId, paneSessionId, where, aiId) {
            appRoot._carryOutRemoteAction(requestId, function(answer) {
                appRoot.resumeAiSessionForRemote(paneSessionId, where, aiId, answer)
            })
        }
        function onPaneAiAnswerRequested(requestId, paneSessionId, update, aiId) {
            appRoot._carryOutRemoteAction(requestId, function(answer) {
                appRoot.answerAiSessionChangeForRemote(paneSessionId, update, aiId, answer)
            })
        }
        function onClosedTabReopenRequested(requestId, closedId) {
            appRoot._carryOutRemoteAction(requestId, function(answer) {
                appRoot.reopenClosedTabById(closedId, answer)
            })
        }
        function onClosedTabDeleteRequested(requestId, closedId) {
            appRoot._carryOutRemoteAction(requestId, function(answer) {
                appRoot.deleteClosedTabById(closedId, answer)
            })
        }
        function onTabActionRequested(requestId, requester, target, tabId, facts, paneIds, action, timeoutMs, args) {
            appRoot.carryOutTabAction(requestId, target, tabId, facts, paneIds, action, args)
        }
        function onTabLinked(from, to) {
            appRoot.dashboardLink({ from: from, to: to })
        }
        function onPaneArrangeRequested(requestId, op, paneSessionId, otherSessionId, expectedTabId, percent, axis) {
            appRoot.arrangePanesForAgent(requestId, op, paneSessionId, otherSessionId, expectedTabId, percent, axis)
        }
        function onProfileRequested(requestId, op, scope, tabId, paneId, paneIds, name, other, settings) {
            appRoot.answerProfileRequest(requestId, op, scope, tabId, paneId, paneIds, name, other, settings)
        }
        function onBrowserRequested(requestId, requester, browserId, action, timeoutMs, args) {
            appRoot.carryOutBrowserRequest(requestId, requester, browserId, action, timeoutMs, args)
        }
        // A turn hooks report, which tells Simulator Sharing a borrower is done.
        function onSessionTurn(sessionId, busy) {
            SimulatorSharing.noteTurn(appRoot._simulatorSharing(), sessionId, busy)
        }
        // A remote client's open, navigate or close of a browser pane
        // (RemoteBrowser.carryOut), answered exactly once.
        function onRemoteBrowserRequested(requestId, action, sessionId, browserId, url) {
            appRoot._carryOutRemoteAction(requestId, function(answer) {
                RemoteBrowser.carryOut({ action: action, sessionId: sessionId, browserId: browserId, url: url },
                                       appRoot._remoteBrowserEnv(), answer)
            })
        }
        // A remote client's change to the bookmarks (RemoteBrowsing.carryOut),
        // answered exactly once.
        function onRemoteBrowsingRequested(requestId, op, id, folderId, index, text, url) {
            appRoot._carryOutRemoteAction(requestId, function(answer) {
                RemoteBrowsing.carryOut({ op: op, id: id, folderId: folderId, index: index, text: text, url: url },
                                        browsingStore, { publish: function() { appRoot._publishBrowsingData() } },
                                        answer)
            })
        }
        // CHAT_FEED_GONE (local_protocol.h), as ChatFeed tells it.
        readonly property int _chatFeedGone: 5
        // A remote client opened a pane's chat, or opened it again, closed it,
        // or asks for something in it (TerminalContainer.openChatFeed, ChatFeed).
        function onChatOpenRequested(sessionId, json) {
            var terminal = appRoot._terminalOfSession(sessionId)
            var options = appRoot._chatArgs(json)
            if (terminal && options) terminal.openChatFeed(options.earlier)
            else sessionManager.publishChatFeed(sessionId, _chatFeedGone, 0, 0, '{"reason":"unavailable"}')
        }
        function onChatCloseRequested(sessionId) {
            var terminal = appRoot._terminalOfSession(sessionId)
            if (terminal) terminal.closeChatFeed()
        }
        function onChatActionRequested(requestId, sessionId, action, json) {
            appRoot._carryOutRemoteAction(requestId, function(answer) {
                var terminal = appRoot._terminalOfSession(sessionId)
                var args = appRoot._chatArgs(json)
                if (!terminal || !terminal.chatFeed) answer("gone")
                else if (!args) answer("failed")
                else terminal.chatFeed.carryOut(action, args, answer)
            })
        }
        // The daemon resets each session's auto_answer_enabled to false on a
        // fresh connection, so re-push the whole policy tree on reconnect.
        function onDaemonReconnected() {
            appRoot.refreshAllAutoAnswer()
        }
        // Every connection, the first one included, has heard nothing of
        // Recently Closed, the web settings, the browser panes or the history
        // and bookmarks: each list goes even when empty, as only the app that
        // sent one is asked to carry out a remote client's request. Each
        // window's tabs publish their panes' AI sessions themselves
        // (TerminalTabs).
        function onDaemonConnected() {
            // The daemon sends the turns under way again, after this.
            if (appRoot._sharing) SimulatorSharing.forgetTurns(appRoot._sharing)
            appRoot._publishClosedTabs()
            appRoot._publishWebSettings()
            appRoot._publishBrowserPanes()
            appRoot._publishBrowsingData()
        }
        function onSessionsListed(sessions) {
            _daemonQueryTimeout.stop()
            if (!_savedState) return
            var aliveCount = 0
            for (var i = 0; i < sessions.length; i++) {
                if (sessions[i].alive && !sessions[i].hasClient)
                    aliveCount++
            }
            if (aliveCount > 0) {
                _showRestoreDialog()
            } else {
                // No alive sessions — restore layout with fresh shells
                _performRestore()
            }
        }
    }

    function _showRestoreDialog() {
        var totalTabs = 0
        for (var w = 0; w < _savedState.windows.length; w++) {
            totalTabs += _savedState.windows[w].tabs ? _savedState.windows[w].tabs.length : 0
        }
        restoreDialogLoader.active = true
        restoreDialogLoader.item.windowCount = _savedState.windows.length
        restoreDialogLoader.item.tabCount = totalTabs
        restoreDialogLoader.item.show()
    }

    property Loader restoreDialogLoader: Loader {
        active: false
        sourceComponent: RestoreSessionDialog {
            onRestoreRequested: {
                restoreDialogLoader.active = false
                _restoreAfterDialogTimer.start()
            }
            onDiscardRequested: {
                restoreDialogLoader.active = false
                // Closed by a quit -- an install replacing the app quits it
                // too -- not by the person: the layout and its sessions stay
                // for the next launch, which asks again.
                if (_isQuitting) return
                _discardAndStartFresh()
            }
            onAlwaysRestoreRequested: {
                appSettings.autoRestoreSessions = true
                restoreDialogLoader.active = false
                _restoreAfterDialogTimer.start()
            }
        }
    }

    property Timer _restoreAfterDialogTimer: Timer {
        interval: 50
        repeat: false
        onTriggered: {
            if (!_savedState) return
            _performRestore()
        }
    }

    property SettingsWindow settingsWindow: SettingsWindow {
        visible: false
        remoteAccessBackend: appRoot.remoteAccessBackendRef
    }

    // An AI tool asking for one of the person's tabs: it shows itself when an
    // ask comes, and is not modal (see HandoverDialog.qml).
    property HandoverDialog handoverDialog: HandoverDialog {
        backend: sessionManager
        chrome: windowChrome
        appQuitting: appRoot._isQuitting
    }

    property AboutDialog aboutDialog: AboutDialog {
        visible: false
    }

    property TabCarry tabCarry: TabCarry { }

    property Component windowComponent: Component {
        TerminalWindow { }
    }

    // Made here, not in the window whose tab it is: see TabPane.
    property Component tabPaneComponent: Component {
        TabPane { }
    }

    function _updateDockBadge() {
        var total = 0
        for (var i = 0; i < windows.length; i++)
            total += windows[i].badgeCount
        if (typeof badgeHelper !== "undefined")
            badgeHelper.updateBadge(total)
    }

    // Re-push the effective auto-answer policy for every tab of every window.
    // Fired on a global-setting change (each inherit tab re-resolves) and on
    // daemon reconnect (the daemon resets every session to OFF, so a re-push is
    // mandatory). This is a GLOBAL app setting — never routed via profileSettings.
    function refreshAllAutoAnswer() {
        for (var i = 0; i < windows.length; i++) {
            if (windows[i])
                windows[i].refreshAllAutoAnswer()
        }
    }

    // Editing the trigger-phrase list is a GLOBAL action: re-seed every open
    // session in every window, not just tabs opened afterwards.
    function refreshAllAutoAnswerPhrases() {
        for (var i = 0; i < windows.length; i++) {
            if (windows[i])
                windows[i].refreshAllAutoAnswerPhrases()
        }
    }

    property Connections _autoAnswerSettingConn: Connections {
        target: appSettings
        function onAutoAnswerPermissionsChanged() {
            appRoot.refreshAllAutoAnswer()
        }
        // Order against ApplicationSettings' own push into the matcher is NOT
        // guaranteed (both hang off this one signal) and does not need to be: a
        // session's enabled set is only a set of ids, and a phrase the matcher
        // does not yet know simply cannot match. Whichever runs second, the next
        // scan -- debounced by 400ms -- sees a consistent pair.
        function onAutoAnswerPhrasesChanged() {
            appRoot.refreshAllAutoAnswerPhrases()
        }
        function onOrchestratorPaneLimitChanged() {
            _orchestratorLimitTimer.restart()
        }
        function onOrchestratorRuleSetsChanged() {
            if (_orchestratorSetsTold.length > 0) _tellOrchestratorRules()
        }
    }

    // Every Orchestrator told a new limit on its panes, once: when the slider
    // in Settings > AI has rested, and not the one the settings load with.
    property int _orchestratorLimitTold: 0
    property Timer _orchestratorLimitTimer: Timer {
        interval: 2000
        onTriggered: {
            if (_orchestratorLimitTold === appSettings.orchestratorPaneLimit) return
            _orchestratorLimitTold = appSettings.orchestratorPaneLimit
            for (var i = 0; i < windows.length; i++)
                windows[i].tellOrchestrators(function() { return Orchestrator.limited(_orchestratorLimitTold) })
        }
    }
    // Each Orchestrator whose rules were edited in Settings > AI, or whose set
    // was deleted there, is told the ones it has instead.
    // _orchestratorSetsTold: the sets as they were last told.
    property var _orchestratorSetsTold: []
    function _tellOrchestratorRules() {
        var before = _orchestratorSetsTold, now = appSettings.orchestratorRuleSets
        _orchestratorSetsTold = now
        if (before.length === 0) return   // the ones the settings load with
        for (var i = 0; i < windows.length; i++)
            windows[i].tellOrchestrators(function(id) {
                var set = Orchestrator.setOf(now, id)
                return set.rules === Orchestrator.setOf(before, id).rules ? ""
                    : Orchestrator.asMessage(Orchestrator.changed(appSettings.orchestratorPaneLimit, set))
            })
    }

    function getProfileList() {
        var result = []
        for (var i = 0; i < appSettings.profilesList.count; i++) {
            var p = appSettings.profilesList.get(i)
            if (p.obj_string !== "")
                result.push({"name": p.text, "profileString": p.obj_string})
        }
        return result
    }

    /// The window showing the tab with this daemon session id, or null.
    function findWindowBySessionId(sessionId) {
        for (var i = 0; i < windows.length; i++) {
            if (windows[i].hasSession(sessionId))
                return windows[i]
        }
        return null
    }

    /// Whether the pane running `sessionId` is its tab's Orchestrator
    /// (TerminalTabs.orchestratorOf).
    function isOrchestrator(sessionId) {
        var found = dashboardLeaf(sessionId)
        return !!found && found.leaf.orchestratorSetBy !== ""
    }

    /// Whether the AI tool in that pane may close panes at all: every one while
    /// Settings > AI lets AI tools close tabs, and an Orchestrator the person
    /// set also while it does not. An Orchestrator closes only what it opened
    /// itself, which is asked besides (isOrchestrator). Not one an AI tool set,
    /// or any could let itself close with set_orchestrator.
    function aiMayClose(sessionId) {
        if (appSettings.aiMayCloseTabs) return true
        var found = dashboardLeaf(sessionId)
        return !!found && found.leaf.orchestratorSetBy === "person"
    }

    /// Whether that pane's AI tool is an Orchestrator with as many panes open
    /// as Settings > AI lets it have, those it opened itself and still has in
    /// any window (TerminalTabs.openedByTool): it opens no more.
    function orchestratorAtLimit(sessionId) {
        var limit = appSettings.orchestratorPaneLimit
        if (limit <= 0 || !isOrchestrator(sessionId)) return false
        var count = 0
        for (var w = 0; w < windows.length; w++)
            if (windows[w]) count += windows[w].panesOpenedByTool(sessionId)
        return count >= limit
    }

    /// The AI tool that holds a browser or simulator pane whose openedBy is
    /// `sessionId`, as its header's and its card's marker name it:
    /// { title } of the tab its session runs in. Null while no tab runs it:
    /// the pane is the person's then, as the browser and simulator tools
    /// count it (BrowserTools' and SimulatorTools' carryOut). Read in
    /// bindings: the windows, their tabs, panes and session ids it reads are
    /// followed.
    function paneHolder(sessionId) {
        if (!sessionId) return null
        for (var w = 0; w < windows.length; w++) {
            var win = windows[w]
            // A window that is going reads as null.
            if (!win || win.tabIdOfSession(sessionId) === null) continue
            var asker = win.askerOfSession(sessionId)
            return { title: asker ? asker.title : "" }
        }
        return null
    }

    /// The person takes `page`, a browser, simulator, Android or file pane's,
    /// back from the AI tool it is handed to: that tool's session is refused it
    /// from now on. Saved now rather than by the periodic save: a crash before
    /// that would bring the pane back as the tool's.
    function takeBackPage(page) {
        if (page.openedBy === "") return
        page.openedBy = ""
        page.openedOrder = 0
        page.handedOver = false
        Qt.callLater(saveSessionState)
    }

    /// Open the tab an AI tool asked for, and tell the daemon what came of it.
    ///
    /// The answer is sent when the new tab HAS a daemon session id, not when the
    /// tab appears: the id is the whole point of the request, since it is how
    /// the caller writes that tab's note. When no id arrives in time, nothing is
    /// sent and the daemon tells the caller the outcome is unknown -- true, and
    /// better than a failure for a tab that is sitting there open. `tool`: as
    /// openPaneForAgent's.
    function openTabForAgent(requestId, originSessionId, folder, command, title, tool) {
        var target = findWindowBySessionId(originSessionId)
        if (!target) {
            // The tab that asked has closed, or belongs to no window of ours.
            sessionManager.answerTabOpen(requestId, sessionManager.tabOpenRefused(), "")
            return
        }
        if (orchestratorAtLimit(tool)) {
            sessionManager.answerTabOpen(requestId, sessionManager.tabOpenLimit(), "")
            return
        }
        var opening = target.openTabForAgent(folder, command, title, function(sessionId, gone, tabId) {
            if (sessionId)
                sessionManager.answerTabOpen(requestId, sessionManager.tabOpenOk(), sessionId, tabId || "")
            else if (gone)
                sessionManager.answerTabOpen(requestId, sessionManager.tabOpenFailed(), "")
            // Otherwise say nothing: the tab is open, it simply has no name yet.
        })
        if (!opening)
            sessionManager.answerTabOpen(requestId, sessionManager.tabOpenFailed(), "")
    }

    /// Open the pane an AI tool asked for beside the pane running
    /// `paneSessionId`, or where `place` says (TerminalTabs._spotForAgent), and
    /// tell the daemon what came of it, as for a tab: once the new pane has a
    /// session id, or nothing when none came in time. `expectedTabId`: the tab
    /// the daemon judged the split in, checked when the split is carried out
    /// (TerminalTabs.splitPaneForAgent), or empty. `tool`: that tool's session,
    /// or empty from a daemon that does not say it.
    function openPaneForAgent(requestId, paneSessionId, place, folder, command, name, expectedTabId, tool) {
        var target = findWindowBySessionId(paneSessionId)
        if (!target) {
            // That pane has closed, or belongs to no window of ours.
            sessionManager.answerPaneOpen(requestId, sessionManager.tabOpenRefused(), "", "")
            return
        }
        target.openPaneForAgent(paneSessionId, place, folder, command, name, function(outcome, sessionId, tabId) {
            if (outcome === "ok")
                sessionManager.answerPaneOpen(requestId, sessionManager.tabOpenOk(), sessionId, tabId)
            else if (outcome === "refused")
                sessionManager.answerPaneOpen(requestId, sessionManager.tabOpenRefused(), "", "")
            else if (outcome === "failed")
                sessionManager.answerPaneOpen(requestId, sessionManager.tabOpenFailed(), "", "")
            else if (outcome === "tab changed")
                sessionManager.answerPaneOpen(requestId, sessionManager.tabOpenTabChanged(), "", "")
            else if (outcome === "limit")
                sessionManager.answerPaneOpen(requestId, sessionManager.tabOpenLimit(), "", "")
            else if (outcome === "no room")
                sessionManager.answerPaneOpen(requestId, sessionManager.tabOpenNoRoom(), "", "")
            // "unknown": say nothing; the pane is open, it simply has no name yet.
        }, expectedTabId || "", tool || "")
    }

    /// Split the pane running `paneSessionId` for a remote client
    /// (MSG_PANE_SPLIT), the new pane below it or to its right. Nothing is
    /// answered: the new pane shows in the remote client's next session list,
    /// and a pane in no window of ours is simply not split.
    function splitPaneForRemote(paneSessionId, below) {
        var target = findWindowBySessionId(paneSessionId)
        if (target)
            target.splitPaneForRemote(paneSessionId, below)
    }

    function _terminalOfSession(sessionId) {
        var target = findWindowBySessionId(sessionId)
        return target ? target.terminalOfSession(sessionId) : null
    }
    // The JSON object a remote client's chat message has; null for no object.
    function _chatArgs(json) {
        try {
            var args = JSON.parse(json)
            return args && typeof args === "object" && !Array.isArray(args) ? args : null
        } catch (e) {
            return null
        }
    }

    /// The answer to the remote client's request `requestId`
    /// (sessionManager.answerRemoteAction): a function of an outcome that
    /// sends its status (_remoteActionStatus) the first time it is called,
    /// and nothing after.
    function _remoteActionAnswer(requestId) {
        var answered = false
        return function(outcome) {
            if (answered) return
            answered = true
            sessionManager.answerRemoteAction(requestId, _remoteActionStatus(outcome))
        }
    }

    /// The status a remote client is answered with for `outcome`, as the tabs
    /// and Recently Closed give one; "unknown", or any other, is not known.
    function _remoteActionStatus(outcome) {
        return outcome === "ok" ? sessionManager.remoteActionOk()
             : outcome === "gone" ? sessionManager.remoteActionGone()
             : outcome === "busy" ? sessionManager.remoteActionBusy()
             : outcome === "ai running" ? sessionManager.remoteActionAiRunning()
             : outcome === "not at prompt" ? sessionManager.remoteActionNotAtPrompt()
             : outcome === "line waiting" ? sessionManager.remoteActionLineWaiting()
             : outcome === "failed" ? sessionManager.remoteActionFailed()
             : sessionManager.remoteActionUnknown()
    }

    /// Carry out the remote client's request `requestId` by act(answer), with
    /// answer(outcome) to answer it, once (_remoteActionAnswer). One whose
    /// handling throws is answered "unknown" at once, rather than at the
    /// daemon's deadline, and the error still reported.
    function _carryOutRemoteAction(requestId, act) {
        var answer = _remoteActionAnswer(requestId)
        try {
            act(answer)
        } catch (e) {
            answer("unknown")
            throw e
        }
    }

    /// A remote client's Resume of the AI session `aiId` of the pane running
    /// `paneSessionId`, as `where` says, in that pane's window
    /// (TerminalTabs.resumeAiSessionForRemote): answer(outcome) once, "gone"
    /// when no window has that pane.
    function resumeAiSessionForRemote(paneSessionId, where, aiId, answer) {
        var target = findWindowBySessionId(paneSessionId)
        if (!target) {
            answer("gone")
            return
        }
        target.resumeAiSessionForRemote(paneSessionId, where, aiId, answer)
    }

    /// A remote client's answer to the question of the pane running
    /// `paneSessionId` about its new AI session `aiId`
    /// (TerminalTabs.answerAiSessionChangeForRemote): "ok" when taken, then
    /// the Mac's alert asking it closes (aiSessionChangeGone), else "gone".
    function answerAiSessionChangeForRemote(paneSessionId, update, aiId, answer) {
        var target = findWindowBySessionId(paneSessionId)
        answer(target && target.answerAiSessionChangeForRemote(paneSessionId, update, aiId) ? "ok" : "gone")
    }

    /// Swap two panes of a tab, turn a pane's split, or move a divider, for an
    /// AI tool (PROTOCOL.md section 13), and answer the daemon exactly once. A
    /// pane in no window is refused, and two panes in two windows are in two
    /// tabs; the window checks the rest as it carries it out
    /// (TerminalTabs.arrangePanesForAgent). Every pane of the tab has sent its
    /// META, on the same socket, before the answer goes.
    function arrangePanesForAgent(requestId, op, paneSessionId, otherSessionId, expectedTabId, percent, axis) {
        var target = findWindowBySessionId(paneSessionId)
        var other = op === "swap" ? findWindowBySessionId(otherSessionId) : target
        var outcome = (!target || !other) ? "refused"
                    : (other !== target) ? "tab changed"
                    : target.arrangePanesForAgent(op, paneSessionId, otherSessionId, expectedTabId || "",
                                                  percent, axis || "")
        var status = outcome === "ok" ? sessionManager.paneArrangeOk()
                   : outcome === "not split" ? sessionManager.paneArrangeNotSplit()
                   : outcome === "tab changed" ? sessionManager.paneArrangeTabChanged()
                   : sessionManager.paneArrangeRefused()
        sessionManager.answerPaneArrange(requestId, status)
    }

    /// An AI tool's action in a browser pane (MSG_BROWSER_REQ): decided by
    /// BrowserTools.carryOut and answered exactly once (BrowserTools.answerOnce),
    /// also when the pane closes while its page is at it. A simulator pane's
    /// actions come the same way (SIMULATOR_*), and SimulatorTools.carryOut
    /// decides them; a file pane's too (FILE_*), FileTools.carryOut; and
    /// those on a tab of such panes alone, which the daemon does not know
    /// (PANE_TAB_*), PaneTabs.carryOut. One whose handling throws is answered
    /// at once, rather than at the daemon's deadline, and the error still
    /// reported.
    function carryOutBrowserRequest(requestId, requester, browserId, action, timeoutMs, args) {
        // The pane a Dashboard in sight shows it going into, and its answer
        // coming out of.
        var shownIn = "", env = null
        var answer = BrowserTools.answerOnce(function(status, result) {
            sessionManager.answerBrowser(requestId, status, result)
            if (shownIn !== "") {
                dashboardHelperAt[shownIn] = Date.now()
                dashboardEvent({ id: shownIn, d: "o", text: status === env.statuses.ok ? "done" : "not done" })
            }
        })
        var simulator = SimulatorTools.isAction(sessionManager.simulatorActions(), action)
        var file = !simulator && FileTools.isAction(sessionManager.fileActions(), action)
        var paneTab = !simulator && !file && PaneTabs.isAction(sessionManager.paneTabActions(), action)
        env = simulator ? _simulatorEnv(answer, requester) : file ? _fileEnv(answer, requester)
                : paneTab ? _paneTabEnv(answer, requester) : _browserEnv(answer, requester)
        // Whether it may close is judged as it closes, not before a wait for a
        // tab or pane being added (waitForAppend): meanwhile the person can end
        // the Orchestrator, take the pane back or turn the switch off.
        if (action === env.actions.close && windows.some(function(w) {
            return w.waitForAppend(function() {
                carryOutBrowserRequest(requestId, requester, browserId, action, timeoutMs, args)
            })
        })) return
        var req = { requester: requester, browserId: browserId || "", action: action, timeoutMs: timeoutMs,
                    args: args || {} }
        var actionName = dashboardsShown > 0 && !paneTab ? _actionName(env.actions, action) : ""
        if (actionName !== "" && _dashboardPanelessActions.indexOf(actionName) < 0) {
            shownIn = _dashboardHelperOf(simulator ? SimulatorTools : file ? FileTools : BrowserTools, env,
                                         requester, req.browserId)
            if (shownIn !== "") {
                dashboardHelperAt[shownIn] = Date.now()
                dashboardEvent({ id: shownIn, d: "i", text: actionName })
            }
        }
        try {
            if (simulator) SimulatorTools.carryOut(req, env)
            else if (file) FileTools.carryOut(req, env)
            else if (paneTab) PaneTabs.carryOut(req, env)
            else BrowserTools.carryOut(req, env)
        } catch (e) {
            answer(env.statuses.failed, { error: "CRT Plus could not carry that out" })
            throw e
        }
    }

    // How many browser panes AI tools have opened: the order of the next.
    property int _browserPanesOpened: 0
    // The person's hand-over asks for browser panes (BrowserTools' env.asks):
    // those waiting, by ask id, and the no's that still stand.
    property var _browserAsks: ({ waiting: {}, denials: [], count: 0 })

    /// What BrowserTools.carryOut reads and does (its env, as described
    /// there): every window's browser panes, the tab a session runs in, a
    /// split with a new page, a link opened as a click in a terminal opens
    /// it, a pane closed as an AI tool's close of one, the person's hand-over
    /// dialog, and the Settings > AI switches that allow them, as they are for
    /// the AI tool of session `requester`.
    function _browserEnv(answer, requester) {
        return {
            actions: sessionManager.browserActions(),
            statuses: sessionManager.browserStatuses(),
            answer: answer,
            panes: function() {
                return _browserPanes().map(function(p) { return BrowserTools.paneOf(p.page, p.tabId) })
            },
            tabOf: function(sessionId) {
                for (var w = 0; w < windows.length; w++) {
                    var tabId = windows[w].tabIdOfSession(sessionId)
                    if (tabId !== null) return tabId
                }
                return null
            },
            open: function(paneSessionId, place, url, openedBy, done) {
                var target = findWindowBySessionId(paneSessionId)
                if (!target) {
                    done("no pane", null)
                    return
                }
                target.openBrowserForAgent(paneSessionId, place, url, openedBy, ++_browserPanesOpened,
                                           function(outcome, page, tabId) {
                    done(outcome, page ? BrowserTools.paneOf(page, tabId) : null)
                })
            },
            opensLinks: appSettings.browserOpensLinks,
            link: function(paneSessionId, url, deadline, done) {
                var target = findWindowBySessionId(paneSessionId)
                if (!target) {
                    done("no pane")
                    return
                }
                target.openLinkForAgent(paneSessionId, url, deadline, done)
            },
            isOrchestrator: isOrchestrator,
            paneLimit: appSettings.orchestratorPaneLimit,
            maySend: appSettings.aiMaySendToTabs,
            switchLabel: appSettings.aiSwitchLabel("aiMaySendToTabs"),
            mayClose: aiMayClose(requester),
            mayCloseAny: appSettings.aiMayCloseTabs && appSettings.aiMayCloseAnyTab,
            closeLabel: appSettings.aiSwitchLabel("aiMayCloseTabs"),
            closeAnyLabel: appSettings.aiSwitchLabel("aiMayCloseAnyTab"),
            close: function(page, done) {
                var found = _browserPanes().filter(function(p) { return p.page === page })[0]
                if (found) found.window.closeBrowserForAgent(page, done)
                else done("gone")
            },
            asker: function(sessionId) {
                for (var w = 0; w < windows.length; w++) {
                    var asker = windows[w].askerOfSession(sessionId)
                    if (asker) return asker
                }
                return null
            },
            show: function(ask) { handoverDialog.enqueue(ask) },
            drop: function(askId) { handoverDialog.drop(askId) },
            askLimits: sessionManager.browserAskLimits(),
            nextOrder: function() { return ++_browserPanesOpened },
            asks: _browserAsks
        }
    }

    // How many file panes AI tools have opened: the order of the next.
    property int _filePanesOpened: 0
    // The person's hand-over asks for file panes (FileTools' env.asks).
    property var _fileAsks: ({ waiting: {}, denials: [], count: 0 })

    /// Every window's file panes, in window, tab and pane order, as
    /// [{ file, tabId, window }] (TerminalTabs.filePanesWithTabs).
    function _filePanes() {
        var out = []
        for (var w = 0; w < windows.length; w++) {
            var found = windows[w].filePanesWithTabs()
            for (var i = 0; i < found.length; i++)
                out.push({ file: found[i].file, tabId: found[i].tabId, window: windows[w] })
        }
        return out
    }

    /// What FileTools.carryOut reads and does (its env, as described there):
    /// the browser panes' rules for asking and closing, with the switches
    /// that allow them (_browserEnv), and the file panes', a split or a tab
    /// with a new file pane and a close of one.
    function _fileEnv(answer, requester) {
        var env = _browserEnv(answer, requester)
        env.actions = sessionManager.fileActions()
        env.limits = sessionManager.fileLimits()
        env.panes = function() {
            return _filePanes().map(function(p) { return FileTools.paneOf(p.file, p.tabId) })
        }
        env.isFile = function(path) { return filePanes.isFile(path) }
        env.open = function(paneSessionId, place, path, line, openedBy, done) {
            var target = findWindowBySessionId(paneSessionId)
            if (!target) {
                done("no pane", null)
                return
            }
            target.openFileForAgent(paneSessionId, place, path, line, openedBy, ++_filePanesOpened,
                                    function(outcome, file, tabId) {
                done(outcome, file ? FileTools.paneOf(file, tabId) : null)
            })
        }
        // In the window of the pane running `paneSessionId`.
        env.openTab = function(paneSessionId, path, line, openedBy, done) {
            var target = findWindowBySessionId(paneSessionId)
            if (!target) {
                done("no pane", null)
                return
            }
            target.openFileTabForAgent(path, line, openedBy, ++_filePanesOpened, function(outcome, file, tabId) {
                done(outcome, file ? FileTools.paneOf(file, tabId) : null)
            })
        }
        env.close = function(file, discard, done) {
            var found = _filePanes().filter(function(p) { return p.file === file })[0]
            if (found) found.window.closeFileForAgent(file, discard, done)
            else done("gone")
        }
        env.nextOrder = function() { return ++_filePanesOpened }
        env.asks = _fileAsks
        return env
    }

    /// Every window's tabs of browser, simulator, Android or file panes
    /// alone (TerminalTabs.paneTabsForAgent), in window and tab order, each
    /// pane with its id, title and opener as the tools of its kind have them
    /// (FileTools', BrowserTools' and SimulatorTools' paneOf): for AI tools
    /// (_paneTabEnv). With `all`, every tab, a terminal pane with its session's
    /// id, its size and whether it is its tab's Orchestrator.
    function _paneTabs(all) {
        var out = []
        for (var w = 0; w < windows.length; w++) {
            var found = windows[w].paneTabsForAgent(all)
            for (var i = 0; i < found.length; i++) {
                var tab = found[i]
                tab.panes = tab.panes.map(function(p) {
                    if (p.kind === "terminal") {
                        var grid = p.item.grid()
                        return { kind: p.kind, id: p.item.sessionId || "", title: "", openedBy: "", item: p.item,
                                 columns: grid.columns, columnsInView: grid.inView, rows: grid.rows,
                                 orchestrator: p.orchestrator }
                    }
                    var pane = p.kind === "file" ? FileTools.paneOf(p.item, tab.tab)
                             : p.kind === "browser" ? BrowserTools.paneOf(p.item, tab.tab)
                             : SimulatorTools.paneOf(p.item, tab.tab)
                    return { kind: p.kind,
                             id: p.kind === "file" ? pane.file : p.kind === "browser" ? pane.browser : pane.simulator,
                             title: pane.title, openedBy: pane.openedBy || "", handedOver: pane.handedOver,
                             item: p.item }
                })
                out.push(tab)
            }
        }
        return out
    }

    /// What PaneTabs.carryOut reads and does (its env, as described there):
    /// the browser panes' switches for closing (_browserEnv), every window's
    /// tabs of panes alone, and such a tab shown, moved or its window resized as
    /// carryOutTabAction does it for a tab with sessions, or the tab closed.
    function _paneTabEnv(answer, requester) {
        var env = _browserEnv(answer, requester)
        env.actions = sessionManager.paneTabActions()
        env.tabValues = sessionManager.tabActionValues()
        env.tabs = function() { return _paneTabs(false) }
        env.allTabs = function() { return _paneTabs(true) }
        var windowOf = function(id) {
            for (var w = 0; w < windows.length; w++)
                if (windows[w].holdsTab(id)) return windows[w]
            return null
        }
        env.showTab = function(id) {
            var win = windowOf(id)
            return win ? win.showTabForAgent(id) : "gone"
        }
        env.resizeWindow = function(id, width, height) {
            var win = windowOf(id)
            return win ? win.resizeForAgent(width, height) : { outcome: "gone" }
        }
        env.moveTab = moveTabForAgent
        env.closeTab = function(id, items, done) {
            var win = windowOf(id)
            if (win) win.closePaneTabForAgent(id, items, done)
            else done("gone")
        }
        env.orchestratorRules = function(sessionId) {
            if (!isOrchestrator(sessionId)) return ""
            var leaf = dashboardLeaf(sessionId).leaf
            return Orchestrator.begins(leaf.orchestratorSetBy, appSettings.orchestratorPaneLimit,
                                       Orchestrator.setOf(appSettings.orchestratorRuleSets, leaf.orchestratorRules))
        }
        env.terminalPane = function(sessionId) {
            var found = dashboardLeaf(sessionId)
            if (!found || !found.leaf.terminal) return null
            var lead = found.tabs.orchestratorOf(found.leaf._rootPane())
            return { setBy: found.leaf.orchestratorSetBy, tabSetBy: lead ? lead.orchestratorSetBy : "",
                     holder: sessionManager.handoverOwners[sessionId] || "", aiRunning: found.leaf.terminal.aiRunning }
        }
        env.setOrchestrator = function(sessionId, by) {
            var found = dashboardLeaf(sessionId)
            found.tabs.setOrchestrator(found.leaf, by)
        }
        return env
    }

    // How many simulator panes AI tools have opened: the order of the next.
    property int _simulatorPanesOpened: 0
    // The person's hand-over asks for simulator panes (SimulatorTools' env.asks).
    property var _simulatorAsks: ({ waiting: {}, denials: [], count: 0 })

    /// Every window's simulator panes, Android panes among them, in window,
    /// tab and pane order, as [{ simulator, tabId, window }]
    /// (TerminalTabs.simulatorPanesWithTabs).
    function _simulatorPanes() {
        var out = []
        for (var w = 0; w < windows.length; w++) {
            var found = windows[w].simulatorPanesWithTabs()
            for (var i = 0; i < found.length; i++)
                out.push({ simulator: found[i].simulator, tabId: found[i].tabId, window: windows[w] })
        }
        return out
    }

    /// What SimulatorTools.carryOut reads and does (its env, as described
    /// there): the browser panes' rules for asking and closing, with the
    /// switches that allow them (_browserEnv), and the simulator panes', the
    /// devices there are, a split with a new simulator pane and a close of
    /// one; the same for Android panes and AVDs.
    function _simulatorEnv(answer, requester) {
        var env = _browserEnv(answer, requester)
        env.actions = sessionManager.simulatorActions()
        env.limits = sessionManager.simulatorLimits()
        env.panes = _simulatorPaneList
        env.devices = _lookUpSimulatorDevices
        env.lastDevice = appSettings.simulatorLastDevice
        env.androidDevices = _lookUpAndroidDevices
        env.androidLastDevice = appSettings.androidLastDevice
        env.openAndroid = _openAndroidPane
        env.isAndroidDevice = _isAndroidDevice
        env.open = _openSimulatorPane
        env.close = _closeSimulatorPane
        env.nextOrder = function() { return ++_simulatorPanesOpened }
        env.asks = _simulatorAsks
        env.sharing = _simulatorSharing()
        env.atPaneLimit = orchestratorAtLimit
        env.maySetAudioInput = appSettings.aiMaySetAudioInput
        env.audioInputLabel = appSettings.aiSwitchLabel("aiMaySetAudioInput")
        env.deviceControl = deviceControl
        // A device an AI tool sets or runs apps on is in use, as one it
        // touches is (simulatorComponent's _noteUse).
        env.noteDeviceUse = function(udid) { if (udid !== "") simulatorIdle.noteUse(udid) }
        env.idleShutdownMinutes = appSettings.simulatorIdleShutdownMinutes
        return env
    }

    /// Every simulator pane, Android panes among them, as
    /// SimulatorTools.paneOf gives it.
    function _simulatorPaneList() {
        return _simulatorPanes().map(function(p) { return SimulatorTools.paneOf(p.simulator, p.tabId) })
    }

    /// The simulator panes of simulated Apple devices alone, as
    /// _simulatorPaneList gives them: Simulator Sharing lends and borrows
    /// only those.
    function _appleSimulatorPaneList() {
        return _simulatorPaneList().filter(function(p) { return p.platform !== "android" })
    }

    /// Look the Android virtual devices up again, then done(devices, error)
    /// once with AndroidEmulators' devices and error.
    function _lookUpAndroidDevices(done) {
        var finished = function() {
            androidEmulators.devicesChanged.disconnect(finished)
            done(androidEmulators.devices, androidEmulators.error)
        }
        androidEmulators.devicesChanged.connect(finished)
        androidEmulators.refresh()
    }

    /// Whether an AVD looked up already (AndroidEmulators.devices) is named
    /// `name`, in any case: not looked up again, as it only words a refusal.
    function _isAndroidDevice(name) {
        var lower = String(name).toLowerCase()
        return androidEmulators.devices.some(function(d) { return d.name.toLowerCase() === lower })
    }

    /// Split the pane running `paneSessionId` with an Android pane showing
    /// AVD `avd`, opened by `openedBy`, as _openSimulatorPane splits it with
    /// a simulator pane, counted with those (_simulatorPanesOpened).
    function _openAndroidPane(paneSessionId, place, avd, openedBy, done) {
        var target = findWindowBySessionId(paneSessionId)
        if (!target) {
            done("no pane", null)
            return
        }
        target.openAndroidForAgent(paneSessionId, place, avd, openedBy, ++_simulatorPanesOpened,
                                   function(outcome, android, tabId) {
            done(outcome, android ? SimulatorTools.paneOf(android, tabId) : null)
        })
    }

    /// Look the simulated devices up again, then done(devices, error) once
    /// with SimulatorDevices' devices and error.
    function _lookUpSimulatorDevices(done) {
        var finished = function() {
            simulatorDevices.devicesChanged.disconnect(finished)
            done(simulatorDevices.devices, simulatorDevices.error)
        }
        simulatorDevices.devicesChanged.connect(finished)
        simulatorDevices.refresh()
    }

    /// Split the pane running `paneSessionId`, or as `place` says
    /// (TerminalTabs._spotForAgent), with a simulator pane showing `udid`,
    /// opened by `openedBy`; done(outcome, pane) once, the pane as
    /// SimulatorTools.paneOf gives it.
    function _openSimulatorPane(paneSessionId, place, udid, openedBy, done) {
        var target = findWindowBySessionId(paneSessionId)
        if (!target) {
            done("no pane", null)
            return
        }
        target.openSimulatorForAgent(paneSessionId, place, udid, openedBy, ++_simulatorPanesOpened,
                                     function(outcome, simulator, tabId) {
            done(outcome, simulator ? SimulatorTools.paneOf(simulator, tabId) : null)
        })
    }

    /// Close the simulator pane `simulator` as an AI tool's close does.
    function _closeSimulatorPane(simulator, done) {
        var found = _simulatorPanes().filter(function(p) { return p.simulator === simulator })[0]
        if (found) found.window.closeSimulatorForAgent(simulator, done)
        else done("gone")
    }

    // Simulator Sharing's state (SimulatorSharing.create): the devices AI tools
    // lend, borrow and wait for. Made when first wanted.
    property var _sharing: null
    function _simulatorSharing() {
        if (!_sharing) _sharing = SimulatorSharing.create(_sharingEnv())
        return _sharing
    }

    /// What SimulatorSharing reads and does (its env, as described there).
    function _sharingEnv() {
        return {
            now: function() { return Date.now() },
            supported: function() { return sessionManager.noticesSupported },
            notice: function(sessionId, text) { return sessionManager.sendCrtPlusNotice(sessionId, text) },
            panes: _appleSimulatorPaneList,
            devices: _lookUpSimulatorDevices,
            open: _openSimulatorPane,
            close: _closeSimulatorPane,
            show: function(ask) { handoverDialog.enqueue(ask) },
            drop: function(askId, outcome) { handoverDialog.drop(askId, outcome) },
            who: function(sessionId) {
                for (var w = 0; w < windows.length; w++) {
                    var found = windows[w].aiActivityOfSession(sessionId)
                    if (found) return found
                }
                return null
            },
            wake: function() { _sharingTimer.start() }
        }
    }

    // Moves Simulator Sharing on (SimulatorSharing.tick) while anything is
    // lent or waited for.
    property Timer _sharingTimer: Timer {
        interval: 1000
        repeat: true
        onTriggered: {
            if (appRoot._sharing) SimulatorSharing.tick(appRoot._sharing)
            if (!appRoot._sharing || SimulatorSharing.idle(appRoot._sharing)) stop()
        }
    }

    /// What RemoteBrowser.carryOut reads and does for a remote client: the
    /// windows' browser panes, a split with a new page, which is the
    /// person's, opening an address or the home page (about:blank when it has
    /// none remote clients are shown), and closing a pane as an AI tool's
    /// close does.
    function _remoteBrowserEnv() {
        return {
            tree: _paneTree,
            panes: function() { return _browserPanes() },
            home: function() {
                return sessionManager.remoteBrowserUrl(appSettings.webHomePage) !== "" ? appSettings.webHomePage
                                                                                       : "about:blank"
            },
            open: function(sessionId, url, done) {
                var target = findWindowBySessionId(sessionId)
                if (!target) {
                    done("no pane")
                    return
                }
                target.openBrowserForAgent(sessionId, "right", url, "", 0, function(outcome) { done(outcome) })
            },
            navigate: function(page, url) { page.openAddress(url) },
            close: function(pane, done) { pane.window.closeBrowserForAgent(pane.page, done) },
            publish: function() { _publishBrowserPanes() }
        }
    }

    /// An AI tool's action on a tab or a pane (MSG_TAB_ACTION_REQ): decided by
    /// TabActions.carryOut, carried out by the window holding the tab the way
    /// the person's own menu item does it, and answered exactly once. One whose
    /// handling throws is answered at once rather than at the daemon's deadline.
    function carryOutTabAction(requestId, target, tabId, facts, paneIds, action, args) {
        var values = sessionManager.tabActionValues()
        var ids = []
        for (var i = 0; i < (paneIds ? paneIds.length : 0); i++) ids.push(String(paneIds[i]))
        var req = { target: target || "", tabId: tabId || "", facts: facts, paneIds: ids, args: args }
        var windowOf = function(id) {
            for (var w = 0; w < windows.length; w++)
                if (windows[w].holdsTab(id)) return windows[w]
            return null
        }
        var env = {
            values: values,
            mayRenameAny: appSettings.aiMayRenameAny,
            switchLabel: appSettings.aiSwitchLabel("aiMayRenameAny"),
            renameTab: function(id, checkIds, name) {
                var win = windowOf(id)
                return win ? win.renameTabForAgent(id, checkIds, name) : "tab changed"
            },
            renamePane: function(id, pane, name) {
                var win = windowOf(id)
                return win ? win.renamePaneForAgent(id, pane, name) : "tab changed"
            },
            resizeWindow: function(id, width, height) {
                var win = windowOf(id)
                return win ? win.resizeForAgent(width, height) : { outcome: "gone" }
            },
            showTab: function(id) {
                var win = windowOf(id)
                return win ? win.showTabForAgent(id) : "gone"
            },
            moveTab: moveTabForAgent
        }
        var r
        try {
            r = TabActions.carryOut(action, req, env)
        } catch (e) {
            // The AI tool is told it failed; there is no one else to tell.
            r = { status: values.statuses.failed, result: { error: "CRT Plus could not carry that out" } }
        }
        sessionManager.answerTabAction(requestId, r.status, r.result)
    }

    /// An AI tool's profile request (MSG_PROFILE_REQ), once the daemon has
    /// checked the switch and that the target is the tool's: carried out by
    /// ProfileTools.carryOut and answered exactly once.
    function answerProfileRequest(requestId, op, scope, tabId, paneId, paneIds, name, other, settings) {
        var ids = []
        for (var i = 0; i < (paneIds ? paneIds.length : 0); i++) ids.push(String(paneIds[i]))
        var req = { scope: scope || "", tabId: tabId || "", paneId: paneId || "", paneIds: ids,
                    name: name || "", other: other || "", settings: settings || "" }
        var r
        try {
            r = ProfileTools.carryOut(op, req, _profileEnv())
        } catch (e) {
            r = { status: "refused", text: "CRT Plus could not carry that out" }
        }
        var status = r.status === "ok" ? sessionManager.profileOk()
                   : r.status === "tab changed" ? sessionManager.profileTabChanged()
                   : sessionManager.profileRefused()
        sessionManager.answerProfile(requestId, status, r.text)
    }

    /// What ProfileTools.carryOut reads and changes: the profile list and the
    /// Settings functions the Profiles tab uses, and the panes a target reaches.
    function _profileEnv() {
        return {
            profiles: function() {
                var rows = []
                for (var i = 0; i < appSettings.profilesList.count; i++) {
                    var row = appSettings.profilesList.get(i)
                    rows.push({ text: row.text, obj_string: row.obj_string, builtin: row.builtin })
                }
                return rows
            },
            defaultName: appSettings.defaultProfileName,
            mayChange: appSettings.aiMayChangeProfiles,
            switchLabel: appSettings.aiSwitchLabel("aiMayChangeProfiles"),
            target: function(tabId, paneId, scope, paneIds) {
                var t = _profileTarget(tabId, paneId, scope, paneIds)
                if (t.status) return t
                var looks = [], indices = []
                for (var i = 0; i < t.panes.length; i++) {
                    looks.push(t.panes[i].leaf.paneProfileSettings.composeProfileObject())
                    indices.push(t.panes[i].leaf.paneProfileSettings.currentProfileIndex)
                }
                return { count: t.panes.length, looks: looks, indices: indices,
                         shownLook: t.shown.paneProfileSettings.composeProfileObject(),
                         shownIndex: t.shown.paneProfileSettings.currentProfileIndex,
                         apply: function(newLooks, newIndices) { t.window.setPaneLooks(t.panes, newLooks, newIndices) } }
            },
            fonts: function() { return _listedFonts() },
            stringify: function(object) { return appSettings.stringify(object) },
            append: function(profileName, text) {
                appSettings.appendCustomProfile(profileName, text)
                appSettings.storeCustomProfiles()
            },
            update: function(index, text) { appSettings.updateProfileString(index, text) },
            rename: function(index, newName) { appSettings.renameProfile(index, newName) },
            remove: function(index) { return appSettings.removeCustomProfile(index) },
            setDefault: function(index) { appSettings.setDefaultProfile(index) }
        }
    }

    /// The panes a profile request's target reaches, in the window holding
    /// tab `tabId` (TerminalTabs.profileTarget), with that window; or the
    /// answer when there are none to reach.
    function _profileTarget(tabId, paneId, scope, paneIds) {
        for (var w = 0; w < windows.length; w++) {
            if (!windows[w].holdsTab(tabId)) continue
            var target = windows[w].profileTarget(tabId, paneId, scope, paneIds)
            if (target.outcome === "ok") {
                target.window = windows[w]
                return target
            }
            return target.outcome === "tab changed"
                ? { status: "tab changed", text: "that tab's panes changed since the request was checked; nothing changed" }
                : { status: "refused", text: "CRT Plus is rebuilding that window; nothing changed, ask again shortly" }
        }
        return { status: "tab changed", text: "that tab is gone; nothing changed" }
    }

    /// The fonts CRT Plus lists, for ProfileTools.mergeLook.
    function _listedFonts() {
        var model = appSettings.fontManager.fontList
        var fonts = []
        for (var i = 0; i < model.count; i++) {
            var font = model.get(i)
            fonts.push({ name: font.name, isSystemFont: font.isSystemFont, lowResolutionFont: font.lowResolutionFont })
        }
        return fonts
    }

    /// Every stored profile index, per window (TerminalTabs.profileHolders).
    function profileHolders() {
        var holders = []
        for (var i = 0; i < windows.length; i++) holders.push(windows[i].profileHolders())
        return holders
    }

    /// After profile row `removed` is deleted (ApplicationSettings.removeCustomProfile).
    function remapProfileIndices(removed) {
        for (var i = 0; i < windows.length; i++) windows[i].remapProfileIndices(removed)
    }

    /// Whether tabs are still to be rebuilt from a saved layout, which names
    /// each tab's profile by row (ApplicationSettings.profileRemovalProblem):
    /// a restore staged, its dialog up, or a window still rebuilding tabs.
    function restoreWaiting() {
        if (_savedState || restoreDialogLoader.active) return true
        for (var i = 0; i < windows.length; i++)
            if (windows[i]._restoreMode) return true
        return false
    }

    function findWindowById(windowId) {
        for (var i = 0; i < windows.length; i++) {
            if (windows[i].windowId === windowId)
                return windows[i]
        }
        return null
    }

    function _activateWindowAndFocus(win) {
        if (!win) return
        win.raise()
        win.requestActivate()
        Qt.callLater(function() {
            if (win.visible)
                win.focusActivePaneLater()
        })
    }

    function createWindow(profileString, workDir) {
        dashboardAwaits()
        return _createWindow(profileString, workDir, true)
    }

    /// A new window, brought to the front when `inFront`. Without it -- a
    /// window a remote client put back -- the window that has the keyboard
    /// gets it back once the new one is shown, and with the app in the
    /// background nothing is activated, which would bring the app forward.
    /// `commandLine`: the window for the launch's -e and --workdir
    /// (_openCommandLineWindow). `forTab`: the window for a tab of another
    /// (moveTab) or for the help (openHelp), which opens with none, at
    /// { x, y, width, height }.
    function _createWindow(profileString, workDir, inFront, commandLine, forTab) {
        var props = {}
        if (profileString && profileString !== "")
            props.defaultProfileString = profileString
        if (workDir && workDir !== "")
            props.initialWorkDir = workDir
        // At creation: the window's first shell starts while it is built.
        if (commandLine)
            props.commandLineWindow = true
        if (forTab)
            props.awaitsTab = true
        var win = windowComponent.createObject(appRoot, props)

        // Cascade position from the last window
        if (forTab) {
            _setGeometry(win, forTab)
        } else if (windows.length > 0) {
            var lastWin = windows[windows.length - 1]
            win.x = lastWin.x + 30
            win.y = lastWin.y + 30
        }

        // Looked for once the new window is built: its first shell starts in
        // a nested event loop, while the person can move to another window.
        var keyWindow = null
        for (var i = 0; !inFront && i < windows.length && !keyWindow; i++)
            if (windows[i].active) keyWindow = windows[i]
        win.badgeCountChanged.connect(_updateDockBadge)
        windows = windows.concat([win])
        win.visible = true
        if (forTab) _setGeometry(win, forTab)       // again: see _restoreWindow
        if (inFront)
            _activateWindowAndFocus(win)
        else if (keyWindow && windows.indexOf(keyWindow) !== -1 && Qt.application.state === Qt.ApplicationActive)
            _activateWindowAndFocus(keyWindow)
        return win
    }

    function _setGeometry(win, g) {
        win.x = g.x
        win.y = g.y
        win.width = g.width
        win.height = g.height
    }

    /// moveTab() for the person, a turn later: what they pressed or dropped
    /// goes with the tab. While a tab or pane is being added to either window,
    /// it waits for that.
    function moveTabForPerson(from, tabId, to, at, place) {
        var both = to ? [from, to] : [from]
        function move() {
            if (both.some(function(w) { return windows.indexOf(w) === -1 || w.waitForAppend(move) })) return
            moveTab(from, tabId, to, at, place, true)
        }
        Qt.callLater(move)
    }

    /// Puts the tab with id `tabId` of window `from` in window `to`, in row
    /// `at` (-1: the last), or, with no `to`, in a window of its own, whose top
    /// left corner goes to `place` ({ x, y }), or near `from`'s with none. Its
    /// panes go as they are, with all that runs in them (TerminalTabs.giveTab);
    /// `from` closes when that was its only tab, as nothing but a window: its
    /// tab is not closed. `inFront`: the tab is selected and its window in
    /// front; without it, for an AI tool, the person is asked nothing and keeps
    /// what they have in front: only with the tab they are in do they go along,
    /// or their next key would reach another tab's shell. The
    /// outcome: "ok"; "gone", the tab or a window no longer there;
    /// "alone", the window's only tab and no window to put it in; "busy", not
    /// now (TerminalTabs.canGiveTab); "kept", the window stays, for its note.
    function moveTab(from, tabId, to, at, place, inFront) {
        if (_isQuitting || windows.indexOf(from) === -1 || (to && windows.indexOf(to) === -1) || to === from)
            return "gone"
        var row = from.rowForTabUuid(tabId)
        if (row < 0) return "gone"
        var only = from.tabCount === 1
        if (only && !to) return "alone"
        if (!from.canGiveTab(row) || (to && !to.canTakeTab())) return "busy"
        if (only) {
            // Asked in a nested event loop: anything may have gone meanwhile.
            if (!from.confirmEmptied(inFront)) return "kept"
            if (windows.indexOf(from) === -1 || windows.indexOf(to) === -1) return "gone"
            row = from.rowForTabUuid(tabId)
            if (row < 0) return "gone"
            only = from.tabCount === 1
            if (!from.canGiveTab(row) || !to.canTakeTab()) return "busy"
            if (only) from.deleteOwnNote()
        }
        var follow = inFront || (from.isTabShown(row) && _keyboardIsIn(from))
        var target = to || _createWindow(from.defaultProfileString, "", follow, false, _newWindowPlace(from, place))
        var given = from.giveTab(row)
        target.takeTab(given, at, follow)
        from.tabGiven(given)
        if (follow) _activateWindowAndFocus(target)
        if (only) {
            _retargetClosedWindow(from.windowId, target.windowId)
            closeWindow(from, target)
        }
        // Both windows as they are now, should the app end before the next save.
        saveSessionState()
        return "ok"
    }

    /// moveTab() for an AI tool (TabActions.moveTab): tab `tabId` to the window
    /// of tab `besideId`, or with "" to one of its own, in place `position`
    /// counted from 1 (0: the last); in its own window it changes places
    /// there. Returns { outcome: "ok", windowTitle, index, tabs, emptied },
    /// `index` its row there, `tabs` how many that window has now and
    /// `emptied` whether the one it left closed. Other outcomes: moveTab's,
    /// "person busy", "no window" when none has tab `besideId`, and
    /// "there already".
    function moveTabForAgent(tabId, besideId, position) {
        var holder = function(id) { return windows.filter(function(w) { return w.holdsTab(id) })[0] || null }
        var from = holder(tabId), to = besideId === "" ? null : holder(besideId)
        if (!from) return { outcome: "gone" }
        if (besideId !== "" && !to) return { outcome: "no window" }
        if (windowChrome.personIsBusy()) return { outcome: "person busy" }
        var id = from.listedTabId(tabId), emptied = to !== from && from.tabCount === 1
        var outcome = to === from ? from.placeTabForAgent(id, position - 1)
                                  : moveTab(from, id, to, position - 1, null, false)
        if (outcome !== "ok") return { outcome: outcome }
        var win = holder(id)
        return { outcome: "ok", windowTitle: win.customWindowTitle, index: win.rowForTabUuid(id),
                 tabs: win.tabCount, emptied: emptied }
    }

    /// Help > CRT Plus Help and Keyboard Shortcuts in window `from`: the help
    /// at `topic`, a section or topic's id in it, or for "" from its start, in
    /// a window of its own. A window that shows it already comes to the front
    /// instead.
    function openHelp(from, topic) {
        for (var i = 0; i < windows.length; i++) {
            if (!windows[i].showHelpPane(topic)) continue
            _activateWindowAndFocus(windows[i])
            return
        }
        _createWindow(from.defaultProfileString, "", true, false, _helpWindowPlace(from)).openHelpTab(topic)
    }
    // Wide enough for the help's list of topics beside its text and pictures,
    // over the middle of `from`, whole on that screen.
    function _helpWindowPlace(from) {
        var width = 1280, height = 900 + windowChrome.titleBarHeight()
        return _wholeOnScreen({ x: from.x + (from.width - width) / 2, y: from.y + (from.height - height) / 2,
                                width: width, height: height },
                              Qt.point(from.x + from.width / 2, from.y + from.height / 2))
    }

    // As large as the window the tab is from, or as a new one when that one is
    // in full screen; whole on the screen it goes to, whose prompt would else
    // be below its edge.
    function _newWindowPlace(from, place) {
        var bar = windowChrome.titleBarHeight()
        var g = { x: place ? place.x : from.x + 30, y: place ? place.y : from.y + 30,
                  width: from.fullscreen ? 1024 : from.width, height: from.fullscreen ? 768 + bar : from.height }
        return _wholeOnScreen(g, Qt.point(g.x, g.y))
    }
    // The place `g` for a window, made to fit the screen `point` is on.
    function _wholeOnScreen(g, point) {
        var room = windowChrome.screenRoomAt(point)
        g.width = Math.min(g.width, room.width)
        g.height = Math.min(g.height, room.height)
        g.x = Math.max(room.x, Math.min(g.x, room.x + room.width - g.width))
        g.y = Math.max(room.y, Math.min(g.y, room.y + room.height - g.height))
        return g
    }

    /// A tab a remote client asks for.
    function createTabInWindow(windowId, workDir) {
        var target = findWindowById(windowId)
        if (!target)
            return
        target.addTabWithWorkDir(workDir || "")
    }

    function closeTabInWindow(windowId, tabIndex) {
        var target = findWindowById(windowId)
        if (!target || _holdsUnsavedFile(target, tabIndex))
            return
        // Remote: the client that asked has already confirmed with the user.
        target.closeTab(tabIndex, true)
    }

    /// Whether a file pane of window `win` has changes not saved: in its tab
    /// at `tabIndex`, or in any tab without it. A remote client's close that
    /// would throw them away is not carried out, as an AI tool's is not: the
    /// person there is shown no file pane, and confirmed only the tab's or the
    /// window's end. The client waits for no answer, and keeps listing them.
    function _holdsUnsavedFile(win, tabIndex) {
        return win.filePanesWithTabs().some(function(f) {
            return f.file.modified && (tabIndex === undefined || f.tabIndex === tabIndex)
        })
    }

    // Move ONE pane into its own tab, addressed by its daemon session id.
    function detachPaneInWindow(windowId, sessionId) {
        var target = findWindowById(windowId)
        if (!target)
            return
        target.detachPaneBySessionId(sessionId)
    }

    // Close ONE pane, addressed by its daemon session id. `fromDevice`: a
    // person asked on a paired device, not an AI tool. `expectedTabId`: the tab
    // the daemon judged the close in, or empty (see tabChangedFor). `tool`: the
    // AI tool's session, or empty from a daemon that does not say it.
    function closePaneInWindow(windowId, sessionId, fromDevice, expectedTabId, tool) {
        if (tabChangedFor(expectedTabId, sessionId)) {
            sessionManager.refuseCloseTabChanged(sessionId, false)
            return
        }
        var target = findWindowById(windowId)
        if (!target)
            return
        target.closePaneBySessionId(sessionId, fromDevice === true, tool)
    }

    // The whole tab that holds `sessionId`, however many panes it has;
    // `fromDevice`, `expectedTabId` and `tool` as closePaneInWindow's.
    function closeTabOfSession(windowId, sessionId, fromDevice, expectedTabId, tool) {
        if (tabChangedFor(expectedTabId, sessionId)) {
            sessionManager.refuseCloseTabChanged(sessionId, true)
            return
        }
        var target = findWindowById(windowId)
        if (!target)
            return
        target.closeTabBySessionId(sessionId, fromDevice === true, tool)
    }

    /// Whether a close the daemon judged in the tab `expectedTabId`
    /// (CAP2_APP_TAB_CHECK) would now land elsewhere: `sessionId` runs in a
    /// pane of another tab, in any window. Checked before anything of the
    /// app's own refuses the close, so such a close is never answered
    /// LAST_WINDOW. False with no tab to check (empty), and for a session in no
    /// tab at all: that close comes to what it always did.
    function tabChangedFor(expectedTabId, sessionId) {
        if (!expectedTabId || !sessionId) return false
        for (var i = 0; i < windows.length; i++) {
            var held = windows[i].tabIdOfSession(sessionId)
            if (held !== null) return held !== expectedTabId
        }
        return false
    }

    function closeWindowById(windowId) {
        var target = findWindowById(windowId)
        if (!target || _holdsUnsavedFile(target))
            return
        // Remote: confirmed on the client, so onClosing must not prompt here.
        target.closeFromRemote()
    }

    // Split the focused pane in the active window.
    // Called from the macOS dock menu; orientation is Qt.Vertical or Qt.Horizontal.
    function splitFocusedPane(orientation) {
        if (!activeTerminalWindow) return
        activeTerminalWindow.splitFocusedPane(orientation)
    }

    function renameActiveWindow() {
        if (!activeTerminalWindow) return
        activeTerminalWindow.renameWindow()
    }

    function resetActiveWindowTitle() {
        if (!activeTerminalWindow) return
        activeTerminalWindow.resetWindowTitle()
    }

    // ---- Folders opened from outside the app ----------------------------------
    //
    // A folder dropped on the Dock icon or opened with `open -a` (QEvent::FileOpen
    // in main.cpp) and Finder's Services (macutils.mm) open a window or a tab,
    // whose shell's CREATE makes the session daemon destroy every session no
    // client is attached to.
    // Until the launch has done what it does with the saved layout, the saved
    // shells are such sessions: no window has them while the daemon is asked
    // which are alive, while the restore dialog asks, or before Restore builds
    // the windows. A window opened then ended every saved shell.
    //
    // So these requests wait, in the order they came, until a fresh start has
    // opened its window (_startFresh) or a restore is done: every restored
    // window has attached its sessions, or the watchdog gave up waiting
    // (_flushDeferredShellStarts). Waiting for the whole restore, not only for
    // its windows' holds, also keeps a tab from being added to a window whose
    // saved tabs are still to come. A quit meanwhile drops them, as nobody
    // would see what they open.
    property bool _launchSettled: false
    property var _launchRequests: []

    /// Carry out `request` once the launch has settled (above), at once when it
    /// has.
    function _afterLaunchSettles(request) {
        if (_launchSettled) {
            request()
            return
        }
        _launchRequests = _launchRequests.concat([request])
    }

    /// The launch has settled. The requests that waited are carried out on a
    /// later turn: never inside a window's restore step or its destruction,
    /// where a restore ends (releaseShellCreation).
    function _settleLaunch() {
        Qt.callLater(_carryOutLaunchRequests)
    }

    function _carryOutLaunchRequests() {
        // One at a time: each opens a shell, whose CREATE waits in a nested
        // event loop, and a request arriving meanwhile goes behind the rest.
        while (_launchRequests.length > 0 && !_isQuitting) {
            var request = _launchRequests[0]
            _launchRequests = _launchRequests.slice(1)
            try { request() } catch (e) {}
        }
        _launchSettled = true
    }

    // Called from main.cpp for the Dock menu's New Window and New Window
    // with Profile, and a paired client's new window: a new window, once the
    // launch has settled.
    function createWindowWhenSettled(profileString, workDir) {
        _afterLaunchSettles(function() { appRoot.createWindow(profileString, workDir) })
    }

    // Called from main.cpp for a folder dropped on the Dock icon or opened
    // with `open -a`: a new window at it.
    function createWindowForOpenedFolder(workDir) {
        _afterLaunchSettles(function() { appRoot.createWindow("", workDir) })
    }

    // Called from main.cpp for a file dropped on the Dock icon, opened with
    // Finder's Open With, or as CRT Plus is its default app, or with
    // `open -a "CRT Plus"`: in a file pane, once the launch has settled. AppKit
    // hands over the files opened together at once, and Qt sends each as an
    // event of its own, in one turn: they are gathered here, and opened
    // together on the next turn (_openFilesFromOutside).
    property var _filesFromOutside: []
    function openFileFromOutside(path) {
        if (_filesFromOutside.indexOf(path) < 0)
            _filesFromOutside = _filesFromOutside.concat([path])
        Qt.callLater(_openFilesFromOutside)
    }

    // A file a file pane shows already: that pane, in front. The others go to
    // the window the person was last in, or to a new window at the first
    // one's folder when there is none (TerminalTabs.openFilesFromOutside).
    function _openFilesFromOutside() {
        var paths = _filesFromOutside
        _filesFromOutside = []
        if (paths.length === 0) return
        _afterLaunchSettles(function() {
            var fresh = []
            for (var i = 0; i < paths.length; i++) {
                var shown = false
                for (var j = 0; j < windows.length && !shown; j++) {
                    if (windows[j].showFilePane(paths[i])) {
                        _activateWindowAndFocus(windows[j])
                        shown = true
                    }
                }
                if (!shown) fresh.push(paths[i])
            }
            if (fresh.length === 0) return
            var target = appRoot.activeTerminalWindow
            if (!target && appRoot.windows.length > 0)
                target = appRoot.windows[appRoot.windows.length - 1]
            if (!target) {
                var slash = fresh[0].lastIndexOf("/")
                target = appRoot.createWindow("", slash > 0 ? fresh[0].substring(0, slash) : "/")
            }
            if (!target) return
            target.raise()
            target.requestActivate()
            // A new window's tab is made as it is shown: the files go in once it is.
            Qt.callLater(function() { if (appRoot.windows.indexOf(target) >= 0) target.openFilesFromOutside(fresh) })
        })
    }

    // Called from C++ AppEventFilter on QEvent::Quit, before markQuitting:
    // each file pane's file with changes not saved, in every window, asked
    // about (Save, Don't Save or Cancel). False when one was cancelled: the
    // quit is then called off.
    function confirmUnsavedFilesForQuit() {
        for (var i = 0; i < windows.length; i++) {
            var w = windows[i]
            if (w && !w.confirmUnsavedFiles()) return false
        }
        return true
    }

    // Called from Finder Services: "New CRT Plus at Folder"
    function createWindowAtFolder(workDir) {
        _afterLaunchSettles(function() {
            if (!appRoot._replaceFreshWindow(workDir))
                appRoot.createWindow("", workDir)
        })
    }

    // Called from Finder Services: "New CRT Plus Tab at Folder"
    function createTabInActiveWindow(workDir) {
        _afterLaunchSettles(function() {
            if (appRoot._replaceFreshWindow(workDir))
                return

            var target = appRoot.activeTerminalWindow
            if (!target && appRoot.windows.length > 0)
                target = appRoot.windows[appRoot.windows.length - 1]

            if (target) {
                target.addTabWithWorkDir(workDir)
            } else {
                appRoot.createWindow("", workDir)
            }
        })
    }

    // ---- Setting up AI tools --------------------------------------------------

    // The window a setup tab, or one changing Claude Code's rules for the tools,
    // is opening in, until that tab has a session id or is gone
    // (_openAIToolsTab); null when none is, and once that window has closed.
    property var _aiToolsSetupWindow: null

    /// The command that sets the AI tools up, as Settings > AI shows it and
    /// openAIToolsSetup runs it: with Claude Code's rules for the CRT Plus
    /// tools, or taking them out, as appSettings.aiClaudeToolsAllowed says.
    function aiToolsSetupCommand() {
        return "crtplus install-mcp" + (appSettings.aiClaudeToolsAllowed ? "" : " --no-allow-tools")
    }

    /// Set up the AI tools: a tab titled "AI Tools Setup" running
    /// aiToolsSetupCommand(), in front, in `win` or, with none named, in the
    /// terminal window the person was last in -- a new window when there is
    /// none -- and that window brought forward, over Settings as well. A tab,
    /// not a process of the app's own: the command looks for the tools on PATH,
    /// and an app opened from the Finder has a bare one, while a tab runs it
    /// through the person's login shell (TerminalTabs.shellPropsForCommand),
    /// which also leaves what it reported on screen above a prompt. Asked again
    /// while the tab asked for before is still being opened -- a double click
    /// -- it opens nothing: the two would run together, writing the same tools'
    /// settings files at once.
    function openAIToolsSetup(win) {
        if (_isQuitting || _aiToolsTabOpening()) return
        if (!_openAIToolsTab(win, aiToolsSetupCommand(), qsTr("AI Tools Setup")))
            nativeAlert.message(qsTr("AI tools not set up"),
                                qsTr("A tab cannot be opened while panes are being rearranged. Try again in a moment."))
    }

    // The switches in Settings > AI that change Claude Code's own settings, by
    // their names in appSettings: the crtplus command that does it, given "on" or
    // "off", which changes nothing else there, and its tab's title.
    readonly property var _claudeSettings: ({
        aiClaudeToolsAllowed: { command: "crtplus allow-tools", title: qsTr("Claude Code Permissions") },
        aiClaudeUsageShown: { command: "crtplus plan-usage", title: qsTr("Claude Code Plan Usage") }
    })

    /// Change Claude Code's settings as the switch `name` of _claudeSettings now
    /// stands: a tab that runs its command. A tab for the reasons
    /// openAIToolsSetup gives: its login shell has the CLAUDE_CONFIG_DIR the
    /// setup had, so the change lands in the settings the hooks are in, and
    /// what it did stays on screen. Called on a click of the switch; the tab
    /// opens a moment after the last click, going by where the switch ended
    /// up, so two clicks open one tab, and never while another such tab is
    /// still opening.
    function applyClaudeSetting(name) {
        if (_isQuitting) return
        if (_claudeSettingsClicked.indexOf(name) === -1) _claudeSettingsClicked.push(name)
        _claudeSettingsTimer.restart()
    }

    // The switches clicked whose tab has not been opened yet.
    property var _claudeSettingsClicked: []
    property Timer _claudeSettingsTimer: Timer {
        interval: 500
        onTriggered: {
            if (appRoot._isQuitting) return
            if (appRoot._aiToolsTabOpening()) {
                restart()
                return
            }
            var name = appRoot._claudeSettingsClicked.shift(), change = appRoot._claudeSettings[name], on = appSettings[name]
            if (appRoot._claudeSettingsClicked.length > 0) restart()
            if (!appRoot._openAIToolsTab(null, change.command + (on ? " on" : " off"), change.title)) {
                // Nothing was changed, so the switch goes back to say so.
                appSettings[name] = !on
                nativeAlert.message(qsTr("Claude Code's settings not changed"),
                                    qsTr("A tab cannot be opened while panes are being rearranged. Try again in a moment."))
            }
        }
    }

    /// Whether a tab of _openAIToolsTab is still being opened.
    function _aiToolsTabOpening() {
        return !!_aiToolsSetupWindow && windows.indexOf(_aiToolsSetupWindow) !== -1
    }

    /// Open a tab titled `title` running `command` in front, where and as
    /// openAIToolsSetup describes. False when that window could not open one,
    /// and nothing was opened.
    function _openAIToolsTab(win, command, title) {
        if (!win || windows.indexOf(win) === -1) win = activeTerminalWindow
        if (!win || windows.indexOf(win) === -1) win = windows.length > 0 ? windows[windows.length - 1] : null
        if (!win) win = createWindow()
        _activateWindowAndFocus(win)
        _aiToolsSetupWindow = win
        var opening = win.openTabForAgent("", command, title, function() {
            if (appRoot._aiToolsSetupWindow === win) appRoot._aiToolsSetupWindow = null
        }, true)
        if (!opening) _aiToolsSetupWindow = null
        return opening
    }

    /// Ask whether to set the AI tools up now (openAIToolsSetup), once: never
    /// again, whichever the answer (aiToolsSetupOffered). Looked for by
    /// _aiToolsSetupOfferTimer from when the settings are loaded, and asked
    /// only once the app has started: a terminal window to open the tab in, no
    /// restore staged or asked about and no window being rebuilt
    /// (restoreWaiting), none adding a tab or being put back (_canReopenNow),
    /// the app in front and no other question up -- an AI tool's ask for a
    /// tab, or an alert, which ask() does not show over. Until then it looks
    /// again; an app quit before that asks at its next launch.
    function _offerAIToolsSetup() {
        if (appSettings.aiToolsSetupOffered || _isQuitting) {
            _aiToolsSetupOfferTimer.stop()
            return
        }
        if (windows.length === 0 || restoreWaiting() || !_canReopenNow()
                || Qt.application.state !== Qt.ApplicationActive || handoverDialog.visible)
            return
        // Stopped while the question is up: the alert runs a nested event
        // loop, and this timer would fire in it.
        _aiToolsSetupOfferTimer.stop()
        var answer = nativeAlert.ask(qsTr("Set up AI tools?"),
                                     qsTr("Claude Code, Codex, Copilot CLI, Gemini CLI and Antigravity CLI running in a CRT Plus tab can read and write the notes of their tab and window, and open other tabs to run tasks in.")
                                     + (appSettings.aiClaudeToolsAllowed
                                        ? "\n\n" + qsTr("Claude Code may then read your tabs, write notes, pass messages between tabs, and name and arrange tabs without asking you. It asks before it opens or closes a tab, types in one, saves a file or clicks in a web page, unless its own settings allow that. A switch in Settings > AI makes it ask every time.")
                                        : "")
                                     + "\n\n" + qsTr("Set Up Now opens a tab that sets up the ones it finds on this Mac. To do it later, click Set Up AI Tools in Settings > AI."),
                                     qsTr("Set Up Now"), qsTr("Not Now"))
        if (answer < 0) {
            // Not shown, as another alert was up, or closed unanswered: asked
            // again later.
            if (!_isQuitting) _aiToolsSetupOfferTimer.start()
            return
        }
        appSettings.aiToolsSetupOffered = true
        if (answer === 1) openAIToolsSetup()
    }

    // Started once the settings are loaded, unless it was asked before.
    property Timer _aiToolsSetupOfferTimer: Timer {
        interval: 1500; repeat: true
        onTriggered: appRoot._offerAIToolsSetup()
    }

    /// The quit under way opens the app again (AppEventFilter). Cleared when
    /// the person cancels that quit.
    property bool restartAfterQuit: false

    // The CoreSimulator version seen at the last look, and the one the person
    // was asked about: asked once for each update.
    property string _xcodeUpdateSeen: ""
    property string _xcodeUpdateAsked: ""
    // The question is up: its nested event loop would fire the timer.
    property bool _xcodeUpdateAsking: false

    /// After an Xcode update, asks to restart CRT Plus, which its simulator
    /// panes need (SimulatorDevices.replacedBy). Once two looks in a row find
    /// the same version, as the installer may still be at work at the first,
    /// and under _offerAIToolsSetup()'s conditions.
    function _offerRestartForXcode() {
        var version = simulatorDevices.replacedBy()
        var settled = version !== "" && version === _xcodeUpdateSeen
        _xcodeUpdateSeen = version
        if (!settled || version === _xcodeUpdateAsked || _isQuitting || windows.length === 0
                || restoreWaiting() || !_canReopenNow() || handoverDialog.visible)
            return
        _xcodeUpdateAsking = true
        var answer = nativeAlert.ask(qsTr("Xcode was updated"),
                                     qsTr("CRT Plus needs to restart before its simulator panes work again. They may show an error until then.")
                                     + "\n\n" + qsTr("Your terminal sessions keep running and come back when CRT Plus reopens."),
                                     qsTr("Restart CRT Plus"), qsTr("Later"))
        _xcodeUpdateAsking = false
        if (_isQuitting) return
        if (answer < 0) return   // not shown, or closed unanswered: asked again
        _xcodeUpdateAsked = version
        if (answer === 1) {
            restartAfterQuit = true
            Qt.callLater(Qt.quit)
        }
    }

    property Timer _xcodeUpdateTimer: Timer {
        interval: 5000; repeat: true
        running: Qt.application.state === Qt.ApplicationActive && !appRoot._xcodeUpdateAsking
        onTriggered: appRoot._offerRestartForXcode()
    }

    function activeWindowHasTabs() {
        if (!activeTerminalWindow) return false
        return activeTerminalWindow.tabCount > 1
    }

    function activeWindowHasCustomTitle() {
        if (!activeTerminalWindow) return false
        return activeTerminalWindow.customWindowTitle !== ""
    }

    /// The layout to save. A window a launch restore is still building is
    /// saved as the layout it is built from (_restoringFrom): what it shows
    /// so far leaves out every tab still to come, and a launch after this
    /// save would bring back only those.
    function captureAllState() {
        // The profile rows its indices name, so that a list with rows added
        // or moved since still restores each with its own (_tryRestore).
        var state = {"version": 1, "timestamp": Date.now(), "windows": [],
                     "profiles": ProfileTools.profileRows(appSettings.profilesList)}
        for (var i = 0; i < windows.length; i++) {
            var win = windows[i]
            state.windows.push(_buildingFrom(win) || win.captureWindowState())
        }
        return state
    }

    /// The layout a launch restore is still building `win` from, saved as
    /// its own until it is built (captureAllState); null after.
    function _buildingFrom(win) { return win._holdsShellCreation && win._restoringFrom ? win._restoringFrom : null }

    // Called by C++ (aboutToQuit, and SIGTERM or SIGINT before its quit is asked
    // about) and by closeWindow() for last window.
    // Does NOT set _isQuitting — that's done by markQuitting().
    function saveSessionState() {
        // Settings too, not only the session state: aboutToQuit and SIGTERM
        // come here without markQuitting() or close(), which also store them.
        // Before the no-window return, so they are always written.
        appSettings.storeSettings()
        browsingStore.flush()
        if (windows.length === 0) return
        var state = captureAllState()
        appSettings.storage.setSetting("_SESSION_STATE", JSON.stringify(state))
        _saveAllScrollback()
    }

    /// After the layout is saved: a window saved as the layout it is built
    /// from (_buildingFrom) does not name its panes by their session ids now.
    function _saveAllScrollback() {
        var dir = scrollbackHelper.scrollbackDir()
        for (var w = 0; w < windows.length; w++) {
            windows[w].saveAllScrollback(dir, !_buildingFrom(windows[w]))
        }
    }

    function _cleanScrollbackForTree(tree) {
        if (!tree) return
        if (tree.type === "leaf") {
            if (tree.sessionId && tree.sessionId !== "")
                scrollbackHelper.removeFile(scrollbackHelper.scrollbackDir() + "/" + tree.sessionId + ".enc")
        } else {
            _cleanScrollbackForTree(tree.child1)
            _cleanScrollbackForTree(tree.child2)
        }
    }

    // Called from C++ AppEventFilter on QEvent::Quit.
    function markQuitting() {
        _isQuitting = true
        saveSessionState()          // also persists settings (storeSettings)
        // A quit, also one in a restore, is not a restore ending the app
        // (_tryRestore): what it saved holds every window's tabs. One with no
        // window, as while the restore dialog asks, saved no layout, and
        // leaves the count as it is.
        if (windows.length > 0)
            appSettings.storage.setSetting("_SESSION_RESTORES_UNFINISHED", "")
        appSettings.storeCustomProfiles()
    }

    /// True when closing `window` will DESTROY its sessions -- and so its notes.
    ///
    /// Two cases deliberately preserve everything and must never prompt or
    /// delete: a quit, and the LAST window (whose sessions are kept so the next
    /// launch can restore them).
    function windowCloseDestroysSessions(window) {
        return !_isQuitting && windows.length > 1 && windows.indexOf(window) !== -1
    }

    /// `heir`: the window its tab went to (moveTab), which the person goes to
    /// from this one, when they were in it.
    function closeWindow(window, heir) {
        var idx = windows.indexOf(window)
        if (idx === -1) return
        // Read before it is hidden: hiding the key window makes another key.
        var keyboardWasHere = _keyboardIsIn(window)

        if (windowCloseDestroysSessions(window)) {
            window.destroyAllSessions()
        } else if (!_isQuitting) {
            // Last window: save state and let sessions survive (DETACH via
            // destructor). On relaunch, sessions will be reattached with
            // scrollback, or start fresh if daemon timed them out.
            // Its profile is the one stored for the next launch, also when it
            // is not active. No other window's goes to appSettings as it
            // closes: the active window follows appSettings, and took its look.
            window.profileSettings.syncToAppSettings()
            saveSessionState()
        }

        window.badgeCountChanged.disconnect(_updateDockBadge)

        var newList = windows.slice()
        newList.splice(idx, 1)
        windows = newList

        _updateDockBadge()

        window.visible = false
        var doomedWindow = window
        Qt.callLater(function() {
            doomedWindow.destroyPanes()
            doomedWindow.destroy()
        })

        if (windows.length === 0) {
            appSettings.close()
        } else {
            var survivor = heir || windows[Math.min(idx, windows.length - 1)]
            // appSettings follows the window the person used last, never one
            // that is gone, also when none is activated below.
            if (activeTerminalWindow === window)
                survivor.followAppSettings()
            // Activated so macOS picks up its menu bar, only when the person
            // was in this window. Closed by a remote client or an AI tool, its
            // shell exiting, or its close button clicked while the person is
            // elsewhere, bringing a window to the front would take the keyboard
            // from the one they use, or CRT Plus from the app they use.
            if (keyboardWasHere)
                _activateWindowAndFocus(survivor)
        }
    }

    /// True when the person is in `window`: CRT Plus is the active app and no
    /// other window of it holds the keyboard. An alert the window shows (as it
    /// closes it can ask about its notes) is no Qt window: while it is key, Qt
    /// reports no window active, and the window used last is the one.
    /// With another app in front, none is: raise() would activate CRT Plus
    /// (QT_MAC_SET_RAISE_PROCESS).
    function _keyboardIsIn(window) {
        if (Qt.application.state !== Qt.ApplicationActive) return false
        if (window.active) return true
        if (activeTerminalWindow !== window) return false
        var others = windows.concat([settingsWindow, handoverDialog, aboutDialog,
                                     restoreDialogLoader.item])
        for (var i = 0; i < others.length; i++)
            if (others[i] && others[i] !== window && others[i].active) return false
        return true
    }
}
