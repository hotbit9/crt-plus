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

        // FONT /////////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Font")
            showSeparator: false
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            Label {
                text: qsTr("Source")
            }
            RowLayout {
                Layout.fillWidth: true
                StyledRadioButton {
                    text: qsTr("Bundled")
                    onClicked: appSettings.fontSource = appSettings.bundled_fonts
                    Binding on checked { value: appSettings.fontSource === appSettings.bundled_fonts }
                }
                StyledRadioButton {
                    text: qsTr("System")
                    onClicked: appSettings.fontSource = appSettings.system_fonts
                    Binding on checked { value: appSettings.fontSource === appSettings.system_fonts }
                }
            }
            Label {
                text: qsTr("Rendering")
                enabled: appSettings.fontSource === appSettings.bundled_fonts
            }
            ComboBox {
                id: renderingBox
                Layout.fillWidth: true
                model: [qsTr("Default"), qsTr("Scanlines"), qsTr("Pixels"), qsTr("Sub-Pixels"), qsTr("Modern")]
                onCurrentIndexChanged: appSettings.rasterization = currentIndex
                Binding on currentIndex { value: appSettings.rasterization }
                enabled: appSettings.fontSource === appSettings.bundled_fonts
            }
            Label {
                text: qsTr("Name")
            }
            ComboBox {
                id: fontChanger
                Layout.fillWidth: true
                model: appSettings.filteredFontList
                textRole: "text"
                onActivated: {
                    var font = appSettings.filteredFontList.get(currentIndex)

                    if (!font.lowResolutionFont && appSettings.rasterization !== appSettings.modern_rasterization) {
                        appSettings.rasterization = appSettings.modern_rasterization
                    }
                    if (font.lowResolutionFont && appSettings.rasterization === appSettings.modern_rasterization) {
                        appSettings.rasterization = appSettings.no_rasterization
                    }

                    appSettings.fontName = font.name
                }
                function updateIndex() {
                    for (var i = 0; i < appSettings.filteredFontList.count; i++) {
                        var font = appSettings.filteredFontList.get(i)
                        if (font.name === appSettings.fontName) {
                            currentIndex = i
                            return
                        }
                    }
                    currentIndex = 0
                }
                Connections {
                    target: appSettings.fontManager

                    onTerminalFontChanged: {
                        fontChanger.updateIndex()
                    }

                    onFilteredFontListChanged: {
                        fontChanger.updateIndex()
                    }
                }
                Component.onCompleted: updateIndex()
            }
            Label {
                text: qsTr("Scaling")
            }
            RowLayout {
                Layout.fillWidth: true
                StyledSlider {
                    Layout.fillWidth: true
                    id: fontScalingChanger
                    onValueChanged: appSettings.fontScaling = value
                    Binding on value { value: appSettings.fontScaling }
                    stepSize: 0.05
                    from: appSettings.minimumFontScaling
                    to: appSettings.maximumFontScaling
                }
                SizedLabel {
                    text: Math.round(fontScalingChanger.value * 100) + "%"
                }
            }
            Label {
                text: qsTr("Font Width")
            }
            RowLayout {
                Layout.fillWidth: true
                StyledSlider {
                    Layout.fillWidth: true
                    id: widthChanger
                    onValueChanged: appSettings.fontWidth = value
                    Binding on value { value: appSettings.fontWidth }
                    stepSize: 0.05
                    from: 0.5
                    to: 1.5
                }
                SizedLabel {
                    text: Math.round(widthChanger.value * 100) + "%"
                }
            }
            Label {
                text: qsTr("Line Spacing")
            }
            RowLayout {
                Layout.fillWidth: true
                StyledSlider {
                    Layout.fillWidth: true
                    id: lineSpacingChanger
                    onValueChanged: appSettings.lineSpacing = value
                    Binding on value { value: appSettings.lineSpacing }
                    stepSize: 0.01
                    from: 0.0
                    to: 1.0
                }
                SizedLabel {
                    text: Math.round(lineSpacingChanger.value * 100) + "%"
                }
            }
        }

        // CURSOR ///////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Cursor")
        }
        ColumnLayout {
            Layout.fillWidth: true
            // Cursor shape radio buttons are disabled when a custom cursor
            // character is set, because the character always renders as a
            // filled block regardless of the shape setting.
            RowLayout {
                Layout.fillWidth: true
                enabled: appSettings.cursorCharacter === ""
                StyledRadioButton {
                    text: qsTr("Block")
                    onClicked: appSettings.cursorShape = 0
                    Binding on checked { value: appSettings.cursorShape === 0 }
                    enabled: parent.enabled
                }
                StyledRadioButton {
                    text: qsTr("Underline")
                    onClicked: appSettings.cursorShape = 1
                    Binding on checked { value: appSettings.cursorShape === 1 }
                    enabled: parent.enabled
                }
                StyledRadioButton {
                    text: qsTr("I-Beam")
                    onClicked: appSettings.cursorShape = 2
                    Binding on checked { value: appSettings.cursorShape === 2 }
                    enabled: parent.enabled
                }
            }
            StyledCheckBox {
                text: qsTr("Blinking Cursor")
                onCheckedChanged: appSettings.blinkingCursor = checked
                Binding on checked { value: appSettings.blinkingCursor }
            }
        }

        // SCROLLING ////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Scrolling")
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            Label {
                text: qsTr("Scroll Speed")
            }
            RowLayout {
                Layout.fillWidth: true
                StyledSlider {
                    Layout.fillWidth: true
                    id: scrollSpeedChanger
                    onValueChanged: appSettings.scrollSpeed = value
                    Binding on value { value: appSettings.scrollSpeed }
                    stepSize: 1
                    from: 1
                    to: 10
                }
                SizedLabel {
                    text: Math.round(scrollSpeedChanger.value) + (Math.round(scrollSpeedChanger.value) === 1 ? " line" : " lines")
                }
            }
            Label {
                text: qsTr("Minimum columns")
            }
            TextField {
                id: minimumColumns
                Layout.preferredWidth: 100
                text: appSettings.minimumColumns
                validator: IntValidator { bottom: 0; top: appSettings.maximumMinimumColumns }
                onEditingFinished: saveSetting()
                function saveSetting() {
                    if (acceptableInput)
                        appSettings.minimumColumns = parseInt(text)
                }
                Component.onCompleted: settings_window.closing.connect(saveSetting)
            }
            Item { width: 1; height: 1 }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("A pane too narrow for them shows part of the text: swipe sideways with two fingers, or hold Shift and turn the wheel, to see the rest. 0 uses only the columns that fit.")
            }
        }

        // TRANSLUCENCY /////////////////////////////////////////////////////////
        // The terminal while another app is the active one (TerminalWindow).
        SectionHeader {
            text: qsTr("Translucency")
        }
        ColumnLayout {
            Layout.fillWidth: true
            StyledCheckBox {
                text: qsTr("Translucent when inactive")
                onCheckedChanged: appSettings.translucentWhenInactive = checked
                Binding on checked { value: appSettings.translucentWhenInactive }
            }
            RowLayout {
                Layout.fillWidth: true
                enabled: appSettings.translucentWhenInactive
                Label {
                    text: qsTr("Terminal Opacity")
                }
                SimpleSlider {
                    Layout.fillWidth: true
                    onValueChanged: appSettings.inactiveTerminalOpacity = value
                    Binding on value { value: appSettings.inactiveTerminalOpacity }
                    stepSize: 0.05
                    minimumValue: appSettings.minimumInactiveTerminalOpacity
                    maximumValue: 1
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("While another app is active, the desktop shows through the terminal, blurred. The title bar, tab bar and pane headers stay opaque.")
            }
        }

        // SPLIT PANES //////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Split Panes")
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            Label {
                text: qsTr("Dim Unfocused Panes")
            }
            SimpleSlider {
                Layout.fillWidth: true
                minimumValue: 0
                maximumValue: 0.8
                stepSize: 0.05
                onValueChanged: appSettings.unfocusedPaneDim = value
                Binding on value { value: appSettings.unfocusedPaneDim }
            }
            Item { width: 1; height: 1 }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("For new tabs, and for panes still on this default. A tab's own: Pane > Dim Unfocused Panes…")
            }
            Item { width: 1; height: 1 }
            StyledCheckBox {
                text: qsTr("Show Pane Headers")
                onCheckedChanged: appSettings.paneHeadersShown = checked
                Binding on checked { value: appSettings.paneHeadersShown }
            }
            Item { width: 1; height: 1 }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("For new tabs. A hidden header shows while the pointer is over its pane. A pane's own: Pane > Show Pane Header (⌥⌘T).")
            }
        }

        // SHELL ////////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Shell")
        }
        ColumnLayout {
            Layout.fillWidth: true
            StyledCheckBox {
                id: useCustomCommand
                text: qsTr("Use custom command instead of shell at startup")
                checked: appSettings.useCustomCommand
                onCheckedChanged: appSettings.useCustomCommand = checked
            }
            TextField {
                id: customCommand
                Layout.fillWidth: true
                text: appSettings.customCommand
                enabled: useCustomCommand.checked
                onEditingFinished: appSettings.customCommand = text

                function saveSetting() {
                    appSettings.customCommand = text
                }
                Component.onCompleted: settings_window.closing.connect(
                                           saveSetting)
            }
            StyledCheckBox {
                text: qsTr("Restore windows and tabs on launch")
                checked: appSettings.autoRestoreSessions
                onCheckedChanged: appSettings.autoRestoreSessions = checked
            }
            StyledCheckBox {
                text: qsTr("Ask before closing a tab or window with a note")
                checked: appSettings.confirmNoteDeletion
                onCheckedChanged: appSettings.confirmNoteDeletion = checked
            }
        }

        // EDITORS //////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Editors")
        }
        ColumnLayout {
            Layout.fillWidth: true
            Label {
                text: qsTr("Open file paths with (local editor)")
            }
            TextField {
                id: editorCommand
                Layout.fillWidth: true
                text: appSettings.editorCommand
                placeholderText: qsTr("Auto-detect (code, subl, vim...)")
                onEditingFinished: appSettings.editorCommand = text
                function saveSetting() { appSettings.editorCommand = text }
                Component.onCompleted: settings_window.closing.connect(saveSetting)
            }
            Label { text: qsTr("Open remote file paths with (over SSH)") }
            TextField {
                id: remoteEditorCommand
                Layout.fillWidth: true
                text: appSettings.remoteEditorCommand
                placeholderText: qsTr("Default: vim")
                onEditingFinished: appSettings.remoteEditorCommand = text
                function saveSetting() { appSettings.remoteEditorCommand = text }
                Component.onCompleted: settings_window.closing.connect(saveSetting)
            }
            Label { text: qsTr("Shell prompt characters (for split pane detection)") }
            TextField {
                id: promptCharacters
                Layout.fillWidth: true
                text: appSettings.promptCharacters
                placeholderText: qsTr("Default: $, #, %, >")
                onEditingFinished: appSettings.promptCharacters = text
                function saveSetting() { appSettings.promptCharacters = text }
                Component.onCompleted: settings_window.closing.connect(saveSetting)
            }
        }

        Item { height: 20 }
    }
}
