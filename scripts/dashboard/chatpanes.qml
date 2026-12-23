// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

// Chat View panes apart from each other: a profile picked for one leaves
// the others' views as they were, beside it, in another tab and in another
// window; Pane > Chat View Look is the focused pane's own, Settings > Chat's
// the look of the panes that picked none, kept with the pane in its split
// tree, put back with a closed tab and taken along to another window; the
// view's zoom kept over a profile and back, and the terminal's, in the pane
// zoomed alone, the saved profile not written, its saved size once saved
// at another.
import QtQuick
DashboardDriver {
    id: t
    property var ais: []
    property var views: []
    property var counts: []
    property var ids: []
    property var scrolls: []
    property var moved: null
    property real scale0: 0
    property real zoomed: 0
    property real kept: 0
    property int savedRow: -1
    function profileString(name) {
        var list = app.appSettings.profilesList
        for (var i = 0; i < list.count; i++) if (list.get(i).text === name) return list.get(i).obj_string
        return ""
    }
    readonly property var looks: ["crtPlus", "profileColors", "profileFont"]
    // What a view redraws its cards for.
    readonly property var watched: ["_textLook", "_palette", "_colorLook", "_terminalColors", "_fg", "_bg", "look", "_measureKey", "_loaded", "_viewColor"]
    function idOf(n) { return "6565656" + n + "-aaaa-4bbb-8ccc-eeeeeeeeeeee" }
    function bubbles(v) { return all(v, function(i) { return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer") && i.visible }, false) }
    function start(leaf, n) { type(leaf, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + idOf(n) + " 60000 0\n") }
    // As Window > Profiles picks one (WindowMenu.qml).
    function pickProfile(win, name) {
        var list = app.appSettings.profilesList
        for (var i = 0; i < list.count; i++)
            if (list.get(i).text === name) {
                win.profileSettings.currentProfileIndex = i
                tabsOf(win).loadProfileForCurrentTab(list.get(i).obj_string)
                return true
            }
        return check(false, "a built-in profile " + name)
    }
    function ticks(win) { return win.paneActions.repliesLookActions.map(function(action) { return action.checked }).join(" ") }
    function pickLook(win, look) { win.paneActions.repliesLookActions[looks.indexOf(look)].trigger() }
    function watch() {
        counts = views.map(function() { var c = {}; watched.forEach(function(k) { c[k] = 0 }); return c })
        ids = views.map(function(v) { return bubbles(v) })
        scrolls = views.map(function(v) { return v.feed.contentY })
    }
    function changes(v) { return watched.filter(function(k) { return counts[v][k] > 0 }).map(function(k) { return k + " " + counts[v][k] }).join(", ") }
    /// The panes other than the first: nothing redrawn, the same cards at
    /// the same place.
    function othersAsTheyWere(what) {
        check(changes(0) !== "", what + ": the pane picked for redrawn")
        for (var v = 1; v < views.length; v++) {
            same(changes(v), "", what + ": pane " + v + " not redrawn")
            var now = bubbles(views[v])
            check(ais[v].terminal.repliesView === views[v] && now.length === ids[v].length && now.every(function(b, i) { return b === ids[v][i] }),
                  what + ": pane " + v + ", the same view and cards")
            same(views[v].feed.contentY, scrolls[v], what + ": pane " + v + ", at the same place")
        }
    }
    function zoomKept(look) {
        return [
            function() {
                ais[0].terminal.repliesLook = look
                until(function() { return views[0].look === look }, look)
            },
            function() { views[0].actualSize(); views[0].zoomBy(2); pause(300) },
            function() { moved = views[0].textSize; pickProfile(a, "Cupertino Color"); pause(600) },
            function() { pickProfile(a, "CRT Plus"); pause(600) },
            function() {
                same(views[0].textSize, moved, look + ": zoomed in, another profile and back: the same size")
                views[0].actualSize()
            }
        ]
    }

    steps: [].concat([
        function() { a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "two panes") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a second tab") },
        function() { app.createWindow(""); until(function() { return app.windows.length === 2 && ready(app.windows[1], 0) }, "another window") },
        function() {
            ais = [leaves(a, 0)[0], leaves(a, 0)[1], leaves(a, 1)[0], leaves(app.windows[1], 0)[0]]
            for (var i = 0; i < ais.length; i++) start(ais[i], i)
            until(function() { return ais.every(function(l) { return l.terminal.aiRunning }) }, "four AI tools")
        },
        function() {
            app.appSettings.repliesLook = "profileColors"
            ais.forEach(function(l) { l.terminal.repliesOnly = true })
            probe.activate(a)
            until(function() { return ais.every(function(l) { var v = l.terminal.repliesView; return !!v && v._loaded }) }, "four Chat Views")
        },
        function() {
            views = ais.map(function(l) { return l.terminal.repliesView })
            for (var v = 0; v < views.length; v++)
                for (var i = 0; i < 10; i++) {
                    views[v]._put({ at: 1000 + i * 10, replyAt: -1, mine: true, sender: "You", text: "Q" + i, woken: false, ended: true,
                                    fresh: false, command: false, output: "", when: Date.now() })
                    views[v]._put({ at: 1000 + i * 10, replyAt: 1001 + i * 10, mine: false, sender: "",
                                    text: "Answer " + i + " with `code` and **bold**:\n\n```js\nvar x = " + i + "\n```", woken: false, ended: true,
                                    fresh: false, command: false, output: "", when: Date.now() })
                }
            pause(800)
        },
        function() {
            for (var v = 0; v < views.length; v++) (function(v) {
                watched.forEach(function(k) { views[v][k + "Changed"].connect(function() { counts[v][k]++ }) })
            })(v)
            tabsOf(a).currentIndex = 0
            pause(300)
        },
        function() { root(a, 0).focusPane(ais[0]); pause(300) },
        // ---- a profile picked for one pane: the others as they were
        function() {
            check(root(a, 0).focusedLeaf() === ais[0], "the first pane focused")
            watch()
            pickProfile(a, "Cupertino Color")
            pause(1000)
        },
        function() { othersAsTheyWere("Cupertino Color for the first"); watch(); pickProfile(a, "CRT Plus"); pause(1000) },
        function() { othersAsTheyWere("CRT Plus again"); app.appSettings.repliesLook = "profileFont"; pause(800) },
        function() { watch(); pickProfile(a, "Cupertino Color"); pause(1000) },
        function() { othersAsTheyWere("in the terminal's font"); watch(); pickProfile(a, "CRT Plus"); pause(1000) },
        function() { othersAsTheyWere("in the terminal's font, back"); app.appSettings.repliesLook = "profileColors"; pause(800) },
        // ---- Pane > Chat View Look: the focused pane's own
        function() {
            same(views.map(function(v) { return v.look }).join(" "), "profileColors profileColors profileColors profileColors", "every pane in Settings' look")
            same(ticks(a), "false true false", "the menu ticks it")
            pickLook(a, "crtPlus")
            same(views.map(function(v) { return v.look }).join(" "), "crtPlus profileColors profileColors profileColors",
                 "CRT Plus picked: the focused pane's alone")
            same(app.appSettings.repliesLook, "profileColors", "Settings' as it was")
            same(ticks(a), "true false false", "the menu ticks the focused pane's")
            root(a, 0).focusPane(ais[1])
            pause(300)
        },
        function() {
            same(ticks(a), "false true false", "the other pane focused: the menu ticks its own")
            app.appSettings.repliesLook = "profileFont"
            same(views.map(function(v) { return v.look }).join(" "), "crtPlus profileFont profileFont profileFont",
                 "Settings' changed: the panes that picked none follow, the one that picked keeps it")
            same(ticks(a), "false false true", "and the menu ticks it for the pane focused")
            pickLook(a, "profileFont")
            app.appSettings.repliesLook = "profileColors"
            same(views[1].look, "profileFont", "one picked the same as Settings' is kept as its own")
            ais[1].terminal.repliesLook = ""
            same(views[1].look, "profileColors", "none of its own: Settings' again")
            // ---- saved with the pane
            var tree = root(a, 0).captureSplitTree()
            var leavesSaved = JSON.stringify(tree).match(/"repliesLook":"[a-zA-Z]+"/g) || []
            same(leavesSaved.join(" "), "\"repliesLook\":\"crtPlus\"", "saved in the split tree: the pane's that picked one alone")
            var read = {}
            ais[0]._restoreChatFrame(read, { repliesLook: "profileFont" })
            same(read.repliesLook, "profileFont", "read back")
            ais[0]._restoreChatFrame(read, { repliesLook: "<style>" })
            same(read.repliesLook, "", "not one of the looks: none")
            ais[0]._restoreChatFrame(read, {})
            same(read.repliesLook, "", "a tree saved before it: none")
            // ---- put back with a closed tab
            tabsOf(a).currentIndex = 1
            pause(300)
        },
        function() {
            pickLook(a, "profileFont")
            same(views[2].look, "profileFont", "the second tab's pane picked one")
            tabsOf(a).closeTab(1)
            until(function() { return a.tabCount === 1 }, "it closed")
        },
        function() {
            a.paneActions.reopenClosedTabAction.trigger()
            until(function() { return a.tabCount === 2 && ready(a, 1) }, "it put back")
        },
        function() {
            same(leaves(a, 1)[0].terminal.repliesLook, "profileFont", "put back: its look with it")
            // ---- taken along to another window
            moved = leaves(a, 1)[0].terminal
            tabsOf(a).moveTabToNewWindow(1)
            until(function() { return app.windows.length === 3 && a.tabCount === 1 }, "the tab in a window of its own")
        },
        function() {
            var leaf = leaves(app.windows[2], 0)[0]
            check(!!leaf && leaf.terminal === moved, "the same pane")
            same(moved.repliesLook, "profileFont", "moved: its look with it")
            same(views[0].look + " " + views[1].look, "crtPlus profileColors", "the first tab's as they were")
            ais[0].terminal.repliesLook = ""
            root(a, 0).focusPane(ais[0])
            pause(300)
        }
    ],
    // ---- the view's zoom over another profile and back
    zoomKept("crtPlus"), zoomKept("profileColors"), zoomKept("profileFont"),
    // ---- the terminal's zoom over another profile and back
    [
        function() {
            ais.forEach(function(l) { if (l.terminal) l.terminal.repliesOnly = false })
            root(a, 0).focusPane(ais[0])
            pause(600)
        },
        function() {
            pickProfile(a, "CRT Plus")
            moved = { saved: profileString("CRT Plus"), other: ais[1].paneProfileSettings.fontScaling }
            t.scale0 = ais[0].paneProfileSettings.fontScaling
            a.paneActions.zoomIn.trigger()
            a.paneActions.zoomIn.trigger()
            pause(300)
        },
        function() {
            t.zoomed = ais[0].paneProfileSettings.fontScaling
            check(t.zoomed > t.scale0, "the terminal zoomed in: " + t.scale0 + " to " + t.zoomed)
            check(app.appSettings.profileDirty, "the profile shown as changed, as a zoom does")
            pickProfile(a, "Cupertino Color")
            pause(500)
        },
        function() {
            same(ais[0].paneProfileSettings.fontScaling, JSON.parse(profileString("Cupertino Color")).fontScaling, "another profile: its own size")
            pickProfile(a, "CRT Plus")
            pause(500)
        },
        function() {
            same(ais[0].paneProfileSettings.fontScaling, t.zoomed, "back: the zoom it had there")
            same(a.profileSettings.fontScaling, t.zoomed, "the window's too")
            check(app.appSettings.profileDirty, "shown as changed, as after the zoom")
            same(profileString("CRT Plus"), moved.saved, "the saved profile not written")
            same(ais[1].paneProfileSettings.fontScaling, moved.other, "the pane beside it as it was")
            // Picked again, the zoom still kept.
            pickProfile(a, "Cupertino Color")
            pause(300)
        },
        function() { pickProfile(a, "CRT Plus"); pause(300) },
        function() {
            same(ais[0].paneProfileSettings.fontScaling, t.zoomed, "left and back again: still")
            // ---- a pane not zoomed: the saved size
            root(a, 0).focusPane(ais[1])
            pause(500)
        },
        function() { pickProfile(a, "CRT Plus"); pause(300) },
        function() { pickProfile(a, "Cupertino Color"); pause(300) },
        function() { pickProfile(a, "CRT Plus"); pause(300) },
        function() {
            same(ais[1].paneProfileSettings.fontScaling, JSON.parse(profileString("CRT Plus")).fontScaling, "a pane not zoomed: the saved size")
            // ---- the profile saved with another size since: its size
            root(a, 0).focusPane(ais[0])
            pause(500)
        },
        function() {
            pickProfile(a, "Cupertino Color")
            var list = app.appSettings.profilesList
            for (var i = 0; i < list.count; i++)
                if (list.get(i).text === "CRT Plus") {
                    t.savedRow = i
                    var edited = JSON.parse(list.get(i).obj_string)
                    edited.fontScaling = 1.2
                    list.setProperty(i, "obj_string", JSON.stringify(edited))
                }
            pause(300)
        },
        function() { pickProfile(a, "CRT Plus"); pause(500) },
        function() {
            same(ais[0].paneProfileSettings.fontScaling, 1.2, "the profile saved since at another size: that size")
            app.appSettings.profilesList.setProperty(t.savedRow, "obj_string", moved.saved)
            pause(10)
        },
        // ---- another loaded from Settings and zoomed there: its zoom is not
        // the one kept for the profile picked before it
        function() { pickProfile(a, "Cupertino Color"); pause(300) },
        function() { pickProfile(a, "CRT Plus"); pause(300) },
        function() {
            t.kept = ais[0].paneProfileSettings.fontScaling
            var list = app.appSettings.profilesList
            for (var i = 0; i < list.count; i++) if (list.get(i).text === "Cupertino Color") app.appSettings.loadProfile(i)
            pause(500)
        },
        function() {
            for (var i = 0; i < 5; i++) a.paneActions.zoomIn.trigger()
            pause(300)
        },
        function() {
            check(ais[0].paneProfileSettings.fontScaling !== t.kept, "the one from Settings at another size: " + ais[0].paneProfileSettings.fontScaling)
            pickProfile(a, "CRT Plus")
            pause(500)
        },
        function() { same(ais[0].paneProfileSettings.fontScaling, t.kept, "another loaded from Settings since: this one's own zoom") }
    ],
    [function() { check(ais.every(function(l) { return !l.terminal || l.terminal.aiRunning }), "the tools still running") }])
}
