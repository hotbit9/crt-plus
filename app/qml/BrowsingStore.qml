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
import QtQuick 2.2

// The browser panes' history and bookmarks: one for the app, shared by every
// window and pane, and kept across launches in the settings database
// (Storage), as the settings and the session are. QML reaches it as
// `browsingStore` (main.qml).
//
// Two keys, so that clearing the history never touches the bookmarks:
//
// _BROWSER_HISTORY: {"version": 1, "visited": [{url, title, count, time}]}
//   The web pages opened (http and https), newest first, each address once,
//   at most visitedKept: a page opened again moves to the top and counts one
//   visit more. `title` is "" when the page had none, `time` the last visit
//   in Unix ms. The first historyShown of them are `history`; all of them,
//   with the bookmarks, complete what is typed in an address field
//   (completion). Written a moment after a change (flush writes at once).
//
// _BROWSER_BOOKMARKS: {"version": 1, "nextId": n, "root": folder}
//   A folder is {id, type: "folder", name, children: [node]}, a bookmark
//   {id, type: "bookmark", title, url}, `url` an http or https address
//   (canBookmark), as the Bookmarks menu opens one as it is. The root
//   folder's id is rootId and its name "". Every node has an id, a string
//   given once and never reused, which stays with it as it is renamed,
//   edited or moved: 1 to 32 of [0-9A-Za-z_-], as remote clients are sent
//   it (MSG_BROWSING_DATA). Written at once.
//
// Nothing is recorded while Settings > Web > Private browsing is on.
QtObject {
    id: store

    /// The root folder's id, for addBookmark, addFolder and moveNode.
    readonly property string rootId: "root"
    /// The root folder's name as menus and the bookmarks manager show it.
    readonly property string rootName: qsTr("Bookmark Tab")
    /// How many pages `history` holds.
    readonly property int historyShown: 20
    /// How many pages are remembered for completion, the newest kept.
    readonly property int visitedKept: 1000

    /// The pages opened last, newest first, each address once: copies of
    /// [{url, title, time}], `title` "" when the page had none. A new array
    /// on every change.
    readonly property var history: _copies(_visited, historyShown)

    /// Emitted after any change: to the history (recordVisit, setTitle,
    /// clearHistory) or to the bookmarks.
    signal changed()
    /// Emitted after a change to the bookmarks, before `changed`.
    signal bookmarksChanged()

    /// Where the history and bookmarks are kept: Storage's getSetting and
    /// setSetting.
    property QtObject storage: Storage {}

    /// The form two addresses are compared in when a bookmark is looked up
    /// by its address (isBookmarked, bookmarkTitle, renameBookmark,
    /// removeBookmark): a function giving an address's form, "" for one it
    /// has none for; null to compare addresses as they are. main.qml gives
    /// the form remote clients are sent (sessionManager.remoteBrowserUrl),
    /// which a bookmark one of them made has: the page's own address, as a
    /// host past ASCII, then finds it.
    property var addressForm: null

    /// Addresses longer than this are not recorded nor bookmarked, nor
    /// titles and folder names kept past titleKept, so that one odd page
    /// cannot fill the database.
    readonly property int urlKept: 4096
    readonly property int titleKept: 512
    // [{url, title, count, time}], newest first (_BROWSER_HISTORY).
    property var _visited: []
    // The root folder (_BROWSER_BOOKMARKS); changed in place, then saved.
    property var _root: ({ id: rootId, type: "folder", name: "", children: [] })
    property int _nextId: 1
    property bool _loaded: false
    // The history is written once a burst of visits is over, as a page
    // redirecting through several addresses makes.
    property Timer _historySaveTimer: Timer {
        interval: 2000
        onTriggered: store._saveHistory()
    }

    Component.onCompleted: _ensureLoaded()

    // --- History ---------------------------------------------------------------

    /// A browser pane opened `url`, a web page titled `title`: it goes to the
    /// top of the history. Anything but an http or https address is left
    /// out, and every page while private browsing is on; the caller leaves
    /// out pages that are private themselves.
    function recordVisit(url, title) {
        _ensureLoaded()
        url = String(url || "")
        if (appSettings.webPrivate || !_isWebAddress(url)) return
        var list = _visited.slice()
        var count = 1, kept = ""
        for (var i = 0; i < list.length; i++) {
            if (list[i].url !== url) continue
            count = list[i].count + 1
            kept = list[i].title
            list.splice(i, 1)
            break
        }
        list.unshift({ url: url, title: _cleanText(title) || kept, count: count, time: Date.now() })
        if (list.length > visitedKept) list.length = visitedKept
        _visited = list
        _historyEdited()
    }

    /// The page at `url` has the title `title` now, as one set by the page
    /// after it loaded: its history entry, if it has one, takes it, in
    /// place. An empty title changes nothing.
    function setTitle(url, title) {
        _ensureLoaded()
        title = _cleanText(title)
        if (appSettings.webPrivate || title === "") return
        for (var i = 0; i < _visited.length; i++) {
            if (_visited[i].url !== url) continue
            if (_visited[i].title === title) return
            var list = _visited.slice()
            list[i] = { url: url, title: title, count: list[i].count, time: list[i].time }
            _visited = list
            _historyEdited()
            return
        }
    }

    /// The `count` pages opened last, newest first, as `history` gives them.
    function recentVisits(count) {
        _ensureLoaded()
        return _copies(_visited, count)
    }

    /// Forget every page opened, `history` and what completion offers alike,
    /// at once and on disk too. The bookmarks stay.
    function clearHistory() {
        _ensureLoaded()
        _historySaveTimer.stop()
        _visited = []
        _saveHistory()
        changed()
    }

    /// Write a history change not written yet: before the app quits.
    function flush() {
        if (!_historySaveTimer.running) return
        _historySaveTimer.stop()
        _saveHistory()
    }

    /// The inline completion of `text`, typed in an address field, from the
    /// pages opened before and the bookmarks: {text, url}, where `text` is
    /// `text` followed by the rest of an address and `url` the address to
    /// open while the field reads it; null when there is none. Addresses are
    /// compared without their scheme and "www.", ignoring case. A site's
    /// name comes first ("git" gives "github.com", opening the site); a
    /// longer address only once what is typed reaches past the site's name
    /// ("github.com/s" gives "github.com/settings"). Of several, the one
    /// opened most often wins, then the one opened last. A site typed whole
    /// that wins is left as typed, so Return opens just what was typed.
    function completion(text) {
        _ensureLoaded()
        var typed = String(text || "")
        if (/\s/.test(typed)) return null
        var typedBare = _bare(typed)
        var key = typedBare.toLowerCase()
        if (key === "" || key.length !== typedBare.length) return null
        var sites = Object.create(null), pages = Object.create(null)
        function consider(url, count, time) {
            var bare = _bare(url)
            var site = bare.split(/[\/?#]/, 1)[0].toLowerCase()
            if (site.indexOf(key) === 0)
                _tally(sites, site, _siteUrl(url, site), count, time)
            else if (bare.toLowerCase().indexOf(key) === 0)
                _tally(pages, bare, url, count, time)
        }
        for (var i = 0; i < _visited.length; i++)
            consider(_visited[i].url, _visited[i].count, _visited[i].time)
        _eachBookmark(_root, function(b) { consider(b.url, 1, 0) })
        var best = _best(sites) || _best(pages)
        if (!best || best.text.length <= key.length) return null
        return { text: typed + best.text.substring(key.length), url: best.url }
    }

    // --- Bookmarks -------------------------------------------------------------

    /// A copy of every bookmark: the root folder, {id, type: "folder", name,
    /// children}, its children folders and bookmarks, {id, type: "bookmark",
    /// title, url}, in order.
    function bookmarkTree() {
        _ensureLoaded()
        return JSON.parse(JSON.stringify(_root))
    }

    /// Every folder but the root, in the order the tree shows them, each
    /// after the folder holding it: [{id, name, depth}], `depth` 1 for a
    /// folder in the root, 2 for one in such a folder, and so on.
    function folders() {
        _ensureLoaded()
        var out = []
        function walk(folder, depth) {
            for (var i = 0; i < folder.children.length; i++) {
                var n = folder.children[i]
                if (n.type !== "folder") continue
                out.push({ id: n.id, name: n.name, depth: depth })
                walk(n, depth + 1)
            }
        }
        walk(_root, 1)
        return out
    }

    /// Whether `url` can be bookmarked: a web page's address (http or https,
    /// with a host), of at most 4096 characters.
    function canBookmark(url) {
        return _isWebAddress(String(url || ""))
    }

    /// Bookmark `id`'s address; "" when there is no such bookmark.
    function bookmarkUrl(id) {
        _ensureLoaded()
        var at = _find(id)
        return at && at.node.type === "bookmark" ? at.node.url : ""
    }

    /// What node `id` is: "folder", "bookmark", or "" when there is no such
    /// node. The root is no node here: "" for rootId.
    function nodeKind(id) {
        _ensureLoaded()
        var at = id === rootId ? null : _find(id)
        return at ? at.node.type : ""
    }

    /// Whether folder `folderId` holds node `id`, at any depth.
    function holds(folderId, id) {
        _ensureLoaded()
        var folder = _folder(folderId)
        return !!folder && _find(id, folder) !== null
    }

    /// Whether a bookmark, in any folder, has the address `url` (as
    /// addressForm compares them).
    function isBookmarked(url) {
        return bookmarkTitle(url) !== null
    }

    /// The title of the first bookmark of `url`; null when there is none.
    function bookmarkTitle(url) {
        _ensureLoaded()
        var title = null
        var same = _sameAddress(url)
        _eachBookmark(_root, function(b) { if (title === null && same(b.url)) title = b.title })
        return title
    }

    /// Titles every bookmark of `url` `title`, in whatever folders they are,
    /// as removeBookmark removes them all. Returns how many were renamed.
    function renameBookmark(url, title) {
        _ensureLoaded()
        var renamed = 0
        var same = _sameAddress(url)
        _eachBookmark(_root, function(b) {
            if (!same(b.url)) return
            b.title = _cleanText(title)
            renamed++
        })
        if (renamed > 0) _bookmarksEdited()
        return renamed
    }

    /// Bookmark `url`, titled `title`, last in folder `folderId` (the root
    /// when none is named). Returns the new bookmark's id; "" when the folder
    /// is not there or `url` cannot be bookmarked (canBookmark).
    function addBookmark(url, title, folderId) {
        _ensureLoaded()
        url = String(url || "")
        var folder = _folder(folderId || rootId)
        if (!folder || !_isWebAddress(url)) return ""
        var node = { id: _newId(), type: "bookmark", title: _cleanText(title), url: url }
        folder.children.push(node)
        _bookmarksEdited()
        return node.id
    }

    /// Remove every bookmark with the address `url`, in whichever folders.
    /// Returns how many there were.
    function removeBookmark(url) {
        _ensureLoaded()
        var removed = 0
        var same = _sameAddress(url)
        function prune(folder) {
            folder.children = folder.children.filter(function(n) {
                if (n.type === "folder") {
                    prune(n)
                    return true
                }
                if (!same(n.url)) return true
                removed++
                return false
            })
        }
        prune(_root)
        if (removed > 0) _bookmarksEdited()
        return removed
    }

    /// Change bookmark `id`'s title and address. Returns false when there is
    /// no such bookmark or `url` cannot be bookmarked (canBookmark).
    function editBookmark(id, title, url) {
        _ensureLoaded()
        url = String(url || "")
        var at = _find(id)
        if (!at || at.node.type !== "bookmark" || !_isWebAddress(url)) return false
        at.node.title = _cleanText(title)
        at.node.url = url
        _bookmarksEdited()
        return true
    }

    /// A new, empty folder named `name`, last in folder `parentId` (the root
    /// when none is named). Returns its id; "" when the parent folder is not
    /// there or the name is empty.
    function addFolder(name, parentId) {
        _ensureLoaded()
        name = _cleanText(name)
        var parent = _folder(parentId || rootId)
        if (!parent || name === "") return ""
        var node = { id: _newId(), type: "folder", name: name, children: [] }
        parent.children.push(node)
        _bookmarksEdited()
        return node.id
    }

    /// Rename folder `id`. Returns false for the root, a folder not there or
    /// an empty name.
    function renameFolder(id, name) {
        _ensureLoaded()
        name = _cleanText(name)
        var at = _find(id)
        if (!at || !at.parent || at.node.type !== "folder" || name === "") return false
        at.node.name = name
        _bookmarksEdited()
        return true
    }

    /// Delete folder `id` with everything in it. Returns false for the root
    /// or a folder not there.
    function deleteFolder(id) {
        return _deleteNode(id, "folder")
    }

    /// Delete bookmark `id`. Returns false when there is no such bookmark.
    function deleteBookmark(id) {
        return _deleteNode(id, "bookmark")
    }

    /// Move node `id`, a bookmark or a folder with what it holds, into folder
    /// `folderId` at `index`, its place among that folder's children once it
    /// has left its own place: last when `index` is left out, negative or
    /// past the end. Returns false for the root, a node or folder not there,
    /// or a folder moved into itself or one it holds.
    function moveNode(id, folderId, index) {
        _ensureLoaded()
        var at = _find(id)
        var target = _folder(folderId)
        if (!at || !at.parent || !target) return false
        if (at.node.type === "folder" && (at.node === target || _find(folderId, at.node))) return false
        at.parent.children.splice(at.index, 1)
        var place = (typeof index === "number" && index >= 0 && index <= target.children.length)
                ? Math.floor(index) : target.children.length
        target.children.splice(place, 0, at.node)
        _bookmarksEdited()
        return true
    }

    // --- Inside ------------------------------------------------------------------

    function _ensureLoaded() {
        if (_loaded) return
        _loaded = true
        var h = _parse(storage.getSetting("_BROWSER_HISTORY"))
        var list = [], seen = Object.create(null)
        var stored = h && Array.isArray(h.visited) ? h.visited : []
        for (var i = 0; i < stored.length && list.length < visitedKept; i++) {
            var e = stored[i]
            if (!e || typeof e.url !== "string" || !_isWebAddress(e.url) || seen[e.url]) continue
            seen[e.url] = true
            list.push({ url: e.url, title: _cleanText(e.title),
                        count: Number.isInteger(e.count) && e.count > 0 ? e.count : 1,
                        time: typeof e.time === "number" && isFinite(e.time) ? e.time : 0 })
        }
        _visited = list

        var b = _parse(storage.getSetting("_BROWSER_BOOKMARKS"))
        _nextId = b && Number.isInteger(b.nextId) && b.nextId > 0 ? b.nextId : 1
        var used = Object.create(null)
        used[rootId] = true
        var root = { id: rootId, type: "folder", name: "", children: [] }
        if (b && b.root && Array.isArray(b.root.children))
            root.children = _cleanChildren(b.root.children, used)
        _root = root
    }

    // JSON text read back; null when there is none or it is not JSON.
    function _parse(text) {
        if (typeof text !== "string" || text === "") return null
        try {
            return JSON.parse(text)
        } catch (e) {
            return null
        }
    }

    // Stored nodes as this file writes them: anything else is left out, and
    // a node whose id is missing, of another form or taken is given a new one.
    function _cleanChildren(nodes, used) {
        var out = []
        for (var i = 0; i < nodes.length; i++) {
            var n = nodes[i]
            if (!n || typeof n !== "object") continue
            var node
            if (n.type === "folder" && Array.isArray(n.children)) {
                node = { id: "", type: "folder", name: _cleanText(n.name), children: _cleanChildren(n.children, used) }
            } else if (n.type === "bookmark" && typeof n.url === "string" && _isWebAddress(n.url)) {
                node = { id: "", type: "bookmark", title: _cleanText(n.title), url: n.url }
            } else {
                continue
            }
            // The form shared/local_protocol.h browsing_id_ok() checks.
            node.id = typeof n.id === "string" && /^[0-9A-Za-z_-]{1,32}$/.test(n.id) && !used[n.id] ? n.id : _newId()
            used[node.id] = true
            // Ids given from now on come after every id kept.
            if (/^\d+$/.test(node.id) && Number(node.id) >= _nextId) _nextId = Number(node.id) + 1
            out.push(node)
        }
        return out
    }

    function _newId() {
        return String(_nextId++)
    }

    // A title or folder name as kept.
    function _cleanText(text) {
        return typeof text === "string" ? text.trim().substring(0, titleKept) : ""
    }

    function _isWebAddress(url) {
        return url.length <= urlKept && /^https?:\/\/[^\/?#\s]/i.test(url)
    }

    // Copies of the first `count` of `visited`, as `history` gives them.
    // Given the list rather than reading _visited, so that `history`'s
    // binding never loads the store.
    function _copies(visited, count) {
        return visited.slice(0, Math.max(0, count)).map(function(e) {
            return { url: e.url, title: e.title, time: e.time }
        })
    }

    // A test of whether an address is `url`: the same text, or the same
    // form (addressForm).
    function _sameAddress(url) {
        var form = addressForm ? String(addressForm(url) || "") : ""
        return function(other) {
            return other === url || (form !== "" && String(addressForm(other) || "") === form)
        }
    }

    // An address as completion compares it: without its scheme, "www." and
    // a lone "/" after the site, as the address field shows one.
    function _bare(url) {
        return String(url).replace(/^[a-z][a-z0-9+.-]*:\/\//i, "").replace(/^www\./i, "")
                          .replace(/^([^\/?#]+)\/$/, "$1")
    }

    // The address of `site` itself, with the scheme and "www." `url` has.
    function _siteUrl(url, site) {
        var m = /^([a-z][a-z0-9+.-]*:\/\/)(www\.)?/i.exec(url)
        return (m ? m[1] + (m[2] || "") : "https://") + site + "/"
    }

    // Count `count` visits, the last at `time`, to the completion `text`;
    // it opens the address visited last.
    function _tally(table, text, url, count, time) {
        var t = table[text]
        if (!t) {
            table[text] = { text: text, url: url, count: count, time: time }
            return
        }
        t.count += count
        if (time > t.time) {
            t.time = time
            t.url = url
        }
    }

    // The completion opened most often, then last, then the shortest.
    function _best(table) {
        var best = null
        for (var k in table) {
            var t = table[k]
            if (!best || t.count > best.count
                    || (t.count === best.count && (t.time > best.time
                        || (t.time === best.time && t.text.length < best.text.length))))
                best = t
        }
        return best
    }

    // Call `fn` with every bookmark under `folder`, at any depth.
    function _eachBookmark(folder, fn) {
        for (var i = 0; i < folder.children.length; i++) {
            var n = folder.children[i]
            if (n.type === "folder") _eachBookmark(n, fn)
            else fn(n)
        }
    }

    // Node `id` under `folder` (the root when none is named), at any depth,
    // as {node, parent, index}; {node: root, parent: null} for the root
    // itself; null when it is not there.
    function _find(id, folder) {
        if (!folder) {
            if (id === rootId) return { node: _root, parent: null, index: -1 }
            folder = _root
        }
        for (var i = 0; i < folder.children.length; i++) {
            var n = folder.children[i]
            if (n.id === id) return { node: n, parent: folder, index: i }
            if (n.type === "folder") {
                var found = _find(id, n)
                if (found) return found
            }
        }
        return null
    }

    // Folder `id`, the root among them; null when there is no such folder.
    function _folder(id) {
        var at = _find(id)
        return at && at.node.type === "folder" ? at.node : null
    }

    // Delete node `id`, a `type` ("folder" or "bookmark"), with all it holds.
    // Returns false for the root or a node not there or of another type.
    function _deleteNode(id, type) {
        _ensureLoaded()
        var at = _find(id)
        if (!at || !at.parent || at.node.type !== type) return false
        at.parent.children.splice(at.index, 1)
        _bookmarksEdited()
        return true
    }

    function _historyEdited() {
        _historySaveTimer.restart()
        changed()
    }

    function _bookmarksEdited() {
        storage.setSetting("_BROWSER_BOOKMARKS", JSON.stringify({ version: 1, nextId: _nextId, root: _root }))
        bookmarksChanged()
        changed()
    }

    function _saveHistory() {
        storage.setSetting("_BROWSER_HISTORY", JSON.stringify({ version: 1, visited: _visited }))
    }
}
