// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What a pane's note calls the AI session it shows: the tool's name while it
// runs, the last session once it ended, and the last on this Mac while the
// pane is connected to another computer (a stand-in named ssh, which connects
// to nothing). cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "abababab-3333-4333-8444-555555555555"
    property var ai: null
    function heading() { return tabsOf(a)._noteAiHeading(ai.terminal, ai.terminal.aiSessionForNote()) }

    steps: [
        function() { a = app.windows[0]; a.width = 1000; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 1000 0\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            same(heading(), "Claude Code", "while it runs")
            type(ai, "\u0003")
            until(function() { return !ai.terminal.aiRunning }, "the tool ended")
        },
        function() {
            same(heading(), "Last session: Claude Code", "once it ended")
            type(ai, "ARGV0=ssh sleep 30\n")
            until(function() { return heading() !== "Last session: Claude Code" }, "connected to another computer")
        },
        function() {
            same(heading(), "Last session on this Mac: Claude Code", "over SSH")
            type(ai, "\u0003")
            until(function() { return !ai.terminal.runsElsewhereNow() }, "back")
        },
        function() { same(heading(), "Last session: Claude Code", "and after it") }
    ]
}
