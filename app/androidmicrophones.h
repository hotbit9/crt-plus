// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef ANDROIDMICROPHONES_H
#define ANDROIDMICROPHONES_H

#include <QHash>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <memory>
#include <string>

class AndroidMicFeed;

/// The microphones of Android virtual devices: which of the Mac's audio
/// inputs each AVD's device hears when something on it records.
///
/// An AVD hears none until it is given one (setInput), and then that one
/// alone, for as long as the app runs and an emulator runs the AVD: one
/// AndroidMicFeed for the emulator, whichever panes show it, started when
/// the emulator is found running and ended when it is not, or when the AVD is
/// given no input again. The Mac's input is open only while something on the
/// device records, and is never another one than the one given: an input
/// that is gone leaves the device hearing silence.
class AndroidMicrophones : public QObject
{
    Q_OBJECT
    /// What each AVD that was given an input hears, by the AVD's name, each a
    /// map: input (the uid of the Mac's input it was given), running (an
    /// emulator runs the AVD, so a feed runs for it), helper (the feed's
    /// helper runs on the device: what records there hears the input),
    /// recordings (how many do now), hearing (the Mac's input is open now)
    /// and error (why the input cannot be heard, in a sentence; "" when it
    /// can). An AVD given no input has no entry.
    Q_PROPERTY(QVariantMap states READ states NOTIFY statesChanged)

public:
    explicit AndroidMicrophones(QObject *parent = nullptr);
    ~AndroidMicrophones() override;

    QVariantMap states() const { return m_states; }

    /// The Mac's audio inputs now, by name, each a map: uid, name, and
    /// macDefault (bool, the Mac's default input now).
    Q_INVOKABLE QVariantList inputs() const;
    /// The uid of the Mac's input AVD `avd` was given; "" for none.
    Q_INVOKABLE QString input(const QString &avd) const { return m_inputs.value(avd); }
    /// Has AVD `avd`'s device hear the Mac's audio input `uid`, one inputs()
    /// lists, from now on; "" for none, which gives the device its own
    /// microphone back. The first input given asks the person, once, to let
    /// CRT Plus use the microphone.
    Q_INVOKABLE void setInput(const QString &avd, const QString &uid);
    /// Every AVD's input at once, as setInput() gives each: a map of uids by
    /// AVD name, as the settings keep it. AVDs not in it are given none.
    Q_INVOKABLE void setInputs(const QVariantMap &inputs);

signals:
    void statesChanged();

private:
    struct Feed;

    void sync();
    void publish();
    void askForMicrophone();
    QString permissionError() const;

    QHash<QString, QString> m_inputs;                  // the uid each AVD was given, by AVD; none are empty
    QHash<QString, std::shared_ptr<Feed>> m_feeds;     // the feed of each of those whose emulator runs
    QVariantMap m_states;
    QTimer m_watch;                                    // while an AVD has an input: which emulators run
    std::string m_jar;                                 // the helper's jar, read once
    quint64 m_feedsMade = 0;
    bool m_asked = false;                              // the person was asked for the microphone, by this object
};

#endif // ANDROIDMICROPHONES_H
