// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef SHAREHELPER_H
#define SHAREHELPER_H

#include <QObject>
#include <QString>

class QQuickItem;

/// A web address or a file handed to the rest of macOS: for a browser pane's
/// address field's menu, the system's share menu for an address and the name
/// of the browser macOS opens web addresses in; for a file pane's Share
/// button, the share menu for its file; for a terminal's menu, a file or
/// folder shown in Finder.
class ShareHelper : public QObject {
    Q_OBJECT
public:
    explicit ShareHelper(QObject *parent = nullptr) : QObject(parent) {}

    /// Shows the share menu for web address `url`, pointing at the point
    /// (x, y) of `item`. Returns false, showing nothing, when `url` is no
    /// address or the item is not in a shown window.
    Q_INVOKABLE bool shareUrl(const QString &url, QQuickItem *item, qreal x, qreal y);

    /// Shows the share menu for the file at `path`, an absolute path, as
    /// shareUrl() does for an address: the file as it is on disk. Returns
    /// false, showing nothing, when no file is there or the item is not in a
    /// shown window.
    Q_INVOKABLE bool shareFile(const QString &path, QQuickItem *item, qreal x, qreal y);

    /// The name of the app macOS opens web addresses in, as Finder shows it
    /// ("Safari"); "" when there is none. Asked each time: the person can
    /// change it while the app runs.
    Q_INVOKABLE QString defaultBrowserName() const;

    /// Whether showInFinder() can show `path`: an absolute path naming a
    /// file or folder on this Mac. Looked at on disk each time.
    Q_INVOKABLE bool canShowInFinder(const QString &path) const;

    /// Shows the file or folder at `path`, an absolute path, selected in a
    /// Finder window, as Finder's own Show in Finder does: a folder is
    /// selected in the folder it is in, not opened. Finder comes to the
    /// front. Returns false, showing nothing, when canShowInFinder() is false.
    Q_INVOKABLE bool showInFinder(const QString &path);
};

#endif // SHAREHELPER_H
