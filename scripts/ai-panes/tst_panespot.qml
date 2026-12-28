// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Where a pane goes that an AI tool opens without saying where
// (app/qml/PaneSpot.js). Run by scripts/test-ai-panes.sh.

import QtQuick
import QtTest
import "PaneSpot.js" as PaneSpot

TestCase {
    name: "PaneSpot"

    readonly property var cell: ({ w: 8, h: 17 })

    function pane(w, h, more) { return Object.assign({ w: w, h: h, shape: 0, own: false }, more || {}) }

    /// The panes of a window of `w` by `h` points after the asking tool, alone
    /// in its tab, opened `count` text panes one after another: { x, y, w, h,
    /// own } each, and what the last one was told ("" or "no room").
    function grown(w, h, count, size) {
        var panes = [Object.assign(pane(w, h, { own: true }), { x: 0, y: 0 })]
        for (var i = 0; i < count; i++) {
            var at = panes.length === 1 ? { index: 0, below: PaneSpot.side(panes[0], 0, size || cell, true).below }
                                        : PaneSpot.pick(panes, 0, size || cell)
            if (!at) return { panes: panes, said: "no room" }
            var split = panes[at.index], half = Object.assign({}, split, { own: false })
            if (at.below) { split.h /= 2; half.h = split.h; half.y = split.y + split.h }
            else { split.w /= 2; half.w = split.w; half.x = split.x + split.w }
            panes.splice(at.index + 1, 0, half)
        }
        return { panes: panes, said: "" }
    }
    function sizes(panes) { return panes.map(function(p) { return p.w + "x" + p.h }).join(" ") }

    // --- a tab's only pane ---

    function test_onlyPaneAlongItsLongerSide() {
        compare(PaneSpot.side(pane(1024, 768), 0, cell, true).below, false)
        compare(PaneSpot.side(pane(700, 1000), 0, cell, true).below, true)
        compare(PaneSpot.side(pane(1000, 1000), 0, cell, true).below, false, "side by side when neither is longer")
    }

    // --- a grid, not columns or rows ---

    function test_grid_data() {
        return [ { tag: "maximized on a 5K display", w: 2560, h: 1360 }, { tag: "ultrawide", w: 3440, h: 1360 },
                 { tag: "a laptop's window", w: 1512, h: 900 } ]
    }
    function test_grid(size) {
        var two = grown(size.w, size.h, 1).panes
        compare(sizes(two), size.w / 2 + "x" + size.h + " " + size.w / 2 + "x" + size.h, "two side by side")
        var four = grown(size.w, size.h, 3).panes
        compare(four.length, 4)
        four.forEach(function(p) { compare(p.w + "x" + p.h, size.w / 2 + "x" + size.h / 2, "four, two by two") })
        verify(four[0].own && four[0].x === 0 && four[0].y === 0, "the asking tool's pane keeps its place")
    }
    function test_ownPaneIsLeftWhole() {
        // Of two panes as large, the other one.
        var three = grown(2560, 1360, 2).panes
        compare(sizes(three), "1280x1360 1280x680 1280x680")
        verify(three[0].own)
        // Also when it comes after it.
        compare(PaneSpot.pick([pane(1280, 1360), pane(1280, 1360, { own: true })], 0, cell).index, 0)
        // Until it is clearly the largest.
        compare(PaneSpot.pick([pane(1280, 1360, { own: true }), pane(1280, 1300)], 0, cell).index, 1)
        compare(PaneSpot.pick([pane(1280, 1360, { own: true }), pane(1280, 900)], 0, cell).index, 0)
    }
    function test_firstOfThoseAsLarge() {
        compare(PaneSpot.pick([pane(900, 700), pane(901, 700), pane(900, 701)], 0, { w: 6, h: 12 }).index, 0)
        compare(PaneSpot.pick([pane(900, 700), pane(1300, 700), pane(1300, 700)], 0, cell).index, 1)
    }

    // --- room ---

    function test_everyPaneStaysReadable_data() {
        return [ { tag: "5K", w: 2560, h: 1360, cell: { w: 8, h: 17 } }, { tag: "5K, large type", w: 2560, h: 1360, cell: { w: 12, h: 25 } },
                 { tag: "laptop", w: 1512, h: 900, cell: { w: 7, h: 15 } }, { tag: "tall", w: 1440, h: 2480, cell: { w: 8, h: 17 } } ]
    }
    function test_everyPaneStaysReadable(size) {
        var all = grown(size.w, size.h, 40, size.cell)
        compare(all.said, "no room", "it ends")
        verify(all.panes.length > 1)
        all.panes.forEach(function(p) {
            verify(p.w >= PaneSpot.COLUMNS * size.cell.w && p.h >= PaneSpot.ROWS * size.cell.h, sizes([p]))
            verify(p.w <= 4 * p.h, "no flat row: " + sizes([p]))
        })
    }
    function test_noRoom() {
        // A window of 80 by 26, split once: neither half can spare any.
        compare(PaneSpot.pick([pane(512, 740, { own: true }), pane(512, 740)], 0, cell), null)
        compare(PaneSpot.pick([], 0, cell), null)
        // The largest cannot, a smaller one can: 2:1 but too low, 1:1.
        compare(PaneSpot.pick([pane(1110, 700), pane(800, 640)], 0, { w: 8, h: 17 }).index, 1)
    }
    function test_aNamedPaneIsSplitAnyway() {
        var at = PaneSpot.side(pane(512, 740), 0, cell, false)
        compare(at.fits, false)
        compare(at.below, true)
    }

    // --- devices ---

    function test_phoneTallTabletWide() {
        var half = pane(1280, 1360, { own: true })
        compare(PaneSpot.side(half, PaneSpot.PHONE, cell, false).below, false, "a phone in a tall, narrow place")
        compare(PaneSpot.side(half, PaneSpot.TABLET, cell, false).below, true, "a tablet in a wide one")
        // Beside the only pane of a small window, though its text is cut there.
        compare(PaneSpot.side(pane(1024, 740), PaneSpot.PHONE, cell, true).below, false)
        compare(PaneSpot.side(pane(1024, 900), PaneSpot.PHONE, cell, true).below, false)
        compare(PaneSpot.side(pane(1024, 740), PaneSpot.PHONE, cell, false).below, false, "named: where it is larger")
        compare(PaneSpot.side(pane(1024, 740), PaneSpot.PHONE, cell, false).fits, false, "too small below, text cut beside it")
    }
    function test_deviceBesideItsTool() {
        var panes = [pane(1280, 1360), pane(1280, 680), pane(1280, 680, { own: true })]
        compare(PaneSpot.pick(panes, PaneSpot.PHONE, cell).index, 2, "beside the tool, a smaller pane")
        compare(PaneSpot.pick(panes, 0, cell).index, 0)
        // Its own pane has no room to spare: the largest that has.
        panes[2].w = panes[2].h = 400
        compare(PaneSpot.pick(panes, PaneSpot.PHONE, cell).index, 0)
    }
    function test_deviceWhereTheTextFits() {
        // The tool would be left 60 columns beside the phone: it goes below.
        var at = PaneSpot.side(pane(960, 1360, { own: true }), PaneSpot.PHONE, cell, false)
        compare(at.below, true)
        compare(at.fits, true)
    }
    function test_aShownDeviceKeepsItsPicture() {
        var phone = pane(640, 1360, { shape: PaneSpot.PHONE })
        compare(PaneSpot.side(phone, 0, cell, false).fits, false, "half its picture, or no room for text")
        // Across a wide place its picture stays as it is.
        var wide = pane(1280, 680, { shape: PaneSpot.PHONE })
        var at = PaneSpot.side(wide, 0, cell, false)
        compare(at.below, false)
        compare(at.fits, true)
        compare(PaneSpot.pick([pane(700, 680, { own: true }), wide], 0, cell).index, 1)
        compare(PaneSpot.side(wide, PaneSpot.PHONE, cell, false).fits, true, "a second phone beside it")
    }
}
