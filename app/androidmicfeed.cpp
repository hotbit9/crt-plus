// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "androidmicfeed.h"

#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/CoreAudio.h>

#include <algorithm>
#include <atomic>
#include <cerrno>
#include <chrono>
#include <condition_variable>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <mutex>
#include <poll.h>
#include <pthread.h>
#include <pthread/qos.h>
#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>
#include <thread>
#include <time.h>
#include <unistd.h>

extern char **environ;

namespace {

constexpr int Rate = 48000;
constexpr int BlockFrames = 960;   // 20 ms: what one 'A' frame carries
constexpr int RingBlocks = 100;    // 2 s of blocks that wait for adb to take them
constexpr int QueueBuffers = 32;   // 640 ms the capture can fill while this process is not scheduled
constexpr int PingMs = 2000;       // the helper ends itself after 15 s without a byte
const char *const DeviceJar = "/data/local/tmp/crtplus-mic.jar";

std::atomic<int> g_threads{0};

// This Mac's clock, in the time base of an AudioTimeStamp's host time.
double seconds()
{
    return double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9;
}

std::string text(CFStringRef s)
{
    if (!s)
        return {};
    std::vector<char> buffer(size_t(CFStringGetMaximumSizeForEncoding(CFStringGetLength(s), kCFStringEncodingUTF8)) + 1);
    return CFStringGetCString(s, buffer.data(), CFIndex(buffer.size()), kCFStringEncodingUTF8) ? std::string(buffer.data())
                                                                                                : std::string();
}

std::string stringProperty(AudioObjectID object, AudioObjectPropertySelector selector)
{
    const AudioObjectPropertyAddress address = {selector, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    CFStringRef value = nullptr;
    UInt32 size = sizeof(value);
    if (AudioObjectGetPropertyData(object, &address, 0, nullptr, &size, &value) != noErr || !value)
        return {};
    const std::string result = text(value);
    CFRelease(value);
    return result;
}

struct Block
{
    uint32_t seq;
    uint32_t ms;                // when its first frame was heard, on this Mac's clock
    int16_t pcm[BlockFrames];   // mono
};

} // namespace

std::vector<MacAudioInput> macAudioInputs()
{
    std::vector<MacAudioInput> inputs;
    const AudioObjectPropertyAddress all = {kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal,
                                            kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &all, 0, nullptr, &size) != noErr || size == 0)
        return inputs;
    std::vector<AudioObjectID> devices(size / sizeof(AudioObjectID));
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &all, 0, nullptr, &size, devices.data()) != noErr)
        return inputs;
    devices.resize(size / sizeof(AudioObjectID));
    const AudioObjectPropertyAddress defaultInput = {kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal,
                                                     kAudioObjectPropertyElementMain};
    AudioObjectID macDefault = kAudioObjectUnknown;
    size = sizeof(macDefault);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &defaultInput, 0, nullptr, &size, &macDefault) != noErr)
        macDefault = kAudioObjectUnknown;
    for (AudioObjectID device : devices) {
        const AudioObjectPropertyAddress streams = {kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput,
                                                    kAudioObjectPropertyElementMain};
        UInt32 streamsSize = 0;
        if (AudioObjectGetPropertyDataSize(device, &streams, 0, nullptr, &streamsSize) != noErr || streamsSize == 0)
            continue;   // an output only
        MacAudioInput input;
        input.uid = stringProperty(device, kAudioDevicePropertyDeviceUID);
        if (input.uid.empty())
            continue;
        input.name = stringProperty(device, kAudioObjectPropertyName);
        if (input.name.empty())
            input.name = input.uid;
        input.macDefault = macDefault != kAudioObjectUnknown && device == macDefault;
        inputs.push_back(input);
    }
    return inputs;
}

struct AndroidMicFeed::Impl
{
    std::string adb, serial, jar, helperOptions;

    std::mutex callbackLock;   // held to call either; the destructor clears them under it
    Changed changed;
    Log log;

    std::mutex lock;   // everything down to ioLock
    std::condition_variable controlWake, writerWake;
    bool quitting = false;
    std::string chosen;
    int helperIn = -1;        // the write end of the helper's standard input; -1 for no helper
    pid_t helperPid = 0;
    bool ready = false;       // the helper said READY: it reads frames now
    int onMix = 0;            // recordings the helper reports on its mix
    double lastOnMix = 0;     // when there last was one
    Block ring[RingBlocks];
    int ringHead = 0, ringCount = 0;
    bool streamStart = false; // the next block is the first of a capture: 'S' goes before it
    uint32_t seq = 0;
    int16_t carry[BlockFrames];
    int carried = 0;
    std::string capturing;
    std::string captureError, helperError;   // why the input cannot be heard: the Mac's side, the device's
    State state;
    double lastCallback = 0;
    long captured = 0, held = 0, shed = 0, sent = 0, restarts = 0;
    double maxCallbackGap = 0, maxWrite = 0, maxTick = 0;
    int maxRing = 0;
    bool hostTimes = false;

    // Held to write to the helper's standard input, and to close it: so the descriptor is never closed, and its
    // number given to another file, under a write. Taken before `lock`, never after.
    std::mutex ioLock;
    std::atomic<bool> ioAbort{false};

    // The control thread's.
    AudioQueueRef queue = nullptr;
    std::string queueUid;
    double queueStarted = 0, retryAt = 0;

    std::thread control;

    __attribute__((format(printf, 2, 3))) void say(const char *format, ...)
    {
        char line[2048];
        va_list arguments;
        va_start(arguments, format);
        vsnprintf(line, sizeof(line), format, arguments);
        va_end(arguments);
        std::lock_guard<std::mutex> c(callbackLock);
        if (log)
            log(line);
    }

    bool isQuitting()
    {
        std::lock_guard<std::mutex> l(lock);
        return quitting;
    }

    // Waits, or less when the feed is destroyed meanwhile.
    void pause(int ms)
    {
        std::unique_lock<std::mutex> l(lock);
        const auto until = std::chrono::steady_clock::now() + std::chrono::milliseconds(ms);
        while (!quitting && std::chrono::steady_clock::now() < until)
            writerWake.wait_until(l, until);
    }

    // --- The Mac's input -------------------------------------------------------------------------------------------

    static void heard(void *context, AudioQueueRef queue, AudioQueueBufferRef buffer, const AudioTimeStamp *time, UInt32,
                      const AudioStreamPacketDescription *)
    {
        Impl *d = static_cast<Impl *>(context);
        const int frames = int(buffer->mAudioDataByteSize / 2);
        const bool hostTime = time && (time->mFlags & kAudioTimeStampHostTimeValid) && time->mHostTime != 0;
        const double at = hostTime ? double(AudioConvertHostTimeToNanos(time->mHostTime)) / 1e9
                                   : seconds() - double(frames) / Rate;
        d->take(static_cast<const int16_t *>(buffer->mAudioData), frames, at, hostTime);
        AudioQueueEnqueueBuffer(queue, buffer, 0, nullptr);
    }

    // Cuts what the capture hands over into blocks for the writer. `at` is when the first frame was heard.
    void take(const int16_t *in, int frames, double at, bool hostTime)
    {
        std::lock_guard<std::mutex> l(lock);
        const double now = seconds();
        if (lastCallback > 0 && now - lastCallback > maxCallbackGap)
            maxCallbackGap = now - lastCallback;
        lastCallback = now;
        hostTimes = hostTime;
        int used = 0;
        while (used < frames) {
            const int n = std::min(frames - used, BlockFrames - carried);
            memcpy(carry + carried, in + used, size_t(n) * 2);
            carried += n;
            used += n;
            if (carried < BlockFrames)
                break;
            carried = 0;
            if (onMix <= 0) {
                // The input is kept open for a moment after the last recording left the mix, so the next one finds
                // it running, but nothing heard then is sent: the device would play it to no one, and the next
                // recording would start with it.
                held++;
                continue;
            }
            if (ringCount == RingBlocks) {
                ringHead = (ringHead + 1) % RingBlocks;
                ringCount--;
                shed++;
            }
            Block &block = ring[(ringHead + ringCount) % RingBlocks];
            block.seq = seq++;
            block.ms = uint32_t(int64_t((at + double(used - BlockFrames) / Rate) * 1000.0));
            memcpy(block.pcm, carry, sizeof(carry));
            ringCount++;
            captured++;
            maxRing = std::max(maxRing, ringCount);
        }
        writerWake.notify_all();
    }

    void stopCapture(const char *why)
    {
        if (!queue)
            return;
        // Not under `lock`: stopping waits for a callback that may be waiting for it.
        AudioQueueStop(queue, true);
        AudioQueueDispose(queue, true);
        queue = nullptr;
        say("CAPTURE_STOP %s %s", queueUid.c_str(), why);
        queueUid.clear();
        std::lock_guard<std::mutex> l(lock);
        capturing.clear();
        lastCallback = 0;
    }

    void failCapture(AudioQueueRef q, const std::string &uid, const char *step, OSStatus status, const char *sentence)
    {
        if (q)
            AudioQueueDispose(q, true);
        retryAt = seconds() + 1.0;
        bool fresh;
        {
            std::lock_guard<std::mutex> l(lock);
            fresh = captureError != sentence;
            captureError = sentence;
        }
        if (fresh)   // retried every second: said once
            say("CAPTURE_ERROR %s %s %d", step, uid.c_str(), int(status));
    }

    void startCapture(const std::string &uid)
    {
        AudioStreamBasicDescription format = {};
        format.mSampleRate = Rate;
        format.mFormatID = kAudioFormatLinearPCM;
        format.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
        format.mBytesPerPacket = 2;
        format.mFramesPerPacket = 1;
        format.mBytesPerFrame = 2;
        format.mChannelsPerFrame = 1;
        format.mBitsPerChannel = 16;
        AudioQueueRef q = nullptr;
        OSStatus status = AudioQueueNewInput(&format, heard, this, nullptr, nullptr, 0, &q);
        if (status != noErr)
            return failCapture(nullptr, uid, "new", status, "The Mac's audio input could not be opened.");
        CFStringRef device = CFStringCreateWithCString(nullptr, uid.c_str(), kCFStringEncodingUTF8);
        status = AudioQueueSetProperty(q, kAudioQueueProperty_CurrentDevice, &device, sizeof(device));
        CFRelease(device);
        if (status != noErr)
            return failCapture(q, uid, "device", status, "The chosen audio input is not connected to this Mac.");
        for (int i = 0; i < QueueBuffers; i++) {
            AudioQueueBufferRef buffer = nullptr;
            if (AudioQueueAllocateBuffer(q, BlockFrames * 2, &buffer) == noErr)
                AudioQueueEnqueueBuffer(q, buffer, 0, nullptr);
        }
        {
            std::lock_guard<std::mutex> l(lock);
            carried = 0;
            lastCallback = 0;
            streamStart = true;
        }
        queueStarted = seconds();
        status = AudioQueueStart(q, nullptr);
        // An input that is gone is refused here, not where it is named above
        // (measured: a uid the Mac no longer has is taken, then this).
        if (status != noErr)
            return failCapture(q, uid, "start", status,
                               status == kAudioQueueErr_InvalidDevice ? "The chosen audio input is not connected to this Mac."
                                                                      : "The chosen audio input could not be opened.");
        queue = q;
        queueUid = uid;
        {
            std::lock_guard<std::mutex> l(lock);
            capturing = uid;
            captureError.clear();
        }
        say("CAPTURE_START %s", uid.c_str());
    }

    void publish()
    {
        State now;
        {
            std::lock_guard<std::mutex> l(lock);
            now.helper = ready;
            now.recordings = onMix;
            now.capturing = capturing;
            now.error = helperError.empty() ? captureError : helperError;
            if (now == state)
                return;
            state = now;
        }
        std::lock_guard<std::mutex> c(callbackLock);
        if (changed)
            changed(now);
    }

    // Keeps the capture in line with the state: the chosen input while a recording is on the helper's mix, or was
    // less than HoldMs ago; nothing otherwise. An input that stops handing over audio is opened again.
    void controlLoop()
    {
        pthread_setname_np("crtplus-mic-control");
        double statAt = seconds();
        std::unique_lock<std::mutex> l(lock);
        while (!quitting) {
            const double now = seconds();
            const bool recording = onMix > 0 || (lastOnMix > 0 && (now - lastOnMix) * 1000 < HoldMs);
            const std::string want = ready && recording ? chosen : std::string();
            const bool stalled = queue && now - std::max(lastCallback, queueStarted) > (lastCallback > 0 ? 1.5 : 4.0);
            if (stalled)
                restarts++;
            l.unlock();
            if (queue && (stalled || want != queueUid))
                stopCapture(stalled ? "stalled" : want.empty() ? "idle" : "switch");
            if (!queue && !want.empty() && now >= retryAt)
                startCapture(want);
            if (want.empty()) {
                std::lock_guard<std::mutex> g(lock);
                captureError.clear();
            }
            publish();
            if (now - statAt >= 5) {
                statAt = now;
                l.lock();
                const long c = captured, h = held, s = shed, t = sent, r = restarts;
                const int m = onMix, ring = maxRing;
                const double gap = maxCallbackGap, write = maxWrite, tick = maxTick;
                const bool host = hostTimes;
                maxCallbackGap = maxWrite = maxTick = 0;
                maxRing = 0;
                l.unlock();
                say("STAT captured=%ld held=%ld shed=%ld sent=%ld restarts=%ld on_mix=%d capture=%s maxcb=%.0fms maxwrite=%.0fms "
                    "maxring=%d maxtick=%.0fms clock=%s",
                    c, h, s, t, r, m, queueUid.empty() ? "-" : queueUid.c_str(), gap * 1000, write * 1000, ring, tick * 1000,
                    host ? "host" : "now");
            }
            l.lock();
            if (quitting)
                break;
            const double before = seconds();
            const bool woken = controlWake.wait_for(l, std::chrono::milliseconds(50)) == std::cv_status::no_timeout;
            if (!woken)   // how late this thread runs: the Mac's own stalls, for the STAT line
                maxTick = std::max(maxTick, seconds() - before - 0.050);
        }
        l.unlock();
        stopCapture("quit");
    }

    // --- To the helper ---------------------------------------------------------------------------------------------

    // Writes all of it to the helper's standard input, `fd`, which does not block. False when it could not: adb
    // went, or the helper is being ended.
    bool writeAll(int fd, const uint8_t *bytes, size_t count, bool current)
    {
        std::lock_guard<std::mutex> io(ioLock);
        if (current) {
            std::lock_guard<std::mutex> l(lock);
            if (helperIn != fd)
                return false;
        }
        while (count > 0) {
            if (ioAbort.load())
                return false;
            const ssize_t written = ::write(fd, bytes, count);
            if (written > 0) {
                bytes += written;
                count -= size_t(written);
            } else if (written < 0 && errno == EAGAIN) {
                struct pollfd p = {fd, POLLOUT, 0};
                poll(&p, 1, 50);
            } else if (!(written < 0 && errno == EINTR)) {
                return false;
            }
        }
        return true;
    }

    void writerLoop()
    {
        pthread_setname_np("crtplus-mic-writer");
        pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
        uint8_t frame[1 + 11 + BlockFrames * 2];
        double lastWrite = seconds();
        std::unique_lock<std::mutex> l(lock);
        while (!quitting) {
            if (helperIn < 0 || !ready) {
                ringCount = 0;   // nobody to send to: what was heard is stale
                writerWake.wait_for(l, std::chrono::milliseconds(200));
                continue;
            }
            size_t n = 0;
            bool audio = false;
            if (ringCount > 0) {
                if (streamStart) {
                    frame[n++] = 'S';
                    streamStart = false;
                }
                const Block &block = ring[ringHead];
                const uint32_t bytes = sizeof(block.pcm);
                frame[n++] = 'A';
                frame[n++] = uint8_t(bytes >> 8);
                frame[n++] = uint8_t(bytes);
                for (int shift = 24; shift >= 0; shift -= 8)
                    frame[n++] = uint8_t(block.seq >> shift);
                for (int shift = 24; shift >= 0; shift -= 8)
                    frame[n++] = uint8_t(block.ms >> shift);
                memcpy(frame + n, block.pcm, bytes);   // s16le, as this Mac holds it
                n += bytes;
                ringHead = (ringHead + 1) % RingBlocks;
                ringCount--;
                audio = true;
            } else {
                writerWake.wait_for(l, std::chrono::milliseconds(200));
                if (quitting || helperIn < 0 || !ready || ringCount > 0 || (seconds() - lastWrite) * 1000 < PingMs)
                    continue;
                frame[n++] = 'P';
            }
            const int fd = helperIn;
            l.unlock();
            const double before = seconds();
            const bool written = writeAll(fd, frame, n, true);
            lastWrite = seconds();
            l.lock();
            if (written && audio) {
                sent++;
                maxWrite = std::max(maxWrite, lastWrite - before);
            }
        }
    }

    // Runs adb with `arguments` after "-s <serial>", for `timeoutMs` at most. Its exit code, -1 when it could not be
    // run or was ended; what it wrote, to `output` when given.
    int runAdb(const std::vector<std::string> &arguments, std::string *output, int timeoutMs)
    {
        int out[2];
        if (pipe(out) != 0)
            return -1;
        fcntl(out[0], F_SETFD, FD_CLOEXEC);
        std::vector<std::string> all = {adb, "-s", serial};
        all.insert(all.end(), arguments.begin(), arguments.end());
        std::vector<char *> argv;
        for (std::string &a : all)
            argv.push_back(a.data());
        argv.push_back(nullptr);
        posix_spawn_file_actions_t actions;
        posix_spawn_file_actions_init(&actions);
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0);
        posix_spawn_file_actions_adddup2(&actions, out[1], 1);
        posix_spawn_file_actions_adddup2(&actions, out[1], 2);
        posix_spawnattr_t attributes;
        posix_spawnattr_init(&attributes);
        posix_spawnattr_setflags(&attributes, POSIX_SPAWN_CLOEXEC_DEFAULT);
        pid_t pid = 0;
        const int failed = posix_spawn(&pid, adb.c_str(), &actions, &attributes, argv.data(), environ);
        posix_spawnattr_destroy(&attributes);
        posix_spawn_file_actions_destroy(&actions);
        close(out[1]);
        if (failed) {
            close(out[0]);
            return -1;
        }
        const double until = seconds() + timeoutMs / 1000.0;
        bool ended = false;
        char buffer[1024];
        while (!ended) {
            struct pollfd p = {out[0], POLLIN, 0};
            if (seconds() >= until || isQuitting())
                break;
            if (poll(&p, 1, 100) <= 0)
                continue;
            const ssize_t n = read(out[0], buffer, sizeof(buffer));
            if (n > 0 && output)
                output->append(buffer, size_t(n));
            else if (n == 0 || (n < 0 && errno != EINTR))
                ended = true;
        }
        close(out[0]);
        if (!ended)
            kill(pid, SIGKILL);
        int status = 0;
        while (waitpid(pid, &status, 0) < 0 && errno == EINTR) { }
        return ended && WIFEXITED(status) ? WEXITSTATUS(status) : -1;
    }

    void endHelperInput(int fd)
    {
        ioAbort = true;
        {
            std::lock_guard<std::mutex> io(ioLock);
            close(fd);
        }
        ioAbort = false;
    }

    // Why the device's helper does not run, in a sentence; "" when that is no fault (the device is starting up).
    void setError(const char *sentence)
    {
        {
            std::lock_guard<std::mutex> l(lock);
            if (helperError == sentence)
                return;
            helperError = sentence;
        }
        controlWake.notify_all();
    }

    // Runs the helper on the device until it ends. True when it got as far as READY.
    bool runHelper()
    {
        // One helper for a device: a copy left by an earlier feed, or brought back by a snapshot, would hold a second
        // mix for the same recordings. It is found by its command line, which --nice-name makes its name alone, and
        // which this shell's is not; its process name stays app_process's "main", so a pkill without -f finds none
        // (measured). The jar is sent anew each time, ahead of the frames, on the same standard input: one left on
        // the device may be cut short (measured: 0 bytes after the emulator was ended just after a push). `head` may
        // read past the count, so nothing follows the jar until the helper says READY.
        char script[1024];
        snprintf(script, sizeof(script),
                 "J=%s; pkill -f -x crtplus-mic && sleep 0.3; rm -f $J.new; head -c %zu > $J.new"
                 " && [ \"$(stat -c %%s $J.new)\" = %zu ] && mv -f $J.new $J"
                 " && CLASSPATH=$J exec app_process /system/bin --nice-name=crtplus-mic CrtMic %s;"
                 " echo EXIT 9 the helper could not be started",
                 DeviceJar, jar.size(), jar.size(), helperOptions.c_str());
        int in[2], out[2];
        if (pipe(in) != 0)
            return false;
        if (pipe(out) != 0) {
            close(in[0]);
            close(in[1]);
            return false;
        }
        fcntl(in[1], F_SETFD, FD_CLOEXEC);
        fcntl(out[0], F_SETFD, FD_CLOEXEC);
        fcntl(in[1], F_SETNOSIGPIPE, 1);   // adb gone is an error to see, not a signal that ends CRT Plus
        fcntl(in[1], F_SETFL, fcntl(in[1], F_GETFL) | O_NONBLOCK);
        std::string arguments[] = {adb, "-s", serial, "shell", "-T", script};
        char *argv[] = {arguments[0].data(), arguments[1].data(), arguments[2].data(), arguments[3].data(),
                        arguments[4].data(), arguments[5].data(), nullptr};
        posix_spawn_file_actions_t actions;
        posix_spawn_file_actions_init(&actions);
        posix_spawn_file_actions_adddup2(&actions, in[0], 0);
        posix_spawn_file_actions_adddup2(&actions, out[1], 1);
        posix_spawn_file_actions_adddup2(&actions, out[1], 2);
        posix_spawnattr_t attributes;
        posix_spawnattr_init(&attributes);
        posix_spawnattr_setflags(&attributes, POSIX_SPAWN_CLOEXEC_DEFAULT);
        pid_t pid = 0;
        const int failed = posix_spawn(&pid, adb.c_str(), &actions, &attributes, argv, environ);
        posix_spawnattr_destroy(&attributes);
        posix_spawn_file_actions_destroy(&actions);
        close(in[0]);
        close(out[1]);
        if (failed) {
            close(in[1]);
            close(out[0]);
            say("HELPER_SPAWN_FAILED %d", failed);
            return false;
        }
        const double started = seconds();
        say("HELPER_START pid=%d jar=%zu", int(pid), jar.size());
        if (!writeAll(in[1], reinterpret_cast<const uint8_t *>(jar.data()), jar.size(), false))
            say("HELPER_JAR_NOT_SENT %d", errno);
        {
            std::lock_guard<std::mutex> l(lock);
            helperIn = in[1];
            helperPid = pid;
            ready = false;
            onMix = 0;
            lastOnMix = 0;
        }
        bool inputOpen = true;

        bool wasReady = false, ended = false;
        double lastLine = seconds(), killAt = 0;
        std::string pending;
        char buffer[4096];
        auto endInput = [&] {
            if (!inputOpen)
                return;
            inputOpen = false;
            {
                std::lock_guard<std::mutex> l(lock);
                helperIn = -1;
                ready = false;
                onMix = 0;
                lastOnMix = 0;
                ringCount = 0;
            }
            controlWake.notify_all();
            endHelperInput(in[1]);   // the end of its input: the helper unregisters its mix and exits
        };
        while (!ended) {
            const double now = seconds();
            if (killAt == 0) {
                const char *why = nullptr;
                if (isQuitting())
                    why = "quit";
                else if (!wasReady && now - started > 30)
                    why = "not ready after 30 s";
                else if (wasReady && now - lastLine > 20)   // it writes a STAT line every 5 s
                    why = "silent for 20 s";
                if (why) {
                    say("HELPER_END %s", why);
                    endInput();
                    killAt = now + 2.0;
                }
            } else if (now >= killAt) {
                kill(pid, SIGKILL);
                break;
            }
            struct pollfd p = {out[0], POLLIN, 0};
            if (poll(&p, 1, 100) <= 0)
                continue;
            const ssize_t n = read(out[0], buffer, sizeof(buffer));
            if (n < 0 && errno == EINTR)
                continue;
            if (n <= 0) {
                ended = true;
                break;
            }
            pending.append(buffer, size_t(n));
            size_t newline;
            while ((newline = pending.find('\n')) != std::string::npos) {
                std::string line = pending.substr(0, newline);
                pending.erase(0, newline + 1);
                if (!line.empty() && line.back() == '\r')
                    line.pop_back();
                lastLine = seconds();
                int total = 0, mix = 0;
                if (line.compare(0, 6, "READY ") == 0 && killAt == 0) {
                    wasReady = true;
                    {
                        std::lock_guard<std::mutex> l(lock);
                        ready = true;
                        helperError.clear();
                    }
                    controlWake.notify_all();
                    writerWake.notify_all();
                } else if (sscanf(line.c_str(), "REC %d %d", &total, &mix) == 2 && killAt == 0) {
                    {
                        std::lock_guard<std::mutex> l(lock);
                        if (onMix > 0 && mix == 0)
                            ringCount = 0;   // on its way to no one
                        if (onMix > 0 || mix > 0)
                            lastOnMix = seconds();
                        onMix = mix;
                    }
                    controlWake.notify_all();
                }
                say("HELPER %s", line.c_str());
            }
        }
        endInput();
        close(out[0]);
        int status = 0;
        const double reapUntil = seconds() + 2.0;
        pid_t reaped;
        while ((reaped = waitpid(pid, &status, WNOHANG)) == 0 && seconds() < reapUntil)
            usleep(20 * 1000);
        if (reaped == 0) {
            kill(pid, SIGKILL);
            while (waitpid(pid, &status, 0) < 0 && errno == EINTR) { }
        }
        {
            std::lock_guard<std::mutex> l(lock);
            helperPid = 0;
        }
        say("HELPER_EXIT status=%d after=%.1fs", WIFEXITED(status) ? WEXITSTATUS(status) : -WTERMSIG(status),
            seconds() - started);
        return wasReady;
    }

    // Keeps a helper running on the device for as long as the feed lives.
    void superviseLoop()
    {
        pthread_setname_np("crtplus-mic-helper");
        if (jar.empty()) {
            setError("CRT Plus's microphone helper for Android is missing.");
            return;
        }
        int failures = 0;
        bool waiting = false;
        while (!isQuitting()) {
            // Not before the device has started: the helper needs its audio service, and each try costs the device
            // a process start.
            std::string said;
            const int code = runAdb({"shell", "getprop sys.boot_completed; getprop ro.build.version.sdk"}, &said, 8000);
            if (isQuitting())
                break;
            if (code != 0 || said.compare(0, 1, "1") != 0) {
                if (!waiting)
                    say("DEVICE_WAIT code=%d", code);
                waiting = true;
                failures = 0;
                setError("");
                pause(1000);
                continue;
            }
            const size_t second = said.find('\n');
            const int sdk = second == std::string::npos ? 0 : atoi(said.c_str() + second + 1);
            if (waiting)
                say("DEVICE_UP sdk=%d", sdk);
            waiting = false;
            const bool wasReady = runHelper();
            // One that got going and then went (the emulator restarted, adb did) is started again at once; one
            // that fails to start, less and less often, up to every 8 s.
            failures = wasReady ? 0 : std::min(failures + 1, 5);
            // Said once it failed twice running: one that fails as the device starts up, and starts the next time,
            // is no fault. The helper is the shell user, which may register an audio policy from Android 13 on
            // (its MODIFY_AUDIO_ROUTING permission).
            if (failures >= 2 && !isQuitting())
                setError(sdk > 0 && sdk < 33
                             ? "This device's Android is older than 13, which does not let CRT Plus feed its microphone."
                             : "CRT Plus's microphone helper could not be started on this device.");
            pause(wasReady ? 300 : 250 << failures);
        }
    }
};

AndroidMicFeed::AndroidMicFeed(std::string adb, std::string serial, std::string jar, Changed changed, Log log,
                               std::string helperOptions)
    : d(std::make_shared<Impl>())
{
    d->adb = std::move(adb);
    d->serial = std::move(serial);
    d->jar = std::move(jar);
    d->helperOptions = std::move(helperOptions);
    d->changed = std::move(changed);
    d->log = std::move(log);
    const std::shared_ptr<Impl> shared = d;
    g_threads += 3;
    d->control = std::thread([shared] {
        shared->controlLoop();
        g_threads--;
    });
    std::thread([shared] {
        shared->writerLoop();
        g_threads--;
    }).detach();
    std::thread([shared] {
        shared->superviseLoop();
        g_threads--;
    }).detach();
}

AndroidMicFeed::~AndroidMicFeed()
{
    {
        std::lock_guard<std::mutex> l(d->lock);
        d->quitting = true;
    }
    d->controlWake.notify_all();
    d->writerWake.notify_all();
    // The Mac's input is closed by the time this returns. The helper's end is left to its thread: it closes the
    // helper's input, at which the helper unregisters its mix, and ends adb should that take over 2 s.
    d->control.join();
    std::lock_guard<std::mutex> c(d->callbackLock);
    d->changed = nullptr;
    d->log = nullptr;
}

void AndroidMicFeed::setInput(const std::string &uid)
{
    {
        std::lock_guard<std::mutex> l(d->lock);
        if (d->chosen == uid)
            return;
        d->chosen = uid;
    }
    d->controlWake.notify_all();
}

std::string AndroidMicFeed::input() const
{
    std::lock_guard<std::mutex> l(d->lock);
    return d->chosen;
}

AndroidMicFeed::State AndroidMicFeed::state() const
{
    std::lock_guard<std::mutex> l(d->lock);
    return d->state;
}

void AndroidMicFeed::killHelper()
{
    d->runAdb({"shell", "pkill -f -x crtplus-mic"}, nullptr, 5000);
}

int AndroidMicFeed::liveThreads()
{
    return g_threads.load();
}
