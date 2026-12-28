/*******************************************************************************
* Copyright (c) 2026 "Alex Fabri"
* https://crtplus.fromhelloworld.com
* https://github.com/hotbit9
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
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// An AI tool in one tab asks for another of the person's tabs, or for one of
// their browser panes (kind "browser"), simulator panes (kind "simulator") or
// file panes (kind "file", FileTools.js),
// or to take over a simulated device another AI tool holds (kind "share",
// SimulatorSharing.js): Allow or Deny.
// One ask at a time, the others waiting behind it in the order they came --
// except the asks one AI made together for several tabs (a group), shown and
// answered as one, Allow All or Deny. An ask also closes when it ends elsewhere
// -- answered on a paired device, out of time, cancelled -- and when its time
// runs out here. All but the asks for a tab are the app's own, not the daemon's:
// such an ask carries `settle`, which hears the answer ("allow" or "deny") or
// that its time ran out ("expired") in place of the backend. The backend has
// remote clients show it too; the first answer, given here or there, settles it.
//
// NOT modal, and never a native modal alert: while the person decides, the app
// has to go on answering the daemon's reads of its tabs' screens.
ApplicationWindow {
    id: dialog
    title: "CRT Plus"
    width: 460
    height: content.implicitHeight + 2 * content.anchors.margins
    flags: Qt.Dialog | Qt.WindowStaysOnTopHint
    modality: Qt.NonModal
    visible: false

    /// Where the asks come from and the answers go: the app's sessionManager.
    property var backend: null
    /// The app's windowChrome, which has this window show over other apps' too.
    property var chrome: null
    /// True while the app quits. Its windows are closed then, and closing this
    /// one is nobody's answer.
    property bool appQuitting: false

    /// The asks, the one shown first. Each is the backend's ask with the time it
    /// runs out, in ms since the epoch, as `deadline`.
    property var queue: []
    readonly property var current: queue.length > 0 ? queue[0] : null
    /// The asks shown: the one at the head of the queue, with every other ask
    /// waiting in its group.
    readonly property var shown: !current ? []
                                 : current.group === 0 ? [current]
                                 : queue.filter(function(a) { return a.group === current.group })
    /// Each grouped ask's group, by ask id, from the daemon's word that comes
    /// before the asks.
    property var _groupOf: ({})
    /// Whole seconds left for the asks shown: those of the first to run out.
    property int secondsLeft: 0
    /// Allow does nothing for the first moment an ask is shown: a click meant
    /// for what was there before -- the ask just answered, or the window this
    /// one came up over -- must not allow what the person has not read.
    property bool allowArmed: false
    property string _shownKey: ""

    Connections {
        target: dialog.backend
        function onHandoverAsked(ask) { dialog.enqueue(ask) }
        function onHandoverDone(askId, outcome) { dialog.drop(askId) }
        function onHandoverGrouped(groupId, askIds) { dialog.group(groupId, askIds) }
        function onAskAnsweredRemotely(id, allow) { dialog._answeredRemotely(id, allow) }
    }

    function group(groupId, askIds) {
        for (var i = 0; i < askIds.length; i++)
            _groupOf[askIds[i]] = groupId
        // Asks already here join it too.
        var next = queue.map(function(a) {
            if (_groupOf[a.askId] === undefined || a.group === _groupOf[a.askId]) return a
            var joined = Object.assign({}, a)
            joined.group = _groupOf[a.askId]
            return joined
        })
        queue = next
        _update()
    }

    function enqueue(ask) {
        var entry = {
            askId: ask.askId,
            group: _groupOf[ask.askId] !== undefined ? _groupOf[ask.askId] : 0,
            deadline: Date.now() + Math.max(0, ask.secondsLeft || 0) * 1000,
            askerAi: ask.askerAi || "",
            askerTitle: ask.askerTitle || "",
            targetTitle: ask.targetTitle || "",
            targetCommand: ask.targetCommand || "",
            targetFolder: ask.targetFolder || "",
            reason: ask.reason || "",
            kind: ask.kind || "tab",
            targetUrl: ask.targetUrl || "",
            targetDevice: ask.targetDevice || "",
            targetPath: ask.targetPath || "",
            holderAi: ask.holderAi || "",
            holderTitle: ask.holderTitle || "",
            held: ask.held === true,
            settle: ask.settle || null,
            remoteId: 0   // the backend's number for it, while remote clients may show it
        }
        // The same ask again takes its old place, with the time it has now.
        var next = queue.slice()
        var at = -1
        for (var i = 0; i < next.length; i++)
            if (next[i].askId === entry.askId) at = i
        if (at >= 0) {
            _endRemotely(next[at], "gone")
            next[at] = entry
        } else {
            next.push(entry)
        }
        if (entry.settle && backend)
            entry.remoteId = backend.showAskRemotely({
                kind: entry.kind, secondsLeft: ask.secondsLeft || 0, askerSession: ask.askerSession || "",
                askerAi: entry.askerAi, askerTitle: entry.askerTitle,
                targetTitle: entry.kind === "share" ? "" : entry.targetTitle,
                showing: entry.targetUrl || entry.targetDevice || entry.targetPath, reason: entry.reason,
                held: entry.held, holderAi: entry.holderAi, holderTitle: entry.holderTitle
            })
        queue = next
        _update()
        if (!current) return
        if (chrome) chrome.showOverOtherApps(dialog)
        show()
        raise()
        requestActivate()
    }

    /// The ask is over, however it ended: it leaves the queue unanswered.
    /// `outcome`: "allow", "deny" or "expired" when it ended so, for what still
    /// shows it on remote clients.
    function drop(askId, outcome) {
        delete _groupOf[askId]
        var over = queue.filter(function(a) { return a.askId === askId })
        if (over.length === 0) return
        queue = queue.filter(function(a) { return a.askId !== askId })
        _endRemotely(over[0], outcome || "gone")
        _update()
    }

    function _endRemotely(ask, outcome) {
        if (ask.remoteId !== 0 && backend) backend.endAskRemotely(ask.remoteId, outcome)
    }

    /// The person's answer to the asks shown, all of them.
    function answer(allow) {
        var asks = shown
        if (asks.length === 0 || (allow && !allowArmed)) return
        for (var i = 0; i < asks.length; i++) {
            if (asks[i].settle) {
                _settle(asks[i], allow)
            } else {
                if (backend) backend.answerHandover(asks[i].askId, allow)
                drop(asks[i].askId)
            }
        }
    }

    // The person answered an ask of the app's own. It is out of the queue
    // before it is carried out, so no second answer finds it.
    function _settle(ask, allow) {
        var outcome = allow ? "allow" : "deny"
        drop(ask.askId, outcome)
        ask.settle(outcome)
    }

    // The person answered on a remote client. An ask out of time is over first,
    // but `allowArmed` does not hold this back: it is for clicks on this window.
    function _answeredRemotely(id, allow) {
        _update()
        var asked = queue.filter(function(a) { return a.remoteId !== 0 && a.remoteId === id })
        if (asked.length > 0) _settle(asked[0], allow)
    }

    // Show the ask at the head of the queue, or go away when none is left. An
    // ask whose time ran out, shown or waiting, ends here unanswered.
    function _update() {
        var now = Date.now()
        var live = queue.filter(function(a) { return a.deadline > now })
        if (live.length !== queue.length) {
            var expired = queue.filter(function(a) { return a.deadline <= now && a.settle })
            queue = live
            for (var i = 0; i < expired.length; i++) {
                _endRemotely(expired[i], "expired")
                expired[i].settle("expired")
            }
        }
        if (!current) {
            _shownKey = ""
            armTimer.stop()
            allowArmed = false
            hide()
            return
        }
        var asks = shown
        var deadline = Math.min.apply(null, asks.map(function(a) { return a.deadline }))
        secondsLeft = Math.ceil((deadline - now) / 1000)
        // Any change to what is shown -- a tab joining the list above all -- and
        // Allow waits again: a click meant for the list as it was must not allow
        // what is on it now.
        var key = asks.map(function(a) { return a.askId }).join(",")
        if (key !== _shownKey) {
            _shownKey = key
            allowArmed = false
            armTimer.restart()
            denyButton.forceActiveFocus()
        }
    }

    // Closing the window denies the asks it shows; the next one takes their place.
    onClosing: function(close) {
        if (appQuitting) return
        answer(false)
        if (current) close.accepted = false
    }

    function askText(asks) {
        if (asks.length === 0) return ""
        var ask = asks[0]
        var who = ask.askerAi !== "" ? ask.askerAi : "An AI tool"
        var from = ask.askerTitle !== "" ? " in the tab \"" + ask.askerTitle + "\"" : " in another tab"
        if (asks.length > 1) return who + from + " asks to use " + asks.length + " of your tabs:"
        if (ask.kind === "share")
            return who + from + " wants to take over " + (ask.targetDevice !== "" ? ask.targetDevice : "a simulated device")
                   + " from " + (ask.holderAi !== "" ? ask.holderAi : "the AI tool")
                   + (ask.holderTitle !== "" ? " in the tab \"" + ask.holderTitle + "\"." : " in another tab.")
        if (ask.kind === "browser")
            return who + from + (ask.targetTitle !== "" ? " asks to use your browser pane \"" + ask.targetTitle + "\"."
                                                        : " asks to use one of your browser panes.") + heldText(ask)
        if (ask.kind === "simulator")
            return who + from + (ask.targetTitle !== "" ? " asks to use your simulator pane \"" + ask.targetTitle + "\"."
                                                        : " asks to use one of your simulator panes.") + heldText(ask)
        if (ask.kind === "file")
            return who + from + (ask.targetTitle !== "" ? " asks to use your editor pane \"" + ask.targetTitle + "\"."
                                                        : " asks to use one of your editor panes.") + heldText(ask)
        var what = ask.targetTitle !== "" ? " asks to use your tab \"" + ask.targetTitle + "\"."
                                          : " asks to use one of your tabs."
        return who + from + what
    }

    // A browser, simulator or file pane another AI tool has now (`held`): allowing
    // takes it from that tool, which the person must know before they do.
    function heldText(ask) {
        if (!ask.held) return ""
        return " " + (ask.holderAi !== "" ? ask.holderAi : "Another AI tool")
               + (ask.holderTitle !== "" ? " in the tab \"" + ask.holderTitle + "\"" : " in another tab")
               + " has it now, and loses it if you allow this."
    }

    function targetText(ask) {
        return ask.targetTitle !== "" ? "\"" + ask.targetTitle + "\"" : "A tab with no title"
    }

    function runningText(ask) {
        if (ask && ask.kind === "browser")
            return ask.targetUrl !== "" ? "Showing there now: " + ask.targetUrl : ""
        if (ask && ask.kind === "simulator")
            return ask.targetDevice !== "" ? "Showing there now: " + ask.targetDevice : ""
        if (ask && ask.kind === "file")
            return ask.targetPath !== "" ? "Showing there now: " + ask.targetPath : "Showing there now: a new file, not saved"
        if (!ask || ask.targetCommand === "") return ""
        return "Running there now: " + ask.targetCommand
               + (ask.targetFolder !== "" ? " — in " + ask.targetFolder : "")
    }

    function reasonText(ask) {
        if (!ask || ask.reason === "") return ""
        return "It says: \"" + ask.reason + "\""
    }

    function clock(seconds) {
        var s = Math.max(0, seconds)
        var rest = s % 60
        return Math.floor(s / 60) + ":" + (rest < 10 ? "0" : "") + rest
    }

    Timer {
        id: armTimer
        interval: 1000
        onTriggered: dialog.allowArmed = true
    }

    Timer {
        interval: 250
        repeat: true
        running: dialog.current !== null
        onTriggered: dialog._update()
    }

    // Deny is the default button: Return and Enter give it, as Escape does,
    // whichever button has the focus. Allow takes a click, or Space on it.
    Shortcut {
        sequences: ["Escape", "Return", "Enter"]
        enabled: dialog.current !== null
        onActivated: dialog.answer(false)
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: 20
        spacing: 12

        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            font.bold: true
            textFormat: Text.PlainText
            text: dialog.current && dialog.current.kind === "share" ? qsTr("Lend a simulated device to another AI tool?")
                  : dialog.current && dialog.current.kind === "browser" ? qsTr("Hand a browser pane to an AI tool?")
                  : dialog.current && dialog.current.kind === "simulator" ? qsTr("Hand a simulator pane to an AI tool?")
                  : dialog.current && dialog.current.kind === "file" ? qsTr("Hand an editor pane to an AI tool?")
                  : qsTr("Hand a tab to an AI tool?")
        }

        // The tabs' titles, the AI's name, the command and folder, and the
        // AI's own words: none of it is the app's, so all of it is plain text.
        Label {
            id: askLabel
            Layout.fillWidth: true
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            textFormat: Text.PlainText
            text: dialog.askText(dialog.shown)
        }

        Label {
            id: runningLabel
            Layout.fillWidth: true
            visible: dialog.shown.length === 1 && text !== ""
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            textFormat: Text.PlainText
            text: dialog.runningText(dialog.current)
        }

        // Several tabs: each one, and what runs there.
        Repeater {
            model: dialog.shown.length > 1 ? dialog.shown : []
            delegate: ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                Layout.leftMargin: 12
                spacing: 2

                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    textFormat: Text.PlainText
                    text: "• " + dialog.targetText(modelData)
                }
                Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    visible: text !== ""
                    opacity: 0.8
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    textFormat: Text.PlainText
                    text: dialog.runningText(modelData)
                }
            }
        }

        Label {
            id: reasonLabel
            Layout.fillWidth: true
            visible: text !== ""
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            textFormat: Text.PlainText
            text: dialog.reasonText(dialog.current)
        }

        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: dialog.shown.length > 1
                  ? qsTr("If you allow it, it may type commands in those tabs and run them, start AI tools there, read them and, as Settings > AI allows, close them, until its own tab closes or you take them back.")
                  : dialog.current && dialog.current.kind === "share"
                  ? qsTr("If you allow it, it uses the device now, and the other AI tool's simulator tools wait until it comes back, when this one's task ends. If you deny it, it gets another device if one is free, or waits in line. If you do not answer, CRT Plus asks the AI tool that has it.")
                  : dialog.current && dialog.current.kind === "browser"
                  ? qsTr("If you allow it, it may read the page, click, scroll, take screenshots and go to other pages there, and, as Settings > AI allows, type, run scripts and close the pane. The page may be signed in to your accounts.")
                  : dialog.current && dialog.current.kind === "simulator"
                  ? qsTr("If you allow it, it may take screenshots of the device there, touch its screen, press its buttons, turn, fold and shake it, boot it, shut it down, show another device in the pane, and, as Settings > AI allows, type and close the pane. The device's apps may be signed in to your accounts.")
                  : dialog.current && dialog.current.kind === "file"
                  ? qsTr("If you allow it, it may read the file there, with your changes not saved, move the caret, select, change the text, save it to this file or another, read the file again from disk and change how it shows, and, as Settings > AI allows, close the pane, also without the changes not saved. It may do so until its own tab closes, you open another file there or you take the pane back.")
                  : qsTr("If you allow it, it may type commands in that tab and run them, start AI tools there, read it and, as Settings > AI allows, close it, until its own tab closes or you take the tab back.")
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 8

            Label {
                id: expiresLabel
                Layout.fillWidth: true
                opacity: 0.6
                textFormat: Text.PlainText
                text: qsTr("Expires in %1").arg(dialog.clock(dialog.secondsLeft))
            }

            Button {
                id: allowButton
                text: dialog.shown.length > 1 ? qsTr("Allow All") : qsTr("Allow")
                enabled: dialog.allowArmed
                onClicked: dialog.answer(true)
            }

            Button {
                id: denyButton
                text: qsTr("Deny")
                highlighted: true
                focus: true
                onClicked: dialog.answer(false)
            }
        }
    }
}
