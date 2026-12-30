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
    property var view: null   // the Chat View a test is about (RepliesView)
    /// The item all of window `a` is drawn in, its bars too.
    function windowRoot() { var r = a.contentItem; while (r.parent) r = r.parent; return r }
    /// `item` placed where it is drawn. A Column places what has just come
    /// into it, or shows again, at the next frame and not at once: until then
    /// a new card reads as at the top of the feed, where a click misses it.
    /// The Columns around it, innermost first, place theirs now (the feed's
    /// following to its end with them).
    function laidOut(item) {
        for (var i = item; i && i !== view.feed; i = i.parent)
            if (i.forceLayout !== undefined) i.forceLayout()
        return item
    }
    /// Loads the built-in profile `name`, without its effects, into the tab in
    /// front.
    function loadProfile(name) {
        var list = app.appSettings.profilesList
        for (var i = 0; i < list.count; i++)
            if (list.get(i).text === name) { tabsOf(a).loadProfileForCurrentTab(noEffects(list.get(i).obj_string)); return true }
        return check(false, "a built-in profile " + name)
    }
    /// The color `c` as [red, green, blue], 0 to 255, and how far two are apart.
    function rgb(c) { return [Math.round(c.r * 255), Math.round(c.g * 255), Math.round(c.b * 255)] }
    function apart(x, y) { return Math.max(Math.abs(x[0] - y[0]), Math.abs(x[1] - y[1]), Math.abs(x[2] - y[2])) }
    /// `win`'s Dashboard (Dashboard.qml); null until it is made.
    function dash(win) { return all(win.contentItem, function(i) { return i.setOpen !== undefined && i.showView !== undefined }, true)[0] || null }
    /// `win`'s Dashboard button, in its window bar.
    function button(win) { return all(win.contentItem.parent, function(i) { return i.symbol === "crtplus.dashboard" && i.lit !== undefined }, true)[0] }
    /// The item under `v` named `name`; null for none, or no `v`.
    function named(v, name) { return !v ? null : all(v, function(i) { return i.objectName === name }, true)[0] || null }
    /// The frame of `leaf`'s pane that a drag of its corners changes
    /// (FrameCorners.frame), null for none.
    function edges(leaf) { var c = named(leaf, "paneFrameCorners"); return c ? c.frame : null }
    /// For inPage(): `c`, the page's canvas, and the room past what is drawn
    /// on each side of it (dashboard.js PAD).
    readonly property string onCanvas: "const c = document.getElementById('canvas'), padX = Math.round(c.clientWidth * .6), padY = Math.round(c.clientHeight * .6);"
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
    /// A profile as it is saved (composeProfileString), with no frame and no
    /// effects: a Chat View's colors are drawn in it as they are, and the view
    /// has all of its pane.
    function noEffects(profile) {
        var o = JSON.parse(profile)
        for (var k of ["frameSize", "ambientLight", "screenCurvature", "bloom", "burnIn", "rgbShift", "flickering", "horizontalSync",
                       "staticNoise", "jitter", "glowingLine"]) o[k] = 0
        if (o.rasterization !== 4) o.rasterization = 0
        return JSON.stringify(o)
    }
    /// What `js` returns, run in the page.
    function inPage(js) { return probe.inDashboard(a, js) }
    /// The card of the pane with this id in the Dashboard, as the page's JS
    /// finds it.
    function card(id) { return "[...document.querySelectorAll('#groups .n')].filter(e => e.dataset.id === '" + id + "')[0]" }
    /// The card of `leaf`'s pane, a terminal's or a file's.
    function cardOfPane(leaf) { return card(leaf.terminal ? leaf.terminal.dashboardId : leaf.fileView.fileId) }
    /// What is drawn where it should not be: cards over one another, past the
    /// sides of what the page scrolls over or out of their tab's group; paths
    /// that do not run from the middle of a card's side to another's, that
    /// go over a third card, or that run along one from another card.
    function wrong() {
        return inPage("const r = e => e.getBoundingClientRect(), out = [], cards = [...document.querySelectorAll('#groups .n')], side = r(document.getElementById('room'));"
            + "cards.forEach((x, i) => { const p = r(x); if (p.left < side.left - 1 || p.right > side.right + 1) out.push(x.dataset.id + ' past the side');"
            + "const g = x.closest('.group:not(.focus)'); if (g) { const q = r(g); if (p.left < q.left || p.right > q.right || p.top < q.top || p.bottom > q.bottom) out.push(x.dataset.id + ' out of its group'); }"
            + "cards.slice(i + 1).forEach(y => { const q = r(y); if (p.left < q.right - 1 && q.left < p.right - 1 && p.top < q.bottom - 1 && q.top < p.bottom - 1) out.push(x.dataset.id + ' over ' + y.dataset.id); }); });"
            + "const c = r(document.getElementById('content')), z = c.width / document.getElementById('content').offsetWidth;"
            + "const onPage = pt => ({ x: pt.x * z + c.left, y: pt.y * z + c.top }), near = (u, v) => Math.abs(u - v) < 2;"
            + "const at = (pt, id) => cards.some(b => { if (b.dataset.id !== id) return false; const q = r(b), mx = q.left + q.width / 2, my = q.top + q.height / 2;"
            + "return near(pt.x, mx) && (near(pt.y, q.top) || near(pt.y, q.bottom)) || near(pt.y, my) && (near(pt.x, q.left) || near(pt.x, q.right)); });"
            + "for (const p of document.querySelectorAll('#wires path')) { const use = p.dataset.use, from = use || p.dataset.up || p.dataset.from, to = use ? 'its use' : p.dataset.id || p.dataset.to, n = p.getTotalLength(), over = new Set();"
            + "if (!at(onPage(p.getPointAtLength(0)), from) || !use && !at(onPage(p.getPointAtLength(n)), to)) out.push('path ' + from + ' to ' + to);"
            + "for (let i = 1; i < 150; i++) { const pt = onPage(p.getPointAtLength(n * i / 150)); for (const b of cards) { const q = r(b);"
            + "if (b.dataset.id !== from && b.dataset.id !== to && pt.x > q.left && pt.x < q.right && pt.y > q.top && pt.y < q.bottom) over.add(b.dataset.id); } }"
            + "const groups = [...document.querySelectorAll('#groups .group[data-tab]')].filter(g => ![from, to].some(id => cards.some(b => b.dataset.id === id && g.contains(b)))), names = [...document.querySelectorAll('#groups .group[data-tab]>h3>*')];"
            + "for (let i = 1; i < 300; i++) { const pt = onPage(p.getPointAtLength(n * i / 300)); for (const b of [...groups, ...names]) { const q = r(b); if (pt.x > q.left && pt.x < q.right && pt.y > q.top && pt.y < q.bottom) over.add((names.includes(b) ? 'the name ' : 'the tab ') + b.textContent.slice(0, 30)); } }"
            + "for (const id of over) out.push('path ' + from + ' to ' + to + ' over ' + id); }"
            + "const lines = [...document.querySelectorAll('#wires path:not(.use, .link)')].map(p => { const n = p.getTotalLength(), at = []; for (let d = 0; d <= n; d += 4) at.push(p.getPointAtLength(d)); return { p, at }; });"
            + "lines.forEach((x, i) => lines.slice(i + 1).forEach(y => { if (x.p.dataset.up === y.p.dataset.up) return;"
            + "const n = x.at.filter(u => y.at.some(v => Math.hypot(u.x - v.x, u.y - v.y) < 3)).length; if (n > 6) out.push('path to ' + x.p.dataset.id + ' along the one to ' + y.p.dataset.id); }));"
            + "return out.join('; ')")
    }
    /// The middle of what `selector`, the page's JS, finds: [x, y].
    function middleOf(selector) { return JSON.parse(inPage("const r = " + selector + ".getBoundingClientRect(); return JSON.stringify([r.x + r.width / 2, r.y + r.height / 2])")) }
    /// The person's click in the middle of what `selector` finds.
    function click(selector) { var at = middleOf(selector); probe.clickDashboard(a, at[0], at[1]) }
    /// Each dot the page runs along a path from now on, kept for flows(): the
    /// path it says it is on -- paths leaving one card share their first
    /// stretch -- and the end it left, as it moved along that path.
    function watchFlows() {
        inPage("window.flows = []; const on = new Map();"
               + " const of = p => p.classList.contains('use') ? '' : p.classList.contains('link') ? 'link:' + [p.dataset.from, p.dataset.to].sort().join('>') : p.dataset.id;"
               + " const near = (p, pt) => { const n = p.getTotalLength(); let best = null, q = p.getPointAtLength(0);"
               + "  for (let i = 1; i <= 100; i++) { const r = p.getPointAtLength(n * i / 100), dx = r.x - q.x, dy = r.y - q.y;"
               + "   const u = Math.max(0, Math.min(1, ((pt.x - q.x) * dx + (pt.y - q.y) * dy) / (dx * dx + dy * dy || 1)));"
               + "   const d = Math.hypot(q.x + u * dx - pt.x, q.y + u * dy - pt.y); if (!best || d < best.d) best = { d, f: (i - 1 + u) / 100 }; q = r }"
               + "  return best };"
               + " (function look() {"
               + "  for (const c of document.querySelectorAll('#wires circle')) {"
               + "   if (!c.hasAttribute('cx')) continue;"
               + "   const pt = { x: +c.getAttribute('cx'), y: +c.getAttribute('cy') }; let best = null;"
               + "   for (const p of document.querySelectorAll('#wires path')) { if (of(p) !== c.dataset.of) continue; const b = near(p, pt); if (b && (!best || b.d < best.d)) best = Object.assign(b, { p }) }"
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
    /// The stand-in of session `id` leaves a shell running, "Serve the page",
    /// as Claude Code does: in its transcript, and in the footer it draws as
    /// its next turn ends.
    function leaveShell(id) {
        var when = new Date().toISOString()
        probe.run("printf '  ⏵⏵ auto mode on · 1 shell · ↓ to manage\\n' > ~/.claude/standin-" + id + ".footer")
        probe.run("cat >> ~/.claude/projects/-standin/" + id + ".jsonl <<'XXX'\n" + [
            { type: "assistant", timestamp: when, message: { role: "assistant", stop_reason: "tool_use", content: [
                { type: "tool_use", id: "left1", name: "Bash", input: { command: "serve .", description: "Serve the page", run_in_background: true } }] } },
            { type: "user", timestamp: when, message: { role: "user", content: [{ type: "tool_result", tool_use_id: "left1", content: "Command running in background with ID: b1" }] },
              toolUseResult: { stdout: "", stderr: "", backgroundTaskId: "b1" } }].map(JSON.stringify).join("\n") + "\nXXX\n")
    }
}
