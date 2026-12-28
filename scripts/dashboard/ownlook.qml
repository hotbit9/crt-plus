// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What a profile's own look takes from Settings: Appearance's Full
// color, with which the terminal draws a program's colors as they are,
// its plain text in the Font color on the profile's Background, and gives
// both back to the color scheme once off; and Effects' two sounds of Chat
// View, chosen by name and tried with Play. Silent here (no audio output).
// cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property var s: app.appSettings
    property var term: null
    property var box: null

    function tabOf(label) { return app.settingsWindow.tabModel.findIndex(function(tab) { return tab.label === label }) }
    function item(name) { return named(app.settingsWindow.contentItem, name) }
    function show(tab, name) {
        app.settingsWindow.show(); app.settingsWindow.currentTab = tab
        until(function() { return !!item(name) && item(name).visible }, name + " in Settings")
    }
    function picture(name) {
        var pictures = probe.env("PICTURES")
        if (pictures !== "") app.settingsWindow.contentItem.children[0].grabToImage(function(result) { result.saveToFile(pictures + "/" + name + ".png") })
    }
    function terminalPicture() {
        var pictures = probe.env("PICTURES")
        if (pictures !== "") a.contentItem.children[0].grabToImage(function(result) { result.saveToFile(pictures + "/ownlook-terminal.png") })
        pause(700)
    }
    function fontColor() { return String(leaves(a, 0)[0].terminal.profileSettings.fontColor) }
    function plain() { return [term.plainForegroundColor, term.plainBackgroundColor].join() }
    function choose(name, index) { var c = item(name); c.currentIndex = index; c.activated(index) }

    steps: [
        function() {
            a = app.windows[0]; a.width = 1000; a.height = 640
            probe.activate(a)
            until(function() { return ready(a, 0) }, "the first shell")
        },
        function() {
            term = leaves(a, 0)[0].terminal.display
            s._backgroundColor = "#203040"
            s._fontColor = "#ffee88"
            s.contrast = 1
            s.saturationColor = 0
            until(function() { return String(leaves(a, 0)[0].terminal.profileSettings.backgroundColor) === "#203040" }, "the pane's colors")
        },
        function() {
            // ---- Full color
            box = plain()
            check(box !== fontColor() + ",#203040", "off: the scheme's own, for the shaders to tint: " + box)
            show(tabOf("Appearance"), "exactColors")
        },
        function() {
            var c = item("exactColors")
            same([c.checked, s.preserveAnsiColors].join(), "false,false", "off as the profile is")
            c.toggle(); c.clicked()
            same(s.preserveAnsiColors, true, "ticked: on")
            until(function() { return plain() === fontColor() + ",#203040" }, "plain text in the Font color, on the Background")
        },
        function() {
            // The scheme, as another profile may bring one, leaves both.
            s.terminalColorScheme = "Tango"
            until(function() { return term.colorScheme === "Tango" }, "another scheme")
        },
        function() {
            same(plain(), fontColor() + ",#203040", "both kept")
            s._backgroundColor = "#102030"
            until(function() { return plain() === fontColor() + ",#102030" }, "a new Background followed")
        },
        function() {
            picture("ownlook-appearance")
            type(leaves(a, 0)[0], "clear; for i in 1 2 3 4 5 6; do printf \"\\033[3${i}mcolor $i \\033[4${i};30m on $i \\033[0m plain\\n\"; done\n")
            until(function() { return /color 6\s+on 6\s+plain/.test(leaves(a, 0)[0].terminal.recentText(40)) }, "a program's colors")
        },
        // With the display asleep it may show an earlier frame.
        function() { terminalPicture() },
        function() {
            var c = item("exactColors")
            c.toggle(); c.clicked()
            s.terminalColorScheme = "cool-retro-term"
            until(function() { return plain() === box }, "off: the scheme's own again")
        },
        function() {
            // ---- the sounds
            s.printingSound = false
            show(tabOf("Effects"), "printingSoundName")
        },
        function() {
            check(!item("playPrintingSound").enabled && !item("printingSoundName").enabled && !item("promptSound").enabled, "no sound: nothing to choose")
            s.printingSound = true
            same([item("printingSoundName").displayText, item("promptSound").displayText].join(), "Ship's Computer,Short Buzz", "as shipped")
            choose("printingSoundName", 1)
            choose("promptSound", 3)
            same([s.printingSoundName, s.promptSound].join(), "teletype,bell", "chosen")
            until(function() {
                var p = leaves(a, 0)[0].terminal.profileSettings
                return p.printingSoundName === "teletype" && p.promptSound === "bell"
            }, "in the pane's profile")
        },
        function() {
            check(/"printingSoundName":"teletype","promptSound":"bell"/.test(s.composeProfileString().replace(/\s/g, "")), "and saved with it")
            printingSound.clearCalls()
            item("playPrintingSound").clicked()
            until(function() { return printingSound.calls.indexOf("fast settings") > 0 }, "Play: printing, then faster")
            var page = item("playPrintingSound")
            while (page.contentY === undefined) page = page.parent
            page.contentY = page.contentHeight / 2
            picture("ownlook-effects")
        },
        function() { until(function() { return !printingSound.playing }, "and over by itself") },
        function() {
            same(printingSound.calls.join("|"), "start settings|paragraph settings|fast settings|stop settings", "all of it, once")
            printingSound.clearCalls()
            item("playPrintingSound").clicked()
            until(function() { return printingSound.playing }, "Play again")
        },
        function() {
            item("playPrintingSound").clicked()
            check(!printingSound.playing, "Stop: silent")
            printingSound.clearCalls()
            item("playPromptSound").clicked()
            same(printingSound.calls.join(), "sent settings", "the prompt's")
            choose("promptSound", 5)
            check(s.promptSound === "none" && !item("playPromptSound").enabled, "None: nothing to play")
            item("playPrintingSound").clicked()
            until(function() { return printingSound.playing }, "Play once more")
        },
        function() {
            app.settingsWindow.close()
            until(function() { return !printingSound.playing }, "Settings closed: silent")
        }
    ]
}
