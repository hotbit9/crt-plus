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

Flickable {
    contentHeight: column.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    property string revokingDeviceId: ""
    property var remoteAccessBackend: null

    // The paired device whose name is being edited, or "".
    property string renamingDeviceId: ""
    // The paired devices as the list shows them. Every new list (statusPollTimer
    // asks for one every 5 seconds) makes the Repeater build its rows again,
    // and the name being edited would go with its field: so the list holds
    // still while a name is edited, and takes the latest when the edit ends --
    // or when Remote Access is turned off, which ends it.
    property var latestDevices: remoteAccessBackend.enabled ? remoteAccessBackend.pairedDevices : []
    property var shownDevices: []
    onLatestDevicesChanged: {
        if (!remoteAccessBackend.enabled)
            renamingDeviceId = ""
        if (renamingDeviceId === "")
            shownDevices = latestDevices
    }
    onRenamingDeviceIdChanged: if (renamingDeviceId === "") shownDevices = latestDevices

    // A name field's edit ended with the name typed: Return, or the field
    // losing focus -- also to another row's Rename, whose edit goes on. The
    // daemon answers with the list (RemoteAccessBackend::renameDevice). Sent
    // before the edit ends, which builds the rows again.
    function commitRename(deviceId, text) {
        remoteAccessBackend.renameDevice(deviceId, text)
        if (renamingDeviceId === deviceId)
            renamingDeviceId = ""
    }

    Timer {
        id: revokeResetTimer
        interval: 5000
        onTriggered: revokingDeviceId = ""
    }

    function formatRelativeDate(timestamp, prefix) {
        if (timestamp <= 0)
            return ""
        var now = Math.floor(Date.now() / 1000)
        var elapsed = now - timestamp
        if (elapsed < 60)
            return qsTr("%1 just now").arg(prefix)
        if (elapsed < 3600) {
            var mins = Math.floor(elapsed / 60)
            return qsTr("%1 %2m ago").arg(prefix).arg(mins)
        }
        var hours = Math.floor(elapsed / 3600)
        if (hours < 24)
            return qsTr("%1 %2h ago").arg(prefix).arg(hours)
        var days = Math.floor(hours / 24)
        return qsTr("%1 %2d ago").arg(prefix).arg(days)
    }

    // Why the last device that used a code is not paired, or "" (PairingOutcome
    // in shared/local_protocol.h). The device's name goes in last, so a "%1" in it
    // stays text.
    function pairingFailureText(failure) {
        if (!failure || failure.outcome === undefined)
            return ""
        var name = failure.deviceName ? "“" + failure.deviceName + "”" : qsTr("the device")
        if (failure.outcome === 1)   // PAIRING_NOT_SAVED
            return qsTr("Could not pair %2: the Mac could not save it (%1). Nothing was paired; generate a new code to try again.")
                   .arg(failure.error).arg(name)
        return qsTr("Pairing with %1 did not finish: the device disconnected before the Mac saved it. Nothing was paired; generate a new code to try again.")
               .arg(name)
    }

    // For a revoked device the Mac has not saved as revoked yet
    // (PairedStoreState in shared/local_protocol.h).
    function unsavedRevocationText(state, error) {
        if (state === 2)   // PAIRED_STORE_RETRYING
            return qsTr("Revoked, but not saved yet: the Mac could not save the change (%1). This device can no longer connect, but if the daemon restarted before the change is saved (when this Mac restarts, for example), it would be paired again. CRT Plus keeps trying.")
                   .arg(error)
        return qsTr("Revoking…")
    }

    // Under a paired device's name: while it is edited, how the edit ends;
    // otherwise, with a name the person gave it, the one it gave itself. That
    // name goes in last, so a "%1" in it stays text.
    function renameNoteText(renaming, customName, ownName) {
        if (renaming)
            return ownName === ""
                   ? qsTr("OK or Return renames it, Cancel or Escape leaves it. Left empty, it goes by its own name.")
                   : qsTr("OK or Return renames it, Cancel or Escape leaves it. Left empty, it goes by its own name, “%1”.").arg(ownName)
        if (customName === "" || ownName === "")
            return ""
        return ownName
    }

    function deviceIconSymbol(name) {
        if (!name) return "desktopcomputer"
        var lower = name.toLowerCase()
        if (lower.indexOf("ipad") !== -1) return "ipad"
        if (lower.indexOf("iphone") !== -1) return "iphone"
        if (lower.indexOf("ipod") !== -1) return "ipodtouch"
        return "iphone"
    }

    // Refresh status and device list when tab becomes visible
    Component.onCompleted: {
        shownDevices = latestDevices
        if (remoteAccessBackend.enabled) {
            remoteAccessBackend.refreshStatus()
            remoteAccessBackend.refreshDevices()
            remoteAccessBackend.refreshPairedDevices()
        }
    }

    // Poll remote status and device list every 5 seconds while this tab is visible
    Timer {
        id: statusPollTimer
        interval: 5000
        running: visible && remoteAccessBackend.enabled
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            remoteAccessBackend.refreshStatus()
            remoteAccessBackend.refreshDevices()
            remoteAccessBackend.refreshPairedDevices()
        }
    }

    ColumnLayout {
        id: column
        width: parent.width

        // COMPANION APP BANNER /////////////////////////////////////////////////
        Item {
            id: bannerWrapper
            Layout.fillWidth: true
            Layout.preferredHeight: bannerShow ? bannerContent.implicitHeight : 0
            clip: true
            opacity: bannerShow ? 1.0 : 0.0

            property bool bannerShow: companionAppName !== "" && !remoteAccessBackend.enabled

            Behavior on Layout.preferredHeight { NumberAnimation { duration: 250; easing.type: Easing.InOutQuad } }
            Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.InOutQuad } }

            ColumnLayout {
                id: bannerContent
                width: parent.width
                spacing: 0

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    Layout.bottomMargin: 12
                    Layout.preferredHeight: bannerRow.implicitHeight + 20
                    radius: 8
                    color: Qt.rgba(palette.highlight.r, palette.highlight.g, palette.highlight.b, 0.08)
                    border.color: Qt.rgba(palette.highlight.r, palette.highlight.g, palette.highlight.b, 0.25)
                    border.width: 1

                    RowLayout {
                        id: bannerRow
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 10

                        Image {
                            property bool isDark: Utils.isDark(palette.window)
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            Layout.alignment: Qt.AlignVCenter
                            source: "image://sfsymbol/apps.iphone?size=32&mono=1&dark=" + (isDark ? "1" : "0")
                            sourceSize.height: 32
                            fillMode: Image.PreserveAspectFit
                            opacity: 0.8
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Label {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                text: companionAppName + " — " + companionAppDesc
                            }

                            Label {
                                text: qsTr("View on the App Store")
                                color: palette.highlight
                                font.underline: appStoreMouseArea.containsMouse

                                MouseArea {
                                    id: appStoreMouseArea
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    hoverEnabled: true
                                    onClicked: Qt.openUrlExternally(companionAppUrl)
                                }
                            }
                        }
                    }
                }

                Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.bottomMargin: 8
                    opacity: 0.5
                    font.italic: true
                    text: companionAppCaption
                    visible: companionAppCaption !== ""
                }
            }
        }

        // ENABLE ///////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Remote Access")
            showSeparator: false
        }

        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: qsTr("Allow devices to connect to your terminal sessions over the local network. When enabled, the daemon listens for secure TLS connections and advertises via Bonjour.")
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 8
            StyledSwitch {
                id: enableSwitch
                text: qsTr("Enable Remote Access")
                checked: remoteAccessBackend.enabled
                onToggled: remoteAccessBackend.enabled = checked
            }
        }

        // STATUS ///////////////////////////////////////////////////////////////
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            visible: remoteAccessBackend.enabled
            spacing: 8

            Rectangle {
                width: 8
                height: 8
                radius: 4
                color: remoteAccessBackend.remoteActive ? "#4caf50" : "#ff9800"
            }

            Label {
                text: {
                    if (!remoteAccessBackend.remoteActive)
                        return qsTr("Starting...")
                    if (remoteAccessBackend.remoteClientCount === 0)
                        return qsTr("Active -- no clients connected")
                    if (remoteAccessBackend.remoteClientCount === 1)
                        return qsTr("Active -- 1 client connected")
                    return qsTr("Active -- %1 clients connected").arg(remoteAccessBackend.remoteClientCount)
                }
                opacity: 0.7
            }
        }

        // CONNECTED PANES //////////////////////////////////////////////////////
        // Whether a pane a device is attached to is locked on this Mac
        // (appSettings.lockRemotePanes, TerminalContainer). Applies at once,
        // also to panes a device is attached to now.
        SectionHeader {
            text: qsTr("Connected Panes")
            visible: remoteAccessBackend.enabled
        }

        StyledCheckBox {
            text: qsTr("Lock a pane while a device is connected to it")
            Layout.fillWidth: true
            visible: remoteAccessBackend.enabled
            onCheckedChanged: appSettings.lockRemotePanes = checked
            Binding on checked { value: appSettings.lockRemotePanes }
        }

        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            opacity: 0.6
            visible: remoteAccessBackend.enabled
            text: qsTr("On, the pane is covered on this Mac and takes no typing until you choose Restore Control, which disconnects the device from it. Off, the pane stays live here as well: you and the device both see it and can type in it. Binoculars on its tab or its header, or “Shared” in the window's title, show that a device is connected; clicking the binoculars on the pane's header, or right-clicking the pane, disconnects it.")
        }

        // PORT /////////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Network")
            visible: remoteAccessBackend.enabled
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            visible: remoteAccessBackend.enabled

            Label {
                text: qsTr("TCP Port")
            }
            RowLayout {
                Layout.fillWidth: true
                TextField {
                    id: portField
                    Layout.preferredWidth: 100
                    text: remoteAccessBackend.tcpPort
                    validator: IntValidator { bottom: 1; top: 65535 }
                    onEditingFinished: {
                        var port = parseInt(text)
                        if (port >= 1 && port <= 65535)
                            remoteAccessBackend.tcpPort = port
                    }
                    function saveSetting() {
                        var port = parseInt(text)
                        if (port >= 1 && port <= 65535)
                            remoteAccessBackend.tcpPort = port
                    }
                    Component.onCompleted: settings_window.closing.connect(saveSetting)
                }
                Label {
                    text: qsTr("Default: 4850")
                    opacity: 0.5
                }
            }
        }

        // PAIRING //////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Device Pairing")
            visible: remoteAccessBackend.enabled
        }

        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            visible: remoteAccessBackend.enabled
            text: qsTr("To pair a device, enter the code shown below on the remote device. The code expires after 5 minutes.")
        }

        // Pairing code display
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 12
            visible: remoteAccessBackend.enabled
            spacing: 8

            // Code display or generate button
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: codeRow.implicitHeight
                visible: remoteAccessBackend.pairingCode !== ""

                RowLayout {
                    id: codeRow
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 12

                    Repeater {
                        model: remoteAccessBackend.pairingCode.length

                        Rectangle {
                            width: 44
                            height: 56
                            radius: 8
                            color: Qt.rgba(palette.highlight.r, palette.highlight.g, palette.highlight.b, 0.15)
                            border.color: palette.highlight
                            border.width: 1

                            Label {
                                anchors.centerIn: parent
                                text: remoteAccessBackend.pairingCode.charAt(index)
                                font.pixelSize: 28
                                font.bold: true
                                font.family: "Menlo"
                                color: palette.text
                            }
                        }
                    }
                }
            }

            // Timer display
            Label {
                Layout.alignment: Qt.AlignHCenter
                visible: remoteAccessBackend.pairingCode !== ""
                opacity: 0.6
                text: {
                    var secs = remoteAccessBackend.pairingCodeSecondsLeft
                    if (secs <= 0)
                        return qsTr("Expired")
                    var mins = Math.floor(secs / 60)
                    var s = secs % 60
                    return qsTr("Expires in %1:%2").arg(mins).arg(s < 10 ? "0" + s : s)
                }
                color: remoteAccessBackend.pairingCodeSecondsLeft <= 30
                       ? "#ff5722" : palette.text
            }

            // A device that used the code but is not paired
            Label {
                Layout.fillWidth: true
                visible: text !== ""
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                color: "#e53935"
                textFormat: Text.PlainText
                text: pairingFailureText(remoteAccessBackend.pairingFailure)
            }

            // Generate / Regenerate button
            Button {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 4
                text: remoteAccessBackend.pairingCode === ""
                      ? qsTr("Generate Pairing Code")
                      : qsTr("Generate New Code")
                onClicked: remoteAccessBackend.generatePairingCode()
            }
        }

        // DEVICES ///////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Devices")
            visible: remoteAccessBackend.enabled
                     && (remoteAccessBackend.pairedDevices.length > 0
                         || remoteAccessBackend.unsavedRevocations.length > 0)
        }

        // Revoked devices the Mac has not saved as revoked yet: never shown as
        // done until they are.
        Repeater {
            model: remoteAccessBackend.enabled ? remoteAccessBackend.unsavedRevocations : []

            Rectangle {
                Layout.fillWidth: true
                Layout.leftMargin: 4
                Layout.rightMargin: 4
                Layout.preferredHeight: unsavedCol.implicitHeight + 16
                radius: 6
                color: Qt.rgba(0.9, 0.22, 0.21, 0.08)
                border.color: Qt.rgba(0.9, 0.22, 0.21, 0.35)
                border.width: 1

                ColumnLayout {
                    id: unsavedCol
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 2

                    Label {
                        Layout.fillWidth: true
                        font.bold: true
                        textFormat: Text.PlainText
                        text: modelData.deviceName || qsTr("Unknown Device")
                    }

                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        opacity: 0.8
                        textFormat: Text.PlainText
                        text: unsavedRevocationText(remoteAccessBackend.deviceStoreState,
                                                    remoteAccessBackend.deviceStoreError)
                    }
                }
            }
        }

        Repeater {
            model: shownDevices

            Rectangle {
                id: deviceRow
                property bool renaming: renamingDeviceId !== "" && renamingDeviceId === modelData.deviceId
                Layout.fillWidth: true
                Layout.leftMargin: 4
                Layout.rightMargin: 4
                Layout.preferredHeight: deviceCol.implicitHeight + 16
                radius: 6
                color: Qt.rgba(palette.text.r, palette.text.g, palette.text.b, 0.04)
                border.color: Qt.rgba(palette.text.r, palette.text.g, palette.text.b, 0.08)
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 0

                    Item {
                        Layout.preferredWidth: 28
                        Layout.minimumWidth: 28
                        Layout.maximumWidth: 28
                        Layout.preferredHeight: 28
                        Layout.alignment: Qt.AlignVCenter

                        Image {
                            property bool isDark: Utils.isDark(palette.window)
                            anchors.centerIn: parent
                            // Explicit width/height clamp the Image to the container so the
                            // glyph can't grow beyond it on displays where the SFSymbol
                            // provider returns a pixmap with a larger intrinsic size.
                            width: 24
                            height: 24
                            // By the name the device gave itself: one the person gives it
                            // says nothing of what it is.
                            source: "image://sfsymbol/" + deviceIconSymbol(modelData.ownName || modelData.deviceName) + "?size=24&mono=1&dark=" + (isDark ? "1" : "0")
                            sourceSize.width: 24
                            sourceSize.height: 24
                            fillMode: Image.PreserveAspectFit
                            opacity: 0.7
                        }
                    }

                    ColumnLayout {
                        id: deviceCol
                        Layout.fillWidth: true
                        spacing: 2

                        // Filling the width lets the column take the row's room in
                        // every row; a column with no such child stops at its own
                        // width, and the row spreads what is left between its items.
                        Label {
                            visible: !deviceRow.renaming
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: modelData.deviceName || qsTr("Unknown Device")
                            font.bold: true
                        }

                        // The name the Mac calls the device by, in its place while
                        // it is edited (Rename): Return or leaving the field keeps
                        // it, Escape drops it, empty gives the device its own.
                        TextField {
                            id: nameField
                            visible: deviceRow.renaming
                            Layout.fillWidth: true
                            selectByMouse: true
                            // In characters; deviceNameFits holds it to the bytes
                            // the daemon takes (PAIRED_DEVICE_NAME_MAX).
                            maximumLength: remoteAccessBackend.deviceNameMaxBytes
                            property string lastFit: ""
                            onTextChanged: {
                                if (remoteAccessBackend.deviceNameFits(text)) {
                                    lastFit = text
                                    return
                                }
                                var at = cursorPosition - (text.length - lastFit.length)
                                text = lastFit
                                cursorPosition = Math.max(0, Math.min(at, text.length))
                            }
                            // From Rename to Escape or the edit's end: the field
                            // also loses focus as it hides, which ends nothing then.
                            property bool editing: false
                            // The edit's two ends, for the keys and OK / Cancel alike.
                            function commitEdit() {
                                if (!editing)
                                    return
                                editing = false
                                commitRename(modelData.deviceId, text)
                            }
                            function cancelEdit() {
                                editing = false
                                if (renamingDeviceId === modelData.deviceId)
                                    renamingDeviceId = ""
                            }
                            onEditingFinished: commitEdit()
                            Keys.onEscapePressed: cancelEdit()
                        }

                        Label {
                            visible: text !== ""
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            opacity: 0.6
                            textFormat: Text.PlainText
                            text: renameNoteText(deviceRow.renaming, modelData.customName || "", modelData.ownName || "")
                        }

                        RowLayout {
                            spacing: 12

                            // Connected status with green dot
                            RowLayout {
                                spacing: 4
                                visible: modelData.connected
                                Rectangle {
                                    width: 6
                                    height: 6
                                    radius: 3
                                    color: "#4caf50"
                                }
                                Label {
                                    text: {
                                        var s = qsTr("Connected")
                                        if (modelData.connectedSince > 0)
                                            s = formatRelativeDate(modelData.connectedSince, qsTr("Connected"))
                                        if (modelData.attachedSessions > 0)
                                            s += modelData.attachedSessions === 1
                                                ? qsTr(" · 1 session")
                                                : qsTr(" · %1 sessions").arg(modelData.attachedSessions)
                                        return s
                                    }
                                    color: "#4caf50"
                                    opacity: 0.8
                                }
                            }

                            // Offline: last seen
                            Label {
                                visible: !modelData.connected && modelData.lastSeen > 0
                                opacity: 0.6
                                text: formatRelativeDate(modelData.lastSeen, qsTr("Last seen"))
                            }

                            // Paired date
                            Label {
                                opacity: 0.5
                                text: formatRelativeDate(modelData.pairedAt, qsTr("Paired"))
                            }
                        }
                    }

                    // The row's buttons, together at its right end: spaced alike
                    // whichever of them show.
                    RowLayout {
                        spacing: 6
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter

                        // Disconnect button (only when connected)
                        Button {
                            visible: modelData.connected
                            text: qsTr("Disconnect")
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            contentItem: Label { text: parent.text; color: "#e53935"; horizontalAlignment: Text.AlignHCenter }
                            onClicked: remoteAccessBackend.disconnectDevice(modelData.fd)
                        }

                        // Invisible spacer when not connected to keep labels aligned
                        Item {
                            visible: !modelData.connected
                            implicitWidth: disconnectSizer.implicitWidth
                            implicitHeight: disconnectSizer.implicitHeight
                            Button { id: disconnectSizer; text: qsTr("Disconnect"); visible: false }
                        }

                        Button {
                            visible: !deviceRow.renaming
                            text: qsTr("Rename")
                            contentItem: Label { text: parent.text; color: palette.text; horizontalAlignment: Text.AlignHCenter }
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            onClicked: {
                                nameField.text = modelData.deviceName || ""
                                nameField.editing = true
                                renamingDeviceId = modelData.deviceId
                                nameField.forceActiveFocus()
                                nameField.selectAll()
                            }
                        }

                        // OK / Cancel while the name is edited, in place of Rename and
                        // Revoke. Neither takes focus, so the field keeps it: a click on
                        // Cancel ends no edit by focus, which would keep the name.
                        Button {
                            visible: deviceRow.renaming
                            focusPolicy: Qt.NoFocus
                            text: qsTr("OK")
                            contentItem: Label { text: parent.text; color: palette.text; horizontalAlignment: Text.AlignHCenter }
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            onClicked: nameField.commitEdit()
                        }
                        Button {
                            visible: deviceRow.renaming
                            focusPolicy: Qt.NoFocus
                            text: qsTr("Cancel")
                            contentItem: Label { text: parent.text; color: palette.text; horizontalAlignment: Text.AlignHCenter }
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            onClicked: nameField.cancelEdit()
                        }

                        // Revoke / Cancel buttons
                        Button {
                            visible: !revokeBtn.confirming && !deviceRow.renaming
                            text: qsTr("Revoke")
                            contentItem: Label { text: parent.text; color: palette.text; horizontalAlignment: Text.AlignHCenter }
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            onClicked: {
                                revokingDeviceId = modelData.deviceId
                                revokeResetTimer.restart()
                            }
                        }
                        Button {
                            id: revokeBtn
                            property bool confirming: revokingDeviceId === modelData.deviceId
                            visible: confirming && !deviceRow.renaming
                            text: qsTr("Confirm")
                            palette.button: "#e53935"
                            contentItem: Label { text: parent.text; color: "#ffffff"; horizontalAlignment: Text.AlignHCenter }
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            onClicked: {
                                revokingDeviceId = ""
                                revokeResetTimer.stop()
                                remoteAccessBackend.revokeDevice(modelData.deviceId)
                            }
                        }
                        Button {
                            visible: revokeBtn.confirming && !deviceRow.renaming
                            text: qsTr("Cancel")
                            contentItem: Label { text: parent.text; color: palette.text; horizontalAlignment: Text.AlignHCenter }
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            onClicked: {
                                revokingDeviceId = ""
                                revokeResetTimer.stop()
                            }
                        }
                    }
                }
            }
        }

        // Empty state
        Label {
            Layout.fillWidth: true
            Layout.topMargin: 4
            visible: remoteAccessBackend.enabled
                     && remoteAccessBackend.remoteActive
                     && remoteAccessBackend.pairedDevices.length === 0
                     && remoteAccessBackend.unsavedRevocations.length === 0
            opacity: 0.5
            text: qsTr("No paired devices yet.")
        }

        Item { height: 20 }
    }
}
