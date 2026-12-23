// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Every kind of pane goes to another window whole: nothing of it stays in the one
// it leaves, its native view goes along, and it is drawn there. cocoa only.
import QtQuick
Driver {
    id: t
    patience: 15000
    property var a; property var b; property string id: ""; property var leaf: null; property var before: ({})
    property string home: probe.run("printf %s \"$HOME\"")
    function natives(win) { return probe.nativeViews(win).filter(function(v) { return /WebView|Host|View/.test(v) }) }
    function over(win, item) {
        var r = item.mapToItem(null, 0, 0, item.width, item.height)
        return natives(win).filter(function(v) {
            var m = /^(\S+) ([-\d.e]+),([-\d.e]+) ([-\d.e]+)x([-\d.e]+)( hidden)?$/.exec(v)
            return m && !m[6] && m[2] > r.x - 2 && m[2] - r.x < r.width && m[4] <= r.width + 2 && m[4] > 20 && m[5] > 20 && m[5] <= r.height + 2
        }).length
    }
    function ink(item) { var i = probe.inkOf(item); return 100 * i.ink / i.pixels }
    property var kinds: [
        { what: "a browser pane's start page", open: { paneKind: "browser", url: "" }, item: function(l) { return l.browser }, drawn: true },
        { what: "a web page", open: { paneKind: "browser", url: "data:text/html,<h1>page</h1>" }, item: function(l) { return l.browser }, ready: function(i) { return !i.loading }, native: true },
        { what: "a simulator pane with no device", open: { paneKind: "simulator", udid: "00000000-0000-0000-0000-0000000000A2" }, item: function(l) { return l.simulator }, drawn: true },
        { what: "an Android pane with no tools", open: { paneKind: "android", avd: "CRTPlusTestNoSuchAvd" }, item: function(l) { return l.android }, drawn: true },
        { what: "an editor", file: "notes.txt", kind: "text", native: true },
        { what: "a picture", file: "pic.png", kind: "image", native: true },
        { what: "a PDF", file: "doc.pdf", kind: "pdf", native: true },
        { what: "a Quick Look preview", file: "letter.docx", kind: "quicklook", native: true },
        { what: "a file that is not there", file: "gone.txt", kind: null }
    ]
    function kindSteps(k) {
        return [
            function() {
                tabsOf(a).addTab()
                until(function() { return a.tabCount === 2 && ready(a, 1) }, "a tab for " + k.what)
            },
            function() {
                id = rows(a)[1]
                var term = leaves(a, 1)[0]
                term.split(Qt.Horizontal, k.file ? { paneKind: "file", path: home + "/" + k.file, line: 1 } : k.open)
                leaf = leaves(a, 1).filter(function(l) { return !l.terminal })[0]
                until(function() { return leaf && (k.file ? leaf.fileView && (k.kind === null || leaf.fileView.kind === k.kind) && !leaf.fileView.loading : k.item(leaf) && (!k.ready || k.ready(k.item(leaf)))) }, k.what)
            },
            function() { pause(700) },
            function() {
                var item = k.file ? leaf.fileView : k.item(leaf), p = root(a, 1), host = p.tabHost
                before = { native: over(a, item), ink: ink(leaf) }
                if (k.native) check(before.native > 0, k.what + ": its native view, before: " + natives(a).join(" | "))
                p.leaveWindow()
                same(probe.stillIn(p), "", k.what + ": nothing of it stays behind")
                p.enterWindow(a, tabsOf(a), host)
                pause(400)
            },
            function() {
                var item = k.file ? leaf.fileView : k.item(leaf)
                same(app.moveTab(a, id, b, -1, null, true), "ok", k.what + ": moved")
                pause(900)
            },
            function() {
                var item = k.file ? leaf.fileView : k.item(leaf), now = { native: over(b, item), ink: ink(leaf) }
                say(k.what + " " + Math.round(leaf.width) + "x" + Math.round(leaf.height) + ": before " + JSON.stringify(before) + ", there " + JSON.stringify(now))
                if (k.native) { same(now.native, before.native, k.what + ": its native view over it there"); same(over(a, item), 0, k.what + ": none left") }
                if (k.drawn) check(now.ink > 0.5 && Math.abs(now.ink - before.ink) < 3, k.what + ": drawn there")
                tabsOf(b).currentIndex = b.tabCount - 1
                tabsOf(b).closeTab(b.tabCount - 1, true)
                until(function() { return b.tabCount === 1 }, "closed")
            }
        ]
    }
    steps: [
        function() {
            probe.run("cd \"$HOME\" && i=1; while [ $i -le 90 ]; do echo line $i; i=$((i+1)); done > notes.txt; textutil -convert docx -output letter.docx notes.txt; /usr/bin/python3 - <<'XXX'\nimport struct, zlib\nw, h = 120, 80\nraw = b''.join(b'\\0' + bytes([200, x * 2 % 255, y * 3 % 255]) * 1 + b''.join(bytes([x * 2 % 255, y * 3 % 255, 90]) for x in range(1, w)) for y in range(h) for x in [0])\nc = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))\nopen('pic.png', 'wb').write(b'\\x89PNG\\r\\n\\x1a\\n' + c(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + c(b'IDAT', zlib.compress(raw)) + c(b'IEND', b''))\no = [b'<</Type/Catalog/Pages 2 0 R>>', b'<</Type/Pages/Kids[3 0 R]/Count 1>>', b'<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 200]/Contents 4 0 R/Resources<</Font<</F 5 0 R>>>>>>', b'<</Length 41>>stream\\nBT /F 24 Tf 40 100 Td (A document) Tj ET \\nendstream', b'<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>']\np = b'%PDF-1.4\\n'; at = []\nfor n, x in enumerate(o): at.append(len(p)); p += b'%d 0 obj' % (n + 1) + x + b'endobj\\n'\ns = len(p); p += b'xref\\n0 6\\n0000000000 65535 f \\n' + b''.join(b'%010d 00000 n \\n' % i for i in at) + b'trailer<</Size 6/Root 1 0 R>>\\nstartxref\\n%d\\n%%%%EOF' % s\nopen('doc.pdf', 'wb').write(p)\nXXX\n")
            a = app.windows[0]; a.x = 10; a.y = 40; a.width = 900; a.height = 600; app.createWindow("")
            until(function() { return app.windows.length === 2 && ready(a, 0) && ready(app.windows[1], 0) }, "two windows")
        },
        function() { b = app.windows[1]; b.x = 100; b.y = 80; b.width = 900; b.height = 600; var s = steps.slice(); for (var k of kinds) s = s.concat(kindSteps(k)); steps = s; pause(300) }
    ]
}
