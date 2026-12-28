// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A prompt Claude Code gives back: Escape before anything of its model's is
// written for it puts it back into the tool's own prompt and writes nothing
// (ai-standin.zsh's "ponder", taken for Claude Code). In a pane's Chat View
// its card goes, Now with it, and the prompt comes into the box, out of the
// tool's; and the Dashboard's last prompt is the one before. Sent again, it
// has one card; changed first, the card of what was sent; let go, no card,
// also once another prompt goes. Given back while the terminal is in front,
// the view opened after has neither the card nor the prompt in the tool's
// own. Given back while an agent of the tool's works in the background, its
// title still saying it works: the same, Now not in sight, the agent in the
// caption. Escape once the tool has written something for the turn stops it,
// and the card stays; a prompt given back after it, the Dashboard's details
// of the pane have that turn's, and no Now. With no daemon. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "7a7a7a7a-1111-4222-8333-555555555555"
    property var ai: null
    property var dashboardTurns: ({})
    property int asked: 9000
    property int request: 0

    function chatView(on) { ai.terminal.repliesOnly = on }
    function viewIn() { view = ai.terminal.repliesView; return !!view && view.shown && view.opacity === 1 }
    function viewOut() { return !ai.terminal.repliesView }
    function transcript() { return probe.run("cat ~/.claude/projects/-standin/" + aiId + ".jsonl") }
    /// The person's prompts in the transcript, as written.
    function written() {
        return transcript().split("\n").filter(function(l) { return l.indexOf('"kind":"human"') >= 0 }).map(function(l) {
            return JSON.parse(l).message.content
        })
    }
    function stops() { return transcript().split("[Request interrupted by user]").length - 1 }
    /// The cards of the transcript's prompt `text` in the view (not those of
    /// prompts sent from the box, on their way).
    function cards(text) {
        return all(view, function(i) { return i.objectName === "repliesYou" && i.visible && i.at >= 0 && i.text === text }).length
    }
    /// Those and the cards of the prompts on their way.
    function shown(text) {
        return all(view, function(i) { return i.objectName === "repliesYou" && i.visible && i.text === text }).length
    }
    property int most: 0
    property real sentAt: 0
    /// The tool's own prompt as drawn, from its mark to the rule under it.
    function toolPrompt() {
        var screen = ai.terminal.styledScreen(), rows = [], r = screen.lines.length - 1
        while (r > 0 && !/^❯/.test(screen.lines[r])) r--
        for (; r < screen.lines.length && !/^─{20,}/.test(screen.lines[r]); r++) {
            var line = screen.lines[r], style = screen.styles[r], plain = ""
            for (var i = 0; i < line.length; i++)
                if (((style.charCodeAt(i) - 48) & 1) === 0) plain += line[i]
            rows.push(plain)
        }
        return rows.join("⏎").replace(/\s+$/, "")
    }
    function working() { return ai.terminal.aiState === "working" }
    /// The Dashboard's details of the card picked, by part (as details.qml's).
    function talk() {
        return JSON.parse(inPage("const t = document.getElementById('talk'), last = s => { const e = t.querySelector(s); return e ? e.lastChild.textContent : '' };"
                                 + "return JSON.stringify({ heads: [...t.querySelectorAll('h4')].map(e => e.textContent), prompt: last('.say.you'),"
                                 + "answer: last('.say.ai'), now: t.querySelector('.now') ? t.querySelector('.now').textContent : '' })"))
    }
    function pressEscape() {
        view.promptBox.forceActiveFocus()
        probe.press(a, "\u001b", "\u001b", 53, 0)
    }
    function send(text) {
        view.promptBox.text = text
        view.send()
    }
    /// The Dashboard's read of the last turn (readTurn).
    function readDashboard() {
        asked++
        request = asked
        aiSessions.readTurn(request, "claude", aiId, "")
        until(function() { return dashboardTurns[request] !== undefined }, "the Dashboard's read")
    }
    Connections {
        target: aiSessions
        function onTurnRead(requestId, turn) { if (requestId > 9000) { var all = t.dashboardTurns; all[requestId] = turn; t.dashboardTurns = all } }
    }
    function measure(when) {
        say("      " + when + ": aiState " + ai.terminal.aiState + ", _works " + view._works + ", _onItsWay " + view._onItsWay
            + ", nowShown " + view.nowShown + ", Now \"" + view._nowWords + "\", box \"" + view.promptBox.text + "\", tool's \"" + toolPrompt() + "\"")
    }
    /// `text` sent from the box, its card read while it works, nothing
    /// written for it yet; then Escape: the prompt given back.
    function givenBack(text) {
        return [
            function() {
                patience = 20000
                until(function() { return !working() && view.promptBox.text === "" && !view.nowShown && Date.now() - view._interruptedAt > 1600 },
                      "at rest before " + text)
            },
            function() {
                send(text)
                until(function() { return cards(text) === 1 && view.nowShown && working() }, text + ": its card read, Now shown")
            },
            function() { measure(text + " at work"); pressEscape() },
            function() {
                patience = 8000
                until(function() { return /^❯ /.test(toolPrompt()) || view.promptBox.text !== "" }, text + ": given back")
            },
            function() { pause(2500) },
            function() {
                measure(text + " given back")
                same(cards(text), 0, text + ": given back, its card gone")
                check(!view.nowShown, text + ": Now gone")
                same(view.promptBox.text, text, text + ": in the box")
                same(toolPrompt(), "❯", text + ": out of the tool's prompt")
            }
        ]
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1100; a.height = 640; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 5000 0 pictures composer\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            chatView(true)
            until(viewIn, "its Chat View")
        },
        function() {
            send("quick start")
            patience = 20000
            until(function() { return cards("quick start") === 1 && /Answer 1: quick start/.test(ai.terminal.recentText(40)) && !working() },
                  "a turn answered")
        }
    ].concat(givenBack("ponder one"), [
        function() { readDashboard() },
        function() {
            same(JSON.stringify([dashboardTurns[request].prompt, dashboardTurns[request].answer]), JSON.stringify(["quick start", "Answer 1: quick start"]),
                 "ponder one given back: the Dashboard's last prompt the one before, and its answer")
            same(written().filter(function(p) { return p === "ponder one" }).length, 1, "ponder one: written once, nothing more")
            same(stops(), 0, "nothing written of a stop")
            // ---- sent again
            most = 0
            sentAt = Date.now()
            // From where it is (in the box, checked above; else, as without
            // the box's taking it, the tool's own prompt).
            if (view.promptBox.text !== "")
                view.send()
            else
                ai.terminal.sendKeys("\r")
            until(function() {
                most = Math.max(most, shown("ponder one"))
                return cards("ponder one") === 1 && written().filter(function(p) { return p === "ponder one" }).length === 2
            }, "ponder one sent again, its card read")
        },
        function() {
            say("      sent again: its card read after " + (Date.now() - sentAt) + " ms")
            var t0 = Date.now()
            until(function() { most = Math.max(most, shown("ponder one")); return Date.now() - t0 >= 2500 }, "a while after")
        },
        function() {
            same(most, 1, "sent again: one card all along")
            same(cards("ponder one"), 1, "sent again: one card")
            check(view.nowShown, "sent again: Now shown")
            patience = 20000
            until(function() { return /Answer \d+: ponder one/.test(ai.terminal.recentText(40)) && !working() }, "ponder one answered")
        },
        function() { pause(2500) },
        function() { same(cards("ponder one"), 1, "answered: one card") }
    ], givenBack("ponder two"), [
        // ---- changed, then sent
        function() {
            send("ponder two, changed")
            until(function() { return cards("ponder two, changed") === 1 }, "the changed prompt's card")
        },
        function() { pause(2500) },
        function() {
            same(cards("ponder two"), 0, "changed: no card of the prompt given back")
            same(cards("ponder two, changed"), 1, "changed: one card, of what was sent")
            patience = 20000
            until(function() { return /Answer \d+: ponder two, changed/.test(ai.terminal.recentText(40)) && !working() }, "the changed prompt answered")
        }
    ], givenBack("ponder three"), [
        // ---- let go: the box emptied
        function() { view.promptBox.text = ""; pause(4500) },
        function() {
            same(cards("ponder three"), 0, "let go: no card")
            readDashboard()
        },
        function() {
            same(dashboardTurns[request].prompt, "ponder two, changed", "let go: the Dashboard's last prompt the one before")
            send("quick after")
            patience = 20000
            until(function() { return cards("quick after") === 1 && /Answer \d+: quick after/.test(ai.terminal.recentText(40)) && !working() },
                  "another prompt answered")
        },
        function() { pause(2500) },
        function() {
            same(cards("ponder three"), 0, "let go, another prompt sent: still no card")
            probe.run("printf '%s\\n\\n%s\\n%s' '  ⏵⏵ auto mode on (shift+tab to cycle) · ↓ to manage' '  ⏺ main' "
                      + "'  ◯ general-purpose  Sleeping                    0s · ↓ 1.2k tokens' > ~/.claude/standin-" + aiId + ".footer")
        }
    ], givenBack("ponder busy"), [
        function() {
            same(ai.terminal.aiState, "working", "ponder busy: given back, the tool's title still says it works")
            // Read every 2 s.
            until(function() { return view.caption.work !== "" }, "ponder busy: its agent in the caption")
        },
        function() {
            probe.run("rm -f ~/.claude/standin-" + aiId + ".footer")
            view.promptBox.text = ""
        },
        // ---- given back with the terminal in front: the view opened after
        function() {
            send("ponder four")
            until(function() { return cards("ponder four") === 1 && working() }, "ponder four: its card read")
        },
        function() { chatView(false); until(viewOut, "the terminal") },
        function() {
            ai.terminal.sendKeys("\u001b")
            patience = 8000
            until(function() { return toolPrompt() === "❯ ponder four" && !working() }, "ponder four given back in the terminal")
        },
        function() { pause(1000) },
        function() { chatView(true); until(viewIn, "the Chat View again") },
        function() { pause(3000) },
        function() {
            measure("ponder four, the view opened after")
            same(cards("ponder four"), 0, "given back in the terminal: no card in the view opened after")
            same(view.promptBox.text, "ponder four", "the prompt in the box")
            same(toolPrompt(), "❯", "out of the tool's prompt")
            check(!view.nowShown, "Now gone")
            view.promptBox.text = ""
        },
        // ---- Escape once something is written for the turn: stopped, the card kept
        function() {
            patience = 20000
            until(function() { return !working() && Date.now() - view._interruptedAt > 1600 }, "at rest before task one")
        },
        function() {
            send("task one")
            until(function() { return cards("task one") === 1 && view._note !== "" }, "task one: its card, a step of it read")
        },
        function() { pressEscape(); patience = 8000; until(function() { return stops() === 1 }, "task one stopped") },
        function() { pause(3000) },
        function() {
            measure("task one stopped")
            same(cards("task one"), 1, "stopped after something was written: the card kept")
            same(view.promptBox.text, "", "nothing in the box")
            check(!view.nowShown, "Now gone")
        }
    ], givenBack("ponder five"), [
        // ---- the Dashboard, a prompt given back
        function() {
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && inPage("return " + cardOfPane(ai) + " ? 1 : 0") === "1" }, "the Dashboard")
        },
        function() { pause(400) },
        function() {
            click(cardOfPane(ai))
            until(function() { return talk().prompt !== "" }, "the pane's details")
        },
        function() { pause(2500) },
        function() {
            var details = talk()
            say("      the Dashboard's details: " + JSON.stringify(details))
            same(details.prompt, "task one", "the Dashboard: the last prompt the one before the prompt given back")
            same(details.now, "", "the Dashboard: no Now")
        }
    ])
}
