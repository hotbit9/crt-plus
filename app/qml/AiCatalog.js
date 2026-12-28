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
//
// `turnsForAgents`: its title's mark says that it works after its turn ended
// too, for as long as an agent of its own runs in the background (Claude Code
// 2.1.353, measured; a background Bash task alone leaves it at rest).
//
// `replies`: its transcript tells its prompts, its words on its way and its
// answers apart (AiSessionLookup.readTurn), so that a pane can show them alone
// (Pane > Chat View). Gemini CLI's says nothing of a terminal's session.
//
// `pictureMark`: what it shows where a picture's path, pasted alone and
// escaped as a terminal types a dropped file's, was: it took that picture
// (Claude Code's and Codex's "[Image #1]", Copilot CLI's "[image: <file>]").
// The Chat View sends a picture so (TerminalContainer.sendPromptParts).
// Antigravity CLI's is not known: a picture goes to it as its path.
//
// `sendNow`: the keys that have it take what waits in its queue right away,
// for a tool whose transcript says what waits there (AiSessionLookup's
// "queued"): Claude Code's ⌃X ⌃S (chat:sendNow), which any terminal hands
// over as it is, unlike ⌃Return. Codex takes a prompt sent with Return while
// it works into the turn it works on (its own queue key queues one instead,
// which the Chat View does not press).
// `editQueue`: the key that, its prompt empty, takes all that waits in its
// queue back into that prompt to edit: Claude Code's ↑.
// `interrupt`: the key that stops the turn it works on, keeping what it did
// and what waits in its queue: Claude Code's Escape, which twice in a row at
// its prompt opens its rewind menu instead; Codex's Escape (its
// chat.interrupt_turn), which twice at its prompt edits the last prompt;
// Copilot CLI's Escape, taken twice (interruptTwice), the first only saying
// that a second stops it, and which twice at its prompt, its input empty,
// opens its rewind picker.
// `service`: who runs the service it asks for its answers, as the Dashboard
// names it.
var AIS = [
    { prefix: "claude",      process: "claude", name: "Claude Code", service: "Claude", restsToAsk: true, turnsForAgents: true, replies: true,
      working: /^[\u25d0\u25d1]\s*/, resting: /^\u2733\s*/, pictureMark: /\[Image #(\d+)\]/,
      sendNow: "\u0018\u0013", editQueue: "\u001b[A", interrupt: "\u001b" },
    { prefix: "codex",       process: "codex", name: "Codex", service: "OpenAI", replies: true,
      working: /^[\u2801-\u28ff]\s*/, resting: /^\[ [!.] \]\s*/, pictureMark: /\[Image #(\d+)\]/,
      interrupt: "\u001b" },
    { prefix: "gemini",      process: "gemini", name: "Gemini CLI", service: "Google",
      working: /^\u2726\s*/, resting: /^[\u25c7\u270b]\s*/ },
    { prefix: "copilot",     process: "copilot", name: "Copilot CLI", service: "GitHub", replies: true,
      pictureMark: /\[image: [^\]\n]*\]/, interrupt: "\u001b", interruptTwice: true },
    { prefix: "antigravity", process: "agy", name: "Antigravity CLI", service: "Google", replies: true }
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

// Whether the title's mark of the AI tool of this name turns for its agents in
// the background alone (AIS's turnsForAgents).
function turnsForAgents(name) {
    return AIS.some(function(ai) { return ai.name === name && ai.turnsForAgents === true; });
}

// Whether the replies of the AI tool of this name can be shown apart from the
// rest of its output (AIS's replies).
function showsReplies(name) {
    return AIS.some(function(ai) { return ai.name === name && ai.replies === true; });
}

// The mark the AI tool of this name shows for a picture it took (AIS's
// pictureMark); null for a tool that takes none, or none known.
function pictureMark(name) {
    for (var i = 0; i < AIS.length; i++)
        if (AIS[i].name === name) return AIS[i].pictureMark || null;
    return null;
}

// The keys that have the AI tool of this name take its queue right away
// (AIS's sendNow), those that take it back to edit (editQueue), and those that
// stop its turn (interrupt); "" for none.
function sendNowKeys(name) {
    for (var i = 0; i < AIS.length; i++)
        if (AIS[i].name === name) return AIS[i].sendNow || "";
    return "";
}
function editQueueKeys(name) {
    for (var i = 0; i < AIS.length; i++)
        if (AIS[i].name === name) return AIS[i].editQueue || "";
    return "";
}
function interruptKeys(name) {
    for (var i = 0; i < AIS.length; i++)
        if (AIS[i].name === name) return AIS[i].interrupt || "";
    return "";
}
// Whether the AI tool of this name takes those twice to stop its turn (AIS's
// interruptTwice).
function interruptsTwice(name) {
    for (var i = 0; i < AIS.length; i++)
        if (AIS[i].name === name) return AIS[i].interruptTwice === true;
    return false;
}

// The program AiSessionLookup names the AI tool of this name by ("claude",
// "agy"), as a session it finds gives it; "" for none.
function processOf(name) {
    for (var i = 0; i < AIS.length; i++)
        if (AIS[i].name === name) return AIS[i].process;
    return "";
}

// Whose service the AI tool of this name asks for its answers (AIS's
// service); "" for none.
function serviceOf(name) {
    for (var i = 0; i < AIS.length; i++)
        if (AIS[i].name === name) return AIS[i].service;
    return "";
}

// What an AI tool running in a pane does, as the Dashboard's card says it:
// "waiting" while its pane needs the person (SplitPane.agentNeedsPerson);
// "working" or "done" as its title and hooks tell (aiState); "working" too
// for one whose title has no mark while its screen changed in the last 3 s,
// as it tells nothing of its work but what it draws; else "quiet".
function stateInPane(needsPerson, aiState, title, sinceOutputMs) {
    if (needsPerson) return "waiting";
    if (aiState === "working" || aiState === "done") return aiState;
    return turnOfTitle(title) === 0 && sinceOutputMs < 3000 ? "working" : "quiet";
}

// A new row's id on an AI's page: "<prefix>.user.<ms>".
function newRowId(prefix) {
    return prefix + ".user." + Date.now();
}
