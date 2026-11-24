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
#include "local_protocol.h"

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

#include <cerrno>
#include <cmath>
#include <cstring>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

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
// Room for the caller's own JSON encoding, which may differ from Qt's in how
// it writes numbers, when checking an answer against BROWSER_MAX_RESULT.
static const int ResultSizeMargin = 64 * 1024;
// SCROLL's by, either way: more than any page needs in one go, while a typo's
// thousands of screens is refused rather than taken as "to the end".
static const int MaxScrollScreens = 100;
// SELECT's index: past any list a page has, as crt-note's browser_select takes it.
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
// A file chooser the page asks for this soon after an AI tool's action that
// ran its code ended is taken as that action's doing, unless the person
// clicked or typed in the page since: a page may act on a click for about
// this long (WebKit's transient activation).
static const int AiGestureMs = 5000;
// fillPasswords waits this long at most, looking this often, for the page's
// field to be the text input AppKit's AutoFill fills: WebKit makes it so a
// moment after the field takes the focus (58 ms, measured).
static const int FillWaitMs = 2000;
static const int FillPollMs = 20;
// A page away from its window's view (a background tab), or in a minimized
// window, this long is given up (NativeWebView::discardPage): long enough
// that going back and forth between a few tabs never reloads one, short
// enough that a pane left in a background tab frees its WebContent process
// within a working session.
static const int DiscardAfterMs = 10 * 60 * 1000;
// A page given up shows again once its new load ends, or once this has
// passed, its picture standing in until then.
static const int RestoreCoverMs = 3000;

// The script message handler ConsoleScript posts to; the script names it too.
static NSString *const ConsoleHandlerName = @"crtConsole";
static void *const KVOContext = (void *)&KVOContext;

// The bookmarks manager (NativeWebView::bookmarksPageUrl): the address
// CRTBookmarksScheme serves its page at, and the script world its script
// (:/bookmarks-page.js) runs in, the one world that has the handler the
// script posts its requests to; the script names the world's handler too.
static NSString *const BookmarksAddress = @"crtplus://bookmarks/";
static NSString *const BookmarksScheme = @"crtplus";
static NSString *const BookmarksHost = @"bookmarks";
static NSString *const BookmarksWorldName = @"CRTPlusBookmarks";
static NSString *const BookmarksHandlerName = @"crtBookmarks";
// The manager's page runs no script of its own and loads nothing, and no
// page may show it in a frame. Its page says so too, but for the frames.
static NSString *const BookmarksPagePolicy =
    @"default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'";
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
// Qt, so the view says itself when it takes the keyboard.
@interface CRTWebView : WKWebView
{
@public
    NativeWebView *owner;   // assign; cleared before the item releases the view
}
@end

@implementation CRTWebView
- (BOOL)becomeFirstResponder
{
    const BOOL became = [super becomeFirstResponder];
    if (became && owner)
        owner->nativeBecameFirstResponder();
    return became;
}

// The person's own clicks and keys, which an AI tool's actions never are.
- (void)mouseDown:(NSEvent *)event
{
    if (owner)
        owner->nativePersonInput();
    [super mouseDown:event];
}

- (void)keyDown:(NSEvent *)event
{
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

// Whether `url` is of the bookmarks manager's scheme, at whatever address.
static bool isBookmarksScheme(NSURL *url)
{
    return [url.scheme.lowercaseString isEqualToString:BookmarksScheme];
}

// A file of the app's resources; empty when it is not there.
static QByteArray resourceBytes(const QString &path)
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

// Serves the bookmarks manager's page at its address alone, and only as the
// page itself, the main document's address its own too: a frame of it, or
// anything else of the scheme a page asks for, fails as an address that is
// not supported. Every task is answered as it starts. One for every view,
// kept for the app's life (bookmarksScheme). Which navigations to the scheme
// get this far is the bridge's decidePolicyForNavigationAction.
@interface CRTBookmarksScheme : NSObject <WKURLSchemeHandler>
@end

@implementation CRTBookmarksScheme
- (void)webView:(WKWebView *)view startURLSchemeTask:(id<WKURLSchemeTask>)task
{
    NSURLRequest *request = task.request;
    NSData *page = isBookmarksUrl(request.URL) && isBookmarksUrl(request.mainDocumentURL) ? bookmarksPage() : nil;
    if (!page) {
        NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject:@"unsupported URL"
                                                                       forKey:NSLocalizedDescriptionKey];
        if (request.URL)
            info[NSURLErrorFailingURLErrorKey] = request.URL;
        [task didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorUnsupportedURL userInfo:info]];
        return;
    }
    NSDictionary *headers = @{@"Content-Type": @"text/html; charset=utf-8",
                              @"Content-Security-Policy": BookmarksPagePolicy,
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

static CRTBookmarksScheme *bookmarksScheme()
{
    static CRTBookmarksScheme *const scheme = [[CRTBookmarksScheme alloc] init];   // never released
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
    // bookmarks manager's page: AI tools read the console.
    if (!owner || ![message.body isKindOfClass:[NSDictionary class]]
        || [message.frameInfo.request.URL.scheme.lowercaseString isEqualToString:BookmarksScheme])
        return;
    NSDictionary *body = (NSDictionary *)message.body;
    auto string = [body](NSString *key) {
        id v = body[key];
        return [v isKindOfClass:[NSString class]] ? QString::fromNSString(v) : QString();
    };
    const QString level = string(@"level");
    if (level == QLatin1String("login")) {
        // The main frame's own fields alone.
        id shown = body[@"shown"];
        if (message.frameInfo.isMainFrame)
            owner->nativeLoginFieldShown([shown isKindOfClass:[NSNumber class]] && [shown boolValue]);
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
        || ![origin.protocol isEqualToString:BookmarksScheme] || ![origin.host isEqualToString:BookmarksHost]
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
        owner->nativeLoginFieldShown(false);
    }
}

// Every navigation, the page's own, its frames' and a new window's (which,
// let through, comes to createWebViewWithConfiguration). One to the bookmarks
// manager's scheme goes ahead only in the page itself, not a frame, and only
// as the navigation the item has just started there, of the same kind
// (NativeWebView::nativeMayShowBookmarks). Every other is refused: a page's
// link, form, script or refresh to it, a redirect to it, a page's move in its
// history onto it, a frame of it, a new window on it. A navigation elsewhere
// is decided as WebKit decides it when no delegate takes it (its
// NavigationState.mm): a new window's goes ahead; an address WebKit loads
// itself (http, https, file, data, about, blob) goes ahead, or is downloaded
// when the page asks for that; any other, as mailto:, is refused and given to
// the app that opens it, never a file's. WebKit lets a scheme with a handler
// go ahead too: the one here is the manager's, decided first.
- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler
{
    NSURLRequest *request = action.request;
    NSURL *url = request.URL;
    if (isBookmarksScheme(url)) {
        const bool byItem = owner && view == webView && action.targetFrame.isMainFrame
                            && owner->nativeMayShowBookmarks(action.navigationType);
        decisionHandler(byItem ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
        return;
    }
    if (!action.targetFrame) {
        decisionHandler(WKNavigationActionPolicyAllow);
        return;
    }
    if ((url && [NSURLConnection canHandleRequest:request]) || [url.scheme isEqualToString:@"blob"]) {
        decisionHandler(action.shouldPerformDownload ? WKNavigationActionPolicyDownload : WKNavigationActionPolicyAllow);
        return;
    }
    if (url && !url.isFileURL)
        [[NSWorkspace sharedWorkspace] openURL:url];
    decisionHandler(WKNavigationActionPolicyCancel);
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
    NSURL *url = response.response.URL;
    bool show = response.canShowMIMEType;
    if (show && url.isFileURL) {
        BOOL isFolder = NO;
        show = [[NSFileManager defaultManager] fileExistsAtPath:url.path isDirectory:&isFolder] && !isFolder;
    }
    decisionHandler(show ? WKNavigationResponsePolicyAllow : WKNavigationResponsePolicyCancel);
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

// A link with target=_blank, or window.open: the pane has one page, so load it
// here instead of in a new window. Never the bookmarks manager, which no page
// brings up (decidePolicyForNavigationAction).
- (WKWebView *)webView:(WKWebView *)view createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
   forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features
{
    if (!action.targetFrame && !isBookmarksScheme(action.request.URL))
        [view loadRequest:action.request];
    return nil;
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

// Pasted into ConsoleScript, LoginFocusScript and PageHelpers as they are
// compiled. Each runs in a function of its own, so the copies never meet:
// ConsoleScript in the page's own script world, the other two in
// AgentWorldName's.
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
// them to ConsoleHandlerName's handler, and in the main frame tells it
// whether the page shows a login field. It has to run in the page's own
// JavaScript world to see the page's console calls, so the page can post
// fake messages too; they only ever reach consoleMessages() and CONSOLE, and
// loginFieldShown.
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
  // Whether the page shows a login field (loginFields), posted as level
  // "login" once for each document, as a new page clears it, then whenever it
  // changes. Looked at half a second after the page changes, at most twice a
  // second, with the timer the page started with: a timer the page's own
  // scripts wrap (as Angular's zone.js does) would run their code each time.
  if (window !== window.top) return;
  var later = window.setTimeout, loginShown = null, loginCheck = 0;
  function postLogin() {
    loginCheck = 0;
    var shown = loginFields().length > 0;
    if (shown === loginShown) return;
    loginShown = shown;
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

// Gives the focus to the page's first login field shown, for fillPasswords():
// the user name's while it is empty, else the password's. Answers whether one
// took it. Run in AgentWorldName's world, so the page's scripts can neither
// see nor change it.
static NSString *const LoginFocusScript = @"(function () {" SHARED_PAGE_SCRIPT R"JS(
  var user = null, password = null;
  loginFields().forEach(function (el) {
    if (el.type === 'password') password = password || el;
    else user = user || el;
  });
  var field = user && !user.value ? user : password || user;
  if (!field) return false;
  field.focus();
  return document.activeElement === field;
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
// Instant, over a page's own scroll-behavior: smooth, so the page is where it
// was sent before the answer, and no animation is mistaken for the page
// moving on its own.
function scroll(req) {
  var deadline = Date.now() + req.timeout_ms;
  if (req.selector != null) {
    var el = pick(req.selector);
    if (!el) return noMatch(req.selector);
    if (!visible(el)) return notShown(el);
    el.scrollIntoView({ block: 'center', behavior: 'instant' });
    return settled(deadline);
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

function run(req) {
  try {
    // The bookmarks manager (crtplus:) gives NAVIGATE its title and nothing
    // more, whatever the item believes the page is.
    if (location.protocol === 'crtplus:' && req.op !== 'title') throw new Refusal('the page is the bookmarks manager');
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

NativeWebView::NativeWebView(QQuickItem *parent)
    : QQuickItem(parent)
{
    @autoreleasepool {
        setFlag(ItemHasContents, true);

        WKWebViewConfiguration *config = [[[WKWebViewConfiguration alloc] init] autorelease];
        config.applicationNameForUserAgent = userAgentApplicationName();
        if (s_privateBrowsing) {
            if (!s_privateStore)
                s_privateStore = [[WKWebsiteDataStore nonPersistentDataStore] retain];
            config.websiteDataStore = s_privateStore;
            m_private = true;
            ++s_privateViews;
        }
        m_contentController = [config.userContentController retain];
        WKUserScript *script = [[[WKUserScript alloc] initWithSource:ConsoleScript
                                                       injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                                    forMainFrameOnly:NO] autorelease];
        [m_contentController addUserScript:script];
        [config setURLSchemeHandler:bookmarksScheme() forURLScheme:BookmarksScheme];

        m_webView = [[CRTWebView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100) configuration:config];
        m_webView->owner = this;
        // Shown once it is placed over the item in a window.
        m_webView.hidden = YES;
        m_webView.inspectable = YES;
        m_bridge = [[CRTWebViewBridge alloc] initWithOwner:this webView:m_webView];
        [m_contentController addScriptMessageHandler:m_bridge name:ConsoleHandlerName];   // retains m_bridge
        [m_contentController addScriptMessageHandlerWithReply:m_bridge
                                                 contentWorld:[WKContentWorld worldWithName:BookmarksWorldName]
                                                         name:BookmarksHandlerName];   // retains m_bridge
        m_webView.navigationDelegate = m_bridge;
        m_webView.UIDelegate = m_bridge;
    }
    s_liveViews.insert(this);
    compileBlockList();
}

NativeWebView::~NativeWebView()
{
    @autoreleasepool {
        m_tearingDown = true;
        s_liveViews.remove(this);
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
        m_webView.navigationDelegate = nil;
        m_webView.UIDelegate = nil;
        [m_webView stopLoading];
        releaseKeyboard();   // else the window itself is left with the keyboard
        [m_webView removeFromSuperview];
        [m_webView release];
        m_webView = nil;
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
        willNavigate(BookmarksNavigation::Load, isBookmarksScheme(url.toNSURL()));
        WKNavigation *navigation;
        if (url.isLocalFile()) {
            NSURL *file = url.toNSURL();
            NSURL *folder = QUrl::fromLocalFile(QFileInfo(url.toLocalFile()).absolutePath()).toNSURL();
            navigation = [m_webView loadFileURL:file allowingReadAccessToURL:folder];
        } else {
            navigation = [m_webView loadRequest:[NSURLRequest requestWithURL:url.toNSURL()]];
        }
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
    // dialog answered as Cancel first, or the reload would wait for it.
    if (m_deferredUrl.isValid()) {
        loadDeferredUrl();
    } else {
        @autoreleasepool {
            if (m_webView.URL)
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
    zoom = qBound<qreal>(0.5, zoom, 2.0);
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
    }
    emit cornerRadiusChanged();
}

void NativeWebView::nativeStateChanged()
{
    // A page given up keeps what it was: the view in its place has no page.
    if (m_discardedState)
        return;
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

void NativeWebView::nativeBecameFirstResponder()
{
    if (m_tearingDown)
        return;
    // A dialog the page opened while it did not have the keyboard shows now,
    // whoever gave it the keyboard. Queued, as is the signal: not inside
    // AppKit's first-responder change. Both are dropped if the item is
    // destroyed before they are delivered.
    if (m_dialog && !m_dialog->sheet)
        QMetaObject::invokeMethod(this, &NativeWebView::showDialogSheet, Qt::QueuedConnection);
    if (m_takingKeyboard)
        return;
    QMetaObject::invokeMethod(this, &NativeWebView::pageFocused, Qt::QueuedConnection);
}

// ---- keyboard: the page has it only while this item has active focus -------

bool NativeWebView::pageHasKeyboard() const
{
    NSResponder *r = m_webView.window.firstResponder;
    return r && (r == m_webView || ([r isKindOfClass:[NSView class]] && [(NSView *)r isDescendantOf:m_webView]));
}

void NativeWebView::releaseKeyboard()
{
    @autoreleasepool {
        NSView *host = m_webView.superview;
        if (host && pageHasKeyboard())
            [m_webView.window makeFirstResponder:host];
    }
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
        } else if (!m_webView.hidden && !pageHasKeyboard()) {
            m_takingKeyboard = true;
            [nsWindow makeFirstResponder:m_webView];
            m_takingKeyboard = false;
        }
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

void NativeWebView::nativeLoginFieldShown(bool shown)
{
    if (m_tearingDown)
        return;
    // Looked for each time, not once: each window has a menu bar of its own,
    // and the app's is the key window's.
    bool canFill = false;
    @autoreleasepool {
        canFill = autoFillPasswordsItem(NSApp.mainMenu) != nil;
    }
    if (canFill != m_canFillPasswords) {
        m_canFillPasswords = canFill;
        emit canFillPasswordsChanged();
    }
    if (shown != m_loginFieldShown) {
        m_loginFieldShown = shown;
        emit loginFieldShownChanged();
    }
}

// The page's login field takes the focus (LoginFocusScript); once it has,
// fillPasswordsWhenReady performs the AutoFill item. Only the newest fill
// goes on (m_lastFillSerial).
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
        QPointer<NativeWebView> self(this);
        [m_webView evaluateJavaScript:LoginFocusScript inFrame:nil
                       inContentWorld:[WKContentWorld worldWithName:AgentWorldName]
                    completionHandler:^(id focused, NSError *error) {
            // Nothing more when no field took the focus, the script did not
            // run, or the item has gone.
            if (self && !error && [focused isKindOfClass:[NSNumber class]] && [focused boolValue])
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
        willNavigate(BookmarksNavigation::History, isBookmarksScheme(m_webView.backForwardList.backItem.URL));
        [m_webView goBack];
    }
}

void NativeWebView::goForward()
{
    restorePage();
    @autoreleasepool {
        if (m_webView.canGoForward)
            dismissDialog();
        willNavigate(BookmarksNavigation::History, isBookmarksScheme(m_webView.backForwardList.forwardItem.URL));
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
        willNavigate(BookmarksNavigation::Reload, isBookmarksScheme(m_webView.backForwardList.currentItem.URL));
        [m_webView reload];
    }
}

void NativeWebView::stop()
{
    @autoreleasepool {
        willNavigate(BookmarksNavigation::None, false);   // what it started, it stops
        [m_webView stopLoading];
    }
}

// Just before the item starts a navigation of the page, `kind` of it: whether
// it is to the manager's scheme, which nativeMayShowBookmarks then lets go
// ahead once. Each replaces the one before, as in WebKit the newer
// navigation replaces the older.
void NativeWebView::willNavigate(BookmarksNavigation kind, bool toBookmarks)
{
    m_bookmarksNavigation = toBookmarks ? kind : BookmarksNavigation::None;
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

// A navigation of the page to the manager's scheme, of `navigationType` (a
// WKNavigationType): it goes ahead only as the one the item has just started
// (willNavigate), of the same kind, which spends that leave. Any other is
// refused and spends nothing: a page's link or form while the item's own
// load of the manager waits does not keep that load from going ahead.
bool NativeWebView::nativeMayShowBookmarks(long navigationType)
{
    bool started = false;
    switch (m_bookmarksNavigation) {
    case BookmarksNavigation::None:
        break;
    case BookmarksNavigation::Load:
        started = navigationType == WKNavigationTypeOther;
        break;
    case BookmarksNavigation::History:
        started = navigationType == WKNavigationTypeBackForward;
        break;
    case BookmarksNavigation::Reload:
        started = navigationType == WKNavigationTypeReload;
        break;
    }
    if (started)
        m_bookmarksNavigation = BookmarksNavigation::None;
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

struct NativeWebView::PendingAction
{
    ~PendingAction() { [navigation release]; }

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
    // m_bookmarksVisits as it started.
    quint64 bookmarksVisits = 0;
    // Waiting, with its args, for the page given up to load again
    // (startParkedActions).
    bool parked = false;
    QVariantMap parkedArgs;
};

static QJsonObject errorResult(const QString &why)
{
    return QJsonObject{{QStringLiteral("error"), why}};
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
                                          BROWSER_EVAL, BROWSER_SCREENSHOT, BROWSER_VIEWPORT, BROWSER_UPLOAD};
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
    const bool inBookmarks = it->second->action != BROWSER_NAVIGATE
                            && (m_bookmarksMayShow || it->second->bookmarksVisits != m_bookmarksVisits);
    if (runsPageCode(it->second->action))
        m_lastAiGestureMs = monotonicMs();
    m_actions.erase(it);
    updateActionTimer();
    if (m_discardTimer && m_discardTimer->isActive())
        m_discardTimer->start();   // as runAction

    QJsonObject answer = result;
    if (fileChooserCancelled)
        answer.insert(QStringLiteral("file_chooser"),
                      QStringLiteral("the page asked for a file chooser while this ran; none was shown, and the page "
                                     "was told nothing was chosen. To give the page files, upload them to its file "
                                     "input"));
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

// The poll timer (pollActions) runs while a WAIT or NAVIGATE is pending, and
// only then.
void NativeWebView::updateActionTimer()
{
    bool polled = false;
    for (const auto &entry : m_actions) {
        if (entry.second->action == BROWSER_NAVIGATE || entry.second->action == BROWSER_WAIT) {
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
                willNavigate(BookmarksNavigation::History, isBookmarksScheme(m_webView.backForwardList.backItem.URL));
                navigation = [[m_webView goBack] retain];
            }
        } else if (go == QLatin1String("forward")) {
            if (!m_webView.canGoForward) {
                failure = QStringLiteral("there is no later page to go forward to");
            } else {
                willNavigate(BookmarksNavigation::History, isBookmarksScheme(m_webView.backForwardList.forwardItem.URL));
                navigation = [[m_webView goForward] retain];
            }
        } else {
            if (m_webView.URL) {
                willNavigate(BookmarksNavigation::Reload, isBookmarksScheme(m_webView.backForwardList.currentItem.URL));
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
        if (!selector.isEmpty())
            request.insert(QStringLiteral("selector"), selector);
        else if (hasTo)
            request.insert(QStringLiteral("to"), to);
        else
            request.insert(QStringLiteral("by"), by);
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

// A sheet only while the page has the keyboard, so the person is at the page:
// it blocks the whole window, every pane in it. Otherwise the dialog waits,
// and shows once the page has the keyboard (nativeBecameFirstResponder).
void NativeWebView::showDialogSheet()
{
    PageDialog *d = m_dialog;
    if (!d || d->sheet || m_tearingDown || m_webView.hidden || !pageHasKeyboard())
        return;
    @autoreleasepool {
        NSWindow *window = m_webView.window;
        if (!window)
            return;
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        // Who asks: a page can word its message as anything, CRT Plus too.
        alert.messageText = d->host.isEmpty() ? @"This page says"
                                              : [NSString stringWithFormat:@"%@ says", d->host.toNSString()];
        alert.informativeText = clipped(d->message, MaxDialogTextShown).toNSString();
        [alert addButtonWithTitle:@"OK"];
        if (d->kind != PageDialog::Alert)
            [alert addButtonWithTitle:@"Cancel"];
        NSTextField *field = nil;
        if (d->kind == PageDialog::Prompt) {
            field = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 300, 24)] autorelease];
            field.stringValue = d->defaultText.toNSString();
            alert.accessoryView = field;
            alert.window.initialFirstResponder = field;
        }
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
// load, which would wait for it, and as the item goes.
void NativeWebView::dismissDialog()
{
    answerDialog(false, nullptr, false);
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
// file chooser the page asks for now is taken as the tool's doing.
bool NativeWebView::aiGesture() const
{
    for (const auto &entry : m_actions) {
        if (runsPageCode(entry.second->action))
            return true;
    }
    return m_lastAiGestureMs >= 0 && monotonicMs() - m_lastAiGestureMs < AiGestureMs
        && m_lastPersonInputMs < m_lastAiGestureMs;
}

// The page asks for files, as when its file input is clicked. A sheet only for
// the person: while the page has the keyboard, no other sheet shows, and it is
// not an AI tool's doing. Otherwise answered with nothing chosen: an AI tool
// gives files with UPLOAD, which never comes this way, so the person's chooser
// only ever answers what the person chose.
void NativeWebView::nativeFileChooserOpened(FileChooser *opened)
{
    std::unique_ptr<FileChooser> chooser(opened);
    if (m_tearingDown)
        return;
    if (aiGesture()) {
        for (const auto &entry : m_actions) {
            if (runsPageCode(entry.second->action))
                entry.second->fileChooserCancelled = true;
        }
        return;
    }
    @autoreleasepool {
        NSWindow *window = m_webView.window;
        if (m_fileChooser || m_dialog || !window || window.attachedSheet || m_webView.hidden || !pageHasKeyboard())
            return;
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.allowsMultipleSelection = chooser->multiple;
        panel.canChooseDirectories = chooser->folders;
        panel.canChooseFiles = YES;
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

void NativeWebView::setFrozen(bool on)
{
    if (m_frozen == on)
        return;
    m_frozen = on;
    const quint64 generation = ++m_freezeGeneration;
    emit frozenChanged();

    if (!on) {
        // A page given up, or loading again, keeps its picture (endCover).
        if (!pageCovered()) {
            m_snapshot = QImage();
            m_snapshotDirty = true;
        }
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
        WKSnapshotConfiguration *config = [[[WKSnapshotConfiguration alloc] init] autorelease];
        [m_webView takeSnapshotWithConfiguration:config completionHandler:^(NSImage *image, NSError *) {
            // A later freeze or thaw has taken over.
            if (!self || self->m_tearingDown || !self->m_frozen || self->m_freezeGeneration != generation)
                return;
            self->m_snapshot = standInPicture(image, self->m_webView, self->m_cornerRadius);
            if (self->m_snapshot.isNull()) {
                // No picture: hide the page anyway, rather than keep it over
                // the popup that asked for the freeze.
                self->hideBehindSnapshot();
                return;
            }
            self->m_snapshotDirty = true;
            self->update();
        }];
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
    opacityNode->setOpacity(m_nativeOpacity);
    m_renderedGeneration->store(m_freezeGeneration);
    return opacityNode;
}

// GUI thread, once a frame that may hold the picture has been presented.
void NativeWebView::hideBehindSnapshot()
{
    if (!m_frozen || !m_webView || m_webView.hidden)
        return;
    @autoreleasepool {
        m_webView.hidden = YES;
    }
}

// ---- away: the page's media suspended, the page given up and loaded again ---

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

// WebKit itself stops drawing a page whose view is hidden or whose window is
// minimized or covered, and runs its timers once a second (measured: 0 frames
// a second and at most 0.5% CPU, from 60 and 5 to 14% shown). Its media plays
// on: suspended here while the page is not shown. A page away for
// DiscardAfterMs is given up; one that comes back loads again.
void NativeWebView::updateActivity()
{
    if (m_tearingDown)
        return;
    const bool away = pageAway();
    if (!away && m_discardedState) {
        restorePage();   // which comes back here
        return;
    }
    bool shown = false;
    @autoreleasepool {
        shown = !away && (m_webView.window.occlusionState & NSWindowOcclusionStateVisible);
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
    suspendMedia(!shown);
}

// Once each way, as WebKit asks. Whether the page has media playing is asked
// just before, for mayDiscard: WebKit answers the two in the order sent, and
// answers Suspended after (measured). Its Playing means media the page has,
// even paused (measured: an audio element that never played).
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
        [m_webView setAllMediaPlaybackSuspended:on completionHandler:nil];
    }
}

// Whether the page may be given up: still away, loaded, and in no use: no
// media as it was suspended (suspendMedia), no camera or audio capture, no AI
// tool's action under way, no dialog or file chooser waiting, no freeze, not
// the bookmarks manager (which loads only as the item asks), and no load
// held back for the block list.
bool NativeWebView::mayDiscard() const
{
    if (m_tearingDown || m_discardedState || m_restoring || !pageAway() || m_mediaWasPlaying || !m_actions.empty()
        || m_dialog || m_fileChooser || m_frozen || m_bookmarksMayShow || m_bookmarksShown
        || m_deferredUrl.isValid())
        return false;
    @autoreleasepool {
        return m_webView.URL && !m_webView.loading && m_webView.cameraCaptureState == WKMediaCaptureStateNone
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
// whose copy shares the content controller, the data store and the bookmarks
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
        [m_bridge moveToWebView:view];
        releaseKeyboard();
        old->owner = nullptr;
        old.navigationDelegate = nil;
        old.UIDelegate = nil;
        [old stopLoading];
        [old.superview addSubview:view positioned:NSWindowAbove relativeTo:old];
        [old removeFromSuperview];
        [old release];
        m_webView = view;
    }
    m_snapshot = picture;
    m_snapshotDirty = true;
    m_mediaSuspended = false;
    m_mediaWasPlaying = false;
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
        // in the new one, and the file chooser is answered with nothing chosen.
        endDialogSheet();
        cancelFileChooser();
        releaseKeyboard();
        [m_webView removeFromSuperview];
        if (window) {
            // On macOS a window's id is its view; asking for it creates the
            // native window if it does not exist yet.
            NSView *host = reinterpret_cast<NSView *>(window->winId());
            [host addSubview:m_webView];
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

void NativeWebView::syncNativeFrame()
{
    @autoreleasepool {
        if (!m_webView)
            return;
        NSView *host = m_webView.superview;
        const QRectF r = mapRectToScene(boundingRect());
        m_laidOut = host && isVisible() && r.width() >= 1 && r.height() >= 1;
        updateActivity();   // a page given up loads again as it comes back
        const bool snapshotStandsIn = (m_frozen && m_webView.hidden) || pageCovered();
        const bool hide = !m_laidOut || snapshotStandsIn;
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
            } else if (!hide) {
                m_shownSize = size;
            }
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
                const double px = host.window ? host.window.backingScaleFactor : 2.0;
                const double left = std::floor(at.x() * px) / px;
                const double top = std::floor(at.y() * px) / px;
                const double width = std::ceil(at.x() + size.width() - left - 1e-6);
                const double height = std::ceil(at.y() + size.height() - top - 1e-6);
                if (width > 0 && height > 0) {
                    at = QPointF(left, top);
                    size = QSizeF(width, height);
                }
            }
            m_pageRect = m_viewport.isEmpty() ? QRectF() : QRectF(at - r.topLeft(), size);
            NSRect f = host.isFlipped
                ? NSMakeRect(at.x(), at.y(), size.width(), size.height())
                : NSMakeRect(at.x(), NSHeight(host.bounds) - at.y() - size.height(), size.width(), size.height());
            // Hidden, the page keeps its size but sits left of the window,
            // well past its edge: AppKit still hands a hidden view the drags
            // over it, so files dropped on the terminals it covered went
            // nowhere.
            if (hide) {
                constexpr CGFloat OffWindowGap = 100000;
                f.origin.x = -(NSWidth(f) + OffWindowGap);
            }
            if (m_webView.pageZoom != zoom)
                m_webView.pageZoom = zoom;
            if (!NSEqualRects(m_webView.frame, f))
                m_webView.frame = f;
        }
        if (bool(m_webView.hidden) != hide) {
            m_webView.hidden = hide;
            // Hiding the page hands its keyboard to the window's view; showing
            // it again while the item has focus gives it back.
            if (!hide)
                scheduleKeyboardSync();
        }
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
