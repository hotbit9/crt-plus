// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// An AI tool asks for the person's browser, editor or simulator pane, or for a
// device another AI tool holds: the app's own dialog asks the person, and the
// daemon is told of the ask, for remote clients to show it too, with what the
// dialog says. The first answer, given there or here, is carried out, once, and
// the daemon hears once how the ask ended; so it does when nobody answers and
// when the pane closes. A daemon the app connects to anew is told of the asks
// still waiting; one from before such asks is told of none, the dialog asking
// as ever. The dialog may show over another app's full screen. The AI tools
// here are `cat` under their names. cocoa only, with the stand-in for the
// daemon.
import QtQuick
import "../../app/qml/SimulatorSharing.js" as Sharing
DashboardDriver {
    id: t
    patience: 15000
    readonly property var dialog: app.handoverDialog
    readonly property string dir: probe.env("MOVETAB_DIR")
    readonly property string home: probe.env("HOME")
    readonly property string address: "data:text/html,<title>Login</title>page"
    readonly property string udid: "00000000-0000-0000-0000-0000000000A6"
    readonly property int askPage: 0x10    // BrowserAction's BROWSER_ASK, SIMULATOR_ASK and FILE_ASK
    readonly property int askDevice: 0x17
    readonly property int askFile: 0x2D
    property var s: ({})        // the AI tools' sessions, by name
    property var page
    property var file
    property var device
    property var tools: ({})    // what the stand-in was given of each so far
    property var answers: ({})

    function write(name, value) { probe.run("cat > " + dir + "/" + name + ".part <<'XXX'\n" + JSON.stringify(value) + "\nXXX\nmv " + dir + "/" + name + ".part " + dir + "/" + name + ".json") }
    /// The AI tool of `session` asks for the pane `id`, waiting `ms` for the answer.
    function ask(session, action, id, ms) {
        tools[Object.keys(tools).length + 1] = [session, id, action, { reason: "Check the form" }, ms || 60000]
        write("tools", tools)
    }
    /// The person's answers on a remote client, each [the app's number for the ask, 1 or 0].
    function answerThere(given) {
        for (var one of given) answers[Object.keys(answers).length + 1] = one
        write("answers", answers)
    }
    /// The lines of what the app told the stand-in that start with `word`, without it.
    function said(word) {
        return probe.readFile(dir + "/log").split("\n").filter(function(l) { return l.indexOf(word + " ") === 0 })
               .map(function(l) { return l.slice(word.length + 1) })
    }
    function told() { return said("PANE_ASK").map(function(l) { return JSON.parse(l) }) }
    function connections() { return probe.readFile(dir + "/log").split("\n").filter(function(l) { return l === "HELLO" }).length }
    /// Waits for the `n`th ask told, as the dialog has it up.
    function untilTold(n, what) { until(function() { return told().length === n && dialog.visible && dialog.current !== null }, what) }
    /// The last ask told says what the dialog shows, and these.
    function saysTheSame(want, what) {
        var got = told().pop(), d = dialog.current
        same(JSON.stringify([got.askerAi, got.askerTitle, got.targetTitle, got.reason, got.flags, got.holderAi, got.holderTitle, got.showing]),
             JSON.stringify([d.askerAi, d.askerTitle, d.kind === "share" ? "" : d.targetTitle, d.reason, d.held ? 1 : 0, d.holderAi, d.holderTitle,
                             d.targetUrl || d.targetDevice || d.targetPath]), what + ": as the dialog says it")
        for (var k in want) same(got[k], want[k], what + ": its " + k)
        check(got.noTab && got.command === "" && got.cwd === "" && got.left === 0, "no tab's, and nothing after it")
        check(got.seconds > 0 && got.seconds <= Math.ceil((d.deadline - Date.now()) / 1000) + 2, "the time it has left: " + got.seconds)
    }
    /// How each ask told has ended so far, "<number> <outcome>": 0 allowed, 1 denied, 2 out of time, 3 for another reason.
    function ended() { return said("PANE_ASK_DONE").map(function(l) { return l.replace(/ 0$/, "") }).join() }
    /// The answer to the last request of an AI tool: its status and its result.
    function answered(n) { return said("BROWSER_RESP").length === n ? said("BROWSER_RESP").pop().replace(/^\d+ /, "") : "" }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a pane beside it") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a second tab") },
        function() {
            app.appSettings.aiMaySendToTabs = true   // without it nobody is asked
            s = { lead: sid(leaves(a, 0)[0]), near: sid(leaves(a, 0)[1]) }
            type(leaves(a, 0)[0], "ARGV0=claude cat\n")
            type(leaves(a, 0)[1], "ARGV0=codex cat\n")
            probe.run("printf notes > \"$HOME/notes.md\"")
            leaves(a, 1)[0].split(Qt.Horizontal, { paneKind: "browser", url: address })
            until(function() { return leaves(a, 1).length === 2 && leaves(a, 1)[1].browser && leaves(a, 1)[1].browser.title === "Login" }, "the person's page")
        },
        function() {
            page = leaves(a, 1)[1].browser
            leaves(a, 1)[0].split(Qt.Vertical, { paneKind: "file", path: home + "/notes.md", line: 1 })
            until(function() { return leaves(a, 1).some(function(l) { return !!l.fileView && l.fileView.path !== "" }) }, "their file")
        },
        function() {
            file = leaves(a, 1).filter(function(l) { return !!l.fileView })[0].fileView
            page._owningPane.split(Qt.Vertical, { paneKind: "simulator", udid: udid })
            until(function() { return leaves(a, 1).some(function(l) { return !!l.simulator }) && leaves(a, 0).every(function(l) { return l.terminal.aiRunning }) }, "their device, and two AI tools")
        },

        // ---- the person's page, allowed on a remote client
        function() { device = leaves(a, 1).filter(function(l) { return !!l.simulator })[0].simulator; ask(s.lead, askPage, page.browserId); untilTold(1, "the ask for the page, in the dialog and told") },
        function() {
            saysTheSame({ id: 1, kind: 1, asker: s.lead, askerAi: "Claude Code", targetTitle: "Login", showing: String(page.url), reason: "Check the form", flags: 0 }, "the page")
            same(probe.spacesOf(dialog), 0x40102, "the dialog comes to the Space the person is in, and over any app's full screen")
            check(!dialog.allowArmed, "asked just now")
            answerThere([[99, 1], [1, 1], [1, 0], [1, 1]])
            until(function() { return answered(1) !== "" }, "an answer to the tool")
        },
        function() {
            check(/^0 .*"already":false/.test(answered(1)), "handed over: " + answered(1))
            same(page.openedBy, s.lead, "the page is the tool's")
            check(!dialog.visible, "the dialog is gone")
            pause(500)
        },
        function() {
            same(ended(), "1 0", "told once that it was allowed, whatever else was answered")
            same(said("BROWSER_RESP").length, 1, "carried out once")
            // ---- the same page, which that tool now has, denied on the Mac
            ask(s.near, askPage, page.browserId)
            untilTold(2, "another tool's ask for it")
        },
        function() {
            saysTheSame({ id: 2, kind: 1, asker: s.near, askerAi: "Codex", flags: 1, holderAi: "Claude Code" }, "the page another tool has")
            dialog.answer(false)
            until(function() { return answered(2) !== "" }, "an answer to it")
        },
        function() {
            check(answered(2).indexOf("4 ") === 0, "not handed over: " + answered(2))
            same(ended(), "1 0,2 1", "told it was denied")
            answerThere([[2, 1]])
            pause(500)
        },
        function() {
            same(page.openedBy + " " + said("BROWSER_RESP").length, s.lead + " 2", "an answer after that changes nothing")
            // ---- their file, denied on a remote client
            ask(s.near, askFile, file.fileId)
            untilTold(3, "the ask for the file")
        },
        function() {
            saysTheSame({ id: 3, kind: 3, asker: s.near, targetTitle: "notes.md", showing: home + "/notes.md", flags: 0 }, "the file")
            answerThere([[3, 0]])
            until(function() { return answered(3) !== "" }, "an answer to it")
        },
        function() {
            check(answered(3).indexOf("4 ") === 0 && file.openedBy === "", "still the person's: " + answered(3))
            // ---- the file again, for another tool, and nobody answers
            ask(s.lead, askFile, file.fileId, 2000)
            untilTold(4, "an ask for two seconds")
        },
        function() { until(function() { return answered(4) !== "" }, "an answer to it") },
        function() {
            check(answered(4).indexOf("7 ") === 0, "nobody answered in time: " + answered(4))
            same(ended(), "1 0,2 1,3 1,4 2", "told so")
            // ---- a device's pane, allowed on a remote client
            device.openedBy = s.lead
            ask(s.near, askDevice, device.simulatorId)
            untilTold(5, "the ask for the device's pane")
        },
        function() {
            saysTheSame({ id: 5, kind: 2, asker: s.near, flags: 1, holderAi: "Claude Code" }, "the device's pane")
            answerThere([[5, 1]])
            until(function() { return answered(5) !== "" }, "an answer to it")
        },
        function() {
            check(answered(5).indexOf("0 ") === 0, "handed over: " + answered(5))
            same(device.openedBy, s.near, "the pane is the other tool's")
            // ---- the device, wanted by the one that had it: nobody answers
            Sharing.request(app._simulatorSharing(), s.lead, udid, "iPhone Test", { pane: s.lead, reason: "Check the form" })
            untilTold(6, "the ask to borrow it")
        },
        function() {
            saysTheSame({ id: 6, kind: 4, asker: s.lead, askerAi: "Claude Code", targetTitle: "", showing: "iPhone Test", flags: 1, holderAi: "Codex" }, "the device")
            app._sharing.devices[udid].queue[0].deadline = 0
            until(function() { return ended().split(",").length === 6 }, "its end told")
        },
        function() {
            same(ended().split(",").pop(), "6 2", "nobody answered in time")
            check(!dialog.visible, "the dialog is gone")
            Sharing.giveBack(app._sharing, s.lead, "")
            // ---- the pane closes while the person is asked for it
            ask(s.lead, askDevice, device.simulatorId)
            untilTold(7, "an ask for its pane")
        },
        function() { tabsOf(a).closeSimulatorForAgent(device, function() {}); until(function() { return answered(6) !== "" }, "an answer to it") },
        function() {
            check(answered(6).indexOf("3 ") === 0, "the pane closed: " + answered(6))
            same(ended().split(",").pop(), "7 3", "told it ended for that")
            // ---- the daemon goes while an ask waits, and comes back
            ask(s.lead, askFile, file.fileId)
            untilTold(8, "the ask for the file")
        },
        function() { write("drops", { 1: 1 }); until(function() { return connections() === 2 && told().length === 9 }, "told again, once there is a daemon") },
        function() {
            saysTheSame({ id: 8, kind: 3, asker: s.lead, showing: home + "/notes.md" }, "the same ask")
            answerThere([[8, 1]])
            until(function() { return file.openedBy !== "" }, "allowed on a remote client")
        },
        function() { until(function() { return ended().split(",").length === 8 }, "its end told") },
        function() {
            same(ended().split(",").pop() + " " + file.openedBy, "8 0 " + s.lead, "the file is the tool's")
            // ---- a daemon from before such asks, and the file taken back
            write("drops", { 1: 1, 2: 0 })
            until(function() { return connections() === 3 }, "an older daemon")
        },
        function() {
            file.takeBack()
            ask(s.lead, askFile, file.fileId)
            until(function() { return dialog.visible && dialog.allowArmed }, "the dialog asks")
        },
        function() {
            same(told().length, 9, "the daemon is told of none")
            dialog.answer(true)
            until(function() { return answered(7) !== "" }, "an answer to it")
        },
        function() {
            check(answered(7).indexOf("0 ") === 0 && file.openedBy === s.lead, "handed over: " + answered(7))
            same(ended().split(",").length, 8, "nor of its end")
        }
    ]
}
