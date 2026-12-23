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
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes

import "Components"
import "utils.js" as Utils

// A window's tab sidebar: a card per tab, top to bottom, the current tab's
// marked. A card shows the tab's badge, its title (the tab strip's) and its
// note. A tab with one pane shows that pane's folder, after its git branch
// in a repository (with an icon for where the repository is hosted), or
// user@host for a remote pane; a split tab shows how many panes it has, and a
// click on its card lists them in it, under its lines and indented, a card
// each with the pane's badge, title, note and place. Its chevron folds them away. Beside each title, an icon: a small terminal window in the
// profile's colours (CardIcon), unless Settings > Sidebar > Show Session
// Icons is off.
//
// A click on a card selects its tab, a click on a pane's card also focuses
// that pane, and the keyboard then goes back to the terminal. A double click
// on a split tab's card leaves its panes listed; on any other card it selects
// the tab, or focuses the pane, as a click does, and then opens a note: the
// tab's on a one-pane tab's card, the pane's on a pane's. So does the note
// button at the end of a card's title, shown on the selected card and on the
// card under the pointer, which leaves a split tab's panes listed or folded
// as they were. A right click on a tab's card opens the tab strip's menu;
// on a pane's card it focuses the pane, as a click does, and then opens the
// pane's menu (paneMenu); anywhere but on a card it opens the list's
// (listMenu). A
// drag over a card's text selects it, for ⌘C, and selects no tab. A drag
// from anywhere else on a tab's card, or from anywhere on it once the button
// has been held still a moment, moves the tab up or down the list, with its
// panes' cards (_startMove); a pane's card does not move. View > Next Card
// and Previous Card (⌃⌘↓, ⌃⌘↑) select the card under or over the selected
// one, as a click on it does (selectAdjacentCard). A card's links -- in
// its note, its branch, its repository's url and its folder -- are links
// only while Cmd is held (commandHeld): a Cmd-click opens one, in the
// default browser or, for a folder, in a new tab with Option held too.
//
// Each card is in its own terminal profile's colours (CardTheme): a tab's in
// its focused pane's, the profile the tab follows, a pane's in its own; or,
// with Settings > Sidebar > Use Profile Colors off, all in the colours picked
// there. Around them the sidebar is in Settings > Sidebar > Sidebar Color,
// through which the desktop behind the window shows, blurred, as far as
// Sidebar Opacity lets it (TerminalWindow puts it there). The divider at its
// right edge sets its width. Settings > Sidebar > Sidebar Frame puts a frame
// round it, as a profile's round its terminal, with the cards inside.
//
// In a window it starts under the tab strip while the strip runs over its
// column (two tabs or more, and Settings > Sidebar > Show Tab Bar with
// Sidebar on), and at the top, as the tabs do, while it does not
// (TerminalTabs.sidebarPanelTop). In full screen, where the title bar is
// gone, a bar across its top, beside the strip and as high, in the strip's
// colour, has the title bar's buttons; the panel, its frame and its cards
// start under it.
Rectangle {
    id: sidebar

    // The window's TerminalTabs, and its tabs' root panes, as a Repeater has
    // its items (TerminalTabs tabRepeater).
    property Item tabs: null
    property QtObject panes: null

    readonly property real minimumWidth: 180
    readonly property real maximumWidth: 360

    // The panel takes Settings > Sidebar > Sidebar Color in light and dark
    // mode alike, at Sidebar Opacity; the cards on it keep their own
    // profiles' colours, opaque. Its divider goes by the colour alone, as
    // does the blur under it.
    readonly property color _panelColor: appSettings.sidebarColor || appSettings.defaultSidebarColors.sidebarColor
    readonly property real _panelOpacity: Utils.clamp(appSettings.sidebarOpacity, 0, 1)
    readonly property bool isDark: Utils.isDark(_panelColor)
    // Utils.mix takes colours, not names: a name mixes to transparent.
    readonly property color _dividerColor: Utils.mix(_panelColor, isDark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0, 0, 0, 1), 0.15)

    function _clampedWidth(w) {
        return Utils.clamp(w, minimumWidth, maximumWidth)
    }

    // A card's links are links only while Cmd is held: underlined under the
    // pointer and taking a click, which is otherwise the card's, so a click
    // meant to select a card never opens one. No key reaches the sidebar
    // while a terminal has the focus, so Cmd is looked at while the pointer
    // is over the sidebar.
    property bool commandHeld: false
    HoverHandler { id: sidebarHover }
    Timer {
        interval: Utils.modifierPollInterval
        repeat: true
        running: sidebarHover.hovered
        onTriggered: sidebar.commandHeld = fileIO.isCommandPressed()
        onRunningChanged: if (!running) sidebar.commandHeld = false
    }

    implicitWidth: _clampedWidth(terminalWindow.sidebarWidth)
    readonly property color tint: Qt.rgba(_panelColor.r, _panelColor.g, _panelColor.b, _panelOpacity)
    color: "transparent"

    // The top bar's height: the tab strip's in full screen, else none. The
    // panel is the rest.
    readonly property real topBarHeight: tabs ? (tabs.sidebarBarHeight || 0) : 0
    readonly property real _panelHeight: Math.max(0, height - topBarHeight)

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: sidebar.topBarHeight
        z: -1
        color: sidebar.tint
    }

    // ---- Frame ----
    // Settings > Sidebar > Sidebar Frame: a frame round the panel (PanelFrame),
    // with the cards inside it. Off at Size 0. Its sides are a quarter of the
    // sidebar's width at most.
    readonly property real frameSide: sidebarFrame.frameSide
    readonly property real frameTopBottom: sidebarFrame.frameTopBottom
    readonly property bool framed: sidebarFrame.framed

    PanelFrame {
        id: sidebarFrame
        anchors.fill: parent
        anchors.topMargin: sidebar.topBarHeight
        z: -1
        frameSizeSetting: appSettings.sidebarFrameSize
        topBottomSetting: appSettings.sidebarFrameTopBottom
        frameColor: appSettings.sidebarFrameColor || appSettings.defaultSidebarColors.sidebarFrameColor
        shininessSetting: appSettings.sidebarFrameShininess
        solid: appSettings.sidebarFrameSolid
        flat: appSettings.sidebarFrameFlat
        radiusSetting: appSettings.sidebarFrameRadius
        panelColor: sidebar._panelColor
        panelDark: sidebar.isDark
    }

    /// The links in a note, in order: [{ start, end, href }]. A path that
    /// names a file or folder on disk, from / or ~/ at a word's start (a
    /// file: href), and a web address: http or https, or one written without
    /// its scheme, from www. or a name ending in a common domain (an https
    /// href). Nothing else: a note can be an AI tool's, and a click opens
    /// what it says.
    function noteLinks(text) {
        var links = []
        var m
        if (typeof fileIO !== "undefined" && fileIO) {
            var pathStart = /(^|[\s(])(~?\/)/g
            while ((m = pathStart.exec(text)) !== null) {
                var start = m.index + m[1].length
                var lineEnd = text.indexOf("\n", start)
                var found = fileIO.existingPathAt(text.substring(start, lineEnd < 0 ? text.length : lineEnd))
                if (found.length) {
                    links.push({ start: start, end: start + found.length,
                                 href: "file://" + encodeURI(found.path) })
                    pathStart.lastIndex = start + found.length
                } else {
                    pathStart.lastIndex = start + 1
                }
            }
        }
        var paths = links.length
        var web = /https?:\/\/[^\s<>"]+|www\.[^\s<>"]+|[a-z0-9][a-z0-9-]*(?:\.[a-z0-9-]+)*\.(?:com|org|net|io|dev|jp|co|ai|me|gg|xyz|info|edu|gov|uk|de|fr|us|ca|au|tv|ly|so|to|cc|ch|nl|eu|page|site|tech|cloud)(?![\w-])(?:\/[^\s<>"]*)?/gi
        while ((m = web.exec(text)) !== null) {
            var url = _withoutTrailingPunctuation(m[0])
            var s = m.index, e = s + url.length
            var schemed = /^https?:\/\//i.test(url)
            // Nothing after the scheme: plain text.
            if (schemed && url.length <= url.indexOf("//") + 2) continue
            // Inside a word, an email address or a path: not an address.
            if (s > 0 && /[\w@\/.:~-]/.test(text.charAt(s - 1))) continue
            var inPath = false
            for (var i = 0; i < paths; i++)
                if (s < links[i].end && e > links[i].start) inPath = true
            if (inPath) continue
            links.push({ start: s, end: e, href: schemed ? url : "https://" + url })
            web.lastIndex = e
        }
        links.sort(function(a, b) { return a.start - b.start })
        return links
    }

    /// A note as StyledText: escaped, its line breaks kept, and its links
    /// (noteLinks) marked. `anchors`: "all", each a link to its href; "index",
    /// each a link to its place in `links`, for the twin that finds the link
    /// under the pointer; or that place, only that link a link (underlined:
    /// StyledText underlines every link), the others in `color`.
    function noteMarkup(text, links, anchors, color) {
        var out = ""
        var last = 0
        for (var i = 0; i < links.length; i++) {
            var l = links[i]
            // The href goes in unescaped: StyledText takes an attribute as
            // written, and no link holds a quote.
            var shown = _escaped(text.substring(l.start, l.end))
            out += _escaped(text.substring(last, l.start))
            if (anchors === "all")
                out += "<a href=\"" + l.href + "\">" + shown + "</a>"
            else if (anchors === "index" || anchors === i)
                out += "<a href=\"" + i + "\">" + shown + "</a>"
            else
                out += "<font color=\"" + color + "\">" + shown + "</font>"
            last = l.end
        }
        return out + _escaped(text.substring(last))
    }

    /// A note as StyledText, each of its links a link.
    function linkified(text) {
        return noteMarkup(text, noteLinks(text), "all", "")
    }

    /// Opens a link Cmd-clicked on a card: a file or folder as a
    /// terminal's paths open, never run, as an AI tool may have written the
    /// note; a web address in the browser pane of the card's tab, or a new one
    /// beside its pane, as a terminal's links open (Settings > Web), and in
    /// the default browser with Option held too.
    function openCardLink(card, href) {
        if (!/^https?:/i.test(href)) {
            fileIO.openPath(decodeURI(href.replace(/^file:\/\//, "")))
            return
        }
        if (!appSettings.browserOpensLinks || fileIO.isOptionPressed()) {
            Qt.openUrlExternally(href)
            return
        }
        var pane = card.leaf
        if (!pane && card.linkRoot) {
            var leaves = card.linkRoot.allLeaves()
            for (var i = 0; i < leaves.length && !pane; i++)
                if (leaves[i].isFocused) pane = leaves[i]
            if (!pane && leaves.length > 0) pane = leaves[0]
        }
        if (pane && pane._openWebLink) pane._openWebLink(href)
        else Qt.openUrlExternally(href)
    }

    /// The web page of a branch, from its repository's remote url: on
    /// GitHub and Bitbucket only, whose pages are known; empty elsewhere.
    function branchPageUrl(remote, host, branch) {
        if (!remote || !branch || (host !== "github" && host !== "bitbucket")) return ""
        var m = /^(?:ssh:\/\/)?(?:[^@\/]+@)?([^:\/]+)[:\/](.+?)(?:\.git)?\/?$/.exec(remote.replace(/^https?:\/\//, ""))
        if (!m) return ""
        var base = "https://" + m[1].replace(/:\d+$/, "") + "/" + m[2]
        return base + (host === "github" ? "/tree/" : "/src/") + encodeURI(branch)
    }

    // A full stop or comma after an address is the sentence's. A closing
    // bracket is the address's only when the address opened one.
    function _withoutTrailingPunctuation(url) {
        while (url.length > 0) {
            var c = url.charAt(url.length - 1)
            var open = c === ")" ? "(" : (c === "]" ? "[" : "")
            if (".,;:!?'".indexOf(c) === -1
                    && (open === "" || url.split(open).length >= url.split(c).length))
                break
            url = url.substring(0, url.length - 1)
        }
        return url
    }

    function _escaped(s) {
        return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
                .replace(/"/g, "&quot;").replace(/\r/g, "").replace(/\n/g, "<br>")
    }

    /// What the card of a browser pane or of a simulator pane says, and of a
    /// tab whose only pane is one: { title, place }, for `name` the pane's
    /// own name, or the tab's for a tab's only pane ("" for none). null for
    /// a terminal's pane, whose card has its header's title and placeOf.
    /// A page: its title, and where it is, its host (its address when it
    /// has none); with no title, its address, as its address field shows
    /// it, and nothing under it. A device: the app in front
    /// on it, by its name, and the device's name; with none, the device's
    /// name, and its home screen or else what the device is doing, in its
    /// header's word ("Not Booted"). Named: the name, and what it would
    /// have had for its title. The place is never the title again.
    function cardTextOf(leaf, name) {
        if (!leaf || !(leaf.browser || leaf.simulator || leaf.android || leaf.fileView)) return null
        var lines
        if (leaf.fileView) {
            // A file's: its name, and its folder.
            var path = leaf.fileView.path
            var slash = path.lastIndexOf("/")
            lines = slash > 0 ? [leaf.fileView.title, tabs.shortDir(path.substring(0, slash))]
                              : [leaf.fileView.title]
        } else if (leaf.browser) {
            var b = leaf.browser
            var shown = b.bookmarksShown ? qsTr("Bookmarks") : Utils.shownUrl(b.address)
            var host = b.bookmarksShown ? "" : Utils.urlHost(b.address)
            lines = b.title ? [b.title, host || shown] : [shown]
        } else if (leaf.android) {
            // An Android emulator's: its AVD, and what it is doing.
            lines = [leaf.android.shownName, leaf.android.shortStatus]
        } else {
            var sim = leaf.simulator
            lines = sim.frontApp !== "" ? [sim.frontApp, sim.shownName]
                  : [sim.shownName, sim.homeScreen ? qsTr("Home Screen") : sim.shortStatus]
        }
        if (name) lines.unshift(name)
        var place = ""
        for (var i = 1; i < lines.length && place === ""; i++)
            if (lines[i] && lines[i] !== lines[0]) place = lines[i]
        return { title: lines[0] || "", place: place }
    }

    /// Where a terminal's pane is: its folder, or user@host for a remote
    /// one.
    function placeOf(leaf) {
        var t = leaf ? leaf.terminal : null
        if (!t) return ""
        if (tabs.isRemoteProcess(t.foregroundProcessName))
            return t.foregroundProcessLabel || t.foregroundProcessName
        return tabs.shortDir(t.currentDir)
    }

    /// The local folder a pane's place shows, whole: empty for a browser
    /// pane or a remote one, whose place is no folder here.
    function folderOf(leaf) {
        var t = leaf && !leaf.browser ? leaf.terminal : null
        if (!t || tabs.isRemoteProcess(t.foregroundProcessName)) return ""
        return t.currentDir || ""
    }

    /// A card's folder Cmd-clicked: shown in Finder, or with Option held too
    /// a new tab opened in it.
    function openCardFolder(folder) {
        if (!folder) return
        if (fileIO.isOptionPressed()) tabs.addTabWithWorkDir(folder)
        else fileIO.openPath(folder)
    }

    /// The git branch of a pane's folder, shown before it, with a * while
    /// the repository has changes not committed; none for a remote pane,
    /// which shows user@host.
    function branchOf(leaf) {
        var t = leaf ? leaf.terminal : null
        if (!t || tabs.isRemoteProcess(t.foregroundProcessName) || !t.gitBranch) return ""
        return t.gitBranch + (t.gitDirty ? "*" : "")
    }

    /// Where the repository of a pane's branch (branchOf) is hosted:
    /// "github", "bitbucket" or "git"; empty with no branch shown.
    function branchHostOf(leaf) {
        return branchOf(leaf) !== "" ? (leaf.terminal.gitHost || "git") : ""
    }

    /// The url of the remote that repository fetches from, shown under the
    /// place on a card showing all it has; empty with no branch shown.
    function repoUrlOf(leaf) {
        return branchOf(leaf) !== "" ? (leaf.terminal.gitRemoteUrl || "") : ""
    }

    /// The icons drawn before a branch, by where its repository is hosted
    /// (Utils.gitHostIcons).
    readonly property var branchIcons: Utils.gitHostIcons

    /// What a card's place line says to VoiceOver: "GitHub main • ~/a".
    function placeDescription(host, branch, place) {
        if (branch === "") return place
        var icon = branchIcons[host]
        return (icon ? icon.name + " " : "") + branch + " \u2022 " + place
    }

    /// The profile a pane is drawn in: its own, as its header has it.
    function profileOf(leaf) {
        return leaf ? leaf.effectiveProfile : terminalWindow.profileSettings
    }

    // ---- What a card's icon shows (CardIcon) ----
    // A tab of one pane: a prompt.
    readonly property var promptGlyph: ({ kind: "prompt", half: "" })
    // A browser pane, or a tab whose only pane is one: a globe.
    readonly property var globeGlyph: ({ kind: "globe", half: "" })
    // A simulator pane, or a tab whose only pane is one: a handheld device.
    readonly property var deviceGlyph: ({ kind: "device", half: "" })
    // A file pane, or a tab whose only pane is one: a page of text.
    readonly property var fileGlyph: ({ kind: "file", half: "" })

    /// How a split tab is divided, from its panes' places as
    /// TerminalTabs.panePlaceWords names them ("left", "top-right",
    /// "middle"...), every split counted as halves: "columns" (side by side),
    /// "rows" (one above another), "grid" (both halves split again, a cross),
    /// or one half split again the other way: "splitColumns" with `half`
    /// "left" or "right", the half whose panes are one above another, or
    /// "splitRows" with `half` "top" or "bottom". A left or right word is a
    /// side-by-side split, a top or bottom word one above another; "middle"
    /// and "center" say nothing of the direction, and no words at all are
    /// columns. Split both ways, the first split is the one every pane is on
    /// a side of; every pane in a corner, a grid. The half split again is the
    /// one with a pane named after it as well ("bottom-left": the bottom).
    function splitGlyph(places) {
        function sideBySide(p) { return p.indexOf("left") >= 0 || p.indexOf("right") >= 0 }
        function stacked(p) { return p.indexOf("top") >= 0 || p.indexOf("bottom") >= 0 }
        var anySide = places.some(sideBySide), anyStacked = places.some(stacked)
        if (anySide && anyStacked) {
            var allSide = places.every(sideBySide), allStacked = places.every(stacked)
            if (allSide && allStacked) return { kind: "grid", half: "" }
            if (allStacked)
                return { kind: "splitRows",
                         half: places.some(function(p) { return p.indexOf("bottom-") === 0 }) ? "bottom" : "top" }
            return { kind: "splitColumns",
                     half: places.some(function(p) { return /-right$/.test(p) }) ? "right" : "left" }
        }
        return { kind: anyStacked ? "rows" : "columns", half: "" }
    }

    /// The part of its tab's icon a pane is, from its place, in fractions of
    /// the icon: { x0, x1, y0, y1 }. Halves, as in splitGlyph: "left" is the
    /// left half, "top-right" the top right quarter. "middle" is the middle
    /// half of its direction ("top-middle": across; "middle-right": down;
    /// alone, the direction `glyph` divides first), "center" that both ways.
    /// Null for no place or a word it does not know: the card shows a prompt.
    function paneRegion(place, glyph) {
        var words = String(place || "").split("-").filter(function(w) { return w !== "" })
        if (words.length === 0) return null
        var x = [0, 1], y = [0, 1], middle = [0.25, 0.75]
        for (var i = 0; i < words.length; i++) {
            switch (words[i]) {
            case "left": x = [0, 0.5]; break
            case "right": x = [0.5, 1]; break
            case "top": y = [0, 0.5]; break
            case "bottom": y = [0.5, 1]; break
            case "center": x = middle; y = middle; break
            case "middle":
                if (words.length === 2) {
                    if (i === 0) y = middle
                    else x = middle
                } else if (glyph && (glyph.kind === "rows" || glyph.kind === "splitRows")) {
                    y = middle
                } else {
                    x = middle
                }
                break
            default: return null
            }
        }
        return { x0: x[0], x1: x[1], y0: y[0], y1: y[1] }
    }

    /// Whether a split tab's card lists its panes. Per tab, for as long as the
    /// window is open (TerminalTabs.sidebarExpandedTabs).
    function isExpanded(tabUuid) {
        return !!tabs && tabUuid !== "" && !!tabs.sidebarExpandedTabs[tabUuid]
    }

    function setExpanded(tabUuid, expanded) {
        if (!tabs || tabUuid === "") return
        var m = tabs.tabsModel
        var was = tabs.sidebarExpandedTabs
        // Only the tabs still in the window keep theirs.
        var next = {}
        for (var i = 0; i < m.count; i++) {
            var id = m.get(i).tabUuid || ""
            if (id !== "" && id !== tabUuid && was[id]) next[id] = true
        }
        if (expanded) next[tabUuid] = true
        tabs.sidebarExpandedTabs = next
    }

    /// The split tabs whose cards list their panes (`expanded`), or have them
    /// folded (not `expanded`).
    function _splitTabIds(expanded) {
        var out = []
        if (!tabs || !panes) return out
        var m = tabs.tabsModel
        for (var i = 0; i < m.count; i++) {
            var id = m.get(i).tabUuid || ""
            var root = panes.itemAt(i)
            if (id === "" || !root || isExpanded(id) !== expanded) continue
            if (root.allLeaves().filter(function(l) { return l && l._alive }).length > 1) out.push(id)
        }
        return out
    }

    /// Lists the panes of every split tab's card, or folds them all away. The
    /// tab and the pane in focus stay as they are, as with a card's chevron.
    function _setAllExpanded(expanded) {
        if (!tabs) return
        var next = {}
        if (expanded)
            _splitTabIds(true).concat(_splitTabIds(false)).forEach(function(id) { next[id] = true })
        tabs.sidebarExpandedTabs = next
    }

    // ---- Clicks ----
    // The last click on a tab's card or a pane's. A double click's first
    // click selects, and lists a split tab's folded panes; if the list
    // scrolls to show the selected card, the cards move: the second click then
    // lands on another card. Whichever card takes it, the double click is this
    // click's: on a split tab's card, `split`, it leaves the panes listed and
    // opens no note; on any other card it asks for that card's note.
    property var _lastClick: null

    function _clicked(card, split) {
        _lastClick = { card: card, tabUuid: card.tabUuid, split: split, at: Date.now() }
    }

    /// For the second click of a double click on a card: the click it ends,
    /// as _clicked() keeps it. `own` is the card's own, for a double click
    /// whose first click was not on a card. _finishDoubleClick() carries it
    /// out once the button is up.
    function _doubleClicked(own) {
        var c = _lastClick
        _lastClick = null
        if (!c || Date.now() - c.at > Qt.styleHints.mouseDoubleClickInterval) c = own
        return c
    }

    /// A split tab's card: its panes listed, as the first click left them;
    /// called off (`openNote` false) too. Any other card: its
    /// note asked for (Card.noteAsked), unless called off or the card is
    /// gone. Once the button is up, so that nothing moves under it while it
    /// is down.
    function _finishDoubleClick(c, openNote) {
        if (!c) return
        if (c.split) setExpanded(c.tabUuid, true)
        else if (openNote && c.card) c.card.noteAsked()
    }

    // The tab's note, or the pane's (`c`, as Card.noteOpener reads it). Only
    // a daemon that keeps tab notes has pane notes: with any other a pane's
    // note is its tab's, the one Tab Note… opens for the focused pane, and
    // the card's tab was selected and its pane focused first.
    function _openNoteOf(c) {
        if (!tabs || !c) return
        var index = tabs.rowForTabUuid(c.tabUuid)
        if (index < 0) return
        if (!c.pane || !sessionManager.panesSupported)
            tabs.openNoteDialog(index, false)
        else if (c.leaf && c.leaf._alive)
            tabs.openPaneNoteDialog(c.leaf)
    }

    // ---- Selecting a card ----
    // Tab `index`, as a click on its card selects it: the tabs' area
    // cross-fades to it (selectTabFaded), and then the keyboard goes back to
    // the terminal. What the switch then does is looked up now: the card may
    // be gone by the time the tab is switched. `then`, if given, runs last,
    // once the tab is selected (Card.noteOpener).
    function _selectTabCard(index, then) {
        var win = terminalWindow
        var arrived = _choose(index, null)
        tabs.selectTabFaded(index, function() {
            arrived()
            win.focusActivePaneLater()
            if (then) then()
        })
    }

    // Pane `leaf` of tab `index`, whose root pane is `root`, as a click on
    // its card focuses it: of the tab shown, its dim eases off as it takes
    // the focus; of another tab, the tabs' area cross-fades to it. Then the
    // keyboard goes back to the terminal; with `menu`, `then` opens a menu,
    // which takes it instead: handed to the terminal once the event is over,
    // it would be taken from the menu.
    function _selectPaneCard(index, root, leaf, then, menu) {
        var win = terminalWindow
        var shown = tabs.currentIndex === index
        var arrived = _choose(index, leaf)
        tabs.selectTabFaded(index, function() {
            arrived()
            if (root && leaf && leaf.isLeaf && leaf._alive && leaf._rootPane() === root) {
                root.focusPane(leaf, true, true, shown)
                // Over the tabs, the Dashboard shows what the card is.
                tabs.dashboardPick(leaf)
            }
            if (!menu) win.focusActivePaneLater()
            if (then) then()
        })
    }

    // ---- The cards from the keyboard ----
    // View > Next Card and Previous Card (⌃⌘↓, ⌃⌘↑: TerminalWindow's
    // nextCardAction and previousCardAction, only while the sidebar is
    // shown) select the card under or over the selected one, in the order
    // the list shows them: each tab's card and, under a split tab's while
    // they are listed, its panes' cards. A folded split tab's card is one
    // card: its panes are not gone into. Each is selected as a click on it
    // selects it (_selectTabCard, _selectPaneCard), and scrolled into view
    // (showCurrentTimer). Nothing past the first card or the last, nor
    // while a tab is being moved.
    //
    // They go on from the card last chosen in the sidebar, by a click or a
    // key (_chosen), while what is selected is what it chose, or the tabs'
    // area is still on its way there (a key held down goes on from the card
    // chosen, not from the one still shown); else from the tab shown's
    // focused pane's card while its panes are listed, else from its card.
    // The tab shown's card and its focused pane's are both marked: a card
    // whose choosing would change nothing is passed over, so that each key
    // moves the mark.
    //
    // _chosen: { root, leaf } of the card (leaf null on a tab's card), and
    // what was selected (`from`, until the choice is made) and what will be
    // (`to`), each { root, leaf }: a tab's root pane and its focused pane.
    property var _chosen: null

    Connections {
        target: nextCardAction
        function onTriggered() { sidebar.selectAdjacentCard(1) }
    }
    Connections {
        target: previousCardAction
        function onTriggered() { sidebar.selectAdjacentCard(-1) }
    }

    /// Selects the card under the selected one (`step` 1) or over it (-1).
    function selectAdjacentCard(step) {
        if (!tabs || !panes || _moveRow) return
        var order = _cardOrder()
        var from = _selectedCard(order)
        if (from.at < 0) return
        var s = from.selection
        for (var i = from.at + step; i >= 0 && i < order.length; i += step) {
            var e = order[i]
            if (e.root === s.root && (!e.leaf || e.leaf === s.leaf)) continue
            if (e.leaf) _selectPaneCard(e.tab, e.root, e.leaf, _showChosen)
            else _selectTabCard(e.tab, _showChosen)
            return
        }
    }

    function _showChosen() { showCurrentTimer.restart() }

    /// The cards in the order the list shows them: { tab, root, leaf }, leaf
    /// null on a tab's card.
    function _cardOrder() {
        var out = []
        var m = tabs.tabsModel
        for (var i = 0; i < m.count; i++) {
            var root = panes.itemAt(i)
            out.push({ tab: i, root: root, leaf: null })
            var leaves = root ? root.allLeaves().filter(function(l) { return l && l._alive }) : []
            if (leaves.length > 1 && isExpanded(m.get(i).tabUuid || ""))
                for (var k = 0; k < leaves.length; k++)
                    out.push({ tab: i, root: root, leaf: leaves[k] })
        }
        return out
    }

    /// Where the selected card is in `order` (`at`, -1 for nowhere), and the
    /// selection it stands for, made or on its way.
    function _selectedCard(order) {
        var now = _selectionNow()
        var c = _chosen
        if (c && (_sameSelection(now, c.to) || (c.from && _sameSelection(now, c.from)))) {
            for (var k = 0; k < order.length; k++)
                if (order[k].root === c.root && order[k].leaf === c.leaf)
                    return { at: k, selection: c.to }
        }
        var at = -1
        for (var i = 0; i < order.length; i++) {
            if (order[i].tab !== tabs.currentIndex) continue
            if (!order[i].leaf) at = i
            else if (order[i].leaf === now.leaf) return { at: i, selection: now }
        }
        return { at: at, selection: now }
    }

    /// What is selected: the tab shown's root pane, and its focused pane.
    function _selectionNow() {
        var root = panes.itemAt(tabs.currentIndex)
        return { root: root, leaf: _focusedLeafOf(root) }
    }

    function _focusedLeafOf(root) {
        var l = root ? root.allLeaves() : []
        for (var i = 0; i < l.length; i++)
            if (l[i] && l[i]._alive && l[i].isFocused) return l[i]
        return null
    }

    function _sameSelection(a, b) {
        return !!a.root && a.root === b.root && a.leaf === b.leaf
    }

    /// Notes the card of tab `index`, or of its pane `leaf`, as the one
    /// chosen; returns what marks the choice made, once it is.
    function _choose(index, leaf) {
        if (!panes) return function() {}
        var root = panes.itemAt(index)
        var c = { root: root, leaf: leaf, from: _selectionNow(),
                  to: { root: root, leaf: leaf || _focusedLeafOf(root) } }
        _chosen = c
        return function() { c.from = null }
    }

    // Another tab shown: on the way to the card chosen, it is there; shown
    // any other way, the card chosen no longer is.
    function _tabShown() {
        var c = _chosen
        if (!c) return
        if (c.to.root && panes && panes.itemAt(tabs.currentIndex) === c.to.root) c.from = null
        else _chosen = null
    }

    // Tab `index` selected other than in the sidebar (TerminalTabs.tabSelected):
    // from the tab strip, Next Tab or Previous Tab, the bell, or a pane focused
    // from elsewhere. Its card opens as a click on it opens it (row._click): a
    // split tab's panes listed, kept in view as they grow in (showCurrentTimer),
    // and the tab shown before left as it was. A selection the sidebar made
    // (_chosen, whichever of this and _tabShown runs first) is its own: Next
    // Card and Previous Card, and a card's note button, list no panes.
    function _openSelectedCard(index) {
        if (!tabs || !panes || index < 0 || index >= tabs.tabsModel.count) return
        var root = panes.itemAt(index)
        if (!root || (_chosen && _chosen.to.root === root)) return
        var id = tabs.tabsModel.get(index).tabUuid || ""
        var live = root.allLeaves().filter(function(l) { return l && l._alive })
        if (live.length > 1 && !isExpanded(id)) setExpanded(id, true)
    }

    /// In row `r`, the tab shown's, the card of the pane last chosen in the
    /// sidebar, laid out, while what it chose is what is selected; else null.
    function _chosenPaneCard(r) {
        var c = _chosen
        if (!c || !c.leaf || !panes || !_sameSelection(_selectionNow(), c.to)) return null
        return r.paneCardOf(c.leaf)
    }

    /// Scrolls the list as little as it takes to show all of `card`.
    function _showWhole(card) {
        var y = card.mapToItem(list.contentItem, 0, 0).y
        var to = list.contentY
        if (y + card.height > to + list.height) to = y + card.height - list.height
        if (y < to) to = y
        if (to !== list.contentY) list.contentY = to
    }

    // ---- A pane's menu ----
    // A right click on a pane's card focuses the pane (the row's
    // _paneRightClick) and then opens this menu: the window's Pane menu items
    // for one pane, and Take Back from AI while the pane is handed over to an
    // AI tool. Those items act on the current tab's focused pane
    // (TerminalWindow._menuPane), so the menu opens only once the pane is
    // that one, after the tabs' area has switched to its tab
    // (selectTabFaded), and closes should another pane become it while it is
    // open, or the pane go. While it is open it has the keyboard; once it
    // closes, the terminal has it again.
    Menu {
        id: paneMenu
        objectName: "paneMenu"
        // The pane it is opened for, and what takeBackFromAI takes for it while
        // it is handed over to an AI tool, as when it opened.
        property Item leaf: null
        property var handedOverSessions: []
        MenuItem { action: closePaneAction }
        MenuSeparator { }
        MenuItem { action: renamePaneAction }
        MenuItem {
            action: resetPaneNameAction
            visible: resetPaneNameAction.enabled
            height: visible ? implicitHeight : 0
        }
        MenuSeparator { }
        MenuItem { action: paneNoteAction }
        MenuItem { action: paneHeaderAction }
        MenuItem {
            action: resetFrameAction
            visible: resetFrameAction.enabled
            height: visible ? implicitHeight : 0
        }
        MenuItem {
            text: qsTr("Take Back from AI")
            visible: paneMenu.handedOverSessions.length > 0
            height: visible ? implicitHeight : 0
            onTriggered: sidebar.tabs.takeBackFromAI(paneMenu.handedOverSessions)
        }
        MenuSeparator { }
        MenuItem { action: expandPaneWideAction }
        MenuItem { action: expandPaneTallAction }
        MenuItem { action: expandPaneWholeAction }
        MenuItem { action: expandPaneLeftAction }
        MenuItem { action: expandPaneRightAction }
        MenuItem { action: expandPaneUpAction }
        MenuItem { action: expandPaneDownAction }
        MenuSeparator { }
        MenuItem { action: detachPaneAction }
    }

    /// Whether the pane menu's items act on `leaf` now: the current tab's
    /// focused pane, as TerminalWindow._menuPane reads it.
    function _paneMenuActsOn(leaf) {
        return !!tabs && !!leaf && leaf._alive && tabs.paneMenuLeaf(tabs.currentIndex) === leaf
    }

    /// Once `leaf` is focused: its menu opens. When it is gone meanwhile, or
    /// another pane is focused, none does, and the keyboard goes back to the
    /// terminal, as after a click.
    function _popupPaneMenu(leaf) {
        if (!_paneMenuActsOn(leaf)) {
            terminalWindow.focusActivePaneLater()
            return
        }
        paneMenu.leaf = leaf
        // A browser or simulator pane's AI tool has no session to take back.
        paneMenu.handedOverSessions = (leaf.handedOver || []).map(function(pane) { return pane.session })
                                                             .filter(function(session) { return session !== "" })
        paneMenu.popup()
    }

    // Open, its items would act on another pane: it closes. A turn later:
    // closed in here it would change what the binding reads while it is
    // notifying (a binding loop).
    readonly property bool _paneMenuStale: paneMenu.visible && !_paneMenuActsOn(paneMenu.leaf)
    // Open over the panes: a browser pane's page is frozen meanwhile
    // (TerminalTabs.browsersFrozen), or it would hide the menu.
    readonly property bool paneMenuShown: paneMenu.visible || listMenu.visible
    on_PaneMenuStaleChanged: if (_paneMenuStale) Qt.callLater(_closeStalePaneMenu)
    function _closeStalePaneMenu() { if (_paneMenuStale) paneMenu.close() }

    // ---- The list's menu ----
    // A right click on the sidebar where there is no card (listMouse). Only a
    // split tab's card has panes to list or fold: with none to change as the
    // menu opens, its item is disabled.
    Menu {
        id: listMenu
        objectName: "listMenu"
        property bool canCollapse: false
        property bool canExpand: false
        MenuItem { action: newTabAction }
        MenuItem { action: newWindowAction }
        MenuSeparator { }
        MenuItem {
            text: qsTr("Collapse All Cards")
            enabled: listMenu.canCollapse
            onTriggered: sidebar._setAllExpanded(false)
        }
        MenuItem {
            text: qsTr("Expand All Cards")
            enabled: listMenu.canExpand
            onTriggered: sidebar._setAllExpanded(true)
        }
    }

    function _popupListMenu() {
        listMenu.canCollapse = _splitTabIds(true).length > 0
        listMenu.canExpand = _splitTabIds(false).length > 0
        listMenu.popup()
    }

    // ---- Selected text ----
    // The card with text selected in it: one at a time. While there is one
    // the sidebar has the keyboard (selectionKeys), so that ⌘C and Edit >
    // Copy copy it, not the terminal's selection; then, as after a click on a
    // card, the keyboard goes back to the terminal. So it does, the selection
    // gone, on a key typed (not passed on to the terminal), a press on any
    // card, the card folding or its line changing; and the selection goes
    // when the keyboard goes elsewhere in the window.
    property Card _selectionCard: null

    function _selectionMade(card) {
        if (_selectionCard && _selectionCard !== card) _selectionCard.clearSelection()
        _selectionCard = card
        selectionKeys.forceActiveFocus()
    }

    function _selectionGone(card) {
        if (_selectionCard !== card) return
        _selectionCard = null
        if (selectionKeys.activeFocus) terminalWindow.focusActivePaneLater()
    }

    function _dropSelection() {
        var c = _selectionCard
        _selectionCard = null
        if (c) c.clearSelection()
        if (selectionKeys.activeFocus) terminalWindow.focusActivePaneLater()
    }

    // The keyboard went elsewhere in the window: the selection goes. Not
    // when the window did: back in it, it has the keyboard again.
    function _keysLeft() {
        var w = sidebar.Window.window
        if (!selectionKeys.activeFocus && w && w.active) _dropSelection()
    }

    Item {
        id: selectionKeys
        Keys.onPressed: function(event) {
            if (event.text === "" || (event.modifiers & (Qt.ControlModifier | Qt.MetaModifier))) return
            event.accepted = true
            sidebar._dropSelection()
        }
        onActiveFocusChanged: if (!activeFocus) Qt.callLater(sidebar._keysLeft)
    }

    Connections {
        target: selectionKeys.activeFocus ? copyAction : null
        function onTriggered() {
            if (sidebar._selectionCard) sidebar._selectionCard.copySelection()
            sidebar._dropSelection()
        }
    }

    // ---- Moving a tab ----
    // A tab's card dragged up or down the list (Card.moveItem): its row, with
    // the panes' cards listed under it, follows the pointer inside the list's
    // view, and the rows it passes ease out of its way; near the list's top
    // or bottom edge, or past it, the list scrolls. Dropped, the tab moves
    // there as at the end of the tab strip's drag (TerminalTabs.moveTab), the
    // tab shown staying shown, and the row eases into its place. Escape, or a
    // drop where it started, moves nothing.
    property Item _moveRow: null
    // Its tab's index, and where the tab goes if dropped now.
    property int _moveFrom: -1
    property int _moveTo: -1
    // How far down the row the pointer was when the move started, and the
    // pointer now, in the list's view.
    property real _moveGrab: 0
    property real _movePointer: 0
    // Out of this window, carried (TabCarry): its row is back in its place.
    property bool _moveOut: false
    // The rows passed ease out of the way; at the end they are all back in
    // their places at once, as the move lays them out.
    property bool _moveEasing: false
    // How near the list's edge the pointer scrolls it, and how fast at most
    // (pixels a step, a step a frame).
    readonly property real _moveEdge: 32
    readonly property real _moveSpeed: 12

    /// Starts moving `row`'s tab, the pointer `grab` down the row and
    /// `pointer` down the list's view. False while another is moving.
    function _startMove(row, grab, pointer) {
        if (_moveRow || !tabs) return false
        _moveFrom = row.tabIndex
        _moveTo = row.tabIndex
        _moveGrab = grab
        _movePointer = pointer
        _moveEasing = true
        _moveRow = row
        // For Escape: the terminal takes it before any shortcut.
        moveKeys.forceActiveFocus()
        return true
    }

    // `at` is the pointer on the screen.
    function _dragMove(pointer, at) {
        if (!_moveRow) return
        _moveOut = tabCarry.follow(terminalWindow, _moveRow.tabUuid, _moveRow.title, at)
        _movePointer = pointer
        _moveTo = _moveOut ? _moveFrom : _moveTarget()
    }

    /// The place among the cards for a tab carried over this window
    /// (TabCarry), the pointer at `at` on the screen; -1 outside the sidebar.
    function slotAt(at) {
        if (!sidebar.contains(sidebar.mapFromGlobal(at.x, at.y))) return -1
        var y = list.contentItem.mapFromGlobal(at.x, at.y).y
        // A row far outside the view is not made: above it, or below.
        var slot = 0
        for (var i = 0; i < list.count; i++) {
            var r = list.itemAtIndex(i)
            if (!r) continue
            if (y < r.y + r.height / 2) return i
            slot = i + 1
        }
        return slot
    }

    /// Ends the move: dropped (`drop`), the tab goes where its row is; else
    /// nowhere. The row eases from where it was to its place, and the
    /// keyboard goes back to the terminal.
    function _endMove(drop) {
        var r = _moveRow
        if (!r) return
        var from = _moveFrom
        var out = _moveOut
        var to = drop && !out ? _moveTarget() : from
        var shownAt = r.y + r._follow
        _moveEasing = false
        _moveRow = null
        _moveFrom = -1
        _moveTo = -1
        _moveOut = false
        if (moveKeys.activeFocus) terminalWindow.focusActivePaneLater()
        if (out && drop) tabCarry.drop()
        else if (out) tabCarry.stop()
        if (to !== from) tabs.moveTab(from, to, sidebar)
        // Laid out now, the rows in their new places: until then the row's
        // place is its old one.
        list.forceLayout()
        r._settleFrom(shownAt - r.y, true)
    }

    // A tab moved by other than this sidebar's drag: on the tab strip, or on
    // a paired device (TerminalTabs.tabMoving). Each row eases from where it
    // was drawn into its new place, the moved tab's over the others. Where
    // they were while the tab moves.
    property var _rowsWere: null
    Connections {
        target: sidebar.tabs
        function onTabMoving(from, to, by) {
            sidebar._rowsWere = null
            if (by === sidebar) return
            var was = []
            for (var i = 0; i < list.count; i++) {
                var r = list.itemAtIndex(i)
                if (r) was.push({ row: r, top: r.y + r._gap + r._follow + r._settle, over: r.tabIndex === from })
            }
            sidebar._rowsWere = was
        }
        function onTabMoved(from, to, by) {
            var was = sidebar._rowsWere
            sidebar._rowsWere = null
            if (!was) return
            // Laid out now, the rows in their new places: until then each
            // row's place is its old one. A move of this sidebar's own,
            // called off by the tab moving, has put its rows back
            // (_gap, _follow).
            list.forceLayout()
            for (var i = 0; i < was.length; i++)
                was[i].row._settleFrom(was[i].top - was[i].row.y, was[i].over)
        }
    }

    /// The moved row's top, in the list's content: where the pointer has it,
    /// inside the list's view, and no higher than the first row's place nor
    /// lower than the last's.
    function _movedTop(row) {
        var top = Math.max(list.contentY, list.originY)
        var bottom = Math.min(list.contentY + list.height, list.originY + list.contentHeight) - row.height
        return Math.max(top, Math.min(bottom, list.contentY + _movePointer - _moveGrab))
    }

    /// Where the moved row's tab goes if dropped now: past each row below it
    /// whose middle its bottom edge has passed, or above it whose middle its
    /// top edge has. The rows' middles where they are laid out, not where
    /// they have eased to: the answer goes by the pointer alone.
    function _moveTarget() {
        var r = _moveRow
        var top = _movedTop(r)
        var to = _moveFrom
        for (var i = _moveFrom + 1; i < list.count; i++) {
            var below = list.itemAtIndex(i)
            if (!below || top + r.height <= below.y + below.height / 2) break
            to = i
        }
        if (to !== _moveFrom) return to
        for (var j = _moveFrom - 1; j >= 0; j--) {
            var above = list.itemAtIndex(j)
            if (!above || top >= above.y + above.height / 2) break
            to = j
        }
        return to
    }

    /// How far the list scrolls a step while a tab is moved: up with the
    /// pointer near the list's top edge or above it, down near its bottom
    /// edge or below it, the further in the faster.
    function _moveScrollStep() {
        var p = _movePointer
        if (p < _moveEdge)
            return -Math.ceil(_moveSpeed * Math.min(1, (_moveEdge - p) / _moveEdge))
        if (p > list.height - _moveEdge)
            return Math.ceil(_moveSpeed * Math.min(1, (p - list.height + _moveEdge) / _moveEdge))
        return 0
    }

    Timer {
        interval: 16
        repeat: true
        running: !!sidebar._moveRow && !sidebar._moveOut && sidebar._moveScrollStep() !== 0
        onTriggered: {
            var least = list.originY - list.topMargin
            var most = Math.max(least, list.originY + list.contentHeight + list.bottomMargin - list.height)
            var y = Math.max(least, Math.min(most, list.contentY + sidebar._moveScrollStep()))
            if (y === list.contentY) return
            list.contentY = y
            sidebar._moveTo = sidebar._moveTarget()
        }
    }

    // While a tab is moved the sidebar has the keyboard, for Escape.
    Item {
        id: moveKeys
        Keys.onEscapePressed: sidebar._endMove(false)
    }

    // A tab added, closed or moved meanwhile: the move is called off, the
    // indexes it has no longer the tabs'.
    Connections {
        target: sidebar._moveRow && sidebar.tabs ? sidebar.tabs.tabsModel : null
        function onRowsInserted() { sidebar._endMove(false) }
        function onRowsRemoved() { sidebar._endMove(false) }
        function onRowsMoved() { sidebar._endMove(false) }
        function onModelReset() { sidebar._endMove(false) }
    }

    // A tab's root pane exists, or is gone: each row reads its own again.
    signal rootsChanged()
    Connections {
        target: sidebar.panes
        function onItemAdded() { sidebar.rootsChanged() }
        function onItemRemoved() { sidebar.rootsChanged() }
    }

    // A card's colours: a terminal profile's background and text colours, and
    // mixes of the two, so they follow the profile. The title is in the
    // profile's text colour, as the terminal has it, and the lines under it
    // are dimmer, mixed toward the background. A colour moves only where it
    // would stand under minContrast against the selected card, of the cards
    // at rest the nearest to the text colour: the lines toward the text
    // colour, the title toward white or black.
    // With Settings > Sidebar > Use Profile Colors off, every card takes the
    // colours picked there instead, as they are: the card's for the
    // background, the title's for the text colour (the hover, pressed and
    // selected cards are mixed from the two as from a profile's), the
    // borders', and the secondary text's for the lines under the title. The
    // badge still keeps its digits readable. The selected card's, a pane's
    // card's and a split tab's group's (its fill and its edge, on the tab
    // shown and on another) are mixed or taken from those until one is
    // picked for them too; with profile colours, always.
    component CardTheme: QtObject {
        property QtObject profile: null

        // Settings > Sidebar > Use Profile Colors, off. A colour picked there
        // that is empty is drawn as it starts. Settings > Sidebar sets it,
        // to show the colours picked there whatever the setting.
        property bool picked: !appSettings.sidebarUseProfileColors
        readonly property var _defaults: appSettings.defaultSidebarColors
        readonly property color bg: picked ? (appSettings.sidebarCardColor || _defaults.sidebarCardColor)
                                  : profile ? profile.backgroundColor : "#000000"
        readonly property color fg: picked ? (appSettings.sidebarCardTitleColor || _defaults.sidebarCardTitleColor)
                                  : profile ? profile.fontColor : "#ffffff"
        // A colour picked for what is otherwise mixed or taken from the
        // others: empty while none is.
        function _own(key) { return picked ? appSettings[key] : "" }
        readonly property color cardColor: bg
        readonly property color hoverColor: Utils.mix(bg, fg, appSettings.sidebarSelectionStrength / 2)
        readonly property color selectedColor: _own("sidebarCardSelectedColor")
                                               || Utils.mix(bg, fg, appSettings.sidebarSelectionStrength)
        // A split tab's card holding its panes' cards (Card.grouped), and
        // those cards: the text colour over the card's own, a quarter of
        // Selection Strength stronger at each step, so that each stands apart
        // from the one before. The tab's card at rest (groupColor, the card's
        // own until one is picked), under the pointer; a pane's card at rest,
        // under the pointer; the focused pane's, selected (selectedColor).
        // A picked one is a step from its own.
        readonly property real _groupStep: appSettings.sidebarSelectionStrength / 4
        readonly property color groupColor: _own("sidebarGroupColor") || bg
        readonly property color groupHoverColor: Utils.mix(groupColor, fg, _groupStep)
        // The tab shown's.
        readonly property color groupSelectedColor: _own("sidebarGroupSelectedColor") || bg
        readonly property color groupSelectedHoverColor: Utils.mix(groupSelectedColor, fg, _groupStep)
        readonly property string _ownPane: _own("sidebarPaneCardColor")
        readonly property color paneColor: _ownPane || Utils.mix(bg, fg, 2 * _groupStep)
        readonly property color paneHoverColor: _ownPane ? Utils.mix(paneColor, fg, _groupStep)
                                                         : Utils.mix(bg, fg, 3 * _groupStep)
        // A pressed card is its colour this much nearer the text colour.
        readonly property real pressStrength: 0.05
        readonly property color edgeColor: picked ? (appSettings.sidebarCardBorderColor || _defaults.sidebarCardBorderColor)
                                         : Utils.mix(bg, fg, 0.25)
        // A split tab's group's edge, on another tab and on the tab shown:
        // the cards' until one is picked.
        readonly property color groupEdgeColor: _own("sidebarGroupBorderColor") || edgeColor
        // Settings > Sidebar > Selected Group Border, Profile Color: the tab
        // shown's in its profile's text colour, as Use Profile Colors draws
        // the selected border, whichever colours the cards are in. A tab's
        // card is in the profile the tab follows, its focused pane's.
        readonly property color _profileFg: profile ? profile.fontColor : fg
        readonly property color profileEdgeColor: readable(_profileFg, groupSelectedColor, minContrast)
        readonly property color groupSelectedEdgeColor: appSettings.sidebarGroupSelectedBorderProfile ? profileEdgeColor
            : _own("sidebarGroupSelectedBorderColor") || selectedEdgeColor
        // Settings > Sidebar > Selected Border Width: the selected card's
        // edge and the tab shown's group's, 1 to 4 px, drawn inside them as
        // any edge is.
        readonly property int selectedEdgeWidth: Math.max(1, Math.min(4, Math.round(appSettings.sidebarSelectedBorderWidth)))
        readonly property color tooltipColor: Utils.mix(bg, fg, 0.12)
        readonly property color titleColor: picked ? fg : readable(fg, selectedColor, minContrast)
        // The note, a split tab's pane count and its mark; the folder or
        // user@host a little brighter.
        readonly property color _pickedText: appSettings.sidebarCardTextColor || _defaults.sidebarCardTextColor
        readonly property color summaryColor: picked ? _pickedText : shade(0.65, selectedColor)
        readonly property color placeColor: picked ? _pickedText : shade(0.75, selectedColor)
        // The selected card's edge, the links and the badge: the title's.
        readonly property color selectedEdgeColor: picked ? (appSettings.sidebarCardSelectedBorderColor
                                                             || _defaults.sidebarCardSelectedBorderColor)
                                                 : titleColor
        readonly property color linkColor: titleColor
        readonly property color badgeColor: titleColor
        // WCAG's for small text: the badge's digits are 10 px, 9 on a
        // pane's card.
        readonly property color badgeTextColor: readable(bg, badgeColor, 4.5)
        // Light glyphs on a dark card, dark ones on a light card: the
        // luminance as far in contrast from white as from black.
        readonly property bool isDark: Utils.luminance(bg) < 0.179

        // Under it text is hard to read: WCAG's for large text and for the
        // parts of a control.
        readonly property real minContrast: 3

        // `c`, or `c` moved in tenths until it stands `least` against `on`:
        // toward `toward` when given, else toward white when it is the
        // lighter of the two, toward black when it is the darker, so that
        // light text on dark stays so. Where not even the colour it moves
        // toward does, that colour.
        function readable(c, on, least, toward) {
            if (Utils.contrast(c, on) >= least) return c
            if (toward === undefined)
                toward = Utils.luminance(c) >= Utils.luminance(on) ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0, 0, 0, 1)
            for (var i = 1; i < 10; i++) {
                var m = Utils.mix(c, toward, i / 10)
                if (Utils.contrast(m, on) >= least) return m
            }
            return toward
        }

        // The text of a card not selected (Card._ink): `c` over `on`, the
        // card's colour, at Settings > Sidebar > Unselected Text Opacity, or
        // nearer `c` in steps of 0.05 as far as it takes to stand 4.5:1 on
        // it (WCAG's for small text), or minContrast where `c` itself stands
        // less than that; `c` where not even `c` does. dimAmount is how much
        // of `c` that is, 1 for all of it; a card's icon shows as much as
        // its title does.
        function dimAmount(c, on) {
            var least = Utils.contrast(c, on) >= 4.5 ? 4.5 : minContrast
            for (var a = appSettings.sidebarUnselectedTextOpacity; a < 0.999; a += 0.05)
                if (Utils.contrast(Utils.mix(on, c, a), on) >= least) return a
            return 1
        }
        function dimmed(c, on) {
            var a = dimAmount(c, on)
            return a >= 1 ? c : Utils.mix(on, c, a)
        }

        // The dimmest mix of the background and text colours, from `alpha` of
        // the text colour up, that stands minContrast against `on`; at most
        // the title's colour.
        function shade(alpha, on) {
            for (var a = alpha; a < 0.999; a += 0.05) {
                var c = Utils.mix(bg, fg, a)
                if (Utils.contrast(c, on) >= minContrast) return c
            }
            return readable(fg, on, minContrast)
        }

        // Selected text's background: the system's selection colour, mixed
        // in tenths toward the card's background until `text` on it stands
        // minContrast; light on a light card, dark on a dark one.
        function selectionColor(system, text) {
            for (var i = 0; i < 9; i++) {
                var c = Utils.mix(system, bg, i / 10)
                if (Utils.contrast(text, c) >= minContrast) return c
            }
            return Utils.mix(system, bg, 0.9)
        }

        // An icon's outline on the card: `c`, or where it would hardly stand
        // apart from the card's colour (under 1.5 to 1), mixed in tenths
        // toward white on a dark card, black on a light one, until it does.
        function iconFrame(c) {
            return readable(c, cardColor, 1.5, isDark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0, 0, 0, 1))
        }
    }

    // The AI tool's marker's tooltip, as the tab strip has it, in a card's
    // colours: it says what the card does not. The card's text has none: the
    // current card shows all of it.
    component HandoverToolTip: ToolTip {
        id: tip
        property QtObject theme: null
        delay: 500
        width: Math.min(implicitWidth, 360)
        contentItem: Text {
            textFormat: Text.PlainText
            text: tip.text
            wrapMode: Text.Wrap
            color: tip.theme ? tip.theme.titleColor : "#333333"
        }
        background: Rectangle {
            color: tip.theme ? tip.theme.tooltipColor : "#F5F5F5"
            border.color: tip.theme ? tip.theme.edgeColor : "#CCCCCC"
            radius: 4
        }
    }

    // A count on a card: a circle, or a pill for two digits or more.
    component CountBadge: Rectangle {
        id: badge
        property int count: 0
        property QtObject theme: null
        property int size: 16
        implicitHeight: size
        implicitWidth: Math.max(size, countText.implicitWidth + size / 2)
        radius: size / 2
        color: theme ? theme.badgeColor : "#E5484D"
        Text {
            id: countText
            anchors.centerIn: parent
            text: badge.count > 99 ? "99+" : String(badge.count)
            color: badge.theme ? badge.theme.badgeTextColor : "white"
            font.pixelSize: Math.round(badge.size * 0.625)
            font.weight: Font.DemiBold
        }
    }

    // A card's icon: a small terminal window in `profile`'s colours, its body
    // in the background colour, its outline in the frame's (made to stand
    // apart from the card, theme.iconFrame) or, for a profile with no frame,
    // in the body's own, and on it, in the text colour, `glyph`
    // (sidebar.promptGlyph, splitGlyph): a prompt, or the dividers of a split
    // tab. On a pane's card `region` (paneRegion) is that pane's part of its
    // tab, tinted. A soft shadow in the outline's colour lifts it off the
    // card, even where its body is the card's own colour.
    //
    // In the proportions of the system's terminal window symbol (measured at
    // 100 pt, medium weight: a body 117 by 90, its lines 9.5 thick, its
    // corners 13.5 round), drawn rather than stacked from symbols, so that it
    // is one item that scales; sized against the card's 13 px title as it
    // would be against a 16 pt one (sizeScale).
    component CardIcon: Item {
        id: icon
        property QtObject profile: null
        property QtObject theme: null
        property real size: 42
        property var glyph: null
        property var region: null

        readonly property real sizeScale: 13 / 16
        // One unit of the symbol's 117 across, and of its 90 down.
        readonly property real _ux: width / 117
        readonly property real _uy: height / 90
        readonly property real line: Math.round(9.5 * _ux * 2) / 2
        readonly property real cornerRadius: Math.round(13.5 * _ux * 2) / 2

        readonly property color fill: profile ? profile.backgroundColor : "black"
        readonly property color ink: profile ? profile.fontColor : "white"
        // The outline's colour: the frame's as it is drawn, made to stand
        // apart from the card; with no frame, the body's own, as it is, so
        // that a dark body is not ringed in a light line (the frame colour
        // remote clients get in the session's META,
        // PreprocessedTerminal.metaFrameColor, is the body's then too).
        readonly property bool framed: !!profile && profile.frameSize > 0
        readonly property color frame: !framed ? fill
                                     : theme ? theme.iconFrame(profile.frameTint) : profile.frameTint

        implicitWidth: Math.round(size)
        implicitHeight: Math.round(size * 90 / 117)
        Accessible.ignored: true

        // A browser's: the system's globe, in the card's title colour, as
        // high as the window drawn for a terminal and centred where it is. A
        // simulator pane's: a handheld device, drawn the same way; a file
        // pane's, a page of text.
        readonly property bool _globe: !!glyph && (glyph.kind === "globe" || glyph.kind === "file")
        readonly property bool _device: !!glyph && glyph.kind === "device"
        readonly property bool _file: !!glyph && glyph.kind === "file"
        Image {
            objectName: icon._device ? "device" : icon._file ? "file" : "globe"
            visible: icon._globe || icon._device
            anchors.centerIn: parent
            width: icon.height
            height: icon.height
            readonly property color _colour: icon.theme ? icon.theme.titleColor : "white"
            source: visible ? "image://sfsymbol/" + (icon._device ? "ipodtouch" : icon._file ? "doc.text" : "globe") + "?size="
                              + Math.round(icon.height) + "&mono=1&color=" + String(_colour).substring(1) : ""
            sourceSize: Qt.size(2 * Math.round(icon.height), 2 * Math.round(icon.height))
            fillMode: Image.PreserveAspectFit
        }

        // The shadows' soft edges, as wide as a Gaussian falloff of deviation
        // `softness`: RectangularShadow's blur spreads less than one of the
        // same number; measured against such a falloff, a blur of 2.4 times
        // it with a spread of 0.2 times it matches (at 2.5 and 5).
        function shadowBlur(softness) { return 2.4 * softness * sizeScale }
        function shadowSpread(softness) { return 0.2 * softness * sizeScale }

        // A terminal's: its window. None over the globe or the device: it
        // is drawn after them, and its body would hide them.
        Item {
            anchors.fill: parent
            visible: !icon._globe && !icon._device

            RectangularShadow {
                anchors.fill: parent
                radius: icon.cornerRadius
                offset.y: icon.sizeScale
                blur: icon.shadowBlur(2.5)
                spread: icon.shadowSpread(2.5)
                color: Qt.rgba(icon.frame.r, icon.frame.g, icon.frame.b, 0.6)
            }
            // A fine dark edge.
            RectangularShadow {
                anchors.fill: parent
                radius: icon.cornerRadius
                blur: icon.shadowBlur(0.3)
                spread: icon.shadowSpread(0.3)
                color: Qt.rgba(0, 0, 0, 0.4)
            }

            // The body, under the outline.
            Rectangle {
                anchors.fill: parent
                anchors.margins: icon.line / 2
                radius: Math.max(0, icon.cornerRadius - icon.line / 2)
                color: icon.fill
            }

            // The pane's part, in the text colour at 40 %; at the body's edge the
            // outline covers it, as far as the body's own round corners.
            Rectangle {
                visible: !!icon.region
                readonly property real _m: icon.line / 2
                x: icon.region ? Math.max(_m, icon.region.x0 * icon.width) : 0
                y: icon.region ? Math.max(_m, icon.region.y0 * icon.height) : 0
                width: icon.region ? Math.min(icon.width - _m, icon.region.x1 * icon.width) - x : 0
                height: icon.region ? Math.min(icon.height - _m, icon.region.y1 * icon.height) - y : 0
                color: Qt.rgba(icon.ink.r, icon.ink.g, icon.ink.b, 0.4)
            }

            // The dividers, across the middle, under the outline at their ends.
            // Split again in one half only: that half's.
            Rectangle {
                readonly property string k: icon.glyph ? icon.glyph.kind : ""
                visible: k === "columns" || k === "grid" || k === "splitColumns" || k === "splitRows"
                x: (icon.width - width) / 2
                width: icon.line
                y: k === "splitRows" && icon.glyph.half === "bottom" ? icon.height / 2 : 0
                height: k === "splitRows" ? icon.height / 2 : icon.height
                color: icon.ink
            }
            Rectangle {
                readonly property string k: icon.glyph ? icon.glyph.kind : ""
                visible: k === "rows" || k === "grid" || k === "splitRows" || k === "splitColumns"
                y: (icon.height - height) / 2
                height: Math.round(10 * icon._uy * 2) / 2
                x: k === "splitColumns" && icon.glyph.half === "right" ? icon.width / 2 : 0
                width: k === "splitColumns" ? icon.width / 2 : icon.width
                color: icon.ink
            }

            // The prompt: a chevron and a cursor, where the symbol has them.
            Shape {
                visible: !!icon.glyph && icon.glyph.kind === "prompt"
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: icon.ink
                    strokeWidth: 7.2 * icon._ux
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    startX: 23.6 * icon._ux; startY: 21.6 * icon._uy
                    PathLine { x: 37.4 * icon._ux; y: 31 * icon._uy }
                    PathLine { x: 23.6 * icon._ux; y: 40.4 * icon._uy }
                }
            }
            Rectangle {
                visible: !!icon.glyph && icon.glyph.kind === "prompt"
                x: 43 * icon._ux
                y: 40 * icon._uy
                width: 25 * icon._ux
                height: 7 * icon._uy
                radius: 1.5 * icon._ux
                color: icon.ink
            }

            // The outline, over all of it.
            Rectangle {
                anchors.fill: parent
                radius: icon.cornerRadius
                color: "transparent"
                border.width: icon.line
                border.color: icon.frame
            }
        }
    }

    // A tab's card, or a pane's, in `theme`'s colours: the icon, the badge,
    // the title and the AI tool's marker, the note, the place, and for a
    // split tab how many panes it has. It reports the left button as a
    // MouseArea does, and the right button on its own: a second right click
    // soon after the first is not a double click, and opens the menu again.
    // Where it is made, a click selects its tab or its pane (leftClicked); a
    // double click lists a split tab's panes, or asks for the note, the
    // tab's or the pane's (sidebar._doubleClicked), as its note button does
    // (noteActionText): the tab is selected, or the pane focused, as a click
    // does, and then the note opened (noteAsked); and a right click opens
    // the tab's menu.
    //
    // Its title, note, branch, place and pane count can be selected: a press
    // on one that drags further than a drag starts selects in it, and is no
    // click (its release cancels, as leftCanceled). A line cut short is
    // selected whole, its whole text copied. One line at a time. On a tab's
    // card (moveItem) such a drag from anywhere else, or from anywhere once
    // the button has been held still a moment (moveHold), moves the tab
    // instead, and is no click either.
    component Card: Rectangle {
        id: card

        // All the card has (the current tab's card, the focused pane's), its
        // title whole, or its title on one line, cut short, and one line: the
        // note's first, else the place, else the pane count. From one to the
        // other its height eases and the cards under it move with it; it
        // keeps all its lines, clipped, until it has folded, so the ones it
        // keeps stay where they are.
        property bool full: true
        property real _fullness: full ? 1 : 0
        Behavior on _fullness { NumberAnimation { duration: Utils.sidebarMotionDuration; easing.type: Easing.OutCubic } }
        readonly property bool _showAll: full || _fullness > 0
        // A browser pane's card, or a simulator pane's, or a tab's whose
        // only pane is one (sidebar.cardTextOf): its title and its place
        // beside the icon, the place under the title (titleSlot), both
        // whole folded too, on as many lines as they take, at word
        // boundaries, and within a word too long for a line, such as an
        // address. Folded, under them it has only the note's first line.
        property bool whole: false
        // The title whole, on as many lines as it takes. Its row stays as
        // high as with one line, the icon and all in it where they were;
        // the lines past it hang below it, and the lines under the title
        // move down as far, in whole pixels, as the layout has them.
        readonly property bool _titleWrapped: _showAll || whole
        readonly property real _titleOverhang: _titleWrapped && !whole
            ? Math.max(0, Math.ceil(titleText.implicitHeight) - Math.ceil(titleRow.implicitHeight)) : 0
        readonly property string _compactLine: note.trim() !== "" ? "note"
                                             : place !== "" && !whole ? "place"
                                             : paneCount !== "" ? "panes" : ""
        // Above its lines, and below them.
        readonly property real _padding: 8
        // Its height folded: the title's row and that one line, each in
        // whole pixels, as the layout has them.
        readonly property real _compactHeight: Math.ceil(titleRow.implicitHeight) + 2 * _padding
            + (_compactLine === "" ? 0 : body.spacing + Math.ceil(
                   _compactLine === "note" ? noteLine.implicitHeight
                   : _compactLine === "place" ? placeOneLine.implicitHeight : paneCountLine.implicitHeight))

        property QtObject theme: null
        property bool selected: false
        // The tab it is a card of: its row and its id. On a pane's card,
        // `pane`, and the pane, `leaf`: null once the pane is gone.
        property int tabIndex: -1
        property string tabUuid: ""
        property bool pane: false
        property Item leaf: null
        // Its row has read its panes (row._settled): from then on it is kept
        // in view while it grows to show all it has, and once it has
        // (showCurrentTimer).
        property bool settled: false
        property int count: 0
        property int badgeSize: 16
        property string title: ""
        // [{ session, ownerTitle }]: the AI tool's marker shows, and its
        // tooltip says who has it.
        property var handedOver: []
        property string note: ""
        property string place: ""
        // The local folder the place shows (sidebar.folderOf): a link to it.
        property string folder: ""
        // The git branch, before the place, and where its repository is
        // hosted (sidebar.branchHostOf), for the icon before it.
        property string branch: ""
        property string branchHost: ""
        // The url of that repository's remote (sidebar.repoUrlOf), on a
        // line of its own under the place while the card shows all it has.
        property string repoUrl: ""
        // The branch's page on its host (sidebar.branchPageUrl): empty when
        // not known, and the branch is then not a link.
        readonly property string branchPage: sidebar.branchPageUrl(repoUrl, branchHost, branch)
        // A tab card's tab, whose pane a web link opens beside (openCardLink);
        // a pane's card opens it beside `leaf`.
        property Item linkRoot: null
        // The note's links (sidebar.noteLinks), and the one under the pointer.
        readonly property var _noteLinks: sidebar.noteLinks(note)
        property int _hoveredNoteLink: -1
        property string paneCount: ""
        property bool disclosureShown: false
        property bool disclosureOpen: false
        // A click on the chevron: the only click that folds the panes.
        signal disclosureClicked()
        // The note button's tooltip and name, Tab Note… or Pane Note…; ""
        // for none. Shown on every card that has one, with a note or
        // without, at the top of the column kept at the end of the title's
        // row (_trailingWidth), so the title never runs under it.
        property string noteActionText: ""
        readonly property bool _noteButton: noteActionText !== ""
        // A tab's card: its row, which a drag on the card moves up or down
        // the list, with the panes' cards listed under it, to move the tab
        // (sidebar._startMove). Null on a pane's card, which does not move.
        property Item moveItem: null
        // A window's only tab can go to another window.
        readonly property bool _movable: !!moveItem && (list.count > 1 || appRoot.windows.length > 1)
        readonly property bool _moving: !!moveItem && sidebar._moveRow === moveItem
        // Under the pointer, while no tab is moving: the cards a moved one
        // passes over do not light up.
        readonly property bool _hovered: cardHover.hovered && !sidebar._moveRow
        // Moving, or held still long enough to move from its text: the hand
        // closes.
        readonly property bool _grabbed: _moving || cardMouse.held
        // The column at the card's right end, kept for the note button at
        // the top and a split tab's chevron at the middle. With a chevron it
        // runs the card's whole height (body's right margin), so no line of
        // the card runs under it; with only the note button, the title's
        // row keeps it.
        readonly property int _trailingWidth: 12
        // From the card's right edge to its content, and to that column.
        readonly property int _edge: 10
        // Its icon (CardIcon), in the profile the card is in (theme.profile):
        // what it shows and its width. With Settings > Sidebar > Show Session
        // Icons off there is none, and its row is as it was without.
        property var iconGlyph: null
        property var iconRegion: null
        property real iconSize: 42
        readonly property bool _iconShown: appSettings.sidebarShowSessionIcons
        // A split tab's card with its panes' cards listed in it (the row's
        // groupFill and groupEdge): the row draws its fill under them all
        // and its edge round them all, in the colours this card has, so the
        // card draws no edge of its own and lifts with them, not by itself.
        // Selected, the edge alone marks it: the selected fill is left to
        // the focused pane's card, in it.
        property bool grouped: false
        readonly property int edgeWidth: selected && theme ? theme.selectedEdgeWidth : 1
        readonly property color edgeColour: !theme ? "transparent"
            : grouped ? (selected ? theme.groupSelectedEdgeColor : theme.groupEdgeColor)
            : selected ? theme.selectedEdgeColor : theme.edgeColor

        signal leftClicked()
        signal leftDoubleClicked()
        signal leftReleased()
        signal leftCanceled()
        signal rightClicked()
        // Either button down on the card.
        signal buttonPressed()
        // Text selected, once the button is up; and no longer, whatever
        // took it away (clearSelection(), the card going).
        signal selectionMade()
        signal selectionGone()

        // Set by a double click, carried out when its button is up, as the
        // tab strip opens a note: the note's window is modal, and opened on
        // the press it would take the release. The card's own click, for a
        // double click whose first click was not on a card: a split tab's
        // card is the one with the chevron.
        property var _doubleClick: null
        onLeftDoubleClicked: _doubleClick = sidebar._doubleClicked(
                                 { card: card, tabUuid: tabUuid, split: disclosureShown })
        onLeftReleased: _endDoubleClick(true)
        onLeftCanceled: _endDoubleClick(false)
        function _endDoubleClick(openNote) {
            var c = _doubleClick
            _doubleClick = null
            sidebar._finishDoubleClick(c, openNote)
        }
        // Its note asked for: by its note button, VoiceOver's press on that,
        // or a double click. Where it is made, its tab is selected, or its
        // pane focused, as a click on it does, though a split tab's panes
        // are neither listed nor folded; and once the tab is selected, the
        // note is opened (noteOpener).
        signal noteAsked()
        /// What opens the card's note, for the selection to run once it is
        /// made: the note, once the event that ran it is over, as the menus'
        /// Tab Note… waits for it, the editor being modal. What it is the
        /// note of is read now: the card may be gone by then.
        function noteOpener() {
            var s = sidebar, c = { tabUuid: tabUuid, pane: pane, leaf: leaf }
            return function() { Qt.callLater(function() { s._openNoteOf(c) }) }
        }
        onButtonPressed: sidebar._dropSelection()
        onSelectionMade: sidebar._selectionMade(card)
        onSelectionGone: sidebar._selectionGone(card)
        on_FullnessChanged: if (full && settled) showCurrentTimer.restart()

        // ---- Selected text ----
        // The line it is in, whether it is all of it (the line was cut
        // short), the line's text then, and where the drag started in it.
        property Text _selField: null
        property bool _selWhole: false
        property string _selText: ""
        property int _selAnchor: 0
        readonly property bool hasSelection: !!_selField
            && (_selWhole || selTwin.selectionStart !== selTwin.selectionEnd)
        // The line's text changed, or it came to fit, or no longer does.
        // Cleared a turn later: clearing it in here would change what the
        // binding reads while it is notifying (a binding loop).
        readonly property bool _selStale: !!_selField
            && (_selField.truncated !== _selWhole || _rawText(_selField) !== _selText)
        on_SelStaleChanged: if (_selStale) Qt.callLater(_clearIfStale)
        function _clearIfStale() { if (_selStale) clearSelection() }
        onFullChanged: clearSelection()
        Component.onDestruction: if (_selField) selectionGone()

        function _rawText(f) {
            return f === titleText ? title : f === summary ? note : f === placeLine || f === wholePlace ? place
                 : f === branchText ? branch : f === repoLine ? repoUrl : paneCount
        }

        // The note as the summary shows it: StyledText makes each run of
        // white space one space, drops it at the start of a line, and drops
        // an empty last line.
        function _shownNote(s) {
            var space = new RegExp("[\\t\\v\\f \\x85\\xa0\\u1680\\u2000-\\u200a\\u2028\\u2029\\u202f\\u205f\\u3000]+", "g")
            return s.replace(/\r/g, "").split("\n")
                    .map(function(l) { return l.replace(space, " ").replace(/^ /, "") })
                    .join("\n").replace(/\n$/, "")
        }

        // The line under (x, y), in the card's coordinates, if any.
        function _fieldAt(x, y) {
            var fields = [titleText, wholePlace, summary, branchText, placeLine, repoLine, paneCountLine]
            for (var i = 0; i < fields.length; i++) {
                var f = fields[i]
                if (!f.visible) continue
                var p = f.mapFromItem(card, x, y)
                if (p.x >= 0 && p.y >= 0 && p.x < f.width && p.y < f.height) return f
            }
            return null
        }

        // The place in the selected line's text at (x, y): its start above
        // the text, its end below it.
        function _twinPos(x, y) {
            var p = selTwin.mapFromItem(card, x, y)
            if (p.y < 0) return 0
            if (p.y >= selTwin.contentHeight) return selTwin.length
            return selTwin.positionAt(p.x, p.y)
        }

        function _startSelection(f, x, y) {
            _selWhole = f.truncated
            _selText = _rawText(f)
            _selField = f
            if (_selWhole) selTwin.selectAll()
            else _selAnchor = _twinPos(x, y)
        }

        function _extendSelection(x, y) {
            if (_selField && !_selWhole) selTwin.select(_selAnchor, _twinPos(x, y))
        }

        function _endDrag() {
            if (!_selField) return
            if (hasSelection) selectionMade()
            else clearSelection()
        }

        function clearSelection() {
            if (!_selField) return
            _selField = null
            selTwin.deselect()
            selectionGone()
        }

        function copySelection() {
            if (hasSelection) selTwin.copy()
        }

        implicitHeight: _showAll ? _compactHeight + (body.implicitHeight + 2 * _padding - _compactHeight) * _fullness
                                 : body.implicitHeight + 2 * _padding
        clip: _fullness > 0 && _fullness < 1
        radius: 8
        // Its colour away from the pointer. In a split tab's card (pane,
        // Card.grouped), a step apart from it and from each other
        // (CardTheme.paneColor).
        readonly property color _restColour: !theme ? "transparent"
            : grouped ? (selected ? theme.groupSelectedColor : theme.groupColor)
            : selected ? theme.selectedColor
            : pane ? theme.paneColor : theme.cardColor
        color: {
            if (!theme) return "transparent"
            var base = !_hovered ? _restColour
                     : grouped ? (selected ? theme.groupSelectedHoverColor : theme.groupHoverColor)
                     : selected ? theme.selectedColor
                     : pane ? theme.paneHoverColor : theme.hoverColor
            return cardMouse.pressed && !cardMouse.dragged ? Utils.mix(base, theme.fg, theme.pressStrength) : base
        }
        // Its text, `c`: dimmed on a card neither selected nor under the
        // pointer (CardTheme.dimmed), on its colour away from the pointer.
        // The tab shown's card is selected, grouped too; of a split tab's
        // panes, the focused one's on the tab shown.
        readonly property bool _dimmed: !selected && !_hovered
        function _ink(c) { return _dimmed && theme ? theme.dimmed(c, _restColour) : c }
        border.width: grouped ? 0 : edgeWidth
        // Lifted while it can be moved: once held still (moveHold), so a
        // drag from its text will move it, and while it moves.
        scale: _grabbed && !grouped ? 1.03 : 1
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        border.color: edgeColour
        Behavior on color { ColorAnimation { duration: 80 } }

        HoverHandler { id: cardHover }

        // Under the content: a click on a link in the note is the link's,
        // and one on the note button the button's. A press on a line that
        // then drags selects text in it; on a tab's card, one anywhere else
        // that drags, or one held still first, moves the tab. Either way the
        // list does not take the drag to scroll.
        MouseArea {
            id: cardMouse
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            cursorShape: card._grabbed ? Qt.ClosedHandCursor : Qt.ArrowCursor
            property point _pressAt
            property Text _pressField: null
            property bool _canMove: false
            // Past a drag's start: text selected, or the tab moving. No click.
            property bool dragged: false
            // Held still on a tab's card (moveHold): a drag from its text
            // moves the tab too.
            property bool held: false
            onPressed: function(mouse) {
                card.buttonPressed()
                _pressAt = Qt.point(mouse.x, mouse.y)
                _pressField = card._fieldAt(mouse.x, mouse.y)
                _canMove = card._movable
                dragged = false
                held = false
                preventStealing = _pressField !== null || _canMove
                if (_canMove) moveHold.restart()
            }
            onPositionChanged: function(mouse) {
                if (!dragged) {
                    if (!_pressField && !_canMove) return
                    if (Math.max(Math.abs(mouse.x - _pressAt.x), Math.abs(mouse.y - _pressAt.y))
                            < Qt.styleHints.startDragDistance)
                        return
                    moveHold.stop()
                    dragged = true
                    // Taken where the pointer is now: the card does not jump
                    // to it.
                    var moving = _canMove && (held || !_pressField)
                        && sidebar._startMove(card.moveItem, card.mapToItem(card.moveItem, mouse.x, mouse.y).y,
                                              card.mapToItem(list, mouse.x, mouse.y).y)
                    if (!moving && _pressField) card._startSelection(_pressField, _pressAt.x, _pressAt.y)
                }
                if (card._moving) sidebar._dragMove(card.mapToItem(list, mouse.x, mouse.y).y,
                                                    card.mapToGlobal(mouse.x, mouse.y))
                else card._extendSelection(mouse.x, mouse.y)
            }
            onClicked: function(mouse) {
                if (dragged) return
                // With Cmd (sidebar.commandHeld), the branch and the
                // repository's url open the branch's page, and the folder
                // opens in Finder, or in a new tab with Option too.
                var link = fileIO.isCommandPressed()
                if (link && card.branchPage !== "" && (_pressField === branchText || _pressField === repoLine)) {
                    sidebar.openCardLink(card, card.branchPage)
                    return
                }
                if (link && card.folder !== "" && _pressField === placeLine) {
                    sidebar.openCardFolder(card.folder)
                    return
                }
                card.leftClicked()
            }
            onDoubleClicked: card.leftDoubleClicked()
            onReleased: {
                _stopHold()
                card._endDrag()
                if (card._moving) sidebar._endMove(true)
                if (dragged) card.leftCanceled()
                else card.leftReleased()
            }
            onCanceled: {
                _stopHold()
                card._endDrag()
                if (card._moving) sidebar._endMove(false)
                card.leftCanceled()
            }
            function _stopHold() {
                moveHold.stop()
                held = false
            }
        }
        Timer {
            id: moveHold
            interval: 250
            onTriggered: cardMouse.held = true
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onPressed: card.buttonPressed()
            onClicked: card.rightClicked()
        }

        // Under the selected line's text: a copy of it in plain text, laid
        // out as it is, its lines as far apart, drawn in no colour but the
        // selection's; for a line cut short, a box under all it shows.
        Item {
            id: selLayer
            parent: card._selField ? card._selField : card
            anchors.fill: parent
            z: -1
            visible: !!card._selField
            readonly property color colour: card.theme && card._selField
                ? card.theme.selectionColor(card.palette.highlight, card._selField.color) : "transparent"

            TextEdit {
                id: selTwin
                width: parent.width
                enabled: false
                visible: !card._selWhole
                readOnly: true
                persistentSelection: true
                textFormat: TextEdit.PlainText
                text: !card._selField ? ""
                      : card._selField === summary && !card._selWhole ? card._shownNote(card._selText)
                      : card._selText
                font: card._selField ? card._selField.font : titleText.font
                // The note, the full card's title, a whole card's place and
                // the repository's url wrap, the url anywhere.
                wrapMode: !card._selField ? TextEdit.NoWrap
                        : card._selField.wrapMode === Text.Wrap ? TextEdit.Wrap
                        : card._selField.wrapMode === Text.WrapAnywhere ? TextEdit.WrapAnywhere
                        : TextEdit.NoWrap
                color: "transparent"
                selectedTextColor: "transparent"
                selectionColor: selLayer.colour
                transform: Scale {
                    yScale: card._selField && card._selField.lineHeightMode === Text.ProportionalHeight
                            ? card._selField.lineHeight : 1
                }
            }
            Rectangle {
                visible: card._selWhole
                width: card._selField ? Math.min(parent.width, card._selField.contentWidth) : 0
                height: card._selField ? Math.min(parent.height, card._selField.contentHeight) : 0
                color: selLayer.colour
            }
        }

        ColumnLayout {
            id: body
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 10
            anchors.rightMargin: card._edge
                + (card.disclosureShown ? card._trailingWidth + titleRow.spacing : 0)
            anchors.topMargin: card._padding
            spacing: 3

            RowLayout {
                id: titleRow
                Layout.fillWidth: true
                Layout.bottomMargin: card._titleOverhang
                spacing: 6

                // As far from the title as 12 from a 16 pt one.
                CardIcon {
                    visible: card._iconShown
                    profile: card.theme ? card.theme.profile : null
                    theme: card.theme
                    size: card.iconSize
                    glyph: card.iconGlyph
                    region: card.iconRegion
                    opacity: card._dimmed && card.theme ? card.theme.dimAmount(card.theme.titleColor, card._restColour) : 1
                    Layout.preferredWidth: implicitWidth
                    Layout.preferredHeight: implicitHeight
                    Layout.alignment: Qt.AlignVCenter
                    Layout.rightMargin: Math.round(12 * sizeScale) - titleRow.spacing
                }

                // No room is kept for it when there is nothing to count.
                CountBadge {
                    visible: card.count > 0
                    count: card.count
                    theme: card.theme
                    size: card.badgeSize
                    Layout.preferredHeight: implicitHeight
                    Layout.preferredWidth: implicitWidth
                    Layout.alignment: Qt.AlignVCenter
                }

                // The title, in the row as high as one line of it. A line is
                // centred in the row, as the layout centres the others; lines
                // taller than the row start at its top and hang below it
                // (card._titleOverhang). On a whole card, the title and the
                // place under it, as far in, all their lines in the row: the
                // row as high as they are, or as the icon, the two of them
                // centred in it, and the icon centred on them.
                Item {
                    id: titleSlot
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    implicitWidth: titleText.implicitWidth
                    readonly property real _wholeHeight: titleText.height
                        + (wholePlace.visible ? body.spacing + wholePlace.height : 0)
                    implicitHeight: card.whole ? _wholeHeight
                                  : card._titleWrapped ? titleLine.implicitHeight : titleText.implicitHeight

                    Text {
                        id: titleText
                        width: parent.width
                        height: Math.ceil(implicitHeight)
                        y: Math.max(0, Math.round((parent.height - (card.whole ? parent._wholeHeight : height)) / 2))
                        textFormat: Text.PlainText
                        text: card.title
                        // At word boundaries, and within a word too long
                        // for a line, such as a path.
                        wrapMode: card._titleWrapped ? Text.Wrap : Text.NoWrap
                        elide: card._titleWrapped ? Text.ElideNone : Text.ElideRight
                        maximumLineCount: card._titleWrapped ? undefined : 1
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: card.theme ? card._ink(card.theme.titleColor) : "white"
                    }
                    // A whole card's place: its page's host, its device's
                    // name or what the device shows, whole, as the title is.
                    Text {
                        id: wholePlace
                        objectName: "wholePlace"
                        visible: card.whole && card.place !== ""
                        y: titleText.y + titleText.height + body.spacing
                        width: parent.width
                        height: Math.ceil(implicitHeight)
                        textFormat: Text.PlainText
                        text: card.place
                        wrapMode: Text.Wrap
                        font.family: placeLine.font.family
                        font.pixelSize: placeLine.font.pixelSize
                        color: placeLine.color
                    }
                }

                // Handed over to an AI tool: the tab strip's marker.
                Image {
                    visible: card.handedOver.length > 0
                    source: visible ? "image://sfsymbol/sparkles?size=12&mono=1&dark="
                                      + (card.theme && card.theme.isDark ? "1" : "0") : ""
                    sourceSize: Qt.size(24, 24)
                    Layout.preferredWidth: 12
                    Layout.preferredHeight: 12
                    Layout.alignment: Qt.AlignVCenter
                    fillMode: Image.PreserveAspectFit
                    opacity: 0.7

                    HoverHandler { id: handoverHover }
                    HandoverToolTip {
                        visible: handoverHover.hovered && !sidebar._moveRow
                        text: sidebar.tabs.handoverTooltip(card.handedOver)
                        theme: card.theme
                    }
                }

                // The trailing column (card._trailingWidth) on a card with
                // only the note button: the title never runs into it.
                Item {
                    visible: !card.disclosureShown && card._noteButton
                    Layout.preferredWidth: card._trailingWidth
                    Layout.preferredHeight: card._trailingWidth
                }

                // The note button (card.noteActionText), in the
                // column at the end of the title's row, on its first
                // line, above the chevron. A press on it selects no text
                // and is no click on the card: a click asks for the
                // card's note (card.noteAsked).
                Item {
                    id: noteButton
                    objectName: "noteButton"
                    visible: card._noteButton
                    width: 12
                    height: 12
                    parent: card
                    x: card.width - card._edge - (card._trailingWidth + width) / 2
                    // At the top of the card's content, level with the
                    // top of its icon.
                    y: body.y

                    Accessible.role: Accessible.Button
                    Accessible.name: card.noteActionText
                    Accessible.onPressAction: card.noteAsked()

                    Image {
                        anchors.fill: parent
                        // Brighter under the pointer, as the title; on a
                        // dimmed card dimmed with its text, as the chevron
                        // is (card._ink), now that it shows there too.
                        readonly property color _colour: !card.theme ? "white"
                            : noteHover.hovered ? card.theme.titleColor : card._ink(card.theme.summaryColor)
                        source: visible ? "image://sfsymbol/note.text?size=12&mono=1&color="
                                          + String(_colour).substring(1) : ""
                        sourceSize: Qt.size(24, 24)
                        fillMode: Image.PreserveAspectFit
                    }
                    MouseArea {
                        id: noteMouse
                        anchors.fill: parent
                        anchors.margins: -3
                        enabled: card._noteButton
                        acceptedButtons: Qt.LeftButton
                        onPressed: card.buttonPressed()
                        onClicked: card.noteAsked()
                        // A double click opens it once.
                        onDoubleClicked: {}
                    }
                    HoverHandler {
                        id: noteHover
                        enabled: card._noteButton
                        margin: 3
                        cursorShape: Qt.PointingHandCursor
                    }
                    StyledToolTip {
                        visible: noteHover.hovered && !noteMouse.pressed
                        delay: 700
                        text: card.noteActionText
                        dark: card.theme ? card.theme.isDark : false
                    }
                }

                // A split tab's: points down while its panes are listed,
                // centred on the card's whole height, and, on a card too
                // short for both, below the note button. A symbol, not a
                // glyph: drawn centred in its square, it turns about its own
                // middle. A click on it lists or folds the panes
                // (card.disclosureClicked); a press on it selects no text and
                // is no click on the card.
                Image {
                    id: chevron
                    objectName: "chevron"
                    parent: card
                    visible: card.disclosureShown
                    width: 11
                    height: 11
                    x: card.width - card._edge - (card._trailingWidth + width) / 2
                    y: Math.max(Math.round((card.height - height) / 2),
                                card._noteButton ? noteButton.y + noteButton.height + 2 : 0)
                    Behavior on y { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    source: visible ? "image://sfsymbol/chevron.right?size=11&mono=1&color="
                                      + String(card.theme ? card._ink(card.theme.summaryColor) : "#ffffff").substring(1) : ""
                    sourceSize: Qt.size(22, 22)
                    fillMode: Image.PreserveAspectFit
                    rotation: card.disclosureOpen ? 90 : 0
                    Behavior on rotation { NumberAnimation { duration: 120 } }

                    Accessible.role: Accessible.Button
                    Accessible.name: card.disclosureOpen ? qsTr("Hide Panes") : qsTr("Show Panes")
                    Accessible.onPressAction: card.disclosureClicked()

                    MouseArea {
                        anchors.fill: parent
                        // Easier to hit than the symbol is large.
                        anchors.margins: -4
                        enabled: chevron.visible
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor
                        onPressed: card.buttonPressed()
                        onClicked: card.disclosureClicked()
                        // A double click turns it once.
                        onDoubleClicked: {}
                    }
                }
            }

            // The note. A Cmd-click on a link in it opens the link and
            // nothing else; any other click is the card's.
            Text {
                id: summary
                visible: card.note.trim() !== ""
                Layout.fillWidth: true
                textFormat: Text.StyledText
                // Only the link under the pointer underlined, with Cmd held:
                // StyledText underlines every link, so the others are only
                // coloured.
                text: sidebar.noteMarkup(card.note, card._noteLinks,
                                         sidebar.commandHeld ? card._hoveredNoteLink : -1, linkColor)
                wrapMode: Text.Wrap
                maximumLineCount: card._showAll ? 6 : 1
                elide: Text.ElideRight
                lineHeightMode: Text.ProportionalHeight
                lineHeight: 1.15
                font.pixelSize: 11
                color: card.theme ? card._ink(card.theme.summaryColor) : "white"
                linkColor: card.theme ? card._ink(card.theme.linkColor) : "white"

                // The same text, unseen, every link in it a link while Cmd is
                // held: it finds the link under the pointer, and takes a
                // click on it. Without Cmd it has none, and a click on a
                // link is the card's.
                Text {
                    id: summaryLinks
                    objectName: "noteLinks"
                    anchors.fill: parent
                    opacity: 0
                    textFormat: Text.StyledText
                    text: sidebar.commandHeld ? sidebar.noteMarkup(card.note, card._noteLinks, "index", "")
                                              : sidebar.noteMarkup(card.note, [], "index", "")
                    wrapMode: summary.wrapMode
                    maximumLineCount: summary.maximumLineCount
                    elide: summary.elide
                    lineHeightMode: summary.lineHeightMode
                    lineHeight: summary.lineHeight
                    font: summary.font
                    onHoveredLinkChanged: card._hoveredNoteLink = hoveredLink === "" ? -1 : parseInt(hoveredLink)
                    onLinkActivated: function(link) {
                        var l = card._noteLinks[parseInt(link)]
                        if (l) sidebar.openCardLink(card, l.href)
                    }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.NoButton
                        cursorShape: card._grabbed ? Qt.ClosedHandCursor
                                   : summaryLinks.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
                    }
                }
            }

            // The place, after the branch when there is one: "branch • folder",
            // the branch after an icon for where its repository is hosted.
            // Folded, on one line: short of room, the branch is cut short
            // first, down to 2/5 of the line less the bullet, and then the
            // place, in its middle. On a card showing all it has, the place
            // whole, wrapped anywhere (a path has few spaces), on lines of its
            // own under the branch when the two do not fit on one. A whole
            // card has its place beside its icon, under its title, instead.
            // The branch and the place are selected apart, each a line of its
            // own.
            Item {
                id: placeRow
                visible: card.place !== "" && !card.whole && (card._showAll || card._compactLine === "place")
                Layout.fillWidth: true
                implicitHeight: (_stacked ? branchText.implicitHeight : 0) + placeLine.implicitHeight
                readonly property bool _branchShown: card.branch !== ""
                // The branch on a line of its own, the place under it.
                readonly property bool _stacked: card._showAll && _branchShown
                    && branchIcon.width + _iconGap + branchText.implicitWidth + branchSep.implicitWidth
                       + placeOneLine.implicitWidth > width
                readonly property real _room: Math.max(0, width
                    - (_branchShown ? branchIcon.width + _iconGap + (_stacked ? 0 : branchSep.implicitWidth) : 0))
                readonly property real _iconGap: 4
                // Whole pixels when cut short, so that the place, then as
                // wide as it needs, is not cut short as well.
                readonly property real _branchWidth: !_branchShown ? 0
                    : _stacked ? Math.min(branchText.implicitWidth, Math.floor(_room))
                    : Math.min(branchText.implicitWidth,
                               Math.floor(Math.max(_room - placeOneLine.implicitWidth, _room * 0.4)))

                // In the place's colour, as high as its capitals, centred on
                // the first line.
                GitHostIcon {
                    id: branchIcon
                    host: card.branchHost
                    visible: placeRow._branchShown
                    width: Math.round(placeLine.font.pixelSize * 0.9)
                    y: Math.round((placeOneLine.implicitHeight - height) / 2)
                    color: placeLine.color
                }
                Text {
                    id: branchText
                    objectName: "branchText"
                    visible: placeRow._branchShown
                    x: branchIcon.width + placeRow._iconGap
                    width: placeRow._branchWidth
                    textFormat: Text.PlainText
                    text: card.branch
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    font.family: placeLine.font.family
                    font.pixelSize: placeLine.font.pixelSize
                    // A link to its page on its host: underlined under the
                    // pointer while Cmd is held, and a Cmd-click opens it
                    // (cardMouse).
                    font.underline: card.branchPage !== "" && branchHover.hovered && sidebar.commandHeld
                    color: placeLine.color
                    HoverHandler {
                        id: branchHover
                        enabled: card.branchPage !== ""
                        cursorShape: card._grabbed ? Qt.ClosedHandCursor
                                   : sidebar.commandHeld ? Qt.PointingHandCursor : Qt.ArrowCursor
                    }
                }
                Text {
                    id: branchSep
                    visible: placeRow._branchShown && !placeRow._stacked
                    x: branchText.x + branchText.width
                    textFormat: Text.PlainText
                    text: " \u2022 "
                    font: placeLine.font
                    color: placeLine.color
                }
                // The folder, or user@host.
                Text {
                    id: placeLine
                    objectName: "placeLine"
                    x: placeRow._branchShown && !placeRow._stacked ? branchSep.x + branchSep.implicitWidth : 0
                    y: placeRow._stacked ? branchText.implicitHeight : 0
                    width: placeRow.width - x
                    textFormat: Text.PlainText
                    text: card.place
                    wrapMode: card._showAll ? Text.WrapAnywhere : Text.NoWrap
                    elide: card._showAll ? Text.ElideNone : Text.ElideMiddle
                    maximumLineCount: card._showAll ? undefined : 1
                    font.family: "Menlo"
                    font.pixelSize: 11
                    // A link to the folder, as the branch is to its page.
                    font.underline: card.folder !== "" && placeHover.hovered && sidebar.commandHeld
                    color: card.theme ? card._ink(card.theme.placeColor) : "white"
                    HoverHandler {
                        id: placeHover
                        enabled: card.folder !== ""
                        cursorShape: card._grabbed ? Qt.ClosedHandCursor
                                   : sidebar.commandHeld ? Qt.PointingHandCursor : Qt.ArrowCursor
                    }
                }
                // The place on one line, whole: how wide and high it is
                // unwrapped.
                Text {
                    id: placeOneLine
                    visible: false
                    textFormat: Text.PlainText
                    text: card.place
                    font: placeLine.font
                }
            }

            // The repository's remote url, whole, wrapped anywhere (a url
            // has few spaces), only on a card showing all it has.
            Text {
                id: repoLine
                objectName: "repoLine"
                visible: card.repoUrl !== "" && card.branch !== "" && placeRow.visible && card._showAll
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: card.repoUrl
                wrapMode: Text.WrapAnywhere
                font.family: placeLine.font.family
                font.pixelSize: placeLine.font.pixelSize
                // A link to the branch's page, as the branch is.
                font.underline: card.branchPage !== "" && repoHover.hovered && sidebar.commandHeld
                color: placeLine.color
                HoverHandler {
                    id: repoHover
                    enabled: card.branchPage !== ""
                    cursorShape: card._grabbed ? Qt.ClosedHandCursor
                               : sidebar.commandHeld ? Qt.PointingHandCursor : Qt.ArrowCursor
                }
            }

            // A split tab: how many panes it has.
            Text {
                id: paneCountLine
                visible: card.paneCount !== "" && (card._showAll || card._compactLine === "panes")
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: card.paneCount
                elide: Text.ElideRight
                font.pixelSize: 11
                color: card.theme ? card._ink(card.theme.summaryColor) : "white"
            }
        }

        // The note's height on one line: what the card keeps of it folded.
        Text {
            id: noteLine
            visible: false
            textFormat: Text.PlainText
            text: "X"
            lineHeightMode: summary.lineHeightMode
            lineHeight: summary.lineHeight
            font: summary.font
        }

        // The title on one line, cut short, as the folded card has it: as
        // high as the title's row keeps it on the full card.
        Text {
            id: titleLine
            visible: false
            width: titleText.width
            textFormat: Text.PlainText
            text: card._titleWrapped ? card.title : ""
            elide: Text.ElideRight
            maximumLineCount: 1
            font: titleText.font
        }
    }

    // The top bar, in full screen only: in the tab strip's colour, with the
    // title bar's buttons in the title bar's style, the title bar being gone.
    Rectangle {
        id: topBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: sidebar.topBarHeight
        visible: height > 0
        color: sidebar.palette.window

        Item {
            id: barButtons
            anchors.fill: parent
            readonly property bool dark: sidebar.tabs ? sidebar.tabs.isDark : false

            TitleBar.SidebarButton {
                id: barSidebarButton
                x: 8
                anchors.verticalCenter: parent.verticalCenter
                dark: barButtons.dark
            }

            TitleBar.DashboardButton {
                id: barDashboardButton
                x: barSidebarButton.x + barSidebarButton.width + 4
                anchors.verticalCenter: parent.verticalCenter
                tabs: sidebar.tabs
                dark: barButtons.dark
            }

            // What fits right of the Dashboard button, 8 from it; the rest
            // in their » menu, the sidebar being narrower than they are.
            TitleBar.TrailingButtons {
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                room: parent.width - anchors.rightMargin - (barDashboardButton.x + barDashboardButton.width + 8)
                tabs: sidebar.tabs
                dark: barButtons.dark
            }
        }
    }

    // Under the list, whose cards take their own right clicks: one between
    // them, beside them or below the last opens the list's menu.
    MouseArea {
        id: listMouse
        anchors.top: topBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        acceptedButtons: Qt.RightButton
        onPressed: sidebar._dropSelection()
        onClicked: sidebar._popupListMenu()
    }

    ListView {
        id: list
        anchors.top: topBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 8 + sidebar.frameSide
        anchors.rightMargin: 8 + sidebar.frameSide
        anchors.topMargin: sidebar.frameTopBottom
        anchors.bottomMargin: sidebar.frameTopBottom
        // At the ends, room for the frame's rounded corners: at rest the
        // first and last cards clear them, and scrolled, the cards pass
        // under them (cut by the layer below).
        topMargin: 8 + _cornerClearance
        bottomMargin: 8 + _cornerClearance
        // How far down from the inside's top a card (its own corners 8, the
        // list 8 in from the inside's sides) must start to lie within the
        // frame's corner arc: none while the arc stays within the side margin.
        readonly property real _cornerClearance: {
            var r = sidebarFrame.innerRadius, d = 8, rc = 8
            var dx = r - d - rc
            if (dx <= 0) return 0
            return Math.ceil(r - rc - Math.sqrt((r - rc) * (r - rc) - dx * dx))
        }
        spacing: 8
        clip: true
        // Cut to the frame's rounded inside, where its corners reach past the
        // list's side margins, so that no card is drawn over them.
        layer.enabled: sidebarFrame.innerRadius > 8
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: listMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
        boundsBehavior: Flickable.StopAtBounds
        model: sidebar.tabs ? sidebar.tabs.tabsModel : null
        ScrollBar.vertical: ScrollBar { focusPolicy: Qt.NoFocus }
        // While the Dashboard is open, first: its view of all the work, which
        // its ‹ All work and Esc go back to as well; lit while it shows it.
        header: Item {
            readonly property bool shown: !!sidebar.tabs && sidebar.tabs.dashboardShown
            width: ListView.view ? ListView.view.width : 0
            height: shown ? allWork.height + 8 : 0
            visible: shown
            Rectangle {
                id: allWork
                readonly property bool dark: !!sidebar.tabs && sidebar.tabs.isDark
                readonly property bool front: !!sidebar.tabs && sidebar.tabs.dashboardView === "all"
                width: parent.width
                height: 34
                radius: 8
                color: front ? (dark ? "#1A3050" : "#D3E4FB")
                     : allWorkMouse.containsMouse ? (dark ? "#16263C" : "#DCE9FB")
                     : (dark ? "#101B2B" : "#E8F1FD")
                border.color: dark ? "#284468" : "#B5CDEE"
                Text {
                    x: 10
                    // Up to the Close button: elided there, not under it, in a
                    // sidebar too narrow for both.
                    width: closeDashboard.x - x - 6
                    elide: Text.ElideRight
                    anchors.verticalCenter: parent.verticalCenter
                    text: "\u25A6  " + qsTr("All work")
                    color: allWork.dark ? "#CFE4FF" : "#1A4C8A"
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                MouseArea {
                    id: allWorkMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: sidebar.tabs.showDashboardView("all")
                }
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("All work")
                Accessible.onPressAction: sidebar.tabs.showDashboardView("all")

                // Closes the Dashboard, as ⌃⌘D, Window > Dashboard and the
                // window bar's button do (dashboardAction). Over All work's
                // MouseArea, so that a click on it is not one on All work.
                Rectangle {
                    id: closeDashboard
                    objectName: "dashboardClose"
                    function close() {
                        if (sidebar.tabs && sidebar.tabs.dashboardShown) dashboardAction.trigger()
                    }
                    anchors.right: parent.right
                    anchors.rightMargin: 5
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.ceil(closeText.implicitWidth) + 16
                    height: 24
                    radius: 6
                    color: closeMouse.pressed ? (allWork.dark ? "#2A4A78" : "#B5CDEE")
                         : closeMouse.containsMouse ? (allWork.dark ? "#22406A" : "#C6DAF6")
                         : "transparent"
                    border.color: allWork.dark ? "#33557F" : "#A9C4EA"
                    Text {
                        id: closeText
                        anchors.centerIn: parent
                        text: qsTr("Close")
                        color: allWork.dark ? "#CFE4FF" : "#1A4C8A"
                        font.pixelSize: 12
                    }
                    MouseArea {
                        id: closeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: closeDashboard.close()
                    }
                    StyledToolTip {
                        visible: closeMouse.containsMouse && !closeMouse.pressed
                        delay: 700
                        text: qsTr("Close the Dashboard")
                        dark: allWork.dark
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Close Dashboard")
                    Accessible.onPressAction: closeDashboard.close()
                }
            }
        }
        // A moved row stays made and drawn wherever the list scrolls, its
        // place in the margins: one laid out outside the view and the margins
        // is not drawn, though moved into the view, and further out it is let
        // go, and the drag with it.
        displayMarginBeginning: sidebar._moveRow ? Math.max(0, contentY - sidebar._moveRow.y) : 0
        displayMarginEnd: sidebar._moveRow
            ? Math.max(0, sidebar._moveRow.y + sidebar._moveRow.height - contentY - height) : 0

        // A tab: its card, and its panes' cards under it while they are listed.
        delegate: Item {
            id: row

            // `index` from inside the pane cards, which have their own.
            readonly property int tabIndex: index
            readonly property string tabUuid: model.tabUuid || ""
            readonly property bool isCurrent: !!sidebar.tabs && tabIndex === sidebar.tabs.currentIndex
            readonly property string title: sidebar.tabs.displayTitle(model.customTitle, model.title,
                    model.currentDir, model.foregroundProcess, model.foregroundProcessLabel)
            // A tab whose only pane is a browser's or a simulator's: what its
            // card says, named as the tab is (sidebar.cardTextOf); else null.
            readonly property var shown: leaves.length === 1
                ? sidebar.cardTextOf(leaves[0], model.customTitle || "") : null
            readonly property var handedOver: {
                rootPane    // read again once the tab's root pane is known
                return sidebar.tabs.handedOverPanes(tabIndex, sessionManager.handovers, sidebar.panes.count)
            }

            // The tab's root pane, its panes in order, where each of a split
            // tab's sits (TerminalTabs.panePlaceWords), and its note. Read by
            // _refresh(), a turn after whatever changed them, so that a change
            // in several steps is read once, when it is done.
            property Item rootPane: null
            property var leaves: []
            property var places: []
            property string note: ""

            readonly property bool split: leaves.length > 1
            // What the cards' icons show: a prompt, or how the tab is divided.
            readonly property var glyph: split ? sidebar.splitGlyph(places) : sidebar.promptGlyph
            readonly property bool expanded: split && sidebar.isExpanded(tabUuid)
            // The pane the tab's colours are from: its focused one, whose
            // profile the tab follows (SplitPane._syncPaneToWindow); with a
            // daemon that keeps no tab notes, its note too (_readNote).
            readonly property Item tabLeaf: {
                for (var i = 0; i < leaves.length; i++) {
                    var l = leaves[i]
                    if (l && l._alive && l.isFocused) return l
                }
                return leaves.length > 0 ? leaves[0] : null
            }
            // Another pane focused: with a daemon that keeps no tab notes, its
            // note is read. Focusing changes no note and lays out no pane:
            // nothing else says so.
            onTabLeafChanged: if (!sessionManager.panesSupported) _scheduleRefresh()
            // A pane split, closed or gone: the row reads its panes again.
            readonly property bool leavesStale: {
                for (var i = 0; i < leaves.length; i++) {
                    var l = leaves[i]
                    if (!l || !l.isLeaf || !l._alive) return true
                }
                return false
            }
            onLeavesStaleChanged: if (leavesStale) _scheduleRefresh()
            // Down to one pane: split again, it starts folded.
            onSplitChanged: if (!split && sidebar.isExpanded(tabUuid)) sidebar.setExpanded(tabUuid, false)

            // How far the panes' cards are grown in under the tab's card: 0
            // folded, 1 listed, eased as the sidebar slides, and the cards
            // under them move with them. At once on the row's first reading
            // of its panes: a row made as the list scrolls shows them as they
            // are.
            property real _reveal: expanded ? 1 : 0
            property bool _settled: false
            Behavior on _reveal {
                enabled: row._settled
                NumberAnimation { duration: Utils.sidebarMotionDuration; easing.type: Easing.OutCubic }
            }
            // Made while they grow in, and kept while they fold away.
            readonly property bool _panesListed: expanded || _reveal > 0
            // Meanwhile the tab's card holds them (Card.grouped): they stay
            // this far in from its right edge and its bottom one, inside its
            // edge; from its left one, indented further (paneCard).
            readonly property real _groupInset: 6
            // The current tab's card and its panes' kept in view while they
            // grow in, and once they are (showCurrentTimer).
            on_RevealChanged: if (_settled && expanded && isCurrent) showCurrentTimer.restart()

            width: ListView.view ? ListView.view.width : 0
            height: cards.implicitHeight

            // Its tab being moved (sidebar._startMove): the row follows the
            // pointer (_follow), over the others. Another's: it eases out of
            // that row's way while it is passed (_gap). Dropped, or put back,
            // the row eases from where it was to its place (_settle), as
            // every row does when a tab is moved other than here
            // (onTabMoved).
            readonly property bool _moved: sidebar._moveRow === row
            readonly property real _follow: _moved && !sidebar._moveOut ? sidebar._movedTop(row) - y : 0
            opacity: _moved && sidebar._moveOut ? 0.4 : 1
            TabCarry.Mark {
                index: row.tabIndex
                count: list.count
                dark: sidebar.tabs.isDark
                width: parent.width
                height: 3
                // In the middle of the space between two rows.
                y: (after ? row.height : -list.spacing) + (list.spacing - height) / 2
            }
            property real _gap: {
                var m = sidebar._moveRow
                if (!m || m === row) return 0
                var from = sidebar._moveFrom, to = sidebar._moveTo
                if (from < to && tabIndex > from && tabIndex <= to) return -(m.height + list.spacing)
                if (to < from && tabIndex >= to && tabIndex < from) return m.height + list.spacing
                return 0
            }
            Behavior on _gap {
                enabled: sidebar._moveEasing
                NumberAnimation { duration: Utils.sidebarMotionDuration; easing.type: Easing.OutCubic }
            }
            property real _settle: 0
            NumberAnimation {
                id: settleAnimation
                target: row
                property: "_settle"
                to: 0
                duration: Utils.sidebarMotionDuration
                easing.type: Easing.OutCubic
            }
            // Over the others while it eases in (`over`): the moved tab's.
            property bool _settleOver: false
            function _settleFrom(offset, over) {
                settleAnimation.stop()
                _settleOver = over
                _settle = offset
                if (offset !== 0) settleAnimation.start()
            }
            // A ListView's rows are at 1.
            z: _moved || (_settleOver && _settle !== 0) ? 2 : 1
            transform: Translate { y: row._gap + row._follow + row._settle }

            Timer {
                id: refreshTimer
                interval: 0
                onTriggered: row._refresh()
            }
            function _scheduleRefresh() { refreshTimer.restart() }

            function _refresh() {
                var p = sidebar.panes
                var root = p && tabIndex >= 0 && tabIndex < p.count ? p.itemAt(tabIndex) : null
                if (root !== rootPane) rootPane = root
                var l = root ? root.allLeaves() : []
                if (!_sameLeaves(l)) leaves = l
                // A split turned the other way changes no pane, only places.
                var pl = root && l.length > 1 ? sidebar.tabs.panePlaceWords(root) : []
                if (pl.join("\n") !== places.join("\n")) places = pl
                note = _readNote()
                if (root) _settled = true
            }

            function _sameLeaves(l) {
                if (l.length !== leaves.length) return false
                for (var i = 0; i < l.length; i++)
                    if (l[i] !== leaves[i]) return false
                return true
            }

            // The tab's note, as Tab Note… opens it: the tab's own once the
            // daemon keeps tab notes, else its focused pane's
            // (TerminalTabs._noteTerminal).
            function _readNote() {
                if (sessionManager.panesSupported)
                    return tabUuid !== "" ? sessionManager.tabNoteText(tabUuid) : ""
                return tabLeaf && tabLeaf.terminal ? tabLeaf.terminal.noteText() : ""
            }

            // The tab selected, or its pane `leaf` (sidebar._selectTabCard,
            // _selectPaneCard).
            function _select(then) { sidebar._selectTabCard(tabIndex, then) }
            function _selectPane(leaf, then, menu) {
                sidebar._selectPaneCard(tabIndex, rootPane, leaf, then, menu)
            }

            // The card of its pane `leaf`, laid out, while its panes' cards
            // are listed; else null.
            function paneCardOf(leaf) {
                if (!_settled) _refresh()
                if (!_panesListed) return null
                paneColumn.ensurePolished()
                cards.ensurePolished()
                var k = paneColumn.children
                for (var i = 0; i < k.length; i++)
                    if (k[i].pane && k[i].leaf === leaf) return k[i]
                return null
            }

            // A click on the tab's card: a split tab's panes listed, never
            // folded (only its chevron folds them, _toggle), and the tab
            // selected.
            function _click() {
                if (split && !expanded) sidebar.setExpanded(tabUuid, true)
                sidebar._clicked(tabCard, split)
                _select()
            }

            // A click on the chevron: the panes listed or folded, the tab
            // selected.
            // The chevron only folds the panes away or lists them: the tab
            // and the pane in focus stay as they are.
            function _toggle() {
                if (split) sidebar.setExpanded(tabUuid, !expanded)
            }

            function _paneClick(card) {
                sidebar._clicked(card, false)
                _selectPane(card.leaf)
            }

            // A right click on a pane's card: the pane is focused, as a click
            // focuses it, and then its menu opens (sidebar._popupPaneMenu).
            function _paneRightClick(card) {
                var s = sidebar, leaf = card.leaf
                _selectPane(leaf, function() { s._popupPaneMenu(leaf) }, true)
            }

            Component.onCompleted: _scheduleRefresh()
            onTabIndexChanged: _scheduleRefresh()
            onTabUuidChanged: _scheduleRefresh()

            Connections {
                target: sidebar
                function onRootsChanged() { row._scheduleRefresh() }
            }
            Connections {
                target: row.rootPane
                function onPaneLayoutChanged() { row._scheduleRefresh() }
                function onNoteStateChanged() { row._scheduleRefresh() }
            }
            Connections {
                target: sessionManager
                function onTabNoteChanged(tabId) {
                    if (tabId === row.tabUuid) row._scheduleRefresh()
                }
                function onPanesSupportedChanged() { row._scheduleRefresh() }
            }

            // The tab's card while its panes' cards are listed in it
            // (Card.grouped): its fill under them all, in its colour as it is
            // drawn, and over them, its edge round them all (groupEdge). From
            // its top to the bottom of the panes' cards, as far as they have
            // grown in, so that it folds back to the tab's card alone.
            Rectangle {
                id: groupFill
                objectName: "groupFill"
                anchors.fill: cards
                visible: tabCard.grouped
                scale: cards.scale
                radius: tabCard.radius
                color: tabCard.color
            }

            ColumnLayout {
                id: cards
                width: parent.width
                // The gap over the panes' cards grows in with them (paneBox).
                spacing: 0
                // Lifted with the panes' cards in it while the tab's card can
                // be moved (Card._grabbed), as far as the tab's card alone,
                // or for a tall one 4 pixels each way at most: no further
                // than halfway to the next tab's card.
                scale: tabCard.grouped && tabCard._grabbed ? 1 + Math.min(0.03, 8 / Math.max(1, height)) : 1
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                Card {
                    id: tabCard
                    Layout.fillWidth: true

                    theme: CardTheme { profile: sidebar.profileOf(row.tabLeaf) }
                    selected: row.isCurrent
                    grouped: row._panesListed
                    full: row.isCurrent
                    tabIndex: row.tabIndex
                    tabUuid: row.tabUuid
                    settled: row._settled
                    count: model.badgeCount
                    title: row.shown && row.shown.title !== "" ? row.shown.title : row.title
                    handedOver: row.handedOver
                    note: row.note
                    // A split tab's places are on its panes' cards.
                    place: row.shown ? row.shown.place
                         : row.leaves.length === 1 ? sidebar.placeOf(row.leaves[0]) : ""
                    whole: !!row.shown
                    folder: row.leaves.length === 1 ? sidebar.folderOf(row.leaves[0]) : ""
                    branch: row.leaves.length === 1 ? sidebar.branchOf(row.leaves[0]) : ""
                    branchHost: row.leaves.length === 1 ? sidebar.branchHostOf(row.leaves[0]) : ""
                    repoUrl: row.leaves.length === 1 ? sidebar.repoUrlOf(row.leaves[0]) : ""
                    linkRoot: row.rootPane
                    paneCount: row.split ? qsTr("%1 panes").arg(row.leaves.length) : ""
                    disclosureShown: row.split
                    disclosureOpen: row.expanded
                    noteActionText: qsTr("Tab Note…")
                    iconGlyph: row.leaves.length === 1 && row.leaves[0] && row.leaves[0].isBrowser
                               ? sidebar.globeGlyph
                               : row.leaves.length === 1 && row.leaves[0] && row.leaves[0].isFile
                               ? sidebar.fileGlyph
                               : row.leaves.length === 1 && row.leaves[0]
                                 && (row.leaves[0].isSimulator || row.leaves[0].isAndroid)
                               ? sidebar.deviceGlyph : row.glyph
                    moveItem: row

                    Accessible.role: Accessible.ListItem
                    Accessible.name: title
                    Accessible.description: row.shown ? place : paneCount
                    Accessible.selectable: true
                    Accessible.selected: row.isCurrent

                    onLeftClicked: row._click()
                    onDisclosureClicked: row._toggle()
                    onRightClicked: sidebar.tabs.popupTabContextMenu(tabIndex)
                    onNoteAsked: row._select(noteOpener())
                }

                // A split tab's panes, in its pane order, while they are
                // listed: grown in under the tab's card's lines, inside it
                // (groupFill), clipped and fading in, and folded away the
                // same way (row._reveal). Each follows its pane by itself;
                // they are made again only when the panes change.
                Item {
                    id: paneBox
                    Layout.fillWidth: true
                    Layout.preferredHeight: (paneColumn.y + paneColumn.implicitHeight + row._groupInset) * row._reveal
                    visible: row._reveal > 0
                    opacity: row._reveal
                    clip: row._reveal < 1

                    ColumnLayout {
                        id: paneColumn
                        y: 4
                        width: parent.width
                        spacing: 4

                        Repeater {
                            model: row._panesListed ? row.leaves : []

                            Card {
                                id: paneCard
                                pane: true
                                leaf: modelData
                                // The current tab's focused pane.
                                readonly property bool focusedHere: row.isCurrent && !!leaf && leaf.isFocused
                                readonly property int badgeCount: leaf ? leaf.shownBadgeCount : 0
                                // The pane's own note, kept by a daemon that keeps
                                // tab notes; with any other it is the tab's, on the
                                // tab's card.
                                property string paneNote: ""
                                function _readNote() {
                                    paneNote = sessionManager.panesSupported && leaf && leaf.terminal
                                            ? leaf.terminal.noteText() : ""
                                }

                                Layout.fillWidth: true
                                // Further in from the group's left edge than from
                                // its right one: under the tab's lines, indented.
                                Layout.leftMargin: 24
                                Layout.rightMargin: row._groupInset

                                theme: CardTheme { profile: sidebar.profileOf(paneCard.leaf) }
                                selected: focusedHere
                                full: focusedHere
                                tabIndex: row.tabIndex
                                tabUuid: row.tabUuid
                                settled: row._settled
                                count: badgeCount
                                badgeSize: 14
                                // A browser's or a simulator's: what it shows,
                                // named as the pane is (sidebar.cardTextOf).
                                readonly property var _shown: sidebar.cardTextOf(leaf, leaf ? leaf.paneName : "")
                                title: _shown ? _shown.title : leaf ? leaf.paneHeaderTitle : ""
                                handedOver: leaf ? leaf.handedOver : []
                                note: paneNote
                                place: _shown ? _shown.place : sidebar.placeOf(leaf)
                                whole: !!_shown
                                folder: sidebar.folderOf(leaf)
                                branch: sidebar.branchOf(leaf)
                                branchHost: sidebar.branchHostOf(leaf)
                                repoUrl: sidebar.repoUrlOf(leaf)
                                // Only a daemon that keeps tab notes has pane
                                // notes, as Pane Note… has it, and only a pane
                                // with a session: a browser, simulator or
                                // Android pane has none, and the button,
                                // shown on every card that has one, would do
                                // nothing (TerminalTabs.openPaneNoteDialog).
                                noteActionText: sessionManager.panesSupported && !!leaf && !!leaf.terminal
                                                ? qsTr("Pane Note…") : ""
                                // Its tab's division with its own part tinted.
                                readonly property var region: sidebar.paneRegion(row.places[index], row.glyph)
                                readonly property bool _browser: !!leaf && leaf.isBrowser
                                readonly property bool _simulator: !!leaf && (leaf.isSimulator || leaf.isAndroid)
                                readonly property bool _file: !!leaf && leaf.isFile
                                iconGlyph: _browser ? sidebar.globeGlyph
                                         : _simulator ? sidebar.deviceGlyph
                                         : _file ? sidebar.fileGlyph
                                         : region ? row.glyph : sidebar.promptGlyph
                                iconRegion: _browser || _simulator || _file ? null : region
                                iconSize: 37

                                Accessible.role: Accessible.ListItem
                                Accessible.name: title
                                Accessible.description: sidebar.placeDescription(branchHost, branch, place)
                                Accessible.selectable: true
                                Accessible.selected: focusedHere

                                onLeftClicked: row._paneClick(paneCard)
                                onRightClicked: row._paneRightClick(paneCard)
                                onNoteAsked: row._selectPane(leaf, noteOpener())

                                Component.onCompleted: _readNote()
                                onLeafChanged: _readNote()
                                Connections {
                                    target: paneCard.leaf ? paneCard.leaf.terminal : null
                                    function onNoteStateChanged() { paneCard._readNote() }
                                }
                                Connections {
                                    target: sessionManager
                                    function onPanesSupportedChanged() { paneCard._readNote() }
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                id: groupEdge
                objectName: "groupEdge"
                anchors.fill: cards
                visible: tabCard.grouped
                scale: cards.scale
                radius: tabCard.radius
                color: "transparent"
                border.width: tabCard.edgeWidth
                border.color: tabCard.edgeColour
            }
        }
    }

    // The frame's inside over the list (list's layer.effect): the list is
    // the inside less its side margins.
    Item {
        id: listMask
        x: list.x
        y: list.y
        width: list.width
        height: list.height
        visible: false
        layer.enabled: list.layer.enabled
        Rectangle {
            x: -8
            width: parent.width + 16
            height: parent.height
            radius: sidebarFrame.innerRadius
        }
    }

    // Keeps the current tab's card in view. Its row higher than the list:
    // the card of its pane last chosen in the sidebar while it is the one
    // selected, rather than the row's top (_chosenPaneCard).
    Timer {
        id: showCurrentTimer
        interval: 0
        onTriggered: {
            var i = sidebar.tabs ? sidebar.tabs.currentIndex : -1
            if (i >= 0 && i < list.count) {
                // The rows' new heights laid out first: until the list has,
                // it scrolls no further than where its last layout ended.
                list.forceLayout()
                var card = _tallRowCard(list.itemAtIndex(i))
                if (!card) {
                    list.positionViewAtIndex(i, ListView.Contain)
                    card = _tallRowCard(list.itemAtIndex(i))
                }
                if (card) sidebar._showWhole(card)
            }
        }
        function _tallRowCard(r) {
            return r && r.height > list.height ? sidebar._chosenPaneCard(r) : null
        }
    }
    Connections {
        target: sidebar.tabs
        function onCurrentIndexChanged() {
            sidebar._tabShown()
            showCurrentTimer.restart()
        }
        function onTabSelected(index) { sidebar._openSelectedCard(index) }
    }
    Component.onCompleted: showCurrentTimer.restart()

    // The divider: a line at the right edge, the frame's edge while there is
    // one, and a hit area inside it that sets the width by dragging, or puts
    // back the default with a double click. Each window keeps its own width;
    // a new one starts with the last width set.
    Rectangle {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: sidebar.topBarHeight
        anchors.bottom: parent.bottom
        width: 1
        visible: !sidebar.framed
        color: sidebar._dividerColor
    }
    MouseArea {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: sidebar.topBarHeight
        anchors.bottom: parent.bottom
        width: 6
        cursorShape: Qt.SplitHCursor
        // Where the pointer is from the edge, so the edge keeps its distance.
        property real _grab: 0
        onPressed: function(mouse) {
            _grab = mapToItem(sidebar, mouse.x, 0).x - sidebar.width
        }
        onPositionChanged: function(mouse) {
            if (!pressed) return
            terminalWindow.sidebarWidth = sidebar._clampedWidth(mapToItem(sidebar, mouse.x, 0).x - _grab)
        }
        onReleased: appSettings.sidebarWidth = sidebar._clampedWidth(terminalWindow.sidebarWidth)
        onDoubleClicked: {
            terminalWindow.sidebarWidth = appSettings.defaultSidebarWidth
            appSettings.sidebarWidth = appSettings.defaultSidebarWidth
        }
    }
}
