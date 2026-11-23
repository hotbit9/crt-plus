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
import QtQuick 2.2
import QtQuick.Controls 2.1
import QtQuick.Layouts 1.1

import "Components"

// A frame's controls, for a profile's frame (Settings > Appearance > Frame)
// and the panels' (Settings > Sidebar > Sidebar Frame, Web > Web Frame,
// Simulator > Simulator Frame): Size,
// Top/bottom (only with a frame), Solid color and Flat (only solid). Radius,
// Shininess and the colour are rows here only where the page asks for them: a
// profile has them in Settings > Appearance > Screen, Effects and Appearance >
// Colors.
//
// The caller binds each value to its setting, and writes the setting from the
// matching new… signal. Every change is sent, also one that came in from the
// setting, which written back changes nothing.
GridLayout {
    id: controls
    columns: 2

    property real frameSize
    property real topBottom
    property real radius
    property real shininess
    property color frameColor
    property bool solid
    property bool flat

    property bool hasRadius: false
    property bool hasShininess: false
    property bool hasColor: false

    signal newFrameSize(real value)
    signal newTopBottom(real value)
    signal newRadius(real value)
    signal newShininess(real value)
    signal newFrameColor(color value)
    signal newSolid(bool value)
    signal newFlat(bool value)

    Label {
        text: qsTr("Size")
    }
    SimpleSlider {
        Layout.fillWidth: true
        onValueChanged: controls.newFrameSize(value)
        Binding on value { value: controls.frameSize }
    }
    Label {
        text: qsTr("Top/bottom")
    }
    SimpleSlider {
        Layout.fillWidth: true
        minimumValue: 0.05
        stepSize: 0.01
        enabled: controls.frameSize > 0
        onValueChanged: controls.newTopBottom(value)
        Binding on value { value: controls.topBottom }
    }
    Label {
        visible: controls.hasRadius
        text: qsTr("Radius")
    }
    SimpleSlider {
        visible: controls.hasRadius
        Layout.fillWidth: true
        enabled: controls.frameSize > 0
        onValueChanged: controls.newRadius(value)
        Binding on value { value: controls.radius }
    }
    Label {
        visible: controls.hasShininess
        text: qsTr("Shininess")
    }
    SimpleSlider {
        visible: controls.hasShininess
        Layout.fillWidth: true
        onValueChanged: controls.newShininess(value)
        Binding on value { value: controls.shininess }
    }
    ColorButton {
        visible: controls.hasColor
        name: qsTr("Frame Color")
        height: 50
        Layout.fillWidth: true
        Layout.columnSpan: 2
        onColorSelected: function(picked) { controls.newFrameColor(picked) }
        color: controls.frameColor
    }
    // Unticking Solid color unticks Flat too: a flat frame is a solid one.
    StyledCheckBox {
        text: qsTr("Solid color")
        Layout.columnSpan: 2
        onCheckedChanged: {
            controls.newSolid(checked)
            if (!checked)
                controls.newFlat(false)
        }
        Binding on checked { value: controls.solid }
    }
    StyledCheckBox {
        text: qsTr("Flat")
        Layout.columnSpan: 2
        Layout.leftMargin: 24
        onCheckedChanged: controls.newFlat(checked)
        Binding on checked { value: controls.flat }
        enabled: controls.solid
    }
}
