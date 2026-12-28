// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Two launches, the second with a profile list one built-in longer: the
// first runs without "Mother Ship 6000", as a version before it did, and
// saves a tab and a split tab's panes with a custom profile and with a
// built-in after it. The next launch restores each with the same profile,
// by its row in the longer list. And the remapping itself, for a layout saved
// before layouts named their rows, and the new built-in's printing on.
import QtQuick
import "../../app/qml/ProfileTools.js" as ProfileTools
Driver {
    id: t
    patience: 15000
    property var a
    readonly property string home: probe.run("printf %s \"$HOME\"")
    readonly property var s: app.appSettings
    function row(name, builtin) {
        for (var i = 0; i < s.profilesList.count; i++) {
            var p = s.profilesList.get(i)
            if (p.text === name && p.builtin === builtin) return i
        }
        return -1
    }
    function nameOf(i) { return i >= 0 && i < s.profilesList.count ? s.profilesList.get(i).text : "none" }
    // The profile named by each tab's row and each of its panes.
    function named() {
        var out = []
        for (var i = 0; i < a.tabCount; i++) {
            out.push("tab " + i + ": " + nameOf(tabsOf(a).tabsModel.get(i).profileIndex))
            leaves(a, i).forEach(function(l, j) { out.push("pane " + i + "." + j + ": " + nameOf(l.paneProfileSettings.currentProfileIndex)) })
        }
        return out.join("; ")
    }
    // As the Profiles menu does.
    function use(name, builtin) {
        var i = row(name, builtin)
        a.profileSettings.currentProfileIndex = i
        tabsOf(a).loadProfileForCurrentTab(s.profilesList.get(i).obj_string)
    }

    steps: probe.env("MOVETAB_LAUNCH") === "2" ? later : first
    function layout(indices, profiles) {
        var state = { windows: [{ tabs: indices.map(function(i) { return { profileIndex: i, splitTree: { type: "leaf", profileIndex: i } } }) }] }
        if (profiles) state.profiles = profiles
        return state
    }
    function indicesOf(state) { return state.windows[0].tabs.map(function(tab) { return tab.profileIndex + "/" + tab.splitTree.profileIndex }).join() }
    property var first: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "a1") },
        function() {
            // ---- the remapping, on its own
            var b = function(text) { return { text: text, builtin: true } }, c = function(text) { return { text: text, builtin: false } }
            var now = [b("CRT Plus"), b("Monochrome Green"), b("Mother Ship 6000"), b("ZX81"), c("----Custom"), c("ZX81"), c("Mine")]
            var old = layout([0, 2, 4, 5])
            check(ProfileTools.remapSavedProfiles(old, now), "a layout saved before it named its rows: moved")
            same(indicesOf(old), "0/0,3/3,5/5,6/6", "each by the list without the new built-in")
            var named = layout([0, 2, 4, 5], [b("CRT Plus"), b("Monochrome Green"), b("ZX81"), c("----Custom"), c("ZX81"), c("Mine")])
            ProfileTools.remapSavedProfiles(named, now)
            same(indicesOf(named), "0/0,3/3,5/5,6/6", "a layout with its rows: by them, a built-in and a custom one of one name apart")
            var gone = layout([2, 9], [b("CRT Plus"), b("Monochrome Green"), c("Gone")])
            ProfileTools.remapSavedProfiles(gone, now)
            same(indicesOf(gone), "-1/-1,-1/-1", "a row gone, and one past the rows: no profile")
            var kept = layout([0, 6], now)
            check(!ProfileTools.remapSavedProfiles(kept, now) && indicesOf(kept) === "0/0,6/6", "the same rows: nothing moved")
            var two = layout([1, 2], [c("----Custom"), c("Twin"), c("Twin")])
            ProfileTools.remapSavedProfiles(two, [b("CRT Plus"), c("----Custom"), c("Twin"), c("Twin")])
            same(indicesOf(two), "2/2,3/3", "two of one name: the first the first, the second the second")
            // ---- the new built-in
            var ms = JSON.parse(s.profilesList.get(row("Mother Ship 6000", true)).obj_string)
            same([ms.slowPrinting, ms.slowPrintingSpeed, ms.slowPrintingLongest, ms.printingSound, ms.printingSoundVolume].join(),
                 "true,60,6,true,0.7", "Mother Ship 6000: printing slowly, with its sound")
            same([ms.fontColor, ms.backgroundColor, ms.fontName].join(), "#7dffb0,#020c07,TERMINESS_SCALED", "its look")
            same(ms.thinkingMessages.split("\n").filter(function(l) { return l.indexOf("THINKING") >= 0 && l.endsWith("…") }).length, 5,
                 "its five thinking messages, each saying so")
            check(ProfileTools.checkSettings(JSON.stringify({ slowPrinting: ms.slowPrinting, printingSound: ms.printingSound,
                                                              thinkingMessages: ms.thinkingMessages, compactingMessage: ms.compactingMessage })).ok,
                  "keys the AI tools know")
        },
        function() {
            var gone = row("Mother Ship 6000", true)
            check(gone > 0, "the built-in in the list, row " + gone)
            s.profilesList.remove(gone)
            app.remapProfileIndices(gone)
            if (s.currentProfileIndex > gone) s.currentProfileIndex--
            s.appendCustomProfile("Mine", s.profilesList.get(0).obj_string.replace(/"fontColor":\s*"[^"]*"/, '"fontColor": "#ff00ff"'))
            s.storeCustomProfiles()
            use("Mine", false)
        },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a2") },
        function() { root(a, 1).split(Qt.Horizontal); until(function() { return leaves(a, 1).length === 2 && ready(a, 1) }, "a2 split") },
        function() {
            use("ZX81", true)
            var before = named()
            check(/^tab 0: Mine; pane 0.0: Mine; tab 1: ZX81;.* ZX81$/.test(before), "the profiles, before: " + before)
            probe.run("printf %s '" + named() + "' > \"$HOME/want.txt\"")
            done("first launch done")
        }
    ]
    property var later: [
        function() { until(function() { return app.windows.length === 1 || app.restoreDialogLoader.active }, "the layout, or the question") },
        function() {
            if (app.restoreDialogLoader.active) app.restoreDialogLoader.item.restoreRequested()
            until(function() { a = app.windows[0]; return app.windows.length === 1 && a.tabCount === 2 && ready(a, 0) && ready(a, 1) }, "the window with its tabs")
        },
        function() { pause(1500) },
        function() {
            check(row("Mother Ship 6000", true) > 0, "the built-in in the list now")
            same(named(), probe.readFile(home + "/want.txt"), "each tab and pane with its profile, after")
            done("PASSED")
        }
    ]
}
