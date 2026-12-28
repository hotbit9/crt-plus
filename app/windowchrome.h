// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef WINDOWCHROME_H
#define WINDOWCHROME_H

#include <QObject>
#include <QRectF>
#include <QVariantList>
#include <QVariantMap>

class QWindow;

/// What a terminal window's frame needs that Qt has no API for: its title bar,
/// and what shows behind its content. The window's content runs under the
/// title bar (TerminalWindow's flags), where TitleBar.qml draws the title and
/// the buttons and handles the clicks.
class WindowChrome : public QObject {
    Q_OBJECT
public:
    explicit WindowChrome(QObject *parent = nullptr) : QObject(parent) {}

    /// Stop drawing the title in the title bar: macOS draws it over the
    /// window's own buttons there, and it takes their clicks. The window keeps
    /// its title, for the Window menu and Mission Control. Creates the native
    /// window when it does not exist yet, so it works on a hidden window.
    Q_INVOKABLE void hideTitle(QWindow *window) const;

    /// A double click on the empty title bar: zooms or minimizes the window,
    /// or does nothing, as set in System Settings.
    Q_INVOKABLE void titleBarDoubleClicked(QWindow *window) const;

    /// The height in points of a standard window's title bar, which a window
    /// whose content runs under it counts in its own height.
    Q_INVOKABLE qreal titleBarHeight() const;

    /// Gives `window` the size `width` x `height` in points, its title bar
    /// counted, no larger than its screen has room for beside the menu bar and
    /// the Dock, and moves it only as far as it takes to stay on that screen.
    /// Returns {outcome, width, height}: "ok" with the size it has now, or
    /// "full screen" or "minimized", when nothing changed.
    Q_INVOKABLE QVariantMap resizeWindow(QWindow *window, int width, int height) const;

    /// Keep `window`, which is shown, above `under` and with it, as it moves,
    /// is minimized or fills the screen, whichever of them is the key one;
    /// until it is hidden.
    Q_INVOKABLE void attach(QWindow *window, QWindow *under) const;

    /// Let `window`, a dialog that waits for the person, show wherever they
    /// are: over another app's full-screen window too, and beside its windows
    /// in Stage Manager. Qt has every dialog come to the Space in front as it
    /// becomes active, and show over a full-screen window of CRT Plus's own,
    /// but over no other app's. It holds for the native window there is now,
    /// which closing a window ends: call it before each show().
    Q_INVOKABLE void showOverOtherApps(QWindow *window) const;

    /// The window of CRT Plus a click at `point` on the screen would reach:
    /// null over another app's, the desktop, the Dock or a dialog.
    Q_INVOKABLE QWindow *windowAt(const QPointF &point) const;

    /// What the screen at `point` has for windows, beside the menu bar and the
    /// Dock; the main screen's where there is none.
    Q_INVOKABLE QRect screenRoomAt(const QPointF &point) const;

    /// Whether the person is in the middle of something a window coming to the
    /// front would take from them: a key pressed on the keyboard in the last
    /// few seconds, in any app, a mouse button held down, or a dialog of
    /// CRT Plus's own waiting for an answer.
    Q_INVOKABLE bool personIsBusy() const;

    /// While `on`, a native menu opened as a context menu, as Qt opens a
    /// Menu's popup(), gets none of what AppKit adds to one: AutoFill
    /// (Contact…, Passwords…, Credit Card…), which it offers over any view
    /// that takes text, as the view of each of Qt's windows does, and
    /// Services. For a menu of the app's own choices, opened between
    /// plainMenus(true) and plainMenus(false); the menu stays so after.
    Q_INVOKABLE void plainMenus(bool on) const;

    /// What shows behind the window's content wherever the content is not
    /// opaque: the desktop behind the window, blurred, dark or light, in
    /// `blurRect` (points from the window's top left, the title bar counted),
    /// and black in the rest of the window. An empty `blurRect` puts black
    /// behind all of it. Neither shows unless the window clears to
    /// transparent (TerminalWindow's color).
    /// The blur is in macOS's sidebar material, plainer while the window is
    /// not the key one, as macOS's own sidebars are; `underTerminal`, for a
    /// terminal that shows the desktop through its background while the app
    /// is inactive, in the HUD window material, which adds the least of its
    /// own color, and blurred all the while. `moreRects` (QRectF each, in
    /// the same points) have the blurred desktop too, as `blurRect` has it
    /// when not `underTerminal`: the rooms shortened panes leave.
    Q_INVOKABLE void setBackdrop(QWindow *window, const QRectF &blurRect, bool dark,
                                 bool underTerminal, const QVariantList &moreRects = QVariantList()) const;
};

#endif // WINDOWCHROME_H
