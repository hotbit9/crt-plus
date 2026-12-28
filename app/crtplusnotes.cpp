// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "crtplusnotes.h"
#include <QHash>
#include <QObject>
#include <QStringList>
#include <QUrl>

namespace {

constexpr qsizetype kDetailMax = 80;

// `words`, and what they are about when it is known: "Opening a pane: Tests".
QString about(const QString &words, const QString &detail)
{
    const QString line = detail.simplified();
    if (line.isEmpty())
        return words;
    return words + QStringLiteral(": ")
           + (line.size() > kDetailMax ? line.left(kDetailMax) + QStringLiteral("\u2026") : line);
}

// The site of a web address, "localhost:3000": no path, which may hold a key,
// and no name or password. "" for what is none, as "back".
QString siteOf(const QString &address)
{
    static const QStringList moves{"back", "forward", "reload"};
    if (moves.contains(address))
        return QString();
    const QUrl url(address.contains(QLatin1String("://")) ? address : QStringLiteral("https://") + address);
    if (url.host().isEmpty())
        return QString();
    return url.port() > 0 ? url.host() + QLatin1Char(':') + QString::number(url.port()) : url.host();
}

QString fileNameOf(const QString &path)
{
    return path.section(QLatin1Char('/'), -1, -1, QString::SectionSkipEmpty);
}

// The tools with words of their own, whatever they are given.
const QHash<QString, QString> &plainNotes()
{
    static const QHash<QString, QString> notes = [] {
        QHash<QString, QString> all;
        const auto put = [&all](const QString &words, const QStringList &tools) {
            for (const QString &tool : tools)
                all.insert(tool, words);
        };
        put(QObject::tr("Looking at the open tabs"), {"list_tabs", "lost_tabs"});
        put(QObject::tr("Reading a tab"), {"read_tab"});
        put(QObject::tr("Reading a pane"), {"read_pane"});
        put(QObject::tr("Typing in a tab"), {"send_to_tab", "press_keys"});
        put(QObject::tr("Typing in a pane"), {"send_to_pane", "press_keys_in_pane"});
        put(QObject::tr("Answering a question in a tab"), {"answer_prompt"});
        put(QObject::tr("Answering a question in a pane"), {"answer_prompt_in_pane"});
        put(QObject::tr("Sending a message to a tab"), {"post_message"});
        put(QObject::tr("Sending a message to a pane"), {"post_message_to_pane"});
        put(QObject::tr("Reading its messages"), {"read_messages"});
        put(QObject::tr("Reporting back"), {"report"});
        put(QObject::tr("Closing a tab"), {"close_tab"});
        put(QObject::tr("Closing a pane"), {"close_pane"});
        put(QObject::tr("Closing a web pane"), {"close_browser_pane"});
        put(QObject::tr("Closing an editor pane"), {"close_file_pane"});
        put(QObject::tr("Closing a simulator pane"), {"close_simulator_pane"});
        put(QObject::tr("Opening a simulator pane"), {"open_simulator_pane"});
        put(QObject::tr("Renaming a tab"), {"rename_tab"});
        put(QObject::tr("Renaming a pane"), {"rename_pane"});
        put(QObject::tr("Showing a tab"), {"show_tab"});
        put(QObject::tr("Moving a tab"), {"move_tab"});
        put(QObject::tr("Arranging the panes"), {"resize_pane", "rotate_split", "swap_panes"});
        put(QObject::tr("Resizing the window"), {"resize_window"});
        put(QObject::tr("Reading a note"), {"read_note", "read_pane_note"});
        put(QObject::tr("Writing a note"), {"write_note", "write_pane_note"});
        put(QObject::tr("Looking at the profiles"), {"list_profiles", "read_profile", "read_appearance"});
        put(QObject::tr("Changing the look of a pane"), {"set_appearance"});
        put(QObject::tr("Looking at the queued prompts"), {"list_queued"});
        put(QObject::tr("Changing the queued prompts"), {"edit_queued", "remove_queued"});
        put(QObject::tr("Setting the Orchestrator"), {"set_orchestrator"});
        put(QObject::tr("Reading the Orchestrator's rules"), {"orchestrator_rules"});
        put(QObject::tr("Looking at the open panes"),
            {"list_browser_panes", "list_file_panes", "list_simulator_panes", "simulator_share_status"});
        put(QObject::tr("Reading a file in the editor"), {"file_pane_read", "file_pane_show", "file_pane_reload"});
        put(QObject::tr("Editing a file in the editor"), {"file_pane_edit", "file_pane_set"});
        put(QObject::tr("Saving a file in the editor"), {"file_pane_save"});
        put(QObject::tr("Asking to borrow a device"), {"simulator_borrow"});
        put(QObject::tr("Giving a device back"), {"simulator_return"});
        put(QObject::tr("Answering about sharing a device"), {"simulator_share_reply"});
        return all;
    }();
    return notes;
}

}

QString CrtPlusNotes::noteOf(const QString &server, const QString &tool, const QJsonObject &input)
{
    // Codex writes a server's name with "_" where it has "-".
    if (server != QLatin1String("crt-plus") && server != QLatin1String("crt_plus"))
        return QString();
    const auto given = [&input](const char *name) { return input.value(QLatin1String(name)).toString(); };
    if (tool == QLatin1String("open_tab"))
        return about(QObject::tr("Opening a tab"), given("title"));
    if (tool == QLatin1String("open_pane"))
        return about(QObject::tr("Opening a pane"), given("name"));
    if (tool == QLatin1String("open_browser_pane"))
        return about(QObject::tr("Opening a web pane"), siteOf(given("url")));
    if (tool == QLatin1String("open_file_pane"))
        return about(QObject::tr("Opening an editor pane"), fileNameOf(given("path")));
    if (tool == QLatin1String("save_file"))
        return about(QObject::tr("Saving a file"), fileNameOf(given("path")));
    if (tool == QLatin1String("apply_profile"))
        return about(QObject::tr("Changing a profile in use"), given("name"));
    if (tool.endsWith(QLatin1String("_profile")) && !plainNotes().contains(tool))
        return about(QObject::tr("Changing the profiles"), given("name"));
    if (tool.startsWith(QLatin1String("ask_for_")))
        return about(QObject::tr("Asking to use a tab or pane of yours"), given("reason"));
    if (tool == QLatin1String("browser_navigate") && !siteOf(given("go")).isEmpty())
        return about(QObject::tr("Opening a web page"), siteOf(given("go")));
    const QString plain = plainNotes().value(tool);
    if (!plain.isEmpty())
        return plain;
    if (tool.startsWith(QLatin1String("browser_")))
        return QObject::tr("Using the web page");
    if (tool.startsWith(QLatin1String("simulator_")))
        return QObject::tr("Using the simulator");
    return QObject::tr("Using CRT Plus");
}

QString CrtPlusNotes::noteOf(const QString &fullName, const QJsonObject &input)
{
    const QStringList parts = fullName.split(QStringLiteral("__"));
    return parts.size() == 3 && parts.first() == QLatin1String("mcp") ? noteOf(parts.at(1), parts.at(2), input)
                                                                       : QString();
}
