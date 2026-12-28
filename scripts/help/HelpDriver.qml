// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What the tests of the help have in common.
import QtQuick
import "../move-tab" as MoveTab
MoveTab.Driver {
    id: h
    readonly property string helpUrl: "crtplus://help/"
    readonly property string managerUrl: "crtplus://bookmarks/"
    property var a: null
    property var answer: null

    function first() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") }
    function menu(title) { check(probe.fireMenuItem("Help", title), "Help > " + title + " is there") }
    function pages(row) { return leaves(a, row).filter(function(l) { return !!l.browser }) }
    /// The panes of the tab that show the help.
    function helps(row) { return pages(row).filter(function(l) { return l.browser.address.indexOf(helpUrl) === 0 }) }
    function shown(page) { return !page.loading && page.title === "CRT Plus Help" }
    /// What `js`, an expression, gives in `page`, as `answer.value`.
    function ask(page, js) {
        answer = null
        page.runJavaScript(js, function(v, e) { answer = { value: v, error: e } })
        until(function() { return answer !== null }, "the page's answer")
    }
}
