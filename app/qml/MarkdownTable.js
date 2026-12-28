// Copyright (c) 2026 Alex Fabri / https://crtplus.fromhelloworld.com / https://github.com/hotbit9
//
// The tables and fenced code blocks of GitHub's Markdown in a card's text in
// the Chat View, for it to draw each table as a grid (RepliesView's
// TablePart) and each code block as code (CodePart), the rest of the text left
// as it is. A table: a row of cells between pipes, its header; under it a row
// of dashes, a cell of them for each of the header's, a colon at the left,
// right or both ends for the column's alignment; then its rows. A pipe escaped
// (\|) is a cell's text. A row with fewer cells than the header has empty
// ones, one with more has those cut, as GitHub's has. None in a fenced code
// block, which is code. The rows end at a line that is blank or has no pipe:
// where GitHub's would make the next line of prose a row of one cell, a reply
// goes on in words. A code block: a run of three or more backticks or tildes,
// indented three spaces at most, its info string after it (a backtick's with
// no backtick in it), up to a run of the same mark at least as long alone on
// its line, or to the end of the text, as a reply still being written ends.
// A code span, in the rest of the text: a run of backticks up to the next run
// exactly as long, for it to draw its code as code (spans()); and in a
// reply's, the styles of its text (styled()).
.pragma library

/// `text` in parts, in order: { text } for lines as they are, without the
/// line break that joins them to a table or a code block; { head, aligns,
/// rows } for a table, its header's cells, each column's alignment ("left",
/// "right", "center") and its rows' cells, as many as the header's; { code,
/// lang } for a code block, its lines without its fences, each as indented
/// as written but for the spaces its opening fence was indented by, and its
/// info string's first word ("" for none). Null for a text with neither,
/// which most are: found with no line read when it has no fence's marks and
/// no pipe or dash.
function parts(text) {
    if (!_mayHaveBlocks(text)) return null
    var lines = text.split("\n"), out = [], from = 0
    _blocksIn(lines).forEach(function(b) {
        if (b.first > from) out.push({ text: lines.slice(from, b.first).join("\n") })
        if (b.fence) {
            var code = lines.slice(b.first + 1, b.end).map(function(line) { return _unindented(line, b.fence[1].length) })
            out.push({ code: code.join("\n"), lang: b.fence[3].trim().split(/\s+/)[0] })
        } else {
            out.push({ head: b.head, aligns: b.aligns, rows: b.rows })
        }
        from = b.last + 1
    })
    if (out.length === 0) return null
    if (from < lines.length) out.push({ text: lines.slice(from).join("\n") })
    return out
}

/// Where `text`'s code blocks and tables are, in order: { from, to }, `from`
/// at the start of its first line, `to` at the end of its last (its closing
/// fence's, or the text's for a code block still open). Empty for a text with
/// neither.
function blocks(text) {
    if (!_mayHaveBlocks(text)) return []
    var lines = text.split("\n"), starts = [], at = 0
    for (var s = 0; s < lines.length; s++) {
        starts.push(at)
        at += lines[s].length + 1
    }
    return _blocksIn(lines).map(function(b) { return { from: starts[b.first], to: starts[b.last] + lines[b.last].length } })
}

// Whether `text` has a fence's marks, or a pipe and a dash: without, it has
// no code block and no table, and no line of it is read.
function _mayHaveBlocks(text) {
    return text.indexOf("```") >= 0 || text.indexOf("~~~") >= 0 || (text.indexOf("|") >= 0 && text.indexOf("-") >= 0)
}

// The code blocks and tables of `lines`, in order, from line `first` to line
// `last`: a code block's { fence, end }, its opening fence's indent, mark and
// info string as matched, and the line after its code, its closing fence's or
// past the last for one still open; a table's { head, aligns, rows }, as
// parts() gives them.
function _blocksIn(lines) {
    var out = []
    for (var i = 0; i < lines.length; i++) {
        var fence = /^( {0,3})(`{3,}(?!.*`)|~{3,})(.*)$/.exec(lines[i])
        if (fence) {
            var end = i + 1
            while (end < lines.length && !_closes(lines[end], fence[2])) end++
            out.push({ first: i, last: Math.min(end, lines.length - 1), fence: fence, end: end })
            i = end
            continue
        }
        if (i + 1 >= lines.length) break
        var head = cells(lines[i])
        var aligns = head ? _alignsOf(lines[i + 1]) : null
        if (!aligns || aligns.length !== head.length) continue
        var rows = [], k = i + 2
        for (; k < lines.length; k++) {
            var row = cells(lines[k])
            if (!row) break
            while (row.length < head.length) row.push("")
            rows.push(row.slice(0, head.length))
        }
        out.push({ first: i, last: k - 1, head: head, aligns: aligns, rows: rows })
        i = k - 1
    }
    return out
}

/// The cells of a table's row: split at its pipes, those at its ends
/// dropped, a pipe escaped kept as text, each trimmed; null for a line with
/// no pipe.
function cells(line) {
    var s = line.trim(), out = [], cell = "", piped = false
    for (var i = 0; i < s.length; i++) {
        var c = s.charAt(i)
        if (c === "\\" && s.charAt(i + 1) === "|") {
            cell += "|"
            i++
        } else if (c === "|") {
            out.push(cell.trim())
            cell = ""
            piped = true
        } else {
            cell += c
        }
    }
    if (!piped) return null
    out.push(cell.trim())
    if (s.charAt(0) === "|") out.shift()
    if (s.length > 1 && s.charAt(s.length - 1) === "|" && s.charAt(s.length - 2) !== "\\") out.pop()
    return out.length > 0 ? out : null
}

/// `text` cut at its code spans, CommonMark's, in order: { text } as
/// written, { code } for a span's, its backticks off, its line breaks
/// spaces, and a space at both ends one less where it has more than spaces.
/// A run of backticks with none as long after it, or only past a blank line
/// (a paragraph's end), is text, as is one after a backslash. Null for a
/// text with none, which most are: found with no character read when it
/// has no backtick. Kept (_kept): shared, read, never changed.
function spans(text) { return _kept("spans", text, _spansRead) }
function _spansRead(text) {
    var found = _codeSpans(text)
    if (found.length === 0) return null
    var out = [], from = 0
    for (var i = 0; i < found.length; i++) {
        if (found[i].from > from) out.push({ text: text.substring(from, found[i].from) })
        out.push({ code: found[i].code })
        from = found[i].to
    }
    if (from < text.length) out.push({ text: text.substring(from) })
    return out
}

// The code spans of `text` (spans()), in order: { from, to, code }, `from`
// at its opening run, `to` after its closing one.
function _codeSpans(text) {
    var out = []
    if (text.indexOf("`") < 0) return out
    for (var i = 0, from = 0; i < text.length;) {
        if (text.charAt(i) !== "`") { i++; continue }
        if (_escaped(text, i, from)) { i++; continue }
        var run = _runAt(text, i), close = _closingRun(text, i + run, run)
        if (close < 0) { i += run; continue }
        var code = text.substring(i + run, close).replace(/\r?\n/g, " ")
        if (code.length > 2 && code.charAt(0) === " " && code.charAt(code.length - 1) === " " && /[^ ]/.test(code))
            code = code.substring(1, code.length - 1)
        out.push({ from: i, to: close + run, code: code })
        from = i = close + run
    }
    return out
}

/// `text`, a reply's, cut at its code spans (spans()) and where its style
/// changes, in order: { code } for a code span; { text, strong, em, strike,
/// under, link } for the rest, its marks not in it, flagged by the styles it
/// is in, `link` the address of a link it is the text of ("" for none).
/// Strong: **…**, __…__, and with `headings` a line that is a heading (# to
/// ###### and a space at its start, which go, and any #s closing it); em:
/// *…*, _…_; strike: ~~…~~; under: <u>…</u>, as exactly that, the only HTML
/// taken; a link: [text](address), an address with no space in it. As
/// CommonMark has them (and GitHub's for ~~): a mark opens before a word and
/// closes after one, an underscore not inside a word (snake_case_names), a
/// run of marks pairs by the rule of three (**/*.js stays as written), and
/// none across a blank line; a mark that pairs with none stays as written,
/// so a reply still being written restyles only what a mark just closed. One
/// after a backslash is no mark, the backslash not drawn. Unlike them, two
/// names stay as written: one of a language's own between two underscores
/// on each side (__init__, __FILE__: NAME_MARKS), and a path's pattern, an
/// asterisk beside a slash or before a file's extension (**/*.js, *.cpp).
/// Null for a text with none of it, drawn as written, as most are, and a
/// text with code spans and no style spans() has: found with no character
/// read when it has none of the marks. Kept (_kept): shared, read, never
/// changed.
function styled(text, headings) {
    return headings ? _kept("styled", text, _styledWithHeadings) : _kept("styledCell", text, _styledInCell)
}
function _styledWithHeadings(text) { return _styledRead(text, true) }
function _styledInCell(text) { return _styledRead(text, false) }
function _styledRead(text, headings) {
    var heads = headings && HEADING.test(text)
    if (!heads && !STYLE_MARKS.test(text)) return _spansRead(text)
    var src = text, headAt = []
    if (heads) {
        var cut = _headingsOut(text)
        src = cut.text
        headAt = cut.at
    }
    var n = src.length, code = _codeSpans(src)
    // Each character's: 0 text, 1 a mark (not drawn), 2 a mark's character
    // escaped (drawn, no mark), 3 a code span's.
    var kind = new Int8Array(n)
    for (var c = 0; c < code.length; c++) for (var k = code[c].from; k < code[c].to; k++) kind[k] = 3
    var changed = code.length > 0 || headAt.length > 0
    for (var i = src.indexOf("\\"); i >= 0 && i + 1 < n; i = src.indexOf("\\", i + 1)) {
        if (kind[i] !== 0 || kind[i + 1] !== 0) continue
        // A backslash escaped is drawn as written, as is the next character.
        if (src.charAt(i + 1) === "\\") {
            i++
        } else if ("*_~".indexOf(src.charAt(i + 1)) >= 0) {
            kind[i] = 1
            kind[++i] = 2
            changed = true
        }
    }
    // Where each style starts (+1) and ends (-1), by character.
    var styles = { strong: new Int32Array(n + 1), em: new Int32Array(n + 1), strike: new Int32Array(n + 1),
                   under: new Int32Array(n + 1) }
    var linkOf = new Int32Array(n).fill(-1), links = []
    var para = _paragraphs(src)
    function mark(from, to) { for (var m = from; m < to; m++) kind[m] = 1 }
    function span(style, from, to) { styles[style][from]++; styles[style][to]--; changed = true }
    for (var h = 0; h < headAt.length; h++) span("strong", headAt[h][0], headAt[h][1])
    // <u> and </u>, each pair in a paragraph.
    var open = []
    for (i = src.indexOf("<", 0); i >= 0; i = src.indexOf("<", i + 1)) {
        if (kind[i] !== 0) continue
        if (src.substr(i, 3) === "<u>") {
            open.push(i)
        } else if (src.substr(i, 4) === "</u>" && open.length > 0) {
            var o = open.pop()
            if (para[o] !== para[i]) { open = []; continue }
            mark(o, o + 3)
            mark(i, i + 4)
            span("under", o + 3, i)
        }
    }
    // Links, not a picture's (![…](…)).
    for (i = src.indexOf("[", 0); i >= 0; i = src.indexOf("[", i + 1)) {
        if (kind[i] !== 0 || (i > 0 && src.charAt(i - 1) === "!")) continue
        var link = _linkAt(src, i, kind, para)
        if (!link) continue
        mark(i, i + 1)
        mark(link.close, link.end)
        for (k = i + 1; k < link.close; k++) linkOf[k] = links.length
        links.push(link.address)
        changed = true
        i = link.end - 1
    }
    // The runs of marks, then CommonMark's pairing of them.
    var runs = []
    MARK.lastIndex = 0
    for (var found = MARK.exec(src); found; found = MARK.exec(src)) {
        i = found.index
        if (kind[i] !== 0) continue
        var ch = found[0], end = i
        while (end < n && src.charAt(end) === ch && kind[end] === 0) end++
        var run = _run(src, i, end, ch)
        if (run) {
            run.para = para[i]
            runs.push(run)
        }
        MARK.lastIndex = end
    }
    // Where a closer of each kind has found no opener, none below for the
    // next one of its kind either: each run looked at about once.
    var bottom = {}
    for (var closer = 0; closer < runs.length; closer++) {
        var cl = runs[closer], key = cl.ch + (cl.whole % 3) + cl.opens
        while (cl.closes && cl.length > 0) {
            var opener = -1, floor = bottom[key] !== undefined ? bottom[key] : -1
            for (var b = closer - 1; b > floor; b--) {
                var op = runs[b]
                if (op.para !== cl.para) break
                if (op.length === 0 || !op.opens || op.ch !== cl.ch) continue
                if (op.ch === "~" && op.length !== cl.length) continue
                // The rule of three.
                if (op.ch !== "~" && (op.closes || cl.opens) && (op.whole + cl.whole) % 3 === 0
                        && !(op.whole % 3 === 0 && cl.whole % 3 === 0)) continue
                opener = b
                break
            }
            if (opener < 0) {
                bottom[key] = closer - 1
                break
            }
            op = runs[opener]
            var use = op.ch === "~" ? 2 : op.length >= 2 && cl.length >= 2 ? 2 : 1
            var inside = src.substring(op.at + op.length, cl.at)
            if (op.ch === "_" && op.whole === 2 && cl.whole === 2 && NAME_MARKS.test(inside)) {
                op.length = 0
                break
            }
            mark(op.at + op.length - use, op.at + op.length)
            mark(cl.at, cl.at + use)
            span(op.ch === "~" ? "strike" : use === 2 ? "strong" : "em", op.at + op.length, cl.at)
            op.length -= use
            cl.at += use
            cl.length -= use
            for (b = opener + 1; b < closer; b++) runs[b].length = 0
        }
    }
    if (!changed) return null
    // Each run of characters in the same styles and link one segment, its
    // text taken whole between the marks in it.
    var out = [], last = null, lastLink = -1, from = -1, next = 0
    var strong = 0, em = 0, strike = 0, under = 0
    var strongAt = styles.strong, emAt = styles.em, strikeAt = styles.strike, underAt = styles.under
    for (i = 0; i < n; i++) {
        strong += strongAt[i]; em += emAt[i]; strike += strikeAt[i]; under += underAt[i]
        var kindHere = kind[i]
        if (kindHere === 1 || kindHere === 3) {
            if (from >= 0) last.text += src.substring(from, i)
            from = -1
            if (kindHere === 1) continue
            var at = code[next++]
            out.push({ code: at.code })
            last = null
            for (k = i + 1; k < at.to; k++) { strong += strongAt[k]; em += emAt[k]; strike += strikeAt[k]; under += underAt[k] }
            i = at.to - 1
            continue
        }
        if (last && last.strong === (strong > 0) && last.em === (em > 0) && last.strike === (strike > 0)
                && last.under === (under > 0) && lastLink === linkOf[i]) {
            if (from < 0) from = i
            continue
        }
        if (from >= 0) last.text += src.substring(from, i)
        lastLink = linkOf[i]
        last = { text: "", strong: strong > 0, em: em > 0, strike: strike > 0, under: under > 0,
                 link: lastLink >= 0 ? links[lastLink] : "" }
        out.push(last)
        from = i
    }
    if (from >= 0) last.text += src.substring(from, n)
    return out
}

// What may start a style (styled()), a heading's line apart: an asterisk,
// two tildes, a mark escaped, a link's "](", <u>, and an underscore with no
// letter or digit on one side, one inside a word (snake_case_names) pairing
// with none. A text with none of them, as most are, is not cut by
// character.
var STYLE_MARKS = /[*]|~~|\\[*_~]|\]\(|<u>|(?:^|[^A-Za-z0-9])_|_(?:$|[^A-Za-z0-9])/
// A character of a run of marks (styled()).
var MARK = /[*_~]/g
// The names a reply writes between two underscores on each side that are
// names, not a word made strong (styled()): Python's own, and C's and
// Objective-C's macros, in capitals.
var NAME_MARKS = new RegExp("^(?:[A-Z][A-Z0-9_]*|(?:i|r)?(?:add|sub|mul|matmul|truediv|floordiv|mod|pow|lshift|rshift|and|or|xor)"
    + "|init|new|del|repr|str|bytes|format|hash|bool|call|len|iter|next|enter|exit|aenter|aexit|await|aiter|anext"
    + "|getattr|getattribute|setattr|delattr|getitem|setitem|delitem|contains|missing|reversed|length_hint"
    + "|eq|ne|lt|le|gt|ge|divmod|neg|pos|abs|invert|index|int|float|complex|round|trunc|floor|ceil"
    + "|main|name|file|doc|all|dict|class|module|slots|version|path|package|spec|loader|builtins|future|annotations"
    + "|qualname|mro|bases|subclasses|post_init|init_subclass|class_getitem|set_name|get|set|delete|copy|deepcopy"
    + "|reduce|reduce_ex|getstate|setstate|getnewargs|sizeof|fspath|debug|import|cached|wrapped|self|func|code"
    + "|globals|closure|defaults|cause|context|traceback|prepare|instancecheck|subclasscheck|subclasshook|weakref"
    + "|proto|attribute|cplusplus|declspec)$")
var HEADING = /^ {0,3}#{1,6}(?:[ \t]|$)/m

// `text` with its headings' marks out: { text, at }, `at` each heading's
// text's [from, to) in it.
function _headingsOut(text) {
    var lines = text.split("\n"), out = "", at = []
    for (var i = 0; i < lines.length; i++) {
        var m = /^ {0,3}#{1,6}(?:[ \t]+|$)/.exec(lines[i])
        if (m) {
            var line = lines[i].substring(m[0].length).replace(/(?:^|[ \t]+)#+[ \t]*$/, "").replace(/[ \t]+$/, "")
            at.push([out.length, out.length + line.length])
            out += line
        } else {
            out += lines[i]
        }
        if (i + 1 < lines.length) out += "\n"
    }
    return { text: out, at: at }
}

// Each text's reading (spans(), styled()) kept: a card reads its text for
// its look, its width and its long words', each again as any changes, and
// a look's change has every card's read again; a text is read once. All
// dropped at once past KEPT_CHARS of text kept.
var KEPT_CHARS = 1000000
var _keptBy = {}, _keptChars = 0
function _kept(kind, text, read) {
    var store = _keptBy[kind]
    if (store === undefined) store = _keptBy[kind] = new Map()
    var hit = store.get(text)
    if (hit !== undefined) return hit
    if (_keptChars + text.length > KEPT_CHARS) {
        _keptBy = {}
        _keptChars = 0
        store = _keptBy[kind] = new Map()
    }
    var out = read(text)
    store.set(text, out)
    _keptChars += text.length
    return out
}

// Each character's paragraph, by its number: one more after each blank line.
function _paragraphs(text) {
    var n = text.length, out = new Int32Array(n), at = 0, from = 0
    for (var end = text.indexOf("\n"); ; end = text.indexOf("\n", end + 1)) {
        var to = end < 0 ? n : end + 1
        if (at > 0) out.fill(at, from, to)
        if (end < 0) return out
        var next = text.indexOf("\n", end + 1)
        if (next >= 0 && /^[ \t]*$/.test(text.substring(end + 1, next))) at++
        from = to
    }
}

// The link whose [ is at `open`: { close, end, address }, its ] at `close`
// and its ")" before `end`; null for none. Its text in its paragraph, with
// no [ or code span of its own's ] in it; its address right after it in
// brackets, with no space, its own brackets paired.
function _linkAt(text, open, kind, para) {
    var close = -1
    for (var i = open + 1; i < text.length && para[i] === para[open]; i++) {
        var c = text.charAt(i)
        if (kind[i] === 3) continue
        if (c === "\\") { i++; continue }
        if (c === "[") return null
        if (c === "]") { close = i; break }
    }
    if (close <= open + 1 || text.charAt(close + 1) !== "(") return null
    var depth = 0
    for (i = close + 2; i < text.length; i++) {
        c = text.charAt(i)
        if (kind[i] !== 0 || /\s/.test(c)) return null
        if (c === "\\") { i++; continue }
        if (c === "(") depth++
        if (c === ")" && depth-- === 0) break
    }
    if (i >= text.length || i === close + 2) return null
    return { close: close, end: i + 1, address: text.substring(close + 2, i) }
}

// The run of `ch` from `from` to `to` (styled()): { ch, at, length, whole,
// opens, closes }, as CommonMark's delimiter runs, `whole` its length as
// written; null for one that is no mark (a tilde's not two long, a path's
// pattern's asterisks).
function _run(text, from, to, ch) {
    if (ch === "~" && to - from !== 2) return null
    var before = from > 0 ? text.charAt(from - 1) : " ", after = to < text.length ? text.charAt(to) : " "
    if (ch === "*" && (before === "/" || after === "/" || after === "." && /\w/.test(text.charAt(to + 1)))) return null
    var spaceBefore = /\s/.test(before), spaceAfter = /\s/.test(after)
    var markBefore = PUNCTUATION.test(before), markAfter = PUNCTUATION.test(after)
    var left = !spaceAfter && (!markAfter || spaceBefore || markBefore)
    var right = !spaceBefore && (!markBefore || spaceAfter || markAfter)
    return {
        ch: ch, at: from, length: to - from, whole: to - from,
        opens: ch === "_" ? left && (!right || markBefore) : left,
        closes: ch === "_" ? right && (!left || markAfter) : right
    }
}
var PUNCTUATION = /[!-\/:-@\[-`{-~\u00a1-\u00bf\u2010-\u2027\u2030-\u205e\u2e00-\u2e7f\u3000-\u303f]/

/// `segments` (spans(), styled()) as rich text for a TextEdit: laid out as
/// the text as written would be, its spaces, tabs and line breaks kept, each
/// span in `family` at `size` points on `fill`. Its styles as `look` has
/// them: strong text `strongWeight` (a font weight), or on `strongFill`
/// where that is not "" (a font that draws no bold); em italic, or in
/// `emColor` where that is not ""; a link's text, underlined, in
/// `linkColor`, a link to its address where it is the web's (http, https)
/// or a path (LOCAL), which is opened only where it names a file or
/// folder.
function spansHtml(segments, family, size, fill, look) {
    var html = "", font = String(family).replace(/['"<>&;]/g, ""), filled = false
    for (var i = 0; i < segments.length; i++) {
        var s = segments[i]
        if (s.code !== undefined) {
            html += "<span style=\"font-family:'" + font + "'; font-size:" + size + "pt; background-color:" + fill + "\">"
                    + _html(s.code) + "</span>"
            filled = true
            continue
        }
        // A CR LF one line break, as in a plain text, not two.
        var part = _html(s.text.replace(/\r\n/g, "\n"))
        // Qt's HTML gives a line break's next paragraph the style of the
        // character before it, and Qt Quick fills a paragraph whose style
        // has a fill whole (QQuickTextNodeEngine::addTextBlock): a break
        // after a fill a line break within its paragraph instead.
        var fills = s.strong && !!look.strongFill
        if (fills) part = part.replace(/\n/g, "<br />")
        else if (filled && part.charAt(0) === "\n") part = "<br />" + part.substring(1)
        filled = fills
        if (s.strong) part = fills ? "<span style=\"background-color:" + look.strongFill + "\">" + part + "</span>"
                                   : "<span style=\"font-weight:" + look.strongWeight + "\">" + part + "</span>"
        if (s.under || s.link) part = "<span style=\"text-decoration:underline\">" + part + "</span>"
        if (s.em) part = look.emColor ? "<span style=\"color:" + look.emColor + "\">" + part + "</span>"
                                      : "<span style=\"font-style:italic\">" + part + "</span>"
        if (s.strike) part = "<span style=\"text-decoration:line-through\">" + part + "</span>"
        if (s.link && (WEB.test(s.link) || LOCAL.test(s.link)))
            part = "<a href=\"" + _html(s.link).replace(/"/g, "&quot;") + "\" style=\"color:" + look.linkColor + "\">" + part + "</a>"
        html += part
    }
    // Qt's HTML drops a line break just after <p> and one just before </p>,
    // as HTML does after <pre>: one more each side keeps the text's own.
    return "<p style=\"white-space:pre-wrap; margin:0\">\n" + html + "\n</p>"
}

/// The width of the longest line of `segments` (spans(), styled()) as
/// drawn, a span on the line it starts on, by `advance` for the text (given
/// the text and its segment, for its style) and `codeAdvance` for the spans,
/// a pixel over, as longest().
function longestSpanned(segments, advance, codeAdvance) {
    var most = 0, line = 0
    for (var i = 0; i < segments.length; i++) {
        if (segments[i].code !== undefined) {
            line += codeAdvance(segments[i].code)
            continue
        }
        var lines = segments[i].text.split("\n")
        line += advance(lines[0], segments[i])
        for (var k = 1; k < lines.length; k++) {
            most = Math.max(most, line)
            line = advance(lines[k], segments[i])
        }
    }
    return Math.ceil(Math.max(most, line)) + 1
}

/// What a rich text's TextEdit gives of its text (its selectedText,
/// getText()) as plain text: its paragraphs and lines a line break apart.
function plain(text) { return text.replace(/[\u2028\u2029]/g, "\n") }

function _html(text) { return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }

/// Whether `address` is the web's, the only links opened (styled()) but
/// for a path's (LOCAL).
var WEB = /^https?:\/\/[^\s]/i
/// Whether `address` is a path, with no scheme (a :line after a name is
/// none): absolute, from ~, or in the pane's folder.
var LOCAL = /^(?![a-z][a-z0-9+.-]*:(?!\d))[^\s#?]+$/i

// The run of backticks at `i`.
function _runAt(text, i) {
    var n = 0
    while (text.charAt(i + n) === "`") n++
    return n
}

// After an odd number of backslashes, since `from`.
function _escaped(text, i, from) {
    var n = 0
    while (i - n - 1 >= from && text.charAt(i - n - 1) === "\\") n++
    return n % 2 === 1
}

// Where the next run of exactly `run` backticks from `from` starts, before a
// blank line; -1 for none.
function _closingRun(text, from, run) {
    for (var i = from; i < text.length;) {
        var c = text.charAt(i)
        if (c === "\n") {
            var next = text.indexOf("\n", i + 1)
            if (/^[ \t]*$/.test(text.substring(i + 1, next < 0 ? text.length : next))) return -1
        }
        if (c !== "`") { i++; continue }
        var n = _runAt(text, i)
        if (n === run) return i
        i += n
    }
    return -1
}

/// The text of `parts` that is in neither a table nor a code block, its
/// parts a line apart.
function textOf(parts) {
    return parts.filter(function(p) { return p.text !== undefined }).map(function(p) { return p.text }).join("\n")
}

/// The width of `text`'s longest line by `advance` (a FontMetrics'
/// advanceWidth), a pixel over, so that a text that width does not wrap.
function longest(text, advance) {
    var lines = text.split("\n"), most = 0
    for (var i = 0; i < lines.length; i++) most = Math.max(most, advance(lines[i]))
    return Math.ceil(most) + 1
}

/// The widths of `table`'s columns, `pad` on each side of each: `natural`,
/// its widest cell's on one line; `least`, its longest word's, which no
/// wrapping makes narrower. By `headAdvance` for the header (bold), by
/// `advance` for its rows; a cell `segmentsOf` cuts into segments (spans(),
/// styled()) as drawn, by those given its segment too, and `codeAdvance` for
/// its code spans (spannedWidths()).
function measure(table, advance, headAdvance, pad, segmentsOf, codeAdvance) {
    var natural = [], least = []
    for (var c = 0; c < table.head.length; c++) {
        var most = 0, word = 0
        for (var r = -1; r < table.rows.length; r++) {
            var text = r < 0 ? table.head[c] : table.rows[r][c], width = r < 0 ? headAdvance : advance
            if (text === "") continue
            var segments = segmentsOf ? segmentsOf(text) : null
            if (segments) {
                var drawn = spannedWidths(segments, width, codeAdvance)
                most = Math.max(most, drawn.line)
                word = Math.max(word, drawn.word)
                continue
            }
            most = Math.max(most, width(text))
            var words = text.split(/\s+/)
            for (var w = 0; w < words.length; w++) if (words[w] !== "") word = Math.max(word, width(words[w]))
        }
        natural.push(Math.ceil(most) + 1 + 2 * pad)
        least.push(Math.ceil(word) + 1 + 2 * pad)
    }
    return { natural: natural, least: least }
}

/// What `segments` (spans(), styled()) take as drawn: { line, word }, the
/// width of its longest line and of its longest word, a word running on
/// across a change of style; by `advance` for the text, given the text and
/// its segment, and `codeAdvance` for the code spans.
function spannedWidths(segments, advance, codeAdvance) {
    var line = 0, most = 0, word = 0, longestWord = 0
    for (var i = 0; i < segments.length; i++) {
        var s = segments[i], code = s.code !== undefined
        var lines = (code ? s.code : s.text).split("\n")
        for (var k = 0; k < lines.length; k++) {
            if (k > 0) {
                most = Math.max(most, line)
                longestWord = Math.max(longestWord, word)
                line = word = 0
            }
            line += code ? codeAdvance(lines[k]) : advance(lines[k], s)
            var pieces = lines[k].split(/(\s+)/)
            for (var p = 0; p < pieces.length; p++) {
                if (pieces[p] === "") continue
                if (/^\s/.test(pieces[p])) {
                    longestWord = Math.max(longestWord, word)
                    word = 0
                } else {
                    word += code ? codeAdvance(pieces[p]) : advance(pieces[p], s)
                }
            }
        }
    }
    return { line: Math.max(most, line), word: Math.max(longestWord, word) }
}

function _sum(list) { return list.reduce(function(a, b) { return a + b }, 0) }

/// The width a grid of `size`'s columns (measure()) takes on one line, its
/// rules in it, a pixel each.
function naturalWidth(size) { return _sum(size.natural) + size.natural.length + 1 }

/// `size`'s columns' widths in `room`, the grid's with its rules: each its
/// natural width while all fit. Else the columns no wider than an even share
/// of the room left keep theirs, a short column whole, and the others share
/// what is left, each its least width and of the rest in proportion to what
/// it lacks, their long cells wrapping; where that leaves one short of its
/// least, all of them share the room so. Where even their least widths do
/// not fit, those, the grid wider than the room (`scrolls`). `width` the
/// grid's. A grid narrower than `size.width`, what is over it needing more,
/// is made as wide, its columns sharing the rest.
function fit(size, room) {
    var count = size.natural.length, lines = count + 1, whole = _sum(size.natural) + lines
    if (whole <= room) {
        var over = Math.max(0, Math.floor(Math.min(size.width, room)) - whole), each = Math.floor(over / count)
        return { widths: size.natural.map(function(w, c) { return w + each + (c === count - 1 ? over - each * count : 0) }),
                 width: whole + over, scrolls: false }
    }
    if (_sum(size.least) + lines > room)
        return { widths: size.least.slice(), width: _sum(size.least) + lines, scrolls: true }
    var widths = [], left = room - lines, open = []
    for (var c = 0; c < count; c++) open.push(c)
    for (var kept = true; kept && open.length > 0;) {
        kept = false
        var share = left / open.length
        for (var i = open.length - 1; i >= 0; i--) {
            if (size.natural[open[i]] > share) continue
            widths[open[i]] = size.natural[open[i]]
            left -= size.natural[open[i]]
            open.splice(i, 1)
            kept = true
        }
    }
    var shared = _shared(size, open, left)
    if (shared === null) {
        open = []
        for (c = 0; c < count; c++) open.push(c)
        shared = _shared(size, open, room - lines)
    }
    for (i = 0; i < open.length; i++) widths[open[i]] = shared[i]
    return { widths: widths, width: _sum(widths) + lines, scrolls: false }
}

// `room` shared by the columns `open`: each its least width, and of what is
// left over them in proportion to what it lacks of its natural width; null
// where their least widths do not fit.
function _shared(size, open, room) {
    var least = 0, lacking = 0
    for (var i = 0; i < open.length; i++) {
        least += size.least[open[i]]
        lacking += size.natural[open[i]] - size.least[open[i]]
    }
    if (least > room) return null
    return open.map(function(c) {
        return Math.floor(size.least[c] + (lacking > 0 ? (room - least) * (size.natural[c] - size.least[c]) / lacking : 0))
    })
}

/// `table` (parts()) as a list, for an app that takes only text and has no
/// tables, as Slack: each row's cells, a line each after its column's name,
/// the rows a blank line apart. Of what the person typed (`mine`), its code
/// spans alone are read, as it is drawn.
function listed(table, mine) {
    function line(cell) {
        return _segmentsOf(cell, mine).map(function(s) {
            if (s.code !== undefined) return s.code
            return s.link && WEB.test(s.link) && s.text.indexOf(s.link) < 0 ? s.text + " (" + s.link + ")" : s.text
        }).join("").replace(/\s+/g, " ").trim()
    }
    var names = table.head.map(line)
    if (table.rows.length === 0) return names.join(", ")
    return table.rows.map(function(row) {
        return row.map(line).map(function(cell, c) { return cell === "" ? "" : (names[c] === "" ? "" : names[c] + ": ") + cell })
            .filter(function(cell) { return cell !== "" })
            .map(function(cell, i) { return (i > 0 ? "\u2022 " : "") + cell }).join("\n")
    }).join(names.length > 1 ? "\n\n" : "\n")
}

/// `table` as an HTML table, for an editor that has them, as Confluence's:
/// its header, its columns' alignments and its text's styles.
function html(table, mine) {
    function cell(text) {
        return _segmentsOf(text, mine).map(function(s) {
            if (s.code !== undefined) return "<code>" + _html(s.code) + "</code>"
            var part = _html(s.text).replace(/\r?\n/g, "<br>")
            if (s.em) part = "<em>" + part + "</em>"
            if (s.strong) part = "<strong>" + part + "</strong>"
            if (s.strike) part = "<s>" + part + "</s>"
            if (s.under) part = "<u>" + part + "</u>"
            if (s.link && WEB.test(s.link)) part = "<a href=\"" + _html(s.link).replace(/"/g, "&quot;") + "\">" + part + "</a>"
            return part
        }).join("")
    }
    function row(cells, tag) {
        return "<tr>" + cells.map(function(text, c) {
            var side = table.aligns[c] === "left" ? "" : " style=\"text-align: " + table.aligns[c] + "\""
            return "<" + tag + side + ">" + cell(text) + "</" + tag + ">"
        }).join("") + "</tr>"
    }
    return "<table><thead>" + row(table.head, "th") + "</thead><tbody>"
           + table.rows.map(function(cells) { return row(cells, "td") }).join("") + "</tbody></table>"
}

// A cell's segments (spans(), styled()), one for a text with none.
function _segmentsOf(cell, mine) { return (mine ? spans(cell) : styled(cell, false)) || [{ text: cell }] }

/// Whether a cell's text is a number, with its unit at most.
function isFigure(text) { return /[0-9]/.test(text) && text.replace(/[^A-Za-z\u00c0-\uffff]/g, "").length <= 3 }

function _alignsOf(line) {
    var row = cells(line)
    if (!row) return null
    for (var i = 0; i < row.length; i++) {
        if (!/^:?-+:?$/.test(row[i])) return null
        var left = row[i].charAt(0) === ":", right = row[i].charAt(row[i].length - 1) === ":"
        row[i] = left && right ? "center" : right ? "right" : "left"
    }
    return row
}

// `line` of a code block whose fence was indented by `indent` spaces: up to
// as many taken off its start, as GitHub's are.
function _unindented(line, indent) {
    var n = 0
    while (n < indent && line.charAt(n) === " ") n++
    return line.substring(n)
}

/// `text` with each tab as the spaces to the next of every `width`
/// columns, as code is drawn (CodePart's tabStopDistance), to measure it.
function untabbed(text, width) {
    if (text.indexOf("\t") < 0) return text
    return text.split("\n").map(function(line) {
        var out = ""
        for (var i = 0; i < line.length; i++) {
            var c = line.charAt(i)
            if (c !== "\t") out += c
            else do out += " "; while (out.length % width !== 0)
        }
        return out
    }).join("\n")
}

// Closed by a run of its mark, at least as long, alone on its line.
function _closes(line, fence) {
    var t = line.trim()
    return line.search(/\S/) <= 3 && t.length >= fence.length && t.split(fence.charAt(0)).length - 1 === t.length
}
