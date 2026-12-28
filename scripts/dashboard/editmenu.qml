// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Edit > Copy and Paste of the menu bar, chosen as the Mac sends them, on a
// browser pane's page and on a file pane's text and picture. In the
// Dashboard's window: panelpanes. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    patience: 15000
    property var page: null
    property var file: null
    property string said: ""
    readonly property string folder: probe.run("printf %s \"$HOME\"") + "/editmenu"
    function js(script) {
        said = ""
        page.runJavaScript(script, function(value) { said = "is " + value })
        until(function() { return said !== "" }, "the page answers")
    }
    function choose(title) { return probe.chooseInMenuBar("Edit", title) }

    steps: [
        function() { a = app.windows[0]; a.width = 1300; a.height = 820; probe.activate(a); until(function() { return ready(a, 0) }, "a shell") },
        function() {
            probe.run("mkdir -p '" + folder + "'; cd '" + folder + "'; printf 'line one\\nline two\\n' > n.txt; printf 'nothing to see' > x.bin;"
                      + "printf 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==' | base64 -D > p.png")
            leaves(a, 0)[0].split(Qt.Horizontal, { paneKind: "browser", url: "data:text/html,<title>N</title><input id=i>" })
            page = leaves(a, 0)[1].browser
            until(function() { return !page.loading && page.title === "N" }, "a page")
        },
        function() { pause(600) },
        // ---- a page
        function() { page.forceActiveFocus(); js("const i = document.getElementById('i'); i.value = 'hello'; i.focus(); i.select(); 1") },
        function() { probe.clearClipboard(); pause(400) },
        function() { check(choose("Copy") !== "off", "Copy can be chosen on a page"); until(function() { return probe.clipboardText() === "hello" }, "it copies what is selected there") },
        function() { probe.copyText("pasted"); check(choose("Paste") !== "off", "and Paste"); pause(500) },
        function() { js("document.getElementById('i').value") },
        function() { same(said, "is pasted", "it goes in the page") },
        // ---- a file
        function() { page._owningPane.split(Qt.Vertical, { paneKind: "file", path: folder + "/n.txt" }); until(function() { return leaves(a, 0).some(function(l) { return !!l.fileView }) }, "a text file") },
        function() { file = leaves(a, 0).filter(function(l) { return l.fileView })[0].fileView; file._owningPane._rootPane().focusPane(file._owningPane); file.forceActiveFocus(); pause(800) },
        function() {
            file.agentShow(2, 1, 2, 9, 0)
            probe.clearClipboard()
            choose("Copy")
            same(probe.clipboardText(), "line two", "Copy is the file's")
            file.agentShow(1, 1, 1, 9, 0)
            choose("Paste")
            pause(300)
        },
        function() {
            same(probe.editor(a).text.split("\n")[0], "line two", "and so is Paste")
            check(file.save(), "saved")
            file.openFile(folder + "/p.png")
            pause(1000)
        },
        // ---- a picture
        function() { file.forceActiveFocus(); probe.clearClipboard(); pause(400) },
        function() {
            check(choose("Copy") !== "off", "Copy can be chosen on a picture")
            same(probe.clipboardPicture("public.tiff").width, 1, "it copies the picture")
            check(choose("Paste") === "off" || probe.clipboardPicture("public.tiff").width === 1, "and Paste changes nothing")
        }
    ]
}
