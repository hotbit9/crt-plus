import QtQuick 2.2
import QtQuick.Controls 2.4
import QtQuick.Layouts 1.1
import QtQuick.Dialogs
import "ProfileTools.js" as ProfileTools

RowLayout {
    id: profilesTab
    spacing: 12

    // Selection state — tracks index into appSettings.profilesList
    property int selectedIndex: appSettings.currentProfileIndex

    // Shared style for profile list boxes
    readonly property color listBorderColor: Qt.rgba(palette.text.r, palette.text.g, palette.text.b, 0.15)

    Connections {
        target: appSettings
        function onProfileChanged() {
            selectedIndex = appSettings.currentProfileIndex
        }
        // Here or by an AI tool: the selection stays on the profile it was on.
        function onProfileRemoved(index) {
            selectedIndex = selectedIndex === index ? appSettings.currentProfileIndex
                                                    : ProfileTools.indexAfterRemoval(selectedIndex, index)
        }
    }

    /// Why profile `name` cannot be removed, for the person: what uses it
    /// (appSettings.profileUses) and what to do first.
    function inUseMessage(name, uses) {
        var users = ProfileTools.usersPhrase(uses)
        if (users === "")
            return qsTr("%1 is the default profile. Choose another default profile first.").arg(name)
        if (!uses.isDefault)
            return qsTr("%1 is used by %2. Choose another profile for them first.").arg(name).arg(users)
        return qsTr("%1 is used by %2 and is the default profile. Choose another profile for them, and another default profile, first.")
            .arg(name).arg(users)
    }

    /// Tells the person why profile `name` was not removed
    /// (appSettings.profileRemovalProblem).
    function explainRemoval(name, problem) {
        if (problem.kind === "uses")
            nativeAlert.message(qsTr("Profile in use"), inUseMessage(name, problem.uses))
        else if (problem.kind === "restore")
            nativeAlert.message(qsTr("Restoring tabs"),
                                qsTr("%1 cannot be removed while CRT Plus restores your last session. Try again once it is done.").arg(name))
    }

    /// The profile list's rows, for ProfileTools.findCustomProfile.
    function profileRows() {
        var rows = []
        for (var i = 0; i < appSettings.profilesList.count; i++) {
            var row = appSettings.profilesList.get(i)
            rows.push({ text: row.text, obj_string: row.obj_string, builtin: row.builtin })
        }
        return rows
    }

    // PROFILE LISTS ////////////////////////////////////////////////////////
    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 10

        Label {
            id: builtinLabel
            text: qsTr("Built-in")
            font.bold: true
            font.pixelSize: 13
            opacity: 0.6
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 6
            color: palette.base
            border.width: 1
            border.color: listBorderColor
            clip: true

            Flickable {
                anchors.fill: parent
                anchors.margins: 1
                contentHeight: builtinColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: builtinColumn
                    width: parent.width
                    Repeater {
                        model: appSettings.profilesList
                        delegate: Rectangle {
                            property bool isSeparator: model.obj_string === ""
                            property bool isBuiltin: model.builtin
                            width: builtinColumn.width
                            height: isBuiltin && !isSeparator ? delegateLabel.height : 0
                            visible: isBuiltin && !isSeparator
                            color: index === selectedIndex ? palette.highlight : "transparent"
                            MouseArea {
                                anchors.fill: parent
                                onClicked: selectedIndex = index
                                onDoubleClicked: appSettings.loadProfile(index)
                            }
                            Label {
                                id: delegateLabel
                                leftPadding: 4
                                // A profile's name, an AI tool's among them: plain text.
                                textFormat: Text.PlainText
                                text: {
                                    var name = model.text
                                    if (name === appSettings.defaultProfileName)
                                        return name + " \u2605"
                                    return name
                                }
                                font.bold: index === appSettings.currentProfileIndex
                                color: index === selectedIndex ? palette.highlightedText : palette.text
                            }
                        }
                    }
                }
            }
        }

        Label {
            text: qsTr("Custom")
            font.bold: true
            font.pixelSize: 13
            opacity: 0.6
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 6
            color: palette.base
            border.width: 1
            border.color: listBorderColor
            clip: true

            Flickable {
                anchors.fill: parent
                anchors.margins: 1
                contentHeight: customColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: customColumn
                    width: parent.width
                    Repeater {
                        model: appSettings.profilesList
                        delegate: Rectangle {
                            property bool isSeparator: model.obj_string === ""
                            property bool isBuiltin: model.builtin
                            width: customColumn.width
                            height: !isBuiltin && !isSeparator ? delegateLabel.height : 0
                            visible: !isBuiltin && !isSeparator
                            color: index === selectedIndex ? palette.highlight : "transparent"
                            MouseArea {
                                anchors.fill: parent
                                onClicked: selectedIndex = index
                                onDoubleClicked: appSettings.loadProfile(index)
                            }
                            Label {
                                id: delegateLabel
                                leftPadding: 4
                                // A profile's name, an AI tool's among them: plain text.
                                textFormat: Text.PlainText
                                text: {
                                    var name = model.text
                                    if (name === appSettings.defaultProfileName)
                                        return name + " \u2605"
                                    return name
                                }
                                font.bold: index === appSettings.currentProfileIndex
                                color: index === selectedIndex ? palette.highlightedText : palette.text
                            }
                        }
                    }
                }
            }
        }
    }

    // ACTION BUTTONS ///////////////////////////////////////////////////////
    ColumnLayout {
        Layout.fillWidth: false
        Layout.alignment: Qt.AlignTop
        Layout.topMargin: builtinLabel.implicitHeight + 10
        Button {
            Layout.fillWidth: true
            text: qsTr("Duplicate")
            enabled: selectedIndex >= 0
            onClicked: {
                var profile = appSettings.profilesList.get(selectedIndex)
                var name = nativeAlert.prompt(qsTr("Duplicate selected Profile"), qsTr("Save as:"), profile.text)
                if (name !== "") {
                    appSettings.appendCustomProfile(name, profile.obj_string)
                    appSettings.storeCustomProfiles()
                    var newIndex = appSettings.profilesList.count - 1
                    appSettings.loadProfile(newIndex)
                    selectedIndex = newIndex
                }
            }
        }
        Button {
            Layout.fillWidth: true
            enabled: selectedIndex >= 0
                     && selectedIndex !== appSettings.currentProfileIndex
            text: qsTr("Apply")
            onClicked: appSettings.loadProfile(selectedIndex)
        }
        Button {
            Layout.fillWidth: true
            text: qsTr("Update")
            enabled: appSettings.currentProfileIndex >= 0
                     && appSettings.profileDirty
            onClicked: {
                var idx = appSettings.currentProfileIndex
                appSettings.updateProfileString(idx, appSettings.composeProfileString())
                appSettings._profileSnapshot = appSettings.composeProfileString()
                selectedIndex = idx
                feedbackLabel.text = qsTr("\u2713 Updated"); feedbackTimer.restart()
            }
        }
        Button {
            Layout.fillWidth: true
            text: qsTr("Reset")
            enabled: selectedIndex >= 0
                     && appSettings.profilesList.get(selectedIndex).builtin
                     && appSettings.isBuiltinProfileModified(selectedIndex)
            onClicked: {
                appSettings.resetBuiltinProfile(selectedIndex)
                appSettings.loadProfile(selectedIndex)
                feedbackLabel.text = qsTr("\u2713 Reset"); feedbackTimer.restart()
            }
        }
        Button {
            Layout.fillWidth: true
            text: qsTr("Remove")
            enabled: selectedIndex >= 0 && !appSettings.profilesList.get(
                         selectedIndex).builtin
            onClicked: {
                var chosen = appSettings.profilesList.get(selectedIndex)
                var profileName = chosen.text
                var profileString = chosen.obj_string
                var problem = appSettings.profileRemovalProblem(selectedIndex)
                if (problem) {
                    explainRemoval(profileName, problem)
                    return
                }
                if (nativeAlert.confirm(qsTr("Remove selected Profile"),
                                        qsTr("Confirm to remove \"%1\"?").arg(profileName),
                                        qsTr("Remove"))) {
                    // Found and checked again: an AI tool may have changed
                    // the list, or chosen this profile, while the alert was
                    // up. Found by what it is: a built-in may have its name.
                    var index = ProfileTools.findCustomProfile(profileRows(), profileName, profileString, selectedIndex)
                    if (index < 0) return
                    problem = appSettings.removeCustomProfile(index)
                    if (problem) {
                        explainRemoval(profileName, problem)
                        return
                    }
                    feedbackLabel.text = qsTr("\u2713 Removed"); feedbackTimer.restart()
                }
            }
        }
        Button {
            Layout.fillWidth: true
            text: qsTr("Set Default")
            enabled: selectedIndex >= 0 && appSettings.profilesList.get(
                         selectedIndex).text !== appSettings.defaultProfileName
            onClicked: {
                appSettings.setDefaultProfile(selectedIndex)
                feedbackLabel.text = qsTr("\u2713 Default set"); feedbackTimer.restart()
            }
        }
        Label {
            id: feedbackLabel
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            opacity: feedbackTimer.running ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }
        Timer {
            id: feedbackTimer
            interval: 2000
        }
        Button {
            Layout.fillWidth: true
            text: qsTr("Import")
            onClicked: {
                fileDialog.selectExisting = true
                fileDialog.callBack = function (url) {
                    loadFile(url)
                }
                fileDialog.open()
            }
            function loadFile(url) {
                try {
                    var profileObject = JSON.parse(fileIO.read(url))
                    var name = profileObject.name

                    if (!name)
                        throw "Profile doesn't have a name"

                    var version = profileObject.version
                            !== undefined ? profileObject.version : 1
                    if (version !== appSettings.profileVersion)
                        throw "This profile is not supported on this version of CRT."

                    delete profileObject.name

                    appSettings.appendCustomProfile(name,
                                                    JSON.stringify(
                                                        profileObject))
                } catch (err) {
                    nativeAlert.message(qsTr("Could not import the Profile"), String(err))
                }
            }
        }
        Button {
            Layout.fillWidth: true
            text: qsTr("Export")
            enabled: selectedIndex >= 0 && !appSettings.profilesList.get(
                         selectedIndex).builtin
            onClicked: {
                fileDialog.selectExisting = false
                fileDialog.callBack = function (url) {
                    storeFile(url)
                }
                fileDialog.open()
            }
            function storeFile(url) {
                try {
                    var urlString = url.toString()

                    var extension = urlString.substring(
                                urlString.length - 5, urlString.length)
                    var urlTail = (extension === ".json" ? "" : ".json")
                    url += urlTail

                    var profileObject = appSettings.profilesList.get(
                                selectedIndex)
                    var profileSettings = JSON.parse(
                                profileObject.obj_string)
                    profileSettings["name"] = profileObject.text
                    profileSettings["version"] = appSettings.profileVersion

                    var result = fileIO.write(url, JSON.stringify(
                                                      profileSettings,
                                                      undefined, 2))
                    if (!result)
                        throw "The file could not be written."
                } catch (err) {
                    console.log(err)
                    nativeAlert.message(qsTr("Could not save the Profile"),
                                        qsTr("There is an error while saving the Profile"))
                }
            }
        }
    }

    // DIALOGS //////////////////////////////////////////////////////////////
    Loader {
        property var callBack
        property bool selectExisting: false
        id: fileDialog

        sourceComponent: FileDialog {
            nameFilters: ["Json files (*.json)"]
            fileMode: fileDialog.selectExisting ? FileDialog.OpenFile : FileDialog.SaveFile
            onAccepted: callBack(selectedFile)
        }

        onSelectExistingChanged: reload()

        function open() {
            item.open()
        }

        function reload() {
            active = false
            active = true
        }
    }
}
