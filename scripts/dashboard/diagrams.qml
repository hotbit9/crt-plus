// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// A ```mermaid block in a reply in a pane's Chat View, drawn as its diagram
// (MermaidRenderer, `diagrams`; RepliesView's DiagramPart): a flowchart, a pie
// and an xychart, each a picture in the card's colors on the block's panel, as
// wide as the diagram is, the raw block gone; its language and Copy over it as
// a code block's, Copy giving the picture shown, its menu Copy Image and Copy
// Code. In a profile or look of one phosphor, Default and Color left of Copy,
// Default chosen first; Color shows the diagram as a pane of Cupertino Color
// does, Copy then giving that, and is kept as profiles change and as the view
// is made again; a profile of colors has Copy alone. A block mermaid cannot
// read stays the raw block, its Copy the code's, as does one over 20,000
// characters, which is never drawn. What is over a diagram is measured as it
// is laid out, Default and Color too, for one narrower than that, and all of
// it is within the panel, its language whole. A diagram's image node, from a
// server on this Mac, is drawn without its image, nothing loaded from the
// server, which a load from the harness reaches. A look
// of other colors has each drawn again in them, as wide. A picture half out of
// the feed draws nothing past it. A trackpad's pinch over three large diagrams
// has each drawn at the size it ends at within a second of its end, the sizes
// it passed through not drawn. A window closed with drawings still to come, and
// the app quitting with one on its way, harm nothing; one drawn after the
// window closed is drawn. The renderer's page goes 60 s after its last drawing,
// its WebContent process with it. Its WebContent process ending while one is
// on its way has that one drawn in a new page a while later, not failed;
// ending as mermaid's script is read into a new page, again and again, harms
// nothing, each drawn in the end; ending as one is drawn, three times, fails
// that one, its card keeping the raw block. A block mermaid cannot read fails
// at once, not tried again. The cards are put into the view as its
// reads of a transcript put them; its AI tool is ai-standin.zsh, sent nothing.
// The clipboard is the harness's own. Drawn into PICTURES, when set. cocoa
// only.
import QtQuick
import "../../app/qml/utils.js" as Utils
DashboardDriver {
    id: t
    readonly property string aiId: "d1a6d1a6-1111-4222-8333-444444444444"
    readonly property string otherId: "d1a6d1a6-5555-4666-8777-888888888888"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    property var view: null
    property var b: null
    property real since: 0
    property real drawnAt: 0
    property int revision: 0
    property int webPid: 0
    property real xyWidth: 0
    property string xySource: ""
    property var xyInk: null
    property var strip: null
    property var away: null
    property int port: 0
    property real size0: 0
    property real pinched: 0
    property int nearParts: 0
    property real pageAt: 0
    property real askedAt: 0
    property var monoPie: null
    property var monoSources: ({})
    property var shownPie: null
    // Cupertino Color's: its pictures shown, and its chart's bar and line.
    property var colorSources: ({})
    property var colorChart: null
    property var monoChosen: null
    property string monoPicture: ""
    property string monoChartPicture: ""

    function named(v, name) { return v ? all(v, function(i) { return i.objectName === name }, true)[0] || null : null }

    // ---- the replies' texts, synthetic
    readonly property string flowSource: "flowchart LR\n    A[Start] --> B{Ready?}\n    B -->|yes| C[Ship it]\n    B -->|no| D[Fix it]\n    D --> B"
    readonly property string pieSource: "pie title Pets\n    \"Dogs\" : 386\n    \"Cats\" : 85\n    \"Rats\" : 15"
    readonly property string xySource0: "xychart-beta\n    title \"Requests\"\n    x-axis [Mon, Tue, Wed, Thu, Fri]\n"
                                         + "    y-axis \"Count\" 0 --> 30\n    bar [12, 19, 7, 22, 15]\n    line [10, 15, 9, 20, 17]"
    // A bracket never closed: mermaid's parser stops there.
    readonly property string badSource: "flowchart LR\n    A[Start --> B"
    readonly property string longSource: {
        var s = "flowchart TD\n"
        for (var i = 0; s.length <= 20000; i++) s += "    N" + i + " --> N" + (i + 1) + "\n"
        return s
    }
    function fenced(words, source) { return words + "\n```mermaid\n" + source + "\n```" }
    readonly property string flowText: fenced("The flow:", flowSource)
    readonly property string pieText: fenced("The pets:", pieSource)
    readonly property string xyText: fenced("The week:", xySource0)
    readonly property string badText: fenced("This one is broken:", badSource)
    readonly property string longText: fenced("A long one:", longSource)
    // ---- the terminal's colors: a pie of five, a chart of a bar and a line,
    // a flowchart; a code block, for the colors its CodeHighlighter takes
    // from the terminal (its palette).
    readonly property string langSource: "pie title Languages\n    \"Python\" : 40\n    \"C++\" : 25\n    \"Swift\" : 20\n"
                                         + "    \"Rust\" : 10\n    \"Go\" : 5"
    readonly property string barLineSource: "xychart-beta\n    title \"Builds\"\n    x-axis [Mon, Tue, Wed, Thu, Fri, Sat]\n"
                                            + "    y-axis \"Count\" 0 --> 30\n    bar [22, 25, 24, 26, 23, 25]\n    line [20, 12, 27, 8, 24, 16]"
    readonly property string nodeSource: "flowchart LR\n    P[Plan] --> B[Build]"
    readonly property string langText: fenced("The languages:", langSource)
    readonly property string barLineText: fenced("The builds:", barLineSource)
    readonly property string nodeText: fenced("Two steps:", nodeSource)
    // The smallest flowchart, nearest in width to what is over it.
    readonly property string tinyText: fenced("One:", "flowchart LR\n    A")
    readonly property string codeText: "Its colors:\n```php\nfunction load() { return 1; }\n```"
    // A pie's slices as their sizes go, the largest first: blue, yellow,
    // magenta, green, red (MermaidRenderer's order).
    readonly property var sliceHues: [4, 3, 5, 2, 1]
    function moreSource(n) { return "flowchart TD\n    S" + n + "[Step " + n + "] --> T" + n + "[Then " + n + "]" }
    function more(n) { return fenced("Another, " + n + ":", moreSource(n)) }
    // An image node (mermaid 11.3 on): its picture asked for from `port`.
    function imageSource() {
        return "flowchart TD\n    A@{ img: \"http://127.0.0.1:" + port + "/node.png\", label: \"Pic\", pos: \"t\", w: 60, h: 60, constraint: \"off\" }\n"
             + "    A --> B[Next]"
    }
    function imageText() { return fenced("With a picture:", imageSource()) }
    // Drawn while its WebContent process is ended, three times; one mermaid
    // cannot read.
    readonly property string thriceSource: bigFlowSource + "    N59 --> T[Thrice]"
    readonly property string thriceText: fenced("Thrice:", thriceSource)
    readonly property string unreadableSource: "flowchart LR\n    U[Unread --> V"
    property int endings: 0
    /// Its WebContent process ended as the one of thriceSource is drawn in
    /// it, the `nth` time.
    function endAsThriceDrawn(nth) {
        endings = probe.diagramEndings()
        probe.endDiagramProcessWhenDrawing(thriceSource)
        until(function() { return probe.diagramEndings() > endings }, "ended as it is drawn, the " + nth + " time")
    }
    // Kills of a page's process in its first ms, as mermaid's script is read
    // into it: a view let go inside WebKit's shutdown of the process crashed
    // the app there, 35 to 50 ms after the page was there (measured).
    readonly property var killDelays: [25, 30, 35, 40, 45]
    function killRounds() {
        var s = []
        killDelays.forEach(function(delay, r) {
            s.push(function() {
                if (process() > 0) probe.endDiagramProcess()
                until(function() { return process() === 0 }, "kill " + r + ": no page")
            }, function() {
                put(5500 + r * 10, -1, true, "Kill " + r)
                put(5500 + r * 10, 5501 + r * 10, false, more(10 + r))
                until(function() { return process() > 0 }, "kill " + r + ": a page made")
            }, function() {
                pageAt = Date.now()
                pause(delay)
            }, function() {
                check(probe.endDiagramProcess(), "kill " + r + ": its process ended " + (Date.now() - pageAt) + " ms after its page was there")
                patience = 20000
                until(function() { var status = drawingOf(moreSource(10 + r)).status; return status === "failed" || status === "drawn" }, "kill " + r + ": its drawing done")
            }, function() {
                patience = 10000
                same(drawingOf(moreSource(10 + r)).status, "drawn", "kill " + r + ": its drawing drawn")
            })
        })
        return s
    }
    // Large ones: a 60-node flowchart, a 40-message sequence, a 50-point xychart.
    readonly property string bigFlowSource: {
        var s = "flowchart TD\n"
        for (var i = 1; i < 60; i++) s += "    N" + Math.floor((i - 1) / 2) + "[Node " + Math.floor((i - 1) / 2) + "] --> N" + i + "[Node " + i + "]\n"
        return s
    }
    readonly property string bigSeqSource: {
        var s = "sequenceDiagram\n", who = ["App", "Daemon", "Shell", "Remote", "Agent"]
        for (var i = 0; i < 40; i++) s += "    " + who[i % 5] + "->>" + who[(i * 3 + 1) % 5] + ": message " + i + "\n"
        return s
    }
    readonly property string bigXySource: {
        var xs = [], bars = [], line = []
        for (var i = 0; i < 50; i++) { xs.push("d" + i); bars.push((i * 37) % 90 + 5); line.push((i * 53) % 80 + 10) }
        return "xychart-beta\n    title \"Fifty\"\n    x-axis [" + xs.join(", ") + "]\n    y-axis \"Count\" 0 --> 100\n"
             + "    bar [" + bars.join(", ") + "]\n    line [" + line.join(", ") + "]"
    }
    readonly property var bigOnes: [[fenced("Fifty days:", bigXySource), bigXySource],
                                    [fenced("The tree:", bigFlowSource), bigFlowSource],
                                    [fenced("The talk:", bigSeqSource), bigSeqSource]]

    function put(at, replyAt, mine, text) {
        view._put({ at: at, replyAt: replyAt, mine: mine, sender: mine ? "You" : "", text: text, woken: false, ended: true,
                    fresh: false, command: false, output: "", when: Date.now() })
    }
    function bubbleOf(text) {
        return all(view, function(i) { return (i.objectName === "repliesYou" || i.objectName === "repliesAnswer") && i.visible && i.text === text }, true)[0] || null
    }
    function codesIn(bb) { return bb ? all(bb, function(i) { return i.objectName === "repliesCode" && i.visible }, false) : [] }
    function diagramOf(text) {
        var bb = bubbleOf(text)
        return bb ? all(bb, function(i) { return i.objectName === "repliesDiagram" && i.visible }, true)[0] || null : null
    }
    function pictureOf(text) { return named(diagramOf(text), "repliesDiagramPicture") }
    function drawn(text) { var p = pictureOf(text); return !!p && p.status === Image.Ready && p.width > 0 }
    /// Its picture shown at the cards' text size as it is now.
    function drawnNow(text, source) {
        var d = drawingOf(source), p = pictureOf(text)
        return d.status === "drawn" && !!p && String(p.source) === d.picture && p.status === Image.Ready
    }
    function bigDrawnNow() { return bigOnes.every(function(one) { return drawnNow(one[0], one[1]) }) }
    /// What the renderer says of `source` in the tool's cards' colors, at
    /// the cards' text size; nothing with no renderer.
    function drawingOf(source) {
        if (typeof diagrams === "undefined") return { status: "none" }
        return diagrams.drawing(source, view._toolText, Utils.mix(view._toolCard, view._toolText, 0.08), view.textSize,
                                view._terminalColors)
    }
    function revisionNow() { return typeof diagrams === "undefined" ? -1 : diagrams.revision }
    /// The renderer's WebContent process; 0 for none.
    function process() { return typeof probe.diagramProcess === "function" ? probe.diagramProcess() : 0 }
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    function bringIn(bb) {
        view.following = false
        // Laid out before the feed's height is read, which then has the cards
        // just put in it.
        var y = laidOut(bb).mapToItem(view.feed.contentItem, 0, 0).y
        view.feed.contentY = Math.max(0, Math.min(view.feed.contentHeight - view.feed.height, y - 20))
    }
    function clickMiddle(item) {
        var p = laidOut(item).mapToItem(null, item.width / 2, item.height / 2)
        probe.clickInView(a, p.x, p.y, false, 0, 1)
    }
    readonly property var looks: ["crtPlus", "profileColors", "profileFont"]
    function pickLook(look) { a.paneActions.repliesLookActions[looks.indexOf(look)].trigger() }
    function windowRoot() { var r = a.contentItem; while (r.parent) r = r.parent; return r }
    function picture(name) {
        if (pictures === "") return
        var path = pictures + "/diagrams-" + name + ".png"
        windowRoot().grabToImage(function(result) { say((result.saveToFile(path) ? "      drawn: " : "FAIL  not drawn: ") + path) })
    }
    function rgb(c) { return [Math.round(c.r * 255), Math.round(c.g * 255), Math.round(c.b * 255)] }
    function apart(x, y) { return Math.max(Math.abs(x[0] - y[0]), Math.abs(x[1] - y[1]), Math.abs(x[2] - y[2])) }
    /// Of `item`'s pixels as drawn: how many are near `color`, and its top
    /// left one.
    function inkIn(item, color) {
        var bytes = new Uint8Array(probe.pixelsOf(laidOut(item))), n = 0
        for (var i = 0; i < bytes.length; i += 4)
            if (apart([bytes[i + 2], bytes[i + 1], bytes[i]], color) <= 40) n++
        return { near: n, corner: [bytes[2], bytes[1], bytes[0]], all: bytes.length / 4 }
    }

    function tonesOf(text) {
        var part = named(bubbleOf(text), "repliesCode")
        if (!part) return null
        for (var i = 0; i < part.resources.length; i++)
            if (part.resources[i].objectName === "repliesCodeTones") return part.resources[i]
        return null
    }
    function loadProfile(name) {
        var list = app.appSettings.profilesList
        for (var i = 0; i < list.count; i++)
            if (list.get(i).text === name) { tabsOf(a).loadProfileForCurrentTab(list.get(i).obj_string); return true }
        return check(false, "a built-in profile " + name)
    }
    function contrastOf(x, y) {
        function lum(c) {
            return [0.2126, 0.7152, 0.0722].reduce(function(sum, k, n) {
                var v = c[n] / 255
                return sum + k * (v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4))
            }, 0)
        }
        var p = lum(x), q = lum(y)
        return (Math.max(p, q) + 0.05) / (Math.min(p, q) + 0.05)
    }
    function hueOf(c) {
        var r = c[0] / 255, g = c[1] / 255, b = c[2] / 255, top = Math.max(r, g, b), d = top - Math.min(r, g, b)
        if (d === 0) return -1
        var h = top === r ? ((g - b) / d) % 6 : top === g ? (b - r) / d + 2 : (r - g) / d + 4
        return (h * 60 + 360) % 360
    }
    function hueApart(x, y) { var d = Math.abs(hueOf(x) - hueOf(y)) % 360; return Math.min(d, 360 - d) }
    function chromaOf(c) { return Math.max(c[0], c[1], c[2]) - Math.min(c[0], c[1], c[2]) }
    /// The colors of `item`'s pixels from `from` to `to` of its width, the
    /// most first, with `least` of them at least; neither its panel's nor
    /// its text's.
    function colorsIn(item, d, from, to, least) {
        var bytes = new Uint8Array(probe.pixelsOf(laidOut(item)))
        var width = Math.round(Math.sqrt(bytes.length / 4 * item.width / item.height)), count = {}, n = 0
        var panel = rgb(d.color), text = rgb(d.textColor)
        for (var i = 0; i < bytes.length / 4; i++) {
            var x = (i % width) / width
            if (x < from || x >= to) continue
            n++
            var c = [bytes[4 * i + 2], bytes[4 * i + 1], bytes[4 * i]]
            if (apart(c, panel) <= 6 || apart(c, text) <= 6) continue
            var k = c.join(",")
            count[k] = (count[k] || 0) + 1
        }
        return Object.keys(count).filter(function(k) { return count[k] >= least * n })
            .sort(function(x, y) { return count[y] - count[x] })
            .map(function(k) { return { c: k.split(",").map(Number), n: count[k] } })
    }
    /// A pie's slices, the largest first, as drawn on the left of its
    /// picture, and how much of each color its legend on the right has.
    function slicesOf(text) {
        var d = diagramOf(text), p = pictureOf(text)
        var slices = colorsIn(p, d, 0, 0.74, 0.005).slice(0, 5).map(function(one) { return one.c })
        var legend = colorsIn(p, d, 0.75, 1, 0.0001)
        return { slices: slices, legend: slices.map(function(c) {
            return legend.filter(function(one) { return apart(one.c, c) <= 3 }).reduce(function(sum, one) { return sum + one.n }, 0)
        }), panel: rgb(d.color), text: rgb(d.textColor) }
    }
    /// A chart's bars (its color the most of all) and its line (the most
    /// of the rest, but not a mix of the bars' with the panel).
    function barAndLine(text) {
        var d = diagramOf(text), p = pictureOf(text), all = colorsIn(p, d, 0, 1, 0.0005)
        var bar = all.length ? all[0].c : [0, 0, 0]
        var line = all.slice(1).filter(function(one) { return apart(one.c, bar) > 12 })[0]
        return { bar: bar, line: line ? line.c : bar, panel: rgb(d.color), text: rgb(d.textColor) }
    }
    function fillOf(text) {
        var d = diagramOf(text), all = colorsIn(pictureOf(text), d, 0, 1, 0.001)
        return { fill: all.length ? all[0].c : rgb(d.color), panel: rgb(d.color), text: rgb(d.textColor) }
    }
    function sourcesNow() {
        var s = {}
        ;[langText, barLineText, nodeText].forEach(function(x) { var q = pictureOf(x); s[x] = q ? String(q.source) : "" })
        return s
    }
    function allDrawnAgain(before) {
        return [langText, barLineText, nodeText].every(function(x) {
            var q = pictureOf(x)
            return !!q && q.status === Image.Ready && String(q.source) !== before[x]
        })
    }
    function nearNow() {
        return all(view, function(i) { return i._ask !== undefined && i.block !== undefined && i.near && i.source !== ""
                                              && i.source.length <= 20000 }, false).length
    }
    /// One phosphor's: the slices told apart, read on, in its legend.
    function monoSlices(at) {
        var pie = slicesOf(langText)
        say("      " + at + ": slices " + pie.slices.map(function(c) { return c.join(",") }).join(" | ") + " on " + pie.panel
            + "; in the legend " + pie.legend.join(", ") + " px")
        same(pie.slices.length, 5, at + ": five slices")
        var least = 99
        for (var i = 0; i < pie.slices.length; i++)
            for (var j = i + 1; j < pie.slices.length; j++) least = Math.min(least, contrastOf(pie.slices[i], pie.slices[j]))
        check(least >= 1.25, at + ": any two slices told apart, 1.25:1 at least: " + least.toFixed(2))
        check(pie.slices.every(function(c) { return contrastOf(c, pie.panel) >= 2.9 }), at + ": each slice's label read on it at 3:1: "
              + pie.slices.map(function(c) { return contrastOf(c, pie.panel).toFixed(2) }).join(", "))
        check(pie.legend.every(function(n) { return n >= 30 }), at + ": each slice's color in the legend: " + pie.legend.join(", "))
        check(pie.slices.every(function(c) { return chromaOf(c) < 20 || hueApart(c, pie.text) <= 15 }), at + ": in the text's hue alone")
        return pie
    }
    function monoChart(at) {
        var x = barAndLine(barLineText)
        say("      " + at + ": bars " + x.bar + ", line " + x.line + " on " + x.panel + ": the line " + contrastOf(x.line, x.bar).toFixed(2)
            + ":1 on the bars")
        check(contrastOf(x.line, x.panel) > contrastOf(x.bar, x.panel), at + ": the line brighter than the bars")
        check(contrastOf(x.line, x.bar) >= 2.7, at + ": the line seen over the bars: " + contrastOf(x.line, x.bar).toFixed(2) + ":1")
        var f = fillOf(nodeText)
        check(apart(f.fill, mixed(f.panel, f.text, 0.14)) <= 4, at + ": a node's fill as it was: " + f.fill + " / " + mixed(f.panel, f.text, 0.14))
    }
    /// Where `color` is in `item` as drawn, its pixels' middle, as parts of
    /// its width and height.
    function middleOf(item, color) {
        var bytes = new Uint8Array(probe.pixelsOf(laidOut(item))), width = Math.round(Math.sqrt(bytes.length / 4 * item.width / item.height))
        var sx = 0, sy = 0, n = 0
        for (var i = 0; i < bytes.length / 4; i++)
            if (apart([bytes[4 * i + 2], bytes[4 * i + 1], bytes[4 * i]], color) <= 2) { sx += i % width; sy += Math.floor(i / width); n++ }
        return n ? { x: sx / n / width, y: sy / n / (bytes.length / 4 / width) } : null
    }
    /// The clipboard picture's pixel at (fx, fy), parts of its width and height.
    function clippedAt(png, fx, fy) {
        var bytes = new Uint8Array(png.pixels), x = Math.min(png.width - 1, Math.round(fx * png.width))
        var y = Math.min(png.height - 1, Math.round(fy * png.height)), i = 4 * (y * png.width + x)
        return [bytes[i + 2], bytes[i + 1], bytes[i]]
    }
    /// A right click on `item` at (fx, fy), parts of its width and height:
    /// its menu left open for a choice (`choose`), else closed with none, as
    /// Escape closes it, which a menu read only must be for the next to open.
    function rightClickOn(item, fx, fy, choose) {
        var p = laidOut(item).mapToItem(null, item.width * fx, item.height * fy)
        probe.forgetMenu()
        if (choose) probe.clickInView(a, p.x, p.y, true, 0, 1)
        else probe.contextClickInView(a, p.x, p.y, false)
    }
    /// The Default, Color and Copy over the diagram of `text`.
    function headOf(text) {
        var d = diagramOf(text)
        return { def: named(d, "repliesDiagramDefault"), color: named(d, "repliesDiagramColor"), copy: named(d, "repliesDiagramCopy") }
    }
    function shownIn(item) { return !!item && item.visible && item.width > 0 }
    /// What is over the diagram of `text` all within its panel's edge, its
    /// language whole and left of Default (or of Copy).
    function headFits(text, at) {
        var d = diagramOf(text), h = headOf(text), lang = named(d, "repliesDiagramLabel")
        if (!d || !lang || !h.copy) { check(false, at + ": its head"); return }
        var first = shownIn(h.def) ? h.def : h.copy
        var langEnd = lang.mapToItem(d, lang.implicitWidth, 0).x, firstAt = first.mapToItem(d, 0, 0).x
        var copyEnd = h.copy.mapToItem(d, h.copy.width, 0).x
        check(lang.width >= lang.implicitWidth && langEnd <= firstAt && copyEnd <= d.width - d.border.width,
              at + ": its language whole (" + Math.round(lang.width) + " of " + Math.round(lang.implicitWidth) + "), ending at "
              + Math.round(langEnd) + " before " + Math.round(firstAt) + ", Copy ending at " + Math.round(copyEnd) + " within "
              + Math.round(d.width - d.border.width))
        // What the view measures the head to take (RepliesView._diagramHeadWidth),
        // for a diagram narrower than it: all of it as laid out, "Copied" shown.
        var copied = named(d, "repliesDiagramCopied")
        var needs = lang.mapToItem(d, 0, 0).x + lang.implicitWidth + view._codeLabelGap + copied.implicitWidth
                    + view._codeCopiedGap + (copyEnd - firstAt) + d.border.width
        var measured = typeof view._diagramHeadWidth === "function" ? view._diagramHeadWidth("mermaid") : -1
        check(Math.abs(measured - needs) <= 1, at + ": its head measured as it is laid out: " + Math.round(measured) + " / " + Math.round(needs))
    }
    /// Default and Color there, `color` the one chosen.
    function toggleAs(text, color, at) {
        var h = headOf(text)
        check(shownIn(h.def) && shownIn(h.color), at + ": Default and Color over it")
        check(!!h.def && !!h.color && h.def.on === !color && h.color.on === color, at + ": " + (color ? "Color" : "Default") + " chosen")
    }
    /// The clipboard's PNG: each of `pie`'s slices where it is in the
    /// picture shown, `pie.panel` round it.
    function copiedAs(pie, at) {
        var png = probe.clipboardPicture("public.png"), p = pictureOf(langText)
        same(png.width, drawingOf(langSource).pixelWidth, at + ": as many pixels across as drawn")
        var corner = clippedAt(png, 0.005, 0.005)
        check(apart(corner, pie.panel) <= 3, at + ": the panel round it: " + corner + " / " + pie.panel)
        var where = pie.slices.map(function(c) { return middleOf(p, c) })
        check(where.every(function(m, i) { return !!m && apart(clippedAt(png, m.x, m.y), pie.slices[i]) <= 3 }),
              at + ": each slice's middle as shown: "
              + where.map(function(m, i) { return m ? clippedAt(png, m.x, m.y) + " / " + pie.slices[i] : "none" }).join(", "))
    }
    function sameSlices(x, y) { return x.slices.length === y.slices.length && x.slices.every(function(c, i) { return apart(c, y.slices[i]) <= 2 }) }
    function mixed(x, y, k) { return [0, 1, 2].map(function(n) { return Math.round(x[n] + (y[n] - x[n]) * k) }) }

    /// The checks every diagram drawn passes.
    function drawnAs(text, source, name) {
        var bb = bubbleOf(text), d = diagramOf(text), p = pictureOf(text)
        check(!!d && !!p && p.status === Image.Ready, name + ": its picture shown")
        if (!d || !p) return
        same(codesIn(bb).length, 0, name + ": the raw block gone")
        var info = drawingOf(source)
        same(info.status, "drawn", name + ": drawn")
        check(info.width > 40 && info.height > 40, name + ": its size " + Math.round(info.width) + "x" + Math.round(info.height))
        check(Math.abs(p.width - Math.min(info.width, d.room - 2)) <= 1 && Math.abs(p.height - p.width * info.height / info.width) <= 1,
              name + ": as wide as the diagram, within the card: " + Math.round(p.width) + "x" + Math.round(p.height)
              + " for " + Math.round(info.width) + " in " + Math.round(d.room))
        check(info.pixelWidth >= Math.floor(info.width * 2), name + ": drawn for a Retina screen: " + info.pixelWidth + " px for "
              + Math.round(info.width))
        var label = named(d, "repliesDiagramLabel"), copy = named(d, "repliesDiagramCopy")
        check(!!label && label.visible && label.text === "mermaid", name + ": its language over it")
        check(!!copy && copy.visible && copy.tip === "Copy", name + ": its Copy")
        var ink = inkIn(p, rgb(d.textColor))
        check(ink.near > 150, name + ": drawn in the card's text color: " + ink.near + " of " + ink.all + " px")
        check(apart(ink.corner, rgb(d.color)) <= 8, name + ": on the block's panel: " + ink.corner + " / " + rgb(d.color))
    }

    steps: [
        function() { a = app.windows[0]; a.width = 1500; a.height = 900; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 60000 0\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() {
            probe.reduceMotion(true)
            pickLook("crtPlus")
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "its Chat View, read")
        },
        function() {
            check(typeof diagrams !== "undefined" && !!diagrams, "the renderer there")
            same(process(), 0, "no page before a diagram is asked for")
            since = Date.now()
            put(1000, -1, true, "Draw them")
            put(1000, 1001, false, flowText)
            put(1000, 1002, false, pieText)
            put(1000, 1003, false, xyText)
            put(1000, 1004, false, badText)
            t.patience = 30000
            until(function() { return drawn(flowText) && drawn(pieText) && drawn(xyText) && drawingOf(badSource).status === "failed" }, "the diagrams drawn")
        },
        function() {
            t.patience = 10000
            say("      drawn " + (Date.now() - since) + " ms after the cards came, the page made first")
            bringIn(bubbleOf(flowText))
            pause(300)
        },
        function() { picture("flow"); pause(200) },
        function() {
            drawnAs(flowText, flowSource, "flowchart")
            bringIn(bubbleOf(pieText))
            pause(300)
        },
        function() { picture("pie"); pause(200) },
        function() {
            drawnAs(pieText, pieSource, "pie")
            bringIn(bubbleOf(xyText))
            pause(300)
        },
        function() { picture("xychart"); pause(200) },
        function() {
            drawnAs(xyText, xySource0, "xychart")
            var bb = bubbleOf(badText)
            same(codesIn(bb).length, 1, "a block mermaid cannot read: the raw block")
            check(!diagramOf(badText), "no picture for it")
            // ---- over 20,000 characters
            revision = revisionNow()
            put(2000, -1, true, "And a long one")
            put(2000, 2001, false, longText)
            until(function() { return !!bubbleOf(longText) }, "the long one's card")
        },
        function() { pause(1500) },
        function() {
            same(drawingOf(longSource).status, "tooLong", "over 20,000 characters: too long")
            same(codesIn(bubbleOf(longText)).length, 1, "the raw block")
            check(!diagramOf(longText), "no picture")
            same(revisionNow(), revision, "never drawn")
            // ---- Copy: the picture shown
            bringIn(bubbleOf(flowText))
            pause(300)
        },
        function() {
            // CRT Plus's own look, of one phosphor.
            toggleAs(flowText, false, "the Standard look")
            probe.clearClipboard()
            clickMiddle(named(diagramOf(flowText), "repliesDiagramCopy"))
            until(function() { return probe.clipboardPicture("public.png").width > 0 }, "its Copy: a picture")
        },
        function() {
            same(probe.clipboardPicture("public.png").width, drawingOf(flowSource).pixelWidth, "its Copy: the picture shown")
            same(probe.clipboardText(), "", "not its source")
        },
        function() {
            // ---- an image node, from a server on this Mac
            port = typeof probe.listenHere === "function" ? probe.listenHere() : 0
            check(port > 0, "a server on this Mac: " + port)
            put(2500, -1, true, "With a picture")
            put(2500, 2501, false, imageText())
            until(function() { return !!bubbleOf(imageText()) }, "its card")
        },
        function() {
            bringIn(bubbleOf(imageText()))
            until(function() { return drawn(imageText()) }, "the one with an image node drawn")
        },
        function() { picture("image-node"); pause(1500) },
        function() {
            same(probe.reachedHere(), 0, "nothing loaded from the server")
            var x = new XMLHttpRequest()
            x.open("GET", "http://127.0.0.1:" + port + "/control")
            x.send()
            until(function() { return probe.reachedHere() > 0 }, "the server reached from the harness")
        },
        function() {
            bringIn(bubbleOf(xyText))
            until(function() { return drawn(xyText) }, "the week's chart in sight again")
        },
        function() {
            // ---- another look's colors
            var d = diagramOf(xyText), p = pictureOf(xyText)
            xyWidth = p.width
            xySource = String(p.source)
            xyInk = rgb(d.textColor)
            pickLook("profileColors")
            until(function() { var q = pictureOf(xyText); return !!q && String(q.source) !== xySource && q.status === Image.Ready }, "drawn again in Profile Colors")
        },
        function() { bringIn(bubbleOf(xyText)); pause(300) },
        function() {
            picture("xychart-profile")
            var d = diagramOf(xyText), p = pictureOf(xyText)
            check(apart(rgb(d.textColor), xyInk) > 20, "other colors: " + rgb(d.textColor) + " / " + xyInk)
            drawnAs(xyText, xySource0, "xychart, Profile Colors")
            check(Math.abs(p.width - xyWidth) <= 0.5, "as wide: " + p.width + " / " + xyWidth)
            // ---- half out of the feed: a strip under the feed's bottom edge
            var top = view.feed.mapToItem(view, 0, 0).y + view.feed.height
            strip = Qt.createQmlObject("import QtQuick; Item {}", view)
            strip.x = view.feed.mapToItem(view, 0, 0).x
            strip.y = top
            strip.width = view.feed.width
            strip.height = 10
            view.following = false
            view.feed.contentY = laidOut(p).mapToItem(view.feed.contentItem, 0, 0).y + p.height / 2 - view.feed.height
            pause(300)
        },
        function() {
            var p = pictureOf(xyText), top = p.mapToItem(view, 0, 0).y, bottom = top + p.height
            check(top < strip.y && bottom > strip.y + strip.height, "the picture across the feed's bottom edge: "
                  + Math.round(top) + " to " + Math.round(bottom) + " over " + Math.round(strip.y))
            away = new Uint8Array(probe.pixelsOf(strip))
            picture("clipped")
            view.feed.contentY = 0
            pause(300)
        },
        function() {
            var p = pictureOf(xyText), there = !!p ? p.mapToItem(view, 0, 0).y : -1
            check(!p || there + p.height < strip.y - 20 || there > strip.y + 40, "then far from it")
            var now = new Uint8Array(probe.pixelsOf(strip)), differ = 0
            for (var i = 0; i < now.length; i++) if (now[i] !== away[i]) differ++
            same(differ, 0, "nothing of it drawn past the feed")
            strip.destroy()
            // ---- the terminal's colors: one phosphor first (the profile at
            // the start, CRT Plus's)
            view.following = true
            put(2600, -1, true, "In color")
            put(2600, 2601, false, codeText)
            put(2600, 2602, false, langText)
            put(2600, 2603, false, barLineText)
            put(2600, 2604, false, nodeText)
            put(2600, 2605, false, tinyText)
            until(function() { return drawn(langText) && drawn(barLineText) && drawn(nodeText) && drawn(tinyText) }, "the four drawn")
        },
        function() { bringIn(bubbleOf(langText)); pause(400) },
        function() {
            picture("pie-mono")
            same(tonesOf(codeText).palette.length, 0, "the profile at the start of one phosphor")
            monoPie = monoSlices("CRT Plus")
            bringIn(bubbleOf(barLineText))
            pause(400)
        },
        function() {
            picture("chart-mono")
            monoChart("CRT Plus")
            monoSources = sourcesNow()
            // ---- a profile of colors: the three in the feed drawn again
            nearParts = nearNow()
            revision = revisionNow()
            loadProfile("Cupertino Color")
            t.patience = 20000
            until(function() { var tones = tonesOf(codeText); return !!tones && tones.palette.length === 9 && allDrawnAgain(monoSources) },
                  "Cupertino Color: the three drawn again")
        },
        function() { t.patience = 10000; pause(2500) },
        function() {
            var made = revisionNow() - revision
            say("      Cupertino Color: " + made + " drawings for " + nearParts + " diagrams near the feed's sight")
            check(made <= nearParts + 1, "each drawn once for the profile: " + made + " drawings for " + nearParts)
            bringIn(bubbleOf(langText))
            pause(400)
        },
        function() {
            picture("pie-color")
            var palette = tonesOf(codeText).palette.map(rgb), pie = slicesOf(langText)
            say("      Cupertino Color: slices " + pie.slices.map(function(c) { return c.join(",") }).join(" | ") + " on " + pie.panel
                + "; in the legend " + pie.legend.join(", ") + " px")
            same(pie.slices.length, 5, "Cupertino Color: five slices")
            check(pie.slices.every(function(c) { return chromaOf(c) >= 30 }), "Cupertino Color: each slice of a hue")
            check(pie.slices.every(function(c, i) { return hueApart(c, palette[sliceHues[i]]) <= 20 }),
                  "Cupertino Color: in the terminal's blue, yellow, magenta, green, red, the largest first: "
                  + pie.slices.map(function(c, i) { return hueOf(c).toFixed(0) + "/" + hueOf(palette[sliceHues[i]]).toFixed(0) }).join(", "))
            check(pie.slices.every(function(c, i) { return hueApart(c, pie.slices[(i + 1) % 5]) >= 40 }),
                  "Cupertino Color: each slice's hue far from the next one's, the last's from the first's")
            check(pie.slices.every(function(c) { return contrastOf(c, pie.panel) >= 2.9 }), "Cupertino Color: each slice's label read on it at 3:1: "
                  + pie.slices.map(function(c) { return contrastOf(c, pie.panel).toFixed(2) }).join(", "))
            check(pie.legend.every(function(n) { return n >= 30 }), "Cupertino Color: each slice's color in the legend: " + pie.legend.join(", "))
            shownPie = pie
            colorSources = sourcesNow()
            // ---- Copy, alone over it: the picture as shown, to the clipboard
            var h = headOf(langText)
            check(!shownIn(h.def) && !shownIn(h.color), "a profile of colors: no Default nor Color")
            headFits(tinyText, "a profile of colors, the smallest flowchart")
            check(shownIn(h.copy) && h.copy.enabled, "its Copy")
            if (!h.copy) return
            same(h.copy.tip, "Copy", "its words")
            probe.clearClipboard()
            clickMiddle(h.copy)
            until(function() { return probe.clipboardPicture("public.png").width > 0 }, "a picture on the clipboard")
        },
        function() {
            var d = diagramOf(langText), copy = named(d, "repliesDiagramCopy")
            var info = drawingOf(langSource), png = probe.clipboardPicture("public.png"), tiff = probe.clipboardPicture("public.tiff")
            say("      Copy Image: " + png.types.join(", ") + "; " + png.width + "x" + png.height + " px, " + png.pointWidth + "x"
                + png.pointHeight + " pt, for a picture drawn " + info.pixelWidth + " px for " + info.width.toFixed(1) + "x"
                + info.height.toFixed(1))
            check(png.types.indexOf("public.png") >= 0 && png.types.indexOf("public.tiff") >= 0, "a PNG and a TIFF")
            same(png.width, info.pixelWidth, "as many pixels across as drawn")
            check(Math.abs(png.height - info.height * png.width / info.width) <= 1.5, "as high: " + png.height)
            check(png.width >= Math.floor(info.width * a.screen.devicePixelRatio), "at the screen's scale, " + a.screen.devicePixelRatio)
            check(Math.abs(png.pointWidth - info.width) <= 1 && Math.abs(png.pointHeight - info.height) <= 1, "its size in points as it is shown")
            check(tiff.width === png.width && tiff.height === png.height, "the TIFF the same: " + tiff.width + "x" + tiff.height)
            check(!png.alpha, "with no alpha")
            var corner = clippedAt(png, 0.005, 0.005), panel = rgb(d.color)
            check(apart(corner, panel) <= 3, "the panel round it: " + corner + " / " + panel)
            // Each slice's middle as shown, the same in the picture.
            var p = pictureOf(langText), at = shownPie.slices.map(function(c) { return middleOf(p, c) })
            check(at.every(function(m, i) { return !!m && apart(clippedAt(png, m.x, m.y), shownPie.slices[i]) <= 3 }),
                  "each slice's middle as shown: " + at.map(function(m, i) { return m ? clippedAt(png, m.x, m.y) + " / " + shownPie.slices[i] : "none" }).join(", "))
            var copied = named(d, "repliesDiagramCopied")
            check(copy.symbol === "checkmark" && copy.on && copied.visible, "Copy: Copied")
            var mid = [copied, copy].map(function(i) { return i.mapToItem(null, 0, i.height / 2).y })
            check(Math.abs(mid[0] - mid[1]) <= 1 && copied.mapToItem(null, copied.width, 0).x <= copy.mapToItem(null, 0, 0).x,
                  "its Copied left of it, level with it: " + mid.map(Math.round).join(" / "))
            same(view.selectedCard, bubbleOf(langText).selectKey, "its card selected")
            // ---- its menu: Copy Image, Copy Code, then the card's
            probe.clearClipboard()
            rightClickOn(pictureOf(langText), 0.5, 0.5, true)
            until(function() { return probe.menuShown().length > 0 }, "the menu over the diagram")
        },
        function() {
            var items = probe.menuShown()
            same(items.slice(0, 4).join("|"), "Copy Image|Copy Code|-|Copy", "the diagram's items first: " + items.join("|"))
            check(probe.chooseInMenu("Copy Image"), "Copy Image chosen")
            until(function() { return probe.clipboardPicture("public.png").width > 0 }, "the picture on the clipboard from the menu")
        },
        function() {
            var png = probe.clipboardPicture("public.png")
            same(png.width, drawingOf(langSource).pixelWidth, "the same picture from the menu")
            rightClickOn(pictureOf(langText), 0.5, 0.5, true)
            until(function() { return probe.menuShown().length > 0 }, "the menu again")
        },
        function() {
            check(probe.chooseInMenu("Copy Code"), "Copy Code chosen")
            until(function() { return probe.clipboardText() === langSource }, "its source on the clipboard")
        },
        function() {
            same(probe.clipboardPicture("public.png").width, 0, "no picture with it")
            check(named(diagramOf(langText), "repliesDiagramCopy").symbol === "checkmark", "Copy Code: Copy says Copied")
            // Over the card's text, not the diagram: the card's menu alone.
            var words = laidOut(named(bubbleOf(langText), "repliesBody")).mapToItem(null, 20, 10)
            probe.forgetMenu()
            probe.contextClickInView(a, words.x, words.y, false)
            until(function() { return probe.menuShown().length > 0 }, "the menu over the card's text")
        },
        function() {
            var items = probe.menuShown()
            same(items.indexOf("Copy Image"), -1, "no Copy Image off the diagram: " + items.join("|"))
            same(items[0], "Copy", "the card's own")
            // ---- one mermaid cannot read: its block as code, its Copy the
            // code's, no Default nor Color
            bringIn(bubbleOf(badText))
            pause(300)
        },
        function() {
            var bb = bubbleOf(badText), code = codesIn(bb)[0]
            same(all(bb, function(i) { return /^repliesDiagram/.test(i.objectName) && i.visible }, false).length, 0,
                 "the raw block: none of a diagram's")
            if (!code) return check(false, "its raw block")
            probe.clearClipboard()
            clickMiddle(named(bb, "repliesCodeCopy"))
            until(function() { return probe.clipboardText() === badSource }, "its Copy: the code")
        },
        function() {
            rightClickOn(codesIn(bubbleOf(badText))[0], 0.5, 0.6, false)
            until(function() { return probe.menuShown().length > 0 }, "the menu over the raw block")
        },
        function() {
            same(probe.menuShown().indexOf("Copy Image"), -1, "nor in its menu: " + probe.menuShown().join("|"))
            bringIn(bubbleOf(barLineText))
            pause(400)
        },
        function() {
            picture("chart-color")
            var palette = tonesOf(codeText).palette.map(rgb), x = barAndLine(barLineText), f = fillOf(nodeText)
            say("      Cupertino Color: bars " + x.bar + ", line " + x.line + "; a node's fill " + f.fill + " on " + f.panel)
            colorChart = x
            check(hueApart(x.bar, palette[4]) <= 20 && hueApart(x.line, palette[3]) <= 20,
                  "Cupertino Color: bars in its blue, the line in its yellow: " + hueOf(x.bar).toFixed(0) + ", " + hueOf(x.line).toFixed(0))
            check(contrastOf(x.line, x.panel) >= 2.9 && contrastOf(x.bar, x.panel) >= 2.9, "Cupertino Color: both read on the panel at 3:1")
            check(chromaOf(f.fill) >= 8 && hueApart(f.fill, palette[4]) <= 25, "Cupertino Color: a node filled with its blue: " + f.fill)
            check(contrastOf(f.text, f.fill) >= 4.5, "Cupertino Color: a node's text read on it: " + contrastOf(f.text, f.fill).toFixed(2))
            // ---- one phosphor again: as they were, not the pictures in color
            monoSources = sourcesNow()
            revision = revisionNow()
            loadProfile("CRT Plus")
            t.patience = 20000
            until(function() { var tones = tonesOf(codeText); return !!tones && tones.palette.length === 0 && allDrawnAgain(monoSources) },
                  "CRT Plus again: the three drawn again")
        },
        function() { t.patience = 10000; pause(2500) },
        function() {
            var made = revisionNow() - revision
            say("      CRT Plus again: " + made + " drawings for " + nearParts + " diagrams near the feed's sight")
            check(made <= nearParts + 1, "each drawn once for the profile: " + made + " drawings for " + nearParts)
            bringIn(bubbleOf(langText))
            pause(400)
        },
        function() {
            var pie = monoSlices("CRT Plus again")
            check(pie.slices.length === monoPie.slices.length && pie.slices.every(function(c, i) { return apart(c, monoPie.slices[i]) <= 2 }),
                  "CRT Plus again: the slices as before the colors")
            bringIn(bubbleOf(barLineText))
            pause(400)
        },
        function() {
            monoChart("CRT Plus again")
            monoChartPicture = String(pictureOf(barLineText).source)
            bringIn(bubbleOf(langText))
            pause(400)
        },
        function() {
            // ---- one phosphor: Default and Color, then Copy
            var h = headOf(langText)
            toggleAs(langText, false, "one phosphor")
            toggleAs(tinyText, false, "one phosphor, the smallest flowchart")
            headFits(tinyText, "one phosphor, the smallest flowchart")
            if (!h.def || !h.color || !h.copy) return
            same(h.def.tip + "|" + h.color.tip + "|" + h.copy.tip, "Default|Color|Copy", "their words")
            var x = [h.def, h.color, h.copy].map(function(i) { return i.mapToItem(null, 0, 0) })
            check(x[0].x + h.def.width <= x[1].x + 1 && x[1].x + h.color.width < x[2].x && x[0].y === x[1].y && x[1].y === x[2].y,
                  "left to right: Default, Color, Copy: " + x.map(function(p) { return Math.round(p.x) + "," + Math.round(p.y) }).join(" "))
            picture("toggle-default")
            monoChosen = slicesOf(langText)
            monoPicture = String(pictureOf(langText).source)
            check(sameSlices(monoChosen, monoPie), "Default: the pane's tones")
            probe.clearClipboard()
            clickMiddle(h.copy)
            until(function() { return probe.clipboardPicture("public.png").width > 0 }, "Default: Copy")
        },
        function() {
            copiedAs(monoChosen, "Default: Copy")
            check(headOf(langText).copy.symbol === "checkmark", "Default: Copy says Copied")
            revision = revisionNow()
            clickMiddle(headOf(langText).color)
            t.patience = 20000
            until(function() { var p = pictureOf(langText); return !!p && String(p.source) === colorSources[langText] && p.status === Image.Ready },
                  "Color: the picture a pane of Cupertino Color shows")
        },
        function() {
            t.patience = 10000
            pause(300)
        },
        function() {
            picture("toggle-color")
            toggleAs(langText, true, "Color")
            var pie = slicesOf(langText)
            say("      Color: slices " + pie.slices.map(function(c) { return c.join(",") }).join(" | ") + " on " + pie.panel)
            check(sameSlices(pie, shownPie), "Color: Cupertino Color's slices")
            check(apart(pie.panel, shownPie.panel) <= 2 && apart(pie.text, shownPie.text) <= 2,
                  "Color: on its panel, in its text: " + pie.panel + " / " + shownPie.panel + ", " + pie.text + " / " + shownPie.text)
            same(String(pictureOf(barLineText).source), monoChartPicture, "Color: the other diagrams as they were")
            check(revisionNow() - revision <= 1, "drawn once at most, Cupertino Color's kept: " + (revisionNow() - revision))
            probe.clearClipboard()
            clickMiddle(headOf(langText).copy)
            until(function() { return probe.clipboardPicture("public.png").width > 0 }, "Color: Copy")
        },
        function() {
            copiedAs(shownPie, "Color: Copy")
            clickMiddle(headOf(langText).def)
            until(function() { var p = pictureOf(langText); return !!p && String(p.source) === monoPicture && p.status === Image.Ready },
                  "Default again: the pane's tones")
        },
        function() {
            toggleAs(langText, false, "Default again")
            var pie = slicesOf(langText)
            check(sameSlices(pie, monoChosen) && apart(pie.panel, monoChosen.panel) <= 2, "Default again: as it was")
            probe.clearClipboard()
            clickMiddle(headOf(langText).copy)
            until(function() { return probe.clipboardPicture("public.png").width > 0 }, "Default again: Copy")
        },
        function() {
            copiedAs(monoChosen, "Default again: Copy")
            // ---- kept as profiles change
            clickMiddle(headOf(langText).color)
            until(function() { var p = pictureOf(langText); return !!p && String(p.source) === colorSources[langText] && p.status === Image.Ready },
                  "Color again")
        },
        function() {
            loadProfile("Cupertino Color")
            t.patience = 20000
            until(function() { var h = headOf(langText)
                               return !!h.copy && !shownIn(h.def) && !shownIn(h.color) && String(pictureOf(barLineText).source) === colorSources[barLineText] }, "Cupertino Color: Copy alone")
        },
        function() {
            same(String(pictureOf(langText).source), colorSources[langText], "Cupertino Color: its own")
            loadProfile("CRT Plus")
            until(function() { var h = headOf(langText); return shownIn(h.color) && String(pictureOf(barLineText).source) === monoChartPicture },
                  "CRT Plus again: Default and Color")
        },
        function() { pause(1500) },
        function() {
            t.patience = 10000
            toggleAs(langText, true, "CRT Plus again: Color kept")
            same(String(pictureOf(langText).source), colorSources[langText], "CRT Plus again: in Cupertino Color's")
            // ---- kept as the view is made again
            ai.terminal.repliesOnly = false
            until(function() { return !ai.terminal.repliesView }, "the view gone")
        },
        function() {
            ai.terminal.repliesOnly = true
            until(function() { view = ai.terminal.repliesView; return !!view && view.opacity === 1 && view._loaded }, "the view again")
        },
        function() {
            put(2600, 2602, false, langText)
            put(2600, 2603, false, barLineText)
            until(function() { return drawn(langText) && drawn(barLineText) }, "the two drawn again")
        },
        function() {
            toggleAs(langText, true, "made again: Color kept")
            toggleAs(barLineText, false, "made again: the other Default")
            same(String(pictureOf(langText).source), colorSources[langText], "made again: in Cupertino Color's")
            // ---- a pinch over three large diagrams
            put(2700, -1, true, "Large ones")
            for (var n = 0; n < bigOnes.length; n++) put(2700, 2701 + n, false, bigOnes[n][0])
            until(function() { return !!bubbleOf(bigOnes[0][0]) }, "the large ones' cards")
        },
        function() {
            bringIn(bubbleOf(bigOnes[0][0]))
            until(bigDrawnNow, "the large ones drawn")
        },
        function() {
            // Each diagram near the feed's sight is asked for at each size,
            // one still on its way too.
            nearParts = all(view, function(i) {
                return i._ask !== undefined && i.block !== undefined && i.near
                       && ["drawn", "waiting"].indexOf(drawingOf(i.source).status) >= 0
            }, false).length
            revision = revisionNow()
            size0 = view.textSize
            var steps = []
            for (var i = 0; i < 40; i++) steps.push(0.02)
            since = Date.now()
            probe.pinchInView(a, a.width / 2, a.height / 2, steps)
            // The harness hands the pinch's events over at once: the view
            // takes each size as it comes, before any drawing.
            pinched = Date.now()
            until(function() { return view.textSize > size0 && bigDrawnNow() }, "the large ones drawn at the size the pinch ends at")
        },
        function() {
            var took = Date.now() - pinched, made = revisionNow() - revision
            say("      a pinch, the text " + size0 + " to " + view.textSize + " px, taken by the view in " + (pinched - since)
                + " ms: the large ones drawn at it " + took + " ms after; " + made + " drawings for " + nearParts
                + " diagrams near the feed's sight")
            check(view.textSize >= size0 * 2, "the text twice as large: " + size0 + " to " + view.textSize)
            check(took < 1000, "the large ones drawn at the size the pinch ends at within a second of its end: " + took + " ms")
            check(made <= 2 * nearParts, "the sizes between not drawn: " + made + " drawings for " + nearParts + " diagrams")
            picture("pinch")
            pause(300)
        },
        function() { view.actualSize(); pause(300) },
        function() {
            bringIn(bubbleOf(bigOnes[0][0]))
            until(function() { return view.textSize === size0 && bigDrawnNow() }, "at its own size again, drawn at it")
        },
        function() {
            // ---- a window closed with drawings still to come
            app.createWindow("")
            b = app.windows[1]
            until(function() { return ready(b, 0) }, "another window")
        },
        function() {
            type(leaves(b, 0)[0], "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + otherId + " 60000 0\n")
            until(function() { var x = leaves(b, 0)[0].terminal; return x.aiRunning && x.aiSession && x.aiSession.sessionId === otherId }, "its AI tool")
        },
        function() {
            leaves(b, 0)[0].terminal.repliesOnly = true
            until(function() { var v = leaves(b, 0)[0].terminal.repliesView; return !!v && v.opacity === 1 && v._loaded }, "its Chat View")
        },
        function() {
            var mine = view
            view = leaves(b, 0)[0].terminal.repliesView
            put(1000, -1, true, "Draw more")
            for (var n = 1; n <= 3; n++) put(1000, 1000 + n, false, more(n))
            var waiting = [1, 2, 3].filter(function(n) { return drawingOf(moreSource(n)).status === "waiting" }).length
            view = mine
            same(waiting, 3, "three drawings on their way")
            app.closeWindow(b)
            pause(3000)
        },
        function() {
            same(app.windows.length, 1, "that window closed")
            view.following = true
            put(3000, -1, true, "One more")
            put(3000, 3001, false, more(4))
            until(function() { return drawn(more(4)) }, "a diagram drawn after it")
        },
        function() {
            drawnAt = Date.now()
            webPid = process()
            check(webPid > 0 && probe.alive(webPid), "its page's process: " + webPid)
            // ---- let go 60 s after the last drawing
            t.patience = 90000
            until(function() { return process() === 0 && !probe.alive(webPid) }, "the page let go, its process ended")
        },
        function() {
            t.patience = 10000
            var after = (Date.now() - drawnAt) / 1000
            say("      let go, its process ended, " + after.toFixed(1) + " s after the last drawing")
            check(after >= 59 && after < 75, "60 s after the last drawing: " + after.toFixed(1) + " s")
            // ---- its WebContent process ending, as in a crash, while one is drawn
            put(4000, -1, true, "Crash")
            put(4000, 4001, false, more(5))
            until(function() { return process() > 0 }, "a page made again")
        },
        function() {
            webPid = process()
            check(typeof probe.endDiagramProcess === "function" && probe.endDiagramProcess(), "its process ended, a drawing on its way")
            patience = 20000
            until(function() { var status = drawingOf(moreSource(5)).status; return status === "failed" || status === "drawn" }, "that drawing done")
        },
        function() {
            patience = 10000
            same(drawingOf(moreSource(5)).status, "drawn", "that drawing drawn, not failed")
            until(function() { return drawn(more(5)) }, "its picture in its card")
        },
        function() {
            check(process() > 0 && process() !== webPid, "in a new process: " + process() + " / " + webPid)
            put(5000, -1, true, "After")
            put(5000, 5001, false, more(6))
            until(function() { return drawn(more(6)) }, "the next drawn")
        }
    ].concat(killRounds(), [
        function() {
            // ---- its WebContent process ended as one is drawn, three
            // times: that one fails, its card keeping the raw block
            check(typeof probe.endDiagramProcessWhenDrawing === "function", "the harness ends its process as one is drawn")
            put(6500, -1, true, "Thrice")
            put(6500, 6501, false, thriceText)
            patience = 20000
            endAsThriceDrawn("first")
        },
        function() {
            same(drawingOf(thriceSource).status, "waiting", "after the first: waiting to be drawn again")
            endAsThriceDrawn("second")
        },
        function() {
            same(drawingOf(thriceSource).status, "waiting", "after the second: waiting to be drawn again")
            endAsThriceDrawn("third")
        },
        function() {
            patience = 10000
            until(function() { return drawingOf(thriceSource).status === "failed" }, "after the third: failed")
        },
        function() {
            until(function() { return codesIn(bubbleOf(thriceText)).length === 1 && !diagramOf(thriceText) }, "it, the raw block, no picture")
        },
        function() {
            // ---- one mermaid cannot read: failed as it is first drawn, not
            // tried again, which would be 8 s on (2 s, doubled by each of
            // the two tries again before, none drawn since)
            askedAt = Date.now()
            same(drawingOf(unreadableSource).status, "waiting", "one mermaid cannot read: asked for")
            patience = 5000
            until(function() { return drawingOf(unreadableSource).status === "failed" }, "one mermaid cannot read: failed within 5 s")
        },
        function() {
            patience = 10000
            say("      failed " + (Date.now() - askedAt) + " ms after it was asked for")
            put(6600, -1, true, "Next")
            put(6600, 6601, false, more(20))
            until(function() { return drawn(more(20)) }, "the next drawn after them")
        },
        function() {
            // ---- the app quitting with drawings on their way: it ends as
            // the harness checks, with no crash
            put(6000, -1, true, "Last")
            put(6000, 6001, false, more(7))
            put(6000, 6002, false, more(8))
            same(drawingOf(moreSource(8)).status, "waiting", "a drawing on its way as the app quits")
        }
    ])
}
