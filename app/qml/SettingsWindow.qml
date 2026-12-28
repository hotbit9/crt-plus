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
import QtQuick.Controls 2.1
import QtQuick.Window 2.1
import QtQuick.Layouts 1.3

ApplicationWindow {
    id: settings_window
    title: qsTr("Settings")
    // As wide as the toolbar's twelve tabs (80 each, 4 apart), with room round them.
    width: 1028
    height: 720

    onVisibleChanged: if (!visible) appRoot.settingsOwnerWindow = null

    // When settings becomes active, raise the owner terminal behind us so it
    // stays undimmed (its dim overlay checks settingsOwnerWindow), then re-raise
    // settings to keep it on top.
    onActiveChanged: {
        if (active && appRoot.settingsOwnerWindow) {
            appRoot.settingsOwnerWindow.raise()
            settings_window.raise()
        }
    }

    property int currentTab: 0
    property var remoteAccessBackend: null

    // The "AI", "Web", "Chat" and "Speech" entries of tabModel, and their
    // pages in the StackLayout below, which has the pages in tabModel's order.
    readonly property int aiTab: tabModel.findIndex(function(tab) { return tab.key === "ai" })
    readonly property int webTab: tabModel.findIndex(function(tab) { return tab.key === "web" })
    readonly property int chatTab: tabModel.findIndex(function(tab) { return tab.key === "chat" })
    readonly property int speechTab: tabModel.findIndex(function(tab) { return tab.key === "speech" })

    // The page of a tab with the shown profile's settings: the bar above it,
    // out of its scrolling, always in view, and what is in it from `pageTop`.
    component ProfilePage: Item {
        readonly property real pageTop: 20 + profileBar.height + 12
        ProfileBar {
            id: profileBar
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
        }
    }

    // Each tab's icon: a character, or an SF Symbol (`symbol`). A tab that
    // code opens has a `key` to find it by.
    readonly property var tabModel: [
        { icon: "\u2261", label: qsTr("Profiles") },
        { icon: "\u25D0", label: qsTr("Appearance") },
        { icon: "\u2738", label: qsTr("Effects") },
        { icon: ">_",     label: qsTr("Terminal") },
        { icon: "",       symbol: "sidebar.left", label: qsTr("Sidebar") },
        { icon: "",       symbol: "globe", label: qsTr("Web"), key: "web" },
        { icon: "",       symbol: "doc.text", label: qsTr("Editor") },
        { icon: "",       symbol: "ipodtouch", label: qsTr("Simulator") },
        { icon: "\u2726", label: qsTr("AI"), key: "ai" },
        { icon: "",       symbol: "bubble.left.and.bubble.right", label: qsTr("Chat"), key: "chat" },
        { icon: "",       symbol: "waveform", label: qsTr("Speech"), key: "speech" },
        { icon: "\u21C4", label: qsTr("Remote") }
    ]

    Column {
        anchors.fill: parent

        // TOOLBAR //////////////////////////////////////////////////////////////
        Item {
            id: toolbar
            width: parent.width
            height: 60

            Row {
                anchors.centerIn: parent
                spacing: 4

                Repeater {
                    model: tabModel

                    Rectangle {
                        width: 80
                        height: 52
                        radius: 6
                        color: {
                            if (index === currentTab)
                                return palette.highlight
                            if (hoverArea.containsMouse)
                                return Qt.rgba(palette.text.r, palette.text.g, palette.text.b, 0.06)
                            return "transparent"
                        }

                        Column {
                            anchors.centerIn: parent
                            spacing: 2

                            // The glyph's line, as high for a symbol, so that
                            // every tab's name sits at the same height; as
                            // wide as the symbol, as the Column leaves out an
                            // item with no width, and does not draw it or
                            // what is in it.
                            Label {
                                id: glyph
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: modelData.symbol ? symbolImage.width : implicitWidth
                                text: modelData.icon
                                font.pixelSize: 20
                                font.bold: true
                                color: index === currentTab ? palette.highlightedText : palette.text
                                // In the glyph's color (the provider's
                                // `color`, its hex digits without the #), at
                                // half the provider's 2x pixels.
                                Image {
                                    id: symbolImage
                                    anchors.centerIn: parent
                                    visible: !!modelData.symbol
                                    source: modelData.symbol
                                        ? "image://sfsymbol/" + modelData.symbol + "?size=18&mono=1&color="
                                          + String(glyph.color).substring(1)
                                        : ""
                                    sourceSize: Qt.size(40, 32)
                                    width: 20
                                    height: 16
                                    fillMode: Image.PreserveAspectFit
                                }
                            }
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: modelData.label
                                font.pixelSize: 11
                                color: index === currentTab ? palette.highlightedText : palette.text
                            }
                        }

                        MouseArea {
                            id: hoverArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: currentTab = index
                        }
                    }
                }
            }
        }

        // SEPARATOR ////////////////////////////////////////////////////////////
        Rectangle {
            width: parent.width
            height: 1
            color: palette.text
            opacity: 0.12
        }

        // CONTENT //////////////////////////////////////////////////////////////
        StackLayout {
            width: parent.width
            height: parent.height - toolbar.height - 1

            currentIndex: currentTab

            Item {
                SettingsProfilesTab {
                    anchors {
                        fill: parent
                        margins: 20
                    }
                }
            }
            ProfilePage {
                id: appearancePage
                SettingsAppearanceTab {
                    anchors {
                        fill: parent
                        margins: 20
                        topMargin: appearancePage.pageTop
                    }
                }
            }
            ProfilePage {
                id: effectsPage
                SettingsEffectsTab {
                    anchors {
                        fill: parent
                        margins: 20
                        topMargin: effectsPage.pageTop
                    }
                }
            }
            ProfilePage {
                id: terminalPage
                SettingsTerminalTab {
                    anchors {
                        fill: parent
                        margins: 20
                        topMargin: terminalPage.pageTop
                    }
                }
            }
            Item {
                SettingsSidebarTab {
                    anchors {
                        fill: parent
                        margins: 20
                    }
                }
            }
            Item {
                SettingsWebTab {
                    anchors {
                        fill: parent
                        margins: 20
                    }
                }
            }
            Item {
                SettingsFilesTab {
                    anchors {
                        fill: parent
                        margins: 20
                    }
                }
            }
            Item {
                SettingsSimulatorTab {
                    anchors {
                        fill: parent
                        margins: 20
                    }
                }
            }
            Item {
                SettingsAITab {
                    anchors {
                        fill: parent
                        margins: 20
                    }
                }
            }
            Item {
                SettingsChatTab {
                    anchors {
                        fill: parent
                        margins: 20
                    }
                }
            }
            Item {
                SettingsSpeechTab {
                    anchors {
                        fill: parent
                        margins: 20
                    }
                }
            }
            Item {
                SettingsRemoteAccessTab {
                    anchors {
                        fill: parent
                        margins: 20
                    }
                    remoteAccessBackend: settings_window.remoteAccessBackend
                }
            }
        }
    }
}
