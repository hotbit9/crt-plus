// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What files and links dropped put in: the Chat View's prompt box
// takes them as a terminal types them (PreprocessedTerminal's fileDropArea),
// each path and address escaped for a shell and followed by a space, as
// Terminal does: a second drop then starts a new word instead of running on
// from the last path. A picture's path goes to an AI tool escaped so too,
// pasted alone (TerminalContainer.sendPromptParts).
.pragma library

/// A drop's URLs as { files, links }: the paths of its file: URLs, and the
/// addresses of the others.
function split(urls) {
    var files = [], links = []
    for (var i = 0; i < urls.length; i++) {
        var url = urls[i].toString()
        if (/^file:\/\//.test(url))
            files.push(decodeURIComponent(url.replace(/^file:\/\//, "")))
        else
            links.push(url)
    }
    return { files: files, links: links }
}

/// `path` with every character the shell would read specially escaped with a
/// backslash; control characters are dropped, as typed they are keys: one
/// ends the line and runs it, another wipes what is before it.
function escapeShellPath(path) {
    path = path.replace(/[\x00-\x1f\x7f-\x9f]/g, '')
    return path.replace(/[ !"#$&'()*,;<>?\\[\]^`{|}~]/g, '\\$&')
}
