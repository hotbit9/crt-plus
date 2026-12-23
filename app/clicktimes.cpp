// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "clicktimes.h"

#include <QCoreApplication>
#include <QMouseEvent>
#include <QPointingDevice>

namespace {

// A TextArea's or a TextField's own presses of the left button, handed to it
// again without the left button among those held (keepTextClickTimes): it
// keeps its timeless copy of a press only while that button is held
// (QQuickPressHandler::mousePressEvent), and without one hands its text the
// press it was given at once; the text goes by the button that was pressed
// (QQuickTextControlPrivate::mousePressEvent, QQuickTextInput's), the left one
// still, and by those held only as the pointer moves, where the left one is.
// They are the only items that keep such a copy (QQuickPressHandler); the
// terminal, the native panes' views and the rest get their presses untouched.
class ClickTimes : public QObject {
public:
    using QObject::QObject;

protected:
    bool eventFilter(QObject *watched, QEvent *event) override
    {
        if (event->type() != QEvent::MouseButtonPress)
            return false;
        auto *press = static_cast<QMouseEvent *>(event);
        // The press handed on below comes here too.
        if (press->button() != Qt::LeftButton || !(press->buttons() & Qt::LeftButton))
            return false;
        if (!watched->inherits("QQuickTextArea") && !watched->inherits("QQuickTextField"))
            return false;
        QMouseEvent own(QEvent::MouseButtonPress, press->position(), press->scenePosition(), press->globalPosition(),
                        Qt::LeftButton, press->buttons() & ~Qt::LeftButton, press->modifiers(), &m_mouse);
        own.setTimestamp(press->timestamp());
        QCoreApplication::sendEvent(watched, &own);
        // Accepted, the field is given the press's grab, its moves and release.
        press->setAccepted(own.isAccepted());
        return true;
    }

private:
    // The press handed on comes from a mouse of its own: a pointer event
    // updates its device's lasting point, which the press being handled
    // shares (QSinglePointEvent's constructor), and one with the left button
    // pressed but not held marks it released, when the field would get no grab.
    QPointingDevice m_mouse{QStringLiteral("clickTimes"), 0, QInputDevice::DeviceType::Mouse,
                            QPointingDevice::PointerType::Generic, QInputDevice::Capability::Position, 1, 3};
};

} // namespace

void keepTextClickTimes(QCoreApplication *app)
{
    app->installEventFilter(new ClickTimes(app));
}
