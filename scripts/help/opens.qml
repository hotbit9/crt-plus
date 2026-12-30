// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Help > CRT Plus Help and Keyboard Shortcuts, as the menu bar fires them: the
// help opens in a window of its own, large enough to read, with the keyboard,
// also with ad blocking off, which a new pane is told of as its page loads;
// asked for again, that window comes to the front, and goes to the topic asked
// for; its own links, the toolbar's Back, Forward and Reload and its search
// field work; its name stands for its address wherever that is shown, and it is
// no page to keep.
import QtQuick
HelpDriver {
    id: t
    property var leaf: null
    property var page: null
    property var terminals: null    // the window with the shell; `a`: the help's
    property int loads: 0
    Connections { target: t.page; function onLoadingChanged() { if (t.page.loading) t.loads++ } }
    function at(topic) { return function() { return page.address === helpUrl + (topic ? "#" + topic : "") && shown(page) } }
    function field(l) { return all(l, function(i) { return i.shownUrl !== undefined && i.pageUrl !== undefined }, true)[0] }

    steps: [
        first,
        function() {
            // About is in the app's own menu, where Qt puts it.
            same(probe.menuTitles("Help").join(" | "), "CRT Plus Help | Keyboard Shortcuts", "the Help menu")
            terminals = a
            app.appSettings.browserBlockAds = false
            menu("CRT Plus Help")
            until(function() { return app.windows.length === 2 }, "a window for the help")
        },
        function() {
            a = app.windows[1]
            probe.activate(a)       // as the app asks, which in here activates none
            until(function() { return a.tabCount === 1 && helps(0).length === 1 && shown(helps(0)[0].browser) }, "the help in it")
        },
        function() {
            a.sidebarShown = true
            app.appSettings.browserBlockAds = true
            until(function() { return shown(helps(0)[0].browser) }, "the help still, ad blocking turned on")
        },
        function() { pause(400) },
        function() {
            leaf = helps(0)[0]; page = leaf.browser
            same(page.title, "CRT Plus Help", "its page has loaded")
            same(leaves(a, 0).length + " " + leaves(terminals, 0).length, "1 1", "alone in its window, the shell alone in its own")
            check(a.width >= Math.min(1280, a.screen.desktopAvailableWidth) && a.height >= Math.min(900, a.screen.desktopAvailableHeight), "large enough: " + a.width + "x" + a.height)
            same(page.openedBy, "", "the person's pane, not an AI tool's")
            check(leaf.isFocused && page.activeFocus, "it has the focus and the keyboard")
            same(field(leaf).text, "CRT Plus Help", "the address field")
            same(leaf.paneHeaderTitle, "CRT Plus Help", "the pane's title")
            var node = tabsOf(a)._dashboardNode(leaf, "", {}, Date.now())
            same(node.url + "|" + node.address, "CRT Plus Help|", "the Dashboard's card")
            var sidebar = all(a.contentItem, function(i) { return i.cardTextOf !== undefined }, true)[0]
            if (check(!!sidebar, "the sidebar"))
                same(JSON.stringify(sidebar.cardTextOf(leaf, "")), JSON.stringify({ title: "CRT Plus Help", place: "" }), "the sidebar's card")
            check(!app.browsingStore.canBookmark(page.address), "it is not offered as a bookmark")
            same(app.browsingStore.history.filter(function(r) { return /^crtplus/.test(r.url) }).length, 0, "nor kept in the history")
            // Its fonts and pictures are data: of its own, which the policy lets it have.
            ask(page, "window.fonts = 'not yet'; Promise.all([...document.fonts].map(f => f.load())).then(l => { fonts = l.every(f => f.status === 'loaded') + '' }, e => { fonts = String(e) }); 1")
        },
        function() { pause(300) },
        function() { ask(page, "fonts + ',' + [...document.images].every(i => i.complete && i.naturalWidth > 0)") },
        function() {
            same(answer.value, "true,true", "its fonts and pictures have loaded")
            // The focus back at the shell, and the help asked for again.
            page.openAddress(helpUrl + "#panes-split")
            until(at("panes-split"), "a topic")
        },
        function() { ask(page, "scrollTo(0, 60); window.mark = 7; document.getElementById('panes').hidden + ',' + scrollY") },
        function() {
            same(answer.value, "false,60", "the topic's section shows")
            probe.activate(terminals)
            until(function() { return terminals.active }, "the shell's window in front")
        },
        function() {
            loads = 0
            menu("CRT Plus Help")
            probe.activate(a)
            until(function() { return leaf.isFocused && page.activeFocus }, "the help in front")
        },
        function() { pause(500) },
        function() {
            same(app.windows.length + " " + leaves(a, 0).length, "2 1", "no second window or pane")
            same(page.address + " " + loads, helpUrl + "#panes-split 0", "the help left where it was")
            probe.activate(terminals)
            until(function() { return terminals.active }, "the shell's window in front")
        },
        function() {
            menu("Keyboard Shortcuts")
            probe.activate(a)
            until(at("shortcuts"), "the shortcuts")
        },
        function() { ask(page, "document.getElementById('shortcuts').hidden + ',' + document.getElementById('panes').hidden + ',' + window.mark") },
        function() {
            same(answer.value, "false,true,7", "their section shows, in the page there was")
            same(app.windows.length + " " + leaves(a, 0).length, "2 1", "no second window or pane")
            check(leaf.isFocused && page.activeFocus, "focused, with the keyboard")
            menu("Keyboard Shortcuts")
            pause(700)
        },
        function() { ask(page, "document.getElementById('shortcuts').hidden") },
        function() {
            same(answer.value, false, "asked for once more, they show still")
            same(helps(0).length + " " + page.address, "1 " + helpUrl + "#shortcuts", "at the same address")
            ask(page, "document.querySelector(\"nav a[href='#panes'], a[href='#panes']\").click(); 1")
        },
        function() { until(at("panes"), "a link of its own") },
        function() { ask(page, "location.hash = '#panes-split'; 1") },
        function() { until(at("panes-split"), "its script's move") },
        function() { ask(page, "history.back(); 1") },
        function() { until(at("panes"), "its script's step back") },
        function() { check(page.canGoBack && page.canGoForward, "the toolbar's Back and Forward are lit"); page.goBack(); until(at("shortcuts"), "Back") },
        function() { ask(page, "document.getElementById('shortcuts').hidden") },
        function() { same(answer.value, false, "Back shows the section"); page.goForward(); until(at("panes"), "Forward") },
        function() { loads = 0; page.reload(); until(function() { return loads > 0 && at("panes")() }, "Reload") },
        function() { ask(page, "document.getElementById('panes').hidden + ',' + (window.mark || 0)") },
        function() {
            same(answer.value, "false,0", "Reload loads it again, at its place")
            // The keys, as the window hands them to what has the keyboard.
            probe.keyTyped(a, "/", 44)
            pause(200)
        },
        function() { ask(page, "document.activeElement.id + ',' + document.getElementById('search').value") },
        function() {
            same(answer.value, "search,", "/ goes to the search field")
            var keys = [["s", 1], ["p", 35], ["l", 37], ["i", 34], ["t", 17], [" ", 49], ["/", 44]]
            for (var k of keys) probe.keyTyped(a, k[0], k[1])
            pause(400)
        },
        function() { ask(page, "document.getElementById('search').value + ',' + document.getElementById('results').hidden + ',' + document.querySelectorAll('#results article').length") },
        function() {
            var got = String(answer.value).split(",")
            same(got[0] + "," + got[1], "split /,false", "typed there, with its results")
            check(Number(got[2]) > 0, got[2] + " topics found")
            probe.keyTyped(a, "\u001b", 53)
            pause(300)
        },
        function() { ask(page, "document.getElementById('search').value + ',' + document.getElementById('results').hidden") },
        function() {
            same(answer.value, ",true", "Esc clears it")
            same(leaves(a, 0).length, 1, "and closes nothing")
            // What the page can reach: nothing.
            ask(page, "window.violations = []; document.addEventListener('securitypolicyviolation', e => violations.push(e.violatedDirective));"
                + " var i = new Image(); i.onload = () => violations.push('LOADED'); i.src = '" + probe.env("SERVER") + "/page?n=x';"
                + " fetch('" + probe.env("SERVER") + "/page').then(() => violations.push('FETCHED'), () => 0);"
                + " var f = document.createElement('iframe'); f.src = '" + helpUrl + "'; document.body.append(f);"
                + " (window.webkit && webkit.messageHandlers && webkit.messageHandlers.crtBookmarks) ? 'handler' : 'none'")
        },
        function() { same(answer.value, "none", "the manager's handler is not there"); pause(600) },
        function() { ask(page, "[...new Set(violations)].sort().join()") },
        function() {
            same(answer.value, "connect-src,frame-src,img-src", "its policy keeps it from loading a picture, an answer and a frame")
            ask(page, "location.href = '" + managerUrl + "'; 1")
        },
        function() { pause(700) },
        function() {
            check(!page.bookmarksShown && page.address.indexOf(helpUrl) === 0 && shown(page), "it cannot go to the bookmarks manager: " + page.address)
            // The manager from the help, and back.
            leaf.openBookmarksManager(page)
            until(function() { return page.bookmarksShown && page.title === "Bookmarks" && !page.loading }, "the manager, by the person")
        },
        function() {
            same(field(leaf).shownUrl, "Bookmarks", "the address field over the manager")
            page.goBack()
            until(function() { return at("panes")() && !page.bookmarksShown }, "Back to the help")
        },
        function() { ask(page, "location.hash = '#shortcuts'; 1") },
        function() { until(at("shortcuts"), "its script still moves in it") }
    ]
}
