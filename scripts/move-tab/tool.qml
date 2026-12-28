// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// move_tab from end to end: the crtplus helper's tool, the messages in between,
// the app with its sessions at a stand-in for the daemon, and what it tells that.
// cocoa only (it opens a file).
import QtQuick
Driver {
    id: t
    patience: 15000
    property var a; property var b
    readonly property string dir: probe.env("MOVETAB_DIR")
    property int asked: 0
    property int mark: 0
    property var s: ({})        // sessions by name
    property var tab: ({})      // tab ids by name
    readonly property string fake: "00000000-0000-4000-8000-000000000000"

    function log() { return probe.readFile(dir + "/log").split("\n").filter(function(x) { return x !== "" }) }
    function since() { return log().slice(mark) }
    function said(what) { return since().filter(function(x) { return x.split(" ")[0] === what }) }
    function who(from, owned) { probe.run("printf %s '" + JSON.stringify({ from: from, owned: owned }) + "' > " + dir + "/who.json") }
    function ask(tool, args) {
        asked++
        mark = log().length
        probe.run("python3 '" + probe.env("MOVETAB_HERE") + "/ask.py' '" + probe.env("MOVETAB_HELPER") + "' " + dir + " " + dir + "/answer" + asked
                  + " " + tool + " '" + JSON.stringify(args) + "' > " + dir + "/asked" + asked + " 2>&1 &")
        until(function() { return answer() !== "" }, "an answer to " + tool)
    }
    function answer() { return probe.readFile(dir + "/answer" + asked) }
    function answered(want, what) {
        var text = answer()
        check(text.indexOf(want) >= 0, what + (text.indexOf(want) >= 0 ? "" : ": " + (text || probe.readFile(dir + "/asked" + asked)) + " / " + want))
    }
    // Nothing of the moved sessions ended, was attached again or begun.
    function quiet(what) {
        var bad = since().filter(function(x) { return /^(CREATE|ATTACH|DETACH|DESTROY|EXITED)/.test(x) })
        same(bad.join("; "), "", what)
    }
    function metas(session) { return said("META").filter(function(x) { return x.split(" ")[1] === session }) }
    function windowOfSession(session) { var m = log().filter(function(x) { return x.indexOf("META " + session) === 0 }); return m.length ? m[m.length - 1].split(" ")[2] : "" }

    steps: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "the first session") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "the AI's") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "a third") },
        function() { root(a, 2).split(Qt.Horizontal); until(function() { return leaves(a, 2).length === 2 && ready(a, 2) }, "it split") },
        function() {
            probe.run("echo text > \"$HOME/notes.txt\"")
            s = { person: sid(leaves(a, 0)[0]), ai: sid(leaves(a, 1)[0]), one: sid(leaves(a, 2)[0]), two: sid(leaves(a, 2)[1]) }
            a.openFilesFromOutside([probe.run("printf %s \"$HOME\"") + "/notes.txt"])
            pause(300)
        },
        function() {
            var r = rows(a)
            tab = { person: r[0], ai: r[1], split: r[2], file: r[3] }
            tabsOf(a).currentIndex = 0
            probe.activate(a)
            who(s.ai, [s.one, s.two])
            type(leaves(a, 2)[0], "echo before-$((40+2))\n")
            until(function() { return probe.historyOf(session(leaves(a, 2)[0])).indexOf("before-42") >= 0 }, "the shell's answer")
        },
        function() { ask("rename_tab", { tab_id: tab.split, name: "Build" }) },
        function() { answered("OK ", "renamed"); until(function() { return metas(s.two).some(function(x) { return x.indexOf("Build") > 0 }) }, "the daemon told its name") },
        function() { ask("list_tabs", {}) },
        function() {
            answered("Tab 3: \"Build", "list_tabs knows the tab")
            // Notes: one on its way to the daemon, and one not saved.
            var m = tabsOf(a)
            m._saveEditedNote(tab.split, "t", 0, "for the tab", "", "", "")
            m._keepUnsavedDraft(s.two, "s", "a draft of the second pane", 0, "kept")
            ask("move_tab", { tab_id: tab.split })
        },
        function() {
            answered("OK Moved tab \"", "moved")
            answered("to a window of its own.\n  tab_id: " + tab.split, "and says where")
            say(answer())
            same(app.windows.length, 2, "two windows")
            b = app.windows[1]
            same(rows(b).join(), tab.split, "the tab there")
            same(leaves(b, 0).map(sid).join(), [s.one, s.two].join(), "the same sessions")
            check(!b.active, "behind")
            quiet("no session ended, attached again or begun")
            until(function() { return metas(s.one).length > 0 && metas(s.two).length > 0 }, "the daemon told")
        },
        function() {
            for (var one of [s.one, s.two]) {
                var m = metas(one)
                check(m[m.length - 1].indexOf(" " + tabsOf(b).windowUuid + " row 0 tab " + tab.split + " ") > 0, "in its new window")
                check(m[m.length - 1].indexOf("founder - ") > 0, "which no AI founded")
            }
            for (var line of said("META")) if (line.indexOf(s.ai) > 0) same(line.split(" ")[2], tabsOf(a).windowUuid, "the AI's own is where it was")
            same(tabsOf(a).windowUuid === tabsOf(b).windowUuid, false, "two windows to the daemon")
            type(leaves(b, 0)[0], "echo after-$((40+3))\n")
            until(function() { return probe.historyOf(session(leaves(b, 0)[0])).indexOf("after-43") >= 0 }, "what is typed there reaches the shell")
        },
        function() {
            var h = probe.historyOf(session(leaves(b, 0)[0]))
            same(h.split("before-42").length + " " + h.split("after-43").length, "2 2", "its history once")
            var m = tabsOf(b)
            same(sessionManager.tabNoteText(tab.split), "for the tab", "the note sent before the move is kept")
            same(Object.keys(m._pendingNotes).length + " " + Object.keys(tabsOf(a)._pendingNotes).length, "0 0", "and answered")
            same(Object.keys(m._unsavedDrafts).join(), s.two + "|s", "the pane's draft came along")
            same(Object.keys(tabsOf(a)._unsavedDrafts).length, 0, "and left the other window")
            check(leaves(b, 0)[1].paneNoteUnsaved && !leaves(b, 0)[0].paneNoteUnsaved, "its pane's badge shows it")
            ask("list_tabs", {})
        },
        function() {
            check(/\nWindow 2\n  Tab 1: "Build[^\n]*split into 2 panes, laid out 1 \| 2\n      tab_id: /.test(answer()), "list_tabs shows it in its window")
            ask("move_tab", { tab_id: tab.split, to_window_of: tab.person, position: 1 })
        },
        function() {
            answered("where it is tab 1 of 4 now. The window it left had no other tab, and closed.", "back to the first place")
            say(answer())
            same(app.windows.length, 1, "one window")
            same(rows(a).join(), [tab.split, tab.person, tab.ai, tab.file].join(), "in order")
            quiet("no session ended, attached again or begun")
            same(shownTab(), tab.person, "the person's tab is still in front")
            ask("move_tab", { tab_id: tab.split, to_window_of: tab.ai, position: 4 })
        },
        function() {
            answered("where it is tab 4 of 4 now.\n", "and to the last, in the same window")
            same(rows(a).join(), [tab.person, tab.ai, tab.file, tab.split].join(), "in order")
            ask("move_tab", { tab_id: tab.split, to_window_of: tab.ai })
        },
        function() { answered("REFUSED CRT Plus did not move that tab: it is in that window already; position gives it another place there", "there already"); ask("move_tab", { tab_id: tab.person }) },
        function() { answered("REFUSED only your own tab, or one you opened or were handed over, with every pane in it yours, can be moved; ask_for_tab", "not the person's"); who(s.ai, [s.one]); ask("move_tab", { tab_id: tab.split }) },
        function() { answered("REFUSED only your own tab", "nor one with a pane that is not its own"); ask("move_tab", { tab_id: tab.ai, to_window_of: fake }) },
        function() { answered("REFUSED CRT Plus did not move that tab: no window has the tab to_window_of names", "no such window"); ask("move_tab", { tab_id: fake }) },
        function() { say(answer()); check(answer().indexOf("REFUSED") === 0, "no such tab"); same(app.windows.length + " " + a.tabCount, "1 4", "nothing moved"); windowChrome.setBusy(true); who(s.ai, [s.one, s.two]); ask("move_tab", { tab_id: tab.split }) },
        function() { answered("REFUSED CRT Plus did not move that tab: the person is typing, holds a mouse button down or has a dialog open", "not while they type"); windowChrome.setBusy(false); ask("move_tab", { tab_id: tab.file }) },
        function() {
            answered("REFUSED only a tab every pane of which you opened or were handed over can be moved; ask_for_file_pane", "a file of the person's stays")
            leaves(a, 2)[0].fileView.openedBy = s.ai
            ask("move_tab", { tab_id: tab.file })
        },
        function() {
            answered("OK Moved tab \"", "its own file's tab goes")
            say(answer())
            same(app.windows.length, 2, "to a window of its own")
            b = app.windows[1]
            same(rows(b).join(), tab.file, "there")
            quiet("no session ended, attached again or begun")
            ask("list_tabs", {})
        },
        function() {
            check(answer().indexOf("tab_id: " + tab.file) > 0, "list_tabs shows it")
            // Its own tab, to the window of a tab no daemon knows.
            ask("move_tab", { tab_id: tab.ai, to_window_of: tab.file, position: 9 })
        },
        function() {
            answered("OK Moved tab \"", "the tab the AI tool runs in")
            answered("to that window, where it is tab 2 of 2 now.", "beside the file")
            say(answer())
            same(rows(b).join(), [tab.file, tab.ai].join(), "there")
            check(windowOfSession(s.ai) === tabsOf(b).windowUuid, "the daemon knows")
            quiet("no session ended, attached again or begun")
            ask("move_tab", { tab_id: tab.ai })
        },
        function() {
            answered("OK ", "and to one of its own")
            same(app.windows.length, 3, "three windows")
            ask("move_tab", { tab_id: tab.ai })
        },
        function() {
            answered("REFUSED CRT Plus did not move that tab: it is the only tab of its window already", "alone already")
            // Its window has a note: that would go with it.
            b = app.windows[2]
            leaves(b, 0)[0].terminal.writeNote(true, "of the window", 0)
            until(function() { return leaves(b, 0)[0].terminal.windowNoteText() === "of the window" }, "a note of the window")
        },
        function() { ask("move_tab", { tab_id: tab.ai, to_window_of: tab.person }) },
        function() {
            answered("REFUSED CRT Plus did not move that tab: its window has no other tab and a note of its own, which would go with the window; ask the person", "kept for its note")
            same(app.windows.length + " " + a.tabCount, "3 2", "nothing moved")
            same(nativeAlert.taken().length, 0, "the person was asked nothing")
            // The person moves it themselves, and is asked.
            nativeAlert.answerWith(false, 1, "")
            mark = log().length
            same(app.moveTab(b, tab.ai, a, 1, null, true), "kept", "the person says no")
            same(nativeAlert.taken().length, 1, "asked")
            same(app.windows.length, 3, "and it stays")
            // Yes, but a tab is being added by then.
            nativeAlert.answerWith(true, 0, "")
            function adding() { tabsOf(a)._appending = true }
            nativeAlert.asking.connect(adding)
            same(app.moveTab(b, tab.ai, a, 1, null, true), "busy", "what came in between refuses it")
            nativeAlert.asking.disconnect(adding)
            tabsOf(a)._appending = false
            same(nativeAlert.taken().length, 1, "after it was asked")
            same(leaves(b, 0)[0].terminal.windowNoteText(), "of the window", "and the note is still there")
            same(app.moveTab(b, tab.ai, a, 1, null, true), "ok", "the person says yes")
            same(nativeAlert.taken().length, 1, "asked once")
            nativeAlert.answerWith(false, 0, "")
            same(app.windows.length, 2, "its window closed")
            until(function() { return metas(s.ai).length > 0 }, "the daemon told")
        },
        function() {
            check(said("NOTE").some(function(x) { return x.indexOf("NOTE " + s.ai + " 5 2 ") === 0 }), "the note deleted")
            same(leaves(a, 1)[0].terminal.windowNoteText(), "", "the window it came to has none")
            quiet("no session ended, attached again or begun")
            // A note of the window being saved through one of the tab's panes.
            leaves(a, 1)[0].terminal.windowNoteKnown()
            tabsOf(a)._saveEditedNote(s.ai, "w", 0, "late", "", "", "")
            same(app.moveTab(a, tab.ai, null, -1, null, true), "busy", "not while the window's note is being saved through it")
            until(function() { return Object.keys(tabsOf(a)._pendingNotes).length === 0 }, "saved")
        },
        function() {
            same(app.moveTab(a, tab.ai, null, -1, null, true), "ok", "then it goes")
            b = app.windows[app.windows.length - 1]
            until(function() { return leaves(b, 0)[0].terminal.windowNoteText() === "" && windowOfSession(s.ai) === tabsOf(b).windowUuid }, "with no note in its new window")
        },
        function() {
            same(leaves(a, 0)[0].terminal.windowNoteText(), "late", "and the window it left keeps its own")
            same(log().filter(function(x) { return /^(ATTACH|DETACH|DESTROY|EXITED)/.test(x) }).join(), "", "no session was touched in all of it")
        }
    ]
    function shownTab() { return rows(a)[tabsOf(a).currentIndex] }
}
