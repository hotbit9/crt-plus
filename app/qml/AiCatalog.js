.pragma library
// The AI command-line programs CRT Plus answers for, in the order Settings lists
// them. One table for the whole app: an auto-answer row's id starts with the
// AI's prefix ("codex.tool", "claude.user.1700000000"), the daemon names the
// same AI by its process, and MSG_TAB_RULES carries it in the flags byte's
// bits 4-6 (TAB_AI_* in shared/local_protocol.h). A row whose id has no known prefix
// belongs to no AI in particular and fits every tab.
var AIS = [
    { prefix: "claude",      process: "claude",  wire: 1, name: "Claude Code" },
    { prefix: "codex",       process: "codex",   wire: 2, name: "Codex" },
    { prefix: "gemini",      process: "gemini",  wire: 3, name: "Gemini CLI" },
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

// What MSG_TAB_RULES and MSG_TAB_RULE_LIST carry for a row: TAB_AI_ANY (0) or the AI's value.
function wireOf(id) {
    var ai = aiOf(id);
    return ai ? ai.wire : 0;
}

// A new row's id on an AI's page: "<prefix>.user.<ms>".
function newRowId(prefix) {
    return prefix + ".user." + Date.now();
}
