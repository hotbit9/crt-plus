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
#include <QList>
#include <QString>

/// The git branch a folder is on, read from its repository's HEAD file. No
/// git process is started: the sidebar asks for every pane every two seconds.
namespace GitBranch {

/// The repository a folder is in: its work tree, the folder that holds
/// `.git`, and the folder git keeps HEAD and the index in, that `.git` folder
/// or the one a `.git` file points to. Both empty when there is none.
struct Repo {
    QString workTree;
    QString gitDir;
};

/// The repository `folder` (an absolute path) is in, found as git finds it,
/// from the folder upwards. A `.git` folder holds HEAD; one without it is
/// passed over. A `.git` file (a worktree's, a submodule's) says
/// "gitdir: <path>", relative to the folder it is in or absolute, and HEAD is
/// in that path; one that leads to none ends the search, as it stops git.
Repo repoOf(const QString &folder);

/// The HEAD file of the repository `folder` is in (repoOf). Empty when there
/// is none up to the root.
QString headFileOf(const QString &folder);

/// What tells a file was replaced or changed: its modification time, inode
/// and size (git writes HEAD and the index anew and renames them into place).
struct Stamp {
    qint64 seconds = 0;
    qint64 nanoseconds = 0;
    quint64 inode = 0;
    qint64 size = 0;
    bool operator==(const Stamp &o) const {
        return seconds == o.seconds && nanoseconds == o.nanoseconds
            && inode == o.inode && size == o.size;
    }
    bool operator!=(const Stamp &o) const { return !(*this == o); }
};

/// The stamp of the regular file at `path`; false, `out` untouched, when
/// there is none.
bool stampOf(const QString &path, Stamp &out);

/// What a HEAD file's `contents` name: the branch, as "ref: refs/heads/<name>"
/// has it ("feature/x" keeps its slash), or another ref HEAD points to, as
/// written there; for a detached HEAD, which holds an object id, its first 7
/// hex digits. Empty for anything else, for the placeholder a reftable
/// repository keeps there (its HEAD is elsewhere, and only git reads it) and
/// for a name with a control character, which git refuses in a ref.
QString fromHead(const QByteArray &contents);

/// Where a remote's `url` is hosted: "github" for a host with "github" in its
/// name (github.com, GitHub Enterprise, an ssh alias such as github-work),
/// "bitbucket" likewise, and "git" for any other host, a local path or none.
QString hostOfUrl(const QString &url);

/// The url of the remote a repository whose `config` file holds `config`
/// fetches from while on `branch`: the branch's remote
/// (branch.<name>.remote), else "origin", else the first remote with a url.
/// Rewritten as git rewrites it, by the longest url.<base>.insteadOf prefix
/// it starts with, in `config` or in `userConfig` (the person's own git
/// config files, which usually hold those). Empty when it has no remote. With
/// `remote`, that one's, empty when it has none of that name.
QString remoteUrlFromConfig(const QByteArray &config, const QString &branch,
                            const QByteArray &userConfig = {}, const QString &remote = {});

/// Where a repository whose `config` file holds `config` is hosted, while on
/// `branch`: hostOfUrl of remoteUrlFromConfig, "git" when it has no remote.
QString hostFromConfig(const QByteArray &config, const QString &branch,
                       const QByteArray &userConfig = {});

/// `url` as it may be shown: the user name and password, or a token, that a
/// web url can carry before its host left out ("https://tok@github.com/a/b"
/// shows "https://github.com/a/b"). An ssh url's user name is kept.
QString shownUrl(const QString &url);

/// The config file of the repository whose git folder is `gitDir`: in the
/// folder its `commondir` file names (a worktree's), else in `gitDir`.
QString configFileOf(const QString &gitDir);

}

/// The branch of each folder asked for, and where its repository is hosted,
/// kept until its HEAD file or its config file changes
/// (its modification time, size or inode: git writes a new HEAD and renames
/// it over the old one), so a folder asked for again costs two stat(), and
/// one for each of the person's git config files. A
/// folder in no repository is looked up again only once it has a `.git` of
/// its own (`git init` there). Single-threaded: the GUI thread's.
class GitBranchCache {
public:
    QString branchOf(const QString &folder);
    /// The repository of `folder`, kept with its branch and looked up again
    /// when branchOf() would look the branch up again.
    GitBranch::Repo repoOf(const QString &folder);
    /// Where the repository of `folder` is hosted (GitBranch::hostFromConfig),
    /// kept until its HEAD or its config file changes; empty in no
    /// repository.
    QString hostOf(const QString &folder);
    /// The url of the remote that repository fetches from, as it may be
    /// shown (GitBranch::remoteUrlFromConfig, GitBranch::shownUrl), kept as
    /// hostOf() is; empty in no repository or with no remote.
    QString urlOf(const QString &folder);
    /// The same of its remote named `remote`, read each time; empty when it
    /// has none of that name.
    QString urlOf(const QString &folder, const QString &remote);

private:
    struct Entry {
        QString head;   // empty: in no repository
        GitBranch::Stamp stamp;
        QString branch;
        GitBranch::Repo repo;
        QString config;
        bool hasConfig = false;
        GitBranch::Stamp configStamp;
        QString host;
        QString url;
    };
    Entry entryOf(const QString &folder);
    /// The person's git config files, read again, and every folder looked
    /// up again, when one of them changes (url.<base>.insteadOf).
    void checkUserConfig();
    QHash<QString, Entry> m_entries;
    QByteArray m_userConfig;
    QList<GitBranch::Stamp> m_userStamps;
    bool m_userConfigRead = false;
};

#endif // GITBRANCH_H
