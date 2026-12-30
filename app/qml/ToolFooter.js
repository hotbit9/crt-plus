// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What an AI tool draws under its prompt on the screen, for the Chat View's
// caption (RepliesView): the agents of its session at work, and how
// much of its context is left. Read from the screen's text as the emulator
// has drawn it, the rows a tool draws there and nothing else: a row of
// another kind is left out, and a screen with none, or with the tool's
// prompt not drawn (a menu of its open), gives nothing.
//
// Claude Code 2.1.353's, as measured on its screen: under the rule below
// its prompt, a line of its mode and tasks ("⏵⏵ auto mode on · 2 background
// tasks · ↓ to manage", or a hint on the right), then the agents of its
// session, each on a row of its own, the session itself first ("⏺ main"),
// each other its mark, its name, what it does, and how long and how many
// tokens on the right ("◯ helper  Writing tests  2h 2m 42s · ↓ 184.2k
// tokens"); and as its context fills, "6% until auto-compact" there. Over the
// rule above its prompt, the line its last turn ended with: its time ("✻
// Cooked for 1m 17s · done 6:41 PM"), or, with agents of its own still at
// work, "✻ Waiting for 1 background agent to finish", which stays in its
// place until the agent's end wakes it to a turn of its own. Claude Code
// 2.1.358's shells are named in both: "⏵⏵ auto mode on · 1 shell · ↓ to
// manage", and "✻ Cogitated for 2m 59s · done 11:33 AM · 1 shell still
// running". Codex 0.172's, from the words in its binary, not measured on its
// screen: "87% context left" under its prompt, and "2 background terminals
// running · /ps to view", in its last rows.
.pragma library

// A rule of box-drawing lines across the screen, as Claude Code draws above
// and below its prompt (rounded at the ends in its older versions).
var RULE = /^\s*[\u256d\u2570\u250c\u2514]?\u2500{20,}[\u256e\u256f\u2510\u2518]?\s*$/
// The one above it with a label in it (ToolPrompt.js), and what is under it.
var LABELED = /^\u2500{2,} \S.*? \u2500{2,}$/
var MARK = /^\u276f(?:\s|$)/
// An agent's row: its mark, its name, then, two spaces or more apart, what
// it does and how long and how many tokens.
var AGENT = /^\s{0,6}[\u23fa\u25ef\u25cf\u25cb\u25c9\u25ce]\s+(\S+)(.*)$/
var TOOK = /(\d+[hms]\b|tokens)/
var COMPACT = /(\d{1,3})% until auto-?compact|Context left until auto-?compact:\s*(\d{1,3})%/i
// Its words kept as they are, "2 background tasks" or "1 shell"; monitors, and
// more than one kind, not measured.
var TASKS = /(?:^|\u00b7)\s*(\d+ (?:background tasks?|shells?|monitors?)\b[^\u00b7]*?)(?:\s{2,}|\s*\u00b7|\s*$)/
var CONTEXT_LEFT = /(\d{1,3})% context left/
var TERMINALS = /(\d+ background terminals?) running/
// Claude Code's line of a turn that ended with work of its own still on, its
// words kept as they are ("1 background agent"): measured with one agent, its
// count and wording for more, or for other work, not.
var WAITING = /^\s*\u273b\s+Waiting for (.+?) to finish\s*$/
// And of one that ended with shells of its own still running.
var RUNNING = /^\s*\u273b\s.*\u00b7\s+(\d.*?) still running\s*$/
var END_LINE = /^\s*\u273b\s/

/// What the tool `tool` (AiCatalog's name) draws under its prompt in
/// `text`, the screen's last rows: { agents: [{ name, doing, took }],
/// tasks, left, leftWords, waiting, running } — `tasks` what it runs in the
/// background ("2 background tasks", "1 shell"), "" for none said, `left` the
/// percent of its context left, -1 for none said, `leftWords` what that is
/// ("until auto-compact", "context left"), `waiting` what Claude Code's last
/// turn ended waiting for ("1 background agent") and `running` what it left
/// running ("1 shell"), "" for none — or null for none of it there.
function read(tool, text) {
    var lines = String(text).split("\n")
    while (lines.length > 0 && lines[lines.length - 1].trim() === "") lines.pop()
    var out = { agents: [], tasks: "", left: -1, leftWords: "", waiting: "", running: "" }
    var i, m
    if (tool === "Claude Code") {
        var rule = -1
        for (i = lines.length - 1; i >= Math.max(0, lines.length - 40); i--) {
            if (RULE.test(lines[i])) { rule = i; break }
        }
        if (rule < 0) return null
        // The last row drawn over the rule above the prompt, past what is
        // typed in the box: the last turn's end line, an earlier one's being
        // higher up, under the lines of the turns after it.
        var top = rule - 1
        while (top >= 0 && !RULE.test(lines[top]) && !(LABELED.test(lines[top]) && MARK.test(lines[top + 1]))) top--
        var end = top - 1
        while (end >= 0 && lines[end].trim() === "") end--
        var last = end >= 0 ? lines[end] : ""
        // Wrapped over two rows in a narrow pane.
        if (end > 0 && !END_LINE.test(last) && END_LINE.test(lines[end - 1])) last = lines[end - 1].trim() + " " + last.trim()
        if ((m = WAITING.exec(last)) !== null) out.waiting = m[1]
        else if ((m = RUNNING.exec(last)) !== null) out.running = m[1]
        for (i = rule + 1; i < lines.length; i++) {
            var line = lines[i]
            if ((m = COMPACT.exec(line)) !== null) {
                out.left = Math.min(100, parseInt(m[1] || m[2], 10))
                out.leftWords = "until auto-compact"
            }
            if ((m = TASKS.exec(line)) !== null) out.tasks = m[1]
            if ((m = AGENT.exec(line)) !== null) {
                var parts = m[2].trim() === "" ? [] : m[2].trim().split(/\s{2,}/)
                var took = parts.length > 0 && TOOK.test(parts[parts.length - 1]) ? parts.pop() : ""
                // The session itself, not an agent of it.
                if (m[1] === "main" && parts.length === 0) continue
                out.agents.push({ name: m[1], doing: parts.join(" "), took: took })
            }
        }
    } else if (tool === "Codex") {
        for (i = lines.length - 1; i >= Math.max(0, lines.length - 12); i--) {
            if (out.left < 0 && (m = CONTEXT_LEFT.exec(lines[i])) !== null) {
                out.left = Math.min(100, parseInt(m[1], 10))
                out.leftWords = "context left"
            }
            if (out.tasks === "" && (m = TERMINALS.exec(lines[i])) !== null) out.tasks = m[1]
        }
    } else {
        return null
    }
    return out.agents.length > 0 || out.tasks !== "" || out.left >= 0 || out.waiting !== "" || out.running !== "" ? out : null
}

/// Whether what read() gave has agents of the tool's at work, or tasks that
/// may be agents: not for shells alone, which leave its title at rest
/// (AiCatalog's turnsForAgents).
function agentsWork(footer) {
    return !!footer && (footer.agents.length > 0 || footer.tasks.indexOf("background task") >= 0)
}

/// What Claude Code's last turn ended with, in the words of the line in Now's
/// place: "Waiting for 1 background agent", "1 shell still running"; "" for
/// none, or once the tool's footer says that nothing runs any more.
function restWords(footer) {
    if (!footer || (footer.agents.length === 0 && footer.tasks === "")) return ""
    return footer.waiting !== "" ? qsTr("Waiting for %1").arg(footer.waiting)
         : footer.running !== "" ? qsTr("%1 still running").arg(footer.running) : ""
}

/// How many shells of its own Claude Code's last turn left running, and nothing
/// but shells; 0 for none.
function shellsLeft(footer) {
    var m = footer ? /^(\d+) shells?$/.exec(footer.running) : null
    return m ? parseInt(m[1], 10) : 0
}

/// The caption of what read() gave, its two parts, either "": `work`, the
/// agents at work ("2 agents working · helper: Writing …", "helper: Writing …")
/// or, with none, what runs in the background ("2 background tasks", "1
/// shell"); and `left`, the context left ("6% until auto-compact").
function caption(footer) {
    if (!footer) return { work: "", left: "" }
    var work = ""
    var agents = footer.agents
    if (agents.length > 0) {
        var first = agents[0].name + (agents[0].doing !== "" ? ": " + agents[0].doing : "")
        work = agents.length > 1 ? agents.length + " agents working \u00b7 " + first : first
    } else {
        work = footer.tasks
    }
    return { work: work, left: footer.left >= 0 ? footer.left + "% " + footer.leftWords : "" }
}
