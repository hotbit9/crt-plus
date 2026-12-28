// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// How the Chat View paces a reply it prints (Printing.js): a short one at the
// start speed, all of it; a long one at that speed for its first rows, then
// faster and faster, its speed with no jump, all of it within the longest
// wait, never more than 60% of it at the start speed; a reply that grows as it
// prints goes on from where it is, at the speed it has, nothing shown taken
// back. Where it stops: never inside a table, a code block, a styled span, a
// code span or a link, nor among a line's leading marks. And the keys an AI
// tool may set of it (ProfileTools.js), loaded as off in a profile that holds
// none of them.
import QtQuick
import "../move-tab"
import "../../app/qml/Printing.js" as Printing
import "../../app/qml/MarkdownTable.js" as MarkdownTable
import "../../app/qml/ProfileTools.js" as ProfileTools
Driver {
    id: t
    function near(x, want, by) { return Math.abs(x - want) <= by }
    function words(n) { var out = []; for (var i = 0; i < n; i++) out.push(["status", "of", "the", "ship", "is", "nominal"][i % 6]); return out.join(" ") }
    steps: [
        function() {
            // ---- the first rows
            same(Printing.firstRows("one\ntwo\nthree\nfour", 40, 3), 14, "three short lines, each with its break")
            same(Printing.firstRows("aaaa bbbb cccc dddd", 10, 3), 20, "a long line wrapped at a space, as rows")
            same(Printing.firstRows("abcdefghijklmnopqrstuvwxyz", 10, 2), 22, "no space: cut at the columns")

            // ---- a short reply: even, at the start speed
            var p = Printing.pace(120, 60, 60, 6)
            same(p.end, 2, "120 characters at 60 a second: 2 s")
            check(near(Printing.at(p, 1), 60, 1e-9) && Printing.at(p, 3) === 120, "60 at 1 s, all of it at the end")
            same(Printing.speed(p, 1.5), 60, "one speed")

            // ---- a long one: slow rows, then faster, all of it in 6 s
            var total = 20000
            p = Printing.pace(total, 120, 60, 6)
            check(near(Printing.at(p, 1), 60, 1e-9), "its first rows at 60 a second")
            same(p.t0, 2, "120 characters of rows: 2 s at the start speed")
            check(near(Printing.at(p, 6), total, 0.5), "all of it at 6 s: " + Printing.at(p, 6))
            same(p.end, 6, "the longest wait")
            var before = Printing.speed(p, 2 - 1e-6), after = Printing.speed(p, 2 + 1e-6)
            check(near(before, after, 0.01), "no jump in the speed where it speeds up: " + before + " / " + after)
            var last = -1, rises = true
            for (var s = 0; s <= 6; s += 0.05) {
                var n = Printing.at(p, s)
                if (n < last) rises = false
                last = n
            }
            check(rises, "it only grows")
            var q = Printing.pace(total, 1000, 60, 6)
            same(q.t0, 3.6, "the slow rows: at most 60% of the wait (6 · 0.6 s)")

            // ---- a reply that grows as it prints
            var g = Printing.pace(100, 100, 60, 6), tg = 1
            var shown = Printing.at(g, tg)
            var g2 = Printing.grown(g, tg, 400, 120, 60, 6)
            check(near(Printing.at(g2, tg), shown, 1e-6), "grown in the slow rows: the same so far")
            var g3 = Printing.grown(p, 5, 30000, 120, 60, 6)
            check(near(Printing.at(g3, 5), Printing.at(p, 5), 1e-6), "grown while it speeds up: nothing taken back")
            check(near(Printing.speed(g3, 5), Printing.speed(p, 5), 1e-6), "at the speed it had")
            check(near(Printing.at(g3, 6), 30000, 0.5), "and all of it by the longest wait")
            var g4 = Printing.grown(p, 7, 25000, 120, 60, 6)
            check(near(Printing.at(g4, 7.5), 25000, 0.5) && Printing.at(g4, 7) >= total - 0.5, "past the wait: all of it half a second on")
        },
        function() {
            // ---- where it stops
            var table = "Here:\n| a | b |\n|---|---|\n| 1 | 2 |\nafter"
            var bl = MarkdownTable.blocks(table)
            same(JSON.stringify(bl), JSON.stringify([{ from: 6, to: 6 + 9 + 1 + 9 + 1 + 9 }]), "the table's place")
            same(Printing.cut(table, 6), 6, "up to the table: not in it")
            same(Printing.cut(table, 7), bl[0].to, "into it: all of it")
            var code = "Run:\n```sh\nmake\nmake test\n```\nThen go."
            var cb = MarkdownTable.blocks(code)[0]
            same(code.substring(cb.from, cb.to), "```sh\nmake\nmake test\n```", "the code block's place, its fences in it")
            same(Printing.cut(code, cb.from + 2), cb.to, "into it: all of it")
            var open = "Run:\n```\nmake"
            same(Printing.cut(open, 7), open.length, "a code block still open: to the end")
            same(Printing.cut("one **bold** two", 6), 12, "inside a bold span: past it")
            same(Printing.cut("one `x y` two", 5), 9, "inside a code span: past it")
            same(Printing.cut("see [the site](https://x.y/z) now", 8), 29, "inside a link: past it")
            same(Printing.cut("a ~~gone~~ b", 4), 10, "inside a strike: past it")
            same(Printing.cut("## Heading", 1), 3, "among a heading's marks: past them")
            same(Printing.cut("- item", 0), 2, "a list item's mark")
            same(Printing.cut("plain words here", 5), 5, "plain words: where it is")
            same(Printing.cut("abc", 9), 3, "past the end: the end")
            check(Printing.paragraphEnded("one\n\ntwo", 3, 5) && !Printing.paragraphEnded("one\ntwo", 2, 6), "a blank line ends a paragraph")
            check(Printing.paragraphEnded("one\n\ntwo", 4, 6), "with its first break printed before")
        },
        function() {
            // ---- the keys an AI tool may set
            var r = ProfileTools.checkSettings(JSON.stringify({ slowPrinting: true, slowPrintingSpeed: 60, slowPrintingLongest: 6,
                                                               printingSound: true, printingSoundVolume: 0.5 }))
            check(r.ok, "the five printing keys: " + JSON.stringify(r))
            check(!ProfileTools.checkSettings(JSON.stringify({ slowPrintingSpeed: 5 })).ok, "a start speed under 10: refused")
            check(!ProfileTools.checkSettings(JSON.stringify({ printingSoundVolume: 2 })).ok, "a volume over 1: refused")
            check(ProfileTools.checkSettings(JSON.stringify({ printingSoundName: "teletype", promptSound: "none" })).ok, "the sounds by name")
            check(!ProfileTools.checkSettings(JSON.stringify({ printingSoundName: "none" })).ok, "a sound of no such name: refused")
            check(ProfileTools.checkSettings(JSON.stringify({ thinkingMessages: "One…\nTwo…", compactingMessage: "" })).ok, "thinking messages, a line each")
            check(!ProfileTools.checkSettings(JSON.stringify({ thinkingMessages: "a".repeat(81) })).ok, "a line over 80 characters: refused")
            check(!ProfileTools.checkSettings(JSON.stringify({ thinkingMessages: "\n".repeat(20) })).ok, "over 20 lines: refused")
            check(!ProfileTools.checkSettings(JSON.stringify({ compactingMessage: "a\nb" })).ok, "two compacting messages: refused")
            check(!ProfileTools.checkSettings(JSON.stringify({ thinkingMessages: "a\u202Eb" })).ok, "one that turns its text around: refused")
            var loaded = ProfileTools.loadedAppearance({ fontColor: "#ffffff" })
            same([loaded.slowPrinting, loaded.printingSound, loaded.slowPrintingSpeed, loaded.slowPrintingLongest].join(),
                 "false,false,60,6", "a profile with none of them: off, at the defaults")
        }
    ]
}
