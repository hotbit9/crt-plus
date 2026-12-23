// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The slash commands an AI tool has of its own, for the Chat View's
// list as "/" is typed into its prompt box (RepliesView): each { name, hint,
// about, opens }, `name` without its "/", `hint` what may follow it, `about`
// what it does, in a few words of ours, `opens` whether, given with nothing
// after it, it opens a menu or a dialog of the tool's in the terminal, which
// the view gives way to until it closes. Those the person or a plugin added
// come from AiSessionLookup.listCommands.
//
// Claude Code's: the commands reference of Claude Code 2.1.353
// (code.claude.com/docs/en/commands), the ones a person gives most, not those
// it has removed or keeps for some accounts; a dialog's own "… dialog
// dismissed", which it writes as one closes, measured in its binary. Codex's:
// its SlashCommand list at rust-v0.172.0 (codex-rs/tui/src/slash_command.rs),
// the ones its popup shows. Copilot CLI's: GitHub's CLI command reference, as
// far as it was read, and commands its 1.0.83 bundle names; not all it has.
// Antigravity CLI's are not known: none.
.pragma library

var CLAUDE = [
    { name: "add-dir", hint: "<path>", about: "Add a working directory" },
    { name: "advisor", hint: "[model|off]", about: "Turn the advisor model on or off", opens: true },
    { name: "agents", hint: "", about: "Manage subagents" },
    { name: "autocompact", hint: "[auto|<tokens>]", about: "Set when the context compacts itself", opens: true },
    { name: "branch", hint: "[name]", about: "Branch the conversation from here" },
    { name: "btw", hint: "<question>", about: "Ask a side question" },
    { name: "cd", hint: "<path>", about: "Move the session to another folder" },
    { name: "changelog", hint: "", about: "Browse the release notes", opens: true },
    { name: "clear", hint: "[name]", about: "Start a new conversation" },
    { name: "code-review", hint: "[level] [pr|branch|path]", about: "Review the changes for bugs" },
    { name: "color", hint: "[color]", about: "Set the prompt bar's color" },
    { name: "compact", hint: "[instructions]", about: "Summarize the conversation to free context" },
    { name: "config", hint: "", about: "Open the settings", opens: true },
    { name: "context", hint: "", about: "Show how the context is used" },
    { name: "copy", hint: "[N]", about: "Copy the last answer" },
    { name: "cost", hint: "", about: "Show usage and cost", opens: true },
    { name: "diff", hint: "", about: "Review the changes in the working tree", opens: true },
    { name: "doctor", hint: "", about: "Check the setup" },
    { name: "effort", hint: "[level]", about: "Set the effort level", opens: true },
    { name: "exit", hint: "", about: "Quit" },
    { name: "export", hint: "[filename]", about: "Export the conversation as text", opens: true },
    { name: "fast", hint: "[on|off]", about: "Turn fast mode on or off" },
    { name: "goal", hint: "[condition|clear]", about: "Keep working until a condition is met" },
    { name: "help", hint: "", about: "Show help and the commands", opens: true },
    { name: "hooks", hint: "", about: "View the hooks", opens: true },
    { name: "ide", hint: "", about: "Manage IDE integrations", opens: true },
    { name: "init", hint: "", about: "Write a CLAUDE.md for the project" },
    { name: "login", hint: "", about: "Sign in", opens: true },
    { name: "logout", hint: "", about: "Sign out" },
    { name: "loop", hint: "[interval] [prompt]", about: "Run a prompt again and again" },
    { name: "mcp", hint: "", about: "Manage MCP servers", opens: true },
    { name: "memory", hint: "", about: "Edit the memory files", opens: true },
    { name: "model", hint: "[model]", about: "Switch the model", opens: true },
    { name: "output-style", hint: "[style]", about: "Switch the output style", opens: true },
    { name: "permissions", hint: "", about: "Manage tool permissions", opens: true },
    { name: "plan", hint: "[description]", about: "Plan before working" },
    { name: "plugin", hint: "", about: "Manage plugins", opens: true },
    { name: "recap", hint: "", about: "Sum the session up in a line" },
    { name: "rename", hint: "[name]", about: "Rename the session" },
    { name: "resume", hint: "[session]", about: "Resume a conversation", opens: true },
    { name: "rewind", hint: "", about: "Go back to an earlier point", opens: true },
    { name: "security-review", hint: "", about: "Review the branch for security issues" },
    { name: "simplify", hint: "[target]", about: "Review the changes for simpler code" },
    { name: "skills", hint: "", about: "List the skills", opens: true },
    { name: "stats", hint: "", about: "Show usage statistics", opens: true },
    { name: "status", hint: "", about: "Show version, model and account", opens: true },
    { name: "statusline", hint: "[description]", about: "Set up the status line" },
    { name: "tasks", hint: "", about: "Manage background work", opens: true },
    { name: "terminal-setup", hint: "", about: "Set up Shift+Return for new lines" },
    { name: "theme", hint: "", about: "Change the color theme", opens: true },
    { name: "usage", hint: "", about: "Show usage and limits", opens: true }
];

var CODEX = [
    { name: "model", hint: "[model]", about: "Choose the model and reasoning effort", opens: true },
    { name: "permissions", hint: "", about: "Choose what Codex may do", opens: true },
    { name: "skills", hint: "", about: "Use skills", opens: true },
    { name: "review", hint: "[instructions]", about: "Review the changes for issues", opens: true },
    { name: "rename", hint: "[name]", about: "Rename the thread", opens: true },
    { name: "new", hint: "", about: "Start a new chat" },
    { name: "resume", hint: "[session]", about: "Resume a saved chat", opens: true },
    { name: "fork", hint: "", about: "Fork the chat" },
    { name: "init", hint: "", about: "Write an AGENTS.md for the project" },
    { name: "compact", hint: "", about: "Summarize the conversation to free context" },
    { name: "plan", hint: "[description]", about: "Switch to Plan mode" },
    { name: "goal", hint: "[goal]", about: "Set or view the goal" },
    { name: "side", hint: "[question]", about: "Start a side conversation" },
    { name: "copy", hint: "", about: "Copy the last answer" },
    { name: "export", hint: "", about: "Export the conversation as Markdown" },
    { name: "diff", hint: "", about: "Show the git diff" },
    { name: "mention", hint: "", about: "Mention a file", opens: true },
    { name: "status", hint: "", about: "Show the session's settings and tokens" },
    { name: "mcp", hint: "", about: "List MCP tools" },
    { name: "apps", hint: "", about: "Manage apps", opens: true },
    { name: "plugins", hint: "", about: "Browse plugins", opens: true },
    { name: "memories", hint: "", about: "Set up memory", opens: true },
    { name: "hooks", hint: "", about: "Manage hooks", opens: true },
    { name: "theme", hint: "", about: "Choose a highlighting theme", opens: true },
    { name: "statusline", hint: "", about: "Set up the status line", opens: true },
    { name: "title", hint: "", about: "Set up the terminal title", opens: true },
    { name: "usage", hint: "", about: "View account usage" },
    { name: "cd", hint: "<path>", about: "Change the working directory" },
    { name: "pwd", hint: "", about: "Show the working directory" },
    { name: "ps", hint: "", about: "List background terminals" },
    { name: "stop", hint: "", about: "Stop all background terminals" },
    { name: "feedback", hint: "", about: "Send logs to the maintainers", opens: true },
    { name: "logout", hint: "", about: "Log out" },
    { name: "clear", hint: "", about: "Clear the terminal and start a new chat" },
    { name: "quit", hint: "", about: "Quit" }
];

var COPILOT = [
    { name: "add-dir", hint: "<path>", about: "Give access to a directory" },
    { name: "agent", hint: "", about: "Pick a custom agent", opens: true },
    { name: "allow-all", hint: "[on|off|show]", about: "Allow all tools, paths and URLs" },
    { name: "ask", hint: "<question>", about: "Ask a side question" },
    { name: "autopilot", hint: "[objective]", about: "Start or refocus autopilot" },
    { name: "changelog", hint: "", about: "Show the changelog" },
    { name: "clear", hint: "[prompt]", about: "Start a new conversation" },
    { name: "compact", hint: "", about: "Summarize the conversation to free context" },
    { name: "init", hint: "", about: "Write Copilot instructions for the repository" },
    { name: "model", hint: "[model]", about: "Switch the model", opens: true }
];

/// Whether `tool`'s transcript has the slash commands it ran and what each
/// wrote back (AiSessionLookup's "commands"): Claude Code's.
function recorded(tool) { return tool === "Claude Code" }

/// `tool`'s own commands (AiCatalog's name), the order as they come.
function builtIn(tool) {
    if (tool === "Claude Code") return CLAUDE
    if (tool === "Codex") return CODEX
    if (tool === "Copilot CLI") return COPILOT
    return []
}

/// `added` after `own`, but for one named as one of `own`'s, which the
/// list shows once.
function joined(own, added) {
    var list = own.slice()
    for (var i = 0; i < added.length; i++)
        if (!named(own, added[i].name)) list.push(added[i])
    return list
}

/// The commands of `list` for what is typed after "/": the one of that
/// name first, then those whose name starts with it, then those with it
/// elsewhere in their name, each group in the list's order; the first `most`.
function matching(list, typed, most) {
    var word = String(typed).toLowerCase()
    var same = [], first = [], later = []
    for (var i = 0; i < list.length; i++) {
        var name = list[i].name.toLowerCase()
        var at = name.indexOf(word)
        if (name === word) same.push(list[i])
        else if (at === 0) first.push(list[i])
        else if (at > 0) later.push(list[i])
    }
    return same.concat(first, later).slice(0, most)
}

/// The command of `list` named `name`, or null.
function named(list, name) {
    for (var i = 0; i < list.length; i++)
        if (list[i].name === name) return list[i]
    return null
}

/// A line typed into the box as the tool takes it: its command's name,
/// without the "/", and what follows it, when it starts with "/" and a
/// letter; null for any other, also one that starts with a space, which goes
/// to the tool as a prompt.
function parse(line) {
    var m = /^\/([A-Za-z0-9][\w:.\-]*)(?:\s+([\s\S]*))?$/.exec(String(line))
    return m ? { name: m[1], args: (m[2] || "").trim() } : null
}
