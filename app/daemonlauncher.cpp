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
#include <QProcess>
#include <QSaveFile>
#include <QStringConverter>
#include <QThread>
#include <QTextStream>
#include <QtDebug>

#include <unistd.h>
#include <signal.h>

namespace {

QString launchdSocketDir()
{
    // Keep the daemon control socket under the Unix-domain sun_path limit.
    // App-launched TMPDIR values under /var/folders/... can be long enough
    // for QLocalSocket to reject the name on macOS.
    return QDir(QStringLiteral("/tmp")).filePath(
        QStringLiteral("crt-plus-%1").arg(getuid()));
}

QString launchdPlistPath()
{
    return QDir(launchdSocketDir()).filePath("crt-sessiond.launchd.plist");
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

// Path used to persist the args last applied to the launchd plist. This file
// is a "last-applied" marker whose invariant must hold strictly: if the
// sidecar exists and is readable, its contents describe args that launchd is
// currently running. We therefore only write the sidecar AFTER a bootstrap
// (or explicit same-args check) confirms launchd is live with those args,
// and we use QSaveFile so a crash mid-write can't leave a torn file.
//
// A prior incarnation of this code wrote the sidecar unconditionally before
// bootout+bootstrap, which opened a TOCTOU window: if the app crashed after
// the sidecar write but before launchd finished reloading, the next launch
// would read the stale sidecar, see argsChanged==false, and skip the
// bootout+bootstrap — leaving launchd running with the previous args. The
// "write sidecar only after confirmed success" discipline below closes that
// window (Option A).
QString launchdAppliedArgsPath()
{
    return QDir(launchdSocketDir()).filePath("crt-sessiond.applied-args");
}

QStringList readAppliedArgs()
{
    QFile f(launchdAppliedArgsPath());
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return QStringList();
    const QByteArray contents = f.readAll();
    f.close();
    if (contents.isEmpty())
        return QStringList();
    QStringList list;
    // One arg per line; trailing newline ignored.
    const QList<QByteArray> rawLines = contents.split('\n');
    for (const QByteArray &line : rawLines)
        list << QString::fromUtf8(line);
    if (!list.isEmpty() && list.last().isEmpty())
        list.removeLast();
    return list;
}

// Atomic write via QSaveFile: writes to a temp file, then renames over the
// target. A crash before commit() leaves the previous sidecar untouched;
// a crash after commit() leaves the new contents fully in place. There is
// no torn-write state visible to a subsequent reader.
bool writeAppliedArgs(const QStringList &args)
{
    QDir().mkpath(launchdSocketDir());
    QSaveFile f(launchdAppliedArgsPath());
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        qWarning() << "DaemonLauncher: failed to open applied-args sidecar for write"
                   << f.fileName() << f.errorString();
        return false;
    }
    QTextStream out(&f);
    out.setEncoding(QStringConverter::Utf8);
    for (const QString &arg : args)
        out << arg << '\n';
    out.flush();
    if (!f.commit()) {
        qWarning() << "DaemonLauncher: failed to commit applied-args sidecar"
                   << f.fileName() << f.errorString();
        return false;
    }
    return true;
}

QString launchdServiceTarget()
{
    return launchdDomain() + "/" + launchdLabel();
}

QString xmlEscaped(const QString &value)
{
    return value.toHtmlEscaped();
}

bool runLaunchctl(const QStringList &args, int *exitCode = nullptr, QString *stderrOut = nullptr)
{
    QProcess process;
    process.start(QStringLiteral("/bin/launchctl"), args);
    if (!process.waitForStarted(3000)) {
        qWarning() << "DaemonLauncher: failed to start launchctl" << args;
        return false;
    }
    if (!process.waitForFinished(5000)) {
        qWarning() << "DaemonLauncher: launchctl timed out" << args;
        process.kill();
        process.waitForFinished(1000);
        return false;
    }

    const int code = process.exitCode();
    const QString stderrText = QString::fromLocal8Bit(process.readAllStandardError()).trimmed();
    if (exitCode)
        *exitCode = code;
    if (stderrOut)
        *stderrOut = stderrText;

    if (code != 0) {
        qWarning() << "DaemonLauncher: launchctl" << args
                   << "failed with exit code" << code << stderrText;
        return false;
    }
    return true;
}

bool isLaunchdServiceLoaded()
{
    QProcess process;
    process.start(QStringLiteral("/bin/launchctl"),
                  QStringList() << "print" << launchdServiceTarget());
    if (!process.waitForStarted(3000))
        return false;
    if (!process.waitForFinished(3000)) {
        process.kill();
        process.waitForFinished(1000);
        return false;
    }
    return process.exitCode() == 0;
}

bool writeLaunchdPlist(const QString &daemonPath, const QStringList &extraArgs)
{
    const QString stderrPath = QString::fromStdString(diagnostic::path("crt-sessiond.stderr.log"));
    const QString stdoutPath = QString::fromStdString(diagnostic::path("crt-sessiond.stdout.log"));
    for (const QString &path : {stderrPath, stdoutPath}) {
        const int fd = diagnostic::open_file(path.toStdString());
        if (fd < 0) return false;
        close(fd);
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
           "  <array>\n"
           "    <string>" << xmlEscaped(daemonPath) << "</string>\n"
           "    <string>--foreground</string>\n";
    for (const QString &arg : extraArgs) {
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
           "    <string>" << xmlEscaped(daemonPath) << "</string>\n"
           "  </array>\n"
           "</dict>\n"
           "</plist>\n";
    plist.close();
    return true;
}

// Best-effort cleanup of legacy labels left by older builds that used a
// fixed ".00001" suffix instead of the install-path hash. Runs once per
// process; silently ignores failures since the label may not exist.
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
    QProcess probe;
    probe.start(QStringLiteral("/bin/launchctl"),
                QStringList() << "print" << legacyTarget);
    probe.waitForFinished(3000);
    if (probe.exitCode() == 0)
        runLaunchctl(QStringList() << "bootout" << legacyTarget);
}

bool registerLaunchdService(const QString &daemonPath, const QStringList &extraArgs)
{
    cleanupLegacyLaunchdLabels();

    // Detect arg drift BEFORE rewriting the plist: if the service is already
    // loaded with the previous args, a plain plist rewrite is a no-op as far
    // as launchd is concerned (it loaded ProgramArguments at bootstrap time
    // and never re-reads the file unless WatchPaths fires on it). To pick up
    // new args we must bootout + bootstrap. Tracking applied args in a small
    // sidecar file lets us detect this without reparsing the plist.
    //
    // Ordering invariant (Option A for TOCTOU): the sidecar is written ONLY
    // after a successful bootout+bootstrap cycle (or, in the fast path, after
    // we've verified both that the service is loaded AND that the sidecar
    // already matches — which by induction means launchd is running with
    // these args). A crash anywhere between writing the new plist and
    // finishing bootstrap leaves the old sidecar in place, which correctly
    // reports the still-live launchd args on the next launch.
    // The sidecar also records where the plist sends the daemon's output, and
    // its ProcessType, so an install that changes either reloads the service once.
    const QStringList wantedState = QStringList(extraArgs)
        << QStringLiteral("stdout=")
               + QString::fromStdString(diagnostic::path("crt-sessiond.stdout.log"))
        << QStringLiteral("ProcessType=Interactive");
    const QStringList appliedArgs = readAppliedArgs();
    const bool argsChanged = (appliedArgs != wantedState);
    const bool wasLoaded = isLaunchdServiceLoaded();

    // Fast path: already loaded AND sidecar says same args → nothing to do.
    // We do NOT rewrite plist or sidecar here; both should already match.
    if (wasLoaded && !argsChanged)
        return true;

    if (!writeLaunchdPlist(daemonPath, extraArgs))
        return false;

    if (wasLoaded) {
        // Tear down the old launchd registration so the new ProgramArguments
        // take effect. KeepAlive=true means launchd will respawn the daemon
        // automatically once we bootstrap below.
        runLaunchctl(QStringList() << "bootout" << launchdServiceTarget());
        // Give launchd a moment to drop the old job from its registry.
        for (int i = 0; i < 10 && isLaunchdServiceLoaded(); ++i)
            QThread::msleep(100);
    }

    int exitCode = 0;
    QString stderrText;
    if (runLaunchctl(QStringList() << "bootstrap" << launchdDomain() << launchdPlistPath(),
                     &exitCode, &stderrText)) {
        // Only now, after launchctl has confirmed the new job is bootstrapped,
        // is it safe to update the sidecar to reflect the running args.
        writeAppliedArgs(wantedState);
        return true;
    }

    if (isLaunchdServiceLoaded()) {
        // bootstrap returned non-zero but the service is loaded. This can
        // happen on races where launchd still had the old job registered when
        // we tried to bootstrap. Don't trust this as success: leave the
        // sidecar unchanged (it still describes whatever is actually running)
        // so a subsequent launch will detect drift and retry.
        qWarning() << "DaemonLauncher: bootstrap failed but launchd reports service loaded;"
                   << "leaving sidecar unchanged to preserve last-known-good args"
                   << launchdLabel() << stderrText;
        return true;
    }

    qWarning() << "DaemonLauncher: failed to register launchd service"
               << launchdLabel() << stderrText;
    return false;
}

void unregisterLaunchdService()
{
    if (!isLaunchdServiceLoaded()) {
        QFile::remove(launchdAppliedArgsPath());
        return;
    }

    runLaunchctl(QStringList() << "bootout" << launchdServiceTarget());
    QFile::remove(launchdAppliedArgsPath());
}

void startLaunchdServiceIfNeeded()
{
    if (DaemonLauncher::isDaemonRunning())
        return;

    runLaunchctl(QStringList() << "kickstart" << launchdServiceTarget());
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
                    ::kill(pid, SIGTERM);
                    // Wait briefly for graceful exit
                    for (int i = 0; i < 10; ++i) {
                        QThread::msleep(100);
                        if (::kill(pid, 0) != 0) break;
                    }
                    // Force kill if still alive
                    if (::kill(pid, 0) == 0)
                        ::kill(pid, SIGKILL);
                }
            }
        }
        QFile::remove(pidPath);
    }
    // Kill any remaining crt-sessiond processes by name (catches orphans
    // that the PID file doesn't know about, e.g. a second daemon instance
    // launched with different flags).
    QProcess::execute("pkill", QStringList() << "-U" << QString::number(getuid()) << "-x" << "crt-sessiond");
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
    if (socket.waitForConnected(500)) {
        socket.disconnectFromServer();
        return true;
    }
    return false;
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
