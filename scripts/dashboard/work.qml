// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The Dashboard with real sessions in two windows: each pane as what it is,
// who opened what as the daemon tells it, and panes of other tabs at the edge
// of a tab's own; the state of each as its title, hooks and badge tell it;
// the count on the window bar's button in every window; what goes in and out
// of a session and of a file pane an AI tool works in, on its way to the
// page; names that are markup shown as text, and a page that runs and loads
// nothing of its own; what the page may ask; and nothing read or sent while
// it is closed. An AI tool here is `cat` under that tool's name, which the
// titles typed into it come from. cocoa only, with the stand-in for the
// daemon.
import QtQuick
DashboardDriver {
    id: t
    patience: 15000
    property var b; property var dashItem: null
    property var s: ({})
    property string fileId: ""
    property int told: 0
    property var asked: []
    readonly property string dir: probe.env("MOVETAB_DIR")
    readonly property string pictures: probe.env("PICTURES")
    readonly property string home: probe.run("printf %s \"$HOME\"")
    readonly property string hostile: "</script><img src=x onerror=\"document.title='hacked'\"><b id=boo>&amp;"

    function write(name, value) { probe.run("cat > " + dir + "/" + name + ".part <<'XXX'\n" + JSON.stringify(value) + "\nXXX\nmv " + dir + "/" + name + ".part " + dir + "/" + name + ".json") }
    /// Start `tool` in a pane; and give a title to the one that runs in it.
    function start(l, tool) { type(l, "ARGV0=" + tool + " cat\n") }
    function title(l, text) { type(l, "\x1b]2;" + text + "\x07\n") }
    /// The pane of the session so named, wherever it is by now.
    function leaf(name) {
        for (var w of app.windows)
            for (var i = 0; i < w.tabCount; i++)
                for (var l of leaves(w, i)) if (l.terminal && sid(l) === s[name]) return l
        return null
    }
    /// As the person does by looking at it: its badge goes.
    function look(name) { leaf(name).paneBadgeCount = 0; leaf(name)._rootPane().badgeCountChanged() }
    function badgeOn(win) { return all(button(win), function(i) { return i.count !== undefined && i.textColor !== undefined }, true)[0].count }
    /// The model's node of the session so named, or of the pane with this id.
    function node(name) { var id = s[name] || name; return dash(a).model.nodes.filter(function(n) { return n.id === id })[0] }
    function classOf(name) { return inPage("const e = " + card(s[name] || name) + "; return e ? e.className : ''") }
    function counts() { return inPage("return [...document.querySelectorAll('#counts span')].map(e => e.textContent).join(', ')") }
    function logOf() { return inPage("return document.getElementById('drawer').classList.contains('open') ? document.getElementById('log').textContent : ''") }
    function post(message) { inPage("webkit.messageHandlers.crtDashboard.postMessage(" + JSON.stringify(typeof message === "string" ? message : JSON.stringify(message)) + ")") }

    Connections { target: t.dashItem; function onModelChanged() { t.told++ } }
    Connections { target: t.dashItem; function onAsked(request) { t.asked = t.asked.concat(request["do"] + ":" + (request.id || request.view || "")) } }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 760; probe.activate(a); until(function() { return ready(a, 0) }, "the first session") },
        function() {
            check(!button(a).lit, "the button is not lit")
            same(app.agentsWaiting, 0, "and has no count")
            button(a).clicked()
            until(function() { dashItem = dash(a); return dashItem && dashItem.shown && inPage("return document.querySelectorAll('#groups .group').length") === "1" }, "the Dashboard, with the one tab")
        },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a second tab") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "a third") },
        function() { app.createWindow(""); b = app.windows[1]; until(function() { return ready(b, 0) }, "another window") },
        function() { tabsOf(b).addTab(); until(function() { return b.tabCount === 2 && ready(b, 1) }, "with two tabs") },
        function() {
            probe.activate(a); tabsOf(a).selectTabFaded(0); tabsOf(a).showDashboardView("all")
            s = { lead: sid(leaves(a, 0)[0]), one: sid(leaves(a, 1)[0]), two: sid(leaves(a, 2)[0]), other: sid(leaves(b, 0)[0]), shell: sid(leaves(b, 1)[0]) }
            tabsOf(a).tabsModel.setProperty(0, "customTitle", "Lead")
            tabsOf(a).tabsModel.setProperty(1, "customTitle", hostile)
            for (var one of [["lead", "claude"], ["one", "claude"], ["two", "codex"], ["other", "gemini"]]) start(leaf(one[0]), one[1])
            until(function() { return ["lead", "one", "two", "other"].every(function(n) { return node(n) && node(n).kind === "ai" }) }, "four AI tools")
        },
        function() {
            same(dash(a).model.nodes.map(function(n) { return n.kind }).join(), "ai,ai,ai,ai,shell", "every pane of every window, each as what it is")
            same([node("lead").tool, node("lead").name.replace(/ — .*/, ""), node("lead").up, node("two").tool, node("other").tool].join("|"), "Claude Code|Lead|you|Codex|Gemini CLI", "its tool, its tab's name, and opened by the person")
            same(node("shell").kind, "shell", "and a shell as a shell")
            until(function() { return inPage("return document.querySelectorAll('#groups .group').length") === "5" }, "five tabs drawn")
        },
        function() {
            same(inPage("return [...document.querySelectorAll('#groups .group h3 span')].map(e => e.textContent).join()"),
                 "1 pane · window 1,1 pane · window 1,1 pane · window 1,1 pane · window 2,1 pane · window 2", "each with its window")
            // ---- names are text
            // drawn once what the tools' cards became has moved into place
            until(function() { return inPage("return [...document.querySelectorAll('#groups .n .t')].some(e => e.textContent.startsWith(" + JSON.stringify(hostile + " — ") + "))") === "1" }, "a name that is markup, shown as it is, with its folder")
        },
        function() {
            same(inPage("return document.title + ' ' + document.querySelectorAll('img, script, #boo').length"), "Dashboard 0", "and nothing of it became part of the page")
            // The page runs nothing of its own, whatever gets into it, and loads nothing.
            inPage("window.gone = []; document.addEventListener('securitypolicyviolation', e => window.gone.push(e.effectiveDirective)); const i = document.createElement('img'); i.src = 'https://localhost:9/x'; i.setAttribute('onerror', \"document.title = 'ran'\"); document.body.append(i);"
                   + "const s = document.createElement('script'); s.textContent = \"document.title = 'ran'\"; document.body.append(s); location.href = 'https://localhost:9/z'")
            pause(800)
        },
        function() {
            same(inPage("const r = document.title + ' ' + location.href; document.querySelectorAll('body > img, body > script').forEach(e => e.remove()); return r"), "Dashboard about:blank", "no script of its own runs, and it goes nowhere")
            same(inPage("return window.gone.join()"), "img-src,script-src-elem,script-src-attr", "its content policy refuses an image and a script")
            check(probe.inDashboard(a, "webkit.messageHandlers.crtDashboard.postMessage('x')", true).indexOf("error") === 0, "and the page's own world has no way to ask")
            // ---- handed over, and what they opened
            write("handovers", { [s.one]: s.lead, [s.two]: s.one })
            probe.run("printf 'notes' > \"$HOME/notes.md\"")
            leaf("one").split(Qt.Horizontal, { paneKind: "file", path: home + "/notes.md", line: 1, openedBy: s.one })
            until(function() { fileId = leaves(a, 1).length === 2 ? leaves(a, 1)[1].fileView.fileId : ""; return fileId && node(fileId) && node("two").up === s.one }, "the daemon's word, and a file pane")
        },
        function() {
            same([node("one").up, node("two").up, node(fileId).up, node(fileId).kind].join(), [s.lead, s.one, s.one, "editor"].join(), "each under the one that opened it, or was handed it")
            tabsOf(a).selectTabFaded(1)
            until(function() { return tabsOf(a).dashboardView === rows(a)[1] && inPage("return document.querySelectorAll('#groups .group.focus').length") === "1" }, "the tab of the one in the middle")
        },
        function() { pause(900) },
        function() {
            same(inPage("return [...document.querySelectorAll('#groups .n.away')].map(e => e.dataset.id).join()"), [s.lead, s.two].join(), "the one over it and the one it opened, in other tabs, at its edge")
            same(inPage("return document.querySelector('#groups .n.away .tabname').textContent").replace(/ — .*/, ""), "in Lead", "named with their tabs")
            same(inPage("return document.querySelectorAll('#wires path:not(.use)').length"), "3", "a path to each from the one it came from")
            // ---- the one over it clicked: picked there; Back leads out
            click("document.querySelector('#groups .n.away')")
            until(function() { return inPage("return document.getElementById('drawer').classList.contains('open') ? document.getElementById('drawer').dataset.id : ''") === s.lead }, "a click on the one over it: its details")
        },
        function() { pause(900) },
        function() {
            same(tabsOf(a).dashboardView, rows(a)[1], "the same tab's view still")
            same(inPage("return [...document.querySelectorAll('#crumb button')].map(b => b.textContent).join()"), "‹  All work", "no other way back")
            same(inPage("return document.querySelector('#groups .n.picked').dataset.id"), s.lead, "its card marked")
            check(Number(inPage("return document.querySelector('#groups .n.away').getBoundingClientRect().top - document.querySelector('#groups .back').getBoundingClientRect().bottom")) > 0, "Back over it")
            if (pictures) probe.pictureOfDashboard(a, pictures + "/work-back.png")
            click("document.querySelector('#groups .back')")
            until(function() { return tabsOf(a).dashboardView === "all" }, "Back: all the work")
        },
        function() { pause(900) },
        function() {
            // ---- states
            tabsOf(a).showDashboardView("all")
            title(leaf("lead"), "◐ Plan the work"); title(leaf("two"), "⠋ codex")
            // By their titles: what they draw has them at work a moment before.
            until(function() { return node("lead").state === "working" && node("two").state === "working" && !!node("lead").task }, "two at work")
        },
        function() {
            same(node("lead").task, "Plan the work", "with what it works on")
            until(function() { return classOf("lead").indexOf("working") >= 0 && counts() === "2 working, 0 need you, 3 quiet" }, "in the page, and its counts")
        },
        function() {
            write("turns", { [s.one]: 1 })
            until(function() { return node("one").state === "working" }, "the hooks say a turn is under way")
        },
        function() {
            write("turns", { [s.one]: 0 })
            until(function() { return node("one").state === "done" && classOf("one").indexOf("done") >= 0 }, "and that it has ended")
        },
        function() {
            // ---- the badge is the one the tab has: handed over, it goes to its owner
            same(app.agentsWaiting, 0, "its owner hears of that, not the person")
            title(leaf("other"), "✳ Ready")
            until(function() { return app.agentsWaiting === 1 && node("other").state === "waiting" }, "the person's own, in another window, asks")
        },
        function() {
            until(function() { return classOf("other").indexOf("waiting") >= 0 && counts().indexOf("1 needs you") >= 0 }, "it needs the person, in the page")
        },
        function() {
            same(badgeOn(a) + " " + badgeOn(b), "1 1", "the button's count, in every window")
            same(button(a).Accessible.description, "1 agent needs you", "and in words")
            look("other")
            until(function() { return app.agentsWaiting === 0 && node("other").state !== "waiting" }, "until they look at it")
        },
        function() {
            // ---- what goes in and out
            tabsOf(a).selectTabFaded(0)
            until(function() { return inPage("return " + card(s.lead) + " ? 1 : 0") === "1" && inPage("return document.querySelectorAll('#groups .n.you').length") === "1" }, "the lead's tab, under the person")
        },
        function() { pause(900) },
        function() {
            click(card(s.lead))
            until(function() { return inPage("return document.getElementById('dh').textContent").indexOf("Lead — ") === 0 && logOf() !== "" }, "a click on its card: its details")
        },
        function() {
            type(leaf("lead"), "some output\n")
            until(function() { return logOf().indexOf("outOutput") >= 0 }, "its output, in its log")
        },
        function() {
            same(inPage("return [...document.querySelectorAll('#wires path:not(.use)')].map(p => p.getAttribute('class')).sort().join()"), "wire cross lit,wire live lit", "the path to it, live as it works, and to the one it opened in another tab")
            tabsOf(a).showDashboardView("all")
            pause(900)
        },
        function() {
            click(card(fileId))
            until(function() { return inPage("return document.getElementById('dh').textContent").indexOf("notes.md") >= 0 }, "the file pane's details")
        },
        function() {
            app.carryOutBrowserRequest(901, s.one, fileId, sessionManager.fileActions().read, 5000, {})
            until(function() { return logOf().indexOf("inRead it") >= 0 && logOf().indexOf("outDone") >= 0 }, "an AI tool reads it: in, and its answer out")
        },
        // Its log is drawn as each line comes, its card's state as the model
        // is read again, each half second (Dashboard _tick).
        function() { pause(600) },
        function() {
            same(node(fileId).state, "working", "it is in use")
            // ---- what the page may ask
            asked = []
            inPage(card(s.lead) + ".click()")
            for (var m of ["x", 7, { do: "pick", id: s.lead + "x" }, { do: "view", view: "nope" }, { do: "go", id: 7 },
                           { do: "chat", id: fileId + "x" }, { do: "evil" }])
                post(m)
            pause(500)
        },
        function() {
            same(asked.join(), "", "a click no person made, ids it was not given: nothing")
            post({ do: "unpick" })
            until(function() { return asked.length === 1 }, "what may be asked gets through")
        },
        function() {
            same(asked.join(), "unpick:", "as it was")
            // ---- closed, nothing is read or sent
            button(a).clicked()
            until(function() { return !tabsOf(a).dashboardShown && app.dashboardsShown === 0 }, "closed")
        },
        function() {
            told = 0
            title(leaf("lead"), "◐ Unseen")
            until(function() { return leaf("lead").terminal.aiState === "working" && leaf("lead").terminal.aiTask === "Unseen" }, "the lead works on something else")
        },
        function() { pause(1200) },
        function() {
            same(told, 0, "nothing worked out")
            same(inPage("return document.visibilityState"), "hidden", "and its page hidden, which stops what moves")
            button(a).clicked()
            until(function() { return dash(a).shown && node("lead").task === "Unseen" }, "opened again, it shows what is so now")
        },
        function() {
            // ---- an AI tool quits: its pane is a shell again
            type(leaf("other"), "\x04")
            until(function() { return node("other").kind === "shell" }, "one that quits")
        },
        function() {
            button(a).clicked()
            until(function() { return !tabsOf(a).dashboardShown }, "the button closes it")
        },
        function() {
            same(nativeAlert.taken().length, 0, "with no question")
            check(leaf("lead").terminal.aiRunning && !button(a).lit, "it ends nothing, and is not lit")
        }
    ]
}
