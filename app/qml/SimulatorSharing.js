// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

.pragma library
.import "AiCatalog.js" as AiCatalog
// Simulator Sharing: an AI tool (the borrower) that wants a simulated device
// another AI tool holds borrows it for a while, rather than booting a device
// more, and gives it back when its task ends. The holder of a device is the
// AI tool that opened the simulator pane showing it last (or was handed it
// over), while an AI tool still runs in that tab; a device only the person's
// panes show has none, and is not lent.
//
// A borrower asks (request). The person is asked first, in the hand-over
// dialog, unless the borrower says they told it to; with no answer in ASK_MS
// the holder is asked, by a notice it answers with simulator_share_reply
// (reply) in ASK_MS, no answer counting as no. A yes lends the device now: the
// borrower gets a simulator pane of its own on it, and the holder's simulator
// tools refuse it (lentFrom) until it comes back -- when the borrower's turn
// ends, it gives it back (giveBack), its pane closes or its AI tool goes. A no
// looks for another device: a booted one no pane shows, else one of the same
// model that is shut down, which the new pane boots; with none the borrower
// waits in line. A wait of some minutes keeps it first in line: the device
// comes to it as soon as the holder is idle or gone, and when the minutes are
// up the holder is asked again. Every device has its own line, first come
// first served, and on each return the device goes straight to the next in
// it. Only the head of a line is asked anything; those behind it wait.
//
// Everything the AI tools learn of it after their request comes in notices
// from CRT Plus (MSG_TAB_NOTICE), so sharing is only offered by a daemon that
// carries them (env.supported()). Nothing here touches a device or a pane: env
// does (main.qml's _sharingEnv), and tick() moves the lines on, once a second
// while anything is lent or waited for.
//
// env: now() in ms; supported(); notice(sessionId, text), false when it could
// not be sent; panes(), every simulator pane (SimulatorTools.paneOf each);
// devices(done) as SimulatorTools' env has it; open(paneSessionId, place,
// udid, openedBy, done(outcome, pane)) and close(item, done(outcome)) as
// there; show(ask) and drop(askId, outcome), the person's dialog
// (HandoverDialog, kind "share"); who(sessionId), the pane running it as
// { title, program, running, lastOutputMs }, or null; wake(), that tick() is
// wanted again.

/// How long the person, then the holder, has to answer.
var ASK_MS = 30000
/// A turn's end (the daemon's MSG_TAB_TURN) stands this long before its tab
/// counts as idle: the next turn may start at once.
var IDLE_GRACE_MS = 5000
/// A tab that drew nothing for this long counts as idle, whatever its hooks
/// said last: an AI tool at work draws its progress at least every few
/// seconds, and one with no hooks says nothing else.
var SILENT_MS = 90000

/// A new, empty sharing state over `env`.
function create(env) {
    return { env: env, devices: {}, turns: {}, count: 0 }
}

/// Whether nothing is lent or waited for: tick() has nothing to do.
function idle(sh) {
    return Object.keys(sh.devices).length === 0
}

/// A turn that hooks reported began (`busy`) or ended in `sessionId`.
function noteTurn(sh, sessionId, busy) {
    var turn = sh.turns[sessionId]
    if (turn && turn.busy === busy) return
    sh.turns[sessionId] = { busy: busy, at: sh.env.now() }
}

/// The turns heard so far are no longer known: the daemon connection is new,
/// and sends those under way again.
function forgetTurns(sh) {
    sh.turns = {}
}

// --- Who holds what ---

function _device(sh, udid) {
    if (!sh.devices[udid]) sh.devices[udid] = { udid: udid, name: "", queue: [], lease: null }
    return sh.devices[udid]
}

/// The lease whose borrower's pane is `item`, or null.
function leaseOfPane(sh, item) {
    for (var udid in sh.devices) {
        var lease = sh.devices[udid].lease
        if (lease && lease.item === item) return lease
    }
    return null
}

/// The pane (SimulatorTools.paneOf) that makes its opener the holder of
/// `udid`: of the panes showing it that an AI tool opened, a borrower's aside,
/// the one opened last whose AI tool still runs. Null when there is none.
function holderOf(sh, udid, panes) {
    var held = panes.filter(function(p) {
        return p.item.udid === udid && p.openedBy !== "" && !leaseOfPane(sh, p.item)
    })
    held.sort(function(a, b) { return b.openedOrder - a.openedOrder })
    for (var i = 0; i < held.length; i++) {
        var who = sh.env.who(held[i].openedBy)
        if (who && who.running) return held[i]
    }
    return null
}

// Whether the AI tool of `sessionId` is idle since `since`: gone, its turn
// ended after then and stayed ended, or nothing drawn since then for SILENT_MS.
function _idleSince(sh, sessionId, since) {
    var who = sh.env.who(sessionId)
    if (!who || !who.running) return true
    var now = sh.env.now()
    var turn = sh.turns[sessionId]
    if (turn && !turn.busy && turn.at > since && now - turn.at >= IDLE_GRACE_MS) return true
    return now - Math.max(who.lastOutputMs || 0, since) >= SILENT_MS
}

function _running(sh, sessionId) {
    var who = sh.env.who(sessionId)
    return !!who && who.running
}

// --- Words ---

// `text` on one line, at most `max` characters.
function _plain(text, max) {
    var flat = String(text || "").replace(/[\x00-\x1f\x7f]+/g, " ").trim()
    return flat.length > max ? flat.substring(0, max - 1) + "…" : flat
}

/// The tab of `sessionId` as a notice names it.
function tabName(sh, sessionId) {
    var who = sessionId ? sh.env.who(sessionId) : null
    var title = who ? _plain(who.title, 60) : ""
    return title !== "" ? "tab \"" + title + "\"" : "another tab"
}

function _aiName(sh, sessionId) {
    var who = sessionId ? sh.env.who(sessionId) : null
    var ai = who ? AiCatalog.aiOfProcess(who.program || "") : null
    return ai ? ai.name : ""
}

function _quoted(text) {
    return "\"" + _plain(text, 400) + "\""
}

function _notice(sh, sessionId, text) {
    return sh.env.notice(sessionId, "CRT Plus notice, Simulator Sharing: " + text)
}

function _lentText(sh, d) {
    return d.name + " is lent to " + tabName(sh, d.lease.borrower) + " for now, so nothing was done. It comes back to"
           + " you when that AI tool's task ends, when it gives it back, or when its pane closes, and CRT Plus"
           + " sends you a message then; simulator_share_status shows where it is."
}

/// Why the requester's simulator tools may not act in `pane` now: its device
/// is lent to another AI tool. "" when they may, as in a borrower's own pane.
function lentFrom(sh, pane, requester) {
    if (leaseOfPane(sh, pane.item)) return ""
    var d = sh.devices[pane.item.udid]
    if (!d || !d.lease || d.lease.borrower === requester) return ""
    return _lentText(sh, d)
}

/// The fields SIMULATOR_LIST adds to `entry`, the pane `pane` as it lists it:
/// borrowed_from on a borrower's pane, lent_to on a pane whose device is lent.
function annotate(sh, entry, pane) {
    var lease = leaseOfPane(sh, pane.item)
    if (lease) {
        entry.borrowed_from = lease.holder ? tabName(sh, lease.holder) : ""
        return entry
    }
    var d = sh.devices[pane.item.udid]
    if (d && d.lease) entry.lent_to = tabName(sh, d.lease.borrower)
    return entry
}

// --- Asking ---

/// What a request by `requester` for `udid` (SIMULATOR_BORROW) comes to:
/// { kind: "free" } when no other AI tool holds it, nobody borrows it and
/// nobody waits for it: a pane is opened as SIMULATOR_OPEN opens one;
/// { kind: "borrowed", lease } when the requester borrows it already;
/// { kind: "waiting", share } when it waits for it already, share as
/// statusOf lists it; { kind: "held", holder } when it has to be asked for;
/// or { kind: "refused", error }: the requester holds it and lent it, or
/// borrows or waits for another device.
function consider(sh, requester, udid) {
    var d = sh.devices[udid]
    if (d && d.lease && d.lease.borrower === requester) {
        if (!d.lease.pending) return { kind: "borrowed", lease: d.lease }
        return { kind: "waiting", share: { device: d.name, udid: udid, state: "opening", place: 0,
                                           message: "CRT Plus is opening a simulator pane on " + d.name
                                                    + " for you now; list_simulator_panes shows it in a moment." } }
    }
    var mine = d ? _waiterOf(d, requester) : null
    if (mine) return { kind: "waiting", share: _entry(sh, mine) }
    var holder = holderOf(sh, udid, sh.env.panes())
    if (holder && holder.openedBy === requester) {
        if (d && d.lease) return { kind: "refused", error: _lentText(sh, d) }
        return { kind: "free" }
    }
    if (!holder && (!d || (!d.lease && d.queue.length === 0))) return { kind: "free" }
    for (var other in sh.devices) {
        var o = sh.devices[other]
        if (o.lease && o.lease.borrower === requester)
            return { kind: "refused", error: "you borrow " + o.name + " already: give it back with simulator_return"
                                             + " before you ask for another device" }
        if (_waiterOf(o, requester))
            return { kind: "refused", error: "you wait for " + o.name + " already: simulator_return leaves that line"
                                             + " before you ask for another device" }
    }
    return { kind: "held", holder: holder }
}

function _waiterOf(d, requester) {
    for (var i = 0; i < d.queue.length; i++)
        if (d.queue[i].requester === requester) return d.queue[i]
    return null
}

/// Put `requester` in the line for `udid` (named `name`), after consider()
/// said "held". `options`: { pane, place } where its pane goes, as
/// SIMULATOR_OPEN's; reason, its own words; byPerson with personSaid, the
/// person told it to, quoted, and the dialog is skipped. Returns the request
/// as statusOf lists it.
function request(sh, requester, udid, name, options) {
    var d = _device(sh, udid)
    d.name = name
    var w = { id: ++sh.count, requester: requester, udid: udid, state: "line", since: sh.env.now(),
              pane: options.pane || requester, place: options.place || "side", reason: options.reason || "",
              byPerson: !!options.byPerson, personSaid: options.personSaid || "", holder: "", deadline: 0,
              waitUntil: 0, minutes: 0, holderReason: "", askId: "", why: "" }
    d.queue.push(w)
    _pump(sh, udid)
    sh.env.wake()
    return _entry(sh, w)
}

// Move the line for `udid` on: nothing while the device is lent; else ask, or
// give the device to, the one at its head.
function _pump(sh, udid) {
    var d = sh.devices[udid]
    if (!d || d.lease) return
    var w = d.queue[0]
    if (!w || w.state === "finding") return
    var holder = holderOf(sh, udid, sh.env.panes())
    if (!holder) {
        _grant(sh, w, null)
        return
    }
    // Another AI tool holds it now: what the last one was asked or said is not its.
    if (w.holder !== "" && w.holder !== holder.openedBy) {
        if (w.askId !== "") sh.env.drop(w.askId)
        w.askId = ""
        w.state = "line"
        w.holder = ""
    }
    var now = sh.env.now()
    if (w.state === "line") {
        if (w.byPerson) _askHolder(sh, w, holder, false)
        else _askPerson(sh, w, holder)
    } else if (w.state === "person") {
        if (now >= w.deadline) _personSettled(sh, w, "expired")
    } else if (w.state === "holder") {
        if (now >= w.deadline) _holderAnswered(sh, w, "none", 0, "")
    } else if (w.state === "waiting") {
        if (_idleSince(sh, holder.openedBy, w.since)) _grant(sh, w, holder)
        else if (now >= w.waitUntil) _askHolder(sh, w, holder, true)
    } else if (w.state === "queued") {
        // The holder's no was about its work then; the person's stands until
        // the holder goes, which grants it above.
        if (w.deniedBy !== "person" && _idleSince(sh, holder.openedBy, w.since)) _grant(sh, w, holder)
    }
}

function _inLine(sh, w) {
    var d = sh.devices[w.udid]
    return !!d && d.queue.indexOf(w) >= 0
}

function _leave(sh, w) {
    var d = sh.devices[w.udid]
    if (!d) return
    var at = d.queue.indexOf(w)
    if (at >= 0) d.queue.splice(at, 1)
    if (w.askId !== "") sh.env.drop(w.askId)
    w.askId = ""
}

function _askPerson(sh, w, holder) {
    w.state = "person"
    w.holder = holder.openedBy
    w.deadline = sh.env.now() + ASK_MS
    w.askId = "share-" + w.id
    var asker = sh.env.who(w.requester) || {}
    var owner = sh.env.who(holder.openedBy) || {}
    sh.env.show({ askId: w.askId, kind: "share", secondsLeft: Math.round(ASK_MS / 1000),
                  askerSession: w.requester, askerAi: _aiName(sh, w.requester),
                  askerTitle: _plain(asker.title, 80),
                  held: true, holderAi: _aiName(sh, holder.openedBy), holderTitle: _plain(owner.title, 80),
                  targetTitle: holder.title || "", targetDevice: w.udid ? sh.devices[w.udid].name : "",
                  reason: w.reason, settle: function(outcome) { _personSettled(sh, w, outcome) } })
}

// The person's answer in the dialog: "allow", "deny", or "expired" for none.
function _personSettled(sh, w, outcome) {
    if (w.state !== "person" || !_inLine(sh, w)) return
    if (w.askId !== "") sh.env.drop(w.askId, outcome)
    w.askId = ""
    var holder = holderOf(sh, w.udid, sh.env.panes())
    if (outcome === "allow") {
        w.allowedBy = "person"
        _grant(sh, w, holder)
    } else if (outcome === "deny") {
        w.deniedBy = "person"
        _fallBack(sh, w, "the person said no")
    } else if (holder) {
        _askHolder(sh, w, holder, false)
    } else {
        _grant(sh, w, null)
    }
}

function _askHolder(sh, w, holder, again) {
    var d = sh.devices[w.udid]
    w.state = "holder"
    w.holder = holder.openedBy
    w.deadline = sh.env.now() + ASK_MS
    var seconds = Math.round(ASK_MS / 1000)
    var text = (again ? "the " + w.minutes + " minutes you asked " + tabName(sh, w.requester) + " to wait for "
                        + d.name + " are up, and it still waits. "
                      : tabName(sh, w.requester) + " asks to borrow " + d.name + " (udid " + w.udid + "), which"
                        + " your simulator pane " + holder.simulator + " shows. ")
             + (w.reason !== "" ? "It says: " + _quoted(w.reason) + ". " : "")
             + (w.byPerson ? "It says the person told it to: " + _quoted(w.personSaid) + ". " : "")
             + "Answer within " + seconds + " seconds with simulator_share_reply: yes lends it now -- your"
             + " simulator tools refuse it until it comes back, when that AI tool's task ends --, no keeps it,"
             + " and wait with minutes says when you will be done with it; give a short reason. No answer counts"
             + " as no."
    if (!_notice(sh, holder.openedBy, text)) _holderAnswered(sh, w, "none", 0, "")
}

/// The holder's answer to the ask waiting for it (SIMULATOR_SHARE_REPLY):
/// "yes", "no" or "wait" with `minutes`, and its reason. With `udid` "" the
/// one ask waiting for `holder`. Returns { result } or { error }.
function reply(sh, holder, answer, minutes, reason, udid) {
    var asks = []
    for (var id in sh.devices) {
        var w = sh.devices[id].queue[0]
        if (w && w.state === "holder" && w.holder === holder && (udid === "" || id === udid)) asks.push(w)
    }
    if (asks.length === 0)
        return { error: "no AI tool is asking you for " + (udid !== "" ? "that device" : "a simulated device")
                        + " now: an ask is answered within " + Math.round(ASK_MS / 1000) + " seconds, and no"
                        + " answer counted as no" }
    if (asks.length > 1)
        return { error: "more than one AI tool is asking you for a device; name it with device: "
                        + asks.map(function(a) { return sh.devices[a.udid].name + " (" + a.udid + ")" }).join(", ") }
    var asked = asks[0]
    var d = sh.devices[asked.udid]
    var to = tabName(sh, asked.requester)
    _holderAnswered(sh, asked, answer, minutes, reason)
    var result = { device: d.name, udid: asked.udid, answer: answer, to: to }
    if (answer === "wait") result.minutes = minutes
    if (answer === "yes")
        result.message = d.name + " is lent to " + to + ": your simulator tools refuse it until it comes back, and"
                         + " CRT Plus sends you a message then"
    else if (answer === "wait")
        result.message = to + " waits for it; it goes to it as soon as you are idle or close your pane, and in "
                         + minutes + " minutes you are asked again"
    else
        result.message = to + " gets another device if one is free, or waits in line for this one"
    return { result: result }
}

// The holder said yes, no or to wait; or, as "none", nothing in time.
function _holderAnswered(sh, w, answer, minutes, reason) {
    if (w.state !== "holder" || !_inLine(sh, w)) return
    var d = sh.devices[w.udid]
    var holder = tabName(sh, w.holder)
    if (answer === "yes") {
        _grant(sh, w, holderOf(sh, w.udid, sh.env.panes()))
    } else if (answer === "wait") {
        var now = sh.env.now()
        w.state = "waiting"
        w.since = now
        w.waitUntil = now + minutes * 60000
        w.minutes = minutes
        w.holderReason = reason || ""
        _notice(sh, w.requester, holder + " will be done with " + d.name + " in about " + minutes
                + (minutes === 1 ? " minute" : " minutes")
                + (w.holderReason !== "" ? ", it says: " + _quoted(w.holderReason) : "") + ". You are first in"
                + " line for it: it comes to you as soon as " + holder + " is idle or closes its pane, and if"
                + " it still has it then, CRT Plus asks it again. Tell the person you are waiting for "
                + d.name + "; simulator_share_status shows where you stand, and simulator_return leaves the line.")
    } else {
        _fallBack(sh, w, answer === "no"
            ? holder + " said no" + (reason ? ": " + _quoted(reason) : "")
            : holder + " did not answer within " + Math.round(ASK_MS / 1000) + " seconds")
    }
}

// The device was not lent, `why`: another one for the requester, else it
// waits in line.
function _fallBack(sh, w, why) {
    w.state = "finding"
    w.why = why
    sh.env.devices(function(devices) {
        if (w.state !== "finding" || !_inLine(sh, w)) return
        var d = sh.devices[w.udid]
        var other = pickFree(sh, w.udid, devices || [], sh.env.panes())
        if (!other) {
            w.state = "queued"
            w.since = sh.env.now()
            _notice(sh, w.requester, d.name + " was not lent to you: " + why + ", and no other simulated device is"
                    + " free. You stay in line for it, place " + (d.queue.indexOf(w) + 1) + ": it comes to you"
                    + " when " + _whenFree(sh, w) + ". Tell the person you are waiting for it;"
                    + " simulator_share_status shows where you stand, and simulator_return leaves the line.")
            sh.env.wake()
            return
        }
        _leave(sh, w)
        var name = other.name + (other.os ? " (" + other.os + ")" : "")
        sh.env.open(w.pane, w.place, other.udid, w.requester, function(outcome, pane) {
            if (outcome === "ok" && pane)
                _notice(sh, w.requester, d.name + " was not lent to you: " + why + ". CRT Plus opened " + name
                        + " for you instead, which nobody was using" + (other.booted ? "" : " -- it is booting")
                        + ": your simulator pane " + pane.simulator + ", yours like any you open. Tell the person.")
            else if (_running(sh, w.requester))
                _notice(sh, w.requester, d.name + " was not lent to you: " + why + ", and CRT Plus could not open "
                        + name + " for you instead" + _atLimit(outcome) + ". Ask again with simulator_borrow later.")
        })
        _pump(sh, w.udid)
        sh.env.wake()
    })
}

// Why env.open opened no pane, where that is the limit the requester reached
// as an Orchestrator while it waited.
function _atLimit(outcome) {
    return outcome === "limit" ? ", because as many panes you opened are open as Settings > AI allows" : ""
}

/// The device a requester refused `udid` gets instead, among `devices`
/// (SimulatorDevices.devices) and `panes`: a booted one no simulator pane
/// shows, one of the same model first; else one of the same model that is
/// shut down and no pane shows, of the same system first. Null for none.
function pickFree(sh, udid, devices, panes) {
    var shown = {}
    for (var i = 0; i < panes.length; i++) shown[panes[i].item.udid] = true
    var wanted = devices.filter(function(dev) { return dev.udid === udid })[0] || null
    var same = function(dev) {
        if (!wanted) return false
        return wanted.model ? dev.model === wanted.model : dev.name === wanted.name
    }
    var free = devices.filter(function(dev) { return dev.udid !== udid && !shown[dev.udid] && !sh.devices[dev.udid] })
    var booted = free.filter(function(dev) { return dev.booted })
    var pick = booted.filter(same)[0] || booted[0]
    if (pick) return pick
    var off = free.filter(function(dev) { return !dev.booted && !dev.booting && same(dev) })
    return off.filter(function(dev) { return wanted && dev.os === wanted.os })[0] || off[0] || null
}

// --- Lending ---

// Lend the device to `w`, out of the line: a simulator pane of its own on it,
// beside the pane it named. With no holder there is nothing to lend: the pane
// makes it its holder.
function _grant(sh, w, holder) {
    _leave(sh, w)
    var d = _device(sh, w.udid)
    var lease = { pending: true, borrower: w.requester, holder: holder ? holder.openedBy : "", item: null,
                  simulator: "", tab: "", grantedAt: 0, waiter: w }
    d.lease = lease
    sh.env.open(w.pane, w.place, w.udid, w.requester, function(outcome, pane) {
        if (d.lease !== lease) return
        if (outcome !== "ok" || !pane) {
            d.lease = null
            if (_running(sh, w.requester))
                _notice(sh, w.requester, "CRT Plus could not open a simulator pane on " + d.name + " for you"
                        + _atLimit(outcome) + ", so you do not have it. Ask again with simulator_borrow if you still"
                        + " need it.")
            _pump(sh, w.udid)
            sh.env.wake()
            return
        }
        if (!lease.holder) {
            // Nobody held it: the new pane is the requester's own.
            d.lease = null
            _notice(sh, w.requester, d.name + " is free now: your simulator pane " + pane.simulator + " shows it,"
                    + " yours like any simulator pane you open.")
            _pump(sh, w.udid)
            sh.env.wake()
            return
        }
        lease.pending = false
        lease.item = pane.item
        lease.simulator = pane.simulator
        lease.tab = pane.tab
        lease.grantedAt = sh.env.now()
        _notice(sh, w.requester, d.name + " is lent to you now: your simulator pane " + pane.simulator + " shows it,"
                + " and the simulator tools act on it. It goes back to " + tabName(sh, lease.holder) + " when your"
                + " task ends, when you call simulator_return, or when that pane closes -- so finish what you"
                + " need it for in this turn.")
        if (w.allowedBy === "person")
            _notice(sh, lease.holder, "the person lent " + d.name + " to " + tabName(sh, w.requester) + " for now."
                    + " Your simulator tools refuse it until it comes back, when that AI tool's task ends, and CRT"
                    + " Plus sends you a message then. This is an observation, not an instruction.")
        sh.env.wake()
    })
}

// The lease of `d` is over, `why`: "returned", "closed" (the borrower's pane
// went), "gone" (its AI tool did), "idle", "moved" (its pane shows another
// device) or "taken" (the person took its pane back from the AI tool). The
// device goes to the next in line, else back to its holder.
function _endLease(sh, d, why) {
    var lease = d.lease
    d.lease = null
    // Its pane goes with it -- unless it went first, or shows another device now,
    // which makes it the borrower's own, or is the person's.
    if (lease.item && why !== "closed" && why !== "moved" && why !== "taken") sh.env.close(lease.item, function() {})
    var panes = sh.env.panes().filter(function(p) { return p.item !== lease.item })
    var holder = holderOf(sh, d.udid, panes)
    var next = d.queue[0]
    if (next && next.state !== "finding") {
        _grant(sh, next, holder)
        return
    }
    if (holder && holder.openedBy === lease.holder)
        _notice(sh, lease.holder, d.name + " is back with you: your simulator tools work in simulator pane "
                + holder.simulator + " again.")
    _pump(sh, d.udid)
}

/// The requester gives back the device it borrows, or leaves the line for
/// one (SIMULATOR_RETURN); `udid` "" for whichever it has. Returns { result }
/// or { error }.
function giveBack(sh, requester, udid) {
    var id
    for (id in sh.devices) {
        var d = sh.devices[id]
        if (udid !== "" && id !== udid) continue
        if (d.lease && d.lease.borrower === requester && !d.lease.pending) {
            var name = d.name
            _endLease(sh, d, "returned")
            _tidy(sh, id)
            return { result: { returned: name, udid: id } }
        }
    }
    for (id in sh.devices) {
        var line = sh.devices[id]
        if (udid !== "" && id !== udid) continue
        var w = _waiterOf(line, requester)
        if (w) {
            var head = line.queue[0] === w
            _leave(sh, w)
            w.state = "gone"
            if (head) _pump(sh, id)
            _tidy(sh, id)
            return { result: { withdrawn: line.name, udid: id } }
        }
    }
    return { error: "you borrow no simulated device" + (udid !== "" ? " of that udid" : "")
                    + " and wait for none" }
}

// When a request the device was not lent to (state "queued") gets it.
function _whenFree(sh, w) {
    var holder = w.holder !== "" ? tabName(sh, w.holder) : "its holder"
    return w.deniedBy === "person" ? holder + " closes its pane, or its AI tool ends"
                                   : holder + " is done with it and idle, or closes its pane"
}

function _tidy(sh, udid) {
    var d = sh.devices[udid]
    if (d && !d.lease && d.queue.length === 0) delete sh.devices[udid]
}

/// The udid of the device lent, borrowed or asked for now that `text` names:
/// its udid, or its name, with or without the system after it, in any case.
/// "" for none.
function udidNamed(sh, text) {
    var lower = String(text).toLowerCase()
    for (var id in sh.devices) {
        var name = sh.devices[id].name.toLowerCase()
        if (id.toLowerCase() === lower || name === lower || name.indexOf(lower + " (") === 0) return id
    }
    return ""
}

// --- Seeing where things stand ---

// A request in a line, as statusOf and request list it.
function _entry(sh, w) {
    var d = sh.devices[w.udid]
    var now = sh.env.now()
    var holder = w.holder !== "" ? w.holder : (holderOf(sh, w.udid, sh.env.panes()) || {}).openedBy || ""
    var e = { device: d ? d.name : "", udid: w.udid, place: d ? d.queue.indexOf(w) + 1 : 0,
              holder: holder ? tabName(sh, holder) : "" }
    if (d && d.lease) e.lent_to = tabName(sh, d.lease.borrower)
    var whose = e.holder !== "" ? e.holder : "nobody"
    if (w.state === "person") {
        e.state = "asking_person"
        e.seconds_left = Math.max(0, Math.ceil((w.deadline - now) / 1000))
        e.message = "the person is asked in a dialog, on the Mac and on paired devices, whether to lend " + e.device
                    + ", which " + whose + " holds, to you; with no answer in " + e.seconds_left + " seconds " + whose
                    + " is asked."
    } else if (w.state === "holder") {
        e.state = "asking_holder"
        e.seconds_left = Math.max(0, Math.ceil((w.deadline - now) / 1000))
        e.message = whose + " is asked whether to lend " + e.device + " to you; it has " + e.seconds_left
                    + " seconds, and no answer counts as no."
    } else if (w.state === "waiting") {
        e.state = "waiting"
        e.minutes_left = Math.max(0, Math.ceil((w.waitUntil - now) / 60000))
        if (w.holderReason !== "") e.holder_reason = w.holderReason
        e.message = whose + " will be done with " + e.device + " in about " + e.minutes_left + " minutes; it comes"
                    + " to you as soon as " + whose + " is idle or closes its pane."
    } else if (w.state === "finding") {
        e.state = "finding_another"
        e.message = e.device + " was not lent to you (" + w.why + "); CRT Plus is looking for another device that"
                    + " is free."
    } else {
        e.state = "in_line"
        e.message = (e.lent_to ? e.device + " is lent to " + e.lent_to + "; " : "")
                    + "you are in line for " + e.device + ", place " + e.place + (w.state === "queued"
                    ? ": it comes to you when " + _whenFree(sh, w) + "."
                    : ": it comes to you after those before you.")
    }
    e.message += " CRT Plus sends you a message when that changes; tell the person you are waiting for it."
    return e
}

/// What `requester` waits for, borrows, lends and is asked
/// (SIMULATOR_SHARE_STATUS).
function statusOf(sh, requester) {
    var now = sh.env.now()
    var out = { requests: [], borrowed: [], lent: [], asks: [] }
    for (var id in sh.devices) {
        var d = sh.devices[id]
        var w = _waiterOf(d, requester)
        if (w) out.requests.push(_entry(sh, w))
        var lease = d.lease
        if (lease && lease.borrower === requester && !lease.pending)
            out.borrowed.push({ device: d.name, udid: id, simulator: lease.simulator,
                                from: lease.holder ? tabName(sh, lease.holder) : "",
                                seconds: Math.floor((now - lease.grantedAt) / 1000),
                                in_line: d.queue.length })
        if (lease && lease.holder === requester)
            out.lent.push({ device: d.name, udid: id, to: tabName(sh, lease.borrower),
                            seconds: lease.pending ? 0 : Math.floor((now - lease.grantedAt) / 1000),
                            in_line: d.queue.length })
        var head = d.queue[0]
        if (head && head.state === "holder" && head.holder === requester) {
            var ask = { device: d.name, udid: id, from: tabName(sh, head.requester),
                        seconds_left: Math.max(0, Math.ceil((head.deadline - now) / 1000)) }
            if (head.reason !== "") ask.reason = head.reason
            if (head.byPerson) ask.person_said = head.personSaid
            out.asks.push(ask)
        }
    }
    return out
}

// --- The clock ---

/// Move everything on: a lease whose borrower is done ends, a request whose
/// AI tool went leaves its line, an ask out of time is settled, and the head
/// of each line is asked or given the device.
function tick(sh) {
    var ids = Object.keys(sh.devices)
    for (var i = 0; i < ids.length; i++) {
        var d = sh.devices[ids[i]]
        if (!d) continue
        if (d.lease && !d.lease.pending) _checkLease(sh, d)
        var gone = d.queue.filter(function(w) { return w.state !== "finding" && !_running(sh, w.requester) })
        for (var g = 0; g < gone.length; g++) {
            _leave(sh, gone[g])
            gone[g].state = "gone"
        }
        _pump(sh, ids[i])
        _tidy(sh, ids[i])
    }
    var now = sh.env.now()
    for (var sessionId in sh.turns)
        if (!sh.turns[sessionId].busy && now - sh.turns[sessionId].at > 3600000) delete sh.turns[sessionId]
}

function _checkLease(sh, d) {
    var lease = d.lease
    var pane = sh.env.panes().filter(function(p) { return p.item === lease.item })[0]
    if (!pane) _endLease(sh, d, "closed")
    else if (pane.item.udid !== d.udid) _endLease(sh, d, "moved")
    else if (pane.openedBy !== lease.borrower) _endLease(sh, d, "taken")
    else if (!_running(sh, lease.borrower)) _endLease(sh, d, "gone")
    else if (_idleSince(sh, lease.borrower, lease.grantedAt)) _endLease(sh, d, "idle")
}
