// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// New on the card of a pane the person made with the Dashboard open, until the
// pane is opened: gone to, the Dashboard closing; in the Dashboard's window;
// or shown by a remote client in its foreground. A click on the card, which
// opens its details, leaves it. A terminal's card stands out, for 10 seconds
// or until it is opened, a page's and a file's not at all. So a tab a remote
// client makes, until that client shows it. Not on what was there. Whole on a
// page's card and on a file's, which cut off what is past their edges. cocoa
// only, with the stand-in for the daemon.
import QtQuick
DashboardDriver {
    id: t
    property Item made: null
    property real since: 0
    readonly property string dir: probe.env("MOVETAB_DIR")
    readonly property string pictures: probe.env("PICTURES")

    function idOf(leaf) { return tabsOf(a).dashboardIdOf(leaf) }
    function marked() { return inPage("return [...document.querySelectorAll('.n')].filter(e => e.querySelector('.newpill')).map(e => e.dataset.id).sort().join()") }
    function markedAre(list) { return marked() === list.map(idOf).sort().join() }
    function fresh() { return inPage("return [...document.querySelectorAll('.n.fresh')].map(e => e.dataset.id).join()") }
    function picked() { return inPage("return [...document.querySelectorAll('.n.picked')].map(e => e.dataset.id).join()") }
    /// Whether the pill of this pane's card is drawn at its top edge: nothing
    /// of its card's cuts it off.
    function whole(leaf) {
        return inPage("const c = " + card(idOf(leaf)) + ", p = c.querySelector('.newpill').getBoundingClientRect(), s = getComputedStyle(c);"
                      + "const clip = s.clipPath.match(/polygon\\(0(?:px)? (-?[0-9.]+)px/);"
                      + "return s.overflow === 'visible' && c.getBoundingClientRect().top + (clip ? Number(clip[1]) : -99) <= p.top && p.width > 20 ? 1 : 0") === "1"
    }
    function newOf(row, known) { return leaves(a, row).filter(function(l) { return known.indexOf(l.terminal || l.browser || l.fileView) < 0 })[0] || null }
    function contents(row) { return leaves(a, row).map(function(l) { return l.terminal || l.browser || l.fileView }) }
    property var known: []

    steps: [
        function() { a = app.windows[0]; a.width = 1300; a.height = 760; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { tabsOf(a).toggleDashboard(); until(function() { return dash(a) && dash(a).shown && dash(a).nativeOpacity === 1 }, "the Dashboard") },
        function() { tabsOf(a).showDashboardView("all"); until(function() { return inPage("return " + card(idOf(leaves(a, 0)[0])) + " ? 1 : 0") === "1" }, "all the work") },
        function() {
            same(marked(), "", "nothing new")
            tabsOf(a).addTab()
            since = Date.now()
            until(function() { return a.tabCount === 2 && ready(a, 1) && markedAre([leaves(a, 1)[0]]) && fresh() === idOf(leaves(a, 1)[0]) }, "a tab made: its card new, standing out")
        },
        function() { pause(900) },
        function() {
            check(whole(leaves(a, 1)[0]), "its pill whole")
            check(inPage("return " + card(idOf(leaves(a, 1)[0])) + ".getAttribute('aria-label')").indexOf(", new, ") > 0, "and said")
            if (pictures) probe.pictureOfDashboard(a, pictures + "/newpill-tab.png")
            until(function() { return fresh() === "" }, "it stands out no more after a while")
        },
        function() {
            check(Date.now() - since > 9000, "ten seconds: " + (Date.now() - since))
            check(markedAre([leaves(a, 1)[0]]), "new still")
            click(card(idOf(leaves(a, 0)[0])))
            until(function() { return picked() === idOf(leaves(a, 0)[0]) }, "another card clicked")
        },
        function() { pause(700) },
        function() { click(card(idOf(leaves(a, 1)[0]))); until(function() { return picked() === idOf(leaves(a, 1)[0]) }, "its own clicked") },
        function() { pause(1200) },
        function() {
            check(markedAre([leaves(a, 1)[0]]), "its details read, it is new still")
            // ---- gone to
            tabsOf(a).showDashboardPane(idOf(leaves(a, 1)[0]))
            until(function() { return !tabsOf(a).dashboardShown && leaves(a, 1)[0].opened }, "gone to")
        },
        function() { tabsOf(a).toggleDashboard(); until(function() { return dash(a).shown && dash(a).nativeOpacity === 1 }, "the Dashboard again") },
        function() { tabsOf(a).showDashboardView("all"); until(function() { return marked() === "" }, "new no more") },
        // ---- shown by a remote client
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) && markedAre([leaves(a, 2)[0]]) }, "a third tab, new") },
        function() {
            var now = {}; now[sid(leaves(a, 2)[0])] = "Test phone"
            probe.run("cat > '" + dir + "/remote.json' <<'XXX'\n" + JSON.stringify(now) + "\nXXX")
            until(function() { return leaves(a, 2)[0].terminal.remoteWatching && marked() === "" && fresh() === "" }, "opened on a remote client: new no more, nor standing out")
        },
        // ---- in the Dashboard's window
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 4 && ready(a, 3) && markedAre([leaves(a, 3)[0]]) }, "a fourth tab, new") },
        function() {
            dash(a).openBeside(a, leaves(a, 3)[0])
            until(function() { return app.dashboardPanel && app.dashboardPanel.visible && marked() === "" }, "opened in the Dashboard's window: new no more")
        },
        function() { app.dashboardPanel.shut(); probe.activate(a); pause(800) },
        function() {
            same(marked(), "", "nor once that is closed")
            // ---- a page and a file
            known = contents(3)
            app.dashboardAwaits()
            leaves(a, 3)[0].split(Qt.Horizontal, { paneKind: "browser", url: "about:blank" })
            until(function() { made = newOf(3, known); return !!made && !!made.browser && markedAre([made]) }, "a web page, new")
        },
        function() { pause(900) },
        function() {
            check(whole(made), "its pill whole")
            check(picked() === idOf(made) && fresh().indexOf(idOf(made)) < 0, "picked, not standing out")
            if (pictures) probe.pictureOfDashboard(a, pictures + "/newpill-web.png")
            known = contents(3)
            probe.run("printf 'notes' > \"$HOME/notes.md\"")
            app.dashboardAwaits()
            leaves(a, 3)[0].split(Qt.Vertical, { paneKind: "file", path: probe.run("printf %s \"$HOME\"") + "/notes.md", line: 1 })
            until(function() { var l = newOf(3, known); if (l && l.fileView && marked().split(",").length === 2) made = l; return !!made.fileView }, "a file, new too")
        },
        function() { pause(900) },
        function() {
            check(whole(made), "its pill whole")
            check(picked() === idOf(made) && fresh().indexOf(idOf(made)) < 0, "picked, not standing out")
            if (pictures) probe.pictureOfDashboard(a, pictures + "/newpill-file.png")
            // ---- a tab a remote client makes
            app.createTabInWindow(a.windowId, "")
            until(function() { return a.tabCount === 5 && ready(a, 4) && inPage("return " + card(idOf(leaves(a, 4)[0])) + " ? 1 : 0") === "1" }, "a tab a remote client makes")
        },
        function() {
            var id = idOf(leaves(a, 4)[0])
            until(function() { return marked().indexOf(id) >= 0 && picked() === id && fresh() === id }, "new, picked and standing out")
        },
        function() {
            var now = {}; now[sid(leaves(a, 4)[0])] = "Test phone"
            probe.run("cat > '" + dir + "/remote.json' <<'XXX'\n" + JSON.stringify(now) + "\nXXX")
            until(function() { return marked().indexOf(idOf(leaves(a, 4)[0])) < 0 && fresh() === "" }, "opened there: neither any more")
        }
    ]
}
