#include <QtQml/QQmlApplicationEngine>
#include <QtGui/QGuiApplication>

#include <QQmlContext>
#include <QStringList>

#include <QtWidgets/QApplication>
#include <QIcon>
#include <QQuickStyle>
#include <QtQml/qqml.h>

#include <QDebug>
#include <QDir>
#include <QProcess>
#include <QFileInfo>
#include <QSettings>
#include <QThread>
#include <QQuickWindow>
#include <pthread/qos.h>
#include <stdlib.h>

#include <QLoggingCategory>

#include <fileio.h>
#include <fontlistmodel.h>
#include <fontmanager.h>
#include "DaemonClient.h"
#include "local_protocol.h"
#include "daemonlauncher.h"
#include "sessionmanagerbackend.h"
#include "remoteaccessbackend.h"
#include "scrollbackcrypto.h"
#include "scrollbackhelper.h"
#include "hangwatchdog.h"

#include <CoreFoundation/CoreFoundation.h>
#include <QFileOpenEvent>
#include <QStyleFactory>
#include <QMenu>
#include <macutils.h>
#include "badgehelper.h"
#ifdef HAVE_SPARKLE
#include "sparkleupdater.h"
#endif
#ifdef HAVE_COMPANION_APP
#include "companion_app_config.h"
#endif
#include "sfsymbolprovider.h"
#include "nativealert.h"
#include "windowchrome.h"
#include "drophelper.h"
#include "clicktimes.h"
#include "curvedpointer.h"
#include "translationpopover.h"
#include "sharehelper.h"
#include "aisessionlookup.h"
#include "aiuses.h"
#include "nativewebview.h"
#include "dashboardview.h"
#include "filepaneview.h"
#include "simulatorview.h"
#include "androidemulator.h"
#include "androidmicrophones.h"
#include "devicecontrol.h"
#include "androidemulatorview.h"
#include "speechservice.h"
#include "printingsound.h"
#include "codehighlighter.h"
#include "mermaidrenderer.h"

#include <QSocketNotifier>
#include <QTimer>
#include <cerrno>
#include <csignal>
#include <cstring>
#include <fcntl.h>
#include <unistd.h>

// ---------------------------------------------------------------------------
// Graceful exit on SIGTERM / SIGINT
//
// Qt emits aboutToQuit only when the event loop exits NORMALLY, so a signal
// kill skips saveSessionState() and the next launch has nothing to restore.
// That is not a corner case: the installer pkills the app before replacing the
// bundle, so every install cost the user their tabs.
//
// A signal handler may call only async-signal-safe functions -- saveSessionState()
// runs QML and touches a SQLite database, neither of which qualifies. So the
// handler writes one byte to a pipe and a QSocketNotifier picks it up on the
// main thread, where calling into QML is legal.
// ---------------------------------------------------------------------------
static int g_signalPipe[2] = {-1, -1};

extern "C" void crtTerminationSignalHandler(int sig)
{
    // errno is saved and restored: this interrupts arbitrary code, and a failed
    // write() here would otherwise clobber an errno that code is about to read.
    const int savedErrno = errno;
    const char byte = static_cast<char>(sig);
    const ssize_t ignored = ::write(g_signalPipe[1], &byte, 1);
    (void)ignored;
    errno = savedErrno;
}

// App-level event filter for three purposes:
// 1. QEvent::Quit: calls markQuitting() to set _isQuitting and save state
//    before tryCloseAllWindows() fires onClosing on each window.
// 2. QEvent::FileOpen (macOS): a folder dropped on the Dock icon or opened with
//    `open -a` gets a new window, once the launch has done what it does with
//    the saved layout (main.qml createWindowForOpenedFolder); a file -- also
//    one opened with Finder's Open With, or with CRT Plus as its default app
//    (DocumentTypes.plist) -- is shown in a file pane (main.qml
//    openFileFromOutside, which gathers the files opened together).
// 3. QEvent::Show of a window: see raiseRenderThreads.
class AppEventFilter : public QObject {
public:
    AppEventFilter(QObject *rootObject, QObject *parent = nullptr)
        : QObject(parent), m_rootObject(rootObject), m_quitHandled(false) {
        for (QWindow *window : QGuiApplication::topLevelWindows())
            raiseRenderThreads(window);
    }

    // A window's render thread draws every frame of the CRT effect, and ran at
    // the default priority (31), the same as each job of a parallel build, so
    // with every core busy it had to wait for one. Each render thread gets the
    // priority macOS gives drawing (47), once; Qt can start a new one for a
    // window, so this is checked on every frame of every window.
    static void raiseRenderThreads(QWindow *window) {
        auto *quickWindow = qobject_cast<QQuickWindow *>(window);
        if (!quickWindow || quickWindow->property("_renderThreadRaised").toBool()) return;
        quickWindow->setProperty("_renderThreadRaised", true);
        QObject::connect(quickWindow, &QQuickWindow::beforeRendering, quickWindow, [] {
            thread_local bool raised = false;
            if (!raised) {
                pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
                raised = true;
            }
        }, Qt::DirectConnection);
    }
protected:
    bool eventFilter(QObject *obj, QEvent *event) override {
        if (event->type() == QEvent::Show && obj->isWindowType())
            raiseRenderThreads(static_cast<QWindow *>(obj));
        if (event->type() == QEvent::FileOpen) {
            auto *fileEvent = static_cast<QFileOpenEvent *>(event);
            QFileInfo info(fileEvent->file());
            if (info.isDir()) {
                QMetaObject::invokeMethod(m_rootObject, "createWindowForOpenedFolder",
                    Q_ARG(QVariant, info.absoluteFilePath()));
                return true;
            }
            if (info.isFile()) {
                QMetaObject::invokeMethod(m_rootObject, "openFileFromOutside",
                    Q_ARG(QVariant, info.absoluteFilePath()));
                return true;
            }
        }
        if (event->type() == QEvent::Quit && !m_quitHandled) {
            // A file pane's edits not saved: Save, Don't Save or Cancel, before
            // anything closes. Cancel ignores the Quit, which Qt answers to
            // AppKit as NSTerminateCancel (applicationShouldTerminate:), and
            // the next Quit asks again.
            QVariant confirmed = true;
            QMetaObject::invokeMethod(m_rootObject, "confirmUnsavedFilesForQuit",
                Q_RETURN_ARG(QVariant, confirmed));
            if (!confirmed.toBool()) {
                m_rootObject->setProperty("restartAfterQuit", false);
                // Set already when Sparkle installs an update (macutils.mm):
                // left so, every later window close would pass for the quit's,
                // which asks nothing.
                m_rootObject->setProperty("_isQuitting", false);
                event->ignore();
                return true;
            }
            m_quitHandled = true;
            QMetaObject::invokeMethod(m_rootObject, "markQuitting");
            if (m_rootObject->property("restartAfterQuit").toBool())
                openAgainAfterQuit();
        }
        return QObject::eventFilter(obj, event);
    }
private:
    // Opens this app again once this process has ended, for up to a minute.
    static void openAgainAfterQuit() {
        const QString bundle = QDir::cleanPath(QCoreApplication::applicationDirPath() + QStringLiteral("/../.."));
        QProcess::startDetached(QStringLiteral("/bin/sh"),
            {QStringLiteral("-c"),
             QStringLiteral("n=0; while kill -0 \"$1\" 2>/dev/null; do n=$((n+1)); [ $n -gt 300 ] && exit 1; "
                            "sleep 0.2; done; exec /usr/bin/open \"$2\""),
             QStringLiteral("sh"), QString::number(QCoreApplication::applicationPid()), bundle});
    }

    QObject *m_rootObject;
    bool m_quitHandled;
};

QString getNamedArgument(QStringList args, QString name, QString defaultName)
{
    int index = args.indexOf(name);
    return (index != -1 && index + 1 < args.size()) ? args[index + 1] : QString(defaultName);
}

QString getNamedArgument(QStringList args, QString name)
{
    return getNamedArgument(args, name, "");
}

// QML LocalStorage (settings, profiles, the saved session layout) lives in
// ~/Library/Application Support/CRT Plus with the rest of CRT Plus's data, not
// in Qt's default per-app folder. A database an older build left in the default
// is moved over once; if that move fails, the default stays in use so no
// settings are lost.
static QString settingsStoragePath(const QString &qtDefaultPath)
{
    const QString path = QDir::homePath() +
        QStringLiteral("/Library/Application Support/CRT Plus/QML/OfflineStorage");
    const QString databases = path + QStringLiteral("/Databases");
    const QString oldDatabases = qtDefaultPath + QStringLiteral("/Databases");
    if (QDir(databases).exists() || !QDir(oldDatabases).exists())
        return path;
    if (!QDir().mkpath(path) || !QDir().rename(oldDatabases, databases))
        return qtDefaultPath;
    QDir().rmpath(qtDefaultPath);   // the folders the move emptied; stops at a non-empty one
    return path;
}

int main(int argc, char *argv[])
{
    // Disable QML connection slot warnings.
    QLoggingCategory::setFilterRules("qt.qml.connections.warning=false");
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(Qt::HighDpiScaleFactorRoundingPolicy::Round);

    // This allows UTF-8 characters usage in macOS.
    setenv("LC_CTYPE", "UTF-8", 1);

    // Ensure key repeat works for letter keys (disable macOS press-and-hold for this app).
    CFPreferencesSetAppValue(CFSTR("ApplePressAndHoldEnabled"), kCFBooleanFalse, kCFPreferencesCurrentApplication);
    CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);

    // Qt6 macOS default look is still lacking, so let's force Fusion for now
    QQuickStyle::setStyle(QStringLiteral("Fusion"));

    if (argc>1 && (!strcmp(argv[1],"-h") || !strcmp(argv[1],"--help"))) {
        QTextStream cout(stdout, QIODevice::WriteOnly);
        cout << "Usage: " << argv[0] << " [--default-settings] [--workdir <dir>] [--program <prog>] [-p|--profile <prof>] [--fullscreen] [-h|--help]" << Qt::endl;
        cout << "  --default-settings  Run CRT Plus with the default settings" << Qt::endl;
        cout << "  --workdir <dir>     Change working directory to 'dir'" << Qt::endl;
        cout << "  -e <cmd>            Command to execute. This option will catch all following arguments, so use it as the last option." << Qt::endl;
        cout << "  --fullscreen        Run CRT Plus in fullscreen." << Qt::endl;
        cout << "  -p|--profile <prof> Run CRT Plus with the given profile." << Qt::endl;
        cout << "  -h|--help           Print this help." << Qt::endl;
        return 0;
    }

    QString appVersion(QStringLiteral(APP_VERSION));
    QString appBuild(QStringLiteral(APP_BUILD));

    if (argc>1 && (!strcmp(argv[1],"-v") || !strcmp(argv[1],"--version"))) {
        QTextStream cout(stdout, QIODevice::WriteOnly);
        cout << "crt-plus " << appVersion << " (" << appBuild << ")" << Qt::endl;
        return 0;
    }

    QApplication app(argc, argv);
    app.setAttribute(Qt::AA_MacDontSwapCtrlAndMeta, true);
    app.setQuitOnLastWindowClosed(false);

    // Main-thread stall detector for the intermittent multi-second UI freezes
    // (tab-switch hang): samples the process from OUTSIDE while a stall is in
    // progress. See hangwatchdog.h; captures land in /tmp/crt-plus-hang-*.txt.
    // Intentionally leaked — it must outlive everything and dies with the
    // process.
    auto *hangWatchdog = new HangWatchdog();
    hangWatchdog->start();

    // Set app identity early so QSettings reads the correct plist
    app.setApplicationName(QStringLiteral("crt-plus"));
    app.setOrganizationName(QStringLiteral("crt-plus"));

    // Ensure daemon is running with correct arguments.
    QSettings settings;
    QStringList daemonArgs;
    if (settings.value("remoteAccess/enabled", false).toBool()) {
        daemonArgs << "--remote-access";
        int port = settings.value("remoteAccess/tcpPort", 4850).toInt();
        if (port != 4850)
            daemonArgs << "--tcp-port" << QString::number(port);
    }

    DaemonLauncher::launchDaemon(daemonArgs);
    if (!DaemonLauncher::isDaemonRunning()) {
        for (int i = 0; i < 20; ++i) {
            QThread::msleep(100);
            if (DaemonLauncher::isDaemonRunning())
                break;
        }
    }

    // Remove stale scrollback files (older than 7 days)
    ScrollbackCrypto::cleanupStaleFiles();

    setRegularApp();
    holdLatencyCriticalActivity();

    app.setApplicationDisplayName(QStringLiteral("CRT Plus"));
    app.setOrganizationDomain(QStringLiteral("crt-plus"));
    app.setApplicationVersion(appVersion);

    // Disable QML disk cache — prevents stale bytecode from previous installs
    qputenv("QML_DISABLE_DISK_CACHE", "1");

    // Qt Quick gives each window a texture for its small pictures to share, the
    // window's size in pixels rounded up to powers of two: 8192x4096, 129 MB, for
    // one that fills a 5K display. The pictures here are icons, and 1024x1024, 4 MB,
    // holds over a thousand of them; one that finds no room gets a texture of its
    // own. Qt reads these as a window is first shown. One already set is kept.
    for (const char *side : {"QSG_ATLAS_WIDTH", "QSG_ATLAS_HEIGHT"}) {
        if (!qEnvironmentVariableIsSet(side))
            qputenv(side, "1024");
    }

    // Before the engine, so it outlives it: the QML that reads it (the
    // Settings tab Speech, Chat View) still does as the engine tears it down.
    SpeechService speech;
    PrintingSound printingSound;
    QQmlApplicationEngine engine;
    engine.setOfflineStoragePath(settingsStoragePath(engine.offlineStoragePath()));
    FileIO fileIO;

    qmlRegisterType<FontManager>("CoolRetroTerm", 1, 0, "FontManager");
    qmlRegisterType<NativeWebView>("CoolRetroTerm", 1, 0, "NativeWebView");
    qmlRegisterType<DashboardView>("CoolRetroTerm", 1, 0, "DashboardView");
    qmlRegisterType<FilePaneView>("CoolRetroTerm", 1, 0, "FilePaneView");
    qmlRegisterType<SimulatorView>("CoolRetroTerm", 1, 0, "SimulatorView");
    qmlRegisterType<AndroidEmulatorView>("CoolRetroTerm", 1, 0, "AndroidEmulatorView");
    qmlRegisterType<CodeHighlighter>("CoolRetroTerm", 1, 0, "CodeHighlighter");
    qmlRegisterType<CurvedPointer>("CoolRetroTerm", 1, 0, "CurvedPointer");
    qmlRegisterType<PaintWatcher>("CoolRetroTerm", 1, 0, "PaintWatcher");
    qmlRegisterUncreatableType<FontListModel>("CoolRetroTerm", 1, 0, "FontListModel", "FontListModel is created by FontManager");

    app.setWindowIcon(QIcon(":../icons/32x32/crt-plus.png"));

    // Manage command line arguments from the cpp side
    QStringList args = app.arguments();

    // Manage default command
    QStringList cmdList;
    if (args.contains("-e")) {
        cmdList << args.mid(args.indexOf("-e") + 1);
    }
    QVariant command(cmdList.empty() ? QVariant() : cmdList[0]);
    QVariant commandArgs(cmdList.size() <= 1 ? QVariant() : QVariant(cmdList.mid(1)));
    // QML-facing marker bridge for the hang watchdog — lets the UI tag events
    // (tab switch, etc.) so a captured freeze self-reports what preceded it.
    auto *hangProbe = new HangWatchdogBridge(hangWatchdog, &app);
    engine.rootContext()->setContextProperty("hangProbe", hangProbe);
    engine.rootContext()->setContextProperty("appVersion", appVersion);
    engine.rootContext()->setContextProperty("appBuild", appBuild);
    engine.rootContext()->setContextProperty("defaultCmd", command);
    engine.rootContext()->setContextProperty("defaultCmdArgs", commandArgs);

    engine.rootContext()->setContextProperty("workdir", getNamedArgument(args, "--workdir", "$HOME"));
    engine.rootContext()->setContextProperty("homeDir", QDir::homePath());
    engine.rootContext()->setContextProperty("fileIO", &fileIO);
    BrowserData browserData;
    engine.rootContext()->setContextProperty("browserData", &browserData);

    SessionManagerBackend sessionMgr;
    engine.rootContext()->setContextProperty("sessionManager", &sessionMgr);

    RemoteAccessBackend remoteAccess;
    engine.rootContext()->setContextProperty("remoteAccessBackend", &remoteAccess);

    BadgeHelper badgeHelper;
    engine.rootContext()->setContextProperty("badgeHelper", &badgeHelper);

    NativeAlert nativeAlert;
    engine.rootContext()->setContextProperty("nativeAlert", &nativeAlert);

    WindowChrome windowChrome;
    engine.rootContext()->setContextProperty("windowChrome", &windowChrome);

    DropHelper dropHelper;
    engine.rootContext()->setContextProperty("dropHelper", &dropHelper);
    keepTextClickTimes(&app);

    FilePanes filePanes;
    engine.rootContext()->setContextProperty("filePanes", &filePanes);

    SimulatorDevices simulatorDevices;
    engine.rootContext()->setContextProperty("simulatorDevices", &simulatorDevices);

    AndroidEmulators androidEmulators;
    engine.rootContext()->setContextProperty("androidEmulators", &androidEmulators);

    AndroidMicrophones androidMicrophones;
    engine.rootContext()->setContextProperty("androidMicrophones", &androidMicrophones);

    DeviceControl deviceControl(&androidEmulators);
    engine.rootContext()->setContextProperty("deviceControl", &deviceControl);

    TranslationPopover translationPopover;
    engine.rootContext()->setContextProperty("translationPopover", &translationPopover);

    ShareHelper shareHelper;
    engine.rootContext()->setContextProperty("shareHelper", &shareHelper);

    AiSessionLookup aiSessions;
    engine.rootContext()->setContextProperty("aiSessions", &aiSessions);
    AiUses aiUses;
    engine.rootContext()->setContextProperty("aiUses", &aiUses);

    ScrollbackHelper scrollbackHelper;
    engine.rootContext()->setContextProperty("scrollbackHelper", &scrollbackHelper);

    engine.rootContext()->setContextProperty("speech", &speech);
    engine.rootContext()->setContextProperty("printingSound", &printingSound);

    MermaidRenderer diagrams;
    engine.rootContext()->setContextProperty("diagrams", &diagrams);

#ifdef HAVE_COMPANION_APP
    engine.rootContext()->setContextProperty("companionAppName", QString(COMPANION_APP_NAME));
    engine.rootContext()->setContextProperty("companionAppDesc", QString(COMPANION_APP_DESC));
    engine.rootContext()->setContextProperty("companionAppUrl", QString(COMPANION_APP_URL));
    engine.rootContext()->setContextProperty("companionAppCaption", QString(COMPANION_APP_CAPTION));
#else
    engine.rootContext()->setContextProperty("companionAppName", QString());
    engine.rootContext()->setContextProperty("companionAppDesc", QString());
    engine.rootContext()->setContextProperty("companionAppUrl", QString());
    engine.rootContext()->setContextProperty("companionAppCaption", QString());
#endif

#ifdef HAVE_SPARKLE
    SparkleUpdater sparkleUpdater;
    engine.rootContext()->setContextProperty("sparkleUpdater", &sparkleUpdater);
#endif

    // Set up QML import paths for the app bundle.
    QStringList importPathList = engine.importPathList();
    importPathList.append(QCoreApplication::applicationDirPath() + "/qmltermwidget");
    importPathList.append(QCoreApplication::applicationDirPath() + "/../PlugIns");
    importPathList.append(QCoreApplication::applicationDirPath() + "/../../../qmltermwidget");
    engine.setImportPathList(importPathList);

    engine.addImageProvider(QStringLiteral("sfsymbol"), new SFSymbolProvider);
    engine.addImageProvider(QStringLiteral("mermaid"), diagrams.imageProvider());

    engine.load(QUrl(QStringLiteral ("qrc:/main.qml")));

    if (engine.rootObjects().isEmpty()) {
        return EXIT_FAILURE;
    }

    // Quit the application when the engine closes.
    QObject::connect((QObject*) &engine, SIGNAL(quit()), (QObject*) &app, SLOT(quit()));

    // Session persistence on quit:
    // - AppEventFilter intercepts QEvent::Quit to call markQuitting()
    // - Sparkle's install delegate calls markQuitting() explicitly because its
    //   relaunch path can bypass Qt's QEvent::Quit on macOS
    // - aboutToQuit calls saveSessionState() as a fallback
    // - closeWindow() preserves last-window sessions independently
    {
        QObject *rootObj = engine.rootObjects().first();
#ifdef HAVE_SPARKLE
        setSparkleRootObject(rootObj);
#endif
        Konsole::DaemonClient::instance()->connectToDaemon();
        // Defer remote window/tab creation until after the current daemon
        // socket message has fully unwound. Creating a PTY inline here can
        // re-enter the same socket and stall the CREATE/CREATE_OK round-trip.
        QObject::connect(Konsole::DaemonClient::instance(),
                         &Konsole::DaemonClient::windowControlRequested,
                         &app,
                         [rootObj](quint8 action, quint32 targetWindowId, quint16 targetTabIndex,
                                   const QString &targetSessionId, quint8 origin,
                                   const QString &expectedTabId, const QString &requesterSessionId) {
            switch (action) {
            case WINDOW_CONTROL_NEW_WINDOW:
                QMetaObject::invokeMethod(rootObj, "createWindowWhenSettled",
                                          Q_ARG(QVariant, QString()),
                                          Q_ARG(QVariant, QString()));
                break;
            case WINDOW_CONTROL_NEW_TAB:
                QMetaObject::invokeMethod(rootObj, "createTabInWindow",
                                          Q_ARG(QVariant, targetWindowId),
                                          Q_ARG(QVariant, QString()));
                break;
            case WINDOW_CONTROL_CLOSE_WINDOW:
                QMetaObject::invokeMethod(rootObj, "closeWindowById",
                                          Q_ARG(QVariant, targetWindowId));
                break;
            case WINDOW_CONTROL_CLOSE_TAB:
                // By the session in it when the sender named one: positions shift
                // as tabs close. A bare position is a person's tap, made on what
                // they could see. The QML checks the tab the daemon judged the
                // close in, when it sent one, before anything else. Who asked
                // counts as for a pane's close below.
                if (!targetSessionId.isEmpty())
                    QMetaObject::invokeMethod(rootObj, "closeTabOfSession",
                                              Q_ARG(QVariant, targetWindowId),
                                              Q_ARG(QVariant, targetSessionId),
                                              Q_ARG(QVariant, origin == WINDOW_CONTROL_FROM_DEVICE),
                                              Q_ARG(QVariant, expectedTabId),
                                              Q_ARG(QVariant, requesterSessionId));
                else
                    QMetaObject::invokeMethod(rootObj, "closeTabInWindow",
                                              Q_ARG(QVariant, targetWindowId),
                                              Q_ARG(QVariant, targetTabIndex));
                break;
            case WINDOW_CONTROL_DETACH_PANE:
                QMetaObject::invokeMethod(rootObj, "detachPaneInWindow",
                                          Q_ARG(QVariant, targetWindowId),
                                          Q_ARG(QVariant, targetSessionId));
                break;
            case WINDOW_CONTROL_CLOSE_PANE:
                // Addressed by session id, not by focus: the requested pane is
                // rarely the focused one. A person on a paired device has
                // confirmed there; any other origin is an AI tool's.
                QMetaObject::invokeMethod(rootObj, "closePaneInWindow",
                                          Q_ARG(QVariant, targetWindowId),
                                          Q_ARG(QVariant, targetSessionId),
                                          Q_ARG(QVariant, origin == WINDOW_CONTROL_FROM_DEVICE),
                                          Q_ARG(QVariant, expectedTabId),
                                          Q_ARG(QVariant, requesterSessionId));
                break;
            default:
                break;
            }
        }, Qt::QueuedConnection);
        // Install quit interceptor as app-level event filter
        auto *quitFilter = new AppEventFilter(rootObj, &app);
        app.installEventFilter(quitFilter);
        QObject::connect(&app, &QCoreApplication::aboutToQuit, [rootObj]() {
            QMetaObject::invokeMethod(rootObj, "saveSessionState");
        });

        // Save and exit cleanly when asked to terminate (installer, pkill,
        // Force Quit's first attempt, logout). See crtTerminationSignalHandler.
        if (::pipe(g_signalPipe) == 0) {
            ::fcntl(g_signalPipe[0], F_SETFD, FD_CLOEXEC);
            ::fcntl(g_signalPipe[1], F_SETFD, FD_CLOEXEC);
            // NON-BLOCKING write end. The handler must never block, and a
            // blocking pipe that nobody drains -- which is the state we are in
            // the moment the notifier disables itself -- would hang the handler
            // once enough signals had queued.
            ::fcntl(g_signalPipe[1], F_SETFL,
                    ::fcntl(g_signalPipe[1], F_GETFL, 0) | O_NONBLOCK);

            auto *sigNotifier = new QSocketNotifier(g_signalPipe[0],
                                                    QSocketNotifier::Read, &app);
            QObject::connect(sigNotifier, &QSocketNotifier::activated, &app,
                             [rootObj, sigNotifier]() {
                // One shot: we are on the way out, and a second signal must not
                // re-enter the save while the first is still running.
                sigNotifier->setEnabled(false);
                char byte = 0;
                const ssize_t ignored = ::read(g_signalPipe[0], &byte, 1);
                (void)ignored;
                // Saved first: quit() may ask about files with changes not
                // saved, and whoever sent the signal may not wait for the
                // answer. Not marked as quitting here: a Cancel there would
                // leave it so. AppEventFilter marks it once nothing is refused,
                // as for Cmd-Q, and aboutToQuit saves again as a fallback.
                QMetaObject::invokeMethod(rootObj, "saveSessionState");
                QCoreApplication::quit();
                // quit() is vetoable. If something refuses, re-arm rather than
                // leaving the app deaf to every later TERM -- the user asked it
                // to stop, and the state is already saved either way.
                QTimer::singleShot(2000, sigNotifier, [sigNotifier]() {
                    sigNotifier->setEnabled(true);
                });
            });

            struct sigaction sa;
            std::memset(&sa, 0, sizeof(sa));
            sa.sa_handler = crtTerminationSignalHandler;
            sigemptyset(&sa.sa_mask);
            sa.sa_flags = SA_RESTART;
            ::sigaction(SIGTERM, &sa, nullptr);
            ::sigaction(SIGINT, &sa, nullptr);
        }

        // Detect macOS sleep/wake to reconnect daemon socket
        registerSleepWakeHandler();
    }

    {
        QObject *rootObject = engine.rootObjects().first();
        QMenu *dockMenu = new QMenu(nullptr);
        dockMenu->addAction(QObject::tr("New Window"), [rootObject]() {
            QMetaObject::invokeMethod(rootObject, "createWindowWhenSettled",
                                      Q_ARG(QVariant, QString()),
                                      Q_ARG(QVariant, QString()));
        });

        // "New Pane" splits the focused pane below. Holding Option shows
        // "New Pane Right" via native macOS alternate menu item (splits right).
        dockMenu->addAction(QObject::tr("New Pane"), [rootObject]() {
            QMetaObject::invokeMethod(rootObject, "splitFocusedPane",
                                      Q_ARG(QVariant, (int)Qt::Vertical));
        });
        QAction *newPaneRightAction = dockMenu->addAction(QObject::tr("New Pane Right"), [rootObject]() {
            QMetaObject::invokeMethod(rootObject, "splitFocusedPane",
                                      Q_ARG(QVariant, (int)Qt::Horizontal));
        });

        dockMenu->addSeparator();
        QAction *renameWindowAction = dockMenu->addAction(QObject::tr("Rename Window…"), [rootObject]() {
            QMetaObject::invokeMethod(rootObject, "renameActiveWindow");
        });
        QAction *resetWindowNameAction = dockMenu->addAction(QObject::tr("Reset Window Name"), [rootObject]() {
            QMetaObject::invokeMethod(rootObject, "resetActiveWindowTitle");
        });

        // Dynamically enable/disable based on active window state
        QObject::connect(dockMenu, &QMenu::aboutToShow, [rootObject, renameWindowAction, resetWindowNameAction]() {
            QVariant hasTabs, hasCustomTitle;
            QMetaObject::invokeMethod(rootObject, "activeWindowHasTabs",
                                      Q_RETURN_ARG(QVariant, hasTabs));
            QMetaObject::invokeMethod(rootObject, "activeWindowHasCustomTitle",
                                      Q_RETURN_ARG(QVariant, hasCustomTitle));
            renameWindowAction->setEnabled(hasTabs.toBool());
            resetWindowNameAction->setEnabled(hasCustomTitle.toBool());
        });

        QMenu *profilesMenu = dockMenu->addMenu(QObject::tr("New Window with Profile"));
        QVariant returnValue;
        QMetaObject::invokeMethod(rootObject, "getProfileList",
                                  Q_RETURN_ARG(QVariant, returnValue));
        QVariantList profiles = returnValue.toList();
        for (const QVariant &item : profiles) {
            QVariantMap profile = item.toMap();
            QString name = profile["name"].toString();
            QString profileString = profile["profileString"].toString();
            profilesMenu->addAction(name, [rootObject, profileString]() {
                QMetaObject::invokeMethod(rootObject, "createWindowWhenSettled",
                                          Q_ARG(QVariant, profileString),
                                          Q_ARG(QVariant, QString()));
            });
        }

        dockMenu->setAsDockMenu();
        markAsAlternate(dockMenu, newPaneRightAction);

        // Register as a Finder Services provider ("New CRT Plus Window Here")
        registerServiceProvider(rootObject);

#ifdef HAVE_SPARKLE
        insertCheckForUpdatesMenuItem();
        // sparkleUpdater is stack-allocated in main() and outlives app.exec().
        QTimer::singleShot(1000, [&sparkleUpdater]() {
            sparkleUpdater.startUpdater();
        });
#endif
    }

    return app.exec();
}
