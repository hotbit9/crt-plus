// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "speechservice.h"

#include <QCollator>
#include <QRegularExpression>

#include <algorithm>

namespace {

// How long a final transcription may take once the microphone is closed:
// past it, the last partial one is taken as final.
constexpr int FinishingMs = 5000;

const QString Idle = QStringLiteral("idle");
const QString Authorizing = QStringLiteral("authorizing");
const QString Listening = QStringLiteral("listening");
const QString Finishing = QStringLiteral("finishing");
const QString Granted = QStringLiteral("granted");
const QString Denied = QStringLiteral("denied");
const QString Restricted = QStringLiteral("restricted");
const QString Undetermined = QStringLiteral("undetermined");

// "zh" of "zh-Hans-CN", "pt" of "pt_BR".
QString primaryLanguage(const QString &tag)
{
    return tag.section(QRegularExpression(QStringLiteral("[-_]")), 0, 0).toLower();
}

int qualityRank(const QString &quality)
{
    return quality == QLatin1String("premium") ? 2 : quality == QLatin1String("enhanced") ? 1 : 0;
}

// What is left of a line once Markdown's own marks are taken off. `unit` is
// set for a heading, a list item or a table row, which is said as a sentence
// of its own.
QString plainLine(const QString &line, bool shortenLinks, bool *unit)
{
    static const QRegularExpression rule(QStringLiteral("^ {0,3}([-*_])(?:\\s*\\1){2,}\\s*$"));
    static const QRegularExpression tableRule(QStringLiteral("^\\s*\\|?\\s*:?-{3,}:?\\s*(?:\\|\\s*:?-{3,}:?\\s*)*\\|?\\s*$"));
    static const QRegularExpression heading(QStringLiteral("^ {0,3}#{1,6}\\s+(.*?)(?:\\s+#+)?\\s*$"));
    static const QRegularExpression quote(QStringLiteral("^ {0,3}(?:>\\s?)+"));
    static const QRegularExpression item(QStringLiteral("^\\s*(?:[-*+]|\\d{1,9}[.)])\\s+(?:\\[[ xX]\\]\\s+)?"));
    static const QRegularExpression image(QStringLiteral("!\\[([^\\]]*)\\]\\([^)]*\\)"));
    static const QRegularExpression link(QStringLiteral("\\[([^\\]]+)\\]\\([^)]*\\)"));
    static const QRegularExpression autolink(QStringLiteral("<((?:https?|ftp)://[^>\\s]+)>"));
    static const QRegularExpression br(QStringLiteral("<br\\s*/?>"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression tag(QStringLiteral("</?(?:b|i|u|s|em|strong|code|kbd|sub|sup|small|mark|del|ins|span|div|p|details|summary)\\b[^>]*>"),
                                        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression codeSpan(QStringLiteral("(`+)(.+?)\\1"));
    static const QRegularExpression strong(QStringLiteral("(\\*\\*|__)(?=\\S)(.+?)(?<=\\S)\\1"));
    static const QRegularExpression strike(QStringLiteral("~~(?=\\S)(.+?)(?<=\\S)~~"));
    static const QRegularExpression starEm(QStringLiteral("(?<![\\w*])\\*(?=\\S)([^*]+?)(?<=\\S)\\*(?![\\w*])"));
    // Not inside a word: snake_case_names keep their underscores.
    static const QRegularExpression underEm(QStringLiteral("(?<!\\w)_(?=\\S)([^_]+?)(?<=\\S)_(?!\\w)"));
    static const QRegularExpression escaped(QStringLiteral("\\\\([\\\\`*_{}\\[\\]()#+\\-.!|>~])"));
    static const QRegularExpression url(QStringLiteral("\\b(?:https?|ftp)://[^\\s<>()\\[\\]\"']+"));
    // Three parts or more, from the root, ~ or the current folder; not inside
    // a word, a number or what is left of an address.
    static const QRegularExpression path(QStringLiteral("(?<![\\w/.:~-])(?:~|\\.{1,2})?/?[\\w.@+%-]+(?:/[\\w.@+%-]+){2,}/?"));
    static const QRegularExpression spaces(QStringLiteral("[ \\t]{2,}"));

    *unit = false;
    QString s = line;
    if (rule.match(s).hasMatch() || tableRule.match(s).hasMatch())
        return QString();
    const QString trimmed = s.trimmed();
    if (trimmed.startsWith(QLatin1Char('|')) && trimmed.indexOf(QLatin1Char('|'), 1) > 0) {
        QStringList cells = trimmed.split(QLatin1Char('|'));
        for (QString &cell : cells)
            cell = cell.trimmed();
        cells.removeAll(QString());
        s = cells.join(QStringLiteral(", "));
        *unit = true;
    }
    QRegularExpressionMatch m = heading.match(s);
    if (m.hasMatch()) {
        s = m.captured(1);
        *unit = true;
    }
    s.remove(quote);
    m = item.match(s);
    if (m.hasMatch()) {
        s.remove(0, m.capturedLength());
        *unit = true;
    }
    s.replace(image, QStringLiteral("\\1"));
    s.replace(link, QStringLiteral("\\1"));
    s.replace(autolink, QStringLiteral("\\1"));
    s.replace(br, QStringLiteral(" "));
    s.remove(tag);

    // Emphasis is taken off outside code spans only: `__init__` is a name.
    QString plain;
    int at = 0;
    auto unmark = [](QString part) {
        part.replace(strong, QStringLiteral("\\2"));
        part.replace(strike, QStringLiteral("\\1"));
        part.replace(starEm, QStringLiteral("\\1"));
        part.replace(underEm, QStringLiteral("\\1"));
        part.replace(escaped, QStringLiteral("\\1"));
        return part;
    };
    for (QRegularExpressionMatchIterator it = codeSpan.globalMatch(s); it.hasNext();) {
        const QRegularExpressionMatch code = it.next();
        plain += unmark(s.mid(at, code.capturedStart() - at));
        plain += code.captured(2).trimmed();
        at = code.capturedEnd();
    }
    plain += unmark(s.mid(at));
    s = plain;

    if (shortenLinks) {
        QString out;
        int from = 0;
        for (QRegularExpressionMatchIterator it = url.globalMatch(s); it.hasNext();) {
            const QRegularExpressionMatch u = it.next();
            QString address = u.captured(0);
            // The full stop after an address ends the sentence, not the address.
            QString after;
            while (!address.isEmpty() && QStringLiteral(".,;:!?").contains(address.back())) {
                after.prepend(address.back());
                address.chop(1);
            }
            QString host = address.section(QStringLiteral("://"), 1).section(QLatin1Char('/'), 0, 0);
            host = host.section(QLatin1Char('@'), -1).section(QLatin1Char(':'), 0, 0);
            if (host.startsWith(QLatin1String("www.")))
                host.remove(0, 4);
            out += s.mid(from, u.capturedStart() - from);
            out += host.isEmpty() ? SpeechService::tr("a link") : SpeechService::tr("link to %1").arg(host);
            out += after;
            from = u.capturedEnd();
        }
        out += s.mid(from);
        s = out;

        out.clear();
        from = 0;
        for (QRegularExpressionMatchIterator it = path.globalMatch(s); it.hasNext();) {
            const QRegularExpressionMatch p = it.next();
            QString found = p.captured(0);
            QStringList parts = found.split(QLatin1Char('/'), Qt::SkipEmptyParts);
            parts.removeAll(QStringLiteral("~"));
            parts.removeAll(QStringLiteral("."));
            parts.removeAll(QStringLiteral(".."));
            // A date such as 2026/12/19 is no path.
            static const QRegularExpression letter(QStringLiteral("[A-Za-z]"));
            if (parts.size() < 3 || !found.contains(letter))
                continue;
            out += s.mid(from, p.capturedStart() - from);
            out += parts.last();
            from = p.capturedEnd();
        }
        out += s.mid(from);
        s = out;
    }
    s.replace(spaces, QStringLiteral(" "));
    return s.trimmed();
}

// The cells of a table's row, as the Chat View draws them (MarkdownTable.js):
// split at its pipes, those at its ends dropped, a pipe escaped (\|) kept as
// text, each trimmed; none for a line with no pipe.
QStringList tableCells(const QString &line)
{
    const QString s = line.trimmed();
    QStringList cells;
    QString cell;
    bool piped = false;
    for (qsizetype i = 0; i < s.size(); i++) {
        if (s.at(i) == QLatin1Char('\\') && i + 1 < s.size() && s.at(i + 1) == QLatin1Char('|')) {
            cell += QLatin1Char('|');
            i++;
        } else if (s.at(i) == QLatin1Char('|')) {
            cells << cell.trimmed();
            cell.clear();
            piped = true;
        } else {
            cell += s.at(i);
        }
    }
    if (!piped)
        return {};
    cells << cell.trimmed();
    if (s.startsWith(QLatin1Char('|')))
        cells.removeFirst();
    if (s.size() > 1 && s.endsWith(QLatin1Char('|')) && s.at(s.size() - 2) != QLatin1Char('\\'))
        cells.removeLast();
    return cells;
}

// Whether `line` is the row of dashes under a table's header of `columns`
// cells, a colon at either end of a cell for its alignment.
bool isTableRule(const QString &line, qsizetype columns)
{
    static const QRegularExpression dashes(QStringLiteral("^:?-+:?$"));
    const QStringList cells = tableCells(line);
    if (cells.size() != columns)
        return false;
    for (const QString &cell : cells) {
        if (!dashes.match(cell).hasMatch())
            return false;
    }
    return true;
}

// A table's row as it is said: each cell after its column's name ("Name: CRT
// Plus, Stars: 1,204"), an empty cell left out, as are those past the
// header's, which the grid cuts; Markdown's marks taken off as a line's are.
QString tableRow(const QStringList &head, const QStringList &cells, bool shortenLinks)
{
    QStringList said;
    for (qsizetype c = 0; c < head.size() && c < cells.size(); c++) {
        if (cells.at(c).isEmpty())
            continue;
        said << (head.at(c).isEmpty() ? cells.at(c) : head.at(c) + QStringLiteral(": ") + cells.at(c));
    }
    bool unit = false;
    return plainLine(said.join(QStringLiteral(", ")), shortenLinks, &unit);
}

} // namespace

SpeechService::SpeechService(std::unique_ptr<SpeechBackend> backend, QObject *parent)
    : QObject(parent)
    , m_backend(backend ? std::move(backend) : makeAppleSpeechBackend())
{
    m_backend->setListener(this);
    m_finishing.setSingleShot(true);
    m_finishing.setInterval(FinishingMs);
    connect(&m_finishing, &QTimer::timeout, this, [this] {
        if (m_dictationState != Finishing)
            return;
        m_backend->cancelRecognition();
        const QString text = m_lastPartial;
        endDictation();
        emit dictationFinal(text);
    });
    m_pause.setSingleShot(true);
    connect(&m_pause, &QTimer::timeout, this, &SpeechService::sayNext);
    readAccess();
}

SpeechService::~SpeechService()
{
    // Nothing the backend says as it ends reaches a half-destroyed service.
    m_backend->setListener(nullptr);
    m_backend->cancelRecognition();
    m_backend->stopSpeaking();
}

// SETTINGS ////////////////////////////////////////////////////////////////////

void SpeechService::setDictationLocale(const QString &locale)
{
    if (m_dictationLocale == locale)
        return;
    m_dictationLocale = locale;
    emit dictationLocaleChanged();
}

void SpeechService::setAllowServerRecognition(bool allow)
{
    if (m_allowServer == allow)
        return;
    m_allowServer = allow;
    emit allowServerRecognitionChanged();
}

void SpeechService::setVoice(const QString &voice)
{
    if (m_voice == voice)
        return;
    m_voice = voice;
    m_backend->prepareVoice(voice);
    emit voiceSettingsChanged();
}

void SpeechService::setRate(qreal rate)
{
    rate = std::clamp(rate, 0.0, 1.0);
    if (qFuzzyCompare(m_rate + 1, rate + 1))
        return;
    m_rate = rate;
    emit voiceSettingsChanged();
}

void SpeechService::setPitch(qreal pitch)
{
    pitch = std::clamp(pitch, 0.5, 2.0);
    if (qFuzzyCompare(m_pitch, pitch))
        return;
    m_pitch = pitch;
    emit voiceSettingsChanged();
}

void SpeechService::setVolume(qreal volume)
{
    volume = std::clamp(volume, 0.0, 1.0);
    if (qFuzzyCompare(m_volume + 1, volume + 1))
        return;
    m_volume = volume;
    emit voiceSettingsChanged();
}

void SpeechService::setMatchLanguage(bool on)
{
    if (m_matchLanguage == on)
        return;
    m_matchLanguage = on;
    emit voiceSettingsChanged();
}

void SpeechService::setSkipCodeBlocks(bool on)
{
    if (m_skipCode == on)
        return;
    m_skipCode = on;
    emit voiceSettingsChanged();
}

void SpeechService::setShortenLinks(bool on)
{
    if (m_shortenLinks == on)
        return;
    m_shortenLinks = on;
    emit voiceSettingsChanged();
}

void SpeechService::setPauseSeconds(qreal seconds)
{
    seconds = std::clamp(seconds, 0.0, 5.0);
    if (qFuzzyCompare(m_pauseSeconds + 1, seconds + 1))
        return;
    m_pauseSeconds = seconds;
    emit voiceSettingsChanged();
}

// DICTATION ///////////////////////////////////////////////////////////////////

void SpeechService::setDictationState(const QString &state)
{
    if (m_dictationState == state)
        return;
    m_dictationState = state;
    emit dictationStateChanged();
}

void SpeechService::setAudioLevel(qreal level)
{
    if (qFuzzyCompare(m_audioLevel + 1, level + 1))
        return;
    m_audioLevel = level;
    emit audioLevelChanged();
}

bool SpeechService::readAccess()
{
    const QString microphone = m_backend->microphoneAccess();
    const QString recognition = m_backend->recognitionAccess();
    const QString personal = m_backend->personalVoiceAccess();
    if (microphone == m_microphoneAccess && recognition == m_recognitionAccess && personal == m_personalVoiceAccess)
        return false;
    // Personal Voices are listed only while the app may use them: allowed or
    // refused in System Settings, the list is read again.
    const bool voicesToo = m_voicesRead && !m_personalVoiceAccess.isEmpty() && personal != m_personalVoiceAccess;
    m_microphoneAccess = microphone;
    m_recognitionAccess = recognition;
    m_personalVoiceAccess = personal;
    emit accessChanged();
    if (voicesToo)
        onVoicesChanged();
    return true;
}

void SpeechService::refreshAccess()
{
    readAccess();
}

void SpeechService::openPrivacySettings(const QString &which)
{
    if (which == QLatin1String("microphone") || which == QLatin1String("speechRecognition")
        || which == QLatin1String("personalVoice"))
        m_backend->openPrivacySettings(which);
}

void SpeechService::requestPersonalVoiceAccess()
{
    readAccess();
    if (m_personalVoiceAccess == Undetermined)
        m_backend->requestPersonalVoiceAccess();
}

void SpeechService::onPersonalVoiceAccessChanged()
{
    readAccess();
}

QVariantList SpeechService::dictationLocales() const
{
    // Asked of the system once: the list does not change while the app runs.
    if (m_locales.isEmpty()) {
        m_locales = m_backend->recognitionLocales();
        QCollator collator;
        std::sort(m_locales.begin(), m_locales.end(), [&collator](const QVariant &a, const QVariant &b) {
            return collator.compare(a.toMap().value(QStringLiteral("name")).toString(),
                                    b.toMap().value(QStringLiteral("name")).toString()) < 0;
        });
    }
    return m_locales;
}

QString SpeechService::systemDictationLocale() const
{
    return m_backend->systemRecognitionLocale();
}

QString SpeechService::recognitionSupport(const QString &locale) const
{
    return m_backend->recognitionSupport(locale);
}

void SpeechService::startDictation(bool allowServer)
{
    if (m_dictationState != Idle)
        return;
    readAccess();
    m_allowServerOnce = allowServer;
    if (m_microphoneAccess == Undetermined || m_recognitionAccess == Undetermined) {
        // Denied already is said at once; the other question would be asked
        // for nothing.
        if (m_microphoneAccess != Denied && m_microphoneAccess != Restricted
            && m_recognitionAccess != Denied && m_recognitionAccess != Restricted) {
            setDictationState(Authorizing);
            m_backend->requestAccess();
            return;
        }
    }
    beginDictation();
}

void SpeechService::onAccessChanged()
{
    readAccess();
    if (m_dictationState == Authorizing)
        beginDictation();
}

void SpeechService::beginDictation()
{
    // A question left unanswered once the backend says all were is as good
    // as a no: nothing is heard without a yes. What the person can't change
    // is said first, then what they refused, then what was never answered
    // (startDictation() asks nothing once one is refused or restricted).
    const QString micRestricted = tr("The microphone can't be used on this Mac: a profile or Screen Time restricts it.");
    const QString micDenied = tr("CRT Plus is not allowed to use the microphone. Allow it in System Settings > Privacy & Security > Microphone.");
    const QString recRestricted = tr("Speech recognition can't be used on this Mac: a profile or Screen Time restricts it.");
    const QString recDenied = tr("CRT Plus is not allowed to recognize speech. Allow it in System Settings > Privacy & Security > Speech Recognition.");
    if (m_microphoneAccess == Restricted)
        return failDictation(QStringLiteral("microphoneRestricted"), micRestricted);
    if (m_recognitionAccess == Restricted)
        return failDictation(QStringLiteral("recognitionRestricted"), recRestricted);
    if (m_microphoneAccess == Denied)
        return failDictation(QStringLiteral("microphoneDenied"), micDenied);
    if (m_recognitionAccess == Denied)
        return failDictation(QStringLiteral("recognitionDenied"), recDenied);
    if (m_microphoneAccess != Granted)
        return failDictation(QStringLiteral("microphoneDenied"), micDenied);
    if (m_recognitionAccess != Granted)
        return failDictation(QStringLiteral("recognitionDenied"), recDenied);

    QString name = m_dictationLocale.isEmpty() ? m_backend->systemRecognitionLocale() : m_dictationLocale;
    for (const QVariant &locale : dictationLocales()) {
        if (locale.toMap().value(QStringLiteral("id")).toString() == name) {
            name = locale.toMap().value(QStringLiteral("name")).toString();
            break;
        }
    }
    const QString support = m_backend->recognitionSupport(m_dictationLocale);
    if (support == QLatin1String("unsupported"))
        return failDictation(QStringLiteral("unsupportedLocale"),
                             name.isEmpty() ? tr("Speech in the system's language can't be recognized. Choose a language in Settings > Speech.")
                                            : tr("Speech in %1 can't be recognized.").arg(name));
    if (support != QLatin1String("onDevice") && support != QLatin1String("server"))
        return failDictation(QStringLiteral("unavailable"),
                             tr("Speech recognition is not available now. Siri or Dictation may be turned off in System Settings."));
    const bool onDevice = support == QLatin1String("onDevice");
    if (!onDevice && !m_allowServer && !m_allowServerOnce)
        return failDictation(QStringLiteral("onDeviceUnavailable"),
                             tr("This Mac can't recognize %1 itself. Recognizing it would send what you say to Apple.").arg(name));
    QString code, message;
    if (!m_backend->startRecognition(m_dictationLocale, onDevice, &code, &message))
        return failDictation(code.isEmpty() ? QStringLiteral("failed") : code, message);
    m_lastPartial.clear();
    setDictationState(Listening);
    // Reading aloud waits: the microphone would write it down.
    if (!m_heldForDictation) {
        m_heldForDictation = true;
        m_pause.stop();
        if (m_current.token)
            m_backend->pauseSpeaking();
    }
}

void SpeechService::failDictation(const QString &code, const QString &message)
{
    endDictation();
    emit dictationError(code, message);
}

void SpeechService::endDictation()
{
    m_finishing.stop();
    m_allowServerOnce = false;
    m_lastPartial.clear();
    setAudioLevel(0);
    setDictationState(Idle);
    if (m_heldForDictation) {
        m_heldForDictation = false;
        if (m_current.token)
            m_backend->continueSpeaking();
        else if (!m_queue.isEmpty())
            sayNext();
    }
}

void SpeechService::stopDictation()
{
    if (m_dictationState == Authorizing) {
        endDictation();
    } else if (m_dictationState == Listening) {
        setDictationState(Finishing);
        setAudioLevel(0);
        m_finishing.start();
        m_backend->finishRecognition();
    }
}

void SpeechService::cancelDictation()
{
    if (m_dictationState == Listening || m_dictationState == Finishing)
        m_backend->cancelRecognition();
    if (m_dictationState != Idle)
        endDictation();
}

void SpeechService::onRecognitionPartial(const QString &text)
{
    if (m_dictationState != Listening && m_dictationState != Finishing)
        return;
    m_lastPartial = text;
    emit dictationPartial(text);
}

void SpeechService::onRecognitionFinal(const QString &text)
{
    if (m_dictationState != Listening && m_dictationState != Finishing)
        return;
    // Idle first: a handler of dictationFinal may start the next one.
    endDictation();
    emit dictationFinal(text);
}

void SpeechService::onRecognitionFailed(const QString &code, const QString &message)
{
    if (m_dictationState != Listening && m_dictationState != Finishing)
        return;
    failDictation(code, message);
}

void SpeechService::onRecognitionLevel(qreal level)
{
    if (m_dictationState == Listening)
        setAudioLevel(std::clamp(level, 0.0, 1.0));
}

// READING ALOUD ///////////////////////////////////////////////////////////////

QStringList SpeechService::queuedIds() const
{
    QStringList ids;
    for (const Item &item : m_queue)
        ids << item.id;
    return ids;
}

QVariantList SpeechService::voices() const
{
    if (!m_voicesRead) {
        m_voicesRead = true;
        m_voices = m_backend->voices();
        QCollator collator;
        collator.setNumericMode(true);
        // By language, then the best voices first, the novelty ones last.
        std::stable_sort(m_voices.begin(), m_voices.end(), [&collator](const QVariant &a, const QVariant &b) {
            const QVariantMap x = a.toMap(), y = b.toMap();
            const int byLanguage = collator.compare(x.value(QStringLiteral("languageName")).toString(),
                                                    y.value(QStringLiteral("languageName")).toString());
            if (byLanguage)
                return byLanguage < 0;
            if (x.value(QStringLiteral("novelty")).toBool() != y.value(QStringLiteral("novelty")).toBool())
                return y.value(QStringLiteral("novelty")).toBool();
            const int qx = qualityRank(x.value(QStringLiteral("quality")).toString());
            const int qy = qualityRank(y.value(QStringLiteral("quality")).toString());
            if (qx != qy)
                return qx > qy;
            return collator.compare(x.value(QStringLiteral("name")).toString(), y.value(QStringLiteral("name")).toString()) < 0;
        });
    }
    return m_voices;
}

void SpeechService::onVoicesChanged()
{
    m_voicesRead = false;
    m_voices.clear();
    emit voicesChanged();
}

QVariantMap SpeechService::defaultVoice() const
{
    const QString id = m_backend->voiceFor(QString());
    for (const QVariant &voice : voices()) {
        if (voice.toMap().value(QStringLiteral("id")).toString() == id)
            return voice.toMap();
    }
    return QVariantMap();
}

QString SpeechService::voiceForText(const QString &text) const
{
    if (!m_matchLanguage)
        return m_voice;
    const QString language = m_backend->languageOf(text);
    if (language.isEmpty() || primaryLanguage(language) == primaryLanguage(m_backend->voiceLanguage(m_voice)))
        return m_voice;
    const QString other = m_backend->voiceFor(language);
    return other.isEmpty() ? m_voice : other;
}

QString SpeechService::speakableText(const QString &input) const
{
    // A backtick fence's info string has no backtick: "```js```" is a line of text.
    static const QRegularExpression fenceOpen(QStringLiteral("^ {0,3}(`{3,}(?!.*`)|~{3,})"));
    static const QRegularExpression blankLines(QStringLiteral("\\n{3,}"));

    QString text = input;
    text.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    text.replace(QLatin1Char('\r'), QLatin1Char('\n'));
    QStringList out;
    QString fence;          // the open fence's marks; "" outside a code block
    QStringList code;
    auto closeBlock = [&] {
        if (m_skipCode) {
            const int lines = int(code.size());
            out << (lines == 1 ? tr("Code block, 1 line.") : tr("Code block, %1 lines.").arg(lines));
        } else {
            for (const QString &line : std::as_const(code)) {
                bool unit = false;
                const QString plain = plainLine(line, m_shortenLinks, &unit);
                if (!plain.isEmpty())
                    out << plain;
            }
        }
        out << QString();
        code.clear();
        fence.clear();
    };
    // A heading, list item or table row is a sentence of its own, which the
    // voice would otherwise run into the next.
    auto sentence = [](QString plain) {
        if (!plain.isEmpty() && !QStringLiteral(".!?:;,…。！？").contains(plain.back()))
            plain += QLatin1Char('.');
        return plain;
    };
    // A table (GitHub's Markdown) is said a row at a time, each cell after its
    // header's name, as the Chat View draws it as a grid: its header and its
    // row of dashes not said themselves, but for a table with no rows. Its
    // rows end at a line that is blank or has no pipe.
    QStringList head;
    bool rowSaid = false;
    auto endTable = [&] {
        if (!rowSaid) {
            bool unit = false;
            out << sentence(plainLine(head.join(QStringLiteral(", ")), m_shortenLinks, &unit));
        }
        head.clear();
    };
    const QStringList lines = text.split(QLatin1Char('\n'));
    for (qsizetype i = 0; i < lines.size(); i++) {
        const QString &line = lines.at(i);
        if (!fence.isEmpty()) {
            // Closed by a run of the same mark, at least as long, alone on its line.
            const QString t = line.trimmed();
            if (line.indexOf(fence.left(1)) <= 3 && t.size() >= fence.size()
                && t.count(fence.at(0)) == t.size()) {
                closeBlock();
            } else {
                code << line;
            }
            continue;
        }
        if (!head.isEmpty()) {
            const QStringList cells = tableCells(line);
            if (!cells.isEmpty()) {
                out << sentence(tableRow(head, cells, m_shortenLinks));
                rowSaid = true;
                continue;
            }
            endTable();
        }
        const QRegularExpressionMatch open = fenceOpen.match(line);
        if (open.hasMatch()) {
            fence = open.captured(1);
            continue;
        }
        const QStringList cells = tableCells(line);
        if (!cells.isEmpty() && i + 1 < lines.size() && isTableRule(lines.at(i + 1), cells.size())) {
            head = cells;
            rowSaid = false;
            i++;
            continue;
        }
        bool unit = false;
        QString plain = plainLine(line, m_shortenLinks, &unit);
        out << (unit ? sentence(plain) : plain);
    }
    if (!head.isEmpty())
        endTable();
    // A reply that ends inside a code block.
    if (!fence.isEmpty())
        closeBlock();
    QString result = out.join(QLatin1Char('\n'));
    result.replace(blankLines, QStringLiteral("\n\n"));
    return result.trimmed();
}

bool SpeechService::speak(const QString &text, const QString &id, bool interrupt)
{
    const QString said = speakableText(text);
    if (said.isEmpty())
        return false;
    if (interrupt)
        stop();
    Item item;
    item.id = id;
    item.text = said;
    m_queue.append(item);
    if (!m_current.token && !m_pause.isActive())
        sayNext();
    emit speakingChanged();
    return true;
}

void SpeechService::preview(const QString &voiceId)
{
    stop();
    const QString sample = m_backend->voiceSample(voiceId);
    Item item;
    item.id = QStringLiteral("preview");
    item.text = sample.isEmpty() ? tr("Hello! This is how replies will be read.") : sample;
    item.voice = voiceId;
    item.ownVoice = true;
    m_queue.prepend(item);
    sayNext();
}

void SpeechService::sayNext()
{
    m_pause.stop();
    if (m_current.token || m_queue.isEmpty() || m_heldForDictation)
        return;
    m_current = m_queue.takeFirst();
    m_current.token = ++m_tokens;
    SpeechBackend::Utterance utterance;
    utterance.token = m_current.token;
    utterance.text = m_current.text;
    utterance.voice = m_current.ownVoice ? m_current.voice : voiceForText(m_current.text);
    utterance.rate = m_rate;
    utterance.pitch = m_pitch;
    utterance.volume = m_volume;
    emit speakingChanged();
    m_backend->speak(utterance);
}

void SpeechService::stop(const QString &idPrefix)
{
    QStringList dropped;
    for (auto it = m_queue.begin(); it != m_queue.end();) {
        if (it->id.startsWith(idPrefix)) {
            dropped << it->id;
            it = m_queue.erase(it);
        } else {
            ++it;
        }
    }
    QString stopped;
    bool stoppedOne = false;
    if (m_current.token && m_current.id.startsWith(idPrefix)) {
        stopped = m_current.id;
        stoppedOne = true;
        // Forgotten before the backend is told: what it says of it now is
        // of no utterance of the queue's.
        m_current = Item();
        m_backend->stopSpeaking();
    }
    if (!stoppedOne && dropped.isEmpty())
        return;
    if (m_queue.isEmpty())
        m_pause.stop();
    else if (stoppedOne && !m_heldForDictation)
        m_pause.start(int(m_pauseSeconds * 1000));
    emit speakingChanged();
    if (stoppedOne)
        emit finished(stopped, false);
    for (const QString &id : std::as_const(dropped))
        emit finished(id, false);
}

void SpeechService::onUtteranceStarted(quint64 token)
{
    if (token && token == m_current.token)
        emit started(m_current.id);
}

void SpeechService::onUtteranceEnded(quint64 token, bool completed)
{
    if (!token || token != m_current.token)
        return;
    const QString id = m_current.id;
    m_current = Item();
    if (!m_queue.isEmpty() && !m_heldForDictation)
        m_pause.start(int(m_pauseSeconds * 1000));
    emit speakingChanged();
    emit finished(id, completed);
}
