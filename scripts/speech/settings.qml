// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Settings > Speech (SettingsSpeechTab.qml) over the harness's stand-in for
// the Mac's backend, in two launches. The first: the tab is there, its lists
// read from the service once it is on screen, each control changes
// appSettings.speech* and the `speech` service with it, Reset, Preview and
// the privacy buttons do what they say; Read & Speak's System voice, and
// Personal Voice, asked for by its button and chosen once allowed. The second: what was set is read
// back, handed to the service as the app starts, and shown by the tab; a
// value out of range, or of the wrong kind, in the saved settings is kept in
// range or left out.
import QtQuick
import "../move-tab"
Driver {
    id: t
    patience: 15000
    readonly property var s: app.appSettings
    readonly property var w: app.settingsWindow
    function control(name) { return all(w.contentItem, function(i) { return i.objectName === name }, true)[0] }
    function rows(combo) { return combo.model.map(function(r) { return (r.header ? "# " : "") + r.text.trim() }) }
    function speechState() {
        return [speech.voice, speech.rate, speech.pitch, speech.volume, speech.pauseSeconds, speech.matchLanguage, speech.skipCodeBlocks,
                speech.shortenLinks, speech.dictationLocale, speech.allowServerRecognition].join(" ")
    }
    function settingsState() {
        return [s.speechVoice, s.speechRate, s.speechPitch, s.speechVolume, s.speechPauseSeconds, s.speechMatchLanguage,
                s.speechSkipCodeBlocks, s.speechShortenLinks, s.speechDictationLocale, s.speechAllowServerDictation].join(" ")
    }
    function openTab() {
        w.currentTab = w.tabModel.findIndex(function(tab) { return tab.key === "speech" })
        w.show()
        until(function() { return control("speechVoice") && control("speechVoice").model.length > 1 }, "the tab's lists")
    }
    function done(text) { say(t.failures ? "FAILED: " + t.failures : text); t.patience = 20000; probe.quit(); until(function() { return false }, "the quit") }

    steps: probe.env("MOVETAB_LAUNCH") === "2" ? later : first
    property var first: [
        function() {
            check(w.tabModel.some(function(tab) { return tab.key === "speech" && tab.label === "Speech" }), "a Speech tab in Settings")
            same(settingsState(), " 0.5 1 1 1 true true true  false", "appSettings as shipped")
            same(speechState(), settingsState(), "and the service's the same")
            same(control("speechVoice").model.length, 0, "no list read while the tab was never on screen")
            speechStandIn.setSupport("ja-JP", "server")
            openTab()
        },
        function() {
            same(JSON.stringify(rows(control("speechVoice"))), JSON.stringify(["Default Voice (Beta)", "System Voice (as in Read & Speak)",
                 "# English (United States)", "Alpha (Enhanced)", "Beta", "Bells (Novelty)", "# French (France)", "Amélie", "# Japanese (Japan)", "Kei"]),
                 "voices under their language, the default and the System voice first")
            same(control("speechVoice").currentIndex, 0, "the default voice chosen")
            same(JSON.stringify(rows(control("speechDictationLocale"))), JSON.stringify(["System (English (United States))",
                 "English (United States)", "French (France)", "Japanese (Japan)"]), "dictation languages, the system's first")
            check(control("speechDictationSupport").text.indexOf("stays on this Mac") >= 0, "the system's language, on this Mac")
            same(control("speechMicrophoneAccess").text + " / " + control("speechRecognitionAccess").text, "Allowed / Allowed", "access")
            same(control("speechMicrophonePrivacy").visible || control("speechRecognitionPrivacy").visible, false, "no privacy button")

            var voice = control("speechVoice")
            voice.activated(9)
            same(s.speechVoice + " " + speech.voice, "test.ja.kei test.ja.kei", "a voice chosen")
            same(voice.currentIndex, 9, "and shown")
            voice.currentIndex = 8
            voice.activated(8)
            same(s.speechVoice, "test.ja.kei", "a language's name is no voice")
            same(voice.currentIndex, 9, "the voice shown again")
            speechStandIn.utterances(); speechStandIn.taken()
            control("speechPreview").clicked()
            var u = speechStandIn.utterances()
            same(u.length ? u[0].text + " / " + u[0].voice : "", "Hello! My name is Kei. / test.ja.kei", "Preview: the voice chosen says its sentence")
            same(control("speechPreview").text, "Stop", "Preview becomes Stop")
            control("speechPreview").clicked()
            same(speech.speaking, false, "Stop stops it")
            same(control("speechPreview").text, "Preview", "and is Preview again")
        },
        function() {
            var voice = control("speechVoice")
            same(control("speechSystemVoiceNote").visible, false, "no word of the System voice while another is chosen")
            voice.activated(1)
            same(s.speechVoice + " " + speech.voice, "system system", "the System voice chosen")
            same(control("speechSystemVoiceNote").visible, true, "and said what it is")
            speechStandIn.utterances()
            control("speechPreview").clicked()
            var u = speechStandIn.utterances()
            same(u.length ? u[0].text + " / " + u[0].voice : "", "Hello! This is how replies will be read. / system", "its preview")
            speech.stop()

            same(control("speechPersonalVoiceAsk").visible + " " + control("speechPersonalVoiceSettings").visible, "true false",
                 "Personal Voice never asked: its button")
            check(control("speechPersonalVoiceStatus").text.indexOf("once you allow") >= 0, "and why")
            speechStandIn.taken()
            control("speechPersonalVoiceAsk").clicked()
            same(speechStandIn.taken().join(", "), "requestPersonalVoiceAccess", "asked when the button is clicked")
            speechStandIn.setPersonal("authorized", true)
            same(control("speechPersonalVoiceAsk").visible + " " + control("speechPersonalVoiceSettings").visible, "false true",
                 "allowed with no voice yet: System Settings' button")
            check(control("speechPersonalVoiceStatus").text.indexOf("No Personal Voice") >= 0, "and why")
            same(s.speechVoice, "system", "the voice left as it was")
            speechStandIn.addVoice({ id: "test.personal.me", name: "Me", language: "en-US", languageName: "English (United States)",
                                     quality: "default", novelty: false, personal: true })
            same(JSON.stringify(rows(voice).slice(0, 4)), JSON.stringify(["Default Voice (Beta)", "System Voice (as in Read & Speak)",
                 "# Personal Voice", "Me"]), "the Personal Voice listed under its own name, before the languages")
            same(s.speechVoice + " " + voice.currentIndex, "test.personal.me 3", "and chosen, as the button asked")
            check(control("speechPersonalVoiceStatus").text.indexOf("in the list") >= 0, "said to be in the list")
            same(control("speechPersonalVoiceSettings").visible, false, "no button")
            speechStandIn.setPersonal("denied", false)
            speech.refreshAccess()
            same(control("speechPersonalVoiceAsk").visible + " " + control("speechPersonalVoiceSettings").visible, "false true",
                 "refused in System Settings: System Settings' button")
            check(control("speechPersonalVoiceStatus").text.indexOf("isn't allowed") >= 0, "and why")
            speechStandIn.taken()
            control("speechPersonalVoiceSettings").clicked()
            same(speechStandIn.taken().join(", "), "privacy personalVoice", "it opens Personal Voice's settings")
            speechStandIn.setPersonal("unsupported", false)
            speech.refreshAccess()
            same(control("speechPersonalVoiceAsk").visible + " " + control("speechPersonalVoiceSettings").visible, "false false",
                 "not on this Mac: no button")
            check(control("speechPersonalVoiceStatus").text.indexOf("can't be used on this Mac") >= 0, "and why")
            voice.activated(rows(voice).indexOf("Kei"))
            same(s.speechVoice, "test.ja.kei", "Kei chosen again")
        },
        function() {
            control("speechRate").value = 0.2
            control("speechPitch").value = 1.5
            control("speechVolume").value = 0.4
            control("speechPause").value = 3
            same([s.speechRate, s.speechPitch, s.speechVolume, s.speechPauseSeconds].join(" "), "0.2 1.5 0.4 3", "the sliders change appSettings")
            same([speech.rate, speech.pitch, speech.volume, speech.pauseSeconds].join(" "), "0.2 1.5 0.4 3", "and the service")
            control("speechReset").clicked()
            same([s.speechRate, s.speechPitch, s.speechVolume, s.speechPauseSeconds, s.speechVoice].join(" "), "0.5 1 1 1 test.ja.kei",
                 "Reset: speed, pitch, volume and pause as shipped, the voice kept")
            same([control("speechRate").value, control("speechPitch").value, control("speechVolume").value, control("speechPause").value].join(" "),
                 "0.5 1 1 1", "and the sliders with them")
            same(speechState(), settingsState(), "the service with them")
        },
        function() {
            control("speechRate").value = 0.7
            control("speechPitch").value = 0.8
            control("speechVolume").value = 0.6
            control("speechPause").value = 2.5
            control("speechMatchLanguage").checked = false
            control("speechSkipCodeBlocks").checked = false
            control("speechShortenLinks").checked = false
            control("speechAllowServer").checked = true
            control("speechDictationLocale").activated(3)
            same(settingsState(), "test.ja.kei 0.7 0.8 0.6 2.5 false false false ja-JP true", "every control changes appSettings")
            same(speechState(), settingsState(), "and the service")
            check(control("speechDictationSupport").text.indexOf("sends what you say to Apple") >= 0, "Japanese: only Apple's servers recognize it")

            speechStandIn.setAccess("denied", "restricted")
            speech.refreshAccess()
            same(control("speechMicrophoneAccess").text + " / " + control("speechRecognitionAccess").text, "Not allowed / Restricted on this Mac",
                 "access refused and restricted")
            same(control("speechMicrophonePrivacy").visible + " " + control("speechRecognitionPrivacy").visible, "true false",
                 "a privacy button for the one the person can change")
            speechStandIn.taken()
            control("speechMicrophonePrivacy").clicked()
            same(speechStandIn.taken().join(", "), "privacy microphone", "it opens the microphone's privacy settings")
            speechStandIn.setAccess("granted", "granted")
            speech.refreshAccess()
            // appSettings is saved a second after its last change.
            pause(1500)
        },
        function() { done("launch 1 done") }
    ]
    property var later: [
        function() {
            same(settingsState(), "test.ja.kei 0.7 0.8 0.6 2.5 false false false ja-JP true", "read back at the next launch")
            same(speechState(), settingsState(), "and handed to the service as the app starts")
            openTab()
        },
        function() {
            same(control("speechVoice").currentIndex, 9, "the voice shown")
            same(control("speechDictationLocale").currentIndex, 3, "the dictation language shown")
            same([control("speechRate").value, control("speechPitch").value, control("speechVolume").value, control("speechPause").value].join(" "),
                 "0.7 0.8 0.6 2.5", "the sliders")
            same([control("speechMatchLanguage").checked, control("speechSkipCodeBlocks").checked, control("speechShortenLinks").checked,
                  control("speechAllowServer").checked].join(" "), "false false false true", "the checkboxes")
        },
        function() {
            var saved = JSON.parse(s.composeSettingsString())
            saved.speechRate = 7; saved.speechPitch = "high"; saved.speechVolume = -2; saved.speechPauseSeconds = 60
            saved.speechVoice = 12; saved.speechMatchLanguage = "yes"; saved.speechDictationLocale = null
            s.loadSettingsString(JSON.stringify(saved))
            same(settingsState(), "test.ja.kei 1 0.8 0 5 false false false ja-JP true",
                 "saved values out of range kept in range, those of the wrong kind left out")
            same(speechState(), settingsState(), "the service with them")
        }
    ]
}
