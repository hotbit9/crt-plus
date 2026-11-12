/*******************************************************************************
* Copyright (c) 2026 "Alex Fabri"
* https://crtplus.fromhelloworld.com
* https://github.com/hotbit9
*
* This file is part of CRT Plus.
*
* CRT Plus is free software: you can redistribute it and/or modify
* it under the terms of the GNU General Public License as published by
* the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
* GNU General Public License for more details.
*
* You should have received a copy of the GNU General Public License
* along with this program.  If not, see <http://www.gnu.org/licenses/>.
*******************************************************************************/
import QtQuick

import "utils.js" as Utils

// How far a window's tab sidebar is in, and when the tabs beside it make room
// for it (TerminalTabs).
//
// While the sidebar slides, the tabs are moved beside it as a whole and keep
// their size: they are laid out again once, when the sidebar is all the way
// in, or as it starts to go out. Laying them out on every frame would resize
// every terminal on every frame, and each one then reallocates its textures
// and paints itself again (TerminalDisplay::geometryChange).
QtObject {
    id: slide

    // 0 hidden, 1 shown, and between while the sidebar slides.
    property real reveal: 0
    // Whether the tabs leave the sidebar's width free, and the tab strip, when
    // it goes with the sidebar, has gone.
    property bool laidOut: false
    // For a whole slide; a slide turned back part way takes its share of it.
    property int duration: Utils.sidebarMotionDuration

    /// Show or hide the sidebar: sliding when `animated`, else at once.
    function follow(shown, animated) {
        _animation.stop()
        var to = shown ? 1 : 0
        // Going out, the tabs take the whole width at once, still beside the
        // sidebar, and move left with it.
        if (!shown) laidOut = false
        if (!animated || reveal === to) {
            reveal = to
            laidOut = shown
            return
        }
        _showing = shown
        _animation.from = reveal
        _animation.to = to
        _animation.duration = Math.max(1, Math.round(duration * Math.abs(to - reveal)))
        _animation.start()
    }

    property bool _showing: false
    property NumberAnimation _animation: NumberAnimation {
        target: slide
        property: "reveal"
        easing.type: Easing.OutCubic
        // Not on stop(): a slide turned back part way is followed by another.
        onFinished: if (slide._showing) slide.laidOut = true
    }
}
