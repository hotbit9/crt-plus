// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A program that prints all the while, a pane with 60000 rows behind it and a
// full-screen program go from window to window, 20 times too: no row is lost,
// doubled or out of order, and the programs get no signal but a new size's.
import QtQuick
Driver {
    id: t
    property var a; property var b; property string id: ""
    property string home: probe.run("printf %s \"$HOME\"")
    property var kept: ({})
    patience: 40000
    function signals() { return probe.readFile(home + "/signals").split("\n").filter(function(l) { return l !== "" }) }
    function ticker() { return probe.readFile(home + "/ticker").trim() }
    // The ticks on the pane: every number once, in order.
    function ticks(win, row) {
        var rowsOf = probe.historyOf(session(leaves(win, row)[0])).split("\n"), last = -1, n = 0, bad = []
        for (var i = 0; i < rowsOf.length; i++) {
            var m = /^tick (\d+)\s*$/.exec(rowsOf[i])
            if (!m) continue
            var at = Number(m[1])
            if (last >= 0 && at !== last + 1) bad.push(last + ">" + at)
            last = at; n++
        }
        return { n: n, last: last, bad: bad }
    }
    function move(from, to, at) { var t0 = Date.now(), r = app.moveTab(from, id, to, at, null, true); return { r: r, ms: Date.now() - t0 } }
    function checkTicks(win, row, what) {
        var k = ticks(win, row)
        check(k.bad.length === 0 && k.n === k.last + 1, what + ": " + k.n + " ticks, each once and in order " + k.bad.slice(0, 5))
        check(k.last > (kept.last || 0), what + ": it went on printing")
        kept.last = k.last
        same(signals().filter(function(s) { return s !== "WINCH" }).join(","), "", what + ": no signal but a new size")
        check(signals().length <= kept.told + 1, what + ": a new size at most once: " + (signals().length - kept.told))
        kept.told = signals().length
        check(probe.alive(Number(ticker())), what + ": the same program runs")
    }

    steps: [
        function() { a = app.windows[0]; a.width = 900; a.height = 500; probe.activate(a); app.createWindow(""); until(function() { return app.windows.length === 2 && ready(a, 0) && ready(app.windows[1], 0) }, "two windows") },
        function() { b = app.windows[1]; b.width = 900; b.height = 500; probe.activate(a); tabsOf(b).addTab(); tabsOf(a).addTab(); until(function() { return b.tabCount === 2 && ready(b, 1) && a.tabCount === 2 && ready(a, 1) }, "two tabs in each") },
        function() { root(a, 1).split(Qt.Horizontal); until(function() { return leaves(a, 1).length === 2 && ready(a, 1) }, "a split") },
        function() { leaves(a, 1)[1].split(Qt.Vertical); until(function() { return leaves(a, 1).length === 3 && ready(a, 1) }, "another split") },
        function() {
            id = rows(a)[1]
            var l = leaves(a, 1)
            type(l[0], " cat > ~/tick.sh <<'E'\nfor s in HUP INT TERM TSTP CONT USR1 QUIT; do trap \"echo $s >> ~/signals\" $s; done\ntrap 'echo WINCH >> ~/signals' WINCH\necho $$ > ~/ticker\nn=0\nwhile :; do echo tick $n; n=$((n+1)); [ $((n % 20)) = 0 ] && sleep 0.02; done\nE\nclear; bash ~/tick.sh\n")
            type(l[1], " seq 1 60000; touch ~/long\n")
            type(l[2], " seq 1 300 > ~/l; less ~/l\n")
            until(function() { return probe.run("test -e ~/long && test -s ~/ticker && echo y") !== "" }, "programs")
        },
        function() { pause(1500) },
        function() {
            var l = leaves(a, 1)
            kept.lengthy = probe.historyOf(session(l[1])); kept.less = probe.historyOf(session(l[2])); kept.told = signals().length
            say("before: " + ticks(a, 1).n + " ticks, long history " + kept.lengthy.split("\n").length + " rows, the full-screen program's " + kept.less.split("\n").length + " rows, signals " + signals().length)
            var m = move(a, b, 0); same(m.r, "ok", "to the other window, while it prints, in " + m.ms + " ms")
            probe.activate(b); pause(1500)
        },
        function() {
            checkTicks(b, 0, "there")
            var l = leaves(b, 0)
            var rowsThere = probe.historyOf(session(l[1]))
            check(rowsThere === kept.lengthy, "there: the long history is the same, " + rowsThere.split("\n").length + " rows")
            check(/^1\s*$/m.test(rowsThere) && /^60000\s*$/m.test(rowsThere), "from its first row to its last")
            same(probe.run("pgrep -P " + pid(l[2]) + " less | wc -l").trim(), "1", "there: the full-screen program runs")
            var t0 = Date.now(); for (var i = 0; i < 10; i++) { move(b, a, -1); move(a, b, 0) }
            say("20 moves in " + (Date.now() - t0) + " ms")
            pause(1500)
        },
        function() {
            checkTicks(b, 0, "after 20 moves")
            check(probe.historyOf(session(leaves(b, 0)[1])) === kept.lengthy, "after 20 moves: the long history is the same")
            same(rows(a).length + " " + rows(b).length, "1 3", "its tabs")
            var m = move(b, null, -1); same(m.r, "ok", "to a window of its own in " + m.ms + " ms")
            probe.activate(app.windows[2]); pause(1500)
        },
        function() {
            checkTicks(app.windows[2], 0, "its own window")
            check(probe.historyOf(session(leaves(app.windows[2], 0)[1])) === kept.lengthy, "its own window: the long history is the same")
            probe.run("kill -9 " + ticker())
        }
    ]
}
