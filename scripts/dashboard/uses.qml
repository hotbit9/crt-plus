// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// What an AI tool uses that no pane shows (AiUses): the web, a git server,
// this Mac's files, a device, read from its transcript as an action starts and ends, a command
// that only names a program being none. Then its cards in the Dashboard, each
// beside the session's with dots both ways, in both views: over no other
// card, nothing moving as they come, one of a kind for all of it, and gone
// 5 s after the last ended; its service's while it works but for an action of
// its own that goes on; none once the tool rests, but for a shell its footer
// says it left running, until the footer no longer does. Its AI tool is
// ai-standin.zsh. Drawn into PICTURES, when set. cocoa only.
import QtQuick
DashboardDriver {
    id: t
    patience: 28000
    readonly property string shellsId: "5e115e11-2222-4333-8444-0123456789ab"
    readonly property string aiId: "5b1d7c11-2222-4333-8444-0123456789ab"
    /// The sessions the reader is given, each for one of its steps.
    property int file: 0
    readonly property string readId: "5b1d7c11-2222-4333-8444-0123456789a" + file
    readonly property string udid: "0A1B2C3D-1111-4222-8333-444455556666"
    readonly property string pictures: probe.env("PICTURES")
    property var ai: null
    property int asked: 900000
    property var got: null
    property int calls: 0
    property string places: ""
    property double ended: 0
    property string pickedBefore: ""

    function write(id, records) {
        probe.run("mkdir -p ~/.claude/projects/-standin; cat >> ~/.claude/projects/-standin/" + id + ".jsonl <<'XXX'\n"
                  + records.map(function(r) { return JSON.stringify(r) }).join("\n") + "\nXXX\n")
    }
    function start(tool, input) {
        return { type: "assistant", cwd: probe.env("HOME") + "/work", timestamp: new Date().toISOString(),
                 message: { role: "assistant", stop_reason: "tool_use", content: [{ type: "tool_use", id: "use" + (++calls), name: tool, input: input }] } }
    }
    function bash(command) { return start("Bash", { command: command }) }
    function end(call) {
        return { type: "user", timestamp: new Date().toISOString(),
                 message: { role: "user", content: [{ type: "tool_result", tool_use_id: "use" + call, content: "ok" }] } }
    }
    function read() { got = null; aiUses.read(++asked, [readId]) }
    function told() { return got.filter(function(u) { return u.kind !== "" }).map(function(u) { return [u.kind, u.name || u.act, u.detail].join(":") + (u.endedAt ? "." : "") }).join(" ") }
    /// The cards of what is used, and where every other card is.
    function used() { return inPage("return [...document.querySelectorAll('div.use:not(.cloud)')].filter(e => !e.getAnimations().some(a => a.effect.getKeyframes().at(-1).opacity === '0')).map(e => e.textContent).sort().join('|')") }
    /// The service's card, "" for none.
    function cloud() { return inPage("return [...document.querySelectorAll('div.use.cloud')].filter(e => !e.getAnimations().some(a => a.effect.getKeyframes().at(-1).opacity === '0')).map(e => e.textContent).join('|')") }
    function cards() { return inPage("return JSON.stringify([...document.querySelectorAll('#groups .n')].map(e => { const r = e.getBoundingClientRect(); return [e.dataset.id, Math.round(r.x), Math.round(r.y)] }))") }
    function over() {
        return inPage("const r = e => e.getBoundingClientRect(), hit = (a, b) => a.left < b.right && b.left < a.right && a.top < b.bottom && b.top < a.bottom;"
                      + "const u = [...document.querySelectorAll('div.use')], n = [...document.querySelectorAll('#groups .n')];"
                      + "return String(u.filter((e, i) => n.some(c => hit(r(e), r(c))) || u.some((o, j) => j > i && hit(r(e), r(o)))).length)")
    }
    /// How many paths run behind a card of what is used that is not their own.
    function crossed() {
        return inPage("const r = e => e.getBoundingClientRect(), u = [...document.querySelectorAll('div.use')];"
                      + "return String([...document.querySelectorAll('path.wire.use')].filter(p => { const m = p.getScreenCTM(), l = p.getTotalLength();"
                      + "return u.some(e => { const b = r(e); let n = 0; for (let i = 0; i < 20; i++) { const q = p.getPointAtLength(l * i / 20).matrixTransform(m);"
                      + "if (q.x > b.left && q.x < b.right && q.y > b.top && q.y < b.bottom) n++ } return n > 1 }) }).length)")
    }
    function footer(text) { probe.run("printf '%s' '" + text + "' > ~/.claude/standin-" + aiId + ".footer") }
    function resting() { return !dash(a).model.nodes.some(function(n) { return n.kind === "ai" && n.state === "working" }) }
    function picture(name) { if (pictures) check(probe.pictureOfDashboard(a, pictures + "/uses-" + name + ".png"), "a picture: " + name) }

    /// In Finder's place.
    property QtObject finder: QtObject {
        property string shown: ""
        function showInFinder(path) { shown += path }
    }
    property var shells: null
    /// A shell left running as `task`, by the call written last.
    function shellLeft(task, at) {
        return { type: "user", timestamp: new Date(at || Date.now()).toISOString(), message: { role: "user", content: [{ type: "tool_result", tool_use_id: "use" + calls, content: "" }] },
                 toolUseResult: { stdout: "", stderr: "", backgroundTaskId: task } }
    }
    function notice(id, what) { return { type: "queue-operation", operation: "enqueue", timestamp: new Date().toISOString(), content: "<task-notification>\n<task-id>" + id + "</task-id>\n" + what + "\n</task-notification>" } }
    property string wanted: ""
    function readShells() { shells = null; aiUses.readShells(++asked, shellsId) }
    Connections { target: aiUses; function onShellsRead(requestId, read) { if (requestId === t.asked) t.shells = read } }
    Connections { target: aiUses; function onUsesRead(requestId, uses) { if (requestId === t.asked) t.got = uses[t.readId] } }

    function pickedCard() { return inPage("return [...document.querySelectorAll('.n.picked')].map(e => e.dataset.id).join()") }

    steps: [
        function() { a = app.windows[0]; a.width = 1200; a.height = 760; probe.activate(a); until(function() { return ready(a, 0) }, "the first shell") },
        // ---- the reader
        function() {
            probe.run("mkdir -p ~/Library/Developer/CoreSimulator/Devices/" + udid + " && plutil -create xml1 ~/Library/Developer/CoreSimulator/Devices/" + udid
                      + "/device.plist && plutil -insert name -string 'iPhone Test' ~/Library/Developer/CoreSimulator/Devices/" + udid + "/device.plist")
            write(readId, [start("WebSearch", { query: "nostromo  crew" }), start("WebFetch", { url: "https://me:secret@example.com/a?token=1" }),
                           start("Grep", { pattern: "foo" }), start("Read", { file_path: "/tmp/x y.txt" }),
                           start("Edit", { file_path: "/tmp/a.qml", old_string: "1" }), start("Write", { file_path: "/tmp/b.js" }),
                           start("NotebookEdit", { notebook_path: "/tmp/c.ipynb" }), end(1)])
            read()
            until(function() { return got !== null }, "read")
        },
        function() {
            same(told(), "web::nostromo crew. web::example.com files::foo files:read:x y.txt files:write:a.qml files:write:b.js files:write:c.ipynb",
                 "a search ended, a page being read by its site alone, files searched, one read and three written by their names")
            write(readId, [{ type: "user", timestamp: new Date().toISOString(), message: { role: "user", content: "next" } }])
            read()
            until(function() { return got !== null }, "read again")
        },
        function() {
            same(got.filter(function(u) { return u.endedAt === 0 }).length, 0, "another prompt ends what was left going on")
            file++
            write(readId, [bash("cd /x && grep -rn foo ."), bash("ls | grep foo"), bash("git commit -m 'adb and grep it'"), bash("cat > a <<'EOF'\nadb devices\ncurl https://a.b\nEOF"),
                           bash("find . -name x | head"), bash("echo adb"), bash("ls | xargs grep foo")])
            read()
            until(function() { return got !== null }, "commands read")
        },
        function() {
            same(told(), "files:: files:write:a files:: files::", "files searched by three commands of seven, one written: a pipe's filter and words that only name a program are none")
            file++
            write(readId, [bash("cat a/b.txt"), bash("cd /x && sed -n '1,20p' \"a b/c d.qml\" | head -5"), bash("tail -n 20 $S/run.log; echo \"> no\""),
                           bash("sed -i '' 's/a > b/c/' x/y.css"), bash("make -j8 > out/make.log 2>&1"), bash("cat <<'EOF' >> n.md\ncat z.txt\nEOF"),
                           bash("ls 2> err.txt >/dev/null"), bash("ls | head -20"), bash("ls | sed 's/a/b/' | cat"), bash("cat *.txt"), bash("cat $F"),
                           bash("X=$(cat v.txt); echo $X"), bash("grep -n foo app/main.cpp"), bash("grep -rn foo ."), bash("echo a | tee t.txt"), bash("make 2>&1 # > c"),
                           bash("cat < in.txt"), bash("cat 'left open")])
            read()
            until(function() { return got !== null }, "files read")
        },
        function() {
            same(told(), "files:read:b.txt files:read:c d.qml files:read:run.log files:write:y.css files:write:make.log files:write:n.md files:read:v.txt files::main.cpp files:: files:write:t.txt files:read:left open",
                 "the file a command reads, writes or searches; none for a pipe's filter, the errors, a pattern or a variable")
            same(got.filter(function(u) { return u.detail !== "" }).slice(0, 5).map(function(u) { return u.folder }).join("|"), "~/work/a|/x/a b|$S|~/work/x|~/work/out",
                 "each file's folder, from where the command runs or goes to")
            same(got.filter(function(u) { return u.detail !== "" }).slice(0, 5).map(function(u) { return u.path }).join("|"),
                 ["/work/a/b.txt", "|/x/a b/c d.qml||", "/work/x/y.css|", "/work/out/make.log"].map(function(p) { return p[0] === "/" ? probe.env("HOME") + p : p }).join(""), "each file's path, none where only the shell can tell")
            file++
            write(readId, [bash("xcrun simctl io " + udid + " screenshot a.png"), bash("xcrun devicectl list devices"), bash("adb -s x shell ls"),
                           bash("xcrun simctl launch " + udid.toLowerCase() + " a.b"), bash("xcodebuild -scheme A -destination 'platform=iOS Simulator,name=iPad Pro' build"),
                           bash("xcodebuild -scheme A -destination 'generic/platform=iOS' build"), bash("xcodebuild -scheme A -destination 'platform=macOS' build"),
                           bash("curl -s https://u:p@example.com/a"), bash("curl http://localhost:80/"), bash("simctl boot x")])
            read()
            until(function() { return got !== null }, "devices read")
        },
        function() {
            same(told(), "device:iPhone Test: device:iPhone or iPad: device:Android: device:iPhone Test: device:iPad Pro: web::example.com device::",
                 "devices by their names, a build for any device or this Mac none, a site, not this Mac's own")
            // A repository made by hand: no git runs, and no server is asked.
            probe.run("mkdir -p ~/work/repo/.git ~/work/here/.git; for r in repo here; do echo 'ref: refs/heads/main' > ~/work/$r/.git/HEAD; done; "
                      + "printf '[remote \"origin\"]\n\turl = https://me:secret@github.com/owner/name.git\n[remote \"own\"]\n\turl = ssh://git@git.example.com:2222/srv/git/site.git\n' > ~/work/repo/.git/config; "
                      + "printf '[remote \"origin\"]\n\turl = /srv/other\n' > ~/work/here/.git/config")
            file++
            write(readId, [bash("cd repo && git add -A && git commit -m 'git push' && git push origin main"), bash("A=\"$(b c)\" git -C ~/work/repo push own main"),
                           bash("git -C repo pull --rebase | tail -3"), bash("git clone --depth 1 git@bitbucket.org:a/b.git /tmp/b"), bash("git fetch https://u:p@gitlab.com/g/s/p.git"),
                           bash("cd $X && git fetch"), bash("git -C here push"), bash("git clone /srv/a /tmp/a"), bash("git -C repo status; git -C repo log origin/main"), bash("echo git push"),
                           bash("gh pr view 12 --json title"), bash("gh api repos/a/b"), bash("gh --version"), bash("curl -sL https://github.com/a/b/raw/x?token=1"),
                           start("WebFetch", { url: "https://github.com/a/b/issues/3" })])
            read()
            until(function() { return got !== null }, "git servers read")
        },
        function() {
            same(told(), "git:GitHub:push owner/name git:git.example.com:push git/site git:GitHub:pull owner/name git:Bitbucket:clone a/b git:GitLab:fetch s/p git::fetch"
                         + " git:GitHub:pr view git:GitHub:api git:GitHub:a/b git:GitHub:a/b",
                 "git servers by the remote asked, no user or password told, one unknown without a name; none for a remote on this Mac or a command that asks none")
        },
        // ---- the shells left running
        function() { readShells(); until(function() { return shells !== null }, "read with no transcript") },
        function() {
            same(shells.length, 0, "none")
            probe.run("mkdir -p ~/.claude/sessions; echo '{\"sessionId\":\"" + shellsId + "\",\"startedAt\":" + (Date.now() - 60000) + "}' > ~/.claude/sessions/1.json")
            write(shellsId, [start("Bash", { command: "old" }), shellLeft("b0", Date.now() - 120000),
                             start("Bash", { command: "make", description: "Build  the app" }), shellLeft("b1"),
                             start("Bash", { command: "\nserve .\nsecond line" }), shellLeft("b2"),
                             start("Bash", { command: "a", description: "Ended" }), shellLeft("b3"), notice("b3", "<status>completed</status>"),
                             start("Bash", { command: "b", description: "Stopped" }), shellLeft("b4"),
                             { type: "user", timestamp: new Date().toISOString(), message: { role: "user", content: [] }, toolUseResult: { message: "Successfully stopped task: b4 (b)", task_id: "b4", task_type: "local_bash" } },
                             notice("b1", "<event>a line</event>")])
            readShells()
            until(function() { return shells !== null }, "read")
        },
        function() {
            same(shells.join(" | "), "Build the app | serve .", "what each does, or its first line; not one that ended, was stopped, or went with the tool that ran it before")
            // More, each with no description: what it does past what makes ready for it.
            var commands = [
                ["cd \"/a b/c\"; bash build.sh | grep x", "bash build.sh | grep x"],
                ["cd /a\\ b && S='/tmp/a b'; export PATH=\"$S:$PATH\"\n\n# the page\nset -euo pipefail\nserve .\nmore", "serve ."],
                ["D=$(ls -t | head -1) N=2; make", "make"],
                ["N=2 make -j; ls", "N=2 make -j; ls"],
                ["cdx /a; ls", "cdx /a; ls"],
                ["(cd /a && ls)", "(cd /a && ls)"],
                ["cd /a", "cd /a"]]
            wanted = shells.concat(commands.map(function(c) { return c[1] })).join(" | ")
            var records = []
            commands.forEach(function(c, i) { records.push(start("Bash", { command: c[0] }), shellLeft("c" + i)) })
            write(shellsId, records)
            readShells()
            until(function() { return shells !== null }, "read again")
        },
        function() { same(shells.join(" | "), wanted, "a command's first part that does something") },
        // ---- its cards
        function() {
            ai = leaves(a, 0)[0]
            type(ai, "ARGV0=claude zsh -f '" + probe.env("MOVETAB_HERE") + "/ai-standin.zsh' " + aiId + " 26000 100\n")
            until(function() { return ai.terminal.aiRunning && ai.terminal.aiSession && ai.terminal.aiSession.sessionId === aiId }, "an AI tool, its session found")
        },
        function() { tabsOf(a).addTab(); until(function() { return a.tabCount === 2 && ready(a, 1) }, "another tab") },
        function() {
            // names that stay: a tab named by its tool's title is laid out
            // again as that changes
            tabsOf(a).tabsModel.setProperty(0, "customTitle", "Lead")
            tabsOf(a).tabsModel.setProperty(1, "customTitle", "Other")
            tabsOf(a).selectTabFaded(0)
            button(a).clicked()
            until(function() { return dash(a) && dash(a).shown && inPage("return document.querySelectorAll('#groups .n').length") > 0 }, "the Dashboard")
        },
        function() { tabsOf(a).showDashboardView("all"); type(ai, "ponder\n"); until(function() { return dash(a).model.nodes.some(function(n) { return n.state === "working" && n.kind === "ai" }) }, "at work") },
        function() { until(function() { return inPage("return String([...document.querySelectorAll('#groups h3 b')].filter(e => e.textContent.indexOf(' — ') > 0).length)") === "2" }, "both tabs' headings, their folders in them") },
        function() { pause(900) },
        function() {
            same(used(), "", "nothing used")
            same(cloud(), "Claude", "at work, it asks its service")
            check(Number(inPage("const u = document.querySelector('div.use.cloud').getBoundingClientRect(), n = document.querySelector('#groups .n.ai'), c = n.getBoundingClientRect();"
                                + "return Math.max(u.top - c.bottom, c.top - u.bottom, u.left - c.right, c.left - u.right)")) >= 50, "its card clear of the session's")
            same(dash(a).model.nodes.filter(function(n) { return n.claudeSession !== undefined }).length, 0, "its session's id not told the page")
            places = cards()
            same(JSON.parse(places).length >= 2, true, "both sessions' cards read")
            calls = 100
            write(aiId, [start("WebSearch", { query: "nostromo crew" }), bash("grep -rn foo ."), bash("adb devices"), bash("git push git@github.com:owner/name.git main")])
            until(function() { return used() !== "" }, "used")
        },
        function() { pause(1500) },
        function() {
            same(used(), "Android|Files|GitHubpush owner/name|Webnostromo crew", "a card of each")
            same(cloud(), "Claude", "its service's still there")
            same(cards(), places, "no other card moved")
            same(over(), "0", "and none is over another")
            same(crossed(), "0", "nor on another's path")
            same(inPage("return String(document.querySelectorAll('path.wire.use').length)"), "5", "a path to each, its service's too")
            check(Number(inPage("return String(new Set([...document.querySelectorAll('#wires circle')].map(c => c.getAttribute('fill'))).size)")) === 2, "dots both ways")
            check(inPage("return document.querySelector('div.use.web').getAttribute('aria-label')").indexOf(" uses Web: nostromo crew") > 0, "said by VoiceOver")
            picture("all")
            write(aiId, [end(101), start("WebFetch", { url: "https://example.com/x" })])
            until(function() { return used().indexOf("Webexample.com") >= 0 }, "the web's next")
        },
        function() {
            same(used(), "Android|Files|GitHubpush owner/name|Webexample.com", "the same card, for all of a kind")
            tabsOf(a).showDashboardView(tabsOf(a).tabsModel.get(0).tabUuid)
            pause(1200)
        },
        function() {
            same(used(), "Android|Files|GitHubpush owner/name|Webexample.com", "in the tab's view too")
            same(inPage("const y = document.querySelector('.n.you'), r = document.createRange(); r.selectNodeContents(y); const t = r.getBoundingClientRect(), b = y.getBoundingClientRect();"
                        + "return String(Math.abs(t.left + t.right - b.left - b.right) < 3 && Math.abs(t.top + t.bottom - b.top - b.bottom) < 4)"), "true", "You in the middle of its card")
            same(over(), "0", "none over another")
            same(crossed(), "0", "nor on another's path")
            picture("tab")
            ended = Date.now()
            write(aiId, [end(102), end(103), end(104), end(105)])
            pause(3000)
        },
        function() { same(cloud(), "Claude", "its actions ended, it asks its service again") },
        function() {
            same(used(), "Android|Files|GitHubpush owner/name|Webexample.com", "still there 3 s after")
            until(function() { return used() === "" }, "gone")
        },
        function() {
            check(Date.now() - ended > 4500 && Date.now() - ended < 7500, "5 s after they ended: " + (Date.now() - ended))
            pause(400)
        },
        function() {
            same(inPage("return String(document.querySelectorAll('div.use:not(.cloud)').length)"), "0", "the cards")
            write(aiId, [bash("make")])
            until(function() { return cloud() === "" }, "its service not asked while it only runs a command")
        },
        function() {
            write(aiId, [bash("find / -name x")])
            until(function() { return used() === "Files" }, "used again")
        },
        function() {
            write(aiId, [start("Edit", { file_path: probe.env("HOME") + "/Documents/a project/with a long name/and folders in folders/app/qml/TerminalWindow.qml" })])
            until(function() { return used().indexOf("Writing") === 0 }, "a file written")
        },
        function() { pause(700) },
        function() {
            same(used().replace(/\u200b/g, ""), "WritingTerminalWindow.qml~/Documents/a project/with a long name/and folders in folders/app/qml", "its name and its folder")
            same(inPage("const r = s => document.querySelector('div.use.files ' + s).getBoundingClientRect(); return String([r('span').bottom <= r('small').top + 1, r('b').top < r('span').bottom, r('span').width > 90, document.querySelector('div.use.files').offsetWidth <= 280])"), "true,true,true,true", "the folder on the next line")
            same(over(), "0", "over no other card")
            same(inPage("const s = document.querySelector('div.use.files small'); return String(s.scrollWidth <= s.clientWidth && s.scrollHeight <= s.clientHeight + 1 && s.clientHeight > 20)"), "true", "all of it, on more than one line")
            picture("file")
            dash(a).finder = finder
            click("document.querySelector('div.use.files')")
            pause(120)
        },
        function() { same(finder.shown, "", "a click opens nothing"); var at = middleOf("document.querySelector('div.use.files')"); probe.clickDashboard(a, at[0], at[1], 2); until(function() { return finder.shown !== "" }, "a double click") },
        function() { same(finder.shown, probe.env("HOME") + "/Documents/a project/with a long name/and folders in folders/app/qml/TerminalWindow.qml", "shows the file in Finder"); check(dash(a).isOpen, "and the Dashboard stays") },
        function() { until(function() { return used() === "" }, "gone as the tool rests, its action never ended") },
        // ---- what runs in its background
        function() {
            footer("  ⏵⏵ auto mode on · 1 shell · ↓ to manage")
            type(ai, "quick\n")
            until(function() { return used() !== "" && resting() && cloud() === "" }, "a shell left running, the tool at rest")
        },
        function() { pause(6500) },
        function() {
            same(used(), "Background1 shell", "its card stays while it runs")
            same(over(), "0", "over no other card")
            same(dash(a).model.nodes.filter(function(n) { return n.background !== undefined }).length, 0, "told the page as a use alone")
            picture("background")
            // One short path: its dots, a way each in turn, may not be there at once.
            inPage("window.ways = new Set(); (function look() { for (const c of document.querySelectorAll('#wires circle')) ways.add(c.getAttribute('fill')); requestAnimationFrame(look) })(); return 1")
            until(function() { return inPage("return String(window.ways.size)") === "2" }, "dots both ways")
        },
        function() { click("document.querySelector('#groups .n.ai')"); pause(1200) },
        function() { t.pickedBefore = pickedCard(); check(pickedBefore !== "", "the tool's own card picked"); click("document.querySelector('div.use')"); pause(600) },
        function() { same(pickedCard(), pickedBefore, "a click on the other: still picked"); click("document.getElementById('dx')"); pause(600) },
        function() {
            footer("  ⏵⏵ auto mode on")
            type(ai, "quick\n")
            until(function() { return used() === "" }, "gone as it ends")
        }
    ]
}
