// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef CURVEDPOINTER_H
#define CURVEDPOINTER_H

#include <QPointF>
#include <QPointer>
#include <QQuickItem>
#include <QSizeF>

/// Has the pointer, and the input method, reach what is seen of an item drawn
/// through the terminal's shaders, bent and inside its profile's frame
/// (ShaderTerminal). Set as the item's transform: for each event with a place,
/// and before the window hands it on, the item is moved so that what is drawn
/// under the pointer lies there. What it holds takes the event as it always
/// did, clicks, drags, hover, wheel, pinch and drops alike, and what it opens
/// at the pointer opens there. The item must be drawn by a ShaderEffectSource
/// that hides it: such a picture has the item's own transform not in it, so
/// none of this is seen, and nothing is drawn again for it.
class CurvedPointer : public QQuickTransform
{
    Q_OBJECT
    Q_PROPERTY(QQuickItem *item MEMBER m_item WRITE setItem NOTIFY changed)
    Q_PROPERTY(QQuickItem *screen MEMBER m_screen NOTIFY changed)
    Q_PROPERTY(qreal curvature MEMBER m_curvature NOTIFY changed)
    Q_PROPERTY(QSizeF frameSize MEMBER m_frameSize NOTIFY changed)

public:
    explicit CurvedPointer(QObject *parent = nullptr);

    void setItem(QQuickItem *item);
    void applyTo(QMatrix4x4 *matrix) const override;

    /// The point of the item drawn at `at` of the screen, and where the point
    /// `at` of the item is drawn on it. A point outside the screen lies as far
    /// out of the item as it is from the screen's edge.
    Q_INVOKABLE QPointF inItem(const QPointF &at) const;
    Q_INVOKABLE QPointF onScreen(const QPointF &at) const;
    /// Where the point (x, y) of `of`, the item or one in it, is seen: a point
    /// of the window, which mapToItem(null, x, y) gives as the last event
    /// left the item.
    Q_INVOKABLE QPointF inWindow(QQuickItem *of, qreal x, qreal y) const;

signals:
    void changed();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    bool bends() const;
    QPointF bend(const QPointF &at) const;
    QPointF unbend(const QPointF &at) const;
    QPointF shiftAt(const QPointF &inWindow, bool within) const;
    void watch(QQuickWindow *window);
    void placeInputMethod();

    QPointer<QQuickItem> m_item;        // what is drawn through the shaders
    QPointer<QQuickItem> m_screen;      // what draws it: a ShaderTerminal
    QPointer<QQuickWindow> m_window;
    qreal m_curvature = 0;              // the shaders' screenCurvature
    QSizeF m_frameSize;                 // the shaders' frameSize
    QPointF m_pointer;                  // the last event's place in the window
    bool m_within = false;              // that event stays in the item on the frame
    bool m_placing = false;
};

/// Says each time a picture of what it lies in is drawn (a ShaderEffectSource
/// of an item around it): only once something in it changed.
class PaintWatcher : public QQuickItem
{
    Q_OBJECT

public:
    explicit PaintWatcher(QQuickItem *parent = nullptr);

signals:
    void painted();

protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
};

#endif // CURVEDPOINTER_H
