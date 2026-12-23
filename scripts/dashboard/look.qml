// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The Dashboard's page with work of every kind and state, given to it here
// rather than made in tabs: each kind of pane drawn as what it is, no card
// over another or past what the page scrolls over, each tab's cards inside
// its group, paths that start and end at cards, in All work and a tab's view,
// wide and narrow; a tab too wide drawn at 100%, panned to with a drag, and
// all of it in the window with Command-0; the keyboard's place kept as states
// change; and the zoom: the View menu's keys and the page's buttons, a step
// at a time between 50% and 200%, Control with the wheel and a pinch about
// the pointer, each view its own, and the terminals' text size zoomed by the
// same keys only while the Dashboard is closed; opened again on the tab in
// front (front.qml), all the work here, where the window's tabs are none of the
// work given, and the tab it showed, chosen again, as it was left: at its zoom,
// scrolled where it was, a card where it was moved, also with another card gone
// meanwhile; and each view gone back to where it was left, one not seen yet at
// its home. cocoa only.
//   PICTURES=<folder>   keeps the pages as they were drawn
import QtQuick
DashboardDriver {
    id: t
    property real fontWas
    property var scrolled
    readonly property string pictures: probe.env("PICTURES")
    function node(id, tab, kind, up, name, more) { return Object.assign({ id: id, tab: tab, kind: kind, up: up, name: name, state: "quiet" }, more) }
    function work(states) {
        var s = states || {}
        function st(id, was) { return s[id] || was }
        return {
            tabs: [{ id: "t1", name: "Release 2.1 — ~/src/app", win: 1 }, { id: "t2", name: "iOS app", win: 1 }, { id: "t3", name: "Website", win: 2 }, { id: "t4", name: "Scratch", win: 1 }],
            nodes: [
                node("lead", "t1", "ai", "", "Lead", { tool: "Claude Code", task: "Plan the release and hand out the work", state: st("lead", "working"), session: true }),
                node("prs", "t1", "web", "lead", "Pull requests", { url: "github.com/hotbit9/crt-plus/pulls", state: "working" }),
                node("log", "t1", "editor", "lead", "CHANGELOG.md", { lang: "Markdown" }),
                node("make", "t1", "shell", "lead", "build", { tool: "make", state: st("make", "working"), session: true }),
                node("rev", "t1", "ai", "lead", "Review", { tool: "Codex", task: "Read the change once more", state: "waiting", session: true }),
                node("ios", "t2", "ai", "lead", "iOS app", { tool: "Claude Code", task: "Fix the scroll jump in the session list", state: "working", session: true }),
                node("phone", "t2", "sim", "ios", "iPhone 17 Pro", { app: "CRT Plus", state: "working" }),
                node("ui", "t2", "ai", "ios", "UI tests", { tool: "Codex", session: true }),
                node("list", "t2", "editor", "ios", "SessionList.swift", { lang: "Swift", state: "working" }),
                node("doc", "t3", "ai", "lead", "Website", { tool: "Antigravity CLI", task: "Write the page of the release", state: "done", session: true }),
                node("prev", "t3", "web", "doc", "Preview", { url: "localhost:4000" }),
                node("zsh", "t4", "shell", "", "zsh", { tool: "zsh", session: true })
            ]
        }
    }
    function tellPage(message) { inPage("window.dashboard(" + JSON.stringify(message) + "); return ''") }
    /// Cards over one another or past the sides of what the page scrolls
    /// over, out of their tab's group, and paths that do not run from a card's
    /// bottom to another's top.
    function wrong() {
        return inPage("const r = e => e.getBoundingClientRect(), out = [], cards = [...document.querySelectorAll('#groups .n')], side = r(document.getElementById('room'));"
            + "cards.forEach((x, i) => { const p = r(x); if (p.left < side.left - 1 || p.right > side.right + 1) out.push(x.dataset.id + ' past the side');"
            + "const g = x.closest('.group:not(.focus)'); if (g) { const q = r(g); if (p.left < q.left || p.right > q.right || p.top < q.top || p.bottom > q.bottom) out.push(x.dataset.id + ' out of its group'); }"
            + "cards.slice(i + 1).forEach(y => { const q = r(y); if (p.left < q.right - 1 && q.left < p.right - 1 && p.top < q.bottom - 1 && q.top < p.bottom - 1) out.push(x.dataset.id + ' over ' + y.dataset.id); }); });"
            + "const c = r(document.getElementById('content')), z = c.width / document.getElementById('content').offsetWidth;"
            + "const at = (pt, top) => cards.some(b => { const q = r(b); return Math.abs(pt.x * z + c.left - (q.left + q.width / 2)) < 2 && Math.abs(pt.y * z + c.top - (top ? q.top : q.bottom)) < 2; });"
            + "[...document.querySelectorAll('#wires path')].forEach((p, i) => { if (!at(p.getPointAtLength(0), false) || !at(p.getPointAtLength(p.getTotalLength()), true)) out.push('path ' + i); });"
            + "return out.join('; ')")
    }
    function sideways() { return inPage("const c = document.getElementById('canvas'); return c.scrollWidth > c.clientWidth + 1 ? 1 : 0") }
    /// Whether all of it is in the window: nothing to scroll to either way.
    function inWindow() { return inPage("const c = document.getElementById('canvas'); return c.scrollWidth <= c.clientWidth + 1 && c.scrollHeight <= c.clientHeight + 1 ? 1 : 0") === "1" }
    function scroll() { return JSON.parse(inPage("const c = document.getElementById('canvas'); return JSON.stringify({ x: c.scrollLeft, y: c.scrollTop, most: c.scrollWidth - c.clientWidth })")) }
    /// How far the page scrolls sideways past the last group's right side and
    /// its margin: into nothing.
    function pastTheWork() {
        return inPage("const c = document.getElementById('canvas'), k = document.getElementById('content').getBoundingClientRect();"
                      + "const right = Math.max(...[...document.querySelectorAll('#groups .group')].map(g => g.getBoundingClientRect().right - k.left)) + 28;"
                      + "return Math.max(0, Math.round(c.scrollWidth - Math.max(c.clientWidth, right)))")
    }
    function cards() { return inPage("return [...document.querySelectorAll('#groups .n')].map(e => e.dataset.id + (e.dataset.away ? '~' : '')).join()") }
    /// How far card `id` was moved by hand, "" for not at all.
    function movedOf(id) { return inPage("return " + card(id) + ".style.translate") }
    function crumbText() { return inPage("return document.getElementById('crumb').textContent") }
    /// What was so as the Dashboard closed: its scroll, as JSON, and how far a card was moved.
    property var closedWith
    function picture(name) { if (pictures) check(probe.pictureOfDashboard(a, pictures + "/" + name + ".png"), "a picture: " + name) }
    function widen(w, what) { a.width = w; until(function() { return Number(inPage("return innerWidth")) <= w }, what) }
    function zoomText() { return inPage("return document.getElementById('zfit').textContent") }
    /// What fits all of it in the window: the page's own sum, its cards where
    /// it put them.
    function fitText() {
        return inPage("const c = document.getElementById('canvas'), k = document.getElementById('content');"
                      + "return Math.round(Math.max(.5, Math.min(1, c.clientWidth / k.offsetWidth, c.clientHeight / k.offsetHeight)) * 100) + '%'")
    }
    function buttonsOff() { return inPage("return [document.getElementById('zout').disabled, document.getElementById('zin').disabled].join()") }
    function press(keys, what) { check(probe.shortcut(a, keys), what + " taken") }
    /// Whether the middle of card `id` stays where it was, as `event` comes at
    /// it (a page script making the event, given x and y): to within the
    /// whole pixel a page scrolls by.
    function stillUnder(id, event) {
        return inPage("const e = [...document.querySelectorAll('#groups .n')].filter(e => e.dataset.id === '" + id + "')[0], m = e => { const r = e.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; };"
                      + "const [x, y] = m(e); e.dispatchEvent(" + event + "); const [x2, y2] = m(e); return Math.max(Math.abs(x2 - x), Math.abs(y2 - y)) <= 1 ? 'still' : [x2 - x, y2 - y].join()")
    }
    /// A pinch's gesture event as WebKit gives it, which a page cannot make.
    function gesture(type, scale) {
        return "Object.defineProperties(new Event('" + type + "', { bubbles: true, cancelable: true }), { scale: { value: " + scale + " }, clientX: { value: x }, clientY: { value: y } })"
    }
    steps: [
        function() { a = app.windows[0]; a.width = 1400; a.height = 860; probe.activate(a); until(function() { return ready(a, 0) }, "the shell") },
        function() {
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && dash(a).model.nodes && dash(a).model.nodes.length === 1 && dash(a).model.nodes[0].state === "quiet" }, "the Dashboard, its one shell quiet")
        },
        function() { pause(700) },
        function() {
            picture("one-shell")
            tellPage({ model: work() })
            until(function() { return cards().split(",").length === 12 }, "all the work")
        },
        // the cards that came in, in their place
        function() { pause(1000) },
        function() {
            same(inPage("return [...document.querySelectorAll('#groups .group h3')].map(e => e.textContent).join(' | ')"),
                 "Release 2.1 — ~/src/app5 panes · window 1 | iOS app4 panes · window 1 | Website2 panes · window 2 | Scratch1 pane · window 1", "each tab, its panes, and its window")
            same(inPage("return [...document.querySelectorAll('#groups .n')].map(e => e.className).join()"),
                 "n ai working,n web working,n editor quiet,n shell working,n ai waiting,n ai working,n sim working,n ai quiet,n editor working,n ai done,n web quiet,n shell quiet", "each card as what it is, in its state")
            same(inPage("const one = id => document.querySelector('#groups .n[data-id=\"' + id + '\"]');"
                        + "return [one('prs').querySelector('.url').textContent, one('log').querySelector('.lang').textContent, one('phone').querySelector('.screen').textContent,"
                        + "one('make').querySelector('.glyph').textContent, one('lead').querySelector('.glyph').textContent].join('|')"),
                 "github.com/hotbit9/crt-plus/pulls|Markdown|CRT Plus|>_ make|Claude Code", "a web page's address, a file's language, the app on the phone, the program and the AI tool")
            same(inPage("return [...document.querySelectorAll('#groups .n .s')].map(e => e.textContent).join()"),
                 "Working,In use,Idle,Working,Needs you,Working,Quiet,Being edited,Done,Idle,Quiet", "each state in words; a phone has none")
            same(wrong(), "", "all the work wide: every card and path in its place")
            same(sideways(), "0", "no scrolling sideways")
            picture("all-wide")
            tellPage({ view: "t1" })
            pause(1200)
        },
        function() {
            same(cards(), "you,lead,prs,log,make,rev,ios~,doc~", "a tab: the person, its tree, what it opened in other tabs")
            same(inPage("return [...document.querySelectorAll('#wires path')].map(e => e.getAttribute('class')).sort().join()"),
                 "wire,wire ask,wire cross,wire live,wire live,wire live,wire live cross", "a path to each, moving to those at work")
            same(wrong(), "", "the tab wide: every card and path in its place")
            same(sideways(), "0", "no scrolling sideways")
            picture("tab-wide")
            tellPage({ view: "t2" })
            pause(1200)
        },
        function() {
            same(cards(), "lead~,ios,phone,ui,list", "another: what opened it, in its own tab")
            same(inPage("return document.querySelector('#groups .n.away .tabname').textContent"), "in Release 2.1 — ~/src/app", "with that tab's name")
            same(wrong(), "", "every card and path in its place")
            widen(620, "narrow")
        },
        function() { pause(800) },
        function() {
            same(wrong(), "", "the tab narrow: every card and path in its place")
            same(sideways(), "0", "no scrolling sideways")
            picture("tab-narrow")
            tellPage({ view: "t1" })
            pause(1200)
        },
        function() {
            same(zoomText(), "100%", "a tab too wide drawn at 100%")
            same(inPage("return document.querySelector('#groups .n.ai').getBoundingClientRect().width"), "200", "its cards as big as they are made")
            same(wrong(), "", "and every card and path in its place")
            same(sideways(), "1", "reached by scrolling sideways")
            scrolled = scroll()
            check(Math.abs(scrolled.x - scrolled.most / 2) <= 1, "from its middle")
            picture("tab-narrow-100")
            // a drag where no card is, at the top left
            var at = JSON.parse(inPage("const r = document.getElementById('canvas').getBoundingClientRect(); return JSON.stringify([r.left + 12, r.top + 8])"))
            probe.dragDashboard(a, at[0], at[1], -60, 0)
            until(function() { return Math.abs(scroll().x - Math.min(scrolled.x + 60, scrolled.most)) <= 1 }, "panned with a drag where no card is")
        },
        function() {
            same(scroll().y, scrolled.y, "only sideways")
            same(a.paneActions.actualPageSizeAction.text, "Zoom to Fit", "Command-0 fits it")
            press(a.paneActions.actualPageSizeAction.shortcut, "Command-0")
            pause(600)
        },
        function() {
            same(zoomText(), fitText(), "all of it in the window")
            check(inWindow(), "nothing to scroll to")
            same(wrong(), "", "and every card and path in its place")
            picture("tab-narrow-fit")
            tellPage({ view: "all" })
            pause(1200)
        },
        function() {
            same(wrong(), "", "all the work narrow: every card and path in its place")
            same(pastTheWork(), "0", "a tab wider than the page is reached by scrolling it sideways, and no further")
            picture("all-narrow")
            widen(1400, "wide again")
        },
        function() { pause(500) },
        function() {
            // ---- the keyboard
            inPage("document.querySelector('#groups .n[data-id=\"ui\"]').focus(); return ''")
            tellPage({ model: work({ lead: "quiet", make: "quiet" }) })
            until(function() { return inPage("return document.querySelectorAll('#groups .n.working').length") === "4" }, "two at rest")
        },
        function() {
            same(inPage("return document.activeElement.dataset.id"), "ui", "the keyboard's place kept")
            same(wrong(), "", "and every card and path in its place")
            // ---- zoom, in a window not as tall as all the work
            a.height = 560
            until(function() { return Number(inPage("return innerHeight")) <= 560 }, "a shorter window")
        },
        function() {
            fontWas = app.appSettings.fontScaling
            same(zoomText(), "100%", "all the work at 100%")
            same(inPage("return ['zout', 'zfit', 'zin'].map(i => document.getElementById(i).getAttribute('aria-label')).join('|')"),
                 "Zoom out|Fit to window, zoom 100%|Zoom in", "the zoom's buttons named for VoiceOver")
            press(a.paneActions.zoomIn.shortcut, "Zoom In's keys")
            until(function() { return zoomText() === "110%" }, "a step in")
        },
        function() {
            press("Meta+=", "Command-=")
            until(function() { return zoomText() === "125%" }, "Command-=: another")
        },
        function() {
            press(a.paneActions.zoomOut.shortcut, "Zoom Out's keys")
            until(function() { return zoomText() === "110%" }, "a step out")
        },
        function() {
            same(app.appSettings.fontScaling, fontWas, "the terminals' text size left alone")
            for (var i = 0; i < 12; i++) press(a.paneActions.zoomIn.shortcut, "Zoom In's keys")
            until(function() { return zoomText() === "200%" }, "no further in than 200%")
        },
        function() { pause(300) },
        function() {
            same(buttonsOff(), "false,true", "+ off there")
            same(wrong(), "", "every card and path in its place at 200%")
            picture("all-200")
            for (var i = 0; i < 12; i++) press(a.paneActions.zoomOut.shortcut, "Zoom Out's keys")
            until(function() { return zoomText() === "50%" }, "no further out than 50%")
        },
        function() { pause(300) },
        function() {
            same(buttonsOff(), "true,false", "− off there")
            same(wrong(), "", "every card and path in its place at 50%")
            check(inWindow(), "nothing to scroll to")
            picture("all-50")
            click("document.getElementById('zin')")
            until(function() { return zoomText() === "67%" }, "+: a step in")
        },
        function() {
            click("document.getElementById('zfit')")
            pause(600)
        },
        function() {
            same(zoomText(), fitText(), "the percentage: all of it in the window")
            check(zoomText() !== "100%" && inWindow(), "smaller than 100%, nothing to scroll to")
            same(inPage("return document.getElementById('zfit').getAttribute('aria-label')"), "Fit to window, zoom " + zoomText(), "the percentage named with its zoom")
            for (var i = 0; i < 2; i++) press(a.paneActions.zoomIn.shortcut, "Zoom In's keys")
            until(function() { return zoomText() === "100%" }, "100% again")
        },
        function() { pause(300) },
        function() {
            same(stillUnder("lead", "new WheelEvent('wheel', { bubbles: true, cancelable: true, ctrlKey: true, deltaY: -25, clientX: x, clientY: y })"), "still",
                 "Control with the wheel: the card under the pointer stays there")
            same(zoomText(), "128%", "zoomed in by it")
            same(stillUnder("lead", "new WheelEvent('wheel', { bubbles: true, cancelable: true, deltaY: -25, clientX: x, clientY: y })"), "still", "the wheel alone does not zoom")
            same(zoomText(), "128%", "nor changes the zoom")
            inPage("const e = [...document.querySelectorAll('#groups .n')].filter(e => e.dataset.id === 'lead')[0], r = e.getBoundingClientRect(), x = r.left + r.width / 2, y = r.top + r.height / 2;"
                   + "e.dispatchEvent(" + gesture("gesturestart", 1) + "); return ''")
            same(stillUnder("lead", gesture("gesturechange", 1.25)), "still", "a pinch: the card under the pointer stays there")
            same(zoomText(), "161%", "zoomed in as far as the fingers went")
            inPage("const x = 0, y = 0; document.getElementById('canvas').dispatchEvent(" + gesture("gestureend", 1.25) + "); return ''")
            // a view's own zoom
            click("document.getElementById('zout')")
            until(function() { return zoomText() === "150%" }, "−: a step out")
        },
        function() {
            tellPage({ view: "t2" })
            pause(1200)
        },
        function() {
            same(zoomText(), "100%", "a tab never zoomed at 100%")
            tellPage({ view: "all" })
            pause(1200)
        },
        function() {
            same(zoomText(), "150%", "all the work at its own zoom again")
            same(wrong(), "", "every card and path in its place")
            // ---- closed and opened again as it was left: a tab's view at its
            // zoom, scrolled where it was, a card where it was moved
            tellPage({ view: "t1" })
            pause(1200)
        },
        function() {
            for (var i = 0; i < 12; i++) press(a.paneActions.zoomIn.shortcut, "Zoom In's keys")
            until(function() { return zoomText() === "200%" }, "the tab at 200%")
        },
        function() { pause(300) },
        function() {
            scrolled = scroll()
            var at = JSON.parse(inPage("const r = document.getElementById('canvas').getBoundingClientRect(); return JSON.stringify([r.left + 12, r.top + 8])"))
            probe.dragDashboard(a, at[0], at[1], -60, -200)
            until(function() { return scroll().y > scrolled.y && scroll().x > scrolled.x }, "panned with a drag")
        },
        function() {
            var at = middleOf(card("make"))
            probe.dragDashboard(a, at[0], at[1], 0, 30)
            until(function() { return movedOf("make") !== "" }, "a card moved with a drag")
        },
        function() { pause(300) },
        function() {
            closedWith = { scroll: JSON.stringify(scroll()), make: movedOf("make") }
            same(wrong(), "", "every card and path in its place")
            tabsOf(a).toggleDashboard()
            until(function() { return !dash(a).shown }, "the Dashboard closed")
        },
        function() {
            same(a.paneActions.actualPageSizeAction.text, "Actual Page Size", "Command-0 a page's again")
            check(!a.paneActions.actualPageSizeAction.enabled, "and off with a terminal focused")
            check(!probe.shortcut(a, "Meta+="), "Command-= nothing in a terminal")
            same(app.appSettings.fontScaling, fontWas, "the text size left alone")
            press(a.paneActions.zoomIn.shortcut, "Zoom In's keys")
            check(Math.abs(app.appSettings.fontScaling - fontWas - .05) < 1e-6, "the terminals' text bigger")
            press(a.paneActions.zoomOut.shortcut, "Zoom Out's keys")
            check(Math.abs(app.appSettings.fontScaling - fontWas) < 1e-6, "and back")
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a).shown }, "the Dashboard open again")
        },
        function() { pause(600) },
        function() {
            same(crumbText(), "All work", "on the tab in front, none of the work given: all the work")
            same(zoomText(), "150%", "at its own zoom")
            tellPage({ view: "t1" })
            pause(1200)
        },
        function() {
            check(crumbText().indexOf("Release 2.1") >= 0, "the tab it was left on, chosen: " + crumbText())
            same(zoomText(), "200%", "at its zoom")
            same(JSON.stringify(scroll()), closedWith.scroll, "scrolled where it was")
            same(movedOf("make"), closedWith.make, "the card where it was moved")
            same(wrong(), "", "every card and path in its place")
            tabsOf(a).toggleDashboard()
            until(function() { return !dash(a).shown }, "the Dashboard closed")
        },
        function() {
            // a card gone while it is closed
            var w = work()
            w.nodes = w.nodes.filter(function(n) { return n.id !== "make" })
            tellPage({ model: w })
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a).shown }, "the Dashboard open again")
        },
        function() { pause(600) },
        function() {
            same(crumbText(), "All work", "on all the work again")
            tellPage({ view: "t1" })
            pause(1200)
        },
        function() {
            same(cards(), "you,lead,prs,log,rev,ios~,doc~", "the card gone, the others there")
            check(crumbText().indexOf("Release 2.1") >= 0, "the tab it was left on, chosen: " + crumbText())
            same(zoomText(), "200%", "at its zoom")
            same(JSON.stringify(scroll()), closedWith.scroll, "scrolled where it was")
            same(wrong(), "", "every card and path in its place")
            tellPage({ view: "all" })
            pause(1200)
        },
        function() {
            same(zoomText(), "150%", "all the work at its own zoom still")
            // ---- each view where it was left, as the person goes from one
            // to another; one not seen yet at its home
            scrolled = scroll()
            var at = JSON.parse(inPage("const r = document.getElementById('canvas').getBoundingClientRect(); return JSON.stringify([r.left + 12, r.top + 8])"))
            probe.dragDashboard(a, at[0], at[1], -40, -80)
            until(function() { var now = scroll(); return now.x !== scrolled.x && now.y !== scrolled.y }, "all the work panned")
        },
        function() {
            scrolled = scroll()
            tellPage({ view: "t3" })
            pause(1200)
        },
        function() {
            var home = scroll()
            check(home.y === 0 && Math.abs(home.x - home.most / 2) <= 1, "a view not seen yet at its home: " + JSON.stringify(home))
            tellPage({ view: "t1" })
            pause(1200)
        },
        function() {
            same(zoomText(), "200%", "the tab at its zoom")
            same(JSON.stringify(scroll()), closedWith.scroll, "where it was left")
            same(wrong(), "", "every card and path in its place")
            tellPage({ view: "all" })
            pause(1200)
        },
        function() {
            same(zoomText(), "150%", "all the work at its zoom")
            same(JSON.stringify(scroll()), JSON.stringify(scrolled), "where it was left")
            same(wrong(), "", "every card and path in its place")
        }
    ]
}
