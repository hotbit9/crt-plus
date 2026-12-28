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
#include "AutoAnswerDetector.h"
#include "sessionmanagerbackend.h"
#include "DaemonClient.h"

#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QPointer>
#include <QRegularExpression>
#include <QSet>
#include <QUrl>
#include <QWindow>
#include <QtDebug>
#include <cmath>
#include <memory>
#include <utility>

#include <sys/stat.h>
#include <unistd.h>

#include "local_protocol.h"
#include "tab_move.h"

using namespace Konsole;

// Where the pictures a remote client pastes are kept, in the home folder.
static constexpr QLatin1String kImagePasteFolder("/Library/Application Support/CRT Plus/Image Pastes/");

// Whether the daemon tells this app of one tab acting on another
// (MSG_TAB_LINK): then what it tells of the reads and the tasks among them
// stands for what this app sees of them, which would tell each twice.
static bool daemonTellsLinks()
{
    return (DaemonClient::instance()->negotiatedCapabilities2() & CAP2_TAB_LINK) != 0;
}

// A text a tab or an AI tool supplied, as the person is to see it: without the
// invisible characters that change how the text around them reads --
// bidirectional overrides, zero-width marks -- which drawing it as plain text
// still obeys. The daemon has taken out the control bytes already.
static QString visibleText(const QString &text)
{
    const QList<uint> in = text.toUcs4();
    QList<char32_t> kept;
    kept.reserve(in.size());
    for (const uint c : in) {
        switch (QChar::category(static_cast<char32_t>(c))) {
        case QChar::Other_Control:
        case QChar::Other_Format:
        case QChar::Separator_Line:
        case QChar::Separator_Paragraph:
            continue;
        default:
            kept.append(static_cast<char32_t>(c));
        }
    }
    return QString::fromUcs4(kept.constData(), kept.size());
}

// The appSettings property behind each switch of MSG_TAB_PREFS: sendTabPrefs()
// the other way round.
static QString tabPrefSetting(quint8 pref)
{
    switch (pref) {
    case TAB_PREF_AI_MAY_TYPE:      return QStringLiteral("aiMayAnswerPrompts");
    case TAB_PREF_NUDGE:            return QStringLiteral("aiNudges");
    case TAB_PREF_AUTO_ANSWER:      return QStringLiteral("aiAnswerAutomatically");
    case TAB_PREF_AI_MAY_SEND:      return QStringLiteral("aiMaySendToTabs");
    case TAB_PREF_AI_MAY_CLOSE:     return QStringLiteral("aiMayCloseTabs");
    case TAB_PREF_AI_MAY_CLOSE_ANY: return QStringLiteral("aiMayCloseAnyTab");
    case TAB_PREF_OUTSIDE_TOOLS:    return QStringLiteral("aiAllowOutsideTools");
    case TAB_PREF_AI_PROFILES:      return QStringLiteral("aiMayChangeProfiles");
    default:                        return QString();
    }
}

// A MSG_PROFILE_REQ's op and scope as QML hears them; an op this app does not
// know has no name. Scope NONE is the empty name.
static QString profileOpName(quint8 op)
{
    switch (op) {
    case PROFILE_OP_LIST:        return QStringLiteral("list");
    case PROFILE_OP_READ:        return QStringLiteral("read");
    case PROFILE_OP_APPEARANCE:  return QStringLiteral("appearance");
    case PROFILE_OP_APPLY:       return QStringLiteral("apply");
    case PROFILE_OP_SET:         return QStringLiteral("set");
    case PROFILE_OP_CREATE:      return QStringLiteral("create");
    case PROFILE_OP_UPDATE:      return QStringLiteral("update");
    case PROFILE_OP_RENAME:      return QStringLiteral("rename");
    case PROFILE_OP_DELETE:      return QStringLiteral("delete");
    case PROFILE_OP_SET_DEFAULT: return QStringLiteral("default");
    default:                     return QString();
    }
}

static QString profileScopeName(quint8 scope)
{
    switch (scope) {
    case PROFILE_SCOPE_PANE:   return QStringLiteral("pane");
    case PROFILE_SCOPE_TAB:    return QStringLiteral("tab");
    case PROFILE_SCOPE_WINDOW: return QStringLiteral("window");
    default:                   return QString();
    }
}

// Why this app cannot take a profile request as it came, or an empty string
// when it can. The daemon's own checks of MSG_PROFILE_REQ once more -- the op
// and scope, the target and fields each op takes, the limits -- so QML only
// ever hears of a request it can judge by its content.
static QString profileRequestFault(quint8 op, quint8 scope, const QString &tabId, const QString &paneId,
                                   const QStringList &paneIds, const QByteArray &name, const QByteArray &other,
                                   const QByteArray &settings)
{
    if (profileOpName(op).isEmpty() || scope > PROFILE_SCOPE_WINDOW)
        return QStringLiteral("This CRT Plus cannot do that; update CRT Plus.");
    if (name.size() > int(PROFILE_NAME_MAX_BYTES) || other.size() > int(PROFILE_NAME_MAX_BYTES))
        return QStringLiteral("That name is too long: a profile name has at most 64 characters.");
    if (settings.size() > int(PROFILE_SETTINGS_MAX))
        return QStringLiteral("Those settings are too long: at most %1 bytes.").arg(PROFILE_SETTINGS_MAX);
    for (const QByteArray *text : {&name, &other, &settings}) {
        if (QString::fromUtf8(*text).toUtf8() != *text)
            return QStringLiteral("A name or the settings are not valid UTF-8.");
    }
    bool idsOk = (tabId.isEmpty() || DaemonClient::isLowercaseUuid(tabId)) &&
                 (paneId.isEmpty() || DaemonClient::isLowercaseUuid(paneId));
    for (const QString &id : paneIds)
        idsOk = idsOk && DaemonClient::isLowercaseUuid(id);
    // No target; a pane, or a whole tab without one; or a pane, a tab or a window.
    const bool none = scope == PROFILE_SCOPE_NONE && tabId.isEmpty() && paneId.isEmpty() && paneIds.isEmpty();
    const bool aimed = !tabId.isEmpty() && !paneIds.isEmpty() &&
                       (scope == PROFILE_SCOPE_PANE ? !paneId.isEmpty() : scope != PROFILE_SCOPE_NONE);
    const bool look = aimed && (scope == PROFILE_SCOPE_PANE || (scope == PROFILE_SCOPE_TAB && paneId.isEmpty()));
    const bool named = !name.isEmpty(), withOther = !other.isEmpty(), withSettings = !settings.isEmpty();
    bool shapeOk = false;
    switch (op) {
    case PROFILE_OP_LIST:        shapeOk = none && !named && !withOther && !withSettings; break;
    case PROFILE_OP_READ:
    case PROFILE_OP_DELETE:
    case PROFILE_OP_SET_DEFAULT: shapeOk = none && named && !withOther && !withSettings; break;
    case PROFILE_OP_APPEARANCE:  shapeOk = look && !named && !withOther && !withSettings; break;
    case PROFILE_OP_APPLY:       shapeOk = aimed && named && !withOther && !withSettings; break;
    case PROFILE_OP_SET:         shapeOk = aimed && !named && !withOther && withSettings; break;
    case PROFILE_OP_CREATE:      shapeOk = named && (none || (look && !withOther)); break;
    case PROFILE_OP_UPDATE:      shapeOk = none && named && !withOther && withSettings; break;
    case PROFILE_OP_RENAME:      shapeOk = none && named && withOther && !withSettings; break;
    }
    if (!idsOk || !shapeOk)
        return QStringLiteral("CRT Plus could not read that request, so nothing changed; update CRT Plus.");
    return QString();
}

static void appendU16(QByteArray &to, quint16 v)
{
    to.append(static_cast<char>(v & 0xff));
    to.append(static_cast<char>(v >> 8));
}

// Whether a field of the question list fits the wire: 1..max bytes, none of them
// a control byte.
static bool ruleFieldFits(const QByteArray &field, size_t max)
{
    if (field.isEmpty() || field.size() > static_cast<int>(max)) return false;
    for (const char c : field)
        if (static_cast<uchar>(c) < 0x20 || c == 0x7f) return false;
    return true;
}

// A question or an answer as MSG_TAB_RULES and MSG_TAB_RULE_LIST both carry it,
// cleaned the same way for both. False when the wire cannot carry it.
static bool ruleTextForWire(const QString &text, QByteArray &out)
{
    out = text.simplified().toUtf8();
    return ruleFieldFits(out, TAB_RULE_TEXT_MAX);
}

// Bits 4-6 of a row's flags byte in MSG_TAB_RULES and MSG_TAB_RULE_LIST: the AI
// the row is for, read off its id's prefix (the one table in AutoAnswerDetector,
// the same as app/qml/AiCatalog.js). TAB_AI_ANY for an id with no known prefix,
// which fits every tab.
static quint8 tabRuleAiFlags(const QString &id)
{
    const Konsole::AutoAnswerAi *ai = Konsole::autoAnswerAiOfId(id);
    return static_cast<quint8>((ai ? ai->wire : TAB_AI_ANY) << TAB_RULE_AI_SHIFT);
}

// What remote clients are shown, held to what the daemon takes (its readers of
// MSG_PANE_AI_SESSION, MSG_PANE_AI_ASK and MSG_CLOSED_TABS): a publish it
// refuses is dropped whole.

// A program: 1..TAB_AI_TOOL_MAX characters of a-z, 0-9 and '-'.
static bool aiProgramFits(const QString &program)
{
    if (program.isEmpty() || program.size() > static_cast<int>(TAB_AI_TOOL_MAX)) return false;
    for (const QChar ch : program) {
        const char16_t c = ch.unicode();
        if (!((c >= u'a' && c <= u'z') || (c >= u'0' && c <= u'9') || c == u'-')) return false;
    }
    return true;
}

// An AI's own id for a session: 1..TAB_AI_ID_MAX characters of printable ASCII,
// no space.
static bool aiIdFits(const QString &id)
{
    if (id.isEmpty() || id.size() > static_cast<int>(TAB_AI_ID_MAX)) return false;
    for (const QChar ch : id)
        if (ch.unicode() <= 0x20 || ch.unicode() >= 0x7f) return false;
    return true;
}

// A folder or a title as UTF-8 of at most `max` bytes without a control byte:
// each control character a space, each lone surrogate U+FFFD, cut between two
// characters.
static QByteArray appTextForWire(const QString &text, int max)
{
    QString clean;
    clean.reserve(text.size());
    for (qsizetype i = 0; i < text.size(); ++i) {
        const QChar c = text.at(i);
        if (c.isHighSurrogate() && i + 1 < text.size() && text.at(i + 1).isLowSurrogate()) {
            clean.append(c);
            clean.append(text.at(++i));
        } else if (c.isSurrogate()) {
            clean.append(QChar(QChar::ReplacementCharacter));
        } else if (c.unicode() < 0x20 || c.unicode() == 0x7f) {
            clean.append(QLatin1Char(' '));
        } else {
            clean.append(c);
        }
    }
    QByteArray bytes = clean.toUtf8();
    if (bytes.size() <= max) return bytes;
    int cut = max;
    while (cut > 0 && (static_cast<uchar>(bytes[cut]) & 0xC0) == 0x80)
        --cut;   // bytes[cut] continues the character before it
    bytes.truncate(cut);
    return bytes;
}

static void appendU64(QByteArray &to, quint64 v)
{
    for (int i = 0; i < 8; ++i)
        to.append(static_cast<char>((v >> (8 * i)) & 0xff));
}

// A time in Unix ms as QML has it, a double: 0, which means not known, for
// anything that is no time from 0 up a double holds to the millisecond.
static quint64 msForWire(double ms)
{
    return std::isfinite(ms) && ms >= 0 && ms < 9007199254740992.0 ? static_cast<quint64>(ms) : 0;
}

// [1B len][program][1B len][ai_id][2B len][folder]: an AI session as a pane
// keeps it ({program, sessionId, folder}). False, appending nothing, when its
// program or its id does not fit.
static bool appendAiSession(QByteArray &to, const QVariantMap &session)
{
    const QString program = session.value(QStringLiteral("program")).toString();
    const QString id = session.value(QStringLiteral("sessionId")).toString();
    if (!aiProgramFits(program) || !aiIdFits(id)) return false;
    const QByteArray folder = appTextForWire(session.value(QStringLiteral("folder")).toString(),
                                             static_cast<int>(TAB_OPEN_MAX_FOLDER));
    to.append(static_cast<char>(program.size()));
    to.append(program.toLatin1());
    to.append(static_cast<char>(id.size()));
    to.append(id.toLatin1());
    appendU16(to, static_cast<quint16>(folder.size()));
    to.append(folder);
    return true;
}

// A MSG_PANE_AI_RESUME choice as QML hears it; one the protocol does not have
// has no name.
static QString resumeChoiceName(quint8 choice)
{
    switch (choice) {
    case PANE_AI_RESUME_HERE:       return QStringLiteral("here");
    case PANE_AI_RESUME_TAB:        return QStringLiteral("tab");
    case PANE_AI_RESUME_PANE_RIGHT: return QStringLiteral("right");
    case PANE_AI_RESUME_PANE_DOWN:  return QStringLiteral("down");
    default:                        return QString();
    }
}

static quint8 closedTabKind(const QString &name)
{
    if (name == QLatin1String("tab")) return CLOSED_TAB_KIND_TAB;
    if (name == QLatin1String("pane")) return CLOSED_TAB_KIND_PANE;
    if (name == QLatin1String("window")) return CLOSED_TAB_KIND_WINDOW;
    return 0;
}

// A MSG_REMOTE_BROWSER_REQ action as QML hears it; one the protocol does not
// have has no name.
static QString remoteBrowserActionName(quint8 action)
{
    switch (action) {
    case REMOTE_BROWSER_OPEN:     return QStringLiteral("open");
    case REMOTE_BROWSER_NAVIGATE: return QStringLiteral("navigate");
    case REMOTE_BROWSER_CLOSE:    return QStringLiteral("close");
    default:                      return QString();
    }
}

// A MSG_REMOTE_BROWSING_REQ op as QML hears it; one the protocol does not
// have has no name.
static QString remoteBrowsingOpName(quint8 op)
{
    switch (op) {
    case BROWSING_ADD_BOOKMARK:    return QStringLiteral("addBookmark");
    case BROWSING_REMOVE_BOOKMARK: return QStringLiteral("removeBookmark");
    case BROWSING_RENAME:          return QStringLiteral("rename");
    case BROWSING_ADD_FOLDER:      return QStringLiteral("addFolder");
    case BROWSING_DELETE:          return QStringLiteral("delete");
    case BROWSING_MOVE:            return QStringLiteral("move");
    default:                       return QString();
    }
}

// `address` as remote clients are sent it: percent-encoded, its host in
// ASCII, when that is a remote_browser_url_ok() address; empty for any other
// kind, and for one longer than REMOTE_BROWSER_URL_MAX.
static QByteArray remoteBrowserUrlBytes(const QString &address)
{
    if (address.isEmpty()) return {};
    const QUrl url(address);
    if (!url.isValid()) return {};
    const QByteArray bytes = url.toEncoded(QUrl::FullyEncoded);
    if (!remote_browser_url_ok(reinterpret_cast<const uint8_t *>(bytes.constData()), static_cast<size_t>(bytes.size())))
        return {};
    return bytes;
}

SessionManagerBackend::SessionManagerBackend(QObject *parent)
    : QObject(parent)
{
    _clock.start();
    _adoptTimer.setSingleShot(true);
    _adoptTimer.setTimerType(Qt::PreciseTimer);   // never early: the pace is a bound
    connect(&_adoptTimer, &QTimer::timeout, this, &SessionManagerBackend::_sendAdoptions);

    // FIRST of everything that hears of a connection. A waiting adoption's
    // sources must be held before any pane's note migration, which each
    // KSession resends on connect, and the QML that handles daemonConnected
    // reads panesSupported.
    connect(DaemonClient::instance(), &DaemonClient::connected,
            this, &SessionManagerBackend::_onDaemonConnected);
    connect(DaemonClient::instance(), &DaemonClient::reconnected,
            this, &SessionManagerBackend::daemonReconnected);
    connect(DaemonClient::instance(), &DaemonClient::connected,
            this, &SessionManagerBackend::daemonConnected);
    connect(DaemonClient::instance(), &DaemonClient::notePrefsReceived,
            this, [this](quint8 flags) {
        emit notePrefsReceived((flags & NOTE_PREF_CONFIRM_DELETE) != 0);
    });
    // Queued: the answer goes out from the settings' change handlers, so the
    // socket message that asked is done unwinding before anything is sent back.
    connect(DaemonClient::instance(), &DaemonClient::tabPrefChangeRequested,
            this, [this](quint8 pref, bool on, const QString &deviceName) {
        const QString setting = tabPrefSetting(pref);
        if (!setting.isEmpty())
            emit tabPrefChangeRequested(setting, on, deviceName);
    }, Qt::QueuedConnection);
    // Queued for the same reason.
    connect(DaemonClient::instance(), &DaemonClient::tabRuleChangeRequested,
            this, &SessionManagerBackend::tabRuleChangeRequested, Qt::QueuedConnection);
    connect(DaemonClient::instance(), &DaemonClient::autoAnswerPhraseChangeRequested,
            this, &SessionManagerBackend::autoAnswerPhraseChangeRequested, Qt::QueuedConnection);

    // Queued: opening a tab creates a PTY, and doing that while the socket
    // message that asked for it is still unwinding re-enters the same socket.
    // The same reason the window-control handler in main.cpp is queued.
    connect(DaemonClient::instance(), &DaemonClient::tabOpenRequested,
            this, &SessionManagerBackend::tabOpenRequested, Qt::QueuedConnection);
    // Queued for the same reason. A direction this app does not know is
    // answered here, so QML only ever hears of a pane it can make.
    connect(DaemonClient::instance(), &DaemonClient::paneOpenRequested,
            this, [this](quint32 requestId, const QString &paneSessionId, quint8 direction,
                         const QString &folder, const QString &command, const QString &name,
                         const QString &expectedTabId, const QString &requesterSessionId) {
        const QString place = direction == PANE_SPLIT_RIGHT ? QStringLiteral("right")
                            : direction == PANE_SPLIT_DOWN  ? QStringLiteral("down")
                            : direction == PANE_SPLIT_SIDE  ? QStringLiteral("side")
                            : direction == PANE_SPLIT_ANY   ? QStringLiteral("any") : QString();
        if (place.isEmpty()) {
            DaemonClient::instance()->sendPaneOpenResponse(requestId, TAB_OPEN_REFUSED,
                                                           QString(), QString());
            return;
        }
        emit paneOpenRequested(requestId, paneSessionId, place, folder, command, visibleText(name),
                               expectedTabId, requesterSessionId);
    }, Qt::QueuedConnection);
    // Queued for the same reason: a split creates a PTY. Nobody waits for an
    // answer, so a direction this app does not know is dropped here.
    connect(DaemonClient::instance(), &DaemonClient::paneSplitRequested,
            this, [this](const QString &paneSessionId, quint8 direction) {
        if (direction != PANE_SPLIT_RIGHT && direction != PANE_SPLIT_DOWN) return;
        emit paneSplitRequested(paneSessionId, direction == PANE_SPLIT_DOWN);
    }, Qt::QueuedConnection);
    // Queued for the same reason: the answer, and the METAs sent before it, go
    // out once the socket message that asked is done unwinding. An op this app
    // does not know, and a size it cannot take, are answered here, so QML only
    // ever hears of one it can do.
    connect(DaemonClient::instance(), &DaemonClient::paneArrangeRequested,
            this, [this](quint32 requestId, quint8 op, const QString &paneSessionId,
                         const QString &otherSessionId, const QString &expectedTabId, quint8 percent, quint8 axis) {
        const bool size = op == PANE_ARRANGE_SIZE;
        const bool sizeOk = percent >= PANE_SIZE_MIN_PERCENT && percent <= PANE_SIZE_MAX_PERCENT &&
                            (axis == PANE_SIZE_AXIS_OWN || axis == PANE_SIZE_AXIS_WIDTH ||
                             axis == PANE_SIZE_AXIS_HEIGHT);
        if ((op != PANE_ARRANGE_SWAP && op != PANE_ARRANGE_ROTATE && !size) || (size && !sizeOk)) {
            DaemonClient::instance()->sendPaneArrangeResponse(requestId, PANE_ARRANGE_REFUSED);
            return;
        }
        const QString name = size ? QStringLiteral("size")
                           : op == PANE_ARRANGE_ROTATE ? QStringLiteral("rotate") : QStringLiteral("swap");
        const QString along = !size ? QString()
                            : axis == PANE_SIZE_AXIS_WIDTH ? QStringLiteral("width")
                            : axis == PANE_SIZE_AXIS_HEIGHT ? QStringLiteral("height") : QString();
        emit paneArrangeRequested(requestId, name, paneSessionId,
                                  op == PANE_ARRANGE_SWAP ? otherSessionId : QString(), expectedTabId,
                                  size ? int(percent) : 0, along);
    }, Qt::QueuedConnection);
    // Queued for the same reason: naming a tab sends every pane's META.
    connect(DaemonClient::instance(), &DaemonClient::tabActionRequested,
            this, [this](quint32 requestId, const QString &requester, const QString &target, const QString &tabId,
                         int facts, const QStringList &paneIds, int action, int timeoutMs, const QVariantMap &args) {
        // The daemon tells no link (MSG_TAB_LINK) for an action: this is it.
        if (!requester.isEmpty())
            emit tabLinked(requester, target);
        emit tabActionRequested(requestId, requester, target, tabId, facts, paneIds, action, timeoutMs, args);
    }, Qt::QueuedConnection);
    // The owner's read of a tab handed over to it, from a daemon that tells no
    // link: the daemon passes an acknowledging read on only from the tab's
    // owner, which a handover makes its holder. A plain read says nothing of
    // who asked: the daemon reads tabs itself too, before it types into one, say.
    connect(DaemonClient::instance(), &DaemonClient::tabReadRequested,
            this, [this](quint32, const QString &sessionId, int, bool acknowledge) {
        const QString owner = _handoverOwners.value(sessionId).toString();
        if (acknowledge && !owner.isEmpty() && !daemonTellsLinks())
            emit tabLinked(owner, sessionId);
    });
    connect(DaemonClient::instance(), &DaemonClient::tabLinked, this, &SessionManagerBackend::tabLinked);
    // Queued for the same reason. A request this app cannot take as it came is
    // refused here, saying why.
    connect(DaemonClient::instance(), &DaemonClient::profileRequested,
            this, [this](quint32 requestId, quint8 op, quint8 scope, const QString &tabId, const QString &paneId,
                         const QStringList &paneIds, const QByteArray &name, const QByteArray &other,
                         const QByteArray &settings) {
        const QString fault = profileRequestFault(op, scope, tabId, paneId, paneIds, name, other, settings);
        if (!fault.isEmpty()) {
            DaemonClient::instance()->sendProfileResponse(requestId, PROFILE_REFUSED, fault);
            return;
        }
        emit profileRequested(requestId, profileOpName(op), profileScopeName(scope), tabId, paneId, paneIds,
                              QString::fromUtf8(name), QString::fromUtf8(other), QString::fromUtf8(settings));
    }, Qt::QueuedConnection);
    connect(DaemonClient::instance(), &DaemonClient::sessionTurn, this, &SessionManagerBackend::sessionTurn);
    connect(DaemonClient::instance(), &DaemonClient::sessionCompacted, this, &SessionManagerBackend::sessionCompacted);
    // Queued for the same reason: opening a browser pane splits a pane.
    connect(DaemonClient::instance(), &DaemonClient::browserRequested,
            this, [this](quint32 requestId, const QString &requester, const QString &browserId, int action,
                         int timeoutMs, const QVariantMap &args) {
        emit browserRequested(requestId, requester, browserId, action, timeoutMs, args);
    }, Qt::QueuedConnection);
    // A remote client's requests about what publishPaneAiSession(),
    // publishPaneAiAsk() and publishClosedTabs() showed it. Queued for the same
    // reason: resuming opens a tab or a pane, and so may reopening. DaemonClient
    // passes on only the choices the protocol has.
    connect(DaemonClient::instance(), &DaemonClient::paneAiResumeRequested,
            this, [this](quint32 requestId, const QString &paneSessionId, quint8 choice, const QString &aiId) {
        const QString where = resumeChoiceName(choice);
        if (!where.isEmpty())
            emit paneAiResumeRequested(requestId, paneSessionId, where, aiId);
    }, Qt::QueuedConnection);
    connect(DaemonClient::instance(), &DaemonClient::paneAiAnswerRequested,
            this, &SessionManagerBackend::paneAiAnswerRequested, Qt::QueuedConnection);
    connect(DaemonClient::instance(), &DaemonClient::closedTabReopenRequested,
            this, &SessionManagerBackend::closedTabReopenRequested, Qt::QueuedConnection);
    connect(DaemonClient::instance(), &DaemonClient::closedTabDeleteRequested,
            this, &SessionManagerBackend::closedTabDeleteRequested, Qt::QueuedConnection);
    // And about what publishBrowserPanes() showed it. Queued for the same
    // reason: opening a browser pane splits a pane.
    connect(DaemonClient::instance(), &DaemonClient::remoteBrowserRequested,
            this, [this](quint32 requestId, quint8 action, const QString &sessionId, const QString &browserId,
                         const QString &url) {
        const QString name = remoteBrowserActionName(action);
        if (!name.isEmpty())
            emit remoteBrowserRequested(requestId, name, sessionId, browserId, url);
    }, Qt::QueuedConnection);
    // And about what publishBrowsingData() showed it, queued as the others.
    connect(DaemonClient::instance(), &DaemonClient::remoteBrowsingRequested,
            this, [this](quint32 requestId, quint8 op, const QString &id, const QString &folderId, quint16 index,
                         const QString &text, const QString &url) {
        const QString name = remoteBrowsingOpName(op);
        if (!name.isEmpty())
            emit remoteBrowsingRequested(requestId, name, id, folderId,
                                         index == BROWSING_INDEX_END ? -1 : static_cast<int>(index), text, url);
    }, Qt::QueuedConnection);

    // A pane's chat on remote clients, queued as the others and in their order.
    connect(DaemonClient::instance(), &DaemonClient::chatOpenRequested,
            this, &SessionManagerBackend::chatOpenRequested, Qt::QueuedConnection);
    connect(DaemonClient::instance(), &DaemonClient::chatCloseRequested,
            this, &SessionManagerBackend::chatCloseRequested, Qt::QueuedConnection);
    connect(DaemonClient::instance(), &DaemonClient::chatActionRequested,
            this, &SessionManagerBackend::chatActionRequested, Qt::QueuedConnection);

    // Tab notes. Only scope TAB is ours: a session or window note with the
    // same id belongs to that pane's KSession.
    connect(DaemonClient::instance(), &DaemonClient::sessionNoteReceived,
            this, [this](const QString &tabId, quint8 scope, quint8 status, quint32 revision,
                         const QString &text, quint32 requestId) {
        if (scope != NOTE_SCOPE_TAB) return;
        // A delete's answer describes a record that is gone; keeping it would
        // bring back an entry for a closed tab.
        const bool deleted = requestId != 0 && _tabNoteDeletes.remove(requestId);
        const bool wasKnown = tabNoteKnown(tabId);
        bool announced = false;
        // Kept FIRST, also on a refusal that carries the current value, so a
        // handler of the signals below rebases on it.
        if (!deleted && note_status_has_value(status)) {
            _tabNotesAnswered.insert(tabId);
            announced = _keepTabNote(tabId, text, revision);
        }
        if (requestId != 0 && !deleted) {        // else a push, or nothing waits for it
            if (_adoptRequests.contains(requestId)) {
                _adoptionAnswered(_adoptRequests.take(requestId), status);
            } else if (_tabNoteWrites.contains(requestId)) {
                const QString tab = _tabNoteWrites.take(requestId);
                if (status == NOTE_OK)
                    emit tabNoteAccepted(requestId, tab);
                else
                    emit tabNoteRejected(requestId, status, text, tab);
            }
        }
        // A close that asks first waits for this (TerminalTabs.qml).
        if (!announced && !wasKnown && tabNoteKnown(tabId))
            emit tabNoteChanged(tabId);
    });
    connect(DaemonClient::instance(), &DaemonClient::noteMigrated,
            this, &SessionManagerBackend::_noteMigrated);
    connect(DaemonClient::instance(), &DaemonClient::disconnected, this, [this]() {
        _abandonTabNoteWrites();
        _adoptRequests.clear();   // their adoptions stay, for the next connection
        _tabNoteDeletes.clear();
        _forgetConnectionState();
        emit tabNotesReset();
    });

    // Handing a tab over to an AI tool. Queued as well, which also keeps them in
    // the order the daemon sent them, a new connection included.
    connect(DaemonClient::instance(), &DaemonClient::tabHandoverAsked,
            this, [this](const QVariantMap &received) {
        QVariantMap ask = received;
        for (const char *name : { "askerTitle", "askerAi", "targetTitle",
                                  "targetCommand", "targetFolder", "reason" }) {
            const QString key = QString::fromLatin1(name);
            ask.insert(key, visibleText(received.value(key).toString()));
        }
        // Never longer than the daemon gives any ask.
        const uint secondsLeft = qMin<uint>(received.value(QStringLiteral("secondsLeft")).toUInt(),
                                            TAB_HANDOVER_ASK_MS / 1000);
        ask.insert(QStringLiteral("secondsLeft"), secondsLeft);
        _asksShown.insert(received.value(QStringLiteral("askId")).toUInt());
        emit handoverAsked(ask);
        _bounceDock(static_cast<int>(secondsLeft) * 1000);
    }, Qt::QueuedConnection);
    connect(DaemonClient::instance(), &DaemonClient::tabHandoverGrouped,
            this, &SessionManagerBackend::handoverGrouped, Qt::QueuedConnection);
    connect(DaemonClient::instance(), &DaemonClient::tabHandoverDone,
            this, [this](quint32 askId, quint8 outcome) {
        if (_asksShown.remove(askId))
            emit handoverDone(askId, outcome);
    }, Qt::QueuedConnection);
    connect(DaemonClient::instance(), &DaemonClient::paneAskAnswered,
            this, &SessionManagerBackend::askAnsweredRemotely, Qt::QueuedConnection);
    connect(DaemonClient::instance(), &DaemonClient::tabHandoverState,
            this, [this](const QVariantList &rows) {
        QVariantMap handovers, owners;
        QSet<QString> openedByOwner;
        for (const QVariant &v : rows) {
            const QVariantMap row = v.toMap();
            const QString target = row.value(QStringLiteral("target")).toString();
            handovers.insert(target, visibleText(row.value(QStringLiteral("ownerTitle")).toString()));
            owners.insert(target, row.value(QStringLiteral("owner")).toString());
            if (row.value(QStringLiteral("opened")).toBool()) openedByOwner.insert(target);
        }
        _openedByOwner = openedByOwner;
        _takenBack.removeIf([&owners](const QString &target) { return !owners.contains(target); });
        // A handover new since the last list is one made now, the first list of
        // a connection holding those made before. From a daemon that tells no
        // link, it is all this app sees of a tab opened with a task for its
        // opener, which such a daemon tells (TAB_LINK_TASK).
        QStringList madeNow;
        if (!std::exchange(_handoversUnseen, false) && !daemonTellsLinks()) {
            for (auto it = owners.cbegin(); it != owners.cend(); ++it)
                if (_handoverOwners.value(it.key()) != it.value())
                    madeNow.append(it.key());
        }
        if (handovers != _handovers || owners != _handoverOwners) {
            _handovers = handovers;
            _handoverOwners = owners;
            emit handoversChanged();
        }
        for (const QString &target : std::as_const(madeNow))
            emit tabLinked(owners.value(target).toString(), target);
    }, Qt::QueuedConnection);
    connect(DaemonClient::instance(), &DaemonClient::connected,
            this, &SessionManagerBackend::_forgetHandovers, Qt::QueuedConnection);
    connect(DaemonClient::instance(), &DaemonClient::disconnected,
            this, &SessionManagerBackend::_forgetHandovers, Qt::QueuedConnection);
    connect(qGuiApp, &QGuiApplication::focusWindowChanged, this, [this](QWindow *window) {
        if (window)
            _lastActiveWindow = window;
    });

    connect(DaemonClient::instance(), &DaemonClient::listResult,
            this, [this](const QList<DaemonSessionInfo> &sessions) {
        QVariantList result;
        for (const auto &s : sessions) {
            QVariantMap entry;
            entry["sessionId"] = QString::fromLatin1(s.sessionId);
            entry["alive"] = s.alive;
            entry["hasClient"] = s.hasClient;
            result.append(entry);
        }
        emit sessionsListed(result);
    });
}

void SessionManagerBackend::queryDaemonSessions()
{
    if (!DaemonClient::instance()->isConnected()) {
        if (!DaemonClient::instance()->connectToDaemon()) {
            // Daemon unreachable — emit empty list so QML doesn't hang
            emit sessionsListed(QVariantList());
            return;
        }
    }
    DaemonClient::instance()->sendList();
}

void SessionManagerBackend::destroyDaemonSession(const QString &uuid)
{
    DaemonClient::instance()->sendDestroy(uuid.toLatin1());
}

void SessionManagerBackend::sendNotePrefs(bool confirmNoteDeletion)
{
    DaemonClient::instance()->sendNotePrefs(confirmNoteDeletion ? NOTE_PREF_CONFIRM_DELETE : 0);
}

void SessionManagerBackend::sendTabPrefs(bool aiMayAnswerPrompts, bool aiNudges, bool aiAnswerAutomatically,
                                         bool aiMaySendToTabs, bool aiMayCloseTabs, bool aiMayCloseAnyTab,
                                         bool aiAllowOutsideTools, bool aiMayChangeProfiles, int quietNoticeSeconds)
{
    const quint16 quiet = static_cast<quint16>(qBound(0, quietNoticeSeconds, int(TAB_QUIET_NOTICE_MAX_SECS)));
    DaemonClient::instance()->sendTabPrefs((aiMayAnswerPrompts ? TAB_PREF_AI_MAY_TYPE : 0) |
                                           (aiNudges ? TAB_PREF_NUDGE : 0) |
                                           (aiAnswerAutomatically ? TAB_PREF_AUTO_ANSWER : 0) |
                                           (aiMaySendToTabs ? TAB_PREF_AI_MAY_SEND : 0) |
                                           (aiMayCloseTabs ? TAB_PREF_AI_MAY_CLOSE : 0) |
                                           // Sent as saved, like the automatic answering above:
                                           // the daemon lets it count only with the switch before
                                           // it, and a paired device shows the saved value.
                                           (aiMayCloseAnyTab ? TAB_PREF_AI_MAY_CLOSE_ANY : 0) |
                                           (aiAllowOutsideTools ? TAB_PREF_OUTSIDE_TOOLS : 0) |
                                           (aiMayChangeProfiles ? TAB_PREF_AI_PROFILES : 0),
                                           quiet);
}

QVariantList SessionManagerBackend::tabAnswerDefaultRules() const
{
    // Every row is wording read off the real program's screen. `question` is a
    // phrase the question contains, `answer` the option as its label starts.
    //
    // `apart` says the program sets a paragraph of its own between that question
    // and the list of options, so the question has to be looked for one paragraph
    // further up. It is off for every other row on purpose: what stands over a
    // prompt is otherwise the AI's own output, and a row that read it could be
    // made to answer a question that is not on this list at all. Measured, screen
    // by screen, against captures of each program; a row the person writes
    // themselves is a plain one.
    struct Row { const char *id; const char *question; const char *answer; bool enabled; bool apart; };
    static const Row kRows[] = {
        // Asked once, answered once.
        { "claude.proceed",     "Do you want to proceed?",                     "Yes",              true,  false },
        { "claude.edit",        "Do you want to make this edit",               "Yes",              true,  false },
        { "claude.create",      "Do you want to create",                       "Yes",              true,  false },
        { "codex.tool",         "MCP server to run tool",                      "Allow",            true,  true  },
        { "copilot.command",    "Do you want to run this command?",            "Yes",              true,  false },
        { "copilot.tool",       "Do you want to use this tool?",               "Yes",              true,  false },
        { "antigravity.command","Run this command?",                           "Yes, run command", true,  false },
        { "antigravity.tool",   "Allow calling this tool?",                    "Yes, allow tool call", true, false },
        // Asked when a tool starts in a folder; without an answer it never starts.
        { "codex.trust",        "Trust this folder?",                          "Trust and continue", true, false },
        { "copilot.trust",      "Do you trust the files in this folder?",      "Yes",              true,  false },
        { "gemini.trust",       "Do you trust the files in this folder?",      "Trust folder",     true,  true  },
        { "antigravity.trust",  "Do you trust the contents of this project?",  "Yes, I trust this folder", true, true },
        // Remembered answers: listed so they can be allowed, not allowed as shipped.
        { "codex.tool.session", "MCP server to run tool",                      "Allow for this session",   false, true  },
        { "copilot.command.always", "Do you want to run this command?",        "Yes, and don't ask again", false, false },
        { "antigravity.command.always", "Run this command?",
          "Yes, and always allow in this conversation", false, false },
    };
    QVariantList out;
    for (const Row &row : kRows) {
        QVariantMap m;
        m.insert(QStringLiteral("id"), QString::fromLatin1(row.id));
        m.insert(QStringLiteral("question"), QString::fromLatin1(row.question));
        m.insert(QStringLiteral("answer"), QString::fromLatin1(row.answer));
        m.insert(QStringLiteral("enabled"), row.enabled);
        m.insert(QStringLiteral("setApart"), row.apart);
        out.append(m);
    }
    return out;
}

void SessionManagerBackend::sendTabAnswerRules(const QVariantList &rules, bool answerMcp)
{
    // [2B count] count x { [2B len][question][2B len][answer][1B flags] }, ticked rows only.
    // A row the wire cannot carry is left out rather than cut short: half a
    // phrase would match questions the person never listed.
    QByteArray rows;
    quint16 count = 0;
    for (const QVariant &v : rules) {
        const QVariantMap m = v.toMap();
        if (!m.value(QStringLiteral("enabled")).toBool()) continue;
        QByteArray question, answer;
        if (!ruleTextForWire(m.value(QStringLiteral("question")).toString(), question) ||
            !ruleTextForWire(m.value(QStringLiteral("answer")).toString(), answer))
            continue;
        if (count == TAB_RULES_MAX) break;
        appendU16(rows, static_cast<quint16>(question.size()));
        rows.append(question);
        appendU16(rows, static_cast<quint16>(answer.size()));
        rows.append(answer);
        quint8 flags = tabRuleAiFlags(m.value(QStringLiteral("id")).toString());
        if (m.value(QStringLiteral("setApart")).toBool()) flags |= TAB_RULE_SET_APART;
        if (!answerMcp) flags |= TAB_RULE_NOT_MCP;
        rows.append(static_cast<char>(flags));
        ++count;
    }
    QByteArray payload;
    appendU16(payload, count);
    payload.append(rows);
    DaemonClient::instance()->sendTabRules(payload);
}

void SessionManagerBackend::sendTabRuleList(const QVariantList &rules)
{
    // [2B count] count x { [2B len][id][2B len][question][2B len][answer][1B flags] },
    // every row, ticked or not, in the person's order. Left out, rather than cut
    // short: a row the wire cannot carry, as above; a row whose id an earlier row
    // has, since the first row with an id is the one a paired device names by it;
    // and every row past the first TAB_RULE_LIST_MAX.
    QByteArray rows;
    quint16 count = 0;
    QSet<QByteArray> ids;
    for (const QVariant &v : rules) {
        const QVariantMap m = v.toMap();
        // As the settings hold it, never cleaned: a paired device names the row by it.
        const QByteArray id = m.value(QStringLiteral("id")).toString().toUtf8();
        if (ids.contains(id)) continue;
        ids.insert(id);
        QByteArray question, answer;
        if (!ruleFieldFits(id, TAB_RULE_ID_MAX) ||
            !ruleTextForWire(m.value(QStringLiteral("question")).toString(), question) ||
            !ruleTextForWire(m.value(QStringLiteral("answer")).toString(), answer))
            continue;
        if (count == TAB_RULE_LIST_MAX) break;
        appendU16(rows, static_cast<quint16>(id.size()));
        rows.append(id);
        appendU16(rows, static_cast<quint16>(question.size()));
        rows.append(question);
        appendU16(rows, static_cast<quint16>(answer.size()));
        rows.append(answer);
        quint8 flags = tabRuleAiFlags(QString::fromUtf8(id));
        if (m.value(QStringLiteral("setApart")).toBool()) flags |= TAB_RULE_SET_APART;
        if (m.value(QStringLiteral("enabled")).toBool())  flags |= TAB_RULE_ENABLED;
        rows.append(static_cast<char>(flags));
        ++count;
    }
    QByteArray payload;
    appendU16(payload, count);
    payload.append(rows);
    DaemonClient::instance()->sendTabRuleList(payload);
}

void SessionManagerBackend::answerTabOpen(uint requestId, int status, const QString &sessionId,
                                          const QString &tabId)
{
    DaemonClient::instance()->sendTabOpenResponse(static_cast<quint32>(requestId),
                                                  static_cast<quint8>(status), sessionId, tabId);
}

void SessionManagerBackend::answerPaneOpen(uint requestId, int status, const QString &sessionId,
                                           const QString &tabId)
{
    DaemonClient::instance()->sendPaneOpenResponse(static_cast<quint32>(requestId),
                                                   static_cast<quint8>(status), sessionId, tabId);
}

void SessionManagerBackend::answerPaneArrange(uint requestId, int status)
{
    DaemonClient::instance()->sendPaneArrangeResponse(static_cast<quint32>(requestId),
                                                      static_cast<quint8>(status));
}

bool SessionManagerBackend::answerTabAction(uint requestId, int status, const QVariantMap &result)
{
    // Out of a byte's range is no status: DaemonClient sends it as TAB_ACTION_FAILED.
    const quint8 wire = status >= 0 && status <= 0xff ? static_cast<quint8>(status) : quint8(0xff);
    return DaemonClient::instance()->sendTabActionResponse(static_cast<quint32>(requestId), wire, result);
}

QVariantMap SessionManagerBackend::tabActionValues() const
{
    return {
        {QStringLiteral("actions"), QVariantMap{
            {QStringLiteral("renameTab"), int(TAB_ACTION_RENAME_TAB)},
            {QStringLiteral("renamePane"), int(TAB_ACTION_RENAME_PANE)},
            {QStringLiteral("resizeWindow"), int(TAB_ACTION_RESIZE_WINDOW)},
            {QStringLiteral("showTab"), int(TAB_ACTION_SHOW_TAB)},
            {QStringLiteral("moveTab"), int(TAB_ACTION_MOVE_TAB)},
        }},
        {QStringLiteral("facts"), QVariantMap{
            {QStringLiteral("ownsPane"), int(TAB_ACTION_FACT_OWNS_PANE)},
            {QStringLiteral("ownsTab"), int(TAB_ACTION_FACT_OWNS_TAB)},
            {QStringLiteral("ownPane"), int(TAB_ACTION_FACT_OWN_PANE)},
            {QStringLiteral("ownTab"), int(TAB_ACTION_FACT_OWN_TAB)},
        }},
        {QStringLiteral("statuses"), QVariantMap{
            {QStringLiteral("ok"), int(TAB_ACTION_OK)},
            {QStringLiteral("noSession"), int(TAB_ACTION_NO_SESSION)},
            {QStringLiteral("tabChanged"), int(TAB_ACTION_TAB_CHANGED)},
            {QStringLiteral("notYours"), int(TAB_ACTION_NOT_YOURS)},
            {QStringLiteral("notAllowed"), int(TAB_ACTION_NOT_ALLOWED)},
            {QStringLiteral("failed"), int(TAB_ACTION_FAILED)},
            {QStringLiteral("refused"), int(TAB_ACTION_REFUSED)},
        }},
        {QStringLiteral("limits"), QVariantMap{
            {QStringLiteral("nameMax"), int(TAB_OPEN_MAX_TITLE)},
            {QStringLiteral("windowMinWidth"), int(WINDOW_MIN_WIDTH)},
            {QStringLiteral("windowMinHeight"), int(WINDOW_MIN_HEIGHT)},
            {QStringLiteral("windowMaxSide"), int(WINDOW_MAX_SIDE)},
        }},
    };
}

void SessionManagerBackend::answerProfile(uint requestId, int status, const QString &text)
{
    DaemonClient::instance()->sendProfileResponse(static_cast<quint32>(requestId), static_cast<quint8>(status),
                                                  text);
}

bool SessionManagerBackend::answerBrowser(uint requestId, int status, const QVariantMap &result)
{
    // Out of a byte's range is no status: DaemonClient sends it as BROWSER_FAILED.
    const quint8 wire = status >= 0 && status <= 0xff ? static_cast<quint8>(status) : quint8(0xff);
    return DaemonClient::instance()->sendBrowserResponse(static_cast<quint32>(requestId), wire, result);
}

QVariantMap SessionManagerBackend::browserActions() const
{
    return {
        {QStringLiteral("open"), int(BROWSER_OPEN)},
        {QStringLiteral("list"), int(BROWSER_LIST)},
        {QStringLiteral("navigate"), int(BROWSER_NAVIGATE)},
        {QStringLiteral("read"), int(BROWSER_READ)},
        {QStringLiteral("click"), int(BROWSER_CLICK)},
        {QStringLiteral("type"), int(BROWSER_TYPE)},
        {QStringLiteral("press"), int(BROWSER_PRESS)},
        {QStringLiteral("wait"), int(BROWSER_WAIT)},
        {QStringLiteral("eval"), int(BROWSER_EVAL)},
        {QStringLiteral("console"), int(BROWSER_CONSOLE)},
        {QStringLiteral("screenshot"), int(BROWSER_SCREENSHOT)},
        {QStringLiteral("scroll"), int(BROWSER_SCROLL)},
        {QStringLiteral("viewport"), int(BROWSER_VIEWPORT)},
        {QStringLiteral("select"), int(BROWSER_SELECT)},
        {QStringLiteral("close"), int(BROWSER_CLOSE)},
        {QStringLiteral("ask"), int(BROWSER_ASK)},
        {QStringLiteral("dialog"), int(BROWSER_DIALOG)},
        {QStringLiteral("upload"), int(BROWSER_UPLOAD)},
        {QStringLiteral("link"), int(BROWSER_LINK)},
        {QStringLiteral("save"), int(BROWSER_SAVE)},
    };
}

QVariantMap SessionManagerBackend::browserAskLimits() const
{
    return {
        {QStringLiteral("reasonMax"), int(TAB_HANDOVER_REASON_MAX)},
        {QStringLiteral("cooldownMs"), TAB_HANDOVER_DENY_COOLDOWN_MS},
    };
}

QVariantMap SessionManagerBackend::simulatorActions() const
{
    return {
        {QStringLiteral("open"), int(SIMULATOR_OPEN)},
        {QStringLiteral("list"), int(SIMULATOR_LIST)},
        {QStringLiteral("close"), int(SIMULATOR_CLOSE)},
        {QStringLiteral("ask"), int(SIMULATOR_ASK)},
        {QStringLiteral("screenshot"), int(SIMULATOR_SCREENSHOT)},
        {QStringLiteral("tap"), int(SIMULATOR_TAP)},
        {QStringLiteral("swipe"), int(SIMULATOR_SWIPE)},
        {QStringLiteral("longPress"), int(SIMULATOR_LONG_PRESS)},
        {QStringLiteral("appearance"), int(SIMULATOR_APPEARANCE)},
        {QStringLiteral("type"), int(SIMULATOR_TYPE)},
        {QStringLiteral("press"), int(SIMULATOR_PRESS)},
        {QStringLiteral("device"), int(SIMULATOR_DEVICE)},
        {QStringLiteral("show"), int(SIMULATOR_SHOW)},
        {QStringLiteral("borrow"), int(SIMULATOR_BORROW)},
        {QStringLiteral("shareReply"), int(SIMULATOR_SHARE_REPLY)},
        {QStringLiteral("shareStatus"), int(SIMULATOR_SHARE_STATUS)},
        {QStringLiteral("return"), int(SIMULATOR_RETURN)},
        {QStringLiteral("audioInput"), int(SIMULATOR_AUDIO_INPUT)},
        {QStringLiteral("settings"), int(SIMULATOR_SETTINGS)},
        {QStringLiteral("performance"), int(SIMULATOR_PERFORMANCE)},
        {QStringLiteral("app"), int(SIMULATOR_APP)},
        {QStringLiteral("load"), int(SIMULATOR_LOAD)},
    };
}

bool SessionManagerBackend::sendCrtPlusNotice(const QString &sessionId, const QString &text)
{
    return DaemonClient::instance()->sendTabNotice(sessionId, text);
}

QVariantMap SessionManagerBackend::simulatorLimits() const
{
    return {
        {QStringLiteral("maxGestureMs"), int(SIMULATOR_MAX_GESTURE_MS)},
        {QStringLiteral("typeMaxChars"), int(SIMULATOR_TYPE_MAX_CHARS)},
        {QStringLiteral("keyMaxTimes"), int(SIMULATOR_KEY_MAX_TIMES)},
        {QStringLiteral("shareWaitMaxMinutes"), SIMULATOR_SHARE_WAIT_MAX_MINUTES},
    };
}

QVariantMap SessionManagerBackend::fileActions() const
{
    return {
        {QStringLiteral("open"), int(FILE_OPEN)},
        {QStringLiteral("list"), int(FILE_LIST)},
        {QStringLiteral("close"), int(FILE_CLOSE)},
        {QStringLiteral("ask"), int(FILE_ASK)},
        {QStringLiteral("read"), int(FILE_READ)},
        {QStringLiteral("show"), int(FILE_SHOW)},
        {QStringLiteral("edit"), int(FILE_EDIT)},
        {QStringLiteral("save"), int(FILE_SAVE)},
        {QStringLiteral("reload"), int(FILE_RELOAD)},
        {QStringLiteral("set"), int(FILE_SET)},
    };
}

QVariantMap SessionManagerBackend::paneTabActions() const
{
    return {
        {QStringLiteral("list"), int(PANE_TAB_LIST)},
        {QStringLiteral("show"), int(PANE_TAB_SHOW)},
        {QStringLiteral("resize"), int(PANE_TAB_RESIZE)},
        {QStringLiteral("close"), int(PANE_TAB_CLOSE)},
        {QStringLiteral("move"), int(PANE_TAB_MOVE)},
        {QStringLiteral("listAll"), int(PANE_LIST)},
        {QStringLiteral("orchestrator"), int(PANE_ORCHESTRATOR)},
    };
}

QVariantMap SessionManagerBackend::fileLimits() const
{
    return {
        {QStringLiteral("readDefaultChars"), int(FILE_READ_DEFAULT_CHARS)},
        {QStringLiteral("readMaxChars"), int(FILE_READ_MAX_CHARS)},
    };
}

QVariantMap SessionManagerBackend::browserStatuses() const
{
    return {
        {QStringLiteral("ok"), int(BROWSER_OK)},
        {QStringLiteral("noApp"), int(BROWSER_NO_APP)},
        {QStringLiteral("noOrigin"), int(BROWSER_NO_ORIGIN)},
        {QStringLiteral("noPane"), int(BROWSER_NO_PANE)},
        {QStringLiteral("notHandedOver"), int(BROWSER_NOT_HANDED_OVER)},
        {QStringLiteral("notAllowed"), int(BROWSER_NOT_ALLOWED)},
        {QStringLiteral("failed"), int(BROWSER_FAILED)},
        {QStringLiteral("timeout"), int(BROWSER_TIMEOUT)},
        {QStringLiteral("refused"), int(BROWSER_REFUSED)},
    };
}

void SessionManagerBackend::refusePaneClose(const QString &sessionId)
{
    DaemonClient::instance()->sendWindowControlRefused(WINDOW_CONTROL_CLOSE_PANE, sessionId,
                                                       WINDOW_CONTROL_REFUSED_LAST_WINDOW);
}

static void refuseClose(const QString &sessionId, bool wholeTab, uint8_t reason)
{
    DaemonClient::instance()->sendWindowControlRefused(
        wholeTab ? WINDOW_CONTROL_CLOSE_TAB : WINDOW_CONTROL_CLOSE_PANE, sessionId, reason);
}

void SessionManagerBackend::refuseCloseTabChanged(const QString &sessionId, bool wholeTab)
{
    refuseClose(sessionId, wholeTab, WINDOW_CONTROL_REFUSED_TAB_CHANGED);
}

void SessionManagerBackend::refuseCloseNotOpened(const QString &sessionId, bool wholeTab)
{
    refuseClose(sessionId, wholeTab, WINDOW_CONTROL_REFUSED_NOT_OPENED);
}

void SessionManagerBackend::refuseCloseNotAllowed(const QString &sessionId, bool wholeTab)
{
    refuseClose(sessionId, wholeTab, WINDOW_CONTROL_REFUSED_NOT_ALLOWED);
}

void SessionManagerBackend::refuseCloseUnsaved(const QString &sessionId)
{
    // 0 is none of WINDOW_CONTROL_REFUSED_*: the daemon answers any reason it
    // does not know with TAB_CLOSE_UNKNOWN, "it was still open a moment later".
    // The reasons it knows would tell the tool something untrue.
    DaemonClient::instance()->sendWindowControlRefused(WINDOW_CONTROL_CLOSE_TAB, sessionId, 0);
}

void SessionManagerBackend::publishPaneAiSession(const QString &paneSessionId, const QVariant &aiSession,
                                                 bool running, double keptSinceMs)
{
    // [36B session_id][1B flags], then with PANE_AI_PRESENT
    // [1B len][program][1B len][ai_id][2B len][folder][8B kept_since_ms].
    if (!DaemonClient::isLowercaseUuid(paneSessionId)) return;
    const QVariantMap session = aiSession.toMap();
    QByteArray fields;
    QByteArray payload = paneSessionId.toLatin1();
    if (appendAiSession(fields, session)) {
        quint8 flags = PANE_AI_PRESENT;
        if (running) flags |= PANE_AI_RUNNING;
        if (!session.value(QStringLiteral("resumeCommand")).toString().isEmpty()) flags |= PANE_AI_RESUMABLE;
        payload.append(static_cast<char>(flags));
        payload.append(fields);
        appendU64(payload, msForWire(keptSinceMs));
    } else {
        payload.append('\0');   // none
    }
    DaemonClient::instance()->sendPaneAiSession(payload);
}

void SessionManagerBackend::publishPaneAiAsk(const QString &paneSessionId, const QVariant &change)
{
    // [36B session_id][1B present], then with present 1 the old session and the
    // new, each [1B len][program][1B len][ai_id][2B len][folder].
    if (!DaemonClient::isLowercaseUuid(paneSessionId)) return;
    const QVariantMap asked = change.toMap();
    QByteArray sessions;
    const bool present = appendAiSession(sessions, asked.value(QStringLiteral("old")).toMap()) &&
                         appendAiSession(sessions, asked.value(QStringLiteral("new")).toMap());
    QByteArray payload = paneSessionId.toLatin1();
    payload.append(static_cast<char>(present ? 1 : 0));
    if (present) payload.append(sessions);
    DaemonClient::instance()->sendPaneAiAsk(payload);
}

void SessionManagerBackend::publishClosedTabs(const QVariantList &entries)
{
    // [2B count] count x { [36B closed_id][1B kind][8B closed_at_ms][2B count]
    //                      [2B len][title][2B len][folder][1B len][program] },
    // newest first. Left out: a row of a kind the list does not have; one
    // without a lowercase uuid id, or with the id of a row before it, since a
    // remote client names a row by its id; every row past the first
    // CLOSED_TABS_MAX carried.
    QByteArray rows;
    quint16 count = 0;
    QSet<QString> ids;
    for (const QVariant &v : entries) {
        if (count == CLOSED_TABS_MAX) break;
        const QVariantMap m = v.toMap();
        const QString id = m.value(QStringLiteral("closedId")).toString();
        const quint8 kind = closedTabKind(m.value(QStringLiteral("kind")).toString());
        if (kind == 0 || !DaemonClient::isLowercaseUuid(id) || ids.contains(id)) continue;
        ids.insert(id);
        const double held = m.value(QStringLiteral("count")).toDouble();
        const quint16 n = kind == CLOSED_TAB_KIND_PANE || !(held >= 1) ? 1
                        : held >= 65535 ? 65535 : static_cast<quint16>(held);
        const QByteArray title = appTextForWire(m.value(QStringLiteral("title")).toString(),
                                                static_cast<int>(TAB_LIST_TEXT_MAX));
        const QByteArray folder = appTextForWire(m.value(QStringLiteral("folder")).toString(),
                                                 static_cast<int>(TAB_OPEN_MAX_FOLDER));
        const QString program = m.value(QStringLiteral("program")).toString();
        const QByteArray programBytes = aiProgramFits(program) ? program.toLatin1() : QByteArray();
        rows.append(id.toLatin1());
        rows.append(static_cast<char>(kind));
        appendU64(rows, msForWire(m.value(QStringLiteral("closedAt")).toDouble()));
        appendU16(rows, n);
        appendU16(rows, static_cast<quint16>(title.size()));
        rows.append(title);
        appendU16(rows, static_cast<quint16>(folder.size()));
        rows.append(folder);
        rows.append(static_cast<char>(programBytes.size()));
        rows.append(programBytes);
        ++count;
    }
    QByteArray payload;
    appendU16(payload, count);
    payload.append(rows);
    DaemonClient::instance()->sendClosedTabs(payload);
}

void SessionManagerBackend::publishBrowserPanes(const QVariantList &panes)
{
    // [2B count] count x { [36B browser_id][36B tab_id][36B session_id]
    //                      [1B flags][2B len][url][2B len][title] }
    // Left out, as publishClosedTabs() leaves rows out: a pane without a
    // lowercase uuid id, or with the id of a pane before it, since a remote
    // client names a pane by its id; one without a lowercase uuid tab; every
    // pane past the first BROWSER_PANES_MAX carried.
    QByteArray rows;
    quint16 count = 0;
    QSet<QString> ids;
    for (const QVariant &v : panes) {
        if (count == BROWSER_PANES_MAX) break;
        const QVariantMap m = v.toMap();
        const QString id = m.value(QStringLiteral("browserId")).toString();
        const QString tabId = m.value(QStringLiteral("tabId")).toString();
        if (!DaemonClient::isLowercaseUuid(id) || ids.contains(id) || !DaemonClient::isLowercaseUuid(tabId))
            continue;
        ids.insert(id);
        const QString sessionId = m.value(QStringLiteral("sessionId")).toString();
        const QByteArray url = remoteBrowserUrlBytes(m.value(QStringLiteral("url")).toString());
        const QByteArray title = appTextForWire(m.value(QStringLiteral("title")).toString(),
                                                static_cast<int>(TAB_LIST_TEXT_MAX));
        rows.append(id.toLatin1());
        rows.append(tabId.toLatin1());
        rows.append(DaemonClient::isLowercaseUuid(sessionId) ? sessionId.toLatin1()
                                                             : QByteArray(static_cast<int>(SESSION_ID_LEN), '\0'));
        rows.append(static_cast<char>(m.value(QStringLiteral("ai")).toBool() ? BROWSER_PANE_AI : 0));
        appendU16(rows, static_cast<quint16>(url.size()));
        rows.append(url);
        appendU16(rows, static_cast<quint16>(title.size()));
        rows.append(title);
        ++count;
    }
    QByteArray payload;
    appendU16(payload, count);
    payload.append(rows);
    DaemonClient::instance()->sendBrowserPanes(payload);
}

// The nodes of `folder`'s children, in pre-order, each after the folder
// holding it, as publishBrowsingData() sends them, one entry each; `parent`
// is the folder's place in the list, BROWSING_TOP_LEVEL for the root's
// children. A folder left out leaves out all it holds.
static void appendBrowsingNodes(QList<QByteArray> &nodes, QSet<QByteArray> &ids, const QVariantMap &folder,
                                quint16 parent)
{
    const QVariantList children = folder.value(QStringLiteral("children")).toList();
    for (const QVariant &v : children) {
        if (static_cast<size_t>(nodes.size()) == BROWSING_NODES_MAX) return;
        const QVariantMap m = v.toMap();
        // A character past Latin-1 becomes '?', which no id holds.
        const QByteArray id = m.value(QStringLiteral("id")).toString().toLatin1();
        const QString type = m.value(QStringLiteral("type")).toString();
        const bool isFolder = type == QLatin1String("folder");
        if (!browsing_id_ok(reinterpret_cast<const uint8_t *>(id.constData()), static_cast<size_t>(id.size()))
                || ids.contains(id) || (!isFolder && type != QLatin1String("bookmark")))
            continue;
        const QByteArray url = isFolder ? QByteArray()
                                        : remoteBrowserUrlBytes(m.value(QStringLiteral("url")).toString());
        if (!isFolder && url.isEmpty()) continue;
        ids.insert(id);
        const QByteArray text = appTextForWire(m.value(isFolder ? QStringLiteral("name")
                                                                : QStringLiteral("title")).toString(),
                                               static_cast<int>(TAB_LIST_TEXT_MAX));
        QByteArray node;
        node.append(static_cast<char>(isFolder ? BROWSING_NODE_FOLDER : BROWSING_NODE_BOOKMARK));
        appendU16(node, parent);
        node.append(static_cast<char>(id.size()));
        node.append(id);
        appendU16(node, static_cast<quint16>(text.size()));
        node.append(text);
        appendU16(node, static_cast<quint16>(url.size()));
        node.append(url);
        const quint16 place = static_cast<quint16>(nodes.size());
        nodes.append(node);
        if (isFolder) appendBrowsingNodes(nodes, ids, m, place);
    }
}

void SessionManagerBackend::publishBrowsingData(const QVariantList &history, const QVariantMap &bookmarks)
{
    // [2B history_count] history_count x { [2B len][url][2B len][title] }
    // [2B node_count] node_count x { [1B kind][2B parent][1B len][id]
    //                                [2B len][text][2B len][url] }
    QList<QByteArray> visits;
    qsizetype size = 2 + 2;
    for (const QVariant &v : history) {
        if (static_cast<size_t>(visits.size()) == BROWSING_HISTORY_MAX) break;
        const QVariantMap m = v.toMap();
        const QByteArray url = remoteBrowserUrlBytes(m.value(QStringLiteral("url")).toString());
        if (url.isEmpty()) continue;
        const QByteArray title = appTextForWire(m.value(QStringLiteral("title")).toString(),
                                                static_cast<int>(TAB_LIST_TEXT_MAX));
        QByteArray visit;
        appendU16(visit, static_cast<quint16>(url.size()));
        visit.append(url);
        appendU16(visit, static_cast<quint16>(title.size()));
        visit.append(title);
        size += visit.size();
        visits.append(visit);
    }
    QList<QByteArray> nodes;
    QSet<QByteArray> ids;
    appendBrowsingNodes(nodes, ids, bookmarks, BROWSING_TOP_LEVEL);
    for (const QByteArray &node : std::as_const(nodes)) size += node.size();
    // At most BROWSING_DATA_MAX bytes, which the daemon drops past: the
    // oldest pages go first, then the last nodes. Each node's folder comes
    // before it, so taking from the end never leaves one without its folder.
    while (size > static_cast<qsizetype>(BROWSING_DATA_MAX) && !visits.isEmpty())
        size -= visits.takeLast().size();
    while (size > static_cast<qsizetype>(BROWSING_DATA_MAX) && !nodes.isEmpty())
        size -= nodes.takeLast().size();
    QByteArray payload;
    payload.reserve(size);
    appendU16(payload, static_cast<quint16>(visits.size()));
    for (const QByteArray &visit : std::as_const(visits)) payload.append(visit);
    appendU16(payload, static_cast<quint16>(nodes.size()));
    for (const QByteArray &node : std::as_const(nodes)) payload.append(node);
    DaemonClient::instance()->sendBrowsingData(payload);
}

int SessionManagerBackend::browsingHistoryMax() const
{
    return static_cast<int>(BROWSING_HISTORY_MAX);
}

void SessionManagerBackend::publishWebSettings(const QString &homePage, const QString &searchEngine,
                                               int zoomPercent, bool blockAds)
{
    // [2B len][home_page][1B len][search_engine][2B zoom_percent][1B flags]
    const QByteArray home = remoteBrowserUrlBytes(homePage);
    // In UTF-8 a character past ASCII is bytes of 0x80 and up, which no key holds.
    QByteArray engine = searchEngine.toUtf8();
    if (!web_search_engine_ok(reinterpret_cast<const uint8_t *>(engine.constData()),
                              static_cast<size_t>(engine.size())))
        engine = QByteArrayLiteral("duckduckgo");
    const int zoom = qBound(static_cast<int>(WEB_ZOOM_MIN_PERCENT), zoomPercent,
                            static_cast<int>(WEB_ZOOM_MAX_PERCENT));
    QByteArray payload;
    appendU16(payload, static_cast<quint16>(home.size()));
    payload.append(home);
    payload.append(static_cast<char>(engine.size()));
    payload.append(engine);
    appendU16(payload, static_cast<quint16>(zoom));
    payload.append(static_cast<char>(blockAds ? WEB_SETTINGS_BLOCK_ADS : 0));
    DaemonClient::instance()->sendWebSettings(payload);
}

QString SessionManagerBackend::remoteBrowserUrl(const QString &address) const
{
    return QString::fromLatin1(remoteBrowserUrlBytes(address));
}

bool SessionManagerBackend::publishChatFeed(const QString &sessionId, int kind, double epoch, double seq,
                                            const QString &json)
{
    return DaemonClient::instance()->sendChatFeed(sessionId, static_cast<quint8>(kind), static_cast<quint32>(epoch),
                                                  static_cast<quint32>(seq), json.toUtf8());
}

int SessionManagerBackend::chatBytes(const QString &json) const
{
    return static_cast<int>(json.toUtf8().size());
}

QString SessionManagerBackend::pastedPicture(const QString &name) const
{
    static const QRegularExpression plain(QStringLiteral("\\A[0-9a-f-]{36}\\.png\\z"));
    if (!plain.match(name).hasMatch()) return QString();
    const QString path = QDir::homePath() + kImagePasteFolder + name;
    struct stat st;
    if (lstat(QFile::encodeName(path).constData(), &st) != 0 || !S_ISREG(st.st_mode) || st.st_uid != getuid())
        return QString();
    return path;
}

void SessionManagerBackend::answerRemoteAction(uint requestId, int status)
{
    const quint8 wire = status >= 0 && status <= REMOTE_ACTION_UNKNOWN ? static_cast<quint8>(status)
                                                                       : static_cast<quint8>(REMOTE_ACTION_UNKNOWN);
    DaemonClient::instance()->sendRemoteActionResp(static_cast<quint32>(requestId), wire);
}

// Every handshake, before anything else hears of it (see the constructor).
void SessionManagerBackend::_onDaemonConnected()
{
    // Whatever was sent on an earlier connection is not going to be answered.
    // A disconnect said so already, but disconnectFromDaemon() says nothing.
    _abandonTabNoteWrites();
    _adoptRequests.clear();
    _tabNoteDeletes.clear();
    _forgetConnectionState();
    const bool supported = (DaemonClient::instance()->negotiatedCapabilities2() & CAP2_PANES) != 0;
    if (supported != _panesSupported) {
        _panesSupported = supported;
        emit panesSupportedChanged();
    }
    const bool notices = (DaemonClient::instance()->negotiatedCapabilities2() & CAP2_APP_NOTICE) != 0;
    if (notices != _noticesSupported) {
        _noticesSupported = notices;
        emit noticesSupportedChanged();
    }
    const QStringList waiting = _adoptions.keys();
    for (const QString &tabId : waiting)
        _queueAdoption(tabId);
    // The app's own asks outlast a connection: this daemon has not heard of them.
    for (const PaneAsk &ask : std::as_const(_paneAsks))
        _sendPaneAsk(ask);
    emit tabNotesReset();
}

// What only this connection knows: the tab notes it has answered for, and its
// adoptions under way. Nothing is held for a connection that has gone.
void SessionManagerBackend::_forgetConnectionState()
{
    ++_connectionSerial;
    _adoptTimer.stop();
    _adoptingHere.clear();
    _adoptQueue.clear();
    _adoptSentAt.clear();
    _adoptRefusals.clear();
    _tabNotesAnswered.clear();
    _holdAdoptionSources();
}

void SessionManagerBackend::_abandonTabNoteWrites()
{
    if (_tabNoteWrites.isEmpty()) return;
    QVariantList ids;
    for (auto it = _tabNoteWrites.cbegin(); it != _tabNoteWrites.cend(); ++it)
        ids.append(it.key());
    _tabNoteWrites.clear();
    emit tabNoteWritesAbandoned(ids);
}

quint32 SessionManagerBackend::_nextTabNoteRequest()
{
    // Never 0: that is the wire's "unsolicited push".
    if (++_tabNoteRequestSerial == 0) ++_tabNoteRequestSerial;
    return _tabNoteRequestSerial;
}

// True when it changed, and was announced.
bool SessionManagerBackend::_keepTabNote(const QString &tabId, const QString &text, quint32 revision)
{
    const auto it = _tabNotes.constFind(tabId);
    if (it != _tabNotes.cend() && it->text == text && it->revision == revision) return false;
    _tabNotes.insert(tabId, TabNote{text, revision});
    emit tabNoteChanged(tabId);
    return true;
}

bool SessionManagerBackend::tabNoteKnown(const QString &tabId) const
{
    if (!tabNotesAvailable() || !DaemonClient::isLowercaseUuid(tabId)) return true;
    return _tabNotesAnswered.contains(tabId) && !_adoptingHere.contains(tabId);
}

bool SessionManagerBackend::tabNotesAvailable() const
{
    auto *client = DaemonClient::instance();
    return client->isConnected() && (client->negotiatedCapabilities() & CAP_SESSION_NOTE)
           && (client->negotiatedCapabilities2() & CAP2_PANES);
}

QString SessionManagerBackend::tabNoteText(const QString &tabId) const
{
    return _tabNotes.value(tabId).text;
}

uint SessionManagerBackend::tabNoteRevision(const QString &tabId) const
{
    return _tabNotes.value(tabId).revision;
}

void SessionManagerBackend::fetchTabNote(const QString &tabId)
{
    if (!tabNotesAvailable() || !DaemonClient::isLowercaseUuid(tabId)) return;
    DaemonClient::instance()->sendSessionNote(tabId.toLatin1(), NOTE_OP_GET, NOTE_SCOPE_TAB,
                                              NOTE_REV_ANY, QString(), _nextTabNoteRequest());
}

uint SessionManagerBackend::writeTabNote(const QString &tabId, const QString &text,
                                         uint expectedRevision)
{
    if (!DaemonClient::isLowercaseUuid(tabId)) return 0;
    const quint32 requestId = _nextTabNoteRequest();
    if (!DaemonClient::instance()->sendSessionNote(tabId.toLatin1(), NOTE_OP_SET, NOTE_SCOPE_TAB,
                                                   static_cast<quint32>(expectedRevision), text,
                                                   requestId))
        return 0;
    _tabNoteWrites.insert(requestId, tabId);
    return requestId;
}

void SessionManagerBackend::deleteTabNote(const QString &tabId)
{
    _adoptions.remove(tabId);   // nothing left to adopt into
    _adoptQueue.removeAll(tabId);
    _adoptRefusals.remove(tabId);
    if (_adoptingHere.remove(tabId))
        _holdAdoptionSources();
    _tabNotesAnswered.remove(tabId);
    if (_tabNotes.remove(tabId))
        emit tabNoteChanged(tabId);
    if (!DaemonClient::isLowercaseUuid(tabId)) return;
    const quint32 requestId = _nextTabNoteRequest();
    if (DaemonClient::instance()->sendSessionNote(tabId.toLatin1(), NOTE_OP_DELETE, NOTE_SCOPE_TAB,
                                                  NOTE_REV_ANY, QString(), requestId))
        _tabNoteDeletes.insert(requestId);
}

void SessionManagerBackend::adoptTabNote(const QString &tabId, const QStringList &sources)
{
    if (!DaemonClient::isLowercaseUuid(tabId)) return;
    QStringList ids;
    for (const QString &id : sources) {
        if (ids.size() == static_cast<int>(TAB_ADOPT_MAX_SOURCES)) break;
        if (DaemonClient::isLowercaseUuid(id) && !ids.contains(id))
            ids.append(id);
    }
    if (ids.isEmpty()) return;
    _adoptions.insert(tabId, ids);
    _queueAdoption(tabId);
}

// The daemon takes 40 note writes a second from one connection and refuses the
// rest with NOTE_STORE_FAIL. Adoptions take at most half, so the note
// migrations of the panes a restore builds still fit beside them.
static constexpr int kAdoptionsPerSecond = 20;
static constexpr qint64 kPaceWindowMs = 1000;
// A refused adoption is tried again on the same connection: after 0.5 s, then
// 1, 2 and 4 s. After its fifth refusal it waits for the next connection.
static constexpr int kAdoptAttempts = 5;
static constexpr int kAdoptRetryMs = 500;

// Under way on this connection from now on, waiting its turn.
void SessionManagerBackend::_queueAdoption(const QString &tabId)
{
    if (!tabNotesAvailable()) return;   // waits for a connection that has tab notes
    if (_adoptingHere.contains(tabId)) return;   // sent, or about to be, with its sources as they are then
    _adoptingHere.insert(tabId);
    _adoptQueue.append(tabId);
    _holdAdoptionSources();
    _sendAdoptions();
}

// As many as the pace allows now; the timer sends the rest when it allows them.
void SessionManagerBackend::_sendAdoptions()
{
    const qint64 now = _clock.elapsed();
    while (!_adoptSentAt.isEmpty() && now - _adoptSentAt.first() >= kPaceWindowMs)
        _adoptSentAt.removeFirst();
    while (!_adoptQueue.isEmpty() && _adoptSentAt.size() < kAdoptionsPerSecond) {
        const QString tabId = _adoptQueue.takeFirst();
        const quint32 requestId = _nextTabNoteRequest();
        if (DaemonClient::instance()->sendTabAdopt(tabId, _adoptions.value(tabId), requestId)) {
            _adoptRequests.insert(requestId, tabId);
            _adoptSentAt.append(now);
        } else {
            _endAdoptionHere(tabId);
        }
    }
    if (!_adoptQueue.isEmpty() && !_adoptSentAt.isEmpty())
        _adoptTimer.start(static_cast<int>(_adoptSentAt.first() + kPaceWindowMs - now));
}

void SessionManagerBackend::_adoptionAnswered(const QString &tabId, quint8 status)
{
    if (!_adoptions.contains(tabId)) {   // its tab closed meanwhile
        _endAdoptionHere(tabId);
        return;
    }
    // Done, or never going to work -- except a store failure. Nothing moved
    // then: the daemon was too busy for it, or its store failed, so it is
    // tried again later, and on the next connection after its last attempt.
    if (status != NOTE_STORE_FAIL) {
        _adoptions.remove(tabId);
        _endAdoptionHere(tabId);
        return;
    }
    const int refusals = ++_adoptRefusals[tabId];
    if (refusals >= kAdoptAttempts) {
        _endAdoptionHere(tabId);
        return;
    }
    QTimer::singleShot(kAdoptRetryMs << (refusals - 1), this, [this, tabId, serial = _connectionSerial]() {
        if (serial != _connectionSerial || !_adoptingHere.contains(tabId) || _adoptQueue.contains(tabId)) return;
        _adoptQueue.append(tabId);
        _sendAdoptions();
    });
}

// No longer under way on this connection.
void SessionManagerBackend::_endAdoptionHere(const QString &tabId)
{
    _adoptQueue.removeAll(tabId);
    if (!_adoptingHere.remove(tabId)) return;
    _holdAdoptionSources();
}

// A pane has a copy of the note of `from` now. A tab still to take that note
// takes it from the pane instead: moving the note of `from` would leave the
// pane its copy. The record of `from` stays.
void SessionManagerBackend::_noteMigrated(const QString &from, const QString &to)
{
    if (!DaemonClient::isLowercaseUuid(to) || from == to) return;
    bool changed = false;
    for (auto it = _adoptions.begin(); it != _adoptions.end(); ++it) {
        QStringList &sources = it.value();
        const int at = sources.indexOf(from);
        if (at < 0) continue;
        if (sources.contains(to)) sources.removeAt(at);
        else sources[at] = to;
        changed = true;
    }
    if (changed) _holdAdoptionSources();
}

// A pane's note migration from a source that a tab is taking would copy the
// note before the tab moves it, leaving it in both; it waits for the tab.
void SessionManagerBackend::_holdAdoptionSources()
{
    QSet<QString> held;
    for (const QString &tabId : std::as_const(_adoptingHere))
        for (const QString &source : _adoptions.value(tabId))
            held.insert(source);
    DaemonClient::instance()->setHeldNoteSources(held);
}

void SessionManagerBackend::answerHandover(uint askId, bool allow)
{
    _asksShown.remove(askId);
    DaemonClient::instance()->sendTabHandoverAnswer(askId, allow);
}

uint SessionManagerBackend::showAskRemotely(const QVariantMap &ask)
{
    static const QHash<QString, int> kinds = {
        { QStringLiteral("browser"),   APP_ASK_BROWSER },
        { QStringLiteral("simulator"), APP_ASK_SIMULATOR },
        { QStringLiteral("file"),      APP_ASK_FILE },
        { QStringLiteral("share"),     APP_ASK_DEVICE },
    };
    const int kind = kinds.value(ask.value(QStringLiteral("kind")).toString());
    const int seconds = ask.value(QStringLiteral("secondsLeft")).toInt();
    if (kind == 0 || seconds <= 0) return 0;
    const uint id = ++_paneAsksMade;
    PaneAsk waiting { ask, QDeadlineTimer(seconds * qint64(1000)) };
    waiting.ask.insert(QStringLiteral("askId"), id);
    waiting.ask.insert(QStringLiteral("kind"), kind);
    _paneAsks.insert(id, waiting);
    _sendPaneAsk(waiting);
    _bounceDock(seconds * 1000);
    return id;
}

// With the time it has left, rounded up; none left is not told.
void SessionManagerBackend::_sendPaneAsk(const PaneAsk &waiting)
{
    QVariantMap ask = waiting.ask;
    ask.insert(QStringLiteral("secondsLeft"), static_cast<uint>((waiting.deadline.remainingTime() + 999) / 1000));
    DaemonClient::instance()->sendPaneAsk(ask);
}

void SessionManagerBackend::endAskRemotely(uint id, const QString &outcome)
{
    if (!_paneAsks.remove(id)) return;
    DaemonClient::instance()->sendPaneAskDone(id, outcome == QLatin1String("allow")   ? TAB_HANDOVER_ALLOWED
                                                : outcome == QLatin1String("deny")    ? TAB_HANDOVER_REFUSED
                                                : outcome == QLatin1String("expired") ? TAB_HANDOVER_TIMED_OUT
                                                                                      : TAB_HANDOVER_ENDED);
}

bool SessionManagerBackend::openedByItself(const QString &tool, const QString &sessionId) const
{
    return _openedByOwner.contains(sessionId) && !_takenBack.contains(sessionId)
            && _handoverOwners.value(sessionId).toString() == tool;
}

void SessionManagerBackend::takeBackTab(const QString &sessionId)
{
    if (DaemonClient::instance()->sendTabHandoverRevoke(sessionId))
        _takenBack.insert(sessionId);
}

// The daemon connection went, or a new one began: an ask from before can no
// longer be answered from here, and the daemon sends its list of handed-over
// tabs again when the app connects.
void SessionManagerBackend::_forgetHandovers()
{
    _handoversUnseen = true;
    _takenBack.clear();
    const QSet<uint> asks = std::exchange(_asksShown, QSet<uint>());
    for (const uint askId : asks)
        emit handoverDone(askId, TAB_HANDOVER_ENDED);
    if (!_handovers.isEmpty()) {
        _handovers.clear();
        _handoverOwners.clear();
        _openedByOwner.clear();
        emit handoversChanged();
    }
}

// An ask waits for the person: bounce the Dock icon if they are in another app.
// The app has no widgets, so QApplication::alert would reach no window;
// QWindow::alert is asked of the window the person was in last, the one macOS
// makes active again when they come back, which ends the alert. It lasts no
// longer than the ask, so that a window not made active again is not left
// marked -- a marked window ignores the next alert.
void SessionManagerBackend::_bounceDock(int msec)
{
    if (QGuiApplication::applicationState() == Qt::ApplicationActive) return;
    QWindow *window = _lastActiveWindow;
    if (!window) {
        const QWindowList windows = QGuiApplication::topLevelWindows();
        for (QWindow *w : windows) {
            if (w->isVisible()) {
                window = w;
                break;
            }
        }
    }
    if (window)
        window->alert(qMax(1000, msec));
}

int SessionManagerBackend::tabOpenOk() const      { return TAB_OPEN_OK; }
int SessionManagerBackend::tabOpenRefused() const { return TAB_OPEN_REFUSED; }
int SessionManagerBackend::tabOpenFailed() const  { return TAB_OPEN_FAILED; }
int SessionManagerBackend::tabOpenTabChanged() const { return TAB_OPEN_TAB_CHANGED; }
int SessionManagerBackend::tabOpenLimit() const { return TAB_OPEN_LIMIT; }
int SessionManagerBackend::tabOpenNoRoom() const { return TAB_OPEN_NO_ROOM; }

int SessionManagerBackend::paneArrangeOk() const         { return PANE_ARRANGE_OK; }
int SessionManagerBackend::paneArrangeNotSplit() const   { return PANE_ARRANGE_NOT_SPLIT; }
int SessionManagerBackend::paneArrangeTabChanged() const { return PANE_ARRANGE_TAB_CHANGED; }
int SessionManagerBackend::paneArrangeRefused() const    { return PANE_ARRANGE_REFUSED; }

int SessionManagerBackend::profileOk() const         { return PROFILE_OK; }
int SessionManagerBackend::profileRefused() const    { return PROFILE_REFUSED; }
int SessionManagerBackend::profileTabChanged() const { return PROFILE_TAB_CHANGED; }

int SessionManagerBackend::remoteActionOk() const          { return REMOTE_ACTION_OK; }
int SessionManagerBackend::remoteActionGone() const        { return REMOTE_ACTION_GONE; }
int SessionManagerBackend::remoteActionBusy() const        { return REMOTE_ACTION_BUSY; }
int SessionManagerBackend::remoteActionAiRunning() const   { return REMOTE_ACTION_AI_RUNNING; }
int SessionManagerBackend::remoteActionNotAtPrompt() const { return REMOTE_ACTION_NOT_AT_PROMPT; }
int SessionManagerBackend::remoteActionLineWaiting() const { return REMOTE_ACTION_LINE_WAITING; }
int SessionManagerBackend::remoteActionFailed() const      { return REMOTE_ACTION_FAILED; }
int SessionManagerBackend::remoteActionUnknown() const     { return REMOTE_ACTION_UNKNOWN; }

int SessionManagerBackend::tabOpenDeadlineMs() const { return TAB_OPEN_TIMEOUT_MS; }

QString SessionManagerBackend::loginShell() const
{
    const QString shell = qEnvironmentVariable("SHELL");
    return shell.isEmpty() ? QStringLiteral("/bin/sh") : shell;
}

void SessionManagerBackend::destroyOrphanSessions()
{
    auto *client = DaemonClient::instance();
    if (!client->isConnected()) {
        if (!client->connectToDaemon())
            return;
    }

    // Use a one-shot connection to destroy orphans when the list arrives.
    // The lambda captures 'this' weakly via QPointer to avoid dangling access.
    QPointer<SessionManagerBackend> guard(this);
    auto conn = std::make_shared<QMetaObject::Connection>();
    *conn = connect(client, &DaemonClient::listResult, this,
        [guard, conn, client](const QList<DaemonSessionInfo> &sessions) {
            // Disconnect immediately — this is a one-shot handler
            QObject::disconnect(*conn);
            if (!guard) return;

            for (const auto &s : sessions) {
                // Destroy only truly orphaned sessions (alive but no client).
                // Dead sessions are cleaned up by the session daemon itself
                // once no client is attached. We must NOT destroy sessions that
                // are merely unattached at startup — the restore dialog hasn't
                // re-attached them yet.
                if (s.alive && !s.hasClient) {
                    client->sendDestroy(s.sessionId);
                }
            }
        });

    client->sendList();
}

void SessionManagerBackend::sendProfileList(const QVariantList &profiles, int version)
{
    auto *dc = DaemonClient::instance();
    if (!dc->isConnected()) return;

    // Build binary payload: [4B version LE][2B count LE][for each: [2B name_len LE][name UTF-8][1B flags]]
    QByteArray payload;
    uint16_t count = static_cast<uint16_t>(profiles.size());

    // Pre-allocate header
    payload.resize(4 + 2);
    uint8_t *h = reinterpret_cast<uint8_t *>(payload.data());
    write_u32_le(h, static_cast<uint32_t>(version));
    write_u16_le(h + 4, count);

    for (const QVariant &v : profiles) {
        QVariantMap entry = v.toMap();
        QByteArray nameUtf8 = entry.value("name").toString().toUtf8();
        bool isSeparator = entry.value("separator").toBool();

        // [2B name_len LE]
        uint8_t lenBuf[2];
        write_u16_le(lenBuf, static_cast<uint16_t>(nameUtf8.size()));
        payload.append(reinterpret_cast<const char *>(lenBuf), 2);

        // [name UTF-8]
        payload.append(nameUtf8);

        // [1B flags]
        uint8_t flags = isSeparator ? 0x01 : 0x00;
        payload.append(static_cast<char>(flags));
    }

    dc->sendProfileList(payload);
}


void SessionManagerBackend::sendAutoAnswerPhrases(const QVariantList &phrases, int version)
{
    auto *dc = DaemonClient::instance();
    if (!dc->isConnected()) return;

    // Filter FIRST, then count: writing phrases.size() and then skipping entries
    // would leave the declared count disagreeing with the entries that follow.
    // A phrase whose id an earlier one has, sent or not, is left out as well: a
    // paired device names a phrase by its id, and the first with an id is the one
    // that id names.
    QVector<QPair<QByteArray, QPair<QByteArray, bool>>> rows;
    QSet<QByteArray> seen;
    for (const QVariant &v : phrases) {
        const QVariantMap e = v.toMap();
        const QByteArray id   = e.value(QStringLiteral("id")).toString().toUtf8();
        const QByteArray text = e.value(QStringLiteral("text")).toString().toUtf8();
        if (seen.contains(id))
            continue;
        seen.insert(id);
        if (id.isEmpty() || text.trimmed().isEmpty())
            continue;
        rows.append({ id, { text, e.value(QStringLiteral("enabled"), true).toBool() } });
    }
    if (rows.size() > static_cast<int>(MAX_AUTO_ANSWER_PHRASES)) {
        qWarning("auto-answer phrases: %d exceeds MAX_AUTO_ANSWER_PHRASES (%u), dropping the tail",
                 rows.size(), static_cast<unsigned>(MAX_AUTO_ANSWER_PHRASES));
        rows.resize(static_cast<int>(MAX_AUTO_ANSWER_PHRASES));
    }

    // [4B version LE][2B count LE][per entry: [2B id_len][id][2B text_len][text][1B flags]]
    QByteArray payload;
    payload.resize(4 + 2);
    uint8_t *h = reinterpret_cast<uint8_t *>(payload.data());
    write_u32_le(h, static_cast<uint32_t>(version));
    write_u16_le(h + 4, static_cast<uint16_t>(rows.size()));

    uint8_t lenBuf[2];
    for (const auto &row : rows) {
        write_u16_le(lenBuf, static_cast<uint16_t>(row.first.size()));
        payload.append(reinterpret_cast<const char *>(lenBuf), 2);
        payload.append(row.first);

        write_u16_le(lenBuf, static_cast<uint16_t>(row.second.first.size()));
        payload.append(reinterpret_cast<const char *>(lenBuf), 2);
        payload.append(row.second.first);

        payload.append(static_cast<char>(row.second.second ? 0x01 : 0x00));
    }

    dc->sendAutoAnswerPhrases(payload);
}

QVariantList SessionManagerBackend::autoAnswerDefaultPhrases() const
{
    QVariantList out;
    for (const Konsole::AutoAnswerPhrase &p : Konsole::autoAnswerDefaultPhrases()) {
        QVariantMap m;
        m.insert(QStringLiteral("id"), p.id);
        m.insert(QStringLiteral("text"), p.text);
        m.insert(QStringLiteral("enabled"), p.defaultEnabled);
        m.insert(QStringLiteral("setApart"), p.setApart);
        out.append(m);
    }
    return out;
}

void SessionManagerBackend::setAutoAnswerPhrases(const QVariantList &phrases)
{
    QVector<Konsole::AutoAnswerPhrase> out;
    out.reserve(phrases.size());
    for (const QVariant &v : phrases) {
        const QVariantMap m = v.toMap();
        Konsole::AutoAnswerPhrase p;
        p.id   = m.value(QStringLiteral("id")).toString();
        p.text = m.value(QStringLiteral("text")).toString();
        p.defaultEnabled = m.value(QStringLiteral("enabled"), true).toBool();
        p.setApart = m.value(QStringLiteral("setApart")).toBool();
        // A blank prefix would startsWith-match every row on screen; an id-less
        // entry could never be referenced by a session's enabled set.
        if (p.id.isEmpty() || p.text.trimmed().isEmpty())
            continue;
        out.append(p);
    }
    // Namespace-qualified: the unqualified name would resolve to this method.
    Konsole::setAutoAnswerPhrases(out);
}

void SessionManagerBackend::setAutoAnswerMcp(bool on)
{
    Konsole::setAutoAnswerMcp(on);
}

void SessionManagerBackend::setAutoAnswerClaudeTrust(bool on)
{
    Konsole::setAutoAnswerClaudeTrust(on);
}
