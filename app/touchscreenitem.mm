// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

// Manual reference counting, as the rest of CRT Plus's .mm files.

#include "touchscreenitem.h"

#include <QHoverEvent>
#include <QMouseEvent>
#include <QQuickWindow>

#include <algorithm>

#import <AppKit/AppKit.h>

namespace {

// `ratio`, held to the screen's edges.
QPointF onScreen(const QPointF &ratio)
{
    return QPointF(std::clamp(ratio.x(), 0.0, 1.0), std::clamp(ratio.y(), 0.0, 1.0));
}

QPointF ratioIn(const QRectF &rect, const QPointF &position)
{
    return onScreen(QPointF((position.x() - rect.left()) / rect.width(), (position.y() - rect.top()) / rect.height()));
}

} // namespace

TouchScreenItem::TouchScreenItem(Qt::KeyboardModifiers pinchKeys, QQuickItem *parent)
    : QQuickItem(parent),
      m_pinchKeys(pinchKeys)
{
    setAcceptedMouseButtons(Qt::LeftButton);
    setAcceptHoverEvents(true);
    // The pinch's keys and Shift going down or up, the pointer still or not,
    // and whatever has the keyboard, which keeps them too. Removed as the
    // item goes.
    m_modifierMonitor = [[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskFlagsChanged
                                                               handler:^NSEvent *(NSEvent *event) {
        // As the pointer's events have them: Command is Meta here, and
        // Control Control (AA_MacDontSwapCtrlAndMeta, main.cpp).
        Qt::KeyboardModifiers modifiers;
        modifiers.setFlag(Qt::AltModifier, event.modifierFlags & NSEventModifierFlagOption);
        modifiers.setFlag(Qt::ShiftModifier, event.modifierFlags & NSEventModifierFlagShift);
        modifiers.setFlag(Qt::MetaModifier, event.modifierFlags & NSEventModifierFlagCommand);
        modifiers.setFlag(Qt::ControlModifier, event.modifierFlags & NSEventModifierFlagControl);
        if (m_hovered || m_pinching)
            followPinch(m_pointer, modifiers);
        return event;
    }] retain];
}

TouchScreenItem::~TouchScreenItem()
{
    [NSEvent removeMonitor:(id)m_modifierMonitor];
    [(id)m_modifierMonitor release];
}

void TouchScreenItem::itemChange(ItemChange change, const ItemChangeData &value)
{
    QQuickItem::itemChange(change, value);
    // Qt has taken the press from an item hidden, which lifts the fingers
    // (mouseUngrabEvent).
    if (change == ItemVisibleHasChanged && !value.boolValue) {
        m_hovered = false;
        hidePinch();
    }
    // While another window has the keyboard, or another app, a key's release
    // may not be seen here: a pinch ends as its window loses it.
    if (change == ItemSceneChange) {
        disconnect(m_windowActive);
        if (value.window) {
            m_windowActive = connect(value.window, &QWindow::activeChanged, this, [this] {
                if (!windowActive())
                    endPinch();
            });
        }
    }
}

// Where the fingers are in the item goes with its size.
void TouchScreenItem::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (m_pinchShown && newGeometry.size() != oldGeometry.size())
        emit pinchChanged();
}

QRectF TouchScreenItem::screenRect() const
{
    const QSize screen = screenSize();
    if (screen.isEmpty() || width() <= 0 || height() <= 0)
        return {};
    const QSizeF fitted = QSizeF(screen).scaled(size(), Qt::KeepAspectRatio);
    return QRectF(QPointF((width() - fitted.width()) / 2, (height() - fitted.height()) / 2), fitted);
}

// `ratio` of the picture, in the item.
QPointF TouchScreenItem::inItem(QPointF ratio) const
{
    const QRectF rect = screenRect();
    return QPointF(rect.left() + ratio.x() * rect.width(), rect.top() + ratio.y() * rect.height());
}

bool TouchScreenItem::screenContains(QPointF point) const
{
    if (!takesTouches() || !screenRect().contains(point))
        return false;
    // A screen larger than its room is cut to it (the pane's zoom).
    for (QQuickItem *holder = parentItem(); holder; holder = holder->parentItem()) {
        if (holder->clip() && !holder->clipRect().contains(mapToItem(holder, point)))
            return false;
    }
    return true;
}

void TouchScreenItem::mousePressEvent(QMouseEvent *event)
{
    if (!screenContains(event->position())) {
        event->ignore();
        return;
    }
    m_hovered = false;
    m_touching = true;
    m_pinching = pinchHeld(event->modifiers());
    if (m_pinching)
        followPinch(event->position(), event->modifiers());
    else
        m_touchPoint = onDevice(ratioIn(screenRect(), event->position()));
    sendTouch(TouchPhase::Start, m_touchPoint, secondFinger());
}

void TouchScreenItem::mouseMoveEvent(QMouseEvent *event)
{
    if (!m_touching) {
        event->ignore();
        return;
    }
    moveTouch(event->position(), event->modifiers());
    if (m_touching)
        sendTouch(TouchPhase::Move, m_touchPoint, secondFinger());
}

void TouchScreenItem::mouseReleaseEvent(QMouseEvent *event)
{
    const bool touching = m_touching;
    if (touching) {
        moveTouch(event->position(), event->modifiers());
        endTouch();
    }
    // The fingers of the next pinch, while its key is still held. The hover
    // events go on at the pointer's next move.
    m_hovered = contains(event->position());
    followPinch(event->position(), event->modifiers());
    if (!touching)
        event->ignore();
}

void TouchScreenItem::mouseUngrabEvent()
{
    if (!m_touching)
        return;   // let go: the next pinch's fingers may show already
    endTouch();
    hidePinch();
}

// The hover events are left to what is under the item, or holds it, too.
void TouchScreenItem::hoverEnterEvent(QHoverEvent *event)
{
    hoverMoveEvent(event);
}

void TouchScreenItem::hoverMoveEvent(QHoverEvent *event)
{
    event->ignore();
    if (m_touching)
        return;
    m_hovered = true;
    followPinch(event->position(), event->modifiers());
}

void TouchScreenItem::hoverLeaveEvent(QHoverEvent *event)
{
    event->ignore();
    m_hovered = false;
    if (!m_pinching)
        hidePinch();
}

// The finger follows `position`, held to the screen's edges, or a pinch's
// two do. An item shrunk to nothing meanwhile leaves them where they were.
void TouchScreenItem::moveTouch(QPointF position, Qt::KeyboardModifiers modifiers)
{
    const QRectF rect = screenRect();
    if (m_pinching)
        followPinch(position, modifiers);
    else if (!rect.isEmpty())
        m_touchPoint = onDevice(ratioIn(rect, position));
}

void TouchScreenItem::endTouch()
{
    if (!m_touching)
        return;
    const SecondFinger second = secondFinger();
    m_touching = false;
    m_pinching = false;
    m_pinchCentre = QPointF(0.5, 0.5);
    sendTouch(TouchPhase::End, m_touchPoint, second);
}

void TouchScreenItem::endPinch()
{
    if (m_pinching)
        endTouch();
    hidePinch();
}

void TouchScreenItem::forgetTouch()
{
    m_touching = false;
    m_pinching = false;
    hidePinch();
}

TouchScreenItem::SecondFinger TouchScreenItem::secondFinger() const
{
    return m_pinching ? SecondFinger(m_secondPoint) : std::nullopt;
}

// Whether `modifiers` make a press a pinch, and show its fingers: any of its
// keys, also with Shift, which moves both together (followPinch()). Not with
// another of Option, Command and Control, whose presses stay what they are.
bool TouchScreenItem::pinchHeld(Qt::KeyboardModifiers modifiers) const
{
    const Qt::KeyboardModifiers held = modifiers & (Qt::AltModifier | Qt::ControlModifier | Qt::MetaModifier);
    return held && !(held & ~m_pinchKeys);
}

// Where a pinch's two fingers are, or would be, for the pointer at
// `position` with `modifiers` held, as in Apple's Simulator (read from
// SimulatorKit's code): one under the pointer, the other mirrored through
// the centre of the device's screen. Shift held, both move together, as far
// apart as they were; let go, they mirror through the middle between them
// from there on, so the pair never jumps. Each is held to the screen's
// edges. The centre is the screen's again once the fingers have lifted, or
// the pinch's key was let go.
//
// They show while the key is held over the screen of the window that has the
// keyboard. The key let go while they are down lifts both where they are,
// and the rest of the drag does nothing: in Apple's it does nothing either,
// its fingers going with Option.
void TouchScreenItem::followPinch(QPointF position, Qt::KeyboardModifiers modifiers)
{
    m_pointer = position;
    const bool held = m_pinching ? bool(modifiers & m_pinchKeys)
                                 : m_hovered && pinchHeld(modifiers) && windowActive() && screenContains(position);
    if (!held) {
        endPinch();
        return;
    }
    const QRectF rect = screenRect();
    if (rect.isEmpty())
        return;
    const QPointF finger = ratioIn(rect, position);
    if (!m_pinchShown) {
        m_pinchShown = true;
        m_pinchTogether = false;
        m_pinchCentre = QPointF(0.5, 0.5);
        m_finger = finger;
        m_otherFinger = 2 * m_pinchCentre - finger;
        if (!m_pinching)
            expectTouch();
    }
    const bool together = modifiers.testFlag(Qt::ShiftModifier);
    if (together != m_pinchTogether) {
        m_pinchTogether = together;
        if (together)
            m_pinchApart = m_otherFinger - m_finger;
        else
            m_pinchCentre = (m_finger + m_otherFinger) / 2;
    }
    m_finger = finger;
    m_otherFinger = onScreen(together ? finger + m_pinchApart : 2 * m_pinchCentre - finger);
    if (m_pinching) {
        m_touchPoint = onDevice(m_finger);
        m_secondPoint = onDevice(m_otherFinger);
    }
    emit pinchChanged();
}

void TouchScreenItem::hidePinch()
{
    if (!m_pinchShown)
        return;
    m_pinchShown = false;
    emit pinchChanged();
}

bool TouchScreenItem::windowActive() const
{
    return window() && window()->isActive();
}
