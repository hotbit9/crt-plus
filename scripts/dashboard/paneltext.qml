// Copyright (c) 2027 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The text of a terminal in the Dashboard's window (SessionView). A bitmap
// font: each of its pixels one of the texture's, as in the pane, also once the
// text has moved and in a wider font, and not antialiased, whatever font the
// pane beside it has. Another font: a texture as large as the terminal, and
// antialiased, beside a bitmap one. With no daemon. cocoa only.
//   PICTURES=<folder>   keeps what the window shows
import QtQuick
import QtQuick.Window
DashboardDriver {
    id: t
    readonly property string pictures: probe.env("PICTURES")
    property var shell: null
    property var other: null
    property real wide: 0
    readonly property var panel: app.dashboardPanel
    function view() { return panel ? all(panel.contentItem, function(i) { return i.pixelWidth !== undefined && i.zoomBy !== undefined }, true)[0] || null : null }
    /// The built-in profile Amber for `leaf`, in `bitmap`, a bitmap font, or in
    /// one that is none.
    function give(leaf, bitmap) {
        var list = app.appSettings.profilesList
        for (var i = 0; i < list.count; i++) if (list.get(i).text === "Amber") {
            var o = JSON.parse(noEffects(list.get(i).obj_string))
            o.fontName = bitmap || "TERMINESS"
            o.rasterization = bitmap ? 0 : 4
            return app.giveProfile(leaf, i, JSON.stringify(o))
        }
        check(false, "a built-in profile Amber")
    }
    function texture(d) { return d.textureSize.width + "x" + d.textureSize.height }
    /// The window's terminal and the pane's, each with the texture `bitmap`
    /// wants.
    function sharp(bitmap, what) {
        var d = view().children[1], by = bitmap ? panel.screen.devicePixelRatio : 1
        same([d.lowResolutionFont, display(shell).lowResolutionFont].join(), [bitmap, bitmap].join(), what + ": a bitmap font or not, as the pane's")
        same(texture(d), d.width / by + "x" + d.height / by, what + ": its texture")
        same([d.antialiasText, display(shell).antialiasText, display(other).antialiasText].join(), [!bitmap, !bitmap, bitmap].join(), what + ": antialiased, each terminal as its own font is")
    }
    function picture(name) { if (pictures) probe.pictureOfWindow(panel, 0, 0, panel.width, panel.height, pictures + "/paneltext-" + name + ".png") }

    steps: [
        function() { a = app.windows[0]; a.width = 1300; a.height = 820; probe.activate(a); until(function() { return ready(a, 0) }, "the shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "one beside it") },
        function() { shell = leaves(a, 0)[0]; other = leaves(a, 0)[1]; give(shell, "TERMINESS_SCALED"); pause(800) },
        function() { give(other, ""); pause(800) },
        function() { tabsOf(a).dashboardShown = true; until(function() { return dash(a) && dash(a).isOpen && inPage("return " + cardOfPane(shell) + " ? 1 : 0") === "1" }, "the Dashboard") },
        function() { pause(500) },
        function() { dash(a).asked({ "do": "chat", id: shell.terminal.dashboardId, x: 300, y: 200, w: 160, h: 52, right: 1100 }); until(function() { return view() && view().children[1].width > 50 }, "the window on the shell") },
        function() { panel.width = 620; panel.height = 300; type(shell, "seq 1 200\n"); pause(900) },
        function() { check(view()._at.y > 0, "its text has moved up"); sharp(true, "a bitmap font"); picture("bitmap") },
        function() { view().zoomBy(3); pause(500) },
        function() { view()._panned = true; view()._at = Qt.point(view()._end.x / 2, view()._end.y / 2); pause(300) },
        function() { sharp(true, "larger, and moved by the person"); view().actualSize(); wide = view().children[1].width; give(shell, "COMMODORE_64_SCALED"); pause(1000) },
        function() { check(view().children[1].width > wide, "a wider bitmap font: a wider terminal"); sharp(true, "in that font"); picture("wider") },
        function() { give(shell, ""); pause(800) },
        function() { give(other, "TERMINESS_SCALED"); pause(800) },
        function() { sharp(false, "another font"); picture("other") }
    ]
}
