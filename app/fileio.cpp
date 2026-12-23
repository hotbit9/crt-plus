#include "fileio.h"
#include "Filter.h"
#include <QStandardPaths>
#include <QMouseEvent>
#include <QQuickWindow>
#include <time.h>

FileIO::FileIO()
{
    m_gitDirty.setOnChanged([this](const QString &workTree) { emit gitDirtyChanged(workTree); });
}

bool FileIO::openPath(const QString &path)
{
    return Konsole::FilePathFilter::openPath(path);
}

bool FileIO::openInEditor(const QString &path, int line, int column, const QString &editorCommand)
{
    return Konsole::FilePathFilter::openInEditor(path, qMax(1, line), qMax(1, column), editorCommand);
}

bool FileIO::openFolder(const QString &path)
{
    return Konsole::FilePathFilter::openFolder(path);
}

QVariantMap FileIO::textTargetAt(const QString &line, int column, const QString &workDir, bool paths)
{
    int start = 0, end = 0;
    const QString url = Konsole::UrlFilter::urlAt(line, column, &start, &end);
    if (!url.isEmpty()) {
        return { { QStringLiteral("kind"), QStringLiteral("link") }, { QStringLiteral("text"), url },
                 { QStringLiteral("url"), Konsole::UrlFilter::urlToOpen(url).toString() },
                 { QStringLiteral("start"), start }, { QStringLiteral("end"), end } };
    }
    if (!paths)
        return QVariantMap();
    return lookOnThread([line, column, workDir] {
        Konsole::FilePathFilter::LinePath found;
        if (!Konsole::FilePathFilter::findPathInLine(line, column, workDir, true, found))
            return QVariantMap();
        return QVariantMap { { QStringLiteral("kind"), found.isDir ? QStringLiteral("folder") : QStringLiteral("file") },
                             { QStringLiteral("text"), found.text }, { QStringLiteral("path"), found.path },
                             { QStringLiteral("line"), found.line }, { QStringLiteral("column"), found.column },
                             { QStringLiteral("start"), found.start }, { QStringLiteral("end"), found.end } };
    });
}

QVariantMap FileIO::lookOnThread(std::function<QVariantMap()> look)
{
    if (m_pathLookup) {
        std::lock_guard<std::mutex> lock(m_pathLookup->mutex);
        if (!m_pathLookup->done) return QVariantMap();
    }
    m_pathLookup.reset();
    const auto lookup = std::make_shared<PathLookup>();
    try {
        std::thread([lookup, look = std::move(look)] {
            QVariantMap found = look();
            std::lock_guard<std::mutex> lock(lookup->mutex);
            lookup->found = std::move(found);
            lookup->done = true;
            lookup->finished.notify_all();
        }).detach();
    } catch (const std::system_error &) {
        // No thread to be had: nothing found, rather than a look on this thread.
        return QVariantMap();
    }
    std::unique_lock<std::mutex> lock(lookup->mutex);
    if (!lookup->finished.wait_for(lock, std::chrono::milliseconds(kPathLookupWaitMs),
                                   [&lookup] { return lookup->done; })) {
        m_pathLookup = lookup;
        return QVariantMap();
    }
    return lookup->found;
}

// Reject paths outside the user's home directory to prevent misuse
static bool isPathAllowed(const QString& path) {
    if (path.isEmpty())
        return false;
    QString home = QStandardPaths::writableLocation(QStandardPaths::HomeLocation);
    return !home.isEmpty() && path.startsWith(home);
}

bool FileIO::write(const QString& sourceUrl, const QString& data) {
    if (sourceUrl.isEmpty())
        return false;

    QUrl url(sourceUrl);
    QString path = url.toLocalFile();
    if (!isPathAllowed(path))
        return false;

    QFile file(path);
    if (!file.open(QFile::WriteOnly | QFile::Truncate))
        return false;

    QTextStream out(&file);
    out << data;
    file.close();
    return true;
}

QString FileIO::read(const QString& sourceUrl) {
    if (sourceUrl.isEmpty())
        return "";

    QUrl url(sourceUrl);
    QString path = url.toLocalFile();
    if (!isPathAllowed(path))
        return "";

    QFile file(path);
    if (!file.open(QFile::ReadOnly))
        return "";

    QTextStream in(&file);
    QString result = in.readAll();

    file.close();

    return result;
}

void FileIO::sendHeldClick(QQuickItem *item, const QString &kind, const QPointF &scenePos)
{
    QQuickWindow *window = item ? item->window() : nullptr;
    if (!window)
        return;
    QEvent::Type type;
    Qt::MouseButtons buttons = Qt::LeftButton;
    if (kind == QLatin1String("press")) {
        type = QEvent::MouseButtonPress;
    } else if (kind == QLatin1String("doubleClick")) {
        type = QEvent::MouseButtonDblClick;
    } else if (kind == QLatin1String("move")) {
        type = QEvent::MouseMove;
    } else if (kind == QLatin1String("release")) {
        type = QEvent::MouseButtonRelease;
        buttons = Qt::NoButton;
    } else {
        return;
    }
    QMouseEvent event(type, scenePos, scenePos, window->mapToGlobal(scenePos),
                      type == QEvent::MouseMove ? Qt::NoButton : Qt::LeftButton, buttons, Qt::AltModifier);
    // The Mac's time, as Qt stamps its events (the NSEvent's, the system's
    // uptime): a text area takes a press timed 0 for a triple click's third.
    event.setTimestamp(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000);
    QCoreApplication::sendEvent(window, &event);
}
