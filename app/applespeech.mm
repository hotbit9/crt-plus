// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "speechservice.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QHash>
#include <QPointer>

#include <algorithm>
#include <cmath>
#include <iterator>

#import <Accessibility/Accessibility.h>
#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>
#import <NaturalLanguage/NaturalLanguage.h>
#import <Speech/Speech.h>

namespace {

QString fromNS(NSString *s)
{
    return s ? QString::fromNSString(s) : QString();
}

// How sure the language a text is in must be, and how long the text, before
// it is said in another voice: a word or two is too few to tell ("ok" reads
// as Polish).
constexpr double LanguageConfidence = 0.75;
constexpr int LanguageLetters = 10;

QString accessWord(NSInteger status, NSInteger denied, NSInteger restricted, NSInteger granted)
{
    if (status == granted)
        return QStringLiteral("granted");
    if (status == denied)
        return QStringLiteral("denied");
    if (status == restricted)
        return QStringLiteral("restricted");
    return QStringLiteral("undetermined");
}

// The recognizer of `locale`, "" the system's; nil when there is none for it.
// Owned by the caller.
SFSpeechRecognizer *newRecognizer(const QString &locale)
{
    if (locale.isEmpty())
        return [[SFSpeechRecognizer alloc] init];
    return [[SFSpeechRecognizer alloc] initWithLocale:[NSLocale localeWithLocaleIdentifier:locale.toNSString()]];
}

// The voice `id` names, "" the system's default; nil when it is gone.
AVSpeechSynthesisVoice *voiceNamed(const QString &id)
{
    return id.isEmpty() ? [AVSpeechSynthesisVoice voiceWithLanguage:nil] : [AVSpeechSynthesisVoice voiceWithIdentifier:id.toNSString()];
}

bool isSystemVoice(const QString &id)
{
    return id == QLatin1String(SpeechBackend::SystemVoice);
}

// SystemVoice is said by NSSpeechSynthesizer, whose speed is in words a
// minute and pitch a base note, where AVSpeechUtterance has a rate of 0 to 1
// and a pitch multiplier. Both reach the system's speech layer as multiples
// of the voice's own, which it logs (measured on macOS 26.7, the Siri voice
// the System voice was then):
// - 175 words a minute are 1x, each word less 0.004x and each word more
//   0.0048x (1 is 0.304x, 800 4x, the most); AVSpeech's 0.5 is 1x, and its
//   0.6, 0.7, 0.8, 0.9 and 1 say a sentence as long as 300, 400, 550, 700
//   and 800 words a minute do (1.6x to 4x: 1 + 6 times the rate over 0.5).
//   Below 0.5, 0.4, 0.3 and 0.2 match 2 times the rate as closely as the
//   lengths tell.
// - The multiplier passes as it is, and a pitch base `offset` notes from the
//   voice's own is the multiple below; 4 under it is the least (0.5x) and 16
//   over it the most (2x).
double wordsPerMinute(double rate)
{
    const double times = rate < 0.5 ? 2 * rate : 1 + 6 * (rate - 0.5);
    const double words = times < 1 ? 175 - (1 - times) / 0.004 : 175 + (times - 1) / 0.0048;
    return std::clamp(words, 1.0, 800.0);
}

double pitchBase(double ownBase, double multiplier)
{
    static const double offsets[][2] = {{-4, 0.5}, {-3, 0.6075}, {-2, 0.7309}, {-1, 0.8616}, {0, 1}, {2, 1.0806},
                                        {4, 1.171}, {6, 1.2725}, {8, 1.3865}, {11, 1.5841}, {16, 2}};
    const int last = int(std::size(offsets)) - 1;
    multiplier = std::clamp(multiplier, offsets[0][1], offsets[last][1]);
    for (int i = 1; i <= last; ++i) {
        if (multiplier <= offsets[i][1]) {
            const double along = (multiplier - offsets[i - 1][1]) / (offsets[i][1] - offsets[i - 1][1]);
            return ownBase + offsets[i - 1][0] + along * (offsets[i][0] - offsets[i - 1][0]);
        }
    }
    return ownBase + offsets[last][0];
}

// Where a silent backend renders an utterance in SystemVoice: NSSpeechSynthesizer
// writes only to a file. Removed once it ended.
QString silentFile(quint64 token)
{
    return QDir::temp().filePath(QStringLiteral("crt-plus-speech-%1-%2.aiff").arg(QCoreApplication::applicationPid()).arg(token));
}

} // namespace

class AppleSpeechBackend;

// AVSpeechSynthesizer's delegate, and each NSSpeechSynthesizer's: which
// utterance (or NSSpeechSynthesizer, one for each) started and ended, handed
// to the backend on Qt's thread whichever thread the synthesizer calls on.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
@interface CRTSpeechSynthesizerDelegate : NSObject <AVSpeechSynthesizerDelegate, NSSpeechSynthesizerDelegate> {
    QPointer<AppleSpeechBackend> _backend;
}
- (instancetype)initWithBackend:(AppleSpeechBackend *)backend;
@end
#pragma clang diagnostic pop

class AppleSpeechBackend : public QObject, public SpeechBackend
{
public:
    explicit AppleSpeechBackend(bool silent);
    ~AppleSpeechBackend() override;

    void setListener(Listener *listener) override { m_listener = listener; }

    QString microphoneAccess() const override;
    QString recognitionAccess() const override;
    void requestAccess() override;
    void openPrivacySettings(const QString &which) override;
    QString personalVoiceAccess() const override;
    void requestPersonalVoiceAccess() override;

    QVariantList recognitionLocales() const override;
    QString systemRecognitionLocale() const override;
    QString recognitionSupport(const QString &locale) const override;
    bool startRecognition(const QString &locale, bool onDeviceOnly, QString *code, QString *message) override;
    void finishRecognition() override;
    void cancelRecognition() override;

    QVariantList voices() const override;
    QString voiceLanguage(const QString &id) const override;
    QString voiceSample(const QString &id) const override;
    void prepareVoice(const QString &id) override;
    QString voiceFor(const QString &language) const override;
    QString languageOf(const QString &text) const override;
    void speak(const Utterance &utterance) override;
    void stopSpeaking() override;
    void pauseSpeaking() override;
    void continueSpeaking() override;

    // From CRTSpeechSynthesizerDelegate, on Qt's thread.
    void utteranceEvent(const void *utterance, bool started, bool completed);

private:
    // Runs `f` on Qt's thread with the backend, unless it is gone by then.
    // Safe from any thread: the guard is only looked at on Qt's.
    template <typename F>
    static void later(const QPointer<AppleSpeechBackend> &guard, F f)
    {
        QMetaObject::invokeMethod(QCoreApplication::instance(), [guard, f] {
            if (AppleSpeechBackend *backend = guard.data())
                f(backend);
        }, Qt::QueuedConnection);
    }
    void recognitionResult(quint64 session, const QString &text, bool isFinal, bool failed,
                           const QString &domain, long errorCode, const QString &errorText);
    void closeInput();
    void endRecognition();
    void speakWithSystemVoice(const Utterance &utterance);
    void speakWithAVSpeech(const Utterance &utterance, AVSpeechSynthesisVoice *voice);
    void systemVoiceReady();

    const bool m_silent;
    Listener *m_listener = nullptr;

    AVSpeechSynthesizer *m_synthesizer = nil;
    CRTSpeechSynthesizerDelegate *m_delegate = nil;
    // Each AVSpeechUtterance handed to m_synthesizer, and each
    // NSSpeechSynthesizer saying one in SystemVoice, retained until it ended,
    // by its token.
    QHash<const void *, quint64> m_utterances;
    id m_voicesObserver = nil;
    // NSSpeechSynthesizer's first one in a process takes about 0.4 s to make,
    // the next ones under a millisecond: the first is made on another thread
    // (prepareVoice()), and an utterance waits for it in m_waiting.
    enum class SystemVoiceState { Cold, Warming, Ready };
    SystemVoiceState m_systemVoice = SystemVoiceState::Cold;
    Utterance m_waiting;                            // token 0: none
    bool m_paused = false;

    quint64 m_session = 0;                          // the recognition now; what an earlier one says is dropped
    SFSpeechRecognizer *m_recognizer = nil;
    SFSpeechAudioBufferRecognitionRequest *m_request = nil;
    SFSpeechRecognitionTask *m_task = nil;
    AVAudioEngine *m_engine = nil;
    bool m_finishing = false;                       // the input is closed, the final result awaited
    QString m_lastText;
};

@implementation CRTSpeechSynthesizerDelegate

- (instancetype)initWithBackend:(AppleSpeechBackend *)backend
{
    if ((self = [super init]))
        _backend = backend;
    return self;
}

- (void)tell:(id)utterance started:(bool)started completed:(bool)completed
{
    // The pointer is only compared: the backend keeps the utterance until it ended.
    const void *key = utterance;
    QPointer<AppleSpeechBackend> backend = _backend;
    QMetaObject::invokeMethod(QCoreApplication::instance(), [backend, key, started, completed] {
        if (backend)
            backend->utteranceEvent(key, started, completed);
    }, Qt::QueuedConnection);
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didStartSpeechUtterance:(AVSpeechUtterance *)utterance
{
    Q_UNUSED(synthesizer);
    [self tell:utterance started:true completed:false];
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didFinishSpeechUtterance:(AVSpeechUtterance *)utterance
{
    Q_UNUSED(synthesizer);
    [self tell:utterance started:false completed:true];
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didCancelSpeechUtterance:(AVSpeechUtterance *)utterance
{
    Q_UNUSED(synthesizer);
    [self tell:utterance started:false completed:false];
}

// NO when stopped. Sent after stopSpeaking returned, never within it.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
- (void)speechSynthesizer:(NSSpeechSynthesizer *)sender didFinishSpeaking:(BOOL)finishedSpeaking
{
    [self tell:sender started:false completed:finishedSpeaking];
}
#pragma clang diagnostic pop

@end

AppleSpeechBackend::AppleSpeechBackend(bool silent)
    : m_silent(silent)
{
    m_synthesizer = [[AVSpeechSynthesizer alloc] init];
    m_delegate = [[CRTSpeechSynthesizerDelegate alloc] initWithBackend:this];
    m_synthesizer.delegate = m_delegate;
    // A voice downloaded in System Settings while the app runs shows in the list.
    QPointer<AppleSpeechBackend> guard(this);
    m_voicesObserver = [[[NSNotificationCenter defaultCenter]
        addObserverForName:AVSpeechSynthesisAvailableVoicesDidChangeNotification
                    object:nil
                     queue:nil
                usingBlock:^(NSNotification *) {
                    later(guard, [](AppleSpeechBackend *backend) {
                        if (backend->m_listener)
                            backend->m_listener->onVoicesChanged();
                    });
                }] retain];
}

AppleSpeechBackend::~AppleSpeechBackend()
{
    m_listener = nullptr;
    cancelRecognition();
    [[NSNotificationCenter defaultCenter] removeObserver:m_voicesObserver];
    [m_voicesObserver release];
    m_synthesizer.delegate = nil;
    [m_synthesizer stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    [m_synthesizer release];
    for (auto it = m_utterances.cbegin(); it != m_utterances.cend(); ++it) {
        id object = (id)it.key();
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        if ([object isKindOfClass:[NSSpeechSynthesizer class]]) {
            NSSpeechSynthesizer *speaker = object;
            speaker.delegate = nil;
            [speaker stopSpeaking];
        }
#pragma clang diagnostic pop
        if (m_silent)
            QFile::remove(silentFile(it.value()));
        [object release];
    }
    [m_delegate release];
}

// ACCESS //////////////////////////////////////////////////////////////////////

QString AppleSpeechBackend::microphoneAccess() const
{
    return accessWord([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio],
                      AVAuthorizationStatusDenied, AVAuthorizationStatusRestricted, AVAuthorizationStatusAuthorized);
}

QString AppleSpeechBackend::recognitionAccess() const
{
    return accessWord([SFSpeechRecognizer authorizationStatus], SFSpeechRecognizerAuthorizationStatusDenied,
                      SFSpeechRecognizerAuthorizationStatusRestricted, SFSpeechRecognizerAuthorizationStatusAuthorized);
}

void AppleSpeechBackend::requestAccess()
{
    QPointer<AppleSpeechBackend> guard(this);
    auto answered = [](AppleSpeechBackend *backend) {
        if (backend->m_listener)
            backend->m_listener->onAccessChanged();
    };
    // A silent backend asks nobody: the question would be the person's, on
    // behalf of the app the test runs in.
    if (m_silent) {
        later(guard, answered);
        return;
    }
    // Speech recognition is asked after the microphone, so that the two
    // questions do not stand one over the other.
    auto askRecognition = [guard, answered](AppleSpeechBackend *) {
        if ([SFSpeechRecognizer authorizationStatus] != SFSpeechRecognizerAuthorizationStatusNotDetermined) {
            later(guard, answered);
            return;
        }
        [SFSpeechRecognizer requestAuthorization:^(SFSpeechRecognizerAuthorizationStatus) {
            later(guard, answered);
        }];
    };
    if ([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio] == AVAuthorizationStatusNotDetermined) {
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL) {
            later(guard, askRecognition);
        }];
    } else {
        askRecognition(this);
    }
}

void AppleSpeechBackend::openPrivacySettings(const QString &which)
{
    if (m_silent)
        return;
    if (which == QLatin1String("personalVoice")) {
        // At "Allow applications to use your Personal Voice", from macOS 15;
        // Accessibility's page before, or when that fails.
        auto openAccessibility = [] {
            [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.universalaccess"]];
        };
        if (@available(macOS 15.0, *)) {
            QPointer<AppleSpeechBackend> guard(this);
            AXOpenSettingsFeature(AXSettingsFeaturePersonalVoiceAllowAppsToRequestToUse, ^(NSError *error) {
                if (error)
                    later(guard, [openAccessibility](AppleSpeechBackend *) { openAccessibility(); });
            });
        } else {
            openAccessibility();
        }
        return;
    }
    NSString *pane = which == QLatin1String("microphone") ? @"Privacy_Microphone" : @"Privacy_SpeechRecognition";
    NSString *address = [@"x-apple.systempreferences:com.apple.preference.security?" stringByAppendingString:pane];
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:address]];
}

QString AppleSpeechBackend::personalVoiceAccess() const
{
    switch (AVSpeechSynthesizer.personalVoiceAuthorizationStatus) {
    case AVSpeechSynthesisPersonalVoiceAuthorizationStatusAuthorized:
        return QStringLiteral("authorized");
    case AVSpeechSynthesisPersonalVoiceAuthorizationStatusDenied:
        return QStringLiteral("denied");
    case AVSpeechSynthesisPersonalVoiceAuthorizationStatusUnsupported:
        return QStringLiteral("unsupported");
    default:
        return QStringLiteral("undetermined");
    }
}

void AppleSpeechBackend::requestPersonalVoiceAccess()
{
    QPointer<AppleSpeechBackend> guard(this);
    auto answered = [](AppleSpeechBackend *backend) {
        if (backend->m_listener)
            backend->m_listener->onPersonalVoiceAccessChanged();
    };
    // The question is the system's own, with no text of the app's: Personal
    // Voice has no usage description in Info.plist.
    if (m_silent || AVSpeechSynthesizer.personalVoiceAuthorizationStatus != AVSpeechSynthesisPersonalVoiceAuthorizationStatusNotDetermined) {
        later(guard, answered);
        return;
    }
    [AVSpeechSynthesizer requestPersonalVoiceAuthorizationWithCompletionHandler:^(AVSpeechSynthesisPersonalVoiceAuthorizationStatus) {
        later(guard, answered);
    }];
}

// RECOGNITION /////////////////////////////////////////////////////////////////

QVariantList AppleSpeechBackend::recognitionLocales() const
{
    QVariantList locales;
    @autoreleasepool {
        for (NSLocale *locale in [SFSpeechRecognizer supportedLocales]) {
            NSString *id_ = locale.localeIdentifier;
            // Some have no name, such as hi-IN-translit: those by their id.
            const QString name = fromNS([[NSLocale currentLocale] localizedStringForLocaleIdentifier:id_]);
            locales.append(QVariantMap{
                {QStringLiteral("id"), fromNS(id_)},
                {QStringLiteral("name"), name.isEmpty() ? fromNS(id_) : name}});
        }
    }
    return locales;
}

QString AppleSpeechBackend::systemRecognitionLocale() const
{
    SFSpeechRecognizer *recognizer = newRecognizer(QString());
    const QString id = recognizer ? fromNS(recognizer.locale.localeIdentifier) : QString();
    [recognizer release];
    return id;
}

QString AppleSpeechBackend::recognitionSupport(const QString &locale) const
{
    SFSpeechRecognizer *recognizer = newRecognizer(locale);
    QString support = QStringLiteral("unsupported");
    if (recognizer) {
        if (recognizer.supportsOnDeviceRecognition)
            support = QStringLiteral("onDevice");
        else if (recognizer.isAvailable)
            support = QStringLiteral("server");
        else
            support = QStringLiteral("unavailable");
    }
    [recognizer release];
    return support;
}

bool AppleSpeechBackend::startRecognition(const QString &locale, bool onDeviceOnly, QString *code, QString *message)
{
    cancelRecognition();
    if (m_silent) {
        *code = QStringLiteral("noInput");
        *message = QStringLiteral("This backend hears nothing.");
        return false;
    }
    SFSpeechRecognizer *recognizer = newRecognizer(locale);
    if (!recognizer) {
        *code = QStringLiteral("unsupportedLocale");
        *message = SpeechService::tr("Speech in %1 can't be recognized.").arg(locale);
        return false;
    }
    if (onDeviceOnly && !recognizer.supportsOnDeviceRecognition) {
        [recognizer release];
        *code = QStringLiteral("onDeviceUnavailable");
        *message = SpeechService::tr("This Mac can't recognize %1 itself.").arg(locale);
        return false;
    }
    AVAudioEngine *engine = [[AVAudioEngine alloc] init];
    AVAudioInputNode *input = engine.inputNode;
    AVAudioFormat *format = [input outputFormatForBus:0];
    // A Mac with no audio input has an input node of no channels, and a tap
    // on it throws.
    if (format.channelCount == 0 || format.sampleRate <= 0) {
        [engine release];
        [recognizer release];
        *code = QStringLiteral("noInput");
        *message = SpeechService::tr("No microphone is connected.");
        return false;
    }
    SFSpeechAudioBufferRecognitionRequest *request = [[SFSpeechAudioBufferRecognitionRequest alloc] init];
    request.shouldReportPartialResults = YES;
    request.requiresOnDeviceRecognition = onDeviceOnly;
    request.addsPunctuation = YES;
    request.taskHint = SFSpeechRecognitionTaskHintDictation;

    const quint64 session = ++m_session;
    QPointer<AppleSpeechBackend> guard(this);
    // On an audio thread: the buffer goes to the recognizer there, and only
    // its loudness to Qt's thread.
    [input installTapOnBus:0 bufferSize:1024 format:format block:^(AVAudioPCMBuffer *buffer, AVAudioTime *) {
        [request appendAudioPCMBuffer:buffer];
        const float *samples = buffer.floatChannelData ? buffer.floatChannelData[0] : nullptr;
        const AVAudioFrameCount frames = buffer.frameLength;
        if (!samples || frames == 0)
            return;
        double sum = 0;
        for (AVAudioFrameCount i = 0; i < frames; ++i)
            sum += double(samples[i]) * samples[i];
        // -50 dB of full scale and below is silence, 0 dB the loudest.
        const double rms = std::sqrt(sum / frames);
        const double level = rms > 0 ? std::clamp((20 * std::log10(rms) + 50) / 50, 0.0, 1.0) : 0.0;
        later(guard, [session, level](AppleSpeechBackend *backend) {
            if (backend->m_session == session && !backend->m_finishing && backend->m_listener)
                backend->m_listener->onRecognitionLevel(level);
        });
    }];
    [engine prepare];
    NSError *error = nil;
    if (![engine startAndReturnError:&error]) {
        [input removeTapOnBus:0];
        [engine release];
        [request release];
        [recognizer release];
        *code = QStringLiteral("noInput");
        *message = error ? fromNS(error.localizedDescription) : SpeechService::tr("The microphone could not be opened.");
        return false;
    }
    m_recognizer = recognizer;
    m_request = request;
    m_engine = engine;
    m_finishing = false;
    m_lastText.clear();
    m_task = [[recognizer recognitionTaskWithRequest:request
                                       resultHandler:^(SFSpeechRecognitionResult *result, NSError *failure) {
        const QString text = result ? fromNS(result.bestTranscription.formattedString) : QString();
        const bool isFinal = result && result.isFinal;
        const QString domain = failure ? fromNS(failure.domain) : QString();
        const long errorCode = failure ? long(failure.code) : 0;
        const QString errorText = failure ? fromNS(failure.localizedDescription) : QString();
        const bool failed = failure != nil;
        later(guard, [session, text, isFinal, failed, domain, errorCode, errorText](AppleSpeechBackend *backend) {
            backend->recognitionResult(session, text, isFinal, failed, domain, errorCode, errorText);
        });
    }] retain];
    return true;
}

void AppleSpeechBackend::recognitionResult(quint64 session, const QString &text, bool isFinal, bool failed,
                                           const QString &domain, long errorCode, const QString &errorText)
{
    if (session != m_session || !m_task)
        return;
    Listener *listener = m_listener;
    if (failed) {
        // "No speech detected" once the input closed: nothing was said. Any
        // other failure after it keeps what was heard by then.
        const bool noSpeech = domain == QLatin1String("kAFAssistantErrorDomain") && errorCode == 1110;
        const QString heard = m_lastText;
        const bool finishing = m_finishing;
        endRecognition();
        if (!listener)
            return;
        if (noSpeech || (finishing && !heard.isEmpty()))
            listener->onRecognitionFinal(noSpeech ? QString() : heard);
        else
            listener->onRecognitionFailed(QStringLiteral("failed"), errorText);
        return;
    }
    if (isFinal) {
        endRecognition();
        if (listener)
            listener->onRecognitionFinal(text);
        return;
    }
    m_lastText = text;
    if (listener)
        listener->onRecognitionPartial(text);
}

// The microphone is closed, and the recognizer told no more audio comes.
void AppleSpeechBackend::closeInput()
{
    if (m_engine) {
        [m_engine stop];
        [m_engine.inputNode removeTapOnBus:0];
        [m_engine release];
        m_engine = nil;
    }
    [m_request endAudio];
}

void AppleSpeechBackend::endRecognition()
{
    ++m_session;
    closeInput();
    [m_task release];
    m_task = nil;
    [m_request release];
    m_request = nil;
    [m_recognizer release];
    m_recognizer = nil;
    m_finishing = false;
    m_lastText.clear();
}

void AppleSpeechBackend::finishRecognition()
{
    if (!m_task || m_finishing)
        return;
    m_finishing = true;
    closeInput();
}

void AppleSpeechBackend::cancelRecognition()
{
    if (!m_task && !m_engine)
        return;
    [m_task cancel];
    endRecognition();
}

// SYNTHESIS ///////////////////////////////////////////////////////////////////

QVariantList AppleSpeechBackend::voices() const
{
    QVariantList list;
    @autoreleasepool {
        NSLocale *here = [NSLocale currentLocale];
        for (AVSpeechSynthesisVoice *voice in [AVSpeechSynthesisVoice speechVoices]) {
            QString quality = QStringLiteral("default");
            if (voice.quality == AVSpeechSynthesisVoiceQualityPremium)
                quality = QStringLiteral("premium");
            else if (voice.quality == AVSpeechSynthesisVoiceQualityEnhanced)
                quality = QStringLiteral("enhanced");
            list.append(QVariantMap{
                {QStringLiteral("id"), fromNS(voice.identifier)},
                {QStringLiteral("name"), fromNS(voice.name)},
                {QStringLiteral("language"), fromNS(voice.language)},
                {QStringLiteral("languageName"), fromNS([here localizedStringForLocaleIdentifier:voice.language])},
                {QStringLiteral("quality"), quality},
                {QStringLiteral("novelty"), bool(voice.voiceTraits & AVSpeechSynthesisVoiceTraitIsNoveltyVoice)},
                {QStringLiteral("personal"), bool(voice.voiceTraits & AVSpeechSynthesisVoiceTraitIsPersonalVoice)}});
        }
    }
    return list;
}

QString AppleSpeechBackend::voiceLanguage(const QString &id) const
{
    // Read & Speak's System voice is the one it sets for the system's
    // language: the person's first. Not AVSpeechSynthesisVoice's
    // currentLanguageCode, which takes about 45 ms the first time, on the
    // thread that says the first reply.
    if (isSystemVoice(id)) {
        NSString *first = [NSLocale preferredLanguages].firstObject;
        return first ? fromNS(first) : fromNS([NSLocale currentLocale].languageCode);
    }
    AVSpeechSynthesisVoice *voice = voiceNamed(id);
    return voice ? fromNS(voice.language) : QString();
}

QString AppleSpeechBackend::voiceSample(const QString &id) const
{
    // NSSpeechSynthesizer names no System voice, and its sample is then
    // Samantha's ("Hello! My name is Samantha.").
    if (isSystemVoice(id))
        return QString();
    AVSpeechSynthesisVoice *voice = voiceNamed(id);
    if (!voice)
        return QString();
    // AVSpeechSynthesisVoice has no sample sentence; the older
    // NSSpeechSynthesizer has one for every voice, in its language, under the
    // same identifier. About 0.2 s the first time: asked for a preview only.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    NSString *sample = [NSSpeechSynthesizer attributesForVoice:voice.identifier][NSVoiceDemoText];
#pragma clang diagnostic pop
    return [sample isKindOfClass:[NSString class]] ? fromNS(sample) : QString();
}

QString AppleSpeechBackend::voiceFor(const QString &language) const
{
    AVSpeechSynthesisVoice *voice = [AVSpeechSynthesisVoice voiceWithLanguage:language.isEmpty() ? nil : language.toNSString()];
    return voice ? fromNS(voice.identifier) : QString();
}

QString AppleSpeechBackend::languageOf(const QString &text) const
{
    int letters = 0;
    for (const QChar c : text) {
        if (c.isLetter() && ++letters >= LanguageLetters)
            break;
    }
    if (letters < LanguageLetters)
        return QString();
    QString language;
    @autoreleasepool {
        NLLanguageRecognizer *recognizer = [[NLLanguageRecognizer alloc] init];
        [recognizer processString:text.toNSString()];
        NSDictionary<NLLanguage, NSNumber *> *best = [recognizer languageHypothesesWithMaximum:1];
        for (NLLanguage tag in best) {
            if (best[tag].doubleValue >= LanguageConfidence && ![tag isEqualToString:NLLanguageUndetermined])
                language = fromNS(tag);
        }
        [recognizer release];
    }
    return language;
}

void AppleSpeechBackend::prepareVoice(const QString &id)
{
    if (!isSystemVoice(id) || m_systemVoice != SystemVoiceState::Cold)
        return;
    m_systemVoice = SystemVoiceState::Warming;
    QPointer<AppleSpeechBackend> guard(this);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        // Made and dropped here, by itself: what it loads stays loaded for
        // those made on Qt's thread.
        @autoreleasepool {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            NSSpeechSynthesizer *speaker = [[NSSpeechSynthesizer alloc] initWithVoice:nil];
            [speaker objectForProperty:NSSpeechPitchBaseProperty error:nil];
            [speaker release];
#pragma clang diagnostic pop
        }
        later(guard, [](AppleSpeechBackend *backend) { backend->systemVoiceReady(); });
    });
}

void AppleSpeechBackend::systemVoiceReady()
{
    m_systemVoice = SystemVoiceState::Ready;
    if (!m_waiting.token || m_paused)
        return;
    const Utterance waiting = m_waiting;
    m_waiting = Utterance();
    speakWithSystemVoice(waiting);
}

void AppleSpeechBackend::speak(const Utterance &utterance)
{
    m_paused = false;
    if (isSystemVoice(utterance.voice)) {
        if (m_systemVoice == SystemVoiceState::Ready) {
            speakWithSystemVoice(utterance);
            return;
        }
        // One at a time is said; one still waiting was stopped, unsaid.
        if (m_waiting.token) {
            QPointer<AppleSpeechBackend> guard(this);
            const quint64 token = m_waiting.token;
            later(guard, [token](AppleSpeechBackend *backend) {
                if (backend->m_listener)
                    backend->m_listener->onUtteranceEnded(token, false);
            });
        }
        m_waiting = utterance;
        prepareVoice(utterance.voice);
        return;
    }
    // A voice removed since it was chosen: the system's.
    AVSpeechSynthesisVoice *voice = voiceNamed(utterance.voice);
    speakWithAVSpeech(utterance, voice ? voice : voiceNamed(QString()));
}

// With no voice given, NSSpeechSynthesizer speaks as Read & Speak's System
// voice is set, a Siri voice included, which it lists no more than
// AVSpeechSynthesizer does. Made for each utterance, so that it follows a
// change of that setting, and so that one stopped, which says so only
// later, is not taken for the next.
void AppleSpeechBackend::speakWithSystemVoice(const Utterance &utterance)
{
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    NSSpeechSynthesizer *speaker = [[NSSpeechSynthesizer alloc] initWithVoice:nil];
    if (!speaker) {
        speakWithAVSpeech(utterance, voiceNamed(QString()));
        return;
    }
    speaker.delegate = m_delegate;
    speaker.rate = float(wordsPerMinute(utterance.rate));
    speaker.volume = float(utterance.volume);
    const double ownBase = [[speaker objectForProperty:NSSpeechPitchBaseProperty error:nil] doubleValue];
    if (ownBase > 0)
        [speaker setObject:@(pitchBase(ownBase, utterance.pitch)) forProperty:NSSpeechPitchBaseProperty error:nil];
    m_utterances.insert(speaker, utterance.token);
    NSString *text = utterance.text.toNSString();
    const BOOL started = m_silent ? [speaker startSpeakingString:text toURL:[NSURL fileURLWithPath:silentFile(utterance.token).toNSString()]]
                                  : [speaker startSpeakingString:text];
    if (!started) {
        m_utterances.remove(speaker);
        speaker.delegate = nil;
        [speaker release];
        speakWithAVSpeech(utterance, voiceNamed(QString()));
        return;
    }
#pragma clang diagnostic pop
    // NSSpeechSynthesizer says when it ended, not when it started: as soon
    // as it took the text.
    QPointer<AppleSpeechBackend> guard(this);
    const void *key = speaker;
    later(guard, [key](AppleSpeechBackend *backend) { backend->utteranceEvent(key, true, false); });
}

void AppleSpeechBackend::speakWithAVSpeech(const Utterance &utterance, AVSpeechSynthesisVoice *voice)
{
    AVSpeechUtterance *u = [[AVSpeechUtterance alloc] initWithString:utterance.text.toNSString()];
    u.voice = voice;
    u.rate = float(AVSpeechUtteranceMinimumSpeechRate
                   + utterance.rate * (AVSpeechUtteranceMaximumSpeechRate - AVSpeechUtteranceMinimumSpeechRate));
    u.pitchMultiplier = float(utterance.pitch);
    u.volume = float(utterance.volume);
    // Kept, retained, until it ended: the delegate's pointer names it.
    m_utterances.insert(u, utterance.token);
    if (m_silent)
        [m_synthesizer writeUtterance:u toBufferCallback:^(AVAudioBuffer *) {}];
    else
        [m_synthesizer speakUtterance:u];
}

void AppleSpeechBackend::utteranceEvent(const void *utterance, bool started, bool completed)
{
    const auto it = m_utterances.constFind(utterance);
    if (it == m_utterances.cend())
        return;
    const quint64 token = it.value();
    if (!started) {
        m_utterances.erase(it);
        if (m_silent)
            QFile::remove(silentFile(token));
        // An NSSpeechSynthesizer that has spoken takes 20-30 ms to go, its
        // speech channel closed there and then. Not elsewhere: dropped off
        // Qt's thread, it held up the next one made on it for 120-170 ms.
        // Nor kept to say the next: it keeps the System voice it was made
        // with.
        [(id)utterance release];
    }
    if (!m_listener)
        return;
    if (started)
        m_listener->onUtteranceStarted(token);
    else
        m_listener->onUtteranceEnded(token, completed);
}

// Every NSSpeechSynthesizer saying an utterance in SystemVoice, for `f`.
template <typename F>
static void forEachSpeaker(const QHash<const void *, quint64> &utterances, F f)
{
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    for (auto it = utterances.cbegin(); it != utterances.cend(); ++it) {
        id object = (id)it.key();
        if ([object isKindOfClass:[NSSpeechSynthesizer class]])
            f((NSSpeechSynthesizer *)object);
    }
#pragma clang diagnostic pop
}

void AppleSpeechBackend::stopSpeaking()
{
    m_paused = false;
    [m_synthesizer stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    forEachSpeaker(m_utterances, [](NSSpeechSynthesizer *speaker) { [speaker stopSpeaking]; });
#pragma clang diagnostic pop
    if (m_waiting.token) {
        const quint64 token = m_waiting.token;
        m_waiting = Utterance();
        QPointer<AppleSpeechBackend> guard(this);
        later(guard, [token](AppleSpeechBackend *backend) {
            if (backend->m_listener)
                backend->m_listener->onUtteranceEnded(token, false);
        });
    }
}

void AppleSpeechBackend::pauseSpeaking()
{
    m_paused = true;
    [m_synthesizer pauseSpeakingAtBoundary:AVSpeechBoundaryWord];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    forEachSpeaker(m_utterances, [](NSSpeechSynthesizer *speaker) { [speaker pauseSpeakingAtBoundary:NSSpeechWordBoundary]; });
#pragma clang diagnostic pop
}

void AppleSpeechBackend::continueSpeaking()
{
    m_paused = false;
    [m_synthesizer continueSpeaking];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    forEachSpeaker(m_utterances, [](NSSpeechSynthesizer *speaker) { [speaker continueSpeaking]; });
#pragma clang diagnostic pop
    if (m_waiting.token && m_systemVoice == SystemVoiceState::Ready)
        systemVoiceReady();
}

std::unique_ptr<SpeechBackend> makeAppleSpeechBackend(bool silent)
{
    return std::make_unique<AppleSpeechBackend>(silent);
}
