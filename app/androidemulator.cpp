// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "androidemulator.h"
#include "macapps.h"

#include "androidgrpc/generated/emulator_controller_client.grpc.qpb.h"

#include <QCollator>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHostAddress>
#include <QPointer>
#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QSet>
#include <QSettings>
#include <QTcpServer>
#include <QUrl>
#include <QtGrpc/QGrpcCallReply>
#include <QtGrpc/QGrpcChannelOptions>
#include <QtGrpc/QGrpcHttp2Channel>
#include <QtGrpc/QGrpcServerStream>
#include <QtGrpc/QGrpcStatus>

#include <algorithm>
#include <atomic>
#include <cerrno>

#include <fcntl.h>
#include <signal.h>
#include <sys/mman.h>
#include <unistd.h>

using namespace android::emulation::control;

namespace {

// An AVD's name as the SDK allows it (avdmanager: letters, digits, '.', '_'
// and '-'), so one read from a file or a menu is never taken for an option
// of the emulator.
bool validAvdName(const QString &name)
{
    static const QRegularExpression pattern(QStringLiteral("^[A-Za-z0-9._-]+$"));
    return !name.startsWith(QLatin1Char('-')) && pattern.match(name).hasMatch();
}

// Whether process `pid` runs: one of another user's is not ours, but runs.
bool alive(qint64 pid)
{
    return pid > 0 && (::kill(pid_t(pid), 0) == 0 || errno == EPERM);
}

// Removes the discovery file of emulator `pid` once its process has ended.
// One ended by a signal leaves it behind: shutdown() sends SIGTERM to one
// whose gRPC API is not up yet, which writes the file and never removes it
// (measured, emulator 37.3). Another process may get the pid later, and
// RunningEmulator::all() would take it for the emulator.
void forgetDiscoveryFile(qint64 pid)
{
    if (pid > 0 && !alive(pid))
        QFile::remove(RunningEmulator::discoveryFolder() + QStringLiteral("/pid_%1.ini").arg(pid));
}

// What a failed call means, in a sentence.
QString describe(const QGrpcStatus &status, int port)
{
    switch (status.code()) {
    case QtGrpc::StatusCode::Unavailable:
        return QStringLiteral("The emulator does not answer on port %1").arg(port);
    case QtGrpc::StatusCode::Unauthenticated:
    case QtGrpc::StatusCode::PermissionDenied:
        return QStringLiteral("The emulator refused CRT Plus: its gRPC API needs a key CRT Plus does not have");
    default:
        break;
    }
    const QString message = status.message().trimmed();
    return message.isEmpty() ? QStringLiteral("The emulator's gRPC API failed (%1)").arg(int(status.code()))
                             : message;
}

// The last error the emulator wrote to `log`, else its last line: its lines
// read "LEVEL | what", as "ERROR        | ..." (measured, emulator 37.3).
QString lastError(const QString &log)
{
    QFile file(log);
    if (!file.open(QIODevice::ReadOnly))
        return {};
    if (file.size() > 32768)
        file.seek(file.size() - 32768);
    const QStringList lines = QString::fromUtf8(file.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    QString last;
    for (auto it = lines.crbegin(); it != lines.crend(); ++it) {
        const QString line = it->trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#')))
            continue;
        const int bar = line.indexOf(QLatin1Char('|'));
        const QString level = bar > 0 ? line.left(bar).trimmed() : QString();
        const QString what = bar > 0 ? line.mid(bar + 1).trimmed() : line;
        if (level == QLatin1String("ERROR") || level == QLatin1String("FATAL") || level == QLatin1String("PANIC"))
            return what;
        if (last.isEmpty())
            last = what;
    }
    return last;
}

// A TCP port for a new emulator's gRPC API, from 8554, the emulator's own
// first, that nothing listens on now and no emulator running or starting
// was given. The emulator listens on every address (measured: *:<port>),
// so the port is tried on every address too.
int freeGrpcPort(const QSet<int> &taken)
{
    QSet<int> used = taken;
    for (const RunningEmulator &emulator : RunningEmulator::all())
        used.insert(emulator.grpcPort);
    for (int port = 8554; port < 8754; ++port) {
        if (used.contains(port))
            continue;
        QTcpServer probe;
        if (probe.listen(QHostAddress::Any, quint16(port))) {
            probe.close();
            return port;
        }
    }
    return 0;
}

// The words of a discovery file's cmdline, each in double quotes (measured,
// emulator 37.3: "<program>" "-avd" "<name>" ...); a word without quotes
// ends at a space.
QStringList commandLineWords(const QByteArray &line)
{
    QStringList words;
    QByteArray word;
    bool quoted = false, inWord = false;
    for (const char c : line) {
        if (c == '"') {
            quoted = !quoted;
            inWord = true;
        } else if (c == ' ' && !quoted) {
            if (inWord)
                words.append(QString::fromUtf8(word));
            word.clear();
            inWord = false;
        } else {
            word.append(c);
            inWord = true;
        }
    }
    if (inWord)
        words.append(QString::fromUtf8(word));
    return words;
}

const char FramePrefix[] = "crtplus-frames-";

// Removes the frame files of this app's processes that ended without
// removing them, as by a crash.
void removeLeftFrameFiles(const QString &folder)
{
    const QStringList names = QDir(folder).entryList({QString::fromLatin1(FramePrefix) + QLatin1String("*.rgba")},
                                                      QDir::Files | QDir::Hidden);
    for (const QString &name : names) {
        const QString rest = name.mid(int(sizeof(FramePrefix)) - 1);
        bool ok = false;
        const qint64 pid = rest.section(QLatin1Char('-'), 0, 0).toLongLong(&ok);
        if (ok && pid != qint64(::getpid()) && !alive(pid))
            QFile::remove(QDir(folder).filePath(name));
    }
}

// `text`, its paths in the home folder written from ~.
QString withTilde(QString text)
{
    return text.replace(QDir::homePath() + QLatin1Char('/'), QLatin1String("~/"));
}

// Whether folder `root` is an Android SDK: one of the folders an SDK's
// packages go in is there. An empty one, as ANDROID_HOME may name, is not.
bool isSdk(const QString &root)
{
    static const char *const folders[] = {"platform-tools", "cmdline-tools", "build-tools", "platforms", "tools",
                                          "system-images", "licenses"};
    return std::any_of(std::begin(folders), std::end(folders), [&root](const char *folder) {
        return QFileInfo(QDir(root).filePath(QLatin1String(folder))).isDir();
    });
}

// The sdkmanager of the SDK in `root`, which installs its packages: the
// newest command-line tools', else the old tools'; empty when it has none.
QString sdkManagerOf(const QString &root)
{
    QStringList bins = {QStringLiteral("cmdline-tools/latest/bin")};
    const QStringList versions = QDir(root + QLatin1String("/cmdline-tools"))
                                     .entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name | QDir::Reversed);
    for (const QString &version : versions)
        bins.append(QStringLiteral("cmdline-tools/%1/bin").arg(version));
    bins.append(QStringLiteral("tools/bin"));
    for (const QString &bin : std::as_const(bins)) {
        const QString manager = QDir(root).filePath(bin + QLatin1String("/sdkmanager"));
        if (QFileInfo(manager).isExecutable())
            return manager;
    }
    return {};
}

// AndroidEmulators::setup while no AVD was found, `listed` when the SDK's
// emulator listed none: looked up now, as what the person sets up changes it.
QVariantMap setupNow(bool listed)
{
    const AndroidSdk sdk = AndroidSdk::find();
    if (sdk.error.isEmpty() && !listed)
        return {};   // the emulator is there, but could not list them
    // The preview releases' is taken to have a suffix (not measured).
    const QString studio = installedApp({QStringLiteral("com.google.android.studio"),
                                         QStringLiteral("com.google.android.studio-EAP")});
    QVariantMap setup = {
        {QStringLiteral("problem"), sdk.error.isEmpty() ? QStringLiteral("noDevice")
                                    : !sdk.lacking.isEmpty() ? QStringLiteral("noEmulator")
                                    : studio.isEmpty() ? QStringLiteral("noStudio") : QStringLiteral("noSdk")},
        {QStringLiteral("noTools"), !sdk.error.isEmpty()},
    };
    QStringList looked;
    for (const QString &root : sdk.tried)
        looked.append(withTilde(root));
    setup.insert(QStringLiteral("looked"), looked);
    if (!studio.isEmpty())
        setup.insert(QStringLiteral("studio"), studio);
    const QString manager = sdk.lacking.isEmpty() ? QString() : sdkManagerOf(sdk.lacking);
    if (!manager.isEmpty())
        setup.insert(QStringLiteral("sdkManager"), manager);
    return setup;
}

} // namespace

// ---- the SDK and the emulators running --------------------------------------------

AndroidSdk AndroidSdk::find()
{
    AndroidSdk sdk;
    const QString candidates[] = {qEnvironmentVariable("ANDROID_HOME"), qEnvironmentVariable("ANDROID_SDK_ROOT"),
                                  QDir::homePath() + QLatin1String("/Library/Android/sdk")};
    for (const QString &root : candidates) {
        if (root.isEmpty() || sdk.tried.contains(root))
            continue;
        sdk.tried.append(root);
        const QString emulator = QDir(root).filePath(QStringLiteral("emulator/emulator"));
        if (QFileInfo(emulator).isExecutable()) {
            sdk.root = root;
            sdk.emulator = emulator;
            sdk.lacking.clear();
            return sdk;
        }
        if (sdk.lacking.isEmpty() && isSdk(root))
            sdk.lacking = root;
    }
    // Short: the AVD menu shows it too.
    sdk.error = !sdk.lacking.isEmpty()
                    ? QStringLiteral("The Android SDK in %1 has no emulator").arg(withTilde(sdk.lacking))
                    : QStringLiteral("There is no Android SDK in %1")
                          .arg(withTilde(sdk.tried.join(QLatin1String(" or "))));
    return sdk;
}

QString AndroidSdk::adb() const
{
    if (root.isEmpty())
        return {};
    const QString adb = QDir(root).filePath(QStringLiteral("platform-tools/adb"));
    return QFileInfo(adb).isExecutable() ? adb : QString();
}

void runAndroidShell(QObject *context, int consolePort, const QString &command,
                     std::function<void(const QString &error)> done)
{
    // Answered from the event loop, as the process's own answers come.
    const auto fail = [context, done](const QString &error) {
        QMetaObject::invokeMethod(context, [done, error] { done(error); }, Qt::QueuedConnection);
    };
    const QString adb = AndroidSdk::find().adb();
    if (adb.isEmpty()) {
        fail(QStringLiteral("The Android SDK's adb was not found: install the SDK's Platform Tools in Android "
                            "Studio's SDK Manager"));
        return;
    }
    if (consolePort <= 0) {
        fail(QStringLiteral("The emulator did not say its adb serial"));
        return;
    }
    auto *process = new QProcess(context);
    process->setProgram(adb);
    // One argument: adb passes it to the device's shell as it is, which
    // splits it into words itself. adb names an emulator for its console
    // port (port.serial).
    process->setArguments({QStringLiteral("-s"), QStringLiteral("emulator-%1").arg(consolePort),
                           QStringLiteral("shell"), command});
    process->setStandardInputFile(QProcess::nullDevice());
    QObject::connect(process, &QProcess::finished, context, [process, done](int code, QProcess::ExitStatus exit) {
        process->deleteLater();
        if (exit == QProcess::NormalExit && code == 0) {
            done(QString());
            return;
        }
        // adb's own errors go to its standard error, the device's command's
        // to either: its first line, or a Java exception's, which a line
        // saying which command threw goes before.
        QString output = QString::fromUtf8(process->readAllStandardError()).trimmed();
        if (output.isEmpty())
            output = QString::fromUtf8(process->readAllStandardOutput()).trimmed();
        QStringList lines = output.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        if (lines.size() > 1 && lines.first().startsWith(QLatin1String("Exception occurred")))
            lines.removeFirst();
        done(lines.isEmpty() ? QStringLiteral("adb failed (%1)").arg(code) : lines.first().trimmed());
    });
    QObject::connect(process, &QProcess::errorOccurred, context, [process, done](QProcess::ProcessError failure) {
        // A program that never started has no finished() to come.
        if (failure != QProcess::FailedToStart)
            return;
        process->deleteLater();
        done(process->errorString());
    });
    process->start();
}

bool RunningEmulator::runs() const
{
    return alive(pid);
}

QString RunningEmulator::discoveryFolder()
{
    return QDir::homePath() + QLatin1String("/Library/Caches/TemporaryItems/avd/running");
}

// Each running emulator writes pid_<its pid>.ini there, of "key=value" lines
// (measured, emulator 37.3): avd.name, grpc.port, port.serial, grpc.token
// with -grpc-use-token, and cmdline, how it was started. A file left by an
// emulator that died is passed over: its process is gone.
QList<RunningEmulator> RunningEmulator::all()
{
    QList<RunningEmulator> found;
    const QDir folder(discoveryFolder());
    const QStringList names = folder.entryList({QStringLiteral("pid_*.ini")}, QDir::Files);
    for (const QString &name : names) {
        bool ok = false;
        const qint64 pid = name.mid(4, name.size() - 8).toLongLong(&ok);
        if (!ok || !alive(pid))
            continue;
        QFile file(folder.filePath(name));
        if (!file.open(QIODevice::ReadOnly) || file.size() > 65536)
            continue;
        RunningEmulator emulator;
        emulator.pid = pid;
        const QList<QByteArray> lines = file.readAll().split('\n');
        for (const QByteArray &raw : lines) {
            const int eq = raw.indexOf('=');
            if (eq <= 0)
                continue;
            const QByteArray key = raw.left(eq).trimmed();
            const QByteArray value = raw.mid(eq + 1).trimmed();
            if (key == "avd.name")
                emulator.avd = QString::fromUtf8(value);
            else if (key == "grpc.port")
                emulator.grpcPort = value.toInt();
            else if (key == "port.serial")
                emulator.consolePort = value.toInt();
            else if (key == "grpc.token")
                emulator.token = value;
            else if (key == "avd.dir")
                emulator.folder = QString::fromUtf8(value);
            if (key == "grpc.jwks" || (key == "cmdline" && value.contains("-grpc-use-jwt")))
                emulator.needsJwt = true;
            if (key == "cmdline")
                emulator.arguments = commandLineWords(value);
        }
        if (!emulator.avd.isEmpty())
            found.append(emulator);
    }
    return found;
}

RunningEmulator RunningEmulator::find(const QString &avd)
{
    for (const RunningEmulator &emulator : all()) {
        if (emulator.avd == avd)
            return emulator;
    }
    return {};
}

QString RunningEmulator::avdFolder(const QString &avd)
{
    if (!validAvdName(avd))
        return {};
    const RunningEmulator running = find(avd);
    if (running.valid() && QFileInfo(running.folder).isDir())
        return running.folder;
    // Where the SDK's tools keep the AVDs: $ANDROID_AVD_HOME, else
    // $ANDROID_USER_HOME/avd, else ~/.android/avd; each <name>.ini there
    // says the AVD's folder in its "path=" line.
    QString home = qEnvironmentVariable("ANDROID_AVD_HOME");
    if (home.isEmpty() && !qEnvironmentVariable("ANDROID_USER_HOME").isEmpty())
        home = qEnvironmentVariable("ANDROID_USER_HOME") + QLatin1String("/avd");
    if (home.isEmpty())
        home = QDir::homePath() + QLatin1String("/.android/avd");
    QFile ini(QDir(home).filePath(avd + QLatin1String(".ini")));
    if (ini.open(QIODevice::ReadOnly) && ini.size() < 65536) {
        const QList<QByteArray> lines = ini.readAll().split('\n');
        for (const QByteArray &line : lines) {
            if (line.trimmed().startsWith("path=")) {
                const QString folder = QString::fromUtf8(line.trimmed().mid(5));
                if (QFileInfo(folder).isDir())
                    return folder;
            }
        }
    }
    const QString beside = QDir(home).filePath(avd + QLatin1String(".avd"));
    return QFileInfo(beside).isDir() ? beside : QString();
}

// ---- the frame file -----------------------------------------------------------------

std::shared_ptr<AndroidFrameFile> AndroidFrameFile::create(qsizetype bytes, QString &error)
{
    static std::atomic<int> counter{0};
    if (bytes <= 0) {
        error = QStringLiteral("The emulator's screen has no size");
        return nullptr;
    }
    QString folder = RunningEmulator::discoveryFolder();
    // The emulator takes a frame file only in its discovery folder or in
    // /private/tmp (measured: it refuses one elsewhere, naming the two). The
    // first is this user's alone; it exists while an emulator runs.
    if (!QFileInfo(folder).isDir())
        folder = QStringLiteral("/private/tmp");
    removeLeftFrameFiles(folder);
    const qsizetype page = qsizetype(::getpagesize());
    const qsizetype length = (bytes + page - 1) / page * page;
    std::shared_ptr<AndroidFrameFile> file(new AndroidFrameFile);
    file->m_path = QDir(folder).filePath(QStringLiteral("%1%2-%3.rgba")
                                             .arg(QLatin1String(FramePrefix)).arg(::getpid()).arg(++counter));
    // Made anew, never through a link someone else left in /private/tmp.
    const int fd = ::open(QFile::encodeName(file->m_path).constData(),
                          O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0) {
        error = QStringLiteral("The frame file could not be made: %1").arg(QString::fromLocal8Bit(strerror(errno)));
        file->m_path.clear();
        return nullptr;
    }
    void *data = MAP_FAILED;
    if (::ftruncate(fd, off_t(length)) == 0)
        data = ::mmap(nullptr, size_t(length), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    const int failure = errno;
    ::close(fd);
    if (data == MAP_FAILED) {
        error = QStringLiteral("The frame file could not be mapped: %1").arg(QString::fromLocal8Bit(strerror(failure)));
        return nullptr;   // the destructor removes the file
    }
    file->m_data = static_cast<uchar *>(data);
    file->m_length = length;
    return file;
}

AndroidFrameFile::~AndroidFrameFile()
{
    if (m_data)
        ::munmap(m_data, size_t(m_length));
    if (!m_path.isEmpty())
        QFile::remove(m_path);
}

QString AndroidFrameFile::url() const
{
    // An absolute path the emulator reads as it is: no percent-encoding, which
    // the paths made here never need (no spaces).
    return QStringLiteral("file://") + m_path;
}

// ---- one emulator -------------------------------------------------------------------

AndroidEmulatorConnection::AndroidEmulatorConnection(int port, const QByteArray &token, QObject *parent)
    : QObject(parent),
      m_port(port),
      m_client(std::make_unique<EmulatorController::Client>())
{
    QGrpcChannelOptions options;
    if (!token.isEmpty())
        options.setMetadata(QMultiHash<QByteArray, QByteArray>{{"authorization", "Bearer " + token}});
    // Plain HTTP/2 on this computer: the emulator offers no TLS unless it is
    // given a certificate. The loopback address, which its listening on every
    // address takes.
    m_client->attachChannel(std::make_shared<QGrpcHttp2Channel>(
        QUrl(QStringLiteral("http://127.0.0.1:%1").arg(port)), options));
}

AndroidEmulatorConnection::~AndroidEmulatorConnection()
{
    // The calls and the stream go before the client and its channel they
    // run on; none answers then.
    const QList<QGrpcOperation *> operations = findChildren<QGrpcOperation *>(Qt::FindDirectChildrenOnly);
    for (QGrpcOperation *operation : operations) {
        operation->disconnect(this);
        delete operation;
    }
    m_stream = nullptr;
}

void AndroidEmulatorConnection::requestStatus()
{
    QGrpcCallReply *reply = m_client->getStatus(Empty()).release();
    reply->setParent(this);
    connect(reply, &QGrpcCallReply::finished, this, [this, reply](const QGrpcStatus &result) {
        reply->deleteLater();
        Status status;
        if (!result.isOk()) {
            emit statusReceived(false, status, describe(result, m_port));
            return;
        }
        const std::optional<EmulatorStatus> answer = reply->read<EmulatorStatus>();
        if (!answer) {
            emit statusReceived(false, status, QStringLiteral("The emulator's status could not be read"));
            return;
        }
        // platformConfig, which the API says replaces hardwareConfig, wins
        // where both say; hardwareConfig is the one measured to have them.
        QHash<QString, QString> config;
        for (const Entry &entry : answer->hardwareConfig().entry())
            config.insert(entry.key(), entry.value());
        const QHash<QString, QString> platform = answer->platformConfig();
        for (auto it = platform.cbegin(); it != platform.cend(); ++it)
            config.insert(it.key(), it.value());
        status.booted = answer->booted();
        status.panel = QSize(config.value(QStringLiteral("hw.lcd.width")).toInt(),
                             config.value(QStringLiteral("hw.lcd.height")).toInt());
        // An AVD's config.ini says "no", the status "false" (measured).
        const QString keyboard = config.value(QStringLiteral("hw.keyboard"), QStringLiteral("yes"));
        status.keyboard = keyboard != QLatin1String("no") && keyboard != QLatin1String("false");
        if (status.panel.isEmpty()) {
            emit statusReceived(false, status, QStringLiteral("The emulator did not say its screen's size"));
            return;
        }
        emit statusReceived(true, status, QString());
    });
}

void AndroidEmulatorConnection::startFrames(QSize panel)
{
    stopFrames();
    restartFrames(panel);
}

// Asks for the frames, written to a new file of `size`: the panel's, or a
// larger frame's.
void AndroidEmulatorConnection::restartFrames(QSize size)
{
    QString error;
    m_frameFile = AndroidFrameFile::create(qsizetype(size.width()) * size.height() * 4, error);
    if (!m_frameFile) {
        QMetaObject::invokeMethod(this, [this, error] { emit framesEnded(error); }, Qt::QueuedConnection);
        return;
    }
    ImageTransport transport;
    transport.setChannel(ImageTransport::TransportChannel::MMAP);
    transport.setHandle(m_frameFile->url());
    ImageFormat format;
    format.setFormat(ImageFormat::ImgFormat::RGBA8888);
    format.setTransport(transport);
    m_stream = m_client->streamScreenshot(format).release();
    m_stream->setParent(this);
    connect(m_stream, &QGrpcServerStream::messageReceived, this, &AndroidEmulatorConnection::takeFrame);
    QGrpcServerStream *stream = m_stream;
    connect(m_stream, &QGrpcServerStream::finished, this, [this, stream](const QGrpcStatus &status) {
        stream->deleteLater();
        if (stream != m_stream)
            return;
        m_stream = nullptr;
        m_frameFile.reset();
        emit framesEnded(status.isOk() || status.code() == QtGrpc::StatusCode::Cancelled
                             ? QString() : describe(status, m_port));
    });
}

void AndroidEmulatorConnection::stopFrames()
{
    if (m_stream) {
        QGrpcServerStream *stream = m_stream;
        m_stream = nullptr;
        stream->disconnect(this);
        stream->cancel();
        stream->deleteLater();
    }
    m_frameFile.reset();
    m_frame = Frame();
}

// Each Image only says a frame was written to the file, its format how it
// is: with the MMAP transport it carries no pixels (measured). The frame is
// as the device is held, turned already, and its rows run from the top
// (measured, though Image says bottom up of the pixels it carries itself).
void AndroidEmulatorConnection::takeFrame()
{
    if (!m_stream)
        return;
    const std::optional<Image> image = m_stream->read<Image>();
    if (!image)
        return;
    const ImageFormat &format = image->format();
    Frame frame;
    frame.size = QSize(int(format.width()), int(format.height()));
    frame.rotation = std::clamp(int(format.rotation().rotation()), 0, 3);
    frame.seq = image->seq();
    if (!frame.size.isEmpty() && qsizetype(frame.size.width()) * frame.size.height() * 4 > m_frameFile->length()) {
        // Larger than the file, as a screen resized: followed again with a
        // file that size; this frame was not written.
        const QSize size = frame.size;
        stopFrames();
        restartFrames(size);
        return;
    }
    m_frame = frame;
    emit frameArrived();
}

void AndroidEmulatorConnection::touch(TouchPhase phase, QPointF point, Sent sent, std::optional<QPointF> second)
{
    // A move waiting is replaced, unless one of the two is waited for: the
    // one replaced would never be answered. Nor one of other fingers.
    if (phase == TouchPhase::Move && !sent && !m_inputs.empty() && m_inputs.back().kind == Input::Touch
        && m_inputs.back().phase == TouchPhase::Move && !m_inputs.back().sent
        && m_inputs.back().second.has_value() == second.has_value()) {
        m_inputs.back().point = point;
        m_inputs.back().second = second;
        return;
    }
    Input input;
    input.kind = Input::Touch;
    input.phase = phase;
    input.point = point;
    input.second = second;
    input.sent = std::move(sent);
    queue(std::move(input));
}

void AndroidEmulatorConnection::pressKey(const QString &key, Sent sent)
{
    Input input;
    input.kind = Input::Key;
    input.value = key;
    input.sent = std::move(sent);
    queue(std::move(input));
}

void AndroidEmulatorConnection::typeText(const QString &text, Sent sent)
{
    // One call a character, paced as sendNext() paces keys: the keys of a
    // call reach the device all at once, and the device loses keys when too
    // many come at once. The last call answers `sent` for all of them, with
    // the first error, if one was not taken.
    const auto failed = std::make_shared<QString>();
    qsizetype at = 0;
    do {
        // A character in two halves stays in one call.
        const qsizetype length = at + 1 < text.size() && text.at(at).isHighSurrogate() ? 2 : 1;
        Input input;
        input.kind = Input::Text;
        input.value = text.mid(at, length);
        at += length;
        if (sent && at < text.size()) {
            input.sent = [failed](const QString &error) {
                if (failed->isEmpty())
                    *failed = error;
            };
        } else if (sent) {
            input.sent = [failed, sent = std::move(sent)](const QString &error) {
                sent(failed->isEmpty() ? error : *failed);
            };
        }
        queue(std::move(input));
    } while (at < text.size());
}

void AndroidEmulatorConnection::rotate(int rotation, Sent sent)
{
    Input input;
    input.kind = Input::Rotation;
    input.rotation = rotation;
    input.sent = std::move(sent);
    queue(std::move(input));
}

void AndroidEmulatorConnection::queue(Input input)
{
    m_inputs.push_back(std::move(input));
    sendNext();
}

// One at a time: the emulator may take calls on more than one thread, so a
// call sent before the last was answered could overtake it, a finger lifted
// before it moved.
void AndroidEmulatorConnection::sendNext()
{
    if (m_sending)
        return;
    if (m_inputs.empty()) {
        if (m_finishing)
            deleteLater();
        return;
    }
    Input input = std::move(m_inputs.front());
    m_inputs.pop_front();
    std::unique_ptr<QGrpcCallReply> call;
    if (input.kind == Input::Rotation) {
        // The device turned about the axis through its screen, as the
        // emulator's rotate buttons turn it: z of 0, 90, -180 or -90 degrees
        // turns its frames to rotation 0, 1, 2 or 3 (measured, emulator
        // 37.3). At once, not swung there.
        static const float angles[] = {0, 90, -180, -90};
        ParameterValue value;
        value.setData({0, 0, angles[std::clamp(input.rotation, 0, 3)]});
        PhysicalModelValue model;
        model.setTarget(PhysicalModelValue::PhysicalType::ROTATION);
        model.setValue(value);
        model.setInterpolation(PhysicalModelValue::Interpolation::STEP);
        call = m_client->setPhysicalModel(model);
    } else if (input.kind == Input::Touch) {
        const auto finger = [&input](int identifier, QPointF point) {
            Touch touch;
            touch.setX(qRound(point.x()));
            touch.setY(qRound(point.y()));
            touch.setIdentifier(identifier);
            // Any pressure above 0 touches; 0 lifts the finger.
            touch.setPressure(input.phase == TouchPhase::Up ? 0 : 1);
            return touch;
        };
        // A pinch's two are not the one finger's 0: an AI tool's tap, which
        // may come during a pinch, would lift one of them as it ends.
        TouchEvent event;
        if (input.second)
            event.setTouches({finger(1, input.point), finger(2, *input.second)});
        else
            event.setTouches({finger(0, input.point)});
        call = m_client->sendTouch(event);
    } else {
        KeyboardEvent event;
        if (input.kind == Input::Key) {
            event.setEventType(KeyboardEvent::KeyEventType::keypress);
            event.setKey(input.value);
        } else {
            event.setText(input.value);
        }
        call = m_client->sendKey(event);
    }
    m_sending = true;
    // The emulator answers a call that presses keys at once and types its
    // keys all together, faster than the device reads them, and the device
    // drops them, all that wait, once too many do: one call of 16 presses,
    // Shift counted, typed none of them, while 15 typed all; text sent a
    // call as the last was answered lost keys, as 100 presses of one key
    // did, and getevent on the device saw SYN_DROPPED (measured, emulator
    // 37.3.10 and API 35). So nothing more is sent until KeyGapMs after
    // such a call is answered: a character, or a key, each 8 ms typed all
    // 62 of a text, three times out of three, with no SYN_DROPPED.
    constexpr int KeyGapMs = 8;
    const bool keys = input.kind == Input::Key || input.kind == Input::Text;
    const bool lift = input.kind == Input::Touch && input.phase == TouchPhase::Up;
    QGrpcCallReply *reply = call.release();
    reply->setParent(this);
    connect(reply, &QGrpcCallReply::finished, this,
            [this, reply, keys, lift, input = std::move(input)](const QGrpcStatus &status) mutable {
        reply->deleteLater();
        // A finger whose lift was not taken would stay on the screen: sent
        // again, for two seconds, as after the connection was cut, which the
        // next call makes anew (measured with a stand-in for the emulator).
        if (lift && !status.isOk() && input.tries++ < 20) {
            m_inputs.push_front(std::move(input));
            QTimer::singleShot(100, this, [this] {
                m_sending = false;
                sendNext();
            });
            return;
        }
        // After keys, still sending until the gap is over: what `sent`
        // asks for waits too.
        if (!keys)
            m_sending = false;
        // Either may let go of this object.
        QPointer<AndroidEmulatorConnection> self(this);
        const QString error = status.isOk() ? QString() : describe(status, m_port);
        if (input.sent)
            input.sent(error);
        else if (!error.isEmpty())
            emit inputFailed(error);
        if (!self)
            return;
        if (!keys) {
            sendNext();
            return;
        }
        QTimer::singleShot(KeyGapMs, this, [this] {
            m_sending = false;
            sendNext();
        });
    });
}

void AndroidEmulatorConnection::shutDown()
{
    VmRunState state;
    state.setState(VmRunState::RunState::SHUTDOWN);
    QGrpcCallReply *reply = m_client->setVmState(state).release();
    reply->setParent(this);
    connect(reply, &QGrpcCallReply::finished, this, [this, reply](const QGrpcStatus &status) {
        reply->deleteLater();
        emit shutdownSent(status.isOk(), status.isOk() ? QString() : describe(status, m_port));
    });
}

void AndroidEmulatorConnection::finish()
{
    stopFrames();
    m_inputs.erase(std::remove_if(m_inputs.begin(), m_inputs.end(),
                                  [](const Input &input) { return input.kind != Input::Touch; }),
                   m_inputs.end());
    m_finishing = true;
    QTimer::singleShot(2000, this, &QObject::deleteLater);
    sendNext();
}

// ---- the AVDs -----------------------------------------------------------------------

// A boot() that runs: the emulator started, or found running, followed until
// its gRPC API says it booted.
struct AndroidEmulators::Boot
{
    qint64 pid = 0;              // 0 until known: one found running has its own
    int grpcPort = 0;            // the port it was given; 0 for one found running
    bool startedHere = false;
    QString log;                 // what it writes, for its last error
    QElapsedTimer started;
    std::unique_ptr<AndroidEmulatorConnection> probe;
    bool asking = false;         // a status call of `probe` waits
};

// A shutdown() that runs: the emulator asked to shut down, followed until
// its process has ended.
struct AndroidEmulators::Shutdown
{
    qint64 pid = 0;
    QElapsedTimer started;
    std::unique_ptr<AndroidEmulatorConnection> link;
    QString error;               // why the request was not taken, if it was not
};

AndroidEmulators::AndroidEmulators(QObject *parent)
    : QObject(parent)
{
    m_watch.setInterval(500);
    connect(&m_watch, &QTimer::timeout, this, &AndroidEmulators::watch);
}

AndroidEmulators::~AndroidEmulators() = default;

void AndroidEmulators::refresh()
{
    if (m_refreshing) {
        m_refreshAgain = true;
        return;
    }
    const AndroidSdk sdk = AndroidSdk::find();
    if (!sdk.error.isEmpty()) {
        m_refreshing = true;
        QMetaObject::invokeMethod(this, [this, error = sdk.error] { takeList({}, error); }, Qt::QueuedConnection);
        return;
    }
    m_refreshing = true;
    auto *process = new QProcess(this);
    process->setProgram(sdk.emulator);
    process->setArguments({QStringLiteral("-list-avds")});
    process->setStandardInputFile(QProcess::nullDevice());
    connect(process, &QProcess::finished, this, [this, process](int code, QProcess::ExitStatus exit) {
        process->deleteLater();
        // One name a line; anything else the emulator prints is no name.
        QStringList names;
        const QList<QByteArray> lines = process->readAllStandardOutput().split('\n');
        for (const QByteArray &line : lines) {
            const QString name = QString::fromUtf8(line).trimmed();
            if (validAvdName(name) && !names.contains(name))
                names.append(name);
        }
        QString error;
        if (names.isEmpty() && (exit != QProcess::NormalExit || code != 0))
            error = QStringLiteral("The emulator could not list the virtual devices: %1")
                        .arg(QString::fromUtf8(process->readAllStandardError()).trimmed());
        takeList(names, error);
    });
    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError failure) {
        // A program that never started has no finished() to come.
        if (failure != QProcess::FailedToStart)
            return;
        process->deleteLater();
        takeList({}, QStringLiteral("The emulator could not be run: %1").arg(process->errorString()));
    });
    process->start();
}

void AndroidEmulators::takeList(const QStringList &names, const QString &error)
{
    m_refreshing = false;
    QCollator collator;
    collator.setNumericMode(true);
    m_names = names;
    std::sort(m_names.begin(), m_names.end(),
              [&collator](const QString &a, const QString &b) { return collator.compare(a, b) < 0; });
    m_devices = withState(m_names);
    m_error = !m_names.isEmpty() ? QString()
              : !error.isEmpty() ? error
                                 : QStringLiteral("The Android SDK has no virtual device");
    m_setup = m_names.isEmpty() ? setupNow(error.isEmpty()) : QVariantMap();
    m_loaded = true;
    emit devicesChanged();
    if (m_refreshAgain) {
        m_refreshAgain = false;
        refresh();
    }
}

QVariantList AndroidEmulators::withState(const QStringList &names) const
{
    QSet<QString> running;
    for (const RunningEmulator &emulator : RunningEmulator::all())
        running.insert(emulator.avd);
    QVariantList devices;
    for (const QString &name : names) {
        QVariantMap entry;
        entry.insert(QStringLiteral("name"), name);
        entry.insert(QStringLiteral("running"), running.contains(name));
        entry.insert(QStringLiteral("starting"), m_boots.contains(name));
        const QSettings config(RunningEmulator::avdFolder(name) + QLatin1String("/config.ini"), QSettings::IniFormat);
        const qreal height = config.value(QStringLiteral("hw.lcd.height")).toInt();
        entry.insert(QStringLiteral("shape"),
                     height > 0 ? config.value(QStringLiteral("hw.lcd.width")).toInt() / height : 0.0);
        devices.append(entry);
    }
    return devices;
}

void AndroidEmulators::boot(const QString &avd)
{
    if (m_boots.contains(avd))
        return;   // the boot that runs answers
    auto fail = [this, avd](const QString &error) {
        QMetaObject::invokeMethod(this, [this, avd, error] { emit bootFinished(avd, false, error); },
                                  Qt::QueuedConnection);
    };
    if (!validAvdName(avd)) {
        fail(QStringLiteral("No virtual device is named %1").arg(avd));
        return;
    }
    auto boot = std::make_shared<Boot>();
    boot->started.start();
    const RunningEmulator running = RunningEmulator::find(avd);
    if (running.valid()) {
        boot->pid = running.pid;
    } else {
        const AndroidSdk sdk = AndroidSdk::find();
        if (!sdk.error.isEmpty()) {
            fail(sdk.error);
            return;
        }
        QSet<int> taken;
        for (const auto &other : std::as_const(m_boots))
            taken.insert(other->grpcPort);
        const int port = freeGrpcPort(taken);
        if (port == 0) {
            fail(QStringLiteral("No port was free for the emulator's gRPC API"));
            return;
        }
        boot->grpcPort = port;
        boot->startedHere = true;
        boot->log = QDir::temp().filePath(QStringLiteral("crtplus-android-%1.log").arg(avd));
        QFile::remove(boot->log);
        // No window: the pane shows the screen. Its gRPC API on `port`,
        // which listens on every address, so every call must bring the
        // token the emulator writes in its discovery file, which only this
        // user can read. No audio: the emulator would open the Mac's
        // microphone, asked for in CRT Plus's name.
        QProcess process;
        process.setProgram(sdk.emulator);
        // And the options an AI tool set for its next boot (setBootOptions).
        process.setArguments(QStringList{QStringLiteral("-avd"), avd, QStringLiteral("-no-window"),
                                         QStringLiteral("-grpc"), QString::number(port),
                                         QStringLiteral("-grpc-use-token"), QStringLiteral("-no-audio"),
                                         QStringLiteral("-no-boot-anim")}
                             + bootArguments(m_bootOptions.value(avd)));
        process.setStandardInputFile(QProcess::nullDevice());
        process.setStandardOutputFile(boot->log, QIODevice::Append);
        process.setStandardErrorFile(boot->log, QIODevice::Append);
        process.setWorkingDirectory(QDir::homePath());
        QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
        if (!environment.contains(QStringLiteral("ANDROID_HOME")) && !environment.contains(QStringLiteral("ANDROID_SDK_ROOT")))
            environment.insert(QStringLiteral("ANDROID_HOME"), sdk.root);
        process.setProcessEnvironment(environment);
        // Detached: it runs on its own, after the app quits too. Its pid is
        // the emulator's own (measured: the discovery file is named for it).
        qint64 pid = 0;
        if (!process.startDetached(&pid)) {
            fail(QStringLiteral("The emulator could not be started: %1").arg(process.errorString()));
            return;
        }
        boot->pid = pid;
    }
    m_boots.insert(avd, boot);
    m_devices = withState(m_names);
    emit devicesChanged();
    m_watch.start();
    watch();
}

void AndroidEmulators::shutdown(const QString &avd)
{
    if (m_shutdowns.contains(avd))
        return;
    auto shutdown = std::make_shared<Shutdown>();
    shutdown->started.start();
    const RunningEmulator running = RunningEmulator::find(avd);
    const std::shared_ptr<Boot> boot = m_boots.value(avd);
    if (running.valid()) {
        shutdown->pid = running.pid;
        if (running.needsJwt || running.grpcPort <= 0) {
            QMetaObject::invokeMethod(this, [this, avd] {
                emit shutdownFinished(avd, false, QStringLiteral("It was started by another tool, whose emulator "
                                                                 "CRT Plus cannot shut down: shut it down there"));
            }, Qt::QueuedConnection);
            return;
        }
        shutdown->link = std::make_unique<AndroidEmulatorConnection>(running.grpcPort, running.token);
        Shutdown *raw = shutdown.get();
        connect(shutdown->link.get(), &AndroidEmulatorConnection::shutdownSent, this,
                [raw](bool ok, const QString &error) { if (!ok) raw->error = error; });
        shutdown->link->shutDown();
    } else if (boot && boot->startedHere && alive(boot->pid)) {
        // Started here, its gRPC API not up yet: nothing on it to save.
        shutdown->pid = boot->pid;
        ::kill(pid_t(boot->pid), SIGTERM);
    } else {
        QMetaObject::invokeMethod(this, [this, avd] { emit shutdownFinished(avd, true, QString()); },
                                  Qt::QueuedConnection);
        return;
    }
    if (boot)
        finishBoot(avd, false, QStringLiteral("It was shut down"));
    m_shutdowns.insert(avd, shutdown);
    m_watch.start();
}

// Every half second while a boot or a shutdown runs.
void AndroidEmulators::watch()
{
    const QList<RunningEmulator> running = RunningEmulator::all();
    const QStringList booting = m_boots.keys();
    for (const QString &avd : booting) {
        const std::shared_ptr<Boot> boot = m_boots.value(avd);
        if (!boot)
            continue;
        if (!alive(boot->pid)) {
            forgetDiscoveryFile(boot->pid);
            const QString why = boot->startedHere ? lastError(boot->log) : QString();
            finishBoot(avd, false, why.isEmpty() ? QStringLiteral("The emulator ended") : QStringLiteral("The emulator ended: %1").arg(why));
            continue;
        }
        if (boot->started.elapsed() > BootTimeoutMs) {
            finishBoot(avd, false, QStringLiteral("%1 did not finish booting in %2 minutes")
                                       .arg(avd).arg(BootTimeoutMs / 60000));
            continue;
        }
        if (!boot->probe) {
            const auto it = std::find_if(running.cbegin(), running.cend(),
                                         [&](const RunningEmulator &e) { return e.pid == boot->pid; });
            if (it == running.cend())
                continue;   // its discovery file is not written yet
            if (it->needsJwt || it->grpcPort <= 0) {
                // Another tool's, whose API CRT Plus cannot use: it runs,
                // which is all a boot can say of it.
                finishBoot(avd, true, QString());
                continue;
            }
            boot->probe = std::make_unique<AndroidEmulatorConnection>(it->grpcPort, it->token);
            Boot *raw = boot.get();
            connect(boot->probe.get(), &AndroidEmulatorConnection::statusReceived, this,
                    [this, avd, raw](bool ok, const AndroidEmulatorConnection::Status &status, const QString &) {
                        raw->asking = false;
                        // Not up yet, or not booted: asked again next time.
                        if (ok && status.booted)
                            finishBoot(avd, true, QString());
                    });
        }
        if (!boot->asking) {
            boot->asking = true;
            boot->probe->requestStatus();
        }
    }
    const QStringList ending = m_shutdowns.keys();
    for (const QString &avd : ending) {
        const std::shared_ptr<Shutdown> shutdown = m_shutdowns.value(avd);
        if (!shutdown)
            continue;
        if (!alive(shutdown->pid)) {
            forgetDiscoveryFile(shutdown->pid);
            finishShutdown(avd, true, QString());
        } else if (shutdown->started.elapsed() > 90000) {
            finishShutdown(avd, false, shutdown->error.isEmpty() ? QStringLiteral("It did not shut down in 90 seconds")
                                                                 : shutdown->error);
        }
    }
    if (m_boots.isEmpty() && m_shutdowns.isEmpty())
        m_watch.stop();
}

void AndroidEmulators::finishBoot(const QString &avd, bool ok, const QString &error)
{
    const std::shared_ptr<Boot> boot = m_boots.take(avd);
    if (!boot)
        return;
    // Its probe may be answering now: let go of it from the event loop.
    if (boot->probe)
        boot->probe.release()->deleteLater();
    m_devices = withState(m_names);
    emit devicesChanged();
    emit bootFinished(avd, ok, error);
}

void AndroidEmulators::finishShutdown(const QString &avd, bool ok, const QString &error)
{
    const std::shared_ptr<Shutdown> shutdown = m_shutdowns.take(avd);
    if (!shutdown)
        return;
    if (shutdown->link)
        shutdown->link.release()->deleteLater();
    m_devices = withState(m_names);
    emit devicesChanged();
    emit shutdownFinished(avd, ok, error);
}

QString AndroidEmulators::serialOf(const QString &avd) const
{
    const RunningEmulator emulator = RunningEmulator::find(avd);
    return emulator.valid() && emulator.consolePort > 0 ? QStringLiteral("emulator-%1").arg(emulator.consolePort)
                                                         : QString();
}

void AndroidEmulators::setBootOptions(const QString &avd, const QVariantMap &options)
{
    if (!validAvdName(avd))
        return;
    if (options.isEmpty())
        m_bootOptions.remove(avd);
    else
        m_bootOptions.insert(avd, options);
}

QStringList AndroidEmulators::bootArguments(const QVariantMap &options)
{
    // Each checked again here, as they become options of a program: a
    // value out of range is left out, so the AVD's own applies.
    QStringList arguments;
    const int cores = options.value(QStringLiteral("cores")).toInt();
    if (cores >= 1 && cores <= 16)
        arguments << QStringLiteral("-cores") << QString::number(cores);
    const int memory = options.value(QStringLiteral("memory_mb")).toInt();
    if (memory >= 1024 && memory <= 16384)
        arguments << QStringLiteral("-memory") << QString::number(memory);
    static const QStringList gpus = {QStringLiteral("auto"), QStringLiteral("host"),
                                     QStringLiteral("swiftshader_indirect"), QStringLiteral("angle_indirect"),
                                     QStringLiteral("guest")};
    const QString gpu = options.value(QStringLiteral("gpu")).toString();
    if (gpus.contains(gpu))
        arguments << QStringLiteral("-gpu") << gpu;
    // Cold: the quick-boot snapshot is not loaded, the system boots from
    // the start. Without a snapshot saved, the next boot is cold as well.
    if (options.value(QStringLiteral("boot")).toString() == QLatin1String("cold"))
        arguments << QStringLiteral("-no-snapshot-load");
    if (options.contains(QStringLiteral("save_snapshot")) && !options.value(QStringLiteral("save_snapshot")).toBool())
        arguments << QStringLiteral("-no-snapshot-save");
    return arguments;
}

void AndroidEmulators::setAppearance(const QString &avd, const QString &appearance)
{
    m_appearances.emplace_back(avd, appearance);
    nextAppearance();
}

// The first appearance waiting, once the one before it is done.
void AndroidEmulators::nextAppearance()
{
    if (m_settingAppearance || m_appearances.empty())
        return;
    const QString avd = m_appearances.front().first;
    const QString appearance = m_appearances.front().second;
    m_appearances.pop_front();
    const auto finish = [this, avd, appearance](const QString &error) {
        m_settingAppearance = false;
        emit appearanceFinished(avd, appearance, error.isEmpty(), error);
        nextAppearance();
    };
    m_settingAppearance = true;
    const bool known = appearance == QLatin1String("dark") || appearance == QLatin1String("light");
    const RunningEmulator emulator = known ? RunningEmulator::find(avd) : RunningEmulator();
    if (!emulator.valid()) {
        const QString error = known ? QStringLiteral("%1 is not running").arg(avd)
                                    : QStringLiteral("An appearance is dark or light");
        QMetaObject::invokeMethod(this, [finish, error] { finish(error); }, Qt::QueuedConnection);
        return;
    }
    // The system's own dark theme, kept by the device until it is set again.
    runAndroidShell(this, emulator.consolePort,
                    appearance == QLatin1String("dark") ? QStringLiteral("cmd uimode night yes")
                                                        : QStringLiteral("cmd uimode night no"),
                    finish);
}
