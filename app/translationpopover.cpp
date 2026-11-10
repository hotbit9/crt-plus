// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "translationpopover.h"

#include <QByteArray>
#include <QPointF>
#include <QQuickItem>
#include <QQuickWindow>

// Defined in translationpopover.swift.
extern "C" bool crt_translation_popover_available(void);
extern "C" bool crt_show_translation_popover(void *nsView, const unsigned char *utf8, long length,
                                             double x, double y, double width, double height);

bool TranslationPopover::available() const
{
    return crt_translation_popover_available();
}

bool TranslationPopover::show(const QString &text, QQuickItem *item, qreal x, qreal y)
{
    if (text.trimmed().isEmpty() || !item)
        return false;
    QQuickWindow *window = item->window();
    if (!window || !window->isVisible())
        return false;
    // Scene coordinates are the window view's points, origin at the top left;
    // on macOS the window's id is that view, an NSView.
    const QPointF at = item->mapToScene(QPointF(x, y));
    const QByteArray utf8 = text.toUtf8();
    return crt_show_translation_popover(reinterpret_cast<void *>(window->winId()),
                                        reinterpret_cast<const unsigned char *>(utf8.constData()),
                                        utf8.size(), at.x(), at.y(), 1, 1);
}
