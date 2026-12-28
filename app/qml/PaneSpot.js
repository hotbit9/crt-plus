// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

.pragma library

// Where a pane goes that an AI tool opens without saying where: rule 4 of the
// Orchestrator's rules (Orchestrator.js), kept here for every AI tool. A pane
// is split in halves, so both have the same size.

// What a pane needs to be read, in a terminal's characters: text about 80
// columns by 20 rows, a little less still serving; and a device's picture,
// fitted in its place, the height of so many rows on its longer side.
var COLUMNS = 70
var ROWS = 18
var DEVICE_ROWS = 25

// How many times as large as another a pane is before it counts as larger.
var LARGER = 1.02

// A device's shape, the width of its screen to its height, where only its
// kind is known.
var PHONE = 0.46
var TABLET = 1.33

/// The side of `pane` a new one goes on: { below, fits }, `fits` whether both
/// can then be read. `pane`: { w, h, shape }, its size in points and the shape
/// of the device it shows, 0 for none; `shape`: the same of the new pane.
/// `cell`: { w, h }, a character's size in points. `only`: it is its tab's
/// only pane, split along its longer side; one of several becomes two columns
/// only from half as wide again as it is high, so that the halves of a window
/// make a grid, not a row of thin columns. With a device in either half, the
/// side where its picture is larger; for one of several, the other where only
/// that fits.
function side(pane, shape, cell, only) {
    var across = { w: pane.w / 2, h: pane.h }, stacked = { w: pane.w, h: pane.h / 2 }
    function fits(half) {
        return _reads(half, shape, cell) && _reads(half, pane.shape, cell)
            && (!(pane.shape > 0) || _picture(half, pane.shape) >= 0.75 * _picture(pane, pane.shape))
    }
    var shown = shape > 0 ? shape : pane.shape
    if (!(shown > 0)) {
        var below = pane.w < pane.h * (only ? 1 : 1.5)
        return { below: below, fits: fits(below ? stacked : across) }
    }
    var larger = _picture(stacked, shown) > _picture(across, shown)
    if (fits(larger ? stacked : across)) return { below: larger, fits: true }
    return !only && fits(larger ? across : stacked) ? { below: !larger, fits: true } : { below: larger, fits: false }
}

/// The pane to split for a new one of `shape`, and the side it goes on:
/// { index, below }, `index` in `panes`, which are those that may be split,
/// each as side() takes it, with `own` for the asking tool's own; null when
/// none has the room. The largest one, the first of those about as large; the
/// tool's own only when it is clearly larger, but first of all for a device,
/// which belongs beside its tool.
function pick(panes, shape, cell) {
    var best = null, most = 0
    for (var i = 0; i < panes.length; i++) {
        var pane = panes[i], at = side(pane, shape, cell, false)
        if (!at.fits) continue
        var room = pane.w * pane.h * (!pane.own ? 1 : shape > 0 ? Infinity : 0.9)
        if (best && room <= most * LARGER) continue
        best = { index: i, below: at.below }
        most = room
    }
    return best
}

/// The index in `panes` of the largest, the first of those about as large.
function largest(panes) {
    var best = 0
    for (var i = 1; i < panes.length; i++)
        if (panes[i].w * panes[i].h > panes[best].w * panes[best].h * LARGER) best = i
    return best
}

// Whether what is shown in `place` can be read there: text, or the picture of
// a device of `shape`.
function _reads(place, shape, cell) {
    if (!(shape > 0)) return place.w >= COLUMNS * cell.w && place.h >= ROWS * cell.h
    var height = _picture(place, shape)
    return Math.max(height, height * shape) >= DEVICE_ROWS * cell.h
}

// The height of the picture of a device of `shape`, fitted in `place`.
function _picture(place, shape) {
    return Math.min(place.h, place.w / shape)
}
