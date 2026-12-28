// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "printingsound.h"

#import <AVFoundation/AVFoundation.h>
#include <os/lock.h>

#include <QtMath>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <functional>
#include <random>
#include <vector>

namespace {

constexpr int SR = 48000;
constexpr double TAU = 2 * M_PI;
// What a volume of 1 plays at: the sounds are made quiet.
constexpr float LOUDEST = 1.6f;
// How long the output stays open with nothing to play, and how long after one
// that would not open the next is tried: each print() asks for it.
constexpr int IDLE_MS = 2000;
constexpr int RETRY_MS = 5000;

double db(double x) { return std::pow(10.0, x / 20.0); }

using Wave = std::function<double(double)>;
using Partials = std::vector<std::pair<double, double>>;  // Hz, dB below the loudest

// The pitches and levels of each sound's parts.
const Partials BUZZ = { {180, -8}, {360, -11}, {540, -3}, {720, -7}, {900, 0}, {1080, -16}, {1260, -5},
                        {1440, -16}, {1980, -14}, {2160, -21}, {2520, -25}, {2700, -28} };
const Partials DRONE = { {490, 0}, {980, -6.5}, {1470, -21}, {1960, -15} };
const Partials CLOSING = { {890, 0}, {1780, -4}, {2670, -9}, {3560, -10}, {4450, -11}, {6230, -13}, {7120, -14} };
// One turn of the buzz, start and length of each of its four strokes: it
// comes round every 0.352 s.
const double TURN[4][2] = { {0, .055}, {.062, .017}, {.125, .018}, {.24, .012} };

// `wave` from `at` for `dur` seconds into `a`, at `rms`, with a rise and a
// fall so that it starts and ends without a click, and a decay if given.
void put(std::vector<float> &a, double at, double dur, double rms, const Wave &wave,
         double rise = .002, double fall = .003, double decay = 0)
{
    const long o = std::lround(at * SR), n = std::lround(dur * SR);
    std::vector<double> b(size_t(std::max(0L, n)));
    double e = 0;
    for (long i = 0; i < n; i++) {
        b[size_t(i)] = wave(double(i) / SR);
        e += b[size_t(i)] * b[size_t(i)];
    }
    const double g = rms / std::sqrt(n > 0 && e > 0 ? e / n : 1);
    for (long i = 0; i < n && o + i < long(a.size()); i++) {
        const double t = double(i) / SR;
        const double shape = std::min({ 1.0, t / rise, (dur - t) / fall }) * (decay > 0 ? std::exp(-t / decay) : 1);
        a[size_t(o + i)] += float(b[size_t(i)] * g * shape);
    }
}

Wave partials(const Partials &list)
{
    return [list](double t) {
        double x = 0;
        for (const auto &p : list) x += db(p.second) * std::sin(TAU * p.first * t + p.first);
        return x;
    };
}

// Noise in a band, as a sum of close sines: no filter to settle.
Wave band(std::mt19937 &rng, double lo, double hi, int n)
{
    std::uniform_real_distribution<double> u(0, 1);
    std::vector<std::pair<double, double>> w;
    for (int i = 0; i < n; i++) {
        const double f = TAU * (lo + u(rng) * (hi - lo));
        w.emplace_back(f, u(rng) * TAU);
    }
    return [w](double t) {
        double x = 0;
        for (const auto &s : w) x += std::sin(s.first * t + s.second);
        return x;
    };
}

Wave wobble(double f, double depth, double period, int top)
{
    return [=](double t) {
        const double ph = TAU * (f * t - depth * period / TAU * std::cos(TAU * t / period));
        double x = 0;
        for (int k = 1; k <= top; k++) x += std::sin(k * ph) / k;
        return x;
    };
}

void turn(std::vector<float> &a, double at, int k)
{
    for (const auto &s : TURN)
        put(a, at + s[0], s[1] + (s[0] == 0 && k % 3 == 2 ? .008 : 0), .053, partials(BUZZ));
}

using Sound = std::vector<float>;

Sound made(double seconds) { return Sound(size_t(std::lround(seconds * SR)), 0.f); }

/// The sounds of printing by one name: `slow` over and over at reading speed,
/// `fast` over and over once it speeds up, one at each `paragraph`, and as it
/// speeds up, and one as it ends (`closing`). The loops end where they start.
struct Printer { Sound slow, fast, paragraph, closing; };

// The ship's computer: the buzz over a drone, a ratchet, a warble.
Printer computer(std::mt19937 &rng)
{
    Printer p;
    // Six turns of the buzz, cut to whole turns of the drone's 490 Hz
    // (its pitches are all multiples of it), so that it loops end to end.
    Sound buzz = made(.352 * 6);
    for (int k = 0; k < 6; k++) turn(buzz, .004 + k * .352, k);
    const long n = std::lround(std::floor(buzz.size() * 490.0 / SR) / 490.0 * SR);
    p.slow.assign(buzz.begin(), buzz.begin() + n);
    const Wave dr = partials(DRONE);
    double e = 0;
    for (long i = 0; i < n; i++) e += std::pow(dr(double(i) / SR), 2);
    const double g = .042 / std::sqrt(e / n);
    for (long i = 0; i < n; i++) p.slow[size_t(i)] += float(dr(double(i) / SR) * g);

    p.fast = made(.0642 * 8);
    for (int i = 0; i < 8; i++) {
        put(p.fast, i * .0642, .05, .105, band(rng, 2000, 3000, 40), .001, .003, .014);
        put(p.fast, i * .0642, .05, .068, band(rng, 600, 6500, 70), .001, .003, .012);
    }
    p.paragraph = made(.135);
    put(p.paragraph, 0, .128, .095, wobble(500, 70, .041, 12));
    p.closing = made(.12);
    put(p.closing, 0, .115, .09, partials(CLOSING));
    return p;
}

// A type bar on paper, `loud` times as loud as most.
void strike(Sound &a, double at, std::mt19937 &rng, double loud)
{
    put(a, at, .03, .13 * loud, band(rng, 1500, 5200, 50), .0005, .004, .006);
    put(a, at, .05, .11 * loud, partials({ {142, 0}, {233, -4}, {611, -9} }), .001, .006, .013);
}

const Partials BELL = { {2093, 0}, {4193, -10}, {5650, -17}, {7900, -22} };

// A teletype: type bars, its bell and the carriage back at each paragraph.
Printer teletype(std::mt19937 &rng)
{
    std::uniform_real_distribution<double> u(0, 1);
    Printer p;
    p.slow = made(2);
    for (int i = 0; i < 20; i++) strike(p.slow, i * .1 + u(rng) * .014, rng, .75 + u(rng) * .35);
    p.fast = made(.8);
    for (int i = 0; i < 16; i++) strike(p.fast, i * .05 + u(rng) * .004, rng, .7 + u(rng) * .2);
    p.paragraph = made(.36);
    put(p.paragraph, 0, .3, .075, partials(BELL), .001, .03, .09);
    put(p.paragraph, .1, .17, .03, band(rng, 700, 2600, 50), .02, .02);
    strike(p.paragraph, .29, rng, 1.2);
    p.closing = made(.6);
    put(p.closing, 0, .59, .07, partials(BELL), .001, .05, .16);
    return p;
}

// A dot matrix head crossing the paper for `dur`: its pins, `hz` times a
// second, over the noise they make on it.
void pass(Sound &a, double at, double dur, double hz, std::mt19937 &rng)
{
    const Wave hiss = band(rng, 1400, 5200, 60);
    put(a, at, dur, .045, [=](double t) {
        const double beat = std::fmod(t * hz, 1.0);
        return hiss(t) * std::exp(-beat * 5);
    }, .006, .008);
    put(a, at, dur, .026, partials({ {hz, -4}, {hz * 2, 0}, {hz * 3, -3}, {hz * 5, -9} }), .006, .008);
}

// `n` steps of the paper's feed.
void feed(Sound &a, double at, int n, std::mt19937 &rng)
{
    for (int i = 0; i < n; i++) put(a, at + i * .02, .017, .06, band(rng, 500, 2400, 40), .001, .004, .006);
}

// A dot matrix printer: the head to and fro, the paper fed at each paragraph.
Printer dotMatrix(std::mt19937 &rng)
{
    Printer p;
    p.slow = made(1.44);
    for (int i = 0; i < 4; i++) pass(p.slow, i * .36, i == 2 ? .2 : .29, i % 2 ? 236 : 220, rng);
    p.fast = made(.64);
    for (int i = 0; i < 4; i++) pass(p.fast, i * .16, .135, i % 2 ? 320 : 300, rng);
    p.paragraph = made(.16);
    feed(p.paragraph, .01, 7, rng);
    p.closing = made(.32);
    feed(p.closing, .01, 15, rng);
    return p;
}

// A key of a soft keyboard.
void tap(Sound &a, double at, std::mt19937 &rng, double loud)
{
    put(a, at, .02, .075 * loud, band(rng, 900, 2900, 40), .001, .004, .005);
    put(a, at, .04, .09 * loud, partials({ {187, 0}, {301, -7} }), .002, .006, .011);
}

// Quiet keys.
Printer softKeys(std::mt19937 &rng)
{
    std::uniform_real_distribution<double> u(0, 1);
    Printer p;
    p.slow = made(1.98);
    for (int i = 0; i < 18; i++) if (i % 7 != 5) tap(p.slow, i * .11 + u(rng) * .03, rng, .7 + u(rng) * .5);
    p.fast = made(.78);
    for (int i = 0; i < 13; i++) tap(p.fast, i * .06 + u(rng) * .008, rng, .6 + u(rng) * .3);
    p.paragraph = made(.16);
    tap(p.paragraph, .02, rng, 1.5);
    tap(p.paragraph, .09, rng, 1.2);
    p.closing = made(.08);
    tap(p.closing, 0, rng, 1.6);
    return p;
}

// A square tone's odd parts, softer the higher.
Wave blip(double hz)
{
    return partials({ {hz, 0}, {hz * 3, -13}, {hz * 5, -20} });
}

// A film's computer: a short tone for each letter.
Printer beeps(std::mt19937 &rng)
{
    const double tones[] = { 1319, 1568, 1760, 2093 };
    std::uniform_int_distribution<int> pick(0, 3);
    Printer p;
    p.slow = made(1.8);
    for (int i = 0; i < 20; i++) put(p.slow, i * .09, .03, .045, blip(tones[pick(rng)]), .002, .006);
    p.fast = made(.72);
    for (int i = 0; i < 16; i++) put(p.fast, i * .045, .022, .04, blip(tones[pick(rng)]), .002, .005);
    p.paragraph = made(.15);
    put(p.paragraph, 0, .06, .05, blip(1047), .002, .01);
    put(p.paragraph, .07, .07, .05, blip(1568), .002, .01);
    p.closing = made(.27);
    for (int i = 0; i < 3; i++) put(p.closing, i * .08, i == 2 ? .1 : .07, .05, blip(tones[2] / (i == 1 ? 1.335 : i == 2 ? 2 : 1)), .002, .015);
    return p;
}

// Two tones, `low` and `high`, one after the other as chance has it, `baud`
// times a second, the wave going on through each change.
void keyed(Sound &a, double at, double dur, double low, double high, double baud, double rms, std::mt19937 &rng)
{
    std::vector<double> turns { 0 };  // the wave's place as each begins
    std::vector<double> hz;
    for (int i = 0; i <= int(dur * baud) + 1; i++) {
        hz.push_back(rng() & 1 ? high : low);
        turns.push_back(turns.back() + hz.back() / baud);
    }
    put(a, at, dur, rms, [=](double t) {
        const size_t i = size_t(t * baud);
        return std::sin(TAU * (turns[i] + (t - double(i) / baud) * hz[i]));
    }, .004, .006);
}

// A modem on the line.
Printer modem(std::mt19937 &rng)
{
    Printer p;
    p.slow = made(2.4);
    for (int i = 0; i < 6; i++) keyed(p.slow, i * .4, i % 3 == 2 ? .2 : .34, 1070, 1270, 60, .045, rng);
    p.fast = made(1);
    keyed(p.fast, 0, 1, 1200, 2200, 300, .045, rng);
    p.paragraph = made(.15);
    put(p.paragraph, 0, .14, .05, partials({ {2100, 0} }), .004, .01);
    p.closing = made(.3);
    put(p.closing, 0, .12, .045, partials({ {2225, 0} }), .004, .01);
    put(p.closing, .15, .14, .045, partials({ {1270, 0} }), .004, .03);
    return p;
}

// Two short strokes of the ship's computer's buzz.
Sound shortBuzz(std::mt19937 &)
{
    Sound a = made(.125);
    put(a, 0, .055, .06, partials(BUZZ));
    put(a, .07, .05, .06, partials(BUZZ));
    return a;
}

Sound typeBar(std::mt19937 &rng)
{
    Sound a = made(.14);
    strike(a, 0, rng, .8);
    strike(a, .075, rng, 1.2);
    return a;
}

Sound chirp(std::mt19937 &)
{
    Sound a = made(.13);
    put(a, 0, .05, .05, blip(880), .003, .012);
    put(a, .055, .07, .05, blip(1319), .003, .02);
    return a;
}

Sound bell(std::mt19937 &)
{
    Sound a = made(.36);
    put(a, 0, .35, .07, partials(BELL), .001, .04, .1);
    return a;
}

Sound burst(std::mt19937 &rng)
{
    Sound a = made(.2);
    keyed(a, 0, .19, 1200, 2200, 150, .045, rng);
    return a;
}

// By name, as a profile holds it (ProfileTools.js's PRINTING_SOUNDS and
// PROMPT_SOUNDS); the first for a name not here.
const std::pair<const char *, Printer (*)(std::mt19937 &)> PRINTERS[] = {
    { "computer", computer }, { "teletype", teletype }, { "dotmatrix", dotMatrix },
    { "keys", softKeys }, { "beeps", beeps }, { "modem", modem }
};
const std::pair<const char *, Sound (*)(std::mt19937 &)> SENDS[] = {
    { "buzz", shortBuzz }, { "typebar", typeBar }, { "chirp", chirp }, { "bell", bell }, { "burst", burst }
};

template <typename T, size_t N>
size_t named(const T (&list)[N], const QString &name)
{
    for (size_t i = 0; i < N; i++) if (name == QLatin1String(list[i].first)) return i;
    return 0;
}

} // namespace

/// What plays, mixed on the audio thread (render) from sounds made once: a
/// voice for each pane that sounds, up to MaxVoices at once. The calls from
/// the app's thread change it under `lock`, held for no more than a few
/// assignments.
class PrintingMixer
{
public:
    static constexpr int MaxVoices = 8;

    PrintingMixer()
    {
        lock = OS_UNFAIR_LOCK_INIT;
        for (Voice &v : voices) v.shots.reserve(MaxShots);
    }

    /// The sounds by `name`, made the first time they are asked for, on the
    /// app's thread; they stay as they are from then on.
    const Printer &printer(const QString &name)
    {
        const size_t i = named(PRINTERS, name);
        if (printers[i].slow.empty()) {
            std::mt19937 rng(2037);
            printers[i] = PRINTERS[i].second(rng);
        }
        return printers[i];
    }
    const Sound &sending(const QString &name)
    {
        const size_t i = named(SENDS, name);
        if (sends[i].empty()) {
            std::mt19937 rng(2037);
            sends[i] = SENDS[i].second(rng);
        }
        return sends[i];
    }

    // Under `lock`. `v` is a voice's number.
    void begin(int v, float volume, const Printer &printer)
    {
        Voice &o = voices[v];
        o.out = volume * LOUDEST;
        if (o.running) return;
        o.running = o.loopsOn = true;
        o.printer = &printer;
        o.fast = false;
        o.loopsEndAt = -1;
        o.quietUntil = 0;
        o.slowAt = o.fastAt = 0;
        // After the sound of a prompt just sent, if one plays.
        o.slowGain.set(frame < o.sentEndsAt ? 0 : 1);
        if (frame < o.sentEndsAt) o.slowGain.toward({ { o.sentEndsAt, 1, .003f } });
        o.fastGain.set(0);
    }
    bool speedUp(int v)
    {
        Voice &o = voices[v];
        if (!o.running || o.fast) return false;
        o.fast = true;
        o.once(o.printer->paragraph, frame);
        o.slowGain.toward({ { frame, 0, .005f } });
        o.fastGain.toward({ { frame + static_cast<long long>(o.printer->paragraph.size()), 1, .005f } });
        return true;
    }
    void paragraph(int v)
    {
        Voice &o = voices[v];
        if (!o.running || o.fast || frame <= o.quietUntil) return;
        o.once(o.printer->paragraph, frame);
        o.slowGain.toward({ { frame, 0, .003f }, { frame + static_cast<long long>(o.printer->paragraph.size()), 1, .003f } });
        o.quietUntil = frame + static_cast<long long>(.6 * SR);
    }
    void end(int v)
    {
        Voice &o = voices[v];
        if (!o.running) return;
        o.running = false;
        o.slowGain.toward({ { frame, 0, .004f } });
        o.fastGain.toward({ { frame, 0, .004f } });
        o.loopsEndAt = frame + static_cast<long long>(.06 * SR);
        const long long from = std::max(frame, o.sentEndsAt);
        o.once(o.printer->closing, from);
        o.closingEndsAt = from + static_cast<long long>(o.printer->closing.size());
    }
    void sent(int v, float volume, double wait, const Sound &sending)
    {
        Voice &o = voices[v];
        if (!o.running) o.out = volume * LOUDEST;
        const long long from = std::max(frame + static_cast<long long>(wait * SR),
                                        o.closingEndsAt + static_cast<long long>(.02 * SR));
        o.once(sending, from);
        o.sentEndsAt = from + static_cast<long long>(sending.size());
    }
    bool idle(int v) const { return !voices[v].running && !voices[v].loopsOn && voices[v].shots.empty(); }
    bool idle() const
    {
        for (int v = 0; v < MaxVoices; v++) if (!idle(v)) return false;
        return true;
    }

    // On the audio thread, or the test's. The voices printing share the
    // level of one: two at once are no louder than one, and as one ends the
    // others rise back to it, gently, as the level of each change does.
    void render(float *to, unsigned frames)
    {
        os_unfair_lock_lock(&lock);
        int looping = 0;
        for (const Voice &o : voices) if (o.loopsOn) looping++;
        const float share = 1.f / float(std::max(1, looping));
        for (unsigned i = 0; i < frames; i++, frame++) {
            shared += (share - shared) * shareCoeff;
            double s = 0;
            for (Voice &o : voices) s += o.next(frame) * o.out;
            to[i] = float(std::clamp(s * shared, -1.0, 1.0));
        }
        os_unfair_lock_unlock(&lock);
    }

    os_unfair_lock lock;

private:
    // The levels follow Web Audio's setTargetAtTime: from `at` on, toward
    // `target`, with time constant `tau`.
    struct Step { long long at; float target; float tau; };
    struct Gain {
        float value = 0, target = 0, coeff = 1;
        Step steps[2];
        int count = 0;
        void set(float v) { value = target = v; count = 0; }
        void toward(std::initializer_list<Step> list) {
            count = 0;
            for (const Step &s : list) if (count < 2) steps[count++] = s;
        }
        void tick(long long frame) {
            if (count > 0 && steps[0].at <= frame) {
                target = steps[0].target;
                coeff = 1.f - std::exp(-1.f / (steps[0].tau * SR));
                steps[0] = steps[1];
                count--;
            }
            value += (target - value) * coeff;
        }
    };
    // A sound played once, from frame `from` on.
    struct Shot { const Sound *sound; size_t at; long long from; };
    static constexpr size_t MaxShots = 8;
    struct Voice {
        bool running = false, loopsOn = false, fast = false;
        const Printer *printer = nullptr;  // of its loops: set while they are on
        Gain slowGain, fastGain;
        size_t slowAt = 0, fastAt = 0;
        long long loopsEndAt = -1, quietUntil = 0, closingEndsAt = 0, sentEndsAt = 0;
        float out = 1;
        std::vector<Shot> shots;
        void once(const Sound &sound, long long from)
        {
            if (shots.size() < MaxShots) shots.push_back({ &sound, 0, from });
        }
        double next(long long frame)
        {
            double s = 0;
            if (loopsOn) {
                slowGain.tick(frame);
                fastGain.tick(frame);
                s += printer->slow[slowAt] * slowGain.value + printer->fast[fastAt] * fastGain.value;
                if (++slowAt >= printer->slow.size()) slowAt = 0;
                if (++fastAt >= printer->fast.size()) fastAt = 0;
                if (loopsEndAt >= 0 && frame >= loopsEndAt) loopsOn = false;
            }
            for (size_t k = 0; k < shots.size();) {
                Shot &o = shots[k];
                if (frame < o.from) { k++; continue; }
                s += (*o.sound)[o.at++];
                if (o.at >= o.sound->size()) { shots[k] = shots.back(); shots.pop_back(); }
                else k++;
            }
            return s;
        }
    };

    Printer printers[std::size(PRINTERS)];
    Sound sends[std::size(SENDS)];
    Voice voices[MaxVoices];
    long long frame = 0;
    float shared = 1;
    const float shareCoeff = 1.f - std::exp(-1.f / (.05f * SR));
};

PrintingSound::PrintingSound(bool silent, QObject *parent)
    : QObject(parent), m_silent(silent), m_mixer(std::make_unique<PrintingMixer>())
{
    m_idle.setSingleShot(true);
    m_idle.setInterval(IDLE_MS);
    connect(&m_idle, &QTimer::timeout, this, [this] {
        os_unfair_lock_lock(&m_mixer->lock);
        const bool idle = m_mixer->idle();
        os_unfair_lock_unlock(&m_mixer->lock);
        if (m_printing.isEmpty() && (idle || !outputRuns())) closeOutput();
        else if (m_printing.isEmpty()) m_idle.start();
    });
}

PrintingSound::~PrintingSound()
{
    closeOutput();
}

void PrintingSound::note(const QString &call)
{
    if (!m_silent) return;
    m_calls << call;
    emit callsChanged();
}

int PrintingSound::voiceOf(const QString &owner)
{
    const auto known = m_voices.constFind(owner);
    if (known != m_voices.constEnd()) return *known;
    // A voice no one plays now; its last owner's name let go.
    os_unfair_lock_lock(&m_mixer->lock);
    int free = -1;
    for (int v = 0; v < PrintingMixer::MaxVoices && free < 0; v++)
        if (m_mixer->idle(v)) free = v;
    os_unfair_lock_unlock(&m_mixer->lock);
    if (free < 0) return -1;
    for (auto it = m_voices.begin(); it != m_voices.end();) {
        if (*it == free) it = m_voices.erase(it);
        else ++it;
    }
    m_voices.insert(owner, free);
    return free;
}

void PrintingSound::print(const QString &owner, qreal volume, bool fast, const QString &name)
{
    if (owner.isEmpty()) return;
    const Printer &printer = m_mixer->printer(name);
    m_idle.stop();
    if (!ensureOutput()) return;
    const int v = voiceOf(owner);
    if (v < 0) return;
    os_unfair_lock_lock(&m_mixer->lock);
    m_mixer->begin(v, float(qBound(0.0, volume, 1.0)), printer);
    const bool spedUp = fast && m_mixer->speedUp(v);
    os_unfair_lock_unlock(&m_mixer->lock);
    if (!m_printing.contains(owner)) {
        m_printing << owner;
        note(QStringLiteral("start %1").arg(owner));
        if (m_printing.size() == 1) emit playingChanged();
    }
    if (spedUp) note(QStringLiteral("fast %1").arg(owner));
}

void PrintingSound::paragraph(const QString &owner)
{
    if (!m_printing.contains(owner)) return;
    const int v = voiceOf(owner);
    if (v < 0) return;
    os_unfair_lock_lock(&m_mixer->lock);
    m_mixer->paragraph(v);
    os_unfair_lock_unlock(&m_mixer->lock);
    note(QStringLiteral("paragraph %1").arg(owner));
}

void PrintingSound::stop(const QString &owner)
{
    if (!m_printing.contains(owner)) return;
    const int v = voiceOf(owner);
    if (v >= 0) {
        os_unfair_lock_lock(&m_mixer->lock);
        m_mixer->end(v);
        os_unfair_lock_unlock(&m_mixer->lock);
    }
    m_printing.removeAll(owner);
    note(QStringLiteral("stop %1").arg(owner));
    if (m_printing.isEmpty()) {
        emit playingChanged();
        m_idle.start();
    }
}

void PrintingSound::sent(const QString &owner, qreal volume, const QString &name)
{
    if (owner.isEmpty() || name == QLatin1String("none")) return;
    const Sound &sending = m_mixer->sending(name);
    // Speakers at rest may miss the first of what plays, and this is short:
    // on an output opened for it, it waits a moment.
    const double wait = m_silent || outputRuns() ? 0 : .25;
    if (!ensureOutput()) return;
    const int v = voiceOf(owner);
    if (v < 0) return;
    os_unfair_lock_lock(&m_mixer->lock);
    m_mixer->sent(v, float(qBound(0.0, volume, 1.0)), wait, sending);
    os_unfair_lock_unlock(&m_mixer->lock);
    note(QStringLiteral("sent %1").arg(owner));
    if (m_printing.isEmpty()) m_idle.start();
}

QVariantMap PrintingSound::render(qreal seconds)
{
    if (!m_silent || seconds <= 0) return {};
    std::vector<float> a(size_t(std::lround(seconds * SR)));
    m_mixer->render(a.data(), unsigned(a.size()));
    double peak = 0, e = 0;
    for (float x : a) {
        peak = std::max(peak, double(std::fabs(x)));
        e += double(x) * x;
    }
    return { { QStringLiteral("peak"), peak },
             { QStringLiteral("rms"), a.empty() ? 0.0 : std::sqrt(e / a.size()) } };
}

void PrintingSound::clearCalls()
{
    m_calls.clear();
    emit callsChanged();
}

/// Whether the output opened still plays: macOS stops it when the speakers
/// change (headphones, another device).
bool PrintingSound::outputRuns() const
{
    return m_output && static_cast<AVAudioEngine *>(m_output).running;
}

bool PrintingSound::ensureOutput()
{
    if (m_silent || outputRuns()) return true;
    if (m_failed.isValid() && !m_failed.hasExpired(RETRY_MS)) return false;
    closeOutput();
    @autoreleasepool {
        AVAudioEngine *engine = [[AVAudioEngine alloc] init];
        AVAudioFormat *format = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatFloat32
                                                                 sampleRate:SR channels:1 interleaved:NO];
        PrintingMixer *mixer = m_mixer.get();
        AVAudioSourceNode *source = [[AVAudioSourceNode alloc] initWithFormat:format
            renderBlock:^OSStatus(BOOL *, const AudioTimeStamp *, AVAudioFrameCount frames, AudioBufferList *data) {
                float *first = static_cast<float *>(data->mBuffers[0].mData);
                mixer->render(first, frames);
                for (UInt32 b = 1; b < data->mNumberBuffers; b++)
                    memcpy(data->mBuffers[b].mData, first, frames * sizeof(float));
                return noErr;
            }];
        [engine attachNode:source];
        [engine connect:source to:engine.mainMixerNode format:format];
        [source release];
        [format release];
        NSError *error = nil;
        if (![engine startAndReturnError:&error]) {
            qWarning("PrintingSound: no audio output: %s", error.localizedDescription.UTF8String);
            [engine release];
            m_failed.start();
            return false;
        }
        m_failed.invalidate();
        m_output = engine;
    }
    return true;
}

void PrintingSound::closeOutput()
{
    if (!m_output) return;
    AVAudioEngine *engine = static_cast<AVAudioEngine *>(m_output);
    m_output = nullptr;
    [engine stop];
    [engine release];
}
