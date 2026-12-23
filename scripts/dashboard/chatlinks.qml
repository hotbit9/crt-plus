// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

// What is clickable in a Chat View card's text opens as in the terminal
// (PreprocessedTerminal's click, Command-click and FullContextMenu): web
// and mail addresses, files and folders that exist (:line and :line:col),
// in a reply's and a prompt's text, inline code, a list, a table, a code
// block and a Markdown link; a click with no key held once the time for a
// double click has passed, in a browser or an editor pane as the settings
// say, a Command-click at once in the default browser or the editor, the
// card menu's Open items. A Markdown link's address shown under the
// pointer, its words saying another. Nothing is opened for real: the
// view's opener is stood in for.
import QtQuick
DashboardDriver {
    id: t
    readonly property string aiId: "61616161-aaaa-4bbb-8ccc-eeeeeeeeeeee"
    property var ai: null
    property string evilShown: ""
    property var view: null
    property string dir: ""
    property string fileA: ""
    property string sub: ""
    property var calls: []
    property var spotNow: null
    property var realFinder: null
    readonly property int doubleClick: Qt.styleHints.mouseDoubleClickInterval
    // What the view would open, written down instead.
    property QtObject opened: QtObject {
        function note(s) { t.calls = t.calls.concat([s]) }
        function openUrl(url) { note("browser " + url) }
        function webLink(url) { note("web pane " + url) }
        function filePane(path, line) { note("editor pane " + path + " " + line) }
        function openInEditor(path, line, column, editor) { note("editor " + path + " " + line + ":" + column + (editor ? " in " + editor : "")) }
        function openFolder(path) { note("folder " + path) }
        function showInFinder(path) { note("finder " + path) }
        function fileInSplit(path, line, orientation) { note("file split " + path + " " + line + (orientation === Qt.Horizontal ? " right" : " below")) }
        function folderInSplit(path, orientation) { note("folder split " + path + (orientation === Qt.Horizontal ? " right" : " below")) }
    }
    // FileIO's finding, counted.
    property QtObject finder: QtObject {
        property int looks: 0
        function textTargetAt(line, column, workDir, paths) { looks++; return t.realFinder.textTargetAt(line, column, workDir, paths) }
    }
    // Option, held or not, for the card menu.
    property QtObject keys: QtObject {
        property bool option: false
        function isOptionPressed() { return option }
    }

    function texts() {
        return {
            web: "A1: Web https://example.com/page and mail me@example.com and ftp://files.example/x here.",
            file: "A2: File " + fileA + ":3:2 and folder " + sub + " and missing /nonexistent/zz.txt and rel a.txt:5 here.",
            inline: "A3: Inline `" + fileA + ":7` in code.",
            list: "A4: The list:\n\n- item " + fileA + "\n- two",
            table: "A5: The table:\n\n| path | web |\n|---|---|\n| " + fileA + " | https://example.com/t |",
            code: "A6: The code:\n\n```\ncat " + fileA + "\n```",
            md: "A7: [docs](https://example.com/md) and [notes](" + fileA + ") and [https://good.example](https://evil.example) and [gone](/nonexistent/x.txt) end.",
            evil: "A8: [look](https://evil.example/<b>&lt;x) end.",
            youWeb: "Y1: Web https://example.com/you here.",
            youFile: "Y2: File " + fileA + ":4 here."
        }
    }
    function real(s) { return s.replace("FILE", fileA).replace("SUB", sub) }
    function bubbleOf(text) {
        return all(view, function(i) { return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer") && i.visible && i.text === text }, true)[0] || null
    }
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    function bringIn(b) {
        view.following = false
        view.feed.contentY = Math.max(0, Math.min(view.feed.contentHeight - view.feed.height,
                                                  laidOut(b).mapToItem(view.feed.contentItem, 0, 0).y - 20))
    }
    function editsIn(b) { return all(b, function(i) { return i.linkAt !== undefined && i.positionToRectangle !== undefined && i.visible }, false) }
    /// The middle of the `k`th character (1 when not given) of `needle` in
    /// the card `key`'s text, in the window; null where it shows none.
    function spot(key, needle, k) {
        var b = bubbleOf(texts()[key])
        if (!b) return null
        var eds = editsIn(laidOut(b))
        for (var e = 0; e < eds.length; e++) {
            var ed = eds[e], at = ed.getText(0, ed.length).indexOf(needle)
            if (at < 0) continue
            at += k === undefined ? 1 : k
            var r = ed.positionToRectangle(at), n = ed.positionToRectangle(at + 1)
            var x = n.y === r.y ? (r.x + n.x) / 2 : r.x + 2
            var p = ed.mapToItem(null, x, r.y + r.height / 2)
            return { x: p.x, y: p.y, edit: ed, bubble: b }
        }
        return null
    }
    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function settings(browser, editor) {
        app.appSettings.browserOpensLinks = browser
        app.appSettings.filePaneOpensFiles = editor
    }
    function tip() { return view.linkTip }
    function settle() {
        var p = view.feed.mapToItem(null, 4, 4)
        probe.clickInView(a, p.x, p.y, false, 0, 1)
    }
    /// A click at `needle` of the card `key` with `held` (8 Command), and
    /// what it opens: `expect` ("" for nothing), at once with Command, else
    /// once the time for a double click has passed.
    function click(what, key, needle, held, expect) {
        return [
            function() { bringIn(bubbleOf(texts()[key])); pause(150) },
            function() {
                spotNow = spot(key, needle)
                check(!!spotNow, what + ": in sight")
                calls = []
                if (spotNow) probe.clickInView(a, spotNow.x, spotNow.y, false, held, 1)
                pause(held & 8 ? 200 : doubleClick / 2)
            },
            function() {
                // With Command at once; else not before the time for a
                // double click has passed.
                if (held & 8) same(JSON.stringify(calls), JSON.stringify(expect ? [real(expect)] : []), what)
                else same(JSON.stringify(calls), "[]", what + ": nothing yet, a double click could follow")
                if (!(held & 8)) pause(doubleClick / 2 + 300)
            },
            function() { if (!(held & 8)) same(JSON.stringify(calls), JSON.stringify(expect ? [real(expect)] : []), what) }
        ]
    }
    function rightClick(p) {
        probe.forgetMenu()
        probe.contextClickInView(a, p.x, p.y, false)
    }
    /// The Open items the card menu shows first, as the terminal's do.
    function openRows(file, folder, finder, link) {
        return ["Open File" + (file ? "" : " (off)"), "Open File in New Pane" + (file ? "" : " (off)"),
                "Open Folder" + (folder ? "" : " (off)"), "Open Folder in New Pane" + (folder ? "" : " (off)"),
                "Show in Finder" + (finder ? "" : " (off)"), "Open Link" + (link ? "" : " (off)"), "-"].join(" | ")
    }
    function menuHead(n) { return probe.menuShown().slice(0, n).join(" | ") }
    /// The card menu at `needle` of the card `key`: its first rows `rows`
    /// ("" for no Open items: Copy first), then `choice` chosen and what it
    /// opens, `expect`.
    function menu(what, key, needle, rows, choice, expect) {
        return [
            function() { bringIn(bubbleOf(texts()[key])); pause(150) },
            function() {
                spotNow = spot(key, needle)
                check(!!spotNow, what + ": in sight")
                calls = []
                if (spotNow) rightClick(spotNow)
                pause(300)
            },
            function() {
                if (rows === "") same(probe.menuShown()[0], "Copy", what + ": no Open items, Copy first")
                else same(menuHead(7), rows, what + ": the terminal's Open items")
                if (choice) check(probe.chooseInMenu(choice), what + ": " + choice + " chosen")
                pause(200)
            },
            function() { same(JSON.stringify(calls), JSON.stringify(expect ? [real(expect)] : []), what + (choice ? ": " + choice : "")) }
        ]
    }

    steps: [].concat([
        function() {
            dir = probe.run("mkdir -p \"$MOVETAB_DIR/files/sub\" && cd \"$MOVETAB_DIR/files\" && seq 1 20 > a.txt && pwd -P").trim()
            fileA = dir + "/a.txt"
            sub = dir + "/sub"
            check(dir !== "" && probe.readFile(fileA) !== "", "a file and a folder to name")
            a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a)
            until(function() { return ready(a, 0) }, "the first shell")
        },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "cd '" + dir + "' && ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 60000 0\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool")
        },
        function() { until(function() { return ai.terminal.currentDir === dir }, "its folder known") },
        function() {
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View")
        },
        function() {
            view.opener = opened
            realFinder = view.targetFinder
            view.targetFinder = finder
            view.keyboard = keys
            var x = texts(), names = Object.keys(x)
            for (var i = 0; i < names.length; i++) {
                var mine = names[i].indexOf("you") === 0
                put(2000 + i * 10, mine ? -1 : 2001 + i * 10, mine, x[names[i]])
            }
            until(function() { return !!bubbleOf(x.youFile) && !!bubbleOf(x.md) }, "the cards")
        },
        function() { pause(600) },
        function() {
            same(finder.looks, 0, "nothing looked up as the cards came in")
            settings(true, true)
        }
    ],
    // ---- a click with no key held: in a browser pane, in an editor pane
    click("web, both panes on: a click", "web", "example.com/page", 0, "web pane https://example.com/page"),
    [function() { same(view.selectedCard, bubbleOf(texts().web).selectKey, "the click selects the card, as before") }],
    click("mail, a click", "web", "me@example", 0, ""),
    click("file:line:col, a click", "file", "a.txt:3", 0, "editor pane FILE 3"),
    click("folder, a click", "file", "/sub", 0, ""),
    click("missing path, a click", "file", "nonexistent", 0, ""),
    click("relative path, a click", "file", " a.txt:5", 0, "editor pane FILE 5"),
    click("inline code, a click", "inline", "a.txt:7", 0, "editor pane FILE 7"),
    click("list, a click", "list", "a.txt", 0, "editor pane FILE 1"),
    click("table cell path, a click", "table", "a.txt", 0, "editor pane FILE 1"),
    click("table cell web, a click", "table", "example.com/t", 0, "web pane https://example.com/t"),
    click("code block, a click", "code", "a.txt", 0, "editor pane FILE 1"),
    click("Markdown web link, a click", "md", "docs", 0, "web pane https://example.com/md"),
    click("Markdown file link, a click", "md", "notes", 0, "editor pane FILE 1"),
    click("Markdown missing link, a click", "md", "gone", 0, ""),
    click("You card web, a click", "youWeb", "example.com/you", 0, "web pane https://example.com/you"),
    click("You card file, a click", "youFile", "a.txt:4", 0, "editor pane FILE 4"),
    // ---- Command-click: the default browser, the editor, Finder
    click("web, Command-click", "web", "example.com/page", 8, "browser https://example.com/page"),
    click("mail, Command-click", "web", "me@example", 8, "browser mailto:me@example.com"),
    click("ftp, Command-click: a scheme the terminal does not open", "web", "files.example", 8, ""),
    click("file:line:col, Command-click", "file", "a.txt:3", 8, "editor FILE 3:2"),
    click("folder, Command-click", "file", "/sub", 8, "folder SUB"),
    click("missing path, Command-click", "file", "nonexistent", 8, ""),
    click("relative path, Command-click", "file", " a.txt:5", 8, "editor FILE 5:1"),
    click("inline code, Command-click", "inline", "a.txt:7", 8, "editor FILE 7:1"),
    click("code block, Command-click", "code", "a.txt", 8, "editor FILE 1:1"),
    click("Markdown web link, Command-click", "md", "docs", 8, "browser https://example.com/md"),
    click("Markdown disguised link, Command-click: its address", "md", "good.example", 8, "browser https://evil.example"),
    click("Markdown file link, Command-click", "md", "notes", 8, "editor FILE 1:1"),
    click("You card web, Command-click", "youWeb", "example.com/you", 8, "browser https://example.com/you"),
    click("You card file, Command-click", "youFile", "a.txt:4", 8, "editor FILE 4:1"),
    // ---- both settings off: a click opens nothing, Command-click as before
    [function() { settings(false, false) }],
    click("web, panes off: a click", "web", "example.com/page", 0, ""),
    click("file, panes off: a click", "file", "a.txt:3", 0, ""),
    click("Markdown web link, panes off: a click", "md", "docs", 0, ""),
    click("Markdown file link, panes off: a click", "md", "notes", 0, ""),
    click("web, panes off: Command-click", "web", "example.com/page", 8, "browser https://example.com/page"),
    click("file, panes off: Command-click", "file", "a.txt:3", 8, "editor FILE 3:2"),
    // ---- the profile's Editor Command, as the terminal opens a file in
    [function() { ai.terminal.profileSettings.editorCommand = "subl"; pause(1000) }],
    click("file, an Editor Command: Command-click", "file", "a.txt:3", 8, "editor FILE 3:2 in subl"),
    menu("file, an Editor Command: menu", "file", "a.txt:3", openRows(true, false, true, false), "Open File", "editor FILE 3:2 in subl"),
    [function() { ai.terminal.profileSettings.editorCommand = "" }],
    // ---- one on, the other off
    [function() { settings(true, false) }],
    click("file, browser pane only: a click", "file", "a.txt:3", 0, ""),
    click("web, browser pane only: a click", "web", "example.com/page", 0, "web pane https://example.com/page"),
    [function() { settings(false, true) }],
    click("web, editor pane only: a click", "web", "example.com/page", 0, ""),
    click("file, editor pane only: a click", "file", "a.txt:3", 0, "editor pane FILE 3"),
    // ---- a double click selects a word and opens nothing; a drag selects
    [
        function() { settings(true, true); bringIn(bubbleOf(texts().file)); pause(150) },
        function() {
            spotNow = spot("file", "a.txt:3")
            calls = []
            probe.clickInView(a, spotNow.x, spotNow.y, false, 0, 2)
            pause(doubleClick + 250)
        },
        function() {
            same(JSON.stringify(calls), "[]", "a double click on a file: nothing opened")
            check(spotNow.edit.selectedText !== "", "a word selected: " + spotNow.edit.selectedText)
            var from = spot("file", "File", 0), to = spot("file", "a.txt:3", 3)
            calls = []
            probe.mouse(a, 0, from.x, from.y)
            for (var i = 1; i <= 10; i++) probe.mouse(a, 1, from.x + (to.x - from.x) * i / 10, from.y + (to.y - from.y) * i / 10)
            probe.mouse(a, 2, to.x, to.y)
            pause(doubleClick + 250)
        },
        function() {
            same(JSON.stringify(calls), "[]", "a drag over a file: nothing opened")
            check(spotNow.edit.selectedText.indexOf("File") === 0, "the drag selects: " + spotNow.edit.selectedText)
            settle()
        }
    ],
    // ---- under the pointer: Command marks what a click opens; a Markdown
    // link's address shows
    [
        function() { bringIn(bubbleOf(texts().file)); pause(150) },
        function() {
            spotNow = spot("file", "a.txt:3")
            probe.mouse(a, 1, spotNow.x, spotNow.y, 0)
            check(!view._hover, "no key held: nothing marked")
            probe.mouse(a, 1, spotNow.x + 1, spotNow.y, 8)
            check(!!view._hover && view._hover.kind === "file" && view._hover.path === fileA, "Command held: the file marked")
            var lines = all(view, function(i) { return i.objectName === "repliesTargetLine" && i.visible }, false)
            same(lines.length, 1, "underlined, one line")
            check(lines.length === 1 && lines[0].width > 50 && lines[0].parent === spotNow.edit, "under the path, in its text")
            probe.mouse(a, 1, spotNow.x + 2, spotNow.y, 0)
            check(!view._hover, "Command let go: unmarked")
            var w = spot("web", "example.com/page")
            probe.mouse(a, 1, w.x, w.y, 8)
            check(!!view._hover && view._hover.kind === "link" && view._hover.url === "https://example.com/page", "a web address marked")
            probe.mouse(a, 1, w.x, w.y, 0)
        },
        function() { bringIn(bubbleOf(texts().md)); pause(150) },
        function() {
            spotNow = spot("md", "good.example")
            probe.mouse(a, 1, spotNow.x, spotNow.y, 0)
            pause(150)
        },
        function() {
            var shown = tip()
            check(!!shown && shown.visible && shown.text === "https://evil.example", "a disguised link: its address shown, " + (shown ? shown.text : "none"))
            var plain = spot("md", "end.")
            probe.mouse(a, 1, plain.x, plain.y, 0)
            pause(150)
        },
        function() {
            var shown = tip()
            check(!shown || !shown.visible, "off the link: hidden")
        },
        // An address with < > & in it: shown as it opens, as text.
        function() { bringIn(bubbleOf(texts().evil)); pause(150) },
        function() {
            spotNow = spot("evil", "look")
            check(!!spotNow, "a link with markup in its address: in sight")
            if (spotNow) probe.mouse(a, 1, spotNow.x, spotNow.y, 0)
            pause(150)
        },
        function() {
            var shown = tip()
            check(!!shown && shown.visible, "its address shown")
            t.evilShown = shown ? shown.contentItem.text : ""
            same(shown ? shown.contentItem.textFormat : -1, Text.PlainText, "as plain text")
            check(t.evilShown.indexOf("<b>") >= 0, "its < > shown as they are: " + t.evilShown)
            calls = []
            probe.clickInView(a, spotNow.x, spotNow.y, false, 8, 1)
            pause(200)
        },
        function() { same(JSON.stringify(calls), JSON.stringify(["browser " + t.evilShown]), "what opens: the address shown") }
    ],
    // ---- the card menu: the terminal's Open items
    menu("file, menu", "file", "a.txt:3", openRows(true, false, true, false), "Open File", "editor FILE 3:2"),
    menu("file, menu", "file", "a.txt:3", openRows(true, false, true, false), "Open File in New Pane", "file split FILE 3 below"),
    menu("file, menu", "file", "a.txt:3", openRows(true, false, true, false), "Show in Finder", "finder FILE"),
    [function() { keys.option = true }],
    menu("file, menu with Option", "file", "a.txt:3", openRows(true, false, true, false).replace(/in New Pane/g, "in New Pane Right"),
         "Open File in New Pane Right", "file split FILE 3 right"),
    menu("folder, menu with Option", "file", "/sub", openRows(false, true, true, false).replace(/in New Pane/g, "in New Pane Right"),
         "Open Folder in New Pane Right", "folder split SUB right"),
    [function() { keys.option = false }],
    menu("folder, menu", "file", "/sub", openRows(false, true, true, false), "Open Folder", "folder SUB"),
    menu("folder, menu", "file", "/sub", openRows(false, true, true, false), "Open Folder in New Pane", "folder split SUB below"),
    menu("folder, menu", "file", "/sub", openRows(false, true, true, false), "Show in Finder", "finder SUB"),
    menu("web, browser pane on: menu", "web", "example.com/page", openRows(false, false, false, true), "Open Link", "web pane https://example.com/page"),
    [function() { settings(false, true) }],
    menu("web, browser pane off: menu", "web", "example.com/page", openRows(false, false, false, true), "Open Link", "browser https://example.com/page"),
    [function() { settings(true, true) }],
    menu("mail, menu", "web", "me@example", openRows(false, false, false, true), "Open Link", "browser mailto:me@example.com"),
    menu("ftp, menu: Open Link off", "web", "files.example", openRows(false, false, false, false), "", ""),
    menu("Markdown web link, menu", "md", "docs", openRows(false, false, false, true), "Open Link", "web pane https://example.com/md"),
    menu("Markdown file link, menu", "md", "notes", openRows(true, false, true, false), "Open File", "editor FILE 1:1"),
    menu("table cell, menu", "table", "a.txt", openRows(true, false, true, false), "Open File", "editor FILE 1:1"),
    menu("code block, menu", "code", "a.txt", openRows(true, false, true, false), "Open File", "editor FILE 1:1"),
    menu("You card file, menu", "youFile", "a.txt:4", openRows(true, false, true, false), "Open File", "editor FILE 4:1"),
    menu("plain words, menu", "file", "missing", "", "", ""),
    [
        function() { bringIn(bubbleOf(texts().file)); pause(150) },
        function() {
            spotNow = spot("file", "a.txt:3")
            probe.clickInView(a, spotNow.x, spotNow.y, false, 0, 2)
            pause(doubleClick + 250)
        },
        function() {
            check(spotNow.edit.selectedText !== "", "a word selected")
            calls = []
            rightClick(spotNow)
            pause(300)
        },
        function() {
            same(probe.menuShown()[0], "Copy", "with text selected: no Open items, as the terminal's")
            same(JSON.stringify(calls), "[]", "nothing opened")
            settle()
        }
    ],
    // ---- over ssh: no path is this Mac's, as in the terminal; links are.
    // The name the process poll reads is put in its place before each
    // action; the poll puts the real one back.
    [
        function() { bringIn(bubbleOf(texts().file)); pause(150) },
        function() {
            ai.terminal.foregroundProcessName = "ssh"
            check(ai.terminal.isRemoteSession(), "the pane taken as over ssh")
            spotNow = spot("file", "a.txt:3")
            calls = []
            probe.clickInView(a, spotNow.x, spotNow.y, false, 8, 1)
            probe.mouse(a, 1, spotNow.x + 1, spotNow.y, 8)
            pause(300)
        },
        function() {
            same(JSON.stringify(calls), "[]", "over ssh: a file, Command-click: nothing")
            check(!view._hover, "over ssh: a file not marked")
            probe.mouse(a, 1, spotNow.x, spotNow.y, 0)
            ai.terminal.foregroundProcessName = "ssh"
            var w = spot("web", "example.com/page")
            probe.clickInView(a, w.x, w.y, false, 8, 1)
            pause(300)
        },
        function() {
            same(JSON.stringify(calls), JSON.stringify(["browser https://example.com/page"]), "over ssh: a web address, Command-click")
            ai.terminal.foregroundProcessName = "ssh"
            rightClick(spotNow)
            pause(300)
        },
        function() {
            same(probe.menuShown()[0], "Copy", "over ssh: a file, menu: no Open items")
            ai.terminal.foregroundProcessName = "ssh"
            rightClick(spot("web", "example.com/page"))
            pause(300)
        },
        function() {
            same(menuHead(7), openRows(false, false, false, true), "over ssh: a web address, menu")
            ai.terminal.foregroundProcessName = ""
        }
    ],
    // ---- a long conversation: nothing looked up as it comes in or scrolls
    [
        function() {
            finder.looks = 0
            var x = texts(), names = Object.keys(x)
            var last = ""
            for (var i = 0; i < 300; i++) {
                last = x[names[i % names.length]].replace(/^([AY]\d)/, "$1-" + i)
                put(5000 + i * 10, 5001 + i * 10, false, last)
            }
            until(function() { return !!bubbleOf(last) }, "300 more cards")
        },
        function() {
            view.following = false
            view.feed.contentY = 0
            // Half a screen down at each look, to the end.
            until(function() {
                if (view.feed.contentY >= view.feed.contentHeight - view.feed.height) return true
                view.feed.contentY = Math.min(view.feed.contentHeight - view.feed.height, view.feed.contentY + view.feed.height / 2)
                return false
            }, "scrolled through")
        },
        function() {
            same(finder.looks, 0, "300 cards in and scrolled through: nothing looked up")
            check(ai.terminal.aiRunning, "the tool still running")
        }
    ])
}
