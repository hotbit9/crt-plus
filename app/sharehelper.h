// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef SHAREHELPER_H
#define SHAREHELPER_H

#include <QObject>
#include <QString>

class QQuickItem;

/// A web address handed to the rest of macOS, for a browser pane's address
/// field's menu: the system's share menu for it, and the name of the browser
/// macOS opens web addresses in.
class ShareHelper : public QObject {
    Q_OBJECT
public:
    explicit ShareHelper(QObject *parent = nullptr) : QObject(parent) {}

    /// Shows the share menu for web address `url`, pointing at the point
    /// (x, y) of `item`. Returns false, showing nothing, when `url` is no
    /// address or the item is not in a shown window.
    Q_INVOKABLE bool shareUrl(const QString &url, QQuickItem *item, qreal x, qreal y);

    /// The name of the app macOS opens web addresses in, as Finder shows it
    /// ("Safari"); "" when there is none. Asked each time: the person can
    /// change it while the app runs.
    Q_INVOKABLE QString defaultBrowserName() const;
};

#endif // SHAREHELPER_H
