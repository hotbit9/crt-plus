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

import "Components"

// A terminal window's title bar. The window's content runs under the native
// title bar, which then draws only the traffic lights (TerminalWindow's
// flags): this band draws the title and the buttons, and moves and zooms the
// window as the native title bar would.
//
// In full screen the title bar has no height, and the band and its buttons
// are hidden with it. The tab sidebar's top bar shows the buttons there
// (TabSidebar).
Rectangle {
    id: titleBar

    readonly property bool _isDark: terminalTabs.isDark
    // Where the buttons start: the traffic lights end at 69 on macOS 26.
    readonly property real _rowStart: 81

    // How much of the tab sidebar shows, while it is in or sliding.
    readonly property real _sidebarWidth: terminalTabs.sidebarVisibleWidth

    visible: height > 0
    color: palette.window

    // AppKit gives a press on the empty title bar to the window's view, which
    // neither moves nor zooms the window by itself.
    MouseArea {
        anchors.fill: parent
        property point _pressedAt
        property bool _moving: false
        onPressed: function(mouse) {
            _pressedAt = Qt.point(mouse.x, mouse.y)
            _moving = false
        }
        onPositionChanged: function(mouse) {
            if (_moving || !pressed) return
            if (Math.abs(mouse.x - _pressedAt.x) + Math.abs(mouse.y - _pressedAt.y) <= 3) return
            _moving = true
            // Here and now, not on a later turn: AppKit moves the window only
            // while the mouse event that led here is the one it is handling.
            terminalWindow.startSystemMove()
        }
        onDoubleClicked: windowChrome.titleBarDoubleClicked(terminalWindow)
    }

    // Centred on the window's width, like the native title, while it fits
    // between the sidebar (or the buttons on the left) and the buttons on
    // the right; else moved over as far as it needs, then cut short.
    Text {
        id: titleText
        readonly property real _left: Math.max(dashboardButton.x + dashboardButton.width,
                                               titleBar._sidebarWidth) + 8
        readonly property real _right: trailingButtons.x - 8
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, Math.max(0, _right - _left))
        x: Math.max(_left, Math.min((titleBar.width - width) / 2, _right - width))
        text: terminalWindow.title
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.pixelSize: 13
        font.weight: Font.DemiBold
        color: titleBar._isDark ? "#F0F0F0" : "#1C1C1E"
        opacity: terminalWindow.active ? 1.0 : 0.5
    }

    // With one tab there is no tab strip: a tab carried here (TabCarry) goes
    // to the left or the right of the title.
    TabCarry.Mark {
        index: 0
        count: 1
        opacity: terminalTabs.count === 1 ? 1 : 0
        dark: titleBar._isDark
        width: 3
        height: 18
        anchors.verticalCenter: parent.verticalCenter
        x: after ? titleText.x + titleText.width + 14 : titleText.x - 17
    }

    // A button showing an SF Symbol, 28 high and as wide as its symbol plus
    // 6 on each side, so the gaps between symbols in a row are the same
    // whatever their widths. `text` is its tooltip, and its
    // name for VoiceOver. `shortcutKeys`, an Action's shortcut as written
    // there ("Meta+Shift+D"), follows the text in the tooltip as the menus
    // show it: "(⇧⌘D)". `lit` draws the symbol in the system's blue, as for
    // a thing that is on.
    component BarButton: ToolButton {
        id: barButton
        property string symbol: ""
        property bool dark: false
        property bool lit: false
        property real glyphOpacity: 1.0
        property string shortcutKeys: ""
        // Modifiers in the order macOS writes them, ⌃⌥⇧⌘. The app keeps Ctrl
        // and Meta apart (AA_MacDontSwapCtrlAndMeta): Meta is ⌘, Ctrl is ⌃.
        readonly property string _shortcutText: {
            var keys = barButton.shortcutKeys
            if (keys === "") return ""
            var key = keys.endsWith("++") ? "+" : keys.substring(keys.lastIndexOf("+") + 1)
            var mods = keys.substring(0, keys.length - key.length).split("+")
            return (mods.indexOf("Ctrl") >= 0 ? "\u2303" : "")
                 + (mods.indexOf("Alt") >= 0 ? "\u2325" : "")
                 + (mods.indexOf("Shift") >= 0 ? "\u21E7" : "")
                 + (mods.indexOf("Meta") >= 0 ? "\u2318" : "")
                 + key
        }
        readonly property string _tipText: _shortcutText === "" ? text
                                         : text + " (" + _shortcutText + ")"
        width: Math.max(20, Math.round(glyph.paintedWidth) + 12)
        height: 28
        padding: 0
        focusPolicy: Qt.NoFocus
        background: Rectangle {
            radius: 6
            color: barButton.pressed ? (barButton.dark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(0, 0, 0, 0.12))
                 : barButton.hovered ? (barButton.dark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.06))
                 : "transparent"
        }
        contentItem: Item {
            // The symbol fitted into 18 by 15, and exactly as large as it is
            // drawn, centred in the button, so that each symbol's middle is
            // the bar's, as the traffic lights' is. (Drawn in the 18 by 15
            // box itself, a symbol less high than the box sat at its top.)
            // The provider crops the symbol to what it draws, at twice its
            // size in points: sourceSize is that, in pixels.
            Image {
                id: glyph
                readonly property real _fit: sourceSize.width > 0 && sourceSize.height > 0
                    ? Math.min(36 / sourceSize.width, 30 / sourceSize.height) : 0
                anchors.centerIn: parent
                source: "image://sfsymbol/" + barButton.symbol + "?size=15&mono=1"
                        + (barButton.lit ? "&color=" + (barButton.dark ? "0a84ff" : "007aff")
                                         : "&dark=" + (barButton.dark ? "1" : "0"))
                width: sourceSize.width * _fit / 2
                height: sourceSize.height * _fit / 2
                fillMode: Image.PreserveAspectFit
                // Greyed while the button is disabled.
                opacity: barButton.enabled ? barButton.glyphOpacity : 0.35
            }
        }
        StyledToolTip {
            visible: barButton.hovered && !barButton.pressed && barButton.text !== ""
            delay: 700
            text: barButton._tipText
            dark: barButton.dark
        }
    }

    // Shows or hides the tab sidebar, as View > Show Sidebar (Hide Sidebar)
    // does: it triggers that action, and its tooltip has the action's text
    // and shortcut. The tab sidebar's top bar has it too, in full screen.
    // Lit while the expand lock (ExpandLockButton) has it shown.
    component SidebarButton: BarButton {
        symbol: "sidebar.left"
        lit: terminalTabs.expandLocked && terminalWindow.sidebarShown
        text: sidebarAction.text
        shortcutKeys: String(sidebarAction.shortcut)
        onClicked: sidebarAction.trigger()
    }

    SidebarButton {
        id: sidebarButton
        x: titleBar._rowStart
        anchors.verticalCenter: parent.verticalCenter
        dark: titleBar._isDark
    }

    // The Dashboard, as View > Show Dashboard (Hide Dashboard), lit while it
    // is open, with how many AI tools of every window need the person. It
    // stands right of the sidebar button, as far from it as the buttons on
    // the right are from each other; the tab sidebar's top bar has it there
    // too, in full screen. `tabs` is the window's TerminalTabs.
    component DashboardButton: BarButton {
        id: button
        property QtObject tabs: null
        readonly property int waiting: appRoot.agentsWaiting
        symbol: "crtplus.dashboard"
        lit: !!tabs && tabs.dashboardShown
        text: dashboardAction.text
        shortcutKeys: String(dashboardAction.shortcut)
        onClicked: dashboardAction.trigger()
        Accessible.description: waiting === 0 ? ""
                                : waiting === 1 ? qsTr("1 agent needs you") : qsTr("%1 agents need you").arg(waiting)
        // In the Dashboard's own orange for an AI tool that needs the
        // person, with the dark text read on it.
        CountBadge {
            count: button.waiting
            color: "#FFB020"
            textColor: "#1B1200"
        }
    }

    DashboardButton {
        id: dashboardButton
        x: sidebarButton.x + sidebarButton.width + 4
        anchors.verticalCenter: parent.verticalCenter
        tabs: terminalTabs
        dark: titleBar._isDark
    }

    // A count over the top right of its button; none at 0.
    component CountBadge: Rectangle {
        id: badge
        property int count: 0
        property color textColor: "white"
        visible: count > 0
        z: 1
        x: parent.width - 13
        y: 3
        height: 12
        width: Math.max(height, countText.implicitWidth + 6)
        radius: height / 2
        Text {
            id: countText
            anchors.centerIn: parent
            text: badge.count > 99 ? "99+" : String(badge.count)
            color: badge.textColor
            font.pixelSize: 9
            font.weight: Font.DemiBold
        }
    }

    // The bell, with `count` over its top right. The tab sidebar shows one
    // too, in full screen.
    component BellButton: BarButton {
        id: bell
        property int count: 0
        // Its count's red, which the » button's badge carries when the bell
        // is among the buttons it holds.
        readonly property color badgeColor: dark ? "#F2555A" : "#E5484D"
        symbol: "bell"
        glyphOpacity: count > 0 ? 1.0 : 0.6
        text: qsTr("Next Tab Asking for Attention")
        CountBadge {
            count: bell.count
            color: bell.badgeColor
        }
    }

    // Split the focused pane: beside it (Pane > Split Right) or under it
    // (Pane > Split Down). The tab sidebar shows them too, in full screen.
    // The buttons trigger the menus' actions, and are greyed when those are.
    component SplitButtons: Row {
        id: splitRow
        property bool dark: false
        spacing: 4
        BarButton {
            symbol: "rectangle.split.2x1"
            dark: splitRow.dark
            text: splitHorizontalAction.text
            shortcutKeys: String(splitHorizontalAction.shortcut)
            enabled: splitHorizontalAction.enabled
            onClicked: splitHorizontalAction.trigger()
        }
        BarButton {
            symbol: "rectangle.split.1x2"
            dark: splitRow.dark
            text: splitVerticalAction.text
            shortcutKeys: String(splitVerticalAction.shortcut)
            enabled: splitVerticalAction.enabled
            onClicked: splitVerticalAction.trigger()
        }
    }

    // The expand lock (TerminalTabs.toggleExpandLock), lit while it is on:
    // every pane the window shows takes its whole tab, picked from the
    // sidebar it shows.
    component ExpandLockButton: BarButton {
        property QtObject tabs: null
        readonly property bool on: !!tabs && tabs.expandLocked
        symbol: "arrow.up.left.and.arrow.down.right.rectangle"
        lit: on
        text: on ? qsTr("Unlock Full Expand") : qsTr("Lock Full Expand")
        onClicked: if (tabs) tabs.toggleExpandLock()
    }

    // The buttons at the bar's right end: the bell, with the window's unread
    // count, which selects the next tab that shows a badge; the file, whose
    // menu splits right with a file pane, a new file or one chosen in the
    // Open panel (New File, Open File…), lit while the tab in front has a
    // file pane; the browser, as Pane > Split Right with Browser, whose
    // menu, held down, turns Block Ads and Trackers on and off, lit while
    // the tab in front has a browser pane; the simulator, whose menu splits
    // right with an iOS simulator or an Android emulator (Pane > Split Right
    // with Simulator or with Android Simulator), lit while the tab in front has
    // either pane; the expand lock; the split buttons; and the +, as Shell >
    // New Tab. The tab sidebar's top bar has them too, in full screen.
    // `tabs` is the window's TerminalTabs.
    // The + shows no shortcut: New Tab's is a standard key, which
    // String(shortcut) gives as a number.
    // Given less `room` than they take, as the tab sidebar's top bar gives
    // them, the buttons that do not fit leave from the right end, and a »
    // there lists what they do, as a toolbar's overflow does; the bell, the
    // first, leaves last, and its count goes on the » with it.
    component TrailingButtons: Row {
        id: trailing
        property QtObject tabs: null
        property bool dark: false
        property real room: Infinity
        // Its buttons in their order, the split buttons as one; and how many
        // of them, from the left, it shows. By their widths, which do not
        // change as they are hidden.
        readonly property var _buttons: [bellButton, fileButton, browserButton, simulatorButton,
                                         expandLockButton, splitButtons, newTabButton]
        readonly property int _shown: {
            var all = -spacing
            for (var i = 0; i < _buttons.length; i++)
                all += _buttons[i].width + spacing
            if (all <= room)
                return _buttons.length
            var used = moreButton.width
            for (var j = 0; j < _buttons.length; j++) {
                used += _buttons[j].width + spacing
                if (used > room)
                    return j
            }
            return _buttons.length
        }
        spacing: 4
        BellButton {
            id: bellButton
            visible: trailing._shown > 0
            count: terminalWindow.badgeCount
            dark: trailing.dark
            onClicked: trailing.tabs.selectNextBadgedTab()
        }
        BarButton {
            id: fileButton
            visible: trailing._shown > 1
            // The sidebar's cards show a file pane with this symbol too.
            symbol: "doc.text"
            dark: trailing.dark
            lit: !!trailing.tabs && trailing.tabs.filePaneShown
            text: qsTr("Split Right with Editor")
            enabled: newFilePaneAction.enabled || openFilePaneAction.enabled
            onClicked: fileKindMenu.popup(fileButton, 0, fileButton.height)
            // A new file or one to open, beside the focused pane, under the
            // button.
            Menu {
                id: fileKindMenu
                MenuItem { action: newFilePaneAction }
                MenuItem { action: openFilePaneAction }
            }
        }
        BarButton {
            id: browserButton
            visible: trailing._shown > 2
            symbol: "globe"
            dark: trailing.dark
            lit: !!trailing.tabs && trailing.tabs.browserPaneShown
            text: splitBrowserRightAction.text
            shortcutKeys: String(splitBrowserRightAction.shortcut)
            enabled: splitBrowserRightAction.enabled
            onClicked: splitBrowserRightAction.trigger()
            // Held, the menu instead; the release is then no click.
            onPressAndHold: trailing.tabs.showBrowserMenu(this)
        }
        BarButton {
            id: simulatorButton
            visible: trailing._shown > 3
            symbol: "ipodtouch"
            dark: trailing.dark
            lit: !!trailing.tabs && trailing.tabs.simulatorPaneShown
            text: qsTr("Split Right with Simulator")
            enabled: splitSimulatorRightAction.enabled || splitAndroidRightAction.enabled
            onClicked: simulatorKindMenu.popup(simulatorButton, 0, simulatorButton.height)
            // Which kind of device to split right with, under the button.
            Menu {
                id: simulatorKindMenu
                MenuItem {
                    text: qsTr("iOS Simulator")
                    enabled: splitSimulatorRightAction.enabled
                    onTriggered: splitSimulatorRightAction.trigger()
                }
                MenuItem {
                    text: qsTr("Android Simulator")
                    enabled: splitAndroidRightAction.enabled
                    onTriggered: splitAndroidRightAction.trigger()
                }
            }
        }
        ExpandLockButton {
            id: expandLockButton
            visible: trailing._shown > 4
            tabs: trailing.tabs
            dark: trailing.dark
        }
        SplitButtons {
            id: splitButtons
            visible: trailing._shown > 5
            dark: trailing.dark
        }
        BarButton {
            id: newTabButton
            visible: trailing._shown > 6
            symbol: "plus"
            dark: trailing.dark
            text: newTabAction.text
            onClicked: newTabAction.trigger()
        }
        // The buttons left out, each a row of its menu, or one for each of
        // its menu's rows, as the menu bar names them.
        BarButton {
            id: moreButton
            visible: trailing._shown < trailing._buttons.length
            symbol: "chevron.right.2"
            dark: trailing.dark
            text: qsTr("More")
            onClicked: moreMenu.popup(moreButton, 0, moreButton.height)
            CountBadge {
                count: bellButton.visible ? 0 : bellButton.count
                color: bellButton.badgeColor
            }
            Menu {
                id: moreMenu
                // As wide as its longest row: the style's width, 200 for any
                // rows, cut "Split Right with Android Simulator" short.
                width: {
                    var widest = implicitWidth
                    for (var i = 0; i < count; i++) {
                        var row = itemAt(i)
                        if (row)
                            widest = Math.max(widest, row.implicitWidth + leftPadding + rightPadding)
                    }
                    return widest
                }
                MenuItem {
                    text: bellButton.text
                    visible: !bellButton.visible
                    height: visible ? implicitHeight : 0
                    onTriggered: trailing.tabs.selectNextBadgedTab()
                }
                MenuSeparator {
                    visible: !fileButton.visible && !bellButton.visible
                    height: visible ? implicitHeight : 0
                }
                MenuItem {
                    action: newFilePaneAction
                    visible: !fileButton.visible
                    height: visible ? implicitHeight : 0
                }
                MenuItem {
                    action: openFilePaneAction
                    visible: !fileButton.visible
                    height: visible ? implicitHeight : 0
                }
                MenuItem {
                    action: splitBrowserRightAction
                    visible: !browserButton.visible
                    height: visible ? implicitHeight : 0
                }
                // The web button's menu, held down (TerminalTabs'
                // browserMenu), which no press here reaches. Its items are
                // TerminalTabs' own components, which this file cannot use:
                // TerminalTabs holds the tab sidebar, which holds this.
                MenuItem {
                    text: qsTr("Block Ads and Trackers")
                    checkable: true
                    visible: !browserButton.visible
                    height: visible ? implicitHeight : 0
                    // A Binding, not a plain one, which a click would break:
                    // Settings > Web changes it too.
                    Binding on checked { value: appSettings.browserBlockAds }
                    onTriggered: appSettings.browserBlockAds = checked
                }
                MenuItem {
                    text: qsTr("Clear Browsing Data…")
                    visible: !browserButton.visible
                    height: visible ? implicitHeight : 0
                    // Asks once the click that closes the menu is done.
                    onTriggered: if (trailing.tabs) Qt.callLater(trailing.tabs.clearBrowsingData)
                }
                MenuItem {
                    action: splitSimulatorRightAction
                    visible: !simulatorButton.visible
                    height: visible ? implicitHeight : 0
                }
                MenuItem {
                    action: splitAndroidRightAction
                    visible: !simulatorButton.visible
                    height: visible ? implicitHeight : 0
                }
                MenuSeparator {
                    visible: !expandLockButton.visible && !simulatorButton.visible
                    height: visible ? implicitHeight : 0
                }
                MenuItem {
                    text: expandLockButton.text
                    visible: !expandLockButton.visible
                    height: visible ? implicitHeight : 0
                    onTriggered: if (trailing.tabs) trailing.tabs.toggleExpandLock()
                }
                MenuSeparator {
                    visible: !splitButtons.visible && !expandLockButton.visible
                    height: visible ? implicitHeight : 0
                }
                MenuItem {
                    action: splitHorizontalAction
                    visible: !splitButtons.visible
                    height: visible ? implicitHeight : 0
                }
                MenuItem {
                    action: splitVerticalAction
                    visible: !splitButtons.visible
                    height: visible ? implicitHeight : 0
                }
                MenuItem {
                    action: newTabAction
                    visible: !newTabButton.visible
                    height: visible ? implicitHeight : 0
                }
            }
        }
    }

    TrailingButtons {
        id: trailingButtons
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        tabs: terminalTabs
        dark: titleBar._isDark
    }
}
