// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The `speech` service with the Mac's own backend (applespeech.mm), silent
// (MOVETAB_SPEECH=silent): its voices and dictation languages are this Mac's,
// what it says is rendered into buffers nobody plays, and it hears nothing
// and asks the person nothing. That AVSpeechSynthesizer says when a text
// starts and ends, a text stopped halfway ends once, the queue goes on after
// the pause, and dictation ends in an error, never with the microphone open.
// The same of Read & Speak's System voice (NSSpeechSynthesizer, rendered into
// a temporary file), and how long Qt's thread is held as it is readied and
// speaks; Personal Voice's access read, and asked of nobody.
import QtQuick
import "../move-tab"
Driver {
    id: t
    patience: 20000
    property var events: []
    // The longest Qt's event loop went without a turn while the System voice
    // was readied and spoke.
    property bool watching: false
    property real lastTick: 0
    property real maxGap: 0
    property real setMs: 0
    property real firstMs: 0
    property real nextMs: 0
    Timer {
        interval: 5; repeat: true; running: t.watching
        onTriggered: { var now = Date.now(); if (t.lastTick) t.maxGap = Math.max(t.maxGap, now - t.lastTick); t.lastTick = now }
    }
    function count(what) { return events.filter(function(e) { return e === what }).length }

    Connections {
        target: speech
        function onStarted(id) { t.events.push("started " + id) }
        function onFinished(id, completed) { t.events.push("finished " + id + " " + completed) }
        function onDictationError(code, message) { t.events.push("error " + code) }
        function onDictationPartial(text) { t.events.push("partial") }
        function onDictationFinal(text) { t.events.push("final") }
    }

    readonly property var accessWords: ["granted", "denied", "restricted", "undetermined"]
    readonly property var supportWords: ["onDevice", "server", "unavailable", "unsupported"]

    steps: [
        function() {
            var voices = speech.voices
            check(voices.length > 0, "this Mac's voices: " + voices.length)
            var bad = voices.filter(function(v) {
                return typeof v.id !== "string" || !v.id || typeof v.name !== "string" || !v.name || typeof v.language !== "string"
                    || typeof v.languageName !== "string" || ["default", "enhanced", "premium"].indexOf(v.quality) < 0
                    || typeof v.novelty !== "boolean"
            })
            same(bad.length, 0, "each with an id, name, language, language name, quality and novelty")
            var sorted = voices.every(function(v, i) { return i === 0 || voices[i - 1].languageName.localeCompare(v.languageName) <= 0 })
            check(sorted, "by language name")
            var fallback = speech.defaultVoice()
            check(!!fallback.id && voices.some(function(v) { return v.id === fallback.id }), "defaultVoice() is one of them: " + fallback.name)
        },
        function() {
            var locales = speech.dictationLocales()
            check(locales.length > 0, "dictation languages: " + locales.length)
            same(locales.filter(function(l) { return !l.id || !l.name }).length, 0, "each with an id and a name")
            var system = speech.systemDictationLocale()
            check(system === "" || locales.some(function(l) { return l.id === system }), "systemDictationLocale() is one of them, or \"\": " + system)
            check(supportWords.indexOf(speech.recognitionSupport("")) >= 0, "the system's language: " + speech.recognitionSupport(""))
            same(speech.recognitionSupport("zz-ZZ"), "unsupported", "a language never recognized")
            check(accessWords.indexOf(speech.microphoneAccess) >= 0, "microphoneAccess: " + speech.microphoneAccess)
            check(accessWords.indexOf(speech.recognitionAccess) >= 0, "recognitionAccess: " + speech.recognitionAccess)
        },
        function() {
            // Silent: whatever this Mac allows, nothing is asked and nothing heard.
            speech.allowServerRecognition = false
            speech.startDictation()
            until(function() { return speech.dictationState === "idle" }, "dictation over")
        },
        function() {
            var codes = ["microphoneDenied", "microphoneRestricted", "recognitionDenied", "recognitionRestricted", "unsupportedLocale",
                         "unavailable", "onDeviceUnavailable", "noInput", "failed"]
            var errors = events.filter(function(e) { return e.indexOf("error ") === 0 })
            same(errors.length, 1, "dictation ends in one error")
            check(errors.length === 1 && codes.indexOf(errors[0].substring(6)) >= 0, "a known one: " + errors[0])
            same(count("partial") + count("final"), 0, "nothing heard")
            same(speech.listening + " " + speech.audioLevel, "false 0", "the microphone closed")
            events = []
            speech.pauseSeconds = 0.3
            check(speech.speak("Hello from **the** test.", "a1"), "speak()")
            same(speech.speakingId, "a1", "said at once")
            until(function() { return count("finished a1 true") === 1 }, "a1 said through")
        },
        function() {
            same(events.join(" | "), "started a1 | finished a1 true", "started, then finished")
            same(speech.speaking + " " + speech.speakingId, "false ", "nothing more")
            events = []
            speech.speak("This is a long reply, which is stopped before its end, as a person would stop it when it no longer matters. "
                         + "It goes on for a while, so that there is time to stop it.", "a2")
            speech.speak("Then this one.", "a3")
            until(function() { return count("started a2") === 1 }, "a2 started")
        },
        function() {
            speech.stop("a2")
            same(events.join(" | "), "started a2 | finished a2 false", "stopped: finished(id, false) at once")
            same(JSON.stringify(speech.queuedIds), "[\"a3\"]", "a3 waits")
            until(function() { return count("finished a3 true") === 1 }, "a3 said after the pause")
        },
        function() {
            same(count("finished a2 false") + count("finished a2 true"), 1, "a2 ended once only")
            same(events.slice(2).join(" | "), "started a3 | finished a3 true", "a3 started and finished")
            events = []
            speech.preview("")
            until(function() { return count("finished preview true") === 1 }, "the preview said")
        },
        function() {
            same(events.join(" | "), "started preview | finished preview true", "the default voice's preview")
            events = []
            speech.speak("こんにちは。これは日本語の返事です。", "ja")
            until(function() { return count("finished ja true") === 1 }, "a reply in Japanese said")
        },
        function() {
            same(events.join(" | "), "started ja | finished ja true", "in Japanese, in a voice of its language")
            same(speech.speaking, false, "all said")
        },
        function() {
            check(["authorized", "denied", "unsupported", "undetermined"].indexOf(speech.personalVoiceAccess) >= 0,
                  "personalVoiceAccess: " + speech.personalVoiceAccess)
            same(speech.voices.filter(function(v) { return typeof v.personal !== "boolean" }).length, 0, "each voice says whether it is a Personal Voice")
            var before = speech.personalVoiceAccess
            speech.requestPersonalVoiceAccess()
            same(speech.personalVoiceAccess, before, "nothing asked")
            events = []
            t.watching = true
            pause(200)
        },
        function() {
            var t0 = Date.now()
            speech.voice = "system"
            t.setMs = Date.now() - t0
            t0 = Date.now()
            check(speech.speak("Hello from the System voice.", "s1"), "speak() in the System voice")
            t.firstMs = Date.now() - t0
            until(function() { return count("finished s1 true") === 1 }, "s1 said through")
        },
        function() {
            same(events.join(" | "), "started s1 | finished s1 true", "started, then finished")
            events = []
            var t0 = Date.now()
            speech.speak("This is a longer reply in the System voice, which is stopped before its end, as a person would stop it. "
                         + "It goes on for a while, so that there is time to stop it.", "s2")
            t.nextMs = Date.now() - t0
            speech.speak("And then this one.", "s3")
            until(function() { return count("started s2") === 1 }, "s2 started")
        },
        function() {
            speech.stop("s2")
            same(events.join(" | "), "started s2 | finished s2 false", "stopped: finished(id, false) at once")
            until(function() { return count("finished s3 true") === 1 }, "s3 said after the pause")
        },
        function() {
            same(count("finished s2 false") + count("finished s2 true"), 1, "s2 ended once only")
            same(events.slice(2).join(" | "), "started s3 | finished s3 true", "s3 started and finished")
            events = []
            speech.preview("system")
            until(function() { return count("finished preview true") === 1 }, "its preview said")
        },
        function() {
            t.watching = false
            same(events.join(" | "), "started preview | finished preview true", "its preview")
            check(t.setMs < 50 && t.firstMs < 50 && t.nextMs < 50, "on Qt's thread: choosing it " + t.setMs + " ms, the first speak() "
                  + t.firstMs + " ms, the next " + t.nextMs + " ms")
            check(t.maxGap < 100, "the longest Qt's event loop went without a turn meanwhile: " + t.maxGap + " ms")
            speech.voice = ""
            same(speech.speaking, false, "all said")
            // A stopped System voice says it ended some 0.4-0.7 s later,
            // and only then is its file gone (test-speech.sh looks).
            pause(1500)
        },
        function() {
            check(true, "waited for the stopped one's end")
        }
    ]
}
