// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A pane's Chat View in its profile's frame and with its effects (ChatScreen),
// beside a pane that shows its terminal in the same profile, both an AI tool's
// (ai-standin.zsh): for the built-in profiles below, the frame's corners the
// same on both, the text of its cards read in the window's own picture on what
// it stands on, and a picture of each into PICTURES for a person to compare.
// While the view fades in and out the frame stays as it is, neither gone nor
// drawn twice. A diagram keeps its own colors in Color; the question card is
// drawn with the rest. The look Standard, and a profile with no frame and no
// effects, make no ChatScreen: the view is drawn as it always was; one with
// effects alone has the Chat Frame of Settings round its screen. The pane's
// profile stays the one it had. cocoa only.
import QtQuick
import QtQuick.Controls
import "../../app/qml/utils.js" as Utils
DashboardDriver {
    id: t
    patience: 15000
    readonly property string leftId: "aaaaaaaa-1111-4bbb-8ccc-eeeeeeeeeeee"
    readonly property string rightId: "bbbbbbbb-1111-4bbb-8ccc-eeeeeeeeeeee"
    readonly property string pictures: probe.env("PICTURES")
    property var chat: null     // the pane that shows its Chat View
    property var term: null     // the one beside it, its terminal
    property var worst: ({})    // the farthest a corner's color was from its own while the view faded
    property var corners: []    // the frame's, as they are with no fade
    property int samples: 0
    readonly property string flow: "The flow:\n```mermaid\nflowchart LR\n    A[Start] --> B{Ready?}\n    B -->|yes| C[Ship it]\n    B -->|no| D[Fix it]\n    D --> B\n```"

    function named(v, name) { return v ? all(v, function(i) { return i.objectName === name && i.visible }, true)[0] || null : null }
    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function loadProfile(name) {
        var list = app.appSettings.profilesList
        for (var i = 0; i < list.count; i++)
            if (list.get(i).text === name) { chat.paneProfileSettings.loadFromString(list.get(i).obj_string); term.paneProfileSettings.loadFromString(list.get(i).obj_string); return true }
        return check(false, "a built-in profile " + name)
    }
    function picture(name) {
        if (pictures === "") return
        check(probe.pictureOfWindow(a, 0, 0, a.width, a.height, pictures + "/" + name + ".png"), "a picture: " + name)
    }
    function standIn(leaf, id) {
        type(leaf, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + id + " 1000 0 pictures\n")
    }
    /// What draws the view of `leaf` through the shaders; null for none.
    function screenOf(leaf) {
        return all(leaf.terminal.parent, function(i) { return i.borderSide !== undefined && i.curvature !== undefined && i.screen !== undefined }, false)[0] || null
    }
    /// Points of the frame of `leaf`: `far` in from its corners, and from the
    /// middle of its sides.
    function framePoints(leaf, far) {
        var i = leaf.terminal, w = i.width, h = i.height, out = []
        var at = [[far, far], [w - far, far], [far, h - far], [w - far, h - far], [far, h / 2], [w - far, h / 2]]
        for (var k = 0; k < at.length; k++) { var p = i.mapToItem(null, at[k][0], at[k][1]); out.push(Qt.point(p.x, p.y)) }
        return out
    }
    function apart(x, y) {
        var c = Qt.color(x), d = Qt.color(y)
        return Math.round(255 * Math.max(Math.abs(c.r - d.r), Math.abs(c.g - d.g), Math.abs(c.b - d.b)))
    }
    function farthest(x, y) { var m = 0; for (var i = 0; i < x.length; i++) m = Math.max(m, apart(x[i], y[i])); return m }
    /// How far the text of the last card of `kind` stands from the card, as
    /// they are seen in the window: the farthest 2 of 100 points from the one
    /// in the middle of all by their light.
    function contrastSeen(kind) {
        var of = all(view, function(i) { return i.objectName === kind && i.visible }, false), body = of.length ? named(of[of.length - 1], "repliesBody") : null
        if (!body) return 0
        var points = [], w = Math.min(60, body.contentWidth), h = Math.min(18, body.height)
        for (var y = 0; y < h; y += 0.5) for (var x = 0; x < w; x += 0.5) points.push(view.pointer.inWindow(body, x, y))
        var lights = probe.colorsAt(a, points).map(function(c) { return Utils.luminance(Qt.color(c)) }).sort(function(p, q) { return p - q })
        function mean(from, to) { var s = 0; for (var i = from; i < to; i++) s += lights[i]; return s / (to - from) }
        var n = lights.length, few = Math.max(1, Math.round(n / 50)), on = lights[Math.floor(n / 2)], low = mean(0, few), high = mean(n - few, n)
        return Math.max((high + 0.05) / (on + 0.05), (on + 0.05) / (low + 0.05))
    }
    /// The text of the cards as it is seen: an answer's at WCAG's least, or
    /// most of what the profile's own two colors leave; a prompt's as well,
    /// less no more than the profile's light over all of it (ambientLight,
    /// much in E-Ink) takes from an answer's.
    function checkText(name) {
        var p = chat.paneProfileSettings, whole = Utils.contrast(p.fontColor, p.backgroundColor), least = Math.min(4.5, whole * 0.6)
        var mine = contrastSeen("repliesYou"), its = contrastSeen("repliesAnswer"), of = view._palette
        var mineOf = Utils.contrast(of.mineText, of.mineCard), itsOf = Utils.contrast(of.toolText, of.toolCard)
        check(its >= least && mine >= least * Math.min(1, its / itsOf), name + ": the text seen on a prompt's card " + mine.toFixed(1) + ":1 of "
              + mineOf.toFixed(1) + ", on an answer's " + its.toFixed(1) + ":1 of " + itsOf.toFixed(1) + ", the profile's own colors " + whole.toFixed(1) + ":1")
    }
    function readable(name) { return [function() { loadProfile(name); pause(800) }, function() { checkText(name) }] }
    function pictured(name, framed) {
        return [
            function() { loadProfile(name); pause(1500) },
            function() {
                var p = chat.paneProfileSettings
                same(view.screened, p.hasEffects, name + ": drawn through the shaders as it has effects: " + p.hasEffects)
                same(!!screenOf(chat), p.hasEffects, name + ": a ChatScreen")
                same(p.frameSize > 0, framed, name + ": a frame of its own")
                if (framed) {
                    var both = probe.colorsAt(a, framePoints(chat, 6).concat(framePoints(term, 6)))
                    var mine = both.slice(0, 6), its = both.slice(6)
                    check(farthest(mine, its) < 14, name + ": the frame as the terminal's beside it: " + mine + " and " + its)
                }
                checkText(name)
                picture(name.replace(/[^A-Za-z0-9]+/g, "-").toLowerCase())
            }
        ]
    }
    /// The corners of the frame as the view fades, the window drawn each time.
    function sample() {
        var o = view ? view.opacity : -1
        if (o <= 0 || o >= 1) return
        samples++
        var far = farthest(probe.colorsAt(a, framePoints(chat, 6)), corners)
        if (worst.far === undefined || far > worst.far) worst = { far: far, opacity: o }
    }
    Timer { id: sampler; interval: 15; repeat: true; onTriggered: t.sample() }
    steps: [].concat([
        function() { a = app.windows[0]; a.width = 1500; a.height = 860; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { leaves(a, 0)[0].split(Qt.Horizontal); until(function() { return leaves(a, 0).length === 2 && ready(a, 0) }, "a shell beside it") },
        function() {
            chat = leaves(a, 0)[0]; term = leaves(a, 0)[1]
            standIn(chat, leftId); standIn(term, rightId)
            until(function() { return chat.terminal.aiRunning && term.terminal.aiRunning && chat.terminal.aiSession && chat.terminal.aiSession.sessionId === leftId }, "two AI tools")
        },
        function() { type(term, "Show me the frame and the effects\n"); pause(2500) },
        function() {
            probe.reduceMotion(true)
            chat.terminal.repliesLook = "profileColors"
            chat.terminal.repliesOnly = true
            until(function() { view = chat.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            put(1000, -1, true, "Show me the frame and the effects")
            put(1000, 1001, false, "Here they are, as the **terminal** draws them:\n\n| Effect | Setting |\n|---|---|\n| Curvature | 0.25 |\n| Scanlines | on |\n\n```php\nfunction load(Feed $feed) {\n    // keep it short\n    return 42 ?? \"none\";\n}\n```\nA [link](https://example.com) and `code`.")
            put(1010, -1, true, "Thanks")
            put(1010, 1011, false, "Done. The quick brown fox jumps over the lazy dog, 0123456789, to the very edge of the card so that the right side is seen as well.")
            pause(600)
        }
    ], pictured("Mother Ship 6000", true), pictured("Commodore PET", true), pictured("IBM VGA 8x16", true), pictured("Commodore 64", true),
       pictured("E-Ink", false), pictured("Cupertino Color", true), pictured("CRT Plus", false),
       [function() { loadProfile("E-Ink"); chat.paneProfileSettings.ambientLight = 0; pause(1000) }, function() { checkText("E-Ink with no light on it") }],
       ["Amber", "ZX81", "Plasma", "Ghost Terminal", "Sharp X1", "IBM 3278 Reborn", "Boring", "Deep Blue"].reduce(function(all, n) { return all.concat(readable(n)) }, []), [
        // ---- the fade between the two, in a frame, nothing moving
        function() {
            loadProfile("Mother Ship 6000")
            var p = chat.paneProfileSettings
            p.staticNoise = 0; p.jitter = 0; p.glowingLine = 0; p.flickering = 0; p.horizontalSync = 0; p.burnIn = 0; p.blinkingCursor = false
            pause(1500)
        },
        function() {
            corners = probe.colorsAt(a, framePoints(chat, 6))
            probe.reduceMotion(false)
            worst = ({}); samples = 0
            sampler.start()
            chat.terminal.repliesOnly = false
            until(function() { return chat.terminal.repliesView === null || !chat.terminal.repliesView }, "the view faded out")
        },
        function() {
            sampler.stop()
            say("      out: " + samples + " pictures, the farthest " + worst.far + " at opacity " + (worst.opacity || 0).toFixed(2))
            check(samples > 1 && worst.far < 14, "the frame stays as the view fades out")
            same(!!screenOf(chat), false, "no ChatScreen once it has")
            worst = ({}); samples = 0
            chat.terminal.repliesOnly = true
            view = chat.terminal.repliesView
            sampler.start()
            until(function() { view = chat.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "and in again")
        },
        function() {
            sampler.stop()
            say("      in: " + samples + " pictures, the farthest " + worst.far + " at opacity " + (worst.opacity || 0).toFixed(2))
            check(samples > 1 && worst.far < 14, "the frame stays as the view fades in")
            probe.reduceMotion(true)
            // ---- a diagram, Color off and on
            loadProfile("Mother Ship 6000")
            put(2000, -1, true, "Draw the flow")
            put(2000, 2001, false, flow)
            until(function() { var d = named(view, "repliesDiagramPicture"); return !!d && d.visible && !!named(view, "repliesDiagramColor") }, "a diagram drawn")
        },
        function() { pause(1500) },
        function() {
            picture("diagram-default")
            var c = named(view, "repliesDiagramColor"), p = view.parent.transform[0].inWindow(c, c.width / 2, c.height / 2)
            probe.clickInView(a, p.x, p.y, false, 0, 1)
            pause(2500)
        },
        function() {
            var shown = all(view, function(i) { return i._shownColor !== undefined && i.visible }, true)[0]
            check(!!shown && shown._shownColor, "a click where Color is seen: in color")
            picture("diagram-color")
            // ---- a question of the tool's
            view.promptBox.forceActiveFocus()
            view.promptBox.text = "chooses a color"
            probe.key(a, Qt.Key_Return)
            until(function() { var q = named(view, "repliesQuestion"); return !!q && view.question.options && view.question.options.length === 4 }, "the question card")
        },
        function() { pause(1000) },
        function() {
            picture("question")
            // ---- Standard
            chat.terminal.repliesLook = "crtPlus"
            pause(500)
        },
        function() {
            same([view.screened, !!screenOf(chat)].join(), "false,false", "the look Standard: drawn as it is")
            same([view.x, view.y, view.width, view.height].join(), [0, 0, chat.terminal.width, chat.terminal.height].join(), "all of the pane is its")
            picture("standard")
            chat.terminal.repliesLook = "profileFont"
            pause(1000)
        },
        function() {
            same(view.screened, true, "Profile Colors and Font: through the shaders")
            picture("profile-font")
            // ---- Pane > Chat View Look > Profile Effects, this pane's own
            chat._rootPane().focusPane(chat)
            var effects = a.paneActions.repliesEffectsAction
            same([effects.enabled, effects.checked].join(), "true,true", "Profile Effects ticked")
            effects.trigger()
            pause(1000)
        },
        function() {
            var effects = a.paneActions.repliesEffectsAction, node = root(a, 0).captureSplitTree()
            same([effects.checked, view.screened, !!screenOf(chat), chat.terminal.repliesProfileFramed].join(), "false,false,false,false", "off: no frame, no shader")
            same(view.look, "profileFont", "the look as it was")
            same([node.child1.repliesEffects, node.child2.repliesEffects].join(), "false,", "saved with the pane, the other's as it was")
            check(term.terminal.repliesEffects && chat.paneProfileSettings.hasEffects, "its profile and the other pane keep theirs")
            picture("effects-off")
            chat.terminal.repliesLook = "crtPlus"
            same(effects.enabled, false, "nothing to turn on in Standard")
            chat.terminal.repliesLook = "profileFont"
            effects.trigger()
            pause(1000)
        },
        function() {
            same([a.paneActions.repliesEffectsAction.checked, view.screened, !!screenOf(chat)].join(), "true,true,true", "on again")
            // ---- effects, no frame: Settings' Chat Frame round the screen
            var p = chat.paneProfileSettings
            p._frameSize = 0
            app.appSettings.chatFrameSize = 0.5
            pause(1000)
        },
        function() {
            same([view.screened, chat.terminal.repliesProfileFramed].join(), "true,false", "effects with no frame")
            check(view.frame.frameSide > 0 && screenOf(chat).width === chat.terminal.width - 2 * view.frame.frameSide, "the screen inside the Chat Frame: " + view.frame.frameSide)
            picture("chat-frame")
            // ---- neither
            app.appSettings.chatFrameSize = 0
            var p = chat.paneProfileSettings
            var none = { screenCurvature: 0, bloom: 0, burnIn: 0, staticNoise: 0, jitter: 0, glowingLine: 0, flickering: 0, horizontalSync: 0, rgbShift: 0, ambientLight: 0, rasterization: 4 }
            for (var k in none) p[k] = none[k]
            pause(1000)
        },
        function() {
            same([chat.paneProfileSettings.hasEffects, view.screened, !!screenOf(chat)].join(), "false,false,false", "a profile with none: drawn as it is, no shader")
            same([view.x, view.y, view.width, view.height].join(), [0, 0, chat.terminal.width, chat.terminal.height].join(), "all of the pane is its")
            picture("no-effects")
            // ---- its tab moved to a window of its own, burn-in and all
            loadProfile("Mother Ship 6000")
            tabsOf(a).addTab()
            until(function() { return tabsOf(a).count === 2 && ready(a, 1) }, "a second tab")
        },
        function() {
            tabsOf(a).moveTabToNewWindow(0)
            until(function() { return app.windows.length === 2 && ready(app.windows[1], 0) }, "the first in a window of its own")
        },
        function() { a = app.windows[1]; probe.activate(a); pause(2000) },
        function() {
            chat = leaves(a, 0)[0]; term = leaves(a, 0)[1]
            view = chat.terminal.repliesView
            check(!!view && view.screened && view.opacity === 1, "its Chat View there, through the shaders")
            var both = probe.colorsAt(a, framePoints(chat, 6).concat(framePoints(term, 6)))
            check(farthest(both.slice(0, 6), both.slice(6)) < 14, "the frame there too: " + both)
            var cards = all(view, function(i) { return i.objectName === "repliesCard" && i.visible }, false), words = cards[cards.length - 1]
            check(!!words && probe.seenAt(a, words).width > 0, "and its cards are drawn")
            picture("moved")
        }
    ])
}
