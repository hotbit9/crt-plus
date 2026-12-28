.pragma library
.import "AiCatalog.js" as AiCatalog
// What an AI tool may do in browser panes (MSG_BROWSER_REQ), as plain
// functions: the addresses it may open, which browser pane a request means,
// whether the tool may act there, and carryOut, which decides a request and
// answers it. Nothing here finds a pane or touches a page by itself: carryOut
// asks the app for each (main.qml's _browserEnv).

/// A function of (status, result) that calls `send` with them the first time
/// it is called, and does nothing after: every request is answered exactly
/// once, also when its pane closes while the page is at it and the page
/// answers anyway.
function answerOnce(send) {
    var answered = false
    return function(status, result) {
        if (answered) return
        answered = true
        send(status, result)
    }
}

/// Whether an AI tool may open `url` in a browser pane: a web page (http or
/// https, with a host), a file on this computer (file:///...), an about:
/// page or a data: page, written without spaces or control characters: the
/// schemes NativeWebView's BROWSER_NAVIGATE takes. The page would load
/// an address of any other scheme too, javascript: among them.
function openableUrl(url) {
    if (typeof url !== "string" || url === "" || /[\s\x00-\x1f\x7f]/.test(url)) return false
    var scheme = /^([a-z][a-z0-9+.-]*):/i.exec(url)
    if (!scheme) return false
    switch (scheme[1].toLowerCase()) {
    case "http":
    case "https": return /^https?:\/\/(?:[^@\/?#]*@)?[^:\/?#@]/i.test(url)
    case "file":  return /^file:\/\/\//i.test(url)
    case "about":
    case "data":  return true
    }
    return false
}

/// A browser pane as carryOut sees it: `page`, the pane's NativeWebView
/// (SplitPane's browserComponent), in the tab with id `tabId`.
function paneOf(page, tabId) {
    return { browser: page.browserId, tab: tabId, url: String(page.url), title: page.title || "",
             openedBy: page.openedBy, openedOrder: page.openedOrder, handedOver: page.handedOver, page: page }
}

/// Whether `requester` opened `pane` itself, of any kind (paneOf), and still
/// has it: not one handed over to it.
function openedItself(pane, requester) {
    return !!requester && pane.openedBy === requester && !pane.handedOver
}

/// Why an Orchestrator's close of a pane is refused that it did not open
/// itself, whatever the Settings > AI switches let AI tools close (rule 8 of
/// Orchestrator.js, kept here).
var orchestratorClosesOwn = "you are your tab's Orchestrator, which may close only panes it opened itself, not one of"
                            + " the person's, another AI tool's or one handed over to you. Ask the person to close it"

/// Where a new pane goes, of any kind, from the `pane` and `direction` a tool
/// named (TerminalTabs._spotForAgent): the side it named, else the better side
/// of the pane it named, else wherever is best; "" for a side there is not.
function placeOf(args) {
    if (args.direction !== undefined && args.direction !== null)
        return args.direction === "right" || args.direction === "down" ? args.direction : ""
    return args.pane !== undefined && args.pane !== null ? "side" : "any"
}

/// Why no pane was opened, of any kind, for open's `outcome` "limit" or "no
/// room"; "" for the others.
function notOpened(outcome, env) {
    if (outcome === "limit")
        return "you are your tab's Orchestrator, and as many panes you opened are open as Settings > AI allows, "
             + env.paneLimit + ": reuse one of them, or close one whose task is done"
    if (outcome === "no room")
        return "no pane you may split in this tab is large enough for two that can be read: reuse a pane, close one"
             + " that is no longer needed, or open a tab with open_tab. To split one all the same, name its pane_id"
             + " and a direction"
    return ""
}

/// The browser pane a request means among `panes` (paneOf each), as
/// { pane }, or why there is none, as { error }: the one with id
/// `browserId`; named none, the one `requester` opened last that is still
/// open, else the only one in `requesterTab`, the tab the requester runs in
/// (null when it runs in none).
function resolve(panes, requester, requesterTab, browserId) {
    var i
    if (browserId) {
        for (i = 0; i < panes.length; i++)
            if (panes[i].browser === browserId) return { pane: panes[i] }
        return { error: "no browser pane has that id; it may have been closed" }
    }
    var last = null
    for (i = 0; i < panes.length; i++) {
        if (panes[i].openedBy === requester && (!last || panes[i].openedOrder > last.openedOrder))
            last = panes[i]
    }
    if (last) return { pane: last }
    var inTab = requesterTab ? panes.filter(function(p) { return p.tab === requesterTab }) : []
    if (inTab.length === 1) return { pane: inTab[0] }
    return { error: inTab.length === 0 ? "no browser pane is open for you: open one first"
                                       : "your tab has more than one browser pane: name one by its id" }
}

/// Decide an AI tool's browser request and answer it through env.answer,
/// which answers once (answerOnce): at once, or once the page has done the
/// action. `req`: { requester, browserId, action, timeoutMs, args } as the
/// daemon sent them. `env` is the app (main.qml's _browserEnv): actions and
/// statuses (the protocol's numbers by name), answer(status, result),
/// panes() (every browser pane of every window, paneOf each), tabOf(sessionId)
/// (the id of the tab whose pane runs that session, null when none),
/// open(paneSessionId, place, url, openedBy, done) (split that pane, or
/// another of its tab, with a browser pane opening url, as placeOf says;
/// done(outcome, pane) once, outcome "ok", "no pane", "refused", "limit", "no
/// room" or "failed"), isOrchestrator(sessionId) (whether that session's pane
/// is its tab's Orchestrator), paneLimit (the panes one may have open, 0 for no
/// limit), and maySend and switchLabel: the Settings
/// switch that lets AI tools type into tabs, and its name. For close and
/// ask: mayClose, mayCloseAny, closeLabel and closeAnyLabel (whether the
/// requester may close any pane, and one not its own; and the names of the
/// switches that let AI tools do so),
/// close(page, done) (close that page's pane as an AI tool's close of a
/// pane; done(outcome) once, outcome "pane", "tab", "last window" or
/// "gone"), asker(sessionId) ({ title, program } of the requester's tab
/// and pane, or null), show(ask) and drop(askId) (the person's hand-over
/// dialog, HandoverDialog's enqueue and drop), askLimits ({ reasonMax,
/// cooldownMs }), nextOrder() (the order of a page an AI tool now has, as
/// open gives it) and asks ({ waiting: {}, denials: [], count: 0 }, kept
/// by the app between requests). For link: opensLinks (Settings > Web >
/// Open links in a browser pane) and link(paneSessionId, url, deadline, done)
/// (open url as a click on a link in that pane's terminal does, unless
/// Date.now() is past deadline by then; done(outcome) once, outcome "ok",
/// "no pane", "late" or "failed").
function carryOut(req, env) {
    var a = env.actions, s = env.statuses, answer = env.answer
    var args = req.args || {}
    var action = req.action
    if (action === a.open) {
        _open(req, args, env)
        return
    }
    if (action === a.list) {
        answer(s.ok, { panes: env.panes().map(function(p) {
            return { browser: p.browser, tab: p.tab, url: p.url, title: p.title, yours: p.openedBy === req.requester }
        }) })
        return
    }
    if (action === a.link) {
        _link(req, args, env)
        return
    }
    if (!_isAction(a, action)) {
        answer(s.refused, { error: "this CRT Plus does not know that browser action" })
        return
    }
    // Closing and asking reach past the requester's own panes, so the pane
    // is never guessed: it is named.
    if ((action === a.close || action === a.ask) && !req.browserId) {
        answer(s.refused, { error: "name the browser pane by its id" })
        return
    }
    var found = resolve(env.panes(), req.requester, env.tabOf(req.requester), req.browserId)
    if (!found.pane) {
        answer(s.noPane, { error: found.error })
        return
    }
    var pane = found.pane
    // An AI tool holds a browser pane only while its session runs in a tab,
    // as a tab handed over to one goes back when its pane closes. One whose
    // pane closed, or that ended with the daemon -- a restore gives its pane
    // a new session, and no session id is ever minted again -- holds nothing:
    // the page is the person's again, theirs to hand over (_ask). Not written
    // to the page: a session in no tab only for now, as while its tab is
    // being restored, holds it again once it is back.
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
    // A browser pane is its opener's alone: the person's pages may be signed
    // in to anything, and another AI tool's are that tool's work.
    if (!req.requester || pane.openedBy !== req.requester) {
        answer(s.notHandedOver, { error: pane.openedBy === ""
            ? "that browser pane is the person's: an AI tool may use only the browser panes it opened"
            : "that browser pane was opened by another AI tool, which alone may use it" })
        return
    }
    // What acts on a page that may be signed in. An upload hands the page
    // files of the person's, which it may send on at once.
    if ((action === a.type || action === a.select || action === a.press || action === a.eval
         || action === a.dialog || action === a.upload) && !env.maySend) {
        answer(s.notAllowed, { error: "AI tools may not type, choose options, press keys, run scripts, answer dialogs or "
                                      + "upload files in a page: the person can turn on \""
                                      + env.switchLabel + "\" in CRT Plus Settings > AI" })
        return
    }
    _run(pane.page, action, args, req.timeoutMs, s, answer)
}

// Whether `action` is one of `actions`, the protocol's browser actions by name.
function _isAction(actions, action) {
    for (var name in actions)
        if (actions[name] === action) return true
    return false
}

/// BROWSER_OPEN: split the pane args.pane names, or for one where it is best,
/// with a browser pane at args.url that is the requester's.
function _open(req, args, env) {
    var s = env.statuses, answer = env.answer
    if (!openableUrl(args.url)) {
        answer(s.refused, { error: "url must be an http or https address, a file:/// path or an about: page" })
        return
    }
    var place = placeOf(args)
    if (place === "") {
        answer(s.refused, { error: "direction must be \"right\" or \"down\"" })
        return
    }
    var paneId = args.pane === undefined || args.pane === null ? req.requester : args.pane
    if (typeof paneId !== "string" || paneId === "") {
        answer(s.refused, { error: "pane must be a terminal pane's id" })
        return
    }
    env.open(paneId, place, args.url, req.requester, function(outcome, pane) {
        if (outcome === "ok")
            answer(s.ok, { browser: pane.browser, tab: pane.tab, url: pane.url })
        else if (notOpened(outcome, env) !== "")
            answer(s.failed, { error: notOpened(outcome, env) })
        else if (outcome === "no pane")
            answer(s.noPane, { error: "no terminal pane with that id is open in CRT Plus" })
        else if (outcome === "refused")
            answer(s.failed, { error: "that pane cannot be split now; ask again shortly" })
        else
            answer(s.failed, { error: "CRT Plus could not open the browser pane" })
    })
}

/// BROWSER_LINK: a web page a program in the requester's pane opened, as
/// a sign-in page is, shown as a click on a link in that pane shows it: in
/// its tab's browser pane, or a new one beside it. The page is the
/// person's, so it needs no hand-over. Refused while links open in the
/// default browser, which then opens it instead. Shown only within
/// req.timeoutMs of when it was asked: after that the program is told it
/// timed out, by this answer or the daemon's, and opens it in the default
/// browser, so showing it here too would open it twice.
function _link(req, args, env) {
    var s = env.statuses, answer = env.answer
    if (!env.opensLinks) {
        answer(s.refused, { error: "links open in the default browser" })
        return
    }
    if (!openableUrl(args.url) || !/^https?:/i.test(args.url)) {
        answer(s.refused, { error: "url must be an http or https address" })
        return
    }
    if (!req.requester) {
        answer(s.noPane, { error: "no terminal pane asked for it" })
        return
    }
    // Counted from when crtplus sent it (args.sent_ms, by this Mac's clock),
    // not from now: the request may have waited unread while CRT Plus was busy,
    // and the daemon's deadline runs from when it passed it on. A time later
    // than now is not believed, and without one it counts from now.
    var now = Date.now()
    var asked = typeof args.sent_ms === "number" && isFinite(args.sent_ms) && args.sent_ms <= now
              ? args.sent_ms : now
    env.link(req.requester, args.url, asked + req.timeoutMs, function(outcome) {
        if (outcome === "ok")
            answer(s.ok, {})
        else if (outcome === "no pane")
            answer(s.noPane, { error: "no terminal pane with that id is open in CRT Plus" })
        else if (outcome === "late")
            answer(s.timeout, { error: "CRT Plus could not show the page in time" })
        else
            answer(s.failed, { error: "CRT Plus could not open the page" })
    })
}

/// BROWSER_CLOSE, under the rules an AI tool's close of a pane has: the
/// switch that lets AI tools close tabs, and a pane not the requester's
/// only with the one that lets them close any; and an Orchestrator's only of
/// a pane it opened itself, also without the switch when the person set it
/// (main.qml aiMayClose). Its tab goes with it when it is the only pane
/// there, but never the last tab of the last window.
function _close(req, args, pane, env) {
    var s = env.statuses, answer = env.answer
    if (Object.keys(args).length > 0) {
        answer(s.refused, { error: "closing a browser pane takes no arguments" })
        return
    }
    if (!env.mayClose) {
        answer(s.notAllowed, { error: "AI tools may not close tabs or panes: the person can turn on \""
                                      + env.closeLabel + "\" in CRT Plus Settings > AI" })
        return
    }
    if (env.isOrchestrator(req.requester) && !openedItself(pane, req.requester)) {
        answer(s.notHandedOver, { error: orchestratorClosesOwn })
        return
    }
    if ((!req.requester || pane.openedBy !== req.requester) && !env.mayCloseAny) {
        answer(s.notHandedOver, { error: (pane.openedBy === ""
            ? "that browser pane is the person's"
            : "that browser pane was opened by another AI tool, or handed over to one")
            + ": an AI tool may close only the browser panes it opened or was handed over, unless the person"
            + " turns on \"" + env.closeAnyLabel + "\" in CRT Plus Settings > AI" })
        return
    }
    env.close(pane.page, function(outcome) {
        if (outcome === "pane" || outcome === "tab")
            answer(s.ok, { closed: outcome })
        else if (outcome === "last window")
            answer(s.failed, { error: "it is the only pane of the last tab of the last window, and closing it"
                                      + " would close CRT Plus: no AI tool does that. Ask the person" })
        else
            answer(s.noPane, { error: "the browser pane was closed" })
    })
}

/// BROWSER_ASK: the person's hand-over dialog for one of their browser
/// panes, under the rules a tab's ask has. On yes the page is the
/// requester's, as one it opened; one ask per requester and per pane waits
/// at a time, and the person's no stands for askLimits.cooldownMs. Unlike a
/// tab, a pane another AI tool holds is asked for too, the dialog naming
/// that tool: a browser pane has no Take Back from AI, so the dialog is
/// where the person moves it from one AI tool to another.
function _ask(req, args, pane, env) {
    var s = env.statuses, answer = env.answer, asks = env.asks, limits = env.askLimits
    // The person's own pages are opened by "": nobody asks as them.
    if (!req.requester) {
        answer(s.refused, { error: "no tab asked" })
        return
    }
    for (var key in args) {
        if (key !== "reason") {
            answer(s.refused, { error: "asking for a browser pane takes only a reason" })
            return
        }
    }
    var reason = args.reason === undefined || args.reason === null ? "" : args.reason
    if (typeof reason !== "string" || (args.reason !== undefined && args.reason !== null && reason === "")
            || _utf8Length(reason) > limits.reasonMax || /[\x00-\x1f\x7f]/.test(reason)) {
        answer(s.refused, { error: "reason must be 1 to " + limits.reasonMax
                                   + " bytes of text on one line, with no control characters" })
        return
    }
    if (!env.maySend) {
        answer(s.notAllowed, { error: "CRT Plus does not let AI tools type into other tabs, so it did not ask the"
                                      + " person; they can turn on \"" + env.switchLabel + "\" in CRT Plus Settings > AI" })
        return
    }
    var page = pane.page
    var handedOver = function() {
        return { browser: pane.browser, tab: pane.tab, url: String(page.url) }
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
        if (waiting.requester === req.requester || waiting.browser === pane.browser) {
            answer(s.refused, { error: waiting.requester === req.requester
                ? "you already have an ask waiting for the person; wait for the answer"
                : "that browser pane is being asked for already; wait for the person's answer" })
            return
        }
    }
    var now = Date.now()
    asks.denials = asks.denials.filter(function(d) { return d.until > now })
    if (asks.denials.some(function(d) { return d.requester === req.requester && d.browser === pane.browser })) {
        answer(s.notHandedOver, { error: "the person said no. Do not ask again for that browser pane unless they"
                                         + " tell you to" })
        return
    }

    var askId = "browser-" + (++asks.count)
    var seconds = Math.max(1, Math.floor(req.timeoutMs / 1000))
    var settle, onGone
    settle = function(outcome) {
        if (!asks.waiting[askId]) return
        delete asks.waiting[askId]
        if (outcome !== "gone") page.gone.disconnect(onGone)
        env.drop(askId)
        if (outcome === "allow") {
            page.openedBy = req.requester
            page.openedOrder = env.nextOrder()
            page.handedOver = true
            var result = handedOver()
            result.already = false
            answer(s.ok, result)
        } else if (outcome === "deny") {
            asks.denials.push({ requester: req.requester, browser: pane.browser, until: Date.now() + limits.cooldownMs })
            answer(s.notHandedOver, { error: "the person said no. Do not ask again for that browser pane unless"
                                             + " they tell you to" })
        } else if (outcome === "expired") {
            answer(s.timeout, { error: "the person did not answer within " + seconds
                                       + " seconds, so the browser pane was not handed over" })
        } else {
            answer(s.noPane, { error: "the browser pane was closed while the person decided" })
        }
    }
    onGone = function() { settle("gone") }
    asks.waiting[askId] = { requester: req.requester, browser: pane.browser }
    page.gone.connect(onGone)
    var asker = env.asker(req.requester) || { title: "", program: "" }
    var ai = AiCatalog.aiOfProcess(asker.program)
    var holderAi = holder ? AiCatalog.aiOfProcess(holder.program) : null
    env.show({ askId: askId, kind: "browser", secondsLeft: seconds, askerSession: req.requester,
               askerAi: ai ? ai.name : "", askerTitle: asker.title || "",
               targetTitle: pane.title, targetUrl: pane.url, reason: reason,
               held: holder !== null, holderAi: holderAi ? holderAi.name : "",
               holderTitle: holder ? holder.title || "" : "", settle: settle })
}

// The bytes `text` takes as UTF-8, for askLimits.reasonMax.
function _utf8Length(text) {
    var n = 0
    for (var i = 0; i < text.length; i++) {
        var c = text.charCodeAt(i)
        if (c < 0x80) n += 1
        else if (c < 0x800) n += 2
        else if (c >= 0xd800 && c < 0xdc00) { n += 4; i++ }
        else n += 3
    }
    return n
}

/// Have `page` carry out `action` and answer what it answers; or, when the
/// page goes first with its pane or tab, that it went, as the page itself
/// would: it answers BROWSER_NO_PANE as it goes, but only while the QML
/// engine lives, and not before this side has seen it go.
function _run(page, action, args, timeoutMs, s, answer) {
    var settled = false
    var onGone = function() {
        settled = true
        answer(s.noPane, { error: "the browser pane was closed" })
    }
    page.gone.connect(onGone)
    try {
        page.runAction(action, args, timeoutMs, function(status, result) {
            if (settled) return
            settled = true
            page.gone.disconnect(onGone)
            answer(status, result !== null && typeof result === "object" ? result : {})
        })
    } catch (e) {
        if (!settled) page.gone.disconnect(onGone)
        throw e
    }
}
