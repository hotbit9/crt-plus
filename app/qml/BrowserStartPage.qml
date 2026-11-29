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
import QtQuick.Effects

import "utils.js" as Utils

// A browser pane's start page: what its page shows while it has nothing to
// show (SplitPane's browserComponent, startPageShown): made with no address,
// as Split with Browser makes one without a home page, or at about:blank,
// where Home goes without one. Drawn in the scene over the page, whose native
// view is hidden meanwhile (SplitPane _browserFrozen), as a screen in the
// colours of the pane's profile: its text glowing, scanlines over it. It
// holds a field that opens what is typed in it as the address field does
// (Utils.browserUrl), this Mac's server at the port used last, the pages
// opened last (BrowsingStore.history; none for a private page), the time and
// the date, and the browser panes' keys, read from the actions that have
// them. Everything in it is the app's own: nothing is fetched.
Rectangle {
    id: startPage
    /// The page it stands in for, its parent (browserComponent).
    property Item page: null
    /// Whether it is shown, as the page says.
    property bool shown: false

    readonly property Item _pane: page ? page._owningPane : null
    readonly property QtObject _profile: _pane ? _pane.effectiveProfile : null
    // Green phosphor without a profile, as while a window closes.
    readonly property color phosphor: _profile ? _profile.fontColor : "#33ff66"
    readonly property color screen: _profile ? _profile.backgroundColor : "#050d07"
    function _faded(alpha) { return Qt.rgba(phosphor.r, phosphor.g, phosphor.b, alpha) }

    color: screen
    radius: page ? page.cornerRadius : 0
    // Set as `shown` changes (_show), not bound: the keyboard leaves the
    // field before the field goes.
    visible: false

    /// The keyboard to the field, while shown: the page passes its focus on
    /// to it (browserComponent onActiveFocusChanged).
    function takeKeyboard() {
        if (visible) field.forceActiveFocus()
    }
    /// Whether the field has the keyboard, which focusing the pane leaves
    /// there, as the address field's (SplitPane _addressEditing).
    function typing() { return visible && field.activeFocus }

    onShownChanged: _show()
    Component.onCompleted: _show()
    function _show() {
        if (!shown && field.activeFocus && page) page.forceActiveFocus()
        visible = shown
        field.text = ""
        _selected = -1
        if (!shown) return
        _now = new Date()
        if (page && page.activeFocus) field.forceActiveFocus()
    }

    // The pane, then the field, as a click in a page focuses its pane.
    function _activate() {
        if (_pane && !_pane.isFocused) _pane._rootPane().focusPane(_pane)
        field.forceActiveFocus()
    }
    // Opens `url` in the page, which then has the keyboard, as from the
    // address field. Its port is remembered as the address field's is.
    function _open(url) {
        if (!url || !page) return
        if (_pane && !_pane.isFocused) _pane._rootPane().focusPane(_pane)
        terminalTabs.rememberBrowserPort(url)
        page.openAddress(url)
        page.forceActiveFocus()
    }

    // ---- What it offers to open: this Mac's server, then the pages opened last
    readonly property string _localUrl: "http://localhost:" + appSettings.browserLastPort
    readonly property var _recent: {
        if (!visible || !page || page.privatePage) return []
        var list = [], h = browsingStore.history
        for (var i = 0; i < h.length && list.length < 6; i++) {
            var u = h[i].url
            if (u === _localUrl || u === _localUrl + "/") continue
            list.push({ url: u, title: h[i].title || Utils.shownUrl(u), note: Utils.urlHost(u) })
        }
        return list
    }
    readonly property var _entries: [{ url: _localUrl, title: "localhost:" + appSettings.browserLastPort,
                                       note: qsTr("the port used last") }].concat(_recent)
    // The entry Up and Down have chosen, which Return opens; -1 for none,
    // as once something is typed.
    property int _selected: -1
    function _moveSelection(by) {
        var n = _entries.length
        if (n === 0) return
        _selected = _selected < 0 ? (by > 0 ? 0 : n - 1) : (_selected + by + n) % n
    }

    // ---- The keys of browser panes, as their actions have them (TerminalWindow)
    // A shortcut as written there ("Meta+Alt+B") as the menus show it
    // ("⌥⌘B"): modifiers in the order macOS writes them, ⌃⌥⇧⌘. The app keeps
    // Ctrl and Meta apart (AA_MacDontSwapCtrlAndMeta): Meta is ⌘, Ctrl is ⌃.
    function _glyphs(keys) {
        keys = String(keys || "")
        if (keys === "") return ""
        var key = keys.endsWith("++") ? "+" : keys.substring(keys.lastIndexOf("+") + 1)
        var mods = keys.substring(0, keys.length - key.length).split("+")
        if (key === "Return") key = "↩"
        return (mods.indexOf("Ctrl") >= 0 ? "⌃" : "")
             + (mods.indexOf("Alt") >= 0 ? "⌥" : "")
             + (mods.indexOf("Shift") >= 0 ? "⇧" : "")
             + (mods.indexOf("Meta") >= 0 ? "⌘" : "")
             + key
    }
    readonly property var _keys: !visible ? [] : [
        { keys: _glyphs(splitBrowserRightAction.shortcut), text: splitBrowserRightAction.text },
        { keys: _glyphs(splitBrowserDownAction.shortcut), text: splitBrowserDownAction.text },
        { keys: _glyphs(nextPaneAction.shortcut), text: nextPaneAction.text },
        { keys: _glyphs(previousPaneAction.shortcut), text: previousPaneAction.text },
        { keys: _glyphs(expandPaneWholeAction.shortcut), text: expandPaneWholeAction.text },
        // Zoom In and Zoom Out have standard keys, which String(shortcut)
        // gives as numbers: Command-+ and Command-- on the Mac.
        { keys: "⌘+  ⌘−", text: zoomIn.text + " / " + zoomOut.text },
        { keys: _glyphs(actualPageSizeAction.shortcut), text: actualPageSizeAction.text },
        { keys: _glyphs(closePaneAction.shortcut), text: closePaneAction.text }
    ]

    // ---- The time and the date, as this Mac writes them
    property date _now: new Date()
    Timer {
        interval: 1000
        repeat: true
        running: startPage.visible
        onTriggered: startPage._now = new Date()
    }

    // The field's cursor blinks, as a terminal's, while it has the keyboard;
    // it stays lit while typing.
    property bool _blinkOn: true
    Timer {
        id: blinkTimer
        interval: 530
        repeat: true
        running: startPage.visible && field.activeFocus
        onRunningChanged: startPage._blinkOn = true
        onTriggered: startPage._blinkOn = !startPage._blinkOn
    }

    FontLoader {
        id: crtFont
        source: "fonts/ibm-3278/3270NerdFontMono-Regular.ttf"
    }
    readonly property string _family: crtFont.status === FontLoader.Ready ? crtFont.font.family : "Menlo"
    readonly property int _textSize: 16
    FontMetrics {
        id: cell
        font.family: startPage._family
        font.pixelSize: startPage._textSize
    }

    // Inside the rounded corners: a rectangle inset by this much on each side
    // has its corners on their arcs, so nothing drawn in it shows past them.
    readonly property real _cornerInset: Math.ceil(radius * (1 - Math.SQRT1_2))
    readonly property real _margin: Math.max(12, Math.min(40, width * 0.06))

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: startPage._cornerInset
        clip: true
        contentWidth: width
        contentHeight: Math.max(height, column.height + 2 * startPage._margin)
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Item {
            id: glowing
            width: flick.width
            height: flick.contentHeight
            // The phosphor's glow round what is drawn: rendered while shown.
            layer.enabled: startPage.visible
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: startPage.phosphor
                shadowBlur: 0.45
                shadowOpacity: 0.6
                shadowHorizontalOffset: 0
                shadowVerticalOffset: 0
                blurMax: 16
            }

            // A click beside what it offers focuses the pane and the field.
            MouseArea {
                anchors.fill: parent
                onPressed: startPage._activate()
            }

            Column {
                id: column
                width: Math.min(620, flick.width - 2 * startPage._margin)
                x: Math.round((flick.width - width) / 2)
                y: Math.round(Math.max(startPage._margin, (flick.height - height) / 2))
                spacing: 6

                Text {
                    textFormat: Text.PlainText
                    text: startPage._now.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
                    font.family: startPage._family
                    font.pixelSize: 56
                    color: startPage.phosphor
                }
                Text {
                    textFormat: Text.PlainText
                    text: startPage._now.toLocaleDateString(Qt.locale(), Locale.LongFormat)
                    font.family: startPage._family
                    font.pixelSize: startPage._textSize
                    color: startPage._faded(0.7)
                }
                Item { width: 1; height: 18 }

                // The field: what is typed opens as it would in the address
                // field, or is searched for with Settings > Web > Search
                // Engine.
                Item {
                    width: column.width
                    height: Math.ceil(cell.height) + 12
                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        border.width: 1
                        border.color: startPage._faded(field.activeFocus ? 0.7 : 0.3)
                    }
                    Text {
                        id: prompt
                        x: 8
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: ">"
                        font.family: startPage._family
                        font.pixelSize: startPage._textSize
                        color: startPage.phosphor
                    }
                    TextInput {
                        id: field
                        anchors.left: prompt.right
                        anchors.leftMargin: cell.averageCharacterWidth
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        clip: true
                        font.family: startPage._family
                        font.pixelSize: startPage._textSize
                        color: startPage.phosphor
                        selectionColor: startPage._faded(0.35)
                        selectedTextColor: startPage.phosphor
                        selectByMouse: true
                        Accessible.role: Accessible.EditableText
                        Accessible.name: qsTr("Address")
                        Accessible.description: placeholder.text
                        cursorDelegate: Rectangle {
                            width: Math.max(2, cell.averageCharacterWidth)
                            color: startPage.phosphor
                            visible: field.activeFocus && field.selectionStart === field.selectionEnd
                            opacity: startPage._blinkOn ? 0.7 : 0
                        }
                        onTextEdited: {
                            startPage._selected = -1
                            startPage._blinkOn = true
                            blinkTimer.restart()
                        }
                        onActiveFocusChanged: if (activeFocus && startPage._pane && !startPage._pane.isFocused)
                                                  startPage._pane._rootPane().focusPane(startPage._pane)
                        Keys.onPressed: function(event) {
                            // The pane's expand keys (Shift+Cmd+Return, with
                            // Option, Control or neither) reach the field only
                            // where they do not apply, and then do nothing, as
                            // in the address field.
                            var mods = event.modifiers & (Qt.ShiftModifier | Qt.ControlModifier
                                                          | Qt.AltModifier | Qt.MetaModifier)
                            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                    && (mods === (Qt.ShiftModifier | Qt.MetaModifier)
                                        || mods === (Qt.ShiftModifier | Qt.AltModifier | Qt.MetaModifier)
                                        || mods === (Qt.ShiftModifier | Qt.ControlModifier | Qt.MetaModifier))) {
                                event.accepted = true
                                return
                            }
                            if ((event.key === Qt.Key_Down || event.key === Qt.Key_Up) && mods === 0) {
                                startPage._moveSelection(event.key === Qt.Key_Down ? 1 : -1)
                                event.accepted = true
                                return
                            }
                            event.accepted = false
                        }
                        // The entry chosen, else what is typed.
                        onAccepted: {
                            var e = startPage._entries
                            if (startPage._selected >= 0 && startPage._selected < e.length)
                                startPage._open(e[startPage._selected].url)
                            else
                                startPage._open(Utils.browserUrl(text, appSettings.webSearchEngine))
                        }
                        Keys.onEscapePressed: {
                            text = ""
                            startPage._selected = -1
                        }
                    }
                    Text {
                        id: placeholder
                        anchors.left: field.left
                        anchors.leftMargin: cell.averageCharacterWidth * 2
                        anchors.right: field.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: field.text === "" && !field.inputMethodComposing
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        readonly property var _engine: Utils.searchEngines.hasOwnProperty(appSettings.webSearchEngine)
                                                       ? Utils.searchEngines[appSettings.webSearchEngine] : null
                        text: _engine ? qsTr("Search %1 or type an address").arg(_engine.name)
                                      : qsTr("Type an address")
                        font.family: startPage._family
                        font.pixelSize: startPage._textSize
                        color: startPage._faded(0.45)
                    }
                }
                Item { width: 1; height: 10 }

                // This Mac's server first, then the pages opened last, each
                // under its heading. A click opens one; it is lit while
                // chosen or under the pointer.
                Repeater {
                    model: startPage._entries
                    Column {
                        id: entry
                        required property int index
                        required property var modelData
                        readonly property bool lit: startPage._selected === index || entryMouse.containsMouse
                        width: column.width
                        Text {
                            visible: entry.index <= 1
                            topPadding: 6
                            bottomPadding: 2
                            textFormat: Text.PlainText
                            text: entry.index === 0 ? qsTr("THIS MAC") : qsTr("RECENT")
                            font.family: startPage._family
                            font.pixelSize: startPage._textSize - 2
                            font.letterSpacing: 2
                            color: startPage._faded(0.6)
                        }
                        Item {
                            width: entry.width
                            height: Math.ceil(cell.height) + 6
                            Rectangle {
                                anchors.fill: parent
                                color: startPage._faded(entry.lit ? 0.16 : 0)
                            }
                            Text {
                                id: entryTitle
                                anchors.left: parent.left
                                anchors.leftMargin: cell.averageCharacterWidth
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, parent.width * 0.6)
                                textFormat: Text.PlainText
                                text: (entry.lit ? "\u25B8 " : "  ") + entry.modelData.title
                                elide: Text.ElideRight
                                font.family: startPage._family
                                font.pixelSize: startPage._textSize
                                color: startPage.phosphor
                            }
                            Text {
                                anchors.left: entryTitle.right
                                anchors.leftMargin: cell.averageCharacterWidth * 2
                                anchors.right: parent.right
                                anchors.rightMargin: cell.averageCharacterWidth
                                anchors.verticalCenter: parent.verticalCenter
                                textFormat: Text.PlainText
                                text: entry.modelData.note
                                elide: Text.ElideRight
                                font.family: startPage._family
                                font.pixelSize: startPage._textSize - 2
                                color: startPage._faded(0.55)
                            }
                            MouseArea {
                                id: entryMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: startPage._open(entry.modelData.url)
                            }
                        }
                    }
                }
                Item { width: 1; height: 10 }

                Text {
                    topPadding: 6
                    bottomPadding: 2
                    textFormat: Text.PlainText
                    text: qsTr("KEYS")
                    font.family: startPage._family
                    font.pixelSize: startPage._textSize - 2
                    font.letterSpacing: 2
                    color: startPage._faded(0.6)
                }
                Repeater {
                    model: startPage._keys
                    Row {
                        required property var modelData
                        spacing: cell.averageCharacterWidth * 2
                        leftPadding: cell.averageCharacterWidth * 2
                        Text {
                            width: cell.averageCharacterWidth * 8
                            textFormat: Text.PlainText
                            text: modelData.keys
                            font.family: startPage._family
                            font.pixelSize: startPage._textSize
                            color: startPage.phosphor
                        }
                        Text {
                            width: column.width - cell.averageCharacterWidth * 12
                            textFormat: Text.PlainText
                            text: modelData.text
                            elide: Text.ElideRight
                            font.family: startPage._family
                            font.pixelSize: startPage._textSize
                            color: startPage._faded(0.8)
                        }
                    }
                }
                Text {
                    width: column.width
                    leftPadding: cell.averageCharacterWidth * 2
                    topPadding: 4
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    text: qsTr("Pinch, or double-tap with two fingers, to zoom a page.")
                    font.family: startPage._family
                    font.pixelSize: startPage._textSize - 2
                    color: startPage._faded(0.55)
                }
            }
        }
    }

    // Scanlines over it all, as on the terminals' screens.
    Image {
        anchors.fill: parent
        anchors.margins: startPage._cornerInset
        source: "images/scanlines.png"
        fillMode: Image.Tile
        smooth: false
    }

    // Dimmed as the page would be (nativeOpacity), drawn at that opacity
    // over black: the dim overlay of an unfocused pane leaves a browser
    // pane's page to dim itself. Black over it, not the start page made
    // translucent: the page's picture is under it.
    Rectangle {
        anchors.fill: parent
        radius: startPage.radius
        color: "black"
        opacity: startPage.page ? 1 - startPage.page.nativeOpacity : 0
        visible: opacity > 0
    }
}
