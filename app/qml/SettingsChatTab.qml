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

// Settings > Chat: how the Chat View shows an AI tool's turns in its pane
// (RepliesView): its look, which Pane > Chat View Look changes too, its text's
// size and the frame round it. Reading them aloud is Settings > Speech's.
Flickable {
    contentHeight: column.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ColumnLayout {
        id: column
        width: parent.width

        // CHAT /////////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Chat")
            showSeparator: false
        }
        ColumnLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("Pane > Chat View (⌃⌘R) shows an AI tool's prompts and replies in its pane as a chat, with a box to write to it. The terminal goes on running under it.")
            }
            StyledCheckBox {
                objectName: "repliesAtStart"
                text: qsTr("Always start in Chat View")
                onClicked: appSettings.repliesAtStart = checked
                Binding on checked { value: appSettings.repliesAtStart }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("When an AI tool starts in a pane, the pane shows Chat View as soon as the tool is ready for a prompt. A question it starts with, such as whether to trust a folder, is answered in the terminal first.")
            }
            Label {
                text: qsTr("Look")
            }
            RowLayout {
                Layout.fillWidth: true
                StyledRadioButton {
                    objectName: "chatLookCrtPlus"
                    text: qsTr("Standard")
                    onClicked: appSettings.repliesLook = "crtPlus"
                    Binding on checked { value: appSettings.repliesLook === "crtPlus" }
                }
                StyledRadioButton {
                    objectName: "chatLookProfileColors"
                    text: qsTr("Profile Colors")
                    onClicked: appSettings.repliesLook = "profileColors"
                    Binding on checked { value: appSettings.repliesLook === "profileColors" }
                }
                StyledRadioButton {
                    objectName: "chatLookProfileFont"
                    text: qsTr("Profile Colors and Font")
                    onClicked: appSettings.repliesLook = "profileFont"
                    Binding on checked { value: appSettings.repliesLook === "profileFont" }
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("Standard has CRT Plus's own colors. Profile Colors takes the pane's profile's colors, with the system's font; Profile Colors and Font takes its font too. Pane > Chat View Look picks one for the focused pane alone; this one is for the panes that have not picked one.")
            }
            Label {
                text: qsTr("Text Size")
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                StyledSlider {
                    id: textSizeSlider
                    objectName: "chatTextSize"
                    Layout.fillWidth: true
                    from: appSettings.smallestRepliesTextSize
                    to: appSettings.largestRepliesTextSize
                    stepSize: 0.5
                    onValueChanged: appSettings.repliesTextSize = value
                    Binding on value { value: appSettings.repliesTextSize }
                }
                Label {
                    text: qsTr("%1 pt").arg(textSizeSlider.value.toFixed(1))
                }
                Button {
                    objectName: "chatTextSizeReset"
                    text: qsTr("Default")
                    enabled: appSettings.repliesTextSize !== appSettings.defaultRepliesTextSize
                    onClicked: appSettings.repliesTextSize = appSettings.defaultRepliesTextSize
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("For Standard and Profile Colors; Profile Colors and Font starts at the terminal's size. View > Zoom In and Zoom Out change a pane's own, and View > Actual Text Size brings it back to this.")
            }
        }

        // READ ALOUD ///////////////////////////////////////////////////////////
        // Settings > Speech's, not repeated here.
        SectionHeader {
            text: qsTr("Read Aloud")
        }
        ColumnLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("Pane > Read Chat Aloud, or the chat's speaker button, reads a pane's replies aloud as they come. The voice, its speed and the rest are in Settings > Speech.")
            }
            StyledCheckBox {
                objectName: "mutePrintingSounds"
                text: qsTr("Mute printing sounds")
                onClicked: appSettings.mutePrintingSounds = checked
                Binding on checked { value: appSettings.mutePrintingSounds }
            }
            StyledCheckBox {
                objectName: "mutePromptSounds"
                text: qsTr("Mute the sound of prompts you send")
                enabled: !appSettings.mutePrintingSounds
                onClicked: appSettings.mutePromptSounds = checked
                Binding on checked { value: appSettings.mutePromptSounds }
            }
            StyledCheckBox {
                objectName: "soundsFromUnfocusedPanes"
                text: qsTr("Play sounds from panes not in focus")
                enabled: !appSettings.mutePrintingSounds
                onClicked: appSettings.soundsFromUnfocusedPanes = checked
                Binding on checked { value: appSettings.soundsFromUnfocusedPanes }
            }
            Button {
                objectName: "chatSpeechSettings"
                text: qsTr("Speech Settings…")
                onClicked: settings_window.currentTab = settings_window.speechTab
            }
        }

        // CHAT FRAME ///////////////////////////////////////////////////////////
        // A frame round the chat, as Web > Web Frame's round a browser pane's
        // page; the terminal under it keeps its profile's. Off at Size 0.
        SectionHeader {
            text: qsTr("Chat Frame")
        }
        FrameControls {
            objectName: "chatFrame"
            Layout.fillWidth: true
            hasShininess: true
            hasColor: true
            frameSize: appSettings.chatFrameSize
            onNewFrameSize: function(value) { appSettings.chatFrameSize = value }
            topBottom: appSettings.chatFrameTopBottom
            onNewTopBottom: function(value) { appSettings.chatFrameTopBottom = value }
            hasRadius: true
            radius: appSettings.chatFrameRadius
            onNewRadius: function(value) { appSettings.chatFrameRadius = value }
            shininess: appSettings.chatFrameShininess
            onNewShininess: function(value) { appSettings.chatFrameShininess = value }
            frameColor: appSettings.chatFrameColor
            onNewFrameColor: function(value) { appSettings.chatFrameColor = value.toString() }
            solid: appSettings.chatFrameSolid
            onNewSolid: function(value) { appSettings.chatFrameSolid = value }
            flat: appSettings.chatFrameFlat
            onNewFlat: function(value) { appSettings.chatFrameFlat = value }
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            opacity: 0.7
            text: qsTr("Drag a corner of a pane's chat frame to give that pane a size of its own, or with ⌘ held a radius of its own. Double-click the corner, or choose Pane > Reset Frame, to go back to these. A pane's terminal keeps its profile's frame, and so does its chat in that profile's look, where the profile has one.")
        }
    }
}
