/*******************************************************************************
* Copyright (c) 2026 "Alex Fabri"
* https://crtplus.fromhelloworld.com
* https://github.com/hotbit9/cool-retro-term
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
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import CoolRetroTerm 1.0

import "Components"
import "menus" as Menus
import "utils.js" as Utils
import "AiCatalog.js" as AiCatalog

Item {
    id: splitPaneRoot

    // -1 = leaf, Qt.Horizontal = side-by-side, Qt.Vertical = stacked
    property int splitOrientation: -1
    readonly property bool isLeaf: splitOrientation === -1

    property TerminalContainer terminal: null
    // What a leaf shows: "terminal", "browser" for a web page in place of a
    // terminal, "simulator" for a simulated device's screen, "android" for
    // an Android emulator's, or "file" for a file. A browser, simulator,
    // Android or file pane starts no shell and has no session, so no
    // profile, badge or note of its own either.
    property string paneKind: "terminal"
    readonly property bool isBrowser: isLeaf && paneKind === "browser"
    readonly property bool isSimulator: isLeaf && paneKind === "simulator"
    readonly property bool isAndroid: isLeaf && paneKind === "android"
    readonly property bool isFile: isLeaf && paneKind === "file"
    // A browser pane's page (browserComponent), as `terminal` is a terminal
    // pane's: it goes with the pane through splits, promotions and swaps.
    property Item browser: null
    // A simulator pane's screen (simulatorComponent), which goes with its
    // pane as a page does.
    property Item simulator: null
    // The controls of its device, or its Android pane's, in the footer, each
    // as { control, symbol, label, failed }: the Dashboard's window has some
    // of them too (DashboardPanel).
    readonly property var deviceControls: simulator ? simulatorDeviceButtons.controls
                                        : android ? androidDeviceButtons.controls : []
    // An Android pane's screen (androidComponent), which goes with its pane
    // as a simulated device's does. Laid out and drawn as a simulator pane
    // is, with its header, its footer and its frame (Settings > Simulator);
    // where a simulator pane is named below, so is an Android pane, unless
    // it says otherwise.
    property Item android: null
    // A file pane's view (fileComponent), which goes with its pane as a page
    // does. A native view over the window as a page is, frozen and dimmed as
    // one is (_browserFrozen, _browserOpacity); where a browser pane's page
    // is named below for that, so is a file pane's view.
    property Item fileView: null
    // Whether the Dashboard's window shows its page, screen or file meanwhile
    // (ContentPlace), and this pane says so in its place.
    readonly property bool contentAway: {
        var content = browser || simulator || android || fileView
        return !!content && !!content.place.host
    }
    // Whether this pane, or one inside it, is a simulator or Android pane: the
    // window bar's simulator button is lit while the tab in front has one.
    readonly property bool hasSimulatorPane: isLeaf ? !!simulator || !!android
        : (!!child1 && child1.hasSimulatorPane) || (!!child2 && child2.hasSimulatorPane)
    // Whether this pane, or one inside it, is a browser pane: the window bar's
    // browser button is lit while the tab in front has one.
    readonly property bool hasBrowserPane: isLeaf ? !!browser
        : (!!child1 && child1.hasBrowserPane) || (!!child2 && child2.hasBrowserPane)
    // Whether this pane, or one inside it, is a file pane: the window bar's
    // file button is lit while the tab in front has one.
    readonly property bool hasFilePane: isLeaf ? !!fileView
        : (!!child1 && child1.hasFilePane) || (!!child2 && child2.hasFilePane)
    property QtObject paneProfileSettings: null
    // The terminal's zoom (View > Zoom In, Zoom Out) kept for each profile
    // picked in this pane, while the app runs: by the profile's saved
    // string, so that a profile saved or edited since, deleted, renamed or
    // moved in the list takes nothing of it (TerminalTabs._keepPaneZoom).
    property var _profileZooms: ({})
    // The saved string of the profile last picked here; "" before any.
    property string _profileKey: ""
    // Its row in the list when it was picked.
    property int _profileKeyIndex: -1
    // Zoomed since that profile was picked.
    property bool _zoomed: false
    // The profile the pane is drawn in: its own, else the window's.
    readonly property QtObject effectiveProfile: paneProfileSettings || terminalWindow.profileSettings
    property Item splitView: null
    // The share of a restored split that its first child had when saved, or
    // the half of a split made in a tab not shown yet (0: none), held until
    // its divider is dragged, or one beside it that resizes it, as it is
    // dragged (_holdNeighbourSide) and as it is let go or moved for an AI
    // tool (_resizeNeighbourSide), or one of its row with Cmd held
    // (_sizeRun). SplitView keeps the first child's size in pixels and gives
    // the second whatever is left, so a ratio applied while the window is
    // still reaching its size, or to a tab not shown yet, would drift.
    property real _restoredRatio: 0
    onWidthChanged: {
        if (_restoredRatio > 0) _applySplitRatio(_restoredRatio)
        if (!parentSplitPane && inBackgroundTab) Qt.callLater(_placeHiddenPanes)
    }
    onHeightChanged: {
        if (_restoredRatio > 0) _applySplitRatio(_restoredRatio)
        if (!parentSplitPane && inBackgroundTab) Qt.callLater(_placeHiddenPanes)
    }
    onInBackgroundTabChanged: if (inBackgroundTab) Qt.callLater(_placeHiddenPanes)
    property Item child1: null
    property Item child2: null
    property Item parentSplitPane: null
    property bool isFocused: true
    property bool shouldHaveFocus: false
    // Set on the root pane of a tab that is not shown (TerminalTabs): its
    // terminals set their sessions' size while hidden.
    property bool inBackgroundTab: false
    property bool _skipAutoCreate: false
    property bool _alive: true
    property string initialWorkDir: ""
    // A whole command line for a tab opened on request (TerminalTabs'
    // addTabForAgent), run through the person's login shell.
    property string initialCommand: ""
    // Set for a tab an AI opened behind the one being used. Leaving the tab
    // selection alone is not enough: a terminal takes keyboard focus as it
    // starts (autoFocusOnStart defaults to true), so without this the tab
    // stayed where it was while the keys went to the hidden one.
    property bool openedInBackground: false
    property bool _syncingPaneProfile: false
    property var _splitPaneComponentCache: null
    // When a leaf is promoted via removeChild, the survivor SplitPane is kept
    // as a transparent wrapper so the terminal inside it never gets reparented
    // (reparenting QQuickPaintedItem + ShaderEffect chains corrupts rendering).
    property Item _terminalWrapper: null

    // The name the person gave this pane, separate from its tab's; empty means
    // the automatic title. It follows the pane's terminal through splits and
    // promotions, is saved in the split tree, and stays on a tab's only pane
    // without showing, so it comes back when the tab is split again.
    property string paneName: ""
    // How dark this pane is drawn while another pane of its split tab has the
    // focus, 0 to 0.8. A new tab's pane starts at the Settings default, a
    // split's new pane at its pane's; it then goes with the pane's terminal as
    // paneName does, and the tab's Dim Unfocused Panes sets every pane at once.
    property real paneDim: 0.5
    // Where the Dashboard's window on this pane was last, from the top left of
    // the terminal window under it, and its size when it has one of its own:
    // { x, y, width, height }; null for never opened (DashboardPanel). Goes
    // with what the pane shows as paneDim does, and is saved in the split tree.
    property var dashboardWindow: null
    // The pane's own frame Size and corner Radius (0 to 1 each), set by
    // dragging its frame's corners (frameCornerDrag); -1 for none: the
    // profile's (a terminal pane's) or Settings' (a browser, simulator or
    // file pane's). Saved in the split tree (_saveOwnFrame). A terminal pane
    // keeps them in its profile (ProfileSettings.paneFrameSize,
    // paneScreenRadius), which goes with its terminal; a browser, simulator
    // or file pane here, in _panelFrameSize and _panelFrameRadius, which go
    // with its page, device or file as paneDim does, each until its own in
    // Settings is changed. The new pane of a split starts with neither.
    // While a terminal pane shows its Chat View (_chatFramed), they are those
    // of the frame round that view instead, Settings > Chat > Chat Frame's
    // unless it has its own (TerminalContainer.chatFrameSize,
    // chatFrameRadius): the frame shown is the one dragged and the one
    // Reset Frame resets. The terminal's stay as they are meanwhile, and are
    // its frame's again once it shows. A Chat View in its profile's own frame
    // (TerminalContainer.repliesProfileFramed) has the terminal's.
    readonly property bool _chatFramed: !!terminal && terminal.repliesHere && !terminal.repliesProfileFramed
    readonly property real paneFrameSize: browser || simulator || android || fileView ? _panelFrameSize
        : _chatFramed ? terminal.chatFrameSize
        : paneProfileSettings ? paneProfileSettings.paneFrameSize : -1
    readonly property real paneFrameRadius: browser || simulator || android || fileView ? _panelFrameRadius
        : _chatFramed ? terminal.chatFrameRadius
        : paneProfileSettings ? paneProfileSettings.paneScreenRadius : -1
    readonly property bool hasOwnFrame: paneFrameSize >= 0 || paneFrameRadius >= 0
    property real _panelFrameSize: -1
    property real _panelFrameRadius: -1
    function setPaneFrame(size, radius) {
        if (browser || simulator || android || fileView) {
            _panelFrameSize = size
            _panelFrameRadius = radius
        } else if (_chatFramed) {
            terminal.chatFrameSize = size
            terminal.chatFrameRadius = radius
        } else if (paneProfileSettings) {
            paneProfileSettings.paneFrameSize = size
            paneProfileSettings.paneScreenRadius = radius
        }
    }
    // The pane the tab was split from: the tab's title follows it, whichever
    // pane has the focus. It goes with its terminal as paneName does; when it
    // closes, the first pane left takes over.
    property bool isMainPane: false
    // Who made this pane, a terminal, its tab's Orchestrator
    // (TerminalTabs.setOrchestrator): "person", "ai" for an AI tool, or ""
    // while it is not. It goes with the terminal as paneName does, is saved
    // with the pane, and stays when the AI tool quits.
    property string orchestratorSetBy: ""
    // Its set of rules (ApplicationSettings.orchestratorRuleSets), "" the
    // standard one. Goes along with orchestratorSetBy.
    property string orchestratorRules: ""
    // Whether the menus offer to make it that, or to end it.
    readonly property bool canOrchestrate: !!terminal && (terminal.aiRunning || orchestratorSetBy !== "")
    // Set by TerminalTabs while text written for this pane's note is waiting
    // to be saved; the header's badge shows it.
    property bool paneNoteUnsaved: false
    // Whether the header's note glyph is of the pane's own note: a terminal's
    // in a split tab, and one kept from a split by what is now a tab's only
    // pane. Any other's is of its tab's note: a pane that runs no shell has
    // none of its own.
    readonly property bool paneNoteOwn: !!terminal && (!!parentSplitPane || paneNoteUnsaved || terminal.hasNote())
    // Whether this pane's header shows. Hidden, it takes no room and shows over
    // the top of the pane while the pointer is over the pane. A new tab's pane
    // starts at the Settings default, a split's new pane at its pane's; it then
    // goes with the pane's terminal as paneName does.
    property bool paneHeaderShown: true
    // A header names each pane of a split tab. A tab's only pane has one while
    // an AI tool runs in it or it is the tab's Orchestrator, for its mark and
    // the Chat View's glyph; not a promoted survivor's wrapper, whose terminal
    // is another pane's by then. A browser pane always has one: it is the
    // page's toolbar; so has a simulator pane, for its device and its buttons.
    readonly property bool paneHeaderVisible: isLeaf && _alive
                                              && (!!parentSplitPane || !!browser || !!simulator || !!android
                                                  || !!fileView
                                                  || (canOrchestrate && terminal._owningPane === splitPaneRoot))
    // A browser's toolbar is taller, for its buttons and address field, and
    // a simulator or file pane's for its buttons.
    readonly property int _paneHeaderBarHeight: browser || simulator || android || fileView ? 36
        : Math.max(20, Math.ceil(paneHeaderLabel.implicitHeight) + 8)
    // The top border of the pane's screen frame. The header sits on it, so the
    // frame stays as thick at the top as at the bottom; only a border thinner
    // than the header makes room for the rest. Worked out from the pane's own
    // size, which the terminal's depends on: while it is expanded, the size it
    // is drawn at (paneArea).
    readonly property real _frameSideBorder: {
        var ps = effectiveProfile
        // A page, a simulated screen or a file has no screen frame.
        if (browser || simulator || android || fileView || !ps || !(ps.frameSize > 0)) return 0
        return Utils.frameSideBorder(ps.frameSize, terminalWindow.normalizedWindowScale,
                                     paneArea.width, paneArea.height)
    }
    readonly property real _frameTopBorder: {
        var ps = effectiveProfile
        return ps ? _frameSideBorder * ps._frameTopBottom : 0
    }
    readonly property bool _paneHeaderOnFrame: _frameTopBorder >= _paneHeaderBarHeight
    // On the frame, the title and the glyphs start where the side borders end,
    // in line with the screen, clear of the corners where the borders meet.
    readonly property real _paneHeaderInset: _paneHeaderOnFrame ? Math.max(8, _frameSideBorder) : 8
    // The space before the title alone: the profile's own (0 or more) while the
    // frame is on, else _paneHeaderInset.
    readonly property real _paneHeaderTitleInset: {
        var ps = effectiveProfile
        return ps && ps.frameSize > 0 && ps.paneHeaderTitleSpace >= 0 ? ps.paneHeaderTitleSpace : _paneHeaderInset
    }
    // The room the header takes above the terminal: none while it is hidden or
    // fits on the frame. A browser or simulator pane's is never hidden, nor is
    // an expanded pane's, which holds the glyphs that put it back, until it
    // is back in its place.
    readonly property int paneHeaderHeight: paneHeaderVisible
                                            && (paneHeaderShown || !!browser || !!simulator || !!android
                                                || !!fileView || _expandDrawn)
                                            && !_paneHeaderOnFrame
                                            ? Math.ceil(_paneHeaderBarHeight - _frameTopBorder) : 0
    // The room a simulator or Android pane's footer (simulatorFooter) takes
    // under its screen; none for any other pane.
    readonly property int simulatorFooterHeight: isLeaf && (!!simulator || !!android) ? 30 : 0

    // Never the tab's name: that one belongs to the tab. A name kept from when
    // the tab was split does not show on its only pane.
    readonly property string paneHeaderTitle: {
        if (paneName !== "" && (!terminal || parentSplitPane)) return paneName
        if (browser) return browser.startPageShown ? qsTr("Start Page") : (browser.title || browser.address)
        if (simulator) return simulator.shownName
        if (android) return android.shownName
        if (fileView) return fileView.title
        if (!terminal) return ""
        return terminalTabs.paneAutoTitle(terminal.title, terminal.currentDir,
                                          terminal.foregroundProcessName, terminal.foregroundProcessLabel)
    }

    /// Create a terminal, or a pane's profile, for a pane of this tab. Both
    /// are created by the ROOT's component: an object lives in the context of
    /// the pane whose component created it, and only the root lives as long as
    /// the tab. A pane's own one died with it -- a leaf that becomes the
    /// wrapper of a promoted survivor (removeChild) is destroyed by the next
    /// split (_splitNow), and the terminal and profile it had made were left
    /// unable to run any of their functions: closing the pane beside it, or
    /// splitting again, failed.
    function _createTerminal(parentItem, props) {
        return _rootPane()._terminalComponent.createObject(parentItem, props)
    }
    function _createProfile() {
        return _rootPane()._profileSettingsComponent.createObject(terminalWindow)
    }
    readonly property Component _terminalComponent: terminalComponent
    readonly property Component _profileSettingsComponent: profileSettingsComponent

    /// A browser pane's page, made by the root as terminals are, opening
    /// `url` ("" opens nothing). `openedBy` and `openedOrder`: the AI tool
    /// that opened it and when (see browserComponent); none for the person's.
    /// Private when Settings > Web > Private browsing is on as it is made: a
    /// page keeps the data store it was made with (BrowserData).
    function _createBrowser(parentItem, url, openedBy, openedOrder) {
        var props = url ? { url: url, _requestedUrl: url } : {}
        if (openedBy) {
            props.openedBy = openedBy
            props.openedOrder = openedOrder || 0
        }
        props.privatePage = appSettings.webPrivate
        browserData.privateBrowsing = appSettings.webPrivate
        return _rootPane()._browserComponent.createObject(parentItem, props)
    }
    readonly property Component _browserComponent: browserComponent

    /// A simulator pane's screen, made by the root as terminals are, showing
    /// device `udid`; "" picks one (simulatorComponent). `savedName`: the
    /// device's name when its pane was saved, shown should it be gone.
    /// `appearance`: the one the pane gives the device (deviceAppearance),
    /// "" (left as it is) if not given. `zoom`: how the screen is drawn
    /// (zoom), "fit" if not given. `openedBy` and `openedOrder`: the AI tool
    /// that opened it and when (see simulatorComponent); none for the
    /// person's.
    function _createSimulator(parentItem, udid, savedName, appearance, zoom, openedBy, openedOrder) {
        var props = {
            udid: udid || "", savedName: savedName || "", deviceAppearance: appearance || "",
            zoom: zoom || "fit"
        }
        if (openedBy) {
            props.openedBy = openedBy
            props.openedOrder = openedOrder || 0
        }
        return _rootPane()._simulatorComponent.createObject(parentItem, props)
    }
    readonly property Component _simulatorComponent: simulatorComponent

    /// An Android pane's screen, made by the root as terminals are, showing
    /// AVD `avd`; "" picks one (androidComponent). `appearance`, `openedBy`
    /// and `openedOrder` as for _createSimulator.
    function _createAndroid(parentItem, avd, appearance, openedBy, openedOrder) {
        var props = { avd: avd || "", deviceAppearance: appearance || "" }
        if (openedBy) {
            props.openedBy = openedBy
            props.openedOrder = openedOrder || 0
        }
        return _rootPane()._androidComponent.createObject(parentItem, props)
    }
    readonly property Component _androidComponent: androidComponent

    /// A file pane's view, made by the root as terminals are, showing the
    /// file at `path` from line `line` (1 on; 0 for its start), or a new
    /// file not saved yet for a `path` of "", with properties `props` (a
    /// restored pane's explorer's, the AI tool's that opened it: openedBy
    /// and openedOrder, see fileComponent) set as it is made. An AI tool's
    /// pane is the person's after all when a symbolic link leads `path` to a
    /// file the tool was not given: any but `linkedTo`, where one led it as
    /// the pane was saved (captureSplitTree).
    function _createFile(parentItem, path, line, props, linkedTo) {
        var f = _rootPane()._fileComponent.createObject(parentItem, props || {})
        if (!f) return null
        if (path) f.openFile(path, line || 0)
        else f.newFile()
        if (f.linkedTo() !== "" && f.linkedTo() !== linkedTo) f.takeBack()
        return f
    }
    readonly property Component _fileComponent: fileComponent

    // The page is a native view drawn over the whole window: nothing QML draws
    // covers it, so it is frozen (shown as a still picture in the scene) while
    // something is drawn over it -- a menu, the tab's dim popup, the address
    // dialog, the sidebar sliding. Not while a divider is dragged: the page
    // follows its pane's size as it changes, and lays itself out again live.
    // Nor can one page's view be drawn over another's in a given order: a page
    // under an expanded pane (_coveredByExpandedPane) is frozen too, and its
    // picture is drawn under that pane. While a pane of the tab is expanded,
    // a page frozen as it starts stays frozen until it has set out
    // (_frozenHeld, _expandPane): an expanded pane put back at once on the
    // way leaves none over it for a moment. A page
    // with nothing to show is under its start page (BrowserStartPage), drawn
    // in the scene over it; a new pane's page while the pane slides in
    // (_slideRole "enter"), which moves it without moving its native view.
    // Every page of a tab while a pane of it is being moved (_moveOn): Move
    // to's marks are drawn over them, and the pointer must reach the window
    // over them, for the pane under it and for the click that picks it.
    readonly property bool _browserFrozen: terminalTabs.browsersFrozen || _coveredByExpandedPane || _frozenHeld
                                           || (!!browser && browser.startPageShown) || _slideRole === "enter"
                                           || _moveOn
    property bool _frozenHeld: false
    // The dim overlay does not reach the page either: the page is drawn as
    // see-through as the overlay is dark, over the black behind it.
    readonly property real _browserOpacity: parentSplitPane
        ? 1 - paneDim * _dimShown * (1 - terminalWindow.translucency) : 1
    // While the address field has the keyboard, focusing the pane leaves it
    // there; so while its menu has it for a while (addressInput._menuUp),
    // which gives it back on closing, and while the start page's field has
    // it. Read when asked: the field focusing the pane from its own
    // onActiveFocusChanged runs before a binding on its activeFocus would
    // follow.
    function _addressEditing() {
        return addressInput.activeFocus || addressInput._menuUp || (!!browser && browser.startPageTyping())
    }
    /// What the address field has while it is typed in, else null; and the
    /// typing taken up where it was, in this field or another pane's, for
    /// removeChild, which takes the keyboard from it.
    function _addressTyped() {
        return addressInput.activeFocus ? { text: addressInput.text, from: addressInput.selectionStart,
                                            to: addressInput.selectionEnd } : null
    }
    function _typeAddressOn(typed) {
        addressInput.forceActiveFocus()
        // After the field has selected all of it (onActiveFocusChanged).
        Qt.callLater(function() {
            addressInput.text = typed.text
            addressInput.select(typed.from, typed.to)
        })
    }
    // Why the address asked for last could not be opened, "" when nothing
    // failed. The page shown before stays on screen, so the toolbar says so.
    readonly property string _browserError: browser ? browser._loadError : ""

    // ---- A pane's own edges, moved inside its place ----
    // Option-dragging a pane (edgeGrip) moves one of its edges alone: up or
    // down, its top edge from its upper half or its bottom edge from its
    // lower half; left or right, its left edge from its left half or its
    // right edge from its right half. The room it gives up is left empty, in
    // the tab sidebar's background (paneRoom). A right click in a room fills
    // it again or puts a new pane in it. Its place in the split is unchanged,
    // so no other pane moves or is resized; its terminal takes the rows and
    // columns it is drawn with, as from a divider. Dragged within
    // _dividerSnapDistance of the same edge of another pane of the tab, or
    // of its place's, the edge is held there, as a divider is at another
    // divider, until the pointer is _dividerSnapRelease from it
    // (_edgeSnapTargets). Every edge of a pane in a split (_edgesOwn), the
    // tab's or at a divider: a divider's plain drag gives the room to the
    // pane beside, an Option-drag leaves it empty; two panes at one divider
    // may both leave their rooms there, each filled on its own. Drawn by the
    // expand offsets (_expandLeft, _expandRight,
    // _expandUp, _expandDown), as everything the pane draws is. The pane's
    // own, as its frame is: it goes with its terminal, page or simulated
    // screen (swapLeaves, removeChild); both halves of a pane split keep the
    // edges across the split, side by side its top and bottom, stacked its
    // left and right; and they are saved in the split tree (_saveOwnEdges).
    //
    // Where its bottom edge is drawn, as a share of its place's height from
    // the place's top: 1 for its place's bottom. A share, so it follows the
    // window as the dividers' ratios do.
    property real paneHeightShare: 1
    // Where its top edge is drawn, the same way: 0 for its place's top.
    property real paneTopShare: 0
    // Where its right and left edges are drawn, as shares of its place's
    // width from the place's left: 1 and 0 for its place's.
    property real paneWidthShare: 1
    property real paneLeftShare: 0
    // Whether this pane's edges may be moved on its own (edgeGrip): a pane
    // in a split. A tab's only pane has the window's edges, and keeps no
    // share (removeChild).
    readonly property bool _edgesOwn: isLeaf && _alive && !!parentSplitPane
    // The pixels at the top and at the bottom of its place the pane leaves
    // empty: never so many that it is drawn shorter than _paneMinimumSize, as
    // a divider leaves a pane, nor any in a place that small already. Should
    // both edges' shares come to less (a window made smaller), the bottom
    // gives way. At its left and at its right, the same way across.
    readonly property real _topCut: _nearCut(paneTopShare, _edgesOwn, height)
    readonly property real _heightCut: _farCut(paneHeightShare, _edgesOwn, height, _topCut)
    readonly property real _leftCut: _nearCut(paneLeftShare, _edgesOwn, width)
    readonly property real _widthCut: _farCut(paneWidthShare, _edgesOwn, width, _leftCut)
    function _nearCut(share, own, size) {
        if (!(share > 0) || !own) return 0
        return Math.max(0, Math.min(Math.round(size * share), size - Math.min(_paneMinimumSize, size)))
    }
    function _farCut(share, own, size, nearCut) {
        if (!(share < 1) || !own) return 0
        var shown = Math.max(Math.round(size * share), nearCut + Math.min(_paneMinimumSize, size))
        return Math.max(0, size - shown)
    }
    // Where it is drawn at rest in its tab: its place, less those rooms.
    readonly property rect _restInRoot: Qt.rect(_rectInRoot.x + _leftCut, _rectInRoot.y + _topCut,
                                                _rectInRoot.width - _leftCut - _widthCut,
                                                _rectInRoot.height - _topCut - _heightCut)
    // Saved with the pane in a split, and taken back: a share out of range is
    // none (all of its place).
    function _saveOwnEdges(node) {
        if (!parentSplitPane) return
        if (paneHeightShare < 1) node.paneHeightShare = paneHeightShare
        if (paneTopShare > 0) node.paneTopShare = paneTopShare
        if (paneWidthShare < 1) node.paneWidthShare = paneWidthShare
        if (paneLeftShare > 0) node.paneLeftShare = paneLeftShare
    }
    function _restoreOwnEdges(leafData) {
        var v = leafData.paneHeightShare
        paneHeightShare = typeof v === "number" && v > 0 && v < 1 ? v : 1
        var t = leafData.paneTopShare
        paneTopShare = typeof t === "number" && t > 0 && t < 1 ? t : 0
        var w = leafData.paneWidthShare
        paneWidthShare = typeof w === "number" && w > 0 && w < 1 ? w : 1
        var l = leafData.paneLeftShare
        paneLeftShare = typeof l === "number" && l > 0 && l < 1 ? l : 0
    }
    /// The room menu's Create a Pane, for the room at `edge` ("top",
    /// "bottom", "left" or "right"): the pane split that way, as Split Down
    /// or Split Right splits it (a terminal, its profile and folder, the
    /// keyboard to it), with the divider where the pane's edge is drawn now:
    /// the pane keeps where it is drawn, and the new one takes the room.
    /// Above or to the left, the new pane comes first. The new pane is drawn
    /// whole along the split, as is the pane's edge at the divider; its edge
    /// across from it keeps the pixels it had from its place's (_topCut,
    /// _heightCut, _leftCut, _widthCut), as a share of its new place. Neither
    /// is left smaller than _paneMinimumSize, as a divider leaves them: a
    /// smaller room takes the rest from the pane. The pane is drawn where it
    /// was through the split (_beginSplitSlide). `props`: the new pane's, as
    /// split() takes them, for Open iOS Simulator's simulator pane, Open
    /// Android Simulator's Android pane or Open Browser's browser pane; none
    /// for a terminal.
    function _paneInRoom(edge, props) {
        var stacked = edge === "top" || edge === "bottom"
        var near = edge === "top" || edge === "left"
        var nearCut = stacked ? _topCut : _leftCut, farCut = stacked ? _heightCut : _widthCut
        if (!((near ? nearCut : farCut) > 0)) return
        var place = stacked ? height : width
        if (!split(stacked ? Qt.Vertical : Qt.Horizontal, props, false, near)) return
        var room = place - _splitHandleSize
        var least = Math.min(_paneMinimumSize, room / 2)
        // The first half's size: the pane's, up to where its far edge is
        // drawn; first, the new pane's, up to the divider before the pane.
        var first = Math.max(least, Math.min(near ? nearCut - _splitHandleSize : place - farCut, room - least))
        _applySplitRatio(first / place)
        // The pane draws that room itself then, not the split as it slides.
        if (near) {
            var second = place - first - _splitHandleSize
            if (farCut > 0 && second > farCut) {
                if (stacked) {
                    child2.paneHeightShare = (second - farCut) / second
                    _slideRoomBottom = 0
                } else {
                    child2.paneWidthShare = (second - farCut) / second
                    _slideRoomRight = 0
                }
            }
        } else if (nearCut > 0 && first > nearCut) {
            if (stacked) {
                child1.paneTopShare = nearCut / first
                _slideRoomTop = 0
            } else {
                child1.paneLeftShare = nearCut / first
                _slideRoomLeft = 0
            }
        }
        terminalTabs.broadcastAllTabMetadata()
    }

    // ---- Panes expanded over the other panes of their tab ----
    // The three expand glyphs of a terminal, browser, simulator or Android
    // pane's header (toggleExpanded) draw the pane over others: "wide" over the panes
    // beside it, from the tab's left edge to its right, keeping its own top
    // and bottom; "tall" over the panes above and below it, from the tab's
    // top edge to its bottom, keeping its own left and right; "whole" over
    // the whole tab, the sidebar left out. "wide" and "tall" also go one pane
    // at a time (_expandStepTo): with Option or Command held on the glyph,
    // or the Pane menu's Expand One Pane items; and a pane stepped both ways
    // keeps both ("both"): one pane right, then one down, covers the pane
    // beside, the one below and the corner between them. Only the
    // pane's own items reach past its place (paneArea, the terminal's and the
    // page's margins): the panes it covers keep their places and sizes, so
    // their terminals are not moved or resized. Its own terminal takes the
    // room, and gets the size it had back with its place. It is the person's
    // view of the tab, not its layout: not saved, and gone before the layout
    // changes (a split, a close, a swap, a rotation).
    //
    // Panes of a tab are expanded each on its own: one expanded keeps its
    // expansion as another is expanded, until it is put back itself (its
    // glyph, its menu item or key), or the layout changes. Where two cross,
    // the one expanded last is drawn over the other; and an expanded pane
    // that gets the focus is drawn over the others (_uncoverPane). Items'
    // z orders the two halves of a split, not single panes: an expanded pane
    // that could only be drawn under a newer one with a pane it covers
    // drawn over it, as one in the top row expanded tall while one in the
    // bottom row of the other column is, goes back at once (_restack).
    //
    // A pane moves there and back (its expandMotion), and from one way to
    // the other, from wherever it is drawn then. Before a layout change every
    // one goes back at once: the change moves the panes itself.
    //
    // On the root: the leaves drawn past their place, expanded or going
    // back, in the order they were expanded or got the focus: the last is
    // drawn over the others where they cross (_restack).
    property var _drawnPanes: []
    // On a leaf drawn past its place: how it is expanded, "wide", "tall",
    // "both" of them or "whole"; "" on its way back. What its glyphs show;
    // set as it sets out.
    property string _expandMode: ""
    // On it, for "wide", "tall" and "both": how many panes it covers on each
    // side, { left, right, up, down }, each one step (_expandRun); -1 for all
    // of them, to the tab's edge, as the glyph clicked with no key held, its
    // menu item and its key expand it. Null for "whole" and "". Set with
    // _expandMode, always to a new object.
    property var _expandOver: null
    // On the root: the items _restack raised over their siblings, each leaf
    // drawn past its place and each item above it up to the root, with the
    // z each had.
    property var _expandRaised: []
    // Over every item of a pane (the focus border is at 101); one more for
    // each leaf drawn over another (_restack).
    readonly property real _expandRaisedZ: 200
    // On a leaf on its way to being expanded, or back, until it has got
    // there. Its terminal keeps its session's size meanwhile
    // (terminalComponent): the session gets the new one once, at the end.
    // Set before the pane moves at all, and cleared once it has its last
    // size (its header, kept while it is drawn past its place, included).
    property bool _expandMoving: false
    // On it: how far it has come, 0 to 1, from where it was drawn as it set
    // out (_expandFrom, in its root's coordinates) to where it goes
    // (_expandTarget). 1 at rest.
    property real _expandProgress: 1
    property rect _expandFrom: Qt.rect(0, 0, 0, 0)
    NumberAnimation {
        id: expandMotion
        target: splitPaneRoot
        property: "_expandProgress"
        from: 0
        to: 1
        duration: Utils.paneExpandDuration
        easing.type: Easing.OutCubic
        // Not when stopped part way: a new move took over, or the pane went
        // back at once.
        onFinished: splitPaneRoot._rootPane()._expandMotionDone(splitPaneRoot)
    }
    // Its motion, from the root, which moves it (_expandPane, _retractPane).
    function _startExpandMotion() { expandMotion.start() }
    function _stopExpandMotion() { expandMotion.stop() }
    // On a leaf drawn past its place: where it goes, and where it is drawn
    // now, in its root's coordinates; at rest, where it is. Both follow the
    // dividers and the window.
    readonly property rect _expandTarget: {
        if (!_expandDrawn) return Qt.rect(0, 0, 0, 0)
        if (_expandMode === "") return _restInRoot
        var root = _rootPane()
        if (_expandMode === "whole") return Qt.rect(0, 0, root.width, root.height)
        // Its own edges the way it is not expanded: a shortened pane's too.
        var r = _rectInRoot
        var left = r.x + _leftCut, right = r.x + r.width - _widthCut
        var top = r.y + _topCut, bottom = r.y + r.height - _heightCut
        if (_expandMode !== "tall") {
            left = root._expandReach(splitPaneRoot, true, false)
            right = root._expandReach(splitPaneRoot, true, true)
        }
        if (_expandMode !== "wide") {
            top = root._expandReach(splitPaneRoot, false, false)
            bottom = root._expandReach(splitPaneRoot, false, true)
        }
        return Qt.rect(left, top, right - left, bottom - top)
    }
    readonly property rect _expandShown: {
        var to = _expandTarget, t = _expandProgress
        // At rest, the target itself: no rounding left over from the move.
        if (!_expandDrawn || t >= 1) return to
        var f = _expandFrom
        return Qt.rect(f.x + (to.x - f.x) * t, f.y + (to.y - f.y) * t,
                       f.width + (to.width - f.width) * t, f.height + (to.height - f.height) * t)
    }
    // On it: where the panes under it get none of the pointer: where it is
    // drawn, and while it grows, where it goes too.
    readonly property rect _expandBlocked: {
        if (!_expandDrawn) return Qt.rect(0, 0, 0, 0)
        var a = _expandShown, b = _expandTarget
        var x = Math.min(a.x, b.x), y = Math.min(a.y, b.y)
        return Qt.rect(x, y, Math.max(a.x + a.width, b.x + b.width) - x,
                       Math.max(a.y + a.height, b.y + b.height) - y)
    }
    // How this leaf is expanded, as its glyphs show it: "wide", "tall",
    // "both", "whole", or "" while it is not (or is going back).
    readonly property string expandedMode: _expandDrawn ? _expandMode : ""
    // Expanded over panes beside it, and over panes above or below it.
    readonly property bool _expandedWide: expandedMode === "wide" || expandedMode === "both"
    readonly property bool _expandedTall: expandedMode === "tall" || expandedMode === "both"
    // This leaf is drawn past its place: expanded, or going back.
    readonly property bool _expandDrawn: isLeaf && _alive && !!parentSplitPane
                                         && (!!terminal || !!browser || !!simulator || !!android || !!fileView)
                                         && _rootPane()._drawnPanes.indexOf(splitPaneRoot) >= 0
    // This leaf's place in its tab's root pane, worked out where it is
    // needed: for a terminal, browser, simulator, Android or file pane of a
    // split (its expand glyphs), for every pane while one is drawn past its place
    // (_coveredByExpandedPane), and for a shortened one (the root's
    // _roomRects). Each item above it is read, so it follows the dividers
    // and the window.
    readonly property rect _rectInRoot: {
        var root = _rootPane()
        if (!isLeaf || !parentSplitPane
                || !(terminal || browser || simulator || android || fileView || root._drawnPanes.length > 0
                     || paneHeightShare < 1 || paneTopShare > 0 || paneWidthShare < 1 || paneLeftShare > 0))
            return Qt.rect(0, 0, width, height)
        var x = 0, y = 0
        for (var p = splitPaneRoot; p && p !== root; p = p.parent) {
            x += p.x
            y += p.y
        }
        return Qt.rect(x, y, width, height)
    }
    // How far the drawn pane reaches past its place on each side, to where
    // it is drawn now (_expandShown). None while it is in its place. A pane sliding or growing (_slideRole) is drawn by them too:
    // past its place, or, below 0, inside it.
    // A pane with an edge of its own moved is drawn inside its place
    // (_leftCut, _widthCut, _topCut, _heightCut), and goes back there.
    readonly property real _expandLeft: (_expandDrawn
        ? Math.max(-_leftCut, _rectInRoot.x - _expandShown.x) : -_leftCut) + _slideLeft
    readonly property real _expandRight: {
        var slide = _slideRight
        if (!_expandDrawn) return slide - _widthCut
        var s = _expandShown, r = _rectInRoot
        return Math.max(-_widthCut, s.x + s.width - r.x - r.width) + slide
    }
    readonly property real _expandUp: (_expandDrawn
        ? Math.max(-_topCut, _rectInRoot.y - _expandShown.y) : -_topCut) + _slideUp
    readonly property real _expandDown: {
        var slide = _slideDown
        if (!_expandDrawn) return slide - _heightCut
        var s = _expandShown, r = _rectInRoot
        return Math.max(-_heightCut, s.y + s.height - r.y - r.height) + slide
    }
    // Which expand glyphs apply: "whole" to a terminal, browser, simulator,
    // Android or file pane of a split, "wide" to one with a pane beside it, "tall" to one
    // with a pane above or below it. A pane as high as the tab has no
    // "wide", and one as wide as the tab no "tall": either would cover the
    // tab all the same, as "whole" does; unless it has more than one pane
    // that way, which "wide" or "tall" also covers one at a time
    // (_expandStepTo), and "whole" does not. Two panes side by side, or
    // stacked, show "whole" alone.
    readonly property bool _canExpandWhole: isLeaf && _alive && !!parentSplitPane
                                            && (!!terminal || !!browser || !!simulator || !!android || !!fileView)
    readonly property bool _canExpandWide: _canExpandAlong(true)
    readonly property bool _canExpandTall: _canExpandAlong(false)
    /// Whether "wide" (`horizontal`) or "tall" applies to this pane
    /// (_canExpandWide, _canExpandTall): it has a pane that way, and more
    /// than one when it reaches both of the tab's edges the other way.
    function _canExpandAlong(horizontal) {
        if (!_canExpandWhole) return false
        var root = _rootPane(), r = _rectInRoot
        var start = horizontal ? r.x : r.y, size = horizontal ? r.width : r.height
        var across = horizontal ? r.y : r.x, acrossSize = horizontal ? r.height : r.width
        var rootSize = horizontal ? root.width : root.height
        var rootAcross = horizontal ? root.height : root.width
        var beside = start > 0.5 || rootSize - start - size > 0.5
        var edgeToEdge = across <= 0.5 && rootAcross - across - acrossSize <= 0.5
        if (!beside) return false
        if (!edgeToEdge) return true
        var run = _expandRun(splitPaneRoot, horizontal)
        return run.before.length + run.after.length > 1
    }
    // A step of this pane's expansion one pane left, right, up or down
    // (_expandStepTo), null where it does nothing: the glyph's arrows and the
    // Pane menu's Expand One Pane items, each named for what it does then
    // (TerminalTabs.expandStepName). Wherever the pane has a pane that way,
    // whether its glyph shows or not.
    readonly property var _expandStepLeft: _canExpandWhole ? _rootPane()._expandStepTo(splitPaneRoot, true, false) : null
    readonly property var _expandStepRight: _canExpandWhole ? _rootPane()._expandStepTo(splitPaneRoot, true, true) : null
    readonly property var _expandStepUp: _canExpandWhole ? _rootPane()._expandStepTo(splitPaneRoot, false, false) : null
    readonly property var _expandStepDown: _canExpandWhole ? _rootPane()._expandStepTo(splitPaneRoot, false, true) : null
    readonly property bool _canExpandLeft: !!_expandStepLeft
    readonly property bool _canExpandRight: !!_expandStepRight
    readonly property bool _canExpandUp: !!_expandStepUp
    readonly property bool _canExpandDown: !!_expandStepDown
    // This pane is under a pane drawn past its place, all of it or a part
    // of it, or will be once that one has grown (its _expandBlocked): from
    // the moment it sets out, so that a page under it is frozen before it is
    // drawn over. Drawn past its place itself, it is under those expanded
    // after it, where they cross (the root's _drawnPanes, _restack).
    readonly property bool _coveredByExpandedPane: {
        if (!isLeaf || !_alive || !parentSplitPane) return false
        var drawn = _rootPane()._drawnPanes
        if (drawn.length === 0) return false
        var mine = drawn.indexOf(splitPaneRoot)
        var r = mine >= 0 ? _expandBlocked : _rectInRoot
        for (var i = mine + 1; i < drawn.length; i++) {
            var e = drawn[i] ? drawn[i]._expandBlocked : null
            if (e && r.x < e.x + e.width - 0.5 && r.x + r.width > e.x + 0.5
                    && r.y < e.y + e.height - 0.5 && r.y + r.height > e.y + 0.5)
                return true
        }
        return false
    }

    // ---- A new pane sliding in, and a pane growing over a closed one's room ----
    // As a split makes a pane (_splitNow), the new pane slides in from the
    // side it opens on ("enter": moved by its transform, all of it), while
    // the pane split, drawn where it was at first, over the new one's room,
    // gives that room up ("room"). A shortened pane split into the room it
    // left (_paneInRoom) is drawn where it was all along: the new pane slides
    // into that room alone. As a pane closes (removeChild), the pane that takes its
    // room is drawn where it was at first and grows into it ("grow"); a split
    // taking it grows by its wrapper's margins, its panes "held". Over the
    // closed pane's room meanwhile, its background (_slideFill). Only in the
    // tab shown, and not under the window's expand lock, whose panes cover
    // the tab. Drawn by the expand offsets, as an expanded pane is: a
    // terminal keeps its session's size until the end (_slideHold), and gets
    // its last size once; a page beside a new pane follows its pane as when a
    // divider is dragged, while the new pane's page is frozen as it slides
    // (_browserFrozen). Like an expand, it is the person's view, not the
    // layout: before a layout change or an expand it ends at once, drawn
    // where it goes (_settleSlides).
    //
    // This pane's part in it: "enter", "room", "grow", "held" or "".
    property string _slideRole: ""
    // "enter" and "room": how the split was made, side by side or stacked.
    property int _slideOrientation: Qt.Horizontal
    // "grow": where the pane was drawn, in its own coordinates; "room":
    // where the pane split was drawn, in its (the split's) coordinates.
    property rect _slideFrom: Qt.rect(0, 0, 0, 0)
    // "enter": the new pane is the split's first half, above (or left of)
    // the pane split (_splitNow's `before`).
    property bool _slideBefore: false
    // A shortened pane split down or up (_beginSplitSlide): the rooms it
    // left above and under it, drawn on as they were until the slide ends,
    // under its halves, which come over them; none for a room its first half
    // keeps (_paneInRoom). A narrowed one split right or left, the same
    // with the rooms it left at its left and its right. On the root: that
    // pane, for _roomRects.
    property real _slideRoomTop: 0
    property real _slideRoomBottom: 0
    property real _slideRoomLeft: 0
    property real _slideRoomRight: 0
    property var _slideRoomsOf: null
    // A closed pane's room, in this pane's coordinates, and its background.
    property rect _slideFill: Qt.rect(0, 0, 0, 0)
    property color _slideFillColor: "black"
    // On the root: how far the slide has come, 0 to 1; 1 at rest.
    property real _slideProgress: 1
    // On the root: what the slide set, for _settleSlides to put back, and
    // the slide's token, which a slide settled meanwhile no longer has.
    property var _slideParts: []
    property var _slideToken: null
    NumberAnimation {
        id: slideMotion
        target: splitPaneRoot
        property: "_slideProgress"
        from: 0
        to: 1
        duration: Utils.paneSlideDuration
        easing.type: Easing.OutCubic
        // Not when stopped part way: _settleSlides stopped it.
        onFinished: splitPaneRoot._settleSlides(true)
    }
    // How much of the slide is left for this pane, 1 to 0: 0 for a pane not
    // in one, so that nothing but the slide's panes reads the root's
    // progress.
    readonly property real _slideLeftover: _slideRole === "" || _slideRole === "held"
        ? 0 : 1 - _rootPane()._slideProgress
    readonly property bool _slideAcross: _slideOrientation === Qt.Horizontal
    // "enter" and "room": where the pane is in the split it is half of, as
    // _rectInRoot sums it (the SplitView's items in between).
    readonly property point _slideAt: {
        if (_slideRole !== "enter" && _slideRole !== "room") return Qt.point(0, 0)
        var x = 0, y = 0
        for (var p = splitPaneRoot; p && p !== parentSplitPane; p = p.parent) {
            x += p.x
            y += p.y
        }
        return Qt.point(x, y)
    }
    // "room": from where the pane split was drawn, over the new pane's room,
    // to where it is at rest, its own rooms left (_leftCut, _widthCut,
    // _topCut, _heightCut); "grow": inside its place, at the rect it was
    // drawn at.
    readonly property real _slideLeft: _slideRole === "grow" ? -_slideFrom.x * _slideLeftover
        : _slideRole === "room" ? (_slideAt.x + _leftCut - _slideFrom.x) * _slideLeftover : 0
    readonly property real _slideUp: _slideRole === "grow" ? -_slideFrom.y * _slideLeftover
        : _slideRole === "room" ? (_slideAt.y + _topCut - _slideFrom.y) * _slideLeftover : 0
    readonly property real _slideRight: {
        var t = _slideLeftover
        if (t === 0) return 0
        if (_slideRole === "grow") return -(width - _slideFrom.x - _slideFrom.width) * t
        if (_slideRole === "room")
            return (_slideFrom.x + _slideFrom.width - _slideAt.x - width + _widthCut) * t
        return 0
    }
    readonly property real _slideDown: {
        var t = _slideLeftover
        if (t === 0) return 0
        if (_slideRole === "grow") return -(height - _slideFrom.y - _slideFrom.height) * t
        if (_slideRole === "room")
            return (_slideFrom.y + _slideFrom.height - _slideAt.y - height + _heightCut) * t
        return 0
    }
    // "enter": from just past the split's far edge to its place; the first
    // half (_slideBefore), from just past its near edge.
    // Drawn moved, not laid out so: a page's native view, which takes no
    // transform (NativeWebView.syncNativeFrame), is frozen meanwhile.
    transform: Translate {
        x: splitPaneRoot._slideRole === "enter" && splitPaneRoot._slideAcross && splitPaneRoot.parentSplitPane
           ? (splitPaneRoot._slideBefore ? -(splitPaneRoot._slideAt.x + splitPaneRoot.width)
              : Math.max(0, splitPaneRoot.parentSplitPane.width - splitPaneRoot._slideAt.x))
             * splitPaneRoot._slideLeftover : 0
        y: splitPaneRoot._slideRole === "enter" && !splitPaneRoot._slideAcross && splitPaneRoot.parentSplitPane
           ? (splitPaneRoot._slideBefore ? -(splitPaneRoot._slideAt.y + splitPaneRoot.height)
              : Math.max(0, splitPaneRoot.parentSplitPane.height - splitPaneRoot._slideAt.y))
             * splitPaneRoot._slideLeftover : 0
    }
    // This leaf's terminal keeps its session's size (terminalComponent): in
    // a slide, and while an edge of it glides (edgeGlide).
    readonly property bool _slideHold: isLeaf && (_slideRole === "room" || _slideRole === "grow"
                                                  || _slideRole === "held" || _edgeGliding)

    /// On the root: whether a pane made or closed now slides: in the tab
    /// shown, laid out, and not under the expand lock (TerminalTabs), which
    /// draws the focused pane over the whole tab at once.
    function _slideAllowed() {
        return visible && terminalWindow.visible && !inBackgroundTab && !terminalWindow._restoreMode
            && width > 0 && height > 0 && !terminalTabs.expandLocked
    }

    /// On the root: a split of `pane` (_splitNow), which has made SplitView
    /// `sv` and `room`, the half that takes what the pane shows, not moved
    /// there yet; `orientation` as the split's. `room` is drawn where the
    /// pane is drawn, a shortened one's rooms left (_slideFrom), until the
    /// slide starts. Set before anything moves: a
    /// terminal passes its size on at once as its item is resized
    /// (TerminalDisplay::updateImageSize), so the pane holds its terminal's
    /// on the way into `room`, which holds it then. The new pane joins once
    /// made (_slideEnter). Drawn as it was until the slide starts
    /// (_startSlide): the new pane's terminal runs a nested event loop as it
    /// starts, whose frames show the pane as it was, the new one not in yet.
    /// Returns the slide's token, or null when it does not slide.
    function _beginSplitSlide(pane, sv, room, orientation) {
        _settleSlides()
        if (!_slideAllowed()) return null
        pane._slideRole = "held"
        room._slideOrientation = orientation
        room._slideFrom = Qt.rect(pane._leftCut, pane._topCut, pane.width - pane._leftCut - pane._widthCut,
                                  pane.height - pane._topCut - pane._heightCut)
        room._slideRole = "room"
        // The rooms across the split, both halves have (_splitNow), the
        // first drawn over all of them at first; those along it, the split
        // draws until the slide ends.
        var stacked = orientation === Qt.Vertical
        var rooms = stacked ? pane._topCut > 0 || pane._heightCut > 0 : pane._leftCut > 0 || pane._widthCut > 0
        if (rooms) {
            pane._slideRoomTop = stacked ? pane._topCut : 0
            pane._slideRoomBottom = stacked ? pane._heightCut : 0
            pane._slideRoomLeft = stacked ? 0 : pane._leftCut
            pane._slideRoomRight = stacked ? 0 : pane._widthCut
            _slideRoomsOf = pane
        }
        // The new pane is past the split's edge at first: none of it is
        // drawn over the panes beyond.
        pane.clip = true
        // The divider would be drawn over the room the pane split covers.
        sv.handlesHidden = true
        _slideParts = [{ item: pane, role: true }, { item: room, role: true },
                       { item: pane, clip: true }, { item: sv, handles: true }]
        if (rooms) _slideParts.push({ item: pane, rooms: true })
        _slideProgress = 0
        var token = { valid: true }
        _slideToken = token
        return token
    }

    /// On the root: `enter`, the new pane of the split slide `token`, made
    /// but showing nothing yet, slides in; from the split's near edge when it
    /// is the first half (`before`).
    function _slideEnter(token, enter, orientation, before) {
        if (!token || _slideToken !== token) return
        enter._slideOrientation = orientation
        enter._slideBefore = !!before
        enter._slideRole = "enter"
        _slideParts = _slideParts.concat([{ item: enter, role: true }])
    }

    /// On the root: a close in `pane` (removeChild) that gives its room to
    /// `survivor`, its other half, drawn at `from` in its coordinates, a pane
    /// if `survivorIsLeaf`, else a split; the closed one was drawn at `fill`,
    /// in `fillColor`. Set before the survivor is promoted, which resizes it
    /// to the whole pane at once: its terminals are held from then. A pane
    /// survivor's terminal goes to `pane`, which grows; a split survivor
    /// grows by its margins as the wrapper it becomes, its panes held.
    function _beginGrowSlide(pane, survivor, survivorIsLeaf, from, fill, fillColor) {
        if (!_slideAllowed() || from.width <= 0 || from.height <= 0) return
        var parts = []
        if (survivorIsLeaf) {
            survivor._slideRole = "held"
            parts.push({ item: survivor, held: true })
            pane._slideFrom = from
            pane._slideRole = "grow"
            parts.push({ item: pane, role: true })
        } else {
            // In effect once it fills the pane (_reparentAsWrapper).
            var root = splitPaneRoot
            survivor.anchors.leftMargin = Qt.binding(function() { return from.x * (1 - root._slideProgress) })
            survivor.anchors.topMargin = Qt.binding(function() { return from.y * (1 - root._slideProgress) })
            survivor.anchors.rightMargin = Qt.binding(function() {
                return Math.max(0, pane.width - from.x - from.width) * (1 - root._slideProgress)
            })
            survivor.anchors.bottomMargin = Qt.binding(function() {
                return Math.max(0, pane.height - from.y - from.height) * (1 - root._slideProgress)
            })
            parts.push({ item: survivor, margins: true })
            var leaves = survivor.allLeaves()
            for (var i = 0; i < leaves.length; i++) {
                leaves[i]._slideRole = "held"
                parts.push({ item: leaves[i], held: true })
            }
        }
        pane._slideFillColor = fillColor
        pane._slideFill = fill
        parts.push({ item: pane, fill: true })
        _slideParts = parts
        _slideProgress = 0
        _slideToken = { valid: true }
        // Its first step is on the next frame, once the promotion is done.
        slideMotion.start()
    }

    /// On the root: a slide set up but not started (_beginSplitSlide, with
    /// no _startSlide after it) ends here.
    function _settleUnstartedSlide() {
        if (_slideToken && !slideMotion.running) _settleSlides()
    }

    /// On the root: the split's slide starts, unless it was settled
    /// meanwhile, as by a layout change in the nested event loop.
    function _startSlide(token) {
        if (!token || _slideToken !== token) return
        // The tab may have gone to the background meanwhile.
        if (!_slideAllowed()) {
            _settleSlides()
            return
        }
        slideMotion.start()
    }

    /// The background of `pane`, closing, drawn over its room while the pane
    /// taking it grows (_beginGrowSlide): a terminal's profile's; none for a
    /// page or a simulated screen, whose room shows the window then, as the
    /// room between panes does.
    function _slideFillColorOf(pane) {
        if (pane.isLeaf && !pane.terminal) return "transparent"
        var ps = pane.effectiveProfile
        return ps ? ps.backgroundColor : "transparent"
    }

    /// On the root: a slide drawn so far ends here, its panes drawn where
    /// they go: before a layout change or an expand, and at its end. The
    /// terminals held get their sizes once the panes are; those of a split
    /// that grew (held), only once its SplitView has laid them out, which it
    /// does on the next frame, not as its size changes (slideReleaseTimer).
    /// A pane gone meanwhile reads as null and is left.
    function _settleSlides(ended) {
        // And an edge gliding back (edgeGlide), whose share would be
        // written on into whatever pane has that place after the change; not
        // as a slide comes to its end, which changes nothing.
        if (ended !== true) {
            var leaves = allLeaves()
            for (var g = 0; g < leaves.length; g++) leaves[g]._settleEdgeGlide()
        }
        _releaseHeldSlides()
        slideMotion.stop()
        _slideToken = null
        _slideProgress = 1
        _slideRoomsOf = null
        var parts = _slideParts
        _slideParts = []
        var held = []
        for (var i = 0; i < parts.length; i++) {
            var p = parts[i], item = p.item
            if (!item) continue
            if (p.role) item._slideRole = ""
            if (p.held) held.push(item)
            if (p.clip) item.clip = false
            if (p.handles) item.handlesHidden = false
            if (p.fill) item._slideFill = Qt.rect(0, 0, 0, 0)
            if (p.rooms) {
                item._slideRoomTop = 0
                item._slideRoomBottom = 0
                item._slideRoomLeft = 0
                item._slideRoomRight = 0
            }
            if (p.margins) {
                item.anchors.leftMargin = 0
                item.anchors.topMargin = 0
                item.anchors.rightMargin = 0
                item.anchors.bottomMargin = 0
            }
        }
        if (held.length > 0) {
            _slideHeld = held
            slideReleaseTimer.restart()
        }
    }
    property var _slideHeld: []
    function _releaseHeldSlides() {
        slideReleaseTimer.stop()
        var held = _slideHeld
        _slideHeld = []
        for (var i = 0; i < held.length; i++)
            if (held[i] && held[i]._slideRole === "held") held[i]._slideRole = ""
    }
    Timer {
        id: slideReleaseTimer
        // A frame or two at 60 Hz, past the SplitView's next layout.
        interval: 50
        onTriggered: splitPaneRoot._releaseHeldSlides()
    }
    // Over a closed pane's room while the pane taking it grows over it: its
    // background, under everything of this pane.
    Rectangle {
        x: splitPaneRoot._slideFill.x
        y: splitPaneRoot._slideFill.y
        width: splitPaneRoot._slideFill.width
        height: splitPaneRoot._slideFill.height
        color: splitPaneRoot._slideFillColor
        z: -3
        visible: width > 0 && height > 0 && color.a > 0
    }

    /// The expand glyph `mode` ("wide", "tall" or "whole") of pane `leaf`
    /// (called on root): the pane is expanded so, or goes back to its place
    /// when it is already. Another glyph's way switches to this one. Expanded
    /// "both" ways, "wide" or "tall" puts back that way alone, and the other
    /// stays. Another pane expanded stays so (_expandPane).
    function toggleExpanded(leaf, mode) {
        if (leaf && leaf.expandedMode !== "" && leaf.expandedMode === mode) _retractPane(leaf, true)
        else if (leaf && leaf.expandedMode === "both" && mode !== "whole") {
            var now = leaf._expandOver, wide = mode === "wide"
            _showExpanded(leaf, wide ? "tall" : "wide",
                          { left: wide ? 0 : now.left, right: wide ? 0 : now.right,
                            up: wide ? now.up : 0, down: wide ? now.down : 0 }, false)
        } else _expandPane(leaf, mode)
    }

    /// The panes beside pane `leaf` along "wide" (`horizontal`) or "tall",
    /// each one step of its expansion: { before: left of it or above it,
    /// after: right of it or below it }, nearest first. Found going up from
    /// the leaf: each split that way above it has its other half on one
    /// side, and that half's panes that way, in order; a half split the
    /// other way is one step, as a pane is. Read from the tree, not from
    /// where the panes are drawn.
    function _expandRun(leaf, horizontal) {
        var before = [], after = []
        for (var n = leaf; n && n.parentSplitPane; n = n.parentSplitPane) {
            var s = n.parentSplitPane
            if ((s.splitOrientation === Qt.Horizontal) !== horizontal) continue
            if (n === s.child2) before = before.concat(_expandRunOf(s.child1, horizontal).reverse())
            else if (n === s.child1) after = after.concat(_expandRunOf(s.child2, horizontal))
        }
        return { before: before, after: after }
    }
    /// The steps of `node` along "wide" (`horizontal`) or "tall"
    /// (_expandRun), in order: its halves' when it is split that way, else
    /// the node itself.
    function _expandRunOf(node, horizontal) {
        if (!node) return []
        if (node.isLeaf || (node.splitOrientation === Qt.Horizontal) !== horizontal) return [node]
        return _expandRunOf(node.child1, horizontal).concat(_expandRunOf(node.child2, horizontal))
    }

    /// How many panes of `run` (_expandRun) a pane expanded over `before`
    /// and `after` panes each side (-1 for every one) covers: never more
    /// than there are. { before, after }.
    function _expandCounts(run, before, after) {
        return { before: before < 0 ? run.before.length : Math.min(before, run.before.length),
                 after: after < 0 ? run.after.length : Math.min(after, run.after.length) }
    }

    /// Where the expanded pane `leaf` reaches along "wide" (`horizontal`) or
    /// "tall" (called on root), in the root's coordinates: before it (its
    /// left or top edge), or `atEnd` after it (its right or bottom edge).
    /// The tab's edge while it covers every pane that way (-1); else the far
    /// edge of the last pane it covers, its own edge for none. Each item
    /// above that pane is read, as for _rectInRoot, so it follows the
    /// dividers and the window.
    function _expandReach(leaf, horizontal, atEnd) {
        var over = leaf._expandOver
        var count = !over ? 0 : horizontal ? (atEnd ? over.right : over.left) : (atEnd ? over.down : over.up)
        var size = horizontal ? width : height
        if (count < 0) return atEnd ? size : 0
        var run = _expandRun(leaf, horizontal)
        var panes = atEnd ? run.after : run.before
        if (count >= panes.length) return atEnd ? size : 0
        var item = count === 0 ? leaf : panes[count - 1]
        var start = _offsetAlong(item, splitPaneRoot, horizontal)
        return atEnd ? start + _sizeAlong(item, horizontal) : start
    }

    /// A step of pane `leaf`'s expansion along "wide" (`horizontal`) or
    /// "tall" (called on root): toward its end (right, down) with `toEnd`,
    /// else toward its start (left, up). The step gives back the outermost
    /// pane it covers on the other side, if it covers one; else it covers
    /// the next pane its way. So each way moves the expansion that way, and
    /// a pane with panes on both sides grows toward one, then the other.
    /// What it covers the other way, beside it for a step up or down, above
    /// and below it for one left or right, stays. From the pane's place
    /// while it is not expanded, or is over the whole tab. Returns { over,
    /// back }: the panes it covers then on each side (_expandOver; all 0:
    /// back in its place), and whether the step gave one back; null when it
    /// can do nothing.
    function _expandStepTo(leaf, horizontal, toEnd) {
        if (!leaf || !leaf._canExpandWhole) return null
        var run = _expandRun(leaf, horizontal)
        var over = leaf.expandedMode !== "" ? leaf._expandOver : null
        if (!over) over = { left: 0, right: 0, up: 0, down: 0 }
        var now = horizontal ? _expandCounts(run, over.left, over.right)
                             : _expandCounts(run, over.up, over.down)
        var b = now.before, a = now.after
        var back = toEnd ? b > 0 : a > 0
        if (toEnd) {
            if (b > 0) b--
            else if (a < run.after.length) a++
            else return null
        } else {
            if (a > 0) a--
            else if (b < run.before.length) b++
            else return null
        }
        return { over: horizontal ? { left: b, right: a, up: over.up, down: over.down }
                                  : { left: over.left, right: over.right, up: b, down: a },
                 back: back }
    }

    /// Pane `leaf` expanded `mode` over the panes `over` says (_expandPane),
    /// or, for mode "" or where it cannot be, back in its place (called on
    /// root): at once with `instant`, else moving there. How TerminalTabs
    /// ends a step (stepPaneExpanded), a restore (restorePaneExpanded) and
    /// the expand lock let go (_releaseExpandLock). Any other pane stays as
    /// it is.
    function _showExpanded(leaf, mode, over, instant) {
        if (mode !== "" && _expandPane(leaf, mode, instant === true, over)) return
        _retractPane(leaf, instant !== true)
    }

    /// How pane `leaf` is expanded when it covers the panes `over` says
    /// (_expandOver): "wide", "tall", "both", or "" when it covers none.
    function _expandModeOf(leaf, over) {
        if (!leaf._canExpandWhole) return ""
        var across = _expandCounts(_expandRun(leaf, true), over.left, over.right)
        var along = _expandCounts(_expandRun(leaf, false), over.up, over.down)
        var wide = across.before + across.after > 0, tall = along.before + along.after > 0
        return wide && tall ? "both" : wide ? "wide" : tall ? "tall" : ""
    }

    /// Move pane `leaf` over others, as `mode` says (called on root), from
    /// where it is drawn now. Its items reach past its place; for them to be
    /// drawn over the other panes, the leaf and each item above it up to the
    /// root are raised over their siblings (_restack). Nothing is moved. Not
    /// while a pane of the tab is being split. Another pane expanded stays
    /// so, under this one where they cross, unless it cannot be drawn so: it
    /// goes back at once then (_restack). With `instant`, it is drawn where
    /// it goes from the start (the expand lock's: TerminalTabs._expandLockTab,
    /// and _releaseExpandLock in the tabs not shown). With `over`, not for
    /// "whole", over the panes it says (_expandOver), and so the way they
    /// make it (_expandModeOf); without, "wide" and "tall" over every pane
    /// that way. A step (_expandStepTo) is taken wherever the pane has panes
    /// that way, whether its glyph shows or not, as long as it covers one.
    function _expandPane(leaf, mode, instant, over) {
        if (!leaf || leaf._rootPane() !== splitPaneRoot || _rearrangeBlocked()) return false
        if (mode === "whole") {
            if (!leaf._canExpandWhole) return false
            over = null
        } else if (over) {
            mode = _expandModeOf(leaf, over)
            if (mode === "") return false
        } else {
            if (!(mode === "wide" ? leaf._canExpandWide : mode === "tall" && leaf._canExpandTall)) return false
            over = mode === "wide" ? { left: -1, right: -1, up: 0, down: 0 }
                                   : { left: 0, right: 0, up: -1, down: -1 }
        }
        // A pane sliding in or growing is drawn where it goes first.
        _settleSlides()
        // A pane expanded that this one crosses, put back at once (_restack),
        // leaves none over a page under them both until this one is drawn
        // where it goes: thawed, a native view shows at once
        // (NativeWebView.frozen), over everything, and frozen again under
        // this one, it stays over it until its new picture comes. So a page
        // frozen now stays so until this one is drawn where it goes, then
        // follows what covers it; this pane's own page then shows at once
        // where it is drawn, not first in its place.
        var held = []
        var leaves = allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            if ((leaves[i].browser || leaves[i].fileView) && leaves[i]._browserFrozen) {
                leaves[i]._frozenHeld = true
                held.push(leaves[i])
            }
        }
        // Its terminal stops passing its size on before the pane moves at all
        // (a hidden header is shown as it is drawn past its place).
        leaf._expandMoving = true
        // Set before what it goes to: drawn at progress 0, it stays where it
        // is until the motion starts.
        var from = leaf._expandDrawn ? leaf._expandShown : leaf._restInRoot
        leaf._stopExpandMotion()
        leaf._expandFrom = from
        leaf._expandProgress = 0
        leaf._expandMode = mode
        leaf._expandOver = over
        // Over every other one, where they cross.
        _drawnPanes = _drawnPanes.filter(function(p) { return p !== leaf }).concat([leaf])
        // At once, it still takes a move's time to get there, in name: its
        // session gets its size at the end, as after a move (_expandMoving),
        // and not before the tab's panes are laid out again, which SplitView
        // and StackLayout do on the next frame, as after a layout change.
        if (instant === true) leaf._expandFrom = leaf._expandTarget
        _restack()
        leaf._startExpandMotion()
        for (var j = 0; j < held.length; j++) held[j]._frozenHeld = false
        // Drawn where it goes at once, it covers all of each page within its
        // target from the next frame on, so such a page needs no picture
        // under it meanwhile and is hidden now (NativeWebView.hideUnderCover),
        // rather than shown over it until its picture comes. The page of a
        // pane expanded before, put back under this one, is one: it froze
        // only now.
        if (instant === true) {
            var t = leaf._expandTarget, panes = allLeaves()
            for (var k = 0; k < panes.length; k++) {
                var under = panes[k], r = under._expandDrawn ? under._expandShown : under._rectInRoot
                if (under !== leaf && (under.browser || under.fileView) && under._browserFrozen
                        && r.x >= t.x - 0.5 && r.y >= t.y - 0.5
                        && r.x + r.width <= t.x + t.width + 0.5 && r.y + r.height <= t.y + t.height + 0.5)
                    (under.browser || under.fileView).hideUnderCover()
            }
        }
        return true
    }

    /// Put expanded pane `leaf` back in its place (called on root): moving
    /// there when `animated`, from where it is drawn now; else at once, as
    /// before a layout change, which moves the panes itself. Any other pane
    /// expanded stays so.
    function _retractPane(leaf, animated) {
        if (!leaf || _drawnPanes.indexOf(leaf) < 0) return
        if (!animated) {
            _dropExpanded(leaf)
            _restack()
            return
        }
        // On its way back already.
        if (leaf._expandMode === "") return
        leaf._expandMoving = true
        var from = leaf._expandShown
        leaf._stopExpandMotion()
        leaf._expandFrom = from
        leaf._expandProgress = 0
        leaf._expandMode = ""
        leaf._expandOver = null
        _restack()
        leaf._startExpandMotion()
    }

    /// Every pane of the tab drawn past its place back in its place (called
    /// on root), as _retractPane puts one back: before a layout change, at
    /// once, and as Move to begins. But `except`, when given: the expand
    /// lock's pane (TerminalTabs._expandLockTab).
    function _retractAll(animated, except) {
        var drawn = _drawnPanes.slice()
        if (animated) {
            for (var i = 0; i < drawn.length; i++)
                if (drawn[i] && drawn[i] !== except) _retractPane(drawn[i], true)
            return
        }
        for (var j = 0; j < drawn.length; j++)
            if (drawn[j] && drawn[j] !== except) _dropExpanded(drawn[j])
        _restack()
    }

    /// Pane `leaf` in its place at once (called on root), no longer drawn
    /// past it, its motion stopped; the items it raised are left to _restack.
    function _dropExpanded(leaf) {
        leaf._stopExpandMotion()
        leaf._expandMode = ""
        leaf._expandOver = null
        leaf._expandProgress = 1
        _drawnPanes = _drawnPanes.filter(function(p) { return p !== leaf })
        leaf._expandMoving = false
    }

    /// Pane `leaf`'s motion has come to its end (its expandMotion, called on
    /// root): back in its place, it is drawn there, so it can go down among
    /// the others; expanded, it reaches only where it went now.
    function _expandMotionDone(leaf) {
        if (_drawnPanes.indexOf(leaf) >= 0) {
            if (leaf._expandMode === "") _dropExpanded(leaf)
            _restack()
        }
        leaf._expandMoving = false
    }

    /// Pane `leaf`, drawn past its place, drawn over every other one where
    /// they cross (called on root): as it gets the focus (_uncoverPane).
    function _raiseExpanded(leaf) {
        if (_drawnPanes.indexOf(leaf) < 0) return
        _drawnPanes = _drawnPanes.filter(function(p) { return p !== leaf }).concat([leaf])
        _restack()
    }

    /// Pane `leaf`, about to get the focus (focusPane, called on root), is
    /// not left under an expanded pane, out of sight: drawn past its place
    /// itself, it is drawn over the others (_raiseExpanded); else each pane
    /// drawn over it goes back to its place. Under the expand lock, the lock
    /// puts it over the tab instead.
    function _uncoverPane(leaf) {
        if (!leaf || !leaf._coveredByExpandedPane) return
        if (_drawnPanes.indexOf(leaf) >= 0) {
            _raiseExpanded(leaf)
            return
        }
        var r = leaf._rectInRoot, drawn = _drawnPanes.slice()
        for (var i = 0; i < drawn.length; i++) {
            var e = drawn[i] ? drawn[i]._expandBlocked : null
            if (e && r.x < e.x + e.width - 0.5 && r.x + r.width > e.x + 0.5
                    && r.y < e.y + e.height - 0.5 && r.y + r.height > e.y + 0.5)
                _retractPane(drawn[i], true)
        }
    }

    /// The panes drawn past their place stacked as they are to be drawn
    /// (called on root), whenever one sets out, comes to rest or is raised:
    /// each leaf and each item above it up to the root raised over its
    /// siblings (the panes beside each, and a split's dividers, which
    /// SplitView draws over its contentItem, where its panes are), each
    /// higher than those drawn under it (_expandOrder). One that cannot be
    /// drawn so goes back at once, and the others are stacked again. An item
    /// no longer raised gets its own z back; one that has gone since reads as
    /// null and is left.
    function _restack() {
        var order = []
        for (;;) {
            var drawn = _drawnPanes.filter(function(p) { return !!p && p._alive && p._rootPane() === splitPaneRoot })
            if (drawn.length !== _drawnPanes.length) _drawnPanes = drawn
            var plan = _expandOrder(drawn)
            if (plan.back.length === 0) {
                order = plan.order
                break
            }
            for (var b = 0; b < plan.back.length; b++) _dropExpanded(plan.back[b])
        }
        var items = [], zs = []
        for (var i = 0; i < order.length; i++) {
            for (var p = order[i]; p && p !== splitPaneRoot; p = p.parent) {
                var k = items.indexOf(p)
                if (k < 0) {
                    items.push(p)
                    zs.push(_expandRaisedZ + i)
                } else zs[k] = Math.max(zs[k], _expandRaisedZ + i)
            }
        }
        var was = _expandRaised, raised = []
        for (var j = 0; j < was.length; j++)
            if (was[j].item && items.indexOf(was[j].item) < 0) was[j].item.z = was[j].z
        for (var m = 0; m < items.length; m++) {
            var own = items[m].z
            for (var w = 0; w < was.length; w++)
                if (was[w].item === items[m]) own = was[w].z
            raised.push({ item: items[m], z: own })
            items[m].z = zs[m]
        }
        _expandRaised = raised
    }

    /// The order the panes `drawn` past their place (_drawnPanes: the last
    /// over the others) are drawn in, bottom first (called on root), and
    /// those that cannot be drawn so: { order, back }. Items' z orders the
    /// two halves of each split above them: one half over the other, with
    /// all its panes. Where a pane drawn past its place is drawn over
    /// something of the other half, a pane or a divider, and nothing drawn
    /// over them both covers that, its half is to be over the other; a half
    /// none has to be over goes over the other if it has the pane on top.
    /// Where both halves have to be over the other, the half with the pane
    /// on top of the two is, and each pane of the other half that had to be
    /// over it goes back (`back`), the others to be stacked again.
    function _expandOrder(drawn) {
        // Where each is drawn, through its motion: from where it set out to
        // where it goes.
        var reach = drawn.map(function(p) {
            if (p._expandProgress >= 1) return p._expandTarget
            var f = p._expandFrom, t = p._expandTarget
            var x = Math.min(f.x, t.x), y = Math.min(f.y, t.y)
            return Qt.rect(x, y, Math.max(f.x + f.width, t.x + t.width) - x,
                           Math.max(f.y + f.height, t.y + t.height) - y)
        })
        // The splits above them, each once.
        var splits = []
        for (var i = 0; i < drawn.length; i++)
            for (var n = drawn[i].parentSplitPane; n; n = n.parentSplitPane)
                if (splits.indexOf(n) < 0) splits.push(n)
        var over = []
        for (var s = 0; s < splits.length; s++) {
            var one = _expandParts(splits[s].child1, drawn, reach)
            var two = _expandParts(splits[s].child2, drawn, reach)
            // The highest that has its half over the other, for each half
            // (0 for none, a pane drawn past its place being 1 + its index),
            // and the panes that have it so.
            var need1 = 0, need2 = 0, by1 = [], by2 = []
            for (var u = 0; u < one.length; u++) {
                for (var v = 0; v < two.length; v++) {
                    var top = one[u].level > two[v].level ? one[u] : two[v]
                    if (top.level === 0) continue
                    var cross = _rectCross(one[u].rect, two[v].rect)
                    if (!cross || _rectCovered(cross, reach.slice(top.level))) continue
                    if (top === one[u]) {
                        need1 = Math.max(need1, top.level)
                        if (by1.indexOf(top.pane) < 0) by1.push(top.pane)
                    } else {
                        need2 = Math.max(need2, top.level)
                        if (by2.indexOf(top.pane) < 0) by2.push(top.pane)
                    }
                }
            }
            if (need1 > 0 && need2 > 0) return { order: [], back: need1 > need2 ? by2 : by1 }
            var first = need1 > need2 ? true : need2 > need1 ? false
                      : _expandTopIn(one) >= _expandTopIn(two)
            over.push(first ? splits[s].child1 : splits[s].child2)
        }
        function stack(node) {
            if (!node) return []
            if (node.isLeaf) return drawn.indexOf(node) >= 0 ? [node] : []
            var at = splits.indexOf(node)
            if (at < 0) return []
            var up = over[at]
            return stack(up === node.child1 ? node.child2 : node.child1).concat(stack(up))
        }
        return { order: stack(splitPaneRoot), back: [] }
    }

    /// What `node` draws (_expandOrder), in its root's coordinates: each
    /// pane, where it is drawn past its place (`reach`, by its index in
    /// `drawn`) at level 1 + that index, else its place at 0; and each
    /// divider, at 0.
    function _expandParts(node, drawn, reach) {
        if (!node) return []
        if (node.isLeaf) {
            var k = drawn.indexOf(node)
            return [k >= 0 ? { rect: reach[k], level: k + 1, pane: node }
                           : { rect: node._rectInRoot, level: 0, pane: node }]
        }
        var out = _expandParts(node.child1, drawn, reach).concat(_expandParts(node.child2, drawn, reach))
        if (node.child1 && node.child2) {
            var horizontal = node.splitOrientation === Qt.Horizontal
            var x = _offsetAlong(node.child1, splitPaneRoot, true)
            var y = _offsetAlong(node.child1, splitPaneRoot, false)
            out.push({ rect: horizontal ? Qt.rect(x + node.child1.width, y, _splitHandleSize, node.child1.height)
                                        : Qt.rect(x, y + node.child1.height, node.child1.width, _splitHandleSize),
                       level: 0, pane: null })
        }
        return out
    }

    /// The highest level of `parts` (_expandParts).
    function _expandTopIn(parts) {
        var top = 0
        for (var i = 0; i < parts.length; i++) top = Math.max(top, parts[i].level)
        return top
    }

    /// Where rects `a` and `b` cross, or null where they do not, by more
    /// than a pixel each way: a divider and a pane a pixel off its edge, as
    /// a window's size can leave them, do not.
    function _rectCross(a, b) {
        var x = Math.max(a.x, b.x), y = Math.max(a.y, b.y)
        var w = Math.min(a.x + a.width, b.x + b.width) - x, h = Math.min(a.y + a.height, b.y + b.height) - y
        return w > 1 && h > 1 ? Qt.rect(x, y, w, h) : null
    }

    /// Whether `rects` cover all of `r`, but strips of a pixel (_rectCross).
    function _rectCovered(r, rects) {
        var left = [r]
        for (var i = 0; i < rects.length && left.length > 0; i++) {
            var c = rects[i], next = []
            for (var j = 0; j < left.length; j++) {
                var p = left[j]
                if (!_rectCross(p, c)) {
                    next.push(p)
                    continue
                }
                // What of p is outside c: above, under, then left and right of it.
                var top = Math.max(p.y, c.y), bottom = Math.min(p.y + p.height, c.y + c.height)
                var pieces = [Qt.rect(p.x, p.y, p.width, top - p.y),
                              Qt.rect(p.x, bottom, p.width, p.y + p.height - bottom),
                              Qt.rect(p.x, top, c.x - p.x, bottom - top),
                              Qt.rect(c.x + c.width, top, p.x + p.width - c.x - c.width, bottom - top)]
                for (var k = 0; k < pieces.length; k++)
                    if (pieces[k].width > 1 && pieces[k].height > 1) next.push(pieces[k])
            }
            left = next
        }
        return left.length === 0
    }

    /// Whether `point`, in `item`'s coordinates, is where the panes under a
    /// pane drawn past its place in `item`'s tab get no pointer (its
    /// _expandBlocked). That tab's root is the topmost pane above `item`: a
    /// promoted survivor's wrapper has no parentSplitPane, so the
    /// _rootPane() of a pane inside one stops at it.
    function _underExpandedPane(item, point) {
        var root = null
        for (var p = item; p; p = p.parent)
            if (p._drawnPanes !== undefined) root = p
        if (!root || root._drawnPanes.length === 0) return false
        var q = item.mapToItem(root, point.x, point.y), drawn = root._drawnPanes
        for (var i = 0; i < drawn.length; i++) {
            var e = drawn[i] ? drawn[i]._expandBlocked : null
            if (e && q.x >= e.x && q.y >= e.y && q.x < e.x + e.width && q.y < e.y + e.height) return true
        }
        return false
    }

    /// A web link opened in this pane's terminal: in its tab's browser pane,
    /// the first if it has more, or else in a new one beside this pane.
    /// Returns the pane it is in, null when it could be opened in neither.
    function _openWebLink(url) {
        var leaves = _rootPane().allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            if (leaves[i].isBrowser && leaves[i].browser) {
                leaves[i].browser.openAddress(url)
                return leaves[i]
            }
        }
        var made = split(Qt.Horizontal, { paneKind: "browser", url: url })
        if (made) terminalTabs.broadcastAllTabMetadata()
        return made
    }

    /// A file clicked (Settings > Editor > Open files in an editor pane) or
    /// dropped in this pane's terminal, or opened beside from this file pane's
    /// explorer: shown in its tab's file pane that has it open, at line `line`
    /// when there is one, or else in a new file pane beside this pane. Returns
    /// the pane it is in, null when it could be shown in neither.
    function _openFileBeside(path, line) {
        var leaves = _rootPane().allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            var f = leaves[i].fileView
            if (f && leaves[i]._alive && f.path === path) {
                _rootPane().focusPane(leaves[i])
                if (line > 0) f.showLine(line)
                return leaves[i]
            }
        }
        var made = split(Qt.Horizontal, { paneKind: "file", path: path, line: line || 0 })
        if (made) terminalTabs.broadcastAllTabMetadata()
        return made
    }

    function _getSplitPaneComponent() {
        if (!_splitPaneComponentCache)
            _splitPaneComponentCache = Qt.createComponent("SplitPane.qml")
        return _splitPaneComponentCache
    }

    Component {
        id: profileSettingsComponent
        ProfileSettings { }
    }

    function _createPaneProfile() {
        var ps = _createProfile()
        ps.loadFromString(terminalWindow.profileSettings.composeProfileString())
        ps.currentProfileIndex = terminalWindow.profileSettings.currentProfileIndex
        return ps
    }

    property int paneBadgeCount: 0

    // A pane handed over to an AI tool shows no badge: its attention goes to
    // that tool, which hears of it through the flag _publishAttention still
    // sends. The badge shows again if the person takes the pane back unread.
    readonly property bool handedOverToAI: {
        var id = terminal ? terminal.sessionId : ""
        var h = sessionManager.handovers
        return !!(id && h && h[id] !== undefined)
    }
    // The AI tool it is handed over to, as the tab strip's marker takes it:
    // [{ session, ownerTitle }], empty when it is not handed over. Its header
    // and its card in the tab sidebar show it. A browser, simulator, Android
    // or file pane's is the AI tool that opened it, was handed it or borrows
    // its device (openedBy), while that tool's session runs in a tab
    // (appRoot.paneHolder). `session` is what Take Back from AI is given
    // (TerminalTabs.takeBackFromAI): a file pane's is its fileId, and the
    // others', which have none, "".
    readonly property var handedOver: {
        var page = browser || simulator || android || fileView
        if (page) {
            var holder = page.openedBy !== "" ? appRoot.paneHolder(page.openedBy) : null
            return holder ? [{ session: fileView ? fileView.fileId : "", ownerTitle: holder.title }] : []
        }
        var id = terminal ? terminal.sessionId : ""
        var h = sessionManager.handovers
        return (id && h && h[id] !== undefined) ? [{ session: id, ownerTitle: h[id] }] : []
    }
    readonly property int shownBadgeCount: handedOverToAI ? 0 : paneBadgeCount
    // An AI tool runs here and asks for the person's attention, as the badge
    // says, and has not gone on with its work since: what the Dashboard and the
    // count on its button call needing them. The badge stays until they look.
    readonly property bool agentNeedsPerson: !!terminal && terminal.aiRunning && shownBadgeCount > 0 && !terminal.aiWentOn

    // Chat View (TerminalContainer.repliesOnly): the header's glyph
    // (paneRepliesGlyph) and the Pane menu's item.
    /// The AI tool in this pane whose replies cannot be told apart from the
    /// rest of what it prints ("Raw only"): one whose transcript is not read
    /// (AiCatalog.showsReplies), or one down a remote login, whose transcript
    /// is on the other machine; "" for none.
    readonly property string repliesRawTool: {
        var t = terminal
        if (!t) return ""
        if (t.aiRunning) return t.repliesEligible ? "" : t.aiTool
        return terminalTabs.isRemoteProcess(t.foregroundProcessName) ? AiCatalog.toolOfTitle(t.title) : ""
    }
    /// The glyph's tooltip: what a click does, its keys (repliesOnlyAction)
    /// and where the menu has it, or why it does nothing; its two lines apart
    /// by "\n".
    readonly property string repliesTooltip: {
        var t = terminal
        if (t && t.repliesHere) return qsTr("Show Terminal (⌃⌘R)") + "\n" + qsTr("Pane > Chat View (on)")
        if (t && t.repliesEligible) return qsTr("Chat View (⌃⌘R)") + "\n" + qsTr("Pane > Chat View")
        if (repliesRawTool !== "")
            return qsTr("Chat View unavailable") + "\n"
                 + qsTr("%1's replies cannot be told apart from its other output.").arg(repliesRawTool)
        return qsTr("Chat View unavailable") + "\n" + qsTr("There is no AI tool in this pane.")
    }
    onHandedOverToAIChanged: if (paneBadgeCount > 0 && _alive) _rootPane().badgeCountChanged()

    // M4: the ONE place the badge reaches the wire. paneBadgeCount is a plain
    // property, so this fires for every raise AND every clear -- bell, activity,
    // the auto-answer idle timer, focus, window activate, tab select, and the
    // remote-attach clear. Hooking the individual sites instead would be four
    // hooks today and would silently miss the fifth someone adds later.
    //
    // Guarded (M6b): during a split or survivor promotion a pane can briefly
    // hold no terminal, or hold one it no longer owns.
    onPaneBadgeCountChanged: _publishAttention()

    function _publishAttention() {
        if (!terminal || !_alive) return
        if (terminal._owningPane !== undefined && terminal._owningPane !== splitPaneRoot) return
        terminal.setAttention(paneBadgeCount)
    }
    // Latches for one auto-answer attention episode so a pane that stays quiet
    // badges at most once; cleared when the marker disappears (episode over) or
    // the badge is cleared by focus/select/activate. See _aaIdleTimer.
    property bool _aaIdleBadged: false

    signal tabCloseRequested()
    // Emitted on the ROOT pane after a split, a pane removal, a swap or a
    // rotation, so every pane of the tab can be told its new index, count and
    // place. `sendNow` is true for all but a removal: the tab then sends every
    // pane's META at once.
    signal paneLayoutChanged(bool sendNow)
    signal focusedTitleChanged(string title)
    signal focusedCurrentDirChanged(string dir)
    signal focusedForegroundProcessChanged(string name, string label)
    signal focusedTerminalSizeChanged(size terminalSize)
    signal badgeCountChanged()
    signal remoteControlChanged()
    // Emitted on the ROOT pane when any leaf's note changes, so the tab strip
    // can show its indicator. The note itself is per SESSION, not per tab.
    signal noteStateChanged()
    // Re-emitted on the ROOT pane when a write this app sent was refused, so the
    // tab strip can put the user's draft back in front of them.
    signal noteRejected(int requestId, int status, bool windowScope, string currentText, string sessionId)
    signal noteAccepted(int requestId, bool windowScope, string sessionId)
    signal noteWritesAbandoned(var requestIds)
    // Emitted on the ROOT pane when the daemon pushes a per-session auto-answer
    // policy change for any leaf of this tab (a remote client toggled it).
    // Routed regardless of focus — the target pane need not be the focused leaf.
    signal autoAnswerPolicyPushed(bool enabled)

    // Return the currently focused leaf
    function focusedLeaf() {
        if (isLeaf) return isFocused ? splitPaneRoot : null
        var leaves = allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            if (leaves[i].isFocused) return leaves[i]
        }
        if (leaves.length > 0) {
            focusPane(leaves[0], undefined, false)
            return leaves[0]
        }
        return null
    }

    /// The pane the tab's title follows: the main pane, or the first one.
    function mainLeaf() {
        var leaves = allLeaves()
        for (var i = 0; i < leaves.length; i++)
            if (leaves[i].isMainPane) return leaves[i]
        return leaves.length > 0 ? leaves[0] : null
    }

    /// On the root after its panes changed: exactly one main pane, the first
    /// pane when it closed or none was saved, and the tab's title from it.
    function _ensureMainPane() {
        var leaves = allLeaves()
        var main = mainLeaf()
        for (var i = 0; i < leaves.length; i++)
            leaves[i].isMainPane = (leaves[i] === main)
        _emitMainSignals(main)
    }

    // Recursively collect all leaf SplitPanes in left-to-right order
    function allLeaves() {
        if (isLeaf) return [splitPaneRoot]
        var result = []
        if (child1) result = result.concat(child1.allLeaves())
        if (child2) result = result.concat(child2.allLeaves())
        return result
    }

    // Set focus on one leaf, unfocus all others (called on root).
    //
    // `acknowledge` distinguishes a USER looking at a pane from the code merely
    // repairing focus after restructuring. Clearing a badge means "you have seen
    // this"; a detach, a pane close or a shell exit is not the user reading
    // anything. Structural callers pass false, or a detach silently erases an
    // unread badge on a pane nobody touched.
    //
    // `fade` (the sidebar's pane cards) eases the dim of unfocused panes off
    // the pane focused and onto the one that had the focus.
    function focusPane(leaf, showBorder, acknowledge, fade) {
        // A pane under an expanded pane is not focused out of sight: a click
        // on its card in the sidebar, or any other way to it, puts the
        // expanded panes over it back first, or, expanded itself, draws it
        // over them (_uncoverPane). Under the window's expand lock, the lock
        // puts this one over the tab instead, once it has the focus.
        var expandLocked = terminalTabs.expandLocked
        if (leaf && !expandLocked) leaf._rootPane()._uncoverPane(leaf)
        var leaves = allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            // The Behavior on _dimShown reads _easeDim only when _dimShown is
            // written, and the isFocused write re-evaluates _dimShown's
            // binding there and then: the dim eases (or jumps) from inside
            // that write. An ease started there runs on after _easeDim is
            // false again; a later change of focus without fade jumps, and
            // cuts it short.
            leaves[i]._easeDim = fade === true
            leaves[i].isFocused = (leaves[i] === leaf)
            leaves[i]._easeDim = false
        }
        if (expandLocked) terminalTabs._expandLockFocused(leaf)
        // What it shows takes the keys of the Dashboard's window while it is
        // there: here nothing does, rather than the pane focused before.
        if (leaf && leaf.contentAway && !leaf._addressEditing()) leaf.forceActiveFocus()
        if (leaf && leaf.terminal && leaf._alive) {
            leaf.terminal.activate()
            _emitFocusedSignals(leaf)
            if (showBorder !== false && leaves.length > 1)
                leaf.flashBorder()
            _syncPaneToWindow(leaf)
            if (acknowledge !== false) leaf.markSeen()
        }
        // A browser pane: its page takes the keyboard, unless the person is
        // typing an address. No profile goes to the window: the page has none.
        if (leaf && leaf.browser && leaf._alive) {
            if (!leaf._addressEditing()) leaf.browser.forceActiveFocus()
            _emitMainSignals(mainLeaf())
            if (showBorder !== false && leaves.length > 1)
                leaf.flashBorder()
        }
        // A simulator pane: it takes the keyboard from the terminal that had
        // it, and types nothing.
        if (leaf && leaf.simulator && leaf._alive) {
            leaf.simulator.forceActiveFocus()
            _emitMainSignals(mainLeaf())
            if (showBorder !== false && leaves.length > 1)
                leaf.flashBorder()
        }
        // An Android pane: its screen takes the keyboard, and types on the
        // device (AndroidEmulatorView).
        if (leaf && leaf.android && leaf._alive) {
            leaf.android.forceActiveFocus()
            _emitMainSignals(mainLeaf())
            if (showBorder !== false && leaves.length > 1)
                leaf.flashBorder()
        }
        // A file pane: its view takes the keyboard, for its editor.
        if (leaf && leaf.fileView && leaf._alive) {
            leaf.fileView.forceActiveFocus()
            _emitMainSignals(mainLeaf())
            if (showBorder !== false && leaves.length > 1)
                leaf.flashBorder()
        }
    }

    // Push a pane's profile to the window-level profileSettings (and appSettings)
    function _syncPaneToWindow(leaf) {
        if (!leaf || !leaf.paneProfileSettings) return
        // Only for a pane of the window's current tab. The window's profile is
        // the current tab's: TerminalTabs saves every change of it into the
        // current tab's row and its focused pane, and _syncingPaneProfile only
        // holds that off when it is set on the current tab's root. Pushed from a
        // tab not shown, a pane closed there by a remote client or an AI tool
        // gave the tab in front the hidden tab's look. That tab's row takes it
        // instead: when the tab is selected, loadTabProfile gives the focused
        // pane the row's profile, which was that of the pane focused before.
        if (terminalTabs.currentRootSplitPane() !== _rootPane()) {
            terminalTabs.saveCurrentTabProfile(terminalTabs._indexOfRootPane(_rootPane()),
                                               leaf.paneProfileSettings)
            return
        }
        _syncingPaneProfile = true
        // The index first: loading the profile saves both into the tab's row.
        terminalWindow.profileSettings.currentProfileIndex =
            leaf.paneProfileSettings.currentProfileIndex
        terminalWindow.profileSettings.loadFromString(
            leaf.paneProfileSettings.composeProfileString())
        // appSettings is the active window's, which would take this look. This
        // window's goes there when it is activated (loadTabProfile).
        if (appRoot.activeTerminalWindow === terminalWindow)
            terminalWindow.profileSettings.syncToAppSettings()
        _syncingPaneProfile = false
    }

    function flashBorder() {
        focusBorder.opacity = 1.0
        fadeOut.restart()
    }

    function focusNext() {
        var leaves = allLeaves()
        if (leaves.length <= 1) return
        var idx = _focusedIndex(leaves)
        focusPane(leaves[(idx + 1) % leaves.length])
    }

    function focusPrevious() {
        var leaves = allLeaves()
        if (leaves.length <= 1) return
        var idx = _focusedIndex(leaves)
        focusPane(leaves[(idx - 1 + leaves.length) % leaves.length])
    }

    function _focusedIndex(leaves) {
        for (var i = 0; i < leaves.length; i++) {
            if (leaves[i].isFocused) return i
        }
        return 0
    }

    // Emit all focused-* signals so TerminalTabs can update its model. The
    // title, directory and process are the main pane's, whichever has focus.
    function _emitFocusedSignals(leaf) {
        if (!leaf || !leaf.terminal) return
        _emitMainSignals(mainLeaf())
        focusedTerminalSizeChanged(leaf.terminal.terminalSize)
    }

    function _emitMainSignals(leaf) {
        if (leaf && leaf.browser) {
            // A page: its title, and no folder or program.
            focusedTitleChanged(leaf.browser.title || "")
            focusedCurrentDirChanged("")
            focusedForegroundProcessChanged("", "")
            return
        }
        if (leaf && leaf.simulator) {
            // A simulated device: its name, and no folder or program.
            focusedTitleChanged(leaf.simulator.shownName)
            focusedCurrentDirChanged("")
            focusedForegroundProcessChanged("", "")
            return
        }
        if (leaf && leaf.android) {
            // An Android virtual device: its name, and no folder or program.
            focusedTitleChanged(leaf.android.shownName)
            focusedCurrentDirChanged("")
            focusedForegroundProcessChanged("", "")
            return
        }
        if (leaf && leaf.fileView) {
            // A file: its name, and no folder or program.
            focusedTitleChanged(leaf.fileView.title)
            focusedCurrentDirChanged("")
            focusedForegroundProcessChanged("", "")
            return
        }
        if (!leaf || !leaf.terminal) return
        focusedTitleChanged(leaf.terminal.title || "")
        focusedCurrentDirChanged(leaf.terminal.currentDir || "")
        focusedForegroundProcessChanged(
            leaf.terminal.foregroundProcessName || "",
            leaf.terminal.foregroundProcessLabel || "")
    }

    // Activate the currently focused leaf's terminal (for tab switching)
    function activateFocused() {
        var leaf = focusedLeaf()
        if (leaf && leaf.terminal)
            leaf.terminal.activate()
        else if (leaf && leaf.browser && !leaf._addressEditing())
            leaf.browser.forceActiveFocus()
        else if (leaf && leaf.simulator)
            leaf.simulator.forceActiveFocus()
        else if (leaf && leaf.android)
            leaf.android.forceActiveFocus()
        else if (leaf && leaf.fileView)
            leaf.fileView.forceActiveFocus()
    }

    // While split() builds the new pane: its terminal's start runs a nested
    // event loop, in which another split of this same leaf can arrive (an AI
    // asking for a pane, a shortcut). Splitting a leaf that is half way to
    // becoming a branch would build a second pair over the first.
    property bool _splitting: false

    // Split this leaf into a branch. Returns the new pane, or null when this
    // pane cannot be split now. `keepFocus` leaves the focus where it was --
    // a pane opened for an AI tool -- instead of moving it to the new pane.
    // `newTermProps.paneKind` "browser" makes the new pane a web page opening
    // `newTermProps.url` instead of a terminal; "simulator" the screen of the
    // simulated device `newTermProps.udid` ("" picks one); "android" the
    // screen of the Android emulator of AVD `newTermProps.avd` ("" picks one).
    // `before` puts the new pane first, above (or left of) this one: the room
    // above a shortened pane (_paneInRoom).
    function split(orientation, newTermProps, keepFocus, before) {
        if (!isLeaf || !(terminal || browser || simulator || android || fileView) || _splitting) return null
        _splitting = true
        try {
            return _splitNow(orientation, newTermProps, keepFocus, before === true)
        } finally {
            _splitting = false
            // A split that stopped part way never started its slide: its
            // panes are drawn where they go, and their terminals let go.
            _rootPane()._settleUnstartedSlide()
        }
    }

    function _splitNow(orientation, newTermProps, keepFocus, before) {
        // Every expanded pane goes back to its place, at once, before the
        // layout changes, and a pane sliding or growing is drawn where it goes.
        _rootPane()._settleSlides()
        _rootPane()._retractAll(false)
        var wasFocused = isFocused
        // A tab's only pane without a header has no choice to take (a
        // browser's toolbar always shows, whatever the choice).
        var headerShown = paneHeaderVisible && (!!parentSplitPane || !!terminal) ? paneHeaderShown
                                                                                 : appSettings.paneHeadersShown
        var existingTerminal = terminal
        var existingBrowser = browser
        var existingSimulator = simulator
        var existingAndroid = android
        var existingFile = fileView
        // What this pane shows, which its first half keeps: its terminal, its
        // page, its simulated or emulated screen or its file.
        var existingContent = existingTerminal || existingBrowser || existingSimulator || existingAndroid
                              || existingFile
        var existingProfile = paneProfileSettings
        var wrapper = _terminalWrapper
        // Side by side, both halves keep a pane's own top and bottom edges;
        // stacked, the divider is the first half's bottom and the second's
        // top, and both are drawn whole that way, unless a room is filled
        // (_paneInRoom). Its own left and right edges the same way across. A
        // tab's only pane has none to keep.
        var keepHeight = orientation === Qt.Horizontal && !!parentSplitPane
        var keepWidth = orientation === Qt.Vertical && !!parentSplitPane
        var heightShare = keepHeight ? paneHeightShare : 1
        var topShare = keepHeight ? paneTopShare : 0
        var widthShare = keepWidth ? paneWidthShare : 1
        var leftShare = keepWidth ? paneLeftShare : 0

        // Create SplitView
        var sv = splitViewComponent.createObject(splitPaneRoot, {
            "orientation": orientation, "ownerPane": splitPaneRoot
        })

        // Create child1 — gets existing terminal and shares existing profile.
        // All profiles are parented to terminalWindow (not to child panes)
        // so they survive child pane destruction without cascade-delete issues.
        var c1 = _getSplitPaneComponent().createObject(sv, {
            "parentSplitPane": splitPaneRoot,
            "isFocused": false,
            "_skipAutoCreate": true
        })
        // The slide, set up before anything moves (_beginSplitSlide).
        var slide = _rootPane()._beginSplitSlide(splitPaneRoot, sv, c1, orientation)
        c1.paneProfileSettings = existingProfile
        // The original terminal keeps its pane's name, including one kept
        // unseen while this was its tab's only pane. A tab's only pane with
        // no name of its own takes the name the tab was given, if any: it
        // was the tab until now.
        c1.paneName = (paneName === "" && !parentSplitPane && existingTerminal)
                ? (existingTerminal.customTitle || "") : paneName
        c1.paneDim = paneDim
        c1.dashboardWindow = dashboardWindow
        c1._panelFrameSize = _panelFrameSize
        c1._panelFrameRadius = _panelFrameRadius
        c1.paneHeightShare = heightShare
        c1.paneTopShare = topShare
        c1.paneWidthShare = widthShare
        c1.paneLeftShare = leftShare
        c1.paneHeaderShown = headerShown
        c1.isMainPane = isMainPane || !parentSplitPane
        c1.orchestratorSetBy = orchestratorSetBy
        c1.orchestratorRules = orchestratorRules
        existingContent.anchors.fill = undefined
        fileIO.reparentItem(existingContent, c1)
        existingContent.anchors.fill = c1
        if (existingTerminal) {
            c1.terminal = existingTerminal
            _rootPane()._connectTerminalToPane(existingTerminal, c1)
        } else if (existingBrowser) {
            c1.paneKind = "browser"
            c1.browser = existingBrowser
            _rootPane()._connectBrowserToPane(existingBrowser, c1)
        } else if (existingSimulator) {
            c1.paneKind = "simulator"
            c1.simulator = existingSimulator
            _rootPane()._connectSimulatorToPane(existingSimulator, c1)
        } else if (existingFile) {
            c1.paneKind = "file"
            c1.fileView = existingFile
            _rootPane()._connectFileToPane(existingFile, c1)
        } else {
            c1.paneKind = "android"
            c1.android = existingAndroid
            _rootPane()._connectAndroidToPane(existingAndroid, c1)
        }

        // Clean up wrapper from a previous removeChild. The terminal was just
        // reparented out of it, so the wrapper is empty and safe to destroy.
        if (wrapper) {
            wrapper.terminal = null
            wrapper.browser = null
            wrapper.simulator = null
            wrapper.android = null
            wrapper.fileView = null
            wrapper.paneProfileSettings = null
            wrapper.visible = false
            wrapper.destroy()
        }

        // Create child2 with new terminal + new profile (parented to terminalWindow)
        var c2 = _getSplitPaneComponent().createObject(sv, {
            "parentSplitPane": splitPaneRoot,
            "isFocused": false,
            "_skipAutoCreate": true
        })
        c2.paneHeightShare = heightShare
        c2.paneTopShare = topShare
        c2.paneWidthShare = widthShare
        c2.paneLeftShare = leftShare
        // First, the half that keeps what this pane shows second: reordered
        // in the SplitView, nothing reparented.
        if (before) sv.moveItem(1, 0)
        // It slides in, set before what it shows is made: a page made frozen
        // never shows its native view over the panes, and the frames drawn
        // while a terminal starts (a nested event loop) show this pane as it
        // was.
        _rootPane()._slideEnter(slide, c2, orientation, before)
        var termProps = newTermProps || {}
        if (termProps.paneKind === "browser") {
            // A web page: no profile, terminal or shell. Its name, dim and
            // header choice are the pane's, as a terminal pane's are.
            c2.paneKind = "browser"
            c2.paneName = (typeof termProps.paneName === "string") ? termProps.paneName : ""
            c2.paneDim = paneDim
            c2.paneHeaderShown = headerShown
            c2.browser = _createBrowser(c2, termProps.url || "", termProps.openedBy || "", termProps.openedOrder || 0)
            _rootPane()._connectBrowserToPane(c2.browser, c2)
        } else if (termProps.paneKind === "simulator") {
            // A simulated device's screen: no profile, terminal or shell
            // either, as a web page.
            c2.paneKind = "simulator"
            c2.paneName = (typeof termProps.paneName === "string") ? termProps.paneName : ""
            c2.paneDim = paneDim
            c2.paneHeaderShown = headerShown
            c2.simulator = _createSimulator(c2, termProps.udid || "", "", "", "", termProps.openedBy || "",
                                            termProps.openedOrder || 0)
            _rootPane()._connectSimulatorToPane(c2.simulator, c2)
            // A device asked for is shown as one picked is: booted if it is
            // shut down, and remembered.
            if (termProps.udid) c2.simulator.showDevice(termProps.udid)
        } else if (termProps.paneKind === "android") {
            // An Android emulator's screen: no profile, terminal or shell
            // either, as a simulated device's.
            c2.paneKind = "android"
            c2.paneName = (typeof termProps.paneName === "string") ? termProps.paneName : ""
            c2.paneDim = paneDim
            c2.paneHeaderShown = headerShown
            c2.android = _createAndroid(c2, "", "", termProps.openedBy || "", termProps.openedOrder || 0)
            _rootPane()._connectAndroidToPane(c2.android, c2)
            // An AVD asked for is shown as one picked is: booted if no
            // emulator runs it, and remembered.
            if (termProps.avd) c2.android.showDevice(termProps.avd)
        } else if (termProps.paneKind === "file") {
            // A file: no profile, terminal or shell either, as a web page.
            // `path` "" is a new file, not saved yet.
            c2.paneKind = "file"
            c2.paneName = (typeof termProps.paneName === "string") ? termProps.paneName : ""
            c2.paneDim = paneDim
            c2.paneHeaderShown = headerShown
            c2.fileView = _createFile(c2, termProps.path || "", termProps.line || 0,
                                      termProps.openedBy ? { openedBy: termProps.openedBy,
                                                             openedOrder: termProps.openedOrder || 0 } : {})
            _rootPane()._connectFileToPane(c2.fileView, c2)
        } else {
            // The new pane takes this one's profile, unless it comes with one of
            // its own: a closed pane put back (TerminalTabs._reopenClosedPane).
            // Like the name, a pane's, not a terminal property. A browser pane
            // has no profile: the new pane takes the window's then.
            var ownProfile = typeof termProps.paneProfileString === "string" && termProps.paneProfileString !== ""
            var fromProfile = existingProfile || terminalWindow.profileSettings
            var newProfile = _createProfile()
            newProfile.loadFromString(ownProfile ? termProps.paneProfileString : fromProfile.composeProfileString())
            newProfile.currentProfileIndex = (ownProfile && termProps.paneProfileIndex !== undefined)
                    ? termProps.paneProfileIndex : fromProfile.currentProfileIndex
            delete termProps.paneProfileString
            delete termProps.paneProfileIndex
            c2.paneProfileSettings = newProfile
            // A name asked for with the new pane is the PANE's, not a terminal
            // property: taken out before the rest goes to createObject. Without
            // one the new pane starts on its automatic title.
            c2.paneName = (typeof termProps.paneName === "string") ? termProps.paneName : ""
            c2.paneDim = paneDim
            c2.paneHeaderShown = headerShown
            delete termProps.paneName
            // Pass profileSettings as initial property (see comment in onCompleted below)
            termProps.profileSettings = newProfile
            // A split shares its tab's auto-answer policy: seed the new pane with the
            // existing pane's resolved value so its onSessionIdChanged send is correct.
            // Carry the explicit-override flag too, so splitting a pane a remote client
            // toggled individually keeps that override across the next bulk refresh
            // (see autoAnswerExplicit; not persisted across app restart). Split
            // from a browser pane, it is sent the tab's policy once made (below).
            if (existingTerminal) {
                termProps.autoAnswerEffective = existingTerminal.autoAnswerEffective
                termProps.autoAnswerExplicit = existingTerminal.autoAnswerExplicit
            }
            // Inherit the tab's identity BEFORE the terminal is created, exactly as
            // _restoreLeaf does ("Must be set before attach to avoid race"). Both
            // default to 0 (PreprocessedTerminal), and the new pane's session reports
            // whatever it holds when its meta first goes out. A remote client drops
            // windowId == 0 from its window grouping entirely
            // (ConnectionManager: alive.filter { $0.windowId != 0 }), so a split pane
            // stamped 0 vanished from the window on the client -- it showed one pane
            // instead of two, while the session stayed in the flat list and could
            // still be attached to.
            //
            // Set here rather than via a broadcastAllTabMetadata() after the split, so
            // there is no window in which the session announces itself as ungrouped.
            // A browser pane has no terminal to take them from: its tab's row has them.
            termProps.windowId = existingTerminal ? existingTerminal.windowId : terminalTabs.windowId
            termProps.tabIndex = existingTerminal ? existingTerminal.tabIndex
                                                  : terminalTabs._indexOfRootPane(_rootPane())
            var newTerminal = _createTerminal(c2, termProps)
            c2.terminal = newTerminal
            _rootPane()._connectTerminalToPane(newTerminal, c2)
            if (!existingTerminal) terminalTabs.pushAutoAnswerPolicy(termProps.tabIndex)
        }

        // Convert from leaf to branch
        paneProfileSettings = null
        terminal = null
        browser = null
        simulator = null
        android = null
        fileView = null
        paneKind = "terminal"  // c1 shows what this pane showed
        _terminalWrapper = null
        paneName = ""          // moved to c1 with the terminal
        dashboardWindow = null
        orchestratorSetBy = ""
        orchestratorRules = ""
        splitView = sv
        child1 = before ? c2 : c1
        child2 = before ? c1 : c2
        splitOrientation = orientation

        // Equal sizes. A pane in a tab that is not showing has no size yet (an
        // AI splitting a background tab): halves of 0 gave the first pane none
        // and the second the whole tab once shown. Hold the half then, as a
        // restored split holds its ratio, until the tab has a size.
        var size = orientation === Qt.Horizontal ? width : height
        _restoredRatio = size > 0 ? 0 : 0.5
        _applySplitRatio(0.5)

        if (keepFocus) {
            // The pane that had the focus keeps it, and its terminal the
            // keyboard, which moving it into c1 took away. Nothing is
            // activated in a tab or window that is not the person's.
            if (wasFocused) {
                c1.isFocused = true
                if (_rootPane().shouldHaveFocus) {
                    if (existingTerminal) existingTerminal.activate()
                    else existingContent.forceActiveFocus()
                }
            }
        } else {
            // Focus the new pane (suppress border flash during split)
            _rootPane().focusPane(c2, false)
        }
        _rootPane()._startSlide(slide)
        _rootPane().paneLayoutChanged(true)
        return c2
    }

    /// Ask about each file of this tab with changes not saved (called on
    /// root), as closing its pane does (closePane): false when one of the
    /// questions was cancelled, and nothing is to close.
    function confirmUnsavedFiles() {
        var leaves = allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            var f = leaves[i].fileView
            if (f && leaves[i]._alive && f.modified && f.askToSave() < 0) return false
        }
        return true
    }

    // Close the currently focused pane (called on root)
    function closeFocusedPane() {
        closePane(focusedLeaf())
    }

    /// Close `leaf`, a pane of this tab (called on root). The only pane of a
    /// tab closes as its tab.
    function closePane(leaf) {
        if (!leaf) return
        if (leaf === splitPaneRoot && isLeaf) {
            tabCloseRequested()
            return
        }
        // A file with changes not saved: Save, Don't Save or Cancel. The
        // question runs a nested event loop, in which the pane can go.
        if (leaf.fileView && leaf.fileView.askToSave() < 0) return
        if (!leaf._alive) return
        // Closing ONE pane of a split destroys its session, so its note goes
        // with it -- the same bargain as closing a tab, and it deserves the same
        // question. A note not known yet is not none: it is asked for first, and
        // the close starts again once it is known (TerminalTabs._retryNoteWaits).
        if (terminalTabs.waitForPaneNote(splitPaneRoot, leaf.terminal)) return
        var noted = !!leaf.terminal && leaf.terminal.hasNote()
        if (noted) {
            if (!terminalTabs.confirmPaneNoteLoss()) return
            // Re-check: the prompt runs a nested event loop, and the pane can be
            // taken away underneath it by a remote close or a shell exit.
            if (!leaf || !leaf._alive) return
        }
        if (!leaf.parentSplitPane) return
        // Kept for Reopen Closed Tab, before its note goes.
        terminalTabs.rememberClosedPane(leaf)
        if (noted) leaf.deleteLeafNotes()
        leaf.parentSplitPane.removeChild(leaf)
    }

    // Remove a child and promote the surviving sibling
    /// Remove `deadChild` and promote its sibling.
    ///
    /// `keepSessions` detaches instead of destroying: the local QML view is torn
    /// down but the DAEMON session is left running, so it can be re-attached
    /// elsewhere. That is what "detach pane to its own tab" needs -- the pane is
    /// a view onto a session that lives in the daemon, and moving it means
    /// dropping this view and building a new one bound to the same uuid.
    ///
    /// The survivor-promotion below is untouched by the flag, which matters: the
    /// wrapper dance exists because reparenting a live QQuickPaintedItem +
    /// ShaderEffect chain corrupts rendering, and a detach must not become a
    /// second way to get that wrong.
    ///
    /// `keepFocus` -- a pane closed for an AI tool or a remote client -- leaves
    /// the focus with the pane that has it, as split()'s does, and typing in
    /// its address field goes on; and the keyboard with the sidebar or a menu
    /// that has it. Otherwise the tab's first pane takes it.
    function removeChild(deadChild, keepSessions, keepFocus) {
        var focused = keepFocus
            ? _rootPane().allLeaves().filter(function(l) { return l.isFocused && !_isWithinPane(l, deadChild) })[0]
            : undefined
        var typed = focused ? focused._addressTyped() : null
        // Every expanded pane goes back to its place first, at once: one may
        // be the one closing, and the items it raised may become a wrapper. A
        // slide ends first too: its panes may be these.
        _rootPane()._settleSlides()
        _rootPane()._retractAll(false)
        // A divider of this split, or of one inside it, held down: its
        // SplitView is destroyed below, or the panes under it laid out
        // anew, and no release will end the drag (_endDividerDrag).
        var drag = _rootPane()._dividerDrag
        if (drag && (!drag.owner._alive || _isWithinPane(drag.owner, splitPaneRoot)))
            _rootPane()._endDividerDrag(true)
        var survivor = (deadChild === child1) ? child2 : child1
        var oldSv = splitView
        // Where both are drawn, for the survivor to grow from over the
        // closed one's room (_beginGrowSlide), before either moves.
        var survivorAt = survivor.mapToItem(splitPaneRoot, 0, 0)
        var growFrom = Qt.rect(survivorAt.x, survivorAt.y, survivor.width, survivor.height)
        var deadAt = deadChild.mapToItem(splitPaneRoot, 0, 0)
        var deadRoom = Qt.rect(deadAt.x, deadAt.y, deadChild.width, deadChild.height)
        var deadColor = _slideFillColorOf(deadChild)
        var survivorWasLeaf = survivor.isLeaf

        // Hide and destroy the dead child ONLY (NOT the SplitView yet — hiding
        // the SplitView would hide the survivor's subtree, causing its
        // ShaderEffectSource to stop capturing and go ghostly).
        deadChild._alive = false
        deadChild.visible = false
        if (!keepSessions)
            deadChild.destroyAllSessions()
        if (deadChild.isLeaf) {
            _destroyLeafContents(deadChild)
        } else {
            _destroyTree(deadChild)
        }
        deadChild.destroy()

        // The survivor grows into the room, from before it is promoted
        // (_beginGrowSlide).
        _rootPane()._beginGrowSlide(splitPaneRoot, survivor, survivorWasLeaf, growFrom, deadRoom, deadColor)

        if (survivor.isLeaf) {
            // Leaf promotion: wrap survivor so its terminal never moves
            _reparentAsWrapper(survivor)
            terminal = survivor.terminal
            browser = survivor.browser
            simulator = survivor.simulator
            android = survivor.android
            fileView = survivor.fileView
            paneKind = survivor.paneKind
            paneProfileSettings = survivor.paneProfileSettings
            // The name goes with the terminal. When this makes it its tab's
            // only pane, the name is kept without showing.
            paneName = survivor.paneName
            paneDim = survivor.paneDim
            dashboardWindow = survivor.dashboardWindow
            _panelFrameSize = survivor._panelFrameSize
            _panelFrameRadius = survivor._panelFrameRadius
            // A tab's only pane fills it: no share kept unseen, to come back
            // drawn at a later split.
            var inSplit = !!parentSplitPane
            paneHeightShare = inSplit ? survivor.paneHeightShare : 1
            paneTopShare = inSplit ? survivor.paneTopShare : 0
            paneWidthShare = inSplit ? survivor.paneWidthShare : 1
            paneLeftShare = inSplit ? survivor.paneLeftShare : 0
            paneHeaderShown = survivor.paneHeaderShown
            isMainPane = survivor.isMainPane
            orchestratorSetBy = survivor.orchestratorSetBy
            orchestratorRules = survivor.orchestratorRules
            _terminalWrapper = survivor
            splitOrientation = -1
            _restoredRatio = 0
            splitView = null
            child1 = null
            child2 = null
            if (terminal) _rootPane()._connectTerminalToPane(terminal, splitPaneRoot)
            if (browser) {
                // The wrapper shows no toolbar of its own: this pane does.
                survivor.browser = null
                survivor.paneKind = "terminal"
                _rootPane()._connectBrowserToPane(browser, splitPaneRoot)
            }
            if (simulator) {
                // Nor a simulator pane's header.
                survivor.simulator = null
                survivor.paneKind = "terminal"
                _rootPane()._connectSimulatorToPane(simulator, splitPaneRoot)
            }
            if (android) {
                // Nor an Android pane's.
                survivor.android = null
                survivor.paneKind = "terminal"
                _rootPane()._connectAndroidToPane(android, splitPaneRoot)
            }
            if (fileView) {
                // Nor a file pane's.
                survivor.fileView = null
                survivor.paneKind = "terminal"
                _rootPane()._connectFileToPane(fileView, splitPaneRoot)
            }
        } else {
            // Branch promotion: wrap survivor so its terminal descendants never move
            _reparentAsWrapper(survivor)
            splitView = survivor.splitView
            _restoredRatio = survivor._restoredRatio
            if (splitView) splitView.ownerPane = splitPaneRoot
            child1 = survivor.child1
            child2 = survivor.child2
            splitOrientation = survivor.splitOrientation
            _terminalWrapper = survivor

            // Children point to root for tree traversal
            if (child1) child1.parentSplitPane = splitPaneRoot
            if (child2) child2.parentSplitPane = splitPaneRoot
        }

        // NOW hide and destroy the old SplitView — survivor has been reparented out.
        oldSv.visible = false
        oldSv.destroy()

        // Ensure all surviving terminals and pages are visible (reparenting
        // out of a hidden SplitView can leave inherited visibility stale).
        var root = _rootPane()
        var leaves = root.allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            if (leaves[i].terminal)
                leaves[i].terminal.visible = true
            if (leaves[i].browser)
                leaves[i].browser.visible = true
            if (leaves[i].simulator)
                leaves[i].simulator.visible = true
            if (leaves[i].android)
                leaves[i].android.visible = true
            if (leaves[i].fileView)
                leaves[i].fileView.visible = true
        }
        if (focused === survivor && survivorWasLeaf) focused = splitPaneRoot
        if (keepFocus && (!root.shouldHaveFocus || (focused && root._keyboardElsewhere()))) {
            // Nothing is activated in a tab or window that is not the
            // person's: it would take the keyboard from the one that is.
            var next = focused || leaves[0]
            for (var j = 0; j < leaves.length; j++) leaves[j].isFocused = (leaves[j] === next)
            // As focusPane does: the closed pane's profile, left in the window,
            // would go to `next` once the window is active (loadTabProfile).
            if (!focused && next.terminal) root._syncPaneToWindow(next)
        } else if (focused) {
            root.focusPane(focused, false, false)
            if (typed) focused._typeAddressOn(typed)
        } else if (leaves.length > 0) {
            root.focusPane(leaves[0], undefined, false)
        }

        // A MEMBERSHIP change needs an aggregate recompute even when no surviving
        // count changed: removing the pane that held the only badge emits nothing
        // by itself, leaving the tab's cached badgeCount showing a badge for a
        // session that is no longer in it. The note glyph has exactly the same
        // shape -- close or detach the only noted pane and no surviving note
        // changes, so nothing would clear the tab's indicator.
        root.badgeCountChanged()
        root.noteStateChanged()
        root.paneLayoutChanged(false)
    }

    /// Whether the keyboard is in this window but outside this tab's panes
    /// (called on root): with the sidebar or a menu. An item around the panes
    /// has it when nothing does.
    function _keyboardElsewhere() {
        var keys = Window.activeFocusItem
        if (!keys) return false
        for (var i = splitPaneRoot; i; i = i.parent) if (i === keys) return false
        for (var k = keys; k; k = k.parent) if (k === splitPaneRoot) return false
        return true
    }

    // Recursively destroy an entire subtree (used when a branch is the dead child)
    function _destroyTree(node) {
        node._alive = false
        node.visible = false
        if (node.isLeaf) {
            _destroyLeafContents(node)
        } else {
            if (node.child1) _destroyTree(node.child1)
            if (node.child2) _destroyTree(node.child2)
            if (node.splitView) node.splitView.destroy()
        }
    }

    // Walk up the tree to find the root SplitPane (the one owned by TerminalTabs)
    function _rootPane() {
        var node = splitPaneRoot
        while (node.parentSplitPane) node = node.parentSplitPane
        return node
    }

    // Invalidate signal token, hide, and destroy a leaf's terminal + profile,
    // its page or its simulated screen
    function _destroyLeafContents(node) {
        if (node.terminal) {
            if (node.terminal._connectionToken)
                node.terminal._connectionToken.valid = false
            node.terminal.visible = false
            node.terminal.destroy()
        }
        if (node.browser) {
            if (node.browser._connectionToken)
                node.browser._connectionToken.valid = false
            node.browser.visible = false
            node.browser.destroy()
        }
        if (node.simulator) {
            if (node.simulator._connectionToken)
                node.simulator._connectionToken.valid = false
            node.simulator.visible = false
            node.simulator.destroy()
        }
        if (node.android) {
            if (node.android._connectionToken)
                node.android._connectionToken.valid = false
            node.android.visible = false
            node.android.destroy()
        }
        if (node.fileView) {
            if (node.fileView._connectionToken)
                node.fileView._connectionToken.valid = false
            node.fileView.visible = false
            node.fileView.destroy()
        }
        if (node.paneProfileSettings) node.paneProfileSettings.destroy()
    }

    // Reparent a survivor SplitPane to this node as a transparent wrapper.
    // Only the plain Item moves — any terminals inside stay in place,
    // preserving their QQuickPaintedItem + ShaderEffect rendering chain.
    function _reparentAsWrapper(item) {
        item.anchors.fill = undefined
        item.parent = splitPaneRoot
        fileIO.reparentObject(item, splitPaneRoot)
        item.anchors.fill = splitPaneRoot
        item.parentSplitPane = null
    }

    // Explicitly DESTROY all daemon sessions in this subtree, and let go of
    // a device a simulator or Android pane in it is booting
    // (simulatorComponent and androidComponent _dropBoot)
    function destroyAllSessions() {
        var leaves = allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            if (leaves[i].terminal)
                leaves[i].terminal.closeSession()
            if (leaves[i].simulator)
                leaves[i].simulator._dropBoot()
            if (leaves[i].android)
                leaves[i].android._dropBoot()
        }
    }

    // --- Swap Panes, Rotate Split and divider moves (all called on root) -----
    //
    // Nothing here starts, stops or re-attaches a shell: every terminal stays
    // the same object, with its session. Each change ends with
    // paneLayoutChanged(true), so the tab re-stamps its panes and sends every
    // pane's META at once, as after a split.

    /// Nothing is rearranged while a pane of this tab is being split: its
    /// terminal's start runs a nested event loop, in which a swap or rotation
    /// can arrive, and the leaf is half way to becoming a branch.
    function _rearrangeBlocked() {
        var leaves = allLeaves()
        for (var i = 0; i < leaves.length; i++)
            if (leaves[i]._splitting) return true
        return false
    }

    /// A pane of this tab that is part of a split, with a terminal, a page or
    /// a simulated screen.
    function _isSplitLeafOfThisTab(leaf) {
        return !!(leaf && leaf.isLeaf && leaf._alive
                  && (leaf.terminal || leaf.browser || leaf.simulator || leaf.android || leaf.fileView)
                  && leaf.parentSplitPane && leaf._rootPane() === splitPaneRoot)
    }

    /// Swap two panes of this tab: leaves `a` and `b` trade places. Two panes
    /// of one split keep their own sizes, its divider moving to the other
    /// side; panes of different splits take each other's place and size, as
    /// every split keeps its ratio. Each pane's shell goes with what is its own: terminal,
    /// profile, name, unsaved-note mark, badge and focus. Returns false,
    /// changing nothing, unless they are two different panes of this split tab
    /// and no pane of it is being split. `edgesStay` (Move to): a pane's own
    /// edges (paneTopShare, paneHeightShare, paneLeftShare, paneWidthShare)
    /// stay with its place, and the pane moved there is drawn so; else they
    /// go with the pane, as its profile does.
    ///
    /// The leaves stay in their SplitViews and swap what they show. Moving a
    /// leaf to another SplitView would take it off the window on the way
    /// (Container.takeItem clears its parent), and a terminal's rendering chain
    /// does not survive that; its terminal is moved the way split() moves one.
    function swapLeaves(a, b, edgesStay) {
        if (a === b || !_isSplitLeafOfThisTab(a) || !_isSplitLeafOfThisTab(b) || _rearrangeBlocked())
            return false
        _settleSlides()
        _retractAll(false)
        var siblings = a.parentSplitPane === b.parentSplitPane
        var ratio = siblings ? a.parentSplitPane._splitRatio() : 0
        // What each pane shows, its terminal, its page or its simulated
        // screen, goes with it.
        var ta = a.terminal || a.browser || a.simulator || a.android || a.fileView
        var tb = b.terminal || b.browser || b.simulator || b.android || b.fileView
        var focusedContent = a.isFocused ? ta : (b.isFocused ? tb : null)
        var badgeA = a.paneBadgeCount, badgeB = b.paneBadgeCount
        var idleA = { pending: a._aaIdlePending(), badged: a._aaIdleBadged }
        var idleB = { pending: b._aaIdlePending(), badged: b._aaIdleBadged }
        a._aaCancelIdleBadge()
        b._aaCancelIdleBadge()
        // The badges go with their sessions. Neither terminal has an owner
        // while they move, so no pane publishes a flag for one: a clear on the
        // way would reach the daemon as that pane's attention going away.
        ta._owningPane = null
        tb._owningPane = null
        a.paneBadgeCount = badgeB
        b.paneBadgeCount = badgeA

        _moveTerminalInto(ta, b)
        _moveTerminalInto(tb, a)
        var wrapperA = a._terminalWrapper, wrapperB = b._terminalWrapper
        a._terminalWrapper = null
        b._terminalWrapper = null
        _destroyEmptyWrapper(wrapperA)
        _destroyEmptyWrapper(wrapperB)

        var swap = function(name) { var v = a[name]; a[name] = b[name]; b[name] = v }
        swap("paneProfileSettings")
        swap("paneName")
        swap("paneDim")
        swap("dashboardWindow")
        swap("_panelFrameSize")
        swap("_panelFrameRadius")
        if (edgesStay !== true) {
            swap("paneHeightShare")
            swap("paneTopShare")
            swap("paneWidthShare")
            swap("paneLeftShare")
        }
        swap("paneHeaderShown")
        swap("isMainPane")
        swap("orchestratorSetBy")
        swap("orchestratorRules")
        swap("paneNoteUnsaved")
        swap("isFocused")
        swap("paneKind")
        swap("terminal")
        swap("browser")
        swap("simulator")
        swap("android")
        swap("fileView")
        // No previous owner, so nothing is transferred; each pane publishes
        // the flag its terminal already had.
        _connectContentToPane(ta, b)
        _connectContentToPane(tb, a)
        b._aaIdleBadged = idleA.badged
        a._aaIdleBadged = idleB.badged
        if (idleA.pending) b._aaArmIdleBadge()
        if (idleB.pending) a._aaArmIdleBadge()
        if (siblings) a.parentSplitPane._applySwappedRatio(ratio)
        // Moving hid the focused terminal for a moment, which takes the
        // keyboard away; it gets it back where the person is looking.
        if (focusedContent && shouldHaveFocus) {
            if (focusedContent === a.terminal || focusedContent === b.terminal) focusedContent.activate()
            else focusedContent.forceActiveFocus()
        }
        paneLayoutChanged(true)
        return true
    }

    /// Swap Panes: `leaf` trades places with its sibling. A sibling that is a
    /// single pane is swapLeaves(); one that is itself split moves as a whole,
    /// keeping its own layout. Either way each side keeps its own size.
    function swapWithSibling(leaf) {
        if (!_isSplitLeafOfThisTab(leaf) || _rearrangeBlocked()) return false
        var p = leaf.parentSplitPane
        var sibling = (p.child1 === leaf) ? p.child2 : p.child1
        if (!sibling) return false
        if (sibling.isLeaf) return swapLeaves(leaf, sibling)
        var sv = p.splitView
        if (!sv || sv.count !== 2 || sv.itemAt(0) !== p.child1 || sv.itemAt(1) !== p.child2)
            return false
        _settleSlides()
        _retractAll(false)
        var ratio = p._splitRatio()
        // Reorders the two within their SplitView: nothing is reparented.
        sv.moveItem(1, 0)
        var first = p.child1
        p.child1 = p.child2
        p.child2 = first
        p._applySwappedRatio(ratio)
        paneLayoutChanged(true)
        return true
    }

    /// Rotate Split: `leaf`'s parent split turns from side by side to stacked,
    /// or back, keeping its ratio. No pane moves to another split.
    function rotateSplitOf(leaf) {
        if (!_isSplitLeafOfThisTab(leaf) || _rearrangeBlocked()) return false
        var p = leaf.parentSplitPane
        if (!p.splitView) return false
        _settleSlides()
        _retractAll(false)
        var ratio = p._splitRatio()
        var turned = (p.splitOrientation === Qt.Horizontal) ? Qt.Vertical : Qt.Horizontal
        p.splitView.orientation = turned
        p.splitOrientation = turned
        p._applySplitRatio(ratio)
        paneLayoutChanged(true)
        return true
    }

    /// The split whose divider sizeSplitOf(`leaf`, ..., `axis`) moves: with
    /// `axis` "width" the nearest split above `leaf` with its two sides side by
    /// side, with "height" the nearest with them one above the other, and with
    /// "" `leaf`'s own parent split. Null for a leaf of no split of this tab,
    /// when there is no such split, and for any other `axis`.
    function splitToSizeOf(leaf, axis) {
        if (!_isSplitLeafOfThisTab(leaf)) return null
        if (axis === "") return leaf.parentSplitPane
        var want = axis === "width" ? Qt.Horizontal : axis === "height" ? Qt.Vertical : -2
        for (var p = leaf.parentSplitPane; p; p = p.parentSplitPane)
            if (p.splitOrientation === want) return p
        return null
    }

    /// Move a divider for an AI tool: in the split splitToSizeOf(`leaf`,
    /// `axis`) finds, the side holding `leaf` gets `share` (0.05 to 0.95) of
    /// it, as if the person had dragged that divider: only the panes beside
    /// it change, and it stops where one of those it shrinks is down to
    /// _paneMinimumSize (_neighbourLimits). No pane moves and no focus
    /// changes. Returns the share that side has then: `share`, or what it
    /// got where the divider stopped short of it. -1, changing nothing, when
    /// there is no such split, `share` is out of range, or a pane of this
    /// tab is being split.
    function sizeSplitOf(leaf, share, axis) {
        if (typeof share !== "number" || !(share >= 0.05 && share <= 0.95) || _rearrangeBlocked()) return -1
        var p = splitToSizeOf(leaf, axis)
        if (!p || !p.splitView || !p.child1 || !p.child2) return -1
        var side = leaf
        while (side.parentSplitPane !== p) side = side.parentSplitPane
        // The first side's share, as asked, then as it is.
        var ratio = (side === p.child1) ? share : 1 - share
        _settleSlides()
        var horizontal = p.splitOrientation === Qt.Horizontal
        var whole = _sizeAlong(p, horizontal)
        if (whole > 0 && _sizeAlong(p.child1, horizontal) + _sizeAlong(p.child2, horizontal) > 0) {
            var limits = _neighbourLimits(p, horizontal)
            var to = Math.max(limits.least, Math.min(limits.most, whole * ratio))
            // Nowhere to go for a first side of nothing (a window that was
            // too small), the other with no room: it is there already (0).
            if (to > 0) {
                _placeDivider(p, horizontal, to)
                // A ratio held from a restore is re-applied on every resize:
                // it takes the new one.
                if (p._restoredRatio > 0) p._restoredRatio = to / whole
            }
            ratio = to / whole
        } else {
            // A split not laid out yet, in a tab never shown or just split in
            // the background (_placeHiddenPanes), has no panes' sizes to
            // keep: the ratio alone, which it holds until it has a size.
            if (p._restoredRatio > 0) p._restoredRatio = ratio
            p._applySplitRatio(ratio)
        }
        paneLayoutChanged(true)
        return (side === p.child1) ? ratio : 1 - ratio
    }

    /// The share of this branch that its first child has. A tab that was
    /// never shown has no size yet; its children's preferred sizes, set by the
    /// split or the restore that made them, hold the ratio then.
    function _splitRatio() {
        if (!child1 || !child2) return 0.5
        if (_restoredRatio > 0) return _restoredRatio
        var horizontal = splitOrientation === Qt.Horizontal
        var whole = horizontal ? width : height
        if (whole > 0) {
            var r = (horizontal ? child1.width : child1.height) / whole
            if (r > 0 && r < 1) return r
        }
        var p1 = horizontal ? child1.SplitView.preferredWidth : child1.SplitView.preferredHeight
        var p2 = horizontal ? child2.SplitView.preferredWidth : child2.SplitView.preferredHeight
        return (p1 > 0 && p2 > 0) ? p1 / (p1 + p2) : 0.5
    }

    /// After its two children traded places, size them to the share each had
    /// before: the first now has what was `ratio`'s other side. A ratio kept
    /// from a restore is kept for the swapped order.
    function _applySwappedRatio(ratio) {
        if (_restoredRatio > 0) _restoredRatio = 1 - ratio
        _applySplitRatio(1 - ratio)
    }

    /// Size this branch's children to `ratio` along its orientation, as
    /// restoreFromTree() does.
    function _applySplitRatio(ratio) {
        if (!child1 || !child2) return
        var r = (ratio > 0 && ratio < 1) ? ratio : 0.5
        var horizontal = splitOrientation === Qt.Horizontal
        var ref = horizontal ? width : height
        if (ref <= 0) ref = 1000
        if (horizontal) {
            child1.SplitView.preferredWidth = ref * r
            child2.SplitView.preferredWidth = ref * (1 - r)
        } else {
            child1.SplitView.preferredHeight = ref * r
            child2.SplitView.preferredHeight = ref * (1 - r)
        }
    }

    // The size of a split's handle (splitViewComponent).
    readonly property int _splitHandleSize: 4

    /// SplitView places only items that are visible, so the panes of a split
    /// in a tab that is not shown stayed 0x0, and their terminals had no size
    /// to give their sessions. While the tab is hidden, place them as SplitView
    /// will once it is shown: the first pane at its preferred size, the last
    /// filling the rest past the handle. Called on the root.
    function _placeHiddenPanes() {
        if (inBackgroundTab) _placeHiddenSplit(splitPaneRoot)
    }
    function _placeHiddenSplit(node) {
        if (!node || node.isLeaf || !node.splitView || !node.child1 || !node.child2) return
        var sv = node.splitView
        if (sv.visible) return      // shown: SplitView places them
        var horizontal = node.splitOrientation === Qt.Horizontal
        var total = horizontal ? sv.width : sv.height
        var room = Math.max(0, total - _splitHandleSize)
        var preferred = horizontal ? node.child1.SplitView.preferredWidth : node.child1.SplitView.preferredHeight
        var first = Math.min(room, preferred >= 0 ? preferred : room / 2)
        if (horizontal) {
            node.child1.width = first
            node.child2.width = room - first
            node.child1.height = sv.height
            node.child2.height = sv.height
        } else {
            node.child1.height = first
            node.child2.height = room - first
            node.child1.width = sv.width
            node.child2.width = sv.width
        }
        _placeHiddenSplit(node.child1)
        _placeHiddenSplit(node.child2)
    }

    // --- Dragging a divider ------------------------------------------------
    //
    // SplitView gives every change in a split's size to its last item, so
    // the divider of A | (B | C), dragged, took its room from C, past B.
    // While a divider is dragged, each split beside it gives the change to
    // its pane touching the divider instead (_holdNeighbourSide): only the
    // panes on either side of the divider change, every other pane keeps its
    // size, and it stops where one of the two is down to _paneMinimumSize.
    // A divider moved for an AI tool (sizeSplitOf) moves the same way.
    //
    // With Cmd held as it is pressed, the whole row (or column) the divider
    // is in changes instead, however its splits nest (_moveRunDivider): the
    // panes on each side of the divider grow or shrink together, each in
    // proportion to the size it had. In A | B | C with B twice as wide as C,
    // the first divider dragged gives A all of the change, and B twice what
    // it gives C; the second, C all of it, A and B in proportion. A pane of
    // the row split the other way changes as a whole, a row inside it in
    // proportion too. The dividers of other rows lined up with it, as a
    // grid's are, follow it, each row changing the same way. All of them
    // stop where the first can go no further: where a pane that shrinks is
    // down to _paneMinimumSize.
    //
    // A divider dragged near another one turned the same way, elsewhere in
    // the tab, goes exactly where that one is and stays there until the
    // pointer moves a little further (_snapDividerDrag): lined up, a later
    // drag with Cmd moves them together.
    //
    // On the tab's root pane, the drag in progress: null when none. A pane
    // it holds that was destroyed meanwhile does not read as null there,
    // only its properties as undefined: each is checked by its _alive.
    property var _dividerDrag: null

    // The size, along the divider's axis, below which moving a divider
    // shrinks no pane: it stays in sight. Only for moving a divider, never
    // set as SplitView's minimumWidth or minimumHeight: SplitView keeps an
    // item at its minimum even when its split is smaller, laying the items
    // out past the split's edge, as a window or tab too small for its panes
    // is. A pane made smaller than this otherwise, by a window, a split or a
    // restore, is not shrunk further by a divider, nor made larger by one.
    readonly property real _paneMinimumSize: 60

    // How near a dragged divider comes to another one before it goes exactly
    // where that one is (_snapDividerDrag); and how far the pointer must then
    // be from there before the divider follows it again: a little further,
    // so a pointer resting at the edge does not make it jump back and forth.
    readonly property real _dividerSnapDistance: 8
    readonly property real _dividerSnapRelease: 10

    function _sizeAlong(item, horizontal) {
        return horizontal ? item.width : item.height
    }
    function _setPreferredAlong(item, horizontal, size) {
        if (horizontal) item.SplitView.preferredWidth = size
        else item.SplitView.preferredHeight = size
    }
    function _setFillAlong(item, horizontal, fill) {
        if (horizontal) item.SplitView.fillWidth = fill
        else item.SplitView.fillHeight = fill
    }
    /// Where `item` starts in `root` along a split's axis: as laid out, not
    /// as a slide draws it (summed as _rectInRoot sums it).
    function _offsetAlong(item, root, horizontal) {
        var at = 0
        for (var p = item; p && p !== root; p = p.parent)
            at += horizontal ? p.x : p.y
        return at
    }
    /// Where the divider of `split` is in `root` along its axis, as laid
    /// out: its first child's far edge.
    function _dividerOffset(split, root, horizontal) {
        return _offsetAlong(split.child1, root, horizontal) + _sizeAlong(split.child1, horizontal)
    }
    /// Whether pane `a` is pane `b` or one inside it.
    function _isWithinPane(a, b) {
        for (var p = a; p; p = p.parentSplitPane)
            if (p === b) return true
        return false
    }

    /// `node` lies beside a divider being dragged, the divider at its right
    /// or bottom edge when `atEnd`, else at its left or top: let only its
    /// panes touching the divider take the change. A split side by side with
    /// the divider's gives it to its child next to the divider, the other
    /// held at the size it has; a split across it passes it to both
    /// children. Each first child made to fill, the change going to it, is
    /// added to `fills`, for _endDividerDrag to hand back to the last.
    function _holdNeighbourSide(node, horizontal, atEnd, fills) {
        if (!node || node.isLeaf || !node.child1 || !node.child2) return
        if ((node.splitOrientation === Qt.Horizontal) !== horizontal) {
            _holdNeighbourSide(node.child1, horizontal, atEnd, fills)
            _holdNeighbourSide(node.child2, horizontal, atEnd, fills)
            return
        }
        var near = atEnd ? node.child2 : node.child1
        var far = atEnd ? node.child1 : node.child2
        // An item not filling its split is laid out at its preferred size,
        // which it lacks when SplitView squeezed it into a split too small:
        // it is held at the size it has, so nothing moves as the fill does.
        _setPreferredAlong(far, horizontal, _sizeAlong(far, horizontal))
        // A ratio held from a restore would be put back on every resize,
        // changing both its sides.
        node._restoredRatio = 0
        if (near === node.child1) {
            _setFillAlong(near, horizontal, true)
            fills.push(near)
        }
        _holdNeighbourSide(near, horizontal, atEnd, fills)
    }

    /// Size `node`, beside a divider moved for an AI tool (sizeSplitOf) or
    /// let go (_placeDivider), to `size` along its axis as dragging the
    /// divider would: only its panes touching the divider change. The sizes
    /// are set at once, as preferred sizes, both children's: no drag holds a
    /// fill meanwhile (_holdNeighbourSide), and whichever of them fills gets
    /// what it has. Read from the panes kept as they are, which no divider
    /// moved, never from `node`'s: a split SplitView has not laid out again
    /// since its size changed still has its children at their old sizes.
    function _resizeNeighbourSide(node, horizontal, atEnd, size) {
        if (!node || node.isLeaf || !node.child1 || !node.child2) return
        if ((node.splitOrientation === Qt.Horizontal) !== horizontal) {
            _resizeNeighbourSide(node.child1, horizontal, atEnd, size)
            _resizeNeighbourSide(node.child2, horizontal, atEnd, size)
            return
        }
        var near = atEnd ? node.child2 : node.child1
        var far = atEnd ? node.child1 : node.child2
        var nearSize = size - _splitHandleSize - _sizeAlong(far, horizontal)
        _setPreferredAlong(far, horizontal, _sizeAlong(far, horizontal))
        _setPreferredAlong(near, horizontal, nearSize)
        node._restoredRatio = 0
        _resizeNeighbourSide(near, horizontal, atEnd, nearSize)
    }

    /// How far the panes of `node` that touch a divider at its end
    /// (`atEnd`) or its start can shrink, as _holdNeighbourSide lets them:
    /// each down to _paneMinimumSize. Only those panes shrink, so a split's
    /// other panes do not count, whatever room they have.
    function _neighbourRoom(node, horizontal, atEnd) {
        if (!node) return 0
        if (node.isLeaf || !node.child1 || !node.child2)
            return Math.max(0, _sizeAlong(node, horizontal) - _paneMinimumSize)
        if ((node.splitOrientation === Qt.Horizontal) !== horizontal)
            return Math.min(_neighbourRoom(node.child1, horizontal, atEnd),
                            _neighbourRoom(node.child2, horizontal, atEnd))
        return _neighbourRoom(atEnd ? node.child2 : node.child1, horizontal, atEnd)
    }

    /// How far the divider of `split` can be moved, as the size of its first
    /// child along the divider's axis: { least, most }, as far as the panes
    /// touching it on each side can shrink (_neighbourRoom). Never past where
    /// it is: a side with no room holds it there.
    function _neighbourLimits(split, horizontal) {
        var first = _sizeAlong(split.child1, horizontal)
        return { least: first - _neighbourRoom(split.child1, horizontal, true),
                 most: first + _neighbourRoom(split.child2, horizontal, false) }
    }

    /// The split heading the row (or column) `split`'s divider is in: the
    /// highest above it, or itself, reached through splits turned as it is.
    function _runRoot(split) {
        var r = split
        while (r.parentSplitPane && r.parentSplitPane.splitOrientation === split.splitOrientation)
            r = r.parentSplitPane
        return r
    }

    /// `pane` as a drag with Cmd held finds it as it is pressed, a node of a
    /// tree: `size`, its size along the divider's axis. A split turned as the
    /// divider is (`run`) is part of the row its children make up: `places`,
    /// the row's places under it, first to last, `pane` their sizes added up
    /// and `hand` its dividers'. Anything else is one place in a row, `pane`
    /// its size: a pane, or a split turned the other way, each of its
    /// children as long as it is. `to`: the size it is given (_spreadRun).
    function _runAtPress(pane, horizontal) {
        var size = _sizeAlong(pane, horizontal)
        var node = { item: pane, size: size, run: false, c1: null, c2: null,
                     places: null, pane: size, hand: 0, to: size }
        if (!pane.isLeaf && pane.child1 && pane.child2) {
            node.c1 = _runAtPress(pane.child1, horizontal)
            node.c2 = _runAtPress(pane.child2, horizontal)
            node.run = (pane.splitOrientation === Qt.Horizontal) === horizontal
        }
        if (node.run) {
            node.places = _runPlaces(node, [])
            node.pane = _placesSize(node.places)
            node.hand = node.c1.hand + node.c2.hand + _splitHandleSize
        }
        return node
    }

    /// Add to `out` the places of the row under `node` (_runAtPress), first
    /// to last, and return it.
    function _runPlaces(node, out) {
        if (node.run) {
            _runPlaces(node.c1, out)
            _runPlaces(node.c2, out)
        } else {
            out.push(node)
        }
        return out
    }

    /// The node of `node`'s tree (_runAtPress) for `item`, or null.
    function _findRun(node, item) {
        if (!node) return null
        if (node.item === item) return node
        return _findRun(node.c1, item) || _findRun(node.c2, item)
    }

    /// Whether every pane `node` (_runAtPress) holds is still there, as it
    /// was.
    function _runIntact(node) {
        if (!node.item._alive) return false
        return !node.c1 || (node.item.child1 === node.c1.item && node.item.child2 === node.c2.item
                            && _runIntact(node.c1) && _runIntact(node.c2))
    }

    function _placesSize(places) {
        var total = 0
        for (var i = 0; i < places.length; i++) total += places[i].pane
        return total
    }

    /// How far `places`, side by side in a row, `total` their sizes added
    /// up, can shrink together, each in proportion to its size
    /// (_spreadPlaces), before a pane among them is down to
    /// _paneMinimumSize: not at all when one already is.
    function _placesRoom(places, total) {
        var room = Infinity
        for (var i = 0; i < places.length; i++)
            if (places[i].pane > 0) room = Math.min(room, _runRoom(places[i]) * total / places[i].pane)
        return room < Infinity ? room : 0
    }
    /// The same for `node` (_runAtPress) alone.
    function _runRoom(node) {
        if (node.run) return _placesRoom(node.places, node.pane)
        if (node.c1) return Math.min(_runRoom(node.c1), _runRoom(node.c2))
        return Math.max(0, node.size - _paneMinimumSize)
    }

    /// Give `places`, side by side in a row, `total` their sizes added up,
    /// `size` between them, each the share it had of their sizes (all the
    /// same share when they had none), and the panes inside each their
    /// sizes in it (_spreadRun).
    function _spreadPlaces(places, total, size, horizontal) {
        for (var i = 0; i < places.length; i++)
            _spreadRun(places[i], total > 0 ? size * places[i].pane / total : size / places.length, horizontal)
    }
    /// Give `node` (_runAtPress) `size`: a row's places under it each in
    /// proportion, set on its splits (_sizeRun); a split turned the other
    /// way, all of it to each child.
    function _spreadRun(node, size, horizontal) {
        node.to = size
        if (node.run) {
            _spreadPlaces(node.places, node.pane, size - node.hand, horizontal)
            _sizeRun(node, horizontal)
        } else if (node.c1) {
            _spreadRun(node.c1, size, horizontal)
            _spreadRun(node.c2, size, horizontal)
        }
    }
    /// Set the sizes the places of the row under `node` (_runAtPress) were
    /// given on its splits, both children's as preferred sizes, as
    /// _placeDivider does: whichever child fills gets what it has. Returns
    /// `node`'s size.
    function _sizeRun(node, horizontal) {
        if (!node.run) return node.to
        node.to = _sizeRun(node.c1, horizontal) + _splitHandleSize + _sizeRun(node.c2, horizontal)
        // A ratio held from a restore would be put back as its size changes.
        node.item._restoredRatio = 0
        _setPreferredAlong(node.c1.item, horizontal, node.c1.to)
        _setPreferredAlong(node.c2.item, horizontal, node.c2.to)
        return node.to
    }

    /// Put the divider of a split a drag with Cmd held moves (`entry`, one
    /// of the drag's splits) at `at` in the root pane: the places of its row
    /// before it, and those after it, each grow or shrink in proportion to
    /// the size they had as it was pressed. False, changing nothing, when a
    /// pane of its row is gone or no longer where it was.
    function _placeRunDivider(entry, horizontal, at) {
        if (!_runIntact(entry.run)) return false
        _spreadPlaces(entry.before, entry.paneBefore, entry.paneBefore + at - entry.at, horizontal)
        _spreadPlaces(entry.after, entry.paneAfter, entry.paneAfter - (at - entry.at), horizontal)
        _sizeRun(entry.run, horizontal)
        return true
    }

    /// Add to `splits` the splits under `node` with dividers turned as
    /// `horizontal` says, at `at` in `root` to within a divider's width; but
    /// none inside or holding one already there, whose divider moves with it.
    function _collectAlignedSplits(node, root, horizontal, at, splits) {
        if (!node || node.isLeaf || !node.child1 || !node.child2 || !node.splitView) return
        if ((node.splitOrientation === Qt.Horizontal) === horizontal
                && Math.abs(_dividerOffset(node, root, horizontal) - at) <= _splitHandleSize) {
            var apart = true
            for (var i = 0; i < splits.length && apart; i++)
                apart = !_isWithinPane(node, splits[i]) && !_isWithinPane(splits[i], node)
            if (apart) splits.push(node)
        }
        _collectAlignedSplits(node.child1, root, horizontal, at, splits)
        _collectAlignedSplits(node.child2, root, horizontal, at, splits)
    }

    /// Add to `out` where in `root` the dividers under `node` turned as
    /// `horizontal` says are, but those of the splits in `moving` and none
    /// under a split in `rowHeads`: the rows a drag with Cmd held resizes,
    /// whose dividers all move with it.
    function _collectDividers(node, root, horizontal, moving, out, rowHeads) {
        if (!node || node.isLeaf || !node.child1 || !node.child2 || !node.splitView) return
        if (rowHeads.indexOf(node) >= 0) return
        if ((node.splitOrientation === Qt.Horizontal) === horizontal && moving.indexOf(node) < 0)
            out.push(_dividerOffset(node, root, horizontal))
        _collectDividers(node.child1, root, horizontal, moving, out, rowHeads)
        _collectDividers(node.child2, root, horizontal, moving, out, rowHeads)
    }

    /// Whether (`x`, `y`), in this pane, is on the divider of a split under
    /// `node`, where SplitView takes a press to drag it: its first child's
    /// far edge, a divider wide, across the whole split. Not under the pane
    /// an expansion draws over it, where the divider's handle takes no press
    /// (its containmentMask).
    function _isOnDivider(node, x, y) {
        if (!node || node.isLeaf || !node.child1 || !node.child2 || !node.splitView) return false
        var sv = node.splitView
        if (!sv.visible) return false
        var horizontal = node.splitOrientation === Qt.Horizontal
        var p = sv.mapFromItem(splitPaneRoot, x, y)
        var along = horizontal ? p.x : p.y, across = horizontal ? p.y : p.x
        var at = _sizeAlong(node.child1, horizontal)
        if (along >= at && along < at + _splitHandleSize
                && across >= 0 && across < (horizontal ? sv.height : sv.width))
            return !_underExpandedPane(splitPaneRoot, Qt.point(x, y))
        return _isOnDivider(node.child1, x, y) || _isOnDivider(node.child2, x, y)
    }

    /// This split's divider was pressed (its SplitView's resizing). With
    /// `byRow` (Cmd held), its whole row changes, and the rows of the
    /// dividers lined up with it.
    function _beginDividerDrag(byRow) {
        // Dragging the divider ends the hold of its restored ratio.
        _restoredRatio = 0
        var root = _rootPane()
        // One not ended, its split gone while it was dragged.
        root._endDividerDrag(true)
        if (!child1 || !child2) return
        var horizontal = splitOrientation === Qt.Horizontal
        // Where the divider is as it is pressed. Nothing below lays a split
        // out: SplitView does that at its next polish.
        var here = _dividerOffset(splitPaneRoot, root, horizontal)
        var splits = [splitPaneRoot]
        if (byRow) _collectAlignedSplits(root, root, horizontal, here, splits)
        // from: where the divider is as it is pressed; lo, hi: as far as it
        // goes; targets: where the dividers it snaps to are; snapped: the
        // one it is at, or null (_snapDividerDrag). All in the root pane.
        // With `byRow`, at: where the drag last put it (_moveRunDivider);
        // first: this split's first child as it was pressed (_runAtPress),
        // which SplitView sizes as the divider is dragged.
        var drag = { owner: splitPaneRoot, horizontal: horizontal, splits: [], fills: [], limited: child1,
                     from: here, lo: 0, hi: 0, targets: [], snapped: null, byRow: byRow, at: here,
                     first: null }
        var lo = -Infinity, hi = Infinity
        // The splits heading the rows taken.
        var rowHeads = []
        for (var i = 0; i < splits.length; i++) {
            var s = splits[i]
            var entry = { pane: s, start: _offsetAlong(s.child1, root, horizontal) }
            if (byRow) {
                // Two splits of one row, neither inside the other, have two
                // dividers between them, and are never lined up but in a
                // layout too small for its panes, which SplitView lays out
                // past its edge: then the one found later moves with the
                // row taken already.
                var head = _runRoot(s), apart = true
                for (var j = 0; j < rowHeads.length && apart; j++)
                    apart = !_isWithinPane(head, rowHeads[j]) && !_isWithinPane(rowHeads[j], head)
                if (!apart) continue
                rowHeads.push(head)
                // run: the row as it is pressed; before, after: its places
                // on each side of the divider, paneBefore and paneAfter
                // their sizes added up; at: where the divider is.
                entry.run = _runAtPress(head, horizontal)
                var places = entry.run.places
                var cut = places.indexOf(_runPlaces(_findRun(entry.run, s.child2), [])[0])
                entry.before = places.slice(0, cut)
                entry.after = places.slice(cut)
                entry.paneBefore = _placesSize(entry.before)
                entry.paneAfter = _placesSize(entry.after)
                entry.at = _dividerOffset(s, root, horizontal)
                entry.least = entry.at - _placesRoom(entry.before, entry.paneBefore)
                entry.most = entry.at + _placesRoom(entry.after, entry.paneAfter)
            } else {
                var limits = _neighbourLimits(s, horizontal)
                entry.least = entry.start + limits.least
                entry.most = entry.start + limits.most
                _holdNeighbourSide(s.child1, horizontal, true, drag.fills)
                _holdNeighbourSide(s.child2, horizontal, false, drag.fills)
            }
            drag.splits.push(entry)
            lo = Math.max(lo, entry.least)
            hi = Math.min(hi, entry.most)
        }
        if (byRow) drag.first = _findRun(drag.splits[0].run, child1)
        // This divider goes no further than where the first of the dividers
        // can go no further; never past where it is now: one lined up a
        // little to its side, without room toward it, lines up as far as it
        // can (_moveRunDivider). SplitView moves it with the pointer, keeping
        // its first child between that child's limits, set to stop it there.
        drag.lo = Math.min(lo, here)
        drag.hi = Math.max(hi, here)
        // With `byRow`, the drag puts this divider where the pointer is
        // itself (_snapDividerDrag), SplitView only holding it there: this
        // split moves as the panes before it in the row change size, and
        // SplitView would put the divider where the pointer was in the
        // split, not in the window (QQuickSplitViewPrivate::handleMove keeps
        // the point in the split's own coordinates), off the pointer by as
        // much as the split moved since the last move.
        if (byRow) _pinDividerDrag(drag, _sizeAlong(child1, horizontal))
        else _limitDividerDrag(drag, drag.lo, drag.hi)
        // The other dividers turned this way, but only those it can reach:
        // snapped to one, no pane is smaller than the limits keep it.
        var others = []
        _collectDividers(root, root, horizontal, splits, others, rowHeads)
        for (i = 0; i < others.length; i++)
            if (others[i] >= drag.lo && others[i] <= drag.hi) drag.targets.push(others[i])
        root._dividerDrag = drag
    }

    /// Set the limits of `item`, the first child of a split whose divider
    /// is dragged, along the divider's axis: `min` and `max`, or `undefined`
    /// for none, as no split's item has any.
    function _setDragLimits(item, horizontal, min, max) {
        if (horizontal) {
            item.SplitView.minimumWidth = min
            item.SplitView.maximumWidth = max
        } else {
            item.SplitView.minimumHeight = min
            item.SplitView.maximumHeight = max
        }
    }

    /// Keep the divider dragged in `drag` between `lo` and `hi`, in the root
    /// pane, as its first child's limits; `lo` and `hi` one place pin it.
    /// Made from where that child started in the root pane as the divider
    /// was pressed (its entry's `start`), which holds to the end: a drag
    /// without Cmd moves only panes inside its split, never the split. One
    /// with Cmd moves the split with its row, and pins the divider instead
    /// (_pinDividerDrag).
    function _limitDividerDrag(drag, lo, hi) {
        if (!drag.limited._alive) return
        var start = drag.splits[0].start
        _setDragLimits(drag.limited, drag.horizontal, lo - start, hi - start)
    }

    /// Hold the first child of the split dragged in `drag` at `size`, as
    /// its limits: a drag with Cmd held places the divider itself.
    function _pinDividerDrag(drag, size) {
        if (drag.limited._alive) _setDragLimits(drag.limited, drag.horizontal, size, size)
    }

    /// With Cmd held, put the divider dragged in `drag` at `at` in the root
    /// pane, and each lined up with it as near there as its own row lets
    /// it, every row changing in proportion (_placeRunDivider). False when
    /// the dragged divider's row is gone or no longer as it was.
    function _moveRunDivider(drag, at) {
        drag.at = at
        var placed = false
        for (var i = 0; i < drag.splits.length; i++) {
            var s = drag.splits[i]
            var done = _placeRunDivider(s, drag.horizontal, i === 0 ? at : Math.max(s.least, Math.min(s.most, at)))
            if (i === 0) placed = done
        }
        return placed
    }

    /// The pointer dragging this split's divider is `moved` from where it
    /// was pressed, along the divider's axis (told by the root pane's
    /// dividerPointer). Within _dividerSnapDistance of another divider (the
    /// drag's targets), the divider goes exactly where that one is, pinned
    /// there by its limits, until the pointer is further from it than
    /// _dividerSnapRelease; elsewhere it follows the pointer, as SplitView
    /// moves it. With Cmd held, it is put there, or where the pointer is
    /// within its limits, its row and those lined up with it changing
    /// (_moveRunDivider), and pinned there. Told after SplitView laid the
    /// split out for the move: a pin set or taken away and the sizes set
    /// take effect at the next layout, before the frame is drawn, or at the
    /// release (_endDividerDrag).
    function _snapDividerDrag(moved) {
        var drag = _rootPane()._dividerDrag
        if (!drag || drag.owner !== splitPaneRoot) return
        var at = drag.from + moved
        var to = null
        if (drag.snapped !== null && Math.abs(at - drag.snapped) <= _dividerSnapRelease) {
            to = drag.snapped
        } else {
            for (var i = 0; i < drag.targets.length; i++) {
                var t = drag.targets[i]
                if (Math.abs(at - t) <= _dividerSnapDistance
                        && (to === null || Math.abs(at - t) < Math.abs(at - to)))
                    to = t
            }
        }
        if (drag.byRow) {
            drag.snapped = to
            if (_moveRunDivider(drag, to !== null ? to : Math.max(drag.lo, Math.min(drag.hi, at))))
                _pinDividerDrag(drag, drag.first.to)
            return
        }
        if (to === drag.snapped) return
        drag.snapped = to
        if (to === null) _limitDividerDrag(drag, drag.lo, drag.hi)
        else _limitDividerDrag(drag, to, to)
    }

    /// Put the divider of split `node` `first` from the split's start, as a
    /// drag leaves it: only the panes touching the divider change. The split
    /// itself has the size it had: only dividers inside it moved.
    function _placeDivider(node, horizontal, first) {
        if (!node._alive || !node.child1 || !node.child2) return
        var second = _sizeAlong(node, horizontal) - _splitHandleSize - first
        _resizeNeighbourSide(node.child1, horizontal, true, first)
        _resizeNeighbourSide(node.child2, horizontal, false, second)
        _setPreferredAlong(node.child1, horizontal, first)
        _setPreferredAlong(node.child2, horizontal, second)
    }

    /// On the root: the divider was let go. Each split back to SplitView's
    /// own way, its last item filling; the divider where it was last laid
    /// out, or where it snapped to, its panes sized as the drag sized them
    /// (_placeDivider), or with Cmd held every row where the drag last put
    /// it (_moveRunDivider); and the divider's limits gone. Two sizes are
    /// read here: each fill's own, held as its preferred size until the
    /// divider's panes are sized (and kept when the drag is stale); and the
    /// dragged split's first child's, which SplitView laid out for the last
    /// move itself. Every other size is set from what the drag worked out:
    /// let go before SplitView laid out the last move everywhere (a split
    /// inside one the move resized, a row's other splits, or a pin, wait for
    /// the next frame), the panes still have the sizes from before, and the
    /// last items, filling again, would take it.
    ///
    /// With `stale`, the drag was not let go: its split went away, or the
    /// panes it found as it was pressed changed, before a release. SplitView
    /// says nothing then: its resizing ends only at a release it gets
    /// (QQuickSplitViewPrivate::handleRelease), and neither hiding nor
    /// destroying it ends it. The last items fill again and the limits go;
    /// nothing is put where the drag found it, which the panes no longer are.
    function _endDividerDrag(stale) {
        var drag = _dividerDrag
        if (!drag) return
        _dividerDrag = null
        var horizontal = drag.horizontal
        for (var i = 0; i < drag.fills.length; i++) {
            var item = drag.fills[i]
            if (!item._alive) continue
            _setPreferredAlong(item, horizontal, _sizeAlong(item, horizontal))
            _setFillAlong(item, horizontal, false)
        }
        var owner = drag.splits[0]
        if (stale !== true) {
            if (drag.byRow) {
                _moveRunDivider(drag, drag.at)
            } else if (owner.pane._alive && owner.pane.child1) {
                var at = drag.snapped !== null ? drag.snapped
                                               : owner.start + _sizeAlong(owner.pane.child1, horizontal)
                _placeDivider(owner.pane, horizontal, at - owner.start)
            }
        }
        if (drag.limited._alive) _setDragLimits(drag.limited, horizontal, undefined, undefined)
    }

    /// Move terminal `t` into leaf `leaf`, as _splitNow() moves the one it
    /// keeps: straight from wherever it is, never off the window.
    function _moveTerminalInto(t, leaf) {
        t.anchors.fill = undefined
        fileIO.reparentItem(t, leaf)
        t.anchors.fill = leaf
        t.visible = true
    }

    /// A wrapper (see _terminalWrapper) whose terminal has been moved out.
    function _destroyEmptyWrapper(wrapper) {
        if (!wrapper) return
        wrapper.terminal = null
        wrapper.browser = null
        wrapper.simulator = null
        wrapper.android = null
        wrapper.fileView = null
        wrapper.paneProfileSettings = null
        wrapper.visible = false
        wrapper.destroy()
    }

    /// Whether a "done, waiting" badge is pending on this leaf (_aaIdleTimer).
    function _aaIdlePending() {
        return _aaIdleTimer.running
    }

    // The pane's own frame Size and Radius (paneFrameSize, paneFrameRadius):
    // written into its leaf `node` of the split tree, those it has; and read
    // back from a saved leaf once the pane holds its page or device (which
    // setPaneFrame goes by), or once its terminal's profile is loaded (which
    // drops them). A field missing, as in a tree saved before there were
    // any, or outside a setting's 0 to 1, is none. A terminal's chat view's
    // apart (chatFrameSize, chatFrameRadius), whichever of the two it shows,
    // and its look (repliesLook, repliesEffects), read back once the terminal
    // is made (_restoreChatFrame), as the zooms of its texts are. With them,
    // the place of the Dashboard's window on it (dashboardWindow).
    function _saveOwnFrame(node) {
        if (dashboardWindow) node.dashboardWindow = dashboardWindow
        var panel = browser || simulator || android || fileView
        var size = panel ? _panelFrameSize : paneProfileSettings ? paneProfileSettings.paneFrameSize : -1
        var radius = panel ? _panelFrameRadius : paneProfileSettings ? paneProfileSettings.paneScreenRadius : -1
        if (size >= 0) node.paneFrameSize = size
        if (radius >= 0) node.paneFrameRadius = radius
        if (panel || !terminal) return
        if (terminal.chatFrameSize >= 0) node.chatFrameSize = terminal.chatFrameSize
        if (terminal.chatFrameRadius >= 0) node.chatFrameRadius = terminal.chatFrameRadius
        if (terminal.repliesLook !== "") node.repliesLook = terminal.repliesLook
        if (!terminal.repliesEffects) node.repliesEffects = false
        for (var zoom of _textZooms) if (terminal[zoom] !== 0) node[zoom] = terminal[zoom]
    }
    readonly property var _textZooms: ["repliesZoom", "repliesTerminalZoom", "sessionZoom"]
    function _validFrameSetting(v) { return typeof v === "number" && v >= 0 && v <= 1 }
    function _restoreOwnFrame(leafData) {
        var place = leafData.dashboardWindow
        dashboardWindow = place && Number.isFinite(place.x) && Number.isFinite(place.y)
                ? place.width > 0 && place.height > 0 ? { x: place.x, y: place.y, width: place.width, height: place.height }
                                                      : { x: place.x, y: place.y } : null
        setPaneFrame(_validFrameSetting(leafData.paneFrameSize) ? leafData.paneFrameSize : -1,
                     _validFrameSetting(leafData.paneFrameRadius) ? leafData.paneFrameRadius : -1)
    }
    function _restoreChatFrame(t, leafData) {
        t.chatFrameSize = _validFrameSetting(leafData.chatFrameSize) ? leafData.chatFrameSize : -1
        t.chatFrameRadius = _validFrameSetting(leafData.chatFrameRadius) ? leafData.chatFrameRadius : -1
        t.repliesLook = appSettings.repliesLooks.indexOf(leafData.repliesLook) >= 0 ? leafData.repliesLook : ""
        t.repliesEffects = leafData.repliesEffects !== false
        for (var zoom of _textZooms) t[zoom] = Number.isFinite(leafData[zoom]) ? Utils.clamp(leafData[zoom], -20, 20) : 0
    }

    // Capture the split tree structure for session persistence
    function captureSplitTree() {
        if (isLeaf && browser) {
            // A web page: its address and what is the pane's own; no session.
            // An AI tool's page also keeps whose it is and the viewport size
            // the tool fixed (_restoreBrowserLeaf).
            var page = {
                "type": "leaf",
                "kind": "browser",
                "url": browser.address,
                "isFocused": isFocused
            }
            if (browser.openedBy !== "") {
                page.openedBy = browser.openedBy
                page.openedOrder = browser.openedOrder
                if (browser.handedOver) page.handedOver = true
            }
            if (browser.fixedViewport.width > 0 && browser.fixedViewport.height > 0)
                page.viewport = { "width": browser.fixedViewport.width, "height": browser.fixedViewport.height }
            if (paneName !== "")
                page.paneName = paneName
            page.paneDim = paneDim
            _saveOwnFrame(page)
            _saveOwnEdges(page)
            page.paneHeaderShown = paneHeaderShown
            if (isMainPane)
                page.isMainPane = true
            return page
        }
        if (isLeaf && fileView) {
            // A file: where it is, and what is the pane's own; no session.
            // Its changes not saved are not kept: closing the pane, its tab
            // or its window, or quitting, asks about them first. A new file
            // never saved comes back new and empty.
            var doc = {
                "type": "leaf",
                "kind": "file",
                "path": fileView.path,
                "isFocused": isFocused
            }
            // Its explorer: shown or not, how wide, at which folder.
            if (fileView.explorerShown || fileView.explorerRoot !== "")
                doc.explorer = {
                    "shown": fileView.explorerShown,
                    "width": fileView.explorerWidth,
                    "root": fileView.explorerRoot
                }
            // An AI tool's pane also keeps whose it is, as a page does, and
            // where a symbolic link leads its path (_createFile).
            if (fileView.openedBy !== "") {
                doc.openedBy = fileView.openedBy
                doc.openedOrder = fileView.openedOrder
                if (fileView.handedOver) doc.handedOver = true
                if (fileView.linkedTo() !== "") doc.linkedTo = fileView.linkedTo()
            }
            if (paneName !== "")
                doc.paneName = paneName
            doc.paneDim = paneDim
            _saveOwnFrame(doc)
            _saveOwnEdges(doc)
            doc.paneHeaderShown = paneHeaderShown
            if (isMainPane)
                doc.isMainPane = true
            return doc
        }
        if (isLeaf && simulator) {
            // A simulated device: which one, by its identifier, with its name
            // for when it is gone, the appearance the pane gives it and how
            // its screen is zoomed, and what is the pane's own; no session.
            // An AI tool's pane also keeps whose it is (_restoreSimulatorLeaf).
            var device = {
                "type": "leaf",
                "kind": "simulator",
                "udid": simulator.udid,
                "deviceName": simulator.knownName,
                "deviceAppearance": simulator.deviceAppearance,
                "zoom": simulator.zoom,
                "isFocused": isFocused
            }
            if (simulator.openedBy !== "") {
                device.openedBy = simulator.openedBy
                device.openedOrder = simulator.openedOrder
                if (simulator.handedOver) device.handedOver = true
            }
            if (paneName !== "")
                device.paneName = paneName
            device.paneDim = paneDim
            _saveOwnFrame(device)
            _saveOwnEdges(device)
            device.paneHeaderShown = paneHeaderShown
            if (isMainPane)
                device.isMainPane = true
            return device
        }
        if (isLeaf && android) {
            // An Android emulator's screen: which AVD, by its name, the
            // appearance the pane gives it, and what is the pane's own; no
            // session. An AI tool's pane also keeps whose it is
            // (_restoreAndroidLeaf).
            var avdNode = {
                "type": "leaf",
                "kind": "android",
                "avd": android.avd,
                "deviceAppearance": android.deviceAppearance,
                "isFocused": isFocused
            }
            if (android.openedBy !== "") {
                avdNode.openedBy = android.openedBy
                avdNode.openedOrder = android.openedOrder
                if (android.handedOver) avdNode.handedOver = true
            }
            if (paneName !== "")
                avdNode.paneName = paneName
            avdNode.paneDim = paneDim
            _saveOwnFrame(avdNode)
            _saveOwnEdges(avdNode)
            avdNode.paneHeaderShown = paneHeaderShown
            if (isMainPane)
                avdNode.isMainPane = true
            return avdNode
        }
        if (isLeaf) {
            var node = {
                "type": "leaf",
                "sessionId": terminal ? terminal.getDaemonSessionId() : "",
                "isFocused": isFocused,
                // The badge belongs to the SESSION, not to the pane rectangle, so
                // it has to survive capture/restore -- detach-to-tab destroys the
                // pane and rebuilds it around the same daemon session.
                "badgeCount": paneBadgeCount
            }
            if (paneName !== "")
                node.paneName = paneName
            node.paneDim = paneDim
            _saveOwnFrame(node)
            _saveOwnEdges(node)
            node.paneHeaderShown = paneHeaderShown
            if (isMainPane)
                node.isMainPane = true
            if (orchestratorSetBy !== "")
                node.orchestratorSetBy = orchestratorSetBy
            if (orchestratorRules !== "")
                node.orchestratorRules = orchestratorRules
            // A note lineage that never got confirmed. The sessionId above is
            // the NEW id, which has no record of its own, so without this the
            // note would be stranded under an id nothing remembers.
            if (terminal) {
                var lineage = terminal.pendingNoteLineage()
                if (lineage && lineage !== "")
                    node.noteLineageFrom = lineage
            }
            // Persist the daemon-reported original creation time so a restore
            // after a daemon restart preserves true session age (ordering +
            // uptime) instead of resetting it to the restore moment.
            if (terminal) {
                var ca = terminal.getDaemonCreatedAt()
                if (ca > 0)
                    node.createdAt = ca
            }
            if (paneProfileSettings) {
                node.profileString = paneProfileSettings.composeProfileString()
                node.profileIndex = paneProfileSettings.currentProfileIndex
            }
            // Scrollback replay geometry: the emulator's screen size, which is the
            // size the scrollback is captured at. Not terminal.terminalSize -- that
            // only updates while the pane drives the session size (window active,
            // tab current), so a window never activated since launch saved 1x1 for
            // every tab. No size is saved rather than one that is not a size.
            if (terminal) {
                var lines = terminal.screenLines()
                var columns = terminal.screenColumns()
                if (lines > 1 && columns > 1) {
                    node.rows = lines
                    node.cols = columns
                }
            }
            return node
        }
        // A tab not shown has no size; _splitRatio() reads its children's preferred sizes then.
        var ratio = _splitRatio()
        return {
            "type": "branch",
            "orientation": splitOrientation,
            "splitRatio": ratio,
            "child1": child1 ? child1.captureSplitTree() : null,
            "child2": child2 ? child2.captureSplitTree() : null
        }
    }

    function hasMultipleLeaves() {
        return allLeaves().length > 1
    }

    function hasAnyActivity() {
        var leaves = allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            if (leaves[i].browser) return true   // a page open is worth keeping
            if (leaves[i].simulator) return true // so is a simulated device
            if (leaves[i].android) return true   // and an emulated one
            if (leaves[i].fileView) return true  // and a file
            var t = leaves[i].terminal
            if (!t) continue
            if (t.hasActiveProcess()) return true
            if (t.currentDir !== "" && t.currentDir !== homeDir) return true
        }
        return false
    }

    function totalBadgeCount() {
        var leaves = allLeaves()
        var total = 0
        for (var i = 0; i < leaves.length; i++)
            total += leaves[i].shownBadgeCount
        return total
    }

    // Auto-answer "done, waiting" quiescence gate (per leaf). Auto-answer
    // services permission prompts without the user, so a prompt's attention
    // marker appears and clears within ~1-2s as the tool resumes. The marker
    // still worth a badge is "finished, waiting for you" — it appears and the
    // pane then goes SILENT. So on an auto-answer pane the attention-title
    // handler defers the badge to this timer: it fires only if the marker
    // survives untouched for the full window (see onTitleChanged wiring).
    Timer {
        id: _aaIdleTimer
        interval: appSettings.autoAnswerIdleBadgeMs
        repeat: false
        onTriggered: {
            if (splitPaneRoot._aaIdleBadged) return
            var root = splitPaneRoot._rootPane()
            if (!splitPaneRoot._isSeen()) {
                splitPaneRoot._aaIdleBadged = true
                splitPaneRoot.paneBadgeCount++
                root.badgeCountChanged()
            }
        }
    }

    // (Re)arm the quiescence window on every attention-title change while the
    // episode hasn't badged yet: a fresh marker arms it, a marker whose text
    // keeps changing (tool redrawing) restarts it so it can't fire mid-work.
    function _aaArmIdleBadge() {
        if (_aaIdleBadged) return
        _aaIdleTimer.restart()
    }
    // Terminal output while the window is pending means the pane isn't quiet
    // yet — restart it. Wired to activityDetected; see the report note that
    // that signal is currently inert (activity monitoring is disabled), so the
    // attention-title path above carries the gate on its own today.
    function _aaResetIdleIfPending() {
        if (_aaIdleTimer.running) _aaIdleTimer.restart()
    }
    // Cancel a pending done-waiting badge and let the next marker start a fresh
    // episode. Called both when the marker clears (prompt serviced / tool
    // resumed) and when the user looks at the pane (focus/select/activate).
    function _aaCancelIdleBadge() {
        _aaIdleTimer.stop()
        _aaIdleBadged = false
    }

    /// The person looks at this leaf: its badge goes, and one about to be
    /// raised for auto-answer's "done, waiting" with it.
    function markSeen() {
        _aaCancelIdleBadge()
        if (paneBadgeCount === 0) return
        paneBadgeCount = 0
        _rootPane().badgeCountChanged()
    }

    // A tab shows the indicator when ANY of its panes carries a note.
    function anyLeafHasNote() {
        return leavesWithNotes().length > 0
    }

    /// Every session id under this pane that carries a note. A close counts them
    /// to say how many notes it is about to delete.
    function leavesWithNotes() {
        var out = []
        var leaves = allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            var t = leaves[i].terminal
            if (t && t.hasNote()) out.push(t.getDaemonSessionId())
        }
        return out
    }

    /// Delete the note of every leaf under this pane. Called when the panes are
    /// going away for good.
    function deleteLeafNotes() {
        var leaves = allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            var t = leaves[i].terminal
            if (t && t.hasNote()) t.deleteNote(false)
        }
    }

    /// Whether this leaf's output is on someone's screen right now: it is the
    /// focused pane of the Mac's active tab, the Dashboard's window has the
    /// keyboard and shows it (DashboardPanel), or a remote client attached to
    /// its session has its app in the foreground. A badge is for output nobody
    /// is looking at, so none is raised for a leaf that is seen.
    function _isSeen() {
        var root = _rootPane()
        if (root.shouldHaveFocus && isFocused) return true
        if (appRoot.dashboardPanel && appRoot.dashboardPanel.leafInUse === splitPaneRoot) return true
        return !!(terminal && terminal.remoteWatching)
    }

    function hasRemoteControlled() {
        var leaves = allLeaves()
        for (var i = 0; i < leaves.length; i++)
            if (leaves[i].terminal && leaves[i].terminal.remoteOwnsSize)
                return true
        return false
    }

    // Signal connections use closures that capture `pane`. When a terminal is
    // promoted via removeChild, it gets reconnected to a new pane, but the old
    // anonymous connections can't be disconnected. A plain JS token object acts
    // as a gate: when reconnecting, the old token is invalidated so old handlers
    // bail out immediately without touching the (possibly destroyed) old pane.
    function _connectTerminalToPane(t, pane) {
        // M6: badge ownership follows the TERMINAL, because the badge describes
        // the SESSION, not the rectangle it happens to be drawn in.
        //
        // split() moves an existing terminal into a freshly created child whose
        // paneBadgeCount starts at 0, and survivor promotion rebinds a terminal
        // to the parent, which kept ITS own count. Without a transfer the
        // KSession flag (owned by the terminal) and the badge (owned by the pane)
        // desynchronise permanently: an unread badge is silently dropped, or one
        // terminal's badge is handed to a different session.
        //
        // ORDER MATTERS. Claim ownership BEFORE touching either count, so the old
        // pane's onPaneBadgeCountChanged hook sees it no longer owns this
        // terminal and bails out instead of publishing a spurious "clear" for a
        // session whose badge merely moved.
        var prevPane = t._owningPane
        t._owningPane = pane
        if (prevPane && prevPane !== pane) {
            // INSTALL the source session's count exactly, including zero. The
            // earlier "only copy into an empty destination" rule preserved an
            // unrelated destination count, which let a promoted survivor inherit
            // a badge belonging to a different session.
            pane.paneBadgeCount = prevPane.paneBadgeCount
            prevPane.paneBadgeCount = 0
            // M6b: a pending done-waiting timer on the old pane would otherwise
            // fire later and re-badge a pane that no longer owns this session.
            if (prevPane._aaCancelIdleBadge) prevPane._aaCancelIdleBadge()
        }
        // Re-assert the flag from the owning leaf, so the wire matches the badge
        // after any rebind.
        if (pane._publishAttention) pane._publishAttention()

        var token = { valid: true }
        if (t._connectionToken) t._connectionToken.valid = false
        t._connectionToken = token

        t.onTitleChanged.connect(function() {
            if (!token.valid) return
            var root = pane._rootPane()

            // CLI tools like Claude (✳) and Gemini (✋) prefix the terminal
            // title with a distinctive Unicode character when they need
            // attention. Treat this as a notification for badges/dock icon.
            // Auto-answer OFF: badge immediately, exactly as without the
            // feature. Auto-answer ON: defer to the per-pane quiescence timer —
            // a serviced prompt clears the marker fast (below), while the
            // "done, waiting" state keeps it and goes silent, so only the
            // latter should badge. Read t.autoAnswerEffective per event so a
            // mid-session toggle (local or remote) takes effect on the next
            // title change; bell/activity badges are unaffected.
            var raw = t.title || ""
            var isAttention = raw.length > 0 &&
                              appSettings.attentionChars.indexOf(raw.charAt(0)) !== -1
            if (isAttention) {
                if (!pane._isSeen()) {
                    if (t.autoAnswerEffective) {
                        pane._aaArmIdleBadge()
                    } else {
                        // No auto-answer: the marker is the user's cue — badge
                        // now, dropping any window left pending from before AA
                        // was toggled off (avoids a later duplicate badge).
                        pane._aaCancelIdleBadge()
                        pane.paneBadgeCount++
                        root.badgeCountChanged()
                    }
                }
            } else {
                // Marker gone (prompt serviced / tool resumed, or AA toggled
                // mid-pending): unconditionally cancel any pending badge so it
                // can't fire for a cleared marker.
                pane._aaCancelIdleBadge()
            }

            var leaf = root.mainLeaf()
            if (leaf && leaf.terminal === t)
                root.focusedTitleChanged(raw)
        })
        t.onCurrentDirChanged.connect(function() {
            if (!token.valid) return
            var root = pane._rootPane()
            var leaf = root.mainLeaf()
            if (leaf && leaf.terminal === t)
                root.focusedCurrentDirChanged(t.currentDir || "")
        })
        t.foregroundProcessChanged.connect(function() {
            if (!token.valid) return
            var root = pane._rootPane()
            var leaf = root.mainLeaf()
            if (leaf && leaf.terminal === t)
                root.focusedForegroundProcessChanged(
                    t.foregroundProcessName || "", t.foregroundProcessLabel || "")
        })
        t.onTerminalSizeChanged.connect(function() {
            if (!token.valid) return
            var root = pane._rootPane()
            var leaf = root.focusedLeaf()
            if (leaf && leaf.terminal === t)
                root.focusedTerminalSizeChanged(t.terminalSize)
        })
        t.onRemoteOwnsSizeChanged.connect(function() {
            if (!token.valid) return
            // Despite the name, remoteOwnsSize means "a remote client is
            // attached" (see PersistentPty.cpp, handleSessionControlStatus).
            pane._rootPane().remoteControlChanged()
        })
        t.onRemoteWatchingChanged.connect(function() {
            if (!token.valid) return
            // Someone started WATCHING this pane's session on another device: a
            // remote client attached with its app in the foreground, or brought
            // its app back while attached. What was unread on the Mac is being
            // read there, so clear it exactly as a local focus would, including a
            // pending auto-answer "done, waiting" badge -- otherwise that timer
            // fires seconds later and re-badges a pane the user is watching.
            //
            // Never on the way out (detach, or the app going to the background):
            // that would swallow a badge the user never saw. While watched, new
            // badges are not raised at all -- see _isSeen(). Attached alone does
            // not count: a remote client can stay attached for a while after its
            // app is backgrounded, and nobody is looking then.
            if (t.remoteWatching) pane.markSeen()
        })
        t.noteStateChanged.connect(function() {
            if (!token.valid) return
            pane._rootPane().noteStateChanged()
        })
        t.noteRejected.connect(function(requestId, status, windowScope, currentText, sessionId) {
            if (!token.valid) return
            pane._rootPane().noteRejected(requestId, status, windowScope, currentText, sessionId)
        })
        t.noteAccepted.connect(function(requestId, windowScope, sessionId) {
            if (!token.valid) return
            pane._rootPane().noteAccepted(requestId, windowScope, sessionId)
        })
        t.noteWritesAbandoned.connect(function(requestIds) {
            if (!token.valid) return
            pane._rootPane().noteWritesAbandoned(requestIds)
        })
        t.autoAnswerPolicyPushed.connect(function(enabled) {
            if (!token.valid) return
            // Forward to the root pane regardless of which leaf is focused —
            // the daemon push targets THIS specific pane's session. The pane's
            // own autoAnswerEffective + detector are already updated upstream;
            // the root handler only reflects it into the tab's tri-state.
            pane._rootPane().autoAnswerPolicyPushed(enabled)
        })
        t.sessionFinished.connect(function() {
            if (!token.valid) return
            pane._handleSessionFinished(pane)
        })
        t.sessionReplaced.connect(function() {
            if (!token.valid) return
            // M7: the shell was replaced IN PLACE by a new daemon session while
            // this pane survived. Reset both ownership layers -- KSession already
            // cleared its own flag before emitting, and the pending done-waiting
            // timer must not fire a badge for a session that no longer exists.
            pane.markSeen()
        })
        t.attentionAcknowledged.connect(function() {
            if (!token.valid) return
            // The AI tool that owns this pane's tab read it and acknowledged its
            // attention: clear exactly as focusing the pane does (focusPane's
            // acknowledge), including a pending done-waiting badge. KSession
            // asks only when no question is on the screen.
            pane.markSeen()
        })
        t.activated.connect(function() {
            if (!token.valid) return
            pane._rootPane().focusPane(pane)
        })
        t.bellRequested.connect(function() {
            if (!token.valid) return
            var root = pane._rootPane()
            if (!pane._isSeen()) {
                pane.paneBadgeCount++
                root.badgeCountChanged()
            }
        })
        t.activityDetected.connect(function() {
            if (!token.valid) return
            var root = pane._rootPane()
            // Output while an auto-answer idle window is pending means the pane
            // isn't quiet yet — restart it so the done-waiting badge holds off.
            pane._aaResetIdleIfPending()
            if (!pane._isSeen()) {
                if (pane.paneBadgeCount === 0) {
                    pane.paneBadgeCount = 1
                    root.badgeCountChanged()
                }
            }
        })
        t.openInSplitRequested.connect(function(termProps) {
            if (!token.valid) return
            var orientation = termProps.splitOrientation !== undefined ? termProps.splitOrientation : Qt.Horizontal
            delete termProps.splitOrientation
            pane.split(orientation, termProps)
        })
        t.webLinkRequested.connect(function(url) {
            if (!token.valid) return
            appRoot.openBesideDashboardPanel(t, pane._openWebLink(url))
        })
        t.fileOpenRequested.connect(function(path, line) {
            if (!token.valid) return
            appRoot.openBesideDashboardPanel(t, pane._openFileBeside(path, line))
        })

        // SAMPLE the note state once, now that we are listening for changes to
        // it. Connecting a signal says nothing about the value it already has,
        // and on a restore the value has ALREADY arrived by this point:
        // _restoreLeaf() creates the terminal first, and that constructor runs
        // startSession(), whose attach spins a nested event loop (PersistentPty)
        // in which the daemon's note reply is delivered. So noteChanged fires
        // before this function has connected anything, and without this the tab
        // keeps a restored note with no indicator until the next edit.
        //
        // Deferred: during restore the pane is not yet parented into the tab, so
        // _rootPane() would climb to the wrong place if called inline.
        Qt.callLater(function() {
            if (!token.valid) return
            var root = pane._rootPane()
            if (root) root.noteStateChanged()
        })
    }

    /// Wire page `b` to `pane`, the leaf showing it, as _connectTerminalToPane
    /// wires a terminal: through a token, so the handlers of the pane it was
    /// in before do nothing once it has moved.
    function _connectBrowserToPane(b, pane) {
        b._owningPane = pane
        var token = { valid: true }
        if (b._connectionToken) b._connectionToken.valid = false
        b._connectionToken = token
        // A click in the page gave it the keyboard: its item takes the focus
        // from the address field or a terminal, and its pane the tab's, but
        // for a page shown in the Dashboard's window.
        b.pageFocused.connect(function() {
            if (!token.valid) return
            b.forceActiveFocus()
            if (!pane.isFocused && !b.place.host) pane._rootPane().focusPane(pane)
        })
        b.titleChanged.connect(function() {
            if (!token.valid) return
            var root = pane._rootPane()
            var leaf = root.mainLeaf()
            if (leaf && leaf.browser === b)
                root.focusedTitleChanged(b.title || "")
        })
    }

    /// Wire simulated screen `d` to `pane`, the leaf showing it, as a page is
    /// (_connectBrowserToPane).
    function _connectSimulatorToPane(d, pane) {
        d._owningPane = pane
        var token = { valid: true }
        if (d._connectionToken) d._connectionToken.valid = false
        d._connectionToken = token
        // A press on the screen focuses its pane, but for one shown in the
        // Dashboard's window.
        d.pressed.connect(function() {
            if (!token.valid) return
            if (!pane.isFocused && !d.place.host) pane._rootPane().focusPane(pane)
            else d.forceActiveFocus()
        })
        d.shownNameChanged.connect(function() {
            if (!token.valid) return
            var root = pane._rootPane()
            var leaf = root.mainLeaf()
            if (leaf && leaf.simulator === d)
                root.focusedTitleChanged(d.shownName)
        })
    }

    /// Wire emulated screen `d` to `pane`, the leaf showing it, as a
    /// simulated one is (_connectSimulatorToPane).
    function _connectAndroidToPane(d, pane) {
        d._owningPane = pane
        var token = { valid: true }
        if (d._connectionToken) d._connectionToken.valid = false
        d._connectionToken = token
        // A press on the screen focuses its pane, but for one shown in the
        // Dashboard's window.
        d.pressed.connect(function() {
            if (!token.valid) return
            if (!pane.isFocused && !d.place.host) pane._rootPane().focusPane(pane)
            else d.forceActiveFocus()
        })
        d.shownNameChanged.connect(function() {
            if (!token.valid) return
            var root = pane._rootPane()
            var leaf = root.mainLeaf()
            if (leaf && leaf.android === d)
                root.focusedTitleChanged(d.shownName)
        })
    }

    /// Wire file view `f` to `pane`, the leaf showing it, as a page is
    /// (_connectBrowserToPane).
    function _connectFileToPane(f, pane) {
        f._owningPane = pane
        var token = { valid: true }
        if (f._connectionToken) f._connectionToken.valid = false
        f._connectionToken = token
        // A click in the view gave it the keyboard: its item takes the focus,
        // and its pane the tab's, but for a view shown in the Dashboard's
        // window.
        f.pageFocused.connect(function() {
            if (!token.valid) return
            f.forceActiveFocus()
            if (!pane.isFocused && !f.place.host) pane._rootPane().focusPane(pane)
        })
        // Saved As another file, or another opened in it: the tab's title
        // follows, should it be its main pane.
        f.pathChanged.connect(function() {
            if (!token.valid) return
            var root = pane._rootPane()
            var leaf = root.mainLeaf()
            if (leaf && leaf.fileView === f)
                root.focusedTitleChanged(f.title)
        })
        // Files dropped on it after the first, which it opens itself: each
        // as a file opened from outside is (main.qml openFileFromOutside).
        f.filesDropped.connect(function(paths) {
            if (!token.valid) return
            for (var i = 0; i < paths.length; i++)
                appRoot.openFileFromOutside(paths[i])
        })
        // A file its explorer opens beside it (Command- or Option-click, Open
        // in New Pane): in a file pane next to it, or the one with it open.
        f.openBeside.connect(function(path) {
            if (!token.valid) return
            pane._openFileBeside(path, 0)
        })
    }

    /// Wire `content`, what leaf `pane` shows now (its terminal, page,
    /// simulated or emulated screen or file), to it.
    function _connectContentToPane(content, pane) {
        if (pane.terminal === content) _connectTerminalToPane(content, pane)
        else if (pane.browser === content) _connectBrowserToPane(content, pane)
        else if (pane.fileView === content) _connectFileToPane(content, pane)
        else if (pane.android === content) _connectAndroidToPane(content, pane)
        else _connectSimulatorToPane(content, pane)
    }

    // When a shell exits: close the pane (or the whole tab if it's the last one)
    function _handleSessionFinished(pane) {
        // A window closing for good destroys its sessions after it has left
        // the app's windows (appRoot.closeWindow): a shell that finishes then
        // closes nothing, and must not prompt or be kept after the window.
        if (appRoot.windows.indexOf(terminalWindow) === -1) return
        // A pane being closed, or one in a part of the tab being closed,
        // ends its shells as it goes (removeChild, destroyAllSessions), and a
        // shell with no daemon ends there and then, inside that close. Closed
        // again from in it, the sibling would be put in its parent's place
        // twice, the second time from the wrapper the first had emptied: the
        // pane that stays would show nothing, and the closed one be kept twice
        // for Reopen Closed Tab.
        for (var p = pane; p; p = p.parentSplitPane) if (!p._alive) return
        var root = _rootPane()
        if (pane === root && pane.isLeaf) {
            root.tabCloseRequested()
            return
        }
        if (pane.parentSplitPane) {
            // Kept for Reopen Closed Tab, as a tab whose shell exits is
            // (closeTab), before removeChild takes the pane away.
            terminalTabs.rememberExitedPane(pane)
            pane.parentSplitPane.removeChild(pane)
        }
    }

    // Where the pane is drawn: the pane itself, or, while it is drawn past its
    // place (_expandDrawn: expanded, or on its way there or back), the part
    // of the tab it covers. Its header, frame, dim overlay and focus border
    // fill it.
    Item {
        id: paneArea
        x: -splitPaneRoot._expandLeft
        y: -splitPaneRoot._expandUp
        width: splitPaneRoot.width + splitPaneRoot._expandLeft + splitPaneRoot._expandRight
        height: splitPaneRoot.height + splitPaneRoot._expandUp + splitPaneRoot._expandDown
    }

    // The header of a pane in a split tab: the pane's name or automatic title,
    // then, on the right, the repository its folder is in (where it is hosted,
    // its name and its branch, with the remote's url as the tooltip), a
    // sparkles glyph while the pane is handed over to an AI
    // tool, binoculars while a remote client is attached to a pane left
    // unlocked (appSettings.lockRemotePanes off), a red dot while it asks
    // for attention, a note glyph, its sheet blank while there is no note,
    // the expand glyphs of a terminal, browser, simulator or Android pane (wide, tall and whole,
    // each shown where it applies: toggleExpanded), and a close glyph. It is drawn
    // as part of the pane's frame, in the color of
    // the frame's top edge, with the title in the profile's pane header title
    // color, or without one in the screen's text color, dimmed while another
    // pane has the focus. Clicking focuses the pane,
    // double-clicking renames it, the note glyph opens its note as the tab
    // strip's does (paneNoteOwn: the pane's own, or its tab's), an expand glyph expands the pane or puts it
    // back (wide's and tall's one pane at a time with Option or Command
    // held), the binoculars disconnect the device from the pane, and the
    // close glyph closes the pane.
    Rectangle {
        id: paneHeader
        readonly property QtObject ps: splitPaneRoot.effectiveProfile
        // Null-safe: while a window closes, its profile can go before its panes.
        readonly property color fg: ps ? ps.fontColor : "white"
        readonly property color frameColor: ps ? ps.frameTopColor : "black"
        // Dark or light as the frame is. A browser's toolbar, drawn in a
        // browser's own greys, as Settings > Web > Toolbar says: Dark, Light,
        // or Automatic, as macOS's appearance is. A simulator pane's header
        // is drawn as a browser's toolbar, as Settings > Simulator > Pane says,
        // and so is an Android pane's.
        // A file pane's, as a browser's toolbar, dark or light as the
        // file's background is (fileComponent).
        readonly property bool _toolbar: !!splitPaneRoot.browser || !!splitPaneRoot.simulator || !!splitPaneRoot.android
                                         || !!splitPaneRoot.fileView
        readonly property bool darkBackground: splitPaneRoot.simulator || splitPaneRoot.android ? appRoot.simulatorPaneDark
                                             : splitPaneRoot.browser ? appRoot.browserDark
                                             : splitPaneRoot.fileView ? Utils.isDark(splitPaneRoot.fileView.backgroundColor)
                                             : Utils.isDark(frameColor)
        readonly property color barColor: _toolbar ? (darkBackground ? "#39393b" : "#ffffff") : frameColor
        // The screen's text color, unless the frame is too close to it to
        // read: then plain white or near black. A browser's, its own.
        readonly property color textColor: _toolbar
            ? (darkBackground ? "#e8e8ea" : "#1c1c1e")
            : darkBackground
            ? (Utils.luma(fg) >= 0.45 ? fg : "white")
            : "#1c1c1e"
        // The title: the profile's pane header title color as chosen, or,
        // while it has none (empty), the text color above.
        readonly property color titleColor: ps && ps.paneHeaderTitleColor ? ps.paneHeaderTitleColor : textColor
        // The expand glyph that is on: in the system's blue, as the title
        // bar's and the toolbar's lit buttons are, unless the frame's color
        // is too near that blue to read it on; then in the text color. As
        // hex digits, for the symbol's address.
        readonly property color _litBlue: darkBackground ? "#0a84ff" : "#007aff"
        readonly property string litTint: {
            var b = barColor, t = _litBlue
            var near = Math.abs(t.r - b.r) + Math.abs(t.g - b.g) + Math.abs(t.b - b.b) < 0.6
            return (near ? textColor : t).toString().substring(1)
        }
        anchors.left: paneArea.left
        anchors.right: paneArea.right
        anchors.top: paneArea.top
        height: splitPaneRoot._paneHeaderOnFrame ? splitPaneRoot._frameTopBorder
                                                 : splitPaneRoot._paneHeaderBarHeight
        // A hidden header fades in over the top of the pane while the pointer
        // is over the pane. A browser or simulator pane's is never hidden, nor
        // an expanded pane's (paneHeaderHeight).
        opacity: splitPaneRoot.paneHeaderShown || _toolbar || splitPaneRoot._expandDrawn
                 || paneHover.hovered ? 1 : 0
        Behavior on opacity {
            enabled: !splitPaneRoot.paneHeaderShown
            NumberAnimation { duration: 120 }
        }
        visible: splitPaneRoot.paneHeaderVisible && opacity > 0
        // Above a promoted survivor's wrapper, below the dim overlay and the
        // focus border, which cover the header as they cover the terminal.
        z: 99
        // On the frame, the frame itself shows through.
        color: splitPaneRoot._paneHeaderOnFrame ? "transparent" : barColor

        // A browser pane shows no title: its address field takes the room. A
        // simulator pane's is its device menu (simulatorDeviceButton), an
        // Android pane's its AVD menu (androidDeviceButton), a file pane's
        // its file's name (fileTitle).
        Text {
            id: paneHeaderLabel
            visible: !splitPaneRoot.browser && !splitPaneRoot.simulator && !splitPaneRoot.android
                     && !splitPaneRoot.fileView
            anchors.left: paneHeaderOrchestrator.visible ? paneHeaderOrchestrator.right : parent.left
            anchors.right: paneHeaderRepo.visible ? paneHeaderRepo.left : paneHeaderGlyphs.left
            anchors.leftMargin: paneHeaderOrchestrator.visible ? 7 : splitPaneRoot._paneHeaderTitleInset
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: splitPaneRoot.paneHeaderTitle
            elide: Text.ElideRight
            font.family: "Menlo"
            font.pixelSize: 11
            color: paneHeader.titleColor
            opacity: splitPaneRoot.isFocused || paneHeaderMouse.containsMouse ? 1.0 : 0.6
        }

        // The tab's Orchestrator, before its title.
        Rectangle {
            id: paneHeaderOrchestrator
            objectName: "paneHeaderOrchestrator"
            visible: splitPaneRoot.orchestratorSetBy !== ""
            anchors.left: parent.left
            anchors.leftMargin: splitPaneRoot._paneHeaderTitleInset
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(paneHeaderOrchestratorText.implicitWidth + 12, Math.floor(paneHeader.width * 0.4))
            height: Math.min(15, paneHeader.height)
            radius: height / 2
            color: Qt.alpha(border.color, 0.2)
            border.width: 1
            border.color: "#" + paneHeader.litTint
            Accessible.role: Accessible.StaticText
            Accessible.name: paneHeaderOrchestratorText.text
            Text {
                id: paneHeaderOrchestratorText
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - 12)
                textFormat: Text.PlainText
                text: qsTr("Orchestrator")
                elide: Text.ElideRight
                font.pixelSize: 10
                font.weight: Font.Medium
                color: paneHeader.textColor
            }
        }

        // The repository: its host's mark, then "owner/name • branch", a *
        // after the branch while it has changes not committed. At most 2/5
        // of the header, the text cut short at its end.
        Item {
            id: paneHeaderRepo
            readonly property QtObject t: splitPaneRoot.terminal
            readonly property string branch: t && t.gitBranch ? t.gitBranch + (t.gitDirty ? "*" : "") : ""
            readonly property string url: branch !== "" ? t.gitRemoteUrl : ""
            readonly property string repoName: Utils.gitRepoName(url)
            visible: branch !== ""
            anchors.right: paneHeaderGlyphs.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(paneHeaderRepoIcon.width + 4 + paneHeaderRepoText.implicitWidth,
                            Math.floor(paneHeader.width * 0.4))
            height: paneHeaderRepoText.implicitHeight
            opacity: paneHeaderLabel.opacity * 0.85

            GitHostIcon {
                id: paneHeaderRepoIcon
                host: paneHeaderRepo.t ? (paneHeaderRepo.t.gitHost || "git") : "git"
                width: 10
                anchors.verticalCenter: parent.verticalCenter
                color: paneHeader.titleColor
                scale: paneHeaderMouse.overRepo ? Utils.headerGlyphHoverScale : 1
                Behavior on scale { HoverGrowth {} }
            }
            Text {
                id: paneHeaderRepoText
                x: paneHeaderRepoIcon.width + 4
                width: parent.width - x
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: (paneHeaderRepo.repoName !== "" ? paneHeaderRepo.repoName + " \u2022 " : "")
                      + paneHeaderRepo.branch
                elide: Text.ElideRight
                font: paneHeaderLabel.font
                color: paneHeader.titleColor
            }
        }

        Row {
            id: paneHeaderGlyphs
            anchors.right: parent.right
            anchors.rightMargin: splitPaneRoot._paneHeaderInset
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            // Claude Code compacted its conversation by itself in the middle
            // of its turn here (TerminalContainer.compacted): the word and
            // when; in its tooltip, what that means, from how many tokens to
            // how many, and that an Orchestrator was told its role again when
            // it was. No badge and no sound: there is nothing to answer. A
            // click takes it away, as the person's next prompt there does.
            Text {
                id: paneHeaderCompacted
                objectName: "paneHeaderCompacted"
                readonly property var fact: splitPaneRoot.terminal ? splitPaneRoot.terminal.compacted : null
                /// 267000 as "267k".
                function _tokens(n) { return n >= 1000 ? Math.round(n / 1000) + "k" : String(n) }
                // The tooltip's lines.
                readonly property var lines: {
                    if (!fact) return []
                    var said = [fact.before > 0 && fact.after > 0
                                ? qsTr("Claude compacted this conversation in the middle of its task: from %1 to %2 tokens.")
                                      .arg(_tokens(fact.before)).arg(_tokens(fact.after))
                                : qsTr("Claude compacted this conversation in the middle of its task."),
                                qsTr("Details from earlier may be lost.")]
                    if (fact.reminded) said.push(qsTr("It was reminded that it is the Orchestrator."))
                    return said
                }
                visible: !!fact
                text: fact ? qsTr("Compacted %1").arg(new Date(fact.at).toLocaleTimeString(Qt.locale(), Locale.ShortFormat))
                           : ""
                textFormat: Text.PlainText
                font.italic: true
                font.pixelSize: 10
                color: paneHeader.textColor
                opacity: paneHeaderMouse.overCompacted ? 1.0 : 0.7
                anchors.verticalCenter: parent.verticalCenter
                Accessible.role: Accessible.Button
                Accessible.name: text
                Accessible.description: lines.join(" ")
            }

            // Handed over to an AI tool: the tab strip's marker.
            HeaderGlyph {
                id: paneHandoverGlyph
                visible: splitPaneRoot.handedOver.length > 0
                symbol: "sparkles"
                pointSize: 12
                dark: paneHeader.darkBackground
                hovered: paneHeaderMouse.overHandover
                anchors.verticalCenter: parent.verticalCenter
                opacity: hovered ? 1.0 : 0.7
            }

            // A remote client attached to this pane's session, while Settings >
            // Remote Access leaves such a pane live (appSettings.lockRemotePanes
            // off): the tab strip's marker, lit as an expand glyph that is on
            // (paneHeader.litTint), the device named in its tooltip. A click
            // disconnects the device from this pane, as the cover's Restore
            // Control does on a locked one (TerminalContainer); so does the
            // terminal's menu (FullContextMenu).
            HeaderGlyph {
                id: paneRemoteGlyph
                visible: !appSettings.lockRemotePanes
                         && !!splitPaneRoot.terminal && splitPaneRoot.terminal.remoteOwnsSize
                symbol: "binoculars.fill"
                pointSize: 12
                dark: paneHeader.darkBackground
                tint: paneHeader.litTint
                hovered: paneHeaderMouse.overRemote
                anchors.verticalCenter: parent.verticalCenter
            }

            // Asks for attention: a dot, as the header is too low for the bell.
            Rectangle {
                visible: splitPaneRoot.shownBadgeCount > 0
                width: 7
                height: 7
                radius: 3.5
                color: "#FF3B30"
                anchors.verticalCenter: parent.verticalCenter
            }

            HeaderGlyph {
                id: paneNoteBadge
                objectName: "paneNoteGlyph"
                readonly property bool own: splitPaneRoot.paneNoteOwn
                readonly property bool noted: own ? splitPaneRoot.terminal.hasNote() : !!tabHost && tabHost.noted
                readonly property bool unsaved: own ? splitPaneRoot.paneNoteUnsaved : !!tabHost && tabHost.noteUnsaved
                // Only a daemon that keeps tab notes has pane notes; with any
                // other, a pane's note is its tab's, shown on the tab strip.
                visible: sessionManager.panesSupported
                // The tab strip's glyphs, a different one while text is waiting
                // to be saved; and a blank sheet while there is no note.
                symbol: unsaved ? "note.text.badge.plus" : noted ? "note.text" : "note"
                pointSize: 12
                dark: paneHeader.darkBackground
                hovered: paneHeaderMouse.overNoteBadge
                anchors.verticalCenter: parent.verticalCenter
                opacity: hovered ? 1.0 : 0.7
                Accessible.role: Accessible.Button
                Accessible.name: own ? qsTr("Pane Note") : qsTr("Tab Note")
            }

            // The pane's pinned replies (TerminalContainer.repliesPins): a pin
            // and how many, before the Chat View glyph; a click lists them
            // (panePinsPopup). None while there are none.
            Row {
                id: panePins
                objectName: "panePins"
                readonly property int count: splitPaneRoot.terminal ? splitPaneRoot.terminal.repliesPins.length : 0
                visible: count > 0
                spacing: 2
                anchors.verticalCenter: parent.verticalCenter
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Pinned messages: %1").arg(count)
                HeaderGlyph {
                    symbol: "pin"
                    pointSize: 12
                    dark: paneHeader.darkBackground
                    hovered: paneHeaderMouse.overPins
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: hovered || panePinsPopup.visible ? 1.0 : 0.7
                }
                Text {
                    objectName: "panePinsCount"
                    text: panePins.count
                    textFormat: Text.PlainText
                    font.pixelSize: 10
                    color: paneHeader.textColor
                    opacity: 0.7
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            // Chat View: lit while on; dimmed, with "Raw only" before it
            // for a tool whose replies cannot be told apart, where a click
            // only shakes it and says why (repliesTooltip).
            Text {
                id: paneRepliesNote
                objectName: "paneRepliesNote"
                visible: paneRepliesGlyph.visible && splitPaneRoot.repliesRawTool !== ""
                text: qsTr("Raw only")
                textFormat: Text.PlainText
                font.italic: true
                font.pixelSize: 10
                color: paneHeader.textColor
                opacity: 0.55
                anchors.verticalCenter: parent.verticalCenter
            }
            HeaderGlyph {
                id: paneRepliesGlyph
                objectName: "paneRepliesGlyph"
                readonly property bool eligible: !!splitPaneRoot.terminal && splitPaneRoot.terminal.repliesEligible
                readonly property bool on: !!splitPaneRoot.terminal && splitPaneRoot.terminal.repliesHere
                visible: !!splitPaneRoot.terminal
                symbol: "text.bubble"
                pointSize: 12
                dark: paneHeader.darkBackground
                tint: on ? paneHeader.litTint : ""
                hovered: eligible && paneHeaderMouse.overReplies
                anchors.verticalCenter: parent.verticalCenter
                opacity: !eligible ? Utils.disabledOpacity : on || hovered ? 1.0 : 0.7
                transform: Translate { id: paneRepliesNudge }
                Accessible.role: Accessible.Button
                Accessible.name: !eligible ? qsTr("Chat View, unavailable")
                                           : on ? qsTr("Chat View, on") : qsTr("Chat View, off")
                function nudge() {
                    if (filePanes.reducesMotion()) return
                    paneRepliesShake.restart()
                }
                SequentialAnimation {
                    id: paneRepliesShake
                    NumberAnimation { target: paneRepliesNudge; property: "x"; to: -2; duration: 67 }
                    NumberAnimation { target: paneRepliesNudge; property: "x"; to: 2; duration: 67 }
                    NumberAnimation { target: paneRepliesNudge; property: "x"; to: 0; duration: 66 }
                }
            }

            // Expand: over the panes beside, over the panes above and below,
            // then over the whole tab; lit (paneHeader.litTint) and drawn
            // pointing inward while the pane is expanded so, until it sets
            // out back. A glyph is fitted into a square, and one as wide as
            // wide's is drawn the shorter and thinner for it: in a square of
            // 13, wide's arrows are as heavy as whole's in one of 11
            // (measured). Its inward ones are triangles, filled: the inward
            // arrows are drawn thinner still. Tall's are wide's on end: its
            // arrows, in a square of 13, as long as wide's and near as broad
            // (measured); and, as no symbol has the triangles one above the
            // other, wide's inward ones turned a quarter. With Option, Command
            // or both held over wide's or tall's, it shows what a click does
            // then (ExpandGlyph).
            ExpandGlyph {
                id: paneExpandWideGlyph
                horizontal: true
                shownMode: splitPaneRoot.expandedMode
                applies: splitPaneRoot._canExpandWide
                canStart: splitPaneRoot._canExpandLeft
                canEnd: splitPaneRoot._canExpandRight
                stepKeys: paneHeaderMouse.stepKeys
                dark: paneHeader.darkBackground
                litTint: paneHeader.litTint
                hovered: paneHeaderMouse.overExpandWide
                anchors.verticalCenter: parent.verticalCenter
            }
            ExpandGlyph {
                id: paneExpandTallGlyph
                horizontal: false
                shownMode: splitPaneRoot.expandedMode
                applies: splitPaneRoot._canExpandTall
                canStart: splitPaneRoot._canExpandUp
                canEnd: splitPaneRoot._canExpandDown
                stepKeys: paneHeaderMouse.stepKeys
                dark: paneHeader.darkBackground
                litTint: paneHeader.litTint
                hovered: paneHeaderMouse.overExpandTall
                anchors.verticalCenter: parent.verticalCenter
            }
            HeaderGlyph {
                id: paneExpandWholeGlyph
                readonly property bool on: splitPaneRoot.expandedMode === "whole"
                visible: on || splitPaneRoot._canExpandWhole
                symbol: on ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                pointSize: 11
                dark: paneHeader.darkBackground
                tint: on ? paneHeader.litTint : ""
                hovered: paneHeaderMouse.overExpandWhole
                anchors.verticalCenter: parent.verticalCenter
                opacity: on || hovered ? 1.0 : 0.6
            }

            HeaderGlyph {
                id: paneCloseGlyph
                symbol: "xmark"
                pointSize: 10
                dark: paneHeader.darkBackground
                hovered: paneHeaderMouse.overClose
                anchors.verticalCenter: parent.verticalCenter
                opacity: hovered ? 1.0 : 0.5
            }
        }

        // A right click on the header, its address field but (addressMenu):
        // the pane's menu (openPaneMenu). Under the header's MouseArea and
        // its buttons, which take the left button alone. A page or a
        // simulated screen has a right click of its own, or none: for a
        // browser, simulator, Android or file pane the menu, with Move to,
        // is here, on its frame (paneFrameMenu), and on a simulator or
        // Android pane's room around the device and its footer too.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onPressed: function(mouse) { splitPaneRoot.openPaneMenu(this, mouse.x, mouse.y) }
        }

        MouseArea {
            id: paneHeaderMouse
            anchors.fill: parent
            hoverEnabled: true
            // Hit-tested here, with a little slack, rather than with a MouseArea
            // on each glyph: this one fills the header and is stacked above them.
            function _over(item) {
                if (!item.visible || !containsMouse) return false
                var p = item.mapFromItem(paneHeaderMouse, mouseX, mouseY)
                return p.x >= -3 && p.y >= -3 && p.x <= item.width + 3 && p.y <= item.height + 3
            }
            readonly property bool overNoteBadge: _over(paneNoteBadge)
            readonly property bool overClose: _over(paneCloseGlyph)
            readonly property bool overExpandWide: _over(paneExpandWideGlyph)
            readonly property bool overExpandTall: _over(paneExpandTallGlyph)
            readonly property bool overExpandWhole: _over(paneExpandWholeGlyph)
            readonly property bool overExpand: overExpandWide || overExpandTall || overExpandWhole
            readonly property bool overHandover: _over(paneHandoverGlyph)
            readonly property bool overRemote: _over(paneRemoteGlyph)
            readonly property bool overRepo: _over(paneHeaderRepo)
            readonly property bool overReplies: _over(paneRepliesGlyph)
            readonly property bool overPins: _over(panePins)
            readonly property bool overCompacted: _over(paneHeaderCompacted)
            cursorShape: (overNoteBadge || overClose || overExpand || overRemote || overPins || overCompacted
                          || (overReplies && paneRepliesGlyph.eligible))
                         ? Qt.PointingHandCursor : Qt.ArrowCursor
            // The Chat View glyph's tooltip, at once after a click on it
            // while it is dimmed, until the pointer leaves it.
            property bool repliesTipNow: false
            onOverRepliesChanged: if (!overReplies) repliesTipNow = false
            // Option and Command held while the pointer is over the wide or
            // tall expand glyph, which then shows what a click does:
            // Utils.expandStepOption, expandStepCommand, or expandStepBoth;
            // 0 for neither. No key reaches the header (the terminal has the
            // keyboard), and a key pressed or let go moves no pointer, so
            // they are looked at while the pointer is there, as the sidebar
            // looks at Command for its links. Command is Meta here
            // (AA_MacDontSwapCtrlAndMeta), as fileIO reads it.
            property int stepKeys: 0
            Timer {
                interval: Utils.modifierPollInterval
                repeat: true
                triggeredOnStart: true
                running: paneHeaderMouse.overExpandWide || paneHeaderMouse.overExpandTall
                onTriggered: paneHeaderMouse.stepKeys = (fileIO.isOptionPressed() ? Utils.expandStepOption : 0)
                                                        | (fileIO.isCommandPressed() ? Utils.expandStepCommand : 0)
                onRunningChanged: if (!running) paneHeaderMouse.stepKeys = 0
            }
            /// stepKeys for the keys of a click's `modifiers`.
            function _stepKeysOf(modifiers) {
                return ((modifiers & Qt.AltModifier) ? Utils.expandStepOption : 0)
                     | ((modifiers & Qt.MetaModifier) ? Utils.expandStepCommand : 0)
            }
            /// A click on the header, Option and Command as its `modifiers`
            /// held: those of the click itself, not of the last look
            /// (stepKeys), which can be a moment old.
            function _click(modifiers) {
                if (overClose) {
                    splitPaneRoot._rootPane().closePane(splitPaneRoot)
                    return
                }
                // The glyph clicked, and how the pane was expanded, read before
                // it takes the focus: under the expand lock that alone expands
                // it, and moves its glyphs.
                var expandMode = overExpandWide ? "wide" : overExpandTall ? "tall"
                               : overExpandWhole ? "whole" : ""
                var shownMode = splitPaneRoot.expandedMode
                var keys = expandMode === "wide" || expandMode === "tall" ? _stepKeysOf(modifiers) : 0
                var remote = overRemote
                var replies = overReplies
                var pins = overPins
                var compacted = overCompacted
                var note = overNoteBadge
                splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                if (pins) {
                    panePinsPopup.open()
                } else if (compacted) {
                    // Seen: the mark goes.
                    if (splitPaneRoot.terminal) splitPaneRoot.terminal.compacted = null
                } else if (replies) {
                    var t = splitPaneRoot.terminal
                    if (t && t.repliesEligible) {
                        t.repliesOnly = !t.repliesHere
                    } else {
                        paneRepliesGlyph.nudge()
                        repliesTipNow = true
                        paneRepliesTip.open()
                    }
                } else if (remote) {
                    // Detaches every remote client from this pane's session
                    // only; the daemon's reply clears the glyph.
                    if (splitPaneRoot.terminal) splitPaneRoot.terminal.restoreSessionControl()
                } else if (note) {
                    if (splitPaneRoot.paneNoteOwn) terminalTabs.openPaneNoteDialog(splitPaneRoot)
                    else terminalTabs.openNoteDialog(terminalTabs._indexOfRootPane(splitPaneRoot._rootPane()), false)
                }
                else if (keys === Utils.expandStepBoth)
                    terminalTabs.restorePaneExpanded(splitPaneRoot)
                else if (keys !== 0)
                    terminalTabs.stepPaneExpanded(splitPaneRoot, expandMode === "wide",
                                                  keys === Utils.expandStepCommand)
                else if (expandMode !== "")
                    terminalTabs.togglePaneExpanded(splitPaneRoot, expandMode, shownMode)
            }
            onClicked: function(mouse) { _click(mouse.modifiers) }
            // The second of two quick clicks comes as a double click, and not
            // as a click: on the wide or tall glyph with Option or Command
            // held, it is one more step. With neither, it does nothing there,
            // as before.
            onDoubleClicked: function(mouse) {
                if ((overExpandWide || overExpandTall) && _stepKeysOf(mouse.modifiers) !== 0)
                    _click(mouse.modifiers)
                else if (!overClose && !overExpand && !overRemote && !overReplies && !overPins && !overCompacted
                         && !overNoteBadge)
                    splitPaneRoot.parentSplitPane ? terminalTabs.openRenamePaneDialog(splitPaneRoot)
                                                  : terminalTabs.openRenameDialog(terminalTabs.currentIndex)
            }

            // The repository's remote url, whole.
            HeaderGlyphTip {
                id: paneRepoTip
                glyph: paneHeaderRepo
                headerHeight: paneHeader.height
                visible: paneHeaderMouse.overRepo && paneHeaderRepo.url !== ""
                contentItem: Text {
                    textFormat: Text.PlainText
                    color: paneRepoTip.textColor
                    text: paneHeaderRepo.url
                }
            }

            // What the expand glyph under the pointer does, and its key (the
            // Pane menu's expandPaneWideAction, expandPaneTallAction and
            // expandPaneWholeAction); on wide's and tall's, what Option and
            // Command do there, and, while one is held, what a click does
            // then, and its key (expandPaneLeftAction and the others).
            HeaderGlyphTip {
                id: paneExpandTip
                glyph: paneHeaderMouse.overExpandWide ? paneExpandWideGlyph
                     : paneHeaderMouse.overExpandTall ? paneExpandTallGlyph : paneExpandWholeGlyph
                headerHeight: paneHeader.height
                visible: paneHeaderMouse.overExpand
                contentItem: Text {
                    textFormat: Text.PlainText
                    color: paneExpandTip.textColor
                    text: {
                        var m = paneHeaderMouse
                        if (m.overExpandWide || m.overExpandTall) {
                            var wide = m.overExpandWide
                            var g = wide ? paneExpandWideGlyph : paneExpandTallGlyph
                            if (g.keys === Utils.expandStepOption || g.keys === Utils.expandStepCommand) {
                                var toEnd = g.keys === Utils.expandStepCommand
                                return terminalTabs.expandStepName(splitPaneRoot, wide, toEnd)
                                     + (wide ? (toEnd ? " (⌥⇧⌘→)" : " (⌥⇧⌘←)") : (toEnd ? " (⌥⇧⌘↓)" : " (⌥⇧⌘↑)"))
                            }
                            if (g.keys === Utils.expandStepBoth) {
                                var shown = splitPaneRoot.expandedMode
                                return shown === "whole" || shown === "both" ? qsTr("Restore Pane Size")
                                     : shown === "tall" || (shown === "" && !wide) ? qsTr("Restore Pane Height")
                                     : qsTr("Restore Pane Width")
                            }
                            if (wide)
                                return (g.on ? qsTr("Restore Pane Width (⌥⇧⌘↩)")
                                             : qsTr("Expand Across Tab (⌥⇧⌘↩)"))
                                       + "\n" + qsTr("⌥-click: one pane left, ⌘-click: one pane right, ⌥⌘-click: restore")
                            return (g.on ? qsTr("Restore Pane Height (⌃⇧⌘↩)")
                                         : qsTr("Expand Top to Bottom (⌃⇧⌘↩)"))
                                   + "\n" + qsTr("⌥-click: one pane up, ⌘-click: one pane down, ⌥⌘-click: restore")
                        }
                        return paneExpandWholeGlyph.on ? qsTr("Restore Pane Size (⇧⌘↩)")
                                                       : qsTr("Expand Over Whole Tab (⇧⌘↩)")
                    }
                }
            }

            // The Chat View glyph's: what a click does, and below it, smaller,
            // where the menu has it; or why it does nothing.
            HeaderGlyphTip {
                id: paneRepliesTip
                glyph: paneRepliesGlyph
                headerHeight: paneHeader.height
                visible: paneHeaderMouse.overReplies
                delay: paneHeaderMouse.repliesTipNow ? 0 : 500
                contentItem: Column {
                    spacing: 1
                    readonly property var lines: splitPaneRoot.repliesTooltip.split("\n")
                    Text {
                        textFormat: Text.PlainText
                        color: paneRepliesTip.textColor
                        text: parent.lines[0]
                    }
                    Text {
                        textFormat: Text.PlainText
                        color: paneRepliesTip.textColor
                        text: parent.lines.length > 1 ? parent.lines[1] : ""
                        font.pointSize: 10.5
                        opacity: 0.8
                    }
                }
            }

            // The compact's: what it means first, the rest below it.
            HeaderGlyphTip {
                id: paneCompactedTip
                glyph: paneHeaderCompacted
                headerHeight: paneHeader.height
                visible: paneHeaderMouse.overCompacted
                contentItem: Column {
                    spacing: 1
                    Text {
                        textFormat: Text.PlainText
                        color: paneCompactedTip.textColor
                        text: paneHeaderCompacted.lines.length > 0 ? paneHeaderCompacted.lines[0] : ""
                    }
                    Repeater {
                        model: paneHeaderCompacted.lines.slice(1)
                        Text {
                            required property string modelData
                            textFormat: Text.PlainText
                            color: paneCompactedTip.textColor
                            text: modelData
                            font.pointSize: 10.5
                            opacity: 0.8
                        }
                    }
                }
            }

            // Whose note it is, and its key (the menu's Pane Note…, Tab Note…).
            HeaderGlyphTip {
                id: paneNoteTip
                glyph: paneNoteBadge
                headerHeight: paneHeader.height
                visible: paneHeaderMouse.overNoteBadge
                contentItem: Text {
                    textFormat: Text.PlainText
                    color: paneNoteTip.textColor
                    text: paneNoteBadge.own ? qsTr("Pane Note (⌥⌘N)") : qsTr("Tab Note (⇧⌘N)")
                }
            }

            HeaderGlyphTip {
                id: panePinsTip
                glyph: panePins
                headerHeight: paneHeader.height
                visible: paneHeaderMouse.overPins && !panePinsPopup.visible
                contentItem: Text {
                    textFormat: Text.PlainText
                    color: panePinsTip.textColor
                    text: qsTr("Pinned Messages")
                }
            }

            // The pane's pinned replies, under their glyph (panePins), the
            // oldest first: each one's label, when it was pinned and its first
            // words. A click on one, or Return or Space on it, shows it in the
            // pane's Chat View, turned on for it, while the view can be
            // shown; Unpin on each, and Unpin All. In the colors of the app's
            // menus (FullContextMenu), whatever the pane's.
            Popup {
                id: panePinsPopup
                objectName: "panePinsPopup"
                parent: panePins
                readonly property bool _dark: Application.styleHints.colorScheme === Qt.ColorScheme.Dark
                readonly property color _text: _dark ? "#e6e6e6" : "#1d1d1f"
                readonly property color _dim: _dark ? "#a1a1a6" : "#6e6e73"
                readonly property color _hover: _dark ? "#3a3a3c" : "#ececee"
                readonly property color _edge: _dark ? "#48484a" : "#d1d1d6"
                readonly property var pins: splitPaneRoot.terminal ? splitPaneRoot.terminal.repliesPins : []
                readonly property bool canShow: !!splitPaneRoot.terminal && splitPaneRoot.terminal.repliesEligible
                x: panePins.width - width
                y: panePins.height + 8
                width: 320
                margins: 8
                padding: 6
                modal: false
                focus: true
                closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                // A browser pane's page is drawn over the window: frozen
                // meanwhile, as for a pane's menu.
                onVisibleChanged: terminalTabs.paneMenuShown(panePinsPopup, visible)
                onPinsChanged: if (pins.length === 0) close()
                function show(key) {
                    if (splitPaneRoot.terminal && splitPaneRoot.terminal.showPinnedReply(key)) close()
                }
                background: Rectangle {
                    radius: 8
                    color: panePinsPopup._dark ? "#262626" : "#ffffff"
                    border.width: 1
                    border.color: panePinsPopup._edge
                }
                contentItem: Column {
                    spacing: 4
                    ListView {
                        id: panePinsList
                        objectName: "panePinsList"
                        width: parent.width
                        height: Math.min(contentHeight, 360)
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: panePinsPopup.pins
                        delegate: Item {
                            id: pinRow
                            objectName: "panePinRow"
                            required property var modelData
                            required property int index
                            width: panePinsList.width
                            height: pinWords.y + pinWords.height + 6
                            activeFocusOnTab: true
                            opacity: panePinsPopup.canShow ? 1 : 0.6
                            Accessible.role: Accessible.Button
                            Accessible.name: qsTr("Show pinned reply, %1: %2").arg(modelData.label).arg(modelData.text)
                            Keys.onReturnPressed: panePinsPopup.show(modelData.key)
                            Keys.onSpacePressed: panePinsPopup.show(modelData.key)
                            Rectangle {
                                anchors.fill: parent
                                radius: 5
                                color: panePinsPopup._hover
                                visible: panePinsPopup.canShow && (pinRowMouse.containsMouse || pinRow.activeFocus)
                            }
                            MouseArea {
                                id: pinRowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: panePinsPopup.canShow ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: panePinsPopup.show(pinRow.modelData.key)
                            }
                            Text {
                                id: pinLabel
                                x: 8
                                y: 6
                                width: unpinButton.x - 8 - x
                                text: pinRow.modelData.label + " · "
                                      + new Date(pinRow.modelData.when).toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: panePinsPopup._dim
                                font.pointSize: 10.5
                            }
                            Text {
                                id: pinWords
                                objectName: "panePinWords"
                                x: 8
                                y: pinLabel.y + pinLabel.height + 2
                                width: unpinButton.x - 8 - x
                                text: pinRow.modelData.text
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                color: panePinsPopup._text
                                font.pointSize: 12
                            }
                            PinsButton {
                                id: unpinButton
                                objectName: "panePinUnpin"
                                anchors.right: parent.right
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                text: qsTr("Unpin")
                                textColor: panePinsPopup._text
                                hoverColor: panePinsPopup._hover
                                edgeColor: panePinsPopup._edge
                                onClicked: splitPaneRoot.terminal.unpinReply(pinRow.modelData.key)
                            }
                        }
                    }
                    Rectangle {
                        width: parent.width
                        height: 1
                        color: panePinsPopup._dark ? "#3a3a3c" : "#e5e5ea"
                    }
                    Item {
                        width: parent.width
                        height: unpinAll.height + 4
                        PinsButton {
                            id: unpinAll
                            objectName: "panePinsUnpinAll"
                            anchors.right: parent.right
                            anchors.rightMargin: 6
                            anchors.bottom: parent.bottom
                            text: qsTr("Unpin All")
                            textColor: panePinsPopup._text
                            hoverColor: panePinsPopup._hover
                            edgeColor: panePinsPopup._edge
                            onClicked: splitPaneRoot.terminal.unpinAllReplies()
                        }
                    }
                }
            }

            // The handed-over marker's tooltip, worded as the tab strip's. The
            // owner's title is a tab's own text, drawn as plain text.
            HeaderGlyphTip {
                id: paneHandoverTip
                glyph: paneHandoverGlyph
                headerHeight: paneHeader.height
                visible: paneHeaderMouse.overHandover
                contentItem: Text {
                    textFormat: Text.PlainText
                    color: paneHandoverTip.textColor
                    text: terminalTabs.handoverTooltip(splitPaneRoot.handedOver)
                }
            }

            // The remote marker's: the device, worded as the cover's title
            // (TerminalContainer), and what a click does. The device's name
            // comes from the remote client, drawn as plain text.
            HeaderGlyphTip {
                id: paneRemoteTip
                glyph: paneRemoteGlyph
                headerHeight: paneHeader.height
                visible: paneHeaderMouse.overRemote
                contentItem: Text {
                    readonly property string device: splitPaneRoot.terminal
                                                     ? (splitPaneRoot.terminal.remoteControllerName || "") : ""
                    textFormat: Text.PlainText
                    color: paneRemoteTip.textColor
                    text: device !== "" ? qsTr("Connected to %1 — click to disconnect").arg(device)
                                        : qsTr("Remote device connected — click to disconnect")
                }
            }
        }

        // A simulator pane's title, at the left: its device's name (the
        // pane's, once it is given one) and a chevron, which open the
        // simulated devices to show in the pane (TerminalTabs'
        // simulatorMenu). Drawn as the toolbar's buttons are. Above the
        // header's MouseArea, so it gets its own clicks.
        Item {
            id: simulatorDeviceButton
            readonly property bool hovered: simulatorDeviceMouse.containsMouse
            readonly property bool pressed: simulatorDeviceMouse.pressed
            readonly property real naturalWidth: simulatorDeviceName.implicitWidth + 16 + simulatorDeviceChevron.width
            // What it keeps in a narrow header before it is cut: up to 100.
            readonly property real keptWidth: Math.min(naturalWidth, 100)
            visible: !!splitPaneRoot.simulator
            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            // As wide as its name, up to the device's controls beside it.
            width: Math.max(0, Math.min(naturalWidth, simulatorBar.x - 8 - x - simulatorDeviceControls.room))
            height: 26
            Accessible.role: Accessible.ButtonMenu
            Accessible.name: simulatorDeviceName.text
            Rectangle {
                anchors.fill: parent
                radius: 6
                color: paneHeader.darkBackground ? "#ffffff" : "#000000"
                opacity: simulatorDeviceButton.pressed ? 0.16 : simulatorDeviceButton.hovered ? 0.09 : 0
            }
            Text {
                id: simulatorDeviceName
                x: 6
                width: Math.max(0, parent.width - 16 - simulatorDeviceChevron.width)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: splitPaneRoot.paneHeaderTitle
                elide: Text.ElideRight
                font.pixelSize: 13
                color: paneHeader.titleColor
                opacity: splitPaneRoot.isFocused || simulatorDeviceButton.hovered || paneHeaderMouse.containsMouse
                         ? 1.0 : 0.6
            }
            Image {
                id: simulatorDeviceChevron
                anchors.left: simulatorDeviceName.right
                anchors.leftMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                source: "image://sfsymbol/chevron.down?size=9&mono=1&dark=" + (paneHeader.darkBackground ? "1" : "0")
                sourceSize: Qt.size(18, 18)
                width: 9
                height: 9
                fillMode: Image.PreserveAspectFit
                opacity: simulatorDeviceName.opacity * 0.8
                scale: simulatorDeviceButton.hovered ? Utils.headerGlyphHoverScale : 1
                Behavior on scale { HoverGrowth {} }
            }
            MouseArea {
                id: simulatorDeviceMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    terminalTabs.showSimulatorMenu(simulatorDeviceButton, splitPaneRoot)
                }
            }
            StyledToolTip {
                visible: simulatorDeviceButton.hovered && !simulatorDeviceButton.pressed
                delay: 700
                text: qsTr("Choose Device")
            }
        }

        // Which of a simulator pane's header buttons it shows: all of them
        // while they fit beside the device name's kept width
        // (simulatorDeviceButton.keptWidth); else as many as fit beside the
        // overflow button (simulatorMoreButton), whose menu has the others
        // (TerminalTabs' paneHeaderMoreMenu). They are left out from the gap
        // between the device's controls and the bar outward: Shake, Volume
        // Up and Volume Down first, as the controls gave way first before;
        // then Audio Input, the appearance, and Screenshot last. What the
        // device is doing gives way before any is left out; the name is cut
        // once the overflow button is all that is left.
        QtObject {
            id: simulatorFit
            // Beside the name, the device's controls; in the bar, Audio
            // Input, the appearance and Screenshot.
            readonly property int besideCount: simulatorControlsRepeater.count
            readonly property int barCount: 3
            // From the name's kept width to the bar's right end.
            readonly property real room: paneHeaderGlyphs.x - simulatorBar.anchors.rightMargin
                                         - simulatorDeviceButton.x - simulatorDeviceButton.keptWidth
            // What `n` buttons beside the name take, the gap before them
            // too; what `n` of the bar's take, the gaps between them. What
            // the device is doing takes its gap only when it has a width: a
            // Row leaves out what has none.
            function _beside(n) {
                return n > 0 ? 4 + n * screenshotButton.width + (n - 1) * simulatorDeviceControls.spacing : 0
            }
            function _bar(n) { return n > 0 ? n * screenshotButton.width + (n - 1) * simulatorBar.spacing : 0 }
            /// What the `shown` buttons kept take, with the overflow button
            /// beside the name when `more`, and the gap of 8 before the bar.
            function need(shown, more) {
                return _beside(Math.max(0, shown - barCount) + (more ? 1 : 0)) + 8
                       + _bar(Math.min(shown, barCount))
            }
            readonly property bool more: room < need(besideCount + barCount, false)
            // How many are shown, kept in the order above: the bar's from
            // its right, then those beside the name from their left.
            readonly property int shown: {
                if (!more) return besideCount + barCount
                var n = besideCount + barCount - 1
                while (n > 0 && need(n, true) > room) n--
                return n
            }
            readonly property int besideShown: Math.max(0, shown - barCount)
            readonly property int barShown: Math.min(shown, barCount)
            // What those beside the name take, the overflow button among them.
            readonly property real besideRoom: _beside(besideShown + (more ? 1 : 0))
            // What is left for what the device is doing, after its gap:
            // none once a button is left out.
            readonly property real spare: more ? 0 : room - need(shown, false) - simulatorBar.spacing
            /// The buttons left out, for the overflow button's menu, each in
            /// the header's order: the device's controls, Audio Input (null
            /// while it is shown), and the bar's others.
            function leftOut() {
                var controls = []
                for (var i = besideShown; i < besideCount; i++)
                    controls.push(simulatorControlsRepeater.itemAt(i))
                return { controls: controls,
                         audio: barShown < barCount ? audioInputButton : null,
                         bar: [deviceAppearanceButton, screenshotButton].slice(0, Math.max(0, barCount - 1 - barShown)) }
            }
        }

        // Beside the device's name, the device's own Volume Down, Volume Up
        // (down at the left, as on a slider) and Shake (simulatorComponent's control()), faint while its screen
        // is not up; one the device does not take says so at the right for a
        // few seconds, `failed` its words. Those a narrow header leaves out
        // (simulatorFit) are in the overflow button after the others. Above
        // the header's MouseArea, so they get their own clicks.
        Row {
            id: simulatorDeviceControls
            // What they take of the header: themselves and the gap before them.
            readonly property real room: visible ? simulatorFit.besideRoom : 0
            visible: !!splitPaneRoot.simulator
            anchors.left: simulatorDeviceButton.right
            anchors.leftMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Repeater {
                id: simulatorControlsRepeater
                model: [{ control: "volumeDown", symbol: "speaker.minus", label: qsTr("Volume Down"),
                          failed: qsTr("Volume Down Failed") },
                        { control: "volumeUp", symbol: "speaker.plus", label: qsTr("Volume Up"),
                          failed: qsTr("Volume Up Failed") },
                        { control: "shake", symbol: "rectangle.portrait.on.rectangle.portrait.angled",
                          label: qsTr("Shake"), failed: qsTr("Shake Failed") }]
                BrowserButton {
                    id: headerControlButton
                    required property var modelData
                    required property int index
                    visible: index < simulatorFit.besideShown
                    symbol: modelData.symbol
                    label: modelData.label
                    dark: paneHeader.darkBackground
                    enabled: !!splitPaneRoot.simulator && splitPaneRoot.simulator.canControl
                    onClicked: {
                        splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                        if (splitPaneRoot.simulator)
                            splitPaneRoot.simulator.control(modelData.control, modelData.failed)
                    }
                    StyledToolTip {
                        visible: headerControlButton.hovered && !headerControlButton.pressed
                        delay: 700
                        text: headerControlButton.label
                    }
                }
            }
            // The buttons left out (simulatorFit.leftOut()), in a menu of
            // their own (TerminalTabs' paneHeaderMoreMenu). After the
            // Repeater, which puts its buttons before it.
            BrowserButton {
                id: simulatorMoreButton
                visible: simulatorFit.more
                symbol: "ellipsis"
                label: qsTr("More")
                dark: paneHeader.darkBackground
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    terminalTabs.showPaneHeaderMoreMenu(simulatorMoreButton, splitPaneRoot, simulatorFit.leftOut())
                }
                StyledToolTip {
                    visible: simulatorMoreButton.hovered && !simulatorMoreButton.pressed
                    delay: 700
                    text: simulatorMoreButton.label
                }
            }
        }

        // A simulator pane's, at the right: what its device is doing; Audio
        // Input, which opens the Mac's audio inputs for the device to hear
        // (TerminalTabs' simulatorAudioMenu); the device's appearance, which
        // each click turns to the next of Unchanged, Automatic, Dark and
        // Light (simulatorComponent's deviceAppearance);
        // and Screenshot, which saves a picture of its screen on the Desktop.
        // Those a narrow header leaves out (simulatorFit) are in the
        // overflow button. Above the header's MouseArea, so it gets its own
        // clicks.
        Row {
            id: simulatorBar
            visible: !!splitPaneRoot.simulator
            anchors.right: paneHeaderGlyphs.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            // What the device is doing, cut off first in a narrow header:
            // the device's name keeps its kept width, and every button its
            // place, before this gives any up.
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, Math.min(implicitWidth, 200, simulatorFit.spare))
                textFormat: Text.PlainText
                text: splitPaneRoot.simulator ? splitPaneRoot.simulator.shortStatus : ""
                elide: Text.ElideRight
                font.pixelSize: 12
                color: paneHeader.textColor
                opacity: 0.6
            }
            BrowserButton {
                id: audioInputButton
                visible: simulatorFit.barShown > 2
                anchors.verticalCenter: parent.verticalCenter
                symbol: "mic"
                label: qsTr("Audio Input")
                dark: paneHeader.darkBackground
                // The device's input is set shut down as well as booted
                // (simulatorComponent's setAudioInput).
                enabled: !!splitPaneRoot.simulator && splitPaneRoot.simulator.udid !== ""
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    terminalTabs.showSimulatorAudioMenu(audioInputButton, splitPaneRoot)
                }
                StyledToolTip {
                    visible: audioInputButton.hovered && !audioInputButton.pressed
                    delay: 700
                    text: audioInputButton.label
                }
            }
            BrowserButton {
                id: deviceAppearanceButton
                readonly property string mode: splitPaneRoot.simulator ? splitPaneRoot.simulator.deviceAppearance : ""
                visible: simulatorFit.barShown > 1
                anchors.verticalCenter: parent.verticalCenter
                symbol: mode === "dark" ? "moon" : mode === "light" ? "sun.max"
                      : mode === "auto" ? "circle.lefthalf.filled" : "circle.dashed"
                label: mode === "dark" ? qsTr("Device Appearance: Dark")
                     : mode === "light" ? qsTr("Device Appearance: Light")
                     : mode === "auto" ? qsTr("Device Appearance: Automatic")
                     : qsTr("Device Appearance: Unchanged")
                dark: paneHeader.darkBackground
                enabled: !!splitPaneRoot.simulator
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    if (splitPaneRoot.simulator) splitPaneRoot.simulator.nextDeviceAppearance()
                }
                StyledToolTip {
                    visible: deviceAppearanceButton.hovered && !deviceAppearanceButton.pressed
                    delay: 700
                    text: deviceAppearanceButton.label
                }
            }
            BrowserButton {
                id: screenshotButton
                visible: simulatorFit.barShown > 0
                anchors.verticalCenter: parent.verticalCenter
                symbol: "camera"
                label: qsTr("Screenshot")
                dark: paneHeader.darkBackground
                enabled: !!splitPaneRoot.simulator && splitPaneRoot.simulator.canScreenshot
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    if (splitPaneRoot.simulator) splitPaneRoot.simulator.screenshot()
                }
                StyledToolTip {
                    visible: screenshotButton.hovered && !screenshotButton.pressed
                    delay: 700
                    text: screenshotButton.label
                }
            }
        }

        // An Android pane's title, at the left: its AVD's name (the pane's,
        // once it is given one) and a chevron, which open the AVDs to show
        // in the pane (TerminalTabs' androidMenu). Drawn as a simulator
        // pane's device menu is (simulatorDeviceButton), above the header's
        // MouseArea, so it gets its own clicks.
        Item {
            id: androidDeviceButton
            readonly property bool hovered: androidDeviceMouse.containsMouse
            readonly property bool pressed: androidDeviceMouse.pressed
            readonly property real naturalWidth: androidDeviceName.implicitWidth + 16 + androidDeviceChevron.width
            // What it keeps in a narrow header before it is cut: up to 100.
            readonly property real keptWidth: Math.min(naturalWidth, 100)
            visible: !!splitPaneRoot.android
            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            // As wide as its name, up to the device's controls beside it.
            width: Math.max(0, Math.min(naturalWidth, androidBar.x - 8 - x - androidDeviceControls.room))
            height: 26
            Accessible.role: Accessible.ButtonMenu
            Accessible.name: androidDeviceName.text
            Rectangle {
                anchors.fill: parent
                radius: 6
                color: paneHeader.darkBackground ? "#ffffff" : "#000000"
                opacity: androidDeviceButton.pressed ? 0.16 : androidDeviceButton.hovered ? 0.09 : 0
            }
            Text {
                id: androidDeviceName
                x: 6
                width: Math.max(0, parent.width - 16 - androidDeviceChevron.width)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: splitPaneRoot.paneHeaderTitle
                elide: Text.ElideRight
                font.pixelSize: 13
                color: paneHeader.titleColor
                opacity: splitPaneRoot.isFocused || androidDeviceButton.hovered || paneHeaderMouse.containsMouse
                         ? 1.0 : 0.6
            }
            Image {
                id: androidDeviceChevron
                anchors.left: androidDeviceName.right
                anchors.leftMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                source: androidDeviceButton.visible
                        ? "image://sfsymbol/chevron.down?size=9&mono=1&dark=" + (paneHeader.darkBackground ? "1" : "0")
                        : ""
                sourceSize: Qt.size(18, 18)
                width: 9
                height: 9
                fillMode: Image.PreserveAspectFit
                opacity: androidDeviceName.opacity * 0.8
                scale: androidDeviceButton.hovered ? Utils.headerGlyphHoverScale : 1
                Behavior on scale { HoverGrowth {} }
            }
            MouseArea {
                id: androidDeviceMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    terminalTabs.showAndroidMenu(androidDeviceButton, splitPaneRoot)
                }
            }
            StyledToolTip {
                visible: androidDeviceButton.hovered && !androidDeviceButton.pressed
                delay: 700
                text: qsTr("Choose Virtual Device")
            }
        }

        // Which of an Android pane's header buttons it shows, as a simulator
        // pane's (simulatorFit): those left out are in the overflow button
        // (androidMoreButton), Volume Down first, then Volume Up, Audio
        // Input, the appearance, and Screenshot last.
        QtObject {
            id: androidFit
            readonly property int besideCount: androidControlsRepeater.count
            readonly property int barCount: 3
            readonly property real room: paneHeaderGlyphs.x - androidBar.anchors.rightMargin
                                         - androidDeviceButton.x - androidDeviceButton.keptWidth
            function _beside(n) {
                return n > 0 ? 4 + n * androidScreenshotButton.width + (n - 1) * androidDeviceControls.spacing : 0
            }
            function _bar(n) { return n > 0 ? n * androidScreenshotButton.width + (n - 1) * androidBar.spacing : 0 }
            function need(shown, more) {
                return _beside(Math.max(0, shown - barCount) + (more ? 1 : 0)) + 8
                       + _bar(Math.min(shown, barCount))
            }
            readonly property bool more: room < need(besideCount + barCount, false)
            readonly property int shown: {
                if (!more) return besideCount + barCount
                var n = besideCount + barCount - 1
                while (n > 0 && need(n, true) > room) n--
                return n
            }
            readonly property int besideShown: Math.max(0, shown - barCount)
            readonly property int barShown: Math.min(shown, barCount)
            readonly property real besideRoom: _beside(besideShown + (more ? 1 : 0))
            readonly property real spare: more ? 0 : room - need(shown, false) - androidBar.spacing
            function leftOut() {
                var controls = []
                for (var i = besideShown; i < besideCount; i++)
                    controls.push(androidControlsRepeater.itemAt(i))
                return { controls: controls,
                         audio: barShown < barCount ? androidAudioButton : null,
                         bar: [androidAppearanceButton, androidScreenshotButton].slice(0, Math.max(0, barCount - 1 - barShown)) }
            }
        }

        // Beside the AVD's name, the device's own Volume Up and Volume Down
        // (androidComponent's control()), as a simulator pane's are
        // (simulatorDeviceControls), and left out as theirs are
        // (androidFit).
        Row {
            id: androidDeviceControls
            // What they take of the header: themselves and the gap before them.
            readonly property real room: visible ? androidFit.besideRoom : 0
            visible: !!splitPaneRoot.android
            anchors.left: androidDeviceButton.right
            anchors.leftMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Repeater {
                id: androidControlsRepeater
                model: [{ control: "volumeUp", symbol: "speaker.plus", label: qsTr("Volume Up"),
                          failed: qsTr("Volume Up Failed") },
                        { control: "volumeDown", symbol: "speaker.minus", label: qsTr("Volume Down"),
                          failed: qsTr("Volume Down Failed") }]
                BrowserButton {
                    id: androidHeaderControlButton
                    required property var modelData
                    required property int index
                    visible: index < androidFit.besideShown
                    symbol: modelData.symbol
                    label: modelData.label
                    dark: paneHeader.darkBackground
                    enabled: !!splitPaneRoot.android && splitPaneRoot.android.canControl
                    onClicked: {
                        splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                        if (splitPaneRoot.android)
                            splitPaneRoot.android.control(modelData.control, modelData.failed)
                    }
                    StyledToolTip {
                        visible: androidHeaderControlButton.hovered && !androidHeaderControlButton.pressed
                        delay: 700
                        text: androidHeaderControlButton.label
                    }
                }
            }
            // As simulatorMoreButton: the buttons left out
            // (androidFit.leftOut()), in TerminalTabs' paneHeaderMoreMenu.
            BrowserButton {
                id: androidMoreButton
                visible: androidFit.more
                symbol: "ellipsis"
                label: qsTr("More")
                dark: paneHeader.darkBackground
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    terminalTabs.showPaneHeaderMoreMenu(androidMoreButton, splitPaneRoot, androidFit.leftOut())
                }
                StyledToolTip {
                    visible: androidMoreButton.hovered && !androidMoreButton.pressed
                    delay: 700
                    text: androidMoreButton.label
                }
            }
        }

        // An Android pane's, at the right, as a simulator pane's
        // (simulatorBar): what its emulator is doing, cut off first in a
        // narrow header, after the AVD's name has kept its width and every
        // button its place; Audio Input, which opens the Mac's audio
        // inputs for the device to hear (TerminalTabs' androidAudioMenu);
        // the device's appearance, which each click turns to the next of
        // Unchanged, Automatic, Dark and Light (androidComponent's
        // deviceAppearance); and Screenshot, which saves a picture of its
        // screen on the Desktop. Those a narrow header leaves out
        // (androidFit) are in the overflow button.
        Row {
            id: androidBar
            visible: !!splitPaneRoot.android
            anchors.right: paneHeaderGlyphs.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, Math.min(implicitWidth, 200, androidFit.spare))
                textFormat: Text.PlainText
                text: splitPaneRoot.android ? splitPaneRoot.android.shortStatus : ""
                elide: Text.ElideRight
                font.pixelSize: 12
                color: paneHeader.textColor
                opacity: 0.6
            }
            BrowserButton {
                id: androidAudioButton
                // What the AVD shown hears (androidComponent's
                // audioInputState): crossed out while it was given none of
                // the Mac's inputs, filled while one is open, for something
                // that records on the device.
                readonly property var heard: splitPaneRoot.android ? splitPaneRoot.android.audioInputState : null
                visible: androidFit.barShown > 2
                anchors.verticalCenter: parent.verticalCenter
                symbol: !heard ? "mic.slash" : heard.hearing ? "mic.fill" : "mic"
                label: qsTr("Audio Input")
                dark: paneHeader.darkBackground
                // An AVD's input is set whether its emulator runs or not
                // (androidComponent's setAudioInput).
                enabled: !!splitPaneRoot.android && splitPaneRoot.android.avd !== ""
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    terminalTabs.showAndroidAudioMenu(androidAudioButton, splitPaneRoot)
                }
                StyledToolTip {
                    visible: androidAudioButton.hovered && !androidAudioButton.pressed
                    delay: 700
                    text: androidAudioButton.label
                }
            }
            BrowserButton {
                id: androidAppearanceButton
                readonly property string mode: splitPaneRoot.android ? splitPaneRoot.android.deviceAppearance : ""
                visible: androidFit.barShown > 1
                anchors.verticalCenter: parent.verticalCenter
                symbol: mode === "dark" ? "moon" : mode === "light" ? "sun.max"
                      : mode === "auto" ? "circle.lefthalf.filled" : "circle.dashed"
                label: mode === "dark" ? qsTr("Device Appearance: Dark")
                     : mode === "light" ? qsTr("Device Appearance: Light")
                     : mode === "auto" ? qsTr("Device Appearance: Automatic")
                     : qsTr("Device Appearance: Unchanged")
                dark: paneHeader.darkBackground
                enabled: !!splitPaneRoot.android
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    if (splitPaneRoot.android) splitPaneRoot.android.nextDeviceAppearance()
                }
                StyledToolTip {
                    visible: androidAppearanceButton.hovered && !androidAppearanceButton.pressed
                    delay: 700
                    text: androidAppearanceButton.label
                }
            }
            BrowserButton {
                id: androidScreenshotButton
                visible: androidFit.barShown > 0
                anchors.verticalCenter: parent.verticalCenter
                symbol: "camera"
                label: qsTr("Screenshot")
                dark: paneHeader.darkBackground
                enabled: !!splitPaneRoot.android && splitPaneRoot.android.canScreenshot
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    if (splitPaneRoot.android) splitPaneRoot.android.screenshot()
                }
                StyledToolTip {
                    visible: androidScreenshotButton.hovered && !androidScreenshotButton.pressed
                    delay: 700
                    text: androidScreenshotButton.label
                }
            }
        }

        // A file pane's Show Files or Hide Files, at the header's far left as
        // a Finder or Xcode window's sidebar button is: its file explorer
        // (FilePaneView.explorerShown), lit while it shows, sliding in or out
        // (toggleExplorer). Never left out for a narrow header (fileFit).
        BrowserButton {
            id: fileFilesButton
            readonly property bool shown: !!splitPaneRoot.fileView && splitPaneRoot.fileView.explorerShown
            visible: !!splitPaneRoot.fileView
            anchors.left: parent.left
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            symbol: "sidebar.left"
            label: shown ? qsTr("Hide Files") : qsTr("Show Files")
            lit: shown
            dark: paneHeader.darkBackground
            onClicked: splitPaneRoot._fileButton(function(f) { f.toggleExplorer() })
            StyledToolTip {
                visible: fileFilesButton.hovered && !fileFilesButton.pressed
                delay: 700
                text: fileFilesButton.shown ? qsTr("Hide Files (⇧⌘E)") : qsTr("Show Files (⇧⌘E)")
            }
        }

        // A file pane's: its file's name, then a dot while it has changes not
        // saved; the name cut short in its middle before the buttons
        // (fileBar) give up any room. What the file is, its encoding, lines
        // and the rest, the pane's status bar shows (FilePaneView).
        Row {
            id: fileTitle
            readonly property real room: Math.max(0, fileBar.x - 8 - x)
            readonly property real dotRoom: fileDirtyDot.visible ? fileDirtyDot.width + spacing : 0
            visible: !!splitPaneRoot.fileView
            anchors.left: fileFilesButton.right
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Text {
                id: fileTitleName
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, Math.min(implicitWidth, fileTitle.room - fileTitle.dotRoom))
                textFormat: Text.PlainText
                text: splitPaneRoot.paneHeaderTitle
                elide: Text.ElideMiddle
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: paneHeader.textColor
                opacity: splitPaneRoot.isFocused || paneHeaderMouse.containsMouse ? 1.0 : 0.7
            }
            Rectangle {
                id: fileDirtyDot
                visible: !!splitPaneRoot.fileView && splitPaneRoot.fileView.modified
                anchors.verticalCenter: parent.verticalCenter
                width: 7
                height: 7
                radius: 3.5
                color: paneHeader.textColor
                opacity: 0.75
                Accessible.role: Accessible.Indicator
                Accessible.name: qsTr("Edited")
            }
        }

        // Which of a file pane's header buttons it shows: those that apply to
        // the file, while they fit beside the name's kept width (its first
        // 96 pixels, and the dot); else as many as fit, the others given up
        // in this order: Background, Share, Open, Show Preview, Save, which
        // the menu (TerminalTabs.showFileMenu) has as well. The menu's button
        // stays, and Show Files at the left (fileFilesButton).
        QtObject {
            id: fileFit
            // Kept the longest first.
            readonly property var order: [fileSaveButton, filePreviewButton, fileOpenButton,
                                          fileShareButton, fileBackgroundButton]
            readonly property real keptWidth: Math.min(fileTitleName.implicitWidth, 96) + fileTitle.dotRoom
            readonly property real room: paneHeaderGlyphs.x - fileBar.anchors.rightMargin
                                         - fileTitle.x - keptWidth - 8
            /// How many of those that apply are shown: each button and the
            /// menu's take a button's width, with the gaps between them.
            readonly property int kept: {
                var applies = 0
                for (var i = 0; i < order.length; i++)
                    if (order[i].applies) applies++
                var step = fileMoreButton.width + fileBar.spacing
                return Math.max(0, Math.min(applies, Math.floor((room - fileMoreButton.width) / step)))
            }
            /// Whether `button` is among those kept.
            function shows(button) {
                var n = 0
                for (var i = 0; i < order.length; i++) {
                    if (!order[i].applies) continue
                    if (order[i] === button) return n < kept
                    n++
                }
                return false
            }
        }

        // A file pane's buttons, at the right: Open, which asks for another
        // file to show here; Save, while the file is text, enabled while it
        // has changes not saved or is new; Share, the share menu for the file
        // as it is on disk, faint while it is on none (a new file not saved);
        // the text's background, while it is text; Show Preview or Show
        // Source, for an SVG or HTML file; and its menu
        // (TerminalTabs.showFileMenu), with the rest. Those a narrow header
        // leaves out (fileFit) are in the menu. Above the header's MouseArea,
        // so it gets its own clicks.
        Row {
            id: fileBar
            visible: !!splitPaneRoot.fileView
            anchors.right: paneHeaderGlyphs.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            // The open panel, once the click is done, as Save's; the edits of
            // the file shown saved or let go first (FilePaneView.chooseAndOpen).
            BrowserButton {
                id: fileOpenButton
                readonly property bool applies: !!splitPaneRoot.fileView
                visible: applies && fileFit.shows(fileOpenButton)
                anchors.verticalCenter: parent.verticalCenter
                symbol: "folder"
                label: qsTr("Open")
                dark: paneHeader.darkBackground
                onClicked: splitPaneRoot._fileButton(function(f) { Qt.callLater(function() { f.chooseAndOpen() }) })
                StyledToolTip {
                    visible: fileOpenButton.hovered && !fileOpenButton.pressed
                    delay: 700
                    text: fileOpenButton.label
                }
            }
            // A 3.5" diskette (SFSymbolProvider draws it: SF Symbols has none).
            BrowserButton {
                id: fileSaveButton
                readonly property bool applies: !!splitPaneRoot.fileView && splitPaneRoot.fileView.editable
                visible: applies && fileFit.shows(fileSaveButton)
                anchors.verticalCenter: parent.verticalCenter
                symbol: "crtplus.floppydisk"
                label: qsTr("Save")
                dark: paneHeader.darkBackground
                enabled: !!splitPaneRoot.fileView
                         && (splitPaneRoot.fileView.modified || splitPaneRoot.fileView.path === "")
                // Once the click is done: Save As's panel runs a nested
                // event loop.
                onClicked: splitPaneRoot._fileButton(function(f) { Qt.callLater(function() { f.save() }) })
                StyledToolTip {
                    visible: fileSaveButton.hovered && !fileSaveButton.pressed
                    delay: 700
                    text: fileSaveButton.label
                }
            }
            // The file as saved, edits not saved left out: a new file not
            // saved yet has none to share (ShareHelper shares files and
            // addresses).
            BrowserButton {
                id: fileShareButton
                readonly property bool applies: !!splitPaneRoot.fileView
                visible: applies && fileFit.shows(fileShareButton)
                anchors.verticalCenter: parent.verticalCenter
                symbol: "square.and.arrow.up"
                label: qsTr("Share")
                dark: paneHeader.darkBackground
                enabled: !!splitPaneRoot.fileView && splitPaneRoot.fileView.path !== ""
                onClicked: splitPaneRoot._fileButton(function(f) {
                    shareHelper.shareFile(f.path, fileShareButton, fileShareButton.width / 2, fileShareButton.height)
                })
                StyledToolTip {
                    visible: fileShareButton.hovered && !fileShareButton.pressed
                    delay: 700
                    text: fileShareButton.label
                }
            }
            // The text's background, as its symbol shows (Utils.fileBackgrounds):
            // a menu of them, the file's own from then on, while the app runs
            // (TerminalTabs.showFileBackgroundMenu).
            BrowserButton {
                id: fileBackgroundButton
                readonly property bool applies: !!splitPaneRoot.fileView && splitPaneRoot.fileView.kind === "text"
                readonly property var _choice: Utils.fileBackgrounds[splitPaneRoot.fileView
                                                                     ? splitPaneRoot.fileView.backgroundChoice
                                                                     : "profile"] || Utils.fileBackgrounds["profile"]
                visible: applies && fileFit.shows(fileBackgroundButton)
                anchors.verticalCenter: parent.verticalCenter
                symbol: _choice.symbol
                label: qsTr("Background: %1").arg(_choice.name)
                dark: paneHeader.darkBackground
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    terminalTabs.showFileBackgroundMenu(fileBackgroundButton, splitPaneRoot)
                }
                StyledToolTip {
                    visible: fileBackgroundButton.hovered && !fileBackgroundButton.pressed
                    delay: 700
                    text: fileBackgroundButton.label
                }
            }
            BrowserButton {
                id: filePreviewButton
                readonly property bool shown: !!splitPaneRoot.fileView && splitPaneRoot.fileView.previewShown
                readonly property bool applies: !!splitPaneRoot.fileView && splitPaneRoot.fileView.canPreview
                visible: applies && fileFit.shows(filePreviewButton)
                anchors.verticalCenter: parent.verticalCenter
                symbol: shown ? "chevron.left.forwardslash.chevron.right" : "eye"
                label: shown ? qsTr("Show Source") : qsTr("Show Preview")
                dark: paneHeader.darkBackground
                onClicked: splitPaneRoot._fileButton(function(f) { f.togglePreview() })
                StyledToolTip {
                    visible: filePreviewButton.hovered && !filePreviewButton.pressed
                    delay: 700
                    text: filePreviewButton.label
                }
            }
            BrowserButton {
                id: fileMoreButton
                anchors.verticalCenter: parent.verticalCenter
                symbol: "ellipsis"
                label: qsTr("More")
                dark: paneHeader.darkBackground
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    terminalTabs.showFileMenu(fileMoreButton, splitPaneRoot)
                }
                StyledToolTip {
                    visible: fileMoreButton.hovered && !fileMoreButton.pressed
                    delay: 700
                    text: fileMoreButton.label
                }
            }
        }

        // A browser pane's toolbar, laid out as a browser's: back, forward,
        // reload (stop while the page loads), with a home page set, home,
        // then history and bookmarks, then a rounded address field, which
        // Return opens. Above the header's MouseArea, so it gets its own
        // clicks.
        Row {
            id: browserNav
            visible: !!splitPaneRoot.browser
            anchors.left: parent.left
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            BrowserButton {
                symbol: "chevron.left"
                label: qsTr("Back")
                dark: paneHeader.darkBackground
                enabled: !!splitPaneRoot.browser && splitPaneRoot.browser.canGoBack
                onClicked: splitPaneRoot._browserButton(function(b) { b.goBack() })
            }
            BrowserButton {
                symbol: "chevron.right"
                label: qsTr("Forward")
                dark: paneHeader.darkBackground
                enabled: !!splitPaneRoot.browser && splitPaneRoot.browser.canGoForward
                onClicked: splitPaneRoot._browserButton(function(b) { b.goForward() })
            }
            BrowserButton {
                readonly property bool loading: !!splitPaneRoot.browser && splitPaneRoot.browser.loading
                symbol: loading ? "xmark" : "arrow.clockwise"
                label: loading ? qsTr("Stop") : qsTr("Reload")
                dark: paneHeader.darkBackground
                enabled: !!splitPaneRoot.browser
                onClicked: splitPaneRoot._browserButton(function(b) { if (b.loading) b.stop(); else b.reload() })
            }
            // Settings > Web > Home Page; without one, the start page
            // (BrowserStartPage), at about:blank, which Back leaves.
            BrowserButton {
                symbol: "house"
                label: qsTr("Home")
                dark: paneHeader.darkBackground
                enabled: !!splitPaneRoot.browser
                onClicked: splitPaneRoot.openBrowserAddress(appSettings.webHomePage || "about:blank")
            }
            // The pages opened last and the bookmarks, in menus with the other
            // browser menus (TerminalTabs).
            BrowserButton {
                id: historyButton
                symbol: "clock"
                label: qsTr("History")
                dark: paneHeader.darkBackground
                enabled: !!splitPaneRoot.browser
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    terminalTabs.showHistoryMenu(historyButton, splitPaneRoot)
                }
            }
            BrowserButton {
                id: bookmarksButton
                symbol: "book"
                label: qsTr("Bookmarks")
                dark: paneHeader.darkBackground
                enabled: !!splitPaneRoot.browser
                onClicked: {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    terminalTabs.showBookmarksMenu(bookmarksButton, splitPaneRoot)
                }
            }
        }

        Rectangle {
            id: addressBox
            visible: !!splitPaneRoot.browser
            anchors.left: browserNav.right
            anchors.leftMargin: 8
            anchors.right: paneHeaderGlyphs.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            height: 28
            radius: 9
            readonly property bool dark: paneHeader.darkBackground
            color: dark ? "#1c1c1d" : "#ececef"
            // Red while the address in it could not be opened; the accent's
            // ring while it is typed in.
            border.width: addressInput.activeFocus || splitPaneRoot._browserError !== "" ? 2 : 0
            border.color: splitPaneRoot._browserError !== "" ? "#FF3B30" : "#0a84ff"

            // The site button, as a browser's: its menu tells whether the
            // connection is secure and offers what can be done about the site.
            Item {
                id: addressSiteGlyph
                anchors.left: parent.left
                anchors.leftMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                width: 22
                height: 22
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Site Settings")
                Rectangle {
                    anchors.fill: parent
                    radius: 6
                    color: addressBox.dark ? "#ffffff" : "#000000"
                    opacity: siteMouse.pressed ? 0.16 : siteMouse.containsMouse ? 0.09 : 0
                }
                Image {
                    anchors.centerIn: parent
                    source: "image://sfsymbol/switch.2?size=14&mono=1&dark=" + (addressBox.dark ? "1" : "0")
                    sourceSize: Qt.size(28, 28)
                    width: 14
                    height: 14
                    fillMode: Image.PreserveAspectFit
                    opacity: siteMouse.containsMouse ? 1.0 : 0.7
                    scale: siteMouse.containsMouse ? Utils.toolbarGlyphHoverScale : 1
                    Behavior on scale { HoverGrowth {} }
                }
                MouseArea {
                    id: siteMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                        terminalTabs.showSiteMenu(addressSiteGlyph,
                                                  splitPaneRoot.browser ? splitPaneRoot.browser.address : "")
                    }
                }
            }

            TextInput {
                id: addressInput
                anchors.left: addressSiteGlyph.right
                anchors.leftMargin: 6
                anchors.right: addressErrorText.visible ? addressErrorText.left
                             : addressFillButton.visible ? addressFillButton.left : parent.right
                anchors.rightMargin: !addressErrorText.visible && addressFillButton.visible ? 4 : 10
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                font.pixelSize: 13
                color: paneHeader.textColor
                selectionColor: addressBox.dark ? "#3f638b" : "#b3d7ff"
                selectedTextColor: paneHeader.textColor
                selectByMouse: true
                Accessible.role: Accessible.EditableText
                Accessible.name: qsTr("Address")
                // The page's address, shown while nothing is being typed in:
                // without "https://", "www." and a lone trailing "/", as a
                // browser shows it, and the bookmarks manager's and the help's
                // as their names. Typing in starts from the whole address.
                // None for the start page: the field is empty, with its
                // placeholder.
                readonly property string pageUrl: splitPaneRoot.browser && !splitPaneRoot.browser.startPageShown
                                                  ? splitPaneRoot.browser.address : ""
                readonly property string shownUrl: Utils.pageLabel(pageUrl, !!splitPaneRoot.browser
                                                                            && splitPaneRoot.browser.bookmarksShown)
                onShownUrlChanged: if (!activeFocus && !_menuUp) text = shownUrl
                Component.onCompleted: text = shownUrl
                // Set while the address menu (TerminalTabs showAddressMenu) is
                // up over the field as it is typed in. The menu has the
                // keyboard until it closes, then gives it back: what was typed
                // and chosen stays meanwhile, as in a browser (a popup taking
                // the keyboard leaves a TextInput's selection).
                property bool _menuUp: false
                /// The address menu closed: typing goes on, unless the
                /// keyboard went elsewhere.
                function menuClosed() {
                    if (!_menuUp) return
                    _menuUp = false
                    if (!activeFocus) {
                        _dropCompletion()
                        text = shownUrl
                    }
                }
                // Inline completion, as a browser's: a key typed at the end of
                // the field adds the rest of an address opened or bookmarked
                // before (BrowsingStore.completion), selected, so that the
                // next key types over it. Return opens that address; Escape,
                // Backspace and Delete take the rest away. `_typed` is what
                // the person typed, `_completedText` the field's text with
                // the rest, and `_completedUrl` the address it opens.
                property string _typed: ""
                property string _completedText: ""
                property string _completedUrl: ""
                // The key typed last takes text away: nothing is completed.
                property bool _deleting: false
                function _dropCompletion() {
                    _typed = ""
                    _completedText = ""
                    _completedUrl = ""
                }
                Keys.onPressed: function(event) {
                    _deleting = event.key === Qt.Key_Backspace || event.key === Qt.Key_Delete
                                || event.matches(StandardKey.Cut)
                    // The pane's expand keys (Shift+Cmd+Return, with Option,
                    // Control or neither) reach the field only where they do
                    // not apply, and then do nothing: Return with them would
                    // open the address, as Return does.
                    var mods = event.modifiers & (Qt.ShiftModifier | Qt.ControlModifier
                                                  | Qt.AltModifier | Qt.MetaModifier)
                    if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                            && (mods === (Qt.ShiftModifier | Qt.MetaModifier)
                                || mods === (Qt.ShiftModifier | Qt.AltModifier | Qt.MetaModifier)
                                || mods === (Qt.ShiftModifier | Qt.ControlModifier | Qt.MetaModifier))) {
                        event.accepted = true
                        return
                    }
                    event.accepted = false
                }
                onTextEdited: {
                    _dropCompletion()
                    _typed = text
                    // Only at the end of the field, as it is typed.
                    if (_deleting || inputMethodComposing || selectedText !== "" || cursorPosition !== text.length)
                        return
                    var c = browsingStore.completion(text)
                    if (!c) return
                    _completedText = c.text
                    _completedUrl = c.url
                    text = c.text
                    select(_typed.length, text.length)
                }
                onActiveFocusChanged: {
                    if (_menuUp) return
                    _dropCompletion()
                    if (activeFocus) {
                        text = pageUrl
                        // All of it, to type over; once the click that
                        // focused it has placed the cursor.
                        Qt.callLater(addressInput.selectAll)
                        splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    } else {
                        text = shownUrl
                    }
                }
                onAccepted: {
                    // The address completed, while the field still reads it;
                    // else text that is no address is searched for.
                    var url = _completedUrl !== "" && text === _completedText ? _completedUrl
                            : Utils.browserUrl(text, appSettings.webSearchEngine)
                    if (url === "" || !splitPaneRoot.browser) return
                    terminalTabs.rememberBrowserPort(url)
                    splitPaneRoot.browser.openAddress(url)
                    // The keyboard goes to the page. The field keeps the address
                    // asked for until the page opens it, or turns red.
                    splitPaneRoot.browser.forceActiveFocus()
                    text = url
                }
                Keys.onEscapePressed: {
                    // A completion goes first, leaving what was typed.
                    if (_completedText !== "" && text === _completedText) {
                        text = _typed
                        cursorPosition = text.length
                        _dropCompletion()
                        return
                    }
                    text = shownUrl
                    if (splitPaneRoot.browser) splitPaneRoot.browser.forceActiveFocus()
                }
            }
            // What an empty field is for, as a browser's says.
            Text {
                anchors.fill: addressInput
                verticalAlignment: Text.AlignVCenter
                visible: addressInput.text === "" && !addressInput.inputMethodComposing
                textFormat: Text.PlainText
                text: qsTr("Search or enter address")
                elide: Text.ElideRight
                font.pixelSize: addressInput.font.pixelSize
                color: paneHeader.textColor
                opacity: 0.45
            }
            // A right click in the field opens its menu (TerminalTabs
            // showAddressMenu) as it is pressed, as a terminal's does. The
            // right button alone: the field keeps every other click, and its
            // text chosen, which the menu's Copy takes.
            MouseArea {
                anchors.fill: addressInput
                acceptedButtons: Qt.RightButton
                onPressed: function(mouse) {
                    splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                    terminalTabs.showAddressMenu(splitPaneRoot, addressInput, mouse.x, mouse.y)
                }
            }

            // Why the page could not be opened, at the field's end.
            Text {
                id: addressErrorText
                visible: splitPaneRoot._browserError !== ""
                anchors.right: addressFillButton.visible ? addressFillButton.left : parent.right
                anchors.rightMargin: addressFillButton.visible ? 4 : 10
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Math.round(addressBox.width * 0.45))
                textFormat: Text.PlainText
                text: splitPaneRoot._browserError
                elide: Text.ElideRight
                font.pixelSize: 12
                color: "#FF3B30"
            }

            // The person's saved passwords for the page, as Edit > AutoFill >
            // Passwords… offers them, at the field's end: shown while the page
            // has a field to sign in with. One in a frame of another host is
            // named by it, as the address does not tell where the password
            // would go; of a long name its end, which says whose it is.
            BrowserButton {
                id: addressFillButton
                readonly property string host: splitPaneRoot.browser ? splitPaneRoot.browser.loginFrameHost : ""
                visible: !!splitPaneRoot.browser && splitPaneRoot.browser.loginFieldShown
                         && splitPaneRoot.browser.canFillPasswords
                anchors.right: parent.right
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                width: 22
                height: 22
                symbol: "key.fill"
                symbolSize: 14
                label: host === "" ? qsTr("Fill Password")
                                   : qsTr("Fill Password for %1").arg(host.length > 60 ? "…" + host.slice(-60) : host)
                dark: addressBox.dark
                onClicked: splitPaneRoot._browserButton(function(b) { b.fillPasswords() })
                StyledToolTip {
                    visible: addressFillButton.hovered && !addressFillButton.pressed
                    delay: 700
                    textFormat: Text.PlainText
                    text: addressFillButton.label
                }
            }
        }

        // Edit > Copy and Paste, should the menu take ⌘C and ⌘V before the
        // field does, as a terminal's do (PreprocessedTerminal).
        Connections {
            target: addressInput.activeFocus ? copyAction : null
            function onTriggered() { addressInput.copy() }
        }
        Connections {
            target: addressInput.activeFocus ? pasteAction : null
            function onTriggered() { addressInput.paste() }
        }
    }

    // A simulator pane's footer, under its screen, drawn as its header is.
    // At its left, how the screen is zoomed (simulatorComponent's zoom),
    // the mode in use lit: to fit the pane, one point of the device to a
    // point of the Mac's screen, or one pixel of the device to a pixel of
    // the Mac's screen; then, set apart by a line, the device's own
    // controls, spread evenly over the rest of it. In a pane too narrow for
    // them all, those that do not fit are cut off at its right. Below the
    // dim overlay and the focus border, which cover it as they cover the
    // header.
    Rectangle {
        id: simulatorFooter
        visible: splitPaneRoot.simulatorFooterHeight > 0
        // At the bottom of where the pane is drawn while it slides or grows.
        anchors.left: paneArea.left
        anchors.right: paneArea.right
        anchors.bottom: paneArea.bottom
        height: splitPaneRoot.simulatorFooterHeight
        z: 99
        clip: true
        color: paneHeader.barColor
        // A click beside its buttons focuses the pane, as the header's does;
        // a right click, there or on a button, opens the pane's menu
        // (openPaneMenu), the buttons taking the left button alone.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: function(mouse) {
                if (mouse.button === Qt.RightButton) splitPaneRoot.openPaneMenu(this, mouse.x, mouse.y)
            }
            onClicked: function(mouse) {
                if (mouse.button === Qt.LeftButton) splitPaneRoot._rootPane().focusPane(splitPaneRoot)
            }
        }
        Row {
            id: simulatorZoomBar
            visible: !!splitPaneRoot.simulator
            x: 4
            anchors.verticalCenter: parent.verticalCenter
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Repeater {
                    model: [{ zoom: "fit", symbol: "aspectratio", label: qsTr("Zoom: Fit") },
                            { zoom: "point", symbol: "1.magnifyingglass", label: qsTr("Zoom: Point Accurate") },
                            { zoom: "pixel", symbol: "squareshape.split.3x3", label: qsTr("Zoom: Pixel Accurate") }]
                    BrowserButton {
                        id: zoomButton
                        required property var modelData
                        width: 24
                        height: 24
                        symbol: modelData.symbol
                        symbolSize: 14
                        label: modelData.label
                        dark: paneHeader.darkBackground
                        lit: !!splitPaneRoot.simulator && splitPaneRoot.simulator.zoom === modelData.zoom
                        Accessible.checkable: true
                        Accessible.checked: lit
                        onClicked: {
                            splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                            if (splitPaneRoot.simulator) splitPaneRoot.simulator.zoom = modelData.zoom
                        }
                        StyledToolTip {
                            visible: zoomButton.hovered && !zoomButton.pressed
                            delay: 700
                            text: zoomButton.label
                        }
                    }
                }
            }
            // Set apart from the controls by a line.
            Item {
                anchors.verticalCenter: parent.verticalCenter
                width: 17
                height: 16
                Rectangle {
                    anchors.centerIn: parent
                    width: 1
                    height: parent.height
                    color: paneHeader.textColor
                    opacity: 0.2
                }
            }
        }
        // The device's own controls (simulatorComponent's control()), each
        // in the middle of an equal share of the footer after the line, and
        // for a device with a hinge, Fold, Half Open and Open after them,
        // the one it was set to lit (none while the device does not say:
        // opened some other way). Faint while its screen is not up. One the
        // device does not take says so in the header for a few seconds,
        // `failed` its words. Volume Up, Volume Down and Shake are in the
        // header.
        Item {
            id: simulatorDeviceButtons
            visible: !!splitPaneRoot.simulator
            readonly property bool foldable: !!splitPaneRoot.simulator && splitPaneRoot.simulator.foldable
            readonly property var controls: [{ control: "home", symbol: "house", label: qsTr("Home"),
                                               failed: qsTr("Home Failed") },
                                             { control: "lock", symbol: "lock", label: qsTr("Lock"),
                                               failed: qsTr("Lock Failed") },
                                             { control: "rotateLeft", symbol: "rotate.left", label: qsTr("Rotate Left"),
                                               failed: qsTr("Rotate Failed") },
                                             { control: "rotateRight", symbol: "rotate.right", label: qsTr("Rotate Right"),
                                               failed: qsTr("Rotate Failed") },
                                             { control: "appSwitcher", symbol: "rectangle.stack", label: qsTr("App Switcher"),
                                               failed: qsTr("App Switcher Failed") }]
                .concat(foldable ? [{ control: "fold", symbol: "rectangle.portrait", label: qsTr("Fold"),
                                      failed: qsTr("Fold Failed"), posture: SimulatorView.Folded },
                                    { control: "halfOpen", symbol: "book", label: qsTr("Half Open"),
                                      failed: qsTr("Half Open Failed"), posture: SimulatorView.HalfOpen },
                                    { control: "open", symbol: "rectangle.split.2x1", label: qsTr("Open"),
                                      failed: qsTr("Open Failed"), posture: SimulatorView.Open }] : [])
            // Never less than a button and the gap after it.
            readonly property real share: Math.max(26, width / controls.length)
            anchors.left: simulatorZoomBar.right
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            height: 24
            Repeater {
                model: simulatorDeviceButtons.controls
                BrowserButton {
                    id: deviceButton
                    required property var modelData
                    required property int index
                    readonly property bool isPosture: modelData.posture !== undefined
                    x: Math.round((index + 0.5) * simulatorDeviceButtons.share - width / 2)
                    width: 24
                    height: 24
                    symbol: modelData.symbol
                    symbolSize: 14
                    label: modelData.label
                    dark: paneHeader.darkBackground
                    lit: isPosture && !!splitPaneRoot.simulator && splitPaneRoot.simulator.posture === modelData.posture
                    enabled: !!splitPaneRoot.simulator && splitPaneRoot.simulator.canControl
                    Accessible.checkable: isPosture
                    Accessible.checked: lit
                    onClicked: {
                        splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                        if (splitPaneRoot.simulator)
                            splitPaneRoot.simulator.control(modelData.control, modelData.failed)
                    }
                    StyledToolTip {
                        visible: deviceButton.hovered && !deviceButton.pressed
                        delay: 700
                        text: deviceButton.label
                    }
                }
            }
        }
        // An Android pane's: the device's own controls (androidComponent's
        // control()), in a simulator pane's order (simulatorDeviceButtons),
        // Back before them, as Android has it first: Back, Home and Recents
        // drawn as Android draws them. Each in the middle of an equal share
        // of the footer, faint while its screen is not up. One the device
        // does not take says so in the header for a few seconds, `failed`
        // its words. Volume Up and Volume Down are in the header.
        Item {
            id: androidDeviceButtons
            visible: !!splitPaneRoot.android
            readonly property var controls: [{ control: "back", symbol: "arrowtriangle.backward",
                                               label: qsTr("Back"), failed: qsTr("Back Failed") },
                                             { control: "home", symbol: "circle",
                                               label: qsTr("Home"), failed: qsTr("Home Failed") },
                                             { control: "lock", symbol: "lock", label: qsTr("Lock"),
                                               failed: qsTr("Lock Failed") },
                                             { control: "rotateLeft", symbol: "rotate.left", label: qsTr("Rotate Left"),
                                               failed: qsTr("Rotate Failed") },
                                             { control: "rotateRight", symbol: "rotate.right", label: qsTr("Rotate Right"),
                                               failed: qsTr("Rotate Failed") },
                                             { control: "recents", symbol: "square",
                                               label: qsTr("Recents"), failed: qsTr("Recents Failed") }]
            // Never less than a button and the gap after it.
            readonly property real share: Math.max(26, width / controls.length)
            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            height: 24
            Repeater {
                model: androidDeviceButtons.controls
                BrowserButton {
                    id: androidButton
                    required property var modelData
                    required property int index
                    x: Math.round((index + 0.5) * androidDeviceButtons.share - width / 2)
                    width: 24
                    height: 24
                    symbol: modelData.symbol
                    symbolSize: 14
                    label: modelData.label
                    dark: paneHeader.darkBackground
                    enabled: !!splitPaneRoot.android && splitPaneRoot.android.canControl
                    onClicked: {
                        splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                        if (splitPaneRoot.android)
                            splitPaneRoot.android.control(modelData.control, modelData.failed)
                    }
                    StyledToolTip {
                        visible: androidButton.hovered && !androidButton.pressed
                        delay: 700
                        text: androidButton.label
                    }
                }
            }
        }
    }

    // A button of the pinned replies' list (panePinsPopup): its words, a
    // tint behind them while the pointer is over it or it has the keyboard.
    component PinsButton: Rectangle {
        id: pinsButton
        property string text
        property color textColor
        property color hoverColor
        property color edgeColor
        signal clicked()
        width: pinsButtonText.implicitWidth + 16
        height: pinsButtonText.implicitHeight + 6
        radius: 5
        color: pinsButtonMouse.containsMouse || activeFocus ? hoverColor : "transparent"
        border.width: 1
        border.color: edgeColor
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: text
        Keys.onReturnPressed: clicked()
        Keys.onSpacePressed: clicked()
        Text {
            id: pinsButtonText
            anchors.centerIn: parent
            text: pinsButton.text
            textFormat: Text.PlainText
            color: pinsButton.textColor
            font.pointSize: 11
        }
        MouseArea {
            id: pinsButtonMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pinsButton.clicked()
        }
    }

    // A tooltip of a glyph of the pane header's (paneHeaderMouse): centered
    // on `glyph`, under the header, kept in the window by its margins
    // (Fusion's). Fusion centers a ToolTip on its parent, above it: on the
    // header's MouseArea, which fills the header, that is the middle of the
    // whole header, far from a glyph at its end, and over the tab strip. The
    // glyphs are centered on the header's height, so its bottom is
    // (headerHeight + glyph.height) / 2 below a glyph's top.
    component HeaderGlyphTip: StyledToolTip {
        required property Item glyph
        required property real headerHeight
        parent: glyph
        y: (headerHeight + glyph.height) / 2 + 3
        delay: 500
    }
    // A glyph of the pane header that grows while the pointer is over it
    // (`hovered`), from its centre, its place in the header kept: an SF
    // Symbol `pointSize` points high, in the header's grey for a light or
    // `dark` header, or in `tint` (hex digits) for one that is on. While it
    // is larger than at rest, it is drawn from the symbol rendered at the
    // size it grows to, so it is as sharp there as at rest; at rest, from its
    // own size again. The header's hit test maps the pointer into the glyph,
    // so the part it answers to grows with it.
    component HeaderGlyph: Image {
        id: headerGlyph
        property string symbol
        property int pointSize: 11
        property bool dark: false
        property string tint: ""
        property bool hovered: false
        readonly property int _drawnSize: hovered || scale > 1 ? Math.ceil(pointSize * Utils.headerGlyphHoverScale)
                                                              : pointSize
        source: "image://sfsymbol/" + symbol + "?size=" + _drawnSize + "&mono=1"
                + (tint !== "" ? "&color=" + tint : "&dark=" + (dark ? "1" : "0"))
        sourceSize: Qt.size(_drawnSize * 2, _drawnSize * 2)
        width: pointSize
        height: pointSize
        fillMode: Image.PreserveAspectFit
        scale: hovered ? Utils.headerGlyphHoverScale : 1
        Behavior on scale { HoverGrowth {} }
    }

    // How a glyph of a header grows under the pointer, and shrinks back.
    component HoverGrowth: NumberAnimation {
        duration: 140
        easing.type: Easing.OutCubic
    }

    // A pane header's wide expand glyph (`horizontal`), or its tall one,
    // drawn as wide's on end. Shown while it is expanded that way (`on`,
    // from `shownMode`: its pane's expandedMode) or while that way applies
    // (`applies`), lit in `litTint` while on. With Option, Command or both
    // held over it (`stepKeys`: the header's), it shows what a click does
    // then: an arrow, left or up, right or down, for a step that way
    // (_expandStepTo), faint where it does nothing (`canStart`, `canEnd`);
    // or the inward triangles, for back in its place however it is
    // expanded, faint while it is not.
    component ExpandGlyph: HeaderGlyph {
        property bool horizontal: true
        property string shownMode: ""
        property bool applies: false
        property bool canStart: false
        property bool canEnd: false
        property int stepKeys: 0
        property string litTint: ""
        readonly property bool on: shownMode === (horizontal ? "wide" : "tall") || shownMode === "both"
        // The keys held while the pointer is over it, else 0.
        readonly property int keys: hovered ? stepKeys : 0
        readonly property bool can: keys === Utils.expandStepOption ? canStart
                                  : keys === Utils.expandStepCommand ? canEnd
                                  : keys !== Utils.expandStepBoth || shownMode !== ""
        readonly property bool inward: keys === Utils.expandStepBoth || (keys === 0 && on)
        visible: on || applies
        symbol: keys === Utils.expandStepOption ? (horizontal ? "arrow.left" : "arrow.up")
              : keys === Utils.expandStepCommand ? (horizontal ? "arrow.right" : "arrow.down")
              : inward ? "arrowtriangle.right.fill.and.line.vertical.and.arrowtriangle.left.fill"
              : horizontal ? "arrow.left.and.right" : "arrow.up.and.down"
        rotation: inward && !horizontal ? 90 : 0
        pointSize: 13
        tint: on && can ? litTint : ""
        opacity: !can ? Utils.disabledOpacity : on || hovered ? 1.0 : 0.6
    }

    // A browser pane's toolbar button: an SF Symbol in a round hover spot,
    // larger while the pointer is over it, as HeaderGlyph is, faint while it
    // can do nothing. A disabled one leaves its clicks to the
    // header (focus the pane). `lit` draws the symbol in the system's blue,
    // as for a mode that is on, as the window bar's buttons do (TitleBar).
    component BrowserButton: Item {
        id: button
        property string symbol
        property string label
        property bool dark: true
        property bool lit: false
        // The symbol's size in points: smaller in the address field.
        property int symbolSize: 16
        // The pointer over it, and the button held down: for a tooltip.
        readonly property bool hovered: buttonMouse.containsMouse
        readonly property bool pressed: buttonMouse.pressed
        signal clicked()
        width: 28
        height: 28
        Accessible.role: Accessible.Button
        Accessible.name: label
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: button.dark ? "#ffffff" : "#000000"
            opacity: !button.enabled ? 0 : button.pressed ? 0.16 : button.hovered ? 0.09 : 0
        }
        // How large its symbol is drawn, and the size it is rendered at then
        // (HeaderGlyph).
        property real symbolScale: enabled && hovered ? Utils.toolbarGlyphHoverScale : 1
        Behavior on symbolScale { HoverGrowth {} }
        readonly property int _drawnSize: (enabled && hovered) || symbolScale > 1
                                          ? Math.ceil(symbolSize * Utils.toolbarGlyphHoverScale) : symbolSize
        // Its symbol, lit or not. A change of either, once it is shown,
        // cross-faded from what it was (as Background's symbol changing, or
        // Show Files lit), at once with Reduce Motion.
        readonly property string symbolSource: "image://sfsymbol/" + button.symbol + "?mono=1"
                                               + (button.lit ? "&color=" + (button.dark ? "0a84ff" : "007aff")
                                                             : "&dark=" + (button.dark ? "1" : "0"))
        property string shownSource: ""
        property string fadingSource: ""
        property real symbolChange: 1
        onSymbolSourceChanged: {
            if (shownSource !== "" && shownSource !== symbolSource && !filePanes.reducesMotion()) {
                fadingSource = shownSource
                symbolFade.restart()
            }
            shownSource = symbolSource
        }
        Component.onCompleted: shownSource = symbolSource
        NumberAnimation {
            id: symbolFade
            target: button
            property: "symbolChange"
            from: 0
            to: 1
            duration: 150
            easing.type: Easing.InOutQuad
        }
        Image {
            anchors.centerIn: parent
            source: button.symbolSource + "&size=" + button._drawnSize
            sourceSize: Qt.size(button._drawnSize * 2, button._drawnSize * 2)
            scale: button.symbolScale
            width: button.symbolSize
            height: button.symbolSize
            fillMode: Image.PreserveAspectFit
            opacity: (!button.enabled ? Utils.disabledOpacity : 0.9) * button.symbolChange
        }
        Image {
            visible: button.symbolChange < 1
            anchors.centerIn: parent
            source: button.fadingSource !== "" ? button.fadingSource + "&size=" + button._drawnSize : ""
            sourceSize: Qt.size(button._drawnSize * 2, button._drawnSize * 2)
            scale: button.symbolScale
            width: button.symbolSize
            height: button.symbolSize
            fillMode: Image.PreserveAspectFit
            opacity: (!button.enabled ? Utils.disabledOpacity : 0.9) * (1 - button.symbolChange)
        }
        MouseArea {
            id: buttonMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.clicked()
        }
    }

    // A toolbar button pressed: the page takes the keyboard, from the address
    // field too, and its pane the focus; then `act` runs on the page.
    function _browserButton(act) {
        if (!browser) return
        browser.forceActiveFocus()
        _rootPane().focusPane(splitPaneRoot)
        act(browser)
    }

    // A file pane's button pressed: its view takes the keyboard and its pane
    // the focus; then `act` runs on the view.
    function _fileButton(act) {
        if (!fileView) return
        fileView.forceActiveFocus()
        _rootPane().focusPane(splitPaneRoot)
        act(fileView)
    }

    /// Open `url` in this browser pane's page, as its Home button does, and
    /// its History and Bookmarks menus (TerminalTabs).
    function openBrowserAddress(url) {
        if (url) _browserButton(function(b) { b.openAddress(url) })
    }

    /// Open `url` in a new browser pane beside this one, as Split with
    /// Browser opens one (TerminalTabs.openBrowserSplit): the person's pane,
    /// focused. From the address field's menu (TerminalTabs), once it has
    /// closed: the pane may have gone, or been split, meanwhile.
    function openAddressInNewPane(url) {
        if (!url || !_alive || !isLeaf || terminalTabs._indexOfRootPane(_rootPane()) < 0) return
        if (split(Qt.Horizontal, { paneKind: "browser", url: url }))
            terminalTabs.broadcastAllTabMetadata()
    }

    /// Bookmarks > Manage… (TerminalTabs.showBookmarksMenu): `page`, this
    /// pane's web view, shows the bookmarks manager (NativeWebView's
    /// bookmarksPageUrl), where the bookmarks are opened and arranged
    /// (browserComponent's bookmarksHandler).
    function openBookmarksManager(page) {
        if (page) openBrowserAddress(page.bookmarksPageUrl)
    }

    // The pointer over this pane, for a hidden header. Passive: the terminal
    // still gets every move and click.
    HoverHandler {
        id: paneHover
        enabled: splitPaneRoot.paneHeaderVisible && !splitPaneRoot.paneHeaderShown
    }

    // A pane still on the Settings default follows it; one given its own dim
    // keeps that. The default moves in steps while its slider is dragged.
    Connections {
        target: appSettings
        enabled: splitPaneRoot.isLeaf
        function onUnfocusedPaneDimMoved(from, to) {
            if (Math.abs(splitPaneRoot.paneDim - from) < 1e-6)
                splitPaneRoot.paneDim = to
        }
    }
    // A browser, simulator or file pane with a frame Size or Radius of its
    // own takes Settings' again once that is changed, as a terminal pane
    // takes its profile's (ProfileSettings.paneFrameSize, paneScreenRadius).
    Connections {
        target: appSettings
        enabled: splitPaneRoot.isLeaf && (splitPaneRoot._panelFrameSize >= 0 || splitPaneRoot._panelFrameRadius >= 0)
        function onWebFrameSizeChanged() { if (splitPaneRoot.browser) splitPaneRoot._panelFrameSize = -1 }
        function onSimulatorFrameSizeChanged() {
            if (splitPaneRoot.simulator || splitPaneRoot.android) splitPaneRoot._panelFrameSize = -1
        }
        function onWebFrameRadiusChanged() { if (splitPaneRoot.browser) splitPaneRoot._panelFrameRadius = -1 }
        function onSimulatorFrameRadiusChanged() {
            if (splitPaneRoot.simulator || splitPaneRoot.android) splitPaneRoot._panelFrameRadius = -1
        }
        function onFileFrameSizeChanged() { if (splitPaneRoot.fileView) splitPaneRoot._panelFrameSize = -1 }
        function onFileFrameRadiusChanged() { if (splitPaneRoot.fileView) splitPaneRoot._panelFrameRadius = -1 }
    }

    function _validDim(v) { return typeof v === "number" && v >= 0 && v <= 0.8 }
    // A daemon session id: a lower-case uuid, as the daemon mints them.
    function _validSessionId(v) {
        return typeof v === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v)
    }

    // Dim unfocused panes with a dark overlay. How much of it shows, eased
    // when focusPane is asked to fade. Gone, as the window's dim is, while
    // the window is see-through (TerminalWindow.translucency): over the blur
    // it would darken the desktop showing through the pane too.
    property real _dimShown: isFocused ? 0 : 1
    property bool _easeDim: false
    Behavior on _dimShown {
        enabled: splitPaneRoot._easeDim
        NumberAnimation { duration: Utils.tabFadeDuration; easing.type: Easing.OutCubic }
    }
    // Over a browser pane, it covers the toolbar alone: the page is dimmed
    // by its own opacity (_browserOpacity), the frozen picture of it too, so
    // the overlay over it would dim that picture twice.
    Rectangle {
        anchors.fill: paneArea
        anchors.bottomMargin: splitPaneRoot.browser || splitPaneRoot.fileView
                              ? paneArea.height - splitPaneRoot.paneHeaderHeight : 0
        color: "black"
        opacity: splitPaneRoot.paneDim * splitPaneRoot._dimShown * (1 - terminalWindow.translucency)
        z: 100
        visible: splitPaneRoot.isLeaf && splitPaneRoot.parentSplitPane && splitPaneRoot._dimShown > 0
    }
    // What a browser pane's page is dimmed towards: it is drawn see-through
    // over this.
    Rectangle {
        anchors.fill: paneArea
        color: "black"
        z: -1
        visible: !!splitPaneRoot.browser || !!splitPaneRoot.fileView
    }
    // In the place of its page, screen or file while the Dashboard's window
    // shows it (contentAway), in the colors of a simulator pane.
    Rectangle {
        anchors.fill: paneFrame
        anchors.leftMargin: splitPaneRoot._paneFrameSide
        anchors.rightMargin: splitPaneRoot._paneFrameSide
        anchors.topMargin: splitPaneRoot._paneFrameTopBottom
        anchors.bottomMargin: splitPaneRoot._paneFrameTopBottom
        color: paneHeader.darkBackground ? "#1c1c1d" : "#ececef"
        visible: splitPaneRoot.contentAway
        Text {
            anchors.centerIn: parent
            width: Math.min(parent.width - 32, 360)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: qsTr("Shown in the Dashboard's window")
            font.pixelSize: 13
            color: paneHeader.textColor
            opacity: 0.7
        }
    }
    // The frame's borders and inner corners, which a browser pane's page or
    // a simulator pane's screen goes inside (browserComponent,
    // simulatorComponent): 0 for a terminal pane, whose frame is at Size 0.
    readonly property real _paneFrameSide: paneFrame.frameSide
    readonly property real _paneFrameTopBottom: paneFrame.frameTopBottom
    readonly property real _paneFrameRadius: paneFrame.innerRadius
    // Settings > Web > Web Frame: a frame round a browser pane's page, under
    // its toolbar and inside the focus border, where the page was; the page
    // goes inside it (browserComponent). Off at Size 0. The page is a native
    // view over the window, so the frame is never under it. The dim overlay
    // covers the toolbar alone: the frame is dimmed as the page is, by its
    // opacity over the black above.
    // Settings > Editor > Editor Frame: the same frame round a file pane's
    // view, under its header, the view inside it (fileComponent), a native
    // view as the page is.
    // Settings > Simulator > Simulator Frame: the same frame round a
    // simulator pane's screen, between its header and its footer, with the
    // screen inside it (simulatorComponent). The screen is drawn in the
    // scene, so the frame is drawn over the pane, on black as the page's is
    // (backingColor), which hides what is past its inner corners as the
    // page's are cut. The dim overlay covers it as it covers the rest of the
    // pane.
    PanelFrame {
        id: paneFrame
        // The focus border's width, which a pane in a split has.
        readonly property real _inset: splitPaneRoot.parentSplitPane ? 1 : 0
        // A simulator or Android pane's, a file pane's, else a browser
        // pane's: a pane shows one of them.
        readonly property bool _simulator: !!splitPaneRoot.simulator || !!splitPaneRoot.android
        readonly property bool _file: !!splitPaneRoot.fileView
        x: paneArea.x + _inset
        y: paneArea.y + splitPaneRoot.paneHeaderHeight
        width: paneArea.width - 2 * _inset
        // Down to a simulator pane's footer, which covers the focus border.
        height: paneArea.height - splitPaneRoot.paneHeaderHeight
                - (_simulator ? splitPaneRoot.simulatorFooterHeight : _inset)
        visible: !!splitPaneRoot.browser || _simulator || _file
        opacity: _simulator ? 1 : splitPaneRoot._browserOpacity
        z: _simulator ? 1 : 0
        // The pane's own Size, when it has one (paneFrameSize).
        frameSizeSetting: !splitPaneRoot.browser && !_simulator && !_file ? 0
                        : splitPaneRoot._panelFrameSize >= 0 ? splitPaneRoot._panelFrameSize
                        : _simulator ? appSettings.simulatorFrameSize
                        : _file ? appSettings.fileFrameSize : appSettings.webFrameSize
        topBottomSetting: _simulator ? appSettings.simulatorFrameTopBottom
                        : _file ? appSettings.fileFrameTopBottom : appSettings.webFrameTopBottom
        frameColor: _simulator ? appSettings.simulatorFrameColor || appSettings.defaultSimulatorFrameColor
                  : _file ? appSettings.fileFrameColor || appSettings.defaultFileFrameColor
                  : appSettings.webFrameColor || appSettings.defaultWebFrameColor
        shininessSetting: _simulator ? appSettings.simulatorFrameShininess
                        : _file ? appSettings.fileFrameShininess : appSettings.webFrameShininess
        solid: _simulator ? appSettings.simulatorFrameSolid
             : _file ? appSettings.fileFrameSolid : appSettings.webFrameSolid
        flat: _simulator ? appSettings.simulatorFrameFlat
            : _file ? appSettings.fileFrameFlat : appSettings.webFrameFlat
        panelColor: paneHeader.barColor
        panelDark: paneHeader.darkBackground
        // The page's corners are cut to its inner corners (browserComponent);
        // the screen's are hidden under them. The pane's own Radius, when it
        // has one (paneFrameRadius).
        radiusSetting: splitPaneRoot._panelFrameRadius >= 0 ? splitPaneRoot._panelFrameRadius
                     : _simulator ? appSettings.simulatorFrameRadius
                     : _file ? appSettings.fileFrameRadius : appSettings.webFrameRadius
        backingColor: _simulator ? "black" : "transparent"
    }

    // A right click on paneFrame's borders, and, in a simulator or Android
    // pane, on the room around the device, inside them: the pane's menu
    // (openPaneMenu). Not on the device (its body, deviceBody, and screen),
    // whose screen takes no right click, nor inside a page's or a file's
    // frame, where the page or the editor is, a native view over the window
    // that takes it before this does: a press there goes on to what is
    // under. Over the content, which takes the left button: the right one
    // alone, and the wheel goes on.
    MouseArea {
        id: paneFrameMenu
        objectName: "paneFrameMenu"
        x: paneFrame.x
        y: paneFrame.y
        width: paneFrame.width
        height: paneFrame.height
        z: paneFrame.z
        enabled: paneFrame.visible
        acceptedButtons: Qt.RightButton
        function _takes(px, py) {
            var side = paneFrame.frameSide, ends = paneFrame.frameTopBottom
            var inside = px >= side && px < width - side && py >= ends && py < height - ends
            if (!inside) return true
            var content = splitPaneRoot.simulator || splitPaneRoot.android
            if (!content || !content.deviceBody) return false
            var body = content.deviceBody
            if (!body.visible) return true
            var p = body.mapFromItem(paneFrameMenu, px, py)
            return !(p.x >= 0 && p.y >= 0 && p.x < body.width && p.y < body.height)
        }
        onPressed: function(mouse) {
            if (!_takes(mouse.x, mouse.y)) {
                mouse.accepted = false
                return
            }
            splitPaneRoot.openPaneMenu(this, mouse.x, mouse.y)
        }
        onWheel: function(wheel) { wheel.accepted = false }
    }

    /// The pane's menu (paneHeaderMenu) at (x, y) of `item`, its header's,
    /// frame's or footer's, the pane focused first: its items act on the
    /// focused pane, as the Pane menu's do. None on a tab's only pane, but
    /// where it can be the Orchestrator: nothing else it holds applies there.
    function openPaneMenu(item, x, y) {
        if (!parentSplitPane && !canOrchestrate) return
        _rootPane().focusPane(splitPaneRoot)
        paneHeaderMenu.active = true
        paneHeaderMenu.item.popup(item, x, y)
    }

    // Move to (TerminalTabs.startPaneMove): this pane while a pane of its tab
    // is being moved (_moveOn), and "from", the pane being moved, or "to",
    // the pane under the pointer that a click moves it to; else "".
    readonly property bool _moveOn: isLeaf && !!terminalTabs.movingPane
                                    && terminalTabs._paneMoveRoot === _rootPane()
    readonly property string _moveMark: !_moveOn ? ""
                                      : terminalTabs.movingPane === splitPaneRoot ? "from"
                                      : terminalTabs.movingOver === splitPaneRoot ? "to" : ""
    // Their marks, over all of the pane, its header and frame, and every
    // other thing drawn over it: the pane being moved filled and edged in the
    // system's blue, as lit buttons are (paneHeader); the one it would go to
    // in the same blue, lighter and thinner. The pages are frozen meanwhile
    // (_browserFrozen), their pictures in the scene under the marks.
    Rectangle {
        id: moveMark
        objectName: "moveMark"
        anchors.fill: paneArea
        z: 104
        visible: splitPaneRoot._moveMark !== ""
        readonly property bool _from: splitPaneRoot._moveMark === "from"
        readonly property color _blue: paneHeader._litBlue
        color: Qt.rgba(_blue.r, _blue.g, _blue.b, _from ? 0.4 : 0.2)
        border.width: _from ? 4 : 2
        border.color: Qt.rgba(_blue.r, _blue.g, _blue.b, _from ? 1 : 0.8)
    }

    // Focus border — flashes on focus then fades out
    Rectangle {
        id: focusBorder
        anchors.fill: paneArea
        color: "transparent"
        border.width: splitPaneRoot.isLeaf && splitPaneRoot.parentSplitPane ? 1 : 0
        border.color: {
            // No profile while a closing pane is torn down.
            var ps = splitPaneRoot.effectiveProfile
            return ps ? Qt.rgba(ps.fontColor.r, ps.fontColor.g, ps.fontColor.b, 0.8) : "transparent"
        }
        z: 101
        opacity: 0
        visible: border.width > 0
    }
    NumberAnimation {
        id: fadeOut
        target: focusBorder
        property: "opacity"
        from: 1.0; to: 0.0; duration: 1000
    }

    // The frame round the pane's terminal (TerminalFrame) or its page or
    // simulated screen (paneFrame), in paneArea: its outer edges (left, top,
    // right, bottom), its side and top/bottom borders' thickness (side,
    // ends), the latter's share of the former (ratio: Top/bottom), the
    // window scale a Size gives the side's at (scale:
    // Utils.frameSideBorder), its inner corners' radius in pixels as drawn
    // (radius) and the Radius setting that gives a radius in pixels
    // (radiusSetting). Null for a pane whose frame is not its own to
    // drag: a branch, one closing, or a promoted survivor's wrapper, whose
    // content the pane that took it over shows. While the terminal shows
    // its Chat View, the frame round that view (RepliesView.frame), where the
    // terminal is, unless that is the profile's.
    readonly property var _frameEdges: {
        var content = terminal || browser || simulator || android || fileView
        if (!isLeaf || !_alive || !content || content._owningPane !== splitPaneRoot) return null
        if (browser || simulator || android || fileView) {
            var fx = paneFrame.x - paneArea.x, fy = paneFrame.y - paneArea.y
            return { left: fx, top: fy, right: fx + paneFrame.width, bottom: fy + paneFrame.height,
                     side: paneFrame.frameSide, ends: paneFrame.frameTopBottom,
                     ratio: Utils.clamp(paneFrame.topBottomSetting, 0.05, 1), scale: 1,
                     radius: paneFrame.innerRadius, radiusSetting: Utils.panelFrameRadiusSetting }
        }
        if (_chatFramed) {
            var chat = terminal.repliesView ? terminal.repliesView.frame : null
            if (!chat) return null
            return { left: 0, top: paneHeaderHeight, right: paneArea.width, bottom: paneArea.height,
                     side: chat.frameSide, ends: chat.frameTopBottom,
                     ratio: Utils.clamp(chat.topBottomSetting, 0.05, 1), scale: 1,
                     radius: chat.innerRadius, radiusSetting: Utils.panelFrameRadiusSetting }
        }
        var ps = paneProfileSettings
        if (!ps) return null
        // Worked out from the terminal's own size, under the header, as the
        // terminal works its frame out (ShaderTerminal.frameSize).
        var scale = terminalWindow.normalizedWindowScale
        var side = ps.frameSize > 0 ? Utils.frameSideBorder(ps.frameSize, scale, paneArea.width,
                                                            paneArea.height - paneHeaderHeight) : 0
        return { left: 0, top: paneHeaderHeight, right: paneArea.width, bottom: paneArea.height,
                 side: side, ends: side * ps._frameTopBottom, ratio: ps._frameTopBottom, scale: scale,
                 radius: ps.screenRadius, radiusSetting: Utils.screenRadiusSetting }
    }
    // Dragging a corner of that frame gives the pane a frame Size of its own
    // (setPaneFrame): thicker inwards, thinner outwards, the screen's corner
    // following the pointer along its diagonal, at the profile's (or
    // Settings') Top/bottom share, up to the Settings slider's 1 but never
    // down to no frame. Pressed with Command held, a Radius of its own
    // instead: rounder inwards, squarer outwards, within the Settings
    // slider's range. A double click gives it the profile's (Settings')
    // Size and Radius again. Each of the four corners takes it, from a
    // little past the screen's corner out: a press on the screen still
    // selects text. Not under the header while it shows, whose glyphs keep
    // their clicks (on a frame that holds the header, the top corners are
    // taken only along the sides, under it), nor the outermost pixels,
    // where the window's own resize edges may be; a divider is beside the
    // pane, not in it. Over the terminal, whose mouse area takes a press on
    // its frame too.
    MouseArea {
        id: frameCornerDrag
        anchors.fill: paneArea
        z: 102
        readonly property var frame: splitPaneRoot._frameEdges
        enabled: (!!frame && frame.side > 0) || pressed
        hoverEnabled: true
        // The corner under a point: { right, bottom } (which corner), or null.
        function cornerAt(x, y) {
            var f = frame
            if (!f || !(f.side > 0)) return null
            if (paneHeader.visible && y < paneHeader.y - paneArea.y + paneHeader.height) return null
            // How far past the screen's corner each border is taken, and the
            // outer edge left alone.
            var reach = 12
            var edgeX = Math.min(3, f.side / 2), edgeY = Math.min(3, f.ends / 2)
            var right = x >= (f.left + f.right) / 2, bottom = y >= (f.top + f.bottom) / 2
            // Distances in from the corner's outer edges
            var dx = right ? f.right - x : x - f.left
            var dy = bottom ? f.bottom - y : y - f.top
            if (dx < edgeX || dy < edgeY || dx > f.side + reach || dy > f.ends + reach) return null
            if (dx > f.side && dy > f.ends) return null   // the screen
            return { right: right, bottom: bottom }
        }
        containmentMask: QtObject {
            function contains(point: point) : bool {
                return !!frameCornerDrag.cornerAt(point.x, point.y)
            }
        }
        cursorShape: _hovered && _hovered.right !== _hovered.bottom ? Qt.SizeBDiagCursor : Qt.SizeFDiagCursor
        property var _hovered: null
        onPositionChanged: function(mouse) {
            if (!pressed) {
                _hovered = cornerAt(mouse.x, mouse.y)
                return
            }
            if (!_pressedCorner) return
            // Command pressed or let go during the drag: the drag goes on
            // from here, changing the other, from the frame as it is now.
            var radiusDrag = (mouse.modifiers & Qt.MetaModifier) !== 0
            if (radiusDrag !== _radiusDrag) {
                _radiusDrag = radiusDrag
                _pressedAt = Qt.point(mouse.x, mouse.y)
                _pressedFrame = frame
                _dragging = true
                return
            }
            var f = _pressedFrame, c = _pressedCorner
            if (!f) return
            // How far the pointer went in from where it was pressed (or
            // Command last changed), on each axis, toward the screen
            var inX = (_pressedAt.x - mouse.x) * (c.right ? 1 : -1)
            var inY = (_pressedAt.y - mouse.y) * (c.bottom ? 1 : -1)
            if (!_dragging && Math.abs(inX) < 3 && Math.abs(inY) < 3) return
            _dragging = true
            if (_radiusDrag) {
                // The middle of the corner's curve, (1 - √½) of the radius in
                // from the screen's corner on each axis, follows the pointer
                // along the corner's diagonal: the curve is round whatever
                // the Top/bottom share.
                var curveIn = (inX + inY) / 2
                splitPaneRoot.setPaneFrame(splitPaneRoot.paneFrameSize,
                                           f.radiusSetting(f.radius + curveIn / (1 - Math.SQRT1_2)))
                return
            }
            var along = (inX + f.ratio * inY) / (1 + f.ratio * f.ratio)
            // Never thinner than 4 (or than it was, if thinner): the frame
            // stays, and its corners with it.
            var thinnest = Math.min(4, f.side)
            splitPaneRoot.setPaneFrame(Utils.frameSettingForSideBorder(Math.max(thinnest, f.side + along), f.scale),
                                       splitPaneRoot.paneFrameRadius)
        }
        // Where it was pressed, the frame then, which corner, and whether
        // Command is held (Meta here: AA_MacDontSwapCtrlAndMeta), the drag
        // changing the Radius while it is and the Size while not; no corner
        // after a double click, so a move before letting go sets nothing
        // again. A pointer that has not yet gone 3 pixels sets nothing
        // either, so a click that slips gives the pane nothing of its own.
        property point _pressedAt
        property var _pressedFrame: null
        property var _pressedCorner: null
        property bool _radiusDrag: false
        property bool _dragging: false
        onPressed: function(mouse) {
            _pressedAt = Qt.point(mouse.x, mouse.y)
            _pressedFrame = frame
            _pressedCorner = cornerAt(mouse.x, mouse.y)
            _radiusDrag = (mouse.modifiers & Qt.MetaModifier) !== 0
            _hovered = _pressedCorner
            _dragging = false
            // Focused, as by a press on the screen, so the menus' Reset
            // Frame acts on it; one focused already keeps the keyboard where
            // it is, unflashed.
            if (!splitPaneRoot.isFocused) splitPaneRoot._rootPane().focusPane(splitPaneRoot)
        }
        onDoubleClicked: {
            _pressedCorner = null
            splitPaneRoot.setPaneFrame(-1, -1)
        }
    }

    /// Where this pane's edge, Option-dragged (edgeGrip), is held on its
    /// way, in this pane: its top or bottom edge (`stacked`), or its left or
    /// right; the near one (top, left) or the far one. The same edge of each
    /// other pane of its tab as it is drawn at rest, one moved where it is
    /// drawn (_topCut, _heightCut, _leftCut, _widthCut), whether a divider is
    /// there or not; and its own place's, where it is let go to be whole
    /// again. A top meets tops and a bottom bottoms, so that the panes'
    /// edges, and simulators' footers, line up. Found as the drag starts:
    /// nothing else moves meanwhile.
    function _edgeSnapTargets(stacked, near) {
        var root = _rootPane()
        var across = !stacked
        var mine = _offsetAlong(splitPaneRoot, root, across)
        var out = [near ? 0 : (stacked ? height : width)]
        var leaves = root.allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            var l = leaves[i]
            if (l === splitPaneRoot || !l._alive) continue
            var at = _offsetAlong(l, root, across) - mine
            if (near) out.push(at + (stacked ? l._topCut : l._leftCut))
            else out.push(at + (stacked ? l.height - l._heightCut : l.width - l._widthCut))
        }
        return out
    }

    // A pane, as it is drawn, with Option alone held: dragging it up or down
    // moves its top edge (paneTopShare) from its upper half, its bottom edge
    // (paneHeightShare) from its lower half; left or right, its left edge
    // (paneLeftShare) from its left half, its right edge (paneWidthShare)
    // from its right half; as far as the pointer moves. Every pane in a
    // split (_edgesOwn), so each quarter offers two edges: the drag's
    // direction past the drag distance picks one, kept until the button is
    // let go. The cursor tells which is near (_gripZone): up and down by the
    // top or bottom edge, left and right by a side, both ways around the
    // middle; once the drag has picked, the way it goes. The upper half is
    // under the pane's header, whose glyphs have Option-clicks
    // of their own. Not a strip along the edge: at the window's edges the
    // window's own resize edge takes the press before the app sees it.
    // Without Option nothing changes: the pane's content keeps every press,
    // move and cursor. Option is read while the pointer is over a quarter
    // (edgeGripOption), so the cursor shows as it is pressed, the pointer
    // still. Not while the pane is drawn past its place (expanded), nor for
    // a wrapper, which has no parent pane. A page is a native view over the
    // window, which AppKit gives the presses over it before Qt Quick sees
    // them, and whose moves Qt's hover need not follow: the page is told
    // where the quarters are and where the pane is drawn (the pane's
    // _edgeGripAreas, NativeWebView.optionGripAreas), and there, while Option
    // alone is held, shows the cursor itself and hands the left press to the
    // scene, which reaches the quarter as it would over a terminal.
    //
    // A press there is held until it is known what it is. One that moves
    // past the system's drag distance is the drag, and nothing of it reaches
    // the content: no cursor moved, no selection, no touch on a device. One
    // let go before is a click, given to a terminal then as the press and
    // release it was (TerminalContainer.takeHeldMouse): Option-click moves
    // the shell's cursor as before, a double click selects a word; in a Chat
    // View it goes to what is under it, the prompt box or a card
    // (_giveToScene), never to the terminal under the view; in a file's text
    // it puts the caret there (FilePaneView.placeCaretAt). Over a
    // simulated device's or an Android device's live screen Option is a
    // pinch (TouchScreenItem): that part of a quarter is the screen's, and
    // the edge is dragged beside it, on the device's body or the footer,
    // where a click focuses the pane. The drag leaves the focus where it is,
    // as a divider's does. Another modifier with Option (Control+Option, the
    // terminal's column selection) is let through at once.
    //
    // The pointer over the pane, for the quarters (edgeGrip.hovered): not a
    // HoverHandler of each quarter's, which is over the content. Qt gives
    // hover to no item under the item of a handler that has it, only to that
    // item's parents (QQuickDeliveryAgent::deliverHoverEventToItem), so the
    // content would have none: no tooltip, no hand over a link, no moves
    // for a program that asked for them. The pane, their parent, has it after
    // them.
    HoverHandler {
        id: edgeGripsHover
        enabled: splitPaneRoot._edgesOwn
    }
    /// The cursor's ways at `p`, in the pane, by the edge of paneArea nearest
    /// to it: 1 up and down by the top or bottom, 2 left and right by a side;
    /// 3, both, around the middle, where it is further than a quarter of the
    /// pane's height from the top and bottom and of its width from the
    /// sides. CRTOptionGrip's gripZone draws the same over a native view.
    function _gripZone(p) {
        var r = paneArea
        var dx = Math.min(p.x - r.x, r.x + r.width - p.x), dy = Math.min(p.y - r.y, r.y + r.height - p.y)
        if (dx > r.width / 4 && dy > r.height / 4) return 3
        return dy <= dx ? 1 : 2
    }
    function _gripCursor(zone) { return zone === 3 ? Qt.SizeAllCursor : zone === 2 ? Qt.SizeHorCursor : Qt.SizeVerCursor }
    Repeater {
        id: edgeGrips
        model: 4
        Item {
            id: edgeGrip
            // The upper quarters, for the top edge, else the lower ones, for
            // the bottom edge; the left ones, for the left edge, else the
            // right ones, for the right edge.
            readonly property bool upper: index < 2
            readonly property bool leftHalf: index % 2 === 0
            readonly property bool on: splitPaneRoot._edgesOwn && !splitPaneRoot._expandDrawn
                                       && !!(splitPaneRoot.terminal || splitPaneRoot.browser || splitPaneRoot.simulator
                                             || splitPaneRoot.android || splitPaneRoot.fileView)
            // Pressed, the way its drag picked once it has, else the cursor's
            // ways where it was pressed (_gripZone).
            readonly property int dragAxes: !edgeGripDrag.pressed ? 0 : edgeGripDrag._axis === Qt.Vertical ? 1
                                            : edgeGripDrag._axis === Qt.Horizontal ? 2 : edgeGripDrag._pressedZone
            // Option alone held, as last read.
            property bool option: false
            readonly property real _middle: paneArea.y + Math.round(paneArea.height / 2)
            readonly property real _center: paneArea.x + Math.round(paneArea.width / 2)
            readonly property real _headerBottom: paneArea.y
                + (splitPaneRoot.paneHeaderVisible ? paneHeader.height : 0)
            x: leftHalf ? paneArea.x : _center
            width: Math.max(0, (leftHalf ? _center : paneArea.x + paneArea.width) - x)
            y: upper ? Math.min(_headerBottom, _middle) : _middle
            height: Math.max(0, (upper ? _middle : paneArea.y + paneArea.height) - y)
            z: 103
            visible: on || edgeGripDrag.pressed
            // The pointer over this quarter (edgeGripsHover, in the pane).
            readonly property bool hovered: {
                if (!edgeGripsHover.hovered) return false
                var p = edgeGripsHover.point.position
                return p.x >= x && p.x < x + width && p.y >= y && p.y < y + height
            }
            Timer {
                id: edgeGripOption
                interval: Utils.modifierPollInterval
                repeat: true
                triggeredOnStart: true
                running: edgeGrip.on && edgeGrip.hovered
                onTriggered: edgeGrip.option = fileIO.isOptionAlonePressed()
                onRunningChanged: if (!running) edgeGrip.option = false
            }
            MouseArea {
                id: edgeGripDrag
                anchors.fill: parent
                preventStealing: true
                // The cursor alone: hover events go on to the content.
                hoverEnabled: false
                cursorShape: pressed ? splitPaneRoot._gripCursor(edgeGrip.dragAxes)
                    : edgeGrip.option && edgeGrip.hovered ? splitPaneRoot._gripCursor(splitPaneRoot._gripZone(edgeGripsHover.point.position))
                    : undefined
                // Option read again as the quarter is pressed.
                containmentMask: QtObject {
                    function contains(point: point) : bool {
                        if (!(point.x >= 0 && point.y >= 0
                              && point.x < edgeGripDrag.width && point.y < edgeGripDrag.height))
                            return false
                        if (edgeGripDrag._passing) return false
                        if (edgeGripDrag.pressed) return true
                        var device = splitPaneRoot.simulator || splitPaneRoot.android
                        return edgeGrip.on && (edgeGrip.option || fileIO.isOptionAlonePressed())
                            && !(device && device.screenContains(edgeGripDrag, point))
                    }
                }
                // Where it was pressed, in the pane, which the quarter moves
                // in, and in the quarter; where the pane's edges were drawn
                // then, in the pane.
                property point _pressedAt
                property point _pressedPoint
                property real _pressedTop: 0
                property real _pressedBottom: 0
                property real _pressedLeft: 0
                property real _pressedRight: 0
                // The way the edge moves once the drag is known:
                // Qt.Vertical (up and down) or Qt.Horizontal; -1 before.
                property int _axis: -1
                // The cursor's ways where it was pressed (_gripZone).
                property int _pressedZone: 3
                // Given: a double click given to the terminal, which has the
                // rest of it.
                property bool _given: false
                // A held press handed to what is under the quarter
                // (_giveToScene): the quarter is not there for it.
                property bool _passing: false
                // Where the edge dragged is held on its way, in the pane
                // (_edgeSnapTargets); and where it is held now, or null.
                property var _snapTargets: []
                property var _snapped: null
                onPressed: function(mouse) {
                    var mods = mouse.modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)
                    if (mods !== Qt.AltModifier) {
                        mouse.accepted = false
                        return
                    }
                    _axis = -1
                    _given = false
                    _snapped = null
                    _pressedPoint = Qt.point(mouse.x, mouse.y)
                    _pressedAt = mapToItem(splitPaneRoot, mouse.x, mouse.y)
                    _pressedZone = splitPaneRoot._gripZone(_pressedAt)
                    // An edge on its way back stops where it is, taken.
                    edgeGlide.stop()
                    _pressedTop = splitPaneRoot._topCut
                    _pressedBottom = splitPaneRoot.height - splitPaneRoot._heightCut
                    _pressedLeft = splitPaneRoot._leftCut
                    _pressedRight = splitPaneRoot.width - splitPaneRoot._widthCut
                }
                onPositionChanged: function(mouse) {
                    if (!pressed) return
                    if (_given) {
                        _giveToContent("move", mouse)
                        return
                    }
                    if (_axis === -1) {
                        var dx = Math.abs(mouse.x - _pressedPoint.x), dy = Math.abs(mouse.y - _pressedPoint.y)
                        if (dx <= Qt.styleHints.startDragDistance && dy <= Qt.styleHints.startDragDistance)
                            return
                        _axis = dy >= dx ? Qt.Vertical : Qt.Horizontal
                        _snapTargets = splitPaneRoot._edgeSnapTargets(_axis === Qt.Vertical, _near())
                    }
                    // The pane may be in a split no longer (the layout changed).
                    var stacked = _axis === Qt.Vertical
                    if (!edgeGrip.on) return
                    var place = stacked ? splitPaneRoot.height : splitPaneRoot.width
                    if (!(place > 0)) return
                    var near = _near()
                    var from = stacked ? _pressedTop : _pressedLeft
                    var to = stacked ? _pressedBottom : _pressedRight
                    // Never smaller than _paneMinimumSize, nor than it was
                    // drawn already.
                    var least = Math.min(splitPaneRoot._paneMinimumSize, to - from)
                    var lo = near ? 0 : from + least
                    var hi = near ? to - least : place
                    var p = mapToItem(splitPaneRoot, mouse.x, mouse.y)
                    var at = (near ? from : to) + (stacked ? p.y - _pressedAt.y : p.x - _pressedAt.x)
                    // As _snapDividerDrag holds a divider: where it is held
                    // until the pointer is further than _dividerSnapRelease
                    // from there, else at the nearest edge within
                    // _dividerSnapDistance; never past where it can go.
                    var held = null
                    if (_snapped !== null && _snapped >= lo && _snapped <= hi
                            && Math.abs(at - _snapped) <= splitPaneRoot._dividerSnapRelease) {
                        held = _snapped
                    } else {
                        for (var i = 0; i < _snapTargets.length; i++) {
                            var t = _snapTargets[i]
                            if (t >= lo && t <= hi && Math.abs(at - t) <= splitPaneRoot._dividerSnapDistance
                                    && (held === null || Math.abs(at - t) < Math.abs(at - held)))
                                held = t
                        }
                    }
                    _snapped = held
                    var share = (held !== null ? held : Math.max(lo, Math.min(hi, at))) / place
                    if (stacked) {
                        if (near) splitPaneRoot.paneTopShare = share
                        else splitPaneRoot.paneHeightShare = share
                    } else {
                        if (near) splitPaneRoot.paneLeftShare = share
                        else splitPaneRoot.paneWidthShare = share
                    }
                }
                onDoubleClicked: function(mouse) {
                    if (_axis !== -1 || _given || !splitPaneRoot.terminal) return
                    _given = true
                    _giveToContent("press", mouse)
                    _giveToContent("doubleClick", mouse)
                }
                // A terminal whose pane shows its Chat View: the view's.
                function _toScene() {
                    var t = splitPaneRoot.terminal
                    return !!t && t.repliesHere && !!t.repliesView
                }
                onReleased: function(mouse) {
                    if (_given) {
                        _giveToContent("release", mouse)
                    } else if (_axis === -1) {
                        _giveToContent("press", _pressedPoint)
                        _giveToContent("release", mouse)
                    }
                    // A drag leaves the edge where it is drawn: one let go
                    // within _dividerSnapDistance of its place's edge is at
                    // it already, held there. Gliding it there instead would
                    // pull it off another pane's edge held near its place.
                    _end()
                }
                onCanceled: _end()
                function _end() {
                    _axis = -1
                    _given = false
                    _snapped = null
                }
                // `kind` of the held press at `at` to what is under the
                // quarter in the scene, a Chat View's prompt box, card, link
                // or scroll bar, as the Mac's press would have come to it,
                // never to the terminal under the view. After the event at
                // hand, which the quarter has.
                function _giveToScene(kind, at) {
                    var p = mapToItem(null, at.x, at.y)
                    Qt.callLater(function() {
                        _passing = true
                        fileIO.sendHeldClick(edgeGripDrag, kind, p)
                        _passing = false
                    })
                }
                // The edge dragged is the near one, top or left, of the axis.
                function _near() { return _axis === Qt.Vertical ? edgeGrip.upper : edgeGrip.leftHalf }
                // `kind` of the held press at `at` (x, y in the quarter) to
                // what the pane shows: a terminal has all of it; a file's
                // text, the focus and the caret where it was pressed; a
                // device's screen or a page, the focus a press gives.
                function _giveToContent(kind, at) {
                    var t = splitPaneRoot.terminal
                    if (_toScene()) {
                        _giveToScene(kind, at)
                    } else if (t) {
                        t.takeHeldMouse(kind, mapToItem(t, at.x, at.y))
                    } else if (kind === "press") {
                        var content = splitPaneRoot.browser || splitPaneRoot.simulator || splitPaneRoot.android
                                      || splitPaneRoot.fileView
                        if (!content) return
                        if (!splitPaneRoot.isFocused) splitPaneRoot._rootPane().focusPane(splitPaneRoot)
                        else content.forceActiveFocus()
                        if (content === splitPaneRoot.fileView) content.placeCaretAt(mapToItem(null, at.x, at.y))
                    }
                }
            }
        }
    }
    // Where the quarters that have it are (edgeGrip), in the pane: { rect,
    // pane, dragAxes }, pane where the pane is drawn (paneArea), for the
    // cursor's ways (_gripZone); dragAxes 0 for all but the one pressed,
    // whose cursor it gives, 1 up and down, 2 left and right, 3 both. A page
    // there hands Option alone's on to them (NativeWebView.optionGripAreas).
    readonly property var _edgeGripAreas: {
        var out = []
        var pane = Qt.rect(paneArea.x, paneArea.y, paneArea.width, paneArea.height)
        for (var i = 0; i < edgeGrips.count; i++) {
            var g = edgeGrips.itemAt(i)
            if (g && g.on && g.width > 0 && g.height > 0)
                out.push({ rect: Qt.rect(g.x, g.y, g.width, g.height), pane: pane, dragAxes: g.dragAxes })
        }
        return out
    }
    /// _edgeGripAreas in `item`, a page's or a file's view inside the pane
    /// at (x, y).
    function _edgeGripAreasAt(x, y) {
        return _edgeGripAreas.map(function(a) {
            return { rect: Qt.rect(a.rect.x - x, a.rect.y - y, a.rect.width, a.rect.height),
                     pane: Qt.rect(a.pane.x - x, a.pane.y - y, a.pane.width, a.pane.height), dragAxes: a.dragAxes }
        })
    }

    // The pane's edges gliding to their shares (_glideEdges): Restore Size,
    // over a split's slide's time. Its terminal keeps its session's size
    // meanwhile (_slideHold), and gets the last one once. A layout change
    // first puts them where they go (_settleSlides).
    ParallelAnimation {
        id: edgeGlide
        NumberAnimation {
            id: edgeGlideTop
            target: splitPaneRoot
            property: "paneTopShare"
            duration: Utils.paneSlideDuration
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            id: edgeGlideBottom
            target: splitPaneRoot
            property: "paneHeightShare"
            duration: Utils.paneSlideDuration
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            id: edgeGlideLeft
            target: splitPaneRoot
            property: "paneLeftShare"
            duration: Utils.paneSlideDuration
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            id: edgeGlideRight
            target: splitPaneRoot
            property: "paneWidthShare"
            duration: Utils.paneSlideDuration
            easing.type: Easing.OutCubic
        }
    }
    readonly property bool _edgeGliding: edgeGlide.running
    function _glideEdges(top, bottom, left, right) {
        edgeGlide.stop()
        // At once where no slide would be drawn (a tab not shown, the
        // window's expand lock).
        if (!_rootPane()._slideAllowed()) {
            paneTopShare = top
            paneHeightShare = bottom
            paneLeftShare = left
            paneWidthShare = right
            return
        }
        edgeGlideTop.to = top
        edgeGlideBottom.to = bottom
        edgeGlideLeft.to = left
        edgeGlideRight.to = right
        edgeGlide.start()
    }
    function _settleEdgeGlide() {
        if (!edgeGlide.running) return
        edgeGlide.stop()
        paneTopShare = edgeGlideTop.to
        paneHeightShare = edgeGlideBottom.to
        paneLeftShare = edgeGlideLeft.to
        paneWidthShare = edgeGlideRight.to
    }

    // The rooms a pane leaves where it moved its own edges (_topCut,
    // _heightCut, _leftCut, _widthCut), in the tab sidebar's background:
    // Settings > Sidebar > Sidebar Color at Sidebar Opacity, as TabSidebar's
    // tint, over the blurred desktop TerminalWindow puts there as under the
    // sidebar (the root's _roomRects). The rooms above and under it span its
    // place's width; those beside it, the height it is drawn with. A right
    // click opens their menu (paneRoomMenu), and a left click is kept from
    // the window under them.
    readonly property color _roomColor: appSettings.sidebarColor || appSettings.defaultSidebarColors.sidebarColor
    readonly property color _roomTint: Qt.rgba(_roomColor.r, _roomColor.g, _roomColor.b,
                                               Utils.clamp(appSettings.sidebarOpacity, 0, 1))
    // On the root: those rooms in the tab, in its coordinates
    // (TerminalTabs.paneRoomRects); a split's as it slides too.
    readonly property var _roomRects: {
        if (parentSplitPane || isLeaf) return []
        var out = []
        var sp = _slideRoomsOf
        if (sp && (sp._slideRoomTop > 0 || sp._slideRoomBottom > 0 || sp._slideRoomLeft > 0 || sp._slideRoomRight > 0)) {
            var x = 0, y = 0
            for (var p = sp; p && p !== splitPaneRoot; p = p.parent) {
                x += p.x
                y += p.y
            }
            if (sp._slideRoomTop > 0) out.push(Qt.rect(x, y, sp.width, sp._slideRoomTop))
            if (sp._slideRoomBottom > 0)
                out.push(Qt.rect(x, y + sp.height - sp._slideRoomBottom, sp.width, sp._slideRoomBottom))
            if (sp._slideRoomLeft > 0) out.push(Qt.rect(x, y, sp._slideRoomLeft, sp.height))
            if (sp._slideRoomRight > 0)
                out.push(Qt.rect(x + sp.width - sp._slideRoomRight, y, sp._slideRoomRight, sp.height))
        }
        var leaves = allLeaves()
        for (var i = 0; i < leaves.length; i++) {
            var l = leaves[i]
            if (l._expandDrawn || !(l._topCut > 0 || l._heightCut > 0 || l._leftCut > 0 || l._widthCut > 0)) continue
            var r = l._rectInRoot
            var middle = r.height - l._topCut - l._heightCut
            if (l._topCut > 0) out.push(Qt.rect(r.x, r.y, r.width, l._topCut))
            if (l._heightCut > 0) out.push(Qt.rect(r.x, r.y + r.height - l._heightCut, r.width, l._heightCut))
            if (l._leftCut > 0) out.push(Qt.rect(r.x, r.y + l._topCut, l._leftCut, middle))
            if (l._widthCut > 0) out.push(Qt.rect(r.x + r.width - l._widthCut, r.y + l._topCut, l._widthCut, middle))
        }
        return out
    }
    Repeater {
        model: 4
        Rectangle {
            id: paneRoom
            // The room under the pane, above it, at its left or at its right.
            readonly property string edge: ["bottom", "top", "left", "right"][index]
            readonly property bool _stacked: index < 2
            // A split's: those of the pane it was, as it slides
            // (_slideRoomTop, _slideRoomBottom, _slideRoomLeft,
            // _slideRoomRight).
            readonly property bool _split: !splitPaneRoot.isLeaf
            readonly property real _size: _split
                ? [splitPaneRoot._slideRoomBottom, splitPaneRoot._slideRoomTop, splitPaneRoot._slideRoomLeft,
                   splitPaneRoot._slideRoomRight][index]
                : [splitPaneRoot._heightCut, splitPaneRoot._topCut, splitPaneRoot._leftCut, splitPaneRoot._widthCut][index]
            // A pane's: drawn with it as it slides or its edges glide; its
            // place's left edge is where the pane is drawn less its left room.
            readonly property real _placeX: paneArea.x - splitPaneRoot._leftCut
            x: _split ? (edge === "right" ? splitPaneRoot.width - _size : 0)
                : edge === "left" ? _placeX : edge === "right" ? paneArea.x + paneArea.width : _placeX
            width: Math.max(0, _split ? (_stacked ? splitPaneRoot.width : _size)
                : _stacked ? paneArea.width + splitPaneRoot._leftCut + splitPaneRoot._widthCut
                : edge === "left" ? splitPaneRoot._leftCut : splitPaneRoot.width - x)
            y: _split ? (edge === "bottom" ? splitPaneRoot.height - _size : 0)
                : edge === "top" ? 0 : edge === "bottom" ? paneArea.y + paneArea.height : paneArea.y
            height: Math.max(0, _split ? (_stacked ? _size : splitPaneRoot.height)
                : edge === "top" ? paneArea.y : edge === "bottom" ? splitPaneRoot.height - y : paneArea.height)
            color: splitPaneRoot._roomTint
            visible: _size > 0 && !splitPaneRoot._expandDrawn
            MouseArea {
                id: paneRoomMouse
                enabled: !paneRoom._split
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onPressed: function(mouse) {
                    if (mouse.button !== Qt.RightButton) return
                    paneRoomMenu.active = true
                    paneRoomMenu.item.edge = paneRoom.edge
                    paneRoomMenu.item.popup(paneRoomMouse, mouse.x, mouse.y)
                }
            }
        }
    }
    // The pane header's, right clicked. Made once it is first asked for.
    Loader {
        id: paneHeaderMenu
        objectName: "paneHeaderMenu"
        active: false
        sourceComponent: Menu {
            id: headerMenu
            // A page is drawn over the whole window: frozen while the menu is
            // open (TerminalTabs.browsersFrozen), or it would hide it.
            onVisibleChanged: terminalTabs.paneMenuShown(headerMenu, visible)
            MenuItem { action: movePaneAction }
            MenuItem {
                action: orchestratorAction
                visible: orchestratorAction.enabled
                height: visible ? implicitHeight : 0
            }
            Menus.OrchestratorRulesMenu { host: headerMenu }
        }
    }

    // Made once it is first asked for: most panes never move an edge.
    Loader {
        id: paneRoomMenu
        active: false
        sourceComponent: Menu {
            id: roomMenu
            // Opened over the room at that edge of the pane (paneRoom.edge).
            property string edge: "bottom"
            // A page is drawn over the whole window: frozen while the menu is
            // open (TerminalTabs.browsersFrozen), or it would hide it.
            onVisibleChanged: terminalTabs.paneMenuShown(roomMenu, visible)
            MenuItem {
                text: qsTr("Restore Size")
                onTriggered: splitPaneRoot._glideEdges(0, 1, 0, 1)
            }
            MenuItem {
                text: qsTr("Create a Pane")
                onTriggered: splitPaneRoot._paneInRoom(roomMenu.edge)
            }
            // A browser pane there instead, opening what Split with Browser
            // does (TerminalTabs.openBrowserSplit): Settings > Web > Home
            // Page, else the start page.
            MenuItem {
                text: qsTr("Open Browser")
                onTriggered: {
                    var url = appSettings.webHomePage
                    if (url !== "") terminalTabs.rememberBrowserPort(url)
                    splitPaneRoot._paneInRoom(roomMenu.edge, { paneKind: "browser", url: url })
                }
            }
            // A simulator pane there instead, showing the device the window
            // bar's simulator button would (Split Right with Simulator's
            // udid "": the one shown last, else one picked).
            MenuItem {
                text: qsTr("Open iOS Simulator")
                onTriggered: splitPaneRoot._paneInRoom(roomMenu.edge, { paneKind: "simulator", udid: "" })
            }
            // An Android pane, showing the AVD Split Right with Android
            // Simulator's avd "" picks.
            MenuItem {
                text: qsTr("Open Android Simulator")
                onTriggered: splitPaneRoot._paneInRoom(roomMenu.edge, { paneKind: "android", avd: "" })
            }
            // A file pane there: a new file, not saved yet, or one chosen in
            // the Open panel, from the folder of this pane's terminal. The
            // panel once the menu has closed: it runs a nested event loop.
            MenuSeparator { }
            MenuItem {
                text: qsTr("New File")
                onTriggered: splitPaneRoot._paneInRoom(roomMenu.edge, { paneKind: "file", path: "" })
            }
            MenuItem {
                text: qsTr("Open File…")
                onTriggered: {
                    var edge = roomMenu.edge
                    Qt.callLater(function() {
                        var t = splitPaneRoot.terminal
                        var path = filePanes.chooseFile(t ? t.currentDir : "")
                        if (path !== "" && splitPaneRoot._alive && splitPaneRoot.isLeaf)
                            splitPaneRoot._paneInRoom(edge, { paneKind: "file", path: path })
                    })
                }
            }
        }
    }

    // While the pane is drawn past its place, the panes under it get none of
    // the pointer. Qt Quick hands what the pane's items let through (the
    // frame round a page, the room between them) to whatever is under the
    // point: these take it first, and while the pane grows, where it is
    // going too (its _expandBlocked). Under every item of the pane, which
    // keep what is over them; the raised pane is over the panes under it,
    // and under a pane drawn over it (_restack), whose own take the pointer
    // there. A click focuses the pane, the wheel stops here, and a drag let go
    // here goes nowhere.
    Item {
        id: expandShield
        readonly property rect _blocked: splitPaneRoot._expandDrawn
                                         ? splitPaneRoot._expandBlocked : Qt.rect(0, 0, 0, 0)
        x: _blocked.x - splitPaneRoot._rectInRoot.x
        y: _blocked.y - splitPaneRoot._rectInRoot.y
        width: _blocked.width
        height: _blocked.height
        z: -2
        visible: splitPaneRoot._expandDrawn
    }
    MouseArea {
        anchors.fill: expandShield
        z: -2
        visible: splitPaneRoot._expandDrawn
        hoverEnabled: true
        cursorShape: Qt.ArrowCursor
        onClicked: splitPaneRoot._rootPane().focusPane(splitPaneRoot)
        onWheel: function(wheel) { wheel.accepted = true }
    }
    DropArea {
        anchors.fill: expandShield
        z: -2
        visible: splitPaneRoot._expandDrawn
        // Accepted, or Qt Quick offers the drag to the panes under this.
        onEntered: function(drag) { drag.accepted = true }
    }

    // The pointer dragging a divider of this tab, from where it was pressed,
    // which SplitView keeps to itself: a divider snapped to another stays
    // pinned there while the pointer moves on (_snapDividerDrag), and one
    // dragged with Cmd held is put where it is, its row resized around it
    // (_moveRunDivider). Laid over the splits: a handler inside a split
    // never sees its divider pressed, SplitView takes the press first
    // (childMouseEventFilter, which
    // QQuickDeliveryAgentPrivate::deliverPressOrReleaseEvent calls before
    // any handler), and over the panes expansions raise (_expandRaisedZ, one
    // more for each pane drawn over another: _restack).
    // Passive: the press and every move still go where they did; it hears
    // each move after SplitView laid the split out for it. Only a press on a
    // divider reaches it, so a drag anywhere else in the tab, such as a
    // selection in a terminal, has nothing more to go through. On the tab's
    // root pane alone: a promoted survivor's wrapper has no parent pane
    // either, but its halves are the pane's that took them over.
    Item {
        id: dividerPointer
        anchors.fill: parent
        z: splitPaneRoot._expandRaisedZ + Math.max(1, splitPaneRoot._drawnPanes.length)
        visible: !splitPaneRoot.parentSplitPane && !splitPaneRoot.isLeaf && !!splitPaneRoot.child1
                 && splitPaneRoot.child1.parentSplitPane === splitPaneRoot
        containmentMask: QtObject {
            function contains(point: point) : bool {
                return splitPaneRoot._isOnDivider(splitPaneRoot, point.x, point.y)
            }
        }
        PointHandler {
            onPointChanged: {
                var drag = splitPaneRoot._dividerDrag
                if (drag && drag.owner._alive)
                    drag.owner._snapDividerDrag(drag.horizontal
                        ? point.scenePosition.x - point.scenePressPosition.x
                        : point.scenePosition.y - point.scenePressPosition.y)
            }
        }
    }

    // Dynamic components for split children
    Component {
        id: splitViewComponent
        SplitView {
            id: paneSplitView
            // The pane this split belongs to, which sets up a drag of its
            // divider (_beginDividerDrag).
            property Item ownerPane: null
            // While a new pane slides in (_beginSplitSlide): the pane split is
            // drawn over the divider's place.
            property bool handlesHidden: false
            // Resizing turns on as the divider is pressed, before it moves
            // (QQuickSplitViewPrivate::handlePress), and off as it is let go.
            // Cmd is Meta here (AA_MacDontSwapCtrlAndMeta), as
            // fileIO.isCommandPressed() reads it.
            onResizingChanged: {
                if (!ownerPane) return
                if (resizing) ownerPane._beginDividerDrag(fileIO.isCommandPressed())
                else ownerPane._rootPane()._endDividerDrag()
            }
            anchors.fill: parent
            handle: Rectangle {
                id: splitHandle
                implicitWidth: splitPaneRoot._splitHandleSize
                implicitHeight: splitPaneRoot._splitHandleSize
                color: SplitHandle.pressed ? "#666666" : (SplitHandle.hovered ? "#555555" : "#444444")
                // Not `visible`, which SplitView sets as its item's is.
                opacity: paneSplitView.handlesHidden ? 0 : 1
                // Under an expanded pane, a divider is drawn under it and
                // takes no press, hover or cursor there. SplitView finds the
                // divider pressed among its children whatever is drawn over
                // it (QQuickSplitViewPrivate::handlePress, childAt), and the
                // divider is not one of the expanded pane's items.
                containmentMask: QtObject {
                    function contains(point: point) : bool {
                        return point.x >= 0 && point.y >= 0
                            && point.x < splitHandle.width && point.y < splitHandle.height
                            && !splitPaneRoot._underExpandedPane(splitHandle, point)
                    }
                }
            }
        }
    }

    Component {
        id: terminalComponent
        TerminalContainer {
            anchors.fill: parent
            // Below the header of the pane that owns this terminal, which is not
            // always the item it sits in: after a promotion that is the
            // survivor's wrapper, filling the owning pane. While that pane is
            // expanded, over the part of the tab it covers (its paneArea): the
            // terminal is drawn at that size, and its session gets it.
            anchors.topMargin: _owningPane ? _owningPane.paneHeaderHeight - _owningPane._expandUp : 0
            anchors.leftMargin: _owningPane ? -_owningPane._expandLeft : 0
            anchors.rightMargin: _owningPane ? -_owningPane._expandRight : 0
            anchors.bottomMargin: _owningPane ? -_owningPane._expandDown : 0
            // Its header shows the repository the terminal's folder is in.
            gitWanted: _owningPane ? _owningPane.paneHeaderVisible : false
            // Only the current tab is allowed to push resize events back into
            // the PTY. Hidden StackLayout pages can see transient widths while
            // restoring or switching tabs, but they still repaint locally.
            // Nor while its pane moves to or from being expanded: the session
            // gets the size it lands at once, at the end, not every size on
            // the way (SplitPane._expandMoving).
            // Nor while it slides or grows (SplitPane._slideHold).
            sessionSizeActive: splitPaneRoot._rootPane().shouldHaveFocus
                               && !(_owningPane && (_owningPane._expandMoving || _owningPane._slideHold))
            // A tab in the background has the shown tab's size, not a
            // transient one, so it sets the PTY size while hidden.
            backgroundSizeActive: splitPaneRoot._rootPane().inBackgroundTab
                                  && !(_owningPane && (_owningPane._expandMoving || _owningPane._slideHold))
        }
    }

    // Where `content`, a browser pane's page, a simulator or Android pane's
    // screen or a file pane's view, is shown (its `place`): in its pane, or
    // meanwhile in the Dashboard's window (DashboardPanel), which takes the
    // item itself, live as it is. It is its pane's in both, so it goes with
    // its pane and stays as that window goes; and its pane may be split,
    // promoted, swapped or moved with its tab meanwhile.
    component ContentPlace: QtObject {
        id: contentPlace
        required property Item content
        /// The item of that window it fills; null while it is in its pane.
        property Item host: null
        /// The pane it is laid out in and drawn with: null in that window,
        /// which has no header, frame, dim or expand for it.
        readonly property Item pane: host ? null : content._owningPane
        /// The window it is in.
        readonly property QtObject window: host ? host.Window.window : terminalWindow
        /// Fill `item`, of that window; or, for null, its pane again.
        function setHost(item) {
            if (item === host) return
            var owner = content._owningPane
            if (item) {
                splitPaneRoot._moveTerminalInto(content, item)
                fileIO.reparentObject(content, owner)
                host = item
            } else {
                host = null
                if (owner) splitPaneRoot._moveTerminalInto(content, owner)
            }
        }
        // What puts it in a pane, a split or a swap of its own, has it back
        // with that: the one point where that window lets go of it.
        property Connections _taken: Connections {
            target: contentPlace.content
            function onParentChanged() {
                if (contentPlace.host && contentPlace.content.parent !== contentPlace.host) contentPlace.host = null
            }
        }
    }

    Component {
        id: browserComponent
        NativeWebView {
            id: webPage
            // The pane showing this page, as a terminal's (terminalComponent).
            property Item _owningPane: null
            // In that pane, or in the Dashboard's window (ContentPlace).
            readonly property ContentPlace place: ContentPlace { content: webPage }
            property var _connectionToken: null
            // The page as AI tools know it (main.qml carryOutBrowserRequest).
            // Its id, minted once as the page is made: the page goes with its
            // pane through splits, promotions and swaps, so the id does too.
            // The binding reads nothing that changes, so it never runs again.
            readonly property string browserId: appRoot.mintUuid()
            // The session of the AI tool that opened it, which alone may act
            // in it, and how many pages AI tools had opened by then, so that
            // the one a tool opened last is found; "" and 0 for a page the
            // person opened. Saved with the layout (captureSplitTree), so a
            // page put back is still its tool's. `handedOver`: the tool did
            // not open it, the person handed it over (BrowserTools._ask).
            property string openedBy: ""
            property int openedOrder: 0
            property bool handedOver: false
            // The page is going with its pane or tab: an AI tool's action
            // still running in it is answered then, not at the daemon's
            // deadline.
            signal gone()
            // Remote clients are shown each page: its address, title and AI
            // tool (main.qml _publishBrowserPanes).
            Component.onCompleted: {
                _keepWebPage()
                appRoot.publishBrowserPanesSoon()
            }
            Component.onDestruction: {
                gone()
                if (typeof appRoot !== "undefined")
                    appRoot.publishBrowserPanesSoon()
            }
            onAddressChanged: {
                _keepWebPage()
                appRoot.publishBrowserPanesSoon()
            }
            onTitleChanged: {
                _keepWebPage()
                appRoot.publishBrowserPanesSoon()
                recordTimer.restart()
            }
            onOpenedByChanged: appRoot.publishBrowserPanesSoon()
            // Made while Settings > Web > Private browsing was on, so kept in
            // memory alone (BrowserData): such a page adds nothing to the
            // history, even once the setting is off.
            property bool privatePage: false
            // The history (BrowsingStore): each page this one opens, once it
            // has loaded, and each address a site moves it to without loading
            // another page, with its title, and the title the page has later.
            // Looked at once the page has told all of a change: it tells the
            // new address of a page it starts to load before it tells that it
            // is loading.
            property string _recordedUrl: ""
            onUrlChanged: {
                _leavingStartPage = false
                recordTimer.restart()
            }
            Timer {
                id: recordTimer
                interval: 0
                onTriggered: webPage._recordVisit()
            }
            function _recordVisit() {
                if (loading || privatePage) return
                var u = String(url)
                if (u === _recordedUrl) {
                    browsingStore.setTitle(u, title)
                    return
                }
                _recordedUrl = u
                browsingStore.recordVisit(u, title)
            }
            // Below the pane's toolbar, and inside the focus border of a pane
            // of a split: the page is drawn over anything there.
            readonly property real _inset: place.pane && place.pane.parentSplitPane ? 1 : 0
            // `url` is the address the page shows, set once it has opened:
            // before the first one has, the address asked for stands for it.
            property string _requestedUrl: ""
            readonly property string address: String(url) || _requestedUrl
            // The address and title remote clients are shown (main.qml
            // _publishBrowserPanes): while the bookmarks manager is shown,
            // the page's it was opened over, where Close goes back to, so
            // that a paired device stays on that page; opening the manager
            // is each side's own. AI tools are shown `url` and `title`.
            // The help is sent with its title and no address
            // (SessionManagerBackend's remoteBrowserUrlBytes).
            // The start page's, as about:blank, which remote clients open as
            // the home page when there is none they can open
            // (main.qml _remoteBrowserEnv).
            readonly property string remoteAddress: (_isManager() ? _webAddress : address) || "about:blank"
            readonly property string remoteTitle: _isManager() ? _webTitle : (title || "")
            property string _webAddress: ""
            property string _webTitle: ""
            // Whether the page is the bookmarks manager. A function, read
            // afresh when the address or title changes: a property bound to
            // it may not have followed yet.
            function _isManager() {
                return bookmarksShown || address === bookmarksPageUrl
            }
            function _keepWebPage() {
                if (_isManager()) return
                _webAddress = address
                _webTitle = title || ""
            }
            function openAddress(a) {
                _requestedUrl = a
                _leavingStartPage = startPageShown && !_isStartAddress(a)
                url = a
            }

            // ---- The start page (BrowserStartPage) ----
            // Shown while the page has nothing to show: made with no address,
            // as Split with Browser makes it without a home page, or at
            // about:blank, as Home goes to without one, and Back can come
            // back to. Not over the bookmarks manager, nor in a page an AI
            // tool opened, which may write into a blank page of its own. The
            // pane freezes the page under it (_browserFrozen); it covers all
            // of the page, so the native view goes at once, not once its
            // picture is drawn, which a blank page needs none of. Saved and
            // put back as its address is: "" or about:blank.
            readonly property bool startPageShown: !bookmarksShown && !_leavingStartPage && openedBy === ""
                                                   && _isStartAddress(address)
            // An address asked for from the start page, until the page shows
            // it: from about:blank, `url` reads that one until the load
            // starts, and the start page goes as it is asked.
            property bool _leavingStartPage: false
            function _isStartAddress(a) { return a === "" || a === "about:blank" }
            /// Whether the start page's field has the keyboard (SplitPane
            /// _addressEditing).
            function startPageTyping() { return startPage.typing() }
            onStartPageShownChanged: if (startPageShown && frozen) hideUnderCover()
            // So is a page made in a pane sliding in (SplitPane _slideRole),
            // which has had nothing to show yet: its picture is drawn as it
            // comes.
            onFrozenChanged: if (frozen && (startPageShown || (!!_owningPane && _owningPane._slideRole === "enter")))
                                 hideUnderCover()
            // The keyboard given to the page goes to the start page's field
            // while it is shown.
            onActiveFocusChanged: if (activeFocus && startPageShown) startPage.takeKeyboard()
            BrowserStartPage {
                id: startPage
                anchors.fill: parent
                page: webPage
                shown: webPage.startPageShown
            }

            // ---- The page's zoom ----
            // Its own, from Zoom In and Zoom Out (TerminalWindow), in Safari's
            // steps (Utils.browserZoomSteps), over Settings > Web > Page Zoom;
            // 0 follows that setting. It goes with the page through splits,
            // swaps and promotions, but is not saved with the layout: a page
            // put back, as at launch, follows the setting again. A pinch's
            // magnification is the view's own, over this one; Actual Page
            // Size puts both back.
            property int zoomPercent: 0
            readonly property int shownZoomPercent: zoomPercent > 0 ? zoomPercent : appSettings.webDefaultZoom
            readonly property var _zoomSteps: Utils.browserZoomSteps
            readonly property bool canZoomIn: shownZoomPercent < _zoomSteps[_zoomSteps.length - 1]
            readonly property bool canZoomOut: shownZoomPercent > _zoomSteps[0]
            /// One step in (`by` > 0) or out: to the next of the steps past
            /// the zoom shown, from one between two too.
            function zoomBy(by) {
                var steps = _zoomSteps, now = shownZoomPercent, i
                if (by > 0) {
                    for (i = 0; i < steps.length; i++)
                        if (steps[i] > now) { zoomPercent = steps[i]; return }
                } else {
                    for (i = steps.length - 1; i >= 0; i--)
                        if (steps[i] < now) { zoomPercent = steps[i]; return }
                }
            }
            /// Actual Page Size: the setting's zoom, and no magnification.
            function actualSize() {
                zoomPercent = 0
                resetMagnification()
            }
            property string _loadError: ""
            onLoadFailed: function(failedUrl, error) { _loadError = error || qsTr("The page could not be opened.") }
            onLoadingChanged: {
                if (loading) _loadError = ""
                else recordTimer.restart()
            }
            // The bookmarks manager's requests (NativeWebView.bookmarksHandler),
            // each carried out on the app's bookmarks (BrowsingStore), which
            // the answer brings back as they are then. A bookmark opens here,
            // and only a web page's address does.
            bookmarksHandler: function(request) { return webPage._bookmarksRequest(request) }
            function _bookmarksRequest(r) {
                var error = ""
                switch (r.op) {
                // Back to the page the manager was opened from; with none,
                // to the home page, or a blank page.
                case "close":
                    if (canGoBack) goBack()
                    else openAddress(appSettings.webHomePage || "about:blank")
                    break
                case "open":
                    var u = browsingStore.bookmarkUrl(r.id)
                    if (browsingStore.canBookmark(u)) openAddress(u)
                    else error = qsTr("The bookmark is no longer there.")
                    break
                case "edit":
                    if (browsingStore.bookmarkUrl(r.id) === "")
                        error = qsTr("The bookmark is no longer there.")
                    else if (!browsingStore.editBookmark(r.id, r.title, Utils.browserUrl(r.url, "")))
                        error = qsTr("The bookmark was not saved: its address must be a web page's, starting with http:// or https://.")
                    break
                case "delete":
                    if (!browsingStore.deleteBookmark(r.id) && !browsingStore.deleteFolder(r.id))
                        error = qsTr("It is no longer there.")
                    break
                // The page sends no empty name: a folder gone meanwhile, as
                // deleted in another pane's manager, is what fails.
                case "addFolder":
                    if (browsingStore.addFolder(r.name, r.parentId) === "")
                        error = r.name.trim() === "" ? qsTr("The folder was not made: give it a name.")
                                                     : qsTr("The folder was not made: the folder to hold it is no longer there.")
                    break
                case "renameFolder":
                    if (!browsingStore.renameFolder(r.id, r.name))
                        error = r.name.trim() === "" ? qsTr("The folder was not renamed: give it a name.")
                                                     : qsTr("The folder is no longer there.")
                    break
                case "move":
                    if (!browsingStore.moveNode(r.id, r.folderId, r.index))
                        error = qsTr("It cannot go there.")
                    break
                }
                return { tree: browsingStore.bookmarkTree(), error: error, dark: appRoot.browserDark,
                         rootName: browsingStore.rootName, nameMax: browsingStore.titleKept,
                         urlMax: browsingStore.urlKept }
            }
            // A change made elsewhere, as by another pane's Bookmarks menu,
            // shows in the manager at once.
            Connections {
                target: browsingStore
                enabled: webPage.bookmarksShown
                function onBookmarksChanged() { webPage.refreshBookmarks() }
            }
            // So does a change of the toolbar's theme: the answer brings it.
            Connections {
                target: appRoot
                enabled: webPage.bookmarksShown
                function onBrowserDarkChanged() { webPage.refreshBookmarks() }
            }
            anchors.fill: parent
            // Inside the pane's Web Frame, when it has one.
            readonly property real _frameSide: place.pane ? place.pane._paneFrameSide : 0
            readonly property real _frameTopBottom: place.pane ? place.pane._paneFrameTopBottom : 0
            // While the pane is expanded, over the part of the tab it covers
            // (its paneArea).
            anchors.topMargin: (place.pane ? place.pane.paneHeaderHeight - place.pane._expandUp : 0)
                               + _frameTopBottom
            anchors.leftMargin: _inset + _frameSide - (place.pane ? place.pane._expandLeft : 0)
            anchors.rightMargin: _inset + _frameSide - (place.pane ? place.pane._expandRight : 0)
            anchors.bottomMargin: _inset + _frameTopBottom - (place.pane ? place.pane._expandDown : 0)
            cornerRadius: place.pane ? place.pane._paneFrameRadius : 0
            // Option-dragging the pane's edge from the page (edgeGrip): the
            // pane's quarters that have it, in the page. Its parent is the
            // pane, or a wrapper filling it (_reparentAsWrapper): the pane's
            // place, less the page's.
            optionGripAreas: place.pane ? place.pane._edgeGripAreasAt(x, y) : []
            // In the Dashboard's window only under its own start page.
            frozen: place.pane ? place.pane._browserFrozen : startPageShown
            nativeOpacity: place.pane ? place.pane._browserOpacity : 1
            contentBlocking: appSettings.browserBlockAds
            defaultZoom: shownZoomPercent / 100
        }
    }

    // A file pane's view (FilePaneView): a native view over the window, as a
    // page is (browserComponent), frozen and dimmed as one is, below the
    // pane's header and inside the focus border of a pane of a split. Text
    // is drawn in the font and colors of the profile the pane is drawn in
    // (effectiveProfile: the window's, as the pane has none of its own),
    // without the profile's screen effects; the font at 13 points, scaled
    // as the profile scales its own.
    Component {
        id: fileComponent
        FilePaneView {
            id: filePaneView
            // The pane showing this file, as a page's (browserComponent).
            property Item _owningPane: null
            // In that pane, or in the Dashboard's window (ContentPlace).
            readonly property ContentPlace place: ContentPlace { content: filePaneView }
            property var _connectionToken: null
            readonly property QtObject _profile: _owningPane ? _owningPane.effectiveProfile : null
            readonly property real _inset: place.pane && place.pane.parentSplitPane ? 1 : 0
            anchors.fill: parent
            // Inside the pane's File Frame, when it has one, as a page is in
            // its Web Frame.
            readonly property real _frameSide: place.pane ? place.pane._paneFrameSide : 0
            readonly property real _frameTopBottom: place.pane ? place.pane._paneFrameTopBottom : 0
            // While the pane is expanded, over the part of the tab it covers
            // (its paneArea).
            anchors.topMargin: (place.pane ? place.pane.paneHeaderHeight - place.pane._expandUp : 0)
                               + _frameTopBottom
            anchors.leftMargin: _inset + _frameSide - (place.pane ? place.pane._expandLeft : 0)
            anchors.rightMargin: _inset + _frameSide - (place.pane ? place.pane._expandRight : 0)
            anchors.bottomMargin: _inset + _frameTopBottom - (place.pane ? place.pane._expandDown : 0)
            cornerRadius: place.pane ? place.pane._paneFrameRadius : 0
            // Option-dragging the pane's edge from the view (edgeGrip), as
            // from a page.
            optionGripAreas: place.pane ? place.pane._edgeGripAreasAt(x, y) : []
            frozen: !!place.pane && place.pane._browserFrozen
            nativeOpacity: place.pane ? place.pane._browserOpacity : 1
            fontFamily: _profile && _profile.fontManager ? _profile.fontManager.fontFamily(_profile.fontName) : ""
            fontSource: _profile && _profile.fontManager ? _profile.fontManager.fontFilePath(_profile.fontName) : ""
            fontSize: 13 * (_profile && _profile.fontScaling > 0 ? _profile.fontScaling : 1)
            textColor: _profile ? _profile.fontColor : "#d8d8d8"
            backgroundColor: _profile ? _profile.backgroundColor : "#1e1e1e"
            // Settings > Editor > Text Colors, by group of languages.
            groupThemes: appSettings.fileGroupThemes
            groupBackgrounds: appSettings.fileGroupBackgrounds
            groupCustomBackgrounds: appSettings.fileGroupCustomBackgrounds
            // The file pane as AI tools know it (FileTools.js), as a page is
            // (browserComponent): its id, minted once as it is made and going
            // with it through splits, promotions and swaps; the session of
            // the AI tool that opened it or was handed it, which alone may
            // act in it, and how many file panes AI tools had opened by then;
            // "" and 0 for the person's; and whether it was handed it. Saved
            // with the layout (captureSplitTree).
            readonly property string fileId: appRoot.mintUuid()
            property string openedBy: ""
            property int openedOrder: 0
            property bool handedOver: false
            // The pane is the person's again: they took it back
            // (TerminalTabs.takeBackFromAI), or chose another file to show in
            // it, which the AI tool was not given. Saved now rather than by
            // the periodic save: a crash before that would bring the pane back
            // as the tool's.
            function takeBack() {
                if (openedBy === "") return
                openedBy = ""
                openedOrder = 0
                Qt.callLater(appRoot.saveSessionState)
            }
            onPersonOpenedFile: takeBack()
            // The pane is going with its tab or its own close: an AI tool's
            // ask for it is settled then.
            signal gone()
            Component.onDestruction: gone()
        }
    }

    // Where a pinch's two fingers are, or would be put down, on the device's
    // screen `view` (TouchScreenItem), its parent.
    component PinchFingers: Repeater {
        id: pinchFingers
        required property Item view
        model: 2
        Rectangle {
            readonly property point _at: index === 0 ? pinchFingers.view.pinchFinger : pinchFingers.view.pinchOther
            x: _at.x - width / 2
            y: _at.y - height / 2
            width: 28
            height: width
            radius: width / 2
            color: "#808e8e93"
            border.width: 1
            border.color: "#c0ffffff"
            visible: pinchFingers.view.pinchShown
        }
    }

    // A simulator pane's content: device `udid`'s screen (SimulatorView),
    // between the pane's header and its footer, zoomed as the footer says
    // (zoom), and, while it is not shown, what is happening, in the middle.
    // Made with no device, it picks one once the devices are known
    // (Utils.pickSimulatorDevice); a device picked, or chosen from the
    // header's device menu (showDevice), is booted if it is shut down, and
    // is the one the window bar's button opens next time. The pane gives the
    // device its appearance (deviceAppearance), once one is chosen, each time
    // its screen comes up. Shut down, from the device menu (shutDown) or
    // idle (main.qml simulatorIdle, which the pane tells of each use,
    // _noteUse), the device shows its Boot button.
    Component {
        id: simulatorComponent
        Item {
            id: simPane
            // The pane showing this screen, as a terminal's (terminalComponent).
            property Item _owningPane: null
            // In that pane, or in the Dashboard's window (ContentPlace).
            readonly property ContentPlace place: ContentPlace { content: simPane }
            property var _connectionToken: null
            // The device shown, by its identifier; "" while one is picked.
            property string udid: ""
            // The device's name when its pane was saved: shown should it be gone.
            property string savedName: ""
            // The device's name as the system gives it, else the one saved;
            // what the header shows, "Simulator" while neither is known.
            readonly property string knownName: screen.deviceName !== "" ? screen.deviceName : savedName
            readonly property string shownName: knownName !== "" ? knownName : qsTr("Simulator")
            // Waiting for the devices, to pick one (udid "").
            property bool _picking: false
            // Booting the device, until Apple's tool is done: a boot this
            // pane started.
            property bool _booting: false
            // Shutting the device down, until Apple's tool is done: a
            // shutdown CRT Plus started (main.qml shutDownSimulator).
            property bool _shuttingDown: false
            // Why no device could be picked or booted; "" for none.
            property string _problem: ""
            // A screenshot asked for and not done yet.
            property bool _shooting: false
            // What came of a screenshot, or of an appearance or a control
            // the device did not take, for a few seconds.
            property string _note: ""
            readonly property bool canScreenshot: screen.status === SimulatorView.Live && !_shooting
            // The device's controls, in the header and the footer, work
            // while its screen is up.
            readonly property bool canControl: screen.status === SimulatorView.Live
            // The device has a hinge, and how it is folded (SimulatorView's
            // foldable and posture): the footer's Fold, Half Open and Open.
            readonly property bool foldable: screen.foldable
            readonly property int posture: screen.posture
            // The app in front on the device, by its name, and whether its
            // home screen shows, none being (SimulatorView's frontApp and
            // homeScreen): what the sidebar card says (TabSidebar
            // cardTextOf). Neither once CRT Plus shuts the device down.
            readonly property string frontApp: _shuttingDown ? "" : screen.frontApp
            readonly property bool homeScreen: !_shuttingDown && screen.homeScreen
            // The device's own appearance as this pane gives it, saved with
            // the pane: "", the default, leaves the device as it is; "auto",
            // the Mac's, given it again whenever the Mac's changes; "dark";
            // or "light". Given whenever the screen comes up (Live, so
            // booted), and when the header's button changes it.
            property string deviceAppearance: ""
            readonly property bool _appearanceFollowsMac: deviceAppearance === "auto"
            // The Mac's appearance, for "auto".
            property bool _macDark: Qt.styleHints.colorScheme === Qt.ColorScheme.Dark
            on_MacDarkChanged: if (_appearanceFollowsMac) _giveAppearance()
            // Appearances asked for this device and not answered yet.
            property int _appearancesWaiting: 0
            // The header's audio input menu's last choice, by its request
            // (SimulatorDevices::setAudioInput), until it is answered; 0 for
            // none.
            property int _audioInputWaiting: 0
            // How the screen is drawn, saved with the pane: "fit", the
            // default, as large as the room allows, keeping its proportions;
            // "point", one point of the device to a point of the Mac's
            // screen; or "pixel", one pixel of the device to a pixel of the
            // Mac's screen. The footer's buttons change it. A screen larger
            // than the room scrolls, by the wheel and the scroll bars.
            property string zoom: "fit"
            // The Mac's screen's pixels to a point.
            readonly property real _dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
            // The screen's size zoomed, in points, while it is up; empty to
            // fit it, also when the size the zoom needs is not known.
            readonly property size _zoomedSize: {
                if (screen.status !== SimulatorView.Live) return Qt.size(0, 0)
                if (zoom === "point") return screen.pointSize
                if (zoom === "pixel") return Qt.size(screen.screenSize.width / _dpr, screen.screenSize.height / _dpr)
                return Qt.size(0, 0)
            }
            readonly property bool _zoomed: _zoomedSize.width > 0 && _zoomedSize.height > 0
            // Room for the device's body around the screen.
            readonly property real _bodyRoom: 22
            // `v` points, on the nearest whole pixel of the Mac's screen.
            function _onPixel(v) { return Math.round(v * _dpr) / _dpr }
            // Zoomed anew, or its screen another size: the screen is shown
            // from its top, centred across.
            on_ZoomedSizeChanged: {
                screenArea.contentX = Math.max(0, Math.round((_zoomedSize.width + 2 * _bodyRoom - screenArea.width) / 2))
                screenArea.contentY = 0
            }
            // What this Mac lacks for the pane to show a device, as
            // SimulatorDevices.setup has it (setupScreen says what to do);
            // null for nothing. As it was when the pane looked: devices
            // found for another pane or the device menu since boot none
            // here, Try Again picks one.
            property var _setup: null
            // Looking what it is, for a pane whose device is known.
            property bool _checking: false
            // The header's word for what the device is doing.
            readonly property string shortStatus: {
                if (_note !== "") return _note
                if (_picking || _checking) return qsTr("Looking…")
                if (_setup) return setupScreen.title
                if (_booting) return qsTr("Booting…")
                if (_shuttingDown) return qsTr("Shutting Down…")
                if (_problem !== "") return qsTr("Failed")
                switch (screen.status) {
                case SimulatorView.NoXcode: return qsTr("No Xcode")
                case SimulatorView.NotFound: return qsTr("Not Found")
                case SimulatorView.NotBooted: return qsTr("Not Booted")
                case SimulatorView.Connecting: return qsTr("Connecting…")
                case SimulatorView.Live: return qsTr("Live")
                default: return qsTr("Failed")
                }
            }
            // What the middle of the pane says while the screen is not shown.
            readonly property string _centreText: {
                if (_picking || _checking) return qsTr("Looking for a simulated device…")
                if (_problem !== "") return _problem
                if (_booting) return qsTr("Booting %1…").arg(shownName)
                if (_shuttingDown) return qsTr("Shutting down %1…").arg(shownName)
                if (screen.status === SimulatorView.NotFound && udid !== "" && savedName !== "")
                    return qsTr("%1 is no longer available").arg(savedName)
                return screen.statusMessage
            }
            // Whether `point`, in `item`, is on the live screen, where Option
            // is a pinch and not the pane's edge dragged (edgeGrips).
            function screenContains(item, point) {
                return screen.screenContains(screen.mapFromItem(item, point))
            }
            // A press on it, for its pane (SplitPane._connectSimulatorToPane).
            signal pressed()

            // The pane as AI tools know it (main.qml carryOutBrowserRequest,
            // SimulatorTools.js), as a browser pane is known (browserComponent):
            // its id, minted once as it is made, which goes with it through
            // splits, promotions and swaps; the binding reads nothing that
            // changes, so it never runs again.
            readonly property string simulatorId: appRoot.mintUuid()
            // The session of the AI tool that opened it, which alone may act
            // in it, and how many simulator panes AI tools had opened by then,
            // so that the one a tool opened last is found; "" and 0 for one
            // the person opened; and whether they handed it over to the tool.
            // Saved with the layout (captureSplitTree).
            property string openedBy: ""
            property int openedOrder: 0
            property bool handedOver: false
            // The width of its screen to its height, 0 before it is shown.
            readonly property real screenShape: Utils.shapeOf(screen.screenSize)
            // The pane is going with its tab or its pane: an AI tool's action
            // still waiting on it is answered then.
            signal gone()
            Component.onDestruction: gone()

            /// Show device `id`, booting it if the devices last looked up have
            /// it shut down; the window bar's button opens it next time. The
            /// header's device menu calls it (TerminalTabs' simulatorMenu).
            function showDevice(id) {
                _picking = false
                _setup = null
                _problem = ""
                _note = ""
                if (id !== udid) {
                    // A boot, shutdown, screenshot, appearance or audio
                    // input of the device shown before is no longer waited
                    // for: its result is that device's. One this pane is
                    // still booting is shut down, unless another pane shows
                    // it (_dropBoot).
                    _dropBoot()
                    _shuttingDown = false
                    _shooting = false
                    _appearancesWaiting = 0
                    _audioInputWaiting = 0
                }
                udid = id
                _noteUse()
                appSettings.simulatorLastDevice = id
                var list = simulatorDevices.devices
                for (var i = 0; i < list.length; i++) {
                    if (list[i].udid === id) {
                        if (!list[i].booted) boot()
                        break
                    }
                }
            }
            /// Boot the device shown; not while a shutdown of it runs, which
            /// would end the boot.
            function boot() {
                if (udid === "" || _booting || _shuttingDown) return
                _booting = true
                _problem = ""
                _noteUse()
                simulatorDevices.boot(udid)
            }
            /// Tell main.qml's simulatorIdle that the device shown was used
            /// from this pane: its idle time starts again.
            function _noteUse() {
                if (udid !== "") appRoot.simulatorIdle.noteUse(udid)
            }
            /// Let go of the device's boot, when this pane started one that
            /// is not done: the device is shut down, unless another
            /// simulator pane shows it (main.qml shutDownSimulatorUnlessShown).
            /// Showing another device calls it, and so does closing the pane
            /// (SplitPane.destroyAllSessions).
            function _dropBoot() {
                if (!_booting) return
                _booting = false
                appRoot.shutDownSimulatorUnlessShown(udid)
            }
            function screenshot() {
                if (!canScreenshot) return
                _shooting = true
                _note = ""
                simulatorDevices.screenshot(udid, shownName, screen.displayId)
            }
            /// One of the device's controls, from the header or the footer:
            /// "home", "lock", "volumeUp", "volumeDown", "rotateLeft",
            /// "rotateRight", "shake", "appSwitcher", or for a device with a
            /// hinge, "fold", "halfOpen" or "open" (SimulatorView). Should the
            /// device not take it, the header says `failed` for a few
            /// seconds; not once another device is shown.
            function control(name, failed) {
                if (!canControl) return
                var device = udid
                var done = function(ok) {
                    if (ok || device !== simPane.udid) return
                    simPane._note = failed
                    noteTimer.restart()
                }
                switch (name) {
                case "home": screen.pressButton(SimulatorView.Home, done); break
                case "lock": screen.pressButton(SimulatorView.Lock, done); break
                case "volumeUp": screen.pressButton(SimulatorView.VolumeUp, done); break
                case "volumeDown": screen.pressButton(SimulatorView.VolumeDown, done); break
                case "rotateLeft": screen.rotateLeft(done); break
                case "rotateRight": screen.rotateRight(done); break
                case "shake": screen.shake(done); break
                case "appSwitcher": screen.openAppSwitcher(done); break
                case "fold": screen.setPosture(SimulatorView.Folded, done); break
                case "halfOpen": screen.setPosture(SimulatorView.HalfOpen, done); break
                case "open": screen.setPosture(SimulatorView.Open, done); break
                }
            }
            /// The header's appearance button: the next of Unchanged,
            /// Automatic, Dark and Light, given to the device at once if it is
            /// up; Unchanged leaves it as it is now.
            function nextDeviceAppearance() {
                deviceAppearance = deviceAppearance === "auto" ? "dark"
                                 : deviceAppearance === "dark" ? "light"
                                 : deviceAppearance === "light" ? "" : "auto"
                _giveAppearance()
            }
            /// Give the device the appearance this pane gives it, while its
            /// screen is up; nothing while it is left Unchanged, nor for a
            /// device not shown, not booted, or not chosen yet. Returns the
            /// one asked for, "dark" or "light", or "" for none.
            function _giveAppearance() {
                if (deviceAppearance === "" || udid === "" || screen.status !== SimulatorView.Live) return ""
                _noteUse()
                _appearancesWaiting++
                var asked = _appearanceFollowsMac ? (_macDark ? "dark" : "light") : deviceAppearance
                simulatorDevices.setAppearance(udid, asked)
                return asked
            }
            /// Have the device hear the Mac's audio input `uid`, as the
            /// header's audio input menu does (TerminalTabs'
            /// simulatorAudioMenu): one SimulatorDevices' lookUpAudioInput
            /// gave, or "" for the Mac's default input, whichever that is.
            /// Booted or not: the device keeps it (CoreSimulator saves it
            /// with the device), so the pane does not. Should the device not
            /// take it, the header says so for a few seconds.
            function setAudioInput(uid) {
                if (udid === "") return
                _noteUse()
                _audioInputWaiting = simulatorDevices.setAudioInput(udid, uid)
            }
            function _pick() {
                _picking = false
                var chosen = Utils.pickSimulatorDevice(simulatorDevices.devices, appSettings.simulatorLastDevice)
                if (chosen === "") {
                    _setup = simulatorDevices.setup.problem ? simulatorDevices.setup : null
                    _problem = simulatorDevices.error !== "" ? simulatorDevices.error
                                                             : qsTr("No simulated device is available")
                } else
                    showDevice(chosen)
            }
            /// Look again for what the pane lacked, from its setup screen: a
            /// device to pick, or, its device known, an Xcode to show it.
            function tryAgain() {
                _setup = null
                _problem = ""
                if (udid === "") _picking = true
                else _checking = true
                simulatorDevices.refresh()
            }
            // The screen's status changed: without an Xcode to show the
            // pane's device, what this Mac lacks is looked up.
            function _lookAtSetup() {
                if (udid === "") return
                _setup = null
                _checking = screen.status === SimulatorView.NoXcode
                if (_checking) simulatorDevices.refresh()
            }
            // The devices were looked up: what this Mac lacks for the pane's
            // device now, or, with nothing lacking any more, the device
            // looked for again.
            function _takeSetup() {
                _checking = false
                if (udid === "" || screen.status !== SimulatorView.NoXcode) return
                _setup = simulatorDevices.setup.noTools ? simulatorDevices.setup : null
                if (!_setup) screen.lookAgain()
            }
            Component.onCompleted: {
                if (udid !== "") {
                    _noteUse()
                    return
                }
                _picking = true
                simulatorDevices.refresh()
            }

            // ---- What AI tools do here (SimulatorTools.js), each as the
            // person's button or menu does it. A `done` is called once, with
            // (ok, error) unless it says otherwise; not once the pane is gone.

            /// done() once what the pane says of its device is so now, or a
            /// few seconds on when the device does not answer: a pane not
            /// shown has stopped following it (SimulatorView::follow). With
            /// `use`, for a tool that goes on to use the device, it is
            /// followed for a while after. Called before any of the others
            /// (SimulatorTools' _whenCurrent).
            function agentCurrent(use, done) { screen.follow(use, done) }
            /// The pane as SIMULATOR_LIST lists it, but for its id, its tab and
            /// whose it is, which SimulatorTools adds. "live" only while its
            /// screen is the device's now (agentCurrent).
            function agentState() {
                var live = screen.status === SimulatorView.Live && screen.isCurrent()
                // As the header says it (shortStatus), but a screen up is
                // live even while Apple's tool has not said it booted it.
                var status, problem = ""
                if (_picking) status = "looking"
                else if (_shuttingDown) status = "shutting down"
                else if (live) status = "live"
                else if (_booting) status = "booting"
                else if (_problem !== "") {
                    status = _setup && _setup.noTools ? "no xcode" : "failed"
                    problem = _problem
                } else {
                    switch (screen.status) {
                    case SimulatorView.NoXcode: status = "no xcode"; problem = screen.statusMessage; break
                    case SimulatorView.NotFound: status = "not found"; problem = _centreText; break
                    case SimulatorView.NotBooted: status = "not booted"; break
                    case SimulatorView.Connecting: status = "connecting"; break
                    case SimulatorView.Live: status = "connecting"; problem = "its screen does not answer"; break
                    default: status = "failed"; problem = screen.statusMessage
                    }
                }
                var state = { device: agentDeviceName(), udid: udid, status: status, foldable: foldable,
                              appearance: deviceAppearance === "" ? "unchanged" : deviceAppearance, zoom: zoom }
                if (problem !== "") state.problem = problem
                if (live) {
                    state.width = screen.pointSize.width
                    state.height = screen.pointSize.height
                    state.orientation = ["portrait", "landscape_left", "portrait_upside_down",
                                         "landscape_right"][screen.orientation] || "portrait"
                    var postureName = ["", "folded", "unfolded", "half_open", "open"][simPane.posture] || ""
                    if (foldable && postureName !== "") state.posture = postureName
                    state.home_screen = homeScreen
                }
                if (frontApp !== "") state.front_app = frontApp
                return state
            }
            /// The device's name: the pane's, else the one the devices looked
            /// up last give it, as a pane just opened has not looked at its
            /// device yet; "" while neither has it.
            function agentDeviceName() {
                if (knownName !== "") return knownName
                var list = simulatorDevices.devices
                for (var i = 0; i < list.length; i++)
                    if (list[i].udid === udid) return list[i].name
                return ""
            }
            /// A finger down at (x, y), in the screen's points as it is seen,
            /// and lifted 50 ms later.
            function agentTap(x, y, done) { screen.tap(x, y, done) }
            /// A finger dragged from (x1, y1) to (x2, y2) over `ms`.
            function agentSwipe(x1, y1, x2, y2, ms, done) { screen.swipe(x1, y1, x2, y2, ms, done) }
            /// A finger held still at (x, y) for `ms`, then lifted: a swipe
            /// that goes nowhere (SimulatorView::swipe).
            function agentLongPress(x, y, ms, done) { screen.swipe(x, y, x, y, ms, done) }
            /// `text` typed on the device's hardware keyboard, then `key`
            /// ("return", "tab", "escape", "backspace", "delete", "up", "down",
            /// "left" or "right"; "" for none) pressed `times` times.
            function agentType(text, key, times, done) {
                var keys = { "return": SimulatorView.ReturnKey, "tab": SimulatorView.TabKey,
                             "escape": SimulatorView.EscapeKey, "backspace": SimulatorView.BackspaceKey,
                             "delete": SimulatorView.DeleteKey, "up": SimulatorView.UpKey,
                             "down": SimulatorView.DownKey, "left": SimulatorView.LeftKey,
                             "right": SimulatorView.RightKey }
                var pressKey = function() {
                    if (key === "") done(true, "")
                    else if (keys[key] === undefined) done(false, "The keyboard has no such key")
                    else screen.pressKey(keys[key], times, done)
                }
                if (text === "") {
                    pressKey()
                    return
                }
                screen.typeText(text, function(ok, error) {
                    if (ok) pressKey()
                    else done(false, error)
                })
            }
            /// The index of the first character of `text` agentType cannot
            /// type, or -1.
            function agentUntypableAt(text) { return screen.untypableAt(text) }
            /// The frame shown now as a PNG in the app's temp folder; `done`
            /// is called with (ok, error, result), result { path, width,
            /// height, pointWidth, pointHeight } (SimulatorView::saveScreenshot).
            /// Not the header's screenshot, which Apple's tool saves on the
            /// Desktop.
            function agentScreenshot(done) { screen.saveScreenshot(done) }
            /// One of the device's buttons, as the header and the footer press
            /// it: "home", "lock", "volume_up", "volume_down" or
            /// "app_switcher".
            function agentPress(button, done) {
                switch (button) {
                case "home": screen.pressButton(SimulatorView.Home, done); return
                case "lock": screen.pressButton(SimulatorView.Lock, done); return
                case "volume_up": screen.pressButton(SimulatorView.VolumeUp, done); return
                case "volume_down": screen.pressButton(SimulatorView.VolumeDown, done); return
                case "app_switcher": screen.openAppSwitcher(done); return
                }
                done(false, "The device has no such button")
            }
            /// Shake, turn, fold, boot or shut down the device, as the footer
            /// and the device menu do: "shake", "rotate_left", "rotate_right",
            /// "fold", "half_open", "open", "boot" or "shut_down".
            function agentDevice(action, done) {
                switch (action) {
                case "shake": screen.shake(done); return
                case "rotate_left": screen.rotateLeft(done); return
                case "rotate_right": screen.rotateRight(done); return
                case "fold": screen.setPosture(SimulatorView.Folded, done); return
                case "half_open": screen.setPosture(SimulatorView.HalfOpen, done); return
                case "open": screen.setPosture(SimulatorView.Open, done); return
                case "boot": _agentBoot(done); return
                case "shut_down": _agentShutDown(done); return
                }
                done(false, "The device cannot do that")
            }
            /// Boot the device shown, as the Boot button does; done once Apple's
            /// tool has, or at once when its screen is up. The handlers below
            /// keep their own reference to simulatorDevices: they may run once
            /// the pane is gone.
            function _agentBoot(done) {
                if (udid === "") {
                    done(false, "No device is shown yet")
                    return
                }
                if (screen.status === SimulatorView.Live && !_shuttingDown) {
                    done(true, "")
                    return
                }
                if (_shuttingDown) {
                    done(false, "The device is being shut down: boot it once it is")
                    return
                }
                var device = udid, devices = simulatorDevices
                var finished = function(id, ok, error) {
                    if (id !== device) return
                    devices.bootFinished.disconnect(finished)
                    done(ok, error)
                }
                devices.bootFinished.connect(finished)
                // One this pane started already is waited for as it is.
                if (!_booting) boot()
            }
            /// Shut the device shown down, as the device menu's X does (main.qml
            /// shutDownSimulator); done once Apple's tool has.
            function _agentShutDown(done) {
                if (udid === "") {
                    done(false, "No device is shown yet")
                    return
                }
                var device = udid, devices = simulatorDevices
                var finished = function(id, ok, error) {
                    if (id !== device) return
                    devices.shutdownFinished.disconnect(finished)
                    done(ok, error)
                }
                devices.shutdownFinished.connect(finished)
                appRoot.shutDownSimulator(device)
            }
            /// Set the appearance this pane gives its device, as the header's
            /// button does: "unchanged", "auto", "dark" or "light". `done` is
            /// called with (given, error): given true once the device has it,
            /// false with no error when it is not given now (left unchanged,
            /// or the screen not up), and an error when it could not be.
            function agentAppearance(appearance, done) {
                deviceAppearance = appearance === "unchanged" ? "" : appearance
                var device = udid, devices = simulatorDevices
                var asked = _giveAppearance()
                if (asked === "") {
                    done(false, "")
                    return
                }
                // Answered in the order asked: the first answer for this
                // device and appearance is this one's, or one just like it.
                var finished = function(id, given, ok, error) {
                    if (id !== device || given !== asked) return
                    devices.appearanceFinished.disconnect(finished)
                    done(ok, ok ? "" : error)
                }
                devices.appearanceFinished.connect(finished)
            }
            /// Which of the Mac's audio inputs the device hears, and the ones
            /// it can hear: with `uid` not null, the device made to hear that
            /// one first, as the header's audio input menu does
            /// (setAudioInput). `done` is called with (ok, error, state),
            /// state as SimulatorDevices' audioInputFinished gives it.
            function agentAudioInput(uid, done) {
                if (udid === "") {
                    done(false, "No device is shown yet", {})
                    return
                }
                var devices = simulatorDevices
                if (uid !== null) _noteUse()
                var request = uid === null ? devices.lookUpAudioInput(udid) : devices.setAudioInput(udid, uid)
                // Answered from the event loop, never within the call.
                var finished = function(id, device, ok, error, state) {
                    if (id !== request) return
                    devices.audioInputFinished.disconnect(finished)
                    done(ok, ok ? "" : error, state)
                }
                devices.audioInputFinished.connect(finished)
            }
            /// Show device `id` and draw it at `zoom` ("fit", "point" or
            /// "pixel"), as the device menu and the footer do; "" leaves
            /// either as it is.
            function agentShow(id, newZoom) {
                if (newZoom !== "") zoom = newZoom
                if (id !== "" && id !== udid) showDevice(id)
            }
            Connections {
                target: simulatorDevices
                function onDevicesChanged() {
                    if (simPane._picking) simPane._pick()
                    else simPane._takeSetup()
                }
                function onBootFinished(device, ok, error) {
                    if (!simPane._booting || device !== simPane.udid) return
                    simPane._booting = false
                    if (!ok) simPane._problem = error
                }
                function onShutdownFinished(device, ok, error) {
                    if (!simPane._shuttingDown || device !== simPane.udid) return
                    simPane._shuttingDown = false
                    if (ok) return
                    simPane._note = qsTr("Shut Down Failed")
                    noteTimer.restart()
                }
                function onScreenshotFinished(device, ok, pathOrError) {
                    if (!simPane._shooting || device !== simPane.udid) return
                    simPane._shooting = false
                    simPane._note = ok ? qsTr("Saved to the Desktop") : qsTr("Screenshot Failed")
                    noteTimer.restart()
                }
                // Answered in the order asked (SimulatorDevices::setAppearance):
                // only the last answer counts, the ones before it were set over.
                function onAppearanceFinished(device, appearance, ok, error) {
                    if (device !== simPane.udid || simPane._appearancesWaiting === 0) return
                    simPane._appearancesWaiting--
                    if (ok || simPane._appearancesWaiting > 0) return
                    simPane._note = qsTr("Appearance Failed")
                    noteTimer.restart()
                }
                // Only the menu's last choice: the ones before it were set
                // over (SimulatorDevices::setAudioInput runs them in order).
                function onAudioInputFinished(request, device, ok, error, state) {
                    if (request !== simPane._audioInputWaiting) return
                    simPane._audioInputWaiting = 0
                    if (ok) return
                    simPane._note = qsTr("Audio Input Failed")
                    noteTimer.restart()
                }
            }
            // The device shown is being shut down, from this pane's menu or
            // another's, or idle: a boot this pane started is over, as the
            // shutdown ends it.
            Connections {
                target: appRoot
                function onSimulatorShuttingDown(device) {
                    if (device !== simPane.udid) return
                    simPane._booting = false
                    simPane._shuttingDown = true
                }
            }
            Timer {
                id: noteTimer
                interval: 3000
                onTriggered: simPane._note = ""
            }

            // Inside the focus border, which a pane in a split has, between
            // the header and the footer, which cover the border. Where its
            // pane is drawn while it slides, grows or is expanded (paneArea).
            readonly property real _inset: place.pane && place.pane.parentSplitPane ? 1 : 0
            anchors.fill: parent
            anchors.topMargin: place.pane ? place.pane.paneHeaderHeight - place.pane._expandUp : 0
            anchors.leftMargin: _inset - (place.pane ? place.pane._expandLeft : 0)
            anchors.rightMargin: _inset - (place.pane ? place.pane._expandRight : 0)
            anchors.bottomMargin: place.pane ? place.pane.simulatorFooterHeight - place.pane._expandDown : _inset
            // The pane's Simulator Frame's borders, drawn over the edges of
            // this item (SplitPane's paneFrame): the room for the screen is
            // inside them.
            readonly property real _frameSide: place.pane ? place.pane._paneFrameSide : 0
            readonly property real _frameTopBottom: place.pane ? place.pane._paneFrameTopBottom : 0
            // The device drawn, its body round its screen: a right click on
            // it is not the pane's (SplitPane's paneFrameMenu).
            readonly property Item deviceBody: simBody

            // Settings > Simulator > Pane.
            Rectangle {
                anchors.fill: parent
                color: appRoot.simulatorPaneDark ? "#1c1c1d" : "#ececef"
            }
            // A press beside the screen, also on the frame.
            TapHandler {
                onPressedChanged: if (pressed) simPane.pressed()
            }
            // The screen in the device's body: fitted in the room, or zoomed
            // and centred in it, or, larger than the room, with room for the
            // body around it, scrolled by the wheel and the scroll bars. A
            // drag is never a scroll (no acceptedButtons): on the screen it
            // is a touch. The zoomed screen starts on a whole pixel.
            Flickable {
                id: screenArea
                anchors.fill: parent
                anchors.leftMargin: simPane._frameSide
                anchors.rightMargin: simPane._frameSide
                anchors.topMargin: simPane._frameTopBottom
                anchors.bottomMargin: simPane._frameTopBottom
                clip: true
                acceptedButtons: Qt.NoButton
                boundsBehavior: Flickable.StopAtBounds
                pixelAligned: true
                contentWidth: simPane._zoomed ? Math.max(width, simPane._zoomedSize.width + 2 * simPane._bodyRoom) : width
                contentHeight: simPane._zoomed ? Math.max(height, simPane._zoomedSize.height + 2 * simPane._bodyRoom) : height
                ScrollBar.vertical: ScrollBar { focusPolicy: Qt.NoFocus }
                ScrollBar.horizontal: ScrollBar { focusPolicy: Qt.NoFocus }

                // The device's body around its screen, so the screen reads as
                // a device whatever its appearance and the pane's. The screen
                // is fitted in `screen` as SimulatorView fits it, turned as
                // the device is held, its size as seen; its corners are
                // see-through, so the body shows in them. Each corner of the
                // body is the screen's corner (SimulatorView's topLeftRadius
                // and the others: the device type's own, and a corner may
                // differ from the rest) grown by the bezel, so the bezel is
                // as wide round the corners as along the sides.
                Rectangle {
                    id: simBody
                    objectName: "deviceBody"
                    readonly property real _scale: screen.screenSize.width > 0 && screen.screenSize.height > 0
                            ? Math.min(screen.width / screen.screenSize.width, screen.height / screen.screenSize.height) : 0
                    readonly property real _w: screen.screenSize.width * _scale
                    readonly property real _h: screen.screenSize.height * _scale
                    readonly property real _bezel: 10
                    visible: screen.status === SimulatorView.Live && _scale > 0
                    x: screen.x + (screen.width - _w) / 2 - _bezel
                    y: screen.y + (screen.height - _h) / 2 - _bezel
                    width: _w + 2 * _bezel
                    height: _h + 2 * _bezel
                    topLeftRadius: screen.topLeftRadius * _scale + _bezel
                    topRightRadius: screen.topRightRadius * _scale + _bezel
                    bottomRightRadius: screen.bottomRightRadius * _scale + _bezel
                    bottomLeftRadius: screen.bottomLeftRadius * _scale + _bezel
                    color: "#0b0b0c"
                    border.width: 1
                    border.color: appRoot.simulatorPaneDark ? "#48484a" : "#2c2c2e"
                }
                SimulatorView {
                    id: screen
                    x: simPane._zoomed ? simPane._onPixel((screenArea.contentWidth - width) / 2) : simPane._bodyRoom
                    y: simPane._zoomed ? simPane._onPixel((screenArea.contentHeight - height) / 2) : simPane._bodyRoom
                    width: simPane._zoomed ? simPane._zoomedSize.width
                                           : Math.max(0, screenArea.width - 2 * simPane._bodyRoom)
                    height: simPane._zoomed ? simPane._zoomedSize.height
                                            : Math.max(0, screenArea.height - 2 * simPane._bodyRoom)
                    udid: simPane.udid
                    // Its screen is followed while it shows: not while its tab is
                    // not in front (hidden), nor while its window is minimised,
                    // but for an AI tool that uses it (agentCurrent).
                    active: simPane.place.window.visibility !== Window.Minimized
                            && simPane.place.window.visibility !== Window.Hidden
                    // A press on the screen; the view takes it too, as a touch.
                    TapHandler {
                        onPressedChanged: if (pressed) simPane.pressed()
                    }
                    // The screen come up counts as a use: a device booted
                    // while the pane shows it starts its idle time then.
                    onStatusChanged: {
                        simPane._lookAtSetup()
                        if (status !== SimulatorView.Live) return
                        simPane._noteUse()
                        simPane._giveAppearance()
                    }
                    onInputSent: simPane._noteUse()

                    PinchFingers { view: screen }
                }
            }
            // In the room for the screen, inside the frame.
            Column {
                anchors.centerIn: screenArea
                width: Math.min(screenArea.width - 32, 360)
                spacing: 12
                visible: screen.status !== SimulatorView.Live && !setupScreen.visible
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: simPane._centreText
                    font.pixelSize: 13
                    color: appRoot.simulatorPaneDark ? "#e8e8ea" : "#1c1c1e"
                    opacity: 0.7
                }
                Button {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: screen.status === SimulatorView.NotBooted && !simPane._booting
                             && !simPane._shuttingDown && simPane._problem === "" && simPane.udid !== ""
                    text: qsTr("Boot")
                    focusPolicy: Qt.NoFocus
                    onClicked: simPane.boot()
                }
            }
            DeviceSetupScreen {
                id: setupScreen
                anchors.fill: screenArea
                setup: simPane._setup
                dark: appRoot.simulatorPaneDark
                onTryAgain: simPane.tryAgain()
            }
        }
    }

    // An Android pane's content: the screen of the Android emulator that
    // runs AVD `avd` (AndroidEmulatorView), between the pane's header and its
    // footer, fitted in the room, and, while it is not shown, what is
    // happening, in the middle. Laid out and drawn as a simulator pane's
    // (simulatorComponent), in Settings > Simulator's colors and frame.
    // Made with no AVD, it picks one once the AVDs are known
    // (Utils.pickAndroidDevice); one picked, or chosen from the header's AVD menu
    // (showDevice), is booted if no emulator runs it, and is the one Split
    // with Android Simulator shows next time. The emulator keeps running
    // once the pane closes, as a simulated device does, unless the pane
    // booted it and the boot is not done (_dropBoot); the AVD menu shuts it
    // down. Its screen takes the keys typed while the pane has the focus
    // (a FocusScope, so the screen has it as the pane gets it).
    Component {
        id: androidComponent
        FocusScope {
            id: androidPane
            // The pane showing this screen, as a terminal's (terminalComponent).
            property Item _owningPane: null
            // In that pane, or in the Dashboard's window (ContentPlace).
            readonly property ContentPlace place: ContentPlace { content: androidPane }
            property var _connectionToken: null
            // The AVD shown, by its name; "" while one is picked.
            property string avd: ""
            // What the header shows, "Android Emulator" while none is picked.
            readonly property string shownName: avd !== "" ? avd : qsTr("Android Emulator")
            // Waiting for the AVDs, to pick one (avd "").
            property bool _picking: false
            // Booting the AVD's emulator, until AndroidEmulators is done: a
            // boot this pane started.
            property bool _booting: false
            // Shutting the emulator down, until AndroidEmulators is done: a
            // shutdown CRT Plus started (main.qml shutDownAndroid).
            property bool _shuttingDown: false
            // Why no AVD could be picked or booted; "" for none.
            property string _problem: ""
            // A screenshot asked for and not done yet.
            property bool _shooting: false
            // What came of a screenshot, or of an appearance, a button or a
            // key the device did not take, for a few seconds.
            property string _note: ""
            readonly property bool canScreenshot: screen.status === AndroidEmulatorView.Live && !_shooting
            // The device's controls, in the header and the footer, work
            // while its screen is up.
            readonly property bool canControl: screen.status === AndroidEmulatorView.Live
            // The device's own appearance as this pane gives it, saved with
            // the pane, as a simulator pane's (simulatorComponent): "", the
            // default, leaves the device as it is; "auto", the Mac's, given
            // it again whenever the Mac's changes; "dark"; or "light". Given
            // whenever the screen comes up (Live, so booted), and when the
            // header's button changes it.
            property string deviceAppearance: ""
            readonly property bool _appearanceFollowsMac: deviceAppearance === "auto"
            // The Mac's appearance, for "auto".
            property bool _macDark: Qt.styleHints.colorScheme === Qt.ColorScheme.Dark
            on_MacDarkChanged: if (_appearanceFollowsMac) _giveAppearance()
            // Appearances asked for this AVD and not answered yet.
            property int _appearancesWaiting: 0
            // What this Mac lacks for the pane to show a device, as
            // AndroidEmulators.setup has it, kept as a simulator pane's is
            // (simulatorComponent); null for nothing.
            property var _setup: null
            // Looking what it is, for a pane whose AVD is known.
            property bool _checking: false
            // The header's word for what the emulator is doing.
            readonly property string shortStatus: {
                if (_note !== "") return _note
                if (_picking || _checking) return qsTr("Looking…")
                if (_setup) return setupScreen.title
                if (_booting) return qsTr("Booting…")
                if (_shuttingDown) return qsTr("Shutting Down…")
                if (_problem !== "") return qsTr("Failed")
                switch (screen.status) {
                case AndroidEmulatorView.NoSdk: return qsTr("No Android SDK")
                case AndroidEmulatorView.NotRunning: return qsTr("Not Running")
                case AndroidEmulatorView.Connecting: return qsTr("Connecting…")
                case AndroidEmulatorView.Live: return qsTr("Live")
                default: return qsTr("Failed")
                }
            }
            // What the middle of the pane says while the screen is not shown.
            readonly property string _centreText: {
                if (_picking || _checking) return qsTr("Looking for an Android virtual device…")
                if (_problem !== "") return _problem
                if (_booting) return qsTr("Booting %1…").arg(shownName)
                if (_shuttingDown) return qsTr("Shutting down %1…").arg(shownName)
                return screen.statusMessage
            }
            // A press on it, for its pane (SplitPane._connectAndroidToPane).
            signal pressed()

            // The pane as AI tools know it (main.qml carryOutBrowserRequest,
            // SimulatorTools.js), as a simulator pane is known
            // (simulatorComponent): the same tools act in both, `platform`
            // telling them apart. Its id is minted once as it is made, and
            // goes with it through splits, promotions and swaps.
            readonly property string platform: "android"
            readonly property string simulatorId: appRoot.mintUuid()
            // The session of the AI tool that opened it, which alone may act
            // in it, and how many simulator panes, of either kind, AI tools
            // had opened by then; "" and 0 for one the person opened; and
            // whether they handed it over to the tool. Saved with the layout
            // (captureSplitTree).
            property string openedBy: ""
            property int openedOrder: 0
            property bool handedOver: false
            // The width of its screen to its height, 0 before it is shown.
            readonly property real screenShape: Utils.shapeOf(screen.screenSize)
            // The screen is always fitted in the pane: the zoom an AI tool
            // reads.
            readonly property string zoom: "fit"
            // Whether `point`, in `item`, is on the live screen, where Option
            // is a pinch and not the pane's edge dragged (edgeGrips).
            function screenContains(item, point) {
                return screen.screenContains(screen.mapFromItem(item, point))
            }
            // The pane is going with its tab or its pane: an AI tool's action
            // still waiting on it is answered then.
            signal gone()
            Component.onDestruction: gone()

            /// Show AVD `name`, booting its emulator if none runs it; Split
            /// with Android Simulator shows it next time. The header's AVD
            /// menu calls it (TerminalTabs' androidMenu).
            function showDevice(name) {
                _picking = false
                _setup = null
                _problem = ""
                _note = ""
                if (name !== avd) {
                    // A boot, shutdown, screenshot or appearance of the AVD
                    // shown before is no longer waited for: its result is
                    // that AVD's. One this pane is still booting is shut
                    // down, unless another pane shows it (_dropBoot).
                    _dropBoot()
                    _shuttingDown = false
                    _shooting = false
                    _appearancesWaiting = 0
                }
                avd = name
                appSettings.androidLastDevice = name
                // Read now, not from the AVDs looked up last: an emulator
                // that runs is shown, not started a second time.
                if (!androidEmulators.isRunning(name)) boot()
            }
            /// Boot the AVD shown; not while a shutdown of it runs, which
            /// would end the boot.
            function boot() {
                if (avd === "" || _booting || _shuttingDown) return
                _booting = true
                _problem = ""
                androidEmulators.boot(avd)
            }
            /// Let go of the AVD's boot, when this pane started one that is
            /// not done: its emulator is shut down, unless another Android
            /// pane shows the AVD (main.qml shutDownAndroidUnlessShown).
            /// Showing another AVD calls it, and so does closing the pane
            /// (SplitPane.destroyAllSessions).
            function _dropBoot() {
                if (!_booting) return
                _booting = false
                appRoot.shutDownAndroidUnlessShown(avd)
            }
            /// The header's screenshot: the frame shown now, saved on the
            /// Desktop, as a simulator pane's is.
            function screenshot() {
                if (!canScreenshot) return
                _shooting = true
                _note = ""
                var shown = avd
                screen.saveScreenshotToDesktop(function(ok, error) {
                    if (shown !== androidPane.avd || !androidPane._shooting) return
                    androidPane._shooting = false
                    androidPane._note = ok ? qsTr("Saved to the Desktop") : qsTr("Screenshot Failed")
                    androidNoteTimer.restart()
                })
            }
            /// One of the device's controls, from the header or the footer:
            /// "back", "home", "recents", "lock" (the power button),
            /// "volumeUp", "volumeDown", "rotateLeft" or "rotateRight", as a
            /// simulator pane's control() names them. Should the device not
            /// take it, the header says `failed` for a few seconds; not once
            /// another AVD is shown.
            function control(name, failed) {
                if (!canControl) return
                var shown = avd
                var done = function(ok) {
                    if (ok || shown !== androidPane.avd) return
                    androidPane._note = failed
                    androidNoteTimer.restart()
                }
                switch (name) {
                case "back": screen.pressButton(AndroidEmulatorView.Back, done); break
                case "home": screen.pressButton(AndroidEmulatorView.Home, done); break
                case "recents": screen.pressButton(AndroidEmulatorView.Recents, done); break
                case "lock": screen.pressButton(AndroidEmulatorView.Power, done); break
                case "volumeUp": screen.pressButton(AndroidEmulatorView.VolumeUp, done); break
                case "volumeDown": screen.pressButton(AndroidEmulatorView.VolumeDown, done); break
                case "rotateLeft": screen.rotateLeft(done); break
                case "rotateRight": screen.rotateRight(done); break
                }
            }
            /// The header's appearance button: the next of Unchanged,
            /// Automatic, Dark and Light, given to the device at once if it is
            /// up; Unchanged leaves it as it is now.
            function nextDeviceAppearance() {
                deviceAppearance = deviceAppearance === "auto" ? "dark"
                                 : deviceAppearance === "dark" ? "light"
                                 : deviceAppearance === "light" ? "" : "auto"
                _giveAppearance()
            }
            /// Give the device the appearance this pane gives it, while its
            /// screen is up; nothing while it is left Unchanged, nor for an
            /// AVD not running or not chosen yet. Returns the one asked for,
            /// "dark" or "light", or "" for none.
            function _giveAppearance() {
                if (deviceAppearance === "" || avd === "" || screen.status !== AndroidEmulatorView.Live) return ""
                _appearancesWaiting++
                var asked = _appearanceFollowsMac ? (_macDark ? "dark" : "light") : deviceAppearance
                androidEmulators.setAppearance(avd, asked)
                return asked
            }
            // What the AVD shown hears, for its microphone, as
            // AndroidMicrophones has it (its states): input, the uid of the
            // Mac's audio input it was given, and how that goes; null while
            // it was given none, as an AVD starts out. The AVD's, not this
            // pane's: every pane that shows the AVD has the same.
            readonly property var audioInputState: avd !== "" ? (androidMicrophones.states[avd] || null) : null
            /// Has the AVD shown hear the Mac's audio input `uid`, one
            /// AndroidMicrophones' inputs() lists; "" for none again. The
            /// header's audio input menu calls it (TerminalTabs'
            /// androidAudioMenu). Kept with the settings, by the AVD's name
            /// (appSettings.androidAudioInputs): the device hears it whenever
            /// its emulator and CRT Plus run.
            function setAudioInput(uid) {
                if (avd !== "") appSettings.setAndroidAudioInput(avd, uid)
            }
            function _pick() {
                _picking = false
                var chosen = Utils.pickAndroidDevice(androidEmulators.devices, appSettings.androidLastDevice)
                if (chosen === "") {
                    _setup = androidEmulators.setup.problem ? androidEmulators.setup : null
                    _problem = androidEmulators.error !== "" ? androidEmulators.error
                                                             : qsTr("No Android virtual device is available")
                } else
                    showDevice(chosen)
            }
            /// Look again for what the pane lacked, from its setup screen: an
            /// AVD to pick, or, its AVD known, an SDK to boot it.
            function tryAgain() {
                _setup = null
                _problem = ""
                if (avd === "") _picking = true
                else _checking = true
                androidEmulators.refresh()
            }
            // The screen's status changed: without an SDK to boot the pane's
            // AVD, what this Mac lacks is looked up.
            function _lookAtSetup() {
                if (avd === "") return
                _setup = null
                _checking = screen.status === AndroidEmulatorView.NoSdk
                if (_checking) androidEmulators.refresh()
            }
            // The AVDs were looked up: what this Mac lacks for the pane's
            // AVD now, or, with nothing lacking any more, its emulator looked
            // for now, not in up to a second.
            function _takeSetup() {
                _checking = false
                if (avd === "" || screen.status !== AndroidEmulatorView.NoSdk) return
                _setup = androidEmulators.setup.noTools ? androidEmulators.setup : null
                if (!_setup) screen.follow(false, function() {})
            }
            Component.onCompleted: {
                if (avd !== "") return
                _picking = true
                androidEmulators.refresh()
            }

            // ---- What AI tools do here (SimulatorTools.js), as in a
            // simulator pane (simulatorComponent), each as the person's
            // button or menu does it. A `done` is called once, with (ok,
            // error) unless it says otherwise; not once the pane is gone.
            // A point is a pixel of the screen as it is seen, turned with
            // the device (AndroidEmulatorView), as adb's input command and
            // uiautomator's bounds count them.

            /// done() once what the pane says of its device is so now, or a
            /// few seconds on when the device does not answer: a pane not
            /// shown has stopped following it (AndroidEmulatorView::follow).
            /// With `use`, for a tool that goes on to use the device, it is
            /// followed for a while after. Called before any of the others
            /// (SimulatorTools' _whenCurrent). A boot or a shutdown this pane
            /// waits for is known without it.
            function agentCurrent(use, done) {
                var known = _booting || _shuttingDown
                screen.follow(use, function() { if (!known) done() })
                if (known) done()
            }
            /// The pane as SIMULATOR_LIST lists it, but for its id, its tab and
            /// whose it is, which SimulatorTools adds; its AVD's adb serial
            /// while an emulator runs it. "live" only while its screen is the
            /// device's now (agentCurrent).
            function agentState() {
                var live = screen.status === AndroidEmulatorView.Live && screen.isCurrent()
                // As the header says it (shortStatus), in a simulator pane's
                // words where they mean the same: no emulator running the
                // AVD is "not booted", as a simulated device shut down.
                var status, problem = ""
                if (_picking) status = "looking"
                else if (_shuttingDown) status = "shutting down"
                else if (live) status = "live"
                else if (_booting) status = "booting"
                else if (_problem !== "") {
                    status = _setup && _setup.noTools ? "no android sdk" : "failed"
                    problem = _problem
                } else {
                    switch (screen.status) {
                    case AndroidEmulatorView.NoSdk: status = "no android sdk"; problem = screen.statusMessage; break
                    case AndroidEmulatorView.NotRunning: status = "not booted"; break
                    case AndroidEmulatorView.Connecting: status = "connecting"; break
                    case AndroidEmulatorView.Live: status = "connecting"; problem = "its screen does not answer"; break
                    default: status = "failed"; problem = screen.statusMessage
                    }
                }
                var state = { platform: "android", device: avd, avd: avd, status: status,
                              appearance: deviceAppearance === "" ? "unchanged" : deviceAppearance, zoom: zoom }
                var serial = avd !== "" ? androidEmulators.serialOf(avd) : ""
                if (serial !== "") state.serial = serial
                if (problem !== "") state.problem = problem
                if (live) {
                    state.width = screen.screenSize.width
                    state.height = screen.screenSize.height
                    state.orientation = ["portrait", "landscape_left", "portrait_upside_down",
                                         "landscape_right"][screen.orientation] || "portrait"
                }
                return state
            }
            /// The AVD's name; "" while none is picked.
            function agentDeviceName() { return avd }
            /// A finger down at (x, y) and lifted 50 ms later.
            function agentTap(x, y, done) { screen.tap(x, y, done) }
            /// A finger dragged from (x1, y1) to (x2, y2) over `ms`.
            function agentSwipe(x1, y1, x2, y2, ms, done) { screen.swipe(x1, y1, x2, y2, ms, done) }
            /// A finger held still at (x, y) for `ms`, then lifted: a swipe
            /// that goes nowhere (AndroidEmulatorView::swipe).
            function agentLongPress(x, y, ms, done) { screen.swipe(x, y, x, y, ms, done) }
            /// `text` typed into what has the device's keyboard focus, then
            /// `key` ("return", "tab", "escape", "backspace", "delete", "up",
            /// "down", "left" or "right"; "" for none) pressed `times` times.
            function agentType(text, key, times, done) {
                var keys = { "return": AndroidEmulatorView.ReturnKey, "tab": AndroidEmulatorView.TabKey,
                             "escape": AndroidEmulatorView.EscapeKey, "backspace": AndroidEmulatorView.BackspaceKey,
                             "delete": AndroidEmulatorView.DeleteKey, "up": AndroidEmulatorView.UpKey,
                             "down": AndroidEmulatorView.DownKey, "left": AndroidEmulatorView.LeftKey,
                             "right": AndroidEmulatorView.RightKey }
                var pressKey = function() {
                    if (key === "") done(true, "")
                    else if (keys[key] === undefined) done(false, "The keyboard has no such key")
                    else screen.pressKey(keys[key], times, done)
                }
                if (text === "") {
                    pressKey()
                    return
                }
                screen.typeText(text, function(ok, error) {
                    if (ok) pressKey()
                    else done(false, error)
                })
            }
            /// The index of the first character of `text` agentType cannot
            /// type, or -1.
            function agentUntypableAt(text) { return screen.untypableAt(text) }
            /// The frame shown now as a PNG in the app's temp folder; `done`
            /// is called with (ok, error, result), result { path, width,
            /// height, pointWidth, pointHeight }
            /// (AndroidEmulatorView::saveScreenshot). Not the header's
            /// screenshot, which is saved on the Desktop.
            function agentScreenshot(done) { screen.saveScreenshot(done) }
            /// One of the device's buttons, as the header and the footer press
            /// it, by a simulator pane's names where Android has the button:
            /// "home", "back", "lock" (the power button), "volume_up",
            /// "volume_down", or "app_switcher" (Recents).
            function agentPress(button, done) {
                switch (button) {
                case "home": screen.pressButton(AndroidEmulatorView.Home, done); return
                case "back": screen.pressButton(AndroidEmulatorView.Back, done); return
                case "lock": screen.pressButton(AndroidEmulatorView.Power, done); return
                case "volume_up": screen.pressButton(AndroidEmulatorView.VolumeUp, done); return
                case "volume_down": screen.pressButton(AndroidEmulatorView.VolumeDown, done); return
                case "app_switcher": screen.pressButton(AndroidEmulatorView.Recents, done); return
                }
                done(false, "The device has no such button")
            }
            /// Turn, boot or shut down the device, as the footer and the AVD
            /// menu do: "rotate_left", "rotate_right", "boot" or "shut_down".
            function agentDevice(action, done) {
                switch (action) {
                case "rotate_left": screen.rotateLeft(done); return
                case "rotate_right": screen.rotateRight(done); return
                case "boot": _agentBoot(done); return
                case "shut_down": _agentShutDown(done); return
                case "shake": case "fold": case "half_open": case "open":
                    done(false, "An Android virtual device cannot " + action.replace("_", " ")
                                + " here: shake, fold, half_open and open are for simulated Apple devices")
                    return
                }
                done(false, "The device cannot do that")
            }
            /// Boot the AVD shown, as the Boot button does; done once its
            /// emulator says Android has booted, or at once when its screen is
            /// up. The handlers below keep their own reference to
            /// androidEmulators: they may run once the pane is gone.
            function _agentBoot(done) {
                if (avd === "") {
                    done(false, "No virtual device is shown yet")
                    return
                }
                if (screen.status === AndroidEmulatorView.Live && !_shuttingDown) {
                    done(true, "")
                    return
                }
                if (_shuttingDown) {
                    done(false, "The device is being shut down: boot it once it is")
                    return
                }
                var device = avd, emulators = androidEmulators
                var finished = function(name, ok, error) {
                    if (name !== device) return
                    emulators.bootFinished.disconnect(finished)
                    done(ok, error)
                }
                emulators.bootFinished.connect(finished)
                // One this pane started already is waited for as it is.
                if (!_booting) boot()
            }
            /// Shut the AVD's emulator down, as the AVD menu does (main.qml
            /// shutDownAndroid); done once its process has ended.
            function _agentShutDown(done) {
                if (avd === "") {
                    done(false, "No virtual device is shown yet")
                    return
                }
                var device = avd, emulators = androidEmulators
                var finished = function(name, ok, error) {
                    if (name !== device) return
                    emulators.shutdownFinished.disconnect(finished)
                    done(ok, error)
                }
                emulators.shutdownFinished.connect(finished)
                appRoot.shutDownAndroid(device)
            }
            /// Set the appearance this pane gives its device, as the header's
            /// button does: "unchanged", "auto", "dark" or "light". `done` is
            /// called with (given, error), as a simulator pane's
            /// agentAppearance calls it.
            function agentAppearance(appearance, done) {
                deviceAppearance = appearance === "unchanged" ? "" : appearance
                var device = avd, emulators = androidEmulators
                var asked = _giveAppearance()
                if (asked === "") {
                    done(false, "")
                    return
                }
                // Answered in the order asked: the first answer for this
                // AVD and appearance is this one's, or one just like it.
                var finished = function(name, given, ok, error) {
                    if (name !== device || given !== asked) return
                    emulators.appearanceFinished.disconnect(finished)
                    done(ok, ok ? "" : error)
                }
                emulators.appearanceFinished.connect(finished)
            }
            /// Which of the Mac's audio inputs the AVD shown hears, and the
            /// ones it can hear: with `uid` not null, the AVD given that one
            /// first, "" for none, as the header's audio input menu does
            /// (setAudioInput). `done` is called with (ok, error, state):
            /// state.input is the uid heard, "" for none; state.inputs the
            /// Mac's audio inputs (AndroidMicrophones' inputs()); and
            /// running, helper, recordings and error what audioInputState
            /// says. Not ok only while no device is shown, said at once;
            /// else answered from the event loop: a lookup on its next
            /// turn, an input given once the device's helper has its mix,
            /// so that what records next hears it from its start, or cannot
            /// have it (no emulator runs the AVD, or `error` says why), or
            /// audioInputWaitMs have passed, which a tool's call outlasts
            /// (BROWSER_DEFAULT_TIMEOUT_MS).
            function agentAudioInput(uid, done) {
                if (avd === "") {
                    done(false, "No device is shown yet", {})
                    return
                }
                if (uid !== null) setAudioInput(uid)
                var wait = uid !== null && uid !== "" ? audioInputWaitMs : 0
                _audioWaiters = _audioWaiters.concat([{ until: Date.now() + wait, done: done }])
                audioWaitTimer.start()
            }
            readonly property int audioInputWaitMs: 6000
            // agentAudioInput's callers still waiting, { until, done } each:
            // dropped with the pane, whose `gone` answers their requests.
            property var _audioWaiters: []
            Timer {
                id: audioWaitTimer
                interval: 100
                repeat: true
                onTriggered: {
                    var heard = androidPane.audioInputState
                    var settled = !heard || !heard.running || heard.helper || heard.error !== ""
                    var now = Date.now()
                    var due = [], left = []
                    androidPane._audioWaiters.forEach(function(w) {
                        if (settled || now >= w.until) due.push(w)
                        else left.push(w)
                    })
                    androidPane._audioWaiters = left
                    if (left.length === 0) stop()
                    if (due.length === 0) return
                    var state = { input: heard ? heard.input : "", inputs: androidMicrophones.inputs(),
                                  running: !!heard && heard.running, helper: !!heard && heard.helper,
                                  recordings: heard ? heard.recordings : 0, error: heard ? heard.error : "" }
                    due.forEach(function(w) { w.done(true, "", state) })
                }
            }
            /// Show AVD `name`, as the AVD menu does; "" leaves it as it is.
            /// The screen is always fitted: no zoom.
            function agentShow(name) {
                if (name !== "" && name !== avd) showDevice(name)
            }
            /// done(serial) with the adb serial of the emulator running the
            /// AVD (emulator-<port>): at once when one runs it, else once one
            /// does, else done("") once `ms` have passed. An emulator just
            /// started says its port a few seconds in, in the file
            /// AndroidEmulators reads (serialOf).
            function agentAwaitSerial(ms, done) {
                var serial = avd !== "" ? androidEmulators.serialOf(avd) : ""
                if (serial !== "" || ms <= 0) {
                    done(serial)
                    return
                }
                _serialWaiters = _serialWaiters.concat([{ until: Date.now() + ms, done: done }])
                serialWaitTimer.start()
            }
            // agentAwaitSerial's callers still waiting, { until, done } each:
            // dropped with the pane, whose `gone` answers their requests.
            property var _serialWaiters: []
            Timer {
                id: serialWaitTimer
                interval: 250
                repeat: true
                onTriggered: {
                    var serial = androidPane.avd !== "" ? androidEmulators.serialOf(androidPane.avd) : ""
                    var now = Date.now()
                    var due = [], left = []
                    androidPane._serialWaiters.forEach(function(w) {
                        if (serial !== "" || now >= w.until) due.push(w)
                        else left.push(w)
                    })
                    androidPane._serialWaiters = left
                    if (left.length === 0) stop()
                    due.forEach(function(w) { w.done(serial) })
                }
            }
            Connections {
                target: androidEmulators
                function onDevicesChanged() {
                    if (androidPane._picking) androidPane._pick()
                    else androidPane._takeSetup()
                }
                // Answered in the order asked (AndroidEmulators::setAppearance):
                // only the last answer counts, the ones before it were set over.
                function onAppearanceFinished(name, appearance, ok, error) {
                    if (name !== androidPane.avd || androidPane._appearancesWaiting === 0) return
                    androidPane._appearancesWaiting--
                    if (ok || androidPane._appearancesWaiting > 0) return
                    androidPane._note = qsTr("Appearance Failed")
                    androidNoteTimer.restart()
                }
                function onBootFinished(name, ok, error) {
                    if (!androidPane._booting || name !== androidPane.avd) return
                    androidPane._booting = false
                    if (!ok) androidPane._problem = error
                }
                function onShutdownFinished(name, ok, error) {
                    if (!androidPane._shuttingDown || name !== androidPane.avd) return
                    androidPane._shuttingDown = false
                    if (ok) return
                    androidPane._problem = error
                }
            }
            // The AVD shown is being shut down, from this pane's menu or
            // another's: a boot this pane started is over, as the shutdown
            // ends it.
            Connections {
                target: appRoot
                function onAndroidShuttingDown(name) {
                    if (name !== androidPane.avd) return
                    androidPane._booting = false
                    androidPane._problem = ""
                    androidPane._shuttingDown = true
                }
            }
            Timer {
                id: androidNoteTimer
                interval: 3000
                onTriggered: androidPane._note = ""
            }

            // Inside the focus border, which a pane in a split has, between
            // the header and the footer, which cover the border, as a
            // simulator pane's screen is; drawn where its pane is (paneArea).
            readonly property real _inset: place.pane && place.pane.parentSplitPane ? 1 : 0
            anchors.fill: parent
            anchors.topMargin: place.pane ? place.pane.paneHeaderHeight - place.pane._expandUp : 0
            anchors.leftMargin: _inset - (place.pane ? place.pane._expandLeft : 0)
            anchors.rightMargin: _inset - (place.pane ? place.pane._expandRight : 0)
            anchors.bottomMargin: place.pane ? place.pane.simulatorFooterHeight - place.pane._expandDown : _inset
            // The pane's Simulator Frame's borders, drawn over the edges of
            // this item (SplitPane's paneFrame): the room for the screen is
            // inside them.
            readonly property real _frameSide: place.pane ? place.pane._paneFrameSide : 0
            readonly property real _frameTopBottom: place.pane ? place.pane._paneFrameTopBottom : 0
            // Room for the body round the screen.
            readonly property real _bodyRoom: 22
            // As a simulator pane's (simulatorComponent).
            readonly property Item deviceBody: androidBody

            // Settings > Simulator > Pane.
            Rectangle {
                anchors.fill: parent
                color: appRoot.simulatorPaneDark ? "#1c1c1d" : "#ececef"
            }
            // A press beside the screen, also on the frame.
            TapHandler {
                onPressedChanged: if (pressed) androidPane.pressed()
            }
            Item {
                id: androidScreenArea
                anchors.fill: parent
                anchors.leftMargin: androidPane._frameSide
                anchors.rightMargin: androidPane._frameSide
                anchors.topMargin: androidPane._frameTopBottom
                anchors.bottomMargin: androidPane._frameTopBottom
                clip: true

                // A plain body round the screen, as a simulator pane draws
                // one, so the screen reads as a device whatever the pane's
                // colors. The screen is fitted in `screen` as
                // AndroidEmulatorView fits it, turned as the device is held;
                // its corners are rounded by the view (cornerRadius), and
                // the body's by as much more as the bezel is wide.
                Rectangle {
                    id: androidBody
                    objectName: "deviceBody"
                    readonly property real _scale: screen.screenSize.width > 0 && screen.screenSize.height > 0
                            ? Math.min(screen.width / screen.screenSize.width, screen.height / screen.screenSize.height) : 0
                    readonly property real _w: screen.screenSize.width * _scale
                    readonly property real _h: screen.screenSize.height * _scale
                    readonly property real _bezel: 10
                    visible: screen.status === AndroidEmulatorView.Live && _scale > 0
                    x: screen.x + (screen.width - _w) / 2 - _bezel
                    y: screen.y + (screen.height - _h) / 2 - _bezel
                    width: _w + 2 * _bezel
                    height: _h + 2 * _bezel
                    radius: screen.cornerRadius + _bezel
                    color: "#0b0b0c"
                    border.width: 1
                    border.color: appRoot.simulatorPaneDark ? "#48484a" : "#2c2c2e"
                }
                AndroidEmulatorView {
                    id: screen
                    x: androidPane._bodyRoom
                    y: androidPane._bodyRoom
                    width: Math.max(0, androidScreenArea.width - 2 * androidPane._bodyRoom)
                    height: Math.max(0, androidScreenArea.height - 2 * androidPane._bodyRoom)
                    // Its keys while the pane has the focus (FocusScope).
                    focus: true
                    avd: androidPane.avd
                    // A phone's rounded screen, as near as a plain rounding
                    // goes: the emulator's frames have square corners.
                    readonly property real _shownWidth: screenSize.width > 0 && screenSize.height > 0
                            ? Math.min(width, height * screenSize.width / screenSize.height) : 0
                    readonly property real _shownHeight: screenSize.width > 0 && screenSize.height > 0
                            ? Math.min(height, width * screenSize.height / screenSize.width) : 0
                    cornerRadius: Math.min(_shownWidth, _shownHeight) * 0.07
                    PinchFingers { view: screen }
                    // Its screen is followed while it shows: not while its tab is
                    // not in front (hidden), nor while its window is minimised,
                    // but for an AI tool that uses it (agentCurrent).
                    active: androidPane.place.window.visibility !== Window.Minimized
                            && androidPane.place.window.visibility !== Window.Hidden
                    // A press on the screen; the view takes it too, as a touch.
                    TapHandler {
                        onPressedChanged: if (pressed) androidPane.pressed()
                    }
                    onNoKeyboard: {
                        androidPane._note = qsTr("No Keyboard in This AVD")
                        androidNoteTimer.restart()
                    }
                    // A key or a touch of the person's not taken: the
                    // buttons say their own (control()).
                    onControlFailed: function(error) {
                        androidPane._note = qsTr("Failed")
                        androidNoteTimer.restart()
                    }
                    // The screen come up: the device given the pane's
                    // appearance, as a simulator pane's is.
                    onStatusChanged: {
                        androidPane._lookAtSetup()
                        if (status === AndroidEmulatorView.Live) androidPane._giveAppearance()
                    }
                }
            }
            // In the room for the screen, inside the frame.
            Column {
                anchors.centerIn: androidScreenArea
                width: Math.min(androidScreenArea.width - 32, 360)
                spacing: 12
                visible: screen.status !== AndroidEmulatorView.Live && !setupScreen.visible
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: androidPane._centreText
                    font.pixelSize: 13
                    color: appRoot.simulatorPaneDark ? "#e8e8ea" : "#1c1c1e"
                    opacity: 0.7
                }
                Button {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: screen.status === AndroidEmulatorView.NotRunning && !androidPane._booting
                             && !androidPane._shuttingDown && androidPane._problem === ""
                             && androidPane.avd !== ""
                    text: qsTr("Boot")
                    focusPolicy: Qt.NoFocus
                    onClicked: androidPane.boot()
                }
            }
            DeviceSetupScreen {
                id: setupScreen
                android: true
                anchors.fill: androidScreenArea
                setup: androidPane._setup
                dark: appRoot.simulatorPaneDark
                onTryAgain: androidPane.tryAgain()
            }
        }
    }

    // Restore a split tree from saved state (session persistence).
    // tabMeta is forwarded to every leaf — see _restoreLeaf().
    function restoreFromTree(tree, tabMeta) {
        if (!tree) return
        if (tree.type === "leaf") {
            _restoreLeaf(tree, tabMeta)
            return
        }
        // Branch: build tree structure (similar to split() but from saved state)
        var sv = splitViewComponent.createObject(splitPaneRoot, {
            "orientation": tree.orientation, "ownerPane": splitPaneRoot
        })
        // Each child made with the focus it was saved with: attaching a
        // pane's terminal runs a nested event loop, and a pane focused then
        // because none was (focusedLeaf) would take the tab's profile, which
        // is the focused pane's.
        var focus1 = _savedFocus(tree.child1)
        var c1 = _getSplitPaneComponent().createObject(sv, {
            "parentSplitPane": splitPaneRoot, "isFocused": focus1, "_skipAutoCreate": true
        })
        var c2 = _getSplitPaneComponent().createObject(sv, {
            "parentSplitPane": splitPaneRoot, "isFocused": !focus1 && _savedFocus(tree.child2),
            "_skipAutoCreate": true
        })
        var ratio = (tree.splitRatio > 0 && tree.splitRatio < 1) ? tree.splitRatio : 0.5
        // Use actual size or a reference value for inactive tabs (zero size in
        // StackLayout). SplitView scales preferred sizes proportionally, so
        // arbitrary values work — the ratio is what matters.
        var refSize = (tree.orientation === Qt.Horizontal) ? splitPaneRoot.width : splitPaneRoot.height
        if (refSize <= 0) refSize = 1000
        if (tree.orientation === Qt.Horizontal) {
            c1.SplitView.preferredWidth = refSize * ratio
            c2.SplitView.preferredWidth = refSize * (1 - ratio)
        } else {
            c1.SplitView.preferredHeight = refSize * ratio
            c2.SplitView.preferredHeight = refSize * (1 - ratio)
        }
        splitView = sv; child1 = c1; child2 = c2; splitOrientation = tree.orientation
        _restoredRatio = ratio
        c1.restoreFromTree(tree.child1, tabMeta)
        c2.restoreFromTree(tree.child2, tabMeta)
        if (!parentSplitPane) {
            _keepOneFocused()
            _ensureMainPane()
        }
    }

    /// Whether a saved split tree holds the pane that had the focus.
    function _savedFocus(node) {
        if (!node) return false
        if (node.type === "leaf") return node.isFocused === true
        return _savedFocus(node.child1) || _savedFocus(node.child2)
    }

    /// One focused pane at most: a tree saved with two keeps the first.
    function _keepOneFocused() {
        var leaves = allLeaves(), seen = false
        for (var i = 0; i < leaves.length; i++) {
            if (!leaves[i].isFocused) continue
            if (seen) leaves[i].isFocused = false
            seen = true
        }
    }

    function _restoreLeaf(leafData, tabMeta) {
        if (leafData.kind === "browser") {
            _restoreBrowserLeaf(leafData)
            return
        }
        if (leafData.kind === "simulator") {
            _restoreSimulatorLeaf(leafData)
            return
        }
        if (leafData.kind === "android") {
            _restoreAndroidLeaf(leafData)
            return
        }
        if (leafData.kind === "file") {
            _restoreFileLeaf(leafData)
            return
        }
        var ps
        if (leafData.profileString) {
            ps = _createProfile()
            ps.loadFromString(leafData.profileString)
            if (leafData.profileIndex !== undefined)
                ps.currentProfileIndex = leafData.profileIndex
        } else {
            ps = _createPaneProfile()
        }
        paneProfileSettings = ps
        _restoreOwnFrame(leafData)
        _restoreOwnEdges(leafData)
        paneName = (typeof leafData.paneName === "string") ? leafData.paneName : ""
        paneDim = _validDim(leafData.paneDim) ? leafData.paneDim : appSettings.unfocusedPaneDim
        paneHeaderShown = typeof leafData.paneHeaderShown === "boolean"
                ? leafData.paneHeaderShown : appSettings.paneHeadersShown
        isMainPane = leafData.isMainPane === true
        orchestratorSetBy = leafData.orchestratorSetBy === "person" || leafData.orchestratorSetBy === "ai"
                ? leafData.orchestratorSetBy : ""
        orchestratorRules = orchestratorSetBy !== "" && typeof leafData.orchestratorRules === "string"
                ? leafData.orchestratorRules : ""
        var props = {
            profileSettings: ps,
            _attachSessionId: leafData.sessionId || "",
            // Carry an unconfirmed lineage across the restart. Preferring it
            // over sessionId matters: the note is under the ORIGINAL id, not
            // under the intermediate one the last run ended up with.
            _pendingNoteMigrationFrom: leafData.noteLineageFrom || "",
            _savedRows: leafData.rows || 0,
            _savedCols: leafData.cols || 0,
            _attachCreatedAt: leafData.createdAt || 0,
            autoFocusOnStart: !!leafData.isFocused && !!_rootPane().shouldHaveFocus
        }
        // A closed tab put back (TerminalTabs.reopenClosedTab): its pane's new
        // shell starts in the folder the old one was in, unless the folder
        // holds a $, which the terminal would expand into another folder
        // (Session::setInitialWorkingDirectory). A saved layout has no folder.
        if (leafData.folder && leafData.folder.indexOf("$") === -1)
            props.initialWorkDir = leafData.folder
        // Must be set before attach to avoid race: onSessionMetaReceived
        // writes tabsModel by tabIndex; default 0 corrupts row 0 with
        // every restored tab's customTitle.
        if (tabMeta) {
            props.tabIndex = tabMeta.tabIndex
            props.windowId = tabMeta.windowId
            props.customTitle = tabMeta.customTitle || ""
            props.customWindowTitle = tabMeta.customWindowTitle || ""
        }
        var t = _createTerminal(splitPaneRoot, props)
        // ORDER: assign `terminal` BEFORE wiring ownership. _publishAttention()
        // guards on the pane having a terminal, so the previous order made the
        // publish inside _connectTerminalToPane a silent no-op.
        terminal = t
        _restoreChatFrame(t, leafData)
        _rootPane()._connectTerminalToPane(t, splitPaneRoot)
        // A closed tab put back: the AI session last seen in its pane comes
        // back for the note window, kept under the session this pane gets
        // (PreprocessedTerminal.aiSession).
        if (leafData.aiSession && leafData.aiSession.sessionId)
            t.aiSession = leafData.aiSession
        // Restore the badge ONLY for a genuine re-attach to the SAME session. If
        // there was no session to attach to, this pane is a fresh shell and
        // inherits nothing.
        if (leafData.badgeCount > 0 && (leafData.sessionId || "") !== "")
            paneBadgeCount = leafData.badgeCount
        isFocused = leafData.isFocused || false
    }

    /// A saved browser pane: its page opens again at its address. No
    /// profile, session or shell, and nothing waits for a daemon. A page an
    /// AI tool opened or was handed over stays that tool's session's, at the
    /// viewport size the tool fixed. A session gone since, as after the
    /// daemon restarted, is never minted again (session ids are random
    /// uuids), so no tool may act in that page: it counts as the person's
    /// then (BrowserTools.carryOut), who can use it, close it or hand it over
    /// to an AI tool that asks. Fields missing or not what captureSplitTree writes are
    /// ignored: the page is then the person's, or follows its pane.
    function _restoreBrowserLeaf(leafData) {
        paneKind = "browser"
        paneName = (typeof leafData.paneName === "string") ? leafData.paneName : ""
        paneDim = _validDim(leafData.paneDim) ? leafData.paneDim : appSettings.unfocusedPaneDim
        paneHeaderShown = typeof leafData.paneHeaderShown === "boolean"
                ? leafData.paneHeaderShown : appSettings.paneHeadersShown
        isMainPane = leafData.isMainPane === true
        var openedBy = _validSessionId(leafData.openedBy) ? leafData.openedBy : ""
        var openedOrder = 0
        // At most what an int property holds (browserComponent.openedOrder).
        if (openedBy !== "" && Number.isInteger(leafData.openedOrder) && leafData.openedOrder > 0
                && leafData.openedOrder <= 2147483647) {
            openedOrder = leafData.openedOrder
            // Pages AI tools open from now on come after it (main.qml
            // _browserPanesOpened), so a tool's last one is still found.
            if (openedOrder > appRoot._browserPanesOpened)
                appRoot._browserPanesOpened = openedOrder
        }
        var b = _createBrowser(splitPaneRoot, typeof leafData.url === "string" ? leafData.url : "",
                               openedBy, openedOrder)
        b.handedOver = leafData.handedOver === true
        // Whole numbers; the page itself takes only sizes within
        // BROWSER_VIEWPORT_MIN_SIDE..MAX_SIDE (NativeWebView.fixedViewport).
        var v = leafData.viewport
        if (v !== null && typeof v === "object" && Number.isInteger(v.width) && Number.isInteger(v.height))
            b.fixedViewport = Qt.size(v.width, v.height)
        browser = b
        _restoreOwnFrame(leafData)
        _restoreOwnEdges(leafData)
        _rootPane()._connectBrowserToPane(b, splitPaneRoot)
        isFocused = leafData.isFocused || false
    }

    /// A saved file pane's explorer (captureSplitTree's doc.explorer), as
    /// FilePaneView's properties: those missing or not what it writes left
    /// out, each as a new pane has it. Its folder, gone since, is the file's
    /// (FilePaneView::syncExplorer).
    function _restoredExplorer(saved) {
        var props = {}
        if (!saved || typeof saved !== "object") return props
        if (typeof saved.width === "number" && isFinite(saved.width) && saved.width >= 60 && saved.width <= 2000)
            props.explorerWidth = saved.width
        if (typeof saved.root === "string" && saved.root.charAt(0) === "/" && saved.root.length <= 4096)
            props.explorerRoot = saved.root
        if (saved.shown === true)
            props.explorerShown = true
        return props
    }

    /// A saved file pane: it shows its file again, as it is on disk now; one
    /// gone since says so. No profile, session or shell. A path missing or
    /// not a string, as for a new file never saved, is a new file. An AI
    /// tool's pane is its tool's again, as a browser pane is
    /// (_restoreBrowserLeaf). `line`, which only a tab an AI tool opens for a
    /// file has (TerminalTabs.openFileTabForAgent), is the line it opens at.
    function _restoreFileLeaf(leafData) {
        paneKind = "file"
        paneName = (typeof leafData.paneName === "string") ? leafData.paneName : ""
        paneDim = _validDim(leafData.paneDim) ? leafData.paneDim : appSettings.unfocusedPaneDim
        paneHeaderShown = typeof leafData.paneHeaderShown === "boolean"
                ? leafData.paneHeaderShown : appSettings.paneHeadersShown
        isMainPane = leafData.isMainPane === true
        var props = _restoredExplorer(leafData.explorer)
        var openedBy = _validSessionId(leafData.openedBy) ? leafData.openedBy : ""
        if (openedBy !== "") {
            props.openedBy = openedBy
            props.handedOver = leafData.handedOver === true
        }
        // At most what an int property holds (fileComponent.openedOrder).
        if (openedBy !== "" && Number.isInteger(leafData.openedOrder) && leafData.openedOrder > 0
                && leafData.openedOrder <= 2147483647) {
            props.openedOrder = leafData.openedOrder
            // Panes AI tools open from now on come after it (main.qml
            // _filePanesOpened), so a tool's last one is still found.
            if (leafData.openedOrder > appRoot._filePanesOpened)
                appRoot._filePanesOpened = leafData.openedOrder
        }
        var line = Number.isInteger(leafData.line) && leafData.line > 0 ? leafData.line : 0
        var f = _createFile(splitPaneRoot, typeof leafData.path === "string" ? leafData.path : "", line, props,
                            leafData.linkedTo)
        fileView = f
        _restoreOwnFrame(leafData)
        _restoreOwnEdges(leafData)
        _rootPane()._connectFileToPane(f, splitPaneRoot)
        isFocused = leafData.isFocused || false
    }

    /// A saved simulator pane: it shows its device again, by its identifier,
    /// booted or not as the device is now; should the device be gone, the
    /// pane says so, by the name it had. No profile, session or shell. Fields
    /// missing or not what captureSplitTree writes are ignored: a pane with
    /// no identifier picks a device, as a new one does, one with no
    /// appearance leaves the device's as it is (""), and one with no zoom
    /// fits its screen ("fit"). An AI tool's pane is its tool's again, as a
    /// browser pane is (_restoreBrowserLeaf).
    function _restoreSimulatorLeaf(leafData) {
        paneKind = "simulator"
        paneName = (typeof leafData.paneName === "string") ? leafData.paneName : ""
        paneDim = _validDim(leafData.paneDim) ? leafData.paneDim : appSettings.unfocusedPaneDim
        paneHeaderShown = typeof leafData.paneHeaderShown === "boolean"
                ? leafData.paneHeaderShown : appSettings.paneHeadersShown
        isMainPane = leafData.isMainPane === true
        var udid = typeof leafData.udid === "string"
                && /^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$/.test(leafData.udid)
                ? leafData.udid : ""
        var name = typeof leafData.deviceName === "string" ? leafData.deviceName.substring(0, 200) : ""
        var appearance = ["auto", "dark", "light"].indexOf(leafData.deviceAppearance) !== -1
                ? leafData.deviceAppearance : ""
        var zoom = ["point", "pixel"].indexOf(leafData.zoom) !== -1 ? leafData.zoom : "fit"
        var openedBy = _validSessionId(leafData.openedBy) ? leafData.openedBy : ""
        var openedOrder = 0
        // At most what an int property holds (simulatorComponent.openedOrder).
        if (openedBy !== "" && Number.isInteger(leafData.openedOrder) && leafData.openedOrder > 0
                && leafData.openedOrder <= 2147483647) {
            openedOrder = leafData.openedOrder
            // Panes AI tools open from now on come after it (main.qml
            // _simulatorPanesOpened), so a tool's last one is still found.
            if (openedOrder > appRoot._simulatorPanesOpened)
                appRoot._simulatorPanesOpened = openedOrder
        }
        var d = _createSimulator(splitPaneRoot, udid, name, appearance, zoom, openedBy, openedOrder)
        d.handedOver = leafData.handedOver === true
        simulator = d
        _restoreOwnFrame(leafData)
        _restoreOwnEdges(leafData)
        _rootPane()._connectSimulatorToPane(d, splitPaneRoot)
        isFocused = leafData.isFocused || false
    }

    /// A saved Android pane: it shows its AVD again, by its name, and its
    /// emulator's screen if one runs it, else the Boot button: nothing is
    /// started as the layout comes back. No profile, session or shell. A
    /// name missing or not one an AVD can have picks an AVD, as a new pane
    /// does.
    function _restoreAndroidLeaf(leafData) {
        paneKind = "android"
        paneName = (typeof leafData.paneName === "string") ? leafData.paneName : ""
        paneDim = _validDim(leafData.paneDim) ? leafData.paneDim : appSettings.unfocusedPaneDim
        paneHeaderShown = typeof leafData.paneHeaderShown === "boolean"
                ? leafData.paneHeaderShown : appSettings.paneHeadersShown
        isMainPane = leafData.isMainPane === true
        // As AndroidEmulators takes a name (validAvdName).
        var avd = typeof leafData.avd === "string" && /^[A-Za-z0-9._][A-Za-z0-9._-]{0,199}$/.test(leafData.avd)
                ? leafData.avd : ""
        var appearance = ["auto", "dark", "light"].indexOf(leafData.deviceAppearance) !== -1
                ? leafData.deviceAppearance : ""
        // As a simulator pane's (_restoreSimulatorLeaf): AI tools count both
        // kinds of pane they open alike.
        var openedBy = _validSessionId(leafData.openedBy) ? leafData.openedBy : ""
        var openedOrder = 0
        if (openedBy !== "" && Number.isInteger(leafData.openedOrder) && leafData.openedOrder > 0
                && leafData.openedOrder <= 2147483647) {
            openedOrder = leafData.openedOrder
            if (openedOrder > appRoot._simulatorPanesOpened)
                appRoot._simulatorPanesOpened = openedOrder
        }
        var d = _createAndroid(splitPaneRoot, avd, appearance, openedBy, openedOrder)
        d.handedOver = leafData.handedOver === true
        android = d
        _restoreOwnFrame(leafData)
        _restoreOwnEdges(leafData)
        _rootPane()._connectAndroidToPane(d, splitPaneRoot)
        isFocused = leafData.isFocused || false
    }

    // Only the root emits it.
    onPaneLayoutChanged: if (!parentSplitPane) {
        _ensureMainPane()
        if (inBackgroundTab) Qt.callLater(_placeHiddenPanes)
    }

    // Auto-create the initial terminal when instantiated as a leaf
    // (skipped for children created by split(), which manage their own terminals)
    Component.onCompleted: {
        if (isLeaf && !terminal && !_skipAutoCreate && !terminalWindow._restoreMode) {
            paneProfileSettings = _createPaneProfile()
            paneDim = appSettings.unfocusedPaneDim
            paneHeaderShown = appSettings.paneHeadersShown
            // Pass profileSettings as initial property so it's set BEFORE
            // Component.onCompleted — the font handler connect() in
            // PreprocessedTerminal must bind to the pane's FontManager,
            // not the window-level one.
            var props = {profileSettings: paneProfileSettings}
            if (initialWorkDir !== "")
                props.initialWorkDir = initialWorkDir
            if (openedInBackground)
                props.autoFocusOnStart = false
            if (initialCommand !== "") {
                // Through the login shell, as if typed into a new tab (see
                // TerminalTabs.shellPropsForCommand).
                var shell = terminalTabs.shellPropsForCommand(initialCommand)
                props.shellCommand = shell.shellCommand
                props.shellArgs = shell.shellArgs
            }
            var t = _createTerminal(splitPaneRoot, props)
            _rootPane()._connectTerminalToPane(t, splitPaneRoot)
            terminal = t
            if (shouldHaveFocus) {
                // Startup can create the first terminal after the window/tab is
                // already considered active, so force focus once the item tree settles.
                Qt.callLater(function() {
                    if (shouldHaveFocus)
                        activateFocused()
                })
            }
        }
    }
}
