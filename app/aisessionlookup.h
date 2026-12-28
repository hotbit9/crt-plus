/*******************************************************************************
* Copyright (c) 2026 "Alex Fabri"
* https://crtplus.fromhelloworld.com
* https://github.com/hotbit9/crt-plus
*
* This file is part of CRT Plus.
*
* CRT Plus is free software: you can redistribute it and/or modify
* it under the terms of the GNU General Public License as published by
* the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
* GNU General Public License for more details.
*
* You should have received a copy of the GNU General Public License
* along with this program.  If not, see <http://www.gnu.org/licenses/>.
*******************************************************************************/
#ifndef AISESSIONLOOKUP_H
#define AISESSIONLOOKUP_H

#include <QHash>
#include <QMutex>
#include <QObject>
#include <QString>
#include <QThreadPool>
#include <QVariantMap>

/// Tells which session an AI command-line program running in a terminal is
/// in, so the note window can show its ID and folder and offer to resume it.
/// It reads the files each program keeps in the person's home folder and the
/// ones its processes hold open; it starts nothing and changes none of them.
/// The one thing it does to a program is quitAi(), when the person says so.
///
/// It also keeps the last session seen in each pane across app restarts, in
/// pane-ai-sessions.json in the app's data folder (savedSession() and the
/// six after it), under the pane's daemon session, as the daemon keeps the
/// pane's note, and for a tab's main pane under the tab's id too, as the
/// daemon keeps the tab's note. A pane given a new session takes it along, as
/// it takes its note (PreprocessedTerminal._takeSavedAiSession), and it stays
/// under the old one, as the note does. Only a pane or tab closed for good
/// drops what was kept for it (forgetSession(), forgetTabSession()); nothing
/// is dropped because a launch did not bring a pane or tab back.
class AiSessionLookup : public QObject {
    Q_OBJECT
public:
    explicit AiSessionLookup(QObject *parent = nullptr);
    ~AiSessionLookup() override;

    /// The program the process group `processGroup` runs, as a person would
    /// name it and as crt-sessiond names it: "claude", "zsh" for
    /// a login shell's "-zsh", and for a script run by node, bun or deno the
    /// script: "codex", not "node". Read from the group leader's arguments,
    /// since the process name of Claude Code's own installer copy is its
    /// version ("2.1.300"). Empty when they cannot be read.
    Q_INVOKABLE QString programOf(int processGroup) const;

    /// The shell at its prompt in the foreground of a terminal that last
    /// reported `processGroup` as its foreground process group: the name of
    /// its executable ("zsh"; for /bin/sh, that of the shell it runs, which
    /// /private/var/select/sh names), or an empty string when a line typed
    /// now could reach something else. Read from the kernel now, not from
    /// the report, which is up to two seconds old. The shell must lead the
    /// terminal's session, as the one crt-sessiond starts in a pane does; its
    /// group must be the terminal's foreground group, with nothing else in
    /// it; and its executable -- not its first argument, which any program
    /// can set -- must be a login shell: one /etc/shells lists, or the
    /// person's own. A shell started from the pane's shell is something else
    /// here. A shell running one of its own commands, or reading its startup
    /// files, cannot be told from one at its prompt.
    Q_INVOKABLE QString shellAtPrompt(int processGroup) const;

    /// `text` as one word of a command line for `shell` -- a shell's name, as
    /// shellAtPrompt() gives it, or its path -- that the shell takes as it
    /// is, typed at its prompt or run by a new terminal, which expands the
    /// $VARIABLEs of the command it starts first (ShellCommand::expand). In
    /// single quotes, which keep everything but what each shell reads inside
    /// them; what they cannot keep goes escaped outside them: for every
    /// shell a $, and a ' but in fish, inside whose quotes \' and \\ stand
    /// for ' and \; for csh and tcsh also a ! and a \. For a shell not known
    /// here, `text` itself when it holds only ASCII letters and digits and
    /// _ . / -. An empty string when it cannot be done: for other text in
    /// such a shell, and for text a terminal cannot type as it is -- one
    /// holding a control character, or one that shows as something else
    /// (see saveSession()).
    Q_INVOKABLE QString quotedForShell(const QString &text, const QString &shell) const;

    /// The session of `program` running as the foreground process group
    /// `processGroup` of a terminal. `program` is the name programOf() gives
    /// it: "claude", "codex", "copilot" or "agy". Keys, all strings:
    ///   "program"       `program`
    ///   "sessionId"     the session's ID
    ///   "folder"        the folder the session works in; empty when it is not
    ///                   known, or what was read is not a folder saveSession()
    ///                   would keep
    ///   "resumeCommand" the command that resumes it, run in that folder;
    ///                   empty while it cannot be resumed yet (a Codex session
    ///                   before its first message is saved)
    /// An empty map while the session cannot be told yet (Antigravity CLI
    /// names it only once the first message is sent, and so does Codex when
    /// its shared background server runs it), for such a Codex session while
    /// another Codex CLI in the same folder could have started it, unless it
    /// was resumed by its ID, and for any other program, Gemini CLI among
    /// them.
    Q_INVOKABLE QVariantMap sessionOf(int processGroup, const QString &program) const;

    /// `session`, a map sessionOf() returned, brought up to date with what is
    /// on disk now: a Codex session becomes resumable once its first message
    /// is saved, which can come after the poll last saw it running. The
    /// folder that file names replaces the one `session` has only when
    /// saveSession() would keep it.
    Q_INVOKABLE QVariantMap recheck(const QVariantMap &session) const;

    /// Ask the AI program running as process group `processGroup` to quit,
    /// with SIGTERM to the whole group, once the person has said to. Only
    /// while that group still runs `program` in session `sessionId`, as
    /// programOf() and sessionOf() tell them now: the group a pane last
    /// reported can have ended since, and its number gone to another. Never
    /// group 0 or 1, nor this app's own. True when the signal was sent.
    Q_INVOKABLE bool quitAi(int processGroup, const QString &program,
                            const QString &sessionId) const;

    /// The session kept for the pane running daemon session `paneSessionId`,
    /// with the keys sessionOf() gives, or an empty map. Only the program, the
    /// session's ID and its folder are read from the file, each checked as
    /// saveSession() checks it; the resume command is made here from the
    /// first two, as sessionOf() makes it.
    Q_INVOKABLE QVariantMap savedSession(const QString &paneSessionId);

    /// Since when the session savedSession() gives for `paneSessionId` has
    /// been kept for that pane, in Unix ms: when saveSession() last kept
    /// another session or folder for it. 0 when nothing is kept for it. Read
    /// from what is held, without the look at the disk savedSession() makes
    /// for a Codex session.
    Q_INVOKABLE double savedAtMs(const QString &paneSessionId);

    /// Keep `session`, a map sessionOf() or savedSession() returned, for the
    /// pane running daemon session `paneSessionId`. The file is written at
    /// once, and only when that changes what it holds. A session that cannot
    /// be kept -- a program sessionOf() does not look for, an ID that is not a
    /// UUID, a folder that is not an absolute path, is not valid text, or
    /// holds a control or format character or a line or paragraph separator
    /// -- leaves nothing kept for the pane, as the one kept before is no
    /// longer its last. False when nothing is kept or the write failed.
    Q_INVOKABLE bool saveSession(const QString &paneSessionId, const QVariantMap &session);

    /// Nothing is kept for daemon session `paneSessionId` any more: its pane
    /// has closed for good or has nothing to keep.
    Q_INVOKABLE void forgetSession(const QString &paneSessionId);

    /// The pane that ran daemon session `paneSessionId` runs another one now
    /// and keeps its session under that one (saveSession()). What is kept
    /// under `paneSessionId` stays, as the pane's note stays under it in the
    /// daemon: a launch after a crash, restoring a layout saved before the
    /// pane moved on, finds it there. Once the file is full, such a session
    /// goes before any other. Keeping it for the pane again makes it one like
    /// any other.
    Q_INVOKABLE void supersedeSession(const QString &paneSessionId);

    /// Keep `session` for the tab with id `tabId`, the tab's id a restore
    /// keeps (TerminalTabs' tabUuid), as saveSession() keeps one for a pane:
    /// the session last seen in the tab's main pane. False when nothing is
    /// kept or the write failed.
    Q_INVOKABLE bool saveTabSession(const QString &tabId, const QVariantMap &session);

    /// Nothing is kept for tab `tabId` any more: its main pane, or the tab,
    /// has closed for good.
    Q_INVOKABLE void forgetTabSession(const QString &tabId);

    /// Read what session `sessionId` of `program` -- as sessionOf() gives
    /// them -- keeps of its last turn, from the file the program writes it
    /// to, and give it by turnRead() with `requestId`. Read on a thread of its
    /// own, from the file's end, as Claude Code's grow past a gigabyte; a
    /// request is dropped once a later one of readTurn() is made. Keys, each
    /// only when the file tells it:
    ///   "prompt"        the last prompt, as the person or a tool gave it
    ///   "answer"        the tool's answer to it; while the tool works on it,
    ///                   its answer to the prompt before
    ///   "note"          while it works on it, what it said last on its way
    ///                   to its answer, or what it does with a tool of CRT
    ///                   Plus's until that has ended
    ///   "read", "written"  the tokens the tool's model took in and gave out
    ///                   over the turn
    ///   "context"       the tokens of the conversation at its last step
    ///   "contextWindow" how many it can hold, when the file says
    ///   "compactAt"     Claude Code's: how many of them have it compact the
    ///                   conversation by itself, with its autoCompactWindow
    ///                   set in ~/.claude/settings.json
    ///   "limits"        Codex's and Claude Code's: [{ minutes, used,
    ///                   resetsAt }], how much of its plan's use is gone, in
    ///                   percent, for each span of time it counts, and when
    ///                   that begins anew, in ms. Claude Code's is no
    ///                   session's own, and only there with Settings > AI's
    ///                   switch for it on (crtplus plan-usage)
    ///   "files"         [{ op: "edited" or "read", path }], the last first;
    ///                   relative to `folder` when in it
    ///   "compacted"     Claude Code's: { when, from, to } of the last time it
    ///                   compacted the conversation by itself in the turn: ms
    ///                   since the epoch, and the tokens before and after (0
    ///                   when the file does not say)
    ///   "queued"        Claude Code's: the words of what waits in its queue
    ///                   for it to take, the first first (at most 20): prompts
    ///                   sent while it works, and its own notes; "" for one
    ///                   it wrote with no words (one sent while it compacts)
    ///   "queuedAt"      when each of those went in, ms since the epoch (-1
    ///                   for none): what a prompt with no words is known by
    ///   "commandTaken"  Claude Code's: the slash command it took from its
    ///                   queue and runs, its records not written yet
    ///   "promptAt", "untouched"  Claude Code's: where the turn's prompt is
    ///                   in the file, and whether the turn goes on with
    ///                   nothing of its model's written since that prompt,
    ///                   which a person's Escape then gives back to them
    ///                   (takeBackPrompt())
    /// Gemini CLI's files say nothing of a terminal's session: none is read.
    Q_INVOKABLE void readTurn(int requestId, const QString &program, const QString &sessionId,
                              const QString &folder);

    /// As readTurn(), for a reader that shows every turn, not only the last
    /// (a pane's Chat View): `reader` names it, other than "", which
    /// is readTurn()'s, and a request drops only the waiting ones of the same
    /// reader, so that two that follow their turns at once do not starve each
    /// other. The keys readTurn() gives, and:
    ///   "turns"  [{ at, when, prompt, replies, notes, ended }]: the last turn, and
    ///            up to `earlier` (at most 50) before it that the file still
    ///            has, the oldest first. `at` is where the turn's prompt is in
    ///            the file, in bytes, which names the turn for as long as the
    ///            file only grows, `when` the time its record gives (ms since
    ///            the epoch, -1 for none); `replies` [{ at, when, text,
    ///            woken }] its answers, the oldest first, each named by its
    ///            own `at`: more than one when the tool, woken after it
    ///            answered by something that came in the background
    ///            (`woken`: a task it left running that ended, another
    ///            agent's message), answered that too; `notes` [{ at, when,
    ///            text }] what it said on its way to them, the oldest first
    ///            (at most 200), "note" the last while there is one; `ended`
    ///            whether it has
    ///            ended, answered or stopped; and the last one's `wokenWhen`,
    ///            when something woke the tool after the turn had ended, the
    ///            time of the first record since that did, which it works on
    ///            from, until it answers or stops (-1 for none)
    ///   "withdrawn" [{ at, when, prompt }]: Claude Code's prompts that it
    ///            gave back unanswered in what was read, the oldest first,
    ///            named as turns are, in no turn: one sent again, edited or
    ///            not, in place of the one given back, which the file tells
    ///            once it comes, and one takeBackPrompt() was told of
    ///   "commands" [{ at, when, line, output, outAt }]: Claude Code's slash
    ///            commands that it ran itself since the first of "turns",
    ///            the oldest first (at most 20), no turns of its model's:
    ///            `line` as given ("/effort max"), `output` what it wrote
    ///            back, and `outAt` where, -1 until it has (a command that
    ///            opens a dialog writes as it closes). A compact of its own,
    ///            with no command, is one too, its `line` words with no "/"
    Q_INVOKABLE void readTurns(int requestId, const QString &reader, const QString &program,
                               const QString &sessionId, const QString &folder, int earlier);

    /// The file `program` (a process name) keeps the session `sessionId` in;
    /// "" when there is none. On any thread.
    static QString transcriptOf(const QString &program, const QString &sessionId);

    /// When the Claude Code that `sessionId` runs in was started, in ms; 0 when
    /// none tells. On any thread.
    static qint64 claudeStartedMs(const QString &sessionId);

    /// Claude Code (`program` "claude") gave back the person's prompt at `at`
    /// in the transcript of `sessionId` (its "promptAt"): stopped before
    /// anything of its model's was written for it, it put the prompt back
    /// into its own, writing nothing. Every read from now on, by any reader,
    /// reads it as never sent, as the file tells only once another prompt is
    /// sent; unless what the file has after it says the tool took it after
    /// all. Kept while the app runs.
    Q_INVOKABLE void takeBackPrompt(const QString &program, const QString &sessionId, double at);

    /// The slash commands of `program`'s (a process name) a person may give
    /// it besides its own (SlashCommands.js), given by commandsListed() with
    /// `requestId`, read on the thread turns are read on: Claude Code's
    /// commands and skills, the project's in `folder` (.claude), the
    /// person's (~/.claude) and those of its plugins turned on, named after
    /// their plugin; Codex's saved prompts (~/.codex/prompts), as
    /// prompts:<name>; none for another. Each { name, hint, about, from }:
    /// `name` without its "/", `hint` its arguments' (argument-hint), `about`
    /// what it does (description, else its first line), `from` "project",
    /// "personal" or the plugin's name.
    Q_INVOKABLE void listCommands(int requestId, const QString &program, const QString &folder);

    /// How much of each AI tool's plan is used, given by usageRead() with
    /// `requestId`, read on the thread turns are read on: { claude, codex },
    /// each readTurn()'s "limits", Codex's from the one of `codexSessions`
    /// that last went on; empty for one that is not known.
    Q_INVOKABLE void readUsage(int requestId, const QStringList &codexSessions);

signals:
    void usageRead(int requestId, const QVariantMap &usage);
    void turnRead(int requestId, const QVariantMap &turn);
    void commandsListed(int requestId, const QVariantList &commands);

private:
    struct SavedSession {
        QString program;
        QString sessionId;
        QString folder;
        qint64 savedAtMs = 0;     // when it was kept; the oldest goes first when full
        bool superseded = false;  // its pane runs another session now (supersedeSession())
    };
    using SavedSessions = QHash<QString, SavedSession>;

    QVariantMap savedMap(const SavedSession &saved) const;
    bool keepSaved(SavedSessions &store, const QString &key, const QVariantMap &session);
    void forgetSaved(SavedSessions &store, const QString &key);
    void loadSaved();
    bool writeSaved();

    // readTurn()'s and readTurns()'s: `earlier` -1 for readTurn()'s map, with
    // no list of turns.
    void startTurnRead(int requestId, const QString &reader, const QString &program,
                       const QString &sessionId, const QString &folder, int earlier);
    bool turnWanted(const QString &reader, int requestId);

    // The thread turns are read on, and the request each reader ("" for
    // readTurn()) waits for: an older one of the same reader still waiting is
    // dropped. A reader's entry goes once its last request is read.
    QThreadPool m_turnReader;
    QMutex m_turnWantedLock;
    QHash<QString, int> m_turnWanted;
    // takeBackPrompt()'s, by Claude Code's session id: read on that thread.
    QMutex m_takenBackLock;
    QHash<QString, QList<qint64>> m_takenBack;

    bool m_savedLoaded = false;
    bool m_savedUnwritten = false;  // the last write failed
    SavedSessions m_saved;      // by the pane's daemon session id
    SavedSessions m_savedTabs;  // by the tab's id
};

#endif // AISESSIONLOOKUP_H
