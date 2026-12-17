// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A tab with a web page, an editor with a change not saved and a simulator pane
// goes to a window of its own and back: the page is not loaded again, the editor
// keeps its change, undo, cursor and place, each native view lies over its pane,
// and the title bar's buttons of both windows show what is there. cocoa only.
import QtQuick
Driver {
    id: t
    property var a; property var b
    property string home: probe.run("printf %s \"$HOME\"")
    property var page; property var file; property var device; property var kept: ({})
    property var answer: null

    function lights(win) { var m = tabsOf(win); return [m.browserPaneShown, m.filePaneShown, m.simulatorPaneShown].join(" ") }
    function leafWith(win, row, key) { var l = leaves(win, row); for (var i = 0; i < l.length; i++) if (l[i][key]) return l[i]; return null }
    function ask(js) { answer = null; page.runJavaScript(js, function(v, e) { answer = { value: v, error: e } }) }
    function placed(win, what) {
        var v = probe.nativeViews(win)
        for (var pair of [[page, "WebView"], [file, "Host"]]) {
            var it = pair[0], r = it.mapToItem(null, 0, 0, it.width, it.height), found = false
            for (var i = 0; i < v.length; i++) {
                var m = /^(\S+) ([-\d.e]+),([-\d.e]+) ([-\d.e]+)x([-\d.e]+)( hidden)?$/.exec(v[i])
                if (m && m[1].indexOf(pair[1]) >= 0 && Math.abs(m[2] - r.x) < 1.5 && Math.abs(m[4] - r.width) < 1.5
                        && Math.abs(m[5] - r.height) < 1.5 && !m[6]) found = true
            }
            check(found, what + ": the native view lies over its pane (" + pair[1] + " " + r.x + "," + r.y + " " + r.width + "x" + r.height + ")")
        }
    }
    function state() {
        return { page: probe.idOf(page), file: probe.idOf(file), device: probe.idOf(device), browserId: page.browserId, fileId: file.fileId,
                 simulatorId: device.simulatorId, udid: device.udid, modified: file.modified, openedBy: file.openedBy, order: file.openedOrder }
    }

    steps: [
        function() {
            a = app.windows[0]; probe.activate(a)
            until(function() { return leaves(a, 0).length === 1 && pid(leaves(a, 0)[0]) > 0 }, "the first shell")
        },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && leaves(a, 1).length === 1 && pid(leaves(a, 1)[0]) > 0 }, "a second tab") },
        function() { tabsOf(a).currentIndex = 1; until(function() { return tabsOf(a).currentIndex === 1 }, "it in front") },
        function() {
            same(lights(a), "false false false", "the buttons with no such pane")
            probe.run("i=1; while [ $i -le 300 ]; do echo line $i; i=$((i+1)); done > \"$HOME/notes.txt\"")
            leaves(a, 1)[0].split(Qt.Horizontal, { paneKind: "browser", url: "about:blank" })
            leafWith(a, 1, "terminal").split(Qt.Vertical, { paneKind: "file", path: home + "/notes.txt", line: 1 })
            page = leafWith(a, 1, "browser").browser; file = leafWith(a, 1, "fileView").fileView
            leafWith(a, 1, "terminal").split(Qt.Vertical, { paneKind: "simulator", udid: "00000000-0000-4000-8000-000000000000" })
            device = leafWith(a, 1, "simulator").simulator
            until(function() { return !page.loading && file.kind === "text" }, "the page and the file")
        },
        function() {
            page.openAddress("data:text/html,<title>kept</title><body style='height:5000px'><input id=x><script>window.n=0;setInterval(()=>window.n++,50);window.mark=Math.random()</script>")
            until(function() { return !page.loading && page.title === "kept" }, "a page")
        },
        function() { ask("document.getElementById('x').value='typed';window.scrollTo(0,700);window.mark+''"); until(function() { return answer }, "the page's answer") },
        function() {
            kept.mark = answer.value
            probe.typeInEditor(a, "CHANGED ", 700)
            file.showLine(150)
            pause(2500)
        },
        function() {
            check(probe.editor(a).canUndo && file.modified, "the editor has a change not saved")
            kept.editor = probe.editor(a); kept.state = state()
            kept.leaves = leaves(a, 1).map(probe.idOf)
            kept.tab = rows(a)[1]
            same(lights(a), "true true true", "the buttons with the panes")
            placed(a, "before")
            same(app.moveTab(a, kept.tab, null, -1, null, true), "ok", "moved to a window of its own")
            b = app.windows[1]; probe.activate(b)
            same(lights(a), "false false false", "the buttons of the window it left")
            same(lights(b), "true true true", "the buttons of its own window")
            pause(1500)
        },
        function() {
            same(lights(a) + " / " + lights(b), "false false false / true true true", "the buttons of both later")
            same(JSON.stringify(state()), JSON.stringify(kept.state), "the same page, file and device, and their ids")
            same(leaves(b, 0).map(probe.idOf).join(), kept.leaves.join(), "the same panes")
            placed(b, "after")
            same(probe.nativeViews(a).filter(function(v) { return /WebView|Host/.test(v) }).length, 0, "none left in the other window")
            var e = probe.editor(b)
            same(e.view + " " + e.at + " " + e.length + " " + e.canUndo, kept.editor.view + " " + kept.editor.at + " " + kept.editor.length + " " + kept.editor.canUndo, "the same editor, cursor and undo")
            check(e.text === kept.editor.text && e.text.indexOf("CHANGED") > 0, "the same text, changes included")
            same(e.top, kept.editor.top, "the same place in the text")
            ask("window.mark+'|'+document.getElementById('x').value+'|'+window.scrollY+'|'+document.title+'|'+window.n")
            until(function() { return answer }, "the page's answer there")
        },
        function() {
            var p = String(answer.value).split("|")
            same(p.slice(0, 4).join("|"), kept.mark + "|typed|700|kept", "the page was not loaded again: its variables, field and place")
            kept.n = Number(p[4])
            check(kept.n > 20, "and its timers run")
            probe.undoInEditor(b)
            pause(300)
        },
        function() {
            check(probe.editor(b).text.indexOf("CHANGED") < 0 && !file.modified, "the change can be taken back there")
            probe.typeInEditor(b, "AGAIN ", 5)
            pause(300)
        },
        function() {
            check(file.modified, "changed again")
            nativeAlert.taken()
            kept.state = state(); kept.editor = probe.editor(b)
            same(app.moveTab(b, kept.tab, a, 1, null, true), "ok", "moved back, its window closes")
            same(nativeAlert.taken().length, 0, "with no question about the change")
            same(app.windows.length + " " + a.tabCount, "1 2", "one window, two tabs")
            same(lights(a), "true true true", "the buttons")
            pause(1200)
        },
        function() {
            same(JSON.stringify(state()), JSON.stringify(kept.state), "back: the same page, file and device")
            same(probe.editor(a).text, kept.editor.text, "back: the same text")
            same(probe.editor(a).top, kept.editor.top, "back: the same place in it")
            placed(a, "back")
            ask("window.mark+'|'+window.scrollY+'|'+window.n")
            until(function() { return answer }, "the page's answer back")
        },
        function() {
            var p = String(answer.value).split("|")
            same(p[0] + "|" + p[1], kept.mark + "|700", "back: the page was not loaded again")
            check(Number(p[2]) > kept.n, "back: its timers run")
            check(file.agentSave(home + "/notes.txt", true) !== undefined, "saved")
            pause(300)
        },
        function() { check(probe.readFile(home + "/notes.txt").indexOf("AGAIN") >= 0 && !file.modified, "the file holds the change") }
    ]
}
