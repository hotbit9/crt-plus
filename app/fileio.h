#ifndef FILEIO_H
#define FILEIO_H

#include <QObject>
#include <QFile>
#include <QTextStream>
#include <QUrl>
#include <QGuiApplication>
#include <QClipboard>
#include <QMimeData>
#include <QQuickItem>
#include <QDir>
#include <QFileInfo>
#include <QVariantMap>

#include <chrono>
#include <condition_variable>
#include <functional>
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
     *  edge drag (SplitPane edgeGrip) is Option's alone, and Control+Option
     *  stays the terminal's column selection. */
    Q_INVOKABLE bool isOptionAlonePressed() {
        return (QGuiApplication::queryKeyboardModifiers()
                & (Qt::ShiftModifier | Qt::ControlModifier | Qt::AltModifier | Qt::MetaModifier))
               == Qt::AltModifier;
    }

    /** A left-button `kind`, "press", "doubleClick", "move" or "release",
     *  with Option alone, at `scenePos` of `item`'s window, delivered as the
     *  window delivers the Mac's: a press a pane held until it knew it was no
     *  drag of an edge (SplitPane edgeGrip), handed to what is under it. */
    Q_INVOKABLE void sendHeldClick(QQuickItem *item, const QString &kind, const QPointF &scenePos);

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
        if (!text.startsWith(QLatin1Char('/')) && !text.startsWith(QLatin1String("~/")))
            return QVariantMap();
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
        if (candidates.empty()) return QVariantMap();
        return lookOnThread([candidates = std::move(candidates)] {
            QVariantMap found;
            for (const auto &candidate : candidates) {
                const QFileInfo info(candidate.second);
                if (info.exists()) {
                    found.insert(QStringLiteral("length"), candidate.first);
                    found.insert(QStringLiteral("path"), info.absoluteFilePath());
                    found.insert(QStringLiteral("isDir"), info.isDir());
                    break;
                }
            }
            return found;
        });
    }

    /** What is clickable at `column` of `line`, a line of a text shown in
     *  the app, as it is in a terminal's line: a web or e-mail address
     *  (UrlFilter::urlAt), else, with `paths`, the longest run around it
     *  that names a file or folder on this Mac (FilePathFilter::
     *  findPathInLine, across words), a relative one in `workDir`, with a
     *  :line or :line:column after it. { kind: "link", text, url (what it
     *  opens), start, end } or { kind: "file" or "folder", text, path
     *  (absolute), line, column, start, end }, [start, end) where its text
     *  is in `line`; an empty map for none. The disk is looked at as
     *  existingPathAt() looks. */
    Q_INVOKABLE QVariantMap textTargetAt(const QString &line, int column, const QString &workDir, bool paths);

    /** Opens the file `path` in the editor at `line` and `column`, as a
     *  Command-click on a path in a terminal does (FilePathFilter::
     *  openInEditor): in `editorCommand`, the profile's Editor Command,
     *  else the one it finds; never run. */
    Q_INVOKABLE bool openInEditor(const QString &path, int line, int column, const QString &editorCommand);
    /** Opens the folder `path` as a terminal's Open Folder does
     *  (FilePathFilter::openFolder): an app or another package is only
     *  shown in Finder. */
    Q_INVOKABLE bool openFolder(const QString &path);

    /** Returns true if the system clipboard contains text. */
    Q_INVOKABLE bool clipboardHasText() {
        return QGuiApplication::clipboard() && !QGuiApplication::clipboard()->text().isEmpty();
    }

    /** Puts text on the system clipboard. */
    Q_INVOKABLE void setClipboardText(const QString &text) {
        if (QGuiApplication::clipboard()) QGuiApplication::clipboard()->setText(text);
    }

    /** Puts `html` on the system clipboard, with `text` for an app that takes
     *  only that. */
    Q_INVOKABLE void setClipboardHtml(const QString &html, const QString &text) {
        if (!QGuiApplication::clipboard()) return;
        auto *data = new QMimeData;
        data->setHtml(html);
        data->setText(text);
        QGuiApplication::clipboard()->setMimeData(data);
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

    // A look at the disk (lookOnThread), shared with the thread doing it,
    // which may outlive this object: a stat() on a volume that hangs cannot be
    // cut short, so the thread is never waited for, only left to end.
    struct PathLookup {
        std::mutex mutex;
        std::condition_variable finished;
        bool done = false;
        QVariantMap found;
    };
    // How long a look holds the GUI thread: a local disk answers well within it.
    static constexpr int kPathLookupWaitMs = 100;
    // The look that was not done in time, until it is.
    std::shared_ptr<PathLookup> m_pathLookup;
    // What `look` finds on the disk, looked for on a thread of its own and
    // waited for at most kPathLookupWaitMs; an empty map when it takes
    // longer, and until that look ends, for every other one, so a volume
    // that hangs holds one thread, not one per look.
    QVariantMap lookOnThread(std::function<QVariantMap()> look);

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
