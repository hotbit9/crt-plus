// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The empty part of a title bar drawn here, which moves its window: AppKit
// gives a press on it to the window's view, which moves nothing by itself.
import QtQuick

MouseArea {
    // The window it moves.
    required property var movedWindow
    property point _pressedAt
    property bool _moving: false

    onPressed: function(mouse) {
        _pressedAt = Qt.point(mouse.x, mouse.y)
        _moving = false
    }
    onPositionChanged: function(mouse) {
        if (_moving || !pressed) return
        if (Math.abs(mouse.x - _pressedAt.x) + Math.abs(mouse.y - _pressedAt.y) <= 3) return
        _moving = true
        // Here and now, not on a later turn: AppKit moves the window only
        // while the mouse event that led here is the one it is handling.
        movedWindow.startSystemMove()
    }
}
