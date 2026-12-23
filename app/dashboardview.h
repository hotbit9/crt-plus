// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef DASHBOARDVIEW_H
#define DASHBOARDVIEW_H

#include "nativewebview.h"

#include <QSet>
#include <QVariantList>
#include <QVariantMap>

Q_FORWARD_DECLARE_OBJC_CLASS(CRTDashboardDelegate);
Q_FORWARD_DECLARE_OBJC_CLASS(WKNavigationAction);
Q_FORWARD_DECLARE_OBJC_CLASS(WKScriptMessage);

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
/// The page asks for a few things (asked), each checked here against the model
/// it was last given: another view, the details of a pane, to go to a pane, and
/// to send a line to a terminal pane of it.
class DashboardView : public NativeWebView
{
    Q_OBJECT
    /// What the Dashboard shows: { tabs, nodes, ... } as Dashboard.qml builds
    /// it. The page is told once an event loop turn at most, and only when it
    /// has changed.
    Q_PROPERTY(QVariantMap model READ model WRITE setModel NOTIFY modelChanged)
    /// Whether the page is in front of the person: in a window that is neither
    /// hidden, minimized nor covered. While it is not, the app tells it nothing
    /// new and it moves nothing.
    Q_PROPERTY(bool shown READ shown NOTIFY shownChanged)
    /// Whether the page is there, its script run: not as it first loads, nor
    /// as it loads again after its process ended.
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)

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
    // The person chose Go to This Pane in the page's menu (showMenu).
    void nativeGo(const QString &paneId);

signals:
    void modelChanged();
    void shownChanged();
    void readyChanged();
    /// The page is there, its script run: at first, and each time it is
    /// loaded again after its process ended. It has the model and knows
    /// nothing else: what it is to show is told anew.
    void pageLoaded();
    /// The page asks for something, checked against the model: { do: "view",
    /// view } with a tab's id or "all"; { do: "pick", id } and { do: "unpick" }
    /// as it opens and closes a pane's details; { do: "go", id } to go to that
    /// pane, also as its menu's Go to This Pane is chosen; { do: "send", id,
    /// text } for a terminal pane, once the person sent the line.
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
    void showMenu(const QString &paneId, bool editable, bool selected, qreal x, qreal y);

    CRTDashboardDelegate *m_delegate = nullptr;
    QVariantMap m_model;
    // Messages for the page, the oldest first, sent after the model.
    QVariantList m_queue;
    // The model the page was last given, the ids in it: of panes, of the ones
    // that run a session, and of tabs.
    QByteArray m_told;
    QSet<QString> m_ids;
    QSet<QString> m_sessionIds;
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
};

#endif // DASHBOARDVIEW_H
