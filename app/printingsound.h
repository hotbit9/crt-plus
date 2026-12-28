// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef PRINTINGSOUND_H
#define PRINTINGSOUND_H

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantMap>

#include <memory>

class PrintingMixer;

/// The sound of Chat View printing a reply (RepliesView), `printingSound` in
/// QML: one sound while it prints at reading speed, another once it speeds
/// up, one at each paragraph, and a closing one, those of a ship's computer,
/// a teletype or another by name; and one for a prompt sent from Chat View's
/// box (sent()), by a name of its own. All of it is made here, none of it
/// recorded. Each pane, its `owner`, plays its own; those printing at once
/// share the level of one.
///
/// Silent, it opens no audio output: what it would play is mixed only when
/// render() asks, and every call is kept in `calls`, for tests.
class PrintingSound : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool silent READ silent CONSTANT)
    Q_PROPERTY(bool playing READ playing NOTIFY playingChanged)
    Q_PROPERTY(QStringList calls READ calls NOTIFY callsChanged)

public:
    explicit PrintingSound(bool silent = false, QObject *parent = nullptr);
    ~PrintingSound() override;

    bool silent() const { return m_silent; }
    bool playing() const { return !m_printing.isEmpty(); }
    QStringList calls() const { return m_calls; }

    /// The printing's sound, for `owner`, at `volume` (0 to 1); `fast` once
    /// it runs faster than reading speed; `name` one of ProfileTools.js's
    /// PRINTING_SOUNDS. Again while it plays, it only follows `fast` and
    /// `volume`. Another owner's goes on beside it.
    Q_INVOKABLE void print(const QString &owner, qreal volume, bool fast, const QString &name);
    /// A paragraph was printed: its sound, the printing's held for it.
    Q_INVOKABLE void paragraph(const QString &owner);
    /// The printing ended or was let go: the closing sound, if `owner` plays.
    Q_INVOKABLE void stop(const QString &owner);
    /// A prompt `owner` sent: its sound at `volume`, `name` one of
    /// ProfileTools.js's PROMPT_SOUNDS ("none" plays nothing), after the closing
    /// one if that plays, so that neither cuts into the other.
    Q_INVOKABLE void sent(const QString &owner, qreal volume, const QString &name);

    /// Tests: mixes `seconds` more of what plays (silent only) and returns
    /// its {peak, rms}.
    Q_INVOKABLE QVariantMap render(qreal seconds);
    Q_INVOKABLE void clearCalls();

signals:
    void playingChanged();
    void callsChanged();

private:
    void note(const QString &call);
    /// The mixer's voice of `owner`, one taken for it if it has none; -1
    /// when every voice plays.
    int voiceOf(const QString &owner);
    bool outputRuns() const;
    bool ensureOutput();
    void closeOutput();

    const bool m_silent;
    // The owners printing now, and the voice of each owner heard lately.
    QStringList m_printing;
    QHash<QString, int> m_voices;
    QStringList m_calls;
    std::unique_ptr<PrintingMixer> m_mixer;
    // The output closes a while after the last sound, so that an idle app
    // runs no audio thread.
    QTimer m_idle;
    QElapsedTimer m_failed;    // since an output would not open; else invalid
    void *m_output = nullptr;  // the AVAudioEngine, retained
};

#endif // PRINTINGSOUND_H
