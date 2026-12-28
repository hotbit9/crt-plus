// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The profile a Settings page changes: that of the pane in use, built in or
// custom, and once it is changed, Revert and Save to Profile. Its height
// stays as the buttons come and go, so the page under it does not move.
import QtQuick 2.2
import QtQuick.Controls 2.1
import QtQuick.Layouts 1.1

FocusScope {
    id: bar
    objectName: "profileBar"
    implicitHeight: 40

    readonly property int index: appSettings.currentProfileIndex
    // ListModel.get() is read again on this: a rename or a row moved changes
    // no property the bindings below see.
    property int _rows: 0
    Connections {
        target: appSettings.profilesList
        function onDataChanged() { bar._rows++ }
        function onRowsInserted() { bar._rows++ }
        function onRowsRemoved() { bar._rows++ }
        function onRowsMoved() { bar._rows++ }
        function onModelReset() { bar._rows++ }
    }
    readonly property var row: _rows >= 0 && index >= 0 && index < appSettings.profilesList.count
                               ? appSettings.profilesList.get(index) : null
    readonly property bool hasProfile: !!row && row.obj_string !== ""
    readonly property string profileName: hasProfile ? row.text : ""
    readonly property bool builtin: hasProfile && !!row.builtin
    readonly property bool changed: hasProfile && appSettings.profileDirty

    Rectangle {
        anchors.fill: parent
        radius: 6
        color: Qt.rgba(palette.text.r, palette.text.g, palette.text.b, 0.06)
        border.color: Qt.rgba(palette.text.r, palette.text.g, palette.text.b, 0.12)
    }

    RowLayout {
        anchors { fill: parent; leftMargin: 12; rightMargin: 6 }
        spacing: 8

        Label {
            objectName: "profileBarName"
            Layout.fillWidth: true
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: bar.hasProfile
                  ? qsTr("Profile: %1 (%2)").arg(bar.profileName).arg(bar.builtin ? qsTr("Built-in") : qsTr("Custom"))
                  : qsTr("No profile")
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }
        Label {
            objectName: "profileBarChanged"
            visible: bar.changed
            opacity: 0.7
            text: qsTr("Changes not saved")
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }
        Button {
            objectName: "profileBarRevert"
            visible: bar.changed
            text: qsTr("Revert")
            activeFocusOnTab: true
            Accessible.name: qsTr("Revert to the saved %1 profile").arg(bar.profileName)
            Accessible.description: qsTr("Loads the profile as it was saved, undoing these changes")
            onClicked: appSettings.loadProfile(bar.index)
        }
        Button {
            objectName: "profileBarSave"
            visible: bar.changed
            text: qsTr("Save to Profile")
            activeFocusOnTab: true
            Accessible.name: qsTr("Save the changes to the %1 profile").arg(bar.profileName)
            onClicked: appSettings.saveToCurrentProfile()
        }
    }
}
