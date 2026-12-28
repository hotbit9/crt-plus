// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

.pragma library
.import "AiCatalog.js" as AiCatalog
.import "BrowserTools.js" as BrowserTools
// What an AI tool may do in file panes (MSG_BROWSER_REQ with a FILE_* action,
// shared/local_protocol.h), under the rules BrowserTools keeps for browser
// panes: which file pane a request means, whether the tool may act there, and
// carryOut, which decides a request and answers it. Nothing here touches a
// file: the pane does, as its own menus and keys do (SplitPane's
// fileComponent, FilePaneView's agent* functions), and carryOut asks the app
// for the panes (main.qml's _fileEnv). A file pane reads, writes and shows
// its file as it is asked, so only FILE_OPEN (the pane made) and FILE_ASK
// (the person's answer) are answered later.

/// Whether `action` is one of `actions`, the protocol's file actions by name
/// (SessionManagerBackend::fileActions).
function isAction(actions, action) {
    for (var name in actions)
        if (actions[name] === action) return true
    return false
}

/// A file pane as carryOut sees it: `item`, the pane's fileComponent item, in
/// the tab with id `tabId`; `title` is what the person's hand-over dialog
/// calls it, the pane's name or else its file's.
function paneOf(item, tabId) {
    var owning = item._owningPane
    return { file: item.fileId, tab: tabId, openedBy: item.openedBy, openedOrder: item.openedOrder,
             handedOver: item.handedOver, title: owning && owning.paneName ? owning.paneName : item.title,
             path: item.path, item: item }
}

/// The pane as FILE_LIST lists it to `requester`: its id and tab, whether it
/// is the requester's, and what the pane says of itself (agentState). Of one
/// that is not, its kind alone: which file the person, or another AI tool, has
/// open is theirs to know, and an id is all FILE_ASK takes.
function entryOf(pane, requester) {
    var entry = { file: pane.file, tab: pane.tab }
    var state = pane.item.agentState()
    var yours = !!requester && pane.openedBy === requester
    if (yours)
        for (var key in state) entry[key] = state[key]
    else
        entry.kind = state.kind
    entry.yours = yours
    return entry
}

/// The file pane a request means among `panes` (paneOf each), as { pane },
/// or why there is none, as { error }, as BrowserTools.resolve finds a
/// browser pane: the one with id `fileId`; named none, the one `requester`
/// opened last that is still open, else the only one in `requesterTab`.
function resolve(panes, requester, requesterTab, fileId) {
    var i
    if (fileId) {
        for (i = 0; i < panes.length; i++)
            if (panes[i].file === fileId) return { pane: panes[i] }
        return { error: "no editor pane has that id; it may have been closed" }
    }
    var last = null
    for (i = 0; i < panes.length; i++) {
        if (panes[i].openedBy === requester && (!last || panes[i].openedOrder > last.openedOrder))
            last = panes[i]
    }
    if (last) return { pane: last }
    var inTab = requesterTab ? panes.filter(function(p) { return p.tab === requesterTab }) : []
    if (inTab.length === 1) return { pane: inTab[0] }
    return { error: inTab.length === 0 ? "no editor pane is open for you: open one first"
                                       : "your tab has more than one editor pane: name one by its id" }
}

/// Decide an AI tool's file request and answer it through env.answer, which
/// answers once (BrowserTools.answerOnce). `req`: { requester, browserId (the
/// file pane's id), action, timeoutMs, args } as the daemon sent them. `env`
/// is the app (main.qml's _fileEnv): what BrowserTools.carryOut reads for
/// asking, closing and the Settings > AI switches (statuses, answer, tabOf,
/// maySend, switchLabel, mayClose, mayCloseAny, closeLabel, closeAnyLabel,
/// asker, show, drop, askLimits, isOrchestrator, paneLimit), and of its own:
/// actions (fileActions), limits (fileLimits), panes() (every file pane of
/// every window, paneOf each), isFile(path) (whether a file is there),
/// open(paneSessionId, place, path, line, openedBy, done) (split that pane
/// with a file pane; done(outcome, pane) once, as BrowserTools' open),
/// openTab(paneSessionId, path, line, openedBy, done) (the same in a tab of
/// its own in that pane's window), close(item, discard, done) (as
/// BrowserTools' close, and outcome "unsaved": changes not saved, and not
/// `discard`), nextOrder() and asks (the file panes' own).
function carryOut(req, env) {
    var a = env.actions, s = env.statuses, answer = env.answer
    var args = req.args || {}
    var action = req.action
    if (action === a.open) {
        _open(req, args, env)
        return
    }
    if (action === a.list) {
        var unknownList = _unknownKey(args, [], "listing editor panes")
        if (unknownList !== "") {
            answer(s.refused, { error: unknownList })
            return
        }
        answer(s.ok, { panes: env.panes().map(function(p) { return entryOf(p, req.requester) }) })
        return
    }
    if (!isAction(a, action)) {
        answer(s.refused, { error: "this CRT Plus does not know that file action" })
        return
    }
    // Closing and asking reach past the requester's own panes, so the pane
    // is never guessed: it is named.
    if ((action === a.close || action === a.ask) && !req.browserId) {
        answer(s.refused, { error: "name the editor pane by its id" })
        return
    }
    var found = resolve(env.panes(), req.requester, env.tabOf(req.requester), req.browserId)
    if (!found.pane) {
        answer(s.noPane, { error: found.error })
        return
    }
    var pane = found.pane
    // An AI tool whose session runs in no tab holds nothing, as a browser
    // pane's (BrowserTools.carryOut): the pane is the person's again.
    if (pane.openedBy !== "" && pane.openedBy !== req.requester && env.tabOf(pane.openedBy) === null)
        pane.openedBy = ""
    if (action === a.close) {
        _close(req, args, pane, env)
        return
    }
    if (action === a.ask) {
        _ask(req, args, pane, env)
        return
    }
    // A file pane is its opener's alone, reading it too, as a browser
    // pane is: the person's may hold anything, and another AI tool's is
    // that tool's work.
    if (!req.requester || pane.openedBy !== req.requester) {
        answer(s.notHandedOver, { error: pane.openedBy === ""
            ? "that editor pane is the person's: an AI tool may use only the editor panes it opened or was handed"
              + " over (ask_for_file_pane)"
            : "that editor pane was opened by another AI tool, or handed over to one, which alone may use it" })
        return
    }
    _act(req, args, pane, env)
}

// A request carryOut lets the requester make, done in its `pane`.
function _act(req, args, pane, env) {
    var a = env.actions, action = req.action
    if (action === a.read) _read(args, pane, env)
    else if (action === a.show) _show(args, pane, env)
    else if (action === a.edit) _edit(args, pane, env)
    else if (action === a.save) _save(args, pane, env)
    else if (action === a.reload) _reload(args, pane, env)
    else if (action === a.set) _set(args, pane, env)
}

// Why `args` has a key not in `keys`, or "" when it has none.
function _unknownKey(args, keys, what) {
    for (var key in args)
        if (keys.indexOf(key) === -1)
            return what + " takes " + (keys.length === 0 ? "no arguments" : keys.join(", ")) + ", not " + key
    return ""
}

function _given(v) {
    return v !== undefined && v !== null
}

// Whether `v` is a whole number from `min` to `max`: at most what an int
// holds (FilePaneView's agent* take ints).
function _whole(v, min, max) {
    return typeof v === "number" && Number.isInteger(v) && v >= min && v <= Math.min(max, 2147483647)
}

// Whether args.current_path is the path of the file the pane shows now, "" for
// a new one not saved yet; when it is not, the request is answered so here. The
// person allows an AI tool's call by its arguments, where a pane's id says
// nothing of the file, so an edit or a save names it too, and goes to no other.
function _isCurrent(args, pane, env) {
    var s = env.statuses
    if (typeof args.current_path !== "string") {
        env.answer(s.refused, { error: "current_path is required: the path of the file the editor pane shows, as"
                                       + " file_pane_read gives it, or \"\" for a new file not saved yet" })
        return false
    }
    // An accent can be written in two ways that look the same, and an AI tool
    // may give back the other one.
    if (args.current_path.normalize() !== pane.item.path.normalize()) {
        env.answer(s.failed, { error: "current_path is not the file the editor pane shows now, so nothing was changed:"
                                      + " file_pane_read says which file it shows" })
        return false
    }
    return true
}

// The pane as the requester has it now: entryOf, with `extra`'s keys.
function _answerOk(pane, env, extra) {
    var out = { file: pane.file, tab: pane.tab, yours: true }
    for (var key in extra) out[key] = extra[key]
    env.answer(env.statuses.ok, out)
}

/// FILE_OPEN: split the pane args.pane names, or for one where it is best,
/// with a file pane that is the requester's, showing args.path from args.line,
/// or a new file not saved yet without a path; or, with args.new_tab, in a tab
/// of its own, behind, in that pane's window.
function _open(req, args, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, ["path", "line", "pane", "direction", "new_tab"], "opening an editor pane")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    var path = _given(args.path) ? args.path : ""
    if (typeof path !== "string") {
        answer(s.refused, { error: "path must be a file's path" })
        return
    }
    if (path !== "" && path.charAt(0) !== "/") {
        answer(s.refused, { error: "path must be absolute, starting with /" })
        return
    }
    if (path !== "" && !env.isFile(path)) {
        answer(s.refused, { error: "no file is at " + path + ": give an existing file's path, or none for a new"
                                   + " file (a folder is shown with file_pane_set's explorer_root)" })
        return
    }
    if (_given(args.line) && (!_whole(args.line, 1, 2147483647) || path === "")) {
        answer(s.refused, { error: path === "" ? "line goes with path" : "line must be a whole number from 1" })
        return
    }
    var line = _given(args.line) ? args.line : 0
    if (_given(args.new_tab) && typeof args.new_tab !== "boolean") {
        answer(s.refused, { error: "new_tab must be true or false" })
        return
    }
    var newTab = args.new_tab === true
    var place = BrowserTools.placeOf(args)
    if (place === "") {
        answer(s.refused, { error: "direction must be \"right\" or \"down\"" })
        return
    }
    if (newTab && _given(args.direction)) {
        answer(s.refused, { error: "direction goes with a split, not with new_tab" })
        return
    }
    var paneId = _given(args.pane) ? args.pane : req.requester
    if (typeof paneId !== "string" || paneId === "") {
        answer(s.refused, { error: "pane must be a terminal pane's id" })
        return
    }
    var done = function(outcome, pane) {
        if (outcome === "ok")
            answer(s.ok, entryOf(pane, req.requester))
        else if (outcome === "no pane")
            answer(s.noPane, { error: "no terminal pane with that id is open in CRT Plus" })
        else if (outcome === "refused")
            answer(s.failed, { error: newTab ? "a tab cannot be opened now; ask again shortly"
                                             : "that pane cannot be split now; ask again shortly" })
        else
            answer(s.failed, { error: BrowserTools.notOpened(outcome, env)
                                      || "CRT Plus could not open the editor pane" })
    }
    if (newTab) env.openTab(paneId, path, line, req.requester, done)
    else env.open(paneId, place, path, line, req.requester, done)
}

/// FILE_CLOSE, under the rules an AI tool's close of a pane has
/// (BrowserTools' _close), and one more: a file with changes not saved
/// closes only with args.discard, and only the requester's own: the
/// person's changes are never thrown away by an AI tool, nor any by an
/// Orchestrator.
function _close(req, args, pane, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, ["discard"], "closing an editor pane")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    if (_given(args.discard) && typeof args.discard !== "boolean") {
        answer(s.refused, { error: "discard must be true or false" })
        return
    }
    if (!env.mayClose) {
        answer(s.notAllowed, { error: "AI tools may not close tabs or panes: the person can turn on \""
                                      + env.closeLabel + "\" in CRT Plus Settings > AI" })
        return
    }
    var orchestrator = env.isOrchestrator(req.requester)
    if (orchestrator && !BrowserTools.openedItself(pane, req.requester)) {
        answer(s.notHandedOver, { error: BrowserTools.orchestratorClosesOwn })
        return
    }
    var own = !!req.requester && pane.openedBy === req.requester
    if (!own && !env.mayCloseAny) {
        answer(s.notHandedOver, { error: (pane.openedBy === ""
            ? "that editor pane is the person's"
            : "that editor pane was opened by another AI tool, or handed over to one")
            + ": an AI tool may close only the editor panes it opened or was handed over, unless the person"
            + " turns on \"" + env.closeAnyLabel + "\" in CRT Plus Settings > AI" })
        return
    }
    // Changes not saved: FAILED, as a reload over them is, with why. REFUSED
    // is for a request that is wrong in itself, or one too many (the daemon's
    // rate limit), and the helper words it so.
    if (pane.item.modified) {
        if (!own) {
            answer(s.failed, { error: "that editor pane has changes not saved, which are not yours: CRT Plus does"
                                       + " not let an AI tool throw them away. Ask the person" })
            return
        }
        if (orchestrator || args.discard !== true) {
            answer(s.failed, { error: "the editor pane has changes not saved: save them first (file_pane_save)"
                                      + (orchestrator ? ". An Orchestrator closes no pane with changes not saved, also"
                                                        + " not with discard"
                                                      : ", or give discard true to close it without them") })
            return
        }
    }
    env.close(pane.item, own && !orchestrator && args.discard === true, function(outcome) {
        if (outcome === "pane" || outcome === "tab")
            answer(s.ok, { closed: outcome })
        else if (outcome === "unsaved")
            answer(s.failed, { error: "the editor pane has changes not saved now, so it was left open" })
        else if (outcome === "last window")
            answer(s.failed, { error: "it is the only pane of the last tab of the last window, and closing it"
                                      + " would close CRT Plus: no AI tool does that. Ask the person" })
        else
            answer(s.noPane, { error: "the editor pane was closed" })
    })
}

/// FILE_ASK: the person's hand-over dialog for one of their file panes, as
/// BROWSER_ASK's for a browser pane, with the same rules: one another AI
/// tool holds is asked for too, the dialog naming that tool. It names the
/// file as well, so the ask ends when the pane shows another: a yes is never
/// for a file the dialog did not name.
function _ask(req, args, pane, env) {
    var s = env.statuses, answer = env.answer, asks = env.asks, limits = env.askLimits
    // The person's own panes are opened by "": nobody asks as them.
    if (!req.requester) {
        answer(s.refused, { error: "no tab asked" })
        return
    }
    var unknown = _unknownKey(args, ["reason"], "asking for an editor pane")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    var reason = _given(args.reason) ? args.reason : ""
    if (typeof reason !== "string" || (_given(args.reason) && reason === "")
            || BrowserTools._utf8Length(reason) > limits.reasonMax || /[\x00-\x1f\x7f]/.test(reason)) {
        answer(s.refused, { error: "reason must be 1 to " + limits.reasonMax
                                   + " bytes of text on one line, with no control characters" })
        return
    }
    if (!env.maySend) {
        answer(s.notAllowed, { error: "CRT Plus does not let AI tools type into other tabs, so it did not ask the"
                                      + " person; they can turn on \"" + env.switchLabel + "\" in CRT Plus Settings > AI" })
        return
    }
    var item = pane.item
    var handedOver = function() {
        return { file: pane.file, tab: pane.tab, path: item.path }
    }
    if (pane.openedBy === req.requester) {
        var already = handedOver()
        already.already = true
        answer(s.ok, already)
        return
    }
    // The AI tool that has it now (carryOut: its session still runs), or null.
    var holder = pane.openedBy !== "" ? (env.asker(pane.openedBy) || { title: "", program: "" }) : null
    for (var id in asks.waiting) {
        var waiting = asks.waiting[id]
        if (waiting.requester === req.requester || waiting.file === pane.file) {
            answer(s.refused, { error: waiting.requester === req.requester
                ? "you already have an ask waiting for the person; wait for the answer"
                : "that editor pane is being asked for already; wait for the person's answer" })
            return
        }
    }
    var now = Date.now()
    asks.denials = asks.denials.filter(function(d) { return d.until > now })
    if (asks.denials.some(function(d) { return d.requester === req.requester && d.file === pane.file })) {
        answer(s.notHandedOver, { error: "the person said no. Do not ask again for that editor pane unless they"
                                         + " tell you to" })
        return
    }

    var askId = "file-" + (++asks.count)
    var seconds = Math.max(1, Math.floor(req.timeoutMs / 1000))
    var settle, onGone, onPathChanged
    settle = function(outcome) {
        if (!asks.waiting[askId]) return
        delete asks.waiting[askId]
        if (outcome !== "gone") {
            item.gone.disconnect(onGone)
            item.pathChanged.disconnect(onPathChanged)
        }
        env.drop(askId)
        if (outcome === "allow") {
            item.openedBy = req.requester
            item.handedOver = true
            item.openedOrder = env.nextOrder()
            var result = handedOver()
            result.already = false
            answer(s.ok, result)
        } else if (outcome === "deny") {
            asks.denials.push({ requester: req.requester, file: pane.file, until: Date.now() + limits.cooldownMs })
            answer(s.notHandedOver, { error: "the person said no. Do not ask again for that editor pane unless"
                                             + " they tell you to" })
        } else if (outcome === "expired") {
            answer(s.timeout, { error: "the person did not answer within " + seconds
                                       + " seconds, so the editor pane was not handed over" })
        } else if (outcome === "another file") {
            answer(s.failed, { error: "the editor pane showed another file before the person answered, so it was"
                                      + " not handed over" })
        } else {
            answer(s.noPane, { error: "the editor pane was closed while the person decided" })
        }
    }
    onGone = function() { settle("gone") }
    onPathChanged = function() { settle("another file") }
    asks.waiting[askId] = { requester: req.requester, file: pane.file }
    item.gone.connect(onGone)
    item.pathChanged.connect(onPathChanged)
    var asker = env.asker(req.requester) || { title: "", program: "" }
    var ai = AiCatalog.aiOfProcess(asker.program)
    var holderAi = holder ? AiCatalog.aiOfProcess(holder.program) : null
    env.show({ askId: askId, kind: "file", secondsLeft: seconds, askerSession: req.requester,
               askerAi: ai ? ai.name : "", askerTitle: asker.title || "",
               targetTitle: pane.title, targetPath: item.path, reason: reason,
               held: holder !== null, holderAi: holderAi ? holderAi.name : "",
               holderTitle: holder ? holder.title || "" : "", settle: settle })
}

/// FILE_READ: where the pane is and what it shows (FilePaneView::agentRead);
/// with args.text, the text of lines args.from_line to args.to_line too,
/// its changes not saved included, at most args.max_chars of it.
function _read(args, pane, env) {
    var s = env.statuses, answer = env.answer, limits = env.limits
    var unknown = _unknownKey(args, ["text", "from_line", "to_line", "max_chars"], "reading an editor pane")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    if (_given(args.text) && typeof args.text !== "boolean") {
        answer(s.refused, { error: "text must be true or false" })
        return
    }
    var withText = args.text === true
    if (!withText && (_given(args.from_line) || _given(args.to_line) || _given(args.max_chars))) {
        answer(s.refused, { error: "from_line, to_line and max_chars go with text true" })
        return
    }
    for (var i = 0, keys = ["from_line", "to_line"]; i < keys.length; i++) {
        if (_given(args[keys[i]]) && !_whole(args[keys[i]], 1, 2147483647)) {
            answer(s.refused, { error: keys[i] + " must be a whole number from 1" })
            return
        }
    }
    if (_given(args.max_chars) && !_whole(args.max_chars, 1, limits.readMaxChars)) {
        answer(s.refused, { error: "max_chars must be a whole number from 1 to " + limits.readMaxChars })
        return
    }
    var read = pane.item.agentRead(withText, args.from_line || 0, args.to_line || 0,
                                   _given(args.max_chars) ? args.max_chars : limits.readDefaultChars)
    if (read.error) {
        answer(s.failed, { error: read.error })
        return
    }
    _answerOk(pane, env, read)
}

/// FILE_SHOW: the caret moved, a range selected or a line scrolled to the
/// top (FilePaneView::agentShow), without the keyboard; answered with the
/// pane as FILE_READ reads it then.
function _show(args, pane, env) {
    var s = env.statuses, answer = env.answer
    var keys = ["line", "column", "end_line", "end_column", "top_line"]
    var unknown = _unknownKey(args, keys, "showing a place in an editor pane")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    for (var i = 0; i < keys.length; i++) {
        if (_given(args[keys[i]]) && !_whole(args[keys[i]], 1, 2147483647)) {
            answer(s.refused, { error: keys[i] + " must be a whole number from 1" })
            return
        }
    }
    var error = pane.item.agentShow(args.line || 0, args.column || 0, args.end_line || 0, args.end_column || 0,
                                    args.top_line || 0)
    if (error !== "") {
        answer(s.failed, { error: error })
        return
    }
    _answerOk(pane, env, pane.item.agentRead(false, 0, 0, 0))
}

/// FILE_EDIT: args.text in place of lines args.from_line to args.to_line, or
/// of the whole text without them, as one step the pane's Undo takes back
/// (FilePaneView::agentEdit). args.to_line left out is args.from_line, a
/// line replaced, or, for one past the last line, args.from_line - 1: the
/// text added after the last. Not saved: the pane's text is then modified.
/// Only while the pane shows the file args.current_path names.
function _edit(args, pane, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, ["current_path", "text", "from_line", "to_line", "version"],
                              "editing an editor pane")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    if (typeof args.text !== "string") {
        answer(s.refused, { error: "text is required: the text to put in, \"\" to take the lines out" })
        return
    }
    if (_given(args.from_line) && !_whole(args.from_line, 1, 2147483647)) {
        answer(s.refused, { error: "from_line must be a whole number from 1" })
        return
    }
    if (_given(args.to_line) && (!_given(args.from_line) || !_whole(args.to_line, 0, 2147483647))) {
        answer(s.refused, { error: _given(args.from_line) ? "to_line must be a whole number from 0"
                                                           : "to_line goes with from_line" })
        return
    }
    // A text's version can be large, but stays a whole number a double holds.
    if (_given(args.version) && !(typeof args.version === "number" && Number.isSafeInteger(args.version)
                                  && args.version >= 0)) {
        answer(s.refused, { error: "version must be the version file_pane_read gave" })
        return
    }
    if (!_isCurrent(args, pane, env)) return
    var from = _given(args.from_line) ? args.from_line : 0
    var to = 0
    if (_given(args.to_line)) {
        to = args.to_line
    } else if (from > 0) {
        var lines = pane.item.agentRead(false, 0, 0, 0).lines
        to = typeof lines === "number" && from === lines + 1 ? from - 1 : from
    }
    var edited = pane.item.agentEdit(args.text, from, to, _given(args.version) ? args.version : -1)
    if (edited.error) {
        answer(s.failed, { error: edited.error })
        return
    }
    edited.dirty = pane.item.modified
    _answerOk(pane, env, edited)
}

/// FILE_SAVE: the text written to its file, or to args.path (Save As), over
/// another file there, or what another program wrote to its own meanwhile,
/// only with args.replace (FilePaneView::agentSave). Only while the pane shows
/// the file args.current_path names.
function _save(args, pane, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, ["current_path", "path", "replace"], "saving an editor pane")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    if (_given(args.path) && (typeof args.path !== "string" || args.path.charAt(0) !== "/")) {
        answer(s.refused, { error: "path must be absolute, starting with /" })
        return
    }
    if (_given(args.replace) && typeof args.replace !== "boolean") {
        answer(s.refused, { error: "replace must be true or false" })
        return
    }
    if (!_isCurrent(args, pane, env)) return
    var error = pane.item.agentSave(_given(args.path) ? args.path : "", args.replace === true)
    if (error !== "") {
        answer(s.failed, { error: error })
        return
    }
    _answerOk(pane, env, { path: pane.item.path, dirty: pane.item.modified })
}

/// FILE_RELOAD: the file read again from disk, as a change made on disk is
/// taken in (FilePaneView::agentReload): for text, a step the pane's Undo
/// takes back. Over changes not saved only with args.discard.
function _reload(args, pane, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, ["discard"], "reloading an editor pane")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    if (_given(args.discard) && typeof args.discard !== "boolean") {
        answer(s.refused, { error: "discard must be true or false" })
        return
    }
    if (pane.item.modified && args.discard !== true) {
        answer(s.failed, { error: "the editor pane has changes not saved: give discard true to read the file again"
                                   + " over them (the pane's Undo brings them back)" })
        return
    }
    var error = pane.item.agentReload()
    if (error !== "") {
        answer(s.failed, { error: error })
        return
    }
    _answerOk(pane, env, pane.item.agentRead(false, 0, 0, 0))
}

/// FILE_SET: how the pane shows its file (FilePaneView::agentSet): the
/// text's language, theme and background, the zoom, whether an SVG or
/// HTML file shows rendered, and the explorer and its folder.
function _set(args, pane, env) {
    var s = env.statuses, answer = env.answer
    var strings = ["language", "theme", "background", "custom_background", "zoom", "explorer_root"]
    var bools = ["explorer", "preview"]
    var unknown = _unknownKey(args, strings.concat(bools), "setting an editor pane")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    if (Object.keys(args).length === 0) {
        answer(s.refused, { error: "give what to set: " + strings.concat(bools).join(", ") })
        return
    }
    for (var i = 0; i < strings.length; i++) {
        if (_given(args[strings[i]]) && typeof args[strings[i]] !== "string") {
            answer(s.refused, { error: strings[i] + " must be text" })
            return
        }
    }
    for (var j = 0; j < bools.length; j++) {
        if (_given(args[bools[j]]) && typeof args[bools[j]] !== "boolean") {
            answer(s.refused, { error: bools[j] + " must be true or false" })
            return
        }
    }
    var settings = {}
    for (var key in args)
        if (_given(args[key])) settings[key] = args[key]
    var error = pane.item.agentSet(settings)
    if (error !== "") {
        answer(s.refused, { error: error })
        return
    }
    _answerOk(pane, env, pane.item.agentState())
}
