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
import QtQuick.Controls 2.1
import QtQuick.Layouts 1.1

import "Components"

// Settings > Sidebar: the tab sidebar's settings. The terminal's own, such as
// Translucent when inactive, are in Settings > Terminal.
Flickable {
    id: tab
    contentHeight: column.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // The part of the cards the colour under the pointer sets, marked in the
    // preview (SidebarCardsPreview.part).
    property string hoveredPart: ""
    // The colours picked here as the cards would be drawn in them, whatever
    // Use Profile Colors says: those mixed or taken from the others, shown
    // on their buttons while none is picked for them.
    TabSidebar.CardTheme {
        id: pickedTheme
        picked: true
        profile: appSettings
    }

    // A colour of the cards': `key` in appSettings, and the `part` of the
    // preview it sets, with a button back to the colour it starts as. One
    // mixed or taken from the others until one is picked for it (CardTheme)
    // starts empty, and says so (`follows`) with the colour it is drawn in
    // meanwhile (`drawn`). With `profileKey`, a box for the profile's colour
    // instead, inside the button, the colour it is drawn in then
    // `profileDrawn`; a colour picked clears it, and Reset sets it back to
    // how it starts (appSettings' default<ProfileKey>).
    component ColorRow: ColumnLayout {
        id: colorRow
        property string key
        property string part
        property string name
        property string follows: ""
        property color drawn
        property string profileKey: ""
        property color profileDrawn
        readonly property string _start: follows !== "" ? "" : appSettings.defaultSidebarColors[key]
        readonly property bool _following: follows !== "" && appSettings[key] === ""
        readonly property bool _profile: profileKey !== "" && appSettings[profileKey]
        readonly property bool _profileStart: profileKey !== ""
            && appSettings["default" + profileKey.charAt(0).toUpperCase() + profileKey.slice(1)] === true
        Layout.fillWidth: true
        spacing: 2
        RowLayout {
            Layout.fillWidth: true
            ColorButton {
                name: colorRow.name
                Layout.fillWidth: true
                Layout.preferredHeight: 50
                onColorSelected: function(picked) {
                    appSettings[colorRow.key] = picked.toString()
                    if (colorRow.profileKey !== "") appSettings[colorRow.profileKey] = false
                }
                color: colorRow._profile ? colorRow.profileDrawn
                     : colorRow._following ? colorRow.drawn : appSettings[colorRow.key]
                valueText: colorRow._profile ? qsTr("Profile Color") : colorRow._following ? colorRow.follows : ""
                // The profile's colour box, inside the button at its right end.
                accessory: colorRow.profileKey !== "" ? profileBox : null
            }
            Component {
                id: profileBox
                StyledCheckBox {
                    text: qsTr("Use Profile Color")
                    onToggled: appSettings[colorRow.profileKey] = checked
                    Binding on checked { value: colorRow._profile }
                }
            }
            Button {
                text: qsTr("Reset")
                enabled: appSettings[colorRow.key].toLowerCase() !== colorRow._start
                         || colorRow._profile !== colorRow._profileStart
                onClicked: {
                    appSettings[colorRow.key] = colorRow._start
                    if (colorRow.profileKey !== "") appSettings[colorRow.profileKey] = colorRow._profileStart
                }
                ToolTip.visible: hovered
                ToolTip.delay: 700
                ToolTip.text: qsTr("Back to %1").arg(colorRow.follows !== "" ? colorRow.follows
                                                                              : colorRow._start.toUpperCase())
            }
        }
        HoverHandler {
            onHoveredChanged: {
                if (hovered) tab.hoveredPart = colorRow.part
                else if (tab.hoveredPart === colorRow.part) tab.hoveredPart = ""
            }
        }
    }
    // A setting of the cards' that applies with either colour source: `key`
    // in appSettings on a slider from `from` to `to` in `step`s, what it
    // reads (`reading`), and a button back to `start`, the value it starts
    // as. Under the pointer, the `part` of the preview it sets is marked.
    component SliderRow: RowLayout {
        id: sliderRow
        property string key
        property string part
        property string name
        property real from
        property real to
        property real step
        property real start
        property var reading: function(v) { return Math.round(v * 100) + "%" }
        Layout.fillWidth: true
        Label {
            text: sliderRow.name
        }
        StyledSlider {
            id: rowSlider
            Layout.fillWidth: true
            from: sliderRow.from
            to: sliderRow.to
            stepSize: sliderRow.step
            onValueChanged: appSettings[sliderRow.key] = value
            Binding on value { value: appSettings[sliderRow.key] }
        }
        SizedLabel {
            text: sliderRow.reading(rowSlider.value)
        }
        Button {
            text: qsTr("Reset")
            enabled: Math.abs(appSettings[sliderRow.key] - sliderRow.start) > 1e-6
            onClicked: appSettings[sliderRow.key] = sliderRow.start
            ToolTip.visible: hovered
            ToolTip.delay: 700
            ToolTip.text: qsTr("Back to %1").arg(sliderRow.reading(sliderRow.start))
        }
        HoverHandler {
            onHoveredChanged: {
                if (hovered) tab.hoveredPart = sliderRow.part
                else if (tab.hoveredPart === sliderRow.part) tab.hoveredPart = ""
            }
        }
    }
    component ColorGroupLabel: Label {
        Layout.topMargin: 6
        font.bold: true
        font.pixelSize: 11
        opacity: 0.6
    }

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
        // ones picked here (TabSidebar's CardTheme), beside a preview of the
        // cards in them that marks what the colour under the pointer sets.
        SectionHeader {
            text: qsTr("Cards")
        }
        ColumnLayout {
            id: cardsSection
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
            // Applies with either colour source, so outside the colours below.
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
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("How far a selected or hovered card's background moves toward its title color. Selected Background and Pane Card Background follow it while set to Automatic.")
            }
            SliderRow {
                key: "sidebarUnselectedTextOpacity"
                part: "unselectedText"
                name: qsTr("Unselected Text Opacity")
                from: 0.2
                to: 1
                step: 0.05
                start: appSettings.defaultSidebarUnselectedTextOpacity
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("How strongly the text of a card that is not selected shows, and its icon with it. It never dims past what stays readable on the card, and shows in full under the pointer.")
            }
            SliderRow {
                key: "sidebarSelectedBorderWidth"
                part: "selectedBorderWidth"
                name: qsTr("Selected Border Width")
                from: 1
                to: 4
                step: 1
                start: appSettings.defaultSidebarSelectedBorderWidth
                reading: function(v) { return qsTr("%1 px").arg(Math.round(v)) }
            }
            RowLayout {
                id: colorsRow
                Layout.fillWidth: true
                Layout.topMargin: 8
                spacing: 16
                // The preview, kept in view beside the colours while they
                // scroll past.
                Item {
                    Layout.preferredWidth: preview.implicitWidth
                    Layout.fillHeight: true
                    SidebarCardsPreview {
                        id: preview
                        objectName: "cardsPreview"
                        width: parent.width
                        height: implicitHeight
                        part: tab.hoveredPart
                        y: Math.max(0, Math.min(parent.height - height,
                                                tab.contentY - (cardsSection.y + colorsRow.y) + 8))
                    }
                }
                ColumnLayout {
                    objectName: "cardColours"
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    enabled: !appSettings.sidebarUseProfileColors
                    opacity: enabled ? 1.0 : 0.5
                    ColorGroupLabel {
                        Layout.topMargin: 0
                        text: qsTr("Cards")
                    }
                    ColorRow {
                        key: "sidebarCardColor"
                        part: "card"
                        name: qsTr("Background")
                    }
                    ColorRow {
                        key: "sidebarCardSelectedColor"
                        part: "selectedCard"
                        name: qsTr("Selected Background")
                        follows: qsTr("Automatic")
                        drawn: pickedTheme.selectedColor
                    }
                    ColorRow {
                        key: "sidebarCardBorderColor"
                        part: "border"
                        name: qsTr("Border")
                    }
                    ColorRow {
                        key: "sidebarCardSelectedBorderColor"
                        part: "selectedBorder"
                        name: qsTr("Selected Border")
                    }
                    ColorGroupLabel {
                        text: qsTr("Text")
                    }
                    ColorRow {
                        key: "sidebarCardTitleColor"
                        part: "title"
                        name: qsTr("Title")
                    }
                    ColorRow {
                        key: "sidebarCardTextColor"
                        part: "text"
                        name: qsTr("Secondary: folder, host, note and pane count")
                    }
                    ColorGroupLabel {
                        text: qsTr("Split Tabs")
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        opacity: 0.7
                        text: qsTr("A split tab lists its panes' cards in a group. The tab shown has the selected group, and its focused pane the selected card.")
                    }
                    ColorRow {
                        key: "sidebarPaneCardColor"
                        part: "pane"
                        name: qsTr("Pane Card Background")
                        follows: qsTr("Automatic")
                        drawn: pickedTheme.paneColor
                    }
                    ColorRow {
                        key: "sidebarGroupColor"
                        part: "group"
                        name: qsTr("Group Background")
                        follows: qsTr("Same as Card")
                        drawn: pickedTheme.groupColor
                    }
                    ColorRow {
                        key: "sidebarGroupSelectedColor"
                        part: "selectedGroup"
                        name: qsTr("Selected Group Background")
                        follows: qsTr("Same as Card")
                        drawn: pickedTheme.groupSelectedColor
                    }
                    ColorRow {
                        key: "sidebarGroupBorderColor"
                        part: "groupBorder"
                        name: qsTr("Group Border")
                        follows: qsTr("Same as Border")
                        drawn: pickedTheme.groupEdgeColor
                    }
                    ColorRow {
                        key: "sidebarGroupSelectedBorderColor"
                        part: "selectedGroupBorder"
                        name: qsTr("Selected Group Border")
                        follows: qsTr("Same as Selected Border")
                        drawn: pickedTheme.groupSelectedEdgeColor
                        profileKey: "sidebarGroupSelectedBorderProfile"
                        profileDrawn: pickedTheme.profileEdgeColor
                    }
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
