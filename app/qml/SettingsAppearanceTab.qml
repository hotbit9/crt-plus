import QtQuick 2.2
import QtQuick.Controls 2.1
import QtQuick.Layouts 1.1

import "Components"

Flickable {
    contentHeight: column.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ColumnLayout {
        id: column
        width: parent.width

        // SCREEN ///////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Screen")
            showSeparator: false
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            Label {
                text: qsTr("Brightness")
            }
            SimpleSlider {
                onValueChanged: appSettings.brightness = value
                Binding on value { value: appSettings.brightness }
            }
            Label {
                text: qsTr("Contrast")
            }
            SimpleSlider {
                onValueChanged: appSettings.contrast = value
                Binding on value { value: appSettings.contrast }
            }
            Label {
                text: qsTr("Margin")
            }
            SimpleSlider {
                onValueChanged: appSettings._margin = value
                Binding on value { value: appSettings._margin }
            }
            Label {
                text: qsTr("Radius")
            }
            SimpleSlider {
                onValueChanged: appSettings._screenRadius = value
                Binding on value { value: appSettings._screenRadius }
            }
        }

        // COLORS ///////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Colors")
        }
        ColumnLayout {
            Layout.fillWidth: true
            CheckableSlider {
                name: qsTr("Chroma Color")
                onNewValue: function(newValue) { appSettings.chromaColor = newValue }
                value: appSettings.chromaColor
            }
            CheckableSlider {
                name: qsTr("Saturation Color")
                onNewValue: function(newValue) { appSettings.saturationColor = newValue }
                value: appSettings.saturationColor
                enabled: appSettings.chromaColor !== 0
            }
        }
        RowLayout {
            Layout.fillWidth: true
            ColorButton {
                name: qsTr("Font")
                height: 50
                Layout.fillWidth: true
                onColorSelected: appSettings._fontColor = color
                color: appSettings._fontColor
            }
            ColorButton {
                name: qsTr("Background")
                height: 50
                Layout.fillWidth: true
                onColorSelected: appSettings._backgroundColor = color
                color: appSettings._backgroundColor
            }
            ColorButton {
                name: qsTr("Frame")
                height: 50
                Layout.fillWidth: true
                onColorSelected: appSettings._frameColor = color
                color: appSettings._frameColor
            }
        }
        // The pane header's title: the Font color until one is picked here.
        RowLayout {
            Layout.fillWidth: true
            ColorButton {
                readonly property bool followsFont: appSettings.paneHeaderTitleColor === ""
                name: qsTr("Pane header title")
                height: 50
                Layout.fillWidth: true
                onColorSelected: function(picked) { appSettings.paneHeaderTitleColor = picked.toString() }
                color: followsFont ? appSettings._fontColor : appSettings.paneHeaderTitleColor
                valueText: followsFont ? qsTr("Same as Font") : ""
            }
            Button {
                text: qsTr("Same as Font")
                enabled: appSettings.paneHeaderTitleColor !== ""
                onClicked: appSettings.paneHeaderTitleColor = ""
            }
        }
        // The space before the pane header's title while the frame is on: Auto
        // (-1, the slider at 0) until the slider is moved.
        RowLayout {
            Layout.fillWidth: true
            enabled: appSettings._frameSize > 0
            opacity: enabled ? 1.0 : 0.5
            Label {
                text: qsTr("Pane header title space")
            }
            StyledSlider {
                id: titleSpaceSlider
                readonly property int shown: Math.max(from, Math.min(to, appSettings.paneHeaderTitleSpace))
                Layout.fillWidth: true
                from: 0
                to: 80
                stepSize: 1
                snapMode: Slider.SnapAlways
                // Only a value that differs from what the profile shows is the
                // person's: the profile's own value, or Auto showing as 0, coming
                // in through the Binding is never written back.
                onValueChanged: {
                    var picked = Math.round(value)
                    if (picked !== shown)
                        appSettings.paneHeaderTitleSpace = picked
                }
                Binding on value { value: titleSpaceSlider.shown }
            }
            SizedLabel {
                text: appSettings.paneHeaderTitleSpace >= 0
                      ? qsTr("%1 px").arg(appSettings.paneHeaderTitleSpace) : qsTr("Auto")
            }
            Button {
                text: qsTr("Auto")
                enabled: appSettings.paneHeaderTitleSpace >= 0
                onClicked: appSettings.paneHeaderTitleSpace = -1
            }
        }

        // FRAME ////////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Frame")
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            Label {
                text: qsTr("Size")
            }
            SimpleSlider {
                onValueChanged: appSettings._frameSize = value
                Binding on value { value: appSettings._frameSize }
            }
            Label {
                text: qsTr("Top/bottom")
            }
            SimpleSlider {
                minimumValue: 0.05
                stepSize: 0.01
                enabled: appSettings._frameSize > 0
                onValueChanged: appSettings._frameTopBottom = value
                Binding on value { value: appSettings._frameTopBottom }
            }
            StyledCheckBox {
                text: qsTr("Solid color")
                Layout.columnSpan: 2
                onCheckedChanged: {
                    appSettings.solidFrameColor = checked
                    if (!checked)
                        appSettings.flatFrame = false
                }
                Binding on checked { value: appSettings.solidFrameColor }
            }
            StyledCheckBox {
                text: qsTr("Flat")
                Layout.columnSpan: 2
                Layout.leftMargin: 24
                onCheckedChanged: appSettings.flatFrame = checked
                Binding on checked { value: appSettings.flatFrame }
                enabled: appSettings.solidFrameColor
            }
        }

        Item { height: 20 }
    }
}
