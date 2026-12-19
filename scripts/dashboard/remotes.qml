// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// How a git remote's url is named, read once (Utils.gitRemote) for both
// places that show it: "host/owner/name" in the Dashboard's details
// (Utils.gitRemoteName), "owner/name" in a pane's header (Utils.gitRepoName).
// No user, password, port, query or fragment of the url in either.
import QtQuick
import "../move-tab"
import "../../app/qml/utils.js" as Utils
Driver {
    /// Both names of `url`, as "Dashboard | pane header".
    function names(url) { return Utils.gitRemoteName(url) + " | " + Utils.gitRepoName(url) }
    steps: [
        function() {
            same(names("https://github.com/owner/name.git"), "github.com/owner/name | owner/name", "https")
            same(names("https://me:secret@GitHub.com:443/owner/name.git/?ref=main#readme"), "github.com/owner/name | owner/name",
                 "https with a user, password, port, query, fragment and a / after .git")
            same(names("git@github.com:owner/name.git"), "github.com/owner/name | owner/name", "ssh, scp-like")
            same(names("Example.com:team/sub/name"), "example.com/team/sub/name | sub/name", "scp-like with no user, in a subgroup: the header has the last two parts")
            same(names("ssh://git@example.com:2222/owner/name.git"), "example.com/owner/name | owner/name", "ssh:// with a user and port")
            same(names("ssh://git@[::1]:22/owner/name"), "[::1]/owner/name | owner/name", "ssh:// to an IPv6 address")
            same(names("https://example.com/Owner/Name.GIT"), "example.com/Owner/Name | Owner/Name", ".git in capitals")
            same(names("persistent-https::https://me@example.com/owner/name.git"), "example.com/owner/name | owner/name",
                 "a remote helper's <transport>::<address>, by its address")
        },
        function() {
            same(names("file:///Users/me/repos/name.git"), "/Users/me/repos/name | repos/name", "a file:// url: its path, no host")
            same(names("/Users/me/repos/name/"), "/Users/me/repos/name | repos/name", "a path")
            same(names("https://example.com"), "example.com | ", "a host and no path: no owner/name")
            same(names("git@example.com:"), "example.com | ", "scp-like with no path")
            same(names("https://"), " | ", "a scheme and nothing else")
            same(names(""), " | ", "nothing")
            same(names(undefined), " | ", "no url")
        }
    ]
}
