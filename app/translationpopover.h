// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef TRANSLATIONPOPOVER_H
#define TRANSLATIONPOPOVER_H

#include <QObject>
#include <QString>

class QQuickItem;

// The system translation popover (macOS 14.4 and later), shown over a Qt Quick
// window. The popover itself is SwiftUI: see translationpopover.swift.
class TranslationPopover : public QObject {
    Q_OBJECT
    /// Whether this macOS has the popover. When false, show() shows nothing.
    Q_PROPERTY(bool available READ available CONSTANT)
public:
    explicit TranslationPopover(QObject *parent = nullptr) : QObject(parent) {}

    bool available() const;

    /// Shows the popover for `text`, pointing at the point (x, y) of `item`.
    /// Returns false, showing nothing, when the popover is unavailable, the text
    /// is blank, or the item is not in a window.
    Q_INVOKABLE bool show(const QString &text, QQuickItem *item, qreal x, qreal y);
};

#endif // TRANSLATIONPOPOVER_H
