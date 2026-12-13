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
import QtQuick.Controls
import "utils.js" as Utils

// What a simulator or an Android pane shows while this Mac lacks what the
// pane needs: what is missing and what to do, in words for someone who may
// never have used Xcode or Android Studio, a button that takes the person to
// it, and Try Again, which looks again in the same pane. In the middle of the
// room, and scrolled by the wheel where the room is too low.
// CRT Plus installs and selects nothing itself: a command is shown, to be
// copied. Links open in the Mac's own apps, not in a browser pane.
Flickable {
    id: setupScreen

    /// What is lacking: SimulatorDevices' setup, or AndroidEmulators' with
    /// `android`; null for nothing.
    property var setup: null
    property bool android: false
    /// The pane's colours (Settings > Simulator > Pane).
    property bool dark: true
    /// What is missing, in a few words, for the pane's header; "" for nothing.
    readonly property string title: _words.title || ""

    /// Try Again was clicked.
    signal tryAgain()

    visible: title !== ""
    clip: true
    // A press is the pane's: only the wheel scrolls.
    acceptedButtons: Qt.NoButton
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: Math.max(height, words.height + 32)
    ScrollBar.vertical: ScrollBar { focusPolicy: Qt.NoFocus }

    // What to say of `setup`: { title, text, command, button, open }, command
    // "" for none, and open() what the button does.
    readonly property var _words: {
        if (!setup || !setup.problem) return {}
        return (android ? _androidWords() : _xcodeWords()) || {}
    }

    function _xcodeWords() {
        var openXcode = { button: qsTr("Open Xcode"), open: function() { _openApp(setup.xcode) } }
        switch (setup.problem) {
        case "noXcode":
            return { title: qsTr("No Xcode"),
                     text: qsTr("Simulator panes need Xcode, which is free on the Mac App Store. Open it once after installing, so it can finish setting up."),
                     button: qsTr("Get Xcode"),
                     // The App Store's own page, without the browser.
                     open: function() { Qt.openUrlExternally("macappstore://apps.apple.com/app/xcode/id497799835") } }
        case "xcodeNotSelected":
            return _withCommand({ title: qsTr("Xcode Not Selected"),
                     text: qsTr("Xcode is installed, but this Mac is not set to use it. Run this command in a terminal, which asks for your password:") },
                     "sudo xcode-select -s " + _quoted(setup.xcode + "/Contents/Developer"))
        case "xcodeNotSetUp":
            return Object.assign({ title: qsTr("Xcode Not Set Up"),
                     text: qsTr("Open Xcode once so it can finish installing, then try again.") }, openXcode)
        case "noRuntime":
            return Object.assign({ title: qsTr("No Simulators"),
                     text: qsTr("Xcode has not downloaded iOS for its simulators yet. Get iOS in Xcode > Settings > Components, then try again.") },
                     setup.deviceHub ? { button: qsTr("Open Xcode Settings"),
                                         open: function() { simulatorDevices.openXcodeComponents(setup.xcode) } } : openXcode)
        case "noDevice":
            if (setup.deviceHub)
                return { title: qsTr("No Simulators"),
                         text: qsTr("Xcode has no simulated device yet. In Device Hub, click + at the top of the sidebar, choose a device under Simulators and create it, then try again."),
                         button: qsTr("Open Device Hub"), open: function() { _openApp(setup.deviceHub) } }
            return Object.assign({ title: qsTr("No Simulators"),
                     text: qsTr("Xcode has no simulated device yet. In Xcode, choose Window > Devices and Simulators, click + under Simulators and create a device, then try again.") }, openXcode)
        }
        return null
    }

    function _androidWords() {
        var getStudio = { button: qsTr("Get Android Studio"),
                          open: function() { Qt.openUrlExternally("https://developer.android.com/studio") } }
        var studio = setup.studio ? { button: qsTr("Open Android Studio"),
                                      open: function() { _openApp(setup.studio) } } : getStudio
        // Where AndroidSdk::find looks: an SDK elsewhere is not found.
        var looked = qsTr("CRT Plus looks for the Android SDK in %1.").arg((setup.looked || []).join(qsTr(" and ")))
        switch (setup.problem) {
        case "noStudio":
            return Object.assign({ title: qsTr("No Android Studio"),
                     text: qsTr("Android panes need Android Studio, which is free from Google. Open it once after installing, so it can set up the Android SDK.")
                           + "\n\n" + looked }, getStudio)
        case "noSdk":
            return Object.assign({ title: qsTr("No Android SDK"),
                     text: qsTr("Open Android Studio once so it can set up the Android SDK, then try again.")
                           + "\n\n" + looked }, studio)
        case "noEmulator":
            var lacking = { title: qsTr("No Android Emulator") }
            if (!setup.studio && setup.sdkManager) {
                lacking.text = qsTr("The Android SDK on this Mac lacks the Android Emulator. Run this command in a terminal:")
                return _withCommand(lacking, _quoted(setup.sdkManager) + " emulator")
            }
            lacking.text = setup.studio
                ? qsTr("The Android SDK on this Mac lacks the Android Emulator. In Android Studio, open SDK Manager, choose Android Emulator under SDK Tools and click Apply, then try again.")
                : qsTr("The Android SDK on this Mac lacks the Android Emulator. Android Studio, which is free from Google, installs it: in its SDK Manager, under SDK Tools.")
            return Object.assign(lacking, studio)
        case "noDevice":
            return Object.assign({ title: qsTr("No Virtual Devices"),
                     text: setup.studio
                        ? qsTr("There is no Android virtual device yet. In Android Studio, open Device Manager and create one, then try again. Without a project open, it is under More Actions > Virtual Device Manager.")
                        : qsTr("There is no Android virtual device yet. Create one with the SDK's avdmanager, or with the Device Manager of Android Studio, which is free from Google, then try again.") }, studio)
        }
        return null
    }

    function _withCommand(words, command) {
        words.command = command
        words.button = copiedTimer.running ? qsTr("Copied") : qsTr("Copy Command")
        words.open = function() {
            fileIO.setClipboardText(command)
            copiedTimer.restart()
        }
        return words
    }

    // `path` as one word of a shell command.
    function _quoted(path) {
        return '"' + String(path).replace(/(["\\$`])/g, "\\$1") + '"'
    }

    function _openApp(path) {
        Qt.openUrlExternally(Utils.localFileUrl(path))
    }

    Timer {
        id: copiedTimer
        interval: 2000
    }

    Column {
        id: words
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(16, (setupScreen.height - height) / 2)
        width: Math.min(setupScreen.width - 32, 360)
        spacing: 12

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: setupScreen._words.text || ""
            font.pixelSize: 13
            color: setupScreen.dark ? "#e8e8ea" : "#1c1c1e"
            opacity: 0.7
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }
        Rectangle {
            width: parent.width
            height: commandText.height + 16
            visible: commandText.text !== ""
            radius: 6
            color: setupScreen.dark ? "#2c2c2e" : "#ffffff"
            border.width: 1
            border.color: setupScreen.dark ? "#48484a" : "#d1d1d6"
            Text {
                id: commandText
                anchors.centerIn: parent
                width: parent.width - 16
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                text: setupScreen._words.command || ""
                font.family: "Menlo"
                font.pixelSize: 12
                color: setupScreen.dark ? "#e8e8ea" : "#1c1c1e"
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }
        }
        // Side by side, or one above the other where they do not fit.
        Grid {
            anchors.horizontalCenter: parent.horizontalCenter
            columns: fixButton.implicitWidth + againButton.implicitWidth + columnSpacing <= words.width ? 2 : 1
            columnSpacing: 8
            rowSpacing: 8
            horizontalItemAlignment: Grid.AlignHCenter
            Button {
                id: fixButton
                width: Math.min(implicitWidth, words.width)
                text: setupScreen._words.button || ""
                focusPolicy: Qt.NoFocus
                Accessible.name: text
                onClicked: setupScreen._words.open()
            }
            Button {
                id: againButton
                width: Math.min(implicitWidth, words.width)
                text: qsTr("Try Again")
                focusPolicy: Qt.NoFocus
                Accessible.name: text
                onClicked: setupScreen.tryAgain()
            }
        }
    }
}
