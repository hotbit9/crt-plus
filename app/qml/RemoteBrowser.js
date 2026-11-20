.pragma library

// Browser panes for remote clients: what they are shown of each
// (MSG_BROWSER_PANES) and how their requests to open, navigate or close one
// are carried out (MSG_REMOTE_BROWSER_REQ). main.qml gives the windows' panes
// and does the opening and closing; this decides.
//
// A tab's split tree is read through `tree`:
//   tree.parent(node)   the split holding it, or null for the tab's root
//   tree.children(node) a split's two halves, [] for a pane
//   tree.session(node)  a terminal pane's session id, "" for any other pane
//                       and for a terminal whose session has not come yet

/// The sessions of the terminal panes under `node`, in reading order.
function sessionsUnder(node, tree) {
    var kids = tree.children(node)
    if (kids.length === 0) {
        var session = tree.session(node)
        return session ? [session] : []
    }
    var out = []
    for (var i = 0; i < kids.length; i++)
        out = out.concat(sessionsUnder(kids[i], tree))
    return out
}

/// The terminal pane the browser pane `leaf` belongs to, by its session id:
/// the AI tool's that opened it (or was handed it), `openedBy`, while that
/// runs in a pane of the tab; else the first terminal pane, in reading order,
/// of the nearest split's other half that has one -- the pane it was split
/// from, until the layout changes. "" when the tab has none, and for a page
/// in no pane.
function ownerOf(leaf, openedBy, tree) {
    if (!leaf) return ""
    var root = leaf
    while (tree.parent(root))
        root = tree.parent(root)
    if (openedBy && sessionsUnder(root, tree).indexOf(openedBy) >= 0)
        return openedBy
    for (var node = leaf; tree.parent(node); node = tree.parent(node)) {
        var kids = tree.children(tree.parent(node))
        for (var i = 0; i < kids.length; i++) {
            if (kids[i] === node) continue
            var sessions = sessionsUnder(kids[i], tree)
            if (sessions.length > 0) return sessions[0]
        }
    }
    return ""
}

/// The rows sessionManager.publishBrowserPanes sends for `found`, the
/// windows' browser panes as [{ page, tabId, leaf }] in window, tab and pane
/// order: `leaf` is the node of `tree` showing the page, whose url and
/// title are the page's remoteAddress and remoteTitle.
function rows(found, tree) {
    var out = []
    for (var i = 0; i < found.length; i++) {
        var page = found[i].page
        out.push({ browserId: page.browserId, tabId: found[i].tabId,
                   sessionId: ownerOf(found[i].leaf, page.openedBy, tree), ai: page.openedBy !== "",
                   url: page.remoteAddress, title: page.remoteTitle })
    }
    return out
}

/// Carry out a remote client's `req`, { action ("open", "navigate" or
/// "close"), sessionId, browserId, url }, as checked on the wire, and call
/// answer(outcome) once: "ok", "gone" (no such pane or session), "busy" (not
/// now), "failed", or "unknown" for any other action. What `env` gives:
///   tree                  as above
///   panes()               the windows' browser panes, as rows() takes them,
///                         each with what close() needs of it
///   home()                the address a new pane opens with none asked for
///   open(sessionId, url, done)  split the terminal pane running sessionId,
///                         the new browser pane on its right opening url, and
///                         done(outcome) once: "ok", "no pane", "refused" or
///                         "failed"
///   navigate(page, url)   the page opens url
///   close(pane, done)     close `pane`, one of panes(), and done(outcome)
///                         once: "pane", "tab", "last window" or "gone"
///   publish()             send the list now
/// A change is published before its "ok", so a remote client that hears the
/// answer has the list that shows it.
function carryOut(req, env, answer) {
    var panes = env.panes()
    var i
    if (req.action === "open") {
        for (i = 0; i < panes.length; i++) {
            if (ownerOf(panes[i].leaf, panes[i].page.openedBy, env.tree) !== req.sessionId) continue
            if (req.url) env.navigate(panes[i].page, req.url)
            env.publish()
            answer("ok")
            return
        }
        env.open(req.sessionId, req.url || env.home(), function(outcome) {
            if (outcome === "ok") env.publish()
            answer(outcome === "ok" ? "ok" : outcome === "no pane" ? "gone" : outcome === "refused" ? "busy" : "failed")
        })
        return
    }
    if (req.action !== "navigate" && req.action !== "close") {
        answer("unknown")
        return
    }
    var pane = null
    for (i = 0; i < panes.length && !pane; i++)
        if (panes[i].page.browserId === req.browserId) pane = panes[i]
    if (!pane) {
        answer("gone")
        return
    }
    if (req.action === "navigate") {
        env.navigate(pane.page, req.url)
        env.publish()
        answer("ok")
        return
    }
    env.close(pane, function(outcome) {
        var closed = outcome === "pane" || outcome === "tab"
        if (closed) env.publish()
        answer(closed ? "ok" : outcome === "gone" ? "gone" : "failed")
    })
}
