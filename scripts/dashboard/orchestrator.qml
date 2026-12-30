// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A tab's Orchestrator (TerminalTabs.setOrchestrator): one pane at most, an AI
// tool's, set and cleared by the same item of the pane header's menu, the
// terminal's, Chat View's, the Pane menu and that of a card in the Dashboard,
// which acts on the card's pane whatever pane is focused; none for a shell.
// Said in the pane's header and on its card, which is alone above the others,
// they as their panes are. The mark goes with its terminal as panes trade
// places, turn, split and close, stays when the AI tool quits, comes along to
// a tab or window of its own, and comes back with the pane closed, unless the
// tab has another by then. What the tool in the pane is told, in the daemon's
// hands (standin.py logs it): its role and the rules with the limit on its
// panes, the end of it, and a new limit once the slider rests. Two launches,
// the daemon started again between them: the second has the pane marked, its
// session's id another. The menus are kept from the screen. cocoa only.
//   PICTURES=<folder>   keeps the header, the Dashboard and the settings
import QtQuick
DashboardDriver {
    id: t
    patience: 15000
    readonly property string pictures: probe.env("PICTURES")
    readonly property string aiId: "0c0c0c0c-aaaa-4bbb-8ccc-eeeeeeeeeeee"
    readonly property var s: app.appSettings
    property var lead: ({})     // sessions by the name of what runs there
    property int mark: 0        // the lines of the log read by told()
    property string was: ""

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
    /// The panes marked, in every tab: "<name> by <who>", and the header's
    /// words for one that says it.
    function marked() {
        var out = []
        for (var w of app.windows)
            for (var i = 0; i < w.tabCount; i++)
                for (var l of leaves(w, i))
                    if (l.orchestratorSetBy !== "" || tagOf(l).visible)
                        out.push((Object.keys(lead).filter(function(n) { return lead[n] === sid(l) })[0] || "?") + " by " + l.orchestratorSetBy)
        return out.join(", ")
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
    /// The Orchestrator's card alone above the others, they as in a tab
    /// without it: claude's over the shell's.
    function onTop(where) {
        var at = {}
        for (var n of ["claude", "codex", "shell"]) at[n] = JSON.parse(inPage("const r = " + cardOfPane(leaf(n)) + ".getBoundingClientRect(); return JSON.stringify([r.top, r.bottom])"))
        check(at.codex[1] < at.claude[0] && at.claude[1] < at.shell[0], where + "alone above the others, they as their panes are")
        same(wrong(), "", where + "none over another, the paths over none")
    }
    function settled() { pause(1000) }

    steps: probe.env("MOVETAB_LAUNCH") === "2" ? later : first
    property var first: [
        function() { a = app.windows[0]; a.width = 1300; a.height = 820; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Vertical); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "one under it") },
        function() { leaves(a, 0)[1].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 3 && ready(a, 0) }, "and one beside that") },
        function() {
            var l = leaves(a, 0)
            lead = { claude: sid(l[0]), codex: sid(l[1]), shell: sid(l[2]) }
            goTo("claude")
            check(!a.paneActions.orchestratorAction.enabled, "a shell: none in the Pane menu")
            type(l[0], "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 300\n")
            type(l[1], "ARGV0=codex cat\n")
            until(function() { return l[0].terminal.aiRunning && l[1].terminal.aiRunning && l[0].terminal.aiSession && l[0].terminal.aiSession.sessionId === aiId }, "two AI tools")
        },
        // ---- the pane header's menu
        function() {
            same(marked() + told(), "", "no Orchestrator, and nobody told anything")
            leaf("claude").openPaneMenu(40, 10)
            until(function() { return named(leaf("claude"), "paneHeaderMenu").item && named(leaf("claude"), "paneHeaderMenu").item.visible }, "its header's menu")
        },
        function() {
            var item = itemIn(named(leaf("claude"), "paneHeaderMenu").item)
            same(tick(item), "off", "Orchestrator there, not ticked")
            item.action.trigger()
            named(leaf("claude"), "paneHeaderMenu").item.close()
            until(function() { return lines().length === 1 }, "told")
        },
        function() {
            same(marked(), "claude by person", "the pane marked, by the person, its header saying so")
            same(told(), "claude: The person made you this tab's", "its AI tool told")
            check(texts[0].indexOf("Orchestrator") > 0 && /\n1\. /.test(texts[0]) && /\n10\. /.test(texts[0]) && texts[0].indexOf("no limit is set") > 0, "with the rules, and that no limit is set")
            check(tagOf(leaf("claude")).width > 60 && tagOf(leaf("claude")).height >= 14, "the header's words whole: " + tagOf(leaf("claude")).width)
            if (pictures) {
                var at = leaf("claude").mapToItem(null, 0, 0)
                check(probe.pictureOfWindow(a, at.x, at.y, 640, 60, pictures + "/header.png"), "a picture: header")
                check(probe.pictureOfWindow(a, 0, 0, a.width, a.height, pictures + "/window.png"), "a picture: window")
            }
        },
        // ---- the terminal's menu: another pane, the one there was not it any more
        function() { rightClickOn(leaf("codex"), leaf("codex").width / 2, leaf("codex").height / 2); until(function() { return terminalMenu("codex") && terminalMenu("codex").visible }, "the terminal's menu") },
        function() {
            same(tick(itemIn(terminalMenu("codex"))), "off", "there too, not ticked for this pane")
            itemIn(terminalMenu("codex")).action.trigger()
            terminalMenu("codex").close()
            until(function() { return lines().length === mark + 2 }, "both told")
        },
        function() {
            same(marked(), "codex by person", "one in a tab")
            same(told(), "claude: You are no longer this tab's; codex: The person made you this tab's", "the one it was told it ended, the other its role")
            rightClickOn(leaf("shell"), leaf("shell").width / 2, leaf("shell").height / 2)
            until(function() { return terminalMenu("shell") && terminalMenu("shell").visible }, "the shell's menu")
        },
        function() {
            same(tick(itemIn(terminalMenu("shell"))), "none", "a shell's menu: none")
            terminalMenu("shell").close()
            // ---- Chat View's
            leaf("claude").terminal.repliesOnly = true
            until(function() { var v = leaf("claude").terminal.repliesView; return !!v && v.opacity === 1 && v._loaded }, "Chat View")
        },
        function() { var v = leaf("claude").terminal.repliesView; rightClickOn(v.feed, v.feed.width / 2, v.feed.height / 2); until(function() { return probe.menuShown().length > 0 }, "its menu") },
        function() {
            same(probe.menuShown().indexOf("Orchestrator") + " " + probe.menuItemOf("Orchestrator").on, "2 false", "there after its profile, not ticked: " + probe.menuShown().join(" | "))
            check(probe.chooseInMenu("Orchestrator"), "chosen")
            until(function() { return marked() === "claude by person" }, "the pane under it marked")
        },
        function() { var v = leaf("claude").terminal.repliesView; rightClickOn(v.feed, v.feed.width / 2, v.feed.height / 2); until(function() { return probe.menuShown().length > 0 }, "its menu again") },
        function() {
            told()
            same(probe.menuItemOf("Orchestrator").on, true, "ticked now")
            check(probe.chooseInMenu("Orchestrator"), "chosen again")
            until(function() { return marked() === "" && lines().length === mark + 1 }, "cleared")
        },
        function() {
            same(told(), "claude: You are no longer this tab's", "and told so")
            leaf("claude").terminal.repliesOnly = false
            // ---- the Pane menu
            goTo("claude")
            check(a.paneActions.orchestratorAction.enabled && !a.paneActions.orchestratorAction.checked, "in the Pane menu, for the pane focused")
            a.paneActions.orchestratorAction.trigger()
            same(marked() + " " + a.paneActions.orchestratorAction.checked, "claude by person true", "chosen: marked, and ticked")
            goTo("codex")
            same(a.paneActions.orchestratorAction.checked, false, "another focused: not ticked")
            goTo("claude")
            a.paneActions.orchestratorAction.trigger()
            same(marked() + a.paneActions.orchestratorAction.checked, "false", "chosen again: cleared")
            until(function() { return lines().length === mark + 2 }, "told both")
        },
        // ---- a card's menu, another pane focused
        function() {
            told()
            tabsOf(a).toggleDashboard()
            until(function() { return dash(a) && dash(a).shown && inPage("return document.querySelectorAll('#groups .tree .n').length") === "3" }, "the Dashboard")
        },
        settled,
        function() { rightClickCard("shell"); until(function() { return probe.menuShown().length > 0 }, "a shell's card's menu") },
        function() {
            same(probe.menuShown().join(" | "), "Go to This Pane | Rename Pane… | - | Close Pane…", "none for a shell")
            rightClickCard("codex")
            until(function() { return probe.menuShown().length > 0 }, "an AI tool's card's menu")
        },
        function() {
            same(probe.menuShown().join(" | ") + " " + probe.menuItemOf("Orchestrator").on, "Go to This Pane | Rename Pane… | Orchestrator | - | Close Pane… false", "for an AI tool")
            check(probe.chooseInMenu("Orchestrator"), "chosen")
            until(function() { return inPage("return document.querySelectorAll('#groups .n .role').length") === "1" }, "said on a card")
        },
        settled,
        function() {
            same(marked() + ", " + (root(a, 0).focusedLeaf() === leaf("claude")), "codex by person, true", "the card's pane, not the one focused")
            same(told(), "codex: The person made you this tab's", "told")
            check(dash(a).shown, "the Dashboard still there")
            same(inPage("return " + cardOfPane(leaf("codex")) + ".querySelector('.role').textContent"), "Orchestrator", "said on its card")
            check(inPage("return " + cardOfPane(leaf("codex")) + ".getAttribute('aria-label')").indexOf(", Orchestrator, ") > 0, "and to VoiceOver")
            onTop("")
            if (pictures) check(probe.pictureOfDashboard(a, pictures + "/orchestrator.png"), "a picture: orchestrator")
            click(cardOfPane(leaf("codex")))
            until(function() { return inPage("return document.getElementById('drawer').classList.contains('open') ? document.getElementById('drawer').textContent : ''").indexOf("Orchestrator of its tab") > 0 }, "and in its details")
        },
        function() { tabsOf(a).showDashboardView("all"); until(function() { return inPage("return document.querySelectorAll('#groups .group:not(.focus) .role').length") === "1" }, "All work") },
        settled,
        function() { onTop("All work: "); rightClickCard("codex"); until(function() { return probe.menuShown().length > 0 }, "its menu again") },
        function() {
            same(probe.menuItemOf("Orchestrator").on, true, "ticked")
            tabsOf(a).toggleDashboard()
            until(function() { return !dash(a).shown }, "the Dashboard closed")
        },
        // ---- it goes with its terminal
        function() {
            check(root(a, 0).swapLeaves(leaf("codex"), leaf("claude"), true), "two panes trade places")
            same(marked(), "codex by person", "the mark with its terminal")
            check(root(a, 0).rotateSplitOf(leaf("codex")), "its split turned")
            same(marked(), "codex by person", "still")
            leaf("codex").split(Qt.Horizontal)
            until(function() { return leaves(a, 0).length === 4 && ready(a, 0) }, "it is split")
        },
        function() {
            same(marked(), "codex by person", "its own half has it, the new pane not")
            root(a, 0).closePane(leaves(a, 0).filter(function(l) { return Object.values(lead).indexOf(sid(l)) < 0 })[0])
            until(function() { return leaves(a, 0).length === 3 }, "that pane closed")
        },
        function() {
            same(marked(), "codex by person", "still")
            // ---- its AI tool quits
            type(leaf("codex"), "\x04")
            until(function() { return !leaf("codex").terminal.aiRunning }, "its AI tool quit")
        },
        function() {
            goTo("codex")
            same(marked() + " " + a.paneActions.orchestratorAction.enabled + " " + a.paneActions.orchestratorAction.checked, "codex by person true true", "the mark stays, and can be cleared")
            same(told(), "", "none of this told anybody anything")
            // ---- closed and put back
            root(a, 0).closePane(leaf("codex"))
            until(function() { return leaves(a, 0).length === 2 && app.peekClosedTab() && app.peekClosedTab().kind === "pane" }, "its pane closed")
        },
        function() {
            same(marked(), "", "no Orchestrator")
            app.reopenClosedTab()
            until(function() { return leaves(a, 0).length === 3 && ready(a, 0) }, "the pane back")
        },
        function() {
            lead.codex = sid(leaves(a, 0).filter(function(l) { return [lead.claude, lead.shell].indexOf(sid(l)) < 0 })[0])
            same(marked(), "codex by person", "and the mark with it")
            root(a, 0).closePane(leaf("codex"))
            until(function() { return leaves(a, 0).length === 2 }, "closed again")
        },
        function() {
            tabsOf(a).setOrchestrator(leaf("claude"), "ai")
            until(function() { return lines().length > mark }, "told")
        },
        function() {
            same(marked() + "; " + told(), "claude by ai; claude: An AI tool made you this", "another meanwhile, by an AI tool")
            app.reopenClosedTab()
            until(function() { return leaves(a, 0).length === 3 && ready(a, 0) && lines().length > mark }, "the pane back in the tab, told something")
        },
        function() {
            lead.codex = sid(leaves(a, 0).filter(function(l) { return [lead.claude, lead.shell].indexOf(sid(l)) < 0 })[0])
            same(marked(), "claude by ai", "the tab's own stays, the pane back is none")
            same(told(), "codex: You are no longer this tab's", "and told so")
            tabsOf(a).setOrchestrator(leaf("claude"), "person")
            same(marked() + told(), "claude by person", "the person's now: nothing told anew")
            // ---- the limit
            var w = app.settingsWindow
            var tab = w.tabModel.findIndex(function(x) { return x.label === "AI" })
            check(tab > 0, "an AI tab in Settings")
            w.currentTab = tab
            w.show()
            until(function() { return !!named(w.contentItem, "orchestratorLimit") && named(w.contentItem, "orchestratorLimit").width > 0 }, "Settings > AI")
        },
        function() {
            // the page scrolled to it
            for (var i = named(app.settingsWindow.contentItem, "orchestratorLimit"); i; i = i.parent)
                if (i.contentY !== undefined) i.contentY = Math.max(0, Math.min(i.contentHeight - i.height, named(i, "orchestratorLimit").mapToItem(i.contentItem, 0, 0).y - 120))
            pause(500)
        },
        function() {
            var slider = named(app.settingsWindow.contentItem, "orchestratorLimit")
            same([slider.value, slider.from, slider.to, s.orchestratorPaneLimit].join(), "0,0,20,0", "Panes an Orchestrator may keep open: no limit")
            was = all(slider.parent, function(i) { return i.text === "Unlimited" }, true).length
            same(was, "1", "shown as Unlimited")
            if (pictures) probe.pictureOfWindow(app.settingsWindow, 0, 0, app.settingsWindow.width, app.settingsWindow.height, pictures + "/settings.png")
            slider.value = 3
            slider.value = 5
            same(s.orchestratorPaneLimit, 5, "moved")
            until(function() { return lines().length > mark }, "told")
        },
        function() { pause(1500) },
        function() {
            same(told(), "claude: The limit on your panes: at", "once, as it rests")
            check(texts[0].indexOf("at most 5 panes") > 0, texts[0])
            app.settingsWindow.close()
            tabsOf(a).setOrchestrator(leaf("claude"), "")
            tabsOf(a).setOrchestrator(leaf("claude"), "person")
            until(function() { return lines().length === mark + 2 }, "told it ended, then its role")
        },
        function() {
            told()
            check(texts[1].indexOf("at most 5 panes") > 0, "said with the role from then on")
            // ---- to a tab, and a window, of its own
            tabsOf(a).detachPaneToNewTab(lead.claude)
            until(function() { return a.tabCount === 2 && ready(a, 1) && leaves(a, 1).length === 1 }, "its pane in a tab of its own")
        },
        settled,
        function() {
            same(marked(), "claude by person", "with its mark")
            same(app.moveTab(a, rows(a)[1], null, -1, null, true), "ok", "that tab to a window of its own")
            until(function() { return app.windows.length === 2 && ready(app.windows[1], 0) }, "there")
        },
        function() {
            same(marked() + told(), "claude by person", "and there, nobody told")
            root(a, 0).focusPane(leaf("shell"))
            tabsOf(a).setOrchestrator(leaf("codex"), "ai")
            same(marked(), "codex by ai, claude by person", "one in each tab")
            probe.run("touch \"$MOVETAB_DIR/restart\"")
            done("first launch done")
        }
    ]
    // ---- the daemon started again: every session's id another
    property var later: [
        function() { until(function() { return app.windows.length === 2 || app.restoreDialogLoader.active }, "the layout, or the question") },
        function() {
            if (app.restoreDialogLoader.active) app.restoreDialogLoader.item.restoreRequested()
            until(function() { return app.windows.length === 2 && app.windows.every(function(w) { return w.tabCount === 1 && ready(w, 0) }) }, "both windows")
        },
        settled,
        function() {
            var out = []
            for (var w of app.windows) for (var l of leaves(w, 0)) out.push(l.orchestratorSetBy || "-")
            same(out.sort().join(), "-,ai,person", "each marked as it was: " + out.join())
            same(s.orchestratorPaneLimit, 5, "the limit kept")
            done("PASSED")
        }
    ]
}
