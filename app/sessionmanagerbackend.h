/*******************************************************************************
* Copyright (c) 2026 "Alex Fabri"
* https://crtplus.fromhelloworld.com
* https://github.com/hotbit9
*
* This file is part of CRT Plus.
*
* CRT Plus is free software: you can redistribute it and/or modify
* it under the terms of the GNU General Public License as published by
* the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
* GNU General Public License for more details.
*
* You should have received a copy of the GNU General Public License
* along with this program.  If not, see <http://www.gnu.org/licenses/>.
*******************************************************************************/
#ifndef SESSIONMANAGERBACKEND_H
#define SESSIONMANAGERBACKEND_H

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class QWindow;

class SessionManagerBackend : public QObject {
    Q_OBJECT
    /// Every tab handed over to an AI tool now, as target session id -> the
    /// title of the tab it is handed to: the daemon's list, whole each time,
    /// and empty while no daemon is connected.
    Q_PROPERTY(QVariantMap handovers READ handovers NOTIFY handoversChanged)
    /// The same tabs, as target session id -> the session id of the AI tool
    /// each is handed to.
    Q_PROPERTY(QVariantMap handoverOwners READ handoverOwners NOTIFY handoversChanged)
    /// Whether the daemon granted CAP2_PANES on the last connection: tab ids in
    /// the session metadata, tab notes by tab id, panes opened for AI tools.
    /// Kept through a disconnect, so the notes do not switch models while the
    /// app reconnects.
    Q_PROPERTY(bool panesSupported READ panesSupported NOTIFY panesSupportedChanged)
    /// Whether the daemon granted CAP2_APP_NOTICE on the last connection: CRT
    /// Plus's own notices to a session's AI tool (sendCrtPlusNotice) and the
    /// turns hooks report (sessionTurn), which lending a simulated device from
    /// one AI tool to another needs. False with a daemon from before them.
    Q_PROPERTY(bool noticesSupported READ noticesSupported NOTIFY noticesSupportedChanged)
public:
    explicit SessionManagerBackend(QObject *parent = nullptr);

    QVariantMap handovers() const { return _handovers; }
    QVariantMap handoverOwners() const { return _handoverOwners; }
    bool panesSupported() const { return _panesSupported; }
    bool noticesSupported() const { return _noticesSupported; }

    /// Tab notes, kept by tab id. Usable while a daemon that granted
    /// CAP2_PANES and notes is connected.
    Q_INVOKABLE bool tabNotesAvailable() const;
    /// The last value the daemon sent for this tab's note, empty and 0 until
    /// one came.
    Q_INVOKABLE QString tabNoteText(const QString &tabId) const;
    Q_INVOKABLE uint tabNoteRevision(const QString &tabId) const;
    /// Whether tabNoteText() is the tab's note as the daemon has it: it has
    /// answered for that tab on this connection, and no adoption is under way
    /// for it. Also true when there is nothing to wait for: no connection
    /// with tab notes, or an id that cannot have one. An unknown note is not
    /// an empty one; tabNoteChanged() says when it becomes known.
    Q_INVOKABLE bool tabNoteKnown(const QString &tabId) const;
    /// Ask for the tab's note; tabNoteChanged() follows when it differs.
    Q_INVOKABLE void fetchTabNote(const QString &tabId);
    /// Replace the tab's note. `expectedRevision` is the revision the draft is
    /// based on. Returns the request id, answered by tabNoteAccepted() or
    /// tabNoteRejected(), or 0 when nothing was sent.
    Q_INVOKABLE uint writeTabNote(const QString &tabId, const QString &text, uint expectedRevision);
    /// Remove the tab's note record, for a tab closed for good.
    Q_INVOKABLE void deleteTabNote(const QString &tabId);
    /// Give the tab the note of the first of `sources` (session ids, in order
    /// of preference) that has one, unless the tab has a note record already
    /// (NOTE_OP_TAB_ADOPT). Kept until the daemon has done it: sent again on
    /// every connection until then, and waiting while the daemon has no tab
    /// notes. Sent paced, and tried again a few times on the same connection
    /// when the daemon is too busy for it; meanwhile a pane's note migration
    /// from one of its sources waits for it.
    Q_INVOKABLE void adoptTabNote(const QString &tabId, const QStringList &sources);
    /// The sources of an adoptTabNote() for this tab still waiting for the
    /// daemon, empty when none waits. Saved with the tab, so that the next
    /// launch sends it again should this run end before the daemon has done it.
    Q_INVOKABLE QStringList tabNoteAdoptionSources(const QString &tabId) const { return _adoptions.value(tabId); }

    /// The person's answer to a handoverAsked(). Nothing is sent for an ask
    /// that has ended, or that came before the daemon connection last changed.
    Q_INVOKABLE void answerHandover(uint askId, bool allow);
    /// Take the tab running `sessionId` back from the AI tool it is handed to.
    /// The handover list that follows says it is done.
    Q_INVOKABLE void takeBackTab(const QString &sessionId);

    Q_INVOKABLE void queryDaemonSessions();
    Q_INVOKABLE void destroyDaemonSession(const QString &uuid);
    Q_INVOKABLE void destroyOrphanSessions();
    Q_INVOKABLE void sendProfileList(const QVariantList &profiles, int version);

    /// The built-in auto-answer trigger phrases, as
    /// [{ id, text, enabled, setApart }, ...] for QML, the id's prefix naming
    /// the AI program each is for. Sourced from the detector's own tables
    /// (AutoAnswerDetector), NOT a second hand-maintained copy -- a phrase the
    /// matcher knows can therefore never be missing from settings, and the two
    /// can never drift. Used to seed the settings list on first run and to
    /// implement "Reset to defaults".
    Q_INVOKABLE QVariantList autoAnswerDefaultPhrases() const;

    /// Replace the live matcher's phrase set from the user's edited settings list
    /// ([{ id, text, enabled, setApart }, ...]). The matcher's variant table is a
    /// process-global static, so this is called ONCE per process -- at startup and
    /// on each edit -- never per session. `enabled` is deliberately NOT applied
    /// here: the matcher keeps knowing every phrase and each session filters by
    /// its own enabled set (KSession::setAutoAnswerEnabledPhrases).
    Q_INVOKABLE void setAutoAnswerPhrases(const QVariantList &phrases);
    /// Whether Claude Code's boxes for MCP tools are answered (Settings > AI), for
    /// the in-process matcher; process-global like the phrases.
    Q_INVOKABLE void setAutoAnswerMcp(bool on);
    /// Whether Claude Code's folder-trust question is answered "Yes, I trust this
    /// folder" in every tab (Settings > AI), for the in-process sessions;
    /// process-global like the MCP switch. Switching it on looks at every tab once.
    Q_INVOKABLE void setAutoAnswerClaudeTrust(bool on);

    /// Serialize the phrase list and push it to the daemon for relay to remote
    /// clients. Applies the SAME drop rules as setAutoAnswerPhrases (blank id or
    /// blank text), so the list a remote displays can never contain a phrase the
    /// local matcher does not actually know, and also leaves out a phrase whose
    /// id an earlier one has.
    Q_INVOKABLE void sendAutoAnswerPhrases(const QVariantList &phrases, int version);

    /// Share "ask before closing with a note" with every client. A no-op against
    /// a daemon without CAP_NOTE_PREFS.
    Q_INVOKABLE void sendNotePrefs(bool confirmNoteDeletion);

    /// What the person allows between tabs: AI tools answering questions in
    /// other tabs (typing into them), a tool being told that a message is
    /// waiting for it, CRT Plus answering a listed question by itself in a tab
    /// an AI tool opened, AI tools typing instructions into other tabs, and AI
    /// tools changing profiles and how panes look; and how long a tab an AI tool
    /// gave work stays quiet before that tool is told, in seconds (0: never). A
    /// no-op against a daemon without CAP_TAB_KEYS.
    Q_INVOKABLE void sendTabPrefs(bool aiMayAnswerPrompts, bool aiNudges, bool aiAnswerAutomatically,
                                  bool aiMaySendToTabs, bool aiMayCloseTabs, bool aiMayCloseAnyTab,
                                  bool aiAllowOutsideTools, bool aiMayChangeProfiles, int quietNoticeSeconds);

    /// The list of questions an AI tool may answer in another tab, as it ships:
    /// rows of {id, question, answer, enabled}. One-time answers come ticked,
    /// answers that are remembered unticked.
    Q_INVOKABLE QVariantList tabAnswerDefaultRules() const;
    /// Send the ticked rows of that list to the daemon, which hands them to the
    /// helper that does the answering. With `answerMcp` false every row carries
    /// TAB_RULE_NOT_MCP, so the daemon's answering by itself leaves MCP tools'
    /// boxes alone. A no-op against a daemon without CAP_TAB_RULES.
    Q_INVOKABLE void sendTabAnswerRules(const QVariantList &rules, bool answerMcp);
    /// Send that list whole, every row ticked or not with its id, for paired
    /// devices to show and to name a row by. A no-op against a daemon without
    /// CAP_TAB_RULES.
    Q_INVOKABLE void sendTabRuleList(const QVariantList &rules);

    /// Answer a tab an AI tool asked for. `status` is a TabOpenStatus, and
    /// `sessionId` is the new tab's daemon session, needed for TAB_OPEN_OK.
    /// Saying nothing is allowed: the daemon then tells the caller the outcome
    /// is unknown, which is the truth when the tab is open but has no session id
    /// yet.
    Q_INVOKABLE void answerTabOpen(uint requestId, int status, const QString &sessionId,
                                   const QString &tabId = QString());
    /// Answer a paneOpenRequested(): `sessionId` is the new pane's daemon
    /// session and `tabId` its tab's id, both needed for TAB_OPEN_OK. Saying
    /// nothing is allowed, as for a tab.
    Q_INVOKABLE void answerPaneOpen(uint requestId, int status, const QString &sessionId,
                                    const QString &tabId);
    /// Answer a paneArrangeRequested() with one of the statuses below. Every
    /// request is answered exactly once.
    Q_INVOKABLE void answerPaneArrange(uint requestId, int status);
    /// Answer a tabActionRequested() with one of tabActionStatuses() and its
    /// result, a JSON object: what the action gives on "ok", else {error}
    /// saying why. Every request is answered exactly once: false when nothing
    /// was sent.
    Q_INVOKABLE bool answerTabAction(uint requestId, int status, const QVariantMap &result);
    /// The TabAction, TAB_ACTION_FACT_* and TabActionStatus values of
    /// local_protocol.h, by name: renameTab and renamePane; ownsPane, ownsTab,
    /// ownPane and ownTab; ok, noSession, tabChanged, notYours, notAllowed,
    /// failed and refused (the statuses the app may send). And nameMax, the
    /// most bytes of a name (TAB_OPEN_MAX_TITLE), as "limits".
    Q_INVOKABLE QVariantMap tabActionValues() const;
    /// Answer a profileRequested() with one of the profile statuses below and
    /// the text the AI tool reads: for an OK list, read or appearance a JSON
    /// document, otherwise a sentence; for a refusal why. Every request is
    /// answered exactly once.
    Q_INVOKABLE void answerProfile(uint requestId, int status, const QString &text);
    /// Answer a browserRequested() with one of browserStatuses() and its
    /// result, a JSON object: what the action gives on "ok", else {error}
    /// saying why. Every request is answered exactly once: false when nothing
    /// was sent, as for a request answered already or no daemon to send to.
    Q_INVOKABLE bool answerBrowser(uint requestId, int status, const QVariantMap &result);
    /// The BrowserAction and BrowserStatus values of local_protocol.h, by name:
    /// open, list, navigate, read, click, type, press, wait, eval, console,
    /// screenshot, scroll, viewport, select, close, ask, dialog, upload and
    /// link; ok, noApp, noOrigin, noPane, notHandedOver, notAllowed, failed,
    /// timeout and refused.
    Q_INVOKABLE QVariantMap browserActions() const;
    Q_INVOKABLE QVariantMap browserStatuses() const;
    /// BROWSER_ASK's limits, as for a tab's ask (shared/local_protocol.h):
    /// reasonMax, the most bytes of a reason, and cooldownMs, how long the
    /// person's no to one requester for one pane stands.
    Q_INVOKABLE QVariantMap browserAskLimits() const;
    /// The SIMULATOR_* BrowserAction values of local_protocol.h, by name, for a
    /// browserRequested() in a simulator pane: open, list, close, ask,
    /// screenshot, tap, swipe, longPress, appearance, type, press, device,
    /// show, borrow, shareReply, shareStatus and return. Answered as the
    /// browser ones are, with browserStatuses().
    Q_INVOKABLE QVariantMap simulatorActions() const;
    /// CRT Plus's own notice to the AI tool of `sessionId`, into its inbox as a
    /// message from CRT Plus (MSG_TAB_NOTICE). False when nothing was sent: no
    /// daemon, one without noticesSupported, or text no notice can carry
    /// (empty, too long, or with control characters other than newline and tab).
    Q_INVOKABLE bool sendCrtPlusNotice(const QString &sessionId, const QString &text);
    /// Their limits (local_protocol.h): maxGestureMs, the longest swipe or long
    /// press; typeMaxChars, the most characters SIMULATOR_TYPE types;
    /// keyMaxTimes, the most times it presses its key; and
    /// shareWaitMaxMinutes, the longest wait a holder may ask a borrower for.
    Q_INVOKABLE QVariantMap simulatorLimits() const;
    /// The file pane actions of MSG_BROWSER_REQ (local_protocol.h), by name:
    /// open, list, close, ask, read, show, edit, save, reload and set.
    Q_INVOKABLE QVariantMap fileActions() const;
    /// Their limits (local_protocol.h): readDefaultChars, the text FILE_READ
    /// gives when no max_chars is asked, and readMaxChars, the most it gives.
    Q_INVOKABLE QVariantMap fileLimits() const;
    /// The actions of MSG_BROWSER_REQ on a tab of browser, simulator, Android
    /// or file panes alone (local_protocol.h), by name: list, show, resize and
    /// close.
    Q_INVOKABLE QVariantMap paneTabActions() const;
    /// An AI tool's CLOSE_PANE of `sessionId` was not carried out, as it would
    /// close the last tab of the last window: the tool hears so at once
    /// instead of an unknown outcome. Nothing without CAP2_CONTROL_ORIGIN.
    Q_INVOKABLE void refusePaneClose(const QString &sessionId);
    /// A close of `sessionId` -- its pane (CLOSE_PANE), or with `wholeTab` its
    /// tab (CLOSE_TAB) -- was not carried out, as that session is no longer in
    /// the tab the daemon judged the close in (CAP2_APP_TAB_CHECK). Nothing
    /// without CAP2_CONTROL_ORIGIN.
    Q_INVOKABLE void refuseCloseTabChanged(const QString &sessionId, bool wholeTab);
    /// An AI tool's CLOSE_TAB of the tab `sessionId` is in was not carried
    /// out, as a file pane there has changes not saved. The protocol has no
    /// reason of its own for that, so the tool hears at once that the tab is
    /// still open, not why. Nothing without CAP2_CONTROL_ORIGIN.
    Q_INVOKABLE void refuseCloseUnsaved(const QString &sessionId);

    /// What remote clients are shown. Each is sent only when it changed since
    /// the last one sent on this connection, so call it on every change and
    /// again on every daemonConnected(), and only to a daemon that granted its
    /// bit. A field that names something -- a session id, a program, an ai id,
    /// a row's id -- is never altered: one that does not fit the wire is not
    /// carried, nor is what cannot go without it. A text field -- a folder, a
    /// title -- is cleaned and cut to fit: a control character becomes a
    /// space, a lone surrogate U+FFFD, and the cut falls between two
    /// characters.
    ///
    /// The AI session the pane running `paneSessionId` holds, as the pane keeps
    /// it -- {program, sessionId, folder, resumeCommand} -- or empty or null for
    /// none. `running`: that AI runs in the pane's foreground now. `keptSinceMs`:
    /// since when the app has kept it, in Unix ms, 0 when not known; anything
    /// that is no time from 0 up goes as 0. One whose program or id does not
    /// fit goes as none; with a resume command it is resumable. The command
    /// itself is never sent.
    Q_INVOKABLE void publishPaneAiSession(const QString &paneSessionId, const QVariant &aiSession,
                                          bool running, double keptSinceMs = 0);
    /// The question the pane running `paneSessionId` asks about a new AI
    /// session, {old, new} each as above, or empty or null when it asks no
    /// more. One whose old or new session does not fit goes as no question.
    Q_INVOKABLE void publishPaneAiAsk(const QString &paneSessionId, const QVariant &change);
    /// The Recently Closed list, newest first: rows of {closedId, kind ("tab",
    /// "pane" or "window"), closedAt (Unix ms), count (the panes of a tab, the
    /// tabs of a window), title, folder, program}. Left out: a row whose
    /// closedId is no lowercase uuid or one an earlier row has, one of another
    /// kind, and every row past the first CLOSED_TABS_MAX carried. A pane's
    /// count is 1, any other's 1 to 65535; a program that does not fit goes
    /// empty, and a closedAt that is no time from 0 up goes as 0.
    Q_INVOKABLE void publishClosedTabs(const QVariantList &entries);
    /// The browser panes, in window, tab and pane order: rows of {browserId,
    /// tabId, sessionId (the terminal pane it belongs to, or ""), ai (an AI
    /// tool's page), url (the address it shows), title}. Left out: a row whose
    /// browserId is no lowercase uuid or one an earlier row has, or whose
    /// tabId is no lowercase uuid, and every row past the first
    /// BROWSER_PANES_MAX carried. A sessionId that is no lowercase uuid goes as
    /// none, a url remoteBrowserUrl() gives "" for as empty, a title as
    /// publishClosedTabs() sends one.
    Q_INVOKABLE void publishBrowserPanes(const QVariantList &panes);
    /// The web settings remote clients' pages follow: a home page
    /// remoteBrowserUrl() gives "" for goes as none, a search engine key that
    /// is not 1 to WEB_SEARCH_ENGINE_MAX of a-z, 0-9 and '-' as "duckduckgo",
    /// a zoom outside WEB_ZOOM_MIN_PERCENT to WEB_ZOOM_MAX_PERCENT as the
    /// nearer end.
    Q_INVOKABLE void publishWebSettings(const QString &homePage, const QString &searchEngine, int zoomPercent,
                                        bool blockAds);
    /// The browser panes' history and bookmarks remote clients are shown
    /// (BrowsingStore). `history`: the pages opened, newest first, as
    /// [{url, title}]; the first BROWSING_HISTORY_MAX whose url
    /// remoteBrowserUrl() gives an address for are sent. `bookmarks`: the
    /// root folder as BrowsingStore.bookmarkTree() gives it, which is not
    /// itself sent; its folders and bookmarks go in pre-order, each with the
    /// place in the list of the folder holding it, the first
    /// BROWSING_NODES_MAX of them. Left out: a node whose id is not 1 to
    /// BROWSING_ID_MAX of [0-9A-Za-z_-] or is an earlier node's, with all a
    /// folder holds, and a bookmark whose url remoteBrowserUrl() gives "" for.
    /// Titles and names as publishClosedTabs() sends a title. Kept within
    /// BROWSING_DATA_MAX bytes: the oldest pages are left out first, then
    /// the last nodes.
    Q_INVOKABLE void publishBrowsingData(const QVariantList &history, const QVariantMap &bookmarks);
    /// How many history entries publishBrowsingData() sends at most.
    Q_INVOKABLE int browsingHistoryMax() const;
    /// `address` as remote clients are sent it: percent-encoded, its host in
    /// ASCII, when that is an http, https or about:blank address of at most
    /// REMOTE_BROWSER_URL_MAX bytes; "" for any other.
    Q_INVOKABLE QString remoteBrowserUrl(const QString &address) const;
    /// Answer a paneAiResumeRequested(), paneAiAnswerRequested(),
    /// closedTabReopenRequested(), closedTabDeleteRequested(),
    /// remoteBrowserRequested() or remoteBrowsingRequested() with one of the
    /// remote action statuses below. Every request is answered exactly once;
    /// another status goes as remoteActionUnknown().
    Q_INVOKABLE void answerRemoteAction(uint requestId, int status);

    /// The TabOpenStatus values QML answers with, so the QML never spells the
    /// numbers itself.
    Q_INVOKABLE int tabOpenOk() const;
    Q_INVOKABLE int tabOpenRefused() const;
    Q_INVOKABLE int tabOpenFailed() const;
    /// A pane's only: the pane to split is no longer in the tab the daemon
    /// judged the split in (CAP2_APP_TAB_CHECK).
    Q_INVOKABLE int tabOpenTabChanged() const;
    /// The PaneArrangeStatus values QML answers a rearrangement with: done
    /// (its METAs sent first), no split to turn or to size, a pane not in the
    /// tab meant, or refused (a pane in no tab, or the tree cannot change now).
    Q_INVOKABLE int paneArrangeOk() const;
    Q_INVOKABLE int paneArrangeNotSplit() const;
    Q_INVOKABLE int paneArrangeTabChanged() const;
    Q_INVOKABLE int paneArrangeRefused() const;
    /// The ProfileStatus values QML answers a profile request with: done,
    /// refused (nothing changed; the text says why), or the target's panes are
    /// not the ones the daemon checked (nothing changed).
    Q_INVOKABLE int profileOk() const;
    Q_INVOKABLE int profileRefused() const;
    Q_INVOKABLE int profileTabChanged() const;
    /// The RemoteActionStatus values QML answers a remote client's request
    /// with: done; no such pane, session, question or entry, or it changed;
    /// not now (the app is busy, or the person is at it); that AI runs in the
    /// pane already; the pane's shell is not at its prompt; tried and could
    /// not; the outcome is not known.
    Q_INVOKABLE int remoteActionOk() const;
    Q_INVOKABLE int remoteActionGone() const;
    Q_INVOKABLE int remoteActionBusy() const;
    Q_INVOKABLE int remoteActionAiRunning() const;
    Q_INVOKABLE int remoteActionNotAtPrompt() const;
    Q_INVOKABLE int remoteActionFailed() const;
    Q_INVOKABLE int remoteActionUnknown() const;

    /// The person's login shell: $SHELL, or /bin/sh without one -- the same
    /// choice Session::run() makes for an ordinary tab.
    Q_INVOKABLE QString loginShell() const;

    /// How long the daemon waits for this app to answer a tab request. The QML
    /// gives up a little sooner, so the app has spoken before the daemon stops
    /// listening -- one number, kept in the protocol header.
    Q_INVOKABLE int tabOpenDeadlineMs() const;

signals:
    void sessionsListed(const QVariantList &sessions);
    void daemonReconnected();
    /// Every successful handshake, the first one included.
    void daemonConnected();
    /// Another client changed the shared note preference.
    void notePrefsReceived(bool confirmNoteDeletion);
    /// A paired device asked to turn one of the switches sent by sendTabPrefs()
    /// on or off. `setting` names the appSettings property it comes from;
    /// `deviceName` may be empty. Answer by sending the switches again.
    void tabPrefChangeRequested(const QString &setting, bool on, const QString &deviceName);
    /// A paired device asked to tick or untick the row of the question list with
    /// this id. `deviceName` may be empty. Answer by sending the whole list
    /// again with sendTabRuleList().
    void tabRuleChangeRequested(const QString &id, bool on, const QString &deviceName);
    /// A paired device asked to turn the default of the trigger phrase with this
    /// id on or off. `deviceName` may be empty. A change is answered by the
    /// phrases sendAutoAnswerPhrases() sends after it, as after any change; a
    /// request that changes nothing gets no answer.
    void autoAnswerPhraseChangeRequested(const QString &id, bool on, const QString &deviceName);
    /// An AI tool running in the tab `originSessionId` asked for a new tab in
    /// that tab's window. `folder` and `command` may be empty, meaning whatever
    /// a tab opened by hand would use; `title` names the tab, or is empty.
    /// Answer with answerTabOpen().
    void tabOpenRequested(uint requestId, const QString &originSessionId,
                          const QString &folder, const QString &command,
                          const QString &title);
    /// An AI tool in one tab asks for another. `ask` holds askId, secondsLeft,
    /// askerSession, targetSession, askerTitle, askerAi, targetTitle,
    /// targetCommand, targetFolder and reason; the texts are the tabs' and the
    /// AI's own words, to be drawn as plain text. Answer with answerHandover().
    void handoverAsked(const QVariantMap &ask);
    /// The ask is over: answered here or on a paired device, out of time,
    /// cancelled -- or no longer answerable from here, the daemon connection
    /// having gone. `outcome` is a TabHandoverOutcome. Whatever shows the ask
    /// closes it.
    void handoverDone(uint askId, int outcome);
    /// These asks, made in one request, are shown as one; it comes before
    /// their handoverAsked().
    void handoverGrouped(uint groupId, const QVariantList &askIds);
    void handoversChanged();
    /// The tab `from` acted on or wrote to `to`, now, never with what it said:
    /// as the daemon tells it (MSG_TAB_LINK); an AI tool's action on a pane
    /// (MSG_TAB_ACTION_REQ); and, from a daemon that tells no link, the reads
    /// and the tasks it would tell, as this app sees them: a tab's owner
    /// reading it (MSG_TAB_READ_ACK_REQ), a tab handed over now.
    void tabLinked(const QString &from, const QString &to);
    void panesSupportedChanged();
    void noticesSupportedChanged();
    /// A Claude Code turn that hooks report began (`busy`) or ended in
    /// `sessionId`; after each connection, once for each turn under way then.
    void sessionTurn(const QString &sessionId, bool busy);
    /// The kept value of this tab's note changed, or it became known.
    void tabNoteChanged(const QString &tabId);
    /// A connection came or went: what tabNoteKnown() says may have changed
    /// for every tab.
    void tabNotesReset();
    void tabNoteAccepted(uint requestId, const QString &tabId);
    /// `status` is a NoteStatus; `currentText` is the note's current value
    /// where the daemon sent one (see note_status_has_value), already kept.
    void tabNoteRejected(uint requestId, int status, const QString &currentText,
                         const QString &tabId);
    /// The connection went with these writeTabNote() requests unanswered.
    void tabNoteWritesAbandoned(const QVariantList &requestIds);
    /// An AI tool asked for a new pane beside the pane running `paneSessionId`,
    /// below it or to its right. `folder` and `command` may be empty, meaning a
    /// split's defaults; `name` names the pane, or is empty. `expectedTabId`:
    /// the tab the daemon judged the split in, the pane to be split only while
    /// it is in that tab; empty when there is nothing to check. Answer with
    /// answerPaneOpen().
    void paneOpenRequested(uint requestId, const QString &paneSessionId, bool below,
                           const QString &folder, const QString &command, const QString &name,
                           const QString &expectedTabId);
    /// A remote client asked to split the pane running `paneSessionId`, the
    /// new pane below it or to its right (MSG_PANE_SPLIT). Nothing answers.
    void paneSplitRequested(const QString &paneSessionId, bool below);
    /// A remote client asked to resume the AI session publishPaneAiSession()
    /// showed it for the pane running `paneSessionId`: `where` is "here" (at
    /// the pane's shell prompt), "tab" (a new tab), "right" or "down" (a new
    /// pane beside it). `aiId` is the session's id as the client showed it;
    /// the session resumed is the pane's own, and only while its id is that.
    /// Answer with answerRemoteAction().
    void paneAiResumeRequested(uint requestId, const QString &paneSessionId, const QString &where,
                               const QString &aiId);
    /// A remote client answered the question publishPaneAiAsk() showed it for
    /// the pane running `paneSessionId`: `update` takes the new session, whose
    /// id the client showed as `aiId`; otherwise the new AI is asked to quit.
    /// Answer with answerRemoteAction().
    void paneAiAnswerRequested(uint requestId, const QString &paneSessionId, bool update,
                               const QString &aiId);
    /// A remote client asked to reopen the row of publishClosedTabs() whose
    /// closedId is `closedId`. Answer with answerRemoteAction().
    void closedTabReopenRequested(uint requestId, const QString &closedId);
    /// A remote client asked to remove for good the row of publishClosedTabs()
    /// whose closedId is `closedId`. Answer with answerRemoteAction().
    void closedTabDeleteRequested(uint requestId, const QString &closedId);
    /// A remote client asked about a browser pane: `action` "open" (the
    /// browser pane of the terminal pane running `sessionId` shows `url`, or
    /// stays as it is with none; with no such pane, one is split off it at
    /// `url`, else the home page), "navigate" (the pane publishBrowserPanes()
    /// showed as `browserId` opens `url`) or "close" (that pane closes).
    /// `sessionId` is a lowercase uuid for "open" and "" otherwise,
    /// `browserId` the other way round; `url` an http, https or about:blank
    /// address, "" for an "open" without one and for "close". Answer with
    /// answerRemoteAction(), after publishing the list that shows the outcome.
    void remoteBrowserRequested(uint requestId, const QString &action, const QString &sessionId,
                                const QString &browserId, const QString &url);
    /// A remote client asked to change the bookmarks publishBrowsingData()
    /// showed it: `op` "addBookmark" (`url`, titled `text`, last in folder
    /// `folderId`), "removeBookmark" (every bookmark of `url`), "rename" (node
    /// `id` named `text`), "addFolder" (named `text`, last in folder
    /// `folderId`), "delete" (node `id`, a folder with all it holds) or "move"
    /// (node `id` into folder `folderId` at `index`). `folderId` "" is the top
    /// level, `index` -1 the end. A field the op does not take is "" (`index`
    /// 0); `id` and `folderId` are ids as publishBrowsingData() sends them,
    /// `url` an http, https or about:blank address in the wire form
    /// remoteBrowserUrl() gives. Answer with answerRemoteAction(), after
    /// publishing the data that shows the outcome.
    void remoteBrowsingRequested(uint requestId, const QString &op, const QString &id, const QString &folderId,
                                 int index, const QString &text, const QString &url);
    /// An AI tool asked, by `op`, to "swap" the panes running `paneSessionId`
    /// and `otherSessionId`, to "rotate" the parent split of the pane running
    /// `paneSessionId`, or to "size" a split around that pane: its side gets
    /// `percent` % (5 to 95) of the split `axis` names -- "width" or "height"
    /// for the nearest split above it with its panes side by side or stacked,
    /// "" for its own parent split -- or as near to it as the divider goes,
    /// stopping where a pane it shrinks is down to its minimum size, still
    /// answered OK. `otherSessionId` is empty but for a swap,
    /// `percent` 0 and `axis` empty but for a size. `expectedTabId`: the tab
    /// the daemon has for that pane, or empty when it has none. Answer with
    /// answerPaneArrange().
    void paneArrangeRequested(uint requestId, const QString &op, const QString &paneSessionId,
                              const QString &otherSessionId, const QString &expectedTabId, int percent,
                              const QString &axis);
    /// An AI tool asked about profiles or how panes look. `op`: "list",
    /// "read", "appearance", "apply", "set", "create", "update", "rename",
    /// "delete" or "default" (set the default profile). `scope`: "" (no
    /// target), "pane", "tab" or "window". `tabId` and `paneId`: the target as
    /// the tool named it, empty for none. `paneIds`: every pane the daemon
    /// checked for that target; carry the op out only while the target
    /// reaches exactly those, else answer profileTabChanged(). `name`: the
    /// profile, or the new profile's name for a create; `other`: a rename's
    /// new name, or the profile a create copies; `settings`: a JSON object for
    /// a set, an update or a create. The op, the target and the fields it
    /// takes, and their sizes, are already checked; names, keys and values are
    /// not. Answer with answerProfile().
    void profileRequested(uint requestId, const QString &op, const QString &scope, const QString &tabId,
                          const QString &paneId, const QStringList &paneIds, const QString &name,
                          const QString &other, const QString &settings);
    /// An AI tool asked for an action on a tab or a pane (MSG_TAB_ACTION_REQ).
    /// `requester`: the session of the tab the tool runs in, found by the
    /// daemon, empty for a tool in no tab. `target`: the pane acted on, in tab
    /// `tabId` as the tab list shows it. `facts`: tabActionValues().facts
    /// bits, whose the target is, judged on `paneIds`, the tab's panes as the
    /// daemon holds them. `action`: one of tabActionValues().actions, or a
    /// number this app does not know; `args`: what it takes, unchecked. Which
    /// switch lets what is the app's to decide. Answer with answerTabAction().
    void tabActionRequested(uint requestId, const QString &requester, const QString &target, const QString &tabId,
                            int facts, const QStringList &paneIds, int action, int timeoutMs,
                            const QVariantMap &args);
    /// An AI tool asked for an action in a browser pane. `requester`: the
    /// session of the tab the tool runs in, found by the daemon. `browserId`:
    /// the browser pane it named, empty for the one meant. `action`: one of
    /// browserActions(), or a number this app does not know. `timeoutMs`: how
    /// long the action may take; `args`: what it takes, unchecked. Who may do
    /// what is the app's to decide. Answer with answerBrowser().
    void browserRequested(uint requestId, const QString &requester, const QString &browserId, int action,
                          int timeoutMs, const QVariantMap &args);

private:
    void _forgetHandovers();
    void _bounceDock(int msec);
    void _onDaemonConnected();
    void _abandonTabNoteWrites();
    bool _keepTabNote(const QString &tabId, const QString &text, quint32 revision);
    void _queueAdoption(const QString &tabId);
    void _sendAdoptions();
    void _adoptionAnswered(const QString &tabId, quint8 status);
    void _endAdoptionHere(const QString &tabId);
    void _forgetConnectionState();
    void _holdAdoptionSources();
    void _noteMigrated(const QString &from, const QString &to);
    quint32 _nextTabNoteRequest();

    QVariantMap _handovers;
    QVariantMap _handoverOwners;
    // The next handover list is the first of a connection: what it holds was
    // handed over before this app heard, and is no handover made now.
    bool _handoversUnseen = true;
    QSet<uint> _asksShown;               // handed to QML, not over yet
    QPointer<QWindow> _lastActiveWindow;

    struct TabNote {
        QString text;
        quint32 revision = 0;
    };
    bool _panesSupported = false;
    bool _noticesSupported = false;
    QHash<QString, TabNote> _tabNotes;           // tab id -> last value from the daemon
    QHash<quint32, QString> _tabNoteWrites;      // request id -> tab id, unanswered
    QSet<quint32> _tabNoteDeletes;               // unanswered deletes, whose answers are not kept
    QHash<QString, QStringList> _adoptions;      // tab id -> sources, until the daemon did it
    QHash<quint32, QString> _adoptRequests;      // request id -> tab id, this connection
    quint32 _tabNoteRequestSerial = 0;
    // This connection's part. The tabs whose adoption is under way here:
    // waiting its turn, sent, or to be tried again (each tab's refusals so
    // far). An adoption given up here is no longer under way, and waits for
    // the next connection.
    QSet<QString> _adoptingHere;
    QStringList _adoptQueue;                     // tab ids, in turn
    QList<qint64> _adoptSentAt;                  // _clock times of the sends of the last second
    QHash<QString, int> _adoptRefusals;
    QSet<QString> _tabNotesAnswered;             // tab ids the daemon has answered for
    quint32 _connectionSerial = 0;               // a retry for an earlier connection does nothing
    QTimer _adoptTimer;                          // the next turn of _adoptQueue
    QElapsedTimer _clock;
};

#endif // SESSIONMANAGERBACKEND_H
