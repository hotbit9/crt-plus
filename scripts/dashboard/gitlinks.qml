// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What leads somewhere in the details of the Dashboard: a pane's folder, to
// Finder; its git branch and its pull request, to their web pages, in the web
// pane of its tab, made when there is none and used again after, in the
// Dashboard's window on it. The pull request is the one its Claude Code
// session says it opened (AiUses.readPullRequest), of the branch and the
// repository its folder is on alone. None of it for a git server whose pages
// are not known, but for the folder. Its AI tool is ai-standin.zsh; the
// repository's address is one of this Mac, where nothing answers. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "61711e55-2222-4333-8444-0123456789ab"
    readonly property string base: "https://github.localhost/owner/name"
    property var ai: null
    // Its card: the tab puts another item in its place once split.
    property string aiCard: ""
    property QtObject finder: QtObject {
        property string opened: ""
        function openFolder(path) { opened += path; return true }
    }
    function row(name) {
        return inPage("const d = [...document.querySelectorAll('#drawer dt')].find(e => e.textContent === '" + name + "');"
                      + "return d ? (d.nextElementSibling.querySelector('button.to') ? 'link:' : '') + d.nextElementSibling.firstChild.textContent : ''")
    }
    function clickRow(name) { click("[...document.querySelectorAll('#drawer dt')].find(e => e.textContent === '" + name + "').nextElementSibling.querySelector('button.to')") }
    function write(records) {
        probe.run("cat >> ~/.claude/projects/-standin/" + aiId + ".jsonl <<'XXX'\n" + records.map(function(r) { return JSON.stringify(r) }).join("\n") + "\nXXX\n")
    }
    function opened(id, number, branch, at) {
        var time = new Date().toISOString()
        return [{ type: "assistant", gitBranch: branch, timestamp: time, message: { role: "assistant", stop_reason: "tool_use", content: [{ type: "tool_use", id: id, name: "Bash", input: { command: "gh pr create --fill" } }] } },
                { type: "user", gitBranch: branch, timestamp: time, message: { role: "user", content: [{ type: "tool_result", tool_use_id: id, content: "Creating pull request\n" + (at || base) + "/pull/" + number + "\n" }] } }]
    }
    function webs() { return leaves(a, 0).filter(function(l) { return l.browser }) }
    function origin(url) { probe.run("printf '[remote \"origin\"]\\n\\turl = " + url + "\\n' > ~/repo/.git/config") }

    steps: [
        function() { a = app.windows[0]; a.width = 1200; a.height = 760; probe.activate(a); until(function() { return ready(a, 0) }, "the shell") },
        function() {
            probe.run("mkdir -p ~/repo/.git ~/.claude/projects/-standin; echo 'ref: refs/heads/fix/cart' > ~/repo/.git/HEAD")
            origin("git@github.localhost:owner/name.git")
            app.appSettings.browserOpensLinks = true
            ai = leaves(a, 0)[0]
            type(ai, "cd ~/repo; ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 26000 100\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId && /\/repo$/.test(ai.terminal.currentDir) }, "an AI tool in a repository")
        },
        function() { tabsOf(a).toggleDashboard(); until(function() { return dash(a) && dash(a).shown && inPage("return " + cardOfPane(ai) + " ? 1 : 0") === "1" }, "the Dashboard") },
        function() { pause(500) },
        function() { dash(a).folders = finder; aiCard = cardOfPane(ai); click(aiCard); until(function() { return row("Branch") !== "" }, "its details") },
        function() { pause(900) },
        function() {
            same(row("Branch"), "link:fix/cart", "its branch, a link")
            same(row("Pull request"), "", "no pull request")
            check(/^link:.*repo$/.test(row("Folder")), "its folder, a link: " + row("Folder"))
            clickRow("Folder")
            until(function() { return finder.opened !== "" }, "a click on the folder")
        },
        function() { check(finder.opened.endsWith(probe.env("HOME") + "/repo"), "opens it: " + finder.opened); same(webs().length, 0, "no web pane yet"); clickRow("Branch"); until(function() { return webs().length === 1 }, "a click on the branch: a web pane") },
        function() { pause(900) },
        function() {
            same(webs()[0].browser._requestedUrl, base + "/tree/fix/cart", "on its page")
            check(app.dashboardPanels.some(function(p) { return p.visible && p.page === webs()[0].browser }), "in the Dashboard's window")
            check(tabsOf(a).dashboardShown, "the Dashboard still there")
            write(opened("p1", 7, "other"))
            pause(2000)
        },
        function() { same(row("Pull request"), "", "one of another branch: none"); write(opened("p3", 9, "fix/cart", "https://elsewhere.localhost/owner/name")); pause(2000) },
        function() { same(row("Pull request"), "", "one on another server: none"); write(opened("p2", 12, "fix/cart")); until(function() { return row("Pull request") !== "" }, "one of this branch") },
        function() { same(row("Pull request"), "link:#12", "its number, a link"); clickRow("Pull request"); until(function() { return webs()[0].browser._requestedUrl === base + "/pull/12" }, "a click on it: its page") },
        function() {
            same(webs().length, 1, "in the same web pane")
            write([{ type: "pr-link", sessionId: aiId, prNumber: 15, prUrl: base + "/pull/15", prRepository: "owner/name", timestamp: new Date().toISOString() }])
            until(function() { return row("Pull request") === "link:#15" }, "another, as Claude Code itself says it")
        },
        function() { probe.run("echo 'ref: refs/heads/main' > ~/repo/.git/HEAD"); click("document.getElementById('dx')"); pause(700) },
        function() { click(aiCard); until(function() { return row("Branch") === "link:main" }, "on another branch") },
        function() { pause(900) },
        function() { same(row("Pull request"), "", "no pull request of it"); origin("ssh://git@git.localhost/srv/name.git"); click("document.getElementById('dx')"); pause(700) },
        function() { click(aiCard); until(function() { return row("Remote") === "git.localhost/srv/name" }, "a server whose pages are not known") },
        function() { same(row("Branch"), "main", "its branch, no link"); check(row("Folder").indexOf("link:") === 0, "its folder still one") }
    ]
}
