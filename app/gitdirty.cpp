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
#include "gitdirty.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcessEnvironment>

#include <algorithm>
#include <chrono>
#include <thread>

#include <cerrno>
#include <csignal>
#include <fcntl.h>
#include <poll.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>

namespace {

// How long a read waits for git before the deadline and the cancel flag are
// looked at again.
constexpr int kPollMs = 50;
// After a kill, how long the process is waited for before a thread of its
// own is left to reap it (one stuck in a disk or network read).
constexpr int kReapWaitMs = 2000;
// How often a missing git is looked for again.
constexpr qint64 kGitLookupMs = 60000;
// A work tree not asked for in this long goes first when room is needed.
constexpr qint64 kStaleMs = 60000;
// What is kept of a setting git lists: enough for its scope and how it begins.
constexpr qsizetype kMaxLineStart = 64;

using Clock = std::chrono::steady_clock;
using Output = std::function<void(const char *data, ssize_t size)>;

bool isExecutableFile(const QString &path)
{
    const QFileInfo info(path);
    return info.isFile() && info.isExecutable();
}

void reap(pid_t pid)
{
    int status = 0;
    for (int waited = 0; waited < kReapWaitMs; ++waited) {
        const pid_t w = ::waitpid(pid, &status, WNOHANG);
        if (w == pid || (w < 0 && errno != EINTR))
            return;
        ::usleep(1000);
    }
    std::thread([pid] {
        int s = 0;
        while (::waitpid(pid, &s, 0) < 0 && errno == EINTR) {}
    }).detach();
}

// Passes on what is in the pipe now. Returns false at the end of the pipe or
// on an error.
bool readSome(int fd, const Output &output)
{
    char buf[4096];
    for (;;) {
        const ssize_t got = ::read(fd, buf, sizeof(buf));
        if (got > 0) {
            output(buf, got);
            continue;
        }
        if (got < 0 && errno == EINTR)
            continue;
        return got < 0 && errno == EAGAIN;
    }
}

// Whether a setting makes `git status` start a program of the repository's
// choosing: a filter, or an extension of git-lfs, which the person's own LFS
// filter runs. `line` is the start of one listed by `git config --list
// --show-scope --name-only`: "scope<TAB>name". The person's own settings are
// theirs to choose; any other scope is taken for the repository's.
bool startsProgram(const QByteArray &line)
{
    const qsizetype tab = line.indexOf('\t');
    const QByteArray scope = line.left(tab);
    if (scope == "system" || scope == "global" || scope == "command")
        return false;
    const QByteArray name = line.mid(tab + 1).toLower();
    return name.startsWith("filter.") || name.startsWith("lfs.extension.");
}

} // namespace

QString GitDirty::findGit()
{
    QStringList candidates{QStringLiteral("/opt/homebrew/bin/git"), QStringLiteral("/usr/local/bin/git")};
    const QStringList path = qEnvironmentVariable("PATH").split(QLatin1Char(':'), Qt::SkipEmptyParts);
    for (const QString &dir : path)
        candidates << QDir(dir).filePath(QStringLiteral("git"));
    for (const QString &candidate : std::as_const(candidates)) {
        const QString clean = QDir::cleanPath(candidate);
        if (clean != QLatin1String("/usr/bin/git") && QDir::isAbsolutePath(clean) && isExecutableFile(clean))
            return clean;
    }
    // The developer tools xcode-select chose, else where it looks without a
    // choice: Xcode, then the Command Line Tools.
    QStringList developerDirs;
    const QString env = qEnvironmentVariable("DEVELOPER_DIR");
    if (!env.isEmpty())
        developerDirs << env << env + QStringLiteral("/Contents/Developer");
    const QString chosen = QFileInfo(QStringLiteral("/var/db/xcode_select_link")).symLinkTarget();
    if (!chosen.isEmpty())
        developerDirs << chosen;
    developerDirs << QStringLiteral("/Applications/Xcode.app/Contents/Developer")
                  << QStringLiteral("/Library/Developer/CommandLineTools");
    for (const QString &dir : std::as_const(developerDirs)) {
        const QString git = QDir::cleanPath(dir + QStringLiteral("/usr/bin/git"));
        if (isExecutableFile(git))
            return git;
    }
    return {};
}

std::vector<std::string> GitDirty::gitEnvironment()
{
    static const char *const dropped[] = {
        "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY",
        "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_COMMON_DIR", "GIT_NAMESPACE",
        "GIT_PREFIX", "GIT_OPTIONAL_LOCKS", "GIT_TERMINAL_PROMPT",
        // `git config` alone reads it, and would not list the repository's.
        "GIT_CONFIG",
    };
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    for (const char *name : dropped)
        env.remove(QString::fromLatin1(name));
    env.insert(QStringLiteral("GIT_OPTIONAL_LOCKS"), QStringLiteral("0"));
    env.insert(QStringLiteral("GIT_TERMINAL_PROMPT"), QStringLiteral("0"));
    // A missing object is not fetched: the repository says how to reach its
    // remote, and with what program. An older git does not know the first of
    // these; the second, an empty list of protocols, leaves its fetch none.
    env.insert(QStringLiteral("GIT_NO_LAZY_FETCH"), QStringLiteral("1"));
    env.insert(QStringLiteral("GIT_ALLOW_PROTOCOL"), QStringLiteral(""));
    std::vector<std::string> out;
    const QStringList list = env.toStringList();
    out.reserve(list.size());
    for (const QString &entry : list)
        out.push_back(QFile::encodeName(entry).toStdString());
    return out;
}

// Runs git with `argv` (its path first, a null last) and passes on what it
// prints. Clean when it ended without an error, whatever it printed.
static GitDirty::Outcome runGit(const std::vector<const char *> &argv, const std::vector<std::string> &env,
                                Clock::time_point deadline, const std::atomic_bool *cancel,
                                const Output &output)
{
    using GitDirty::Outcome;
    std::vector<char *> envp;
    envp.reserve(env.size() + 1);
    for (const std::string &entry : env)
        envp.push_back(const_cast<char *>(entry.c_str()));
    envp.push_back(nullptr);

    int fds[2];
    if (::pipe(fds) != 0)
        return Outcome::Failed;
    // Kept from anything another thread starts meanwhile; the read end does
    // not block.
    ::fcntl(fds[0], F_SETFD, FD_CLOEXEC);
    ::fcntl(fds[1], F_SETFD, FD_CLOEXEC);
    ::fcntl(fds[0], F_SETFL, ::fcntl(fds[0], F_GETFL) | O_NONBLOCK);

    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_adddup2(&actions, fds[1], STDOUT_FILENO);
    posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0);

    // A process group of its own, so a kill reaches what git starts (the
    // person's LFS filter, say); no other descriptor of this process; the signals this
    // process ignores or blocks (SIGPIPE) back to their defaults.
    posix_spawnattr_t attributes;
    posix_spawnattr_init(&attributes);
    sigset_t none;
    sigemptyset(&none);
    posix_spawnattr_setsigmask(&attributes, &none);
    sigset_t defaults;
    sigemptyset(&defaults);
    for (const int sig : {SIGPIPE, SIGCHLD, SIGHUP, SIGINT, SIGQUIT, SIGTERM, SIGALRM, SIGUSR1, SIGUSR2})
        sigaddset(&defaults, sig);
    posix_spawnattr_setsigdefault(&attributes, &defaults);
    posix_spawnattr_setpgroup(&attributes, 0);
    posix_spawnattr_setflags(&attributes, POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF
                                              | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT);

    pid_t pid = 0;
    const int err = ::posix_spawn(&pid, argv[0], &actions, &attributes,
                                  const_cast<char *const *>(argv.data()), envp.data());
    posix_spawnattr_destroy(&attributes);
    posix_spawn_file_actions_destroy(&actions);
    ::close(fds[1]);
    if (err != 0) {
        ::close(fds[0]);
        return Outcome::Failed;
    }

    bool open = true;
    Outcome stopped = Outcome::TimedOut;
    // git status prints only once it has looked at everything, so it is read
    // to its end, not killed at its first line.
    for (;;) {
        if (cancel && cancel->load()) {
            stopped = Outcome::Cancelled;
            break;
        }
        const auto left = std::chrono::duration_cast<std::chrono::milliseconds>(deadline - Clock::now()).count();
        if (left <= 0) {
            stopped = Outcome::TimedOut;
            break;
        }
        if (open) {
            pollfd p{fds[0], POLLIN, 0};
            const int n = ::poll(&p, 1, int(std::min<long long>(left, kPollMs)));
            if (n > 0)
                open = readSome(fds[0], output);
            else if (n < 0 && errno != EINTR)
                open = false;
        } else {
            ::usleep(1000);  // the pipe is closed: git is ending
        }
        int status = 0;
        const pid_t w = ::waitpid(pid, &status, WNOHANG);
        if (w == pid || (w < 0 && errno == ECHILD)) {
            // It ended. What it wrote last may still be in the pipe.
            if (open)
                readSome(fds[0], output);
            ::close(fds[0]);
            // ECHILD: reaped elsewhere, its exit status unknown.
            if (w == pid && WIFEXITED(status) && WEXITSTATUS(status) == 0)
                return Outcome::Clean;
            return Outcome::Failed;
        }
    }
    ::close(fds[0]);
    ::kill(-pid, SIGKILL);
    ::kill(pid, SIGKILL);
    reap(pid);
    return stopped;
}

GitDirty::Outcome GitDirty::check(const QString &git, const QString &workTree, int timeoutMs,
                                  const std::vector<std::string> &env, const std::atomic_bool *cancel)
{
    if (git.isEmpty() || workTree.isEmpty())
        return Outcome::Failed;
    const QByteArray gitPath = QFile::encodeName(git);
    const QByteArray tree = QFile::encodeName(workTree);
    const Clock::time_point deadline = Clock::now() + std::chrono::milliseconds(std::max(0, timeoutMs));

    // Only the names of the settings: their values can hold passwords.
    QByteArray line;
    bool unsafe = false;
    const Outcome listed = runGit({gitPath.constData(), "-C", tree.constData(), "config", "--list",
                                   "--show-scope", "--name-only", nullptr}, env, deadline, cancel,
                                  [&](const char *data, ssize_t size) {
        for (ssize_t i = 0; i < size; ++i) {
            if (data[i] == '\n') {
                unsafe = unsafe || startsProgram(line);
                line.clear();
            } else if (line.size() < kMaxLineStart) {
                line.append(data[i]);
            }
        }
    });
    if (listed != Outcome::Clean)
        return listed;
    if (unsafe || startsProgram(line))
        return Outcome::Failed;

    // The file monitor can be any program, and looking inside a submodule runs
    // git with the settings of that repository, which were not listed. Renames
    // are not looked for: that can need objects a partial clone lacks.
    // A line is a change, unless it starts with "#" (a "## branch" line, which
    // this command is never asked for).
    bool lineStart = true;
    bool dirty = false;
    const Outcome ended = runGit({gitPath.constData(), "-C", tree.constData(), "-c", "core.fsmonitor=false",
                                  "--no-optional-locks", "status", "--porcelain", "--no-renames",
                                  "--ignore-submodules=dirty", nullptr}, env, deadline, cancel,
                                 [&](const char *data, ssize_t size) {
        for (ssize_t i = 0; i < size && !dirty; ++i) {
            if (lineStart && data[i] != '#')
                dirty = true;
            lineStart = data[i] == '\n';
        }
    });
    // A change it listed counts, also when it then ended with an error.
    if (dirty && (ended == Outcome::Clean || ended == Outcome::Failed))
        return Outcome::Dirty;
    return ended;
}

GitDirtyChecker::GitDirtyChecker()
    : m_env(std::make_shared<const std::vector<std::string>>(GitDirty::gitEnvironment()))
{
    m_clock.start();
    m_pool.setMaxThreadCount(m_tuning.maxConcurrent);
}

GitDirtyChecker::~GitDirtyChecker()
{
    m_cancel = true;
    m_pool.waitForDone();
}

void GitDirtyChecker::setOnChanged(std::function<void(const QString &)> onChanged)
{
    m_onChanged = std::move(onChanged);
}

void GitDirtyChecker::setGit(const QString &git)
{
    m_git = git;
    m_gitSet = true;
}

void GitDirtyChecker::setTuning(const Tuning &tuning)
{
    m_tuning = tuning;
    m_pool.setMaxThreadCount(std::max(1, tuning.maxConcurrent));
}

bool GitDirtyChecker::isChecking(const QString &workTree) const
{
    const auto it = m_repos.constFind(workTree);
    return it != m_repos.constEnd() && it->running;
}

bool GitDirtyChecker::gitAvailable(qint64 now)
{
    if (!m_gitSet && (!m_gitResolved || (m_git.isEmpty() && now - m_gitLookedUp >= kGitLookupMs))) {
        m_git = GitDirty::findGit();
        m_gitResolved = true;
        m_gitLookedUp = now;
    }
    return !m_git.isEmpty();
}

bool GitDirtyChecker::isDirty(const QString &workTree, const QString &gitDir)
{
    if (workTree.isEmpty() || gitDir.isEmpty())
        return false;
    const qint64 now = m_clock.elapsed();
    auto it = m_repos.find(workTree);
    if (it == m_repos.end()) {
        makeRoom();
        it = m_repos.insert(workTree, State());
    }
    State &state = *it;
    state.asked = now;
    if (state.gitDir != gitDir) {
        // Another repository there now (made again, or moved in).
        state.gitDir = gitDir;
        state.checked = false;
    }
    if (state.running || !gitAvailable(now))
        return state.dirty;
    bool due = !state.checked || now >= state.nextPeriodic;
    if (!due && now >= state.nextOnChange) {
        GitBranch::Stamp index, head;
        GitBranch::stampOf(gitDir + QStringLiteral("/index"), index);
        GitBranch::stampOf(gitDir + QStringLiteral("/HEAD"), head);
        due = index != state.index || head != state.head;
    }
    if (due)
        start(workTree, state);
    return state.dirty;
}

void GitDirtyChecker::start(const QString &workTree, State &state)
{
    // The stamps are taken before git reads the index: a change made while
    // it runs is seen as a change next time.
    state.index = {};
    state.head = {};
    GitBranch::stampOf(state.gitDir + QStringLiteral("/index"), state.index);
    GitBranch::stampOf(state.gitDir + QStringLiteral("/HEAD"), state.head);
    state.checked = true;
    state.running = true;
    ++m_started;
    const QString git = m_git;
    const int timeoutMs = m_tuning.timeoutMs;
    const std::shared_ptr<const std::vector<std::string>> env = m_env;
    const std::atomic_bool *cancel = &m_cancel;
    m_pool.start([this, workTree, git, timeoutMs, env, cancel] {
        QElapsedTimer took;
        took.start();
        const GitDirty::Outcome outcome = GitDirty::check(git, workTree, timeoutMs, *env, cancel);
        const qint64 ms = took.elapsed();
        // The destructor waits for this thread before m_receiver goes, and
        // m_receiver's going drops this call if it has not run by then.
        QMetaObject::invokeMethod(&m_receiver, [this, workTree, outcome, ms] {
            finished(workTree, outcome, ms);
        }, Qt::QueuedConnection);
    });
}

void GitDirtyChecker::finished(const QString &workTree, GitDirty::Outcome outcome, qint64 tookMs)
{
    const auto it = m_repos.find(workTree);
    if (it == m_repos.end())
        return;
    State &state = *it;
    state.running = false;
    if (outcome == GitDirty::Outcome::Cancelled)
        return;
    const qint64 now = m_clock.elapsed();
    const bool was = state.dirty;
    if (outcome == GitDirty::Outcome::TimedOut) {
        ++state.timeouts;
        state.dirty = false;
        qint64 backoff = m_tuning.timeoutBackoffMs;
        for (int i = 1; i < state.timeouts && backoff < m_tuning.maxBackoffMs; ++i)
            backoff *= 2;
        backoff = std::min<qint64>(backoff, m_tuning.maxBackoffMs);
        state.nextPeriodic = now + backoff;
        state.nextOnChange = now + backoff;
    } else {
        state.timeouts = 0;
        state.dirty = outcome == GitDirty::Outcome::Dirty;
        state.nextPeriodic = now + std::max<qint64>(m_tuning.minIntervalMs, tookMs * m_tuning.periodicFactor);
        state.nextOnChange = now + tookMs * m_tuning.changeFactor;
    }
    if (state.dirty != was && m_onChanged)
        m_onChanged(workTree);
}

void GitDirtyChecker::makeRoom()
{
    if (m_repos.size() < m_tuning.maxRepos)
        return;
    const qint64 now = m_clock.elapsed();
    for (auto it = m_repos.begin(); it != m_repos.end();) {
        if (!it->running && now - it->asked >= kStaleMs)
            it = m_repos.erase(it);
        else
            ++it;
    }
    while (m_repos.size() >= m_tuning.maxRepos) {
        auto oldest = m_repos.end();
        for (auto it = m_repos.begin(); it != m_repos.end(); ++it) {
            if (!it->running && (oldest == m_repos.end() || it->asked < oldest->asked))
                oldest = it;
        }
        if (oldest == m_repos.end())
            return;  // all running: one more is kept for now
        m_repos.erase(oldest);
    }
}
