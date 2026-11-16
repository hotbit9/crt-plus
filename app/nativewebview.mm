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

#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSet>
#include <QJSEngine>
#include <QPointer>
#include <QQuickWindow>
#include <QSGOpacityNode>
#include <QSGSimpleTextureNode>
#include <QSGTexture>

#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

// Console entries kept until consoleMessages() collects them. Bounded, so a
// page that logs in a loop while nobody reads cannot grow without limit.
static const int MaxConsoleEntries = 1000;
static const int MaxConsoleTextLength = 10000;

static NSString *const ConsoleHandlerName = @"crtConsole";
static void *const KVOContext = (void *)&KVOContext;

// The block list, shared by every page. Compiled once, on first use; WebKit
// calls back on the main thread.
enum class BlockListState { NotStarted, Compiling, Ready, Failed };
static BlockListState s_blockListState = BlockListState::NotStarted;
static WKContentRuleList *s_blockList = nil;   // retained, for the app's life
// The items alive now, told when the list is ready (or failed).
static QSet<NativeWebView *> s_liveViews;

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
@end

// WebKit's "frame load interrupted by policy change". Its named constants
// belong to the old WebView API, which is deprecated.
static NSString *const WebKitLegacyErrorDomain = @"WebKitErrorDomain";
static const NSInteger FrameLoadInterruptedByPolicyChange = 102;

// Loads that end without anything going wrong, so the pane must not show them
// as errors: stop(), a newer load replacing this one, and a response WebKit
// declines to show.
static bool endedOnPurpose(NSError *error)
{
    if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled)
        return true;
    return [error.domain isEqualToString:WebKitLegacyErrorDomain] && error.code == FrameLoadInterruptedByPolicyChange;
}

// The web view's delegate, and the receiver of the console script's messages.
// The user content controller retains it as a script message handler, so it
// must not retain the web view, or neither would ever be freed.
@interface CRTWebViewBridge : NSObject <WKNavigationDelegate, WKScriptMessageHandler, WKUIDelegate>
{
@public
    NativeWebView *owner;   // assign; cleared by -detach
    WKWebView *webView;     // assign; cleared by -detach
}
- (instancetype)initWithOwner:(NativeWebView *)item webView:(WKWebView *)view;
- (void)detach;
@end

@implementation CRTWebViewBridge
- (instancetype)initWithOwner:(NativeWebView *)item webView:(WKWebView *)view
{
    if ((self = [super init])) {
        owner = item;
        webView = view;
        for (NSString *key in observedKeys())
            [webView addObserver:self forKeyPath:key options:0 context:KVOContext];
    }
    return self;
}

- (void)detach
{
    if (webView) {
        for (NSString *key in observedKeys())
            [webView removeObserver:self forKeyPath:key context:KVOContext];
    }
    webView = nil;
    owner = nullptr;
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
    // The page itself can post here too, so take nothing on trust.
    if (!owner || ![message.body isKindOfClass:[NSDictionary class]])
        return;
    NSDictionary *body = (NSDictionary *)message.body;
    id level = body[@"level"], text = body[@"text"];
    owner->nativeConsoleMessage([level isKindOfClass:[NSString class]] ? QString::fromNSString(level) : QString(),
                                [text isKindOfClass:[NSString class]] ? QString::fromNSString(text) : QString());
}

- (void)webView:(WKWebView *)view didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error
{
    if (owner && !endedOnPurpose(error))
        owner->nativeLoadFailed(QUrl::fromNSURL(view.URL), QString::fromNSString(error.localizedDescription));
}

- (void)webView:(WKWebView *)view didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error
{
    if (owner && !endedOnPurpose(error)) {
        NSURL *failing = error.userInfo[NSURLErrorFailingURLErrorKey];
        owner->nativeLoadFailed(QUrl::fromNSURL([failing isKindOfClass:[NSURL class]] ? failing : view.URL),
                                QString::fromNSString(error.localizedDescription));
    }
}

// A link with target=_blank, or window.open: the pane has one page, so load it
// here instead of in a new window.
- (WKWebView *)webView:(WKWebView *)view createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
   forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features
{
    if (!action.targetFrame)
        [view loadRequest:action.request];
    return nil;
}
@end

// Hooks console.* and page errors in every frame, posting them to the handler
// above. It has to run in the page's own JavaScript world to see the page's
// console calls, so the page can post fake messages too; they only ever reach
// consoleMessages().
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
})();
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

NativeWebView::NativeWebView(QQuickItem *parent)
    : QQuickItem(parent)
{
    @autoreleasepool {
        setFlag(ItemHasContents, true);

        WKWebViewConfiguration *config = [[[WKWebViewConfiguration alloc] init] autorelease];
        m_contentController = [config.userContentController retain];
        WKUserScript *script = [[[WKUserScript alloc] initWithSource:ConsoleScript
                                                       injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                                    forMainFrameOnly:NO] autorelease];
        [m_contentController addUserScript:script];

        m_webView = [[CRTWebView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100) configuration:config];
        m_webView->owner = this;
        // Shown once it is placed over the item in a window.
        m_webView.hidden = YES;
        m_webView.inspectable = YES;
        m_bridge = [[CRTWebViewBridge alloc] initWithOwner:this webView:m_webView];
        [m_contentController addScriptMessageHandler:m_bridge name:ConsoleHandlerName];   // retains m_bridge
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
        // The frameSwapped connection has the window as its context, so it
        // outlives this item unless it is cut here.
        for (const auto &c : std::as_const(m_windowConnections))
            disconnect(c);
        for (const auto &c : std::as_const(m_ancestorConnections))
            disconnect(c);

        m_webView->owner = nullptr;
        [m_contentController removeScriptMessageHandlerForName:ConsoleHandlerName];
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
        [m_contentController release];
        m_contentController = nil;
        [m_bridge release];
        m_bridge = nil;
    }
}

// ---- properties -----------------------------------------------------------

void NativeWebView::setUrl(const QUrl &url)
{
    if (!url.isValid() || url.isEmpty())
        return;
    // Blocking on, and the list not ready yet: loaded once it is
    // (blockListSettled), so the first page is blocked as the others are.
    if (m_contentBlocking && s_blockListState == BlockListState::Compiling) {
        m_deferredUrl = url;
        return;
    }
    m_deferredUrl = QUrl();
    load(url);
}

void NativeWebView::load(const QUrl &url)
{
    @autoreleasepool {
        if (url.isLocalFile()) {
            NSURL *file = url.toNSURL();
            NSURL *folder = QUrl::fromLocalFile(QFileInfo(url.toLocalFile()).absolutePath()).toNSURL();
            [m_webView loadFileURL:file allowingReadAccessToURL:folder];
        } else {
            [m_webView loadRequest:[NSURLRequest requestWithURL:url.toNSURL()]];
        }
    }
}

void NativeWebView::setContentBlocking(bool on)
{
    if (on == m_contentBlocking)
        return;
    m_contentBlocking = on;
    applyContentBlocking();
    if (m_deferredUrl.isValid() && !(on && s_blockListState == BlockListState::Compiling)) {
        const QUrl url = m_deferredUrl;
        m_deferredUrl = QUrl();
        load(url);
    } else if (!m_deferredUrl.isValid()) {
        @autoreleasepool {
            if (m_webView.URL)
                [m_webView reload];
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
        if (view->m_deferredUrl.isValid()) {
            const QUrl url = view->m_deferredUrl;
            view->m_deferredUrl = QUrl();
            view->load(url);
        }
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

void NativeWebView::nativeStateChanged()
{
    const QUrl u = QUrl::fromNSURL(m_webView.URL);
    const QString t = QString::fromNSString(m_webView.title ? m_webView.title : @"");
    const bool l = m_webView.loading, b = m_webView.canGoBack, f = m_webView.canGoForward;
    if (u != m_url) { m_url = u; emit urlChanged(); }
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
    entry.text = text.size() > MaxConsoleTextLength ? text.left(MaxConsoleTextLength) + QStringLiteral("…") : text;
    entry.time = QDateTime::currentDateTime();
    m_console.append(entry);
    while (m_console.size() > MaxConsoleEntries)
        m_console.removeFirst();
}

QVariantList NativeWebView::consoleMessages()
{
    QVariantList list;
    list.reserve(m_console.size());
    for (const ConsoleEntry &e : std::as_const(m_console))
        list << QVariantMap{{QStringLiteral("level"), e.level}, {QStringLiteral("text"), e.text},
                            {QStringLiteral("time"), e.time}};
    m_console.clear();
    return list;
}

void NativeWebView::nativeLoadFailed(const QUrl &url, const QString &error)
{
    emit loadFailed(url, error);
}

void NativeWebView::nativeBecameFirstResponder()
{
    if (m_tearingDown || m_takingKeyboard)
        return;
    // Queued: QML must not run inside AppKit's first-responder change. It is
    // dropped if the item is destroyed before it is delivered.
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

// ---- navigation and scripting ---------------------------------------------

void NativeWebView::goBack() { @autoreleasepool { [m_webView goBack]; } }
void NativeWebView::goForward() { @autoreleasepool { [m_webView goForward]; } }
void NativeWebView::reload() { @autoreleasepool { [m_webView reload]; } }
void NativeWebView::stop() { @autoreleasepool { [m_webView stopLoading]; } }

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
    const QJSValue result = callback.call(jsArgs);
    if (result.isError())
        qWarning().noquote() << "NativeWebView: a callback threw:" << result.toString();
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
    @autoreleasepool {
        QPointer<NativeWebView> self(this);
        const QJSValue cb = callback;
        NSString *file = [[path.toNSString() copy] autorelease];   // retained by the block
        WKSnapshotConfiguration *config = [[[WKSnapshotConfiguration alloc] init] autorelease];
        [m_webView takeSnapshotWithConfiguration:config completionHandler:^(NSImage *image, NSError *error) {
            if (!self)
                return;
            CGImageRef cg = image ? [image CGImageForProposedRect:nullptr context:nil hints:nil] : nullptr;
            if (!cg) {
                self->deliver(cb, {false, error ? errorText(error) : QStringLiteral("WebKit returned no image."), 0, 0, 0});
                return;
            }
            NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage:cg] autorelease];
            NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            if (!png) {
                self->deliver(cb, {false, QStringLiteral("The snapshot could not be encoded as PNG."), 0, 0, 0});
                return;
            }
            NSError *writeError = nil;
            const bool ok = [png writeToFile:file options:NSDataWritingAtomic error:&writeError];
            self->deliver(cb, {ok, ok ? QString() : errorText(writeError),
                               int(CGImageGetWidth(cg)), int(CGImageGetHeight(cg)), qint64(png.length)});
        }];
    }
}

// ---- frozen: a picture of the page in the scene instead of the native view --

void NativeWebView::setFrozen(bool on)
{
    if (m_frozen == on)
        return;
    m_frozen = on;
    const quint64 generation = ++m_freezeGeneration;
    emit frozenChanged();

    if (!on) {
        m_snapshot = QImage();
        m_snapshotDirty = true;
        syncNativeFrame();   // shows the native view at once
        update();            // drops the picture on the next frame
        return;
    }

    @autoreleasepool {
        QPointer<NativeWebView> self(this);
        WKSnapshotConfiguration *config = [[[WKSnapshotConfiguration alloc] init] autorelease];
        [m_webView takeSnapshotWithConfiguration:config completionHandler:^(NSImage *image, NSError *) {
            // A later freeze or thaw has taken over.
            if (!self || self->m_tearingDown || !self->m_frozen || self->m_freezeGeneration != generation)
                return;
            CGImageRef cg = image ? [image CGImageForProposedRect:nullptr context:nil hints:nil] : nullptr;
            self->m_snapshot = cg ? imageFromCG(cg) : QImage();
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
    if (!m_frozen || m_snapshot.isNull()) {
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
    textureNode->setRect(boundingRect());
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

void NativeWebView::syncNativeFrame()
{
    @autoreleasepool {
        if (!m_webView)
            return;
        NSView *host = m_webView.superview;
        const QRectF r = mapRectToScene(boundingRect());
        const bool snapshotStandsIn = m_frozen && m_webView.hidden;
        const bool hide = !host || !isVisible() || r.width() < 1 || r.height() < 1 || snapshotStandsIn;
        if (host) {
            const NSRect f = host.isFlipped
                ? NSMakeRect(r.x(), r.y(), r.width(), r.height())
                : NSMakeRect(r.x(), NSHeight(host.bounds) - r.y() - r.height(), r.width(), r.height());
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

void BrowserData::clear(const QJSValue &callback)
{
    QPointer<BrowserData> self(this);
    QJSValue cb = callback;
    @autoreleasepool {
        WKWebsiteDataStore *store = [WKWebsiteDataStore defaultDataStore];
        [store removeDataOfTypes:[WKWebsiteDataStore allWebsiteDataTypes]
                   modifiedSince:[NSDate distantPast]
               completionHandler:^{
            @autoreleasepool {
                const QList<NativeWebView *> views = s_liveViews.values();
                for (NativeWebView *view : views) {
                    if (s_liveViews.contains(view) && view->m_webView.URL)
                        [view->m_webView reload];
                }
            }
            if (self && cb.isCallable())
                cb.call();
        }];
    }
}
