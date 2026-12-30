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
// sight, and nothing at all otherwise: { tabs: [{ id, name, win, edge }], nodes },
// `edge` being its group's border, { color, width }, for the tab in front alone
// (_markFront), a node being a pane:
//   id       its terminal's session id, or the id its page, file or device has
//   tab      its tab's id; up: the id of the AI tool that opened it, "you"
//   place    its pane's place among its tab's, which its card has among
//            theirs: [column, its end, row, its end] (TerminalTabs._gridPlaces);
//            none for the tab's Orchestrator, whose card is above them
//   orchestrator  whether its pane is its tab's Orchestrator; only for one
//            that is, or can be made it (SplitPane.canOrchestrate)
//   kind     "ai", "shell", "web", "editor" or "sim"
//   name, tool, task, dir, url, address, lang, app: what its card shows
//   state    "working", "waiting" (it needs the person), "quiet" or "done"
//   asking   true while its AI tool's question waits on its screen, as its
//            details say then (KSession::questionOnScreen)
//   compactLeft  the percent of its context left until its AI tool compacts
//            it by itself, while the tool's footer says it
//   session  true for a terminal
//   colors   its card's, in its pane's profile's colors (_colorsOf)
// The page is told besides that it opens and closes ({ open }), what goes in
// and out of panes as it does ({ events }), one tab acting on or writing to
// another as it does ({ links }: from, to), the details of the pane picked
// ({ details }) and the git repository its folder is in ({ git }), a pane just
// made ({ fresh }), the cards whose windows are open and where those are
// ({ windows }, { windowsAt }), how a prompt sent went ({ sent }), what AI
// tools use that no pane shows ({ uses }), the AI tools in use ({ ais }), and
// the View menu's zoom ({ zoom }).
DashboardView {
    id: dashboard

    /// The window's TerminalTabs.
    property Item tabs: null
    ruleSets: appSettings.orchestratorRuleSets.map(function(s) { return { id: s.id, name: s.name } })

    // The windows on a pane that its card's button opens, by the kind of what
    // they show: one of each, made when the first of it opens.
    property var _panels: ({})
    Component {
        id: panelComponent
        DashboardPanel { }
    }
    // The one for what `leaf` shows, null for nothing.
    function _panelFor(leaf) {
        var kind = !leaf ? "" : leaf.terminal ? "terminal" : leaf.browser ? "page" : leaf.fileView ? "file"
                 : leaf.simulator || leaf.android ? "device" : ""
        if (kind === "") return null
        if (!_panels[kind]) _panels[kind] = panelComponent.createObject(dashboard, { dashboard: dashboard, kind: kind })
        return _panels[kind]
    }
    /// The pane of `leaf` in its window, beside the one `from`.
    function openBeside(from, leaf) {
        var panel = _panelFor(leaf), screen = from.screen
        if (panel) panel.openOn(leaf, Qt.rect(from.x, from.y, from.width, from.height),
                                Qt.rect(screen.virtualX, screen.virtualY, screen.width, screen.height))
    }
    readonly property var _shownPanels: appRoot.dashboardPanels.filter(function(p) { return p.dashboard === dashboard && p.visible })
    // What is typed over the page goes to the terminal's, as what is typed in
    // its Chat View away from the prompt box goes into that (RepliesView).
    typedInto: _shownPanels.filter(function(p) { return p.terminal })[0] || null
    onTyped: typedInto.focusPage()
    // The cards they are open on, which the page marks.
    readonly property string _windowed: JSON.stringify(_shownPanels.map(function(p) { return p._id }).sort())
    on_WindowedChanged: tell({ windows: JSON.parse(_windowed) })
    // Where they are over the page: a prompt being written keeps clear of them.
    readonly property var _windowsAt: {
        // Not told by mapFromGlobal: the sidebar moving the Dashboard.
        void [width, tabs._besideSidebarShift]
        return _shownPanels.map(function(p) {
            var from = mapFromGlobal(p.x, p.y)
            return [from.x, from.y, p.width, p.height]
        })
    }
    on_WindowsAtChanged: tell({ windowsAt: _windowsAt })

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
        // The one used last comes last, and has the keyboard.
        appRoot.dashboardPanels.forEach(function(p) { if (p.dashboard === dashboard) p.setDashboardOpen(open) })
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
        _usesTold = "[]"
        _aisTold = "[]"
        if (!isOpen) return
        tell({ open: true, view: tabs.dashboardView, pick: _picked, windows: JSON.parse(_windowed), windowsAt: _windowsAt })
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
        var tools = []
        var ais = []
        var pickedThere = false
        var pickedWorks = false, pickedSession = ""
        for (var i = 0; i < built.nodes.length; i++) {
            var node = built.nodes[i]
            if (node.session) {
                var seen = _seen[node.id]
                if (seen) {
                    if (node.out > seen.out && now - seen.told >= _outputEvery) {
                        events.push({ id: node.id, d: "o", text: "output" })
                        seen.told = now
                    }
                    if (node.prompt > seen.prompt) events.push({ id: node.id, d: "i", text: "prompt" })
                    else if (node["in"] > seen["in"]) events.push({ id: node.id, d: "i", text: node.ai ? "keys" : "typed" })
                    seen.out = node.out
                    seen["in"] = node["in"]
                    seen.prompt = node.prompt
                } else {
                    _seen[node.id] = { out: node.out, "in": node["in"], prompt: node.prompt, told: 0 }
                }
                delete node.out
                delete node["in"]
                delete node.prompt
            }
            if (node.profile) node.colors = _colorsOf(node.profile.backgroundColor, node.profile.fontColor, node.state)
            delete node.profile
            if (node.ai) {
                tools.push({ id: node.id, service: node.service, session: node.ai.program === "claude" ? node.ai.session : "",
                             works: node.state === "working", background: node.background || "" })
                ais.push(node.ai)
            }
            delete node.service
            delete node.ai
            delete node.background
            if (node.id === _picked) {
                pickedThere = true
                pickedWorks = node.state === "working"
                var tool = tools[tools.length - 1]
                pickedSession = tool && tool.id === node.id ? tool.session : ""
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
            _readPull(pickedSession)
        }
        // A tab shown that is gone: all the work instead.
        if (tabs.dashboardView !== "all"
                && !built.tabs.some(function(t) { return t.id === tabs.dashboardView })) {
            tabs.dashboardView = "all"
            tell({ view: "all" })
        }
        _tellAis(ais, now)
        _markFront(built)
        model = built
        _pickAwaited(built.nodes)
        if (events.length > 0) tell({ events: events })
        _readUses(tools, now)
        if (_links.length > 0) {
            tell({ links: _links })
            _links = []
        }
    }

    // What the person is making (appRoot.dashboardAwaits), null for nothing:
    // { known, found, left }, the panes there were, by id, the new one's id
    // once it is there, and for how many readings more it is looked for. A
    // terminal's id becomes another as its session starts.
    property var _awaited: null
    function _await() {
        var known = {}, nodes = model.nodes || []
        nodes.forEach(function(n) { known[n.id] = true })
        _awaited = { known: known, found: "", left: 60 }
    }
    // Picked once there, a terminal made to stand out for a while (dashboard.js
    // onFresh): in all the work where that is shown, else in its tab's view.
    // Its card says New until it is opened (appRoot.dashboardNew). Not a pane
    // an AI tool opened meanwhile.
    function _pickAwaited(nodes) {
        if (!_awaited) return
        var wait = _awaited
        if (--wait.left <= 0) _awaited = null
        if (nodes.some(function(n) { return n.id === wait.found })) return
        var made = nodes.filter(function(n) { return !wait.known[n.id] && (!n.up || n.up === "you") })[0]
        if (!made) return
        wait.found = made.id
        if (tabs.dashboardView !== "all") tabs.dashboardView = made.tab
        var there = appRoot.dashboardLeaf(made.id)
        var opened = !there || there.leaf.opened
        if (!opened) appRoot.dashboardNew[made.id] = true
        tell({ fresh: made.id, opened: opened })
        _readDetails(made.id)
    }

    // What the AI tools use that no pane shows, told the page as { id, uses:
    // [{ kind, name, act, detail, folder, path }] } for each that uses any, as
    // it changes. The web, a git server, this Mac's files, a device, for a tool at work, as
    // its transcript tells it (AiUses): Claude Code's only, which writes an
    // action as it starts. Most take under a second: each is shown for _useStays after it
    // ended. The last of a kind stands for all of it, a device or a git
    // server for itself.
    // And "background", what the tool's footer says it left running ("1
    // shell"), at work or at rest, for as long as it says so. And "cloud", the
    // service it asks for its answers, while it works with no action of its
    // own going on, which only Claude Code's transcript tells: another tool's
    // whole turn. The network itself is not looked at.
    readonly property int _useStays: 5000
    property var _tools: []
    // When each was last asking its service, by id.
    property var _askedAt: ({})
    property int _usesRequest: 0
    property string _usesTold: "[]"
    /// What shows a file in Finder, a property so that another can stand in
    /// for it.
    property QtObject finder: shareHelper
    /// What opens a folder there, so too.
    property QtObject folders: fileIO
    function _readUses(tools, now) {
        _tools = tools
        if (_usesRequest !== 0) return
        var sessions = tools.filter(function(t) { return t.session !== "" }).map(function(t) { return t.session })
        if (sessions.length === 0) {
            _tellUses({}, now)
            return
        }
        _usesRequest = appRoot.nextTurnRequest()
        aiUses.read(_usesRequest, sessions)
    }
    function _tellUses(read, now) {
        var told = [], askedAt = {}
        for (var i = 0; i < _tools.length; i++) {
            var tool = _tools[i], last = {}
            var uses = read[tool.session] || []
            var acts = uses.some(function(use) { return use.endedAt === 0 })
            if (tool.works) askedAt[tool.id] = acts ? _askedAt[tool.id] || 0 : now
            for (var j = 0; j < uses.length; j++) {
                var use = uses[j]
                if (use.kind === "") continue
                // One not ended in a tool at rest was left so, or waits for
                // the person's leave.
                if (use.endedAt === 0 ? tool.works : now - use.endedAt < _useStays)
                    last[use.kind + " " + use.name] = { kind: use.kind, name: use.name, act: use.act, detail: use.detail, folder: use.folder, path: use.path }
            }
            if (tool.works && now - askedAt[tool.id] < _useStays) last.cloud = { kind: "cloud", name: tool.service, detail: "" }
            if (tool.background !== "") last.background = { kind: "background", name: "", detail: tool.background }
            var shown = Object.keys(last).sort().map(function(key) { return last[key] })
            if (shown.length > 0) told.push({ id: tool.id, uses: shown })
        }
        _askedAt = askedAt
        var text = JSON.stringify(told)
        if (text === _usesTold) return
        _usesTold = text
        tell({ uses: told })
    }
    Connections {
        target: aiUses
        function onUsesRead(requestId, uses) {
            if (requestId !== dashboard._usesRequest) return
            dashboard._usesRequest = 0
            if (dashboard._live) dashboard._tellUses(uses, Date.now())
        }
    }

    // The AI tools in use in any tab, told the page as [{ name, sessions,
    // limits }] as that changes, for All Work: how many sessions of each there
    // are, and how much of its plan is used, where that is known (AiSessionLookup
    // readUsage), read every _usageEvery and as a tool or session comes or goes.
    // One down a remote login is counted; its plan may be another.
    readonly property int _usageEvery: 10000
    property var _usage: ({})
    property int _usageRequest: 0
    property double _usageReadAt: 0
    property string _usageReadFor: ""
    property string _aisTold: "[]"
    function _tellAis(ais, now) {
        var found = {}, told = []
        for (var i = 0; i < ais.length; i++) {
            var ai = ais[i]
            if (!found[ai.name]) told.push(found[ai.name] = { name: ai.name, sessions: 0, limits: [] })
            found[ai.name].sessions++
            if (ai.program !== "" && _usage[ai.program])
                found[ai.name].limits = _usage[ai.program].filter(function(l) { return l.resetsAt > now })
        }
        told.sort(function(a, b) { return b.sessions - a.sessions || (a.name < b.name ? -1 : 1) })
        var text = JSON.stringify(told)
        if (text !== _aisTold) {
            _aisTold = text
            tell({ ais: told })
        }
        var wanted = ais.map(function(ai) { return ai.program + ai.session }).sort().join(" ")
        if (_usageRequest !== 0 || ais.length === 0 || (wanted === _usageReadFor && now - _usageReadAt < _usageEvery)) return
        _usageReadFor = wanted
        _usageReadAt = now
        _usageRequest = appRoot.nextTurnRequest()
        aiSessions.readUsage(_usageRequest, ais.filter(function(ai) { return ai.program === "codex" && ai.session !== "" })
                                               .map(function(ai) { return ai.session }))
    }
    Connections {
        target: aiSessions
        function onUsageRead(requestId, usage) {
            if (requestId !== dashboard._usageRequest) return
            dashboard._usageRequest = 0
            dashboard._usage = usage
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
        function onDashboardAwaits() { dashboard._await() }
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
        var fields = ["prompt", "answer", "note", "read", "written", "context", "contextWindow", "compactAt", "limits", "compacted", "files"]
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
            details.promptFromName = from.name
        }
    }

    // The git repository the picked pane's folder is in, as its details show
    // it: { id, folder, branch, dirty, remote, page, pull }: whether it has a
    // folder on this Mac; no more with no repository; whether its branch has a
    // web page and the number of its pull request; the remote as
    // "host/owner/name" (Utils.gitRemoteName), so that no user or password
    // reaches the page. A terminal's folder, an editor's file's; none while
    // a remote program runs (ssh...), whose folder is elsewhere, nor for a
    // page or device. Read from the repository's files, starting no git
    // (fileIO.gitBranch), as the details are read, as the pane's folder
    // changes, and as fileIO's check of changes ends, which asking starts
    // when one is due; told the page when it changes.
    property var _git: null
    // Where those lead, never told the page: the folder, the branch's web page
    // and its pull request's.
    property var _places: ({})
    // The pull request the picked pane's Claude Code session opened last, as
    // its transcript tells it (AiUses): { session, url, branch }. GitHub is
    // not asked.
    property var _pull: null
    property int _pullRequest: 0
    property string _pullSession: ""
    function _readPull(session) {
        if (session === "" || _pullRequest !== 0 || !_git || !_git.page) return
        _pullSession = session
        _pullRequest = appRoot.nextTurnRequest()
        aiUses.readPullRequest(_pullRequest, session)
    }
    Connections {
        target: aiUses
        function onPullRequestRead(requestId, url, branch) {
            if (requestId !== dashboard._pullRequest) return
            dashboard._pullRequest = 0
            var was = dashboard._pull
            if (was && was.session === dashboard._pullSession && was.url === url && was.branch === branch) return
            dashboard._pull = { session: dashboard._pullSession, url: url, branch: branch }
            if (dashboard._live && dashboard._picked !== "") dashboard._readGit()
        }
    }
    /// The number of `pull` when it is of `session` and of `branch`, whose web
    /// page is `page`; "" when not.
    function _pullOf(pull, session, branch, page) {
        if (!pull || pull.session !== session || pull.branch !== branch) return ""
        var start = page.split("/tree/")[0] + "/pull/"
        return pull.url.toLowerCase().indexOf(start.toLowerCase()) === 0 ? pull.url.substring(start.length) : ""
    }
    function _readGit() {
        var found = appRoot.dashboardLeaf(_picked)
        var leaf = found ? found.leaf : null
        var t = leaf ? leaf.terminal : null
        var path = leaf && leaf.fileView ? leaf.fileView.path : ""
        var folder = t ? (tabs.isRemoteProcess(t.foregroundProcessName) ? "" : t.currentDir)
                       : path.substring(0, path.lastIndexOf("/"))
        var git = { id: _picked }, places = { folder: folder }
        if (folder !== "") git.folder = true
        var branch = folder !== "" ? fileIO.gitBranch(folder) : ""
        if (branch !== "") {
            git.branch = branch
            git.dirty = fileIO.gitDirty(folder)
            var remote = fileIO.gitRemoteUrl(folder)
            git.remote = Utils.gitRemoteName(remote)
            places.branch = Utils.gitBranchPage(remote, fileIO.gitHost(folder), branch)
            if (places.branch !== "") git.page = true
            var session = t && t.aiSession ? t.aiSession.sessionId || "" : ""
            var number = _pullOf(_pull, session, branch, places.branch)
            if (number !== "") {
                git.pull = number
                places.pull = _pull.url
            }
        }
        _places = places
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
    // The group of the tab in front, edged as its card in the tab sidebar is,
    // in the color and width Settings > Sidebar gives that; made readable on
    // the group, which is dark whatever the profile.
    TabSidebar.CardTheme { id: frontCard }
    readonly property color _groupGround: "#19231d"   // dashboard.html .group
    function _markFront(built) {
        var id = tabs.tabIdAt(tabs.currentIndex), leaf = tabs.paneMenuLeaf(tabs.currentIndex)
        var tab = built.tabs.filter(function(t) { return t.id === id })[0]
        if (!tab || !leaf) return
        frontCard.profile = leaf.effectiveProfile
        tab.edge = {
            color: _hex(cardRules.readable(built.nodes.filter(function(n) { return n.tab === id }).length > 1 ? frontCard.groupSelectedEdgeColor : frontCard.selectedEdgeColor,
                                           _groupGround, frontCard.minContrast)),
            width: frontCard.selectedEdgeWidth
        }
    }
    Connections {
        target: dashboard.tabs
        enabled: dashboard._live
        function onCurrentIndexChanged() { Qt.callLater(dashboard._tick) }
    }
    function _channel(v) { return Math.round(Math.max(0, Math.min(1, v)) * 255) }
    function _hex(c) {
        return "#" + [c.r, c.g, c.b].map(function(v) { var h = _channel(v).toString(16); return h.length < 2 ? "0" + h : h }).join("")
    }
    function _rgb(c) { return [c.r, c.g, c.b].map(_channel).join(",") }

    /// Close the pane of card `id`, the person asked first.
    function _close(id) {
        var node = (model.nodes || []).filter(function(n) { return n.id === id })[0]
        var found = appRoot.dashboardLeaf(id)
        if (!node || !found) return
        found.tabs.closePaneAsking(found.leaf, node.name)
        _answered()
    }
    /// Close the tab `id` with all of its panes, the person asked first.
    function _closeTab(id) {
        var tab = (model.tabs || []).filter(function(t) { return t.id === id })[0]
        var node = (model.nodes || []).filter(function(n) { return n.tab === id })[0]
        var found = node ? appRoot.dashboardLeaf(node.id) : null
        if (!tab || !found) return
        found.tabs.closeTabAsking(found.index, tab.name)
        _answered()
    }
    /// Name the pane of card `id`, as the person answers.
    function _rename(id) {
        var node = (model.nodes || []).filter(function(n) { return n.id === id })[0]
        var found = appRoot.dashboardLeaf(id)
        if (!node || !found) return
        found.tabs.openRenamePaneDialog(found.leaf, node.name)
        _answered()
    }
    // After each: shown as it is now, unless this went with it.
    function _answered() {
        if (!tabs || !tabs.dashboardShown) return
        _tick()
        tabs.focusDashboard()
    }

    // The prompt box's line to the session in `leaf`: how it went.
    function _send(leaf, request) {
        var terminal = leaf ? leaf.terminal : null
        if (!terminal) return { ok: false }
        // Read again as it goes, the page's model being up to half a second
        // old: a prompt and its Return would be run by the shell once the tool
        // has ended, and would answer a question waiting there, out of sight.
        if (request.ai && !terminal.aiRunningNow()) return { ok: false, ended: true }
        if (request.ai && terminal.questionOnScreen()) {
            // The page's model says so before it hears of this.
            _tick()
            return { ok: false, asking: true }
        }
        terminal.sendPrompt(request.text)
        if (!request.ai) return { ok: true }
        terminal.promptSentAt = Date.now()
        terminal.promptGiven(request.text, dashboard)
        var profile = leaf.paneProfileSettings
        if (profile && profile.printingSound && !appSettings.mutePromptSounds)
            printingSound.sent("dashboard", profile.printingSoundVolume, profile.promptSound)
        if (request.id === _picked) turnFollower.afterSend()
        return { ok: true }
    }

    // Where one of the picked pane's details leads: its folder, in Finder; a
    // web page as a link in its terminal goes, to its tab's web pane, made
    // when there is none, here in the Dashboard's window on it, or to the
    // default browser with Command held (`outside`) or as Settings > Web says.
    function _open(request) {
        var found = appRoot.dashboardLeaf(request.id), to = request.id === _picked ? _places[request.place] : ""
        if (!found || !to) return
        if (request.place === "folder") {
            folders.openFolder(to)
            return
        }
        if (request.outside || !appSettings.browserOpensLinks) {
            Qt.openUrlExternally(to)
            return
        }
        var leaf = found.leaf._openWebLink(to), panel = leaf ? _panelFor(leaf) : null
        if (!panel) return
        var card = mapToGlobal(request.x, request.y), page = mapToGlobal(0, 0)
        panel.openOn(leaf, Qt.rect(card.x, card.y, request.w, request.h), Qt.rect(page.x, page.y, request.right, height))
    }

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
        case "open":
            _open(request)
            break
        case "finder":
            finder.showInFinder(request.path)
            break
        case "chat":
            var wanted = appRoot.dashboardLeaf(request.id)
            var panel = wanted ? _panelFor(wanted.leaf) : null
            if (!panel) break
            var card = mapToGlobal(request.x, request.y), page = mapToGlobal(0, 0)
            panel.openOn(wanted.leaf, Qt.rect(card.x, card.y, request.w, request.h),
                         Qt.rect(page.x, page.y, request.right, height))
            break
        case "send":
            var found = appRoot.dashboardLeaf(request.id)
            tell({ sent: Object.assign({ id: request.id }, _send(found ? found.leaf : null, request)) })
            break
        case "takeBack":
            tabs.takeBackFromAI([request.id])
            _tick()
            break
        case "close":
            // Not from inside the menu's own loop: the question runs another.
            Qt.callLater(_close, request.id)
            break
        case "rename":
            Qt.callLater(_rename, request.id)
            break
        case "closeTab":
            Qt.callLater(_closeTab, request.tab)
            break
        case "newPane":
            appRoot.addPaneTo(request.tab)
            _tick()
            tabs.focusDashboard()
            break
        case "newTab":
            tabs.addTab()
            _tick()
            tabs.focusDashboard()
            break
        case "orchestrator":
            var chosen = appRoot.dashboardLeaf(request.id)
            if (!chosen) break
            chosen.tabs.setOrchestrator(chosen.leaf, request.on ? "person" : "", request.rules)
            _tick()
            break
        }
    }
}
