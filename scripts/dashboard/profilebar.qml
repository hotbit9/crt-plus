// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Settings' profile bar (ProfileBar.qml), above the Appearance, Effects and
// Terminal pages: the profile of the pane in use, Built-in or Custom, and No
// profile without one; following the pane as another takes the keyboard and
// a rename. A setting changed: Changes not saved, Revert loading the profile
// as saved and Save to Profile saving it, as the Profiles tab's Update does;
// its height the same with the buttons or without, the page under it not
// moving, the bar in view as the page scrolls. Its accessible names, its
// buttons reached with Tab. Drawn into PICTURES when set. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string pictures: probe.env("PICTURES")
    readonly property var s: app.appSettings
    readonly property var w: app.settingsWindow
    property var bar: null
    property var page: null
    property real height0: 0
    property real pageAt: 0
    property real bright0: 0

    function barOf(tab) {
        return all(w.contentItem, function(i) { return i.objectName === "profileBar" && i.parent && i.parent.visible }, true)[0] || null
    }
    function text(name) { var i = named(bar, name); return i && i.visible ? i.text : "" }
    function shown(name) { var i = named(bar, name); return !!i && i.visible }
    function pageOf() { return bar.parent.children[1] }
    function rowOf(name) {
        for (var i = 0; i < s.profilesList.count; i++) if (s.profilesList.get(i).text === name) return i
        return -1
    }
    function pickProfile(win, name) {
        var i = rowOf(name)
        win.profileSettings.currentProfileIndex = i
        tabsOf(win).loadProfileForCurrentTab(s.profilesList.get(i).obj_string)
    }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/profilebar-" + name + ".png"
        w.contentItem.children[0].grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    function showTab(label) {
        w.currentTab = w.tabModel.findIndex(function(x) { return x.label === label })
        until(function() { t.bar = barOf(); return !!t.bar && t.bar.visible && t.bar.width > 0 }, "Settings > " + label + ", its bar")
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1200; a.height = 800; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { pickProfile(a, "CRT Plus"); w.width = 720; w.height = 560; w.show(); showTab("Appearance") },
        function() {
            same(text("profileBarName"), "Profile: CRT Plus (Built-in)", "a built-in profile")
            same([shown("profileBarChanged"), shown("profileBarRevert"), shown("profileBarSave")].join(), "false,false,false", "nothing changed: no buttons")
            height0 = bar.height
            page = pageOf()
            pageAt = page.mapToItem(null, 0, 0).y
            check(page.y >= bar.y + bar.height, "the page below the bar")
            picture("clean")
            pause(300)
        },
        function() {
            // ---- a setting changed
            bright0 = s.brightness
            s.brightness = bright0 > 0.5 ? bright0 - 0.2 : bright0 + 0.2
            until(function() { return s.profileDirty && shown("profileBarSave") }, "changed")
        },
        function() {
            same(text("profileBarChanged"), "Changes not saved", "said")
            same([shown("profileBarRevert"), shown("profileBarSave")].join(), "true,true", "Revert and Save to Profile")
            same(bar.height, height0, "the bar as high")
            same(page.mapToItem(null, 0, 0).y, pageAt, "the page where it was")
            same(named(bar, "profileBarRevert").Accessible.name, "Revert to the saved CRT Plus profile", "Revert's accessible name")
            same(named(bar, "profileBarSave").Accessible.name, "Save the changes to the CRT Plus profile", "Save's accessible name")
            same(named(bar, "profileBarName").Accessible.name, "Profile: CRT Plus (Built-in)", "the name's")
            same([named(bar, "profileBarRevert").activeFocusOnTab, named(bar, "profileBarSave").activeFocusOnTab].join(), "true,true", "both reached with Tab")
            // ---- scrolled: the bar still in view
            var barAt = bar.mapToItem(null, 0, 0).y
            page.contentY = Math.max(0, page.contentHeight - page.height)
            check(page.contentY > 0, "the page scrolled: " + page.contentY)
            same(bar.mapToItem(null, 0, 0).y, barAt, "the bar where it was")
            page.contentY = 0
            picture("changed")
            pause(300)
        },
        function() {
            // ---- Revert
            named(bar, "profileBarRevert").clicked()
            until(function() { return !s.profileDirty && !shown("profileBarSave") }, "Revert: as saved")
        },
        function() {
            same(s.brightness, bright0, "the profile's brightness back")
            same(bar.height, height0, "the bar as high")
            same(page.mapToItem(null, 0, 0).y, pageAt, "the page where it was")
            same(text("profileBarName"), "Profile: CRT Plus (Built-in)", "the same profile")
            // ---- Save to Profile
            s.brightness = 0.42
            until(function() { return shown("profileBarSave") }, "changed again")
        },
        function() {
            named(bar, "profileBarSave").clicked()
            until(function() { return !s.profileDirty && !shown("profileBarSave") }, "Save to Profile: saved")
        },
        function() {
            same(JSON.parse(s.profilesList.get(rowOf("CRT Plus")).obj_string).brightness, 0.42, "into the profile")
            same(s.brightness, 0.42, "and kept")
            // ---- a custom one, renamed
            s.profilesList.append({ text: "Mine", obj_string: s.composeProfileString(), builtin: false })
            pickProfile(a, "Mine")
            until(function() { return text("profileBarName") === "Profile: Mine (Custom)" }, "a custom profile: " + text("profileBarName"))
        },
        function() {
            s.renameProfile(rowOf("Mine"), "Mine Too")
            until(function() { return text("profileBarName") === "Profile: Mine Too (Custom)" }, "renamed")
        },
        function() {
            // ---- the pane in use
            leaves(a, 0)[0].split(Qt.Horizontal)
            until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "two panes")
        },
        function() { root(a, 0).focusPane(leaves(a, 0)[1]); pickProfile(a, "Cupertino Color"); pause(500) },
        function() {
            same(text("profileBarName"), "Profile: Cupertino Color (Built-in)", "the second pane's")
            root(a, 0).focusPane(leaves(a, 0)[0])
            until(function() { return text("profileBarName") === "Profile: Mine Too (Custom)" }, "the first pane's again: " + text("profileBarName"))
        },
        function() {
            // ---- on Effects and Terminal too
            showTab("Effects")
        },
        function() {
            same(text("profileBarName"), "Profile: Mine Too (Custom)", "on Effects")
            showTab("Terminal")
        },
        function() {
            same(text("profileBarName"), "Profile: Mine Too (Custom)", "on Terminal")
            w.currentTab = w.chatTab
            until(function() { var c = named(w.contentItem, "soundsFromUnfocusedPanes"); return !!c && c.visible }, "Settings > Chat")
        },
        function() {
            same(barOf(), null, "no bar on Chat")
            var c = named(w.contentItem, "soundsFromUnfocusedPanes")
            same([c.text, c.checked, c.enabled].join(), "Play sounds from panes not in focus,false,true", "Chat's Play sounds from panes not in focus: off, as shipped")
            s.mutePrintingSounds = true
            same(c.enabled, false, "disabled while muted")
            s.mutePrintingSounds = false
            if (pictures !== "") {
                var path = pictures + "/profilebar-chat.png"
                w.contentItem.children[0].grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
            }
            pause(300)
        },
        function() { showTab("Appearance") },
        function() {
            // ---- no profile
            s.currentProfileIndex = -1
            until(function() { return text("profileBarName") === "No profile" }, "No profile")
        },
        function() {
            s.brightness = 0.31
            pause(200)
        },
        function() {
            same([shown("profileBarRevert"), shown("profileBarSave")].join(), "false,false", "no buttons for no profile")
            w.close()
        }
    ]
}
