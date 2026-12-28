// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

// Manual reference counting and autorelease pools as in nativewebview.mm.

#include "dashboardview.h"

#include <QCoreApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>

#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

// The script world :/dashboard.js runs in, and the handler only that world has,
// which the script names too.
static NSString *const WorldName = @"CRTPlusDashboard";
static NSString *const HandlerName = @"crtDashboard";

static WKContentWorld *scriptWorld()
{
    return [WKContentWorld worldWithName:WorldName];
}

// The page's delegate and message handler. The content controller retains it,
// so it must not retain the view.
@interface CRTDashboardDelegate : NSObject <WKNavigationDelegate, WKScriptMessageHandler>
{
@public
    DashboardView *owner;   // assign; cleared as the item goes
}
@end

@implementation CRTDashboardDelegate
- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler
{
    decisionHandler(owner && owner->nativeMayLoad(action) ? WKNavigationActionPolicyAllow
                                                          : WKNavigationActionPolicyCancel);
}

- (void)webView:(WKWebView *)view didFinishNavigation:(WKNavigation *)navigation
{
    if (owner)
        owner->nativePageLoaded();
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)view
{
    if (owner)
        owner->nativePageGone();
}

- (void)userContentController:(WKUserContentController *)controller
      didReceiveScriptMessage:(WKScriptMessage *)message
{
    if (owner)
        owner->nativeAsked(message);
}

- (void)goToPane:(NSMenuItem *)item
{
    if (owner && [item.representedObject isKindOfClass:[NSString class]])
        owner->nativeGo(QString::fromNSString(item.representedObject));
}
- (void)toggleOrchestrator:(NSMenuItem *)item
{
    if (owner && [item.representedObject isKindOfClass:[NSString class]])
        owner->nativeOrchestrator(QString::fromNSString(item.representedObject), item.state != NSControlStateValueOn);
}
- (void)pickRules:(NSMenuItem *)item
{
    NSArray<NSString *> *picked = item.representedObject;   // the pane's id, the set's
    if (owner && [picked isKindOfClass:[NSArray class]]) {
        const QString rules = QString::fromNSString(picked[1]);
        owner->nativeOrchestrator(QString::fromNSString(picked[0]), true, &rules);
    }
}
- (void)closePane:(NSMenuItem *)item
{
    if (owner && [item.representedObject isKindOfClass:[NSString class]])
        owner->nativeClosePane(QString::fromNSString(item.representedObject));
}
- (void)newPane:(NSMenuItem *)item
{
    if (owner && [item.representedObject isKindOfClass:[NSString class]])
        owner->nativeNewPane(QString::fromNSString(item.representedObject));
}
- (void)newTab:(NSMenuItem *)item
{
    if (owner)
        owner->nativeNewTab();
}

// Of the tracking area on the page.
- (void)mouseEntered:(NSEvent *)event
{
}
- (void)mouseMoved:(NSEvent *)event
{
    if (owner)
        owner->nativePointer(event);
}
- (void)mouseExited:(NSEvent *)event
{
    if (owner)
        owner->nativePointer(nil);
}
@end

static WKWebViewConfiguration *pageConfiguration()
{
    WKWebViewConfiguration *config = [[[WKWebViewConfiguration alloc] init] autorelease];
    config.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
    // The page's own script: it has none, and none that got into it would run.
    // The app's runs all the same.
    config.defaultWebpagePreferences.allowsContentJavaScript = NO;
    config.preferences.javaScriptCanOpenWindowsAutomatically = NO;
    // Tab goes from box to box, whatever macOS's Keyboard Navigation says.
    config.preferences.tabFocusesLinks = YES;
    return config;
}

DashboardView::DashboardView(QQuickItem *parent)
    : NativeWebView(pageConfiguration(), parent)
{
    @autoreleasepool {
        m_delegate = [[CRTDashboardDelegate alloc] init];
        m_delegate->owner = this;
        WKWebView *view = webView();
        view.navigationDelegate = m_delegate;
        // The page is drawn dark, as the terminals around it are; its scroll
        // bars and the text field's caret follow.
        view.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        [view.configuration.userContentController addScriptMessageHandler:m_delegate
                                                             contentWorld:scriptWorld()
                                                                     name:HandlerName];
        [view addTrackingArea:[[[NSTrackingArea alloc]
            initWithRect:NSZeroRect
                 options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveInActiveApp | NSTrackingInVisibleRect
                   owner:m_delegate userInfo:nil] autorelease]];
        loadPage();
    }
}

DashboardView::~DashboardView()
{
    @autoreleasepool {
        m_delegate->owner = nullptr;
        for (NSTrackingArea *area in webView().trackingAreas) {   // which does not retain its owner
            if (area.owner == m_delegate)
                [webView() removeTrackingArea:area];
        }
        retireView(webView());   // before the delegate goes, which the view does not retain
        [m_delegate release];
    }
}

void DashboardView::loadPage()
{
    @autoreleasepool {
        setReady(false);
        m_loading = true;
        m_queue.clear();
        const QString page = QString::fromUtf8(resourceBytes(QStringLiteral(":/dashboard.html")));
        [webView() loadHTMLString:page.toNSString() baseURL:nil];
    }
}

bool DashboardView::nativeMayLoad(WKNavigationAction *action)
{
    if (!m_loading || !action.targetFrame.isMainFrame || action.navigationType != WKNavigationTypeOther)
        return false;
    m_loading = false;
    return true;
}

void DashboardView::nativePageLoaded()
{
    @autoreleasepool {
        QPointer<DashboardView> self(this);
        const QString script = QString::fromUtf8(resourceBytes(QStringLiteral(":/dashboard.js")));
        [webView() evaluateJavaScript:script.toNSString() inFrame:nil inContentWorld:scriptWorld()
                    completionHandler:^(id, NSError *error) {
            if (error)
                qWarning("The Dashboard's script failed: %s", error.description.UTF8String);
            if (!self || error)
                return;
            self->m_told.clear();
            self->m_shownTold = -1;
            self->setReady(true);
            emit self->pageLoaded();
            self->tellSoon();
        }];
    }
}

// The page's process ended, as in a crash.
void DashboardView::nativePageGone()
{
    setReady(false);
    m_gone = true;
    reloadPage();
}

// A page that is gone is loaded again, once for each time it is shown: one
// whose process ended every time would start processes without end.
void DashboardView::reloadPage()
{
    if (!m_gone || m_reloaded)
        return;
    m_gone = false;
    m_reloaded = true;
    loadPage();
}

void DashboardView::setReady(bool ready)
{
    if (ready == m_ready)
        return;
    m_ready = ready;
    emit readyChanged();
}

bool DashboardView::mayEase() const
{
    @autoreleasepool {
        NSWindow *window = webView().window;
        return !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion && window.visible
            && !window.miniaturized && (window.occlusionState & NSWindowOcclusionStateVisible);
    }
}

void DashboardView::itemChange(ItemChange change, const ItemChangeData &value)
{
    NativeWebView::itemChange(change, value);
    if (change == ItemVisibleHasChanged && value.boolValue)
        bringToFront();
}

// Over the window's other native views as it shows, they in the order they
// were among themselves: the pages, files and devices of panes made after the
// Dashboard were put over it, and it fades in and out over them.
struct FrontOrder {
    NSView *front;
    NSArray<NSView *> *before;
};
static NSComparisonResult frontLast(__kindof NSView *a, __kindof NSView *b, void *context)
{
    const FrontOrder *order = static_cast<const FrontOrder *>(context);
    const NSUInteger i = a == order->front ? NSNotFound : [order->before indexOfObjectIdenticalTo:a];
    const NSUInteger j = b == order->front ? NSNotFound : [order->before indexOfObjectIdenticalTo:b];
    return i < j ? NSOrderedAscending : i > j ? NSOrderedDescending : NSOrderedSame;
}

void DashboardView::bringToFront()
{
    @autoreleasepool {
        WKWebView *view = webView();
        NSView *host = view.superview;
        if (!host || host.subviews.lastObject == view)
            return;
        FrontOrder order{view, [[host.subviews copy] autorelease]};
        [host sortSubviewsUsingFunction:frontLast context:&order];
    }
}

void DashboardView::setModel(const QVariantMap &model)
{
    if (model == m_model)
        return;
    m_model = model;
    emit modelChanged();
    tellSoon();
}

void DashboardView::tell(const QVariantMap &message)
{
    // What the page shows comes from the model, given it first; these only add
    // to it, and are of no use to a page still to come.
    if (!m_ready)
        return;
    // Kept until the next turn of the event loop, the newest of them alone.
    static constexpr int QueueMax = 200;
    if (m_queue.size() >= QueueMax)
        m_queue.removeFirst();
    m_queue.append(message);
    tellSoon();
}

// From the event loop: this is called as the item is laid out.
void DashboardView::ownPageActivity()
{
    QMetaObject::invokeMethod(this, [this] {
        const bool shown = pageShown();
        if (shown == m_shown)
            return;
        m_shown = shown;
        if (shown) {
            m_reloaded = false;
            reloadPage();
        }
        emit shownChanged();
        tellSoon();
    }, Qt::QueuedConnection);
}

void DashboardView::tellSoon()
{
    if (m_tellPending)
        return;
    m_tellPending = true;
    QMetaObject::invokeMethod(this, &DashboardView::flush, Qt::QueuedConnection);
}

void DashboardView::flush()
{
    m_tellPending = false;
    if (!m_ready)
        return;
    // Out of sight, the page stops moving things, and starts again in sight.
    if (m_shownTold != int(m_shown)) {
        m_shownTold = int(m_shown);
        send(m_shown ? "{\"shown\":true}" : "{\"shown\":false}");
    }
    const QJsonObject model = QJsonObject::fromVariantMap(m_model);
    const QByteArray json = QJsonDocument(model).toJson(QJsonDocument::Compact);
    if (json != m_told) {
        m_told = json;
        m_ids.clear();
        m_orchestrators.clear();
        m_sessionIds.clear();
        m_tabIds.clear();
        const QVariantList nodes = m_model.value(QStringLiteral("nodes")).toList();
        for (const QVariant &v : nodes) {
            const QVariantMap node = v.toMap();
            const QString id = node.value(QStringLiteral("id")).toString();
            m_ids.insert(id);
            if (node.value(QStringLiteral("session")).toBool())
                m_sessionIds.insert(id);
            const auto orchestrator = node.constFind(QStringLiteral("orchestrator"));
            if (orchestrator != node.constEnd())
                m_orchestrators.insert(id, {orchestrator->toBool(), node.value(QStringLiteral("rules")).toString()});
        }
        const QVariantList tabs = m_model.value(QStringLiteral("tabs")).toList();
        for (const QVariant &v : tabs)
            m_tabIds.insert(v.toMap().value(QStringLiteral("id")).toString());
        m_ids.remove(QString());
        m_sessionIds.remove(QString());
        m_tabIds.remove(QString());
        send("{\"model\":" + json + "}");
    }
    const QVariantList queue = std::exchange(m_queue, {});
    for (const QVariant &message : queue)
        send(QJsonDocument(QJsonObject::fromVariantMap(message.toMap())).toJson(QJsonDocument::Compact));
}

void DashboardView::send(const QByteArray &json)
{
    @autoreleasepool {
        [webView() callAsyncJavaScript:@"dashboard(JSON.parse(json))"
                             arguments:@{@"json": QString::fromUtf8(json).toNSString()}
                               inFrame:nil inContentWorld:scriptWorld() completionHandler:nil];
    }
}

// WebKit tells a page of the pointer only while its window has the keyboard,
// which the Dashboard's window on a pane may have: the page is told here then.
void DashboardView::nativePointer(NSEvent *event)
{
    @autoreleasepool {
        WKWebView *view = webView();
        NSWindow *window = view.window;
        bool over = event && m_ready && m_shown && !window.keyWindow;
        // Not through a window of the Dashboard's over it.
        for (NSWindow *child in over ? window.childWindows : @[])
            over = over && !(child.visible && NSPointInRect([window convertPointToScreen:event.locationInWindow], child.frame));
        if (!over && !m_pointerTold)
            return;
        m_pointerTold = over;
        QJsonValue at;
        if (over) {
            const NSPoint p = [view convertPoint:event.locationInWindow fromView:nil];
            at = QJsonObject{{QStringLiteral("x"), p.x}, {QStringLiteral("y"), view.flipped ? p.y : view.bounds.size.height - p.y}};
        } else if (event && window.keyWindow) {
            return;   // WebKit's to tell again
        }
        send(QJsonDocument(QJsonObject{{QStringLiteral("pointer"), at}}).toJson(QJsonDocument::Compact));
    }
}

void DashboardView::nativeAsked(WKScriptMessage *message)
{
    if (message.webView != webView() || !message.frameInfo.isMainFrame
        || ![message.world.name isEqualToString:WorldName] || ![message.body isKindOfClass:[NSString class]])
        return;
    const QJsonObject page = QJsonDocument::fromJson(QString::fromNSString(message.body).toUtf8()).object();
    const QString what = page.value(QStringLiteral("do")).toString();
    const QString id = page.value(QStringLiteral("id")).toString();
    QVariantMap request{{QStringLiteral("do"), what}};
    if (what == QLatin1String("view")) {
        const QString view = page.value(QStringLiteral("view")).toString();
        if (view != QLatin1String("all") && !m_tabIds.contains(view))
            return;
        request.insert(QStringLiteral("view"), view);
    } else if (what == QLatin1String("pick") || what == QLatin1String("go")) {
        if (!m_ids.contains(id))
            return;
        request.insert(QStringLiteral("id"), id);
    } else if (what == QLatin1String("chat")) {
        if (!m_ids.contains(id))
            return;
        request.insert(QStringLiteral("id"), id);
        for (const char *place : {"x", "y", "w", "h", "right"})
            request.insert(QLatin1String(place), page.value(QLatin1String(place)).toDouble());
    } else if (what == QLatin1String("open")) {
        // Which of its details, not an address: the app knows where it leads.
        static const QStringList places{QStringLiteral("folder"), QStringLiteral("branch"), QStringLiteral("pull")};
        const QString place = page.value(QStringLiteral("place")).toString();
        if (!m_ids.contains(id) || !places.contains(place))
            return;
        request.insert(QStringLiteral("id"), id);
        request.insert(QStringLiteral("place"), place);
        request.insert(QStringLiteral("outside"), page.value(QStringLiteral("outside")).toBool());
        for (const char *side : {"x", "y", "w", "h", "right"})
            request.insert(QLatin1String(side), page.value(QLatin1String(side)).toDouble());
    } else if (what == QLatin1String("send")) {
        // What a person types in the prompt box: a line or a few, as long as a
        // prompt goes.
        static constexpr int TextMax = 4000;
        const QString text = page.value(QStringLiteral("text")).toString();
        if (!m_sessionIds.contains(id) || text.trimmed().isEmpty() || text.size() > TextMax)
            return;
        request.insert(QStringLiteral("id"), id);
        request.insert(QStringLiteral("text"), text);
        request.insert(QStringLiteral("ai"), page.value(QStringLiteral("ai")).toBool());
    } else if (what == QLatin1String("finder")) {
        request.insert(QStringLiteral("path"), page.value(QStringLiteral("path")).toString());
    } else if (what == QLatin1String("menu")) {
        showMenu(id, page.value(QStringLiteral("tab")).toString(), page.value(QStringLiteral("newTab")).toBool(),
                 page.value(QStringLiteral("editable")).toBool(), page.value(QStringLiteral("selected")).toBool(),
                 page.value(QStringLiteral("x")).toDouble(), page.value(QStringLiteral("y")).toDouble());
        return;
    } else if (what != QLatin1String("unpick")) {
        return;
    }
    emit asked(request);
}

void DashboardView::nativeGo(const QString &paneId)
{
    // The model may have changed while the menu was open.
    if (m_ids.contains(paneId))
        emit asked({{QStringLiteral("do"), QStringLiteral("go")}, {QStringLiteral("id"), paneId}});
}

void DashboardView::nativeClosePane(const QString &paneId)
{
    if (m_ids.contains(paneId))
        emit asked({{QStringLiteral("do"), QStringLiteral("close")}, {QStringLiteral("id"), paneId}});
}

void DashboardView::nativeOrchestrator(const QString &paneId, bool on, const QString *rules)
{
    if (!m_orchestrators.contains(paneId))
        return;
    QVariantMap request{{QStringLiteral("do"), QStringLiteral("orchestrator")}, {QStringLiteral("id"), paneId},
                        {QStringLiteral("on"), on}};
    if (rules)
        request.insert(QStringLiteral("rules"), *rules);
    emit asked(request);
}

void DashboardView::nativeNewPane(const QString &tabId)
{
    if (m_tabIds.contains(tabId))
        emit asked({{QStringLiteral("do"), QStringLiteral("newPane")}, {QStringLiteral("tab"), tabId}});
}

void DashboardView::nativeNewTab()
{
    emit asked({{QStringLiteral("do"), QStringLiteral("newTab")}});
}

// The app's menu where the page had a right click or a Control-click, at (x, y)
// in its CSS pixels: the page keeps WebKit's own from showing (dashboard.js),
// whose Reload, AutoFill and the rest are of no use here. Go to This Pane over
// one of the model's cards, as the details' button, and Orchestrator, ticked
// while its pane is its tab's, when it can be, with its sets of rules when
// there are more than one, and Close Pane…, which asks first; New Pane over the
// background of one of its tabs, New Tab over that of all of them; Copy over
// text picked, and in the prompt box Cut, Copy and Paste, sent to the view as
// the Edit menu sends them. None of them: no menu.
void DashboardView::showMenu(const QString &paneId, const QString &tabId, bool newTab, bool editable, bool selected, qreal x, qreal y)
{
    @autoreleasepool {
        WKWebView *view = webView();
        NSMenu *menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
        menu.autoenablesItems = NO;
        const auto add = [menu](const char *title, SEL action, NSObject *target) {
            NSMenuItem *item = [menu addItemWithTitle:QCoreApplication::translate("DashboardView", title).toNSString()
                                               action:action keyEquivalent:@""];
            item.target = target;
            return item;
        };
        if (m_ids.contains(paneId))
            add(QT_TRANSLATE_NOOP("DashboardView", "Go to This Pane"), @selector(goToPane:), m_delegate)
                .representedObject = paneId.toNSString();
        if (m_orchestrators.contains(paneId)) {
            NSMenuItem *item = add(QT_TRANSLATE_NOOP("DashboardView", "Orchestrator"), @selector(toggleOrchestrator:), m_delegate);
            item.representedObject = paneId.toNSString();
            const Role role = m_orchestrators.value(paneId);
            item.state = role.on ? NSControlStateValueOn : NSControlStateValueOff;
            // The sets of rules, as menus/OrchestratorRulesMenu.qml has them.
            if (m_ruleSets.size() > 1) {
                NSMenu *sets = [[[NSMenu alloc] initWithTitle:@""] autorelease];
                sets.autoenablesItems = NO;
                for (const QVariant &v : std::as_const(m_ruleSets)) {
                    const QVariantMap set = v.toMap();
                    const QString id = set.value(QStringLiteral("id")).toString();
                    NSMenuItem *pick = [sets addItemWithTitle:set.value(QStringLiteral("name")).toString().toNSString()
                                                       action:@selector(pickRules:) keyEquivalent:@""];
                    pick.target = m_delegate;
                    pick.representedObject = @[paneId.toNSString(), id.toNSString()];
                    pick.state = role.on && role.rules == id ? NSControlStateValueOn : NSControlStateValueOff;
                }
                add(QT_TRANSLATE_NOOP("DashboardView", "Orchestrator Rules"), nil, nil).submenu = sets;
            }
        }
        if (m_ids.contains(paneId)) {
            [menu addItem:[NSMenuItem separatorItem]];
            add(QT_TRANSLATE_NOOP("DashboardView", "Close Pane…"), @selector(closePane:), m_delegate)
                .representedObject = paneId.toNSString();
        }
        if (m_tabIds.contains(tabId))
            add(QT_TRANSLATE_NOOP("DashboardView", "New Pane"), @selector(newPane:), m_delegate)
                .representedObject = tabId.toNSString();
        else if (newTab)
            add(QT_TRANSLATE_NOOP("DashboardView", "New Tab"), @selector(newTab:), m_delegate);
        if (editable) {
            add(QT_TRANSLATE_NOOP("DashboardView", "Cut"), @selector(cut:), view).enabled = selected;
            add(QT_TRANSLATE_NOOP("DashboardView", "Copy"), @selector(copy:), view).enabled = selected;
            add(QT_TRANSLATE_NOOP("DashboardView", "Paste"), @selector(paste:), view).enabled =
                [NSPasteboard.generalPasteboard canReadObjectForClasses:@[NSString.class] options:nil];
        } else if (selected) {
            if (menu.numberOfItems)
                [menu addItem:[NSMenuItem separatorItem]];
            add(QT_TRANSLATE_NOOP("DashboardView", "Copy"), @selector(copy:), view);
        }
        if (!menu.numberOfItems || !view.window)
            return;
        const CGFloat zoom = view.pageZoom > 0 ? view.pageZoom : 1;
        const NSPoint at = NSMakePoint(x * zoom, view.flipped ? y * zoom : NSHeight(view.bounds) - y * zoom);
        // After the page's message is handled, not inside it: the menu runs its
        // own loop until the person is done with it. The menu, the view and the
        // delegate, targets its items do not keep, are kept as long, should the
        // Dashboard go meanwhile; the delegate's owner is cleared then.
        CRTDashboardDelegate *delegate = [m_delegate retain];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (view.window)
                [menu popUpMenuPositioningItem:nil atLocation:at inView:view];
            [delegate release];
        });
    }
}
