// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef SIMULATORVIEW_H
#define SIMULATORVIEW_H

#include <QJSValue>
#include <QObject>
#include <QPointF>
#include <QSize>
#include <QSizeF>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include "touchscreenitem.h"

#include <array>
#include <map>
#include <memory>

Q_FORWARD_DECLARE_MUTABLE_CF_TYPE(IOSurface);

/// The live screen of a booted Simulator device, drawn in the Qt Quick scene
/// and touched with the mouse.
///
/// Set `udid` to a device's identifier, as `xcrun simctl list` shows it. The
/// view finds the device with the Xcode that xcode-select points to, follows
/// its state, and while it is booted draws its main display: the display's
/// IOSurface is wrapped as a Metal texture, with no copy, and fitted in the
/// item, centred, keeping its proportions; a device whose screen has rounded
/// corners is drawn with them, see-through outside. The window must draw with
/// Metal, Qt's default on macOS; otherwise `status` is Failed.
///
/// A foldable device has two main displays and uses one at a time: its cover
/// screen while it is folded, its inner screen while it is open. The view
/// draws the one in use (`displayId`), and changes to the other when the
/// device is folded or opened; `screenSize` and `pointSize` follow, and
/// touches and the device's controls go to the screen drawn. `foldable`
/// says the device has a hinge, `posture` how it is folded, and
/// setPosture() folds or opens it.
///
/// The view follows the screen only while it is visible and `active`: hidden,
/// or with `active` false, as for a minimised window, it stops the screen's
/// callbacks and keeps the last frame, and takes them up again when shown, or
/// while an AI tool uses the device (follow()).
///
/// The device is drawn as it is held (`orientation`): turned with it when it
/// is rotated, by rotateLeft() and rotateRight() or by any other tool, as
/// the person would see it. Of a foldable device, only the turns of
/// rotateLeft() and rotateRight() are seen, not Device Hub's, though its
/// inner screen is drawn as it shows when the view attaches to it.
/// `screenSize` and `pointSize` are the screen as it is seen, so they swap
/// when the device turns on its side. How it is held is as the screen in use
/// runs: a foldable device's inner screen runs across it, so the device held
/// upright as its cover screen runs is held on its side as the inner screen
/// runs.
///
/// A press inside the picture is a finger on the screen there, and with
/// Option held a pinch (TouchScreenItem).
/// tap() and swipe() touch the screen at points of the picture as it is
/// seen (`pointSize`, from its top left corner), for AI tools.
///
/// The device's own controls, pressButton(), rotateLeft(), rotateRight(),
/// shake(), openAppSwitcher() and setPosture(), go to the services that take
/// them inside the device, as the touches do; and so do typeText() and
/// pressKey(), on its hardware keyboard. saveScreenshot() writes the frame
/// shown as a file.
///
/// While the device is booted the view also follows which app is in front
/// on it (`frontApp`, `homeScreen`), shown or not: the device's apps are
/// processes of this Mac, and the one in front has the task role of
/// on-screen focal UI.
///
/// The screen and the touches go through Apple's private CoreSimulator and
/// SimulatorKit frameworks, found at run time. A new Xcode can change them:
/// what is then missing shows as status Failed, `statusMessage` naming it.
class SimulatorView : public TouchScreenItem
{
    Q_OBJECT
    Q_PROPERTY(QString udid READ udid WRITE setUdid NOTIFY udidChanged)
    Q_PROPERTY(Status status READ status NOTIFY statusChanged)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusChanged)
    Q_PROPERTY(QString deviceName READ deviceName NOTIFY deviceNameChanged)
    Q_PROPERTY(QSize screenSize READ screenSize NOTIFY screenSizeChanged)
    Q_PROPERTY(QSizeF pointSize READ pointSize NOTIFY pointSizeChanged)
    Q_PROPERTY(qreal topLeftRadius READ topLeftRadius NOTIFY cornerRadiiChanged)
    Q_PROPERTY(qreal topRightRadius READ topRightRadius NOTIFY cornerRadiiChanged)
    Q_PROPERTY(qreal bottomRightRadius READ bottomRightRadius NOTIFY cornerRadiiChanged)
    Q_PROPERTY(qreal bottomLeftRadius READ bottomLeftRadius NOTIFY cornerRadiiChanged)
    Q_PROPERTY(Orientation orientation READ orientation NOTIFY orientationChanged)
    Q_PROPERTY(int displayId READ displayId NOTIFY displayIdChanged)
    Q_PROPERTY(bool foldable READ foldable NOTIFY foldableChanged)
    Q_PROPERTY(Posture posture READ posture NOTIFY postureChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(QString frontApp READ frontApp NOTIFY frontAppChanged)
    Q_PROPERTY(bool homeScreen READ homeScreen NOTIFY frontAppChanged)

public:
    enum Status {
        NoXcode,      ///< Xcode is not installed or not selected, or its CoreSimulator does not load
                      ///< (SimulatorDevices::setup says which)
        NotFound,     ///< no device has `udid`, or `udid` is empty
        NotBooted,    ///< the device is shut down, booting or shutting down
        Connecting,   ///< looking for the device, or waiting for its screen
        Live,         ///< the screen is shown and takes touches
        Failed        ///< something the view needs is missing or failed: see statusMessage
    };
    Q_ENUM(Status)

    /// How the device is held, so how its picture is drawn. A device laid
    /// flat keeps the way it was held last.
    enum Orientation {
        Portrait,             ///< upright, as its own coordinates run
        LandscapeLeft,        ///< turned a quarter to the left: its top on the left
        PortraitUpsideDown,   ///< turned half round
        LandscapeRight        ///< turned a quarter to the right: its top on the right
    };
    Q_ENUM(Orientation)

    /// The device's buttons, for pressButton().
    enum Button {
        Home,
        Lock,         ///< the side button: locks the screen, and wakes it
        VolumeUp,
        VolumeDown
    };
    Q_ENUM(Button)

    /// How a device with a hinge is folded (`posture`), and the postures
    /// setPosture() sets: Folded, HalfOpen and Open.
    enum Posture {
        NoPosture,    ///< not known: no hinge, the screen is not live, or the device did not say which screen it uses
        Folded,       ///< it uses its cover screen
        Unfolded,     ///< it uses its inner screen, opened some other way: how far, the device does not say
        HalfOpen,     ///< it uses its inner screen, its hinge set to 90 degrees by setPosture()
        Open          ///< it uses its inner screen, its hinge set to 180 degrees by setPosture()
    };
    Q_ENUM(Posture)

    /// The keys pressKey() presses: those that type no character.
    enum Key {
        ReturnKey,
        TabKey,
        EscapeKey,
        BackspaceKey,   ///< deletes the character before the cursor
        DeleteKey,      ///< forward delete: the character after it
        UpKey,
        DownKey,
        LeftKey,
        RightKey
    };
    Q_ENUM(Key)

    /// How long follow() has a device that is not shown followed: after an
    /// AI tool used it, as long as a web page one used is left to run
    /// (nativewebview.mm, FreeAfterActionMs), so that a series of steps
    /// finds it followed; after one only asked how it is, past FollowWaitMs,
    /// so that several items asked at once are all current as the last is.
    static constexpr int FollowAfterUseMs = 30000;
    static constexpr int FollowAfterLookMs = 5000;
    /// How long follow() waits for the device at most: a tool's call, of 10
    /// seconds by default, also has a swipe of 5 seconds to make.
    static constexpr int FollowWaitMs = 4000;

    explicit SimulatorView(QQuickItem *parent = nullptr);
    ~SimulatorView() override;

    QString udid() const { return m_udid; }
    void setUdid(const QString &udid);
    Status status() const { return m_status; }
    /// What `status` means in this case, in a sentence; empty while Live.
    QString statusMessage() const { return m_statusMessage; }
    /// The device's name while it exists.
    QString deviceName() const { return m_deviceName; }
    /// The main display as it is seen (`orientation`), in pixels, while
    /// Live; empty otherwise.
    QSize screenSize() const override { return m_screenSize; }
    /// The main display as it is seen, in the device's points, while Live;
    /// empty otherwise.
    QSizeF pointSize() const { return m_pointSize; }
    /// The radii of the main display's rounded corners as it is seen, in
    /// pixels, as `screenSize`: the picture is see-through outside them.
    /// Each corner may have its own. They are the device type's, the ones
    /// its screen is masked with, while Live; 0 otherwise, for a screen drawn
    /// without its corners, and when Xcode does not say.
    qreal topLeftRadius() const { return m_cornerRadii[0]; }
    qreal topRightRadius() const { return m_cornerRadii[1]; }
    qreal bottomRightRadius() const { return m_cornerRadii[2]; }
    qreal bottomLeftRadius() const { return m_cornerRadii[3]; }
    /// How the device is held, as the screen in use runs; Portrait until it
    /// is known.
    Orientation orientation() const { return m_orientation; }
    /// Of a device with more than one main display, as a foldable device,
    /// the screen ID of the one drawn, which `xcrun simctl io <udid>
    /// screenshot --display=<id>` takes, while Live; 0 otherwise, and for a
    /// device with one.
    int displayId() const { return m_displayId; }
    /// Whether the device has a hinge, as a foldable device does: it has more
    /// than one main display. Known once its screen was first live, and kept
    /// for the device while it is not.
    bool foldable() const { return m_foldable; }
    /// How a device with a hinge is folded, while Live. Folded or not is the
    /// device's own word: the screen it uses. How far it is open, it does not
    /// say: HalfOpen and Open are the angle setPosture() last set, kept until
    /// the device is seen folded, and Unfolded when none was set since.
    Posture posture() const { return m_posture; }
    /// Whether the screen may be followed while the view is visible; true by default.
    bool active() const { return m_active; }
    void setActive(bool active);

    /// For an AI tool, before it reads the device's state or does anything
    /// here: has the screen followed from now on, though the item is not
    /// shown, for FollowAfterUseMs, or without `use`, as for a list of the
    /// devices, for FollowAfterLookMs. `callback` is called once, from the
    /// event loop, when what the item says of the device is so now: it has
    /// been looked at since the call, and with `use`, a screen that is not up
    /// yet, as just after a boot, has come up. Else after FollowWaitMs, and
    /// isCurrent() is false if the device was not looked at by then. Never
    /// once the item is destroyed.
    Q_INVOKABLE void follow(bool use, const QJSValue &callback);
    /// Whether the status, the frame and what else the item says of the
    /// device's screen are the device's now: false while it is not followed,
    /// and until it has been looked at since.
    Q_INVOKABLE bool isCurrent() const { return !m_session || (m_followed && m_looked >= m_followedSince); }

    /// While the device is booted, the name of the app in front on it, as
    /// its home screen names it; two side by side, both, ", " between.
    /// Empty while none is, while that is not known, and while the device
    /// is not booted.
    QString frontApp() const { return m_frontApp; }
    /// Whether the device is booted, its screen in use and no app in front
    /// on it, as while its home screen shows.
    bool homeScreen() const { return m_homeScreen; }

    /// Looks for the device again from the start, as if `udid` was just set:
    /// after NoXcode, which looks no further by itself.
    Q_INVOKABLE void lookAgain() { restart(); }

    /// Puts a finger on the screen at (x, y), in points of the screen as it
    /// is seen (`pointSize`), and lifts it 50 ms later. `callback`, if
    /// given, is called once with (ok, error) when the device has the touch
    /// or it failed, as while not isCurrent(); never once the item is
    /// destroyed.
    Q_INVOKABLE void tap(qreal x, qreal y, const QJSValue &callback = QJSValue());
    /// Drags a finger from (fromX, fromY) to (toX, toY), in points as for
    /// tap(), over `durationMs`, at most 5 seconds. `callback` as for tap().
    Q_INVOKABLE void swipe(qreal fromX, qreal fromY, qreal toX, qreal toY, int durationMs = 300,
                           const QJSValue &callback = QJSValue());
    /// Presses `button` and lets it go 100 ms later. `callback` as for tap(),
    /// once the device has the press.
    Q_INVOKABLE void pressButton(Button button, const QJSValue &callback = QJSValue());
    /// Turns the device a quarter to the left, as a hand would; `orientation`
    /// follows. `callback` as for tap(), once the device has turned.
    Q_INVOKABLE void rotateLeft(const QJSValue &callback = QJSValue());
    /// Turns the device a quarter to the right; as rotateLeft().
    Q_INVOKABLE void rotateRight(const QJSValue &callback = QJSValue());
    /// Shakes the device. `callback` as for tap().
    Q_INVOKABLE void shake(const QJSValue &callback = QJSValue());
    /// Shows the app switcher: a finger swipes up from the bottom edge of
    /// what the screen shows, however that is turned, and holds there, for
    /// about 1.3 seconds. `callback` as for tap().
    Q_INVOKABLE void openAppSwitcher(const QJSValue &callback = QJSValue());
    /// Folds or opens a device with a hinge: its hinge set to 0 degrees for
    /// Folded, 90 for HalfOpen or 180 for Open; any other posture fails, as
    /// does a device without a hinge. The view then draws the screen the
    /// device uses. `callback` as for tap(), once the device has the angle.
    Q_INVOKABLE void setPosture(Posture posture, const QJSValue &callback = QJSValue());
    /// Types `text` on the device's hardware keyboard, into what has its
    /// keyboard focus: a key at a time as a U.S. keyboard types it, Shift
    /// held for capitals and the shifted symbols; "\n", "\r" and "\r\n" press
    /// Return, and "\t" Tab. Text with a character no key of that keyboard
    /// types (untypableAt()) fails, typing nothing. `callback` as for tap(),
    /// once the device has every key.
    Q_INVOKABLE void typeText(const QString &text, const QJSValue &callback = QJSValue());
    /// Presses `key` `times` times, 1 to 100, as typeText() types.
    Q_INVOKABLE void pressKey(Key key, int times = 1, const QJSValue &callback = QJSValue());
    /// The index in `text` of its first character typeText() cannot type,
    /// or -1 when it can type them all.
    Q_INVOKABLE int untypableAt(const QString &text) const;
    /// Saves the frame shown now as a PNG, turned as the view draws it, in a
    /// folder of CRT Plus's own in the user's temp folder. `callback`, if
    /// given, is called once with (ok, error, result), `result` a map of the
    /// file's path, its width and height in pixels, and pointWidth and
    /// pointHeight, `pointSize` as the frame was taken; never once the item
    /// is destroyed. Fails while not isCurrent().
    Q_INVOKABLE void saveScreenshot(const QJSValue &callback = QJSValue());

signals:
    void udidChanged();
    void statusChanged();
    void deviceNameChanged();
    void screenSizeChanged();
    void pointSizeChanged();
    void cornerRadiiChanged();
    void orientationChanged();
    void displayIdChanged();
    void foldableChanged();
    void postureChanged();
    void activeChanged();
    void frontAppChanged();
    /// A touch or a control was sent to the device: a press on the picture,
    /// tap(), swipe(), pressButton(), rotateLeft(), rotateRight(), shake(),
    /// openAppSwitcher(), setPosture(), typeText() or pressKey(). Emitted as
    /// it is sent, before its result; not for one refused first, as while the
    /// screen is not Live.
    void inputSent();

protected:
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;
    bool takesTouches() const override { return m_status == Live; }
    QPointF onDevice(QPointF seen) const override;
    void sendTouch(TouchPhase phase, QPointF finger, SecondFinger second) override;
    void expectTouch() override;

private:
    struct Session;
    // What pressButton(), rotateLeft() and the others ask of the device.
    enum class Control {
        Home, Lock, VolumeUp, VolumeDown, RotateLeft, RotateRight, Shake, AppSwitcher,
        Fold, HalfOpen, Open   // setPosture()
    };

    void restart();
    void stopSession();
    bool shown() const { return m_active && isVisible(); }
    bool following() const { return shown() || m_use.isActive(); }
    void followIfChanged();
    void redraw();
    void answerFollows();
    void pull(quint64 generation);
    void takeState(Status status, const QString &message, const QString &deviceName, const QSize &screenSize,
                   const QSizeF &pointSize, const std::array<qreal, 4> &cornerRadii, Orientation orientation,
                   int displayId, bool foldable, Posture posture, IOSurfaceRef surface, bool masked,
                   const QString &frontApp, bool homeScreen);
    quint64 addRequest(const QJSValue &callback);
    void failRequest(quint64 id, const QString &error);
    void startGesture(QPointF from, QPointF to, int durationMs, bool isTap, const QJSValue &callback);
    void startControl(Control control, const QJSValue &callback);
    void startKeys(const QString &text, int key, int times, const QJSValue &callback);
    void finishRequest(quint64 id, bool ok, const QString &error, const QVariantMap &result = {});

    QString m_udid;
    Status m_status = NotFound;
    QString m_statusMessage;
    QString m_deviceName;
    QSize m_screenSize;                   // as seen: turned with the device
    QSizeF m_pointSize;                   // likewise
    std::array<qreal, 4> m_cornerRadii{};   // likewise: top left, top right, bottom right, bottom left
    Orientation m_orientation = Portrait;   // also how the picture is turned
    int m_displayId = 0;
    bool m_foldable = false;
    Posture m_posture = NoPosture;
    QString m_frontApp;
    bool m_homeScreen = false;

    std::shared_ptr<Session> m_session;   // the device `udid` names; null when there is none to look for
    quint64 m_generation = 0;             // counts sessions, so a late message from an old one is known
    IOSurfaceRef m_surface = nullptr;     // the main display's surface while Live; retained
    bool m_surfaceMasked = false;         // m_surface has the screen's corners, see-through outside them
    bool m_active = true;
    bool m_followed = false;              // following() as the session was last told
    quint64 m_followedSince = 0;          // the request it was told with
    quint64 m_looked = 0;                 // the last request the session has looked at the device for
    QTimer m_use;                         // runs while an AI tool uses the device: follow()
    struct Follow {
        bool use;
        QJSValue callback;
    };
    std::map<quint64, Follow> m_follows;   // follow()'s callbacks not called yet, by request
    quint64 m_nextRequest = 0;
    std::map<quint64, QJSValue> m_requests;   // tap(), swipe(), the controls' and the others' callbacks waiting for their result
};

/// The simulated devices of the Xcode that xcode-select points to, for the
/// app's menus, with what can be done to one by Apple's `xcrun simctl`.
///
/// Nothing is looked up until refresh() is called. Every call returns at once:
/// the work runs on a background queue, and its result comes as a signal.
class SimulatorDevices : public QObject
{
    Q_OBJECT
    /// The devices available, as found by the last refresh(), each a map:
    /// udid, name, os (the runtime's name, as "… 27.0"), booted (bool),
    /// booting (bool), handheld (bool, for the product family the system
    /// numbers 1), and model (the device type's identifier, the same for every
    /// device of a model; empty when Xcode does not say). Sorted by os, then
    /// name.
    Q_PROPERTY(QVariantList devices READ devices NOTIFY devicesChanged)
    /// Why the last refresh() found none, in a sentence; empty when it worked.
    Q_PROPERTY(QString error READ error NOTIFY devicesChanged)
    /// What the person has to set up on this Mac before there is a device, as
    /// the last refresh() found it; empty when there is one, or when
    /// something else failed. `problem`: "noXcode", none is installed;
    /// "xcodeNotSelected", one is, but xcode-select does not point to it;
    /// "xcodeNotSetUp", its CoreSimulator does not load, which opening Xcode
    /// once installs; "noRuntime", Xcode has no system to run a device on;
    /// or "noDevice", it has one, but no device. `noTools` (bool) for the
    /// first three, which leave a device no way to be shown: NoXcode.
    /// `xcode`, but for "noXcode", the path of that Xcode; and `deviceHub`,
    /// of the Device Hub in it, when it has one.
    Q_PROPERTY(QVariantMap setup READ setup NOTIFY devicesChanged)
    /// A refresh() has ended since the app started.
    Q_PROPERTY(bool loaded READ loaded NOTIFY devicesChanged)

public:
    explicit SimulatorDevices(QObject *parent = nullptr);
    ~SimulatorDevices() override;

    QVariantList devices() const { return m_devices; }
    QString error() const { return m_error; }
    QVariantMap setup() const { return m_setup; }
    bool loaded() const { return m_loaded; }

    /// Opens the Xcode at `path` (setup's `xcode`) at its Settings >
    /// Components, where the systems to simulate are downloaded. For an
    /// Xcode with Device Hub, which opens it by the same link ("Add
    /// Platforms in Xcode"): the one before, 26, does not know it (both read
    /// from their code).
    Q_INVOKABLE void openXcodeComponents(const QString &path);
    /// The version of the CoreSimulator installed now, when it is not the one
    /// this process loaded, as after an Xcode update: the one loaded stays
    /// until the app quits, and cannot talk to the new one's service
    /// (measured, 27.2 to 27.3: every simulator pane failed until a
    /// relaunch). "" when they are the same, or none is loaded.
    Q_INVOKABLE QString replacedBy() const;
    /// Looks the devices up again; devicesChanged() when done. Calls made while
    /// one runs are answered by one more lookup after it.
    Q_INVOKABLE void refresh();
    /// Boots device `udid`; bootFinished() when it is booted, was already, or
    /// could not be.
    Q_INVOKABLE void boot(const QString &udid);
    /// Shuts device `udid` down, waiting for a boot that runs to end first;
    /// shutdownFinished() when it is shut down, was already, or could not be.
    Q_INVOKABLE void shutdown(const QString &udid);
    /// Saves a picture of device `udid`'s screen on the Desktop, named after
    /// `deviceName`; screenshotFinished() with the file's path, or why not.
    /// `display` is the screen ID of the screen to take, which a device with
    /// more than one main display needs (SimulatorView::displayId); 0 for
    /// the only one.
    Q_INVOKABLE void screenshot(const QString &udid, const QString &deviceName, int display = 0);
    /// Gives booted device `udid` the appearance `appearance`, "dark" or
    /// "light", unless it has it already; appearanceFinished() when it has
    /// it, or why it could not. Calls run one after another, in the order
    /// made, so a device ends with the appearance asked for last.
    Q_INVOKABLE void setAppearance(const QString &udid, const QString &appearance);
    /// Looks up which of the Mac's audio inputs device `udid` hears, for its
    /// microphone, and the inputs it can be given; audioInputFinished() with
    /// them, or why not. Booted or not. Returns the request's number, which
    /// the signal gives back.
    Q_INVOKABLE int lookUpAudioInput(const QString &udid);
    /// Has device `udid` hear the Mac's audio input `input`, by a uid
    /// lookUpAudioInput() gave, or the Mac's default input when "", whichever
    /// that is at the time. The Mac's own default input is left as it is.
    /// The device keeps it, booted or not, until it is set again;
    /// audioInputFinished() once it has it, or why not. Lookups and sets run
    /// one after another, in the order made, so a device ends with the input
    /// asked for last. Returns the request's number.
    Q_INVOKABLE int setAudioInput(const QString &udid, const QString &input);

signals:
    void devicesChanged();
    void bootFinished(const QString &udid, bool ok, const QString &error);
    void shutdownFinished(const QString &udid, bool ok, const QString &error);
    void screenshotFinished(const QString &udid, bool ok, const QString &pathOrError);
    void appearanceFinished(const QString &udid, const QString &appearance, bool ok, const QString &error);
    /// lookUpAudioInput()'s or setAudioInput()'s answer to request `request`.
    /// `state`, empty when the device's audio could not be read: input, the
    /// uid of the Mac's input the device hears, "" for the Mac's default
    /// input; and inputs, the Mac's audio inputs by name, each a map: uid,
    /// name, and macDefault (bool, the Mac's default input now).
    void audioInputFinished(int request, const QString &udid, bool ok, const QString &error,
                            const QVariantMap &state);

private:
    struct Link;

    void takeDevices(const QVariantList &devices, const QString &error, const QVariantMap &setup);
    int startAudioInput(const QString &udid, bool set, const QString &input);

    std::shared_ptr<Link> m_link;   // what background work posts its results through
    QVariantList m_devices;
    QString m_error;
    QVariantMap m_setup;
    bool m_loaded = false;
    bool m_refreshing = false;
    bool m_refreshAgain = false;
    int m_lastAudioRequest = 0;
};

#endif // SIMULATORVIEW_H
