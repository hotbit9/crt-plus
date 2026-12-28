// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// An AI tool given prompts with its details open in the Dashboard. The >_
// button is on a picked session's card alone, and opens the window on it
// (DashboardPanel) for the person's click, not for one a script of the page
// makes. A prompt sent from the window's Chat View to an AI tool
// (ai-standin.zsh) shows in its details soon after, as the tool works; the
// tokens it has read grow there as it goes on, with no new pick, and what it
// says on its way shows as Now, not as its answer; and its answer shows once
// its turn ends, with what its transcript writes last a moment later, Now
// gone. So too for a reply too quick to be seen at work, whose prompt goes
// without the control characters a paste leaves out, and for a prompt sent
// before another pane is picked, then the tool again, the answer before shown
// until its own comes. Then another AI tool asks a question in its terminal
// (ai-standin.zsh's "asks", its title's mark turning): its card and details say
// that it needs the person, not that it works, its details' Now that it is
// paused at a question, and the window bar's count is the page's, until it is
// answered. Asked again with the window's Chat View not having read it yet (its
// own reading held back), the box's Return sends nothing, which would answer
// the question: what was typed stays in the box, which sends it once the
// question is answered. The Dashboard opens on the tab in front, a pane picked
// (front.qml): All work is chosen as it first opens, nothing picked then, so
// that the cards are laid out as all the work has them. With no daemon. cocoa
// only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "77777777-8888-4999-8aaa-bbbbbbbbbbbb"
    property var ai: null
    property int readWhileWorking: 0
    readonly property string askerId: "77777777-8888-4999-8aaa-cccccccccccc"
    property var asker: null
    property int readWas: 0

    /// The window's Chat View, on pane `l`; null until it is there.
    function chatOf(l) {
        var p = app.dashboardPanel, v = l.terminal.repliesView
        return p && p.visible && p.terminal === l.terminal && p.chatShown && v && v.opacity === 1 ? v : null
    }
    /// `text` sent from the box of the window's Chat View on pane `l`.
    function send(l, text) {
        var box = chatOf(l).promptBox
        box.forceActiveFocus()
        box.text = text
        probe.key(app.dashboardPanel, Qt.Key_Return)
    }
    /// The details' last prompt and answer, what the tool says now, and the
    /// tokens read in the turn.
    function turn() {
        return JSON.parse(inPage("const t = document.getElementById('talk'), last = s => { const e = t.querySelector(s); return e ? e.lastChild.textContent : '' }, tok = t.querySelector('.tok b');"
                                 + "return JSON.stringify({ prompt: last('.say.you'), answer: last('.say.ai'), now: last('.now').trim(),"
                                 + "read: tok ? Number(tok.textContent.replace(/\\D/g, '')) : 0 })"))
    }
    function working() { return ai.terminal.aiState === "working" }
    /// What the second tool read (ai-standin.zsh's input file).
    function askerRead() { return probe.run("cat ~/.claude/standin-" + askerId + ".input") }
    /// Its question the last thing on its screen (ai-standin.zsh's "asks").
    function asked() { return /Esc to cancel\s*$/.test(asker.terminal.recentText(asker.terminal.screenLines())) }
    /// The timer on which a Chat View reads its tool's screen (RepliesView._tick).
    function lookTimer(view) {
        var r = view.resources
        for (var i = 0; i < r.length; i++)
            if (r[i] && r[i].interval === 1000 && r[i].triggeredOnStart === true) return r[i]
        return null
    }
    /// How many of the page's cards say that they need the person.
    function needingYou() { return Number(inPage("return [...document.querySelectorAll('#groups .n .s')].filter(e => e.textContent === 'Needs you').length")) }
    /// What the card of pane `l` and its details' State row say.
    function stateOf(l) {
        return inPage("const d = [...document.querySelectorAll('#dl dt')].filter(e => e.textContent === 'State')[0];"
                      + "return " + cardOfPane(l) + ".querySelector('.s').textContent + ' / ' + (d ? d.nextElementSibling.textContent : '')")
    }
    /// The card of pane `l` clicked, and its details and its >_ button waited
    /// for.
    function pick(l, what) {
        probe.activate(a)
        click(cardOfPane(l))
        until(function() {
            return inPage("return document.getElementById('qbtn') ? document.getElementById('drawer').dataset.id : ''") === l.terminal.dashboardId
        }, what)
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1200; a.height = 700; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it") },
        function() {
            ai = leaves(a, 0)[0]
            asker = leaves(a, 0)[1]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 6000 1500\n")
            type(asker, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + askerId + " 8000 300 pictures\n")
            until(function() {
                return [[ai, aiId], [asker, askerId]].every(function(p) {
                    var c = p[0].terminal
                    return c.aiRunning && c.aiSession && c.aiSession.sessionId === p[1]
                })
            }, "an AI tool in each, its session found")
        },
        function() {
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && inPage("return " + cardOfPane(ai) + " && " + cardOfPane(asker) + " ? 1 : 0") === "1" }, "the Dashboard")
        },
        function() {
            tabsOf(a).showDashboardView("all")
            until(function() { return tabsOf(a).dashboardView === "all" }, "all the work")
        },
        function() { pause(400) },
        function() {
            same(inPage("return document.getElementById('drawer').classList.contains('open')"), "0", "nothing picked")
            same(inPage("return document.getElementById('qbtn') ? 1 : 0"), "0", "no >_ button with nothing picked")
            pick(ai, "picked: its details, its >_ button on its card")
        },
        function() { pause(600) },
        function() {
            inPage("document.getElementById('qbtn').click(); return 1")
            pause(600)
        },
        function() {
            check(!app.dashboardPanel, "a click a script of the page makes opens nothing")
            click("document.getElementById('qbtn')")
            until(function() { return !!chatOf(ai) }, "the person's: the window on it, its Chat View")
        },
        function() { probe.activate(app.dashboardPanel); pause(400) },
        function() {
            // ---- its details, as a prompt is sent to it
            send(ai, "first question")
            until(function() {
                return turn().prompt === "first question"
                    && inPage("return [...document.querySelectorAll('#drawer li')].some(e => e.textContent.indexOf('Prompt sent') >= 0) ? 1 : 0") === "1"
            }, "the prompt sent, in its details, and noted under Recent")
        },
        function() { same(inPage("return [...document.querySelectorAll('#drawer li')].some(e => e.textContent.indexOf('A line typed') >= 0) ? 1 : 0"), "0", "as that alone") },
        function() {
            check(working(), "while it works")
            until(function() { return turn().read > 0 && working() }, "the tokens it has read, as it works")
        },
        function() {
            readWhileWorking = turn().read
            until(function() { return turn().read > readWhileWorking && working() }, "more of them as it goes on, without picking it again")
        },
        function() {
            until(function() { var x = turn(); return /^Step \d+ of 1$/.test(x.now) && x.answer === "" && working() }, "what it says on its way, as Now, not as an answer")
        },
        function() {
            until(function() { var x = turn(); return x.answer === "Answer 1: first question" && x.read >= 7000 && x.now === "" }, "its answer once its turn ends, and the call its transcript writes a moment later; no Now")
        },
        function() {
            // As the view gives its terminal a prompt, control characters in it.
            ai.terminal.sendPrompt("quick\u001b one\u0007")
            until(function() { var x = turn(); return x.prompt === "quick one" && x.answer === "Answer 2: quick one" && x.read === 7000 }, "a reply too quick to be seen at work: its prompt, answer and tokens")
        },
        function() {
            send(ai, "third")
            pick(asker, "another pane picked meanwhile")
        },
        function() { pick(ai, "the AI tool picked again") },
        function() { until(function() { return turn().prompt === "third" }, "what was sent") },
        function() {
            until(function() { var x = turn(); return /^Step \d+ of 3$/.test(x.now) && x.answer === "Answer 2: quick one" && working() }, "as it works: Now, and the answer before")
        },
        function() {
            until(function() { var x = turn(); return x.answer === "Answer 3: third" && x.read >= 7000 && x.now === "" }, "and its answer once its turn ends, no Now")
        },
        function() {
            // ---- the other AI tool, asking a question in its terminal
            app.dashboardPanel.close()
            until(function() { return !app.dashboardPanel }, "the window closed")
        },
        function() {
            probe.run("printf turning > ~/.claude/standin-" + askerId + ".asks")
            pick(asker, "the other AI tool picked")
        },
        function() { type(asker, "asks to run ls\n"); until(asked, "its question drawn") },
        function() { pause(1200) },
        function() {
            until(function() { return tabsOf(a).agentsWaiting === needingYou() }, "the window bar's count, the page's: " + needingYou())
        },
        function() {
            same(stateOf(asker), "Needs you / Needs you", "its card and its details: it needs you, it does not work")
            same(turn().now, "Claude Code is paused at a question", "its details' Now: paused at a question")
            asker.terminal.sendKeys("1")
            until(function() { return !asked() && stateOf(asker).indexOf("Needs you") < 0 }, "answered: no longer said to need you")
        },
        function() {
            // ---- a question the window's Chat View has not read yet
            click("document.getElementById('qbtn')")
            until(function() { return !!chatOf(asker) }, "the window on it, its Chat View")
        },
        function() { probe.activate(app.dashboardPanel); pause(400) },
        function() {
            lookTimer(chatOf(asker)).running = false
            type(asker, "asks to run ls\n")
            until(asked, "a question again")
        },
        function() {
            check(!chatOf(asker).locked, "the box still takes text")
            readWas = askerRead().length
            send(asker, "next")
            pause(600)
        },
        function() {
            same(askerRead().length - readWas, 0, "its Return: nothing reaches the tool")
            check(asked(), "the question still waits")
            check(chatOf(asker).locked, "and the box says so")
            same(chatOf(asker).promptBox.text, "next", "what was typed kept in it")
            lookTimer(chatOf(asker)).running = true
            asker.terminal.sendKeys("1")
            until(function() { return !asked() && !chatOf(asker).locked }, "answered: the box takes text again")
        },
        function() {
            same(chatOf(asker).promptBox.text, "next", "what was typed still there")
            readWas = askerRead().length
            probe.key(app.dashboardPanel, Qt.Key_Return)
            until(function() { return askerRead().slice(readWas).indexOf("next") >= 0 }, "and sent")
        }
    ]
}
