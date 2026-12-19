.pragma library
// The AI command-line programs CRT Plus answers for, in the order Settings lists
// them. One table for the whole app: an auto-answer row's id starts with the
// AI's prefix ("codex.tool", "claude.user.1700000000"), the daemon names the
// same AI by its process, and MSG_TAB_RULES carries it in the flags byte's
// bits 4-6 (TAB_AI_* in shared/local_protocol.h). A row whose id has no known prefix
// belongs to no AI in particular and fits every tab.
//
// `working` and `resting`: the mark the AI starts its terminal title with while
// it works (Claude Code's turning ◐ ◑, Codex's braille spinner, Gemini CLI's ✦),
// and while it does not (Claude Code's ✳, Codex's "[ ! ]" and "[ . ]", Gemini
// CLI's ◇ and ✋). Antigravity CLI sets no title.
//
// `restsToAsk`: while it waits for an answer, its title's mark never says that
// it works. Codex's can, over a question held back while the person types, and
// so can Gemini CLI's, over one about its quota.
var AIS = [
    { prefix: "claude",      process: "claude",  wire: 1, name: "Claude Code", restsToAsk: true,
      working: /^[\u25d0\u25d1]\s*/, resting: /^\u2733\s*/ },
    { prefix: "codex",       process: "codex",   wire: 2, name: "Codex",
      working: /^[\u2801-\u28ff]\s*/, resting: /^\[ [!.] \]\s*/ },
    { prefix: "gemini",      process: "gemini",  wire: 3, name: "Gemini CLI",
      working: /^\u2726\s*/, resting: /^[\u25c7\u270b]\s*/ },
    { prefix: "copilot",     process: "copilot", wire: 4, name: "Copilot CLI" },
    { prefix: "antigravity", process: "agy",     wire: 5, name: "Antigravity CLI" }
];

// The AI whose prefix starts `id`, or null.
function aiOf(id) {
    if (typeof id !== "string") return null;
    var dot = id.indexOf(".");
    if (dot <= 0) return null;
    var prefix = id.substring(0, dot);
    for (var i = 0; i < AIS.length; i++)
        if (AIS[i].prefix === prefix) return AIS[i];
    return null;
}

// The AI whose foreground process is named `process` ("agy" for Antigravity), or null.
function aiOfProcess(process) {
    for (var i = 0; i < AIS.length; i++)
        if (AIS[i].process === process) return AIS[i];
    return null;
}

// The mark `title` starts with, as { ai, turn, mark }: the AI tool whose mark it
// is, whether it says that the tool works (turn 1) or not (-1), and the mark
// itself, with the spaces after it. Null with no mark.
function markOfTitle(title) {
    for (var i = 0; i < AIS.length; i++) {
        var ai = AIS[i];
        if (ai.working && ai.working.test(title)) return { ai: ai, turn: 1, mark: ai.working };
        if (ai.resting && ai.resting.test(title)) return { ai: ai, turn: -1, mark: ai.resting };
    }
    return null;
}

// What the mark of `title` says: 1 the tool works, -1 it does not, 0 there is
// no mark.
function turnOfTitle(title) {
    var mark = markOfTitle(title);
    return mark ? mark.turn : 0;
}

// The name of the AI tool whose mark `title` starts with, "" with none: for a
// tool down a remote login, where the process in front is the login.
function toolOfTitle(title) {
    var mark = markOfTitle(title);
    return mark ? mark.ai.name : "";
}

// What `title` says after its mark, which is what the tool works on; "" with no
// mark, as the title may then be the shell's, and when it is a tool's name.
function taskOfTitle(title) {
    var mark = markOfTitle(title);
    if (!mark) return "";
    var task = title.replace(mark.mark, "").trim();
    for (var i = 0; i < AIS.length; i++)
        if (AIS[i].name === task) return "";
    return task;
}

// Whether the AI tool of this name waits for no answer while its title says that
// it works (AIS's restsToAsk).
function restsToAsk(name) {
    return AIS.some(function(ai) { return ai.name === name && ai.restsToAsk === true; });
}

// What MSG_TAB_RULES and MSG_TAB_RULE_LIST carry for a row: TAB_AI_ANY (0) or the AI's value.
function wireOf(id) {
    var ai = aiOf(id);
    return ai ? ai.wire : 0;
}

// A new row's id on an AI's page: "<prefix>.user.<ms>".
function newRowId(prefix) {
    return prefix + ".user." + Date.now();
}
