// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// CrtMic: the device half of CRT Plus's microphone for an Android emulator pane, run as the shell user:
//   CLASSPATH=/data/local/tmp/crtplus-mic.jar exec app_process /system/bin --nice-name=crtplus-mic CrtMic [options] [presets]
// It registers one AudioPolicy whose loopback mix takes every recording made with the given capture presets
// (default 0 1 5 6 7 9 10: DEFAULT MIC CAMCORDER VOICE_RECOGNITION VOICE_COMMUNICATION UNPROCESSED VOICE_PERFORMANCE)
// and plays what arrives on its standard input into that mix. Recordings then read the mix (a remote submix), not
// the emulated microphone, whose capture path in the device's kernel stalls (measured, emulator 37.3).
//
// The mix's input device exists only while the mix's track plays: the audio policy removes it when the track
// stops, and the audio server stops a track that has had no data for about 0.7 s (measured). A recording that
// starts while the input is missing goes to the emulated microphone. So the pump thread writes to the track all
// the time, the Mac's audio while a recording is on the mix and it has some, silence otherwise, and the Mac sends
// audio only while a recording is on the mix: the REC lines tell it.
//
// Standard input, binary:  'A' u16 n, u32 sequence, u32 Mac clock in ms, n bytes of s16le mono 48 kHz PCM (all big
//                          endian but the PCM) | 'S' (the Mac opened its input: a new stream follows) | 'P' (keepalive)
//                          | 'R' (move the recordings to the mix now)
// Standard output, lines:  READY <mix address> sdk=<n> ...
//                          REC <active recordings> <of them on the mix and heard>   (on every change)
//                          MIXIN <0|1>   (the mix's input device went missing / came back)
//                          REROUTED <calls that succeeded> sessions=<ids> | STUCK <session> source=<s> device=<type>
//                          STAT ... (every 5 s) | SUM ... (as the last recording leaves the mix)
//                          ERR <text> | EXIT <code> <why>
// It exits, unregistering its policy, when its standard input ends (CRT Plus or adb went away) or nothing arrived on
// it for "idle=<s>" seconds (default 15: a copy restored from a snapshot has an input nobody writes).
//
// The Mac's audio comes over adb, late by a varying amount, so some of it is kept ahead of what is played:
// "delay=<ms>" (default 160) is gathered before a recording's first block is played. What is ahead is the queue here
// plus what the track holds; while a recording is on the mix the pump keeps the track full from the queue, and only
// when the queue is empty and the track nearly so does silence go in: a gap. After a gap, "margin=<ms>" (default
// 60) is gathered before playing again, unless more came at once, so what is ahead grows by what the gap showed was
// missing, and the same lateness does not make a second one. Nothing is thrown away to catch up but blocks too
// quiet to hear, and that only once 100 ms of what is ahead went unused for 30 s; the queue holds "delaymax=<ms>"
// (default 1000) at most, the oldest going first.
import android.content.Context;
import android.media.AudioAttributes;
import android.media.AudioDeviceCallback;
import android.media.AudioDeviceInfo;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioRecordingConfiguration;
import android.media.AudioTrack;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;
import java.io.DataInputStream;
import java.io.EOFException;
import java.io.FileDescriptor;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.PrintStream;
import java.lang.reflect.InvocationTargetException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

public class CrtMic {
    static final int RATE = 48000, BLOCK_FRAMES = 960, MONO = BLOCK_FRAMES * 2, STEREO = BLOCK_FRAMES * 4;
    static final int LOW_FRAMES = 1440;   // with less than this (30 ms) left to play, the track is given silence
    static final int QUIET = 160;         // a block whose peak is under this (-46 dBFS) can be left out unheard
    static PrintStream out;
    static volatile long lastInput = System.nanoTime();
    static volatile boolean running = true;
    static Object policy, manager;
    static Class<?> policyType;
    static AudioTrack track;
    static AudioManager audio;
    static String mixAddress = "";
    static final Set<Integer> presets = new HashSet<>();

    // The queue between standard input and the pump, mono, under qLock.
    static final Object qLock = new Object();
    static byte[] q;
    static int qHead, qLen;
    static int delay, margin;       // bytes of mono audio gathered before a recording's first block; after a gap
    static boolean playing;         // the queue's blocks are being played
    static int resumeAt;            // while not: what must gather first
    static long gapAt;              // when silence went in for want of audio, 0 otherwise (ns)
    static int windowMin = Integer.MAX_VALUE, surplus;   // the least queued in this 30 s; what may go in quiet blocks
    static long windowAt;
    static long fed, silent, dropped, flushed, gaps, shrunk, streams, resyncs;
    static int base;                // the smallest (arrival - Mac clock) of this stream: the path at its best
    static boolean haveBase;
    static final int[] late = new int[8];   // arrivals by how late: <=20 40 80 160 320 640 1280 more (ms)
    static long lateMax, pumpMax, lastSeq = -1, lost, gapMax;
    static int aheadMin = Integer.MAX_VALUE;   // the least ahead (queue and track, frames) in this STAT
    static long recFed, recSilent, recGaps, recLateMax, recGapMax, recStallMax;   // per recording on the mix, for SUM
    static volatile long stallMax;  // the longest a 5 ms sleep overran while a recording was on the mix, in ms: for that
                                    // long this process, and likely the device, was not running

    static synchronized void say(String line) { out.println(line); out.flush(); }

    public static void main(String[] args) {
        out = new PrintStream(new FileOutputStream(FileDescriptor.out), true);
        int code;
        String why;
        try {
            why = run(args);
            code = 0;
        } catch (InvocationTargetException e) {
            why = String.valueOf(e.getCause());
            code = 1;
        } catch (Throwable e) {
            why = String.valueOf(e);
            code = 2;
        }
        cleanup();
        say("EXIT " + code + " " + why);
        System.exit(code);
    }

    static synchronized void cleanup() {
        running = false;
        try { if (track != null) { track.pause(); track.flush(); track.stop(); track.release(); } } catch (Throwable e) { }
        track = null;
        try {
            if (policy != null) AudioManager.class.getMethod("unregisterAudioPolicy", policyType).invoke(manager, policy);
        } catch (Throwable e) { say("ERR unregister " + e); }
        policy = null;
    }

    static int bytesOf(int ms) { return ms / 20 * MONO; }
    static int msOf(long bytes) { return (int) (bytes / 2 * 1000 / RATE); }

    static String run(String[] args) throws Exception {
        int delayMs = 160, marginMs = 60, delayMaxMs = 1000, idleS = 15;
        for (String a : args) {
            if (a.startsWith("delay=")) delayMs = Integer.parseInt(a.substring(6));
            else if (a.startsWith("margin=")) marginMs = Integer.parseInt(a.substring(7));
            else if (a.startsWith("delaymax=")) delayMaxMs = Integer.parseInt(a.substring(9));
            else if (a.startsWith("idle=")) idleS = Integer.parseInt(a.substring(5));
            else presets.add(Integer.parseInt(a));
        }
        if (presets.isEmpty()) for (int p : new int[] {0, 1, 5, 6, 7, 9, 10}) presets.add(p);
        delay = Math.max(MONO, bytesOf(delayMs));
        margin = Math.max(MONO, bytesOf(marginMs));
        q = new byte[Math.max(delay + 2 * MONO, bytesOf(delayMaxMs))];
        resumeAt = delay;

        Looper.prepareMainLooper();
        Class<?> threadType = Class.forName("android.app.ActivityThread");
        Object thread = threadType.getMethod("systemMain").invoke(null);
        Context system = (Context) threadType.getMethod("getSystemContext").invoke(thread);
        Context context = system.createPackageContext("com.android.shell", 0);

        policyType = Class.forName("android.media.audiopolicy.AudioPolicy");
        Class<?> policyBuilderType = Class.forName("android.media.audiopolicy.AudioPolicy$Builder");
        Class<?> ruleType = Class.forName("android.media.audiopolicy.AudioMixingRule");
        Class<?> ruleBuilderType = Class.forName("android.media.audiopolicy.AudioMixingRule$Builder");
        Class<?> mixType = Class.forName("android.media.audiopolicy.AudioMix");
        Class<?> mixBuilderType = Class.forName("android.media.audiopolicy.AudioMix$Builder");

        Object ruleBuilder = ruleBuilderType.getConstructor().newInstance();
        int byPreset = ruleType.getField("RULE_MATCH_ATTRIBUTE_CAPTURE_PRESET").getInt(null);
        for (int preset : presets) {
            AudioAttributes.Builder attributes = new AudioAttributes.Builder();
            AudioAttributes.Builder.class.getMethod("setInternalCapturePreset", int.class).invoke(attributes, preset);
            ruleBuilderType.getMethod("addRule", AudioAttributes.class, int.class).invoke(ruleBuilder, attributes.build(), byPreset);
        }
        Object rule = ruleBuilderType.getMethod("build").invoke(ruleBuilder);
        Object mixBuilder = mixBuilderType.getConstructor(ruleType).newInstance(rule);
        mixBuilderType.getMethod("setRouteFlags", int.class).invoke(mixBuilder, mixType.getField("ROUTE_FLAG_LOOP_BACK").getInt(null));
        AudioFormat stereo = new AudioFormat.Builder().setSampleRate(RATE).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build();
        mixBuilderType.getMethod("setFormat", AudioFormat.class).invoke(mixBuilder, stereo);
        Object mix = mixBuilderType.getMethod("build").invoke(mixBuilder);
        Object policyBuilder = policyBuilderType.getConstructor(Context.class).newInstance(context);
        policyBuilderType.getMethod("addMix", mixType).invoke(policyBuilder, mix);
        Object built = policyBuilderType.getMethod("build").invoke(policyBuilder);
        audio = context.getSystemService(AudioManager.class);
        manager = audio;
        int status = (Integer) AudioManager.class.getMethod("registerAudioPolicy", policyType).invoke(audio, built);
        if (status != 0) throw new IllegalStateException("registerAudioPolicy " + status);
        policy = built;

        // Android 16's audio server refuses a track whose package is not its uid's ("invalid attr ... uid: 2000 ...
        // packageName: android"): systemMain() made the system "android" application this process's own, and a track
        // made without a context takes its package from it. With none, the uid's own package, com.android.shell, is used.
        try {
            java.lang.reflect.Field app = threadType.getDeclaredField("mInitialApplication");
            app.setAccessible(true);
            app.set(thread, null);
        } catch (ReflectiveOperationException e) {
            say("ERR noapp " + e);
        }
        String pkg = "?";
        try {
            Object mine = Class.forName("android.content.AttributionSource").getMethod("myAttributionSource").invoke(null);
            pkg = String.valueOf(mine.getClass().getMethod("getPackageName").invoke(mine));
        } catch (Throwable e) { }

        AudioTrack made = (AudioTrack) policyType.getMethod("createAudioTrackSource", mixType).invoke(built, mix);
        if (made == null || made.getState() != AudioTrack.STATE_INITIALIZED) throw new IllegalStateException("injection track did not initialize");
        synchronized (CrtMic.class) { track = made; }
        mixAddress = String.valueOf(mixType.getMethod("getRegistration").invoke(mix));
        made.play();

        Thread pump = new Thread(CrtMic::pump, "crtplus-mic-pump");
        pump.start();
        for (int i = 0; i < 50 && pumpTid == -1; i++) Thread.sleep(2);

        // While a recording is on the mix, how late a 5 ms sleep returns: what a gap in a recording is told apart
        // by, the Mac's audio coming late (latemax) or the device itself standing still (stallmax).
        Thread b = new Thread(() -> {
            try { android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_URGENT_AUDIO); } catch (Throwable e) { }
            long t = System.nanoTime();
            while (running) {
                boolean recording = lastOnMix > 0;
                try { Thread.sleep(recording ? 5 : 250); } catch (InterruptedException e) { return; }
                long n = System.nanoTime(), over = (n - t) / 1_000_000L - 5;
                t = n;
                if (!recording || lastOnMix <= 0) continue;
                if (over > stallMax) stallMax = over;
                if (over > recStallMax) recStallMax = over;
            }
        }, "crtplus-mic-beat");
        b.setDaemon(true);
        b.start();

        HandlerThread callbacks = new HandlerThread("crtplus-mic-rec");
        callbacks.start();
        handler = new Handler(callbacks.getLooper());
        audio.registerAudioRecordingCallback(new AudioManager.AudioRecordingCallback() {
            @Override public void onRecordingConfigChanged(List<AudioRecordingConfiguration> configs) { heal(); }
        }, handler);
        audio.registerAudioDeviceCallback(new AudioDeviceCallback() {
            @Override public void onAudioDevicesAdded(AudioDeviceInfo[] added) { heal(); }
            @Override public void onAudioDevicesRemoved(AudioDeviceInfo[] removed) { heal(); }
        }, handler);
        handler.post(CrtMic::heal);

        // This thread reads the Mac's audio: as urgent as the audio threads, so a busy device does not hold it up.
        try { android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO); } catch (Throwable e) { }
        String prio = "?";
        try {
            prio = android.os.Process.getThreadPriority((int) pumpTid) + "/" + android.os.Process.getThreadPriority(android.os.Process.myTid());
        } catch (Throwable e) { }
        say("READY " + mixAddress + " sdk=" + android.os.Build.VERSION.SDK_INT + " buffer=" + made.getBufferSizeInFrames()
            + " capacity=" + made.getBufferCapacityInFrames() + " package=" + pkg + " prio=" + prio + " delay=" + msOf(delay)
            + " margin=" + msOf(margin) + " max=" + msOf(q.length));

        final long idleNs = idleS * 1_000_000_000L;
        Thread watchdog = new Thread(() -> {
            long statAt = System.nanoTime();
            int lastUnderruns = 0;
            while (true) {
                try { Thread.sleep(1000); } catch (InterruptedException e) { return; }
                if (System.nanoTime() - lastInput > idleNs) {
                    cleanup();
                    say("EXIT 3 nothing on stdin for " + (idleNs / 1_000_000_000L) + " s");
                    System.exit(3);
                }
                if (System.nanoTime() - statAt >= 5_000_000_000L) {
                    statAt = System.nanoTime();
                    AudioTrack t = track;
                    int underruns = t != null ? t.getUnderrunCount() : -1;
                    synchronized (qLock) {
                        StringBuilder h = new StringBuilder();
                        for (int i = 0; i < late.length; i++) { if (i > 0) h.append(','); h.append(late[i]); late[i] = 0; }
                        say("STAT fed=" + fed + " silent=" + silent + " dropped=" + dropped + " shrunk=" + shrunk + " flushed=" + flushed
                            + " lost=" + lost + " streams=" + streams + " gaps=" + gaps + " resyncs=" + resyncs
                            + " underruns=" + (underruns - lastUnderruns) + " queued=" + msOf(qLen)
                            + " aheadmin=" + (aheadMin == Integer.MAX_VALUE ? -1 : aheadMin * 1000 / RATE) + " mixin=" + (mixIn ? 1 : 0)
                            + " late=" + h + " latemax=" + lateMax + " gapmax=" + gapMax + " pumpmax=" + pumpMax + " stallmax=" + stallMax);
                        lateMax = 0; pumpMax = 0; gapMax = 0; stallMax = 0; aheadMin = Integer.MAX_VALUE;
                    }
                    lastUnderruns = underruns;
                }
            }
        }, "crtplus-mic-watchdog");
        watchdog.setDaemon(true);
        watchdog.start();

        DataInputStream in = new DataInputStream(new FileInputStream(FileDescriptor.in));
        byte[] block = new byte[65536];
        while (true) {
            int type;
            try { type = in.readUnsignedByte(); } catch (EOFException e) { return "stdin closed"; }
            lastInput = System.nanoTime();
            if (type == 'P') {
            } else if (type == 'S') {
                synchronized (qLock) { lastSeq = -1; haveBase = false; streams++; }
            } else if (type == 'R') {
                handler.post(() -> say("REROUTED " + reroute() + " sessions=manual"));
            } else if (type == 'A') {
                int n = in.readUnsignedShort();
                long seq = in.readInt() & 0xFFFFFFFFL, macMs = in.readInt() & 0xFFFFFFFFL;
                in.readFully(block, 0, n);
                n -= n % 2;
                if (lastOnMix <= 0) continue;   // sent before the Mac heard the last recording leave the mix
                push(block, n, seq, macMs);
            } else {
                throw new IllegalStateException("bad frame type " + type);
            }
        }
    }

    // Adds the Mac's audio to the queue. When the queue is full the oldest audio goes, so the feed stays near real time.
    static void push(byte[] b, int n, long seq, long macMs) {
        long now = System.nanoTime();
        synchronized (qLock) {
            if (lastSeq >= 0 && seq != ((lastSeq + 1) & 0xFFFFFFFFL)) lost += (seq - lastSeq - 1) & 0xFFFFFFFFL;
            lastSeq = seq;
            // How late it is: against the fastest the path has been in this stream. The two clocks run at the same
            // rate, so only the smallest value of their difference is needed. (Both are taken as 32 bits of
            // milliseconds, which wrap: only differences are used.)
            int offset = (int) (now / 1_000_000L) - (int) macMs;
            if (!haveBase || offset - base < 0) { base = offset; haveBase = true; }
            long lateMs = offset - base;
            int bucket = 0;
            for (long edge = 20; bucket < late.length - 1 && lateMs > edge; edge *= 2) bucket++;
            late[bucket]++;
            if (lateMs > lateMax) lateMax = lateMs;
            if (lateMs > recLateMax) recLateMax = lateMs;
            int cap = q.length;
            int over = qLen + n - cap;
            if (over > 0) {
                over += (MONO - over % MONO) % MONO;   // whole blocks, so the cut is one clean one
                over = Math.min(over, qLen);
                qHead = (qHead + over) % cap; qLen -= over; dropped += over / 2;
            }
            int tail = (qHead + qLen) % cap;
            int first = Math.min(n, cap - tail);
            System.arraycopy(b, 0, q, tail, first);
            System.arraycopy(b, first, q, 0, n - first);
            qLen += n;
            qLock.notifyAll();
        }
    }

    static volatile long pumpTid = -1;

    static int peakOfHead() {
        int peak = 0, cap = q.length;
        for (int i = 0; i < MONO; i += 2) {
            int v = (short) ((q[(qHead + i) % cap] & 0xFF) | (q[(qHead + i + 1) % cap] << 8));
            if (v < 0) v = -v;
            if (v > peak) peak = v;
        }
        return peak;
    }

    // Feeds the track without a pause, 20 ms at a time. With no recording on the mix: silence, at the pace the
    // blocking write gives. With one: the queue's blocks whenever the track has room for one, so the track stays
    // full and what it holds counts as ahead too; silence only when the queue has none and the track is nearly
    // empty. How much the track holds is what was written less its head position, which the audio server advances
    // as it takes frames.
    static void pump() {
        pumpTid = android.os.Process.myTid();
        try { android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_URGENT_AUDIO); }
        catch (Throwable e) {
            try { android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO); } catch (Throwable e2) { }
        }
        byte[] buf = new byte[STEREO], zero = new byte[STEREO];
        int written = 0;   // frames given to the track, modulo 2^32 as its head position is
        int capacity = 0, underruns = 0;
        long lastShrink = 0;
        while (running) {
            AudioTrack t = track;
            if (t == null) return;
            boolean have = false;
            try {
                if (capacity == 0) { capacity = t.getBufferSizeInFrames(); underruns = t.getUnderrunCount(); }
                if (lastOnMix > 0) {
                    int pending = written - t.getPlaybackHeadPosition();
                    int u = t.getUnderrunCount();
                    if (u != underruns || pending < 0 || pending > capacity) {
                        // The count is off: the track ran out (it holds nothing), or the audio server made it anew.
                        boolean empty = u != underruns || pending < 0;
                        written += (empty ? 0 : capacity) - pending;
                        pending = empty ? 0 : capacity;
                        underruns = u;
                        resyncs++;
                    }
                    boolean silence = false;
                    synchronized (qLock) {
                        long now = System.nanoTime();
                        if (!playing && qLen >= resumeAt && qLen >= MONO) {
                            playing = true;
                            if (gapAt != 0) {
                                long ms = (now - gapAt) / 1_000_000L;
                                gapAt = 0;
                                if (ms > gapMax) gapMax = ms;
                                if (ms > recGapMax) recGapMax = ms;
                            }
                        }
                        if (playing) {
                            int ahead = qLen / 2 + pending;
                            if (ahead < aheadMin) aheadMin = ahead;
                        }
                        if (capacity - pending >= BLOCK_FRAMES) {
                            if (playing && qLen >= MONO) {
                                if (qLen < windowMin) windowMin = qLen;
                                if (now - windowAt >= 30_000_000_000L) {
                                    // 100 ms or more of what was ahead went unused for 30 s: that much, less 60 ms
                                    // kept, may go.
                                    surplus = windowMin != Integer.MAX_VALUE && windowMin >= bytesOf(100) ? windowMin - bytesOf(60) : 0;
                                    windowAt = now;
                                    windowMin = Integer.MAX_VALUE;
                                }
                                if (surplus >= MONO && qLen >= 2 * MONO && now - lastShrink > 200_000_000L && peakOfHead() < QUIET) {
                                    qHead = (qHead + MONO) % q.length; qLen -= MONO; surplus -= MONO; shrunk += BLOCK_FRAMES;
                                    lastShrink = now;
                                }
                                int cap = q.length;
                                for (int i = 0, at = qHead; i < MONO; i += 2, at += 2) {
                                    if (at >= cap) at -= cap;
                                    byte lo = q[at], hi = q[at + 1 >= cap ? at + 1 - cap : at + 1];
                                    buf[2 * i] = lo; buf[2 * i + 1] = hi; buf[2 * i + 2] = lo; buf[2 * i + 3] = hi;
                                }
                                qHead = (qHead + MONO) % cap; qLen -= MONO;
                                have = true;
                            } else if (pending < LOW_FRAMES) {
                                silence = true;
                                if (playing) {
                                    // Out of audio while a recording listens: a gap. More is gathered before playing again.
                                    playing = false;
                                    resumeAt = margin;
                                    gaps++; recGaps++;
                                    gapAt = now;
                                    surplus = 0; windowAt = now; windowMin = Integer.MAX_VALUE;
                                }
                            }
                        }
                        if (!have && !silence) {
                            // The track is full, or holds enough to wait for the next block (push() wakes this).
                            qLock.wait(5);
                            continue;
                        }
                        if (have) { fed += BLOCK_FRAMES; recFed += BLOCK_FRAMES; }
                        else { silent += BLOCK_FRAMES; recSilent += BLOCK_FRAMES; }
                    }
                } else {
                    silent += BLOCK_FRAMES;
                }
            } catch (InterruptedException e) {
                return;
            } catch (Throwable e) {
                if (running) say("ERR pump " + e);
                return;
            }
            int w;
            long before = System.nanoTime();
            try { w = t.write(have ? buf : zero, 0, STEREO, AudioTrack.WRITE_BLOCKING); }
            catch (Throwable e) { if (running) say("ERR pump " + e); return; }
            long took = (System.nanoTime() - before) / 1_000_000L;
            if (took > pumpMax) pumpMax = took;
            if (w > 0) written += w / 4;
            if (w < 0 && running) {
                say("ERR pump write " + w);
                try { Thread.sleep(20); } catch (InterruptedException e) { return; }
            }
        }
    }

    static Handler handler;
    static boolean mixIn;
    static int lastTotal = -1;
    static volatile int lastOnMix = -1;
    static final Map<Integer, Integer> attempts = new HashMap<>();
    static final Set<Integer> stuck = new HashSet<>();
    static long lastRerouteNs;
    static final Runnable healAgain = CrtMic::heal;

    static boolean mixInputPresent() {
        for (AudioDeviceInfo d : audio.getDevices(AudioManager.GET_DEVICES_INPUTS)) {
            if (d.getType() == 25 && mixAddress.equals(d.getAddress())) return true;   // TYPE_REMOTE_SUBMIX (public from API 33)
        }
        return false;
    }

    static boolean silenced(AudioRecordingConfiguration c) {
        try { return c.isClientSilenced(); } catch (Throwable e) { return false; }   // API 29
    }

    // On the callback thread, after any recording or device change: reports the recordings, and moves a recording
    // that should be on the mix but is not (it started before the mix existed, or while its input was missing).
    // A recording gets three tries, 1.5 s apart: one that stays put (an app that chose its device itself) is left
    // alone, and reported once as STUCK.
    static void heal() {
        if (!running) return;
        boolean present = mixInputPresent();
        if (present != mixIn) { mixIn = present; say("MIXIN " + (present ? 1 : 0)); }
        List<AudioRecordingConfiguration> configs = audio.getActiveRecordingConfigurations();
        int total = 0, onMix = 0;
        List<Integer> off = new ArrayList<>();
        Set<Integer> live = new HashSet<>();
        boolean unknown = false;
        for (AudioRecordingConfiguration c : configs) {
            total++;
            AudioDeviceInfo device = c.getAudioDevice();
            int session = c.getClientAudioSessionId();
            live.add(session);
            if (device != null && device.getType() == 25 && mixAddress.equals(device.getAddress())) {
                // One the system silences (an app in the background) is given zeros whatever is played: the Mac's
                // input is not opened for it.
                if (!silenced(c)) onMix++;
                continue;
            }
            if (!presets.contains(c.getClientAudioSource())) continue;
            if (device == null) { unknown = true; continue; }
            int tried = attempts.containsKey(session) ? attempts.get(session) : 0;
            if (tried >= 3) {
                if (stuck.add(session)) say("STUCK " + session + " source=" + c.getClientAudioSource() + " device=" + device.getType());
                continue;
            }
            off.add(session);
        }
        attempts.keySet().retainAll(live);
        stuck.retainAll(live);
        if (total != lastTotal || onMix != lastOnMix) {
            synchronized (qLock) {
                if (onMix == 0 && lastOnMix > 0) {
                    // No one records the mix now: what is queued would only be played to no one, and the remote
                    // submix keeps the start of it for the next recording to read first.
                    flushed += qLen / 2; qLen = 0; qHead = 0; playing = false; gapAt = 0;
                    say("SUM fed=" + recFed + " silent=" + recSilent + " gaps=" + recGaps + " latemax=" + recLateMax
                        + " gapmax=" + recGapMax + " stallmax=" + recStallMax);
                }
                if (onMix > 0 && lastOnMix <= 0) {
                    qLen = 0; qHead = 0; playing = false; resumeAt = delay; gapAt = 0;
                    haveBase = false; lastSeq = -1;
                    surplus = 0; windowAt = System.nanoTime(); windowMin = Integer.MAX_VALUE;
                    recFed = recSilent = recGaps = recLateMax = recGapMax = recStallMax = 0;
                }
                lastOnMix = onMix;
                qLock.notifyAll();
            }
            lastTotal = total;
            say("REC " + total + " " + onMix);
        }
        handler.removeCallbacks(healAgain);
        if (off.isEmpty()) {
            if (unknown) handler.postDelayed(healAgain, 500);
            return;
        }
        if (!present) { handler.postDelayed(healAgain, 500); return; }
        long wait = 1_500_000_000L - (System.nanoTime() - lastRerouteNs);
        if (wait > 0) { handler.postDelayed(healAgain, wait / 1_000_000L + 1); return; }
        lastRerouteNs = System.nanoTime();
        for (int s : off) attempts.put(s, (attempts.containsKey(s) ? attempts.get(s) : 0) + 1);
        say("REROUTED " + reroute() + " sessions=" + off);
        handler.postDelayed(healAgain, 1600);
    }

    // Recordings already running when the mix appeared stay where they were: registering a loopback mix re-evaluates
    // outputs only. Setting and clearing a preferred device for one capture preset makes the policy manager
    // re-evaluate every active input (updateInputRouting), and policy mixes rank above preferred devices, so each
    // active recording on a matching preset is closed and reopens on the mix. Returns how many of the two calls
    // succeeded.
    static int reroute() {
        int ok = 0;
        try {
            Class<?> attrsType = Class.forName("android.media.AudioDeviceAttributes");
            Object mic = attrsType.getConstructor(int.class, int.class, String.class)
                .newInstance(attrsType.getField("ROLE_INPUT").getInt(null), AudioDeviceInfo.TYPE_BUILTIN_MIC, "");
            final int preset = 10;   // VOICE_PERFORMANCE: the least likely preset to carry a preference of its own
            Object set = AudioManager.class.getMethod("setPreferredDeviceForCapturePreset", int.class, attrsType)
                .invoke(audio, preset, mic);
            if (Boolean.TRUE.equals(set)) ok++;
            Object cleared = AudioManager.class.getMethod("clearPreferredDevicesForCapturePreset", int.class).invoke(audio, preset);
            if (Boolean.TRUE.equals(cleared)) ok++;
        } catch (Throwable e) {
            say("ERR reroute " + (e instanceof InvocationTargetException ? ((InvocationTargetException) e).getCause() : e));
        }
        return ok;
    }
}
