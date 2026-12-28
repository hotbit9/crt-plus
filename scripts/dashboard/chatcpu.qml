// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
import QtQuick
// What a Chat View drawn through its profile's shaders (ChatScreen) costs, in
// CPU time of this program and in frames its window draws, beside its terminal
// in the same profile, and the same view with no effects: at rest, and while a
// reply prints. In profiles with no frame and no effects, with some that do
// not move, and with some that do. cocoa only.
//   SECONDS_EACH=<n>   how long each at rest is measured, 6 by default
DashboardDriver {
    id: t
    readonly property string chatId: "dddddddd-1111-4bbb-8ccc-eeeeeeeeeeee"
    readonly property int each: (Number(probe.env("SECONDS_EACH")) || 6) * 1000
    patience: each + 20000
    property var pane: null
    property var from: null; property double since: 0
    property int frames: 0; property int framesFrom: 0
    property var rest: ({})
    property int turns: 0
    readonly property string longReply: {
        var s = ""
        for (var i = 0; i < 12; i++) s += "Paragraph " + i + ": the quick brown fox jumps over the lazy dog, and then again, with **some words** in bold and `code` in it.\n\n"
        return s
    }
    // Every effect off, then those of `on`.
    readonly property var off: ({ screenCurvature: 0, _frameSize: 0, bloom: 0, burnIn: 0, staticNoise: 0, jitter: 0, glowingLine: 0, flickering: 0,
                                  horizontalSync: 0, rgbShift: 0, ambientLight: 0, blinkingCursor: false, rasterization: 4 })
    function profile(on) {
        var p = pane.paneProfileSettings
        for (var k in off) if (p[k] !== undefined) p[k] = off[k]
        for (var m in on) p[m] = on[m]
    }
    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function start() { from = probe.useOfDashboard(a); framesFrom = frames; since = Date.now() }
    function took(what) {
        var ms = Date.now() - since, cpu = (probe.useOfDashboard(a).app - from.app) / ms * 100, f = (frames - framesFrom) / ms * 1000
        say(what + ": " + cpu.toFixed(1) + "% of a core, " + f.toFixed(1) + " frames a second")
        return { cpu: cpu, frames: f }
    }
    function measured(name, on, moves) {
        return [
            function() {
                profile(on)
                pane.terminal.repliesOnly = false
                pane.terminal.forceActiveFocus()
                pause(4000)
            },
            function() { start(); pause(each) },
            function() {
                rest[name + " terminal"] = took(name + ", its terminal at rest")
                pane.paneProfileSettings.blinkingCursor = true
                pause(1000)
            },
            function() { start(); pause(each) },
            function() {
                took(name + ", its terminal with a blinking cursor")
                pane.paneProfileSettings.blinkingCursor = false
                pane.terminal.repliesOnly = true
                until(function() { view = pane.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View")
            },
            function() {
                same(view.screened, name !== "no effects", name + ": drawn through the shaders where it has any")
                put(1000, -1, true, "Go on")
                put(1000, 1001, false, longReply)
                view.forceActiveFocus()
                view.promptBox.focus = false
                pause(4000)
            },
            function() { start(); pause(each) },
            function() {
                var r = took(name + ", its Chat View at rest"), base = rest[name + " terminal"]
                if (!moves) check(r.frames < 0.5, name + ": nothing drawn at rest")
                check(r.cpu < base.cpu + 3, name + ": no dearer than its terminal")
                view.promptBox.forceActiveFocus()
                pause(1000)
            },
            function() { start(); pause(each) },
            function() {
                took(name + ", with its prompt box's caret blinking")
                view.promptBox.focus = false
                pane.paneProfileSettings.slowPrinting = true
                var at = 2000 + ++t.turns * 10
                view._take({ turns: [{ at: at, prompt: "And then?", ended: true, replies: [{ at: at + 1, text: longReply }] }], queued: [] })
                check(view.printing, name + ": a reply printing")
                start()
                pause(3000)
            },
            function() { took(name + ", a reply printing" + (view.printing ? "" : ", done meanwhile")); pause(8000) }
        ]
    }
    steps: [].concat([
        function() { a = app.windows[0]; a.width = 1200; a.height = 800; probe.activate(a); a.frameSwapped.connect(function() { t.frames++ }); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            pane = leaves(a, 0)[0]
            type(pane, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + chatId + " 1000 0\n")
            until(function() { return pane.terminal.aiRunning && pane.terminal.aiSession && pane.terminal.aiSession.sessionId === chatId }, "an AI tool")
        },
        function() { pane.terminal.repliesLook = "profileColors"; pause(500) }
    ], measured("no effects", {}, false),
       measured("a frame, curved, with scanlines and bloom", { screenCurvature: 0.3, _frameSize: 0.4, bloom: 0.5, rasterization: 1 }, false),
       measured("the same with burn-in", { screenCurvature: 0.3, _frameSize: 0.4, bloom: 0.5, rasterization: 1, burnIn: 0.4 }, false),
       measured("the same moving", { screenCurvature: 0.3, _frameSize: 0.4, bloom: 0.5, rasterization: 1, burnIn: 0.4, staticNoise: 0.2, jitter: 0.2, flickering: 0.2, glowingLine: 0.2, horizontalSync: 0.1 }, true))
}
