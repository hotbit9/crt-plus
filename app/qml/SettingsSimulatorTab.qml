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

// Settings > Simulator: the simulator panes' settings.
Flickable {
    contentHeight: column.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ColumnLayout {
        id: column
        width: parent.width

        // SIMULATOR ////////////////////////////////////////////////////////////
        // A simulator pane's background and header (SplitPane): Automatic is
        // dark or light as macOS's appearance is. The simulated device's own
        // appearance is each pane's, set by its header's button.
        SectionHeader {
            text: qsTr("Simulator")
            showSeparator: false
        }
        ColumnLayout {
            Layout.fillWidth: true
            Label {
                text: qsTr("Pane")
            }
            RowLayout {
                Layout.fillWidth: true
                StyledRadioButton {
                    text: qsTr("Automatic")
                    onClicked: appSettings.simulatorPaneTheme = "auto"
                    Binding on checked { value: appSettings.simulatorPaneTheme === "auto" }
                }
                StyledRadioButton {
                    text: qsTr("Dark")
                    onClicked: appSettings.simulatorPaneTheme = "dark"
                    Binding on checked { value: appSettings.simulatorPaneTheme === "dark" }
                }
                StyledRadioButton {
                    text: qsTr("Light")
                    onClicked: appSettings.simulatorPaneTheme = "light"
                    Binding on checked { value: appSettings.simulatorPaneTheme === "light" }
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("The pane's background and its top bar. The simulated device keeps its own appearance, which the button in the pane's top bar sets.")
            }
            // When a device simulator panes left unused is shut down
            // (SimulatorIdle in main.qml).
            Label {
                text: qsTr("Shut down idle simulators after")
            }
            ComboBox {
                Layout.fillWidth: true
                model: [qsTr("Never"), qsTr("15 minutes"), qsTr("30 minutes"), qsTr("1 hour"), qsTr("2 hours")]
                onActivated: function(index) {
                    appSettings.simulatorIdleShutdownMinutes = appSettings.simulatorIdleShutdownSteps[index]
                }
                Binding on currentIndex {
                    value: appSettings.simulatorIdleShutdownSteps.indexOf(appSettings.simulatorIdleShutdownMinutes)
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("A booted device that a simulator pane showed, and that no pane has used for this long, is shut down; its pane can boot it again. Devices no pane has shown since CRT Plus started are left alone.")
            }
        }

        // SIMULATOR FRAME //////////////////////////////////////////////////////
        // A frame round each simulator pane's screen, between its header and
        // its footer, as Web > Web Frame's round a browser pane's page. Off at
        // Size 0.
        SectionHeader {
            text: qsTr("Simulator Frame")
        }
        FrameControls {
            Layout.fillWidth: true
            hasShininess: true
            hasColor: true
            frameSize: appSettings.simulatorFrameSize
            onNewFrameSize: function(value) { appSettings.simulatorFrameSize = value }
            topBottom: appSettings.simulatorFrameTopBottom
            onNewTopBottom: function(value) { appSettings.simulatorFrameTopBottom = value }
            hasRadius: true
            radius: appSettings.simulatorFrameRadius
            onNewRadius: function(value) { appSettings.simulatorFrameRadius = value }
            shininess: appSettings.simulatorFrameShininess
            onNewShininess: function(value) { appSettings.simulatorFrameShininess = value }
            frameColor: appSettings.simulatorFrameColor
            onNewFrameColor: function(value) { appSettings.simulatorFrameColor = value.toString() }
            solid: appSettings.simulatorFrameSolid
            onNewSolid: function(value) { appSettings.simulatorFrameSolid = value }
            flat: appSettings.simulatorFrameFlat
            onNewFlat: function(value) { appSettings.simulatorFrameFlat = value }
        }
    }
}
