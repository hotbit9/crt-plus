#ifndef FILEIO_H
#define FILEIO_H

#include <QObject>
#include <QFile>
#include <QTextStream>
#include <QUrl>
#include <QGuiApplication>
#include <QClipboard>
#include <QQuickItem>
#include <QDir>
#include <QFileInfo>
#include <QVariantMap>

#include <chrono>
#include <condition_variable>
#include <memory>
#include <mutex>
#include <system_error>
#include <thread>
#include <utility>
#include <vector>

#include "gitbranch.h"
#include "gitdirty.h"

class FileIO : public QObject
{
    Q_OBJECT

public:
    FileIO();

    /** Returns true if the Option/Alt key is currently held. Used by context
     *  menus to toggle "New Pane" vs "New Pane Right" while the menu is open. */
    Q_INVOKABLE bool isOptionPressed() {
        return QGuiApplication::queryKeyboardModifiers() & Qt::AltModifier;
    }

    /** Returns true if Option is held with no other modifier key: the pane's
     *  height drag (SplitPane heightGrip) is Option's alone, and Control+Option
     *  stays the terminal's column selection. */
    Q_INVOKABLE bool isOptionAlonePressed() {
        return (QGuiApplication::queryKeyboardModifiers()
                & (Qt::ShiftModifier | Qt::ControlModifier | Qt::AltModifier | Qt::MetaModifier))
               == Qt::AltModifier;
    }

    /** Returns true if Cmd is held (Meta: the app keeps Ctrl and Meta
     *  apart). A link clicked with it opens in the default browser. */
    Q_INVOKABLE bool isCommandPressed() {
        return QGuiApplication::queryKeyboardModifiers() & Qt::MetaModifier;
    }

    /** Opens the file or folder at `path` without running it, as a path in a
     *  terminal opens (FilePathFilter::openPath). */
    Q_INVOKABLE bool openPath(const QString &path);

    /** The longest start of `text`, a path beginning with / or ~/, that names
     *  a file or folder on disk: cut at the end of `text` or before a space,
     *  less a full stop, comma, colon, semicolon or closing bracket after it.
     *  { length, path (~ expanded), isDir }, or an empty map when none does.
     *  The disk is looked at on a thread of its own, waited for at most
     *  kPathLookupWaitMs: a path on a network volume or an automount that
     *  does not answer would hold the GUI thread as long as the volume
     *  does, and a symbolic link can lead there from anywhere. A look that
     *  takes longer finds no path, and until it ends no other path is
     *  looked up, so a volume that hangs holds one thread, not one per note. */
    Q_INVOKABLE QVariantMap existingPathAt(const QString &text) {
        QVariantMap found;
        if (!text.startsWith(QLatin1Char('/')) && !text.startsWith(QLatin1String("~/")))
            return found;
        if (m_pathLookup) {
            std::lock_guard<std::mutex> lock(m_pathLookup->mutex);
            if (!m_pathLookup->done) return found;
        }
        m_pathLookup.reset();
        // Every start of `text` that may be the path, longest first.
        const QString home = QDir::homePath();
        std::vector<std::pair<int, QString>> candidates;
        int end = text.size();
        while (end > 1) {
            int cut = end;
            while (cut > 1 && QStringLiteral(".,;:)]").contains(text.at(cut - 1)))
                --cut;
            if (cut > 1) {
                QString candidate = text.left(cut);
                if (candidate.startsWith(QLatin1Char('~')))
                    candidate = home + candidate.mid(1);
                candidates.emplace_back(cut, candidate);
            }
            end = text.lastIndexOf(QLatin1Char(' '), end - 1);
        }
        if (candidates.empty()) return found;
        const auto lookup = std::make_shared<PathLookup>();
        try {
            std::thread([lookup, candidates = std::move(candidates)] {
                int length = 0;
                QString path;
                bool isDir = false;
                for (const auto &candidate : candidates) {
                    const QFileInfo info(candidate.second);
                    if (info.exists()) {
                        length = candidate.first;
                        path = info.absoluteFilePath();
                        isDir = info.isDir();
                        break;
                    }
                }
                std::lock_guard<std::mutex> lock(lookup->mutex);
                lookup->length = length;
                lookup->path = path;
                lookup->isDir = isDir;
                lookup->done = true;
                lookup->finished.notify_all();
            }).detach();
        } catch (const std::system_error &) {
            // No thread to be had: no path, rather than a look on this thread.
            return found;
        }
        std::unique_lock<std::mutex> lock(lookup->mutex);
        if (!lookup->finished.wait_for(lock, std::chrono::milliseconds(kPathLookupWaitMs),
                                       [&lookup] { return lookup->done; })) {
            m_pathLookup = lookup;
            return found;
        }
        if (lookup->length > 0) {
            found.insert(QStringLiteral("length"), lookup->length);
            found.insert(QStringLiteral("path"), lookup->path);
            found.insert(QStringLiteral("isDir"), lookup->isDir);
        }
        return found;
    }

    /** Returns true if the system clipboard contains text. */
    Q_INVOKABLE bool clipboardHasText() {
        return QGuiApplication::clipboard() && !QGuiApplication::clipboard()->text().isEmpty();
    }

    /** Puts text on the system clipboard. */
    Q_INVOKABLE void setClipboardText(const QString &text) {
        if (QGuiApplication::clipboard()) QGuiApplication::clipboard()->setText(text);
    }

    /** Transfer QObject ownership of an item to a new parent.
     *  QML's item.parent only changes the visual parent — the QObject parent
     *  stays with the original creator, causing cascade-delete on destroy().
     *  This explicitly sets the QObject parent so reparented items survive. */
    Q_INVOKABLE void reparentObject(QObject *item, QObject *newParent) {
        if (item) item->setParent(newParent);
    }

    /** Reparent a QQuickItem: sets both visual parent and QObject parent,
     *  then forces update() on the entire subtree to refresh scene graph
     *  nodes (critical for QQuickPaintedItem + ShaderEffectSource chains). */
    Q_INVOKABLE void reparentItem(QQuickItem *item, QQuickItem *newParent) {
        if (!item || !newParent) return;
        item->setVisible(false);
        item->setParentItem(newParent);
        item->setParent(newParent);
        forceUpdateSubtree(item);
        item->setVisible(true);
    }

    /** The git branch of the repository `folder` is in, for the sidebar's
     *  cards: the branch's name, a detached HEAD's short hash, or empty with
     *  no repository. Read from HEAD without starting git, and kept per
     *  folder until HEAD changes (GitBranchCache). */
    Q_INVOKABLE QString gitBranch(const QString &folder) {
        return m_gitBranches.branchOf(folder);
    }

    /** Where the repository `folder` is in is hosted, for the icon before
     *  its branch on the sidebar's cards: "github", "bitbucket", or "git" for
     *  any other host or none; empty in no repository. Read from its config
     *  file without starting git, and kept as gitBranch() is. */
    Q_INVOKABLE QString gitHost(const QString &folder) {
        return m_gitBranches.hostOf(folder);
    }

    /** The url of the remote the repository `folder` is in fetches from,
     *  with url.<base>.insteadOf applied and any password or token left out,
     *  for the selected sidebar card and the pane header; empty in no
     *  repository or with no remote. Kept as gitBranch() is. */
    Q_INVOKABLE QString gitRemoteUrl(const QString &folder) {
        return m_gitBranches.urlOf(folder);
    }

    /** Whether the work tree of the repository `folder` is in has changes,
     *  as a prompt's `*` says (anything `git status` lists: GitDirty), as
     *  last checked: answered at once, never waiting for git.
     *  A call starts a check off the GUI thread when one is due (GitDirtyChecker):
     *  call it where gitBranch() is called, and again on gitDirtyChanged.
     *  False with no repository, before the first check ends, and without git. */
    Q_INVOKABLE bool gitDirty(const QString &folder) {
        const GitBranch::Repo repo = m_gitBranches.repoOf(folder);
        return m_gitDirty.isDirty(repo.workTree, repo.gitDir);
    }

signals:
    /** What gitDirty() says changed for the folders in `workTree`. */
    void gitDirtyChanged(const QString &workTree);

public slots:
    bool write(const QString& sourceUrl, const QString& data);
    QString read(const QString& sourceUrl);

private:
    GitBranchCache m_gitBranches;
    GitDirtyChecker m_gitDirty;

    // existingPathAt()'s look at the disk, shared with the thread doing it,
    // which may outlive this object: a stat() on a volume that hangs cannot be
    // cut short, so the thread is never waited for, only left to end.
    struct PathLookup {
        std::mutex mutex;
        std::condition_variable finished;
        bool done = false;
        int length = 0;     // the path's length in the text; 0 when none was found
        QString path;
        bool isDir = false;
    };
    // How long existingPathAt holds the GUI thread for the look: a local disk
    // answers well within it.
    static constexpr int kPathLookupWaitMs = 100;
    // The look that was not done in time, until it is.
    std::shared_ptr<PathLookup> m_pathLookup;

    void forceUpdateSubtree(QQuickItem *item) {
        if (!item) return;
        item->update();
        item->polish();
        const auto children = item->childItems();
        for (auto *child : children)
            forceUpdateSubtree(child);
    }
};

#endif // FILEIO_H
