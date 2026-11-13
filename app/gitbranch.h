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
#ifndef GITBRANCH_H
#define GITBRANCH_H

#include <QByteArray>
#include <QHash>
#include <QString>

/// The git branch a folder is on, read from its repository's HEAD file. No
/// git process is started: the sidebar asks for every pane every two seconds.
namespace GitBranch {

/// The HEAD file of the repository `folder` (an absolute path) is in, found
/// as git finds the repository, from the folder upwards. A `.git` folder
/// holds it; one without it is passed over. A `.git` file (a worktree's, a
/// submodule's) says "gitdir: <path>", relative to the folder it is in or
/// absolute, and the HEAD is in that path; one that leads to none ends the
/// search, as it stops git. Empty when there is none up to the root.
QString headFileOf(const QString &folder);

/// What a HEAD file's `contents` name: the branch, as "ref: refs/heads/<name>"
/// has it ("feature/x" keeps its slash), or another ref HEAD points to, as
/// written there; for a detached HEAD, which holds an object id, its first 7
/// hex digits. Empty for anything else, for the placeholder a reftable
/// repository keeps there (its HEAD is elsewhere, and only git reads it) and
/// for a name with a control character, which git refuses in a ref.
QString fromHead(const QByteArray &contents);

}

/// The branch of each folder asked for, kept until its HEAD file changes
/// (its modification time, size or inode: git writes a new HEAD and renames
/// it over the old one), so a folder asked for again costs one stat(). A
/// folder in no repository is looked up again only once it has a `.git` of
/// its own (`git init` there). Single-threaded: the GUI thread's.
class GitBranchCache {
public:
    QString branchOf(const QString &folder);

    struct Stamp {
        qint64 seconds = 0;
        qint64 nanoseconds = 0;
        quint64 inode = 0;
        qint64 size = 0;
        bool operator==(const Stamp &o) const {
            return seconds == o.seconds && nanoseconds == o.nanoseconds
                && inode == o.inode && size == o.size;
        }
    };

private:
    struct Entry {
        QString head;   // empty: in no repository
        Stamp stamp;
        QString branch;
    };
    QHash<QString, Entry> m_entries;
};

#endif // GITBRANCH_H
