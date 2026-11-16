// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef NATIVEWEBVIEW_H
#define NATIVEWEBVIEW_H

#include <QDateTime>
#include <QImage>
#include <QJSValue>
#include <QList>
#include <QQuickItem>
#include <QUrl>
#include <QVariant>

#include <atomic>
#include <memory>

Q_FORWARD_DECLARE_OBJC_CLASS(CRTWebView);
Q_FORWARD_DECLARE_OBJC_CLASS(CRTWebViewBridge);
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
/// Keyboard: the page keeps the keyboard only while this item has QML active
/// focus. When active focus moves to another item, typing goes back to Qt;
/// when this item gains active focus, typing goes to the page. A click in the
/// page gives it the keyboard at once and emits `pageFocused`; the pane should
/// answer with forceActiveFocus() on this item.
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

    /// The console messages and page errors since the last call, oldest first,
    /// as a list of {level, text, time}. Calling it clears them. `level` is one
    /// of log, info, warn, error and debug; uncaught errors and unhandled
    /// promise rejections are errors. Only the newest 1000 are kept between
    /// calls.
    Q_INVOKABLE QVariantList consoleMessages();

    /// Gives the keyboard back to Qt now, if the page has it. The page gets it
    /// again when it is clicked or this item gains active focus anew.
    Q_INVOKABLE void releaseKeyboard();

    // Called by the web view's Objective-C delegate.
    void nativeStateChanged();
    void nativeConsoleMessage(const QString &level, const QString &text);
    void nativeLoadFailed(const QUrl &url, const QString &error);
    void nativeBecameFirstResponder();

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
    };

    void attachToWindow(QQuickWindow *window);
    void reconnectAncestors();
    void scheduleSync();
    void syncNativeFrame();
    void hideBehindSnapshot();
    bool pageHasKeyboard() const;
    void scheduleKeyboardSync();
    void syncKeyboard();
    void deliver(const QJSValue &callback, const QVariantList &args);
    void load(const QUrl &url);
    void applyContentBlocking();
    static void compileBlockList();
    static void blockListSettled();
    friend class BrowserData;

    CRTWebView *m_webView = nullptr;
    CRTWebViewBridge *m_bridge = nullptr;
    WKUserContentController *m_contentController = nullptr;
    QList<QMetaObject::Connection> m_ancestorConnections;
    QList<QMetaObject::Connection> m_windowConnections;
    // Set first thing in the destructor, so nothing WebKit reports while the
    // view is being taken down reaches QML. A call still pending then is
    // answered later, once the item is gone, and its block drops the answer.
    bool m_tearingDown = false;
    // Set while this item gives the page the keyboard itself, so that change
    // does not emit pageFocused (the pane already knows).
    bool m_takingKeyboard = false;
    bool m_keyboardSyncPending = false;

    // Cached so the notify signals fire only on change.
    QUrl m_url;
    QString m_title;
    bool m_loading = false;
    bool m_canGoBack = false;
    bool m_canGoForward = false;

    qreal m_nativeOpacity = 1.0;

    bool m_contentBlocking = true;
    bool m_blockListAdded = false;
    // Asked for while blocking waits for the list (setUrl).
    QUrl m_deferredUrl;
    QList<ConsoleEntry> m_console;

    bool m_frozen = false;
    QImage m_snapshot;            // read in updatePaintNode, with the GUI thread blocked
    bool m_snapshotDirty = false;
    quint64 m_freezeGeneration = 0;
    // The freeze generation of the snapshot in the scene: written in
    // updatePaintNode and read in frameSwapped, both on the render thread.
    // Shared, so a frameSwapped that runs after the item is gone never reads it.
    std::shared_ptr<std::atomic<quint64>> m_renderedGeneration = std::make_shared<std::atomic<quint64>>(0);
};

/// The browsing data browser panes keep: cookies, so sites stay signed in,
/// caches and site storage. WebKit keeps it on disk for all pages and across
/// launches. QML reaches it as `browserData`.
class BrowserData : public QObject
{
    Q_OBJECT
public:
    explicit BrowserData(QObject *parent = nullptr) : QObject(parent) {}

    /// Removes all of it, signing every site out, then reloads the pages shown
    /// and calls `callback()`.
    Q_INVOKABLE void clear(const QJSValue &callback = QJSValue());
};

#endif // NATIVEWEBVIEW_H
