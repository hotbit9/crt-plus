// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What a key typed with Option held sends, as the Mac's keyboard brings it: the
// character the layout gives, alone, such as the pipe and the backslash of a
// German keyboard; but ESC first for Return, for programs that take Option for
// Meta, and Delete as without it. cocoa only.
import QtQuick
Driver {
    id: t
    property var a
    property int n: 0
    // Typed, its key's code and what the key types alone; the bytes sent.
    readonly property var keys: [
        ["|", 26, "7", "|"], ["\\", 26, "/", "\\"], ["@", 37, "l", "@"], ["[", 23, "5", "["], ["~", 45, "n", "~"],
        ["\u2264", 43, ",", "{e2}{89}{a4}"], ["\u20ac", 14, "e", "{e2}{82}{ac}"],
        ["\u007f", 51, "\u007f", "{7f}"], ["\r", 36, "\r", "{1b}{0d}"]
    ]
    function text() { return leaves(a, 0)[0].terminal.recentText(200) }
    function each(k) {
        return [
            function() { probe.keyTyped(a, "<", 43); probe.keyTyped(a, k[0], k[1], k[2]); probe.keyTyped(a, ">", 47); pause(250) },
            function() {
                var got = text().replace(/\s+/g, "").split("<").pop()
                same(got, k[3] + ">", "Option and " + JSON.stringify(k[2]) + ", which gives " + JSON.stringify(k[0]))
            }
        ]
    }
    steps: [
        function() { a = app.windows[0]; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() { type(leaves(a, 0)[0], "stty raw -echo; perl -e '$|=1; while (sysread STDIN,$c,1) { print $c =~ /[!-~]/ ? $c : sprintf \"{%02x}\",ord $c }'\r"); pause(1500) }
    ].concat(...keys.map(each))
}
