// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What an AI tool's last turn left running, in words: ToolFooter.restWords,
// and below it, for shells of Claude Code's, what each one does, a line each.
// For a pane's Chat View (RepliesView) and its chat on remote clients
// (ChatFeed).
import QtQuick
import "ToolFooter.js" as ToolFooter

Item {
    id: leftRunning
    visible: false

    property string tool: ""
    /// The session its transcript is of; "" for none yet.
    property string session: ""
    /// ToolFooter.read()'s.
    property var footer: null
    /// Whether the words are shown: the shells are read as they come to be.
    property bool shown: false
    /// "1 shell still running\nBuild the app"; "" for nothing left running.
    readonly property string words: {
        var rest = ToolFooter.restWords(footer)
        if (rest === "" || _shells === 0 || _names.length !== _shells) return rest
        var most = 3, lines = [rest].concat(_names.slice(0, most))
        if (_shells > most) lines.push(qsTr("and %1 more").arg(_shells - most))
        return lines.join("\n")
    }

    // How many shells the tool says it left, and what those of its transcript
    // that have not ended do. The tool's count goes: with another number of
    // them read, none is told.
    readonly property int _shells: shown && tool === "Claude Code" && session !== "" ? ToolFooter.shellsLeft(footer) : 0
    property var _names: []
    property int _request: 0
    on_ShellsChanged: _read()
    onSessionChanged: _read()
    function _read() {
        _names = []
        _request = _shells > 0 ? appRoot.nextTurnRequest() : 0
        if (_request !== 0) aiUses.readShells(_request, session)
    }
    Connections {
        target: aiUses
        function onShellsRead(requestId, shells) {
            if (requestId === leftRunning._request) leftRunning._names = shells
        }
    }
}
