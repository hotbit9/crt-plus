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
#include "gitbranch.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>

#include <sys/stat.h>

namespace {

// A HEAD file, or a `.git` file, is one short line; nothing longer is read.
constexpr qint64 kMaxRead = 4096;
// A repository's config file: what is past this is not read.
constexpr qint64 kMaxConfigRead = 256 * 1024;
// Folders kept. Past that, all are forgotten and looked up again.
constexpr int kMaxEntries = 256;

QByteArray readSmall(const QString &path)
{
    // Opening a pipe would wait for a writer, and this is the GUI thread.
    if (!QFileInfo(path).isFile())
        return {};
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return f.read(kMaxRead);
}

QByteArray readConfig(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? f.read(kMaxConfigRead) : QByteArray();
}

// The folder a `.git` file in `dir` points to, as git reads it: its one line
// is "gitdir: <path>" with the line break dropped, the path relative to `dir`
// or absolute. Empty when it says anything else.
QString gitDirOf(const QString &dotGitFile, const QString &dir)
{
    QByteArray line = readSmall(dotGitFile);
    while (line.endsWith('\n') || line.endsWith('\r'))
        line.chop(1);
    const QByteArray prefix("gitdir: ");
    if (!line.startsWith(prefix) || line.size() == prefix.size())
        return {};
    const QString path = QFile::decodeName(line.mid(prefix.size()));
    return QDir::cleanPath(QDir(dir).absoluteFilePath(path));
}

// A value as git writes it: surrounding double quotes dropped, and the
// backslash before a quote or a backslash.
QString configValue(QByteArray v)
{
    v = v.trimmed();
    QByteArray out;
    bool quoted = false;
    for (int i = 0; i < v.size(); ++i) {
        const char c = v.at(i);
        if (c == '"') { quoted = !quoted; continue; }
        if (c == '\\' && i + 1 < v.size()) { out += v.at(++i); continue; }
        if (!quoted && (c == '#' || c == ';')) break;
        out += c;
    }
    return QString::fromUtf8(out.trimmed());
}

} // namespace

QString GitBranch::hostOfUrl(const QString &url)
{
    const QString u = url.trimmed();
    QString host;
    const int scheme = u.indexOf(QStringLiteral("://"));
    if (scheme > 0) {
        if (u.left(scheme).compare(QStringLiteral("file"), Qt::CaseInsensitive) != 0) {
            host = u.mid(scheme + 3);
            host = host.left(host.indexOf(QLatin1Char('/')));
        }
    } else {
        // scp-like: [user@]host:path, a colon before any slash.
        const int colon = u.indexOf(QLatin1Char(':'));
        const int slash = u.indexOf(QLatin1Char('/'));
        if (colon > 0 && (slash < 0 || colon < slash))
            host = u.left(colon);
    }
    host = host.mid(host.lastIndexOf(QLatin1Char('@')) + 1).toLower();
    if (host.contains(QStringLiteral("github")))
        return QStringLiteral("github");
    if (host.contains(QStringLiteral("bitbucket")))
        return QStringLiteral("bitbucket");
    return QStringLiteral("git");
}

QString GitBranch::remoteUrlFromConfig(const QByteArray &config, const QString &branch,
                                      const QByteArray &userConfig, const QString &remote)
{
    QString section, sub, branchRemote;
    QStringList names, urls;          // each remote's first url, in order
    QStringList prefixes, bases;      // url.<base>.insteadOf = <prefix>
    // The person's files first, as git reads them; the "[]" between them
    // ends the last section of the first, so its keys never run on.
    const QByteArray all = userConfig + "\n[]\n" + config;
    for (const QByteArray &raw : all.split('\n')) {
        const QByteArray line = raw.trimmed();
        if (line.isEmpty() || line.startsWith('#') || line.startsWith(';'))
            continue;
        if (line.startsWith('[')) {
            const int end = line.lastIndexOf(']');
            const QByteArray head = end > 0 ? line.mid(1, end - 1).trimmed() : QByteArray();
            const int quote = head.indexOf('"');
            if (quote >= 0) {
                // [remote "origin"]: the name as written.
                section = QString::fromUtf8(head.left(quote).trimmed()).toLower();
                sub = configValue(head.mid(quote));
            } else {
                // [remote.origin], the old way: the name in lower case.
                const int dot = head.indexOf('.');
                section = QString::fromUtf8(dot < 0 ? head : head.left(dot)).toLower();
                sub = dot < 0 ? QString() : QString::fromUtf8(head.mid(dot + 1)).toLower();
            }
            continue;
        }
        const int eq = line.indexOf('=');
        const QString key = QString::fromUtf8((eq < 0 ? line : line.left(eq)).trimmed()).toLower();
        const QString value = eq < 0 ? QString() : configValue(line.mid(eq + 1));
        if (section == QLatin1String("remote") && key == QLatin1String("url")
                && !value.isEmpty() && !names.contains(sub)) {
            names << sub;
            urls << value;
        } else if (section == QLatin1String("branch") && sub == branch
                   && key == QLatin1String("remote")) {
            branchRemote = value;
        } else if (section == QLatin1String("url") && key == QLatin1String("insteadof")
                   && !value.isEmpty()) {
            prefixes << value;
            bases << sub;
        }
    }
    int at = names.indexOf(remote.isEmpty() ? branchRemote : remote);
    if (at < 0 && remote.isEmpty()) {
        at = names.indexOf(QStringLiteral("origin"));
        if (at < 0 && !urls.isEmpty()) at = 0;
    }
    if (at < 0)
        return {};
    QString url = urls.at(at);
    // The longest prefix the url starts with wins; of two as long, the last.
    int best = -1;
    for (int i = 0; i < prefixes.size(); ++i) {
        if (url.startsWith(prefixes.at(i))
                && (best < 0 || prefixes.at(i).size() >= prefixes.at(best).size()))
            best = i;
    }
    if (best >= 0)
        url = bases.at(best) + url.mid(prefixes.at(best).size());
    return url;
}

QString GitBranch::hostFromConfig(const QByteArray &config, const QString &branch,
                                  const QByteArray &userConfig)
{
    const QString url = remoteUrlFromConfig(config, branch, userConfig);
    return url.isEmpty() ? QStringLiteral("git") : hostOfUrl(url);
}

QString GitBranch::shownUrl(const QString &url)
{
    const QString u = url.trimmed();
    const int scheme = u.indexOf(QStringLiteral("://"));
    if (scheme <= 0)
        return u;   // scp-like ("git@host:path") or a path: no password
    const QString name = u.left(scheme).toLower();
    if (name == QLatin1String("ssh") || name == QLatin1String("git+ssh")
            || name == QLatin1String("ssh+git"))
        return u;
    // The authority ends at the first '/', '?' or '#'; its user part at the
    // last '@' in it.
    const int start = scheme + 3;
    int end = u.size();
    for (const QChar c : {QLatin1Char('/'), QLatin1Char('?'), QLatin1Char('#')}) {
        const int i = u.indexOf(c, start);
        if (i >= 0 && i < end) end = i;
    }
    const int at = u.lastIndexOf(QLatin1Char('@'), end - 1);
    if (at < start)
        return u;
    return u.left(start) + u.mid(at + 1);
}

QString GitBranch::configFileOf(const QString &gitDir)
{
    const QByteArray common = readSmall(gitDir + QStringLiteral("/commondir")).trimmed();
    const QString dir = common.isEmpty() ? gitDir
        : QDir::cleanPath(QDir(gitDir).absoluteFilePath(QFile::decodeName(common)));
    return dir + QStringLiteral("/config");
}

bool GitBranch::stampOf(const QString &path, Stamp &out)
{
    struct stat st;
    if (::stat(QFile::encodeName(path).constData(), &st) != 0 || !S_ISREG(st.st_mode))
        return false;
    out.seconds = st.st_mtimespec.tv_sec;
    out.nanoseconds = st.st_mtimespec.tv_nsec;
    out.inode = st.st_ino;
    out.size = st.st_size;
    return true;
}

GitBranch::Repo GitBranch::repoOf(const QString &folder)
{
    if (!QDir::isAbsolutePath(folder))
        return {};
    QString dir = QDir::cleanPath(folder);
    for (;;) {
        const QString dotGit = QDir(dir).filePath(QStringLiteral(".git"));
        const QFileInfo info(dotGit);
        if (info.isDir()) {
            if (QFileInfo(dotGit + QStringLiteral("/HEAD")).isFile())
                return {dir, dotGit};
        } else if (info.isFile()) {
            const QString gitDir = gitDirOf(dotGit, dir);
            if (!gitDir.isEmpty() && QFileInfo(gitDir + QStringLiteral("/HEAD")).isFile())
                return {dir, gitDir};
            return {};
        }
        const QString up = QFileInfo(dir).path();
        if (up == dir)
            return {};
        dir = up;
    }
}

QString GitBranch::headFileOf(const QString &folder)
{
    const Repo repo = repoOf(folder);
    return repo.gitDir.isEmpty() ? QString() : repo.gitDir + QStringLiteral("/HEAD");
}

QString GitBranch::fromHead(const QByteArray &contents)
{
    const QByteArray s = contents.trimmed();
    if (s.startsWith("ref:")) {
        QByteArray ref = s.mid(4).trimmed();
        const QByteArray heads("refs/heads/");
        if (ref.startsWith(heads))
            ref = ref.mid(heads.size());
        if (ref.isEmpty() || ref == ".invalid")
            return {};
        for (const char c : ref) {
            if (uchar(c) < 0x20 || uchar(c) == 0x7f)
                return {};
        }
        return QString::fromUtf8(ref);
    }
    // An object id: SHA-1 (40 hex digits) or SHA-256 (64).
    if (s.size() != 40 && s.size() != 64)
        return {};
    for (const char c : s) {
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')))
            return {};
    }
    return QString::fromLatin1(s.left(7));
}

QString GitBranchCache::branchOf(const QString &folder)
{
    return entryOf(folder).branch;
}

GitBranch::Repo GitBranchCache::repoOf(const QString &folder)
{
    return entryOf(folder).repo;
}

QString GitBranchCache::hostOf(const QString &folder)
{
    return entryOf(folder).host;
}

QString GitBranchCache::urlOf(const QString &folder)
{
    return entryOf(folder).url;
}

QString GitBranchCache::urlOf(const QString &folder, const QString &remote)
{
    const Entry e = entryOf(folder);
    if (!e.hasConfig)
        return {};
    return GitBranch::shownUrl(GitBranch::remoteUrlFromConfig(readConfig(e.config), e.branch, m_userConfig, remote));
}

void GitBranchCache::checkUserConfig()
{
    // Where git looks for them: the XDG one, then ~/.gitconfig, which wins.
    const QString home = QDir::homePath();
    QString xdg = qEnvironmentVariable("XDG_CONFIG_HOME");
    if (xdg.isEmpty())
        xdg = home + QStringLiteral("/.config");
    const QStringList files = { xdg + QStringLiteral("/git/config"),
                                home + QStringLiteral("/.gitconfig") };
    QList<GitBranch::Stamp> stamps;
    for (const QString &f : files) {
        GitBranch::Stamp st;   // a file there is not keeps the empty stamp
        GitBranch::stampOf(f, st);
        stamps << st;
    }
    if (m_userConfigRead && stamps == m_userStamps)
        return;
    m_userConfig.clear();
    for (const QString &f : files) {
        QFile file(f);
        if (file.open(QIODevice::ReadOnly))
            m_userConfig += file.read(kMaxConfigRead) + "\n[]\n";
    }
    m_userStamps = stamps;
    m_userConfigRead = true;
    m_entries.clear();
}

GitBranchCache::Entry GitBranchCache::entryOf(const QString &folder)
{
    if (folder.isEmpty())
        return {};
    checkUserConfig();
    const auto it = m_entries.constFind(folder);
    if (it != m_entries.constEnd()) {
        if (it->head.isEmpty()) {
            if (!QFileInfo::exists(QDir(folder).filePath(QStringLiteral(".git"))))
                return *it;
        } else {
            GitBranch::Stamp now, configNow;
            const bool hasConfig = GitBranch::stampOf(it->config, configNow);
            if (GitBranch::stampOf(it->head, now) && now == it->stamp
                    && hasConfig == it->hasConfig && (!hasConfig || configNow == it->configStamp))
                return *it;
        }
    }
    // The stamp is taken before the file is read: a HEAD rewritten between
    // the two is read again next time.
    Entry e;
    e.repo = GitBranch::repoOf(folder);
    if (!e.repo.gitDir.isEmpty())
        e.head = e.repo.gitDir + QStringLiteral("/HEAD");
    if (!e.head.isEmpty() && GitBranch::stampOf(e.head, e.stamp)) {
        e.branch = GitBranch::fromHead(readSmall(e.head));
        e.config = GitBranch::configFileOf(e.repo.gitDir);
        e.hasConfig = GitBranch::stampOf(e.config, e.configStamp);
        const QByteArray config = e.hasConfig ? readConfig(e.config) : QByteArray();
        const QString url = GitBranch::remoteUrlFromConfig(config, e.branch, m_userConfig);
        e.host = url.isEmpty() ? QStringLiteral("git") : GitBranch::hostOfUrl(url);
        e.url = GitBranch::shownUrl(url);
    } else {
        e.head.clear();
        e.repo = {};
    }
    if (m_entries.size() >= kMaxEntries && !m_entries.contains(folder))
        m_entries.clear();
    m_entries.insert(folder, e);
    return e;
}
