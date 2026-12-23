// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Driver.qml, with what the Dashboard's tests find in a window and do in the
// page of its Dashboard.
import QtQuick
import "../move-tab"
Driver {
    property var a   // the window whose Dashboard's page inPage and click reach
    /// `win`'s Dashboard (Dashboard.qml); null until it is made.
    function dash(win) { return all(win.contentItem, function(i) { return i.setOpen !== undefined && i.showView !== undefined }, true)[0] || null }
    /// `win`'s Dashboard button, in its window bar.
    function button(win) { return all(win.contentItem.parent, function(i) { return i.symbol === "crtplus.dashboard" && i.lit !== undefined }, true)[0] }
    /// `text` drawn on `leaf`'s screen as the program in it would draw it:
    /// written to its terminal, the program reading none of it (with no
    /// daemon, the pane's shell is the harness's own). printf's format: \r,
    /// \n and \033 work in it.
    function drawOn(leaf, text) {
        var tty = probe.run("ps -o tty= -p " + pid(leaf)).trim()
        if (!/^ttys\d+$/.test(tty)) return check(false, "the pane's terminal: \"" + tty + "\"")
        probe.run("printf '" + text.replace(/'/g, "'\\''") + "' > /dev/" + tty)
        return true
    }
    /// A question as Claude Code asks leave to run a command, drawn on
    /// `leaf`'s screen under what is there, the cursor on the row under its
    /// key hints, where a tool at work goes on drawing; questionGone() clears
    /// its rows, the cursor back on the first.
    function drawQuestion(leaf) { return drawOn(leaf, "\\r\\033[2K\\r\\n Do you want to proceed?\\r\\n \u276f 1. Yes\\r\\n   2. No\\r\\n Esc to cancel\\r\\n") }
    function questionGone(leaf) { return drawOn(leaf, "\\r\\033[2K\\033[4A\\033[J") }
    /// What `js` returns, run in the page.
    function inPage(js) { return probe.inDashboard(a, js) }
    /// The card of the pane with this id in the Dashboard, as the page's JS
    /// finds it.
    function card(id) { return "[...document.querySelectorAll('#groups .n')].filter(e => e.dataset.id === '" + id + "')[0]" }
    /// The card of `leaf`'s pane, a terminal's or a file's.
    function cardOfPane(leaf) { return card(leaf.terminal ? leaf.terminal.dashboardId : leaf.fileView.fileId) }
    /// The middle of what `selector`, the page's JS, finds: [x, y].
    function middleOf(selector) { return JSON.parse(inPage("const r = " + selector + ".getBoundingClientRect(); return JSON.stringify([r.x + r.width / 2, r.y + r.height / 2])")) }
    /// The person's click in the middle of what `selector` finds.
    function click(selector) { var at = middleOf(selector); probe.clickDashboard(a, at[0], at[1]) }
    /// Each dot the page runs along a path from now on, kept for flows(): the
    /// path it lay on in most frames -- paths leaving one card share their
    /// first stretch -- and the end it left, as it moved along that path.
    function watchFlows() {
        inPage("window.flows = []; const on = new Map();"
               + " const near = (p, pt) => { const n = p.getTotalLength(); let best = null, q = p.getPointAtLength(0);"
               + "  for (let i = 1; i <= 100; i++) { const r = p.getPointAtLength(n * i / 100), dx = r.x - q.x, dy = r.y - q.y;"
               + "   const u = Math.max(0, Math.min(1, ((pt.x - q.x) * dx + (pt.y - q.y) * dy) / (dx * dx + dy * dy || 1)));"
               + "   const d = Math.hypot(q.x + u * dx - pt.x, q.y + u * dy - pt.y); if (!best || d < best.d) best = { d, f: (i - 1 + u) / 100 }; q = r }"
               + "  return best };"
               + " (function look() {"
               + "  for (const c of document.querySelectorAll('#wires circle')) {"
               + "   if (!c.hasAttribute('cx')) continue;"
               + "   const pt = { x: +c.getAttribute('cx'), y: +c.getAttribute('cy') }; let best = null;"
               + "   for (const p of document.querySelectorAll('#wires path')) { const b = near(p, pt); if (b && (!best || b.d < best.d)) best = Object.assign(b, { p }) }"
               + "   if (!best) continue;"
               + "   const key = best.p.classList.contains('link') ? 'link ' + best.p.dataset.from + '>' + best.p.dataset.to : best.p.dataset.up + '>' + best.p.dataset.id;"
               + "   const k = on.get(c) || { small: c.getAttribute('r') !== '3.4', votes: {}, at: {} }; on.set(c, k);"
               + "   k.votes[key] = (k.votes[key] || 0) + 1; (k.at[key] = k.at[key] || []).push(best.f) }"
               + "  for (const [c, k] of on) if (!c.isConnected) {"
               + "   on.delete(c); const key = Object.keys(k.votes).sort((x, y) => k.votes[y] - k.votes[x])[0], at = k.at[key];"
               + "   flows.push((k.small ? 'small ' : '') + key + (at[at.length - 1] >= at[0] ? ' from its start' : ' from its end')) }"
               + "  requestAnimationFrame(look) })(); return 1")
    }
    /// The dots that have run their course since watchFlows() or the last
    /// call, sorted, and forgotten: "<up>><id> from its start" for one from the
    /// card a path hangs from, "... from its end" for one the other way,
    /// "link <from>><to> ..." for one on the path of two panes that hang from
    /// neither, "small ..." for a pane's output or typing; each id as `names`
    /// ({ id: name }) gives it.
    function flows(names) {
        var seen = inPage("const r = window.flows.join(); window.flows = []; return r")
        return seen.split(",").filter(function(x) { return x }).map(function(x) {
            return x.replace(/[^ >]+/g, function(word) { return names[word] || word })
        }).sort().join()
    }
    /// Waits until the dots that run their course are `want`, as flows() gives
    /// them; with this Mac's Reduce Motion (`reduced`), a while with none.
    function ran(want, what, names, reduced) {
        var got = [], since = Date.now()
        until(function() {
            got = got.concat(flows(names).split(",").filter(function(x) { return x }))
            return reduced ? got.length === 0 && Date.now() - since >= 1500 : got.sort().join() === want
        }, what + (reduced ? ", Reduce Motion: no dot" : ": " + want))
    }
}
