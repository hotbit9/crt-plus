.pragma library

// The browsing history and bookmarks for remote clients: how their requests
// to change the bookmarks (MSG_REMOTE_BROWSING_REQ) are carried out on the
// app's BrowsingStore. main.qml gives the store and publishes what remote
// clients are shown (MSG_BROWSING_DATA); this decides.

/// Carry out a remote client's `req`, { op, id, folderId, index, text, url },
/// as checked on the wire (SessionManagerBackend.remoteBrowsingRequested), on
/// `store`, a BrowsingStore, and call answer(outcome) once: "ok", "gone" (no
/// node `id`, no folder `folderId`, no bookmark of `url`, or a folder moved
/// into itself or a folder it holds), "failed" (the store refused it) or
/// "unknown" for any other op. `store` compares a bookmark's address with
/// `req.url`, which is in the form remote clients are sent, through its
/// addressForm. What `env` gives:
///   publish()         send the history and bookmarks now
/// A change is published before its "ok", so a remote client that hears the
/// answer has the data that shows it.
function carryOut(req, store, env, answer) {
    var kind = req.id ? store.nodeKind(req.id) : ""
    // "" is the top level, the root, which remote clients are not sent.
    var folder = req.folderId ? (store.nodeKind(req.folderId) === "folder" ? req.folderId : null) : store.rootId
    var done
    switch (req.op) {
    case "addBookmark":
        if (folder === null) return answer("gone")
        done = store.addBookmark(req.url, req.text, folder) !== ""
        break
    case "removeBookmark":
        // Every bookmark of that address goes, as the store's addressForm
        // compares them.
        if (store.removeBookmark(req.url) === 0) return answer("gone")
        done = true
        break
    case "rename":
        if (kind === "") return answer("gone")
        done = kind === "folder" ? store.renameFolder(req.id, req.text)
                                 : store.editBookmark(req.id, req.text, store.bookmarkUrl(req.id))
        break
    case "addFolder":
        if (folder === null) return answer("gone")
        done = store.addFolder(req.text, folder) !== ""
        break
    case "delete":
        if (kind === "") return answer("gone")
        done = kind === "folder" ? store.deleteFolder(req.id) : store.deleteBookmark(req.id)
        break
    case "move":
        if (kind === "" || folder === null) return answer("gone")
        if (kind === "folder" && (folder === req.id || store.holds(req.id, folder))) return answer("gone")
        done = store.moveNode(req.id, folder, req.index >= 0 ? req.index : undefined)
        break
    default:
        return answer("unknown")
    }
    if (done) env.publish()
    answer(done ? "ok" : "failed")
}
