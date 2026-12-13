// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef TOUCHSCREENITEM_H
#define TOUCHSCREENITEM_H

#include <QPointF>
#include <QQuickItem>
#include <QRectF>
#include <QSize>

#include <cstdint>
#include <optional>

/// The live picture of a device's touch screen: what SimulatorView and
/// AndroidEmulatorView share, which is where the picture is in the item and
/// the person's fingers on it. How the device is followed, drawn and given
/// its touches is theirs.
///
/// The picture is fitted in the item, centred, keeping its proportions. A
/// press inside it puts a finger on the screen there; dragging moves it and
/// releasing lifts it. A press outside the picture, on the bars that fitting
/// leaves, is not accepted, so it reaches the items below.
///
/// With Option held, or another of the keys the item is made with, it is a
/// pinch, as in Apple's Simulator: two fingers, one under the pointer and
/// one mirrored through the centre of the screen, which Shift has move
/// together (`pinchShown`, `pinchFinger`, `pinchOther`: where they are, or
/// would be pressed).
class TouchScreenItem : public QQuickItem
{
    Q_OBJECT
    Q_PROPERTY(bool pinchShown READ pinchShown NOTIFY pinchChanged)
    Q_PROPERTY(QPointF pinchFinger READ pinchFinger NOTIFY pinchChanged)
    Q_PROPERTY(QPointF pinchOther READ pinchOther NOTIFY pinchChanged)

public:
    ~TouchScreenItem() override;

    /// The screen's size in pixels as it is seen, turned with the device;
    /// empty while there is none.
    virtual QSize screenSize() const = 0;

    /// Whether a pinch's two fingers are to be shown: they are on the screen,
    /// or its key is held with the pointer over it, where a press would put
    /// them on it.
    bool pinchShown() const { return m_pinchShown; }
    /// Where the two are, in the item, while `pinchShown`: the one under the
    /// pointer, and the other.
    QPointF pinchFinger() const { return inItem(m_finger); }
    QPointF pinchOther() const { return inItem(m_otherFinger); }
    /// Whether `point`, in the item, is on the picture of a live screen,
    /// where a press is a touch, and not cut off by an item it is in.
    Q_INVOKABLE bool screenContains(QPointF point) const;

signals:
    void pinchChanged();

protected:
    /// What a touch does: the values are those of the digitizer of a
    /// simulated Apple device (SimulatorView's eventType).
    enum class TouchPhase : uint64_t { Start = 0, Move = 1, End = 2 };
    /// Where a pinch's other finger is; none for a touch of one finger.
    using SecondFinger = std::optional<QPointF>;

    /// `pinchKeys`: the keys any of which makes a press a pinch, of Option
    /// (Alt), Command (Meta) and Control.
    TouchScreenItem(Qt::KeyboardModifiers pinchKeys, QQuickItem *parent);

    /// Whether the screen is live, so that a press is a touch.
    virtual bool takesTouches() const = 0;
    /// Where on the device's own screen, which stays upright however it is
    /// held, the point at ratio `seen` (0-1) of the picture is, as
    /// sendTouch() takes it.
    virtual QPointF onDevice(QPointF seen) const = 0;
    /// Puts the person's finger on the device's screen, moves it or lifts
    /// it, at `finger`; with `second`, a pinch's two, the other there.
    virtual void sendTouch(TouchPhase phase, QPointF finger, SecondFinger second) = 0;
    /// A pinch's fingers show: a touch may come soon.
    virtual void expectTouch() {}

    /// Where the picture is, in the item.
    QRectF screenRect() const;
    /// Lifts the finger, or a pinch's two, where they are, if any is down;
    /// the rest of the drag does nothing.
    void endTouch();
    /// Ends a pinch, as the screen it was made on is another now, turned or
    /// folded: its fingers lifted and no longer shown.
    void endPinch();
    /// As both, with nothing sent: the device lifts them by itself.
    void forgetTouch();

    void itemChange(ItemChange change, const ItemChangeData &value) override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void mouseUngrabEvent() override;
    void hoverEnterEvent(QHoverEvent *event) override;
    void hoverMoveEvent(QHoverEvent *event) override;
    void hoverLeaveEvent(QHoverEvent *event) override;

private:
    QPointF inItem(QPointF ratio) const;
    void moveTouch(QPointF position, Qt::KeyboardModifiers modifiers);
    SecondFinger secondFinger() const;
    bool pinchHeld(Qt::KeyboardModifiers modifiers) const;
    void followPinch(QPointF position, Qt::KeyboardModifiers modifiers);
    void hidePinch();
    bool windowActive() const;

    const Qt::KeyboardModifiers m_pinchKeys;
    bool m_touching = false;              // a press put a finger on the screen, not lifted yet
    QPointF m_touchPoint;                 // where that finger is, on the device's own screen (onDevice())
    bool m_pinching = false;              // it is a pinch's, with a second finger down too
    QPointF m_secondPoint;                // where that one is, likewise
    bool m_hovered = false;               // the pointer is over the item, no button pressed there
    QPointF m_pointer;                    // where it was last, in the item
    // A pinch's fingers as shown (followPinch()), as 0-1 of the picture as seen.
    bool m_pinchShown = false;
    QPointF m_finger;
    QPointF m_otherFinger;
    QPointF m_pinchCentre;                // what they mirror through
    bool m_pinchTogether = false;         // Shift is held: they move together, m_pinchApart from one to the other
    QPointF m_pinchApart;
    void *m_modifierMonitor = nullptr;    // AppKit's event monitor for the modifier keys, retained
    QMetaObject::Connection m_windowActive;
};

#endif // TOUCHSCREENITEM_H
