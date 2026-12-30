// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef NATIVEWEBVIEW_H
#define NATIVEWEBVIEW_H

#include <QDateTime>
#include <QHash>
#include <QImage>
#include <QJSValue>
#include <QJsonObject>
#include <QList>
#include <QQuickItem>
#include <QUrl>
#include <QVariant>

#include <atomic>
#include <functional>
#include <map>
#include <memory>

class QTimer;
struct SavedFile;

Q_FORWARD_DECLARE_OBJC_CLASS(NSEvent);
Q_FORWARD_DECLARE_OBJC_CLASS(NSObject);
Q_FORWARD_DECLARE_OBJC_CLASS(CRTWebView);
Q_FORWARD_DECLARE_OBJC_CLASS(CRTWebViewBridge);
Q_FORWARD_DECLARE_OBJC_CLASS(CRTWebPopup);
Q_FORWARD_DECLARE_OBJC_CLASS(CRTLoginFrame);
Q_FORWARD_DECLARE_OBJC_CLASS(NSMutableArray);
Q_FORWARD_DECLARE_OBJC_CLASS(NSURL);
Q_FORWARD_DECLARE_OBJC_CLASS(NSURLRequest);
Q_FORWARD_DECLARE_OBJC_CLASS(NSURLResponse);
Q_FORWARD_DECLARE_OBJC_CLASS(WKFrameInfo);
Q_FORWARD_DECLARE_OBJC_CLASS(WKWebView);
Q_FORWARD_DECLARE_OBJC_CLASS(WKWebViewConfiguration);
Q_FORWARD_DECLARE_OBJC_CLASS(WKWindowFeatures);
Q_FORWARD_DECLARE_OBJC_CLASS(WKNavigation);
Q_FORWARD_DECLARE_OBJC_CLASS(WKNavigationAction);
Q_FORWARD_DECLARE_OBJC_CLASS(WKUserContentController);

/// A web page in a pane: a QML item that owns a WKWebView and keeps it over
/// the item's place in the window.
///
/// The page is a native view on top of the whole Qt Quick scene. Nothing QML
/// draws can cover it, and clicks over it go to the page. While a menu, popup
/// or drag is over the item, set `frozen`: the page is then drawn as a still
/// picture in the scene and the native view is hidden, so QML can draw over it.
///
/// QML opacity and clipping do not reach the native view. It follows the
/// item's effective visibility (its own `visible`, its ancestors' and its
/// window's), and `nativeOpacity` dims it.
///
/// A page away from sight (its item hidden, as in a background tab, or its
/// window minimized or covered) draws nothing and runs its timers once a
/// second, as WebKit does by itself, and its media is suspended until it shows
/// again. It runs on otherwise, its connections with it, unless it keeps a core
/// busy: then it is suspended, and woken for a few seconds three times a
/// minute, until it is busy no more, is shown or is used by an AI tool. While
/// one is used, and for half a minute after, it draws and runs its timers as if
/// it was in sight, unless its window is minimized or hidden. One
/// away from the window's view, or in a minimized window, for ten
/// minutes is given up, its WebContent process with it, unless it has media,
/// playing or not (WebKit tells no more), a dialog or file chooser waits, or an
/// AI tool's action ran in that time. Its address, title and history stay, a
/// picture of it stands in for it, and it loads again as it shows, as it is
/// navigated, or as an action of runAction's needs it, which waits for that
/// load. A page shown in a window that is not the key window runs as any
/// shown page does.
///
/// Keyboard: the page keeps the keyboard only while this item has QML active
/// focus. When active focus moves to another item, typing goes back to Qt;
/// when this item gains active focus, typing goes to the page, or to the
/// newest window it opened. A click in the page, or in a window it opened,
/// gives it the keyboard at once and emits `pageFocused`; the pane should
/// answer with forceActiveFocus() on this item. fillPasswords() gives this
/// item active focus itself. Out of view, or while an AI tool uses it
/// (noteUse) and the person does not, the page cannot take the keyboard by
/// script, nor can a window it opened.
///
/// A window the page opens (a script's window.open, or a form or link aimed at
/// a new window by script, as a sign-in does) shows over the pane, within it,
/// its own size or less, the pane's page dimmed around it and out of reach of
/// clicks, with its address above it and a button that closes it. It is
/// placed, hidden, shown and frozen with the page, and goes with it to
/// another window. It closes as its page calls window.close(), as the person
/// clicks its button or presses Command-W while it has the keyboard, or as
/// this item goes. Its alerts and file chooser are sheets on the window, only
/// while it has the keyboard; otherwise they are answered as cancelled, as is
/// a file chooser an AI tool's action asks for, as the page's is. While one
/// is open the page is never given up. AI tools' actions act on the page
/// alone.
///
/// The page's JavaScript dialogs (alert, confirm, prompt) and file chooser are
/// shown as sheets on the window, only while the page, or a window it opened,
/// has the keyboard, so the person is at the pane: a dialog opened by a page
/// in the background waits, the page stopped, until the page or such a
/// window has the keyboard (the person clicks in it, or this item gains
/// active focus), and a file chooser it asks for meanwhile is answered as
/// cancelled. From a page's second dialog on, the sheet offers to answer
/// that page's further dialogs as cancelled, until it navigates. An AI tool
/// answers a dialog with runAction's DIALOG. Setting `url`, goBack(),
/// goForward() and reload() answer a waiting dialog as cancelled first, as
/// the load would otherwise wait for it; so do a load held back for the block
/// list, once it goes ahead, and the reloads that switching `contentBlocking`
/// and BrowserData::clear() make.
///
/// The page opens no other app by itself. When it, a frame in it or a window it
/// opened goes to an address WebKit does not load, as mailto: or an app's own
/// scheme, by a link, a script, a form, a redirect or a new window, a sheet
/// asks the person whether the app may open it, naming the site that asks and
/// the app; it shows when a dialog would, and a load that answers a dialog as
/// cancelled answers it so too. Once the person has answered, the page cannot
/// ask again until they click or type in it, or load another. Nothing is asked
/// or opened for an AI tool's action, whose result says so, and no tool can
/// answer. Only such an address the item itself is told to load, as `url` is
/// set to one the person typed, opens at once. A web link stays in the pane
/// even if an app claims its site.
///
/// The bookmarks manager (bookmarksPageUrl) is a page of the app's own. Its
/// script runs in a script world of its own, and asks bookmarksHandler for
/// the bookmarks and for each change the person makes; nothing else, no page
/// nor a frame in one, can reach that handler. Only the item itself brings
/// the manager up, and only as the page, never in a frame: `url` set to its
/// address, goBack(), goForward() or reload() onto it, or runAction's
/// NAVIGATE going back, forward or reloading onto it. A navigation to its
/// scheme that is not the one the item has just started, of that kind, is
/// refused: a page's link, form, script or refresh to it, a redirect to it,
/// a page's move in its history onto it, a frame of it, a new window on it.
///
/// The help, crtplus://help/, is a page of the app's own too, brought up in the
/// same way alone. Its script is an ordinary page's, with no way to reach the
/// app, and it loads nothing. Once shown, it goes from one place in it to
/// another (its address with the #fragment of a section or topic) as any page
/// does.
class NativeWebView : public QQuickItem
{
    Q_OBJECT
    Q_PROPERTY(QUrl url READ url WRITE setUrl NOTIFY urlChanged)
    Q_PROPERTY(QString title READ title NOTIFY titleChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
    Q_PROPERTY(bool canGoBack READ canGoBack NOTIFY canGoBackChanged)
    Q_PROPERTY(bool canGoForward READ canGoForward NOTIFY canGoForwardChanged)
    Q_PROPERTY(bool frozen READ frozen WRITE setFrozen NOTIFY frozenChanged)
    Q_PROPERTY(bool inspectable READ inspectable WRITE setInspectable NOTIFY inspectableChanged)
    Q_PROPERTY(qreal nativeOpacity READ nativeOpacity WRITE setNativeOpacity NOTIFY nativeOpacityChanged)
    Q_PROPERTY(bool contentBlocking READ contentBlocking WRITE setContentBlocking NOTIFY contentBlockingChanged)
    Q_PROPERTY(QSize fixedViewport READ fixedViewport WRITE setFixedViewport NOTIFY fixedViewportChanged)
    Q_PROPERTY(qreal defaultZoom READ defaultZoom WRITE setDefaultZoom NOTIFY defaultZoomChanged)
    Q_PROPERTY(qreal cornerRadius READ cornerRadius WRITE setCornerRadius NOTIFY cornerRadiusChanged)
    Q_PROPERTY(QVariantList optionGripAreas READ optionGripAreas WRITE setOptionGripAreas NOTIFY optionGripAreasChanged)
    Q_PROPERTY(bool loginFieldShown READ loginFieldShown NOTIFY loginFieldShownChanged)
    Q_PROPERTY(QString loginFrameHost READ loginFrameHost NOTIFY loginFieldShownChanged)
    Q_PROPERTY(bool canFillPasswords READ canFillPasswords NOTIFY canFillPasswordsChanged)
    Q_PROPERTY(QString bookmarksPageUrl READ bookmarksPageUrl CONSTANT)
    Q_PROPERTY(bool bookmarksShown READ bookmarksShown NOTIFY urlChanged)
    Q_PROPERTY(QJSValue bookmarksHandler READ bookmarksHandler WRITE setBookmarksHandler NOTIFY bookmarksHandlerChanged)

public:
    explicit NativeWebView(QQuickItem *parent = nullptr);
    ~NativeWebView() override;

    /// The page's address. Setting it loads it; reading it gives the address
    /// the page is at, which changes as links are followed. A file:// page may
    /// read the files in its own folder.
    QUrl url() const { return m_url; }
    void setUrl(const QUrl &url);
    QString title() const { return m_title; }
    bool loading() const { return m_loading; }
    bool canGoBack() const { return m_canGoBack; }
    bool canGoForward() const { return m_canGoForward; }

    /// True: a picture of the page is drawn in the scene and the native view is
    /// hidden, a frame or two later (about 10-25 ms). False: the live page
    /// shows again at once.
    bool frozen() const { return m_frozen; }
    void setFrozen(bool on);
    /// While frozen: QML draws over all of the item from the next frame on,
    /// so no picture is needed under it meanwhile, and the native view is
    /// hidden now, not once the picture is in the scene. The picture still
    /// comes, and stands in from then on, as while a dialog waits.
    Q_INVOKABLE void hideUnderCover();

    /// The trackpad's pinch, and its two-finger double tap (smart zoom),
    /// magnify the page as in Safari: WebKit's own magnification, over the
    /// page zoom (defaultZoom), which it leaves as it is. This puts it back
    /// to none, as Safari's View > Actual Size does (with the page zoom:
    /// SplitPane's browserComponent actualSize).
    Q_INVOKABLE void resetMagnification();

    /// Whether Safari's Web Inspector can attach to the page. On by default.
    bool inspectable() const;
    void setInspectable(bool on);

    /// Dims the page, from 0 (transparent) to 1 (opaque, the default). The
    /// frozen picture is drawn at the same opacity, so freezing does not
    /// change how the page looks.
    qreal nativeOpacity() const { return m_nativeOpacity; }
    void setNativeOpacity(qreal opacity);

    /// Whether loads from the ad and tracker hosts listed in
    /// :/browser-blocklist.txt are blocked. On by default. The list is
    /// compiled once for all pages, in the background: a page asked for
    /// before that finishes is loaded once it has. Changed while a page shows,
    /// the page reloads, so that what it shows follows the switch.
    bool contentBlocking() const { return m_contentBlocking; }
    void setContentBlocking(bool on);

    /// The fixed size in CSS pixels runAction's VIEWPORT gave the page, or an
    /// invalid QSize while the page follows the item. Setting it does what
    /// VIEWPORT does, at once and with no answer, so that a pane put back
    /// keeps the size an AI tool chose: a size with both sides from
    /// BROWSER_VIEWPORT_MIN_SIDE to BROWSER_VIEWPORT_MAX_SIDE fixes the
    /// viewport, one with both sides negative (QSize()) makes the page follow
    /// the item again, and anything else is ignored.
    QSize fixedViewport() const { return m_viewport; }
    void setFixedViewport(const QSize &size);

    /// The page's zoom while it follows the item (Settings > Web > Page
    /// Zoom, or the pane's own from Zoom In and Zoom Out), 0.5 to 3. A fixed
    /// viewport (fixedViewport) sets its own zoom,
    /// which puts the page at the size in CSS pixels an AI tool asked for, and
    /// this one then waits until the page follows the item again.
    qreal defaultZoom() const { return m_defaultZoom; }
    void setDefaultZoom(qreal zoom);

    /// The radius of the page's corners in the item's pixels, 0 (square, the
    /// default) or more: the page is cut to it, and so is the frozen picture
    /// taken while it is set. Screenshots of the page keep their corners.
    qreal cornerRadius() const { return m_cornerRadius; }
    void setCornerRadius(qreal radius);

    /// Where, in the item, what Option alone does is the scene's, not the
    /// page's (SplitPane's edgeGrip, which moves the pane's edges): each a
    /// map of a "rect", the "pane" where the pane is drawn and "dragAxes"
    /// (optiongrip.h). There, while Option alone is held and no button is,
    /// the page shows the resize cursor for the edge nearest, and a left press
    /// with Option alone goes to the scene, its drags and release with it,
    /// leaving the keyboard where it is. The page decides from the pointer
    /// and the keys as they are, not from Qt's hover, which a native view
    /// over the window need not get. Right and other buttons, scrolls and
    /// gestures stay the page's, as everything is without Option, and
    /// everywhere while this is empty (the default).
    QVariantList optionGripAreas() const { return m_optionGripAreas; }
    void setOptionGripAreas(const QVariantList &areas);

    /// Whether the page shows a field to sign in with: a password field, or
    /// one whose autocomplete names a user name or a password, shown and open
    /// to typing, in the main frame or in any frame of an http or https
    /// address, unless that frame is hidden, as far as that can be told.
    /// Follows the page as it changes, within about a second, and is false
    /// again as another page opens.
    bool loginFieldShown() const { return m_loginFieldShown; }

    /// The host of the frame whose field fillPasswords() would fill, as WebKit
    /// names it, when that is not the host the page's address names: where a
    /// password would go that the address does not tell, as the frame may be
    /// another site's, so the person is to be told. Empty when the field is the
    /// main frame's own or of the page's host, and when there is none.
    QString loginFrameHost() const { return m_loginFrameHost; }

    /// Whether fillPasswords() can offer anything: the menu bar has the Edit >
    /// AutoFill > Passwords… item AppKit adds to it. Looked for again each
    /// time the page tells its login fields, and as another page opens.
    bool canFillPasswords() const { return m_canFillPasswords; }

    /// Offers the person's saved passwords for the page, as Edit > AutoFill >
    /// Passwords… does: the page takes the keyboard and its first login field
    /// the focus (the user name's while it is empty, else the password's), the
    /// main frame's or, when that shows none, a frame's (loginFrameHost), then
    /// that item is performed, once WebKit has made the field the
    /// window's text input (given up after two seconds). Does nothing when the
    /// item is in no window or the menu bar has no such item; when the page
    /// shows no such field, the page only takes the keyboard.
    Q_INVOKABLE void fillPasswords();

    /// The bookmarks manager's address, crtplus://bookmarks/. Set as `url`,
    /// the page shows the bookmarks, to open, edit, move, arrange in folders
    /// and delete. It is served at that address alone, and only as the
    /// page itself, never in a frame; no page can go to it (see the class).
    QString bookmarksPageUrl() const;
    /// Whether `url` is the bookmarks manager's. From then until another page
    /// has taken the manager's place, runAction refuses every action but
    /// NAVIGATE, and answers one under way as the manager came up as refused
    /// too: the bookmarks are the person's alone.
    bool bookmarksShown() const { return m_bookmarksShown; }
    /// Carries out the bookmarks manager's requests: called with one, it
    /// returns the answer, which goes back to the manager as it is. A request
    /// reaches it only from the manager's own script, in the main frame of
    /// this page while it shows the manager, and only as {op} and that op's
    /// members, each a string of at most 4096 characters (an id, parentId or
    /// folderId not empty), index a whole number from 0 to 1000000:
    ///   load
    ///   close
    ///   open          {id}
    ///   edit          {id, title, url}
    ///   delete        {id}
    ///   addFolder     {parentId, name}
    ///   renameFolder  {id, name}
    ///   move          {id, folderId, index?}
    /// and, carried out here rather than by the handler, pointer {dx, dy}:
    /// whole numbers of CSS pixels, at most 4000 either way, to move the
    /// pointer by while it is over the page (movePointerBy).
    /// The manager expects {tree: the root folder, as
    /// BrowsingStore.bookmarkTree() gives it, error: "" or why it was not
    /// done, dark: whether to show itself dark, rootName: the name it shows
    /// for the root folder, nameMax and urlMax: the most characters its
    /// fields take for a title or folder name, and for an address}. A
    /// request it throws on, or answers with no object, is answered as
    /// failed.
    QJSValue bookmarksHandler() const { return m_bookmarksHandler; }
    void setBookmarksHandler(const QJSValue &handler);
    /// Tells the bookmarks manager, when the page shows it, that the
    /// bookmarks have changed, so that it asks for them again. Not needed for
    /// a change it asked for itself: its answer has them.
    Q_INVOKABLE void refreshBookmarks();

    Q_INVOKABLE void goBack();
    Q_INVOKABLE void goForward();
    Q_INVOKABLE void reload();
    Q_INVOKABLE void stop();

    /// Runs `script` in the page, then calls `callback(result, error)` with
    /// the value of its last expression, or with an empty result and the
    /// error's message. Errors thrown by the script come back here; the page's
    /// own error listeners see them only as "Script error.".
    Q_INVOKABLE void runJavaScript(const QString &script, const QJSValue &callback = QJSValue());

    /// Runs `functionBody` as the body of an async function whose parameters
    /// are the keys of `arguments` (an object, or null for none), then calls
    /// `callback(result, error)`. The body can `return` a value or a promise,
    /// which is awaited.
    Q_INVOKABLE void callAsyncJavaScript(const QString &functionBody, const QVariant &arguments = QVariant(),
                                         const QJSValue &callback = QJSValue());

    /// Writes a PNG of the visible part of the page, at the screen's pixel
    /// density, to `path`. Then calls `callback(ok, error, widthPixels,
    /// heightPixels, bytes)`.
    Q_INVOKABLE void snapshot(const QString &path, const QJSValue &callback = QJSValue());

    /// The console messages, page errors and failed network requests since
    /// the last call, oldest first, as a list of {level, text, time}. Calling
    /// it clears them. `level` is one of log, info, warn, error and debug;
    /// uncaught errors and unhandled promise rejections are errors. A request
    /// that failed or was answered with a status of 400 or more has level
    /// "network", a one-line text, and as known: method, url, status or error,
    /// and type (document, iframe, fetch, xmlhttprequest, or the element that
    /// asked for it, such as script, img or link). Only the newest 1000 are
    /// kept between calls.
    Q_INVOKABLE QVariantList consoleMessages();

    /// Gives the keyboard back to Qt now, if the page has it. The page gets it
    /// again when it is clicked or this item gains active focus anew.
    Q_INVOKABLE void releaseKeyboard();

    /// An AI tool uses the page: until 30 seconds after, it runs on though out
    /// of view, and its script does not take the keyboard unless the person
    /// clicks or types in it. runAction calls it as an action begins, whose end
    /// starts the 30 seconds again; the pane calls it as it opens a page for an
    /// AI tool.
    Q_INVOKABLE void noteUse();

    /// Does one of the page actions an AI tool asks for: `action` is a
    /// BrowserAction from shared/local_protocol.h (NAVIGATE, READ, CLICK, TYPE,
    /// PRESS, WAIT, EVAL, CONSOLE, SCREENSHOT, SCROLL, VIEWPORT, SELECT,
    /// DIALOG, UPLOAD or SAVE) and `args` the members that action takes; other
    /// members are ignored.
    /// Takes at most `timeoutMs`, from 1 to BROWSER_MAX_TIMEOUT_MS (0 or less
    /// means BROWSER_DEFAULT_TIMEOUT_MS, more means the maximum).
    ///
    /// Then calls `callback(status, result)` exactly once, from the event loop
    /// and never from within this call. `status` is a BrowserStatus; `result`
    /// is the action's result object on BROWSER_OK, else {error: "<why>"}.
    /// BROWSER_REFUSED: an action this item does not do, or args it does not
    /// take (an invalid CSS selector, or a NAVIGATE address that is not http,
    /// https, file, data or about, among them), or any but NAVIGATE where the
    /// bookmarks manager is shown (bookmarksShown). BROWSER_FAILED: the page did
    /// not do it, as when no element matches or a script threw. BROWSER_TIMEOUT:
    /// not done in time; the page may still do it later, but the callback is
    /// not called again. BROWSER_NO_PANE: the item was destroyed first; that
    /// answer comes only while the QML engine lives.
    ///
    /// The page-side actions (READ, CLICK, TYPE, PRESS, SCROLL, SELECT, WAIT's selector
    /// and text) act on the main frame, from a script world of their own, so
    /// the page's scripts can neither see nor change the code that does them.
    /// EVAL runs in the page's own world. WAIT given more than one of selector,
    /// text and load waits for all of them. SCROLL moves the page at once,
    /// whatever its own CSS scroll-behavior, and answers once scrollY has held
    /// for a frame; given a selector, it then has the page's address name that
    /// place by its fragment, unless the page keeps something of its own there
    /// (nameInAddress, in the page script). READ given a selector reads the
    /// element CLICK would take (the first shown match, else the first) and the
    /// controls within it, and given html its outerHTML, or the page's, in place
    /// of the text, cut at max_chars all the same. VIEWPORT gives the page a fixed size in CSS
    /// pixels, which the item keeps through navigations and its own resizes
    /// until a reset or its end: the native view is that size, centred in the
    /// item, or scaled down with pageZoom to fit it, so devicePixelRatio is
    /// scaled with it. It answers the page's innerWidth and innerHeight once
    /// they show the change, or after a second whatever they are. SELECT sets
    /// the options through HTMLOptionElement's own setter and answers what is
    /// selected once the page's input and change handlers have run. SCREENSHOT
    /// is in CSS pixels at the screen's density, whatever the scale. While a
    /// JavaScript dialog waits, every action but DIALOG and CONSOLE is
    /// answered BROWSER_FAILED with the dialog named, at once, and so is each
    /// one under way when the dialog opened. UPLOAD reads the files off the
    /// main thread, and only reads them. SAVE writes off it too, beside the
    /// path, and moves the file there only if the callback then gets
    /// BROWSER_OK; it leaves the page's and the person's own downloads as they
    /// are. Who may do what is the caller's to check.
    Q_INVOKABLE void runAction(int action, const QVariantMap &args, int timeoutMs, const QJSValue &callback);

    // Called by the web view's Objective-C delegate.
    // How a load ended: done, failed, stopped or replaced by a newer load
    // (Cancelled), or WebKit declined to show what the address sent (NotShown).
    enum class NavigationEnd { Finished, Failed, Cancelled, NotShown };
    void nativeStateChanged();
    void nativeConsoleMessage(const QString &level, const QString &text);
    // A request that failed, or was answered with `status` 400 or more. Empty
    // strings and a 0 status are what is not known.
    void nativeNetworkFailure(const QString &method, const QString &url, int status, const QString &error,
                              const QString &type);
    void nativeLoadFailed(const QUrl &url, const QString &error);
    // A load of the main frame began, and one ended: NAVIGATE waits for them.
    void nativeNavigationStarted(WKNavigation *navigation);
    void nativeNavigationEnded(WKNavigation *navigation, NavigationEnd end, const QString &error);
    void nativeBecameFirstResponder();
    // The page's view, or that of a window it opened, became the window's
    // first responder, or is about to be it no more.
    void nativeFirstResponder(bool is);
    // A JavaScript dialog the page opened, and a file chooser it asked for,
    // each holding WebKit's completion handler (defined in the .mm). These
    // take it over: it is called exactly once, at the latest as the item goes.
    struct PageDialog;
    struct FileChooser;
    void nativeDialogOpened(PageDialog *dialog);
    void nativeFileChooserOpened(FileChooser *chooser);
    // Whether a file chooser the page, or a window it opened, asks for now
    // is an AI tool's doing, which is answered with nothing chosen; its
    // actions are told so.
    bool nativeFileChooserByAi();
    // Whether the address a frame of the page, or of a window it opened, goes
    // to is another app's to open; it opens only as the person lets it.
    bool nativeAppAsked(WKNavigationAction *action);
    // A click or key the person gave the page itself, or a window it opened.
    void nativePersonInput();
    /// Whether a click that brings its window forward is the page's too, as it
    /// is not in Safari.
    virtual bool takesFirstClick() const { return false; }
    /// A key pressed in the page: true once it went elsewhere, not to the page.
    virtual bool takesKey(NSEvent *) { return false; }
    // Whether a frame of the page shows a login field, as its script reports
    // it; and none does, as a new page replaces it. Each call also looks for
    // the AutoFill item again (canFillPasswords).
    void nativeLoginField(WKFrameInfo *frame, bool shown);
    void nativeForgetLoginFields();
    // A new page took the place of the one shown.
    void nativePageCommitted();
    // A window was minimized or restored, or became covered or uncovered.
    void nativeWindowChanged();
    // The page sent a request, was answered, or was done with it.
    void nativeLoadSent(NSObject *load, NSURLRequest *request);
    void nativeLoadAnswered(NSObject *load, NSURLResponse *response);
    void nativeLoadEnded(NSObject *load);
    // Whether a navigation of the page to `url`, of the scheme of the app's
    // own pages, of `navigationType` (a WKNavigationType), may go ahead: only
    // as the one the item has just started itself (willNavigate), or from one
    // place in the help to another.
    bool nativeMayShowAppPage(NSURL *url, long navigationType);
    // A request of the bookmarks manager's script, its sender checked: the
    // answer to send back, or, with `error` set, none.
    QVariant nativeBookmarksRequest(const QVariant &body, QString *error);
    void movePointerBy(double dx, double dy);
    // A window the page, or a window it opened, opens (CRTWebPopup): its web
    // view, made from `configuration` as WebKit requires, shown over the pane
    // and placed, hidden and pictured with the page; nil once the item is
    // going. The item keeps it until it closes (nativePopupClosed), and
    // closes it as it goes.
    WKWebView *nativeOpenPopup(WKWebViewConfiguration *configuration, WKWindowFeatures *features);
    void nativePopupClosed(CRTWebPopup *popup);

signals:
    void urlChanged();
    void titleChanged();
    void loadingChanged();
    void canGoBackChanged();
    void canGoForwardChanged();
    void frozenChanged();
    void inspectableChanged();
    void contentBlockingChanged();
    void nativeOpacityChanged();
    void fixedViewportChanged();
    void defaultZoomChanged();
    void cornerRadiusChanged();
    void optionGripAreasChanged();
    void loginFieldShownChanged();
    void canFillPasswordsChanged();
    void bookmarksHandlerChanged();
    /// A page could not be loaded, as when its address cannot be reached. The
    /// view keeps showing what it showed before. Not emitted when a load is
    /// ended on purpose: by stop(), by a newer load replacing it, or by WebKit
    /// declining to show what the address sent (it reports that as the load
    /// being interrupted, not as an error the person can act on).
    void loadFailed(const QUrl &url, const QString &error);
    /// The page took the keyboard, as when the person clicks in it. A click in
    /// the page goes to the page alone and never reaches Qt, so this is the
    /// pane's only way to learn it should become the focused pane. Emitted
    /// from the event loop just after the change, not during it. Not emitted
    /// when the page takes the keyboard because this item gained active focus.
    void pageFocused();

protected:
    /// For an item that shows one page of the app's own (DashboardView), made
    /// with `config`: nothing that serves a browser pane's page is added to
    /// it, no console, block list or bookmarks, and it keeps its page while
    /// away. The derived class sets the view's delegates, loads the page and
    /// ends both before this goes.
    NativeWebView(WKWebViewConfiguration *config, QQuickItem *parent);
    WKWebView *webView() const;
    /// In front of the person: laid out in a window that is neither hidden,
    /// minimized nor covered.
    bool pageShown() const;
    /// pageShown() may have changed. Called for a page of the app's own alone.
    virtual void ownPageActivity() {}

    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;
    void updatePolish() override;
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *) override;

private:
    // The test harness reads the native view's state through this.
    friend class NativeWebViewTestAccess;

    struct ConsoleEntry {
        QString level;
        QString text;
        QDateTime time;
        // Level "network" alone; empty or 0 when not known.
        QString method;
        QString url;
        int status = 0;
        QString error;
        QString type;
    };
    // Keeps `entry`, timed now, for consoleMessages(), dropping the oldest
    // past the most kept.
    void addConsoleEntry(ConsoleEntry entry);

    void makeView(WKWebViewConfiguration *config);
    void attachToWindow(QQuickWindow *window);
    void reconnectAncestors();
    void scheduleSync();
    void syncNativeFrame();
    void hideBehindSnapshot();
    // The page shown, away, given up and loaded again (updateActivity).
    bool pageAway() const;
    void updateActivity();
    void setInUse(bool on);
    void updateLimit();
    void setLimited(bool on);
    void startLimitTimer();
    void checkLimit();
    double cpuUsed(qint64 *ms);
    bool runsFree(qint64 ms);
    void setTransfer(NSObject *load, bool on);
    void holdPage(bool on);
    void suspendMedia(bool on);
    bool mayDiscard() const;
    void discardPage();
    void releasePage(const QImage &picture);
    void restorePage();
    void endRestore();
    void endCover();
    void startParkedActions();
    bool pageCovered() const { return m_discardedState || m_restoreCover; }
    bool pageHasKeyboard() const;
    bool viewHasKeyboard() const;
    void keepFromKeyboard(bool on);
    void guardKeyboard(bool held);
    void scheduleKeyboardSync();
    void syncKeyboard();
    void checkLoginFramesSoon();
    void checkLoginFrames();
    void loginFramesChecked();
    CRTLoginFrame *loginFrame() const;
    void updateLoginField();
    void fillPasswordsWhenReady(quint64 serial, qint64 deadlineMs);
    void deliver(const QJSValue &callback, const QVariantList &args);
    // Both return the load's navigation retained, for the caller to release.
    WKNavigation *startLoad(const QUrl &url);
    WKNavigation *load(const QUrl &url);
    void loadDeferredUrl();
    void applyContentBlocking();
    static void compileBlockList();
    static void blockListSettled();
    friend class BrowserData;

    // `scale`: below 1 when writePageSnapshot scaled the picture down to fit.
    using SnapshotDone = std::function<void(NativeWebView *self, bool ok, const QString &error,
                                            int width, int height, qint64 bytes, double scale)>;
    void writeSnapshot(const QString &path, const SnapshotDone &done);
    void writePageSnapshot(const QString &path, const QRectF &rect, const SnapshotDone &done);

    // runAction's work in progress, by action id.
    struct PendingAction;
    using PageAnswer = std::function<void(NativeWebView *self, const QJsonObject &answer)>;
    PendingAction *pendingAction(quint64 id) const;
    void finishAction(quint64 id, int status, const QJsonObject &result);
    void finishActionLater(quint64 id, int status, const QJsonObject &result);
    void actionTimedOut(quint64 id);
    void abandonActions();
    void startAction(quint64 id, int action, const QVariantMap &args);
    void startNavigate(quint64 id, const QVariantMap &args);
    void finishNavigate(quint64 id);
    void startPageAction(quint64 id, int action, const QVariantMap &args);
    void startWait(quint64 id, const QVariantMap &args);
    void startEval(quint64 id, const QVariantMap &args);
    void startConsole(quint64 id);
    void startScreenshot(quint64 id, const QVariantMap &args);
    void startViewport(quint64 id, const QVariantMap &args);
    void startDialog(quint64 id, const QVariantMap &args);
    void startUpload(quint64 id, const QVariantMap &args);
    struct UploadFile;
    void uploadFilesRead(quint64 id, const QString &selector, const QList<UploadFile> &files, const QString &error);
    bool sawBookmarks(const PendingAction &action) const;
    void startSave(quint64 id, const QVariantMap &args);
    void savePage(quint64 id, const QString &format);
    void saveElement(quint64 id, const QString &selector);
    void saveAddress(quint64 id, NSURL *url);
    struct SaveSource;
    void writeSave(quint64 id, const SaveSource &given);
    void saveWritten(quint64 id, SavedFile &saved, const std::string &problem, const SaveSource &source);
    void captureScreenshot(quint64 id, const QRectF &rect, bool page);
    // `blobs`: base64 text the page script reads as its `blobs` argument.
    void runPageHelper(quint64 id, const QJsonObject &request, bool tolerateScriptErrors, const PageAnswer &then,
                       const QList<QByteArray> &blobs = {});
    void pollActions();
    void updateActionTimer();

    void bookmarksMayShow();
    void runBookmarksScript();
    // The kinds of navigation the item starts itself, as WebKit tells them
    // apart (WKNavigationType): a load, a move in the history, a reload.
    enum class AppPageNavigation { None, Load, History, Reload };
    void willNavigate(AppPageNavigation kind, NSURL *to);
    bool helpCommitted() const;

    // The page's dialog and file chooser (nativeDialogOpened,
    // nativeFileChooserOpened).
    void showDialogSheet();
    void endDialogSheet();
    void answerDialog(bool accept, const QString *text, bool fromSheet);
    void dismissDialog();
    QJsonObject dialogInfo() const;
    QJsonObject dialogResult(bool underway) const;
    void failActionsForDialog(quint64 dialogSerial, const QList<quint64> &ids);
    void cancelFileChooser();
    bool aiGesture() const;
    // The question whether the page may open another app (nativeAppAsked).
    struct AppQuestion;
    void showAppQuestion();
    void cancelAppQuestion();

    std::map<quint64, std::unique_ptr<PendingAction>> m_actions;
    quint64 m_lastActionId = 0;   // ids are never reused, so a late answer finds nothing
    QTimer *m_actionTimer = nullptr;   // polls WAIT and NAVIGATE while one runs
    // When an AI tool's last action that runs the page's own code ended, and
    // when the person last clicked or typed in the page, or a window it
    // opened (ms, monotonic; -1: never), to tell whose doing a file chooser
    // or another app the page, or such a window, asks for is.
    qint64 m_lastAiGestureMs = -1;
    qint64 m_lastPersonInputMs = -1;
    // Whether the person has since an AI tool's last action began (noteUse).
    bool m_personActed = false;

    // The page's dialog and file chooser waiting for an answer, or null; owned.
    PageDialog *m_dialog = nullptr;
    FileChooser *m_fileChooser = nullptr;
    // The question whether the page may open another app, shown or waiting to
    // be, or null; owned. And whether the page may ask it: not once the person
    // has answered, until they click or type in the page or load another.
    AppQuestion *m_appQuestion = nullptr;
    bool m_mayAskForApp = true;
    // Numbers each dialog, so that work queued for one can tell it still waits.
    quint64 m_lastDialogSerial = 0;
    // Numbers each sheet shown, so that its completion handler can tell it was
    // ended in code and must answer nothing.
    quint64 m_lastSheetSerial = 0;
    // The page's dialogs since it last navigated, and whether the person asked
    // for its further ones to be answered as cancelled.
    int m_pageDialogs = 0;
    bool m_suppressDialogs = false;

    // Whether the page is one of the app's own (the protected constructor).
    const bool m_ownPage = false;
    CRTWebView *m_webView = nullptr;
    CRTWebViewBridge *m_bridge = nullptr;
    WKUserContentController *m_contentController = nullptr;
    // The windows the page and its windows opened that are open (CRTWebPopup),
    // retained, the newest last; nil until the first.
    NSMutableArray *m_popups = nullptr;
    QList<QMetaObject::Connection> m_ancestorConnections;
    QList<QMetaObject::Connection> m_windowConnections;
    // Set first thing in the destructor, so nothing WebKit reports while the
    // view is being taken down reaches QML. A call still pending then is
    // answered later, once the item is gone, and its block drops the answer.
    bool m_tearingDown = false;
    // Set while this item gives the page the keyboard itself, so that change
    // does not emit pageFocused (the pane already knows).
    bool m_takingKeyboard = false;
    // Set while this item takes the keyboard from the page itself
    // (releaseKeyboard), which then does not get it back.
    bool m_releasingKeyboard = false;
    // Frozen: the view that had the keyboard, the page's or that of a window it
    // opened, to get it back after. Only compared, as the view may be gone.
    const void *m_hadKeyboard = nullptr;
    bool m_keyboardSyncPending = false;

    // Cached so the notify signals fire only on change.
    QUrl m_url;
    QString m_title;
    bool m_loading = false;
    bool m_canGoBack = false;
    bool m_canGoForward = false;
    bool m_loginFieldShown = false;
    QString m_loginFrameHost;
    bool m_canFillPasswords = false;
    // Whether the main frame shows a login field, and the other frames that
    // said they do (CRTLoginFrame), retained, the first to say so first; nil
    // until one has. MaxLoginFrames at most.
    bool m_mainLoginShown = false;
    NSMutableArray *m_loginFrames = nullptr;
    // Whether a check of those frames is due or runs, and another is to follow
    // it. The serial tells what a check of a page now gone finds.
    quint64 m_loginCheckSerial = 0;
    bool m_loginCheckUnderway = false;
    bool m_loginCheckAgain = false;
    // Numbers each fillPasswords(), so that only the newest one fills.
    quint64 m_lastFillSerial = 0;

    // Whether `url` is the bookmarks manager's (bookmarksShown); whether the
    // page shown may be the manager, which it is from when `url` names it
    // until another page has taken its place, `url` naming that page while
    // it loads; and how many times that has begun, so that an action under
    // way as it did is refused.
    bool m_bookmarksShown = false;
    bool m_bookmarksMayShow = false;
    quint64 m_bookmarksVisits = 0;
    // The navigation to one of the app's own pages the item has just started,
    // if it has (willNavigate), of that kind and to that address, without its
    // #fragment: the one such navigation let go ahead (nativeMayShowAppPage),
    // once.
    AppPageNavigation m_appPageNavigation = AppPageNavigation::None;
    QString m_appPageAddress;
    QJSValue m_bookmarksHandler;
    // Set while the handler runs: the answer carries the bookmarks, so the
    // change it makes need not be told (refreshBookmarks).
    bool m_answeringBookmarks = false;

    qreal m_nativeOpacity = 1.0;

    bool m_contentBlocking = true;
    bool m_blockListAdded = false;
    // Asked for while blocking waits for the list (setUrl).
    QUrl m_deferredUrl;
    QList<ConsoleEntry> m_console;

    bool m_frozen = false;
    // The page's size the last time it was shown, which it keeps while
    // hidden (syncNativeFrame).
    QSizeF m_shownSize;
    // VIEWPORT's size in CSS pixels; empty while the page follows the item.
    QSize m_viewport;
    qreal m_defaultZoom = 1.0;
    qreal m_cornerRadius = 0.0;
    QVariantList m_optionGripAreas;
    // Made with the private data store (BrowserData::privateBrowsing).
    bool m_private = false;
    // Where the native view is in the item, which the frozen picture covers:
    // all of it, unless m_viewport centres a smaller view.
    QRectF m_pageRect;
    QImage m_snapshot;            // read in updatePaintNode, with the GUI thread blocked
    bool m_snapshotDirty = false;
    // The windows the page opened, frozen with it: one picture of the item's
    // size over the page's; null when it opened none. Read as m_snapshot is.
    QImage m_popupsPicture;
    bool m_popupsPictureDirty = false;
    quint64 m_freezeGeneration = 0;
    // The freeze generation of the snapshot in the scene: written in
    // updatePaintNode and read in frameSwapped, both on the render thread.
    // Shared, so a frameSwapped that runs after the item is gone never reads it.
    std::shared_ptr<std::atomic<quint64>> m_renderedGeneration = std::make_shared<std::atomic<quint64>>(0);

    // Whether the item is laid out in its window's view, as syncNativeFrame
    // last found it; whether the page's media is suspended, and whether
    // WebKit said it played as it was (suspendMedia).
    bool m_laidOut = false;
    bool m_mediaSuspended = false;
    bool m_mediaWasPlaying = false;
    // Whether WebKit lets the app say which page out of view runs; whether the
    // page is out of view, as updateLimit last found it, its window covered or
    // it away; whether it is limited; how many checks in a row found it busy;
    // the timer of the next (updateLimit).
    bool m_canLimit = false;
    bool m_hidden = false;
    bool m_limited = false;
    int m_busyChecks = 0;
    QTimer *m_limitTimer = nullptr;
    // The page's process as cpuUsed last asked, the CPU time it had used, and
    // when that was.
    int m_cpuPid = 0;
    double m_cpuSeconds = -1;
    qint64 m_cpuMs = 0;
    // What the page sends or fetches now, by WebKit's number for it, and when
    // each began; until when they are counted, and how long any was under way
    // since runsFree last asked.
    QHash<quint64, qint64> m_transfers;
    qint64 m_transferSinceMs = 0;
    qint64 m_transferMs = 0;
    // Whether an AI tool uses the page, and the timer that ends it (noteUse).
    bool m_inUse = false;
    QTimer *m_useTimer = nullptr;
    // Whether the page is held, and which hold it is, so that an older one's
    // end finds a newer one (holdPage).
    bool m_held = false;
    quint64 m_holdSerial = 0;
    // Runs while the page is away, to give it up (discardPage).
    QTimer *m_discardTimer = nullptr;
    // A page given up: its WebKit interaction state, retained, until it loads
    // again (restorePage).
    NSObject *m_discardedState = nullptr;
    // Loading again: the actions waiting for it run once the load ends
    // (endRestore), and the picture stands in for the page until then, or
    // RestoreCoverMs. Numbered, so that a late cover timer finds a newer one.
    bool m_restoring = false;
    bool m_restoreCover = false;
    quint64 m_restoreSerial = 0;
};

/// The browsing data browser panes keep: cookies, so sites stay signed in,
/// caches and site storage. WebKit keeps it on disk for all pages and across
/// launches; private pages keep theirs in memory alone. QML reaches it as
/// `browserData`.
class BrowserData : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool privateBrowsing READ privateBrowsing WRITE setPrivateBrowsing NOTIFY privateBrowsingChanged)
public:
    explicit BrowserData(QObject *parent = nullptr) : QObject(parent) {}

    /// Removes all of it, the private pages' too, signing every site out,
    /// then reloads the pages shown and calls `callback()`.
    Q_INVOKABLE void clear(const QJSValue &callback = QJSValue());

    /// Whether the pages made from now on are private: they share one data
    /// store kept in memory, never on disk, which goes once the last private
    /// page has closed, and with the app. A page keeps the store it was made
    /// with: set it before making one.
    bool privateBrowsing() const;
    void setPrivateBrowsing(bool on);

signals:
    void privateBrowsingChanged();
};

/// Cuts a view off from its owner, which gives it up. Its page runs on for as
/// long as anything else holds the view, and WebKit, with no delegate to ask,
/// opens the app of an address the page goes to by itself (measured): so it
/// keeps one that refuses. Used by FilePaneView too.
void retireView(WKWebView *view);

/// A file of the app's resources; empty when it is not there. Used by
/// DashboardView too.
QByteArray resourceBytes(const QString &path);

#endif // NATIVEWEBVIEW_H
