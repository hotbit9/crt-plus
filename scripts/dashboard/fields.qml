// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Every field of the app one types or picks text in, reached by the person's
// mouse through the window's view, with the times the Mac gives: a click at
// the text's start puts the caret there, a drag picks what it went over, a
// double click picks a word and a click there a while later puts the caret
// there, and a press held still, then a drag, picks what it went over.
// Settings' fields (Terminal, Web, AI and an AI's page, Remote), the About
// window's license, the Chat View's prompt box and a reply's text, a
// browser pane's address and its start page's: of each place, every one of
// Qt's text items it shows (probe.textKind), none left out. A row for each
// says what each did. A drag over the terminal picks as one over the terminal
// does. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "99999999-8888-4777-8666-555555555555"
    readonly property var w: app.settingsWindow
    readonly property var s: app.appSettings
    readonly property int doubleClick: Qt.styleHints.mouseDoubleClickInterval
    readonly property int heldFor: Qt.styleHints.mousePressAndHoldInterval + 300
    property var ai: null
    property var view: null
    property var f: null
    property var win: null
    property string was: ""
    property var r: ({})
    property var settingsWere: ({})
    property int rowsSaid: 0

    /// Qt's text items under `item` one can type or pick text in: shown and
    /// enabled; all of them, shown or not, with `any`.
    function textsIn(item, any) {
        return all(item, function(i) { return probe.textKind(i) !== "" && (any || (i.visible && i.enabled)) })
    }
    function tabNamed(label) { return w.tabModel.findIndex(function(x) { return x.label === label }) }
    function aiTab() { return all(w.contentItem, function(i) { return i.showAi !== undefined && i.pop !== undefined }, true)[0] }
    function remoteTab() { return all(w.contentItem, function(i) { return i.renamingDeviceId !== undefined && i.shownDevices !== undefined }, true)[0] }
    function license() { return textsIn(app.aboutDialog.contentItem)[0] || null }
    function reply() { return all(view, function(i) { return i.objectName === "repliesBody" && i.visible }, true)[0] || null }
    function browserLeaf() { return leaves(a, 0).filter(function(l) { return !!l.browser })[0] || null }
    /// Its text: two paragraphs where it takes them, a short line where it is
    /// narrow.
    function textFor(field) {
        return field.width < 200 ? "12 34 56"
             : field.lineCount !== undefined ? "alpha beta gamma delta\nepsilon zeta eta theta" : "alpha beta gamma delta"
    }
    /// The second word: a drag from its second letter to its end, a double
    /// click on that letter.
    function from() { return f.text.indexOf(" ") + 2 }
    function to() { return f.text.indexOf(" ", from()) }
    function secondWord() { return f.text.substring(from() - 1, to()) }
    /// In the window: a point 1 right of where the text has position `i`, on
    /// its line.
    function point(i) { var c = f.positionToRectangle(i); return f.mapToItem(null, c.x + 1, c.y + c.height / 2) }
    function result() {
        return f.selectedText === "" ? "caret " + f.cursorPosition
                                     : "picked " + JSON.stringify(f.selectedText) + " " + f.selectionStart + "-" + f.selectionEnd
    }
    /// Each Flickable it is in scrolled so that it shows.
    function bringIntoView(item) {
        for (var p = item.parent; p; p = p.parent) {
            if (p.contentY === undefined || p.contentHeight === undefined || p.contentItem === undefined) continue
            var y = item.mapToItem(p.contentItem, 0, 0).y
            if (y < p.contentY || y + item.height > p.contentY + p.height)
                p.contentY = Math.max(0, Math.min(y - p.height / 3, p.contentHeight - p.height))
        }
    }

    /// The four tries on the field `field()` returns, of window `wn`, named
    /// `name`.
    function tryField(name, wn, field) {
        return [
            function() {
                win = wn; f = field(); r = {}
                if (!check(!!f, name + ": there")) return
                probe.activate(win)
                bringIntoView(f)
                f.forceActiveFocus()
                pause(300)
            },
            function() {
                if (!f) return
                was = f.text
                f.text = textFor(f)
                f.deselect()
                f.cursorPosition = f.text.length
                // The caret at the end: a click it does not reach leaves it
                // there.
                var p = point(0)
                check(p.x > 0 && p.y > 0 && p.x < win.width && p.y < win.height,
                      name + ": in its window, " + probe.textKind(f) + " at " + Math.round(p.x) + "," + Math.round(p.y))
                pause(doubleClick + 200)
            },
            function() { if (!f) return; var p = point(0); probe.clickInView(win, p.x, p.y, false, 0, 1); pause(150) },
            function() { if (!f) return; r.start = result(); pause(doubleClick + 200) },
            function() { if (!f) return; var p = point(from()), q = point(to()); probe.dragInView(win, p.x, p.y, q.x, q.y, 6); pause(150) },
            function() { if (!f) return; r.drag = f.selectedText; f.deselect(); pause(doubleClick + 200) },
            function() { if (!f) return; var p = point(from()); probe.clickInView(win, p.x, p.y, false, 0, 2); pause(150) },
            function() { if (!f) return; r.word = f.selectedText; pause(doubleClick + 200) },
            function() { if (!f) return; var p = point(from()); probe.clickInView(win, p.x, p.y, false, 0, 1); pause(150) },
            function() { if (!f) return; r.after = result(); f.deselect(); pause(doubleClick + 200) },
            function() { if (!f) return; var p = point(from()), q = point(to()); probe.dragInView(win, p.x, p.y, q.x, q.y, 6, heldFor); pause(150) },
            function() {
                if (!f) return
                r.held = f.selectedText
                var want = f.text.substring(from(), to())
                say("      ROW | " + name + " | " + probe.textKind(f) + " | start: " + r.start + " | drag: " + JSON.stringify(r.drag)
                    + " | double: " + JSON.stringify(r.word) + " | later: " + r.after + " | held: " + JSON.stringify(r.held))
                rowsSaid++
                same(r.start, "caret 0", name + ": a click at its start, the caret there")
                same(r.drag, want, name + ": a drag, what it went over")
                same(r.word, secondWord(), name + ": a double click, the word")
                same(r.after, "caret " + from(), name + ": a click there a while later, the caret there")
                same(r.held, want, name + ": held still, then a drag, what it went over")
                f.deselect()
                f.text = was
                f = null
                pause(50)
            }
        ]
    }
    /// The fields of a place, each tried: `count` of them, of `kinds`.
    function tryAll(place, wn, list, names) {
        var steps = [function() {
            var found = list()
            same(found.map(function(i) { return probe.textKind(i) }).join(" "), names.map(function(n) { return n[1] }).join(" "),
                 place + ": its fields, by kind")
            pause(10)
        }]
        names.forEach(function(n, k) {
            steps = steps.concat(tryField(place + ": " + n[0], wn, function() { return list()[k] || null }))
        })
        return steps
    }
    function settingsTab(label) {
        return function() { w.currentTab = tabNamed(label); pause(400) }
    }
    function inSettings() { return textsIn(w.contentItem) }

    steps: [
        function() {
            a = app.windows[0]; a.width = 1400; a.height = 900; probe.activate(a)
            until(function() { return ready(a, 0) }, "the first shell")
        },
        // ---- the terminal: a drag over its second row picks
        function() {
            type(leaves(a, 0)[0], "clear; echo alpha beta gamma delta\n")
            pause(1000)
        },
        function() {
            // Over its mouse area, which hands the terminal what it is given.
            var area = all(leaves(a, 0)[0].terminal, function(i) { return i.correctDistortion !== undefined }, true)[0]
            var p = area.mapToItem(null, area.width * 0.05, area.height * 0.05), q = area.mapToItem(null, area.width * 0.5, area.height * 0.3)
            probe.dragInView(a, p.x, p.y, q.x, q.y, 6)
            pause(300)
        },
        function() {
            // Not said: the shell's prompt has the Mac's names.
            var d = display(leaves(a, 0)[0]), picked = d.selectedText()
            say("      ROW | the terminal | TerminalDisplay | drag: " + picked.length + " characters, \"beta gamma\" among them: " + (picked.indexOf("beta gamma") >= 0))
            check(d.hasSelection() && picked.indexOf("beta gamma") >= 0, "the terminal: a drag picks what it went over")
            pause(10)
        },
        // ---- Settings
        function() {
            settingsWere = { useCustomCommand: s.useCustomCommand, phrases: s.autoAnswerPhrases, rules: s.aiAnswerRules }
            // Customized, its field takes a click.
            s.useCustomCommand = true
            s.autoAnswerPhrases = [{ id: "claude.user.1", text: "A phrase", enabled: false }]
            s.aiAnswerRules = [{ id: "claude.user.2", question: "A question", answer: "Yes", enabled: false },
                               { id: "any.user.3", question: "Any question", answer: "No", enabled: false }]
            w.width = 900; w.height = 760
            w.show()
            until(function() { return w.visible }, "Settings shown")
        },
        settingsTab("Terminal")
    ].concat(
        tryAll("Settings > Terminal", w, inSettings, [["Minimum columns", "TextField"], ["Custom command", "TextField"],
               ["Local editor", "TextField"], ["Remote editor", "TextField"], ["Prompt characters", "TextField"]]),
        [settingsTab("Web")],
        tryAll("Settings > Web", w, inSettings, [["Home Page", "TextField"]]),
        [settingsTab("AI")],
        tryAll("Settings > AI", w, inSettings, [["Attention characters", "TextField"], ["Setup command", "TextField"]]),
        [function() { aiTab().showAi({ prefix: "claude", name: "Claude Code" }); pause(600) }],
        tryAll("Settings > AI > Claude Code", w, inSettings, [["Trigger phrase", "TextField"], ["Rule's question", "TextField"],
               ["Rule's answer", "TextField"], ["Any AI rule's question", "TextField"], ["Any AI rule's answer", "TextField"]]),
        [
            function() { aiTab().pop(); pause(400) },
            settingsTab("Remote"),
            function() {
                // A device paired, its name being edited; and the port, shown
                // as with Remote Access on, which this test does not turn on.
                var tab = remoteTab()
                tab.shownDevices = [{ deviceId: "fields-1", deviceName: "A Device", ownName: "A Device", connected: false }]
                tab.renamingDeviceId = "fields-1"
                pause(300)
            },
            function() {
                textsIn(remoteTab(), true).forEach(function(i) {
                    for (var p = i; p && p !== remoteTab(); p = p.parent) if (!p.visible) p.visible = true
                })
                pause(300)
            }
        ],
        tryAll("Settings > Remote", w, function() { return textsIn(remoteTab()) }, [["TCP Port", "TextField"], ["Device name", "TextField"]]),
        [
            function() {
                remoteTab().renamingDeviceId = ""
                w.close()
                s.useCustomCommand = settingsWere.useCustomCommand
                s.autoAnswerPhrases = settingsWere.phrases
                s.aiAnswerRules = settingsWere.rules
                // ---- About
                app.aboutDialog.show()
                until(function() { return app.aboutDialog.visible }, "About shown")
            },
            function() {
                all(app.aboutDialog.contentItem, function(i) { return i.state !== undefined && i.sourceComponent !== undefined }, true)[0].state = "License"
                pause(400)
            }
        ],
        tryAll("About > License", app.aboutDialog, function() { return textsIn(app.aboutDialog.contentItem) }, [["License", "TextArea"]]),
        [
            function() {
                app.aboutDialog.close()
                // ---- the Chat View
                ai = leaves(a, 0)[0]
                probe.activate(a)
                type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 300\n")
                until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
            },
            function() {
                probe.reduceMotion(true)
                ai.terminal.repliesOnly = true
                until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
            },
            function() {
                view._put({ at: 1000, replyAt: 1001, mine: false, sender: "", text: "A reply, its text to pick.", woken: false, ended: true,
                            fresh: false, command: false, output: "", when: Date.now() })
                until(function() { return !!reply() }, "a reply")
            }
        ],
        tryAll("Chat View", a, function() { return [view.promptBox, reply()].filter(function(i) { return !!i }) },
               [["Prompt box", "TextArea"], ["A reply's text", "TextEdit"]]),
        [
            function() {
                same(textsIn(view).filter(function(i) { return i !== view.promptBox && i.objectName !== "repliesBody" }).length, 0,
                     "Chat View: no field but the box and the replies' text")
                ai.terminal.repliesOnly = false
                until(function() { return !ai.terminal.repliesView || ai.terminal.repliesView.opacity === 0 }, "the terminal again")
            },
            function() {
                // ---- a browser pane, its start page
                leaves(a, 0)[0].split(Qt.Horizontal, { paneKind: "browser" })
                until(function() { return !!browserLeaf() && browserLeaf().browser.startPageShown }, "a browser pane, its start page")
            },
            function() { pause(800) }
        ],
        tryAll("Browser pane", a, function() { return textsIn(browserLeaf()) }, [["Address", "TextInput"], ["Start page's field", "TextInput"]]),
        [
            function() { same(rowsSaid, 20, "every field tried") }
        ]
    )
}
