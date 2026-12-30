// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What the round button on a terminal's card offers while the pointer rests on
// it, or right-clicked: Open Terminal, the window a click opens, and Open Command,
// a box that sends that pane a prompt while that window stays on another. The offer goes once the pointer has
// left both, not on the way from the one to the other; also while that window
// has the keyboard. The box
// is clear of that window; the person's Return sends what is in it, once, and
// nothing a script of the page makes does; Esc closes the choices, then the
// box. A question waiting in the pane's terminal keeps it from sending, what
// was typed kept, also one the page was not told of yet; and a prompt for a
// tool that has ended is not given to the shell under it. With no daemon.
// cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "77777777-8888-4999-8aaa-bbbbbbbbbbbb"
    readonly property string askerId: "77777777-8888-4999-8aaa-cccccccccccc"
    property var ai: null
    property var asker: null
    property int readWas: 0
    readonly property string pictures: probe.env("PICTURES")
    readonly property string button: "document.getElementById('qbtn')"

    /// The window's Chat View, on pane `l`; null until it is there.
    function chatOf(l) {
        var p = app.dashboardPanel, v = l.terminal.repliesView
        return p && p.visible && p.terminal === l.terminal && p.chatShown && v && v.opacity === 1 ? v : null
    }
    /// Its question the last thing on its screen (ai-standin.zsh's "asks").
    function asked() { return /Esc to cancel\s*$/.test(asker.terminal.recentText(asker.terminal.screenLines())) }
    /// The card of pane `l` clicked, and its details and its >_ button waited
    /// for.
    function pick(l, what) {
        probe.activate(a)
        click(cardOfPane(l))
        until(function() {
            return inPage("return document.getElementById('qbtn') ? document.getElementById('drawer').dataset.id : ''") === l.terminal.dashboardId
        }, what)
    }

    /// What tool `id` read (ai-standin.zsh's input file).
    function read(id) { return probe.run("cat ~/.claude/standin-" + id + ".input") }
    function choices() { return inPage("return [...document.querySelectorAll('.choices button')].map(b => b.textContent).join()") }
    function choice(i) { return "document.querySelectorAll('.choices button')[" + i + "]" }
    /// The box: what it holds and says, whether it may send.
    function box() {
        return inPage("const p = document.getElementById('qp'); if (!p) return ''; const n = p.querySelector('.askn');"
                      + "return [p.querySelector('textarea').value, n ? n.textContent : '', p.querySelector('.row button').disabled ? 'held' : 'ready'].join('|')")
    }
    function write(text) { inPage("const t = document.querySelector('#qp textarea'); t.value = " + JSON.stringify(text) + "; t.dispatchEvent(new Event('input')); return 1") }
    function over(js) { var at = middleOf(js); probe.hoverDashboard(a, at[0], at[1]) }
    /// The window to the bottom left, where it stays for its pane.
    function aside() { var p = app.dashboardPanel; p.x = a.x + 20; p.y = a.y + a.height - 120 }
    /// The choice marked under the pointer.
    function marked() { return inPage("return [...document.querySelectorAll('.choices button')].filter(b => getComputedStyle(b).backgroundColor === 'rgb(37, 99, 184)').map(b => b.textContent).join()") }
    function offered(then) { until(function() { return choices() === "Open Terminal,Open Command" }, then) }

    function zoomNow() { return inPage("return document.getElementById('zpct').textContent") }
    property string zoomWas: ""
    property point pinchAt
    steps: [
        function() { a = app.windows[0]; a.width = 1200; a.height = 700; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it") },
        function() {
            ai = leaves(a, 0)[0]
            asker = leaves(a, 0)[1]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 6000 1500 pictures\n")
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
        function() { pick(asker, "one picked") },
        function() { pause(600) },
        function() { click(button); until(function() { return !!chatOf(asker) }, "a click: the window on it, nothing offered") },
        // Off the cards: no pointer is on what it covers.
        function() { same(choices(), "", "none"); aside(); probe.activate(a); pick(ai, "the other picked") },
        function() { pause(600) },
        // ---- the pointer on it
        function() { over(button); pause(1500) },
        function() { same(choices(), "", "the pointer on it: nothing offered at once"); offered("offered once it rests there") },
        function() { if (pictures) probe.pictureOfDashboard(a, pictures + "/command-choices.png"); over("document.getElementById('crumb')"); pause(100) },
        function() { over(choice(1)); pause(500) },
        function() {
            same(choices(), "Open Terminal,Open Command", "on the way to it: still there")
            same(marked(), "Open Command", "the one under the pointer marked")
            over("document.getElementById('crumb')")
            until(function() { return choices() === "" }, "the pointer gone: it goes")
        },
        function() { over(button); offered("and again") },
        // Straight on to a button that is there already.
        function() { over("document.querySelector('.wbtn')"); until(function() { return inPage("const c = document.querySelector('.choices'); return c ? c.dataset.id : ''") === asker.terminal.dashboardId }, "on another card's button: that one's") },
        function() { over(button); until(function() { return inPage("const c = document.querySelector('.choices'); return c ? c.dataset.id : ''") === ai.terminal.dashboardId }, "and back") },
        function() {
            check(chatOf(asker) && !chatOf(ai), "and no window opened")
            same(inPage("return document.getElementById('drawer').classList.contains('open')"), "1", "its details stay")
            click(choice(1))
            until(function() { return /^\|.*\|held$/.test(box()) }, "Open Command: the box, nothing to send")
        },
        function() { pause(300) },
        function() {
            check(!!chatOf(asker), "the window stays on the other")
            same(inPage("return document.activeElement === document.querySelector('#qp textarea') ? 1 : 0"), "1", "the box has the keyboard")
            var p = app.dashboardPanel, at = dash(a).mapFromGlobal(p.x, p.y), r = JSON.parse(inPage("const r = document.getElementById('qp').getBoundingClientRect(); return JSON.stringify([r.left, r.top, r.right, r.bottom])"))
            check(r[2] <= at.x || r[0] >= at.x + p.width || r[3] <= at.y || r[1] >= at.y + p.height, "clear of the window: " + r.map(Math.round) + " / " + [at.x, at.y, p.width, p.height].map(Math.round))
            write("quick one")
            check(/^quick one\|.*\|ready$/.test(box()), "ready to send: " + box())
            if (pictures) probe.pictureOfDashboard(a, pictures + "/command-box.png")
            probe.keyInDashboard(a, "x", 7)
            check(!app.dashboardPanel.active, "a key typed in the box leaves the window as it is")
            readWas = read(aiId).length
            inPage("document.querySelector('#qp .row button').click(); return 1")
            pause(700)
        },
        function() {
            same(read(aiId).length - readWas, 0, "a click a script of the page makes sends nothing")
            click(button)
            until(function() { return !!chatOf(ai) }, "a click on the button still opens the window on it")
        },
        // ---- on a card not picked, the window having the keyboard
        function() { until(function() { return !!chatOf(ai) }, "still") },
        function() { aside(); probe.activate(app.dashboardPanel); pause(400) },
        function() { over(cardOfPane(asker)); pause(200) },
        function() { over("[...document.querySelectorAll('.qbtn')].find(b => b.dataset.id === '" + asker.terminal.dashboardId + "')"); offered("over another card's button: offered") },
        function() { same(marked(), "", "none marked yet"); over(choice(0)); until(function() { return marked() === "Open Terminal" }, "the pointer on the first: marked") },
        function() { over(choice(1)); until(function() { return marked() === "Open Command" }, "on the second: that one alone"); if (pictures) probe.pictureOfDashboard(a, pictures + "/command-marked.png") },
        function() { var at = middleOf(choice(1)); probe.clickDashboardBehind(a, at[0], at[1]); until(function() { return /^\|.*\|held$/.test(box()) }, "one click: its box") },
        function() { same(inPage("return document.getElementById('drawer').dataset.id"), asker.terminal.dashboardId, "its card picked"); check(!!chatOf(ai), "the window stays"); probe.activate(a); pick(asker, "it") },
        function() { pause(400) },
        function() { over("document.getElementById('crumb')"); pause(400) },
        function() { over(button); offered("offered") },
        function() { click(choice(0)); until(function() { return !!chatOf(asker) }, "Open Terminal: the window on it") },
        function() { probe.activate(a); pick(ai, "and the first picked") },
        function() { pause(600) },
        function() { over("document.getElementById('crumb')"); pause(400) },
        function() { over(button); offered("offered") },
        function() { click(choice(1)); until(function() { return /^\|.*\|held$/.test(box()) }, "its box") },
        function() { same(choices(), "", "the offer gone"); write("quick two"); readWas = read(aiId).length; probe.keyInDashboard(a, "\r", 36); until(function() { return read(aiId).slice(readWas).indexOf("quick two") >= 0 }, "Return sends it") },
        function() { until(function() { return inPage("return document.getElementById('log').textContent").indexOf("Prompt sent") >= 0 }, "Recent: Prompt sent"); same(read(aiId).slice(readWas).split("quick two").length - 1, 1, "sent once"); same(box(), "", "the box gone"); check(!!chatOf(asker), "the window still on the other") },
        // ---- typed over the page with no box there: into the window
        function() { probe.activate(a); pause(300) },
        function() {
            chatOf(asker).promptBox.text = ""
            probe.keyInDashboard(a, "\uf702", 123)
            check(!app.dashboardPanel.active, "an arrow stays the page's")
            probe.keyInDashboard(a, "h", 4); probe.keyInDashboard(a, "i", 34)
            probe.keyInDashboard(a, " ", 49); probe.keyInDashboard(a, "y", 16)
            same(chatOf(asker).promptBox.text, "", "kept until the window has the keyboard")
            // The Mac's doing, for an app in front.
            probe.activate(app.dashboardPanel)
            until(function() { return app.dashboardPanel.active && chatOf(asker).promptBox.text === "hi y" }, "letters, and a space after them: in the window's prompt box, which has the keyboard")
        },
        function() { chatOf(asker).promptBox.text = ""; probe.activate(a); pause(300) },
        // ---- Esc
        function() { var at = middleOf(button); probe.contextClickDashboard(a, at[0], at[1], false); until(function() { return choices() !== "" }, "a right click: offered") },
        function() { probe.keyInDashboard(a, "\u001b", 53); until(function() { return choices() === "" }, "Esc closes it"); same(inPage("return document.getElementById('drawer').classList.contains('open')"), "1", "not the details") },
        // ---- the cards laid out again
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) && inPage("return document.querySelectorAll('#groups .n').length") === "3" }, "another tab") },
        function() { pause(800) },
        function() { pick(ai, "the first again") },
        function() { pause(1500) },
        function() { over("document.getElementById('crumb')"); pause(400) },
        function() { over(button); offered("offered") },
        function() {
            // The Mac tells the page of its real pointer, elsewhere, as they are.
            inPage("window.deaf = e => e.stopImmediatePropagation(); for (const w of ['pointerover', 'pointerleave']) addEventListener(w, deaf, true);"
                   + "document.querySelector('#groups .n').dataset.was = 1; return 1")
            tabsOf(a).closeTab(1)
            until(function() { return inPage("return [...document.querySelectorAll('#groups .n')].some(e => e.dataset.was) ? 0 : document.querySelectorAll('#groups .n').length") === "2" }, "that tab closed: the cards made again")
        },
        function() { pause(600) },
        function() { same(choices(), "Open Terminal,Open Command", "still offered"); inPage("for (const w of ['pointerover', 'pointerleave']) removeEventListener(w, deaf, true); return 1"); over("document.getElementById('crumb')"); until(function() { return choices() === "" }, "until the pointer goes") },
        // ---- a question in its terminal
        function() { pick(asker, "the other") },
        function() { pause(600) },
        function() { over("document.getElementById('crumb')"); pause(400) },
        function() { over(button); offered("offered") },
        function() { click(choice(1)); until(function() { return /^\|.*\|held$/.test(box()) }, "its box") },
        function() { write("kept"); probe.run("printf turning > ~/.claude/standin-" + askerId + ".asks"); type(asker, "asks to run ls\n"); until(function() { return asked() && box().indexOf("kept|Answer ") === 0 }, "a question comes: the box says to answer it") },
        function() { readWas = read(askerId).length; probe.keyInDashboard(a, "\r", 36); pause(700) },
        function() {
            same(read(askerId).length - readWas, 0, "Return sends nothing")
            check(/^kept\|.*\|held$/.test(box()) && asked(), "the question still waits, what was typed kept: " + box())
            asker.terminal.sendKeys("1")
            until(function() { return !asked() && /^kept\|.*\|ready$/.test(box()) }, "answered: it may send again")
        },
        // ---- its tool ended, the page not told yet
        function() {
            asker.terminal.sendKeys("\u0003")
            pause(1500)
        },
        function() {
            check(!asker.terminal.aiRunningNow(), "its tool ended")
            dash(a).asked({ "do": "send", id: asker.terminal.dashboardId, text: "echo not-run", ai: true })
            pause(900)
        },
        function() {
            check(asker.terminal.recentText(asker.terminal.screenLines()).indexOf("not-run") < 0, "its prompt is not given to the shell")
            // ---- a pinch on the page while the window has the keyboard
            dash(a).openBeside(a, asker)
            until(function() { return app.dashboardPanel.visible && app.dashboardPanel.leaf === asker }, "the window on a pane")
        },
        function() { pause(700) },
        function() {
            var p = app.dashboardPanel
            probe.activate(p)
            zoomWas = zoomNow()
            pinchAt = dash(a).mapFromGlobal(p.x + p.width / 2, p.y + p.height / 2)
            probe.pinchDashboard(a, pinchAt.x, pinchAt.y, .2)
            pause(500)
        },
        function() {
            var p = app.dashboardPanel, c = dash(a).mapFromGlobal(p.x, p.y)
            same(zoomNow(), zoomWas, "a pinch over the window is not the page's")
            // A place of the canvas the window does not cover.
            c = JSON.parse(inPage("for (let x = 20; x < innerWidth; x += 20) for (let y = innerHeight - 20; y > 0; y -= 20) if ((x < " + (c.x - 20) + " || x > " + (c.x + p.width + 20) + " || y < " + (c.y - 40) + " || y > " + (c.y + p.height + 20) + ") && document.elementFromPoint(x, y).closest('#canvas')) return JSON.stringify([x, y])"))
            probe.pinchDashboard(a, c[0], c[1], .2)
            until(function() { return parseInt(zoomNow()) > parseInt(zoomWas) }, "a pinch beside it zooms the page: " + zoomWas)
        }
    ]
}
