// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The `speech` service (SpeechService) with the harness's stand-in for the
// Mac's backend (speechStandIn): no microphone, no speakers, no question to
// the person. How a reply is read (speakableText: Markdown as plain text, code
// blocks, links and paths), the queue (ids, the pause between two, stop by an
// id's start, interrupt, a preview), the voice a reply is said in, and
// dictation: the questions asked first, the answers refused or restricted, a
// language this Mac can't recognize itself, what is heard, its end, and
// reading aloud held while the microphone is open. Read & Speak's System
// voice ("system"), and Personal Voice: asked for only when wanted, its
// answer no dictation's.
import QtQuick
import "../move-tab"
Driver {
    id: t
    property var events: []
    property var said: []           // what the stand-in was given to say, since last taken
    property int token: 0           // the last utterance's
    function take() { var e = events; events = []; return e.join(" | ") }
    function utter() { said = speechStandIn.utterances(); if (said.length) token = said[said.length - 1].token; return said }
    function calls() { return speechStandIn.taken().join(", ") }

    Connections {
        target: speech
        function onStarted(id) { t.events.push("started " + id) }
        function onFinished(id, completed) { t.events.push("finished " + id + " " + completed) }
        function onDictationPartial(text) { t.events.push("partial " + text) }
        function onDictationFinal(text) { t.events.push("final " + text + " (" + speech.dictationState + ")") }
        function onDictationError(code, message) { t.events.push("error " + code + ": " + message) }
        function onVoicesChanged() { t.events.push("voices") }
        function onAccessChanged() { t.events.push("access") }
    }

    steps: [
        // HOW A REPLY IS READ
        function() {
            speech.skipCodeBlocks = true
            speech.shortenLinks = true
            same(speech.speakableText("# Title\nSome **bold**, *em*, _under_ and ~~gone~~ `code` text.\n- item one\n- [x] item two\n1. first\n2) second\n> > quoted"),
                 "Title.\nSome bold, em, under and gone code text.\nitem one.\nitem two.\nfirst.\nsecond.\nquoted",
                 "Markdown: headings, emphasis, code spans, list items and quotes as plain text, each item a sentence")
            same(speech.speakableText("## Done!\n- Already said."), "Done!\nAlready said.", "no full stop after one already there")
            same(speech.speakableText("call my_func_name and `__init__` now"), "call my_func_name and __init__ now",
                 "underscores inside a word and a code span stay")
            same(speech.speakableText("| Name | Size |\n|---|:---:|\n| a.txt | 2 |"), "Name: a.txt, Size: 2.",
                 "a table: row by row, each cell after its header's name, its header and dashes not said")
            same(speech.speakableText("| Expression | Means |\n| - | - |\n| a \\| b | a or b |\n| x | y | cut |\n| alone |\nAfter."),
                 "Expression: a | b, Means: a or b.\nExpression: x, Means: y.\nExpression: alone.\nAfter.",
                 "a table: an escaped pipe kept, a row's cells past the header's left out, an empty one too; ended by a line with no pipe")
            same(speech.speakableText("Before\n| A | B |\n|---|---|\n\nAfter."), "Before\nA, B.\n\nAfter.", "a table with no rows: its header said")
            same(speech.speakableText("| a | b |\nplain"), "a, b.\nplain", "a row of pipes with no dashes under it: no table, its cells")
            same(speech.speakableText("one<br>two <b>three</b>\n\n---\n\n![a diagram](x.png) and 1\\. not a list"),
                 "one two three\n\na diagram and 1. not a list", "HTML tags, a rule, an image and an escape")
        },
        function() {
            same(speech.speakableText("Run this:\n```bash\nls -la\ncd /tmp\n```\nDone."), "Run this:\nCode block, 2 lines.\n\nDone.",
                 "a code block, skipped: said as its number of lines")
            same(speech.speakableText("~~~\nx\n~~~"), "Code block, 1 line.", "a tilde fence, one line")
            same(speech.speakableText("````md\n```\ninner\n```\n````\nAfter."), "Code block, 3 lines.\n\nAfter.",
                 "a fence holding a shorter one ends at a run as long")
            same(speech.speakableText("text\n   ```py\na\nb"), "text\nCode block, 2 lines.", "a reply that ends inside a code block")
            same(speech.speakableText("Say ```js``` here.\n```js```\nDone."), "Say js here.\njs\nDone.",
                 "a run of backticks with one in its info string: a code span, no fence")
            speech.skipCodeBlocks = false
            same(speech.speakableText("Run:\n```\nprint(\"**hi**\")\n```"), "Run:\nprint(\"hi\")", "code read, when not skipped")
            speech.skipCodeBlocks = true
        },
        function() {
            same(speech.speakableText("See [the docs](https://example.com/a) and https://www.github.com/owner/repo/pull/12."),
                 "See the docs and link to github.com.", "a link's text; an address as its site, its full stop kept")
            same(speech.speakableText("<https://me@example.org:8080/x> and ftp://files.example.net/a"),
                 "link to example.org and link to files.example.net", "an autolink; no user or port")
            same(speech.speakableText("Edit app/qml/main.qml and /Users/me/project/README.md, not ~/a/b."),
                 "Edit main.qml and README.md, not ~/a/b.", "a path of three parts or more as its last part")
            same(speech.speakableText("On 2026/12/19 at 3/4 of a/b"), "On 2026/12/19 at 3/4 of a/b", "a date, a fraction and two parts stay")
            speech.shortenLinks = false
            same(speech.speakableText("Edit app/qml/main.qml at https://example.com/a"), "Edit app/qml/main.qml at https://example.com/a",
                 "links and paths as they are, when not shortened")
            speech.shortenLinks = true
            same(speech.speakableText("---\n\n   \n"), "", "nothing to say")
            same(speech.speak("---", "nothing"), false, "speak() of nothing to say adds nothing")
            same(speech.speaking, false, "and nothing is said")
        },

        // THE QUEUE
        function() {
            calls()
            speech.pauseSeconds = 0.3
            speech.voice = ""
            speech.rate = 0.5; speech.pitch = 1; speech.volume = 1
            same(speech.speak("Hello **there**", "r1"), true, "speak() takes a text")
            var u = utter()
            same(u.length, 1, "said at once")
            same(u[0].text + " / " + u[0].voice + " / " + u[0].rate + " / " + u[0].pitch + " / " + u[0].volume,
                 "Hello there /  / 0.5 / 1 / 1", "as plain text, the default voice and the voice settings")
            same(speech.speakingId, "r1", "speakingId")
            same(speech.speaking, true, "speaking")
            speech.speak("Second", "r2")
            same(utter().length, 0, "a second waits")
            same(JSON.stringify(speech.queuedIds), "[\"r2\"]", "queuedIds")
            speechStandIn.begin(token)
            same(take(), "started r1", "started() as the backend starts it")
            speechStandIn.end(token, true)
            same(take(), "finished r1 true", "finished(id, true) as it ends")
            same(speech.speakingId, "", "speakingId empty in the pause")
            same(speech.speaking, true, "still speaking: one waits")
            same(utter().length, 0, "the next waits for the pause")
            var at = Date.now()
            until(function() { return utter().length === 1 }, "the next after the pause")
            t.pausedFrom = at
        },
        function() {
            check(Date.now() - pausedFrom >= 250, "after pauseSeconds (" + (Date.now() - pausedFrom) + " ms)")
            same(said[0].text, "Second", "the second")
            same(speech.speakingId, "r2", "now speakingId")
            speech.speak("x", "pane1:1")
            speech.speak("y", "pane2:1")
            speech.speak("z", "pane1:2")
            speech.stop("pane1:")
            same(take(), "finished pane1:1 false | finished pane1:2 false", "stop(prefix) drops those waiting with the id's start")
            same(calls(), "", "and leaves the one said alone")
            same(JSON.stringify(speech.queuedIds), "[\"pane2:1\"]", "the others wait")
            var old = token
            speech.stop("r2")
            same(calls(), "stopSpeaking", "stop() of the one said stops the backend")
            same(take(), "finished r2 false", "finished(id, false)")
            speechStandIn.end(old, true)
            same(take(), "", "what the backend says of it after is of no text of the queue's")
            until(function() { return utter().length === 1 }, "the next after the pause")
        },
        function() {
            same(said[0].text, "y", "pane2:1 said")
            speech.speak("w", "later")
            same(speech.speak("Now", "i1", true), true, "interrupt")
            same(take(), "finished pane2:1 false | finished later false", "interrupt stops all first")
            same(utter().length, 1, "and says it at once")
            same(said[0].text + " " + speech.speakingId, "Now i1", "i1")
            speech.preview("test.ja.kei")
            same(take(), "finished i1 false", "a preview stops what is said")
            utter()
            same(said[0].text + " / " + said[0].voice, "Hello! My name is Kei. / test.ja.kei", "a voice's preview: its own sentence, in it")
            same(speech.speakingId, "preview", "its id")
            speech.preview("")
            utter()
            same(said[0].text + " / " + said[0].voice, "Hello! My name is Beta. / ", "the default voice's preview")
            speech.stop()
            take()
            same(speech.speaking, false, "stop() of all")
        },
        function() {
            speech.rate = 3; speech.pitch = 0.1; speech.volume = -1; speech.pauseSeconds = 9
            same(speech.rate + " " + speech.pitch + " " + speech.volume + " " + speech.pauseSeconds, "1 0.5 0 5", "settings kept in range")
            speech.rate = 0.8; speech.pitch = 1.5; speech.volume = 0.3; speech.pauseSeconds = 0.3
            speech.speak("Settings", "s")
            utter()
            same(said[0].rate + " " + said[0].pitch + " " + said[0].volume, "0.8 1.5 0.3", "the next text with them")
            speech.stop(); take()
        },

        // THE VOICE
        function() {
            same(speech.voices.map(function(v) { return v.id }).join(" "), "test.en.alpha test.en.beta test.en.bells test.fr.amelie test.ja.kei",
                 "voices by language, the best first, the novelty ones last")
            var keys = Object.keys(speech.voices[0]).sort().join(" ")
            same(keys, "id language languageName name novelty personal quality", "each voice's keys")
            same(speech.defaultVoice().name, "Beta", "defaultVoice()")
            speechStandIn.addVoice({ id: "test.de.anna", name: "Anna", language: "de-DE", languageName: "German (Germany)", quality: "premium",
                                     novelty: false })
            same(take(), "voices", "voicesChanged as the system's list changes")
            same(speech.voices.map(function(v) { return v.id }).indexOf("test.de.anna"), 4, "read again, in its place")
        },
        function() {
            function voiceOf(text) { speech.speak(text, "v"); var u = utter(); speech.stop(); take(); return u.length ? u[0].voice : "none" }
            speech.matchLanguage = true
            speech.voice = "test.en.alpha"
            same(voiceOf("こんにちは、元気ですか"), "test.ja.kei", "a reply in Japanese, in a Japanese voice")
            same(voiceOf("Hello there"), "test.en.alpha", "one whose language is unclear, in the voice chosen")
            speech.voice = "test.ja.kei"
            same(voiceOf("こんにちは"), "test.ja.kei", "in the voice's own language, the voice chosen")
            speech.voice = ""
            same(voiceOf("Bonjour à tous"), "test.fr.amelie", "the default voice is English: a French reply in French")
            speech.matchLanguage = false
            speech.voice = "test.en.alpha"
            same(voiceOf("こんにちは"), "test.en.alpha", "not when matchLanguage is off")
            speech.voice = ""
            speech.matchLanguage = true
        },

        // DICTATION
        function() {
            same(JSON.stringify(speech.dictationLocales().map(function(l) { return l.id })), "[\"en-US\",\"fr-FR\",\"ja-JP\"]", "dictationLocales() by name")
            same(speech.systemDictationLocale(), "en-US", "systemDictationLocale()")
            speechStandIn.setSupport("ja-JP", "server")
            same(speech.recognitionSupport("ja-JP"), "server", "recognitionSupport()")
            speechStandIn.setAccess("granted", "granted")
            speech.refreshAccess()
            take(); calls()
            same(speech.dictationState + " " + speech.listening, "idle false", "idle")
            speech.startDictation()
            same(calls(), "start system onDevice", "the system's language, on this Mac")
            same(speech.dictationState + " " + speech.listening, "listening true", "listening")
            speech.startDictation()
            same(calls(), "", "a second start while listening does nothing")
            speechStandIn.level(0.4)
            same(speech.audioLevel, 0.4, "audioLevel")
            speechStandIn.level(3)
            same(speech.audioLevel, 1, "kept to 1")
            speechStandIn.hear("hello")
            speechStandIn.hear("hello world")
            same(take(), "partial hello | partial hello world", "dictationPartial: all that was heard so far")
            speech.stopDictation()
            same(calls(), "finish", "stopDictation() closes the microphone")
            same(speech.dictationState + " " + speech.audioLevel, "finishing 0", "finishing")
            speechStandIn.heardAll("Hello world.")
            same(take(), "final Hello world. (idle)", "dictationFinal, once idle")
        },
        function() {
            speech.startDictation()
            speechStandIn.hear("never ends")
            speech.stopDictation()
            take(); calls()
            t.pausedFrom = Date.now()
            until(function() { return speech.dictationState === "idle" }, "the end of a final text that never comes")
        },
        function() {
            check(Date.now() - pausedFrom >= 4500, "after about 5 s (" + (Date.now() - pausedFrom) + " ms)")
            same(take(), "final never ends (idle)", "the last text heard as the final one")
            same(calls(), "cancel", "the recognizer let go")
            speech.startDictation()
            speechStandIn.hear("dropped")
            speech.cancelDictation()
            same(calls(), "start system onDevice, cancel", "cancelDictation()")
            same(take(), "partial dropped", "no final text after cancel")
            same(speech.dictationState, "idle", "idle")
            speechStandIn.hear("late")
            same(take(), "", "nothing heard once idle")
            speech.startDictation()
            speechStandIn.fail("noInput", "Nothing heard.")
            same(take(), "error noInput: Nothing heard.", "the recognizer's error")
            same(speech.dictationState, "idle", "idle")
            calls()
            speechStandIn.failNextStart("noInput", "No microphone.")
            speech.startDictation()
            same(take(), "error noInput: No microphone.", "a start that fails")
            same(speech.dictationState, "idle", "idle")
            calls()
        },
        function() {
            speechStandIn.setAccess("undetermined", "undetermined")
            speech.startDictation()
            same(speech.dictationState, "authorizing", "never asked: authorizing")
            same(calls(), "requestAccess", "the questions asked")
            speechStandIn.answer("granted", "granted")
            same(speech.dictationState, "listening", "both allowed: listening")
            same(calls(), "start system onDevice", "started")
            speech.cancelDictation(); calls(); take()

            speechStandIn.setAccess("undetermined", "undetermined")
            speech.startDictation()
            take()
            speechStandIn.answer("denied", "granted")
            same(take(), "access | error microphoneDenied: CRT Plus is not allowed to use the microphone. Allow it in System Settings > Privacy & Security > Microphone.",
                 "the microphone refused")
            same(calls(), "requestAccess", "nothing started")
            speechStandIn.setAccess("undetermined", "undetermined")
            speech.refreshAccess()
            speech.startDictation()
            speech.stopDictation()
            same(speech.dictationState, "idle", "stopDictation() while authorizing ends it")
            speechStandIn.answer("granted", "granted")
            same(speech.dictationState, "idle", "and an answer after starts nothing")
            same(calls(), "requestAccess", "nothing started")
            take()
        },
        function() {
            function codeOf(mic, rec) {
                speechStandIn.setAccess(mic, rec)
                speech.startDictation()
                var c = calls()
                var e = take().split(" | ").filter(function(x) { return x.indexOf("error ") === 0 }).map(function(x) { return x.split(":")[0].substring(6) })
                return e.join(",") + (c ? " [" + c + "]" : "")
            }
            same(codeOf("denied", "undetermined"), "microphoneDenied", "the microphone refused before: said at once, nothing asked")
            same(codeOf("restricted", "granted"), "microphoneRestricted", "the microphone restricted")
            same(codeOf("granted", "denied"), "recognitionDenied", "speech recognition refused")
            same(codeOf("granted", "restricted"), "recognitionRestricted", "speech recognition restricted")
            same(codeOf("undetermined", "restricted"), "recognitionRestricted", "one restricted: the other not asked, the restriction said")
            same(codeOf("undetermined", "denied"), "recognitionDenied", "one refused: the other not asked, the refusal said")
            same(codeOf("denied", "restricted"), "recognitionRestricted", "what the person can't change said first")
            speechStandIn.setAccess("granted", "granted")
            speech.refreshAccess()
            take()
        },
        function() {
            speech.dictationLocale = "ja-JP"
            speech.allowServerRecognition = false
            speech.startDictation()
            same(take(), "error onDeviceUnavailable: This Mac can't recognize Japanese (Japan) itself. Recognizing it would send what you say to Apple.",
                 "a language this Mac can't recognize itself: asked first")
            same(calls(), "", "nothing sent")
            speech.startDictation(true)
            same(calls(), "start ja-JP server", "allowed this once: Apple's servers")
            speech.cancelDictation(); calls()
            speech.startDictation()
            same(take(), "error onDeviceUnavailable: This Mac can't recognize Japanese (Japan) itself. Recognizing it would send what you say to Apple.",
                 "this once only")
            speech.allowServerRecognition = true
            speech.startDictation()
            same(calls(), "start ja-JP server", "allowServerRecognition")
            speech.cancelDictation(); calls()
            speechStandIn.setSupport("xx-XX", "unsupported")
            speech.dictationLocale = "xx-XX"
            speech.startDictation()
            same(take(), "error unsupportedLocale: Speech in xx-XX can't be recognized.", "a language never recognized")
            speechStandIn.setSupport("en-US", "unavailable")
            speech.dictationLocale = ""
            speech.startDictation()
            same(take().split(":")[0], "error unavailable", "recognition not available now")
            speechStandIn.setSupport("en-US", "onDevice")
            speech.allowServerRecognition = false
            same(calls(), "", "nothing started")
        },
        function() {
            speech.pauseSeconds = 0.3
            speech.speak("A long reply", "h1")
            utter()
            speechStandIn.begin(token)
            speech.startDictation()
            same(calls(), "start system onDevice, pauseSpeaking", "reading aloud paused while the microphone is open")
            speech.cancelDictation()
            same(calls(), "cancel, continueSpeaking", "and goes on after")
            speech.startDictation()
            calls()
            speech.speak("Next", "h2")
            speechStandIn.end(token, true)
            same(utter().length, 0, "nothing new said while listening")
            t.pausedFrom = Date.now()
            pause(600)
        },
        function() {
            same(utter().length, 0, "not after a pause either")
            speechStandIn.heardAll("Done")
            same(utter().length, 1, "said once dictation ends")
            same(said[0].text, "Next", "the one waiting")
            speech.stop(); take(); calls()
        },
        function() {
            speech.openPrivacySettings("microphone")
            speech.openPrivacySettings("speechRecognition")
            speech.openPrivacySettings("camera")
            same(calls(), "privacy microphone, privacy speechRecognition", "openPrivacySettings(), for those two only")
            speechStandIn.setAccess("denied", "granted")
            take()
            speech.refreshAccess()
            same(take() + " " + speech.microphoneAccess, "access denied", "refreshAccess()")
            speechStandIn.setAccess("granted", "granted")
            speech.refreshAccess()
        },

        // READ & SPEAK'S SYSTEM VOICE
        function() {
            take(); calls()
            speech.voice = "system"
            same(calls(), "prepare system", "choosing it readies it")
            speech.speak("Hello there", "s1")
            var u = utter()
            same(u.length ? u[0].voice : "none", "system", "said in it")
            speech.stop(); take(); calls()
            speech.speak("Bonjour à tous", "s2")
            u = utter()
            same(u.length ? u[0].voice : "none", "test.fr.amelie", "it speaks the system's language: a French reply in a French voice")
            speech.stop(); take(); calls()
            speech.preview("system")
            u = utter()
            same(u.length ? u[0].text + " / " + u[0].voice : "", "Hello! This is how replies will be read. / system",
                 "its preview, with no sentence of its own")
            speech.stop(); take(); calls()
            speech.voice = ""
            same(calls(), "prepare ", "any voice chosen is handed to the backend to ready")
        },

        // PERSONAL VOICE
        function() {
            same(speech.personalVoiceAccess, "undetermined", "never asked as the app starts")
            take()
            speech.requestPersonalVoiceAccess()
            same(calls(), "requestPersonalVoiceAccess", "asked when wanted")
            speechStandIn.setPersonal("authorized", true)
            same(take() + " " + speech.personalVoiceAccess, "access | voices authorized", "allowed: accessChanged, and the voices read again")
            speechStandIn.addVoice({ id: "test.personal.me", name: "Me", language: "en-US", languageName: "English (United States)",
                                     quality: "default", novelty: false, personal: true })
            take()
            same(speech.voices.filter(function(v) { return v.personal }).map(function(v) { return v.id }).join(" "), "test.personal.me",
                 "a Personal Voice is marked")
            speech.requestPersonalVoiceAccess()
            same(calls(), "", "not asked again once answered")
            speechStandIn.setPersonal("denied", false)
            speech.refreshAccess()
            same(take() + " " + speech.personalVoiceAccess, "access | voices denied", "refused in System Settings: refreshAccess() reads it, and the voices")
            speech.openPrivacySettings("personalVoice")
            same(calls(), "privacy personalVoice", "openPrivacySettings(\"personalVoice\")")
        },
        function() {
            speechStandIn.setPersonal("undetermined", false)
            speechStandIn.setAccess("undetermined", "undetermined")
            speech.refreshAccess(); take(); calls()
            speech.startDictation()
            same(speech.dictationState + " " + calls(), "authorizing requestAccess", "a dictation asks")
            speechStandIn.setPersonal("authorized", true)
            same(speech.dictationState + " " + calls(), "authorizing ", "and still waits once Personal Voice is answered")
            speechStandIn.answer("granted", "granted")
            same(speech.dictationState + " " + calls(), "listening start system onDevice", "then listens, once its own questions are")
            speech.cancelDictation(); take(); calls()
        }
    ]
    property real pausedFrom: 0
}
