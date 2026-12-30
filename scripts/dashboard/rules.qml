// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// An Orchestrator's sets of rules (Orchestrator.js, Settings > AI): the
// standard one alone at first, and then no submenu to pick from; a new one, a
// copy of it, named and written in Settings, saved as its page is left. Picked
// in a menu it makes the pane the tab's Orchestrator with it, and is what the
// AI tool is told and what orchestrator_rules gives. Edited, only an
// Orchestrator that has it hears so; longer than a message, it is told to read
// it; deleted, it is told the standard one. It goes with its pane, closed and
// put back too, and comes back with the settings. The menus are kept from the
// screen. cocoa only.
//   PICTURES=<folder>   keeps the two settings pages
import QtQuick
import "../../app/qml/Orchestrator.js" as Orchestrator
DashboardDriver {
    id: t
    patience: 15000
    readonly property string pictures: probe.env("PICTURES")
    readonly property string aiId: "0c0c0c0c-aaaa-4bbb-8ccc-eeeeeeeeeeee"
    readonly property var s: app.appSettings
    readonly property Item settings: app.settingsWindow.contentItem
    property var lead: ({})     // sessions by the name of what runs there
    property int mark: 0        // the lines of the log read by told()
    property string own: ""     // the id of the person's own set

    function lines() { return probe.readFile(probe.env("MOVETAB_DIR") + "/log").split("\n").filter(function(x) { return x.indexOf("TAB_NOTICE ") === 0 }) }
    /// What was told since the last call, each "<name>: <its first words>",
    /// and kept whole in `texts`.
    property var texts: []
    function told() {
        var now = lines(), out = now.slice(mark).map(function(l) {
            var id = l.substr(11, 36)
            return { name: Object.keys(lead).filter(function(n) { return lead[n] === id })[0] || id, text: JSON.parse(l.substring(48)) }
        })
        mark = now.length
        texts = out.map(function(x) { return x.text })
        return out.map(function(x) { return x.name + ": " + x.text.split(/\s+/).slice(0, 6).join(" ") }).join("; ")
    }
    function leaf(name) {
        for (var w of app.windows)
            for (var i = 0; i < w.tabCount; i++)
                for (var l of leaves(w, i)) if (l.terminal && sid(l) === lead[name]) return l
        return null
    }
    function tagOf(leaf) { return named(leaf, "paneHeaderOrchestrator") }
    function goTo(name) { leaf(name)._rootPane().focusPane(leaf(name)) }
    /// The item titled Orchestrator in a menu of Qt's: "" for none, else
    /// "off" or "on" for its tick.
    function itemIn(menu) {
        for (var i = 0; menu && i < menu.count; i++) {
            var item = menu.itemAt(i)
            if (item && item.visible && item.text === "Orchestrator") return item
        }
        return null
    }
    function tick(item) { return !item ? "none" : item.checked ? "on" : "off" }
    function terminalMenu(name) { return probe.under(leaf(name).terminal, "PreprocessedTerminal").contextmenu }
    function rightClickOn(item, x, y) { var p = item.mapToItem(null, x, y); probe.forgetMenu(); probe.contextClickInView(a, p.x, p.y, false) }
    function rightClickCard(name) { var at = middleOf(cardOfPane(leaf(name))); probe.forgetMenu(); probe.contextClickDashboard(a, at[0], at[1], false) }
    function settled() { pause(1000) }
    function shownIn(name) { return all(settings, function(i) { return i.objectName === name && i.visible }) }
    function field(name) { return shownIn(name)[0] || null }
    function press(name, which) { shownIn(name)[which || 0].clicked() }
    /// The submenu of rules in a menu of Qt's, "" for none: its items, the
    /// ticked one with "*".
    function rulesIn(menu) {
        for (var i = 0; i < menu.count; i++) {
            var sub = menu.menuAt(i)
            if (!sub || sub.objectName !== "orchestratorRulesMenu") continue
            var out = []
            for (var j = 0; j < sub.count; j++) out.push(sub.itemAt(j).text + (sub.itemAt(j).checked ? "*" : ""))
            return (menu.itemAt(i - 1).text) + " > " + sub.title + ": " + out.join(", ")
        }
        return ""
    }
    function pickIn(menu, name) {
        for (var i = 0; i < menu.count; i++) {
            var sub = menu.menuAt(i)
            for (var j = 0; sub && sub.objectName === "orchestratorRulesMenu" && j < sub.count; j++)
                if (sub.itemAt(j).text === name) { sub.itemAt(j).triggered(); return true }
        }
        return false
    }
    function has(name) { return leaf(name).orchestratorSetBy + "/" + (leaf(name).orchestratorRules === own ? "own" : leaf(name).orchestratorRules || "standard") }

    steps: [
        function() {
            // ---- the words
            var all = Orchestrator.sets([], "Standard")
            same(all.length + all[0].name + (all[0].rules === Orchestrator.RULES), "1Standardtrue", "the standard set alone")
            for (var limit of [0, 20]) {
                var text = Orchestrator.begins("person", limit, all[0])
                same(Orchestrator.asMessage(text), text, "its rules whole in one message, " + limit)
            }
            same(Orchestrator.cleanName(" a & <b>\n c "), "a b c", "a name as a menu shows it")
            same(Orchestrator.cleanRules(" a\r\nb\u0007\ud800c\ud83d\ude00\udc00\udc00 "), "a\nbc\ud83d\ude00", "rules as a message may carry them")
            var kept = Orchestrator.valid([{ id: "", name: "x", rules: Orchestrator.RULES }, { id: "a", name: "A", rules: "r" }, { id: "a", name: "B", rules: "r" }, { id: "b", name: "", rules: "r" }, { id: "c", name: "C", rules: " " }, null, 3])
            same(JSON.stringify(kept), '[{"id":"a","name":"A","rules":"r"}]', "what cannot be used is left out")
            a = app.windows[0]; a.width = 1300; a.height = 820; probe.activate(a)
            until(function() { return ready(a, 0) }, "the first shell")
        },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "one beside it") },
        function() {
            var l = leaves(a, 0)
            lead = { claude: sid(l[0]), codex: sid(l[1]) }
            type(l[0], "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 300\n")
            type(l[1], "ARGV0=codex cat\n")
            until(function() { return l[0].terminal.aiRunning && l[1].terminal.aiRunning && l[0].terminal.aiSession && l[0].terminal.aiSession.sessionId === aiId }, "two AI tools")
        },
        function() { goTo("claude"); leaf("claude").openPaneMenu(40, 10); until(function() { var m = named(leaf("claude"), "paneHeaderMenu").item; return m && m.visible }, "the header's menu") },
        function() {
            var menu = named(leaf("claude"), "paneHeaderMenu").item
            same(rulesIn(menu), "", "nothing to pick with the standard set alone")
            menu.close()
            // ---- Settings
            var w = app.settingsWindow
            w.currentTab = w.aiTab
            w.show()
            until(function() { return shownIn("newOrchestratorRules").length === 1 && field("newOrchestratorRules").width > 0 }, "Settings > AI")
        },
        function() {
            same(shownIn("editOrchestratorRules").length, 1, "one set there")
            press("newOrchestratorRules")
            until(function() { return !!field("orchestratorRulesText") && field("orchestratorRulesText").text !== "" }, "a new one's page")
        },
        function() { pause(600) },
        function() {
            same(field("orchestratorRulesName").text + (field("orchestratorRulesText").text === Orchestrator.RULES), "New Rulestrue", "a copy of the standard one")
            own = s.orchestratorRules[0].id
            field("orchestratorRulesName").text = "Tickets"
            field("orchestratorRulesText").text = "1. One pane for each ticket."
            check(field("saveOrchestratorRules").enabled, "to be saved")
            if (pictures) probe.pictureOfWindow(app.settingsWindow, 0, 0, app.settingsWindow.width, app.settingsWindow.height, pictures + "/rules-page.png")
            field("orchestratorRulesText").parent.forceActiveFocus()
            all(settings, function(i) { return i.text === "\u2039 AI" && i.visible }, true)[0].clicked()
            until(function() { return !field("orchestratorRulesText") }, "back")
        },
        function() {
            same(s.orchestratorRuleSets.map(function(x) { return x.name }).join(), "Standard,Tickets", "saved as its page was left")
            same(s.orchestratorRuleSets[1].rules, "1. One pane for each ticket.", "its rules")
            same(shownIn("editOrchestratorRules").length, 2, "two there")
            if (pictures) {
                for (var i = field("newOrchestratorRules"); i; i = i.parent)
                    if (i.contentY !== undefined) i.contentY = Math.max(0, field("newOrchestratorRules").mapToItem(i.contentItem, 0, 0).y - 400)
            }
            pause(400)
        },
        function() {
            if (pictures) probe.pictureOfWindow(app.settingsWindow, 0, 0, app.settingsWindow.width, app.settingsWindow.height, pictures + "/settings.png")
            app.settingsWindow.close()
            probe.activate(a)
            goTo("claude")
            same(told(), "", "nobody told: no Orchestrator")
            leaf("claude").openPaneMenu(40, 10)
            until(function() { return named(leaf("claude"), "paneHeaderMenu").item.visible }, "the header's menu")
        },
        // ---- the menus
        function() {
            var menu = named(leaf("claude"), "paneHeaderMenu").item
            same(rulesIn(menu), "Orchestrator > Orchestrator Rules: Standard, Tickets", "both there, none ticked")
            check(pickIn(menu, "Tickets"), "picked")
            menu.close()
            until(function() { return lines().length === mark + 1 }, "told")
        },
        function() {
            same(has("claude"), "person/own", "the Orchestrator, with that set")
            same(told(), "claude: The person made you this tab's", "told")
            check(texts[0].indexOf('with the rules "Tickets"') > 0 && texts[0].indexOf("One pane for each ticket.") > 0 && texts[0].indexOf("DELEGATE") < 0, "those rules, no others")
            same(rulesIn(named(leaf("claude"), "paneHeaderMenu").item), "Orchestrator > Orchestrator Rules: Standard, Tickets*", "ticked")
            rightClickOn(leaf("claude"), leaf("claude").width / 2, leaf("claude").height / 2)
            until(function() { return terminalMenu("claude") && terminalMenu("claude").visible }, "the terminal's menu")
        },
        function() {
            same(rulesIn(terminalMenu("claude")), "Orchestrator > Orchestrator Rules: Standard, Tickets*", "there too")
            check(pickIn(terminalMenu("claude"), "Standard"), "the other picked")
            terminalMenu("claude").close()
            until(function() { return lines().length === mark + 1 }, "told")
        },
        function() {
            same(has("claude") + " " + told(), "person/standard claude: Your rules as this tab's Orchestrator", "told its rules changed, not its role")
            check(texts[0].indexOf(Orchestrator.RULES) > 0, "to the standard ones")
            leaf("claude").terminal.repliesOnly = true
            until(function() { var v = leaf("claude").terminal.repliesView; return !!v && v.opacity === 1 && v._loaded }, "Chat View")
        },
        function() { var v = leaf("claude").terminal.repliesView; rightClickOn(v.feed, v.feed.width / 2, v.feed.height / 2); until(function() { return probe.menuShown().length > 0 }, "its menu") },
        function() {
            same(probe.menuShown().slice(2, 4).join(), "Orchestrator,Orchestrator Rules", "Chat View's menu: " + probe.menuShown().join(" | "))
            leaf("claude").terminal.repliesOnly = false
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && inPage("return document.querySelectorAll('#groups .tree .n').length") === "2" }, "the Dashboard")
        },
        settled,
        function() { rightClickCard("codex"); until(function() { return probe.menuShown().length > 0 }, "a card's menu") },
        function() {
            same(probe.menuShown().join(), "Go to This Pane,Rename Pane…,Orchestrator,Orchestrator Rules,-,Close Pane…", "a card's menu")
        },
        // ---- edited
        function() {
            tabsOf(a).toggleDashboard()
            tabsOf(a).setOrchestrator(leaf("codex"), "person", own)
            until(function() { return lines().length === mark + 2 }, "both told")
        },
        function() {
            same(has("codex") + " " + told(), "person/own claude: You are no longer this tab's; codex: The person made you this tab's", "another pane, with its own set")
            s.orchestratorRules = Orchestrator.valid([{ id: own, name: "Tickets", rules: "1. Two panes for each ticket." }])
            until(function() { return lines().length > mark }, "told")
        },
        function() {
            same(told(), "codex: Your rules as this tab's Orchestrator", "it alone, once")
            check(texts[0].indexOf("Two panes") > 0, "the rules as edited")
            s.orchestratorRules = Orchestrator.valid(s.orchestratorRules.concat([{ id: "", name: "", rules: "The standard, edited." }]))
            pause(600)
        },
        function() {
            same(told(), "", "the standard set edited: not its rules")
            same(s.orchestratorRuleSets[0].name + s.orchestratorRuleSets[0].rules, "StandardThe standard, edited.", "which are others now")
            s.orchestratorRules = Orchestrator.valid([{ id: own, name: "Tickets", rules: "1. " + "Long \u00e9. ".repeat(800) }])
            until(function() { return lines().length > mark }, "told")
        },
        function() {
            same(told(), "codex: Your rules as this tab's Orchestrator", "longer than a message")
            check(texts[0].length < 300 && texts[0].indexOf("read them with orchestrator_rules now") > 0, "told where to read them: " + texts[0])
            same(s.orchestratorRuleSets[0].rules === Orchestrator.RULES, true, "the standard set back as it was")
            // ---- saved
            var saved = s.composeSettingsString()
            s.orchestratorRules = []
            until(function() { return lines().length > mark }, "told")
            was = saved
        },
        function() {
            same(told(), "codex: Your rules as this tab's Orchestrator", "its set gone")
            check(texts[0].indexOf(Orchestrator.RULES) > 0, "the standard rules then")
            s.loadSettingsString(was)
            same(s.orchestratorRuleSets.map(function(x) { return x.name }).join(), "Standard,Tickets", "back with the settings")
            // ---- its pane closed and put back
            told()
            root(a, 0).closePane(leaf("codex"))
            until(function() { return leaves(a, 0).length === 1 && app.peekClosedTab() && app.peekClosedTab().kind === "pane" }, "its pane closed")
        },
        function() { app.reopenClosedTab(); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "the pane back") },
        function() {
            lead.codex = sid(leaves(a, 0).filter(function(l) { return sid(l) !== lead.claude })[0])
            same(has("codex"), "person/own", "with its set")
            // ---- deleted
            var w = app.settingsWindow
            w.show()
            until(function() { return shownIn("editOrchestratorRules").length === 2 }, "Settings > AI")
        },
        function() { press("editOrchestratorRules", 1); until(function() { return !!field("deleteOrchestratorRules") }, "its page") },
        function() { pause(600) },
        function() { check(!field("deleteOrchestratorRulesNow"), "asked first"); press("deleteOrchestratorRules"); press("deleteOrchestratorRulesNow"); until(function() { return !field("orchestratorRulesText") }, "gone") },
        function() { pause(600) },
        function() {
            same(s.orchestratorRules.length + s.orchestratorRuleSets[0].name, "0Standard", "deleted, the standard set as it was")
            app.settingsWindow.close()
            done("PASSED")
        }
    ]
    property string was: ""
}
