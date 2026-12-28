// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What an AI tool does with CRT Plus's own tools, in the words its Chat View
// and the Dashboard show among what it says on its way.

#ifndef CRTPLUSNOTES_H
#define CRTPLUSNOTES_H

#include <QJsonObject>
#include <QString>

namespace CrtPlusNotes {

/// The words for a call of `tool`, "open_pane", of the MCP server `server`,
/// with `input`; "" for a server that is not CRT Plus's. The same words for
/// one action after another on a page or a device, so that they are one note.
/// Never what is typed, which may be a password, nor a message's words.
QString noteOf(const QString &server, const QString &tool, const QJsonObject &input);

/// The same for a tool as Claude Code names it, "mcp__crt-plus__open_pane".
QString noteOf(const QString &fullName, const QJsonObject &input);

}

#endif // CRTPLUSNOTES_H
