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

// A tab dragged out of its window, by its button in the tab strip
// (TerminalTabs) or its card in the tab sidebar (TabSidebar): one at a time,
// for all windows. In its own window the view it is dragged in moves it among
// the tabs there, as if there were no other window. Elsewhere it is carried:
// this pill, with its title, follows the pointer, and a terminal window it is
// over marks the place it would take (Mark). Let go, it goes to that place;
// outside CRT Plus's windows, to a window of its own, under the pointer; over
// anything else of them, where the pill is dimmed, nowhere.
Window {
    id: tabCarry

    // The window the tab is from, while it is carried, and the tab.
    property QtObject source: null
    property string tabId: ""
    // The window it would go to, if it is over one's tabs, and its place there.
    property QtObject target: null
    property int slot: -1
    property bool _lands: false
    property point _pointer

    visible: !!source
    // Above every window, and for a click, or windowAt(), not there.
    flags: Qt.ToolTip | Qt.FramelessWindowHint | Qt.WindowTransparentForInput | Qt.NoDropShadowWindowHint
    color: "transparent"
    width: 200
    height: 28

    /// Tab `id` of `window`, titled `name`, is dragged, the pointer at `at` on
    /// the screen. Whether it is carried: false in its own window, also where
    /// another app's is in front of it.
    function follow(window, id, name, at) {
        var over = windowChrome.windowAt(at)
        var home = over ? over === window
                        : at.x >= window.x && at.x < window.x + window.width
                          && at.y >= window.y && at.y < window.y + window.height
        if (home) {
            stop()
            return false
        }
        var place = appRoot.windows.indexOf(over) >= 0 ? over.tabSlotAt(at) : -1
        target = place >= 0 ? over : null
        slot = place
        // A window's only tab has that window already.
        _lands = place >= 0 || (!over && window.tabCount > 1)
        tabId = id
        title = name
        _pointer = at
        x = Math.round(at.x - width / 2)
        y = Math.round(at.y - height / 2)
        source = window
        return true
    }

    /// The button let go: the tab goes where the pill is, as things are now.
    function drop() {
        if (!source || !follow(source, tabId, title, _pointer)) return
        var from = source, to = target, at = slot
        stop()
        if (!_lands) return
        // The new window's title bar is under the pointer.
        appRoot.moveTabForPerson(from, tabId, to, at, to ? null : {
            x: _pointer.x - Math.min(120, from.width / 4),
            y: _pointer.y - windowChrome.titleBarHeight() / 2
        })
    }

    function stop() {
        source = null
        target = null
        slot = -1
    }

    Rectangle {
        readonly property bool _dark: palette.window.hslLightness < 0.5
        anchors.fill: parent
        radius: height / 2
        color: _dark ? "#616460" : "#FFFFFF"
        border.color: _dark ? "#505350" : "#CCCCCC"
        border.width: 1
        opacity: tabCarry._lands ? 0.95 : 0.5
        Text {
            anchors.centerIn: parent
            width: parent.width - 24
            textFormat: Text.PlainText
            text: tabCarry.title
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            color: parent._dark ? "#E0E0E0" : "#333333"
        }
    }

    // The place a carried tab would take in the window this is in, beside its
    // tab `index` of `count`: before it, or after the last (`after`). In the
    // system's blue, as lit buttons are.
    component Mark: Rectangle {
        property int index: -1
        property int count: 0
        property bool dark: false
        readonly property int _slot: tabCarry.target === terminalWindow ? tabCarry.slot : -1
        readonly property bool after: _slot === count && index === count - 1
        visible: _slot >= 0 && (_slot === index || after)
        color: dark ? "#0a84ff" : "#007aff"
        radius: 1.5
    }
}
