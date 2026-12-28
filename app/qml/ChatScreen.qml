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
import CoolRetroTerm 1.0

import "utils.js" as Utils

// A pane's Chat View (`view`, RepliesView) drawn as its terminal is, through
// the terminal's own shaders (ShaderTerminal), in its profile's frame and with
// its effects. The view lies in the frame's opening, where TerminalContainer
// puts it by borderSide and borderTopBottom, and a picture of it is drawn
// bent, with the frame round it. The view itself is hidden by that, and still
// takes what the person does, where it is seen (CurvedPointer, `curvature`
// and `frameSize`). At the screen's own resolution, unlike a terminal whose
// font is a low resolution one. The Dashboard's window draws a pane's terminal
// so too (DashboardPanel, SessionView), in place of its Chat View.
Item {
    id: chatScreen

    /// The pane's terminal (TerminalContainer), which it covers.
    property Item terminal: null
    /// Its Chat View while it is loaded.
    property Item view: null
    property QtObject profileSettings: terminal.profileSettings

    /// Whether parts of the view may keep their own colors (ShaderTerminal).
    property bool ownColors: true
    /// The terminal's, for the same lines of the raster and grain, as much of
    /// them as goes into this size.
    property size virtualResolution: _share(terminal.virtualResolution)
    property size screenResolution: _share(terminal.screenResolution)
    function _share(size) {
        return Qt.size(size.width * width / Math.max(1, terminal.width), size.height * height / Math.max(1, terminal.height))
    }
    /// The picture's size in pixels, where it is not the view's own.
    property size textureSize: Qt.size(0, 0)

    /// The thickness of the frame, as the terminal's is, in whole pixels of
    /// the display: with no curvature a pixel of the view is then one of the
    /// screen's, and its text as sharp as with no frame.
    readonly property real borderSide: _whole(Utils.frameSideBorder(profileSettings.frameSize, terminalWindow.normalizedWindowScale, width, height))
    readonly property real borderTopBottom: _whole(borderSide * profileSettings._frameTopBottom)
    function _whole(length) { return Math.round(length * Screen.devicePixelRatio) / Screen.devicePixelRatio }

    readonly property Item screen: tube
    readonly property alias curvature: tube.screenCurvature
    readonly property alias frameSize: tube.frameSize

    /// What the view keeps free inside the frame: at its top and bottom what a
    /// terminal does (its profile's margin, which clears the frame's round
    /// corners), and at its sides what is more than the view's own.
    readonly property size margin: Qt.size(_banded ? profileSettings.margin : Math.max(0, profileSettings.margin - (view ? view.sideMargin : 0)),
                                           profileSettings.margin)
    // A terminal in its own colors has its margin in its frame's
    // (terminal_dynamic.frag, marginFraction): so has the view, all round it,
    // where that is not its background's.
    readonly property bool _banded: profileSettings.preserveAnsiColors && !Qt.colorEqual(profileSettings.frameColor, profileSettings.backgroundColor)

    // Nothing reaches the terminal under the frame: a press there is one on
    // the view beside it.
    MouseArea {
        id: frameArea
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onPressed: function(mouse) { if (chatScreen.view) chatScreen.view.pressedAround(frameArea, mouse) }
        onWheel: function(wheel) { wheel.accepted = true }
    }

    ShaderTerminal {
        id: tube
        anchors.fill: parent
        profileSettings: chatScreen.profileSettings
        // Faded in and out as the view would be: a picture of it has its
        // opacity not in it.
        opacity: chatScreen.view ? chatScreen.view.opacity : 0
        visible: opacity > 0
        blending: opacity < 1
        screenOpacity: 1
        ownColors: chatScreen.ownColors

        frameSize: Qt.size(chatScreen.borderSide / Math.max(1, width - 2 * chatScreen.borderSide),
                           chatScreen.borderTopBottom / Math.max(1, height - 2 * chatScreen.borderTopBottom))
        marginFraction: chatScreen._banded && chatScreen.view
            ? Qt.size(chatScreen.margin.width / Math.max(1, chatScreen.view.width), chatScreen.margin.height / Math.max(1, chatScreen.view.height))
            : Qt.size(0, 0)
        source: viewSource
        burnInEffect: burnIn
        bloomSource: bloomEffect.bloomSource
        virtualResolution: chatScreen.virtualResolution
        screenResolution: chatScreen.screenResolution

        ShaderEffectSource {
            id: viewSource
            sourceItem: chatScreen.view
            textureSize: chatScreen.textureSize
            hideSource: true
            visible: false
            smooth: true
            wrapMode: ShaderEffectSource.Repeat
        }

        BloomEffect {
            id: bloomEffect
            active: chatScreen.terminal.loadBloomEffect
            // There as the view fades in.
            asynchronous: false
            source: viewSource
        }

        Item {
            width: Math.round((chatScreen.view ? chatScreen.view.width : 0) * Screen.devicePixelRatio * appSettings.burnInQuality)
            height: Math.round((chatScreen.view ? chatScreen.view.height : 0) * Screen.devicePixelRatio * appSettings.burnInQuality)
            BurnInEffect {
                id: burnIn
                profileSettings: chatScreen.profileSettings
                source: viewSource
            }
        }

        RenderGate {
            id: renderGate
            profileSettings: chatScreen.profileSettings
            shown: tube.visible
            burnInEffect: burnIn
        }
        PaintWatcher {
            parent: chatScreen.view
            onPainted: {
                renderGate.painted()
                burnIn.painted()
            }
        }
    }
}
