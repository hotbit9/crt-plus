// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

.pragma library
.import "BrowserTools.js" as BrowserTools
.import "TabActions.js" as TabActions
// What an AI tool may do to a tab of browser, simulator, Android or file panes
// alone (MSG_BROWSER_REQ with a PANE_TAB_* action, shared/local_protocol.h), the
// list of every tab as it is laid out (PANE_LIST), and what one may do about a
// tab's Orchestrator (PANE_ORCHESTRATOR).
// Such a tab runs no session, and the daemon knows tabs by their sessions: its
// tab list leaves the tab out, and its tab actions and tab close cannot name
// it. The helper asks here instead when the daemon has no tab by the id it was
// given. The rules are those the tab would have with sessions, read from its
// panes: shown or moved only when every pane of it is the requester's, as
// TabActions.showTab's "owns the tab"; any window resized, as
// TabActions.resizeWindow; closed only as the pane tools would close each of
// its panes (BrowserTools', SimulatorTools' and FileTools' _close).

/// Whether `action` is one of `actions`, the protocol's actions on such tabs
/// by name (SessionManagerBackend::paneTabActions).
function isAction(actions, action) {
    for (var name in actions)
        if (actions[name] === action) return true
    return false
}

/// A tab as PANE_TAB_LIST lists it to `requester`. A file pane that is not
/// the requester's goes without its title, its file's name, which FILE_LIST
/// leaves out too (FileTools.entryOf); its tab's title can hold that name, so
/// only the one the person gave the tab is told.
function entryOf(tab, requester) {
    var panes = tab.panes.map(function(p) {
        var yours = !!requester && p.openedBy === requester
        return { kind: p.kind, id: p.id, title: p.kind === "file" && !yours ? "" : p.title,
                 opened_by: p.openedBy, yours: yours }
    })
    var others = panes.some(function(p) { return p.kind === "file" && !p.yours })
    return {
        tab: tab.tab, window: tab.window, index: tab.index, window_title: tab.windowTitle,
        title: others ? tab.customTitle : tab.title, panes: panes
    }
}

/// A tab as PANE_LIST lists it to `requester`: as entryOf, with its terminal
/// panes, its layout, and each pane's part of it. Whose a terminal is, and what
/// is in it, the daemon's own list says.
function laidOutEntryOf(tab, requester) {
    var entry = entryOf(tab, requester)
    entry.layout = tab.layout
    entry.panes = entry.panes.map(function(pane, i) {
        var p = tab.panes[i], share = tab.shares[i]
        var out = p.kind !== "terminal" ? pane
                : { kind: p.kind, id: p.id, columns: p.columns, in_view: p.columnsInView, rows: p.rows,
                    orchestrator: p.orchestrator }
        out.width = Math.round(share.w * 100)
        out.height = Math.round(share.h * 100)
        return out
    })
    return entry
}

/// Decides one request and answers it exactly once. `req` holds {requester,
/// action, args} as main.qml's carryOutBrowserRequest builds it; the tab is
/// named by args.tab_id. `env`:
///   actions        sessionManager.paneTabActions()
///   statuses       sessionManager.browserStatuses()
///   answer(status, result)  answers the request (once)
///   tabs()         every window's tabs of panes alone, as [{ tab, index,
///                  window, windowTitle, title, customTitle, panes: [{ kind,
///                  id, title, openedBy, handedOver, item }] }] (main.qml
///                  _paneTabs)
///   allTabs()      every tab of every window so, with terminal panes, layout
///                  and shares
///   tabOf(sessionId)  the id of the tab a session runs in, or null
///   tabValues      sessionManager.tabActionValues(): the facts and limits
///                  TabActions reads
///   showTab(tabId)  as carryOutTabAction's: "ok", "gone", "person busy" or
///                  "busy"
///   resizeWindow(tabId, width, height)  as carryOutTabAction's
///   moveTab(tabId, besideId, position)  as carryOutTabAction's
///   mayClose, mayCloseAny, closeLabel, closeAnyLabel  as BrowserTools reads
///                  them
///   isOrchestrator(sessionId)  as BrowserTools reads it
///   orchestratorRules(sessionId)  what the pane running that session is told
///                  as its tab's Orchestrator, "" when it is not
///   terminalPane(sessionId)  the terminal pane running that session, as {
///                  setBy, tabSetBy, holder, aiRunning }: who made it its tab's
///                  Orchestrator, "person", "ai" or "", and who the one its tab
///                  has; the session it is handed over to, "" for none; and
///                  whether an AI tool runs in it. Null for no such pane
///   setOrchestrator(sessionId, by)  TerminalTabs.setOrchestrator of that pane
///   closeTab(tabId, items, done)  TerminalTabs.closePaneTabForAgent
function carryOut(req, env) {
    var a = env.actions, s = env.statuses, answer = env.answer
    var args = req.args || {}
    if (req.action === a.list || req.action === a.listAll) {
        var all = req.action === a.listAll
        var unknownList = _unknownKey(args, [], all ? "listing tabs" : "listing tabs of panes alone")
        if (unknownList !== "") {
            answer(s.refused, { error: unknownList })
            return
        }
        answer(s.ok, { tabs: (all ? env.allTabs() : env.tabs()).map(function(t) {
            return (all ? laidOutEntryOf : entryOf)(_withOwners(t, req.requester, env), req.requester)
        }) })
        return
    }
    if (req.action === a.orchestrator) {
        _orchestrate(req, args, env)
        return
    }
    if (!isAction(a, req.action)) {
        answer(s.refused, { error: "this CRT Plus does not know that tab action" })
        return
    }
    if (typeof args.tab_id !== "string" || args.tab_id === "") {
        answer(s.refused, { error: "tab_id is required: the tab's id" })
        return
    }
    // The helper lower-cases the ids it is given (parse_id).
    var wanted = args.tab_id.toLowerCase()
    var tab = env.tabs().filter(function(t) { return String(t.tab).toLowerCase() === wanted })[0]
    if (!tab) {
        answer(s.noPane, { error: "no tab of browser, simulator or editor panes alone has that id" })
        return
    }
    tab = _withOwners(tab, req.requester, env)
    var rest = {}
    for (var key in args)
        if (key !== "tab_id") rest[key] = args[key]
    if (req.action === a.close) {
        _close(req, rest, tab, env)
        return
    }
    // As a tab with sessions is shown or moved, or its window resized
    // (TabActions), in a browser request's statuses: the tab gone is no such tab.
    var values = {
        statuses: { ok: s.ok, notYours: s.notHandedOver, tabChanged: s.noPane, noSession: s.noPane,
                    notAllowed: s.notAllowed, failed: s.failed, refused: s.refused },
        facts: env.tabValues.facts, limits: env.tabValues.limits
    }
    var refuse = function(status, why) { return { status: status, result: { error: why } } }
    var r
    if (req.action === a.show || req.action === a.move) {
        // Never the requester's own tab, which has its terminal in it; its
        // own only when every pane of it is.
        var owns = tab.panes.every(function(p) { return !!req.requester && p.openedBy === req.requester })
        var its = { tabId: tab.tab, facts: owns ? values.facts.ownsTab : 0, args: rest }
        if (req.action === a.show) {
            r = TabActions.showTab(its, { values: values, showTab: env.showTab }, refuse)
        } else {
            r = TabActions.moveTab(its, { values: values, moveTab: env.moveTab }, refuse)
            if (r.status === s.ok) r.result.title = tab.title
        }
    } else {
        r = TabActions.resizeWindow({ tabId: tab.tab, args: rest },
                                    { values: values, resizeWindow: env.resizeWindow }, refuse)
    }
    answer(r.status, r.result)
}

// The tab with each pane's opener as the pane tools take it: an AI tool whose
// session runs in no tab holds nothing, and its pane is the person's again
// (FileTools.carryOut, BrowserTools.carryOut).
function _withOwners(tab, requester, env) {
    var out = {}
    for (var key in tab) out[key] = tab[key]
    out.panes = tab.panes.map(function(p) {
        var openedBy = p.openedBy || ""
        if (openedBy !== "" && openedBy !== requester && env.tabOf(openedBy) === null) openedBy = ""
        return Object.assign({}, p, { openedBy: openedBy })
    })
    return out
}

// PANE_TAB_CLOSE: the tab, when the requester may close every pane of it.
function _close(req, args, tab, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, [], "closing a tab")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    if (!env.mayClose) {
        answer(s.notAllowed, { error: "AI tools may not close tabs or panes: the person can turn on \""
                                      + env.closeLabel + "\" in CRT Plus Settings > AI" })
        return
    }
    if (env.isOrchestrator(req.requester)
            && !tab.panes.every(function(pane) { return BrowserTools.openedItself(pane, req.requester) })) {
        answer(s.notHandedOver, { error: BrowserTools.orchestratorClosesOwn })
        return
    }
    var i, p
    for (i = 0; i < tab.panes.length && !env.mayCloseAny; i++) {
        p = tab.panes[i]
        if (!req.requester || p.openedBy !== req.requester) {
            answer(s.notHandedOver, { error: "that tab holds " + (p.openedBy === ""
                ? "a pane of the person's"
                : "a pane another AI tool opened, or was handed over")
                + ": an AI tool may close only a tab whose every pane it opened or was handed over, unless the"
                + " person turns on \"" + env.closeAnyLabel + "\" in CRT Plus Settings > AI" })
            return
        }
    }
    // A tab closed for an AI tool asks nothing (TerminalTabs.closeTab), so
    // changes not saved would go with it: FAILED, as FileTools' close says.
    for (i = 0; i < tab.panes.length; i++) {
        p = tab.panes[i]
        if (p.kind === "file" && p.item.modified) {
            answer(s.failed, { error: !!req.requester && p.openedBy === req.requester
                ? "an editor pane in that tab has changes not saved: save them first (file_pane_save), or close that"
                  + " pane with close_file_pane and discard true"
                : "an editor pane in that tab has changes not saved, which are not yours: CRT Plus does not let an AI"
                  + " tool throw them away. Ask the person" })
            return
        }
    }
    env.closeTab(tab.tab, tab.panes.map(function(pane) { return pane.item }), function(outcome) {
        if (outcome === "tab")
            answer(s.ok, { closed: "tab", panes: tab.panes.length })
        else if (outcome === "last window")
            answer(s.failed, { error: "it is the last tab of the last window, and closing it would close CRT Plus:"
                                      + " no AI tool does that. Ask the person" })
        else if (outcome === "unsaved")
            answer(s.failed, { error: "an editor pane in that tab has changes not saved now, so the tab was left open" })
        else if (outcome === "changed")
            answer(s.failed, { error: "the panes of that tab changed while CRT Plus was about to close it, so it was"
                                      + " left open; list_tabs shows it as it is now" })
        else
            answer(s.noPane, { error: "that tab was closed" })
    })
}

// PANE_ORCHESTRATOR: what the requester's own pane is told of it, or, with
// "on", a pane made its tab's Orchestrator, or no longer. The mark gives an AI
// tool no right it did not have, and what the person set stands.
function _orchestrate(req, args, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, ["on", "pane"], "setting a tab's Orchestrator")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    if (args.on === undefined && args.pane === undefined) {
        answer(s.ok, { rules: env.orchestratorRules(req.requester) })
        return
    }
    if (typeof args.on !== "boolean" || (args.pane !== undefined && typeof args.pane !== "string")) {
        answer(s.refused, { error: "on must be true or false, and pane a pane's session" })
        return
    }
    var id = args.pane === undefined ? req.requester : args.pane
    var pane = env.terminalPane(id)
    if (!pane) {
        answer(s.noPane, { error: "no terminal pane has that id" })
        return
    }
    if (id !== req.requester && pane.holder !== req.requester) {
        answer(s.notHandedOver, { error: "that pane is " + (pane.holder === "" ? "the person's" : "another AI tool's")
                                         + ": you may set this for your own pane, or for one you opened or were"
                                         + " handed over" })
        return
    }
    // Asked for a pane the person set, "on" changes nothing: made the AI tool's
    // doing, it could be ended by it next.
    if (args.on ? pane.tabSetBy === "person" && pane.setBy === "" : pane.setBy === "person") {
        answer(s.notHandedOver, { error: args.on
            ? "the person made another pane of that tab its Orchestrator, and only they can change that. Ask them"
            : "the person made that pane its tab's Orchestrator, and only they can end that. Ask them" })
        return
    }
    if (args.on && id !== req.requester && !pane.aiRunning) {
        answer(s.failed, { error: "no AI tool runs in that pane now: start one there first" })
        return
    }
    var changed = args.on !== (pane.setBy !== "")
    if (changed) env.setOrchestrator(id, args.on ? "ai" : "")
    answer(s.ok, { changed: changed })
}

function _unknownKey(args, keys, what) {
    for (var key in args)
        if (keys.indexOf(key) === -1)
            return what + " takes " + (keys.length === 0 ? "no arguments" : keys.join(", ")) + ", not " + key
    return ""
}
