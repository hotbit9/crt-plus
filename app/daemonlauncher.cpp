/*******************************************************************************
* Copyright (c) 2026 "Alex Fabri"
* https://crtplus.fromhelloworld.com
* https://github.com/hotbit9/crt-plus
*
* This file is part of CRT Plus.
*
* CRT Plus is free software: you can redistribute it and/or modify
* it under the terms of the GNU General Public License as published by
* the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
* GNU General Public License for more details.
*
* You should have received a copy of the GNU General Public License
* along with this program.  If not, see <http://www.gnu.org/licenses/>.
*******************************************************************************/
#include "daemonlauncher.h"
#include "diagnostic_file.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QLocalSocket>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QSaveFile>
#include <QStringConverter>
#include <QThread>
#include <QTextStream>
#include <QtDebug>

#include <optional>
#include <unistd.h>
#include <signal.h>

// Tests build this file with these two pointing at a fake launchctl and a
// scratch folder; the app uses the defaults.
#ifndef CRT_PLUS_LAUNCHCTL
#define CRT_PLUS_LAUNCHCTL "/bin/launchctl"
#endif
#ifndef CRT_PLUS_TMP_ROOT
#define CRT_PLUS_TMP_ROOT "/tmp"
#endif

namespace {

QString launchdSocketDir()
{
    // Keep the daemon control socket under the Unix-domain sun_path limit.
    // App-launched TMPDIR values under /var/folders/... can be long enough
    // for QLocalSocket to reject the name on macOS.
    return QDir(QStringLiteral(CRT_PLUS_TMP_ROOT)).filePath(
        QStringLiteral("crt-plus-%1").arg(getuid()));
}

// Whether the daemon's socket folder is this user's; made when it is missing.
// Another account can make it first, as /tmp is open to all: the pid and the
// socket in it are then not our daemon's, and one started now would refuse the
// folder and exit, for launchd to start it over and over.
bool socketDirIsOurs()
{
    const int dir = diagnostic::open_directory(launchdSocketDir().toStdString());
    if (dir < 0) {
        qWarning().noquote() << "DaemonLauncher:" << launchdSocketDir()
                             << "is not a folder of this user; leaving the session daemon alone";
        return false;
    }
    close(dir);
    return true;
}

QString launchdDomain()
{
    return QStringLiteral("gui/%1").arg(getuid());
}

// Per-install suffix derived from the app bundle's absolute path so that a
// copy in /Applications and another in ~/Applications can coexist without
// the launchd "Label already exists" / wrong-instance-takeover collision.
// The hash also incorporates the daemon binary path (which lives next to the
// app binary inside the bundle) so a relocated app produces a fresh label.
QString launchdInstallSuffix()
{
    static const QString cached = []() {
        QByteArray seed;
        const QString appPath = QCoreApplication::applicationFilePath();
        seed.append(appPath.toUtf8());
        const QString daemonPath = QCoreApplication::applicationDirPath()
                                       + QStringLiteral("/crt-sessiond");
        seed.append('\n');
        seed.append(daemonPath.toUtf8());

        const QByteArray digest = QCryptographicHash::hash(seed, QCryptographicHash::Sha1);
        // Use 6 hex chars (24 bits) — collision probability between two
        // installs on one Mac is vanishingly small but keeps the label short.
        return QString::fromLatin1(digest.toHex().left(6));
    }();
    return cached;
}

QString launchdLabel()
{
    // Format: application.jp.bitsbytes.crt-plus.<uid>.<install-hash>
    // The install-hash differentiates parallel installs (e.g. /Applications
    // vs ~/Applications) so each can register its own launchd service.
    return QStringLiteral("application.jp.bitsbytes.crt-plus.%1.%2")
        .arg(static_cast<unsigned>(getuid()), 5, 10, QLatin1Char('0'))
        .arg(launchdInstallSuffix());
}

QString launchdServiceTarget()
{
    return launchdDomain() + "/" + launchdLabel();
}

// The job's plist and the record of what this app last applied to it, named
// after the label so that two installs keep apart. Not in /tmp: macOS deletes a
// file there about four days after it was last written; reading it does not count.
QString launchdStateDir()
{
    return QDir::homePath() + QStringLiteral("/Library/Application Support/CRT Plus/launchd");
}

QString launchdPlistPath()
{
    return QDir(launchdStateDir()).filePath(launchdLabel() + QStringLiteral(".plist"));
}

QString launchdAppliedRecordPath()
{
    return QDir(launchdStateDir()).filePath(launchdLabel() + QStringLiteral(".applied.json"));
}

QString xmlEscaped(const QString &value)
{
    return value.toHtmlEscaped();
}

struct LaunchctlResult {
    bool exited = false;   // ran, and exited by itself within the time allowed
    int exitCode = -1;
    QString out;
    QString err;
};

LaunchctlResult launchctl(const QStringList &args, int timeoutMs = 5000)
{
    LaunchctlResult result;
    QProcess process;
    process.start(QStringLiteral(CRT_PLUS_LAUNCHCTL), args);
    if (!process.waitForStarted(3000)) {
        qWarning() << "DaemonLauncher: failed to start launchctl" << args;
        return result;
    }
    if (!process.waitForFinished(timeoutMs)) {
        qWarning() << "DaemonLauncher: launchctl timed out" << args;
        process.kill();
        process.waitForFinished(1000);
        return result;
    }
    result.exited = process.exitStatus() == QProcess::NormalExit;
    result.exitCode = process.exitCode();
    result.out = QString::fromUtf8(process.readAllStandardOutput());
    result.err = QString::fromUtf8(process.readAllStandardError()).trimmed();
    return result;
}

bool runLaunchctl(const QStringList &args, QString *stderrOut = nullptr)
{
    const LaunchctlResult result = launchctl(args);
    if (stderrOut)
        *stderrOut = result.err;
    if (!result.exited)
        return false;
    if (result.exitCode != 0) {
        qWarning() << "DaemonLauncher: launchctl" << args
                   << "failed with exit code" << result.exitCode << result.err;
        return false;
    }
    return true;
}

enum class JobPresence { Loaded, NotLoaded, Unknown };

struct LaunchdJobPrint {
    JobPresence presence = JobPresence::Unknown;
    QString text;
};

// `launchctl print` of a job. launchctl exits 113 for a job that is not loaded
// ("Could not find service", measured on macOS 26). Any other failure, or no
// answer within 3 s, leaves it unknown whether the job is loaded, and a job not
// known to be loaded is never booted out.
LaunchdJobPrint printLaunchdJob(const QString &target)
{
    const LaunchctlResult result = launchctl({QStringLiteral("print"), target}, 3000);
    LaunchdJobPrint print;
    if (result.exited && result.exitCode == 0) {
        print.presence = JobPresence::Loaded;
        print.text = result.out;
    } else if (result.exited && result.exitCode == 113) {
        print.presence = JobPresence::NotLoaded;
    }
    return print;
}

// The parts of the daemon's launchd job this launcher sets. A part is unset
// when launchctl did not show it in a form read here.
struct LaunchdJobState {
    std::optional<QStringList> arguments;   // ProgramArguments, the daemon's own path first
    std::optional<QString> stdoutPath;      // StandardOutPath
    std::optional<QString> spawnType;       // ProcessType, as launchd names it: "interactive"

    bool operator==(const LaunchdJobState &other) const
    {
        return arguments == other.arguments && stdoutPath == other.stdoutPath
            && spawnType == other.spawnType;
    }
};

LaunchdJobState wantedJobState(const QString &daemonPath, const QStringList &extraArgs)
{
    LaunchdJobState state;
    state.arguments = QStringList{daemonPath, QStringLiteral("--foreground")} + extraArgs;
    state.stdoutPath = QString::fromStdString(diagnostic::path("crt-sessiond.stdout.log"));
    // The plist's ProcessType Interactive, which launchctl shows as "interactive (4)".
    state.spawnType = QStringLiteral("interactive");
    return state;
}

// Reads the job's state from `launchctl print`. Apple documents that output as
// not an API, so only what reads exactly as measured on macOS 26 counts, and
// anything else leaves its part unset; an unset part never reloads the job.
//     arguments = {                     one tab: a property of the job
//             /Applications/.../crt-sessiond   two tabs: one argument, verbatim
//             --foreground
//     }
//     stdout path = /tmp/crt-plus-501/crt-sessiond.stdout.log
//     spawn type = interactive (4)
LaunchdJobState parseLaunchctlPrint(const QString &text)
{
    const QString argumentsOpen = QStringLiteral("\targuments = {");
    const QString blockClose = QStringLiteral("\t}");
    const QString stdoutKey = QStringLiteral("\tstdout path = ");
    const QString spawnKey = QStringLiteral("\tspawn type = ");

    LaunchdJobState state;
    int argumentBlocks = 0;
    int stdoutLines = 0;
    int spawnLines = 0;
    const QStringList lines = text.split(QLatin1Char('\n'));
    for (int i = 0; i < lines.size(); ++i) {
        const QString &line = lines.at(i);
        if (line == argumentsOpen) {
            ++argumentBlocks;
            QStringList args;
            bool readable = true;
            int j = i + 1;
            for (; j < lines.size() && lines.at(j) != blockClose; ++j) {
                if (lines.at(j).startsWith(QStringLiteral("\t\t")))
                    args << lines.at(j).mid(2);
                else
                    readable = false;   // an argument with a line break in it
            }
            if (readable && j < lines.size() && !args.isEmpty())
                state.arguments = args;
            i = j;
        } else if (line.startsWith(stdoutKey)) {
            ++stdoutLines;
            const QString path = line.mid(stdoutKey.size());
            if (path.startsWith(QLatin1Char('/')))
                state.stdoutPath = path;
        } else if (line.startsWith(spawnKey)) {
            ++spawnLines;
            // "interactive (4)": launchd's name for the type, then its number.
            const QString value = line.mid(spawnKey.size());
            const int number = value.indexOf(QStringLiteral(" ("));
            if (number > 0 && value.endsWith(QLatin1Char(')')))
                state.spawnType = value.left(number);
        }
    }
    if (argumentBlocks != 1)
        state.arguments.reset();
    if (stdoutLines != 1)
        state.stdoutPath.reset();
    if (spawnLines != 1)
        state.spawnType.reset();
    return state;
}

// Whether two spellings name one file: /tmp is a symlink to /private/tmp, and
// launchctl shows some paths one way and some the other. Only the folder needs
// to exist.
bool samePath(const QString &a, const QString &b)
{
    if (a == b)
        return true;
    const QFileInfo infoA(a);
    const QFileInfo infoB(b);
    if (infoA.fileName() != infoB.fileName())
        return false;
    const QString folder = QFileInfo(infoA.path()).canonicalFilePath();
    return !folder.isEmpty() && folder == QFileInfo(infoB.path()).canonicalFilePath();
}

QString quoted(const QStringList &list)
{
    QStringList out;
    for (const QString &item : list)
        out << QLatin1Char('"') + item + QLatin1Char('"');
    return out.join(QLatin1Char(' '));
}

bool hasLineBreak(const QStringList &list)
{
    for (const QString &item : list) {
        if (item.contains(QLatin1Char('\n')))
            return true;
    }
    return false;
}

// What differs between the job launchd holds and the one this app starts, one
// "part launchd's -> this app's" entry each. A part launchctl did not show, or
// cannot show on one line, is not compared: only a difference launchd itself
// reports may cost the daemon its sessions.
QStringList jobDifferences(const LaunchdJobState &shown, const LaunchdJobState &wanted)
{
    QStringList differences;
    if (shown.arguments && wanted.arguments && !hasLineBreak(*wanted.arguments)) {
        const QStringList &have = *shown.arguments;
        const QStringList &want = *wanted.arguments;
        const bool same = have.size() == want.size() && !want.isEmpty()
            && samePath(have.first(), want.first()) && have.mid(1) == want.mid(1);
        if (!same)
            differences << QStringLiteral("arguments %1 -> %2").arg(quoted(have), quoted(want));
    }
    if (shown.stdoutPath && wanted.stdoutPath && !wanted.stdoutPath->contains(QLatin1Char('\n'))
        && !samePath(*shown.stdoutPath, *wanted.stdoutPath)) {
        differences << QStringLiteral("stdout path \"%1\" -> \"%2\"")
                           .arg(*shown.stdoutPath, *wanted.stdoutPath);
    }
    if (shown.spawnType && wanted.spawnType && *shown.spawnType != *wanted.spawnType)
        differences << QStringLiteral("spawn type %1 -> %2").arg(*shown.spawnType, *wanted.spawnType);
    return differences;
}

void warnAboutUnreadParts(const LaunchdJobState &shown)
{
    QStringList unread;
    if (!shown.arguments)
        unread << QStringLiteral("arguments");
    if (!shown.stdoutPath)
        unread << QStringLiteral("stdout path");
    if (!shown.spawnType)
        unread << QStringLiteral("spawn type");
    if (!unread.isEmpty()) {
        qWarning().noquote() << "DaemonLauncher: launchctl print did not show the"
                             << unread.join(QStringLiteral(", ")) << "of" << launchdLabel()
                             << "in a form read here; not compared";
    }
}

QJsonObject toJson(const LaunchdJobState &state)
{
    QJsonObject object;
    if (state.arguments)
        object.insert(QStringLiteral("arguments"), QJsonArray::fromStringList(*state.arguments));
    if (state.stdoutPath)
        object.insert(QStringLiteral("stdoutPath"), *state.stdoutPath);
    if (state.spawnType)
        object.insert(QStringLiteral("spawnType"), *state.spawnType);
    return object;
}

LaunchdJobState fromJson(const QJsonObject &object)
{
    LaunchdJobState state;
    const QJsonValue arguments = object.value(QStringLiteral("arguments"));
    if (arguments.isArray()) {
        QStringList list;
        bool allStrings = true;
        for (const QJsonValue &value : arguments.toArray()) {
            allStrings = allStrings && value.isString();
            list << value.toString();
        }
        if (allStrings)
            state.arguments = list;
    }
    const QJsonValue stdoutPath = object.value(QStringLiteral("stdoutPath"));
    if (stdoutPath.isString())
        state.stdoutPath = stdoutPath.toString();
    const QJsonValue spawnType = object.value(QStringLiteral("spawnType"));
    if (spawnType.isString())
        state.spawnType = spawnType.toString();
    return state;
}

// What this app last applied to the job, and how launchctl showed the job then.
// It never decides on its own that the job changed: a missing, stale or broken
// record only means there is nothing to set against launchd's own answer.
struct AppliedRecord {
    LaunchdJobState wanted;
    LaunchdJobState shown;
};

std::optional<AppliedRecord> readAppliedRecord()
{
    QFile file(launchdAppliedRecordPath());
    if (!file.open(QIODevice::ReadOnly))
        return std::nullopt;
    const QJsonObject root = QJsonDocument::fromJson(file.readAll()).object();
    const QJsonValue wanted = root.value(QStringLiteral("wanted"));
    const QJsonValue shown = root.value(QStringLiteral("launchd"));
    if (!wanted.isObject() || !shown.isObject())
        return std::nullopt;
    return AppliedRecord{fromJson(wanted.toObject()), fromJson(shown.toObject())};
}

// Atomic (QSaveFile): a crash mid-write leaves the previous record whole. A
// record that already says the same is left alone.
void writeAppliedRecord(const LaunchdJobState &wanted, const LaunchdJobState &shown)
{
    const QByteArray data = QJsonDocument(QJsonObject{
        {QStringLiteral("wanted"), toJson(wanted)},
        {QStringLiteral("launchd"), toJson(shown)},
    }).toJson();
    const QString path = launchdAppliedRecordPath();
    {
        QFile existing(path);
        if (existing.open(QIODevice::ReadOnly) && existing.readAll() == data)
            return;
    }
    if (!QDir().mkpath(launchdStateDir())) {
        qWarning() << "DaemonLauncher: cannot create" << launchdStateDir();
        return;
    }
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly) || file.write(data) != data.size() || !file.commit())
        qWarning() << "DaemonLauncher: cannot write" << path << file.errorString();
}

bool writeLaunchdPlist(const LaunchdJobState &wanted)
{
    if (!wanted.arguments || wanted.arguments->isEmpty() || !wanted.stdoutPath)
        return false;
    const QStringList &arguments = *wanted.arguments;
    const QString &stdoutPath = *wanted.stdoutPath;
    const QString stderrPath = QString::fromStdString(diagnostic::path("crt-sessiond.stderr.log"));
    for (const QString &path : {stderrPath, stdoutPath}) {
        const int fd = diagnostic::open_file(path.toStdString());
        if (fd < 0) return false;
        close(fd);
    }

    if (!QDir().mkpath(launchdStateDir())) {
        qWarning() << "DaemonLauncher: cannot create" << launchdStateDir();
        return false;
    }
    QFile plist(launchdPlistPath());
    if (!plist.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        qWarning() << "DaemonLauncher: failed to open launchd plist for write"
                   << plist.fileName() << plist.errorString();
        return false;
    }

    QTextStream out(&plist);
    out.setEncoding(QStringConverter::Utf8);
    out << "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
           "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" "
           "\"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
           "<plist version=\"1.0\">\n"
           "<dict>\n"
           "  <key>Label</key>\n"
           "  <string>" << xmlEscaped(launchdLabel()) << "</string>\n"
           "  <key>ProgramArguments</key>\n"
           "  <array>\n";
    for (const QString &arg : arguments) {
        out << "    <string>" << xmlEscaped(arg) << "</string>\n";
    }
    out << "  </array>\n"
           "  <key>RunAtLoad</key>\n"
           "  <true/>\n"
           "  <key>KeepAlive</key>\n"
           "  <true/>\n"
           // Every keystroke's echo passes through the daemon. Without this key
           // launchd throttles it (measured: priority 20, below a compiler's 31),
           // so typing lagged while a build ran.
           "  <key>ProcessType</key>\n"
           "  <string>Interactive</string>\n"
           "  <key>StandardErrorPath</key>\n"
           "  <string>" << xmlEscaped(stderrPath) << "</string>\n"
           "  <key>StandardOutPath</key>\n"
           "  <string>" << xmlEscaped(stdoutPath) << "</string>\n"
           "  <key>WatchPaths</key>\n"
           "  <array>\n"
           "    <string>" << xmlEscaped(arguments.first()) << "</string>\n"
           "  </array>\n"
           "</dict>\n"
           "</plist>\n";
    plist.close();
    return true;
}

// Best-effort cleanup of legacy labels left by older builds that used a
// fixed ".00001" suffix instead of the install-path hash. Runs once per
// process, and boots out only a job launchctl reports loaded: a launchctl
// that fails or does not answer says nothing about it.
void cleanupLegacyLaunchdLabels()
{
    static bool done = false;
    if (done) return;
    done = true;

    const QString legacyLabel =
        QStringLiteral("application.jp.bitsbytes.crt-plus.%1.%2")
            .arg(static_cast<unsigned>(getuid()), 5, 10, QLatin1Char('0'))
            .arg(1, 5, 10, QLatin1Char('0'));
    if (legacyLabel == launchdLabel())
        return;  // not legacy — our new hash collides with the old format

    const QString legacyTarget = launchdDomain() + "/" + legacyLabel;
    if (printLaunchdJob(legacyTarget).presence != JobPresence::Loaded)
        return;
    qWarning().noquote() << "DaemonLauncher: booting out" << legacyLabel
                         << "- a daemon job left by a build older than per-install labels";
    runLaunchctl({QStringLiteral("bootout"), legacyTarget});
}

bool registerLaunchdService(const QString &daemonPath, const QStringList &extraArgs)
{
    cleanupLegacyLaunchdLabels();

    // launchd reads a job's plist when the job is bootstrapped and never again,
    // so new arguments, a new output path or a new ProcessType take a bootout
    // and a bootstrap, and the bootout ends every shell the daemon holds.
    // Whether the loaded job differs is therefore asked of launchd itself, never
    // decided from a file of ours: such a file can vanish or go stale, and an
    // earlier launcher booted out a healthy daemon when macOS deleted its record
    // of the applied arguments from /tmp.
    const LaunchdJobState wanted = wantedJobState(daemonPath, extraArgs);
    const QString target = launchdServiceTarget();
    const LaunchdJobPrint job = printLaunchdJob(target);

    if (job.presence == JobPresence::Loaded) {
        const LaunchdJobState shown = parseLaunchctlPrint(job.text);
        warnAboutUnreadParts(shown);
        const QStringList differences = jobDifferences(shown, wanted);
        if (differences.isEmpty()) {
            writeAppliedRecord(wanted, shown);
            return true;
        }
        // launchctl's output is not an API. If launchd shows the job exactly as
        // it did right after this app applied these same settings, the job runs
        // them and only the way it is shown differs: a reload would change
        // nothing but end every session, and would do so on every launch.
        const std::optional<AppliedRecord> record = readAppliedRecord();
        if (record && record->wanted == wanted && record->shown == shown) {
            qWarning().noquote() << "DaemonLauncher: launchd job" << launchdLabel() << "has shown"
                                 << differences.join(QStringLiteral("; "))
                                 << "since this app applied these settings; it stays loaded";
            return true;
        }
        if (!writeLaunchdPlist(wanted))
            return false;
        qWarning().noquote() << "DaemonLauncher: reloading launchd job" << launchdLabel()
                             << "to apply what this app starts it with, which ends every session"
                             << "the daemon holds:" << differences.join(QStringLiteral("; "));
        runLaunchctl({QStringLiteral("bootout"), target});
        // Give launchd a moment to drop the old job from its registry.
        for (int i = 0; i < 10 && printLaunchdJob(target).presence == JobPresence::Loaded; ++i)
            QThread::msleep(100);
    } else if (!writeLaunchdPlist(wanted)) {
        return false;
    }

    QString stderrText;
    if (runLaunchctl({QStringLiteral("bootstrap"), launchdDomain(), launchdPlistPath()}, &stderrText)) {
        // Recorded together with how launchctl shows the job just bootstrapped,
        // which is what lets the check above tell a reload that cannot help.
        const LaunchdJobPrint started = printLaunchdJob(target);
        const LaunchdJobState shown = started.presence == JobPresence::Loaded
            ? parseLaunchctlPrint(started.text) : LaunchdJobState();
        const QStringList differences = jobDifferences(shown, wanted);
        if (!differences.isEmpty()) {
            qWarning().noquote() << "DaemonLauncher: launchd shows the job it just bootstrapped as"
                                 << differences.join(QStringLiteral("; "));
        }
        writeAppliedRecord(wanted, shown);
        return true;
    }

    if (printLaunchdJob(target).presence == JobPresence::Loaded) {
        // bootstrap failed but the job is loaded: launchd still had it (a race
        // with the bootout, or a launch that could not tell it was loaded).
        // Nothing is recorded; the next launch compares again.
        qWarning() << "DaemonLauncher: bootstrap failed but launchd reports service loaded"
                   << launchdLabel() << stderrText;
        return true;
    }

    qWarning() << "DaemonLauncher: failed to register launchd service"
               << launchdLabel() << stderrText;
    return false;
}

void unregisterLaunchdService()
{
    const QString target = launchdServiceTarget();
    const LaunchdJobPrint job = printLaunchdJob(target);
    if (job.presence == JobPresence::Loaded) {
        const LaunchdJobState shown = parseLaunchctlPrint(job.text);
        qWarning().noquote() << "DaemonLauncher: booting out launchd job" << launchdLabel()
                             << "to restart the daemon, which ends every session it holds; it ran"
                             << (shown.arguments ? quoted(*shown.arguments)
                                                 : QStringLiteral("arguments launchctl did not show"));
        runLaunchctl({QStringLiteral("bootout"), target});
    }
    QFile::remove(launchdAppliedRecordPath());
}

void startLaunchdServiceIfNeeded()
{
    if (DaemonLauncher::isDaemonRunning())
        return;

    runLaunchctl({QStringLiteral("kickstart"), launchdServiceTarget()});
}

} // namespace

QString DaemonLauncher::socketPath()
{
    return QDir(launchdSocketDir()).filePath("sessiond.sock");
}

QString DaemonLauncher::pidFilePath()
{
    QFileInfo sockInfo(socketPath());
    return sockInfo.dir().filePath("sessiond.pid");
}

void DaemonLauncher::cleanupStaleDaemon()
{
    if (!socketDirIsOurs())
        return;

    // Try to kill the old daemon via PID file
    QString pidPath = pidFilePath();
    if (QFile::exists(pidPath)) {
        QFile pidFile(pidPath);
        if (pidFile.open(QIODevice::ReadOnly)) {
            bool ok;
            pid_t pid = pidFile.readAll().trimmed().toInt(&ok);
            pidFile.close();
            if (ok && pid > 0) {
                // Check if process exists
                if (::kill(pid, 0) == 0) {
                    qWarning() << "DaemonLauncher: sending SIGTERM to daemon pid" << pid
                               << "from" << pidPath;
                    ::kill(pid, SIGTERM);
                    // Wait briefly for graceful exit
                    for (int i = 0; i < 10; ++i) {
                        QThread::msleep(100);
                        if (::kill(pid, 0) != 0) break;
                    }
                    // Force kill if still alive
                    if (::kill(pid, 0) == 0) {
                        qWarning() << "DaemonLauncher: daemon pid" << pid
                                   << "outlived SIGTERM; sending SIGKILL";
                        ::kill(pid, SIGKILL);
                    }
                }
            }
        }
        QFile::remove(pidPath);
    }
    // Kill any remaining crt-sessiond processes by name (catches orphans
    // that the PID file doesn't know about, e.g. a second daemon instance
    // launched with different flags).
    if (QProcess::execute("pkill", QStringList() << "-U" << QString::number(getuid()) << "-x" << "crt-sessiond") == 0)
        qWarning() << "DaemonLauncher: pkill ended other crt-sessiond processes of uid" << getuid();
    QThread::msleep(200);
    // Remove stale socket
    QFile::remove(socketPath());
}

bool DaemonLauncher::isDaemonRunning()
{
    QString path = socketPath();
    if (!QFile::exists(path))
        return false;

    QLocalSocket socket;
    socket.connectToServer(path);
    if (!socket.waitForConnected(500))
        return false;
    // Another account may be the one listening (socketDirIsOurs)
    uid_t uid;
    gid_t gid;
    const bool ours = getpeereid(static_cast<int>(socket.socketDescriptor()), &uid, &gid) == 0 && uid == getuid();
    socket.disconnectFromServer();
    return ours;
}

QString DaemonLauncher::daemonBinaryPath()
{
    // Same directory as the app binary (macOS .app bundle MacOS/)
    QString appDir = QCoreApplication::applicationDirPath();
    QString candidate = appDir + "/crt-sessiond";
    if (QFile::exists(candidate))
        return candidate;

    qWarning() << "DaemonLauncher: crt-sessiond binary not found";
    return QString();
}

bool DaemonLauncher::launchDaemon(const QStringList &extraArgs)
{
    QString binPath = daemonBinaryPath();
    if (binPath.isEmpty())
        return false;

    if (!socketDirIsOurs())
        return false;

    if (!registerLaunchdService(binPath, extraArgs))
        return false;

    startLaunchdServiceIfNeeded();
    return true;
}

bool DaemonLauncher::ensureDaemonRunning()
{
    if (isDaemonRunning())
        return true;

    // Socket exists but can't connect — stale daemon. Clean up and retry.
    if (QFile::exists(socketPath()))
        cleanupStaleDaemon();

    if (!launchDaemon())
        return false;

    // Poll for up to 2 seconds, checking every 100ms
    for (int i = 0; i < 20; ++i) {
        QThread::msleep(100);
        if (isDaemonRunning())
            return true;
    }

    qWarning() << "DaemonLauncher: daemon did not become ready within 2 seconds";
    return isDaemonRunning();
}

void DaemonLauncher::stopDaemon()
{
    unregisterLaunchdService();
    cleanupStaleDaemon();
}

bool DaemonLauncher::restartDaemon(const QStringList &extraArgs)
{
    // Asked before anything is stopped, as none could be started again
    if (!socketDirIsOurs())
        return false;

    qWarning() << "DaemonLauncher: restarting the daemon to start it with" << extraArgs;

    // Stop the running daemon
    stopDaemon();

    // Wait a moment for cleanup
    QThread::msleep(200);

    // Launch with new args
    if (!launchDaemon(extraArgs))
        return false;

    // Poll for up to 2 seconds
    for (int i = 0; i < 20; ++i) {
        QThread::msleep(100);
        if (isDaemonRunning())
            return true;
    }

    qWarning() << "DaemonLauncher: daemon did not become ready after restart";
    return isDaemonRunning();
}
