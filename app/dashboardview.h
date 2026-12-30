// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef DASHBOARDVIEW_H
#define DASHBOARDVIEW_H

#include "nativewebview.h"

#include <QJsonObject>
#include <QPointer>
#include <QSet>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QWindow>

Q_FORWARD_DECLARE_OBJC_CLASS(CRTDashboardDelegate);
Q_FORWARD_DECLARE_OBJC_CLASS(NSEvent);
Q_FORWARD_DECLARE_OBJC_CLASS(NSObject);
Q_FORWARD_DECLARE_OBJC_CLASS(WKNavigationAction);
Q_FORWARD_DECLARE_OBJC_CLASS(WKScriptMessage);
struct CGPoint;

/// The Dashboard: the app's own page (:/dashboard.html) over a window's tabs,
/// placed and frozen as a browser pane's page is (NativeWebView).
///
/// The page loads nothing, keeps nothing and goes nowhere: it is read from the
/// app's resources, its content policy allows no load, its data store is in
/// memory, and every navigation but the item's own load of it is refused. It
/// runs no script of its own. The app's (:/dashboard.js) runs in a script
/// world of its own and gets `model` and each message tell() is given as JSON
/// text, which it puts in the page as text alone: the names, titles, prompts
/// and answers in it come from AI tools, terminals and pages.
///
/// The page asks for a few things (asked), those about a pane or a tab checked
/// here against the model it was last given: another view, the details of a
/// pane, to go to a pane, and the window on one.
class DashboardView : public NativeWebView
{
    Q_OBJECT
    /// What the Dashboard shows: { tabs, nodes, ... } as Dashboard.qml builds
    /// it. The page is told once an event loop turn at most, and only when it
    /// has changed.
    Q_PROPERTY(QVariantMap model READ model WRITE setModel NOTIFY modelChanged)
    /// The sets of rules an Orchestrator can have, { id, name } each, for the
    /// menu of a card: ApplicationSettings.orchestratorRuleSets.
    Q_PROPERTY(QVariantList ruleSets MEMBER m_ruleSets NOTIFY ruleSetsChanged)
    /// Whether the page is in front of the person: in a window that is neither
    /// hidden, minimized nor covered. While it is not, the app tells it nothing
    /// new and it moves nothing.
    Q_PROPERTY(bool shown READ shown NOTIFY shownChanged)
    /// Whether the page is there, its script run: not as it first loads, nor
    /// as it loads again after its process ended.
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    /// The window that is to have what is typed over the page: none for the
    /// page itself.
    Q_PROPERTY(QWindow *typedInto MEMBER m_typedInto NOTIFY typedIntoChanged)

public:
    explicit DashboardView(QQuickItem *parent = nullptr);
    ~DashboardView() override;

    QVariantMap model() const { return m_model; }
    void setModel(const QVariantMap &model);
    bool shown() const { return m_shown; }
    bool ready() const { return m_ready; }

    /// Whether the Dashboard eases in and out (TerminalTabs): not with Reduce
    /// Motion (System Settings > Accessibility > Display), nor in a window the
    /// person cannot see.
    Q_INVOKABLE bool mayEase() const;

    /// Hand `message` to the page after the model, in order: a view to show, a
    /// pane's details, what went in and out of panes. None while the page is
    /// not there: pageLoaded() comes once it is.
    Q_INVOKABLE void tell(const QVariantMap &message);

    // Called by the page's delegate.
    // Whether the navigation is the item's own load of the page, which may go
    // ahead once.
    bool nativeMayLoad(WKNavigationAction *action);
    void nativePageLoaded();
    void nativePageGone();
    void nativeAsked(WKScriptMessage *message);
    // The person chose Go to This Pane, Orchestrator, now `on`, with the set of
    // rules `rules` when one was picked, Rename Pane…, Close Pane…, Close Tab… of or New Pane
    // in the tab `tabId`, or New Tab, in the page's menu (showMenu).
    void nativeGo(const QString &paneId);
    void nativeOrchestrator(const QString &paneId, bool on, const QString *rules = nullptr);
    void nativeRenamePane(const QString &paneId);
    void nativeClosePane(const QString &paneId);
    void nativeCloseTab(const QString &tabId);
    void nativeNewPane(const QString &tabId);
    void nativeNewTab();
    // The pointer moved over the page, or left it (null).
    void nativePointer(NSEvent *event);
    // A pinch's event anywhere in the app: whether it was over the page, which
    // zooms by it whatever has the keyboard.
    bool takesPinch(NSEvent *event);
    /// A card is picked by one click while the Dashboard's window on a pane has
    /// the keyboard. Its press not taken, WebKit makes a click of the release
    /// with the press before it, on what holds both: the background's.
    bool takesFirstClick() const override { return true; }
    /// What is typed over the page, with no field of its own to go into, goes
    /// to the window `typedInto`.
    bool takesKey(NSEvent *event) override;

signals:
    void modelChanged();
    void ruleSetsChanged();
    void shownChanged();
    void readyChanged();
    void typedIntoChanged();
    /// What was typed over the page is about to go to `typedInto`, which has
    /// the keyboard now and is to say what in it takes the keys.
    void typed();
    /// The page is there, its script run: at first, and each time it is
    /// loaded again after its process ended. It has the model and knows
    /// nothing else: what it is to show is told anew.
    void pageLoaded();
    /// The page asks for something, checked against the model: { do: "view",
    /// view } with a tab's id or "all"; { do: "pick", id } and { do: "unpick" }
    /// as it opens and closes a pane's details; { do: "go", id } to go to that
    /// pane, also as its menu's Go to This Pane is chosen; { do: "chat", id, x,
    /// y, w, h, right } to open the Dashboard's window on a pane beside its card,
    /// there in the page, whose free part ends at `right`; { do: "send", id,
    /// text, ai } for a terminal pane, once the person sent the line, `ai` when
    /// it is a prompt for the AI tool there; and, from the menu
    /// alone, { do: "orchestrator", id, on } to make that pane its tab's
    /// Orchestrator, or no longer, with `rules`, the id of one of `ruleSets`,
    /// when that was picked, { do: "close", id } to close that pane once the
    /// person has confirmed it, { do: "newPane", tab } for a pane in that
    /// tab, { do: "newTab" }, and { do: "finder", path } to show in Finder the
    /// file an AI tool uses, its card double-clicked.
    void asked(const QVariantMap &request);

protected:
    void ownPageActivity() override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;

private:
    void setReady(bool ready);
    void bringToFront();
    void loadPage();
    void reloadPage();
    void tellSoon();
    void flush();
    void send(const QByteArray &json);
    void giveTyped();
    void dropTyped();
    bool pageAt(CGPoint screen, QJsonObject *at) const;
    void showMenu(const QString &paneId, const QString &tabId, bool newTab, bool editable, bool selected, qreal x, qreal y);

    CRTDashboardDelegate *m_delegate = nullptr;
    NSObject *m_pinchMonitor = nullptr;   // retained
    QVariantMap m_model;
    QVariantList m_ruleSets;
    // Messages for the page, the oldest first, sent after the model.
    QVariantList m_queue;
    // The model the page was last given, the ids in it: of panes and of tabs.
    QByteArray m_told;
    QSet<QString> m_ids;
    // Of the panes that run a session, which a line may be sent to.
    QSet<QString> m_sessionIds;
    // Of the panes that are, or can be made, their tab's Orchestrator: whether
    // each is, and the id of its set of rules.
    struct Role { bool on; QString rules; };
    QHash<QString, Role> m_orchestrators;
    QSet<QString> m_tabIds;
    bool m_shown = false;
    // What the page was last told of `shown`: -1 for nothing yet.
    int m_shownTold = -1;
    // The item's own load is about to begin; the page is there, its script run.
    bool m_loading = false;
    bool m_ready = false;
    // The page's process has ended and the page is not loaded again yet; it has
    // been loaded again since the Dashboard was last shown.
    bool m_gone = false;
    bool m_reloaded = false;
    bool m_tellPending = false;
    // Whether the page was told where the pointer is (nativePointer).
    bool m_pointerTold = false;
    QPointer<QWindow> m_typedInto;
    // What was typed over the page and waits for that window to have the
    // keyboard (giveTyped).
    QList<NSEvent *> m_typed;   // retained
    QTimer m_typedWait;
    // Whether the keyboard is in a field of the page's, as it says.
    bool m_inField = false;
};

#endif // DASHBOARDVIEW_H
