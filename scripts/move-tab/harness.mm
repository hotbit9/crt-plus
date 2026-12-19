// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// Loads the app's real main.qml with the app's own objects and the real
// terminal plugin, and runs one test (QML, with Driver.qml) against it, for
// harness.sh. Nothing of main.cpp that touches the Mac is here: no daemon is
// launched or reached but the one at MOVETAB_SOCKET, HOME is a scratch folder,
// no window is seen and no dialog comes up.
//   harness <import folder> <main.qml> <test.qml>
#include <QtQml/QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlComponent>
#include <QApplication>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QQuickItem>
#include <QQuickItemGrabResult>
#include <QSettings>
#include <QStandardPaths>
#include <QProcess>
#include <QTimer>
#include <QFile>
#include <QDir>
#include <QLoggingCategory>
#include <QScreen>
#include <QPointer>
#include <QMouseEvent>
#include <cstdio>
#include <functional>
#include <pwd.h>
#include <unistd.h>
#include <signal.h>

#include "fileio.h"
#include "fontlistmodel.h"
#include "fontmanager.h"
#include "DaemonClient.h"
#include "daemonlauncher.h"
#include "sessionmanagerbackend.h"
#include "remoteaccessbackend.h"
#include "hangwatchdog.h"
#include "badgehelper.h"
#include "sfsymbolprovider.h"
#include "nativealert.h"
#include "windowchrome.h"
#include "drophelper.h"
#include "translationpopover.h"
#include "sharehelper.h"
#include "aisessionlookup.h"
#include "nativewebview.h"
#include "dashboardview.h"
#include "filepaneview.h"
#include "simulatorview.h"
#include "androidemulator.h"
#include "androidmicrophones.h"
#include "devicecontrol.h"
#include "androidemulatorview.h"
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <qpa/qwindowsysteminterface.h>

// The app's launcher registers and restarts the daemon: none of it here.
bool DaemonLauncher::isDaemonRunning() { return false; }
QString DaemonLauncher::daemonBinaryPath() { return QString(); }
bool DaemonLauncher::launchDaemon(const QStringList &) { return false; }
bool DaemonLauncher::ensureDaemonRunning() { return false; }
void DaemonLauncher::stopDaemon() {}
bool DaemonLauncher::restartDaemon(const QStringList &) { return false; }
QString DaemonLauncher::socketPath() { return QString(); }
QString DaemonLauncher::pidFilePath() { return QString(); }
void DaemonLauncher::cleanupStaleDaemon() {}

// The app's keeps its key in the Keychain.
class PlainScrollback : public QObject {
    Q_OBJECT
public:
    Q_INVOKABLE bool saveEncrypted(const QString &path, const QByteArray &data)
    {
        QDir().mkpath(QFileInfo(path).path());
        QFile f(path);
        return f.open(QIODevice::WriteOnly) && f.write(data) == data.size();
    }
    Q_INVOKABLE QByteArray loadDecrypted(const QString &path)
    {
        QFile f(path);
        return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray();
    }
    Q_INVOKABLE bool removeFile(const QString &path) { return QFile::remove(path); }
    Q_INVOKABLE QString scrollbackDir() { return QDir::homePath() + QStringLiteral("/scrollback"); }
};

// Questions and notices: kept, and answered as the test says (nothing is
// shown: AppKit's would come up on the Mac's screen even offscreen).
class AlertStandIn : public QObject {
    Q_OBJECT
public:
    QStringList said;
    bool yes = true;
    int choice = 1;
    QString text;
    Q_INVOKABLE void message(const QString &title, const QString &) { said << title; }
    Q_INVOKABLE bool confirm(const QString &title, const QString &, const QString & = QString()) { said << title; emit asking(title); return yes; }
    Q_INVOKABLE QString prompt(const QString &title, const QString &, const QString & = QString(), bool = false) { said << title; return text; }
    Q_INVOKABLE int ask(const QString &title, const QString &, const QString &, const QString &) { said << title; return choice; }
    Q_INVOKABLE void closeAsk() {}
    Q_INVOKABLE QString promptNote(const QString &title, const QString &, const QString &value = QString(), const QString & = QString(),
                                   const QString & = QString(), const QVariantMap & = QVariantMap()) { said << title; return text.isEmpty() ? value : text; }
    Q_INVOKABLE QString lastNoteAction() const { return QString(); }
    Q_INVOKABLE QStringList taken() { const QStringList s = said; said.clear(); return s; }
    Q_INVOKABLE void answerWith(bool y, int c, const QString &t) { yes = y; choice = c; text = t; }
signals:
    // While a question is up.
    void asking(const QString &title);
};

// Which window is under a point, as the last one in front: the harness's are
// unseen, and no click reaches them.
static QList<QPointer<QWindow>> g_order;
static QWindow *windowAtGeometry(const QPointF &point)
{
    for (int i = g_order.size() - 1; i >= 0; --i) {
        QWindow *w = g_order.at(i);
        if (w && w->isVisible() && !(w->flags() & Qt::WindowTransparentForInput) && w->geometry().contains(point.toPoint()))
            return w;
    }
    for (QWindow *w : QGuiApplication::topLevelWindows())
        if (w->isVisible() && !(w->flags() & Qt::WindowTransparentForInput) && w->geometry().contains(point.toPoint()))
            return w;
    return nullptr;
}

class ChromeInTest : public WindowChrome {
    Q_OBJECT
public:
    Q_INVOKABLE QWindow *windowAt(const QPointF &point) const { return windowAtGeometry(point); }
    // What the person at this Mac types is none of the test's.
    Q_INVOKABLE bool personIsBusy() const { return busy; }
    Q_INVOKABLE void setBusy(bool on) { busy = on; }
    bool busy = false;
};

// Offscreen a window's id is no view.
class ChromeStandIn : public QObject {
    Q_OBJECT
public:
    Q_INVOKABLE QWindow *windowAt(const QPointF &point) const { return windowAtGeometry(point); }
    Q_INVOKABLE QRect screenRoomAt(const QPointF &) const { return QGuiApplication::primaryScreen()->availableGeometry(); }
    Q_INVOKABLE void hideTitle(QWindow *) const {}
    Q_INVOKABLE void titleBarDoubleClicked(QWindow *) const {}
    Q_INVOKABLE qreal titleBarHeight() const { return 28; }
    Q_INVOKABLE QVariantMap resizeWindow(QWindow *window, int width, int height) const
    {
        window->resize(width, height);
        return {{"outcome", "ok"}, {"width", window->width()}, {"height", window->height()}};
    }
    Q_INVOKABLE bool personIsBusy() const { return busy; }
    Q_INVOKABLE void setBusy(bool on) { busy = on; }
    Q_INVOKABLE void setBackdrop(QWindow *, const QRectF &, bool, bool, const QVariantList & = {}) const {}
    bool busy = false;
};

// The harness's windows: which the app shows, and which another one covers.
static char kShown, kCovered;
// Reduce Motion, as the harness says, not as the Mac it runs on is set.
static bool g_reduceMotion = false;

class Probe : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool native READ native CONSTANT)
public:
    bool native() const { return QGuiApplication::platformName() == QLatin1String("cocoa"); }
    Q_INVOKABLE void print(const QString &line) { std::printf("%s\n", qPrintable(line)); std::fflush(stdout); }
    Q_INVOKABLE QString env(const QString &name) const { return qEnvironmentVariable(name.toUtf8().constData()); }
    Q_INVOKABLE void finish(int code) { QCoreApplication::exit(code); }
    // The items under `item` that are in a window, though `item` is in none.
    Q_INVOKABLE QString stillIn(QQuickItem *item)
    {
        QString out;
        const auto children = item->childItems();
        for (QQuickItem *c : children) {
            if (c->window())
                out += QStringLiteral("%1 %2x%3 in %4, under %5\n").arg(QLatin1String(c->metaObject()->className())).arg(c->width()).arg(c->height())
                           .arg(quintptr(c->window()), 0, 16).arg(QLatin1String(item->metaObject()->className()));
            out += stillIn(c);
        }
        return out;
    }
    // As Cmd+Q does it (QuitFilter hears of it, as main.cpp's AppEventFilter).
    Q_INVOKABLE void quit() { QMetaObject::invokeMethod(qApp, [] { QCoreApplication::quit(); }, Qt::QueuedConnection); }
    Q_INVOKABLE bool alive(int pid) const { return pid > 0 && ::kill(pid, 0) == 0; }
    Q_INVOKABLE QString run(const QString &command) const
    {
        QProcess p;
        p.start(QStringLiteral("/bin/sh"), {QStringLiteral("-c"), command});
        p.waitForFinished(5000);
        return QString::fromUtf8(p.readAllStandardOutput());
    }
    Q_INVOKABLE QString readFile(const QString &path) const
    {
        QFile f(path);
        return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString();
    }
    // The address of an object, the same for as long as it lives.
    Q_INVOKABLE QString idOf(QObject *o) const { return QString::number(quintptr(o), 16); }
    Q_INVOKABLE QObject *windowOf(QQuickItem *item) const { return item ? item->window() : nullptr; }
    // What the window draws now, and how many of the pixels of `item` in it
    // are another colour than the most frequent one: text drawn, or a blank.
    Q_INVOKABLE QVariantMap inkOf(QQuickItem *item) const
    {
        if (!item || !item->window()) return {{"ok", false}};
        const QImage image = item->window()->grabWindow().convertToFormat(QImage::Format_RGB32);
        const qreal dpr = image.width() / qreal(item->window()->width());
        const QRectF r = item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
        const QRect box = QRectF(r.x() * dpr, r.y() * dpr, r.width() * dpr, r.height() * dpr).toRect() & image.rect();
        QHash<QRgb, int> seen;
        for (int y = box.top(); y <= box.bottom(); ++y)
            for (int x = box.left(); x <= box.right(); ++x)
                ++seen[image.pixel(x, y)];
        int most = 0;
        for (int n : std::as_const(seen)) most = qMax(most, n);
        const int all = box.width() * box.height();
        return {{"ok", all > 0}, {"pixels", all}, {"ink", all - most}, {"colours", int(seen.size())}};
    }
    // The first object of class `name` under `item`, its child items and
    // theirs included.
    Q_INVOKABLE QObject *under(QObject *item, const QString &name) const
    {
        QSet<QObject *> seen;
        std::function<QObject *(QObject *)> walk = [&](QObject *o) -> QObject * {
            if (!o || seen.contains(o)) return nullptr;
            seen.insert(o);
            if (QString::fromLatin1(o->metaObject()->className()).contains(name)) return o;
            for (QObject *c : o->children())
                if (QObject *f = walk(c)) return f;
            if (auto *i = qobject_cast<QQuickItem *>(o))
                for (QQuickItem *c : i->childItems())
                    if (QObject *f = walk(c)) return f;
            return nullptr;
        };
        return walk(item);
    }
    // Every row a terminal holds, the history's and the screen's.
    Q_INVOKABLE QString historyOf(QObject *session) const
    {
        QString text;
        if (session) QMetaObject::invokeMethod(session, "getRecentPlainText", Q_RETURN_ARG(QString, text), Q_ARG(int, 2000000));
        return text;
    }
    // How many windows of this process the person can see.
    Q_INVOKABLE int seen() const
    {
        int n = 0;
        NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
        for (NSDictionary *w in list)
            n += [w[(id)kCGWindowOwnerPID] intValue] == getpid() && [w[(id)kCGWindowAlpha] doubleValue] > 0;
        return n;
    }
    // Every item under `item`, the texture sources' own included, whose
    // window is not `window`: "type count", for what stayed behind.
    Q_INVOKABLE QStringList leftBehind(QQuickItem *item, QQuickWindow *window) const
    {
        QStringList left;
        std::function<void(QQuickItem *)> walk = [&](QQuickItem *i) {
            if (i->window() != window) left << QString::fromLatin1(i->metaObject()->className());
            for (QQuickItem *child : i->childItems()) walk(child);
        };
        walk(item);
        return left;
    }
    Q_INVOKABLE QByteArray pixelsOf(QQuickItem *item) const
    {
        if (!item || !item->window()) return {};
        const QImage image = item->window()->grabWindow().convertToFormat(QImage::Format_RGB32);
        const qreal dpr = image.width() / qreal(item->window()->width());
        const QRectF r = item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
        const QImage part = image.copy(QRectF(r.x() * dpr, r.y() * dpr, r.width() * dpr, r.height() * dpr).toRect());
        return QByteArray(reinterpret_cast<const char *>(part.constBits()), part.sizeInBytes());
    }
    // The native views in `window`, one a row: class, frame, hidden.
    Q_INVOKABLE QStringList nativeViews(QQuickWindow *window) const
    {
        QStringList out;
        if (!native() || !window) return out;
        for (NSView *v in reinterpret_cast<NSView *>(window->winId()).subviews)
            out << QStringLiteral("%1 %2,%3 %4x%5%6").arg(QString::fromNSString(v.className)).arg(v.frame.origin.x)
                       .arg(v.frame.origin.y).arg(v.frame.size.width).arg(v.frame.size.height)
                       .arg(v.hidden ? QStringLiteral(" hidden") : QString());
        return out;
    }
    static NSTextView *editorIn(NSView *view)
    {
        if ([view isKindOfClass:NSTextView.class] && [(NSTextView *)view isEditable] && [(NSTextView *)view allowsUndo]
            && ![(NSTextView *)view isFieldEditor])
            return (NSTextView *)view;
        for (NSView *v in view.subviews)
            if (NSTextView *t = editorIn(v)) return t;
        return nil;
    }
    static NSTextView *editorOf(QQuickWindow *window) { return editorIn(reinterpret_cast<NSView *>(window->winId())); }
    // The editor in `window`: its text, selection, place scrolled to, and
    // whether it can take a change back.
    Q_INVOKABLE QVariantMap editor(QQuickWindow *window) const
    {
        NSTextView *t = editorOf(window);
        if (!t) return {{"ok", false}};
        NSUndoManager *undo = t.undoManager;
        return {{"ok", true}, {"view", QString::number(quintptr(t), 16)}, {"text", QString::fromNSString(t.string)},
                {"at", int(t.selectedRange.location)}, {"length", int(t.selectedRange.length)},
                {"top", t.enclosingScrollView.contentView.bounds.origin.y}, {"canUndo", undo.canUndo != NO},
                {"canRedo", undo.canRedo != NO}, {"tall", t.frame.size.height}, {"wide", t.frame.size.width},
                {"font", QString::fromNSString(t.font.description)},
                {"shown", t.enclosingScrollView.contentView.bounds.size.height}};
    }
    Q_INVOKABLE void typeInEditor(QQuickWindow *window, const QString &text, int at) const
    {
        NSTextView *t = editorOf(window);
        [t insertText:text.toNSString() replacementRange:NSMakeRange(NSUInteger(at), 0)];
        endEvent();
    }
    // AppKit closes a group of changes at the end of an event.
    static void endEvent()
    {
        [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0
                                           timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0]
                 atStart:NO];
    }
    Q_INVOKABLE void undoInEditor(QQuickWindow *window) const { [editorOf(window).undoManager undo]; endEvent(); }

    // ---- the Dashboard's page (dashboardview.mm)
    static WKWebView *dashboardOf(QQuickWindow *window)
    {
        for (NSView *v in reinterpret_cast<NSView *>(window->winId()).subviews)
            if ([v isKindOfClass:WKWebView.class]
                && [NSStringFromClass([(id)((WKWebView *)v).navigationDelegate class]) isEqualToString:@"CRTDashboardDelegate"])
                return (WKWebView *)v;
        return nil;
    }
    // What `script`, the body of a function, gives in the page, as JSON: in the
    // app's script world there, or in the page's own.
    Q_INVOKABLE QString inDashboard(QQuickWindow *window, const QString &script, bool pagesOwn = false) const
    {
        QEventLoop wait;
        __block QString out;
        QEventLoop *const done = &wait;
        [dashboardOf(window) callAsyncJavaScript:script.toNSString() arguments:nil inFrame:nil
                                  inContentWorld:pagesOwn ? WKContentWorld.pageWorld : [WKContentWorld worldWithName:@"CRTPlusDashboard"]
                               completionHandler:^(id result, NSError *error) {
            out = error ? QStringLiteral("error: ") + QString::fromNSString(error.userInfo[@"WKJavaScriptExceptionMessage"] ?: error.description)
                        : QString::fromNSString([result description]);
            QMetaObject::invokeMethod(done, &QEventLoop::quit, Qt::QueuedConnection);
        }];
        QTimer::singleShot(5000, &wait, &QEventLoop::quit);
        wait.exec();
        return out;
    }
    // The person's mouse at a point of the page.
    static NSEvent *mouseInDashboard(WKWebView *page, NSEventType type, qreal x, qreal y)
    {
        const NSPoint at = [page convertPoint:NSMakePoint(x, page.flipped ? y : page.bounds.size.height - y) toView:nil];
        return [NSEvent mouseEventWithType:type location:at modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                              windowNumber:page.window.windowNumber context:nil eventNumber:0 clickCount:1
                                  pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
    }
    // A click of the person's at a point of the page.
    Q_INVOKABLE void clickDashboard(QQuickWindow *window, qreal x, qreal y) const
    {
        WKWebView *page = dashboardOf(window);
        [page mouseDown:mouseInDashboard(page, NSEventTypeLeftMouseDown, x, y)];
        [page mouseUp:mouseInDashboard(page, NSEventTypeLeftMouseUp, x, y)];
    }
    // A drag of the person's in the page, from (x, y) by (dx, dy).
    Q_INVOKABLE void dragDashboard(QQuickWindow *window, qreal x, qreal y, qreal dx, qreal dy) const
    {
        WKWebView *page = dashboardOf(window);
        [page mouseDown:mouseInDashboard(page, NSEventTypeLeftMouseDown, x, y)];
        for (int i = 1; i <= 10; ++i)
            [page mouseDragged:mouseInDashboard(page, NSEventTypeLeftMouseDragged, x + dx * i / 10, y + dy * i / 10)];
        [page mouseUp:mouseInDashboard(page, NSEventTypeLeftMouseUp, x + dx, y + dy)];
    }
    // A key of the person's, pressed in the page.
    Q_INVOKABLE void keyInDashboard(QQuickWindow *window, const QString &text, int code) const
    {
        WKWebView *page = dashboardOf(window);
        [page.window makeFirstResponder:page];
        for (NSEventType type : {NSEventTypeKeyDown, NSEventTypeKeyUp}) {
            NSEvent *e = [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                                      windowNumber:page.window.windowNumber context:nil characters:text.toNSString()
                       charactersIgnoringModifiers:text.toNSString() isARepeat:NO keyCode:ushort(code)];
            if (type == NSEventTypeKeyDown) [page keyDown:e];
            else [page keyUp:e];
        }
    }
    // The page as it is drawn, into a PNG file.
    Q_INVOKABLE bool pictureOfDashboard(QQuickWindow *window, const QString &path) const
    {
        QEventLoop wait;
        __block bool written = false;
        QEventLoop *const done = &wait;
        [dashboardOf(window) takeSnapshotWithConfiguration:nil completionHandler:^(NSImage *image, NSError *) {
            NSBitmapImageRep *rep = image ? [NSBitmapImageRep imageRepWithData:image.TIFFRepresentation] : nil;
            written = [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path.toNSString() atomically:YES];
            QMetaObject::invokeMethod(done, &QEventLoop::quit, Qt::QueuedConnection);
        }];
        QTimer::singleShot(5000, &wait, &QEventLoop::quit);
        wait.exec();
        return written;
    }
    // As when another window covers this one, or no longer does.
    Q_INVOKABLE void cover(QQuickWindow *window, bool on) const
    {
        NSWindow *w = reinterpret_cast<NSView *>(window->winId()).window;
        objc_setAssociatedObject(w, &kCovered, on ? @YES : nil, OBJC_ASSOCIATION_RETAIN);
        [NSNotificationCenter.defaultCenter postNotificationName:NSWindowDidChangeOcclusionStateNotification object:w];
    }
    // How opaque the Dashboard's page is drawn, and whether it is over every
    // other native view of its window.
    Q_INVOKABLE qreal alphaOfDashboard(QQuickWindow *window) const { return dashboardOf(window).alphaValue; }
    Q_INVOKABLE bool dashboardInFront(QQuickWindow *window) const
    {
        WKWebView *page = dashboardOf(window);
        return page && page.superview.subviews.lastObject == page;
    }
    // As when the person turns Reduce Motion on in System Settings, or off:
    // for the app's own code, not for WebKit's pages.
    Q_INVOKABLE void reduceMotion(bool on) const { g_reduceMotion = on; }
    // The process of the Dashboard's page, one of this program's own; 0 for none.
    Q_INVOKABLE int dashboardProcess(QQuickWindow *window) const { return [[dashboardOf(window) valueForKey:@"_webProcessIdentifier"] intValue]; }
    // That process ended, as in a crash.
    Q_INVOKABLE bool endDashboardProcess(QQuickWindow *window) const
    {
        const int pid = dashboardProcess(window);
        return pid > 0 && ::kill(pid, SIGKILL) == 0;
    }
    // The CPU time used so far, in ms: by this program, by the process of the
    // Dashboard's page and by the one that draws WebKit's pages.
    Q_INVOKABLE QVariantMap useOfDashboard(QQuickWindow *window) const
    {
        const auto used = [](pid_t pid) -> double {
            rusage_info_v0 usage;
            if (pid <= 0 || proc_pid_rusage(pid, RUSAGE_INFO_V0, reinterpret_cast<rusage_info_t *>(&usage)) != 0) return -1;
            mach_timebase_info_data_t base;
            mach_timebase_info(&base);
            return double(usage.ri_user_time + usage.ri_system_time) * base.numer / base.denom / 1e6;
        };
        return {{"app", used(getpid())}, {"page", used(dashboardProcess(window))},
                {"drawing", used([[dashboardOf(window) valueForKey:@"_gpuProcessIdentifier"] intValue])}};
    }

    // How many bytes of two pictures differ; -1 for two sizes.
    Q_INVOKABLE int differ(const QByteArray &a, const QByteArray &b) const
    {
        if (a.size() != b.size()) return -1;
        int n = 0;
        for (qsizetype i = 0; i < a.size(); ++i) n += a.at(i) != b.at(i);
        return n;
    }
    // `window` is Qt's active one from now on; the Mac's stays the person's.
    Q_INVOKABLE void activate(QQuickWindow *window) const
    {
        g_order.removeAll(window);
        g_order << window;
        QWindowSystemInterface::handleFocusWindowChanged(window);
    }
    Q_INVOKABLE void mouse(QQuickWindow *window, int type, qreal x, qreal y) const
    {
        const QPointF at(x, y);
        const QPointF global = window->mapToGlobal(at);
        const auto kind = type == 0 ? QEvent::MouseButtonPress : type == 1 ? QEvent::MouseMove : QEvent::MouseButtonRelease;
        QMouseEvent e(kind, at, at, global, kind == QEvent::MouseMove ? Qt::NoButton : Qt::LeftButton,
                      kind == QEvent::MouseButtonRelease ? Qt::NoButton : Qt::LeftButton, Qt::NoModifier);
        QCoreApplication::sendEvent(window, &e);
    }
    // The keys of an Action's or a Shortcut's `shortcut`, a sequence's text or
    // a standard key, pressed in `window` as the menu bar's are: Qt's
    // shortcuts see them first. True when one took them.
    Q_INVOKABLE bool shortcut(QQuickWindow *window, const QVariant &keys) const
    {
        const QKeySequence sequence = keys.typeId() == QMetaType::QString ? QKeySequence(keys.toString())
            : QKeySequence::keyBindings(QKeySequence::StandardKey(keys.toInt())).value(0);
        if (sequence.isEmpty()) return false;
        return QWindowSystemInterface::handleShortcutEvent(window, 0, sequence[0].key(), sequence[0].keyboardModifiers(), 0, 0, 0);
    }
    Q_INVOKABLE void key(QQuickWindow *window, int key) const
    {
        QKeyEvent down(QEvent::KeyPress, key, Qt::NoModifier), up(QEvent::KeyRelease, key, Qt::NoModifier);
        QCoreApplication::sendEvent(window, &down);
        QCoreApplication::sendEvent(window, &up);
    }
};

// The harness's windows on the Mac's screen are drawn (Qt draws what is
// exposed) but never seen, clicked or brought to the front of another app's.
static void hideOnScreen(NSWindow *window)
{
    objc_setAssociatedObject(window, &kShown, @YES, OBJC_ASSOCIATION_RETAIN);
    window.alphaValue = 0;
    window.ignoresMouseEvents = YES;
    window.collectionBehavior = NSWindowCollectionBehaviorTransient | NSWindowCollectionBehaviorIgnoresCycle;
}
static void keepWindowsUnseen()
{
    for (SEL name : {@selector(orderFront:), @selector(makeKeyAndOrderFront:), @selector(orderBack:)}) {
        Method m = class_getInstanceMethod(NSWindow.class, name);
        IMP was = method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(NSWindow *w, id sender) {
            hideOnScreen(w);
            ((void (*)(id, SEL, id))was)(w, name, sender);
        }));
    }
    Method order = class_getInstanceMethod(NSWindow.class, @selector(orderWindow:relativeTo:));
    IMP wasOrder = method_getImplementation(order);
    method_setImplementation(order, imp_implementationWithBlock(^(NSWindow *w, NSWindowOrderingMode mode, NSInteger other) {
        hideOnScreen(w);
        ((void (*)(id, SEL, NSWindowOrderingMode, NSInteger))wasOrder)(w, @selector(orderWindow:relativeTo:), mode, other);
    }));
    Method regardless = class_getInstanceMethod(NSWindow.class, @selector(orderFrontRegardless));
    IMP wasRegardless = method_getImplementation(regardless);
    method_setImplementation(regardless, imp_implementationWithBlock(^(NSWindow *w) {
        hideOnScreen(w);
        ((void (*)(id, SEL))wasRegardless)(w, @selector(orderFrontRegardless));
    }));
    Method out = class_getInstanceMethod(NSWindow.class, @selector(orderOut:));
    IMP wasOut = method_getImplementation(out);
    method_setImplementation(out, imp_implementationWithBlock(^(NSWindow *w, id sender) {
        objc_setAssociatedObject(w, &kShown, nil, OBJC_ASSOCIATION_RETAIN);
        ((void (*)(id, SEL, id))wasOut)(w, @selector(orderOut:), sender);
    }));
    // The Mac puts no window of an app that may never come to the front on the
    // screen, and Qt draws no frame for one that is not there: to Qt, those it
    // showed are.
    const auto answer = [](SEL name, id block) {
        method_setImplementation(class_getInstanceMethod(NSWindow.class, name), imp_implementationWithBlock(block));
    };
    answer(@selector(isVisible), ^BOOL(NSWindow *w) { return objc_getAssociatedObject(w, &kShown) != nil; });
    answer(@selector(occlusionState), ^NSWindowOcclusionState(NSWindow *w) {
        return objc_getAssociatedObject(w, &kShown) && !objc_getAssociatedObject(w, &kCovered) ? NSWindowOcclusionStateVisible : 0;
    });
    IMP wasScreen = method_getImplementation(class_getInstanceMethod(NSWindow.class, @selector(screen)));
    answer(@selector(screen), ^NSScreen *(NSWindow *w) {
        NSScreen *on = ((NSScreen *(*)(id, SEL))wasScreen)(w, @selector(screen));
        return on ?: NSScreen.mainScreen;
    });
    // A window may not become seen again by a change of Qt's (setOpacity).
    Method alpha = class_getInstanceMethod(NSWindow.class, @selector(setAlphaValue:));
    IMP wasAlpha = method_getImplementation(alpha);
    method_setImplementation(alpha, imp_implementationWithBlock(^(NSWindow *w, CGFloat) {
        ((void (*)(id, SEL, CGFloat))wasAlpha)(w, @selector(setAlphaValue:), 0);
    }));
}

// What main.cpp's AppEventFilter does of a quit.
class QuitFilter : public QObject {
public:
    explicit QuitFilter(QObject *root) : m_root(root) {}
    bool eventFilter(QObject *obj, QEvent *event) override
    {
        if (event->type() == QEvent::Quit && !m_handled) {
            QVariant confirmed = true;
            QMetaObject::invokeMethod(m_root, "confirmUnsavedFilesForQuit", Q_RETURN_ARG(QVariant, confirmed));
            if (!confirmed.toBool()) {
                event->ignore();
                return true;
            }
            m_handled = true;
            QMetaObject::invokeMethod(m_root, "markQuitting");
            std::printf("quitting\n");
        }
        return QObject::eventFilter(obj, event);
    }
private:
    QObject *m_root;
    bool m_handled = false;
};

static int g_warnings = 0;
// From here on the app's objects go before its QML, which finds them gone and
// says so, also with no tab moved.
static bool g_ending = false;
static void noteMessage(QtMsgType type, const QMessageLogContext &context, const QString &text)
{
    if (type == QtDebugMsg || type == QtInfoMsg) {
        // MOVETAB_LOG=<rules of Qt's logging>, to look into a failure.
        if (qEnvironmentVariableIsSet("MOVETAB_LOG")) std::printf("%s: %s\n", context.category, qPrintable(text));
        if (text.startsWith(QLatin1String("qml: "))) std::printf("%s\n", qPrintable(text));
        return;
    }
    // What the app says with no tab moved too: of fonts this Mac lacks, with no
    // daemon, once a window was closed, as it ends; and offscreen, of what that
    // platform cannot do.
    static const QList<QString> known = {
        QStringLiteral("variable-width font"), QStringLiteral("Populating font family aliases"),
        QStringLiteral("DaemonClient"), QStringLiteral("PersistentPty"),
        QStringLiteral("Cannot call method 'restart' of null"), QStringLiteral("QProcess: Destroyed"),
        QStringLiteral("propagateSizeHints"), QStringLiteral("raise()"),
    };
    for (const QString &k : known)
        if (text.contains(k)) return;
    ++g_warnings;
    std::printf("%s: %s\n", g_ending ? "ENDING" : "QT", qPrintable(text.left(400)));
    std::fflush(stdout);
}

int main(int argc, char *argv[])
{
    if (argc < 4) {
        std::fprintf(stderr, "usage: harness <import folder> <main.qml> <test.qml>\n");
        return 2;
    }
    const struct passwd *me = getpwuid(getuid());
    if (!me || QDir::cleanPath(QDir::homePath()) == QDir::cleanPath(QString::fromLocal8Bit(me->pw_dir))) {
        std::fprintf(stderr, "HOME must be a scratch folder\n");
        return 2;
    }
    if (qEnvironmentVariable("MOVETAB_SOCKET").isEmpty()) {
        std::fprintf(stderr, "MOVETAB_SOCKET must name a private socket\n");
        return 2;
    }
    qInstallMessageHandler(noteMessage);
    QLoggingCategory::setFilterRules("qt.qml.connections.warning=false\n" + qEnvironmentVariable("MOVETAB_LOG"));
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(Qt::HighDpiScaleFactorRoundingPolicy::Round);
    setenv("LC_CTYPE", "UTF-8", 1);
    QQuickStyle::setStyle(QStringLiteral("Fusion"));
    QApplication app(argc, argv);
    app.setQuitOnLastWindowClosed(false);
    app.setApplicationName(QStringLiteral("movetab-test"));
    app.setOrganizationName(QStringLiteral("movetab-test"));
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, QDir::homePath() + QStringLiteral("/ini"));
    const bool native = QGuiApplication::platformName() == QLatin1String("cocoa");
    [NSApplication.sharedApplication setActivationPolicy:NSApplicationActivationPolicyProhibited];
    // No dialog of AppKit's may come up on the Mac's screen, whoever opens it.
    Method modal = class_getInstanceMethod(NSApplication.class, @selector(runModalForWindow:));
    method_setImplementation(modal, imp_implementationWithBlock(^NSModalResponse(NSApplication *, NSWindow *window) {
        std::printf("MODAL DIALOG REFUSED: %s\n", window.title.UTF8String ?: "");
        std::fflush(stdout);
        return NSModalResponseCancel;
    }));
    if (native)
        keepWindowsUnseen();
    method_setImplementation(class_getInstanceMethod(NSWorkspace.class, @selector(accessibilityDisplayShouldReduceMotion)),
                             imp_implementationWithBlock(^BOOL(NSWorkspace *) { return g_reduceMotion; }));
    qputenv("QML_DISABLE_DISK_CACHE", "1");

    QQmlApplicationEngine engine;
    engine.setOfflineStoragePath(QDir::homePath() + QStringLiteral("/OfflineStorage"));
    qmlRegisterType<FontManager>("CoolRetroTerm", 1, 0, "FontManager");
    qmlRegisterType<NativeWebView>("CoolRetroTerm", 1, 0, "NativeWebView");
    qmlRegisterType<DashboardView>("CoolRetroTerm", 1, 0, "DashboardView");
    qmlRegisterType<FilePaneView>("CoolRetroTerm", 1, 0, "FilePaneView");
    qmlRegisterType<SimulatorView>("CoolRetroTerm", 1, 0, "SimulatorView");
    qmlRegisterType<AndroidEmulatorView>("CoolRetroTerm", 1, 0, "AndroidEmulatorView");
    qmlRegisterUncreatableType<FontListModel>("CoolRetroTerm", 1, 0, "FontListModel", "made by FontManager");

    QQmlContext *c = engine.rootContext();
    FileIO fileIO;
    HangWatchdog watchdog;      // never started
    HangWatchdogBridge hangProbe(&watchdog);
    BrowserData browserData;
    SessionManagerBackend sessionMgr;
    RemoteAccessBackend remoteAccess;
    BadgeHelper badgeHelper;
    AlertStandIn alert;
    ChromeInTest realChrome;
    ChromeStandIn chrome;
    DropHelper dropHelper;
    FilePanes filePanes;
    SimulatorDevices simulatorDevices;
    AndroidEmulators androidEmulators;
    AndroidMicrophones androidMicrophones;
    DeviceControl deviceControl(&androidEmulators);
    TranslationPopover translationPopover;
    ShareHelper shareHelper;
    AiSessionLookup aiSessions;
    PlainScrollback scrollbackHelper;
    Probe probe;
    c->setContextProperty("hangProbe", &hangProbe);
    c->setContextProperty("appVersion", QStringLiteral("0"));
    c->setContextProperty("appBuild", QStringLiteral("0"));
    c->setContextProperty("defaultCmd", QVariant());
    c->setContextProperty("defaultCmdArgs", QVariant());
    c->setContextProperty("workdir", QStringLiteral("$HOME"));
    c->setContextProperty("homeDir", QDir::homePath());
    c->setContextProperty("fileIO", &fileIO);
    c->setContextProperty("browserData", &browserData);
    c->setContextProperty("sessionManager", &sessionMgr);
    c->setContextProperty("remoteAccessBackend", &remoteAccess);
    c->setContextProperty("badgeHelper", &badgeHelper);
    c->setContextProperty("nativeAlert", &alert);
    if (native) c->setContextProperty("windowChrome", &realChrome);
    else c->setContextProperty("windowChrome", &chrome);
    c->setContextProperty("dropHelper", &dropHelper);
    c->setContextProperty("filePanes", &filePanes);
    c->setContextProperty("simulatorDevices", &simulatorDevices);
    c->setContextProperty("androidEmulators", &androidEmulators);
    c->setContextProperty("androidMicrophones", &androidMicrophones);
    c->setContextProperty("deviceControl", &deviceControl);
    c->setContextProperty("translationPopover", &translationPopover);
    c->setContextProperty("shareHelper", &shareHelper);
    c->setContextProperty("aiSessions", &aiSessions);
    c->setContextProperty("scrollbackHelper", &scrollbackHelper);
    for (const char *name : {"companionAppName", "companionAppDesc", "companionAppUrl", "companionAppCaption"})
        c->setContextProperty(QLatin1String(name), QString());
    c->setContextProperty("probe", &probe);

    engine.addImportPath(QString::fromLocal8Bit(argv[1]));
    engine.addImageProvider(QStringLiteral("sfsymbol"), new SFSymbolProvider);
    engine.load(QUrl::fromLocalFile(QString::fromLocal8Bit(argv[2])));
    if (engine.rootObjects().isEmpty()) {
        std::printf("FAIL: main.qml did not load\n");
        return 1;
    }
    QObject *root = engine.rootObjects().first();
    c->setContextProperty("app", root);
    QQmlComponent test(&engine, QUrl::fromLocalFile(QString::fromLocal8Bit(argv[3])));
    if (!test.create()) {
        std::printf("FAIL: %s\n", qPrintable(test.errorString()));
        return 1;
    }
    QTimer::singleShot(qEnvironmentVariableIntValue("MOVETAB_TIMEOUT_MS") > 0
                           ? qEnvironmentVariableIntValue("MOVETAB_TIMEOUT_MS") : 60000, &app, [] {
        std::printf("FAIL: not done in time\n");
        std::fflush(stdout);
        QCoreApplication::exit(3);
    });
    QuitFilter quitFilter(root);
    app.installEventFilter(&quitFilter);
    QObject::connect(&app, &QCoreApplication::aboutToQuit, [root] { QMetaObject::invokeMethod(root, "saveSessionState"); });
    const int code = app.exec();
    std::printf("warnings: %d\n", g_warnings);
    std::fflush(stdout);
    if (qEnvironmentVariableIsSet("MOVETAB_RETURN")) {
        // As main.cpp ends: the objects in the order they were made there, backwards.
        g_ending = true;
        g_warnings = 0;
        std::atexit([] { std::printf("warnings as it ended: %d\n", g_warnings); std::fflush(stdout); });
        app.removeEventFilter(&quitFilter);
        return code;
    }
    // The app's own objects are not taken apart in this order by the app either.
    _exit(code);
}

#include "harness.moc"
