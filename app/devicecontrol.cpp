// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "devicecontrol.h"

#include "androidemulator.h"

#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QPointer>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QTimer>
#include <QUuid>

#include <CoreAudio/CoreAudio.h>
#include <CoreFoundation/CoreFoundation.h>

#include <algorithm>
#include <cerrno>
#include <cmath>
#include <csignal>
#include <cstdlib>
#include <cstring>

#include <libproc.h>
#include <mach/mach_time.h>
#include <sys/resource.h>
#include <sys/sysctl.h>
#include <unistd.h>

namespace {

// ---- checked words ---------------------------------------------------------------------

bool matches(const QString &pattern, const QString &value)
{
    return QRegularExpression(pattern).match(value).hasMatch();
}

// A language, as "fr", "pt-BR" or "zh-Hans".
bool validLanguage(const QString &value)
{
    return value.size() <= 35 && matches(QStringLiteral("^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$"), value);
}

// A locale, as "fr_FR" (Apple's) or "fr-FR" (Android's).
bool validLocale(const QString &value)
{
    return value.size() <= 35 && matches(QStringLiteral("^[A-Za-z]{2,3}([_-][A-Za-z0-9]{2,8})*$"), value);
}

// An IANA time zone, as "Europe/Paris", "America/Argentina/Buenos_Aires" or "UTC".
bool validTimeZone(const QString &value)
{
    return value.size() <= 64 && matches(QStringLiteral("^[A-Za-z][A-Za-z0-9_+-]*(/[A-Za-z0-9_+-]+){0,2}$"), value);
}

// An Android package, as "com.example.app".
bool validPackage(const QString &value)
{
    return value.size() <= 255 && matches(QStringLiteral("^[A-Za-z][A-Za-z0-9_]*(\\.[A-Za-z][A-Za-z0-9_]*)+$"), value);
}

// An Apple bundle identifier, as "com.example.App".
bool validBundleId(const QString &value)
{
    return value.size() <= 255 && matches(QStringLiteral("^[A-Za-z0-9][A-Za-z0-9._-]*$"), value);
}

bool validEnvironmentName(const QString &value)
{
    return value.size() <= 128 && matches(QStringLiteral("^[A-Za-z_][A-Za-z0-9_]*$"), value);
}

// A clock time, "9:41" or "09:41".
bool validClock(const QString &value)
{
    return matches(QStringLiteral("^([01]?[0-9]|2[0-3]):[0-5][0-9]$"), value);
}

// An ISO 8601 date and time, which simctl's status bar also takes, setting
// the date where the device shows one.
bool validIsoTime(const QString &value)
{
    return matches(QStringLiteral("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}(:\\d{2}(\\.\\d+)?)?(Z|[+-]\\d{2}:?\\d{2})?$"), value);
}

// An address to open, "scheme:" and the rest: no spaces or control
// characters, so it cannot be taken for an option either.
bool validUrl(const QString &value)
{
    return value.size() <= 8192 && matches(QStringLiteral("^[A-Za-z][A-Za-z0-9+.-]*:[^\\s\\x00-\\x1f\\x7f]+$"), value);
}

// A location scenario's name, as "City Run": never a path, which simctl's
// scenarios may also be.
bool validScenario(const QString &value)
{
    return matches(QStringLiteral("^[A-Za-z0-9][A-Za-z0-9 ._-]{0,63}$"), value);
}

// "latitude,longitude" in degrees, as simctl takes a place; "" when `place`
// { latitude, longitude } is none.
QString coordinates(const QVariantMap &place)
{
    bool haveLatitude = false, haveLongitude = false;
    const double latitude = place.value(QStringLiteral("latitude")).toDouble(&haveLatitude);
    const double longitude = place.value(QStringLiteral("longitude")).toDouble(&haveLongitude);
    if (!haveLatitude || !haveLongitude || !(latitude >= -90 && latitude <= 90)
        || !(longitude >= -180 && longitude <= 180))
        return QString();
    return QStringLiteral("%1,%2").arg(QString::number(latitude, 'f', 7), QString::number(longitude, 'f', 7));
}

// A number as the device's settings take it: no exponent, few digits.
QString decimal(double value)
{
    QString text = QString::number(value, 'f', 3);
    while (text.contains(QLatin1Char('.')) && (text.endsWith(QLatin1Char('0')) || text.endsWith(QLatin1Char('.'))))
        text.chop(1);
    return text;
}

// The last non-empty line of `text`; `fallback` if none.
QString lastLine(const QByteArray &text, const QString &fallback)
{
    const QStringList lines = QString::fromUtf8(text).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (auto it = lines.crbegin(); it != lines.crend(); ++it) {
        if (!it->trimmed().isEmpty())
            return it->trimmed();
    }
    return fallback;
}

// Why a program failed, in a line: what it printed on its standard error,
// else on its standard output.
QString failure(const QByteArray &err, const QByteArray &out, const QString &fallback)
{
    const QString said = lastLine(err, QString());
    return !said.isEmpty() ? said : lastLine(out, fallback);
}

// "key=value" lines, as the device's shell scripts below print them.
QHash<QString, QString> keyValues(const QByteArray &text)
{
    QHash<QString, QString> values;
    for (const QString &line : QString::fromUtf8(text).split(QLatin1Char('\n'))) {
        const int eq = line.indexOf(QLatin1Char('='));
        if (eq > 0)
            values.insert(line.left(eq).trimmed(), line.mid(eq + 1).trimmed());
    }
    return values;
}

// ---- bounds --------------------------------------------------------------------------------

// What set_clipboard takes and read_clipboard gives at most.
const int MaxClipboardCharacters = 100000;
// start_recording's longest, and what it records for when not told.
const int MaxRecordingSeconds = 60;
// How long a recording may take to start (measured: 0.3 to 1 s), and to
// write its file once it is told to end: each within the 30 s its request
// is given (mcp.cpp's kSimulatorControlTimeoutMs).
const int RecordingStartMs = 25000;
const int RecordingSaveMs = 20000;

// ---- the content sizes of a simulated Apple device ------------------------------------

// Each content size category, as simctl names it, with the body text's size
// in points at it (Apple's Human Interface Guidelines, Dynamic Type sizes:
// 17 at "large", the default), so a font_scale maps to the nearest one.
struct ContentSize
{
    const char *name;
    double bodyPoints;
};
const ContentSize ContentSizes[] = {
    {"extra-small", 14}, {"small", 15}, {"medium", 16}, {"large", 17}, {"extra-large", 19},
    {"extra-extra-large", 21}, {"extra-extra-extra-large", 23}, {"accessibility-medium", 28},
    {"accessibility-large", 33}, {"accessibility-extra-large", 40}, {"accessibility-extra-extra-large", 47},
    {"accessibility-extra-extra-extra-large", 53},
};
const double DefaultBodyPoints = 17;

QString contentSizeFor(double scale)
{
    const ContentSize *best = &ContentSizes[0];
    for (const ContentSize &size : ContentSizes) {
        if (std::abs(size.bodyPoints / DefaultBodyPoints - scale) < std::abs(best->bodyPoints / DefaultBodyPoints - scale))
            best = &size;
    }
    return QLatin1String(best->name);
}

QVariant scaleOfContentSize(const QString &name)
{
    for (const ContentSize &size : ContentSizes) {
        if (name == QLatin1String(size.name))
            return std::round(size.bodyPoints / DefaultBodyPoints * 100) / 100;
    }
    return QVariant();
}

bool knownContentSize(const QString &name)
{
    return scaleOfContentSize(name).isValid();
}

// ---- the Mac's audio outputs --------------------------------------------------------------

struct AudioOutput
{
    QString uid;
    QString name;
};

// The Mac's audio devices that play sound, as CoreAudio lists them.
QList<AudioOutput> audioOutputs()
{
    AudioObjectPropertyAddress address = {kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal,
                                          kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &address, 0, nullptr, &size) != noErr || size == 0)
        return {};
    QList<AudioObjectID> ids(size / sizeof(AudioObjectID));
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, 0, nullptr, &size, ids.data()) != noErr)
        return {};
    ids.resize(size / sizeof(AudioObjectID));
    const auto text = [](AudioObjectID id, AudioObjectPropertySelector selector) {
        const AudioObjectPropertyAddress wanted = {selector, kAudioObjectPropertyScopeGlobal,
                                                   kAudioObjectPropertyElementMain};
        CFStringRef value = nullptr;
        UInt32 bytes = sizeof(value);
        if (AudioObjectGetPropertyData(id, &wanted, 0, nullptr, &bytes, &value) != noErr || !value)
            return QString();
        const QString found = QString::fromCFString(value);
        CFRelease(value);
        return found;
    };
    QList<AudioOutput> outputs;
    for (AudioObjectID id : std::as_const(ids)) {
        const AudioObjectPropertyAddress streams = {kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput,
                                                    kAudioObjectPropertyElementMain};
        UInt32 bytes = 0;
        if (AudioObjectGetPropertyDataSize(id, &streams, 0, nullptr, &bytes) != noErr || bytes == 0)
            continue;
        const QString uid = text(id, kAudioDevicePropertyDeviceUID);
        if (!uid.isEmpty())
            outputs.append({uid, text(id, kAudioObjectPropertyName)});
    }
    return outputs;
}

// The uid devicectl takes for the Mac's audio output `name` names: its uid,
// else its name, else its name in any case; "systemDefault" for "default".
// "" when none or several have it, `error` then saying which there are:
// devicectl takes a uid the Mac does not have without a word, and has the
// device play on some other output (measured, Xcode 27.3).
QString audioOutputFor(const QString &name, QString &error)
{
    if (name.compare(QLatin1String("default"), Qt::CaseInsensitive) == 0)
        return QStringLiteral("systemDefault");
    const QList<AudioOutput> outputs = audioOutputs();
    QStringList exact, sameLetters, listed;
    for (const AudioOutput &output : outputs) {
        if (output.uid == name)
            return output.uid;
        if (output.name == name)
            exact << output.uid;
        if (output.name.compare(name, Qt::CaseInsensitive) == 0)
            sameLetters << output.uid;
        listed << QStringLiteral("\"%1\" (%2)").arg(output.name, output.uid);
    }
    const QStringList &matches = exact.isEmpty() ? sameLetters : exact;
    if (matches.size() == 1)
        return matches.first();
    error = matches.size() > 1
                ? QStringLiteral("Several of the Mac's audio outputs are named \"%1\"; name one by its uid: %2")
                      .arg(name, matches.join(QStringLiteral(", ")))
                : QStringLiteral("The Mac has no audio output named \"%1\"; it has %2, and \"default\" for its default "
                                 "output").arg(name, listed.isEmpty() ? QStringLiteral("none") : listed.join(QStringLiteral(", ")));
    return QString();
}

// ---- the processes of a device ----------------------------------------------------------

// Every process's parent, by pid.
QHash<pid_t, pid_t> parents()
{
    QHash<pid_t, pid_t> found;
    const int count = proc_listallpids(nullptr, 0);
    if (count <= 0)
        return found;
    QList<pid_t> pids(count + 64);
    const int listed = proc_listallpids(pids.data(), int(pids.size() * sizeof(pid_t)));
    for (int i = 0; i < listed; ++i) {
        proc_bsdinfo info;
        if (pids[i] > 0 && proc_pidinfo(pids[i], PROC_PIDTBSDINFO, 0, &info, sizeof(info)) == int(sizeof(info)))
            found.insert(pids[i], pid_t(info.pbi_ppid));
    }
    return found;
}

// `root` and every process under it.
QList<pid_t> treeOf(pid_t root, const QHash<pid_t, pid_t> &parent)
{
    if (root <= 0 || !parent.contains(root))
        return {};
    QHash<pid_t, QList<pid_t>> children;
    for (auto it = parent.cbegin(); it != parent.cend(); ++it)
        children[it.value()].append(it.key());
    QList<pid_t> tree{root};
    for (int i = 0; i < tree.size(); ++i)
        tree.append(children.value(tree[i]));
    return tree;
}

// The arguments process `pid` was started with, raw (KERN_PROCARGS2: argc,
// the program's path, then each argument, NUL-separated); empty when they
// cannot be read.
QByteArray argumentsOf(pid_t pid)
{
    int argmax = 0;
    size_t size = sizeof(argmax);
    int argmaxMib[2] = {CTL_KERN, KERN_ARGMAX};
    if (sysctl(argmaxMib, 2, &argmax, &size, nullptr, 0) != 0 || argmax <= 0)
        return {};
    QByteArray buffer(argmax, '\0');
    size = size_t(argmax);
    int mib[3] = {CTL_KERN, KERN_PROCARGS2, pid};
    if (sysctl(mib, 3, buffer.data(), &size, nullptr, 0) != 0)
        return {};
    buffer.truncate(qsizetype(size));
    return buffer;
}

// The launchd_sim that runs simulated device `udid`: every process of a
// booted device runs under it, and it is started with the device's own
// bootstrap file, ".../CoreSimulator/Devices/<UDID>/data/var/run/
// launchd_bootstrap.plist" (measured, Xcode 27.2). 0 when it is not booted.
pid_t launchdSimOf(const QString &udid, const QHash<pid_t, pid_t> &parent)
{
    const QByteArray mark = "/Devices/" + udid.toUpper().toUtf8() + "/";
    for (auto it = parent.cbegin(); it != parent.cend(); ++it) {
        char name[2 * MAXCOMLEN + 1] = {};
        if (proc_name(it.key(), name, sizeof(name)) <= 0 || qstrcmp(name, "launchd_sim") != 0)
            continue;
        if (argumentsOf(it.key()).toUpper().contains(mark))
            return it.key();
    }
    return 0;
}

// The host processes of a pane's device: a simulated device's launchd_sim
// and everything under it, an AVD's emulator and everything under it.
QList<pid_t> processesOf(const QString &platform, const QString &device)
{
    const QHash<pid_t, pid_t> parent = parents();
    if (platform == QLatin1String("android")) {
        const RunningEmulator emulator = RunningEmulator::find(device);
        return emulator.valid() ? treeOf(pid_t(emulator.pid), parent) : QList<pid_t>();
    }
    return treeOf(launchdSimOf(device, parent), parent);
}

// Nanoseconds of CPU process `pid` has used, -1 when it cannot be read. The
// rusage times are in Mach absolute time units, which on Apple silicon are
// not nanoseconds (timebase 125/3, measured), so they are converted.
qint64 cpuNanoseconds(pid_t pid)
{
    rusage_info_v2 usage;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V2, reinterpret_cast<rusage_info_t *>(&usage)) != 0)
        return -1;
    static mach_timebase_info_data_t timebase = [] {
        mach_timebase_info_data_t base;
        mach_timebase_info(&base);
        return base;
    }();
    const long double ticks = (long double)usage.ri_user_time + (long double)usage.ri_system_time;
    return qint64(ticks * timebase.numer / timebase.denom);
}

// Each process's CPU time, by pid; a process gone is left out.
QHash<pid_t, qint64> cpuTimes(const QList<pid_t> &pids)
{
    QHash<pid_t, qint64> times;
    for (pid_t pid : pids) {
        const qint64 ns = cpuNanoseconds(pid);
        if (ns >= 0)
            times.insert(pid, ns);
    }
    return times;
}

// Whether process `pid` is in the background state PRIO_DARWIN_BG puts it
// in: its task's base priority is then 4 (MAXPRI_THROTTLE), where a normal
// one's is 31 less its nice value, so 11 at the least (measured on a process
// of the same user at nice 5, no root needed: 26, 4 in the background, 26
// again out of it).
bool inBackground(pid_t pid)
{
    proc_taskinfo info;
    return proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, sizeof(info)) == int(sizeof(info)) && info.pti_priority <= 4;
}

// The highest nice value among `pids`; 0 for none.
int niceOf(const QList<pid_t> &pids)
{
    int highest = 0;
    for (pid_t pid : pids) {
        errno = 0;
        const int nice = getpriority(PRIO_PROCESS, id_t(pid));
        if (errno == 0)
            highest = std::max(highest, nice);
    }
    return highest;
}

// How `pids` run on the Mac: level "background", "low" (nice 10 or more) or
// "normal", with the nice value and whether they are in the background.
QVariantMap priorityOf(const QList<pid_t> &pids)
{
    const int nice = niceOf(pids);
    const bool background = std::any_of(pids.cbegin(), pids.cend(), inBackground);
    return {{QStringLiteral("level"), background ? QStringLiteral("background")
                                      : nice >= 10 ? QStringLiteral("low")
                                                   : QStringLiteral("normal")},
            {QStringLiteral("nice"), nice},
            {QStringLiteral("background"), background}};
}

// Sets `pids`' priority to `level`; why not, for the first that refused.
// low raises their nice value to 10; it cannot be lowered again by a
// process that is not root (measured: setpriority back to 0 is EACCES), so
// normal only takes them out of the background, which can be undone
// (measured: ps -o pri 31 -> 4 -> 31).
QString setPriority(const QList<pid_t> &pids, const QString &level)
{
    QString error;
    for (pid_t pid : pids) {
        const int darwin = level == QLatin1String("background") ? PRIO_DARWIN_BG : 0;
        if (setpriority(PRIO_DARWIN_PROCESS, id_t(pid), darwin) != 0 && errno != ESRCH && error.isEmpty())
            error = QStringLiteral("process %1: %2").arg(pid).arg(QString::fromLocal8Bit(strerror(errno)));
        if (level != QLatin1String("low"))
            continue;
        errno = 0;
        const int nice = getpriority(PRIO_PROCESS, id_t(pid));
        if (errno == 0 && nice < 10 && setpriority(PRIO_PROCESS, id_t(pid), 10) != 0 && errno != ESRCH
            && error.isEmpty())
            error = QStringLiteral("process %1: %2").arg(pid).arg(QString::fromLocal8Bit(strerror(errno)));
    }
    return error;
}

QVariantList pidList(const QList<pid_t> &pids)
{
    QVariantList list;
    for (pid_t pid : pids)
        list.append(int(pid));
    return list;
}

int sysctlNumber(const char *name)
{
    int value = 0;
    size_t size = sizeof(value);
    return sysctlbyname(name, &value, &size, nullptr, 0) == 0 ? value : 0;
}

// ---- an AVD's own configuration ---------------------------------------------------------

// MB from a config.ini size: "1536M", "2G", or a plain number of MB.
int megabytes(QString value)
{
    value = value.trimmed().toUpper();
    int factor = 1;
    if (value.endsWith(QLatin1String("MB")) || value.endsWith(QLatin1String("GB")))
        value.chop(1);
    if (value.endsWith(QLatin1Char('G'))) {
        factor = 1024;
        value.chop(1);
    } else if (value.endsWith(QLatin1Char('M'))) {
        value.chop(1);
    }
    return value.toInt() * factor;
}

// The keys of AVD folder `folder`'s config.ini that its next boot reads for
// what performance() sets: cores, memory_mb and gpu.
QVariantMap avdConfig(const QString &folder)
{
    QVariantMap config;
    QFile file(QDir(folder).filePath(QStringLiteral("config.ini")));
    if (folder.isEmpty() || !file.open(QIODevice::ReadOnly) || file.size() > 262144)
        return config;
    for (const QByteArray &raw : file.readAll().split('\n')) {
        const int eq = raw.indexOf('=');
        if (eq <= 0)
            continue;
        const QByteArray key = raw.left(eq).trimmed();
        const QString value = QString::fromUtf8(raw.mid(eq + 1).trimmed());
        if (key == "hw.cpu.ncore")
            config.insert(QStringLiteral("cores"), value.toInt());
        else if (key == "hw.ramSize")
            config.insert(QStringLiteral("memory_mb"), megabytes(value));
        else if (key == "hw.gpu.mode")
            config.insert(QStringLiteral("gpu"), value);
    }
    return config;
}

// Writes `options`' cores, memory_mb and gpu into AVD folder `folder`'s
// config.ini, each in its own key, everything else left as it is; the file
// as it was is kept once, beside it, as config.ini.crtplus-backup. Why not,
// or empty.
QString persistAvdConfig(const QString &folder, const QVariantMap &options)
{
    const QString path = QDir(folder).filePath(QStringLiteral("config.ini"));
    QFile file(path);
    if (folder.isEmpty() || !file.open(QIODevice::ReadOnly))
        return QStringLiteral("The AVD's config.ini could not be read");
    const QByteArray before = file.readAll();
    file.close();
    QHash<QByteArray, QByteArray> wanted;
    if (options.contains(QStringLiteral("cores")))
        wanted.insert("hw.cpu.ncore", QByteArray::number(options.value(QStringLiteral("cores")).toInt()));
    if (options.contains(QStringLiteral("memory_mb")))
        wanted.insert("hw.ramSize", QByteArray::number(options.value(QStringLiteral("memory_mb")).toInt()) + "M");
    if (options.contains(QStringLiteral("gpu")))
        wanted.insert("hw.gpu.mode", options.value(QStringLiteral("gpu")).toString().toUtf8());
    if (wanted.isEmpty())
        return {};
    QList<QByteArray> lines = before.split('\n');
    QSet<QByteArray> written;
    for (QByteArray &line : lines) {
        const int eq = line.indexOf('=');
        const QByteArray key = eq > 0 ? line.left(eq).trimmed() : QByteArray();
        if (wanted.contains(key)) {
            line = key + " = " + wanted.value(key);
            written.insert(key);
        }
    }
    if (!lines.isEmpty() && lines.last().isEmpty())
        lines.removeLast();
    for (auto it = wanted.cbegin(); it != wanted.cend(); ++it) {
        if (!written.contains(it.key()))
            lines.append(it.key() + " = " + it.value());
    }
    const QString backup = path + QStringLiteral(".crtplus-backup");
    if (!QFileInfo::exists(backup) && !QFile::copy(path, backup))
        return QStringLiteral("The AVD's config.ini could not be backed up, so it was left as it is");
    QSaveFile out(path);
    if (!out.open(QIODevice::WriteOnly) || out.write(lines.join('\n') + '\n') < 0 || !out.commit())
        return QStringLiteral("The AVD's config.ini could not be written: %1").arg(out.errorString());
    return {};
}

// What an emulator runs with, from its command line (RunningEmulator::
// arguments), over its AVD's config.ini: cores, memory_mb, gpu, boot,
// save_snapshot and headless.
QVariantMap runningOptions(const RunningEmulator &emulator, const QVariantMap &config)
{
    QVariantMap running = config;
    running.insert(QStringLiteral("boot"), QStringLiteral("quick"));
    running.insert(QStringLiteral("save_snapshot"), true);
    // qemu-system-aarch64-headless is what -no-window runs (measured,
    // emulator 37.3: its cmdline names that program).
    running.insert(QStringLiteral("headless"), emulator.arguments.contains(QStringLiteral("-no-window"))
                   || (!emulator.arguments.isEmpty() && emulator.arguments.first().endsWith(QLatin1String("-headless"))));
    const QStringList &args = emulator.arguments;
    for (int i = 0; i < args.size(); ++i) {
        const QString &arg = args[i];
        const QString value = i + 1 < args.size() ? args[i + 1] : QString();
        if (arg == QLatin1String("-cores"))
            running.insert(QStringLiteral("cores"), value.toInt());
        else if (arg == QLatin1String("-memory"))
            running.insert(QStringLiteral("memory_mb"), value.toInt());
        else if (arg == QLatin1String("-gpu"))
            running.insert(QStringLiteral("gpu"), value);
        else if (arg == QLatin1String("-no-snapshot-load") || arg == QLatin1String("-no-snapshot"))
            running.insert(QStringLiteral("boot"), QStringLiteral("cold"));
        if (arg == QLatin1String("-no-snapshot-save") || arg == QLatin1String("-no-snapshot"))
            running.insert(QStringLiteral("save_snapshot"), false);
    }
    return running;
}

// ---- simctl listapps --------------------------------------------------------------------

QVariant fromPropertyList(CFTypeRef value)
{
    if (!value)
        return {};
    const CFTypeID type = CFGetTypeID(value);
    if (type == CFStringGetTypeID())
        return QString::fromCFString(CFStringRef(value));
    if (type == CFBooleanGetTypeID())
        return bool(CFBooleanGetValue(CFBooleanRef(value)));
    if (type == CFNumberGetTypeID()) {
        double number = 0;
        CFNumberGetValue(CFNumberRef(value), kCFNumberDoubleType, &number);
        return number;
    }
    if (type == CFArrayGetTypeID()) {
        QVariantList list;
        for (CFIndex i = 0; i < CFArrayGetCount(CFArrayRef(value)); ++i)
            list.append(fromPropertyList(CFArrayGetValueAtIndex(CFArrayRef(value), i)));
        return list;
    }
    if (type == CFDictionaryGetTypeID()) {
        QVariantMap map;
        const CFIndex count = CFDictionaryGetCount(CFDictionaryRef(value));
        QList<const void *> keys(count), values(count);
        CFDictionaryGetKeysAndValues(CFDictionaryRef(value), keys.data(), values.data());
        for (CFIndex i = 0; i < count; ++i) {
            if (CFGetTypeID(CFTypeRef(keys[i])) == CFStringGetTypeID())
                map.insert(QString::fromCFString(CFStringRef(keys[i])), fromPropertyList(CFTypeRef(values[i])));
        }
        return map;
    }
    return {};
}

// simctl listapps' output, an old-style (OpenStep) property list of the
// device's apps by bundle id, which CoreFoundation reads; its user apps
// alone, as { app, name, version, build }, sorted by bundle id.
QVariantList userApps(const QByteArray &plist)
{
    QVariantList apps;
    CFDataRef data = CFDataCreate(nullptr, reinterpret_cast<const UInt8 *>(plist.constData()), plist.size());
    CFPropertyListRef list = data ? CFPropertyListCreateWithData(nullptr, data, kCFPropertyListImmutable, nullptr, nullptr)
                                  : nullptr;
    const QVariantMap all = fromPropertyList(list).toMap();
    if (list)
        CFRelease(list);
    if (data)
        CFRelease(data);
    for (auto it = all.cbegin(); it != all.cend(); ++it) {
        const QVariantMap app = it.value().toMap();
        if (app.value(QStringLiteral("ApplicationType")).toString() != QLatin1String("User"))
            continue;
        QString name = app.value(QStringLiteral("CFBundleDisplayName")).toString();
        if (name.isEmpty())
            name = app.value(QStringLiteral("CFBundleName")).toString();
        apps.append(QVariantMap{{QStringLiteral("app"), it.key()},
                                {QStringLiteral("name"), name},
                                {QStringLiteral("version"), app.value(QStringLiteral("CFBundleShortVersionString"))},
                                {QStringLiteral("build"), app.value(QStringLiteral("CFBundleVersion"))}});
    }
    return apps;
}

// `defaults read`'s print of an array, "(\n    fr,\n    \"en-US\"\n)", as a list.
QStringList defaultsArray(const QByteArray &text)
{
    QString body = QString::fromUtf8(text).trimmed();
    if (body.startsWith(QLatin1Char('(')))
        body = body.mid(1);
    if (body.endsWith(QLatin1Char(')')))
        body.chop(1);
    QStringList items;
    for (QString item : body.split(QLatin1Char(','), Qt::SkipEmptyParts)) {
        item = item.trimmed();
        if (item.startsWith(QLatin1Char('"')) && item.endsWith(QLatin1Char('"')) && item.size() >= 2)
            item = item.mid(1, item.size() - 2);
        if (!item.isEmpty())
            items.append(item);
    }
    return items;
}

// What `simctl status_bar <udid> list` prints, as its "Name: value" lines;
// overridden is whether it lists any.
QVariantMap statusBarOverrides(const QByteArray &text)
{
    // Some share a line (measured, Xcode 26: "WiFi Mode: 3, WiFi Bars: 3",
    // "Battery State: 2, Battery Level: 100, Not Charging: 0"); a name starts
    // the line or follows ", ", so the time's own colon is no name.
    static const QRegularExpression name(QStringLiteral("(?:^|,\\s+)([A-Za-z][A-Za-z ]*):\\s*"));
    static const QString operatorName = QStringLiteral("Operator Name");
    QVariantMap bar;
    for (const QString &raw : QString::fromUtf8(text).split(QLatin1Char('\n'))) {
        const QString line = raw.trimmed();
        // The heading ends with its colon; a value follows the others'.
        if (line.isEmpty() || line.endsWith(QLatin1Char(':')))
            continue;
        // The operator's name is any text, so it keeps its whole line.
        if (line.startsWith(operatorName + QLatin1Char(':'))) {
            bar.insert(operatorName, line.mid(operatorName.size() + 1).trimmed());
            continue;
        }
        QList<QRegularExpressionMatch> names;
        for (auto it = name.globalMatch(line); it.hasNext();)
            names.append(it.next());
        for (int i = 0; i < names.size(); ++i) {
            const int start = names[i].capturedEnd();
            const int end = i + 1 < names.size() ? names[i + 1].capturedStart() : line.size();
            bar.insert(names[i].captured(1).trimmed(), line.mid(start, end - start).trimmed());
        }
    }
    bar.insert(QStringLiteral("overridden"), !bar.isEmpty());
    return bar;
}

} // namespace

DeviceControl::DeviceControl(AndroidEmulators *emulators, QObject *parent)
    : QObject(parent),
      m_emulators(emulators)
{
}

DeviceControl::~DeviceControl() = default;

int DeviceControl::next()
{
    return ++m_lastRequest;
}

void DeviceControl::answer(int request, bool ok, const QString &error, const QVariantMap &result)
{
    // From the event loop, never within the call that asked.
    QMetaObject::invokeMethod(this, [this, request, ok, error, result] {
        emit finished(request, ok, error, result);
    }, Qt::QueuedConnection);
}

void DeviceControl::fail(int request, const QString &error)
{
    answer(request, false, error);
}

void DeviceControl::run(const Command &command, Ran done)
{
    auto *process = new QProcess(this);
    process->setProgram(command.program);
    process->setArguments(command.args);
    if (!command.environment.isEmpty())
        process->setProcessEnvironment(command.environment);
    if (command.input.isEmpty())
        process->setStandardInputFile(QProcess::nullDevice());
    auto settled = std::make_shared<bool>(false);
    auto finish = [process, done, settled](const Output &output) {
        if (*settled)
            return;
        *settled = true;
        process->disconnect();
        if (process->state() != QProcess::NotRunning)
            process->kill();
        process->deleteLater();
        done(output);
    };
    auto *timer = new QTimer(process);
    timer->setSingleShot(true);
    const QString name = QFileInfo(command.program).fileName();
    const int seconds = command.timeoutMs / 1000;
    connect(timer, &QTimer::timeout, this, [finish, name, seconds] {
        Output output;
        output.err = QStringLiteral("%1 did not finish in %2 seconds").arg(name).arg(seconds).toUtf8();
        finish(output);
    });
    connect(process, &QProcess::finished, this, [process, finish](int code, QProcess::ExitStatus exit) {
        Output output;
        output.code = exit == QProcess::NormalExit ? code : -1;
        output.out = process->readAllStandardOutput();
        output.err = process->readAllStandardError();
        if (exit != QProcess::NormalExit && output.err.isEmpty())
            output.err = "it ended abnormally";
        finish(output);
    });
    connect(process, &QProcess::errorOccurred, this, [process, finish, name](QProcess::ProcessError error) {
        // A program that never started has no finished() to come.
        if (error != QProcess::FailedToStart)
            return;
        Output output;
        output.err = QStringLiteral("%1 could not be run: %2").arg(name, process->errorString()).toUtf8();
        finish(output);
    });
    timer->start(command.timeoutMs);
    process->start();
    if (!command.input.isEmpty()) {
        process->write(command.input);
        process->closeWriteChannel();
    }
}

void DeviceControl::runAll(const QList<Command> &commands, std::function<void(const QList<Output> &)> done)
{
    // One after another; the first that fails ends the list, its output last.
    // The step holds itself weakly: each command's callback owns it while
    // that command runs, so it goes with the last one.
    auto outputs = std::make_shared<QList<Output>>();
    auto step = std::make_shared<std::function<void(int)>>();
    std::weak_ptr<std::function<void(int)>> weakStep = step;
    *step = [this, commands, done, outputs, weakStep](int index) {
        if (index >= commands.size()) {
            done(*outputs);
            return;
        }
        run(commands[index], [done, outputs, step = weakStep.lock(), index](const Output &output) {
            outputs->append(output);
            if (!output.ok())
                done(*outputs);
            else if (step)
                (*step)(index + 1);
        });
    };
    (*step)(0);
}

DeviceControl::Command DeviceControl::simctl(const QString &udid, const QStringList &args) const
{
    Command command;
    command.program = QStringLiteral("/usr/bin/xcrun");
    command.args = QStringList{QStringLiteral("simctl")};
    // The device goes after the subcommand: simctl <subcommand> <udid> ...
    if (!args.isEmpty())
        command.args << args.first() << udid << args.mid(1);
    return command;
}

DeviceControl::Command DeviceControl::devicectl(const QString &udid, const QStringList &args) const
{
    // devicectl reaches real phones too, by their names as well: the device
    // is always the pane's, by a udid the public functions have checked is
    // one, and nothing an AI tool gave.
    Command command;
    command.program = QStringLiteral("/usr/bin/xcrun");
    command.args = QStringList{QStringLiteral("devicectl"), QStringLiteral("device")} + args
                   + QStringList{QStringLiteral("--device"), udid, QStringLiteral("--json-output"), QStringLiteral("-")};
    return command;
}

// What devicectl said it did (the "result" of the JSON it prints), or, when
// it failed, why in `error`, in its own words without its codes.
QVariantMap DeviceControl::devicectlResult(const Output &output, QString &error)
{
    error.clear();
    const QVariantMap said = QJsonDocument::fromJson(output.out).toVariant().toMap();
    if (output.ok())
        return said.value(QStringLiteral("result")).toMap();
    const QVariantMap failed = said.value(QStringLiteral("error")).toMap();
    // An Xcode before 27.3: its devicectl does not know the command (64, a
    // usage error; every value given it is checked first), xcrun finds none
    // (72), or it knows real devices alone and finds no device by this udid
    // (CoreDeviceError 1000).
    if (output.code == 64 || output.code == 72 || failed.value(QStringLiteral("code")).toInt() == 1000) {
        error = QStringLiteral("This needs Xcode 27.3 or later: this Mac's devicectl, which comes with Xcode, cannot do "
                               "it to a simulated device");
        return {};
    }
    error = failed.value(QStringLiteral("userInfo")).toMap().value(QStringLiteral("NSLocalizedDescription")).toMap()
                .value(QStringLiteral("string")).toString();
    if (error.isEmpty())
        error = failure(output.err, output.out, QStringLiteral("xcrun devicectl failed"));
    return {};
}

bool DeviceControl::androidTarget(int request, const QString &avd, QString &serial)
{
    const RunningEmulator emulator = RunningEmulator::find(avd);
    if (!emulator.valid()) {
        fail(request, QStringLiteral("%1 is not running: boot it first").arg(avd));
        return false;
    }
    if (emulator.consolePort <= 0) {
        fail(request, QStringLiteral("The emulator did not say its adb serial"));
        return false;
    }
    if (AndroidSdk::find().adb().isEmpty()) {
        fail(request, QStringLiteral("The Android SDK's adb was not found: install the SDK's Platform Tools in "
                                     "Android Studio's SDK Manager"));
        return false;
    }
    serial = QStringLiteral("emulator-%1").arg(emulator.consolePort);
    return true;
}

DeviceControl::Command DeviceControl::adb(const QString &serial, const QStringList &args) const
{
    Command command;
    command.program = AndroidSdk::find().adb();
    command.args = QStringList{QStringLiteral("-s"), serial} + args;
    return command;
}

DeviceControl::Command DeviceControl::adbShell(const QString &serial, const QString &script) const
{
    // One argument: adb hands it to the device's shell as it is, which reads
    // it as a script (runAndroidShell).
    return adb(serial, {QStringLiteral("shell"), script});
}

// ---- settings ---------------------------------------------------------------------------

int DeviceControl::settings(const QString &platform, const QString &device, const QVariantMap &changes)
{
    const int request = next();
    if (platform == QLatin1String("ios")) {
        if (QUuid::fromString(device).isNull())
            fail(request, QStringLiteral("No simulated device has this identifier"));
        else
            iosSettings(request, device, changes);
    } else if (platform == QLatin1String("android")) {
        androidSettings(request, device, changes);
    } else {
        fail(request, QStringLiteral("A platform is ios or android"));
    }
    return request;
}

void DeviceControl::iosSettings(int request, const QString &udid, const QVariantMap &changes)
{
    QList<Command> commands;
    QStringList changed, needsReboot, notes;
    if (changes.contains(QStringLiteral("animation_scale"))) {
        fail(request, QStringLiteral("animation_scale is an Android device's: a simulated Apple device has animations "
                                     "on or off (Reduce Motion)"));
        return;
    }
    // What devicectl alone sets, before anything else, so that an Xcode
    // without it leaves the rest as it was; StandBy first of all, as the
    // device refuses to show it but from its lock screen.
    const auto given = [&changes](const char *key) { return changes.contains(QLatin1String(key)); };
    const auto isOn = [&changes](const char *key) { return changes.value(QLatin1String(key)).toBool(); };
    if (given("standby")) {
        commands << devicectl(udid, {QStringLiteral("settings"), QStringLiteral("standby"),
                                     isOn("standby") ? QStringLiteral("--show") : QStringLiteral("--hide")});
        changed << QStringLiteral("standby");
    }
    if (given("biometrics")) {
        commands << devicectl(udid, {QStringLiteral("settings"), QStringLiteral("biometrics"),
                                     isOn("biometrics") ? QStringLiteral("--enable") : QStringLiteral("--disable")});
        changed << QStringLiteral("biometrics");
    }
    if (given("voiceover")) {
        commands << devicectl(udid, {QStringLiteral("settings"), QStringLiteral("voiceover"),
                                     isOn("voiceover") ? QStringLiteral("--enable") : QStringLiteral("--disable")});
        changed << QStringLiteral("voiceover");
        if (isOn("voiceover"))
            notes << QStringLiteral("With VoiceOver on, a tap only selects what it touches and two taps activate it; the "
                                    "first time it is turned on, the device shows an alert about its gestures, over "
                                    "everything until it is dismissed");
    }
    QStringList look;
    if (given("reduce_transparency")) {
        look << QStringLiteral("--reduce-transparency")
             << (isOn("reduce_transparency") ? QStringLiteral("on") : QStringLiteral("off"));
        changed << QStringLiteral("reduce_transparency");
    }
    if (given("liquid_glass_opacity")) {
        const double opacity = changes.value(QStringLiteral("liquid_glass_opacity")).toDouble();
        if (!(opacity >= 0 && opacity <= 1)) {
            fail(request, QStringLiteral("liquid_glass_opacity is from 0 to 1"));
            return;
        }
        look << QStringLiteral("--liquid-glass-opacity") << decimal(opacity);
        changed << QStringLiteral("liquid_glass_opacity");
    }
    if (!look.isEmpty())
        commands << devicectl(udid, QStringList{QStringLiteral("settings"), QStringLiteral("appearance")} + look);
    QStringList sound;
    if (given("volume")) {
        const double volume = changes.value(QStringLiteral("volume")).toDouble();
        if (!(volume >= 0 && volume <= 100) || volume != std::floor(volume)) {
            fail(request, QStringLiteral("volume is a whole number from 0 to 100"));
            return;
        }
        sound << QStringLiteral("--volume") << QString::number(int(volume));
        changed << QStringLiteral("volume");
    }
    if (given("audio_output")) {
        QString error;
        const QString uid = audioOutputFor(changes.value(QStringLiteral("audio_output")).toString(), error);
        if (uid.isEmpty()) {
            fail(request, error);
            return;
        }
        sound << QStringLiteral("--output-device=") + uid;
        changed << QStringLiteral("audio_output");
    }
    if (!sound.isEmpty())
        commands << devicectl(udid, QStringList{QStringLiteral("settings"), QStringLiteral("audio")} + sound);
    if (given("increase_contrast")) {
        commands << simctl(udid, {QStringLiteral("ui"), QStringLiteral("increase_contrast"),
                                  isOn("increase_contrast") ? QStringLiteral("enabled") : QStringLiteral("disabled")});
        changed << QStringLiteral("increase_contrast");
    }
    // Reduce Motion: what a simulated device has for "animations off". The
    // system and apps that honour it dissolve rather than move; an app's
    // own animations run on, as no setting outside the app stops them.
    QVariant reduce = changes.value(QStringLiteral("reduce_motion"));
    if (changes.contains(QStringLiteral("animations")))
        reduce = changes.value(QStringLiteral("animations")).toString() == QLatin1String("off");
    if (reduce.isValid()) {
        commands << simctl(udid, {QStringLiteral("spawn"), QStringLiteral("defaults"), QStringLiteral("write"),
                                  QStringLiteral("com.apple.Accessibility"), QStringLiteral("ReduceMotionEnabled"),
                                  QStringLiteral("-bool"), reduce.toBool() ? QStringLiteral("YES") : QStringLiteral("NO")});
        // The processes running read the setting again as this is posted
        // (INFERRED from libAccessibility's notification; an app launched
        // afterwards reads it anyway).
        Command notify = simctl(udid, {QStringLiteral("spawn"), QStringLiteral("notifyutil"), QStringLiteral("-p"),
                                       QStringLiteral("com.apple.accessibility.reduce.motion.status")});
        commands << notify;
        changed << QStringLiteral("reduce_motion");
    }
    const QVariant bar = changes.value(QStringLiteral("status_bar"));
    if (bar.isValid()) {
        if (bar.typeId() == QMetaType::QString) {
            if (bar.toString() != QLatin1String("clear")) {
                fail(request, QStringLiteral("status_bar is \"clear\" or the overrides to set"));
                return;
            }
            commands << simctl(udid, {QStringLiteral("status_bar"), QStringLiteral("clear")});
        } else {
            const QVariantMap map = bar.toMap();
            QStringList args{QStringLiteral("status_bar"), QStringLiteral("override")};
            const QString time = map.value(QStringLiteral("time")).toString();
            if (!time.isEmpty()) {
                if (!validClock(time) && !validIsoTime(time)) {
                    fail(request, QStringLiteral("status_bar time is a clock time, as 9:41, or an ISO 8601 date and time"));
                    return;
                }
                args << QStringLiteral("--time") << time;
            }
            if (map.contains(QStringLiteral("battery_level")))
                args << QStringLiteral("--batteryLevel")
                     << QString::number(std::clamp(map.value(QStringLiteral("battery_level")).toInt(), 0, 100));
            const QString state = map.value(QStringLiteral("battery_state")).toString();
            if (!state.isEmpty()) {
                if (state != QLatin1String("charging") && state != QLatin1String("charged")
                    && state != QLatin1String("discharging")) {
                    fail(request, QStringLiteral("status_bar battery_state is charging, charged or discharging"));
                    return;
                }
                args << QStringLiteral("--batteryState") << state;
            }
            if (map.contains(QStringLiteral("wifi_bars"))) {
                // A simulated device shows 3 bars at most; Android 4.
                const int bars = std::clamp(map.value(QStringLiteral("wifi_bars")).toInt(), 0, 3);
                if (map.value(QStringLiteral("wifi_bars")).toInt() > 3)
                    notes << QStringLiteral("A simulated Apple device shows 3 Wi-Fi bars at most: it shows 3");
                args << QStringLiteral("--wifiMode") << QStringLiteral("active") << QStringLiteral("--wifiBars")
                     << QString::number(bars);
            }
            if (map.contains(QStringLiteral("cellular_bars")))
                args << QStringLiteral("--cellularMode") << QStringLiteral("active") << QStringLiteral("--cellularBars")
                     << QString::number(std::clamp(map.value(QStringLiteral("cellular_bars")).toInt(), 0, 4));
            static const QStringList networks = {
                QStringLiteral("hide"), QStringLiteral("wifi"), QStringLiteral("3g"), QStringLiteral("4g"),
                QStringLiteral("lte"), QStringLiteral("lte-a"), QStringLiteral("lte+"), QStringLiteral("5g"),
                QStringLiteral("5g+"), QStringLiteral("5g-uwb"), QStringLiteral("5g-uc")};
            const QString network = map.value(QStringLiteral("data_network")).toString();
            if (!network.isEmpty()) {
                if (!networks.contains(network)) {
                    fail(request, QStringLiteral("status_bar data_network is one of %1").arg(networks.join(QStringLiteral(", "))));
                    return;
                }
                args << QStringLiteral("--dataNetwork") << network;
            }
            if (map.contains(QStringLiteral("operator"))) {
                // An argument of simctl's own, never a shell's: any text.
                const QString name = map.value(QStringLiteral("operator")).toString();
                if (name.size() > 32 || name.contains(QRegularExpression(QStringLiteral("[\\x00-\\x1f\\x7f]")))) {
                    fail(request, QStringLiteral("status_bar operator is up to 32 characters on one line"));
                    return;
                }
                args << QStringLiteral("--operatorName") << name;
            }
            if (args.size() == 2) {
                fail(request, QStringLiteral("status_bar names nothing to set"));
                return;
            }
            commands << simctl(udid, args);
        }
        changed << QStringLiteral("status_bar");
    }
    // The system's language and region: kept by the device, read by the
    // system and its apps as they start, so the system has them once the
    // device boots again; an app launched with simulator_app's language
    // and locale has them at once.
    const QString language = changes.value(QStringLiteral("language")).toString();
    if (changes.contains(QStringLiteral("language"))) {
        if (!validLanguage(language)) {
            fail(request, QStringLiteral("language is a language tag, as fr or pt-BR"));
            return;
        }
        commands << simctl(udid, {QStringLiteral("spawn"), QStringLiteral("defaults"), QStringLiteral("write"),
                                  QStringLiteral("-g"), QStringLiteral("AppleLanguages"), QStringLiteral("-array"), language});
        changed << QStringLiteral("language");
        needsReboot << QStringLiteral("language");
    }
    const QString locale = changes.value(QStringLiteral("locale")).toString();
    if (changes.contains(QStringLiteral("locale"))) {
        if (!validLocale(locale)) {
            fail(request, QStringLiteral("locale is a locale, as fr_FR"));
            return;
        }
        commands << simctl(udid, {QStringLiteral("spawn"), QStringLiteral("defaults"), QStringLiteral("write"),
                                  QStringLiteral("-g"), QStringLiteral("AppleLocale"), QStringLiteral("-string"),
                                  QString(locale).replace(QLatin1Char('-'), QLatin1Char('_'))});
        changed << QStringLiteral("locale");
        needsReboot << QStringLiteral("locale");
    }
    if (changes.contains(QStringLiteral("time_zone"))) {
        fail(request, QStringLiteral("A simulated device keeps the Mac's time zone: give time_zone to an app as "
                                     "simulator_app launches it"));
        return;
    }
    QString size = changes.value(QStringLiteral("content_size")).toString();
    if (changes.contains(QStringLiteral("font_scale"))) {
        const double scale = changes.value(QStringLiteral("font_scale")).toDouble();
        if (!(scale >= 0.5 && scale <= 3.5)) {
            fail(request, QStringLiteral("font_scale is from 0.5 to 3.5"));
            return;
        }
        size = contentSizeFor(scale);
        notes << QStringLiteral("font_scale %1 is the content size %2 on a simulated Apple device").arg(decimal(scale), size);
    }
    if (!size.isEmpty()) {
        if (!knownContentSize(size)) {
            fail(request, QStringLiteral("content_size is a content size category, as large or extra-large"));
            return;
        }
        commands << simctl(udid, {QStringLiteral("ui"), QStringLiteral("content_size"), size});
        changed << QStringLiteral("content_size");
    }
    QVariantMap done{{QStringLiteral("changed"), changed}, {QStringLiteral("needs_reboot"), needsReboot},
                     {QStringLiteral("notes"), notes}};
    if (commands.isEmpty()) {
        iosReadSettings(request, udid, done);
        return;
    }
    // The notification is no failure: the setting is written already. So
    // the commands run in two lists, it alone in the second.
    QList<Command> first, then;
    for (const Command &command : std::as_const(commands))
        (command.args.contains(QStringLiteral("notifyutil")) ? then : first) << command;
    QPointer<DeviceControl> self(this);
    runAll(first, [this, self, request, udid, done, first, then](const QList<Output> &outputs) {
        if (!self)
            return;
        if (!outputs.isEmpty() && !outputs.last().ok()) {
            QString error;
            if (first.at(outputs.size() - 1).args.first() == QLatin1String("devicectl"))
                devicectlResult(outputs.last(), error);
            else
                error = failure(outputs.last().err, outputs.last().out, QStringLiteral("xcrun simctl failed"));
            fail(request, error);
            return;
        }
        if (then.isEmpty()) {
            iosReadSettings(request, udid, done);
            return;
        }
        runAll(then, [this, self, request, udid, done](const QList<Output> &posted) {
            if (!self)
                return;
            QVariantMap result = done;
            if (!posted.isEmpty() && !posted.last().ok()) {
                QStringList notes = result.value(QStringLiteral("notes")).toStringList();
                notes << QStringLiteral("Reduce Motion is set, but running apps may see it only once they are launched again");
                result.insert(QStringLiteral("notes"), notes);
            }
            iosReadSettings(request, udid, result);
        });
    });
}

void DeviceControl::iosReadSettings(int request, const QString &udid, const QVariantMap &done)
{
    // Each read alone, as a key never written fails to be read.
    const QList<Command> reads = {
        simctl(udid, {QStringLiteral("status_bar"), QStringLiteral("list")}),
        simctl(udid, {QStringLiteral("ui"), QStringLiteral("content_size")}),
        simctl(udid, {QStringLiteral("spawn"), QStringLiteral("defaults"), QStringLiteral("read"),
                      QStringLiteral("com.apple.Accessibility"), QStringLiteral("ReduceMotionEnabled")}),
        simctl(udid, {QStringLiteral("spawn"), QStringLiteral("defaults"), QStringLiteral("read"), QStringLiteral("-g"),
                      QStringLiteral("AppleLanguages")}),
        simctl(udid, {QStringLiteral("spawn"), QStringLiteral("defaults"), QStringLiteral("read"), QStringLiteral("-g"),
                      QStringLiteral("AppleLocale")}),
        simctl(udid, {QStringLiteral("ui"), QStringLiteral("increase_contrast")}),
        devicectl(udid, {QStringLiteral("info"), QStringLiteral("appearance")}),
        devicectl(udid, {QStringLiteral("info"), QStringLiteral("audio")}),
        devicectl(udid, {QStringLiteral("info"), QStringLiteral("voiceover")}),
        devicectl(udid, {QStringLiteral("info"), QStringLiteral("standby")}),
        // With neither --enable nor --disable it only says which there are.
        devicectl(udid, {QStringLiteral("settings"), QStringLiteral("biometrics")}),
    };
    auto outputs = std::make_shared<QList<Output>>();
    auto step = std::make_shared<std::function<void(int)>>();
    std::weak_ptr<std::function<void(int)>> weakStep = step;
    QPointer<DeviceControl> self(this);
    *step = [this, self, reads, outputs, weakStep, request, done](int index) {
        if (!self)
            return;
        if (index < reads.size()) {
            run(reads[index], [outputs, step = weakStep.lock(), index](const Output &output) {
                outputs->append(output);
                if (step)
                    (*step)(index + 1);
            });
            return;
        }
        const Output &bar = outputs->at(0), &size = outputs->at(1), &motion = outputs->at(2),
                     &languages = outputs->at(3), &locale = outputs->at(4);
        if (!bar.ok()) {
            fail(request, failure(bar.err, bar.out, QStringLiteral("xcrun simctl status_bar failed")));
            return;
        }
        QVariantMap settings;
        settings.insert(QStringLiteral("status_bar"), statusBarOverrides(bar.out));
        const QString category = size.ok() ? lastLine(size.out, QString()) : QString();
        settings.insert(QStringLiteral("content_size"), category.isEmpty() ? QVariant() : QVariant(category));
        settings.insert(QStringLiteral("font_scale"), scaleOfContentSize(category));
        // Never set reads as off: the key is missing.
        const bool reduced = motion.ok() && lastLine(motion.out, QString()) == QLatin1String("1");
        settings.insert(QStringLiteral("reduce_motion"), reduced);
        settings.insert(QStringLiteral("animations"), reduced ? QStringLiteral("reduced") : QStringLiteral("on"));
        const QStringList list = languages.ok() ? defaultsArray(languages.out) : QStringList();
        settings.insert(QStringLiteral("languages"), list);
        settings.insert(QStringLiteral("language"), list.isEmpty() ? QVariant() : QVariant(list.first()));
        const QString region = locale.ok() ? lastLine(locale.out, QString()) : QString();
        settings.insert(QStringLiteral("locale"), region.isEmpty() ? QVariant() : QVariant(region));
        settings.insert(QStringLiteral("time_zone"), QVariant());
        const QString contrast = outputs->at(5).ok() ? lastLine(outputs->at(5).out, QString()) : QString();
        settings.insert(QStringLiteral("increase_contrast"),
                        contrast == QLatin1String("enabled")    ? QVariant(true)
                        : contrast == QLatin1String("disabled") ? QVariant(false)
                                                                : QVariant());
        // devicectl's, which an older Xcode cannot read: those are left out,
        // and the notes say why.
        const auto add = [&settings](const QString &name, const QVariant &value) {
            if (!value.isNull())
                settings.insert(name, value);
        };
        QStringList unread;
        QString unreadWhy;
        const auto said = [&outputs, &unread, &unreadWhy](int at, const QStringList &names) {
            QString error;
            const QVariantMap found = devicectlResult(outputs->at(at), error);
            if (!error.isEmpty()) {
                unread << names;
                if (unreadWhy.isEmpty())
                    unreadWhy = error;
            }
            return found;
        };
        const QVariantMap look = said(6, {QStringLiteral("reduce_transparency"), QStringLiteral("liquid_glass_opacity")});
        add(QStringLiteral("reduce_transparency"),
            look.value(QStringLiteral("reduceTransparency")).toMap().value(QStringLiteral("enabled")));
        add(QStringLiteral("liquid_glass_opacity"), look.value(QStringLiteral("liquidGlassOpacity")));
        const QVariantMap sound = said(7, {QStringLiteral("volume"), QStringLiteral("audio_output")});
        add(QStringLiteral("volume"), sound.value(QStringLiteral("volume")));
        // { systemDefault: {} }, or { device: { _0: uid } }.
        const QVariantMap output = sound.value(QStringLiteral("audioOutputDevice")).toMap();
        add(QStringLiteral("audio_output"), output.contains(QStringLiteral("systemDefault"))
                                                ? QVariant(QStringLiteral("default"))
                                                : output.value(QStringLiteral("device")).toMap().value(QStringLiteral("_0")));
        add(QStringLiteral("voiceover"), said(8, {QStringLiteral("voiceover")}).value(QStringLiteral("enabled")));
        add(QStringLiteral("standby"), said(9, {QStringLiteral("standby")}).value(QStringLiteral("state")));
        QVariantMap biometrics;
        for (const QVariant &one : said(10, {QStringLiteral("biometrics")}).value(QStringLiteral("biometrics")).toList())
            biometrics.insert(one.toMap().value(QStringLiteral("type")).toString(),
                              one.toMap().value(QStringLiteral("enabled")));
        add(QStringLiteral("biometrics"), biometrics.isEmpty() ? QVariant() : QVariant(biometrics));
        QVariantMap result = done;
        result.insert(QStringLiteral("platform"), QStringLiteral("ios"));
        result.insert(QStringLiteral("settings"), settings);
        QStringList notes = result.value(QStringLiteral("notes")).toStringList();
        notes << QStringLiteral("time_zone: a simulated device keeps the Mac's; simulator_app gives an app its own as it "
                                "launches it");
        if (!unread.isEmpty())
            notes << QStringLiteral("Not read: %1. %2").arg(unread.join(QStringLiteral(", ")), unreadWhy);
        if (!result.value(QStringLiteral("needs_reboot")).toStringList().isEmpty())
            notes << QStringLiteral("language and locale reach the system once the device boots again "
                                    "(simulator_device shut_down, then boot); an app launched now has them");
        result.insert(QStringLiteral("notes"), notes);
        answer(request, true, QString(), result);
    };
    (*step)(0);
}

void DeviceControl::androidSettings(int request, const QString &avd, const QVariantMap &changes)
{
    QString serial;
    if (!androidTarget(request, avd, serial))
        return;
    // One script for the device's shell: each change, then every setting
    // read back as key=value lines. A change that fails says so as
    // fail=<what>. Only checked words and numbers made here go in it.
    QStringList script, changed, needsReboot, notes;
    const auto change = [&script](const QString &what, const QString &command) {
        script << QStringLiteral("%1 >/dev/null 2>&1 || echo fail=%2").arg(command, what);
    };
    QVariant scale;
    if (changes.contains(QStringLiteral("animations")))
        scale = changes.value(QStringLiteral("animations")).toString() == QLatin1String("off") ? 0.0 : 1.0;
    if (changes.contains(QStringLiteral("animation_scale")))
        scale = changes.value(QStringLiteral("animation_scale")).toDouble();
    if (scale.isValid()) {
        const double value = scale.toDouble();
        if (!(value >= 0 && value <= 10)) {
            fail(request, QStringLiteral("animation_scale is from 0 to 10"));
            return;
        }
        // The three of Developer options: windows, transitions and the
        // animator's durations, which apps' own animations run on.
        for (const char *key : {"window_animation_scale", "transition_animation_scale", "animator_duration_scale"})
            change(QStringLiteral("animations"),
                   QStringLiteral("settings put global %1 %2").arg(QLatin1String(key), decimal(value)));
        changed << QStringLiteral("animations");
    }
    if (changes.contains(QStringLiteral("font_scale"))) {
        const double value = changes.value(QStringLiteral("font_scale")).toDouble();
        if (!(value >= 0.5 && value <= 3.5)) {
            fail(request, QStringLiteral("font_scale is from 0.5 to 3.5"));
            return;
        }
        change(QStringLiteral("font_scale"), QStringLiteral("settings put system font_scale %1").arg(decimal(value)));
        changed << QStringLiteral("font_scale");
    }
    if (changes.contains(QStringLiteral("content_size"))) {
        fail(request, QStringLiteral("content_size is a simulated Apple device's: give an Android device font_scale"));
        return;
    }
    if (changes.contains(QStringLiteral("reduce_motion"))) {
        fail(request, QStringLiteral("reduce_motion is a simulated Apple device's: give an Android device animations "
                                     "or animation_scale"));
        return;
    }
    const QVariant bar = changes.value(QStringLiteral("status_bar"));
    QVariantMap barNow = m_androidStatusBars.value(avd);
    if (bar.isValid()) {
        // SystemUI's demo mode, the status bar Android's own screenshots
        // use: allowed, entered, then each part set by a broadcast.
        const QString demo = QStringLiteral("am broadcast -a com.android.systemui.demo -e command ");
        if (bar.typeId() == QMetaType::QString) {
            if (bar.toString() != QLatin1String("clear")) {
                fail(request, QStringLiteral("status_bar is \"clear\" or the overrides to set"));
                return;
            }
            change(QStringLiteral("status_bar"), demo + QStringLiteral("exit"));
            barNow.clear();
        } else {
            const QVariantMap map = bar.toMap();
            change(QStringLiteral("status_bar"), QStringLiteral("settings put global sysui_demo_allowed 1"));
            change(QStringLiteral("status_bar"), demo + QStringLiteral("enter"));
            // Notifications hidden, so none that comes changes the bar.
            change(QStringLiteral("status_bar"), demo + QStringLiteral("notifications -e visible false"));
            const QString time = map.value(QStringLiteral("time")).toString();
            if (!time.isEmpty()) {
                if (!validClock(time) && !validIsoTime(time)) {
                    fail(request, QStringLiteral("status_bar time is a clock time, as 9:41, or an ISO 8601 date and time"));
                    return;
                }
                // The clock alone: hhmm, from an ISO time's hours and minutes.
                const QString clock = validClock(time) ? time : time.mid(11, 5);
                const QStringList parts = clock.split(QLatin1Char(':'));
                const QString hhmm = QStringLiteral("%1%2").arg(parts[0].toInt(), 2, 10, QLatin1Char('0')).arg(parts[1]);
                change(QStringLiteral("status_bar"), demo + QStringLiteral("clock -e hhmm ") + hhmm);
                barNow.insert(QStringLiteral("time"), clock);
            }
            if (map.contains(QStringLiteral("battery_level")) || map.contains(QStringLiteral("battery_state"))) {
                const int level = std::clamp(map.value(QStringLiteral("battery_level"),
                                                       barNow.value(QStringLiteral("battery_level"), 100)).toInt(), 0, 100);
                const QString state = map.value(QStringLiteral("battery_state"),
                                                barNow.value(QStringLiteral("battery_state"), QStringLiteral("discharging")))
                                          .toString();
                if (state != QLatin1String("charging") && state != QLatin1String("charged")
                    && state != QLatin1String("discharging")) {
                    fail(request, QStringLiteral("status_bar battery_state is charging, charged or discharging"));
                    return;
                }
                change(QStringLiteral("status_bar"), demo + QStringLiteral("battery -e level %1 -e plugged %2")
                                                               .arg(level)
                                                               .arg(state == QLatin1String("discharging")
                                                                        ? QLatin1String("false") : QLatin1String("true")));
                barNow.insert(QStringLiteral("battery_level"), level);
                barNow.insert(QStringLiteral("battery_state"), state);
            }
            if (map.contains(QStringLiteral("wifi_bars"))) {
                const int bars = std::clamp(map.value(QStringLiteral("wifi_bars")).toInt(), 0, 4);
                change(QStringLiteral("status_bar"), demo + QStringLiteral("network -e wifi show -e level %1").arg(bars));
                barNow.insert(QStringLiteral("wifi_bars"), bars);
            }
            const QString network = map.value(QStringLiteral("data_network")).toString();
            if (map.contains(QStringLiteral("cellular_bars")) || !network.isEmpty()) {
                // Apple's names, as Android's demo mode names them.
                static const QHash<QString, QString> types = {
                    {QStringLiteral("3g"), QStringLiteral("3g")},   {QStringLiteral("4g"), QStringLiteral("4g")},
                    {QStringLiteral("lte"), QStringLiteral("lte")}, {QStringLiteral("lte-a"), QStringLiteral("lte+")},
                    {QStringLiteral("lte+"), QStringLiteral("lte+")}, {QStringLiteral("5g"), QStringLiteral("5g")},
                    {QStringLiteral("5g+"), QStringLiteral("5g+")}, {QStringLiteral("5g-uwb"), QStringLiteral("5g+")},
                    {QStringLiteral("5g-uc"), QStringLiteral("5g+")}};
                if (!network.isEmpty() && network != QLatin1String("hide") && network != QLatin1String("wifi")
                    && !types.contains(network)) {
                    fail(request, QStringLiteral("status_bar data_network is hide, wifi, 3g, 4g, lte, lte-a, lte+, 5g, "
                                                 "5g+, 5g-uwb or 5g-uc"));
                    return;
                }
                const int bars = std::clamp(map.value(QStringLiteral("cellular_bars"),
                                                      barNow.value(QStringLiteral("cellular_bars"), 4)).toInt(), 0, 4);
                if (network == QLatin1String("hide")) {
                    change(QStringLiteral("status_bar"), demo + QStringLiteral("network -e mobile hide"));
                } else {
                    QString command = demo + QStringLiteral("network -e mobile show -e level %1").arg(bars);
                    if (types.contains(network))
                        command += QStringLiteral(" -e datatype ") + types.value(network);
                    else if (network == QLatin1String("wifi"))
                        command += QStringLiteral(" -e datatype none");
                    change(QStringLiteral("status_bar"), command);
                }
                barNow.insert(QStringLiteral("cellular_bars"), bars);
                if (!network.isEmpty())
                    barNow.insert(QStringLiteral("data_network"), network);
            }
            if (map.contains(QStringLiteral("operator")))
                notes << QStringLiteral("operator is a simulated Apple device's: Android's demo mode shows none");
        }
        changed << QStringLiteral("status_bar");
    }
    if (changes.contains(QStringLiteral("time_zone"))) {
        const QString zone = changes.value(QStringLiteral("time_zone")).toString();
        if (!validTimeZone(zone)) {
            fail(request, QStringLiteral("time_zone is an IANA time zone, as Europe/Paris or UTC"));
            return;
        }
        // Automatic time zone off first, or the network's would set it back.
        change(QStringLiteral("time_zone"), QStringLiteral("settings put global auto_time_zone 0"));
        change(QStringLiteral("time_zone"), QStringLiteral("cmd alarm set-timezone ") + zone);
        changed << QStringLiteral("time_zone");
    }
    if (changes.contains(QStringLiteral("language")) || changes.contains(QStringLiteral("locale"))) {
        // One tag: the locale's, else the language's ("fr-FR", "fr").
        QString tag = changes.value(QStringLiteral("locale")).toString();
        if (tag.isEmpty())
            tag = changes.value(QStringLiteral("language")).toString();
        tag.replace(QLatin1Char('_'), QLatin1Char('-'));
        if (!validLocale(tag)) {
            fail(request, QStringLiteral("language is a language tag, as fr or pt-BR; locale a locale, as fr_FR"));
            return;
        }
        // The system's locale is a property only root may set; a Google APIs
        // image lets the shell become root with su, a Google Play one does
        // not. Android reads it as it starts.
        change(QStringLiteral("locale"), QStringLiteral("su 0 setprop persist.sys.locale ") + tag);
        changed << QStringLiteral("locale");
        needsReboot << QStringLiteral("locale");
    }
    script << QStringLiteral("echo __read__");
    script << QStringLiteral("echo window=$(settings get global window_animation_scale)")
           << QStringLiteral("echo transition=$(settings get global transition_animation_scale)")
           << QStringLiteral("echo animator=$(settings get global animator_duration_scale)")
           << QStringLiteral("echo font_scale=$(settings get system font_scale)")
           << QStringLiteral("echo time_zone=$(getprop persist.sys.timezone)")
           << QStringLiteral("echo auto_time_zone=$(settings get global auto_time_zone)")
           << QStringLiteral("echo locale=$(getprop persist.sys.locale)")
           << QStringLiteral("echo product_locale=$(getprop ro.product.locale)")
           << QStringLiteral("echo demo_allowed=$(settings get global sysui_demo_allowed)")
           << QStringLiteral("echo sdk=$(getprop ro.build.version.sdk)");
    Command command = adbShell(serial, script.join(QStringLiteral("; ")));
    QPointer<DeviceControl> self(this);
    run(command, [this, self, request, avd, changed, needsReboot, notes, barNow, bar](const Output &output) {
        if (!self)
            return;
        if (!output.ok() || !output.out.contains("__read__")) {
            fail(request, failure(output.err, output.out, QStringLiteral("adb failed")));
            return;
        }
        const QByteArray head = output.out.left(output.out.indexOf("__read__"));
        QStringList failed;
        for (const QString &line : QString::fromUtf8(head).split(QLatin1Char('\n'))) {
            if (line.startsWith(QLatin1String("fail=")) && !failed.contains(line.mid(5).trimmed()))
                failed << line.mid(5).trimmed();
        }
        if (bar.isValid() && !failed.contains(QStringLiteral("status_bar")))
            m_androidStatusBars.insert(avd, barNow);
        const QHash<QString, QString> read = keyValues(output.out.mid(output.out.indexOf("__read__")));
        // "null" is a setting never set: the system's default, 1.
        const auto number = [&read](const QString &key) {
            const QString value = read.value(key);
            return value.isEmpty() || value == QLatin1String("null") ? 1.0 : value.toDouble();
        };
        const double window = number(QStringLiteral("window")), transition = number(QStringLiteral("transition")),
                     animator = number(QStringLiteral("animator"));
        QVariantMap settings;
        settings.insert(QStringLiteral("animation_scales"),
                        QVariantMap{{QStringLiteral("window"), window}, {QStringLiteral("transition"), transition},
                                    {QStringLiteral("animator"), animator}});
        settings.insert(QStringLiteral("animations"), window == 0 && transition == 0 && animator == 0 ? QStringLiteral("off")
                                                      : window == 1 && transition == 1 && animator == 1 ? QStringLiteral("on")
                                                                                                        : QStringLiteral("scaled"));
        settings.insert(QStringLiteral("font_scale"), number(QStringLiteral("font_scale")));
        QVariantMap shownBar = m_androidStatusBars.value(avd);
        shownBar.insert(QStringLiteral("overridden"), !shownBar.isEmpty());
        settings.insert(QStringLiteral("status_bar"), shownBar);
        const QString zone = read.value(QStringLiteral("time_zone"));
        settings.insert(QStringLiteral("time_zone"), zone.isEmpty() ? QVariant() : QVariant(zone));
        settings.insert(QStringLiteral("auto_time_zone"), read.value(QStringLiteral("auto_time_zone")) != QLatin1String("0"));
        QString locale = read.value(QStringLiteral("locale"));
        if (locale.isEmpty())
            locale = read.value(QStringLiteral("product_locale"));
        settings.insert(QStringLiteral("locale"), locale.isEmpty() ? QVariant() : QVariant(locale));
        settings.insert(QStringLiteral("language"), locale.isEmpty() ? QVariant() : QVariant(locale.section(QLatin1Char('-'), 0, 0)));
        settings.insert(QStringLiteral("api_level"), read.value(QStringLiteral("sdk")).toInt());
        QStringList said = notes;
        said << QStringLiteral("status_bar is as CRT Plus set it since it started: Android's demo mode says nothing back");
        if (!needsReboot.isEmpty() && !failed.contains(QStringLiteral("locale")))
            said << QStringLiteral("the locale reaches the system once the device boots again (simulator_device "
                                   "shut_down, then boot); simulator_app gives an app its own at once");
        QVariantMap result{{QStringLiteral("platform"), QStringLiteral("android")},
                           {QStringLiteral("settings"), settings},
                           {QStringLiteral("changed"), changed},
                           {QStringLiteral("needs_reboot"), needsReboot},
                           {QStringLiteral("notes"), said}};
        if (!failed.isEmpty()) {
            QString why = QStringLiteral("The device did not take %1").arg(failed.join(QStringLiteral(", ")));
            if (failed.contains(QStringLiteral("locale")))
                why += QStringLiteral(" (its system image may not let the shell become root, as a Google Play one: "
                                      "give an app its own language with simulator_app launch)");
            // What it has now goes with the refusal, for the tool to show.
            result.insert(QStringLiteral("failed"), failed);
            answer(request, false, why, result);
            return;
        }
        answer(request, true, QString(), result);
    });
}

// ---- performance ------------------------------------------------------------------------

int DeviceControl::performance(const QString &platform, const QString &device, const QVariantMap &changes)
{
    const int request = next();
    const bool android = platform == QLatin1String("android");
    if (!android && platform != QLatin1String("ios")) {
        fail(request, QStringLiteral("A platform is ios or android"));
        return request;
    }
    if (!android && QUuid::fromString(device).isNull()) {
        fail(request, QStringLiteral("No simulated device has this identifier"));
        return request;
    }
    QStringList notes, unsupported;
    const QList<pid_t> pids = processesOf(platform, device);
    const QString level = changes.value(QStringLiteral("priority")).toString();
    if (!level.isEmpty()) {
        if (level != QLatin1String("normal") && level != QLatin1String("low") && level != QLatin1String("background")) {
            fail(request, QStringLiteral("priority is normal, low or background"));
            return request;
        }
        if (pids.isEmpty()) {
            fail(request, android ? QStringLiteral("%1 is not running").arg(device)
                                  : QStringLiteral("The device is not booted: it has no processes to set"));
            return request;
        }
        const QString error = setPriority(pids, level);
        if (!error.isEmpty()) {
            fail(request, QStringLiteral("The priority could not be set: %1").arg(error));
            return request;
        }
    }
    QVariantMap result{{QStringLiteral("platform"), platform}, {QStringLiteral("processes"), pidList(pids)}};
    const QVariantMap priority = priorityOf(pids);
    result.insert(QStringLiteral("priority"), priority);
    if (level == QLatin1String("normal") && priority.value(QStringLiteral("nice")).toInt() > 0)
        notes << QStringLiteral("Out of the background, but its nice value stays %1: only root lowers one, so it is "
                                "normal again once the device boots again")
                     .arg(priority.value(QStringLiteral("nice")).toInt());
    if (level == QLatin1String("low"))
        notes << QStringLiteral("low cannot be undone until the device boots again: only root lowers a nice value");
    if (!pids.isEmpty())
        notes << QStringLiteral("Processes the device starts later run as their parent does (INFERRED for the background "
                                "state); set it again after launching apps if it matters");
    if (!android) {
        for (const char *key : {"cores", "memory_mb", "gpu", "boot", "save_snapshot", "persist"}) {
            if (changes.contains(QLatin1String(key))) {
                fail(request, QStringLiteral("%1 is an Android virtual device's: a simulated Apple device runs as the "
                                             "Mac's own processes, sharing its cores, memory and GPU")
                                  .arg(QLatin1String(key)));
                return request;
            }
        }
        unsupported << QStringLiteral("cores") << QStringLiteral("memory_mb") << QStringLiteral("gpu")
                    << QStringLiteral("boot") << QStringLiteral("save_snapshot");
        result.insert(QStringLiteral("unsupported"), unsupported);
        result.insert(QStringLiteral("notes"), notes);
        answer(request, true, QString(), result);
        return request;
    }
    // The next boot's options, over what was set before.
    QVariantMap options = m_emulators ? m_emulators->bootOptions(device) : QVariantMap();
    bool optionsChanged = false;
    const auto take = [&](const char *key, const QVariant &value) {
        options.insert(QLatin1String(key), value);
        optionsChanged = true;
    };
    if (changes.contains(QStringLiteral("cores"))) {
        const int cores = changes.value(QStringLiteral("cores")).toInt();
        const int most = std::max(1, sysctlNumber("hw.logicalcpu"));
        if (cores < 1 || cores > std::min(16, most)) {
            fail(request, QStringLiteral("cores is from 1 to %1").arg(std::min(16, most)));
            return request;
        }
        take("cores", cores);
    }
    if (changes.contains(QStringLiteral("memory_mb"))) {
        const int memory = changes.value(QStringLiteral("memory_mb")).toInt();
        if (memory < 1024 || memory > 16384) {
            fail(request, QStringLiteral("memory_mb is from 1024 to 16384"));
            return request;
        }
        take("memory_mb", memory);
    }
    if (changes.contains(QStringLiteral("gpu"))) {
        const QString gpu = changes.value(QStringLiteral("gpu")).toString();
        if (!AndroidEmulators::bootArguments({{QStringLiteral("gpu"), gpu}}).contains(gpu)) {
            fail(request, QStringLiteral("gpu is auto, host, swiftshader_indirect, angle_indirect or guest"));
            return request;
        }
        take("gpu", gpu);
    }
    if (changes.contains(QStringLiteral("boot"))) {
        const QString boot = changes.value(QStringLiteral("boot")).toString();
        if (boot != QLatin1String("quick") && boot != QLatin1String("cold")) {
            fail(request, QStringLiteral("boot is quick or cold"));
            return request;
        }
        take("boot", boot);
    }
    if (changes.contains(QStringLiteral("save_snapshot")))
        take("save_snapshot", changes.value(QStringLiteral("save_snapshot")).toBool());
    if (optionsChanged && m_emulators)
        m_emulators->setBootOptions(device, options);
    const QString folder = RunningEmulator::avdFolder(device);
    if (changes.value(QStringLiteral("persist")).toBool()) {
        // This call's own values alone: the file is the person's.
        QVariantMap written;
        for (const char *key : {"cores", "memory_mb", "gpu"}) {
            if (changes.contains(QLatin1String(key)))
                written.insert(QLatin1String(key), options.value(QLatin1String(key)));
        }
        const QString error = persistAvdConfig(folder, written);
        if (!error.isEmpty()) {
            fail(request, error);
            return request;
        }
        notes << QStringLiteral("cores, memory_mb and gpu are written to the AVD's config.ini (the file as it was is "
                                "kept as config.ini.crtplus-backup): every tool's boot of it has them now");
    }
    const QVariantMap config = avdConfig(folder);
    QVariantMap nextBoot = config;
    nextBoot.insert(QStringLiteral("boot"), QStringLiteral("quick"));
    nextBoot.insert(QStringLiteral("save_snapshot"), true);
    for (auto it = options.cbegin(); it != options.cend(); ++it)
        nextBoot.insert(it.key(), it.value());
    nextBoot.insert(QStringLiteral("headless"), true);
    result.insert(QStringLiteral("next_boot"), nextBoot);
    result.insert(QStringLiteral("avd_config"), config);
    const RunningEmulator emulator = RunningEmulator::find(device);
    QStringList needsReboot;
    if (emulator.valid()) {
        const QVariantMap running = runningOptions(emulator, config);
        result.insert(QStringLiteral("running"), running);
        // boot is how it came up: it changes nothing while it runs.
        for (const char *key : {"cores", "memory_mb", "gpu", "save_snapshot"}) {
            if (nextBoot.value(QLatin1String(key)) != running.value(QLatin1String(key)))
                needsReboot << QLatin1String(key);
        }
    }
    result.insert(QStringLiteral("needs_reboot"), needsReboot);
    notes << QStringLiteral("next_boot is what CRT Plus starts the emulator with (an Android pane's boot); an emulator "
                            "another tool starts has that tool's options");
    if (!needsReboot.isEmpty())
        notes << QStringLiteral("The emulator runs with other options: shut it down and boot it (simulator_device "
                                "shut_down, then boot) for them");
    result.insert(QStringLiteral("notes"), notes);
    answer(request, true, QString(), result);
    return request;
}

// ---- apps -------------------------------------------------------------------------------

int DeviceControl::app(const QString &platform, const QString &device, const QString &action, const QVariantMap &args)
{
    const int request = next();
    static const QStringList actions = {QStringLiteral("install"), QStringLiteral("launch"), QStringLiteral("terminate"),
                                        QStringLiteral("clear_data"), QStringLiteral("uninstall"), QStringLiteral("list"),
                                        QStringLiteral("open_url"), QStringLiteral("memory_warning")};
    if (!actions.contains(action)) {
        fail(request, QStringLiteral("action is one of %1").arg(actions.join(QStringLiteral(", "))));
        return request;
    }
    if (platform == QLatin1String("ios")) {
        if (QUuid::fromString(device).isNull())
            fail(request, QStringLiteral("No simulated device has this identifier"));
        else
            iosApp(request, device, action, args);
    } else if (platform == QLatin1String("android")) {
        androidApp(request, device, action, args);
    } else {
        fail(request, QStringLiteral("A platform is ios or android"));
    }
    return request;
}

void DeviceControl::iosApp(int request, const QString &udid, const QString &action, const QVariantMap &args)
{
    QPointer<DeviceControl> self(this);
    const QString bundle = args.value(QStringLiteral("app")).toString();
    if (action != QLatin1String("install") && action != QLatin1String("list") && action != QLatin1String("open_url")
        && !validBundleId(bundle)) {
        fail(request, QStringLiteral("app is the app's bundle identifier, as com.example.App"));
        return;
    }
    const auto simple = [this, self, request](const Command &command, QVariantMap result,
                                              std::function<bool(const Output &)> fine = {}) {
        run(command, [this, self, request, result, fine](const Output &output) {
            if (!self)
                return;
            if (output.ok() || (fine && fine(output)))
                answer(request, true, QString(), result);
            else
                fail(request, failure(output.err, output.out, QStringLiteral("xcrun simctl failed")));
        });
    };
    if (action == QLatin1String("install")) {
        const QString path = args.value(QStringLiteral("path")).toString();
        const QFileInfo info(path);
        if (!info.isAbsolute() || !info.exists()
            || !(path.endsWith(QLatin1String(".app")) || path.endsWith(QLatin1String(".app/"))
                 || path.endsWith(QLatin1String(".ipa")))) {
            fail(request, QStringLiteral("path is the absolute path of an .app folder or an .ipa file that exists"));
            return;
        }
        Command command = simctl(udid, {QStringLiteral("install"), path});
        command.timeoutMs = 300000;
        simple(command, {{QStringLiteral("action"), action}, {QStringLiteral("path"), path}});
        return;
    }
    if (action == QLatin1String("terminate")) {
        // Not running is what was asked for (simctl: "found nothing to
        // terminate").
        simple(simctl(udid, {QStringLiteral("terminate"), bundle}),
               {{QStringLiteral("action"), action}, {QStringLiteral("app"), bundle}},
               [](const Output &output) { return output.err.contains("found nothing to terminate"); });
        return;
    }
    if (action == QLatin1String("uninstall")) {
        simple(simctl(udid, {QStringLiteral("uninstall"), bundle}),
               {{QStringLiteral("action"), action}, {QStringLiteral("app"), bundle}});
        return;
    }
    if (action == QLatin1String("list")) {
        run(simctl(udid, {QStringLiteral("listapps")}), [this, self, request](const Output &output) {
            if (!self)
                return;
            if (!output.ok()) {
                fail(request, failure(output.err, output.out, QStringLiteral("xcrun simctl listapps failed")));
                return;
            }
            answer(request, true, QString(), {{QStringLiteral("action"), QStringLiteral("list")},
                                              {QStringLiteral("apps"), userApps(output.out)}});
        });
        return;
    }
    if (action == QLatin1String("open_url")) {
        const QString url = args.value(QStringLiteral("url")).toString();
        if (!validUrl(url)) {
            fail(request, QStringLiteral("url is an address with its scheme, as https://example.com or myapp://page, "
                                         "without spaces"));
            return;
        }
        run(simctl(udid, {QStringLiteral("openurl"), url}), [this, self, request, action, url](const Output &output) {
            if (!self)
                return;
            if (output.ok())
                answer(request, true, QString(), {{QStringLiteral("action"), action}, {QStringLiteral("url"), url}});
            else if (output.err.contains("LSApplicationWorkspaceErrorDomain"))
                fail(request, QStringLiteral("No app on the device opens this address"));
            else
                fail(request, failure(output.err, output.out, QStringLiteral("xcrun simctl openurl failed")));
        });
        return;
    }
    if (action == QLatin1String("memory_warning")) {
        iosMemoryWarning(request, udid, bundle);
        return;
    }
    if (action == QLatin1String("clear_data")) {
        // Its data, preferences and caches gone, as just installed: the app
        // copied out, uninstalled, and installed again from the copy. Its
        // keychain items stay, as they do on a device.
        run(simctl(udid, {QStringLiteral("get_app_container"), bundle, QStringLiteral("app")}),
            [this, self, request, udid, bundle](const Output &found) {
            if (!self)
                return;
            const QString app = lastLine(found.out, QString());
            if (!found.ok() || !app.endsWith(QLatin1String(".app")) || !QFileInfo(app).isDir()) {
                fail(request, failure(found.err, found.out, QStringLiteral("The app is not installed")));
                return;
            }
            const QString folder = QDir::temp().filePath(QStringLiteral("crtplus-clear-%1")
                                                             .arg(QUuid::createUuid().toString(QUuid::WithoutBraces)));
            const QString copy = QDir(folder).filePath(QFileInfo(app).fileName());
            if (!QDir().mkpath(folder)) {
                fail(request, QStringLiteral("A folder for the app's copy could not be made"));
                return;
            }
            Command ditto;
            ditto.program = QStringLiteral("/usr/bin/ditto");
            ditto.args = QStringList{app, copy};
            Command install = simctl(udid, {QStringLiteral("install"), copy});
            install.timeoutMs = 300000;
            Command terminate = simctl(udid, {QStringLiteral("terminate"), bundle});
            run(terminate, [this, self, request, udid, bundle, folder, ditto, install](const Output &) {
                if (!self)
                    return;
                runAll({ditto, simctl(udid, {QStringLiteral("uninstall"), bundle}), install},
                       [this, self, request, bundle, folder](const QList<Output> &outputs) {
                    QDir(folder).removeRecursively();
                    if (!self)
                        return;
                    const Output &last = outputs.last();
                    if (!last.ok()) {
                        // Uninstalled but not installed again says so: the
                        // app is gone then.
                        const QString why = failure(last.err, last.out, QStringLiteral("xcrun simctl failed"));
                        fail(request, outputs.size() == 3 ? QStringLiteral("The app was uninstalled, but could not be "
                                                                           "installed again: %1").arg(why)
                                                          : why);
                        return;
                    }
                    answer(request, true, QString(), {{QStringLiteral("action"), QStringLiteral("clear_data")},
                                                      {QStringLiteral("app"), bundle}});
                });
            });
        });
        return;
    }
    // launch: its arguments, then a language and a locale as arguments, which
    // the app's defaults take before its own (the argument domain); its
    // environment and time zone through simctl, which hands each
    // SIMCTL_CHILD_<name> to the app as <name>.
    QStringList launch{QStringLiteral("launch")};
    if (args.value(QStringLiteral("relaunch")).toBool())
        launch << QStringLiteral("--terminate-running-process");
    launch << bundle;
    for (const QVariant &argument : args.value(QStringLiteral("arguments")).toList())
        launch << argument.toString();
    const QString language = args.value(QStringLiteral("language")).toString();
    if (!language.isEmpty()) {
        if (!validLanguage(language)) {
            fail(request, QStringLiteral("language is a language tag, as fr or pt-BR"));
            return;
        }
        launch << QStringLiteral("-AppleLanguages") << QStringLiteral("(%1)").arg(language);
    }
    const QString locale = args.value(QStringLiteral("locale")).toString();
    if (!locale.isEmpty()) {
        if (!validLocale(locale)) {
            fail(request, QStringLiteral("locale is a locale, as fr_FR"));
            return;
        }
        launch << QStringLiteral("-AppleLocale") << QString(locale).replace(QLatin1Char('-'), QLatin1Char('_'));
    }
    Command command = simctl(udid, launch);
    QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
    const QVariantMap variables = args.value(QStringLiteral("environment")).toMap();
    for (auto it = variables.cbegin(); it != variables.cend(); ++it) {
        if (!validEnvironmentName(it.key())) {
            fail(request, QStringLiteral("environment names are letters, digits and _, not starting with a digit"));
            return;
        }
        environment.insert(QStringLiteral("SIMCTL_CHILD_") + it.key(), it.value().toString());
    }
    const QString zone = args.value(QStringLiteral("time_zone")).toString();
    if (!zone.isEmpty()) {
        if (!validTimeZone(zone)) {
            fail(request, QStringLiteral("time_zone is an IANA time zone, as Europe/Paris or UTC"));
            return;
        }
        environment.insert(QStringLiteral("SIMCTL_CHILD_TZ"), zone);
    }
    command.environment = environment;
    command.timeoutMs = 60000;
    run(command, [this, self, request, bundle](const Output &output) {
        if (!self)
            return;
        if (!output.ok()) {
            fail(request, failure(output.err, output.out, QStringLiteral("xcrun simctl launch failed")));
            return;
        }
        // "<bundle id>: <pid>".
        QVariantMap result{{QStringLiteral("action"), QStringLiteral("launch")}, {QStringLiteral("app"), bundle}};
        const QString said = lastLine(output.out, QString());
        const int colon = said.lastIndexOf(QLatin1Char(':'));
        bool ok = false;
        const int pid = colon > 0 ? said.mid(colon + 1).trimmed().toInt(&ok) : 0;
        if (ok)
            result.insert(QStringLiteral("pid"), pid);
        answer(request, true, QString(), result);
    });
}

void DeviceControl::iosMemoryWarning(int request, const QString &udid, const QString &bundle)
{
    // devicectl warns a process, by its pid; the device's launchd names each
    // app's as "UIKitApplication:<bundle id>[...", its pid first on the line.
    QPointer<DeviceControl> self(this);
    run(simctl(udid, {QStringLiteral("spawn"), QStringLiteral("launchctl"), QStringLiteral("list")}),
        [this, self, request, udid, bundle](const Output &listed) {
        if (!self)
            return;
        if (!listed.ok()) {
            fail(request, failure(listed.err, listed.out, QStringLiteral("xcrun simctl failed")));
            return;
        }
        const QByteArray label = "UIKitApplication:" + bundle.toUtf8() + '[';
        int pid = 0;
        for (const QByteArray &line : listed.out.split('\n')) {
            const QList<QByteArray> columns = line.split('\t');
            if (columns.size() == 3 && columns[2].startsWith(label))
                pid = columns[0].toInt();   // 0 for "-", one that does not run
        }
        if (pid <= 0) {
            fail(request, QStringLiteral("%1 is not running: launch it first").arg(bundle));
            return;
        }
        run(devicectl(udid, {QStringLiteral("process"), QStringLiteral("sendMemoryWarning"), QStringLiteral("--pid"),
                             QString::number(pid)}), [this, self, request, bundle, pid](const Output &output) {
            if (!self)
                return;
            QString error;
            devicectlResult(output, error);
            if (error.isEmpty())
                answer(request, true, QString(), {{QStringLiteral("action"), QStringLiteral("memory_warning")},
                                                  {QStringLiteral("app"), bundle}, {QStringLiteral("pid"), pid}});
            else
                fail(request, error);
        });
    });
}

void DeviceControl::androidApp(int request, const QString &avd, const QString &action, const QVariantMap &args)
{
    if (action == QLatin1String("open_url") || action == QLatin1String("memory_warning")) {
        fail(request, QStringLiteral("%1 is for a simulated Apple device; for an Android one, use the SDK's adb").arg(action));
        return;
    }
    QString serial;
    if (!androidTarget(request, avd, serial))
        return;
    QPointer<DeviceControl> self(this);
    const QString package = args.value(QStringLiteral("app")).toString();
    if (action != QLatin1String("install") && action != QLatin1String("list") && !validPackage(package)) {
        fail(request, QStringLiteral("app is the app's package, as com.example.app"));
        return;
    }
    QVariantMap result{{QStringLiteral("action"), action}};
    if (!package.isEmpty())
        result.insert(QStringLiteral("app"), package);
    // adb install and pm say "Success" when they did it, "Failure [...]"
    // (pm clear: "Failed") when not, and may exit 0 either way (INFERRED
    // from older adb's habits), so their words decide too.
    const auto succeeded = [](const Output &output) {
        for (const char *word : {"Failure", "Failed"}) {
            if (output.out.contains(word) || output.err.contains(word))
                return false;
        }
        return output.ok();
    };
    if (action == QLatin1String("install")) {
        const QString path = args.value(QStringLiteral("path")).toString();
        const QFileInfo info(path);
        if (!info.isAbsolute() || !info.isFile() || !path.endsWith(QLatin1String(".apk"))) {
            fail(request, QStringLiteral("path is the absolute path of an .apk file that exists"));
            return;
        }
        QStringList install{QStringLiteral("install"), QStringLiteral("-r")};
        if (args.value(QStringLiteral("grant_permissions")).toBool())
            install << QStringLiteral("-g");
        Command command = adb(serial, install << path);
        command.timeoutMs = 300000;
        result.insert(QStringLiteral("path"), path);
        run(command, [this, self, request, result, succeeded](const Output &output) {
            if (!self)
                return;
            if (succeeded(output))
                answer(request, true, QString(), result);
            else
                fail(request, failure(output.err, output.out, QStringLiteral("adb install failed")));
        });
        return;
    }
    QString script;
    if (action == QLatin1String("terminate")) {
        script = QStringLiteral("am force-stop ") + package;
    } else if (action == QLatin1String("clear_data")) {
        script = QStringLiteral("pm clear ") + package;
    } else if (action == QLatin1String("uninstall")) {
        script = QStringLiteral("pm uninstall ") + package;
    } else if (action == QLatin1String("list")) {
        script = QStringLiteral("pm list packages -3");
    } else {
        // launch: the app's launcher activity, started and waited for (am
        // start -W says how long it took); relaunch stops it first. Its own
        // locales first, which Android 13 and later keep per app.
        for (const char *key : {"arguments", "environment", "time_zone"}) {
            if (args.contains(QLatin1String(key))) {
                fail(request, QLatin1String(key) == QLatin1String("time_zone")
                                  ? QStringLiteral("An Android app has the system's time zone: set it with "
                                                   "simulator_settings time_zone")
                                  : QStringLiteral("%1 is for a simulated Apple device's app").arg(QLatin1String(key)));
                return;
            }
        }
        QStringList lines;
        QString tag = args.value(QStringLiteral("locale")).toString();
        if (tag.isEmpty())
            tag = args.value(QStringLiteral("language")).toString();
        if (!tag.isEmpty()) {
            tag.replace(QLatin1Char('_'), QLatin1Char('-'));
            if (!validLocale(tag)) {
                fail(request, QStringLiteral("language is a language tag, as fr or pt-BR; locale a locale, as fr_FR"));
                return;
            }
            lines << QStringLiteral("cmd locale set-app-locales %1 --locales %2 || echo fail=locale").arg(package, tag);
        }
        lines << QStringLiteral("c=$(cmd package resolve-activity --brief -a android.intent.action.MAIN -c "
                                "android.intent.category.LAUNCHER %1 | tail -n 1)").arg(package)
              << QStringLiteral("echo component=$c")
              << QStringLiteral("case $c in */*) am start -W %1-n $c;; *) echo fail=no_launcher;; esac")
                     .arg(args.value(QStringLiteral("relaunch")).toBool() ? QStringLiteral("-S ") : QString());
        script = lines.join(QStringLiteral("; "));
    }
    Command command = adbShell(serial, script);
    command.timeoutMs = 60000;
    run(command, [this, self, request, action, result, succeeded, package](const Output &output) {
        if (!self)
            return;
        QVariantMap answered = result;
        if (action == QLatin1String("list")) {
            if (!output.ok()) {
                fail(request, failure(output.err, output.out, QStringLiteral("adb failed")));
                return;
            }
            QVariantList apps;
            for (const QString &line : QString::fromUtf8(output.out).split(QLatin1Char('\n'))) {
                if (line.startsWith(QLatin1String("package:")))
                    apps.append(QVariantMap{{QStringLiteral("app"), line.mid(8).trimmed()}});
            }
            answered.insert(QStringLiteral("apps"), apps);
            answer(request, true, QString(), answered);
            return;
        }
        if (action == QLatin1String("launch")) {
            const QHash<QString, QString> said = keyValues(output.out);
            if (output.out.contains("fail=no_launcher")) {
                fail(request, QStringLiteral("%1 has no launcher activity, or is not installed").arg(package));
                return;
            }
            if (output.out.contains("fail=locale")) {
                fail(request, QStringLiteral("The app's language could not be set (it needs Android 13 or later)"));
                return;
            }
            // am start -W: "Status: ok", "TotalTime: <ms>"; an error line
            // otherwise ("Error: ...").
            const QString text = QString::fromUtf8(output.out);
            const QRegularExpressionMatch status = QRegularExpression(QStringLiteral("Status: (\\w+)")).match(text);
            const QRegularExpressionMatch total = QRegularExpression(QStringLiteral("TotalTime: (\\d+)")).match(text);
            if (!output.ok() || text.contains(QLatin1String("Error:"))
                || (status.hasMatch() && status.captured(1) != QLatin1String("ok"))) {
                fail(request, failure(output.err, output.out, QStringLiteral("am start failed")));
                return;
            }
            answered.insert(QStringLiteral("component"), said.value(QStringLiteral("component")));
            if (total.hasMatch())
                answered.insert(QStringLiteral("launch_ms"), total.captured(1).toInt());
            answer(request, true, QString(), answered);
            return;
        }
        if (succeeded(output))
            answer(request, true, QString(), answered);
        else
            fail(request, failure(output.err, output.out, QStringLiteral("adb failed")));
    });
}

// ---- what a device's pane has no button for ------------------------------------------------

int DeviceControl::act(const QString &platform, const QString &device, const QString &action, const QVariantMap &args)
{
    const int request = next();
    if (platform != QLatin1String("ios")) {
        fail(request, QStringLiteral("%1 is for a simulated Apple device").arg(action));
        return request;
    }
    if (QUuid::fromString(device).isNull()) {
        fail(request, QStringLiteral("No simulated device has this identifier"));
        return request;
    }
    if (action == QLatin1String("biometric_match") || action == QLatin1String("biometric_no_match"))
        iosBiometric(request, device, action);
    else if (action == QLatin1String("set_location") || action == QLatin1String("clear_location"))
        iosLocation(request, device, action, args);
    else if (action == QLatin1String("set_clipboard") || action == QLatin1String("read_clipboard"))
        iosClipboard(request, device, action, args);
    else if (action == QLatin1String("start_recording"))
        startRecording(request, device, args.value(QStringLiteral("seconds"), MaxRecordingSeconds).toInt());
    else if (action == QLatin1String("stop_recording"))
        stopRecording(request, device);
    else
        fail(request, QStringLiteral("The device cannot do that"));
    return request;
}

void DeviceControl::iosBiometric(int request, const QString &udid, const QString &action)
{
    // Whether any is enrolled first: devicectl says it did it either way.
    QPointer<DeviceControl> self(this);
    run(devicectl(udid, {QStringLiteral("settings"), QStringLiteral("biometrics")}),
        [this, self, request, udid, action](const Output &asked) {
        if (!self)
            return;
        QString error;
        QStringList enrolled;
        const QVariantMap state = devicectlResult(asked, error);
        for (const QVariant &one : state.value(QStringLiteral("biometrics")).toList()) {
            if (one.toMap().value(QStringLiteral("enabled")).toBool())
                enrolled << one.toMap().value(QStringLiteral("type")).toString();
        }
        if (error.isEmpty() && enrolled.isEmpty())
            error = QStringLiteral("The device has no Face ID or Touch ID enrolled: simulator_settings biometrics true "
                                   "enrols it");
        if (!error.isEmpty()) {
            fail(request, error);
            return;
        }
        run(devicectl(udid, {QStringLiteral("simulate"), QStringLiteral("biometrics"),
                             action == QLatin1String("biometric_match") ? QStringLiteral("--success")
                                                                        : QStringLiteral("--failure")}),
            [this, self, request, action, enrolled](const Output &output) {
            if (!self)
                return;
            QString error;
            devicectlResult(output, error);
            if (error.isEmpty())
                answer(request, true, QString(), {{QStringLiteral("action"), action},
                                                  {QStringLiteral("biometrics"), enrolled}});
            else
                fail(request, error);
        });
    });
}

void DeviceControl::iosLocation(int request, const QString &udid, const QString &action, const QVariantMap &args)
{
    QStringList location{QStringLiteral("location")};
    QVariantMap result{{QStringLiteral("action"), action}};
    const QString scenario = args.value(QStringLiteral("scenario")).toString();
    if (action == QLatin1String("clear_location")) {
        location << QStringLiteral("clear");
    } else if (args.contains(QStringLiteral("waypoints"))) {
        const QVariantList waypoints = args.value(QStringLiteral("waypoints")).toList();
        QStringList places;
        for (const QVariant &waypoint : waypoints)
            places << coordinates(waypoint.toMap());
        const double speed = args.value(QStringLiteral("speed"), 20).toDouble();
        if (places.size() < 2 || places.size() > 100 || places.contains(QString()) || !(speed >= 0.1 && speed <= 1000)) {
            fail(request, QStringLiteral("waypoints are 2 to 100 places, each a latitude from -90 to 90 and a longitude "
                                         "from -180 to 180, and speed 0.1 to 1000 metres a second"));
            return;
        }
        // "--": a place south of the equator starts with a "-".
        location << QStringLiteral("start") << QStringLiteral("--speed=") + decimal(speed) << QStringLiteral("--") << places;
        result.insert(QStringLiteral("waypoints"), int(places.size()));
        result.insert(QStringLiteral("speed"), speed);
    } else if (!scenario.isEmpty()) {
        if (!validScenario(scenario)) {
            fail(request, QStringLiteral("scenario is a scenario's name, as City Run"));
            return;
        }
        location << QStringLiteral("run") << scenario;
        result.insert(QStringLiteral("scenario"), scenario);
    } else {
        const QString place = coordinates(args);
        if (place.isEmpty()) {
            fail(request, QStringLiteral("latitude is from -90 to 90 and longitude from -180 to 180"));
            return;
        }
        location << QStringLiteral("set") << place;
        result.insert(QStringLiteral("latitude"), args.value(QStringLiteral("latitude")));
        result.insert(QStringLiteral("longitude"), args.value(QStringLiteral("longitude")));
    }
    QPointer<DeviceControl> self(this);
    run(simctl(udid, location), [this, self, request, result](const Output &output) {
        if (!self)
            return;
        if (output.ok())
            answer(request, true, QString(), result);
        else
            fail(request, failure(output.err, output.out, QStringLiteral("xcrun simctl location failed")));
    });
}

void DeviceControl::iosClipboard(int request, const QString &udid, const QString &action, const QVariantMap &args)
{
    QPointer<DeviceControl> self(this);
    if (action == QLatin1String("read_clipboard")) {
        // simctl's, as devicectl says that the clipboard holds no text on the
        // same output, and as happily, as it gives the text.
        run(simctl(udid, {QStringLiteral("pbpaste")}), [this, self, request, action](const Output &output) {
            if (!self)
                return;
            if (!output.ok()) {
                fail(request, failure(output.err, output.out, QStringLiteral("xcrun simctl pbpaste failed")));
                return;
            }
            const QString text = QString::fromUtf8(output.out);
            QVariantMap result{{QStringLiteral("action"), action},
                               {QStringLiteral("text"), text.left(MaxClipboardCharacters)}};
            if (text.size() > MaxClipboardCharacters)
                result.insert(QStringLiteral("truncated"), true);
            answer(request, true, QString(), result);
        });
        return;
    }
    const QString text = args.value(QStringLiteral("text")).toString();
    if (text.size() > MaxClipboardCharacters) {
        fail(request, QStringLiteral("text is up to %1 characters").arg(MaxClipboardCharacters));
        return;
    }
    // devicectl's: simctl's pbcopy says it did it and leaves the clipboard
    // as it was (measured, Xcode 27.3 with iOS 27.0). On its standard input,
    // where no other process sees it as it would an argument.
    Command copy = devicectl(udid, {QStringLiteral("pasteboard"), QStringLiteral("copy")});
    copy.input = text.toUtf8();
    run(copy, [this, self, request, action](const Output &output) {
        if (!self)
            return;
        QString error;
        devicectlResult(output, error);
        if (error.isEmpty())
            answer(request, true, QString(), {{QStringLiteral("action"), action}});
        else
            fail(request, error);
    });
}

void DeviceControl::startRecording(int request, const QString &udid, int seconds)
{
    const std::shared_ptr<Recording> before = m_recordings.value(udid);
    if (before && before->process) {
        fail(request, QStringLiteral("The device's screen is being recorded already: stop_recording ends that"));
        return;
    }
    if (seconds < 1 || seconds > MaxRecordingSeconds) {
        fail(request, QStringLiteral("seconds is from 1 to %1").arg(MaxRecordingSeconds));
        return;
    }
    // Beside the panes' screenshots (SimulatorView::saveScreenshot), in the
    // user's temp folder, which macOS empties of old files by itself.
    const QString folder = QDir::temp().filePath(QStringLiteral("CRTPlus"));
    if (!QDir().mkpath(folder)) {
        fail(request, QStringLiteral("A folder for the recording could not be made"));
        return;
    }
    auto recording = std::make_shared<Recording>();
    recording->path = QDir(folder).filePath(
        QStringLiteral("simulator-%1-%2.mp4")
            .arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss-zzz")),
                 QUuid::createUuid().toString(QUuid::Id128).left(8)));
    // Not run()'s: it answers once the recording has started, and records on
    // meanwhile. --duration ends it even should this app be gone.
    const Command command = devicectl(udid, {QStringLiteral("capture"), QStringLiteral("screenrecording"),
                                             QStringLiteral("--destination"), recording->path,
                                             QStringLiteral("--duration"), QString::number(seconds)});
    auto *process = new QProcess(this);
    process->setStandardInputFile(QProcess::nullDevice());
    recording->process = process;
    m_recordings.insert(udid, recording);
    // Whether the request has its answer: the recording goes on after it.
    auto answered = std::make_shared<bool>(false);
    connect(process, &QProcess::readyReadStandardError, this, [this, process, recording, answered, request, seconds] {
        recording->output.err += process->readAllStandardError();
        if (*answered || !recording->output.err.contains("Recording started"))
            return;
        *answered = true;
        answer(request, true, QString(), {{QStringLiteral("action"), QStringLiteral("start_recording")},
                                          {QStringLiteral("seconds"), seconds}});
    });
    const auto ended = [this, process, recording, answered, request, udid](int code) {
        recording->output.code = code;
        recording->output.out = process->readAllStandardOutput();
        recording->output.err += process->readAllStandardError();
        recording->process = nullptr;
        process->deleteLater();
        if (!*answered) {
            *answered = true;
            m_recordings.remove(udid);
            QString error;
            devicectlResult(recording->output, error);
            if (error.isEmpty() || recording->waiting != 0)
                error = QStringLiteral("The recording ended before it started");
            fail(request, error);
        }
        if (recording->waiting != 0)
            stopRecording(recording->waiting, udid);
    };
    connect(process, &QProcess::finished, this, [ended](int code, QProcess::ExitStatus exit) {
        ended(exit == QProcess::NormalExit ? code : -1);
    });
    connect(process, &QProcess::errorOccurred, this, [ended](QProcess::ProcessError error) {
        // A program that never started has no finished() to come.
        if (error == QProcess::FailedToStart)
            ended(-1);
    });
    QTimer::singleShot(RecordingStartMs, process, [process, answered] {
        if (!*answered)
            process->kill();
    });
    process->start(command.program, command.args);
}

void DeviceControl::stopRecording(int request, const QString &udid)
{
    const std::shared_ptr<Recording> recording = m_recordings.value(udid);
    if (!recording) {
        fail(request, QStringLiteral("No recording of this device's screen was started: start_recording starts one"));
        return;
    }
    if (recording->process) {
        if (recording->waiting != 0) {
            fail(request, QStringLiteral("The recording is being ended already"));
            return;
        }
        // Ctrl+C: devicectl then writes what it has recorded and ends
        // (measured: within 50 ms). One that does not is ended without.
        recording->waiting = request;
        ::kill(pid_t(recording->process->processId()), SIGINT);
        QTimer::singleShot(RecordingSaveMs, recording->process, [process = recording->process] { process->kill(); });
        return;
    }
    m_recordings.remove(udid);
    QString error;
    const QVariantMap said = devicectlResult(recording->output, error);
    if (error.isEmpty() && !QFileInfo(recording->path).isFile())
        error = QStringLiteral("devicectl saved no file");
    if (!error.isEmpty()) {
        fail(request, QStringLiteral("The recording failed: %1").arg(error));
        return;
    }
    answer(request, true, QString(),
           {{QStringLiteral("action"), QStringLiteral("stop_recording")}, {QStringLiteral("path"), recording->path},
            {QStringLiteral("seconds"), std::round(said.value(QStringLiteral("duration")).toDouble() * 10) / 10}});
}

// ---- load -------------------------------------------------------------------------------

int DeviceControl::load(const QVariantList &devices, int sampleMs)
{
    const int request = next();
    sampleMs = std::clamp(sampleMs, 100, 3000);
    struct Sampled
    {
        QString key;
        QList<pid_t> pids;
        QHash<pid_t, qint64> before;
    };
    auto sampled = std::make_shared<QList<Sampled>>();
    for (const QVariant &entry : devices) {
        const QVariantMap device = entry.toMap();
        Sampled one;
        one.key = device.value(QStringLiteral("key")).toString();
        const QString platform = device.value(QStringLiteral("platform")).toString();
        const QString name = device.value(QStringLiteral("device")).toString();
        if (platform == QLatin1String("android") || !QUuid::fromString(name).isNull())
            one.pids = processesOf(platform, name);
        one.before = cpuTimes(one.pids);
        sampled->append(one);
    }
    auto clock = std::make_shared<QElapsedTimer>();
    clock->start();
    QPointer<DeviceControl> self(this);
    QTimer::singleShot(sampleMs, this, [this, self, request, sampled, clock] {
        if (!self)
            return;
        const double elapsedNs = double(clock->nsecsElapsed());
        QVariantList out;
        for (const Sampled &one : std::as_const(*sampled)) {
            const QHash<pid_t, qint64> after = cpuTimes(one.pids);
            qint64 used = 0;
            for (auto it = after.cbegin(); it != after.cend(); ++it) {
                if (one.before.contains(it.key()))
                    used += std::max<qint64>(0, it.value() - one.before.value(it.key()));
            }
            QVariantMap entry{{QStringLiteral("key"), one.key},
                              {QStringLiteral("processes"), int(one.pids.size())},
                              {QStringLiteral("priority"), priorityOf(one.pids)}};
            // Percent of one core, as top and Activity Monitor count it: a
            // device busy on two cores is 200.
            entry.insert(QStringLiteral("cpu_percent"),
                         one.pids.isEmpty() ? QVariant() : QVariant(std::round(used / elapsedNs * 1000) / 10));
            out.append(entry);
        }
        double averages[3] = {0, 0, 0};
        const int got = getloadavg(averages, 3);
        const int logical = sysctlNumber("hw.logicalcpu");
        QVariantMap result{
            {QStringLiteral("load_average"), got == 3 ? QVariantList{std::round(averages[0] * 100) / 100,
                                                                     std::round(averages[1] * 100) / 100,
                                                                     std::round(averages[2] * 100) / 100}
                                                      : QVariantList()},
            // The performance and efficiency cores (perflevel0 and 1 on Apple
            // silicon); 0 where the Mac does not say.
            {QStringLiteral("cores"), QVariantMap{{QStringLiteral("logical"), logical},
                                                  {QStringLiteral("performance"), sysctlNumber("hw.perflevel0.logicalcpu")},
                                                  {QStringLiteral("efficiency"), sysctlNumber("hw.perflevel1.logicalcpu")}}},
            // Busy: more threads waiting to run than 80% of the cores take.
            {QStringLiteral("busy"), got == 3 && logical > 0 && averages[0] > 0.8 * logical},
            {QStringLiteral("devices"), out},
            {QStringLiteral("sample_ms"), int(clock->elapsed())}};
        answer(request, true, QString(), result);
    });
    return request;
}
