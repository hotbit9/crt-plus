// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

// Manual reference counting, as the rest of CRT Plus's .mm files.
//
// Nothing here links CoreSimulator or SimulatorKit, Apple's private
// frameworks behind the Simulator: both are opened at run time, and every
// class, method and function of theirs is looked up by name before it is
// used, so a new Xcode that drops one leaves the view with a status naming
// it rather than a crash.
//
// Threads. The GUI thread owns the item. A Session, one per `udid`, has three
// serial queues: `control` finds the device, reads its state, its
// orientation and the app in front twice a second and attaches to its
// screen; `frames` gets the screen's
// callbacks; `input` sends touches and the device's controls (buttons,
// rotation, shake). What they find goes into Session::published, under
// Session::lock, and the item is asked to pull it (Session::postLocked()).
// SimulatorDevices runs Apple's tools and lists the devices on a global
// queue, sets devices' appearance on a serial one, and posts what it found
// to the GUI thread through its Link.
// The render thread wraps the surface in a Metal texture in updatePaintNode,
// the GUI thread blocked meanwhile. The queues drain an autorelease pool
// after each block; on the GUI thread the item does no more than retain and
// release surfaces.

#include "simulatorview.h"
#include "simulatorturn.h"
#include "macapps.h"

#include <QCollator>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QHash>
#include <QCoreApplication>
#include <QImage>
#include <QJSEngine>
#include <QPointer>
#include <QTransform>
#include <QStandardPaths>
#include <QUuid>
#include <QVariantMap>
#include <QQuickWindow>
#include <QMatrix4x4>
#include <QSGNode>
#include <QSGRendererInterface>
#include <QSGSimpleTextureNode>
#include <QtQuick/qsgtexture_platform.h>

#include <algorithm>
#include <atomic>
#include <cerrno>
#include <cstring>
#include <initializer_list>
#include <mutex>
#include <optional>
#include <vector>

#include <dlfcn.h>
#include <fcntl.h>
#include <libproc.h>
#include <mach/mach.h>
#include <signal.h>
#include <spawn.h>
#include <sys/resource.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>

#import <AppKit/AppKit.h>
#import <CoreVideo/CVPixelBuffer.h>
#import <IOKit/IOCFSerialize.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <xpc/xpc.h>

extern char **environ;

namespace {

const char *const CoreSimulatorPath = "/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator";
// The CoreDevice services inside the device that take touches, presses of
// its buttons, and turns.
const char *const DigitizerService = "com.apple.coredevice.feature.remote.hid.digitizer";
const char *const ButtonService = "com.apple.coredevice.feature.remote.hid.button";
const char *const OrientationService = "com.apple.coredevice.feature.remote.devicecontrol.orientation";
// The CoreDevice service inside the device that takes its hardware
// keyboard's keys (measured with the probe: typed into a text field, the
// on-screen keyboard staying up).
const char *const KeyboardService = "com.apple.coredevice.feature.remote.hid.keyboard";
// The CoreDevice service inside the device that takes vendor-defined HID
// events, as a foldable device's hinge.
const char *const VendorDefinedService = "com.apple.coredevice.feature.remote.hid.vendordefined";
// The CoreDevice service inside the device that says which of its displays
// are in use. A foldable device has two main displays, its cover screen and
// its inner screen: it uses the cover screen while it is folded and the
// inner screen while it is open, and the other stays dark (measured).
const char *const DisplayInfoService = "com.apple.coredevice.feature.getdisplayinfo";
// The Darwin notification that shakes the device, for UIKit in it (measured:
// an app then offers to undo typing).
const char *const ShakeNotification = "com.apple.UIKit.SimulatorShake";
// The notify state in which backboardd keeps how the device is held.
const char *const OrientationState = "com.apple.backboardd.orientation";

// SimDevice -state (1 to 4 measured, CoreSimulator 1174.21).
const unsigned long long DeviceCreating = 0;
const unsigned long long DeviceShutdown = 1;
const unsigned long long DeviceBooting = 2;
const unsigned long long DeviceBooted = 3;
const unsigned long long DeviceShuttingDown = 4;
// The display class of a device's main display.
const unsigned short MainDisplayClass = 0;
// IndigoHIDMessageForMouseNSEvent's target for the touch screen.
const uint32_t DigitizerTarget = 0x32;

const int64_t PollIntervalMs = 500;
// How many polls go by before a device's launchd_sim not found is looked
// for again (followFrontApp).
const int LaunchdRetryPolls = 10;
// How long a touch that must be confirmed waits for the device.
const int64_t ConfirmTimeoutMs = 1000;
const int TapHoldMs = 50;
const int SwipeStepMs = 16;
const int MaxSwipeMs = 5000;
const int ButtonHoldMs = 100;
// How long a button press or a turn waits for the device: a service starts
// when it is first asked, which took 2.7 s just after a boot (measured).
const int64_t ServiceTimeoutMs = 5000;
// How long the control queue waits for the display info service, which
// answered in 1 to 20 ms (measured).
const int64_t DisplayInfoTimeoutMs = 500;
// The swipe that opens the app switcher, in points of what the screen shows:
// from 2 points above its bottom edge, 222 points up in half a second, held
// still 0.8 s, then lifted (measured on a screen of 402 by 874 points, held
// upright and on either side; quicker, with a shorter hold, it went home).
const qreal SwitcherStartPoints = 2;
const qreal SwitcherRisePoints = 222;
const int SwitcherMoveMs = 500;
const int SwitcherHoldMs = 800;

// The HID usages of the device's buttons, on the consumer page.
const uint64_t ConsumerPage = 0x0C;
const uint64_t HomeUsage = 0x40;
const uint64_t LockUsage = 0x30;
const uint64_t VolumeUpUsage = 0xE9;
const uint64_t VolumeDownUsage = 0xEA;

// The hardware keyboard's keys, by their usages on the keyboard page: each
// pressed, held KeyHoldMs and let go, KeyGapMs before the next, as the probe
// typed (measured). Shift, the left one, is held over a key that needs it.
const int KeyHoldMs = 40;
const int KeyGapMs = 40;
const int MaxKeyTimes = 100;
const uint8_t ShiftUsage = 0xE1;
const uint8_t ReturnUsage = 0x28;
const uint8_t TabUsage = 0x2B;

// The hinge of a foldable device, and how it is held: each a vendor-defined
// event on this page and usage, its data IOKit's binary serialization of the
// control's {provider, source, type, value}, as Device Hub sets them. The
// hinge slider's value is its angle in degrees: 60 degrees or more opens the
// device and 20 or less folds it (measured with the probe, 27.1). The
// orientation picker's is how the device is held (pickerName()).
const uint64_t HingePage = 0xFF61;
const uint64_t HingeUsage = 0x5B;
const int FoldedDegrees = 0;
const int HalfOpenDegrees = 90;
const int OpenDegrees = 180;

// The digitizer's edge: the side of the screen, in the device's own
// coordinates, that a system gesture comes in from (CoreDevice's
// DigitizerEdge, numbered by its cases' order). Bottom, left and right were
// measured; top is inferred.
enum class Edge : uint64_t { None = 0, Top = 1, Left = 2, Bottom = 3, Right = 4 };

// A key of the hardware keyboard, and whether Shift is held over it.
struct KeyStroke
{
    uint8_t usage;
    bool shift;
};

// The key that types `c` on a U.S. keyboard; false for a character none
// types. Return types a line break and Tab a tab. Which character a key types
// is the device's keyboard layout's to say: U.S. is assumed (not measured
// with another).
bool keyStrokeFor(QChar c, KeyStroke &stroke)
{
    const char16_t u = c.unicode();
    stroke.shift = false;
    if (u >= 'a' && u <= 'z') {
        stroke.usage = uint8_t(0x04 + (u - 'a'));
        return true;
    }
    if (u >= 'A' && u <= 'Z') {
        stroke = {uint8_t(0x04 + (u - 'A')), true};
        return true;
    }
    if (u >= '1' && u <= '9') {
        stroke.usage = uint8_t(0x1E + (u - '1'));
        return true;
    }
    // The other keys, unshifted and shifted, from 0 on.
    static const struct { char16_t plain, shifted; uint8_t usage; } keys[] = {
        {'0', ')', 0x27}, {0, '!', 0x1E}, {0, '@', 0x1F}, {0, '#', 0x20}, {0, '$', 0x21}, {0, '%', 0x22},
        {0, '^', 0x23}, {0, '&', 0x24}, {0, '*', 0x25}, {0, '(', 0x26}, {'\n', 0, ReturnUsage},
        {'\r', 0, ReturnUsage}, {'\t', 0, TabUsage}, {' ', 0, 0x2C}, {'-', '_', 0x2D}, {'=', '+', 0x2E},
        {'[', '{', 0x2F}, {']', '}', 0x30}, {'\\', '|', 0x31}, {';', ':', 0x33}, {'\'', '"', 0x34},
        {'`', '~', 0x35}, {',', '<', 0x36}, {'.', '>', 0x37}, {'/', '?', 0x38},
    };
    for (const auto &key : keys) {
        if (key.plain != 0 && u == key.plain) {
            stroke.usage = key.usage;
            return true;
        }
        if (key.shifted != 0 && u == key.shifted) {
            stroke = {key.usage, true};
            return true;
        }
    }
    return false;
}

// The keys pressKey() presses, by SimulatorView::Key.
uint8_t keyUsage(SimulatorView::Key key)
{
    switch (key) {
    case SimulatorView::ReturnKey:
        return ReturnUsage;
    case SimulatorView::TabKey:
        return TabUsage;
    case SimulatorView::EscapeKey:
        return 0x29;
    case SimulatorView::BackspaceKey:
        return 0x2A;
    case SimulatorView::DeleteKey:
        return 0x4C;
    case SimulatorView::UpKey:
        return 0x52;
    case SimulatorView::DownKey:
        return 0x51;
    case SimulatorView::LeftKey:
        return 0x50;
    case SimulatorView::RightKey:
        return 0x4F;
    }
    return 0;
}

typedef xpc_object_t (*EndpointFromPortFunction)(mach_port_t port, uint64_t, uint64_t);
typedef void (*EnableSim2HostFunction)(xpc_connection_t connection);
// SimulatorKit's message for a mouse event at *point, `size` being the screen
// in the same units (signature read from its code).
typedef void *(*IndigoMouseFunction)(CGPoint *point, CGPoint *secondPoint, uint32_t target,
                                     NSUInteger eventType, CGSize size, uint32_t edge);

// ---- sending Apple's private methods ------------------------------------------

bool answers(id receiver, const char *selector)
{
    return receiver && [receiver respondsToSelector:sel_registerName(selector)];
}

// Sends `selector` with these argument and result types. Only after answers().
template <typename Result, typename... Args>
Result call(id receiver, const char *selector, Args... args)
{
    return reinterpret_cast<Result (*)(id, SEL, Args...)>(objc_msgSend)(receiver, sel_registerName(selector), args...);
}

// The first of `selectors` that `receiver` does not answer, or null.
const char *firstMissing(id receiver, std::initializer_list<const char *> selectors)
{
    for (const char *selector : selectors) {
        if (!answers(receiver, selector))
            return selector;
    }
    return nullptr;
}

QString lacks(const char *what, const char *selector)
{
    return QStringLiteral("CoreSimulator's %1 has no %2, which this view needs")
        .arg(QLatin1String(what), QLatin1String(selector));
}

QString raised(NSException *exception)
{
    return QStringLiteral("CoreSimulator raised %1: %2")
        .arg(QString::fromNSString(exception.name), QString::fromNSString(exception.reason));
}

QString stateMessage(unsigned long long state)
{
    switch (state) {
    case DeviceCreating:
        return QStringLiteral("The device is being created");
    case DeviceShutdown:
        return QStringLiteral("The device is shut down");
    case DeviceBooting:
        return QStringLiteral("The device is booting");
    case DeviceShuttingDown:
        return QStringLiteral("The device is shutting down");
    default:
        return QStringLiteral("The device is in an unknown state (%1)").arg(state);
    }
}

// Whether the view can draw this surface: 8-bit blue, green, red and alpha.
bool usableSurface(IOSurfaceRef surface, QString &problem)
{
    const OSType format = IOSurfaceGetPixelFormat(surface);
    if (format == kCVPixelFormatType_32BGRA)
        return true;
    const char code[] = {char(format >> 24), char(format >> 16), char(format >> 8), char(format), 0};
    problem = QStringLiteral("The device's screen has pixel format '%1', which this view cannot draw")
                  .arg(QString::fromLatin1(code));
    return false;
}

// ---- the app in front --------------------------------------------------------------

// XNU's task roles, which RunningBoard in a device gives its processes as
// it does a Mac app's; getpriority(PRIO_DARWIN_ROLE, pid) reads one. Not in
// the SDK's headers: the values are those of XNU's sys/resource_private.h.
const int PrioDarwinRole = 6;   // PRIO_DARWIN_ROLE
const int RoleFocalUI = 1;      // PRIO_DARWIN_ROLE_UI_FOCAL: on screen, focal UI

// The first argument `pid` was started with, from KERN_PROCARGS2: argc, the
// executable's path, padding, then argv. Empty if they cannot be read.
QByteArray firstArgument(pid_t pid)
{
    int mib[3] = {CTL_KERN, KERN_PROCARGS2, pid};
    size_t size = 0;
    if (sysctl(mib, 3, nullptr, &size, nullptr, 0) != 0 || size <= sizeof(int))
        return {};
    QByteArray buffer(int(size), '\0');
    if (sysctl(mib, 3, buffer.data(), &size, nullptr, 0) != 0 || size <= sizeof(int))
        return {};
    int argc = 0;
    memcpy(&argc, buffer.constData(), sizeof argc);
    const char *p = buffer.constData() + sizeof argc;
    const char *end = buffer.constData() + size;
    p += strnlen(p, size_t(end - p));   // the executable's path
    while (p < end && *p == '\0')       // its padding
        ++p;
    if (argc < 2 || p >= end)
        return {};
    p += strnlen(p, size_t(end - p)) + 1;   // argv[0]
    return p < end ? QByteArray(p, int(strnlen(p, size_t(end - p)))) : QByteArray();
}

// Whether `pid` is the launchd_sim started with the bootstrap plist whose
// path ends with `bootstrapTail`: a device's is in the device's folder,
// named after its identifier, <udid>/data/var/run/launchd_bootstrap.plist
// (measured).
bool isLaunchd(pid_t pid, const QByteArray &bootstrapTail)
{
    char name[2 * MAXCOMLEN + 1] = "";
    return pid > 0 && proc_name(pid, name, sizeof name) > 0 && strcmp(name, "launchd_sim") == 0
           && firstArgument(pid).endsWith(bootstrapTail);
}

// The launchd_sim with that bootstrap plist; 0 if none runs. About 1 ms
// (measured), so only when the one found before is gone.
pid_t findLaunchd(const QByteArray &bootstrapTail)
{
    std::vector<pid_t> pids(size_t(std::max(0, proc_listallpids(nullptr, 0))) + 64);
    const int count = proc_listallpids(pids.data(), int(pids.size() * sizeof(pid_t)));
    for (int i = 0; i < count; ++i) {
        if (isLaunchd(pids[i], bootstrapTail))
            return pids[i];
    }
    return 0;
}

// The name a home screen shows for the app bundle at `bundlePath`, from its
// Info.plist: CFBundleDisplayName, else CFBundleName, else the bundle's own.
// Empty for an app no home screen shows: one outside the system's
// Applications folder and the device's installed apps, as SpringBoard, or
// one tagged hidden, as the keyboard's InputUI (both on-screen focal UI
// too, measured).
QString homeScreenName(const QString &bundlePath)
{
    const QFileInfo bundle(bundlePath);
    const QDir folder = bundle.dir();
    const bool system = folder.dirName() == QLatin1String("Applications");
    const bool installed = QFileInfo(folder.path()).path().endsWith(QLatin1String("/Containers/Bundle/Application"));
    if (!system && !installed)
        return {};
    NSURL *url = [NSURL fileURLWithPath:bundlePath.toNSString() isDirectory:YES];
    NSDictionary *info = (NSDictionary *)CFBundleCopyInfoDictionaryInDirectory((CFURLRef)url);
    if (!info)
        return {};
    QString name;
    id tags = info[@"SBAppTags"];
    if (![tags isKindOfClass:[NSArray class]] || ![(NSArray *)tags containsObject:@"hidden"]) {
        for (NSString *key in @[@"CFBundleDisplayName", @"CFBundleName"]) {
            id value = info[key];
            if ([value isKindOfClass:[NSString class]] && [(NSString *)value length]) {
                name = QString::fromNSString(value);
                break;
            }
        }
        if (name.isEmpty())
            name = bundle.completeBaseName();
    }
    [info release];
    return name;
}

// ---- Apple's tools ----------------------------------------------------------------

// Runs `argv` (argv[0] a full path) to its end and returns its exit status, -1
// if it could not be started or did not exit by itself. `output` gets what it
// printed, its errors too when `withErrors`. Blocks: never on the GUI thread.
int runTool(const std::vector<QByteArray> &argv, bool withErrors, QByteArray &output)
{
    output.clear();
    int fds[2];
    if (pipe(fds) != 0)
        return -1;
    // Kept from anything another thread starts meanwhile.
    fcntl(fds[0], F_SETFD, FD_CLOEXEC);
    fcntl(fds[1], F_SETFD, FD_CLOEXEC);

    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_adddup2(&actions, fds[1], STDOUT_FILENO);
    if (withErrors)
        posix_spawn_file_actions_adddup2(&actions, fds[1], STDERR_FILENO);
    else
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
    // No other descriptor of this process, and no signal blocked.
    posix_spawnattr_t attributes;
    posix_spawnattr_init(&attributes);
    sigset_t none;
    sigemptyset(&none);
    posix_spawnattr_setsigmask(&attributes, &none);
    posix_spawnattr_setflags(&attributes, POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT);

    std::vector<char *> args;
    for (const QByteArray &arg : argv)
        args.push_back(const_cast<char *>(arg.constData()));
    args.push_back(nullptr);
    pid_t pid = 0;
    const int err = posix_spawn(&pid, args[0], &actions, &attributes, args.data(), environ);
    posix_spawnattr_destroy(&attributes);
    posix_spawn_file_actions_destroy(&actions);
    close(fds[1]);
    int result = -1;
    if (err == 0) {
        char buffer[1024];
        for (;;) {
            const ssize_t got = read(fds[0], buffer, sizeof buffer);
            if (got > 0)
                output.append(buffer, got);
            else if (got == 0 || errno != EINTR)
                break;
        }
        int status = 0;
        pid_t waited;
        while ((waited = waitpid(pid, &status, 0)) < 0 && errno == EINTR) {}
        // ECHILD: reaped elsewhere in the app, its exit status unknown; what
        // it printed stands.
        if (waited != pid)
            result = 0;
        else if (WIFEXITED(status))
            result = WEXITSTATUS(status);
    }
    close(fds[0]);
    return result;
}

// The developer directory `xcode-select -p` prints, or "" if it fails.
QString selectedDeveloperDir()
{
    QByteArray output;
    if (runTool({"/usr/bin/xcode-select", "-p"}, false, output) != 0)
        return {};
    return QString::fromUtf8(output).trimmed();
}

// What the view needs of the selected Xcode, loaded once for the process.
struct Environment
{
    id context = nil;     // SimServiceContext, retained
    id deviceSet = nil;   // SimDeviceSet, retained
    QString xcode;        // the selected Xcode's path
    QString simulatorKitPath;
    // libxpc's functions for a connection into a simulated device; null if missing.
    EndpointFromPortFunction endpointFromPort = nullptr;
    EnableSim2HostFunction enableSim2Host = nullptr;
    // SimulatorKit, for the older input route, opened the first time it is needed.
    bool simulatorKitOpened = false;
    Class legacyClientClass = nil;
    IndigoMouseFunction indigoMouse = nullptr;
};

std::mutex environmentLock;
Environment *environment = nullptr;   // once loaded, for the process's life
QString loadedCoreSimulator;          // the version loaded, "" until it is

// The version of the CoreSimulator installed now, "" if it cannot be read.
// From its file: NSBundle keeps what it read first.
QString installedCoreSimulator()
{
    @autoreleasepool {
        NSString *info = [[@(CoreSimulatorPath) stringByDeletingLastPathComponent]
            stringByAppendingPathComponent:@"Resources/Info.plist"];
        id version = [NSDictionary dictionaryWithContentsOfFile:info][@"CFBundleVersion"];
        return [version isKindOfClass:NSString.class] ? QString::fromNSString(version) : QString();
    }
}

// SimulatorDevices::setup for `problem`, which `xcode`, "" for none, has.
QVariantMap setupFor(const QString &problem, const QString &xcode, bool noTools)
{
    QVariantMap setup = {{QStringLiteral("problem"), problem}, {QStringLiteral("noTools"), noTools}};
    if (!xcode.isEmpty())
        setup.insert(QStringLiteral("xcode"), xcode);
    const QString deviceHub = xcode + QStringLiteral("/Contents/Applications/DeviceHub.app");
    if (!xcode.isEmpty() && QFileInfo::exists(deviceHub))
        setup.insert(QStringLiteral("deviceHub"), deviceHub);
    return setup;
}

// Control queues. The environment, loaded now if it is not yet; null, with
// what to show, when it cannot be, and in `setup`, when given, what the
// person can set up (SimulatorDevices::setup). A failure is not kept: the
// next session tries again, so installing or selecting Xcode needs no
// relaunch.
Environment *loadEnvironment(SimulatorView::Status &status, QString &message, QVariantMap *setup = nullptr)
{
    std::lock_guard<std::mutex> guard(environmentLock);
    if (environment)
        return environment;

    status = SimulatorView::NoXcode;
    const QString developerDir = selectedDeveloperDir();
    const QLatin1String developerInApp("/Contents/Developer");
    // Nor one moved or removed since it was selected.
    if (!developerDir.endsWith(QLatin1String(".app") + developerInApp) || !QFileInfo(developerDir).isDir()) {
        const QString xcode = installedApp({QStringLiteral("com.apple.dt.Xcode")}, QStringLiteral("Contents/Developer"));
        message = xcode.isEmpty() ? QStringLiteral("Xcode is not installed")
                  : developerDir.isEmpty() ? QStringLiteral("xcode-select does not point to Xcode")
                                           : QStringLiteral("xcode-select points to %1, not to Xcode").arg(developerDir);
        if (setup)
            *setup = setupFor(xcode.isEmpty() ? QStringLiteral("noXcode") : QStringLiteral("xcodeNotSelected"), xcode, true);
        return nullptr;
    }
    const QString xcode = developerDir.chopped(developerInApp.size());
    if (!dlopen(CoreSimulatorPath, RTLD_NOW)) {
        qWarning("CoreSimulator does not load: %s", dlerror());
        message = QStringLiteral("CoreSimulator does not load; opening Xcode once installs it");
        if (setup)
            *setup = setupFor(QStringLiteral("xcodeNotSetUp"), xcode, true);
        return nullptr;
    }
    if (loadedCoreSimulator.isEmpty())
        loadedCoreSimulator = installedCoreSimulator();

    status = SimulatorView::Failed;
    Class contextClass = NSClassFromString(@"SimServiceContext");
    if (!contextClass) {
        message = QStringLiteral("CoreSimulator has no SimServiceContext, which this view needs");
        return nullptr;
    }
    if (!answers(contextClass, "sharedServiceContextForDeveloperDir:error:")) {
        message = lacks("SimServiceContext", "+sharedServiceContextForDeveloperDir:error:");
        return nullptr;
    }
    NSError *error = nil;
    id context = call<id>(contextClass, "sharedServiceContextForDeveloperDir:error:", developerDir.toNSString(), &error);
    if (!context) {
        message = QStringLiteral("CoreSimulator: %1").arg(QString::fromNSString(error.localizedDescription));
        return nullptr;
    }
    if (!answers(context, "defaultDeviceSetWithError:")) {
        message = lacks("service context", "-defaultDeviceSetWithError:");
        return nullptr;
    }
    id deviceSet = call<id>(context, "defaultDeviceSetWithError:", &error);
    if (!deviceSet) {
        message = QStringLiteral("CoreSimulator: %1").arg(QString::fromNSString(error.localizedDescription));
        return nullptr;
    }
    if (!answers(deviceSet, "devicesByUDID")) {
        message = lacks("device set", "-devicesByUDID");
        return nullptr;
    }

    environment = new Environment;
    environment->context = [context retain];
    environment->deviceSet = [deviceSet retain];
    environment->xcode = xcode;
    environment->simulatorKitPath =
        QDir::cleanPath(developerDir + QStringLiteral("/../SharedFrameworks/SimulatorKit.framework/SimulatorKit"));
    environment->endpointFromPort =
        reinterpret_cast<EndpointFromPortFunction>(dlsym(RTLD_DEFAULT, "xpc_endpoint_create_mach_port_4sim"));
    environment->enableSim2Host =
        reinterpret_cast<EnableSim2HostFunction>(dlsym(RTLD_DEFAULT, "xpc_connection_enable_sim2host_4sim"));
    return environment;
}

// Input queues. Opens SimulatorKit for the older input route; false, with why,
// if it lacks what that route needs.
bool loadSimulatorKit(Environment *env, QString &error)
{
    std::lock_guard<std::mutex> guard(environmentLock);
    if (!env->simulatorKitOpened) {
        env->simulatorKitOpened = true;
        if (void *kit = dlopen(env->simulatorKitPath.toUtf8().constData(), RTLD_NOW)) {
            env->indigoMouse = reinterpret_cast<IndigoMouseFunction>(dlsym(kit, "IndigoHIDMessageForMouseNSEvent"));
            env->legacyClientClass = NSClassFromString(@"SimulatorKit.SimDeviceLegacyHIDClient");
        }
    }
    if (!env->indigoMouse || !env->legacyClientClass
        || ![env->legacyClientClass instancesRespondToSelector:sel_registerName("initWithDevice:error:")]
        || ![env->legacyClientClass instancesRespondToSelector:
                                        sel_registerName("sendWithMessage:freeWhenDone:completionQueue:completion:")]) {
        error = QStringLiteral("The device's digitizer service does not answer, and SimulatorKit lacks its older input");
        return false;
    }
    return true;
}

// A message to `service`, the digitizer's, the buttons' or the vendor-defined events'.
xpc_object_t hidMessage(const char *service, const char *type, bool isBarrier, xpc_object_t payload)
{
    xpc_object_t message = xpc_dictionary_create(nullptr, nullptr, 0);
    xpc_dictionary_set_string(message, "messageType", type);
    xpc_dictionary_set_bool(message, "isBarrier", isBarrier);
    xpc_dictionary_set_string(message, "featureIdentifier", service);
    xpc_dictionary_set_value(message, "payload", payload);
    return message;
}

// A press (`down`) or a release of the button with HID `usage` on `page`,
// as a barrier if `isBarrier`. The service answers barriers only, and does
// not act on them: a release sent as one left the button held until the
// connection closed (measured in the device's log).
xpc_object_t buttonMessage(uint64_t page, uint64_t usage, bool down, bool isBarrier)
{
    xpc_object_t payload = xpc_dictionary_create(nullptr, nullptr, 0);
    xpc_dictionary_set_uint64(payload, "usagePage", page);
    xpc_dictionary_set_uint64(payload, "usageCode", usage);
    xpc_dictionary_set_uint64(payload, "state", down ? 1 : 2);
    xpc_object_t message = hidMessage(ButtonService, "IndigoButtonEvent", isBarrier, payload);
    xpc_release(payload);
    return message;
}

// A press (`down`) or a release of the hardware keyboard's key with `usage`,
// as a barrier if `isBarrier`. The service answers barriers only; usage 0, no
// key, released, is the one the probe waited for after its keys (measured).
xpc_object_t keyMessage(uint64_t usage, bool down, bool isBarrier)
{
    xpc_object_t payload = xpc_dictionary_create(nullptr, nullptr, 0);
    xpc_dictionary_set_uint64(payload, "usageCode", usage);
    xpc_dictionary_set_uint64(payload, "state", down ? 1 : 2);
    xpc_object_t message = hidMessage(KeyboardService, "IndigoKeyboardButtonEvent", isBarrier, payload);
    xpc_release(payload);
    return message;
}

// A foldable device's control `source`, of `type`, set to `value`, as a
// barrier if `isBarrier`; null if it cannot be written. The service answers
// barriers only, and does not act on them.
xpc_object_t foldableControlMessage(NSString *source, NSString *type, id value, bool isBarrier)
{
    NSDictionary *control = @{@"provider" : @"com.apple.Virtualization.VirtualMachines",
                              @"source" : source,
                              @"type" : type,
                              @"value" : value};
    CFDataRef data = IOCFSerialize((CFTypeRef)control, kIOCFSerializeToBinary);
    if (!data)
        return nullptr;
    xpc_object_t payload = xpc_dictionary_create(nullptr, nullptr, 0);
    xpc_dictionary_set_uint64(payload, "usagePage", HingePage);
    xpc_dictionary_set_uint64(payload, "usage", HingeUsage);
    xpc_dictionary_set_uint64(payload, "version", 0);
    xpc_dictionary_set_data(payload, "data", CFDataGetBytePtr(data), size_t(CFDataGetLength(data)));
    CFRelease(data);
    xpc_object_t message = hidMessage(VendorDefinedService, "IndigoVendorDefinedEvent", isBarrier, payload);
    xpc_release(payload);
    return message;
}

// The hinge of a foldable device set to `degrees`; as foldableControlMessage().
xpc_object_t hingeMessage(int degrees, bool isBarrier)
{
    return foldableControlMessage(@"hinge-slider-control", @"range", @(double(degrees)), isBarrier);
}

// The orientation picker's name for how a foldable device is held, as its
// cover screen runs (measured with the probe, 27.1: each turned the cover
// screen's content to the orientation of that name, as display info then
// named it).
const char *pickerName(SimulatorView::Orientation orientation)
{
    switch (orientation) {
    case SimulatorView::LandscapeLeft:
        return "landscape-left";
    case SimulatorView::PortraitUpsideDown:
        return "pud";
    case SimulatorView::LandscapeRight:
        return "landscape-right";
    case SimulatorView::Portrait:
        break;
    }
    return "portrait";
}

// A foldable device held as `orientation`, as its cover screen runs; as
// foldableControlMessage().
xpc_object_t pickerMessage(SimulatorView::Orientation orientation, bool isBarrier)
{
    return foldableControlMessage(@"orientation-picker-control", @"enum", @(pickerName(orientation)), isBarrier);
}

// Sends `message` on `connection` and waits up to `timeoutMs` for its
// answer: true if one came, a dictionary, which `read`, if given, was handed
// first, on another queue.
bool sendAndWait(xpc_connection_t connection, xpc_object_t message, int64_t timeoutMs,
                 void (^read)(xpc_object_t answer))
{
    dispatch_semaphore_t answered = dispatch_semaphore_create(0);
    __block bool ok = false;
    xpc_connection_send_message_with_reply(connection, message, dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0),
                                           ^(xpc_object_t reply) {
                                               ok = xpc_get_type(reply) == XPC_TYPE_DICTIONARY;
                                               if (ok && read)
                                                   read(reply);
                                               dispatch_semaphore_signal(answered);
                                           });
    const bool replied =
        dispatch_semaphore_wait(answered, dispatch_time(DISPATCH_TIME_NOW, timeoutMs * NSEC_PER_MSEC)) == 0;
    dispatch_release(answered);
    return replied && ok;
}

// A release of the button with `usage` sent as a barrier on the button
// service's `connection`: true once answered. A connection keeps its
// messages in order, so the service has had every message sent before it.
bool buttonBarrier(xpc_connection_t connection, uint64_t usage)
{
    xpc_object_t barrier = buttonMessage(ConsumerPage, usage, false, true);
    const bool answered = sendAndWait(connection, barrier, ServiceTimeoutMs, nil);
    xpc_release(barrier);
    return answered;
}

// A release of no key sent as a barrier on the keyboard service's
// `connection`: true once answered, the service then having every key sent
// before it.
bool keyBarrier(xpc_connection_t connection)
{
    xpc_object_t barrier = keyMessage(0, false, true);
    const bool answered = sendAndWait(connection, barrier, ServiceTimeoutMs, nil);
    xpc_release(barrier);
    return answered;
}

// A request to the display info service about device `udid`, in CoreDevice's
// envelope for an action. Every key is needed (measured: without the
// feature's name the service dropped the connection, and without any other
// it answered an error); the version is not checked (measured: 1.0, 651.32,
// the installed CoreDevice's, and 999.0 were all answered).
xpc_object_t displayInfoRequest(const QString &udid)
{
    xpc_object_t request = xpc_dictionary_create(nullptr, nullptr, 0);
    xpc_dictionary_set_string(request, "CoreDevice.featureIdentifier", DisplayInfoService);
    xpc_object_t input = xpc_dictionary_create(nullptr, nullptr, 0);
    xpc_dictionary_set_value(request, "CoreDevice.input", input);
    xpc_release(input);
    xpc_dictionary_set_string(request, "CoreDevice.invocationIdentifier", [[NSUUID UUID] UUIDString].UTF8String);
    xpc_dictionary_set_string(request, "CoreDevice.deviceIdentifier", udid.toUtf8().constData());
    xpc_object_t version = xpc_dictionary_create(nullptr, nullptr, 0);
    xpc_dictionary_set_int64(version, "originalComponentsCount", 2);
    xpc_object_t components = xpc_array_create(nullptr, 0);
    for (uint64_t component : {651, 32, 0, 0, 0})
        xpc_array_set_uint64(components, XPC_ARRAY_APPEND, component);
    xpc_dictionary_set_value(version, "components", components);
    xpc_release(components);
    xpc_dictionary_set_string(version, "stringValue", "651.32");
    xpc_dictionary_set_value(request, "CoreDevice.coreDeviceVersion", version);
    xpc_release(version);
    xpc_dictionary_set_int64(request, "CoreDevice.CoreDeviceDDIProtocolVersion", 2);
    return request;
}

// The display that the display info service's `answer` says is in use: the
// one active display that is not an external one, by its displayId, which
// is its screen's -screenProperties -screenID (measured), and whether it is
// the device's primary display. False if the answer names none, or more
// than one.
bool displayInUse(xpc_object_t answer, uint64_t &displayID, bool &primary)
{
    xpc_object_t output = xpc_dictionary_get_value(answer, "CoreDevice.output");
    xpc_object_t displays = output && xpc_get_type(output) == XPC_TYPE_DICTIONARY
                                ? xpc_dictionary_get_value(output, "displays") : nullptr;
    if (!displays || xpc_get_type(displays) != XPC_TYPE_ARRAY)
        return false;
    __block size_t found = 0;
    __block uint64_t activeID = 0;
    __block bool activePrimary = false;
    xpc_array_apply(displays, ^bool(size_t, xpc_object_t display) {
        if (xpc_get_type(display) == XPC_TYPE_DICTIONARY && xpc_dictionary_get_bool(display, "active")
            && !xpc_dictionary_get_bool(display, "external")) {
            activeID = xpc_dictionary_get_uint64(display, "displayId");
            activePrimary = xpc_dictionary_get_bool(display, "primary");
            ++found;
        }
        return true;
    });
    if (found != 1)
        return false;
    displayID = activeID;
    primary = activePrimary;
    return true;
}

// The screen ID of `display`, a screen's descriptor; 0 if it does not say.
uint64_t screenID(id display)
{
    if (!answers(display, "screenProperties"))
        return 0;
    id properties = call<id>(display, "screenProperties");
    return answers(properties, "screenID") ? call<unsigned int>(properties, "screenID") : 0;
}

// The radii of the rounded corners of `display`, a main display of a device
// of type `deviceType`, in pixels of its framebuffer, which is `surfaceSize`
// and upright: top left, top right, bottom right, bottom left. From the
// device type's capabilities, which give each display's in points, found by
// its screen ID; the screen's mask has the same (measured: 18 points on a
// screen of 1024 by 1366 points at 2 pixels a point, 62 on one of 402 by
// 874 at 3, within a pixel of the see-through corners of a masked
// screenshot). A display's corners can differ: a foldable device's cover
// screen has 8 points on its left and 59 on its right, as its mask has
// them, left as the entry's width and height run. Those are taken to be
// the framebuffer's; for a framebuffer of other proportions, which way the
// corners turn is not known, and each gets the smallest. When the display
// is not found, or its entry gives no corners, a device with one main
// display (`onlyMain`) has its DeviceCornerRadius at every corner; all are
// 0 when nothing says.
std::array<qreal, 4> displayCornerRadii(id deviceType, id display, QSize surfaceSize, double scale, bool onlyMain)
{
    auto number = [](id value, double &result) {
        if (![value isKindOfClass:[NSNumber class]])
            return false;
        result = [(NSNumber *)value doubleValue];
        return true;
    };
    // { "capabilities": { "DeviceCornerRadius": …, "displays": [ … ] } }, as
    // the device type's capabilities.plist has it (measured, Xcode 27).
    id all = answers(deviceType, "capabilities") ? call<id>(deviceType, "capabilities") : nil;
    id capabilities = [all isKindOfClass:[NSDictionary class]] ? [(NSDictionary *)all objectForKey:@"capabilities"] : nil;
    if (![capabilities isKindOfClass:[NSDictionary class]])
        return {};
    const uint64_t screen = screenID(display);
    id displays = [(NSDictionary *)capabilities objectForKey:@"displays"];
    if (screen && [displays isKindOfClass:[NSArray class]]) {
        for (id entry in (NSArray *)displays) {
            double entryScreen = 0;
            if (![entry isKindOfClass:[NSDictionary class]] || !number(entry[@"screenID"], entryScreen)
                || uint64_t(entryScreen) != screen)
                continue;
            std::array<double, 4> points;
            if (!number(entry[@"cornerRadiusUL"], points[0]) || !number(entry[@"cornerRadiusUR"], points[1])
                || !number(entry[@"cornerRadiusLR"], points[2]) || !number(entry[@"cornerRadiusLL"], points[3]))
                break;
            double own = 0, width = 0, height = 0;
            const double pixels = number(entry[@"scale"], own) && own > 0 ? own : scale;
            const bool asGiven = number(entry[@"width"], width) && number(entry[@"height"], height)
                                 && QSize(int(width), int(height)) == surfaceSize;
            const double smallest = *std::min_element(points.begin(), points.end());
            std::array<qreal, 4> radii;
            for (int i = 0; i < 4; ++i)
                radii[i] = std::max(0.0, (asGiven ? points[i] : smallest) * pixels);
            return radii;
        }
    }
    double radius = 0;
    if (!onlyMain || !number([(NSDictionary *)capabilities objectForKey:@"DeviceCornerRadius"], radius))
        return {};
    const qreal pixels = std::max(0.0, radius * scale);
    return {pixels, pixels, pixels, pixels};
}

// ---- how the device is held ------------------------------------------------------

bool sideways(SimulatorView::Orientation orientation)
{
    return orientation == SimulatorView::LandscapeLeft || orientation == SimulatorView::LandscapeRight;
}

// How a device held as `held`, as its primary screen runs, is held as the
// screen in use runs: the same on that screen, and a quarter to the right
// on any other, as a foldable device's inner screen, which runs across the
// device (measured with the orientation picker, 27.1: held portrait,
// landscape left, upside down and landscape right as the cover screen runs,
// the device was landscape right, portrait, landscape left and upside down
// as the inner screen runs, its content turned so and display info naming
// it so, home screen and an app alike).
SimulatorView::Orientation asSeenOn(SimulatorView::Orientation held, bool primary)
{
    if (primary)
        return held;
    switch (held) {
    case SimulatorView::LandscapeLeft:
        return SimulatorView::Portrait;
    case SimulatorView::PortraitUpsideDown:
        return SimulatorView::LandscapeLeft;
    case SimulatorView::LandscapeRight:
        return SimulatorView::PortraitUpsideDown;
    case SimulatorView::Portrait:
        break;
    }
    return SimulatorView::LandscapeRight;
}

// The point at `ratio` (0-1, from the top left) of a picture of the screen
// turned as `turn`, as a ratio of the device's own screen, which is upright.
// A device turned to the left has the top of its screen on the left, so the
// picture shows its right edge at the top (measured: x = 402 - v, y = u for
// a point (u, v) of an 874 by 402 point picture); to the right, the reverse.
QPointF toDevice(SimulatorView::Orientation turn, QPointF ratio)
{
    switch (turn) {
    case SimulatorView::LandscapeLeft:
        return QPointF(1 - ratio.y(), ratio.x());
    case SimulatorView::PortraitUpsideDown:
        return QPointF(1 - ratio.x(), 1 - ratio.y());
    case SimulatorView::LandscapeRight:
        return QPointF(ratio.y(), 1 - ratio.x());
    case SimulatorView::Portrait:
        break;
    }
    return ratio;
}

// How far a picture of the screen turned as `turn` is turned from the
// screen's own, which is upright: degrees clockwise on the screen, y running
// down. A device turned to the left shows its picture turned to the left,
// counter-clockwise (toDevice).
int turnDegrees(SimulatorView::Orientation turn)
{
    switch (turn) {
    case SimulatorView::LandscapeLeft:
        return -90;
    case SimulatorView::PortraitUpsideDown:
        return 180;
    case SimulatorView::LandscapeRight:
        return 90;
    case SimulatorView::Portrait:
        break;
    }
    return 0;
}

// Writes the frame in `surface`, a screen's, at `path` as a PNG, turned
// `degrees` as turnDegrees() gives them: see-through outside its corners
// when `masked`, and opaque otherwise, whatever its alpha holds; `size` is
// then the picture's, in pixels. Any queue: the surface is read locked.
bool writeScreenshot(IOSurfaceRef surface, bool masked, int degrees, const QString &path, QSize &size, QString &error)
{
    const QString folder = QFileInfo(path).absolutePath();
    if (!QDir().mkpath(folder)) {
        error = QStringLiteral("Could not create the folder %1").arg(folder);
        return false;
    }
    if (IOSurfaceLock(surface, kIOSurfaceLockReadOnly, nullptr) != kIOReturnSuccess) {
        error = QStringLiteral("The screen's frame could not be read");
        return false;
    }
    // BGRA in memory, which QImage's 32-bit formats are on this Mac's
    // little-endian processors; copied before the surface is let go.
    QImage frame = QImage(static_cast<const uchar *>(IOSurfaceGetBaseAddress(surface)),
                          int(IOSurfaceGetWidth(surface)), int(IOSurfaceGetHeight(surface)),
                          qsizetype(IOSurfaceGetBytesPerRow(surface)),
                          masked ? QImage::Format_ARGB32_Premultiplied : QImage::Format_RGB32)
                       .copy();
    IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, nullptr);
    if (frame.isNull()) {
        error = QStringLiteral("The screen's frame could not be read");
        return false;
    }
    if (degrees != 0)
        frame = frame.transformed(QTransform().rotate(degrees));
    if (!frame.save(path, "PNG")) {
        error = QStringLiteral("Could not write %1").arg(path);
        return false;
    }
    size = frame.size();
    return true;
}

// The orientation service's name for how the device is held; false for one
// laid flat (faceUp, faceDown) or unknown.
bool orientationNamed(const char *name, SimulatorView::Orientation &orientation)
{
    if (!name)
        return false;
    if (!strcmp(name, "portrait"))
        orientation = SimulatorView::Portrait;
    else if (!strcmp(name, "landscapeLeft"))
        orientation = SimulatorView::LandscapeLeft;
    else if (!strcmp(name, "portraitUpsideDown"))
        orientation = SimulatorView::PortraitUpsideDown;
    else if (!strcmp(name, "landscapeRight"))
        orientation = SimulatorView::LandscapeRight;
    else
        return false;
    return true;
}

// backboardd's orientation notify state: 1 to 4 as below, 0 from a boot
// until the device is first turned, held upright meanwhile (all measured).
// False for any other, as for a device laid flat.
bool orientationFromState(unsigned long long state, SimulatorView::Orientation &orientation)
{
    switch (state) {
    case 0:
    case 1:
        orientation = SimulatorView::Portrait;
        return true;
    case 2:
        orientation = SimulatorView::PortraitUpsideDown;
        return true;
    case 3:
        orientation = SimulatorView::LandscapeLeft;
        return true;
    case 4:
        orientation = SimulatorView::LandscapeRight;
        return true;
    default:
        return false;
    }
}

// The main display's -screenProperties -uiOrientation: how what the screen
// shows is turned in the device's own coordinates, which only an app that
// turns does; the home screen stays upright however the device is held.
// Measured: 1 upright; 4, its bottom along the left edge, with the device
// turned to the left; 3, along the right edge, turned to the right. 2,
// upside down, is inferred. False for any other.
bool contentTurned(unsigned int uiOrientation, SimulatorView::Orientation &turn)
{
    switch (uiOrientation) {
    case 1:
        turn = SimulatorView::Portrait;
        return true;
    case 2:
        turn = SimulatorView::PortraitUpsideDown;
        return true;
    case 3:
        turn = SimulatorView::LandscapeRight;
        return true;
    case 4:
        turn = SimulatorView::LandscapeLeft;
        return true;
    default:
        return false;
    }
}

// Of `display`, its -screenProperties -uiOrientation (contentTurned()); 0
// when it gives none. One property read.
unsigned int shownTurn(id display)
{
    if (!display || !answers(display, "screenProperties"))
        return 0;
    id properties = call<id>(display, "screenProperties");
    return answers(properties, "uiOrientation") ? call<unsigned int>(properties, "uiOrientation") : 0;
}

// ---- the picture ----------------------------------------------------------------

// The screen's surface as a texture of the scene. Its Metal textures and the
// surface are kept until the GPU is done with every frame that drew them, as
// Qt's Metal command buffers do not retain what they use (Qt makes them with
// commandBufferWithUnretainedReferences).
//
// Drawn at no more than half its size, the surface is drawn from a copy of
// it with mipmap levels (`m_levels`), the copy made anew in each frame that
// updates the node. Sampled linearly, the surface itself would skip some of
// its pixels there and weigh others whole, so thin lines and text break up.
// The level drawn is the smallest one still drawn at no more than its own
// size, so at more than half of it: none of its pixels is skipped, and each
// is the average of a block of the surface's. Measured on simulator frames
// drawn at 0.2 to 0.4 of their size, against an exact average of the
// surface's pixels under each pixel of the window, on edges and text: at
// least 3.8 dB closer than the surface itself, and up to 7 dB closer than
// trilinear filtering of all the levels, which blurs. Above half its size,
// where the surface itself skips none of its pixels, it is drawn itself:
// closest of the three there.
class SurfaceNode : public QSGSimpleTextureNode
{
public:
    explicit SurfaceNode(QQuickWindow *window)
        : m_window(window)
    {
        setFiltering(QSGTexture::Linear);
        setOwnsTexture(true);
        // Emitted on the render thread, which also destroys this node.
        m_afterRendering = QObject::connect(window, &QQuickWindow::afterRendering, window,
                                            [this] { keepForFrame(); }, Qt::DirectConnection);
    }

    ~SurfaceNode() override
    {
        QObject::disconnect(m_afterRendering);
        dropCopy();
        [m_texture release];
        if (m_surface)
            CFRelease(m_surface);
    }

    // Render thread. Draws `surface` from now on, at `scale` of its size in
    // the window's pixels, blended where it is see-through when `masked`;
    // false if Metal cannot wrap it.
    bool setSurface(IOSurfaceRef surface, bool masked, qreal scale)
    {
        @autoreleasepool {
            auto device = (id<MTLDevice>)m_window->rendererInterface()->getResource(
                m_window, QSGRendererInterface::DeviceResource);
            if (!device)
                return false;
            if (surface != m_surface) {
                const NSUInteger width = IOSurfaceGetWidth(surface);
                const NSUInteger height = IOSurfaceGetHeight(surface);
                MTLTextureDescriptor *descriptor =
                    [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                       width:width
                                                                      height:height
                                                                   mipmapped:NO];
                descriptor.usage = MTLTextureUsageShaderRead;
                descriptor.storageMode = device.hasUnifiedMemory ? MTLStorageModeShared : MTLStorageModeManaged;
                id<MTLTexture> texture = [device newTextureWithDescriptor:descriptor iosurface:surface plane:0];
                if (!texture)
                    return false;
                // The copy is of the surface before, and may be another size.
                dropCopy();
                [m_texture release];
                m_texture = texture;
                m_drawn = nil;
                CFRetain(surface);
                if (m_surface)
                    CFRelease(m_surface);
                m_surface = surface;
                m_masked = masked;
            }
            id<MTLTexture> drawn = textureFor(device, scale);
            if (drawn != m_drawn) {
                setTexture(QNativeInterface::QSGMetalTexture::fromNative(
                    drawn, m_window, QSize(int(drawn.width), int(drawn.height)),
                    m_masked ? QQuickWindow::TextureHasAlphaChannel : QQuickWindow::CreateTextureOptions()));
                m_drawn = drawn;
            }
        }
        return true;
    }

private:
    // The texture to draw at `scale`: the surface's own, or a level of the
    // copy, the copy made anew in this frame's command buffer, before its
    // passes. The surface's own when the copy cannot be made.
    id<MTLTexture> textureFor(id<MTLDevice> device, qreal scale)
    {
        const NSUInteger longest = std::max(m_texture.width, m_texture.height);
        NSUInteger level = 0;
        while ((longest >> (level + 1)) > 0 && scale * qreal(NSUInteger(1) << (level + 1)) <= 1)
            ++level;
        if (level == 0) {
            dropCopy();
            return m_texture;
        }
        // This frame's: Qt begins it before it syncs the scene, so that an
        // updatePaintNode() can record into it (QSGDefaultRenderContext::
        // prepareSync()).
        auto commandBuffer = (id<MTLCommandBuffer>)m_window->rendererInterface()->getResource(
            m_window, QSGRendererInterface::CommandListResource);
        if (!commandBuffer)
            return m_texture;
        if (!m_levels) {
            MTLTextureDescriptor *descriptor =
                [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                   width:m_texture.width
                                                                  height:m_texture.height
                                                               mipmapped:YES];
            descriptor.usage = MTLTextureUsageShaderRead;
            descriptor.storageMode = MTLStorageModePrivate;
            m_levels = [device newTextureWithDescriptor:descriptor];
            if (!m_levels)
                return m_texture;
        }
        if (!m_level || level != m_levelShown) {
            [m_level release];
            m_level = [m_levels newTextureViewWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                  textureType:MTLTextureType2D
                                                       levels:NSMakeRange(level, 1)
                                                       slices:NSMakeRange(0, 1)];
            m_levelShown = level;
            m_drawn = nil;
            if (!m_level)
                return m_texture;
        }
        id<MTLBlitCommandEncoder> blit = [commandBuffer blitCommandEncoder];
        [blit copyFromTexture:m_texture sourceSlice:0 sourceLevel:0
                    toTexture:m_levels destinationSlice:0 destinationLevel:0 sliceCount:1 levelCount:1];
        [blit generateMipmapsForTexture:m_levels];
        [blit endEncoding];
        // Held by the frame now: a node destroyed before the frame is
        // rendered is not there to hold them then.
        keepForFrame();
        return m_level;
    }

    // Lets the copy go; the frames that drew it hold it until they are done.
    void dropCopy()
    {
        if (!m_levels)
            return;
        [m_level release];
        m_level = nil;
        [m_levels release];
        m_levels = nil;
        m_drawn = nil;
    }

    // Render thread, once each frame of the window is recorded, before it is
    // committed: the frame holds the textures and the surface until it is
    // done.
    void keepForFrame()
    {
        if (!m_texture)
            return;
        @autoreleasepool {
            auto commandBuffer = (id<MTLCommandBuffer>)m_window->rendererInterface()->getResource(
                m_window, QSGRendererInterface::CommandListResource);
            id<MTLTexture> texture = m_texture;
            id<MTLTexture> levels = m_levels;
            id<MTLTexture> level = m_level;
            id surface = (id)m_surface;
            [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer>) {
                (void)texture;
                (void)levels;
                (void)level;
                (void)surface;
            }];
        }
    }

    QQuickWindow *m_window;
    QMetaObject::Connection m_afterRendering;
    id<MTLTexture> m_texture = nil;
    IOSurfaceRef m_surface = nullptr;
    bool m_masked = false;
    // The copy, all its levels, while the surface is drawn at no more than
    // half its size, and a view of the level drawn, `m_levelShown`.
    id<MTLTexture> m_levels = nil;
    id<MTLTexture> m_level = nil;
    NSUInteger m_levelShown = 0;
    // The texture the node's texture wraps, m_texture or m_level; nil once
    // it is let go.
    id<MTLTexture> m_drawn = nil;
};

} // namespace

// ---- the session: one device, followed on its own queues --------------------------

struct SimulatorView::Session : std::enable_shared_from_this<Session>
{
    Session(SimulatorView *owner, const QString &udid, quint64 generation, bool following, quint64 request);
    ~Session();

    // GUI thread.
    void start();
    void stop();
    void follow(bool on, quint64 request);
    void touch(TouchPhase phase, QPointF ratio, SecondFinger second);
    void expectTouch();
    void gesture(quint64 id, QPointF from, QPointF to, int durationMs, bool isTap);
    void controlDevice(quint64 id, Control what);
    void keys(quint64 id, std::vector<KeyStroke> strokes);

    // Control queue.
    void begin();
    void poll();
    void readDevice();
    void followOrientation(id device);
    void followFrontApp();
    void attach(id device, id io);
    bool askDisplayInUse(id device, int64_t timeoutMs, uint64_t &displayID, bool &primary);
    void detach();
    void shutDown();
    void setFollowing(bool on, quint64 request);
    void setLooked();
    void setDeviceName(const QString &name);
    void setFrontApp(const QString &app, bool homeScreen);
    void setStatus(Status status, const QString &message);

    // Frames queue.
    void frameArrived(quint64 attachment);
    void surfaceChanged(quint64 attachment, IOSurfaceRef framebuffer, IOSurfaceRef masked);

    // Input queue.
    void personTouch(TouchPhase phase, QPointF ratio, SecondFinger second);
    void runGesture(quint64 id, QPointF from, QPointF to, int durationMs, bool isTap);
    void runControl(quint64 request, Control what);
    bool pressButton(id device, uint64_t usage, QString &error);
    bool rotate(id device, bool left, QString &error);
    bool turnFoldable(id device, Orientation held, QString &error);
    bool shake(id device, QString &error);
    bool openAppSwitcher(QString &error);
    bool setHinge(id device, int degrees, QString &error);
    void runKeys(quint64 request, const std::vector<KeyStroke> &strokes);
    bool typeKeys(id device, const std::vector<KeyStroke> &strokes, QString &error);
    void answer(quint64 request, bool ok, const QString &error);
    bool openInput(QString &error);
    bool openDigitizer(id device);
    bool openLegacy(id device, QSizeF points, QString &error);
    void closeInput();
    bool sendTouch(TouchPhase phase, QPointF ratio, bool confirm, Edge edge = Edge::None,
                   SecondFinger second = std::nullopt);
    void slide(QPointF from, QPointF to, int durationMs, Edge edge);
    bool digitizerBarrier();

    // The input queue, or the control queue for `displayInfo`.
    xpc_connection_t openService(id device, const char *service, xpc_connection_t Session::*slot,
                                 dispatch_queue_t queue);
    void closeService(xpc_connection_t Session::*slot);

    // Any queue.
    void setOrientation(Orientation held);
    void followShown();

    // With `lock` held.
    void postLocked();

    const quint64 generation;
    const QString udid;
    dispatch_queue_t control;
    dispatch_queue_t frames;
    dispatch_queue_t input;

    std::mutex lock;
    // Guarded by `lock`.
    SimulatorView *owner;      // null once stopped
    bool postPending = false;
    struct {
        Status status = Connecting;
        QString message = QStringLiteral("Looking for the device");
        QString deviceName;
        // How the device is held as its primary screen runs, and as the
        // screen attached to runs (asSeenOn()), which the picture is turned
        // as.
        Orientation held = Portrait;
        Orientation orientation = Portrait;
        // The device has more than one main display, as a foldable device:
        // set at each attach, and kept for the device through every status.
        bool foldable = false;
        // The last request of the item's the device has been looked at for:
        // the rest is as it was then, or since.
        quint64 looked = 0;
        // The app in front, and whether none is (followFrontApp).
        QString frontApp;
        bool homeScreen = false;
        // The hinge's angle the input queue last set, in degrees; -1 when
        // none was set since the device was last seen folded.
        int hingeDegrees = -1;
        // Set only while Live.
        IOSurfaceRef surface = nullptr;   // retained
        bool masked = false;              // `surface` is the screen's masked one
        id device = nil;                  // SimDevice, retained, for the input queue
        id display = nil;                 // its main display, retained, for the input queue
        QSize screenSize;                 // in the device's own coordinates, upright
        QSizeF pointSize;
        // Its corners' radii in pixels, upright (displayCornerRadii()); 0 while
        // `surface` is the plain one, whose corners are square.
        std::array<qreal, 4> cornerRadii{};
        double scale = 0;                 // pixels per point
        // Of a device with more than one main display, the screen ID of the
        // one attached to; 0 for a device with one.
        uint64_t displayID = 0;
        uint64_t touchTarget = 0;         // the digitizer's target for its touch screen
        bool primary = true;              // the one attached to is the device's primary display
        // Of a device with more than one main display, Folded or Unfolded as
        // display info said at the attach; NoPosture if it did not say.
        Posture screenPosture = NoPosture;
    } published;

    // The attachment to the screen whose callbacks count; 0 when none does.
    std::atomic<quint64> liveAttachment{0};

    // Control queue only. `env` is set before the device is first published,
    // so the input queue, which reads the device under `lock`, sees it too.
    Environment *env = nullptr;
    bool following;       // the item is shown, or an AI tool uses the device: attach to the screen while booted
    quint64 asked;        // the item's last request, which the next poll looks at the device for
    NSUUID *uuid = nil;
    dispatch_source_t timer = nullptr;
    id screen = nil;      // the main display attached to, retained
    id screenIO = nil;    // the device's io client it was found through, retained
    NSUUID *token = nil;  // its callbacks' registration
    quint64 attachments = 0;
    // A device with more than one main display, as a foldable device with
    // its cover screen and inner screen, uses one at a time, which the
    // display info service says; the view follows it.
    std::vector<uint64_t> mainDisplayIDs;   // their screen IDs, as found by the last attach
    uint64_t attachedID = 0;                // the screen ID of the one attached to
    bool attachedPrimary = true;            // whether it was attached to as the primary one
    xpc_connection_t displayInfo = nullptr;   // to the display info service, opened when first needed
    // Of a screen other than the primary one, its content's turn as last
    // read (shownTurn(), turnedAnew()); 0 for none.
    unsigned int shownRead = 0;
    // backboardd's orientation state as last read; none yet.
    unsigned long long orientationState = ~0ull;
    // The end of the path of the device's bootstrap plist, by which its
    // launchd_sim is known (isLaunchd); set by begin().
    QByteArray bootstrapTail;
    // The device's launchd_sim, its processes' parent, once found; 0 while
    // not, and polls to go by before it is looked for again.
    pid_t launchd = 0;
    int launchdRetry = 0;
    std::vector<pid_t> children;            // its children, as last listed
    QHash<QString, QString> appNames;       // homeScreenName() of the bundles seen in front

    // Input queue only. Connections to the services in the device, each
    // opened when first needed: the digitizer's, or else the older client,
    // for touches; the buttons'; the orientation's; the vendor-defined
    // events', for a foldable device's hinge and orientation picker; the
    // keyboard's.
    xpc_connection_t digitizer = nullptr;
    id legacyClient = nil;
    QSizeF legacyPoints;   // the screen in points, which the older client works in
    xpc_connection_t buttonService = nullptr;
    xpc_connection_t orientationService = nullptr;
    xpc_connection_t foldableService = nullptr;
    xpc_connection_t keyboardService = nullptr;
    uint64_t touchTarget = 0;   // published.touchTarget as the digitizer's connection was opened
    bool touchDown = false;
    QPointF touchRatio;
    SecondFinger touchSecond;   // a pinch's other finger, while it is down too
};

SimulatorView::Session::Session(SimulatorView *owner, const QString &udid, quint64 generation, bool following,
                                quint64 request)
    : generation(generation), udid(udid), owner(owner), following(following), asked(request)
{
    dispatch_queue_attr_t serial =
        dispatch_queue_attr_make_with_autorelease_frequency(DISPATCH_QUEUE_SERIAL, DISPATCH_AUTORELEASE_FREQUENCY_WORK_ITEM);
    dispatch_queue_attr_t interactive = dispatch_queue_attr_make_with_qos_class(serial, QOS_CLASS_USER_INTERACTIVE, 0);
    control = dispatch_queue_create("crtplus.simulatorview.control", serial);
    frames = dispatch_queue_create("crtplus.simulatorview.frames", interactive);
    input = dispatch_queue_create("crtplus.simulatorview.input", interactive);
}

// Any thread: the last block that held the session. stop() and shutDown()
// have run.
SimulatorView::Session::~Session()
{
    @autoreleasepool {
        if (published.surface)
            CFRelease(published.surface);
        [published.device release];
        [published.display release];
        [uuid release];
    }
    dispatch_release(control);
    dispatch_release(frames);
    dispatch_release(input);
}

void SimulatorView::Session::start()
{
    std::shared_ptr<Session> self = shared_from_this();
    dispatch_async(control, ^{ self->begin(); });
}

// The item lets go of the session: nothing more reaches it, and the session
// ends on its queues, lifting a finger it left on the screen.
void SimulatorView::Session::stop()
{
    {
        std::lock_guard<std::mutex> guard(lock);
        owner = nullptr;
    }
    std::shared_ptr<Session> self = shared_from_this();
    dispatch_async(control, ^{ self->shutDown(); });
}

// The item is followed or no longer, as it is shown or hidden: the screen's
// callbacks stop while it is not, and the last frame stays published. Asked
// again while it is, the device is looked at at once, for `request`.
void SimulatorView::Session::follow(bool on, quint64 request)
{
    std::shared_ptr<Session> self = shared_from_this();
    dispatch_async(control, ^{ self->setFollowing(on, request); });
}

void SimulatorView::Session::touch(TouchPhase phase, QPointF ratio, SecondFinger second)
{
    std::shared_ptr<Session> self = shared_from_this();
    dispatch_async(input, ^{ self->personTouch(phase, ratio, second); });
}

// Connects for a touch about to come. The first connection took 440 ms
// (measured), and a pinch done by then reached the app in the device all at
// once, with no move in it.
void SimulatorView::Session::expectTouch()
{
    std::shared_ptr<Session> self = shared_from_this();
    dispatch_async(input, ^{
        QString ignored;
        self->openInput(ignored);
    });
}

void SimulatorView::Session::gesture(quint64 id, QPointF from, QPointF to, int durationMs, bool isTap)
{
    std::shared_ptr<Session> self = shared_from_this();
    dispatch_async(input, ^{ self->runGesture(id, from, to, durationMs, isTap); });
}

void SimulatorView::Session::controlDevice(quint64 id, Control what)
{
    std::shared_ptr<Session> self = shared_from_this();
    dispatch_async(input, ^{ self->runControl(id, what); });
}

void SimulatorView::Session::keys(quint64 id, std::vector<KeyStroke> strokes)
{
    std::shared_ptr<Session> self = shared_from_this();
    dispatch_async(input, ^{ self->runKeys(id, strokes); });
}

void SimulatorView::Session::begin()
{
    {
        std::lock_guard<std::mutex> guard(lock);
        if (!owner)
            return;   // stopped before it began
    }
    Status status = Failed;
    QString message;
    @try {
        env = loadEnvironment(status, message);
    } @catch (NSException *exception) {
        message = raised(exception);
    }
    if (!env) {
        setStatus(status, message);
        setLooked();
        return;
    }
    uuid = [[NSUUID alloc] initWithUUIDString:udid.toNSString()];
    if (!uuid) {
        setStatus(NotFound, QStringLiteral("No simulated device has this identifier"));
        setLooked();
        return;
    }
    bootstrapTail = QByteArray("/") + uuid.UUIDString.UTF8String + "/data/var/run/launchd_bootstrap.plist";
    std::weak_ptr<Session> weak = shared_from_this();
    timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, control);
    dispatch_source_set_event_handler(timer, ^{
        if (std::shared_ptr<Session> session = weak.lock())
            session->poll();
    });
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 0), PollIntervalMs * NSEC_PER_MSEC,
                              PollIntervalMs * NSEC_PER_MSEC / 5);
    dispatch_resume(timer);
}

void SimulatorView::Session::poll()
{
    readDevice();
    setLooked();
}

// Reads the device's state, and attaches to its screen once it is booted.
void SimulatorView::Session::readDevice()
{
    @try {
        NSDictionary *devices = call<id>(env->deviceSet, "devicesByUDID");
        id device = [devices objectForKey:uuid];
        if (!device) {
            detach();
            setDeviceName(QString());
            setFrontApp(QString(), false);
            setStatus(NotFound, QStringLiteral("No simulated device has this identifier"));
            return;
        }
        if (const char *missing = firstMissing(device, {"name", "state", "io", "deviceType"})) {
            detach();
            setFrontApp(QString(), false);
            setStatus(Failed, lacks("device", missing));
            return;
        }
        setDeviceName(QString::fromNSString(call<id>(device, "name")));
        const unsigned long long state = call<unsigned long long>(device, "state");
        if (state != DeviceBooted) {
            detach();
            setFrontApp(QString(), false);
            setStatus(NotBooted, stateMessage(state));
            return;
        }
        followOrientation(device);
        followShown();
        followFrontApp();
        // A device that shut down and booted again between two polls has
        // another io client (measured: a reboot replaces it).
        id io = call<id>(device, "io");
        if (screen && io != screenIO) {
            detach();
            setStatus(Connecting, QStringLiteral("Waiting for the device's screen"));
        }
        // Of more than one main display, the one in use, which a foldable
        // device changes as it is folded and opened: attached again to it.
        // Asked at each poll, not when the screens' properties change, which
        // they do 0.1 to 0.4 s before display info has it (measured). Also
        // attached again when display info names the one attached to but not
        // as attached, primary or not: it had not said at the attach, which
        // then took the first for the primary one (measured: with that
        // answer withheld while the device was open, a tap on the inner
        // screen missed).
        if (screen && mainDisplayIDs.size() > 1) {
            uint64_t inUse = 0;
            bool primary = true;
            if (askDisplayInUse(device, DisplayInfoTimeoutMs, inUse, primary)
                && (inUse != attachedID || primary != attachedPrimary)
                && std::find(mainDisplayIDs.begin(), mainDisplayIDs.end(), inUse) != mainDisplayIDs.end())
                detach();
        }
        if (!screen && following)
            attach(device, io);
    } @catch (NSException *exception) {
        detach();
        setFrontApp(QString(), false);
        setStatus(Failed, raised(exception));
    }
}

// How the device is held, which another tool can change too: backboardd's
// notify state, which has the new orientation by the time the orientation
// service answers a turn (measured, 8 of 8). Published only when it has
// changed since the last read, so that a read made before a turn this view
// made does not undo the turn it published (rotate()). A device laid flat
// is drawn as it was held last. A foldable device turned by Device Hub's
// orientation picker leaves that state as it was (measured, 27.1), so only
// its turns made here, which keep the state in step (rotate()), are
// followed.
void SimulatorView::Session::followOrientation(id device)
{
    if (!answers(device, "darwinNotificationGetState:name:error:"))
        return;
    unsigned long long state = 0;
    NSError *error = nil;
    if (!call<BOOL>(device, "darwinNotificationGetState:name:error:", &state, @(OrientationState), &error)
        || state == orientationState)
        return;
    orientationState = state;
    Orientation orientation;
    if (orientationFromState(state, orientation))
        setOrientation(orientation);
}

// Which app is in front on the booted device. Its processes are this Mac's,
// children of its launchd_sim, with task roles: the app shown had on-screen
// focal UI, the apps sent to the background darwin background (measured,
// 27.0). SpringBoard and the keyboard's InputUI have focal UI too, so only
// an app a home screen shows counts (homeScreenName). With none, its home
// screen is taken to show as long as anything has focal UI, as SpringBoard
// had; with nothing, what is in front is not known. About
// 0.1 ms for the 200 processes of a device (measured), at each poll; no
// timer or thread of its own.
void SimulatorView::Session::followFrontApp()
{
    if (!isLaunchd(launchd, bootstrapTail)) {
        launchd = 0;
        if (launchdRetry > 0) {
            --launchdRetry;
            setFrontApp(QString(), false);
            return;
        }
        launchd = findLaunchd(bootstrapTail);
        if (!launchd) {
            launchdRetry = LaunchdRetryPolls;
            setFrontApp(QString(), false);
            return;
        }
    }
    if (children.size() < 256)
        children.resize(256);
    int count = proc_listchildpids(launchd, children.data(), int(children.size() * sizeof(pid_t)));
    if (count >= int(children.size())) {
        children.resize(2 * size_t(count));
        count = proc_listchildpids(launchd, children.data(), int(children.size() * sizeof(pid_t)));
    }
    bool focal = false;
    QStringList names;
    for (int i = 0; i < count; ++i) {
        errno = 0;
        if (getpriority(PrioDarwinRole, children[size_t(i)]) != RoleFocalUI || errno)
            continue;
        focal = true;
        char path[PROC_PIDPATHINFO_MAXSIZE];
        if (proc_pidpath(children[size_t(i)], path, sizeof path) <= 0)
            continue;
        const QFileInfo executable(QString::fromUtf8(path));
        const QString bundle = executable.path();
        if (!bundle.endsWith(QLatin1String(".app")))
            continue;   // an extension's, or a daemon's
        auto known = appNames.constFind(bundle);
        if (known == appNames.constEnd()) {
            if (appNames.size() > 64)
                appNames.clear();
            known = appNames.insert(bundle, homeScreenName(bundle));
        }
        if (!known.value().isEmpty())
            names.append(known.value());
    }
    names.removeDuplicates();
    names.sort(Qt::CaseInsensitive);
    setFrontApp(names.join(QStringLiteral(", ")), focal && names.isEmpty());
}

// Finds the device's main display and registers for its callbacks. The
// status is Connecting or Live afterwards, or Failed with what is missing.
// The masked surface, which has the screen's rounded corners, see-through
// outside them, is drawn when the display has one the view can draw;
// otherwise the plain one.
//
// A foldable device has two main displays, its inner screen first, then
// its cover screen, the primary one, and uses one at a time: the cover
// screen while it is folded, the inner screen while it is open, the other
// staying dark (all measured). Of more than one, the display attached to
// is the one the display info service says is in use; the first, as for
// one, should it not say, until it does (poll). A display that is not the
// primary one is taken to be as the inner screen was measured: it runs
// across the device, so the device is held a quarter turn differently as it
// runs (asSeenOn()), and it is on a touch screen of its own, the
// digitizer's target its screen ID (the device's touch screen for target 3
// is bound to display 3; 0 and 1 touched the cover screen). Like any
// screen, it is touched at ratios of its own upright screen, not of its
// content (measured in all four ways).
void SimulatorView::Session::attach(id device, id io)
{
    if (!answers(io, "ioPorts")) {
        setStatus(Failed, lacks("io client", "-ioPorts"));
        return;
    }
    NSMutableArray *mains = [NSMutableArray array];
    bool anyDisplay = false;
    for (id port in (NSArray *)call<id>(io, "ioPorts")) {
        if (!answers(port, "descriptor"))
            continue;
        id descriptor = call<id>(port, "descriptor");
        if (!answers(descriptor, "framebufferSurface") || !answers(descriptor, "state"))
            continue;
        anyDisplay = true;
        // Sent, not read with key-value coding, which the remote display refuses.
        id displayState = call<id>(descriptor, "state");
        if (answers(displayState, "displayClass") && call<unsigned short>(displayState, "displayClass") == MainDisplayClass)
            [mains addObject:descriptor];
    }
    if (!anyDisplay) {
        setStatus(Failed, lacks("display", "-framebufferSurface or -state"));
        return;
    }
    if (!mains.count) {
        setStatus(Connecting, QStringLiteral("Waiting for the device's screen"));
        return;
    }
    id display = [mains objectAtIndex:0];
    uint64_t displayID = 0;
    bool primary = true;
    Posture screenPosture = NoPosture;
    mainDisplayIDs.clear();
    if (mains.count > 1) {
        for (id candidate in mains)
            mainDisplayIDs.push_back(screenID(candidate));
        // Just after a boot, the service took 1.7 s to answer (measured).
        uint64_t inUse = 0;
        bool inUsePrimary = true;
        if (askDisplayInUse(device, ServiceTimeoutMs, inUse, inUsePrimary)) {
            for (NSUInteger i = 0; i < mains.count; ++i) {
                if (mainDisplayIDs[i] == inUse) {
                    display = [mains objectAtIndex:i];
                    primary = inUsePrimary;
                    screenPosture = primary ? Folded : Unfolded;
                    break;
                }
            }
        }
        displayID = screenID(display);
    }
    // A screen other than the primary one is drawn as its content is
    // turned, read here and at each poll after (followShown()): Device
    // Hub's orientation picker turns it without how the device is held
    // changing (followOrientation()), and an app that starts on the home
    // screen, which stays upright, turns it later.
    bool shownKnown = false;
    Orientation shown = Portrait;
    shownRead = 0;
    if (!primary && turnedAnew(shownTurn(display), shownRead))
        shownKnown = contentTurned(shownRead, shown);
    if (const char *missing = firstMissing(display, {"registerScreenCallbacksWithUUID:callbackQueue:frameCallback:"
                                                     "surfacesChangedCallback:propertiesChangedCallback:",
                                                     "unregisterScreenCallbacksWithUUID:"})) {
        setStatus(Failed, lacks("display", missing));
        return;
    }
    // Nil for a second or so after the device has booted (measured).
    IOSurfaceRef surface = (IOSurfaceRef)call<id>(display, "framebufferSurface");
    if (!surface) {
        setStatus(Connecting, QStringLiteral("Waiting for the device's screen"));
        return;
    }
    QString problem;
    if (!usableSurface(surface, problem)) {
        setStatus(Failed, problem);
        return;
    }
    // The same size and format as the plain one, alpha premultiplied, and
    // updated with it (all measured, CoreSimulator 1174.21).
    bool masked = false;
    if (answers(display, "maskedFramebufferSurface")) {
        auto maskedSurface = (IOSurfaceRef)call<id>(display, "maskedFramebufferSurface");
        if (maskedSurface && usableSurface(maskedSurface, problem)) {
            surface = maskedSurface;
            masked = true;
        }
    }
    id deviceType = call<id>(device, "deviceType");
    if (!answers(deviceType, "mainScreenScale")) {
        setStatus(Failed, lacks("device type", "-mainScreenScale"));
        return;
    }
    const double scale = call<float>(deviceType, "mainScreenScale");
    if (!(scale > 0)) {
        setStatus(Failed, QStringLiteral("CoreSimulator gives the device's screen no scale"));
        return;
    }
    const QSize surfaceSize(int(IOSurfaceGetWidth(surface)), int(IOSurfaceGetHeight(surface)));
    const std::array<qreal, 4> radii =
        masked ? displayCornerRadii(deviceType, display, surfaceSize, scale, mains.count == 1) : std::array<qreal, 4>{};

    // Live before the callbacks are registered, so that none is missed.
    const quint64 attachment = ++attachments;
    liveAttachment = attachment;
    {
        std::lock_guard<std::mutex> guard(lock);
        // Still published when the item was hidden and is shown again.
        CFRetain(surface);
        if (published.surface)
            CFRelease(published.surface);
        published.surface = surface;
        published.masked = masked;
        [device retain];
        [published.device release];
        published.device = device;
        [display retain];
        [published.display release];
        published.display = display;
        published.scale = scale;
        published.screenSize = surfaceSize;
        published.pointSize = QSizeF(published.screenSize) / scale;
        published.cornerRadii = radii;
        published.displayID = displayID;
        published.touchTarget = primary ? 0 : displayID;
        published.primary = primary;
        published.orientation = shownKnown ? shown : asSeenOn(published.held, primary);
        published.foldable = mains.count > 1;
        published.screenPosture = screenPosture;
        // Folded, it is no longer open by the angle set last.
        if (screenPosture == Folded)
            published.hingeDegrees = -1;
        published.status = Live;
        published.message.clear();
        postLocked();
    }
    screen = [display retain];
    screenIO = [io retain];
    attachedID = displayID;
    attachedPrimary = primary;
    token = [[NSUUID alloc] init];
    std::weak_ptr<Session> weak = shared_from_this();
    call<void>(display, "registerScreenCallbacksWithUUID:callbackQueue:frameCallback:"
                        "surfacesChangedCallback:propertiesChangedCallback:",
               token, frames,
               ^{
                   if (std::shared_ptr<Session> session = weak.lock())
                       session->frameArrived(attachment);
               },
               // The plain surface, then the masked one (measured).
               ^(id framebuffer, id maskedFramebuffer) {
                   if (std::shared_ptr<Session> session = weak.lock())
                       session->surfaceChanged(attachment, (IOSurfaceRef)framebuffer,
                                               (IOSurfaceRef)maskedFramebuffer);
               },
               ^(id) {});
}

// Control queue. Asks the display info service which of the device's
// displays is in use, waiting up to `timeoutMs`: true once it has said, with
// the display's screen ID and whether it is the primary display.
bool SimulatorView::Session::askDisplayInUse(id device, int64_t timeoutMs, uint64_t &displayID, bool &primary)
{
    if (!displayInfo)
        displayInfo = openService(device, DisplayInfoService, &Session::displayInfo, control);
    if (!displayInfo)
        return false;
    xpc_object_t request = displayInfoRequest(udid);
    __block bool said = false;
    __block uint64_t inUse = 0;
    __block bool inUsePrimary = false;
    const bool answered = sendAndWait(displayInfo, request, timeoutMs, ^(xpc_object_t answer) {
        said = displayInUse(answer, inUse, inUsePrimary);
    });
    xpc_release(request);
    if (!answered || !said)
        return false;
    displayID = inUse;
    primary = inUsePrimary;
    return true;
}

// Stops the screen's callbacks and closes the input. What was published
// stays until the caller publishes the next status.
void SimulatorView::Session::detach()
{
    if (!screen)
        return;
    liveAttachment = 0;
    @try {
        call<void>(screen, "unregisterScreenCallbacksWithUUID:", token);
    } @catch (NSException *) {
        // The display went with its device, and its callbacks with it.
    }
    [screen release];
    screen = nil;
    [screenIO release];
    screenIO = nil;
    [token release];
    token = nil;
    closeService(&Session::displayInfo);
    std::shared_ptr<Session> self = shared_from_this();
    dispatch_async(input, ^{ self->closeInput(); });
}

void SimulatorView::Session::shutDown()
{
    if (timer) {
        dispatch_source_cancel(timer);
        dispatch_release(timer);
        timer = nullptr;
    }
    detach();
    // Also when nothing is attached: an attach that failed after asking
    // display info leaves it open, and detach() then returns at once.
    closeService(&Session::displayInfo);
}

void SimulatorView::Session::setFollowing(bool on, quint64 request)
{
    following = on;
    asked = request;
    // Without the timer, begin() failed and there is nothing to start or
    // stop: what it said is so still.
    if (!timer)
        setLooked();
    else if (on)
        poll();
    else
        detach();
}

// What is published is so now: the item's last request has been looked at
// the device for.
void SimulatorView::Session::setLooked()
{
    std::lock_guard<std::mutex> guard(lock);
    if (published.looked == asked)
        return;
    published.looked = asked;
    postLocked();
}

void SimulatorView::Session::setDeviceName(const QString &name)
{
    std::lock_guard<std::mutex> guard(lock);
    if (name == published.deviceName)
        return;
    published.deviceName = name;
    postLocked();
}

void SimulatorView::Session::setFrontApp(const QString &app, bool homeScreen)
{
    std::lock_guard<std::mutex> guard(lock);
    if (app == published.frontApp && homeScreen == published.homeScreen)
        return;
    published.frontApp = app;
    published.homeScreen = homeScreen;
    postLocked();
}

void SimulatorView::Session::frameArrived(quint64 attachment)
{
    if (attachment != liveAttachment)
        return;
    std::lock_guard<std::mutex> guard(lock);
    if (published.status == Live)
        postLocked();
}

// The screen's surfaces, passed on registering, again with none when the
// screen is turned off and with new ones when it is turned on (all
// measured), or when it changes size. Surfaces are told apart by their ID,
// not by the object that wraps them. The kind drawn so far is kept while
// the screen has one of it.
void SimulatorView::Session::surfaceChanged(quint64 attachment, IOSurfaceRef framebuffer, IOSurfaceRef masked)
{
    if (attachment != liveAttachment)
        return;
    {
        std::lock_guard<std::mutex> guard(lock);
        // Again under the lock: the control queue attaching again meanwhile
        // publishes its own surface after this.
        if (attachment != liveAttachment)
            return;
        IOSurfaceRef surface = published.masked ? masked : framebuffer;
        QString ignored;
        if (surface && usableSurface(surface, ignored)) {
            if (published.status != Live || IOSurfaceGetID(surface) == IOSurfaceGetID(published.surface))
                return;
            CFRetain(surface);
            CFRelease(published.surface);
            published.surface = surface;
            published.screenSize = QSize(int(IOSurfaceGetWidth(surface)), int(IOSurfaceGetHeight(surface)));
            published.pointSize = QSizeF(published.screenSize) / published.scale;
            postLocked();
            return;
        }
    }
    // None, or one the view cannot draw: the control queue lets this screen
    // go and attaches again, which waits for a surface as after a boot, or
    // says what is wrong with the one there is.
    std::shared_ptr<Session> self = shared_from_this();
    dispatch_async(control, ^{
        if (self->liveAttachment == attachment) {
            self->detach();
            self->poll();
        }
    });
}

void SimulatorView::Session::personTouch(TouchPhase phase, QPointF ratio, SecondFinger second)
{
    if (phase == TouchPhase::Start) {
        QString ignored;
        if (!openInput(ignored))
            return;
    } else if (!touchDown) {
        return;   // its start was not sent
    }
    sendTouch(phase, ratio, false, Edge::None, second);
}

// A tap or a swipe, in ratios of the screen, start to end. The person's own
// touches wait on the queue meanwhile.
void SimulatorView::Session::runGesture(quint64 id, QPointF from, QPointF to, int durationMs, bool isTap)
{
    QString error;
    bool ok = false;
    if (touchDown) {
        error = QStringLiteral("The screen is being touched");
    } else if (openInput(error)) {
        if (sendTouch(TouchPhase::Start, from, false)) {
            if (isTap)
                usleep(TapHoldMs * 1000);
            else
                slide(from, to, durationMs, Edge::None);
            ok = sendTouch(TouchPhase::End, isTap ? from : to, true);
        }
        if (!ok)
            error = QStringLiteral("The device did not take the touch");
    }
    answer(id, ok, error);
}

// One of the device's controls, request `request` of the item. Like the
// gestures, it waits for the device, the person's touches waiting behind it.
void SimulatorView::Session::runControl(quint64 request, Control what)
{
    QString error;
    bool ok = false;
    id device = nil;
    {
        std::lock_guard<std::mutex> guard(lock);
        // Once the item has let go, it has told the caller that this was not
        // done, so it is not.
        if (owner)
            device = [[published.device retain] autorelease];
    }
    if (!device) {
        error = QStringLiteral("The device's screen is not live");
    } else {
        @try {
            switch (what) {
            case Control::Home:
                ok = pressButton(device, HomeUsage, error);
                break;
            case Control::Lock:
                ok = pressButton(device, LockUsage, error);
                break;
            case Control::VolumeUp:
                ok = pressButton(device, VolumeUpUsage, error);
                break;
            case Control::VolumeDown:
                ok = pressButton(device, VolumeDownUsage, error);
                break;
            case Control::RotateLeft:
            case Control::RotateRight:
                ok = rotate(device, what == Control::RotateLeft, error);
                break;
            case Control::Shake:
                ok = shake(device, error);
                break;
            case Control::AppSwitcher:
                ok = openAppSwitcher(error);
                break;
            case Control::Fold:
                ok = setHinge(device, FoldedDegrees, error);
                break;
            case Control::HalfOpen:
                ok = setHinge(device, HalfOpenDegrees, error);
                break;
            case Control::Open:
                ok = setHinge(device, OpenDegrees, error);
                break;
            }
        } @catch (NSException *exception) {
            error = raised(exception);
        }
    }
    answer(request, ok, error);
}

// Presses the button with HID `usage` and lets it go ButtonHoldMs later;
// true once the device has both.
bool SimulatorView::Session::pressButton(id device, uint64_t usage, QString &error)
{
    if (!buttonService) {
        buttonService = openService(device, ButtonService, &Session::buttonService, input);
        // Messages wait while a connection is made: a press sent at once on
        // a new one reached the device 1 ms before its release (measured).
        // A barrier answered first gives the press its whole length.
        if (buttonService && !buttonBarrier(buttonService, usage))
            closeService(&Session::buttonService);
    }
    if (!buttonService) {
        error = QStringLiteral("The device's button service cannot be reached");
        return false;
    }
    xpc_object_t press = buttonMessage(ConsumerPage, usage, true, false);
    xpc_connection_send_message(buttonService, press);
    xpc_release(press);
    usleep(ButtonHoldMs * 1000);
    xpc_object_t release = buttonMessage(ConsumerPage, usage, false, false);
    xpc_connection_send_message(buttonService, release);
    xpc_release(release);
    const bool ok = buttonBarrier(buttonService, usage);
    if (!ok)
        error = QStringLiteral("The device did not take the press");
    return ok;
}

// Keys typed on the device's hardware keyboard, request `request` of the
// item. Like the gestures, it waits for the device, the person's touches
// waiting behind it.
void SimulatorView::Session::runKeys(quint64 request, const std::vector<KeyStroke> &strokes)
{
    QString error;
    bool ok = false;
    id device = nil;
    {
        std::lock_guard<std::mutex> guard(lock);
        if (owner)
            device = [[published.device retain] autorelease];
    }
    if (!device) {
        error = QStringLiteral("The device's screen is not live");
    } else {
        @try {
            ok = typeKeys(device, strokes, error);
        } @catch (NSException *exception) {
            error = raised(exception);
        }
    }
    answer(request, ok, error);
}

// Presses each of `strokes` and lets it go, Shift down before the key and up
// after it when the stroke needs it; true once the device has them all. Long
// text takes a while, 80 ms a key: once the item has let go, or the screen is
// no longer live, the keys left are not pressed.
bool SimulatorView::Session::typeKeys(id device, const std::vector<KeyStroke> &strokes, QString &error)
{
    if (!keyboardService) {
        keyboardService = openService(device, KeyboardService, &Session::keyboardService, input);
        // As for the buttons (pressButton): a barrier answered first, so the
        // first key is not cut short while the connection is made.
        if (keyboardService && !keyBarrier(keyboardService))
            closeService(&Session::keyboardService);
    }
    if (!keyboardService) {
        error = QStringLiteral("The device's keyboard service cannot be reached");
        return false;
    }
    const auto send = [this](uint64_t usage, bool down) {
        xpc_object_t message = keyMessage(usage, down, false);
        xpc_connection_send_message(keyboardService, message);
        xpc_release(message);
    };
    size_t typed = 0;
    for (const KeyStroke &stroke : strokes) {
        {
            std::lock_guard<std::mutex> guard(lock);
            if (!owner || !published.device)
                break;
        }
        if (stroke.shift)
            send(ShiftUsage, true);
        send(stroke.usage, true);
        usleep(KeyHoldMs * 1000);
        send(stroke.usage, false);
        if (stroke.shift)
            send(ShiftUsage, false);
        usleep(KeyGapMs * 1000);
        ++typed;
    }
    // Even when cut short: the keys sent are let go before this answers.
    const bool answered = keyBarrier(keyboardService);
    if (typed < strokes.size()) {
        error = QStringLiteral("The device's screen stopped being live after %1 of %2 keys")
                    .arg(typed)
                    .arg(strokes.size());
        return false;
    }
    if (!answered)
        error = QStringLiteral("The device did not take the keys");
    return answered;
}

// Turns the device a quarter to the left or right; true once it has turned,
// how it is held then published at once. The service names it in its
// answer, and also how it is held when not laid flat, which is what the
// picture follows.
//
// A foldable device keeps what the service is asked, and backboardd's state
// with it, but does not turn: what it shows stayed as it was, folded and
// open, an app or the home screen in front (measured, 27.1). It turns with
// Device Hub's orientation picker instead (turnFoldable()), set here to what
// the service answered, so that the service still keeps how the device is
// held, for its next turn and for followOrientation(). Should the picker not
// take it, the service is turned back.
bool SimulatorView::Session::rotate(id device, bool left, QString &error)
{
    if (!orientationService)
        orientationService = openService(device, OrientationService, &Session::orientationService, input);
    if (!orientationService) {
        error = QStringLiteral("The device's orientation service cannot be reached");
        return false;
    }
    // How the device is held once turned, as the service answers it; -1 when
    // it did not.
    const auto turnService = [this](bool towardLeft) {
        // {payload: {rotate: {_0: "left"}}}: the request, an enum case keyed
        // by its name, with its value as _0.
        xpc_object_t way = xpc_dictionary_create(nullptr, nullptr, 0);
        xpc_dictionary_set_string(way, "_0", towardLeft ? "left" : "right");
        xpc_object_t request = xpc_dictionary_create(nullptr, nullptr, 0);
        xpc_dictionary_set_value(request, "rotate", way);
        xpc_object_t message = xpc_dictionary_create(nullptr, nullptr, 0);
        xpc_dictionary_set_value(message, "payload", request);
        __block int turned = -1;
        const bool answered = sendAndWait(orientationService, message, ServiceTimeoutMs, ^(xpc_object_t reply) {
            Orientation orientation;
            if (orientationNamed(xpc_dictionary_get_string(reply, "currentDeviceNonFlatOrientation"), orientation)
                || orientationNamed(xpc_dictionary_get_string(reply, "currentDeviceOrientation"), orientation))
                turned = orientation;
        });
        xpc_release(message);
        xpc_release(request);
        xpc_release(way);
        return answered ? turned : -1;
    };
    const int turned = turnService(left);
    if (turned < 0) {
        error = QStringLiteral("The device did not turn");
        return false;
    }
    bool foldable;
    {
        std::lock_guard<std::mutex> guard(lock);
        foldable = published.foldable;
    }
    if (foldable && !turnFoldable(device, Orientation(turned), error)) {
        turnService(!left);
        return false;
    }
    setOrientation(Orientation(turned));
    return true;
}

// Has a foldable device held as `held`, as its cover screen runs, with
// Device Hub's orientation picker; true once the device has it. As for the
// hinge (setHinge()), the value goes first, then again as a barrier, and
// the connection is the same. What the device shows turns after that,
// within 0.3 s (measured, display info's orientation then named it).
bool SimulatorView::Session::turnFoldable(id device, Orientation held, QString &error)
{
    if (!foldableService)
        foldableService = openService(device, VendorDefinedService, &Session::foldableService, input);
    if (!foldableService) {
        error = QStringLiteral("The device's orientation picker cannot be reached");
        return false;
    }
    xpc_object_t value = pickerMessage(held, false);
    xpc_object_t barrier = pickerMessage(held, true);
    bool ok = false;
    if (!value || !barrier) {
        error = QStringLiteral("The device's orientation could not be written");
    } else {
        xpc_connection_send_message(foldableService, value);
        ok = sendAndWait(foldableService, barrier, ServiceTimeoutMs, nil);
        if (!ok)
            error = QStringLiteral("The device did not take its orientation");
    }
    if (value)
        xpc_release(value);
    if (barrier)
        xpc_release(barrier);
    return ok;
}

// Sets a foldable device's hinge to `degrees`; true once the device has
// it, the angle then published. The angle goes first, then again as a
// barrier, which the service answers once it has both. The screen in use
// changes after that, and the next poll follows it (attach()).
bool SimulatorView::Session::setHinge(id device, int degrees, QString &error)
{
    if (!foldableService)
        foldableService = openService(device, VendorDefinedService, &Session::foldableService, input);
    if (!foldableService) {
        error = QStringLiteral("The device's hinge service cannot be reached");
        return false;
    }
    xpc_object_t angle = hingeMessage(degrees, false);
    xpc_object_t barrier = hingeMessage(degrees, true);
    bool ok = false;
    if (!angle || !barrier) {
        error = QStringLiteral("The hinge's angle could not be written");
    } else {
        xpc_connection_send_message(foldableService, angle);
        ok = sendAndWait(foldableService, barrier, ServiceTimeoutMs, nil);
        if (!ok)
            error = QStringLiteral("The device did not take the hinge's angle");
    }
    if (angle)
        xpc_release(angle);
    if (barrier)
        xpc_release(barrier);
    if (ok) {
        std::lock_guard<std::mutex> guard(lock);
        published.hingeDegrees = degrees;
        postLocked();
    }
    return ok;
}

bool SimulatorView::Session::shake(id device, QString &error)
{
    if (!answers(device, "postDarwinNotification:error:")) {
        error = lacks("device", "-postDarwinNotification:error:");
        return false;
    }
    NSError *failure = nil;
    if (call<BOOL>(device, "postDarwinNotification:error:", @(ShakeNotification), &failure))
        return true;
    error = QStringLiteral("The device could not be shaken: %1").arg(QString::fromNSString(failure.localizedDescription));
    return false;
}

// A finger swipes up from the bottom edge of what the screen shows and
// holds still there, which opens the app switcher. That edge is where the
// content has its bottom, as the main display says, which is not always the
// device's own bottom: an app turned with the device has its bottom on a
// side of the device's screen, and the home screen stays upright however
// the device is held. With an app turned to the left, a swipe from the
// device's own bottom edge did nothing, and one from the app's opened the
// switcher (measured).
bool SimulatorView::Session::openAppSwitcher(QString &error)
{
    id display = nil;
    Orientation turn;
    QSizeF points;
    {
        std::lock_guard<std::mutex> guard(lock);
        display = [[published.display retain] autorelease];
        turn = published.orientation;
        points = published.pointSize;
    }
    if (touchDown) {
        error = QStringLiteral("The screen is being touched");
        return false;
    }
    if (!display || points.isEmpty() || !openInput(error)) {
        if (error.isEmpty())
            error = QStringLiteral("The device's screen is not live");
        return false;
    }
    // As the picture is turned, should the display not say.
    contentTurned(shownTurn(display), turn);
    const QSizeF content = sideways(turn) ? points.transposed() : points;
    const QPointF from = toDevice(turn, QPointF(0.5, 1 - SwitcherStartPoints / content.height()));
    const QPointF to = toDevice(
        turn, QPointF(0.5, std::max(0.0, 1 - (SwitcherStartPoints + SwitcherRisePoints) / content.height())));
    const Edge edge = turn == LandscapeLeft        ? Edge::Left
                      : turn == LandscapeRight     ? Edge::Right
                      : turn == PortraitUpsideDown ? Edge::Top
                                                   : Edge::Bottom;
    bool ok = false;
    if (sendTouch(TouchPhase::Start, from, false, edge)) {
        slide(from, to, SwitcherMoveMs, edge);
        slide(to, to, SwitcherHoldMs, edge);   // held still, its place reported as it goes
        ok = sendTouch(TouchPhase::End, to, true, edge);
    }
    if (!ok)
        error = QStringLiteral("The device did not take the touch");
    return ok;
}

// Tells the item how its request went, unless it has let go of the session.
void SimulatorView::Session::answer(quint64 request, bool ok, const QString &error)
{
    std::lock_guard<std::mutex> guard(lock);
    if (SimulatorView *view = owner) {
        QMetaObject::invokeMethod(view, [view, request, ok, error] { view->finishRequest(request, ok, error); },
                                  Qt::QueuedConnection);
    }
}

// A way to send touches, opened now if none is: the digitizer service, else
// SimulatorKit's older client.
bool SimulatorView::Session::openInput(QString &error)
{
    if (digitizer || legacyClient)
        return true;
    id device = nil;
    QSizeF points;
    {
        std::lock_guard<std::mutex> guard(lock);
        device = [[published.device retain] autorelease];
        points = published.pointSize;
        touchTarget = published.touchTarget;
    }
    if (!device) {
        error = QStringLiteral("The device's screen is not live");
        return false;
    }
    @try {
        if (openDigitizer(device))
            return true;
        // SimulatorKit's older client sends to its target for the touch
        // screen (DigitizerTarget), taken to be the primary display's (not
        // measured).
        if (touchTarget != 0) {
            error = QStringLiteral("The device's digitizer service does not answer, and SimulatorKit's older input "
                                   "cannot touch this screen");
            return false;
        }
        return openLegacy(device, points, error);
    } @catch (NSException *exception) {
        error = raised(exception);
        return false;
    }
}

// Connects to the digitizer service in the device: true once it answers.
bool SimulatorView::Session::openDigitizer(id device)
{
    digitizer = openService(device, DigitizerService, &Session::digitizer, input);
    if (!digitizer)
        return false;
    if (digitizerBarrier())
        return true;
    closeService(&Session::digitizer);
    return false;
}

// A connection to `service` in the device, for `slot`, which the caller
// sets to it; null if there is none. Its event handler runs on `queue`, the
// one that uses the slot.
xpc_connection_t SimulatorView::Session::openService(id device, const char *service, xpc_connection_t Session::*slot,
                                                     dispatch_queue_t queue)
{
    if (!env->endpointFromPort || !env->enableSim2Host || !answers(device, "lookup:error:"))
        return nullptr;
    NSError *error = nil;
    const mach_port_t port = call<unsigned int>(device, "lookup:error:", @(service), &error);
    if (port == MACH_PORT_NULL)
        return nullptr;
    // The endpoint takes over the send right the lookup gave (measured), so
    // the port is not deallocated here.
    xpc_object_t endpoint = env->endpointFromPort(port, 0, 0);
    if (!endpoint)
        return nullptr;
    xpc_connection_t connection = xpc_connection_create_from_endpoint((xpc_endpoint_t)endpoint);
    xpc_release(endpoint);
    env->enableSim2Host(connection);
    xpc_connection_set_target_queue(connection, queue);
    std::weak_ptr<Session> weak = shared_from_this();
    const void *identity = connection;
    xpc_connection_set_event_handler(connection, ^(xpc_object_t event) {
        // The services send nothing unasked: this is an error, the connection
        // is gone, and the next request opens another.
        if (xpc_get_type(event) != XPC_TYPE_ERROR)
            return;
        if (std::shared_ptr<Session> session = weak.lock()) {
            if ((const void *)(session.get()->*slot) == identity)
                session->closeService(slot);
        }
    });
    xpc_connection_resume(connection);
    return connection;
}

// Closes the connection in `slot`, if there is one. A finger on the screen
// goes with the digitizer's.
void SimulatorView::Session::closeService(xpc_connection_t Session::*slot)
{
    xpc_connection_t &connection = this->*slot;
    if (!connection)
        return;
    if (slot == &Session::digitizer)
        touchDown = false;
    xpc_connection_cancel(connection);
    xpc_release(connection);
    connection = nullptr;
}

bool SimulatorView::Session::openLegacy(id device, QSizeF points, QString &error)
{
    if (!loadSimulatorKit(env, error))
        return false;
    NSError *failure = nil;
    id client = call<id>([env->legacyClientClass alloc], "initWithDevice:error:", device, &failure);
    if (!client) {
        error = QStringLiteral("The device's digitizer service does not answer, and SimulatorKit's input fails: %1")
                    .arg(QString::fromNSString(failure.localizedDescription));
        return false;
    }
    legacyClient = client;
    legacyPoints = points;
    return true;
}

// Lifts a finger left on the screen, which held still on the home screen
// would start editing the icons, or a pinch's two, and closes every
// connection to the device.
void SimulatorView::Session::closeInput()
{
    if (touchDown)
        sendTouch(TouchPhase::End, touchRatio, false, Edge::None, touchSecond);
    touchDown = false;
    closeService(&Session::digitizer);
    closeService(&Session::buttonService);
    closeService(&Session::orientationService);
    closeService(&Session::foldableService);
    closeService(&Session::keyboardService);
    [legacyClient release];
    legacyClient = nil;
}

// Sends one phase of the finger's touch at `ratio` of the device's own
// screen, for a system gesture from `edge`; with `second`, of two fingers'
// touch, the other there, both put down, moved and lifted at once. With
// `confirm`, waits until the device has it, up to a second, and says whether
// it does; otherwise says whether it was sent.
bool SimulatorView::Session::sendTouch(TouchPhase phase, QPointF ratio, bool confirm, Edge edge, SecondFinger second)
{
    bool sent = false;
    if (digitizer) {
        const auto setPoint = [](xpc_object_t payload, const char *key, QPointF at) {
            xpc_object_t point = xpc_dictionary_create(nullptr, nullptr, 0);
            xpc_dictionary_set_double(point, "x", at.x());
            xpc_dictionary_set_double(point, "y", at.y());
            xpc_dictionary_set_value(payload, key, point);
            xpc_release(point);
        };
        xpc_object_t payload = xpc_dictionary_create(nullptr, nullptr, 0);
        setPoint(payload, "pointOne", ratio);
        // The key was read from the event's own code; an app in the device
        // had two touches of it, both lifted by one end, and also as the
        // connection closed without one (measured with the probe).
        if (second)
            setPoint(payload, "pointTwo", *second);
        xpc_dictionary_set_uint64(payload, "eventType", uint64_t(phase));
        xpc_dictionary_set_uint64(payload, "edge", uint64_t(edge));
        xpc_dictionary_set_uint64(payload, "target", touchTarget);
        xpc_object_t message = hidMessage(DigitizerService, "IndigoDigitizerEvent", false, payload);
        xpc_connection_send_message(digitizer, message);
        xpc_release(message);
        xpc_release(payload);
        sent = !confirm || digitizerBarrier();
    } else if (legacyClient) {
        const auto inPoints = [this](QPointF at) {
            return CGPointMake(at.x() * legacyPoints.width(), at.y() * legacyPoints.height());
        };
        CGPoint point = inPoints(ratio);
        CGPoint secondPoint = inPoints(second.value_or(QPointF()));
        // The function makes no message for a drag (measured: null, which
        // crashes SimulatorKit when sent); a move is another press where the
        // finger is, which the device takes as a move (measured). Its edge
        // is taken to be numbered as the digitizer service's (not measured).
        // A second point is a second finger, as the service's (measured).
        const NSUInteger type = phase == TouchPhase::End ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown;
        void *message = env->indigoMouse(&point, second ? &secondPoint : nullptr, DigitizerTarget, type,
                                         CGSizeMake(legacyPoints.width(), legacyPoints.height()), uint32_t(edge));
        if (message) {
            dispatch_semaphore_t done = confirm ? dispatch_semaphore_create(0) : nullptr;
            __block bool delivered = false;
            call<void>(legacyClient, "sendWithMessage:freeWhenDone:completionQueue:completion:", message, YES,
                       dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^(NSError *failure) {
                           delivered = failure == nil;
                           if (done)
                               dispatch_semaphore_signal(done);
                       });
            if (done) {
                sent = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, ConfirmTimeoutMs * NSEC_PER_MSEC)) == 0
                    && delivered;
                dispatch_release(done);
            } else {
                sent = true;
            }
        }
    }
    if (sent) {
        touchDown = phase != TouchPhase::End;
        touchRatio = ratio;
        touchSecond = second;
    }
    return sent;
}

// Moves the finger that is down from `from` to `to` over `durationMs`, a
// step at a time; with `from` and `to` the same, it holds still that long.
void SimulatorView::Session::slide(QPointF from, QPointF to, int durationMs, Edge edge)
{
    const int steps = std::max(1, durationMs / SwipeStepMs);
    for (int i = 1; i <= steps; ++i) {
        usleep(useconds_t(durationMs * 1000 / steps));
        sendTouch(TouchPhase::Move, from + (to - from) * (qreal(i) / steps), false, edge);
    }
}

// A key event with no key, which the digitizer service answers: true once it
// has, when it also has every touch sent before. Waits up to a second.
bool SimulatorView::Session::digitizerBarrier()
{
    xpc_object_t payload = xpc_dictionary_create(nullptr, nullptr, 0);
    xpc_dictionary_set_uint64(payload, "usageCode", 0);
    xpc_dictionary_set_uint64(payload, "state", 2);
    xpc_object_t message = hidMessage(DigitizerService, "IndigoKeyboardButtonEvent", true, payload);
    xpc_release(payload);
    const bool ok = sendAndWait(digitizer, message, ConfirmTimeoutMs, nil);
    xpc_release(message);
    return ok;
}

// Control queue, at each poll. A screen other than the primary one drawn
// as its content is turned now, when that has changed since it was last
// read (turnedAnew()); how the device is held stays, for the next turn to
// start from. Through what a turn publishes, so the touches, the app
// switcher and the corners follow it, and a finger or a pinch on the screen
// ends as for a turn.
void SimulatorView::Session::followShown()
{
    if (!screen || attachedPrimary || !turnedAnew(shownTurn(screen), shownRead))
        return;
    Orientation shown;
    if (!contentTurned(shownRead, shown))
        return;
    std::lock_guard<std::mutex> guard(lock);
    if (published.status != Live || published.primary || shown == published.orientation)
        return;
    published.orientation = shown;
    postLocked();
}

// `held`: how the device is held as its primary screen runs.
void SimulatorView::Session::setOrientation(Orientation held)
{
    std::lock_guard<std::mutex> guard(lock);
    published.held = held;
    const Orientation orientation = asSeenOn(held, published.primary);
    if (orientation == published.orientation)
        return;
    published.orientation = orientation;
    postLocked();
}

// Any status but Live takes the screen away.
void SimulatorView::Session::setStatus(Status status, const QString &message)
{
    std::lock_guard<std::mutex> guard(lock);
    bool changed = status != published.status || message != published.message;
    published.status = status;
    published.message = message;
    if (status != Live && published.surface) {
        CFRelease(published.surface);
        published.surface = nullptr;
        published.masked = false;
        [published.device release];
        published.device = nil;
        [published.display release];
        published.display = nil;
        published.screenSize = QSize();
        published.pointSize = QSizeF();
        published.cornerRadii = {};
        published.scale = 0;
        published.displayID = 0;
        published.touchTarget = 0;
        published.primary = true;
        published.orientation = published.held;
        published.screenPosture = NoPosture;
        changed = true;
    }
    if (changed)
        postLocked();
}

// Has the item pull what was published: once, however often this is asked
// before it gets to it.
void SimulatorView::Session::postLocked()
{
    if (!owner || postPending)
        return;
    postPending = true;
    SimulatorView *view = owner;
    const quint64 generation = this->generation;
    QMetaObject::invokeMethod(view, [view, generation] { view->pull(generation); }, Qt::QueuedConnection);
}

// ---- the item ----------------------------------------------------------------------

SimulatorView::SimulatorView(QQuickItem *parent)
    : TouchScreenItem(Qt::AltModifier, parent),
      m_statusMessage(QStringLiteral("No device identifier is set"))
{
    setFlag(ItemHasContents, true);
    m_use.setSingleShot(true);
    connect(&m_use, &QTimer::timeout, this, &SimulatorView::followIfChanged);
}

SimulatorView::~SimulatorView()
{
    stopSession();
    if (m_surface)
        CFRelease(m_surface);
}

void SimulatorView::setUdid(const QString &udid)
{
    if (udid == m_udid)
        return;
    m_udid = udid;
    restart();
    emit udidChanged();
}

void SimulatorView::setActive(bool active)
{
    if (active == m_active)
        return;
    m_active = active;
    followIfChanged();
    redraw();
    emit activeChanged();
}

void SimulatorView::itemChange(ItemChange change, const ItemChangeData &value)
{
    TouchScreenItem::itemChange(change, value);
    if (change == ItemVisibleHasChanged) {
        followIfChanged();
        redraw();
    }
    // The level of the copy a small picture is drawn from (SurfaceNode)
    // depends on the window's pixels.
    if (change == ItemDevicePixelRatioHasChanged)
        update();
}

// Drawn anew as it shows again: a small picture is drawn from a copy
// (SurfaceNode), as old as the frame that last updated it, and no frame
// comes until the session has attached again, or at all while the screen
// stands still and was followed for an AI tool meanwhile.
void SimulatorView::redraw()
{
    if (shown())
        update();
}

// Tells the session when the item is shown or hidden, and when an AI tool
// uses the device meanwhile (follow()) and no longer does.
void SimulatorView::followIfChanged()
{
    const bool on = following();
    if (on == m_followed)
        return;
    m_followed = on;
    m_followedSince = ++m_nextRequest;
    if (m_session)
        m_session->follow(on, m_followedSince);
}

void SimulatorView::follow(bool use, const QJSValue &callback)
{
    const quint64 id = ++m_nextRequest;
    m_follows.emplace(id, Follow{use, callback});
    const int ms = use ? FollowAfterUseMs : FollowAfterLookMs;
    if (m_use.remainingTime() < ms)
        m_use.start(ms);
    // Looked at now, also when it is followed already, not at the next poll:
    // the device may have been folded, or shut down, since the last.
    if (m_followed && m_session)
        m_session->follow(true, id);
    else
        followIfChanged();
    // Now, if there is no device to look at.
    QMetaObject::invokeMethod(this, &SimulatorView::answerFollows, Qt::QueuedConnection);
    QTimer::singleShot(FollowWaitMs, this, [this, id] {
        const auto it = m_follows.find(id);
        if (it == m_follows.end())
            return;
        const QJSValue late = it->second.callback;
        m_follows.erase(it);
        // Not looked at in all that time: not current until it has been.
        if (m_looked < id)
            m_followedSince = qMax(m_followedSince, id);
        late.call();
    });
}

void SimulatorView::answerFollows()
{
    std::vector<QJSValue> answered;
    for (auto it = m_follows.begin(); it != m_follows.end();) {
        const bool waits = m_session && (it->first > m_looked || (it->second.use && m_status == Connecting));
        if (waits) {
            ++it;
        } else {
            answered.push_back(it->second.callback);
            it = m_follows.erase(it);
        }
    }
    // An answer may let go of this item, or call follow() again.
    const QPointer<SimulatorView> self(this);
    for (const QJSValue &callback : answered) {
        if (self)
            callback.call();
    }
}

void SimulatorView::restart()
{
    stopSession();
    // What tap(), swipe() and the controls still wait for was meant for the
    // device before.
    for (const auto &entry : m_requests)
        failRequest(entry.first, QStringLiteral("The view was switched to another device"));
    Status status = Connecting;
    QString message = QStringLiteral("Looking for the device");
    if (QQuickWindow::graphicsApi() != QSGRendererInterface::Metal) {
        status = Failed;
        message = QStringLiteral("The window does not draw with Metal, which this view needs");
    } else if (m_udid.isEmpty()) {
        status = NotFound;
        message = QStringLiteral("No device identifier is set");
    } else {
        m_followed = following();
        m_followedSince = ++m_nextRequest;
        m_looked = 0;
        m_session = std::make_shared<Session>(this, m_udid, ++m_generation, m_followed, m_followedSince);
        m_session->start();
    }
    takeState(status, message, QString(), QSize(), QSizeF(), {}, Portrait, 0, false, NoPosture, nullptr, false,
              QString(), false);
}

void SimulatorView::stopSession()
{
    if (!m_session)
        return;
    m_session->stop();
    m_session.reset();
    forgetTouch();   // the session lifts the finger, or a pinch's two, as it ends
}

// What the session published, posted by Session::postLocked().
void SimulatorView::pull(quint64 generation)
{
    if (!m_session || m_session->generation != generation)
        return;
    Status status;
    QString message;
    QString deviceName;
    QSize screenSize;
    QSizeF pointSize;
    std::array<qreal, 4> cornerRadii;
    Orientation orientation;
    int displayId;
    bool foldable;
    Posture posture;
    IOSurfaceRef surface;
    bool masked;
    QString frontApp;
    bool homeScreen;
    {
        Session &session = *m_session;
        std::lock_guard<std::mutex> guard(session.lock);
        session.postPending = false;
        status = session.published.status;
        message = session.published.message;
        deviceName = session.published.deviceName;
        screenSize = session.published.screenSize;
        pointSize = session.published.pointSize;
        cornerRadii = session.published.cornerRadii;
        orientation = session.published.orientation;
        displayId = int(session.published.displayID);
        foldable = session.published.foldable;
        posture = session.published.screenPosture;
        if (posture == Unfolded && session.published.hingeDegrees == HalfOpenDegrees)
            posture = HalfOpen;
        else if (posture == Unfolded && session.published.hingeDegrees == OpenDegrees)
            posture = Open;
        surface = session.published.surface;
        masked = session.published.masked;
        if (surface)
            CFRetain(surface);
        frontApp = session.published.frontApp;
        homeScreen = session.published.homeScreen;
        m_looked = session.published.looked;
    }
    takeState(status, message, deviceName, screenSize, pointSize, cornerRadii, orientation, displayId, foldable, posture,
              surface, masked, frontApp, homeScreen);
    answerFollows();
}

// Takes over `surface`, which the caller retained. `screenSize`,
// `pointSize` and `cornerRadii` are the screen's own, upright, and are kept
// as seen, turned as `orientation`.
// Every property is set before any signal is emitted: a handler may set
// `udid` again.
void SimulatorView::takeState(Status status, const QString &message, const QString &deviceName, const QSize &screenSize,
                              const QSizeF &pointSize, const std::array<qreal, 4> &cornerRadii,
                              Orientation orientation, int displayId, bool foldable, Posture posture,
                              IOSurfaceRef surface, bool masked, const QString &frontApp, bool homeScreen)
{
    const bool newSurface = surface != m_surface;
    std::swap(surface, m_surface);
    m_surfaceMasked = masked;
    if (surface)
        CFRelease(surface);
    const QSize seenScreen = sideways(orientation) ? screenSize.transposed() : screenSize;
    const QSizeF seenPoints = sideways(orientation) ? pointSize.transposed() : pointSize;
    // Each corner of the picture has the radius of the corner of the
    // device's own screen that toDevice() puts there.
    std::array<qreal, 4> seenRadii;
    const QPointF seenCorners[4] = {{0, 0}, {1, 0}, {1, 1}, {0, 1}};
    for (int i = 0; i < 4; ++i) {
        const QPointF own = toDevice(orientation, seenCorners[i]);
        seenRadii[i] = cornerRadii[own.y() < 0.5 ? (own.x() < 0.5 ? 0 : 1) : (own.x() < 0.5 ? 3 : 2)];
    }
    const bool nameChanged = deviceName != m_deviceName;
    const bool screenChanged = seenScreen != m_screenSize;
    const bool pointsChanged = seenPoints != m_pointSize;
    const bool radiiChanged = seenRadii != m_cornerRadii;
    const bool turned = orientation != m_orientation;
    const bool displayChanged = displayId != m_displayId;
    const bool foldableChanged = foldable != m_foldable;
    const bool postureChanged = posture != m_posture;
    const bool statusChanged = status != m_status || message != m_statusMessage;
    const bool frontChanged = frontApp != m_frontApp || homeScreen != m_homeScreen;
    m_deviceName = deviceName;
    m_screenSize = seenScreen;
    m_pointSize = seenPoints;
    m_cornerRadii = seenRadii;
    m_orientation = orientation;
    m_displayId = displayId;
    m_foldable = foldable;
    m_posture = posture;
    m_status = status;
    m_statusMessage = message;
    m_frontApp = frontApp;
    m_homeScreen = homeScreen;
    // A pinch ends as the device is turned, folded or opened under it: its
    // fingers are where the screen was then.
    if (status != Live)
        endTouch();
    if (status != Live || turned || displayChanged)
        endPinch();
    // A new frame, or the device turned, needs drawing only where it can be
    // seen; a new surface needs a new texture either way.
    if (newSurface || shown())
        update();
    if (nameChanged)
        emit deviceNameChanged();
    if (screenChanged)
        emit screenSizeChanged();
    if (pointsChanged)
        emit pointSizeChanged();
    if (radiiChanged)
        emit cornerRadiiChanged();
    if (turned)
        emit orientationChanged();
    if (displayChanged)
        emit displayIdChanged();
    if (foldableChanged)
        emit this->foldableChanged();
    if (postureChanged)
        emit this->postureChanged();
    if (statusChanged)
        emit this->statusChanged();
    if (frontChanged)
        emit frontAppChanged();
}

// The point at ratio `seen` of the picture as a ratio of the device's own
// screen, which touches use.
QPointF SimulatorView::onDevice(QPointF seen) const
{
    return toDevice(m_orientation, seen);
}

QSGNode *SimulatorView::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *)
{
    // Render thread, the GUI thread blocked. The surface, which stays upright
    // however the device is held (measured), is drawn upright in a rectangle
    // of its own proportions, centred on the picture, and turned about that
    // centre: to the left (counter-clockwise) for a device turned to the left,
    // as the screen drawn runs (`orientation`).
    auto *turn = static_cast<QSGTransformNode *>(oldNode);
    const QRectF rect = screenRect();
    if (!m_surface || rect.isEmpty()) {
        delete turn;
        return nullptr;
    }
    if (!turn) {
        turn = new QSGTransformNode;
        turn->appendChildNode(new SurfaceNode(window()));
    }
    auto *node = static_cast<SurfaceNode *>(turn->firstChild());
    const QPointF centre = rect.center();
    const QSizeF upright = sideways(m_orientation) ? rect.size().transposed() : rect.size();
    const qreal scale = upright.width() * window()->effectiveDevicePixelRatio() / qreal(IOSurfaceGetWidth(m_surface));
    if (!node->setSurface(m_surface, m_surfaceMasked, scale)) {
        delete turn;
        return nullptr;
    }
    node->setRect(QRectF(centre - QPointF(upright.width() / 2, upright.height() / 2), upright));
    const float degrees = float(turnDegrees(m_orientation));
    QMatrix4x4 matrix;
    matrix.translate(float(centre.x()), float(centre.y()));
    matrix.rotate(degrees, 0, 0, 1);
    matrix.translate(float(-centre.x()), float(-centre.y()));
    turn->setMatrix(matrix);
    return turn;
}

void SimulatorView::sendTouch(TouchPhase phase, QPointF finger, SecondFinger second)
{
    m_session->touch(phase, finger, second);
    if (phase == TouchPhase::Start)
        emit inputSent();
}

void SimulatorView::expectTouch()
{
    m_session->expectTouch();
}

void SimulatorView::tap(qreal x, qreal y, const QJSValue &callback)
{
    startGesture(QPointF(x, y), QPointF(x, y), 0, true, callback);
}

void SimulatorView::swipe(qreal fromX, qreal fromY, qreal toX, qreal toY, int durationMs, const QJSValue &callback)
{
    startGesture(QPointF(fromX, fromY), QPointF(toX, toY), std::clamp(durationMs, 0, MaxSwipeMs), false, callback);
}

void SimulatorView::pressButton(Button button, const QJSValue &callback)
{
    switch (button) {
    case Home:
        startControl(Control::Home, callback);
        return;
    case Lock:
        startControl(Control::Lock, callback);
        return;
    case VolumeUp:
        startControl(Control::VolumeUp, callback);
        return;
    case VolumeDown:
        startControl(Control::VolumeDown, callback);
        return;
    }
    failRequest(addRequest(callback), QStringLiteral("The device has no such button"));
}

void SimulatorView::rotateLeft(const QJSValue &callback)
{
    startControl(Control::RotateLeft, callback);
}

void SimulatorView::rotateRight(const QJSValue &callback)
{
    startControl(Control::RotateRight, callback);
}

void SimulatorView::shake(const QJSValue &callback)
{
    startControl(Control::Shake, callback);
}

void SimulatorView::openAppSwitcher(const QJSValue &callback)
{
    startControl(Control::AppSwitcher, callback);
}

void SimulatorView::setPosture(Posture posture, const QJSValue &callback)
{
    Control control;
    switch (posture) {
    case Folded:
        control = Control::Fold;
        break;
    case HalfOpen:
        control = Control::HalfOpen;
        break;
    case Open:
        control = Control::Open;
        break;
    default:
        failRequest(addRequest(callback), QStringLiteral("A device can be set folded, half open or open only"));
        return;
    }
    if (m_status == Live && !m_foldable) {
        failRequest(addRequest(callback), QStringLiteral("The device has no hinge"));
        return;
    }
    startControl(control, callback);
}

void SimulatorView::typeText(const QString &text, const QJSValue &callback)
{
    startKeys(text, -1, 0, callback);
}

void SimulatorView::pressKey(Key key, int times, const QJSValue &callback)
{
    startKeys(QString(), key, times, callback);
}

int SimulatorView::untypableAt(const QString &text) const
{
    KeyStroke stroke;
    for (qsizetype i = 0; i < text.size(); ++i) {
        if (!keyStrokeFor(text.at(i), stroke))
            return int(i);
    }
    return -1;
}

// `text` typed, or `key`, a Key, pressed `times` times when it is not -1.
void SimulatorView::startKeys(const QString &text, int key, int times, const QJSValue &callback)
{
    const quint64 id = addRequest(callback);
    std::vector<KeyStroke> strokes;
    QString error;
    if (m_status != Live) {
        error = QStringLiteral("The device's screen is not live");
    } else if (key >= 0) {
        const uint8_t usage = keyUsage(Key(key));
        if (usage == 0)
            error = QStringLiteral("The keyboard has no such key");
        else if (times < 1 || times > MaxKeyTimes)
            error = QStringLiteral("A key is pressed 1 to %1 times").arg(MaxKeyTimes);
        else
            strokes.assign(size_t(times), KeyStroke{usage, false});
    } else if (text.isEmpty()) {
        error = QStringLiteral("There is nothing to type");
    } else if (const int at = untypableAt(text); at >= 0) {
        error = QStringLiteral("No key of a U.S. keyboard types the character at %1 of the text").arg(at);
    } else {
        for (qsizetype i = 0; i < text.size(); ++i) {
            // A line break written "\r\n" is one Return.
            if (text.at(i) == u'\r' && i + 1 < text.size() && text.at(i + 1) == u'\n')
                continue;
            KeyStroke stroke;
            keyStrokeFor(text.at(i), stroke);
            strokes.push_back(stroke);
        }
    }
    if (!error.isEmpty()) {
        failRequest(id, error);
        return;
    }
    m_session->keys(id, std::move(strokes));
    emit inputSent();
}

void SimulatorView::saveScreenshot(const QJSValue &callback)
{
    const quint64 id = addRequest(callback);
    if (m_status != Live || !m_surface || !isCurrent()) {
        failRequest(id, QStringLiteral("The device's screen is not live"));
        return;
    }
    // A folder of CRT Plus's own in the user's temp folder, which macOS
    // empties of old files by itself, as the browser panes' screenshots are.
    QString folder;
    @autoreleasepool {
        folder = QDir(QString::fromNSString(NSTemporaryDirectory())).filePath(QStringLiteral("CRTPlus"));
    }
    const QString path = QDir(folder).filePath(
        QStringLiteral("simulator-%1-%2.png")
            .arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss-zzz")),
                 QUuid::createUuid().toString(QUuid::Id128).left(8)));
    // The frame as it is now, turned as it is drawn now: read and written
    // off the GUI thread, the surface kept meanwhile.
    IOSurfaceRef surface = m_surface;
    CFRetain(surface);
    const bool masked = m_surfaceMasked;
    const int degrees = turnDegrees(m_orientation);
    const QSizeF points = m_pointSize;
    const QPointer<SimulatorView> view(this);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        QString error;
        QSize size;
        const bool ok = writeScreenshot(surface, masked, degrees, path, size, error);
        CFRelease(surface);
        // The item lives on the GUI thread, so whether it still does is
        // asked there.
        QMetaObject::invokeMethod(
            QCoreApplication::instance(),
            [view, id, ok, error, path, size, points] {
                if (!view)
                    return;
                QVariantMap result;
                if (ok) {
                    result = {{QStringLiteral("path"), path},
                              {QStringLiteral("width"), size.width()},
                              {QStringLiteral("height"), size.height()},
                              {QStringLiteral("pointWidth"), points.width()},
                              {QStringLiteral("pointHeight"), points.height()}};
                }
                view->finishRequest(id, ok, error, result);
            },
            Qt::QueuedConnection);
    });
}

// Keeps `callback` until the request it is for is answered (finishRequest()).
quint64 SimulatorView::addRequest(const QJSValue &callback)
{
    const quint64 id = ++m_nextRequest;
    m_requests.emplace(id, callback);
    return id;
}

// Answers request `id` with `error` from the event loop, as the session's
// answers come, never from within the call that made it.
void SimulatorView::failRequest(quint64 id, const QString &error)
{
    QMetaObject::invokeMethod(this, [this, id, error] { finishRequest(id, false, error); }, Qt::QueuedConnection);
}

// `from` and `to` in points of the picture as it is seen.
void SimulatorView::startGesture(QPointF from, QPointF to, int durationMs, bool isTap, const QJSValue &callback)
{
    const quint64 id = addRequest(callback);
    const QRectF screen(QPointF(0, 0), m_pointSize);
    QString error;
    if (m_status != Live || !isCurrent())
        error = QStringLiteral("The device's screen is not live");
    else if (!screen.contains(from) || !screen.contains(to))
        error = QStringLiteral("The point is outside the screen, which is %1 by %2 points")
                    .arg(m_pointSize.width())
                    .arg(m_pointSize.height());
    if (!error.isEmpty()) {
        failRequest(id, error);
        return;
    }
    const auto ratio = [this](QPointF point) {
        return onDevice(QPointF(point.x() / m_pointSize.width(), point.y() / m_pointSize.height()));
    };
    m_session->gesture(id, ratio(from), ratio(to), durationMs, isTap);
    emit inputSent();
}

void SimulatorView::startControl(Control control, const QJSValue &callback)
{
    const quint64 id = addRequest(callback);
    if (m_status != Live) {
        failRequest(id, QStringLiteral("The device's screen is not live"));
        return;
    }
    m_session->controlDevice(id, control);
    emit inputSent();
}

void SimulatorView::finishRequest(quint64 id, bool ok, const QString &error, const QVariantMap &result)
{
    const auto it = m_requests.find(id);
    if (it == m_requests.end())
        return;   // answered already, by restart()
    const QJSValue callback = it->second;
    m_requests.erase(it);
    QJSEngine *engine = qjsEngine(this);
    if (callback.isCallable() && engine)
        callback.call({QJSValue(ok), QJSValue(error), engine->toScriptValue(result)});
}

// ---- the devices -------------------------------------------------------------------

// What SimulatorDevices' background work posts its results through, kept by
// that work: it reaches the object only while it lives.
struct SimulatorDevices::Link
{
    std::mutex lock;
    SimulatorDevices *owner = nullptr;   // null once destroyed

    // Any thread: `result` runs on the GUI thread with the object, unless it
    // is destroyed first.
    template <typename Result>
    void post(Result result)
    {
        std::lock_guard<std::mutex> guard(lock);
        if (SimulatorDevices *devices = owner)
            QMetaObject::invokeMethod(devices, [devices, result] { result(devices); }, Qt::QueuedConnection);
    }
};

namespace {

// The product family the system numbers 1 (measured: the handheld devices;
// 2 is the tablets).
const int HandheldFamily = 1;

dispatch_queue_t toolQueue()
{
    return dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
}

// Serial: appearances are set in the order asked, so a device ends with the
// one asked for last. Kept for the process.
dispatch_queue_t appearanceQueue()
{
    static dispatch_queue_t queue = dispatch_queue_create(
        "crtplus.simulatordevices.appearance",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    return queue;
}

// Serial: audio inputs are looked up and set in the order asked, so a device
// ends with the one asked for last, and a lookup has the sets asked before
// it. Kept for the process.
dispatch_queue_t audioQueue()
{
    static dispatch_queue_t queue = dispatch_queue_create(
        "crtplus.simulatordevices.audio",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    return queue;
}

// ---- a device's audio input
//
// CoreSimulator routes a device's sound to and from the Mac's audio devices
// through one of the device's io ports, "com.apple.CoreSimulator.Audio.
// HostRoute". Its descriptor (protocol SimAudioHostRoutable) lists the Mac's
// audio devices (-availableHostDevices, each a SimAudioHostDevice), says
// which one the device's input uses (-guestInputHostDeviceUID), and routes it
// to another (the selector below). Read from CoreSimulator 1174.21's
// protocols, and measured: a route set so is what `xcrun simctl io <udid>
// enumerate` gives as "Guest Audio Input"; it works shut down as well as
// booted, and the device keeps it across a boot (CoreSimulator saves it in
// the device's data); on a booted device it takes at once (a tone played into
// the input chosen reached a recording on the device, and was gone from it
// once the default was set again).

// The uid the route takes and gives for the Mac's default device, whichever
// that is at the time (measured: what -guestInputHostDeviceUID gives while
// `simctl io enumerate` says "Default Host Audio Device", which setting it
// gives). CoreSimulator exports no name for it.
NSString *const HostDefaultAudioUid = @"__sim__hostUseSystemDefaultDeviceUID";
// The device's input, as a scope of the route, and as a bit of a Mac's
// device's -scope and -isDefaultInScopes (measured: scope 1 routed the
// device's input; the Mac's microphones have scope 1, its speakers 2, a
// device with both 3, and its default input has 1 in -isDefaultInScopes).
const unsigned long long AudioInputScope = 1;
const char *const AudioRouteSelector = "routeGuestDeviceScope:toHostDeviceUID:completionQueue:completionHandler:";
// How long the route's answer is waited for (measured: it came in 2 ms).
const int64_t AudioRouteTimeoutMs = 10000;

QString audioLacks(const char *what, const char *selector)
{
    return QStringLiteral("CoreSimulator's %1 has no %2, which choosing the device's audio input needs")
        .arg(QLatin1String(what), QLatin1String(selector));
}

// The audio queue, in an autorelease pool. Device `udid`'s audio route, or
// nil, with why.
id audioRouteOf(const QString &udid, QString &error)
{
    SimulatorView::Status status = SimulatorView::Failed;
    Environment *env = loadEnvironment(status, error);
    if (!env)
        return nil;
    error.clear();
    NSUUID *uuid = [[[NSUUID alloc] initWithUUIDString:udid.toNSString()] autorelease];
    id device = uuid ? [(NSDictionary *)call<id>(env->deviceSet, "devicesByUDID") objectForKey:uuid] : nil;
    if (!device) {
        error = QStringLiteral("No simulated device has this identifier");
        return nil;
    }
    if (!answers(device, "io")) {
        error = audioLacks("device", "-io");
        return nil;
    }
    id io = call<id>(device, "io");
    if (!answers(io, "ioPorts")) {
        error = audioLacks("device's io", "-ioPorts");
        return nil;
    }
    // Known by what it does rather than by its port's name (measured: no
    // other port's descriptor answers the route's selector).
    for (id port in (NSArray *)call<id>(io, "ioPorts")) {
        id descriptor = answers(port, "descriptor") ? call<id>(port, "descriptor") : nil;
        if (!answers(descriptor, AudioRouteSelector))
            continue;
        if (const char *missing = firstMissing(descriptor, {"availableHostDevices", "guestInputHostDeviceUID"})) {
            error = audioLacks("audio route", missing);
            return nil;
        }
        return descriptor;
    }
    error = QStringLiteral("CoreSimulator gives the device no audio route, which choosing its audio input needs");
    return nil;
}

// The audio queue, in an autorelease pool. What `route` says now, as
// SimulatorDevices::audioInputFinished() gives it.
QVariantMap audioStateOf(id route)
{
    QVariantList inputs;
    QStringList seen;
    for (id host in (NSArray *)call<id>(route, "availableHostDevices")) {
        if (!answers(host, "uniqueIdentifier"))
            continue;
        // An input has the input's scope; asked of a CoreSimulator that has
        // no scopes, input channels.
        const bool input = answers(host, "scope")
                               ? (call<unsigned long long>(host, "scope") & AudioInputScope) != 0
                               : answers(host, "inputChannels") && call<long long>(host, "inputChannels") > 0;
        const QString uid = QString::fromNSString(call<id>(host, "uniqueIdentifier"));
        if (!input || uid.isEmpty() || seen.contains(uid))
            continue;
        seen.append(uid);
        QString name = answers(host, "displayName") ? QString::fromNSString(call<id>(host, "displayName")) : QString();
        if (name.isEmpty() && answers(host, "name"))
            name = QString::fromNSString(call<id>(host, "name"));
        const bool macDefault = answers(host, "isDefaultInScopes")
                                && (call<unsigned long long>(host, "isDefaultInScopes") & AudioInputScope) != 0;
        inputs.append(QVariantMap{{QStringLiteral("uid"), uid},
                                  {QStringLiteral("name"), name.isEmpty() ? uid : name},
                                  {QStringLiteral("macDefault"), macDefault}});
    }
    QCollator collator;
    collator.setNumericMode(true);
    std::sort(inputs.begin(), inputs.end(), [&collator](const QVariant &a, const QVariant &b) {
        return collator.compare(a.toMap().value(QStringLiteral("name")).toString(),
                                b.toMap().value(QStringLiteral("name")).toString()) < 0;
    });
    const QString heard = QString::fromNSString(call<id>(route, "guestInputHostDeviceUID"));
    return {{QStringLiteral("input"), heard == QString::fromNSString(HostDefaultAudioUid) ? QString() : heard},
            {QStringLiteral("inputs"), inputs}};
}

// The audio queue. Routes `route`'s input to the Mac's input `uid`, or to
// the Mac's default input for "": "" once CoreSimulator says it did, else why
// not.
QString routeAudioInput(id route, const QString &uid)
{
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    // The block's, also should it answer after the wait has given up.
    __block QString failure;
    // Answered on another queue: this one waits.
    call<void>(route, AudioRouteSelector, AudioInputScope, uid.isEmpty() ? HostDefaultAudioUid : uid.toNSString(),
               dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(NSError *error) {
                   if (error)
                       failure = QString::fromNSString(error.localizedDescription);
                   dispatch_semaphore_signal(done);
               });
    const bool answered =
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, AudioRouteTimeoutMs * NSEC_PER_MSEC)) == 0;
    dispatch_release(done);
    if (!answered)
        return QStringLiteral("CoreSimulator did not answer");
    return failure.isEmpty() ? QString() : QStringLiteral("CoreSimulator: %1").arg(failure);
}

bool hasAudioInput(const QVariantMap &state, const QString &uid)
{
    for (const QVariant &input : state.value(QStringLiteral("inputs")).toList()) {
        if (input.toMap().value(QStringLiteral("uid")).toString() == uid)
            return true;
    }
    return false;
}

// The last line a tool printed, for an error; `fallback` if it printed none.
QString lastLine(const QByteArray &output, const QString &fallback)
{
    const QStringList lines = QString::fromUtf8(output).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (auto it = lines.crbegin(); it != lines.crend(); ++it) {
        const QString line = it->trimmed();
        if (!line.isEmpty())
            return line;
    }
    return fallback;
}

// Whether CoreSimulator has a system a device could run; true as well when
// it does not say.
bool hasRuntime(Environment *env)
{
    if (!answers(env->context, "supportedRuntimes"))
        return true;
    for (id runtime in (NSArray *)call<id>(env->context, "supportedRuntimes")) {
        if (!answers(runtime, "available") || call<BOOL>(runtime, "available"))
            return true;
    }
    return false;
}

// A global queue. The available devices of the selected Xcode, or why there
// are none, and what the person can set up then (SimulatorDevices::setup).
void listDevices(QVariantList &devices, QString &error, QVariantMap &setup)
{
    SimulatorView::Status status = SimulatorView::Failed;
    Environment *env = nullptr;
    bool runtimes = true;
    @try {
        env = loadEnvironment(status, error, &setup);
    } @catch (NSException *exception) {
        error = raised(exception);
    }
    if (!env)
        return;
    error.clear();
    @try {
        if (!answers(env->deviceSet, "availableDevices")) {
            error = lacks("device set", "-availableDevices");
            return;
        }
        for (id device in (NSArray *)call<id>(env->deviceSet, "availableDevices")) {
            if (firstMissing(device, {"UDID", "name", "state", "runtime", "deviceType"}))
                continue;
            id runtime = call<id>(device, "runtime");
            id deviceType = call<id>(device, "deviceType");
            QVariantMap entry;
            entry.insert(QStringLiteral("udid"), QString::fromNSString([call<id>(device, "UDID") UUIDString]));
            entry.insert(QStringLiteral("name"), QString::fromNSString(call<id>(device, "name")));
            entry.insert(QStringLiteral("os"), answers(runtime, "name")
                                                   ? QString::fromNSString(call<id>(runtime, "name")) : QString());
            const unsigned long long state = call<unsigned long long>(device, "state");
            entry.insert(QStringLiteral("booted"), state == DeviceBooted);
            entry.insert(QStringLiteral("booting"), state == DeviceBooting);
            entry.insert(QStringLiteral("handheld"), answers(deviceType, "productFamilyID")
                                                         && call<int>(deviceType, "productFamilyID") == HandheldFamily);
            entry.insert(QStringLiteral("model"), answers(deviceType, "identifier")
                                                      ? QString::fromNSString(call<id>(deviceType, "identifier"))
                                                      : QString());
            devices.append(entry);
        }
        if (devices.isEmpty())
            runtimes = hasRuntime(env);
    } @catch (NSException *exception) {
        devices.clear();
        error = raised(exception);
        return;
    }
    QCollator collator;
    collator.setNumericMode(true);
    std::sort(devices.begin(), devices.end(), [&collator](const QVariant &a, const QVariant &b) {
        const QVariantMap x = a.toMap(), y = b.toMap();
        const int os = collator.compare(x.value(QStringLiteral("os")).toString(), y.value(QStringLiteral("os")).toString());
        if (os != 0)
            return os < 0;
        return collator.compare(x.value(QStringLiteral("name")).toString(), y.value(QStringLiteral("name")).toString()) < 0;
    });
    if (devices.isEmpty()) {
        error = runtimes ? QStringLiteral("Xcode has no simulated device available")
                         : QStringLiteral("Xcode has no simulator runtime installed");
        setup = setupFor(runtimes ? QStringLiteral("noDevice") : QStringLiteral("noRuntime"), env->xcode, false);
    }
}

bool validUdid(const QString &udid)
{
    return !QUuid::fromString(udid).isNull();
}

} // namespace

SimulatorDevices::SimulatorDevices(QObject *parent)
    : QObject(parent),
      m_link(std::make_shared<Link>())
{
    m_link->owner = this;
}

SimulatorDevices::~SimulatorDevices()
{
    std::lock_guard<std::mutex> guard(m_link->lock);
    m_link->owner = nullptr;
}

void SimulatorDevices::refresh()
{
    if (m_refreshing) {
        m_refreshAgain = true;
        return;
    }
    m_refreshing = true;
    std::shared_ptr<Link> link = m_link;
    dispatch_async(toolQueue(), ^{
        QVariantList devices;
        QString error;
        QVariantMap setup;
        @autoreleasepool {
            listDevices(devices, error, setup);
        }
        link->post([devices, error, setup](SimulatorDevices *owner) { owner->takeDevices(devices, error, setup); });
    });
}

QString SimulatorDevices::replacedBy() const
{
    // A lookup may hold the lock for as long as CoreSimulator takes to answer.
    std::unique_lock<std::mutex> guard(environmentLock, std::try_to_lock);
    if (!guard.owns_lock() || loadedCoreSimulator.isEmpty())
        return {};
    const QString installed = installedCoreSimulator();
    return installed == loadedCoreSimulator ? QString() : installed;
}

void SimulatorDevices::openXcodeComponents(const QString &path)
{
    if (path.isEmpty())
        return;
    // With that Xcode, not the one the system gives xcode: links, should
    // there be more.
    [NSWorkspace.sharedWorkspace openURLs:@[[NSURL URLWithString:@"xcode://settings/components/addSimulator"]]
                     withApplicationAtURL:[NSURL fileURLWithPath:path.toNSString()]
                            configuration:[NSWorkspaceOpenConfiguration configuration]
                        completionHandler:nil];
}

void SimulatorDevices::takeDevices(const QVariantList &devices, const QString &error, const QVariantMap &setup)
{
    m_refreshing = false;
    m_devices = devices;
    m_error = error;
    m_setup = setup;
    m_loaded = true;
    emit devicesChanged();
    if (m_refreshAgain) {
        m_refreshAgain = false;
        refresh();
    }
}

void SimulatorDevices::boot(const QString &udid)
{
    if (!validUdid(udid)) {
        QMetaObject::invokeMethod(this, [this, udid] {
            emit bootFinished(udid, false, QStringLiteral("No simulated device has this identifier"));
        }, Qt::QueuedConnection);
        return;
    }
    std::shared_ptr<Link> link = m_link;
    const QByteArray device = udid.toUtf8();
    // A block keeps a reference parameter as a reference, to a string that may
    // be gone when it runs, so it gets its own copy.
    const QString id = udid;
    dispatch_async(toolQueue(), ^{
        QByteArray output;
        const int status = runTool({"/usr/bin/xcrun", "simctl", "boot", device}, true, output);
        // A device booted already is what was asked for: simctl then says
        // "Unable to boot device in current state: Booted" (measured, exit 149).
        const bool ok = status == 0 || output.contains("current state: Booted");
        const QString error = ok ? QString()
                            : status < 0 ? QStringLiteral("xcrun could not be run")
                                         : lastLine(output, QStringLiteral("xcrun simctl boot failed (%1)").arg(status));
        link->post([id, ok, error](SimulatorDevices *owner) { emit owner->bootFinished(id, ok, error); });
    });
}

void SimulatorDevices::shutdown(const QString &udid)
{
    if (!validUdid(udid)) {
        QMetaObject::invokeMethod(this, [this, udid] {
            emit shutdownFinished(udid, false, QStringLiteral("No simulated device has this identifier"));
        }, Qt::QueuedConnection);
        return;
    }
    std::shared_ptr<Link> link = m_link;
    const QByteArray device = udid.toUtf8();
    const QString id = udid;   // the block's own copy, as in boot()
    dispatch_async(toolQueue(), ^{
        QByteArray output;
        // Asked while the device boots, simctl shut it down once the boot
        // had returned (measured).
        const int status = runTool({"/usr/bin/xcrun", "simctl", "shutdown", device}, true, output);
        // A device shut down already is what was asked for: simctl then says
        // "Unable to shutdown device in current state: Shutdown" (measured,
        // exit 149).
        const bool ok = status == 0 || output.contains("current state: Shutdown");
        const QString error = ok ? QString()
                            : status < 0 ? QStringLiteral("xcrun could not be run")
                                         : lastLine(output, QStringLiteral("xcrun simctl shutdown failed (%1)").arg(status));
        link->post([id, ok, error](SimulatorDevices *owner) { emit owner->shutdownFinished(id, ok, error); });
    });
}

void SimulatorDevices::screenshot(const QString &udid, const QString &deviceName, int display)
{
    if (!validUdid(udid)) {
        QMetaObject::invokeMethod(this, [this, udid] {
            emit screenshotFinished(udid, false, QStringLiteral("No simulated device has this identifier"));
        }, Qt::QueuedConnection);
        return;
    }
    // Named as Simulator names its own, in a name the file system takes.
    QString name = deviceName.trimmed();
    name.replace(QLatin1Char('/'), QLatin1Char('-')).replace(QLatin1Char(':'), QLatin1Char('-'));
    const QString base = QStringLiteral("Simulator Screenshot - %1%2")
                             .arg(name.isEmpty() ? QString() : name + QStringLiteral(" - "),
                                  QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd 'at' HH.mm.ss")));
    const QDir desktop(QStandardPaths::writableLocation(QStandardPaths::DesktopLocation));
    QString path = desktop.filePath(base + QStringLiteral(".png"));
    for (int n = 2; QFileInfo::exists(path); ++n)
        path = desktop.filePath(QStringLiteral("%1 (%2).png").arg(base).arg(n));
    std::shared_ptr<Link> link = m_link;
    const QByteArray device = udid.toUtf8();
    const QByteArray file = path.toUtf8();
    // simctl refuses a device with more than one main display unless told
    // which (measured).
    const QByteArray which = display > 0 ? "--display=" + QByteArray::number(display) : QByteArray();
    const QString id = udid;   // the block's own copy, as in boot()
    dispatch_async(toolQueue(), ^{
        QByteArray output;
        // The screen's rounded corners see-through, as the pane shows them.
        std::vector<QByteArray> argv = {"/usr/bin/xcrun", "simctl", "io", device, "screenshot", "--mask=alpha"};
        if (!which.isEmpty())
            argv.push_back(which);
        argv.push_back(file);
        const int status = runTool(argv, true, output);
        const bool ok = status == 0 && QFileInfo::exists(QString::fromUtf8(file));
        const QString result = ok ? QString::fromUtf8(file)
                             : status < 0 ? QStringLiteral("xcrun could not be run")
                                          : lastLine(output, QStringLiteral("xcrun simctl io screenshot failed (%1)").arg(status));
        link->post([id, ok, result](SimulatorDevices *owner) { emit owner->screenshotFinished(id, ok, result); });
    });
}

void SimulatorDevices::setAppearance(const QString &udid, const QString &appearance)
{
    const bool known = appearance == QLatin1String("dark") || appearance == QLatin1String("light");
    if (!validUdid(udid) || !known) {
        const QString error = known ? QStringLiteral("No simulated device has this identifier")
                                    : QStringLiteral("An appearance is dark or light");
        QMetaObject::invokeMethod(this, [this, udid, appearance, error] {
            emit appearanceFinished(udid, appearance, false, error);
        }, Qt::QueuedConnection);
        return;
    }
    std::shared_ptr<Link> link = m_link;
    const QByteArray device = udid.toUtf8();
    const QByteArray wanted = appearance.toUtf8();
    const QString id = udid;            // the block's own copies, as in boot()
    const QString asked = appearance;
    dispatch_async(appearanceQueue(), ^{
        QByteArray output;
        // The one it has: "light", "dark", "unsupported" for a system without
        // appearances, or "unknown", as for a shut-down device (measured, exit
        // 0); errors, as for a device that is gone, on standard error.
        int status = runTool({"/usr/bin/xcrun", "simctl", "ui", device, "appearance"}, true, output);
        const QString current = lastLine(output, QString());
        bool ok = status == 0 && current == asked;
        QString error;
        if (status == 0 && current == QLatin1String("unsupported")) {
            error = QStringLiteral("The device's system has no appearance setting");
        } else if (status == 0 && !ok) {
            status = runTool({"/usr/bin/xcrun", "simctl", "ui", device, "appearance", wanted}, true, output);
            ok = status == 0;
        }
        if (!ok && error.isEmpty())
            error = status < 0 ? QStringLiteral("xcrun could not be run")
                               : lastLine(output, QStringLiteral("xcrun simctl ui failed (%1)").arg(status));
        link->post([id, asked, ok, error](SimulatorDevices *owner) {
            emit owner->appearanceFinished(id, asked, ok, error);
        });
    });
}

int SimulatorDevices::lookUpAudioInput(const QString &udid)
{
    return startAudioInput(udid, false, QString());
}

int SimulatorDevices::setAudioInput(const QString &udid, const QString &input)
{
    return startAudioInput(udid, true, input);
}

// lookUpAudioInput(), or setAudioInput() when `set`.
int SimulatorDevices::startAudioInput(const QString &udid, bool set, const QString &input)
{
    const int request = ++m_lastAudioRequest;
    if (!validUdid(udid)) {
        QMetaObject::invokeMethod(this, [this, request, udid] {
            emit audioInputFinished(request, udid, false, QStringLiteral("No simulated device has this identifier"),
                                    QVariantMap());
        }, Qt::QueuedConnection);
        return request;
    }
    std::shared_ptr<Link> link = m_link;
    const QString device = udid;   // the block's own copies, as in boot()
    const QString wanted = input;
    dispatch_async(audioQueue(), ^{
        QString error;
        QVariantMap state;
        @autoreleasepool {
            @try {
                id route = audioRouteOf(device, error);
                if (route)
                    state = audioStateOf(route);
                // Only an input the Mac has now: the route takes any uid
                // without an error (measured: one the Mac has no device for
                // routed the input to the Mac's default device by its uid, so
                // that it stayed there; an output's changed nothing).
                if (route && set && !wanted.isEmpty() && !hasAudioInput(state, wanted)) {
                    error = QStringLiteral("The Mac has no audio input with this identifier");
                } else if (route && set && state.value(QStringLiteral("input")).toString() != wanted) {
                    error = routeAudioInput(route, wanted);
                    state = audioStateOf(route);
                    // Read back, for the same reason.
                    if (error.isEmpty() && state.value(QStringLiteral("input")).toString() != wanted)
                        error = QStringLiteral("The device's audio input did not change");
                }
            } @catch (NSException *exception) {
                error = raised(exception);
            }
        }
        const bool ok = error.isEmpty();
        link->post([request, device, ok, error, state](SimulatorDevices *owner) {
            emit owner->audioInputFinished(request, device, ok, error, state);
        });
    });
    return request;
}
