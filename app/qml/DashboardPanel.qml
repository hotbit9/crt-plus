// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// The Dashboard's window on one pane, opened from its card's button: the
// pane's Chat View, or its terminal where it has none or the person turns to
// it (SessionView); a browser pane's page; a file pane's file; or a simulator
// or Android pane's screen; to work with while the Dashboard stays in sight.
// A window of its own, moved, resized and closed as any other, that stays
// above the Dashboard's (WindowChrome::attach). One of each kind for the whole
// app (appRoot.dashboardPanels), a terminal's beside a page's, a file's and a
// device's: the button of another card of its kind turns it to that card's
// pane. It belongs to the Dashboard: closed with it, and there again as that
// opens, for as long as the app runs. Each pane has its own place and size for
// it, those it was last closed with there, kept with the pane
// (SplitPane.dashboardWindow).
//
// The Chat View is the pane's own one, moved here meanwhile
// (TerminalContainer.setChatHost), the pane showing its terminal; the pane's
// terminal stays, and stays its size, in both. A page, a file's view or a
// screen is the pane's own too (SplitPane.ContentPlace), and fills the window;
// the pane says where it is meanwhile.
import QtQuick
import QtQuick.Controls
import CoolRetroTerm 1.0
import "Components"
import "PaneSpot.js" as PaneSpot
import "utils.js" as Utils
import "menus" as Menus

ApplicationWindow {
    id: panel
    objectName: "dashboardPanel"

    /// The Dashboard it belongs to.
    property Item dashboard: null
    /// What it is for: "terminal", "page", "file" or "device".
    property string kind: "terminal"
    /// What it shows, a pane's, null while it shows none: `terminal`, its
    /// terminal (TerminalContainer); `page`, its page; `file`, its file's view;
    /// or `device`, its simulated or emulated screen (SplitPane).
    property Item shown: null
    readonly property Item page: shown && shown.browserId !== undefined ? shown : null
    readonly property Item file: shown && shown.fileId !== undefined ? shown : null
    readonly property Item device: shown && shown.simulatorId !== undefined ? shown : null
    readonly property Item terminal: page || file || device ? null : shown
    readonly property Item leaf: shown ? shown._owningPane : null
    /// That pane while this window has the keyboard, null otherwise: the person
    /// looks at it (SplitPane._isSeen).
    readonly property Item leafInUse: active ? leaf : null
    onLeafInUseChanged: if (leafInUse) leafInUse.markSeen()
    /// Its pane's id in the Dashboard (TerminalTabs.dashboardLeaf).
    readonly property string _id: page ? page.browserId : file ? file.fileId
                                : device ? device.simulatorId : terminal ? terminal.dashboardId : ""
    // The pane closes: so does the window, while what it shows is still there,
    // a terminal's Chat View going with it.
    Connections {
        target: panel.shown ? panel.shown.Component : null
        function onDestruction() { panel._close() }
    }
    /// Whether the person has it open, in sight or with the Dashboard closed.
    property bool _open: false

    /// Open on the pane of `leaf`, whose card lies at `card` on the screen,
    /// `room` being what of the page is free around it: where it was last on
    /// that pane. The first time there it is beside the card, or, open already,
    /// stays where it is.
    function openOn(leaf, card, room) {
        var wanted = leaf ? leaf.terminal || leaf.browser || leaf.simulator || leaf.android || leaf.fileView : null
        if (!wanted) return
        appRoot.dashboardPanels.forEach(function(p) { if (p !== panel && p.kind === kind) p.shut() })
        appRoot.dashboardPanelUsed(panel)
        // On its card's screen, for the size that has room there.
        if (!_open) {
            x = card.x
            y = card.y
            _readSizes()
        }
        if (wanted !== shown) {
            _keepPlace()
            _leave()
            shown = wanted
            _toItsPlace()
            _suitSize()
        }
        if (_last) _intoScreen()
        else if (!_open) _placeBeside(card, room)
        _open = true
        _show()
    }
    /// The person closes it.
    function shut() {
        _leave()
        _close()
    }
    function _close() {
        _keepPlace()
        _open = false
        _hosts = false
        visible = false
        shown = null
        appRoot.dashboardPanelClosed(panel)
    }
    /// The Dashboard closes, or opens again.
    function setDashboardOpen(open) {
        if (!_open) return
        if (open) {
            _toItsPlace()
            _show()
        } else {
            _keepPlace()
            _leave()
            visible = false
        }
    }
    // Where it was last on its pane (SplitPane.dashboardWindow), null for never.
    readonly property var _last: leaf ? leaf.dashboardWindow : null
    function _toItsPlace() {
        if (!_last) return
        x = terminalWindow.x + _last.x
        y = terminalWindow.y + _last.y
    }
    // Its place there is this one from now on, and its size: a device's only
    // when the person gave it one.
    function _keepPlace() {
        placeSettles.stop()
        if (!visible || !leaf) return
        var resized = _wasResized(), place = { x: x - terminalWindow.x, y: y - terminalWindow.y }
        var size = !resized && _last ? _last : resized || !device ? panel : null
        if (size && size.width > 0) {
            place.width = size.width
            place.height = size.height
        }
        leaf.dashboardWindow = place
        if (resized) _keepSize()
    }
    // Kept as the person lets go of it: the app may quit with it open.
    Timer { id: placeSettles; interval: 400; onTriggered: panel._keepPlace() }
    onXChanged: if (visible) placeSettles.restart()
    onYChanged: if (visible) placeSettles.restart()
    onWidthChanged: if (visible) placeSettles.restart()
    onHeightChanged: if (visible) placeSettles.restart()
    // Whether it has its pane's Chat View, page, file or screen, or had it when
    // last looked.
    property bool _hosts: false
    // The pane has its Chat View, page, file or screen back.
    function _leave() {
        _hosts = false
        if (terminal && terminal.chatHost === content) terminal.setChatHost(null)
        if (_place && _place.host === content) _place.setHost(null)
    }
    function _show() {
        if (terminal) terminal.setChatHost(content)
        else _place.setHost(content)
        _hosts = true
        visible = true
        windowChrome.attach(panel, terminalWindow)
        requestActivate()
        _focusLater()
    }
    Component.onDestruction: {
        _leave()
        if (appRoot) appRoot.dashboardPanelClosed(panel)
    }
    onClosing: shut()
    onActiveChanged: if (active && _open) appRoot.dashboardPanelUsed(panel)

    // Beside its card: to its right, or to its left with no room there, as far
    // as the screen goes; over the page's details with room on neither. With
    // others open, where it covers the least of them, beside one if need be.
    function _placeBeside(card, room) {
        var gap = 14
        // Its title bar a little above the card, whose text is beside its own.
        var above = 40
        var right = card.x + card.width + gap, left = card.x - gap - width
        var screen = terminalWindow.screen
        x = right + width <= room.x + room.width ? right : left >= screen.virtualX ? left
          : Math.min(right, screen.virtualX + screen.width - width)
        y = Math.max(room.y + gap, Math.min(card.y - above, room.y + room.height - height - gap))
        _intoScreen()
        var others = appRoot.dashboardPanels.filter(function(p) { return p !== panel && p.visible })
        if (others.length === 0) return
        var spots = [Qt.point(x, y), Qt.point(right, y), Qt.point(left, y)], best = null
        others.forEach(function(p) { spots.push(Qt.point(p.x + p.width + gap, p.y), Qt.point(p.x - gap - width, p.y)) })
        var within = _screen()
        spots.forEach(function(spot) {
            var at = Qt.point(Math.max(within.x, Math.min(spot.x, within.x + within.width - width)),
                              Math.max(within.y, Math.min(spot.y, within.y + within.height - height)))
            var covers = others.reduce(function(sum, p) {
                return sum + Math.max(0, Math.min(at.x + width, p.x + p.width) - Math.max(at.x, p.x))
                           * Math.max(0, Math.min(at.y + height, p.y + p.height) - Math.max(at.y, p.y))
            }, 0)
            if (!best || covers < best.covers) best = { at: at, covers: covers }
        })
        x = best.at.x
        y = best.at.y
    }
    function _screen() { return windowChrome.screenRoomAt(Qt.point(x + width / 2, y)) }
    // All of it on its screen, as far as that has room for it.
    function _intoScreen() {
        var screen = _screen()
        x = Math.max(screen.x, Math.min(x, screen.x + screen.width - width))
        y = Math.max(screen.y, Math.min(y, screen.y + screen.height - height))
    }

    // Its card's name, as the card says it now.
    property string _name: ""
    readonly property string _named: {
        var nodes = dashboard && dashboard.model.nodes || []
        for (var i = 0; i < nodes.length; i++) if (nodes[i].id === _id) return nodes[i].name
        return ""
    }
    on_NamedChanged: if (_named !== "") _name = _named
    title: _named || _name

    // The size that suits what it shows: the pane's own, else for a device its
    // screen's shape, and for another the one the person last gave it on that
    // kind, in any window and before the app was last started too, at first
    // these; no larger than the screen. One the person gives it stays while it
    // is open, turned to a pane with none of its own.
    width: 480
    height: 560
    property var _sizes: ({ terminal: Qt.size(480, 560), page: Qt.size(720, 560), file: Qt.size(720, 560) })
    // The size it was last given here, and whether the person gave it another.
    property size _given: Qt.size(480, 560)
    property bool _resized: false
    function _wasResized() { return _resized = _resized || width !== _given.width || height !== _given.height }
    // Where the sizes are kept, as { kind: [width, height] }.
    readonly property string _sizesKey: "_DASHBOARD_WINDOW_SIZES"
    function _readSizes() {
        var kept = {}
        try { kept = JSON.parse(appSettings.storage.getSetting(_sizesKey) || "{}") || {} } catch (e) {}
        for (var each in _sizes) {
            var size = kept[each]
            if (Array.isArray(size) && size[0] >= minimumWidth && size[1] >= minimumHeight) _sizes[each] = Qt.size(size[0], size[1])
        }
    }
    function _keepSize() {
        if (!_sizes[kind] || _sizes[kind].width === width && _sizes[kind].height === height) return
        // The other kinds' as their windows keep them.
        _readSizes()
        _sizes[kind] = Qt.size(width, height)
        var kept = {}
        for (var each in _sizes) kept[each] = [_sizes[each].width, _sizes[each].height]
        appSettings.storage.setSetting(_sizesKey, JSON.stringify(kept))
    }
    function _suitSize() {
        var own = _last && _last.width > 0
        if (!own && _open && _wasResized()) return
        var room = _screen(), bar = windowChrome.titleBarHeight(), size = own ? _last : _sizes[kind]
        if (size) size = Qt.size(Math.max(minimumWidth, Math.min(size.width, room.width)),
                                 Math.max(minimumHeight, Math.min(size.height, room.height - bar)))
        else {
            // The longer side of its screen as far as the Mac's has room for
            // it, the room for its body around it (SplitPane's
            // simulatorComponent).
            var around = 2 * device._bodyRoom
            var side = Math.min(700, room.height - bar - around)
            var shape = device.screenShape || PaneSpot.PHONE
            size = Qt.size(Math.max(minimumWidth, Math.round(side * Math.min(1, shape)) + around),
                           Math.round(side * Math.min(1, 1 / shape)) + around + bar)
        }
        _given = size
        _resized = false
        width = size.width
        height = size.height
        if (_open) _intoScreen()
    }
    // Its screen comes up, or turns.
    Connections {
        target: panel._open ? panel.device : null
        function onScreenShapeChanged() {
            if (!(panel.device.screenShape > 0)) return
            panel._keepPlace()
            panel._suitSize()
        }
    }
    minimumWidth: 320
    minimumHeight: 240
    color: "black"
    // Not the Dashboard's window, which Qt would have active as this one is,
    // and this as that is.
    transientParent: null
    /// The window it lies over.
    readonly property QtObject over: terminalWindow
    // As a terminal window's (TerminalWindow), with nothing but the red button.
    flags: Qt.Window | Qt.CustomizeWindowHint | Qt.WindowTitleHint | Qt.WindowCloseButtonHint
         | Qt.ExpandedClientAreaHint | Qt.NoTitleBarBackgroundHint
    Component.onCompleted: windowChrome.hideTitle(panel)

    // ---- what it shows
    readonly property bool chatShown: !!terminal && terminal.repliesShown && terminal.chatHost === content
    /// Zoom In, Zoom Out and Actual Size: of what it shows, but for a device.
    readonly property Item _zoomed: page || file || (chatShown ? terminal.repliesView : sessionLoader.item)
    function zoomBy(steps) { if (_zoomed) _zoomed.zoomBy(steps) }
    function actualSize() { if (_zoomed) _zoomed.actualSize() }
    function toggleChat() {
        if (terminal && terminal.repliesEligible) terminal.chatHostShows = !terminal.chatHostShows
    }
    function focusPage() {
        if (_place) shown.forceActiveFocus()
        else if (_zoomed) _zoomed.takeKeyboard()
    }
    // A button of the title bar on the page, file or device, which has the
    // keyboard then, as from its pane's own buttons.
    function _act(act) {
        shown.forceActiveFocus()
        act(shown)
    }
    // Once what is to show is there, and the terminal takes keys no more.
    function _focusLater() { Qt.callLater(function() { if (panel.visible) panel.focusPage() }) }
    onChatShownChanged: if (visible) _focusLater()

    // Another took the view, or its pane was moved into another tab.
    Connections {
        target: panel.terminal
        function onChatHostChanged() {
            if (panel._hosts && panel.terminal && panel.terminal.chatHost !== content) panel.shut()
        }
    }
    // A split of its pane, or its pane trading places with another, put the
    // page, file or screen in the pane: into the window again once that is done.
    readonly property QtObject _place: shown && !terminal ? shown.place : null
    Connections {
        target: panel._place
        function onHostChanged() { if (panel._hosts && !panel._place.host) Qt.callLater(panel._hostAgain) }
    }
    function _hostAgain() {
        if (!_hosts || !_place) return
        _place.setHost(content)
        _focusLater()
    }

    Item {
        id: content
        anchors.fill: parent

        Loader {
            id: sessionScreen
            anchors.fill: parent
            active: sessionLoader.active
            sourceComponent: ChatScreen {
                terminal: panel.terminal
                view: sessionLoader.item
                ownColors: false
                // Its raster's lines are the text's pixels, as the pane's are.
                virtualResolution: view ? Qt.size(view.width / view.pixelWidth, view.height / view.pixelHeight) : Qt.size(1, 1)
                screenResolution: Qt.size(width * Screen.devicePixelRatio * appSettings.windowScaling,
                                          height * Screen.devicePixelRatio * appSettings.windowScaling)
            }
        }
        Loader {
            id: sessionLoader
            active: panel.visible && !!panel.terminal && !panel.terminal.repliesShown
            // Made anew for each terminal: a view shows, and types into, the
            // session it was made with (SessionView).
            readonly property Item of: panel.terminal
            onOfChanged: if (item && of) {
                sourceComponent = null
                sourceComponent = sessionView
            }
            readonly property Item tube: sessionScreen.item
            x: tube ? tube.borderSide : 0
            y: tube ? tube.borderTopBottom : 0
            width: parent.width - 2 * x
            height: parent.height - 2 * y
            transform: CurvedPointer {
                item: sessionLoader
                screen: sessionLoader.tube ? sessionLoader.tube.screen : null
                curvature: sessionLoader.tube ? sessionLoader.tube.curvature : 0
                frameSize: sessionLoader.tube ? sessionLoader.tube.frameSize : Qt.size(0, 0)
            }
            sourceComponent: sessionView
            Component {
                id: sessionView
                SessionView {
                    terminal: panel.terminal
                    screenMargin: sessionLoader.tube ? sessionLoader.tube.margin : Qt.size(0, 0)
                    onMenuWanted: function(x, y) { panel._popUp(sessionMenu, sessionLoader.item, x, y) }
                }
            }
        }
        // As in the pane: the frame round its Chat View, where that is not its
        // profile's, or else its terminal's, the pane's own from then on.
        FrameCorners {
            objectName: "dashboardPanelCorners"
            readonly property bool ofChat: panel.chatShown && !panel.terminal.repliesProfileFramed
            readonly property QtObject profile: panel.terminal ? panel.terminal.profileSettings : null
            anchors.fill: parent
            z: 102
            frame: !panel.visible || !profile ? null
                 : !ofChat ? ofProfile(profile, 0, width, height)
                 : panel.terminal.repliesView ? ofPanel(panel.terminal.repliesView.frame, 0, 0, width, height) : null
            ownSize: ofChat ? panel.terminal.chatFrameSize : profile ? profile.paneFrameSize : -1
            ownRadius: ofChat ? panel.terminal.chatFrameRadius : profile ? profile.paneScreenRadius : -1
            onFramed: function(size, radius) {
                if (ofChat) {
                    panel.terminal.chatFrameSize = size
                    panel.terminal.chatFrameRadius = radius
                } else {
                    profile.paneFrameSize = size
                    profile.paneScreenRadius = radius
                }
            }
        }
    }

    // Edit > Copy and Paste, which reach a page and a file without this: the
    // Mac sends them to the view with the keyboard. The pane's Chat View
    // answers its own window's, which is another where the pane is in another
    // window; it has none for a moment as the pane beside it closes
    // (removeChild).
    readonly property QtObject _paneWindow: leaf && leaf._rootPane().terminalWindow || null
    Connections {
        target: panel.active ? copyAction : null
        function onTriggered() {
            if (!panel.chatShown) { if (sessionLoader.item) sessionLoader.item.copy() }
            else if (panel._paneWindow !== terminalWindow) panel._paneWindow.paneActions.copyAction.trigger()
        }
    }
    Connections {
        target: panel.active ? pasteAction : null
        function onTriggered() {
            if (!panel.chatShown) { if (sessionLoader.item) sessionLoader.item.paste() }
            else if (panel._paneWindow !== terminalWindow) panel._paneWindow.paneActions.pasteAction.trigger()
        }
    }
    Shortcut {
        sequence: "Meta+="
        onActivated: panel.zoomBy(1)
    }

    // ---- its menus
    // As the Chat View opens its own (RepliesView._popUp).
    function _popUp(menu, over, x, y) {
        windowChrome.plainMenus(true)
        menu.popup(over, x, y)
        windowChrome.plainMenus(false)
    }
    component LookMenu: Menu {
        id: lookMenu
        popupType: Popup.Native
        onAboutToShow: lookProfiles.refresh()
        property bool ofChat: false
        Instantiator {
            model: lookMenu.ofChat ? terminalWindow.paneActions.repliesLookActions : []
            delegate: MenuItem { action: modelData }
            onObjectAdded: function(index, object) { lookMenu.insertItem(index, object) }
            onObjectRemoved: function(index, object) { lookMenu.removeItem(object) }
        }
        MenuItem {
            action: repliesEffectsAction
            visible: lookMenu.ofChat
            height: visible ? implicitHeight : 0
        }
        MenuSeparator {
            visible: lookMenu.ofChat
            height: visible ? implicitHeight : 0
        }
        Menus.ProfilesMenu {
            id: lookProfiles
            leaf: panel.leaf
            profile: panel.leaf ? panel.leaf.paneProfileSettings : null
            nativeNames: true
        }
        MenuSeparator { }
        MenuItem { action: zoomIn }
        MenuItem { action: zoomOut }
        MenuItem { action: actualPageSizeAction }
    }
    LookMenu {
        id: barMenu
        objectName: "dashboardPanelLook"
        ofChat: panel.chatShown
    }
    Menu {
        id: sessionMenu
        objectName: "dashboardPanelMenu"
        popupType: Popup.Native
        onAboutToShow: sessionProfiles.refresh()
        MenuItem {
            // As in the pane's menu (FullContextMenu).
            text: !enabled && !!sessionLoader.item && sessionLoader.item.terminalUsesMouse ? qsTr("Copy — hold \u21E7 to select") : qsTr("Copy")
            enabled: !!sessionLoader.item && sessionLoader.item.hasSelection
            onTriggered: sessionLoader.item.copy()
        }
        MenuItem {
            text: qsTr("Paste")
            onTriggered: if (sessionLoader.item) sessionLoader.item.paste()
        }
        MenuSeparator { }
        Menus.ProfilesMenu {
            id: sessionProfiles
            leaf: panel.leaf
            profile: panel.leaf ? panel.leaf.paneProfileSettings : null
            nativeNames: true
        }
    }

    // ---- its title bar, as a terminal window's (TitleBar)
    Rectangle {
        id: bar
        parent: panel.contentItem.parent
        width: parent ? parent.width : 0
        height: panel.contentItem.y
        color: palette.window
        readonly property bool dark: Utils.isDark(palette.window)
        // Where the traffic lights leave room, as TitleBar._rowStart.
        readonly property real rowStart: 81

        WindowDragArea {
            anchors.fill: parent
            movedWindow: panel
        }
        Text {
            id: titleText
            readonly property real _right: buttons.x - 8 - (dirtyDot.visible ? dirtyDot.width + 6 : 0)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, _right - bar.rowStart))
            x: Math.max(bar.rowStart, Math.min((bar.width - width) / 2, _right - width))
            objectName: "panelTitle"
            // In its place, for a device's narrow window: what the device is
            // doing while its screen is not up, and for a few seconds a button
            // that failed, as its pane's header has them.
            text: panel.device && (!panel.device.canControl || panel.device._note !== "") ? panel.device.shortStatus : panel.title
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.pixelSize: 13
            font.weight: Font.DemiBold
            color: bar.dark ? "#F0F0F0" : "#1C1C1E"
            opacity: panel.active ? 1.0 : 0.5
        }
        // The file has changes not saved, as its pane's header shows it.
        Rectangle {
            id: dirtyDot
            objectName: "panelDirtyDot"
            visible: !!panel.file && panel.file.modified
            anchors.left: titleText.right
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            width: 7
            height: 7
            radius: 3.5
            color: titleText.color
            opacity: 0.75 * titleText.opacity
            Accessible.role: Accessible.Indicator
            Accessible.name: qsTr("Edited")
        }
        Row {
            id: buttons
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            // A page's, as its pane's toolbar has them (SplitPane's browserNav).
            TitleBar.BarButton {
                objectName: "panelBackButton"
                visible: !!panel.page
                enabled: !!panel.page && panel.page.canGoBack
                symbol: "chevron.left"
                dark: bar.dark
                text: qsTr("Back")
                onClicked: panel._act(function(page) { page.goBack() })
            }
            TitleBar.BarButton {
                objectName: "panelForwardButton"
                visible: !!panel.page
                enabled: !!panel.page && panel.page.canGoForward
                symbol: "chevron.right"
                dark: bar.dark
                text: qsTr("Forward")
                onClicked: panel._act(function(page) { page.goForward() })
            }
            TitleBar.BarButton {
                readonly property bool loading: !!panel.page && panel.page.loading
                objectName: "panelReloadButton"
                visible: !!panel.page
                symbol: loading ? "xmark" : "arrow.clockwise"
                dark: bar.dark
                text: loading ? qsTr("Stop") : qsTr("Reload")
                onClicked: panel._act(function(page) { if (page.loading) page.stop(); else page.reload() })
            }
            // A file's, as its pane's header has them (SplitPane's fileBar).
            TitleBar.BarButton {
                objectName: "panelSaveButton"
                visible: !!panel.file && panel.file.editable
                enabled: !!panel.file && (panel.file.modified || panel.file.path === "")
                symbol: "crtplus.floppydisk"
                dark: bar.dark
                text: qsTr("Save")
                // Once the click is done: Save As's panel runs a nested event loop.
                onClicked: panel._act(function(file) { Qt.callLater(function() { file.save() }) })
            }
            TitleBar.BarButton {
                readonly property bool previewShown: !!panel.file && panel.file.previewShown
                objectName: "panelPreviewButton"
                visible: !!panel.file && panel.file.canPreview
                symbol: previewShown ? "chevron.left.forwardslash.chevron.right" : "eye"
                dark: bar.dark
                text: previewShown ? qsTr("Show Source") : qsTr("Show Preview")
                onClicked: panel._act(function(file) { file.togglePreview() })
            }
            // A device's Home and Rotate, and Fold, Half Open and Open where it
            // folds, of those in its pane's footer.
            Repeater {
                model: !panel.device || !panel.leaf ? [] : panel.leaf.deviceControls.filter(function(c) {
                    return ["home", "rotateLeft", "rotateRight"].indexOf(c.control) >= 0 || c.posture !== undefined
                })
                TitleBar.BarButton {
                    required property var modelData
                    readonly property bool isPosture: modelData.posture !== undefined
                    objectName: "panelDevice_" + modelData.control
                    lit: isPosture && !!panel.device && panel.device.posture === modelData.posture
                    Accessible.checkable: isPosture
                    Accessible.checked: lit
                    enabled: !!panel.device && panel.device.canControl
                    symbol: modelData.symbol
                    dark: bar.dark
                    text: modelData.label
                    onClicked: panel._act(function(device) { device.control(modelData.control, modelData.failed) })
                }
            }
            // A terminal's text, in its Chat View too.
            TitleBar.BarButton {
                objectName: "panelSmallerButton"
                visible: !!panel.terminal
                symbol: "textformat.size.smaller"
                glyphScale: 0.7
                dark: bar.dark
                text: qsTr("Smaller Text")
                shortcutKeys: "Meta+-"
                onClicked: panel.zoomBy(-1)
            }
            TitleBar.BarButton {
                objectName: "panelLargerButton"
                visible: !!panel.terminal
                symbol: "textformat.size.larger"
                dark: bar.dark
                text: qsTr("Larger Text")
                shortcutKeys: "Meta++"
                onClicked: panel.zoomBy(1)
            }
            // The note its pane's header has.
            TitleBar.BarButton {
                objectName: "panelNoteButton"
                visible: !!panel.terminal && !!panel.leaf && sessionManager.panesSupported
                symbol: panel.leaf ? panel.leaf.noteSymbol : "note"
                dark: bar.dark
                text: panel.leaf ? panel.leaf.noteName : ""
                // Once the click is done: the note's window runs a nested event loop.
                onClicked: Qt.callLater(panel.leaf.openNote)
            }
            TitleBar.BarButton {
                objectName: "panelChatButton"
                visible: !!panel.terminal && panel.terminal.repliesEligible
                symbol: "text.bubble"
                dark: bar.dark
                lit: panel.chatShown
                text: panel.chatShown ? qsTr("Show Terminal") : qsTr("Show Chat View")
                shortcutKeys: "Ctrl+Meta+R"
                onClicked: panel.toggleChat()
            }
            TitleBar.BarButton {
                id: lookButton
                objectName: "panelLookButton"
                visible: !!panel.terminal
                symbol: "paintpalette"
                dark: bar.dark
                text: qsTr("Look and Profile")
                onClicked: panel._popUp(barMenu, lookButton, 0, lookButton.height)
            }
            TitleBar.BarButton {
                objectName: "panelGoButton"
                symbol: "arrow.up.forward.square"
                dark: bar.dark
                text: qsTr("Go to Pane")
                onClicked: {
                    var id = panel._id
                    terminalTabs.dashboardShown = false
                    appRoot.showDashboardPane(id)
                }
            }
        }
    }
}
