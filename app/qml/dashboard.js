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
  TABS = tabs.filter(t => t && t.id).map(t => ({ id: String(t.id), name: String(t.name || ""), win: t.win | 0, edge: t.edge }));
  tabById = Object.fromEntries(TABS.map(t => [t.id, t]));
  const nodes = (Array.isArray(m.nodes) ? m.nodes : []).filter(n => n && n.id && n.id !== "you" && tabById[n.tab] && KINDS[n.kind]);
  const wereNew = N.filter(n => n.isNew).map(n => n.id);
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
  for (const v of Object.keys(linesFound)) if (v !== "all" && !tabById[v]) delete linesFound[v];
  came = came.filter(v => tabById[v]);
  // One opened somewhere, on a remote client too, stands out no more.
  for (const id of fresh) if (!byId[id] || wereNew.includes(id) && !byId[id].isNew) fresh.delete(id);
  if (view !== "all" && !tabById[view]) { view = "all"; came = []; picked = null; closeDrawer(); }
  if (picked && !byId[picked]) closeDrawer();
  if ($("qp")) gatePrompt($("qp"));
  const was = structure;
  structure = JSON.stringify([TABS.map(t => [t.id, t.win]), N.map(n => [n.id, n.tab, n.kind, n.up, n.place, !!n.orchestrator])]);
  if (!opened) return;
  if (structure !== was) morph();
  else patch();
}

// ---- in and out, as noted while the Dashboard is open ----
const log = {}, flowHist = {};
const IN_TEXT = { typed: "A line typed", keys: "Typing", prompt: "Prompt sent" };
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
// The tabs' views left by a click on a pane of another tab (pickTab), the last
// one the way back from the view it led to (drawCrumb).
let came = [];
// The panes the person made while the Dashboard was open, each standing out
// until it is clicked (onFresh).
const fresh = new Set();
// The cards whose panes the Dashboard's windows show, as the app tells it: marked
// so, their buttons lit, whichever is picked.
let windowed = [];

// ---- layout: each tab's cards as its panes are, whoever opened it above ----
const SIZE = { ai: [200, 74], shell: [160, 52], web: [156, 64], editor: [132, 62], sim: [92, 128], you: [80, 36] };
const SMALL = { ai: [164, 54], shell: [130, 44], web: [140, 52], editor: [120, 52], sim: [84, 96], you: [80, 36] };
const STATE_TEXT = { working: "Working", waiting: "Needs you", quiet: "Quiet", done: "Done" };
function nodeEl(n, small, away) {
  const st = stateOf(n);
  const b = el("button", "n " + n.kind + " " + st + (away ? " away" : "") + (picked === n.id ? " picked" : "") + (fresh.has(n.id) ? " fresh" : "") + (windowed.includes(n.id) ? " windowed" : ""));
  b.dataset.id = n.id;
  // What it was drawn from, to tell whether it must be drawn again (patch).
  b.sig = JSON.stringify(n);
  if (small) b.dataset.small = "1";
  if (away) b.dataset.away = away;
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
  if (n.orchestrator) b.append(el("span", "role", "Orchestrator"));
  if (n.badge) b.append(el("span", "badge", String(n.badge)));
  if (n.isNew) { b.classList.add("new"); b.append(el("span", "newpill", "New")); }
  b.setAttribute("aria-label", n.name + ", " + (n.isNew ? "new, " : "") + (n.badge ? n.badge + " unread, " : "") + (n.orchestrator ? "Orchestrator, " : "") + (n.tool || n.kind) + ", " + stateText);
  paint(b, n);
  if (n.kind !== "you") b.onclick = ev => {
    ev.stopPropagation();
    // A pane in another tab, at the edge of this one's: that tab, with it; but
    // who opened this one, over it, is picked here, Back leading out of it.
    if (away && away !== "up") { noLongerFresh(n.id); pickTab(ev, n.tab, n.id); }
    else pick(ev, n.id);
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
// The group of the tab in front, edged as the app says (Dashboard.qml _markFront).
function edge(g) {
  const e = (tabById[g.dataset.tab] || {}).edge, on = !!e && HEX.test(e.color) && e.width >= 1 && e.width <= 4;
  g.classList.toggle("front", on);
  if (on) { g.style.setProperty("--edge", e.color); g.style.setProperty("--edge-more", e.width - 1 + "px"); }
}
// Lays out the cards of `tab` in `box`, each in its pane's place (Dashboard.qml:
// place): the rows and columns are as high and wide as the cards in them ask
// for, and each card is in the middle of its own. The tab's Orchestrator, which
// has none, is alone in a row above them.
function layoutCards(box, tab, small) {
  const cards = N.filter(n => n.tab === tab), below = cards.some(n => n.orchestrator) ? 1 : 0;
  let lead = null, right = 2;
  for (const n of cards) {
    const e = nodeEl(n, small), p = n.place; box.append(e);
    if (n.orchestrator) lead = e;
    if (Array.isArray(p) && p.length === 4 && p.every(Number.isInteger)) { e.style.gridArea = [p[2] + below, p[0], p[3] + below, p[1]].join(" / "); right = Math.max(right, p[1]); }
  }
  if (lead) lead.style.gridArea = "1 / 1 / 2 / " + right;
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
  const fading = picture.querySelectorAll(".n[data-away=visit]");
  $("content").querySelectorAll(".n[data-away=visit]").forEach((e, i) => { fading[i].style.filter = getComputedStyle(e).filter; });
  picture.style.left = contentLeft - canvas.scrollLeft + "px"; picture.style.top = padY - canvas.scrollTop + "px";
  const cr = canvas.getBoundingClientRect(), dr = dash.getBoundingClientRect();
  const layer = el("div"); layer.style.cssText = `position:absolute;left:${cr.left - dr.left}px;top:${cr.top - dr.top}px;width:${cr.width}px;height:${cr.height}px;overflow:hidden;pointer-events:none;z-index:0`;
  const ghost = el("div"); ghost.style.cssText = "position:absolute;inset:0";
  ghost.append(picture); layer.append(ghost); dash.append(layer);
  return { layer, ghost, picture };
}
// A card drawn at `b` moves from `a`, where it was, growing or shrinking on
// the way: in the drawing's own units, which the zoom scales.
function moveFrom(e, a, b, ms = MOVE) {
  e.animate([{ transformOrigin: "0 0", transform: `translate(${(a.left - b.left) / zoom}px,${(a.top - b.top) / zoom}px) scale(${a.width / b.width},${a.height / b.height})` }, { transformOrigin: "0 0", transform: "none" }], { duration: ms, easing: EASE, id: "move" });
}
// The same for what is laid out anew while it may still be moving: from its
// place `a` to its new one `b`, both at rest (atRest), on top of that move.
function shiftFrom(e, a, b, ms) {
  e.animate([{ transformOrigin: "0 0", translate: `${(a.left - b.left) / zoom}px ${(a.top - b.top) / zoom}px`, scale: `${a.width / b.width} ${a.height / b.height}` }, { transformOrigin: "0 0", translate: "0px 0px", scale: "1 1" }], { duration: ms, easing: EASE, composite: "add", id: "move" });
}
// What `f` measures is where the cards and groups are once they have moved: each
// move is at its end meanwhile, and goes on from where it was.
function atRest(f) {
  const moves = [...document.querySelectorAll("#groups .n,#groups .group")].flatMap(e => e.getAnimations()).filter(m => m.id === "move").map(m => [m, m.currentTime]);
  for (const [m] of moves) m.currentTime = m.effect.getComputedTiming().endTime;
  const r = f();
  for (const [m, t] of moves) m.currentTime = t;
  return r;
}
// A card that was not there comes in once what stays is on its way.
function comeIn(e, side) { e.animate([{ opacity: 0, transform: `translate(${side * 60}px,${side ? 0 : 14}px) scale(.96)` }, { opacity: 1, transform: "none" }], { duration: 380, delay: MOVE * .45, easing: EASE, fill: "backwards", id: "move" }); }
// The paths follow the cards as they move; nothing is drawn again meanwhile.
function followMoves(ms = MOVE) {
  const id = ++animating;
  movingUntil = Math.max(movingUntil, performance.now() + ms + 80);
  (function follow() { wire(); if (id === animating && shown && performance.now() < movingUntil) requestAnimationFrame(follow); else wire(); })();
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
  render();
  if (p && byId[p]) openDrawer(p);
  settle();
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
  for (const c of picture.querySelectorAll("circle,.qbtn,path.link,.use")) c.remove();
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
  render(); arrive(); settle();
  const kinds = from === "all" ? "in" : view === "all" ? "out" : "across";
  const order = t => TABS.findIndex(x => x.id === t);
  const side = kinds === "across" ? (order(view) > order(from) ? 1 : -1) : 0;
  const shared = new Set();
  for (const e of document.querySelectorAll("#groups .n")) {
    const a = first[e.dataset.id]; if (!a || shared.has(e.dataset.id)) { comeIn(e, side); continue; }
    shared.add(e.dataset.id);
    moveFrom(e, a, e.getBoundingClientRect());
  }
  for (const w of wires) if (!shared.has(w.n.id) || !shared.has(w.n.up)) w.p.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 380, delay: MOVE * .45, easing: EASE, fill: "backwards" });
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
  crumb.append(all);
  const last = tabById[came[came.length - 1]];
  nameBack();
  if (last) {
    const back = el("button"); back.append("‹", el("span", null, last.name)); back.title = "Back to " + last.name;
    back.onclick = goBack;
    crumb.append(back);
  }
  const t = tabById[view];
  crumb.append(el("span", null, t.name + (windows() > 1 ? " · window " + t.win : "")));
}
function drawCounts() {
  const counts = $("counts"); counts.textContent = "";
  const scope = N.filter(n => (n.kind === "ai" || n.kind === "shell") && (view === "all" || n.tab === view));
  for (const [s, word, c] of [["working", "working", "work"], ["waiting", "need you", "wait"], ["quiet", "quiet", "quiet"]]) {
    const k = scope.filter(n => stateOf(n) === s).length; const e = el("span", "k", k + " " + (s === "waiting" && k === 1 ? "needs you" : word)); e.style.setProperty("--c", "var(--" + c + ")"); counts.append(e);
  }
}
// Over all the work, the AI tools in use, as the app tells them: how many
// sessions each has, and how much of its plan is used, where that is known.
// Whether the room under them changed is returned.
let ais = [];
function drawPlans() {
  const box = $("plans"), high = box.offsetHeight; box.textContent = "";
  box.hidden = view !== "all" || !ais.length;
  if (!box.hidden) for (const ai of ais) {
    const p = el("div", "plan"); p.append(el("b", null, ai.name), el("span", null, ai.sessions + (ai.sessions === 1 ? " session" : " sessions")));
    for (const l of liveLimits(ai.limits)) {
      const s = limitBar(l);
      s.title = Math.round(l.used) + "% of the " + spanName(l) + " used. The " + spanName(l) + " resets " + resetTime(l) + ".";
      p.append(s);
    }
    box.append(p);
  }
  return box.offsetHeight !== high;
}
function onAis(list) {
  ais = list;
  if (opened && drawPlans()) { relayout(); setTimeout(wire, 0); }
}
function render() {
  const g = $("groups"); g.textContent = "";
  $("wires").textContent = ""; wires = []; dots = [];
  zoom = zooms[view] || 1;
  drawCrumb(); drawCounts(); drawPlans();
  const several = windows() > 1;
  if (!TABS.length) g.append(el("div", "empty", "No tab is open."));
  else if (view === "all") {
    for (const t of TABS) {
      const grp = el("div", "group"); grp.dataset.tab = t.id; edge(grp);
      const h = el("h3"); const ps = N.filter(n => n.tab === t.id);
      h.append(el("b", null, t.name), el("span", null, ps.length + (ps.length === 1 ? " pane" : " panes") + (several ? " · window " + t.win : "")));
      grp.append(h);
      const tree = el("div", "tree"); grp.append(tree); g.append(grp); layoutCards(tree, t.id, true);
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
    for (const u of ups.length ? ups : ["you"]) top.append(nodeEl(byId[u], false, u !== "you" && "up"));
    // the way back over them, as in the header
    const back = el("button", "back", "‹ Back"); back.onclick = ev => { ev.stopPropagation(); goBack(ev); };
    const head = el("div", "head"); head.append(back, top);
    wrap.append(head); grp.append(wrap); g.append(grp); nameBack();
    wrap.append(tree); layoutCards(tree, view, false);
    if (outs.length) { const bot = el("div"); bot.style.cssText = "position:relative;display:flex;gap:20px;justify-content:center"; for (const o of outs) bot.append(nodeEl(o, false, "out")); wrap.append(bot); }
    // and the panes of other tabs one of its panes acted on lately, or heard
    // from, for as long as that lasts (visitors): under all of it, so that
    // nothing drawn above moves as they come and go
    const vis = visitors(new Set([...wrap.querySelectorAll(".n")].map(e => e.dataset.id)));
    if (vis.length) { const foot = el("div"); foot.style.cssText = "position:relative;display:flex;gap:20px;justify-content:center"; for (const v of vis) foot.append(nodeEl(v, false, "visit")); wrap.append(foot); }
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
  return Math.max(...[...wrap.children].map(row => row.className === "head" ? row.lastElementChild : row).map(row => row.classList.contains("tree") ? row.offsetWidth + 2 * parseFloat(getComputedStyle(row).marginLeft) : across(row)));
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
  document.querySelectorAll("#groups .group[data-tab]").forEach(edge);
  for (const h of document.querySelectorAll("#groups .group[data-tab]>h3 b")) {
    const name = tabName(h.closest(".group").dataset.tab);
    if (h.textContent !== name) { h.textContent = name; fitHeading(h.closest(".group")); renamed = true; }
  }
  if (renamed) relayout();
  let pickedChanged = false;
  for (const old of document.querySelectorAll("#groups .n")) {
    const n = byId[old.dataset.id]; if (!n || n === YOU || old.sig === JSON.stringify(n)) continue;
    if (n.id === picked) pickedChanged = true;
    const card = nodeEl(n, !!old.dataset.small, old.dataset.away);
    card.style.cssText = old.style.cssText;
    unpaint(card); paint(card, n);
    const focused = document.activeElement === old;
    const height = old.offsetHeight;
    old.replaceWith(card);
    if (focused) card.focus();
    if (card.offsetHeight !== height) { redraw(); return; }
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
// Where the person dragged each thing, per view; the dashboard keeps it: a
// tab's box by how far from where it is laid out, a card by its place in its
// tab's box, so that it stays there as the cards laid out around it change.
const moved = {};
const key = e => view + "|" + (e.dataset.id ? e.dataset.id + "@" + byId[e.dataset.id].tab : "g:" + e.dataset.tab);
// What `moved` is told from: where a card is laid out, by the top middle of
// its box; nothing for a box.
function homeOf(e) {
  if (!e.dataset.id) return { x: 0, y: 0 };
  const g = e.closest(".group"); let x = (e.offsetWidth - g.offsetWidth) / 2, y = 0;
  for (let p = e; p !== g; p = p.offsetParent) { x += p.offsetLeft; y += p.offsetTop; }
  return { x, y };
}
function putAt(e, m, home) { e.style.translate = m ? m.x - home.x + "px " + (m.y - home.y) + "px" : ""; }
function applyMoved() { for (const e of document.querySelectorAll("#groups .n,#groups .group")) { const m = moved[key(e)]; putAt(e, m, m && homeOf(e)); } }
let drag = null, justDragged = false;
$("canvas").addEventListener("pointerdown", ev => {
  if (ev.button !== 0) return;
  cancelAnimationFrame(panning); panning = 0;
  if (ev.target.closest(".qbtn")) return;
  const t = ev.target.closest(".n") || (ev.target.closest(".group>h3") && ev.target.closest(".group"));
  const c = $("canvas");
  if (t && !t.classList.contains("you")) { const home = homeOf(t), m = moved[key(t)] || home; drag = { t, home, sx: ev.clientX, sy: ev.clientY, ox: m.x, oy: m.y, on: false }; }
  else if (!t) drag = { pan: true, sx: ev.clientX, sy: ev.clientY, ox: c.scrollLeft, oy: c.scrollTop, on: false };
});
addEventListener("pointermove", ev => {
  if (!drag) return; const dx = ev.clientX - drag.sx, dy = ev.clientY - drag.sy;
  if (!drag.on && Math.hypot(dx, dy) < 5) return;
  if (!drag.on) { drag.on = true; if (drag.pan) $("canvas").classList.add("panning"); else drag.t.classList.add("dragging"); }
  if (drag.pan) { $("canvas").scrollLeft = drag.ox - dx; $("canvas").scrollTop = drag.oy - dy; return; }
  putAt(drag.t, moved[key(drag.t)] = { x: drag.ox + dx / zoom, y: drag.oy + dy / zoom }, drag.home); wire();
});
function endDrag() {
  if (!drag) return; justDragged = drag.on; $("canvas").classList.remove("panning"); if (drag.t) drag.t.classList.remove("dragging");
  if (drag.on && drag.t) { measure(); place(); drag.over = true; wire(); }
  drag = null;
  setTimeout(() => justDragged = false, 0);
  if (patchLater) { patchLater = false; redraw(); }
}
addEventListener("pointerup", endDrag); addEventListener("pointercancel", endDrag);
// A drag ends in a click: it opens nothing.
$("canvas").addEventListener("click", ev => { if (justDragged) { ev.stopPropagation(); ev.preventDefault(); } }, true);
$("reset").onclick = () => { for (const k of Object.keys(moved)) if (k.startsWith(view + "|")) delete moved[k]; delete linesFound[view]; applyMoved(); measure(); place(); wire(); };

// ---- zoom ----
// Each view keeps its zoom while the page lives; one never zoomed is drawn at
// 100%, the size the cards are made for. What is drawn is laid out at 100%
// (content) and scaled; the room it is in is as big as it is at that scale,
// so the canvas scrolls over all of it, and past it on every side (padX, padY),
// so that it can be moved about however little of it there is.
const STEPS = [.5, .67, .75, .8, .9, 1, 1.1, 1.25, 1.5, 1.75, 2];
const MIN = STEPS[0], MAX = STEPS[STEPS.length - 1];
const zooms = {};
let zoom = 1, zooming = 0, aim = 1, contentLeft = 0, roomW = 0, padX = 0, padY = 0;
const PAD = .6;   // of the canvas's own width and height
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
  const c = $("canvas"), x = c.scrollLeft - padX, y = c.scrollTop - padY;
  padX = Math.round(c.clientWidth * PAD); padY = Math.round(c.clientHeight * PAD);
  const full = c.clientWidth, cw = full - narrowed, { laid, w, h } = extent;
  // In the middle while narrower than the window; further left only as far as
  // what was dragged out to the right needs to be seen.
  contentLeft = padX + Math.max(0, Math.min((cw - laid * zoom) / 2, cw - w * zoom));
  const content = $("content"); content.style.left = contentLeft + "px"; content.style.top = padY + "px"; content.style.transform = `scale(${zoom})`;
  const reach = contentLeft - padX + w * zoom;
  roomW = Math.max(full, reach + (reach > full - covered ? covered : 0));
  $("room").style.width = roomW + 2 * padX + "px"; $("room").style.height = Math.max(c.clientHeight, h * zoom) + 2 * padY + "px";
  // What was in sight stays there as the window's size changes the pads.
  c.scrollLeft = x + padX; c.scrollTop = y + padY;
  const pct = Math.round(zoom * 100) + "%";
  // Its text node changed in place, and only when it differs: a zoom's frames
  // come here, and the node under the mouse replaced between a press and its
  // release loses the click.
  const now = $("zpct").firstChild;
  if (now.data !== pct) now.data = pct;
  $("zpct").setAttribute("aria-label", "Zoom to 100%, now " + pct);
  $("zout").disabled = zoom <= MIN; $("zin").disabled = zoom >= MAX;
}
// To `z`, the point (px, py) of the canvas staying where it is.
function zoomTo(z, px, py) {
  const c = $("canvas"), lx = (c.scrollLeft + px - contentLeft) / zoom, ly = (c.scrollTop + py - padY) / zoom;
  zoom = zooms[view] = Math.min(MAX, Math.max(MIN, z)); place();
  c.scrollLeft = lx * zoom + contentLeft - px; c.scrollTop = ly * zoom + padY - py;
}
// From the keys, the buttons and fit: about the middle of the canvas, in a
// short move, or at once with Reduce Motion; with `middle`, what is drawn
// comes to the middle of what the details leave of it on the way.
function zoomFrom(z, middle) {
  cancelAnimationFrame(zooming); zooming = 0;
  const c = $("canvas"), px = (c.clientWidth - covered) / 2, py = c.clientHeight / 2, from = zoom, v = view;
  aim = Math.min(MAX, Math.max(MIN, z));
  const to = (z, e) => {
    zoomTo(z, px, py); if (!middle) return;
    c.scrollLeft += (contentLeft + extent.w * zoom / 2 - px - c.scrollLeft) * e; c.scrollTop += (padY + extent.h * zoom / 2 - py - c.scrollTop) * e;
  };
  if (reduce || !shown) { to(aim, 1); return; }
  const start = performance.now();
  (function step(now) {
    if (view !== v) { zooming = 0; return; }
    const t = Math.min(1, (now - start) / 180);
    to(t < 1 ? from + (aim - from) * (1 - (1 - t) ** 3) : aim, t);
    zooming = t < 1 ? requestAnimationFrame(step) : 0;
  })(start);
}
// The next step in or out, from where a move under way goes.
function zoomStep(d) {
  const from = zooming ? aim : zoom;
  const z = d > 0 ? STEPS.find(s => s > from + .005) : STEPS.findLast(s => s < from - .005);
  if (z) zoomFrom(z);
}
// All of it in the window, in its middle: never past 100%, never under the
// smallest zoom.
function fit() { const c = $("canvas"); zoomFrom(Math.min(1, (c.clientWidth - covered) / extent.w, c.clientHeight / extent.h), true); }
// A view comes in at its top, with its middle in the middle of the window.
function home() { const c = $("canvas"); c.scrollTop = padY; c.scrollLeft = padX + (roomW - c.clientWidth) / 2; }
// Where each view was left, by view, when the person moved it from its home
// (pan, zoom, scroll). One not moved from there, or not seen yet, comes in at
// its home, which is where the window, as wide as it is then, puts it.
const scrolls = {};
function leave(v) {
  if (v !== "all" && !tabById[v]) return;
  const c = $("canvas"), at = { x: c.scrollLeft - padX, y: c.scrollTop - padY };
  if (Math.abs(at.x - (roomW - c.clientWidth) / 2) <= 1 && Math.abs(at.y) <= 1) delete scrolls[v];
  else scrolls[v] = at;
}
function arrive() {
  const at = scrolls[view], c = $("canvas");
  if (!at) { home(); return; }
  c.scrollLeft = padX + at.x; c.scrollTop = padY + at.y;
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
  // the header's counts and buttons, and the plans, clear of them
  const head = document.querySelector("body>header");
  head.style.transition = ms && !reduce && shown ? `padding-right ${ms}ms ${EASE}` : "";
  head.style.paddingRight = px ? px + parseFloat(getComputedStyle(head).paddingLeft) + "px" : "";
  $("plans").style.paddingRight = head.style.paddingRight;
  if (!opened || shownView !== view) return;
  const moving = pieces(), places = () => atRest(() => moving.map(e => e.getBoundingClientRect())), first = ms && !reduce && shown ? places() : null;
  atRest(() => {
    // not panned past what is drawn before: nor after
    const c = $("canvas"), most = () => roomW - c.clientWidth, x = c.scrollLeft - padX, within = x >= -1 && x <= most() + 1;
    relayout();
    if (within) c.scrollLeft = padX + Math.min(x, most());
    if (picked) bringIntoView(picked, true);
  });
  if (!first) { wire(); return; }
  settle();
  const last = places();
  moving.forEach((e, i) => { const a = first[i], b = last[i]; if (Math.abs(a.left - b.left) + Math.abs(a.top - b.top) >= 1) shiftFrom(e, a, b, ms); });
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
$("zpct").onclick = () => zoomFrom(1);
// A pinch on the trackpad, told by the app (DashboardView::takesPinch) whatever
// has the keyboard, and Control with the scroll wheel: about the pointer, as
// it goes.
const canvasPoint = e => { const r = $("canvas").getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top]; };
function onPinch(p) {
  const e = document.elementFromPoint(p.x, p.y); if (!e || !e.closest("#canvas,.qbtn")) return;
  cancelAnimationFrame(zooming); zooming = 0;
  zoomTo(zoom * (1 + p.by), ...canvasPoint({ clientX: p.x, clientY: p.y }));
}
$("canvas").addEventListener("wheel", e => {
  if (!e.ctrlKey) return;
  e.preventDefault(); cancelAnimationFrame(zooming); zooming = 0;
  zoomTo(zoom * Math.exp(-Math.max(-25, Math.min(25, e.deltaY)) / 100), ...canvasPoint(e));
}, { passive: false });

// ---- paths between what is drawn ----
let wires = [];
// What was found for each view's paths, kept as it is left: its lines are the
// same ones when it is drawn again.
const linesFound = {};
function foundOf(what) { const v = linesFound[shownView] = linesFound[shownView] || { hung: {}, links: {}, uses: {} }; return v[what]; }
// Where the cards are to be once they have moved (settle), while they do.
let goal = null, goalAreas = null;
function onTheWay() { return !!goal && performance.now() < movingUntil && !(drag && drag.on); }
function placesOf(boxes) { return onTheWay() ? { ...boxes, ...goal } : boxes; }
// The paths found for where the cards are drawn, before they are moved there
// from where they were (moveFrom): they go along with them (carried).
function settle() { const until = movingUntil; movingUntil = 0; goal = null; atRest(() => { wire(); goalAreas = areaBoxes(); goal = cardBoxes(); }); movingUntil = until; }
// What is drawn as the window shows it, and the scale it is shown at: its zoom,
// times the canvas's own as it comes in (swing), which the paths and the
// cards' buttons (placeQuick), drawn inside it in its own units, are put where
// the cards are by.
function drawnBox() { const c = $("content"), b = c.getBoundingClientRect(); return { b, k: b.width / c.offsetWidth || zoom }; }
// Where each card is drawn, by its pane's id: { x0, y0, x1, y1 }, in the
// drawing's own units.
function cardBoxes() {
  const { b, k } = drawnBox(), boxes = {};
  for (const e of document.querySelectorAll("#groups .n")) {
    if (boxes[e.dataset.id]) continue;
    const r = e.getBoundingClientRect();
    boxes[e.dataset.id] = { x0: (r.left - b.left) / k, y0: (r.top - b.top) / k, x1: (r.right - b.left) / k, y1: (r.bottom - b.top) / k };
  }
  return boxes;
}
// Where each tab's group is drawn, and the names over the groups, by "tab:" and
// the tab's id, or "name:" and a number: as cardBoxes, `tab` with a group's.
function areaBoxes() {
  if (onTheWay()) return goalAreas;
  const { b, k } = drawnBox(), areas = {};
  const put = (key, e, tab) => {
    const r = e.getBoundingClientRect(), at = (v, from) => Math.round((v - from) / k);
    areas[key] = { x0: at(r.left, b.left), y0: at(r.top, b.top), x1: at(r.right, b.left), y1: at(r.bottom, b.top), tab };
  };
  for (const g of document.querySelectorAll("#groups .group[data-tab]")) put("tab:" + g.dataset.tab, g, g.dataset.tab);
  document.querySelectorAll("#groups .group[data-tab]>h3>*").forEach((h, i) => put("name:" + i, h));
  return areas;
}
// The paths of `ways` ({ key, from, to, own }: two of `boxes`, and whose path it
// is) as the corners of straight lines, by key: each from the middle of a side
// of one card to the middle of a side of the other, in the gaps between the
// cards, and around the groups of the tabs neither is in, and the names over
// the groups (areaBoxes). Those of one owner run together as far as they go
// the same way; those of two keep to lanes of their own and cross as seldom as
// they can. They are found one after another, the shortest first, each with
// those before it in the way, then all of them once more with all the others
// in it.
// LANES: how far a line runs from the cards beside it, the first best and as
// close as costs nothing; ASIDE: the same for a group, the first the middle
// between two (.groups' gap); CLEAR: how close to a card it counts as over it.
// The rest is what a thing counts for, in length: a turn; leaving or reaching a
// card at its side, not at its top or bottom; crossing another's path; each
// pixel along one, over a card, through another tab's group, over a name, and
// close to a card or along a group's edge, as much as that right beside it and
// less the farther off (nearness).
const LANES = [18, 12, 25, 8], ASIDE = [24, 16, 32, 9], CLEAR = 4;
const COST = { turn: 24, side: 40, close: 2, cross: 90, along: 12, over: 60, through: 8, name: 30, edge: 3, shared: .55 };
const nearness = (near, free) => Math.max(0, 1 - near / free) ** 2;
// `fixed`, the corners of lines drawn already, are in the way of them all.
// `last` is what it found before: a line whose two cards went the same way
// since goes with them as it was, unless a card that went another way is on it
// now, and only the others are found again. While something is dragged that is
// done once a frame, each time from the lines as the drag found them, and what
// it is let go over stays (endDrag).
function routes(ways, drawn, last, fixed = []) {
  const areas = areaBoxes(), tabs = w => [w.from, w.to].map(id => byId[id] && byId[id].tab);
  const asked = JSON.stringify(ways), dragging = !!drag && drag.on, kept = last.asked === asked ? keptOf(ways, drawn, areas, tabs, last, fixed) : {};
  const rest = ways.filter(w => !kept[w.key]);
  if (!rest.length) return last.lines = kept;
  const boxes = {}; for (const id in drawn) { const c = drawn[id]; boxes[id] = { x0: Math.round(c.x0), y0: Math.round(c.y0), x1: Math.round(c.x1), y1: Math.round(c.y1) }; }
  const grid = gridOf(Object.values(boxes), LANES, fixed.concat(Object.values(kept)), Object.values(areas)), found = {}, stay = fixed.map(f => crossingsOf(grid, f));
  for (const key in kept) found[key] = crossingsOf(grid, kept[key]);
  const far = w => { const a = boxes[w.from], b = boxes[w.to]; return Math.abs(a.x0 + a.x1 - b.x0 - b.x1) + Math.abs(a.y0 + a.y1 - b.y0 - b.y1); };
  const order = [...rest].sort((v, w) => far(v) - far(w));
  for (let pass = 0; pass < (dragging ? 1 : 2); pass++) for (const w of order) {
    for (const f of stay) mark(grid, f, 2);
    for (const o of ways) if (o !== w && found[o.key]) mark(grid, found[o.key], o.own === w.own ? 1 : 2);
    const path = way(grid, boxes[w.from], boxes[w.to], tabs(w));
    for (const o of ways) if (found[o.key]) mark(grid, found[o.key], 0);
    found[w.key] = path;
  }
  const lines = Object.fromEntries(ways.map(w => [w.key, kept[w.key] || cornersOf(grid, found[w.key])]));
  if (!dragging || drag.over || last.asked !== asked) Object.assign(last, { asked, drawn, areas, fixed, found: lines });
  return last.lines = lines;
}
// The lines of `last` that stay as they were, by key, each where its two cards
// went: [x, y] in whole pixels, a pixel more or less being the same.
function keptOf(ways, drawn, areas, tabs, last, fixed) {
  const near = (p, q) => !!p && !!q && Math.abs(p[0] - q[0]) <= 1 && Math.abs(p[1] - q[1]) <= 1;
  const went = (now, was) => {
    if (now.length !== was.length) return null;
    const by = now.map((p, i) => [Math.round(p[0] - was[i][0]), Math.round(p[1] - was[i][1])]);
    return by.every(d => near(d, by[0])) ? by[0] : null;
  };
  const ends = c => [[c.x0, c.y0], [c.x1, c.y1]], by = {}, kept = {};
  for (const id in drawn) by[id] = last.drawn[id] ? went(ends(drawn[id]), ends(last.drawn[id])) : null;
  for (const id in areas) by[id] = last.areas[id] ? went(ends(areas[id]), ends(last.areas[id])) : null;
  const lanes = fixed.length === last.fixed.length ? fixed.map((f, i) => went(f, last.fixed[i])) : [null];
  for (const w of ways) {
    const d = by[w.from]; if (!near(d, by[w.to]) || !lanes.every(l => near(l, d))) continue;
    const line = last.found[w.key].map(p => [p[0] + d[0], p[1] + d[1]]);
    const on = c => line.some((q, i) => i && Math.min(q[0], line[i - 1][0]) < c.x1 + CLEAR && Math.max(q[0], line[i - 1][0]) > c.x0 - CLEAR
      && Math.min(q[1], line[i - 1][1]) < c.y1 + CLEAR && Math.max(q[1], line[i - 1][1]) > c.y0 - CLEAR);
    if (!Object.keys(drawn).some(id => !near(by[id], d) && on(drawn[id]))
        && !Object.keys(areas).some(id => !(areas[id].tab && tabs(w).includes(areas[id].tab)) && !near(by[id], d) && on(areas[id]))) kept[w.key] = line;
  }
  return kept;
}
// `line`, found between two cards where they go, `from` and `to`, as it is
// while they are on their way, at `a` and `b`: its ends on them, each stretch
// between as much nearer to where one is than the other as it is along it, so
// that it keeps its corners, and is `line` once they are there. Both gone as
// far, all of it goes as they do.
function carried(line, from, to, a, b) {
  if (line.length < 2) return line;
  const by = [a.x0 - from.x0, a.y0 - from.y0], off = (c, was) => Math.max(Math.abs(c.x0 - was.x0 - by[0]), Math.abs(c.x1 - was.x1 - by[0]), Math.abs(c.y0 - was.y0 - by[1]), Math.abs(c.y1 - was.y1 - by[1]));
  if (off(a, from) < 1 && off(b, to) < 1) return line.map(p => [p[0] + by[0], p[1] + by[1]]);
  const middle = [(line[0][0] + line[1][0]) / 2, (line[0][1] + line[1][1]) / 2];
  const p = line.length === 2 ? [line[0], middle, middle, line[1]] : line, n = p.length - 1, down = line[0][0] === line[1][0] ? 0 : 1;
  const on = (q, i, was, now) => i ? now.y0 + (q[1] - was.y0) * (now.y1 - now.y0) / (was.y1 - was.y0) : now.x0 + (q[0] - was.x0) * (now.x1 - now.x0) / (was.x1 - was.x0);
  // Each stretch's own place: across, how far down it is; down, how far across.
  const at = p.slice(1).map((q, i) => { const axis = (i + down) % 2, t = i / (n - 1); return on(q, axis, from, a) * (1 - t) + on(q, axis, to, b) * t; });
  return p.map((q, i) => i === 0 ? [on(q, 0, from, a), on(q, 1, from, a)] : i === n ? [on(q, 0, to, b), on(q, 1, to, b)]
    : (i + down) % 2 ? [at[i - 1], at[i]] : [at[i], at[i - 1]]);
}
// The lines a path may run on around `cards`: through the middle of each and
// beside it (`beside`, of LANES), and where the `fixed` ones run, xs and ys,
// two lanes never closer than 5; and for each step from one crossing to the
// next, across (h) and down (v), what it costs for being over a card or close
// to one, and whether a path of the owner looked for (1) or of another (2)
// runs along it (runs, across and down). `areas` (areaBoxes) are gone around
// too: which tab's group a step goes through, by its place in g.tabs (inH,
// inV), 0 for none, what it costs being for the path to tell (way).
function gridOf(cards, beside, fixed, areas) {
  const axis = (lo, hi) => {
    const middles = cards.map(c => (c[lo] + c[hi]) / 2), edges = cards.flatMap(c => [c[lo], c[hi]]), lanes = fixed.flatMap(f => f.map(p => p[lo === "x0" ? 0 : 1]));
    // The groups' first: a card's would run on its group's edge, and leave
    // none in the middle of the gap beside it.
    for (const [many, all] of [[ASIDE, areas.filter(c => c.tab)], [beside, cards]])
      for (const l of many) for (const c of all) for (const x of [c[lo] - l, c[hi] + l])
        if (![...middles, ...lanes].some(y => Math.abs(x - y) < 5)) lanes.push(x);
    return [...new Set([...middles, ...edges, ...lanes])].sort((x, y) => x - y);
  };
  const xs = axis("x0", "x1"), ys = axis("y0", "y1"), size = xs.length * ys.length;
  const g = { xs, ys, h: new Float32Array(size), v: new Float32Array(size), inH: new Uint16Array(size), inV: new Uint16Array(size), tabs: [null], runs: [new Uint8Array(size), new Uint8Array(size)],
    cost: new Float64Array(size * 2), from: new Int32Array(size * 2), done: new Uint8Array(size * 2) };
  // What of each step is over a card or by its side, only those that are.
  const over = (steps, along, at, a0, a1, b0, b1, put) => {
    for (let j = 0; j < at.length; j++) {
      const near = Math.max(b0 - at[j], at[j] - b1); if (near >= LANES[0]) continue;
      for (let i = 0; i + 1 < along.length; i++) {
        const part = Math.min(along[i + 1], a1 + CLEAR) - Math.max(along[i], a0 - CLEAR); if (part <= 0) continue;
        steps[put(i, j)] += near < CLEAR ? part * COST.over : part * COST.close * nearness(near, LANES[0]);
      }
    }
  };
  for (const c of cards) {
    over(g.h, xs, ys, c.x0, c.x1, c.y0, c.y1, (i, j) => j * xs.length + i);
    over(g.v, ys, xs, c.y0, c.y1, c.x0, c.x1, (i, j) => i * xs.length + j);
  }
  // The steps inside `c`, both ends of each.
  const inside = (steps, along, at, a0, a1, b0, b1, put, mark) => {
    for (let j = 0; j < at.length; j++) if (at[j] > b0 && at[j] < b1)
      for (let i = 0; i + 1 < along.length; i++) if (Math.min(along[i + 1], a1) > Math.max(along[i], a0)) mark(steps, put(i, j), Math.min(along[i + 1], a1) - Math.max(along[i], a0));
  };
  // Those along one of its edges, on either side of it.
  const hugs = (steps, along, at, a0, a1, b0, b1, put) => {
    for (let j = 0; j < at.length; j++) {
      const cost = COST.edge * nearness(Math.min(Math.abs(at[j] - b0), Math.abs(at[j] - b1)), ASIDE[0]); if (!cost) continue;
      for (let i = 0; i + 1 < along.length; i++) steps[put(i, j)] += Math.max(0, Math.min(along[i + 1], a1) - Math.max(along[i], a0)) * cost;
    }
  };
  for (const c of areas) {
    const n = c.tab ? g.tabs.push(c.tab) - 1 : 0, mark = n ? (steps, k) => steps[k] = n : (steps, k, long) => steps[k] += long * COST.name;
    inside(n ? g.inH : g.h, xs, ys, c.x0, c.x1, c.y0, c.y1, (i, j) => j * xs.length + i, mark);
    inside(n ? g.inV : g.v, ys, xs, c.y0, c.y1, c.x0, c.x1, (i, j) => i * xs.length + j, mark);
    if (!n) continue;
    hugs(g.h, xs, ys, c.x0, c.x1, c.y0, c.y1, (i, j) => j * xs.length + i);
    hugs(g.v, ys, xs, c.y0, c.y1, c.x0, c.x1, (i, j) => i * xs.length + j);
  }
  return g;
}
// The crossings from `a` to `b` in `g` that cost the least (A*), each
// known by the way it was come to: 0 across, 1 down. `tabs`: whose groups
// it may go through.
function way(g, a, b, tabs) {
  const { xs, ys, runs, cost, from, done } = g, W = xs.length, free = g.tabs.map(t => t === null || tabs.includes(t)), at = (x, y) => ys.indexOf(y) * W + xs.indexOf(x);
  const sides = c => { const x = (c.x0 + c.x1) / 2, y = (c.y0 + c.y1) / 2; return [[at(x, c.y1), 1, 1], [at(x, c.y0), 1, -1], [at(c.x1, y), 0, 1], [at(c.x0, y), 0, -1]]; };
  const heap = []; cost.fill(Infinity); from.fill(-1); done.fill(0);
  const push = (k, c) => { let i = heap.push([c, k]) - 1; while (i) { const up = (i - 1) >> 1; if (heap[up][0] <= heap[i][0]) break; [heap[up], heap[i]] = [heap[i], heap[up]]; i = up; } };
  const pop = () => {
    const top = heap[0], end = heap.pop();
    if (heap.length) { heap[0] = end; for (let i = 0; ;) { let l = 2 * i + 1; if (l >= heap.length) break; if (l + 1 < heap.length && heap[l + 1][0] < heap[l][0]) l++; if (heap[i][0] <= heap[l][0]) break; [heap[i], heap[l]] = [heap[l], heap[i]]; i = l; } }
    return top;
  };
  // The first and the last step go straight out of the card, or into it.
  const out = new Map(), ends = new Map();
  for (const [n, dir, s] of sides(a)) { const k = n * 2 + dir; cost[k] = dir ? 0 : COST.side; out.set(k, s); push(k, cost[k]); }
  for (const [n, dir, s] of sides(b)) ends.set(n * 2 + dir, -s);
  // What is left to go costs at least this, whatever way.
  const tx = (b.x0 + b.x1) / 2, ty = (b.y0 + b.y1) / 2, rx = (b.x1 - b.x0) / 2, ry = (b.y1 - b.y0) / 2;
  const left = (x, y) => COST.shared * (Math.max(0, Math.abs(xs[x] - tx) - rx) + Math.max(0, Math.abs(ys[y] - ty) - ry));
  while (heap.length) {
    const k = pop()[1], c = cost[k]; if (done[k]) continue; done[k] = 1;
    if (ends.has(k) && from[k] >= 0 && (k >> 1) - (from[k] >> 1) !== 0 && Math.sign((k >> 1) - (from[k] >> 1)) === ends.get(k)) {
      const path = []; for (let i = k; i >= 0; i = from[i]) path.push(i >> 1);
      return path.reverse();
    }
    const n = k >> 1, was = k & 1, x = n % W, y = (n - x) / W;
    for (const dir of [0, 1]) for (const s of [1, -1]) {
      if (out.has(k) && from[k] < 0 && (dir !== was || s !== out.get(k))) continue;
      const u = dir ? x : x + s, v = dir ? y + s : y; if (u < 0 || v < 0 || u >= W || v >= ys.length) continue;
      const m = v * W + u, to = m * 2 + dir; if (done[to]) continue;
      const step = Math.min(n, m), long = dir ? Math.abs(ys[v] - ys[y]) : Math.abs(xs[u] - xs[x]);
      // Another's path met here goes through, whichever way this one goes on.
      const met = runs[1 - dir][m] === 2 || (dir ? u : v) > 0 && runs[1 - dir][m - (dir ? 1 : W)] === 2, by = runs[dir][step];
      const t = c + long * (by === 1 ? COST.shared : by ? 1 + COST.along : 1) + (dir ? g.v : g.h)[step]
        + (free[(dir ? g.inV : g.inH)[step]] ? 0 : long * COST.through)
        + (dir !== was ? COST.turn : 0) + (met ? COST.cross : 0) + (ends.has(to) && !dir ? COST.side : 0);
      if (t < cost[to]) { cost[to] = t; from[to] = k; push(to, t + left(u, v)); }
    }
  }
  return [];
}
// `whose` runs along `path`: 1, 2 or, none, 0; another's over the owner's own.
function mark(g, path, whose) {
  for (let i = 1; i < path.length; i++) {
    const n = Math.min(path[i], path[i - 1]), runs = g.runs[Math.abs(path[i] - path[i - 1]) === 1 ? 0 : 1];
    runs[n] = whose && Math.max(whose, runs[n]);
  }
}
// The crossings of `g` that a line through `corners` runs over.
function crossingsOf(g, corners) {
  const at = p => [g.xs.indexOf(p[0]), g.ys.indexOf(p[1])], path = [];
  corners.forEach((p, i) => {
    let [x, y] = i ? at(corners[i - 1]) : at(p); const [u, v] = at(p);
    if (!i) path.push(y * g.xs.length + x);
    while (x !== u || y !== v) { x += Math.sign(u - x); y += Math.sign(v - y); path.push(y * g.xs.length + x); }
  });
  return path;
}
// Where `path` starts, turns and ends.
function cornersOf(g, path) {
  const p = path.map(n => [g.xs[n % g.xs.length], g.ys[Math.floor(n / g.xs.length)]]);
  return p.filter((q, i) => !i || i === p.length - 1 || (p[i - 1][0] !== p[i + 1][0] && p[i - 1][1] !== p[i + 1][1]));
}
// Straight lines through `points` as an SVG path's d, each corner round.
function rounded(points) {
  if (!points.length) return "";
  const p = points.filter((q, i) => !i || q[0] !== points[i - 1][0] || q[1] !== points[i - 1][1]);
  let d = `M${p[0]}`;
  for (let i = 1; i < p.length - 1; i++) {
    const toward = (from, to) => { const l = Math.hypot(to[0] - from[0], to[1] - from[1]), r = Math.min(12, l / 2) / l; return [from[0] + (to[0] - from[0]) * r, from[1] + (to[1] - from[1]) * r]; };
    d += ` L${toward(p[i], p[i - 1])} Q${p[i]} ${toward(p[i], p[i + 1])}`;
  }
  return d + ` L${p[p.length - 1]}`;
}
function wire() {
  const svg = $("wires"), c = $("content");
  // As big as what is drawn, itself left out: as it was, it would keep the page
  // as wide as before a window narrowed, scrolling sideways into nothing.
  svg.setAttribute("width", 0); svg.setAttribute("height", 0);
  svg.setAttribute("width", c.scrollWidth); svg.setAttribute("height", c.scrollHeight);
  const old = Object.fromEntries(wires.filter(w => w.p.isConnected).map(w => [w.n.id, w.p])); wires = [];
  const shownCards = {}; for (const e of c.querySelectorAll(".n")) shownCards[e.dataset.id] = shownCards[e.dataset.id] || e;
  const boxes = cardBoxes();
  // A pane of another tab drawn for its links (visitors) hangs from nothing
  // here: whom it hangs from may be, as "you" is.
  const hung = N.filter(n => n.up && shownCards[n.id] && shownCards[n.up] && shownCards[n.id].dataset.away !== "visit");
  const places = placesOf(boxes), lines = routes(hung.map(n => ({ key: n.id, from: n.up, to: n.id, own: n.up })), places, foundOf("hung"));
  for (const n of hung) {
    const p = old[n.id] || document.createElementNS(SVG, "path"); delete old[n.id];
    // whose path it is, for a picture of the drawing to tell it (morph)
    p.dataset.id = n.id; p.dataset.up = n.up;
    p.setAttribute("d", rounded(places === boxes ? lines[n.id] : carried(lines[n.id], places[n.up], places[n.id], boxes[n.up], boxes[n.id])));
    const st = stateOf(n); const cross = byId[n.up].tab && byId[n.up].tab !== n.tab;
    p.setAttribute("class", "wire" + (st === "working" ? " live" : st === "waiting" ? " ask" : "") + (cross ? " cross" : "") + (p.classList.contains("lit") ? " lit" : ""));
    if (!p.isConnected) svg.prepend(p); wires.push({ n, p, len: p.getTotalLength() });
  }
  for (const p of Object.values(old)) p.remove();
  grip();
  wireLinks(boxes);
  wireUses(boxes);
  placeQuick();
  for (const d of dots) d.w = wires.find(w => w.n.id === d.w.n.id) || d.w;
}
// What a click takes hold of along the line from an AI tool to each pane it
// holds, which opens Take Back from AI there (openTakeBack); the lines from
// "you" have none. Apart from the lines, under them and the cards.
function grip() {
  const svg = $("grips"), old = Object.fromEntries([...svg.children].map(g => [g.dataset.id, g]));
  for (const w of wires) if (w.n.up !== YOU.id) {
    const g = old[w.n.id] || document.createElementNS(SVG, "path"); delete old[w.n.id];
    g.dataset.id = w.n.id; g.setAttribute("d", w.p.getAttribute("d"));
    if (!g.isConnected) { g.onclick = openTakeBack; svg.append(g); }
  }
  for (const g of Object.values(old)) g.remove();
}
// The lines of the picked card stand out, to and from it, and the lines
// clicked (held), whatever they are of: over the others, as some run together,
// and under the dots.
function lightWires() {
  const svg = $("wires");
  for (const w of [...wires, ...links, ...uses]) {
    const lit = held.includes(w.n.id) || !!picked && [w.n.id, w.n.up, w.from, w.to, w.id].includes(picked);
    if (!w.p || !w.p.isConnected || lit === w.p.classList.contains("lit")) continue;
    if (lit) svg.insertBefore(w.p, svg.querySelector("circle")); else svg.prepend(w.p);
    w.p.classList.toggle("lit", lit);
    if (lit && shown && !reduce) w.p.animate([{ strokeWidth: 1.5 }, {}], { duration: 220, easing: EASE });
  }
  for (const d of dots) d.c.classList.toggle("lit", d.w.p.classList.contains("lit"));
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
  c.dataset.of = w.n.id;   // whose path it is on: some run together
  if (w.p.classList.contains("lit")) c.classList.add("lit");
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
  const drawn = cards.filter(e => e.dataset.away === "visit").map(e => e.dataset.id).join();
  return visitors(new Set(cards.filter(e => e.dataset.away !== "visit").map(e => e.dataset.id))).map(n => n.id).join() !== drawn;
}
// Each link's path, from the card of the one that acted to the other's, as
// the paths are drawn; one whose cards this view does not draw is kept for
// its time, for one that does. Those past their time, of a pane gone, or that
// hang one from the other by now, one handed over to the other since, go.
function wireLinks(boxes = cardBoxes()) {
  const now = performance.now();
  const places = placesOf(boxes), lines = routes(links.filter(k => boxes[k.from] && boxes[k.to]).map(k => ({ key: k.key, from: k.from, to: k.to, own: k.key })), places, foundOf("links"));
  links = links.filter(k => {
    const from = boxes[k.from], to = boxes[k.to], a = byId[k.from], b = byId[k.to];
    const lasts = k.until > now && a && b && a.up !== b.id && b.up !== a.id;
    if (lasts && from && to) {
      if (!k.p || !k.p.isConnected) { k.p = document.createElementNS(SVG, "path"); k.p.setAttribute("class", "wire link"); $("wires").prepend(k.p); k.fade = null; }
      k.p.dataset.from = k.from; k.p.dataset.to = k.to;
      k.p.setAttribute("d", rounded(places === boxes ? lines[k.key] : carried(lines[k.key], places[k.from], places[k.to], from, to)));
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
  for (const e of document.querySelectorAll("#groups .n[data-away=visit]")) {
    const id = e.dataset.id;
    const until = Math.max(0, ...links.filter(k => (k.from === id ? byId[k.to] : k.to === id ? byId[k.from] : null)?.tab === view).map(k => k.until));
    if (!until || e.until === until) continue;
    if (e.fade) e.fade.cancel();
    e.until = until;
    e.fade = reduce ? null : e.animate([{ filter: `opacity(${(until - now) / LINK_LASTS})` }, { filter: "opacity(0)" }], { duration: until - now, fill: "forwards" });
  }
  lightWires();
  clearTimeout(linkTimer); linkTimer = 0;
  if (links.length) linkTimer = setTimeout(() => { linkTimer = 0; if (visitorsChanged()) morph(); else wireLinks(); }, Math.max(0, Math.min(...links.map(k => k.until)) - now) + 20);
}
function clearLinks() { for (const k of links) if (k.p) k.p.remove(); links = []; clearTimeout(linkTimer); linkTimer = 0; }

// ---- what an AI tool uses that no pane shows ----
// The web, a git server, files, a device, what it left running in the background, the
// service it asks: a small card of each beside the session's, for as long as
// the app tells it (Dashboard._readUses), dots running both ways between the
// two meanwhile. In no layout: it takes the nearest free place around the
// session's card, and nothing moves as it comes and goes.
const USE_KINDS = {
  web: { name: "Web", icon: "M8 1.5a6.5 6.5 0 1 0 0 13a6.5 6.5 0 1 0 0-13M1.5 8h13M8 1.5c-4.6 4-4.6 9 0 13M8 1.5c4.6 4 4.6 9 0 13" },
  git: { name: "Git server", icon: "M4.5 5.5v5M4.5 2a1.75 1.75 0 1 0 0 3.5a1.75 1.75 0 1 0 0-3.5M4.5 10.5a1.75 1.75 0 1 0 0 3.5a1.75 1.75 0 1 0 0-3.5M11.5 3.5a1.75 1.75 0 1 0 0 3.5a1.75 1.75 0 1 0 0-3.5M11.5 7c0 2.5-3.5 2-7 3.5" },
  files: { name: "Files", icon: "M1.5 12.5v-9h4l1.5 2h6.5v2M9.8 8a2.4 2.4 0 1 0 0 4.8a2.4 2.4 0 1 0 0-4.8M11.6 12.2l2.6 2.6" },
  device: { name: "Device", icon: "M4.5 1.5h7a1 1 0 0 1 1 1v11a1 1 0 0 1-1 1h-7a1 1 0 0 1-1-1v-11a1 1 0 0 1 1-1M7 12.5h2" },
  background: { name: "Background", icon: "M2.5 2.5h11a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1h-11a1 1 0 0 1-1-1v-9a1 1 0 0 1 1-1M4.5 6l2 2l-2 2M8.5 10.5h3" },
  cloud: { name: "Cloud", icon: "M4.5 12.5a3 3 0 0 1-.3-6a4 4 0 0 1 7.7-.6a3.3 3.3 0 0 1-.4 6.6z" }
};
const USE_ACTS = { read: "Reading", write: "Writing" };   // a file's card, in place of the kind's name
const USE_DOTS_EVERY = 420, USE_GAPS = [56, 84, 130, 190, 24];   // the last: only where none of the others is free
// The picture of `kind`, one of USE_KINDS.
function kindIcon(kind) {
  const icon = document.createElementNS(SVG, "svg"), d = document.createElementNS(SVG, "path");
  icon.setAttribute("viewBox", "0 0 16 16"); icon.setAttribute("aria-hidden", "true"); d.setAttribute("d", kind.icon); icon.append(d);
  return icon;
}
// { key, id, e, p, len, n, path, at, worth, view, now }; at: where it is from
// its card, in `view`, and what that cost (worth); now: its box as drawn, while
// the cards move.
let uses = [], useTimer = 0, useTurn = false;
function onUses(list) {
  const now = [];
  for (const of of list) for (const u of Array.isArray(of && of.uses) ? of.uses : []) {
    const kind = USE_KINDS[u.kind]; if (!kind || !byId[of.id]) continue;
    const key = of.id + " " + u.kind + " " + u.name;
    let k = uses.find(x => x.key === key);
    if (!k) {
      const e = el("div", "use " + u.kind);
      e.setAttribute("role", "img");
      const says = el("p"); says.append(el("b"), el("span"), el("small"));
      e.append(kindIcon(kind), says);
      k = { key, id: of.id, e, n: { id: "use:" + key } };
    }
    const name = USE_ACTS[u.act] || u.name || kind.name;
    k.e.querySelector("b").textContent = name;
    k.e.querySelector("span").textContent = u.detail || "";
    // Below it, on as many lines as it takes, each ending after a folder's
    // name where it can.
    k.e.querySelector("small").textContent = (u.folder || "").replaceAll("/", "/\u200b");
    k.e.title = u.path ? "Double-click to show it in Finder" : ""; k.path = u.path || "";
    k.e.setAttribute("aria-label", byId[of.id].name + (USE_ACTS[u.act] ? ": " + name + " " + u.detail : " uses " + name + (u.detail ? ": " + u.detail : "")) + (u.folder ? ", in " + u.folder : ""));
    now.push(k);
  }
  for (const k of uses) if (!now.includes(k)) dropUse(k);
  uses = now;
  wireUses();
}
function dropUse(k) {
  if (k.p) k.p.remove();
  if (reduce || !shown || !k.e.isConnected) { k.e.remove(); return; }
  k.e.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 260, fill: "forwards" }).onfinish = () => k.e.remove();
}
// Each beside its session's card, with the path between the two, found as the
// others' are (routes), those in its way; none while that card is not drawn.
function wireUses(boxes = cardBoxes()) {
  uses = uses.filter(k => byId[k.id] || dropUse(k));
  // Over no path that stays, nor its own along one.
  const places = placesOf(boxes), fixed = Object.values(foundOf("hung").lines || {});
  const lines = fixed.flatMap(p => p.slice(1).map((q, i) => ({ x0: Math.min(q[0], p[i][0]), y0: Math.min(q[1], p[i][1]), x1: Math.max(q[0], p[i][0]), y1: Math.max(q[1], p[i][1]) })));
  const cards = Object.values(places), taken = [], placed = {}, at = {}, arrived = [], c = $("content");
  if (uses.length) {
    const { b, k: scale } = drawnBox();
    for (const h of document.querySelectorAll("#groups .group:not(.focus)>h3>*")) {
      const r = h.getBoundingClientRect();
      taken.push({ x0: (r.left - b.left) / scale, y0: (r.top - b.top) / scale, x1: (r.right - b.left) / scale, y1: (r.bottom - b.top) / scale });
    }
  }
  for (const k of uses) {
    const card = places[k.id];
    if (!card) { k.e.remove(); if (k.p) k.p.remove(); continue; }
    if (!k.e.isConnected) { c.append(k.e); arrived.push(k); }
    if (!k.p || !k.p.isConnected) { k.p = document.createElementNS(SVG, "path"); k.p.setAttribute("class", "wire use"); $("wires").prepend(k.p); }
    const box = placeUse(k, card, cards.concat(taken, lines), cards.filter(o => o !== card).concat(placed[k.id] = placed[k.id] || []), lines, c.offsetWidth);
    taken.push(box); placed[k.id].push(box); at[k.key] = box;
    const now = boxes[k.id]; k.now = { x0: now.x0 + k.at[0], y0: now.y0 + k.at[1], x1: now.x0 + k.at[0] + box.x1 - box.x0, y1: now.y0 + k.at[1] + box.y1 - box.y0 };
    k.e.style.left = k.now.x0 + "px"; k.e.style.top = k.now.y0 + "px";
  }
  const ways = uses.filter(k => at[k.key]);
  const paths = ways.length ? routes(ways.map(k => ({ key: k.key, from: k.id, to: k.key, own: k.id })), { ...places, ...at }, foundOf("uses"), fixed) : {};
  for (const k of ways) {
    k.p.dataset.use = k.id; k.p.setAttribute("d", rounded(places === boxes ? paths[k.key] : carried(paths[k.key], places[k.id], at[k.key], boxes[k.id], k.now))); k.len = k.p.getTotalLength();
    if (arrived.includes(k) && !reduce && shown) k.e.animate([{ opacity: 0, transform: "scale(.7)" }, { opacity: 1, transform: "none" }], { duration: 240, easing: EASE });
  }
  lightWires();
  const live = shown && opened && !reduce && uses.length > 0;
  if (live && !useTimer) useTimer = setInterval(() => { useTurn = !useTurn; for (const k of uses) if (k.p && k.p.isConnected) flow(k, useTurn); }, USE_DOTS_EVERY);
  else if (!live && useTimer) { clearInterval(useTimer); useTimer = 0; }
}
// What a spot costs besides its distance: closer than the first of USE_GAPS;
// past the page's sides, never while there is another; a card, or a line,
// between the two; each square pixel over one.
const USE_COST = { close: 250, outside: 1e5, behind: 400, across: 120, over: 10 };
// Its place around `card`: where it was, while that is no worse than when it
// came there, and as long as the cards move; else the nearest that is over none
// of `others`, or over the least of them, none of `cards` nor of `lines`
// between the two.
function placeUse(k, card, others, cards, lines, width) {
  const w = k.e.offsetWidth, h = k.e.offsetHeight, mx = (card.x0 + card.x1 - w) / 2, my = (card.y0 + card.y1 - h) / 2;
  if (k.view !== view) { k.view = view; k.at = null; }
  const placed = (x, y) => ({ x0: x, y0: y, x1: x + w, y1: y + h }), was = k.at && [card.x0 + k.at[0], card.y0 + k.at[1], 0];
  if (was && performance.now() < movingUntil) return placed(was[0], was[1]);
  const spots = was ? [was] : [];
  for (const g of USE_GAPS) {
    const l = card.x0 - w - g, r = card.x1 + g, t = card.y0 - h - g, u = card.y1 + g;
    spots.push([mx, u, g], [r, my, g], [l, my, g], [mx, t, g], [card.x1 - w / 2, u, g + 8], [card.x0 - w / 2, u, g + 8], [card.x1 - w / 2, t, g + 8], [card.x0 - w / 2, t, g + 8],
      [card.x1 + 8, u, g + 16], [card.x0 - w - 8, u, g + 16], [card.x1 + 8, t, g + 16], [card.x0 - w - 8, t, g + 16]);
  }
  let best = null;
  for (const [x, y, far] of spots) {
    let cost = far + (far && far < USE_GAPS[0] ? USE_COST.close : 0) + (x < 4 || y < 4 || x + w > width - 4 ? USE_COST.outside : 0);
    for (const o of others) cost += Math.max(0, Math.min(x + w, o.x1 + 5) - Math.max(x, o.x0 - 5)) * Math.max(0, Math.min(y + h, o.y1 + 5) - Math.max(y, o.y0 - 5)) * USE_COST.over;
    for (const [list, each] of [[cards, USE_COST.behind], [lines, USE_COST.across]]) for (const o of list) for (let i = 1; i < 16; i++) {
      const px = (card.x0 + card.x1) / 2 + (x + w / 2 - (card.x0 + card.x1) / 2) * i / 16, py = (card.y0 + card.y1) / 2 + (y + h / 2 - (card.y0 + card.y1) / 2) * i / 16;
      if (px > o.x0 - 4 && px < o.x1 + 4 && py > o.y0 - 4 && py < o.y1 + 4) { cost += each; break; }
    }
    if (!best || cost < best.cost) best = { cost, x, y, worth: cost - far };
    if (!far && cost <= k.worth) break;
  }
  k.at = [best.x - card.x0, best.y - card.y0]; k.worth = best.worth;
  return placed(best.x, best.y);
}

// ---- a pane worked with from its card, without going to it ----
const isSession = n => !!n && n.session === true;
function shownCard(id) { for (const e of document.querySelectorAll("#groups .n")) if (e.dataset.id === id) return e; return null; }
// The picture on the button of a card that shows no session, as an AI tool's use
// of such a thing has it (USE_KINDS).
const QUICK_KINDS = { web: "web", editor: "files", sim: "device" };
// A button sits on the top right corner of the picked card, one on that of
// each card whose window is open, and one on that of the card under the pointer.
function placeQuick() {
  // Pressed, the button under the pointer stays, now the picked card's.
  const under = $("hbtn");
  if (under && under.dataset.id === picked) { const b = $("qbtn"); if (b) b.remove(); under.id = "qbtn"; }
  placeButton("qbtn", picked);
  const lit = windowed.filter(id => id !== picked);
  for (const b of document.querySelectorAll(".wbtn")) if (!lit.includes(b.dataset.id)) b.remove();
  for (const id of lit) placeButton("wbtn-" + id, id);
  const card = hovered && shownCard(hovered);
  for (const e of document.querySelectorAll("#groups .n.hover")) if (e !== card) e.classList.remove("hover");
  if (card) card.classList.add("hover");
  // None on a pane of another tab, where a click goes to its tab: but on the
  // one over this tab's, which is picked here.
  placeButton("hbtn", card && hovered !== picked && !windowed.includes(hovered) && (!card.dataset.away || card.dataset.away === "up") ? hovered : null);
}
// The card under the pointer, itself or its button: marked, its button there.
// It stays while something is dragged, and while what the button offers shows:
// that comes once the pointer rests on the button, and goes once it has left
// both, with the time to go from the one to the other.
const RESTS = 2000, LEAVES = 300;
let hovered = null, pointed = null, rested = null, resting = 0, leaving = 0;
function hoverOver(e) {
  pointed = e;
  const offer = document.querySelector(".choices"), button = e && e.closest(".qbtn");
  if (button !== rested) {
    clearTimeout(resting); rested = button;
    if (button && !offer && !drag && isSession(byId[button.dataset.id])) resting = setTimeout(() => openChoices(button.dataset.id), RESTS);
  }
  if (offer) {
    // Not :hover, which WebKit leaves out while a window on a pane has the keyboard.
    for (const b of offer.children) b.classList.toggle("on", b === e);
    // A line's stays until a click elsewhere or Escape.
    if (held.length) return;
    if (e && (offer.contains(e) || button && button.dataset.id === offer.dataset.id)) { clearTimeout(leaving); leaving = 0; }
    else if (!leaving) leaving = setTimeout(() => { closeChoices(); rested = null; hoverOver(pointed); }, LEAVES);
    return;
  }
  if (drag) return;
  const over = e && e.closest(".n,.qbtn"), id = over && over.dataset.id !== YOU.id ? over.dataset.id : null;
  if (id === hovered) return;
  hovered = id; placeQuick();
}
document.addEventListener("pointerover", ev => hoverOver(ev.target instanceof Element ? ev.target : null));
document.documentElement.addEventListener("pointerleave", () => hoverOver(null));
function quickOf(id) { for (const b of document.querySelectorAll(".qbtn")) if (b.dataset.id === id) return b; return null; }
function placeButton(name, id) {
  let old = $(name); const n = byId[id];
  if (old && name === "hbtn" && old.dataset.id !== id) { old.remove(); old = null; }
  const card = n && shownCard(id);
  if (!card) { if (old) old.remove(); return; }
  const b = old || el("button", "qbtn"), quick = QUICK_KINDS[n.kind] || "session", lit = windowed.includes(id);
  b.id = name; b.dataset.id = id; b.classList.toggle("lit", lit); b.classList.toggle("wbtn", name.startsWith("wbtn-"));
  if (b.dataset.quick !== quick) { b.dataset.quick = quick; b.replaceChildren(quick === "session" ? ">_" : kindIcon(USE_KINDS[quick])); }
  const says = lit ? "Bring the window of " + n.name + " to the front" : "Work with " + n.name + " in a window of its own";
  // No tooltip where it would cover what the button offers.
  b.title = quick === "session" ? "" : says; b.setAttribute("aria-label", says);
  const box = drawnBox(), r = card.getBoundingClientRect();
  b.style.left = (r.right - box.b.left) / box.k - 16 + "px"; b.style.top = (r.top - box.b.top) / box.k - 12 + "px";
  b.onclick = ev => { ev.stopPropagation(); pick(ev, id); openWindow(ev, id); };
  if (!old) { $("content").append(b); if (!reduce && !lit) b.animate([{ transform: "scale(.4)", opacity: 0 }, { transform: "none", opacity: 1 }], { duration: 220, easing: EASE }); }
}
function onWindows(ids) {
  windowed = ids;
  for (const e of document.querySelectorAll("#groups .n")) e.classList.toggle("windowed", ids.includes(e.dataset.id));
  placeQuick();
}
// What the button opens: the app's window on that pane, its Chat View or
// terminal, page, file or device (DashboardPanel), beside the card.
function openWindow(ev, id) {
  const card = shownCard(id); if (card) ask(ev, { do: "chat", id, ...placeBeside(card) });
}
// Where `card` is to be, and the details' edge, if they are only now opening:
// what a window beside it goes by.
function placeBeside(card) {
  const r = atRest(() => card.getBoundingClientRect());
  return { x: r.left, y: r.top, w: r.width, h: r.height, right: document.body.getBoundingClientRect().right - covered };
}

// ---- what the button on a terminal's card offers: the window a click on it opens, or a prompt alone ----
// While the pointer rests on it (hoverOver), or right-clicked.
addEventListener("pointerdown", ev => { clearTimeout(resting); if (!ev.target.closest(".choices")) closeChoices(); }, true);
function closeChoices() {
  clearTimeout(leaving); leaving = 0; const m = document.querySelector(".choices"); if (m) m.remove();
  if (held.length) { held = []; lightWires(); }
}
function openChoices(id) {
  closeChoices();
  const button = quickOf(id); if (!button) return;
  const m = el("div", "choices"); m.dataset.id = id;
  showChoices(m, [["Open Terminal", ev => { pick(ev, id); openWindow(ev, id); }], ["Open Command", ev => { pick(ev, id); openPrompt(id); }]], button.getBoundingClientRect());
}
// The panes whose lines were clicked, while what that offers shows.
let held = [];
// A click on the line from an AI tool to a pane it holds: the line stands out,
// and the pane can be taken back from the tool. Lines run together for a
// stretch: there, each pane whose line it is.
function openTakeBack(ev) {
  ev.stopPropagation();
  const panes = document.elementsFromPoint(ev.clientX, ev.clientY).filter(e => e.parentNode === $("grips")).map(e => byId[e.dataset.id]).filter(n => n && byId[n.up]);
  if (!panes.length) return;
  closeChoices();
  held = panes.map(n => n.id); lightWires();
  const m = el("div", "choices"), one = panes.length === 1;
  m.append(el("p", null, one ? panes[0].name + " is handed over to " + byId[panes[0].up].name + "." : "Handed over to an AI tool:"));
  showChoices(m, panes.map(n => [one ? "Take Back from AI" : "Take Back " + n.name, ev => ask(ev, { do: "takeBack", id: n.id })]), new DOMRect(ev.clientX, ev.clientY, 0, 0));
}
// `m` with a button for each of `choices`, [what it says, what it does], under
// `r`, or over it where there is no room.
function showChoices(m, choices, r) {
  for (const [text, does] of choices) {
    const b = el("button", null, text);
    b.onclick = ev => { ev.stopPropagation(); closeChoices(); does(ev); };
    m.append(b);
  }
  document.body.append(m);
  const d = document.body.getBoundingClientRect(), w = m.offsetWidth, h = m.offsetHeight;
  const top = r.bottom + 6 + h > d.bottom - 8 ? r.top - 6 - h : r.bottom + 6;
  // To the left from the button where the app's window on a pane is on its right.
  const hidden = windowsAt.some(([x, y, ww, wh]) => r.left < x + ww && r.left + w > x && top < y + wh && top + h > y);
  m.style.left = Math.max(d.left + 8, Math.min(hidden ? r.right - w : r.left, d.right - w - 8)) + "px"; m.style.top = top + "px";
}

// ---- a prompt sent to a session from its card, its window or another's left as it is ----
function closePrompt() { const p = $("qp"); if (!p) return; p.id = ""; tellField(); if (reduce || !shown) { p.remove(); return; } p.animate([{ opacity: 1 }, { opacity: 0, transform: "translateY(-4px) scale(.98)" }], { duration: 140 }).onfinish = () => p.remove(); }
// Whether the keyboard is in a field of the page's, which what is typed goes
// into: else it goes to the app's window on a terminal (DashboardView::takesKey).
let inField = false;
function tellField() {
  const on = !!document.activeElement && document.activeElement.matches("#qp textarea");
  if (on !== inField) webkit.messageHandlers.crtDashboard.postMessage(JSON.stringify({ do: "field", on: inField = on }));
}
addEventListener("focusin", tellField); addEventListener("focusout", () => setTimeout(tellField, 0));

// What was sent and not answered yet, by pane.
const sending = {};
// Where the app's windows are over the page, each [x, y, w, h].
let windowsAt = [];
// Under its card, or over it or beside it where the app's windows or the page's
// end would cover it, in the page and, while there is room, clear of the
// details; where the card is once the canvas has come all the way in, its own
// scale as it comes and goes (swing), about its middle, taken out.
function placePrompt(p, card) {
  const c = $("canvas"), cb = c.getBoundingClientRect(), k = cb.width / c.offsetWidth || 1, r = atRest(() => card.getBoundingClientRect());
  const mx = cb.left + cb.width / 2, my = cb.top + cb.height / 2, d = document.body.getBoundingClientRect();
  const left = mx + (r.left - mx) / k, right = mx + (r.right - mx) / k, top = my + (r.top - my) / k, bottom = my + (r.bottom - my) / k;
  const w = p.offsetWidth, h = p.offsetHeight, over = [[left, top, right, bottom]];
  const spots = [[left, bottom + 10], [left, top - h - 10], [right + 10, top], [left - w - 10, top]].map(at => [Math.min(at[0], d.right - covered - w - 12), at[1]]);
  for (const [x, y, ww, wh] of windowsAt) {
    over.push([x, y, x + ww, y + wh]);
    // Beside it, over the details if need be.
    spots.push([x + ww + 10, top], [x - w - 10, top]);
  }
  let best = null;
  for (const at of spots) {
    const x = Math.max(d.left + 12, Math.min(at[0], d.right - w - 12)), y = Math.max(d.top + 12, Math.min(at[1], d.bottom - h - 12));
    const hidden = over.reduce((a, o) => a + Math.max(0, Math.min(x + w, o[2]) - Math.max(x, o[0])) * Math.max(0, Math.min(y + h, o[3]) - Math.max(y, o[1])), 0);
    if (!best || hidden < best.hidden) best = { x, y, hidden };
  }
  p.style.left = best.x + "px"; p.style.top = best.y + "px";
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
  const n = byId[p.dataset.id]; if (!n) { closePrompt(); return; }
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
  p.append(el("h5", null, "Send to " + n.name), el("div", "sub", (n.tool ? n.tool + " in " : "In ") + tabName(n.tab)));
  const ta = el("textarea"); ta.placeholder = n.kind === "shell" ? "A command" : "A prompt"; ta.maxLength = 4000; if (text) ta.value = text; p.append(ta);
  const row = el("div", "row"); row.append(el("span", null, "Return sends · Esc closes"));
  const go = el("button", null, "Send"); row.append(go); p.append(row);
  ta.oninput = () => go.disabled = !canSend(p);
  // Its kind with it: a prompt for a tool that has ended meanwhile would be
  // run by the shell under it.
  const send = ev => { if (!canSend(p)) return; const t = ta.value.trim(); sending[id] = t; ask(ev, { do: "send", id, text: t, ai: n.kind === "ai" }); closePrompt(); };
  go.onclick = send;
  ta.onkeydown = e => { if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); send(e); } };
  // Above everything, so no card or path covers it.
  document.body.append(p);
  gatePrompt(p);
  placePrompt(p, card);
  if (!reduce) p.animate([{ opacity: 0, transform: "translateY(-6px) scale(.97)" }, { opacity: 1, transform: "none" }], { duration: 200, easing: EASE });
  ta.focus(); tellField();
}
function onSent(s) {
  const text = sending[s.id]; delete sending[s.id];
  const n = byId[s.id];
  if (!n || text === undefined) return;
  // Held back by the app, a question having come, or its tool ended, since the
  // page was told: the box again, with what was typed in it.
  if (!s.ok) {
    openPrompt(s.id, text);
    if (!s.asking || !$("qp")) toast("Not sent: " + n.name + (s.asking ? " asks a question in its terminal" : s.ended ? "'s AI tool has ended" : " is gone"));
    return;
  }
  // the line goes in along its path
  spawn(s.id, false, true);
  const card = shownCard(s.id); if (card && !reduce) card.animate([{ boxShadow: "0 0 0 0 rgba(120,190,255,.7)" }, { boxShadow: "0 0 0 10px rgba(120,190,255,0)" }], { duration: 700, easing: "ease-out" });
  toast("Sent to " + n.name);
}
function toast(t) { const e = el("div", "toast", t); e.setAttribute("role", "status"); document.body.append(e); setTimeout(() => e.remove(), 1800); }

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
  if (n.orchestrator) rows.push(["Role", "Orchestrator of its tab"]);
  if (n.tool && n.tool !== what) rows.push(["Program", n.tool]); if (n.task) rows.push(["Task", n.task]);
  if (n.address) rows.push(["Address", n.address]); else if (n.url) rows.push(["Address", n.url]);
  if (n.kind === "editor") rows.push(["File", n.name + (n.lang ? " (" + n.lang + ")" : "")]);
  if (n.dir) rows.push(["Folder", n.dir]);
  if (n.app) rows.push(["App", n.app]);
  rows.push(["Opened by", up ? (up === YOU ? "You" : up.name + (up.tab !== n.tab ? " (in " + tabName(up.tab) + ")" : "")) : "—"]);
  const k = kids(id); if (k.length) rows.push(["Uses", k.map(x => x.name).join(", ")]);
  for (const [a, b] of rows) dl.append(el("dt", null, a), el("dd", a === "Folder" ? "folder" : null, b));
  drawGit(id);
  drawTalk(id);
  drawFlow(id); drawLog(id);
}
// Who gave the last prompt: as what the daemon typed ahead of it says, else
// the person, when they opened the pane. A prompt in a pane an AI tool opened
// that the daemon did not mark may be the person's or the opening one: it is
// said to be from neither.
function fromText(n, from, name) {
  if (name) return "From " + name;
  const up = byId[n.up];
  if (from === "opener") return up && up !== YOU ? "From " + up.name : "From the pane that opened it";
  if (from === "tab") return "From another tab";
  if (from === "pane") return "From another pane";
  if (from === "outside") return "From a tool outside the tabs";
  if (from === "message") return "CRT Plus, of a message";
  return up === YOU ? "From you" : "";
}
// That the tool compacted the conversation by itself in the middle of the task.
function compactText(c) {
  const k = tokens => Math.round(tokens / 1000) + "k";
  return "Compacted in the middle of this task at " + new Date(c.when).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }) +
    (c.from > 0 && c.to > 0 ? ", from " + k(c.from) + " to " + k(c.to) + " tokens" : "") + ". Details from earlier may be lost.";
}
function drawTalk(id) {
  const n = byId[id], d = details[id], talk = $("talk"); talk.textContent = "";
  if (!d) return;
  const head = t => talk.append(el("h4", null, t));
  if (d.prompt) { head("Last prompt"); const p = el("div", "say you"); const f = fromText(n, d.promptFrom, d.promptFromName); if (f) p.append(el("small", null, f)); p.append(document.createTextNode(d.prompt)); talk.append(p); }
  // What the tool said last on its way to an answer, while it works on the
  // prompt; its last answer stays the one before until then. While a question
  // of its waits on its screen (asking), that is where it is, as Chat View's
  // Now line says.
  const now = n && n.asking ? (n.tool || "It") + " is paused at a question" : d.note;
  if (now) { const p = el("div", "now"); p.append(el("b", null, "Now:"), document.createTextNode(" " + now)); talk.append(p); }
  if (d.answer) { head("Last answer"); const p = el("div", "say ai"); p.append(el("small", null, n.tool || "")); p.append(document.createTextNode(d.answer)); talk.append(p); setTimeout(fitAnswer, 0); }
  if (d.read !== undefined || d.written !== undefined) {
    head("Tokens"); const t = el("div", "tok");
    const pct = d.contextWindow > 0 && d.context !== undefined ? Math.min(100, Math.round(d.context / d.contextWindow * 100)) : null;
    const cells = [[d.read, "read"], [d.written, "written"]];
    if (pct !== null) cells.push([pct + "%", "context used"]); else if (d.context !== undefined) cells.push([d.context, "in context"]);
    for (const [v, l] of cells) { if (v === undefined) continue; const c = el("div"); c.append(el("b", null, typeof v === "number" ? v.toLocaleString() : v), el("span", null, l)); t.append(c); }
    talk.append(t);
    if (pct !== null) { const c = el("div", "ctx"); const i = el("i"); i.style.width = pct + "%"; c.append(i); talk.append(c); }
  }
  const left = compactLeft(n, d);
  if (left !== null) talk.append(el("div", left <= 10 ? "left low" : "left", left + "% left until auto-compact"));
  drawLimits(d.limits, talk);
  if (d.compacted) talk.append(el("div", "src", compactText(d.compacted)));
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
// How much of its context the AI tool of `n` has left until it compacts the
// conversation by itself, in percent: as its own footer says, else by its
// tokens; null for not known.
function compactLeft(n, d) {
  if (n && n.compactLeft !== undefined) return n.compactLeft;
  return d.compactAt > 0 && d.context !== undefined ? Math.max(0, Math.round((1 - d.context / d.compactAt) * 100)) : null;
}
// What is used of an AI tool's plan, for each span of time it counts: the ones
// that have not begun anew since it was told, their names, and when they do.
const liveLimits = limits => (Array.isArray(limits) ? limits : []).filter(l => l.resetsAt > Date.now());
const isWeek = l => l.minutes >= 7 * 24 * 60, spanName = l => isWeek(l) ? "week" : "session";
const resetTime = l => new Date(l.resetsAt).toLocaleString([], { weekday: "short", month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });
// One as a bar, filled as far as it is used, between its name and the percent.
function limitBar(l) {
  const used = Math.round(l.used), s = el("span", used >= 90 ? "lim low" : "lim"), bar = el("i"), full = el("u");
  full.style.width = Math.min(100, used) + "%"; bar.append(full);
  s.append(el("span", null, spanName(l)), bar, el("span", null, used + "%"));
  return s;
}
// As the details show it: a bar for each, and when it resets.
function drawLimits(limits, talk) {
  const live = liveLimits(limits);
  if (!live.length) return;
  const t = el("div", "limits");
  for (const l of live) { const c = el("div"); c.append(limitBar(l), el("div", "resets", "Resets " + resetTime(l))); t.append(c); }
  talk.append(el("h4", null, "Plan usage"), t, el("div", "src", "As of its last answer."));
}
// One of the details of `id` that leads somewhere (`place`, Dashboard._open).
function placeLink(id, place, text, title) {
  const b = el("button", "to", text); b.title = title;
  b.onclick = ev => { const card = shownCard(id); if (card) ask(ev, { do: "open", id, place, outside: ev.metaKey, ...placeBeside(card) }); };
  return b;
}
// The git repository the pane's folder is in: its branch, said to have changes
// not committed while it has, its pull request, and where its remote is;
// nothing for a folder in none. That folder itself leads to Finder.
function drawGit(id) {
  const g = gits[id], box = $("git"); box.textContent = "";
  const folder = $("dl").querySelector(".folder");
  if (folder) folder.replaceChildren(g && g.folder ? placeLink(id, "folder", folder.textContent, "Open in Finder") : folder.textContent);
  if (!g || !g.branch) return;
  const dl = el("dl"), branch = el("dd", null, g.page ? undefined : g.branch), web = " in a web pane. Command-click for your browser";
  if (g.page) branch.append(placeLink(id, "branch", g.branch, "Open its page" + web));
  if (g.dirty) branch.append(el("small", "dirty", "changes not committed"));
  dl.append(el("dt", null, "Branch"), branch);
  if (g.pull) { const pull = el("dd"); pull.append(placeLink(id, "pull", "#" + g.pull, "Open it" + web)); dl.append(el("dt", null, "Pull request"), pull); }
  if (g.remote) dl.append(el("dt", null, "Remote"), el("dd", null, g.remote));
  box.append(el("h4", null, "Git"), dl);
}
function onGit(g) {
  if (!g || !byId[g.id]) return;
  gits[g.id] = g;
  if (picked === g.id && $("drawer").classList.contains("open")) drawGit(g.id);
}
// The last answer has the room the rest of the details leaves, and no less than
// its least height (dashboard.html .say.ai), scrolling in it.
function fitAnswer() {
  const box = document.querySelector("#talk .say.ai"), room = document.querySelector(".drawer .scroll"); if (!box) return;
  box.style.maxHeight = "";
  const spare = room.clientHeight - (room.lastElementChild.getBoundingClientRect().bottom - room.getBoundingClientRect().top + room.scrollTop);
  if (spare > 1) box.style.maxHeight = parseFloat(getComputedStyle(box).maxHeight) + Math.floor(spare) + "px";
}
{
  const sizes = new ResizeObserver(fitAnswer), room = document.querySelector(".drawer .scroll");
  for (const e of [room, ...room.children]) sizes.observe(e);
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
// In the color of its way, in or out, back to its own. Another glow under
// way gives way first: the color it ends at is the part's own.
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
  const added = [];
  lines.forEach((e, i) => {
    let li = rows.get(e);
    if (!li) added.push(li = logRow(e));
    if (ul.children[i] !== li) ul.insertBefore(li, ul.children[i] || null);
    const changed = fillRow(li);
    if (ease && rows.has(e)) for (const part of changed) glow(part, e.dir);
  });
  if (!tops) return;
  for (const li of added) li.animate([{ opacity: 0, transform: "translateY(-6px)", background: "rgba(61,220,132,.12)" }, { opacity: 1, transform: "none", background: "transparent" }], { duration: 400, easing: EASE });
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
// moves on; their log is drawn as a line is added to it (onEvent).
function keepDrawing() {
  const on = shown && !!picked && $("drawer").classList.contains("open");
  if (on && !tick) tick = setInterval(() => { if (picked) drawFlow(picked); }, 1000);
  else if (!on && tick) { clearInterval(tick); tick = 0; }
}
// The person's click on a card, or on its button: its details, as they are when
// it is picked already.
function pick(ev, id) {
  noLongerFresh(id);
  if (picked !== id || !$("drawer").classList.contains("open") || closing) openDrawer(id, ev);
}
// The details of `id`: asked for of the app on the person's click (ev); from
// the app's own pick, they are already being read.
function openDrawer(id, ev) {
  const was = $("drawer").classList.contains("open") && !closing ? $("drawer").dataset.id : null; picked = id;
  $("drawer").dataset.id = id;
  for (const e of document.querySelectorAll(".n")) e.classList.toggle("picked", e.dataset.id === id);
  lightWires();
  if (was !== id) closeChoices();
  if (was !== id && ev) { if ($("qp") && $("qp").dataset.id !== id) closePrompt(); ask(ev, { do: "pick", id }); }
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
  lightWires(); placeQuick(); closeChoices(); closePrompt(); logOf = null;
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

// ---- the menu ----
// A right click or a Control-click anywhere in the page opens the app's menu
// (DashboardView), never WebKit's, whose Reload, AutoFill and the rest are of
// no use here: over a pane's card, to go to it, as the details' button does,
// to make it its tab's Orchestrator, or no longer, when it can be, and to
// close it, asked first; on the background, for a new pane in the tab whose
// group or view that is, or to close that tab, asked first, or, over all the
// work and outside its groups, for a new tab; over text picked in the details,
// to copy it. The app checks the card is one of the model's.
addEventListener("contextmenu", ev => {
  ev.preventDefault();
  const t = ev.target instanceof Element ? ev.target : null;
  const button = t && t.closest(".qbtn"), of = button && button.dataset.id;
  if (button && isSession(byId[of])) { openChoices(of); return; }
  const card = t && t.closest(".n"), field = t && t.closest("textarea");
  const id = card && card.dataset.id !== YOU.id ? card.dataset.id || "" : "";
  // Only over what is picked, as WebKit's own menu has it.
  const s = getSelection();
  const selected = field ? field.selectionStart !== field.selectionEnd : !!s.rangeCount && !s.isCollapsed && !!s.toString().trim()
    && [...s.getRangeAt(0).getClientRects()].some(r => ev.clientX >= r.left && ev.clientX <= r.right && ev.clientY >= r.top && ev.clientY <= r.bottom);
  const back = !!t && !!t.closest("#canvas") && !t.closest(".n, button");
  const group = back && t.closest(".group[data-tab]");
  const tab = !back ? "" : view !== "all" ? view : group ? group.dataset.tab : "";
  ask(ev, { do: "menu", id, tab, newTab: back && !tab, editable: !!field, selected, x: ev.clientX, y: ev.clientY });
}, true);
// A Control-click is the Mac's right click: it opens the menu and nothing else.
// WebKit still sends its click once the page has kept its own menu away.
addEventListener("click", ev => { if (ev.ctrlKey) { ev.stopPropagation(); ev.preventDefault(); } }, true);
// A double click on a card goes to its pane, and one on the card of a file an
// AI tool uses shows that file in Finder. To the one its first click was on:
// that shows its details, which may put another thing under the second, and a
// file's card goes, or has another file, by itself.
let clicked = null;   // what to ask for at the second
addEventListener("click", ev => {
  if (ev.ctrlKey || justDragged) { clicked = null; return; }
  // The card of what an AI tool uses is no pane's: nothing is picked by a click
  // on it, and what is picked stays so.
  const use = uses.find(k => k.e.contains(ev.target));
  if (use) ev.stopPropagation();
  if (ev.detail === 1) { const card = ev.target.closest("#groups .n:not(.you)"); clicked = use ? use.path ? { do: "finder", path: use.path } : null : card ? { do: "go", id: card.dataset.id } : null; }
  else if (ev.detail === 2 && clicked) { ev.stopPropagation(); ask(ev, clicked); clicked = null; }
}, true);

// ---- views ----
// The person goes to a view: the app is told, which selects a tab of its own
// window as the tab bar does.
function setView(ev, tab) {
  if (view === tab) return;
  view = tab; came = []; picked = null; closeDrawer(); draw();
  ask(ev, { do: "view", view: tab });
}
function goAll(ev) { setView(ev, "all"); }
// The button over a tab's cards says where it leads, which is known only once
// they are drawn (pickTab).
function nameBack() {
  const back = document.querySelector("#groups .back"), last = tabById[came[came.length - 1]];
  if (back) back.title = "Back to " + (last ? last.name : "all tabs");
}
// To the tab it came from, else to all of them.
function goBack(ev) {
  const last = tabById[came[came.length - 1]], left = came.slice(0, -1);
  if (!last) { goAll(ev); return; }
  setView(ev, last.id); came = left; drawCrumb();
}
// A pane of another tab, picked in that tab's view, with the way back here,
// unless that is a tab it came through: a step back to it then.
function pickTab(ev, tab, id) {
  const at = came.indexOf(tab), left = view === tab ? came : at >= 0 ? came.slice(0, at) : [...came, view];
  setView(ev, tab); came = left; drawCrumb();
  openDrawer(id, ev);
}
addEventListener("keydown", e => {
  if (e.key !== "Escape") return;
  if (document.querySelector(".choices")) { closeChoices(); return; }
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
  if (!on) { clearDots(); clearLinks(); wireUses(); animating++; if (document.querySelector("#groups .n[data-away=visit]")) redraw(); }
  else if (opened) setTimeout(wire, 0);
  keepDrawing();
}
// Opened in the view `tab` ("all" or a tab's id) with the pane `id` picked,
// its details shown, or none for "": the tab in front and the pane focused
// there, as the app opens it (Dashboard.setOpen), or the view and pane it
// showed, at a page loaded again (onPageLoaded); drawn so at once rather than
// eased over from the view it was left in. A pane or tab not in the model
// given just before is none, a tab all the work. Each view is as it was left:
// at its zoom, scrolled where it was, the cards where they were moved. The
// model has let go of a pane gone meanwhile, its details with it (setModel).
function onOpen(tab, id) {
  clearDots();
  if (!opened) { opened = true; view = "all"; }
  if (id && byId[id]) tab = byId[id].tab; else id = null;
  if (tab !== "all" && !tabById[tab]) tab = "all";
  // The pane still picked, in another view, keeps its details open rather
  // than have them closed and opened again.
  if (view !== tab) { view = tab; came = []; if (!id || id !== picked) { picked = null; closeDrawer(null, true); } }
  else if (!id) closeDrawer(null, true);
  if (shownView !== view) {
    leave(shownView); shownView = view;
    // Details kept open from the view left: this one laid out as they find
    // it, not as they found that one (setCovered).
    const kept = covered; covered = narrowed = 0;
    // Nor with the places cards were moving to there.
    movingUntil = 0; goal = null;
    render(); arrive();
    if (kept) setCovered(kept, 0);
  }
  // its card in sight also where its details stayed open (above)
  if (id) { openDrawer(id); bringIntoView(id, true); }
  // A prompt being written is as it was, under its card.
  const p = $("qp"), card = p && shownCard(p.dataset.id);
  if (card) { placePrompt(p, card); p.querySelector("textarea").focus(); } else closePrompt();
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
  if (view !== tab) { view = tab; came = []; picked = null; closeDrawer(); draw(); }
  if (id && byId[id]) openDrawer(id);
}
// A pane the person just made: picked in the view shown, or in its tab's with
// the way back when that is another tab's, brought into sight once it is drawn
// and in its place, and a terminal's standing out for a while, or until it is
// clicked.
const FRESH_LASTS = 10000;
function noLongerFresh(id) {
  fresh.delete(id);
  const card = shownCard(id); if (card) card.classList.remove("fresh");
}
function onFresh(id, opened) {
  if (!byId[id]) return;
  if (!opened && ["ai", "shell"].includes(byId[id].kind)) { fresh.add(id); setTimeout(noLongerFresh, FRESH_LASTS, id); }
  const tab = byId[id].tab;
  if (view !== "all" && view !== tab) { came.push(view); view = tab; picked = null; closeDrawer(); draw(); }
  openDrawer(id);
  let looks = 40;
  (function look() {
    if (picked !== id || !looks--) return;
    const card = shownCard(id);
    if (card && fresh.has(id)) card.classList.add("fresh");
    if (card && performance.now() > movingUntil) bringIntoView(id); else setTimeout(look, 100);
  })();
}
window.dashboard = msg => {
  if (!msg || typeof msg !== "object") return;
  if ("shown" in msg) setShown(!!msg.shown);
  if (msg.model) setModel(msg.model);
  if (msg.open === true) onOpen(String(msg.view), msg.pick ? String(msg.pick) : null);
  else if (msg.open === false) {
    swing(false);
    fresh.clear(); for (const e of document.querySelectorAll(".n.fresh")) e.classList.remove("fresh");
  }
  if (opened && msg.view && msg.open !== true) onView(String(msg.view));
  if (opened && msg.pick && msg.open !== true && byId[msg.pick]) onView(byId[msg.pick].tab, String(msg.pick));
  // Where the pointer is while another window has the keyboard, WebKit telling
  // the page nothing of it then; null once it has left.
  if ("pointer" in msg) hoverOver(msg.pointer ? document.elementFromPoint(msg.pointer.x, msg.pointer.y) : null);
  if (opened && msg.pinch) onPinch(msg.pinch);
  if (msg.windowsAt) windowsAt = msg.windowsAt;
  if (msg.sent) onSent(msg.sent);
  if (msg.windows) onWindows(msg.windows.map(String));
  if (opened && msg.fresh) onFresh(String(msg.fresh), msg.opened);
  if (Array.isArray(msg.events)) for (const e of msg.events) onEvent(e);
  if (Array.isArray(msg.links)) for (const l of msg.links) onLink(l);
  if (Array.isArray(msg.uses)) onUses(msg.uses);
  if (Array.isArray(msg.ais)) onAis(msg.ais);
  if (msg.details) onDetails(msg.details);
  if (msg.git) onGit(msg.git);
  if (opened && msg.zoom === "fit") fit();
  else if (opened && (msg.zoom === "in" || msg.zoom === "out")) zoomStep(msg.zoom === "in" ? 1 : -1);
};
})();
