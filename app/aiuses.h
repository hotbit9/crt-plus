// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What the AI tools at work are using outside their panes: the web, a git
// server, the files of this Mac they search, read or write, a device, for the
// Dashboard's cards of it; and what the shells they left running do, for Chat
// View.

#ifndef AIUSES_H
#define AIUSES_H

#include <QHash>
#include <QList>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QThreadPool>
#include <QVariantMap>

class AiUses : public QObject {
    Q_OBJECT
public:
    explicit AiUses(QObject *parent = nullptr);
    ~AiUses() override;

    /// Read what each of `sessions`, Claude Code's session ids, uses or used
    /// lately, given by usesRead() with `requestId`. Its transcript has each
    /// action as it starts and again as it ends; read on a thread of its own,
    /// from where the last read of it ended.
    Q_INVOKABLE void read(int requestId, const QStringList &sessions);

    /// What each shell that `session`, Claude Code's session id, left running
    /// in the background does, given by shellsRead() with `requestId`: read on
    /// the same thread, from its transcript, which has each as it starts and
    /// again as it ends or is stopped.
    Q_INVOKABLE void readShells(int requestId, const QString &session);

    /// The pull request `session`, Claude Code's session id, opened last,
    /// given by pullRequestRead() with `requestId`: read on the same thread,
    /// from where the last read of its transcript ended.
    Q_INVOKABLE void readPullRequest(int requestId, const QString &session);

signals:
    /// `url` its page, and `branch` the one it was opened from; both "" for none.
    void pullRequestRead(int requestId, const QString &url, const QString &branch);
    /// In the order they started, each the description the tool gave it, or
    /// the first line of its command that does something: not one that goes to
    /// a folder or sets variables.
    void shellsRead(int requestId, const QStringList &shells);
    /// By session id, [{ kind, name, act, detail, folder, path, endedAt }], in
    /// the order they started: `kind` "web", "git", "files" or "device", "" for
    /// an action that uses none of them; `name` a device's name, or a git
    /// server's ("GitHub", or its address), "" when the action does not tell
    /// which; `act` "read" or "write" for a file read or written, "" for
    /// anything else; `detail` that file's name, what is searched for or in,
    /// the site, or what is done at the git server and the repository; `folder`
    /// the path of the folder that file is in, "" for anything else; `path`
    /// that file's own, from the root, "" where that is not known; `endedAt` in
    /// ms, 0 while it goes on. Those that ended a minute ago or more are left
    /// out.
    void usesRead(int requestId, const QVariantMap &uses);

private:
    struct Use {
        QString call;    // the tool call's id
        QString kind;
        QString name;
        QString act;
        QString detail;
        QString folder;
        QString path;
        qint64 endedAt = 0;
    };
    struct Followed {
        QString path;
        qint64 at = -1;      // how far it is read, -1 for not yet
        qint64 readMs = 0;   // when it was last asked for
        QList<Use> uses;
    };

    // The pull request of the session last asked for.
    struct PullRequest {
        QString session;
        QString path;
        qint64 at = 0;
        QStringList calls;   // that open one, their results not read yet
        QString url;
        QString branch;
        QString lastBranch;  // the one the last line read that tells it is on
    };

    static void follow(Followed &followed);
    static void follow(PullRequest &pull);
    static QStringList shellsOf(const QString &session);
    static void record(const QByteArray &line, QList<Use> &uses);
    // `cwd`: the folder the tool is in.
    static void useOf(const QString &tool, const QVariantMap &input, const QString &cwd, Use &use);
    // The file at `path` is what `use` uses, by `name`.
    static void useFile(const QString &path, const QString &name, Use &use);
    static void useOfCommand(const QString &command, const QString &cwd, Use &use);
    // The git server at `url` is what `use` uses, for `action`; false for a
    // url on this Mac.
    static bool useGit(const QString &url, const QString &action, Use &use);
    static bool useOfGit(const QString &command, QString cwd, Use &use);
    static void useOfFiles(const QString &command, bool searches, QString cwd, Use &use);

    QThreadPool m_reader;
    QHash<QString, Followed> m_followed;  // m_reader's one thread only
    PullRequest m_pull;                   // so too
};

#endif // AIUSES_H
