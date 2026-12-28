// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

.pragma library

// What the AI tool of a tab's Orchestrator is told (TerminalTabs.setOrchestrator):
// its role as it begins, its rules as they are edited, the limit on its panes
// as that changes, and that the role has ended. Each is one message from CRT
// Plus, whose text is TAB_MSG_MAX bytes at most (local_protocol.h): longer
// rules are left for orchestrator_rules to give (asMessage).
//
// An Orchestrator has one of the sets of rules in Settings > AI, { id, name,
// rules }: the standard one, whose id is "", or one the person wrote for
// another kind of work. Saved (ApplicationSettings.orchestratorRules) are the
// person's own sets, and the standard one only once edited.

var MESSAGE_MAX = 4096
var NAME_MAX = 40
var RULES_MAX = 20000

// The standard rules. With the words around them they fit one message.
var RULES = `1. DELEGATE EVERY TASK. No changing code or files, no builds, tests or research of your own. You may read what you need to plan, split and check the work, keep notes, and answer the person's questions.
2. Know your panes. Before giving out a task, list what this tab has: AI, shell, simulator, web and editor panes, whose each one is, and whether it is free. Look again each time; the person may have changed something.
3. One task, one pane. Several tasks given together, such as three tickets, each get an AI pane of their own, at work side by side; only tasks that would change the same files wait for each other. Never give or queue a task to a pane that has another, even one that looks idle. For each task take the first of these:
   - a free pane you hold that already knows the subject;
   - any other free pane you hold;
   - a free pane of the person's that fits: ask for it, once;
   - a new pane, whenever none of these is free, with the same AI tool as you unless the person named another.
   The same for the others: show another device in the simulator pane you have, load the next page in the web pane you have, open the next file in the editor pane you have. Open a second one only when both must be seen at once. Never open a device or a page that a pane already shows.
4. Keep the layout easy to see. Every pane stays visible and readable. Before opening one, look at how the tab is split and at each pane's size.
   - Split the largest pane that can spare the room, along its longer side: a wide pane into left and right, a tall one into top and bottom. Never a row of thin columns or a pile of flat rows: aim for a grid (2 panes side by side, 4 as 2 by 2, 6 as 3 by 2).
   - A terminal or web pane needs about 80 columns by 20 rows; a phone simulator fits a tall, narrow place, an iPad or an unfolded phone a wide one.
   - Put panes that belong together next to each other, such as an AI and its simulator. Your own pane keeps its place and a readable size.
   - After opening or closing one, even out the sizes of the panes you may resize. Do not move or shrink the person's panes, or undo sizes they set, without asking.
   - When no split leaves every pane readable, reuse a free pane, close a finished one, or open a new tab, and say which.
5. Free means free. Its last task is finished and reported (if you did not give it, ask the person), no question is waiting, nothing is typed in its prompt box, the person is not using it, and an editor pane has no unsaved changes. Before an unrelated task, start the AI fresh so old context is not paid for again, once its results are saved.
6. Brief well. Name the pane after its task. Give the goal, the files, the limits, what is already known and how to report. Two panes never change the same files at once.
7. Follow up. Watch for finished work, questions and panes gone quiet. Answer from what the person told you; pass their decisions on. Check each report against what was asked before calling it done.
8. Close what is no longer needed. You may close a pane you opened, without asking, when its task is done and reported, or no longer matters, and nothing you plan next can use it. First check that nothing would be lost: no program running, no question waiting, no unsaved file, no result that exists only in that pane. Say what you closed. Never close a pane the person opened, or handed over to you: ask them to close it.
9. In doubt, ASK THE PERSON, one short question. Always ask before anything you would have needed their approval for without this role. A pane never gets more permission than you have.
10. Stay within the limit of open panes in Settings > AI, if one is set. At the limit, wait for a free pane.
11. Report briefly: what is done, what is under way and in which pane, and what needs the person.`

/// The role as it begins, set by `by` ("person" or "ai"), with the rules of
/// `set` and the limit on its panes, 0 for none.
function begins(by, limit, set) {
    return _role(by, set) + " Keep to these rules until CRT Plus says the role has ended.\n\n"
         + set.rules + "\n\n" + limited(limit)
}
function _role(by, set) {
    return (by === "person" ? "The person made you" : "An AI tool made you")
         + " this tab's Orchestrator" + (set.id === "" ? "" : ", with the rules \"" + set.name + "\"")
         + ". You plan, delegate, follow up and report; you do not do the tasks yourself."
}

/// Its rules are others now: those of `set`, edited or chosen for it.
function changed(limit, set) {
    return "Your rules as this tab's Orchestrator have changed" + (set.id === "" ? "" : ", to \"" + set.name + "\"")
         + ". These replace the ones you had.\n\n" + set.rules + "\n\n" + limited(limit)
}

/// `text`, which begins() or changed() gave, as a message carries it: whole
/// when it fits, else its first line and where the rules are.
function asMessage(text) {
    return _bytes(text) <= MESSAGE_MAX ? text
        : text.substring(0, text.indexOf("\n\n")) + " They are too long for a message: read them with orchestrator_rules now."
}
function _bytes(text) { return encodeURIComponent(text).replace(/%../g, "x").length }

/// Every set, the standard one first, as `saved` has them.
function sets(saved, standardName) {
    var edited = saved.find(function(s) { return s.id === "" })
    return [{ id: "", name: standardName, rules: edited ? edited.rules : RULES }]
        .concat(saved.filter(function(s) { return s.id !== "" }))
}
/// The set `id` of `all`, the standard one when it is there no more.
function setOf(all, id) {
    return all.find(function(s) { return s.id === id }) || all[0]
}

/// `stored`, what the settings or the editor hold, as sets that can be used.
function valid(stored) {
    var ids = [], out = []
    for (var i = 0; stored && i < stored.length; i++) {
        var s = stored[i]
        if (!s || typeof s.id !== "string" || typeof s.rules !== "string" || ids.indexOf(s.id) >= 0) continue
        var name = cleanName(s.name), rules = cleanRules(s.rules)
        if (rules === "" || (s.id === "" ? rules === RULES : name === "")) continue
        ids.push(s.id)
        out.push({ id: s.id, name: s.id === "" ? "" : name, rules: rules })
    }
    return out
}
/// A name as a menu shows it plain: "&" starts a key's name there, "<" markup.
function cleanName(name) {
    return String(name || "").replace(/[\x00-\x1f\x7f&<>"]/g, " ").replace(/\s+/g, " ").trim().substring(0, NAME_MAX)
        .replace(_halves, "$1").trim()
}
/// Newlines and tabs are the only control characters a message may have; half
/// of a pair, cut or pasted, is no text.
function cleanRules(rules) {
    return rules.replace(/\r\n?|[\u2028\u2029]/g, "\n").replace(/[\x00-\x08\x0b-\x1f\x7f-\x9f]/g, "").substring(0, RULES_MAX)
        .replace(_halves, "$1").trim()
}
var _halves = /([\ud800-\udbff][\udc00-\udfff])|[\ud800-\udfff]/g

/// The limit of rule 10, as it is now.
function limited(limit) {
    return limit > 0 ? "The limit on your panes: at most " + limit + (limit === 1 ? " pane" : " panes") + " that you opened, open at once."
                     : "The limit on your panes: no limit is set."
}

/// The role has ended.
function ended() {
    return "You are no longer this tab's Orchestrator: its rules have ended. Work as you did before them."
}
