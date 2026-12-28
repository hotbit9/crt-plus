// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "aiuses.h"
#include "aisessionlookup.h"
#include "gitbranch.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSettings>
#include <QUrl>

namespace {

// How far back a transcript is read at first, and at most when it grew since.
constexpr qint64 kTailBytes = 1024 * 1024;
// How long an action that ended is told, and a transcript nobody asks for kept.
constexpr qint64 kKeptMs = 60 * 1000;
constexpr qsizetype kDetailMax = 80;
// How far back a transcript is searched for the shells left running, and for a
// pull request.
constexpr qint64 kShellTailBytes = 32 * 1024 * 1024;

QString shortened(const QString &text)
{
    return text.simplified().left(kDetailMax);
}

// What `command` does, on one line: from its first part that does more than
// make ready for it (a folder gone to, variables, the shell's options, a
// comment), or from its start when there is none.
QString doneBy(const QString &command)
{
    static const QString word = QStringLiteral("(?:\"(?:\\\\.|[^\"\\\\])*\"|'[^']*'|\\$\\((?:[^()]|\\([^()]*\\))*\\)|\\\\.|[^\\s;&|<>\"'\\\\])*+");
    static const QRegularExpression ready(
        QStringLiteral("^(?:\\s+|#[^\\n]*(?:\\n|$)"
                       "|(?:cd(?:[ \\t]+%1)?|(?:export[ \\t]+)?\\w+=%1(?:[ \\t]+\\w+=%1)*|export[ \\t]+\\w+|set[ \\t]+[-+][^\\n;&|]*+)"
                       "[ \\t]*(?:;|&&|\\n|$))+").arg(word));
    const QString start = command.trimmed();
    const QString does = start.mid(ready.match(start).capturedLength());
    return shortened((does.isEmpty() ? start : does).section(QLatin1Char('\n'), 0, 0));
}

// The site of a web address: no user, password, path or query.
QString siteOf(const QString &address)
{
    return QUrl(address).host();
}

bool isLocalSite(const QString &site)
{
    return site.isEmpty() || site == QLatin1String("localhost") || site.startsWith(QLatin1String("127."))
           || site == QLatin1String("::1") || site == QLatin1String("0.0.0.0");
}

// Whether `site`'s pages are of repositories, by their owner and name.
bool isGitSite(const QString &site)
{
    return site == QLatin1String("github.com") || site == QLatin1String("gitlab.com") || site == QLatin1String("bitbucket.org");
}

// The name Xcode gives the simulator with the id in `command`; "" for none.
QString simulatorNamedIn(const QString &command)
{
    static const QRegularExpression udid(QStringLiteral("[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}"));
    auto it = udid.globalMatch(command);
    while (it.hasNext()) {
        const QString plist = QDir::homePath() + QStringLiteral("/Library/Developer/CoreSimulator/Devices/")
                              + it.next().captured().toUpper() + QStringLiteral("/device.plist");
        if (QFileInfo(plist).isFile())
            return QSettings(plist, QSettings::NativeFormat).value(QStringLiteral("name")).toString();
    }
    return QString();
}

// `command` without the text of its here-documents.
QString withoutTexts(QString command)
{
    static const QRegularExpression heredoc(QStringLiteral("<<-?[ \\t]*(['\"]?)(\\w+)\\1([^\\n]*)\\n(?:.*?\\n)?\\s*\\2(?=\\n|$)"),
                                            QRegularExpression::DotMatchesEverythingOption);
    return command.replace(heredoc, QStringLiteral("\\3\n"));
}

// `command` without what is in its quotes and here-documents: text that only
// names a program does not run it.
QString unquoted(const QString &command)
{
    static const QRegularExpression quotes(QStringLiteral("'[^']*'|\"(?:\\\\.|[^\"\\\\])*\""),
                                           QRegularExpression::DotMatchesEverythingOption);
    return withoutTexts(command).replace(quotes, QStringLiteral("''"));
}

// One command of a line of them: its words, their quotes gone, and the file its
// output goes to, "" for none.
struct ShellCommand {
    QStringList words;
    QString output;
};

// The commands in `line`, in order, those in $( ) among them. No variable or
// pattern is worked out.
QList<ShellCommand> commandsOf(const QString &line)
{
    enum Next { Word, Output, Ignored };   // what the word being read is
    QList<ShellCommand> commands{ShellCommand()};
    const QString text = withoutTexts(line);
    const qsizetype size = text.size();
    QString word;
    Next next = Word;
    const auto endWord = [&] {
        if (word.isEmpty())
            return;
        if (next == Word)
            commands.last().words << word;
        else if (next == Output)
            commands.last().output = word;
        word.clear();
        next = Word;
    };
    for (qsizetype i = 0; i < size; ++i) {
        const QChar c = text[i];
        if (c == QLatin1Char('\\')) {
            if (++i < size && text[i] != QLatin1Char('\n'))
                word += text[i];
        } else if (c == QLatin1Char('\'') || c == QLatin1Char('"')) {
            for (++i; i < size && text[i] != c; ++i) {
                if (text[i] == QLatin1Char('\\') && c == QLatin1Char('"') && i + 1 < size)
                    ++i;
                word += text[i];
            }
        } else if (c == QLatin1Char('>') || (c == QLatin1Char('&') && i + 1 < size && text[i + 1] == QLatin1Char('>'))) {
            // Of the output, not of the errors alone ("2>") nor into another
            // stream (">&1").
            static const QRegularExpression number(QStringLiteral("^\\d+$"));
            const bool numbered = number.match(word).hasMatch(), errors = numbered && word != QLatin1String("1");
            if (numbered)
                word.clear();
            endWord();
            next = errors ? Ignored : Output;
            while (i + 1 < size && (text[i + 1] == QLatin1Char('>') || text[i + 1] == QLatin1Char('|')))
                ++i;
            if (i + 1 < size && text[i + 1] == QLatin1Char('&')) {
                next = Ignored;
                ++i;
            }
        } else if (c == QLatin1Char('<')) {
            endWord();
            next = Ignored;
        } else if (c == QLatin1Char('#') && word.isEmpty()) {
            while (i + 1 < size && text[i + 1] != QLatin1Char('\n'))
                ++i;
        } else if (QStringLiteral(";|&()`\n").contains(c)) {
            endWord();
            next = Word;
            commands << ShellCommand();
        } else if (c.isSpace()) {
            endWord();
        } else {
            word += c;
        }
    }
    endWord();
    return commands;
}

// The name of the file at `path` as a command has it; "" for a folder's "." or
// "..", a device's, a number, as an option's value is, or one only the shell
// can tell.
QString fileNameOf(const QString &path)
{
    static const QRegularExpression unknown(QStringLiteral("^\\.*$|^\\d+$|[$*?{}]"));
    const QString name = path.section(QLatin1Char('/'), -1, -1, QString::SectionSkipEmpty);
    return path.startsWith(QLatin1String("/dev/")) || unknown.match(name).hasMatch() ? QString() : shortened(name);
}

// Whether `command` runs one of `programs` ("grep|rg"): the first word of a
// command, after variables set for it, a path, or a program that runs another.
// One fed by a pipe reads that and nothing else, unless `piped`.
bool runs(const QString &command, const QString &programs, bool piped)
{
    const QRegularExpression at(QStringLiteral("(?:^|[;\\n(&]|\\|\\||%1\\bxargs\\s+(?:-\\S+\\s+)*|\\bgit\\s+)"
                                               "\\s*(?:(?:\\w+=\\S*|sudo|time|xcrun|command|then|do|if)\\s+)*"
                                               "(?:[^\\s;|&]*/)?(?:%2)(?=\\s|$)")
                                    .arg(piped ? QStringLiteral("\\||") : QString(), programs));
    return at.match(command).hasMatch();
}

// `path` from the root, as a command run in `cwd` means it; as it is written
// where only the shell can tell.
QString pathFrom(const QString &cwd, const QString &path)
{
    if (path.contains(QLatin1Char('$')) || path.startsWith(QLatin1Char('~')))
        return path;
    return QDir::cleanPath(QDir(cwd).filePath(path));
}

// The program `command` runs, by its name, its arguments left in `command`:
// after variables set for it and the programs that run another. "" for none.
QString takeProgram(ShellCommand &command)
{
    static const QRegularExpression before(QStringLiteral("^(?:\\w+=.*|sudo|time|command|then|do|if)$"),
                                           QRegularExpression::DotMatchesEverythingOption);
    while (!command.words.isEmpty() && before.match(command.words.first()).hasMatch())
        command.words.removeFirst();
    return command.words.isEmpty() ? QString() : command.words.takeFirst().section(QLatin1Char('/'), -1);
}

bool isOption(const QString &word)
{
    return word.startsWith(QLatin1Char('-'));
}

// The folder `path` is in, the home folder as "~".
QString folderOf(const QString &path)
{
    const QString folder = path.contains(QLatin1Char('/')) ? QFileInfo(path).path() : QString();
    const QString home = QDir::homePath();
    return folder == home || folder.startsWith(home + QLatin1Char('/')) ? QLatin1Char('~') + folder.mid(home.size()) : folder;
}

} // namespace

AiUses::AiUses(QObject *parent)
    : QObject(parent)
{
    m_reader.setMaxThreadCount(1);
}

AiUses::~AiUses()
{
    m_reader.clear();
    m_reader.waitForDone();
}

void AiUses::read(int requestId, const QStringList &sessions)
{
    m_reader.start([this, requestId, sessions] {
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        QVariantMap told;
        for (const QString &session : sessions) {
            Followed &followed = m_followed[session];
            followed.readMs = now;
            if (followed.path.isEmpty())
                followed.path = AiSessionLookup::transcriptOf(QStringLiteral("claude"), session);
            follow(followed);
            followed.uses.removeIf([now](const Use &use) { return use.endedAt > 0 && now - use.endedAt >= kKeptMs; });
            QVariantList uses;
            for (const Use &use : std::as_const(followed.uses))
                uses.append(QVariantMap{{QStringLiteral("kind"), use.kind}, {QStringLiteral("name"), use.name},
                                        {QStringLiteral("act"), use.act}, {QStringLiteral("detail"), use.detail},
                                        {QStringLiteral("folder"), use.folder}, {QStringLiteral("path"), use.path},
                                        {QStringLiteral("endedAt"), double(use.endedAt)}});
            told.insert(session, uses);
        }
        m_followed.removeIf([now](const QHash<QString, Followed>::iterator &it) { return now - it.value().readMs >= kKeptMs; });
        QMetaObject::invokeMethod(this, [this, requestId, told] { emit usesRead(requestId, told); },
                                  Qt::QueuedConnection);
    });
}

void AiUses::readShells(int requestId, const QString &session)
{
    m_reader.start([this, requestId, session] {
        const QStringList shells = shellsOf(session);
        QMetaObject::invokeMethod(this, [this, requestId, shells] { emit shellsRead(requestId, shells); },
                                  Qt::QueuedConnection);
    });
}

void AiUses::readPullRequest(int requestId, const QString &session)
{
    m_reader.start([this, requestId, session] {
        if (m_pull.session != session || m_pull.path.isEmpty())
            m_pull = PullRequest{session, AiSessionLookup::transcriptOf(QStringLiteral("claude"), session), 0, {}, {}, {}, {}};
        follow(m_pull);
        QMetaObject::invokeMethod(this, [this, requestId, url = m_pull.url, branch = m_pull.branch] { emit pullRequestRead(requestId, url, branch); },
                                  Qt::QueuedConnection);
    });
}

// Read the whole lines written since the last time for a pull request opened:
// one Claude Code says is the session's ("pr-link"), or the page "gh pr create"
// answers with.
void AiUses::follow(PullRequest &pull)
{
    QFile file(pull.path);
    if (pull.path.isEmpty() || !file.open(QIODevice::ReadOnly) || file.size() == pull.at)
        return;
    if (file.size() < pull.at)
        pull.at = 0;
    pull.at = qMax(pull.at, file.size() - kShellTailBytes);
    if (!file.seek(pull.at))
        return;
    const QByteArray data = file.readAll();
    static const QRegularExpression page(QStringLiteral("https://[\\w.-]+/[\\w.-]+/[\\w.-]+/pull/\\d+"));
    // The branch told last before `end`.
    const auto branchBefore = [&data, &pull](qsizetype end) {
        static const QByteArray key("\"gitBranch\":\"");
        const qsizetype at = end > 0 ? data.lastIndexOf(key, end - 1) : -1, start = at + key.size();
        return at < 0 ? pull.lastBranch : QString::fromUtf8(data.mid(start, data.indexOf('"', start) - start));
    };
    qsizetype from = 0;
    for (qsizetype end; (end = data.indexOf('\n', from)) >= 0; from = end + 1) {
        const QByteArrayView line = QByteArrayView(data).sliced(from, end - from);
        const bool said = line.contains("\"pr-link\""), opens = line.contains("gh pr create");
        if (!said && !opens && (pull.calls.isEmpty() || !line.contains("\"tool_result\"")))
            continue;
        const QJsonObject r = QJsonDocument::fromJson(line.toByteArray()).object();
        if (r.value(QStringLiteral("type")).toString() == QLatin1String("pr-link")) {
            const QString url = page.match(r.value(QStringLiteral("prUrl")).toString()).captured();
            if (url.isEmpty() || url == pull.url)
                continue;
            // It tells no branch: that of the line before it that does.
            pull.url = url;
            pull.branch = branchBefore(from);
            continue;
        }
        for (const QJsonValue &value : r.value(QStringLiteral("message")).toObject().value(QStringLiteral("content")).toArray()) {
            const QJsonObject block = value.toObject();
            const QString type = block.value(QStringLiteral("type")).toString();
            if (type == QLatin1String("tool_use")
                && runs(unquoted(block.value(QStringLiteral("input")).toObject().value(QStringLiteral("command")).toString()), QStringLiteral("gh\\s+pr\\s+create"), false)) {
                pull.calls << block.value(QStringLiteral("id")).toString();
            } else if (type == QLatin1String("tool_result") && pull.calls.removeOne(block.value(QStringLiteral("tool_use_id")).toString())) {
                // Its text, or the texts it is made of.
                const QJsonValue content = block.value(QStringLiteral("content"));
                QString text = content.toString();
                for (const QJsonValue &part : content.toArray())
                    text += part.toObject().value(QStringLiteral("text")).toString() + QLatin1Char('\n');
                if (const QString url = page.match(text).captured(); !url.isEmpty()) {
                    pull.url = url;
                    pull.branch = r.value(QStringLiteral("gitBranch")).toString();
                }
            }
        }
    }
    pull.lastBranch = branchBefore(from);
    pull.at += from;
}

QStringList AiUses::shellsOf(const QString &session)
{
    const QString path = AiSessionLookup::transcriptOf(QStringLiteral("claude"), session);
    QFile file(path);
    if (path.isEmpty() || !file.open(QIODevice::ReadOnly) || !file.seek(qMax<qint64>(0, file.size() - kShellTailBytes)))
        return {};
    const QByteArray data = file.readAll();

    struct Shell {
        QString task;
        QByteArray call;   // the tool call that started it
        QString does;
    };
    QList<Shell> shells;
    // A shell goes with the process that ran it: one started before this one
    // is no more, its end told or not.
    const qint64 sinceMs = AiSessionLookup::claudeStartedMs(session);
    const auto ended = [&shells](const QString &task) { shells.removeIf([&task](const Shell &shell) { return shell.task == task; }); };
    const auto eachLine = [&data](const auto &read) {
        for (qsizetype from = 0, end; from < data.size(); from = end + 1) {
            end = data.indexOf('\n', from);
            if (end < 0)
                end = data.size();
            read(QByteArrayView(data).sliced(from, end - from));
        }
    };
    const auto parsed = [](QByteArrayView line) { return QJsonDocument::fromJson(line.toByteArray()).object(); };

    eachLine([&](QByteArrayView line) {
        const bool notified = line.contains("<task-notification>");
        const bool result = line.contains("\"toolUseResult\":{")
            && (line.contains("\"backgroundTaskId\"") || line.contains("\"task_id\""));
        if (!notified && !result)
            return;
        const QJsonObject r = parsed(line);
        const QString type = r.value(QStringLiteral("type")).toString();
        if (type == QLatin1String("queue-operation")) {
            static const QRegularExpression end(QStringLiteral("^<task-notification>\\s*<task-id>([^<]+)</task-id>.*<status>"),
                                                QRegularExpression::DotMatchesEverythingOption);
            if (const auto m = end.match(r.value(QStringLiteral("content")).toString()); m.hasMatch())
                ended(m.captured(1));
            return;
        }
        const QJsonObject outcome = r.value(QStringLiteral("toolUseResult")).toObject();
        if (type != QLatin1String("user") || outcome.isEmpty())
            return;
        // TaskStop's result; one that failed is no object.
        if (const QString task = outcome.value(QStringLiteral("task_id")).toString(); !task.isEmpty())
            ended(task);
        const QString task = outcome.value(QStringLiteral("backgroundTaskId")).toString();
        const qint64 when = QDateTime::fromString(r.value(QStringLiteral("timestamp")).toString(), Qt::ISODateWithMs)
                                .toMSecsSinceEpoch();
        if (task.isEmpty() || when < sinceMs)
            return;
        for (const QJsonValue &block : r.value(QStringLiteral("message")).toObject().value(QStringLiteral("content")).toArray())
            if (const QString call = block.toObject().value(QStringLiteral("tool_use_id")).toString(); !call.isEmpty())
                shells.append({task, call.toUtf8(), QString()});
    });
    if (shells.isEmpty())
        return {};
    eachLine([&](QByteArrayView line) {
        if (!line.contains("\"tool_use\""))
            return;
        for (Shell &shell : shells) {
            if (!shell.does.isEmpty() || !line.contains(shell.call))
                continue;
            for (const QJsonValue &value : parsed(line).value(QStringLiteral("message")).toObject().value(QStringLiteral("content")).toArray()) {
                const QJsonObject block = value.toObject(), input = block.value(QStringLiteral("input")).toObject();
                if (block.value(QStringLiteral("id")).toString().toUtf8() != shell.call)
                    continue;
                shell.does = shortened(input.value(QStringLiteral("description")).toString());
                if (shell.does.isEmpty())
                    shell.does = doneBy(input.value(QStringLiteral("command")).toString());
            }
        }
    });
    QStringList told;
    for (const Shell &shell : std::as_const(shells))
        if (!shell.does.isEmpty())
            told << shell.does;
    return told;
}

// Read what was written to the transcript since the last time: its whole
// lines, one still being written left for the next.
void AiUses::follow(Followed &followed)
{
    QFile file(followed.path);
    if (followed.path.isEmpty() || !file.open(QIODevice::ReadOnly)) {
        followed = Followed{QString(), -1, followed.readMs, {}};
        return;
    }
    const qint64 size = file.size();
    if (size == followed.at)
        return;
    // Not read yet, written anew, or grown by more than is looked through.
    const bool afresh = followed.at < 0 || size < followed.at || size - followed.at > kTailBytes;
    if (afresh) {
        followed.uses.clear();
        followed.at = qMax<qint64>(0, size - kTailBytes);
    }
    if (!file.seek(followed.at))
        return;
    const QByteArray data = file.read(size - followed.at);
    qsizetype from = afresh && followed.at > 0 ? data.indexOf('\n') + 1 : 0;   // a line cut at the start
    for (qsizetype end; (end = data.indexOf('\n', from)) >= 0; from = end + 1)
        record(data.mid(from, end - from), followed.uses);
    followed.at += from;
}

void AiUses::record(const QByteArray &line, QList<Use> &uses)
{
    if (!line.contains("\"tool_use\"") && !line.contains("\"type\":\"user\""))
        return;
    const QJsonObject r = QJsonDocument::fromJson(line).object();
    const QString type = r.value(QStringLiteral("type")).toString();
    const QJsonValue content = r.value(QStringLiteral("message")).toObject().value(QStringLiteral("content"));
    const qint64 when = QDateTime::fromString(r.value(QStringLiteral("timestamp")).toString(), Qt::ISODateWithMs)
                            .toMSecsSinceEpoch();
    const QJsonArray blocks = content.toArray();
    if (type == QLatin1String("assistant")) {
        for (const QJsonValue &value : blocks) {
            const QJsonObject block = value.toObject();
            const QString tool = block.value(QStringLiteral("name")).toString();
            // An agent of its own is no action: it asks the tool's service too.
            if (block.value(QStringLiteral("type")).toString() != QLatin1String("tool_use")
                || tool == QLatin1String("Agent") || tool == QLatin1String("Task"))
                continue;
            Use use;
            useOf(tool, block.value(QStringLiteral("input")).toObject().toVariantMap(),
                  r.value(QStringLiteral("cwd")).toString(), use);
            use.call = block.value(QStringLiteral("id")).toString();
            uses.append(use);
        }
    } else if (type == QLatin1String("user")) {
        bool results = false;
        for (const QJsonValue &value : blocks) {
            const QJsonObject block = value.toObject();
            if (block.value(QStringLiteral("type")).toString() != QLatin1String("tool_result"))
                continue;
            results = true;
            const QString call = block.value(QStringLiteral("tool_use_id")).toString();
            for (Use &use : uses)
                if (use.call == call && use.endedAt == 0)
                    use.endedAt = when;
        }
        // Another prompt: what went on before it has ended, told or not, as
        // when the tool was quit during it.
        if (!results)
            for (Use &use : uses)
                if (use.endedAt == 0)
                    use.endedAt = when;
    }
}

void AiUses::useFile(const QString &path, const QString &name, Use &use)
{
    use.detail = name;
    use.folder = folderOf(path);
    const QString whole = path.startsWith(QLatin1String("~/")) ? QDir::homePath() + path.mid(1) : path;
    if (QDir::isAbsolutePath(whole) && !whole.contains(QLatin1Char('$')))
        use.path = whole;
}

// What the action `tool` with `input` uses, `use` left as it is for nothing a
// card is of.
// CRT Plus's own pages and simulators have cards already, their panes'.
void AiUses::useOf(const QString &tool, const QVariantMap &input, const QString &cwd, Use &use)
{
    const auto given = [&input](const char *name) { return input.value(QLatin1String(name)).toString(); };
    if (tool == QLatin1String("WebSearch") || tool == QLatin1String("WebFetch")) {
        if (isGitSite(siteOf(given("url"))) && useGit(given("url"), QString(), use))
            return;
        use.kind = QStringLiteral("web");
        use.detail = tool == QLatin1String("WebSearch") ? shortened(given("query")) : siteOf(given("url"));
        return;
    }
    if (tool.startsWith(QLatin1String("mcp__github__"))) {
        use.kind = QStringLiteral("git");
        use.name = QStringLiteral("GitHub");
        return;
    }
    if (tool.startsWith(QLatin1String("mcp__claude-in-chrome__"))) {
        use.kind = QStringLiteral("web");
        use.detail = siteOf(given("url"));
        return;
    }
    if (tool == QLatin1String("Grep") || tool == QLatin1String("Glob")) {
        use.kind = QStringLiteral("files");
        use.detail = shortened(given("pattern"));
        return;
    }
    const bool reads = tool == QLatin1String("Read");
    if (reads || tool == QLatin1String("Edit") || tool == QLatin1String("MultiEdit") || tool == QLatin1String("Write")
        || tool == QLatin1String("NotebookEdit")) {
        use.kind = QStringLiteral("files");
        use.act = reads ? QStringLiteral("read") : QStringLiteral("write");
        const QString path = given(tool == QLatin1String("NotebookEdit") ? "notebook_path" : "file_path");
        useFile(path, shortened(QFileInfo(path).fileName()), use);
        return;
    }
    if (tool == QLatin1String("Bash"))
        useOfCommand(given("command"), cwd, use);
}

bool AiUses::useGit(const QString &url, const QString &action, Use &use)
{
    // scheme://[user@]host[:port]/path, or as ssh has it, [user@]host:path.
    static const QRegularExpression parts(QStringLiteral("^(?:[\\w+.-]+://(?:[^@/]*@)?([^/:?#]+)(?::\\d+)?(?:/|$)|(?:[^@/]*@)?([^:/]+):)([^?#]*)"));
    const QRegularExpressionMatch match = parts.match(url);
    if (!match.hasMatch())
        return false;
    const QString host = (match.captured(1) + match.captured(2)).toLower(), known = GitBranch::hostOfUrl(url);
    const bool github = known == QLatin1String("github"), page = action.isEmpty();
    use.kind = QStringLiteral("git");
    use.name = github ? QStringLiteral("GitHub") : known == QLatin1String("bitbucket") ? QStringLiteral("Bitbucket")
               : host.contains(QLatin1String("gitlab")) ? QStringLiteral("GitLab") : host;
    // The owner and the name: a page's path starts with them, a repository's
    // ends with them.
    const QStringList path = match.captured(3).split(QLatin1Char('/'), Qt::SkipEmptyParts);
    QString repository = (page ? path.first(qMin<qsizetype>(2, path.size())) : path.last(qMin<qsizetype>(2, path.size()))).join(QLatin1Char('/'));
    if (repository.endsWith(QLatin1String(".git")))
        repository.chop(4);
    use.detail = shortened(action + QLatin1Char(' ') + repository);
    return true;
}

// The first command of `command` that asks a git server: git's own that do,
// or GitHub's and GitLab's tools. The server is read from the repository's
// settings; one that cannot be told goes without a name.
bool AiUses::useOfGit(const QString &command, QString cwd, Use &use)
{
    static const QStringList asking{QStringLiteral("push"), QStringLiteral("pull"), QStringLiteral("fetch"),
                                    QStringLiteral("clone"), QStringLiteral("ls-remote")};
    static const QStringList local{QStringLiteral("alias"), QStringLiteral("completion"), QStringLiteral("config"), QStringLiteral("help"), QStringLiteral("version")};
    static const QRegularExpression verb(QStringLiteral("^[a-z][a-z-]*$"));
    const auto goTo = [](const QString &from, const QString &folder) {
        return folder.startsWith(QLatin1String("~/")) ? QDir::homePath() + folder.mid(1) : pathFrom(from, folder);
    };
    for (ShellCommand each : commandsOf(command)) {
        const QString program = takeProgram(each);
        QStringList &words = each.words;
        if (program == QLatin1String("cd")) {
            words.removeIf(isOption);
            if (!words.isEmpty())
                cwd = goTo(cwd, words.first());
        } else if (program == QLatin1String("gh") || program == QLatin1String("glab")) {
            if (words.isEmpty() || !verb.match(words.first()).hasMatch() || local.contains(words.first()))
                continue;
            use.kind = QStringLiteral("git");
            use.name = program == QLatin1String("gh") ? QStringLiteral("GitHub") : QStringLiteral("GitLab");
            use.detail = words.size() > 1 && verb.match(words.at(1)).hasMatch() ? words.at(0) + QLatin1Char(' ') + words.at(1) : words.at(0);
            return true;
        } else if (program == QLatin1String("git")) {
            QString folder = cwd;
            while (!words.isEmpty() && isOption(words.first())) {
                const QString option = words.takeFirst();
                if ((option == QLatin1String("-C") || option == QLatin1String("-c")) && !words.isEmpty()) {
                    const QString value = words.takeFirst();
                    if (option == QLatin1String("-C"))
                        folder = goTo(folder, value);
                }
            }
            if (words.isEmpty() || !asking.contains(words.first()))
                continue;
            const QString action = words.takeFirst();
            words.removeIf(isOption);
            // An address given, else the remote named, else the one it follows.
            const bool clones = action == QLatin1String("clone");
            for (const QString &word : std::as_const(words)) {
                if (useGit(word, action, use))
                    return true;
                if (!clones)
                    break;
            }
            GitBranchCache repositories;
            QString url = clones || words.isEmpty() ? QString() : repositories.urlOf(folder, words.first());
            if (url.isEmpty() && !clones)
                url = repositories.urlOf(folder);
            if (clones || !url.isEmpty()) {
                if (useGit(url, action, use))
                    return true;
                continue;   // on this Mac
            }
            use.kind = QStringLiteral("git");
            use.detail = action;
            return true;
        }
    }
    return false;
}

// What a shell command uses: a device before a git server, that before the
// web, the web before files, a search in them before one written, and that
// before one read.
void AiUses::useOfCommand(const QString &command, const QString &cwd, Use &use)
{
    const QString bare = unquoted(command);
    const bool simulator = runs(bare, QStringLiteral("simctl"), true);
    static const QRegularExpression destination(QStringLiteral("-destination\\s+(['\"]?)([^'\"\\n]*(?:iOS|name=i)[^'\"\\n]*)\\1"));
    const QRegularExpressionMatch built = runs(bare, QStringLiteral("xcodebuild"), false) ? destination.match(command)
                                                                                         : QRegularExpressionMatch();
    if (simulator || (built.hasMatch() && !built.captured(2).contains(QLatin1String("generic/")))) {
        static const QRegularExpression named(QStringLiteral("name=([^,]+)"));
        use.kind = QStringLiteral("device");
        use.name = simulatorNamedIn(command);
        if (use.name.isEmpty() && built.hasMatch())
            use.name = shortened(named.match(built.captured(2)).captured(1));
        return;
    }
    if (runs(bare, QStringLiteral("devicectl"), true)) {
        use.kind = QStringLiteral("device");
        use.name = QStringLiteral("iPhone or iPad");
        return;
    }
    if (runs(bare, QStringLiteral("adb"), true)) {
        use.kind = QStringLiteral("device");
        use.name = QStringLiteral("Android");
        return;
    }
    if (useOfGit(command, cwd, use))
        return;
    if (runs(bare, QStringLiteral("curl|wget"), true)) {
        static const QRegularExpression address(QStringLiteral("https?://[^\\s'\"]+"));
        const QString url = address.match(command).captured(), site = siteOf(url);
        if (isGitSite(site) && useGit(url, QString(), use))
            return;
        if (!isLocalSite(site)) {
            use.kind = QStringLiteral("web");
            use.detail = site;
            return;
        }
    }
    const bool searches = runs(bare, QStringLiteral("grep|egrep|fgrep|rg|ag|find|fd|mdfind|locate"), false);
    if (searches)
        use.kind = QStringLiteral("files");
    useOfFiles(command, searches, cwd, use);
}

// The file a shell command writes, else the one it reads, or for one that
// `searches`, the one searched: by its output and by the programs that take a
// file last.
void AiUses::useOfFiles(const QString &command, bool searches, QString cwd, Use &use)
{
    static const QStringList searchers{QStringLiteral("grep"), QStringLiteral("egrep"), QStringLiteral("fgrep"), QStringLiteral("rg"), QStringLiteral("ag")};
    static const QStringList readers{QStringLiteral("cat"), QStringLiteral("head"), QStringLiteral("tail"), QStringLiteral("less"), QStringLiteral("nl")};
    static const QStringList scripted{QStringLiteral("sed"), QStringLiteral("awk")};   // what to do comes before the file
    QString searched, written, read;   // their paths
    const auto keep = [&cwd](QString &first, const QString &path) {
        if (first.isEmpty() && !fileNameOf(path).isEmpty())
            first = pathFrom(cwd, path);
    };
    for (ShellCommand each : commandsOf(command)) {
        keep(written, each.output);
        const QString program = takeProgram(each);
        const bool inPlace = program == QLatin1String("sed") && !each.words.filter(QRegularExpression(QStringLiteral("^-i"))).isEmpty();
        each.words.removeIf(isOption);
        const bool second = each.words.size() > 1;
        if (program == QLatin1String("cd") && !each.words.isEmpty())
            cwd = pathFrom(cwd, each.words.first());
        if (searchers.contains(program) && second)
            keep(searched, each.words.last());
        else if ((program == QLatin1String("tee") && !each.words.isEmpty()) || (inPlace && second))
            keep(written, each.words.last());
        else if ((readers.contains(program) && !each.words.isEmpty()) || (scripted.contains(program) && second))
            keep(read, each.words.last());
    }
    const QString path = searches ? searched : written.isEmpty() ? read : written;
    if (path.isEmpty())
        return;
    use.kind = QStringLiteral("files");
    if (!searches)
        use.act = written.isEmpty() ? QStringLiteral("read") : QStringLiteral("write");
    useFile(path, fileNameOf(path), use);
}
