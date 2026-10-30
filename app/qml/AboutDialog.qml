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
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.1
import QtQuick.Window 2.0

ApplicationWindow {
    id: dialogwindow
    title: qsTr("About")
    width: 600
    height: 400
    onVisibleChanged: if (!visible) appRoot.aboutOwnerWindow = null

    // When about becomes active, raise the owner terminal behind us so it
    // stays undimmed (its dim overlay checks aboutOwnerWindow), then re-raise
    // about to keep it on top.
    onActiveChanged: {
        if (active && appRoot.aboutOwnerWindow) {
            appRoot.aboutOwnerWindow.raise()
            dialogwindow.raise()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 15
        spacing: 15
        Text {
            Layout.alignment: Qt.AlignHCenter
            text: "CRT Plus"
            color: palette.text
            font {
                bold: true
                pointSize: 18
            }
        }
        Loader {
            id: mainContent
            Layout.fillHeight: true
            Layout.fillWidth: true

            states: [
                State {
                    name: "Default"
                    PropertyChanges {
                        target: mainContent
                        sourceComponent: defaultComponent
                    }
                },
                State {
                    name: "License"
                    PropertyChanges {
                        target: mainContent
                        sourceComponent: licenseComponent
                    }
                }
            ]
            Component.onCompleted: mainContent.state = "Default"
        }
        Item {
            Layout.fillWidth: true
            height: childrenRect.height
            Button {
                anchors.left: parent.left
                text: qsTr("License")
                onClicked: {
                    mainContent.state == "Default" ? mainContent.state
                                                     = "License" : mainContent.state = "Default"
                }
            }
            Button {
                anchors.right: parent.right
                text: qsTr("Close")
                onClicked: dialogwindow.close()
            }
        }
    }
    // MAIN COMPONENTS ////////////////////////////////////////////////////////
    Component {
        id: defaultComponent
        ColumnLayout {
            anchors.fill: parent
            spacing: 10
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.alignment: Qt.AlignHCenter
                Canvas {
                    id: iconCanvas
                    width: Math.min(parent.width, parent.height)
                    height: width
                    anchors.centerIn: parent
                    property real cornerRadius: width * 0.22
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.save()
                        var r = cornerRadius, w = width, h = height
                        ctx.beginPath()
                        ctx.moveTo(r, 0)
                        ctx.lineTo(w - r, 0)
                        ctx.arcTo(w, 0, w, r, r)
                        ctx.lineTo(w, h - r)
                        ctx.arcTo(w, h, w - r, h, r)
                        ctx.lineTo(r, h)
                        ctx.arcTo(0, h, 0, h - r, r)
                        ctx.lineTo(0, r)
                        ctx.arcTo(0, 0, r, 0, r)
                        ctx.closePath()
                        ctx.clip()
                        ctx.drawImage("images/crt256.png", 0, 0, w, h)
                        ctx.restore()
                    }
                    Component.onCompleted: loadImage("images/crt256.png")
                    onImageLoaded: requestPaint()
                }
            }
            Text {
                Layout.alignment: Qt.AlignCenter
                horizontalAlignment: Text.AlignHCenter
                color: palette.text
                linkColor: palette.link
                textFormat: Text.RichText
                onLinkActivated: function(link) { Qt.openUrlExternally(link) }
                text: appSettings.version + " (" + appBuild + ")" + "<br><br>"
                          + "<table cellspacing=\"0\" cellpadding=\"1\">"
                          + "<tr><td align=\"right\">" + qsTr("By:") + "&nbsp;</td><td>fromhelloworld ( Alex Fabri )</td></tr>"
                          + "<tr><td align=\"right\">" + qsTr("Website:") + "&nbsp;</td><td><a href=\"https://crtplus.fromhelloworld.com\">crtplus.fromhelloworld.com</a></td></tr>"
                          + (companionAppName !== "" ? "<tr><td align=\"right\">" + qsTr("App Store:") + "&nbsp;</td><td><a href=\"" + companionAppUrl + "\">" + companionAppName + "</a></td></tr>" : "")
                          + "</table><br><br><br>"
                          + qsTr("Based on cool-retro-term by ") + "Filippo Scognamiglio"
            }
        }
    }
    Component {
        id: licenseComponent
        ScrollView {
            anchors.fill: parent
            clip: true
            TextArea {
                readOnly: true
                wrapMode: TextEdit.Wrap
                color: palette.text
                text: "Copyright (c) 2025-2026 Alex Fabri\n"
                      + "Copyright (c) 2013-2021 Filippo Scognamiglio\n\n"
                      + "Based on cool-retro-term (https://github.com/Swordfish90/cool-retro-term)\n\n" +
                      "cool-retro-term is free software: you can redistribute it and/or modify "
                      + "it under the terms of the GNU General Public License as published by "
                      + "the Free Software Foundation, either version 3 of the License, or "
                      + "(at your option) any later version.\n\n" +
                      "This program is distributed in the hope that it will be useful, "
                      + "but WITHOUT ANY WARRANTY; without even the implied warranty of "
                      + "MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the "
                      + "GNU General Public License for more details.\n\n" +
                      "You should have received a copy of the GNU General Public License "
                      + "along with this program.  If not, see <http://www.gnu.org/licenses/>."
            }
        }
    }
}
