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
#ifndef GITDIRTY_H
#define GITDIRTY_H

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QString>
#include <QThreadPool>

#include <atomic>
#include <functional>
#include <memory>
#include <string>
#include <vector>

#include "gitbranch.h"

/// Whether a work tree has changes, as a shell prompt's `*` says: anything
/// `git status` lists, a modified, staged, deleted or untracked file or a
/// submodule at another commit (changes inside one show in its own folder).
/// Untracked files count unless the repository's status.showUntrackedFiles
/// says "no".
///
/// A check runs by itself, in any folder a terminal is in, so nothing the
/// repository holds may start a program of its choosing: its settings can name
/// one for a filter, the file monitor or a fetch, and any folder unpacked from
/// an archive can bring such settings along.
namespace GitDirty {

enum class Outcome {
    Clean,      // git ran to the end and listed nothing
    Dirty,      // git listed a change
    Failed,     // git did not start or ended with an error (no work tree...),
                // or the repository's settings start a program: not looked at
    TimedOut,   // killed when the time allowed was up
    Cancelled,  // killed because the checker is going away
};

/// The git a check runs: a Homebrew or /usr/local one, one on PATH, else the
/// developer tools' own, run directly. /usr/bin/git is never run: it only
/// starts the developer tools' git, and on a Mac without them it opens a
/// dialog offering to install them. Empty when there is none.
QString findGit();

/// The environment git runs in: this process's, without the variables that
/// point git at another repository, work tree, index or settings file, with
/// optional locks, terminal prompts and fetches off. Built on the calling
/// thread.
std::vector<std::string> gitEnvironment();

/// Lists the settings of `workTree`, and when none of the repository's own
/// starts a program runs `git --no-optional-locks status --porcelain` there,
/// which neither takes nor writes the index lock, and says whether it listed
/// anything. A git too old to say whose a setting is (before 2.26) fails.
/// Blocks the calling thread for up to `timeoutMs`, both runs together. git,
/// with anything it started (its process group), is killed when the time is
/// up and when `cancel` is set.
Outcome check(const QString &git, const QString &workTree, int timeoutMs,
              const std::vector<std::string> &env, const std::atomic_bool *cancel = nullptr);

}

/// The dirty state of each work tree asked for, checked on worker threads and
/// kept. isDirty() answers at once from what is kept and starts a check when
/// one is due: never for a work tree already being checked (panes in one
/// repository share one check), at most `maxConcurrent` at a time, again once
/// `minIntervalMs` has passed and 50 times as long as the last check took, or
/// sooner when the repository's index or HEAD has changed since the last one
/// started (git add, commit, checkout, stash, reset). Results arrive on the
/// thread that made the checker, through its event loop; `onChanged` is called
/// there when what isDirty() says for a work tree changes.
///
/// Only work trees asked for are checked: a caller that stops asking (the
/// sidebar hidden) costs nothing. Without git, nothing is ever dirty.
class GitDirtyChecker {
public:
    struct Tuning {
        int minIntervalMs = 5000;       // a work tree is checked again at most this often,
        int periodicFactor = 50;        // nor before 50 times its last check has passed (2% of a core)
        int changeFactor = 10;          // index/HEAD changed: again after 10 times its last check
        int timeoutMs = 10000;          // a check is killed after this long, then
        int timeoutBackoffMs = 120000;  // not tried again for this long, doubled each time
        int maxBackoffMs = 1920000;     // up to 32 minutes
        int maxRepos = 64;              // work trees kept; those not asked for lately go first
        int maxConcurrent = 2;          // git processes at a time
    };

    GitDirtyChecker();
    /// Kills the checks still running and waits for their threads.
    ~GitDirtyChecker();

    /// Whether `workTree` had changes when last checked; false before its
    /// first check ends, after a check failed or timed out, and with no work
    /// tree. `gitDir` holds its index and HEAD (GitBranch::Repo). Never blocks:
    /// two stat() calls when no check is running.
    bool isDirty(const QString &workTree, const QString &gitDir);

    void setOnChanged(std::function<void(const QString &workTree)> onChanged);

    // For tests: the git to run ("" is none), the timings, what has run.
    void setGit(const QString &git);
    void setTuning(const Tuning &tuning);
    int checksStarted() const { return m_started; }
    bool isChecking(const QString &workTree) const;

private:
    struct State {
        QString gitDir;
        GitBranch::Stamp index;     // as they were when the last check started
        GitBranch::Stamp head;
        bool checked = false;       // a check has started
        bool running = false;
        bool dirty = false;
        int timeouts = 0;           // in a row
        qint64 asked = 0;           // m_clock times, in ms
        qint64 nextPeriodic = 0;
        qint64 nextOnChange = 0;
    };

    bool gitAvailable(qint64 now);
    void start(const QString &workTree, State &state);
    void finished(const QString &workTree, GitDirty::Outcome outcome, qint64 tookMs);
    void makeRoom();

    // Results are posted to this object, in the thread the checker was made
    // in; destroyed after the pool, it drops any that arrive too late.
    QObject m_receiver;
    QHash<QString, State> m_repos;
    Tuning m_tuning;
    QString m_git;
    bool m_gitResolved = false;
    bool m_gitSet = false;
    qint64 m_gitLookedUp = 0;
    std::shared_ptr<const std::vector<std::string>> m_env;
    std::function<void(const QString &)> m_onChanged;
    QElapsedTimer m_clock;
    int m_started = 0;
    std::atomic_bool m_cancel{false};
    QThreadPool m_pool;
};

#endif // GITDIRTY_H
