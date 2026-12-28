// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What a pane's chat says for the AI tool while the tool itself says nothing:
// the profile's own words for "Thinking…" and "Compacting…", or the app's. One
// for a pane, so that its Chat View (RepliesView) and its chat on remote
// clients (ChatFeed) say the same.
import QtQuick

QtObject {
    /// The pane's ProfileSettings.
    property QtObject profile: null

    /// The profile's line for "Thinking…"; "" for a profile with none.
    readonly property string own: _lines.length > 0 ? _lines[_pick % _lines.length] : ""
    readonly property string thinking: own || qsTr("Thinking…")
    readonly property string compacting: profile && profile.compactingMessage.trim() || qsTr("Compacting…")

    readonly property var _lines: profile ? profile.thinkingMessages.split("\n").map(function(l) { return l.trim() })
                                                                    .filter(function(l) { return l !== "" }) : []
    property int _pick: 0
    property QtObject _pickedBy: null
    property real _pickedAt: 0
    /// Another line, never the one before again, as `by` comes to show one.
    /// The two chats come to it a moment apart: the later one keeps the
    /// line the first one picked.
    function pickNext(by) {
        var now = Date.now(), n = _lines.length
        if (_pickedBy && _pickedBy !== by && now - _pickedAt < 3000) return
        _pickedBy = by
        _pickedAt = now
        if (n > 1) _pick = (_pick + 1 + Math.floor(Math.random() * (n - 1))) % n
    }
}
