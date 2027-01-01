// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's terminal in the Dashboard's window (DashboardPanel), to read and
// type in, while the pane goes on showing it too: one more view of its session
// (TerminalDisplay::onlooker), which leaves the session at the pane's size.
// All of its columns and rows are there, in the pane's font and colors, the
// text as small as it takes for the columns to fit, down to a size still read;
// what is out of view then, on either side or above, is panned to, and the
// program's cursor is kept in view as it moves. A click opens a web link or a
// file as one in the pane does (PreprocessedTerminal).
import QtQuick
import QtQuick.Window
import QMLTermWidget 2.0

FocusScope {
    id: view

    /// The pane's terminal (TerminalContainer).
    property Item terminal: null
    readonly property Item _display: terminal ? terminal.display : null
    /// What it keeps free inside the frame it is drawn in (ChatScreen.margin).
    property size screenMargin: Qt.size(0, 0)
    readonly property real sideMargin: 0

    /// A right click, at (x, y) of it.
    signal menuWanted(real x, real y)

    function takeKeyboard() { kterminal.forceActiveFocus() }
    function pressedAround(area, mouse) { takeKeyboard() }

    /// The text's zoom, kept with the terminal in steps of a tenth, a pinch's
    /// in between.
    readonly property real zoom: terminal ? Math.max(_leastZoom, Math.min(_mostZoom, Math.pow(1.1, terminal.sessionZoom))) : 1
    readonly property real _leastZoom: 0.5
    readonly property real _mostZoom: 3
    function zoomBy(steps) { _zoomTo(zoom * Math.pow(1.1, steps)) }
    function actualSize() { _zoomTo(1) }
    function _zoomTo(zoom) { terminal.sessionZoom = Math.log(Math.max(_leastZoom, Math.min(_mostZoom, zoom))) / Math.log(1.1) }

    function copy() { kterminal.copyClipboard() }
    function paste() { kterminal.pasteClipboard() }
    /// Whether text of it is selected, read as its menu is asked for.
    readonly property bool hasSelection: _selected
    readonly property alias terminalUsesMouse: kterminal.terminalUsesMouse
    property bool _selected: false

    clip: true

    // The least height of the text on the screen, where the pane's is no less.
    readonly property real _leastText: 10
    readonly property size _room: Qt.size(Math.max(1, width - 2 * screenMargin.width), Math.max(1, height - 2 * screenMargin.height))
    readonly property size _session: kterminal.sessionSize
    readonly property real _fit: {
        if (!_display || _session.width < 1) return 1
        var all = _session.width * _display.fontMetrics.width * terminal.textScale.width
        var least = Math.min(1, _leastText / Math.max(1, terminal.textPixelSize))
        return Math.max(least, Math.min(1, _room.width / Math.max(1, all))) * zoom
    }
    // A bitmap font's pixels are drawn larger or smaller, another font at
    // another size.
    readonly property bool _bitmap: !!_display && _display.lowResolutionFont
    /// How many points one of the display's pixels takes.
    readonly property real pixelWidth: terminal ? terminal.textScale.width * (_bitmap ? _fit : 1) : 1
    readonly property real pixelHeight: terminal ? terminal.textScale.height * (_bitmap ? _fit : 1) : 1

    // Where the part in view starts, in points of the whole.
    property point _at: Qt.point(0, 0)
    readonly property point _end: Qt.point(Math.max(0, kterminal.width * pixelWidth - _room.width),
                                           Math.max(0, kterminal.height * pixelHeight - _room.height))
    // The person panned: the cursor is kept in view again once they type.
    property bool _panned: false
    function _follow() {
        if (_panned) {
            _at = Qt.point(Math.min(_at.x, _end.x), Math.min(_at.y, _end.y))
            return
        }
        // A few cells past it, for what a program has beside and under it.
        var cell = kterminal.cursorCell()
        _at = Qt.point(Math.max(0, Math.min(_end.x, (cell.x + 4) * kterminal.fontMetrics.width * pixelWidth - _room.width)),
                       Math.max(0, Math.min(_end.y, (cell.y + 4) * kterminal.fontMetrics.height * pixelHeight - _room.height)))
    }
    on_EndChanged: _follow()
    function _typed() {
        _panned = false
        _follow()
    }

    Rectangle {
        anchors.fill: parent
        color: kterminal.plainBackgroundColor
    }

    QMLTermWidget {
        id: kterminal
        focus: true
        // Before its session: it is taken as it is told of it.
        onlooker: true
        x: view.screenMargin.width - view._at.x
        y: view.screenMargin.height - view._at.y
        // As large as the session, and a pixel round it (its own margin).
        width: _even(view._session.width * fontMetrics.width + 2)
        height: _even(view._session.height * fontMetrics.height + 2)
        function _even(size) { return Math.ceil(size / Screen.devicePixelRatio) * Screen.devicePixelRatio }
        transformOrigin: Item.TopLeft
        transform: Scale { xScale: view.pixelWidth; yScale: view.pixelHeight }

        // As the pane's, whatever changes there.
        font: Qt.font({ family: view._display ? view._display.font.family : "Menlo",
                        pixelSize: !view._display ? 12 : view._bitmap ? view._display.font.pixelSize
                                                       : Math.max(4, Math.round(view._display.font.pixelSize * view._fit)) })
        lineSpacing: !view._display ? 0 : view._bitmap ? view._display.lineSpacing : Math.round(view._display.lineSpacing * view._fit)
        lowResolutionFont: view._bitmap
        // Not as the pane's: its pixels are scaled here, and by no whole number.
        smooth: true
        antialiasText: !view._bitmap
        enableBold: !view._bitmap
        enableItalic: !view._bitmap
        textureSize: Qt.size(width / (view._bitmap ? Screen.devicePixelRatio : 1), height / (view._bitmap ? Screen.devicePixelRatio : 1))
        fullCursorHeight: true
        blinkingCursor: !!view._display && view._display.blinkingCursor
        keyboardCursorShape: view._display ? view._display.keyboardCursorShape : 0
        cursorCharacter: view._display ? view._display.cursorCharacter : ""
        colorScheme: view._display ? view._display.colorScheme : "cool-retro-term"
        defaultForegroundColorEnabled: !!view._display && view._display.defaultForegroundColorEnabled
        defaultForegroundColor: view._display ? view._display.defaultForegroundColor : "white"
        defaultBackgroundColor: view._display ? view._display.defaultBackgroundColor : "black"
        keyboardCursorColorEnabled: !!view._display && view._display.keyboardCursorColorEnabled
        keyboardCursorColor: view._display ? view._display.keyboardCursorColor : "white"

        onImagePainted: view._follow()
        onWebLinkActivated: function(url) {
            if (appSettings.browserOpensLinks && !area._external) view.terminal.webLinkRequested(String(url))
            else Qt.openUrlExternally(url)
        }
        Component.onCompleted: if (view._display) session = view._display.session
    }
    Connections {
        target: view._display ? view._display.session : null
        function onTermKeyPressed() { if (kterminal.activeFocus) Qt.callLater(view._typed) }
    }

    // A trackpad's pinch, as in the Chat View (RepliesView). Where the person
    // has panned to, what the fingers are over stays there.
    PinchHandler {
        target: null
        onScaleChanged: function(delta) {
            var was = kterminal.height * view.pixelHeight, at = centroid.position
            view._zoomTo(view.zoom * delta)
            var by = kterminal.height * view.pixelHeight / was
            if (view._panned) view._at = Qt.point(Math.max(0, (view._at.x + at.x) * by - at.x), Math.max(0, (view._at.y + at.y) * by - at.y))
            view._follow()
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        hoverEnabled: true
        cursorShape: kterminal.terminalUsesMouse ? Qt.ArrowCursor : Qt.IBeamCursor
        property bool _menuOpen: false
        function _cell(mouse) { return kterminal.mapFromItem(area, mouse.x, mouse.y) }
        // A click with no key held on what opens in a pane, a web link or a
        // file on this Mac, each while its setting is on: opened once the time
        // for a double click has passed with no second one, and no drag.
        property bool _external: false
        property string _opens: ""
        property point _pressAt
        function _opensAt(at) {
            if (appSettings.browserOpensLinks && kterminal.hotSpotTypeAt(at.x, at.y) === 1 /* Link */
                    && /^(https?:\/\/|www\.)/i.test(kterminal.hotSpotTextAt(at.x, at.y))) return "link"
            return appSettings.filePaneOpensFiles && !view.terminal.runsElsewhere && _fileAt(at) ? "file" : ""
        }
        function _fileAt(at) {
            var info = kterminal.resolveFilePathInfoAt(at.x, at.y)
            return info.path && !info.isDir ? info : null
        }
        Timer {
            id: clickOpens
            interval: Qt.styleHints.mouseDoubleClickInterval
            property point at
            property string what: ""
            onTriggered: {
                if (area._opensAt(at) !== what) return
                if (what === "link") {
                    kterminal.activateHotSpotAt(at.x, at.y, "click-action")
                    return
                }
                var info = area._fileAt(at)
                view.terminal.fileOpenRequested(info.path, info.line > 0 ? info.line : 0)
            }
        }

        onPressed: function(mouse) {
            view.takeKeyboard()
            clickOpens.stop()
            _opens = ""
            // The menu whatever the program does with the mouse, as in the pane.
            if (mouse.button === Qt.RightButton) {
                _menuOpen = true
                view._selected = kterminal.hasSelection()
                view.menuWanted(mouse.x, mouse.y)
                return
            }
            var at = _cell(mouse)
            // ⌘-click opens a link in the default browser, and a file on this
            // Mac in the editor.
            if (mouse.button === Qt.LeftButton && (mouse.modifiers & Qt.MetaModifier)) {
                if (!view.terminal.runsElsewhere && kterminal.resolveAndOpenFileAt(at.x, at.y)) return
                if (kterminal.hotSpotTypeAt(at.x, at.y) === 1 /* Link */) {
                    _external = true
                    kterminal.activateHotSpotAt(at.x, at.y, "click-action")
                    _external = false
                }
                return
            }
            if (mouse.button === Qt.LeftButton && mouse.modifiers === Qt.NoModifier) _opens = _opensAt(at)
            _pressAt = Qt.point(mouse.x, mouse.y)
            kterminal.simulateMousePress(at.x, at.y, mouse.button, mouse.buttons, mouse.modifiers)
        }
        onReleased: function(mouse) {
            if (mouse.button === Qt.RightButton && _menuOpen) {
                _menuOpen = false
                return
            }
            var at = _cell(mouse)
            kterminal.simulateMouseRelease(at.x, at.y, mouse.button, mouse.buttons, mouse.modifiers)
            if (_opens === "" || mouse.button !== Qt.LeftButton) return
            clickOpens.what = _opens
            clickOpens.at = at
            clickOpens.restart()
            _opens = ""
        }
        onDoubleClicked: function(mouse) {
            clickOpens.stop()
            _opens = ""
            var at = _cell(mouse)
            kterminal.simulateMouseDoubleClick(at.x, at.y, mouse.button, mouse.buttons, mouse.modifiers)
        }
        onPositionChanged: function(mouse) {
            // A drag selects.
            if (Math.abs(mouse.x - _pressAt.x) + Math.abs(mouse.y - _pressAt.y) > 4) _opens = ""
            // Not a drag of the button that opened the menu. The Mac keeps that
            // button's release from the view, so _menuOpen says nothing of a
            // drag after it.
            if (mouse.buttons === Qt.NoButton && !kterminal.terminalUsesMouse || _menuOpen && (mouse.buttons & Qt.RightButton)) return
            var at = _cell(mouse)
            kterminal.simulateMouseMove(at.x, at.y, mouse.button, mouse.buttons, mouse.modifiers)
        }
        // What is out of view is panned to first, then the terminal scrolls:
        // up to its top row, and its history after.
        onWheel: function(wheel) {
            var dx = wheel.pixelDelta.x || wheel.angleDelta.x / 4, dy = wheel.pixelDelta.y || wheel.angleDelta.y / 4
            var x = Math.max(0, Math.min(view._end.x, view._at.x - dx))
            // Scrolled back, it comes down to its last rows before the pan does.
            var back = kterminal.scrollbarCurrentValue < kterminal.scrollbarMaximum
            var pans = dy > 0 ? view._at.y > 0 : dy < 0 && !back && view._at.y < view._end.y
            if (pans || x !== view._at.x) {
                view._panned = true
                view._at = Qt.point(x, pans ? Math.max(0, Math.min(view._end.y, view._at.y - dy)) : view._at.y)
            }
            if (pans || wheel.angleDelta.y === 0) return
            var at = _cell(wheel)
            kterminal.simulateWheel(at.x, at.y, wheel.buttons, wheel.modifiers,
                                    Qt.point(wheel.angleDelta.x, wheel.angleDelta.y * appSettings.scrollSpeed))
        }
    }
}
