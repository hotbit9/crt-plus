#ifndef FILEIO_H
#define FILEIO_H

#include <QObject>
#include <QFile>
#include <QTextStream>
#include <QUrl>
#include <QGuiApplication>
#include <QClipboard>
#include <QQuickItem>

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

    /** Returns true if the system clipboard contains text. */
    Q_INVOKABLE bool clipboardHasText() {
        return QGuiApplication::clipboard() && !QGuiApplication::clipboard()->text().isEmpty();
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
