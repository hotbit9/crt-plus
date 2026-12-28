// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef ANDROIDEMULATOR_H
#define ANDROIDEMULATOR_H

#include <QByteArray>
#include <QElapsedTimer>
#include <QHash>
#include <QList>
#include <QObject>
#include <QPointF>
#include <QSize>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <deque>
#include <functional>
#include <memory>
#include <optional>

class QGrpcServerStream;
namespace android::emulation::control::EmulatorController {
class Client;
}

// The Android emulator, driven through its gRPC API (EmulatorController,
// androidgrpc/emulator_controller.proto) with Qt GRPC, on the GUI thread:
// Qt GRPC's calls answer through the event loop, never within the call.
//
// What is known of a running emulator is in its discovery file, which it
// writes while it runs and removes as it ends (RunningEmulator).

/// The Android SDK the emulator is run from: $ANDROID_HOME, else
/// $ANDROID_SDK_ROOT, else ~/Library/Android/sdk, the first that has the
/// emulator. A Mac app started from the Finder or the Dock has no shell's
/// environment, so the last is the one found there.
struct AndroidSdk
{
    QString root;       // empty when none was found
    QString emulator;   // the emulator program, root/emulator/emulator
    QString error;      // why none was found, in a sentence
    QString lacking;    // with none found, the first of them that is an SDK, but without the emulator; empty for none
    QStringList tried;  // the folders looked in, the one found last
    static AndroidSdk find();
    /// Its adb, root/platform-tools/adb; empty when it has none.
    QString adb() const;
};

/// Runs `command`, a command line of Android's own shell, on the emulator
/// whose console port is `consolePort` (adb's emulator-<port>), through the
/// SDK's adb, as `adb -s emulator-<port> shell <command>`. `done` is called
/// once, from the event loop, with why it failed, empty when it did not;
/// never once `context` is gone.
void runAndroidShell(QObject *context, int consolePort, const QString &command,
                     std::function<void(const QString &error)> done);

/// An emulator that runs now, as its discovery file says.
struct RunningEmulator
{
    qint64 pid = 0;           // 0 for none
    QString avd;              // the AVD it runs
    int grpcPort = 0;         // 0 when its gRPC API is not on (no -grpc, nor Android Studio's)
    int consolePort = 0;      // port.serial: adb calls it emulator-<consolePort>
    QByteArray token;         // grpc.token, which -grpc-use-token makes every call need; empty for none
    bool needsJwt = false;    // started with -grpc-use-jwt, as Android Studio does: calls need a signed JWT
    QString folder;           // avd.dir: the AVD's folder, its config.ini in it
    QStringList arguments;    // cmdline, unquoted: the emulator's program, then the options it was started with
    bool valid() const { return pid > 0; }
    /// Whether its process still runs.
    bool runs() const;

    /// Every emulator running now, of this user.
    static QList<RunningEmulator> all();
    /// The emulator running `avd` now; none (not valid()) when there is none.
    static RunningEmulator find(const QString &avd);
    /// The folder the discovery files are in (~/Library/Caches/TemporaryItems/avd/running).
    static QString discoveryFolder();
    /// The folder of AVD `avd`, running or not: the one its emulator says,
    /// else the one its <name>.ini in the AVD home points to; empty when
    /// neither has it.
    static QString avdFolder(const QString &avd);
};

/// The file an emulator writes its screen's frames to, mapped into this
/// process: the MMAP transport of streamScreenshot. Made in the discovery
/// folder, which only this user can open, as the emulator takes such a file
/// only in it or in /private/tmp (measured, emulator 37.3). Unmapped and
/// removed as the last holder lets go: the scene graph holds it while the
/// GPU may still read it.
class AndroidFrameFile
{
public:
    /// A file of at least `bytes`, filled with zeros; null with `error` set
    /// when it cannot be made.
    static std::shared_ptr<AndroidFrameFile> create(qsizetype bytes, QString &error);
    ~AndroidFrameFile();

    const uchar *data() const { return m_data; }
    /// The length mapped, `bytes` rounded up to whole pages, so that Metal
    /// can wrap it as a buffer without copying it.
    qsizetype length() const { return m_length; }
    /// The file:/// URL the emulator is given.
    QString url() const;

private:
    AndroidFrameFile() = default;
    QString m_path;
    uchar *m_data = nullptr;
    qsizetype m_length = 0;
};

/// One link to a running emulator's gRPC API: its status, its screen's
/// frames, and touches, keys and shutdown sent to it. Every call answers
/// through the event loop; nothing is answered once the object is gone.
class AndroidEmulatorConnection : public QObject
{
    Q_OBJECT

public:
    /// The emulator's state, as getStatus() answers it.
    struct Status
    {
        bool booted = false;
        QSize panel;            // hw.lcd.width by hw.lcd.height: the screen upright, in pixels
        bool keyboard = true;   // hw.keyboard: an AVD without one takes no key at all (sendKey)
    };
    /// The last frame's, as the stream told of it: its size as seen and
    /// how the device is held, which the frame is already turned to.
    struct Frame
    {
        QSize size;         // empty while the display is off
        int rotation = 0;   // Rotation.SkinRotation: 0 upright, 1 top on the left, 2 upside down, 3 top on the right
        quint32 seq = 0;
    };
    /// What a finger does, for touch().
    enum class TouchPhase { Down, Move, Up };
    /// Called once the emulator has answered an input it was given with:
    /// `error` empty when it took it. Never once the object is gone.
    using Sent = std::function<void(const QString &error)>;

    /// To the emulator whose gRPC API listens on `port` on this computer;
    /// `token`, when not empty, sent with every call (-grpc-use-token).
    AndroidEmulatorConnection(int port, const QByteArray &token, QObject *parent = nullptr);
    ~AndroidEmulatorConnection() override;

    int port() const { return m_port; }

    /// Asks for the emulator's state: statusReceived().
    void requestStatus();
    /// Follows the screen, whose panel is `panel` upright: a frame file of
    /// that size is made, frameArrived() as each frame is written to it.
    /// Ends, as the emulator does, with framesEnded().
    void startFrames(QSize panel);
    void stopFrames();
    bool following() const { return m_stream != nullptr; }
    /// The file the frames are written to while following; null otherwise.
    std::shared_ptr<AndroidFrameFile> frameFile() const { return m_frameFile; }
    Frame frame() const { return m_frame; }

    /// Puts a finger on the screen, moves it or lifts it, at `point`, in
    /// pixels of the panel upright (`Status::panel`), as the API takes them.
    /// Sent in order, one at a time, each once the last was taken; a move
    /// still waiting is replaced by the next one, unless either has `sent`.
    /// Without `sent`, inputFailed() says if it was not taken; so for the
    /// others. With `second`, of a pinch's two fingers, the other there, both
    /// put down, moved and lifted at once; they are none of the one finger's
    /// (sendNext()), which may touch meanwhile.
    void touch(TouchPhase phase, QPointF point, Sent sent = {}, std::optional<QPointF> second = {});
    /// Presses key `key` and lets it go: a W3C key name ("GoHome", "GoBack",
    /// "AppSwitch", "Enter", "Backspace", ...) or one printable ASCII
    /// character. In order with the touches, and a few milliseconds after
    /// the keys before it (sendNext()). Dropped, the system keys too,
    /// by a device without a keyboard (measured, emulator 37.3 and API 35:
    /// its guest has no keyboard to take them).
    void pressKey(const QString &key, Sent sent = {});
    /// Types `text`, printable ASCII, "\n" and "\t": the emulator drops
    /// any other character, and all of them on a device without a keyboard
    /// (Status::keyboard false, measured). In order with the touches, a
    /// character a call, paced as pressKey()'s keys are, which the device
    /// would lose sent faster; `sent` answered once for all of them.
    void typeText(const QString &text, Sent sent = {});
    /// Turns the device to `rotation`, as Frame::rotation counts it, as
    /// the emulator's own rotate buttons do: its frames turn with it. In
    /// order with the touches.
    void rotate(int rotation, Sent sent = {});
    /// Shuts the emulator down, gracefully; shutdownSent() once it took
    /// the request or could not. The emulator may end before it answers.
    void shutDown();
    /// Whether a touch, a key or a turn is on its way or waits to be sent.
    bool sending() const { return m_sending || !m_inputs.empty(); }
    /// Lets go of the emulator, and deletes the object once the touches
    /// waiting are sent, or two seconds later: a finger lifted last is not
    /// left on the screen. Nothing else waiting is sent.
    void finish();

signals:
    /// requestStatus()'s answer; `error` empty when `ok`.
    void statusReceived(bool ok, const AndroidEmulatorConnection::Status &status, const QString &error);
    void frameArrived();
    /// The frames stopped: the emulator ended, or the stream failed (`error`);
    /// not for stopFrames().
    void framesEnded(const QString &error);
    /// A touch or a key was not taken.
    void inputFailed(const QString &error);
    void shutdownSent(bool ok, const QString &error);

private:
    struct Input
    {
        enum Kind { Touch, Key, Text, Rotation } kind = Touch;
        TouchPhase phase = TouchPhase::Down;
        QPointF point;
        std::optional<QPointF> second;
        QString value;
        int rotation = 0;
        int tries = 0;   // how often a lift was not taken
        Sent sent;
    };
    void queue(Input input);
    void sendNext();
    void takeFrame();
    void restartFrames(QSize size);

    int m_port;
    std::unique_ptr<android::emulation::control::EmulatorController::Client> m_client;
    QGrpcServerStream *m_stream = nullptr;           // child; null while not following
    std::shared_ptr<AndroidFrameFile> m_frameFile;
    Frame m_frame;
    std::deque<Input> m_inputs;                      // waiting to be sent, in order
    bool m_sending = false;                          // one is on its way
    bool m_finishing = false;                        // finish() was called
};

/// The Android virtual devices (AVDs) of the SDK, for the app's menus, and
/// starting and shutting down their emulators. An emulator started here
/// runs on its own, with no window: its screen is shown by a pane
/// (AndroidEmulatorView). It keeps running after the app quits, as a
/// simulated device does, until shutdown() or another tool ends it.
class AndroidEmulators : public QObject
{
    Q_OBJECT
    /// The AVDs found by the last refresh(), each a map: name (the AVD's
    /// name, as `emulator -list-avds` gives it), running (bool: an
    /// emulator runs it now), starting (bool: a boot() of it runs) and shape
    /// (the width of its screen to its height, 0 when its config.ini does not
    /// say).
    /// Sorted by name.
    Q_PROPERTY(QVariantList devices READ devices NOTIFY devicesChanged)
    /// Why the last refresh() found none, in a sentence; empty when it found some.
    Q_PROPERTY(QString error READ error NOTIFY devicesChanged)
    /// What the person has to set up on this Mac before there is an AVD, as
    /// the last refresh() found it, as SimulatorDevices::setup has it; empty
    /// when there is one, or when something else failed. `problem`:
    /// "noStudio", no SDK is found, nor Android Studio; "noSdk", no SDK is
    /// found, but Android Studio is installed; "noEmulator", an SDK is, but
    /// without the emulator; or "noDevice", it has no AVD. `noTools` (bool)
    /// for the first three: AndroidEmulatorView::NoSdk. `studio`, the path of
    /// Android Studio, when it is installed; `looked`, where the SDK was
    /// looked for, the home folder written ~; and `sdkManager`, the path of
    /// that SDK's sdkmanager, when it has one.
    Q_PROPERTY(QVariantMap setup READ setup NOTIFY devicesChanged)
    /// A refresh() has ended since the app started.
    Q_PROPERTY(bool loaded READ loaded NOTIFY devicesChanged)

public:
    explicit AndroidEmulators(QObject *parent = nullptr);
    ~AndroidEmulators() override;

    QVariantList devices() const { return m_devices; }
    QString error() const { return m_error; }
    QVariantMap setup() const { return m_setup; }
    bool loaded() const { return m_loaded; }

    /// Looks the AVDs up again; devicesChanged() when done. Calls made while
    /// one runs are answered by one more lookup after it.
    Q_INVOKABLE void refresh();
    /// Starts AVD `avd`'s emulator, with no window and its gRPC API on a
    /// free port, its calls needing the token it writes in its discovery
    /// file; bootFinished() once it has booted, was running already, or
    /// could not start or boot within bootTimeoutMs.
    Q_INVOKABLE void boot(const QString &avd);
    /// Shuts AVD `avd`'s emulator down; shutdownFinished() once it has
    /// ended, was not running, or could not be shut down.
    Q_INVOKABLE void shutdown(const QString &avd);
    /// Whether a boot() of `avd` runs.
    Q_INVOKABLE bool isStarting(const QString &avd) const { return m_boots.contains(avd); }
    /// Whether an emulator runs `avd` now, as the discovery files say: read
    /// at the call, where `devices` is as the last refresh() found it.
    Q_INVOKABLE bool isRunning(const QString &avd) const { return RunningEmulator::find(avd).valid(); }
    /// The adb serial of the emulator that runs `avd` now, "emulator-" and
    /// its console port, as `adb devices` lists it; "" while none runs it.
    /// Read at the call, as isRunning().
    Q_INVOKABLE QString serialOf(const QString &avd) const;
    /// The options AVD `avd`'s emulator is started with by the next boot()
    /// here, over the AVD's own config.ini, as an AI tool sets them
    /// (DeviceControl::performance): cores, memory_mb, gpu, boot ("cold"
    /// skips the quick-boot snapshot) and save_snapshot (false: none saved
    /// as it shuts down). A key not set leaves the emulator's default. Kept
    /// for the app's session alone; an empty map drops them. One already
    /// running keeps what it was started with until it boots again.
    Q_INVOKABLE void setBootOptions(const QString &avd, const QVariantMap &options);
    Q_INVOKABLE QVariantMap bootOptions(const QString &avd) const { return m_bootOptions.value(avd); }
    /// `options` (setBootOptions) as the emulator's own command-line options.
    static QStringList bootArguments(const QVariantMap &options);

    /// Gives the device of AVD `avd`, whose emulator runs and has booted,
    /// the appearance `appearance`, "dark" or "light", through adb (`cmd
    /// uimode night`); appearanceFinished() once it has it, or why it could
    /// not. Calls run one after another, in the order made, so a device ends
    /// with the appearance asked for last.
    Q_INVOKABLE void setAppearance(const QString &avd, const QString &appearance);

    static constexpr int BootTimeoutMs = 180000;

signals:
    void devicesChanged();
    void bootFinished(const QString &avd, bool ok, const QString &error);
    void shutdownFinished(const QString &avd, bool ok, const QString &error);
    void appearanceFinished(const QString &avd, const QString &appearance, bool ok, const QString &error);

private:
    struct Boot;
    struct Shutdown;
    void nextAppearance();
    void watch();
    void finishBoot(const QString &avd, bool ok, const QString &error);
    void finishShutdown(const QString &avd, bool ok, const QString &error);
    void takeList(const QStringList &names, const QString &error);
    QVariantList withState(const QStringList &names) const;

    QStringList m_names;               // the AVDs, as the last refresh() found them
    QVariantList m_devices;
    QString m_error;
    QVariantMap m_setup;
    bool m_loaded = false;
    bool m_refreshing = false;
    bool m_refreshAgain = false;
    QHash<QString, std::shared_ptr<Boot>> m_boots;
    QHash<QString, std::shared_ptr<Shutdown>> m_shutdowns;
    QTimer m_watch;                    // while a boot or a shutdown runs
    std::deque<std::pair<QString, QString>> m_appearances;   // setAppearance() calls waiting: AVD and appearance
    bool m_settingAppearance = false;                        // the first of them runs
    QHash<QString, QVariantMap> m_bootOptions;               // setBootOptions(), by AVD
};

#endif // ANDROIDEMULATOR_H
