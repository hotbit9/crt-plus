// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What an AI tool is told of its tab's layout, where a pane it opens goes, and
// what its pane being the tab's Orchestrator lets it do and not do, with the
// daemon itself (WITH_DAEMON) and the crtplus helper run in the tool's own pane,
// so that who asks, and whose each pane is, is worked out as it is for a real one.
// Two launches: what a pane is to its tool stays as it is over a relaunch.
// cocoa only (it opens web pages).
import QtQuick
Driver {
    id: t
    patience: 20000
    property var a
    readonly property string dir: probe.env("MOVETAB_DIR")
    readonly property string home: probe.env("HOME")
    property int asked: 0
    readonly property string file: dir + "/launch" + probe.env("MOVETAB_LAUNCH") + "-" + asked   // what it was asked and said last
    property var s: ({})        // sessions by name; the second launch has them from the first
    property var before: null   // what an open is not to change

    /// The pane that runs session `id`.
    function leafOf(id) { return app.dashboardLeaf(id).leaf }
    /// Run `line` in the shell of session `id`; answer() is what it writes to $OUT.
    function runIn(id, line, what) {
        asked++
        type(leafOf(id), "OUT='" + file + "' && " + line + "\n")
        until(function() { return answer() !== "" }, "an answer to " + what)
    }
    /// Ask `tool` of the helper there.
    function ask(id, tool, args) {
        var given = dir + "/args"
        probe.run("printf %s '" + JSON.stringify(args) + "' > '" + given + "'")
        runIn(id, "python3 -I '" + probe.env("MOVETAB_HERE") + "/ask.py' '" + probe.env("MOVETAB_HELPER") + "' '" + dir
                  + "' \"$OUT\" " + tool + " \"$(cat '" + given + "')\" > \"$OUT.said\" 2>&1", tool)
    }
    /// The same, the person allowing what it asks for.
    function askAllowed(id, tool, args) {
        ask(id, tool, args)
        until(function() {
            if (app.handoverDialog.allowArmed) app.handoverDialog.answer(true)
            return answer() !== ""
        }, "an answer to " + tool)
    }
    /// What crtplus hook gives a Claude Code there to read with a prompt: the notice of the
    /// message CRT Plus sends with a mark, and what the mark says. A shell named claude runs
    /// it, as Claude Code would, and its Stop after it.
    function promptSent(id) {
        var one = "echo \"{\\\"hook_event_name\\\":\\\"$event\\\"}\" | CRT_SESSIOND_SOCKET_DIR=\"$1\" \"$2\" hook"
        runIn(id, "(exec -a claude /bin/bash -c 'for event in UserPromptSubmit Stop; do " + one + "; done; echo end' claude '" + dir + "' '"
                  + probe.env("MOVETAB_HELPER") + "') > \"$OUT.part\"; mv \"$OUT.part\" \"$OUT\"", "a prompt's hook")
    }
    readonly property string roleSaid: "[CRT Plus] You, not your subagents, are this tab's Orchestrator"
    function answer() { return probe.readFile(file) }
    function answered(want, what) {
        var text = answer(), there = text.indexOf(want) >= 0
        return check(there, what + (there ? "" : ": " + (text || probe.readFile(file + ".said")) + " / " + want))
    }
    /// The line of the last answer that starts with `start`.
    function line(start) { return answer().split("\n").filter(function(l) { return l.trim().indexOf(start) === 0 })[0] || "" }
    /// How the tab is split, by the kind of each pane.
    function shape(row) {
        function walk(p) {
            if (p.isLeaf) return p.isBrowser ? "web" : p.isFile ? "file" : p.isSimulator ? "device" : "term"
            return "(" + walk(p.child1) + (p.splitOrientation === Qt.Horizontal ? " | " : " / ") + walk(p.child2) + ")"
        }
        return walk(root(a, row))
    }
    /// Its columns and rows, as list_tabs says them: a pane may show fewer columns than its terminal has.
    function size(leaf) {
        var grid = leaf.terminal.grid(), all = grid.columns, seen = grid.inView
        return all + "x" + grid.rows + (seen < all ? " (" + seen + " columns in view)" : "")
    }
    function sids(row) { return leaves(a, row).map(sid) }
    /// Every shell of the tab at `row` is one the daemon keeps, with its id.
    function live(row) { return leaves(a, row).length > 0 && leaves(a, row).every(function(l) { return !l.terminal || sid(l) !== "" }) }

    /// Ask for a pane with `tool`, the tab at `row` and the focus kept to compare.
    function open(id, tool, args) {
        var row = rows(a).indexOf(a.tabIdOfSession(id))
        before = { row: row, sids: sids(row), focused: sid(root(a, row).focusedLeaf()), keyboard: a.activeFocusItem }
        ask(id, tool, args)
    }
    /// It is there, split so, called `name` in s, and the person's focus where it was.
    function opened(said, wanted, what, name) {
        answered("OK " + said, what)
        same(shape(before.row), wanted, what + ": the split")
        same(sid(root(a, before.row).focusedLeaf()), before.focused, what + ": the focused pane")
        check(a.activeFocusItem === before.keyboard, what + ": the keyboard's place")
        if (name) s[name] = sids(before.row).filter(function(id) { return id && before.sids.indexOf(id) < 0 })[0]
    }
    function notOpened(want, what) {
        answered("REFUSED ", what)
        answered(want, what + ", said why")
        same(leaves(a, before.row).length, before.sids.length, what + ": no pane more")
    }
    function pane(id) { return { tab_id: a.tabIdOfSession(id), pane_id: id } }
    readonly property string ownOnly: "may close only panes it opened itself"

    // --- A pane of each kind, and a tab with a shell and one without, that s.ai opened ---
    property var k: ({})        // their ids, by the names in `kinds`
    property var had: []
    readonly property var kinds: [
        { name: "pane", tool: "close_pane", args: function() { return pane(k.pane) } },
        { name: "tab", tool: "close_tab", args: function() { return { tab_id: tabOf(k.tab) } } },
        { name: "page", tool: "close_browser_pane", args: function() { return { browser: k.page } } },
        { name: "file", tool: "close_file_pane", args: function() { return { file: k.file } } },
        { name: "file tab", tool: "close_tab", args: function() { return { tab_id: tabOf(k["file tab"]) } } },
        { name: "device", tool: "close_simulator_pane", args: function() { return { simulator: k.device } } }
    ]
    readonly property string noClose: "the person can turn"    // on the switch: the daemon's words and the app's
    function idOf(l) { return l.isBrowser ? l.browser.browserId : l.isFile ? l.fileView.fileId : l.isSimulator ? l.simulator.simulatorId : sid(l) }
    function everyPane() { return rows(a).reduce(function(all, tab, row) { return all.concat(leaves(a, row)) }, []) }
    function everyId() { return everyPane().map(idOf) }
    function paneOf(id) { return everyPane().filter(function(l) { return idOf(l) === id })[0] }
    function there(id) { return !!paneOf(id) }
    function tabOf(id) { return rows(a).filter(function(tab, row) { return leaves(a, row).some(function(l) { return idOf(l) === id }) })[0] }
    function files() { return [k.file, k["file tab"]].map(function(id) { return paneOf(id).fileView }) }
    /// Steps that have s.ai open these.
    function opens(names) {
        var ways = {
            "pane": function() { ask(s.ai, "open_pane", Object.assign({ direction: "right" }, pane(s.two))) },
            "tab": function() { ask(s.ai, "open_tab", {}) },
            "page": function() { ask(s.ai, "open_browser_pane", { url: "about:blank", direction: "right" }) },
            "file": function() { ask(s.ai, "open_file_pane", Object.assign({ path: home + "/notes.txt", direction: "right" }, pane(s.three))) },
            "file tab": function() { ask(s.ai, "open_file_pane", { path: home + "/notes.txt", new_tab: true }) },
            // As open_simulator_pane does once it has found the device, of which there is none here.
            "device": function() { a.openSimulatorForAgent(s.three, "down", "00000000-0000-0000-0000-0000000000A2", s.ai, 90, function(outcome) { same(outcome, "ok", "a device") }) }
        }
        return names.reduce(function(steps, name) {
            return steps.concat([
                function() { had = everyId(); ways[name]() },
                function() {
                    var fresh = everyId().filter(function(id) { return had.indexOf(id) < 0 })
                    if (name !== "device") answered("OK ", "it opens a " + name)
                    if (same(fresh.length, 1, "one pane more")) k[name] = fresh[0]
                    pause(300)
                }
            ])
        }, [])
    }
    /// Steps that have s.ai close each of them: all go, or with `refused` all stay and it is told that.
    function closes(refused, what) {
        return kinds.reduce(function(steps, kind) {
            return steps.concat([
                function() { ask(s.ai, kind.tool, kind.args()) },
                function() {
                    answered(refused ? "REFUSED " : "OK ", what + ": the " + kind.name)
                    if (!refused) return until(function() { return !there(k[kind.name]) }, "the " + kind.name + " is gone")
                    answered(refused, "said why")
                    check(there(k[kind.name]), "it is still there")
                }
            ])
        }, [])
    }
    /// The close of `kind` asked for while a tab is being added, change() before it can be carried out.
    function closesLate(kind, change, refused, what) {
        var its = kinds.filter(function(x) { return x.name === kind })[0]
        return [
            function() { tabsOf(a)._appending = true; ask(s.ai, its.tool, its.args()); until(function() { return tabsOf(a)._afterAppend.length > 0 }, "a close that waits") },
            function() {
                change()
                tabsOf(a)._appending = false
                tabsOf(a)._runAfterAppend()
                until(function() { return answer() !== "" }, "an answer to it")
            },
            function() { answered("REFUSED ", what); answered(refused, "said why"); check(there(k[kind]), "it is still there") }
        ]
    }
    function mark(by) { tabsOf(a).setOrchestrator(leafOf(s.ai), by) }

    steps: probe.env("MOVETAB_LAUNCH") === "2" ? later : first
    property var first: [
        function() { a = app.windows[0]; probe.activate(a); a.width = 2000; a.height = 1200; until(function() { return live(0) }, "the first shell") },

        // --- list_tabs: how a tab is laid out ---
        function() { s.person = sids(0)[0]; ask(s.person, "list_tabs", {}) },
        function() {
            answered("Tab 1 (this tab): \"", "a tab of one terminal")
            check(line("Tab 1").indexOf(" -- " + size(leaves(a, 0)[0]) + " -- ") > 0 && line("Tab 1").indexOf("%") < 0,
                  "with its size alone: " + line("Tab 1"))
            root(a, 0).split(Qt.Horizontal)
            until(function() { return leaves(a, 0).length === 2 && live(0) }, "a split tab")
        },
        function() {
            leaves(a, 0)[1].split(Qt.Vertical, { paneKind: "browser", url: "about:blank" })
            until(function() { return leaves(a, 0).length === 3 && leaves(a, 0)[2].isBrowser }, "a web page below")
        },
        function() { pause(600) },
        function() { ask(s.person, "list_tabs", {}) },
        function() {
            var l = leaves(a, 0)
            check(line("Tab 1").indexOf("split into 3 panes, laid out 1 | (2 / 3)") > 0, "how it is split: " + line("Tab 1"))
            check(line("Pane 1").indexOf("(this pane)") > 0 && line("Pane 1").indexOf(" -- " + size(l[0]) + ", 50%x100% -- ") > 0, "its own pane: " + line("Pane 1"))
            check(line("Pane 2").indexOf(" -- " + size(l[1]) + ", 50%x50% -- ") > 0, "the one beside it: " + line("Pane 2"))
            check(/^Pane 3, browser.* -- 50%x50% -- the person's$/.test(line("Pane 3").trim()), "the web page: " + line("Pane 3"))
            s.page = l[2].browser.browserId
            // Its pane takes a size it does not tell, as one in Chat View does.
            s.told = l[0].terminal.terminalSize.width     // the lines
            l[0].terminal.sessionSizeActive = false
            a.height = 800
            until(function() { return l[0].terminal.grid().rows < s.told }, "a size not told")
        },
        function() { ask(s.person, "list_tabs", {}) },
        function() {
            var l = leaves(a, 0)[0]
            same(l.terminal.terminalSize.width, s.told, "the size told is the one before")
            check(l.terminal.grid().inView > 1 && line("Pane 1").indexOf(" -- " + size(l) + ", 50%x100% -- ") > 0, "list_tabs says the one it has: " + line("Pane 1"))
            l.terminal.sessionSizeActive = true
            a.height = 1200
            until(function() { return l.terminal.terminalSize.width === s.told }, "its first size again")
        },

        // --- A pane that names no place ---
        // The tool's is too low to split, and the larger one is the person's.
        function() { open(sids(0)[1], "open_pane", {}) },
        function() { notOpened("no pane you may split in this tab is large enough", "beside the person's panes") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && live(1) }, "the tool's tab") },
        function() { pause(300) },
        function() { s.ai = sids(1)[0]; open(s.ai, "open_pane", {}) },
        function() { opened("Opened a pane in your tab.", "(term | term)", "a tab's only pane", "one"); pause(300) },
        function() { open(s.ai, "open_pane", {}) },
        function() { opened("Opened a pane in your tab.", "(term | (term / term))", "its own pane left whole", "two"); pause(300) },
        function() { open(s.ai, "open_browser_pane", { url: "about:blank" }) },
        function() { opened("{\"browser\":\"", "((term / web) | (term / term))", "a web page, four in a grid"); pause(300) },
        function() { s.web = leaves(a, 1)[1].browser.browserId; open(s.ai, "open_pane", {}) },
        function() { notOpened("no pane you may split in this tab is large enough", "a fifth") },
        function() { open(s.ai, "open_browser_pane", { url: "about:blank" }) },
        function() { notOpened("no pane you may split in this tab is large enough", "nor a web page") },
        // A place it names is taken all the same.
        function() { open(s.ai, "open_pane", Object.assign({ direction: "right" }, pane(s.one))) },
        function() { opened("Opened a pane to the right of that pane.", "((term / web) | ((term | term) / term))", "a pane and a side named", "three"); pause(300) },
        function() { open(s.ai, "open_pane", pane(s.two)) },
        function() { opened("Opened a pane beside that pane.", "((term / web) | ((term | term) / (term | term)))", "a pane named", "four") },

        // --- The Orchestrator's mark, set by the AI tool ---
        function() { promptSent(s.ai) },
        function() { same(answer().trim(), "end", "a prompt in a pane that is not marked: nothing is said"); app.appSettings.orchestratorPaneLimit = 5; ask(s.ai, "orchestrator_rules", {}) },
        function() {
            answered("OK Your pane is not its tab's Orchestrator", "no rules for a pane that is not marked")
            check(!app.orchestratorAtLimit(s.ai), "the limit is for an Orchestrator alone")
            ask(s.ai, "set_orchestrator", {})
        },
        function() {
            answered("OK Your pane is its tab's Orchestrator now.", "marked by itself")
            same(leafOf(s.ai).orchestratorSetBy, "ai", "as an AI tool's doing")
            ask(s.ai, "orchestrator_rules", {})
        },
        function() { answered("DELEGATE EVERY TASK", "its rules"); ask(s.ai, "list_tabs", {}) },
        function() {
            check(line("Pane 1").indexOf("Orchestrator") < 0 && answer().split("Orchestrator").length === 2, "list_tabs marks one pane")
            check(answer().split("\n").filter(function(l) { return l.indexOf("Orchestrator") > 0 })[0].indexOf("(this pane)") > 0, "its own")
            promptSent(s.ai)
        },
        function() { answered(roleSaid, "a prompt in the pane it marked says so"); promptSent(s.two) },
        function() { same(answer().trim(), "end", "and one in another pane of its tab does not"); ask(s.ai, "set_orchestrator", pane(s.one)) },
        function() { answered("REFUSED no AI tool runs in that pane", "not a pane without an AI tool"); ask(s.ai, "set_orchestrator", pane(s.person)) },
        function() { answered("REFUSED that pane is the person's", "nor one of the person's") },

        // --- The limit of open panes ---
        function() { pause(10000) },   // the daemon passes on 8 opens in 10 s
        function() { open(s.ai, "open_pane", Object.assign({ direction: "down" }, pane(s.one))) },
        function() { notOpened("as many panes you opened are open as Settings > AI allows", "a sixth pane of five") },
        function() { open(s.ai, "open_browser_pane", Object.assign({ url: "about:blank", direction: "down" }, pane(s.one))) },
        function() { notOpened("as many panes you opened are open as Settings > AI allows, 5", "nor a web page") },
        function() { probe.run("printf one > '" + home + "/notes.txt'"); open(s.ai, "open_file_pane", { path: home + "/notes.txt", new_tab: true }) },
        function() { notOpened("as many panes you opened are open as Settings > AI allows, 5", "nor a file in a tab"); open(s.ai, "open_tab", {}) },
        function() { notOpened("as many panes you opened are open as Settings > AI allows", "nor a tab"); same(a.tabCount, 2, "no tab more"); app.appSettings.orchestratorPaneLimit = 6; ask(s.ai, "open_tab", {}) },
        function() { answered("OK ", "a tab, once the limit is higher"); s.tab = sids(2)[0]; check(app.orchestratorAtLimit(s.ai), "which counts"); app.appSettings.orchestratorPaneLimit = 0; check(!app.orchestratorAtLimit(s.ai), "no limit at 0") },

        // --- What an Orchestrator may close ---
        function() { ask(s.ai, "close_pane", pane(s.four)) },
        function() {
            answered("REFUSED ", "nothing while Settings > AI lets no AI tool close")
            same(leaves(a, 1).length, 6, "it is still there")
            app.appSettings.aiMayCloseTabs = app.appSettings.aiMayCloseAnyTab = true
            pause(300)
        },
        function() { ask(s.ai, "close_pane", pane(s.four)) },
        function() { answered("OK ", "a pane it opened"); until(function() { return leaves(a, 1).length === 5 }, "it is gone") },
        function() { ask(s.ai, "close_tab", { tab_id: a.tabIdOfSession(s.tab) }) },
        function() { answered("OK ", "a tab it opened"); until(function() { return a.tabCount === 2 }, "it is gone") },
        function() { ask(s.ai, "close_pane", pane(sids(0)[1])) },
        function() { answered("REFUSED ", "not the person's pane, though AI tools may close any"); answered(ownOnly, "said why"); ask(s.ai, "close_tab", { tab_id: a.tabIdOfSession(s.person) }) },
        function() { answered("REFUSED ", "nor their tab"); answered(ownOnly, "said why"); ask(s.ai, "close_browser_pane", { browser: s.page }) },
        function() { answered("REFUSED ", "nor their web page"); answered(ownOnly, "said why"); same(shape(0), "(term | (term / web))", "all still there") },
        // One it opened, taken back and handed over by the person.
        function() { sessionManager.takeBackTab(s.three); until(function() { return !sessionManager.handoverOwners[s.three] }, "a pane taken back") },
        function() { app.appSettings.aiMaySendToTabs = true; pause(300) },   // without it nobody is asked
        function() { askAllowed(s.ai, "ask_for_pane", Object.assign({ reason: "a test" }, pane(s.three))) },
        function() { answered("OK ", "handed over to it"); same(sessionManager.handoverOwners[s.three], s.ai, "it holds it"); ask(s.ai, "close_pane", pane(s.three)) },
        function() { answered("REFUSED ", "a pane handed over is not one it opened"); answered(ownOnly, "said why"); askAllowed(s.ai, "ask_for_browser_pane", { browser: s.page, reason: "a test" }) },
        function() { answered("OK ", "the person's web page handed over"); same(leaves(a, 0)[2].browser.openedBy, s.ai, "it holds it"); ask(s.ai, "close_browser_pane", { browser: s.page }) },
        function() { answered("REFUSED ", "nor is that page"); answered(ownOnly, "said why") },
        // One moved to a tab of its own is still its.
        function() { tabsOf(a).detachPaneToNewTab(s.one); until(function() { return a.tabCount === 3 && sids(rows(a).indexOf(a.tabIdOfSession(s.one))).join() === s.one }, "a pane moved to a tab of its own") },
        function() { pause(500) },
        function() { ask(s.ai, "close_tab", { tab_id: a.tabIdOfSession(s.one) }) },
        function() { answered("OK ", "one it opened, wherever it is"); until(function() { return a.tabCount === 2 }, "it is gone") },

        // --- The mark the person set ---
        function() { ask(s.ai, "set_orchestrator", { on: false }) },
        function() { answered("OK ", "its own mark ended"); same(leafOf(s.ai).orchestratorSetBy, "", "gone"); promptSent(s.ai) },
        function() { check(answer() && answer().indexOf(roleSaid) < 0, "nor does the next prompt say so: " + answer()); tabsOf(a).setOrchestrator(leafOf(s.ai), "person"); promptSent(s.ai) },
        function() { answered(roleSaid, "a prompt once the person marked it says so"); ask(s.ai, "set_orchestrator", { on: false }) },
        function() { answered("REFUSED the person made that pane", "the person's mark is not the AI tool's to end"); ask(s.ai, "set_orchestrator", {}) },
        function() { answered("OK Your pane is its tab's Orchestrator already.", "asked for again"); same(leafOf(s.ai).orchestratorSetBy, "person", "it stays the person's"); ask(s.ai, "set_orchestrator", { on: false }) },
        function() { answered("REFUSED ", "and is still not its to end"); ask(s.two, "set_orchestrator", {}) },
        function() {
            answered("REFUSED the person made another pane", "nor another pane's to take")
            same(leafOf(s.ai).orchestratorSetBy + "," + leafOf(s.two).orchestratorSetBy, "person,", "one Orchestrator, the person's")
        }
    ].concat(

        // --- With the switch off: what the Orchestrator the person set opened, and nothing else ---
        [ function() { pause(10000) } ],   // the daemon passes on 8 opens in 10 s
        opens(["pane", "tab", "page", "file", "file tab", "device"]),
        [ function() { app.appSettings.aiMayCloseTabs = false; mark(""); pause(300) } ],
        closes(noClose, "an AI tool like any other closes nothing it opened"),
        [
            function() { ask(s.ai, "set_orchestrator", {}) },
            function() { answered("OK ", "marked by itself"); same(leafOf(s.ai).orchestratorSetBy, "ai", "as an AI tool's doing"); pause(300) }
        ],
        closes(noClose, "an Orchestrator an AI tool set neither"),
        [
            function() { mark("person"); pause(300) },
            function() { ask(s.ai, "close_pane", pane(sids(0)[1])) },
            function() { answered("REFUSED ", "the person's: not their pane"); answered(ownOnly, "said why"); ask(s.ai, "close_tab", { tab_id: a.tabIdOfSession(s.person) }) },
            function() { answered("REFUSED ", "nor their tab"); answered(ownOnly, "said why"); ask(s.ai, "close_pane", pane(s.three)) },
            function() { answered("REFUSED ", "nor a pane handed over"); answered(ownOnly, "said why"); ask(s.ai, "close_browser_pane", { browser: s.page }) },
            function() { answered("REFUSED ", "nor a page handed over"); answered(ownOnly, "said why"); ask(s.ai, "close_tab", { tab_id: a.tabIdOfSession(s.ai) }) },
            function() { answered("REFUSED ", "nor its own tab"); ask(s.two, "close_pane", pane(k.pane)) },
            function() { answered("REFUSED ", "and no other AI tool, one beside it"); answered(noClose, "said why"); check(there(k.pane), "it is still there") }
        ],
        // What changes between the daemon's word, or the tool's, and the close.
        closesLate("page", function() { mark("") }, noClose, "no longer the Orchestrator as it is carried out"),
        [ function() { mark("person") } ],
        closesLate("file", function() { tabsOf(a).takeBackFromAI([k.file]) }, ownOnly, "taken back meanwhile"),
        [ function() {
            var closePane = function() { app.closePaneInWindow(a.windowId, k.pane, false, "", s.ai) }
            mark(""); closePane()
            check(there(k.pane), "a pane whose close comes once the mark is gone stays")
            mark("person"); sessionManager.takeBackTab(k.pane); closePane()
            check(there(k.pane), "and one just taken back")
            until(function() { return !sessionManager.handoverOwners[k.pane] }, "the daemon's word of it")
        }, function() {
            // The person closes both.
            app.closePaneInWindow(a.windowId, k.pane, true)
            a.closeFileForAgent(paneOf(k.file).fileView, false, function() {})
            check(!there(k.pane) && !there(k.file), "the person's own close is not judged so")
            pause(300)
        } ],
        opens(["pane", "file"]),
        // What it opened stays with a page of the person's in its tab, and with changes not saved.
        [
            function() {
                had = everyId()
                leafOf(k.tab).split(Qt.Horizontal, { paneKind: "browser", url: "about:blank" })
                k.theirs = everyId().filter(function(id) { return had.indexOf(id) < 0 })[0]
                files().forEach(function(f) { f.agentEdit("CHANGED", 1, 1, -1) })
                check(files().every(function(f) { return f.modified }) && there(k.theirs), "their page, and changes not saved")
                ask(s.ai, "close_tab", { tab_id: tabOf(k.tab) })
            },
            function() { answered("REFUSED ", "not a tab with a page of theirs"); answered(ownOnly, "said why"); ask(s.ai, "close_file_pane", { file: k.file }) },
            function() { answered("REFUSED ", "nor changes not saved"); ask(s.ai, "close_file_pane", { file: k.file, discard: true }) },
            function() { answered("REFUSED ", "also not with discard"); ask(s.ai, "close_tab", { tab_id: tabOf(k["file tab"]) }) },
            function() {
                answered("REFUSED ", "nor in a tab of their own")
                check([k.tab, k.theirs, k.file, k["file tab"]].every(there), "all still there")
                files().forEach(function(f) { f.agentReload() })
                a.closeBrowserForAgent(paneOf(k.theirs).browser, function() {})
                check(!there(k.theirs) && !files().some(function(f) { return f.modified }), "their page closed, the changes gone")
                pause(300)
            }
        ],
        closes("", "the person's Orchestrator, what it opened"),
        [
            function() { ask(s.ai, "set_orchestrator", { on: false }) },
            function() {
                answered("REFUSED ", "all with the mark the person's")
                probe.run("printf %s '" + JSON.stringify(s) + "' > '" + home + "/names.json'")
                done("first launch done")
            }
        ]
    )
    property var later: [
        function() { s = JSON.parse(probe.readFile(home + "/names.json")); until(function() { return app.windows.length > 0 || app.restoreDialogLoader.active }, "the layout, or the question") },
        function() {
            if (app.restoreDialogLoader.active) app.restoreDialogLoader.item.restoreRequested()
            until(function() { a = app.windows[0]; return !!a && a.tabCount === 2 && leaves(a, 1).length === 4 && live(0) && live(1) }, "the tabs")
        },
        // The person's Orchestrator is still theirs, and closes what it opened with the switch off.
        function() { until(function() { return sessionManager.handoverOwners[s.two] === s.ai }, "whose the panes are"); check(!app.appSettings.aiMayCloseTabs, "the switch is off") },
        function() { pause(1000) },
        function() {
            same(leafOf(s.ai).orchestratorSetBy, "person", "relaunched: still the Orchestrator, by the person")
            promptSent(s.ai)
        },
        function() {
            answered(roleSaid, "and a prompt still says so")
            app.appSettings.orchestratorPaneLimit = 2
            check(app.orchestratorAtLimit(s.ai), "the pane and the page it opened count, the two handed over do not: " + a.panesOpenedByTool(s.ai))
            ask(s.ai, "close_pane", pane(s.three))
        },
        function() { answered("REFUSED ", "the pane handed over before"); answered(ownOnly, "said why"); ask(s.ai, "close_browser_pane", { browser: leaves(a, 0)[2].browser.browserId }) },
        function() { answered("REFUSED ", "the page handed over before"); answered(ownOnly, "said why"); ask(s.ai, "set_orchestrator", { on: false }) },
        function() { answered("REFUSED ", "the mark still not its to end"); ask(s.ai, "close_browser_pane", { browser: leaves(a, 1)[1].browser.browserId }) },
        function() { answered("OK ", "the page it opened"); until(function() { return leaves(a, 1).length === 3 }, "it is gone") },
        function() { ask(s.ai, "close_pane", pane(s.two)) },
        function() { answered("OK ", "the pane it opened"); until(function() { return leaves(a, 1).length === 2 }, "it is gone") },
        function() { done("PASSED") }
    ]
}
