// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane taken back from the AI tool it is handed to. By a click on the
// handed-over marker of a pane's header, a web page's, a simulator's and a
// terminal's, and on its tab's, which takes all of the tab's: each opens a
// menu, Take Back from AI. By a click on the pane's line in the Dashboard,
// which stands out while the same is offered beside it; a click elsewhere or
// Escape puts that away, the card picked staying so; on a stretch that lines
// share, each of their panes is offered. No line from "You" takes a click.
// What is not chosen stays the tool's. The AI tool here is `cat` under Claude
// Code's name, and the simulator one that is not there. cocoa only, with the
// stand-in for the daemon.
import QtQuick
DashboardDriver {
    id: t
    patience: 15000
    readonly property string dir: probe.env("MOVETAB_DIR")
    readonly property string pictures: probe.env("PICTURES")
    property Item lead: null
    property Item near: null
    property Item far: null
    property Item web: null
    property Item sim: null

    function write(name, value) { probe.run("cat > " + dir + "/" + name + ".part <<'XXX'\n" + JSON.stringify(value) + "\nXXX\nmv " + dir + "/" + name + ".part " + dir + "/" + name + ".json") }
    function idOf(leaf) { return tabsOf(a).dashboardIdOf(leaf) }
    /// The menu of the handed-over markers.
    function menu() { var d = tabsOf(a).data; for (var i = 0; i < d.length; i++) if (d[i].objectName === "handoverMenu") return d[i]; return null }
    /// What it offers, "" while it is closed.
    function offered() { return menu().visible ? menu().itemAt(0).text : "" }
    function clickOn(item) { var p = item.mapToItem(null, item.width / 2, item.height / 2); probe.clickInView(a, p.x, p.y, false, 0, 1) }
    function marker(leaf) { return all(leaf, function(i) { return i.symbol === "sparkles" && i.visible }, true)[0] || null }
    function choose() { menu().itemAt(0).triggered(); menu().close() }

    /// What a click can take hold of in the page, by pane, sorted.
    function grips() { return inPage("return [...document.querySelectorAll('#grips path')].map(p => p.dataset.id).sort().join()") }
    function gripsAre(list) { return grips() === list.map(idOf).sort().join() }
    function lit() { return inPage("return [...document.querySelectorAll('#wires path.lit')].map(p => p.dataset.id).sort().join()") }
    function picked() { return inPage("return [...document.querySelectorAll('.n.picked')].map(e => e.dataset.id).join()") }
    /// What the page offers: its words and its buttons'.
    function choices() { return inPage("const m = document.querySelector('.choices'); return m ? [...m.children].map(e => e.textContent).join(' | ') : ''") }
    /// Clicks the line to `leaf`'s pane where nothing is over it and as many
    /// lines run as `together` says.
    function clickLine(leaf, together) {
        var at = inPage("const p = [...document.querySelectorAll('#grips path')].filter(e => e.dataset.id === '" + idOf(leaf) + "')[0], n = p.getTotalLength(), m = p.getScreenCTM();"
                        + "const lines = (x, y) => { const over = document.elementsFromPoint(x, y); return over[0] && over[0].parentNode.id === 'grips' ? over.filter(e => e.parentNode && e.parentNode.id === 'grips').length : 0 };"
                        + "for (let i = 1; i < 100; i++) { const q = p.getPointAtLength(n * i / 100).matrixTransform(m);"
                        + "if ([[0, 0], [3, 0], [-3, 0], [0, 3], [0, -3]].every(([x, y]) => lines(q.x + x, q.y + y) === " + together + ")) return JSON.stringify([q.x, q.y]); } return ''")
        if (!check(at !== "", "a place on the line of " + together)) return
        at = JSON.parse(at)
        probe.clickDashboard(a, at[0], at[1])
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a pane beside it") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a second tab") },
        function() { tabsOf(a).currentIndex = 0; type(leaves(a, 0)[0], "ARGV0=claude cat\n"); until(function() { return leaves(a, 0)[0].terminal.aiRunning }, "an AI tool") },
        function() {
            var id = sid(leaves(a, 0)[0])
            leaves(a, 0)[1].split(Qt.Vertical, { paneKind: "browser", url: "about:blank", openedBy: id, openedOrder: 1 })
            until(function() { return leaves(a, 0).length === 3 }, "a web page it opened")
        },
        function() {
            leaves(a, 0)[0].split(Qt.Vertical, { paneKind: "simulator", udid: "00000000-0000-0000-0000-0000000000A4", openedBy: sid(leaves(a, 0)[0]), openedOrder: 2 })
            until(function() { return leaves(a, 0).length === 4 }, "a simulator it opened")
        },
        function() {
            var l = leaves(a, 0), shells = l.filter(function(x) { return !!x.terminal })
            lead = shells[0]; near = shells[1]; far = leaves(a, 1)[0]
            web = l.filter(function(x) { return !!x.browser })[0]
            sim = l.filter(function(x) { return !!x.simulator })[0]
            write("handovers", { [sid(near)]: sid(lead), [sid(far)]: sid(lead) })
            until(function() { return near.handedOver.length === 1 && far.handedOver.length === 1 && web.handedOver.length === 1 && sim.handedOver.length === 1 }, "four panes handed over")
        },
        // ---- the markers
        function() { check(!!marker(web) && !marker(lead), "marked, the tool's own pane not"); clickOn(marker(web)); until(function() { return offered() !== "" }, "a click on the page's marker") },
        function() {
            same(offered(), "Take Back from AI", "its menu")
            menu().close()
            pause(900)   // else the next click is a double-click
        },
        function() { check(web.handedOver.length === 1, "closed: the tool's still"); clickOn(marker(web)); until(function() { return offered() !== "" }, "once more") },
        function() { choose(); until(function() { return web.handedOver.length === 0 && !marker(web) }, "the page taken back") },
        function() {
            same(web.browser.openedBy, "", "no tool's")
            clickOn(marker(sim))
            until(function() { return offered() !== "" }, "the simulator's marker")
        },
        function() { choose(); until(function() { return sim.handedOver.length === 0 }, "the simulator taken back") },
        function() { check(near.handedOver.length === 1, "the terminal the tool's still"); clickOn(marker(near)); until(function() { return offered() !== "" }, "the terminal's marker") },
        function() { choose(); until(function() { return near.handedOver.length === 0 }, "the terminal taken back") },
        function() {
            check(probe.readFile(dir + "/log").indexOf("HANDOVER_REVOKE") >= 0, "the daemon told")
            check(far.handedOver.length === 1, "the other tab the tool's still")
            // ---- the tab's marker, of several panes
            write("handovers", { [sid(near)]: sid(lead), [sid(far)]: sid(lead) })
            web.browser.openedBy = sid(lead)
            until(function() { return near.handedOver.length === 1 && web.handedOver.length === 1 }, "two handed over again")
        },
        function() {
            var tab = all(a.contentItem.parent, function(i) { return String(i.source || "").indexOf("sfsymbol/sparkles?size=14") >= 0 && i.visible && i.width > 0 }, false)
                      .sort(function(x, y) { return x.mapToItem(null, 0, 0).x - y.mapToItem(null, 0, 0).x })[0]
            if (!check(!!tab, "the tab's marker")) return
            clickOn(tab)
            until(function() { return offered() !== "" }, "the tab's marker clicked")
        },
        function() { same(offered(), "Take Back 2 Panes from AI", "both"); choose(); until(function() { return near.handedOver.length === 0 && web.handedOver.length === 0 }, "both taken back") },
        // ---- the lines of the Dashboard
        function() {
            check(far.handedOver.length === 1, "the other tab's not")
            write("handovers", { [sid(near)]: sid(lead), [sid(far)]: sid(lead) })
            web.browser.openedBy = sid(lead)
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && dash(a).nativeOpacity === 1 }, "the Dashboard")
        },
        function() { tabsOf(a).showDashboardView("all"); until(function() { return gripsAre([near, far, web]) }, "the lines of what is handed over, none of the person's") },
        function() { pause(1200) },
        function() { click(cardOfPane(lead)); until(function() { return picked() === idOf(lead) }, "the tool's card picked") },
        function() { pause(600) },
        function() { click(cardOfPane(far)); until(function() { return picked() === idOf(far) }, "another") },
        function() { pause(600) },
        function() { clickLine(web, 1); until(function() { return choices() !== "" }, "a click on the page's line") },
        function() {
            check(/ is handed over to .*\. \| Take Back from AI$/.test(choices()), "what it is, and the way back: " + choices())
            same(lit(), [idOf(far), idOf(web)].sort().join(), "the line stands out, with the picked card's")
            same(picked(), idOf(far), "the card picked is so still")
            if (pictures) probe.pictureOfDashboard(a, pictures + "/handback-line.png")
            pause(900)
        },
        function() {
            check(choices() !== "", "it stays")
            var at = middleOf("document.getElementById('crumb')")
            probe.clickDashboard(a, at[0], at[1])
            until(function() { return choices() === "" }, "a click elsewhere puts it away")
        },
        function() { same(lit(), idOf(far), "the line as before"); check(web.handedOver.length === 1, "the tool's still"); clickLine(web, 1); until(function() { return choices() !== "" }, "the line again") },
        function() { click("document.querySelector('.choices button')"); until(function() { return web.handedOver.length === 0 && far.handedOver.length === 1 && gripsAre([near, far]) && choices() === "" }, "taken back: its line no more to click") },
        function() { pause(900) },
        function() { clickLine(near, 2); until(function() { return choices() !== "" }, "where two lines run together") },
        function() {
            same(inPage("return String(document.querySelectorAll('.choices button').length)"), "2", "each of them offered: " + choices())
            if (pictures) probe.pictureOfDashboard(a, pictures + "/handback-two.png")
            var first = inPage("return document.querySelector('.choices button').textContent")
            check(first.indexOf("Take Back ") === 0, first)
            click("document.querySelector('.choices button')")
            until(function() { return near.handedOver.length + far.handedOver.length === 1 }, "one of them taken back")
        },
        function() { until(function() { return choices() === "" && grips().indexOf(",") < 0 && grips() !== "" }, "the other's line left") }
    ]
}
