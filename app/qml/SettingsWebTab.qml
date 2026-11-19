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
import "utils.js" as Utils

// Settings > Web: the browser panes' settings.
Flickable {
    contentHeight: column.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ColumnLayout {
        id: column
        width: parent.width

        // WEB //////////////////////////////////////////////////////////////////
        // The toolbar over a browser pane's page (SplitPane's paneHeader):
        // Automatic is dark or light as macOS's appearance is. The home
        // page (TerminalTabs.openBrowserSplit, the toolbar's Home button), the
        // page zoom (NativeWebView.defaultZoom) and where the address field
        // searches (Utils.browserUrl).
        SectionHeader {
            text: qsTr("Web")
            showSeparator: false
        }
        ColumnLayout {
            Layout.fillWidth: true
            Label {
                text: qsTr("Toolbar")
            }
            RowLayout {
                Layout.fillWidth: true
                StyledRadioButton {
                    text: qsTr("Automatic")
                    onClicked: appSettings.webToolbarTheme = "auto"
                    Binding on checked { value: appSettings.webToolbarTheme === "auto" }
                }
                StyledRadioButton {
                    text: qsTr("Dark")
                    onClicked: appSettings.webToolbarTheme = "dark"
                    Binding on checked { value: appSettings.webToolbarTheme === "dark" }
                }
                StyledRadioButton {
                    text: qsTr("Light")
                    onClicked: appSettings.webToolbarTheme = "light"
                    Binding on checked { value: appSettings.webToolbarTheme === "light" }
                }
            }
            Label {
                text: qsTr("Home Page")
            }
            TextField {
                id: homePageField
                Layout.fillWidth: true
                placeholderText: qsTr("None")
                text: appSettings.webHomePage
                // An address as the address field takes one (Utils.browserUrl),
                // saved as it opens; words with a space between them are none
                // (Utils.browserHomePageValid).
                readonly property bool valid: Utils.browserHomePageValid(text)
                color: valid ? palette.text : "#FF3B30"
                function saveSetting() {
                    if (!valid) return
                    appSettings.webHomePage = Utils.browserUrl(text)
                    text = appSettings.webHomePage
                }
                onEditingFinished: saveSetting()
                Component.onCompleted: settings_window.closing.connect(saveSetting)
                // Typing breaks the binding on text: the setting is shown
                // again whenever it changes.
                Connections {
                    target: appSettings
                    function onWebHomePageChanged() { homePageField.text = appSettings.webHomePage }
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: homePageField.valid
                      ? qsTr("Split with Browser opens it, and the toolbar shows a Home button. Empty, Split with Browser asks for an address.")
                      : qsTr("Not an address.")
            }
            Label {
                text: qsTr("Page Zoom")
            }
            ComboBox {
                Layout.fillWidth: true
                model: appSettings.webZoomLevels.map(function(z) { return z + "%" })
                onActivated: function(index) { appSettings.webDefaultZoom = appSettings.webZoomLevels[index] }
                Binding on currentIndex { value: appSettings.webZoomLevels.indexOf(appSettings.webDefaultZoom) }
            }
            Label {
                text: qsTr("Search Engine")
            }
            ComboBox {
                Layout.fillWidth: true
                model: Utils.searchEngineKeys.map(function(k) { return Utils.searchEngines[k].name })
                onActivated: function(index) { appSettings.webSearchEngine = Utils.searchEngineKeys[index] }
                Binding on currentIndex { value: Utils.searchEngineKeys.indexOf(appSettings.webSearchEngine) }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("Words typed in the address field that are not an address are searched for.")
            }
        }

        // PRIVACY //////////////////////////////////////////////////////////////
        // Ad blocking (NativeWebView.contentBlocking; the window bar's browser
        // button, held, and a page's site button have it too), private pages
        // and their data (BrowserData).
        SectionHeader {
            text: qsTr("Privacy")
        }
        ColumnLayout {
            Layout.fillWidth: true
            StyledCheckBox {
                text: qsTr("Block ads and trackers")
                onCheckedChanged: appSettings.browserBlockAds = checked
                Binding on checked { value: appSettings.browserBlockAds }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("Changing it reloads the pages shown. Holding the window bar's browser button turns it on and off too.")
            }
            StyledCheckBox {
                text: qsTr("Private browsing")
                onCheckedChanged: appSettings.webPrivate = checked
                Binding on checked { value: appSettings.webPrivate }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("Browser panes opened from now on keep their cookies, caches and site data in memory only, shared among them, and forget them when the last private pane closes or CRT Plus quits. Panes already open keep the way they were opened until you close them.")
            }
            Button {
                text: qsTr("Clear Browsing Data…")
                onClicked: appRoot.clearBrowsingData()
            }
        }

        // LINKS ////////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Links")
        }
        ColumnLayout {
            Layout.fillWidth: true
            StyledCheckBox {
                text: qsTr("Open links in a browser pane")
                onCheckedChanged: appSettings.browserOpensLinks = checked
                Binding on checked { value: appSettings.browserOpensLinks }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("Click a web link in a terminal to open it in its tab's browser pane, or in a new one beside the terminal. Cmd-click opens it in your default browser. Sign-in pages that AI tools open there open in the pane too. Off, links open in your default browser with Cmd-click.")
            }
        }

        // WEB FRAME ////////////////////////////////////////////////////////////
        // A frame round each browser pane's page, under its toolbar, as a
        // profile's round its terminal (Appearance > Frame, Effects > Frame
        // Shininess). Off at Size 0.
        SectionHeader {
            text: qsTr("Web Frame")
        }
        FrameControls {
            Layout.fillWidth: true
            hasShininess: true
            hasColor: true
            frameSize: appSettings.webFrameSize
            onNewFrameSize: function(value) { appSettings.webFrameSize = value }
            topBottom: appSettings.webFrameTopBottom
            onNewTopBottom: function(value) { appSettings.webFrameTopBottom = value }
            hasRadius: true
            radius: appSettings.webFrameRadius
            onNewRadius: function(value) { appSettings.webFrameRadius = value }
            shininess: appSettings.webFrameShininess
            onNewShininess: function(value) { appSettings.webFrameShininess = value }
            frameColor: appSettings.webFrameColor
            onNewFrameColor: function(value) { appSettings.webFrameColor = value.toString() }
            solid: appSettings.webFrameSolid
            onNewSolid: function(value) { appSettings.webFrameSolid = value }
            flat: appSettings.webFrameFlat
            onNewFlat: function(value) { appSettings.webFrameFlat = value }
        }
    }
}
