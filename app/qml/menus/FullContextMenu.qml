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
import "../utils.js" as Utils

Menu {
    id: contextmenu
    // The app's palette comes out mixed on macOS: a light base with dark-mode
    // text, so every item was drawn white on white. The menu takes both from one
    // place, whether macOS is dark, per state; submenus get the same palette
    // (they do not inherit it).
    readonly property bool _dark: Application.styleHints.colorScheme === Qt.ColorScheme.Dark
    palette.active.base: _dark ? "#262626" : "#ffffff"
    palette.inactive.base: _dark ? "#262626" : "#ffffff"
    palette.disabled.base: _dark ? "#262626" : "#ffffff"
    palette.active.text: _dark ? "#e6e6e6" : "#1d1d1f"
    palette.inactive.text: _dark ? "#e6e6e6" : "#1d1d1f"
    palette.disabled.text: _dark ? "#6e6e6e" : "#a6a6a6"
    property string openFilePath: ""
    property int openFileCoordX: 0
    property int openFileCoordY: 0
    property bool hasSelection: false
    property bool isRemoteSession: false
    property bool isFile: false
    property bool isFolder: false
    property bool isLink: false
    property bool hasOpenTarget: isFile || isFolder || isLink
    // The file or folder on this Mac the path under the pointer names, as an
    // absolute path, for Show in Finder; "" when it names none here (a link,
    // a remote session's path, a path to nothing).
    property string finderPath: ""
    property bool optionHeld: false
    property bool hasClipboardText: false

    Timer {
        interval: Utils.modifierPollInterval; repeat: true
        running: contextmenu.visible
        onTriggered: contextmenu.optionHeld = fileIO.isOptionPressed()
    }
    // A browser pane's page is drawn over the whole window: it is frozen while
    // this menu is open (TerminalTabs.browsersFrozen), or it would hide it.
    onVisibleChanged: terminalTabs.paneMenuShown(contextmenu, visible)
    // Set by the Translate item, shown and cleared once the menu has closed.
    property string _textToTranslate: ""
    onClosed: {
        optionHeld = false
        if (_textToTranslate !== "") {
            translationPopover.show(_textToTranslate, contextmenu.parent, contextmenu.x, contextmenu.y)
            _textToTranslate = ""
        }
    }
    onAboutToShow: {
        hasClipboardText = fileIO.clipboardHasText()
        hasSelection = kterminal.hasSelection()
        _reloadAutoAnswerPhrases()
        _reloadAutoAnswerPolicy()
    }

    // Tri-state for THIS pane's tab. Seeded explicitly on every open rather than
    // bound: a checkable MenuItem's click assigns `checked` imperatively and
    // permanently breaks any binding on it.
    function _reloadAutoAnswerPolicy() {
        var idx = terminalContainer.tabIndex
        var aa = "inherit"
        if (idx >= 0 && idx < terminalTabs.tabsModel.count)
            aa = terminalTabs.tabsModel.get(idx).autoAnswer || "inherit"
        aaInheritItem.checked = (aa === "inherit")
        aaOnItem.checked = (aa === "on")
        aaOffItem.checked = (aa === "off")
    }

    // Local mirror of THIS pane's armed set, rebuilt on every open. The
    // clear+repopulate is load-bearing: a clicked MenuItem assigns `checked`
    // imperatively and permanently breaks any binding on it, so each open must
    // destroy and recreate the delegates to get a fresh `checked: armed`
    // binding. Role names avoid `id` (reserved) and `text` (collides with
    // MenuItem.text).
    ListModel { id: autoAnswerPhraseModel }

    function _reloadAutoAnswerPhrases() {
        autoAnswerPhraseModel.clear()
        // Read at use time -- autoAnswerEnabledPhrases() is Q_INVOKABLE with no
        // NOTIFY, so a binding would evaluate once and then go stale.
        var armedIds = terminalContainer.autoAnswerArmedPhrases()
        var list = appSettings.autoAnswerPhrases || []
        for (var i = 0; i < list.length; i++) {
            if (!list[i].id) continue
            autoAnswerPhraseModel.append({ "pid": list[i].id,
                                           "label": list[i].text,
                                           "armed": armedIds.indexOf(list[i].id) >= 0 })
        }
    }

    function _toggleAutoAnswerPhrase(row, phraseId) {
        var cur = autoAnswerPhraseModel.get(row)
        if (!cur) return
        // Take the next state from the MODEL, not from MenuItem.checked, whose
        // binding the click has already broken.
        var next = !cur.armed
        autoAnswerPhraseModel.setProperty(row, "armed", next)
        terminalContainer.setAutoAnswerPhraseArmed(phraseId, next)
    }

    // -- Open Browser (a right click on no path, link or selection) --
    // Split Right with Browser under a shorter name: the action's guard and
    // its Home Page or start page. It splits the focused pane, which the
    // right click opening this menu made this one.
    MenuItem {
        text: qsTr("Open Browser")
        visible: !contextmenu.hasOpenTarget && !contextmenu.hasSelection
        height: visible ? implicitHeight : 0
        onTriggered: splitBrowserRightAction.trigger()
    }
    // A file pane beside it, as Open Browser opens a browser pane: a new
    // file, or one chosen in the Open panel.
    MenuItem {
        action: newFilePaneAction
        visible: !contextmenu.hasOpenTarget && !contextmenu.hasSelection
        height: visible ? implicitHeight : 0
    }
    MenuItem {
        action: openFilePaneAction
        visible: !contextmenu.hasOpenTarget && !contextmenu.hasSelection
        height: visible ? implicitHeight : 0
    }
    MenuSeparator {
        visible: !contextmenu.hasOpenTarget && !contextmenu.hasSelection
        height: visible ? implicitHeight : 0
    }

    // -- Open file/folder/link items (contextual) --
    MenuItem {
        text: qsTr("Open File")
        visible: contextmenu.hasOpenTarget
        height: visible ? implicitHeight : 0
        enabled: contextmenu.isFile
        onTriggered: terminalContainer.actionOpenFile(contextmenu.openFileCoordX, contextmenu.openFileCoordY, contextmenu.openFilePath)
    }
    MenuItem {
        text: contextmenu.optionHeld ? qsTr("Open File in New Pane Right") : qsTr("Open File in New Pane")
        visible: contextmenu.hasOpenTarget
        height: visible ? implicitHeight : 0
        enabled: contextmenu.isFile
        onTriggered: terminalContainer.actionOpenFileInSplit(contextmenu.openFileCoordX, contextmenu.openFileCoordY, contextmenu.openFilePath,
            contextmenu.optionHeld ? Qt.Horizontal : Qt.Vertical)
    }
    MenuItem {
        text: qsTr("Open Folder")
        visible: contextmenu.hasOpenTarget
        height: visible ? implicitHeight : 0
        enabled: contextmenu.isFolder
        onTriggered: terminalContainer.actionOpenFolder(contextmenu.openFilePath)
    }
    MenuItem {
        text: contextmenu.optionHeld ? qsTr("Open Folder in New Pane Right") : qsTr("Open Folder in New Pane")
        visible: contextmenu.hasOpenTarget
        height: visible ? implicitHeight : 0
        enabled: contextmenu.isFolder
        onTriggered: terminalContainer.actionOpenFolderInSplit(contextmenu.openFilePath,
            contextmenu.optionHeld ? Qt.Horizontal : Qt.Vertical)
    }
    // A folder is selected in the one it is in, as Finder's own item does;
    // Open Folder opens it.
    MenuItem {
        text: qsTr("Show in Finder")
        visible: contextmenu.hasOpenTarget
        height: visible ? implicitHeight : 0
        enabled: contextmenu.finderPath !== ""
        onTriggered: shareHelper.showInFinder(contextmenu.finderPath)
    }
    MenuItem {
        text: qsTr("Open Link")
        visible: contextmenu.hasOpenTarget
        height: visible ? implicitHeight : 0
        enabled: contextmenu.isLink
        onTriggered: terminalContainer.actionOpenLink(contextmenu.openFileCoordX, contextmenu.openFileCoordY)
    }
    MenuSeparator {
        visible: contextmenu.hasOpenTarget
        height: visible ? implicitHeight : 0
    }

    // -- Copy & Paste (always visible) --
    MenuItem {
        // While a TUI holds mouse tracking (claude's fullscreen renderer, vim,
        // htop), a plain drag is ENCODED AND SENT TO THE APP rather than making a
        // selection, so nothing is selected and Copy sits greyed out with no clue
        // why. Shift is the override (TerminalDisplay honours ShiftModifier on
        // press/drag/release/wheel), but nothing on screen says so, and the
        // disabled Copy item is exactly where someone looks when they cannot copy.
        //
        // Only relabelled in that specific dead-end: mouse tracking on, nothing
        // selected, and no path under the cursor to fall back on. With a selection
        // (Shift-dragged) or a path, Copy is enabled and reads normally.
        readonly property bool mouseGrabbedSelection:
            kterminal.terminalUsesMouse && !contextmenu.hasSelection
            && contextmenu.openFilePath === ""
        text: mouseGrabbedSelection ? qsTr("Copy — hold \u21E7 to select") : qsTr("Copy")
        enabled: contextmenu.hasSelection || contextmenu.openFilePath !== ""
        onTriggered: {
            if (contextmenu.hasSelection)
                kterminal.copyClipboard()
            else
                kterminal.copyTextToClipboard(contextmenu.openFilePath)
        }
    }
    // The system translation popover for the selection (macOS 14.4 and later).
    // The text is taken when the item is chosen; the popover opens once the menu
    // has closed, pointing at where the menu was opened.
    MenuItem {
        text: qsTr("Translate")
        visible: contextmenu.hasSelection && translationPopover.available
        height: visible ? implicitHeight : 0
        onTriggered: contextmenu._textToTranslate = kterminal.selectedText()
    }
    MenuItem {
        text: qsTr("Paste")
        enabled: contextmenu.hasClipboardText
        onTriggered: kterminal.pasteClipboard()
    }
    // This pane, while the person has it handed over to an AI tool. The tab
    // bar's menu offers the same, but a window with one tab shows no tab bar.
    MenuItem {
        text: qsTr("Take Back from AI")
        visible: ksession.sessionId !== ""
                 && sessionManager.handovers[ksession.sessionId] !== undefined
        height: visible ? implicitHeight : 0
        onTriggered: sessionManager.takeBackTab(ksession.sessionId)
    }
    // This pane's session, while a remote client is attached to it and the
    // pane is left live (appSettings.lockRemotePanes off): what the cover's
    // Restore Control does on a locked pane (TerminalContainer). The daemon
    // detaches every remote client from this session only; they stay
    // connected, and attached to their other sessions. No device name in the
    // label: it comes from the remote client, and the style's label reads
    // markup. The pane header's binoculars name it, and a click on them does
    // the same as this (SplitPane).
    MenuItem {
        text: qsTr("Disconnect Device from This Pane")
        visible: ksession.remoteOwnsSize && !appSettings.lockRemotePanes
        height: visible ? implicitHeight : 0
        onTriggered: ksession.restoreSessionControl()
    }
    // The pane's frame back at its profile's Size and Radius, while it has
    // either of its own (its corners dragged, SplitPane's frameCornerDrag).
    // The action acts on the focused pane, which the right click opening
    // this menu made this one, as the expand items below do.
    MenuItem {
        action: resetFrameAction
        visible: resetFrameAction.enabled
        height: visible ? implicitHeight : 0
    }

    // -- The pane over the others (the Pane menu's expand items) --
    // Only in a split tab: on a tab's only pane none applies, ever.
    readonly property bool _expandItemsShown: expandPaneWideAction.enabled || expandPaneTallAction.enabled
                                              || expandPaneWholeAction.enabled
    MenuSeparator {
        visible: contextmenu._expandItemsShown || movePaneAction.enabled
        height: visible ? implicitHeight : 0
    }
    // The pane to another place of its tab (TerminalTabs.startPaneMove):
    // only in a split tab.
    MenuItem {
        action: movePaneAction
        visible: movePaneAction.enabled
        height: visible ? implicitHeight : 0
    }
    // One of them, shown with the others (`shown`).
    component ExpandItem: MenuItem {
        property bool shown: false
        visible: shown
        height: visible ? implicitHeight : 0
    }
    ExpandItem { action: expandPaneWideAction; shown: contextmenu._expandItemsShown }
    ExpandItem { action: expandPaneTallAction; shown: contextmenu._expandItemsShown }
    ExpandItem { action: expandPaneWholeAction; shown: contextmenu._expandItemsShown }
    ExpandItem { action: expandPaneLeftAction; shown: contextmenu._expandItemsShown }
    ExpandItem { action: expandPaneRightAction; shown: contextmenu._expandItemsShown }
    ExpandItem { action: expandPaneUpAction; shown: contextmenu._expandItemsShown }
    ExpandItem { action: expandPaneDownAction; shown: contextmenu._expandItemsShown }

    // -- Submenus mirroring the menu bar --
    MenuSeparator {}

    Menu {
        palette: contextmenu.palette
        title: qsTr("Shell")
        MenuItem { action: newWindowAction }
        MenuItem { action: newTabAction }
        MenuItem { action: reopenClosedTabAction }
        MenuSeparator {}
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
        MenuSeparator {}
        MenuItem { action: renameWindowAction }
        MenuItem {
            text: qsTr("Reset Window Name")
            enabled: terminalTabs.customWindowTitle !== ""
            onTriggered: terminalTabs.resetWindowTitle()
        }
        MenuItem { action: windowNoteAction }
        MenuSeparator {}
        MenuItem { action: closeWindowAction }
    }
    // The menu bar's Pane menu, in groups: how the pane looks, the splits
    // and how they are laid out, moving between panes, the pane's name and
    // note, and the pane leaving its tab. Its expand items, and Reset
    // Frame, are in the menu itself, above.
    Menu {
        palette: contextmenu.palette
        title: qsTr("Pane")
        MenuItem { action: paneHeaderAction }
        MenuItem { action: dimPanesAction }
        MenuSeparator {}
        Menu {
            palette: contextmenu.palette
            title: qsTr("Split")
            MenuItem { action: splitHorizontalAction }
            MenuItem { action: splitVerticalAction }
            MenuSeparator {}
            MenuItem { action: splitBrowserRightAction }
            MenuItem { action: splitBrowserDownAction }
            MenuSeparator {}
            MenuItem { action: splitSimulatorRightAction }
            MenuItem { action: splitSimulatorDownAction }
            MenuItem { action: splitAndroidRightAction }
            MenuItem { action: splitAndroidDownAction }
        }
        MenuItem { action: swapPanesAction }
        MenuItem { action: rotateSplitAction }
        MenuSeparator {}
        MenuItem { action: nextPaneAction }
        MenuItem { action: previousPaneAction }
        MenuSeparator {}
        MenuItem { action: renamePaneAction }
        MenuItem { action: resetPaneNameAction }
        MenuItem { action: paneNoteAction }
        MenuSeparator {}
        MenuItem { action: detachPaneAction }
        MenuItem { action: closePaneAction }
    }
    Menu {
        palette: contextmenu.palette
        title: qsTr("Auto-Answer")

        // Per-TAB policy (fans out to every pane in the tab) -- moved here from
        // the tab's own right-click menu, which was unreachable in a single-tab
        // window because the tab row is hidden when there is only one tab.
        Menu {
            palette: contextmenu.palette
            title: qsTr("Permissions")
            MenuItem {
                id: aaInheritItem
                text: qsTr("Inherit Global Setting")
                checkable: true
                autoExclusive: true
                onTriggered: terminalTabs.setTabAutoAnswer(terminalContainer.tabIndex, "inherit")
            }
            MenuItem {
                id: aaOnItem
                text: qsTr("On")
                checkable: true
                autoExclusive: true
                onTriggered: terminalTabs.setTabAutoAnswer(terminalContainer.tabIndex, "on")
            }
            MenuItem {
                id: aaOffItem
                text: qsTr("Off")
                checkable: true
                autoExclusive: true
                onTriggered: terminalTabs.setTabAutoAnswer(terminalContainer.tabIndex, "off")
            }
        }

        // Per-PANE armed phrase set. Deliberately a different scope from
        // Permissions above: each split pane is its own session with its own
        // armed set, which is what the client edits too.
        Menu {
            palette: contextmenu.palette
            title: qsTr("Phrases")

            // Static items first, Repeater last -- the ordering proven elsewhere in
            // this app's menus.
            MenuItem {
                text: qsTr("Reset to Global Defaults")
                enabled: terminalContainer.autoAnswerPhrasesExplicit
                onTriggered: {
                    terminalContainer.applyAutoAnswerPhrases()
                    terminalContainer.autoAnswerPhrasesExplicit = false
                }
        }
        MenuItem {
            text: qsTr("No trigger phrases configured")
            enabled: false
            visible: autoAnswerPhraseModel.count === 0
            height: visible ? implicitHeight : 0
        }
        MenuSeparator {}

        Repeater {
            model: autoAnswerPhraseModel
            MenuItem {
                required property int index
                required property string pid
                required property string label
                required property bool armed
                text: label
                checkable: true
                checked: armed
                onTriggered: contextmenu._toggleAutoAnswerPhrase(index, pid)
            }
            }
        }
    }
    Menu {
        palette: contextmenu.palette
        id: profilesMenu
        title: qsTr("Profiles")
        Repeater {
            model: appSettings.profilesList
            MenuItem {
                id: profileItem
                required property int index
                required property string obj_string
                text: appSettings.profilesList.get(index).text
                checkable: true
                checked: index === terminalWindow.profileSettings.currentProfileIndex
                enabled: obj_string !== ""
                // A profile's name, an AI tool's among them, is plain text,
                // which the style's own label would read as markup. Laid out
                // as that label is: after the check mark, in the same colors.
                contentItem: Text {
                    readonly property real indicatorPadding: profileItem.indicator
                                                             ? profileItem.indicator.width + profileItem.spacing : 0
                    leftPadding: !profileItem.mirrored ? indicatorPadding : 0
                    rightPadding: profileItem.mirrored ? indicatorPadding : 0
                    text: profileItem.text
                    font: profileItem.font
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                    color: profileItem.down || profileItem.highlighted ? profileItem.palette.highlightedText
                                                                       : profileItem.palette.text
                }
                onTriggered: {
                    terminalWindow.profileSettings.currentProfileIndex = index
                    terminalTabs.loadProfileForCurrentTab(obj_string)
                }
            }
        }
    }
    MenuItem { action: showAboutAction }

    MenuSeparator {}
    MenuItem { action: showsettingsAction }
}
