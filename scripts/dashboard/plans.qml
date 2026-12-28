// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// How much of each AI tool's plan is used (AiSessionLookup.readUsage): Codex's
// from the session that last went on, by the last record that says it, Claude
// Code's as its status line told it. Then the bar over All Work: the tools in
// use, each with its sessions and what is used of its plan, nearly all of it
// marked, a span that has begun anew left out; not over one tab, whose cards
// take its room; clear of the details; and gone with the last tool. And the
// switch in Settings > AI, off at first, which changes nothing until it is
// clicked and then opens one tab with the command. The AI tool is
// ai-standin.zsh. Drawn into PICTURES, when set. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    patience: 28000
    readonly property string aiId: "6c1d7c11-2222-4333-8444-0123456789ab"
    readonly property string pictures: probe.env("PICTURES")
    readonly property string saved: "~/Library/Application\\ Support/CRT\\ Plus/claude-usage.json"
    readonly property double soon: Math.floor(Date.now() / 1000 + 7200) * 1000
    property var ai: null
    property var got: null
    property int asked: 800000
    property int high: 0
    property var box: null

    function rollout(id, records, ago) {
        var day = "~/.codex/sessions/$(date +%Y/%m/%d)"
        probe.run("mkdir -p " + day + "; f=" + day + "/rollout-2026-" + id + ".jsonl; cat > $f <<'XXX'\n" + records.map(JSON.stringify).join("\n") + "\nXXX\n"
                  + "touch -t $(date -v-" + ago + "M +%Y%m%d%H%M) $f")
    }
    function count(session, week) {
        return { type: "event_msg", payload: { type: "token_count", info: null, rate_limits: session < 0 ? null : {
            primary: { used_percent: session, window_minutes: 300, resets_at: soon / 1000 },
            secondary: { used_percent: week, window_minutes: 10080, resets_at: soon / 1000 } } } }
    }
    function claude(session, week, resets) {
        probe.run("mkdir -p ~/Library/Application\\ Support/CRT\\ Plus; echo '" + JSON.stringify({ at: 1, limits: [
            { minutes: 300, used: session, resetsAt: resets || soon }, { minutes: 10080, used: week, resetsAt: soon }] }) + "' > " + saved)
    }
    function read(ids) { got = null; aiSessions.readUsage(++asked, ids) }
    function used(list) { return Array.prototype.map.call(list, function(l) { return l.minutes + ":" + l.used + ":" + (l.resetsAt === soon) }).join(" ") }
    /// The bar as it reads, "" while there is none.
    function bar() {
        return inPage("const p = document.getElementById('plans'); return p.hidden ? '' : [...p.children].map(e => [...e.children].map(c => c.textContent + (c.classList.contains('low') ? '!' : '')).join(' ')).join(' | ')")
    }
    function canvasTop() { return Number(inPage("return String(document.getElementById('canvas').getBoundingClientRect().top)")) }
    /// The room between what is over the bar and the canvas under it.
    function room() { return Number(inPage("return String(document.getElementById('canvas').getBoundingClientRect().top - document.querySelector('.legend').getBoundingClientRect().bottom)")) }
    function picture(name) { if (pictures) check(probe.pictureOfDashboard(a, pictures + "/plans-" + name + ".png"), "a picture: " + name) }
    Connections { target: aiSessions; function onUsageRead(requestId, usage) { if (requestId === t.asked) t.got = usage } }

    readonly property string one: "00000000-0000-4000-8000-000000000001"
    readonly property string two: "00000000-0000-4000-8000-000000000002"
    readonly property string three: "00000000-0000-4000-8000-000000000003"
    steps: [
        function() { a = app.windows[0]; a.width = 1200; a.height = 760; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        // ---- the reader
        function() { read([]); until(function() { return got !== null }, "read with nothing there") },
        function() {
            same(used(got.claude) + used(got.codex), "", "nothing known, nothing told")
            rollout(one, [count(1, 2), count(3, 4)], 30)
            rollout(two, [count(5, 6), count(7.5, 8), { type: "event_msg", payload: { type: "agent_message", message: "\"rate_limits\":{" } }, count(-1)], 20)
            rollout(three, [count(-1)], 10)
            claude(12.5, 40)
            read([one, two, three])
            until(function() { return got !== null }, "read")
        },
        function() {
            same(used(got.codex), "300:7.5:true 10080:8:true", "Codex's: the last record that says it, of the last session that has one")
            same(used(got.claude), "300:12.5:true 10080:40:true", "Claude Code's, as saved")
            read([one])
            until(function() { return got !== null }, "read again")
        },
        function() { same(used(got.codex), "300:3:true 10080:4:true", "only of the sessions asked for") },
        // ---- the bar
        function() {
            tabsOf(a).showDashboardView("all")
            button(a).clicked()
            until(function() { return dash(a) && dash(a).shown && inPage("return document.querySelectorAll('#groups .n').length") > 0 }, "the Dashboard")
        },
        function() { tabsOf(a).showDashboardView("all"); pause(900) },
        function() {
            same(bar(), "", "no bar with no AI tool in use")
            high = canvasTop()
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 100\n")
            until(function() { return bar() === "Claude Code 1 session session13% week40%" }, "Claude Code in use, and its plan")
        },
        function() {
            check(canvasTop() > high, "over the cards, which make room")
            same(dash(a).model.nodes.filter(function(n) { return n.ai !== undefined }).length, 0, "its session's id not told the page")
            claude(95, 41)
            until(function() { return bar() === "Claude Code 1 session session95%! week41%" }, "read again as it goes on, nearly all of it marked")
        },
        function() {
            claude(95, 42, Date.now() - 1000)
            until(function() { return bar() === "Claude Code 1 session week42%" }, "a session begun anew left out")
        },
        function() {
            dash(a).tell({ ais: [{ name: "Claude Code", sessions: 5, limits: [{ minutes: 300, used: 34, resetsAt: soon }, { minutes: 10080, used: 91, resetsAt: soon }] },
                                 { name: "Codex", sessions: 2, limits: [{ minutes: 300, used: 1, resetsAt: soon }, { minutes: 10080, used: 17, resetsAt: soon }] },
                                 { name: "Copilot CLI", sessions: 1, limits: [] }] })
            until(function() { return bar() === "Claude Code 5 sessions session34% week91%! | Codex 2 sessions session1% week17% | Copilot CLI 1 session" }, "several, one with nothing known of its plan")
        },
        function() { pause(400) },
        function() {
            picture("all")
            // a click, which leaves All Work in sight
            inPage("document.querySelector('#groups .n[data-id]').click(); return ''")
            until(function() { return inPage("return String(document.getElementById('drawer').classList.contains('open'))") === "true" }, "its details")
        },
        function() { pause(500) },
        function() {
            same(inPage("const x = document.getElementById('drawer').getBoundingClientRect().left; const p = [...document.querySelectorAll('.plan')]; return p.length + ' ' + p.filter(e => e.getBoundingClientRect().right > x).length"), "3 0", "clear of the details")
            picture("details")
            tabsOf(a).showDashboardView(tabsOf(a).tabIdAt(0))
            until(function() { return bar() === "" }, "none over one tab")
        },
        function() { pause(900) },
        function() { same(room(), 0, "its room given back") },
        function() {
            tabsOf(a).showDashboardView("all")
            until(function() { return bar() !== "" }, "back over all the work")
        },
        function() { type(ai, "\u0003"); until(function() { return !ai.terminal.aiRunning && bar() === "" }, "gone with the last tool") },
        // ---- the switch
        function() {
            tabsOf(a).dashboardShown = false
            app.settingsWindow.show(); app.settingsWindow.currentTab = app.settingsWindow.aiTab
            until(function() { box = named(app.settingsWindow.contentItem, "aiClaudeUsageShown"); return !!box && box.visible }, "Settings > AI")
        },
        function() {
            same(box.checked, false, "off at first")
            var page = box.parent
            while (page.contentY === undefined) page = page.parent
            page.contentY = Math.max(0, Math.min(box.mapToItem(page.contentItem, 0, 0).y - 120, page.contentHeight - page.height))
            pause(400)
        },
        function() {
            if (pictures) app.settingsWindow.contentItem.children[0].grabToImage(function(result) { result.saveToFile(pictures + "/plans-settings.png") })
            box.toggle()
            check(/"aiClaudeUsageShown":true/.test(app.appSettings.composeSettingsString().replace(/\s/g, "")), "on, and saved")
            pause(900)
        },
        function() {
            same(a.tabCount, 1, "set by anything but a click, it changes nothing of Claude Code's")
            box.toggled(); box.toggled()
            until(function() { return a.tabCount === 2 && ready(a, 1) }, "clicked, a tab")
        },
        function() { pause(900) },
        function() {
            same(a.tabCount, 2, "one")
            same(tabsOf(a).tabsModel.get(1).customTitle, "Claude Code Plan Usage", "named for what it does")
        }
    ]
}
