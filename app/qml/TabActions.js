.pragma library
// What an AI tool may do to a tab, a pane or a window (MSG_TAB_ACTION_REQ), as plain
// functions: which actions there are, what each takes, and whose tab or pane it
// may reach. carryOut decides a request; the window does the action through
// `env`, the way the person's own menu item does it.

// The bytes `text` takes as UTF-8.
function utf8Length(text) {
    var n = 0
    for (var i = 0; i < text.length; i++) {
        var c = text.charCodeAt(i)
        if (c < 0x80) n += 1
        else if (c < 0x800) n += 2
        else if (c >= 0xD800 && c <= 0xDBFF && i + 1 < text.length) { n += 4; i++ }
        else n += 3
    }
    return n
}

/// Why `name` is no name a tab or pane may be given, or "" when it is one:
/// a string of at most `nameMax` bytes of UTF-8 without control characters,
/// as open_tab's title and open_pane's name. Empty is a name: the automatic one.
function nameProblem(name, nameMax) {
    if (typeof name !== "string") return "name must be a string"
    if (utf8Length(name) > nameMax) return "the name is over " + nameMax + " bytes"
    for (var i = 0; i < name.length; i++) {
        var c = name.charCodeAt(i)
        if (c < 0x20 || c === 0x7f) return "the name may not contain control characters"
    }
    return ""
}

/// Resizes the window the request's tab is in. Any window, whose ever it is: it
/// changes no tab and no setting, and the person drags it back.
function resizeWindow(req, env, refuse) {
    var st = env.values.statuses, limits = env.values.limits, args = req.args
    for (var key in args)
        if (key !== "width" && key !== "height") return refuse(st.refused, "a resize takes no " + key)
    if (!("width" in args) && !("height" in args)) return refuse(st.refused, "a resize needs a width or a height")
    var least = { width: limits.windowMinWidth, height: limits.windowMinHeight }
    for (var side in args) {
        var points = args[side]
        if (typeof points !== "number" || Math.floor(points) !== points
                || points < least[side] || points > limits.windowMaxSide)
            return refuse(st.refused, side + " must be a whole number from " + least[side]
                          + " to " + limits.windowMaxSide)
    }
    var done = env.resizeWindow(req.tabId, args.width || 0, args.height || 0)
    if (done.outcome === "ok") return { status: st.ok, result: { width: done.width, height: done.height } }
    if (done.outcome === "gone") return refuse(st.tabChanged, "no window has that tab any more")
    if (done.outcome === "full screen") return refuse(st.failed, "that window is in full screen")
    if (done.outcome === "minimized") return refuse(st.failed, "that window is minimized in the Dock")
    return refuse(st.failed, "CRT Plus could not resize it")
}

/// Shows the request's tab and brings its window to the front. Only the tab the
/// AI tool runs in or one that is whole its own: it takes the screen, and the
/// keyboard with it, from what the person has in front.
function showTab(req, env, refuse) {
    var st = env.values.statuses, f = env.values.facts
    for (var key in req.args) return refuse(st.refused, "showing a tab takes no " + key)
    if (((req.facts | 0) & (f.ownTab | f.ownsTab)) === 0)
        return refuse(st.notYours, "that tab is not the AI tool's own")
    var outcome = env.showTab(req.tabId)
    if (outcome === "ok") return { status: st.ok, result: {} }
    if (outcome === "gone") return refuse(st.tabChanged, "no window has that tab any more")
    if (outcome === "person busy")
        return refuse(st.failed, "the person is typing, holds a mouse button down or has a dialog open; "
                      + "ask again in a few seconds")
    if (outcome === "busy")
        return refuse(st.failed, "CRT Plus is opening a tab or restoring a window there; ask again shortly")
    return refuse(st.failed, "CRT Plus could not show it")
}

/// Decides and carries out one request. `action` is the wire's byte; `req`
/// holds {facts, tabId, target, paneIds, args} as the daemon sent them. `env`:
///   values         sessionManager.tabActionValues()
///   mayRenameAny   the person's switch, "Let AI tools rename any tab or pane"
///   switchLabel    its words in Settings > AI
///   renameTab(tabId, paneIds, name)  paneIds null when the tab's panes need
///                  no check; returns "ok", "tab changed" or "busy"
///   renamePane(tabId, target, name)  returns "ok", "gone", "tab changed",
///                  "not split" or "busy"
///   resizeWindow(tabId, width, height)  in points, 0 for a side to keep;
///                  returns {outcome: "ok", width, height}, or outcome "gone",
///                  "full screen" or "minimized"
///   showTab(tabId)  returns "ok", "gone", "person busy" or "busy"
/// Returns {status: one of values.statuses, result: an object}.
function carryOut(action, req, env) {
    var v = env.values, st = v.statuses, facts = req.facts | 0
    var refuse = function(status, why) { return { status: status, result: { error: why } } }
    var isTab = action === v.actions.renameTab
    var isResize = action === v.actions.resizeWindow
    var isShow = action === v.actions.showTab
    if (!isTab && !isResize && !isShow && action !== v.actions.renamePane)
        return refuse(st.refused, "this CRT Plus does not know that action")
    var args = req.args
    if (!args || typeof args !== "object" || Array.isArray(args))
        return refuse(st.refused, "args are not a JSON object")
    if (isResize) return resizeWindow(req, env, refuse)
    if (isShow) return showTab(req, env, refuse)
    for (var key in args)
        if (key !== "name") return refuse(st.refused, "a rename takes no " + key)
    if (!("name" in args)) return refuse(st.refused, "a rename needs a name")
    var problem = nameProblem(args.name, v.limits.nameMax)
    if (problem !== "") return refuse(st.refused, problem)
    var name = args.name

    // Its own tab or pane, or one it owns, by the daemon's facts; any other
    // only with the person's switch.
    var f = v.facts
    var own = isTab ? (facts & f.ownTab) !== 0 : (facts & f.ownPane) !== 0
    var owns = isTab ? (facts & f.ownsTab) !== 0 : (facts & f.ownsPane) !== 0
    if (!own && !owns && !env.mayRenameAny)
        return refuse(st.notYours, "that " + (isTab ? "tab" : "pane") + " is not the AI tool's own, and \""
                      + env.switchLabel + "\" is off in Settings > AI")

    var outcome
    if (isTab) {
        // A whole tab owned is owned as the daemon saw its panes: only while
        // they are still those.
        var check = !own && !env.mayRenameAny ? (req.paneIds || []) : null
        outcome = env.renameTab(req.tabId, check, name)
    } else {
        outcome = env.renamePane(req.tabId, req.target, name)
    }
    if (outcome === "ok") return { status: st.ok, result: { name: name } }
    if (outcome === "gone") return refuse(st.noSession, "that pane is not open any more")
    if (outcome === "tab changed")
        return refuse(st.tabChanged, isTab ? "that tab is gone, or its panes changed"
                                           : "that pane is not in that tab any more")
    if (outcome === "not split")
        return refuse(st.failed, "only a pane of a split tab takes a name of its own; rename_tab names the tab")
    if (outcome === "busy")
        return refuse(st.failed, "CRT Plus is opening a tab or restoring a window there; ask again shortly")
    return refuse(st.failed, "CRT Plus could not rename it")
}
