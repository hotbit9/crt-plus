// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef DEVICECONTROL_H
#define DEVICECONTROL_H

#include <QByteArray>
#include <QHash>
#include <QObject>
#include <QProcessEnvironment>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

#include <functional>
#include <memory>

class AndroidEmulators;

// What AI tools set on a simulator pane's device beyond its screen, for tests
// that must run the same way each time and not load the Mac more than they
// need (SimulatorTools.js: SIMULATOR_SETTINGS, SIMULATOR_PERFORMANCE,
// SIMULATOR_APP and SIMULATOR_LOAD). A simulated Apple device is named by its
// udid and reached with Xcode's simctl; an Android virtual device by its AVD's
// name, reached with the SDK's adb on the emulator that runs it. Every call
// answers once, through finished() from the event loop, never within the call.
//
// Values are checked here as well as in SimulatorTools.js: what reaches the
// device's own shell (adb shell) is put together from checked words alone,
// never quoted, so nothing in them can be read as more of the command.
class DeviceControl : public QObject
{
    Q_OBJECT

public:
    explicit DeviceControl(AndroidEmulators *emulators, QObject *parent = nullptr);
    ~DeviceControl() override;

    /// The device's determinism settings: with `changes` empty, read; else
    /// set those given, then read them all back. `platform` "ios" (device a
    /// udid, booted) or "android" (device an AVD an emulator runs). Keys:
    /// animations ("on"/"off"), animation_scale (Android), reduce_motion
    /// (iOS), status_bar ("clear" or a map), language, locale, time_zone
    /// (Android), font_scale, content_size (iOS). The result: platform,
    /// settings (each as the device has it now), changed (the keys set),
    /// needs_reboot (keys that take effect at the next boot), notes.
    Q_INVOKABLE int settings(const QString &platform, const QString &device, const QVariantMap &changes);
    /// The device's host processes' priority ("normal", "low",
    /// "background"), and for an AVD its next boot's cores, memory_mb, gpu,
    /// boot ("quick"/"cold") and save_snapshot, kept for this app's session
    /// unless `persist` writes them to the AVD's config.ini; with `changes`
    /// empty, read. The result: processes, priority, and for an AVD running
    /// (as its emulator was started), next_boot, avd_config and needs_reboot.
    Q_INVOKABLE int performance(const QString &platform, const QString &device, const QVariantMap &changes);
    /// An app on the device: action "install" (args.path), "launch",
    /// "terminate", "clear_data", "uninstall" (args.app, its bundle id or
    /// package) or "list". Launch takes arguments, environment, language,
    /// locale and time_zone on iOS (for that launch alone), language and
    /// locale on Android (the app's own locales), and relaunch.
    Q_INVOKABLE int app(const QString &platform, const QString &device, const QString &action,
                        const QVariantMap &args);
    /// The Mac's load and each of `devices`' CPU use: `devices` a list of
    /// maps { key, platform, device }, sampled `sampleMs` apart. The result:
    /// load_average, cores, busy, and devices, each { key, cpu_percent,
    /// processes, priority }.
    Q_INVOKABLE int load(const QVariantList &devices, int sampleMs);

signals:
    void finished(int request, bool ok, const QString &error, const QVariantMap &result);

private:
    /// What a program gave: its exit code, -1 when it could not be run or
    /// ran out of time (`err` then says why), and what it printed.
    struct Output
    {
        int code = -1;
        QByteArray out;
        QByteArray err;
        bool ok() const { return code == 0; }
    };
    using Ran = std::function<void(const Output &)>;
    struct Command
    {
        QString program;
        QStringList args;
        QProcessEnvironment environment;   // empty: the app's own
        int timeoutMs = 30000;
    };

    int next();
    void answer(int request, bool ok, const QString &error, const QVariantMap &result = {});
    void fail(int request, const QString &error);
    void run(const Command &command, Ran done);
    void runAll(const QList<Command> &commands, std::function<void(const QList<Output> &)> done);

    Command simctl(const QString &udid, const QStringList &args) const;
    bool androidTarget(int request, const QString &avd, QString &serial);
    Command adbShell(const QString &serial, const QString &script) const;
    Command adb(const QString &serial, const QStringList &args) const;

    void iosSettings(int request, const QString &udid, const QVariantMap &changes);
    void iosReadSettings(int request, const QString &udid, const QVariantMap &done);
    void androidSettings(int request, const QString &avd, const QVariantMap &changes);
    void iosApp(int request, const QString &udid, const QString &action, const QVariantMap &args);
    void androidApp(int request, const QString &avd, const QString &action, const QVariantMap &args);

    AndroidEmulators *m_emulators;
    int m_lastRequest = 0;
    /// Each AVD's status bar as SIMULATOR_SETTINGS last set it: Android's
    /// demo mode takes it, but says nothing back.
    QHash<QString, QVariantMap> m_androidStatusBars;
};

#endif // DEVICECONTROL_H
