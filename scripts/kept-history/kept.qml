// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A window restored as a launch does it, each of its three panes' sessions
// gone from the daemon, each with its saved scrollback (.enc): one that loads,
// one that cannot be read, one with no saved size. The first one's rows are
// put back, and its file stays until they are saved under its new session
// and a layout naming that session is saved too; the other two stay as they
// are (PreprocessedTerminal.qml startSession, scrollbackSaved). The harness
// saves scrollback as plain files: one it is told cannot be read
// (<file>.unreadable) stands for one of another key, and a folder it is told
// takes none (.nosave) for a run with no key.
import QtQuick
import "../move-tab"
Driver {
    id: t
    patience: 15000
    property var a
    property var b
    readonly property var words: ["loads", "unread", "nosize"]
    readonly property var ids: ["4b1d0000-0000-4000-8000-000000000001", "4b1d0000-0000-4000-8000-000000000002",
                                "4b1d0000-0000-4000-8000-000000000003"]
    readonly property string dir: scrollbackHelper.scrollbackDir()

    function file(id) { return dir + "/" + id + ".enc" }
    function exists(path) { return probe.run("test -e '" + path + "' && printf y") === "y" }
    function leaf(win, k) { return leaves(win, k)[0] }
    function printed(l, word) { return probe.historyOf(session(l)).match(new RegExp("^" + word + "-\\d+$", "gm")) || [] }
    function numbered(word) { var out = []; for (var i = 1; i <= 150; i++) out.push(word + "-" + i); return out }
    function settled(win) { return win.tabCount === 3 && [0, 1, 2].every(function(k) { return ready(win, k) }) }

    steps: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "the first tab") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "the second tab") },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 3 && ready(a, 2) }, "the third tab") },
        function() {
            words.forEach(function(w, k) { type(leaf(a, k), "for i in $(seq 1 150); do echo " + w + "-$i; done\n") })
            until(function() { return words.every(function(w, k) { return printed(leaf(a, k), w).length === 150 }) }, "their rows")
        },
        function() {
            // The window as it would be saved, its sessions ones the daemon
            // does not have, each with its rows saved under it.
            var state = JSON.parse(JSON.stringify(app.captureAllState().windows[0]))
            same(state.tabs.length, 3, "the window's three tabs saved")
            state.windowUuid = ""
            state.windowFounderSession = ""
            state.tabs.forEach(function(tab, k) {
                same(tab.splitTree.type, "leaf", "tab " + k + ": one pane")
                var data = leaf(a, k).terminal.captureRenderedScrollbackForPersist()
                check(data && data.byteLength > 0 && scrollbackHelper.saveEncrypted(file(ids[k]), data), "tab " + k + ": its rows saved")
                tab.tabUuid = app.mintUuid()
                delete tab.adoptSources
                tab.splitTree.sessionId = ids[k]
                delete tab.splitTree.noteLineageFrom
            })
            check(state.tabs[2].splitTree.rows > 1 && state.tabs[2].splitTree.cols > 1, "a size saved")
            delete state.tabs[2].splitTree.rows
            delete state.tabs[2].splitTree.cols
            // From here until said, no save writes a file.
            probe.run("touch '" + file(ids[1]) + ".unreadable' '" + dir + "/.nosave'")
            app._restoreWindow(state)
            until(function() { return app.windows.length === 2 && !app.windows[1]._holdsShellCreation && settled(app.windows[1]) },
                  "the window restored")
        },
        function() {
            b = app.windows[1]
            for (var k = 0; k < 3; k++)
                check(sid(leaf(b, k)) !== "" && sid(leaf(b, k)) !== ids[k], "tab " + k + ": a new session")
            var back = printed(leaf(b, 0), words[0])
            check(back.length >= 60 && back.join() === numbered(words[0]).slice(0, back.length).join(),
                  "the rows that load put back (" + back.length + ")")
            same(printed(leaf(b, 1), words[1]).length, 0, "the rows that cannot be read not put back")
            same(printed(leaf(b, 2), words[2]).length, 0, "the rows with no size not put back")
            pause(1500)
        },
        function() {
            app.saveSessionState()
            check(!exists(file(sid(leaf(b, 0)))), "a save writing no file")
            check(exists(file(ids[0])), "the file they were put back from kept: not saved under the new session")
            check(exists(file(ids[1])), "the file that cannot be read kept")
            check(exists(file(ids[2])), "the file with no size kept")
        },
        function() {
            // The first save that writes, with nothing new in the pane.
            probe.run("rm '" + dir + "/.nosave'")
            app.saveSessionState()
            var saved = file(sid(leaf(b, 0)))
            check(exists(saved), "the rows saved under the new session")
            check(!exists(file(ids[0])), "then the file they were put back from gone")
            check(exists(file(ids[1])), "the file that cannot be read still kept")
            check(exists(file(ids[2])), "the file with no size still kept")
        }
    ]
}
