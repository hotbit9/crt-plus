// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The prompts sent to an AI tool that its transcript has no turn of yet: on
// their way to it, or waiting in its queue, each gone as its turn is read. For
// a pane's Chat View (RepliesView), which draws them, and for its chat on
// remote clients (ChatFeed).
import QtQuick
import "LastTurn.js" as LastTurn
import "PictureMarks.js" as PictureMarks
import "SlashCommands.js" as SlashCommands

Item {
    id: prompts
    visible: false

    /// The terminal the tool runs in (a TerminalContainer); null for none.
    property QtObject terminal: null
    property string tool: ""
    /// The session its transcript is of; "" for none yet.
    property string session: ""
    /// The turns read of it: a ListModel of rows as RepliesView's.
    property ListModel turns: null
    /// The prompt sent at `since` has its turn, at `at` in the transcript;
    /// then, or with no turn of its own, it is gone.
    signal settled(real since, real at)
    signal dropped(real since)
    /// The /compact sent started, at `from`.
    signal compactStarted(real from)
    /// It is done, called off or gone.
    signal compactEnded()

    // Prompts sent from the box, the first first, each shown until its turn
    // is read (settle): { text, after, since, queued, wasQueued, leftAt,
    // command, pictures }, `after` the newest turn's `at` as it was sent, or of the turn
    // of one sent before it, `since` when it was sent, its card's time,
    // `queued` while it waits in the tool's queue
    // (AiSessionLookup's "queued"), `wasQueued` once it has, `leftAt` when it
    // left the queue, 0 before, `command` for a slash command, `pictures` the files of its
    // pictures by their marks' numbers, as JSON, "" for none.
    // Those that wait are drawn below Now, which is of the turn before them.
    ListModel {
        id: sent
        onCountChanged: prompts._readCompact()
    }
    readonly property alias model: sent
    /// How many of them wait in the queue; those that do not are on their way.
    property int queuedCount: 0
    readonly property bool onItsWay: sent.count > queuedCount
    /// When the last of them was sent, ms since the epoch; 0 for none.
    function lastSentAt() { return sent.count > 0 ? sent.get(sent.count - 1).since : 0 }
    // When the /compact sent, out of the queue, started; -1 while there is
    // none. Claude Code writes nothing of one until it is done, a minute or
    // more later (of 108 measured, 76 s the median, 209 s the longest), and
    // need not be seen to work meanwhile: Now says it compacts, its clock
    // from then, its card waits for it (tick), and its transcript is read
    // until it comes (TurnFollower.expects).
    property real compactFrom: -1
    // A /compact runs, sent from the view or typed into the terminal: what
    // waits in the tool's queue meanwhile has no words (its read's
    // "queued"), which nothing else waits with.
    property bool queueCompacts: false
    readonly property bool compacting: compactFrom > 0 || queueCompacts
    function _isCompact(e) {
        var command = e.command ? SlashCommands.parse(e.text) : null
        return !!command && command.name === "compact"
    }
    function _readCompact() {
        var from = -1
        for (var i = 0; i < sent.count && from < 0; i++) {
            var e = sent.get(i)
            if (!e.queued && _isCompact(e)) from = Math.max(e.since, e.leftAt)
        }
        if (from === compactFrom) return
        var ended = compactFrom > 0 && from < 0
        compactFrom = from
        if (from > 0) compactStarted(from)
        else if (ended) compactEnded()
    }
    // The pane keeps those not read as turns yet for a view made again in
    // this one's place (TerminalContainer.repliesSent), for the session they
    // went to.
    function keep() {
        if (!terminal) return
        var rows = []
        for (var i = 0; i < sent.count; i++) {
            var e = sent.get(i)
            rows.push({ text: e.text, after: e.after, since: e.since, queued: e.queued, wasQueued: e.wasQueued,
                        leftAt: e.leftAt, command: e.command, pictures: e.pictures || "" })
        }
        terminal.repliesSent = rows.length > 0 ? { session: session, rows: rows, workedAt: workedAt } : null
    }
    function takeBack() {
        var kept = terminal ? terminal.repliesSent : null
        if (!kept) return
        terminal.repliesSent = null
        if (kept.session !== session) return
        workedAt = kept.workedAt
        queuedCount = kept.rows.filter(function(e) { return e.queued }).length
        for (var i = 0; i < kept.rows.length; i++) {
            sent.append(kept.rows[i])
            if (kept.rows[i].command && !SlashCommands.recorded(tool)) commandsWait.start()
        }
    }
    // When the tool was last seen to work, for a prompt that it stopped
    // without taking.
    property real workedAt: 0

    /// `text` as its card shows it: its pictures' marks with no number, which
    /// the tool gives them, its turn having it.
    function unnumbered(text) { return PictureMarks.numbered(text).replace(/\[Image #\d+\]/g, "[Image]") }
    function _drop(i) {
        if (sent.get(i).queued) queuedCount--
        dropped(sent.get(i).since)
        sent.remove(i)
    }
    // A slash command sent to a tool whose transcript has none
    // (SlashCommands.recorded): gone 3 s after it was sent, or left the
    // queue, as the tool took it at once. One sent to another goes as its
    // command is read (settle), or a while after the tool stopped
    // (tick), as one it does not know may never be.
    Timer {
        id: commandsWait
        interval: 1000
        repeat: true
        onTriggered: {
            var now = Date.now(), left = false
            for (var i = sent.count - 1; i >= 0; i--) {
                var e = sent.get(i)
                if (!e.command) continue
                if (!e.queued && now - Math.max(e.since, e.leftAt) >= 3000) prompts._drop(i)
                else left = true
            }
            if (!left) stop()
        }
    }
    /// Whether a prompt of `text` sent from the box is drawn as having waited
    /// in the tool's queue: the card of its turn, read now, takes the place of
    /// one already in sight, whole at once, not one new to the view coming in.
    function waitedInQueue(text) {
        var words = PictureMarks.plain(text)
        for (var i = 0; i < sent.count; i++)
            if (sent.get(i).wasQueued && PictureMarks.plain(sent.get(i).text) === words) return true
        return false
    }
    /// The prompts sent, after a read of the transcript, `queued` the words of
    /// what waits in the tool's queue, `queuedAt` when each went in: each one
    /// that waits there marked so (one sent of the same words for each, of
    /// several the one sent closest before it went in, else,
    /// for one the tool wrote with no words, as Claude Code does while it
    /// compacts, the one sent closest before it went in, but the /compact);
    /// gone, one whose turn has come:
    /// a turn or a slash command read since it was sent, of its words, else,
    /// but for a slash command, the first turn since that none sent claims, as
    /// one whose words the tool writes its own way comes;
    /// and one that waited and waits no more with no turn of its own 3 s on
    /// (taken back to the tool's prompt to edit), but for `commandTaken`, the
    /// slash command the tool took and runs. A slash command to a tool
    /// that does not write its commands goes in a while (commandsWait).
    function settle(queued, queuedAt, commandTaken) {
        if (sent.count === 0) return
        var waiting = queued.map(function(q) { return PictureMarks.plain(LastTurn.unpasted(q)) })
        var now = Date.now()
        var count = 0, i, j
        var waits = []
        for (i = 0; i < sent.count; i++) waits.push(false)
        for (j = 0; j < waiting.length; j++) {
            var same = waiting[j] === "" ? -1 : _sameWords(waiting[j], queuedAt[j], waits)
            if (same < 0) continue
            waits[same] = true
            waiting[j] = null
        }
        for (j = 0; j < waiting.length; j++) {
            if (waiting[j] === "") {
                var claims = _sentBefore(queuedAt[j], waits)
                if (claims >= 0) waits[claims] = true
            }
        }
        for (i = 0; i < sent.count; i++) {
            if (sent.get(i).queued !== waits[i]) sent.setProperty(i, "queued", waits[i])
            if (waits[i]) {
                count++
                if (!sent.get(i).wasQueued) sent.setProperty(i, "wasQueued", true)
                if (sent.get(i).leftAt !== 0) sent.setProperty(i, "leftAt", 0)
            } else if (sent.get(i).wasQueued && sent.get(i).leftAt === 0) {
                sent.setProperty(i, "leftAt", now)
            }
        }
        queuedCount = count
        var newer = []
        for (i = 0; i < turns.count; i++) {
            var row = turns.get(i)
            if (row.mine && row.at > sent.get(0).after)
                newer.push({ at: row.at, words: PictureMarks.plain(row.text), taken: false, command: row.command })
        }
        var gone = []
        // The tool takes prompts in the order they went: the turn of one
        // comes before those of all sent after it, which a turn read in a
        // later read, theirs to claim no more, must not settle.
        function taken(i, at) {
            gone.push(i)
            settled(sent.get(i).since, at)
            for (var k = i + 1; k < sent.count; k++)
                if (sent.get(k).after < at) sent.setProperty(k, "after", at)
        }
        for (i = 0; i < sent.count; i++) {
            var e = sent.get(i)
            if (e.queued) continue
            for (j = 0; j < newer.length; j++) {
                if (!newer[j].taken && newer[j].at > e.after && newer[j].words === PictureMarks.plain(e.text)) {
                    newer[j].taken = true
                    taken(i, newer[j].at)
                    break
                }
            }
        }
        for (i = 0; i < sent.count; i++) {
            if (sent.get(i).queued || gone.indexOf(i) >= 0) continue
            for (j = 0; j < newer.length && !sent.get(i).command; j++) {
                if (!newer[j].taken && !newer[j].command && newer[j].at > sent.get(i).after) {
                    newer[j].taken = true
                    taken(i, newer[j].at)
                    break
                }
            }
            var runs = sent.get(i).command && PictureMarks.plain(sent.get(i).text) === PictureMarks.plain(commandTaken)
            if (gone.indexOf(i) < 0 && !runs && sent.get(i).leftAt > 0 && now - sent.get(i).leftAt > 3000) gone.push(i)
        }
        gone.sort(function(x, y) { return y - x })
        for (i = 0; i < gone.length; i++) _drop(gone[i])
        // One left the queue: a /compact starts then.
        _readCompact()
    }
    // The prompt sent of `words`, as compared, that a queue entry gone in at
    // `at` stands for: of those not `taken`, the last sent before it, else
    // the first; -1 for none.
    function _sameWords(words, at, taken) {
        var first = -1, last = -1
        for (var i = 0; i < sent.count; i++) {
            if (taken[i] || PictureMarks.plain(sent.get(i).text) !== words) continue
            if (first < 0) first = i
            if (sent.get(i).since <= at) last = i
        }
        return last >= 0 ? last : first
    }
    /// The prompt sent that a queue entry with no words, gone in at `at` (ms),
    /// stands for: of those not `taken`, the one sent closest before it (its
    /// time is taken before its keys go, on the same clock), at most 15 s
    /// before (a prompt with pictures takes a while to go), not the /compact,
    /// not one that left the queue already, nor one whose turn is read; -1
    /// for none, as for a prompt typed into the terminal.
    function _sentBefore(at, taken) {
        if (!(at > 0)) return -1
        var best = -1
        for (var i = 0; i < sent.count; i++) {
            var e = sent.get(i)
            if (taken[i] || _isCompact(e) || e.leftAt > 0 || e.since > at || at - e.since > 15000) continue
            if (best >= 0 && sent.get(best).since >= e.since) continue
            var words = PictureMarks.plain(e.text), read = false
            for (var k = turns.count - 1; k >= 0 && !read; k--) {
                var row = turns.get(k)
                read = row.mine && row.at > e.after && PictureMarks.plain(row.text) === words
            }
            if (!read) best = i
        }
        return best
    }

    /// A prompt of `text` sent now, after the newest turn read, with the
    /// `pictures` it names, if any (sent's): its `since`, no other's.
    function add(text, pictures) {
        var command = SlashCommands.parse(text), since = Date.now()
        if (sent.count > 0) since = Math.max(since, sent.get(sent.count - 1).since + 1)
        sent.append({ text: text.trim(), after: turns.count > 0 ? turns.get(turns.count - 1).at : -1,
                      since: since, queued: false, wasQueued: false, leftAt: 0, command: command !== null, pictures: pictures || "" })
        if (command && !SlashCommands.recorded(tool)) commandsWait.start()
        return since
    }
    /// The one sent at `since` did not go after all.
    function takeOut(since) {
        for (var i = sent.count - 1; i >= 0; i--)
            if (sent.get(i).since === since) _drop(i)
    }
    /// Those that wait in the queue, the first first: { text, pictures }.
    function waiting() {
        var out = []
        for (var i = 0; i < sent.count; i++) {
            var e = sent.get(i)
            if (e.queued) out.push({ text: e.text, pictures: e.pictures ? JSON.parse(e.pictures) : ({}) })
        }
        return out
    }
    /// Those that wait whose words are in `text`: taken back to edit.
    function takeOutQueued(text) {
        var words = PictureMarks.plain(text)
        for (var i = sent.count - 1; i >= 0; i--)
            if (sent.get(i).queued && words.indexOf(PictureMarks.plain(sent.get(i).text)) >= 0) _drop(i)
    }
    /// Another session: where a prompt was sent is of the transcript before; a
    /// command sent there was of its session (/clear, /resume), which has gone.
    function otherSession() {
        for (var i = sent.count - 1; i >= 0; i--) {
            if (sent.get(i).command) _drop(i)
            else sent.setProperty(i, "after", -1)
        }
    }
    /// A prompt the tool gave back (readTurns' "withdrawn"), sent before the
    /// tool wrote it: no turn of its will settle it.
    function withdraw(gone) {
        var words = PictureMarks.plain(LastTurn.unpasted(gone.prompt))
        for (var i = sent.count - 1; i >= 0; i--) {
            var e = sent.get(i)
            if (!e.queued && !e.command && gone.when > 0 && e.since <= gone.when && PictureMarks.plain(e.text) === words) _drop(i)
        }
    }
    /// Each second, `works` whether the tool does: one is gone a while after
    /// the tool stopped without its turn, also one still in a queue that a
    /// tool which has stopped would have taken, but not while it compacts,
    /// its title at rest; a /compact once it would surely have been done.
    function tick(works) {
        var now = Date.now()
        if (works || compacting) workedAt = now
        if (works) return
        for (var i = sent.count - 1; i >= 0; i--) {
            var e = sent.get(i), from = Math.max(e.since, e.leftAt)
            if (_isCompact(e) ? now - from > 600000 : now - from > 30000 && now - workedAt > 30000) _drop(i)
        }
    }
}
