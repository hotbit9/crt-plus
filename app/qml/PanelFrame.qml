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
import QtQuick.Shapes

import "utils.js" as Utils

// A frame round a panel, drawn by a profile's own TerminalFrame, flat (no
// screen curvature): Settings > Sidebar > Sidebar Frame round the tab sidebar
// (TabSidebar), Settings > Web > Web Frame round a browser pane's page and
// Settings > Simulator > Simulator Frame round a simulator pane's screen
// (SplitPane). It fills the item; what it frames goes inside frameSide and
// frameTopBottom. Off at Size 0.
// Flat, it is a band of the colour drawn here: TerminalFrame's flat path
// leaves the colour in the inside at alpha 0, which a terminal reads
// through its frame's alpha but which, over the panel, adds to it.
// Its sides are as thick as a terminal's frame at the same Size, a quarter
// of the item's shorter side at most; its top and bottom Top/bottom times
// that. In whole pixels.
Item {
    id: panelFrame

    // The settings, as a profile's Appearance > Frame and Effects > Frame
    // Shininess take them.
    property real frameSizeSetting: 0
    property real topBottomSetting: 1.0
    property color frameColor: "#ffffff"
    property real shininessSetting: 0.2
    property bool solid: false
    property bool flat: false
    // What is inside the frame, for the frame's colour while Solid color is
    // off: its colour, and whether it is dark.
    property color panelColor: "black"
    property bool panelDark: true
    // The inner corners' radius, as Settings > Sidebar > Sidebar Frame,
    // Web > Web Frame and Simulator > Simulator Frame take it (Radius,
    // Utils.panelFrameRadius): 4 pixels unless set, as the sidebar's default
    // is.
    property real radiusSetting: 4 / 120
    // What the frame is drawn on: its band, and the corners of the inside
    // past its inner corners, filled with this colour under it. None
    // (transparent), the default: what is under the item shows there. A
    // frame drawn over what it frames hides with it what is past its inner
    // corners.
    property color backingColor: "transparent"

    readonly property real _frameBorder: {
        var size = Utils.clamp(frameSizeSetting || 0, 0, 1)
        return size > 0 ? Utils.frameSideBorder(Utils.frameSizeFromSetting(size), 1, width, height) : 0
    }
    readonly property real frameSide: Math.round(_frameBorder)
    readonly property real frameTopBottom: Math.round(_frameBorder * Utils.clamp(topBottomSetting, 0.05, 1))
    readonly property bool framed: frameSide > 0
    // The inner corners' radius in pixels: half the inside's shorter side at
    // most, and 0 with no frame. What is inside cuts its corners to it.
    readonly property real innerRadius: framed
        ? Math.min(Utils.panelFrameRadius(radiusSetting),
                   Math.max(0, width - 2 * frameSide) / 2, Math.max(0, height - 2 * frameTopBottom) / 2)
        : 0

    // What TerminalFrame takes from a profile (ProfileSettings), from the
    // settings above, with the panel for the screen. Solid color off, the
    // frame is mostly the panel's colour and text darkened, with a little
    // of the frame colour, as a profile's with no Ambient Light
    // (Utils.frameTint). Shininess lowers the frame's alpha as a profile's
    // does, and a terminal mixes its frame by that alpha over the screen's
    // reflection (terminal_dynamic.frag); the panel is under this one, and
    // its colour is scaled by that alpha so that it mixes the same way. The
    // screen curvature and the border sizes are set on the frame itself
    // (bevelledFrame): TerminalFrame reads none of them from here.
    QtObject {
        id: frameLook
        readonly property color _tint: Utils.frameTint(panelFrame.solid, panelFrame.frameColor,
                                                       panelFrame.panelDark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0, 0, 0, 1),
                                                       panelFrame.panelColor, 0)
        readonly property real frameShininess: Utils.frameShininessFromSetting(Utils.clamp(panelFrame.shininessSetting, 0, 1))
        readonly property bool flatFrame: panelFrame.flat
        readonly property color frameTint: flatFrame ? _tint : Utils.scaleColor(_tint, 1.0 - frameShininess * 0.4)
        // The shader's pixels are (1 + twice the larger share) times the
        // item's.
        readonly property real screenRadius: panelFrame.innerRadius
            * (1 + 2 * Math.max(panelFrame._frameShare.width, panelFrame._frameShare.height))
        readonly property real ambientLight: 0
    }
    // Each border as a share of the inside, along its axis (utils.js
    // frameSizePerAxis), from the whole pixels.
    readonly property size _frameShare: Qt.size(frameSide / Math.max(1, width - 2 * frameSide),
                                                frameTopBottom / Math.max(1, height - 2 * frameTopBottom))

    Loader {
        anchors.fill: parent
        active: panelFrame.framed
        sourceComponent: frameLook.flatFrame ? flatBand : bevelledFrame
    }
    // Under the frame.
    Loader {
        anchors.fill: parent
        z: -1
        active: panelFrame.framed && panelFrame.backingColor.a > 0
        sourceComponent: backing
    }
    Component {
        id: bevelledFrame
        TerminalFrame {
            profileSettings: frameLook
            screenCurvature: 0
            frameSize: panelFrame._frameShare
            viewportSize: Qt.size(width, height)
        }
    }
    Component {
        id: flatBand
        Band { fillColor: frameLook.frameTint }
    }
    Component {
        id: backing
        Band { fillColor: panelFrame.backingColor }
    }
    // The band between the item's edges and the inside, its inner corners
    // rounded to innerRadius, in fillColor: the flat frame, and what a frame
    // is drawn on (backingColor).
    component Band: Shape {
        id: band
        property color fillColor
        preferredRendererType: Shape.CurveRenderer
        // Its outside a pixel past the item's edges and cut there: the
        // renderer softens an edge, which let the panel through the
        // band's outermost pixels.
        clip: true
        ShapePath {
            strokeWidth: -1
            fillColor: band.fillColor
            fillRule: ShapePath.OddEvenFill
            PathRectangle { x: -1; y: -1; width: panelFrame.width + 2; height: panelFrame.height + 2 }
            PathRectangle {
                x: panelFrame.frameSide
                y: panelFrame.frameTopBottom
                width: panelFrame.width - 2 * panelFrame.frameSide
                height: panelFrame.height - 2 * panelFrame.frameTopBottom
                radius: panelFrame.innerRadius
            }
        }
    }
}
