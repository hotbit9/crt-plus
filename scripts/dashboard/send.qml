// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The Dashboard's prompt box: the >_ button on a picked session's card opens
// it; the person's Return sends its text to that session, as a paste of it
// would, then Return, without its pane in front, and without the control
// characters a paste leaves out; to a shell, a command; nothing a script of the
// page makes is sent; the Dashboard closed and opened again, it is as it was
// left, with what was typed in it, under its card, with the keyboard; Esc
// closes it. Then, sent to an AI tool whose details are open (ai-standin.zsh):
// the prompt shows there soon after, as the tool works; the tokens it has read
// grow there as it goes on, with no new pick, and what it says on its way shows
// as Now, not as its answer; and its answer shows once its turn ends, with what
// its transcript writes last a moment later, Now gone. So too for a reply too
// quick to be seen at work, and for a prompt sent before another pane is
// picked, then the tool again, the answer before shown until its own comes.
// Then another AI tool asks a question in its terminal (ai-standin.zsh's
// "asks", its title's mark turning): its card and details say that it needs
// the person, not that it works, its details' Now that it is paused at a
// question, and the window bar's count is the page's; its box, open as the question comes or
// opened after, says to answer it in the terminal and takes nothing, its
// Return sending nothing, nor a send the page did not hold back, what was
// typed kept; answered there, the box takes a prompt again. Asked again with
// the page not told yet (its model held back), the box's Return sends nothing
// either, the box back with what was typed in it, saying so.
// The Dashboard opens on the tab in front, a pane picked (front.qml): All work
// is chosen as it first opens, nothing picked then, and again before the AI
// tool's part, so that the cards are laid out as all the work has them, the
// AI tool's card not under the details. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    function history(l) { return probe.historyOf(session(l)) }
    function times(text, part) { return text.split(part).length - 1 }
    /// Types `text` into the prompt box, as the person does, and presses Return.
    function typeAndSend(text) {
        inPage("const t = document.querySelector('#qp textarea'); t.value = " + JSON.stringify(text) + "; t.dispatchEvent(new Event('input'))")
        probe.keyInDashboard(a, "\r", 36)
    }
    /// The details' last prompt and answer, what the tool says now, and the
    /// tokens read in the turn.
    function turn() {
        return JSON.parse(inPage("const t = document.getElementById('talk'), last = s => { const e = t.querySelector(s); return e ? e.lastChild.textContent : '' }, tok = t.querySelector('.tok b');"
                                 + "return JSON.stringify({ prompt: last('.say.you'), answer: last('.say.ai'), now: last('.now').trim(),"
                                 + "read: tok ? Number(tok.textContent.replace(/\\D/g, '')) : 0 })"))
    }
    readonly property string aiId: "77777777-8888-4999-8aaa-bbbbbbbbbbbb"
    property var ai: null
    property int readWhileWorking: 0
    function working() { return ai.terminal.aiState === "working" }
    function boxOpen() { return inPage("return document.activeElement === document.querySelector('#qp textarea') ? 1 : 0") === "1" }
    function boxText() { return inPage("return document.querySelector('#qp textarea').value") }
    /// Where the box is, against the card of pane `l`: "under" it, or "over"
    /// it with no room under it, as openPrompt puts it.
    function boxBy(l) {
        return inPage("const p = document.getElementById('qp').getBoundingClientRect(), c = " + cardOfPane(l) + ".getBoundingClientRect();"
                      + "return Math.abs(p.top - c.bottom - 10) <= 1 ? 'under' : Math.abs(p.bottom - c.top + 10) <= 1 ? 'over' : JSON.stringify([p.left, p.top, c.left, c.top, c.bottom])")
    }
    property var cardWas
    readonly property string askerId: "77777777-8888-4999-8aaa-cccccccccccc"
    property var asker: null
    property var terminalsBefore
    property int readWas: 0
    /// What the second tool read (ai-standin.zsh's input file).
    function askerRead() { return probe.run("cat ~/.claude/standin-" + askerId + ".input") }
    /// Its question the last thing on its screen (ai-standin.zsh's "asks").
    function asked() { return /Esc to cancel\s*$/.test(asker.terminal.recentText(asker.terminal.screenLines())) }
    /// How the box is: { note, readOnly, sendable, text }.
    function box() {
        return JSON.parse(inPage("const p = document.getElementById('qp'), n = p.querySelector('.askn');"
                                 + "return JSON.stringify({ note: n ? n.textContent : '', readOnly: p.querySelector('textarea').readOnly,"
                                 + "sendable: !p.querySelector('.row button').disabled, text: p.querySelector('textarea').value })"))
    }
    /// The Dashboard's timer that tells the page the model (Dashboard.qml).
    function modelTimer() {
        var r = dash(a).resources
        for (var i = 0; i < r.length; i++)
            if (r[i].interval === 500 && r[i].triggeredOnStart !== undefined) return r[i]
        return null
    }
    /// How many of the page's cards say that they need the person.
    function needingYou() { return Number(inPage("return [...document.querySelectorAll('#groups .n .s')].filter(e => e.textContent === 'Needs you').length")) }
    /// What the card of pane `l` and its details' State row say.
    function stateOf(l) {
        return inPage("const d = [...document.querySelectorAll('#dl dt')].filter(e => e.textContent === 'State')[0];"
                      + "return " + cardOfPane(l) + ".querySelector('.s').textContent + ' / ' + (d ? d.nextElementSibling.textContent : '')")
    }
    /// All work chosen, as the sidebar's All work does, coming from another
    /// view: no pane picked then (Dashboard.showView).
    function allWork() {
        tabsOf(a).showDashboardView("all")
        until(function() { return tabsOf(a).dashboardView === "all" }, "all the work")
    }
    steps: [
        function() { a = app.windows[0]; a.width = 1200; a.height = 700; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it") },
        function() { type(leaves(a, 0)[0], "ARGV0=claude cat\n"); until(function() { return leaves(a, 0)[0].terminal.aiRunning }, "an AI tool in the first") },
        function() {
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && inPage("return " + cardOfPane(leaves(a, 0)[1]) + " ? 1 : 0") === "1" }, "the Dashboard")
        },
        function() { allWork() },
        function() { pause(400) },
        function() {
            same(inPage("return document.getElementById('drawer').classList.contains('open')"), "0", "nothing picked")
            same(inPage("return document.getElementById('qbtn') ? 1 : 0"), "0", "no >_ button with nothing picked")
            click(cardOfPane(leaves(a, 0)[0]))
            until(function() { return inPage("return document.getElementById('qbtn') ? 1 : 0") === "1" }, "picked: its >_ button")
        },
        function() {
            check(/^Send a prompt to /.test(inPage("return document.getElementById('qbtn').title")), "to send a prompt")
            click("document.getElementById('qbtn')")
            until(boxOpen, "the prompt box, with the keyboard")
        },
        function() {
            same(inPage("return document.querySelector('#qp button').disabled"), "1", "nothing to send yet")
            typeAndSend("hello\u001b[31m there\u0007")
            until(function() { return times(history(leaves(a, 0)[0]), "hello[31m there") >= 2 }, "sent to the AI tool, and Return after it: cat says it again")
        },
        function() {
            check(!boxOpen() && inPage("return document.getElementById('qp') ? 1 : 0") === "0", "the box closes")
            same(tabsOf(a).dashboardShown, true, "the Dashboard stays")
            until(function() { return inPage("return document.getElementById('log').textContent").indexOf("Prompt: hello") >= 0
                                     && inPage("return [...document.querySelectorAll('.toast')].map(e => e.textContent).join()").indexOf("Sent to ") === 0 }, "in its log, and said")
        },
        function() {
            // ---- a shell gets a command, a line or two
            click(cardOfPane(leaves(a, 0)[1]))
            until(function() { return /^Send a command to /.test(inPage("return document.getElementById('qbtn') ? document.getElementById('qbtn').title : ''")) }, "the shell picked: a command")
        },
        function() { pause(300) },
        function() { click("document.getElementById('qbtn')"); until(boxOpen, "its box") },
        function() {
            typeAndSend("echo sent-$((40+2))\necho second-$((1+1))")
            until(function() { var h = history(leaves(a, 0)[1]); return h.indexOf("\nsent-42") >= 0 && h.indexOf("\nsecond-2") >= 0 }, "the shell runs both lines")
        },
        function() {
            // ---- what a script of the page makes: its Return, its click
            var made = "const t = document.querySelector('#qp textarea'); t.value = 'echo made-$((2+3))'; t.dispatchEvent(new Event('input'));"
            inPage("document.getElementById('qbtn').click();" + made + "t.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }))")
            inPage("document.getElementById('qbtn').click();" + made + "document.querySelector('#qp button').click()")
            pause(1500)
        },
        function() {
            same(history(leaves(a, 0)[1]).indexOf("made-5"), -1, "nothing a script of the page makes is sent")
            inPage("document.getElementById('qp') && document.getElementById('qp').remove()")
            click("document.getElementById('qbtn')")
            until(boxOpen, "the box again")
        },
        function() {
            // ---- closed with something typed in it, and the window made
            // narrower meanwhile, which moves its card
            inPage("const t = document.querySelector('#qp textarea'); t.value = 'echo kept'; t.dispatchEvent(new Event('input'))")
            cardWas = inPage("return JSON.stringify(" + cardOfPane(leaves(a, 0)[1]) + ".getBoundingClientRect())")
            tabsOf(a).toggleDashboard()
            until(function() { return !dash(a).visible }, "closed, the box open")
        },
        function() { a.width = 1000; pause(400) },
        function() {
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a).shown }, "opened again")
        },
        function() { pause(500) },
        function() {
            check(cardWas !== inPage("return JSON.stringify(" + cardOfPane(leaves(a, 0)[1]) + ".getBoundingClientRect())"), "its card moved")
            check(boxOpen(), "the box as it was left, with the keyboard")
            same(boxText(), "echo kept", "what was typed in it")
            same(inPage("return document.querySelector('#qp button').disabled"), "0", "ready to send")
            check(["under", "over"].indexOf(boxBy(leaves(a, 0)[1])) >= 0, "by its card: " + boxBy(leaves(a, 0)[1]))
            probe.keyInDashboard(a, "s", 1)
            until(function() { return boxText() === "echo kepts" }, "a key typed goes into it")
        },
        function() { a.width = 1200; pause(400) },
        function() {
            probe.keyInDashboard(a, "\u001b", 53)
            until(function() { return inPage("return document.getElementById('qp') ? 1 : 0") === "0" }, "Esc closes it")
        },
        function() {
            same(inPage("return document.getElementById('drawer').classList.contains('open')"), "1", "and only it")
            same(tabsOf(a).currentIndex + " " + tabsOf(a).dashboardShown, "0 true", "nothing else moved")
        },
        function() { allWork() },
        function() {
            // ---- the details of an AI tool, as a prompt is sent to it
            leaves(a, 0)[1].split(Qt.Horizontal)
            until(function() { return leaves(a, 0).length === 3 && ready(a, 0) }, "a third pane")
        },
        function() {
            ai = leaves(a, 0)[2]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 6000 1500\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId
                                      && inPage("return " + cardOfPane(ai) + " ? 1 : 0") === "1" }, "an AI tool in it, its session found")
        },
        function() { pause(400) },
        function() {
            click(cardOfPane(ai))
            until(function() { return /^Send a prompt to /.test(inPage("return document.getElementById('qbtn') ? document.getElementById('qbtn').title : ''")) }, "its details, its >_ button on its card")
        },
        function() { click("document.getElementById('qbtn')"); until(boxOpen, "its box") },
        function() {
            typeAndSend("first question")
            until(function() { return turn().prompt === "first question" }, "the prompt sent, in its details")
        },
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
        function() { click("document.getElementById('qbtn')"); until(boxOpen, "its box again") },
        function() {
            typeAndSend("quick one")
            until(function() { var x = turn(); return x.prompt === "quick one" && x.answer === "Answer 2: quick one" && x.read === 7000 }, "a reply too quick to be seen at work: its prompt, answer and tokens")
        },
        function() { click("document.getElementById('qbtn')"); until(boxOpen, "its box once more") },
        function() {
            typeAndSend("third")
            click(cardOfPane(leaves(a, 0)[1]))
            until(function() { return /^Send a command to /.test(inPage("return document.getElementById('qbtn') ? document.getElementById('qbtn').title : ''")) }, "the shell picked meanwhile")
        },
        function() {
            click(cardOfPane(ai))
            until(function() { return turn().prompt === "third" }, "the AI tool picked again: what was sent")
        },
        function() {
            until(function() { var x = turn(); return /^Step \d+ of 3$/.test(x.now) && x.answer === "Answer 2: quick one" && working() }, "as it works: Now, and the answer before")
        },
        function() {
            until(function() { var x = turn(); return x.answer === "Answer 3: third" && x.read >= 7000 && x.now === "" }, "and its answer once its turn ends, no Now")
        },
        function() {
            // ---- another AI tool, asking a question in its terminal
            // A split makes two panes of the one split, its terminal kept.
            terminalsBefore = leaves(a, 0).map(function(l) { return l.terminal })
            ai.split(Qt.Vertical)
            until(function() { return leaves(a, 0).length === 4 && ready(a, 0) }, "a fourth pane")
        },
        function() {
            asker = leaves(a, 0).filter(function(l) { return terminalsBefore.indexOf(l.terminal) < 0 })[0]
            type(asker, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + askerId + " 8000 300 pictures\n")
            until(function() { return asker.terminal.aiRunning && asker.terminal.aiSession && asker.terminal.aiSession.sessionId === askerId
                                      && inPage("return " + cardOfPane(asker) + " ? 1 : 0") === "1" }, "an AI tool in it, its session found")
        },
        function() { allWork() },
        function() { pause(400) },
        function() {
            probe.run("printf turning > ~/.claude/standin-" + askerId + ".asks")
            click(cardOfPane(asker))
            until(function() { return /^Send a prompt to /.test(inPage("return document.getElementById('qbtn') ? document.getElementById('qbtn').title : ''")) }, "picked: its >_ button")
        },
        function() { click("document.getElementById('qbtn')"); until(boxOpen, "its box") },
        function() {
            type(asker, "asks to run ls\n")
            until(asked, "its question drawn, the box open")
        },
        function() { pause(1200) },
        function() {
            until(function() { return tabsOf(a).agentsWaiting === needingYou() }, "the window bar's count, the page's: " + needingYou())
        },
        function() {
            same(stateOf(asker), "Needs you / Needs you", "its card and its details: it needs you, it does not work")
            same(turn().now, "Claude Code is paused at a question", "its details' Now: paused at a question")
            same(JSON.stringify(box()), JSON.stringify({ note: "Answer Claude Code's question in the terminal first", readOnly: true, sendable: false, text: "" }),
                 "the box says to answer the question in the terminal, and takes nothing")
            readWas = askerRead().length
            typeAndSend("not now")
            pause(600)
        },
        function() {
            same(askerRead().length - readWas, 0, "nothing reaches the tool, its Return neither")
            check(asked(), "the question still waits")
            same(JSON.stringify(box()), JSON.stringify({ note: "Answer Claude Code's question in the terminal first", readOnly: true, sendable: false, text: "not now" }),
                 "the box as it was, what was typed kept")
            // A send the page did not hold back, as from a model read before
            // the question came: the app reads the screen again.
            dash(a).asked({ "do": "send", id: asker.terminal.dashboardId, text: "raced" })
            pause(600)
        },
        function() {
            same(askerRead().length - readWas, 0, "a send that came anyway reaches nothing")
            check(asked(), "the question still waits")
            probe.keyInDashboard(a, "\u001b", 53)
            until(function() { return inPage("return document.getElementById('qp') ? 1 : 0") === "0" }, "Esc closes the box")
        },
        function() { click("document.getElementById('qbtn')"); until(boxOpen, "its box, opened while the question waits") },
        function() {
            same(JSON.stringify(box()), JSON.stringify({ note: "Answer Claude Code's question in the terminal first", readOnly: true, sendable: false, text: "" }),
                 "opened while the question waits: it says so, and takes nothing")
            asker.terminal.sendKeys("1")
            until(function() { return !asked() && box().note === "" }, "answered in the terminal: the question gone, and the note")
        },
        function() {
            same(JSON.stringify(box()), JSON.stringify({ note: "", readOnly: false, sendable: false, text: "" }), "the box takes text again")
            check(stateOf(asker).indexOf("Needs you") < 0, "no longer said to need you: " + stateOf(asker))
            inPage("const t = document.querySelector('#qp textarea'); t.value = 'next'; t.dispatchEvent(new Event('input'))")
            check(box().sendable, "and sends it")
            // ---- a question the page has not been told of yet: its model
            // held back
            modelTimer().running = false
            type(asker, "asks to run ls\n")
            until(asked, "a question again, the page not told")
        },
        function() {
            same(JSON.stringify(box()), JSON.stringify({ note: "", readOnly: false, sendable: true, text: "next" }), "the box as the page last knew it")
            readWas = askerRead().length
            probe.keyInDashboard(a, "\r", 36)
            pause(600)
        },
        function() {
            same(askerRead().length - readWas, 0, "its Return: nothing reaches the tool")
            check(asked(), "the question still waits")
            same(JSON.stringify(box()), JSON.stringify({ note: "Answer Claude Code's question in the terminal first", readOnly: true, sendable: false, text: "next" }),
                 "the box back, what was typed in it, saying to answer the question")
            modelTimer().running = true
            asker.terminal.sendKeys("1")
            until(function() { return !asked() }, "answered")
        },
        function() {
            until(function() { var b = box(); return b.note === "" && !b.readOnly && b.sendable && b.text === "next" }, "the note gone, the box takes text, what was typed kept")
        },
        function() {
            probe.keyInDashboard(a, "\u001b", 53)
            until(function() { return inPage("return document.getElementById('qp') ? 1 : 0") === "0" }, "Esc closes it")
        }
    ]
}
