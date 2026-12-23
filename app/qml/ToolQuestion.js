// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A question of an AI tool's, as KSession::questionAsked reads it from the
// screen, for Chat View's question card (RepliesView) to show and to answer:
// which question it is, which of its options takes words of the person's or
// grants more than this once, and which keys skip it, tick an option or go
// on to the next page. Each as measured on the tools' screens
// (scripts/question-screens: Claude Code 2.1.354, Codex 0.179.0, Copilot CLI
// 1.0.129, Antigravity CLI 1.6.1), from what the screen says: its labels and
// its key hints.
.pragma library

// The option that takes the person's own words: Claude Code's "Type
// something else", Antigravity's "Write-in...", Copilot CLI's "Other (type
// your answer)", Codex's "Other". Claude Code and Codex show what is typed
// in its label's place, Copilot CLI in a field under the list; Antigravity
// opens that field with Return ("enter Select").
var WRITE_IN = /^(?:type something|write-in|other)\b/i
// An option that grants more than this once: Claude Code's and Codex's
// "Yes, and don't ask again for ...", Copilot CLI's "approve all URLs from
// ... for this session" or "permanently", "... and its subdomains", and
// Claude Code's plan approved "and use auto mode", which lets it edit
// without asking from then on.
var LASTING = /don['\u2019]t ask again|\balways\b|permanently|for this session|approve all|and its subdomains|auto mode|auto-accept/i

function _options(q) {
    return q && q.options ? q.options : []
}

/// The index of the option that takes the person's words; -1 for none.
function writeIn(q) {
    var options = _options(q)
    for (var i = 0; i < options.length; i++)
        if (WRITE_IN.test(options[i].title)) return i
    return -1
}

/// Whether choosing `option` grants more than this once: shown so, its whole
/// label, and never the card's choice before the person makes one.
function lasting(option) {
    return !!option && LASTING.test(option.title + " " + option.note)
}

/// Whether the options are boxes to tick (Claude Code's multiSelect: "[ ]
/// Cheese"), a key ticking each, rather than one to choose.
function ticks(q) {
    var options = _options(q)
    return options.length > 0 && options[0].checked !== undefined
}

/// Whether `a` and `b` are the same question: what is over the list and
/// each option's words. Not whether a box is ticked, nor the label of the
/// option that takes words, the one `b` (read before) has, which shows what
/// is typed (Claude Code, Codex) or says more while the pointer is on it
/// (Copilot CLI: "Other (type your answer below)").
function sameQuestion(a, b) {
    if (!a || !b || !a.asked || !b.asked || a.text !== b.text) return false
    var x = _options(a), y = _options(b)
    if (x.length !== y.length || x.length === 0) return false
    var free = writeIn(b)
    for (var i = 0; i < x.length; i++)
        if (i !== free && (x[i].title !== y[i].title || x[i].note !== y[i].note)) return false
    return true
}

/// The keys that skip the question, as its hints name them: Codex's "⌃]
/// skip" (its Escape stops the turn, and its hints name none), else Escape
/// where they name it ("esc to cancel", "esc Skip", "esc cancel"); "" for
/// none named.
function skipKeys(q) {
    var hints = q && q.hints ? q.hints : ""
    if (/\u2303\]\s*skip/i.test(hints)) return "\x1d"
    if (/\besc\b/i.test(hints)) return "\x1b"
    return ""
}
/// What its hints call skipping it: "Skip", "Cancel", "Decline".
function skipWord(q) {
    var hints = q && q.hints ? q.hints : ""
    var m = /(?:\u2303\]|\besc)\s+(?:to\s+)?(skip|cancel|decline|back|exit)\b/i.exec(hints)
    return m ? m[1].charAt(0).toUpperCase() + m[1].slice(1).toLowerCase() : "Skip"
}

/// Whether Space ticks the option pointed at ("space to toggle").
function spaceTicks(q) {
    return !!q && /\bspace to toggle\b/i.test(q.hints || "")
}
/// Whether → goes on to the next of several questions ("←/→ to switch",
/// "→ Next").
function goesOn(q) {
    return !!q && /\u2190\/\u2192|\u2192 next/i.test(q.hints || "")
}

/// Whether Antigravity's field for the person's words is open under the
/// list ("Your answer:"), which takes what is typed, arrows too.
function fieldOpen(q) {
    return !!q && /(^|\n)Your answer:/.test(q.hints || "")
}
/// Whether Return, the pointer on the option for words, opens the field
/// they go in first (Antigravity's "enter Select"); the others take them
/// typed as they are, Return then sending them.
function returnOpensField(q) {
    return !!q && !fieldOpen(q) && /\benter\W+select\b/i.test(q.hints || "")
}
/// The key that closes that field, the list taking the keys again ("esc
/// Back"); "" while none is open.
function fieldCloseKeys(q) {
    return fieldOpen(q) && /\besc\W+back\b/i.test(q.hints || "") ? "\x1b" : ""
}

/// `text` as it is typed into a question: on one line.
function oneLine(text) {
    return text.replace(/\s+/g, " ").trim()
}
/// Whether `q` shows the start of `text` typed: in an option's label
/// (Claude Code, Codex) or in its field (Copilot CLI, Antigravity).
function shows(q, text) {
    var start = oneLine(text).slice(0, 16)
    if (start === "") return false
    var options = _options(q)
    for (var i = 0; i < options.length; i++)
        if (oneLine(options[i].title + " " + options[i].note).indexOf(start) >= 0) return true
    return oneLine(q && q.hints ? q.hints : "").indexOf(start) >= 0
}

/// The option the card offers first: the one pointed at, unless it grants
/// more than this once, then the first that does not.
function firstChoice(q) {
    var options = _options(q)
    var at = q && q.pointed >= 0 && q.pointed < options.length ? q.pointed : 0
    if (!lasting(options[at])) return at
    for (var i = 0; i < options.length; i++)
        if (!lasting(options[i])) return i
    return at
}
