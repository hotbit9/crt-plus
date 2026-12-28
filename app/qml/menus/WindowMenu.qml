/*******************************************************************************
* Copyright (c) 2013-2021 "Filippo Scognamiglio"
* https://github.com/Swordfish90/cool-retro-term
*
* This file is part of cool-retro-term.
*
* cool-retro-term is free software: you can redistribute it and/or modify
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
import QtQuick 2.2
import QtQuick.Controls 2.3

MenuBar {
    id: defaultMenuBar
    visible: true

    Menu {
        title: qsTr("Shell")
        MenuItem { action: newWindowAction }
        Menu {
            title: qsTr("New Window with Profile")
            Repeater {
                model: appSettings.profilesList
                MenuItem {
                    required property int index
                    required property string obj_string
                    // Read once more as a row is removed, before the row goes.
                    text: { var row = appSettings.profilesList.get(index); return row ? row.text : "" }
                    enabled: obj_string !== ""
                    onTriggered: appRoot.createWindow(obj_string)
                }
            }
        }
        MenuItem { action: newTabAction }
        MenuItem { action: reopenClosedTabAction }
        MenuItem { action: nextTabAction }
        MenuItem { action: previousTabAction }
        MenuItem { action: moveTabAction }
        MenuSeparator { }
        MenuItem { action: renameTabAction }
        MenuItem {
            text: qsTr("Reset Tab Name")
            enabled: {
                var entry = terminalTabs.tabsModel.get(terminalTabs.currentIndex)
                return entry ? entry.customTitle !== "" : false
            }
            onTriggered: terminalTabs.resetCustomTitle(terminalTabs.currentIndex)
        }
        MenuItem { action: tabNoteAction }
        MenuSeparator { }
        MenuItem { action: renameWindowAction }
        MenuItem {
            text: qsTr("Reset Window Name")
            enabled: terminalTabs.customWindowTitle !== ""
            onTriggered: terminalTabs.resetWindowTitle()
        }
        MenuItem { action: windowNoteAction }
        MenuSeparator { }
        MenuItem { action: closeWindowAction }
    }
    Menu {
        id: paneMenu
        title: qsTr("Pane")
        MenuItem { action: splitHorizontalAction }
        MenuItem { action: splitVerticalAction }
        MenuItem { action: splitBrowserRightAction }
        MenuItem { action: splitBrowserDownAction }
        MenuItem { action: splitSimulatorRightAction }
        MenuItem { action: splitSimulatorDownAction }
        MenuItem { action: splitAndroidRightAction }
        MenuItem { action: splitAndroidDownAction }
        MenuItem { action: swapPanesAction }
        MenuItem { action: rotateSplitAction }
        MenuItem { action: dimPanesAction }
        MenuItem { action: paneHeaderAction }
        MenuItem { action: repliesOnlyAction }
        Menu {
            title: qsTr("Chat View Look")
            MenuItem { action: repliesLookOwnAction }
            MenuItem { action: repliesLookColorsAction }
            MenuItem { action: repliesLookFontAction }
            MenuSeparator { }
            MenuItem { action: repliesEffectsAction }
        }
        MenuItem { action: readRepliesAloudAction }
        MenuItem { action: orchestratorAction }
        OrchestratorRulesMenu { host: paneMenu }
        MenuItem { action: resetFrameAction }
        MenuSeparator {}
        MenuItem { action: expandPaneWideAction }
        MenuItem { action: expandPaneTallAction }
        MenuItem { action: expandPaneWholeAction }
        MenuItem { action: expandPaneLeftAction }
        MenuItem { action: expandPaneRightAction }
        MenuItem { action: expandPaneUpAction }
        MenuItem { action: expandPaneDownAction }
        MenuSeparator {}
        MenuItem { action: nextPaneAction }
        MenuItem { action: previousPaneAction }
        MenuSeparator {}
        MenuItem { action: renamePaneAction }
        MenuItem { action: resetPaneNameAction }
        MenuItem { action: paneNoteAction }
        MenuItem { action: clearHistoryAction }
        MenuSeparator {}
        MenuItem { action: detachPaneAction }
        MenuItem { action: closePaneAction }
    }
    Menu {
        title: qsTr("Edit")
        MenuItem { action: copyAction }
        MenuItem { action: pasteAction }
        MenuSeparator {}
        MenuItem { action: showsettingsAction }
    }
    Menu {
        id: viewMenu
        title: qsTr("View")
        MenuItem { action: sidebarAction }
        MenuItem { action: nextCardAction }
        MenuItem { action: previousCardAction }
        MenuItem { action: dashboardAction }
        MenuSeparator { }
        MenuItem { action: zoomIn }
        MenuItem { action: zoomOut }
        MenuItem { action: actualPageSizeAction }
    }
    Menu {
        id: windowMenu
        title: qsTr("Window")
        MenuItem { action: minimizeAction }
        MenuItem { action: nextWindowAction }
        MenuSeparator { }
        Repeater {
            model: appRoot.windows.length
            MenuItem {
                id: windowEntry
                required property int index
                contentItem: Label {
                    text: windowEntry.text
                    textFormat: Text.PlainText
                    font: windowEntry.font
                    color: windowEntry.palette.text
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                    leftPadding: windowEntry.indicator ? windowEntry.indicator.width + windowEntry.spacing : 0
                }
                text: appRoot.windows[index] ? (appRoot.windows[index].title || "CRT Plus") : "CRT Plus"
                checkable: true
                checked: appRoot.windows[index] === appRoot.activeTerminalWindow
                onTriggered: {
                    var win = appRoot.windows[index]
                    if (win) {
                        win.raise()
                        win.requestActivate()
                    }
                }
            }
        }
    }
    Menu {
        id: profilesMenu
        title: qsTr("Profiles")
        Repeater {
            model: appSettings.profilesList
            MenuItem {
                required property int index
                required property string obj_string
                // Read once more as a row is removed, before the row goes.
                text: { var row = appSettings.profilesList.get(index); return row ? row.text : "" }
                checkable: true
                checked: index === terminalWindow.menuProfile.currentProfileIndex
                enabled: obj_string !== ""
                onTriggered: {
                    if (terminalWindow.dashboardPanel && terminalWindow.dashboardPanel.terminal) {
                        appRoot.giveProfile(terminalWindow.dashboardPanel.leaf, index, obj_string)
                        return
                    }
                    terminalWindow.profileSettings.currentProfileIndex = index
                    terminalTabs.loadProfileForCurrentTab(obj_string)
                }
            }
        }
    }
    Menu {
        title: qsTr("Help")
        MenuItem { action: showHelpAction }
        MenuItem { action: showShortcutsAction }
        MenuItem {
            action: showAboutAction
        }
    }
}
