// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Settings > Chat > Always start in Chat View: off as shipped, a tool then
// starting in the terminal; on, its pane shows Chat View once the tool's
// prompt is drawn, not while a question it starts with waits; once for each
// start, so that a pane the person turned back stays, and not for a tool
// that already runs as the setting is turned on. A pane not in sight waits
// until it is. The start screens are the tools' own, as read from them
// (Codex 0.180, Antigravity CLI 1.6.4, Copilot CLI 1.0.129, Claude Code
// 2.1.358). cocoa only.
import QtQuick
import "../../app/qml/ToolPrompt.js" as ToolPrompt
DashboardDriver {
    id: t
    readonly property var s: app.appSettings
    readonly property string rule: new Array(61).join("─")
    readonly property string home: probe.run("printf %s \"$HOME\"")
    property var ai: null
    property var box: null

    function at(rows) { return ToolPrompt.atPrompt(rows.concat(["", ""]).join("\n")) }
    /// A tool named claude in `pane`: a question of its start, then, on a
    /// key, its prompt; Return there ends it.
    function start(pane) {
        type(pane, "ARGV0=claude /bin/sh '" + home + "/starts.sh'\n")
        until(function() { return pane.terminal.aiRunning && /trust this folder/.test(pane.terminal.recentText(40)) }, "a tool, its question on the screen")
    }
    function toPrompt(pane) {
        type(pane, "\n")
        until(function() { return ToolPrompt.atPrompt(pane.terminal.recentText(pane.terminal.screenLines())) }, "its prompt drawn")
    }
    function quit(pane) {
        type(pane, "\n")
        until(function() { return !pane.terminal.aiRunning }, "the tool gone")
    }

    steps: [
        function() {
            // ---- the screens
            check(at([">_ OpenAI Codex (v0.180.0)", "", rule, "› Ask Codex to do anything", rule, "  GPT-6.2 · ~/work", "  ← for agents · ? for shortcuts"]), "Codex at its prompt")
            check(at([" ┃ Auto is now the default agent mode", " ┃ esc to dismiss", rule, "> Auto mode: edits (shift+tab to cycle)", rule, "? for shortcuts"]), "Antigravity CLI, a notice over its prompt")
            check(at(["╭" + rule + "╮", "│ Copilot", "╰" + rule + "╯", " ~/work", rule, "❯", rule, " ← open sidebar"]), "Copilot CLI")
            check(at(["▐▛███▛█   Claude Code v2.1.358", "", rule, "❯ ", rule, "  ⏵⏵ auto mode on"]), "Claude Code")
            check(!at([rule, " Quick safety check", " ❯ No, exit", "   Yes, I trust this folder", " Enter to confirm · Esc to cancel"]), "its trust question: not")
            check(!at([rule, "> 1. Red", "  2. Green", rule]), "a list of options between rules: not")
            check(!at([" Resume a session", rule, "❯ ", rule, " Enter to select · Esc to cancel"]), "a picker that names its keys: not")
            check(!at(["% "]), "a shell: not")

            probe.run("cat > ~/starts.sh <<'XXX'\nprintf '\\033[2J\\033[H Do you trust this folder\\n ❯ No, exit\\n   Yes, I trust this folder\\n Enter to confirm · Esc to cancel\\n'\nread a\n"
                      + "printf '\\033[2J\\033[H%s\\n❯ \\n%s\\n  ? for shortcuts\\n' " + rule + " " + rule + "\nread a\nXXX")
            a = app.windows[0]; a.width = 1000; a.height = 640
            probe.activate(a)
            until(function() { return ready(a, 0) }, "the first shell")
        },
        function() {
            // ---- off, as shipped
            same(s.repliesAtStart, false, "off as shipped")
            ai = leaves(a, 0)[0]
            start(ai)
        },
        function() { toPrompt(ai) },
        function() { pause(1500) },
        function() {
            same(ai.terminal.repliesOnly, false, "off: the terminal")
            // ---- the setting
            app.settingsWindow.show(); app.settingsWindow.currentTab = app.settingsWindow.chatTab
            until(function() { box = named(app.settingsWindow.contentItem, "repliesAtStart"); return !!box && box.visible }, "Settings > Chat")
        },
        function() {
            same([box.text, box.checked].join(), "Always start in Chat View,false", "its checkbox")
            box.toggle(); box.clicked()
            same(s.repliesAtStart, true, "ticked: on")
            check(/"repliesAtStart":true/.test(s.composeSettingsString().replace(/\s/g, "")), "and saved")
            var pictures = probe.env("PICTURES")
            if (pictures !== "") app.settingsWindow.contentItem.children[0].grabToImage(function(result) { result.saveToFile(pictures + "/chatstart-settings.png") })
            pause(1500)
        },
        function() {
            same(ai.terminal.repliesOnly, false, "a tool that already runs stays as it is")
            app.settingsWindow.close(); probe.activate(a)
            quit(ai)
        },
        function() { start(ai) },
        function() { pause(1500) },
        function() {
            // ---- on
            same(ai.terminal.repliesOnly, false, "on: its question in the terminal")
            toPrompt(ai)
        },
        function() { until(function() { var v = ai.terminal.repliesView; return ai.terminal.repliesShown && !!v && v.opacity === 1 }, "Chat View, once at its prompt") },
        function() { ai.terminal.repliesOnly = false; pause(1500) },
        function() {
            same(ai.terminal.repliesOnly, false, "turned back by the person: stays")
            quit(ai)
        },
        function() { start(ai) },
        function() {
            // ---- in a tab not in sight
            tabsOf(a).addTab()
            until(function() { return ready(a, 1) && !ai.terminal.visible }, "another tab in front")
        },
        function() { toPrompt(ai) },
        function() { pause(1500) },
        function() {
            same(ai.terminal.repliesOnly, false, "not in sight: waits")
            tabsOf(a).currentIndex = 0
            until(function() { return ai.terminal.repliesShown }, "in sight: Chat View")
        }
    ]
}
