// Copyright (c) 2026 Alex Fabri / https://crtplus.fromhelloworld.com / https://github.com/hotbit9
//
// An AI tool's own prompt on the screen, where the person types to it in the
// terminal: whether it is drawn there taking what is typed, for the Chat
// View's box to put its text into (RepliesView._handDraftOver), and what is
// typed in it, for the box to take (RepliesView._takeToolDraft). Read from
// the screen as the emulator has drawn it.
//
// Claude Code 2.1.353's, Codex 0.179's and Copilot CLI 1.0.129's, as
// measured on their screens: between two rules of box-drawing lines across
// the screen, its first row the tool's mark ("❯", Codex's "›") and what is
// typed, each row after it two spaces in; under it what the tool draws there
// (ToolFooter.js). While a menu, a question or a notice of the tool's has
// the keys, a row of it names the keys that work it ("Enter to confirm · Esc
// to exit", "enter select · esc dismiss", "↑/↓ Navigate · enter Confirm"),
// and the tool's mark before an option comes before its number ("❯ 1. Yes"):
// what is typed then goes to that, and could answer it.
//
// In the prompt, measured the same way (KSession::styledScreen): the real
// cursor stands where the next letter goes; a placeholder ("Try "…"", "Ask
// Codex to do anything") or a suggestion is faint, what is typed never is
// (Copilot CLI draws none); a line too long for a row wraps at a space,
// which the wrap takes, a row holding at most the screen's width less 4
// (Claude Code, Copilot CLI: 75 or 76 of 80) or less 2 (Codex: 77 or 78);
// a line break starts a new row. A long paste shows folded ("[Pasted text
// #1 +14 lines]", "[Paste #1 - 14 lines]"), a picture as its mark, a draft
// taller than Codex's prompt scrolled in it, an arrow at its right edge.
// Backspace (DEL) takes the letter before the cursor, a row's start the
// break before it, nothing in an empty prompt, while the tool works too.
.pragma library
.import "LastTurn.js" as LastTurn
.import "PictureMarks.js" as PictureMarks

var RULE = /^\s*[\u256d\u2570\u250c\u2514]?\u2500{20,}[\u256e\u256f\u2510\u2518]?\s*$/
// The rule above it with a label in it, as Claude Code draws it while Up walks
// the prompts sent before ("\u2500\u2500\u2500 History 100/100 \u2500\u2500\u2500", 2.1.358).
var LABELED = /^\u2500{2,} \S.*? \u2500{2,}$/
var MARK = /^[\u276f\u203a](?:\s|$)/
var OPTION = /^[\u276f\u203a>]\s*\d+\.\s/
// Antigravity CLI's ">" too, for atPrompt() alone.
var ANY_MARK = /^[\u276f\u203a>](?:\s|$)/
var KEYS = /\b(?:enter|esc|return)\b[^\u00b7\n]*\b(?:confirm|select|dismiss|continue|cancel|exit)\b/i

/// Whether `text`, the screen's last rows, has the tool's prompt drawn
/// taking keys: its mark on the row under a rule, with a rule below it, the
/// last such on the screen; and no menu's keys named by it, from the dozen
/// rows above it (a notice the tool draws over it) down.
function takesKeys(text) {
    return _box(String(text).split("\n"), MARK) !== null
}

/// Whether `text` has the prompt of any tool Chat View shows drawn so: it has
/// started, and no question of its start (its folder's trust, a sign-in, a
/// list of sessions) is in the way. Antigravity CLI's notices over its prompt
/// ("┃ esc to dismiss") are not: it takes what is typed meanwhile.
function atPrompt(text) {
    return _box(String(text).split("\n").filter(function(row) { return !/^\s*\u2503/.test(row) }), ANY_MARK) !== null
}

/// The rows of its two rules in `lines` where takesKeys() has the prompt
/// drawn taking keys, its first row starting with `mark`: { top, bottom };
/// else null.
function _box(lines, mark) {
    var end = lines.length
    while (end > 0 && lines[end - 1].trim() === "") end--
    var from = Math.max(0, end - 40), bottom = end - 1
    while (bottom > from && !RULE.test(lines[bottom])) bottom--
    var top = bottom - 1
    while (top >= from && !RULE.test(lines[top]) && !(LABELED.test(lines[top]) && mark.test(lines[top + 1]))) top--
    if (top < from || top + 1 === bottom || !mark.test(lines[top + 1]) || OPTION.test(lines[top + 1])) return null
    for (var i = Math.max(from, top - 12); i < end; i++)
        if (KEYS.test(lines[i])) return null
    return { top: top, bottom: bottom }
}

// The columns of the screen a row of the prompt's text leaves, for the tools
// it was measured on; for any other, no draft is read.
var ROOM_LEFT = { "Claude Code": 4, "Codex": 2, "Copilot CLI": 4 }
// What stands for text the screen does not hold: a paste shown folded, a
// picture's mark (whose file the screen does not name). Codex's is "[Image
// #N]" too, as its program names it; Copilot CLI's was not drawn, any
// "[image" taken for one.
var HIDDEN = /\[(?:pasted text #|paste #|image)/i
// Codex's arrow at the right edge of a draft scrolled in its prompt.
var SCROLLED = /\s[\u2191\u2193]$/

/// The draft in `tool`'s prompt on `screen` (KSession::styledScreen), where
/// takesKeys() has it drawn taking keys: { text, atEnd, whole, keys }; else
/// null.
/// text: what is typed, its faint text left out (nobody typed it), its rows
///   joined by a space where a line wrapped (the measured widths), by a line
///   break where one began.
/// atEnd: the cursor after its last character, where `keys` Backspaces take
///   all of it; else they would leave what follows the cursor.
/// whole: all of it is on the screen as typed: no paste folded, no picture,
///   nothing scrolled out of sight.
/// keys: one Backspace for each character, one for each row break, and two
///   to spare (they take nothing in an empty prompt).
function draftOf(screen, tool) {
    var lines = screen && screen.lines ? screen.lines : [], styles = screen && screen.styles ? screen.styles : []
    var box = _box(lines, MARK)
    if (!box || !ROOM_LEFT.hasOwnProperty(tool)) return null
    var room = lines[box.top].length - ROOM_LEFT[tool]
    var rows = [], whole = true, cursorAt = -1, cursorRow = -1
    for (var r = box.top + 1; r < box.bottom; r++) {
        var line = lines[r], style = styles[r] || ""
        // Past its mark and the space after it; past the two spaces each
        // row after the first begins with.
        if (r > box.top + 1 && line !== "" && !/^ {2}/.test(line)) whole = false
        if (SCROLLED.test(line)) whole = false
        var text = "", from = 2, i
        for (i = from; i < line.length; i++)
            if (((style.charCodeAt(i) - 48) & 1) === 0) text += line[i]
        if (r === screen.cursorRow) {
            // Its place in the row's text: the characters typed before it,
            // and the spaces after the row's last one (the screen's rows
            // have none at their ends) up to it.
            var before = 0
            for (i = from; i < Math.min(screen.cursorIndex, line.length); i++)
                if (((style.charCodeAt(i) - 48) & 1) === 0) before++
            cursorAt = before + Math.max(0, screen.cursorIndex - Math.max(line.length, from))
            cursorRow = rows.length
            while (text.length < cursorAt) text += " "
        }
        rows.push(text)
    }
    var last = rows.length - 1
    while (last > 0 && rows[last].trim() === "") last--
    var joined = rows[0], keys = rows[0].length
    for (var n = 1; n <= last; n++) {
        var word = rows[n].match(/^\S*/)[0].length
        joined += rows[n - 1].length + 1 + word > room ? (rows[n - 1].indexOf(" ") < 0 && rows[n - 1].length >= room ? "" : " ")
                                                       : "\n"
        joined += rows[n]
        keys += 1 + rows[n].length
    }
    if (HIDDEN.test(joined)) whole = false
    return {
        text: joined,
        atEnd: cursorRow === last && cursorAt >= rows[last].length,
        whole: whole,
        keys: keys + 2
    }
}

/// Whether `drawn`, a draft as draftOf() reads it, is `typed`, the text that
/// went into the prompt: the same but for the pictures' marks, which the
/// tool draws its own way, and for the spaces a wrap takes.
function sameDraft(drawn, typed) { return PictureMarks.plain(drawn) === PictureMarks.plain(typed) }

/// Whether `draft` (draftOf()) is `typed`, as sameDraft() has it, or, pastes
/// folded in it, the same around each of them.
function holds(draft, typed) {
    if (!draft || draft.text.trim() === "") return false
    var parts = PictureMarks.plain(draft.text).split(/\s*\[Pasted text #\d+(?: \+\d+ lines?)?\]\s*/)
    return new RegExp("^" + parts.map(function(p) { return p.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") })
                                 .join("[\\s\\S]+") + "$").test(PictureMarks.plain(typed))
}

/// Whether `draft` (draftOf()) is `prompt`, as Claude Code's transcript has
/// it, put back into its prompt: Escape before anything of its model's is
/// written for a prompt puts it there again (measured, 2.1.354). As typed
/// (sameDraft()); or, a paste folded in it ("[Pasted text #2 +11 lines]",
/// numbered anew), the same around each paste, which the transcript has
/// whole between tags of its own (LastTurn.pastesIn).
function givenBack(draft, prompt) {
    if (!draft || draft.text.trim() === "") return false
    if (sameDraft(draft.text, prompt)) return true
    var folded = /\[Pasted text #\d+(?: \+\d+ lines?)?\]/g
    if (draft.text.search(folded) < 0) return false
    function plain(s, paste) {
        return String(s).replace(paste, "\u0002").replace(/\[image[^\]\n]*\]/gi, "\u0001")
            .replace(/\s*\u0002\s*/g, "\u0002").replace(/\s+/g, " ").trim()
    }
    return plain(draft.text, folded) === plain(prompt, LastTurn.pastesIn())
}
