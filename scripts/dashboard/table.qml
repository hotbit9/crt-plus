// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A table of GitHub's Markdown in a reply in a pane's Chat View, drawn as a
// grid (MarkdownTable.js, RepliesView's TablePart): its header, its separator
// row of dashes with the columns' alignments, its rows; the lines before and
// after it as they were, plain text in the cards' font and color, wrapping as
// theirs do. The header bold, each column aligned as its separator says, emoji
// whole, a pipe escaped (\|) a cell's text, a row with fewer or more cells than
// the header padded or cut. Thin rules in a tone of the text's color. The
// columns as wide as what is in them; in a pane too narrow, the long cells
// wrapped, and where even that is too wide, the grid scrolled sideways inside
// the card, which grows no wider than the column, the wheel and a trackpad's
// scroll up and down still moving the feed over it. The same grid for each AI
// tool: each one's reply read from a transcript written as it writes them
// (AiSessionLookup.readTurns), its separator row there, and taken into the
// view as its reads put them; Codex's a reply that is a table and nothing
// else. A click on a cell selects the card, a drag in it picks its text, which
// is what Copy and Translate are given then; the card's own text (Copy,
// Translate) is the Markdown it was written in; a table in a fenced code
// block stays code (code.qml); read aloud, a row at a time,
// each cell after its header's name, with no pipes or dashes. Zoomed with
// Command and the wheel, and with a pinch, over it. Its AI tool is
// ai-standin.zsh, sent nothing. The clipboard is the harness's own, speech
// its stand-in. cocoa only.
import QtQuick
import "../../app/qml/utils.js" as Utils
DashboardDriver {
    id: t
    readonly property string aiId: "99999999-aaaa-4bbb-8ccc-dddddddddddd"
    readonly property string home: probe.run("printf %s \"$HOME\"")
    readonly property string day: probe.run("date +%Y/%m/%d").trim()
    property var ai: null
    property var view: null
    property var turns: ({})
    property var asked: ({})
    property int request: 9000
    property real base: 0
    property real feedWas: 0
    property real textWas: 0
    property real widthWas: 0
    property string selected: ""
    readonly property string pictures: probe.env("PICTURES")

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }

    // ---- the replies' texts
    readonly property string testTable: "| Name | Language | Stars | Status |\n|---|---|---:|:---:|\n"
                                        + "| CRT Plus | C++ / QML | 1,204 | \u2705 Active |\n"
                                        + "| crt-sessiond | C | 312 | \u2705 Active |\n"
                                        + "| qmltermwidget | C++ | 87 | \u26a0\ufe0f Forked |\n"
                                        + "| Dashboard | JS / HTML | 45 | \ud83e\uddea Beta |"
    readonly property string before: "Here are the projects:\n"
    readonly property string after: "\nAll four build on the Mac, the stars counted last week."
    readonly property string mixed: before + "\n" + testTable + "\n" + after
    readonly property string codexTable: "| Item | Quantity | Unit price |\n|:-----|---------:|-----------:|\n"
                                         + "| Notebook | 3 | $4.50 |\n| Pencil | 12 | $0.75 |\n| Eraser | 5 | $1.20 |"
    readonly property string edgeTable: "| Expression | Means |\n| - | - |\n| a \\| b | a or b |\n| x | y | cut |\n| alone |"
    readonly property string longTable: "| Setting | What it does |\n|---|---|\n"
                                        + "| Chat View Look | Draws the replies in the colors of CRT Plus, or in the profile's colors, with the system's font or the terminal's |\n"
                                        + "| Text Size | The size of the replies' text, which a pinch or Command and the wheel change while the view is shown |\n"
                                        + "| Read Aloud | Reads each reply as it comes, in the voice picked in Settings, at the speed set there |"
    readonly property string wideTable: "| Page | Address | Notes |\n|---|---|---|\n"
                                        + "| Home | https://crtplus.fromhelloworld.com/a/very/long/path/that/does/not/break/anywhere/index.html | the start |\n"
                                        + "| Update | https://crtplus.fromhelloworld.com/update/appcast-with-a-long-name-that-goes-on-and-on.xml | Sparkle's |"
    readonly property string inCode: "Not a table, but code:\n```\n| a | b |\n|---|---|\n| 1 | 2 |\n```"

    // ---- each tool's transcript, as it writes it
    readonly property var tools: [
        { program: "claude", id: "11111111-2222-4333-8444-555555555555", text: testTable },
        { program: "codex", id: "22222222-3333-4444-8555-666666666666", text: codexTable },
        { program: "copilot", id: "33333333-4444-4555-8666-777777777777", text: testTable },
        { program: "agy", id: "44444444-5555-4666-8777-888888888888", text: codexTable }
    ]
    function write(path, records) {
        var full = home + "/" + path
        probe.run("mkdir -p \"$(dirname '" + full + "')\" && cat > '" + full + "' <<'XXX'\n"
                  + records.map(function(r) { return JSON.stringify(r) }).join("\n") + "\nXXX")
    }
    /// Its records, each with the time it was written, as each tool names it.
    function transcript(tool) {
        var id = tool.id, answer = tool.text, at = "2026-12-21T09:00:00.000Z"
        if (tool.program === "claude")
            write(".claude/projects/-table/" + id + ".jsonl", [
                { type: "user", timestamp: at, origin: { kind: "human" }, message: { role: "user", content: "Make a table" } },
                { type: "assistant", timestamp: at, message: { id: "m1", content: [{ type: "text", text: answer }], stop_reason: "end_turn" } }])
        else if (tool.program === "codex")
            write(".codex/sessions/" + day + "/rollout-2026-12-21T00-00-00-" + id + ".jsonl", [
                { type: "response_item", timestamp: at, payload: { type: "message", role: "user", content: [{ type: "input_text", text: "Make a table" }],
                                                    internal_chat_message_metadata_passthrough: { content_item_metadata: [{ provenance: { type: "user" } }] } } },
                { type: "response_item", timestamp: at, payload: { type: "message", role: "assistant", phase: "final_answer",
                                                    content: [{ type: "output_text", text: answer }] } },
                { type: "event_msg", timestamp: at, payload: { type: "task_complete", last_agent_message: answer } }])
        else if (tool.program === "copilot")
            write(".copilot/session-state/" + id + "/events.jsonl", [
                { type: "user.message", timestamp: at, data: { content: "Make a table" } },
                { type: "assistant.message", timestamp: at, data: { content: answer } }])
        else
            write(".gemini/antigravity-cli/brain/" + id + "/.system_generated/logs/transcript.jsonl", [
                { type: "USER_INPUT", created_at: at, content: "<USER_REQUEST>Make a table</USER_REQUEST>" },
                { type: "PLANNER_RESPONSE", created_at: at, content: answer, step_index: 1 }])
    }
    Connections {
        target: aiSessions
        function onTurnRead(requestId, turn) { if (requestId > 9000) { var all = t.turns; all[requestId] = turn; t.turns = all } }
    }
    function readAll(program, id) { request++; aiSessions.readTurns(request, "table", program, id, "", 5); return request }
    /// The reply texts of the turns read for `tool`.
    function repliesRead(tool) {
        var list = turns[asked[tool.program]].turns || [], out = []
        for (var i = 0; i < list.length; i++)
            for (var j = 0; j < (list[i].replies || []).length; j++) out.push(list[i].replies[j].text)
        return out
    }
    /// The turns read for `tool` taken into the view as its reads are
    /// (RepliesView._take), each its own place in it, after the others.
    function takeRead(tool, at) {
        var read = JSON.parse(JSON.stringify(turns[asked[tool.program]]))
        for (var i = 0; i < read.turns.length; i++) {
            read.turns[i].at = at + i * 10
            for (var j = 0; j < (read.turns[i].replies || []).length; j++) read.turns[i].replies[j].at = at + i * 10 + j + 1
        }
        view._take(read)
    }

    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function bubbleAt(at, replyAt) {
        return all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible && i.at === at && i.replyAt === replyAt }, true)[0] || null
    }
    function bubbleOf(text) {
        return all(view, function(i) { return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer") && i.visible && i.text === text }, true)[0] || null
    }
    function cardIn(b) { return named(b, "repliesCard") }
    function tablesIn(b) { return all(b, function(i) { return i.objectName === "repliesTable" && i.visible }, false) }
    function bodiesIn(b) { return all(b, function(i) { return i.objectName === "repliesBody" && i.visible }, false) }
    function cellsIn(table) { return all(table, function(i) { return i.objectName === "repliesCell" }, false) }
    function cell(table, row, column) { return cellsIn(table).filter(function(c) { return c.row === row && c.column === column })[0] || null }
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    function rectOf(item) {
        var p = laidOut(item).mapToItem(view, 0, 0)
        return { x: p.x, y: p.y, right: p.x + item.width, bottom: p.y + item.height }
    }
    function clickAt(item, x, y) {
        var p = laidOut(item).mapToItem(null, x, y)
        probe.clickInView(a, p.x, p.y, false, 0, 1)
    }
    function clickMiddle(item) { clickAt(item, item.width / 2, item.height / 2) }
    function middleOf(item) { return laidOut(item).mapToItem(null, item.width / 2, item.height / 2) }
    /// `b`'s card in sight, its top a little under the feed's.
    function bringIn(b) {
        view.following = false
        view.feed.contentY = Math.max(0, Math.min(view.feed.contentHeight - view.feed.height,
                                                  laidOut(b).mapToItem(view.feed.contentItem, 0, 0).y - 20))
    }
    function sameColor(x, y) { return Math.abs(x.r - y.r) + Math.abs(x.g - y.g) + Math.abs(x.b - y.b) < 0.01 }
    function windowRoot() { var r = a.contentItem; while (r.parent) r = r.parent; return r }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/table-" + name + ".png"
        windowRoot().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    property QtObject translatorStandIn: QtObject {
        property bool available: true
        property var asked: []
        function show(text, item, x, y) { asked = asked.concat([text]); return true }
    }

    /// `b`'s one table: its cells' texts, row by row, "|" between them.
    function cellTexts(table) {
        var out = []
        for (var r = 0; r < table.rowCount; r++) {
            var row = []
            for (var c = 0; c < table.columns; c++) { var x = cell(table, r, c); row.push(x ? x.text : "?") }
            out.push(row.join("|"))
        }
        return out.join(" / ")
    }
    /// Its cells' alignments, left to right, of row `row`.
    function alignments(table, row) {
        var out = []
        for (var c = 0; c < table.columns; c++) {
            var h = cell(table, row, c).horizontalAlignment
            out.push(h === TextEdit.AlignRight ? "right" : h === TextEdit.AlignHCenter ? "center" : "left")
        }
        return out.join(",")
    }
    /// The checks every table's grid passes, wherever it is: its header bold
    /// and on a fill, the rest not; in the card's text color; rules drawn;
    /// within its card's text, the card within the column.
    function grid(b, table, at) {
        var card = cardIn(b), cells = cellsIn(table)
        var heads = cells.filter(function(c) { return c.row === 0 }), rest = cells.filter(function(c) { return c.row > 0 })
        check(heads.length === table.columns && heads.every(function(c) { return c.font.weight === view._strong }),
              "its header bold" + at)
        check(rest.every(function(c) { return c.font.weight !== view._strong || view._strong === Font.Normal }), "its rows not" + at)
        check(cells.every(function(c) { return c.font.family === view.fontFamily && c.font.pointSize === view.textSize
                                               && sameColor(c.color, b.mine ? view._mineText : view._toolText)
                                               && c.textFormat === TextEdit.PlainText }),
              "its cells in the cards' font, size and text color, as plain text" + at)
        var head = named(table, "repliesTableHead")
        check(!!head && head.visible && !sameColor(head.color, card.color), "the header on a fill" + at)
        var rules = all(table, function(i) { return i.objectName === "repliesTableRule" && i.visible }, false)
        check(rules.length >= (table.columns - 1) + (table.rowCount - 1), "its rules drawn: " + rules.length + at)
        check(rules.every(function(r) { return sameColor(r.color, table.ruleColor) && Math.min(r.width, r.height) <= 1 }), "thin, in one color" + at)
        var mid = Utils.mix(card.color, b.mine ? view._mineText : view._toolText, 0.5)
        check(Math.abs(table.ruleColor.r - mid.r) + Math.abs(table.ruleColor.g - mid.g) + Math.abs(table.ruleColor.b - mid.b) < 0.35,
              "the rules a tone of the text's color on the card" + at)
        var tr = rectOf(table), cr = rectOf(card)
        check(tr.x >= cr.x + view._textInset - 0.5 && tr.right <= cr.right - view._textInset + 0.5,
              "the grid within the card's text: " + Math.round(tr.x) + "-" + Math.round(tr.right) + " in " + Math.round(cr.x) + "-" + Math.round(cr.right) + at)
        check(card.width <= Math.max(b.room, b.wants) + 0.5 && card.width <= b.widest + 0.5,
              "the card no wider than its limit: " + Math.round(card.width) + " / " + Math.round(b.room) + at)
        var time = named(b, "repliesTime")
        check(time.visible && time.width >= time.implicitWidth - 0.5, "its time whole at its top right" + at)
    }
    /// Columns as wide as what is in them: no cell wrapped, each column just
    /// wider than its widest cell.
    function fitsItsCells(table, at) {
        var cells = cellsIn(table)
        check(cells.every(function(c) { return c.lineCount === 1 }), "no cell wrapped" + at)
        check(!table.fit.scrolls && table.contentWidth <= table.width + 0.5, "not scrolled" + at)
        var tight = true
        for (var c = 0; c < table.columns; c++) {
            var widest = 0
            for (var r = 0; r < table.rowCount; r++) widest = Math.max(widest, cell(table, r, c).implicitWidth)
            var inside = table.fit.widths[c] - 2 * table.padX
            tight = tight && inside >= widest - 0.5 && inside - widest <= 3
        }
        check(tight, "each column as wide as its widest cell: " + table.fit.widths.map(Math.round).join(",") + at)
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 60000 0\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            view.translator = t.translatorStandIn
            // ---- each tool's reply, read from its transcript
            var all = {}
            for (var i = 0; i < tools.length; i++) { transcript(tools[i]); all[tools[i].program] = readAll(tools[i].program, tools[i].id) }
            asked = all
            until(function() { return tools.every(function(x) { return turns[asked[x.program]] !== undefined }) }, "each tool's turns read")
        },
        function() {
            for (var i = 0; i < tools.length; i++) {
                var said = repliesRead(tools[i])
                same(said.length + " " + JSON.stringify(said[0]), "1 " + JSON.stringify(tools[i].text),
                     tools[i].program + ": its reply read as written, its separator row in it")
            }
            base = 100000000
            for (i = 0; i < tools.length; i++) takeRead(tools[i], base + i * 1000)
            put(base + 10000, -1, true, "Show the projects")
            put(base + 10000, base + 10001, false, mixed)
            put(base + 11000, -1, true, "And the edges")
            put(base + 11000, base + 11001, false, edgeTable)
            put(base + 11000, base + 11002, false, inCode)
            put(base + 12000, -1, true, "And the long ones")
            put(base + 12000, base + 12001, false, longTable)
            put(base + 12000, base + 12002, false, wideTable)
            until(function() { return !!bubbleOf(mixed) && !!bubbleOf(wideTable) && !!bubbleAt(base + 1000, base + 1001) }, "the cards in the view")
        },
        function() {
            // ---- a table in a reply between lines of text, in a wide pane
            for (var i = 0; i < tools.length; i++) {
                var b = bubbleAt(base + i * 1000, base + i * 1000 + 1)
                same(b ? b.text : "none", tools[i].text, tools[i].program + ": its card's text the reply read")
            }
            var m = bubbleOf(mixed)
            same(tablesIn(m).length, 1, "one table drawn in the card")
            bringIn(m)
            pause(300)
        },
        function() { picture("wide"); pause(300) },
        function() {
            var m = bubbleOf(mixed), table = tablesIn(m)[0], bodies = bodiesIn(m)
            same(bodies.map(function(x) { return JSON.stringify(x.text) }).join(" + "), JSON.stringify(before) + " + " + JSON.stringify(after),
                 "the lines before and after it, as they were")
            check(bodies.every(function(x) { return x.textFormat === TextEdit.PlainText && x.wrapMode === TextEdit.Wrap
                                                    && x.font.family === view.fontFamily && x.font.pointSize === view.textSize
                                                    && sameColor(x.color, view._toolText) && x.width === bodies[0].width }),
                  "in the cards' font, size and color, wrapping as before")
            check(rectOf(bodies[0]).bottom <= rectOf(table).y && rectOf(table).bottom <= rectOf(bodies[1]).y, "the grid between them")
            same(table.columns + "x" + table.rowCount, "4x5", "four columns, a header and four rows")
            same(cellTexts(table), "Name|Language|Stars|Status / CRT Plus|C++ / QML|1,204|\u2705 Active / crt-sessiond|C|312|\u2705 Active"
                                   + " / qmltermwidget|C++|87|\u26a0\ufe0f Forked / Dashboard|JS / HTML|45|\ud83e\uddea Beta",
                 "its cells, the emoji whole")
            same(alignments(table, 1), "left,left,right,center", "each column aligned as its separator says")
            same(alignments(table, 0), "left,left,right,center", "its header too")
            grid(m, table, "")
            fitsItsCells(table, "")
            var card = cardIn(m)
            check(card.width < m.room - 40 && Math.abs(card.width - card.needs) <= 0.5, "the card hugs what it holds, within the column: "
                  + Math.round(card.width) + " / " + Math.round(m.room))
            check(card.needs >= table.fit.width + 2 * view._textInset - 0.5, "as wide as the grid at least")
            same(m.text, mixed, "the card's text the Markdown as written")
        },
        function() {
            // ---- Codex's: a reply that is a table alone
            var b = bubbleAt(base + 1000, base + 1001), table = tablesIn(b)[0]
            same(bodiesIn(b).length, 0, "Codex: no line of text, a table alone")
            same(table.columns + "x" + table.rowCount, "3x4", "Codex: three columns, a header and three rows")
            same(alignments(table, 1), "left,right,right", "Codex: aligned as its separator says")
            same(cellTexts(table), "Item|Quantity|Unit price / Notebook|3|$4.50 / Pencil|12|$0.75 / Eraser|5|$1.20", "Codex: its cells")
            grid(b, table, ", Codex")
            fitsItsCells(table, ", Codex")
            var m = tablesIn(bubbleOf(mixed))[0]
            check(sameColor(table.ruleColor, m.ruleColor) && table.padX === m.padX && table.padY === m.padY,
                  "Codex's grid as Claude Code's: one style for every tool")
            for (var i = 2; i < tools.length; i++) {
                var x = bubbleAt(base + i * 1000, base + i * 1000 + 1)
                same(tablesIn(x).length + " " + bodiesIn(x).length, "1 0", tools[i].program + ": its table drawn alone")
            }
            bringIn(b)
            pause(300)
        },
        function() { picture("codex"); pause(300) },
        function() {
            // ---- the edges: a pipe escaped, rows short and long; in code, none
            var e = tablesIn(bubbleOf(edgeTable))[0]
            same(cellTexts(e), "Expression|Means / a | b|a or b / x|y / alone|", "an escaped pipe a cell's text; a row cut, one padded")
            same(tablesIn(bubbleOf(inCode)).length, 0, "no table in a code block")
            same(bodiesIn(bubbleOf(inCode)).map(function(x) { return x.text }).join(), "Not a table, but code:", "the line before a code block as it was")
            same(all(bubbleOf(inCode), function(i) { return i.objectName === "repliesCodeText" && i.visible }, false).map(function(x) { return x.text }).join(),
                 "| a | b |\n|---|---|\n| 1 | 2 |", "a code block's lines as they were, drawn as code")
            // ---- a click on a cell selects the card; its tools beside it
            var m = bubbleOf(mixed), table = tablesIn(m)[0]
            bringIn(m)
            clickMiddle(cell(table, 1, 1))
            until(function() { return m.selected }, "a click on a cell: its card selected")
        },
        function() {
            var m = bubbleOf(mixed), k = named(m, "repliesCardTools"), c = rectOf(cardIn(m)), r = rectOf(k)
            check(k.visible && k.outside && r.x >= c.right && r.right <= view.width, "its tools beside it, in the view")
            named(k, "repliesToolCopy").activated()
            until(function() { return probe.clipboardText() === mixed }, "Copy: the Markdown as written")
        },
        function() {
            named(named(bubbleOf(mixed), "repliesCardTools"), "repliesToolTranslate").activated()
            until(function() { var s = t.translatorStandIn.asked; return s[s.length - 1] === mixed }, "Translate: the Markdown as written")
        },
        function() {
            speechStandIn.utterances()
            named(named(bubbleOf(mixed), "repliesCardTools"), "repliesToolSpeak").activated()
            until(function() { return speech.speakingId !== "" }, "Read Aloud: it is read")
        },
        function() {
            var u = speechStandIn.utterances(), said = u.length > 0 ? u[0].text : ""
            check(said.indexOf("|") < 0 && said.indexOf("--") < 0, "read aloud: no pipes, no dashes")
            check(said.indexOf("Name: CRT Plus, Language: C++ / QML, Stars: 1,204, Status: \u2705 Active.") >= 0
                  && said.indexOf("Name: Dashboard, Language: JS / HTML, Stars: 45, Status: \ud83e\uddea Beta.") >= 0,
                  "a row at a time, each cell after its header's name")
            check(said.indexOf("Here are the projects:") === 0 && said.indexOf("All four build on the Mac") > 0, "the lines around it read as before")
            say("      read: " + JSON.stringify(said))
            speech.stop()
            // ---- a drag in a cell picks its text
            var x = cell(tablesIn(bubbleOf(mixed))[0], 1, 1), p = x.mapToItem(null, 1, x.height / 2), q = x.mapToItem(null, x.implicitWidth - 1, x.height / 2)
            probe.dragInView(a, p.x, p.y, q.x, q.y, 6)
            until(function() { return x.selectedText !== "" }, "a drag in a cell: its text picked")
        },
        function() {
            var m = bubbleOf(mixed), x = cell(tablesIn(m)[0], 1, 1)
            selected = x.selectedText
            check(selected.length >= 5 && "C++ / QML".indexOf(selected) >= 0, "what was dragged over: " + JSON.stringify(selected))
            same(m.selectedText, selected, "the card's text selected, that")
            same(view._cardTarget(m).text, selected, "what its menu and tools act on")
            probe.key(a, Qt.Key_Escape)
            view.selectCard(null)
            // ---- the wheel and a trackpad up and down over it: the feed
            view.feed.contentY = Math.max(0, view.feed.contentY - 200)
            pause(200)
        },
        function() {
            var table = tablesIn(bubbleOf(mixed))[0], p = middleOf(table)
            feedWas = view.feed.contentY
            probe.wheelInView(a, p.x, p.y, -2, 0, false)
            pause(400)
        },
        function() {
            check(view.feed.contentY > feedWas + 10, "the wheel over it moves the feed: " + Math.round(feedWas) + " to " + Math.round(view.feed.contentY))
            same(tablesIn(bubbleOf(mixed))[0].contentX, 0, "not the grid")
            var p = middleOf(tablesIn(bubbleOf(mixed))[0])
            feedWas = view.feed.contentY
            probe.wheelInView(a, p.x, p.y, 60, 0, true, 2)
            pause(600)
        },
        function() {
            check(Math.abs(view.feed.contentY - feedWas) > 10, "a trackpad's scroll over it too: " + Math.round(feedWas) + " to " + Math.round(view.feed.contentY))
            // ---- zoomed over it: Command and the wheel, a pinch
            var table = tablesIn(bubbleOf(mixed))[0], p = middleOf(table)
            textWas = view.textSize
            widthWas = table.fit.width
            probe.wheelInView(a, p.x, p.y, 2, 8, false)
            until(function() { return view.textSize > textWas }, "Command and the wheel over it: zoomed in")
        },
        function() {
            var table = tablesIn(bubbleOf(mixed))[0]
            check(cellsIn(table).every(function(c) { return c.font.pointSize === view.textSize }), "its cells at the new size")
            check(table.fit.width > widthWas + 10, "its columns wider with them: " + Math.round(widthWas) + " to " + Math.round(table.fit.width))
            fitsItsCells(table, ", zoomed")
            textWas = view.textSize
            var p = middleOf(table)
            probe.pinchInView(a, p.x, p.y, [-0.2, -0.2])
            until(function() { return view.textSize < textWas }, "a pinch over it: zoomed out")
        },
        function() {
            view.actualSize()
            // ---- a narrow pane: long cells wrapped, then the grid scrolled
            a.width = 560
            until(function() { return view.width <= 560 && bubbleOf(longTable).room < 520 }, "a narrow pane")
        },
        function() {
            var b = bubbleOf(longTable)
            bringIn(b)
            pause(300)
        },
        function() { picture("narrow-wrapped"); pause(300) },
        function() {
            var b = bubbleOf(longTable), table = tablesIn(b)[0], card = cardIn(b)
            say("      feed " + Math.round(b.width) + ", column " + Math.round(b.room) + ", card " + Math.round(card.width)
                + ", grid " + Math.round(table.width) + " of " + Math.round(table.contentWidth))
            check(cellsIn(table).some(function(c) { return c.lineCount > 1 }), "its long cells wrapped")
            check(!table.fit.scrolls && table.contentWidth <= table.width + 0.5, "not scrolled: wrapping was enough")
            same(cell(table, 1, 0).lineCount, 1, "a short cell whole")
            near(card.width, b.room, "the card the column's width")
            grid(b, table, ", narrow")
            var m = bubbleOf(mixed)
            grid(m, tablesIn(m)[0], ", narrow, the projects")
            check(cellsIn(tablesIn(m)[0]).every(function(c) { return c.lineCount <= 2 }), "the projects' still readable")
            var w = bubbleOf(wideTable)
            bringIn(w)
            pause(300)
        },
        function() { picture("narrow-scrolled"); pause(300) },
        function() {
            var b = bubbleOf(wideTable), table = tablesIn(b)[0], card = cardIn(b)
            say("      feed " + Math.round(b.width) + ", column " + Math.round(b.room) + ", card " + Math.round(card.width)
                + ", grid " + Math.round(table.width) + " of " + Math.round(table.contentWidth))
            check(table.fit.scrolls && table.contentWidth > table.width + 20, "too wide even wrapped: scrolled inside the card")
            near(card.width, b.room, "the card no wider than the column")
            grid(b, table, ", scrolled")
            var bar = table.sideBar
            check(!!bar && bar.visible && bar.size < 1, "a scroll bar under it")
            var p = middleOf(table)
            probe.wheelInView(a, p.x, p.y, -80, 0, true, 2, true)
            until(function() { return table.contentX > 10 }, "a trackpad's swipe to the side over it: it scrolls")
        },
        function() {
            var table = tablesIn(bubbleOf(wideTable))[0], p = middleOf(table)
            check(table.contentX <= table.contentWidth - table.width + 0.5, "within its ends")
            feedWas = view.feed.contentY
            probe.wheelInView(a, p.x, p.y, 2, 0, false)
            pause(400)
        },
        function() {
            check(Math.abs(view.feed.contentY - feedWas) > 10, "the wheel up and down over it still moves the feed")
            check(ai.terminal.aiRunning, "the tool still running")
        }
    ]
    function near(x, y, what) { return check(Math.abs(x - y) <= 0.5, what + (Math.abs(x - y) <= 0.5 ? "" : ": " + x + " / " + y)) }
}
