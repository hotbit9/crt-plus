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

#include "hangwatchdog.h"
#include "diagnostic_file.h"

#include <QCoreApplication>
#include <QProcess>
#include <QString>
#include <QStringList>
#include <QTimer>

#include <chrono>
#include <cstdarg>
#include <cstdio>
#include <ctime>
#include <unistd.h>

int64_t HangWatchdog::nowMs()
{
    using namespace std::chrono;
    return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}

HangWatchdog::~HangWatchdog()
{
    _running.store(false, std::memory_order_relaxed);
    if (_thread.joinable())
        _thread.join();
}

void HangWatchdog::start()
{
    if (_running.exchange(true, std::memory_order_relaxed))
        return;

    _lastBeatMs.store(nowMs(), std::memory_order_relaxed);

    // Heartbeat on the MAIN loop. A plain lambda timer parented to the app —
    // if the event loop is pumping, this fires and the timestamp stays fresh;
    // if the main thread is blocked anywhere, it goes stale. That staleness
    // IS the signal (rendering stalls that keep the loop pumping don't trip
    // it, which is correct — those aren't event-loop freezes).
    auto *beat = new QTimer(QCoreApplication::instance());
    beat->setInterval(kHeartbeatIntervalMs);
    beat->setTimerType(Qt::CoarseTimer);
    QObject::connect(beat, &QTimer::timeout, [this] {
        _lastBeatMs.store(nowMs(), std::memory_order_relaxed);
    });
    beat->start();

    _thread = std::thread([this] { watchdogLoop(); });
}

void HangWatchdog::watchdogLoop()
{
    while (_running.load(std::memory_order_relaxed)) {
        std::this_thread::sleep_for(std::chrono::milliseconds(kPollIntervalMs));

        const int64_t last = _lastBeatMs.load(std::memory_order_relaxed);
        const int64_t stalledFor = nowMs() - last;

        if (stalledFor > kStallThresholdMs) {
            if (!_capturedThisStall) {
                _capturedThisStall = true;
                _stallStartMs = last;
                captureStall(stalledFor);
            }
        } else if (_capturedThisStall) {
            // Heartbeat resumed — record how long the stall actually lasted.
            _capturedThisStall = false;
            logLine("stall recovered after ~%lld ms",
                    static_cast<long long>(last - _stallStartMs));
        }
    }
}

void HangWatchdog::noteEvent(const char *label)
{
    const int64_t ts = nowMs();
    std::lock_guard<std::mutex> lock(_eventMutex);
    Event &e = _events[_eventHead];
    e.ts = ts;
    std::snprintf(e.label, sizeof(e.label), "%s", label ? label : "");
    _eventHead = (_eventHead + 1) % kEventRing;
}

void HangWatchdog::captureStall(int64_t stalledForMs)
{
    if (_captures >= kMaxCapturesPerRun) {
        logLine("stall detected (%lld ms) but capture cap reached",
                static_cast<long long>(stalledForMs));
        return;
    }
    ++_captures;

    char stamp[32];
    time_t t = time(nullptr);
    struct tm tmv;
    localtime_r(&t, &tmv);
    strftime(stamp, sizeof(stamp), "%Y%m%d-%H%M%S", &tmv);

    const QString outFile = QString::fromStdString(diagnostic::path(
        "crt-plus-hang-" + std::string(stamp) + "-" + std::to_string(getpid()) +
        "-" + std::to_string(_captures) + ".txt"));
    const int fd = diagnostic::open_file(outFile.toStdString(), true);
    if (fd < 0) return;
    close(fd);

    // External sampler: /usr/bin/sample attaches from OUTSIDE the frozen
    // process and records all-thread stacks for 5s while the stall is live.
    // startDetached is safe off the main thread and must not wait — the whole
    // point is that WE are (partially) frozen right now.
    QProcess::startDetached(
        QStringLiteral("/usr/bin/sample"),
        { QString::number(getpid()), QStringLiteral("5"),
          QStringLiteral("-file"), outFile });

    logLine("main thread stalled >%lld ms — sampling to %s",
            static_cast<long long>(stalledForMs), outFile.toUtf8().constData());

    // Correlate: dump the UI-event markers that preceded this stall (oldest
    // first), timed relative to when the heartbeat first went stale. A
    // "tabSwitch->N" landing a few tens of ms before 0 is the smoking gun that
    // the freeze IS the tab switch; its absence disproves the hypothesis and
    // sends us looking elsewhere (display-mode change, backgrounding, etc.).
    {
        std::lock_guard<std::mutex> lock(_eventMutex);
        for (int i = 0; i < kEventRing; ++i) {
            const Event &e = _events[(_eventHead + i) % kEventRing];
            if (e.ts == 0)
                continue;
            logLine("  ui-event %+lldms: %s",
                    static_cast<long long>(e.ts - _stallStartMs), e.label);
        }
    }
}

void HangWatchdog::logLine(const char *fmt, ...)
{
    const int fd = diagnostic::open_file(diagnostic::path("crt-plus-hang.log"));
    if (fd < 0) return;
    FILE *f = fdopen(fd, "a");
    if (!f) { close(fd); return; }

    char stamp[32];
    time_t t = time(nullptr);
    struct tm tmv;
    localtime_r(&t, &tmv);
    strftime(stamp, sizeof(stamp), "%Y-%m-%d %H:%M:%S", &tmv);
    fprintf(f, "[%s] ", stamp);

    va_list ap;
    va_start(ap, fmt);
    vfprintf(f, fmt, ap);
    va_end(ap);

    fputc('\n', f);
    fclose(f);
}
