// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef SPEECHSERVICE_H
#define SPEECHSERVICE_H

#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <memory>

/// What hears the microphone and speaks: the Mac's own (applespeech.mm), or a
/// stand-in that touches neither, for tests. SpeechService is all the rest.
/// Every call comes on the thread SpeechService lives on, and every Listener
/// call goes back on it.
class SpeechBackend
{
public:
    class Listener
    {
    public:
        virtual ~Listener() = default;
        /// microphoneAccess() or recognitionAccess() may read otherwise now;
        /// also once every question requestAccess() asked is answered.
        virtual void onAccessChanged() = 0;
        /// personalVoiceAccess() may read otherwise now: the person answered
        /// requestPersonalVoiceAccess(). Apart from onAccessChanged(), which
        /// a dictation waits for.
        virtual void onPersonalVoiceAccessChanged() = 0;
        /// The whole transcription so far, not what was added.
        virtual void onRecognitionPartial(const QString &text) = 0;
        /// The session's last word: the input is closed, nothing follows.
        virtual void onRecognitionFinal(const QString &text) = 0;
        /// Ends the session as onRecognitionFinal() does, with no text.
        virtual void onRecognitionFailed(const QString &code, const QString &message) = 0;
        /// How loud the input is now, 0 to 1, while it is open.
        virtual void onRecognitionLevel(qreal level) = 0;
        virtual void onUtteranceStarted(quint64 token) = 0;
        /// `completed` false when it was stopped. Nothing more of `token` follows.
        virtual void onUtteranceEnded(quint64 token, bool completed) = 0;
        /// The voices installed changed (one was downloaded or removed).
        virtual void onVoicesChanged() = 0;
    };

    /// The id of the voice System Settings' Read & Speak sets as the System
    /// voice, which may be a Siri voice: AVSpeechSynthesizer lists no Siri
    /// voice, and has no voice that follows that setting.
    static constexpr char SystemVoice[] = "system";

    struct Utterance
    {
        quint64 token = 0;
        QString text;
        QString voice;          // a voice's id; "" the system's default voice, SystemVoice Read & Speak's
        qreal rate = 0.5;       // 0 to 1, as AVSpeechUtterance's
        qreal pitch = 1.0;      // 0.5 to 2
        qreal volume = 1.0;     // 0 to 1
    };

    virtual ~SpeechBackend() = default;
    virtual void setListener(Listener *listener) = 0;

    /// "granted", "denied", "restricted" or "undetermined".
    virtual QString microphoneAccess() const = 0;
    virtual QString recognitionAccess() const = 0;
    /// Asks the person for whichever of the two is undetermined, one after
    /// the other; onAccessChanged() once both are answered.
    virtual void requestAccess() = 0;
    /// Opens System Settings at Privacy & Security's "microphone" or
    /// "speechRecognition", or at Accessibility's Personal Voice
    /// ("personalVoice"), where an app is allowed to use it.
    virtual void openPrivacySettings(const QString &which) = 0;
    /// The person's own voice, made in System Settings: "authorized",
    /// "denied", "unsupported" (none can be made or used on this Mac) or
    /// "undetermined" (never asked).
    virtual QString personalVoiceAccess() const = 0;
    /// Asks the person to let the app use their Personal Voice, when never
    /// asked; onPersonalVoiceAccessChanged() once answered, or at once.
    virtual void requestPersonalVoiceAccess() = 0;

    /// The locales speech can be recognized in, each {id, name}.
    virtual QVariantList recognitionLocales() const = 0;
    /// The locale "" stands for: the one the system's settings give.
    virtual QString systemRecognitionLocale() const = 0;
    /// How `locale` ("" the system's) can be recognized now: "onDevice" (on
    /// this Mac), "server" (only by sending the audio to Apple),
    /// "unavailable" (not now) or "unsupported".
    virtual QString recognitionSupport(const QString &locale) const = 0;
    /// Opens the input and starts recognizing `locale`, on this Mac alone
    /// with `onDeviceOnly`. False, with `code` and `message`, when it cannot;
    /// nothing of that session follows then.
    virtual bool startRecognition(const QString &locale, bool onDeviceOnly, QString *code, QString *message) = 0;
    /// Closes the input: the final transcription follows.
    virtual void finishRecognition() = 0;
    /// Closes the input: nothing of the session follows.
    virtual void cancelRecognition() = 0;

    /// The voices installed, each {id, name, language, languageName,
    /// quality, novelty, personal}; the person's Personal Voices only once
    /// the app may use them. SystemVoice is none of them.
    virtual QVariantList voices() const = 0;
    /// The language of voice `id` ("" the system's default voice, SystemVoice
    /// the system's language), as a BCP 47 tag; "" when there is no such
    /// voice. Asked as each text is said: cheap, unlike voices().
    virtual QString voiceLanguage(const QString &id) const = 0;
    /// What voice `id` ("" the default) says of itself, in its language; ""
    /// when it says nothing.
    virtual QString voiceSample(const QString &id) const = 0;
    /// Readies voice `id` to be spoken with, away from the thread the
    /// backend is called on, when the first utterance would wait for it
    /// there (SystemVoice: about 0.4 s). An utterance in it before it is
    /// ready waits for it, off that thread too.
    virtual void prepareVoice(const QString &id) = 0;
    /// The id of the voice the system gives `language` (a BCP 47 tag, "" the
    /// system's own language); "" when it has none.
    virtual QString voiceFor(const QString &language) const = 0;
    /// The language `text` is in, as a BCP 47 tag; "" when it is not clear.
    virtual QString languageOf(const QString &text) const = 0;
    /// Speaks one utterance: onUtteranceStarted(), then onUtteranceEnded().
    virtual void speak(const Utterance &utterance) = 0;
    virtual void stopSpeaking() = 0;
    virtual void pauseSpeaking() = 0;
    virtual void continueSpeaking() = 0;
};

/// The Mac's backend: Speech's recognizer on AVAudioEngine's input, and
/// AVSpeechSynthesizer, or NSSpeechSynthesizer for SystemVoice. A `silent`
/// one hears nothing and asks nothing, and renders what it says into
/// buffers or temporary files nobody plays: for tests.
std::unique_ptr<SpeechBackend> makeAppleSpeechBackend(bool silent = false);

/// Dictation and reading aloud, for QML (`speech`): the text a person says
/// into a prompt box, and an AI tool's replies read out.
///
/// Dictation recognizes speech on this Mac alone whenever the Mac can for the
/// language; when it cannot, the audio goes to Apple's servers only if the
/// caller says so (startDictation(true), or allowServerRecognition), and
/// otherwise dictationError("onDeviceUnavailable") tells the caller to ask.
/// The microphone is open from startDictation() until stopDictation(),
/// cancelDictation() or an error, never longer.
///
/// Reading aloud keeps a queue: speak() adds a text, which is said after the
/// ones before it, `pauseSeconds` apart. Markdown is read as plain text, a
/// table a row at a time, code blocks and long links and paths shortened
/// (speakableText()).
class SpeechService : public QObject, private SpeechBackend::Listener
{
    Q_OBJECT

    // Dictation
    /// "idle", "authorizing" (waiting for the person to allow the
    /// microphone or speech recognition), "listening" (the microphone is
    /// open), or "finishing" (closed, the final text on its way).
    Q_PROPERTY(QString dictationState READ dictationState NOTIFY dictationStateChanged)
    /// The microphone is open (dictationState "listening").
    Q_PROPERTY(bool listening READ listening NOTIFY dictationStateChanged)
    /// How loud the microphone is, 0 to 1, for each buffer of audio heard
    /// while listening; 0 otherwise.
    Q_PROPERTY(qreal audioLevel READ audioLevel NOTIFY audioLevelChanged)
    /// "granted", "denied", "restricted" or "undetermined" (never asked).
    /// Read again by refreshAccess(), and after the person answers.
    Q_PROPERTY(QString microphoneAccess READ microphoneAccess NOTIFY accessChanged)
    Q_PROPERTY(QString recognitionAccess READ recognitionAccess NOTIFY accessChanged)
    /// The person's own voice: "authorized", "denied", "unsupported" (not on
    /// this Mac) or "undetermined" (never asked: requestPersonalVoiceAccess()).
    Q_PROPERTY(QString personalVoiceAccess READ personalVoiceAccess NOTIFY accessChanged)
    /// The locale dictation recognizes, as dictationLocales() names it; ""
    /// for the system's.
    Q_PROPERTY(QString dictationLocale READ dictationLocale WRITE setDictationLocale NOTIFY dictationLocaleChanged)
    /// Lets dictation send the audio to Apple when this Mac cannot recognize
    /// the locale itself, without asking each time.
    Q_PROPERTY(bool allowServerRecognition READ allowServerRecognition WRITE setAllowServerRecognition NOTIFY allowServerRecognitionChanged)

    // Reading aloud
    /// Something is being said, or waits its turn.
    Q_PROPERTY(bool speaking READ speaking NOTIFY speakingChanged)
    /// The id of the text being said now; "" between two, and when none is.
    Q_PROPERTY(QString speakingId READ speakingId NOTIFY speakingChanged)
    /// The ids of the texts waiting, in the order they will be said.
    Q_PROPERTY(QStringList queuedIds READ queuedIds NOTIFY speakingChanged)
    /// The voices installed, each {id, name, language (BCP 47),
    /// languageName, quality ("default", "enhanced" or "premium"),
    /// novelty (bool), personal (bool: the person's Personal Voice, listed
    /// once personalVoiceAccess is "authorized")}, by language name, the
    /// best first.
    Q_PROPERTY(QVariantList voices READ voices NOTIFY voicesChanged)
    /// The voice's id; "" for the system's default voice, "system" for the
    /// System voice set in System Settings' Read & Speak, Siri's included.
    Q_PROPERTY(QString voice READ voice WRITE setVoice NOTIFY voiceSettingsChanged)
    /// Speed, 0 (slowest) to 1 (fastest); 0.5 is the voice's normal speed.
    Q_PROPERTY(qreal rate READ rate WRITE setRate NOTIFY voiceSettingsChanged)
    /// 0.5 (lower) to 2 (higher); 1 is the voice's own.
    Q_PROPERTY(qreal pitch READ pitch WRITE setPitch NOTIFY voiceSettingsChanged)
    /// 0 to 1, of the Mac's own volume.
    Q_PROPERTY(qreal volume READ volume WRITE setVolume NOTIFY voiceSettingsChanged)
    /// A text clearly in another language than the voice's is said by the
    /// system's voice for that language.
    Q_PROPERTY(bool matchLanguage READ matchLanguage WRITE setMatchLanguage NOTIFY voiceSettingsChanged)
    /// A fenced code block is said as "Code block, N lines." instead of read.
    Q_PROPERTY(bool skipCodeBlocks READ skipCodeBlocks WRITE setSkipCodeBlocks NOTIFY voiceSettingsChanged)
    /// A web address is said as "link to <host>", and a path of three parts
    /// or more as its last part.
    Q_PROPERTY(bool shortenLinks READ shortenLinks WRITE setShortenLinks NOTIFY voiceSettingsChanged)
    /// Silence between two texts of the queue, 0 to 5 seconds.
    Q_PROPERTY(qreal pauseSeconds READ pauseSeconds WRITE setPauseSeconds NOTIFY voiceSettingsChanged)

public:
    /// With the Mac's backend when `backend` is null.
    explicit SpeechService(std::unique_ptr<SpeechBackend> backend = nullptr, QObject *parent = nullptr);
    ~SpeechService() override;

    QString dictationState() const { return m_dictationState; }
    bool listening() const { return m_dictationState == QLatin1String("listening"); }
    qreal audioLevel() const { return m_audioLevel; }
    QString microphoneAccess() const { return m_microphoneAccess; }
    QString recognitionAccess() const { return m_recognitionAccess; }
    QString personalVoiceAccess() const { return m_personalVoiceAccess; }
    QString dictationLocale() const { return m_dictationLocale; }
    void setDictationLocale(const QString &locale);
    bool allowServerRecognition() const { return m_allowServer; }
    void setAllowServerRecognition(bool allow);

    bool speaking() const { return m_current.token != 0 || !m_queue.isEmpty(); }
    QString speakingId() const { return m_current.id; }
    QStringList queuedIds() const;
    QVariantList voices() const;
    QString voice() const { return m_voice; }
    void setVoice(const QString &voice);
    qreal rate() const { return m_rate; }
    void setRate(qreal rate);
    qreal pitch() const { return m_pitch; }
    void setPitch(qreal pitch);
    qreal volume() const { return m_volume; }
    void setVolume(qreal volume);
    bool matchLanguage() const { return m_matchLanguage; }
    void setMatchLanguage(bool on);
    bool skipCodeBlocks() const { return m_skipCode; }
    void setSkipCodeBlocks(bool on);
    bool shortenLinks() const { return m_shortenLinks; }
    void setShortenLinks(bool on);
    qreal pauseSeconds() const { return m_pauseSeconds; }
    void setPauseSeconds(qreal seconds);

    // Dictation

    /// Opens the microphone and recognizes what is said in dictationLocale,
    /// first asking the person to allow the microphone and speech
    /// recognition when they never were. On this Mac alone, unless it cannot
    /// recognize the locale and `allowServer` or allowServerRecognition is
    /// set. What is heard comes as dictationPartial(), then dictationFinal()
    /// once stopDictation() is called; or dictationError(). Pauses reading
    /// aloud until it ends, so that the microphone does not take it down.
    /// Does nothing while dictation runs already.
    Q_INVOKABLE void startDictation(bool allowServer = false);
    /// Closes the microphone: dictationFinal() follows, within 5 seconds.
    /// While still authorizing, ends it as cancelDictation() does.
    Q_INVOKABLE void stopDictation();
    /// Closes the microphone, and nothing more of it comes.
    Q_INVOKABLE void cancelDictation();
    /// Reads microphoneAccess and recognitionAccess again (the person may
    /// have changed them in System Settings).
    Q_INVOKABLE void refreshAccess();
    /// Opens System Settings at the privacy list `which` is in:
    /// "microphone" or "speechRecognition"; or at Accessibility's Personal
    /// Voice for "personalVoice".
    Q_INVOKABLE void openPrivacySettings(const QString &which);
    /// Asks the person to let the app use their Personal Voice, when never
    /// asked (personalVoiceAccess "undetermined"); accessChanged once they
    /// answer, and voicesChanged with their voices when they allow it.
    Q_INVOKABLE void requestPersonalVoiceAccess();
    /// The locales dictation can recognize, each {id, name}, by name.
    Q_INVOKABLE QVariantList dictationLocales() const;
    /// The locale "" stands for, as dictationLocales() names it; "" when
    /// the system's language can't be recognized.
    Q_INVOKABLE QString systemDictationLocale() const;
    /// How `locale` ("" the system's) can be recognized: "onDevice",
    /// "server" (only by Apple's servers), "unavailable" or "unsupported".
    Q_INVOKABLE QString recognitionSupport(const QString &locale) const;

    // Reading aloud

    /// Adds `text` to the queue, said once the texts before it are, as
    /// speakableText() has it; `id` names it in speakingId, started() and
    /// finished(). With `interrupt`, what is said or waits is stopped first
    /// (finished(id, false) for each). False, adding nothing, when nothing
    /// in `text` can be said.
    Q_INVOKABLE bool speak(const QString &text, const QString &id, bool interrupt = false);
    /// Stops the text being said and drops those waiting, each whose id
    /// starts with `idPrefix`; all of them for "". finished(id, false) for
    /// each.
    Q_INVOKABLE void stop(const QString &idPrefix = QString());
    /// Says a short sentence in voice `voiceId` ("" the system's default),
    /// at the rate, pitch and volume set, at once: what was being said or
    /// waited is stopped. Its id is "preview".
    Q_INVOKABLE void preview(const QString &voiceId);
    /// The voice "" stands for: {id, name, language}; empty when none.
    Q_INVOKABLE QVariantMap defaultVoice() const;
    /// `text` as it is read: Markdown as plain text, a table's rows each
    /// cell after its header's name, and the code blocks, links and paths as
    /// skipCodeBlocks and shortenLinks have them.
    Q_INVOKABLE QString speakableText(const QString &text) const;

signals:
    void dictationStateChanged();
    void audioLevelChanged();
    void accessChanged();
    void dictationLocaleChanged();
    void allowServerRecognitionChanged();
    /// The whole transcription of this dictation so far, not what was added.
    void dictationPartial(const QString &text);
    /// The transcription once the microphone closed; "" when nothing was heard.
    void dictationFinal(const QString &text);
    /// Dictation ended or did not start. `code` is one of
    /// "microphoneDenied", "microphoneRestricted", "recognitionDenied",
    /// "recognitionRestricted", "unsupportedLocale", "unavailable",
    /// "onDeviceUnavailable" (this Mac can't recognize the locale itself:
    /// startDictation(true) would send the audio to Apple), "noInput" or
    /// "failed"; `message` says it in a sentence.
    void dictationError(const QString &code, const QString &message);

    void speakingChanged();
    void voicesChanged();
    void voiceSettingsChanged();
    void started(const QString &id);
    /// `completed` false when it was stopped before its end.
    void finished(const QString &id, bool completed);

private:
    struct Item
    {
        QString id;
        QString text;
        QString voice;          // set only for a preview, which picks its own
        bool ownVoice = false;
        quint64 token = 0;      // 0 while it waits
    };

    // SpeechBackend::Listener
    void onAccessChanged() override;
    void onPersonalVoiceAccessChanged() override;
    void onRecognitionPartial(const QString &text) override;
    void onRecognitionFinal(const QString &text) override;
    void onRecognitionFailed(const QString &code, const QString &message) override;
    void onRecognitionLevel(qreal level) override;
    void onUtteranceStarted(quint64 token) override;
    void onUtteranceEnded(quint64 token, bool completed) override;
    void onVoicesChanged() override;

    void setDictationState(const QString &state);
    void setAudioLevel(qreal level);
    bool readAccess();
    void beginDictation();
    void failDictation(const QString &code, const QString &message);
    void endDictation();
    void sayNext();
    QString voiceForText(const QString &text) const;

    std::unique_ptr<SpeechBackend> m_backend;

    QString m_dictationState = QStringLiteral("idle");
    qreal m_audioLevel = 0;
    QString m_microphoneAccess;
    QString m_recognitionAccess;
    QString m_personalVoiceAccess;
    QString m_dictationLocale;
    bool m_allowServer = false;
    bool m_allowServerOnce = false;     // the startDictation() that is authorizing allowed it
    QString m_lastPartial;
    QTimer m_finishing;                 // a final result that never comes ends it anyway

    QList<Item> m_queue;
    Item m_current;                     // token 0: none is said now
    quint64 m_tokens = 0;
    QTimer m_pause;                     // between two texts of the queue
    bool m_heldForDictation = false;    // reading aloud waits while the microphone is open

    mutable QVariantList m_voices;
    mutable bool m_voicesRead = false;
    mutable QVariantList m_locales;
    QString m_voice;
    qreal m_rate = 0.5;
    qreal m_pitch = 1.0;
    qreal m_volume = 1.0;
    bool m_matchLanguage = true;
    bool m_skipCode = true;
    bool m_shortenLinks = true;
    qreal m_pauseSeconds = 1.0;
};

#endif // SPEECHSERVICE_H
