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

// Over what has a frame round it, a pane (SplitPane) or a terminal in the
// Dashboard's window (DashboardPanel): dragging a corner of the frame gives it
// a frame Size of its own (framed): thicker inwards, thinner outwards, the
// screen's corner following the pointer along its diagonal, at the profile's
// (or Settings') Top/bottom share, up to the Settings slider's 1 but never
// down to no frame. Pressed with Command held, a Radius of its own instead:
// rounder inwards, squarer outwards, within the Settings slider's range. A
// double click gives it the profile's (Settings') Size and Radius again. Each
// of the four corners takes it, from a little past the screen's corner out: a
// press on the screen still selects text. Not in the strip at the top (above),
// nor the outermost pixels, where the window's own resize edges may be. Over
// the terminal, whose mouse area takes a press on its frame too.
MouseArea {
    id: corners

    /// The frame: its outer edges in this item (left, top, right, bottom), its
    /// side and top/bottom borders' thickness (side, ends), the latter's share
    /// of the former (ratio: Top/bottom), the window scale a Size gives the
    /// side's at (scale: Utils.frameSideBorder), its inner corners' radius in
    /// pixels as drawn (radius) and the Radius setting that gives a radius in
    /// pixels (radiusSetting): ofPanel, ofProfile. Null for none to drag.
    property var frame: null
    /// The Size and Radius of its own that what it is round has, -1 for none.
    property real ownSize: -1
    property real ownRadius: -1
    /// How much at the top takes no press.
    property real above: 0
    /// Its own Size and Radius from now on, -1 for none.
    signal framed(real size, real radius)
    signal cornerPressed()

    /// `panel`, a PanelFrame, `width` by `height` at (x, y).
    function ofPanel(panel, x, y, width, height) {
        return { left: x, top: y, right: x + width, bottom: y + height,
                 side: panel.frameSide, ends: panel.frameTopBottom,
                 ratio: Utils.clamp(panel.topBottomSetting, 0.05, 1), scale: 1,
                 radius: panel.innerRadius, radiusSetting: Utils.panelFrameRadiusSetting }
    }
    /// The frame of `profile` round its terminal, `width` by `height` under
    /// `top`, worked out from that size as the terminal works its frame out
    /// (ShaderTerminal.frameSize).
    function ofProfile(profile, top, width, height) {
        var scale = terminalWindow.normalizedWindowScale
        var side = profile.frameSize > 0 ? Utils.frameSideBorder(profile.frameSize, scale, width, height) : 0
        return { left: 0, top: top, right: width, bottom: top + height,
                 side: side, ends: side * profile._frameTopBottom, ratio: profile._frameTopBottom, scale: scale,
                 radius: profile.screenRadius, radiusSetting: Utils.screenRadiusSetting }
    }

    enabled: (!!frame && frame.side > 0) || pressed
    hoverEnabled: true
    // The corner under a point: { right, bottom } (which corner), or null.
    function cornerAt(x, y) {
        var f = frame
        if (!f || !(f.side > 0)) return null
        if (y < above) return null
        // How far past the screen's corner each border is taken, and the
        // outer edge left alone.
        var reach = 12
        var edgeX = Math.min(3, f.side / 2), edgeY = Math.min(3, f.ends / 2)
        var right = x >= (f.left + f.right) / 2, bottom = y >= (f.top + f.bottom) / 2
        // Distances in from the corner's outer edges
        var dx = right ? f.right - x : x - f.left
        var dy = bottom ? f.bottom - y : y - f.top
        if (dx < edgeX || dy < edgeY || dx > f.side + reach || dy > f.ends + reach) return null
        if (dx > f.side && dy > f.ends) return null   // the screen
        return { right: right, bottom: bottom }
    }
    containmentMask: QtObject {
        function contains(point: point) : bool {
            return !!corners.cornerAt(point.x, point.y)
        }
    }
    cursorShape: _hovered && _hovered.right !== _hovered.bottom ? Qt.SizeBDiagCursor : Qt.SizeFDiagCursor
    property var _hovered: null
    onPositionChanged: function(mouse) {
        if (!pressed) {
            _hovered = cornerAt(mouse.x, mouse.y)
            return
        }
        if (!_pressedCorner) return
        // Command pressed or let go during the drag: the drag goes on
        // from here, changing the other, from the frame as it is now.
        var radiusDrag = (mouse.modifiers & Qt.MetaModifier) !== 0
        if (radiusDrag !== _radiusDrag) {
            _radiusDrag = radiusDrag
            _pressedAt = Qt.point(mouse.x, mouse.y)
            _pressedFrame = frame
            _dragging = true
            return
        }
        var f = _pressedFrame, c = _pressedCorner
        if (!f) return
        // How far the pointer went in from where it was pressed (or
        // Command last changed), on each axis, toward the screen
        var inX = (_pressedAt.x - mouse.x) * (c.right ? 1 : -1)
        var inY = (_pressedAt.y - mouse.y) * (c.bottom ? 1 : -1)
        if (!_dragging && Math.abs(inX) < 3 && Math.abs(inY) < 3) return
        _dragging = true
        if (_radiusDrag) {
            // The middle of the corner's curve, (1 - √½) of the radius in
            // from the screen's corner on each axis, follows the pointer
            // along the corner's diagonal: the curve is round whatever
            // the Top/bottom share.
            var curveIn = (inX + inY) / 2
            framed(ownSize, f.radiusSetting(f.radius + curveIn / (1 - Math.SQRT1_2)))
            return
        }
        var along = (inX + f.ratio * inY) / (1 + f.ratio * f.ratio)
        // Never thinner than 4 (or than it was, if thinner): the frame
        // stays, and its corners with it.
        var thinnest = Math.min(4, f.side)
        framed(Utils.frameSettingForSideBorder(Math.max(thinnest, f.side + along), f.scale), ownRadius)
    }
    // Where it was pressed, the frame then, which corner, and whether
    // Command is held (Meta here: AA_MacDontSwapCtrlAndMeta), the drag
    // changing the Radius while it is and the Size while not; no corner
    // after a double click, so a move before letting go sets nothing
    // again. A pointer that has not yet gone 3 pixels sets nothing
    // either, so a click that slips gives the pane nothing of its own.
    property point _pressedAt
    property var _pressedFrame: null
    property var _pressedCorner: null
    property bool _radiusDrag: false
    property bool _dragging: false
    onPressed: function(mouse) {
        _pressedAt = Qt.point(mouse.x, mouse.y)
        _pressedFrame = frame
        _pressedCorner = cornerAt(mouse.x, mouse.y)
        _radiusDrag = (mouse.modifiers & Qt.MetaModifier) !== 0
        _hovered = _pressedCorner
        _dragging = false
        cornerPressed()
    }
    onDoubleClicked: {
        _pressedCorner = null
        framed(-1, -1)
    }
}
