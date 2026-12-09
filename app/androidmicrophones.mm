// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "androidmicrophones.h"

#include "androidemulator.h"
#include "androidmicfeed.h"

#include <QCollator>
#include <QFile>
#include <QPointer>

#include <algorithm>

#import <AVFoundation/AVFoundation.h>

namespace {

// How often the running emulators are looked up, while an AVD has an input:
// one that starts or ends is found within this.
constexpr int WatchMs = 2000;

} // namespace

// The feed of one AVD's emulator, and what it said last.
struct AndroidMicrophones::Feed
{
    quint64 id = 0;                 // tells what it says from what an earlier feed of the same AVD said
    QString serial;                 // the emulator it is for, as adb calls it
    QString problem;                // why no feed could be made for it; "" when one was
    AndroidMicFeed::State state;
    std::unique_ptr<AndroidMicFeed> feed;
};

AndroidMicrophones::AndroidMicrophones(QObject *parent)
    : QObject(parent)
{
    m_watch.setInterval(WatchMs);
    connect(&m_watch, &QTimer::timeout, this, &AndroidMicrophones::sync);
    QFile jar(QStringLiteral(":/androidmic/crtplus-mic.jar"));
    if (jar.open(QIODevice::ReadOnly))
        m_jar = jar.readAll().toStdString();
}

AndroidMicrophones::~AndroidMicrophones()
{
    // Before the object goes: a feed calls back from its own threads until
    // it is destroyed, and not after.
    m_feeds.clear();
}

QVariantList AndroidMicrophones::inputs() const
{
    QVariantList inputs;
    for (const MacAudioInput &input : macAudioInputs()) {
        inputs.append(QVariantMap{{QStringLiteral("uid"), QString::fromStdString(input.uid)},
                                  {QStringLiteral("name"), QString::fromStdString(input.name)},
                                  {QStringLiteral("macDefault"), input.macDefault}});
    }
    QCollator collator;
    collator.setNumericMode(true);
    std::sort(inputs.begin(), inputs.end(), [&collator](const QVariant &a, const QVariant &b) {
        return collator.compare(a.toMap().value(QStringLiteral("name")).toString(),
                                b.toMap().value(QStringLiteral("name")).toString()) < 0;
    });
    return inputs;
}

void AndroidMicrophones::setInput(const QString &avd, const QString &uid)
{
    if (avd.isEmpty() || m_inputs.value(avd) == uid)
        return;
    if (uid.isEmpty()) {
        m_inputs.remove(avd);
    } else {
        m_inputs.insert(avd, uid);
        askForMicrophone();
    }
    sync();
}

void AndroidMicrophones::setInputs(const QVariantMap &inputs)
{
    QHash<QString, QString> given;
    for (auto it = inputs.cbegin(); it != inputs.cend(); ++it) {
        const QString uid = it.value().toString();
        if (!it.key().isEmpty() && !uid.isEmpty())
            given.insert(it.key(), uid);
    }
    if (given == m_inputs)
        return;
    m_inputs = given;
    sync();
}

// Brings the feeds in line with the inputs given and the emulators running
// now: one feed for each AVD that has an input and an emulator.
void AndroidMicrophones::sync()
{
    QHash<QString, QString> serials;   // of the emulators running now, by AVD
    if (!m_inputs.isEmpty()) {
        for (const RunningEmulator &emulator : RunningEmulator::all()) {
            // The first that runs an AVD, as RunningEmulator::find() has it.
            if (emulator.consolePort > 0 && !serials.contains(emulator.avd))
                serials.insert(emulator.avd, QStringLiteral("emulator-%1").arg(emulator.consolePort));
        }
    }
    // A feed whose AVD has no input any more, or whose emulator ended or is
    // another one now, goes: its destructor closes the Mac's input and ends
    // its helper.
    for (auto it = m_feeds.begin(); it != m_feeds.end();) {
        if (!m_inputs.contains(it.key()) || serials.value(it.key()) != it.value()->serial)
            it = m_feeds.erase(it);
        else
            ++it;
    }
    for (auto it = m_inputs.cbegin(); it != m_inputs.cend(); ++it) {
        const QString avd = it.key();
        const QString serial = serials.value(avd);
        if (serial.isEmpty())
            continue;
        std::shared_ptr<Feed> &entry = m_feeds[avd];
        if (!entry) {
            entry = std::make_shared<Feed>();
            entry->id = ++m_feedsMade;
            entry->serial = serial;
            const QString adb = AndroidSdk::find().adb();
            if (adb.isEmpty()) {
                entry->problem = QStringLiteral("The Android SDK's adb was not found: install the SDK's Platform "
                                                "Tools in Android Studio's SDK Manager");
            } else {
                const quint64 id = entry->id;
                // Called on the feed's threads, and not once the feed is
                // destroyed, which this object outlives: taken up here.
                entry->feed = std::make_unique<AndroidMicFeed>(
                    adb.toStdString(), serial.toStdString(), m_jar, [this, avd, id](const AndroidMicFeed::State &state) {
                        QMetaObject::invokeMethod(this, [this, avd, id, state] {
                            const std::shared_ptr<Feed> feed = m_feeds.value(avd);
                            if (!feed || feed->id != id)
                                return;   // an earlier feed's
                            feed->state = state;
                            publish();
                        }, Qt::QueuedConnection);
                    });
            }
        }
        if (entry->feed)
            entry->feed->setInput(it.value().toStdString());
    }
    if (m_inputs.isEmpty())
        m_watch.stop();
    else if (!m_watch.isActive())
        m_watch.start();
    publish();
}

void AndroidMicrophones::publish()
{
    const QString denied = permissionError();
    QVariantMap states;
    for (auto it = m_inputs.cbegin(); it != m_inputs.cend(); ++it) {
        const std::shared_ptr<Feed> feed = m_feeds.value(it.key());
        QString error = denied;
        if (error.isEmpty() && feed)
            error = !feed->problem.isEmpty() ? feed->problem : QString::fromStdString(feed->state.error);
        states.insert(it.key(), QVariantMap{{QStringLiteral("input"), it.value()},
                                            {QStringLiteral("running"), feed != nullptr},
                                            {QStringLiteral("helper"), feed && feed->state.helper},
                                            {QStringLiteral("recordings"), feed ? feed->state.recordings : 0},
                                            {QStringLiteral("hearing"), feed && !feed->state.capturing.empty()},
                                            {QStringLiteral("error"), error}});
    }
    if (states == m_states)
        return;
    m_states = states;
    emit statesChanged();
}

// Why the Mac lets CRT Plus hear none of its inputs, in a sentence; "" when
// it does, or was not asked yet. A capture not allowed is not an error to
// CoreAudio: it hands over silence.
QString AndroidMicrophones::permissionError() const
{
    switch ([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio]) {
    case AVAuthorizationStatusDenied:
    case AVAuthorizationStatusRestricted:
        return QStringLiteral("CRT Plus is not allowed to use the Mac's audio inputs: allow it in System Settings > "
                              "Privacy & Security > Microphone");
    default:
        return {};
    }
}

// Asks the person to let CRT Plus use the microphone, when they were never
// asked: as an input is chosen, not at the first recording on the device,
// which would hear silence until they answered.
void AndroidMicrophones::askForMicrophone()
{
    if (m_asked || [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio] != AVAuthorizationStatusNotDetermined)
        return;
    m_asked = true;
    const QPointer<AndroidMicrophones> self(this);
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL) {
        // Answered on a queue of its own.
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self)
                self->publish();
        });
    }];
}
