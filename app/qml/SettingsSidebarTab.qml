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

// Settings > Sidebar: the tab sidebar's settings. The terminal's own, such as
// Translucent when inactive, are in Settings > Terminal.
Flickable {
    contentHeight: column.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ColumnLayout {
        id: column
        width: parent.width

        // SIDEBAR //////////////////////////////////////////////////////////////
        // Whether the tab strip stays beside the sidebar (TerminalTabs), and
        // the panel round the cards (TabSidebar), through which the desktop
        // shows, blurred, below 100% (TerminalWindow).
        SectionHeader {
            text: qsTr("Sidebar")
            showSeparator: false
        }
        ColumnLayout {
            Layout.fillWidth: true
            StyledCheckBox {
                text: qsTr("Show Tab Bar with Sidebar")
                onCheckedChanged: appSettings.tabBarWithSidebar = checked
                Binding on checked { value: appSettings.tabBarWithSidebar }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("When off, the tab bar hides while the sidebar lists the tabs: View > Show Sidebar (⌃⌘S).")
            }
            ColorButton {
                name: qsTr("Sidebar Color")
                height: 50
                Layout.fillWidth: true
                onColorSelected: function(picked) { appSettings.sidebarColor = picked.toString() }
                color: appSettings.sidebarColor
            }
            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: qsTr("Sidebar Opacity")
                }
                SimpleSlider {
                    Layout.fillWidth: true
                    onValueChanged: appSettings.sidebarOpacity = value
                    Binding on value { value: appSettings.sidebarOpacity }
                    stepSize: 0.05
                    minimumValue: 0
                    maximumValue: 1
                }
            }
        }

        // CARDS ////////////////////////////////////////////////////////////////
        // Whether the cards have their session's icon (TabSidebar's
        // CardIcon). Each card in its own profile's colours, or all in the
        // ones picked here (TabSidebar's CardTheme): surfaces on the left,
        // text on the right.
        SectionHeader {
            text: qsTr("Cards")
        }
        ColumnLayout {
            Layout.fillWidth: true
            StyledCheckBox {
                text: qsTr("Show Session Icons")
                onCheckedChanged: appSettings.sidebarShowSessionIcons = checked
                Binding on checked { value: appSettings.sidebarShowSessionIcons }
            }
            StyledCheckBox {
                text: qsTr("Use Profile Colors")
                onCheckedChanged: appSettings.sidebarUseProfileColors = checked
                Binding on checked { value: appSettings.sidebarUseProfileColors }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("When on, each card is in its tab's or pane's profile colors. When off, every card is in the colors below.")
            }
            // Applies with either colour source, so outside the grid below.
            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: qsTr("Selection Strength")
                }
                SimpleSlider {
                    Layout.fillWidth: true
                    onValueChanged: appSettings.sidebarSelectionStrength = value
                    Binding on value { value: appSettings.sidebarSelectionStrength }
                    stepSize: 0.02
                    minimumValue: 0
                    maximumValue: 0.4
                }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                enabled: !appSettings.sidebarUseProfileColors
                opacity: enabled ? 1.0 : 0.5
                ColorButton {
                    name: qsTr("Card")
                    height: 50
                    Layout.fillWidth: true
                    onColorSelected: function(picked) { appSettings.sidebarCardColor = picked.toString() }
                    color: appSettings.sidebarCardColor
                }
                ColorButton {
                    name: qsTr("Title Text")
                    height: 50
                    Layout.fillWidth: true
                    onColorSelected: function(picked) { appSettings.sidebarCardTitleColor = picked.toString() }
                    color: appSettings.sidebarCardTitleColor
                }
                ColorButton {
                    name: qsTr("Card Border")
                    height: 50
                    Layout.fillWidth: true
                    onColorSelected: function(picked) { appSettings.sidebarCardBorderColor = picked.toString() }
                    color: appSettings.sidebarCardBorderColor
                }
                ColorButton {
                    name: qsTr("Secondary Text")
                    height: 50
                    Layout.fillWidth: true
                    onColorSelected: function(picked) { appSettings.sidebarCardTextColor = picked.toString() }
                    color: appSettings.sidebarCardTextColor
                }
                ColorButton {
                    name: qsTr("Selected Border")
                    height: 50
                    Layout.fillWidth: true
                    onColorSelected: function(picked) { appSettings.sidebarCardSelectedBorderColor = picked.toString() }
                    color: appSettings.sidebarCardSelectedBorderColor
                }
            }
        }

        // SIDEBAR FRAME ////////////////////////////////////////////////////////
        // A frame round the sidebar, as a profile's round its terminal
        // (Appearance > Frame, Effects > Frame Shininess). Off at Size 0.
        SectionHeader {
            text: qsTr("Sidebar Frame")
        }
        FrameControls {
            Layout.fillWidth: true
            hasShininess: true
            hasColor: true
            frameSize: appSettings.sidebarFrameSize
            onNewFrameSize: function(value) { appSettings.sidebarFrameSize = value }
            topBottom: appSettings.sidebarFrameTopBottom
            onNewTopBottom: function(value) { appSettings.sidebarFrameTopBottom = value }
            hasRadius: true
            radius: appSettings.sidebarFrameRadius
            onNewRadius: function(value) { appSettings.sidebarFrameRadius = value }
            shininess: appSettings.sidebarFrameShininess
            onNewShininess: function(value) { appSettings.sidebarFrameShininess = value }
            frameColor: appSettings.sidebarFrameColor
            onNewFrameColor: function(value) { appSettings.sidebarFrameColor = value.toString() }
            solid: appSettings.sidebarFrameSolid
            onNewSolid: function(value) { appSettings.sidebarFrameSolid = value }
            flat: appSettings.sidebarFrameFlat
            onNewFlat: function(value) { appSettings.sidebarFrameFlat = value }
        }
    }
}
