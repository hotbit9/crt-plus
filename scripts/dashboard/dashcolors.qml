// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The Dashboard's cards, each in its pane's profile's colors: three panes on
// three profiles, one of them light, each card in its own; a pane's profile
// changed, its card alone drawn again, in the new colors, where it was moved;
// zoomed, and closed and opened again, still so; the group of the tab in front
// edged as its card in the sidebar, following the tab, its focused pane and
// the width in Settings; every built-in profile's
// text at 4.5:1 or more in every state, worked out and as the page draws it;
// colors that are not "#rrggbb" left out; work given to the page with no
// colors drawn as before. cocoa only.
//   PICTURES=<folder>   keeps the page with made-up work, before and after
import QtQuick
DashboardDriver {
    id: t
    readonly property string pictures: probe.env("PICTURES")
    property var panes: []
    property var built: []
    property int nodeCount: 0
    property var byName: ({})
    function picture(name) { if (pictures) check(probe.pictureOfDashboard(a, pictures + "/" + name + ".png"), "a picture: " + name) }
    function tellPage(message) { inPage("window.dashboard(" + JSON.stringify(message) + "); return ''") }
    function profile(name) {
        var list = app.appSettings.profilesList
        for (var i = 0; i < list.count; i++) if (list.get(i).text === name) return list.get(i).obj_string
        check(false, "a built-in profile " + name)
        return ""
    }
    function idOf(leaf) { return tabsOf(a).dashboardIdOf(leaf) }
    function cardVar(id, name) {
        return inPage("const e = document.querySelector('#groups .n[data-id=\"" + id + "\"]'); return e ? e.style.getPropertyValue('" + name + "') : 'none'")
    }
    function cards() { return inPage("return [...document.querySelectorAll('#groups .n:not(.you)')].map(e => e.dataset.id + (e.classList.contains('prof') ? '+' : '')).join()") }
    // WCAG contrast, here and in the page.
    function lum(c) { function l(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4) } return 0.2126 * l(c.r) + 0.7152 * l(c.g) + 0.0722 * l(c.b) }
    function ratio(a, b) { var x = lum(a), y = lum(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05) }
    function hexColor(h) { return Qt.rgba(parseInt(h.substr(1, 2), 16) / 255, parseInt(h.substr(3, 2), 16) / 255, parseInt(h.substr(5, 2), 16) / 255, 1) }
    function rgbColor(s) { var p = s.split(","); return Qt.rgba(p[0] / 255, p[1] / 255, p[2] / 255, 1) }
    /// Text in the page that stands under 4.5:1 on what is under it.
    readonly property string pageContrast: "const rgb = s => s.match(/[\\d.]+/g).slice(0, 3).map(Number), lin = v => (v /= 255) <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4),"
        + "lum = c => 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2]), ratio = (a, b) => { const x = lum(a), y = lum(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05); };"
        + "const out = []; let n = 0; for (const card of document.querySelectorAll('#groups .n.prof')) { const under = rgb(getComputedStyle(card).backgroundColor);"
        + "for (const part of card.querySelectorAll('.t,.m,.glyph,.s,.tabname,.url,.lang')) { const own = getComputedStyle(part).backgroundColor, on = /rgba\\(0, 0, 0, 0\\)|transparent/.test(own) ? under : rgb(own);"
        + "const r = ratio(rgb(getComputedStyle(part).color), on); n++; if (r < 4.49) out.push(card.dataset.id + ' ' + part.className + ' ' + r.toFixed(2)); } }"
        + "return n + ' ' + out.join('; ')"
    /// Made-up work for the page, each tab's cards in a profile's colors
    /// (`colors` by tab, none for the page's own).
    function work(colors) {
        function node(id, tab, kind, up, name, more) {
            var n = Object.assign({ id: id, tab: tab, kind: kind, up: up, name: name, state: "quiet" }, more)
            if (colors[tab]) n.colors = dash(a)._colorsOf(colors[tab].bg, colors[tab].fg, n.state)
            return n
        }
        return {
            tabs: [{ id: "t1", name: "Release 2.1 — ~/src/app", win: 1 }, { id: "t2", name: "iOS app", win: 1 }, { id: "t3", name: "Website", win: 2 }, { id: "t4", name: "Scratch", win: 1 }],
            nodes: [
                node("lead", "t1", "ai", "", "Lead", { tool: "Claude Code", task: "Plan the release and hand out the work", state: "working", session: true }),
                node("prs", "t1", "web", "lead", "Pull requests", { url: "github.com/hotbit9/crt-plus/pulls", state: "working" }),
                node("log", "t1", "editor", "lead", "CHANGELOG.md", { lang: "Markdown" }),
                node("make", "t1", "shell", "lead", "build", { tool: "make", state: "working", session: true }),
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
    /// The groups' borders that stand out: the tab's id, color and width.
    function edges() {
        return inPage("return [...document.querySelectorAll('#groups .group.front')].map(g => g.dataset.tab + ' ' + g.style.getPropertyValue('--edge') + ' ' + getComputedStyle(g).borderColor + ' ' + g.style.getPropertyValue('--edge-more')).join()")
    }
    function edgeOf(row, leaf, more) {
        var c = leaf.paneProfileSettings.fontColor, d = dash(a)
        return tabsOf(a).tabIdAt(row) + " " + d._hex(c) + " rgb(" + d._rgb(c).split(",").join(", ") + ") " + more + "px"
    }
    // A profile's colors as a pane draws them.
    function colorsOf(name) {
        var ps = panes[2].paneProfileSettings
        ps.loadFromString(profile(name))
        // Copies: a color read from a property follows it.
        function copy(c) { return Qt.rgba(c.r, c.g, c.b, 1) }
        return { bg: copy(ps.backgroundColor), fg: copy(ps.fontColor) }
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1400; a.height = 860; probe.activate(a); until(function() { return ready(a, 0) }, "the shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "two panes") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a second tab") },
        function() {
            panes = [leaves(a, 0)[0], leaves(a, 0)[1], leaves(a, 1)[0]]
            check(panes.every(function(l) { return !!l.paneProfileSettings }), "each pane a profile of its own")
            panes[0].paneProfileSettings.loadFromString(profile("CRT Plus"))
            panes[1].paneProfileSettings.loadFromString(profile("E-Ink"))
            panes[2].paneProfileSettings.loadFromString(profile("Amber"))
            check(lum(panes[1].paneProfileSettings.backgroundColor) > 0.5, "E-Ink: a light profile")
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && dash(a).model.nodes && dash(a).model.nodes.length === 3 }, "the Dashboard, three panes")
        },
        function() { dash(a).showView("all"); until(function() { return dash(a).model.nodes.every(function(n) { return n.state === "quiet" }) }, "the shells quiet") },
        function() { pause(900) },
        // ---- each card in its own pane's colors
        function() {
            var d = dash(a)
            same(cards().split(",").sort().join(), panes.map(function(l) { return idOf(l) + "+" }).sort().join(), "three cards, each painted")
            for (var i = 0; i < 3; i++) {
                var ps = panes[i].paneProfileSettings
                same(cardVar(idOf(panes[i]), "--pbg"), d._hex(ps.backgroundColor), "pane " + i + ": its card in its profile's background")
                check(ratio(hexColor(cardVar(idOf(panes[i]), "--pfg")), ps.backgroundColor) >= 4.5, "pane " + i + ": its text readable on it")
            }
            same(d.model.nodes.filter(function(n) { return n.profile !== undefined }).length, 0, "no profile itself in the page's model")
            same(inPage(pageContrast).replace(/^\d+ /, ""), "", "all of their text readable as drawn")
            inPage("window.before = [...document.querySelectorAll('#groups .n:not(.you)')]; const e = document.querySelector('#groups .n[data-id=\"" + idOf(panes[0]) + "\"]'); e.style.translate = '30px 20px'; return ''")
            // ---- a pane's profile changed: its card alone, where it was
            panes[0].paneProfileSettings.loadFromString(profile("Cupertino Color"))
            pause(1300)
        },
        function() {
            var d = dash(a), id = idOf(panes[0])
            same(cardVar(id, "--pbg"), d._hex(panes[0].paneProfileSettings.backgroundColor), "the changed pane's card in its new colors")
            same(inPage("return window.before.filter(e => e.isConnected).map(e => e.dataset.id).sort().join()"),
                 [idOf(panes[1]), idOf(panes[2])].sort().join(), "the others not drawn again")
            same(cardVar(id, "translate"), "30px 20px", "the card where it was moved")
            same(cardVar(idOf(panes[1]), "--pbg"), d._hex(panes[1].paneProfileSettings.backgroundColor), "the light one as it was")
            tellPage({ zoom: "in" })
            pause(500)
        },
        function() {
            same(cards().split(",").filter(function(c) { return c.slice(-1) === "+" }).length, 3, "zoomed in: still painted")
            tellPage({ zoom: "fit" })
            tabsOf(a).toggleDashboard()
            until(function() { return !dash(a).shown }, "closed")
        },
        function() { pause(400); tabsOf(a).toggleDashboard(); until(function() { return dash(a).shown }, "opened again") },
        function() { dash(a).showView("all"); pause(900) },
        function() {
            same(cardVar(idOf(panes[1]), "--pbg"), dash(a)._hex(panes[1].paneProfileSettings.backgroundColor), "faded out and in: still in its colors")
            // ---- the tab in front's group, edged as its card in the sidebar
            same(tabsOf(a).currentIndex, 1, "the second tab in front")
            same(edges(), edgeOf(1, panes[2], app.appSettings.sidebarSelectedBorderWidth - 1), "its group alone, in its profile's text color")
            app.appSettings.sidebarSelectedBorderWidth = 3
            tabsOf(a).currentIndex = 0
            root(a, 0).focusPane(panes[0])
            panes[0].paneProfileSettings.loadFromString(profile("CRT Plus"))
            until(function() { return edges() === edgeOf(0, panes[0], 2) }, "the first tab in front, three points wide: its group instead")
        },
        function() {
            if (pictures) picture("front")
            root(a, 0).focusPane(panes[1])
            pause(900)   // its tab's own profile is loaded as it comes in front
        },
        function() {
            panes[1].paneProfileSettings.loadFromString(profile("E-Ink"))
            pause(1300)
        },
        function() {
            var ground = hexColor(String(dash(a)._groupGround))
            check(ratio(panes[1].paneProfileSettings.fontColor, ground) < 3, "its pane on E-Ink focused, whose text would not show on the group")
            check(ratio(hexColor(edges().split(" ")[1]), ground) >= 3, "its color made to: " + edges())
            app.appSettings.sidebarSelectedBorderWidth = 1
            tabsOf(a).currentIndex = 1
            until(function() { return edges().indexOf(tabsOf(a).tabIdAt(1)) === 0 }, "the second tab in front again")
        },
        function() { pause(900) },
        function() {
            // ---- every built-in profile, every state
            var d = dash(a), list = app.appSettings.profilesList, low = [], states = ["working", "waiting", "quiet", "done"]
            built = []
            for (var i = 0; i < list.count; i++) {
                if (!list.get(i).builtin) continue
                var name = list.get(i).text, c = colorsOf(name)
                built.push({ name: name, bg: c.bg, fg: c.fg })
                byName[name] = c
                for (var s = 0; s < states.length; s++) {
                    var k = d._colorsOf(c.bg, c.fg, states[s]), bg = hexColor(k.bg)
                    var parts = { text: hexColor(k.fg), dim: hexColor(k.dim), away: hexColor(k.away), state: rgbColor(k.state) }
                    for (var p in parts) if (ratio(parts[p], bg) < 4.49) low.push(name + " " + states[s] + " " + p + " " + ratio(parts[p], bg).toFixed(2))
                }
            }
            check(built.length >= 20, built.length + " built-in profiles")
            same(low.join("; "), "", "every built-in profile: all text 4.5:1 or more, worked out")
            pause(1300)   // the app's own model told, with the last of them
        },
        function() {
            // As the page draws them: every kind of card, every profile.
            var nodes = [], tabs = [], d = dash(a)
            built.forEach(function(b, i) {
                tabs.push({ id: "p" + i, name: b.name, win: 1 })
                ;[["ai", "working", { tool: "Claude Code", task: "A task" }], ["shell", "quiet", { tool: "zsh" }], ["web", "working", { url: "example.com" }],
                  ["editor", "quiet", { lang: "Swift" }], ["sim", "working", { app: "Home Screen" }], ["ai", "waiting", { tool: "Codex" }], ["ai", "done", { tool: "Codex" }]].forEach(function(k, j) {
                    nodes.push(Object.assign({ id: "p" + i + "-" + j, tab: "p" + i, kind: k[0], up: "", name: b.name, state: k[1], session: k[0] === "ai" || k[0] === "shell",
                                               colors: d._colorsOf(b.bg, b.fg, k[1]) }, k[2]))
                })
            })
            tellPage({ model: { tabs: tabs, nodes: nodes } })
            until(function() { return cards().split(",").length === nodes.length }, "every built-in profile's cards")
            t.nodeCount = nodes.length
        },
        function() {
            var r = inPage(pageContrast)
            check(Number(r.split(" ")[0]) >= built.length * 7 * 2, "the text of every card read: " + r.split(" ")[0])
            same(r.replace(/^\d+ /, ""), "", "every built-in profile: all text 4.5:1 or more, as drawn")
            // ---- colors that are not "#rrggbb": the page's own
            var good = dash(a)._colorsOf(built[0].bg, built[0].fg, "quiet")
            var bad = [Object.assign({}, good, { bg: "red;background:url(x)" }), Object.assign({}, good, { state: "1,2,3);color:red" }),
                       Object.assign({}, good, { fg: undefined }), "#000000"]
            tellPage({ model: { tabs: [{ id: "b", name: "Bad", win: 1 }], nodes: bad.map(function(c, i) { return { id: "b" + i, tab: "b", kind: "shell", up: "", name: "x", state: "quiet", session: true, colors: c } }) } })
            until(function() { return cards().split(",").length === 4 }, "four cards")
        },
        function() {
            same(cards(), "b0,b1,b2,b3", "colors that are not all \"#rrggbb\" and an \"r,g,b\": none of them taken")
            same(inPage("return [...document.querySelectorAll('#groups .n')].map(e => e.getAttribute('style').indexOf('--p') >= 0).join()"), "false,false,false,false", "and nothing of them set")
            // ---- made-up work, before and after
            tellPage({ model: work({}) })
            until(function() { return cards() === "lead,prs,log,make,rev,ios,phone,ui,list,doc,prev,zsh" }, "made-up work, in the page's own colors: " + cards())
        },
        function() { pause(1200) },
        function() {
            picture("before")
            var c = {}
            c.t1 = byName["CRT Plus"]; c.t2 = byName["E-Ink"]; c.t3 = byName["Amber"]; c.t4 = byName["Cupertino Color"]
            tellPage({ model: work(c) })
            until(function() { return cards() === "lead+,prs+,log+,make+,rev+,ios+,phone+,ui+,list+,doc+,prev+,zsh+" }, "made-up work, each tab in a profile's colors")
        },
        function() { pause(1200) },
        function() {
            same(inPage("return ['lead', 'ios', 'doc', 'zsh'].map(id => document.querySelector('#groups .n[data-id=\"' + id + '\"]').style.getPropertyValue('--pbg')).join()"),
                 [byName["CRT Plus"], byName["E-Ink"], byName["Amber"], byName["Cupertino Color"]].map(function(c) { return dash(a)._hex(c.bg) }).join(), "each tab's cards in its own profile's")
            picture("after")
            same(inPage(pageContrast).replace(/^\d+ /, ""), "", "made-up work: all text readable")
            tellPage({ view: "t2" })
        },
        function() { pause(1200) },
        function() {
            picture("after-tab")
            same(inPage(pageContrast).replace(/^\d+ /, ""), "", "a tab's view, a card of another tab with it: all text readable")
            tabsOf(a).toggleDashboard()
            until(function() { return !dash(a).shown }, "closed")
        }
    ]
}
