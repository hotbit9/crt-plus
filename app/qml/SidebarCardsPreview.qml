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
import QtQuick.Layouts

// Settings > Sidebar > Cards: the cards as the sidebar draws them, in the
// colours set there (TabSidebar's CardTheme), or with Use Profile Colors on
// in the profile's: a tab's card, the tab shown, split, its panes' cards in
// its group, the focused one's selected, and another split tab. The cards
// not selected have their text dimmed, the selected ones their edges as wide
// as set. The part a setting sets (`part`, its row under the pointer) is
// marked.
// Laid out as TabSidebar's Card is, in fewer pieces.
Rectangle {
    id: preview

    // What the setting under the pointer sets: "card", "selectedCard",
    // "border", "selectedBorder", "title", "text", "pane", "group",
    // "selectedGroup", "groupBorder", "selectedGroupBorder", the text of the
    // cards not selected ("unselectedText") or the selected edges' width
    // ("selectedBorderWidth"); "" for none.
    property string part: ""

    readonly property QtObject theme: TabSidebar.CardTheme { profile: appSettings }
    // The icons, in the profile's colours as on any card, with no frame.
    readonly property QtObject _iconProfile: QtObject {
        readonly property color backgroundColor: appSettings.backgroundColor
        readonly property color fontColor: appSettings.fontColor
        readonly property real _frameSize: 0
    }
    readonly property var _prompt: ({ kind: "prompt", half: "" })
    readonly property var _columns: ({ kind: "columns", half: "" })

    implicitWidth: 250
    implicitHeight: column.implicitHeight + 2 * 10
    radius: 10
    color: appSettings.sidebarColor
    border.width: 1
    border.color: Qt.rgba(palette.text.r, palette.text.g, palette.text.b, 0.2)

    // Round what `key` sets while it is the part shown: an item, or the text
    // in it (`tight`).
    component Mark: Rectangle {
        property string key: ""
        property bool tight: false
        property real cornerRadius: 8
        visible: key !== "" && preview.part === key
        x: -3
        y: -3
        width: (tight ? parent.contentWidth : parent.width) + 6
        height: (tight ? parent.contentHeight : parent.height) + 6
        radius: cornerRadius + 3
        z: 1
        color: "transparent"
        border.width: 2
        border.color: palette.highlight
    }

    // A card: its icon and title, and under them its place, or for the card
    // heading a group the pane count; drawn by the group then (`heading`),
    // on the group's colour (`under`). Not selected, its text and icon
    // dimmed (CardTheme.dimmed), as the sidebar's.
    component SampleCard: Rectangle {
        id: sample
        property string title
        property string place
        property bool selected: false
        property bool pane: false
        property bool heading: false
        property var glyph: preview._prompt
        property var region: null
        // What its fill and its edge are marked as.
        property string fillPart: ""
        property string edgePart: ""
        property color under: color
        function _ink(c) { return selected ? c : preview.theme.dimmed(c, under) }

        implicitHeight: lines.implicitHeight + 2 * 8
        radius: 8
        color: heading ? "transparent" : selected ? preview.theme.selectedColor
             : pane ? preview.theme.paneColor : preview.theme.cardColor
        border.width: heading ? 0 : selected ? preview.theme.selectedEdgeWidth : 1
        border.color: selected ? preview.theme.selectedEdgeColor : preview.theme.edgeColor

        ColumnLayout {
            id: lines
            x: 10
            y: 8
            width: parent.width - 20
            spacing: 3
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                TabSidebar.CardIcon {
                    visible: appSettings.sidebarShowSessionIcons
                    profile: preview._iconProfile
                    theme: preview.theme
                    size: sample.pane ? 37 : 42
                    glyph: sample.glyph
                    region: sample.region
                    opacity: sample.selected ? 1 : preview.theme.dimAmount(preview.theme.titleColor, sample.under)
                    Layout.alignment: Qt.AlignVCenter
                    Layout.rightMargin: Math.round(12 * 13 / 16) - 6
                }
                Text {
                    Layout.fillWidth: true
                    text: sample.title
                    elide: Text.ElideRight
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: sample._ink(preview.theme.titleColor)
                    Mark { key: "title"; tight: true; cornerRadius: 2 }
                    Mark { key: sample.selected ? "" : "unselectedText"; tight: true; cornerRadius: 2 }
                }
            }
            Text {
                Layout.fillWidth: true
                text: sample.place
                elide: Text.ElideRight
                font.family: sample.heading ? Qt.application.font.family : "Menlo"
                font.pixelSize: 11
                color: sample._ink(sample.heading ? preview.theme.summaryColor : preview.theme.placeColor)
                Mark { key: "text"; tight: true; cornerRadius: 2 }
                Mark { key: sample.selected ? "" : "unselectedText"; tight: true; cornerRadius: 2 }
            }
        }
        Mark { key: sample.fillPart }
        Mark { key: sample.edgePart }
        Mark { key: sample.selected && !sample.heading ? "selectedBorderWidth" : "" }
    }

    // A split tab with its panes' cards listed: its fill under them all and
    // its edge round them all, the tab shown's (`selected`) or another's.
    component SampleGroup: Item {
        id: group
        property bool selected: false
        property string title
        default property alias panes: paneColumn.data

        implicitHeight: heading.implicitHeight + 4 + paneColumn.implicitHeight + 6
        Rectangle {
            id: groupFill
            objectName: "groupFill"
            anchors.fill: parent
            radius: 8
            color: group.selected ? preview.theme.groupSelectedColor : preview.theme.groupColor
        }
        SampleCard {
            id: heading
            width: parent.width
            heading: true
            selected: group.selected
            under: groupFill.color
            title: group.title
            place: qsTr("2 panes")
            glyph: preview._columns
        }
        ColumnLayout {
            id: paneColumn
            x: 14
            y: heading.height + 4
            width: parent.width - 14 - 6
            spacing: 4
        }
        Rectangle {
            objectName: "groupEdge"
            anchors.fill: parent
            radius: 8
            color: "transparent"
            border.width: group.selected ? preview.theme.selectedEdgeWidth : 1
            border.color: group.selected ? preview.theme.groupSelectedEdgeColor : preview.theme.groupEdgeColor
        }
        Mark { key: group.selected ? "selectedGroup" : "group" }
        Mark { key: group.selected ? "selectedGroupBorder" : "groupBorder" }
        Mark { key: group.selected ? "selectedBorderWidth" : "" }
    }

    Column {
        id: column
        x: 10
        y: 10
        width: parent.width - 20
        spacing: 8

        SampleCard {
            width: parent.width
            title: qsTr("Notes")
            place: "~/Documents"
            fillPart: "card"
            edgePart: "border"
        }
        SampleGroup {
            width: parent.width
            selected: true
            title: qsTr("Project")
            SampleCard {
                Layout.fillWidth: true
                pane: true
                selected: true
                title: qsTr("editor")
                place: "~/Project"
                glyph: preview._columns
                region: ({ x0: 0, y0: 0, x1: 0.5, y1: 1 })
                fillPart: "selectedCard"
                edgePart: "selectedBorder"
            }
            SampleCard {
                Layout.fillWidth: true
                pane: true
                title: qsTr("server")
                place: "~/Project/api"
                glyph: preview._columns
                region: ({ x0: 0.5, y0: 0, x1: 1, y1: 1 })
                fillPart: "pane"
                edgePart: "border"
            }
        }
        SampleGroup {
            width: parent.width
            title: qsTr("Docs")
            SampleCard {
                Layout.fillWidth: true
                pane: true
                title: qsTr("draft")
                place: "~/Docs"
                glyph: preview._columns
                region: ({ x0: 0, y0: 0, x1: 0.5, y1: 1 })
                fillPart: "pane"
                edgePart: "border"
            }
            SampleCard {
                Layout.fillWidth: true
                pane: true
                title: qsTr("build")
                place: "~/Docs/site"
                glyph: preview._columns
                region: ({ x0: 0.5, y0: 0, x1: 1, y1: 1 })
                fillPart: "pane"
                edgePart: "border"
            }
        }
    }
}
