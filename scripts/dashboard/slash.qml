// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Slash commands in a pane's Chat View, its AI tool a stand-in for
// Claude Code (ai-standin.zsh, which runs one as Claude Code does): "/" typed
// at the start of the box lists the tool's own commands and those the person
// added (~/.claude/commands, a folder's ":"; ~/.claude/skills, not one the
// person may not give), the project's (.claude in the tool's folder) and a
// plugin's turned on (named after it), each with what it does and where it
// comes from; what follows the "/" narrows it, the one of that name first,
// then names that start with it. ↓ marks the next, Return sends the one
// marked, which shows as a dim card of the command and what the tool wrote
// back (its color codes gone), also one the tool writes as records of its
// own (/agents, /context); Return on one that must have something after
// it puts it in the box instead, as Tab does any; a click sends one; Escape
// closes the list and reaches no tool. A command that opens a menu of the
// tool's (/model) gives way to the terminal, where Escape closes the menu,
// and the view comes back by itself; not once the person has shown it again
// themselves, nor for the menu closed after. Back too as the tool's session
// changes. A line that starts with a space shows no list and goes to the tool
// as a prompt. The keys are pressed as the Mac hands them over. With no
// daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "99999999-aaaa-4bbb-8ccc-dddddddddddd"
    property var ai: null
    property var view: null
    property string inputWas: ""
    property real interruptedWas: 0

    function named(v, name) { return all(v, function(i) { return i.objectName === name }, true)[0] || null }
    /// What the view draws, top to bottom: "you: <prompt>", "ai: <answer>",
    /// "command: <line> → <what it wrote back>", "now", "empty".
    function drawn() {
        var kinds = { repliesYou: "you", repliesAnswer: "ai", repliesCommand: "command", repliesNow: "now", repliesEmpty: "empty" }
        var items = all(view, function(i) { return kinds[i.objectName] !== undefined && i.visible }, false)
        items.sort(function(x, y) { return x.mapToItem(view, 0, 0).y - y.mapToItem(view, 0, 0).y })
        return items.map(function(i) {
            var kind = kinds[i.objectName]
            if (kind === "now" || kind === "empty") return kind
            if (kind === "command") return kind + ": " + i.line + (i.output !== "" ? " → " + i.output : "")
            return kind + ": " + i.text
        })
    }
    function last(n) { return drawn().slice(-n).join(" | ") }
    function list() { return named(view, "repliesSlash") }
    function listShown() { var l = list(); return !!l && l.visible }
    /// The list's rows as drawn: "/<name> <hint> · <about> · <tag>".
    function rows() {
        var r = all(list(), function(i) { return i.objectName === "repliesSlashRow" }, false)
        r.sort(function(x, y) { return x.index - y.index })
        return r.map(function(i) {
            return "/" + i.name + (i.modelData.hint ? " " + i.modelData.hint : "") + " · " + (i.modelData.about || "") + " · " + i.tag
        })
    }
    function names() { return view.slashMatches.map(function(c) { return c.name }).join(" ") }
    function rowNamed(name) {
        return all(list(), function(i) { return i.objectName === "repliesSlashRow" && i.name === name }, true)[0] || null
    }
    function typed(text) {
        view.promptBox.text = text
        view.promptBox.cursorPosition = text.length
    }
    function standinRead() { return probe.run("cat ~/.claude/standin-" + aiId + ".input") }
    function transcript() { return probe.run("cat ~/.claude/projects/-standin/" + aiId + ".jsonl") }
    function press(characters, bare, code, held) { probe.press(a, characters, bare, code, held) }
    function pressSlash() { press("/", "/", 44, 0) }
    function pressDown() { press("\uf701", "\uf701", 125, 0) }
    function pressTab() { press("\t", "\t", 48, 0) }
    function pressReturn() { press("\r", "\r", 36, 0) }
    function pressEscape() { press("\u001b", "\u001b", 53, 0) }
    function clickItem(win, item) {
        var p = item.mapToItem(null, item.width / 2, item.height / 2)
        probe.mouse(win, 1, p.x, p.y)
        probe.mouse(win, 0, p.x, p.y)
        probe.mouse(win, 2, p.x, p.y)
    }
    function screen() { return ai.terminal.recentText(40) }

    steps: [
        function() {
            // The person's commands and skills, a project's, and a plugin's.
            probe.run("mkdir -p ~/.claude/commands/tools ~/.claude/skills/tidy ~/.claude/skills/hidden ~/proj/.claude/commands"
                      + " ~/kit/commands ~/kit/.claude-plugin ~/.claude/plugins"
                      + " && printf -- '---\\ndescription: Say hello to someone\\nargument-hint: <name>\\n---\\nHello\\n' > ~/.claude/commands/greet.md"
                      + " && printf '# Lint the files\\n' > ~/.claude/commands/tools/lint.md"
                      + " && printf 'Show a stat\\n' > ~/.claude/commands/stat.md"
                      + " && printf -- '---\\nname: tidy\\ndescription: \"Tidy things up\"\\n---\\n' > ~/.claude/skills/tidy/SKILL.md"
                      + " && printf -- '---\\nname: hidden\\nuser-invocable: false\\n---\\n' > ~/.claude/skills/hidden/SKILL.md"
                      + " && printf -- '---\\ndescription: >\\n  Ship it\\n  to the world\\n---\\n' > ~/proj/.claude/commands/deploy.md"
                      + " && printf '{\"name\":\"kit\"}' > ~/kit/.claude-plugin/plugin.json"
                      + " && printf 'Check the kit\\n' > ~/kit/commands/check.md"
                      + " && printf '{\"version\":2,\"plugins\":{\"kit@market\":[{\"installPath\":\"%s/kit\",\"scope\":\"user\"}]}}' \"$HOME\" > ~/.claude/plugins/installed_plugins.json"
                      + " && printf '{\"enabledPlugins\":{\"kit@market\":true}}' > ~/.claude/settings.json")
            a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell")
        },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "cd ~/proj && ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 300 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId
                                      && /\/proj$/.test(ai.terminal.aiSession.folder || "") }, "an AI tool in its project, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view.promptBox.activeFocus }, "its Chat View, the box with the keyboard")
        },
        function() {
            // ---- "/" lists them
            pressSlash()
            until(function() { return listShown() && view._addedCommands.length > 0 }, "the list, with the commands added")
        },
        function() {
            same(view.promptBox.text, "/", "the \"/\" in the box")
            var listed = " " + names() + " "
            check(listed.indexOf(" add-dir ") === 0 && listed.indexOf(" model ") > 0 && listed.indexOf(" compact ") > 0, "the tool's own first: " + names())
            check(listed.indexOf(" greet ") > 0 && listed.indexOf(" tools:lint ") > 0 && listed.indexOf(" tidy ") > 0, "the person's commands and skills")
            check(listed.indexOf(" deploy ") > 0, "the project's")
            check(listed.indexOf(" kit:check ") > 0, "the plugin's, named after it")
            check(listed.indexOf(" hidden ") < 0, "not a skill the person may not give")
            same(view.slashAt, 0, "the first marked")
            check(rows().length > 0 && rows().length <= view.slashMatches.length, "rows drawn: " + rows().length)
            // ---- narrowed as more is typed
            typed("/gre")
        },
        function() {
            same(rows().join(" | "), "/greet <name> · Say hello to someone · personal", "one of the person's, its hint and what it does")
            typed("/tools")
        },
        function() {
            same(rows().join(" | "), "/tools:lint · Lint the files · personal", "in a folder: its name with \":\", what it does its first line")
            typed("/de")
        },
        function() {
            same(rows().join(" | "), "/deploy · Ship it to the world · project | /code-review [level] [pr|branch|path] · Review the changes for bugs ·  | "
                 + "/ide · Manage IDE integrations · opens in terminal | /model [model] · Switch the model · opens in terminal",
                 "a name that starts with it first, then those with it inside")
            typed("/kit")
        },
        function() {
            same(rows().join(" | "), "/kit:check · Check the kit · kit", "the plugin's, from it")
            typed("/stat")
        },
        function() {
            same(names(), "stat stats status statusline", "the one of that name first")
            typed("/mod")
        },
        function() {
            same(rows().join(" | "), "/model [model] · Switch the model · opens in terminal", "one that opens a menu, marked so")
            // ---- Escape closes the list, and reaches no tool
            inputWas = standinRead()
            interruptedWas = view._interruptedAt
            pressEscape()
            pause(300)
        },
        function() {
            check(!listShown(), "Escape: the list closed")
            same(view.promptBox.text, "/mod", "the text kept")
            same(standinRead(), inputWas, "nothing reached the tool")
            same(view._interruptedAt, interruptedWas, "no turn stopped")
            typed("/co")
        },
        function() {
            check(listShown(), "shown again as the text changes")
            same(names().split(" ").slice(0, 3).join(" "), "code-review color compact", "those that start with it, in order")
            // ---- ↓ and Return: run
            pressDown()
            pressDown()
            same(view.slashAt, 2, "↓ twice: the third marked")
            pressReturn()
            until(function() { return last(1) === "command: /compact → Compacted (ctrl+o to see full summary)" },
                  "sent, and shown as a dim card with what the tool wrote back")
        },
        function() {
            same(view.promptBox.text, "", "the box emptied")
            check(!listShown(), "the list gone")
            check(standinRead().indexOf("/compact") >= 0, "the command typed to the tool")
            check(transcript().indexOf("<command-name>/compact</command-name>") >= 0, "the tool ran it")
            same(view.sentPrompts.count, 0, "not on its way once read")
            var card = named(view, "repliesCommand")
            check(!!card && card.color === view._chipColor, "drawn dim, as a chip")
            check(drawn().indexOf("you: /compact") < 0, "not as a prompt")
            // ---- Return on one that must have more: into the box only
            inputWas = standinRead()
            typed("/gr")
        },
        function() {
            check(listShown(), "the list for /gr")
            pressReturn()
            same(view.promptBox.text, "/greet ", "Return: put in the box, for what must follow it")
            pause(300)
        },
        function() {
            same(standinRead(), inputWas, "nothing sent")
            check(!listShown(), "the list gone as a space follows")
            typed("/greet Ann")
            pressReturn()
            until(function() { return last(1) === "command: /greet Ann → Ran /greet" }, "sent with what follows it")
        },
        function() {
            // Its args: what follows the name, past all the spaces after it.
            typed("/greet   Bo")
            pressReturn()
            until(function() { return transcript().indexOf("<command-args>Bo</command-args>") >= 0 }, "what follows it past three spaces")
        },
        function() {
            // ---- Tab puts one in
            typed("/ti")
        },
        function() {
            check(listShown() && view.slashMatches[0].name === "tidy", "tidy first for /ti: " + names())
            pressTab()
            same(view.promptBox.text, "/tidy", "Tab: put in the box, nothing after one that takes nothing")
            check(listShown(), "still listed")
            view.promptBox.text = ""
            typed("/ti")
        },
        function() {
            // ---- a click sends one
            check(!!rowNamed("tidy"), "its row")
            clickItem(a, rowNamed("tidy"))
            until(function() { return last(1) === "command: /tidy → Ran /tidy" }, "a click: sent")
        },
        function() {
            // ---- what a command wrote back as a record of the tool's own
            typed("/agents")
        },
        function() {
            pressReturn()
            until(function() { return last(1) === "command: /agents → Ran /agents" }, "/agents: what it wrote back, a record of the tool's own")
        },
        function() {
            check(/"type":"system","subtype":"local_command","content":"<local-command-stdout>Ran \/agents/.test(transcript()), "written so")
            typed("/context")
        },
        function() {
            pressReturn()
            until(function() { return last(1) === "command: /context → Ran /context" }, "/context: its line too")
        },
        function() {
            check(/"type":"system","subtype":"local_command","content":"<command-name>\/context/.test(transcript()), "written so")
            // ---- a leading space: a prompt
            typed(" /quick note")
            pause(200)
        },
        function() {
            check(!listShown(), "no list after a space")
            pressReturn()
            until(function() { return last(2).replace(/\s+/g, " ") === "you: /quick note | ai: Answer 1: /quick note" }, "sent as a prompt, and answered")
        },
        function() {
            check(transcript().indexOf("<command-name>/quick</command-name>") < 0, "not run as a command")
            // ---- one that opens a menu: the terminal, then back
            typed("/model")
        },
        function() {
            check(listShown(), "listed")
            pressReturn()
            until(function() { return !ai.terminal.repliesShown && screen().indexOf("Select model") >= 0 }, "the terminal, the tool's menu open")
        },
        function() {
            check(ai.terminal._repliesBack !== null, "waiting to go back")
            pressEscape()
            until(function() { return ai.terminal.repliesShown }, "back to the view as the menu closes")
        },
        function() {
            view = ai.terminal.repliesView
            until(function() { return !!view && last(1) === "command: /model → Kept model as `Stand-in`" }, "the command and what the menu said")
        },
        function() {
            check(standinRead().indexOf("\u001b") >= 0, "Escape reached the tool's menu")
            same(ai.terminal._repliesBack, null, "no longer waiting")
            // ---- the person back to the view themselves: no going back later
            until(function() { return view.promptBox.activeFocus }, "the box with the keyboard again")
        },
        function() {
            typed("/model")
        },
        function() {
            pressReturn()
            // Under what the first said as it closed, gone from the screen.
            until(function() { return !ai.terminal.repliesShown && /Kept model as[^]*Select model/.test(screen()) }, "the terminal, the menu open again")
        },
        function() {
            ai.terminal.repliesOnly = true
            same(ai.terminal._repliesBack, null, "shown by the person: not waiting")
            until(function() { view = ai.terminal.repliesView; return !!view && view.promptBox.activeFocus }, "the view, the box with the keyboard")
        },
        function() {
            ai.terminal.repliesOnly = false
            until(function() { return /Terminal/.test(String(a.activeFocusItem)) }, "hidden by the person, the terminal with the keyboard")
        },
        function() {
            pressReturn()
            until(function() { return transcript().indexOf("Set model to `Stand-in 2`") >= 0 }, "the menu closed with Return")
        },
        function() { pause(2500) },
        function() {
            check(!ai.terminal.repliesShown, "the terminal kept")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && last(1) === "command: /model → Set model to `Stand-in 2`" },
                  "shown by the person, the command read")
        },
        function() {
            // ---- back as the session changes (/resume, /clear)
            ai.terminal.repliesAwayFor("/resume", 1e12)
            check(!ai.terminal.repliesShown, "away for /resume")
            var back = ai.terminal._repliesBack
            back.sessionId = "another"
            ai.terminal._repliesBack = back
            until(function() { return ai.terminal.repliesShown }, "back as the session is another")
        }
    ]
}
