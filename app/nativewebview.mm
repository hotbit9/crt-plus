// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

// Manual reference counting, as the rest of CRT Plus's .mm files.
//
// Every entry point that sends Objective-C messages drains its own autorelease
// pool. QML creates and destroys these items outside the event loop too: while
// main() loads the windows of a restored session, before app.exec(), and while
// the engine is torn down after it. Qt only provides a pool around event
// processing, and without one the web view's autoreleased references were
// never released, so it was never deallocated.

#include "nativewebview.h"
#include "file_save.h"
#include "local_protocol.h"
#include "optiongrip.h"

#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMimeDatabase>
#include <QPainter>
#include <QPainterPath>
#include <QRegularExpression>
#include <QSet>
#include <QJSEngine>
#include <QPointer>
#include <QQuickWindow>
#include <QSGOpacityNode>
#include <QSGSimpleTextureNode>
#include <QSGTexture>
#include <QTimer>
#include <QUuid>

#include <atomic>
#include <cerrno>
#include <cmath>
#include <cstring>
#include <fcntl.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <sys/stat.h>
#include <unistd.h>

#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>

// Console entries kept until consoleMessages() collects them. Bounded, so a
// page that logs in a loop while nobody reads cannot grow without limit.
static const int MaxConsoleEntries = 1000;
static const int MaxConsoleTextLength = 10000;
// A failed request's address, and its error text, are cut to this, and its
// method and type to the last.
static const int MaxNetworkUrlLength = 2048;
static const int MaxNetworkErrorLength = 500;
static const int MaxNetworkFieldLength = 32;

// runAction. READ's text, or HTML, when max_chars is not given, and the most
// it may ask for: a page's text runs to a few hundred thousand characters at
// most, and the whole answer must fit BROWSER_MAX_RESULT.
static const int DefaultReadChars = 20000;
static const int MaxReadChars = 1000000;
// BROWSER_CONSOLE's messages, newest kept, are cut to this much JSON so that
// a page that logged a thousand long lines still fits one answer.
static const int MaxConsoleAnswerBytes = 1024 * 1024;
// How often WAIT looks again, and NAVIGATE checks a load that sends no event.
static const int ActionPollMs = 100;
// WAIT's load: the page must have been idle this long, so that a load a click
// has just asked for, which WebKit starts a moment later, is waited for too.
static const int LoadSettleMs = 300;
// SAVE's file is written in pieces of this size, looking between them whether
// it is still wanted.
static const qsizetype SaveChunkBytes = 1024 * 1024;
// Room for the caller's own JSON encoding, which may differ from Qt's in how
// it writes numbers, when checking an answer against BROWSER_MAX_RESULT.
static const int ResultSizeMargin = 64 * 1024;
// SCROLL's by, either way: more than any page needs in one go, while a typo's
// thousands of screens is refused rather than taken as "to the end".
static const int MaxScrollScreens = 100;
// SELECT's index: past any list a page has, as crtplus's browser_select takes it.
static const double MaxSelectIndex = 999999999;
// SCREENSHOT of the whole page or of an element: a larger picture is scaled
// down to fit, so that a long page's bitmap also stays within a few hundred MB.
static const int MaxScreenshotSide = int(BROWSER_SCREENSHOT_MAX_SIDE);
// VIEWPORT waits at most this long for the page to show its new size.
static const int ViewportSettleMs = 1000;
// A JavaScript dialog's message, which a page may make any length: as much as
// an AI tool is given, as much as an error quotes, and as much as the sheet
// shows.
static const int MaxDialogTextForAi = 10000;
static const int MaxDialogTextInError = 1000;
static const int MaxDialogTextShown = 1000;
// As much of an address as an action's result quotes: a data: one holds all of
// its file.
static const int MaxAddressInResult = 200;
// A file chooser or another app the page asks for this soon after an AI tool's
// action that ran its code ended is taken as that action's doing, unless the
// person clicked or typed in the page since: a page may act on a click for
// about this long (WebKit's transient activation).
static const int AiGestureMs = 5000;
// The question whether a page may open another app takes no Open this soon
// after it shows: a page can have it come up between the two clicks of a
// double-click.
static const int AppQuestionHoldMs = 500;
// fillPasswords waits this long at most, looking this often, for the page's
// field to be the text input AppKit's AutoFill fills: WebKit makes it so a
// moment after the field takes the focus (58 ms, measured).
static const int FillWaitMs = 2000;
static const int FillPollMs = 20;
// The frames of a page that say they show a login field are kept up to this
// many, as a page can have any number say so, and looked at again at most once
// in this long (checkLoginFrames).
static const int MaxLoginFrames = 16;
static const int LoginCheckMs = 100;
// A page away from its window's view (a background tab), or in a minimized
// window, this long is given up (NativeWebView::discardPage): long enough
// that going back and forth between a few tabs never reloads one, short
// enough that a pane left in a background tab frees its WebContent process
// within a working session.
static const int DiscardAfterMs = 10 * 60 * 1000;
// WebKit may suspend a page out of view once it has had it so this many
// seconds (limitHiddenPages), unless it is held.
static const int SuspendAfterSeconds = 2;
// How busy a page out of view is, is asked this often. One that uses BusyCpu
// of a core or more, BusyChecks times in a row, is limited: twice what the
// busiest of ten ordinary pages used (measured: news, maps, a dashboard, video;
// 5% at most in any 10 seconds, 2% on average), a third of what a game does.
static const int BusyCheckMs = 10 * 1000;
static const int BusyChecks = 2;
static const double BusyCpu = 0.10;
// A limited page is woken this often, and WebKit takes 3 to 4 seconds to
// suspend it again, whatever the app does (measured). No longer than the 20
// seconds that a server which asks the page itself whether it is there, as
// Socket.IO's, gives it to answer: each 44 seconds, they hung up (measured).
static const int LimitedCycleMs = 20 * 1000;
// One that used less of a core than this many seconds in such a cycle is no
// longer busy (measured: 0.03 at most for a page with two WebSockets and an
// event stream, 0.5 at least for a game).
static const double LightCycleSeconds = 0.15;
// One an AI tool used runs on as if in sight, and is not limited, this long
// after (setInUse), so that what the action set off, as a request and what its
// answer shows, is done by the next.
static const int FreeAfterActionMs = 30 * 1000;
// Nor is one that sends or fetches something, as far as WebKit tells: a
// download is an answer of this many bytes or more; what a page posts as text
// shorter than SmallPostBytes is none, as one that asks for news.
static const qint64 DownloadBytes = 1000 * 1000;
static const qint64 SmallPostBytes = 64 * 1024;
// Counted this long at most: WebKit does not tell of one cut short, as by a
// new page (measured).
static const int TransferMaxMs = 2 * 60 * 1000;
// A page given up shows again once its new load ends, or once this has
// passed, its picture standing in until then.
static const int RestoreCoverMs = 3000;

// The script message handler ConsoleScript posts to; the script names it too.
static NSString *const ConsoleHandlerName = @"crtConsole";
static void *const KVOContext = (void *)&KVOContext;

// The scheme of the app's own pages, the bookmarks manager and the help, which
// CRTAppScheme serves.
static NSString *const AppScheme = @"crtplus";
// The bookmarks manager (NativeWebView::bookmarksPageUrl): the address its
// page is served at, and the script world its script (:/bookmarks-page.js)
// runs in, the one world that has the handler the script posts its requests
// to; the script names the world's handler too.
static NSString *const BookmarksAddress = @"crtplus://bookmarks/";
static NSString *const BookmarksHost = @"bookmarks";
static NSString *const BookmarksWorldName = @"CRTPlusBookmarks";
static NSString *const BookmarksHandlerName = @"crtBookmarks";
// The manager's page runs no script of its own and loads nothing, and no
// page may show it in a frame. Its page says so too, but for the frames.
static NSString *const BookmarksPagePolicy =
    @"default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'";
// The help: the address its page is served at (utils.js helpUrl names it too),
// which the #fragment of a section or topic may follow. Its script is the
// page's own, as a web page's is, and reaches nothing of the app. The page
// loads nothing: its pictures and font are in it.
static NSString *const HelpAddress = @"crtplus://help/";
static NSString *const HelpPagePolicy =
    @"default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data:; font-src data:; "
    @"base-uri 'none'; form-action 'none'";
// The longest string a request of the manager's script may hold, and the
// largest place among a folder's children it may name.
static const int MaxBookmarksText = 4096;
static const double MaxBookmarksIndex = 1000000;
// The farthest, in CSS pixels along each axis, the manager may ask to move
// the pointer by (NativeWebView::movePointerBy).
static const double MaxPointerShift = 4000;

// The block list, shared by every page. Compiled once, on first use; WebKit
// calls back on the main thread.
enum class BlockListState { NotStarted, Compiling, Ready, Failed };
static BlockListState s_blockListState = BlockListState::NotStarted;
static WKContentRuleList *s_blockList = nil;   // retained, for the app's life
// The items alive now, told when the list is ready (or failed).
static QSet<NativeWebView *> s_liveViews;

// Private pages (BrowserData::privateBrowsing): whether the next page made is
// one, and the data store they share, kept in memory alone, retained while
// one is alive.
static bool s_privateBrowsing = false;
static WKWebsiteDataStore *s_privateStore = nil;
static int s_privateViews = 0;

// WebKit's content blocker rules for the hosts in :/browser-blocklist.txt:
// a load from one of them, or a subdomain, made by another site's page.
static QByteArray blockListRules()
{
    QFile f(QStringLiteral(":/browser-blocklist.txt"));
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return QByteArray();
    QJsonArray rules;
    const QStringList lines = QString::fromUtf8(f.readAll()).split(QLatin1Char('\n'));
    for (QString host : lines) {
        host = host.trimmed().toLower();
        if (host.isEmpty() || host.startsWith(QLatin1Char('#')))
            continue;
        // Letters, digits, dots and hyphens only: the dot is the one of them
        // a pattern reads as more than itself. (WebKit's patterns are a
        // subset of regular expressions; QRegularExpression::escape would
        // also escape the hyphen.)
        static const QRegularExpression hostChars(QStringLiteral("^[a-z0-9.-]+$"));
        if (!hostChars.match(host).hasMatch()) {
            qWarning("NativeWebView: block list: not a host name: %s", qPrintable(host));
            continue;
        }
        const QString pattern = QStringLiteral("^[^:]+://+([^:/]+\\.)?")
                              + QString(host).replace(QLatin1Char('.'), QStringLiteral("\\."))
                              + QStringLiteral("[:/]");
        rules.append(QJsonObject{
            {QStringLiteral("trigger"), QJsonObject{
                {QStringLiteral("url-filter"), pattern},
                {QStringLiteral("load-type"), QJsonArray{QStringLiteral("third-party")}}}},
            {QStringLiteral("action"), QJsonObject{{QStringLiteral("type"), QStringLiteral("block")}}}});
    }
    return QJsonDocument(rules).toJson(QJsonDocument::Compact);
}

static NSArray *observedKeys()
{
    return @[@"title", @"URL", @"loading", @"canGoBack", @"canGoForward"];
}

// What WebKit adds to the end of its user agent: Safari's own "Version/x
// Safari/605.1.15". Without it the user agent ends at "(KHTML, like Gecko)",
// and sites that check the Safari version in it take the page for an old or
// unknown browser and warn that they will soon stop supporting it. The version
// is the installed Safari's, else the system's major version, which from
// macOS 26 on is the Safari version the system came with. 605.1.15 is the
// WebKit version Safari has sent since Apple froze it. Read once; kept for
// the app's life.
static NSString *userAgentApplicationName()
{
    static NSString *const name = [] {
        @autoreleasepool {
            NSString *version = nil;
            NSURL *safari = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:@"com.apple.Safari"];
            id shortVersion = safari ? [[NSBundle bundleWithURL:safari]
                                           objectForInfoDictionaryKey:@"CFBundleShortVersionString"] : nil;
            // Digits and dots only, as it goes into every request's headers.
            NSCharacterSet *notVersion =
                [[NSCharacterSet characterSetWithCharactersInString:@"0123456789."] invertedSet];
            if ([shortVersion isKindOfClass:[NSString class]] && [shortVersion length] > 0
                && [shortVersion rangeOfCharacterFromSet:notVersion].location == NSNotFound)
                version = shortVersion;
            else
                version = [NSString stringWithFormat:@"%ld.0",
                           long(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion)];
            return [[NSString alloc] initWithFormat:@"Version/%@ Safari/605.1.15", version];   // never released
        }
    }();
    return name;
}

// The page's view. A click in the page is handled by AppKit and never reaches
// Qt, so the view says itself when it takes the keyboard. Option-dragging the
// pane's edge from over the page is its CRTOptionGrip's (optiongrip.h).
@interface CRTWebView : WKWebView <CRTOptionGripView>
{
@public
    NativeWebView *owner;   // assign; cleared before the item releases the view
    // Not hidden, only out of the window (NativeWebView::syncNativeFrame).
    BOOL offWindow;
    CRTOptionGrip *grip;    // retained
}
- (void)gripCursorSoon;
@end

@implementation CRTWebView
- (instancetype)initWithFrame:(NSRect)frame configuration:(WKWebViewConfiguration *)configuration
{
    self = [super initWithFrame:frame configuration:configuration];
    if (self)
        grip = [[CRTOptionGrip alloc] initWithView:self];
    return self;
}

- (void)dealloc
{
    [grip detach];
    [grip release];
    [super dealloc];
}

- (QQuickItem *)gripItem
{
    return owner;
}

- (QVariantList)gripAreas
{
    return owner ? owner->optionGripAreas() : QVariantList();
}

- (BOOL)gripOffWindow
{
    return offWindow;
}

// The page's cursor again: the page is told where the pointer is, as AppKit
// tells it of a move, and WebKit answers with the page's cursor there.
- (void)gripCursorBack:(NSPoint)point
{
    Q_UNUSED(point);
    tellTrackingAreasOfPointer(self);
}

- (void)gripCursorSoon
{
    [grip cursorSoon];
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    [grip viewMovedToWindow];
}

// Not while it is out of the window: AppKit gives the keyboard of a view being
// hidden to the next one that accepts it. Nor as a press the scene takes goes
// to it: the window gives the keyboard to the view pressed before it hands the
// press on, and the scene's press moves no keyboard.
- (BOOL)acceptsFirstResponder
{
    return !offWindow && ![grip isScenePress:NSApp.currentEvent] && [super acceptsFirstResponder];
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    return (owner && owner->takesFirstClick()) || [super acceptsFirstMouse:event];
}

// A press the scene takes comes here (mouseDown:), and not to a view of
// WebKit's inside, to be handed on; where Option alone is the scene's, none
// of the page's, so that a WebKit that checks the view under the pointer
// before showing the page's cursor (its source today; not the one on macOS
// 26, measured: CRTOptionGrip's keepsMove:) leaves the grip's. The events the
// page has whatever is held stay its own: other presses, scrolls, gestures.
- (NSView *)hitTest:(NSPoint)point
{
    return [grip hitTest:[super hitTest:point] at:point];
}

- (BOOL)becomeFirstResponder
{
    const BOOL became = [super becomeFirstResponder];
    if (became && owner)
        owner->nativeFirstResponder(true);
    return became;
}

- (BOOL)resignFirstResponder
{
    const BOOL resigned = [super resignFirstResponder];
    if (resigned && owner)
        owner->nativeFirstResponder(false);
    return resigned;
}

// The person's own clicks and keys, which an AI tool's actions never are. A
// click's end too: the page acts on it then, and an action may have begun since
// the button went down. A press the scene takes (CRTOptionGrip's
// isScenePress:) is handed on to Qt's view, the page's superview, as AppKit
// would have given it to that view, and is not the page's.
- (void)mouseDown:(NSEvent *)event
{
    if ([grip handOnDown:event])
        return;
    if (owner)
        owner->nativePersonInput();
    [super mouseDown:event];
}

- (void)mouseDragged:(NSEvent *)event
{
    if ([grip handOnDragged:event])
        return;
    [super mouseDragged:event];
}

- (void)mouseUp:(NSEvent *)event
{
    if ([grip handOnUp:event])
        return;
    if (owner)
        owner->nativePersonInput();
    [super mouseUp:event];
}

- (void)keyDown:(NSEvent *)event
{
    if (owner && owner->takesKey(event))
        return;
    if (owner)
        owner->nativePersonInput();
    [super keyDown:event];
}
@end

// Whether `url` is the bookmarks manager's: its address exactly, nothing
// added (no query, fragment, port or user).
static bool isBookmarksUrl(NSURL *url)
{
    return [url.absoluteString isEqualToString:BookmarksAddress];
}

// The address of `url` without its #fragment, a place within the page.
static NSString *withoutFragment(NSURL *url)
{
    NSString *address = url.absoluteString;
    const NSRange mark = [address rangeOfString:@"#"];
    return mark.length ? [address substringToIndex:mark.location] : address;
}

// Whether `url` is the help's: its address, at any #fragment, nothing else
// added.
static bool isHelpUrl(NSURL *url)
{
    return url && [withoutFragment(url) isEqualToString:HelpAddress];
}

// Whether `url` is of the scheme of the app's own pages, at whatever address.
static bool isAppScheme(NSURL *url)
{
    return [url.scheme.lowercaseString isEqualToString:AppScheme];
}

QByteArray resourceBytes(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray();
}

// The bookmarks manager's page and script, read once and kept for the app's
// life; nil when they are not there.
static NSData *bookmarksPage()
{
    static NSData *const page = []() -> NSData * {
        const QByteArray bytes = resourceBytes(QStringLiteral(":/bookmarks-page.html"));
        return bytes.isEmpty() ? nil : [[NSData alloc] initWithBytes:bytes.constData()
                                                              length:NSUInteger(bytes.size())];   // never released
    }();
    return page;
}

static NSString *bookmarksScript()
{
    static NSString *const script = []() -> NSString * {
        const QString text = QString::fromUtf8(resourceBytes(QStringLiteral(":/bookmarks-page.js")));
        return text.isEmpty() ? nil : [text.toNSString() retain];   // never released
    }();
    return script;
}

// The help's page, read once and kept for the app's life; nil when it is not
// there.
static NSData *helpPage()
{
    static NSData *const page = []() -> NSData * {
        const QByteArray bytes = resourceBytes(QStringLiteral(":/help.html"));
        return bytes.isEmpty() ? nil : [[NSData alloc] initWithBytes:bytes.constData()
                                                              length:NSUInteger(bytes.size())];   // never released
    }();
    return page;
}

// Serves the bookmarks manager's page and the help's, each at its own address
// alone, and only as the page itself, the main document's address its own
// too: a frame of one, or anything else of the scheme a page asks for, fails
// as an address that is not supported. Every task is answered as it starts.
// One for every view, kept for the app's life (appScheme). Which navigations
// to the scheme get this far is the bridge's decidePolicyForNavigationAction.
@interface CRTAppScheme : NSObject <WKURLSchemeHandler>
@end

@implementation CRTAppScheme
- (void)webView:(WKWebView *)view startURLSchemeTask:(id<WKURLSchemeTask>)task
{
    NSURLRequest *request = task.request;
    NSData *page = nil;
    NSString *policy = nil;
    if (isBookmarksUrl(request.URL) && isBookmarksUrl(request.mainDocumentURL)) {
        page = bookmarksPage();
        policy = BookmarksPagePolicy;
    } else if (isHelpUrl(request.URL) && isHelpUrl(request.mainDocumentURL)) {
        page = helpPage();
        policy = HelpPagePolicy;
    }
    if (!page) {
        NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject:@"unsupported URL"
                                                                       forKey:NSLocalizedDescriptionKey];
        if (request.URL)
            info[NSURLErrorFailingURLErrorKey] = request.URL;
        [task didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorUnsupportedURL userInfo:info]];
        return;
    }
    NSDictionary *headers = @{@"Content-Type": @"text/html; charset=utf-8",
                              @"Content-Security-Policy": policy,
                              @"X-Frame-Options": @"DENY"};
    [task didReceiveResponse:[[[NSHTTPURLResponse alloc] initWithURL:request.URL statusCode:200
                                                         HTTPVersion:@"HTTP/1.1" headerFields:headers] autorelease]];
    [task didReceiveData:page];
    [task didFinish];
}

- (void)webView:(WKWebView *)view stopURLSchemeTask:(id<WKURLSchemeTask>)task
{
}
@end

static CRTAppScheme *appScheme()
{
    static CRTAppScheme *const scheme = [[CRTAppScheme alloc] init];   // never released
    return scheme;
}

// WebKit's "frame load interrupted by policy change". Its named constants
// belong to the old WebView API, which is deprecated.
static NSString *const WebKitLegacyErrorDomain = @"WebKitErrorDomain";
static const NSInteger FrameLoadInterruptedByPolicyChange = 102;

// How a load that ended with `error` ended: stop() and a newer load replacing
// it cancel it, and a response WebKit declines to show interrupts it.
static NativeWebView::NavigationEnd navigationEnd(NSError *error)
{
    if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled)
        return NativeWebView::NavigationEnd::Cancelled;
    if ([error.domain isEqualToString:WebKitLegacyErrorDomain] && error.code == FrameLoadInterruptedByPolicyChange)
        return NativeWebView::NavigationEnd::NotShown;
    return NativeWebView::NavigationEnd::Failed;
}

// Loads that end without anything going wrong, so the pane must not show them
// as errors.
static bool endedOnPurpose(NSError *error)
{
    return navigationEnd(error) != NativeWebView::NavigationEnd::Failed;
}

// A JavaScript dialog the page waits on, with WebKit's completion handler for
// it, which must be called exactly once: WebKit throws if one is released
// uncalled. Called, as Cancel, on deletion at the latest.
struct NativeWebView::PageDialog
{
    enum Kind { Alert, Confirm, Prompt };

    ~PageDialog()
    {
        answer(false, QString());
        [alertHandler release];
        [confirmHandler release];
        [promptHandler release];
        [sheet release];
        [sheetParent release];
    }

    // OK (accept) or Cancel; `text` is a prompt's answer to OK.
    void answer(bool accept, const QString &text)
    {
        if (answered)
            return;
        answered = true;
        @autoreleasepool {
            if (alertHandler)
                alertHandler();
            else if (confirmHandler)
                confirmHandler(accept);
            else if (promptHandler)
                promptHandler(accept ? text.toNSString() : nil);
        }
    }

    QString kindName() const
    {
        return kind == Alert ? QStringLiteral("alert") : kind == Confirm ? QStringLiteral("confirm") : QStringLiteral("prompt");
    }

    Kind kind = Alert;
    QString message;
    QString defaultText;   // a prompt's
    QString host;          // of the frame that opened it
    // Copied; one of them, by kind.
    void (^alertHandler)(void) = nil;
    void (^confirmHandler)(BOOL) = nil;
    void (^promptHandler)(NSString *) = nil;
    bool answered = false;
    quint64 serial = 0;
    // The sheet that shows it, while one does, and its window, both retained,
    // and the number it was shown under (m_lastSheetSerial).
    NSAlert *sheet = nil;
    NSWindow *sheetParent = nil;
    quint64 sheetSerial = 0;
};

// The page's request for files, as when its file input is clicked, with
// WebKit's completion handler for it: called exactly once, with nothing
// chosen on deletion at the latest.
struct NativeWebView::FileChooser
{
    ~FileChooser()
    {
        answer(nil);
        [handler release];
        [panel release];
        [sheetParent release];
    }

    void answer(NSArray<NSURL *> *urls)
    {
        if (answered)
            return;
        answered = true;
        if (handler)
            handler(urls);
    }

    bool multiple = false;
    bool folders = false;
    void (^handler)(NSArray<NSURL *> *) = nil;   // copied
    bool answered = false;
    // The sheet that shows it and its window, retained, and the number it was
    // shown under (m_lastSheetSerial).
    NSOpenPanel *panel = nil;
    NSWindow *sheetParent = nil;
    quint64 sheetSerial = 0;
};

// The question whether the page may open an address in another app. The page
// does not wait for the answer: it was refused the address, and stays.
struct NativeWebView::AppQuestion
{
    ~AppQuestion()
    {
        [address release];
        [alert release];
        [sheetParent release];
    }

    // Retained, as is the window the alert is a sheet on, nil until it shows.
    NSURL *address = nil;
    NSAlert *alert = nil;
    NSWindow *sheetParent = nil;
};

// A dialog of `kind` with the page's `message`, named after the host of the
// frame that opened it. The caller sets its handler.
static NativeWebView::PageDialog *newPageDialog(NativeWebView::PageDialog::Kind kind, NSString *message,
                                                WKFrameInfo *frame)
{
    auto *dialog = new NativeWebView::PageDialog;
    dialog->kind = kind;
    dialog->message = QString::fromNSString(message ?: @"");
    dialog->host = QString::fromNSString(frame.securityOrigin.host ?: @"");
    return dialog;
}

// Defined with the item's helpers, below.
static QVariant toVariant(id obj);
static id fromVariant(const QVariant &value);

// What sends a navigation of the page on to its next address, kept on it: the
// address it last went to, whose server may redirect it, or NSNull while it is
// a load the item itself has just started (NativeWebView::load).
@interface WKNavigation (CRTSentFrom)
@property (nonatomic, retain) id crtSentFrom;
@end

@implementation WKNavigation (CRTSentFrom)
- (id)crtSentFrom
{
    return objc_getAssociatedObject(self, @selector(crtSentFrom));
}

- (void)setCrtSentFrom:(id)from
{
    objc_setAssociatedObject(self, @selector(crtSentFrom), from, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

// WebKit's own and private: the page's navigation an action is part of, the
// same from redirect to redirect, nil for a frame's or a new window's, and
// whether a redirect brought it. Asked for before use.
@interface WKNavigationAction (CRTRedirect)
- (WKNavigation *)_mainFrameNavigation;
- (BOOL)_isRedirect;
@end

static WKNavigation *pageNavigation(WKNavigationAction *action)
{
    return [action respondsToSelector:@selector(_mainFrameNavigation)] ? [action _mainFrameNavigation] : nil;
}

// The host of the site that asks for the action's address, as WebKit knows it,
// never as a page words it: of the server that redirected the page there, else
// of the frame that asks. Empty when it is not known: a redirect in a frame
// tells who was there before, and a data: page is of no site.
static QString askingHost(WKNavigationAction *action)
{
    id from = pageNavigation(action).crtSentFrom;
    if ([from isKindOfClass:[NSURL class]])
        return QString::fromNSString([(NSURL *)from host] ?: @"");
    if (![action respondsToSelector:@selector(_isRedirect)] || [action _isRedirect])
        return QString();
    return QString::fromNSString(action.sourceFrame.securityOrigin.host ?: @"");
}

// Whether WebKit loads the address itself, as http, https, file, data, about
// and blob.
static bool webKitLoads(NSURLRequest *request)
{
    NSURL *url = request.URL;
    return (url && [NSURLConnection canHandleRequest:request]) || [url.scheme isEqualToString:@"blob"];
}

// Goes ahead, in the pane. WebKit's own and private
// (_WKNavigationActionPolicyAllowWithoutTryingAppLink): with
// WKNavigationActionPolicyAllow it gives a web link that was clicked to an
// installed app that claims the site, as the App Store does apps.apple.com
// (measured), and nobody is asked.
static const WKNavigationActionPolicy AllowInPane = WKNavigationActionPolicy(WKNavigationActionPolicyAllow + 2);

// A navigation that is not to the scheme of the app's own pages, decided as
// WebKit decides it when no delegate takes it (see the bridge's
// decidePolicyForNavigationAction), but that a web link stays in the pane
// (AllowInPane); one WebKit does not load itself is refused, and is another
// app's to open if the person lets it (NativeWebView::nativeAppAsked).
static WKNavigationActionPolicy ordinaryNavigationPolicy(NativeWebView *owner, WKNavigationAction *action)
{
    if (!action.targetFrame)
        return AllowInPane;
    if (webKitLoads(action.request)) {
        pageNavigation(action).crtSentFrom = action.request.URL;
        return action.shouldPerformDownload ? WKNavigationActionPolicyDownload : AllowInPane;
    }
    if (owner)
        owner->nativeAppAsked(action);
    return WKNavigationActionPolicyCancel;
}

// Whether a frame shows what it was sent, as WebKit decides when no delegate
// takes it: when it can show the type, and a file only when it is one, not a
// folder.
static bool mayShowResponse(WKNavigationResponse *response)
{
    NSURL *url = response.response.URL;
    bool show = response.canShowMIMEType;
    if (show && url.isFileURL) {
        BOOL isFolder = NO;
        show = [[NSFileManager defaultManager] fileExistsAtPath:url.path isDirectory:&isFolder] && !isFolder;
    }
    return show;
}

// A new window a page asks for, as a link with target=_blank or window.open
// does: whether it loads in the page's own view instead of a window of its
// own, over the pane (CRTWebPopup). The person's click on a link aimed at a
// new window does, as before: a plain link needs no window that answers back.
// A window a script opens, or a form aims at, gets its own, as a sign-in or a
// payment with Google, Apple, Microsoft or PayPal opens one: the page that
// opened it stays, and hears from it (window.opener) before it closes itself.
static bool opensInPlace(WKNavigationAction *action, WKWindowFeatures *features)
{
    return action.navigationType == WKNavigationTypeLinkActivated && !features.width && !features.height;
}

// A link with target=_blank, or window.open, in `view`, the pane's page or a
// window it opened: loaded there, or in a window of its own over `owner`'s
// pane, which WebKit loads (opensInPlace). Never one of the app's own pages,
// which no page brings up (the bridge's decidePolicyForNavigationAction), nor an
// address for another app, which needs no window (nativeAppAsked). Nil,
// refused, makes the page's window.open answer null.
static WKWebView *newWindowView(NativeWebView *owner, WKWebView *view, WKWebViewConfiguration *configuration,
                                WKNavigationAction *action, WKWindowFeatures *features)
{
    if (action.targetFrame || isAppScheme(action.request.URL) || (owner && owner->nativeAppAsked(action)))
        return nil;
    if (opensInPlace(action, features)) {
        [view loadRequest:action.request];
        return nil;
    }
    return owner ? owner->nativeOpenPopup(configuration, features) : nil;
}

// The web view's delegate, and the receiver of the console script's messages
// and the bookmarks manager's requests. The user content controller retains
// it as a script message handler, so it must not retain the web view, or
// neither would ever be freed.
@interface CRTWebViewBridge : NSObject <WKNavigationDelegate, WKScriptMessageHandler, WKScriptMessageHandlerWithReply,
                                        WKUIDelegate>
{
@public
    NativeWebView *owner;   // assign; cleared by -detach
    WKWebView *webView;     // assign; cleared by -detach
}
- (instancetype)initWithOwner:(NativeWebView *)item webView:(WKWebView *)view;
- (void)moveToWebView:(WKWebView *)view;
- (void)detach;
@end

// A window the page, or a window it opened, opens: its page shown over the
// pane's, within the pane, the pane dimmed around it, with the page's address
// above it, which the person can read and copy but not change, and a button
// that closes it. Its views are the pane's page's siblings in the window's
// view, above it, and the item places, hides and shows them as it does its
// page's (NativeWebView::syncNativeFrame). Its web view is made from the
// configuration WebKit gives, a copy of the opener's that shares its content
// controller, data store, preferences and user agent (measured), so a private
// pane's stay private. Its owner keeps it (NativeWebView::nativeOpenPopup)
// until it closes: as the page calls window.close(), as the person closes it,
// or as the owner goes. Defined with the windows the page opens, below.
@interface CRTWebPopup : NSObject <WKNavigationDelegate, WKUIDelegate>
{
@public
    NativeWebView *owner;     // assign; cleared by the owner as it goes, and by -close
}
- (instancetype)initWithOwner:(NativeWebView *)item configuration:(WKWebViewConfiguration *)configuration
                     features:(WKWindowFeatures *)features inspectable:(BOOL)inspectable;
- (WKWebView *)webView;
// Whether its page, or its bar, has its window's keyboard.
- (BOOL)hasKeyboard;
// Into `host`, the window's view the pane's page is in, over all it shows;
// out of the view it is in, its sheet ended, answered as Cancel.
- (void)showIn:(NSView *)host;
- (void)leaveHost;
// Over `pane`, the item's rect in the host's coordinates as the scene's (from
// its top left), or, hidden, left of the window; an empty `pane` keeps the
// place it had, or, before it has one, gives it its own size. Hidden at
// once, where it is.
- (void)placeIn:(const QRectF &)pane hidden:(BOOL)hidden;
- (void)hide;
// The pane's nativeOpacity and cornerRadius, which its views follow.
- (void)matchOpacity:(CGFloat)opacity cornerRadius:(CGFloat)radius;
// Where it was last placed, in the scene's coordinates.
- (QRectF)placed;
// Its picture, for the pane's frozen one, `done` called exactly once: null
// when there is none, and `closed` set when it closed first.
- (void)pictureThen:(void (^)(QImage picture, BOOL closed))done;
// Closes it, once; tells its owner, if it still has one (nativePopupClosed).
- (void)close;
@end

// What a window does that shows its pages or not (NativeWebView::updateActivity).
static NSArray<NSNotificationName> *windowChanges()
{
    return @[NSWindowDidChangeOcclusionStateNotification, NSWindowDidMiniaturizeNotification,
             NSWindowDidDeminiaturizeNotification];
}

@implementation CRTWebViewBridge
- (instancetype)initWithOwner:(NativeWebView *)item webView:(WKWebView *)view
{
    if ((self = [super init])) {
        owner = item;
        webView = view;
        for (NSString *key in observedKeys())
            [webView addObserver:self forKeyPath:key options:0 context:KVOContext];
        // Every window's: the view's window can change, and need not exist yet.
        for (NSNotificationName name in windowChanges())
            [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(windowChanged:) name:name
                                                       object:nil];
    }
    return self;
}

// The view that replaced the one given up (NativeWebView::releasePage).
- (void)moveToWebView:(WKWebView *)view
{
    for (NSString *key in observedKeys()) {
        [webView removeObserver:self forKeyPath:key context:KVOContext];
        [view addObserver:self forKeyPath:key options:0 context:KVOContext];
    }
    webView = view;
}

- (void)detach
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if (webView) {
        for (NSString *key in observedKeys())
            [webView removeObserver:self forKeyPath:key context:KVOContext];
    }
    webView = nil;
    owner = nullptr;
}

// _WKResourceLoadDelegate, WebKit's own (setLoadDelegate): `load` has its
// resourceLoadID, originalHTTPMethod and resourceType.
- (void)webView:(WKWebView *)view resourceLoad:(NSObject *)load didSendRequest:(NSURLRequest *)request
{
    if (owner)
        owner->nativeLoadSent(load, request);
}

- (void)webView:(WKWebView *)view resourceLoad:(NSObject *)load didReceiveResponse:(NSURLResponse *)response
{
    if (owner)
        owner->nativeLoadAnswered(load, response);
}

- (void)webView:(WKWebView *)view resourceLoad:(NSObject *)load didCompleteWithError:(NSError *)error
       response:(NSURLResponse *)response
{
    if (owner)
        owner->nativeLoadEnded(load);
}

- (void)windowChanged:(NSNotification *)note
{
    if (owner && webView && note.object == webView.window)
        owner->nativeWindowChanged();
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                        change:(NSDictionary *)change context:(void *)context
{
    if (context != KVOContext) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    if (owner)
        owner->nativeStateChanged();
}

- (void)userContentController:(WKUserContentController *)controller
      didReceiveScriptMessage:(WKScriptMessage *)message
{
    // The page itself can post here too, so take nothing on trust: a member
    // that should be a string and is not reads as empty. Nothing from the
    // bookmarks manager's page: AI tools read the console. Nothing from the
    // help's either, which has no way to reach the app. Nothing from a
    // window the page opened, whose pages share this controller
    // (CRTWebPopup): its console and login fields are not the pane's.
    if (!owner || message.webView != webView || ![message.body isKindOfClass:[NSDictionary class]]
        || isAppScheme(message.frameInfo.request.URL))
        return;
    NSDictionary *body = (NSDictionary *)message.body;
    auto string = [body](NSString *key) {
        id v = body[key];
        return [v isKindOfClass:[NSString class]] ? QString::fromNSString(v) : QString();
    };
    const QString level = string(@"level");
    if (level == QLatin1String("login")) {
        id shown = body[@"shown"];
        owner->nativeLoginField(message.frameInfo, [shown isKindOfClass:[NSNumber class]] && [shown boolValue]);
        return;
    }
    if (level == QLatin1String("network")) {
        id status = body[@"status"];
        // A number in range, or none: the page can post anything.
        const double s = [status isKindOfClass:[NSNumber class]] ? [status doubleValue] : 0;
        owner->nativeNetworkFailure(string(@"method"), string(@"url"), s >= 100 && s < 1000 ? int(s) : 0,
                                    string(@"error"), string(@"type"));
        return;
    }
    owner->nativeConsoleMessage(level, string(@"text"));
}

// The bookmarks manager's requests. Its handler is in the manager's script
// world alone, which no page's script reaches; still, a request is refused
// unread unless it comes from that world, in this view's main frame, from
// the manager's page at its origin, while the view's address is the
// manager's. Each is answered once, as it comes.
- (void)userContentController:(WKUserContentController *)controller
      didReceiveScriptMessage:(WKScriptMessage *)message
                 replyHandler:(void (^)(id reply, NSString *errorMessage))replyHandler
{
    WKFrameInfo *frame = message.frameInfo;
    WKSecurityOrigin *origin = frame.securityOrigin;
    if (!owner || !webView || message.webView != webView || ![message.world.name isEqualToString:BookmarksWorldName]
        || !frame.isMainFrame || !isBookmarksUrl(frame.request.URL) || !isBookmarksUrl(webView.URL)
        || ![origin.protocol isEqualToString:AppScheme] || ![origin.host isEqualToString:BookmarksHost]
        || origin.port != 0) {
        replyHandler(nil, @"refused");
        return;
    }
    QString error;
    const QVariant answer = owner->nativeBookmarksRequest(toVariant(message.body), &error);
    if (error.isEmpty())
        replyHandler(fromVariant(answer), nil);
    else
        replyHandler(nil, error.toNSString());
}

- (void)webView:(WKWebView *)view didStartProvisionalNavigation:(WKNavigation *)navigation
{
    if (owner)
        owner->nativeNavigationStarted(navigation);
}

// A new page replaced the one shown, and with it the login fields (the new
// page's script tells its own) and the bookmarks manager, unless it is the
// manager again.
- (void)webView:(WKWebView *)view didCommitNavigation:(WKNavigation *)navigation
{
    if (owner) {
        owner->nativePageCommitted();   // emits nothing: the item is still there after it
        owner->nativeForgetLoginFields();
    }
}

// Every navigation, the page's own, its frames' and a new window's (which,
// let through, comes to createWebViewWithConfiguration). One to the scheme of
// the app's own pages, the bookmarks manager and the help, goes ahead only in
// the page itself, not a frame, and only as the navigation the item has just
// started there, to that page and of the same kind, or as the help's own from
// one place in it to another (NativeWebView::nativeMayShowAppPage). Every
// other is refused: a page's link, form, script or refresh to it, a redirect
// to it, a page's move in its history onto it, a frame of it, a new window on
// it. A navigation elsewhere is decided as WebKit decides it when no delegate
// takes it (its NavigationState.mm), but for opening other apps unasked: a new
// window's goes ahead; an address WebKit loads itself (http, https, file,
// data, about, blob) goes ahead, or is downloaded when the page asks for that,
// though an app claims its site; any other, as mailto:, is refused, and the
// person asked whether the app that opens it may, never a file's. WebKit lets
// a scheme with a handler go ahead too: the one here is the app's own, decided
// first.
- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler
{
    NSURL *url = action.request.URL;
    if (isAppScheme(url)) {
        const bool may = owner && view == webView && action.targetFrame.isMainFrame
                         && owner->nativeMayShowAppPage(url, action.navigationType);
        decisionHandler(may ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
        return;
    }
    decisionHandler(ordinaryNavigationPolicy(owner, action));
}

// Every response a frame is to show, the page's own and its frames': one with
// a status of 400 or more is noted for BROWSER_CONSOLE. The decision is
// WebKit's own when no delegate takes it: shown when it can show the type, and
// a file only when it is one, not a folder.
- (void)webView:(WKWebView *)view decidePolicyForNavigationResponse:(WKNavigationResponse *)response
    decisionHandler:(void (^)(WKNavigationResponsePolicy))decisionHandler
{
    if (owner && [response.response isKindOfClass:[NSHTTPURLResponse class]]) {
        const NSInteger status = ((NSHTTPURLResponse *)response.response).statusCode;
        if (status >= 400 && status < 1000)
            owner->nativeNetworkFailure(QString(), QString::fromNSString(response.response.URL.absoluteString), int(status),
                                        QString(), response.forMainFrame ? QStringLiteral("document") : QStringLiteral("iframe"));
    }
    decisionHandler(mayShowResponse(response) ? WKNavigationResponsePolicyAllow : WKNavigationResponsePolicyCancel);
}

- (void)webView:(WKWebView *)view didFinishNavigation:(WKNavigation *)navigation
{
    if (owner)
        owner->nativeNavigationEnded(navigation, NativeWebView::NavigationEnd::Finished, QString());
}

- (void)webView:(WKWebView *)view didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error
{
    if (!owner)
        return;
    if (!endedOnPurpose(error))
        owner->nativeLoadFailed(QUrl::fromNSURL(view.URL), QString::fromNSString(error.localizedDescription));
    // Checked again: a loadFailed handler that deleted the item has detached
    // this bridge.
    if (owner)
        owner->nativeNavigationEnded(navigation, navigationEnd(error), QString::fromNSString(error.localizedDescription));
}

- (void)webView:(WKWebView *)view didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error
{
    if (!owner)
        return;
    if (!endedOnPurpose(error)) {
        NSURL *failing = error.userInfo[NSURLErrorFailingURLErrorKey];
        owner->nativeLoadFailed(QUrl::fromNSURL([failing isKindOfClass:[NSURL class]] ? failing : view.URL),
                                QString::fromNSString(error.localizedDescription));
    }
    if (owner)
        owner->nativeNavigationEnded(navigation, navigationEnd(error), QString::fromNSString(error.localizedDescription));
}

// A link with target=_blank, or window.open: loaded here, or in a window of
// its own over the pane (newWindowView).
- (WKWebView *)webView:(WKWebView *)view createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
   forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features
{
    return newWindowView(owner, view, configuration, action, features);
}

// The page's alert, confirm and prompt, and its file chooser: the item takes
// each over, shows or holds it, and answers it once.
- (void)webView:(WKWebView *)view runJavaScriptAlertPanelWithMessage:(NSString *)message
    initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(void))completionHandler
{
    if (!owner) {
        completionHandler();
        return;
    }
    NativeWebView::PageDialog *dialog = newPageDialog(NativeWebView::PageDialog::Alert, message, frame);
    dialog->alertHandler = [completionHandler copy];
    owner->nativeDialogOpened(dialog);
}

- (void)webView:(WKWebView *)view runJavaScriptConfirmPanelWithMessage:(NSString *)message
    initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(BOOL))completionHandler
{
    if (!owner) {
        completionHandler(NO);
        return;
    }
    NativeWebView::PageDialog *dialog = newPageDialog(NativeWebView::PageDialog::Confirm, message, frame);
    dialog->confirmHandler = [completionHandler copy];
    owner->nativeDialogOpened(dialog);
}

- (void)webView:(WKWebView *)view runJavaScriptTextInputPanelWithPrompt:(NSString *)prompt
    defaultText:(NSString *)defaultText initiatedByFrame:(WKFrameInfo *)frame
    completionHandler:(void (^)(NSString *))completionHandler
{
    if (!owner) {
        completionHandler(nil);
        return;
    }
    NativeWebView::PageDialog *dialog = newPageDialog(NativeWebView::PageDialog::Prompt, prompt, frame);
    dialog->defaultText = QString::fromNSString(defaultText ?: @"");
    dialog->promptHandler = [completionHandler copy];
    owner->nativeDialogOpened(dialog);
}

- (void)webView:(WKWebView *)view runOpenPanelWithParameters:(WKOpenPanelParameters *)parameters
    initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(NSArray<NSURL *> *))completionHandler
{
    if (!owner) {
        completionHandler(nil);
        return;
    }
    auto *chooser = new NativeWebView::FileChooser;
    chooser->multiple = parameters.allowsMultipleSelection;
    chooser->folders = parameters.allowsDirectories;
    chooser->handler = [completionHandler copy];
    owner->nativeFileChooserOpened(chooser);
}
@end

// Pasted into ConsoleScript, LoginFrameScript, LoginFocusScript and
// PageHelpers as they are compiled. Each runs in a function of its own, so the
// copies never meet: ConsoleScript in the page's own script world, the others
// in AgentWorldName's.
#define SHARED_PAGE_SCRIPT R"JS(
// Shown: laid out with a size, and not hidden by visibility. Opacity is not
// looked at, as pages draw their own checkboxes over transparent real ones.
function visible(el) {
  if (!el.isConnected) return false;
  var r = el.getBoundingClientRect();
  if (r.width <= 0 || r.height <= 0) return false;
  var v = getComputedStyle(el).visibility;
  return v !== 'hidden' && v !== 'collapse';
}
// A frame's element, shown with room for a page in it: some hide a frame at 1
// pixel.
function frameShown(el) { return visible(el) && el.clientWidth > 1 && el.clientHeight > 1; }
function disabled(el) { return el.matches(':disabled'); }

// The fields a password manager fills, shown and open to typing: password
// fields, and those whose autocomplete names a user name or a password.
var LOGIN_FIELDS = 'input[type="password" i], input[autocomplete~="username" i], '
  + 'input[autocomplete~="current-password" i], input[autocomplete~="new-password" i]';
function loginFields() {
  return Array.prototype.filter.call(document.querySelectorAll(LOGIN_FIELDS), function (el) {
    return visible(el) && !disabled(el) && !el.readOnly;
  });
}
)JS"

// Hooks console.*, page errors and failed requests in every frame, posting
// them to ConsoleHandlerName's handler, and tells it whether each frame shows
// a login field. It has to run in the page's own JavaScript world to see the
// page's console calls, so the page can post fake messages too; they only ever
// reach consoleMessages() and CONSOLE, and loginFieldShown.
static NSString *const ConsoleScript = @R"JS(
(function () {
  if (window.__crtConsoleHooked) return;
  window.__crtConsoleHooked = true;
  var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.crtConsole;
  if (!handler) return;
  function fmt(a) {
    if (typeof a === 'string') return a;
    // WebKit's stack holds only the frames, not the message.
    if (a instanceof Error) return a.stack ? String(a) + '\n' + a.stack : String(a);
    try { var s = JSON.stringify(a); return s === undefined ? String(a) : s; } catch (e) { return String(a); }
  }
  function post(level, args) {
    try { handler.postMessage({ level: level, text: Array.prototype.map.call(args, fmt).join(' ') }); } catch (e) {}
  }
  ['log', 'info', 'warn', 'error', 'debug'].forEach(function (level) {
    var orig = console[level];
    console[level] = function () { post(level, arguments); if (orig) return orig.apply(console, arguments); };
  });
  window.addEventListener('error', function (e) {
    post('error', [(e.message || 'error') + ' (' + (e.filename || '') + ':' + (e.lineno || 0) + ')']);
  });
  window.addEventListener('unhandledrejection', function (e) {
    post('error', ['Unhandled rejection: ' + fmt(e.reason)]);
  });

  // Requests that fail, or are answered with a status of 400 or more, posted
  // as level "network": never a body or a header. The page's own loads and
  // its frames' are the delegate's (decidePolicyForNavigationResponse).
  function abs(u) { try { return new URL(u, document.baseURI).href; } catch (e) { return String(u); } }
  function net(method, url, status, error, type) {
    var m = { level: 'network', url: String(url).slice(0, 4096), type: type };
    if (method) m.method = String(method).toUpperCase();
    if (status) m.status = status;
    if (error) m.error = String(error).slice(0, 1000);
    try { handler.postMessage(m); } catch (e) {}
  }
  var fetch0 = window.fetch;
  if (typeof fetch0 === 'function') {
    window.fetch = function (input, init) {
      var method = 'GET', url = '';
      try {
        var req = typeof Request === 'function' && input instanceof Request ? input : null;
        method = (init && init.method) || (req && req.method) || 'GET';
        url = abs(req ? req.url : input);
      } catch (e) {}
      // A new promise, rejected as the page's own was, so a rejection the
      // page leaves unhandled is still reported as one.
      return fetch0.apply(this, arguments).then(function (r) {
        if (r.status >= 400) net(method, r.url || url, r.status, '', 'fetch');
        return r;
      }, function (e) {
        if (!e || e.name !== 'AbortError') net(method, url, 0, (e && e.message) || String(e), 'fetch');
        throw e;
      });
    };
  }
  var XHR = window.XMLHttpRequest;
  if (XHR && XHR.prototype && typeof XHR.prototype.open === 'function') {
    var requests = new WeakMap(), open0 = XHR.prototype.open;
    XHR.prototype.open = function (method, url) {
      var xhr = this, listening = requests.has(xhr);
      requests.set(xhr, { method: method, url: abs(url) });
      if (!listening) {
        var report = function (error) {
          var r = requests.get(xhr);
          if (r) net(r.method, xhr.responseURL || r.url, error ? 0 : xhr.status, error, 'xmlhttprequest');
        };
        xhr.addEventListener('load', function () { if (xhr.status >= 400) report(''); });
        xhr.addEventListener('error', function () { report('network error'); });
        xhr.addEventListener('timeout', function () { report('timed out'); });
      }
      return open0.apply(this, arguments);
    };
  }
  // A resource an element asked for, as a <script>, <img> or stylesheet:
  // errors do not bubble, so caught on the way down. Without its status:
  // WebKit's resource timing has no responseStatus (measured), and nothing
  // else tells a 404 from a refused connection. For the same reason a
  // stylesheet's own images and fonts are not seen at all.
  window.addEventListener('error', function (e) {
    var t = e.target;
    if (!t || t === window || t.nodeType !== 1) return;
    var url = t.currentSrc || t.src || t.href;
    if (url && typeof url.baseVal === 'string') url = abs(url.baseVal);   // SVG's <image>, <script>
    if (typeof url !== 'string' || !url) return;
    net('', url, 0, 'failed to load', t.localName);
  }, true);
)JS" SHARED_PAGE_SCRIPT R"JS(
  // Whether this frame shows a login field (loginFields), posted as level
  // "login" once for each document, as a new page clears it, then whenever it
  // changes; and again as a frame within this one comes or goes, or is shown
  // or hidden, which that frame itself cannot be counted on to tell
  // (checkLoginFrames). Looked at half a second after the document changes,
  // at most twice a second, with the timer the page started with: a timer the
  // page's own scripts wrap (as Angular's zone.js does) would run their code
  // each time.
  var later = window.setTimeout, loginShown = null, loginCheck = 0, loginInner = [];
  function postLogin() {
    loginCheck = 0;
    var shown = loginFields().length > 0, inner = [];
    Array.prototype.forEach.call(document.querySelectorAll('iframe, frame'), function (el) {
      inner.push(el, frameShown(el));
    });
    if (shown === loginShown && inner.length === loginInner.length
        && inner.every(function (v, i) { return v === loginInner[i]; })) return;
    loginShown = shown;
    loginInner = inner;
    try { handler.postMessage({ level: 'login', shown: shown }); } catch (e) {}
  }
  function checkLoginSoon() { if (!loginCheck) loginCheck = later.call(window, postLogin, 500); }
  // Elements added or removed anywhere, and the attributes that make an input
  // a login field (type, autocomplete), show or hide it or an ancestor (class,
  // style, hidden), or open it to typing (disabled, readonly).
  new MutationObserver(checkLoginSoon).observe(document, { childList: true, subtree: true, attributes: true,
    attributeFilter: ['type', 'autocomplete', 'class', 'style', 'hidden', 'disabled', 'readonly'] });
  // Also as parsing ends and once the page has loaded: a stylesheet that
  // arrives can show or hide a field without changing the document.
  document.addEventListener('DOMContentLoaded', checkLoginSoon);
  window.addEventListener('load', checkLoginSoon);
  // Put back from the back-forward cache: shown again as a new page.
  window.addEventListener('pageshow', function (e) {
    if (e.persisted) { loginShown = null; checkLoginSoon(); }
  });
})();
)JS";

// Keeps the addresses of Google's scripts and stylesheets clear of lengths
// at which macOS never answers them. A request that goes to the network
// (not one the cache answers) for an address whose scheme, host and path
// come to one of a few lengths is refused a connection by the system
// (NECP_CLIENT_ACTION_ADD: "Invalid argument"), and nothing times it out:
// from 1830 to 1837 and from 1845 to 1852 characters for www.gstatic.com,
// a few apart for other hosts and for a site's own (measured, macOS 26, in a
// plain WKWebView). Google's sign-in loads its scripts from /_/mss/ at
// lengths that land there, and waits for them for ever. A path between SHORT
// and LONG gets a key=value segment of its own, taking it to LONG, which
// Google's script servers leave out: the same bytes come back (measured).
// Run in the page's own world, as it changes what the page's own calls load,
// where the page sees the functions wrapped, as with ConsoleScript.
static NSString *const UrlLengthScript = @R"JS(
(function () {
  if (window.__crtUrlLengthHooked) return;
  window.__crtUrlLengthHooked = true;
  // Hosts, with their subdomains, whose servers are known to leave the
  // segment out. Elsewhere one could break an address that is signed.
  var HOSTS = ['gstatic.com', 'google.com', 'googleapis.com', 'googleusercontent.com'];
  // Wider than the lengths the bug hits, as those move with the host.
  var SHORT = 1650, LONG = 1950;
  function listed(host) {
    for (var i = 0; i < HOSTS.length; i++) {
      var h = HOSTS[i];
      if (host === h || (host.length > h.length && host.slice(-h.length - 1) === '.' + h)) return true;
    }
    return false;
  }
  // The address to load in place of `value`, or null to load it as it is.
  function lengthened(value) {
    var u;
    try { u = new URL(String(value), document.baseURI); } catch (e) { return null; }
    if ((u.protocol !== 'https:' && u.protocol !== 'http:') || u.username || u.password
        || !listed(u.hostname) || u.pathname.indexOf('/_/mss/') !== 0)
      return null;
    // Each %XX counted as the one character it stands for, as the system
    // counts it (measured): written out, it makes the path no longer.
    var length = u.origin.length + u.pathname.replace(/%[0-9A-Fa-f]{2}/g, '.').length;
    if (length < SHORT || length >= LONG) return null;
    var pad = (u.pathname.slice(-1) === '/' ? '' : '/') + 'crtpad=';
    return u.origin + u.pathname + pad + new Array(Math.max(LONG - length - pad.length, 1) + 1).join('x')
      + u.search + u.hash;
  }
  // A page that requires Trusted Types gives a script's address as a
  // TrustedScriptURL, so the new address is wrapped again, by a policy of
  // this script's own that leaves it as it is. Made only when first needed:
  // a page that names the policies it allows refuses it, and is told so.
  // There the address stays as the page gave it.
  var trusted = window.trustedTypes, policy;
  function scriptUrl(value) {
    var url = lengthened(value);
    if (url === null) return value;
    var isTrusted = false;
    try { isTrusted = !!trusted && trusted.isScriptURL(value); } catch (e) {}
    if (!isTrusted) return url;
    if (policy === undefined) {
      policy = null;
      try { policy = trusted.createPolicy('crt-url-length', { createScriptURL: function (s) { return s; } }); }
      catch (e) {}
    }
    return policy ? policy.createScriptURL(url) : value;
  }
  // An element's src or href still reads as the page set it, while it holds
  // the address it was given in its place.
  var asked = new WeakMap(), getters = {};
  function remember(el, name, value) {
    var original;
    try { original = new URL(String(value), document.baseURI).href; } catch (e) { original = String(value); }
    asked.set(el, { asked: original, sent: getters[name].call(el) });
  }
  function hook(proto, name) {
    var d = proto && Object.getOwnPropertyDescriptor(proto, name);
    if (!d || !d.get || !d.set || !d.configurable) return;
    getters[name] = d.get;
    Object.defineProperty(proto, name, {
      configurable: true,
      enumerable: d.enumerable,
      get: function () {
        var v = d.get.call(this), a = asked.get(this);
        return a && a.sent === v ? a.asked : v;
      },
      set: function (value) {
        var url = scriptUrl(value);
        d.set.call(this, url);
        if (url !== value) remember(this, name, value);
      }
    });
  }
  hook(window.HTMLScriptElement && HTMLScriptElement.prototype, 'src');
  hook(window.HTMLLinkElement && HTMLLinkElement.prototype, 'href');
  var setAttribute0 = Element.prototype.setAttribute;
  Element.prototype.setAttribute = function (name, value) {
    var n = (this instanceof HTMLScriptElement && 'src') || (this instanceof HTMLLinkElement && 'href');
    if (!n || !getters[n] || arguments.length < 2 || typeof name !== 'string' || name.toLowerCase() !== n)
      return setAttribute0.apply(this, arguments);
    var url = scriptUrl(value);
    setAttribute0.call(this, name, url);
    if (url !== value) remember(this, n, value);
  };
  var fetch0 = window.fetch;
  if (typeof fetch0 === 'function') {
    window.fetch = function (input) {
      var url = typeof input === 'string' || input instanceof URL ? lengthened(input) : null;
      if (url === null) return fetch0.apply(this, arguments);
      var args = Array.prototype.slice.call(arguments);
      args[0] = url;
      return fetch0.apply(this, args);
    };
  }
  var XHR = window.XMLHttpRequest;
  if (XHR && XHR.prototype && typeof XHR.prototype.open === 'function') {
    var open0 = XHR.prototype.open;
    XHR.prototype.open = function (method, url) {
      var longer = arguments.length > 1 ? lengthened(url) : null;
      if (longer === null) return open0.apply(this, arguments);
      var args = Array.prototype.slice.call(arguments);
      args[1] = longer;
      return open0.apply(this, args);
    };
  }
})();
)JS";

// For checkLoginFrames(), of the frame it is run in: the origin of its document
// and the host in its address; `frames`, whether each frame within it is
// shown; `shown`, whether it is itself, as far as it can tell: it has room
// (none when a style takes it out of its page), and neither it nor a frame it
// is in is hidden in a page of its own origin; and `place`, where it, or the
// outermost frame it is in, is among the main frame's `frames`, -1 when that
// cannot be told (a frame in a shadow tree). Run in AgentWorldName's world, so
// that a page cannot change what it answers.
static NSString *const LoginFrameScript = @"(function () {" SHARED_PAGE_SCRIPT R"JS(
  var owners = Array.from(document.querySelectorAll('iframe, frame'));
  var frames = Array.from({ length: window.length }, function (_, i) {
    var el = owners.find(function (o) { return o.contentWindow === window[i]; });
    return !el || frameShown(el);
  });
  var shown = innerWidth > 1 && innerHeight > 1, place = -1;
  for (var w = window; w !== window.top; w = w.parent) {
    try { if (w.frameElement && !frameShown(w.frameElement)) shown = false; } catch (e) {}   // of another origin
    for (place = w.parent.length - 1; place >= 0 && w.parent[place] !== w; place--);
  }
  return { origin: self.origin, host: location.hostname, frames: frames, shown: shown, place: place };
})();
)JS";

// Gives the focus to the frame's first login field shown, for fillPasswords():
// the user name's while it is empty, else the password's. Answers the origin of
// the frame's document once one took it, else "". Run in AgentWorldName's
// world, so the page's scripts can neither see nor change it.
static NSString *const LoginFocusScript = @"(function () {" SHARED_PAGE_SCRIPT R"JS(
  var user = null, password = null;
  loginFields().forEach(function (el) {
    if (el.type === 'password') password = password || el;
    else user = user || el;
  });
  var field = user && !user.value ? user : password || user;
  if (!field) return '';
  field.focus();
  return document.activeElement === field ? self.origin : '';
})();
)JS";

// The script world runAction's page-side work runs in. It shares the page's
// document but not its JavaScript: the page cannot replace the functions
// below, and its own value setters (as React puts on its fields) are not seen.
static NSString *const AgentWorldName = @"CRTPlusAgent";

// runAction's page-side work: the body of an async function taking `request`,
// a JSON string, and for UPLOAD `blobs`, a list of base64 text, so nothing
// either carries is ever read as code. Answers a JSON string: the result, or
// {error, refused?}, refused meaning args the page cannot take (a selector
// that is not valid CSS).
static NSString *const PageHelpers = @R"JS('use strict';
// Links, buttons, fields, and the controls pages build from other elements.
var CONTROLS = 'a[href], area[href], button, input:not([type="hidden"]), select, textarea, summary, '
  + '[contenteditable=""], [contenteditable="true"], [onclick], [role="button"], [role="link"], '
  + '[role="checkbox"], [role="radio"], [role="switch"], [role="tab"], [role="menuitem"], '
  + '[role="menuitemcheckbox"], [role="menuitemradio"], [role="option"], [role="combobox"], '
  + '[role="textbox"], [role="searchbox"], [role="slider"], [role="spinbutton"]';
var FOCUSABLE = 'a[href], area[href], button, input, select, textarea, summary, iframe, [tabindex], '
  + '[contenteditable=""], [contenteditable="true"]';
var MAX_ELEMENTS = 500, MAX_NAME = 100;
// The most of a name, label or text an error or a description quotes.
var MAX_QUOTE = 60;
var INPUT_ROLES = { button: 'button', submit: 'button', reset: 'button', image: 'button', file: 'button',
  color: 'button', checkbox: 'checkbox', radio: 'radio', range: 'slider', number: 'spinbutton', search: 'searchbox' };
// Inputs that take no typed text.
var NOT_TEXT = { button: 1, submit: 1, reset: 1, image: 1, checkbox: 1, radio: 1, file: 1, hidden: 1 };
// Inputs a click or Space activates.
var PRESSABLE = { button: 1, submit: 1, reset: 1, image: 1, checkbox: 1, radio: 1 };
// Fields that keep Enter from submitting a form that has more than one of
// them and no submit button.
var BLOCKS_SUBMIT = { text: 1, search: 1, url: 1, tel: 1, email: 1, password: 1, date: 1, month: 1, week: 1,
  time: 1, 'datetime-local': 1, number: 1 };
var KEYS = {
  Enter: { key: 'Enter', code: 'Enter', keyCode: 13, printable: true },
  Tab: { key: 'Tab', code: 'Tab', keyCode: 9 },
  Escape: { key: 'Escape', code: 'Escape', keyCode: 27 },
  Backspace: { key: 'Backspace', code: 'Backspace', keyCode: 8 },
  ArrowUp: { key: 'ArrowUp', code: 'ArrowUp', keyCode: 38 },
  ArrowDown: { key: 'ArrowDown', code: 'ArrowDown', keyCode: 40 },
  ArrowLeft: { key: 'ArrowLeft', code: 'ArrowLeft', keyCode: 37 },
  ArrowRight: { key: 'ArrowRight', code: 'ArrowRight', keyCode: 39 },
  Space: { key: ' ', code: 'Space', keyCode: 32, printable: true }
};
// A form's own members, as a field named "submit" or "elements" hides them.
var formElements = Object.getOwnPropertyDescriptor(HTMLFormElement.prototype, 'elements').get;
var requestSubmit = HTMLFormElement.prototype.requestSubmit;

function Refusal(message) { this.message = message; }

function norm(s) { return String(s == null ? '' : s).replace(/\s+/g, ' ').trim(); }
// At most n UTF-16 units, never half a surrogate pair.
function clip(s, n) {
  if (s.length <= n) return s;
  s = s.slice(0, n);
  return /[\uD800-\uDBFF]$/.test(s) ? s.slice(0, -1) : s;
}
function short(s, n) { s = norm(s); return s.length > n ? clip(s, n - 1) + '…' : s; }
function root() { return document.body || document.documentElement; }
function textOf(el) { return el.innerText != null ? el.innerText : el.textContent || ''; }
function pageText() { var r = root(); return r ? String(textOf(r)) : ''; }

function all(selector) {
  try { return Array.prototype.slice.call(document.querySelectorAll(selector)); }
  catch (e) { throw new Refusal('"' + selector + '" is not a valid CSS selector'); }
}
// The first match that is shown, else the first match.
function pick(selector) {
  var els = all(selector);
  for (var i = 0; i < els.length; i++) if (visible(els[i])) return els[i];
  return els[0] || null;
}
function noMatch(selector) { return { error: 'no element matches the selector "' + selector + '"' }; }
function notShown(el) { return { error: describe(el) + ' is not shown on the page' }; }
)JS" SHARED_PAGE_SCRIPT R"JS(
function role(el) {
  var r = norm(el.getAttribute('role'));
  if (r) return r.split(' ')[0];
  var tag = el.localName;
  if (tag === 'a' || tag === 'area') return 'link';
  if (tag === 'button' || tag === 'summary') return 'button';
  if (tag === 'select') return el.multiple || el.size > 1 ? 'listbox' : 'combobox';
  if (tag === 'textarea') return 'textbox';
  if (tag === 'input') return INPUT_ROLES[el.type] || 'textbox';
  if (el.isContentEditable) return 'textbox';
  return 'generic';
}

// Close to the accessible name: what a screen reader would call it.
function nameOf(el) {
  var n = norm(el.getAttribute('aria-label'));
  if (n) return n;
  var ids = norm(el.getAttribute('aria-labelledby'));
  if (ids) {
    n = norm(ids.split(' ').map(function (id) {
      var t = document.getElementById(id);
      return t ? textOf(t) : '';
    }).join(' '));
    if (n) return n;
  }
  var tag = el.localName, type = el.type;
  if (tag === 'input' && (type === 'button' || type === 'submit' || type === 'reset' || type === 'image'))
    return norm(el.value) || norm(el.getAttribute('alt')) || (type === 'reset' ? 'Reset' : type === 'button' ? '' : 'Submit');
  if (tag === 'input' || tag === 'select' || tag === 'textarea') {
    var labels = el.labels ? Array.prototype.map.call(el.labels, textOf).join(' ') : '';
    return norm(labels) || norm(el.getAttribute('placeholder')) || norm(el.getAttribute('title'))
      || norm(el.getAttribute('name'));
  }
  n = norm(textOf(el));
  if (n) return n;
  var img = el.querySelector('img[alt]');
  return norm(img && img.getAttribute('alt')) || norm(el.getAttribute('title'));
}

function describe(el) {
  var n = short(nameOf(el), MAX_QUOTE);
  return role(el) + (n ? ' "' + n + '"' : ' <' + el.localName + '>');
}

// Short selectors document.querySelector finds an element by: its id, an
// attribute that only it has, else the path from the nearest ancestor with an
// id of its own. Each attribute is counted once per request, so a page with
// thousands of controls costs a few passes over the document, not one each.
function Selectors() { this.counts = {}; }
Selectors.prototype.count = function (attr, key) {
  var map = this.counts[attr];
  if (!map) {
    map = this.counts[attr] = new Map();
    var els = document.querySelectorAll('[' + attr + ']');
    for (var i = 0; i < els.length; i++) {
      var k = (attr === 'id' ? '' : els[i].localName) + '\u0000' + els[i].getAttribute(attr);
      map.set(k, (map.get(k) || 0) + 1);
    }
  }
  return map.get(key) || 0;
};
Selectors.prototype.byId = function (el) {
  var id = el.getAttribute('id');
  return id && this.count('id', '\u0000' + id) === 1 ? '#' + CSS.escape(id) : null;
};
var SELECTOR_ATTRS = ['data-testid', 'data-test', 'data-qa', 'name', 'aria-label', 'placeholder', 'title', 'href'];
Selectors.prototype.of = function (el) {
  var s = this.byId(el);
  if (s) return s;
  var tag = el.localName;
  for (var i = 0; i < SELECTOR_ATTRS.length; i++) {
    var a = SELECTOR_ATTRS[i], v = el.getAttribute(a);
    if (v && v.length <= 80 && this.count(a, tag + '\u0000' + v) === 1) {
      s = CSS.escape(tag) + '[' + a + '="' + CSS.escape(v) + '"]';
      if (document.querySelector(s) === el) return s;
    }
  }
  var steps = [];
  for (var n = el; n; n = n.parentElement) {
    var id = n !== el && this.byId(n);
    if (id) { steps.unshift(id); break; }
    var step = CSS.escape(n.localName);
    if (n === document.body || n === document.documentElement) { steps.unshift(step); break; }
    var same = 0, index = 0;
    for (var c = n.parentElement ? n.parentElement.firstElementChild : null; c; c = c.nextElementSibling) {
      if (c.localName !== n.localName) continue;
      same++;
      if (c === n) index = same;
    }
    steps.unshift(same > 1 ? step + ':nth-of-type(' + index + ')' : step);
  }
  s = steps.join(' > ');
  return document.querySelector(s) === el ? s : null;
};

// The page, or with a selector the element it names as click finds it, and
// the shown controls within it. With html, its outerHTML instead of its text.
function read(req) {
  var el = null;
  if (req.selector != null) {
    el = pick(req.selector);
    if (!el) return noMatch(req.selector);
  }
  var content;
  if (req.html) {
    var whole = el || document.documentElement;
    content = whole ? whole.outerHTML : '';
  } else {
    content = (el ? String(textOf(el)) : pageText())
      .replace(/[ \t ]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
  }
  var truncated = content.length > req.max_chars;
  if (truncated) content = clip(content, req.max_chars);
  var els = document.querySelectorAll(CONTROLS);
  if (el) {
    els = Array.prototype.slice.call(el.querySelectorAll(CONTROLS));
    if (el.matches(CONTROLS)) els.unshift(el);
  }
  var selectors = new Selectors(), elements = [];
  for (var i = 0; i < els.length; i++) {
    var c = els[i];
    if (!visible(c)) continue;
    if (elements.length === MAX_ELEMENTS) { truncated = true; break; }
    var s = selectors.of(c);
    if (s) elements.push({ selector: s, role: role(c), name: short(nameOf(c), MAX_NAME) });
  }
  var result = { elements: elements, truncated: truncated };
  result[req.html ? 'html' : 'text'] = content;
  return result;
}

// The shown control whose name matches best: all of it, then its start, then
// any part of it, the shortest name first among equals. Failing that, the
// shown text that matches, or the control around it.
function byText(text) {
  var want = norm(text).toLowerCase(), best = null, bestScore = 0, bestLength = 0;
  if (!want || !root()) return null;
  function consider(el, label, bonus) {
    var t = norm(label).toLowerCase(), at = t.indexOf(want);
    if (at < 0) return;
    var score = (t === want ? 3 : at === 0 ? 2 : 1) * 2 + bonus;
    if (score > bestScore || (score === bestScore && t.length < bestLength)) {
      best = el; bestScore = score; bestLength = t.length;
    }
  }
  var els = document.querySelectorAll(CONTROLS + ', label');
  for (var i = 0; i < els.length; i++)
    if (visible(els[i])) consider(els[i], nameOf(els[i]), els[i].localName === 'label' ? 0 : 1);
  if (best) return best;
  var walker = document.createTreeWalker(root(), NodeFilter.SHOW_TEXT);
  for (var node = walker.nextNode(); node; node = walker.nextNode()) {
    var parent = node.parentElement;
    if (!parent || norm(node.data).toLowerCase().indexOf(want) < 0) continue;
    if (parent.closest('script, style, noscript, template') || !visible(parent)) continue;
    consider(parent.closest(CONTROLS) || parent, node.data, 0);
  }
  return best;
}

// A press of the mouse's main button, as synthetic events: pages see them
// with isTrusted false. click() then does what a real click does (follows a
// link, ticks a box, submits a form).
function click(req) {
  var el = req.selector != null ? pick(req.selector) : byText(req.text);
  if (!el) return req.selector != null ? noMatch(req.selector) : { error: 'no shown element has the text "' + req.text + '"' };
  var what = describe(el);
  if (disabled(el)) return { error: what + ' is disabled' };
  // Not what a person could click. An element laid out as its children only
  // (display: contents) has no box of its own and is clicked all the same.
  if (!visible(el) && getComputedStyle(el).display !== 'contents') return { error: what + ' is not shown on the page' };
  el.scrollIntoView({ block: 'center', inline: 'center' });
  var r = el.getBoundingClientRect(), x = r.left + r.width / 2, y = r.top + r.height / 2;
  function init(buttons) {
    return { bubbles: true, cancelable: true, composed: true, view: window, detail: 1, clientX: x, clientY: y,
             screenX: window.screenX + x, screenY: window.screenY + y, button: 0, buttons: buttons,
             pointerId: 1, pointerType: 'mouse', isPrimary: true };
  }
  el.dispatchEvent(new PointerEvent('pointerover', init(0)));
  el.dispatchEvent(new MouseEvent('mouseover', init(0)));
  // A page that cancels pointerdown gets no mouse down or up, and no focus change.
  var down = el.dispatchEvent(new PointerEvent('pointerdown', init(1)));
  if (down && el.dispatchEvent(new MouseEvent('mousedown', init(1)))) focusFor(el);
  el.dispatchEvent(new PointerEvent('pointerup', init(0)));
  if (down) el.dispatchEvent(new MouseEvent('mouseup', init(0)));
  if (typeof el.click === 'function') el.click();
  else el.dispatchEvent(new MouseEvent('click', init(0)));
  return { clicked: what };
}

// What a mouse down does to focus: to the focusable element clicked, else
// away from whatever had it.
function focusFor(el) {
  var target = el.closest(FOCUSABLE);
  if (target && !disabled(target)) target.focus({ preventScroll: true });
  else if (document.activeElement && document.activeElement !== root()) document.activeElement.blur();
}

function isTextField(el) {
  return el.localName === 'textarea' || (el.localName === 'input' && !NOT_TEXT[el.type]);
}
// Sets the value through the element's own class, past any setter the page
// put on the element itself (as React does to notice changes), so that the
// input event that follows reads as a change.
function setValue(el, value) {
  var proto = el.localName === 'textarea' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
  Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, value);
}
function fire(el, type) { el.dispatchEvent(new Event(type, { bubbles: true })); }
function fireInput(el, inputType, data) {
  el.dispatchEvent(new InputEvent('input', { bubbles: true, composed: true, inputType: inputType, data: data }));
}

function choose(el, text, append) {
  var want = norm(text).toLowerCase();
  for (var i = 0; i < el.options.length; i++) {
    var o = el.options[i];
    if (o.value !== text && norm(o.text).toLowerCase() !== want) continue;
    // As SELECT finds it: an option in a disabled group is disabled too.
    if (disabled(o)) return { error: 'the option "' + short(o.text, MAX_QUOTE) + '" is disabled' };
    el.focus({ preventScroll: true });
    if (el.multiple && append) o.selected = true;
    else el.selectedIndex = i;
    fire(el, 'input');
    fire(el, 'change');
    return null;
  }
  return { error: describe(el) + ' has no option "' + short(text, MAX_QUOTE) + '"' };
}

function typeText(req) {
  var el = pick(req.selector);
  if (!el) return noMatch(req.selector);
  var text = req.text, append = req.mode === 'append', value;
  if (disabled(el)) return { error: describe(el) + ' is disabled' };
  if (el.localName === 'select') {
    var refused = choose(el, text, append);
    if (refused) return refused;
    value = el.value;
  } else if (isTextField(el)) {
    if (el.readOnly) return { error: describe(el) + ' is read-only' };
    el.focus({ preventScroll: true });
    value = append ? el.value + text : text;
    if (el.maxLength >= 0) value = clip(value, el.maxLength);
    setValue(el, value);
    fireInput(el, 'insertText', text);
    fire(el, 'change');
    value = el.value;
  } else if (el.isContentEditable) {
    el.focus({ preventScroll: true });
    if (text || !append) {
      var range = document.createRange(), selection = window.getSelection();
      range.selectNodeContents(el);
      if (append) range.collapse(false);
      selection.removeAllRanges();
      selection.addRange(range);
      // execCommand edits as typing does, so editors that keep their own
      // model see it; when it does not take, the text is set directly.
      var before = el.innerText;
      var done = text ? document.execCommand('insertText', false, text) : document.execCommand('delete', false);
      var took = done && (text ? norm(el.innerText).indexOf(norm(text)) >= 0 && el.innerText !== before : !norm(el.innerText));
      if (!took) {
        if (append) el.append(text); else el.textContent = text;
        fireInput(el, 'insertText', text);
      }
    }
    value = el.innerText;
  } else {
    return { error: describe(el) + (el.localName === 'input' ? ' takes no text; click it instead' : ' is not a text field') };
  }
  if (req.enter) pressKey(el, KEYS.Enter);
  return { value: value };
}

// No charCode, even on keypress: WebKit acts on a synthetic keypress by its
// charCode (Enter submits a field's form, clicks a button), which keyAction
// does already. Pages that read keyCode or which still see the key.
function keyInit(k) {
  return { key: k.key, code: k.code, keyCode: k.keyCode, which: k.keyCode,
           bubbles: true, cancelable: true, composed: true, view: window };
}

// The key events are synthetic: the page sees them, isTrusted false, and the
// browser does next to nothing of its own for them. What a real key would do
// is done here instead (keyAction), unless the page cancels the key.
function pressKey(el, k) {
  var go = el.dispatchEvent(new KeyboardEvent('keydown', keyInit(k)));
  if (go && k.printable) go = el.dispatchEvent(new KeyboardEvent('keypress', keyInit(k)));
  if (go) keyAction(el, k.code);
  // After Tab, the key comes up where focus went.
  var up = k.code === 'Tab' && document.activeElement ? document.activeElement : el;
  up.dispatchEvent(new KeyboardEvent('keyup', keyInit(k)));
}

function keyAction(el, code) {
  var tag = el.localName, text = isTextField(el), editable = !text && el.isContentEditable;
  var pressable = tag === 'button' || tag === 'summary' || (tag === 'input' && PRESSABLE[el.type]);
  switch (code) {
  case 'Enter':
    if (tag === 'textarea') editField(el, '\n');
    else if (editable) document.execCommand('insertParagraph', false);
    else if (text) submitFrom(el);
    else if (tag === 'a' || tag === 'area' || (pressable && el.type !== 'checkbox' && el.type !== 'radio')) el.click();
    return;
  case 'Space':
    if (text) editField(el, ' ');
    else if (editable) document.execCommand('insertText', false, ' ');
    else if (pressable) el.click();
    else if (tag !== 'select') window.scrollBy(0, window.innerHeight * 0.85);
    return;
  case 'Tab':
    focusNext(el);
    return;
  case 'Backspace':
    if (text) editField(el, null);
    else if (editable) document.execCommand('delete', false);
    return;
  case 'Escape':
    // A modal dialog closes; anything else (menus, popups) is the page's own
    // keydown handler's to close.
    var dialog = el.closest('dialog[open]');
    if (dialog && dialog.matches(':modal') && dialog.dispatchEvent(new Event('cancel', { cancelable: true })))
      dialog.close();
    return;
  case 'ArrowUp': case 'ArrowDown':
    var step = code === 'ArrowUp' ? -1 : 1;
    if (tag === 'select' && !el.multiple) {
      var i = el.selectedIndex + step;
      // Past the options SELECT refuses: those in a disabled group too.
      while (i >= 0 && i < el.options.length && disabled(el.options[i])) i += step;
      if (i >= 0 && i < el.options.length) { el.selectedIndex = i; fire(el, 'input'); fire(el, 'change'); }
    } else if (!text && !editable) {
      window.scrollBy(0, step * 40);
    }
    return;
  case 'ArrowLeft': case 'ArrowRight':
    if (text) moveCaret(el, code === 'ArrowLeft' ? -1 : 1);
    else if (!editable && tag !== 'select') window.scrollBy(code === 'ArrowLeft' ? -40 : 40, 0);
    return;
  }
}

// Types at the caret, or deletes before it (insert null), as keys do. Fields
// with no caret to read (email, number) take it at the end.
function editField(el, insert) {
  if (el.readOnly || disabled(el)) return;
  var v = el.value, start = null, end = null;
  try { start = el.selectionStart; end = el.selectionEnd; } catch (e) {}
  if (start == null || end == null) start = end = v.length;
  if (insert == null) {
    if (start === end) {
      if (!start) return;
      start -= start > 1 && /[\uDC00-\uDFFF]/.test(v.charAt(start - 1)) ? 2 : 1;
    }
    insert = '';
  } else if (el.maxLength >= 0 && v.length - (end - start) + insert.length > el.maxLength) {
    return;
  }
  setValue(el, v.slice(0, start) + insert + v.slice(end));
  try { el.setSelectionRange(start + insert.length, start + insert.length); } catch (e) {}
  fireInput(el, !insert ? 'deleteContentBackward' : insert === '\n' ? 'insertLineBreak' : 'insertText', insert || null);
}

function moveCaret(el, by) {
  try {
    var start = el.selectionStart, end = el.selectionEnd;
    if (start == null) return;
    var at = start !== end ? (by < 0 ? start : end) : Math.max(0, Math.min(el.value.length, start + by));
    el.setSelectionRange(at, at);
  } catch (e) {}
}

// Enter in a field submits its form as a browser does: through the form's
// first submit button, which gets the click, else straight away unless more
// than one field could have taken the Enter.
function submitFrom(el) {
  var form = el.form;
  if (!form) return;
  var controls = formElements.call(form), fields = 0;
  for (var i = 0; i < controls.length; i++) {
    var c = controls[i];
    if ((c.localName === 'button' && c.type === 'submit')
        || (c.localName === 'input' && (c.type === 'submit' || c.type === 'image'))) {
      if (!disabled(c)) c.click();
      return;
    }
    if (c.localName === 'input' && BLOCKS_SUBMIT[c.type]) fields++;
  }
  if (fields <= 1) requestSubmit.call(form);
}

// Tab's order: positive tabindex first, by its value, then the rest as they
// stand in the document.
function focusNext(from) {
  var els = document.querySelectorAll(FOCUSABLE), order = [];
  for (var i = 0; i < els.length; i++) {
    var e = els[i];
    if (e.tabIndex >= 0 && !disabled(e) && !(e.localName === 'input' && e.type === 'hidden') && visible(e))
      order.push(e);
  }
  order = order.filter(function (e) { return e.tabIndex > 0; })
               .sort(function (a, b) { return a.tabIndex - b.tabIndex; })
               .concat(order.filter(function (e) { return e.tabIndex === 0; }));
  if (order.length) order[(order.indexOf(from) + 1) % order.length].focus();
}

function press(req) {
  if (!Object.prototype.hasOwnProperty.call(KEYS, req.key)) throw new Refusal('no key "' + req.key + '"');
  var el;
  if (req.selector != null) {
    el = pick(req.selector);
    if (!el) return noMatch(req.selector);
    if (el !== document.activeElement && typeof el.focus === 'function') el.focus({ preventScroll: true });
  } else {
    el = document.activeElement || root();
  }
  if (el) pressKey(el, KEYS[req.key]);
  return {};
}

// WAIT's test: a match for the selector is shown, and the text is in the
// page's shown text, ignoring case and runs of spaces.
function check(req) {
  if (req.selector != null && !all(req.selector).some(visible)) return { met: false };
  if (req.text != null && norm(pageText()).toLowerCase().indexOf(norm(req.text).toLowerCase()) < 0) return { met: false };
  return { met: true };
}

// The page's own scrolling: the viewport's, which the document's scrolling
// element stands for (the body in quirks mode), else the window's. Its client
// height is the viewport's less any scroll bar: what one screen shows.
function scroller() { return document.scrollingElement || window; }
function viewportHeight() { var s = document.scrollingElement; return (s && s.clientHeight) || window.innerHeight; }
function scrollHeight() { var s = document.scrollingElement || document.documentElement; return s ? s.scrollHeight : 0; }
function scrollPosition() {
  return { scroll_y: window.scrollY, scroll_height: scrollHeight(), viewport_height: viewportHeight() };
}
// The next frame. A hidden page, as a pane in a background tab is, draws
// none, so a timer stands in for it there.
var FRAME_WAIT_MS = 100;
function nextFrame() {
  return new Promise(function (resolve) {
    var timer = setTimeout(function () { cancelAnimationFrame(frame); resolve(); }, FRAME_WAIT_MS);
    var frame = requestAnimationFrame(function () { clearTimeout(timer); resolve(); });
  });
}
// Answers once scrollY reads the same a frame apart. The first read is a
// frame after the scroll, once the page has had its scroll event: a page that
// moves in answer, in an animation frame of its own, then shows as moving.
// Ends at the deadline whatever the page does; the action has timed out then.
async function settled(deadline) {
  await nextFrame();
  var y = window.scrollY;
  for (;;) {
    await nextFrame();
    var now = window.scrollY;
    if (now === y || Date.now() >= deadline) return scrollPosition();
    y = now;
  }
}
// The id the address can name for `el`, else '': its own, else that of the
// nearest element it is in that has one, else that of the last heading or
// section before it. A heading or section before it inside that element comes
// first, though: it starts nearer `el`, as a heading in an article does, or
// one in a wrapper round the whole page (#app, #root), whose id names only
// the top. Only the id of a shown element that it finds (getElementById: the
// first of two alike).
var MARKS = 'h1[id], h2[id], h3[id], h4[id], h5[id], h6[id], section[id], article[id]';
function anchorId(el) {
  function usable(node) {
    var id = node.id;
    return id && document.getElementById(id) === node && visible(node) ? id : '';
  }
  if (usable(el)) return el.id;
  var around = el.parentElement;
  while (around && around !== document.documentElement && !usable(around)) around = around.parentElement;
  if (around === document.documentElement) around = null;
  // In document order: those before `el`, the nearest looked at first; one
  // round it is not before it.
  var marks = document.querySelectorAll(MARKS), last = -1;
  while (last + 1 < marks.length && el.compareDocumentPosition(marks[last + 1]) & Node.DOCUMENT_POSITION_PRECEDING)
    last++;
  for (var i = last; i >= 0; i--) {
    if (around && !around.contains(marks[i])) break;
    if (!marks[i].contains(el) && usable(marks[i])) return marks[i].id;
  }
  return around ? around.id : '';
}
// The address with `id` as its fragment, each character outside RFC 3986's
// percent-encoded, as a link to it would be (a page finds an id by its
// fragment as written, else percent-decoded).
function addressNaming(id) {
  var fragment = id.replace(/[^A-Za-z0-9\-._~!$&'()*+,;=:@\/?]/gu, function (c) { return encodeURIComponent(c); });
  return window.location.href.split('#')[0] + '#' + fragment;
}
// Its length as the app sends it, fully encoded: at most this. The address
// WebKit gives is ASCII, and a character QUrl may encode takes three bytes.
function wireLength(url) {
  return url.length + 2 * (url.match(/[^A-Za-z0-9\-._~:\/?#@!$&'()*+,;=%]/g) || []).length;
}
// Whether `hash` is no fragment, or one a link to a place on the page has: it
// names an element by its id, or a link by its name (<a name>), as written or
// percent-decoded, or is #top. Else the page keeps something of its own there.
function namesPlace(hash) {
  var fragment = hash.slice(1);
  if (!fragment || fragment.toLowerCase() === 'top') return true;
  var tries = [fragment];
  try { tries.push(decodeURIComponent(fragment)); } catch (e) {}
  return tries.some(function (name) {
    return document.getElementById(name)
      || Array.prototype.some.call(document.getElementsByName(name), function (n) { return n.localName === 'a'; });
  });
}
// After a scroll to `el`, the address names where the page is: an address is
// all that a page opened from it elsewhere has, as the list of browser panes
// a remote client is sent carries nothing else. Its fragment is replaced as a
// link to an id sets it, but with no load, no scroll and no entry in the
// page's history, whose state stays. Left as it is on a page that keeps its
// own there: one routing by it ("#/", "#!"), or with one that names no place
// on the page (a search, a token), or that changed it while it scrolled; on a
// page that is not a web page's (http, https); and when no id is found, or
// the address would be too long for that list (urlMax). The scroll is done
// either way: a page whose history refuses it keeps its address.
function nameInAddress(el, hashBefore, urlMax) {
  try {
    var loc = window.location;
    if ((loc.protocol !== 'http:' && loc.protocol !== 'https:') || loc.hash !== hashBefore || /^#[\/!]/.test(loc.hash)
        || !namesPlace(loc.hash))
      return;
    var id = anchorId(el);
    if (!id) return;
    var url = addressNaming(id);
    if (url !== loc.href && wireLength(url) <= urlMax) history.replaceState(history.state, '', url);
  } catch (e) {}
}
// Instant, over a page's own scroll-behavior: smooth, so the page is where it
// was sent before the answer, and no animation is mistaken for the page
// moving on its own.
function scroll(req) {
  var deadline = Date.now() + req.timeout_ms;
  if (req.selector != null) {
    var el = pick(req.selector);
    if (!el) return noMatch(req.selector);
    if (!visible(el)) return notShown(el);
    var hashBefore = window.location.hash;
    el.scrollIntoView({ block: 'center', behavior: 'instant' });
    return settled(deadline).then(function (where) {
      nameInAddress(el, hashBefore, req.url_max);
      return where;
    });
  }
  // Past either end is held to it.
  var top = req.to === 'top' ? 0 : req.to === 'bottom' ? scrollHeight() : window.scrollY + req.by * viewportHeight();
  scroller().scrollTo({ top: top, behavior: 'instant' });
  return settled(deadline);
}

// SCREENSHOT's selector: the element as click finds it, brought into view
// unless all of it shows already, and its box on the page, in CSS pixels
// from the top left of the document.
function box(req) {
  var el = pick(req.selector);
  if (!el) return noMatch(req.selector);
  if (!visible(el)) return notShown(el);
  function measured() {
    if (!visible(el)) return notShown(el);
    var r = el.getBoundingClientRect();
    return { x: r.left + window.scrollX, y: r.top + window.scrollY, width: r.width, height: r.height };
  }
  var r = el.getBoundingClientRect(), s = document.scrollingElement;
  var viewportWidth = (s && s.clientWidth) || window.innerWidth;
  if (r.top >= 0 && r.left >= 0 && r.bottom <= viewportHeight() && r.right <= viewportWidth) return measured();
  el.scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: 'instant' });
  return settled(Date.now() + req.timeout_ms).then(measured);
}

// SELECT: options of a <select> chosen as a person chooses them, then input
// and change as the select fires them for that. The select is found as click
// finds it but may be hidden, as pages draw their own lists over a hidden
// one and keep it in step with them.
var MAX_LISTED_OPTIONS = 20;
var setSelected = Object.getOwnPropertyDescriptor(HTMLOptionElement.prototype, 'selected').set;
function optionLabel(o) { return norm(o.label); }
// What the AI can ask for instead: the first options, by index, value and label.
function optionList(el) {
  var opts = el.options, n = Math.min(opts.length, MAX_LISTED_OPTIONS), out = [];
  if (!opts.length) return 'it has no options';
  for (var i = 0; i < n; i++) {
    out.push(i + ': value ' + JSON.stringify(opts[i].value) + ', label '
             + JSON.stringify(short(optionLabel(opts[i]), MAX_QUOTE)) + (disabled(opts[i]) ? ' (disabled)' : ''));
  }
  return 'its options are ' + out.join('; ') + (opts.length > n ? '; and ' + (opts.length - n) + ' more' : '');
}
// The option `wanted` names by value, or by label: as written, spaces folded,
// else with case ignored too.
function optionBy(el, key, wanted) {
  var opts = el.options, i;
  if (key === 'value') {
    for (i = 0; i < opts.length; i++) if (opts[i].value === wanted) return opts[i];
    return null;
  }
  var want = norm(wanted);
  for (i = 0; i < opts.length; i++) if (optionLabel(opts[i]) === want) return opts[i];
  want = want.toLowerCase();
  for (i = 0; i < opts.length; i++) if (optionLabel(opts[i]).toLowerCase() === want) return opts[i];
  return null;
}
function selectOptions(req) {
  var el = pick(req.selector);
  if (!el) return noMatch(req.selector);
  var what = describe(el);
  if (el.localName !== 'select') return { error: what + ' is not a <select> list' };
  if (disabled(el)) return { error: what + ' is disabled' };
  var picked = [], i;
  if (req.index != null) {
    if (req.index >= el.options.length)
      return { error: what + ' has no option at index ' + req.index + '; ' + optionList(el) };
    picked.push(el.options[req.index]);
  } else {
    var key = req.value != null ? 'value' : 'label', wanted = req[key];
    if (!Array.isArray(wanted)) wanted = [wanted];
    for (i = 0; i < wanted.length; i++) {
      var o = optionBy(el, key, wanted[i]);
      if (!o) return { error: what + ' has no option with ' + key + ' ' + JSON.stringify(short(wanted[i], MAX_QUOTE)) + '; ' + optionList(el) };
      if (picked.indexOf(o) < 0) picked.push(o);
    }
    if (picked.length > 1 && !el.multiple)
      return { error: what + ' takes one option, not ' + picked.length + ': it is not a multiple select' };
  }
  for (i = 0; i < picked.length; i++) {
    if (disabled(picked[i]))
      return { error: 'the option ' + JSON.stringify(short(optionLabel(picked[i]), MAX_QUOTE)) + ' is disabled; ' + optionList(el) };
  }
  el.focus({ preventScroll: true });
  // Through the option's own class, past anything the page put on the element.
  if (el.multiple) {
    for (i = 0; i < el.options.length; i++) setSelected.call(el.options[i], picked.indexOf(el.options[i]) >= 0);
  } else {
    setSelected.call(picked[0], true);
  }
  fire(el, 'input');
  fire(el, 'change');
  // What is selected now, the page's change handlers done.
  var now = Array.prototype.filter.call(el.options, function (o) { return o.selected; });
  if (el.multiple) {
    return { value: now.map(function (o) { return o.value; }), label: now.map(optionLabel),
             index: now.map(function (o) { return o.index; }) };
  }
  var one = el.selectedIndex >= 0 ? el.options[el.selectedIndex] : null;
  return { value: one ? one.value : '', label: one ? optionLabel(one) : '', index: el.selectedIndex };
}

// VIEWPORT: the page's size once it shows the one asked for, a frame or so
// after the view was resized, or at the deadline whatever it is.
async function viewport(req) {
  var deadline = Date.now() + req.timeout_ms;
  while ((window.innerWidth !== req.width || window.innerHeight !== req.height) && Date.now() < deadline)
    await new Promise(function (resolve) { setTimeout(resolve, 16); });
  return { width: window.innerWidth, height: window.innerHeight };
}

// UPLOAD: files set on an <input type=file> as if the person chose them, then
// input and change as the input fires them for that. Found as select finds its
// list, hidden or not: pages hide the input behind a button of their own.
// The bytes come as base64 text in `blobs`, one per file.
function bytesOf(text) {
  if (typeof Uint8Array.fromBase64 === 'function') return Uint8Array.fromBase64(text);
  var bin = atob(text), bytes = new Uint8Array(bin.length);
  for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}
function upload(req) {
  var data = typeof blobs === 'undefined' ? [] : blobs;
  if (data.length !== req.files.length) throw new Error('the files did not reach the page');
  var el = pick(req.selector);
  if (!el) return noMatch(req.selector);
  var what = describe(el);
  if (el.localName !== 'input' || el.type !== 'file') return { error: what + ' is not a file input (<input type=file>)' };
  if (disabled(el)) return { error: what + ' is disabled' };
  if (el.webkitdirectory) return { error: what + ' takes a folder, which an upload cannot give' };
  if (req.files.length > 1 && !el.multiple)
    return { error: what + ' takes one file, not ' + req.files.length + ': it is not a multiple file input' };
  var dt = new DataTransfer();
  for (var i = 0; i < req.files.length; i++) {
    var f = req.files[i];
    dt.items.add(new File([bytesOf(data[i])], f.name, { type: f.type, lastModified: f.last_modified }));
  }
  el.files = dt.files;
  el.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
  fire(el, 'change');
  // What the input holds now, the page's change handlers done.
  return { files: Array.prototype.map.call(el.files, function (file) {
    return { name: file.name, size: file.size, type: file.type };
  }) };
}

// SAVE's page itself: the text it shows, or the document as it stands, which
// its scripts may have changed since it loaded. The file is UTF-8 whatever the
// page was sent as. Where the document does not say so in its first 1024
// bytes, where browsers look, and is not all ASCII, a byte order mark does
// (`mark`: not in the text here, as Qt's JSON reader drops one).
function wholePage(req) {
  if (req.format === 'text') return { content: pageText(), type: 'text/plain' };
  var html = document.documentElement ? document.documentElement.outerHTML : '';
  if (document.doctype) html = new XMLSerializer().serializeToString(document.doctype) + '\n' + html;
  return { content: html, type: /xml$/.test(document.contentType) ? document.contentType : 'text/html',
           mark: /[^\x00-\x7f]/.test(html) && !/<meta[^>]+charset\s*=\s*["']?utf-?8/i.test(html.slice(0, 1024)) };
}
// The address of what SAVE's selector names: the picture, video or audio an
// element shows, of several the one the browser chose, else where it links to.
function source(req) {
  var el = pick(req.selector);
  if (!el) return noMatch(req.selector);
  var of = el.localName === 'picture' ? el.querySelector('img') || el : el;
  var url = of.currentSrc || of.src || of.href || of.data;
  if (!url && (of.localName === 'video' || of.localName === 'audio')) {
    var first = of.querySelector('source[src]');
    url = first && first.src;
  }
  // An SVG's picture or link.
  if (url instanceof SVGAnimatedString) {
    try { url = new URL(url.baseVal, document.baseURI).href; } catch (e) { url = ''; }
  }
  if (typeof url !== 'string' || !url)
    return { error: describe(el) + ' is not a picture, video, audio or link with an address to save' };
  return { url: url, what: describe(el) };
}

function run(req) {
  try {
    // The bookmarks manager (crtplus:) gives NAVIGATE its title and nothing
    // more, whatever the item believes the page is. The help, of the same
    // scheme, holds nothing of the person's.
    if (location.protocol === 'crtplus:' && location.host !== 'help' && req.op !== 'title')
      throw new Refusal('the page is the bookmarks manager');
    switch (req.op) {
    case 'read': return read(req);
    case 'click': return click(req);
    case 'type': return typeText(req);
    case 'select': return selectOptions(req);
    case 'press': return press(req);
    case 'scroll': return scroll(req);
    case 'box': return box(req);
    case 'viewport': return viewport(req);
    case 'check': return check(req);
    case 'title': return { title: document.title };
    case 'upload': return upload(req);
    case 'page': return wholePage(req);
    case 'source': return source(req);
    }
    throw new Refusal('no operation "' + req.op + '"');
  } catch (e) {
    if (e instanceof Refusal) return { error: e.message, refused: true };
    throw e;
  }
}
// SCROLL's, box's and viewport's answers are promises, which the others' plain objects pass through.
return JSON.stringify(await run(JSON.parse(request)));
)JS";

static QVariant toVariant(id obj)
{
    if (!obj || obj == [NSNull null])
        return QVariant::fromValue(nullptr);
    if ([obj isKindOfClass:[NSString class]])
        return QString::fromNSString(obj);
    if ([obj isKindOfClass:[NSNumber class]]) {
        if (CFGetTypeID((CFTypeRef)obj) == CFBooleanGetTypeID())
            return bool([obj boolValue]);
        return [obj doubleValue];
    }
    if ([obj isKindOfClass:[NSArray class]]) {
        QVariantList list;
        for (id item in (NSArray *)obj)
            list << toVariant(item);
        return list;
    }
    if ([obj isKindOfClass:[NSDictionary class]]) {
        QVariantMap map;
        NSDictionary *dict = obj;
        for (id key in dict)
            map.insert(QString::fromNSString([key description]), toVariant(dict[key]));
        return map;
    }
    if ([obj isKindOfClass:[NSDate class]])
        return QDateTime::fromNSDate(obj);
    return QString::fromNSString([obj description]);
}

// QML hands JavaScript objects to a QVariant parameter wrapped as QJSValue.
static QVariant unwrapJSValue(const QVariant &v)
{
    if (v.metaType() == QMetaType::fromType<QJSValue>())
        return v.value<QJSValue>().toVariant();
    return v;
}

static id fromVariant(const QVariant &value)
{
    const QVariant v = unwrapJSValue(value);
    switch (v.typeId()) {
    case QMetaType::Bool:
        return @(v.toBool());
    case QMetaType::Int: case QMetaType::LongLong: case QMetaType::UInt: case QMetaType::ULongLong:
        return @(v.toLongLong());
    case QMetaType::Double: case QMetaType::Float:
        return @(v.toDouble());
    case QMetaType::QString:
        return v.toString().toNSString();
    case QMetaType::QVariantList: {
        NSMutableArray *array = [NSMutableArray array];
        for (const QVariant &item : v.toList())
            [array addObject:fromVariant(item)];
        return array;
    }
    case QMetaType::QVariantMap: {
        NSMutableDictionary *dict = [NSMutableDictionary dictionary];
        const QVariantMap map = v.toMap();
        for (auto it = map.cbegin(); it != map.cend(); ++it)
            dict[it.key().toNSString()] = fromVariant(it.value());
        return dict;
    }
    default:
        if (!v.isValid() || v.isNull())
            return [NSNull null];
        return v.toString().toNSString();
    }
}

// The message of an error thrown in the page, else the error's description.
static QString errorText(NSError *error)
{
    if (!error)
        return QString();
    NSString *js = error.userInfo[@"WKJavaScriptExceptionMessage"];
    return QString::fromNSString([js isKindOfClass:[NSString class]] ? js : error.localizedDescription);
}

static QImage imageFromCG(CGImageRef cg)
{
    const size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    if (!w || !h)
        return QImage();
    QImage img(int(w), int(h), QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(img.bits(), w, h, 8, size_t(img.bytesPerLine()), space,
                                             kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGColorSpaceRelease(space);
    if (!ctx)
        return QImage();
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
    CGContextRelease(ctx);
    return img;
}

// Clears what lies outside a rounded rectangle the size of the image, of
// radius pixels.
static void cutCorners(QImage &img, qreal radius)
{
    if (img.isNull() || radius <= 0)
        return;
    QPainterPath outside;
    outside.addRect(img.rect());
    QPainterPath inside;
    inside.addRoundedRect(QRectF(img.rect()), radius, radius);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    p.setCompositionMode(QPainter::CompositionMode_Clear);
    p.fillPath(outside.subtracted(inside), Qt::transparent);
}

// At most `max` UTF-16 units and an ellipsis, never half a surrogate pair.
static QString clipped(const QString &text, int max)
{
    if (text.size() <= max)
        return text;
    QString s = text.left(max);
    if (s.at(s.size() - 1).isHighSurrogate())
        s.chop(1);
    return s + QStringLiteral("…");
}

// WebKit's own and private: its settings, each with a key, and turning one on
// for pages. Asked for before use.
@interface WKPreferences (CRTFeatures)
+ (NSArray *)_features;
- (void)_setEnabled:(BOOL)on forFeature:(id)feature;
@end

// WebKit's setting that a page waits for the GPU process without a time limit,
// or nil.
static id gpuWaitFeature()
{
    if (![WKPreferences respondsToSelector:@selector(_features)]
        || ![WKPreferences instancesRespondToSelector:@selector(_setEnabled:forFeature:)])
        return nil;
    for (id feature in [WKPreferences _features]) {
        if ([feature respondsToSelector:@selector(key)]
            && [[feature key] isEqual:@"ChildProcessDebuggabilityEnabled"])
            return [feature retain];
    }
    return nil;
}

// WebKit's own and private: the process a page runs in, and a delegate told of
// each thing the page loads or sends. Asked for before use.
@interface WKWebView (CRTProcess)
- (pid_t)_webProcessIdentifier;
- (void)_setResourceLoadDelegate:(id)delegate;
@end

// WebKit suspends the process of a page out of view, and with it all the page
// runs, its timers, workers and WebGL alike, but by itself only 8 minutes
// later (measured, macOS 26). This makes that SuspendAfterSeconds, for every
// page, so that which page runs is the app's to say: each is held (holdPage)
// but for one that is limited (updateLimit). No public setting does: this is
// WebKit's own for debugging, which it reads from the app's defaults once, so
// it is set before the first page is made. It is registered, not written.
// A page suspended as it waits for the GPU process finds, once it runs again,
// that the wait took longer than the 15 seconds WebKit gives it, and WebKit
// ends the GPU process as hung: every page in the app shares it, and loses its
// WebGL (measured: 4 of 54 returns to a WebGL game). So `preferences`, a
// page's, wait without a limit. False from a WebKit that cannot, or that does
// not say which process a page runs in: it keeps its 8 minutes.
static bool limitHiddenPages(WKPreferences *preferences)
{
    static const id feature = gpuWaitFeature();
    if (!feature || ![WKWebView instancesRespondToSelector:@selector(_webProcessIdentifier)])
        return false;
    [preferences _setEnabled:YES forFeature:feature];
    static bool registered = false;
    if (!registered) {
        registered = true;
        [NSUserDefaults.standardUserDefaults
            registerDefaults:@{@"DebugWebProcessSuspensionDelay": @(SuspendAfterSeconds)}];
    }
    return true;
}

static void setLoadDelegate(WKWebView *view, id delegate)
{
    if ([view respondsToSelector:@selector(_setResourceLoadDelegate:)])
        [view _setResourceLoadDelegate:delegate];
}

// The navigation delegate of a view given up (retireView): its page goes
// nowhere any more.
@interface CRTRetiredViewDelegate : NSObject <WKNavigationDelegate>
@end

@implementation CRTRetiredViewDelegate
- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler
{
    decisionHandler(WKNavigationActionPolicyCancel);
}
@end

void retireView(WKWebView *view)
{
    static CRTRetiredViewDelegate *const refuses = [[CRTRetiredViewDelegate alloc] init];   // no view retains it
    view.navigationDelegate = refuses;
    view.UIDelegate = nil;
    setLoadDelegate(view, nil);
    [view stopLoading];
}

// The CPU time a process has used, in seconds, or -1.
static double processCpuSeconds(pid_t pid)
{
    rusage_info_v0 usage;
    if (pid <= 0 || proc_pid_rusage(pid, RUSAGE_INFO_V0, reinterpret_cast<rusage_info_t *>(&usage)) != 0)
        return -1;
    static const double tick = [] {   // its times are in the machine's ticks
        mach_timebase_info_data_t base;
        mach_timebase_info(&base);
        return double(base.numer) / base.denom / 1e9;
    }();
    return double(usage.ri_user_time + usage.ri_system_time) * tick;
}

// The item's view, made with `config`, and what watches it: all that a browser
// pane's page and one of the app's own have in common.
void NativeWebView::makeView(WKWebViewConfiguration *config)
{
    setFlag(ItemHasContents, true);
    m_contentController = [config.userContentController retain];
    m_webView = [[CRTWebView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100) configuration:config];
    m_webView->owner = this;
    // Shown once it is placed over the item in a window.
    m_webView.hidden = YES;
    m_bridge = [[CRTWebViewBridge alloc] initWithOwner:this webView:m_webView];
}

NativeWebView::NativeWebView(WKWebViewConfiguration *config, QQuickItem *parent)
    : QQuickItem(parent), m_ownPage(true)
{
    @autoreleasepool {
        makeView(config);
    }
}

WKWebView *NativeWebView::webView() const
{
    return m_webView;
}

NativeWebView::NativeWebView(QQuickItem *parent)
    : QQuickItem(parent)
{
    @autoreleasepool {
        WKWebViewConfiguration *config = [[[WKWebViewConfiguration alloc] init] autorelease];
        m_canLimit = limitHiddenPages(config.preferences);
        config.applicationNameForUserAgent = userAgentApplicationName();
        // A page opens a window only on the person's click or key, as in
        // Safari: WebKit lets any script open one by default on macOS, and
        // each now opens one over the pane (CRTWebPopup). WebKit runs the
        // page code of an AI tool's actions as a click's (measured: a
        // window.open from evaluateJavaScript or callAsyncJavaScript opens;
        // one at load, or 1.5 s after, does not).
        config.preferences.javaScriptCanOpenWindowsAutomatically = NO;
        if (s_privateBrowsing) {
            if (!s_privateStore)
                s_privateStore = [[WKWebsiteDataStore nonPersistentDataStore] retain];
            config.websiteDataStore = s_privateStore;
            m_private = true;
            ++s_privateViews;
        }
        WKUserContentController *controller = config.userContentController;
        WKUserScript *script = [[[WKUserScript alloc] initWithSource:ConsoleScript
                                                       injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                                    forMainFrameOnly:NO] autorelease];
        [controller addUserScript:script];
        script = [[[WKUserScript alloc] initWithSource:UrlLengthScript
                                         injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                      forMainFrameOnly:NO] autorelease];
        [controller addUserScript:script];
        [config setURLSchemeHandler:appScheme() forURLScheme:AppScheme];

        makeView(config);
        m_webView.inspectable = YES;
        // Pinch and smart zoom, as in Safari: off by default on macOS. The
        // gestures go to the view under the pointer, this one, before Qt's
        // view under it sees them; while the page is frozen the view is
        // hidden and takes none.
        m_webView.allowsMagnification = YES;
        [controller addScriptMessageHandler:m_bridge name:ConsoleHandlerName];   // retains m_bridge
        [controller addScriptMessageHandlerWithReply:m_bridge
                                        contentWorld:[WKContentWorld worldWithName:BookmarksWorldName]
                                                name:BookmarksHandlerName];   // retains m_bridge
        m_webView.navigationDelegate = m_bridge;
        m_webView.UIDelegate = m_bridge;
        setLoadDelegate(m_webView, m_bridge);
    }
    s_liveViews.insert(this);
    compileBlockList();
}

NativeWebView::~NativeWebView()
{
    @autoreleasepool {
        m_tearingDown = true;
        s_liveViews.remove(this);
        // The windows the page opened close with it, before the controller
        // their pages share is emptied.
        if (NSMutableArray *popups = m_popups) {
            m_popups = nil;
            for (CRTWebPopup *popup in popups) {
                popup->owner = nullptr;
                [popup close];
            }
            [popups release];
        }
        // Before WebKit is taken down: releasing the view can call pending
        // completion handlers, which must then find no action left to answer.
        abandonActions();
        // WebKit wants every dialog and file chooser answered: as Cancel,
        // their sheets ended.
        dismissDialog();
        cancelFileChooser();
        // The frameSwapped connection has the window as its context, so it
        // outlives this item unless it is cut here.
        for (const auto &c : std::as_const(m_windowConnections))
            disconnect(c);
        for (const auto &c : std::as_const(m_ancestorConnections))
            disconnect(c);

        m_webView->owner = nullptr;
        [m_contentController removeAllScriptMessageHandlers];
        [m_contentController removeAllUserScripts];
        [m_contentController removeAllContentRuleLists];
        [m_bridge detach];
        retireView(m_webView);
        releaseKeyboard();   // else the window itself is left with the keyboard
        [m_webView removeFromSuperview];
        [m_webView release];
        m_webView = nil;
        [m_loginFrames release];
        m_loginFrames = nil;
        [m_discardedState release];
        m_discardedState = nil;
        [m_contentController release];
        m_contentController = nil;
        [m_bridge release];
        m_bridge = nil;
        // The last private page gone: what the private pages kept goes too.
        if (m_private && --s_privateViews == 0) {
            [s_privateStore release];
            s_privateStore = nil;
        }
    }
}

// ---- properties -----------------------------------------------------------

void NativeWebView::setUrl(const QUrl &url)
{
    // A page given up loads again first, so that its history stays. A waiting
    // dialog is answered as Cancel first, as the load would wait for it
    // (measured).
    if (url.isValid() && !url.isEmpty()) {
        restorePage();
        dismissDialog();
    }
    [startLoad(url) release];
}

// The load that started, retained for the caller to release, or nil when it
// is held back for the block list (or the address is not one).
WKNavigation *NativeWebView::startLoad(const QUrl &url)
{
    if (!url.isValid() || url.isEmpty())
        return nil;
    // Blocking on, and the list not ready yet: loaded once it is
    // (blockListSettled), so the first page is blocked as the others are.
    if (m_contentBlocking && s_blockListState == BlockListState::Compiling) {
        m_deferredUrl = url;
        return nil;
    }
    m_deferredUrl = QUrl();
    return load(url);
}

// Returns the load's navigation retained, for the caller to release: the pool
// here drains before the caller could retain it.
WKNavigation *NativeWebView::load(const QUrl &url)
{
    @autoreleasepool {
        willNavigate(AppPageNavigation::Load, url.toNSURL());
        WKNavigation *navigation;
        if (url.isLocalFile()) {
            NSURL *file = url.toNSURL();
            NSURL *folder = QUrl::fromLocalFile(QFileInfo(url.toLocalFile()).absolutePath()).toNSURL();
            navigation = [m_webView loadFileURL:file allowingReadAccessToURL:folder];
        } else {
            navigation = [m_webView loadRequest:[NSURLRequest requestWithURL:url.toNSURL()]];
        }
        navigation.crtSentFrom = [NSNull null];
        return [navigation retain];
    }
}

// Loads the address held back for the block list, if there is one, unless it
// must wait for the list still (startLoad). A waiting dialog is answered as
// Cancel first, as setUrl does: the page shown can have opened one while the
// load was held back, and the load would wait for it.
void NativeWebView::loadDeferredUrl()
{
    if (!m_deferredUrl.isValid())
        return;
    dismissDialog();
    const QUrl url = m_deferredUrl;   // a copy: startLoad clears m_deferredUrl before it loads
    [startLoad(url) release];
}

void NativeWebView::setContentBlocking(bool on)
{
    if (on == m_contentBlocking)
        return;
    m_contentBlocking = on;
    applyContentBlocking();
    // A load held back for the list goes ahead, unless blocking is on and the
    // list still compiles; else the page shown reloads, so that what it shows
    // follows the switch. It reloads as the person's reload() does, a waiting
    // dialog answered as Cancel first, or the reload would wait for it. A
    // first page still loading is left to load, by the rules just set: with
    // none shown there is nothing to reload, and to try would take the leave
    // of one of the app's own pages (willNavigate), which then stays blank.
    if (m_deferredUrl.isValid()) {
        loadDeferredUrl();
    } else {
        @autoreleasepool {
            if (m_webView.URL && m_webView.backForwardList.currentItem)
                reload();
        }
    }
    emit contentBlockingChanged();
}

// Adds the list to this page's rules, or takes it away, as contentBlocking
// says. Until the list is ready there is nothing to add.
void NativeWebView::applyContentBlocking()
{
    @autoreleasepool {
        const bool want = m_contentBlocking && s_blockList;
        if (want == m_blockListAdded)
            return;
        if (want)
            [m_contentController addContentRuleList:s_blockList];
        else
            [m_contentController removeContentRuleList:s_blockList];
        m_blockListAdded = want;
    }
}

void NativeWebView::compileBlockList()
{
    if (s_blockListState != BlockListState::NotStarted)
        return;
    const QByteArray rules = blockListRules();
    if (rules.isEmpty()) {
        qWarning("NativeWebView: the browser block list could not be read");
        s_blockListState = BlockListState::Failed;
        return;
    }
    s_blockListState = BlockListState::Compiling;
    @autoreleasepool {
        NSString *json = [[[NSString alloc] initWithBytes:rules.constData() length:NSUInteger(rules.size())
                                                 encoding:NSUTF8StringEncoding] autorelease];
        [[WKContentRuleListStore defaultStore]
            compileContentRuleListForIdentifier:@"CRTPlusBlockList"
                         encodedContentRuleList:json
                              completionHandler:^(WKContentRuleList *list, NSError *error) {
            @autoreleasepool {
                if (list) {
                    s_blockList = [list retain];
                    s_blockListState = BlockListState::Ready;
                } else {
                    qWarning("NativeWebView: the browser block list did not compile: %s",
                             qPrintable(QString::fromNSString(error.localizedDescription)));
                    s_blockListState = BlockListState::Failed;
                }
                blockListSettled();
            }
        }];
    }
}

// The list ready or failed: every page takes it as it wants it, and a page
// held back for it is loaded now.
void NativeWebView::blockListSettled()
{
    const QList<NativeWebView *> views = s_liveViews.values();
    for (NativeWebView *view : views) {
        if (!s_liveViews.contains(view))
            continue;
        view->applyContentBlocking();
        view->loadDeferredUrl();
    }
}

bool NativeWebView::inspectable() const
{
    return m_webView.inspectable;
}

void NativeWebView::setInspectable(bool on)
{
    @autoreleasepool {
        if (bool(m_webView.inspectable) == on)
            return;
        m_webView.inspectable = on;
    }
    emit inspectableChanged();
}

void NativeWebView::setNativeOpacity(qreal opacity)
{
    if (qIsNaN(opacity))
        return;
    opacity = qBound<qreal>(0.0, opacity, 1.0);
    if (qFuzzyCompare(1.0 + opacity, 1.0 + m_nativeOpacity))
        return;
    m_nativeOpacity = opacity;
    @autoreleasepool {
        m_webView.alphaValue = CGFloat(opacity);
        for (CRTWebPopup *popup in m_popups)
            [popup matchOpacity:CGFloat(opacity) cornerRadius:CGFloat(m_cornerRadius)];
    }
    update();   // the frozen picture, if any
    emit nativeOpacityChanged();
}

void NativeWebView::setFixedViewport(const QSize &size)
{
    const auto side = [](int v) {
        return v >= int(BROWSER_VIEWPORT_MIN_SIDE) && v <= int(BROWSER_VIEWPORT_MAX_SIDE);
    };
    const bool none = size.width() < 0 && size.height() < 0;
    if (!none && !(side(size.width()) && side(size.height())))
        return;
    const QSize viewport = none ? QSize() : size;
    if (viewport == m_viewport)
        return;
    m_viewport = viewport;
    syncNativeFrame();
    update();   // the frozen picture's place
    emit fixedViewportChanged();
}

void NativeWebView::setDefaultZoom(qreal zoom)
{
    if (qIsNaN(zoom))
        return;
    zoom = qBound<qreal>(0.5, zoom, 3.0);
    if (qFuzzyCompare(zoom, m_defaultZoom))
        return;
    m_defaultZoom = zoom;
    syncNativeFrame();
    emit defaultZoomChanged();
}

// The native view's corners, cut as the pane's are (cornerRadius).
static void roundCorners(NSView *view, qreal radius)
{
    view.wantsLayer = YES;
    view.layer.cornerRadius = CGFloat(radius);
    view.layer.masksToBounds = radius > 0;
}

void NativeWebView::setCornerRadius(qreal radius)
{
    if (qIsNaN(radius))
        return;
    radius = qMax<qreal>(0.0, radius);
    if (qFuzzyCompare(1.0 + radius, 1.0 + m_cornerRadius))
        return;
    m_cornerRadius = radius;
    @autoreleasepool {
        roundCorners(m_webView, radius);
        for (CRTWebPopup *popup in m_popups)
            [popup matchOpacity:CGFloat(m_nativeOpacity) cornerRadius:CGFloat(radius)];
    }
    emit cornerRadiusChanged();
}

// Read as AppKit hit-tests the page and hands it a press (CRTWebView). The
// cursor follows a change of layout under a pointer that is still.
void NativeWebView::setOptionGripAreas(const QVariantList &areas)
{
    if (areas == m_optionGripAreas)
        return;
    m_optionGripAreas = areas;
    @autoreleasepool {
        [m_webView gripCursorSoon];
    }
    emit optionGripAreasChanged();
}

void NativeWebView::nativeStateChanged()
{
    // A page given up keeps what it was: the view in its place has no page.
    if (m_discardedState)
        return;
    // The page's process ended, as in a crash, and its login fields with it:
    // WebKit loads the page again by itself, or leaves the view without one,
    // and either way changes one of observedKeys at once (measured).
    if ([m_webView respondsToSelector:@selector(_webProcessIdentifier)] && ![m_webView _webProcessIdentifier])
        nativeForgetLoginFields();
    const QUrl u = QUrl::fromNSURL(m_webView.URL);
    QString t = QString::fromNSString(m_webView.title ? m_webView.title : @"");
    // Loading again, it keeps its title until the load brings it (measured:
    // empty for its first 87 ms).
    if (m_restoring && t.isEmpty())
        t = m_title;
    const bool l = m_webView.loading, b = m_webView.canGoBack, f = m_webView.canGoForward;
    // The bookmarks manager named: shown, or soon may be. Its script runs as
    // `url` comes to name it, so that a manager still shown after a load
    // meant to replace it ended without doing so asks for the bookmarks
    // again, which may have changed meanwhile.
    const bool bookmarks = isBookmarksUrl(m_webView.URL);
    if (bookmarks) {
        bookmarksMayShow();
        if (!m_bookmarksShown)
            runBookmarksScript();
    }
    if (u != m_url || bookmarks != m_bookmarksShown) { m_url = u; m_bookmarksShown = bookmarks; emit urlChanged(); }
    if (t != m_title) { m_title = t; emit titleChanged(); }
    if (l != m_loading) { m_loading = l; emit loadingChanged(); }
    if (b != m_canGoBack) { m_canGoBack = b; emit canGoBackChanged(); }
    if (f != m_canGoForward) { m_canGoForward = f; emit canGoForwardChanged(); }
}

void NativeWebView::nativeConsoleMessage(const QString &level, const QString &text)
{
    static const QStringList levels = {QStringLiteral("log"), QStringLiteral("info"), QStringLiteral("warn"),
                                       QStringLiteral("error"), QStringLiteral("debug")};
    ConsoleEntry entry;
    entry.level = levels.contains(level) ? level : QStringLiteral("log");
    entry.text = clipped(text, MaxConsoleTextLength);
    addConsoleEntry(std::move(entry));
}

void NativeWebView::addConsoleEntry(ConsoleEntry entry)
{
    entry.time = QDateTime::currentDateTime();
    m_console.append(std::move(entry));
    while (m_console.size() > MaxConsoleEntries)
        m_console.removeFirst();
}

// The address without what is never sent or is a secret in itself: the
// fragment, and a user name and password. The query is kept: it is often what
// went wrong, and whoever reads the console can read the page's addresses
// anyway.
static QString networkUrl(const QString &text)
{
    QUrl url(text);
    QString out = text;
    if (url.isValid() && !url.scheme().isEmpty()) {
        url.setUserInfo(QString());
        url.setFragment(QString());
        out = url.toString(QUrl::FullyEncoded);
    } else {
        out = text.section(QLatin1Char('#'), 0, 0);
    }
    return clipped(out, MaxNetworkUrlLength);
}

void NativeWebView::nativeNetworkFailure(const QString &method, const QString &url, int status, const QString &error,
                                         const QString &type)
{
    ConsoleEntry entry;
    entry.level = QStringLiteral("network");
    entry.method = method.left(MaxNetworkFieldLength);
    entry.url = networkUrl(url);
    entry.status = status;
    if (!status)
        entry.error = error.isEmpty() ? QStringLiteral("failed") : clipped(error, MaxNetworkErrorLength);
    entry.type = type.left(MaxNetworkFieldLength);
    // "GET https://example.com/a.js 404 (script)", "https://x/b.png failed: … (img)"
    entry.text = (entry.method.isEmpty() ? QString() : entry.method + QLatin1Char(' ')) + entry.url
               + (status ? QLatin1Char(' ') + QString::number(status) : QStringLiteral(" failed: ") + entry.error)
               + (entry.type.isEmpty() ? QString() : QStringLiteral(" (") + entry.type + QLatin1Char(')'));
    addConsoleEntry(std::move(entry));
}

// A network entry's own fields, those known, as `put(key, value)`.
template <typename Put>
static void putNetworkFields(const QString &method, const QString &url, int status, const QString &error,
                             const QString &type, Put put)
{
    if (!method.isEmpty())
        put(QStringLiteral("method"), QVariant(method));
    put(QStringLiteral("url"), QVariant(url));
    if (status)
        put(QStringLiteral("status"), QVariant(status));
    else
        put(QStringLiteral("error"), QVariant(error));
    if (!type.isEmpty())
        put(QStringLiteral("type"), QVariant(type));
}

QVariantList NativeWebView::consoleMessages()
{
    QVariantList list;
    list.reserve(m_console.size());
    for (const ConsoleEntry &e : std::as_const(m_console)) {
        QVariantMap m{{QStringLiteral("level"), e.level}, {QStringLiteral("text"), e.text},
                      {QStringLiteral("time"), e.time}};
        if (e.level == QLatin1String("network"))
            putNetworkFields(e.method, e.url, e.status, e.error, e.type,
                             [&m](const QString &k, const QVariant &v) { m.insert(k, v); });
        list << m;
    }
    m_console.clear();
    return list;
}

void NativeWebView::nativeLoadFailed(const QUrl &url, const QString &error)
{
    nativeNetworkFailure(QString(), url.toString(QUrl::FullyEncoded), 0, error, QStringLiteral("document"));
    emit loadFailed(url, error);
}

void NativeWebView::nativeFirstResponder(bool is)
{
    if (m_tearingDown)
        return;
    guardKeyboard(is);
    if (is)
        nativeBecameFirstResponder();
    else if (!m_releasingKeyboard)
        // Qt's requestActivate() gives its own view the keyboard, though this
        // item still has the focus: given back. Not from another view, such as
        // the page the person clicked in. Queued: which one has it is known
        // only after the change.
        QMetaObject::invokeMethod(this, [this] {
            if (!m_tearingDown && m_webView.superview && m_webView.window.firstResponder == m_webView.superview)
                syncKeyboard();
        }, Qt::QueuedConnection);
}

// The page took the keyboard, or a window it opened did, its page or its
// address (nativeFirstResponder, CRTPopupAddressField).
void NativeWebView::nativeBecameFirstResponder()
{
    if (m_tearingDown)
        return;
    // A dialog the page opened, or another app it asked for, while it did not
    // have the keyboard shows now, whoever gave it the keyboard. Queued, as is
    // the signal: not inside AppKit's first-responder change. All are dropped
    // if the item is destroyed before they are delivered.
    if (m_dialog && !m_dialog->sheet)
        QMetaObject::invokeMethod(this, &NativeWebView::showDialogSheet, Qt::QueuedConnection);
    if (m_appQuestion && !m_appQuestion->sheetParent)
        QMetaObject::invokeMethod(this, &NativeWebView::showAppQuestion, Qt::QueuedConnection);
    if (m_takingKeyboard)
        return;
    QMetaObject::invokeMethod(this, &NativeWebView::pageFocused, Qt::QueuedConnection);
}

// ---- keyboard: the page has it only while this item has active focus -------

// The page, or a window it opened (CRTWebPopup).
bool NativeWebView::pageHasKeyboard() const
{
    NSResponder *r = m_webView.window.firstResponder;
    if (r && (r == m_webView || ([r isKindOfClass:[NSView class]] && [(NSView *)r isDescendantOf:m_webView])))
        return true;
    for (CRTWebPopup *popup in m_popups) {
        if ([popup hasKeyboard])
            return true;
    }
    return false;
}

// The page's view, or that of a window it opened: not such a window's address.
bool NativeWebView::viewHasKeyboard() const
{
    const auto has = [](NSView *view) {
        NSResponder *r = view.window.firstResponder;
        return [r isKindOfClass:[NSView class]] && [(NSView *)r isDescendantOf:view];
    };
    if (has(m_webView))
        return true;
    for (CRTWebPopup *popup in m_popups) {
        if (has(popup.webView))
            return true;
    }
    return false;
}

void NativeWebView::releaseKeyboard()
{
    @autoreleasepool {
        NSView *host = m_webView.superview;
        if (!host || !pageHasKeyboard())
            return;
        if (m_frozen) {
            m_hadKeyboard = m_webView;
            for (CRTWebPopup *popup in m_popups) {
                if ([popup hasKeyboard])
                    m_hadKeyboard = popup.webView;
            }
        }
        m_releasingKeyboard = true;
        [m_webView.window makeFirstResponder:host];
        m_releasingKeyboard = false;
    }
}

// WebKit's own and private: whether a page's script is kept from taking the
// keyboard. Asked for before use.
@interface WKWebView (CRTKeyboard)
- (void)_setShouldSuppressFirstResponderChanges:(BOOL)suppress;
@end

// While the page is out of view, or an AI tool uses it (guardKeyboard): its
// script, the tool's actions, or the script of a window it opened would take
// the keyboard from what the person is at as they focus a field (measured).
// The field is still the page's focused one, and gets the typing once the page
// is given the keyboard, as by the person's click. A page that has the
// keyboard keeps it.
void NativeWebView::keepFromKeyboard(bool on)
{
    if (![m_webView respondsToSelector:@selector(_setShouldSuppressFirstResponderChanges:)])
        return;
    [m_webView _setShouldSuppressFirstResponderChanges:on];
    for (CRTWebPopup *popup in m_popups)
        [popup.webView _setShouldSuppressFirstResponderChanges:on];
}

// An AI tool's use does not count while the person is at the page: they have
// clicked or typed in it, or in a window it opened, since the tool's last
// action began, and the view of one of them has the keyboard (`held`). Their
// scripts may then hand it from one to the other, as a window does whose button
// focuses a field of the page. Decided as that view gives it up, not once it
// has: a page that takes the focus back as it loses it would take it from the
// terminal the person goes to.
void NativeWebView::guardKeyboard(bool held)
{
    const bool away = m_webView.hidden || m_webView->offWindow;
    keepFromKeyboard(away || (m_inUse && !(m_personActed && held)));
}

// Coalesced and run from the event loop: QML often moves focus in steps within
// one turn (a pane's focus scope, then the item in it), and the page should
// not lose and regain the keyboard on the way.
void NativeWebView::scheduleKeyboardSync()
{
    if (m_keyboardSyncPending || m_tearingDown)
        return;
    m_keyboardSyncPending = true;
    QMetaObject::invokeMethod(this, [this] {
        m_keyboardSyncPending = false;
        syncKeyboard();
    }, Qt::QueuedConnection);
}

void NativeWebView::syncKeyboard()
{
    @autoreleasepool {
        QQuickWindow *w = window();
        NSWindow *nsWindow = m_webView.window;
        if (!w || !nsWindow)
            return;
        // No focused item at all (as in a window that has not had focus yet)
        // means no other item has taken the typing either, so leave the page
        // as it is and decide again when focus lands somewhere.
        QQuickItem *focused = w->activeFocusItem();
        if (!focused)
            return;
        if (focused != this) {
            releaseKeyboard();
        } else if (!m_webView.hidden && !m_webView->offWindow && !pageHasKeyboard()) {
            // The newest window the page opened, over it, else the page; but
            // after a freeze the one of them that had it, if still there.
            CRTWebPopup *top = m_popups.lastObject;
            WKWebView *view = top && m_hadKeyboard != m_webView ? top.webView : m_webView;
            for (CRTWebPopup *popup in m_popups) {
                if (popup.webView == m_hadKeyboard)
                    view = popup.webView;
            }
            m_takingKeyboard = true;
            [nsWindow makeFirstResponder:view];
            m_takingKeyboard = false;
        }
        if (!m_frozen)
            m_hadKeyboard = nullptr;
    }
}

// ---- helpers for the page's dialogs and AI tools' actions -----------------

// Milliseconds on a clock that only goes forward. Main thread only.
static qint64 monotonicMs()
{
    static QElapsedTimer clock;
    if (!clock.isValid())
        clock.start();
    return clock.elapsed();
}

// Actions whose page script can run the page's own code with a click's leave
// to open things, a file chooser among them: through events they fire, or as
// EVAL's script.
static bool runsPageCode(int action)
{
    return action == BROWSER_CLICK || action == BROWSER_TYPE || action == BROWSER_PRESS || action == BROWSER_SELECT
        || action == BROWSER_EVAL || action == BROWSER_UPLOAD;
}

// ---- passwords: AppKit's AutoFill for the page's login fields --------------

// The Edit > AutoFill > Passwords… item AppKit adds to the menu bar, or nil.
// Found by its action, as its title is translated. That action is AppKit's
// own and private: it is only compared here, and fillPasswordsWhenReady sends
// it from the item, as the menu does, so a macOS that renames it leaves no
// item to find rather than a message nothing answers. AppKit adds the
// AutoFill submenu to every menu bar as it is set, the item with no target of
// its own (measured, macOS 26).
static NSMenuItem *autoFillPasswordsItem(NSMenu *menu)
{
    static const SEL action = NSSelectorFromString(@"_handleInsertFromPasswordsCommand:");
    for (NSMenuItem *item in menu.itemArray) {
        if (item.action == action)
            return item;
        if (NSMenuItem *found = item.submenu ? autoFillPasswordsItem(item.submenu) : nil)
            return found;
    }
    return nil;
}

// WebKit's own and private: which frame a WKFrameInfo is of, and the process it
// runs in; and a script run in a frame without a click's leave to open things.
// evaluateJavaScript:inFrame: gives a page that leave, and then takes it away,
// the person's own with it: a sign-in button that opens its window a moment
// after their click could no longer (measured). Asked for before use.
@interface WKFrameInfo (CRTLogin)
- (NSObject *)_handle;
- (pid_t)_processIdentifier;
@end
@interface WKWebView (CRTLogin)
- (void)_evaluateJavaScript:(NSString *)script withSourceURL:(NSURL *)url inFrame:(WKFrameInfo *)frame
             inContentWorld:(WKContentWorld *)world withUserGesture:(BOOL)gesture
          completionHandler:(void (^)(id answer, NSError *error))completionHandler;
@end

// A frame of the page, not the main one, whose script said it shows a login
// field: `shown` once checkLoginFrames found that it is there and can be seen.
@interface CRTLoginFrame : NSObject {
  @public
    WKFrameInfo *info;   // as WebKit gave it with the frame's message; retained
    BOOL shown;
    BOOL pagesHost;      // of the host the page's address names
}
@end

@implementation CRTLoginFrame
- (void)dealloc
{
    [info release];
    [super dealloc];
}
@end

// The origin of the document a frame had as WebKit gave `frame`, written as the
// document's own script reads it (self.origin).
static QString frameOrigin(WKFrameInfo *frame)
{
    WKSecurityOrigin *origin = frame.securityOrigin;
    NSString *port = origin.port ? [NSString stringWithFormat:@":%ld", long(origin.port)] : @"";
    return QString::fromNSString([NSString stringWithFormat:@"%@://%@%@", origin.protocol, origin.host, port]);
}

// What a frame's script says of its login fields (ConsoleScript), or any script
// of the page in its place: so which frame it is, and of what host, is WebKit's
// word alone. A frame other than the main one is asked after before it counts
// (checkLoginFrames), and the others again with it: the message may be that one
// of them has gone.
void NativeWebView::nativeLoginField(WKFrameInfo *frame, bool shown)
{
    if (m_tearingDown)
        return;
    @autoreleasepool {
        if (frame.isMainFrame) {
            // The page left for one of another site goes on a moment in its own
            // process, and what it posts still comes (measured).
            if ([frame respondsToSelector:@selector(_processIdentifier)]
                && [m_webView respondsToSelector:@selector(_webProcessIdentifier)]
                && frame._processIdentifier != [m_webView _webProcessIdentifier])
                return;
            m_mainLoginShown = shown;
        } else if ([frame respondsToSelector:@selector(_handle)]
                   && [m_webView respondsToSelector:@selector(_evaluateJavaScript:withSourceURL:inFrame:
                                                                  inContentWorld:withUserGesture:completionHandler:)]) {
            if (!m_loginFrames)
                m_loginFrames = [[NSMutableArray alloc] init];
            const NSUInteger at = [m_loginFrames indexOfObjectPassingTest:^BOOL(CRTLoginFrame *f, NSUInteger, BOOL *) {
                return [f->info._handle isEqual:frame._handle];
            }];
            CRTLoginFrame *known = at == NSNotFound ? nil : [m_loginFrames objectAtIndex:at];
            NSString *scheme = frame.securityOrigin.protocol;
            if (shown && ([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"])) {
                // A new one in the place of one known, not that one changed: a
                // check under way may be asking after the document it had.
                CRTLoginFrame *now = [[[CRTLoginFrame alloc] init] autorelease];
                now->info = [frame retain];
                if (known && frameOrigin(known->info) == frameOrigin(frame)) {
                    now->shown = known->shown;
                    now->pagesHost = known->pagesHost;
                }
                if (known)
                    [m_loginFrames replaceObjectAtIndex:at withObject:now];
                else if (m_loginFrames.count < MaxLoginFrames)
                    [m_loginFrames addObject:now];
            } else if (known) {
                [m_loginFrames removeObjectAtIndex:at];
            }
        }
    }
    checkLoginFramesSoon();
    updateLoginField();
}

// Another page took the place of the one shown, its process ended, or it was
// given up: what its frames said no longer counts, nor what a check finds that
// is under way.
void NativeWebView::nativeForgetLoginFields()
{
    if (m_tearingDown)
        return;
    m_mainLoginShown = false;
    [m_loginFrames removeAllObjects];
    ++m_loginCheckSerial;
    m_loginCheckUnderway = false;
    m_loginCheckAgain = false;
    updateLoginField();
}

void NativeWebView::checkLoginFramesSoon()
{
    if (!m_loginFrames.count)
        return;
    if (m_loginCheckUnderway) {
        m_loginCheckAgain = true;
        return;
    }
    m_loginCheckUnderway = true;
    QTimer::singleShot(LoginCheckMs, this, [this, serial = m_loginCheckSerial] {
        if (serial == m_loginCheckSerial)
            checkLoginFrames();
    });
}

// What LoginFrameScript answers of `frame`, nil for the main one; empty when it
// is there no more.
static void askLoginFrame(WKWebView *view, WKFrameInfo *frame, void (^then)(const QVariantMap &answer))
{
    [view _evaluateJavaScript:LoginFrameScript withSourceURL:nil inFrame:frame
               inContentWorld:[WKContentWorld worldWithName:AgentWorldName] withUserGesture:NO
            completionHandler:^(id answer, NSError *error) {
        then(error ? QVariantMap() : toVariant(answer).toMap());
    }];
}

// Asks after each frame that said it shows a login field, as one removed says
// nothing, nor does one hidden: the main frame which of its frames are shown,
// then each of those whether it is still there, with a document of the origin
// it had, and can be seen. One whose document is of another origin goes: the
// new one's script tells its own fields. What cannot be told is whether a frame
// between the two, of another origin than the one within it, hides that one
// while keeping its size.
void NativeWebView::checkLoginFrames()
{
    m_loginCheckAgain = false;
    const quint64 serial = m_loginCheckSerial;
    QPointer<NativeWebView> self(this);
    @autoreleasepool {
        askLoginFrame(m_webView, nil, ^(const QVariantMap &page) {
            if (!self || self->m_tearingDown || serial != self->m_loginCheckSerial)
                return;
            const QVariantList shown = page.value(QStringLiteral("frames")).toList();
            const QString host = page.value(QStringLiteral("host")).toString();
            NSArray *frames = [[self->m_loginFrames copy] autorelease];
            __block NSUInteger left = frames.count;
            if (!left)
                self->loginFramesChecked();
            for (CRTLoginFrame *frame in frames) {
                askLoginFrame(self->m_webView, frame->info, ^(const QVariantMap &at) {
                    if (!self || self->m_tearingDown || serial != self->m_loginCheckSerial)
                        return;
                    if (at.value(QStringLiteral("origin")).toString() == frameOrigin(frame->info)) {
                        const int place = at.value(QStringLiteral("place")).toInt();
                        frame->shown = at.value(QStringLiteral("shown")).toBool()
                                       && (place < 0 || place >= shown.size() || shown.at(place).toBool());
                        frame->pagesHost = host == QString::fromNSString(frame->info.securityOrigin.host);
                    } else {
                        [self->m_loginFrames removeObjectIdenticalTo:frame];
                    }
                    if (!--left)
                        self->loginFramesChecked();
                });
            }
        });
    }
}

void NativeWebView::loginFramesChecked()
{
    m_loginCheckUnderway = false;
    if (m_loginCheckAgain)
        checkLoginFramesSoon();
    updateLoginField();
}

// The frame whose login field counts while the main frame shows none: the first
// to say so that is of the page's host, else the first; nil when there is none.
CRTLoginFrame *NativeWebView::loginFrame() const
{
    CRTLoginFrame *first = nil;
    for (CRTLoginFrame *frame in m_loginFrames) {
        if (frame->shown && frame->pagesHost)
            return frame;
        if (frame->shown && !first)
            first = frame;
    }
    return first;
}

void NativeWebView::updateLoginField()
{
    // Looked for each time, not once: each window has a menu bar of its own,
    // and the app's is the key window's.
    bool canFill = false;
    bool shown = m_mainLoginShown;
    QString host;
    @autoreleasepool {
        canFill = autoFillPasswordsItem(NSApp.mainMenu) != nil;
        if (CRTLoginFrame *frame = shown ? nil : loginFrame()) {
            shown = true;
            if (!frame->pagesHost)
                host = QString::fromNSString(frame->info.securityOrigin.host);
        }
    }
    if (canFill != m_canFillPasswords) {
        m_canFillPasswords = canFill;
        emit canFillPasswordsChanged();
    }
    if (shown != m_loginFieldShown || host != m_loginFrameHost) {
        m_loginFieldShown = shown;
        m_loginFrameHost = host;
        emit loginFieldShownChanged();
    }
}

// The page's login field takes the focus (LoginFocusScript), the main frame's
// or, when that shows none, that of the frame loginFrameHost goes by; once it
// has, fillPasswordsWhenReady performs the AutoFill item: the view is the
// window's text input for a field in any frame, of another origin too
// (measured). Only the newest fill goes on (m_lastFillSerial).
void NativeWebView::fillPasswords()
{
    if (m_tearingDown)
        return;
    @autoreleasepool {
        if (!m_webView.window || !autoFillPasswordsItem(NSApp.mainMenu))
            return;
        // The page takes the keyboard, as a click in it gives it: AutoFill
        // fills the window's text input.
        forceActiveFocus();
        syncKeyboard();
        const quint64 serial = ++m_lastFillSerial;
        CRTLoginFrame *frame = m_mainLoginShown ? nil : loginFrame();
        NSString *origin = frame ? frameOrigin(frame->info).toNSString() : nil;
        QPointer<NativeWebView> self(this);
        [m_webView evaluateJavaScript:LoginFocusScript inFrame:frame ? frame->info : nil
                       inContentWorld:[WKContentWorld worldWithName:AgentWorldName]
                    completionHandler:^(id focused, NSError *error) {
            // Nothing more when no field took the focus, the script did not
            // run, or the item has gone; nor when the frame shows a document of
            // another origin now, whose host the person was not told.
            if (!self)
                return;
            if (error || ![focused isKindOfClass:[NSString class]] || ![focused length]
                || (origin && ![focused isEqualToString:origin])) {
                self->checkLoginFramesSoon();
                return;
            }
            // From a window the page opened too, which the field's focus alone
            // does not take while an AI tool uses the page (keepFromKeyboard).
            if (self->pageHasKeyboard()) {
                self->m_takingKeyboard = true;
                [self->m_webView.window makeFirstResponder:self->m_webView];
                self->m_takingKeyboard = false;
            }
            self->fillPasswordsWhenReady(serial, monotonicMs() + FillWaitMs);
        }];
    }
}

// Performs the AutoFill item once the page's field is the text input AppKit
// fills: the current one, which is none of the page's until WebKit makes the
// focused field so (FillWaitMs). Sent as the menu sends it, the item's own
// action to its own target: performActionForItemAtIndex: sends nothing here,
// as AppKit enables the item only once a menu has begun tracking (measured).
// Given up at `deadlineMs`, as a newer fill starts, and as the item goes (the
// timer's context).
void NativeWebView::fillPasswordsWhenReady(quint64 serial, qint64 deadlineMs)
{
    if (m_tearingDown || serial != m_lastFillSerial)
        return;
    @autoreleasepool {
        if ([NSTextInputContext currentInputContext].client == (id)m_webView) {
            if (NSMenuItem *item = autoFillPasswordsItem(NSApp.mainMenu))
                [NSApp sendAction:item.action to:item.target from:item];
            return;
        }
    }
    if (monotonicMs() < deadlineMs)
        QTimer::singleShot(FillPollMs, this, [this, serial, deadlineMs] { fillPasswordsWhenReady(serial, deadlineMs); });
}

// ---- navigation and scripting ---------------------------------------------

// The person's: a waiting dialog is answered as Cancel first, as the load
// would wait for it (measured). A page given up loads again first: its
// history is that page's.
void NativeWebView::goBack()
{
    restorePage();
    @autoreleasepool {
        if (m_webView.canGoBack)
            dismissDialog();
        willNavigate(AppPageNavigation::History, m_webView.backForwardList.backItem.URL);
        [m_webView goBack];
    }
}

void NativeWebView::goForward()
{
    restorePage();
    @autoreleasepool {
        if (m_webView.canGoForward)
            dismissDialog();
        willNavigate(AppPageNavigation::History, m_webView.backForwardList.forwardItem.URL);
        [m_webView goForward];
    }
}

// A reload is of the page shown, the history's current item, not of a page
// still loading. A page given up reloads as it loads again.
void NativeWebView::reload()
{
    if (m_discardedState) {
        restorePage();
        return;
    }
    @autoreleasepool {
        if (m_webView.URL)
            dismissDialog();
        willNavigate(AppPageNavigation::Reload, m_webView.backForwardList.currentItem.URL);
        [m_webView reload];
    }
}

void NativeWebView::stop()
{
    @autoreleasepool {
        willNavigate(AppPageNavigation::None, nil);   // what it started, it stops
        [m_webView stopLoading];
    }
}

// WebKit's own and private: the address of the page shown, not of one still
// loading. Asked for before each use: a WebKit without it leaves the help's
// own links doing nothing.
@interface WKWebView (CRTCommittedURL)
- (NSURL *)_committedURL;
@end

// Whether the page shown is the help, whatever is loading in its place.
// Nothing else says so when a navigation is decided (all measured): `URL` may
// name the page the item has just started to load, the history's current item
// the page a script's history.back() only asks for, and the navigation's
// source frame the page shown before this one.
bool NativeWebView::helpCommitted() const
{
    return [m_webView respondsToSelector:@selector(_committedURL)] && isHelpUrl([m_webView _committedURL]);
}

// Just before the item starts a navigation of the page, `kind` of it, to
// `to`: when that is one of the app's own pages, nativeMayShowAppPage then
// lets it go ahead once. Each replaces the one before, as in WebKit the newer
// navigation replaces the older. From one place in the help to another none
// is needed, and one would be left unspent: WebKit does not ask about a step
// in the history that stays in the page (measured).
void NativeWebView::willNavigate(AppPageNavigation kind, NSURL *to)
{
    const bool leave = isAppScheme(to) && !(isHelpUrl(to) && helpCommitted());
    m_appPageNavigation = leave ? kind : AppPageNavigation::None;
    m_appPageAddress = leave ? QString::fromNSString(withoutFragment(to)) : QString();
}

// Calls a QML callback, and warns of what it throws, which nothing else sees.
// Returns what it returned.
static QJSValue callQml(const QJSValue &callback, const QJSValueList &args)
{
    const QJSValue result = callback.call(args);
    if (result.isError())
        qWarning().noquote() << "NativeWebView: a callback threw:" << result.toString();
    return result;
}

// Calls a QML callback with the item still alive, so its engine is too.
// Nothing is called once the item is destroyed.
void NativeWebView::deliver(const QJSValue &callback, const QVariantList &args)
{
    if (m_tearingDown || !callback.isCallable())
        return;
    QJSEngine *engine = qjsEngine(this);
    if (!engine)
        return;
    QJSValueList jsArgs;
    for (const QVariant &a : args)
        jsArgs << engine->toScriptValue(a);
    callQml(callback, jsArgs);
}

void NativeWebView::runJavaScript(const QString &script, const QJSValue &callback)
{
    @autoreleasepool {
        QPointer<NativeWebView> self(this);
        const QJSValue cb = callback;
        [m_webView evaluateJavaScript:script.toNSString() completionHandler:^(id result, NSError *error) {
            if (self)
                self->deliver(cb, {error ? QVariant() : toVariant(result), errorText(error)});
        }];
    }
}

void NativeWebView::callAsyncJavaScript(const QString &functionBody, const QVariant &arguments,
                                        const QJSValue &callback)
{
    @autoreleasepool {
        QPointer<NativeWebView> self(this);
        const QJSValue cb = callback;
        const QVariant args = unwrapJSValue(arguments);
        if (args.isValid() && !args.isNull() && args.typeId() != QMetaType::QVariantMap) {
            // Answered from the event loop, as WebKit answers.
            QMetaObject::invokeMethod(this, [self, cb] {
                if (self)
                    self->deliver(cb, {QVariant(), QStringLiteral("The arguments must be an object.")});
            }, Qt::QueuedConnection);
            return;
        }
        NSDictionary *dict = args.typeId() == QMetaType::QVariantMap ? fromVariant(args) : @{};
        [m_webView callAsyncJavaScript:functionBody.toNSString() arguments:dict inFrame:nil
                        inContentWorld:WKContentWorld.pageWorld
                     completionHandler:^(id result, NSError *error) {
            if (self)
                self->deliver(cb, {error ? QVariant() : toVariant(result), errorText(error)});
        }];
    }
}

void NativeWebView::snapshot(const QString &path, const QJSValue &callback)
{
    const QJSValue cb = callback;
    writeSnapshot(path, [cb](NativeWebView *self, bool ok, const QString &error, int width, int height, qint64 bytes,
                             double) {
        self->deliver(cb, {ok, error, width, height, bytes});
    });
}

// The view's pageZoom, 1 if it reads as none: CSS pixels are this many points.
static CGFloat pageZoomOf(WKWebView *view)
{
    const CGFloat zoom = view.pageZoom;
    return zoom > 0 ? zoom : 1;
}

// Writes `cg` to `file` as a PNG: its size in bytes, or -1 and why not.
static qint64 writePng(CGImageRef cg, NSString *file, QString &error)
{
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage:cg] autorelease];
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (!png) {
        error = QStringLiteral("The snapshot could not be encoded as PNG.");
        return -1;
    }
    NSError *writeError = nil;
    if (![png writeToFile:file options:NSDataWritingAtomic error:&writeError]) {
        error = errorText(writeError);
        return -1;
    }
    return qint64(png.length);
}

// Calls `done` once the PNG is written or could not be, unless the item is
// destroyed first.
void NativeWebView::writeSnapshot(const QString &path, const SnapshotDone &done)
{
    @autoreleasepool {
        QPointer<NativeWebView> self(this);
        const SnapshotDone then = done;
        NSString *file = [[path.toNSString() copy] autorelease];   // retained by the block
        WKSnapshotConfiguration *config = [[[WKSnapshotConfiguration alloc] init] autorelease];
        // A page scaled down to fit (VIEWPORT) is taken at its own size in
        // CSS pixels, as the screen would show it unscaled.
        const CGFloat zoom = pageZoomOf(m_webView);
        if (zoom != 1)
            config.snapshotWidth = @(NSWidth(m_webView.frame) / zoom);
        [m_webView takeSnapshotWithConfiguration:config completionHandler:^(NSImage *image, NSError *error) {
            if (!self)
                return;
            @autoreleasepool {
                CGImageRef cg = image ? [image CGImageForProposedRect:nullptr context:nil hints:nil] : nullptr;
                if (!cg) {
                    then(self, false, error ? errorText(error) : QStringLiteral("WebKit returned no image."), 0, 0, 0, 1);
                    return;
                }
                QString why;
                const qint64 bytes = writePng(cg, file, why);
                then(self, bytes >= 0, why, int(CGImageGetWidth(cg)), int(CGImageGetHeight(cg)), qMax<qint64>(bytes, 0), 1);
            }
        }];
    }
}

// As writeSnapshot, of `rect` of the page in CSS pixels from the top left of
// the document, or with an empty rect of the whole page, at the screen's
// pixel density unless that makes a side longer than MaxScreenshotSide: then
// scaled down to fit, by the `scale` given to `done`.
//
// Drawn from a PDF of the page: a snapshot shows only what is in the view,
// and is blank past it whatever its rect. The PDF is drawn as the screen
// shows the page, not as it prints, and also while the page is hidden; WebKit
// cuts it into pages at most 14400 points tall, put back together here.
// The PDF is in the view's points, which are CSS pixels times its pageZoom
// (measured: a page 3000 CSS px tall at zoom 0.5 gave a PDF 1500 points
// tall), so a page scaled down to fit (VIEWPORT) is drawn back at its CSS size.
// WebKit gives a rect's PDF in whole points (measured: an element 40 CSS px
// tall at zoom 0.467 came back 77 pixels tall, not 80), so the PDF is asked
// for the whole points around `rect` and cut down to it here.
void NativeWebView::writePageSnapshot(const QString &path, const QRectF &rect, const SnapshotDone &done)
{
    @autoreleasepool {
        QPointer<NativeWebView> self(this);
        const SnapshotDone then = done;
        NSString *file = [[path.toNSString() copy] autorelease];   // retained by the block
        WKPDFConfiguration *config = [[[WKPDFConfiguration alloc] init] autorelease];
        const CGFloat zoom = pageZoomOf(m_webView);
        // Where in the PDF `rect` is, in points from its top left; empty for all of it.
        QRectF crop;
        if (!rect.isEmpty()) {
            const QRectF wanted(rect.topLeft() * zoom, rect.size() * zoom);
            const QRectF asked(QPointF(std::floor(wanted.left()), std::floor(wanted.top())),
                               QPointF(std::ceil(wanted.right()), std::ceil(wanted.bottom())));
            config.rect = asked.toCGRect();
            crop = QRectF(wanted.topLeft() - asked.topLeft(), wanted.size());
        }
        NSWindow *window = m_webView.window;
        const CGFloat density = (window ? window.backingScaleFactor
                                        : NSScreen.mainScreen ? NSScreen.mainScreen.backingScaleFactor : 1) / zoom;
        [m_webView createPDFWithConfiguration:config completionHandler:^(NSData *pdf, NSError *error) {
            if (!self)
                return;
            @autoreleasepool {
                CGDataProviderRef provider = pdf ? CGDataProviderCreateWithCFData((CFDataRef)pdf) : nullptr;
                CGPDFDocumentRef document = provider ? CGPDFDocumentCreateWithProvider(provider) : nullptr;
                CGDataProviderRelease(provider);
                const size_t pages = document ? CGPDFDocumentGetNumberOfPages(document) : 0;
                CGSize whole = CGSizeZero;
                for (size_t i = 1; i <= pages; ++i) {
                    const CGRect box = CGPDFPageGetBoxRect(CGPDFDocumentGetPage(document, i), kCGPDFMediaBox);
                    whole.width = qMax(whole.width, box.size.width);
                    whole.height += box.size.height;
                }
                if (whole.width < 1 || whole.height < 1) {
                    CGPDFDocumentRelease(document);
                    then(self, false, error ? errorText(error) : QStringLiteral("WebKit drew no page."), 0, 0, 0, 1);
                    return;
                }
                const QRectF shown = crop.isEmpty() ? QRectF(0, 0, whole.width, whole.height) : crop;
                const double full = qMax(shown.width(), shown.height()) * density;
                const double scale = qMin(1.0, MaxScreenshotSide / full);
                const size_t width = qBound<size_t>(1, size_t(std::lround(shown.width() * density * scale)), MaxScreenshotSide);
                const size_t height = qBound<size_t>(1, size_t(std::lround(shown.height() * density * scale)), MaxScreenshotSide);
                CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
                CGContextRef context = CGBitmapContextCreate(nullptr, width, height, 8, 0, space,
                                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
                CGColorSpaceRelease(space);
                if (!context) {
                    CGPDFDocumentRelease(document);
                    then(self, false, QStringLiteral("No memory for a %1 by %2 picture.").arg(width).arg(height), 0, 0, 0, 1);
                    return;
                }
                // White under a page that leaves its background clear, as the view shows it.
                CGContextSetRGBFillColor(context, 1, 1, 1, 1);
                CGContextFillRect(context, CGRectMake(0, 0, width, height));
                CGContextScaleCTM(context, width / shown.width(), height / shown.height());
                CGContextTranslateCTM(context, -shown.x(), shown.bottom() - whole.height);
                // The first page on top: Core Graphics counts up from the bottom.
                CGFloat top = whole.height;
                for (size_t i = 1; i <= pages; ++i) {
                    CGPDFPageRef page = CGPDFDocumentGetPage(document, i);
                    const CGRect box = CGPDFPageGetBoxRect(page, kCGPDFMediaBox);
                    top -= box.size.height;
                    CGContextSaveGState(context);
                    CGContextTranslateCTM(context, -box.origin.x, top - box.origin.y);
                    CGContextDrawPDFPage(context, page);
                    CGContextRestoreGState(context);
                }
                CGImageRef cg = CGBitmapContextCreateImage(context);
                CGContextRelease(context);
                CGPDFDocumentRelease(document);
                if (!cg) {
                    then(self, false, QStringLiteral("The page could not be drawn."), 0, 0, 0, 1);
                    return;
                }
                QString why;
                const qint64 bytes = writePng(cg, file, why);
                CGImageRelease(cg);
                then(self, bytes >= 0, why, int(width), int(height), qMax<qint64>(bytes, 0), scale);
            }
        }];
    }
}

// ---- the bookmarks manager ---------------------------------------------------

QString NativeWebView::bookmarksPageUrl() const
{
    return QString::fromNSString(BookmarksAddress);
}

void NativeWebView::setBookmarksHandler(const QJSValue &handler)
{
    if (handler.strictlyEquals(m_bookmarksHandler))
        return;
    m_bookmarksHandler = handler;
    emit bookmarksHandlerChanged();
}

// The page shows the manager, or soon may: from now on until another page
// has taken its place (nativePageCommitted), runAction refuses, and answers
// an action under way as refused.
void NativeWebView::bookmarksMayShow()
{
    if (m_bookmarksMayShow)
        return;
    m_bookmarksMayShow = true;
    ++m_bookmarksVisits;
}

// The manager's script, in its world: the first time in the manager, it
// shows the bookmarks; any later time, it asks for them again; in any other
// page, it does nothing.
void NativeWebView::runBookmarksScript()
{
    @autoreleasepool {
        if (NSString *script = bookmarksScript())
            [m_webView evaluateJavaScript:script inFrame:nil
                           inContentWorld:[WKContentWorld worldWithName:BookmarksWorldName] completionHandler:nil];
    }
}

void NativeWebView::refreshBookmarks()
{
    if (m_bookmarksShown && !m_answeringBookmarks && !m_tearingDown)
        runBookmarksScript();
}

// `url` names the page just shown, or one that started to load after it: the
// manager is gone, unless that is the manager. A manager shown while `url`
// names another page has asked for nothing, as a request then is refused,
// so it shows no bookmarks.
void NativeWebView::nativePageCommitted()
{
    if (!isBookmarksUrl(m_webView.URL)) {
        m_bookmarksMayShow = false;
        return;
    }
    bookmarksMayShow();
    runBookmarksScript();
}

// A navigation of the page to `url`, of the scheme of the app's own pages, of
// `navigationType` (a WKNavigationType): it goes ahead only as the one the
// item has just started (willNavigate), to the same page and of the same kind,
// which spends that leave. Any other is refused and spends nothing: a page's
// link or form while the item's own load of the manager waits does not keep
// that load from going ahead. The help, once shown, goes to its own places.
bool NativeWebView::nativeMayShowAppPage(NSURL *url, long navigationType)
{
    if (isHelpUrl(url) && helpCommitted())
        return true;
    if (QString::fromNSString(withoutFragment(url)) != m_appPageAddress)
        return false;
    bool started = false;
    switch (m_appPageNavigation) {
    case AppPageNavigation::None:
        break;
    case AppPageNavigation::Load:
        started = navigationType == WKNavigationTypeOther;
        break;
    case AppPageNavigation::History:
        started = navigationType == WKNavigationTypeBackForward;
        break;
    case AppPageNavigation::Reload:
        started = navigationType == WKNavigationTypeReload;
        break;
    }
    if (started)
        m_appPageNavigation = AppPageNavigation::None;
    return started;
}

// A request of the manager's script as bookmarksHandler takes it: {op} and
// that op's members alone, each as bookmarksHandler's documentation gives
// it. Empty, with `error` set, for anything else.
static QVariantMap bookmarksRequest(const QVariant &body, QString *error)
{
    static const QHash<QString, QStringList> membersOf = {
        {QStringLiteral("load"), {}},
        {QStringLiteral("close"), {}},
        {QStringLiteral("open"), {QStringLiteral("id")}},
        {QStringLiteral("edit"), {QStringLiteral("id"), QStringLiteral("title"), QStringLiteral("url")}},
        {QStringLiteral("delete"), {QStringLiteral("id")}},
        {QStringLiteral("addFolder"), {QStringLiteral("parentId"), QStringLiteral("name")}},
        {QStringLiteral("renameFolder"), {QStringLiteral("id"), QStringLiteral("name")}},
        {QStringLiteral("move"), {QStringLiteral("id"), QStringLiteral("folderId"), QStringLiteral("index")}},
        {QStringLiteral("pointer"), {QStringLiteral("dx"), QStringLiteral("dy")}},
    };
    static const QStringList ids = {QStringLiteral("id"), QStringLiteral("parentId"), QStringLiteral("folderId")};
    const QVariantMap in = body.typeId() == QMetaType::QVariantMap ? body.toMap() : QVariantMap();
    const QVariant op = in.value(QStringLiteral("op"));
    const auto members = op.typeId() == QMetaType::QString ? membersOf.constFind(op.toString()) : membersOf.cend();
    bool ok = members != membersOf.cend();
    for (auto it = in.cbegin(); ok && it != in.cend(); ++it) {
        const QVariant &v = it.value();
        if (it.key() == QLatin1String("op")) {
            continue;
        } else if (!members->contains(it.key())) {
            ok = false;
        } else if (it.key() == QLatin1String("index")) {
            const double d = v.toDouble();
            ok = v.typeId() == QMetaType::Double && d >= 0 && d <= MaxBookmarksIndex && d == std::floor(d);
        } else if (it.key() == QLatin1String("dx") || it.key() == QLatin1String("dy")) {
            const double d = v.toDouble();
            ok = v.typeId() == QMetaType::Double && std::abs(d) <= MaxPointerShift && d == std::floor(d);
        } else {
            ok = v.typeId() == QMetaType::QString && v.toString().size() <= MaxBookmarksText
              && !(ids.contains(it.key()) && v.toString().isEmpty());
        }
    }
    for (qsizetype i = 0; ok && i < members->size(); ++i)
        ok = members->at(i) == QLatin1String("index") || in.contains(members->at(i));
    if (!ok) {
        *error = QStringLiteral("not a request the bookmarks manager makes");
        return QVariantMap();
    }
    return in;
}

// Moves the pointer by (dx, dy) CSS pixels, as the manager asks once a row
// moved by its arrows has been shown in its new place: so that the arrow
// clicked is under the pointer again. Only while the pointer is over this
// view, and never out of it.
void NativeWebView::movePointerBy(double dx, double dy)
{
    NSWindow *window = m_webView.window;
    if (!window)
        return;
    const NSRect bounds = m_webView.bounds;
    const NSPoint from = [m_webView convertPoint:[window mouseLocationOutsideOfEventStream] fromView:nil];
    if (!NSPointInRect(from, bounds))
        return;
    const CGFloat scale = pageZoomOf(m_webView) * (m_webView.magnification > 0 ? m_webView.magnification : 1);
    NSPoint to;
    to.x = std::clamp(from.x + dx * scale, NSMinX(bounds) + 1, NSMaxX(bounds) - 1);
    to.y = std::clamp(from.y + (m_webView.isFlipped ? dy : -dy) * scale, NSMinY(bounds) + 1, NSMaxY(bounds) - 1);
    const NSPoint inWindow = [m_webView convertPoint:to toView:nil];
    const NSPoint onScreen = [window convertPointToScreen:inWindow];
    // The display space's origin is the main display's top left corner,
    // AppKit's its bottom left.
    const CGFloat mainTop = NSMaxY(NSScreen.screens.firstObject.frame);
    CGWarpMouseCursorPosition(CGPointMake(onScreen.x, mainTop - onScreen.y));
    // Without it the pointer stays put for a moment after the move.
    CGAssociateMouseAndMouseCursorPosition(true);
    // A move of the pointer's own makes no event, so the page would keep
    // its hover where the pointer was: tell it the pointer is here now.
    NSEvent *moved = [NSEvent mouseEventWithType:NSEventTypeMouseMoved location:inWindow modifierFlags:0
                                       timestamp:NSProcessInfo.processInfo.systemUptime
                                    windowNumber:window.windowNumber context:nil eventNumber:0
                                      clickCount:0 pressure:0];
    if (moved)
        [m_webView mouseMoved:moved];
}

QVariant NativeWebView::nativeBookmarksRequest(const QVariant &body, QString *error)
{
    const QVariantMap request = bookmarksRequest(body, error);
    if (!error->isEmpty())
        return QVariant();
    // The pointer's move is the view's own business: no bookmark changes.
    if (request.value(QStringLiteral("op")).toString() == QLatin1String("pointer")) {
        movePointerBy(request.value(QStringLiteral("dx")).toDouble(), request.value(QStringLiteral("dy")).toDouble());
        return QVariantMap{{QStringLiteral("error"), QString()}};
    }
    QJSEngine *engine = qjsEngine(this);
    const QJSValue handler = m_bookmarksHandler;
    if (m_tearingDown || !engine || !handler.isCallable()) {
        *error = QStringLiteral("the bookmarks cannot be reached");
        return QVariant();
    }
    // The bridge answers only while `url` names the manager, which has set
    // this already; set here too, so that no answer can come before it.
    bookmarksMayShow();
    // The handler may take the item away.
    QPointer<NativeWebView> self(this);
    m_answeringBookmarks = true;
    const QJSValue answer = callQml(handler, {engine->toScriptValue(request)});
    if (self)
        m_answeringBookmarks = false;
    if (answer.isError() || !answer.isObject()) {
        *error = QStringLiteral("the bookmarks could not be read");
        return QVariant();
    }
    return answer.toVariant();
}

// ---- page actions for AI tools (runAction) ----------------------------------

// WebKit's download of what SAVE fetches, into a file of its own in CRT Plus's
// temp folder. Its delegate is this object alone: a download the page or the
// person starts never comes here. `done` is called once, from the event loop,
// with why it failed or nil, unless stop, or the object's end, comes first.
@interface CRTSaveDownload : NSObject <WKDownloadDelegate>
@property (nonatomic, readonly, copy) NSString *file;
// What the server, or the page for a data: or blob: address, says it is, and
// its address after any redirects. Set once it has answered.
@property (nonatomic, readonly, copy) NSString *mimeType;
@property (nonatomic, readonly, copy) NSString *address;
- (instancetype)initWithFile:(NSString *)file done:(void (^)(NSString *why))done;
- (void)startIn:(WKWebView *)view request:(NSURLRequest *)request;
// The bytes that have come so far.
- (int64_t)received;
// Ends it, and removes its file and the folder that is in, made for it alone.
- (void)stop;
@end

// SAVE's file as it is written, off the main thread. The action holds it, and
// so does that work, which stops once `dropped`; if the file was not moved into
// place, it is removed with the last of them.
struct SavedFile
{
    FileSave file;
    std::atomic<bool> dropped{false};
};

struct NativeWebView::PendingAction
{
    ~PendingAction()
    {
        [navigation release];
        [download stop];
        [download release];
        if (saved)
            saved->dropped = true;
    }

    // What is left of the action's time, after which a page script that waits
    // for the page (SCROLL's, SCREENSHOT's box, VIEWPORT's) stops waiting.
    qint64 msLeft() const { return qMax<qint64>(0, timeoutMs - clock.elapsed()); }

    int action = 0;
    QJSValue callback;
    QElapsedTimer clock;
    int timeoutMs = 0;   // as runAction was given it
    // Set once runAction has returned: an answer found before then waits for
    // the event loop, so the callback never runs inside runAction.
    bool started = false;

    // NAVIGATE: the load it waits for, retained; nil for a move within the
    // page, which WebKit may give none for. Following: it waits for whichever
    // load ends next instead, as its own was held back for the block list, or
    // replaced by a newer one.
    WKNavigation *navigation = nil;
    bool following = false;
    bool navigationStarted = false;
    qint64 idleSinceMs = -1;

    // WAIT
    QString selector;
    QString text;
    bool load = false;
    qint64 lastBusyMs = 0;

    // A page script of its own is running: WAIT's check, or NAVIGATE's
    // reading of the title it answers with.
    bool checking = false;

    // Its answer is found and waits for the event loop (finishActionLater).
    bool answered = false;
    // The page asked for a file chooser while it ran, answered with nothing
    // chosen (nativeFileChooserOpened); its result says so.
    bool fileChooserCancelled = false;
    // The address the page asked another app to open while it ran, clipped
    // (nativeAppAsked); its result says so.
    QString otherApp;
    // m_bookmarksVisits as it started.
    quint64 bookmarksVisits = 0;
    // Waiting, with its args, for the page given up to load again
    // (startParkedActions).
    bool parked = false;
    QVariantMap parkedArgs;

    // SAVE: where to, over a file there or not; the download of what is
    // fetched, retained; and the file once it is being written.
    QString path;
    bool replace = false;
    CRTSaveDownload *download = nil;
    std::shared_ptr<SavedFile> saved;
};

static QJsonObject errorResult(const QString &why)
{
    return QJsonObject{{QStringLiteral("error"), why}};
}

// Why SAVE does not save something larger than it may.
static QString tooLargeText()
{
    return QStringLiteral("it is more than the %1 bytes one save may hold").arg(BROWSER_SAVE_MAX_BYTES);
}

// The answer to an action other than NAVIGATE where the bookmarks manager is
// shown, or came up as it ran.
static QJsonObject bookmarksRefusal()
{
    return errorResult(QStringLiteral("the page is the bookmarks manager, which is the person's alone: "
                                      "only NAVIGATE is done there"));
}

// A value WebKit returned from a script, as JSON: dates as ISO 8601 text, as
// JavaScript's own JSON gives them, and numbers JSON cannot hold as null.
static QJsonValue jsonValue(id obj)
{
    if (!obj || obj == [NSNull null])
        return QJsonValue::Null;
    if ([obj isKindOfClass:[NSString class]])
        return QString::fromNSString(obj);
    if ([obj isKindOfClass:[NSNumber class]]) {
        if (CFGetTypeID((CFTypeRef)obj) == CFBooleanGetTypeID())
            return bool([obj boolValue]);
        const double d = [obj doubleValue];
        return qIsFinite(d) ? QJsonValue(d) : QJsonValue(QJsonValue::Null);
    }
    if ([obj isKindOfClass:[NSArray class]]) {
        QJsonArray array;
        for (id item in (NSArray *)obj)
            array.append(jsonValue(item));
        return array;
    }
    if ([obj isKindOfClass:[NSDictionary class]]) {
        QJsonObject object;
        NSDictionary *dict = obj;
        for (id key in dict)
            object.insert(QString::fromNSString([key description]), jsonValue(dict[key]));
        return object;
    }
    if ([obj isKindOfClass:[NSDate class]])
        return QDateTime::fromNSDate(obj).toUTC().toString(Qt::ISODateWithMs);
    return QString::fromNSString([obj description]);
}

// Why EVAL's script did not give a value.
static QString evalErrorText(NSError *error)
{
    if ([error.domain isEqualToString:WKErrorDomain] && error.code == WKErrorJavaScriptResultTypeIsUnsupported)
        return QStringLiteral("the script ran, but its value cannot be returned as JSON (a function, an element, "
                              "a promise?): end it with a plain value, or JSON.stringify(...) of one");
    QString text = errorText(error);
    NSNumber *line = error.userInfo[@"WKJavaScriptExceptionLineNumber"];
    if ([line isKindOfClass:[NSNumber class]] && line.intValue > 0)
        text += QStringLiteral(" (line %1)").arg(line.intValue);
    return text;
}

// runAction's args. A member that is absent or null is not given; one of
// another type than the contract's is refused, the first such reason kept.
namespace {
struct ActionArgs
{
    explicit ActionArgs(const QVariantMap &a) : args(a) {}

    const QVariantMap &args;
    QString error;

    QVariant value(const char *key) const
    {
        const QVariant v = unwrapJSValue(args.value(QLatin1String(key)));
        return v.isNull() ? QVariant() : v;
    }
    void refuse(const QString &why)
    {
        if (error.isEmpty())
            error = why;
    }
    QString string(const char *key, bool required)
    {
        const QVariant v = value(key);
        if (!v.isValid()) {
            if (required)
                refuse(QStringLiteral("%1 is missing").arg(QLatin1String(key)));
            return QString();
        }
        if (v.typeId() != QMetaType::QString) {
            refuse(QStringLiteral("%1 must be a string").arg(QLatin1String(key)));
            return QString();
        }
        return v.toString();
    }
    // A string with more than spaces in it, or an empty one when not given.
    QString nonEmpty(const char *key, bool required)
    {
        const QVariant v = value(key);
        const QString s = string(key, required);
        if (v.isValid() && error.isEmpty() && s.trimmed().isEmpty())
            refuse(QStringLiteral("%1 is empty").arg(QLatin1String(key)));
        return s;
    }
    bool boolean(const char *key, bool fallback)
    {
        const QVariant v = value(key);
        if (!v.isValid())
            return fallback;
        if (v.typeId() != QMetaType::Bool) {
            refuse(QStringLiteral("%1 must be true or false").arg(QLatin1String(key)));
            return fallback;
        }
        return v.toBool();
    }
    // A string, or a list of one or more of them, as JSON.
    QJsonValue strings(const char *key)
    {
        const QVariant v = value(key);
        if (v.typeId() == QMetaType::QString)
            return v.toString();
        const QVariantList list = v.typeId() == QMetaType::QVariantList ? v.toList() : QVariantList();
        QJsonArray out;
        for (const QVariant &item : list) {
            const QVariant s = unwrapJSValue(item);
            if (s.typeId() != QMetaType::QString)
                break;
            out.append(s.toString());
        }
        if (list.isEmpty() || out.size() != list.size())
            refuse(QStringLiteral("%1 must be a string, or a list of one or more strings").arg(QLatin1String(key)));
        return out;
    }
    double number(const char *key, double fallback)
    {
        const QVariant v = value(key);
        if (!v.isValid())
            return fallback;
        switch (v.typeId()) {
        case QMetaType::Int: case QMetaType::UInt: case QMetaType::LongLong: case QMetaType::ULongLong:
        case QMetaType::Double: case QMetaType::Float:
            return v.toDouble();
        default:
            refuse(QStringLiteral("%1 must be a number").arg(QLatin1String(key)));
            return fallback;
        }
    }
};
} // namespace

void NativeWebView::runAction(int action, const QVariantMap &args, int timeoutMs, const QJSValue &callback)
{
    if (timeoutMs <= 0)
        timeoutMs = int(BROWSER_DEFAULT_TIMEOUT_MS);
    timeoutMs = qMin(timeoutMs, int(BROWSER_MAX_TIMEOUT_MS));

    const quint64 id = ++m_lastActionId;
    auto pending = std::make_unique<PendingAction>();
    pending->action = action;
    pending->callback = callback;
    pending->clock.start();
    pending->timeoutMs = timeoutMs;
    pending->bookmarksVisits = m_bookmarksVisits;
    m_actions.emplace(id, std::move(pending));
    QTimer::singleShot(timeoutMs, this, [this, id] { actionTimedOut(id); });
    noteUse();

    // A page given up loads again, and an action that needs the page waits
    // for that load. CONSOLE and DIALOG need none, and DIALOG answers a
    // dialog that load may wait on.
    if ((m_discardedState || m_restoring) && action != BROWSER_CONSOLE && action != BROWSER_DIALOG) {
        PendingAction *a = pendingAction(id);
        a->parked = true;
        a->parkedArgs = args;
        restorePage();
    } else {
        startAction(id, action, args);
    }
    // In use: the page is given up only once it has been away as long again.
    if (m_discardTimer && m_discardTimer->isActive())
        m_discardTimer->start();
    updateLimit();
    if (PendingAction *a = pendingAction(id))
        a->started = true;
    updateActionTimer();
}

void NativeWebView::startAction(quint64 id, int action, const QVariantMap &args)
{
    // While a dialog waits the page runs no script and loads nothing, so an
    // action that would wait for it is answered at once, the dialog named.
    static const QSet<int> waitForPage = {BROWSER_NAVIGATE, BROWSER_READ, BROWSER_CLICK, BROWSER_TYPE,
                                          BROWSER_PRESS, BROWSER_SCROLL, BROWSER_SELECT, BROWSER_WAIT,
                                          BROWSER_EVAL, BROWSER_SCREENSHOT, BROWSER_VIEWPORT, BROWSER_UPLOAD,
                                          BROWSER_SAVE};
    if (m_bookmarksMayShow && action != BROWSER_NAVIGATE) {
        finishAction(id, BROWSER_REFUSED, bookmarksRefusal());
    } else if (m_dialog && waitForPage.contains(action)) {
        finishAction(id, BROWSER_FAILED, dialogResult(false));
    } else {
        switch (action) {
        case BROWSER_NAVIGATE:
            startNavigate(id, args);
            break;
        case BROWSER_READ:
        case BROWSER_CLICK:
        case BROWSER_TYPE:
        case BROWSER_PRESS:
        case BROWSER_SCROLL:
        case BROWSER_SELECT:
            startPageAction(id, action, args);
            break;
        case BROWSER_WAIT:
            startWait(id, args);
            break;
        case BROWSER_EVAL:
            startEval(id, args);
            break;
        case BROWSER_CONSOLE:
            startConsole(id);
            break;
        case BROWSER_SCREENSHOT:
            startScreenshot(id, args);
            break;
        case BROWSER_VIEWPORT:
            startViewport(id, args);
            break;
        case BROWSER_DIALOG:
            startDialog(id, args);
            break;
        case BROWSER_UPLOAD:
            startUpload(id, args);
            break;
        case BROWSER_SAVE:
            startSave(id, args);
            break;
        default:
            // OPEN and LIST are about panes, which the item knows nothing of.
            finishAction(id, BROWSER_REFUSED,
                         errorResult(QStringLiteral("a browser pane does not do action %1").arg(action)));
            break;
        }
    }
}

NativeWebView::PendingAction *NativeWebView::pendingAction(quint64 id) const
{
    const auto it = m_actions.find(id);
    return it == m_actions.end() ? nullptr : it->second.get();
}

// Whether the bookmarks manager is shown, or came up since the action began.
bool NativeWebView::sawBookmarks(const PendingAction &action) const
{
    return m_bookmarksMayShow || action.bookmarksVisits != m_bookmarksVisits;
}

// Answers an action once: an action already answered, by its timeout or by
// the item going, is not found here and its late answer is dropped.
void NativeWebView::finishAction(quint64 id, int status, const QJsonObject &result)
{
    const auto it = m_actions.find(id);
    if (it == m_actions.end() || m_tearingDown)
        return;
    if (!it->second->started) {
        finishActionLater(id, status, result);
        return;
    }
    const QJSValue callback = it->second->callback;
    const bool fileChooserCancelled = it->second->fileChooserCancelled;
    const QString otherApp = it->second->otherApp;
    const bool inBookmarks = it->second->action != BROWSER_NAVIGATE && sawBookmarks(*it->second);
    if (runsPageCode(it->second->action))
        m_lastAiGestureMs = monotonicMs();
    m_actions.erase(it);
    updateActionTimer();
    if (m_discardTimer && m_discardTimer->isActive())
        m_discardTimer->start();   // as runAction
    m_useTimer->start();   // in use as long again (noteUse)
    updateLimit();

    QJsonObject answer = result;
    if (fileChooserCancelled)
        answer.insert(QStringLiteral("file_chooser"),
                      QStringLiteral("the page asked for a file chooser while this ran; none was shown, and the page "
                                     "was told nothing was chosen. To give the page files, upload them to its file "
                                     "input"));
    if (!otherApp.isEmpty())
        answer.insert(QStringLiteral("other_app"),
                      QStringLiteral("the page asked to open %1 in another app while this ran; only the person can "
                                     "allow that. If it is needed, ask them to do this step in the pane")
                          .arg(otherApp));
    // Nothing an action found or did in the bookmarks manager is told.
    if (inBookmarks) {
        status = BROWSER_REFUSED;
        answer = bookmarksRefusal();
    }
    if (status == BROWSER_OK) {
        const qsizetype bytes = QJsonDocument(answer).toJson(QJsonDocument::Compact).size();
        if (bytes > qsizetype(BROWSER_MAX_RESULT) - ResultSizeMargin) {
            status = BROWSER_FAILED;
            answer = errorResult(QStringLiteral("the answer would be %1 bytes, more than one reply can carry; "
                                                "ask for less").arg(bytes));
        }
    }
    // Last: the callback may destroy the item.
    deliver(callback, {status, QVariant::fromValue(answer)});
}

void NativeWebView::finishActionLater(quint64 id, int status, const QJsonObject &result)
{
    if (PendingAction *a = pendingAction(id))
        a->answered = true;
    // Dropped if the item goes first; abandonActions answers it then.
    QMetaObject::invokeMethod(this, [this, id, status, result] { finishAction(id, status, result); },
                              Qt::QueuedConnection);
}

// The action's time is up: answered BROWSER_TIMEOUT, saying what it waited for.
void NativeWebView::actionTimedOut(quint64 id)
{
    PendingAction *a = pendingAction(id);
    if (!a)
        return;
    const qint64 ms = a->clock.elapsed();
    QString why;
    switch (a->action) {
    case BROWSER_NAVIGATE:
        why = QStringLiteral("the page did not finish loading in %1 ms").arg(ms);
        break;
    case BROWSER_WAIT: {
        QStringList what;
        if (!a->selector.isEmpty())
            what << QStringLiteral("the selector \"%1\" to show").arg(a->selector);
        if (!a->text.isEmpty())
            what << QStringLiteral("the text \"%1\" to show").arg(a->text);
        if (a->load)
            what << QStringLiteral("the page to finish loading");
        why = QStringLiteral("waited %1 ms for %2").arg(ms).arg(what.join(QStringLiteral(" and ")));
        break;
    }
    case BROWSER_EVAL:
        why = QStringLiteral("the script did not finish in %1 ms").arg(ms);
        break;
    case BROWSER_SCREENSHOT:
        why = QStringLiteral("WebKit took more than %1 ms to draw the page").arg(ms);
        break;
    case BROWSER_SAVE:
        why = a->download && !a->saved
            ? QStringLiteral("%1 bytes had come after %2 ms").arg(qint64([a->download received])).arg(ms)
            : QStringLiteral("the file was not ready after %1 ms").arg(ms);
        break;
    default:
        why = QStringLiteral("the page did not answer in %1 ms").arg(ms);
        break;
    }
    finishAction(id, BROWSER_TIMEOUT, errorResult(why));
}

// The item is going: each action still running is answered BROWSER_NO_PANE,
// from the event loop, through the engine, which outlives the item. An engine
// itself being destroyed drops the answer with the queued call.
void NativeWebView::abandonActions()
{
    if (m_actionTimer)
        m_actionTimer->stop();
    if (m_actions.empty())
        return;
    const QPointer<QJSEngine> engine = qjsEngine(this);
    std::map<quint64, std::unique_ptr<PendingAction>> actions;
    actions.swap(m_actions);
    for (const auto &entry : actions) {
        const QJSValue callback = entry.second->callback;
        if (!engine || !callback.isCallable())
            continue;
        QMetaObject::invokeMethod(engine.data(), [engine, callback] {
            if (engine)
                callQml(callback, {QJSValue(int(BROWSER_NO_PANE)),
                                   engine->toScriptValue(errorResult(QStringLiteral("the browser pane closed")))});
        }, Qt::QueuedConnection);
    }
}

// The poll timer (pollActions) runs while a WAIT, NAVIGATE or SAVE is pending,
// and only then.
void NativeWebView::updateActionTimer()
{
    bool polled = false;
    for (const auto &entry : m_actions) {
        if (entry.second->action == BROWSER_NAVIGATE || entry.second->action == BROWSER_WAIT
            || entry.second->action == BROWSER_SAVE) {
            polled = true;
            break;
        }
    }
    if (!polled || m_tearingDown) {
        if (m_actionTimer)
            m_actionTimer->stop();
        return;
    }
    if (!m_actionTimer) {
        m_actionTimer = new QTimer(this);
        m_actionTimer->setInterval(ActionPollMs);
        connect(m_actionTimer, &QTimer::timeout, this, &NativeWebView::pollActions);
    }
    if (!m_actionTimer->isActive())
        m_actionTimer->start();
}

// The page's address and title, as WebKit has them.
static QJsonObject pageInfo(WKWebView *view)
{
    return QJsonObject{{QStringLiteral("url"), QString::fromNSString(view.URL.absoluteString ?: @"")},
                       {QStringLiteral("title"), QString::fromNSString(view.title ?: @"")}};
}

// NAVIGATE: loads an address, or goes back, forward or reloads, then answers
// once that load ends (nativeNavigationEnded, pollActions) with the page's
// address and title.
void NativeWebView::startNavigate(quint64 id, const QVariantMap &args)
{
    ActionArgs in{args};
    const QString address = in.nonEmpty("url", false).trimmed();
    const QString go = in.string("go", false);
    if (in.error.isEmpty() && address.isEmpty() == go.isEmpty())
        in.refuse(address.isEmpty() ? QStringLiteral("give url, or go: back, forward or reload")
                                    : QStringLiteral("give url or go, not both"));
    QUrl url;
    if (in.error.isEmpty() && !address.isEmpty()) {
        // An address as typed, "example.com" or a file's path among them.
        // Not javascript: or any other scheme that runs or opens something:
        // NAVIGATE needs no leave to type, which EVAL does.
        url = QUrl::fromUserInput(address);
        static const QStringList schemes = {QStringLiteral("http"), QStringLiteral("https"), QStringLiteral("file"),
                                            QStringLiteral("about"), QStringLiteral("data")};
        if (!url.isValid() || !schemes.contains(url.scheme().toLower()))
            in.refuse(QStringLiteral("\"%1\" is not an http, https, file, data or about address").arg(address));
    }
    if (in.error.isEmpty() && !go.isEmpty() && go != QLatin1String("back") && go != QLatin1String("forward")
        && go != QLatin1String("reload"))
        in.refuse(QStringLiteral("go must be back, forward or reload"));
    if (!in.error.isEmpty()) {
        finishAction(id, BROWSER_REFUSED, errorResult(in.error));
        return;
    }

    WKNavigation *navigation = nil;   // retained
    bool following = false;
    QString failure;
    @autoreleasepool {
        if (!url.isEmpty()) {
            navigation = startLoad(url);
            following = !navigation && m_deferredUrl.isValid();
            if (!navigation && !following)
                failure = QStringLiteral("WebKit did not start loading %1").arg(url.toString());
        } else if (go == QLatin1String("back")) {
            if (!m_webView.canGoBack) {
                failure = QStringLiteral("there is no earlier page to go back to");
            } else {
                willNavigate(AppPageNavigation::History, m_webView.backForwardList.backItem.URL);
                navigation = [[m_webView goBack] retain];
            }
        } else if (go == QLatin1String("forward")) {
            if (!m_webView.canGoForward) {
                failure = QStringLiteral("there is no later page to go forward to");
            } else {
                willNavigate(AppPageNavigation::History, m_webView.backForwardList.forwardItem.URL);
                navigation = [[m_webView goForward] retain];
            }
        } else {
            if (m_webView.URL) {
                willNavigate(AppPageNavigation::Reload, m_webView.backForwardList.currentItem.URL);
                navigation = [[m_webView reload] retain];
            } else if (m_deferredUrl.isValid()) {
                following = true;   // the held-back load is the reload
            } else {
                failure = QStringLiteral("there is no page to reload");
            }
        }
    }
    if (!failure.isEmpty()) {
        finishAction(id, BROWSER_FAILED, errorResult(failure));
        return;
    }
    // Still pending: an answer given before runAction returns waits for the
    // event loop.
    PendingAction *a = pendingAction(id);
    a->navigation = navigation;
    a->following = following;
}

void NativeWebView::nativeNavigationStarted(WKNavigation *navigation)
{
    // A new page may show dialogs again, the sheet offering to stop them
    // from its second on.
    m_pageDialogs = 0;
    m_suppressDialogs = false;
    for (const auto &entry : m_actions) {
        if (entry.second->action == BROWSER_NAVIGATE && navigation && entry.second->navigation == navigation)
            entry.second->navigationStarted = true;
    }
}

// A load ended: the NAVIGATE actions waiting for it are answered.
void NativeWebView::nativeNavigationEnded(WKNavigation *navigation, NavigationEnd end, const QString &error)
{
    if (m_tearingDown)
        return;
    updateLimit();   // holds the new page, if the old one was held
    QList<quint64> ids;
    for (const auto &entry : m_actions) {
        const PendingAction &a = *entry.second;
        if (a.action == BROWSER_NAVIGATE && (a.following || (a.navigation && a.navigation == navigation)))
            ids << entry.first;
    }
    // Answering runs QML, which may end other actions, or the item.
    QPointer<NativeWebView> self(this);
    for (quint64 id : std::as_const(ids)) {
        if (!self)
            return;
        PendingAction *a = pendingAction(id);
        if (!a)
            continue;
        if (a->checking)
            continue;
        switch (end) {
        case NavigationEnd::Finished:
            finishNavigate(id);
            break;
        case NavigationEnd::Failed:
            finishAction(id, BROWSER_FAILED, errorResult(error));
            break;
        case NavigationEnd::NotShown:
            finishAction(id, BROWSER_FAILED, errorResult(QStringLiteral(
                "the address sent something the browser does not show, such as a download")));
            break;
        case NavigationEnd::Cancelled:
            // Replaced by a newer load, which is waited for in its place, or
            // stopped, which pollActions notices.
            [a->navigation release];
            a->navigation = nil;
            a->following = true;
            a->navigationStarted = false;
            a->idleSinceMs = -1;
            break;
        }
    }
    // A page given up and loading again: its load has ended, unless a newer
    // one replaced it.
    if (self && m_restoring && (end != NavigationEnd::Cancelled || !m_webView.loading))
        endRestore();
}

// NAVIGATE's answer once its load is done. The title is read from the page:
// WebKit's own copy can lag behind the load's end (measured: empty at
// didFinishNavigation for a local page).
void NativeWebView::finishNavigate(quint64 id)
{
    PendingAction *a = pendingAction(id);
    if (!a)
        return;
    a->checking = true;
    runPageHelper(id, QJsonObject{{QStringLiteral("op"), QStringLiteral("title")}}, true,
                  [id](NativeWebView *self, const QJsonObject &answer) {
        QJsonObject result = pageInfo(self->m_webView);
        if (answer.contains(QStringLiteral("title")))
            result.insert(QStringLiteral("title"), answer.value(QStringLiteral("title")));
        self->finishAction(id, BROWSER_OK, result);
    });
}

// READ, CLICK, TYPE, SELECT, PRESS and SCROLL: the args checked here, then
// done by the page script (PageHelpers), whose answer is the action's.
void NativeWebView::startPageAction(quint64 id, int action, const QVariantMap &args)
{
    ActionArgs in{args};
    QJsonObject request;
    switch (action) {
    case BROWSER_READ: {
        const double maxChars = in.number("max_chars", DefaultReadChars);
        if (in.error.isEmpty() && !(maxChars >= 1))
            in.refuse(QStringLiteral("max_chars must be 1 or more"));
        const QString selector = in.nonEmpty("selector", false);
        const bool html = in.boolean("html", false);
        request = {{QStringLiteral("op"), QStringLiteral("read")},
                   {QStringLiteral("max_chars"), int(qMin(maxChars, double(MaxReadChars)))},
                   {QStringLiteral("html"), html}};
        if (!selector.isEmpty())
            request.insert(QStringLiteral("selector"), selector);
        break;
    }
    case BROWSER_CLICK: {
        const QString selector = in.nonEmpty("selector", false);
        const QString text = in.nonEmpty("text", false);
        if (in.error.isEmpty() && selector.isEmpty() == text.isEmpty())
            in.refuse(selector.isEmpty() ? QStringLiteral("give selector or text")
                                         : QStringLiteral("give selector or text, not both"));
        request = {{QStringLiteral("op"), QStringLiteral("click")}};
        if (!selector.isEmpty())
            request.insert(QStringLiteral("selector"), selector);
        else
            request.insert(QStringLiteral("text"), text);
        break;
    }
    case BROWSER_TYPE: {
        const QString selector = in.nonEmpty("selector", true);
        const QString text = in.string("text", true);
        const QString mode = in.string("mode", false);
        const bool enter = in.boolean("enter", false);
        if (in.error.isEmpty() && !mode.isEmpty() && mode != QLatin1String("fill") && mode != QLatin1String("append"))
            in.refuse(QStringLiteral("mode must be fill or append"));
        request = {{QStringLiteral("op"), QStringLiteral("type")}, {QStringLiteral("selector"), selector},
                   {QStringLiteral("text"), text}, {QStringLiteral("mode"), mode.isEmpty() ? QStringLiteral("fill") : mode},
                   {QStringLiteral("enter"), enter}};
        break;
    }
    case BROWSER_SELECT: {
        const QString selector = in.nonEmpty("selector", true);
        const bool hasValue = in.value("value").isValid();
        const bool hasLabel = in.value("label").isValid();
        const bool hasIndex = in.value("index").isValid();
        if (in.error.isEmpty() && int(hasValue) + int(hasLabel) + int(hasIndex) != 1)
            in.refuse(QStringLiteral("give one of value, label and index"));
        request = {{QStringLiteral("op"), QStringLiteral("select")}, {QStringLiteral("selector"), selector}};
        if (hasIndex) {
            const double index = in.number("index", 0);
            if (in.error.isEmpty() && !(index >= 0 && index <= MaxSelectIndex && index == std::floor(index)))
                in.refuse(QStringLiteral("index must be a whole number, 0 or more"));
            request.insert(QStringLiteral("index"), index);
        } else if (hasValue || hasLabel) {
            const char *key = hasValue ? "value" : "label";
            request.insert(QLatin1String(key), in.strings(key));
        }
        break;
    }
    case BROWSER_PRESS: {
        static const QStringList keys = {QStringLiteral("Enter"), QStringLiteral("Tab"), QStringLiteral("Escape"),
                                         QStringLiteral("Backspace"), QStringLiteral("ArrowUp"),
                                         QStringLiteral("ArrowDown"), QStringLiteral("ArrowLeft"),
                                         QStringLiteral("ArrowRight"), QStringLiteral("Space")};
        const QString key = in.string("key", true);
        const QString selector = in.nonEmpty("selector", false);
        if (in.error.isEmpty() && !keys.contains(key))
            in.refuse(QStringLiteral("key must be one of %1").arg(keys.join(QStringLiteral(", "))));
        request = {{QStringLiteral("op"), QStringLiteral("press")}, {QStringLiteral("key"), key}};
        if (!selector.isEmpty())
            request.insert(QStringLiteral("selector"), selector);
        break;
    }
    case BROWSER_SCROLL: {
        const bool hasBy = in.value("by").isValid();
        const bool hasTo = in.value("to").isValid();
        const double by = in.number("by", 1);
        const QString to = in.string("to", false);
        const QString selector = in.nonEmpty("selector", false);
        if (in.error.isEmpty() && int(hasBy) + int(hasTo) + int(!selector.isEmpty()) > 1)
            in.refuse(QStringLiteral("give one of by, to and selector, not more"));
        if (in.error.isEmpty() && !(qIsFinite(by) && qAbs(by) <= MaxScrollScreens))
            in.refuse(QStringLiteral("by must be a number of screens from -%1 to %1").arg(MaxScrollScreens));
        if (in.error.isEmpty() && hasTo && to != QLatin1String("top") && to != QLatin1String("bottom"))
            in.refuse(QStringLiteral("to must be top or bottom"));
        // The page script stops waiting for a page that never settles then.
        request = {{QStringLiteral("op"), QStringLiteral("scroll")},
                   {QStringLiteral("timeout_ms"), double(pendingAction(id)->msLeft())}};
        if (!selector.isEmpty()) {
            request.insert(QStringLiteral("selector"), selector);
            // The page's address then names the element (nameInAddress), within
            // what the list of browser panes carries to a remote client.
            request.insert(QStringLiteral("url_max"), double(REMOTE_BROWSER_URL_MAX));
        } else if (hasTo) {
            request.insert(QStringLiteral("to"), to);
        } else {
            request.insert(QStringLiteral("by"), by);
        }
        break;
    }
    }
    if (!in.error.isEmpty()) {
        finishAction(id, BROWSER_REFUSED, errorResult(in.error));
        return;
    }
    runPageHelper(id, request, false, [id, action](NativeWebView *self, const QJsonObject &answer) {
        QJsonObject result = answer;
        if (action == BROWSER_READ) {
            // From WebKit, not the page, whose scripts can hide document.title.
            const QJsonObject info = pageInfo(self->m_webView);
            result.insert(QStringLiteral("url"), info.value(QStringLiteral("url")));
            result.insert(QStringLiteral("title"), info.value(QStringLiteral("title")));
        }
        self->finishAction(id, BROWSER_OK, result);
    });
}

// WAIT: answered once all it was given holds, as pollActions checks.
void NativeWebView::startWait(quint64 id, const QVariantMap &args)
{
    ActionArgs in{args};
    const QString selector = in.nonEmpty("selector", false);
    const QString text = in.nonEmpty("text", false);
    const bool load = in.boolean("load", false);
    if (in.error.isEmpty() && selector.isEmpty() && text.isEmpty() && !load)
        in.refuse(QStringLiteral("give selector, text or load: true"));
    if (!in.error.isEmpty()) {
        finishAction(id, BROWSER_REFUSED, errorResult(in.error));
        return;
    }
    PendingAction *a = pendingAction(id);
    a->selector = selector;
    a->text = text;
    a->load = load;
    // Looked at once now, so a page that already shows it answers at once.
    pollActions();
}

// WAIT looks again, and NAVIGATE checks on a load that sends no event: a move
// within the page (to an anchor, or back to one) never starts a load, and a
// load stopped after another replaced it ends with nothing left to wait for.
void NativeWebView::pollActions()
{
    if (m_tearingDown)
        return;
    const bool busy = m_webView.loading || m_deferredUrl.isValid();
    QList<quint64> ids;
    for (const auto &entry : m_actions)
        ids << entry.first;
    // Answering runs QML, which may end other actions, or the item.
    QPointer<NativeWebView> self(this);
    for (quint64 id : std::as_const(ids)) {
        if (!self)
            return;
        PendingAction *a = pendingAction(id);
        if (!a || a->parked)
            continue;
        if (a->action == BROWSER_SAVE) {
            // A server need not say how much it sends, or may say less.
            if (a->download && [a->download received] > int64_t(BROWSER_SAVE_MAX_BYTES))
                finishAction(id, BROWSER_FAILED, errorResult(tooLargeText()));
            continue;
        }
        const qint64 now = a->clock.elapsed();
        if (a->action == BROWSER_NAVIGATE) {
            if (busy) {
                a->idleSinceMs = -1;
                continue;
            }
            if (a->idleSinceMs < 0)
                a->idleSinceMs = now;
            if (now - a->idleSinceMs < LoadSettleMs)
                continue;
            if (a->checking)
                continue;
            if (a->following)
                finishAction(id, BROWSER_FAILED, errorResult(QStringLiteral("the load was stopped before it finished")));
            else if (!a->navigationStarted)
                finishNavigate(id);
        } else if (a->action == BROWSER_WAIT) {
            if (busy)
                a->lastBusyMs = now;
            if (a->checking || (a->load && (busy || now - a->lastBusyMs < LoadSettleMs)))
                continue;
            if (a->selector.isEmpty() && a->text.isEmpty()) {
                finishAction(id, BROWSER_OK, QJsonObject{{QStringLiteral("waited_ms"), double(now)}});
                continue;
            }
            QJsonObject request{{QStringLiteral("op"), QStringLiteral("check")}};
            if (!a->selector.isEmpty())
                request.insert(QStringLiteral("selector"), a->selector);
            if (!a->text.isEmpty())
                request.insert(QStringLiteral("text"), a->text);
            a->checking = true;
            // A check that fails, as when the page is replaced while it runs,
            // is tried again on the next poll.
            runPageHelper(id, request, true, [id](NativeWebView *self, const QJsonObject &answer) {
                PendingAction *a = self->pendingAction(id);
                if (!a)
                    return;
                a->checking = false;
                if (answer.value(QStringLiteral("met")).toBool())
                    self->finishAction(id, BROWSER_OK,
                                       QJsonObject{{QStringLiteral("waited_ms"), double(a->clock.elapsed())}});
            });
        }
    }
}

// Runs one of PageHelpers' operations in the main frame and hands its answer
// to `then`, unless the action has been answered meanwhile. A refusal or a
// failure in the page answers the action here instead; with
// tolerateScriptErrors, a script that did not run hands `then` an empty answer.
void NativeWebView::runPageHelper(quint64 actionId, const QJsonObject &request, bool tolerateScriptErrors,
                                  const PageAnswer &then, const QList<QByteArray> &blobs)
{
    @autoreleasepool {
        QPointer<NativeWebView> self(this);
        const PageAnswer next = then;
        NSString *json = QString::fromUtf8(QJsonDocument(request).toJson(QJsonDocument::Compact)).toNSString();
        NSMutableDictionary *arguments = [NSMutableDictionary dictionaryWithObject:json forKey:@"request"];
        if (!blobs.isEmpty()) {
            NSMutableArray *list = [NSMutableArray arrayWithCapacity:NSUInteger(blobs.size())];
            for (const QByteArray &blob : blobs)
                [list addObject:[[[NSString alloc] initWithBytes:blob.constData() length:NSUInteger(blob.size())
                                                        encoding:NSASCIIStringEncoding] autorelease]];
            arguments[@"blobs"] = list;
        }
        [m_webView callAsyncJavaScript:PageHelpers arguments:arguments inFrame:nil
                        inContentWorld:[WKContentWorld worldWithName:AgentWorldName]
                     completionHandler:^(id value, NSError *error) {
            if (!self || self->m_tearingDown || !self->pendingAction(actionId))
                return;
            QJsonDocument doc;
            if (!error && [value isKindOfClass:[NSString class]])
                doc = QJsonDocument::fromJson(QString::fromNSString(value).toUtf8());
            if (error || !doc.isObject()) {
                if (tolerateScriptErrors)
                    next(self, QJsonObject());
                else
                    self->finishAction(actionId, BROWSER_FAILED,
                                       errorResult(error ? errorText(error) : QStringLiteral("the page gave no answer")));
                return;
            }
            const QJsonObject answer = doc.object();
            if (answer.contains(QStringLiteral("error"))) {
                const bool refused = answer.value(QStringLiteral("refused")).toBool();
                self->finishAction(actionId, refused ? BROWSER_REFUSED : BROWSER_FAILED,
                                   errorResult(answer.value(QStringLiteral("error")).toString()));
                return;
            }
            next(self, answer);
        }];
    }
}

// In the page's own world, so the script sees the page's variables.
void NativeWebView::startEval(quint64 actionId, const QVariantMap &args)
{
    ActionArgs in{args};
    const QString script = in.nonEmpty("script", true);
    if (!in.error.isEmpty()) {
        finishAction(actionId, BROWSER_REFUSED, errorResult(in.error));
        return;
    }
    @autoreleasepool {
        QPointer<NativeWebView> self(this);
        [m_webView evaluateJavaScript:script.toNSString() completionHandler:^(id value, NSError *error) {
            if (!self)
                return;
            if (error)
                self->finishAction(actionId, BROWSER_FAILED, errorResult(evalErrorText(error)));
            else
                self->finishAction(actionId, BROWSER_OK, QJsonObject{{QStringLiteral("result"), jsonValue(value)}});
        }];
    }
}

// The console messages since the last call, as consoleMessages() gives them
// and taking them too. The newest are kept when they are too many for one
// answer; "dropped" then counts the older ones left out.
void NativeWebView::startConsole(quint64 id)
{
    // An entry's JSON beyond its text: its keys, level, time and quoting, and
    // as much again for a network entry's keys and status.
    constexpr qsizetype EntryOverheadBytes = 80;
    QList<QJsonObject> kept;
    qsizetype bytes = 0;
    int dropped = 0;
    for (qsizetype i = m_console.size() - 1; i >= 0; --i) {
        const ConsoleEntry &e = m_console.at(i);
        const bool network = e.level == QLatin1String("network");
        bytes += e.text.toUtf8().size() + EntryOverheadBytes;
        if (network)
            bytes += e.url.toUtf8().size() + e.error.toUtf8().size() + e.method.size() + e.type.size()
                   + EntryOverheadBytes;
        if (bytes > MaxConsoleAnswerBytes) {
            dropped = int(i + 1);
            break;
        }
        // With the offset, so the time is the same moment wherever it is read.
        const QDateTime time = e.time.toOffsetFromUtc(e.time.offsetFromUtc());
        QJsonObject m{{QStringLiteral("level"), e.level}, {QStringLiteral("text"), e.text},
                      {QStringLiteral("time"), time.toString(Qt::ISODateWithMs)}};
        if (network)
            putNetworkFields(e.method, e.url, e.status, e.error, e.type,
                             [&m](const QString &k, const QVariant &v) { m.insert(k, QJsonValue::fromVariant(v)); });
        kept.prepend(m);
    }
    m_console.clear();
    QJsonArray messages;
    for (const QJsonObject &m : std::as_const(kept))
        messages.append(m);
    QJsonObject result{{QStringLiteral("messages"), messages}};
    if (dropped)
        result.insert(QStringLiteral("dropped"), dropped);
    if (m_dialog)
        result.insert(QStringLiteral("dialog"), dialogInfo());
    finishAction(id, BROWSER_OK, result);
}

// DIALOG: the waiting dialog answered as the AI tool asks.
void NativeWebView::startDialog(quint64 id, const QVariantMap &args)
{
    ActionArgs in{args};
    if (!in.value("accept").isValid())
        in.refuse(QStringLiteral("accept is missing"));
    const bool accept = in.boolean("accept", false);
    const bool hasText = in.value("text").isValid();
    const QString text = in.string("text", false);
    if (in.error.isEmpty() && hasText && !accept)
        in.refuse(QStringLiteral("text is a prompt's answer to OK: give it with accept true"));
    if (in.error.isEmpty() && hasText && m_dialog && m_dialog->kind != PageDialog::Prompt)
        in.refuse(QStringLiteral("text answers a prompt, and the page's dialog is %1")
                      .arg(m_dialog->kind == PageDialog::Alert ? QStringLiteral("an alert") : QStringLiteral("a confirm")));
    if (!in.error.isEmpty()) {
        finishAction(id, BROWSER_REFUSED, errorResult(in.error));
        return;
    }
    if (!m_dialog) {
        finishAction(id, BROWSER_FAILED, errorResult(QStringLiteral("no dialog open")));
        return;
    }
    QJsonObject result{{QStringLiteral("kind"), m_dialog->kindName()},
                       {QStringLiteral("message"), clipped(m_dialog->message, MaxDialogTextForAi)},
                       {QStringLiteral("accepted"), accept}};
    if (m_dialog->kind == PageDialog::Prompt && accept)
        result.insert(QStringLiteral("text"), clipped(hasText ? text : m_dialog->defaultText, MaxDialogTextForAi));
    answerDialog(accept, hasText ? &text : nullptr, false);
    finishAction(id, BROWSER_OK, result);
}

// UPLOAD's files, read off the main thread: one may be large, on a slow disk,
// or wait for the person to let CRT Plus read its folder.
struct NativeWebView::UploadFile
{
    QString name;
    QByteArray base64;
    qint64 modifiedMs = 0;
};

static QString errnoText(int error)
{
    char text[256];
    if (strerror_r(error, text, sizeof text) != 0)
        return QStringLiteral("error %1").arg(error);
    return QString::fromLocal8Bit(text);
}

// Why one of UPLOAD's files could not be looked at, opened or read, from the
// call's errno.
static QString fileErrorText(int error)
{
    if (error == ENOENT || error == ENOTDIR)
        return QStringLiteral("does not exist");
    return QStringLiteral("cannot be read: %1").arg(errnoText(error));
}

// Why one of UPLOAD's files, as stat() found it, cannot be read: not a
// regular file, or more than the `room` bytes left. Nothing when it can.
static QString uploadFileProblem(const struct stat &st, qint64 room)
{
    if (S_ISDIR(st.st_mode))
        return QStringLiteral("is a folder");
    if (!S_ISREG(st.st_mode))
        return QStringLiteral("is not a regular file");
    if (st.st_size > room)
        return QStringLiteral("is %1 bytes, more than the %2 left of the %3 bytes one upload may hold")
            .arg(qint64(st.st_size)).arg(room).arg(BROWSER_UPLOAD_MAX_BYTES);
    return QString();
}

// Reads one of UPLOAD's files, of at most `room` bytes. Only a regular file
// is opened, as opening a pipe or a device can act on whoever is at its other
// end; it is opened for reading only, and checked again once open, in case it
// was replaced meanwhile (O_NONBLOCK keeps a pipe put there from blocking the
// open). Answers why not, or nothing.
static QString readUploadFile(const QByteArray &path, qint64 room, QByteArray &bytes, qint64 &modifiedMs)
{
    struct stat st;
    if (::stat(path.constData(), &st) != 0)
        return fileErrorText(errno);
    QString why = uploadFileProblem(st, room);
    if (!why.isEmpty())
        return why;
    const int fd = ::open(path.constData(), O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOCTTY);
    if (fd < 0)
        return fileErrorText(errno);
    // fstat() and read() never fail with ENOENT or ENOTDIR, so these are
    // always "cannot be read".
    if (::fstat(fd, &st) != 0)
        why = fileErrorText(errno);
    else
        why = uploadFileProblem(st, room);
    if (why.isEmpty()) {
        bytes.resize(qsizetype(st.st_size));
        qint64 done = 0;
        while (done < st.st_size) {
            const ssize_t n = ::read(fd, bytes.data() + done, size_t(st.st_size - done));
            if (n < 0 && errno == EINTR)
                continue;
            if (n < 0) {
                why = fileErrorText(errno);
                break;
            }
            if (n == 0)
                break;   // it shrank meanwhile
            done += n;
        }
        bytes.resize(qsizetype(done));
        modifiedMs = qint64(st.st_mtimespec.tv_sec) * 1000 + st.st_mtimespec.tv_nsec / 1000000;
    }
    ::close(fd);
    return why;
}

// UPLOAD: the paths checked here, the files read on a background queue, then
// handed to the page script as base64 text it turns back into bytes.
void NativeWebView::startUpload(quint64 id, const QVariantMap &args)
{
    ActionArgs in{args};
    const QString selector = in.nonEmpty("selector", true);
    const QVariant list = in.value("paths");
    QStringList paths;
    if (in.error.isEmpty() && !list.isValid())
        in.refuse(QStringLiteral("paths is missing"));
    if (in.error.isEmpty() && list.typeId() != QMetaType::QVariantList)
        in.refuse(QStringLiteral("paths must be a list of file paths"));
    if (in.error.isEmpty()) {
        const QVariantList items = list.toList();
        if (items.isEmpty() || items.size() > qsizetype(BROWSER_UPLOAD_MAX_FILES))
            in.refuse(QStringLiteral("paths must hold from 1 to %1 file paths").arg(BROWSER_UPLOAD_MAX_FILES));
        for (const QVariant &item : items) {
            if (!in.error.isEmpty())
                break;
            const QVariant v = unwrapJSValue(item);
            const QString path = v.toString();
            if (v.typeId() != QMetaType::QString)
                in.refuse(QStringLiteral("paths must be a list of file paths"));
            else if (path.contains(QChar(0)))
                in.refuse(QStringLiteral("a path holds a NUL character"));
            else if (!path.startsWith(QLatin1Char('/')))
                in.refuse(QStringLiteral("\"%1\" is not an absolute path: give the whole path, from /").arg(path));
            else
                paths << path;
        }
    }
    if (!in.error.isEmpty()) {
        finishAction(id, BROWSER_REFUSED, errorResult(in.error));
        return;
    }
    QPointer<NativeWebView> self(this);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        QList<UploadFile> files;
        QString error;
        qint64 total = 0;
        for (const QString &path : paths) {
            UploadFile file;
            QByteArray bytes;
            const QString why = readUploadFile(QFile::encodeName(path), qint64(BROWSER_UPLOAD_MAX_BYTES) - total,
                                               bytes, file.modifiedMs);
            if (!why.isEmpty()) {
                error = QStringLiteral("\"%1\" %2").arg(path, why);
                files.clear();
                break;
            }
            total += bytes.size();
            file.name = QFileInfo(path).fileName();
            file.base64 = bytes.toBase64();
            files << file;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self)
                self->uploadFilesRead(id, selector, files, error);
        });
    });
}

void NativeWebView::uploadFilesRead(quint64 id, const QString &selector, const QList<UploadFile> &files,
                                    const QString &error)
{
    if (m_tearingDown || !pendingAction(id))
        return;
    if (!error.isEmpty()) {
        finishAction(id, BROWSER_REFUSED, errorResult(error));
        return;
    }
    // A dialog opened while the files were read: the page script would wait
    // for it.
    if (m_dialog) {
        finishAction(id, BROWSER_FAILED, dialogResult(false));
        return;
    }
    const QMimeDatabase types;
    QJsonArray list;
    QList<QByteArray> blobs;
    for (const UploadFile &file : files) {
        // As the person's file chooser would give it: by the name's extension.
        const QMimeType type = types.mimeTypeForFile(file.name, QMimeDatabase::MatchExtension);
        list.append(QJsonObject{{QStringLiteral("name"), file.name},
                                {QStringLiteral("type"), type.isDefault() ? QString() : type.name()},
                                {QStringLiteral("last_modified"), double(file.modifiedMs)}});
        blobs << file.base64;
    }
    const QJsonObject request{{QStringLiteral("op"), QStringLiteral("upload")}, {QStringLiteral("selector"), selector},
                              {QStringLiteral("files"), list}};
    runPageHelper(id, request, false, [id](NativeWebView *self, const QJsonObject &answer) {
        self->finishAction(id, BROWSER_OK, answer);
    }, blobs);
}

// SAVE. The order of it: the path is looked at first, so that nothing is
// fetched for a file that could not be written; then what to save is got, the
// page itself from WebKit, else a download to a temp file; then it is written
// beside the path (FileSave), off the main thread; and last, if the action is
// still waited for, moved into place here, in one step. Until then nothing has
// changed at the path, and everything made is removed with the action.

static bool isWebAddress(NSURL *url)
{
    NSString *scheme = url.scheme.lowercaseString;
    return [scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"];
}

@implementation CRTSaveDownload {
    void (^_done)(NSString *why);
    WKDownload *_download;
    BOOL _stopped;
}

- (instancetype)initWithFile:(NSString *)file done:(void (^)(NSString *why))done
{
    if ((self = [super init])) {
        _file = [file copy];
        _done = [done copy];
    }
    return self;
}

- (void)dealloc
{
    [self stop];
    [_file release];
    [_mimeType release];
    [_address release];
    [super dealloc];
}

- (void)startIn:(WKWebView *)view request:(NSURLRequest *)request
{
    // The block keeps this object until WebKit has made the download.
    [view startDownloadUsingRequest:request completionHandler:^(WKDownload *download) {
        if (_stopped) {
            [download cancel:nil];
            return;
        }
        _download = [download retain];
        download.delegate = self;
    }];
}

- (int64_t)received
{
    return _download.progress.completedUnitCount;
}

- (void)stop
{
    _stopped = YES;
    [_done release];
    _done = nil;
    _download.delegate = nil;
    [_download cancel:nil];
    [_download release];
    _download = nil;
    // WebKit leaves what had come so far, and at times makes the file only
    // after it has said the download is cancelled (measured). So its folder
    // goes too, after which it can make none; tried again for one made
    // between the two.
    NSString *folder = _file.stringByDeletingLastPathComponent;
    for (int tries = 0; tries < 10; ++tries) {
        unlink(_file.fileSystemRepresentation);
        if (rmdir(folder.fileSystemRepresentation) == 0 || errno != ENOTEMPTY)
            break;
    }
}

// The download is over: tells `done`, which may release this object.
- (void)end:(NSString *)why
{
    _download.delegate = nil;
    [_download release];
    _download = nil;
    void (^done)(NSString *) = _done;
    _done = nil;
    if (!done)
        return;
    [[self retain] autorelease];
    done(why);
    [done release];
}

- (void)download:(WKDownload *)download decideDestinationUsingResponse:(NSURLResponse *)response
    suggestedFilename:(NSString *)suggestedFilename completionHandler:(void (^)(NSURL *destination))completionHandler
{
    NSString *why = nil;
    if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
        // Any page of an error is the server's, not what was asked for; 204
        // and 205 say there is nothing to save.
        const NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        if (status < 200 || status > 299 || status == 204 || status == 205)
            why = [NSString stringWithFormat:@"the server answered %ld (%@)", long(status),
                                             [NSHTTPURLResponse localizedStringForStatusCode:status]];
    }
    if (!why && response.expectedContentLength > int64_t(BROWSER_SAVE_MAX_BYTES))
        why = tooLargeText().toNSString();
    _mimeType = [response.MIMEType copy];
    _address = isWebAddress(response.URL) ? [response.URL.absoluteString copy] : nil;
    completionHandler(why ? nil : [NSURL fileURLWithPath:_file]);
    if (why)
        [self end:why];
}

// Without this WebKit follows a redirect to a data: address too.
- (void)download:(WKDownload *)download willPerformHTTPRedirection:(NSHTTPURLResponse *)response
    newRequest:(NSURLRequest *)request decisionHandler:(void (^)(WKDownloadRedirectPolicy policy))decisionHandler
{
    const bool follow = isWebAddress(request.URL);
    decisionHandler(follow ? WKDownloadRedirectPolicyAllow : WKDownloadRedirectPolicyCancel);
    if (!follow)
        [self end:[NSString stringWithFormat:@"the server sends on to a %@: address, which is not followed",
                                             request.URL.scheme]];
}

- (void)downloadDidFinish:(WKDownload *)download
{
    [self end:nil];
}

- (void)download:(WKDownload *)download didFailWithError:(NSError *)error resumeData:(NSData *)resumeData
{
    // A blob: address its page has taken back, or that stands for a stream
    // (MediaSource), which WebKit's own words do not say.
    const bool blob = [download.originalRequest.URL.scheme isEqualToString:@"blob"];
    [self end:blob ? @"there is no file behind the blob: address: the page has taken it back, or plays a video or "
                     @"audio through it piece by piece"
                   : errorText(error).toNSString()];
}

@end

// What SAVE writes: bytes, or a file of them to copy.
struct NativeWebView::SaveSource
{
    QByteArray bytes;
    QString file;
    QString mimeType;
    QString url;   // empty for none to tell
    bool fromWeb = false;
};

void NativeWebView::startSave(quint64 id, const QVariantMap &args)
{
    ActionArgs in{args};
    const QString path = in.nonEmpty("path", true);
    const bool replace = in.boolean("replace", false);
    const QString format = in.nonEmpty("format", false);
    const QString selector = in.nonEmpty("selector", false);
    const QString address = in.nonEmpty("url", false).trimmed();
    if (in.error.isEmpty() && path.contains(QChar(0)))
        in.refuse(QStringLiteral("path holds a NUL character"));
    if (in.error.isEmpty() && !path.startsWith(QLatin1Char('/')))
        in.refuse(QStringLiteral("path must be absolute, starting with /"));
    if (in.error.isEmpty() && int(!format.isEmpty()) + int(!selector.isEmpty()) + int(!address.isEmpty()) != 1)
        in.refuse(QStringLiteral("give one of format, selector and url"));
    static const QStringList formats = {QStringLiteral("html"), QStringLiteral("text"), QStringLiteral("pdf"),
                                        QStringLiteral("webarchive")};
    if (in.error.isEmpty() && !format.isEmpty() && !formats.contains(format))
        in.refuse(QStringLiteral("format must be html, text, pdf or webarchive"));
    const QUrl url(address);
    if (in.error.isEmpty() && !address.isEmpty()
        && (!url.isValid() || url.host().isEmpty()
            || (url.scheme() != QLatin1String("http") && url.scheme() != QLatin1String("https"))))
        in.refuse(QStringLiteral("\"%1\" is not a whole http or https address").arg(clipped(address, MaxAddressInResult)));
    if (!in.error.isEmpty()) {
        finishAction(id, BROWSER_REFUSED, errorResult(in.error));
        return;
    }
    PendingAction *a = pendingAction(id);
    a->path = path;
    a->replace = replace;
    // Off the main thread: the disk may be slow, or macOS ask the person first
    // whether CRT Plus may use the folder.
    QPointer<NativeWebView> self(this);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        std::string why;
        FileSave::check(QFile::encodeName(path).toStdString(), replace, why);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self || self->m_tearingDown || !self->pendingAction(id))
                return;
            if (!why.empty())
                self->finishAction(id, BROWSER_FAILED, errorResult(QString::fromStdString(why)));
            else if (!address.isEmpty())
                self->saveAddress(id, url.toNSURL());
            else if (!format.isEmpty())
                self->savePage(id, format);
            else
                self->saveElement(id, selector);
        });
    });
}

// The page itself, in one of SAVE's formats.
void NativeWebView::savePage(quint64 id, const QString &format)
{
    NSURL *url = m_webView.URL;
    if (!url) {
        finishAction(id, BROWSER_FAILED, errorResult(QStringLiteral("the browser pane shows no page yet")));
        return;
    }
    SaveSource source;
    source.fromWeb = isWebAddress(url);
    if (source.fromWeb || url.isFileURL)
        source.url = QString::fromNSString(url.absoluteString);
    if (format == QLatin1String("html") || format == QLatin1String("text")) {
        runPageHelper(id, QJsonObject{{QStringLiteral("op"), QStringLiteral("page")}, {QStringLiteral("format"), format}},
                      false, [id, source](NativeWebView *self, const QJsonObject &answer) {
            SaveSource page = source;
            page.bytes = answer.value(QStringLiteral("content")).toString().toUtf8();
            if (answer.value(QStringLiteral("mark")).toBool())
                page.bytes.prepend("\xEF\xBB\xBF");
            page.mimeType = answer.value(QStringLiteral("type")).toString();
            self->writeSave(id, page);
        });
        return;
    }
    const bool pdf = format == QLatin1String("pdf");
    source.mimeType = pdf ? QStringLiteral("application/pdf") : QStringLiteral("application/x-webarchive");
    QPointer<NativeWebView> self(this);
    void (^made)(NSData *, NSError *) = ^(NSData *data, NSError *error) {
        if (!self || self->m_tearingDown || !self->pendingAction(id))
            return;
        if (error || !data.length) {
            self->finishAction(id, BROWSER_FAILED, errorResult(error ? errorText(error)
                                                                     : QStringLiteral("WebKit gave nothing to save")));
            return;
        }
        SaveSource page = source;
        page.bytes = QByteArray::fromNSData(data);
        self->writeSave(id, page);
    };
    @autoreleasepool {
        if (pdf)
            [m_webView createPDFWithConfiguration:nil completionHandler:made];
        else
            [m_webView createWebArchiveDataWithCompletionHandler:made];
    }
}

// What the data: address `address` holds, read as browsers read one (the Fetch
// standard). WebKit can download one too, but by CFNetwork's rules: it keeps
// the escapes of one with a stray %, and a #fragment, and wants base64 padded.
static bool readDataAddress(const QByteArray &address, QByteArray &bytes, QString &mimeType)
{
    const qsizetype start = address.indexOf(':') + 1;
    const qsizetype hash = address.indexOf('#');
    const qsizetype end = hash < 0 ? address.size() : hash;
    const qsizetype comma = address.indexOf(',');
    if (comma < 0 || comma >= end)
        return false;
    const QByteArray type = address.mid(start, comma - start).trimmed();
    const qsizetype last = type.lastIndexOf(';');
    const bool base64 = last >= 0 && type.mid(last + 1).trimmed().toLower() == "base64";
    mimeType = QString::fromLatin1(type.split(';').first().trimmed().toLower());
    if (!mimeType.contains(QLatin1Char('/')))
        mimeType = QStringLiteral("text/plain");
    const auto digit = [&](qsizetype i) {
        const char c = i < end ? address[i] : ' ', letter = c | 0x20;
        return c >= '0' && c <= '9' ? c - '0' : letter >= 'a' && letter <= 'f' ? letter - 'a' + 10 : -1;
    };
    bytes.clear();
    bytes.reserve(end - comma);
    for (qsizetype i = comma + 1; i < end; ++i) {
        char c = address[i];
        if (c == '%' && digit(i + 1) >= 0 && digit(i + 2) >= 0) {
            c = char(digit(i + 1) << 4 | digit(i + 2));
            i += 2;
        }
        if (!base64 || !c || !strchr(" \t\n\f\r", c))
            bytes += c;
    }
    if (!base64)
        return true;
    for (int i = 0; i < 2 && bytes.endsWith('='); ++i)
        bytes.chop(1);
    if (bytes.size() % 4 == 1 || bytes.contains('='))
        return false;
    const auto decoded = QByteArray::fromBase64Encoding(bytes, QByteArray::AbortOnBase64DecodingErrors);
    bytes = decoded.decoded;
    return bool(decoded);
}

// What the element `selector` names shows or links to.
void NativeWebView::saveElement(quint64 id, const QString &selector)
{
    const QJsonObject request{{QStringLiteral("op"), QStringLiteral("source")}, {QStringLiteral("selector"), selector}};
    runPageHelper(id, request, false, [id](NativeWebView *self, const QJsonObject &answer) {
        static const QStringList schemes = {QStringLiteral("http"), QStringLiteral("https"), QStringLiteral("data"),
                                            QStringLiteral("blob")};
        // As the page has it: WebKit has made it whole, and encoded it. From
        // its bytes, as URLWithString would encode one with a | in it again.
        const QString address = answer.value(QStringLiteral("url")).toString();
        const QString scheme = address.section(QLatin1Char(':'), 0, 0).toLower();
        if (scheme == QLatin1String("data")) {
            SaveSource source;
            source.fromWeb = isWebAddress(self->m_webView.URL);
            if (readDataAddress(address.toUtf8(), source.bytes, source.mimeType))
                self->writeSave(id, source);
            else
                self->finishAction(id, BROWSER_FAILED, errorResult(
                    QStringLiteral("%1 has a data: address that cannot be read")
                        .arg(answer.value(QStringLiteral("what")).toString())));
            return;
        }
        NSURL *url = [NSURL URLWithDataRepresentation:address.toUtf8().toNSData() relativeToURL:nil];
        if (!url || !schemes.contains(scheme)) {
            self->finishAction(id, BROWSER_FAILED, errorResult(
                QStringLiteral("%1 has the address \"%2\": only an http, https, data or blob address is saved")
                    .arg(answer.value(QStringLiteral("what")).toString(), clipped(address, MaxAddressInResult))));
            return;
        }
        self->saveAddress(id, url);
    });
}

// What `url` sends, as WebKit downloads it: with the page's cookies and
// session, but through no page.
void NativeWebView::saveAddress(quint64 id, NSURL *url)
{
    @autoreleasepool {
        // A folder for this file alone, which goes with it (CRTSaveDownload).
        const QString folder = QString::fromNSString(NSTemporaryDirectory()) + QStringLiteral("/CRTPlus/save-")
            + QUuid::createUuid().toString(QUuid::Id128);
        if (!QDir().mkpath(folder)) {
            finishAction(id, BROWSER_FAILED, errorResult(QStringLiteral("could not create the folder %1").arg(folder)));
            return;
        }
        const QString file = QDir::cleanPath(folder + QStringLiteral("/download"));
        QPointer<NativeWebView> self(this);
        CRTSaveDownload *download = [[CRTSaveDownload alloc] initWithFile:file.toNSString() done:^(NSString *why) {
            PendingAction *a = self && !self->m_tearingDown ? self->pendingAction(id) : nullptr;
            if (!a)
                return;
            if (why) {
                self->finishAction(id, BROWSER_FAILED, errorResult(QString::fromNSString(why)));
                return;
            }
            SaveSource source;
            source.file = file;
            source.mimeType = QString::fromNSString(a->download.mimeType);
            source.url = QString::fromNSString(a->download.address);
            source.fromWeb = true;
            self->writeSave(id, source);
        }];
        pendingAction(id)->download = download;   // keeps it
        [download startIn:m_webView request:[NSURLRequest requestWithURL:url]];
    }
}

// Writes `bytes`, or the file `source`, to `saved`, until that is dropped. Why
// it could not, or nothing.
static std::string writeSaved(SavedFile &saved, const QByteArray &bytes, const QString &source)
{
    std::string why;
    const std::string dropped = "given up";
    if (source.isEmpty()) {
        for (qsizetype at = 0; at < bytes.size(); at += SaveChunkBytes) {
            if (saved.dropped)
                return dropped;
            if (!saved.file.write(bytes.constData() + at, size_t(qMin(bytes.size() - at, SaveChunkBytes)), why))
                return why;
        }
        return why;
    }
    QFile from(source);
    if (!from.open(QIODevice::ReadOnly))
        return "cannot read what was downloaded: " + from.errorString().toStdString();
    QByteArray chunk(SaveChunkBytes, Qt::Uninitialized);
    for (;;) {
        if (saved.dropped)
            return dropped;
        const qint64 n = from.read(chunk.data(), chunk.size());
        if (n < 0)
            return "cannot read what was downloaded: " + from.errorString().toStdString();
        if (n == 0)
            return why;
        if (saved.file.size() + uint64_t(n) > BROWSER_SAVE_MAX_BYTES)
            return tooLargeText().toStdString();
        if (!saved.file.write(chunk.constData(), size_t(n), why))
            return why;
    }
}

void NativeWebView::writeSave(quint64 id, const SaveSource &given)
{
    const SaveSource source = given;   // a block keeps no more of a reference than the address
    if (source.bytes.size() > qsizetype(BROWSER_SAVE_MAX_BYTES)) {
        finishAction(id, BROWSER_FAILED, errorResult(tooLargeText()));
        return;
    }
    PendingAction *a = pendingAction(id);
    const std::shared_ptr<SavedFile> saved = std::make_shared<SavedFile>();
    a->saved = saved;
    const QString path = a->path;
    const bool replace = a->replace;
    QPointer<NativeWebView> self(this);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        std::string why;
        if (saved->file.open(QFile::encodeName(path).toStdString(), replace, why)) {
            why = writeSaved(*saved, source.bytes, source.file);
            // As a browser marks what it downloads, for Gatekeeper. A volume
            // that keeps no such mark gets the file without it.
            if (source.fromWeb && why.empty()) {
                @autoreleasepool {
                    NSURL *made = [NSURL fileURLWithPath:@(saved->file.temporary().c_str())];
                    [made setResourceValue:@{(NSString *)kLSQuarantineTypeKey: (NSString *)kLSQuarantineTypeWebDownload}
                                    forKey:NSURLQuarantinePropertiesKey error:nil];
                }
            }
            if (why.empty())
                saved->file.close(why);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self)
                self->saveWritten(id, *saved, why, source);
        });
    });
}

void NativeWebView::saveWritten(quint64 id, SavedFile &saved, const std::string &problem, const SaveSource &source)
{
    PendingAction *a = pendingAction(id);
    if (m_tearingDown || !a)
        return;
    // All that could stop the action is looked at before the file is moved
    // into place, as it is answered as saved from then on. Its time too: the
    // timeout may be late, behind this in the event loop.
    if (sawBookmarks(*a)) {
        finishAction(id, BROWSER_REFUSED, bookmarksRefusal());
        return;
    }
    if (!a->msLeft()) {
        actionTimedOut(id);
        return;
    }
    std::string why = problem;
    if (why.empty())
        saved.file.commit(why);
    if (!why.empty()) {
        finishAction(id, BROWSER_FAILED, errorResult(QString::fromStdString(why)));
        return;
    }
    QJsonObject result{{QStringLiteral("path"), a->path}, {QStringLiteral("bytes"), double(saved.file.size())}};
    if (!source.mimeType.isEmpty())
        result.insert(QStringLiteral("mime_type"), source.mimeType);
    if (!source.url.isEmpty())
        result.insert(QStringLiteral("url"), source.url);
    finishAction(id, BROWSER_OK, result);
}

// SCREENSHOT: the visible page; with full_page, the whole page; with a
// selector, the element it names as CLICK finds it, brought into view first.
void NativeWebView::startScreenshot(quint64 id, const QVariantMap &args)
{
    ActionArgs in{args};
    const bool hasFullPage = in.value("full_page").isValid();
    const QString selector = in.nonEmpty("selector", false);
    const bool fullPage = in.boolean("full_page", false);
    if (in.error.isEmpty() && hasFullPage && !selector.isEmpty())
        in.refuse(QStringLiteral("give selector or full_page, not both"));
    if (!in.error.isEmpty()) {
        finishAction(id, BROWSER_REFUSED, errorResult(in.error));
        return;
    }
    if (selector.isEmpty()) {
        captureScreenshot(id, QRectF(), fullPage);
        return;
    }
    // The page script stops waiting for a page it scrolled to settle then.
    const QJsonObject request{{QStringLiteral("op"), QStringLiteral("box")},
                              {QStringLiteral("selector"), selector},
                              {QStringLiteral("timeout_ms"), double(pendingAction(id)->msLeft())}};
    runPageHelper(id, request, false, [id](NativeWebView *self, const QJsonObject &answer) {
        const QRectF box(answer.value(QStringLiteral("x")).toDouble(), answer.value(QStringLiteral("y")).toDouble(),
                         answer.value(QStringLiteral("width")).toDouble(),
                         answer.value(QStringLiteral("height")).toDouble());
        if (!(box.width() > 0 && box.height() > 0 && qIsFinite(box.x()) && qIsFinite(box.y()))) {
            self->finishAction(id, BROWSER_FAILED, errorResult(QStringLiteral("the element has no size on the page")));
            return;
        }
        self->captureScreenshot(id, box, true);
    });
}

// VIEWPORT: a fixed size for the page, or with reset the item's again. The
// answer is the page's own reading of its size.
void NativeWebView::startViewport(quint64 id, const QVariantMap &args)
{
    ActionArgs in{args};
    const bool hasReset = in.value("reset").isValid();
    const bool hasWidth = in.value("width").isValid();
    const bool hasHeight = in.value("height").isValid();
    const bool reset = in.boolean("reset", false);
    const double width = in.number("width", 0);
    const double height = in.number("height", 0);
    const auto side = [](double v) {
        return qIsFinite(v) && v == std::floor(v) && v >= BROWSER_VIEWPORT_MIN_SIDE && v <= BROWSER_VIEWPORT_MAX_SIDE;
    };
    if (in.error.isEmpty() && hasReset && !reset)
        in.refuse(QStringLiteral("reset must be true"));
    if (in.error.isEmpty() && reset && (hasWidth || hasHeight))
        in.refuse(QStringLiteral("give width and height, or reset, not both"));
    if (in.error.isEmpty() && !reset && !(hasWidth && hasHeight))
        in.refuse(QStringLiteral("give width and height, or reset: true"));
    if (in.error.isEmpty() && !reset && !(side(width) && side(height)))
        in.refuse(QStringLiteral("width and height must be whole numbers of CSS pixels from %1 to %2")
                      .arg(BROWSER_VIEWPORT_MIN_SIDE).arg(BROWSER_VIEWPORT_MAX_SIDE));
    if (!in.error.isEmpty()) {
        finishAction(id, BROWSER_REFUSED, errorResult(in.error));
        return;
    }
    setFixedViewport(reset ? QSize() : QSize(int(width), int(height)));
    // What the page will read, as WebKit lays it out (fitViewport).
    int wantWidth = 0, wantHeight = 0;
    @autoreleasepool {
        const CGFloat zoom = pageZoomOf(m_webView);
        wantWidth = int(std::floor(NSWidth(m_webView.frame) / zoom + 1e-6));
        wantHeight = int(std::floor(NSHeight(m_webView.frame) / zoom + 1e-6));
    }
    const QJsonObject request{{QStringLiteral("op"), QStringLiteral("viewport")},
                              {QStringLiteral("width"), wantWidth},
                              {QStringLiteral("height"), wantHeight},
                              {QStringLiteral("timeout_ms"),
                               double(qMin<qint64>(pendingAction(id)->msLeft(), ViewportSettleMs))}};
    runPageHelper(id, request, false, [id](NativeWebView *self, const QJsonObject &answer) {
        self->finishAction(id, BROWSER_OK, QJsonObject{{QStringLiteral("width"), answer.value(QStringLiteral("width"))},
                                                       {QStringLiteral("height"), answer.value(QStringLiteral("height"))}});
    });
}

// A PNG in a folder of CRT Plus's own in the user's temp folder, which macOS
// empties of old files by itself: of the view, else (`page`) of `rect` of the
// page, or of all of it when `rect` is empty.
void NativeWebView::captureScreenshot(quint64 id, const QRectF &rect, bool page)
{
    QString folder;
    @autoreleasepool {
        folder = QDir(QString::fromNSString(NSTemporaryDirectory())).filePath(QStringLiteral("CRTPlus"));
    }
    if (!QDir().mkpath(folder)) {
        finishAction(id, BROWSER_FAILED, errorResult(QStringLiteral("could not create the folder %1").arg(folder)));
        return;
    }
    const QString path = QDir(folder).filePath(
        QStringLiteral("browser-%1-%2.png")
            .arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss-zzz")),
                 QUuid::createUuid().toString(QUuid::Id128).left(8)));
    const SnapshotDone done = [id, path](NativeWebView *self, bool ok, const QString &error, int width, int height,
                                         qint64, double scale) {
        if (!ok) {
            self->finishAction(id, BROWSER_FAILED, errorResult(error));
            return;
        }
        QJsonObject result{{QStringLiteral("path"), path},
                           {QStringLiteral("width"), width},
                           {QStringLiteral("height"), height}};
        if (scale < 1)
            result.insert(QStringLiteral("scale"), scale);
        self->finishAction(id, BROWSER_OK, result);
    };
    if (page)
        writePageSnapshot(path, rect, done);
    else
        writeSnapshot(path, done);
}

// ---- the page's JavaScript dialogs and file chooser ------------------------

void NativeWebView::nativePersonInput()
{
    m_lastPersonInputMs = monotonicMs();
    m_personActed = true;
    m_mayAskForApp = true;
    guardKeyboard(viewHasKeyboard());
}

// One dialog at a time: WebKit waits for its answer before the page goes on.
// A second one meanwhile (a frame of another site, say), one while the item
// goes, and every one after the person asked for no more from this page, are
// answered as Cancel at once.
void NativeWebView::nativeDialogOpened(PageDialog *opened)
{
    std::unique_ptr<PageDialog> dialog(opened);
    if (m_tearingDown || m_dialog || m_suppressDialogs)
        return;
    ++m_pageDialogs;
    dialog->serial = ++m_lastDialogSerial;
    m_dialog = dialog.release();
    // A freeze's picture is not drawn while the page waits (measured): hide
    // the page now rather than leave it over the popup that asked for it.
    if (m_frozen && m_snapshot.isNull())
        hideBehindSnapshot();
    // The actions under way are answered from the event loop, as answering
    // runs QML, which must not run inside WebKit's call.
    QList<quint64> ids;
    for (const auto &entry : m_actions) {
        if (!entry.second->answered)
            ids << entry.first;
    }
    if (!ids.isEmpty()) {
        const quint64 serial = m_dialog->serial;
        QMetaObject::invokeMethod(this, [this, serial, ids] { failActionsForDialog(serial, ids); },
                                  Qt::QueuedConnection);
    }
    showDialogSheet();
}

// The actions under way as the dialog opened, still unanswered and the dialog
// still waiting, are answered BROWSER_FAILED: each would wait for the page,
// which runs nothing until the dialog is answered.
void NativeWebView::failActionsForDialog(quint64 dialogSerial, const QList<quint64> &ids)
{
    QPointer<NativeWebView> self(this);
    for (quint64 id : ids) {
        // Answering runs QML, which may end the dialog, other actions, or the item.
        if (!self || !m_dialog || m_dialog->serial != dialogSerial)
            return;
        const PendingAction *a = pendingAction(id);
        if (a && !a->answered)
            finishAction(id, BROWSER_FAILED, dialogResult(true));
    }
}

// A page's alert (OK alone), or its confirm or prompt (OK and Cancel), as its
// sheet shows it: named after `host`, the host of the frame that asks, as a
// page can word its message as anything, CRT Plus too. For the pane's page
// (NativeWebView::showDialogSheet) and the windows it opens (CRTWebPopup).
static NSAlert *pageDialogAlert(const QString &host, const QString &message, bool withCancel)
{
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    alert.messageText = host.isEmpty() ? @"This page says" : [NSString stringWithFormat:@"%@ says", host.toNSString()];
    alert.informativeText = clipped(message, MaxDialogTextShown).toNSString();
    [alert addButtonWithTitle:@"OK"];
    if (withCancel)
        [alert addButtonWithTitle:@"Cancel"];
    return alert;
}

// A prompt's text field on `alert`, holding `text`, with the keyboard as the
// sheet shows.
static NSTextField *addPromptField(NSAlert *alert, NSString *text)
{
    NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 300, 24)] autorelease];
    field.stringValue = text;
    alert.accessoryView = field;
    alert.window.initialFirstResponder = field;
    return field;
}

// The sheet that asks the person for files, one or more, folders or not, as
// the page's file input does.
static NSOpenPanel *filePanel(bool multiple, bool folders)
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowsMultipleSelection = multiple;
    panel.canChooseDirectories = folders;
    panel.canChooseFiles = YES;
    return panel;
}

// A sheet only while the page, or a window it opened, has the keyboard
// (pageHasKeyboard), so the person is at the pane: it blocks the whole
// window, every pane in it. Otherwise the dialog waits, and shows once the
// page or such a window has the keyboard (nativeBecameFirstResponder).
void NativeWebView::showDialogSheet()
{
    PageDialog *d = m_dialog;
    if (!d || d->sheet || m_tearingDown || m_webView.hidden || !pageHasKeyboard())
        return;
    @autoreleasepool {
        NSWindow *window = m_webView.window;
        if (!window)
            return;
        NSAlert *alert = pageDialogAlert(d->host, d->message, d->kind != PageDialog::Alert);
        NSTextField *field = d->kind == PageDialog::Prompt ? addPromptField(alert, d->defaultText.toNSString()) : nil;
        const bool offerSuppression = m_pageDialogs > 1;
        if (offerSuppression) {
            alert.showsSuppressionButton = YES;
            alert.suppressionButton.title = @"Don't let this page show more dialogs";
        }
        d->sheet = [alert retain];
        d->sheetParent = [window retain];
        const quint64 sheet = ++m_lastSheetSerial;
        d->sheetSerial = sheet;
        QPointer<NativeWebView> self(this);
        [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
            // Ended in code: answered otherwise, or the window changed.
            if (!self || self->m_tearingDown || !self->m_dialog || self->m_dialog->sheetSerial != sheet)
                return;
            if (offerSuppression && alert.suppressionButton.state == NSControlStateValueOn)
                self->m_suppressDialogs = true;
            const QString text = QString::fromNSString(field ? field.stringValue : @"");
            self->answerDialog(response == NSAlertFirstButtonReturn, field ? &text : nullptr, true);
        }];
    }
}

// The sheet ends, the dialog unanswered: it shows again once the page has the
// keyboard, in whichever window it is then.
void NativeWebView::endDialogSheet()
{
    PageDialog *d = m_dialog;
    if (!d || !d->sheet)
        return;
    @autoreleasepool {
        NSAlert *sheet = d->sheet;
        NSWindow *parent = d->sheetParent;
        d->sheet = nil;
        d->sheetParent = nil;
        d->sheetSerial = 0;
        [parent endSheet:sheet.window returnCode:NSModalResponseAbort];   // its handler answers nothing
        [sheet release];
        [parent release];
    }
}

// Answers the waiting dialog, once, and forgets it: OK (accept) or Cancel,
// and a prompt's answer to OK (null: the text it suggested). Its sheet is
// ended first, unless the answer came from it.
void NativeWebView::answerDialog(bool accept, const QString *text, bool fromSheet)
{
    std::unique_ptr<PageDialog> d(m_dialog);
    m_dialog = nullptr;
    if (!d)
        return;
    @autoreleasepool {
        if (d->sheet && !fromSheet)
            [d->sheetParent endSheet:d->sheet.window returnCode:NSModalResponseAbort];   // finds no dialog
        d->answer(accept, text ? *text : d->defaultText);
    }
}

// Answers the waiting dialog, if any, as Cancel, its sheet ended: before a
// load, which would wait for it, and as the item goes. So is the question of
// the page the load leaves (cancelAppQuestion).
void NativeWebView::dismissDialog()
{
    answerDialog(false, nullptr, false);
    cancelAppQuestion();
}

QJsonObject NativeWebView::dialogInfo() const
{
    QJsonObject info{{QStringLiteral("kind"), m_dialog->kindName()},
                     {QStringLiteral("message"), clipped(m_dialog->message, MaxDialogTextForAi)}};
    if (m_dialog->kind == PageDialog::Prompt)
        info.insert(QStringLiteral("default_text"), clipped(m_dialog->defaultText, MaxDialogTextForAi));
    return info;
}

// BROWSER_FAILED's result for an action the waiting dialog stopped: one
// under way as it opened, or one asked for while it waits.
QJsonObject NativeWebView::dialogResult(bool underway) const
{
    QString dialog = QStringLiteral("%1 dialog: \"%2\"").arg(m_dialog->kindName(),
                                                              clipped(m_dialog->message, MaxDialogTextInError));
    if (m_dialog->kind == PageDialog::Prompt)
        dialog += QStringLiteral(", which suggests \"%1\"").arg(clipped(m_dialog->defaultText, MaxDialogTextInError));
    QJsonObject result = errorResult(underway
        ? QStringLiteral("the page opened %1 %2 while this ran; what was asked may be partly done, and the page "
                         "waits for an answer")
              .arg(m_dialog->kind == PageDialog::Alert ? QStringLiteral("an") : QStringLiteral("a"), dialog)
        : QStringLiteral("the page is waiting for an answer to its %1; nothing was done").arg(dialog));
    result.insert(QStringLiteral("dialog"), dialogInfo());
    return result;
}

// An AI tool's action that can run the page's code is under way, or one ended
// a moment ago and the person has not clicked or typed in the page since: a
// file chooser or another app the page asks for now is taken as the tool's
// doing.
bool NativeWebView::aiGesture() const
{
    for (const auto &entry : m_actions) {
        if (runsPageCode(entry.second->action))
            return true;
    }
    return m_lastAiGestureMs >= 0 && monotonicMs() - m_lastAiGestureMs < AiGestureMs
        && m_lastPersonInputMs < m_lastAiGestureMs;
}

// A file chooser the page, or a window it opened (CRTWebPopup), asks for now:
// whether it is an AI tool's doing (aiGesture), the actions that may have
// asked for it then told that none was shown.
bool NativeWebView::nativeFileChooserByAi()
{
    if (!aiGesture())
        return false;
    for (const auto &entry : m_actions) {
        if (runsPageCode(entry.second->action))
            entry.second->fileChooserCancelled = true;
    }
    return true;
}

// The page asks for files, as when its file input is clicked. A sheet only for
// the person: while the page, or a window it opened, has the keyboard, no
// other sheet shows, and it is not an AI tool's doing. Otherwise answered with
// nothing chosen: an AI tool gives files with UPLOAD, which never comes this
// way, so the person's chooser only ever answers what the person chose.
void NativeWebView::nativeFileChooserOpened(FileChooser *opened)
{
    std::unique_ptr<FileChooser> chooser(opened);
    if (m_tearingDown || nativeFileChooserByAi())
        return;
    @autoreleasepool {
        NSWindow *window = m_webView.window;
        if (m_fileChooser || m_dialog || !window || window.attachedSheet || m_webView.hidden || !pageHasKeyboard())
            return;
        NSOpenPanel *panel = filePanel(chooser->multiple, chooser->folders);
        chooser->panel = [panel retain];
        chooser->sheetParent = [window retain];
        const quint64 sheet = ++m_lastSheetSerial;
        chooser->sheetSerial = sheet;
        m_fileChooser = chooser.release();
        QPointer<NativeWebView> self(this);
        [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
            if (!self || self->m_tearingDown || !self->m_fileChooser || self->m_fileChooser->sheetSerial != sheet)
                return;
            std::unique_ptr<FileChooser> done(self->m_fileChooser);
            self->m_fileChooser = nullptr;
            done->answer(response == NSModalResponseOK ? panel.URLs : nil);
        }];
    }
}

// Answers the file chooser with nothing chosen, its sheet ended.
void NativeWebView::cancelFileChooser()
{
    std::unique_ptr<FileChooser> chooser(m_fileChooser);
    m_fileChooser = nullptr;
    if (!chooser)
        return;
    @autoreleasepool {
        if (chooser->panel)
            [chooser->sheetParent endSheet:chooser->panel returnCode:NSModalResponseCancel];   // finds no chooser
        chooser->answer(nil);
    }
}

// ---- other apps the page would open ----------------------------------------

// The question whether the site at `host`, empty when it is not known, may
// open `address` in `app`: the page's dialog (pageDialogAlert) in words of its
// own. Return is no shortcut for Open, as the person may be typing in the page
// when it shows, and Open takes no click yet (showAppQuestion).
static NSAlert *appQuestionAlert(const QString &host, NSURL *app, NSURL *address)
{
    // Finder's name for it, without the .app it may be set to show.
    NSString *name = [[NSFileManager defaultManager] displayNameAtPath:app.path];
    if ([name.pathExtension caseInsensitiveCompare:@"app"] == NSOrderedSame)
        name = name.stringByDeletingPathExtension;
    NSString *site = host.isEmpty() ? @"A web page" : host.toNSString();
    NSString *asks = [NSString stringWithFormat:@"It asks %@ to open:\n%@", name, address.absoluteString];
    NSAlert *alert = pageDialogAlert(host, QString::fromNSString(asks), true);
    alert.messageText = [NSString stringWithFormat:@"%@ wants to open %@", site, name];
    NSButton *open = alert.buttons.firstObject;
    open.title = @"Open";
    open.keyEquivalent = @"";
    open.enabled = NO;
    return alert;
}

// The page, or a window it opened (CRTWebPopup), goes to an address: whether
// it is one another app opens, as mailto: or an app's own scheme. The item's
// own load, as of an address the person typed, is given to that app at once.
// Any other is asked about (showAppQuestion), a link the person clicked too:
// the page decides what a click does, and WebKit tells a script's click as
// theirs (measured). Nothing is asked or opened for an AI tool's doing, nor
// while another question waits, nor once the person has answered one, until
// they click or type in the page or load another: else a page could ask until
// they give in.
bool NativeWebView::nativeAppAsked(WKNavigationAction *action)
{
    NSURL *url = action.request.URL;
    if (m_tearingDown || !url || url.isFileURL || webKitLoads(action.request))
        return false;
    @autoreleasepool {
        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        if ([pageNavigation(action).crtSentFrom isKindOfClass:[NSNull class]]) {
            [workspace openURL:url];
            return true;
        }
        NSURL *app = [workspace URLForApplicationToOpenURL:url];
        if (!app)
            return false;
        for (const auto &entry : m_actions)
            entry.second->otherApp = clipped(QString::fromNSString(url.absoluteString), MaxAddressInResult);
        if (aiGesture() || m_appQuestion || !m_mayAskForApp)
            return true;
        m_appQuestion = new AppQuestion;
        m_appQuestion->address = [url retain];
        m_appQuestion->alert = [appQuestionAlert(askingHost(action), app, url) retain];
    }
    showAppQuestion();
    return true;
}

// The question as a sheet, only while the page, or a window it opened, has the
// keyboard, as a dialog's (showDialogSheet), and no other sheet is up: one
// behind that would come up under a click meant for the one in front.
void NativeWebView::showAppQuestion()
{
    AppQuestion *question = m_appQuestion;
    if (!question || question->sheetParent || m_tearingDown || m_webView.hidden || !pageHasKeyboard())
        return;
    @autoreleasepool {
        NSWindow *window = m_webView.window;
        if (!window)
            return;
        if (window.attachedSheet) {
            QTimer::singleShot(AppQuestionHoldMs, this, &NativeWebView::showAppQuestion);
            return;
        }
        question->sheetParent = [window retain];
        NSAlert *alert = question->alert;
        QPointer<NativeWebView> self(this);
        [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
            // Ended in code (cancelAppQuestion).
            if (!self || !self->m_appQuestion || self->m_appQuestion->alert != alert)
                return;
            std::unique_ptr<AppQuestion> answered(self->m_appQuestion);
            self->m_appQuestion = nullptr;
            self->m_mayAskForApp = false;
            if (response == NSAlertFirstButtonReturn)
                [[NSWorkspace sharedWorkspace] openURL:answered->address];
        }];
        NSButton *open = alert.buttons.firstObject;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, AppQuestionHoldMs * NSEC_PER_MSEC), dispatch_get_main_queue(),
                       ^{ open.enabled = YES; });
    }
}

// Forgets the question, shown or waiting, its sheet ended as Cancel: before a
// load of the item's own, as the item leaves its window, and as it goes. The
// page may ask again, as the person has not answered, or went to another.
void NativeWebView::cancelAppQuestion()
{
    std::unique_ptr<AppQuestion> question(m_appQuestion);
    m_appQuestion = nullptr;
    m_mayAskForApp = true;
    if (!question || !question->sheetParent)
        return;
    @autoreleasepool {
        [question->sheetParent endSheet:question->alert.window returnCode:NSModalResponseAbort];   // finds no question
    }
}

// ---- windows the page opens ------------------------------------------------

// A window the page opens, its page's size as the page asks for it (its
// features' width and height, in CSS pixels, which are points here), or, when
// it does not say, about a small browser window's; never smaller than the
// least, unless the pane is, nor larger than the pane less a margin. The bar
// above the page that shows its address is this high, the window's corners
// are cut this round, and the pane around it is dimmed this much.
static const CGFloat PopupDefaultWidth = 800;
static const CGFloat PopupDefaultHeight = 640;
static const CGFloat PopupMinWidth = 240;
static const CGFloat PopupMinHeight = 160;
static const CGFloat PopupPaneMargin = 16;
static const CGFloat PopupBarHeight = 28;
static const CGFloat PopupCornerRadius = 10;
static const CGFloat PopupDimming = 0.25;
static void *const PopupKVOContext = (void *)&PopupKVOContext;

// How far left of the window a hidden native view sits (syncNativeFrame).
static const CGFloat OffWindowGap = 100000;

// `r`, in the scene's coordinates (from the top left), in `host`'s.
static NSRect hostRect(NSView *host, const QRectF &r)
{
    return host.isFlipped ? NSMakeRect(r.x(), r.y(), r.width(), r.height())
                          : NSMakeRect(r.x(), NSHeight(host.bounds) - r.y() - r.height(), r.width(), r.height());
}

static NSArray *popupObservedKeys()
{
    return @[@"URL", @"hasOnlySecureContent"];
}

// Whether `event` is Command-`key`, no other modifier held.
static bool isCommandKey(NSEvent *event, NSString *key)
{
    const NSEventModifierFlags held = event.modifierFlags & (NSEventModifierFlagShift | NSEventModifierFlagControl
                                                             | NSEventModifierFlagOption | NSEventModifierFlagCommand);
    return held == NSEventModifierFlagCommand && [event.charactersIgnoringModifiers.lowercaseString isEqualToString:key];
}

// The page's address as the bar shows it: whole, so a long one is cut at its
// end and its host always shows, the host in the text's color, the rest
// dimmer.
static NSAttributedString *popupAddress(NSURL *url)
{
    if (!url)
        return [[[NSAttributedString alloc] init] autorelease];
    NSString *text = url.absoluteString ?: @"";
    NSFont *font = [NSFont systemFontOfSize:12];
    NSMutableAttributedString *shown = [[[NSMutableAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: font, NSForegroundColorAttributeName: [NSColor secondaryLabelColor]}] autorelease];
    const NSRange host = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].rangeOfHost;
    if (host.location != NSNotFound && NSMaxRange(host) <= text.length)
        [shown addAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:12 weight:NSFontWeightMedium],
                               NSForegroundColorAttributeName: [NSColor labelColor]} range:host];
    return shown;
}

// The window's frame, or the pane's dimming around it: the window's
// background, or the dimming's, under what it holds. Each takes the clicks and
// scrolls over it that nothing it holds takes, which would otherwise reach the
// Qt view under it and the item there: the pane's page is the person's again
// once the windows over it have closed.
@interface CRTPopupSurface : NSView
{
@public
    BOOL dims;
}
@end

@implementation CRTPopupSurface
- (void)drawRect:(NSRect)dirty
{
    [(dims ? [NSColor colorWithWhite:0 alpha:PopupDimming] : [NSColor windowBackgroundColor]) setFill];
    NSRectFill(dirty);
}

- (void)mouseDown:(NSEvent *)event {}
- (void)mouseDragged:(NSEvent *)event {}
- (void)mouseUp:(NSEvent *)event {}
- (void)rightMouseDown:(NSEvent *)event {}
- (void)rightMouseDragged:(NSEvent *)event {}
- (void)rightMouseUp:(NSEvent *)event {}
- (void)otherMouseDown:(NSEvent *)event {}
- (void)otherMouseDragged:(NSEvent *)event {}
- (void)otherMouseUp:(NSEvent *)event {}
- (void)scrollWheel:(NSEvent *)event {}
@end

// A window's page: says when it takes the keyboard, and when the person
// clicks or types in it, as the pane's page does (CRTWebView), so that the
// pane is focused with it and a file chooser is told apart as the person's.
@interface CRTPopupWebView : WKWebView
{
@public
    CRTWebPopup *popup;   // assign; cleared as the popup goes
}
@end

@implementation CRTPopupWebView
- (BOOL)becomeFirstResponder
{
    const BOOL became = [super becomeFirstResponder];
    if (became && popup && popup->owner)
        popup->owner->nativeFirstResponder(true);
    return became;
}

- (BOOL)resignFirstResponder
{
    const BOOL resigned = [super resignFirstResponder];
    if (resigned && popup && popup->owner)
        popup->owner->nativeFirstResponder(false);
    return resigned;
}

- (void)mouseDown:(NSEvent *)event
{
    if (popup && popup->owner)
        popup->owner->nativePersonInput();
    [super mouseDown:event];
}

- (void)mouseUp:(NSEvent *)event
{
    if (popup && popup->owner)
        popup->owner->nativePersonInput();
    [super mouseUp:event];
}

- (void)keyDown:(NSEvent *)event
{
    if (popup && popup->owner)
        popup->owner->nativePersonInput();
    [super keyDown:event];
}
@end

// The bar's address, which the person can select to copy: a click in it
// gives it the keyboard, and the pane is focused with it, as with a click in
// the page. Not from its becomeFirstResponder, which answers NO as the click
// begins: the window's field editor takes the keyboard within the click
// (measured).
@interface CRTPopupAddressField : NSTextField
{
@public
    CRTWebPopup *popup;   // assign; cleared as the popup goes
}
@end

@implementation CRTPopupAddressField
- (void)mouseDown:(NSEvent *)event
{
    [super mouseDown:event];
    if (popup && popup->owner && [popup hasKeyboard])
        popup->owner->nativeBecameFirstResponder();
}
@end

@implementation CRTWebPopup
{
    CRTPopupSurface *m_dimming;   // retained, as are the frame and the page
    CRTPopupSurface *m_frame;
    CRTPopupWebView *m_view;
    NSImageView *m_lock;          // the bar's; the frame keeps them
    CRTPopupAddressField *m_address;
    NSButton *m_closeButton;
    NSBox *m_line;
    id m_keyMonitor;              // retained
    // The NSAlert or NSOpenPanel that shows as its sheet, and the window it
    // is on, both retained while one shows, as the item holds its own.
    id m_sheet;
    NSWindow *m_sheetParent;
    // The `done` of each picture asked for whose WebKit picture has not come
    // (pictureThen:), copied; the array retained.
    NSMutableArray *m_pictureWaits;
    NSSize m_size;                // the frame's, as the page asks for it
    QRectF m_pane;                // the pane and the frame, as last placed
    QRectF m_placed;
    BOOL m_closed;
}

- (instancetype)initWithOwner:(NativeWebView *)item configuration:(WKWebViewConfiguration *)configuration
                     features:(WKWindowFeatures *)features inspectable:(BOOL)inspectable
{
    if (!(self = [super init]))
        return nil;
    owner = item;
    // The page's size and the bar above it, in whole points.
    const CGFloat width = std::round(std::max(features.width ? features.width.doubleValue : PopupDefaultWidth,
                                              PopupMinWidth));
    const CGFloat height = std::round(std::max(features.height ? features.height.doubleValue : PopupDefaultHeight,
                                               PopupMinHeight));
    m_size = NSMakeSize(width, height + PopupBarHeight);
    m_pictureWaits = [[NSMutableArray alloc] init];

    // Hidden until the item places them (placeIn:hidden:).
    m_dimming = [[CRTPopupSurface alloc] initWithFrame:NSZeroRect];
    m_dimming->dims = YES;
    m_dimming.hidden = YES;
    m_frame = [[CRTPopupSurface alloc] initWithFrame:NSMakeRect(0, 0, m_size.width, m_size.height)];
    m_frame.autoresizesSubviews = NO;   // laid out as it is placed (layOut)
    m_frame.hidden = YES;
    roundCorners(m_frame, PopupCornerRadius);

    m_lock = [[[NSImageView alloc] initWithFrame:NSZeroRect] autorelease];
    m_lock.imageScaling = NSImageScaleProportionallyDown;
    m_lock.contentTintColor = [NSColor secondaryLabelColor];
    [m_frame addSubview:m_lock];
    m_address = [CRTPopupAddressField labelWithString:@""];   // one of its class (measured)
    m_address->popup = self;
    m_address.selectable = YES;   // to copy, never to change
    m_address.lineBreakMode = NSLineBreakByTruncatingTail;
    m_address.maximumNumberOfLines = 1;
    [m_frame addSubview:m_address];
    m_closeButton = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"xmark"
                                                        accessibilityDescription:@"Close"]
                                       target:self action:@selector(closeClicked:)];
    m_closeButton.bordered = NO;
    m_closeButton.contentTintColor = [NSColor secondaryLabelColor];
    m_closeButton.toolTip = @"Close";
    [m_frame addSubview:m_closeButton];
    // The bar's lowest point, so the page has all the height it asked for.
    m_line = [[[NSBox alloc] initWithFrame:NSZeroRect] autorelease];
    m_line.boxType = NSBoxSeparator;
    [m_frame addSubview:m_line];

    m_view = [[CRTPopupWebView alloc] initWithFrame:NSZeroRect configuration:configuration];
    m_view->popup = self;
    m_view.inspectable = inspectable;
    m_view.navigationDelegate = self;
    m_view.UIDelegate = self;
    [m_frame addSubview:m_view];
    [self layOut];
    for (NSString *key in popupObservedKeys())
        [m_view addObserver:self forKeyPath:key options:0 context:PopupKVOContext];
    [self showAddress];

    // Command-W while it has the keyboard closes it, not the pane: the menu
    // bar's Close would take the key first, as the window's Qt view hands no
    // Command key to the views in it (QNSView's performKeyEquivalent:). The
    // handler does not retain the popup, which removes it before it goes
    // (tearDown), and closes it from the event loop: closing within the
    // handler would remove the monitor that runs it.
    __block CRTWebPopup *popup = self;
    m_keyMonitor = [[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown
                                                          handler:^NSEvent *(NSEvent *event) {
        if (popup->m_closed || !isCommandKey(event, @"w") || event.window != popup->m_frame.window
            || ![popup hasKeyboard])
            return event;
        [popup performSelector:@selector(close) withObject:nil afterDelay:0 inModes:@[NSRunLoopCommonModes]];
        return nil;
    }] retain];
    return self;
}

- (void)dealloc
{
    [self tearDown];
    [m_pictureWaits release];
    [super dealloc];
}

- (WKWebView *)webView
{
    return m_view;
}

- (BOOL)hasKeyboard
{
    NSResponder *r = m_frame.window.firstResponder;
    return r && [r isKindOfClass:[NSView class]] && [(NSView *)r isDescendantOf:m_frame];
}

// The bar along the frame's top, the page under it, as the frame is now.
- (void)layOut
{
    const NSRect bounds = m_frame.bounds;
    const CGFloat width = NSWidth(bounds);
    const CGFloat barY = std::max<CGFloat>(0, NSHeight(bounds) - PopupBarHeight);
    m_lock.frame = NSMakeRect(10, barY + 6, 16, 16);
    m_address.frame = NSMakeRect(32, barY + 5, std::max<CGFloat>(0, width - 68), 18);
    m_closeButton.frame = NSMakeRect(std::max<CGFloat>(0, width - 28), barY + 4, 20, 20);
    m_line.frame = NSMakeRect(0, barY, width, 1);
    m_view.frame = NSMakeRect(0, 0, width, barY);
}

- (void)showIn:(NSView *)host
{
    if (m_closed || !host || m_frame.superview == host)
        return;
    [self leaveHost];
    [host addSubview:m_dimming];
    [host addSubview:m_frame];
}

- (void)leaveHost
{
    [self endSheet];
    // The keyboard it has goes to the window's view, not the window
    // (NativeWebView::releaseKeyboard).
    NSView *host = m_frame.superview;
    if (host && [self hasKeyboard])
        [host.window makeFirstResponder:host];
    [m_dimming removeFromSuperview];
    [m_frame removeFromSuperview];
}

// The dimming over all of the pane, the frame within its margin, centred, on
// the pane's whole device pixels as the pane is on them (syncNativeFrame):
// whole points from its edges. Hidden, both keep their size and sit left of
// the window, as the pane's page does. Never placed yet and given no pane,
// the frame takes the size it asks for, so its page is not laid out at none.
- (void)placeIn:(const QRectF &)pane hidden:(BOOL)hidden
{
    NSView *host = m_frame.superview;
    if (m_closed || !host)
        return;
    if (!pane.isEmpty()) {
        QRectF room = pane.adjusted(PopupPaneMargin, PopupPaneMargin, -PopupPaneMargin, -PopupPaneMargin);
        if (room.width() < PopupMinWidth || room.height() < PopupMinHeight)
            room = pane;
        const double width = std::min<double>(m_size.width, std::floor(room.width()));
        const double height = std::min<double>(m_size.height, std::floor(room.height()));
        m_pane = pane;
        m_placed = QRectF(room.left() + std::floor((room.width() - width) / 2),
                          room.top() + std::floor((room.height() - height) / 2), width, height);
    } else if (m_placed.isEmpty()) {
        m_placed = QRectF(0, 0, m_size.width, m_size.height);
        m_pane = m_placed;
    }
    NSRect dimming = hostRect(host, m_pane);
    NSRect frame = hostRect(host, m_placed);
    if (hidden) {
        dimming.origin.x = -(NSWidth(dimming) + OffWindowGap);
        frame.origin.x = -(NSWidth(frame) + OffWindowGap);
    }
    if (!NSEqualRects(m_dimming.frame, dimming))
        m_dimming.frame = dimming;
    if (!NSEqualRects(m_frame.frame, frame)) {
        m_frame.frame = frame;
        [self layOut];
    }
    if (bool(m_dimming.hidden) != bool(hidden))
        m_dimming.hidden = hidden;
    if (bool(m_frame.hidden) != bool(hidden))
        m_frame.hidden = hidden;
}

- (void)hide
{
    m_dimming.hidden = YES;
    m_frame.hidden = YES;
}

- (void)matchOpacity:(CGFloat)opacity cornerRadius:(CGFloat)radius
{
    m_dimming.alphaValue = opacity;
    m_frame.alphaValue = opacity;
    roundCorners(m_dimming, radius);
}

- (QRectF)placed
{
    return m_placed;
}

// Its bar as AppKit draws it and its page as WebKit pictures it, its corners
// cut, in the window's pixels. A page that waits on a dialog gives no picture
// until the dialog is answered, as the pane's does (measured there), so one
// with a sheet up gets none at once. One that closes before WebKit's picture
// comes answers as closed (tearDown): WebKit need not answer for a view it
// has taken down, and a freeze waits for every picture. WebKit's, if it
// comes after, is dropped.
- (void)pictureThen:(void (^)(QImage picture, BOOL closed))done
{
    const NSRect bounds = m_frame.bounds;
    if (m_closed || m_sheet || NSIsEmptyRect(bounds)) {
        done(QImage(), m_closed);
        return;
    }
    NSBitmapImageRep *rep = [m_frame bitmapImageRepForCachingDisplayInRect:bounds];
    QImage bar;
    if (rep) {
        [m_frame cacheDisplayInRect:bounds toBitmapImageRep:rep];
        if (CGImageRef cg = rep.CGImage)
            bar = imageFromCG(cg);
    }
    if (bar.isNull()) {
        done(QImage(), NO);
        return;
    }
    void (^wait)(QImage, BOOL) = [[done copy] autorelease];
    [m_pictureWaits addObject:wait];
    const NSRect page = m_view.frame;
    WKSnapshotConfiguration *config = [[[WKSnapshotConfiguration alloc] init] autorelease];
    // The handler retains the popup, so a late one finds it.
    [m_view takeSnapshotWithConfiguration:config completionHandler:^(NSImage *image, NSError *) {
        if ([m_pictureWaits indexOfObjectIdenticalTo:wait] == NSNotFound)
            return;
        [m_pictureWaits removeObjectIdenticalTo:wait];
        QImage picture = bar;
        const qreal scale = picture.width() / NSWidth(bounds);
        CGImageRef cg = image ? [image CGImageForProposedRect:nullptr context:nil hints:nil] : nullptr;
        if (cg) {
            QPainter p(&picture);
            p.setRenderHint(QPainter::SmoothPixmapTransform);
            // AppKit's y goes up, the picture's down.
            p.drawImage(QRectF(NSMinX(page) * scale, (NSHeight(bounds) - NSMaxY(page)) * scale,
                               NSWidth(page) * scale, NSHeight(page) * scale), imageFromCG(cg));
        }
        cutCorners(picture, PopupCornerRadius * scale);
        wait(picture, NO);
    }];
}

- (void)closeClicked:(id)sender
{
    [self close];
}

- (void)close
{
    if (m_closed)
        return;
    [[self retain] autorelease];   // the owner's list may hold the last reference
    [self tearDown];
    NativeWebView *item = owner;
    owner = nullptr;
    if (item)
        item->nativePopupClosed(self);
}

// Takes its views and its page down, once: what the page waits on answered
// as Cancel (WebKit wants every dialog answered), the pictures a freeze waits
// for answered as closed, and the views released once the caller is done
// with them, as this can run within the page's own call (webViewDidClose) or
// the close button's.
- (void)tearDown
{
    if (m_closed)
        return;
    m_closed = YES;
    if (m_keyMonitor) {
        [NSEvent removeMonitor:m_keyMonitor];
        [m_keyMonitor release];
        m_keyMonitor = nil;
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(close) object:nil];
    [self leaveHost];
    for (NSString *key in popupObservedKeys())
        [m_view removeObserver:self forKeyPath:key context:PopupKVOContext];
    m_view->popup = nil;
    retireView(m_view);
    [m_view autorelease];
    m_view = nil;
    m_address->popup = nil;
    [m_frame autorelease];
    m_frame = nil;
    [m_dimming autorelease];
    m_dimming = nil;
    // Last, its views down: a freeze these complete hides the item's windows
    // (hideBehindSnapshot), this one among them, as its owner lists it still.
    NSArray *waits = [[m_pictureWaits copy] autorelease];
    [m_pictureWaits removeAllObjects];
    for (void (^wait)(QImage, BOOL) in waits)
        wait(QImage(), YES);
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                        change:(NSDictionary *)change context:(void *)context
{
    if (context != PopupKVOContext) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    [self showAddress];
}

// The address, a closed lock beside it while the page and all it loaded came
// over HTTPS, a crossed one while not.
- (void)showAddress
{
    if (m_closed)
        return;
    NSURL *url = m_view.URL;
    m_address.attributedStringValue = popupAddress(url);
    m_address.toolTip = url.absoluteString;
    NSString *scheme = url.scheme.lowercaseString;
    const bool web = [scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"];
    const bool secure = [scheme isEqualToString:@"https"] && m_view.hasOnlySecureContent;
    m_lock.image = !web ? nil : [NSImage imageWithSystemSymbolName:secure ? @"lock.fill" : @"lock.slash"
                                          accessibilityDescription:secure ? @"Secure" : @"Not secure"];
}

- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler
{
    // Never one of the app's own pages, which only a pane's own load shows.
    if (isAppScheme(action.request.URL)) {
        decisionHandler(WKNavigationActionPolicyCancel);
        return;
    }
    decisionHandler(ordinaryNavigationPolicy(owner, action));
}

- (void)webView:(WKWebView *)view decidePolicyForNavigationResponse:(WKNavigationResponse *)response
    decisionHandler:(void (^)(WKNavigationResponsePolicy))decisionHandler
{
    decisionHandler(mayShowResponse(response) ? WKNavigationResponsePolicyAllow : WKNavigationResponsePolicyCancel);
}

// A window this one's page opens: as the pane's page's (newWindowView), kept
// by the same item, over the same pane, which closes all of them as it goes.
- (WKWebView *)webView:(WKWebView *)view createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
   forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features
{
    return m_closed ? nil : newWindowView(owner, view, configuration, action, features);
}

// The page's window.close(), which a sign-in's page calls once it has told
// its opener.
- (void)webViewDidClose:(WKWebView *)view
{
    if (view == m_view)
        [self close];
}

// The window of `sheet`, an NSAlert or an NSOpenPanel (which is one).
static NSWindow *windowOfSheet(id sheet)
{
    return [sheet isKindOfClass:[NSAlert class]] ? [(NSAlert *)sheet window] : (NSWindow *)sheet;
}

// Its sheet, if one shows, ended: its handler, which AppKit calls before
// endSheet:returnCode: returns (measured), answers the page as Cancel and
// finds the sheet forgotten (sheetEnded:).
- (void)endSheet
{
    id sheet = m_sheet;
    NSWindow *parent = m_sheetParent;
    if (!sheet)
        return;
    m_sheet = nil;
    m_sheetParent = nil;
    [parent endSheet:windowOfSheet(sheet) returnCode:NSModalResponseAbort];
    [sheet release];
    [parent release];
}

// The sheet ended by its own answer: forgotten, unless endSheet has already.
// Released from the event loop, not within its own handler.
- (void)sheetEnded:(id)sheet
{
    if (sheet != m_sheet)
        return;
    [m_sheet autorelease];
    m_sheet = nil;
    [m_sheetParent autorelease];
    m_sheetParent = nil;
}

// The window a sheet of its shows on: the pane's, only while this has the
// keyboard, so the person is at it, as a pane's page's dialogs show only
// while it has (NativeWebView::showDialogSheet), and no other sheet is up
// there. Nil when none may show now.
- (NSWindow *)sheetWindow
{
    NSWindow *window = m_frame.window;
    if (m_closed || !window || m_frame.hiddenOrHasHiddenAncestor || window.attachedSheet || ![self hasKeyboard])
        return nil;
    return window;
}

// The page's alert, confirm and prompt, each a sheet on the pane's window,
// named after the frame's host (pageDialogAlert). One that cannot show now
// (sheetWindow) is answered as Cancel at once.
- (NSAlert *)alertWithMessage:(NSString *)message frame:(WKFrameInfo *)frame cancel:(BOOL)cancel
{
    return pageDialogAlert(QString::fromNSString(frame.securityOrigin.host ?: @""),
                           QString::fromNSString(message ?: @""), cancel);
}

// Shows `alert` as its sheet, `answer` called once it is answered or ended;
// NO, nothing shown, when it cannot show now.
- (BOOL)showAlert:(NSAlert *)alert then:(void (^)(NSModalResponse response))answer
{
    NSWindow *window = [self sheetWindow];
    if (!window)
        return NO;
    // The handler names the alert but does not retain it, so no cycle runs
    // through the alert: m_sheet keeps it until the sheet ends, as the item
    // keeps its own (PageDialog::sheet).
    __block NSAlert *shown = alert;
    m_sheet = [alert retain];
    m_sheetParent = [window retain];
    [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        [self sheetEnded:shown];
        answer(response);
    }];
    return YES;
}

- (void)webView:(WKWebView *)view runJavaScriptAlertPanelWithMessage:(NSString *)message
    initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(void))completionHandler
{
    NSAlert *alert = [self alertWithMessage:message frame:frame cancel:NO];
    const BOOL shown = [self showAlert:alert then:^(NSModalResponse) {
        completionHandler();
    }];
    if (!shown)
        completionHandler();
}

- (void)webView:(WKWebView *)view runJavaScriptConfirmPanelWithMessage:(NSString *)message
    initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(BOOL))completionHandler
{
    NSAlert *alert = [self alertWithMessage:message frame:frame cancel:YES];
    const BOOL shown = [self showAlert:alert then:^(NSModalResponse response) {
        completionHandler(response == NSAlertFirstButtonReturn);
    }];
    if (!shown)
        completionHandler(NO);
}

- (void)webView:(WKWebView *)view runJavaScriptTextInputPanelWithPrompt:(NSString *)prompt
    defaultText:(NSString *)defaultText initiatedByFrame:(WKFrameInfo *)frame
    completionHandler:(void (^)(NSString *))completionHandler
{
    NSAlert *alert = [self alertWithMessage:prompt frame:frame cancel:YES];
    NSTextField *field = addPromptField(alert, defaultText ?: @"");
    const BOOL shown = [self showAlert:alert then:^(NSModalResponse response) {
        completionHandler(response == NSAlertFirstButtonReturn ? field.stringValue : nil);
    }];
    if (!shown)
        completionHandler(nil);
}

// The page asks for files: a sheet only for the person, as for the pane's
// page (NativeWebView::nativeFileChooserOpened). An AI tool's doing, as when
// its action in the pane's page clicks this page's file input, and one that
// cannot show now, are answered with nothing chosen.
- (void)webView:(WKWebView *)view runOpenPanelWithParameters:(WKOpenPanelParameters *)parameters
    initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(NSArray<NSURL *> *))completionHandler
{
    NSWindow *window = owner && !owner->nativeFileChooserByAi() ? [self sheetWindow] : nil;
    if (!window) {
        completionHandler(nil);
        return;
    }
    NSOpenPanel *panel = filePanel(parameters.allowsMultipleSelection, parameters.allowsDirectories);
    m_sheet = [panel retain];
    m_sheetParent = [window retain];
    [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        [self sheetEnded:panel];
        completionHandler(response == NSModalResponseOK ? panel.URLs : nil);
    }];
}
@end

WKWebView *NativeWebView::nativeOpenPopup(WKWebViewConfiguration *configuration, WKWindowFeatures *features)
{
    if (m_tearingDown)
        return nil;
    // The page, or a window it opened, had the keyboard as it opened this
    // one: the person is at it, and the keyboard goes on to the new window,
    // but for one an AI tool's action opened. One that opens after the person
    // clicked or typed while an action ran is taken as theirs.
    const bool takesKeyboard = pageHasKeyboard() && (m_personActed || !aiGesture());
    CRTWebPopup *popup = [[CRTWebPopup alloc] initWithOwner:this configuration:configuration features:features
                                                inspectable:m_webView.inspectable];
    if (!m_popups)
        m_popups = [[NSMutableArray alloc] init];
    [m_popups addObject:popup];
    [popup release];
    [popup matchOpacity:CGFloat(m_nativeOpacity) cornerRadius:CGFloat(m_cornerRadius)];
    [popup showIn:m_webView.superview];
    syncNativeFrame();   // over the pane at once, or hidden as the page is
    WKWebView *view = popup.webView;
    if (takesKeyboard && view.window && !view.hiddenOrHasHiddenAncestor) {
        m_takingKeyboard = true;
        [view.window makeFirstResponder:view];
        m_takingKeyboard = false;
    }
    return view;
}

void NativeWebView::nativePopupClosed(CRTWebPopup *popup)
{
    [m_popups removeObjectIdenticalTo:popup];
    // The keyboard it had goes back to the page, or to the window it opened
    // from, while this item has active focus.
    scheduleKeyboardSync();
}

// ---- frozen: a picture of the page in the scene instead of the native view --

// WebKit's snapshot of `view` as the picture in the scene: cut as the page is,
// in the picture's pixels. Null when there is none.
static QImage standInPicture(NSImage *image, WKWebView *view, qreal cornerRadius)
{
    CGImageRef cg = image ? [image CGImageForProposedRect:nullptr context:nil hints:nil] : nullptr;
    QImage picture = cg ? imageFromCG(cg) : QImage();
    const CGFloat pageWidth = NSWidth(view.bounds);
    if (!picture.isNull() && pageWidth > 0)
        cutCorners(picture, cornerRadius * picture.width() / pageWidth);
    return picture;
}

namespace {
// The pictures a freeze waits for: the page's, and each window's it opened
// (CRTWebPopup), with where that window is in the item, the item's size then,
// and whether it closed before its picture came.
struct FreezePictures
{
    struct Popup
    {
        QRectF rect;
        QImage picture;
        bool closed = false;
    };
    int pending = 0;
    QSizeF item;
    QImage page;
    QList<Popup> popups;
};
}

// The windows the page opened as one picture over the page's, of the item's
// size at `scale` pixels a point: under each the pane dimmed, as it is around
// it, the corners cut as the pane's are. One that closed first is left out,
// as it is gone from over the page. Null when none is left.
static QImage popupsPicture(const FreezePictures &pictures, qreal scale, qreal cornerRadius)
{
    bool any = false;
    for (const auto &popup : pictures.popups)
        any = any || !popup.closed;
    if (!any || pictures.item.isEmpty())
        return QImage();
    QImage out(QSize(int(std::ceil(pictures.item.width() * scale)), int(std::ceil(pictures.item.height() * scale))),
               QImage::Format_ARGB32_Premultiplied);
    out.fill(Qt::transparent);
    QPainter p(&out);
    p.setRenderHint(QPainter::SmoothPixmapTransform);
    p.scale(scale, scale);
    for (const auto &popup : pictures.popups) {
        if (popup.closed)
            continue;
        p.fillRect(QRectF(QPointF(), pictures.item), QColor::fromRgbF(0, 0, 0, float(PopupDimming)));
        if (!popup.picture.isNull())
            p.drawImage(popup.rect, popup.picture);
    }
    p.end();
    cutCorners(out, cornerRadius * scale);
    return out;
}

void NativeWebView::setFrozen(bool on)
{
    if (m_frozen == on)
        return;
    m_frozen = on;
    updateLimit();
    const quint64 generation = ++m_freezeGeneration;
    emit frozenChanged();

    if (!on) {
        // A page given up, or loading again, keeps its picture (endCover).
        if (!pageCovered()) {
            m_snapshot = QImage();
            m_snapshotDirty = true;
        }
        // The windows the page opened show again with it; theirs goes.
        m_popupsPicture = QImage();
        m_popupsPictureDirty = true;
        syncNativeFrame();   // shows the native view at once
        update();            // drops the picture on the next frame
        return;
    }
    // Its picture is in the scene already, the native view hidden.
    if (pageCovered())
        return;

    // While the page waits on a dialog its picture is not drawn until the
    // dialog is answered (measured): hidden now, the picture stands in once
    // it comes.
    if (m_dialog)
        hideBehindSnapshot();
    @autoreleasepool {
        QPointer<NativeWebView> self(this);
        // The page's picture and its windows' stand in together, once all
        // have come: never the page's alone, its windows gone from over it.
        auto pictures = std::make_shared<FreezePictures>();
        const QRectF item = mapRectToScene(boundingRect());
        pictures->item = item.size();
        pictures->pending = 1 + int(m_popups.count);
        pictures->popups.resize(qsizetype(m_popups.count));
        const auto arrived = [self, generation, pictures] {
            if (--pictures->pending > 0)
                return;
            // A later freeze or thaw has taken over.
            if (!self || self->m_tearingDown || !self->m_frozen || self->m_freezeGeneration != generation)
                return;
            self->m_snapshot = pictures->page;
            if (self->m_snapshot.isNull()) {
                // No picture: hide the page anyway, rather than keep it over
                // the popup that asked for the freeze.
                self->hideBehindSnapshot();
                return;
            }
            NSWindow *window = self->m_webView.window;
            self->m_popupsPicture = popupsPicture(*pictures, window ? window.backingScaleFactor : 2.0,
                                                  self->m_cornerRadius);
            self->m_popupsPictureDirty = true;
            self->m_snapshotDirty = true;
            self->update();
        };
        WKSnapshotConfiguration *config = [[[WKSnapshotConfiguration alloc] init] autorelease];
        [m_webView takeSnapshotWithConfiguration:config completionHandler:^(NSImage *image, NSError *) {
            if (self && !self->m_tearingDown)
                pictures->page = standInPicture(image, self->m_webView, self->m_cornerRadius);
            arrived();
        }];
        qsizetype i = 0;
        for (CRTWebPopup *popup in m_popups) {
            const qsizetype at = i++;
            pictures->popups[at].rect = [popup placed].translated(-item.topLeft());
            [popup pictureThen:^(QImage picture, BOOL closed) {
                pictures->popups[at].picture = picture;
                pictures->popups[at].closed = closed;
                arrived();
            }];
        }
    }
}

QSGNode *NativeWebView::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *)
{
    // Runs on the render thread with the GUI thread blocked.
    auto *opacityNode = static_cast<QSGOpacityNode *>(oldNode);
    if (!(m_frozen || pageCovered()) || m_snapshot.isNull()) {
        delete opacityNode;
        return nullptr;
    }
    QSGSimpleTextureNode *textureNode;
    if (!opacityNode) {
        opacityNode = new QSGOpacityNode;
        textureNode = new QSGSimpleTextureNode;
        textureNode->setOwnsTexture(true);
        opacityNode->appendChildNode(textureNode);
        m_snapshotDirty = true;
    } else {
        textureNode = static_cast<QSGSimpleTextureNode *>(opacityNode->firstChild());
    }
    if (m_snapshotDirty) {
        textureNode->setTexture(window()->createTextureFromImage(m_snapshot));
        m_snapshotDirty = false;
    }
    textureNode->setRect(m_pageRect.isEmpty() ? boundingRect() : m_pageRect);
    // The windows the page opened, over its picture, all of the item's size.
    auto *popupsNode = static_cast<QSGSimpleTextureNode *>(textureNode->nextSibling());
    if (m_popupsPicture.isNull()) {
        delete popupsNode;   // which takes itself out of its parent
    } else {
        if (!popupsNode) {
            popupsNode = new QSGSimpleTextureNode;
            popupsNode->setOwnsTexture(true);
            opacityNode->appendChildNode(popupsNode);
            m_popupsPictureDirty = true;
        }
        if (m_popupsPictureDirty) {
            popupsNode->setTexture(window()->createTextureFromImage(m_popupsPicture));
            m_popupsPictureDirty = false;
        }
        popupsNode->setRect(boundingRect());
    }
    opacityNode->setOpacity(m_nativeOpacity);
    m_renderedGeneration->store(m_freezeGeneration);
    return opacityNode;
}

// No frame shows the page while what is drawn over it covers it all, so it
// need not wait for its picture as setFrozen's does (as while a dialog waits).
// Hidden before its picture comes, the page shows nothing where it is, which
// is only right while it is covered so.
void NativeWebView::hideUnderCover()
{
    hideBehindSnapshot();
}

void NativeWebView::resetMagnification()
{
    if (m_webView && m_webView.magnification != 1.0)
        m_webView.magnification = 1.0;
}

// GUI thread, once a frame that may hold the picture has been presented.
void NativeWebView::hideBehindSnapshot()
{
    if (!m_frozen || !m_webView || m_webView.hidden || m_webView->offWindow)
        return;
    @autoreleasepool {
        releaseKeyboard();   // not handed on by AppKit (syncNativeFrame)
        m_webView.hidden = YES;
        // The windows it opened with it: they are in the picture too.
        for (CRTWebPopup *popup in m_popups)
            [popup hide];
        keepFromKeyboard(true);
    }
}

// ---- away: a busy page limited, its media suspended, given up and loaded again ---

// WebKit's own and private: what of the page is muted, bit 0 its audio. Asked
// for before each use, so a WebKit without them leaves the audio as it is.
@interface WKWebView (CRTPageMuted)
- (NSInteger)_mediaMutedState;
- (void)_setPageMuted:(NSInteger)state;
@end

void NativeWebView::nativeWindowChanged()
{
    updateActivity();
}

// Away: the item not laid out in its window's view, as in a background tab,
// or its window hidden or minimized. A window covered is not: a locked or
// sleeping screen covers every window.
bool NativeWebView::pageAway() const
{
    @autoreleasepool {
        NSWindow *window = m_webView.window;
        return !m_laidOut || !window || !window.visible || window.miniaturized;
    }
}

// In front of the person: not away, nor its window covered.
bool NativeWebView::pageShown() const
{
    @autoreleasepool {
        return !pageAway() && (m_webView.window.occlusionState & NSWindowOcclusionStateVisible);
    }
}

// WebKit itself stops drawing a page whose view is hidden or whose window is
// minimized or covered, and slows its timers, which stops most pages
// (measured: at most 0.5% CPU, from 5 to 14% shown). Not all: workers run on,
// and so does a loop whose timers are set from a message port's event
// (measured: a game at 50 frames a second and 50% CPU, as when shown). So a
// page that stays busy is limited (updateLimit). Its media plays on: suspended
// here while the page is not shown. A page away for DiscardAfterMs is given
// up; one that comes back loads again. One an AI tool uses runs on as if in
// sight, but for its media (setInUse).
void NativeWebView::updateActivity()
{
    if (m_tearingDown)
        return;
    if (m_ownPage) {
        ownPageActivity();
        return;
    }
    const bool away = pageAway();
    if (!away && m_discardedState) {
        restorePage();   // which comes back here
        return;
    }
    if (!away) {
        if (m_discardTimer)
            m_discardTimer->stop();
    } else if (!m_discardedState) {
        if (!m_discardTimer) {
            m_discardTimer = new QTimer(this);
            m_discardTimer->setSingleShot(true);
            m_discardTimer->setInterval(DiscardAfterMs);
            connect(m_discardTimer, &QTimer::timeout, this, &NativeWebView::discardPage);
        }
        if (!m_discardTimer->isActive())
            m_discardTimer->start();
    }
    suspendMedia(!pageShown());
    updateLimit();
}

// An AI tool's action begins, or the page is opened for one: it is in use until
// FreeAfterActionMs after the last has ended (finishAction), and the person is
// not at it until they click or type in it again (guardKeyboard).
void NativeWebView::noteUse()
{
    m_personActed = false;
    if (!m_useTimer) {
        m_useTimer = new QTimer(this);
        m_useTimer->setSingleShot(true);
        m_useTimer->setInterval(FreeAfterActionMs);
        connect(m_useTimer, &QTimer::timeout, this, [this] {
            if (m_actions.empty())   // else the end of the one under way starts it again
                setInUse(false);
        });
    }
    m_useTimer->start();
    setInUse(true);
    guardKeyboard(false);
}

// WebKit's own and private: whether a page in a covered window is out of view
// to it. Asked for before use.
@interface WKWebView (CRTInUse)
- (void)_setWindowOcclusionDetectionEnabled:(BOOL)enabled;
@end

// A page in use draws and runs its timers though it is out of view, as what an
// AI tool waits for there may need both (measured: out of view, no animation
// frame comes and timers run once a second). To WebKit it is in view: not
// hidden, only out of the window (syncNativeFrame), and a window covered, as
// all are while the screen is locked, does not count. A minimized or hidden
// window does, whatever is set: its pages stay as they were.
void NativeWebView::setInUse(bool on)
{
    if (on == m_inUse)
        return;
    m_inUse = on;
    // What it used meanwhile says nothing of what it uses out of view: as if
    // it was hidden now, for updateLimit.
    if (!on)
        m_hidden = false;
    @autoreleasepool {
        if ([m_webView respondsToSelector:@selector(_setWindowOcclusionDetectionEnabled:)]) {
            [m_webView _setWindowOcclusionDetectionEnabled:!on];
            [m_webView viewDidUnhide];   // WebKit looks at the window again only as it or the view changes
        }
    }
    syncNativeFrame();
}

// The hold's script world. Kept: WebKit forgets a world, and letGo with it,
// once no one has it.
static WKContentWorld *holdWorld()
{
    static WKContentWorld *const world = [[WKContentWorld worldWithName:@"crtPlusHold"] retain];
    return world;
}

// A page out of view runs on: a chat stays connected, a dashboard follows its
// source. One that keeps a core busy meanwhile is limited: WebKit suspends its
// process, which then takes no CPU, and it is woken for a few seconds in each
// LimitedCycleMs, in which its timers run and what came for it is read and
// answered. Shown, or asked anything by an AI tool, it goes on at once where
// it was; no longer busy, it runs on as any other. This sees to the hold and
// the timer as the page is shown, hidden, used or loaded; checkLimit decides.
void NativeWebView::updateLimit()
{
    if (m_tearingDown || !m_canLimit)
        return;
    const bool shown = pageShown();
    if (shown || m_discardedState) {
        m_limited = false;
        m_hidden = false;
        if (m_limitTimer)
            m_limitTimer->stop();
        holdPage(shown && m_frozen);
        return;
    }
    if (!m_hidden) {
        m_hidden = true;
        m_busyChecks = 0;
        setLimited(false);
    } else if (m_limited && (!m_actions.empty() || m_frozen)) {
        setLimited(false);
    } else if (!m_limited) {
        holdPage(true);
    }
}

void NativeWebView::setLimited(bool on)
{
    m_limited = on;
    cpuUsed(nullptr);   // counts from here
    holdPage(!on);
    if (!m_limitTimer) {
        m_limitTimer = new QTimer(this);
        m_limitTimer->setSingleShot(true);
        m_limitTimer->setTimerType(Qt::PreciseTimer);
        connect(m_limitTimer, &QTimer::timeout, this, &NativeWebView::checkLimit);
    }
    startLimitTimer();
}

// Limited pages wake together, by the clock: two that share a process would
// else keep each other awake.
void NativeWebView::startLimitTimer()
{
    m_limitTimer->start(m_limited ? int(LimitedCycleMs - monotonicMs() % LimitedCycleMs) : BusyCheckMs);
}

void NativeWebView::checkLimit()
{
    if (m_tearingDown || !m_hidden)
        return;
    qint64 ms = 0;
    const double used = cpuUsed(&ms);
    const bool free = runsFree(ms);
    if (m_limited) {
        // The first cycle may be a short one, which says little.
        if (free || (used >= 0 && used < LightCycleSeconds && ms > LimitedCycleMs / 2)) {
            m_busyChecks = BusyChecks - 1;   // limited again at the first busy check
            setLimited(false);
            return;
        }
        @autoreleasepool {
            [m_webView evaluateJavaScript:@"0" inFrame:nil inContentWorld:holdWorld() completionHandler:nil];
        }
        startLimitTimer();
        return;
    }
    m_busyChecks = used >= BusyCpu * ms / 1000.0 ? qMin(m_busyChecks + 1, BusyChecks) : 0;
    if (m_busyChecks == BusyChecks && !free)
        setLimited(true);
    else
        startLimitTimer();
}

// The CPU time the page's process used since this was last asked, in seconds,
// and how long ago that was; -1 when it was another process, or none.
double NativeWebView::cpuUsed(qint64 *ms)
{
    const pid_t pid = [m_webView _webProcessIdentifier];
    const qint64 now = monotonicMs();
    const double seconds = processCpuSeconds(pid);
    const double used = pid == m_cpuPid && seconds >= 0 && m_cpuSeconds >= 0 ? seconds - m_cpuSeconds : -1;
    if (ms)
        *ms = now - m_cpuMs;
    m_cpuPid = pid;
    m_cpuSeconds = seconds;
    m_cpuMs = now;
    return used;
}

// Those WebKit has told nothing more of for too long.
static void dropOldTransfers(QHash<quint64, qint64> &transfers, qint64 now)
{
    transfers.removeIf([now](const auto &transfer) { return now - transfer.value() > TransferMaxMs; });
}

// Whether the page runs on however busy it is: in use, sending or fetching
// something now or a fifth of the last `ms`, as a file sent in parts is, or in
// one process with a page that is shown, whose CPU time it would be.
bool NativeWebView::runsFree(qint64 ms)
{
    const qint64 now = monotonicMs();
    if (!m_transfers.isEmpty()) {
        m_transferMs += now - m_transferSinceMs;
        m_transferSinceMs = now;
        dropOldTransfers(m_transfers, now);
    }
    const bool transferred = !m_transfers.isEmpty() || m_transferMs * 5 >= qMax(ms, qint64(1));
    m_transferMs = 0;
    if (transferred || m_inUse || m_frozen || m_popups.count)
        return true;
    for (const NativeWebView *view : std::as_const(s_liveViews)) {
        if (view != this && view->pageShown() && [view->m_webView _webProcessIdentifier] == m_cpuPid)
            return true;
    }
    return false;
}

// A request sent is an upload until it is answered, if it may carry a file:
// WebKit gives the body of one that is text, and none of one that is data.
void NativeWebView::nativeLoadSent(NSObject *load, NSURLRequest *request)
{
    NSString *method = request.HTTPMethod;
    const bool sends = [method isEqualToString:@"POST"] || [method isEqualToString:@"PUT"]
        || [method isEqualToString:@"PATCH"];
    if (sends && (!request.HTTPBody || qint64(request.HTTPBody.length) >= SmallPostBytes))
        setTransfer(load, true);
}

// An answer long enough is a download until it ends. Not one for media, which
// WebKit leaves open while it has enough to play.
void NativeWebView::nativeLoadAnswered(NSObject *load, NSURLResponse *response)
{
    static const int Media = 7;   // _WKResourceLoadInfoResourceTypeMedia
    setTransfer(load, response.expectedContentLength >= DownloadBytes
                          && [[load valueForKey:@"resourceType"] integerValue] != Media);
}

void NativeWebView::nativeLoadEnded(NSObject *load)
{
    setTransfer(load, false);
}

void NativeWebView::setTransfer(NSObject *load, bool on)
{
    const quint64 id = [[load valueForKey:@"resourceLoadID"] unsignedLongLongValue];
    const bool had = !m_transfers.isEmpty();
    const qint64 now = monotonicMs();
    if (on) {
        dropOldTransfers(m_transfers, now);
        m_transfers.insert(id, now);
    } else {
        m_transfers.remove(id);
    }
    if (had)
        m_transferMs += now - m_transferSinceMs;
    m_transferSinceMs = now;
}

// Keeps WebKit from suspending the page while it is out of view: it suspends
// none that still owes the app a script's answer (measured), so one waits in
// the page, in a world of its own, until it is let go. It also lets go by
// itself as its page is left, and nativeNavigationEnded holds the next: one
// left waiting in a page that is gone kept the next from ever being suspended,
// as letGo is not there (measured). The public setting for this,
// inactiveSchedulingPolicy, changes nothing once the page's process runs
// (measured, macOS 26), so it cannot follow what the page does.
void NativeWebView::holdPage(bool on)
{
    if (on == m_held)
        return;
    @autoreleasepool {
        if (!on) {
            m_held = false;
            [m_webView evaluateJavaScript:@"letGo()" inFrame:nil inContentWorld:holdWorld() completionHandler:nil];
            return;
        }
        if (m_discardedState || !m_webView.URL)
            return;   // no page to hold
        m_held = true;
        const quint64 serial = ++m_holdSerial;
        QPointer<NativeWebView> self(this);
        [m_webView callAsyncJavaScript:@"await new Promise(done => { globalThis.letGo = done;"
                                    " addEventListener('pagehide', done, { once: true }); })"
                             arguments:nil
                               inFrame:nil
                        inContentWorld:holdWorld()
                     completionHandler:^(id, NSError *) {
                         if (self && self->m_holdSerial == serial)
                             self->m_held = false;
                     }];
    }
}

// Once each way, as WebKit asks. Whether the page has media playing is asked
// just before, for mayDiscard: WebKit answers the two in the order sent, and
// answers Suspended after (measured). Its Playing means media the page has,
// even paused (measured: an audio element that never played).
// Web Audio that the page starts once suspended plays all the same, and WebKit
// suspends no process that is heard: muted, it is not heard and is suspended
// (measured).
void NativeWebView::suspendMedia(bool on)
{
    // A page given up has none, and loads again unsuspended.
    if (on == m_mediaSuspended || m_discardedState)
        return;
    m_mediaSuspended = on;
    @autoreleasepool {
        if (on) {
            QPointer<NativeWebView> self(this);
            CRTWebView *view = m_webView;
            [m_webView requestMediaPlaybackStateWithCompletionHandler:^(WKMediaPlaybackState state) {
                if (self && self->m_webView == view)
                    self->m_mediaWasPlaying = state == WKMediaPlaybackStatePlaying;
            }];
        }
        if ([m_webView respondsToSelector:@selector(_mediaMutedState)]
            && [m_webView respondsToSelector:@selector(_setPageMuted:)]) {
            const NSInteger muted = [m_webView _mediaMutedState];
            [m_webView _setPageMuted:on ? muted | 1 : muted & ~NSInteger(1)];
        }
        [m_webView setAllMediaPlaybackSuspended:on completionHandler:nil];
    }
}

// Whether the page may be given up: still away, loaded, and in no use: no
// media as it was suspended (suspendMedia), no camera or audio capture, no AI
// tool's action under way, no dialog or file chooser waiting, no freeze, not
// the bookmarks manager or the help (which load only as the item asks), no
// load held back for the block list, and no window it opened open, which would
// lose the page that waits to hear from it.
bool NativeWebView::mayDiscard() const
{
    if (m_tearingDown || m_discardedState || m_restoring || !pageAway() || m_mediaWasPlaying || m_inUse
        || m_dialog || m_fileChooser || m_frozen || m_bookmarksMayShow || m_bookmarksShown
        || m_deferredUrl.isValid() || m_popups.count)
        return false;
    @autoreleasepool {
        return m_webView.URL && !isHelpUrl(m_webView.URL) && !m_webView.loading
            && m_webView.cameraCaptureState == WKMediaCaptureStateNone
            && m_webView.microphoneCaptureState == WKMediaCaptureStateNone;
    }
}

// Away for DiscardAfterMs: pictured, then given up (releasePage), unless it is
// in use, or WebKit gives no picture; then asked again after as long.
void NativeWebView::discardPage()
{
    if (!mayDiscard()) {
        if (!m_tearingDown && !m_discardedState && pageAway())
            m_discardTimer->start();
        return;
    }
    QPointer<NativeWebView> self(this);
    CRTWebView *view = m_webView;
    @autoreleasepool {
        WKSnapshotConfiguration *config = [[[WKSnapshotConfiguration alloc] init] autorelease];
        [m_webView takeSnapshotWithConfiguration:config completionHandler:^(NSImage *image, NSError *) {
            if (!self || self->m_webView != view)
                return;
            const QImage picture = standInPicture(image, view, self->m_cornerRadius);
            if (picture.isNull() || !self->mayDiscard()) {
                if (!self->m_tearingDown && !self->m_discardedState && self->pageAway())
                    self->m_discardTimer->start();
                return;
            }
            self->releasePage(picture);
        }];
    }
}

// Gives the page up, and with it its WebContent process: a new view with no
// page takes the old one's place and settings, made from its configuration,
// whose copy shares the content controller, the data store and the app
// scheme's handler. What the page was, its history and scroll position among
// it, is kept to load it again from (restorePage).
void NativeWebView::releasePage(const QImage &picture)
{
    @autoreleasepool {
        CRTWebView *old = m_webView;
        NSObject *state = old.interactionState;
        if (!state)
            return;
        m_discardedState = [state retain];
        CRTWebView *view = [[CRTWebView alloc] initWithFrame:old.frame configuration:old.configuration];
        view->owner = this;
        view.hidden = YES;
        view.inspectable = old.inspectable;
        view.alphaValue = old.alphaValue;
        if (m_cornerRadius > 0)
            roundCorners(view, m_cornerRadius);
        view.navigationDelegate = m_bridge;
        view.UIDelegate = m_bridge;
        setLoadDelegate(view, m_bridge);
        [m_bridge moveToWebView:view];
        releaseKeyboard();
        old->owner = nullptr;
        retireView(old);
        [old.superview addSubview:view positioned:NSWindowAbove relativeTo:old];
        [old removeFromSuperview];
        [old release];
        m_webView = view;
    }
    nativeForgetLoginFields();   // with them the old view's frames, which keep its page
    m_snapshot = picture;
    m_snapshotDirty = true;
    m_mediaSuspended = false;
    m_mediaWasPlaying = false;
    m_held = false;   // the hold ends with the old view
    ++m_holdSerial;
    m_transfers.clear();
    updateLimit();
    syncNativeFrame();
    update();
}

// Loads a page given up again, as it was. Its picture stands in until the
// load ends (endRestore), or RestoreCoverMs.
void NativeWebView::restorePage()
{
    if (!m_discardedState || m_tearingDown)
        return;
    NSObject *state = m_discardedState;
    m_discardedState = nil;
    m_restoring = true;
    m_restoreCover = true;
    const quint64 serial = ++m_restoreSerial;
    QTimer::singleShot(RestoreCoverMs, this, [this, serial] {
        if (serial == m_restoreSerial)
            endCover();
    });
    bool loading = false;
    @autoreleasepool {
        m_webView.interactionState = state;
        [state release];
        loading = m_webView.loading;
    }
    updateActivity();   // suspends its media again, if it is away
    if (!loading)
        endRestore();
}

// The page's new load ended: shown, failed or stopped. The actions waiting
// for it start from the event loop, as this runs within WebKit's call.
void NativeWebView::endRestore()
{
    if (!m_restoring)
        return;
    m_restoring = false;
    endCover();
    QMetaObject::invokeMethod(this, &NativeWebView::startParkedActions, Qt::QueuedConnection);
}

// The picture of a page loaded again stands in no more: as when thawed, the
// native view shows at once and the picture goes on the next frame. A freeze
// keeps it until it ends.
void NativeWebView::endCover()
{
    if (!m_restoreCover)
        return;
    m_restoreCover = false;
    if (!m_frozen) {
        m_snapshot = QImage();
        m_snapshotDirty = true;
    }
    syncNativeFrame();
    update();
}

void NativeWebView::startParkedActions()
{
    if (m_tearingDown || m_restoring || m_discardedState)
        return;
    QList<quint64> ids;
    for (const auto &entry : m_actions) {
        if (entry.second->parked)
            ids << entry.first;
    }
    // Starting one can answer it, which runs QML, which may end other
    // actions, or the item.
    QPointer<NativeWebView> self(this);
    for (quint64 id : std::as_const(ids)) {
        if (!self)
            return;
        PendingAction *a = pendingAction(id);
        if (!a || !a->parked)
            continue;
        a->parked = false;
        const QVariantMap args = std::exchange(a->parkedArgs, QVariantMap());
        startAction(id, a->action, args);
    }
    if (self)
        updateActionTimer();
}

// ---- keeping the native view over the item ---------------------------------

void NativeWebView::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    scheduleSync();
}

void NativeWebView::itemChange(ItemChange change, const ItemChangeData &value)
{
    QQuickItem::itemChange(change, value);
    switch (change) {
    case ItemSceneChange:
        attachToWindow(value.window);
        break;
    case ItemParentHasChanged:
        reconnectAncestors();
        scheduleSync();
        break;
    case ItemVisibleHasChanged:
        syncNativeFrame();   // at once, so a hidden page never shows for a frame
        break;
    default:
        break;
    }
}

void NativeWebView::attachToWindow(QQuickWindow *window)
{
    @autoreleasepool {
        for (const auto &c : std::as_const(m_windowConnections))
            disconnect(c);
        m_windowConnections.clear();
        // A sheet stays on the window it began on: the dialog waits to show
        // in the new one, and the file chooser is answered with nothing chosen,
        // as is the question whether another app may open.
        endDialogSheet();
        cancelFileChooser();
        cancelAppQuestion();
        releaseKeyboard();
        [m_webView removeFromSuperview];
        // The windows the page opened go with it, their sheets answered as
        // Cancel.
        for (CRTWebPopup *popup in m_popups)
            [popup leaveHost];
        if (window) {
            // On macOS a window's id is its view; asking for it creates the
            // native window if it does not exist yet.
            NSView *host = reinterpret_cast<NSView *>(window->winId());
            [host addSubview:m_webView];
            // Over it, in the order they opened.
            for (CRTWebPopup *popup in m_popups)
                [popup showIn:host];
            m_windowConnections << connect(window, &QWindow::heightChanged, this, &NativeWebView::scheduleSync);
            m_windowConnections << connect(window, &QQuickWindow::activeFocusItemChanged, this,
                                           &NativeWebView::scheduleKeyboardSync);
            // frameSwapped is emitted on the render thread: note which freeze
            // that frame held, then hide the native view on the GUI thread.
            // The hop goes through the window, which is alive while it emits;
            // this item may be destroyed on the GUI thread meanwhile.
            std::shared_ptr<std::atomic<quint64>> rendered = m_renderedGeneration;
            QPointer<NativeWebView> self(this);
            m_windowConnections << connect(window, &QQuickWindow::frameSwapped, window, [rendered, self, window] {
                const quint64 shown = rendered->load();
                QMetaObject::invokeMethod(window, [self, shown] {
                    if (self && self->m_frozen && shown == self->m_freezeGeneration && !self->m_snapshot.isNull())
                        self->hideBehindSnapshot();
                }, Qt::QueuedConnection);
            }, Qt::DirectConnection);
        }
        reconnectAncestors();
        syncNativeFrame();
        scheduleKeyboardSync();
    }
}

// Moving any ancestor moves the item without changing its own geometry.
void NativeWebView::reconnectAncestors()
{
    for (const auto &c : std::as_const(m_ancestorConnections))
        disconnect(c);
    m_ancestorConnections.clear();
    for (QQuickItem *a = parentItem(); a; a = a->parentItem()) {
        m_ancestorConnections << connect(a, &QQuickItem::xChanged, this, &NativeWebView::scheduleSync);
        m_ancestorConnections << connect(a, &QQuickItem::yChanged, this, &NativeWebView::scheduleSync);
        m_ancestorConnections << connect(a, &QQuickItem::parentChanged, this, [this] {
            reconnectAncestors();
            scheduleSync();
        });
    }
}

void NativeWebView::scheduleSync()
{
    // Coalesced: updatePolish runs once, before the next frame is synced.
    if (window())
        polish();
    else
        syncNativeFrame();
}

void NativeWebView::updatePolish()
{
    syncNativeFrame();
}

// The native view's size in points, and the pageZoom, that show a page of
// `viewport` CSS pixels within `room` points: the viewport itself when it
// fits, else scaled down to fit. WebKit lays the page out at floor(frame /
// zoom) after flooring the frame to whole points (measured: a 359.82 point
// frame at zoom 0.9595 gave innerWidth 374, not 375), so the frame is whole
// points and the zoom one that puts both sides a little past the viewport's,
// well clear of the next whole pixel. A room too small for any such pair
// (tens of points for thousands of pixels) gets the plain scale, and the page
// is then a pixel or two off, as VIEWPORT's answer says.
static QSizeF fitViewport(const QSize &viewport, const QSizeF &room, double &zoom)
{
    const double w = viewport.width(), h = viewport.height();
    // No room at all (a window not laid out yet) is taken as room enough.
    if ((w <= room.width() && h <= room.height()) || room.width() < 1 || room.height() < 1) {
        zoom = 1;
        return QSizeF(w, h);
    }
    // How far past the viewport, in CSS pixels, each side may lay out: past
    // it by a little, and well short of the next whole pixel. Heights are
    // tried from the tallest that fits down, this many at most.
    constexpr double MinOver = 0.02, MaxOver = 0.6;
    constexpr int MaxHeightsTried = 400;
    const double scale = qMin(room.width() / w, room.height() / h);
    const int top = qMax(1, int(std::floor(qMin(h * scale, room.height()))));
    for (int fh = top; fh >= 1 && fh > top - MaxHeightsTried; --fh) {
        const double loH = fh / (h + MaxOver), hiH = fh / (h + MinOver);
        const int lastW = qMin(int(std::floor((w + MaxOver) * hiH)), int(std::floor(room.width())));
        for (int fw = qMax(1, int(std::ceil((w + MinOver) * loH))); fw <= lastW; ++fw) {
            const double lo = qMax(loH, fw / (w + MaxOver)), hi = qMin(hiH, fw / (w + MinOver));
            if (lo < hi) {
                zoom = (lo + hi) / 2;
                return QSizeF(fw, fh);
            }
        }
    }
    zoom = scale;
    return QSizeF(qMax(1.0, std::floor(w * scale)), qMax(1.0, std::floor(h * scale)));
}

// `r` from a whole device pixel at its top left, `px` of them a point, whole
// points in size, and covering it; `r` itself when that leaves no size.
static QRectF onDevicePixels(const QRectF &r, double px)
{
    const double left = std::floor(r.x() * px) / px;
    const double top = std::floor(r.y() * px) / px;
    const double width = std::ceil(r.x() + r.width() - left - 1e-6);
    const double height = std::ceil(r.y() + r.height() - top - 1e-6);
    return width > 0 && height > 0 ? QRectF(left, top, width, height) : r;
}

void NativeWebView::syncNativeFrame()
{
    @autoreleasepool {
        if (!m_webView)
            return;
        NSView *host = m_webView.superview;
        const QRectF r = mapRectToScene(boundingRect());
        m_laidOut = host && isVisible() && r.width() >= 1 && r.height() >= 1;
        updateActivity();   // a page given up loads again as it comes back
        const bool wasAway = m_webView.hidden || m_webView->offWindow;
        const bool snapshotStandsIn = (m_frozen && wasAway) || pageCovered();
        const bool away = !m_laidOut || snapshotStandsIn;
        // One an AI tool uses in a background tab is not hidden, only out of
        // the window (setInUse).
        const bool offWindow = m_inUse && host && !m_laidOut;
        const bool hide = away && !offWindow;
        // Before anything is hidden: AppKit hands the keyboard of a view being
        // hidden on to another page in the window, which then takes the focus
        // too, or leaves it with the window itself, where the keys typed go
        // nowhere (both measured). Showing the page again while the item has
        // focus gives it back, below.
        if (away)
            releaseKeyboard();
        if (host) {
            // A hidden item's geometry need not be its pane's: a split laid
            // out in a tab that has never been shown leaves the page a few
            // points wide. Hidden, the page keeps the size it was last shown
            // at, or the window's, so that what an AI tool reads or takes a
            // screenshot of in a background tab is laid out as a page.
            const auto lastShownSize = [this, host] {
                return m_shownSize.isEmpty() ? QSizeF(NSWidth(host.bounds), NSHeight(host.bounds)) : m_shownSize;
            };
            QSizeF size = r.size();
            if (!isVisible()) {
                size = lastShownSize();
            } else if (!away) {
                m_shownSize = size;
            }
            // The item's rect on the window's whole device pixels: the page
            // covers it, unless a fixed viewport sets its own size.
            const double px = host.window ? host.window.backingScaleFactor : 2.0;
            const QRectF pane = isVisible() ? onDevicePixels(r, px) : QRectF();
            // A fixed viewport: its own size, or less, centred in the item's.
            QPointF at = r.topLeft();
            // Settings > Web > Page Zoom, unless a fixed viewport sets its own.
            double zoom = m_defaultZoom;
            if (!m_viewport.isEmpty()) {
                // An item squeezed to nothing shows no page: the page keeps
                // the scale it would have at the size last shown.
                QSizeF room = size;
                if (room.width() < 1 || room.height() < 1)
                    room = lastShownSize();
                size = fitViewport(m_viewport, room, zoom);
                at += QPointF(std::floor((room.width() - size.width()) / 2),
                              std::floor((room.height() - size.height()) / 2));
            } else if (isVisible()) {
                // Starting on a whole device pixel, whole points in size, and
                // covering the item: a split's panes can sit at fractions of a
                // point, and WebKit lays the page out over the whole points of
                // the frame only, so the half point left over showed a line of
                // the view's own white background along the right edge (measured
                // on a frame of whole pixels). One cut inside the item shows
                // what is under it instead, while a resize leaves it at a
                // fraction; covering it reaches at most a point past its edge.
                at = pane.topLeft();
                size = pane.size();
            }
            m_pageRect = m_viewport.isEmpty() ? QRectF() : QRectF(at - r.topLeft(), size);
            NSRect f = hostRect(host, QRectF(at, size));
            // Hidden, the page keeps its size but sits left of the window,
            // well past its edge: AppKit still hands a hidden view the drags
            // over it, so files dropped on the terminals it covered went
            // nowhere. One in use there is not hidden, and draws, but shows
            // nowhere and gets no click either.
            if (away)
                f.origin.x = -(NSWidth(f) + OffWindowGap);
            if (m_webView.pageZoom != zoom)
                m_webView.pageZoom = zoom;
            if (!NSEqualRects(m_webView.frame, f))
                m_webView.frame = f;
            // The windows the page opened (CRTWebPopup) are placed in the
            // item's rect, or, while it is not laid out, in the size the page
            // keeps then: one opened in a tab not shown yet lays its page out
            // at a size it can show at, not at none.
            const QRectF popupRoom = m_laidOut ? pane : QRectF(r.topLeft(), lastShownSize());
            for (CRTWebPopup *popup in m_popups)
                [popup placeIn:popupRoom hidden:away];
        }
        m_webView->offWindow = offWindow;
        if (bool(m_webView.hidden) != hide)
            m_webView.hidden = hide;
        guardKeyboard(viewHasKeyboard());
        if (!away && wasAway)
            scheduleKeyboardSync();
    }
}

// ---- BrowserData ------------------------------------------------------------

bool BrowserData::privateBrowsing() const
{
    return s_privateBrowsing;
}

void BrowserData::setPrivateBrowsing(bool on)
{
    if (on == s_privateBrowsing)
        return;
    s_privateBrowsing = on;
    emit privateBrowsingChanged();
}

void BrowserData::clear(const QJSValue &callback)
{
    QPointer<BrowserData> self(this);
    QJSValue cb = callback;
    @autoreleasepool {
        // The pages reload once both stores are empty: the disk's, then the
        // private pages' (in memory), if any is alive. Each reloads as the
        // person's reload() does, a waiting dialog answered as Cancel first,
        // or that page would not reload until the person answered it.
        void (^reloadAll)(void) = ^{
            @autoreleasepool {
                const QList<NativeWebView *> views = s_liveViews.values();
                for (NativeWebView *view : views) {
                    if (s_liveViews.contains(view) && view->m_webView.URL)
                        view->reload();
                }
            }
            if (self && cb.isCallable())
                cb.call();
        };
        WKWebsiteDataStore *store = [WKWebsiteDataStore defaultDataStore];
        [store removeDataOfTypes:[WKWebsiteDataStore allWebsiteDataTypes]
                   modifiedSince:[NSDate distantPast]
               completionHandler:^{
            // Looked up now: the private store can have gone, or come, since.
            if (s_privateStore)
                [s_privateStore removeDataOfTypes:[WKWebsiteDataStore allWebsiteDataTypes]
                                    modifiedSince:[NSDate distantPast]
                                completionHandler:reloadAll];
            else
                reloadAll();
        }];
    }
}
