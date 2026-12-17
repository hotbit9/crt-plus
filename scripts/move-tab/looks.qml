// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The picture of a pane with the app's own profiles: in its window, in another of
// the same size, and back. All of them with PROFILES=all, else the numbers named
// there. cocoa only.
import QtQuick
Driver {
    id: t
    property var a; property var b; property int at: 0; property var now: ({})
    property string id: ""
    patience: 15000
    function pane(win) { var i = rows(win).indexOf(id); return i < 0 ? null : root(win, i) }
    function picture(win) { var p = pane(win); return { ink: probe.inkOf(p), pixels: probe.pixelsOf(p), w: p.width, h: p.height } }
    function part(i) { return (100 * i.ink.ink / i.ink.pixels).toFixed(2) }
    property var profiles: {
        var only = probe.env("PROFILES"), out = []
        for (var i = 0; i < app.appSettings.profilesList.count; i++)
            if (app.appSettings.profilesList.get(i).obj_string !== "" && (only === "all" || only.split(",").indexOf(String(i)) >= 0)) out.push(i)
        return out
    }
    // What moves by itself cannot be compared.
    function still(profile) {
        var o = JSON.parse(profile)
        for (var e of ["staticNoise", "jitter", "flickering", "horizontalSync", "glowingLine"]) if (o[e] !== undefined) o[e] = 0
        return JSON.stringify(o)
    }
    function perProfile(i) {
        app.appSettings.profilesList.setProperty(i, "obj_string", still(app.appSettings.profilesList.get(i).obj_string))
        var p = app.appSettings.profilesList.get(i)
        return [
            function() { tabsOf(a).defaultProfileString = p.obj_string; tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "a tab with " + p.text) },
            function() {
                id = rows(a)[1]
                pause(500)
            },
            function() { type(leaves(a, 1)[0], "clear; seq 100 112; printf '\\033[?25l'; sleep 1000\r"); pause(1300) },
            function() { now = { before: picture(a) }; pause(1000) },
            function() { now.home = picture(a); same(app.moveTab(a, id, b, -1, null, true), "ok", p.text); pause(1000) },
            function() { now.away = picture(b); app.moveTab(b, id, a, -1, null, true); pause(1000) },
            function() {
                now.back = picture(a)
                var ps = leaves(a, 1)[0].paneProfileSettings
                say(p.text + ": " + now.home.w + "x" + now.home.h + " " + now.away.w + "x" + now.away.h + " by itself " + (100 * probe.differ(now.before.pixels, now.home.pixels) / now.home.ink.pixels).toFixed(2) + " ink % " + part(now.home) + " " + part(now.away) + " " + part(now.back)
                    + "  differing pixels % " + (100 * probe.differ(now.home.pixels, now.away.pixels) / now.home.ink.pixels).toFixed(2) + " " + (100 * probe.differ(now.home.pixels, now.back.pixels) / now.home.ink.pixels).toFixed(2)
                    + "  bloom " + ps.bloom + " burnIn " + ps.burnIn)
                check(probe.differ(now.home.pixels, now.away.pixels) < 0.0005 * now.home.ink.pixels && Math.abs(part(now.home) - part(now.away)) < 3 && Math.abs(part(now.home) - part(now.back)) < 3 && part(now.away) > 0.2, "the same picture there and back")
                tabsOf(a).closeTab(1, true)
                until(function() { return a.tabCount === 1 }, "closed")
            }
        ]
    }
    steps: [
        function() { a = app.windows[0]; a.x = 10; a.y = 40; a.width = 700; a.height = 420; app.createWindow(""); until(function() { return app.windows.length === 2 && ready(a, 0) && ready(app.windows[1], 0) }, "two windows") },
        function() { b = app.windows[1]; b.x = 720; b.y = 40; b.width = 700; b.height = 420; tabsOf(b).addTab(); until(function() { return b.tabCount === 2 && ready(b, 1) }, "b's second") },
        function() { var s = steps.slice(); for (var i of profiles) s = s.concat(perProfile(i)); steps = s; pause(300) }
    ]
}
