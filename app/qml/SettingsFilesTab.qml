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
import QtQuick.Dialogs

import "Components"
import "utils.js" as Utils

// Settings > Editor: the file panes' settings, and the files CRT Plus is the
// default app for.
Flickable {
    id: filesPage
    contentHeight: column.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // The kinds of file CRT Plus can be the default app for, as Launch
    // Services has them (FilePanes.defaultAppGroups): read again whenever the
    // page is shown or the window comes back to the front, as the person can
    // change them in Finder's Get Info meanwhile, and once a change is done.
    // A new list makes new boxes, each checked as macOS says, whatever a
    // click did to the one before.
    property var defaultGroups: []
    // The kind macOS is changing (FilePanes.setDefaultApp), "" for none, and
    // whether to CRT Plus (changingOn): the others' boxes wait, unclickable,
    // as macOS asks about one type at a time (askingIndex of askingCount),
    // and a second click on its own stops it (stopping) once the question
    // on screen is answered (FilePanes.cancelDefaultApp).
    property string changingKey: ""
    property bool changingOn: false
    property int askingIndex: 0
    property int askingCount: 0
    property bool stopping: false
    property string defaultMessage: ""
    property bool defaultFailed: false
    // Text Colors: the themes (FilePanes.colourThemes) and the groups of
    // languages that have them (FilePanes.colourGroups); neither changes.
    readonly property var colourThemes: filePanes.colourThemes()
    readonly property var colourGroups: filePanes.colourGroups()

    function readDefaults() {
        defaultGroups = filePanes.defaultAppGroups()
    }

    Component.onCompleted: readDefaults()
    onVisibleChanged: if (visible) readDefaults()
    Connections {
        target: settings_window
        function onActiveChanged() {
            if (settings_window.active && filesPage.visible) filesPage.readDefaults()
        }
    }
    Connections {
        target: filePanes
        function onDefaultAppAsking(key, index, count) {
            if (key !== filesPage.changingKey) return
            filesPage.askingIndex = index
            filesPage.askingCount = count
        }
        function onDefaultAppChanged(key, message, failed) {
            if (filesPage.changingKey !== "" && key !== filesPage.changingKey) return
            filesPage.changingKey = ""
            filesPage.stopping = false
            filesPage.defaultMessage = message
            filesPage.defaultFailed = failed
            filesPage.readDefaults()
        }
    }

    ColumnLayout {
        id: column
        width: parent.width

        // FILE PANES ///////////////////////////////////////////////////////////
        // A file clicked in a terminal (PreprocessedTerminal's path click) or
        // dropped with Option held (TerminalContainer) opens in a file pane.
        SectionHeader {
            text: qsTr("Editor Panes")
            showSeparator: false
        }
        ColumnLayout {
            Layout.fillWidth: true
            StyledCheckBox {
                text: qsTr("Open files in an editor pane")
                onCheckedChanged: appSettings.filePaneOpensFiles = checked
                Binding on checked { value: appSettings.filePaneOpensFiles }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("Click a file in a terminal to open it in an editor pane beside the terminal, or in its tab's editor pane that shows it. Cmd-click opens it with the app set under Editors in Terminal settings, as it does with this off. Drop a file with Option held to open it in an editor pane, rather than type its path.")
            }
        }

        // TEXT COLORS //////////////////////////////////////////////////////////
        // A file pane's text colors for each group of languages, the text
        // ones of Open with CRT Plus by Default (FilePanes.colourGroups): its
        // theme and its background (FilePaneView's groupThemes,
        // groupBackgrounds and groupCustomBackgrounds), "Same as Profile" and
        // "Profile" by default. A file's own, while the app runs, are its
        // status bar's and its header's.
        SectionHeader {
            text: qsTr("Text Colors")
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Item { Layout.preferredWidth: 130; Layout.preferredHeight: 1 }
                Label { Layout.fillWidth: true; Layout.preferredWidth: 1; text: qsTr("Theme"); opacity: 0.7 }
                Label { Layout.fillWidth: true; Layout.preferredWidth: 1; text: qsTr("Background"); opacity: 0.7 }
                Item { Layout.preferredWidth: 22; Layout.preferredHeight: 1 }
            }
            Repeater {
                model: filesPage.colourGroups
                RowLayout {
                    id: colourRow
                    required property var modelData
                    readonly property string key: modelData.key
                    readonly property string background: appSettings.fileGroupBackgrounds[key] || "profile"
                    Layout.fillWidth: true
                    spacing: 8
                    Label {
                        Layout.preferredWidth: 130
                        elide: Text.ElideRight
                        text: colourRow.modelData.name
                    }
                    ComboBox {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        model: filesPage.colourThemes.map(function(t) { return t.name })
                        Accessible.name: qsTr("%1 theme").arg(colourRow.modelData.name)
                        onActivated: function(index) {
                            appSettings.setFileGroupColour("themes", colourRow.key, filesPage.colourThemes[index].id)
                        }
                        Binding on currentIndex {
                            value: {
                                var id = appSettings.fileGroupThemes[colourRow.key] || "profile"
                                for (var i = 0; i < filesPage.colourThemes.length; i++)
                                    if (filesPage.colourThemes[i].id === id) return i
                                return 0
                            }
                        }
                    }
                    ComboBox {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        model: Utils.fileBackgroundKeys.map(function(k) {
                            return k === "custom" ? qsTr("Custom…") : Utils.fileBackgrounds[k].name
                        })
                        Accessible.name: qsTr("%1 background").arg(colourRow.modelData.name)
                        onActivated: function(index) {
                            var choice = Utils.fileBackgroundKeys[index]
                            var before = colourRow.background
                            appSettings.setFileGroupColour("backgrounds", colourRow.key, choice)
                            if (choice === "custom") customDialog.ask(colourRow.key, before)
                        }
                        Binding on currentIndex {
                            value: Math.max(0, Utils.fileBackgroundKeys.indexOf(colourRow.background))
                        }
                    }
                    // The custom background's color: a click asks again.
                    Item {
                        Layout.preferredWidth: 22
                        Layout.preferredHeight: 22
                        Rectangle {
                            anchors.fill: parent
                            visible: colourRow.background === "custom"
                            radius: 5
                            color: appSettings.fileGroupCustomBackgrounds[colourRow.key] || "transparent"
                            border.width: 1
                            border.color: Qt.rgba(palette.text.r, palette.text.g, palette.text.b, 0.3)
                            Accessible.role: Accessible.Button
                            Accessible.name: qsTr("%1 background color").arg(colourRow.modelData.name)
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: customDialog.ask(colourRow.key, "custom")
                            }
                        }
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("Same as Profile keeps the profile's text color. Dark and Light are the theme's own backgrounds, and Auto takes either as macOS's appearance is. On any background, a theme's colors are made dark or light enough to read. For one file, until CRT Plus quits: Colors in its status bar, and the Background button in its header.")
            }
        }
        // A group's custom background color. Cancelled before it had one, the
        // group's background is what it was.
        ColorDialog {
            id: customDialog
            property string key: ""
            property string before: "profile"
            title: qsTr("Background Color")
            modality: Qt.ApplicationModal
            function ask(groupKey, previous) {
                key = groupKey
                before = previous
                selectedColor = appSettings.fileGroupCustomBackgrounds[groupKey] || "#1e1e1e"
                open()
            }
            onAccepted: appSettings.setFileGroupColour("customBackgrounds", key, selectedColor.toString())
            onRejected: {
                if (!appSettings.fileGroupCustomBackgrounds[key])
                    appSettings.setFileGroupColour("backgrounds", key, before)
            }
        }

        // OPEN WITH CRT PLUS ///////////////////////////////////////////////////
        // The default app macOS opens each kind with (FilePanes.setDefaultApp).
        // CRT Plus is in Finder's Open With for all of them either way
        // (DocumentTypes.plist).
        SectionHeader {
            text: qsTr("Open with CRT Plus by Default")
        }
        ColumnLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("Files of a kind ticked open in an editor pane when you open them in Finder. Untick one to give it back to the app it opened with before. macOS asks about each type of file in it, one at a time; click its box again meanwhile to stop. CRT Plus is in Finder's Open With menu for all of them either way.")
            }
            Repeater {
                model: filesPage.defaultGroups
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        StyledCheckBox {
                            readonly property bool changing: filesPage.changingKey === modelData.key
                            text: modelData.name + "  (" + modelData.extensions + ")"
                            // While it changes, as it was clicked: the list is
                            // read again meanwhile (readDefaults), each type
                            // as macOS has it so far.
                            checked: changing ? filesPage.changingOn !== filesPage.stopping : modelData.isDefault
                            enabled: filesPage.changingKey === "" || (changing && !filesPage.stopping)
                            onClicked: {
                                if (changing) {
                                    filesPage.stopping = true
                                    filePanes.cancelDefaultApp()
                                    return
                                }
                                // Read before changingKey is set: `checked` is
                                // changingOn from then on.
                                var on = checked
                                filesPage.changingOn = on
                                filesPage.askingIndex = 0
                                filesPage.askingCount = 0
                                filesPage.stopping = false
                                filesPage.defaultMessage = ""
                                filesPage.changingKey = modelData.key
                                filePanes.setDefaultApp(modelData.key, on)
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            opacity: 0.6
                            text: filesPage.changingKey === modelData.key
                                  ? (filesPage.stopping ? qsTr("Stopping once macOS has its answer…")
                                     : filesPage.askingCount > 0
                                       ? qsTr("Asking %1 of %2…").arg(filesPage.askingIndex).arg(filesPage.askingCount)
                                       : qsTr("Changing…"))
                                  : modelData.isDefault ? ""
                                  : modelData.partly ? qsTr("Partly: also %1").arg(modelData.others)
                                  : qsTr("Now: %1").arg(modelData.others)
                        }
                    }
                    // What the box leaves out (Web: HTML, whose default app
                    // macOS takes for the web browser).
                    Label {
                        Layout.fillWidth: true
                        Layout.leftMargin: 28
                        visible: text !== ""
                        wrapMode: Text.WordWrap
                        opacity: 0.6
                        text: modelData.note || ""
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                visible: text !== ""
                color: filesPage.defaultFailed ? "#FF3B30" : palette.text
                opacity: filesPage.defaultFailed ? 1 : 0.7
                text: filesPage.defaultMessage
            }
        }

        // FILE FRAME ///////////////////////////////////////////////////////////
        // A frame round each file pane's view, under its header, as Settings >
        // Web's Web Frame round a browser pane's page. Off at Size 0.
        SectionHeader {
            text: qsTr("Editor Frame")
        }
        FrameControls {
            Layout.fillWidth: true
            hasShininess: true
            hasColor: true
            frameSize: appSettings.fileFrameSize
            onNewFrameSize: function(value) { appSettings.fileFrameSize = value }
            topBottom: appSettings.fileFrameTopBottom
            onNewTopBottom: function(value) { appSettings.fileFrameTopBottom = value }
            hasRadius: true
            radius: appSettings.fileFrameRadius
            onNewRadius: function(value) { appSettings.fileFrameRadius = value }
            shininess: appSettings.fileFrameShininess
            onNewShininess: function(value) { appSettings.fileFrameShininess = value }
            frameColor: appSettings.fileFrameColor
            onNewFrameColor: function(value) { appSettings.fileFrameColor = value.toString() }
            solid: appSettings.fileFrameSolid
            onNewSolid: function(value) { appSettings.fileFrameSolid = value }
            flat: appSettings.fileFrameFlat
            onNewFlat: function(value) { appSettings.fileFrameFlat = value }
        }
    }
}
