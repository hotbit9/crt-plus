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

#include <QDate>
#include <QDateTime>
#include <QDir>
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
// A Codex session the CLI runs in its shared background server
// (codex app-server) belongs to that server's process, not to the terminal's,
// and is not found.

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

// The folder the Codex session file `path` of session `id` records, from its
// first line: {"type":"session_meta","payload":{"id":..., "cwd":...}}.
QString codexRolloutFolder(const QString &path, const QString &id)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return QString();
    const QJsonObject record = QJsonDocument::fromJson(file.readLine(kMaxRolloutHeaderBytes)).object();
    if (record.value(QStringLiteral("type")).toString() != QLatin1String("session_meta"))
        return QString();
    const QJsonObject payload = record.value(QStringLiteral("payload")).toObject();
    if (payload.value(QStringLiteral("id")).toString() != id)
        return QString();
    return payload.value(QStringLiteral("cwd")).toString();
}

QVariantMap codexSession(const std::vector<GroupProcess> &group)
{
    const HeldSession held = heldSession(group, QStringLiteral(".codex/thread-writer-locks"),
                                         [](const QString &file, pid_t) { return idOfLockFile(file); });
    if (held.id.isEmpty())
        return {};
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
//                agents of its own are isSidechain.
//   Codex        its rollout file (codexRolloutFile). The prompt is the
//                "user" message whose content_item_metadata gives it the
//                provenance "user" (AGENTS.md comes as a user message too);
//                the answer is task_complete's last_agent_message, or a
//                message in the phase "final_answer", what it says on the way
//                a message in the phase "commentary"; turn_aborted ends a
//                turn stopped. token_count events carry the session's running
//                totals and its context window. Edits are patches inside the
//                input of its tool calls.
//   Copilot CLI  ~/.copilot/session-state/<id>/events.jsonl: user.message,
//                assistant.message, its answer in the phase "final_answer",
//                one that calls tools with toolRequests (assistant.turn_end
//                follows each, not only the last); abort, the person stopped
//                the turn; and session.usage_record for each call of its
//                model, with the most its prompt may hold.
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

struct Turn {
    bool hasPrompt = false;
    QString prompt;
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
    // The files, the last touched last: path, edited.
    QList<QPair<QString, bool>> files;

    void begin(const QString &text)
    {
        hasPrompt = true;
        prompt = text.trimmed();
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
            note.clear();
        } else {
            note = text;
        }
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

void claudeRecord(const QJsonObject &r, Turn &turn)
{
    if (r.value(QStringLiteral("isSidechain")).toBool())
        return;
    const QString type = r.value(QStringLiteral("type")).toString();
    const QJsonObject message = r.value(QStringLiteral("message")).toObject();
    const QJsonValue content = message.value(QStringLiteral("content"));
    if (type == QLatin1String("user")) {
        if (r.value(QStringLiteral("isMeta")).toBool() || r.value(QStringLiteral("isCompactSummary")).toBool())
            return;
        const QJsonArray blocks = content.toArray();
        for (const QJsonValue &block : blocks)
            if (block.toObject().value(QStringLiteral("type")).toString() == QLatin1String("tool_result"))
                return;
        const QString origin = r.value(QStringLiteral("origin")).toObject().value(QStringLiteral("kind")).toString();
        const QString text = textOf(content);
        // The program's own note that the person stopped the turn.
        if (origin.isEmpty() && text.startsWith(QLatin1String("[Request interrupted"))) {
            turn.note.clear();
            return;
        }
        if (origin == QLatin1String("human")
                || (origin.isEmpty() && !text.trimmed().isEmpty() && !text.trimmed().startsWith(QLatin1Char('<'))))
            turn.begin(text);
        return;
    }
    if (type != QLatin1String("assistant"))
        return;
    const QJsonObject usage = message.value(QStringLiteral("usage")).toObject();
    if (!usage.isEmpty()) {
        const qint64 in = number(usage, "input_tokens") + number(usage, "cache_read_input_tokens")
                          + number(usage, "cache_creation_input_tokens");
        const qint64 out = number(usage, "output_tokens");
        turn.call(message.value(QStringLiteral("id")).toString(), in, out);
        turn.context = in + out;
    }
    // Words the model said before it called a tool (stop_reason "tool_use")
    // are on its way to its answer; any others are its answer, those of a
    // reply cut short too, which has no stop_reason. Done with no words of
    // its own, it has nothing on its way any more.
    const QString stop = message.value(QStringLiteral("stop_reason")).toString();
    const bool onItsWay = stop == QLatin1String("tool_use");
    if (!stop.isEmpty() && !onItsWay)
        turn.note.clear();
    const QJsonArray blocks = content.toArray();
    for (const QJsonValue &value : blocks) {
        const QJsonObject block = value.toObject();
        const QString kind = block.value(QStringLiteral("type")).toString();
        if (kind == QLatin1String("text")) {
            turn.say(block.value(QStringLiteral("text")).toString().trimmed(), !onItsWay);
        } else if (kind == QLatin1String("tool_use")) {
            const QString name = block.value(QStringLiteral("name")).toString();
            const QJsonObject input = block.value(QStringLiteral("input")).toObject();
            if (name == QLatin1String("Edit") || name == QLatin1String("Write") || name == QLatin1String("MultiEdit"))
                turn.touch(input.value(QStringLiteral("file_path")).toString(), true);
            else if (name == QLatin1String("NotebookEdit"))
                turn.touch(input.value(QStringLiteral("notebook_path")).toString(), true);
            else if (name == QLatin1String("Read"))
                turn.touch(input.value(QStringLiteral("file_path")).toString(), false);
        }
    }
}

// The running totals of a Codex session where its turn began: unknown (-1)
// until a token_count is read, or the file is read from its start.
struct CodexTotals {
    qint64 in = -1, out = -1;
};

void codexRecord(const QJsonObject &r, Turn &turn, CodexTotals &last, CodexTotals &atPrompt)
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
                turn.begin(parts.join(QLatin1Char('\n')));
                atPrompt = last;
                turn.counted = last.in >= 0;
            }
        } else if (role == QLatin1String("assistant")) {
            const QString phase = payload.value(QStringLiteral("phase")).toString();
            if (phase == QLatin1String("final_answer") || phase == QLatin1String("commentary"))
                turn.say(textOf(content).trimmed(), phase == QLatin1String("final_answer"));
        }
    } else if (type == QLatin1String("event_msg")
               && (kind == QLatin1String("task_complete") || kind == QLatin1String("turn_aborted"))) {
        // The turn has ended, done or stopped by the person.
        turn.say(payload.value(QStringLiteral("last_agent_message")).toString().trimmed(), true);
        turn.note.clear();
    } else if (type == QLatin1String("event_msg") && kind == QLatin1String("token_count")) {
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
        const bool calls = !data.value(QStringLiteral("toolRequests")).toArray().isEmpty();
        turn.say(data.value(QStringLiteral("content")).toString().trimmed(),
                 phase == QLatin1String("final_answer") || (phase.isEmpty() && !calls));
    } else if (type == QLatin1String("abort")) {
        turn.note.clear();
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
    if (type != QLatin1String("PLANNER_RESPONSE"))
        return;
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

// Read the turn from the last `bytes` of `file`: its whole lines.
Turn readTurnFrom(QFile &file, const QString &program, qint64 bytes, bool *fromStart)
{
    const qint64 size = file.size();
    const qint64 start = qMax<qint64>(0, size - bytes);
    *fromStart = start == 0;
    Turn turn;
    CodexTotals last, atPrompt;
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
        from = end + 1;
        if (r.isEmpty())
            continue;
        if (program == QLatin1String("claude"))
            claudeRecord(r, turn);
        else if (program == QLatin1String("codex"))
            codexRecord(r, turn, last, atPrompt);
        else if (program == QLatin1String("copilot"))
            copilotRecord(r, turn);
        else
            antigravityRecord(r, turn);
    }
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
    return out;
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
    m_turnWanted = requestId;
    m_turnReader.start([this, requestId, program, sessionId, folder] {
        if (m_turnWanted != requestId)
            return;
        QVariantMap turn;
        QFile file(turnFileOf(program, sessionId));
        if (!file.fileName().isEmpty() && file.open(QIODevice::ReadOnly)) {
            Turn read;
            bool fromStart = false;
            for (qint64 bytes = kTurnFirstBytes; ; bytes = qMin(bytes * 4, kTurnMaxBytes)) {
                read = readTurnFrom(file, program, bytes, &fromStart);
                if (read.hasPrompt || fromStart || bytes >= kTurnMaxBytes || m_turnWanted != requestId)
                    break;
            }
            turn = turnMap(read, folder);
        }
        QMetaObject::invokeMethod(this, [this, requestId, turn] {
            emit turnRead(requestId, turn);
        }, Qt::QueuedConnection);
    });
}
