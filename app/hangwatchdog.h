/*
    Copyright (c) 2026 Alex Fabri
    https://crtplus.fromhelloworld.com
    https://github.com/hotbit9

    This file is part of CRT Plus.

    CRT Plus is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    CRT Plus is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with CRT Plus.  If not, see <http://www.gnu.org/licenses/>.
*/

#pragma once

#include <atomic>
#include <cstdint>
#include <mutex>
#include <thread>

#include <QObject>
#include <QString>

/// Main-thread stall detector for the intermittent multi-second UI freezes
/// (e.g. the 10s+ tab-switch hang). Captures the evidence WHILE the freeze is
/// in progress, so an unreproducible-on-demand hang diagnoses itself the next
/// time it happens naturally:
///
///   - a 250ms heartbeat timer on the MAIN event loop bumps an atomic
///     monotonic timestamp;
///   - a detached watchdog thread polls it, and when the heartbeat goes stale
///     past kStallThresholdMs it spawns `/usr/bin/sample <ourpid> 5` — an
///     EXTERNAL process, so it can walk our stacks while the main thread is
///     blocked — writing a private, exclusively created 0600 sample file;
///   - when the heartbeat resumes, the approximate stall duration is appended
///     to the private 0600 hang log.
///
/// One capture per stall (re-arms on recovery), bounded per app run so a
/// pathological session can't fill /tmp. Costs one sleeping thread and one
/// timer tick when healthy. No Q_OBJECT — the heartbeat is a plain QTimer
/// lambda owned by the application object.
class HangWatchdog
{
public:
    HangWatchdog() = default;
    ~HangWatchdog();

    HangWatchdog(const HangWatchdog &) = delete;
    HangWatchdog &operator=(const HangWatchdog &) = delete;

    /// Install the main-loop heartbeat and start the watchdog thread.
    /// Call once, after the QApplication exists.
    void start();

    /// Drop a short UI-event marker from the GUI thread (e.g. on tab switch).
    /// Cheap: just timestamps `label` into a small ring under a mutex — NO file
    /// I/O and nothing on the render path. The ring is dumped into the stall
    /// log at the NEXT capture, so every future freeze self-reports the UI
    /// events that immediately preceded it — this answers "was the freeze
    /// actually the tab switch, or coincidental?" without another repro. The
    /// stall itself is in the Qt→QuartzCore→Metal present pipeline (render
    /// thread blocked in -[CAMetalLayer nextDrawable]); no app code is in that
    /// hot path, so this correlation is the missing piece the /usr/bin/sample
    /// stack alone can't give us.
    void noteEvent(const char *label);

private:
    void watchdogLoop();
    void captureStall(int64_t stalledForMs);
    void logLine(const char *fmt, ...);

    static int64_t nowMs();

    static constexpr int kHeartbeatIntervalMs = 250;
    static constexpr int kPollIntervalMs = 500;
    static constexpr int kStallThresholdMs = 2500;
    static constexpr int kMaxCapturesPerRun = 20;
    static constexpr int kEventRing = 24;

    struct Event {
        int64_t ts = 0;
        char label[28] = {0};
    };

    std::atomic<int64_t> _lastBeatMs{0};
    std::atomic<bool> _running{false};
    std::thread _thread;
    int _captures = 0;
    bool _capturedThisStall = false;
    int64_t _stallStartMs = 0;

    // GUI thread writes via noteEvent(); watchdog thread reads in captureStall().
    Event _events[kEventRing];
    int _eventHead = 0;
    std::mutex _eventMutex;
};

/// Thin QML-facing bridge so QML can drop markers into the watchdog's ring via
/// `hangProbe.note("tabSwitch->2")`. Kept separate from HangWatchdog so the
/// latter stays Q_OBJECT-free (its heartbeat is a plain lambda timer).
class HangWatchdogBridge : public QObject
{
    Q_OBJECT
public:
    explicit HangWatchdogBridge(HangWatchdog *watchdog, QObject *parent = nullptr)
        : QObject(parent), _watchdog(watchdog) {}

    Q_INVOKABLE void note(const QString &label)
    {
        if (_watchdog)
            _watchdog->noteEvent(label.toUtf8().constData());
    }

private:
    HangWatchdog *_watchdog;
};
