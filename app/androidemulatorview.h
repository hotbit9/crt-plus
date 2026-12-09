// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef ANDROIDEMULATORVIEW_H
#define ANDROIDEMULATORVIEW_H

#include "androidemulator.h"

#include <QElapsedTimer>
#include <QJSValue>
#include <QPointF>
#include <QQuickItem>
#include <QSize>
#include <QString>
#include <QTimer>

#include <map>
#include <memory>

/// The screen of the Android emulator that runs AVD `avd`, live, as an item
/// of the scene: drawn fitted in the item, centred, keeping its proportions,
/// with rounded corners (`cornerRadius`). A press, a drag and a release on
/// it are a finger on the device's screen, and the keys typed while it has
/// the focus go to the device's keyboard.
///
/// It finds the emulator by its discovery file, so it shows one started
/// anywhere, with its gRPC API on: by AndroidEmulators::boot(), or from a
/// shell with -grpc. It starts and stops none: AndroidEmulators does.
///
/// A separate class from SimulatorView, which shows a simulated Apple
/// device: the two share no code below the scene graph, as the emulator is
/// driven over gRPC and its frames come through a file it writes, where a
/// simulated device is driven through Apple's private frameworks and its
/// frames come as IOSurfaces.
class AndroidEmulatorView : public QQuickItem
{
    Q_OBJECT
    Q_PROPERTY(QString avd READ avd WRITE setAvd NOTIFY avdChanged)
    Q_PROPERTY(Status status READ status NOTIFY statusChanged)
    /// What the status means, in a sentence; empty while Live.
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusChanged)
    /// The screen's size in pixels as it is seen, turned with the device;
    /// empty while there is no frame.
    Q_PROPERTY(QSize screenSize READ screenSize NOTIFY screenSizeChanged)
    /// How the device is held, which its frames are turned to already.
    Q_PROPERTY(Orientation orientation READ orientation NOTIFY screenSizeChanged)
    /// The AVD has a keyboard (hw.keyboard): without one the device takes
    /// no key, so typing does nothing (noKeyboard()), and the buttons go
    /// through adb.
    Q_PROPERTY(bool keyboard READ keyboard NOTIFY keyboardChanged)
    /// The radius of the screen's corners as drawn, in the item's units.
    Q_PROPERTY(qreal cornerRadius READ cornerRadius WRITE setCornerRadius NOTIFY cornerRadiusChanged)
    /// Whether the screen is followed while the item is visible: false
    /// stops the frames, keeping the last one, as for a minimised window,
    /// unless an AI tool uses the device (follow()).
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)

public:
    enum Status {
        NoSdk,        ///< no emulator runs the AVD, and the Android SDK is not found either
        NotRunning,   ///< no emulator runs the AVD, or `avd` is empty
        Connecting,   ///< an emulator runs it: connecting, waiting for it to boot, or for its screen
        Live,         ///< the screen is shown and takes touches and keys
        Failed        ///< the emulator runs it, but cannot be shown: see statusMessage
    };
    Q_ENUM(Status)

    /// As the emulator's Rotation.SkinRotation, in its order, and as
    /// SimulatorView's Orientation.
    enum Orientation {
        Portrait,             ///< upright
        LandscapeLeft,        ///< turned a quarter to the left: its top on the left
        PortraitUpsideDown,   ///< turned half round
        LandscapeRight        ///< turned a quarter to the right: its top on the right
    };
    Q_ENUM(Orientation)

    /// The device's buttons, for pressButton(): the navigation buttons,
    /// then the power button and the volume buttons.
    enum Button { Back, Home, Recents, Power, VolumeUp, VolumeDown };
    Q_ENUM(Button)

    /// The keys pressKey() presses, as SimulatorView's.
    enum Key { ReturnKey, TabKey, EscapeKey, BackspaceKey, DeleteKey, UpKey, DownKey, LeftKey, RightKey };
    Q_ENUM(Key)

    /// The most times pressKey() presses a key, and the longest swipe(),
    /// as SimulatorView's.
    static constexpr int MaxKeyTimes = 100;
    static constexpr int MaxGestureMs = 5000;

    /// How long follow() has a device that is not shown followed: after an
    /// AI tool used it, as long as a web page one used is left to run
    /// (nativewebview.mm, FreeAfterActionMs), so that a series of steps
    /// finds it followed; after one only asked how it is, past FollowWaitMs,
    /// so that several items asked at once are all current as the last is.
    static constexpr int FollowAfterUseMs = 30000;
    static constexpr int FollowAfterLookMs = 5000;
    /// How long follow() waits for a frame at most: the first comes in 20 to
    /// 160 ms (measured), and a tool's call, of 10 seconds by default, also
    /// has a swipe of MaxGestureMs to make.
    static constexpr int FollowWaitMs = 4000;

    explicit AndroidEmulatorView(QQuickItem *parent = nullptr);
    ~AndroidEmulatorView() override;

    QString avd() const { return m_avd; }
    void setAvd(const QString &avd);
    Status status() const { return m_status; }
    QString statusMessage() const { return m_statusMessage; }
    QSize screenSize() const { return m_screenSize; }
    Orientation orientation() const { return m_orientation; }
    bool keyboard() const { return m_keyboard; }
    qreal cornerRadius() const { return m_cornerRadius; }
    void setCornerRadius(qreal radius);
    bool active() const { return m_active; }
    void setActive(bool active);

    /// For an AI tool, before it reads the device's state or does anything
    /// here: has the device followed from now on, though the item is not
    /// shown, for FollowAfterUseMs, or without `use`, as for a list of the
    /// devices, for FollowAfterLookMs. `callback` is called once, when what
    /// the item says of the device is so now: a frame has come since it is
    /// followed (isCurrent()), a screen asleep sending one too; or the
    /// status says why there is none, as that no emulator runs it, or that
    /// it boots. Else after FollowWaitMs, isCurrent() false.
    Q_INVOKABLE void follow(bool use, const QJSValue &callback);
    /// Whether the frame, screenSize and orientation are the device's now:
    /// false while it is not followed, and until a frame has come since.
    Q_INVOKABLE bool isCurrent() const { return m_current; }

    // What the pane's buttons and AI tools do (SplitPane's androidComponent),
    // as SimulatorView's of the same names: each `callback`, if given, is
    // called once with (ok, error) when the device has it or it failed;
    // never once the item is destroyed. Each fails while the screen is not
    // Live, and a touch, a turn and a screenshot also while not isCurrent().
    // A point is a pixel of the screen as it is seen (screenSize), from its
    // top left corner, turned with the device.

    /// Presses `button` and lets it go: the navigation buttons through the
    /// emulator's gRPC API, or through adb for a device without a keyboard,
    /// which takes no key through the API; the power and volume buttons
    /// through adb. Without `callback`, controlFailed() if it failed.
    Q_INVOKABLE void pressButton(Button button, const QJSValue &callback = QJSValue());
    /// Puts a finger on the screen at (x, y) and lifts it 50 ms later.
    Q_INVOKABLE void tap(qreal x, qreal y, const QJSValue &callback = QJSValue());
    /// Drags a finger from (fromX, fromY) to (toX, toY) over `durationMs`, at
    /// most MaxGestureMs; one that goes nowhere holds it there, a long press.
    /// Answered once the finger is lifted.
    Q_INVOKABLE void swipe(qreal fromX, qreal fromY, qreal toX, qreal toY, int durationMs = 300,
                           const QJSValue &callback = QJSValue());
    /// Turns the device a quarter to the left, as a hand would, as the
    /// emulator's own rotate buttons do; `orientation` follows. Answered
    /// once the frames come turned, or 3 seconds after the device took it.
    Q_INVOKABLE void rotateLeft(const QJSValue &callback = QJSValue());
    /// Turns the device a quarter to the right; as rotateLeft().
    Q_INVOKABLE void rotateRight(const QJSValue &callback = QJSValue());
    /// Types `text` into what has the device's keyboard focus: printable
    /// ASCII; "\n", "\r" and "\r\n" press Enter, "\t" Tab. Through the
    /// emulator's gRPC API, or for a device without a keyboard through
    /// Android's own input command (adb). Text with any other character
    /// (untypableAt()) fails, typing nothing.
    Q_INVOKABLE void typeText(const QString &text, const QJSValue &callback = QJSValue());
    /// Presses `key` `times` times, 1 to MaxKeyTimes, as typeText() types.
    Q_INVOKABLE void pressKey(Key key, int times = 1, const QJSValue &callback = QJSValue());
    /// The index in `text` of its first character typeText() cannot type,
    /// or -1 when it can type them all.
    Q_INVOKABLE int untypableAt(const QString &text) const;
    /// Saves the frame shown now as a PNG, as it is seen, in a folder of CRT
    /// Plus's own in the user's temp folder, as SimulatorView's does:
    /// `callback` is called with (ok, error, result), `result` a map of the
    /// file's path, its width and height in pixels, and pointWidth and
    /// pointHeight, which are the same: a point is a pixel.
    Q_INVOKABLE void saveScreenshot(const QJSValue &callback = QJSValue());
    /// Saves the frame shown now as a PNG on the Desktop, named after the
    /// AVD; `callback` as for saveScreenshot(), `result` the file's path.
    Q_INVOKABLE void saveScreenshotToDesktop(const QJSValue &callback = QJSValue());

signals:
    void avdChanged();
    void statusChanged();
    void screenSizeChanged();
    void keyboardChanged();
    void cornerRadiusChanged();
    void activeChanged();
    /// A key was typed for a device that has no keyboard (`keyboard` false).
    void noKeyboard();
    /// A key typed, a touch, or a button pressed without a callback, was
    /// not taken, as `error` says.
    void controlFailed(const QString &error);
    /// A touch, a key, a button or a turn was sent to the device.
    void inputSent();

protected:
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void mouseUngrabEvent() override;
    void keyPressEvent(QKeyEvent *event) override;

private:
    bool shown() const { return m_active && isVisible(); }
    bool following() const { return !m_avd.isEmpty() && (shown() || m_use.isActive()); }
    void followIfChanged();
    void redraw();
    bool settled() const;
    void answerFollows();
    void look();
    void connectTo(const RunningEmulator &emulator);
    void dropConnection();
    void takeStatus(bool ok, const AndroidEmulatorConnection::Status &status, const QString &error);
    void takeFrame();
    void clearPicture();
    void setState(Status status, const QString &message);
    QRectF screenRect() const;
    QPointF onPanel(QPointF position) const;
    QPointF seenOnPanel(QPointF point) const;
    void endTouch();
    void runOnDevice(quint64 id, const QString &command);
    void turn(int rotation, const QJSValue &callback);
    void startKeys(const QString &text, int key, int times, const QJSValue &callback);
    void writeFrame(quint64 id, const QString &path, bool sizes);
    void stepGesture();
    quint64 addRequest(const QJSValue &callback);
    void failRequest(quint64 id, const QString &error);
    void finishRequest(quint64 id, bool ok, const QString &error, const QVariantMap &result = {});
    void failAllRequests(const QString &error);

    QString m_avd;
    Status m_status = NotRunning;
    QString m_statusMessage;
    QSize m_screenSize;
    Orientation m_orientation = Portrait;
    bool m_keyboard = true;
    qreal m_cornerRadius = 0;
    bool m_active = true;

    QTimer m_look;                                         // looks for the emulator, and at it, while followed
    std::unique_ptr<AndroidEmulatorConnection> m_link;     // to the emulator found; null for none
    RunningEmulator m_emulator;                            // that emulator
    bool m_asking = false;                                 // a status request of m_link waits
    bool m_booted = false;                                 // m_link's emulator said it has booted
    int m_failures = 0;                                    // status requests failed in a row
    bool m_current = false;                                // a frame of m_link's has come since it is followed: isCurrent()
    QTimer m_use;                                          // runs while an AI tool uses the device: follow()
    std::map<quint64, QJSValue> m_follows;                 // the callbacks of follow() not called yet
    QSize m_panel;                                         // its screen upright, in pixels, once booted

    std::shared_ptr<AndroidFrameFile> m_file;   // the file the frame shown is in; null for none
    quint64 m_frameCount = 0;                   // counts the frames shown, so the node knows a new one
    bool m_touching = false;                    // a press put a finger on the screen, not lifted yet
    QPointF m_touchPoint;                       // where, in pixels of the panel upright

    // A swipe() or a tap() under way: its finger, in pixels of the panel
    // upright, moved each step of m_gestureTimer.
    struct Gesture
    {
        quint64 id = 0;
        QPointF from;
        QPointF to;
        int durationMs = 0;
        QElapsedTimer clock;
        std::shared_ptr<QString> error;    // the first input of it not taken; shared with their answers
    };
    std::unique_ptr<Gesture> m_gesture;
    QTimer m_gestureTimer;
    std::map<quint64, int> m_turns;             // rotateLeft() and rotateRight() waiting for their frames: the rotation each wants
    quint64 m_nextRequest = 0;
    std::map<quint64, QJSValue> m_requests;     // the callbacks waiting for their result
};

#endif // ANDROIDEMULATORVIEW_H
