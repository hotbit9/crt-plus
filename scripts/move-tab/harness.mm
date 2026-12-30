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
#include <QBuffer>
#include <QImage>
#include <QClipboard>
#include <QHostAddress>
#include <QTcpServer>
#include <QTcpSocket>
#include <cstring>
#include <QMimeData>
#include <QUrl>
#include <cstdio>
#include <functional>
#include <memory>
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
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>
#include <ApplicationServices/ApplicationServices.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <mach/mach.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <qpa/qwindowsysteminterface.h>
#include <qpa/qplatformdrag.h>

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
    // A folder the test marks (.nosave) takes none: a save skipped, as the
    // app's are with no key.
    Q_INVOKABLE bool saveEncrypted(const QString &path, const QByteArray &data)
    {
        if (QFileInfo::exists(QFileInfo(path).path() + QStringLiteral("/.nosave")))
            return false;
        QDir().mkpath(QFileInfo(path).path());
        QFile f(path);
        return f.open(QIODevice::WriteOnly) && f.write(data) == data.size();
    }
    // One the test marks (<file>.unreadable) is read as one that could not
    // be decrypted.
    Q_INVOKABLE QByteArray loadDecrypted(const QString &path)
    {
        if (QFileInfo::exists(path + QStringLiteral(".unreadable")))
            return QByteArray();
        QFile f(path);
        return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray();
    }
    Q_INVOKABLE bool removeFile(const QString &path) { return QFile::remove(path); }
    Q_INVOKABLE bool fileExists(const QString &path) { return QFileInfo::exists(path); }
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

// Speech's backend (SpeechService): never the Mac's microphone or speakers,
// and no question to the person. It keeps what it is asked to do (`calls`,
// `utterances`), and the test says what the person allowed, what is heard and
// when an utterance starts and ends.
class SpeechStandIn : public QObject, public SpeechBackend {
    Q_OBJECT
public:
    Listener *listener = nullptr;
    QString microphone = QStringLiteral("granted");
    QString recognition = QStringLiteral("granted");
    QString personal = QStringLiteral("undetermined");
    QHash<QString, QString> support;        // by locale; "onDevice" for any other
    QString failCode, failMessage;          // the next startRecognition() fails so
    QStringList calls;
    int recognitions = 0;                   // started so far; the last one is the one running
    QVariantList spoken;
    QVariantList extraVoices;

    void setListener(Listener *l) override { listener = l; }
    QString microphoneAccess() const override { return microphone; }
    QString recognitionAccess() const override { return recognition; }
    void requestAccess() override { calls << QStringLiteral("requestAccess"); }
    void openPrivacySettings(const QString &which) override { calls << QStringLiteral("privacy ") + which; }
    QString personalVoiceAccess() const override { return personal; }
    void requestPersonalVoiceAccess() override { calls << QStringLiteral("requestPersonalVoiceAccess"); }
    QVariantList recognitionLocales() const override
    {
        return {QVariantMap{{"id", "fr-FR"}, {"name", "French (France)"}}, QVariantMap{{"id", "en-US"}, {"name", "English (United States)"}},
                QVariantMap{{"id", "ja-JP"}, {"name", "Japanese (Japan)"}}};
    }
    QString systemRecognitionLocale() const override { return QStringLiteral("en-US"); }
    QString recognitionSupport(const QString &locale) const override
    {
        return support.value(locale.isEmpty() ? systemRecognitionLocale() : locale, QStringLiteral("onDevice"));
    }
    bool startRecognition(const QString &locale, bool onDeviceOnly, QString *code, QString *message) override
    {
        calls << QStringLiteral("start %1 %2").arg(locale.isEmpty() ? QStringLiteral("system") : locale,
                                                   onDeviceOnly ? QStringLiteral("onDevice") : QStringLiteral("server"));
        ++recognitions;
        if (failCode.isEmpty())
            return true;
        *code = failCode;
        *message = failMessage;
        failCode.clear();
        return false;
    }
    void finishRecognition() override { calls << QStringLiteral("finish"); }
    void cancelRecognition() override { calls << QStringLiteral("cancel"); ++recognitions; }
    QVariantList voices() const override
    {
        auto voice = [](const char *id, const char *name, const char *language, const char *languageName, const char *quality, bool novelty) {
            return QVariantMap{{"id", id}, {"name", name}, {"language", language}, {"languageName", languageName},
                               {"quality", quality}, {"novelty", novelty}, {"personal", false}};
        };
        QVariantList list{voice("test.en.bells", "Bells", "en-US", "English (United States)", "default", true),
                          voice("test.ja.kei", "Kei", "ja-JP", "Japanese (Japan)", "default", false),
                          voice("test.en.beta", "Beta", "en-US", "English (United States)", "default", false),
                          voice("test.fr.amelie", "Amélie", "fr-FR", "French (France)", "default", false),
                          voice("test.en.alpha", "Alpha", "en-US", "English (United States)", "enhanced", false)};
        return list + extraVoices;
    }
    QString voiceLanguage(const QString &id) const override
    {
        if (id == QLatin1String(SystemVoice)) return QStringLiteral("en-US");
        const QString wanted = id.isEmpty() ? voiceFor(QString()) : id;
        for (const QVariant &v : voices())
            if (v.toMap().value("id").toString() == wanted) return v.toMap().value("language").toString();
        return QString();
    }
    QString voiceSample(const QString &id) const override
    {
        const QString wanted = id.isEmpty() ? voiceFor(QString()) : id;
        for (const QVariant &v : voices())
            if (v.toMap().value("id").toString() == wanted) return QStringLiteral("Hello! My name is %1.").arg(v.toMap().value("name").toString());
        return QString();
    }
    void prepareVoice(const QString &id) override { calls << QStringLiteral("prepare ") + id; }
    QString voiceFor(const QString &language) const override
    {
        if (language.isEmpty() || language.startsWith(QLatin1String("en"))) return QStringLiteral("test.en.beta");
        if (language.startsWith(QLatin1String("ja"))) return QStringLiteral("test.ja.kei");
        if (language.startsWith(QLatin1String("fr"))) return QStringLiteral("test.fr.amelie");
        return QString();
    }
    // Kana is Japanese; "Bonjour" French; anything else unclear.
    QString languageOf(const QString &text) const override
    {
        for (const QChar c : text)
            if (c.unicode() >= 0x3040 && c.unicode() <= 0x30ff) return QStringLiteral("ja");
        return text.contains(QLatin1String("Bonjour")) ? QStringLiteral("fr") : QString();
    }
    void speak(const Utterance &u) override
    {
        spoken << QVariantMap{{"token", double(u.token)}, {"text", u.text}, {"voice", u.voice},
                              {"rate", u.rate}, {"pitch", u.pitch}, {"volume", u.volume}};
    }
    void stopSpeaking() override { calls << QStringLiteral("stopSpeaking"); }
    void pauseSpeaking() override { calls << QStringLiteral("pauseSpeaking"); }
    void continueSpeaking() override { calls << QStringLiteral("continueSpeaking"); }

    Q_INVOKABLE QStringList taken() { const QStringList c = calls; calls.clear(); return c; }
    Q_INVOKABLE QVariantList utterances() { const QVariantList s = spoken; spoken.clear(); return s; }
    Q_INVOKABLE void setAccess(const QString &mic, const QString &rec) { microphone = mic; recognition = rec; }
    /// The person answered the questions requestAccess() asked.
    Q_INVOKABLE void answer(const QString &mic, const QString &rec) { setAccess(mic, rec); if (listener) listener->onAccessChanged(); }
    /// Personal Voice access as System Settings has it now; with `answered`,
    /// the person answered requestPersonalVoiceAccess() so.
    Q_INVOKABLE void setPersonal(const QString &word, bool answered) { personal = word; if (answered && listener) listener->onPersonalVoiceAccessChanged(); }
    Q_INVOKABLE void setSupport(const QString &locale, const QString &word) { support.insert(locale, word); }
    Q_INVOKABLE void failNextStart(const QString &code, const QString &message) { failCode = code; failMessage = message; }
    Q_INVOKABLE void hear(const QString &text) { if (listener) listener->onRecognitionPartial(text); }
    Q_INVOKABLE void heardAll(const QString &text) { if (listener) listener->onRecognitionFinal(text); }
    /// Which recognition runs, and the last words of the one numbered `n`,
    /// dropped once another runs or it was canceled, as the Mac's backend
    /// drops them (AppleSpeechBackend's m_session).
    Q_INVOKABLE int recognitionNow() const { return recognitions; }
    Q_INVOKABLE void heardAllOf(int n, const QString &text) { if (n == recognitions) heardAll(text); }
    Q_INVOKABLE void fail(const QString &code, const QString &message) { if (listener) listener->onRecognitionFailed(code, message); }
    Q_INVOKABLE void level(qreal value) { if (listener) listener->onRecognitionLevel(value); }
    Q_INVOKABLE void begin(double token) { if (listener) listener->onUtteranceStarted(quint64(token)); }
    Q_INVOKABLE void end(double token, bool completed) { if (listener) listener->onUtteranceEnded(quint64(token), completed); }
    Q_INVOKABLE void addVoice(const QVariantMap &voice) { extraVoices << voice; if (listener) listener->onVoicesChanged(); }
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
    Q_INVOKABLE void plainMenus(bool) const {}
    Q_INVOKABLE void attach(QWindow *, QWindow *) const {}
    Q_INVOKABLE void showOverOtherApps(QWindow *) const {}
    bool busy = false;
};

// The harness's windows: which the app shows, which another one covers, and
// the collectionBehavior the app gave each before the harness's own.
static char kShown, kCovered, kBehavior;
// Reduce Motion, as the harness says, not as the Mac it runs on is set.
static bool g_reduceMotion = false;
static MermaidRenderer *g_diagrams = nullptr;

// The person's clipboard and drag pasteboard are never the harness's: what a
// test copies, pastes and drops goes through pasteboards of its own, the
// app's and Qt's reads and writes included. Set before Qt makes its clipboard.
static NSPasteboard *g_clipboard = nil;
static NSPasteboard *g_dragboard = nil;
// Qt's clipboard (QMacPasteboard, in the cocoa plugin) asks Carbon's
// Pasteboard Manager what the clipboard holds, and writes to it there:
// PasteboardCreate(kPasteboardClipboard) is the person's clipboard, whatever
// NSPasteboard is made to say; only its text it reads through NSPasteboard,
// by the name PasteboardCopyName gives. The plugin's pointer to
// PasteboardCreate, bound as it loads, is pointed at one that names the
// harness's clipboard instead: a name the two managers share.
using PasteboardCreateFunction = OSStatus (*)(CFStringRef, PasteboardRef *);
static PasteboardCreateFunction g_pasteboardCreate = nullptr;
static OSStatus createOwnPasteboard(CFStringRef name, PasteboardRef *pasteboard)
{
    if (name && CFEqual(name, kPasteboardClipboard))
        name = (CFStringRef)g_clipboard.name;
    return g_pasteboardCreate(name, pasteboard);
}
static void pointPluginAtOwnClipboard(const struct mach_header *header, intptr_t slide)
{
    Dl_info info;
    if (!dladdr(header, &info) || !info.dli_fname || !std::strstr(info.dli_fname, "/libqcocoa.dylib"))
        return;
    const auto *image = reinterpret_cast<const mach_header_64 *>(header);
    const segment_command_64 *linkedit = nullptr;
    const symtab_command *symtab = nullptr;
    const dysymtab_command *dysymtab = nullptr;
    QList<const section_64 *> pointers;
    auto *command = reinterpret_cast<const load_command *>(image + 1);
    for (uint32_t i = 0; i < image->ncmds; i++) {
        if (command->cmd == LC_SEGMENT_64) {
            auto *segment = reinterpret_cast<const segment_command_64 *>(command);
            if (!std::strcmp(segment->segname, SEG_LINKEDIT))
                linkedit = segment;
            auto *sections = reinterpret_cast<const section_64 *>(segment + 1);
            for (uint32_t j = 0; j < segment->nsects; j++) {
                const uint32_t type = sections[j].flags & SECTION_TYPE;
                if (type == S_NON_LAZY_SYMBOL_POINTERS || type == S_LAZY_SYMBOL_POINTERS)
                    pointers << &sections[j];
            }
        } else if (command->cmd == LC_SYMTAB) {
            symtab = reinterpret_cast<const symtab_command *>(command);
        } else if (command->cmd == LC_DYSYMTAB) {
            dysymtab = reinterpret_cast<const dysymtab_command *>(command);
        }
        command = reinterpret_cast<const load_command *>(reinterpret_cast<const char *>(command) + command->cmdsize);
    }
    if (!linkedit || !symtab || !dysymtab)
        return;
    const uintptr_t base = uintptr_t(slide) + linkedit->vmaddr - linkedit->fileoff;
    const auto *symbols = reinterpret_cast<const nlist_64 *>(base + symtab->symoff);
    const auto *names = reinterpret_cast<const char *>(base + symtab->stroff);
    const auto *indirect = reinterpret_cast<const uint32_t *>(base + dysymtab->indirectsymoff);
    for (const section_64 *section : pointers) {
        auto **bound = reinterpret_cast<void **>(uintptr_t(slide) + section->addr);
        for (uint64_t k = 0; k < section->size / sizeof(void *); k++) {
            const uint32_t index = indirect[section->reserved1 + k];
            if (index & (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS))
                continue;
            if (std::strcmp(names + symbols[index].n_un.n_strx, "_PasteboardCreate"))
                continue;
            // __DATA_CONST is read-only once bound.
            vm_protect(mach_task_self(), vm_address_t(&bound[k]), sizeof(void *), false,
                       VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
            bound[k] = reinterpret_cast<void *>(createOwnPasteboard);
            if (!std::strcmp(section->segname, "__DATA_CONST"))
                vm_protect(mach_task_self(), vm_address_t(&bound[k]), sizeof(void *), false, VM_PROT_READ);
        }
    }
}
static void keepPasteboardsOwn()
{
    g_clipboard = [[NSPasteboard pasteboardWithUniqueName] retain];
    g_dragboard = [[NSPasteboard pasteboardWithUniqueName] retain];
    g_pasteboardCreate = reinterpret_cast<PasteboardCreateFunction>(dlsym(RTLD_DEFAULT, "PasteboardCreate"));
    if (g_pasteboardCreate)
        _dyld_register_func_for_add_image(pointPluginAtOwnClipboard);
    method_setImplementation(class_getClassMethod(NSPasteboard.class, @selector(generalPasteboard)),
                             imp_implementationWithBlock(^NSPasteboard *(id) { return g_clipboard; }));
    Method named = class_getClassMethod(NSPasteboard.class, @selector(pasteboardWithName:));
    IMP wasNamed = method_getImplementation(named);
    method_setImplementation(named, imp_implementationWithBlock(^NSPasteboard *(id cls, NSString *name) {
        if ([name isEqualToString:NSPasteboardNameGeneral]) return g_clipboard;
        if ([name isEqualToString:NSPasteboardNameDrag]) return g_dragboard;
        return ((NSPasteboard *(*)(id, SEL, NSString *))wasNamed)(cls, @selector(pasteboardWithName:), name);
    }));
}
// The pasteboard server keeps a named pasteboard until it is let go.
static void letPasteboardsGo()
{
    [g_clipboard releaseGlobally];
    [g_dragboard releaseGlobally];
}
// A picture alone on `board`, as a screenshot copied puts it on the clipboard,
// or one dragged out of a browser on the drag pasteboard: a PNG of one color.
static void putPicture(NSPasteboard *board, int width, int height)
{
    QImage image(width, height, QImage::Format_RGB32);
    image.fill(QColor(40, 120, 200));
    QByteArray png;
    QBuffer buffer(&png);
    buffer.open(QIODevice::WriteOnly);
    image.save(&buffer, "PNG");
    [board clearContents];
    [board setData:png.toNSData() forType:NSPasteboardTypePNG];
}

// The key Probe.press hands the view, or the button's event of dragInView
// or pressInView, as the app's current event while it does: the Mac's own is
// the event it takes from its queue. Qt reads it for Escape, which it drops
// when it is another (QNSView's cancelOperation:); a page's view for whether
// a press is the scene's as AppKit finds the view under it (optiongrip.mm).
static NSEvent *g_currentEvent = nil;
static void answerCurrentEvent()
{
    static bool done = false;
    if (done) return;
    done = true;
    Method current = class_getInstanceMethod(NSApplication.class, @selector(currentEvent));
    IMP wasCurrent = method_getImplementation(current);
    method_setImplementation(current, imp_implementationWithBlock(^NSEvent *(NSApplication *app) {
        return g_currentEvent ? g_currentEvent : ((NSEvent *(*)(id, SEL))wasCurrent)(app, @selector(currentEvent));
    }));
}

// The keys held down as the Mac tells whoever asks (NSEvent.modifierFlags,
// which Qt reads for QGuiApplication::queryKeyboardModifiers): those of
// Probe.holdKeys while it holds any, else the person's.
static NSEventModifierFlags g_heldKeys = 0;
static void answerHeldKeys()
{
    static bool done = false;
    if (done) return;
    done = true;
    Method flags = class_getClassMethod(NSEvent.class, @selector(modifierFlags));
    IMP wasFlags = method_getImplementation(flags);
    method_setImplementation(flags, imp_implementationWithBlock(^NSEventModifierFlags(id cls) {
        return g_heldKeys ? g_heldKeys : ((NSEventModifierFlags(*)(id, SEL))wasFlags)(cls, @selector(modifierFlags));
    }));
}
// The mouse buttons held down as the Mac tells whoever asks
// (NSEvent.pressedMouseButtons): those of Probe.pressInView while it holds
// one, else the person's.
static NSUInteger g_heldButtons = 0;
static void answerHeldButtons()
{
    static bool done = false;
    if (done) return;
    done = true;
    Method buttons = class_getClassMethod(NSEvent.class, @selector(pressedMouseButtons));
    IMP wasButtons = method_getImplementation(buttons);
    method_setImplementation(buttons, imp_implementationWithBlock(^NSUInteger(id cls) {
        return g_heldButtons ? g_heldButtons : ((NSUInteger(*)(id, SEL))wasButtons)(cls, @selector(pressedMouseButtons));
    }));
}
// The cursor the app set last ([NSCursor set]), retained: AppKit shows a
// cursor set by an app that is not the active one only once it is.
static NSCursor *g_setCursor = nil;
static void recordSetCursor()
{
    static bool done = false;
    if (done) return;
    done = true;
    Method set = class_getInstanceMethod(NSCursor.class, @selector(set));
    IMP wasSet = method_getImplementation(set);
    method_setImplementation(set, imp_implementationWithBlock(^(NSCursor *cursor) {
        [g_setCursor release];
        g_setCursor = [cursor retain];
        ((void (*)(id, SEL))wasSet)(cursor, @selector(set));
    }));
}
// The view a press of Probe.pressInView went to, retained: its moves and
// its release go there, as AppKit sends them, whatever is under them then.
static NSView *g_pressedView = nil;

// No simulated device of this Mac's: CoreSimulator's service is the
// person's whatever HOME says, and a pane shown one of their booted devices
// would touch it (a drag there is a pinch). The app finds them through
// SimServiceContext (simulatorview.mm), which answers none here, as when
// CoreSimulator fails. Android's tools and devices are found from HOME and
// the ANDROID_* variables, which harness.sh points away.
static void keepSimulatorsUnreached()
{
    if (!dlopen("/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator", RTLD_NOW))
        return;   // the app cannot load it either
    Class context = NSClassFromString(@"SimServiceContext");
    Method shared = context ? class_getClassMethod(context, @selector(sharedServiceContextForDeveloperDir:error:)) : nullptr;
    if (!shared) {
        std::fprintf(stderr, "SimServiceContext has changed: the harness cannot keep this Mac's simulators out\n");
        std::exit(2);
    }
    method_setImplementation(shared, imp_implementationWithBlock(^id(id, NSString *, NSError **error) {
        if (error)
            *error = [NSError errorWithDomain:@"harness" code:1
                                     userInfo:@{NSLocalizedDescriptionKey: @"no simulators in the harness"}];
        return nil;
    }));
}
static NSEventModifierFlags modifierFlagsOf(int held)
{
    return (held & 1 ? NSEventModifierFlagControl : 0) | (held & 2 ? NSEventModifierFlagOption : 0)
        | (held & 4 ? NSEventModifierFlagShift : 0) | (held & 8 ? NSEventModifierFlagCommand : 0);
}

// With MOVETAB_MENUS=1, no menu a test opens shows on the Mac's screen, where
// it would wait for a click of the person's: the last one the app or WebKit
// would have shown is kept instead (Probe.menuShown), and one opened another
// way is closed as it opens.
static NSMenu *g_menu = nil;
// How many menus would have shown (contextClickInView).
static int g_menusKept = 0;
static void keepMenu(NSMenu *menu)
{
    // Qt hangs a submenu on its item, which it enables, only as the Mac opens
    // the menu and asks its delegate to update each item
    // (QCocoaNSMenuDelegate menu:updateItem:atIndex:shouldCancel:): asked
    // here as the Mac asks.
    if ([menu.delegate respondsToSelector:@selector(menu:updateItem:atIndex:shouldCancel:)])
        for (NSInteger i = 0; i < menu.numberOfItems; i++)
            [menu.delegate menu:menu updateItem:[menu itemAtIndex:i] atIndex:i shouldCancel:NO];
    [menu retain];
    [g_menu release];
    g_menu = menu;
    ++g_menusKept;
}
static void keepMenusUnseen()
{
    method_setImplementation(class_getInstanceMethod(NSMenu.class, @selector(popUpMenuPositioningItem:atLocation:inView:)),
                             imp_implementationWithBlock(^BOOL(NSMenu *menu, NSMenuItem *, NSPoint, NSView *) {
        keepMenu(menu);
        return NO;
    }));
    method_setImplementation(class_getClassMethod(NSMenu.class, @selector(popUpContextMenu:withEvent:forView:)),
                             imp_implementationWithBlock(^(id, NSMenu *menu, NSEvent *, NSView *) { keepMenu(menu); }));
    method_setImplementation(class_getClassMethod(NSMenu.class, @selector(popUpContextMenu:withEvent:forView:withFont:)),
                             imp_implementationWithBlock(^(id, NSMenu *menu, NSEvent *, NSView *, NSFont *) { keepMenu(menu); }));
    [NSNotificationCenter.defaultCenter addObserverForName:NSMenuDidBeginTrackingNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) {
        NSMenu *menu = note.object;
        keepMenu(menu);
        [menu cancelTrackingWithoutAnimation];
    }];
}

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
    // Which of Qt's text items `o` is, one types or picks text in: TextArea,
    // TextField, TextEdit or TextInput; "" for none.
    Q_INVOKABLE QString textKind(QObject *o) const
    {
        if (!o) return QString();
        for (const char *kind : {"QQuickTextArea", "QQuickTextField", "QQuickTextEdit", "QQuickTextInput"})
            if (o->inherits(kind)) return QString::fromLatin1(kind + 6);
        return QString();
    }
    // What the Mac lets the person do with the window, and whether it is kept
    // above `under`: "close", "minimize", "resize", "above".
    Q_INVOKABLE QStringList windowTakes(QQuickWindow *window, QQuickWindow *under) const
    {
        NSWindow *w = reinterpret_cast<NSView *>(window->winId()).window;
        QStringList out;
        if (w.styleMask & NSWindowStyleMaskClosable) out << QStringLiteral("close");
        if (w.styleMask & NSWindowStyleMaskMiniaturizable) out << QStringLiteral("minimize");
        if (w.styleMask & NSWindowStyleMaskResizable) out << QStringLiteral("resize");
        if (w.parentWindow && w.parentWindow == reinterpret_cast<NSView *>(under->winId()).window) out << QStringLiteral("above");
        return out;
    }
    Q_INVOKABLE QObject *windowOf(QQuickItem *item) const { return item ? item->window() : nullptr; }
    // What the window draws now, and how many of the pixels of `item` in it
    // are another color than the most frequent one: text drawn, or a blank.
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
        return {{"ok", all > 0}, {"pixels", all}, {"ink", all - most}, {"colors", int(seen.size())}};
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
    // The Spaces `window` was let show in, and over what, as it was about to
    // show for the first time: its NSWindow's collectionBehavior.
    Q_INVOKABLE int spacesOf(QQuickWindow *window) const
    {
        return [objc_getAssociatedObject(reinterpret_cast<NSView *>(window->winId()).window, &kBehavior) intValue];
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
    static NSEvent *mouseInDashboard(WKWebView *page, NSEventType type, qreal x, qreal y, NSEventModifierFlags held = 0,
                                     NSInteger clicks = 1)
    {
        const NSPoint at = [page convertPoint:NSMakePoint(x, page.flipped ? y : page.bounds.size.height - y) toView:nil];
        return [NSEvent mouseEventWithType:type location:at modifierFlags:held timestamp:NSProcessInfo.processInfo.systemUptime
                              windowNumber:page.window.windowNumber context:nil eventNumber:0 clickCount:clicks
                                  pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
    }
    // A click of the person's at a point of the page, the second of a double
    // click with `clicks` 2.
    Q_INVOKABLE void clickDashboard(QQuickWindow *window, qreal x, qreal y, int clicks = 1) const
    {
        WKWebView *page = dashboardOf(window);
        [page mouseDown:mouseInDashboard(page, NSEventTypeLeftMouseDown, x, y, 0, clicks)];
        [page mouseUp:mouseInDashboard(page, NSEventTypeLeftMouseUp, x, y, 0, clicks)];
    }
    // The pointer at a point of the page, as the Mac tells what follows it
    // there: WebKit, and the view's own (DashboardView::nativePointer).
    Q_INVOKABLE void hoverDashboard(QQuickWindow *window, qreal x, qreal y) const
    {
        WKWebView *page = dashboardOf(window);
        NSEvent *moved = mouseInDashboard(page, NSEventTypeMouseMoved, x, y);
        for (NSTrackingArea *area in [[page.trackingAreas copy] autorelease]) {
            if ((area.options & NSTrackingMouseMoved) && [area.owner respondsToSelector:@selector(mouseMoved:)])
                [area.owner mouseMoved:moved];
        }
    }
    // Where in the page a point of the screen is, as Qt has it.
    Q_INVOKABLE QPointF pageAt(QQuickWindow *window, qreal x, qreal y) const
    {
        WKWebView *page = dashboardOf(window);
        const NSPoint screen = NSMakePoint(x, NSMaxY(NSScreen.screens.firstObject.frame) - y);
        const NSPoint at = [page convertPoint:[page.window convertPointFromScreen:screen] fromView:nil];
        return QPointF(at.x, page.flipped ? at.y : page.bounds.size.height - at.y);
    }
    // A click of the person's at a point of the page while another window has
    // the keyboard: given to the page's window, which hands the press on only to a view that takes a first one.
    Q_INVOKABLE void clickDashboardBehind(QQuickWindow *window, qreal x, qreal y) const
    {
        WKWebView *page = dashboardOf(window);
        [page.window sendEvent:mouseInDashboard(page, NSEventTypeLeftMouseDown, x, y)];
        [page.window sendEvent:mouseInDashboard(page, NSEventTypeLeftMouseUp, x, y)];
    }
    // A right click of the person's at a point of the page, or with `control`
    // a click with Control held, which the Mac takes as one too.
    Q_INVOKABLE void contextClickDashboard(QQuickWindow *window, qreal x, qreal y, bool control) const
    {
        WKWebView *page = dashboardOf(window);
        if (control) {
            [page mouseDown:mouseInDashboard(page, NSEventTypeLeftMouseDown, x, y, NSEventModifierFlagControl)];
            [page mouseUp:mouseInDashboard(page, NSEventTypeLeftMouseUp, x, y, NSEventModifierFlagControl)];
        } else {
            [page rightMouseDown:mouseInDashboard(page, NSEventTypeRightMouseDown, x, y)];
            [page rightMouseUp:mouseInDashboard(page, NSEventTypeRightMouseUp, x, y)];
        }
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
    // What the window draws now, its popups too, the part of it from (x, y)
    // `w` by `h` into a PNG file.
    Q_INVOKABLE bool pictureOfWindow(QQuickWindow *window, qreal x, qreal y, qreal w, qreal h, const QString &path) const
    {
        const QImage image = window->grabWindow();
        const qreal dpr = image.width() / qreal(window->width());
        return image.copy(QRectF(x * dpr, y * dpr, w * dpr, h * dpr).toRect()).save(path);
    }
    // Where `item` is seen in the window, by what it draws alone: the part of
    // the window's picture that changes as the item is taken out of it, as
    // { x, y, width, height } in the window; empty when nothing does. Whatever
    // else moves would count too: for a window at rest.
    Q_INVOKABLE QRectF seenAt(QQuickWindow *window, QQuickItem *item) const
    {
        if (!item)
            return {};
        const QImage with = window->grabWindow().convertToFormat(QImage::Format_RGB32);
        const qreal was = item->opacity();
        item->setOpacity(0);
        const QImage without = window->grabWindow().convertToFormat(QImage::Format_RGB32);
        item->setOpacity(was);
        QRect seen;
        for (int y = 0; y < with.height(); ++y) {
            const QRgb *a = reinterpret_cast<const QRgb *>(with.constScanLine(y)), *b = reinterpret_cast<const QRgb *>(without.constScanLine(y));
            for (int x = 0; x < with.width(); ++x)
                if (std::abs(qRed(a[x]) - qRed(b[x])) + std::abs(qGreen(a[x]) - qGreen(b[x])) + std::abs(qBlue(a[x]) - qBlue(b[x])) > 40)
                    seen |= QRect(x, y, 1, 1);
        }
        const qreal dpr = with.width() / qreal(window->width());
        return {seen.x() / dpr, seen.y() / dpr, seen.width() / dpr, seen.height() / dpr};
    }
    // The colors the window shows at `points` of it, "#rrggbb".
    Q_INVOKABLE QStringList colorsAt(QQuickWindow *window, const QVariantList &points) const
    {
        const QImage image = window->grabWindow();
        const qreal dpr = image.width() / qreal(window->width());
        QStringList colors;
        for (const QVariant &point : points)
            colors << image.pixelColor((point.toPointF() * dpr).toPoint()).name();
        return colors;
    }
    // Where the Mac puts what it shows at the caret (an input method's
    // candidates, the accents of a held key), in the window.
    Q_INVOKABLE QRectF inputMethodCaret(QQuickWindow *window) const
    {
        NSView *view = reinterpret_cast<NSView *>(window->winId());
        const NSRect onScreen = [static_cast<id<NSTextInputClient>>(view) firstRectForCharacterRange:NSMakeRange(0, 0) actualRange:nullptr];
        const NSRect in = [view convertRect:[view.window convertRectFromScreen:onScreen] fromView:nil];
        return {in.origin.x, view.flipped ? in.origin.y : view.bounds.size.height - NSMaxY(in), in.size.width, in.size.height};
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
    // The process drawing Chat View's diagrams, one of this program's own; 0
    // for none.
    Q_INVOKABLE int diagramProcess() const { return g_diagrams ? g_diagrams->webProcess() : 0; }
    // The source of the diagram being drawn in a page made; "" for none.
    Q_INVOKABLE QString diagramDrawing() const { return g_diagrams ? g_diagrams->drawingSource() : QString(); }
    // That process ended as soon as `source` is being drawn in it, looked at
    // each millisecond: a test's look, each 40 ms, can come after the drawing
    // was taken. diagramEndings() counts each.
    Q_INVOKABLE void endDiagramProcessWhenDrawing(const QString &source)
    {
        m_endWhenDrawing = source;
        if (!m_endTimer) {
            m_endTimer = std::make_unique<QTimer>();
            m_endTimer->setInterval(1);
            QObject::connect(m_endTimer.get(), &QTimer::timeout, m_endTimer.get(), [this] {
                if (diagramDrawing() != m_endWhenDrawing || !endDiagramProcess())
                    return;
                ++m_diagramEndings;
                m_endTimer->stop();
            });
        }
        m_endTimer->start();
    }
    Q_INVOKABLE int diagramEndings() const { return m_diagramEndings; }
    // That process ended, as in a crash.
    Q_INVOKABLE bool endDiagramProcess() const
    {
        const int pid = diagramProcess();
        return pid > 0 && ::kill(pid, SIGKILL) == 0;
    }
    // A server on this Mac, on a port of its own, for a test to see whether
    // anything loads from it: its port, 0 where it cannot listen. Whatever
    // connects is let go at once, counted (reachedHere).
    Q_INVOKABLE int listenHere()
    {
        if (!m_server) {
            m_server = std::make_unique<QTcpServer>();
            QObject::connect(m_server.get(), &QTcpServer::newConnection, m_server.get(), [this] {
                while (QTcpSocket *socket = m_server->nextPendingConnection()) {
                    ++m_reached;
                    socket->abort();
                    socket->deleteLater();
                }
            });
        }
        if (!m_server->isListening() && !m_server->listen(QHostAddress::LocalHost))
            return 0;
        return m_server->serverPort();
    }
    Q_INVOKABLE int reachedHere() const { return m_reached; }
    // That process ended, as in a crash.
    Q_INVOKABLE bool endDashboardProcess(QQuickWindow *window) const
    {
        const int pid = dashboardProcess(window);
        return pid > 0 && ::kill(pid, SIGKILL) == 0;
    }
    // The Dashboard's page as with Reduce Motion on, which WebKit takes from
    // the Mac alone, not from reduceMotion: from the page's next load, which
    // ending its process starts, matchMedia answers so in its script's world.
    Q_INVOKABLE void reduceMotionInDashboard(QQuickWindow *window) const
    {
        NSString *source = @"const real = window.matchMedia.bind(window);"
                            " window.matchMedia = q => /prefers-reduced-motion:\\s*reduce/.test(q)"
                            " ? Object.assign(new EventTarget(), { matches: true, media: q }) : real(q);";
        WKUserScript *script = [[WKUserScript alloc] initWithSource:source injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                                   forMainFrameOnly:YES inContentWorld:[WKContentWorld worldWithName:@"CRTPlusDashboard"]];
        [dashboardOf(window).configuration.userContentController addUserScript:script];
        [script release];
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
    // A press (0), move (1) or release (2) of the left button at (x, y) of
    // the window, with Control (1), Option (2), Shift (4) and Command (8)
    // held as clickInView takes them, which Qt gives as the app has it map
    // them (AA_MacDontSwapCtrlAndMeta): Command as Meta, Control as Control.
    Q_INVOKABLE void mouse(QQuickWindow *window, int type, qreal x, qreal y, int held = 0) const
    {
        const QPointF at(x, y);
        const QPointF global = window->mapToGlobal(at);
        const auto kind = type == 0 ? QEvent::MouseButtonPress : type == 1 ? QEvent::MouseMove : QEvent::MouseButtonRelease;
        const Qt::KeyboardModifiers modifiers = (held & 1 ? Qt::ControlModifier : Qt::NoModifier)
            | (held & 2 ? Qt::AltModifier : Qt::NoModifier) | (held & 4 ? Qt::ShiftModifier : Qt::NoModifier)
            | (held & 8 ? Qt::MetaModifier : Qt::NoModifier);
        QMouseEvent e(kind, at, at, global, kind == QEvent::MouseMove ? Qt::NoButton : Qt::LeftButton,
                      kind == QEvent::MouseButtonRelease ? Qt::NoButton : Qt::LeftButton, modifiers);
        // In milliseconds, as Qt's view gives the Mac's: a text takes a press
        // timed 0 near its top-left corner for a triple click's third.
        e.setTimestamp(quint64(eventTime(0) * 1000));
        QCoreApplication::sendEvent(window, &e);
    }
    // A click of the person's at (x, y) of the window, as the Mac hands it to
    // the window's view, and Qt makes of it: the right button's with `right`,
    // or the left's with Control (1), Option (2), Shift (4) and Command (8)
    // held (a Control-click Qt takes as a right click); `count` clicks in a
    // row, a double or a triple click, 50 ms apart: Qt takes a press in the
    // same millisecond as the one before as no double click.
    Q_INVOKABLE void clickInView(QQuickWindow *window, qreal x, qreal y, bool right, int held, int count) const
    {
        NSView *view = reinterpret_cast<NSView *>(window->winId());
        const NSPoint at = [view convertPoint:NSMakePoint(x, view.flipped ? y : view.bounds.size.height - y) toView:nil];
        const NSEventModifierFlags flags = (held & 1 ? NSEventModifierFlagControl : 0) | (held & 2 ? NSEventModifierFlagOption : 0)
            | (held & 4 ? NSEventModifierFlagShift : 0) | (held & 8 ? NSEventModifierFlagCommand : 0);
        const NSTimeInterval start = eventTime(0.05 * (count - 1) + 0.01);
        for (int i = 1; i <= count; ++i) {
            for (bool down : {true, false}) {
                const NSEventType type = right ? (down ? NSEventTypeRightMouseDown : NSEventTypeRightMouseUp)
                                               : (down ? NSEventTypeLeftMouseDown : NSEventTypeLeftMouseUp);
                NSEvent *e = [NSEvent mouseEventWithType:type location:at modifierFlags:flags
                                               timestamp:start + 0.05 * (i - 1) + (down ? 0 : 0.01) windowNumber:view.window.windowNumber
                                                 context:nil eventNumber:0 clickCount:i pressure:down ? 1 : 0];
                if (right) down ? [view rightMouseDown:e] : [view rightMouseUp:e];
                else down ? [view mouseDown:e] : [view mouseUp:e];
            }
        }
    }
    // A right click of the person's at (x, y) of the window, or a
    // Control-click with `control`, as the Mac hands it on: when the press
    // opens a menu, the menu takes the button's release while it shows, and
    // the window never gets it (QCocoaMenu::showPopup says so), which
    // clickInView, sending it all the same, does not do. The press is handled
    // before the release is sent, or not, as the menu is in the Mac's; and the
    // menu is then closed with nothing chosen, as the person's Escape or click
    // beside it closes it, which tells its delegate (Qt's, that has the menu
    // of the app's QML closed too).
    Q_INVOKABLE void contextClickInView(QQuickWindow *window, qreal x, qreal y, bool control) const
    {
        NSView *view = reinterpret_cast<NSView *>(window->winId());
        const NSPoint at = [view convertPoint:NSMakePoint(x, view.flipped ? y : view.bounds.size.height - y) toView:nil];
        const NSTimeInterval start = eventTime(0.01);
        const int kept = g_menusKept;
        for (bool down : {true, false}) {
            if (!down) {
                QWindowSystemInterface::flushWindowSystemEvents();
                if (g_menusKept != kept) {
                    if ([g_menu.delegate respondsToSelector:@selector(menuDidClose:)])
                        [g_menu.delegate menuDidClose:g_menu];
                    QWindowSystemInterface::flushWindowSystemEvents();
                    return;
                }
            }
            const NSEventType type = control ? (down ? NSEventTypeLeftMouseDown : NSEventTypeLeftMouseUp)
                                             : (down ? NSEventTypeRightMouseDown : NSEventTypeRightMouseUp);
            NSEvent *e = [NSEvent mouseEventWithType:type location:at modifierFlags:control ? NSEventModifierFlagControl : 0
                                           timestamp:start + (down ? 0 : 0.01) windowNumber:view.window.windowNumber
                                             context:nil eventNumber:0 clickCount:1 pressure:down ? 1 : 0];
            if (control) down ? [view mouseDown:e] : [view mouseUp:e];
            else down ? [view rightMouseDown:e] : [view rightMouseUp:e];
        }
    }
    // A drag of the person's with the left button from (x0, y0) to (x1, y1)
    // of the window, in `steps` moves, as the Mac hands it to the window's
    // view: the press, the moves and the release 20 ms apart, a click of one;
    // the press held still `heldMs` before the first move, the app's events
    // handled meanwhile; with Control (1), Option (2), Shift (4) and Command
    // (8) held, as clickInView takes them. With `hitTested`, to the view
    // AppKit finds under the press, as the window hands it on: a page's or
    // an editor's native view over Qt's, which the drag and the release
    // follow.
    Q_INVOKABLE void dragInView(QQuickWindow *window, qreal x0, qreal y0, qreal x1, qreal y1, int steps, int heldMs = 0,
                                int keys = 0, bool hitTested = false) const
    {
        NSView *view = reinterpret_cast<NSView *>(window->winId());
        NSView *target = view;
        const int moves = std::max(1, steps);
        const NSTimeInterval held = std::max(0, heldMs) / 1000.0;
        const NSTimeInterval start = eventTime(0.02 * (moves + 1) + held);
        for (int i = 0; i <= moves + 1; ++i) {
            const qreal f = std::min(i, moves) / qreal(moves);
            const qreal x = x0 + (x1 - x0) * f, y = y0 + (y1 - y0) * f;
            const NSPoint at = [view convertPoint:NSMakePoint(x, view.flipped ? y : view.bounds.size.height - y) toView:nil];
            const NSEventType type = i == 0 ? NSEventTypeLeftMouseDown : i <= moves ? NSEventTypeLeftMouseDragged : NSEventTypeLeftMouseUp;
            NSEvent *e = [NSEvent mouseEventWithType:type location:at modifierFlags:modifierFlagsOf(keys)
                                           timestamp:start + 0.02 * i + (i > 0 ? held : 0)
                                        windowNumber:view.window.windowNumber context:nil eventNumber:0 clickCount:1
                                            pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
            if (i == 1 && heldMs > 0) {
                QEventLoop wait;
                QTimer::singleShot(heldMs, &wait, &QEventLoop::quit);
                wait.exec();
            }
            answerCurrentEvent();
            g_currentEvent = e;
            if (type == NSEventTypeLeftMouseDown && hitTested) {
                NSView *frame = view.window.contentView.superview;
                NSView *hit = [view.window.contentView hitTest:[frame convertPoint:at fromView:nil]];
                if (hit) target = hit;
            }
            if (type == NSEventTypeLeftMouseDown) [target mouseDown:e];
            else if (type == NSEventTypeLeftMouseDragged) [target mouseDragged:e];
            else [target mouseUp:e];
            g_currentEvent = nil;
        }
    }
    // A drag of dragInView's in its parts, the app's events handled between
    // them: the left press at (x, y) of the window, held down from then on as
    // the Mac answers who asks (NSEvent.pressedMouseButtons); a move of it;
    // its release. With `hitTested`, the press goes to the view AppKit finds
    // under it, and the moves and the release follow it there, as AppKit
    // sends them, even once it is out of the window.
    Q_INVOKABLE void pressInView(QQuickWindow *window, qreal x, qreal y, int keys = 0, bool hitTested = false) const
    {
        NSView *view = reinterpret_cast<NSView *>(window->winId());
        NSEvent *e = buttonEventIn(view, NSEventTypeLeftMouseDown, x, y, keys);
        answerCurrentEvent();
        answerHeldButtons();
        recordSetCursor();
        g_currentEvent = e;
        NSView *target = view;
        if (hitTested) {
            NSView *frame = view.window.contentView.superview;
            NSView *hit = [view.window.contentView hitTest:[frame convertPoint:e.locationInWindow fromView:nil]];
            if (hit) target = hit;
        }
        g_heldButtons = 1;
        [g_pressedView release];
        g_pressedView = [target retain];
        [target mouseDown:e];
        g_currentEvent = nil;
    }
    Q_INVOKABLE void moveInView(QQuickWindow *window, qreal x, qreal y, int keys = 0) const
    {
        NSView *view = reinterpret_cast<NSView *>(window->winId());
        if (!g_pressedView)
            return;
        g_currentEvent = buttonEventIn(view, NSEventTypeLeftMouseDragged, x, y, keys);
        [g_pressedView mouseDragged:g_currentEvent];
        g_currentEvent = nil;
    }
    Q_INVOKABLE void releaseInView(QQuickWindow *window, qreal x, qreal y, int keys = 0) const
    {
        NSView *view = reinterpret_cast<NSView *>(window->winId());
        g_heldButtons = 0;
        NSView *target = g_pressedView;
        g_pressedView = nil;
        g_currentEvent = buttonEventIn(view, NSEventTypeLeftMouseUp, x, y, keys);
        [target mouseUp:g_currentEvent];
        g_currentEvent = nil;
        [target release];
    }
    /// The mouse buttons Qt takes as held down (QGuiApplication::mouseButtons).
    Q_INVOKABLE int qtButtons() const { return int(QGuiApplication::mouseButtons()); }
    /// The cursor the app set last, as its Option-drag sets them
    /// (optiongrip.mm's gripCursor): 1 up and down, 2 left and right, 3 one
    /// with the four-way one's hot spot, 4 the arrow, 0 for any other or none.
    Q_INVOKABLE int resizeCursorShown() const
    {
        NSCursor *now = g_setCursor;
        const auto same = [now](NSCursor *c) {
            return c && now && NSEqualPoints(c.hotSpot, now.hotSpot)
                && [c.image.TIFFRepresentation isEqualToData:now.image.TIFFRepresentation];
        };
        NSCursor *upDown = NSCursor.resizeUpDownCursor, *leftRight = NSCursor.resizeLeftRightCursor;
        if (@available(macOS 15, *)) {
            upDown = [NSCursor frameResizeCursorFromPosition:NSCursorFrameResizePositionTop
                                                inDirections:NSCursorFrameResizeDirectionsAll];
            leftRight = [NSCursor frameResizeCursorFromPosition:NSCursorFrameResizePositionLeft
                                                   inDirections:NSCursorFrameResizeDirectionsAll];
        }
        return !now ? 0 : same(upDown) ? 1 : same(leftRight) ? 2 : NSEqualPoints(now.hotSpot, NSMakePoint(8, 8)) ? 3
            : same(NSCursor.arrowCursor) ? 4 : 0;
    }
    // A left button's event of `type` at (x, y) of `view`, Qt's view, with
    // `keys` held, as dragInView makes them.
    NSEvent *buttonEventIn(NSView *view, NSEventType type, qreal x, qreal y, int keys) const
    {
        const NSPoint at = [view convertPoint:NSMakePoint(x, view.flipped ? y : view.bounds.size.height - y) toView:nil];
        return [NSEvent mouseEventWithType:type location:at modifierFlags:modifierFlagsOf(keys)
                                 timestamp:eventTime(0) windowNumber:view.window.windowNumber context:nil
                               eventNumber:0 clickCount:1 pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
    }
    // A turn of the wheel at (x, y) of the window, with Control (1), Option
    // (2), Shift (4) and Command (8) held, as Qt's view hands it on
    // (QNSView scrollWheel: in qnsview_mouse.mm): a mouse's `delta` notches,
    // each one 120 and 20 pixels; or, with `trackpad`, a trackpad's scroll of
    // `delta` pixels, twice that in angle, in a Began, a Changed and an
    // Ended event, its keys as they were when it began, and `momentum` more
    // after them (Qt.ScrollMomentum), as the fingers lift. A wheel event
    // made from a CGEvent has no window, and QNSView reads its point from
    // its window: the view's hand-over is stood in for here, the events
    // handled before this returns. With `sideways`, along x instead, as a
    // trackpad's swipe to the side or a mouse's tilted wheel is.
    Q_INVOKABLE void wheelInView(QQuickWindow *window, qreal x, qreal y, int delta, int held, bool trackpad, int momentum = 0,
                                 bool sideways = false) const
    {
        const QPointF at(x, y);
        const QPointF global = window->mapToGlobal(at);
        const Qt::KeyboardModifiers modifiers = (held & 1 ? Qt::ControlModifier : Qt::NoModifier)
            | (held & 2 ? Qt::AltModifier : Qt::NoModifier) | (held & 4 ? Qt::ShiftModifier : Qt::NoModifier)
            | (held & 8 ? Qt::MetaModifier : Qt::NoModifier);
        const auto send = [&](const QPointingDevice *device, int pixels, int angle, Qt::ScrollPhase phase, Qt::MouseEventSource source) {
            const QPoint p = sideways ? QPoint(pixels, 0) : QPoint(0, pixels), a = sideways ? QPoint(angle, 0) : QPoint(0, angle);
            QWindowSystemInterface::handleWheelEvent(window, ulong(eventTime(0.01) * 1000), device, at, global,
                                                     p, a, modifiers, phase, source);
        };
        if (!trackpad) {
            for (int i = 0; i < std::abs(delta); ++i)
                send(QPointingDevice::primaryPointingDevice(), delta > 0 ? 20 : -20, delta > 0 ? 120 : -120,
                     Qt::NoScrollPhase, Qt::MouseEventNotSynthesized);
        } else {
            const int first = delta / 2;
            send(trackpadDevice(), first, 2 * first, Qt::ScrollBegin, Qt::MouseEventSynthesizedBySystem);
            send(trackpadDevice(), delta - first, 2 * (delta - first), Qt::ScrollUpdate, Qt::MouseEventSynthesizedBySystem);
            for (int i = 0; i < momentum; ++i)
                send(trackpadDevice(), delta > 0 ? 10 : -10, delta > 0 ? 20 : -20, Qt::ScrollMomentum, Qt::MouseEventSynthesizedBySystem);
            send(trackpadDevice(), 0, 0, Qt::ScrollEnd, Qt::MouseEventSynthesizedBySystem);
        }
        QWindowSystemInterface::flushWindowSystemEvents();
    }
    // One event of a trackpad's scroll at (x, y) of the window, of `pixels`
    // along y, timed now: its Began (`phase` 0), a Changed (1), one after the
    // fingers lift (2, Qt.ScrollMomentum) or its Ended (3); a scroll spread
    // over frames as the person's is, sent one event a frame.
    Q_INVOKABLE void trackpadStep(QQuickWindow *window, qreal x, qreal y, int pixels, int phase) const
    {
        static const Qt::ScrollPhase phases[] = { Qt::ScrollBegin, Qt::ScrollUpdate, Qt::ScrollMomentum, Qt::ScrollEnd };
        const QPointF at(x, y);
        QWindowSystemInterface::handleWheelEvent(window, ulong(eventTime(0) * 1000), trackpadDevice(), at, window->mapToGlobal(at),
                                                 QPoint(0, pixels), QPoint(0, 2 * pixels), Qt::NoModifier,
                                                 phases[std::clamp(phase, 0, 3)], Qt::MouseEventSynthesizedBySystem);
        QWindowSystemInterface::flushWindowSystemEvents();
    }
    // A trackpad's pinch at (x, y) of the window, as Qt's view hands it on
    // (QNSView magnifyWithEvent: in qnsview_gestures.mm): its begin, a zoom
    // by each magnification of `steps` (0.1 for a tenth wider), and its end.
    // A magnify NSEvent cannot be made: the view's hand-over is stood in for,
    // the events handled before this returns.
    Q_INVOKABLE void pinchInView(QQuickWindow *window, qreal x, qreal y, const QVariantList &steps) const
    {
        const QPointF at(x, y);
        const QPointF global = window->mapToGlobal(at);
        QWindowSystemInterface::handleGestureEvent(window, ulong(eventTime(0.01) * 1000), trackpadDevice(),
                                                   Qt::BeginNativeGesture, at, global);
        for (const QVariant &step : steps)
            QWindowSystemInterface::handleGestureEventWithRealValue(window, ulong(eventTime(0.01) * 1000), trackpadDevice(),
                                                                    Qt::ZoomNativeGesture, step.toReal(), at, global);
        QWindowSystemInterface::handleGestureEvent(window, ulong(eventTime(0.01) * 1000), trackpadDevice(),
                                                   Qt::EndNativeGesture, at, global);
        QWindowSystemInterface::flushWindowSystemEvents();
    }
    // A trackpad's pinch, zooming by `by`, over (x, y) of the Dashboard's page
    // in `window`, as the app has it before any of its windows: made of the
    // fields the system fills in for one.
    Q_INVOKABLE void pinchDashboard(QQuickWindow *window, qreal x, qreal y, qreal by) const
    {
        @autoreleasepool {
            WKWebView *page = dashboardOf(window);
            const NSPoint at = [page.window convertPointToScreen:[page convertPoint:NSMakePoint(x, page.flipped ? y : page.bounds.size.height - y) toView:nil]];
            CGEventRef e = CGEventCreate(nullptr);
            CGEventSetType(e, CGEventType(29));
            CGEventSetIntegerValueField(e, CGEventField(110), 8);
            CGEventSetDoubleValueField(e, CGEventField(113), by);
            CGEventSetIntegerValueField(e, CGEventField(132), 2);
            CGEventSetLocation(e, CGPointMake(at.x, NSMaxY(NSScreen.screens.firstObject.frame) - at.y));
            NSEvent *pinch = [NSEvent eventWithCGEvent:e];
            CFRelease(e);
            if (pinch.type != NSEventTypeMagnify)
                qWarning("no pinch made: %d", int(pinch.type));
            [NSApp sendEvent:pinch];
        }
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
    // A key of the person's as the Mac hands it to the window's view, with
    // Control (1), Option (2), Shift (4) and Command (8) held: Qt's
    // shortcuts see it first, then the input method, then the item with the
    // keyboard. Not the menu bar, whose key equivalents the Mac tries before
    // the view. The key is the app's current event meanwhile
    // (answerCurrentEvent). `characters` as the Mac gives them with the keys
    // held, `bare` without; `code` the key's virtual key code.
    Q_INVOKABLE void press(QQuickWindow *window, const QString &characters, const QString &bare, int code, int held) const
    {
        answerCurrentEvent();
        NSView *view = reinterpret_cast<NSView *>(window->winId());
        const NSEventModifierFlags flags = (held & 1 ? NSEventModifierFlagControl : 0) | (held & 2 ? NSEventModifierFlagOption : 0)
            | (held & 4 ? NSEventModifierFlagShift : 0) | (held & 8 ? NSEventModifierFlagCommand : 0);
        for (NSEventType type : {NSEventTypeKeyDown, NSEventTypeKeyUp}) {
            NSEvent *e = [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:flags
                                         timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:view.window.windowNumber
                                           context:nil characters:characters.toNSString() charactersIgnoringModifiers:bare.toNSString()
                                         isARepeat:NO keyCode:ushort(code)];
            g_currentEvent = e;
            if (type == NSEventTypeKeyDown) [view keyDown:e];
            else [view keyUp:e];
            g_currentEvent = nil;
        }
    }
    /// Control (1), Option (2), Shift (4) and Command (8) held down from now
    /// on, as the Mac answers who asks which are (NSEvent.modifierFlags);
    /// 0, the person's again.
    Q_INVOKABLE void holdKeys(int held) const
    {
        answerHeldKeys();
        g_heldKeys = modifierFlagsOf(held);
    }
    /// Whether `item` takes a key of the menu bar's for itself, asked as the
    /// menu bar asks the item with the keyboard (QNSMenu's
    /// menuHasKeyEquivalent:), with Control (1), Option (2), Shift (4) and
    /// Command (8) held, as the app maps them.
    Q_INVOKABLE bool takesMenuKey(QObject *item, int key, int held) const
    {
        const Qt::KeyboardModifiers modifiers = (held & 1 ? Qt::ControlModifier : Qt::NoModifier)
            | (held & 2 ? Qt::AltModifier : Qt::NoModifier) | (held & 4 ? Qt::ShiftModifier : Qt::NoModifier)
            | (held & 8 ? Qt::MetaModifier : Qt::NoModifier);
        QKeyEvent override(QEvent::ShortcutOverride, key, modifiers);
        override.ignore();
        QCoreApplication::sendEvent(item, &override);
        return override.isAccepted();
    }
    /// Fires the menu bar's item `title` of the menu `menu`, as the window's
    /// view does when it is key (QNSView's menu helper, which takes the
    /// Mac's cut:, copy:, paste: and selectAll: for Qt's items and hands
    /// them on to qt_itemFired:). Not from a key: the app is not in front,
    /// so no window is key and AppKit finds nothing to take the item; ask
    /// takesMenuKey first.
    Q_INVOKABLE bool fireMenuItem(const QString &menu, const QString &title) const
    {
        for (NSMenuItem *top in NSApp.mainMenu.itemArray) {
            if (QString::fromNSString(top.title) != menu) continue;
            for (NSMenuItem *item in top.submenu.itemArray) {
                if (QString::fromNSString(item.title) != title) continue;
                return [NSApp sendAction:NSSelectorFromString(@"qt_itemFired:") to:NSApp.delegate from:item];
            }
        }
        return false;
    }
    /// The person's choice of the item `title` of the menu bar's menu `menu`,
    /// sent as the Mac sends it: to the view with the keyboard in the key
    /// window, Qt's active one, or the first above it that takes it. The class
    /// of the one that did, or "none", and "off" for an item that cannot be
    /// chosen.
    Q_INVOKABLE QString chooseInMenuBar(const QString &menu, const QString &title) const
    {
        for (NSMenuItem *top in NSApp.mainMenu.itemArray) {
            if (QString::fromNSString(top.title) != menu) continue;
            [top.submenu update];
            for (NSMenuItem *item in top.submenu.itemArray) {
                if (QString::fromNSString(item.title) != title) continue;
                if (!item.enabled) return QStringLiteral("off");
                id target = [NSApp targetForAction:item.action to:item.target from:item];
                const QString taker = target ? QString::fromNSString(NSStringFromClass([target class])) : QStringLiteral("none");
                [NSApp sendAction:item.action to:item.target from:item];
                return taker;
            }
        }
        return QStringLiteral("none");
    }
    /// The titles of the menu bar's menu `menu`, those not hidden, in order.
    Q_INVOKABLE QStringList menuTitles(const QString &menu) const
    {
        QStringList out;
        for (NSMenuItem *top in NSApp.mainMenu.itemArray) {
            if (QString::fromNSString(top.title) != menu) continue;
            for (NSMenuItem *item in top.submenu.itemArray)
                if (!item.hidden && !item.separatorItem) out << QString::fromNSString(item.title);
        }
        return out;
    }
    /// A key of the person's, pressed in `window` and handed, as the Mac does,
    /// to the view that has the keyboard there, a web page's own too; `code`
    /// is its virtual key code.
    /// With `plain`, what the key types without Option, Option is held.
    Q_INVOKABLE void keyTyped(QQuickWindow *window, const QString &text, int code, const QString &plain = QString()) const
    {
        NSWindow *w = reinterpret_cast<NSView *>(window->winId()).window;
        for (NSEventType type : {NSEventTypeKeyDown, NSEventTypeKeyUp}) {
            NSEvent *key = [NSEvent keyEventWithType:type location:NSZeroPoint
                                       modifierFlags:plain.isEmpty() ? 0 : NSEventModifierFlagOption
                                           timestamp:NSProcessInfo.processInfo.systemUptime
                                        windowNumber:w.windowNumber context:nil characters:text.toNSString()
                         charactersIgnoringModifiers:(plain.isEmpty() ? text : plain).toNSString()
                                           isARepeat:NO keyCode:ushort(code)];
            // Taken from the app's queue, it is NSApp.currentEvent, as a key of
            // the person's is: Qt tells by it a key from an input method's text.
            [NSApp postEvent:key atStart:YES];
            [w sendEvent:[NSApp nextEventMatchingMask:NSEventMaskFromType(type) untilDate:nil
                                               inMode:NSDefaultRunLoopMode dequeue:YES] ?: key];
        }
    }
    /// Whether `page`, a browser pane's, would let a navigation of `type` (a
    /// WKNavigationType) go to `address`, one of the app's own pages, as
    /// WebKit asks it. A yes spends the leave there is for it.
    Q_INVOKABLE bool mayGo(QObject *page, const QString &address, int type) const
    {
        auto *view = qobject_cast<NativeWebView *>(page);
        return view && view->nativeMayShowAppPage([NSURL URLWithString:address.toNSString()], type);
    }
    // The Mac's input method, as it talks to the window's view, its input
    // client. A key's own composing does not happen here, not even with a
    // text box holding the keyboard (the view's input context is not made
    // the current one, the harness not in front): these stand in for its
    // calls once it has the key.
    /// Text put in: what a composition ends in, or the Character Viewer's
    /// (Emoji & Symbols), which no key brings.
    Q_INVOKABLE void insertText(QQuickWindow *window, const QString &text) const
    {
        NSView<NSTextInputClient> *view = reinterpret_cast<NSView<NSTextInputClient> *>(window->winId());
        [view insertText:text.toNSString() replacementRange:NSMakeRange(NSNotFound, 0)];
    }
    /// Text being composed, as a dead key's accent waits for the next key.
    Q_INVOKABLE void markText(QQuickWindow *window, const QString &text) const
    {
        NSView<NSTextInputClient> *view = reinterpret_cast<NSView<NSTextInputClient> *>(window->winId());
        [view setMarkedText:text.toNSString() selectedRange:NSMakeRange(NSUInteger(text.size()), 0)
           replacementRange:NSMakeRange(NSNotFound, 0)];
    }

    // ---- the clipboard and drops, on the harness's own pasteboards (keepPasteboardsOwn)
    /// A picture alone on the clipboard.
    Q_INVOKABLE void copyPicture(int width, int height) const { putPicture(g_clipboard, width, height); }
    /// Text alone on the clipboard.
    Q_INVOKABLE void copyText(const QString &text) const
    {
        [g_clipboard clearContents];
        [g_clipboard setString:text.toNSString() forType:NSPasteboardTypeString];
    }
    /// Nothing on the clipboard.
    Q_INVOKABLE void clearClipboard() const { [g_clipboard clearContents]; }
    /// What Qt's clipboard says it holds, as the app reads it.
    Q_INVOKABLE QStringList clipboardFormats() const
    {
        const QMimeData *data = QGuiApplication::clipboard()->mimeData();
        return data ? data->formats() : QStringList();
    }
    /// A picture alone on the drag pasteboard, for a drag that brings no path.
    Q_INVOKABLE void dragPicture(int width, int height) const { putPicture(g_dragboard, width, height); }
    /// A drag of the person's over a point of `window`, as the Mac's reaches
    /// Qt, with the files and links of `urls` (none: what the drag pasteboard
    /// holds alone); the action taken, 0 for none.
    Q_INVOKABLE int dragOver(QQuickWindow *window, qreal x, qreal y, const QStringList &urls)
    {
        if (!m_dragged) {
            m_dragged.reset(new QMimeData);
            QList<QUrl> list;
            for (const QString &u : urls) list << QUrl(u);
            if (!list.isEmpty()) m_dragged->setUrls(list);
        }
        const QPlatformDragQtResponse r = QWindowSystemInterface::handleDrag(window, m_dragged.get(), QPointF(x, y).toPoint(),
                                                                             Qt::CopyAction | Qt::MoveAction | Qt::LinkAction,
                                                                             Qt::LeftButton, Qt::NoModifier);
        return r.isAccepted() ? int(r.acceptedAction()) : 0;
    }
    /// That drag dropped there; the action taken, 0 for none.
    Q_INVOKABLE int drop(QQuickWindow *window, qreal x, qreal y)
    {
        if (!m_dragged) return 0;
        const QPlatformDropQtResponse r = QWindowSystemInterface::handleDrop(window, m_dragged.get(), QPointF(x, y).toPoint(),
                                                                             Qt::CopyAction | Qt::MoveAction | Qt::LinkAction,
                                                                             Qt::LeftButton, Qt::NoModifier);
        m_dragged.reset();
        return r.isAccepted() ? int(r.acceptedAction()) : 0;
    }
    /// That drag gone from the window, not dropped.
    Q_INVOKABLE void dragAway(QQuickWindow *window)
    {
        QWindowSystemInterface::handleDrag(window, nullptr, QPoint(), Qt::IgnoreAction, Qt::NoButton, Qt::NoModifier);
        m_dragged.reset();
    }
    /// The text on the clipboard; "" for none.
    Q_INVOKABLE QString clipboardText() const { return QString::fromNSString([g_clipboard stringForType:NSPasteboardTypeString] ?: @""); }
    /// The HTML there; "" for none.
    Q_INVOKABLE QString clipboardHtml() const { return QString::fromNSString([g_clipboard stringForType:NSPasteboardTypeHTML] ?: @""); }
    /// The clipboard's types (types), and its picture of type `type`
    /// (public.png, public.tiff): its size in pixels (width, height) and in
    /// points (pointWidth, pointHeight), whether it has alpha (alpha), and,
    /// a PNG's, its pixels, rows of BGRA (pixels); its types alone for none.
    Q_INVOKABLE QVariantMap clipboardPicture(const QString &type) const
    {
        QStringList types;
        for (NSString *t in g_clipboard.types) types << QString::fromNSString(t);
        NSData *data = [g_clipboard dataForType:type.toNSString()];
        NSBitmapImageRep *rep = data ? [NSBitmapImageRep imageRepWithData:data] : nil;
        if (!rep) return { { QStringLiteral("types"), types }, { QStringLiteral("width"), 0 } };
        const QImage image = QImage::fromData(QByteArray::fromNSData(data), "PNG").convertToFormat(QImage::Format_ARGB32);
        return { { QStringLiteral("types"), types },
                 { QStringLiteral("width"), int(rep.pixelsWide) }, { QStringLiteral("height"), int(rep.pixelsHigh) },
                 { QStringLiteral("pointWidth"), rep.size.width }, { QStringLiteral("pointHeight"), rep.size.height },
                 { QStringLiteral("alpha"), bool(rep.hasAlpha) },
                 { QStringLiteral("pixels"), image.isNull() ? QByteArray()
                                                            : QByteArray(reinterpret_cast<const char *>(image.constBits()), image.sizeInBytes()) } };
    }

    // ---- menus, kept from the screen (keepMenusUnseen)
    /// The items of the last menu that would have shown since forgetMenu():
    /// each one's title, with " (off)" after one that cannot be chosen, and
    /// "-" for a line between them; none for no menu.
    Q_INVOKABLE QStringList menuShown() const
    {
        QStringList items;
        for (NSMenuItem *item in g_menu.itemArray)
            items << (item.separatorItem ? QStringLiteral("-")
                                         : QString::fromNSString(item.title) + (item.enabled ? QString() : QStringLiteral(" (off)")));
        return items;
    }
    /// Whether AppKit would add its context-menu plug-ins, AutoFill and
    /// Services, to the last menu that would have shown: its
    /// allowsContextMenuPlugIns as it was handed over.
    Q_INVOKABLE bool menuTakesPlugIns() const { return g_menu.allowsContextMenuPlugIns; }
    Q_INVOKABLE void forgetMenu() const
    {
        [g_menu release];
        g_menu = nil;
    }
    /// That menu closed, as the Mac tells of it once a choice is made or none:
    /// for one opened other than with contextClickInView, which does so. Qt
    /// has it closed a turn of the event loop later: opened again before
    /// that, it does not show.
    Q_INVOKABLE void closeMenu() const
    {
        if ([g_menu.delegate respondsToSelector:@selector(menuDidClose:)]) [g_menu.delegate menuDidClose:g_menu];
        QWindowSystemInterface::flushWindowSystemEvents();
        forgetMenu();
    }
    /// The person's choice of the item titled `title` in that menu; false
    /// when it has none, or one that cannot be chosen.
    Q_INVOKABLE bool chooseInMenu(const QString &title) const
    {
        NSMenu *menu = [[g_menu retain] autorelease];
        const NSInteger i = [menu indexOfItemWithTitle:title.toNSString()];
        if (i < 0 || ![menu itemAtIndex:i].enabled) return false;
        [menu performActionForItemAtIndex:i];
        return true;
    }
    /// The item titled `title` in that menu: whether it is ticked (on), its
    /// key (key) and the keys held with it, Control (1), Option (2), Shift
    /// (4) and Command (8) (held); empty for none.
    Q_INVOKABLE QVariantMap menuItemOf(const QString &title) const
    {
        const NSInteger i = [g_menu indexOfItemWithTitle:title.toNSString()];
        if (i < 0) return {};
        NSMenuItem *item = [g_menu itemAtIndex:i];
        const NSEventModifierFlags m = item.keyEquivalentModifierMask;
        return { { QStringLiteral("on"), item.state == NSControlStateValueOn },
                 { QStringLiteral("key"), QString::fromNSString(item.keyEquivalent) },
                 { QStringLiteral("held"), (m & NSEventModifierFlagControl ? 1 : 0) | (m & NSEventModifierFlagOption ? 2 : 0)
                                           | (m & NSEventModifierFlagShift ? 4 : 0) | (m & NSEventModifierFlagCommand ? 8 : 0) } };
    }
    /// The items of the submenu titled `submenu` in that menu, as
    /// menuShown has them, with " (on)" after one ticked; none for no such
    /// submenu.
    Q_INVOKABLE QStringList submenuShown(const QString &submenu) const
    {
        QStringList items;
        for (NSMenuItem *item in submenuOf(submenu).itemArray)
            items << (item.separatorItem ? QStringLiteral("-")
                                         : QString::fromNSString(item.title) + (item.enabled ? QString() : QStringLiteral(" (off)"))
                                               + (item.state == NSControlStateValueOn ? QStringLiteral(" (on)") : QString()));
        return items;
    }
    /// The person's choice of the item titled `title` in the submenu titled
    /// `submenu`; false when there is none, or one that cannot be chosen.
    Q_INVOKABLE bool chooseInSubmenu(const QString &submenu, const QString &title) const
    {
        NSMenu *menu = [[submenuOf(submenu) retain] autorelease];
        const NSInteger i = [menu indexOfItemWithTitle:title.toNSString()];
        if (i < 0 || ![menu itemAtIndex:i].enabled) return false;
        [menu performActionForItemAtIndex:i];
        return true;
    }
    // ---- as VoiceOver finds and does it, through the window's native view
    /// The element named `name` in the window: its role (role) and its value
    /// (value), a checkbox's 1 while ticked; empty for none.
    Q_INVOKABLE QVariantMap accessible(QQuickWindow *window, const QString &name) const
    {
        id element = accessibleIn(reinterpret_cast<NSView *>(window->winId()), name.toNSString(), 0);
        if (!element) return {};
        id value = [element accessibilityValue];
        return { { QStringLiteral("role"), QString::fromNSString([element accessibilityRole]) },
                 { QStringLiteral("value"), QString::fromNSString([value description]) } };
    }
    /// VoiceOver's press of it (VO-Space); false for none.
    Q_INVOKABLE bool pressAccessible(QQuickWindow *window, const QString &name) const
    {
        id element = accessibleIn(reinterpret_cast<NSView *>(window->winId()), name.toNSString(), 0);
        if (!element) return false;
        // As Qt's elements take it (QMacAccessibilityElement).
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        [element accessibilityPerformAction:NSAccessibilityPressAction];
#pragma clang diagnostic pop
        return true;
    }
private:
    static id accessibleIn(id element, NSString *name, int depth)
    {
        for (id child in [element accessibilityChildren]) {
            for (id text in @[ [child accessibilityLabel] ?: @"", [child accessibilityTitle] ?: @"" ])
                if ([text isEqualToString:name]) return child;
            if (id found = depth < 60 ? accessibleIn(child, name, depth + 1) : nil) return found;
        }
        return nil;
    }
    static NSMenu *submenuOf(const QString &title)
    {
        const NSInteger i = [g_menu indexOfItemWithTitle:title.toNSString()];
        return i < 0 ? nil : [g_menu itemAtIndex:i].submenu;
    }
    // The trackpad Qt's view says a pinch and a scroll with pixels come from
    // (QCocoaTouch::getTouchDevice, and a mouse made one in scrollWheel:).
    static const QPointingDevice *trackpadDevice()
    {
        static QPointingDevice *device = [] {
            auto *d = new QPointingDevice(QStringLiteral("trackpad or magic mouse"), 0x7ac9ad,
                                          QInputDevice::DeviceType::TouchPad, QPointingDevice::PointerType::Finger,
                                          QInputDevice::Capability::Position | QInputDevice::Capability::Scroll
                                              | QInputDevice::Capability::PixelScroll,
                                          10, 0);
            QWindowSystemInterface::registerInputDevice(d);
            return d;
        }();
        return device;
    }
    // When the person's next event comes, in seconds since the Mac started,
    // as it times them: now, but never before the last one sent, which a
    // click or a drag times `span` ahead of the clock, its events following
    // one another faster than they are sent.
    NSTimeInterval eventTime(NSTimeInterval span) const
    {
        const NSTimeInterval at = std::max(NSProcessInfo.processInfo.systemUptime, m_lastEventTime);
        m_lastEventTime = at + span;
        return at;
    }

    std::unique_ptr<QMimeData> m_dragged;
    mutable NSTimeInterval m_lastEventTime = 0;
    std::unique_ptr<QTcpServer> m_server;   // listenHere
    int m_reached = 0;
    std::unique_ptr<QTimer> m_endTimer;      // endDiagramProcessWhenDrawing
    QString m_endWhenDrawing;
    int m_diagramEndings = 0;
};

// The harness's windows on the Mac's screen are drawn (Qt draws what is
// exposed) but never seen, clicked or brought to the front of another app's.
static void hideOnScreen(NSWindow *window)
{
    objc_setAssociatedObject(window, &kShown, @YES, OBJC_ASSOCIATION_RETAIN);
    window.alphaValue = 0;
    window.ignoresMouseEvents = YES;
    if (!objc_getAssociatedObject(window, &kBehavior))
        objc_setAssociatedObject(window, &kBehavior, @(window.collectionBehavior), OBJC_ASSOCIATION_RETAIN);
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
    // An action sent to no view of its own goes to the one with the keyboard in
    // the key window: Qt's active one.
    method_setImplementation(class_getInstanceMethod(NSApplication.class, @selector(keyWindow)),
                             imp_implementationWithBlock(^NSWindow *(NSApplication *) {
        QWindow *w = QGuiApplication::focusWindow();
        return w && w->handle() ? reinterpret_cast<NSView *>(w->winId()).window : nil;
    }));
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
    // platform cannot do. And Qt's key map, the first time it meets a key of
    // Probe.press: that key is not NSApp's current event, which Qt would read
    // it from; it reads the keyboard layout instead.
    static const QList<QString> known = {
        QStringLiteral("variable-width font"), QStringLiteral("Populating font family aliases"),
        QStringLiteral("DaemonClient"), QStringLiteral("PersistentPty"),
        QStringLiteral("Cannot call method 'restart' of null"), QStringLiteral("QProcess: Destroyed"),
        QStringLiteral("propagateSizeHints"), QStringLiteral("raise()"),
        QStringLiteral("Could not map key to character for event"),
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
    keepPasteboardsOwn();
    keepSimulatorsUnreached();
    if (qEnvironmentVariableIntValue("MOVETAB_MENUS") == 1)
        keepMenusUnseen();
    QApplication app(argc, argv);
    // Control as the Control key and Command as Meta, as main.cpp has them,
    // for a test that presses them as the Mac hands them over (Probe.press).
    if (qEnvironmentVariableIntValue("MOVETAB_MAC_KEYS") == 1)
        app.setAttribute(Qt::AA_MacDontSwapCtrlAndMeta, true);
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

    // A test drives the stand-in; with MOVETAB_SPEECH=silent the Mac's own
    // backend runs, which then hears nothing and plays nothing. Before the
    // engine, as in main.cpp, so it outlives the QML that reads it.
    auto speechStandIn = std::make_unique<SpeechStandIn>();
    SpeechStandIn *speechStandInSeen = speechStandIn.get();
    std::unique_ptr<SpeechBackend> speechBackend;
    if (qEnvironmentVariable("MOVETAB_SPEECH") == QLatin1String("silent"))
        speechBackend = makeAppleSpeechBackend(true);
    else
        speechBackend = std::move(speechStandIn);
    SpeechService speech(std::move(speechBackend));
    // Silent: it opens no audio output, and keeps its calls for the tests.
    PrintingSound printingSound(true);
    QQmlApplicationEngine engine;
    engine.setOfflineStoragePath(QDir::homePath() + QStringLiteral("/OfflineStorage"));
    qmlRegisterType<FontManager>("CoolRetroTerm", 1, 0, "FontManager");
    qmlRegisterType<NativeWebView>("CoolRetroTerm", 1, 0, "NativeWebView");
    qmlRegisterType<DashboardView>("CoolRetroTerm", 1, 0, "DashboardView");
    qmlRegisterType<FilePaneView>("CoolRetroTerm", 1, 0, "FilePaneView");
    qmlRegisterType<SimulatorView>("CoolRetroTerm", 1, 0, "SimulatorView");
    qmlRegisterType<AndroidEmulatorView>("CoolRetroTerm", 1, 0, "AndroidEmulatorView");
    qmlRegisterType<CodeHighlighter>("CoolRetroTerm", 1, 0, "CodeHighlighter");
    qmlRegisterType<CurvedPointer>("CoolRetroTerm", 1, 0, "CurvedPointer");
    qmlRegisterType<PaintWatcher>("CoolRetroTerm", 1, 0, "PaintWatcher");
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
    keepTextClickTimes(&app);
    FilePanes filePanes;
    SimulatorDevices simulatorDevices;
    AndroidEmulators androidEmulators;
    AndroidMicrophones androidMicrophones;
    DeviceControl deviceControl(&androidEmulators);
    TranslationPopover translationPopover;
    ShareHelper shareHelper;
    AiSessionLookup aiSessions;
    PlainScrollback scrollbackHelper;
    MermaidRenderer diagrams;
    g_diagrams = &diagrams;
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
    static AiUses aiUses;
    c->setContextProperty("aiUses", &aiUses);
    c->setContextProperty("scrollbackHelper", &scrollbackHelper);
    c->setContextProperty("speech", &speech);
    c->setContextProperty("speechStandIn", speechStandInSeen);
    c->setContextProperty("printingSound", &printingSound);
    c->setContextProperty("diagrams", &diagrams);
    for (const char *name : {"companionAppName", "companionAppDesc", "companionAppUrl", "companionAppCaption"})
        c->setContextProperty(QLatin1String(name), QString());
    c->setContextProperty("probe", &probe);

    engine.addImportPath(QString::fromLocal8Bit(argv[1]));
    engine.addImageProvider(QStringLiteral("sfsymbol"), new SFSymbolProvider);
    engine.addImageProvider(QStringLiteral("mermaid"), diagrams.imageProvider());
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
    // As main() does with a close the daemon asks for, an AI tool's or a paired device's.
    QObject::connect(Konsole::DaemonClient::instance(), &Konsole::DaemonClient::windowControlRequested, &app,
                     [root](quint8 action, quint32 windowId, quint16, const QString &sessionId, quint8 origin,
                            const QString &expectedTabId, const QString &tool) {
        const char *const close = sessionId.isEmpty()                   ? nullptr
                                : action == WINDOW_CONTROL_CLOSE_TAB  ? "closeTabOfSession"
                                : action == WINDOW_CONTROL_CLOSE_PANE ? "closePaneInWindow" : nullptr;
        if (close)
            QMetaObject::invokeMethod(root, close, Q_ARG(QVariant, windowId), Q_ARG(QVariant, sessionId),
                                      Q_ARG(QVariant, origin == WINDOW_CONTROL_FROM_DEVICE),
                                      Q_ARG(QVariant, expectedTabId), Q_ARG(QVariant, tool));
    }, Qt::QueuedConnection);
    QuitFilter quitFilter(root);
    app.installEventFilter(&quitFilter);
    QObject::connect(&app, &QCoreApplication::aboutToQuit, [root] { QMetaObject::invokeMethod(root, "saveSessionState"); });
    const int code = app.exec();
    letPasteboardsGo();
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
