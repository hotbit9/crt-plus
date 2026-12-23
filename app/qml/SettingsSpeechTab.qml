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

// Settings > Speech: how an AI tool's replies are read aloud, and the
// language a prompt is dictated in. Kept in appSettings.speech*, which hands
// them to the `speech` service (SpeechService).
Flickable {
    id: speechTab

    contentHeight: column.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // The rows of the two lists, read from the system the first time the tab
    // is on screen rather than as the Settings window is built at app start:
    // the dictation languages take about 0.3 s to read. Access and the
    // language's support are read again each time, as the person may have
    // changed them in System Settings meanwhile.
    property var voiceRows: []
    property bool hasPersonalVoice: false
    // "Use Personal Voice…" was clicked: once the person allows it, their
    // voice is the one chosen.
    property bool wantsPersonalVoice: false
    property var localeRows: []
    property string dictationSupport: ""
    readonly property bool onScreen: visible && settings_window.visible
    onOnScreenChanged: if (onScreen) refresh()

    function refresh() {
        if (voiceRows.length === 0) buildVoiceRows()
        if (localeRows.length === 0) buildLocaleRows()
        speech.refreshAccess()
        dictationSupport = speech.recognitionSupport(appSettings.speechDictationLocale)
    }

    // The system's default voice and Read & Speak's System voice first, then
    // the person's Personal Voices, then each language's voices under its
    // name, which cannot be chosen.
    function buildVoiceRows() {
        var fallback = speech.defaultVoice()
        var rows = [{ text: fallback.name ? qsTr("Default Voice (%1)").arg(fallback.name) : qsTr("Default Voice"),
                      value: "", header: false },
                    { text: qsTr("System Voice (as in Read & Speak)"), value: "system", header: false }]
        var voices = speech.voices
        var personal = voices.filter(function(v) { return v.personal })
        if (personal.length > 0)
            rows.push({ text: qsTr("Personal Voice"), value: "", header: true })
        for (var p = 0; p < personal.length; p++)
            rows.push({ text: "    " + personal[p].name, value: personal[p].id, header: false })
        var language = null
        for (var i = 0; i < voices.length; i++) {
            var v = voices[i]
            if (v.personal) continue
            if (v.languageName !== language) {
                language = v.languageName
                rows.push({ text: language, value: "", header: true })
            }
            var name = v.name
            if (v.quality === "premium") name = qsTr("%1 (Premium)").arg(name)
            else if (v.quality === "enhanced") name = qsTr("%1 (Enhanced)").arg(name)
            if (v.novelty) name = qsTr("%1 (Novelty)").arg(name)
            rows.push({ text: "    " + name, value: v.id, header: false })
        }
        voiceRows = rows
        hasPersonalVoice = personal.length > 0
        if (wantsPersonalVoice && hasPersonalVoice) {
            wantsPersonalVoice = false
            appSettings.speechVoice = personal[0].id
        }
    }

    function personalVoiceText(access, has) {
        if (access === "authorized")
            return has ? qsTr("Your Personal Voice is in the list, under Personal Voice.")
                       : qsTr("No Personal Voice of yours was found. Make one in System Settings > Accessibility > Personal Voice. If you just made one, quit and reopen CRT Plus to see it.")
        if (access === "denied")
            return qsTr("CRT Plus isn't allowed to use your Personal Voice. Allow it in System Settings > Accessibility > Personal Voice.")
        if (access === "unsupported")
            return qsTr("Personal Voice can't be used on this Mac.")
        return qsTr("Your Personal Voice, made in System Settings, can read replies once you allow CRT Plus to use it.")
    }

    function buildLocaleRows() {
        var system = speech.systemDictationLocale()
        var locales = speech.dictationLocales()
        var systemName = ""
        for (var i = 0; i < locales.length; i++)
            if (locales[i].id === system) systemName = locales[i].name
        var rows = [{ text: systemName ? qsTr("System (%1)").arg(systemName) : qsTr("System"), value: "" }]
        for (var j = 0; j < locales.length; j++)
            rows.push({ text: locales[j].name, value: locales[j].id })
        localeRows = rows
    }

    function rowOf(rows, value) {
        for (var i = 0; i < rows.length; i++)
            if (!rows[i].header && rows[i].value === value) return i
        return 0
    }

    function accessText(access) {
        if (access === "granted") return qsTr("Allowed")
        if (access === "denied") return qsTr("Not allowed")
        if (access === "restricted") return qsTr("Restricted on this Mac")
        return qsTr("Asked the first time you dictate")
    }

    Connections {
        target: speech
        function onVoicesChanged() { if (speechTab.voiceRows.length > 0) speechTab.buildVoiceRows() }
        // Refused, the wish is dropped; allowed, the list read again on
        // voicesChanged chooses the voice.
        function onAccessChanged() {
            if (speechTab.wantsPersonalVoice && speech.personalVoiceAccess !== "undetermined"
                    && speech.personalVoiceAccess !== "authorized")
                speechTab.wantsPersonalVoice = false
        }
    }

    ColumnLayout {
        id: column
        width: parent.width

        // READ ALOUD ///////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Read Aloud")
            showSeparator: false
        }
        ColumnLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("How an AI tool's replies are read aloud.")
            }
            Label {
                text: qsTr("Voice")
            }
            RowLayout {
                Layout.fillWidth: true
                ComboBox {
                    id: voiceCombo
                    objectName: "speechVoice"
                    Layout.fillWidth: true
                    model: speechTab.voiceRows
                    textRole: "text"
                    displayText: currentIndex >= 0 && currentIndex < speechTab.voiceRows.length
                                 ? speechTab.voiceRows[currentIndex].text.trim() : ""
                    delegate: ItemDelegate {
                        width: voiceCombo.popup.width
                        text: modelData.text
                        enabled: !modelData.header
                        font.bold: modelData.header
                        highlighted: voiceCombo.highlightedIndex === index
                    }
                    // A language's name is no voice: the keyboard can land on
                    // one, which leaves the voice as it was.
                    onActivated: function(index) {
                        var row = speechTab.voiceRows[index]
                        if (!row || row.header) {
                            currentIndex = speechTab.rowOf(speechTab.voiceRows, appSettings.speechVoice)
                            return
                        }
                        appSettings.speechVoice = row.value
                    }
                    Binding on currentIndex { value: speechTab.rowOf(speechTab.voiceRows, appSettings.speechVoice) }
                }
                Button {
                    objectName: "speechPreview"
                    readonly property bool previewing: speech.speakingId === "preview"
                    text: previewing ? qsTr("Stop") : qsTr("Preview")
                    onClicked: previewing ? speech.stop("preview") : speech.preview(appSettings.speechVoice)
                }
            }
            Label {
                objectName: "speechSystemVoiceNote"
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                visible: appSettings.speechVoice === "system"
                text: qsTr("Replies are read in the voice set in System Settings > Accessibility > Read & Speak > System voice, a Siri voice included. Speed, pitch and volume below apply to it too.")
            }
            // Personal Voice is asked for here, when the person wants it, and
            // never as the app starts.
            RowLayout {
                Layout.fillWidth: true
                Label {
                    objectName: "speechPersonalVoiceStatus"
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    opacity: 0.7
                    text: speechTab.personalVoiceText(speech.personalVoiceAccess, speechTab.hasPersonalVoice)
                }
                Button {
                    objectName: "speechPersonalVoiceAsk"
                    text: qsTr("Use Personal Voice…")
                    visible: speech.personalVoiceAccess === "undetermined"
                    onClicked: {
                        speechTab.wantsPersonalVoice = true
                        speech.requestPersonalVoiceAccess()
                    }
                }
                Button {
                    objectName: "speechPersonalVoiceSettings"
                    text: qsTr("Open Personal Voice Settings")
                    visible: speech.personalVoiceAccess === "denied"
                             || (speech.personalVoiceAccess === "authorized" && !speechTab.hasPersonalVoice)
                    onClicked: speech.openPrivacySettings("personalVoice")
                }
            }
            StyledCheckBox {
                objectName: "speechMatchLanguage"
                text: qsTr("Read replies in other languages with a voice of their language")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.speechMatchLanguage = checked
                Binding on checked { value: appSettings.speechMatchLanguage }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("A reply clearly written in another language than the voice's is read by the Mac's default voice for that language. More voices, and better ones, can be downloaded in System Settings > Accessibility > Read & Speak > System voice.")
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 4
                columnSpacing: 10

                Label { text: qsTr("Speed") }
                Label { text: qsTr("Slower"); opacity: 0.7 }
                StyledSlider {
                    objectName: "speechRate"
                    Layout.fillWidth: true
                    from: 0
                    to: 1
                    stepSize: 0.05
                    onValueChanged: appSettings.speechRate = value
                    Binding on value { value: appSettings.speechRate }
                }
                Label { text: qsTr("Faster"); opacity: 0.7 }

                Label { text: qsTr("Pitch") }
                Label { text: qsTr("Lower"); opacity: 0.7 }
                StyledSlider {
                    objectName: "speechPitch"
                    Layout.fillWidth: true
                    from: 0.5
                    to: 2
                    stepSize: 0.05
                    onValueChanged: appSettings.speechPitch = value
                    Binding on value { value: appSettings.speechPitch }
                }
                Label { text: qsTr("Higher"); opacity: 0.7 }

                Label { text: qsTr("Volume") }
                Label { text: qsTr("Quieter"); opacity: 0.7 }
                StyledSlider {
                    objectName: "speechVolume"
                    Layout.fillWidth: true
                    from: 0
                    to: 1
                    stepSize: 0.05
                    onValueChanged: appSettings.speechVolume = value
                    Binding on value { value: appSettings.speechVolume }
                }
                Label { text: qsTr("Louder"); opacity: 0.7 }

                Label { text: qsTr("Pause between replies") }
                Label { text: qsTr("None"); opacity: 0.7 }
                StyledSlider {
                    id: pauseSlider
                    objectName: "speechPause"
                    Layout.fillWidth: true
                    from: 0
                    to: 5
                    stepSize: 0.5
                    onValueChanged: appSettings.speechPauseSeconds = value
                    Binding on value { value: appSettings.speechPauseSeconds }
                }
                Label { text: qsTr("%1 s").arg(pauseSlider.value.toFixed(1)) }
            }
            Button {
                objectName: "speechReset"
                text: qsTr("Reset Speed, Pitch, Volume and Pause")
                onClicked: appSettings.resetSpeechVoice()
            }

            StyledCheckBox {
                objectName: "speechSkipCodeBlocks"
                text: qsTr("Skip code blocks")
                Layout.fillWidth: true
                Layout.topMargin: 8
                onCheckedChanged: appSettings.speechSkipCodeBlocks = checked
                Binding on checked { value: appSettings.speechSkipCodeBlocks }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("When ON, a block of code is read as “Code block” and its number of lines. Code within a sentence is always read.")
            }
            StyledCheckBox {
                objectName: "speechShortenLinks"
                text: qsTr("Shorten links and file paths")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.speechShortenLinks = checked
                Binding on checked { value: appSettings.speechShortenLinks }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("When ON, a web address is read as “link to” and its site, and a path of three parts or more as its last part: app/qml/main.qml is read as main.qml.")
            }
        }

        // DICTATION ////////////////////////////////////////////////////////////
        SectionHeader {
            text: qsTr("Dictation")
        }
        ColumnLayout {
            Layout.fillWidth: true
            Label {
                text: qsTr("Language")
            }
            ComboBox {
                id: localeCombo
                objectName: "speechDictationLocale"
                Layout.fillWidth: true
                model: speechTab.localeRows
                textRole: "text"
                onActivated: function(index) {
                    var row = speechTab.localeRows[index]
                    if (!row) return
                    appSettings.speechDictationLocale = row.value
                    speechTab.dictationSupport = speech.recognitionSupport(row.value)
                }
                Binding on currentIndex { value: speechTab.rowOf(speechTab.localeRows, appSettings.speechDictationLocale) }
            }
            Label {
                objectName: "speechDictationSupport"
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: speechTab.dictationSupport === "onDevice"
                      ? qsTr("This Mac recognizes this language itself: what you say stays on this Mac.")
                      : speechTab.dictationSupport === "server"
                      ? qsTr("This Mac can't recognize this language itself: recognizing it sends what you say to Apple.")
                      : speechTab.dictationSupport === "unavailable"
                      ? qsTr("Speech recognition is not available now. Siri or Dictation may be turned off in System Settings.")
                      : speechTab.dictationSupport === "unsupported"
                      ? qsTr("Speech in this language can't be recognized.")
                      : ""
            }
            StyledCheckBox {
                objectName: "speechAllowServer"
                text: qsTr("Send speech to Apple for a language this Mac can't recognize")
                Layout.fillWidth: true
                Layout.topMargin: 8
                onCheckedChanged: appSettings.speechAllowServerDictation = checked
                Binding on checked { value: appSettings.speechAllowServerDictation }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: qsTr("When OFF, CRT Plus asks before it sends what you say to Apple. A language this Mac recognizes itself never leaves it.")
            }

            GridLayout {
                Layout.fillWidth: true
                Layout.topMargin: 8
                columns: 3
                columnSpacing: 10

                Label { text: qsTr("Microphone") }
                Label {
                    objectName: "speechMicrophoneAccess"
                    Layout.fillWidth: true
                    opacity: 0.7
                    text: speechTab.accessText(speech.microphoneAccess)
                }
                Button {
                    objectName: "speechMicrophonePrivacy"
                    text: qsTr("Open Privacy Settings")
                    visible: speech.microphoneAccess === "denied"
                    onClicked: speech.openPrivacySettings("microphone")
                }

                Label { text: qsTr("Speech Recognition") }
                Label {
                    objectName: "speechRecognitionAccess"
                    Layout.fillWidth: true
                    opacity: 0.7
                    text: speechTab.accessText(speech.recognitionAccess)
                }
                Button {
                    objectName: "speechRecognitionPrivacy"
                    text: qsTr("Open Privacy Settings")
                    visible: speech.recognitionAccess === "denied"
                    onClicked: speech.openPrivacySettings("speechRecognition")
                }
            }
        }
    }
}
