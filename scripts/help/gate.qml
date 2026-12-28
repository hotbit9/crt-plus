// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Which navigations bring up the app's own pages, the help and the bookmarks
// manager: the app's own, and none that a web page (server.py) starts, in any
// of the ways it has; nor does the app's leave for one of the two let a page go
// to the other.
import QtQuick
HelpDriver {
    id: t
    property var leaf: null
    property var page: null
    property int came: 0        // times one of the app's pages came up
    property var made: ({ n: 0 })   // the pages of the test, counted for their names
    readonly property string server: probe.env("SERVER")
    Connections {
        target: t.page
        function onUrlChanged() { t._look() }
        function onTitleChanged() { t._look() }
        function onLoadingChanged() { t._look() }
    }
    // By its title, or its address once nothing loads: WebKit names where a
    // redirect goes until it is refused, for a millisecond or two (measured, so
    // too for a mailto: one), with the page there was still in place.
    function _look() { if (!page.loading && /^crtplus:/.test(String(page.url)) || page.title === "CRT Plus Help" || page.title === "Bookmarks") came++ }
    function pageUrl(name, to) { return server + "/page?n=" + name + "&to=" + encodeURIComponent(to || "") }
    function on(name) { return page.title === "Page " + name && !page.loading }
    function open(name, to) { return function() { page.openAddress(pageUrl(name, to)); until(function() { return on(name) }, "page " + name) } }

    /// From a page of its own, `js` run in it: `to` does not come up, and that
    /// page, or the one titled `after`, stays.
    function blocked(what, to, js, ms, after) {
        var name = "b" + (++made.n)
        return [
            open(name, to),
            function() { came = 0; page.runJavaScript(js + "; 1", function() {}); pause(ms || 500) },
            function() { ask(page, "location.protocol + document.title") },
            function() { same(came + " " + String(answer.value).replace(name, "x"), "0 http:" + (after || "Page x"), "refused: " + what + " to " + to) }
        ]
    }
    function ways(to) {
        var q = JSON.stringify(to), enc = encodeURIComponent(to), out = []
        for (var w of [
            ["a link clicked", "document.getElementById('link').click()"],
            ["a link to a new window", "document.getElementById('blank').click()"],
            ["a link that downloads", "document.getElementById('save').click()"],
            ["location.href", "location.href = " + q],
            ["location.replace", "location.replace(" + q + ")"],
            ["window.open", "window.open(" + q + ")"],
            ["a form", "document.getElementById('get').submit()"],
            ["a form posted", "document.getElementById('post').submit()"],
            ["a refresh", "location.href = '/meta?to=" + enc + "'", 900, "Meta"],
            ["a 302 redirect", "location.href = '/redirect?code=302&to=" + enc + "'", 900],
            ["a 307 redirect", "location.href = '/redirect?code=307&to=" + enc + "'", 900],
            ["a frame that moves the page", "location.href = '/frame?to=" + enc + "'", 900, "Frame"]
        ]) out = out.concat(blocked(w[0], to, w[1], w[2], w[3]))
        return out.concat([
            open("f" + made.n, to),
            function() { ask(page, "var f = document.createElement('iframe'); f.src = " + q + "; document.body.append(f); 1") },
            function() { pause(500) },
            // Its first, empty document is the page's own; the app's page would not be.
            function() { ask(page, "f.contentDocument ? f.contentDocument.URL : 'another page'") },
            function() { same(answer.value, "about:blank", "refused: a frame of " + to) },
            // A window opened on it is none, and one the page opened on a page
            // of its own does not go there.
            function() { ask(page, "var none = window.open(" + q + "), w = window.open('/page?n=w'); String(none) + !!w") },
            function() { same(answer.value, "nulltrue", "refused: a new window on " + to); pause(500) },
            function() { ask(page, "w.location.href = " + q + "; 1"); pause(500) },
            function() { ask(page, "w.document.title + w.location.protocol") },
            function() { same(answer.value, "Page whttp:", "refused: a window the page opened to " + to); ask(page, "w.close(); 1") }
        ])
    }
    /// Through the page's history: `to` lies one step back, the app's own.
    function steps_(to, shownTitle) {
        var name = "h" + (++made.n)
        return [
            function() { page.openAddress(to); until(function() { return page.title === shownTitle && !page.loading }, to + ", opened by the app") },
            open(name, to),
            function() { came = 0; page.runJavaScript("history.back(); 1", function() {}); pause(700) },
            function() { same(came + " " + on(name), "0 true", "refused: a page's step back to " + to); page.runJavaScript("location.href = " + JSON.stringify(to) + "; 1", function() {}); pause(500) },
            function() { same(came + " " + on(name), "0 true", "refused: its going there once that was refused"); page.goBack(); until(function() { return page.title === shownTitle && !page.loading }, "the toolbar's Back to it") },
            function() { page.goForward(); until(function() { return on(name) }, "and Forward from it") }
        ]
    }

    steps: [
        first,
        function() {
            leaves(a, 0)[0].split(Qt.Horizontal, { paneKind: "browser", url: pageUrl("start") })
            leaf = pages(0)[0]; page = leaf.browser
            until(function() { return on("start") }, "a web page")
        }
    ].concat(ways(helpUrl), ways(helpUrl + "#shortcuts"), ways(managerUrl), steps_(helpUrl, "CRT Plus Help"), steps_(managerUrl, "Bookmarks"), [
        // Steps between places in the help, which WebKit asks nobody about,
        // then a web page: no leave is left over for it.
        function() { page.openAddress(helpUrl); until(function() { return shown(page) }, "the help") },
        function() { page.openAddress(helpUrl + "#panes"); until(function() { return page.address === helpUrl + "#panes" && shown(page) }, "a section") },
        function() { page.goBack(); until(function() { return page.address === helpUrl }, "back within it") },
        function() { ask(page, "location.href = '" + pageUrl("after", helpUrl) + "'; 1") },
        function() { until(function() { return on("after") }, "a web page, by the help's link") },
        function() { came = 0; page.runJavaScript("history.back(); 1", function() {}); pause(700) },
        function() { same(came + " " + on("after"), "0 true", "refused: that page's step back to the help") },
        // The app's leave for one of them, unused: stopped at once, it goes to
        // neither.
        open("stopped", managerUrl),
        function() {
            page.url = helpUrl; page.stop(); came = 0
            page.runJavaScript("location.href = '" + helpUrl + "'; 1", function() {})
            pause(700)
        },
        function() { ask(page, "document.title") },
        function() { same(answer.value, "Page stopped", "refused: the help, once the app's load of it was stopped") },
        // While the app's load of one of them waits for WebKit's question, the
        // other may not come up in its place, nor may a link go to it: asked
        // of the page itself, a page of the test's being too late or too
        // early to try. And the load goes ahead.
        open("waiting", managerUrl),
        function() {
            page.openAddress(helpUrl)
            check(!probe.mayGo(page, managerUrl, -1), "refused: the manager, by the leave for the help")
            check(!probe.mayGo(page, helpUrl, 0), "refused: the help, for a link")
            until(function() { return shown(page) && page.address === helpUrl }, "the help, its leave not spent")
        },
        open("waiting too", helpUrl),
        function() {
            leaf.openBookmarksManager(page)
            check(!probe.mayGo(page, helpUrl, -1), "refused: the help, by the leave for the manager")
            until(function() { return page.bookmarksShown && page.title === "Bookmarks" && !page.loading }, "the manager, its leave not spent")
        },
        open("last", managerUrl),
        // And the manager still opens as the person opens it.
        function() { leaf.openBookmarksManager(page); until(function() { return page.bookmarksShown && page.title === "Bookmarks" && !page.loading }, "Bookmarks > Manage") },
        function() { ask(page, "document.querySelectorAll('.root, .root .name').length > 0") },
        function() { same(answer.value, true, "with its bookmarks"); page.reload(); pause(700) },
        function() { check(page.bookmarksShown && page.title === "Bookmarks", "and Reload brings it back") }
    ])
}
