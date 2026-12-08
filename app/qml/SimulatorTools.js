// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

.pragma library
.import "AiCatalog.js" as AiCatalog
.import "BrowserTools.js" as BrowserTools
.import "SimulatorSharing.js" as Sharing
.import "utils.js" as Utils
// What an AI tool may do in simulator panes (MSG_BROWSER_REQ with a SIMULATOR_*
// action, shared/local_protocol.h), under the rules BrowserTools keeps for browser
// panes: which simulator pane a request means, whether the tool may act there,
// and carryOut, which decides a request and answers it. Nothing here touches a
// device: the pane does, as its own buttons do (SplitPane's simulatorComponent,
// its agent* functions), and carryOut asks the app for the panes
// (main.qml's _simulatorEnv).

/// Whether `action` is one of `actions`, the protocol's simulator actions by
/// name (SessionManagerBackend::simulatorActions).
function isAction(actions, action) {
    for (var name in actions)
        if (actions[name] === action) return true
    return false
}

/// A simulator pane as carryOut sees it: `item`, the pane's simulatorComponent
/// item, in the tab with id `tabId`; `title` is what the person's hand-over
/// dialog calls it, the pane's name or else its device's.
function paneOf(item, tabId) {
    var owning = item._owningPane
    var device = item.agentDeviceName()
    return { simulator: item.simulatorId, tab: tabId, openedBy: item.openedBy, openedOrder: item.openedOrder,
             title: owning && owning.paneName ? owning.paneName : device !== "" ? device : item.shownName,
             item: item }
}

/// The pane as SIMULATOR_LIST lists it to `requester`: its id and tab, what
/// the pane says of itself (agentState), and whether it is the requester's.
function entryOf(pane, requester) {
    var entry = { simulator: pane.simulator, tab: pane.tab }
    var state = pane.item.agentState()
    for (var key in state) entry[key] = state[key]
    entry.yours = !!requester && pane.openedBy === requester
    return entry
}

/// The simulator pane a request means among `panes` (paneOf each), as
/// { pane }, or why there is none, as { error }, as BrowserTools.resolve
/// finds a browser pane: the one with id `simulatorId`; named none, the one
/// `requester` opened last that is still open, else the only one in
/// `requesterTab`.
function resolve(panes, requester, requesterTab, simulatorId) {
    var i
    if (simulatorId) {
        for (i = 0; i < panes.length; i++)
            if (panes[i].simulator === simulatorId) return { pane: panes[i] }
        return { error: "no simulator pane has that id; it may have been closed" }
    }
    var last = null
    for (i = 0; i < panes.length; i++) {
        if (panes[i].openedBy === requester && (!last || panes[i].openedOrder > last.openedOrder))
            last = panes[i]
    }
    if (last) return { pane: last }
    var inTab = requesterTab ? panes.filter(function(p) { return p.tab === requesterTab }) : []
    if (inTab.length === 1) return { pane: inTab[0] }
    return { error: inTab.length === 0 ? "no simulator pane is open for you: open one first"
                                       : "your tab has more than one simulator pane: name one by its id" }
}

/// The device `name` names among `devices` (SimulatorDevices.devices), by its
/// udid, else its name as written, else its name in any case, as { udid };
/// or why none, as { error }.
function findDevice(devices, name) {
    var lower = name.toLowerCase()
    var byUdid = devices.filter(function(d) { return d.udid.toLowerCase() === lower })
    if (byUdid.length === 1) return { udid: byUdid[0].udid }
    var matches = devices.filter(function(d) { return d.name === name })
    if (matches.length === 0)
        matches = devices.filter(function(d) { return d.name.toLowerCase() === lower })
    if (matches.length === 1) return { udid: matches[0].udid }
    if (matches.length > 1) {
        return { error: "several simulated devices are named \"" + name + "\"; name one by its udid: "
                        + matches.map(function(d) { return d.name + " (" + d.os + "): " + d.udid }).join("; ") }
    }
    if (devices.length === 0) return { error: "no simulated device is named \"" + name + "\": there are none" }
    var names = []
    for (var i = 0; i < devices.length && names.length < 60; i++) {
        var shown = devices[i].name + " (" + devices[i].os + ")"
        if (names.indexOf(shown) === -1) names.push(shown)
    }
    return { error: "no simulated device is named \"" + name + "\"; the devices there are: " + names.join(", ") }
}

/// Decide an AI tool's simulator request and answer it through env.answer,
/// which answers once (BrowserTools.answerOnce): at once, or once the device
/// has done it. `req`: { requester, browserId (the simulator pane's id),
/// action, timeoutMs, args } as the daemon sent them. `env` is the app
/// (main.qml's _simulatorEnv): what BrowserTools.carryOut reads for asking,
/// closing and the Settings > AI switches (statuses, answer, tabOf, maySend,
/// switchLabel, mayClose, mayCloseAny, closeLabel, closeAnyLabel, asker, show,
/// drop, askLimits), and of its own: maySetAudioInput and audioInputLabel
/// (the Settings > AI switch for choosing a device's audio input), actions (simulatorActions), limits
/// (simulatorLimits), panes() (every simulator pane of every window, paneOf
/// each), devices(done) (look the simulated devices up again, then
/// done(devices, error) once with SimulatorDevices' devices and error),
/// lastDevice (the one the window bar's simulator button showed last),
/// open(paneSessionId, below, udid, openedBy, done) (split that pane with a
/// simulator pane showing that device; done(outcome, pane) once, as
/// BrowserTools' open), close(item, done) (as BrowserTools' close),
/// nextOrder() and asks (the simulator panes' own), and sharing, the app's
/// Simulator Sharing state (SimulatorSharing.create), or null without one.
function carryOut(req, env) {
    var a = env.actions, s = env.statuses, answer = env.answer
    var args = req.args || {}
    var action = req.action
    if (action === a.open) {
        _open(req, args, env)
        return
    }
    if (action === a.list) {
        _whenCurrent(env.panes(), false, function() {
            answer(s.ok, { panes: env.panes().map(function(p) {
                var entry = entryOf(p, req.requester)
                return env.sharing ? Sharing.annotate(env.sharing, entry, p) : entry
            }) })
        })
        return
    }
    if (action === a.borrow) {
        _borrow(req, args, env)
        return
    }
    if (action === a.shareReply || action === a.shareStatus || action === a["return"]) {
        _share(req, args, env)
        return
    }
    if (!isAction(a, action)) {
        answer(s.refused, { error: "this CRT Plus does not know that simulator action" })
        return
    }
    // Closing and asking reach past the requester's own panes, so the pane
    // is never guessed: it is named.
    if ((action === a.close || action === a.ask) && !req.browserId) {
        answer(s.refused, { error: "name the simulator pane by its id" })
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
    // A simulator pane is its opener's alone: the person's device may be
    // signed in to anything, and another AI tool's is that tool's work.
    if (!req.requester || pane.openedBy !== req.requester) {
        answer(s.notHandedOver, { error: pane.openedBy === ""
            ? "that simulator pane is the person's: an AI tool may use only the simulator panes it opened"
            : "that simulator pane was opened by another AI tool, which alone may use it" })
        return
    }
    // A device lent to another AI tool is that tool's until it comes back.
    var lent = env.sharing ? Sharing.lentFrom(env.sharing, pane, req.requester) : ""
    if (lent !== "") {
        answer(s.failed, { error: lent, lent: true })
        return
    }
    // A borrowed device stays in the pane it was lent in: showing another
    // there would keep the lender's device from coming back.
    if (action === a.show && _given(args.device) && env.sharing && Sharing.leaseOfPane(env.sharing, pane.item)) {
        answer(s.refused, { error: "this simulator pane shows " + pane.item.agentDeviceName() + ", which you borrow:"
                                   + " give it back with simulator_return before you show another device" })
        return
    }
    // Typing reaches the device's apps, which may be signed in, as typing
    // in a page does (BROWSER_TYPE).
    if (action === a.type && !env.maySend) {
        answer(s.notAllowed, { error: "AI tools may not type in a simulated device: the person can turn on \""
                                      + env.switchLabel + "\" in CRT Plus Settings > AI" })
        return
    }
    _whenCurrent([pane], true, function(gone) {
        if (gone) {
            answer(s.noPane, { error: "the simulator pane was closed" })
            return
        }
        // Answered here too when it throws: main.qml's carryOutBrowserRequest,
        // which does that, has returned by now.
        try {
            _act(req, args, pane, env)
        } catch (e) {
            answer(s.failed, { error: "CRT Plus could not carry that out" })
            throw e
        }
    })
}

// done(gone) once what each of `panes` says of its device is so now (the
// pane's agentCurrent) or the pane was closed, `gone` true when one was: one
// not shown follows its device only for an AI tool, longer with `use`, for
// one that goes on to use it. At once without panes.
function _whenCurrent(panes, use, done) {
    var open = panes.filter(function(p) { return p.item !== null })
    var left = open.length
    var gone = false
    if (left === 0) {
        done(false)
        return
    }
    open.forEach(function(p) {
        var item = p.item
        var onGone = function() {
            gone = true
            if (--left === 0) done(gone)
        }
        item.gone.connect(onGone)
        // Never called once the pane is gone.
        item.agentCurrent(use, function() {
            item.gone.disconnect(onGone)
            if (--left === 0) done(gone)
        })
    })
}

// A request carryOut lets the requester make, done in its `pane`.
function _act(req, args, pane, env) {
    var a = env.actions, s = env.statuses, answer = env.answer
    var action = req.action
    if (action === a.screenshot) _screenshot(req, args, pane, env)
    else if (action === a.tap || action === a.swipe || action === a.longPress) _touch(req, args, pane, env)
    else if (action === a.type) _type(req, args, pane, env)
    else if (action === a.press) _press(req, args, pane, env)
    else if (action === a.device) _device(req, args, pane, env)
    else if (action === a.appearance) _appearance(req, args, pane, env)
    else if (action === a.show) _show(req, args, pane, env)
    else if (action === a.audioInput) _audioInput(req, args, pane, env)
    else answer(s.refused, { error: "this CRT Plus does not know that simulator action" })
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

// `error`, the view's sentence, to follow a colon in the tool's; "" for none,
// which the tool leaves out. Its case is left as it is: it may start with a
// name, Xcode or CoreSimulator.
function _said(error) {
    return error || ""
}

/// The state of `pane`'s device, if its screen is live; else null, the
/// request answered BROWSER_FAILED with why.
function _liveState(pane, s, answer) {
    var state = pane.item.agentState()
    if (state.status === "live") return state
    answer(s.failed, { error: "its screen is not live: the pane says \"" + state.status + "\""
                              + (state.problem ? " (" + state.problem + ")" : "")
                              + "; list_simulator_panes says when it is live" })
    return null
}

/// Have the pane do something, `start(finish, settled)`, and answer with what
/// finish(status, result) gives; or, when the pane goes first with its tab or
/// pane, that it went, as BrowserTools' _run does. settled() says whether the
/// request is answered already: a step that waits on something else asks it
/// before it goes on.
function _run(pane, start, s, answer) {
    var settled = false
    var item = pane.item
    var onGone = function() {
        settled = true
        answer(s.noPane, { error: "the simulator pane was closed" })
    }
    item.gone.connect(onGone)
    var finish = function(status, result) {
        if (settled) return
        settled = true
        item.gone.disconnect(onGone)
        answer(status, result)
    }
    try {
        start(finish, function() { return settled })
    } catch (e) {
        if (!settled) {
            settled = true
            item.gone.disconnect(onGone)
        }
        throw e
    }
}

/// SIMULATOR_OPEN: split the pane args.pane names, the requester's own when
/// it names none, with a simulator pane showing args.device, else the device
/// the window bar's simulator button would show, that is the requester's. The
/// devices are looked up first, so a device made since is found.
function _open(req, args, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, ["pane", "direction", "device"], "opening a simulator pane")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    var where = _where(req, args, s, answer)
    if (!where) return
    env.devices(function(devices, error) {
        var udid = _deviceOf(args, devices, error, env, s, answer)
        if (udid !== "") _openPane(req, where, udid, env)
    })
}

// Where SIMULATOR_OPEN's pane goes, { pane, below }, from args.pane and
// args.direction, args.device checked with them; or null, the request
// answered with why.
function _where(req, args, s, answer) {
    var direction = _given(args.direction) ? args.direction : "right"
    if (direction !== "right" && direction !== "down") {
        answer(s.refused, { error: "direction must be \"right\" or \"down\"" })
        return null
    }
    var paneId = _given(args.pane) ? args.pane : req.requester
    if (typeof paneId !== "string" || paneId === "") {
        answer(s.refused, { error: "pane must be a terminal pane's id" })
        return null
    }
    if (_given(args.device) && (typeof args.device !== "string" || args.device === "")) {
        answer(s.refused, { error: "device must be a simulated device's name or udid" })
        return null
    }
    return { pane: paneId, below: direction === "down" }
}

// The udid of the device args.device names among `devices`, else the one the
// window bar's simulator button would show; or "", the request answered with
// why.
function _deviceOf(args, devices, error, env, s, answer) {
    if (devices.length === 0 && error) {
        answer(s.failed, { error: _said(error) })
        return ""
    }
    if (_given(args.device)) {
        var named = findDevice(devices, args.device)
        if (!named.udid) answer(s.refused, { error: named.error })
        return named.udid || ""
    }
    var udid = Utils.pickSimulatorDevice(devices, env.lastDevice)
    if (udid === "")
        answer(s.failed, { error: "no simulated device is available: make one in Xcode, or with xcrun simctl create" })
    return udid
}

// Split the pane `where` names with a simulator pane showing `udid`, the
// requester's, and answer with it.
function _openPane(req, where, udid, env) {
    var s = env.statuses, answer = env.answer
    env.open(where.pane, where.below, udid, req.requester, function(outcome, pane) {
        if (outcome === "ok")
            _whenCurrent([pane], true, function(gone) {
                if (gone) answer(s.noPane, { error: "the simulator pane was closed" })
                else answer(s.ok, entryOf(pane, req.requester))
            })
        else if (outcome === "no pane")
            answer(s.noPane, { error: "no terminal pane with that id is open in CRT Plus" })
        else if (outcome === "refused")
            answer(s.failed, { error: "that pane cannot be split now; ask again shortly" })
        else
            answer(s.failed, { error: "CRT Plus could not open the simulator pane" })
    })
}

/// Why Simulator Sharing cannot be used: the daemon that runs now does not
/// carry the notices it needs.
var restartText = "Simulator Sharing needs CRT Plus to be restarted fully -- the app and the session service"
                  + " behind it -- which the person does, at a time that suits them"

// Text `value` of one line, 1 to `max` bytes with no control characters, when
// given; why not, or "".
function _lineFault(value, name, max) {
    if (!_given(value)) return ""
    if (typeof value !== "string" || value === "" || BrowserTools._utf8Length(value) > max
            || /[\x00-\x1f\x7f]/.test(value))
        return name + " must be 1 to " + max + " bytes of text on one line, with no control characters"
    return ""
}

/// SIMULATOR_BORROW: open_simulator_pane and simulator_borrow from a helper
/// that knows Simulator Sharing. A device no other AI tool holds is opened as
/// SIMULATOR_OPEN opens it. One another holds is asked for (Sharing.request)
/// when the daemon carries the notices that tell the requester what comes of
/// it; without them open_simulator_pane opens it beside the holder's as
/// before, and simulator_borrow (args.borrow) says why it cannot be lent.
function _borrow(req, args, env) {
    var s = env.statuses, answer = env.answer, sh = env.sharing
    var unknown = _unknownKey(args, ["pane", "direction", "device", "reason", "because_person_asked", "person_said",
                                     "borrow"], "simulator_borrow")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    var where = _where(req, args, s, answer)
    if (!where) return
    var max = env.askLimits.reasonMax
    var fault = _lineFault(args.reason, "reason", max) || _lineFault(args.person_said, "person_said", max)
    if (fault === "" && _given(args.because_person_asked) && typeof args.because_person_asked !== "boolean")
        fault = "because_person_asked must be true or false"
    if (fault === "" && _given(args.borrow) && typeof args.borrow !== "boolean")
        fault = "borrow must be true or false"
    var byPerson = args.because_person_asked === true
    if (fault === "" && byPerson !== _given(args.person_said))
        fault = byPerson ? "because_person_asked needs person_said: the person's words, quoted"
                         : "person_said goes with because_person_asked: true"
    if (fault !== "") {
        answer(s.refused, { error: fault })
        return
    }
    env.devices(function(devices, error) {
        var udid = _deviceOf(args, devices, error, env, s, answer)
        if (udid === "") return
        var verdict = sh && req.requester ? Sharing.consider(sh, req.requester, udid) : { kind: "free" }
        if (verdict.kind === "held" && !sh.env.supported()) {
            if (args.borrow !== true) {
                _openPane(req, where, udid, env)
                return
            }
            answer(s.refused, { error: restartText + ". Until then " + _nameOf(devices, udid) + " stays with "
                                       + Sharing.tabName(sh, verdict.holder ? verdict.holder.openedBy : "")
                                       + ", and open_simulator_pane can show you another device.",
                                sharing: true })
            return
        }
        if (verdict.kind === "free") {
            _openPane(req, where, udid, env)
        } else if (verdict.kind === "borrowed") {
            var lent = env.panes().filter(function(p) { return p.item === verdict.lease.item })[0]
            _whenCurrent(lent ? [lent] : [], true, function(gone) {
                if (lent && !gone) answer(s.ok, Sharing.annotate(sh, entryOf(lent, req.requester), lent))
                else answer(s.noPane, { error: "the simulator pane you borrowed it in was closed" })
            })
        } else if (verdict.kind === "waiting") {
            answer(s.ok, { share: verdict.share })
        } else if (verdict.kind === "refused") {
            answer(s.failed, { error: verdict.error, sharing: true })
        } else {
            answer(s.ok, { share: Sharing.request(sh, req.requester, udid, _nameOf(devices, udid),
                                                  { pane: where.pane, below: where.below,
                                                    reason: args.reason || "", byPerson: byPerson,
                                                    personSaid: args.person_said || "" }) })
        }
    })
}

// The name of the device `udid` among `devices`, with its system.
function _nameOf(devices, udid) {
    var device = devices.filter(function(d) { return d.udid === udid })[0]
    if (!device) return udid
    return device.name + (device.os ? " (" + device.os + ")" : "")
}

/// SIMULATOR_SHARE_REPLY, SIMULATOR_SHARE_STATUS and SIMULATOR_RETURN: the
/// holder's answer, where the requester stands, and a device given back.
function _share(req, args, env) {
    var a = env.actions, s = env.statuses, answer = env.answer, sh = env.sharing
    var action = req.action
    if (!req.requester) {
        answer(s.refused, { error: "no tab asked" })
        return
    }
    if (!sh || !sh.env.supported()) {
        answer(s.refused, { error: restartText + "; until then no device is lent or borrowed." })
        return
    }
    var device = ""
    if (action !== a.shareStatus && _given(args.device)) {
        if (typeof args.device !== "string" || args.device === "") {
            answer(s.refused, { error: "device must be a simulated device's name or udid" })
            return
        }
        device = Sharing.udidNamed(sh, args.device)
        if (device === "") {
            answer(s.failed, { error: "no device of that name or udid is lent, borrowed or asked for now" })
            return
        }
    }
    var out
    if (action === a.shareStatus) {
        var unknownStatus = _unknownKey(args, [], "simulator_share_status")
        if (unknownStatus !== "") {
            answer(s.refused, { error: unknownStatus })
            return
        }
        answer(s.ok, Sharing.statusOf(sh, req.requester))
        return
    }
    if (action === a["return"]) {
        var unknownReturn = _unknownKey(args, ["device"], "simulator_return")
        if (unknownReturn !== "") {
            answer(s.refused, { error: unknownReturn })
            return
        }
        out = Sharing.giveBack(sh, req.requester, device)
    } else {
        var unknown = _unknownKey(args, ["answer", "minutes", "reason", "device"], "simulator_share_reply")
        if (unknown !== "") {
            answer(s.refused, { error: unknown })
            return
        }
        if (["yes", "no", "wait"].indexOf(args.answer) === -1) {
            answer(s.refused, { error: "answer must be yes, no or wait" })
            return
        }
        var most = env.limits.shareWaitMaxMinutes
        var minutes = 0
        if (args.answer === "wait") {
            minutes = args.minutes
            if (!Number.isInteger(minutes) || minutes < 1 || minutes > most) {
                answer(s.refused, { error: "wait needs minutes, a whole number from 1 to " + most })
                return
            }
        } else if (_given(args.minutes)) {
            answer(s.refused, { error: "minutes goes with answer wait" })
            return
        }
        var fault = _lineFault(args.reason, "reason", env.askLimits.reasonMax)
        if (fault !== "") {
            answer(s.refused, { error: fault })
            return
        }
        out = Sharing.reply(sh, req.requester, args.answer, minutes, args.reason || "", device)
    }
    if (out.error) answer(s.failed, { error: out.error })
    else answer(s.ok, out.result)
}

/// SIMULATOR_CLOSE, under the rules BROWSER_CLOSE has. The device runs on;
/// the pane shuts it down only while it is still booting it, unless another
/// pane shows it (simulatorComponent's _dropBoot).
function _close(req, args, pane, env) {
    var s = env.statuses, answer = env.answer
    if (Object.keys(args).length > 0) {
        answer(s.refused, { error: "closing a simulator pane takes no arguments" })
        return
    }
    if (!env.mayClose) {
        answer(s.notAllowed, { error: "AI tools may not close tabs or panes: the person can turn on \""
                                      + env.closeLabel + "\" in CRT Plus Settings > AI" })
        return
    }
    if ((!req.requester || pane.openedBy !== req.requester) && !env.mayCloseAny) {
        answer(s.notHandedOver, { error: (pane.openedBy === ""
            ? "that simulator pane is the person's"
            : "that simulator pane was opened by another AI tool, or handed over to one")
            + ": an AI tool may close only the simulator panes it opened or was handed over, unless the person"
            + " turns on \"" + env.closeAnyLabel + "\" in CRT Plus Settings > AI" })
        return
    }
    env.close(pane.item, function(outcome) {
        if (outcome === "pane" || outcome === "tab")
            answer(s.ok, { closed: outcome })
        else if (outcome === "last window")
            answer(s.failed, { error: "it is the only pane of the last tab of the last window, and closing it"
                                      + " would close CRT Plus: no AI tool does that. Ask the person" })
        else
            answer(s.noPane, { error: "the simulator pane was closed" })
    })
}

/// SIMULATOR_ASK: the person's hand-over dialog for one of their simulator
/// panes, as BROWSER_ASK's for a browser pane, with the same rules: one
/// another AI tool holds is asked for too, the dialog naming that tool.
function _ask(req, args, pane, env) {
    var s = env.statuses, answer = env.answer, asks = env.asks, limits = env.askLimits
    // The person's own panes are opened by "": nobody asks as them.
    if (!req.requester) {
        answer(s.refused, { error: "no tab asked" })
        return
    }
    var unknown = _unknownKey(args, ["reason"], "asking for a simulator pane")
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
        return { simulator: pane.simulator, tab: pane.tab, device: item.agentDeviceName(), udid: item.udid }
    }
    if (pane.openedBy === req.requester) {
        var already = handedOver()
        already.already = true
        answer(s.ok, already)
        return
    }
    // A lent device goes back by its lease (SimulatorSharing), which knows the
    // borrower's pane and the lender's by who opened them, so neither changes
    // hands meanwhile; annotate() marks both, as SIMULATOR_LIST shows them. A
    // pane of the person's is neither, even when it shows the same device.
    // The pane's own opener, not carryOut's: a lease outlives its borrower's
    // session until Simulator Sharing's next look ends it.
    var lease = env.sharing && item.openedBy !== "" ? Sharing.annotate(env.sharing, {}, pane) : {}
    if (lease.borrowed_from !== undefined || lease.lent_to !== undefined) {
        answer(s.refused, { error: "the device in that simulator pane is lent from one AI tool to another now;"
                                   + " ask again once it is back" })
        return
    }
    // The AI tool that has it now (carryOut: its session still runs), or null.
    var holder = pane.openedBy !== "" ? (env.asker(pane.openedBy) || { title: "", program: "" }) : null
    for (var id in asks.waiting) {
        var waiting = asks.waiting[id]
        if (waiting.requester === req.requester || waiting.simulator === pane.simulator) {
            answer(s.refused, { error: waiting.requester === req.requester
                ? "you already have an ask waiting for the person; wait for the answer"
                : "that simulator pane is being asked for already; wait for the person's answer" })
            return
        }
    }
    var now = Date.now()
    asks.denials = asks.denials.filter(function(d) { return d.until > now })
    if (asks.denials.some(function(d) { return d.requester === req.requester && d.simulator === pane.simulator })) {
        answer(s.notHandedOver, { error: "the person said no. Do not ask again for that simulator pane unless they"
                                         + " tell you to" })
        return
    }

    var askId = "simulator-" + (++asks.count)
    var seconds = Math.max(1, Math.floor(req.timeoutMs / 1000))
    var settle, onGone
    settle = function(outcome) {
        if (!asks.waiting[askId]) return
        delete asks.waiting[askId]
        if (outcome !== "gone") item.gone.disconnect(onGone)
        env.drop(askId)
        if (outcome === "allow") {
            item.openedBy = req.requester
            item.openedOrder = env.nextOrder()
            var result = handedOver()
            result.already = false
            answer(s.ok, result)
        } else if (outcome === "deny") {
            asks.denials.push({ requester: req.requester, simulator: pane.simulator,
                                until: Date.now() + limits.cooldownMs })
            answer(s.notHandedOver, { error: "the person said no. Do not ask again for that simulator pane unless"
                                             + " they tell you to" })
        } else if (outcome === "expired") {
            answer(s.timeout, { error: "the person did not answer within " + seconds
                                       + " seconds, so the simulator pane was not handed over" })
        } else {
            answer(s.noPane, { error: "the simulator pane was closed while the person decided" })
        }
    }
    onGone = function() { settle("gone") }
    asks.waiting[askId] = { requester: req.requester, simulator: pane.simulator }
    item.gone.connect(onGone)
    var asker = env.asker(req.requester) || { title: "", program: "" }
    var ai = AiCatalog.aiOfProcess(asker.program)
    var holderAi = holder ? AiCatalog.aiOfProcess(holder.program) : null
    env.show({ askId: askId, kind: "simulator", secondsLeft: seconds,
               askerAi: ai ? ai.name : "", askerTitle: asker.title || "",
               targetTitle: pane.title, targetDevice: item.agentDeviceName(), reason: reason,
               held: holder !== null, holderAi: holderAi ? holderAi.name : "",
               holderTitle: holder ? holder.title || "" : "", settle: settle })
}

/// SIMULATOR_SCREENSHOT: the frame the pane shows, as a PNG file.
function _screenshot(req, args, pane, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, [], "a screenshot")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    if (!_liveState(pane, s, answer)) return
    _run(pane, function(finish) {
        pane.item.agentScreenshot(function(ok, error, shot) {
            if (!ok) {
                finish(s.failed, { error: _said(error) })
                return
            }
            finish(s.ok, { path: shot.path, width: shot.width, height: shot.height,
                           point_width: shot.pointWidth, point_height: shot.pointHeight })
        })
    }, s, answer)
}

/// SIMULATOR_TAP, SIMULATOR_SWIPE and SIMULATOR_LONG_PRESS: a finger on the
/// screen, at points within it.
function _touch(req, args, pane, env) {
    var a = env.actions, s = env.statuses, answer = env.answer
    var action = req.action
    var names = action === a.tap ? ["x", "y"]
              : action === a.swipe ? ["x1", "y1", "x2", "y2", "duration_ms"]
              : ["x", "y", "duration_ms"]
    var unknown = _unknownKey(args, names, action === a.tap ? "a tap" : action === a.swipe ? "a swipe"
                                                                                       : "a long press")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    var points = names.filter(function(n) { return n !== "duration_ms" })
    for (var i = 0; i < points.length; i++) {
        var v = args[points[i]]
        if (typeof v !== "number" || !isFinite(v) || v < 0) {
            answer(s.refused, { error: points[i] + " must be a number of points, 0 or more" })
            return
        }
    }
    var least = action === a.longPress ? 1 : 0
    var max = env.limits.maxGestureMs
    var ms = action === a.longPress ? 1000 : 300
    if (action !== a.tap && _given(args.duration_ms)) {
        ms = args.duration_ms
        if (!Number.isInteger(ms) || ms < least || ms > max) {
            answer(s.refused, { error: "duration_ms must be a whole number from " + least + " to " + max })
            return
        }
    }
    var state = _liveState(pane, s, answer)
    if (!state) return
    for (i = 0; i < points.length; i++) {
        var limit = points[i].charAt(0) === "x" ? state.width : state.height
        if (args[points[i]] > limit) {
            answer(s.refused, { error: points[i] + " is outside the screen, which is " + state.width + " by "
                                       + state.height + " points as it is held now" })
            return
        }
    }
    _run(pane, function(finish) {
        var done = function(ok, error) {
            finish(ok ? s.ok : s.failed, ok ? {} : { error: _said(error) })
        }
        if (action === a.tap) pane.item.agentTap(args.x, args.y, done)
        else if (action === a.swipe) pane.item.agentSwipe(args.x1, args.y1, args.x2, args.y2, ms, done)
        else pane.item.agentLongPress(args.x, args.y, ms, done)
    }, s, answer)
}

// The characters of `text`, a character outside the BMP counted once.
function _characters(text) {
    var n = 0
    for (var i = 0; i < text.length; i++) {
        var c = text.charCodeAt(i)
        if (c >= 0xd800 && c < 0xdc00 && i + 1 < text.length) i++
        n++
    }
    return n
}

/// SIMULATOR_TYPE: text typed on the device's hardware keyboard, then a key
/// pressed. Text with a character no key types is refused before anything
/// is typed.
function _type(req, args, pane, env) {
    var s = env.statuses, answer = env.answer, limits = env.limits
    var unknown = _unknownKey(args, ["text", "key", "times"], "typing")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    var text = _given(args.text) ? args.text : ""
    if (_given(args.text) && (typeof text !== "string" || text === "" || _characters(text) > limits.typeMaxChars)) {
        answer(s.refused, { error: "text must be 1 to " + limits.typeMaxChars + " characters" })
        return
    }
    var keys = ["return", "tab", "escape", "backspace", "delete", "up", "down", "left", "right"]
    var key = _given(args.key) ? args.key : ""
    if (_given(args.key) && keys.indexOf(key) === -1) {
        answer(s.refused, { error: "key must be one of " + keys.join(", ") })
        return
    }
    var times = 1
    if (_given(args.times)) {
        times = args.times
        if (key === "" || !Number.isInteger(times) || times < 1 || times > limits.keyMaxTimes) {
            answer(s.refused, { error: key === "" ? "times is for key: give key with it"
                                                  : "times must be a whole number from 1 to " + limits.keyMaxTimes })
            return
        }
    }
    if (text === "" && key === "") {
        answer(s.refused, { error: "give text, key or both" })
        return
    }
    var at = text === "" ? -1 : pane.item.agentUntypableAt(text)
    if (at >= 0) {
        var c = String.fromCodePoint(text.codePointAt(at))
        answer(s.refused, { error: "no key of a U.S. keyboard types " + JSON.stringify(c) + " (character "
                                   + (_characters(text.substring(0, at)) + 1) + " of the text), so nothing was"
                                   + " typed: put such text on the device's pasteboard with xcrun simctl pbcopy "
                                   + pane.item.udid + " and paste it there" })
        return
    }
    if (!_liveState(pane, s, answer)) return
    _run(pane, function(finish) {
        pane.item.agentType(text, key, times, function(ok, error) {
            finish(ok ? s.ok : s.failed, ok ? {} : { error: _said(error) })
        })
    }, s, answer)
}

/// SIMULATOR_PRESS: one of the device's buttons.
function _press(req, args, pane, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, ["button"], "pressing a button")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    var buttons = ["home", "lock", "volume_up", "volume_down", "app_switcher"]
    if (buttons.indexOf(args.button) === -1) {
        answer(s.refused, { error: "button must be one of " + buttons.join(", ") })
        return
    }
    if (!_liveState(pane, s, answer)) return
    _run(pane, function(finish) {
        pane.item.agentPress(args.button, function(ok, error) {
            finish(ok ? s.ok : s.failed, ok ? {} : { error: _said(error) })
        })
    }, s, answer)
}

/// SIMULATOR_DEVICE: the device shaken, turned, folded, booted or shut down;
/// answered with the pane as it is then. A shutdown reaches every pane that
/// shows the device, so one is refused while a pane not the requester's
/// shows it.
function _device(req, args, pane, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, ["action"], "simulator_device")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    var actions = ["shake", "rotate_left", "rotate_right", "fold", "half_open", "open", "boot", "shut_down"]
    var action = args.action
    if (actions.indexOf(action) === -1) {
        answer(s.refused, { error: "action must be one of " + actions.join(", ") })
        return
    }
    var item = pane.item
    if (action === "shut_down") {
        var others = env.panes().filter(function(p) {
            return p.item !== item && p.item.udid === item.udid && p.openedBy !== req.requester
        })
        if (item.udid !== "" && others.length > 0) {
            answer(s.refused, { error: "another simulator pane, not yours, shows that device too, so it was not"
                                       + " shut down" })
            return
        }
    } else if (action !== "boot") {
        var state = _liveState(pane, s, answer)
        if (!state) return
        if ((action === "fold" || action === "half_open" || action === "open") && !state.foldable) {
            answer(s.refused, { error: "the device has no hinge: fold, half_open and open are for a foldable device" })
            return
        }
    }
    _run(pane, function(finish) {
        item.agentDevice(action, function(ok, error) {
            if (!ok) {
                finish(s.failed, { error: _said(error) })
                return
            }
            // Again: a boot or a shutdown may outlast the pane's following.
            _whenCurrent([pane], true, function(gone) {
                if (!gone) finish(s.ok, entryOf(pane, req.requester))
            })
        })
    }, s, answer)
}

/// SIMULATOR_APPEARANCE: the appearance the pane gives its device.
function _appearance(req, args, pane, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, ["appearance"], "setting the appearance")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    var appearances = ["unchanged", "auto", "dark", "light"]
    var appearance = args.appearance
    if (appearances.indexOf(appearance) === -1) {
        answer(s.refused, { error: "appearance must be one of " + appearances.join(", ") })
        return
    }
    _run(pane, function(finish) {
        pane.item.agentAppearance(appearance, function(given, error) {
            if (error) finish(s.failed, { error: _said(error) })
            else finish(s.ok, { appearance: appearance, given: given })
        })
    }, s, answer)
}

/// SIMULATOR_SHOW: another device shown in the pane, looked up first as
/// SIMULATOR_OPEN looks it up, or its screen zoomed; answered with the pane
/// as it is then.
function _show(req, args, pane, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, ["device", "zoom"], "simulator_show")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    var zooms = ["fit", "point", "pixel"]
    var zoom = _given(args.zoom) ? args.zoom : ""
    if (_given(args.zoom) && zooms.indexOf(zoom) === -1) {
        answer(s.refused, { error: "zoom must be one of " + zooms.join(", ") })
        return
    }
    if (_given(args.device) && (typeof args.device !== "string" || args.device === "")) {
        answer(s.refused, { error: "device must be a simulated device's name or udid" })
        return
    }
    if (!_given(args.device) && zoom === "") {
        answer(s.refused, { error: "give device, zoom or both" })
        return
    }
    _run(pane, function(finish, settled) {
        var show = function(udid) {
            pane.item.agentShow(udid, zoom)
            // Again: it may be another device now.
            _whenCurrent([pane], true, function(gone) {
                if (!gone) finish(s.ok, entryOf(pane, req.requester))
            })
        }
        if (!_given(args.device)) {
            show("")
            return
        }
        env.devices(function(devices, error) {
            if (settled()) return
            if (devices.length === 0 && error) {
                finish(s.failed, { error: _said(error) })
                return
            }
            var named = findDevice(devices, args.device)
            if (named.udid) show(named.udid)
            else finish(s.refused, { error: named.error })
        })
    }, s, answer)
}

/// SIMULATOR_AUDIO_INPUT: which of the Mac's audio inputs the pane's device
/// hears, for its microphone, and the ones it can hear; with args.input, the
/// device made to hear that one first, as the header's audio input menu
/// does: one of those, by its name or uid, or "default" for the Mac's
/// default input, whichever that is at the time. The Mac's own default input
/// is left as it is. Booted or not. Answered with _audioInputResult.
function _audioInput(req, args, pane, env) {
    var s = env.statuses, answer = env.answer
    var unknown = _unknownKey(args, ["input"], "simulator_audio_input")
    if (unknown !== "") {
        answer(s.refused, { error: unknown })
        return
    }
    if (_given(args.input) && (typeof args.input !== "string" || args.input === "")) {
        answer(s.refused, { error: "input must be one of the Mac's audio inputs, by its name or uid, or \"default\"" })
        return
    }
    // Reading the inputs is always allowed; choosing one is behind its own
    // switch, since any input can be chosen, a loopback of the Mac's sound too.
    if (_given(args.input) && !env.maySetAudioInput) {
        answer(s.notAllowed, { error: "AI tools may not choose the audio input of a simulated device: the person can turn on \""
                                      + env.audioInputLabel + "\" in CRT Plus Settings > AI" })
        return
    }
    _run(pane, function(finish, settled) {
        // The inputs first, so that one is found by its name.
        pane.item.agentAudioInput(null, function(ok, error, state) {
            if (settled()) return
            if (!ok) {
                finish(s.failed, { error: _said(error) })
                return
            }
            if (!_given(args.input)) {
                finish(s.ok, _audioInputResult(state))
                return
            }
            var named = _findAudioInput(state.inputs || [], args.input)
            if (named.error) {
                finish(s.refused, { error: named.error })
                return
            }
            pane.item.agentAudioInput(named.uid, function(ok, error, after) {
                if (ok) finish(s.ok, _audioInputResult(after))
                else finish(s.failed, { error: _said(error) })
            })
        })
    }, s, answer)
}

/// The Mac's audio input `name` names among `inputs` (agentAudioInput's
/// state.inputs), as findDevice finds a device: "default", in any case, for
/// the Mac's default input (uid ""); else by its uid, else its name as
/// written, else its name in any case. As { uid }, or why none, as { error }.
function _findAudioInput(inputs, name) {
    var lower = name.toLowerCase()
    if (lower === "default") return { uid: "" }
    var byUid = inputs.filter(function(d) { return d.uid === name })
    if (byUid.length === 1) return { uid: byUid[0].uid }
    var matches = inputs.filter(function(d) { return d.name === name })
    if (matches.length === 0)
        matches = inputs.filter(function(d) { return d.name.toLowerCase() === lower })
    if (matches.length === 1) return { uid: matches[0].uid }
    if (matches.length > 1) {
        return { error: "several of the Mac's audio inputs are named \"" + name + "\"; name one by its uid: "
                        + matches.map(function(d) { return d.uid }).join(", ") }
    }
    var listed = inputs.map(function(d) { return "\"" + d.name + "\" (" + d.uid + ")" })
    return { error: "the Mac has no audio input named \"" + name + "\"; "
                    + (listed.length > 0 ? "it has " + listed.join(", ") + ", and" : "it has none but")
                    + " \"default\" for its default input" }
}

/// What SIMULATOR_AUDIO_INPUT answers, from agentAudioInput's `state`: input,
/// the uid of the Mac's input the device hears, or "default" for the Mac's
/// default input; name, that input's name, the Mac's default input's now for
/// "default" ("" when the Mac has none); and inputs, the Mac's audio inputs,
/// each { uid, name, mac_default }.
function _audioInputResult(state) {
    var inputs = state.inputs || [], heard = state.input || "", name = ""
    for (var i = 0; i < inputs.length; i++)
        if (heard === "" ? inputs[i].macDefault : inputs[i].uid === heard) name = inputs[i].name
    return { input: heard === "" ? "default" : heard, name: name,
             inputs: inputs.map(function(d) { return { uid: d.uid, name: d.name, mac_default: !!d.macDefault } }) }
}
