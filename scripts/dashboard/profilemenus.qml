// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The profiles in a right-click menu: Chat View's (RepliesView viewMenu) and
// the terminal's (FullContextMenu). Each lists every profile in Window >
// Profiles' order, the right-clicked pane's own ticked and named in the
// submenu's title, also when another pane was focused before the click; a
// pick changes that pane alone. Chat View's menu opens on its look and its
// profile, then Orchestrator and its text size. A name keeps its "&" and its markup as text,
// and a very long one is cut in the title. The name follows a pick, a switch
// of pane and a profile removed before it. The menus are kept from the Mac's
// screen (harness.mm, MOVETAB_MENUS); the terminal's, drawn by Qt, is
// pictured open, light and dark, when PICTURES names a folder.
import QtQuick
import QtQuick.Controls
DashboardDriver {
    id: t
    readonly property string aiId: "98989898-aaaa-4bbb-8ccc-eeeeeeeeeeee"
    readonly property string amp: "Mine & Yours <b>x</b>"
    readonly property string longName: "A profile with a name much longer than any menu would want to show"
    property var ai: null
    property var shell: null
    property var tmenu: null
    property int shellWas: -1

    function list() { return app.appSettings.profilesList }
    function indexOf(name) { for (var i = 0; i < list().count; i++) if (list().get(i).text === name) return i; return -1 }
    function nameOf(leaf) { return list().get(leaf.paneProfileSettings.currentProfileIndex).text }
    function titleOf(name) { return "Profile: " + (name.length > 30 ? name.substring(0, 29) + "\u2026" : name) }
    /// Every profile as a menu shows it, `on` ticked: Window > Profiles'
    /// rows, a separator row one that cannot be chosen.
    function rowsWith(on) {
        var out = []
        for (var i = 0; i < list().count; i++) {
            var row = list().get(i)
            out.push(row.text + (row.obj_string === "" ? " (off)" : "") + (row.text === on ? " (on)" : ""))
        }
        return out.join(" | ")
    }
    function inWindow(item, x, y) { var p = item.mapToItem(null, x, y); return { x: p.x, y: p.y } }
    function feedSpot() { return inWindow(view.feed, view.feed.width / 2, view.feed.height / 2) }
    function rightClick(p) { probe.forgetMenu(); probe.contextClickInView(a, p.x, p.y, false) }
    function menuRows() { return probe.menuShown().join(" | ") }
    function viewRows(name) { return "Chat View Look | " + titleOf(name) + " | Orchestrator | - | Zoom In | Zoom Out | Actual Text Size" }
    // As Window > Profiles picks one (WindowMenu.qml), for the focused pane.
    function pickProfile(leaf, name) {
        leaf._rootPane().focusPane(leaf)
        a.profileSettings.currentProfileIndex = indexOf(name)
        tabsOf(a).loadProfileForCurrentTab(list().get(indexOf(name)).obj_string)
    }
    /// The terminal's menu of `leaf` and its profiles submenu.
    function terminalMenu(leaf) { return probe.under(leaf.terminal, "PreprocessedTerminal").contextmenu }
    function profilesOf(menu) {
        for (var i = 0; i < menu.count; i++) {
            var sub = menu.menuAt(i)
            if (sub && sub.refresh !== undefined) return sub
        }
        return null
    }
    function terminalRows(sub) {
        var out = []
        for (var i = 0; i < sub.count; i++) {
            var item = sub.itemAt(i)
            out.push(item.contentItem.text + (item.enabled ? "" : " (off)") + (item.checked ? " (on)" : ""))
        }
        return out.join(" | ")
    }
    function terminalItem(sub, name) {
        for (var i = 0; i < sub.count; i++) if (sub.itemAt(i).contentItem.text === name) return sub.itemAt(i)
        return null
    }
    function picture(name) {
        var dir = probe.env("PICTURES")
        if (dir === "") return
        var sub = profilesOf(tmenu)
        var w = probe.windowOf(sub.contentItem)
        say(name + ": the submenu in " + (w === a ? "the window" : "a window of its own") + ", popupType " + sub.popupType)
        var at = sub.contentItem.mapToItem(null, 0, 0)
        check(probe.pictureOfWindow(w, at.x, at.y, sub.width, sub.height, dir + "/" + name + ".png"), name + " pictured")
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1400; a.height = 820; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 4000 300\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() { ai.split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it") },
        function() {
            ai = leaves(a, 0)[0]
            shell = leaves(a, 0)[1]
            probe.reduceMotion(true)
            var base = list().get(indexOf("Cupertino Color")).obj_string
            app.appSettings.appendCustomProfile(amp, base)
            app.appSettings.appendCustomProfile(longName, base)
            check(indexOf(amp) > 0 && indexOf(longName) > indexOf(amp), "two profiles of the person's")
            ai.terminal.repliesLook = "crtPlus"
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        // ---- Chat View's menu
        function() { shell._rootPane().focusPane(shell); shellWas = shell.paneProfileSettings.currentProfileIndex; pause(300) },
        function() { rightClick(feedSpot()); pause(700) },
        function() {
            var name = nameOf(ai)
            same(menuRows(), viewRows(name), "Chat View's menu: its look, its profile named, its text size")
            check(ai.isFocused && !shell.isFocused, "its pane focused by the click")
            same(probe.submenuShown("Chat View Look").join(" | "), "Standard (on) | Profile Colors | Profile Colors and Font | - | Profile Effects (off)", "the look in use ticked")
            same(probe.submenuShown(titleOf(name)).join(" | "), rowsWith(name), "every profile, in Window > Profiles' order, its own ticked")
            check(probe.chooseInSubmenu("Chat View Look", "Profile Colors"), "a look picked in its submenu")
            pause(300)
        },
        function() {
            same(ai.terminal.repliesLook, "profileColors", "the look picked: the pane's")
            shell._rootPane().focusPane(shell)
            rightClick(feedSpot())
            pause(700)
        },
        function() {
            same(probe.submenuShown("Chat View Look").join(" | "), "Standard | Profile Colors (on) | Profile Colors and Font | - | Profile Effects" + (ai.paneProfileSettings.hasEffects ? " (on)" : " (off)"), "the look picked, ticked")
            check(probe.chooseInSubmenu(titleOf(nameOf(ai)), amp), "a profile picked, its \"&\" as it is, the other pane focused before")
            pause(800)
        },
        function() {
            same(nameOf(ai), amp, "the pane right-clicked: the profile picked")
            same(shell.paneProfileSettings.currentProfileIndex, shellWas, "the other pane: as it was")
            shell._rootPane().focusPane(shell)
            rightClick(feedSpot())
            pause(700)
        },
        function() {
            same(menuRows(), viewRows(amp), "the title names it, as it is")
            same(probe.submenuShown(titleOf(amp)).join(" | "), rowsWith(amp), "and ticks it, alone")
            check(probe.chooseInSubmenu(titleOf(amp), longName), "a profile with a long name picked")
            pause(800)
        },
        function() { rightClick(feedSpot()); pause(700) },
        function() {
            same(menuRows(), viewRows(longName), "a long name cut in the title")
            same(titleOf(longName).length, "Profile: ".length + 30, "to 30 characters")
            same(probe.submenuShown(titleOf(longName)).join(" | "), rowsWith(longName), "whole in the list")
            pause(10)
        },
        // ---- the terminal's menu, of the shell while the AI tool's pane is focused
        function() { pickProfile(shell, "Cupertino Color"); pause(800) },
        function() { ai._rootPane().focusPane(ai); pause(300) },
        function() {
            tmenu = terminalMenu(shell)
            var p = inWindow(shell, shell.width / 2, shell.height / 2)
            rightClick(p)
            until(function() { return tmenu.opened }, "the shell's menu")
        },
        function() {
            var sub = profilesOf(tmenu)
            check(!!sub, "a profiles submenu")
            same(sub.title, titleOf("Cupertino Color"), "the shell's own profile named, not the focused pane's before the click")
            same(terminalRows(sub), rowsWith("Cupertino Color"), "every profile, its own ticked")
            check(shell.isFocused, "the shell focused by the click")
            sub.open()
            until(function() { return sub.opened }, "the submenu open")
        },
        function() { pause(400) },
        function() { picture("terminal-light") },
        function() {
            Qt.styleHints.colorScheme = Qt.ColorScheme.Dark
            pause(600)
        },
        function() { picture("terminal-dark"); Qt.styleHints.colorScheme = Qt.ColorScheme.Unknown; pause(300) },
        function() {
            var sub = profilesOf(tmenu)
            var item = terminalItem(sub, amp)
            check(!!item, "\"" + amp + "\" listed as it is")
            item.triggered()
            tmenu.close()
            pause(800)
        },
        function() {
            same(nameOf(shell), amp, "picked in the terminal's menu: the shell's")
            same(nameOf(ai), longName, "the AI tool's pane: as it was")
            ai._rootPane().focusPane(ai)
            rightClick(inWindow(shell, shell.width / 2, shell.height / 2))
            until(function() { return tmenu.opened }, "the shell's menu again")
        },
        function() {
            var sub = profilesOf(tmenu)
            same(sub.title, titleOf(amp), "the title follows the pick")
            same(terminalRows(sub), rowsWith(amp), "so does the tick")
            tmenu.close()
            // A profile removed before the shell's: its index moves, its
            // name stays.
            pickProfile(ai, "CRT Plus")
            pickProfile(shell, longName)
            pause(800)
        },
        function() {
            same(app.appSettings.removeCustomProfile(indexOf(amp)), null, "a profile before the shell's removed")
            rightClick(inWindow(shell, shell.width / 2, shell.height / 2))
            until(function() { return tmenu.opened }, "the shell's menu after it")
        },
        function() {
            var sub = profilesOf(tmenu)
            same(sub.title, titleOf(longName), "the terminal's menu: the same name")
            same(terminalRows(sub), rowsWith(longName), "the list without it, the same one ticked")
            tmenu.close()
            rightClick(feedSpot())
            pause(700)
        },
        function() {
            same(menuRows(), viewRows("CRT Plus"), "Chat View's menu after it: the AI tool's pane's own")
            same(probe.submenuShown(titleOf("CRT Plus")).join(" | "), rowsWith("CRT Plus"), "ticked")
            probe.reduceMotion(false)
        }
    ]
}
