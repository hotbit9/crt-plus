import QtQuick 2.2
import QtQuick.Controls 2.0
import QtQuick.Layouts 1.1

import "Components"
import "ProfileTools.js" as ProfileTools

Flickable {
    contentHeight: column.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // The chosen printing sound, tried with Play: a line, a paragraph, the
    // printing sped up, and its end. Also with the sounds muted, as Play asks
    // for it, but not into an open microphone (RepliesView's _sendSounds).
    Timer {
        id: soundTrial
        property int step: 0
        readonly property string owner: "settings"
        readonly property bool allowed: appSettings.printingSound && appRoot.handsFreeView === null
        interval: 100
        repeat: true
        onAllowedChanged: if (!allowed) end()
        onTriggered: {
            step++
            if (step > 45) { end(); return }
            printingSound.print(owner, appSettings.printingSoundVolume, step > 30, appSettings.printingSoundName)
            if (step === 16) printingSound.paragraph(owner)
        }
        function begin() { end(); step = 0; start() }
        function end() { stop(); printingSound.stop(owner) }
    }
    onVisibleChanged: if (!visible) soundTrial.end()
    Component.onDestruction: soundTrial.end()

    ColumnLayout {
        id: column
        width: parent.width
        spacing: 2

        // EFFECTS //////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Effects")
            showSeparator: false
        }
        ColumnLayout {
            Layout.fillWidth: true

            CheckableSlider {
                name: qsTr("Bloom")
                onNewValue: function(newValue) { appSettings.bloom = newValue }
                value: appSettings.bloom
            }
            CheckableSlider {
                name: qsTr("BurnIn")
                onNewValue: function(newValue) { appSettings.burnIn = newValue }
                value: appSettings.burnIn
            }
            CheckableSlider {
                name: qsTr("Static Noise")
                onNewValue: function(newValue) { appSettings.staticNoise = newValue }
                value: appSettings.staticNoise
            }
            CheckableSlider {
                name: qsTr("Jitter")
                onNewValue: function(newValue) { appSettings.jitter = newValue }
                value: appSettings.jitter
            }
            CheckableSlider {
                name: qsTr("Glow Line")
                onNewValue: function(newValue) { appSettings.glowingLine = newValue }
                value: appSettings.glowingLine
            }
            CheckableSlider {
                name: qsTr("Screen Curvature")
                onNewValue: function(newValue) { appSettings.screenCurvature = newValue }
                value: appSettings.screenCurvature
            }
            CheckableSlider {
                name: qsTr("Ambient Light")
                onNewValue: function(newValue) { appSettings.ambientLight = newValue }
                value: appSettings.ambientLight
            }
            CheckableSlider {
                name: qsTr("Flickering")
                onNewValue: function(newValue) { appSettings.flickering = newValue }
                value: appSettings.flickering
            }
            CheckableSlider {
                name: qsTr("Horizontal Sync")
                onNewValue: function(newValue) { appSettings.horizontalSync = newValue }
                value: appSettings.horizontalSync
            }
            CheckableSlider {
                name: qsTr("RGB Shift")
                onNewValue: function(newValue) { appSettings.rgbShift = newValue }
                value: appSettings.rgbShift
            }
            CheckableSlider {
                name: qsTr("Frame Shininess")
                onNewValue: function(newValue) { appSettings._frameShininess = newValue }
                value: appSettings._frameShininess
            }
            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: qsTr("Impedance")
                    Layout.preferredWidth: 160
                }
                Label {
                    text: qsTr("75\u03A9")
                }
                StyledSwitch {
                    onCheckedChanged: appSettings.highImpedance = checked
                    Binding on checked { value: appSettings.highImpedance }
                }
                Label {
                    text: qsTr("Hi-Z")
                }
                Item { Layout.fillWidth: true }
            }
        }

        // CHAT VIEW PRINTING ///////////////////////////////////////////////////
        // The profile's: how Chat View prints a new reply (RepliesView's
        // printing), and the sound of it from the focused pane.
        SectionHeader {
            text: qsTr("Chat View Printing")
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 3

            StyledCheckBox {
                objectName: "slowPrinting"
                Layout.columnSpan: 3
                text: qsTr("Print replies slowly")
                onClicked: appSettings.slowPrinting = checked
                Binding on checked { value: appSettings.slowPrinting }
            }
            Label {
                text: qsTr("Start Speed")
                enabled: appSettings.slowPrinting
            }
            StyledSlider {
                id: printSpeedSlider
                objectName: "slowPrintingSpeed"
                Layout.fillWidth: true
                enabled: appSettings.slowPrinting
                // As an AI tool may set it: a speed past the slider's ends
                // would be cut to them and written back.
                from: ProfileTools.KEYS.slowPrintingSpeed.min
                to: ProfileTools.KEYS.slowPrintingSpeed.max
                stepSize: 5
                onValueChanged: appSettings.slowPrintingSpeed = Math.round(value)
                Binding on value { value: appSettings.slowPrintingSpeed }
            }
            SizedLabel {
                text: qsTr("%1 characters/s").arg(Math.round(printSpeedSlider.value))
                enabled: appSettings.slowPrinting
            }
            Label {
                text: qsTr("Longest Wait")
                enabled: appSettings.slowPrinting
            }
            StyledSlider {
                id: printLongestSlider
                objectName: "slowPrintingLongest"
                Layout.fillWidth: true
                enabled: appSettings.slowPrinting
                from: 1
                to: 30
                stepSize: 0.5
                onValueChanged: appSettings.slowPrintingLongest = value
                Binding on value { value: appSettings.slowPrintingLongest }
            }
            SizedLabel {
                text: qsTr("%1 s").arg(printLongestSlider.value.toFixed(1))
                enabled: appSettings.slowPrinting
            }
            StyledCheckBox {
                objectName: "printingSound"
                Layout.columnSpan: 3
                text: qsTr("Printing sound")
                onClicked: appSettings.printingSound = checked
                Binding on checked { value: appSettings.printingSound }
            }
            Label {
                text: qsTr("Volume")
                enabled: appSettings.printingSound
            }
            StyledSlider {
                id: printVolumeSlider
                objectName: "printingSoundVolume"
                Layout.fillWidth: true
                enabled: appSettings.printingSound
                stepSize: 0.05
                onValueChanged: appSettings.printingSoundVolume = value
                Binding on value { value: appSettings.printingSoundVolume }
            }
            SizedLabel {
                text: Math.round(printVolumeSlider.value * 100) + "%"
                enabled: appSettings.printingSound
            }
            Label {
                text: qsTr("As It Prints")
                enabled: appSettings.printingSound
            }
            ComboBox {
                objectName: "printingSoundName"
                Layout.fillWidth: true
                enabled: appSettings.printingSound
                Accessible.name: qsTr("Sound as it prints")
                // In the order of ProfileTools.PRINTING_SOUNDS.
                model: [qsTr("Ship's Computer"), qsTr("Teletype"), qsTr("Dot Matrix Printer"), qsTr("Soft Keys"),
                        qsTr("Movie Computer"), qsTr("Modem")]
                onActivated: {
                    appSettings.printingSoundName = ProfileTools.PRINTING_SOUNDS[currentIndex]
                    soundTrial.end()
                }
                Binding on currentIndex { value: Math.max(0, ProfileTools.PRINTING_SOUNDS.indexOf(appSettings.printingSoundName)) }
            }
            Button {
                objectName: "playPrintingSound"
                text: soundTrial.running ? qsTr("Stop") : qsTr("Play")
                enabled: soundTrial.allowed
                Accessible.name: soundTrial.running ? qsTr("Stop the sound") : qsTr("Play the sound as it prints")
                onClicked: soundTrial.running ? soundTrial.end() : soundTrial.begin()
            }
            Label {
                text: qsTr("Prompt Sent")
                enabled: appSettings.printingSound
            }
            ComboBox {
                objectName: "promptSound"
                Layout.fillWidth: true
                enabled: appSettings.printingSound
                Accessible.name: qsTr("Sound of a prompt sent")
                // In the order of ProfileTools.PROMPT_SOUNDS.
                model: [qsTr("Short Buzz"), qsTr("Type Bar"), qsTr("Chirp"), qsTr("Bell"), qsTr("Data Burst"), qsTr("None")]
                onActivated: appSettings.promptSound = ProfileTools.PROMPT_SOUNDS[currentIndex]
                Binding on currentIndex { value: Math.max(0, ProfileTools.PROMPT_SOUNDS.indexOf(appSettings.promptSound)) }
            }
            Button {
                objectName: "playPromptSound"
                text: qsTr("Play")
                enabled: soundTrial.allowed && appSettings.promptSound !== "none"
                Accessible.name: qsTr("Play the sound of a prompt sent")
                onClicked: {
                    soundTrial.end()
                    printingSound.sent(soundTrial.owner, appSettings.printingSoundVolume, appSettings.promptSound)
                }
            }
            Label {
                Layout.columnSpan: 3
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("What the tool newly shows in Chat View, its replies, Now, questions and commands' output, prints at the start speed for its first lines, then faster, all of it within the longest wait. A click or a key shows the rest at once. One sound plays as it prints, another for each prompt sent from Chat View's box. Settings > Chat has whether panes not in focus are heard too, and mutes the prompts' or all of it.")
            }
            Label {
                Layout.alignment: Qt.AlignTop
                text: qsTr("Thinking")
            }
            ScrollView {
                Layout.columnSpan: 2
                Layout.fillWidth: true
                Layout.preferredHeight: 92
                TextArea {
                    objectName: "thinkingMessages"
                    placeholderText: qsTr("Thinking…")
                    textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.NoWrap
                    Accessible.name: qsTr("Thinking messages, one a line")
                    onTextChanged: if (activeFocus) appSettings.thinkingMessages = text
                    Binding on text { value: appSettings.thinkingMessages }
                }
            }
            Label {
                text: qsTr("Compacting")
            }
            TextField {
                objectName: "compactingMessage"
                Layout.columnSpan: 2
                Layout.fillWidth: true
                placeholderText: qsTr("Compacting…")
                Accessible.name: qsTr("Compacting message")
                onTextEdited: appSettings.compactingMessage = text
                Binding on text { value: appSettings.compactingMessage }
            }
            Label {
                Layout.columnSpan: 3
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("What Now says while the tool thinks and while it compacts. Write one thinking message on each line: one is picked for each prompt.")
            }
        }

        // PERFORMANCE //////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Performance")
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 4

            Label {
                text: qsTr("Effects FPS")
            }
            StyledSlider {
                Layout.fillWidth: true
                Layout.columnSpan: 2
                id: effectsFpsSlider
                onValueChanged: appSettings.effectsFrameSkip = Math.round(value)
                stepSize: 1
                from: 5
                to: 1
                Binding on value { value: appSettings.effectsFrameSkip }
            }
            SizedLabel {
                text: Math.round(100 / Math.max(1, Math.round(effectsFpsSlider.value))) + "%"
            }
            Label {
                text: qsTr("Texture Quality")
            }
            StyledSlider {
                id: txtslider
                Layout.fillWidth: true
                Layout.columnSpan: 2
                onValueChanged: appSettings.windowScaling = value
                stepSize: 0.05
                from: 0.25
                Binding on value { value: appSettings.windowScaling }
            }
            SizedLabel {
                text: Math.round(txtslider.value * 100) + "%"
            }

            Label {
                text: qsTr("Bloom Quality")
            }
            StyledSlider {
                Layout.fillWidth: true
                Layout.columnSpan: 2
                id: bloomSlider
                onValueChanged: appSettings.bloomQuality = value
                stepSize: 0.05
                from: 0.25
                Binding on value { value: appSettings.bloomQuality }
            }
            SizedLabel {
                text: Math.round(bloomSlider.value * 100) + "%"
            }

            Label {
                text: qsTr("BurnIn Quality")
            }
            StyledSlider {
                Layout.fillWidth: true
                id: burnInSlider
                Layout.columnSpan: 2
                onValueChanged: appSettings.burnInQuality = value
                stepSize: 0.05
                from: 0.25
                Binding on value { value: appSettings.burnInQuality }
            }
            SizedLabel {
                text: Math.round(burnInSlider.value * 100) + "%"
            }
        }

        Item { height: 20 }
    }
}
