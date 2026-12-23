// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

import QtQuick
import CoolRetroTerm 1.0
import "LastTurn.js" as LastTurn
import "utils.js" as Utils

// The Dashboard over a window's tabs (TerminalTabs.dashboardShown): every tab
// of every window with its panes, who opened what, and what goes in and out of
// each, drawn by its page (DashboardView, dashboard.js).
//
// What the page is given, its model, is read every half second while it is in
// sight, and nothing at all otherwise: { tabs: [{ id, name, win }], nodes },
// a node being a pane:
//   id       its terminal's session id, or the id its page, file or device has
//   tab      its tab's id; up: the id of the AI tool that opened it, "you"
//   kind     "ai", "shell", "web", "editor" or "sim"
//   name, tool, task, dir, url, address, lang, app: what its card shows
//   state    "working", "waiting" (it needs the person), "quiet" or "done"
//   asking   true while its AI tool's question waits on its screen, which
//            takes no prompt meanwhile (KSession::questionOnScreen)
//   session  true for a terminal, which the prompt box may send a line to
//   colors   its card's, in its pane's profile's colors (_colorsOf)
// The page is told besides that it opens and closes ({ open }), what goes in
// and out of panes as it does ({ events }), one tab acting on or writing to
// another as it does ({ links }: from, to), the details of the pane picked
// ({ details }) and the git repository its folder is in ({ git }), how a line
// sent from it went ({ sent }), and the View menu's zoom ({ zoom }).
DashboardView {
    id: dashboard

    /// The window's TerminalTabs.
    property Item tabs: null

    /// Whether it is open, as TerminalTabs says (setOpen).
    property bool isOpen: false
    // Opened, it shows the tab in front, the pane focused there picked, its
    // details read, as a click on its card does; all the work when that tab
    // has no pane it shows (TerminalTabs.dashboardFront). The view and the
    // pane it was left with give way to them; each view keeps its zoom, its
    // scroll and the cards moved, as its page keeps them (dashboard.js
    // onOpen).
    function setOpen(open) {
        isOpen = open
        // Its canvas goes as the page fades out (TerminalTabs).
        if (!open) {
            tell({ open: false })
            return
        }
        _seen = ({})
        var front = tabs.dashboardFront()
        tabs.dashboardView = front.view
        if (front.pick === "") _picked = ""
        else if (front.pick !== _picked) _readDetails(front.pick)
        tell({ open: true, view: front.view, pick: _picked })
        _tick()
    }

    // The page, at first or loaded again after its process ended, told what
    // it shows: as the Dashboard opened, then the view and the details there
    // were. What was moved, zoomed and scrolled by hand is gone with the page
    // that ended.
    onPageLoaded: {
        if (!isOpen) return
        tell({ open: true, view: tabs.dashboardView, pick: _picked })
        if (_picked === "") return
        if (_details) tell({ details: _details })
        if (_git) tell({ git: _git })
    }

    /// Show `view` ("all" or a tab's id), its details closed, as the person
    /// choosing that tab in the tab bar does.
    function showView(view) {
        if (!view || view === tabs.dashboardView) return
        tabs.dashboardView = view
        _picked = ""
        tell({ view: view })
    }

    /// Show the details of the pane with this id, in the view of its tab.
    function pick(id) {
        if (!id) return
        var found = appRoot.dashboardLeaf(id)
        if (!found) return
        tabs.dashboardView = found.tabId
        tell({ pick: id })
        _readDetails(id)
    }

    /// The keyboard to the page.
    function focusPage() {
        forceActiveFocus()
    }

    /// Zoom In and Zoom Out, a step each, and Command-0, all of it in the
    /// window: the View menu's, as a browser pane's page has them
    /// (TerminalWindow._focusedPage). The page keeps the zoom, each view its
    /// own.
    function zoomBy(steps) {
        tell({ zoom: steps > 0 ? "in" : "out" })
    }
    function actualSize() {
        tell({ zoom: "fit" })
    }

    // Open and in sight: the model is read and what goes in and out of panes
    // noted (main.qml dashboardsShown) only meanwhile.
    readonly property bool _live: isOpen && shown
    on_LiveChanged: {
        appRoot.dashboardsShown += _live ? 1 : -1
        if (_live) {
            _seen = ({})
            _links = []
            _tick()
            // The picked pane's turn may have gone on out of sight, and its
            // changes come or gone (_readGit).
            if (_picked !== "") {
                _readGit()
                turnFollower.readNow()
            }
        }
    }
    Component.onDestruction: if (_live) appRoot.dashboardsShown--

    Timer {
        interval: 500
        repeat: true
        running: dashboard._live
        onTriggered: dashboard._tick()
    }

    // Each terminal's out and in as last read: when its screen last changed
    // and when the person last typed there, and when an event of its output
    // was last given, by id.
    property var _seen: ({})
    // One tab acting on another since the last reading (appRoot.dashboardLink),
    // told the page after the model read then: a tab handed over as it acts
    // hangs from its holder only in that model, and told before it, the two
    // would be drawn as strangers.
    property var _links: []
    // The pane whose details are shown, "" for none, and its terminal, null
    // for none or a pane of another kind.
    property string _picked: ""
    property QtObject _pickedTerminal: null
    on_PickedChanged: {
        var found = _picked !== "" ? appRoot.dashboardLeaf(_picked) : null
        _pickedTerminal = found && found.leaf.terminal ? found.leaf.terminal : null
        turnFollower.reset()
        _details = null
        _pickedCardWorks = false
    }
    // Its folder as its card last showed it; undefined until the model is
    // read once it is picked, and for a pane with none.
    property var _pickedDir
    // The details as the page was last told them.
    property var _details: null

    // Whether the picked pane works as its card said at the last reading
    // (TerminalTabs._dashboardNode).
    property bool _pickedCardWorks: false

    // The output of a session that keeps drawing is given once a second at
    // most: the dots on its path, and the lines of its log.
    readonly property int _outputEvery: 900

    function _tick() {
        var now = Date.now()
        var built = appRoot.dashboardModel(now)
        var events = []
        var pickedThere = false
        var pickedWorks = false
        for (var i = 0; i < built.nodes.length; i++) {
            var node = built.nodes[i]
            if (node.session) {
                var seen = _seen[node.id]
                if (seen) {
                    if (node.out > seen.out && now - seen.told >= _outputEvery) {
                        events.push({ id: node.id, d: "o", text: "output" })
                        seen.told = now
                    }
                    if (node["in"] > seen["in"]) events.push({ id: node.id, d: "i", text: "typed" })
                    seen.out = node.out
                    seen["in"] = node["in"]
                } else {
                    _seen[node.id] = { out: node.out, "in": node["in"], told: 0 }
                }
                delete node.out
                delete node["in"]
            }
            if (node.profile) node.colors = _colorsOf(node.profile.backgroundColor, node.profile.fontColor, node.state)
            delete node.profile
            if (node.id === _picked) {
                pickedThere = true
                pickedWorks = node.state === "working"
                if (_pickedDir !== undefined && node.dir !== _pickedDir) _readGit()
                _pickedDir = node.dir
            }
        }
        // A picked pane gone, its details with it, as the page lets go of
        // them given the model.
        if (_picked !== "" && !pickedThere) _picked = ""
        if (_picked !== "") {
            _pickedCardWorks = pickedWorks
            turnFollower.follow()
        }
        // A tab shown that is gone: all the work instead.
        if (tabs.dashboardView !== "all"
                && !built.tabs.some(function(t) { return t.id === tabs.dashboardView })) {
            tabs.dashboardView = "all"
            tell({ view: "all" })
        }
        model = built
        if (events.length > 0) tell({ events: events })
        if (_links.length > 0) {
            tell({ links: _links })
            _links = []
        }
    }

    // What an AI tool did in a page, file or device: on its way to the page,
    // with the rest; one tab acting on another, with the next reading (_tick).
    // Only while this Dashboard is in sight.
    Connections {
        target: appRoot
        enabled: dashboard._live
        function onDashboardEvent(event) { dashboard.tell({ events: [event] }) }
        function onDashboardLink(link) { dashboard._links.push(link) }
    }

    // A pane's details, and the git repository its folder is in.
    function _readDetails(id) {
        _picked = id
        _pickedDir = undefined
        _git = null
        _readGit()
        turnFollower.readNow()
    }
    // The picked pane's last turn: what its AI tool's transcript keeps of it,
    // and what the pane shows for the prompt and answer when the transcript
    // does not tell them, or there is none; read as the pane works
    // (TurnFollower). Told the page as it changes: once the transcript is
    // read, and what the pane shows before that when the page has nothing of
    // the pane yet.
    TurnFollower {
        id: turnFollower
        terminal: dashboard._pickedTerminal
        tabs: dashboard.tabs
        active: dashboard._live
        cardWorks: dashboard._pickedCardWorks
        onRead: function(transcript, history) {
            if (transcript === null && dashboard._details) return
            dashboard._tellTurn(transcript || {}, history)
        }
    }
    // The details of `transcript`, the pane's text filling what it lacks.
    function _tellTurn(transcript, history) {
        var details = { id: _picked, source: {} }
        _takeTurn(details, transcript, "transcript")
        _takeTurn(details, history, "history")
        if (_details && JSON.stringify(details) === JSON.stringify(_details)) return
        _details = details
        tell({ details: details })
    }
    // The fields of `turn` that `details` does not have yet, read from `source`.
    function _takeTurn(details, turn, source) {
        var fields = ["prompt", "answer", "note", "read", "written", "context", "contextWindow", "files"]
        for (var i = 0; i < fields.length; i++) {
            var f = fields[i]
            if (turn[f] === undefined || turn[f] === "" || details[f] !== undefined) continue
            if (f === "files" && turn.files.length === 0) continue
            details[f] = turn[f]
            details.source[f] = source
        }
        if (details.prompt !== undefined && details.promptFrom === undefined) {
            var from = LastTurn.fromOf(details.prompt)
            details.prompt = from.text
            details.promptFrom = from.from
        }
    }

    // The git repository the picked pane's folder is in, as its details show
    // it: { id, branch, dirty, remote }, only the id with none, the remote as
    // "host/owner/name" (Utils.gitRemoteName), so that no user or password
    // reaches the page. A terminal's folder, an editor's file's; none while
    // a remote program runs (ssh...), whose folder is elsewhere, nor for a
    // page or device. Read from the repository's files, starting no git
    // (fileIO.gitBranch), as the details are read, as the pane's folder
    // changes, and as fileIO's check of changes ends, which asking starts
    // when one is due; told the page when it changes.
    property var _git: null
    function _readGit() {
        var found = appRoot.dashboardLeaf(_picked)
        var leaf = found ? found.leaf : null
        var t = leaf ? leaf.terminal : null
        var path = leaf && leaf.fileView ? leaf.fileView.path : ""
        var folder = t ? (tabs.isRemoteProcess(t.foregroundProcessName) ? "" : t.currentDir)
                       : path.substring(0, path.lastIndexOf("/"))
        var git = { id: _picked }
        var branch = folder !== "" ? fileIO.gitBranch(folder) : ""
        if (branch !== "") {
            git.branch = branch
            git.dirty = fileIO.gitDirty(folder)
            git.remote = Utils.gitRemoteName(fileIO.gitRemoteUrl(folder))
        }
        if (_git && JSON.stringify(git) === JSON.stringify(_git)) return
        _git = git
        tell({ git: git })
    }
    Connections {
        target: fileIO
        enabled: dashboard._live && dashboard._picked !== ""
        function onGitDirtyChanged(workTree) { dashboard._readGit() }
    }

    // ---- Each card in its pane's profile's colors ----
    // A card is drawn in the colors of the profile its pane is drawn in
    // (SplitPane.effectiveProfile), whatever kind of pane, as the tab sidebar
    // draws its cards (TabSidebar.CardTheme): its background, its text
    // readable on it, its dim text and its edge mixed from the two, and its
    // status's color, and the "in <tab>" of a card in another tab, made
    // readable on it; all text at least 4.5:1 (WCAG's for small text). Not
    // Settings > Sidebar's colors: those are the sidebar's. The page gets
    // them as "#rrggbb", its status as "r,g,b", worked out here from the
    // profile's colors, never a profile's own strings (dashboard.js paint).
    TabSidebar.CardTheme { id: cardRules; picked: false }
    // The page's status colors (dashboard.html :root) and the "in <tab>"'s.
    readonly property var _stateColors: ({ working: Qt.rgba(61 / 255, 220 / 255, 132 / 255, 1), waiting: Qt.rgba(1, 176 / 255, 32 / 255, 1),
                                           quiet: Qt.rgba(140 / 255, 148 / 255, 144 / 255, 1), done: Qt.rgba(96 / 255, 170 / 255, 1, 1) })
    readonly property color _awayColor: "#4aa8ff"
    readonly property real _leastContrast: 4.5
    // By background, text and status: a few profiles and four states.
    property var _cardColors: ({})
    function _colorsOf(bg, fg, state) {
        var key = bg + " " + fg + " " + state
        var known = _cardColors[key]
        if (known) return known
        var text = cardRules.readable(fg, bg, _leastContrast)
        var colors = {
            bg: _hex(bg), fg: _hex(text),
            dim: _hex(cardRules.readable(Utils.mix(bg, text, 0.7), bg, _leastContrast, text)),
            edge: _hex(Utils.mix(bg, fg, 0.25)),
            tint: _hex(Utils.mix(bg, fg, 0.08)),
            away: _hex(cardRules.readable(_awayColor, bg, _leastContrast)),
            state: _rgb(cardRules.readable(_stateColors[state] || _stateColors.quiet, bg, _leastContrast))
        }
        _cardColors[key] = colors
        return colors
    }
    function _channel(v) { return Math.round(Math.max(0, Math.min(1, v)) * 255) }
    function _hex(c) {
        return "#" + [c.r, c.g, c.b].map(function(v) { var h = _channel(v).toString(16); return h.length < 2 ? "0" + h : h }).join("")
    }
    function _rgb(c) { return [c.r, c.g, c.b].map(_channel).join(",") }

    onAsked: function(request) {
        switch (request["do"]) {
        case "view":
            tabs.dashboardView = request.view
            _picked = ""
            // A tab of this window is selected too, as in the tab bar.
            if (request.view !== "all") {
                for (var i = 0; i < tabs.tabsModel.count; i++) {
                    if (tabs.tabIdAt(i) === request.view && i !== tabs.currentIndex) {
                        tabs.selectTabFaded(i)
                        break
                    }
                }
            }
            break
        case "pick":
            _readDetails(request.id)
            break
        case "unpick":
            _picked = ""
            break
        case "go":
            tabs.dashboardShown = false
            appRoot.showDashboardPane(request.id)
            break
        case "send":
            var found = appRoot.dashboardLeaf(request.id)
            var terminal = found ? found.leaf.terminal : null
            // Read again as it goes, the page's model being up to half a
            // second old: the prompt and its Return would answer a question
            // waiting there, out of sight (asking).
            var asking = !!terminal && terminal.aiRunning && terminal.questionOnScreen()
            var sent = !!terminal && !asking
            if (sent) terminal.sendPrompt(request.text)
            // Its turn read a moment after, and once more, should its tool not
            // be seen to work on it.
            if (sent && request.id === _picked) turnFollower.afterSend()
            // Held back: the model read now, the page given it before it hears
            // of the send (DashboardView::flush), to show its box saying so.
            if (asking) _tick()
            tell({ sent: { id: request.id, ok: sent, asking: asking } })
            break
        }
    }
}
