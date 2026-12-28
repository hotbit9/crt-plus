// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "curvedpointer.h"

#include <QDropEvent>
#include <QGuiApplication>
#include <QInputMethod>
#include <QMatrix4x4>
#include <QPointerEvent>
#include <QQuickWindow>
#include <QSGNode>

#include <algorithm>
#include <cmath>
#include <utility>

CurvedPointer::CurvedPointer(QObject *parent)
    : QQuickTransform(parent)
{
    connect(QGuiApplication::inputMethod(), &QInputMethod::cursorRectangleChanged, this, &CurvedPointer::placeInputMethod);
}

void CurvedPointer::setItem(QQuickItem *item)
{
    if (m_item == item)
        return;
    if (m_item)
        disconnect(m_item, &QQuickItem::windowChanged, this, &CurvedPointer::watch);
    m_item = item;
    if (item)
        connect(item, &QQuickItem::windowChanged, this, &CurvedPointer::watch);
    watch(item ? item->window() : nullptr);
    emit changed();
}

// The window's events, and those of the one its tab is moved to.
void CurvedPointer::watch(QQuickWindow *window)
{
    if (m_window == window)
        return;
    if (m_window)
        m_window->removeEventFilter(this);
    m_window = window;
    if (window)
        window->installEventFilter(this);
}

bool CurvedPointer::eventFilter(QObject *watched, QEvent *event)
{
    if (watched != m_window)
        return false;
    switch (event->type()) {
    case QEvent::DragEnter:
    case QEvent::DragMove:
    case QEvent::Drop:
        m_pointer = static_cast<QDropEvent *>(event)->position();
        m_within = true;
        break;
    default:
        if (!event->isPointerEvent() || static_cast<QPointerEvent *>(event)->pointCount() == 0)
            break;
        m_pointer = static_cast<QPointerEvent *>(event)->points().first().scenePosition();
        // A press on the frame is on nothing in the item; the wheel, a pinch
        // and a drop there are still for it.
        m_within = event->type() == QEvent::Wheel || event->type() == QEvent::NativeGesture;
        break;
    }
    return false;
}

bool CurvedPointer::bends() const
{
    // An item under a point wide or high has no inside to move a pointer to
    // (shiftAt).
    return m_item && m_screen && m_item->parentItem() && (m_curvature > 0 || m_frameSize.width() > 0 || m_frameSize.height() > 0)
        && m_screen->width() > 0 && m_screen->height() > 0 && m_item->width() >= 1 && m_item->height() >= 1;
}

// distortCoordinates() of terminal_static.frag, for a point of the screen's
// 0..1: the picture's point drawn there, in its 0..1, out of it on the frame.
QPointF CurvedPointer::bend(const QPointF &at) const
{
    const QPointF padded(at.x() * (1 + 2 * m_frameSize.width()) - m_frameSize.width(),
                         at.y() * (1 + 2 * m_frameSize.height()) - m_frameSize.height());
    const QPointF cc = padded - QPointF(0.5, 0.5);
    const qreal dist = QPointF::dotProduct(cc, cc) * m_curvature;
    return padded + cc * (1 + dist) * dist;
}

// Its inverse. A point moves along the line from the middle, from the distance
// r to r (1 + k r² + k² r⁴), which grows with r: Newton's method finds r.
QPointF CurvedPointer::unbend(const QPointF &at) const
{
    const QPointF u = at - QPointF(0.5, 0.5);
    const qreal goal = std::hypot(u.x(), u.y());
    qreal r = goal;
    for (int i = 0; i < 20 && goal > 0; ++i) {
        const qreal d = m_curvature * r * r;
        const qreal step = (r * (1 + d + d * d) - goal) / (1 + 3 * d + 5 * d * d);
        r -= step;
        if (std::abs(step) < 1e-9)
            break;
    }
    const QPointF padded = QPointF(0.5, 0.5) + (goal > 0 ? u * (r / goal) : QPointF());
    return {(padded.x() + m_frameSize.width()) / (1 + 2 * m_frameSize.width()),
            (padded.y() + m_frameSize.height()) / (1 + 2 * m_frameSize.height())};
}

QPointF CurvedPointer::inItem(const QPointF &at) const
{
    if (!bends())
        return at;
    const qreal w = m_screen->width(), h = m_screen->height();
    const QPointF edge(std::clamp(at.x(), 0.0, w), std::clamp(at.y(), 0.0, h));
    const QPointF in = bend({edge.x() / w, edge.y() / h});
    return QPointF(in.x() * m_item->width(), in.y() * m_item->height()) + (at - edge);
}

QPointF CurvedPointer::onScreen(const QPointF &at) const
{
    if (!bends())
        return at;
    const QPointF s = unbend({at.x() / m_item->width(), at.y() / m_item->height()});
    return {s.x() * m_screen->width(), s.y() * m_screen->height()};
}

QPointF CurvedPointer::inWindow(QQuickItem *of, qreal x, qreal y) const
{
    if (!of || !bends())
        return of ? of->mapToScene({x, y}) : QPointF(x, y);
    return m_screen->mapToScene(onScreen(of->mapToItem(m_item, {x, y})));
}

// How far the item is moved from its place for a pointer at `inWindow`. With
// `within`, one on the frame reaches the item's edge beside it.
QPointF CurvedPointer::shiftAt(const QPointF &inWindow, bool within) const
{
    if (!bends())
        return {};
    const QPointF at = m_screen->mapFromScene(inWindow);
    QPointF in = inItem(at);
    if (within && m_screen->contains(at))
        in = {std::clamp(in.x(), 0.5, m_item->width() - 0.5), std::clamp(in.y(), 0.5, m_item->height() - 0.5)};
    return m_item->parentItem()->mapFromScene(inWindow) - m_item->position() - in;
}

void CurvedPointer::applyTo(QMatrix4x4 *matrix) const
{
    const QPointF shift = shiftAt(m_pointer, m_within);
    if (!shift.isNull())
        matrix->translate(shift.x(), shift.y());
}

// What the Mac shows beside the caret (an input method's candidates, the
// accents of a key held down, the emoji) goes where the caret is seen, not
// where the pointer has the item. Qt sets the text's place again before each
// frame, the item as it is moved then, and says so.
void CurvedPointer::placeInputMethod()
{
    QQuickItem *text = qobject_cast<QQuickItem *>(QGuiApplication::focusObject());
    if (m_placing || !text || !bends() || !m_item->isAncestorOf(text))
        return;
    const QPointF caret = text->inputMethodQuery(Qt::ImCursorRectangle).toRectF().center();
    const QPointF seen = inWindow(text, caret.x(), caret.y());
    const QPointF pointer = std::exchange(m_pointer, seen);
    const bool within = std::exchange(m_within, false);
    const QTransform place = text->itemTransform(nullptr, nullptr);
    m_pointer = pointer;
    m_within = within;
    m_placing = true;
    QGuiApplication::inputMethod()->setInputItemTransform(place);
    m_placing = false;
}

namespace {

// preprocess() is called as a renderer begins to draw what the node is in: the
// window's leaves out what is hidden, and a ShaderEffectSource's draws only
// what changed.
class WatchNode : public QSGNode
{
public:
    explicit WatchNode(PaintWatcher *watcher)
        : m_watcher(watcher)
    {
        setFlag(UsePreprocess);
    }
    void preprocess() override
    {
        // On the render thread, where the item may be going away meanwhile.
        QMetaObject::invokeMethod(qApp, [watcher = m_watcher] { if (watcher) emit watcher->painted(); }, Qt::QueuedConnection);
    }

private:
    const QPointer<PaintWatcher> m_watcher;
};

} // namespace

PaintWatcher::PaintWatcher(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents);
}

QSGNode *PaintWatcher::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    return old ? old : new WatchNode(this);
}
