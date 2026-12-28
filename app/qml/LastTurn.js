.pragma library
// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

// What the Dashboard reads of an AI tool's last turn from the text its pane
// shows (TerminalContainer.recentText), where no file of the tool tells it
// (AiSessionLookup.readTurn). Only what stands apart from the tool's spinners,
// tool calls, status line and input box is taken: a field that cannot be told
// apart is left out, never guessed.

// What the daemon types ahead of a line one AI tool sends another,
// and who each says sent it.
var _SENT_FROM = [
    ["[CRT Plus: instruction from the tab that opened this one] ", "opener"],
    ["[CRT Plus: instruction from the pane that opened this one] ", "opener"],
    ["[CRT Plus: instruction from an AI tool in another tab] ", "tab"],
    ["[CRT Plus: instruction from an AI tool in another pane of this tab] ", "pane"],
    ["[CRT Plus: instruction from a tool outside its tabs] ", "outside"]
];

/// The pastes in a prompt as Claude Code's transcript has it: each one it
/// folded in its prompt ("[Pasted text #2 +11 lines]") whole between tags of
/// its own, alone on their rows, the same random id in both
/// (<pasted_content id="d57a">, measured). Tags a person typed, in a line of
/// their own words, are not on rows of their own: not taken.
function pastesIn() {
    return /(^|\n)<pasted_content id="([0-9a-f]+)">\n([\s\S]*?)\n<\/pasted_content id="\2">(?=\n|$)/g;
}

/// `prompt` with each paste's tags taken out (pastesIn()), its text kept.
function unpasted(prompt) {
    return String(prompt).replace(pastesIn(), function(all, before, id, text) { return before + text; });
}

// The sender's name, which the daemon types next when it has one.
var _SENT_BY = /^\[CRT Plus: (pane|tab) "([^"]*)"\] /;

/// `prompt` as an AI tool was given it, without what the daemon typed ahead of
/// it and without the tags around a paste (unpasted()): { text, from, name },
/// `name` who sent it when the daemon said, "pane Tests" or "tab Tests", else "".
/// `from` says who sent it: "opener", "tab", "pane" or
/// "outside" as the daemon's line says; "message" for the line by which it
/// tells an AI tool of a message ("[CRT Plus] Message from ..."), kept whole;
/// "" for one it did not type, which the person may have.
function fromOf(prompt) {
    prompt = unpasted(prompt || "");
    for (var i = 0; i < _SENT_FROM.length; i++) {
        if (prompt.indexOf(_SENT_FROM[i][0]) !== 0) continue;
        var text = prompt.substring(_SENT_FROM[i][0].length), by = _SENT_BY.exec(text);
        return { text: by ? text.substring(by[0].length) : text, from: _SENT_FROM[i][1],
                 name: by ? by[1] + " " + by[2] : "" };
    }
    if (/^\[CRT Plus\] Messages? from .* \(read_messages\)\s*$/.test(prompt))
        return { text: prompt, from: "message", name: "" };
    return { text: prompt, from: "", name: "" };
}

/// What a prompt CRT Plus typed is in a pane's Chat View, a note among what
/// the tool says and does: a message's line without the marks only the tool
/// needs, "Message from pane Lead", or an instruction with who sent it. "" for
/// one the person sent. `sent` as fromOf() gives it.
function noteOf(sent) {
    if (sent.from === "") return "";
    if (sent.from === "message")
        return sent.text.replace(/^\[CRT Plus\] /, "").replace(/ \(read_messages\)\s*$/, "").replace(/"/g, "");
    return fromLabel(sent.from, sent.name) + ": " + sent.text;
}

/// Who sent a prompt, as a pane's Chat View labels it: "You" for
/// one CRT Plus did not type (fromOf's ""), else in the Dashboard's words
/// (dashboard.js fromText): by its `name` when it is known.
function fromLabel(from, name) {
    if (name) return "From " + name;
    if (from === "opener") return "From the pane that opened it";
    if (from === "tab") return "From another tab";
    if (from === "pane") return "From another pane";
    if (from === "outside") return "From a tool outside the tabs";
    if (from === "message") return "CRT Plus, of a message";
    return "You";
}

/// The last turn of AI tool `tool` (AiCatalog's name) as `text` shows it, a
/// pane's last rows: { prompt, answer }, each only where the screen tells it
/// apart. Claude Code's and Antigravity CLI's screens are read; Codex shows a
/// long prompt cut short and the answer not at all, and the others' are not
/// known: {} for them.
function historyTurn(tool, text) {
    var rows = String(text || "").split("\n").map(function(row) { return row.replace(/\s+$/, ""); });
    if (tool === "Claude Code") return _claudeTurn(rows);
    if (tool === "Antigravity CLI") return _antigravityTurn(rows);
    return {};
}

// The input box at the screen's bottom: a rule, then the row its prompt mark
// starts. The rule's row, or -1.
function _inputBox(rows, mark) {
    for (var i = rows.length - 1; i > 0; i--) {
        if (/^─{8,}$/.test(rows[i - 1]) && mark.test(rows[i])) return i - 1;
    }
    return -1;
}

// The rows of a prompt that starts at row `at` after its mark: those indented
// under it, up to a blank row, joined as the tool wrapped them. Null when what
// follows is neither, as on a screen drawn over itself.
function _promptAt(rows, at, end) {
    var lines = [rows[at].substring(2)];
    var i = at + 1;
    for (; i < end && /^ {2}\S/.test(rows[i]); i++) lines.push(rows[i].substring(2));
    if (i < end && rows[i] !== "") return null;
    return lines.join(" ").trim();
}

// Claude Code: the turn ends in "✻ Cooked for 1m 17s · done 2:34 PM" right over
// the input box; its answer is the last "⏺ " block (● down a remote login) above
// that, its rows indented under it, which a tool call or a tool's result
// ("  ⎿") is not; its prompt the last "❯ " row above that. While the tool works
// that line says what it does instead, and nothing is taken: the answer would
// be words on the way.
function _claudeTurn(rows) {
    var box = _inputBox(rows, /^❯( |$)/);
    if (box < 0) return {};
    var end = box - 1;
    while (end >= 0 && rows[end] === "") end--;
    if (end < 0 || !/^✻ \S+ for \d/.test(rows[end])) return {};
    var last = end - 1;
    while (last >= 0 && rows[last] === "") last--;
    var start = last;
    for (; start >= 0 && !/^[⏺●] /.test(rows[start]); start--) {
        if (rows[start] !== "" && (!/^ {2}/.test(rows[start]) || /^ {2}⎿/.test(rows[start]))) return {};
    }
    if (start < 0 || /^[⏺●] [\w.-]+\(/.test(rows[start])) return {};
    var answer = [rows[start].substring(2)];
    for (var i = start + 1; i <= last; i++) answer.push(rows[i].replace(/^ {2}/, ""));
    var turn = { answer: answer.join("\n").trim() };
    // Between the prompt and the answer: the tool's steps, each a marked row
    // and the rows indented under it.
    for (var p = start - 1; p >= 0; p--) {
        if (/^❯ \S/.test(rows[p])) {
            var prompt = _promptAt(rows, p, start);
            if (prompt) turn.prompt = prompt;
            break;
        }
        if (rows[p] !== "" && !/^([⏺●✻] | {2})/.test(rows[p])) break;
    }
    return turn;
}

// Antigravity CLI: its answer is the block of indented rows right over the
// input box (a rule, then ">"), a blank row under the last of its steps
// ("● Edited 1 file", "○ Thought for 7.9s"); its prompt the last "> " row
// above that, or the block itself when it is right under one. A step's row
// may start with what is left of an escape sequence (";1u● ..."): its mark is
// looked for in its first few characters.
function _antigravityTurn(rows) {
    var box = _inputBox(rows, /^>( |$)/);
    if (box < 0) return {};
    var last = box - 1;
    while (last >= 0 && rows[last] === "") last--;
    var start = last;
    while (start >= 0 && (rows[start] === "" || /^ {2}\S/.test(rows[start]))) start--;
    if (start < 0 || start === last) return {};
    var step = /^.{0,5}[●○] /.test(rows[start]);
    var promptRow = /^> \S/.test(rows[start]);
    if (!step && !promptRow) return {};
    var turn = {};
    // A blank row between: rows indented right under a step are its own.
    if (step && rows[start + 1] === "") {
        var answer = [];
        for (var i = start + 1; i <= last; i++) answer.push(rows[i].replace(/^ {2}/, ""));
        turn.answer = answer.join("\n").trim();
    }
    for (var p = start; p >= 0; p--) {
        if (/^> \S/.test(rows[p])) {
            var prompt = _promptAt(rows, p, rows.length);
            if (prompt) turn.prompt = prompt;
            break;
        }
    }
    return turn;
}
