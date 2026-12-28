// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The slash commands of a pane's AI tool: its own (SlashCommands.js), then
// those the person, the project or a plugin added
// (AiSessionLookup.listCommands), read when asked for (ask). For the Chat
// View's list (RepliesView) and for the remote clients (ChatFeed).
import QtQuick
import "AiCatalog.js" as AiCatalog
import "SlashCommands.js" as SlashCommands

QtObject {
    id: commands

    /// The tool, as AiCatalog names it, "" for none, and its session.
    property string tool: ""
    property var session: null
    readonly property var all: SlashCommands.joined(SlashCommands.builtIn(tool), _added)
    /// Whether the added ones have been read, of this tool and folder.
    property bool read: false
    /// They have been, also again.
    signal listed()

    property var _added: []
    property string _addedFor: ""
    property real _askedAt: 0
    property int _request: 0
    /// Read the added ones, again for another folder or after a minute.
    function ask() {
        var program = AiCatalog.processOf(tool)
        var folder = session && session.folder ? session.folder : ""
        var asked = program + "\n" + folder
        if (asked === _addedFor && Date.now() - _askedAt < 60000) return
        if (asked !== _addedFor) {
            read = false
            _added = []
        }
        _addedFor = asked
        _askedAt = Date.now()
        _request = appRoot.nextTurnRequest()
        aiSessions.listCommands(_request, program, folder)
    }
    readonly property Connections _reads: Connections {
        target: aiSessions
        function onCommandsListed(requestId, list) {
            if (requestId !== commands._request) return
            commands._added = list
            commands.read = true
            commands.listed()
        }
    }
}
