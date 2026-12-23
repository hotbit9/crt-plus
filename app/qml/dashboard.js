// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

// The Dashboard's script, which DashboardView runs in a script world of its own
// over dashboard.html. The app gives it everything through dashboard(message),
// as Dashboard.qml describes: the model, whether the page is in sight, what goes
// in and out of panes, a pane's details. Every text in them is put in the page
// as text alone. It asks the app for things only on the person's own clicks
// and keys (ask).
//
// Out of sight it moves nothing and keeps no timer: dots move along the paths
// only while there are some, and the open details are drawn again each second
// only while they are open.

"use strict";
(() => {
const $ = id => document.getElementById(id);
const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; };
const SVG = "http://www.w3.org/2000/svg";
const motion = matchMedia("(prefers-reduced-motion: reduce)");
let reduce = motion.matches;
motion.addEventListener("change", () => { reduce = motion.matches; if (reduce) clearDots(); });

// What the app asks for: only ever on the person's own event.
function ask(ev, message) {
  if (!ev || !ev.isTrusted) return;
  webkit.messageHandlers.crtDashboard.postMessage(JSON.stringify(message));
}

// ---- the work: every tab of every window, every pane in it ----
const KINDS = { ai: 1, shell: 1, web: 1, editor: 1, sim: 1 };
const YOU = { id: "you", kind: "you", name: "You" };
let TABS = [], N = [YOU], byId = { you: YOU }, tabById = {};
let structure = "";
let details = {}, gits = {};
const kids = id => N.filter(n => n.up === id);
const stateOf = n => n.state || "quiet";
const tabName = id => (tabById[id] || { name: "" }).name;
const windows = () => new Set(TABS.map(t => t.win)).size;

function setModel(m) {
  const tabs = Array.isArray(m.tabs) ? m.tabs : [];
  TABS = tabs.filter(t => t && t.id).map(t => ({ id: String(t.id), name: String(t.name || ""), win: t.win | 0 }));
  tabById = Object.fromEntries(TABS.map(t => [t.id, t]));
  const nodes = (Array.isArray(m.nodes) ? m.nodes : []).filter(n => n && n.id && n.id !== "you" && tabById[n.tab] && KINDS[n.kind]);
  N = [YOU].concat(nodes.map(n => Object.assign({}, n, { id: String(n.id), up: n.up ? String(n.up) : "you" })));
  byId = Object.fromEntries(N.map(n => [n.id, n]));
  // Who opened whom never comes round to itself; were it to, that pane is
  // drawn as the person's.
  for (const n of N) {
    const seen = new Set([n.id]);
    for (let u = byId[n.up]; u && u !== YOU; u = byId[u.up]) {
      if (seen.has(u.id)) { n.up = "you"; break; }
      seen.add(u.id);
    }
  }
  for (const id of Object.keys(log)) if (!byId[id]) { delete log[id]; delete flowHist[id]; }
  for (const id of Object.keys(details)) if (!byId[id]) delete details[id];
  for (const id of Object.keys(gits)) if (!byId[id]) delete gits[id];
  for (const v of Object.keys(zooms)) if (v !== "all" && !tabById[v]) delete zooms[v];
  for (const v of Object.keys(scrolls)) if (v !== "all" && !tabById[v]) delete scrolls[v];
  if (view !== "all" && !tabById[view]) { view = "all"; picked = null; closeDrawer(); }
  if (picked && !byId[picked]) closeDrawer();
  const was = structure;
  structure = JSON.stringify([TABS.map(t => [t.id, t.win]), N.map(n => [n.id, n.tab, n.kind, n.up])]);
  if (!opened) return;
  if (structure !== was) morph();
  else patch();
  const p = $("qp"); if (p) gatePrompt(p);
}

// ---- in and out, as noted while the Dashboard is open ----
const log = {}, flowHist = {};
const IN_TEXT = { typed: "A line typed" };
const OUT_TEXT = { output: "Output", done: "Done", "not done": "Not done" };
// An AI tool's action in a page, file or device, by its name in the app.
const ACTION_TEXT = {
  navigate: "Go to a page", read: "Read it", click: "Click", type: "Type", press: "Keys", wait: "Wait",
  eval: "Run a script", console: "Read the console", screenshot: "Take a picture", scroll: "Scroll",
  viewport: "Size the page", select: "Choose", close: "Close", dialog: "Answer a dialog", upload: "Upload",
  link: "Open a link", save: "Save", tap: "Tap", swipe: "Swipe", longPress: "Long press",
  appearance: "Light or dark", device: "Rotate or fold", show: "Show", audioInput: "Microphone",
  settings: "Settings", performance: "Performance", app: "An app", load: "Load", edit: "Edit",
  reload: "Load again", set: "Set its text"
};
function note(id, dir, text) {
  const list = log[id] = log[id] || [];
  const top = list[0];
  // A session that keeps drawing: one line, counted, not one a second.
  if (top && top.dir === dir && top.text === text && Date.now() - top.t < 10000) { top.t = Date.now(); top.count++; }
  else { list.unshift({ t: Date.now(), dir, text, count: 1 }); list.length = Math.min(list.length, 30); }
  const hist = flowHist[id] = flowHist[id] || [];
  hist.push({ t: Date.now(), dir });
  while (hist.length && Date.now() - hist[0].t > 60000) hist.shift();
}
function onEvent(e) {
  if (!e || !byId[e.id] || (e.d !== "i" && e.d !== "o")) return;
  const text = e.d === "i" ? (IN_TEXT[e.text] || ACTION_TEXT[e.text] || String(e.text || "")) : (OUT_TEXT[e.text] || String(e.text || ""));
  note(e.id, e.d, text);
  // Along a terminal's path to the AI tool it is handed over to, a dot runs
  // only as something passes between the two (onLink): not as its screen
  // changes, or the person types there.
  const n = byId[e.id];
  if (!isSession(n) || n.up === YOU.id) spawn(e.id, e.d === "o");
  if (e.id === picked && $("drawer").classList.contains("open")) drawLog(e.id);
}

let view = "all", picked = null, shown = false, opened = false;

// ---- layout: a tree per tab, top-down ----
const SIZE = { ai: [200, 74], shell: [160, 52], web: [156, 64], editor: [132, 62], sim: [92, 128], you: [80, 36] };
const SMALL = { ai: [164, 54], shell: [130, 44], web: [140, 52], editor: [120, 52], sim: [84, 96], you: [80, 36] };
const STATE_TEXT = { working: "Working", waiting: "Needs you", quiet: "Quiet", done: "Done" };
function nodeEl(n, small, away) {
  const st = stateOf(n);
  const b = el("button", "n " + n.kind + " " + st + (away ? " away" : "") + (picked === n.id ? " picked" : ""));
  b.dataset.id = n.id;
  // What it was drawn from, to tell whether it must be drawn again (patch).
  b.sig = JSON.stringify(n);
  if (small) b.dataset.small = "1";
  if (away) b.dataset.away = "1";
  const [w, h] = (small ? SMALL : SIZE)[n.kind]; b.style.width = w + "px"; b.style.minHeight = h + "px";
  const stateText = STATE_TEXT[st];
  if (away) b.append(el("span", "tabname", "in " + tabName(n.tab)));
  if (n.kind === "ai" || n.kind === "shell") {
    b.append(el("span", "t", n.name), el("span", "glyph", n.kind === "shell" ? ">_ " + (n.tool || "") : n.tool || ""));
    if (n.task) b.append(el("span", "m hide-small", n.task));
    b.append(el("span", "s", stateText));
  } else if (n.kind === "web") {
    const c = el("span", "chrome"); c.append(el("i"), el("i"), el("i"), el("span", "url", n.url || ""));
    const i = el("span", "in"); i.append(el("span", "t", n.name), el("span", "s", st === "working" ? "In use" : "Idle"));
    b.append(c, i);
  } else if (n.kind === "editor") {
    b.append(el("span", "t", n.name));
    if (n.lang) b.append(el("span", "lang", n.lang));
    b.append(el("span", "s", st === "working" ? "Being edited" : "Idle"));
  } else if (n.kind === "sim") {
    b.append(el("span", "t", n.name), el("span", "screen", n.app || ""));
  } else b.textContent = "You";
  b.setAttribute("aria-label", n.name + ", " + (n.tool || n.kind) + ", " + stateText);
  paint(b, n);
  if (n.kind !== "you") b.onclick = ev => {
    ev.stopPropagation();
    // A pane in another tab, at the edge of this one's: that tab, with it.
    if (away) pickTab(ev, n.tab, n.id);
    else openDrawer(n.id, ev);
  };
  return b;
}
// A card in its pane's profile's colors (Dashboard._colorsOf), as CSS
// variables of its own (dashboard.html .n.prof): only colors that are
// "#rrggbb", its status's "r,g,b", all of them or none, the card then drawn
// in the page's own.
const CARD_COLORS = { bg: "--pbg", fg: "--pfg", dim: "--pdim", edge: "--pedge", tint: "--ptint", away: "--paway" };
const HEX = /^#[0-9a-f]{6}$/i, RGB = /^\d{1,3},\d{1,3},\d{1,3}$/;
function paint(b, n) {
  const c = n.colors;
  if (n.kind === "you" || !c || typeof c !== "object" || !RGB.test(c.state) || !Object.keys(CARD_COLORS).every(k => HEX.test(c[k]))) return;
  for (const k in CARD_COLORS) b.style.setProperty(CARD_COLORS[k], c[k]);
  b.style.setProperty("--c", c.state);
  b.classList.add("prof");
}
function unpaint(b) { for (const k in CARD_COLORS) b.style.removeProperty(CARD_COLORS[k]); b.style.removeProperty("--c"); }
// Lays out `roots` and what hangs from them inside `tab`, into `box`, sized to fit them.
function layoutTree(box, roots, tab, small) {
  const S = small ? SMALL : SIZE, gx = small ? 14 : 22, gy = small ? 34 : 50;
  const place = [];
  const inTab = id => kids(id).filter(k => k.tab === tab);
  function width(n) { const ks = inTab(n.id); const own = S[n.kind][0]; if (!ks.length) return own; const s = ks.reduce((a, k) => a + width(k), 0) + gx * (ks.length - 1); return Math.max(own, s); }
  const rowH = [];
  function put(n, x, depth) {
    const w = width(n); const e = nodeEl(n, small); box.append(e); const h = e.offsetHeight;
    place.push({ e, x: x + (w - S[n.kind][0]) / 2, depth }); rowH[depth] = Math.max(rowH[depth] || 0, h);
    const ks = inTab(n.id); const sw = ks.reduce((a, k) => a + width(k), 0) + gx * (ks.length - 1);
    let cx = x + (w - sw) / 2; for (const k of ks) { put(k, cx, depth + 1); cx += width(k) + gx; }
  }
  let x = 0; for (const r of roots) { put(r, x, 0); x += width(r) + gx * 2; }
  const tops = [0]; for (let d = 1; d <= rowH.length; d++) tops[d] = tops[d - 1] + rowH[d - 1] + gy;
  for (const p of place) { p.e.style.left = p.x + "px"; p.e.style.top = tops[p.depth] + "px"; }
  box.style.width = Math.max(x - gx * 2, 0) + "px"; box.style.height = Math.max(tops[rowH.length] - gy, 0) + "px";
}
function rootsOf(tab) { return N.filter(n => n.tab === tab && (!byId[n.up] || byId[n.up].tab !== tab)); }

// ---- going from one view to another, animated ----
// What is in both views moves from where it was to where it goes and grows or
// shrinks on the way; what leaves fades out where it was, sliding away when
// one tab gives way to another; what comes fades in after. The paths follow
// the boxes as they move.
const EASE = "cubic-bezier(.45,0,.2,1)", MOVE = 700;
let shownView = null, animating = 0;
// Until when what is drawn moves to its place: nothing is drawn again meanwhile.
// What is to be drawn then: all of it (redraw, morph) once anything else is.
let movingUntil = 0, laterId = 0, later = null;
function afterMoving(f) {
  const wait = movingUntil - performance.now();
  if (wait <= 0 || !shown) return false;
  if (!(f === patch && later)) later = f;
  if (!laterId) laterId = setTimeout(() => { laterId = 0; const g = later; later = null; g(); }, wait + 20);
  return true;
}
// Where each card is drawn now, by its pane's id.
function cardRects() { const r = {}; for (const e of document.querySelectorAll("#groups .n")) if (!r[e.dataset.id]) r[e.dataset.id] = e.getBoundingClientRect(); return r; }
// What is drawn now, as a picture of itself at its zoom, over the canvas, for
// what leaves to fade out in as what takes its place comes: { layer, ghost,
// picture }, the layer to be taken away once the ghost has faded.
function snapshot() {
  const canvas = $("canvas"), dash = document.body;
  const picture = $("content").cloneNode(true); picture.removeAttribute("id"); for (const e of picture.querySelectorAll("[id]")) e.removeAttribute("id");
  // A pane drawn for its links fades with them (wireLinks), which no copy of
  // it does: it is pictured as faded as it is, not back in full as it goes.
  const fading = picture.querySelectorAll(".n[data-visit]");
  $("content").querySelectorAll(".n[data-visit]").forEach((e, i) => { fading[i].style.filter = getComputedStyle(e).filter; });
  picture.style.left = contentLeft - canvas.scrollLeft + "px"; picture.style.top = -canvas.scrollTop + "px";
  const cr = canvas.getBoundingClientRect(), dr = dash.getBoundingClientRect();
  const layer = el("div"); layer.style.cssText = `position:absolute;left:${cr.left - dr.left}px;top:${cr.top - dr.top}px;width:${cr.width}px;height:${cr.height}px;overflow:hidden;pointer-events:none;z-index:0`;
  const ghost = el("div"); ghost.style.cssText = "position:absolute;inset:0";
  ghost.append(picture); layer.append(ghost); dash.append(layer);
  return { layer, ghost, picture };
}
// A card drawn at `b` moves from `a`, where it was, growing or shrinking on
// the way: in the drawing's own units, which the zoom scales.
function moveFrom(e, a, b, ms = MOVE) {
  e.animate([{ transformOrigin: "0 0", transform: `translate(${(a.left - b.left) / zoom}px,${(a.top - b.top) / zoom}px) scale(${a.width / b.width},${a.height / b.height})` }, { transformOrigin: "0 0", transform: "none" }], { duration: ms, easing: EASE });
}
// A card that was not there comes in once what stays is on its way.
function comeIn(e, side) { e.animate([{ opacity: 0, transform: `translate(${side * 60}px,${side ? 0 : 14}px) scale(.96)` }, { opacity: 1, transform: "none" }], { duration: 380, delay: MOVE * .45, easing: EASE, fill: "backwards" }); }
// The paths follow the cards as they move; nothing is drawn again meanwhile.
function followMoves(ms = MOVE) {
  const start = performance.now(), id = ++animating;
  movingUntil = start + ms + 80;
  (function follow() { wire(); if (id === animating && shown && performance.now() - start < ms + 80) requestAnimationFrame(follow); else wire(); })();
}
// The same view drawn again as what is in it changes (setModel): a pane comes
// or goes, becomes another kind, or hangs from another, as a tab is handed
// over to an AI tool or taken back; or a pane of another tab comes or goes
// with its links (visitors). What stays moves from where it was
// to where it goes; what leaves fades out where it was, a path with it; what
// comes, a path too, fades in after. A tab's box that is drawn elsewhere or at
// another size fades from the one to the other; one drawn as it was stays.
// At once with Reduce Motion, and out of sight.
function morph() {
  if (drag) { patchLater = true; return; }
  if (afterMoving(morph)) return;
  if (reduce || !shown || shownView !== view) { redraw(); return; }
  const p = picked, first = cardRects(), had = Object.fromEntries(wires.map(w => [w.n.id, w.n.up]));
  const boxes = {}; for (const g of document.querySelectorAll("#groups .group[data-tab]")) boxes[g.dataset.tab] = g.getBoundingClientRect();
  const { layer, ghost, picture } = snapshot();
  render(); wire();
  if (p && byId[p]) openDrawer(p);
  const kept = new Set();
  for (const e of document.querySelectorAll("#groups .n")) {
    const id = e.dataset.id, a = first[id];
    if (!a || kept.has(id)) { comeIn(e, 0); continue; }
    kept.add(id);
    const b = e.getBoundingClientRect();
    if (Math.abs(a.left - b.left) + Math.abs(a.top - b.top) + Math.abs(a.width - b.width) + Math.abs(a.height - b.height) < 1) continue;
    moveFrom(e, a, b);
  }
  const still = new Set();
  for (const g of document.querySelectorAll("#groups .group[data-tab]")) {
    const a = boxes[g.dataset.tab], b = g.getBoundingClientRect();
    if (a && Math.abs(a.left - b.left) + Math.abs(a.top - b.top) + Math.abs(a.width - b.width) + Math.abs(a.height - b.height) < 1) { still.add(g.dataset.tab); continue; }
    const cs = getComputedStyle(g);
    g.animate([{ borderColor: "transparent", backgroundColor: "transparent" }, { borderColor: cs.borderColor, backgroundColor: cs.backgroundColor }], { duration: 420, delay: 150, easing: EASE, fill: "backwards" });
    g.querySelector("h3").animate([{ opacity: 0 }, { opacity: 1 }], { duration: 300, delay: 250, fill: "backwards" });
  }
  for (const w of wires) if (had[w.n.id] !== w.n.up) w.p.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 380, delay: MOVE * .45, easing: EASE, fill: "backwards" });
  // In the picture, only what leaves: a card gone, a path to another, a box
  // drawn elsewhere now. Not a link's path, which follows its cards (wire).
  for (const g of picture.querySelectorAll(".group[data-tab]")) if (still.has(g.dataset.tab)) g.style.visibility = "hidden";
  for (const e of picture.querySelectorAll(".n")) e.style.visibility = kept.has(e.dataset.id) ? "hidden" : "visible";
  const now = Object.fromEntries(wires.map(w => [w.n.id, w.n.up]));
  for (const q of picture.querySelectorAll("path")) if (now[q.dataset.id] === q.dataset.up) q.style.visibility = "hidden";
  for (const c of picture.querySelectorAll("circle,.qbtn,path.link")) c.remove();
  ghost.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 280, easing: "ease-out", fill: "forwards" }).onfinish = () => layer.remove();
  // Also when nothing moves: a card drawn again meanwhile (patch) would cut
  // short one that comes in.
  followMoves();
}
function draw() {
  const from = shownView; shownView = view;
  if (from !== view) leave(from);
  if (from === null || from === view || reduce || !shown) { render(); if (from !== view) arrive(); return; }
  const first = cardRects();
  // the view that leaves, as a picture of itself
  const { layer, ghost } = snapshot();
  render(); arrive();
  const kinds = from === "all" ? "in" : view === "all" ? "out" : "across";
  const order = t => TABS.findIndex(x => x.id === t);
  const side = kinds === "across" ? (order(view) > order(from) ? 1 : -1) : 0;
  const shared = new Set();
  for (const e of document.querySelectorAll("#groups .n")) {
    const a = first[e.dataset.id]; if (!a || shared.has(e.dataset.id)) { comeIn(e, side); continue; }
    shared.add(e.dataset.id);
    moveFrom(e, a, e.getBoundingClientRect());
  }
  // in the picture, what moves on is hidden: it is drawn once, moving
  for (const e of ghost.querySelectorAll(".n")) if (shared.has(e.dataset.id)) e.style.visibility = "hidden";
  ghost.querySelector("svg").style.opacity = "0";
  ghost.animate([{ opacity: 1, transform: "none" }, { opacity: 0, transform: kinds === "across" ? `translateX(${-side * 80}px)` : kinds === "in" ? "scale(1.04)" : "scale(.97)" }], { duration: 240, easing: "ease-out", fill: "forwards" }).onfinish = () => layer.remove();
  // the groups of All work come in around what grows back into them
  // (its box and name only: what grows back inside it is seen all the way)
  if (kinds === "out") for (const g of document.querySelectorAll("#groups .group")) {
    const cs = getComputedStyle(g);
    g.animate([{ borderColor: "transparent", backgroundColor: "transparent" }, { borderColor: cs.borderColor, backgroundColor: cs.backgroundColor }], { duration: 420, delay: 150, easing: EASE, fill: "backwards" });
    g.querySelector("h3").animate([{ opacity: 0 }, { opacity: 1 }], { duration: 300, delay: 250, fill: "backwards" });
  }
  followMoves();
}
function drawCrumb() {
  const crumb = $("crumb"); crumb.textContent = "";
  if (view === "all") { crumb.append(el("span", null, "All work")); return; }
  const all = el("button", null, "‹  All work"); all.title = "Back to all tabs (Esc)";
  all.onclick = ev => goAll(ev);
  const t = tabById[view];
  crumb.append(all, el("span", null, t.name + (windows() > 1 ? " · window " + t.win : "")));
}
function drawCounts() {
  const counts = $("counts"); counts.textContent = "";
  const scope = N.filter(n => (n.kind === "ai" || n.kind === "shell") && (view === "all" || n.tab === view));
  for (const [s, word, c] of [["working", "working", "work"], ["waiting", "need you", "wait"], ["quiet", "quiet", "quiet"]]) {
    const k = scope.filter(n => stateOf(n) === s).length; const e = el("span", "k", k + " " + (s === "waiting" && k === 1 ? "needs you" : word)); e.style.setProperty("--c", "var(--" + c + ")"); counts.append(e);
  }
}
function render() {
  const g = $("groups"); g.textContent = "";
  $("wires").textContent = ""; wires = []; dots = [];
  zoom = zooms[view] || 1;
  drawCrumb(); drawCounts();
  const several = windows() > 1;
  if (!TABS.length) g.append(el("div", "empty", "No tab is open."));
  else if (view === "all") {
    for (const t of TABS) {
      const grp = el("div", "group"); grp.dataset.tab = t.id;
      const h = el("h3"); const ps = N.filter(n => n.tab === t.id);
      h.append(el("b", null, t.name), el("span", null, ps.length + (ps.length === 1 ? " pane" : " panes") + (several ? " · window " + t.win : "")));
      grp.append(h);
      const tree = el("div", "tree"); grp.append(tree); g.append(grp); layoutTree(tree, rootsOf(t.id), t.id, true);
      fitHeading(grp);
      grp.onclick = ev => { if (justDragged) return; setView(ev, t.id); };
    }
  } else {
    const grp = el("div", "group focus"); const tree = el("div", "tree");
    // who opened this tab's first panes, when it is in another tab, and what its panes opened elsewhere
    const roots = rootsOf(view);
    const ups = [...new Set(roots.map(r => byId[r.up] ? r.up : "you"))];
    const outs = N.filter(n => n.tab !== view && byId[n.up] && byId[n.up].tab === view);
    const wrap = el("div"); wrap.style.cssText = "display:flex;flex-direction:column;align-items:center;gap:50px";
    const top = el("div"); top.style.cssText = "position:relative;display:flex;gap:20px;justify-content:center";
    for (const u of ups.length ? ups : ["you"]) { const e = nodeEl(byId[u], false, u !== "you"); e.style.position = "relative"; top.append(e); }
    wrap.append(top); grp.append(wrap); g.append(grp);
    wrap.append(tree); layoutTree(tree, roots, view, false);
    if (outs.length) { const bot = el("div"); bot.style.cssText = "position:relative;display:flex;gap:20px;justify-content:center"; for (const o of outs) { const e = nodeEl(o, false, true); e.style.position = "relative"; bot.append(e); } wrap.append(bot); }
    // and the panes of other tabs one of its panes acted on lately, or heard
    // from, for as long as that lasts (visitors): under all of it, so that
    // nothing drawn above moves as they come and go
    const vis = visitors(new Set([...wrap.querySelectorAll(".n")].map(e => e.dataset.id)));
    if (vis.length) { const foot = el("div"); foot.style.cssText = "position:relative;display:flex;gap:20px;justify-content:center"; for (const v of vis) { const e = nodeEl(v, false, true); e.dataset.visit = "1"; e.style.position = "relative"; foot.append(e); } wrap.append(foot); }
  }
  applyMoved();
  relayout();
  setTimeout(wire, 0);
}
// A group is at least as wide as its heading with up to 120px of the tab's
// name: the panes and window beside it never cut a short name to a letter.
function fitHeading(grp) {
  const h = grp.querySelector("h3"), [name, count] = h.children;
  grp.style.minWidth = grp.offsetWidth - h.clientWidth + Math.min(name.scrollWidth, 120) + parseFloat(getComputedStyle(h).columnGap) + count.scrollWidth + "px";
}
// How wide what is drawn is, whatever the window: its widest group, or the
// widest row of a tab's view, each card as wide as it is made.
function natural() {
  const g = $("groups"), wrap = g.querySelector(".focus>div");
  if (!wrap) return Math.max(0, ...[...g.querySelectorAll(".group")].map(e => e.offsetWidth));
  const across = row => [...row.children].reduce((a, e) => a + parseFloat(e.style.width), 0) + parseFloat(getComputedStyle(row).columnGap) * (row.children.length - 1);
  return Math.max(...[...wrap.children].map(row => row.classList.contains("tree") ? row.offsetWidth : across(row)));
}
// Laid out as wide as the window, less the details while they are open over
// some of it (narrowed), or as what is drawn when that is wider (a tab too
// wide is drawn whole, to be panned to), then placed at the zoom. Laid out so,
// it is under the open details, as they come or as a card comes: from then
// on, until they go, it is laid out in what they leave.
function relayout() {
  const c = $("content"), cs = getComputedStyle(c);
  const lay = () => { c.style.width = Math.max($("canvas").clientWidth - narrowed, natural() + parseFloat(cs.paddingLeft) + parseFloat(cs.paddingRight)) + "px"; measure(); place(); };
  lay();
  if (covered && !narrowed && underDetails()) { narrowed = covered; lay(); }
}
// What moves as a piece: a tab's box with its cards in it, and a card in
// none, as a tab's view has them.
function pieces() { return [...document.querySelectorAll("#groups .group:not(.focus)"), ...[...document.querySelectorAll("#groups .n")].filter(e => !e.closest(".group:not(.focus)"))]; }
// Whether any of it is where the open details are, scrolled up or down out of
// sight too: in the canvas's own units, as it is scaled as it comes and goes.
function underDetails() {
  const c = $("canvas"), cb = c.getBoundingClientRect(), k = cb.width / c.offsetWidth || 1, edge = c.clientWidth - covered;
  return pieces().some(e => { const r = e.getBoundingClientRect(); return (r.right - cb.left) / k > edge && (r.left - cb.left) / k < c.clientWidth; });
}
// What changed is only what panes say of themselves: each card is drawn again
// where it is, and the paths with them. A card that grows or shrinks moves the
// ones under it: all of it is laid out again.
function patch() {
  if (drag) { patchLater = true; return; }
  if (afterMoving(patch)) return;
  drawCrumb(); drawCounts();
  let renamed = false;
  for (const h of document.querySelectorAll("#groups .group[data-tab]>h3 b")) {
    const name = tabName(h.closest(".group").dataset.tab);
    if (h.textContent !== name) { h.textContent = name; fitHeading(h.closest(".group")); renamed = true; }
  }
  if (renamed) relayout();
  let pickedChanged = false;
  for (const old of document.querySelectorAll("#groups .n")) {
    const n = byId[old.dataset.id]; if (!n || n === YOU || old.sig === JSON.stringify(n)) continue;
    if (n.id === picked) pickedChanged = true;
    const fresh = nodeEl(n, !!old.dataset.small, !!old.dataset.away);
    if (old.dataset.visit) fresh.dataset.visit = old.dataset.visit;
    fresh.style.cssText = old.style.cssText;
    unpaint(fresh); paint(fresh, n);
    const focused = document.activeElement === old;
    const height = old.offsetHeight;
    old.replaceWith(fresh);
    if (focused) fresh.focus();
    if (fresh.offsetHeight !== height) { redraw(); return; }
  }
  wire();
  if (pickedChanged && $("drawer").classList.contains("open")) fillDrawer(picked);
}
let patchLater = false;
function redraw() {
  if (drag) { patchLater = true; return; }
  if (afterMoving(redraw)) return;
  const p = picked; render();
  if (p && byId[p]) openDrawer(p);
}

// ---- moving things by dragging them ----
// Where the person dragged each thing, per view; the dashboard keeps it.
const moved = {};
const key = e => view + "|" + (e.dataset.id || ("g:" + e.dataset.tab));
function applyMoved() { for (const e of document.querySelectorAll("#groups .n,#groups .group")) { const m = moved[key(e)]; e.style.translate = m ? m.x + "px " + m.y + "px" : ""; } }
let drag = null, justDragged = false;
$("canvas").addEventListener("pointerdown", ev => {
  if (ev.button !== 0) return;
  cancelAnimationFrame(panning); panning = 0;
  const t = ev.target.closest(".n") || (ev.target.closest(".group>h3") && ev.target.closest(".group"));
  const c = $("canvas");
  if (t && !t.classList.contains("you")) { const m = moved[key(t)] || { x: 0, y: 0 }; drag = { t, sx: ev.clientX, sy: ev.clientY, ox: m.x, oy: m.y, on: false }; }
  else if (!t) drag = { pan: true, sx: ev.clientX, sy: ev.clientY, ox: c.scrollLeft, oy: c.scrollTop, on: false };
});
addEventListener("pointermove", ev => {
  if (!drag) return; const dx = ev.clientX - drag.sx, dy = ev.clientY - drag.sy;
  if (!drag.on && Math.hypot(dx, dy) < 5) return;
  if (!drag.on) { drag.on = true; if (drag.pan) $("canvas").classList.add("panning"); else drag.t.classList.add("dragging"); }
  if (drag.pan) { $("canvas").scrollLeft = drag.ox - dx; $("canvas").scrollTop = drag.oy - dy; return; }
  const m = moved[key(drag.t)] = { x: drag.ox + dx / zoom, y: drag.oy + dy / zoom }; drag.t.style.translate = m.x + "px " + m.y + "px"; wire();
});
function endDrag() {
  if (!drag) return; justDragged = drag.on; $("canvas").classList.remove("panning"); if (drag.t) drag.t.classList.remove("dragging");
  if (drag.on && drag.t) { measure(); place(); }
  drag = null;
  setTimeout(() => justDragged = false, 0);
  if (patchLater) { patchLater = false; redraw(); }
}
addEventListener("pointerup", endDrag); addEventListener("pointercancel", endDrag);
// A drag ends in a click: it opens nothing.
$("canvas").addEventListener("click", ev => { if (justDragged) { ev.stopPropagation(); ev.preventDefault(); } }, true);
$("reset").onclick = () => { for (const k of Object.keys(moved)) if (k.startsWith(view + "|")) delete moved[k]; applyMoved(); measure(); place(); wire(); };

// ---- zoom ----
// Each view keeps its zoom while the page lives; one never zoomed is drawn at
// 100%, the size the cards are made for. What is drawn is laid out at 100%
// (content) and scaled; the room it is in is as big as it is at that scale,
// so the canvas scrolls over all of it.
const STEPS = [.5, .67, .75, .8, .9, 1, 1.1, 1.25, 1.5, 1.75, 2];
const MIN = STEPS[0], MAX = STEPS[STEPS.length - 1];
const zooms = {};
let zoom = 1, zooming = 0, aim = 1, contentLeft = 0;
// The laid-out width, and how far right and down what is drawn reaches, cards
// dragged past the edges with it: in the drawing's own units.
let extent = { laid: 0, w: 0, h: 0 };
// How much of the canvas, on its right, the details cover while they are
// open (setCovered); and how much of it what is drawn is laid out and placed
// out of: as much once they are over some of it (relayout), else none, so that
// a card picked in sight of them moves nothing under the pointer. Where what
// is drawn reaches under them, the room is as much wider, so that the canvas
// scrolls far enough to bring any card clear of them.
let covered = 0, narrowed = 0;
function measure() {
  const content = $("content"), c = content.getBoundingClientRect(), cs = getComputedStyle(content);
  const right = parseFloat(cs.paddingRight), bottom = parseFloat(cs.paddingBottom);
  // the scale it is drawn at now: render sets the zoom before it is placed
  const k = c.width / content.offsetWidth;
  let w = content.offsetWidth, h = content.offsetHeight;
  for (const e of content.querySelectorAll("#groups .n,#groups .group")) {
    const r = e.getBoundingClientRect();
    w = Math.max(w, (r.right - c.left) / k + right); h = Math.max(h, (r.bottom - c.top) / k + bottom);
  }
  extent = { laid: content.offsetWidth, w, h };
}
function place() {
  const full = $("canvas").clientWidth, cw = full - narrowed, { laid, w, h } = extent;
  // In the middle while narrower than the window; further left only as far as
  // what was dragged out to the right needs to be seen.
  contentLeft = Math.max(0, Math.min((cw - laid * zoom) / 2, cw - w * zoom));
  const content = $("content"); content.style.left = contentLeft + "px"; content.style.transform = `scale(${zoom})`;
  const reach = contentLeft + w * zoom;
  $("room").style.width = reach + (reach > full - covered ? covered : 0) + "px"; $("room").style.height = h * zoom + "px";
  const pct = Math.round(zoom * 100) + "%";
  // Its text node changed in place, and only when it differs: a zoom's frames
  // come here, and the node under the mouse replaced between a press and its
  // release loses the click.
  const fitText = $("zfit").firstChild;
  if (fitText.data !== pct) fitText.data = pct;
  $("zfit").setAttribute("aria-label", "Fit to window, zoom " + pct);
  $("zout").disabled = zoom <= MIN; $("zin").disabled = zoom >= MAX;
}
// To `z`, the point (px, py) of the canvas staying where it is.
function zoomTo(z, px, py) {
  const c = $("canvas"), lx = (c.scrollLeft + px - contentLeft) / zoom, ly = (c.scrollTop + py) / zoom;
  zoom = zooms[view] = Math.min(MAX, Math.max(MIN, z)); place();
  c.scrollLeft = lx * zoom + contentLeft - px; c.scrollTop = ly * zoom - py;
}
// From the keys, the buttons and fit: about the middle of the canvas, in a
// short move, or at once with Reduce Motion.
function zoomFrom(z) {
  cancelAnimationFrame(zooming); zooming = 0;
  const c = $("canvas"), px = (c.clientWidth - covered) / 2, py = c.clientHeight / 2, from = zoom, v = view;
  aim = Math.min(MAX, Math.max(MIN, z));
  if (reduce || !shown) { zoomTo(aim, px, py); return; }
  const start = performance.now();
  (function step(now) {
    if (view !== v) { zooming = 0; return; }
    const t = Math.min(1, (now - start) / 180);
    zoomTo(t < 1 ? from + (aim - from) * (1 - (1 - t) ** 3) : aim, px, py);
    zooming = t < 1 ? requestAnimationFrame(step) : 0;
  })(start);
}
// The next step in or out, from where a move under way goes.
function zoomStep(d) {
  const from = zooming ? aim : zoom;
  const z = d > 0 ? STEPS.find(s => s > from + .005) : STEPS.findLast(s => s < from - .005);
  if (z) zoomFrom(z);
}
// All of it in the window: never past 100%, never under the smallest zoom.
function fit() { const c = $("canvas"); zoomFrom(Math.min(1, (c.clientWidth - covered) / extent.w, c.clientHeight / extent.h)); }
// A view comes in at its top, with its middle in the middle of the window.
function home() { const c = $("canvas"); c.scrollTop = 0; c.scrollLeft = (c.scrollWidth - c.clientWidth) / 2; }
// Where each view was left, by view, when the person moved it from its home
// (pan, zoom, scroll). One not moved from there, or not seen yet, comes in at
// its home, which is where the window, as wide as it is then, puts it.
const scrolls = {};
function leave(v) {
  if (v !== "all" && !tabById[v]) return;
  const c = $("canvas"), at = { x: c.scrollLeft, y: c.scrollTop };
  if (Math.abs(at.x - (c.scrollWidth - c.clientWidth) / 2) <= 1 && at.y <= 1) delete scrolls[v];
  else scrolls[v] = at;
}
function arrive() {
  const at = scrolls[view], c = $("canvas");
  if (!at) { home(); return; }
  c.scrollLeft = at.x; c.scrollTop = at.y;
}
// The details come (px, their width) or go (0). Coming over some of what is
// drawn, they have it move, over `ms` or at once, to where it goes in what
// they leave of the canvas (relayout), the card picked brought all into sight
// on the way, and back as they go; coming over none of it, they move nothing.
// Not while another view is about to be drawn (onView, onOpen, setModel),
// which lays itself out as they find it.
function setCovered(px, ms) {
  if (covered === px) return;
  covered = px;
  if (!px) narrowed = 0;
  // the header's counts and buttons, clear of them
  const head = document.querySelector("body>header");
  head.style.transition = ms && !reduce && shown ? `padding-right ${ms}ms ${EASE}` : "";
  head.style.paddingRight = px ? px + parseFloat(getComputedStyle(head).paddingLeft) + "px" : "";
  if (!opened || shownView !== view) return;
  const moving = pieces(), first = ms && !reduce && shown ? moving.map(e => e.getBoundingClientRect()) : null;
  relayout();
  if (picked) bringIntoView(picked, true);
  if (!first) { wire(); return; }
  moving.forEach((e, i) => { const a = first[i], b = e.getBoundingClientRect(); if (Math.abs(a.left - b.left) + Math.abs(a.top - b.top) >= 1) moveFrom(e, a, b, ms); });
  followMoves(ms);
}
// The canvas panned, in a short move or at once, so that the card of `id` is
// all in what the details leave of it, if it is not.
let panning = 0;
function bringIntoView(id, atOnce) {
  const card = shownCard(id); if (!card) return;
  cancelAnimationFrame(panning); panning = 0;
  // in the canvas's own units: it is scaled as it comes and goes (swing)
  const c = $("canvas"), cb = c.getBoundingClientRect(), k = cb.width / c.offsetWidth || 1, r = card.getBoundingClientRect(), m = 16;
  const left = (r.left - cb.left) / k, right = (r.right - cb.left) / k, top = (r.top - cb.top) / k, bottom = (r.bottom - cb.top) / k;
  const seen = c.clientWidth - covered, high = c.clientHeight;
  // a margin's way past the edge it is over, the left and top first
  let dx = right > seen ? right + m - seen : 0; if (left - dx < 0) dx = left - m;
  let dy = bottom > high ? bottom + m - high : 0; if (top - dy < 0) dy = top - m;
  if (!dx && !dy) return;
  const fx = c.scrollLeft, fy = c.scrollTop, tx = fx + dx, ty = fy + dy;
  if (atOnce || reduce || !shown) { c.scrollLeft = tx; c.scrollTop = ty; return; }
  const start = performance.now();
  (function step(now) {
    const t = Math.min(1, (now - start) / 240), e = 1 - (1 - t) ** 3;
    c.scrollLeft = fx + (tx - fx) * e; c.scrollTop = fy + (ty - fy) * e;
    panning = t < 1 ? requestAnimationFrame(step) : 0;
  })(start);
}
$("zin").onclick = () => zoomStep(1);
$("zout").onclick = () => zoomStep(-1);
$("zfit").onclick = fit;
// A pinch on the trackpad, as WebKit's gesture events (the view does not
// magnify the page itself), and Control with the scroll wheel: about the
// pointer, as it goes.
const canvasPoint = e => { const r = $("canvas").getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top]; };
let pinchFrom = 1;
$("canvas").addEventListener("gesturestart", e => { e.preventDefault(); cancelAnimationFrame(zooming); zooming = 0; pinchFrom = zoom; });
$("canvas").addEventListener("gesturechange", e => { e.preventDefault(); zoomTo(pinchFrom * e.scale, ...canvasPoint(e)); });
$("canvas").addEventListener("gestureend", e => e.preventDefault());
$("canvas").addEventListener("wheel", e => {
  if (!e.ctrlKey) return;
  e.preventDefault(); cancelAnimationFrame(zooming); zooming = 0;
  zoomTo(zoom * Math.exp(-Math.max(-25, Math.min(25, e.deltaY)) / 100), ...canvasPoint(e));
}, { passive: false });

// ---- paths between what is drawn ----
let wires = [];
// What is drawn as the window shows it, and the scale it is shown at: its zoom,
// times the canvas's own as it comes in (swing), which the paths and the
// prompt's button, drawn inside it in its own units, are put where the cards
// are by.
function drawnBox() { const c = $("content"), b = c.getBoundingClientRect(); return { b, k: b.width / c.offsetWidth || zoom }; }
function center(e, side, box) { const r = e.getBoundingClientRect(); return { x: (r.left - box.b.left + r.width / 2) / box.k, y: ((side === "top" ? r.top : r.bottom) - box.b.top) / box.k }; }
function wire() {
  const svg = $("wires"), c = $("content"), box = drawnBox();
  // As big as what is drawn, itself left out: as it was, it would keep the page
  // as wide as before a window narrowed, scrolling sideways into nothing.
  svg.setAttribute("width", 0); svg.setAttribute("height", 0);
  svg.setAttribute("width", c.scrollWidth); svg.setAttribute("height", c.scrollHeight);
  const old = Object.fromEntries(wires.filter(w => w.p.isConnected).map(w => [w.n.id, w.p])); wires = [];
  const shownCards = {}; for (const e of c.querySelectorAll(".n")) shownCards[e.dataset.id] = shownCards[e.dataset.id] || e;
  for (const n of N) {
    // A pane of another tab drawn for its links (visitors) hangs from nothing
    // here: whom it hangs from may be, as "you" is.
    if (!n.up || !shownCards[n.id] || !shownCards[n.up] || shownCards[n.id].dataset.visit) continue;
    const a = center(shownCards[n.up], "bottom", box), b = center(shownCards[n.id], "top", box); const ym = (a.y + b.y) / 2;
    const p = old[n.id] || document.createElementNS(SVG, "path"); delete old[n.id];
    // whose path it is, for a picture of the drawing to tell it (morph)
    p.dataset.id = n.id; p.dataset.up = n.up;
    p.setAttribute("d", `M${a.x},${a.y} C${a.x},${ym} ${b.x},${ym} ${b.x},${b.y}`);
    const st = stateOf(n); const cross = byId[n.up].tab && byId[n.up].tab !== n.tab;
    p.setAttribute("class", "wire" + (st === "working" ? " live" : st === "waiting" ? " ask" : "") + (cross ? " cross" : ""));
    if (!p.isConnected) svg.prepend(p); wires.push({ n, p, len: p.getTotalLength() });
  }
  for (const p of Object.values(old)) p.remove();
  wireLinks();
  placeQuick();
  for (const d of dots) d.w = wires.find(w => w.n.id === d.w.n.id) || d.w;
}

// ---- data flowing: dots in (toward the pane) and out (back up) ----
// One for each event the app gives, on the path into the pane it is of; none
// while the page is out of sight, and none with Reduce Motion.
let dots = [], frameId = 0, last = 0;
const DOTS_PER_PATH = 4;
function spawn(id, out, big) { const w = wires.find(x => x.n.id === id); if (w) flow(w, out, big); }
// One along the path `w` ({ p, len, n }), from its end to its start when `out`.
function flow(w, out, big) {
  if (reduce || !shown || !opened) return;
  if (dots.filter(d => d.w === w).length >= DOTS_PER_PATH) return;
  const c = document.createElementNS(SVG, "circle"); c.setAttribute("r", big ? 3.4 : out ? 2.6 : 2.2); c.setAttribute("fill", out ? "rgb(61,220,132)" : "rgb(120,190,255)");
  $("wires").append(c); dots.push({ w, c, t: 0, out, speed: big ? .55 : .35 + Math.random() * .3 });
  if (!frameId) { last = performance.now(); frameId = requestAnimationFrame(frame); }
}
function frame(now) {
  frameId = 0;
  const dt = Math.min((now - last) / 1000, .1); last = now;
  dots = dots.filter(d => {
    d.t += dt * d.speed * (140 / Math.max(d.w.len, 60)); if (d.t >= 1 || !d.w.p.isConnected) { d.c.remove(); return false; }
    const pt = d.w.p.getPointAtLength(d.w.len * (d.out ? 1 - d.t : d.t)); d.c.setAttribute("cx", pt.x); d.c.setAttribute("cy", pt.y); return true;
  });
  if (dots.length && shown) frameId = requestAnimationFrame(frame);
}
function clearDots() { for (const d of dots) d.c.remove(); dots = []; if (frameId) { cancelAnimationFrame(frameId); frameId = 0; } }

// ---- one tab acting on or writing to another, as the app tells it ----
// Between a pane and the one it hangs from, a dot runs along the path already
// there, from the one that acted. Between any other two, a path of their own
// does, lit as it happens and fading for LINK_LASTS, then gone: drawn again
// with the others (wire), in every view that draws both, and taken away at its
// time by one timer, kept only while a link lasts. A tab's view draws the
// other pane, of another tab, for as long (visitors). None out of sight, as
// there are no dots.
const LINK_LASTS = 20000;
let linkTimer = 0;
// { key, from, to, until, fresh, p, len, fade, n }; key: the two ids, sorted,
// one path for both ways; n, for the dots' lookup, matches no pane.
let links = [];
function onLink(l) {
  if (!l || !shown || !opened || l.from === l.to) return;
  const a = byId[l.from], b = byId[l.to]; if (!a || !b || a === YOU || b === YOU) return;
  if (b.up === a.id) return spawn(b.id, false, true);
  if (a.up === b.id) return spawn(a.id, true, true);
  const key = [a.id, b.id].sort().join(">");
  let k = links.find(x => x.key === key);
  if (!k) { k = { key, n: { id: "link:" + key } }; links.push(k); }
  Object.assign(k, { from: a.id, to: b.id, until: performance.now() + LINK_LASTS, fresh: true });
  if (visitorsChanged()) morph(); else wireLinks();
  if (k.p) flow(k, false, true);
}
// The panes of other tabs this tab's view draws for their links: those a pane
// of this tab acted on, or heard from, as long as the link lasts, but for
// those drawn in it already (`drawn`, their ids), as the ones its panes hang
// from are. None in all the work, which draws every pane.
function visitors(drawn) {
  const now = performance.now(), out = [];
  for (const k of links) {
    const a = byId[k.from], b = byId[k.to];
    if (k.until <= now || !a || !b || a.up === b.id || b.up === a.id) continue;
    for (const [here, there] of [[a, b], [b, a]])
      if (here.tab === view && there.tab !== view && !drawn.has(there.id) && !out.includes(there)) out.push(there);
  }
  return out;
}
// Whether the panes of other tabs drawn for their links are no longer those
// that are to be: one has come, or its links are over, or it went.
function visitorsChanged() {
  if (!opened || view === "all") return false;
  const cards = [...document.querySelectorAll("#groups .n")];
  const drawn = cards.filter(e => e.dataset.visit).map(e => e.dataset.id).join();
  return visitors(new Set(cards.filter(e => !e.dataset.visit).map(e => e.dataset.id))).map(n => n.id).join() !== drawn;
}
// Each link's path, from the card of the one that acted to the other's, as
// the paths are drawn; one whose cards this view does not draw is kept for
// its time, for one that does. Those past their time, of a pane gone, or that
// hang one from the other by now, one handed over to the other since, go.
function wireLinks() {
  const now = performance.now(), box = drawnBox();
  links = links.filter(k => {
    const ea = shownCard(k.from), eb = shownCard(k.to), a = byId[k.from], b = byId[k.to];
    const lasts = k.until > now && a && b && a.up !== b.id && b.up !== a.id;
    if (lasts && ea && eb) {
      const down = ea.getBoundingClientRect().top <= eb.getBoundingClientRect().top;
      const a = center(ea, down ? "bottom" : "top", box), b = center(eb, down ? "top" : "bottom", box), ym = (a.y + b.y) / 2;
      if (!k.p || !k.p.isConnected) { k.p = document.createElementNS(SVG, "path"); k.p.setAttribute("class", "wire link"); $("wires").prepend(k.p); k.fade = null; }
      k.p.dataset.from = k.from; k.p.dataset.to = k.to;
      k.p.setAttribute("d", `M${a.x},${a.y} C${a.x},${ym} ${b.x},${ym} ${b.x},${b.y}`);
      k.len = k.p.getTotalLength();
      // From where its fading is now: in full when it has just happened.
      if (!reduce && (k.fresh || !k.fade)) {
        if (k.fade) k.fade.cancel();
        const left = k.until - now;
        k.fade = k.p.animate([{ opacity: left / LINK_LASTS }, { opacity: 0 }], { duration: left, fill: "forwards" });
      }
      k.fresh = false;
      return true;
    }
    if (k.p) k.p.remove();
    return lasts;
  });
  // A pane of another tab drawn for its links fades with the last of those
  // with a pane of this tab, to go with it: from where that one's fading is.
  for (const e of document.querySelectorAll("#groups .n[data-visit]")) {
    const id = e.dataset.id;
    const until = Math.max(0, ...links.filter(k => (k.from === id ? byId[k.to] : k.to === id ? byId[k.from] : null)?.tab === view).map(k => k.until));
    if (!until || e.until === until) continue;
    if (e.fade) e.fade.cancel();
    e.until = until;
    e.fade = reduce ? null : e.animate([{ filter: `opacity(${(until - now) / LINK_LASTS})` }, { filter: "opacity(0)" }], { duration: until - now, fill: "forwards" });
  }
  clearTimeout(linkTimer); linkTimer = 0;
  if (links.length) linkTimer = setTimeout(() => { linkTimer = 0; if (visitorsChanged()) morph(); else wireLinks(); }, Math.max(0, Math.min(...links.map(k => k.until)) - now) + 20);
}
function clearLinks() { for (const k of links) if (k.p) k.p.remove(); links = []; clearTimeout(linkTimer); linkTimer = 0; }

// ---- a prompt sent to a session from its card, without going to its pane ----
const isSession = n => !!n && n.session === true;
function shownCard(id) { for (const e of document.querySelectorAll("#groups .n")) if (e.dataset.id === id) return e; return null; }
// The button sits on the top right corner of the picked session's card.
function placeQuick() {
  const old = $("qbtn"); const n = byId[picked]; const card = n && isSession(n) && shownCard(picked);
  if (!card) { if (old) old.remove(); return; }
  const b = old || el("button", "qbtn", ">_"); b.id = "qbtn";
  const what = n.kind === "shell" ? "a command" : "a prompt";
  b.title = "Send " + what + " to " + n.name; b.setAttribute("aria-label", "Send " + what + " to " + n.name);
  const box = drawnBox(), r = card.getBoundingClientRect();
  b.style.left = (r.right - box.b.left) / box.k - 16 + "px"; b.style.top = (r.top - box.b.top) / box.k - 12 + "px";
  b.onclick = ev => { ev.stopPropagation(); openPrompt(picked); };
  if (!old) { $("content").append(b); if (!reduce) b.animate([{ transform: "scale(.4)", opacity: 0 }, { transform: "none", opacity: 1 }], { duration: 220, easing: EASE }); }
}
function closePrompt() { const p = $("qp"); if (!p) return; p.id = ""; if (reduce || !shown) { p.remove(); return; } p.animate([{ opacity: 1 }, { opacity: 0, transform: "translateY(-4px) scale(.98)" }], { duration: 140 }).onfinish = () => p.remove(); }
// What was sent and not answered yet, by pane.
const sending = {};
// Under its card, or over it with no room under it, in the page and clear of
// the details; where the card is once the canvas has come all the way in, its
// own scale as it comes and goes (swing), about its middle, taken out.
function placePrompt(p, card) {
  const c = $("canvas"), cb = c.getBoundingClientRect(), k = cb.width / c.offsetWidth || 1, r = card.getBoundingClientRect();
  const mx = cb.left + cb.width / 2, my = cb.top + cb.height / 2;
  const left = mx + (r.left - mx) / k, top = my + (r.top - my) / k, bottom = my + (r.bottom - my) / k;
  const d = document.body.getBoundingClientRect();
  const x = Math.min(Math.max(left - d.left, 12), d.width - p.offsetWidth - 12 - ($("drawer").classList.contains("open") ? 320 : 0));
  let y = bottom - d.top + 10; if (y + p.offsetHeight > d.height - 12) y = top - d.top - p.offsetHeight - 10;
  p.style.left = (d.left + x) + "px"; p.style.top = (d.top + y) + "px";
}
// Whether the box has something to send, and may: not while its AI tool's
// question waits on its screen (gatePrompt).
function canSend(p) {
  const n = byId[p.dataset.id];
  return !!n && !n.asking && !!p.querySelector("textarea").value.trim();
}
// While its AI tool's question waits on its screen (asking), the box takes
// nothing and sends nothing: out of sight, the prompt and its Return would
// answer the question there. What was typed stays, for once it is answered.
// As it opens, and with each model after (setModel).
function gatePrompt(p) {
  const n = byId[p.dataset.id]; if (!n) return;
  const ta = p.querySelector("textarea");
  ta.readOnly = !!n.asking;
  p.querySelector(".row button").disabled = !canSend(p);
  const says = n.asking ? "Answer " + (n.tool || "its tool") + "'s question in the terminal first"
             : stateOf(n) === "waiting" ? "It is asking for an answer. What you send answers it." : "";
  const note = p.querySelector(".askn");
  if ((note ? note.textContent : "") === says) return;
  if (!says) note.remove();
  else if (note) note.textContent = says;
  else ta.before(el("div", "askn", says));
  // Its height changed: over its card, it moves.
  const card = shownCard(p.dataset.id); if (card) placePrompt(p, card);
}
// `text`, when given, in it as it opens.
function openPrompt(id, text) {
  closePrompt(); const n = byId[id], card = shownCard(id); if (!card) return;
  const p = el("div", "qp"); p.id = "qp"; p.dataset.id = id; p.setAttribute("role", "dialog"); p.setAttribute("aria-label", "Prompt for " + n.name);
  p.append(el("h5", null, "Send to " + n.name), el("div", "sub", (n.tool || "") + " in " + tabName(n.tab)));
  const ta = el("textarea"); ta.placeholder = n.kind === "shell" ? "A command" : "A prompt"; ta.maxLength = 4000; if (text) ta.value = text; p.append(ta);
  const row = el("div", "row"); row.append(el("span", null, "Return sends · Esc closes"));
  const go = el("button", null, "Send"); row.append(go); p.append(row);
  ta.oninput = () => go.disabled = !canSend(p);
  const send = ev => { if (!canSend(p)) return; const t = ta.value.trim(); sending[id] = t; ask(ev, { do: "send", id, text: t }); closePrompt(); };
  go.onclick = send;
  ta.onkeydown = e => { if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); send(e); } else if (e.key === "Escape") { e.stopPropagation(); closePrompt(); } };
  p.onclick = e => e.stopPropagation(); p.onpointerdown = e => e.stopPropagation();
  // Above everything, so no card or path covers it.
  document.body.append(p);
  gatePrompt(p);
  placePrompt(p, card);
  if (!reduce) p.animate([{ opacity: 0, transform: "translateY(-6px) scale(.97)" }, { opacity: 1, transform: "none" }], { duration: 200, easing: EASE });
  ta.focus();
}
function onSent(s) {
  const text = sending[s.id]; delete sending[s.id];
  const n = byId[s.id];
  if (!n || text === undefined) return;
  // Held back by the app, a question having come meanwhile, which the model
  // given just before says (Dashboard.qml): the box again, with what was typed
  // in it, saying so.
  if (s.asking) {
    openPrompt(s.id, text);
    if (!$("qp")) toast("Not sent: " + n.name + " asks a question in its terminal");
    return;
  }
  if (!s.ok) { toast("Not sent: " + n.name + " is gone"); return; }
  note(s.id, "i", (n.kind === "shell" ? "Command: " : "Prompt: ") + text);
  // the line goes in along its path
  spawn(s.id, false, true);
  const card = shownCard(s.id); if (card && !reduce) card.animate([{ boxShadow: "0 0 0 0 rgba(120,190,255,.7)" }, { boxShadow: "0 0 0 10px rgba(120,190,255,0)" }], { duration: 700, easing: "ease-out" });
  if (picked === s.id) drawLog(s.id);
  toast("Sent to " + n.name);
}

// ---- details of one thing ----
const KIND_NAME = { ai: "AI session", shell: "Terminal", web: "Web pane", editor: "Editor pane", sim: "Simulator pane" };
function fillDrawer(id) {
  const n = byId[id];
  $("dh").textContent = n.name;
  // An AI session is called by the tool that runs in it; the program a
  // terminal runs is a row of its own.
  const what = n.kind === "ai" && n.tool ? n.tool : KIND_NAME[n.kind];
  $("dsub").textContent = what + " in " + tabName(n.tab);
  const dl = $("dl"); dl.textContent = "";
  const st = stateOf(n); const up = byId[n.up];
  const rows = [["State", STATE_TEXT[st]]];
  if (n.tool && n.tool !== what) rows.push(["Program", n.tool]); if (n.task) rows.push(["Task", n.task]);
  if (n.address) rows.push(["Address", n.address]); else if (n.url) rows.push(["Address", n.url]);
  if (n.kind === "editor") rows.push(["File", n.name + (n.lang ? " (" + n.lang + ")" : "")]);
  if (n.dir) rows.push(["Folder", n.dir]);
  if (n.app) rows.push(["App", n.app]);
  rows.push(["Opened by", up ? (up === YOU ? "You" : up.name + (up.tab !== n.tab ? " (in " + tabName(up.tab) + ")" : "")) : "—"]);
  const k = kids(id); if (k.length) rows.push(["Uses", k.map(x => x.name).join(", ")]);
  for (const [a, b] of rows) dl.append(el("dt", null, a), el("dd", null, b));
  drawGit(id);
  drawTalk(id);
  drawFlow(id); drawLog(id);
}
// Who gave the last prompt: as what the daemon typed ahead of it says, else
// the person, when they opened the pane. A prompt in a pane an AI tool opened
// that the daemon did not mark may be the person's or the opening one: it is
// said to be from neither.
function fromText(n, from) {
  const up = byId[n.up];
  if (from === "opener") return up && up !== YOU ? "From " + up.name : "From the pane that opened it";
  if (from === "tab") return "From an AI tool in another tab";
  if (from === "pane") return "From an AI tool in another pane";
  if (from === "outside") return "From a tool outside the tabs";
  if (from === "message") return "CRT Plus, of a message";
  return up === YOU ? "From you" : "";
}
function drawTalk(id) {
  const n = byId[id], d = details[id], talk = $("talk"); talk.textContent = "";
  if (!d) return;
  const head = t => talk.append(el("h4", null, t));
  if (d.prompt) { head("Last prompt"); const p = el("div", "say you"); const f = fromText(n, d.promptFrom); if (f) p.append(el("small", null, f)); p.append(document.createTextNode(d.prompt)); talk.append(p); }
  // What the tool said last on its way to an answer, while it works on the
  // prompt; its last answer stays the one before until then. While a question
  // of its waits on its screen (asking), that is where it is, as Chat View's
  // Now line says.
  const now = n && n.asking ? (n.tool || "It") + " is paused at a question" : d.note;
  if (now) { const p = el("div", "now"); p.append(el("b", null, "Now:"), document.createTextNode(" " + now)); talk.append(p); }
  if (d.answer) { head("Last answer"); const p = el("div", "say ai"); p.append(el("small", null, n.tool || "")); p.append(document.createTextNode(d.answer)); talk.append(p); }
  if (d.read !== undefined || d.written !== undefined) {
    head("Tokens"); const t = el("div", "tok");
    const pct = d.contextWindow > 0 && d.context !== undefined ? Math.min(100, Math.round(d.context / d.contextWindow * 100)) : null;
    const cells = [[d.read, "read"], [d.written, "written"]];
    if (pct !== null) cells.push([pct + "%", "context used"]); else if (d.context !== undefined) cells.push([d.context, "in context"]);
    for (const [v, l] of cells) { if (v === undefined) continue; const c = el("div"); c.append(el("b", null, typeof v === "number" ? v.toLocaleString() : v), el("span", null, l)); t.append(c); }
    talk.append(t);
    if (pct !== null) { const c = el("div", "ctx"); const i = el("i"); i.style.width = pct + "%"; c.append(i); talk.append(c); }
  }
  if (Array.isArray(d.files) && d.files.length) {
    head("Files it touches"); const ul = el("ul", "files");
    for (const f of d.files) { const li = el("li"); li.append(el("em", f.op === "edited" ? "w" : "", f.op === "edited" ? "edited" : "read"), el("span", null, f.path)); ul.append(li); }
    talk.append(ul);
  }
  // Where each of those was read: the tool's own file of the session, or the
  // text its pane shows. Said in this order: the app's map of them comes by
  // field name.
  const used = Object.values(d.source || {});
  const from = [["transcript", "its transcript"], ["history", "the text in its pane"]].filter(([s]) => used.includes(s));
  if (from.length) talk.append(el("div", "src", "Read from " + from.map(([, words]) => words).join(" and ")));
}
// The git repository the pane's folder is in: its branch, said to have changes
// not committed while it has, and where its remote is; nothing for a folder in
// none.
function drawGit(id) {
  const g = gits[id], box = $("git"); box.textContent = "";
  if (!g || !g.branch) return;
  const dl = el("dl"), branch = el("dd", null, g.branch);
  if (g.dirty) branch.append(el("small", "dirty", "changes not committed"));
  dl.append(el("dt", null, "Branch"), branch);
  if (g.remote) dl.append(el("dt", null, "Remote"), el("dd", null, g.remote));
  box.append(el("h4", null, "Git"), dl);
}
function onGit(g) {
  if (!g || !byId[g.id]) return;
  gits[g.id] = g;
  if (picked === g.id && $("drawer").classList.contains("open")) drawGit(g.id);
}
// The details of a pane, told as they change: faded in as another turn shows
// in them, not as one goes on.
function onDetails(d) {
  if (!d || !byId[d.id]) return;
  const was = details[d.id];
  details[d.id] = d;
  if (picked === d.id && $("drawer").classList.contains("open")) {
    drawTalk(d.id);
    if (!reduce && shown && (!was || was.prompt !== d.prompt)) $("talk").animate([{ opacity: 0 }, { opacity: 1 }], { duration: 200 });
  }
}
// The picked pane's log, newest first, a row for each line of it (note).
// The rows stay as it goes on: the same thing again changes only the time and
// count of its row, which glow a moment; something new comes in at the top as
// the rows under it slide down to make room. Drawn anew, as it is, for another
// pane and as the details open (logOf).
let logOf = null;
const clock = t => new Date(t).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", second: "2-digit" });
function logRow(e) {
  const li = el("li"), text = el("span", null, e.text);
  text.append(el("span", "count"));
  li.append(el("time"), el("b", e.dir, e.dir === "i" ? "in" : "out"), text);
  li.entry = e;
  return li;
}
// Writes the row's time and count as its line has them now; returns the
// parts whose text changed.
function fillRow(li) {
  const e = li.entry, time = li.firstChild, count = li.querySelector(".count"), changed = [];
  if (li.t !== e.t) {
    li.t = e.t; const s = clock(e.t);
    if (time.textContent !== s) { time.textContent = s; changed.push(time); }
  }
  const c = e.count > 1 ? " ×" + e.count : "";
  if (count.textContent !== c) { count.textContent = c; changed.push(count); }
  return changed;
}
// In the colour of its way, in or out, back to its own. Another glow under
// way gives way first: the colour it ends at is the part's own.
function glow(part, dir) {
  for (const a of part.getAnimations()) a.cancel();
  part.animate([{ color: dir === "i" ? "rgb(120,190,255)" : "rgb(61,220,132)" }, { color: getComputedStyle(part).color }], { duration: 700, easing: "ease-out" });
}
function drawLog(id) {
  const ul = $("log"), lines = (log[id] || []).slice(0, 14), again = logOf === id;
  logOf = id;
  if (!again) ul.textContent = "";
  const rows = new Map([...ul.children].filter(li => li.entry).map(li => [li.entry, li]));
  const ease = again && !reduce && shown;
  // Where the rows there are now were, for them to slide from as new ones come in above.
  const tops = ease && lines.some(e => !rows.has(e)) ? new Map([...rows.values()].map(li => [li, li.getBoundingClientRect().top])) : null;
  for (const li of [...ul.children]) if (li.entry ? !lines.includes(li.entry) : lines.length) li.remove();
  if (!lines.length) {
    if (!ul.children.length) ul.append(el("li", null, "Nothing has flowed in or out since the dashboard opened."));
    return;
  }
  const fresh = [];
  lines.forEach((e, i) => {
    let li = rows.get(e);
    if (!li) fresh.push(li = logRow(e));
    if (ul.children[i] !== li) ul.insertBefore(li, ul.children[i] || null);
    const changed = fillRow(li);
    if (ease && rows.has(e)) for (const part of changed) glow(part, e.dir);
  });
  if (!tops) return;
  for (const li of fresh) li.animate([{ opacity: 0, transform: "translateY(-6px)", background: "rgba(61,220,132,.12)" }, { opacity: 1, transform: "none", background: "transparent" }], { duration: 400, easing: EASE });
  for (const [li, top] of tops) {
    const d = li.isConnected ? top - li.getBoundingClientRect().top : 0;
    if (d) li.animate([{ transform: `translateY(${d}px)` }, { transform: "none" }], { duration: 400, easing: EASE });
  }
}
function drawFlow(id) {
  const svg = $("flow"); svg.textContent = ""; const now = Date.now(), h = (flowHist[id] || []).filter(e => now - e.t < 60000);
  const bins = 30, ins = new Array(bins).fill(0), outs = new Array(bins).fill(0);
  for (const e of h) { const b = Math.min(bins - 1, Math.floor((60000 - (now - e.t)) / 2000)); (e.dir === "i" ? ins : outs)[b]++; }
  const max = Math.max(1, ...ins, ...outs);
  for (let i = 0; i < bins; i++) {
    const x = i * 284 / bins + 1, w = 284 / bins - 2;
    const o = document.createElementNS(SVG, "rect"); o.setAttribute("x", x); o.setAttribute("width", w); o.setAttribute("y", 23 - outs[i] / max * 21); o.setAttribute("height", outs[i] / max * 21); o.setAttribute("fill", "rgba(61,220,132,.8)"); svg.append(o);
    const n = document.createElementNS(SVG, "rect"); n.setAttribute("x", x); n.setAttribute("width", w); n.setAttribute("y", 23); n.setAttribute("height", ins[i] / max * 21); n.setAttribute("fill", "rgba(120,190,255,.8)"); svg.append(n);
  }
}
let closing = null, tick = 0;
// How long the details take to come in and to go, and what is drawn with them
// (setCovered).
const DRAWER_IN = 280, DRAWER_OUT = 200;
// The open details' flow of the last minute drawn again each second, as it
// moves on; their log is drawn as a line is added to it (onEvent, onSent).
function keepDrawing() {
  const on = shown && !!picked && $("drawer").classList.contains("open");
  if (on && !tick) tick = setInterval(() => { if (picked) drawFlow(picked); }, 1000);
  else if (!on && tick) { clearInterval(tick); tick = 0; }
}
// The details of `id`: asked for of the app on the person's click (ev); from
// the app's own pick, they are already being read.
function openDrawer(id, ev) {
  const was = $("drawer").classList.contains("open") && !closing ? $("drawer").dataset.id : null; picked = id;
  $("drawer").dataset.id = id;
  for (const e of document.querySelectorAll(".n")) e.classList.toggle("picked", e.dataset.id === id);
  if (was !== id) { closePrompt(); if (ev) ask(ev, { do: "pick", id }); }
  setTimeout(placeQuick, 0);
  fillDrawer(id);
  const d = $("drawer");
  if (closing) { closing.cancel(); closing = null; }
  // What is drawn makes room for them as they come, the card picked brought
  // into sight with it; one picked while they are open, by itself.
  if (!covered) setCovered(d.offsetWidth, !was ? DRAWER_IN : 0);
  else if (was !== id) bringIntoView(id, !shown);
  if (!reduce && shown && !was) { d.classList.add("open"); d.animate([{ transform: "translateX(48px)", opacity: 0 }, { transform: "none", opacity: 1 }], { duration: DRAWER_IN, easing: EASE }); }
  else if (!reduce && shown && was !== id) {
    // Another thing picked while it is open: what it says changes in place.
    for (const p of [d.querySelector("header"), d.querySelector(".scroll")]) p.animate([{ opacity: 0, transform: "translateY(8px)" }, { opacity: 1, transform: "none" }], { duration: 260, easing: EASE });
  }
  d.classList.add("open");
  keepDrawing();
}
// Closed by the person (ev), the app is told. At once (atOnce) as the
// Dashboard opens, where it was not seen open: one still easing out, as the
// model let go of its pane just before, is cut short too.
function closeDrawer(ev, atOnce) {
  const d = $("drawer"); const had = !!picked; picked = null; for (const e of document.querySelectorAll(".n.picked")) e.classList.remove("picked");
  placeQuick(); closePrompt(); logOf = null;
  if (had && ev) ask(ev, { do: "unpick" });
  keepDrawing();
  if (!d.classList.contains("open")) return;
  if (atOnce) { if (closing) { closing.cancel(); closing = null; } d.classList.remove("open"); setCovered(0); return; }
  if (closing) return;
  if (reduce || !shown) { d.classList.remove("open"); setCovered(0); return; }
  setCovered(0, DRAWER_OUT);
  closing = d.animate([{ transform: "none", opacity: 1 }, { transform: "translateX(48px)", opacity: 0 }], { duration: DRAWER_OUT, easing: "ease-in" });
  closing.onfinish = () => { d.classList.remove("open"); closing = null; };
}
$("dx").onclick = ev => closeDrawer(ev);
$("go").onclick = ev => { if (picked) ask(ev, { do: "go", id: picked }); };
$("canvas").onclick = ev => closeDrawer(ev);
function toast(t) { const e = el("div", "toast", t); document.body.append(e); setTimeout(() => e.remove(), 1800); }

// ---- the menu ----
// A right click or a Control-click anywhere in the page opens the app's menu
// (DashboardView), never WebKit's, whose Reload, AutoFill and the rest are of
// no use here: over a pane's card, to go to it, as the details' button does;
// over text picked in the details, to copy it; in the prompt box, to cut, copy
// and paste. The app checks the card is one of the model's.
addEventListener("contextmenu", ev => {
  ev.preventDefault();
  const t = ev.target instanceof Element ? ev.target : null;
  const card = t && t.closest(".n");
  const id = card && card.dataset.id !== YOU.id ? card.dataset.id || "" : "";
  const field = t && t.closest("textarea");
  let selected = false;
  if (field) selected = field.selectionStart !== field.selectionEnd;
  else {
    // Only over what is picked, as WebKit's own menu has it.
    const s = getSelection();
    if (s.rangeCount && !s.isCollapsed && s.toString().trim())
      selected = [...s.getRangeAt(0).getClientRects()].some(r => ev.clientX >= r.left && ev.clientX <= r.right && ev.clientY >= r.top && ev.clientY <= r.bottom);
  }
  ask(ev, { do: "menu", id, editable: !!field, selected, x: ev.clientX, y: ev.clientY });
}, true);
// A Control-click is the Mac's right click: it opens the menu and nothing else.
// WebKit still sends its click once the page has kept its own menu away.
addEventListener("click", ev => { if (ev.ctrlKey) { ev.stopPropagation(); ev.preventDefault(); } }, true);

// ---- views ----
// The person goes to a view: the app is told, which selects a tab of its own
// window as the tab bar does.
function setView(ev, tab) {
  if (view === tab) return;
  view = tab; picked = null; closeDrawer(); draw();
  ask(ev, { do: "view", view: tab });
}
function goAll(ev) { setView(ev, "all"); }
function pickTab(ev, tab, id) {
  if (view !== tab) { view = tab; picked = null; closeDrawer(); draw(); ask(ev, { do: "view", view: tab }); }
  if (id) openDrawer(id, ev);
}
addEventListener("keydown", e => {
  if (e.key !== "Escape") return;
  if ($("qp")) { closePrompt(); return; }
  if ($("drawer").classList.contains("open")) closeDrawer(e);
  else if (view !== "all") goAll(e);
});
addEventListener("resize", () => setTimeout(() => { relayout(); wire(); }, 0));

// ---- from the app ----
function setShown(on) {
  if (on === shown) return;
  shown = on;
  // Out of sight nothing moves: no dots, no pulsing, no drawing each second.
  document.body.classList.toggle("asleep", !on);
  if (!on) { clearDots(); clearLinks(); animating++; if (document.querySelector("#groups .n[data-visit]")) redraw(); }
  else if (opened) setTimeout(wire, 0);
  keepDrawing();
}
// Opened in the view `tab` ("all" or a tab's id) with the pane `id` picked,
// its details shown, or none for "": the tab in front and the pane focused
// there, as the app opens it (Dashboard.setOpen), or the view and pane it
// showed, at a page loaded again (onPageLoaded); drawn so at once rather than
// eased over from the view it was left in. A pane or tab not in the model
// given just before is none, a tab all the work. Each view is as it was left:
// at its zoom, scrolled where it was, the cards where they were moved; and the
// prompt with what was typed in it, under its card wherever that is now, with
// the keyboard, while that card is in the view and is still the one picked.
// The model has let go of a pane gone meanwhile, its details and prompt with
// it (setModel).
function onOpen(tab, id) {
  clearDots();
  if (!opened) { opened = true; view = "all"; }
  if (id && byId[id]) tab = byId[id].tab; else id = null;
  if (tab !== "all" && !tabById[tab]) tab = "all";
  // The pane still picked in another view keeps its details, and so its
  // prompt: closing them would close the prompt, and opening them again
  // from closed would too (openDrawer).
  if (view !== tab) { view = tab; if (!id || id !== picked) { picked = null; closeDrawer(null, true); } }
  else if (!id) closeDrawer(null, true);
  if (shownView !== view) {
    leave(shownView); shownView = view;
    // Details kept open from the view left: this one laid out as they find
    // it, not as they found that one (setCovered).
    const kept = covered; covered = narrowed = 0;
    render(); arrive();
    if (kept) setCovered(kept, 0);
  }
  // its card in sight also where its details stayed open (above)
  if (id) { openDrawer(id); bringIntoView(id, true); }
  const p = $("qp"), card = p && shownCard(p.dataset.id);
  if (card) { placePrompt(p, card); p.querySelector("textarea").focus(); }
  else closePrompt();
  swing(true);
}
// The canvas comes in as the Dashboard opens, and goes as it closes, kept gone
// until it opens again, while the app fades the whole page in and out over the
// tabs; a toggle midway turns back from where it is. In sight or not yet: the
// app tells the page it is open before it tells it it is shown.
const SHUT = { opacity: 0, transform: "scale(.985)" }, OPEN = { opacity: 1, transform: "none" };
let door = null;
function swing(open) {
  const c = $("canvas"), now = door && getComputedStyle(c);
  const from = now ? { opacity: now.opacity, transform: now.transform } : open ? SHUT : OPEN;
  if (door) door.cancel();
  door = null;
  const far = Math.abs((open ? 1 : 0) - from.opacity);
  if (reduce || !far) return;
  const d = door = c.animate([from, open ? OPEN : SHUT], { duration: (open ? 260 : 200) * far, easing: EASE, fill: "forwards" });
  if (open) d.onfinish = () => { if (door === d) { d.cancel(); door = null; } };
}
// A view chosen in the app, as in its tab bar or sidebar; with a pane to pick.
function onView(tab, id) {
  if (tab !== "all" && !tabById[tab]) return;
  if (view !== tab) { view = tab; picked = null; closeDrawer(); draw(); }
  if (id && byId[id]) openDrawer(id);
}
window.dashboard = msg => {
  if (!msg || typeof msg !== "object") return;
  if ("shown" in msg) setShown(!!msg.shown);
  if (msg.model) setModel(msg.model);
  if (msg.open === true) onOpen(String(msg.view), msg.pick ? String(msg.pick) : null);
  else if (msg.open === false) swing(false);
  if (opened && msg.view && msg.open !== true) onView(String(msg.view));
  if (opened && msg.pick && msg.open !== true && byId[msg.pick]) onView(byId[msg.pick].tab, String(msg.pick));
  if (Array.isArray(msg.events)) for (const e of msg.events) onEvent(e);
  if (Array.isArray(msg.links)) for (const l of msg.links) onLink(l);
  if (msg.details) onDetails(msg.details);
  if (msg.git) onGit(msg.git);
  if (msg.sent) onSent(msg.sent);
  if (opened && msg.zoom === "fit") fit();
  else if (opened && (msg.zoom === "in" || msg.zoom === "out")) zoomStep(msg.zoom === "in" ? 1 : -1);
};
})();
