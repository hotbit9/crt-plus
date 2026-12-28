// Copyright (c) 2026 Alex Fabri / https://crtplus.fromhelloworld.com / https://github.com/hotbit9
//
// The mark of a picture in a prompt box: "[Image]", with no number, which the
// AI tool gives it once it has the prompt. Which picture it is, its number in
// that box (1 to MOST), is a variation selector (U+E0100 on) before the
// bracket: drawn by no font and part of the letter before it to the caret, it
// goes where the mark goes, copied, moved or brought back by Undo.
.pragma library

var MOST = 239
function mark(n) { return "[Image\uDB40" + String.fromCharCode(0xDD00 + n) + "]" }

/// `text`, each of its marks as `to`(the mark, its number) has it.
function replaced(text, to) {
    return text.replace(/\[Image\uDB40([\uDD01-\uDDEF])\]/g, function(mark, c) { return to(mark, c.charCodeAt(0) - 0xDD00) })
}
/// The marks in `text`: { start, end, n }.
function marksIn(text) {
    var re = /\[Image\uDB40([\uDD01-\uDDEF])\]/g, m, marks = []
    while ((m = re.exec(text)) !== null) marks.push({ start: m.index, end: m.index + m[0].length, n: m[1].charCodeAt(0) - 0xDD00 })
    return marks
}
/// `text` with its marks as a tool shows them, "[Image #1]": what a remote
/// client knows them by.
function numbered(text) { return replaced(text, function(mark, n) { return "[Image #" + n + "]" }) }
/// `text` as compared: its pictures' marks, a box's or a tool's, all the same,
/// its runs of white space one space.
function plain(text) { return String(text).replace(/\[image[^\]\n]*\]/gi, "[image]").replace(/\s+/g, " ").trim() }
/// `text` without the marks of its pictures, a box's or a tool's.
function without(text) { return replaced(text, function() { return "[Image #0]" }).replace(/\[Image #\d+\] ?/g, "") }
