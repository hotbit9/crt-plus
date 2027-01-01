#import <Cocoa/Cocoa.h>
#include <QMenu>
#include <QAction>
#include <QMetaMethod>
#include <QMetaObject>
#include <QObject>
#include <QSet>
#include "DaemonClient.h"
#ifdef HAVE_SPARKLE
#import <Sparkle/Sparkle.h>
static SPUStandardUpdaterController *s_sparkleController = nil;
static id<SPUUpdaterDelegate> s_sparkleDelegate = nil;
#endif

// Finder Services provider: handles "New CRT Plus at Folder" and
// "New CRT Plus Tab at Folder" from Finder's right-click → Services menu.
@interface ServiceProvider : NSObject
@property (assign) QObject *rootObject;
- (void)openFolderInTerminal:(NSPasteboard *)pboard
                    userData:(NSString *)userData
                       error:(NSString **)error;
- (void)openFolderInTab:(NSPasteboard *)pboard
               userData:(NSString *)userData
                  error:(NSString **)error;
@end

@implementation ServiceProvider

- (NSString *)folderPathFromPasteboard:(NSPasteboard *)pboard
{
    NSArray<NSURL *> *urls = [pboard readObjectsForClasses:@[[NSURL class]]
                                                   options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
    if (urls.count == 0) return nil;
    return urls.firstObject.path;
}

- (void)openFolderInTerminal:(NSPasteboard *)pboard
                    userData:(NSString *)userData
                       error:(NSString **)error
{
    Q_UNUSED(userData);
    NSString *path = [self folderPathFromPasteboard:pboard];
    if (!path) {
        if (error) *error = @"No folder URL on pasteboard";
        return;
    }

    QMetaObject::invokeMethod(_rootObject, "createWindowAtFolder",
                              Q_ARG(QVariant, QString::fromNSString(path)));
}

- (void)openFolderInTab:(NSPasteboard *)pboard
               userData:(NSString *)userData
                  error:(NSString **)error
{
    Q_UNUSED(userData);
    NSString *path = [self folderPathFromPasteboard:pboard];
    if (!path) {
        if (error) *error = @"No folder URL on pasteboard";
        return;
    }

    QMetaObject::invokeMethod(_rootObject, "createTabInActiveWindow",
                              Q_ARG(QVariant, QString::fromNSString(path)));
}
@end

void setRegularApp() {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
}

// A terminal is waited on whenever it is open: without this, macOS may throttle
// it (App Nap, timer coalescing) and schedule it like background work while the
// Mac is busy. Held for the life of the app: retained, as this target has no
// ARC, and never ended.
void holdLatencyCriticalActivity() {
    static id<NSObject> activity = [[[NSProcessInfo processInfo]
        beginActivityWithOptions:(NSActivityUserInitiated | NSActivityLatencyCritical)
                          reason:@"Terminal sessions"] retain];
    (void)activity;
}

void setDockBadge(int count) {
    if (count > 0)
        [[NSApp dockTile] setBadgeLabel:[NSString stringWithFormat:@"%d", count]];
    else
        [[NSApp dockTile] setBadgeLabel:nil];
}

// Marks a QAction's native NSMenuItem as an alternate that appears when
// Option is held. The action must be the item immediately after the primary.
// This is the standard macOS pattern (e.g. Finder's "Open" / "Open in New Tab").
void markAsAlternate(QMenu *menu, QAction *altAction)
{
    NSMenu *nativeMenu = menu->toNSMenu();
    if (!nativeMenu) return;

    NSString *title = altAction->text().toNSString();
    NSInteger idx = [nativeMenu indexOfItemWithTitle:title];
    if (idx == -1) return;

    NSMenuItem *item = [nativeMenu itemAtIndex:idx];
    item.keyEquivalentModifierMask = NSEventModifierFlagOption;
    item.alternate = YES;
}

void registerServiceProvider(QObject *rootObject)
{
    ServiceProvider *provider = [[ServiceProvider alloc] init];
    provider.rootObject = rootObject;
    [NSApp setServicesProvider:provider];
    [NSApp registerServicesMenuSendTypes:@[NSPasteboardTypeFileURL]
                             returnTypes:@[]];
}

void registerSleepWakeHandler()
{
    NSWorkspace *ws = [NSWorkspace sharedWorkspace];
    [[ws notificationCenter] addObserverForName:NSWorkspaceDidWakeNotification
                                         object:nil
                                          queue:[NSOperationQueue mainQueue]
                                     usingBlock:^(NSNotification *note) {
        Q_UNUSED(note);
        Konsole::DaemonClient::instance()->reconnect();
    }];
}

#ifdef HAVE_SPARKLE
namespace {

struct RunningSessionSummary {
    QString sessionId;
    QString title;
    QString foregroundProcess;
};

bool invokeStringFunction(QObject *object, const char *method, QString *result)
{
    QVariant value;
    if (!QMetaObject::invokeMethod(object, method, Q_RETURN_ARG(QVariant, value)))
        return false;
    if (result)
        *result = value.toString();
    return true;
}

QString sessionDisplayTitle(QObject *terminalObject)
{
    const QString customTitle = terminalObject->property("customTitle").toString().trimmed();
    if (!customTitle.isEmpty())
        return customTitle;

    const QString title = terminalObject->property("title").toString().trimmed();
    if (!title.isEmpty())
        return title;

    const QString currentDir = terminalObject->property("currentDir").toString().trimmed();
    if (!currentDir.isEmpty())
        return currentDir;

    return QStringLiteral("CRT Plus");
}

QString sessionForegroundProcess(QObject *terminalObject)
{
    const QString label = terminalObject->property("foregroundProcessLabel").toString().trimmed();
    if (!label.isEmpty())
        return label;

    const QString name = terminalObject->property("foregroundProcessName").toString().trimmed();
    if (!name.isEmpty())
        return name;

    return QStringLiteral("shell");
}

QList<RunningSessionSummary> collectRunningSessions(QObject *rootObject)
{
    QList<RunningSessionSummary> sessions;
    if (rootObject == nullptr)
        return sessions;

    QSet<QString> seenSessionIds;
    const QList<QObject *> objects = rootObject->findChildren<QObject *>();
    for (QObject *object : objects) {
        if (!object->property("customTitle").isValid())
            continue;

        QString sessionId;
        if (!invokeStringFunction(object, "getDaemonSessionId", &sessionId))
            continue;
        sessionId = sessionId.trimmed();
        if (sessionId.isEmpty() || seenSessionIds.contains(sessionId))
            continue;

        seenSessionIds.insert(sessionId);
        sessions.append({
            sessionId,
            sessionDisplayTitle(object),
            sessionForegroundProcess(object),
        });
    }

    return sessions;
}

NSString *sessionRestartAlertText(QObject *rootObject, NSInteger *countOut)
{
    const QList<RunningSessionSummary> sessions = collectRunningSessions(rootObject);
    if (countOut)
        *countOut = sessions.size();

    QStringList lines;
    for (const RunningSessionSummary &session : sessions) {
        lines << QStringLiteral("• %1 (%2)")
                     .arg(session.title, session.foregroundProcess);
    }

    QString message = QStringLiteral(
        "CRT Plus will save session state before installing this update, and you can restore it when the app relaunches. "
        "If you postpone it, it is installed when you quit CRT Plus.\n\n"
        "Running sessions (%1):").arg(sessions.size());
    if (!lines.isEmpty())
        message += QStringLiteral("\n") + lines.join(QLatin1Char('\n'));

    return message.toNSString();
}

void markQuittingForSparkleInstall(QObject *rootObject)
{
    if (rootObject == nullptr)
        return;
    if (rootObject->property("_isQuitting").toBool())
        return;

    QMetaObject::invokeMethod(rootObject, "markQuitting", Qt::DirectConnection);
}

BOOL flagValueIsTrue(id value)
{
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value boolValue];
    }
    if ([value isKindOfClass:[NSString class]]) {
        NSString *trimmed = [[(NSString *)value stringByTrimmingCharactersInSet:
                              [NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
        return [trimmed isEqualToString:@"true"] ||
               [trimmed isEqualToString:@"yes"] ||
               [trimmed isEqualToString:@"1"];
    }
    if ([value isKindOfClass:[NSArray class]]) {
        for (id entry in (NSArray *)value) {
            if (flagValueIsTrue(entry))
                return YES;
        }
    }
    if ([value isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dict = (NSDictionary *)value;
        for (NSString *contentKey in @[@"_text", @"text", @"value", @"contents"]) {
            id nested = dict[contentKey];
            if (nested != nil && flagValueIsTrue(nested))
                return YES;
        }
    }
    return NO;
}

id findRequiresSessionRestartValue(id node)
{
    if ([node isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dict = (NSDictionary *)node;
        for (id key in dict) {
            if ([key isKindOfClass:[NSString class]]) {
                NSString *stringKey = (NSString *)key;
                if ([stringKey isEqualToString:@"crt:requiresSessionRestart"] ||
                        [stringKey isEqualToString:@"requiresSessionRestart"]) {
                    return dict[key];
                }
            }
        }
        for (id value in dict.allValues) {
            id nested = findRequiresSessionRestartValue(value);
            if (nested != nil)
                return nested;
        }
    } else if ([node isKindOfClass:[NSArray class]]) {
        for (id entry in (NSArray *)node) {
            id nested = findRequiresSessionRestartValue(entry);
            if (nested != nil)
                return nested;
        }
    }
    return nil;
}

BOOL appcastItemRequiresSessionRestart(SUAppcastItem *item)
{
    id rawValue = findRequiresSessionRestartValue(item.propertiesDictionary);
    return rawValue != nil && flagValueIsTrue(rawValue);
}

} // namespace

@interface CRTPlusSparkleDelegate : NSObject <SPUUpdaterDelegate>
@property (assign) QObject *rootObject;
@property (strong) NSMutableDictionary<NSString *, NSNumber *> *requiresRestartByVersion;
@property (strong) SUAppcastItem *foundItem;
@property (assign) BOOL restartAccepted;
@end

@implementation CRTPlusSparkleDelegate

- (instancetype)init
{
    self = [super init];
    if (self != nil) {
        _requiresRestartByVersion = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (NSString *)cacheKeyForItem:(SUAppcastItem *)item
{
    if (item.versionString != nil && item.versionString.length > 0)
        return item.versionString;
    if (item.displayVersionString != nil && item.displayVersionString.length > 0)
        return item.displayVersionString;
    return @"";
}

- (BOOL)requiresSessionRestartForItem:(SUAppcastItem *)item
{
    NSString *cacheKey = [self cacheKeyForItem:item];
    NSNumber *cached = self.requiresRestartByVersion[cacheKey];
    if (cached != nil)
        return cached.boolValue;

    BOOL requiresRestart = appcastItemRequiresSessionRestart(item);
    self.requiresRestartByVersion[cacheKey] = @(requiresRestart);
    return requiresRestart;
}

/// Asks whether the sessions may be restarted now, and keeps a yes: Sparkle can
/// come by both questions below with one update.
- (BOOL)mayRestartSessions
{
    if (self.restartAccepted)
        return YES;

    __block NSModalResponse response = NSAlertFirstButtonReturn;
    dispatch_block_t showAlert = ^{
        NSInteger sessionCount = 0;
        NSString *details = sessionRestartAlertText(self.rootObject, &sessionCount);
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = [NSString stringWithFormat:
            @"This update will restart crt-sessiond and affect %ld running session%@.",
            (long)sessionCount, sessionCount == 1 ? @"" : @"s"];
        alert.informativeText = details;
        alert.alertStyle = NSAlertStyleInformational;
        [alert addButtonWithTitle:@"Postpone"];
        [alert addButtonWithTitle:@"Save & Install"];
        response = [alert runModal];
    };

    if ([NSThread isMainThread]) {
        showAlert();
    } else {
        dispatch_sync(dispatch_get_main_queue(), showAlert);
    }

    self.restartAccepted = response == NSAlertSecondButtonReturn;
    return self.restartAccepted;
}

// The build in use, as ?build= on each request for the appcast: its User-Agent
// names only the version, which several builds may share.
- (NSArray<NSDictionary<NSString *, NSString *> *> *)feedParametersForUpdater:(SPUUpdater *)updater
                                                         sendingSystemProfile:(BOOL)sendingProfile
{
    Q_UNUSED(updater);
    Q_UNUSED(sendingProfile);

    NSString *build = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"];
    if (build.length == 0)
        return @[];
    return @[@{ @"key": @"build", @"value": build, @"displayKey": @"Build", @"displayValue": build }];
}

- (void)updater:(SPUUpdater *)updater didFinishLoadingAppcast:(SUAppcast *)appcast
{
    Q_UNUSED(updater);

    [self.requiresRestartByVersion removeAllObjects];
    for (SUAppcastItem *item in appcast.items) {
        NSString *cacheKey = [self cacheKeyForItem:item];
        self.requiresRestartByVersion[cacheKey] = @(appcastItemRequiresSessionRestart(item));
    }
}

- (void)updater:(SPUUpdater *)updater didFindValidUpdate:(SUAppcastItem *)item
{
    Q_UNUSED(updater);

    self.foundItem = item;
    self.restartAccepted = NO;
}

// Asked as an update is about to install and relaunch the app. NO ends this
// round of updating, its window closed, and keeps what was downloaded: it is
// installed as the app quits, or from Check for Updates before that. (With
// shouldPostponeRelaunchForUpdate the "Ready to Install" window would stay, its
// button dead.)
- (BOOL)updaterShouldRelaunchApplication:(SPUUpdater *)updater
{
    Q_UNUSED(updater);

    return self.foundItem == nil || ![self requiresSessionRestartForItem:self.foundItem] || [self mayRestartSessions];
}

// An update downloaded on its own. NO leaves it for when the app quits.
- (BOOL)updater:(SPUUpdater *)updater willInstallUpdateOnQuit:(SUAppcastItem *)item immediateInstallationBlock:(void (^)(void))immediateInstallHandler
{
    Q_UNUSED(updater);

    if (![self requiresSessionRestartForItem:item] || ![self mayRestartSessions])
        return NO;

    immediateInstallHandler();
    return YES;
}

- (void)updater:(SPUUpdater *)updater willInstallUpdate:(SUAppcastItem *)item
{
    Q_UNUSED(updater);
    Q_UNUSED(item);

    // Sparkle's install/relaunch path does not reliably flow through Qt's
    // QEvent::Quit, so persist session state here before handing control to
    // the installer or relaunch helper.
    //
    // What IS guaranteed on return: markQuittingForSparkleInstall() invokes
    // QML markQuitting() with Qt::DirectConnection, which runs synchronously
    // on this (main) thread. markQuitting() chains:
    //   1. saveSessionState()         → QtQuick.LocalStorage SQLite
    //                                   transaction committed (synchronous),
    //                                   followed by _saveAllScrollback()
    //                                   which writes each .enc via QFile
    //                                   close + rename (synchronous, atomic
    //                                   at the filesystem-metadata level).
    //   2. appSettings.storeSettings()       → SQLite transaction committed.
    //   3. appSettings.storeCustomProfiles() → SQLite transaction committed.
    // None of these involve crt-sessiond — there is no MSG_SAVE_STATE that
    // could leave data buffered in the daemon socket — so by the time this
    // method returns, all writes have been issued to the kernel and all
    // renames have completed. Sparkle's subsequent installer launch cannot
    // race against an in-flight write from our process.
    //
    // What is NOT guaranteed: we do not call fsync() / QSaveFile::commit()
    // on the .enc files, and SQLite's default journal_mode (WAL) with
    // synchronous=NORMAL flushes to the OS but does not force a disk barrier.
    // A power loss in the small window between return-to-kernel and
    // physical-platter-commit can still lose the most recent writes. That is
    // the same durability envelope as the rest of the app's persistence, and
    // acceptable here — the Sparkle relaunch itself is not a crash event.
    markQuittingForSparkleInstall(self.rootObject);
}

@end

void initSparkle() {
    if (s_sparkleController != nil)
        return;
    s_sparkleDelegate = [[CRTPlusSparkleDelegate alloc] init];
    s_sparkleController = [[SPUStandardUpdaterController alloc]
        initWithStartingUpdater:NO updaterDelegate:s_sparkleDelegate userDriverDelegate:nil];
}

void setSparkleRootObject(QObject *rootObject) {
    CRTPlusSparkleDelegate *delegate = (CRTPlusSparkleDelegate *)s_sparkleDelegate;
    delegate.rootObject = rootObject;
}

void sparkleStartUpdater() {
    if (!s_sparkleController) return;
    NSError *error = nil;
    if (![s_sparkleController.updater startUpdater:&error]) {
        NSLog(@"Sparkle startUpdater failed: %@", error);
    }
}

void sparkleCheckForUpdates() {
    if (!s_sparkleController) return;
    [s_sparkleController checkForUpdates:nil];
}

void insertCheckForUpdatesMenuItem() {
    if (!s_sparkleController) return;
    NSMenu *appMenu = [[NSApp mainMenu] itemAtIndex:0].submenu;
    NSInteger aboutIndex = -1;
    for (NSInteger i = 0; i < appMenu.numberOfItems; i++) {
        // NOTE: This string match assumes English locale.
        if ([[appMenu itemAtIndex:i].title containsString:@"About"]) {
            aboutIndex = i;
            break;
        }
    }
    NSInteger insertIndex = (aboutIndex >= 0) ? aboutIndex + 1 : 1;
    [appMenu insertItem:[NSMenuItem separatorItem] atIndex:insertIndex];
    NSMenuItem *item = [[NSMenuItem alloc]
        initWithTitle:@"Check for Updates…"
        action:@selector(checkForUpdates:)
        keyEquivalent:@""];
    item.target = s_sparkleController;
    [appMenu insertItem:item atIndex:insertIndex + 1];
}
#endif
