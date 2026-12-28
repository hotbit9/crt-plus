// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Where the Dashboard's cards are: each in its pane's place in its tab. The
// part of the tab each pane has (TerminalTabs.paneShares), of every kind of
// pane, also in a tab never shown and with a pane expanded; the rows and
// columns that come of them (_gridPlaces), for splits of every shape: no pane
// without a cell, no two in one. Then the cards of real panes, in a tab's view
// and in All work: two above three below, none over another, the paths over
// none; following panes swapped, moved, turned, split and closed; following a
// divider only as the order of the columns changes; a card moved by hand where
// it was put through all that, until Tidy up. And a path to a card behind
// another goes around it. cocoa only.
//   PICTURES=<folder>   keeps the page as it was drawn
import QtQuick
DashboardDriver {
    id: t
    patience: 15000
    readonly property string pictures: probe.env("PICTURES")
    property string home: probe.run("printf %s \"$HOME\"")
    property var names: ({})    // each card's name here, by its id
    property var p: ({})        // each pane, by its name here; swaps move them
    property string was
    property string said
    function picture(name) { if (pictures) check(probe.pictureOfDashboard(a, pictures + "/" + name + ".png"), "a picture: " + name) }
    function tellPage(message) { inPage("(window.told || window.dashboard)(" + JSON.stringify(message) + "); return ''") }
    function idOf(leaf) { return tabsOf(a)._dashboardIdOf(leaf) }
    function named(name) { return leaves(a, 0).filter(function(l) { return names[idOf(l)] === name })[0] }
    function shares(win, row) {
        return tabsOf(win).paneShares(root(win, row)).map(function(s) { return [s.x, s.y, s.w, s.h].map(function(v) { return Math.round(v * 100) }).join(",") }).join(" ")
    }
    /// Whether that is where they are laid out, to within a hundredth.
    function asLaidOut(row, what) {
        var r = root(a, row), said = tabsOf(a).paneShares(r)
        var off = leaves(a, row).map(function(l, i) {
            var o = l.mapToItem(r, 0, 0), s = said[i]
            return [s.x - o.x / r.width, s.y - o.y / r.height, s.w - l.width / r.width, s.h - l.height / r.height]
        }).filter(function(d) { return d.some(function(v) { return Math.abs(v) > 0.01 }) })
        return check(off.length === 0, what + ": " + shares(a, row) + (off.length ? ", off by " + JSON.stringify(off) : ""))
    }
    /// The cards of the page's tab at `row`, the first without it, row by row
    /// from the top, left to right, each by its name here:
    /// "Slow | Store / Chat | Phone | Helper". A card is in the row of the
    /// first whose middle is level with it.
    function rowsOfCards(row) {
        var cards = JSON.parse(inPage("return JSON.stringify([...document.querySelectorAll('#groups .group')[" + (row || 0) + "]?.querySelectorAll('.tree .n') || []].map(e => { const r = e.getBoundingClientRect(); return [e.dataset.id, r.x + r.width / 2, r.y + r.height / 2] }))"))
        var rows = []
        cards.sort(function(x, y) { return x[2] - y[2] }).forEach(function(c) {
            var row = rows[rows.length - 1]
            if (row && Math.abs(row[0][2] - c[2]) < 6) row.push(c)
            else rows.push([c])
        })
        return rows.map(function(row) { return row.sort(function(x, y) { return x[1] - y[1] }).map(function(c) { return names[c[0]] || c[0] }).join(" | ") }).join(" / ")
    }
    function at(name) { return middleOf(card(Object.keys(names).filter(function(id) { return names[id] === name })[0])).map(Math.round).join() }
    /// Whether that card is where `was` says, to within a pixel.
    function stays(name) {
        var x = at(name).split(","), y = was.split(",")
        return check(Math.abs(x[0] - y[0]) <= 1 && Math.abs(x[1] - y[1]) <= 1, name + " where it was put: " + was + " / " + at(name))
    }
    /// Once the cards are in these rows, and in place.
    function become(want, what) {
        until(function() { return rowsOfCards() === want }, what + ": " + want)
    }
    function settled() { pause(1000) }
    /// The shares of the panes of a split tree, made up: at most `depth`
    /// splits deep, `random` giving numbers from 0 to 1.
    function madeUp(depth, random) {
        var out = []
        function walk(x, y, w, h, d) {
            if (d === 0 || random() < 0.25) { out.push({ x: x, y: y, w: w, h: h }); return }
            var r = 0.1 + random() * 0.8
            if (random() < 0.5) { walk(x, y, w * r, h, d - 1); walk(x + w * r, y, w * (1 - r), h, d - 1) }
            else { walk(x, y, w, h * r, d - 1); walk(x, y + h * r, w, h * (1 - r), d - 1) }
        }
        walk(0, 0, 1, 1, depth)
        return out
    }
    function places(shares) { return tabsOf(a)._gridPlaces(shares.map(function(s) { return { x: s[0], y: s[1], w: s[2], h: s[3] } })).map(function(p) { return p.join(",") }).join(" ") }

    /// A made-up model in the page, a tab whose links go behind other cards.
    function tellBehind() {
        function node(id, place, up) { return { id: id, tab: "t", place: place, kind: "ai", up: up, name: id, state: "working", session: true } }
        dash(a).showView("all")
        tellPage({ model: { tabs: [{ id: "t", name: "Behind", win: 1 }], nodes: [node("top", [1, 4, 1, 2], "you"), node("l", [1, 2, 2, 3], "top"), node("m", [2, 3, 2, 3], "l"), node("r", [3, 4, 2, 3], "l"),
                                                                                node("low", [1, 4, 3, 4], "top"), node("under", [2, 3, 4, 5], "top")] } })
        tellPage({ view: "t" })
    }
    /// Another, of many cards two of which hold others, the paths of the three
    /// among one another.
    function tellMany() {
        function node(id, place, up, kind) { return { id: id, tab: "t", place: place, kind: kind || "ai", up: up, name: id, state: "quiet", session: !kind } }
        tellPage({ model: { tabs: [{ id: "t", name: "Many", win: 1 }], nodes: [node("mac", [1, 2, 1, 2], "you"), node("page", [3, 4, 1, 2], "low", "web"), node("store", [4, 5, 1, 2], "you"),
            node("phone", [2, 3, 1, 3], "mac", "sim"), node("low", [1, 2, 2, 4], "you"), node("fable", [3, 4, 2, 4], "you"), node("server", [4, 5, 2, 4], "you"), node("far", [2, 3, 3, 4], "mac")] } })
        tellPage({ view: "t" })
    }
    /// How many corners path `d` turns at: one in a straight line is none.
    function bends(d) {
        var n = d.match(/-?[\d.]+(e-?\d+)?/g).map(Number), count = 0, from = d.match(/[MLQ]/g), at = 0, was
        from.forEach(function(kind) {
            var x = n[at], y = n[at + 1]
            if (kind === "Q") {
                if (Math.abs((x - was[0]) * (n[at + 3] - y) - (y - was[1]) * (n[at + 2] - x)) > 1) count++
                x = n[at + 2]; y = n[at + 3]; at += 2
            }
            was = [x, y]; at += 2
        })
        return count
    }
    /// Follows the shapes of the paths, frame by frame, wherever they are.
    function watchPaths() {
        inPage("window.shapes = new Set(); window.useShapes = new Set(); window.frames = 0; const stop = performance.now() + 800;"
               + "(function look() { frames++; const shape = of => ([...document.querySelectorAll(of)].map(p => { const n = p.getTotalLength(), z = p.getPointAtLength(0);"
               + "return (p.dataset.id || p.dataset.use) + ':' + [.25, .5, .75, 1].map(t => { const q = p.getPointAtLength(n * t); return Math.round((q.x - z.x) / 8 + .03) + ',' + Math.round((q.y - z.y) / 8 + .03); }).join(' '); }).sort().join('|')); shapes.add(shape('#wires path:not(.use)')); useShapes.add(shape('#wires path.use'));"
               + "if (performance.now() < stop) requestAnimationFrame(look); })(); return ''")
    }
    function watched() { return inPage("return shapes.size === 1 && frames > 10 ? 'one shape' + (useShapes.size > 1 ? ', the small cards ' + useShapes.size : '') : shapes.size + ' shapes in ' + frames + ' frames: ' + [...new Set([...shapes].flatMap(s => s.split('|')))].filter(l => ![...shapes].every(s => s.split('|').includes(l))).join('; ')") }
    function paths() { return inPage("return document.querySelectorAll('#wires path:not(.use)').length") }

    property string linesWere: ""
    property string linesView: ""
    function sorted(d) { return JSON.stringify(Object.keys(d).sort().reduce(function(r, k) { r[k] = d[k]; return r }, {})) }
    /// The paths between the cards, each by the card it goes to.
    function lines() { return sorted(JSON.parse(inPage("const d = {}; for (const p of document.querySelectorAll('#wires path.wire[data-id]')) d[p.dataset.id] = p.getAttribute('d'); return JSON.stringify(d)"))) }
    /// Keeps what they are each time they are drawn, and whether a card is held.
    function watchLines() {
        inPage("window.linesSeen = []; if (window.linesWatch) window.linesWatch.disconnect(); window.linesWatch = new MutationObserver(() => { const d = {}; for (const p of document.querySelectorAll('#wires path.wire[data-id]')) d[p.dataset.id] = p.getAttribute('d'); window.linesSeen.push({ held: !!document.querySelector('.dragging'), tab: !!document.querySelector('#groups .focus'), d }); }); window.linesWatch.observe(document.getElementById('wires'), { subtree: true, attributes: true, attributeFilter: ['d'] }); return 1")
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1400; a.height = 860; probe.activate(a); until(function() { return ready(a, 0) }, "the shell") },
        // ---- the rows and columns of made-up splits
        function() {
            same(places([[0, 0, 1, 1]]), "1,2,1,2", "one pane: one cell")
            same(places([[0, 0, .5, .5], [.5, 0, .5, .5], [0, .5, .3, .5], [.3, .5, .4, .5], [.7, .5, .3, .5]]), "1,3,1,2 3,5,1,2 1,2,2,3 2,4,2,3 4,5,2,3", "two above three")
            same(places([[0, 0, .5, .5], [.5, 0, .5, .5], [0, .5, .52, .5], [.52, .5, .48, .5]]), "1,2,1,2 2,3,1,2 1,2,2,3 2,3,2,3", "two above two, their dividers about level: two columns")
            same(places([[0, 0, .4, .5], [.4, 0, .6, .5], [0, .5, .6, .5], [.6, .5, .4, .5]]), "1,2,1,2 2,4,1,2 1,3,2,3 3,4,2,3", "far apart: three")
            same(places([[0, 0, .02, 1], [.02, 0, .02, 1], [.04, 0, .96, 1]]), "1,2,1,2 2,3,1,2 3,4,1,2", "panes thinner than that: a column each")
            var seed = 7, wrongs = [], count = 0
            function random() { seed = (seed * 16807) % 2147483647; return seed / 2147483647 }
            for (var n = 0; n < 400; n++) {
                var g = tabsOf(a)._gridPlaces(madeUp(5, random))
                count += g.length
                for (var i = 0; i < g.length; i++) {
                    if (!(g[i][0] >= 1 && g[i][0] < g[i][1] && g[i][2] >= 1 && g[i][2] < g[i][3])) wrongs.push(n + ": no cell " + g[i])
                    for (var j = 0; j < i; j++)
                        if (g[i][0] < g[j][1] && g[j][0] < g[i][1] && g[i][2] < g[j][3] && g[j][2] < g[i][3]) wrongs.push(n + ": " + g[i] + " over " + g[j])
                }
            }
            same(wrongs.slice(0, 3).join("; "), "", count + " panes of 400 made-up tabs: a cell each, none over another")
        },
        // ---- two panes above, three below, one a device's
        function() { leaves(a, 0)[0].split(Qt.Vertical); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "one above another") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 3 && ready(a, 0) }, "two above") },
        function() { leaves(a, 0)[2].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 4 && ready(a, 0) }, "two below") },
        function() { leaves(a, 0)[2].split(Qt.Horizontal, { paneKind: "simulator", udid: "00000000-0000-0000-0000-0000000000A5" }); until(function() { return leaves(a, 0).length === 5 && leaves(a, 0)[3].simulator }, "a device between those") },
        function() { pause(700) },
        function() {
            ["Slow Printing", "App Store", "Chat View", "iPhone Duo", "Helper"].forEach(function(name, i) {
                var leaf = leaves(a, 0)[i]
                if (leaf.terminal) leaf.paneName = name
                names[idOf(leaf)] = name
            })
            same(shares(a, 0), "0,0,50,50 50,0,50,50 0,50,25,50 25,50,25,50 50,50,50,50", "the part of the tab each has")
            // a third each
            root(a, 0).sizeSplitOf(named("Helper"), 1 / 3, "width")
            pause(400)
        },
        function() { root(a, 0).sizeSplitOf(named("Chat View"), 1 / 2, "width"); pause(400) },
        function() {
            same(shares(a, 0), "0,0,50,50 50,0,50,50 0,50,33,50 33,50,33,50 67,50,33,50", "dividers moved: as they are now")
            asLaidOut(0, "where the panes are")
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && dash(a).model.nodes && dash(a).model.nodes.length === 5 }, "the Dashboard, five panes")
        },
        function() { become("Slow Printing | App Store / Chat View | iPhone Duo | Helper", "the cards as the panes are") },
        settled,
        function() {
            same(wrong(), "", "none over another, the paths over none")
            var b = JSON.parse(inPage("return JSON.stringify([...document.querySelectorAll('#groups .tree .n')].map(e => { const r = e.getBoundingClientRect(); return [e.dataset.id, r.left, r.right] }))"))
            function box(name) { return b.filter(function(c) { return names[c[0]] === name })[0] }
            same([Math.round(box("iPhone Duo")[1] - box("Chat View")[2]), Math.round(box("Helper")[1] - box("iPhone Duo")[2])].join(), "48,48", "the same gap on both sides of the one in the middle")
            picture("tab")
            // ---- the tab's Orchestrator above the others, they as their panes are
            tabsOf(a).setOrchestrator(named("Chat View"), "person")
            become("Chat View / Slow Printing | App Store / iPhone Duo | Helper", "the Orchestrator alone on top")
        },
        settled,
        function() {
            same(wrong(), "", "none over another, the paths over none")
            var top = at("Chat View").split(","), left = at("Slow Printing").split(","), right = at("App Store").split(",")
            check(Math.abs(top[0] * 2 - left[0] - right[0]) <= 60, "about the middle of the others: " + [top[0], left[0], right[0]].join())
            picture("tab-orchestrator")
            tabsOf(a).setOrchestrator(named("Chat View"), "")
            become("Slow Printing | App Store / Chat View | iPhone Duo | Helper", "and back in its place")
        },
        settled,
        function() {
            was = at("App Store")
            // ---- a divider: only as the order of the columns changes. Moved
            // with the tab in sight, where it is laid out.
            tabsOf(a).toggleDashboard()
            until(function() { return !dash(a).shown }, "the Dashboard closed")
        },
        function() { root(a, 0).sizeSplitOf(named("Slow Printing"), 0.45, "width"); pause(400) },
        function() {
            check(shares(a, 0).indexOf("0,0,45,50") === 0, "a divider moved: " + shares(a, 0))
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a).shown }, "the Dashboard again")
        },
        settled,
        function() {
            same(at("App Store"), was, "no card moved for it")
            same(rowsOfCards(), "Slow Printing | App Store / Chat View | iPhone Duo | Helper", "nor any other")
            tabsOf(a).toggleDashboard()
            until(function() { return !dash(a).shown }, "closed")
        },
        function() { root(a, 0).sizeSplitOf(named("Slow Printing"), 0.2, "width"); pause(400) },
        function() {
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a).shown && at("App Store") !== "" }, "and again, the divider past the ones below")
        },
        settled,
        function() {
            same(wrong(), "", "none over another then")
            check(at("App Store") !== was, "other columns: " + at("App Store"))
            check(Number(at("Slow Printing").split(",")[0]) <= Number(at("Chat View").split(",")[0]), "the narrow one over the first below: " + at("Slow Printing") + ", " + at("Chat View"))
            tabsOf(a).toggleDashboard()
            until(function() { return !dash(a).shown }, "closed")
        },
        function() { root(a, 0).sizeSplitOf(named("Slow Printing"), 0.5, "width"); pause(400) },
        function() {
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a).shown }, "and back")
        },
        // ---- panes swapped, turned, split and closed
        settled,
        function() {
            check(root(a, 0).swapLeaves(named("Chat View"), named("App Store"), true), "Move to: two panes trade places")
            become("Slow Printing | Chat View / App Store | iPhone Duo | Helper", "their cards with them")
        },
        settled,
        function() {
            same(wrong(), "", "none over another")
            check(root(a, 0).rotateSplitOf(named("Slow Printing")), "the split of the two above turned")
            become("Slow Printing / Chat View / App Store | iPhone Duo | Helper", "one above the other")
        },
        settled,
        function() {
            same(wrong(), "", "the paths to those below around the ones above")
            picture("turned")
            // ---- one moved by hand stays there
            was = at("Helper")
            var from = middleOf(card(idOf(named("Helper"))))
            watchLines()
            probe.dragDashboard(a, from[0], from[1], 60, 90)
            until(function() { return at("Helper") !== was }, "a card moved by hand")
        },
        // ---- the paths it was let go with stay, and are the same after another view
        function() { pause(500) },
        function() {
            var seen = JSON.parse(inPage("return JSON.stringify(window.linesSeen)")), held = seen.filter(function(f) { return f.held })
            check(held.length > 0, "its paths follow it, " + held.length + " frames")
            same(lines(), sorted(held[held.length - 1].d), "let go: the paths as they were under the pointer")
            t.linesWere = lines(); t.linesView = tabsOf(a).dashboardView
            tabsOf(a).showDashboardView("all")
            until(function() { return inPage("return document.querySelectorAll('#groups .focus').length") === "0" }, "all the work")
        },
        settled,
        function() {
            watchLines()
            tabsOf(a).showDashboardView(linesView)
            until(function() { return inPage("return document.querySelectorAll('#groups .tree .n').length") !== "0" }, "back in the tab")
        },
        settled,
        function() { pause(900) },
        function() {
            same(lines(), linesWere, "the same paths as before")
            var seen = JSON.parse(inPage("return JSON.stringify(window.linesSeen)")).filter(function(f) { return f.tab }), turns = {}
            seen.forEach(function(f) { for (var id in f.d) (turns[id] = turns[id] || {})[bends(f.d[id])] = 1 })
            check(seen.length > 5, "they move with the cards, " + seen.length + " frames")
            var end = JSON.parse(lines()), odd = Object.keys(end).filter(function(id) { return Object.keys(turns[id] || {}).some(function(n) { return Number(n) > Math.max(bends(end[id]), 2) }) })
            same(odd.join(), "", "none turns more on it than at its end, but for two corners")
        },
        function() {
            was = at("Helper")
            check(root(a, 0).rotateSplitOf(named("Slow Printing")), "the split turned back")
            until(function() { return rowsOfCards().indexOf("Slow Printing | Chat View / ") === 0 }, "the others follow")
        },
        settled,
        function() {
            stays("Helper")
            named("Helper").split(Qt.Vertical)
            until(function() { return leaves(a, 0).length === 6 && ready(a, 0) }, "a pane split")
        },
        function() {
            names[idOf(leaves(a, 0)[5])] = "New"
            until(function() { return inPage("return document.querySelectorAll('#groups .tree .n').length") === "6" }, "its card")
        },
        settled,
        function() {
            stays("Helper")
            click("document.getElementById('reset')")
            become("Slow Printing | Chat View / Helper / App Store | iPhone Duo / New", "Tidy up: every card in its pane's place, the split one's two beside the others")
        },
        settled,
        function() {
            same(wrong(), "", "none over another")
            picture("split")
            root(a, 0).closePane(leaves(a, 0)[5])
        },
        function() { become("Slow Printing | Chat View / App Store | iPhone Duo | Helper", "closed: its card gone, the others in its place") },
        settled,
        // ---- All work, with a tab never shown, of the other kinds of pane
        function() {
            probe.run("echo text > \"$HOME/notes.txt\"")
            tabsOf(a)._appendInBackground = true
            tabsOf(a).addTab()
            until(function() { return a.tabCount === 2 && ready(a, 1) && tabsOf(a).currentIndex === 0 }, "a second tab, never shown")
        },
        function() { leaves(a, 1)[0].split(Qt.Horizontal, { paneKind: "file", path: home + "/notes.txt", line: 1 }); until(function() { return leaves(a, 1).length === 2 && leaves(a, 1)[1].fileView }, "a file beside its shell") },
        function() { leaves(a, 1)[1].split(Qt.Vertical, { paneKind: "browser", url: "" }); until(function() { return leaves(a, 1).length === 3 && leaves(a, 1)[2].browser }, "a page under the file") },
        function() { leaves(a, 1)[0].split(Qt.Vertical, { paneKind: "android", avd: "CRTPlusTestNoSuchAvd" }); until(function() { return leaves(a, 1).length === 4 && leaves(a, 1)[1].android }, "a device under the shell") },
        function() { root(a, 1).sizeSplitOf(leaves(a, 1)[0], 0.3, "width"); pause(300) },
        function() {
            ["zsh", "Android", "notes.txt", "Page"].forEach(function(name, i) { names[idOf(leaves(a, 1)[i])] = name })
            same(shares(a, 1), "0,0,30,50 0,50,30,50 30,0,70,50 30,50,70,50", "every kind of pane, in a tab never shown: the part each will have")
            click("document.querySelector('#crumb button')")
            until(function() { return inPage("return document.querySelectorAll('#groups .group').length") === "2" }, "All work")
        },
        function() { until(function() { return rowsOfCards(0) === "Slow Printing | Chat View / App Store | iPhone Duo | Helper" }, "each tab's cards as its panes are") },
        function() { until(function() { return rowsOfCards(1) === "zsh | notes.txt / Android | Page" }, "also in the tab never shown") },
        settled,
        function() {
            same(wrong(), "", "All work: none over another, the paths over none")
            picture("all")
            tabsOf(a).toggleDashboard()
            until(function() { return !dash(a).shown }, "the Dashboard closed")
        },
        // ---- shown, expanded, closed and opened again: the same parts
        function() { tabsOf(a).currentIndex = 1; pause(700) },
        function() {
            asLaidOut(1, "once shown: where the panes are")
            was = shares(a, 1)
            root(a, 1)._expandPane(leaves(a, 1)[2], "whole", true)
            pause(500)
        },
        function() {
            same(leaves(a, 1)[2].expandedMode, "whole", "a pane over the whole tab")
            same(shares(a, 1), was, "the part it has when it is not")
            tabsOf(a).closeTab(1)
            until(function() { return a.tabCount === 1 }, "the tab closed")
        },
        function() {
            // not the newest: with no daemon the tab's shells end as it
            // closes, each kept as a pane closed after it
            app.reopenClosedTabById(app._closedTabs.filter(function(r) { return r.kind !== "pane" }).pop().closedId, function(r) { said = r })
            until(function() { return a.tabCount === 2 && leaves(a, 1).length === 4 && ready(a, 1) }, "and opened again from what was saved of it")
        },
        function() {
            same(said + " " + shares(a, 1), "ok " + was, "the parts its panes had")
            // ---- a path to what is behind another card (made up)
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a).shown }, "the Dashboard again")
        },
        settled,
        tellBehind,
        settled,
        // over by now, had the app a new model of its own to tell
        function() { if (paths() !== "6") tellBehind(); settled() },
        function() {
            same(paths(), "6", "a path to each")
            same(wrong(), "", "one behind another in its row, and one behind a whole row: reached around them")
            picture("behind")
        },
        // The page told by this test alone from here on.
        function() { inPage("window.told = window.dashboard; window.dashboard = () => {}; return ''"); tellMany(); settled() },
        function() {
            same(paths(), "8", "many: a path to each")
            same(wrong(), "", "none over a card, nor along another card's")
            picture("many")
            // What a session uses, one below it and one beside it: the small
            // cards around them, their paths behind none.
            tellPage({ uses: [{ id: "mac", uses: [{ kind: "cloud", name: "Claude" }, { kind: "files", name: "Files" }] }, { id: "low", uses: [{ kind: "web", name: "Web", detail: "nostromo crew" }] },
                              { id: "fable", uses: [{ kind: "cloud", name: "Claude" }] }] })
            until(function() { return inPage("return String(document.querySelectorAll('#wires .use').length)") === "4" }, "four things used")
        },
        settled,
        function() {
            same(paths() + inPage("return ' ' + document.querySelectorAll('#wires .use').length"), "8 4", "the paths all there still")
            same(wrong(), "", "their paths behind no card")
            same(inPage("const r = e => e.getBoundingClientRect(), all = [...document.querySelectorAll('#groups .n, div.use')]; let n = 0;"
                        + " document.querySelectorAll('div.use').forEach(u => all.forEach(o => { if (o === u) return; const p = r(u), q = r(o); if (p.left < q.right && q.left < p.right && p.top < q.bottom && q.top < p.bottom) n++; })); return String(n)"), "0", "nor one over another")
            picture("many-uses")
        },
        // ---- the details come and go: the drawing moves aside for them as one,
        // its paths with it, none of them found another way meanwhile
        function() { watchPaths(); click(card("server")); pause(900) },
        function() { check(["one shape", "one shape, the small cards 2"].indexOf(watched()) >= 0, "a card picked: the paths go along as they are, a small card with no room left put elsewhere once: " + watched()); watchPaths(); click(card("you")); pause(900) },
        function() { same(watched(), "one shape", "You clicked, the details gone: so too"); same(inPage("return String(document.getElementById('drawer').classList.contains('open'))"), "false", "none open"); watchPaths(); click(card("page")); pause(900) },
        function() { same(watched(), "one shape", "another card picked from there"); same(wrong(), "", "all where they should be") }
    ]
}
