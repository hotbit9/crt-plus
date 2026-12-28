// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Settings > Chat and the Chat Frame round a pane's Chat View. The
// tab: between AI and Speech; its look, which Pane > Chat View Look changes too,
// each showing the other's; its Text Size, which the view's text starts from
// in the system's font and not in the terminal's, Zoom In and Actual Text
// Size going from it and back to it; Speech Settings… going to the Speech tab;
// its Chat Frame's controls, each changing its appSettings.chatFrame* and
// showing a change of it. The frame: none at Size 0, as shipped, and nothing
// to drag then (not the terminal's frame under the view); drawn round the
// view, what the view shows inside it, a flat solid one read back from the
// window's pixels in its color, past its inner corners too. Dragging a corner
// of it gives the pane a Size of its own, with Command held a Radius, as a
// browser pane's frame; a double click, Pane > Reset Frame or a change of
// Settings' takes it back to Settings'. The terminal keeps its profile's frame
// and its own: with the view off, a drag and Reset Frame change the
// terminal's and leave the chat's, and with it on again, the chat's is as it
// was. Kept in the split tree apart from the terminal's, and read back with a
// closed tab put back; the settings saved and read back, out of range kept in
// range. Its AI tool is ai-standin.zsh, sent a prompt from the box. Each look
// drawn with a frame into PICTURES when set, the Settings tab too. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "77777777-8888-4999-8aaa-dddddddddddd"
    readonly property string pictures: probe.env("PICTURES")
    readonly property var s: app.appSettings
    readonly property var w: app.settingsWindow
    property var ai: null
    property var ps: null
    property real side0: 0
    property real radius0: 0
    property real ownSize: -1
    property real ownRadius: -1

    function control(name) { return named(w.contentItem, name) }
    function leftOf(i) { return i.mapToItem(view, 0, 0).x }
    function rightOf(i) { return i.mapToItem(view, i.width, 0).x }
    function topOf(i) { return i.mapToItem(view, 0, 0).y }
    function bottomOf(i) { return i.mapToItem(view, 0, i.height).y }
    function near(a, b, by) { return Math.abs(a - b) <= by }
    function chatSettings() {
        return [s.repliesLook, s.repliesTextSize, s.chatFrameSize, s.chatFrameTopBottom, s.chatFrameColor, s.chatFrameShininess,
                s.chatFrameSolid, s.chatFrameFlat, s.chatFrameRadius].join(" ")
    }
    function radios() {
        return ["chatLookCrtPlus", "chatLookProfileColors", "chatLookProfileFont"].map(function(n) { return control(n).checked }).join(" ")
    }
    function menuTicks() { return a.paneActions.repliesLookActions.map(function(action) { return action.checked }).join(" ") }
    readonly property var looks: ["crtPlus", "profileColors", "profileFont"]
    function pickLook(look) { a.paneActions.repliesLookActions[looks.indexOf(look)].trigger() }
    // The Chat Frame's sliders, Size, Top/bottom, Radius and Shininess, its
    // checkboxes and its color button.
    function frameSliders() { return all(control("chatFrame"), function(i) { return i.maxMultiplier !== undefined }, false) }
    function frameBox(text) { return all(control("chatFrame"), function(i) { return i.checkState !== undefined && i.text === text }, true)[0] }
    function colorButton() { return all(control("chatFrame"), function(i) { return i.colorSelected !== undefined }, true)[0] }
    function typeAndSend(text) {
        view.promptBox.text = text
        probe.key(a, Qt.Key_Return)
    }
    function bubbleOf(text) {
        return all(view, function(i) { return i.objectName === "repliesAnswer" && i.visible && i.text === text }, true)[0] || null
    }
    /// The color drawn at (x, y) of `item`, as [r, g, b].
    function pixel(item, x, y) {
        var bytes = new Uint8Array(probe.pixelsOf(item))
        var dpr = Math.round(Math.sqrt(bytes.length / 4 / (item.width * item.height)))
        var i = (Math.floor(y * dpr) * Math.round(item.width * dpr) + Math.floor(x * dpr)) * 4
        return [bytes[i + 2], bytes[i + 1], bytes[i]]
    }
    function red(c) { return c[0] > 230 && c[1] < 40 && c[2] < 40 }
    /// The bottom right corner of the frame the pane's corners drag, in the
    /// window: half way across its side and bottom borders.
    function corner() {
        var e = ai._frameEdges
        return ai.mapToItem(null, e.right - e.side / 2, e.bottom - e.ends / 2)
    }
    /// A press on that corner, moved `by` pixels in along its diagonal in
    /// steps, and let go; with Command held for `command`.
    function dragCorner(by, command) {
        var at = corner(), held = command ? 8 : 0
        probe.mouse(a, 0, at.x, at.y, held)
        for (var k = 1; k <= 5; k++) probe.mouse(a, 1, at.x - by * k / 5, at.y - by * k / 5, held)
        probe.mouse(a, 2, at.x - by, at.y - by, held)
    }
    function picture(item, name) {
        if (pictures === "") return
        var path = pictures + "/chat-" + name + ".png"
        item.grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1200; a.height = 800; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },

        // ---- Settings > Chat
        function() {
            var chat = w.chatTab
            check(chat > 0 && w.tabModel[chat].label === "Chat", "a Chat tab in Settings")
            same(chat > 0 ? w.tabModel[chat - 1].key + " " + w.tabModel[chat + 1].key : "", "ai speech", "between AI and Speech")
            same(chatSettings(), "profileColors 12.5 0 1 #ffffff 0.2 false false 0", "appSettings as shipped")
            w.currentTab = chat
            w.show()
            until(function() { return !!control("chatLookCrtPlus") && control("chatLookCrtPlus").visible }, "the tab shown")
        },
        function() {
            same(radios(), "false true false", "its look: Profile Colors, as shipped")
            control("chatLookCrtPlus").clicked()
            same(s.repliesLook, "crtPlus", "CRT Plus picked: appSettings")
            same(menuTicks(), "true false false", "and Pane > Chat View Look ticks it")
            same(radios(), "true false false", "the tab shows it")
            pickLook("profileFont")
            same(radios() + " " + s.repliesLook, "true false false crtPlus", "one picked in Pane > Chat View Look: the pane's, Settings' as it was")
            var pane = leaves(a, 0)[0].terminal
            same(pane.repliesLookShown + " " + menuTicks(), "profileFont false false true", "the pane shows it, the menu ticks it")
            control("chatLookProfileColors").clicked()
            same(s.repliesLook + " " + pane.repliesLookShown + " " + menuTicks(), "profileColors profileFont false false true",
                 "Settings' changed: the pane keeps the one it picked")
            pane.repliesLook = ""
            same(pane.repliesLookShown + " " + menuTicks(), "profileColors false true false", "none of its own: Settings'")

            var size = control("chatTextSize")
            same(size.value, 12.5, "Text Size: 12.5, as shipped")
            size.value = 15
            same(s.repliesTextSize, 15, "Text Size moved: appSettings")
            s.repliesTextSize = 10
            same(size.value, 10, "and shows a change of it")
            control("chatTextSizeReset").clicked()
            same(s.repliesTextSize + " " + size.value, "12.5 12.5", "Default: 12.5 again")

            var sliders = frameSliders()
            same(sliders.length, 4, "the frame's Size, Top/bottom, Radius and Shininess")
            same(sliders.map(function(x) { return x.value }).join(" "), "0 1 0 0.2", "showing appSettings as shipped")
            sliders[0].value = 0.4
            sliders[1].value = 0.5
            sliders[2].value = 0.25
            sliders[3].value = 0.6
            frameBox("Solid color").checked = true
            frameBox("Flat").checked = true
            colorButton().colorSelected("#ff0000")
            same(chatSettings(), "profileColors 12.5 0.4 0.5 #ff0000 0.6 true true 0.25", "each of the frame's controls changes its appSettings")
            s.chatFrameSize = 0.3; s.chatFrameTopBottom = 0.8; s.chatFrameRadius = 0.1; s.chatFrameShininess = 0.3
            s.chatFrameSolid = false
            same(sliders.map(function(x) { return x.value }).join(" ") + " " + frameBox("Solid color").checked + " " + frameBox("Flat").checked,
                 "0.3 0.8 0.1 0.3 false false", "and shows a change of them, Flat off with Solid color")
            picture(w.contentItem.children[0], "settings")
            pause(300)
        },
        function() {
            control("chatSpeechSettings").clicked()
            same(w.currentTab, w.speechTab, "Speech Settings… opens the Speech tab")
            w.close()
            s.chatFrameSize = 0; s.chatFrameTopBottom = 1; s.chatFrameRadius = 0; s.chatFrameShininess = 0.2
            s.chatFrameSolid = false; s.chatFrameFlat = false; s.chatFrameColor = s.defaultChatFrameColor
            same(chatSettings(), "profileColors 12.5 0 1 #ffffff 0.2 false false 0", "as shipped again")
        },

        // ---- the view
        function() {
            ai = leaves(a, 0)[0]
            ps = ai.paneProfileSettings
            // Its Chat View with no frame but its own, and its colors as
            // they are (chateffects has a profile's frame and effects).
            ps.loadFromString(noEffects(ps.composeProfileString()))
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 600000 300 pictures\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            typeAndSend("quick hello")
            until(function() { return !!bubbleOf("Answer 1: quick hello") }, "an answer")
        },
        function() {
            // ---- its text's size
            same(view.textSize, 12.5, "the view's text at Settings' size")
            s.repliesTextSize = 15
            same(view.textSize, 15, "and at another")
            view.zoomBy(1)
            same(view.textSize, 16.5, "Zoom In: a tenth larger")
            view.actualSize()
            same(view.textSize, 15, "Actual Text Size: Settings' again")
            pickLook("profileFont")
            var own = view.textSize
            s.repliesTextSize = 11
            same(view.textSize, own, "the terminal's font: the terminal's size, not Settings'")
            pickLook("profileColors")
            s.repliesTextSize = 12.5

            // ---- no frame as shipped
            var f = view.frame
            same(!!f && f.framed, false, "no frame at Size 0")
            same(leftOf(view.feed) + " " + rightOf(view.feed) + " " + topOf(view.feed), "0 " + view.width + " 0", "the replies from the view's edges")
            same(ai._frameEdges ? ai._frameEdges.side : -1, 0, "nothing to drag: not the terminal's frame under the view")
            same(ai.hasOwnFrame, false, "no frame of the pane's own")

            // ---- a frame
            s.chatFrameSize = 0.5; s.chatFrameRadius = 0.2
            pause(300)
        },
        function() {
            var f = view.frame
            check(f.framed && f.frameSide > 4, "a frame at Size 0.5: its sides " + f.frameSide)
            same(f.frameTopBottom, f.frameSide, "its top and bottom as thick, at Top/bottom 1")
            same(f.innerRadius, 24, "its inner corners at Radius 0.2: 24 pixels")
            same([leftOf(view.feed), rightOf(view.feed), topOf(view.feed)].join(" "),
                 [f.frameSide, view.width - f.frameSide, f.frameTopBottom].join(" "), "the replies inside it")
            var box = named(view, "repliesPromptArea")
            check(bottomOf(box) <= view.height - f.frameTopBottom && leftOf(box) >= f.frameSide && rightOf(box) <= view.width - f.frameSide,
                  "the prompt box inside it")
            var e = ai._frameEdges, at = view.mapToItem(ai, 0, 0)
            check(!!e && e.side === f.frameSide && e.ends === f.frameTopBottom && e.radius === f.innerRadius && e.scale === 1,
                  "the corners to drag: the chat frame's")
            same([e.left, e.top, e.right - e.left, e.bottom - e.top].join(" "), [at.x, at.y, view.width, view.height].join(" "), "where the view is")
            s.chatFrameSolid = true; s.chatFrameFlat = true; s.chatFrameColor = "#ff0000"
            pause(300)
        },
        function() {
            var f = view.frame
            var band = pixel(view, f.frameSide / 2, view.height / 2), inside = pixel(view, f.frameSide + 6, view.height / 2)
            var past = pixel(view, f.frameSide + 2, f.frameTopBottom + 2)
            check(red(band), "a flat solid red frame drawn red: " + band)
            check(!red(inside), "the view inside it: " + inside)
            check(red(past), "past its inner corner too: " + past)
            // A picture is taken as the view is next drawn: nothing changes
            // before it is.
            picture(view, "flat")
            pause(300)
        },
        function() {
            s.chatFrameSolid = false; s.chatFrameFlat = false; s.chatFrameColor = s.defaultChatFrameColor
            pickLook("crtPlus")
            pause(300)
        },
        function() { picture(view, "crtPlus"); pause(300) },
        function() { pickLook("profileFont"); pause(300) },
        function() { picture(view, "profileFont"); pause(300) },
        function() { pickLook("profileColors"); pause(300) },
        function() { picture(view, "profileColors"); pause(300) },
        function() {
            // ---- dragging its corners
            s.chatFrameSize = 0.3; s.chatFrameRadius = 0.1
            pause(300)
        },
        function() {
            side0 = view.frame.frameSide
            radius0 = view.frame.innerRadius
            same(radius0, 12, "Radius 0.1: 12 pixels")
            dragCorner(20, false)
            check(ai.terminal.chatFrameSize > 0.3, "a corner dragged in: the pane's own Size, " + ai.terminal.chatFrameSize)
            check(near(view.frame.frameSide, side0 + 20, 1), "its frame as much thicker: " + side0 + " to " + view.frame.frameSide)
            same(ai.terminal.chatFrameRadius, -1, "no Radius of its own")
            same(s.chatFrameSize + " " + ps.paneFrameSize + " " + ps.paneScreenRadius, "0.3 -1 -1", "Settings' and the terminal's as they were")
            same(ai.hasOwnFrame + " " + ai.paneFrameSize, "true " + ai.terminal.chatFrameSize, "the pane's own frame: the chat's")
            ownSize = ai.terminal.chatFrameSize
            var side1 = view.frame.frameSide
            dragCorner(10, true)
            check(near(view.frame.innerRadius, radius0 + 10 / (1 - Math.SQRT1_2), 1.5),
                  "with Command held: rounder, its curve's middle following the pointer: " + radius0 + " to " + view.frame.innerRadius)
            same(ai.terminal.chatFrameSize + " " + view.frame.frameSide, ownSize + " " + side1, "its Size as it was")
            same(s.chatFrameRadius + " " + ps.paneScreenRadius, "0.1 -1", "Settings' and the terminal's Radius as they were")
            ownRadius = ai.terminal.chatFrameRadius
            picture(view, "dragged")
            pause(300)
        },
        function() {
            same(a.paneActions.resetFrameAction.enabled, true, "Pane > Reset Frame on")
            a.paneActions.resetFrameAction.trigger()
            same(ai.terminal.chatFrameSize + " " + ai.terminal.chatFrameRadius, "-1 -1", "Reset Frame: Settings' again")
            same(view.frame.frameSide + " " + view.frame.innerRadius, side0 + " " + radius0, "drawn so")
            same(a.paneActions.resetFrameAction.enabled, false, "and Reset Frame off")
            dragCorner(20, false)
            check(ai.terminal.chatFrameSize > 0.3, "dragged again")
            var at = corner()
            // As the Mac hands it to the window, which Qt takes in later.
            probe.clickInView(a, at.x, at.y, false, 0, 2)
            until(function() { return ai.terminal.chatFrameSize === -1 }, "a double click on the corner")
        },
        function() {
            same(ai.terminal.chatFrameSize + " " + view.frame.frameSide, "-1 " + side0, "a double click on the corner: Settings' again")
            dragCorner(20, false)
            dragCorner(10, true)
            check(ai.terminal.chatFrameSize > 0.3 && ai.terminal.chatFrameRadius > 0.1, "a Size and Radius of its own again")
            s.chatFrameSize = 0.35
            same(ai.terminal.chatFrameSize + " " + (ai.terminal.chatFrameRadius > 0.1), "-1 true", "Settings' Size changed: the pane's own Size goes, its Radius stays")
            s.chatFrameRadius = 0.15
            same(ai.terminal.chatFrameRadius, -1, "Settings' Radius changed: its own goes too")
            pause(300)
        },
        function() {
            // ---- the terminal keeps its own frame
            dragCorner(20, false)
            dragCorner(10, true)
            ownSize = ai.terminal.chatFrameSize
            ownRadius = ai.terminal.chatFrameRadius
            check(ownSize > 0.35 && ownRadius > 0.15, "the chat's own Size and Radius: " + ownSize + ", " + ownRadius)
            // The harness's profile has no frame: the terminal's own, as a
            // drag of its frame gives it, set while the view shows.
            ps.paneFrameSize = 0.3
            same(ai.paneFrameSize + " " + view.frame.frameSizeSetting, "0.3 0", "the terminal's own frame: round its chat too")
            pickLook("crtPlus")
            same(ai.paneFrameSize + " " + view.frame.frameSizeSetting, ownSize + " " + ownSize, "in the look Standard: the chat's as it was")
            pickLook("profileColors")
            ai.terminal.repliesOnly = false
            same(ai.paneFrameSize + " " + ai.paneFrameRadius + " " + ai.hasOwnFrame, "0.3 -1 true", "the view off: the terminal's frame, its own")
            var e = ai._frameEdges
            check(!!e && e.side > 0 && e.scale === terminalWindowScale(), "the corners to drag: the terminal's frame: "
                  + (e ? e.side + " " + e.scale + " / " + terminalWindowScale() : e) + ", its profile's Size " + ps._frameSize)
            pause(300)
        },
        function() {
            dragCorner(10, false)
            check(ps.paneFrameSize > 0.3, "a corner dragged: the terminal's own Size, " + ps.paneFrameSize)
            same(ai.terminal.chatFrameSize + " " + ai.terminal.chatFrameRadius, ownSize + " " + ownRadius, "the chat's own as they were")
            a.paneActions.resetFrameAction.trigger()
            same(ps.paneFrameSize, -1, "Reset Frame: the terminal's profile's again")
            same(ai.terminal.chatFrameSize + " " + ai.terminal.chatFrameRadius, ownSize + " " + ownRadius, "the chat's own still")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "the view again")
        },
        function() {
            same(ai.paneFrameSize + " " + ai.paneFrameRadius, ownSize + " " + ownRadius, "the view on again: its own frame as it was")
            same(view.frame.frameSizeSetting + " " + view.frame.radiusSetting, ownSize + " " + ownRadius, "drawn so")

            // ---- kept in the split tree
            var tree = root(a, 0).captureSplitTree()
            same(tree.chatFrameSize + " " + tree.chatFrameRadius, ownSize + " " + ownRadius, "saved in the split tree")
            same(tree.paneFrameSize + " " + tree.paneFrameRadius, "undefined undefined", "apart from the terminal's, which has none")
            ps.paneFrameSize = 0.25
            tree = root(a, 0).captureSplitTree()
            same(tree.paneFrameSize + " " + tree.chatFrameSize, "0.25 " + ownSize, "each its own, the view shown")
            ps.paneFrameSize = -1
            var read = {}
            ai._restoreChatFrame(read, { chatFrameSize: 0.5, chatFrameRadius: 0.25 })
            same(read.chatFrameSize + " " + read.chatFrameRadius, "0.5 0.25", "read back")
            ai._restoreChatFrame(read, { chatFrameSize: 5, chatFrameRadius: "round" })
            same(read.chatFrameSize + " " + read.chatFrameRadius, "-1 -1", "out of range or of the wrong kind: none")
            ai._restoreChatFrame(read, {})
            same(read.chatFrameSize + " " + read.chatFrameRadius, "-1 -1", "a tree saved before them: none")

            // ---- with a closed tab put back
            tabsOf(a).addTab()
            until(function() { return a.tabCount === 2 && ready(a, 1) }, "a second tab")
        },
        function() {
            var other = leaves(a, 1)[0]
            other.terminal.chatFrameSize = 0.6
            other.terminal.chatFrameRadius = 0.4
            tabsOf(a).closeTab(1)
            until(function() { return a.tabCount === 1 }, "it closed")
        },
        function() {
            a.paneActions.reopenClosedTabAction.trigger()
            until(function() { return a.tabCount === 2 && ready(a, 1) }, "it put back")
        },
        function() {
            var back = leaves(a, 1)[0].terminal
            same(back.chatFrameSize + " " + back.chatFrameRadius, "0.6 0.4", "its chat's own frame read back")

            // ---- the settings saved and read back
            var saved = JSON.parse(s.composeSettingsString())
            same([saved.repliesLook, saved.repliesTextSize, saved.chatFrameSize, saved.chatFrameTopBottom, saved.chatFrameColor, saved.chatFrameShininess,
                  saved.chatFrameSolid, saved.chatFrameFlat, saved.chatFrameRadius].join(" "), chatSettings(), "saved")
            saved.repliesTextSize = 13; saved.chatFrameSize = 0.45; saved.chatFrameTopBottom = 0.7; saved.chatFrameColor = "#00ff00"
            saved.chatFrameShininess = 0.5; saved.chatFrameSolid = true; saved.chatFrameFlat = true; saved.chatFrameRadius = 0.3
            s.loadSettingsString(JSON.stringify(saved))
            same(chatSettings(), "profileColors 13 0.45 0.7 #00ff00 0.5 true true 0.3", "read back")
            same(ai.terminal.chatFrameSize + " " + ai.terminal.chatFrameRadius, "-1 -1", "Settings' changed: the pane's own gone")
            saved.repliesTextSize = 100; saved.chatFrameRadius = 7
            s.loadSettingsString(JSON.stringify(saved))
            same(s.repliesTextSize + " " + s.chatFrameRadius, "24 1", "out of range: kept in range")
            saved.repliesTextSize = "big"; saved.chatFrameRadius = "round"
            s.loadSettingsString(JSON.stringify(saved))
            same(s.repliesTextSize + " " + s.chatFrameRadius, "24 1", "of the wrong kind: left out")
        }
    ]
    function terminalWindowScale() { return a.normalizedWindowScale }
}
