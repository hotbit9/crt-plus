// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// How fast the Chat View prints a new reply (RepliesView's printing): its
// first lines at a reading speed, then faster and faster with no jump in the
// speed, so that all of it is shown within the longest wait; and where a
// printing may stop, so that a table, a code block or a styled span shows
// whole once it is reached, never its marks alone.
.pragma library
.import "MarkdownTable.js" as MarkdownTable

/// The characters of `text`'s first `lines` rows, wrapped at `columns`,
/// each counted with the line break after it: what prints at the start
/// speed.
function firstRows(text, columns, lines) {
    var paragraphs = text.replace(/\t/g, "    ").split("\n"), n = 0, rows = 0
    for (var i = 0; i < paragraphs.length && rows < lines; i++) {
        var p = paragraphs[i]
        while (p.length > columns && rows < lines) {
            var at = p.lastIndexOf(" ", columns)
            if (at <= 0) at = columns
            n += at + 1
            rows++
            p = p.substring(at).replace(/^ /, "")
        }
        if (rows < lines) {
            n += p.length + 1
            rows++
        }
    }
    return n
}

// A plan, of characters shown against seconds: from `tA`, `nA` at speed
// `v` up to `t0`, where `n0` are shown; from there n0 + s·k·(e^((t−t0)/k) − 1),
// the speed `s` at t0 growing by e each k seconds (k Infinity: staying s);
// all `total` shown by `end`.
function _plan(tA, nA, v, t0, n0, s, k, total, end) {
    return { tA: tA, nA: nA, v: v, t0: t0, n0: n0, s: s, k: k, total: total, end: end }
}

// The k for which speed `s` growing by e each k seconds adds `rest`
// characters in `T` seconds; with more than s·T only.
function _growth(s, T, rest) {
    var lo = T / 600, hi = 1e6
    for (var i = 0; i < 200; i++) {
        var k = Math.sqrt(lo * hi)
        if (s * k * Math.expm1(T / k) > rest) lo = k
        else hi = k
    }
    return hi
}

/// The plan for `total` characters, the first `n0` at `v` a second, all of
/// them within `longest` seconds. One that `v` alone shows in time stays at
/// it. The slow lines never take more than 60% of the time there is.
function pace(total, n0, v, longest) {
    if (total / v <= longest) return _plan(0, 0, v, total / v, total, v, Infinity, total, total / v)
    n0 = Math.min(n0, total, v * longest * 0.6)
    var t0 = n0 / v
    return _plan(0, 0, v, t0, n0, v, _growth(v, longest - t0, total - n0), total, longest)
}

/// How many characters `plan` shows at `t` seconds, a fraction.
function at(plan, t) {
    if (t <= plan.t0) return Math.min(plan.total, plan.nA + plan.v * Math.max(0, t - plan.tA))
    var d = t - plan.t0
    return Math.min(plan.total, plan.n0 + (plan.k === Infinity ? plan.s * d : plan.s * plan.k * Math.expm1(d / plan.k)))
}

/// Its speed at `t`, in characters a second.
function speed(plan, t) {
    if (t <= plan.t0) return plan.v
    return plan.k === Infinity ? plan.s : plan.s * Math.exp((t - plan.t0) / plan.k)
}

/// `plan` for a text grown to `total` characters (`n0` in its first rows),
/// at `t`: while both are still in the slow lines, the plan for the new
/// text, the same so far; else from where it is, at the speed it has, all
/// of it within `longest` of the start, or half a second from now once that
/// has gone. Nothing printed again, no jump.
function grown(plan, t, total, n0, v, longest) {
    var fresh = pace(total, n0, v, longest)
    if (t <= plan.t0 && t <= fresh.t0) return fresh
    var n = at(plan, t), s = Math.max(v, speed(plan, Math.min(t, plan.end))), rest = total - n
    var T = Math.max(0.5, longest - t)
    if (rest <= s * T) return _plan(t, n, s, t + rest / s, total, s, Infinity, total, t + rest / s)
    return _plan(t, n, s, t, n, s, _growth(s, T, rest), total, t + T)
}

// A styled span, a code span or a link: printed whole once reached.
var SPAN = /(`+)[^`\n]*?\1|\*\*[^*\n]+?\*\*|__[^_\n]+?__|~~[^~\n]+?~~|<u>.*?<\/u>|\[[^\]\n]*\]\([^\s)]*\)|\*[^*\s][^*\n]*?\*|_[^_\s][^_\n]*?_/g
// A line's marks before its words: a heading's, a list item's, a quote's.
var LEAD = /^(?: {0,3}(?:#{1,6} +|[-*+] +|\d{1,9}[.)] +|> ?))*/

/// Where printing `text` up to `n` characters stops: past a code block or a
/// table it has reached (`blocks`, MarkdownTable.blocks' of `text`, found here
/// when not given), past a styled span, code span or link it is inside, and
/// past a line's leading marks.
function cut(text, n, blocks) {
    if (n >= text.length) return text.length
    if (!blocks) blocks = MarkdownTable.blocks(text)
    for (var b = 0; b < blocks.length; b++)
        if (n > blocks[b].from && n < blocks[b].to) n = blocks[b].to
    if (n >= text.length) return text.length
    var start = text.lastIndexOf("\n", n - 1) + 1, end = text.indexOf("\n", n)
    if (end < 0) end = text.length
    var line = text.substring(start, end), inLine = Math.max(n - start, LEAD.exec(line)[0].length)
    SPAN.lastIndex = 0
    for (var m = SPAN.exec(line); m && m.index < inLine; m = SPAN.exec(line))
        if (m.index + m[0].length > inLine) inLine = m.index + m[0].length
    return Math.min(text.length, start + inLine)
}

/// Whether printing from `from` to `to` of `text` ended a paragraph: a blank
/// line printed.
function paragraphEnded(text, from, to) {
    return to > from && text.substring(Math.max(0, from - 1), to).indexOf("\n\n") >= 0
}
