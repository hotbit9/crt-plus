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
// Folders kept. Past that, all are forgotten and looked up again.
constexpr int kMaxEntries = 256;

QByteArray readSmall(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return f.read(kMaxRead);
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

bool stampOf(const QString &path, GitBranchCache::Stamp &out)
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

} // namespace

QString GitBranch::headFileOf(const QString &folder)
{
    if (!QDir::isAbsolutePath(folder))
        return {};
    QString dir = QDir::cleanPath(folder);
    for (;;) {
        const QString dotGit = QDir(dir).filePath(QStringLiteral(".git"));
        const QFileInfo info(dotGit);
        if (info.isDir()) {
            const QString head = dotGit + QStringLiteral("/HEAD");
            if (QFileInfo(head).isFile())
                return head;
        } else if (info.isFile()) {
            const QString gitDir = gitDirOf(dotGit, dir);
            const QString head = gitDir + QStringLiteral("/HEAD");
            return !gitDir.isEmpty() && QFileInfo(head).isFile() ? head : QString();
        }
        const QString up = QFileInfo(dir).path();
        if (up == dir)
            return {};
        dir = up;
    }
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
    if (folder.isEmpty())
        return {};
    const auto it = m_entries.constFind(folder);
    if (it != m_entries.constEnd()) {
        if (it->head.isEmpty()) {
            if (!QFileInfo::exists(QDir(folder).filePath(QStringLiteral(".git"))))
                return {};
        } else {
            Stamp now;
            if (stampOf(it->head, now) && now == it->stamp)
                return it->branch;
        }
    }
    // The stamp is taken before the file is read: a HEAD rewritten between
    // the two is read again next time.
    Entry e;
    e.head = GitBranch::headFileOf(folder);
    if (!e.head.isEmpty() && stampOf(e.head, e.stamp))
        e.branch = GitBranch::fromHead(readSmall(e.head));
    else
        e.head.clear();
    if (m_entries.size() >= kMaxEntries && !m_entries.contains(folder))
        m_entries.clear();
    m_entries.insert(folder, e);
    return e.branch;
}
