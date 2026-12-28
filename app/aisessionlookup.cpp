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
#include "aisessionlookup.h"
#include "crtplusnotes.h"

#include <QDate>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>

#include <algorithm>
#include <cstring>
#include <functional>
#include <utility>
#include <vector>

#include <fcntl.h>
#include <libproc.h>
#include <pwd.h>
#include <signal.h>
#include <sys/proc_info.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <unistd.h>

// How each program can be told apart, measured with Claude Code 2.1, Codex
// 0.157 and Copilot CLI 1.0, and with the Antigravity CLI of October 2026:
//   Claude Code  writes ~/.claude/sessions/<pid>.json with its sessionId and cwd.
//   Codex        a node script whose native child holds
//                ~/.codex/thread-writer-locks/<id>.lock open from its start;
//                the session can be resumed once
//                ~/.codex/sessions/YYYY/MM/DD/rollout-<time>-<id>.jsonl exists,
//                which comes with the first message.
//   Copilot CLI  a node script whose native child holds
//                ~/.copilot/session-state/<id>/inuse.<its pid>.hold open;
//                workspace.yaml there names the session's folder.
//   Antigravity  one process; it holds
//                ~/.gemini/antigravity-cli/presence/<id>.lock open once the
//                first message is sent. The file stays after it exits, so only
//                a file held open counts.
// A Codex CLI that runs its sessions in the shared background server
// ("codex app-server", measured with the CLI 0.172 on the server 0.179) holds
// nothing of them: the server holds the lock and the session file, and none
// of the files it or the CLI writes was found to say which of its clients a
// session is for. Such a session is told by its session file instead
// (codexServerSession()).

namespace {

// How many of a group's processes are looked at, oldest first. The AI program
// is the group's leader or the leader's first child; the processes after it
// are the tools and servers it started, which can be many.
constexpr size_t kMaxGroupProcesses = 16;

// The longest first line of a Codex session file that is read. It carries the
// model's instructions, about 22 KB in Codex 0.157.
constexpr qint64 kMaxRolloutHeaderBytes = 1024 * 1024;

// The largest Claude Code session file that is read; they are about 500 bytes.
constexpr qint64 kMaxClaudeSessionBytes = 256 * 1024;

// The session IDs of all four programs are UUIDs. Nothing else read from their
// files is taken: the ID goes into a command typed at a shell prompt.
bool isUuid(const QString &text)
{
    // Anchored as a whole: "$" alone would let a trailing newline through.
    static const QRegularExpression uuid(QRegularExpression::anchoredPattern(QStringLiteral(
        "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}")));
    return uuid.match(text).hasMatch();
}

// The command that resumes session `id` of `program`, run in the session's
// folder, or an empty string for a program not looked for. Made from the two
// alone, wherever the session was read from: it is typed at a shell prompt.
QString resumeCommandOf(const QString &program, const QString &id)
{
    if (!isUuid(id))
        return QString();
    if (program == QLatin1String("claude"))
        return QStringLiteral("claude --resume ") + id;
    if (program == QLatin1String("codex"))
        return QStringLiteral("codex resume ") + id;
    if (program == QLatin1String("copilot"))
        return QStringLiteral("copilot --resume=") + id;
    if (program == QLatin1String("agy"))
        return QStringLiteral("agy --conversation=") + id;
    return QString();
}

// Each pane's last session, and each tab's, kept across app restarts
// (saveSession(), saveTabSession()):
//   {"format": "crt-plus-pane-ai-sessions", "version": 1,
//    "panes": {"<daemon session id>": {"program": "claude", "sessionId": "<id>",
//                                      "folder": "/Users/me/project", "savedAt": <ms>,
//                                      "superseded": true}},
//    "tabs": {"<tab id>": {"program": "claude", "sessionId": "<id>",
//                          "folder": "/Users/me/project", "savedAt": <ms>}}}
// "superseded" is written only when true (supersedeSession()). No resume
// command is written: savedSession() makes it again. A file without "tabs",
// as one written before tabs had theirs, is read as one with none kept.
const char kSavedFormat[] = "crt-plus-pane-ai-sessions";
constexpr int kSavedVersion = 1;

// At most this many panes' sessions are kept, and as many tabs'; past it, a
// superseded one goes first, the one kept longest ago before the others.
constexpr qsizetype kMaxSavedSessions = 512;

// The longest folder kept, in bytes: macOS's PATH_MAX less its closing NUL.
constexpr qsizetype kMaxSavedFolderBytes = 1023;

// The largest file read. 512 panes' and 512 tabs' sessions with the longest
// folders come to about 1.2 MB; a larger file is not one this app wrote, and
// is not read.
constexpr qint64 kMaxSavedFileBytes = 2 * 1024 * 1024;

QString savedSessionsPath()
{
    return QDir::homePath()
        + QStringLiteral("/Library/Application Support/CRT Plus/pane-ai-sessions.json");
}

// Whether `text` cannot be typed at a shell prompt as what it is: it holds a
// control character, which the terminal acts on before the shell reads the
// line, or a format character (a right-to-left override, a zero-width space)
// or a line or paragraph separator, which show it as other text than it is;
// or it is not valid text.
bool holdsUntypable(const QString &text)
{
    if (!text.isValidUtf16())
        return true;
    const QList<uint> codePoints = text.toUcs4();
    for (const uint c : codePoints) {
        switch (QChar::category(char32_t(c))) {
        case QChar::Other_Control:
        case QChar::Other_Format:
        case QChar::Separator_Line:
        case QChar::Separator_Paragraph:
            return true;
        default:
            break;
        }
    }
    return false;
}

// Whether `folder` can be kept: none (empty), or an absolute path a resume
// can type, quoted, at a shell prompt (holdsUntypable()).
bool isKeepableFolder(const QString &folder)
{
    if (folder.isEmpty())
        return true;
    if (!folder.startsWith(QLatin1Char('/')) || folder.toUtf8().size() > kMaxSavedFolderBytes)
        return false;
    return !holdsUntypable(folder);
}

struct GroupProcess {
    pid_t pid;
    quint64 startUsec;  // when it started, in microseconds since 1970; 0 when unknown
};

quint64 startTimeUsec(pid_t pid)
{
    struct proc_bsdinfo info;
    if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof(info)) != int(sizeof(info)))
        return 0;
    return quint64(info.pbi_start_tvsec) * 1000000ULL + quint64(info.pbi_start_tvusec);
}

// The processes of group `pgid`, oldest first, the leader included. The
// program the person started is older than anything it starts in turn, so
// the first process that holds a session is the one that runs it.
std::vector<GroupProcess> groupProcesses(pid_t pgid)
{
    std::vector<pid_t> pids(256);
    const int bytes = proc_listpids(PROC_PGRP_ONLY, uint32_t(pgid), pids.data(),
                                    int(pids.size() * sizeof(pid_t)));
    const int count = bytes > 0 ? std::min(bytes / int(sizeof(pid_t)), int(pids.size())) : 0;

    std::vector<GroupProcess> group;
    bool leaderListed = false;
    for (int i = 0; i < count; ++i) {
        if (pids[i] <= 0)
            continue;
        leaderListed = leaderListed || pids[i] == pgid;
        group.push_back({pids[i], startTimeUsec(pids[i])});
    }
    if (!leaderListed)
        group.push_back({pgid, startTimeUsec(pgid)});

    std::stable_sort(group.begin(), group.end(), [](const GroupProcess &a, const GroupProcess &b) {
        if ((a.startUsec == 0) != (b.startUsec == 0))
            return b.startUsec == 0;  // unknown start times last
        return a.startUsec < b.startUsec;
    });
    if (group.size() > kMaxGroupProcesses)
        group.resize(kMaxGroupProcesses);
    return group;
}

// The arguments `pid` was started with. KERN_PROCARGS2 gives argc, the
// executable's path, its padding, then the arguments.
QStringList processArguments(pid_t pid)
{
    int mib[3] = {CTL_KERN, KERN_PROCARGS2, pid};
    size_t size = 0;
    if (sysctl(mib, 3, nullptr, &size, nullptr, 0) == -1 || size < sizeof(int))
        return {};
    QByteArray buffer(qsizetype(size), '\0');
    if (sysctl(mib, 3, buffer.data(), &size, nullptr, 0) == -1 || size < sizeof(int))
        return {};

    int argc = 0;
    std::memcpy(&argc, buffer.constData(), sizeof(int));
    const char *p = buffer.constData() + sizeof(int);
    const char *end = buffer.constData() + size;
    while (p < end && *p != '\0')
        ++p;
    while (p < end && *p == '\0')
        ++p;

    QStringList arguments;
    for (int i = 0; i < argc && p < end; ++i) {
        const char *argument = p;
        while (p < end && *p != '\0')
            ++p;
        arguments << QString::fromUtf8(argument, qsizetype(p - argument));
        ++p;
    }
    return arguments;
}

QString processCwd(pid_t pid)
{
    struct proc_vnodepathinfo info;
    if (proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, sizeof(info)) != int(sizeof(info)))
        return QString();
    return QString::fromUtf8(info.pvi_cdir.vip_path);
}

// At most this many of a process's open files are looked at, the lowest
// numbered first, as the kernel lists them. Each costs a call, on the GUI
// thread. The file a program holds from its start has a low number; one
// opened by a process that already had more files than this open is not
// seen, and its session goes unfound.
constexpr size_t kMaxOpenFilesScanned = 4096;

// The paths, relative to `dir`, of the files `pid` holds open inside it.
// `dir` is a canonical path, as the kernel names open files.
QStringList openFilesIn(pid_t pid, const QString &dir)
{
    QStringList paths;
    const int needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nullptr, 0);
    if (needed <= 0)
        return paths;
    // Room for a few opened between the two calls.
    std::vector<struct proc_fdinfo> fds(std::min(size_t(needed) / sizeof(struct proc_fdinfo) + 16,
                                                 kMaxOpenFilesScanned));
    const int got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, fds.data(),
                                 int(fds.size() * sizeof(struct proc_fdinfo)));
    if (got <= 0)
        return paths;

    const QByteArray prefix = (dir + QLatin1Char('/')).toUtf8();
    const int count = std::min(got / int(sizeof(struct proc_fdinfo)), int(fds.size()));
    for (int i = 0; i < count; ++i) {
        if (fds[i].proc_fdtype != PROX_FDTYPE_VNODE)
            continue;
        struct vnode_fdinfowithpath info;
        if (proc_pidfdinfo(pid, fds[i].proc_fd, PROC_PIDFDVNODEPATHINFO, &info, sizeof(info))
                != int(sizeof(info)))
            continue;
        const char *path = info.pvip.vip_path;
        if (std::strncmp(path, prefix.constData(), size_t(prefix.size())) == 0)
            paths << QString::fromUtf8(path + prefix.size());
    }
    return paths;
}

struct HeldSession {
    pid_t pid = 0;  // the process holding it
    QString id;
};

// The session whose file a process of `group` holds open in `dir` (under the
// home folder); `idOf` gives the session ID a file names, or an empty string
// for a file that is not one of them. The oldest process holding one wins.
// One process holding several -- which none was seen to do -- gives the file
// created first: the session it was started or resumed with.
HeldSession heldSession(const std::vector<GroupProcess> &group, const QString &dirUnderHome,
                        const std::function<QString(const QString &, pid_t)> &idOf)
{
    const QString dir = QFileInfo(QDir::homePath() + QLatin1Char('/') + dirUnderHome)
                            .canonicalFilePath();
    if (dir.isEmpty())
        return {};  // the program has never run here

    for (const GroupProcess &process : group) {
        HeldSession found;
        QDateTime foundBorn;
        for (const QString &file : openFilesIn(process.pid, dir)) {
            const QString id = idOf(file, process.pid);
            if (id.isEmpty())
                continue;
            const QFileInfo info(dir + QLatin1Char('/') + file);
            const QDateTime born = info.birthTime().isValid() ? info.birthTime() : info.lastModified();
            if (found.id.isEmpty() || (born.isValid() && foundBorn.isValid() && born < foundBorn)) {
                found.pid = process.pid;
                found.id = id;
                foundBorn = born;
            }
        }
        if (!found.id.isEmpty())
            return found;
    }
    return {};
}

// "<id>.lock" -> id
QString idOfLockFile(const QString &file)
{
    if (!file.endsWith(QLatin1String(".lock")))
        return QString();
    const QString id = file.chopped(5);
    return isUuid(id) ? id : QString();
}

QVariantMap sessionMap(const QString &program, const QString &id, const QString &folder,
                       const QString &resumeCommand)
{
    return {
        {QStringLiteral("program"), program},
        {QStringLiteral("sessionId"), id},
        {QStringLiteral("folder"), folder},
        {QStringLiteral("resumeCommand"), resumeCommand},
    };
}

QVariantMap claudeSession(const std::vector<GroupProcess> &group)
{
    const QString dir = QDir::homePath() + QStringLiteral("/.claude/sessions/");
    for (const GroupProcess &process : group) {
        QFile file(dir + QString::number(process.pid) + QStringLiteral(".json"));
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QJsonObject session = QJsonDocument::fromJson(file.read(kMaxClaudeSessionBytes)).object();
        const QString id = session.value(QStringLiteral("sessionId")).toString();
        if (!isUuid(id))
            continue;
        if (session.contains(QStringLiteral("pid"))
                && session.value(QStringLiteral("pid")).toDouble() != double(process.pid))
            continue;
        // A file left behind by an earlier process with the same pid was
        // started before this one. Claude Code's startedAt is about a second
        // after its process started; one more than five seconds before it is
        // refused.
        const double startedAtMs = session.value(QStringLiteral("startedAt")).toDouble();
        if (startedAtMs > 0 && process.startUsec > 0
                && startedAtMs * 1000.0 + 5e6 < double(process.startUsec))
            continue;
        QString folder = session.value(QStringLiteral("cwd")).toString();
        if (folder.isEmpty())
            folder = processCwd(process.pid);
        return sessionMap(QStringLiteral("claude"), id, folder,
                          resumeCommandOf(QStringLiteral("claude"), id));
    }
    return {};
}

// The file Codex keeps session `id` in, or an empty string while there is none.
QString codexRolloutFile(const QString &id)
{
    // A version 7 UUID starts with the time it was made, in milliseconds, and
    // Codex files the session under that day, local time:
    // sessions/2026/10/13/rollout-2026-10-13T10-45-55-<id>.jsonl. The days
    // either side are looked at too, in case the two disagree about midnight.
    QList<QDate> days;
    if (id.at(14) == QLatin1Char('7')) {
        bool ok = false;
        const qint64 ms = (id.left(8) + id.mid(9, 4)).toLongLong(&ok, 16);
        if (ok) {
            const QDate day = QDateTime::fromMSecsSinceEpoch(ms).date();
            days << day << day.addDays(-1) << day.addDays(1);
        }
    }
    if (days.isEmpty()) {
        const QDate today = QDate::currentDate();
        days << today << today.addDays(-1);
    }

    const QString root = QDir::homePath() + QStringLiteral("/.codex/sessions/");
    const QStringList pattern{QStringLiteral("rollout-*-") + id + QStringLiteral(".jsonl")};
    for (const QDate &day : std::as_const(days)) {
        const QDir dir(root + day.toString(QStringLiteral("yyyy/MM/dd")));
        const QStringList found = dir.entryList(pattern, QDir::Files);
        if (!found.isEmpty())
            return dir.filePath(found.first());
    }
    return QString();
}

// What the Codex session file `path` of session `id` says of it on its first
// line, {"type":"session_meta","payload":{"id":..., "cwd":..., ...}}: that
// payload, or an empty object when the line is not that session's.
QJsonObject codexRolloutMeta(const QString &path, const QString &id)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return {};
    const QJsonObject record = QJsonDocument::fromJson(file.readLine(kMaxRolloutHeaderBytes)).object();
    if (record.value(QStringLiteral("type")).toString() != QLatin1String("session_meta"))
        return {};
    const QJsonObject payload = record.value(QStringLiteral("payload")).toObject();
    if (payload.value(QStringLiteral("id")).toString() != id)
        return {};
    return payload;
}

// The folder the Codex session file `path` of session `id` records.
QString codexRolloutFolder(const QString &path, const QString &id)
{
    return codexRolloutMeta(path, id).value(QStringLiteral("cwd")).toString();
}

// A process named "codex" of the person's, outside the group looked at.
struct CodexProcess {
    pid_t pid;
    quint64 startUsec;  // 0 when unknown
    QString cwd;        // empty when unknown
};

// The person's processes named "codex" outside `group`: the shared servers
// ("codex app-server ...") in `servers`, the others in `others` but for those
// a process of the group or a server started, which are helpers of theirs,
// not a CLI the person runs. Named so by their executable, not by their first
// argument, as Codex's native one is, also when its npm script runs it.
void codexProcessesOutside(const std::vector<GroupProcess> &group, std::vector<pid_t> &servers,
                           std::vector<CodexProcess> &others)
{
    const int bytes = proc_listpids(PROC_ALL_PIDS, 0, nullptr, 0);
    if (bytes <= 0)
        return;
    // Room for a few started between the two calls.
    std::vector<pid_t> pids(size_t(bytes) / sizeof(pid_t) + 64);
    const int got = proc_listpids(PROC_ALL_PIDS, 0, pids.data(), int(pids.size() * sizeof(pid_t)));
    const int count = got > 0 ? std::min(got / int(sizeof(pid_t)), int(pids.size())) : 0;

    QSet<pid_t> inGroup;
    for (const GroupProcess &process : group)
        inGroup.insert(process.pid);
    const uid_t me = getuid();
    std::vector<std::pair<CodexProcess, pid_t>> clients;  // with its parent
    for (int i = 0; i < count; ++i) {
        const pid_t pid = pids[i];
        if (pid <= 0 || inGroup.contains(pid))
            continue;
        struct proc_bsdinfo info;
        if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof(info)) != int(sizeof(info)))
            continue;
        // pbi_comm need not end in a NUL.
        if (info.pbi_uid != me
                || QByteArray(info.pbi_comm, qstrnlen(info.pbi_comm, sizeof(info.pbi_comm))) != "codex")
            continue;
        if (processArguments(pid).value(1) == QLatin1String("app-server")) {
            servers.push_back(pid);
            continue;
        }
        const quint64 start = quint64(info.pbi_start_tvsec) * 1000000ULL + quint64(info.pbi_start_tvusec);
        clients.push_back({{pid, start, processCwd(pid)}, pid_t(info.pbi_ppid)});
    }
    for (const auto &client : clients) {
        if (!inGroup.contains(client.second)
                && std::find(servers.begin(), servers.end(), client.second) == servers.end())
            others.push_back(client.first);
    }
}

// The session that "codex resume <id>" in `arguments` names, if any.
QString codexResumedId(const QStringList &arguments)
{
    const qsizetype resume = arguments.indexOf(QLatin1String("resume"), 1);
    if (resume < 0)
        return QString();
    for (qsizetype i = resume + 1; i < arguments.size(); ++i) {
        if (isUuid(arguments.at(i)))
            return arguments.at(i);
    }
    return QString();
}

// The session of a Codex CLI in `group` that the shared server runs for it,
// or an empty map. Of the sessions a server holds the lock of, one is the
// CLI's when its command line resumes it by its ID; or when its session file
// says it is a session the person started in a CLI ("codex-tui", not a
// subagent's, the desktop app's, nor one another program started through the
// server), in the CLI's folder, and its lock was made after the CLI started,
// with no other Codex process in that folder started by then: any such one
// could have made it as well, and is not told from this one. Of several,
// the one whose lock was made last, which the CLI went to last (/new,
// /resume). A session is found only once its file is written, with its first
// message, as before it there is nothing to tell it by, nor to read.
QVariantMap codexServerSession(const std::vector<GroupProcess> &group)
{
    if (group.empty())
        return {};
    const QString locks = QFileInfo(QDir::homePath() + QStringLiteral("/.codex/thread-writer-locks"))
                              .canonicalFilePath();
    if (locks.isEmpty())
        return {};
    std::vector<pid_t> servers;
    std::vector<CodexProcess> others;
    codexProcessesOutside(group, servers, others);
    if (servers.empty())
        return {};

    // The CLI is the group's oldest process, as in heldSession(); its folder
    // is the kernel's, with no link in it.
    const GroupProcess &cli = group.front();
    const QString cliFolder = processCwd(cli.pid);
    QString resumed;
    for (const GroupProcess &process : group) {
        resumed = codexResumedId(processArguments(process.pid));
        if (!resumed.isEmpty())
            break;
    }
    if (cliFolder.isEmpty() && resumed.isEmpty())
        return {};

    QString foundId, foundFolder;
    QDateTime foundBorn;
    for (const pid_t server : servers) {
        for (const QString &file : openFilesIn(server, locks)) {
            const QString id = idOfLockFile(file);
            if (id.isEmpty())
                continue;
            const QFileInfo lock(locks + QLatin1Char('/') + file);
            const QDateTime born = lock.birthTime().isValid() ? lock.birthTime() : lock.lastModified();
            if (!born.isValid())
                continue;
            // What the process list tells first, then the session file, which
            // a server running many sessions makes many of.
            if (id != resumed) {
                const quint64 bornUsec = quint64(born.toMSecsSinceEpoch()) * 1000ULL;
                if (cliFolder.isEmpty() || cli.startUsec == 0 || bornUsec < cli.startUsec)
                    continue;
                // Another one in the CLI's folder, or one whose folder or start
                // cannot be read, started by then.
                const bool another = std::any_of(others.begin(), others.end(), [&](const CodexProcess &other) {
                    return other.startUsec <= bornUsec && (other.cwd.isEmpty() || other.cwd == cliFolder);
                });
                if (another)
                    continue;
            }
            const QString rollout = codexRolloutFile(id);
            if (rollout.isEmpty())
                continue;
            const QJsonObject meta = codexRolloutMeta(rollout, id);
            const QString folder = meta.value(QStringLiteral("cwd")).toString();
            if (id != resumed) {
                const QString realFolder = QFileInfo(folder).canonicalFilePath();
                const QString threadSource = meta.value(QStringLiteral("thread_source")).toString();
                if (meta.value(QStringLiteral("originator")).toString() != QLatin1String("codex-tui")
                        || (!threadSource.isEmpty() && threadSource != QLatin1String("user"))
                        || meta.value(QStringLiteral("source")).isObject()  // {"subagent": ...}
                        || (realFolder.isEmpty() ? folder : realFolder) != cliFolder)
                    continue;
            }
            if (foundId.isEmpty() || born > foundBorn) {
                foundId = id;
                foundFolder = folder;
                foundBorn = born;
            }
        }
    }
    if (foundId.isEmpty())
        return {};
    return sessionMap(QStringLiteral("codex"), foundId, foundFolder.isEmpty() ? cliFolder : foundFolder,
                      resumeCommandOf(QStringLiteral("codex"), foundId));
}

QVariantMap codexSession(const std::vector<GroupProcess> &group)
{
    const HeldSession held = heldSession(group, QStringLiteral(".codex/thread-writer-locks"),
                                         [](const QString &file, pid_t) { return idOfLockFile(file); });
    if (held.id.isEmpty())
        return codexServerSession(group);
    const QString rollout = codexRolloutFile(held.id);
    QString folder = rollout.isEmpty() ? QString() : codexRolloutFolder(rollout, held.id);
    if (folder.isEmpty())
        folder = processCwd(held.pid);
    return sessionMap(QStringLiteral("codex"), held.id, folder,
                      rollout.isEmpty() ? QString() : resumeCommandOf(QStringLiteral("codex"), held.id));
}

// A YAML scalar as workspace.yaml writes one: plain, 'single' or "double" quoted.
QString yamlScalar(QString value)
{
    value = value.trimmed();
    if (value.size() >= 2 && value.startsWith(QLatin1Char('"')) && value.endsWith(QLatin1Char('"'))) {
        // YAML's double-quoted escapes are JSON's, as far as a path needs them.
        const QJsonArray parsed = QJsonDocument::fromJson("[" + value.toUtf8() + "]").array();
        return parsed.size() == 1 ? parsed.at(0).toString() : QString();
    }
    if (value.size() >= 2 && value.startsWith(QLatin1Char('\'')) && value.endsWith(QLatin1Char('\'')))
        return value.mid(1, value.size() - 2).replace(QLatin1String("''"), QLatin1String("'"));
    const int comment = value.indexOf(QLatin1String(" #"));
    return comment >= 0 ? value.left(comment).trimmed() : value;
}

// The most of a workspace.yaml that is read; Copilot CLI 1.0 writes about 600
// bytes. It is read on the GUI thread, at each poll while Copilot CLI runs.
constexpr qint64 kMaxWorkspaceYamlBytes = 64 * 1024;

// The value of `key` at the top level of a small YAML file such as
// workspace.yaml ("cwd: /Users/me/project"), or an empty string. Only whole
// lines of the file's first kMaxWorkspaceYamlBytes are read: what is left of
// a line cut there could start like another key.
QString yamlValue(const QString &path, const QString &key)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text))
        return QString();
    QByteArray data = file.read(kMaxWorkspaceYamlBytes + 1);
    if (data.size() > kMaxWorkspaceYamlBytes)
        data.truncate(data.lastIndexOf('\n', kMaxWorkspaceYamlBytes) + 1);
    const QByteArray prefix = key.toUtf8() + ':';
    const QList<QByteArray> lines = data.split('\n');
    for (const QByteArray &line : lines) {
        if (line.startsWith(prefix))
            return yamlScalar(QString::fromUtf8(line.mid(prefix.size())));
    }
    return QString();
}

QVariantMap copilotSession(const std::vector<GroupProcess> &group)
{
    // "<id>/inuse.<pid>.hold", held by the process it names.
    const HeldSession held = heldSession(group, QStringLiteral(".copilot/session-state"),
                                         [](const QString &file, pid_t pid) {
        const int slash = file.indexOf(QLatin1Char('/'));
        if (slash < 0)
            return QString();
        const QString id = file.left(slash);
        const QString name = file.mid(slash + 1);
        const QString own = QStringLiteral("inuse.") + QString::number(pid);
        if (!isUuid(id) || (name != own + QStringLiteral(".hold") && name != own + QStringLiteral(".lock")))
            return QString();
        return id;
    });
    if (held.id.isEmpty())
        return {};
    // The session's folder as Copilot CLI records it: its process can be in
    // another one.
    QString folder = yamlValue(QDir::homePath() + QStringLiteral("/.copilot/session-state/")
                                   + held.id + QStringLiteral("/workspace.yaml"),
                               QStringLiteral("cwd"));
    if (folder.isEmpty())
        folder = processCwd(held.pid);
    return sessionMap(QStringLiteral("copilot"), held.id, folder,
                      resumeCommandOf(QStringLiteral("copilot"), held.id));
}

QVariantMap antigravitySession(const std::vector<GroupProcess> &group)
{
    const HeldSession held = heldSession(group, QStringLiteral(".gemini/antigravity-cli/presence"),
                                         [](const QString &file, pid_t) { return idOfLockFile(file); });
    if (held.id.isEmpty())
        return {};
    return sessionMap(QStringLiteral("agy"), held.id, processCwd(held.pid),
                      resumeCommandOf(QStringLiteral("agy"), held.id));
}

// The login shells of this Mac -- those /etc/shells lists, and the person's
// own -- each by its real path, as the kernel names a running executable.
QSet<QString> loginShells()
{
    QSet<QString> shells;
    const auto add = [&shells](const QString &path) {
        const QString real = QFileInfo(path).canonicalFilePath();
        if (!real.isEmpty())
            shells.insert(real);
    };
    QFile file(QStringLiteral("/etc/shells"));
    if (file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        while (!file.atEnd()) {
            const QString line = QString::fromUtf8(file.readLine(4096)).trimmed();
            if (line.startsWith(QLatin1Char('/')))  // the rest are comments and blank lines
                add(line);
        }
    }
    if (const struct passwd *user = getpwuid(getuid()); user && user->pw_shell)
        add(QString::fromUtf8(user->pw_shell));
    add(qEnvironmentVariable("SHELL"));
    return shells;
}

// Whether `pid` is the only process in its own process group. Taken not to
// be when the group cannot be listed, or has more processes than are looked
// at.
bool isAloneInGroup(pid_t pid)
{
    std::vector<pid_t> pids(1024);
    const int bytes = proc_listpids(PROC_PGRP_ONLY, uint32_t(pid), pids.data(),
                                    int(pids.size() * sizeof(pid_t)));
    if (bytes <= 0)
        return false;
    const int count = std::min(bytes / int(sizeof(pid_t)), int(pids.size()));
    if (count >= int(pids.size()))
        return false;
    for (int i = 0; i < count; ++i) {
        if (pids[i] > 0 && pids[i] != pid)
            return false;
    }
    return true;
}

// Whether `dir`, the folder the sessions file is kept in, is this user's own
// and nobody else's to read: made when missing, and cut to owner-only when
// wider. Not a symbolic link, nor another user's folder: either would have
// the file written where someone else chose. The folder is opened once and
// looked at and changed through that, so what is cut is what was checked.
bool isPrivateFolder(const QString &dir)
{
    if (!QFileInfo::exists(dir) && !QDir().mkpath(dir))
        return false;
    const int fd = ::open(QFile::encodeName(dir).constData(),
                          O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0)
        return false;
    struct stat st;
    const bool isPrivate = fstat(fd, &st) == 0 && S_ISDIR(st.st_mode) && st.st_uid == getuid()
                           && ((st.st_mode & (S_IRWXG | S_IRWXO)) == 0 || fchmod(fd, S_IRWXU) == 0);
    ::close(fd);
    return isPrivate;
}

} // namespace

QString AiSessionLookup::programOf(int processGroup) const
{
    if (processGroup <= 0)
        return QString();
    const QStringList arguments = processArguments(pid_t(processGroup));
    if (arguments.isEmpty())
        return QString();
    QString name = QFileInfo(arguments.first()).fileName();
    if (name.startsWith(QLatin1Char('-')))  // a login shell: "-zsh"
        name.remove(0, 1);
    if (name != QLatin1String("node") && name != QLatin1String("bun") && name != QLatin1String("deno"))
        return name;
    // The script is the first argument that is not one of the runner's flags.
    for (int i = 1; i < arguments.size(); ++i) {
        if (!arguments.at(i).startsWith(QLatin1Char('-')))
            return QFileInfo(arguments.at(i)).fileName();
    }
    return name;
}

QString AiSessionLookup::shellAtPrompt(int processGroup) const
{
    const pid_t pid = pid_t(processGroup);
    if (pid <= 1)
        return QString();
    struct proc_bsdinfo info;
    if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof(info)) != int(sizeof(info)))
        return QString();
    // The pane's shell leads its terminal's session, as crt-sessiond starts
    // it, and at its prompt its own group is the terminal's foreground group.
    // e_tpgid is that group as the terminal has it now, not as it was last
    // reported, which can be two seconds ago: a program the shell started
    // since would get the line.
    if (!(info.pbi_flags & PROC_FLAG_CONTROLT) || !(info.pbi_flags & PROC_FLAG_SLEADER)
            || pid_t(info.pbi_pgid) != pid || pid_t(info.e_tpgid) != pid)
        return QString();
    // A shell without job control runs what it starts in its own group.
    if (!isAloneInGroup(pid))
        return QString();
    // Its executable, not its first argument, which any program can set to
    // a shell's name.
    char path[PROC_PIDPATHINFO_MAXSIZE];
    if (proc_pidpath(pid, path, sizeof(path)) <= 0)
        return QString();
    const QString executable = QFileInfo(QString::fromUtf8(path)).canonicalFilePath();
    if (executable.isEmpty() || !loginShells().contains(executable))
        return QString();
    return QFileInfo(executable).fileName();
}

QString AiSessionLookup::quotedForShell(const QString &text, const QString &shell) const
{
    if (holdsUntypable(text))
        return QString();
    static const QSet<QString> bourneShells{
        QStringLiteral("sh"), QStringLiteral("ash"), QStringLiteral("dash"), QStringLiteral("bash"),
        QStringLiteral("ksh"), QStringLiteral("ksh93"), QStringLiteral("mksh"), QStringLiteral("oksh"),
        QStringLiteral("pdksh"), QStringLiteral("loksh"), QStringLiteral("yash"), QStringLiteral("zsh"),
    };
    const QString name = QFileInfo(shell).fileName();
    const bool csh = name == QLatin1String("csh") || name == QLatin1String("tcsh");
    const bool fish = name == QLatin1String("fish");
    if (!csh && !fish && !bourneShells.contains(name)) {
        static const QRegularExpression plain(
            QRegularExpression::anchoredPattern(QStringLiteral("[A-Za-z0-9_./-]+")));
        return plain.match(text).hasMatch() ? text : QString();
    }

    QString quoted(QLatin1Char('\''));
    for (const QChar c : text) {
        // What cannot stay inside the quotes closes them, goes escaped outside
        // them and reopens them: a ' for every shell but fish, which reads \'
        // and \\ as escapes inside its own; for csh and tcsh a !, which they
        // expand inside them, and a \, an escape inside them once
        // backslash_quote is set; and a $ for every shell, as
        // ShellCommand::expand takes a $ for a variable unless a \ comes
        // before it.
        if (fish && (c == QLatin1Char('\'') || c == QLatin1Char('\\'))) {
            quoted += QLatin1Char('\\');
            quoted += c;
        } else if (c == QLatin1Char('\'') || c == QLatin1Char('$')
                   || (csh && (c == QLatin1Char('!') || c == QLatin1Char('\\')))) {
            quoted += QLatin1String("'\\");
            quoted += c;
            quoted += QLatin1Char('\'');
        } else {
            quoted += c;
        }
    }
    return quoted + QLatin1Char('\'');
}

QVariantMap AiSessionLookup::sessionOf(int processGroup, const QString &program) const
{
    if (processGroup <= 0)
        return {};
    // Each program is looked for only by the files it keeps, so a program
    // that is none of these costs nothing.
    QVariantMap (*lookup)(const std::vector<GroupProcess> &) = nullptr;
    if (program == QLatin1String("claude"))
        lookup = claudeSession;
    else if (program == QLatin1String("codex"))
        lookup = codexSession;
    else if (program == QLatin1String("copilot"))
        lookup = copilotSession;
    else if (program == QLatin1String("agy"))
        lookup = antigravitySession;
    if (!lookup)
        return {};
    QVariantMap session = lookup(groupProcesses(pid_t(processGroup)));
    // A folder is taken only as saveSession() would keep it: a resume types
    // it at a shell prompt, wherever it was read from.
    if (!isKeepableFolder(session.value(QStringLiteral("folder")).toString()))
        session.insert(QStringLiteral("folder"), QString());
    return session;
}

QVariantMap AiSessionLookup::recheck(const QVariantMap &session) const
{
    const QString id = session.value(QStringLiteral("sessionId")).toString();
    if (session.value(QStringLiteral("program")).toString() != QLatin1String("codex")
            || !isUuid(id) || !session.value(QStringLiteral("resumeCommand")).toString().isEmpty())
        return session;
    const QString rollout = codexRolloutFile(id);
    if (rollout.isEmpty())
        return session;
    QVariantMap updated = session;
    updated.insert(QStringLiteral("resumeCommand"), resumeCommandOf(QStringLiteral("codex"), id));
    const QString folder = codexRolloutFolder(rollout, id);
    if (!folder.isEmpty() && isKeepableFolder(folder))
        updated.insert(QStringLiteral("folder"), folder);
    return updated;
}

bool AiSessionLookup::quitAi(int processGroup, const QString &program,
                             const QString &sessionId) const
{
    const pid_t group = pid_t(processGroup);
    // To killpg(), 0 is this app's own group and a negative one a single
    // process; group 1 is launchd's.
    if (group <= 1 || group == getpgrp() || group == getpid())
        return false;
    // The process programOf() reads must still lead the group: once the
    // group has ended, its number can go to a process in another one.
    if (getpgid(group) != group)
        return false;
    if (resumeCommandOf(program, sessionId).isEmpty() || programOf(processGroup) != program
            || sessionOf(processGroup, program).value(QStringLiteral("sessionId")).toString() != sessionId)
        return false;
    return killpg(group, SIGTERM) == 0;
}

QVariantMap AiSessionLookup::savedMap(const SavedSession &saved) const
{
    // A Codex session can be resumed only once its first message is saved,
    // which recheck() looks for.
    if (saved.program == QLatin1String("codex"))
        return recheck(sessionMap(saved.program, saved.sessionId, saved.folder, QString()));
    return sessionMap(saved.program, saved.sessionId, saved.folder,
                      resumeCommandOf(saved.program, saved.sessionId));
}

QVariantMap AiSessionLookup::savedSession(const QString &paneSessionId)
{
    loadSaved();
    const auto it = m_saved.constFind(paneSessionId);
    return it == m_saved.cend() ? QVariantMap() : savedMap(*it);
}

double AiSessionLookup::savedAtMs(const QString &paneSessionId)
{
    loadSaved();
    const auto it = m_saved.constFind(paneSessionId);
    return it == m_saved.cend() ? 0 : double(it->savedAtMs);
}

bool AiSessionLookup::saveSession(const QString &paneSessionId, const QVariantMap &session)
{
    return keepSaved(m_saved, paneSessionId, session);
}

void AiSessionLookup::forgetSession(const QString &paneSessionId)
{
    forgetSaved(m_saved, paneSessionId);
}

void AiSessionLookup::supersedeSession(const QString &paneSessionId)
{
    loadSaved();
    const auto it = m_saved.find(paneSessionId);
    if (it == m_saved.end() || it->superseded)
        return;
    it->superseded = true;
    writeSaved();
}

bool AiSessionLookup::saveTabSession(const QString &tabId, const QVariantMap &session)
{
    return keepSaved(m_savedTabs, tabId, session);
}

void AiSessionLookup::forgetTabSession(const QString &tabId)
{
    forgetSaved(m_savedTabs, tabId);
}

// saveSession() and saveTabSession(): `session` kept in `store` under `key`.
bool AiSessionLookup::keepSaved(SavedSessions &store, const QString &key, const QVariantMap &session)
{
    if (!isUuid(key))
        return false;
    loadSaved();
    SavedSession saved;
    saved.program = session.value(QStringLiteral("program")).toString();
    saved.sessionId = session.value(QStringLiteral("sessionId")).toString();
    saved.folder = session.value(QStringLiteral("folder")).toString();
    if (resumeCommandOf(saved.program, saved.sessionId).isEmpty() || !isKeepableFolder(saved.folder)) {
        forgetSaved(store, key);
        return false;
    }

    const auto it = store.find(key);
    if (it != store.end() && it->program == saved.program && it->sessionId == saved.sessionId
            && it->folder == saved.folder) {
        if (!it->superseded)
            return m_savedUnwritten ? writeSaved() : true;
        it->superseded = false;
        return writeSaved();
    }
    saved.savedAtMs = QDateTime::currentMSecsSinceEpoch();
    store.insert(key, saved);
    while (store.size() > kMaxSavedSessions) {
        auto first = store.end();
        for (auto other = store.begin(); other != store.end(); ++other) {
            if (other.key() == key)
                continue;
            if (first == store.end() || (other->superseded && !first->superseded)
                    || (other->superseded == first->superseded && other->savedAtMs < first->savedAtMs))
                first = other;
        }
        if (first == store.end())
            break;
        store.erase(first);
    }
    return writeSaved();
}

void AiSessionLookup::forgetSaved(SavedSessions &store, const QString &key)
{
    loadSaved();
    if (store.remove(key) > 0)
        writeSaved();
}

// Read once, at the first use. Whatever does not pass the checks
// saveSession() makes is left out, and with more than kMaxSavedSessions panes'
// or tabs' sessions the ones the cap would keep are taken: superseded ones
// last, the ones kept most recently first.
void AiSessionLookup::loadSaved()
{
    if (m_savedLoaded)
        return;
    m_savedLoaded = true;

    QFile file(savedSessionsPath());
    if (!file.open(QIODevice::ReadOnly))
        return;
    const QByteArray data = file.read(kMaxSavedFileBytes + 1);
    if (data.size() > kMaxSavedFileBytes)
        return;
    const QJsonObject root = QJsonDocument::fromJson(data).object();
    if (root.value(QStringLiteral("format")).toString() != QLatin1String(kSavedFormat)
            || root.value(QStringLiteral("version")).toInt() != kSavedVersion)
        return;

    const auto read = [](const QJsonObject &records, SavedSessions &store) {
        std::vector<std::pair<QString, SavedSession>> found;
        for (auto it = records.constBegin(); it != records.constEnd(); ++it) {
            const QJsonObject record = it.value().toObject();
            if (!record.value(QStringLiteral("program")).isString()
                    || !record.value(QStringLiteral("sessionId")).isString()
                    || !record.value(QStringLiteral("folder")).isString())
                continue;
            SavedSession saved;
            saved.program = record.value(QStringLiteral("program")).toString();
            saved.sessionId = record.value(QStringLiteral("sessionId")).toString();
            saved.folder = record.value(QStringLiteral("folder")).toString();
            const double savedAt = record.value(QStringLiteral("savedAt")).toDouble();
            saved.savedAtMs = savedAt > 0 && savedAt < 1e15 ? qint64(savedAt) : 0;
            saved.superseded = record.value(QStringLiteral("superseded")).toBool();
            if (!isUuid(it.key()) || resumeCommandOf(saved.program, saved.sessionId).isEmpty()
                    || !isKeepableFolder(saved.folder))
                continue;
            found.emplace_back(it.key(), saved);
        }
        std::stable_sort(found.begin(), found.end(), [](const auto &a, const auto &b) {
            if (a.second.superseded != b.second.superseded)
                return !a.second.superseded;
            return a.second.savedAtMs > b.second.savedAtMs;
        });
        if (found.size() > size_t(kMaxSavedSessions))
            found.resize(size_t(kMaxSavedSessions));
        for (const auto &entry : found)
            store.insert(entry.first, entry.second);
    };
    read(root.value(QStringLiteral("panes")).toObject(), m_saved);
    read(root.value(QStringLiteral("tabs")).toObject(), m_savedTabs);
}

// The whole file, written to a new one that then takes its place, so that a
// crash leaves the old file or the new one, never part of either. A write
// that failed is made again by the next saveSession() or saveTabSession(),
// even one that changes nothing.
bool AiSessionLookup::writeSaved()
{
    const auto records = [](const SavedSessions &store) {
        QJsonObject out;
        for (auto it = store.cbegin(); it != store.cend(); ++it) {
            QJsonObject record{
                {QStringLiteral("program"), it->program},
                {QStringLiteral("sessionId"), it->sessionId},
                {QStringLiteral("folder"), it->folder},
                {QStringLiteral("savedAt"), double(it->savedAtMs)},
            };
            if (it->superseded)
                record.insert(QStringLiteral("superseded"), true);
            out.insert(it.key(), record);
        }
        return out;
    };
    const QJsonObject root{
        {QStringLiteral("format"), QLatin1String(kSavedFormat)},
        {QStringLiteral("version"), kSavedVersion},
        {QStringLiteral("panes"), records(m_saved)},
        {QStringLiteral("tabs"), records(m_savedTabs)},
    };

    m_savedUnwritten = true;
    const QString path = savedSessionsPath();
    // Nor through a symbolic link at the file's path: QSaveFile would replace
    // the file it points to.
    if (!isPrivateFolder(QFileInfo(path).absolutePath()) || QFileInfo(path).isSymLink())
        return false;
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly))
        return false;
    file.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    file.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
    if (!file.commit())
        return false;
    m_savedUnwritten = false;
    return true;
}

// ---- readTurn() ----
//
// What each program writes of a turn, measured with Claude Code 2.1.349,
// Codex 0.172, Copilot CLI 1.0.113 and Antigravity CLI 1.5.32, one JSON
// record a line:
//   Claude Code  ~/.claude/projects/<folder as a name>/<id>.jsonl. A prompt is
//                a "user" record whose origin.kind is "human" (older ones have
//                no origin; one that is a tool's result or starts with a tag is
//                the program's own). "assistant" records carry the model's
//                text and tool calls, one block each, with the call's usage
//                and stop_reason repeated under the same message.id:
//                "tool_use" when it went on to call a tool, "end_turn" (or
//                "stop_sequence", "refusal") when it was done. A user record
//                with no origin whose text starts "[Request interrupted" says
//                the person stopped the turn. Records of the tools it runs as
//                agents of its own are isSidechain. A user record of another
//                origin ("task-notification": a task it left running ended;
//                "peer": another agent's message) wakes it after it answered:
//                it answers that too, in the same turn. A prompt sent while
//                it works waits in its queue: a "queue-operation" record
//                "enqueue" with its words (with none while it compacts: its
//                prompt's record, at the end of the compact, names it by
//                "sentAtMs", the enqueue's time), then "dequeue" (the first one
//                waiting, as a turn ends, its "user" record next) or "remove"
//                with the same words (taken in between two of its calls, an
//                "attachment" record "queued_command" next, with the words as
//                its "prompt" and the origin "human"); "popAll" as the person
//                takes them all back to edit. Its own notes wait there too.
//                From 2.1.296 on (to 2.1.353, measured) a record of its
//                model's says "thinkingDisplay": "updates": its reasoning
//                comes as empty "thinking" blocks, and its notes to the
//                person as thinking blocks with words, drawn on its screen as
//                text is (often its answer to a prompt taken in while it
//                works). Another display ("summarized", with
//                showThinkingSummaries) puts a summary of its reasoning there.
//   Codex      its rollout file (codexRolloutFile). The prompt is the
//                "user" message whose content_item_metadata gives it the
//                provenance "user" (AGENTS.md comes as a user message too);
//                the answer is task_complete's last_agent_message, or a
//                message in the phase "final_answer", what it says on the way
//                a message in the phase "commentary"; turn_aborted ends a
//                turn stopped. A turn begins with task_started, its prompt
//                after it; a prompt sent while it works (0.179) comes inside
//                the turn, after a tool's output, with none before it: the
//                first commentary after it answers it. last_agent_message is
//                the final_answer's text again, without the tags of
//                directives it may end with. token_count events carry the
//                session's running totals and its context window. Edits are
//                patches inside the input of its tool calls.
//   Copilot CLI  ~/.copilot/session-state/<id>/events.jsonl: user.message,
//                assistant.message, its answer in the phase "final_answer",
//                one that calls tools with toolRequests (assistant.turn_end
//                follows each, not only the last); abort, the person stopped
//                the turn; session.usage_record for each call of its model,
//                with the most its prompt may hold; and system.notification,
//                a shell it left running ended, which it answers too.
//   Antigravity  ~/.gemini/antigravity-cli/brain/<id>/.system_generated/logs/
//                transcript.jsonl: USER_INPUT, the prompt inside
//                <USER_REQUEST>; PLANNER_RESPONSE, its words, tokens and
//                tool calls, its answer the words of one with no calls.
namespace {

// The most of a file read, from its end, a step at a time until the turn's
// prompt is in it: a turn that began before the last kTurnMaxBytes shows no
// prompt, nor what it read and wrote.
constexpr qint64 kTurnFirstBytes = 1024 * 1024;
constexpr qint64 kTurnMaxBytes = 32 * 1024 * 1024;
// The longest prompt, answer or note given, and the most files.
constexpr qsizetype kTurnTextMax = 4000;
constexpr qsizetype kTurnFilesMax = 40;
// The most turns readTurns() gives before the last, and the longest prompt or
// answer in them: a view of the turns shows an answer whole, as far as it can.
constexpr qsizetype kTurnsEarlierMax = 50;
constexpr qsizetype kTurnsTextMax = 20000;
// The most replies kept of a turn, the last ones (57 measured in one turn of
// Claude Code's woken again and again by its tasks).
constexpr qsizetype kTurnRepliesMax = 100;
// The most notes kept of a turn, the last ones.
constexpr qsizetype kTurnNotesMax = 200;
// The most prompts given as waiting in a tool's queue, the first ones.
constexpr qsizetype kTurnQueuedMax = 20;
// The most slash commands kept, the last ones, and the longest of what one
// wrote back.
constexpr qsizetype kTurnCommandsMax = 20;
constexpr qsizetype kTurnCommandOutputMax = 4000;

struct Turn {
    // Where the record being read starts in the file, in bytes; and the time
    // it gives, as written (lineTime() reads it).
    qint64 lineAt = -1;
    QString lineStamp;
    bool hasPrompt = false;
    QString prompt;
    // Where the turn's prompt is in the file, and its time (ms since the
    // epoch, -1 for a record that gives none); and whether the turn has
    // ended: answered, or stopped.
    qint64 at = -1;
    qint64 when = -1;
    bool ended = false;
    // Of Claude Code's record of the person's that began the turn: the uuid
    // of the record before it in the conversation ("parentUuid"), and its
    // place among the turns ("turnPosition", not written by older versions);
    // and whether anything of the model's has been written since.
    QString promptParent;
    QJsonObject promptPlace;
    bool begun = false;
    // The person's prompts the tool gave back unanswered, and so never took
    // (retake(), takenBack): where each was in the file, its time and words.
    struct Withdrawn {
        qint64 at;
        qint64 when;
        QString prompt;
    };
    QList<Withdrawn> withdrawn;
    // Where the person's prompts are in the file that the app saw given back
    // before the file could tell (AiSessionLookup::takeBackPrompt), read as
    // never sent; and the last of them read, held until what comes after it
    // says whether the tool took it after all (takeHeld(), dropHeld()).
    QList<qint64> takenBack;
    struct Held {
        qint64 at;
        qint64 when;
        QString prompt;
        QString parent;
        QJsonObject place;
    };
    bool holding = false;
    Held held;
    // The turn's replies, the oldest first, each named by where it is in the
    // file. More than one when something came in the background after the
    // tool answered (`woken`, until its next reply), which it answered too;
    // each such reply says so.
    struct Reply {
        qint64 at;
        qint64 when;
        QString text;
        bool woken;
    };
    QList<Reply> replies;
    // What the tool said on its way in the turn, and what it did with CRT
    // Plus's own tools (CrtPlusNotes), the oldest first, each named
    // by where it is in the file; `note` is the last while it stands: words
    // until something comes after them, a call until it has ended (`noteCall`,
    // its id, "" for words).
    struct Note {
        qint64 at;
        qint64 when;
        QString text;
    };
    QList<Note> notes;
    QString noteCall;
    bool woken = false;
    // The turn's prompt was taken in while the tool worked, and the tool has
    // said nothing since: the first words it says, also on its way, answer it
    // (answerMidTurn()).
    bool awaitsAnswer = false;
    // When something woke the tool after the turn had ended, the first time
    // since it did (-1 for none): it works again from then, with no prompt,
    // and maybe a while with no word either (Claude Code over its tools).
    qint64 wokenWhen = -1;
    // The turns before it, the oldest first: up to kTurnsEarlierMax.
    struct Past {
        qint64 at;
        qint64 when;
        QString prompt;
        QList<Reply> replies;
        QList<Note> notes;
        bool ended;
    };
    QList<Past> earlier;
    // This turn, as one of those.
    Past current() const { return {at, when, prompt, replies, notes, ended}; }
    // What waits in the tool's queue as the file ends, the first first: the
    // words of each, as the person's prompts and the tool's own notes went
    // in, and when it went in (ms since the epoch, -1 for none). Of the file,
    // not of a turn: begin() keeps it.
    struct Waiting {
        QString words;
        qint64 since;
    };
    QList<Waiting> queued;
    // A "dequeue" read whose record of what it took has not come yet: it
    // names none itself (takeDequeued()).
    bool dequeued = false;
    // A slash command taken from the queue that has not written its records
    // yet, its line; "" for none. Claude Code writes them once it is done, a
    // minute or more for a /compact.
    QString commandTaken;
    // Claude Code's slash commands that it ran itself, not its model, the
    // last kTurnCommandsMax: where each is in the file and its time, its line
    // as given, and what it wrote back once it did, `outAt` where (-1
    // before). Of the file too.
    struct Command {
        qint64 at;
        qint64 when;
        QString line;
        QString output;
        qint64 outAt;
    };
    QList<Command> commands;
    // When the tool last compacted the conversation by itself in the turn
    // (ms since the epoch, -1 for not), and the tokens it had before and has
    // after (compacted()).
    qint64 compactedWhen = -1;
    qint64 compactedFrom = 0, compactedTo = 0;
    // The tool's last answer: the one of the turn before until this turn
    // gives its own. And what it said last on its way to it, while the turn
    // goes on: words that came with a call of a tool, or that the tool marks
    // as its comments; gone as the answer comes or the turn ends without one.
    QString answer;
    QString note;
    // The model's calls in the turn, by id (Claude Code repeats one's usage on
    // each record of it): tokens in, tokens out.
    QHash<QString, QPair<qint64, qint64>> calls;
    qint64 read = 0, written = 0;
    bool counted = false;   // read and written are known
    qint64 context = -1, contextWindow = -1;
    QVariantList limits;   // Codex's (codexLimits)
    // The files, the last touched last: path, edited.
    QList<QPair<QString, bool>> files;

    // The time of the record being read, in ms since the epoch: -1 when it
    // gives none.
    qint64 lineTime() const
    {
        const QDateTime time = QDateTime::fromString(lineStamp, Qt::ISODateWithMs);
        return time.isValid() ? time.toMSecsSinceEpoch() : -1;
    }
    // What the dequeue read last took, as the record after it names it: one
    // of its words, else the one that went in when it says it was sent
    // (another agent's message, which it words its own way); the first
    // waiting with neither, or with no record after it. Not always the
    // first: Claude Code was measured to take a note of its own that went in
    // after another before it, the other taken later ("remove"), which taking
    // the first would have left waiting here for good, the person's next
    // prompt with it once that was taken in its place.
    void takeDequeued(const QString &words, qint64 sentAt)
    {
        if (!dequeued)
            return;
        dequeued = false;
        if (queued.isEmpty())
            return;
        const QString named = words.trimmed();
        qsizetype taken = -1;
        for (qsizetype i = 0; i < queued.size() && taken < 0 && !named.isEmpty(); i++)
            if (queued.at(i).words.trimmed() == named)
                taken = i;
        for (qsizetype i = 0; i < queued.size() && taken < 0 && sentAt > 0; i++)
            if (queued.at(i).since == sentAt)
                taken = i;
        const QString went = queued.takeAt(qMax<qsizetype>(0, taken)).words.trimmed();
        if (went.startsWith(QLatin1Char('/')))
            commandTaken = went;
    }
    void begin(const QString &text)
    {
        beginAt(text, lineAt, lineTime());
    }
    void beginAt(const QString &text, qint64 promptAt, qint64 promptWhen)
    {
        if (hasPrompt) {
            earlier.append(current());
            if (earlier.size() > kTurnsEarlierMax)
                earlier.removeFirst();
        }
        hasPrompt = true;
        prompt = text.trimmed();
        at = promptAt;
        when = promptWhen;
        ended = false;
        commandTaken.clear();
        promptParent.clear();
        promptPlace = QJsonObject();
        begun = false;
        replies.clear();
        notes.clear();
        woken = false;
        awaitsAnswer = false;
        wokenWhen = -1;
        compactedWhen = -1;
        note.clear();
        calls.clear();
        read = written = 0;
        counted = true;
        files.clear();
    }
    void touch(QString path, bool edited)
    {
        path = path.trimmed();
        // Antigravity CLI quotes its paths: "\"/Users/me/file\"".
        if (path.size() >= 2 && path.startsWith(QLatin1Char('"')) && path.endsWith(QLatin1Char('"')))
            path = path.mid(1, path.size() - 2);
        if (path.isEmpty())
            return;
        for (qsizetype i = 0; i < files.size(); i++) {
            if (files.at(i).first == path) {
                edited = edited || files.at(i).second;
                files.removeAt(i);
                break;
            }
        }
        files.append({path, edited});
    }
    void addCommand(const Command &command)
    {
        commands.append(command);
        if (commands.size() > kTurnCommandsMax)
            commands.removeFirst();
    }
    void command(const QString &line)
    {
        if (line.isEmpty())
            return;
        commandTaken.clear();
        addCommand({lineAt, lineTime(), line, QString(), -1});
    }
    // What the last command wrote back: its own, once, the next of its kind
    // in the file, which a command run while the model works can leave a
    // while for (a dialog of its own, closed later).
    void commandSaid(const QString &text)
    {
        // A compact of its own in between is no command's (compacted()).
        auto last = commands.rbegin();
        while (last != commands.rend() && !last->line.startsWith(QLatin1Char('/')))
            ++last;
        if (last == commands.rend() || last->outAt >= 0)
            return;
        last->output = text.left(kTurnCommandOutputMax);
        last->outAt = lineAt;
    }
    // The tool compacted the conversation by itself, with no command: told as
    // one is, its line saying so, with no "/".
    void compacted(qint64 from, qint64 to)
    {
        const bool midTurn = hasPrompt && !ended;
        const auto thousands = [](qint64 tokens) { return QString::number((tokens + 500) / 1000) + QLatin1Char('k'); };
        QString output;
        if (from > 0 && to > 0)
            output = QObject::tr("From %1 to %2 tokens. ").arg(thousands(from), thousands(to));
        output += QObject::tr("Details from earlier may be lost.");
        addCommand({lineAt, lineTime(), midTurn ? QObject::tr("Compacted in the middle of this task")
                                                : QObject::tr("Compacted by itself"), output, lineAt});
        if (!midTurn)
            return;
        compactedWhen = lineTime();
        compactedFrom = from;
        compactedTo = to;
    }
    void call(const QString &id, qint64 in, qint64 out)
    {
        calls.insert(id, {in, out});
    }
    void say(const QString &text, bool final)
    {
        if (text.isEmpty())
            return;
        if (final) {
            answer = text;
            replies.append({lineAt, lineTime(), text, woken && !replies.isEmpty()});
            trimReplies();
            woken = false;
            awaitsAnswer = false;
            wokenWhen = -1;
            note.clear();
            ended = true;
        } else {
            // Words on its way: the turn goes on, also after it seemed to
            // have ended.
            ended = false;
            noteCall.clear();
            // Written again, as with a record of its own for each block of
            // one message, it is the same note, which stands no more if it
            // did not; not after a reply.
            const qint64 before = qMax(notes.isEmpty() ? -1 : notes.last().at,
                                       replies.isEmpty() ? -1 : replies.last().at);
            // Each its own place, its identity to whom it is told, also of
            // several in one record.
            if (notes.isEmpty() || notes.last().text != text || before > notes.last().at) {
                notes.append({qMax(lineAt, before + 1), lineTime(), text});
                note = text;
            }
            if (notes.size() > kTurnNotesMax)
                notes.removeFirst();
        }
    }
    // The tool calls a tool of CRT Plus's, `call`, which `words` tell of
    // (CrtPlusNotes); "" for another's.
    void callsTool(const QString &words, const QString &call)
    {
        if (words.isEmpty())
            return;
        say(words, false);
        noteCall = call;
    }
    // `call` has ended: its note stands no more.
    void called(const QString &call)
    {
        if (noteCall.isEmpty() || noteCall != call)
            return;
        note.clear();
        noteCall.clear();
    }
    // The last replies only, and no notes from before the first of them.
    void trimReplies()
    {
        if (replies.size() <= kTurnRepliesMax)
            return;
        replies.removeFirst();
        while (!notes.isEmpty() && notes.first().at < replies.first().at)
            notes.removeFirst();
    }
    // The first words after a prompt taken in while the tool works: its
    // reply, the turn going on, not a note that the next one replaces.
    void answerMidTurn(const QString &text)
    {
        if (text.isEmpty())
            return;
        answer = text;
        replies.append({lineAt, lineTime(), text, false});
        trimReplies();
        woken = false;
        awaitsAnswer = false;
        note.clear();
    }
    // The turn's last reply given again as the turn ends: in its place, as
    // the same reply, or the turn's reply when it has none.
    void restate(const QString &text)
    {
        if (text.isEmpty())
            return;
        if (replies.isEmpty()) {
            say(text, true);
            return;
        }
        replies.last().text = answer = text;
        note.clear();
        ended = true;
        wokenWhen = -1;
    }
    // The turn has ended with nothing more to say: done, or stopped by the
    // person.
    void stop()
    {
        note.clear();
        ended = true;
        awaitsAnswer = false;
        wokenWhen = -1;
    }
    // Whether the person's prompt read now, of `parent` and `place`, is one
    // the tool gave back that is sent again, edited or not, in place of the
    // turn's: Claude Code puts a prompt stopped before it wrote anything for
    // it back into its own prompt, writing nothing, and the next one sent goes
    // where that one was, of the same parent and place; the first of a
    // conversation, of the same place, its parent the last record of the one
    // given back (measured, 2.1.354). A prompt taken from its queue, or sent
    // right after another, has the one before as its parent, and a place of
    // its own.
    bool givesAgain(const QString &parent, const QJsonObject &place) const
    {
        return hasPrompt && !ended && !begun && !awaitsAnswer
               && ((!parent.isEmpty() && parent == promptParent) || (!place.isEmpty() && place == promptPlace));
    }
    // The prompt sent again in place of the turn's.
    void retake(const QString &text)
    {
        withdrawn.append({at, when, prompt});
        if (withdrawn.size() > kTurnsEarlierMax)
            withdrawn.removeFirst();
        prompt = text.trimmed();
        at = lineAt;
        when = lineTime();
    }
    // The person's prompt read now is one the app saw given back
    // (takenBack): no turn of its own unless what comes next says so.
    void hold(const QString &text, const QString &parent, const QJsonObject &place)
    {
        holding = true;
        held = {lineAt, lineTime(), text.trimmed(), parent, place};
    }
    // The tool took the prompt held after all: it wrote something of its
    // model's, or was stopped, in its turn. Seen given back by mistake (the
    // same words typed into the tool's prompt while it worked).
    void takeHeld()
    {
        if (!holding)
            return;
        holding = false;
        beginAt(held.prompt, held.at, held.when);
        promptParent = held.parent;
        promptPlace = held.place;
    }
    // Another prompt of the person's, or the end of what is read, before any
    // of that: the one held was given back.
    void dropHeld()
    {
        if (!holding)
            return;
        holding = false;
        withdrawn.append({held.at, held.when, held.prompt});
        if (withdrawn.size() > kTurnsEarlierMax)
            withdrawn.removeFirst();
    }
    // Something not of the person's came in: a task of the tool's that ended
    // in the background, another agent's message.
    void wake()
    {
        if (ended && wokenWhen < 0)
            wokenWhen = lineTime();
        woken = true;
    }
};

QString textOf(const QJsonValue &content)
{
    if (content.isString())
        return content.toString();
    QStringList parts;
    const QJsonArray blocks = content.toArray();
    for (const QJsonValue &block : blocks) {
        const QJsonObject b = block.toObject();
        const QString type = b.value(QStringLiteral("type")).toString();
        if (type == QLatin1String("text") || type == QLatin1String("input_text")
                || type == QLatin1String("output_text"))
            parts << b.value(QStringLiteral("text")).toString();
    }
    return parts.join(QLatin1Char('\n'));
}

qint64 number(const QJsonObject &o, const char *key)
{
    return qint64(o.value(QLatin1String(key)).toDouble());
}

// What is used of a plan for one span of time, as readTurn()'s "limits" has it.
QVariantMap limitOf(double minutes, double used, double resetsAt)
{
    return {{QStringLiteral("minutes"), minutes}, {QStringLiteral("used"), used}, {QStringLiteral("resetsAt"), resetsAt}};
}

// Codex's, as the "rate_limits" of a token_count record says it.
QVariantList codexLimits(const QJsonObject &limits)
{
    QVariantList list;
    for (const char *span : {"primary", "secondary"}) {
        const QJsonObject limit = limits.value(QLatin1String(span)).toObject();
        if (limit.contains(QStringLiteral("used_percent")))
            list.append(limitOf(double(number(limit, "window_minutes")), limit.value(QStringLiteral("used_percent")).toDouble(),
                                double(number(limit, "resets_at") * 1000)));
    }
    return list;
}

// A slash command's record in Claude Code's file, "<command-name>/effort
// </command-name> ... <command-args>max</command-args>": its line as given,
// "/effort max".
QString claudeCommandLine(const QString &text)
{
    static const QRegularExpression name(QStringLiteral("<command-name>\\s*(.*?)\\s*</command-name>"),
                                         QRegularExpression::DotMatchesEverythingOption);
    static const QRegularExpression args(QStringLiteral("<command-args>(.*?)</command-args>"),
                                         QRegularExpression::DotMatchesEverythingOption);
    QString line = name.match(text).captured(1);
    if (line.isEmpty())
        return line;
    if (!line.startsWith(QLatin1Char('/')))
        line.prepend(QLatin1Char('/'));
    const QString given = args.match(text).captured(1).trimmed();
    return given.isEmpty() ? line : line + QLatin1Char(' ') + given;
}

// What a slash command wrote back: the text inside its tags, without the
// terminal's color codes it keeps ("\x1b[2mCompacted ...").
QString claudeCommandOutput(const QString &text)
{
    static const QRegularExpression tags(QStringLiteral("</?local-command-std(?:out|err)>"));
    static const QRegularExpression escapes(QStringLiteral("\x1b\\[[0-9;?]*[ -/]*[@-~]"));
    QString out = text;
    out.remove(tags);
    out.remove(escapes);
    return out.trimmed();
}

void claudeRecord(const QJsonObject &r, Turn &turn)
{
    if (r.value(QStringLiteral("isSidechain")).toBool())
        return;
    const QString type = r.value(QStringLiteral("type")).toString();
    const QJsonObject message = r.value(QStringLiteral("message")).toObject();
    const QJsonValue content = message.value(QStringLiteral("content"));
    if (type == QLatin1String("queue-operation")) {
        // A dequeue or a remove whose enqueue came before what is read finds
        // nothing to take, or takes one of the same words. A dequeue takes
        // what the person's record after it names (takeDequeued()).
        const QString operation = r.value(QStringLiteral("operation")).toString();
        const QString words = r.value(QStringLiteral("content")).toString();
        if (operation != QLatin1String("enqueue"))
            turn.takeDequeued(QString(), -1);
        if (operation == QLatin1String("enqueue")) {
            turn.queued.append({words, turn.lineTime()});
        } else if (operation == QLatin1String("dequeue")) {
            turn.dequeued = true;
        } else if (operation == QLatin1String("remove")) {
            for (qsizetype i = 0; i < turn.queued.size(); i++) {
                if (turn.queued.at(i).words == words) {
                    turn.queued.removeAt(i);
                    break;
                }
            }
        } else if (operation == QLatin1String("popAll")) {
            turn.queued.clear();
        }
        return;
    }
    if (type == QLatin1String("attachment")) {
        // A prompt of the person's taken from the queue while the tool works,
        // which it goes on to answer: a turn of its own, as one that waited
        // for the end of the turn before is.
        const QJsonObject attachment = r.value(QStringLiteral("attachment")).toObject();
        if (attachment.value(QStringLiteral("type")).toString() == QLatin1String("queued_command")
                && attachment.value(QStringLiteral("origin")).toObject().value(QStringLiteral("kind")).toString()
                       == QLatin1String("human")) {
            const QString text = textOf(attachment.value(QStringLiteral("prompt")));
            if (!text.trimmed().isEmpty()) {
                turn.takeHeld();
                turn.begin(text);
                turn.awaitsAnswer = true;
            }
        }
        return;
    }
    if (type == QLatin1String("system")) {
        // A slash command it ran itself, or what it wrote back, as a record
        // of the program's own, its text its own "content", not a message's.
        // Some commands are written so, others as records of the person's
        // (below), by the same versions; a command's line and what it wrote
        // back can be one of each.
        const QString subtype = r.value(QStringLiteral("subtype")).toString();
        if (subtype == QLatin1String("compact_boundary")) {
            // A /compact ("manual") has its command's records.
            const QJsonObject compact = r.value(QStringLiteral("compactMetadata")).toObject();
            if (compact.value(QStringLiteral("trigger")).toString() == QLatin1String("auto"))
                turn.compacted(number(compact, "preTokens"), number(compact, "postTokens"));
            return;
        }
        if (subtype != QLatin1String("local_command"))
            return;
        const QString text = r.value(QStringLiteral("content")).toString();
        if (text.contains(QLatin1String("<command-name>")))
            turn.command(claudeCommandLine(text));
        else if (text.startsWith(QLatin1String("<local-command-stdout>"))
                 || text.startsWith(QLatin1String("<local-command-stderr>")))
            turn.commandSaid(claudeCommandOutput(text));
        return;
    }
    if (type == QLatin1String("user")) {
        bool toolResult = false;
        const QJsonArray blocks = content.toArray();
        for (const QJsonValue &value : blocks) {
            const QJsonObject block = value.toObject();
            if (block.value(QStringLiteral("type")).toString() != QLatin1String("tool_result"))
                continue;
            toolResult = true;
            turn.called(block.value(QStringLiteral("tool_use_id")).toString());
        }
        // What a dequeue just before took, the person's or not: this one
        // ("sentAtMs" when it went in, for one taken from the queue), not a
        // tool's result.
        const QString text = toolResult ? QString() : textOf(content);
        if (!toolResult) {
            const QJsonValue sentAt = r.value(QStringLiteral("sentAtMs"));
            turn.takeDequeued(text, sentAt.isDouble() ? qint64(sentAt.toDouble()) : -1);
        }
        const QString origin = r.value(QStringLiteral("origin")).toObject().value(QStringLiteral("kind")).toString();
        // Not the person's: what wakes the model after it answered (another
        // agent's message comes as isMeta too).
        if (!origin.isEmpty() && origin != QLatin1String("human")) {
            turn.wake();
            return;
        }
        if (r.value(QStringLiteral("isMeta")).toBool() || r.value(QStringLiteral("isCompactSummary")).toBool()
                || toolResult)
            return;
        // A slash command it ran itself, then what it wrote back, each a
        // record of its own: no turn of its model's.
        if (origin.isEmpty() && text.contains(QLatin1String("<command-name>"))) {
            turn.command(claudeCommandLine(text));
            return;
        }
        if (origin.isEmpty() && (text.startsWith(QLatin1String("<local-command-stdout>"))
                                 || text.startsWith(QLatin1String("<local-command-stderr>")))) {
            turn.commandSaid(claudeCommandOutput(text));
            return;
        }
        // The program's own note that the person stopped the turn.
        if (origin.isEmpty() && text.startsWith(QLatin1String("[Request interrupted"))) {
            turn.takeHeld();
            turn.stop();
            return;
        }
        if (origin == QLatin1String("human")
                || (origin.isEmpty() && !text.trimmed().isEmpty() && !text.trimmed().startsWith(QLatin1Char('<')))) {
            const QString parent = r.value(QStringLiteral("parentUuid")).toString();
            const QJsonObject place = r.value(QStringLiteral("turnPosition")).toObject();
            turn.dropHeld();
            if (turn.takenBack.contains(turn.lineAt)) {
                turn.hold(text, parent, place);
                return;
            }
            if (turn.givesAgain(parent, place))
                turn.retake(text);
            else
                turn.begin(text);
            turn.promptParent = parent;
            turn.promptPlace = place;
        }
        return;
    }
    if (type != QLatin1String("assistant"))
        return;
    turn.takeHeld();
    turn.begun = true;
    const QJsonObject usage = message.value(QStringLiteral("usage")).toObject();
    if (!usage.isEmpty()) {
        const qint64 in = number(usage, "input_tokens") + number(usage, "cache_read_input_tokens")
                          + number(usage, "cache_creation_input_tokens");
        const qint64 out = number(usage, "output_tokens");
        turn.call(message.value(QStringLiteral("id")).toString(), in, out);
        turn.context = in + out;
    }
    // Words the model said before it called a tool (stop_reason "tool_use")
    // are on its way to its answer, except the first after a prompt taken in
    // while it works, which answer that prompt; any others are its answer,
    // those of a reply cut short too, which has no stop_reason. Done with no
    // words of its own, it has nothing on its way any more.
    const QString stop = message.value(QStringLiteral("stop_reason")).toString();
    const bool onItsWay = stop == QLatin1String("tool_use");
    if (!stop.isEmpty() && !onItsWay)
        turn.stop();
    // Under the display "updates", a thinking block with words is a note to
    // the person, drawn as text is: said on its way, and one such answers a
    // prompt taken in while the tool works. Its reasoning comes empty. Under
    // any other display, or none, a block's words can be that reasoning,
    // summed up or whole: never shown.
    const bool updates = r.value(QStringLiteral("thinkingDisplay")).toString() == QLatin1String("updates");
    const QJsonArray blocks = content.toArray();
    for (const QJsonValue &value : blocks) {
        const QJsonObject block = value.toObject();
        const QString kind = block.value(QStringLiteral("type")).toString();
        if (kind == QLatin1String("text")) {
            const QString text = block.value(QStringLiteral("text")).toString().trimmed();
            if (onItsWay && turn.awaitsAnswer)
                turn.answerMidTurn(text);
            else
                turn.say(text, !onItsWay);
        } else if (kind == QLatin1String("thinking")) {
            const QString words = updates ? block.value(QStringLiteral("thinking")).toString().trimmed() : QString();
            if (turn.awaitsAnswer)
                turn.answerMidTurn(words);
            else if (onItsWay || stop.isEmpty())
                turn.say(words, false);
        } else if (kind == QLatin1String("tool_use")) {
            const QString name = block.value(QStringLiteral("name")).toString();
            const QJsonObject input = block.value(QStringLiteral("input")).toObject();
            if (name == QLatin1String("Edit") || name == QLatin1String("Write") || name == QLatin1String("MultiEdit"))
                turn.touch(input.value(QStringLiteral("file_path")).toString(), true);
            else if (name == QLatin1String("NotebookEdit"))
                turn.touch(input.value(QStringLiteral("notebook_path")).toString(), true);
            else if (name == QLatin1String("Read"))
                turn.touch(input.value(QStringLiteral("file_path")).toString(), false);
            turn.callsTool(CrtPlusNotes::noteOf(name, input), block.value(QStringLiteral("id")).toString());
        }
    }
}

// The running totals of a Codex session where its turn began: unknown (-1)
// until a token_count is read, or the file is read from its start.
struct CodexTotals {
    qint64 in = -1, out = -1;
};

// `started`: a task_started read, and no prompt since.
void codexRecord(const QJsonObject &r, Turn &turn, CodexTotals &last, CodexTotals &atPrompt, bool &started)
{
    const QString type = r.value(QStringLiteral("type")).toString();
    const QJsonObject payload = r.value(QStringLiteral("payload")).toObject();
    const QString kind = payload.value(QStringLiteral("type")).toString();
    if (type == QLatin1String("response_item") && kind == QLatin1String("message")) {
        const QString role = payload.value(QStringLiteral("role")).toString();
        const QJsonArray content = payload.value(QStringLiteral("content")).toArray();
        if (role == QLatin1String("user")) {
            const QJsonArray meta = payload.value(QStringLiteral("internal_chat_message_metadata_passthrough")).toObject()
                                        .value(QStringLiteral("content_item_metadata")).toArray();
            QStringList parts;
            for (qsizetype i = 0; i < content.size() && i < meta.size(); i++) {
                const QString provenance = meta.at(i).toObject().value(QStringLiteral("provenance")).toObject()
                                               .value(QStringLiteral("type")).toString();
                if (provenance == QLatin1String("user"))
                    parts << content.at(i).toObject().value(QStringLiteral("text")).toString();
            }
            if (!parts.isEmpty()) {
                // Taken in while it works. Not after a task_started: a turn
                // that never ended (Codex quit as it worked), then resumed.
                const bool midTurn = turn.hasPrompt && !turn.ended && !started;
                started = false;
                turn.begin(parts.join(QLatin1Char('\n')));
                turn.awaitsAnswer = midTurn;
                atPrompt = last;
                turn.counted = last.in >= 0;
            }
        } else if (role == QLatin1String("assistant")) {
            const QString phase = payload.value(QStringLiteral("phase")).toString();
            const QString text = textOf(content).trimmed();
            if (phase == QLatin1String("commentary") && turn.awaitsAnswer)
                turn.answerMidTurn(text);
            else if (phase == QLatin1String("final_answer") || phase == QLatin1String("commentary"))
                turn.say(text, phase == QLatin1String("final_answer"));
        }
    } else if (type == QLatin1String("event_msg") && kind == QLatin1String("task_started")) {
        started = true;
    } else if (type == QLatin1String("event_msg")
               && (kind == QLatin1String("task_complete") || kind == QLatin1String("turn_aborted"))) {
        // The turn has ended, done or stopped by the person: its answer as
        // the person reads it, a reply of its own only in a turn with none.
        turn.restate(payload.value(QStringLiteral("last_agent_message")).toString().trimmed());
        turn.stop();
    } else if (type == QLatin1String("event_msg") && kind == QLatin1String("item_completed")) {
        // A tool of an MCP server's, called by its model or from inside the
        // script of its exec tool: told as it has ended.
        const QJsonObject item = payload.value(QStringLiteral("item")).toObject();
        if (item.value(QStringLiteral("type")).toString() == QLatin1String("McpToolCall")) {
            const QString id = item.value(QStringLiteral("id")).toString();
            turn.callsTool(CrtPlusNotes::noteOf(item.value(QStringLiteral("server")).toString(),
                                                item.value(QStringLiteral("tool")).toString(),
                                                item.value(QStringLiteral("arguments")).toObject()), id);
            turn.called(id);
        }
    } else if (type == QLatin1String("event_msg") && kind == QLatin1String("token_count")) {
        const QJsonObject limits = payload.value(QStringLiteral("rate_limits")).toObject();
        if (!limits.isEmpty())
            turn.limits = codexLimits(limits);
        const QJsonObject info = payload.value(QStringLiteral("info")).toObject();
        if (info.isEmpty())
            return;
        const QJsonObject total = info.value(QStringLiteral("total_token_usage")).toObject();
        last.in = number(total, "input_tokens");   // with the cached ones
        last.out = number(total, "output_tokens");
        const QJsonObject call = info.value(QStringLiteral("last_token_usage")).toObject();
        turn.context = number(call, "input_tokens") + number(call, "output_tokens");
        if (info.contains(QStringLiteral("model_context_window")))
            turn.contextWindow = number(info, "model_context_window");
        if (turn.counted && atPrompt.in >= 0) {
            turn.read = last.in - atPrompt.in;
            turn.written = last.out - atPrompt.out;
        }
    } else if (type == QLatin1String("response_item")
               && (kind == QLatin1String("custom_tool_call") || kind == QLatin1String("function_call"))) {
        // A patch, given to apply_patch or inside the script of its exec tool,
        // where its line breaks are a string's escapes.
        const QString input = payload.value(QStringLiteral("input")).toString()
                              + payload.value(QStringLiteral("arguments")).toString();
        static const QRegularExpression file(QStringLiteral("\\*\\*\\* (?:Add|Update|Delete) File: ([^\\\\\\n\"']+)"));
        for (auto it = file.globalMatch(input); it.hasNext();)
            turn.touch(it.next().captured(1), true);
    }
}

void copilotRecord(const QJsonObject &r, Turn &turn)
{
    const QString type = r.value(QStringLiteral("type")).toString();
    const QJsonObject data = r.value(QStringLiteral("data")).toObject();
    if (type == QLatin1String("user.message")) {
        turn.begin(data.value(QStringLiteral("content")).toString());
    } else if (type == QLatin1String("assistant.message")) {
        // Its answer is in the phase "final_answer", or in none for a message
        // that calls no tool; the rest is on its way to it.
        const QString phase = data.value(QStringLiteral("phase")).toString();
        const QJsonArray calls = data.value(QStringLiteral("toolRequests")).toArray();
        turn.say(data.value(QStringLiteral("content")).toString().trimmed(),
                 phase == QLatin1String("final_answer") || (phase.isEmpty() && calls.isEmpty()));
        for (const QJsonValue &value : calls) {
            const QJsonObject call = value.toObject();
            turn.callsTool(CrtPlusNotes::noteOf(call.value(QStringLiteral("mcpServerName")).toString(),
                                                call.value(QStringLiteral("mcpToolName")).toString(),
                                                call.value(QStringLiteral("arguments")).toObject()),
                       call.value(QStringLiteral("toolCallId")).toString());
        }
    } else if (type == QLatin1String("tool.execution_complete")) {
        turn.called(data.value(QStringLiteral("toolCallId")).toString());
    } else if (type == QLatin1String("abort")) {
        turn.stop();
    } else if (type == QLatin1String("system.notification")) {
        turn.wake();
    } else if (type == QLatin1String("session.usage_record")) {
        const QJsonObject usage = data.value(QStringLiteral("usage")).toObject();
        const qint64 in = number(usage, "inputTokens");   // with the cached ones
        const qint64 out = number(usage, "outputTokens");
        turn.call(r.value(QStringLiteral("id")).toString(), in, out);
        turn.context = in + out;
        if (usage.contains(QStringLiteral("maxPromptTokens")))
            turn.contextWindow = number(usage, "maxPromptTokens");
    }
}

void antigravityRecord(const QJsonObject &r, Turn &turn)
{
    const QString type = r.value(QStringLiteral("type")).toString();
    if (type == QLatin1String("USER_INPUT")) {
        QString text = r.value(QStringLiteral("content")).toString();
        const qsizetype open = text.indexOf(QLatin1String("<USER_REQUEST>"));
        const qsizetype close = text.indexOf(QLatin1String("</USER_REQUEST>"));
        if (open >= 0 && close > open)
            text = text.mid(open + 14, close - open - 14);
        turn.begin(text);
        return;
    }
    // A step's calls have no ids: what they gave is the step after it.
    const QString anyCall = QStringLiteral("call");
    if (type != QLatin1String("PLANNER_RESPONSE")) {
        turn.called(anyCall);
        return;
    }
    // A step's words that come with calls of tools are on the way to its
    // answer, the words of one with none.
    const QJsonArray calls = r.value(QStringLiteral("tool_calls")).toArray();
    turn.say(r.value(QStringLiteral("content")).toString().trimmed(), calls.isEmpty());
    // Not on every step.
    if (r.contains(QStringLiteral("input_tokens"))) {
        const qint64 in = number(r, "input_tokens") + number(r, "cache_read_tokens");
        const qint64 out = number(r, "output_tokens");
        turn.call(QString::number(number(r, "step_index")), in, out);
        turn.context = in + out;
    }
    for (const QJsonValue &value : calls) {
        const QJsonObject call = value.toObject();
        const QString name = call.value(QStringLiteral("name")).toString();
        const QJsonObject args = call.value(QStringLiteral("args")).toObject();
        if (name == QLatin1String("write_to_file"))
            turn.touch(args.value(QStringLiteral("TargetFile")).toString(), true);
        else if (name == QLatin1String("write_file"))
            turn.touch(args.value(QStringLiteral("Path")).toString(), true);
        else if (name == QLatin1String("view_file"))
            turn.touch(args.value(QStringLiteral("AbsolutePath")).toString(), false);
        else if (name == QLatin1String("read_file"))
            turn.touch(args.value(QStringLiteral("Path")).toString(), false);
        else if (name == QLatin1String("call_mcp_tool"))
            // Each value is written as JSON of its own: "\"crt-plus\"".
            turn.callsTool(CrtPlusNotes::noteOf(args.value(QStringLiteral("ServerName")).toString().remove(QLatin1Char('"')),
                                                args.value(QStringLiteral("ToolName")).toString().remove(QLatin1Char('"')),
                                                QJsonDocument::fromJson(args.value(QStringLiteral("Arguments")).toString().toUtf8())
                                                    .object()), anyCall);
    }
}

// The file `program` keeps session `id` in; an empty string when there is none.
QString turnFileOf(const QString &program, const QString &id)
{
    if (!isUuid(id))
        return QString();
    const QString home = QDir::homePath();
    if (program == QLatin1String("claude")) {
        // Under a folder named after the session's, in a way of Claude Code's
        // own: each is looked in.
        const QDir projects(home + QStringLiteral("/.claude/projects"));
        const QStringList folders = projects.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
        for (const QString &folder : folders) {
            const QString path = projects.filePath(folder + QLatin1Char('/') + id + QStringLiteral(".jsonl"));
            if (QFileInfo(path).isFile())
                return path;
        }
        return QString();
    }
    if (program == QLatin1String("codex"))
        return codexRolloutFile(id);
    QString path;
    if (program == QLatin1String("copilot"))
        path = home + QStringLiteral("/.copilot/session-state/") + id + QStringLiteral("/events.jsonl");
    else if (program == QLatin1String("agy"))
        path = home + QStringLiteral("/.gemini/antigravity-cli/brain/") + id
               + QStringLiteral("/.system_generated/logs/transcript.jsonl");
    return QFileInfo(path).isFile() ? path : QString();
}

// Read the turn from the last `bytes` of `file`: its whole lines; Claude
// Code's prompts at `takenBack` as given back (Turn::takenBack).
Turn readTurnFrom(QFile &file, const QString &program, qint64 bytes, bool *fromStart,
                  const QList<qint64> &takenBack)
{
    const qint64 size = file.size();
    const qint64 start = qMax<qint64>(0, size - bytes);
    *fromStart = start == 0;
    Turn turn;
    turn.takenBack = takenBack;
    CodexTotals last, atPrompt;
    bool started = false;
    if (*fromStart) last = atPrompt = CodexTotals{0, 0};
    if (!file.seek(start))
        return turn;
    QByteArray data = file.read(size - start);
    qsizetype from = 0;
    if (start > 0) {
        from = data.indexOf('\n') + 1;   // a line cut at the start
        if (from == 0)
            return turn;
    }
    while (from < data.size()) {
        qsizetype end = data.indexOf('\n', from);
        if (end < 0)
            end = data.size();   // a line still being written: fromJson refuses it
        const QJsonObject r = QJsonDocument::fromJson(data.mid(from, end - from)).object();
        turn.lineAt = start + from;
        from = end + 1;
        if (r.isEmpty())
            continue;
        // Each tool's record says when it was written ("2026-12-17T09:44:36Z",
        // or with ms), Antigravity CLI's by another name.
        turn.lineStamp = r.value(program == QLatin1String("agy") ? QStringLiteral("created_at")
                                                                 : QStringLiteral("timestamp")).toString();
        if (program == QLatin1String("claude"))
            claudeRecord(r, turn);
        else if (program == QLatin1String("codex"))
            codexRecord(r, turn, last, atPrompt, started);
        else if (program == QLatin1String("copilot"))
            copilotRecord(r, turn);
        else
            antigravityRecord(r, turn);
    }
    // A dequeue whose record of what it took is still to be written.
    turn.takeDequeued(QString(), -1);
    turn.dropHeld();
    if (program != QLatin1String("codex") && turn.counted) {
        for (const auto &call : std::as_const(turn.calls)) {
            turn.read += call.first;
            turn.written += call.second;
        }
    }
    return turn;
}

QVariantMap turnMap(const Turn &turn, const QString &folder)
{
    QVariantMap out;
    if (turn.hasPrompt && !turn.prompt.isEmpty())
        out.insert(QStringLiteral("prompt"), turn.prompt.left(kTurnTextMax));
    if (!turn.answer.isEmpty())
        out.insert(QStringLiteral("answer"), turn.answer.left(kTurnTextMax));
    if (!turn.note.isEmpty())
        out.insert(QStringLiteral("note"), turn.note.left(kTurnTextMax));
    if (turn.hasPrompt && turn.counted && (turn.read > 0 || turn.written > 0)) {
        out.insert(QStringLiteral("read"), double(turn.read));
        out.insert(QStringLiteral("written"), double(turn.written));
    }
    if (turn.context >= 0)
        out.insert(QStringLiteral("context"), double(turn.context));
    if (turn.contextWindow > 0)
        out.insert(QStringLiteral("contextWindow"), double(turn.contextWindow));
    if (!turn.limits.isEmpty())
        out.insert(QStringLiteral("limits"), turn.limits);
    if (turn.compactedWhen >= 0)
        out.insert(QStringLiteral("compacted"), QVariantMap{{QStringLiteral("when"), double(turn.compactedWhen)},
                                                            {QStringLiteral("from"), double(turn.compactedFrom)},
                                                            {QStringLiteral("to"), double(turn.compactedTo)}});
    QVariantList files;
    const QString base = folder.endsWith(QLatin1Char('/')) ? folder : folder + QLatin1Char('/');
    for (qsizetype i = turn.files.size() - 1; i >= 0 && files.size() < kTurnFilesMax; i--) {
        QString path = turn.files.at(i).first;
        if (!folder.isEmpty() && path.startsWith(base))
            path = path.mid(base.size());
        files.append(QVariantMap{{QStringLiteral("op"), turn.files.at(i).second ? QStringLiteral("edited")
                                                                                 : QStringLiteral("read")},
                                 {QStringLiteral("path"), path}});
    }
    if (!files.isEmpty())
        out.insert(QStringLiteral("files"), files);
    if (!turn.queued.isEmpty()) {
        QStringList queued;
        QVariantList queuedAt;
        for (qsizetype i = 0; i < turn.queued.size() && i < kTurnQueuedMax; i++) {
            queued << turn.queued.at(i).words.left(kTurnsTextMax);
            queuedAt << double(turn.queued.at(i).since);
        }
        out.insert(QStringLiteral("queued"), queued);
        out.insert(QStringLiteral("queuedAt"), queuedAt);
    }
    if (!turn.commandTaken.isEmpty())
        out.insert(QStringLiteral("commandTaken"), turn.commandTaken.left(kTurnsTextMax));
    return out;
}

// readTurns()'s "turns": the last turn and up to `earlier` before it.
QVariantList turnsList(const Turn &turn, int earlier)
{
    QVariantList out;
    if (!turn.hasPrompt)
        return out;
    const auto cut = [](const QString &text) {
        return text.size() > kTurnsTextMax ? text.left(kTurnsTextMax) + QStringLiteral("\u2026") : text;
    };
    const auto item = [&cut](const Turn::Past &one) {
        QVariantList said;
        for (const Turn::Reply &reply : one.replies)
            said.append(QVariantMap{{QStringLiteral("at"), double(reply.at)}, {QStringLiteral("when"), double(reply.when)},
                                    {QStringLiteral("text"), cut(reply.text)}, {QStringLiteral("woken"), reply.woken}});
        QVariantList onItsWay;
        for (const Turn::Note &note : one.notes)
            onItsWay.append(QVariantMap{{QStringLiteral("at"), double(note.at)}, {QStringLiteral("when"), double(note.when)},
                                        {QStringLiteral("text"), note.text.left(kTurnTextMax)}});
        return QVariantMap{{QStringLiteral("at"), double(one.at)}, {QStringLiteral("when"), double(one.when)},
                           {QStringLiteral("prompt"), cut(one.prompt)}, {QStringLiteral("replies"), said},
                           {QStringLiteral("notes"), onItsWay},
                           {QStringLiteral("ended"), one.ended}};
    };
    for (qsizetype i = qMax<qsizetype>(0, turn.earlier.size() - earlier); i < turn.earlier.size(); i++)
        out.append(item(turn.earlier.at(i)));
    QVariantMap last = item(turn.current());
    last.insert(QStringLiteral("wokenWhen"), double(turn.wokenWhen));
    out.append(last);
    return out;
}

// readTurns()'s "withdrawn": the prompts given back read, the oldest first.
QVariantList withdrawnList(const Turn &turn)
{
    QVariantList out;
    for (const Turn::Withdrawn &gone : turn.withdrawn)
        out.append(QVariantMap{{QStringLiteral("at"), double(gone.at)}, {QStringLiteral("when"), double(gone.when)},
                               {QStringLiteral("prompt"), gone.prompt.left(kTurnsTextMax)}});
    return out;
}

// readTurns()'s "commands": those since the first turn turnsList() gives, or
// all those read when it gives every turn read, which no turn left out comes
// between.
QVariantList commandsList(const Turn &turn, int earlier)
{
    qint64 since = -1;
    if (turn.hasPrompt) {
        const qsizetype first = qMax<qsizetype>(0, turn.earlier.size() - earlier);
        if (first > 0)
            since = first < turn.earlier.size() ? turn.earlier.at(first).at : turn.at;
    }
    QVariantList out;
    for (const Turn::Command &command : turn.commands) {
        if (command.at < since)
            continue;
        out.append(QVariantMap{{QStringLiteral("at"), double(command.at)}, {QStringLiteral("when"), double(command.when)},
                               {QStringLiteral("line"), command.line},
                               {QStringLiteral("output"), command.output},
                               {QStringLiteral("outAt"), double(command.outAt)}});
    }
    return out;
}

// ---- listCommands()

// The most commands listed, the most of a file read for what heads it, and
// the most of a command's description kept.
constexpr qsizetype kCommandsMax = 400;
constexpr qint64 kCommandHeadBytes = 16 * 1024;
constexpr qsizetype kCommandAboutMax = 300;

// What heads a command's or a skill's Markdown file, between two "---"
// lines: its plain "key: value" lines, a value folded over the indented lines
// under it (">", "|"); and "" for the first line of what follows, its
// description when it gives none.
QHash<QString, QString> commandHead(const QString &path)
{
    QHash<QString, QString> head;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return head;
    const QStringList lines = QString::fromUtf8(file.read(kCommandHeadBytes)).split(QLatin1Char('\n'));
    qsizetype i = 0;
    if (!lines.isEmpty() && lines.first().trimmed() == QLatin1String("---")) {
        QString key;
        for (i = 1; i < lines.size(); i++) {
            const QString line = lines.at(i);
            if (line.trimmed() == QLatin1String("---")) {
                i++;
                break;
            }
            if (!key.isEmpty() && (line.startsWith(QLatin1Char(' ')) || line.startsWith(QLatin1Char('\t')))) {
                QString &value = head[key];
                value = value.isEmpty() ? line.trimmed() : value + QLatin1Char(' ') + line.trimmed();
                continue;
            }
            const qsizetype colon = line.indexOf(QLatin1Char(':'));
            if (colon <= 0 || line.startsWith(QLatin1Char(' '))) {
                key.clear();
                continue;
            }
            key = line.left(colon).trimmed();
            QString value = line.mid(colon + 1).trimmed();
            if (value == QLatin1String(">") || value == QLatin1String("|") || value == QLatin1String(">-")
                    || value == QLatin1String("|-"))
                value.clear();
            if (value.size() >= 2 && (value.startsWith(QLatin1Char('"')) || value.startsWith(QLatin1Char('\'')))
                    && value.endsWith(value.front()))
                value = value.mid(1, value.size() - 2);
            head.insert(key, value);
        }
    }
    for (; i < lines.size(); i++) {
        QString line = lines.at(i).trimmed();
        while (line.startsWith(QLatin1Char('#')))
            line = line.mid(1).trimmed();
        if (!line.isEmpty()) {
            head.insert(QString(), line);
            break;
        }
    }
    return head;
}

struct CommandList {
    QVariantList list;
    QSet<QString> names;

    void add(const QString &name, const QHash<QString, QString> &head, const QString &from)
    {
        if (name.isEmpty() || names.contains(name) || list.size() >= kCommandsMax)
            return;
        names.insert(name);
        const QString about = head.value(QStringLiteral("description"), head.value(QString()));
        list.append(QVariantMap{{QStringLiteral("name"), name},
                                {QStringLiteral("hint"), head.value(QStringLiteral("argument-hint"))},
                                {QStringLiteral("about"), about.left(kCommandAboutMax)},
                                {QStringLiteral("from"), from}});
    }
    // The Markdown files under `dir`, each a command named by its path in it,
    // a folder's "/" a ":", after `prefix`.
    void addCommandFiles(const QString &dir, const QString &prefix, const QString &from)
    {
        const QDir base(dir);
        if (!base.exists())
            return;
        QDirIterator it(dir, {QStringLiteral("*.md")}, QDir::Files, QDirIterator::Subdirectories);
        QStringList paths;
        while (it.hasNext() && paths.size() < kCommandsMax)
            paths << it.next();
        paths.sort();
        for (const QString &path : std::as_const(paths)) {
            QString name = base.relativeFilePath(path);
            name.chop(3);
            add(prefix + name.replace(QLatin1Char('/'), QLatin1Char(':')), commandHead(path), from);
        }
    }
    // The skills in `dir`, each a folder with its SKILL.md, named by its
    // "name", else the folder's, after `prefix`; not one the person may not
    // give (user-invocable: false).
    void addSkills(const QString &dir, const QString &prefix, const QString &from)
    {
        const QStringList folders = QDir(dir).entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
        for (const QString &folder : folders) {
            const QString path = dir + QLatin1Char('/') + folder + QStringLiteral("/SKILL.md");
            if (!QFileInfo(path).isFile())
                continue;
            const QHash<QString, QString> head = commandHead(path);
            if (head.value(QStringLiteral("user-invocable")).toLower() == QLatin1String("false"))
                continue;
            const QString name = head.value(QStringLiteral("name"));
            add(prefix + (name.isEmpty() ? folder : name), head, from);
        }
    }
};

QJsonObject jsonFile(const QString &path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// How many tokens have Claude Code compact a conversation by itself, with the
// window its settings give; 0 with none there, its own being each model's.
// It keeps 33,000 of the window free, as measured with 2.1.358: with one of
// 300,000 it compacted at 267,089 to 268,926.
qint64 claudeCompactAt()
{
    constexpr qint64 kKeptFree = 33000;
    const qint64 window = number(jsonFile(QDir::homePath() + QStringLiteral("/.claude/settings.json")), "autoCompactWindow");
    return window > kKeptFree ? window - kKeptFree : 0;
}

// What is used of Claude Code's plan, as its status line last told the
// `crtplus statusline` that Settings > AI puts there; none until it has.
QVariantList claudeLimits()
{
    QVariantList list;
    const QJsonArray limits = jsonFile(QDir::homePath() + QStringLiteral("/Library/Application Support/CRT Plus/claude-usage.json"))
                                  .value(QStringLiteral("limits")).toArray();
    for (const QJsonValue &value : limits) {
        const QJsonObject limit = value.toObject();
        list.append(limitOf(limit.value(QStringLiteral("minutes")).toDouble(), limit.value(QStringLiteral("used")).toDouble(),
                            limit.value(QStringLiteral("resetsAt")).toDouble()));
    }
    return list;
}

// What is used of Codex's plan, as the one of `sessions` that last went on and
// has it in the end of its file says.
QVariantList codexLimitsOf(const QStringList &sessions)
{
    constexpr qint64 kEnd = 1024 * 1024;
    constexpr char kLimits[] = "\"rate_limits\":{";
    QList<QFileInfo> files;
    for (const QString &id : sessions) {
        const QFileInfo file(turnFileOf(QStringLiteral("codex"), id));
        if (file.isFile())
            files << file;
    }
    std::sort(files.begin(), files.end(), [](const QFileInfo &a, const QFileInfo &b) { return a.lastModified() > b.lastModified(); });
    for (const QFileInfo &info : std::as_const(files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly) || !file.seek(qMax<qint64>(0, file.size() - kEnd)))
            continue;
        const QByteArray data = file.read(kEnd);
        for (qsizetype at = data.lastIndexOf(kLimits); at >= 0; at = at > 0 ? data.lastIndexOf(kLimits, at - 1) : -1) {
            const qsizetype start = data.lastIndexOf('\n', at) + 1, end = data.indexOf('\n', at);
            const QJsonObject record = QJsonDocument::fromJson(data.mid(start, end < 0 ? -1 : end - start)).object();
            const QVariantList limits = codexLimits(record.value(QStringLiteral("payload")).toObject()
                                                        .value(QStringLiteral("rate_limits")).toObject());
            if (!limits.isEmpty())
                return limits;
        }
    }
    return {};
}

// Claude Code's: the project's first, as it takes them over the person's of
// the same name; then its plugins' that are turned on, each named after its
// plugin ("/codex:rescue").
QVariantList claudeCommands(const QString &folder)
{
    const QString home = QDir::homePath();
    CommandList commands;
    if (!folder.isEmpty() && QDir(folder) != QDir(home)) {
        commands.addCommandFiles(folder + QStringLiteral("/.claude/commands"), QString(), QStringLiteral("project"));
        commands.addSkills(folder + QStringLiteral("/.claude/skills"), QString(), QStringLiteral("project"));
    }
    commands.addCommandFiles(home + QStringLiteral("/.claude/commands"), QString(), QStringLiteral("personal"));
    commands.addSkills(home + QStringLiteral("/.claude/skills"), QString(), QStringLiteral("personal"));
    const QJsonObject enabled = jsonFile(home + QStringLiteral("/.claude/settings.json"))
                                    .value(QStringLiteral("enabledPlugins")).toObject();
    const QJsonObject installed = jsonFile(home + QStringLiteral("/.claude/plugins/installed_plugins.json"))
                                      .value(QStringLiteral("plugins")).toObject();
    for (auto it = installed.begin(); it != installed.end(); ++it) {
        if (!enabled.value(it.key()).toBool())
            continue;
        const QJsonArray installs = it.value().toArray();
        if (installs.isEmpty())
            continue;
        const QString path = installs.last().toObject().value(QStringLiteral("installPath")).toString();
        if (path.isEmpty())
            continue;
        QString plugin = jsonFile(path + QStringLiteral("/.claude-plugin/plugin.json")).value(QStringLiteral("name")).toString();
        if (plugin.isEmpty())
            plugin = it.key().section(QLatin1Char('@'), 0, 0);
        commands.addCommandFiles(path + QStringLiteral("/commands"), plugin + QLatin1Char(':'), plugin);
        commands.addSkills(path + QStringLiteral("/skills"), plugin + QLatin1Char(':'), plugin);
    }
    return commands.list;
}

// Codex's: its saved prompts, given as /prompts:<name>.
QVariantList codexCommands()
{
    CommandList commands;
    commands.addCommandFiles(QDir::homePath() + QStringLiteral("/.codex/prompts"), QStringLiteral("prompts:"),
                             QStringLiteral("personal"));
    return commands.list;
}

} // namespace

AiSessionLookup::AiSessionLookup(QObject *parent)
    : QObject(parent)
{
    m_turnReader.setMaxThreadCount(1);
}

AiSessionLookup::~AiSessionLookup()
{
    m_turnReader.clear();
    m_turnReader.waitForDone();
}

void AiSessionLookup::readTurn(int requestId, const QString &program, const QString &sessionId,
                               const QString &folder)
{
    startTurnRead(requestId, QString(), program, sessionId, folder, -1);
}

void AiSessionLookup::readTurns(int requestId, const QString &reader, const QString &program,
                                const QString &sessionId, const QString &folder, int earlier)
{
    startTurnRead(requestId, reader, program, sessionId, folder, qBound(0, earlier, int(kTurnsEarlierMax)));
}

qint64 AiSessionLookup::claudeStartedMs(const QString &sessionId)
{
    double startedMs = 0;
    const QDir dir(QDir::homePath() + QStringLiteral("/.claude/sessions"));
    for (const QFileInfo &file : dir.entryInfoList({QStringLiteral("*.json")}, QDir::Files)) {
        const QJsonObject session = jsonFile(file.filePath());
        if (session.value(QStringLiteral("sessionId")).toString() == sessionId)
            startedMs = qMax(startedMs, session.value(QStringLiteral("startedAt")).toDouble());
    }
    return qint64(startedMs);
}

QString AiSessionLookup::transcriptOf(const QString &program, const QString &sessionId)
{
    return turnFileOf(program, sessionId);
}

void AiSessionLookup::takeBackPrompt(const QString &program, const QString &sessionId, double at)
{
    if (program != QLatin1String("claude") || sessionId.isEmpty() || !(at >= 0))
        return;
    QMutexLocker lock(&m_takenBackLock);
    QList<qint64> &taken = m_takenBack[sessionId];
    if (!taken.contains(qint64(at)))
        taken.append(qint64(at));
    if (taken.size() > kTurnsEarlierMax)
        taken.removeFirst();
}

void AiSessionLookup::listCommands(int requestId, const QString &program, const QString &folder)
{
    m_turnReader.start([this, requestId, program, folder] {
        const QVariantList commands = program == QLatin1String("claude") ? claudeCommands(folder)
                                      : program == QLatin1String("codex") ? codexCommands()
                                                                           : QVariantList();
        QMetaObject::invokeMethod(this, [this, requestId, commands] {
            emit commandsListed(requestId, commands);
        }, Qt::QueuedConnection);
    });
}

void AiSessionLookup::readUsage(int requestId, const QStringList &codexSessions)
{
    m_turnReader.start([this, requestId, codexSessions] {
        const QVariantMap usage{{QStringLiteral("claude"), claudeLimits()}, {QStringLiteral("codex"), codexLimitsOf(codexSessions)}};
        QMetaObject::invokeMethod(this, [this, requestId, usage] {
            emit usageRead(requestId, usage);
        }, Qt::QueuedConnection);
    });
}

bool AiSessionLookup::turnWanted(const QString &reader, int requestId)
{
    QMutexLocker lock(&m_turnWantedLock);
    return m_turnWanted.value(reader) == requestId;
}

void AiSessionLookup::startTurnRead(int requestId, const QString &reader, const QString &program,
                                    const QString &sessionId, const QString &folder, int earlier)
{
    {
        QMutexLocker lock(&m_turnWantedLock);
        m_turnWanted.insert(reader, requestId);
    }
    m_turnReader.start([this, requestId, reader, program, sessionId, folder, earlier] {
        if (!turnWanted(reader, requestId))
            return;
        QVariantMap turn;
        QFile file(turnFileOf(program, sessionId));
        if (!file.fileName().isEmpty() && file.open(QIODevice::ReadOnly)) {
            QList<qint64> takenBack;
            if (program == QLatin1String("claude")) {
                QMutexLocker lock(&m_takenBackLock);
                takenBack = m_takenBack.value(sessionId);
            }
            Turn read;
            bool fromStart = false;
            // Back far enough for the last prompt, and for the `earlier`
            // ones before it.
            for (qint64 bytes = kTurnFirstBytes; ; bytes = qMin(bytes * 4, kTurnMaxBytes)) {
                read = readTurnFrom(file, program, bytes, &fromStart, takenBack);
                if ((read.hasPrompt && read.earlier.size() >= earlier) || fromStart || bytes >= kTurnMaxBytes
                        || !turnWanted(reader, requestId))
                    break;
            }
            turn = turnMap(read, folder);
            if (const qint64 at = program == QLatin1String("claude") ? claudeCompactAt() : 0; at > 0)
                turn.insert(QStringLiteral("compactAt"), double(at));
            if (const QVariantList limits = program == QLatin1String("claude") ? claudeLimits() : QVariantList(); !limits.isEmpty())
                turn.insert(QStringLiteral("limits"), limits);
            if (program == QLatin1String("claude") && read.hasPrompt) {
                turn.insert(QStringLiteral("promptAt"), double(read.at));
                turn.insert(QStringLiteral("untouched"), !read.ended && !read.begun && !read.awaitsAnswer);
            }
            if (earlier >= 0) {
                turn.insert(QStringLiteral("turns"), turnsList(read, earlier));
                turn.insert(QStringLiteral("commands"), commandsList(read, earlier));
                turn.insert(QStringLiteral("withdrawn"), withdrawnList(read));
            }
        }
        {
            QMutexLocker lock(&m_turnWantedLock);
            if (m_turnWanted.value(reader) == requestId)
                m_turnWanted.remove(reader);
        }
        QMetaObject::invokeMethod(this, [this, requestId, turn] {
            emit turnRead(requestId, turn);
        }, Qt::QueuedConnection);
    });
}
