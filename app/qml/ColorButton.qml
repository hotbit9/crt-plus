/*******************************************************************************
* Copyright (c) 2013-2021 "Filippo Scognamiglio"
* https://github.com/Swordfish90/cool-retro-term
*
* This file is part of cool-retro-term.
*
* cool-retro-term is free software: you can redistribute it and/or modify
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
import QtQuick.Layouts 1.1
import QtQuick.Dialogs

Item {
    id: rootItem

    signal colorSelected(color color)
    property color color
    property string name
    // Shown in place of the hex value when set, as for a colour that follows
    // another one.
    property string valueText: ""
    // A control shown at the button's right end, inside it, such as a check
    // box: it takes its own clicks, and the rest of the button opens the
    // colour dialog.
    property alias accessory: accessoryLoader.sourceComponent

    ColorDialog {
        id: colorDialog
        title: qsTr("Choose a color")
        modality: Qt.ApplicationModal
        selectedColor: rootItem.color

        onSelectedColorChanged: {}
        onAccepted: colorSelected(selectedColor)
    }

    Rectangle {
        anchors.fill: parent
        radius: 8
        color: palette.button
        border.color: mouseArea.containsMouse ? palette.highlight : Qt.rgba(palette.text.r, palette.text.g, palette.text.b, 0.2)
        border.width: mouseArea.containsMouse ? 2 : 1

        RowLayout {
            anchors.fill: parent
            anchors.margins: 6
            spacing: 8

            // Color swatch
            Rectangle {
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                radius: 6
                color: rootItem.color
                border.color: Qt.rgba(palette.text.r, palette.text.g, palette.text.b, 0.3)
                border.width: 1
            }

            // Label and hex value
            Column {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    text: rootItem.name
                    font.pixelSize: 11
                    color: palette.text
                    opacity: 0.7
                }
                Text {
                    text: rootItem.valueText !== "" ? rootItem.valueText
                                                    : rootItem.color.toString().toUpperCase()
                    font.pixelSize: 12
                    font.bold: true
                    color: palette.text
                }
            }

            // Room for the accessory, drawn above the mouse area below.
            Item {
                visible: accessoryLoader.item !== null
                Layout.preferredWidth: accessoryLoader.width
            }
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        // Disabled, it takes no click, and shows no hover or hand either.
        // Hover still reaches a MouseArea inside a disabled item (measured),
        // so hoverEnabled and the cursor follow `enabled` here themselves.
        hoverEnabled: rootItem.enabled
        cursorShape: rootItem.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: colorDialog.open()
    }

    Loader {
        id: accessoryLoader
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
    }
}
