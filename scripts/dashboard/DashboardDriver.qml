// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Driver.qml, with what the Dashboard's tests find in a window and do in the
// page of its Dashboard.
import QtQuick
import "../move-tab"
Driver {
    property var a   // the window whose Dashboard's page inPage and click reach
    /// `win`'s Dashboard (Dashboard.qml); null until it is made.
    function dash(win) { return all(win.contentItem, function(i) { return i.setOpen !== undefined && i.showView !== undefined }, true)[0] || null }
    /// `win`'s Dashboard button, in its window bar.
    function button(win) { return all(win.contentItem.parent, function(i) { return i.symbol === "crtplus.dashboard" && i.lit !== undefined }, true)[0] }
    /// What `js` returns, run in the page.
    function inPage(js) { return probe.inDashboard(a, js) }
    /// The card of the pane with this id in the Dashboard, as the page's JS
    /// finds it.
    function card(id) { return "[...document.querySelectorAll('#groups .n')].filter(e => e.dataset.id === '" + id + "')[0]" }
    /// The card of `leaf`'s pane, a terminal's or a file's.
    function cardOfPane(leaf) { return card(leaf.terminal ? leaf.terminal.dashboardId : leaf.fileView.fileId) }
    /// The middle of what `selector`, the page's JS, finds: [x, y].
    function middleOf(selector) { return JSON.parse(inPage("const r = " + selector + ".getBoundingClientRect(); return JSON.stringify([r.x + r.width / 2, r.y + r.height / 2])")) }
    /// The person's click in the middle of what `selector` finds.
    function click(selector) { var at = middleOf(selector); probe.clickDashboard(a, at[0], at[1]) }
}
