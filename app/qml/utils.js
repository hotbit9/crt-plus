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

.pragma library
function clamp(x, min, max) {
    if (x <= min)
        return min;
    if (x >= max)
        return max;
    return x;
}

function lint(a, b, t) {
    return (1 - t) * a + (t) * b;
}

function mix(c1, c2, alpha) {
    return Qt.rgba(c1.r * (1 - alpha) + c2.r * alpha,
                   c1.g * (1 - alpha) + c2.g * alpha,
                   c1.b * (1 - alpha) + c2.b * alpha,
                   c1.a * (1 - alpha) + c2.a * alpha)
}

// An sRGB channel, 0 to 1, in linear light (IEC 61966-2-1, whose knee is
// 0.04045; WCAG 2's older 0.03928 gives the same for every 8-bit channel).
function linear(v) {
    return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
}

// WCAG's relative luminance of a color, 0 for black to 1 for white.
function luminance(c) {
    return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b);
}

// WCAG's contrast ratio of two colors, 1 to 21.
function contrast(a, b) {
    var la = luminance(a), lb = luminance(b);
    return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
}

// A profile's font color brought toward white by its saturation, "#rrggbb",
// as the settings keep it (ProfileSettings', ApplicationSettings'
// saturatedColor): a string, so that a color worked out from it here is the
// same to the last bit.
function saturatedColor(fontColor, saturation) {
    return String(mix(strToColor(fontColor), strToColor("#FFFFFF"), saturation * 0.5));
}

// `from` brought most of the way to `to` by a profile's contrast setting: its
// text is its background so brought to its saturated color, its background
// that color so brought to its background ("#rrggbb" both).
function contrasted(from, to, contrastSetting) {
    return mix(strToColor(from), strToColor(to), 0.7 + contrastSetting * 0.3);
}

function sum(c1, c2) {
    let result = Qt.rgba(
        clamp(c1.r + c2.r, 0, 1),
        clamp(c1.g + c2.g, 0, 1),
        clamp(c1.b + c2.b, 0, 1),
        clamp(c1.a + c2.a, 0, 1)
    );
    return result
}

function scaleColor(c1, value) {
    return Qt.rgba(
        clamp(c1.r * value, 0, 1),
        clamp(c1.g * value, 0, 1),
        clamp(c1.b * value, 0, 1),
        clamp(c1.a, 0, 1)
    );
}

function smoothstep(min, max, value) {
    let x = Math.max(0, Math.min(1, (value - min) / (max - min)));
    return x * x * (3 - 2 * x);
}

// A color's luma (ITU-R BT.601), from 0 for black to 1 for white.
function luma(c) {
    return c.r * 0.299 + c.g * 0.587 + c.b * 0.114;
}

// Whether a color is a dark one, by its luma: light text and glyphs go on it.
function isDark(c) {
    return luma(c) < 0.5;
}

// How long a tab chosen in the tab sidebar or on the tab strip takes to fade
// in over the one before it (TerminalTabs), and the dim of the panes that the
// choice leaves unfocused with it (SplitPane), in ms.
var tabFadeDuration = 180;

// How long the tab sidebar's motions take, in ms: its slide in or out
// (SidebarSlide), a card growing to show all its lines or folding back, and a
// split tab's pane cards growing in under it or folding away (TabSidebar).
var sidebarMotionDuration = 200;

// How long a split tab's pane takes to expand over the panes beside it or the
// whole tab, to go back to its place, or to go from one to the other
// (SplitPane), in ms.
var paneExpandDuration = 200;

// How long a new pane takes to slide in beside the one split, and a pane
// to grow over the room of one closed beside it (SplitPane), in ms: as long
// as an expand.
var paneSlideDuration = paneExpandDuration;

// How often, in ms, the keys held are looked at where no key event comes
// (fileIO.isOptionPressed, isCommandPressed): over a pane's header or the tab
// sidebar while a terminal has the keyboard, and while the terminal's menu is
// open.
var modifierPollInterval = 80;

// The keys held for a step of a split pane's expansion, as bits (SplitPane's
// paneHeaderMouse.stepKeys): Option, Command, or both.
var expandStepOption = 1;
var expandStepCommand = 2;
var expandStepBoth = expandStepOption | expandStepCommand;

// How faint a control is drawn while it can do nothing: a browser pane's
// toolbar button, a pane's expand glyph (SplitPane).
var disabledOpacity = 0.3;

// How much a glyph of a pane's header grows while the pointer is over it: a
// small one, and one in a toolbar button's round spot, which it stays inside.
var headerGlyphHoverScale = 1.45;
var toolbarGlyphHoverScale = 1.25;

// A browser pane's page zoom in percent, as Zoom In and Zoom Out step it:
// Safari's steps (SplitPane's browserComponent zoomBy). From a zoom between
// two, as Settings > Web > Page Zoom's 67 or 110, the next one either way.
var browserZoomSteps = [50, 75, 85, 100, 115, 125, 150, 175, 200, 250, 300];

// A file pane's text background (FilePaneView.backgroundChoice): its name,
// in Settings > Editor and the header's menu (TerminalTabs fileBackgroundMenu),
// and the symbol its header button shows (SplitPane fileBackgroundButton).
var fileBackgroundKeys = ["profile", "dark", "light", "auto", "custom"];
var fileBackgrounds = {
    "profile": { name: "Profile", symbol: "paintbrush" },
    "dark": { name: "Dark", symbol: "moon" },
    "light": { name: "Light", symbol: "sun.max" },
    "auto": { name: "Auto", symbol: "circle.lefthalf.filled" },
    "custom": { name: "Custom", symbol: "paintpalette" }
};

// The marks drawn before a git branch, by where its repository is hosted
// (the app's GitBranch::hostOfUrl): an SVG path, the size of the square it
// is drawn in, and its name for VoiceOver. GitHub's mark and Bitbucket's,
// and for any other host a branch (GitHub's Octicons). GitHostIcon draws one.
var gitHostIcons = {
    "github": { size: 16, name: "GitHub", path: "M8 0c4.42 0 8 3.58 8 8a8.013 8.013 0 0 1-5.45 7.59c-.4.08-.55-.17-.55-.38 0-.27.01-1.13.01-2.2 0-.75-.25-1.23-.54-1.48 1.78-.2 3.65-.88 3.65-3.95 0-.88-.31-1.59-.82-2.15.08-.2.36-1.02-.08-2.12 0 0-.67-.22-2.2.82-.64-.18-1.32-.27-2-.27-.68 0-1.36.09-2 .27-1.53-1.03-2.2-.82-2.2-.82-.44 1.1-.16 1.92-.08 2.12-.51.56-.82 1.28-.82 2.15 0 3.06 1.86 3.75 3.64 3.95-.23.2-.44.55-.51 1.07-.46.21-1.61.55-2.33-.66-.15-.24-.6-.83-1.23-.82-.67.01-.27.38.01.53.34.19.73.9.82 1.13.16.45.68 1.31 2.69.94 0 .67.01 1.3.01 1.49 0 .21-.15.45-.55.38A7.995 7.995 0 0 1 0 8c0-4.42 3.58-8 8-8Z" },
    "bitbucket": { size: 24, name: "Bitbucket", path: "M.778 1.213a.768.768 0 0 0-.768.892l3.263 19.81c.084.5.515.868 1.022.873H19.95a.772.772 0 0 0 .77-.646l3.27-20.03a.768.768 0 0 0-.768-.891zM14.52 15.53H9.522L8.17 8.466h7.561z" },
    "git": { size: 16, name: "Git", path: "M9.5 3.25a2.25 2.25 0 1 1 3 2.122V6A2.5 2.5 0 0 1 10 8.5H6a1 1 0 0 0-1 1v1.128a2.251 2.251 0 1 1-1.5 0V5.372a2.25 2.25 0 1 1 1.5 0v1.836A2.493 2.493 0 0 1 6 7h4a1 1 0 0 0 1-1v-.628A2.25 2.25 0 0 1 9.5 3.25Zm-6 0a.75.75 0 1 0 1.5 0 .75.75 0 0 0-1.5 0Zm8.25-.75a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5ZM4.25 12a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5Z" }
};

// A profile's Frame Size and Shininess settings (0 to 1) as the frame
// shaders take them.
function frameSizeFromSetting(size) {
    return size * 0.075;
}

function frameShininessFromSetting(shininess) {
    return shininess * 0.5;
}

// A profile's Screen Radius setting (0 to 1) as the frame shader takes it, in
// pixels; and the setting, clamped to its range, that gives `pixels`: a
// frame's corner dragged with Command held (SplitPane's frameCornerDrag).
function screenRadiusFromSetting(radius) {
    return lint(4.0, 120.0, radius);
}

function screenRadiusSetting(pixels) {
    var least = screenRadiusFromSetting(0);
    return clamp((pixels - least) / (screenRadiusFromSetting(1) - least), 0, 1);
}

// The frame's color as TerminalFrame draws it: the frame color itself when
// solid, otherwise mostly the screen's text and background colors,
// darkened, with a little of the frame color, more of it with Ambient Light.
function frameTint(solid, frameColor, fontColor, backgroundColor, ambientLight) {
    if (solid)
        return frameColor;
    return mix(scaleColor(mix(fontColor, backgroundColor, 0.2), 0.2),
               sum(frameColor, Qt.rgba(0.1, 0.1, 0.1, 1.0)),
               0.125 + 0.750 * ambientLight);
}

// The screen frame for a width x height terminal, as the frame shaders and
// correctDistortion() take it: they inset the screen by
// f.width * width / (1 + 2 * f.width) on the left and right, and by
// f.height * height / (1 + 2 * f.height) at the top and bottom. One value on both
// axes made the side borders width/height times the top and bottom ones on a wide
// terminal. This gives the left and right borders the thickness a square window's
// had (frameSize * windowScale on a window whose mean side is 1024 / windowScale),
// whatever the shape and size of the pane, and the top and bottom ones topBottom
// times that (1: all four alike). A border never takes more than a quarter of the
// pane's shorter side.
function frameSizePerAxis(frameSize, windowScale, width, height, topBottom) {
    var f = frameSize * windowScale;
    if (!(width > 0) || !(height > 0))
        return Qt.size(f, f);
    var side = frameSideBorder(frameSize, windowScale, width, height);
    function along(length, border) {
        return border / (length - 2 * border);
    }
    return Qt.size(along(width, side), along(height, side * topBottom));
}

// The thickness of that frame's left and right borders, in the terminal's units;
// the top and bottom ones are topBottom times it.
function frameSideBorder(frameSize, windowScale, width, height) {
    var f = frameSize * windowScale;
    return Math.min(1024 * frameSize / (1 + 2 * f), 0.25 * Math.min(width, height));
}

// The frame Size setting (0 to 1) that gives left and right borders `border`
// thick (frameSideBorder, before its cap), clamped to the setting's range: a
// frame's corner dragged (SplitPane's frameCornerDrag).
function frameSettingForSideBorder(border, windowScale) {
    if (!(border > 0))
        return 0;
    var room = 1024 - 2 * border * windowScale;
    if (room <= 0)
        return 1;
    return clamp(border / room / frameSizeFromSetting(1), 0, 1);
}

// That frame shrinks the image less along the longer axis than along the shorter
// one. This is how much more terminal grid the longer axis needs (1 on the shorter
// axis) to draw glyphs at the shorter axis's scale on both axes.
function frameGridScale(frameSize, windowScale, width, height, topBottom) {
    var f = frameSizePerAxis(frameSize, windowScale, width, height, topBottom);
    var most = 1 + 2 * Math.max(f.width, f.height);
    return Qt.size(most / (1 + 2 * f.width), most / (1 + 2 * f.height));
}

// A panel frame's inner corner radius in pixels (Settings > Sidebar > Sidebar
// Frame, Web > Web Frame and Simulator > Simulator Frame, Radius), from its
// setting, 0 to 1 for 0 to 120.
function panelFrameRadius(setting) {
    var t = Number(setting);
    return isFinite(t) ? lint(0, 120, clamp(t, 0, 1)) : 0;
}

// The other way round: the setting, clamped to its range, that gives a
// `pixels` radius.
function panelFrameRadiusSetting(pixels) {
    return clamp(pixels / panelFrameRadius(1), 0, 1);
}

function strToColor(s){
    var r = parseInt(s.substring(1,3), 16) / 256;
    var g = parseInt(s.substring(3,5), 16) / 256;
    var b = parseInt(s.substring(5,7), 16) / 256;
    return Qt.rgba(r, g, b, 1.0);
}

/* Tokenizes a command into program and arguments, taking into account quoted
 * strings and backslashes.
 * Based on GLib's tokenizer, used by Gnome Terminal
 */
function tokenizeCommandLine(s){
    var args = [];
    var currentToken = "";
    var quoteChar = "";
    var escaped = false;
    var nextToken = function() {
        args.push(currentToken);
        currentToken = "";
    }
    var appendToCurrentToken = function(c) {
        currentToken += c;
    }

    for (var i = 0; i < s.length; i++) {

        // char followed by backslash, append literally
        if (escaped) {
            escaped = false;
            appendToCurrentToken(s[i]);

        // char inside quotes, either close or append
        } else if (quoteChar) {
            escaped = s[i] === '\\';
            if (quoteChar === s[i]) {
                quoteChar = "";
                nextToken();
            } else if (!escaped) {
                appendToCurrentToken(s[i]);
            }

        // regular char
        } else {
            escaped = s[i] === '\\';
            switch (s[i]) {
            case '\\':
                // begin escape
                break;
            case '\n':
                // newlines always delimits
                nextToken();
                break;
            case ' ':
            case '\t':
                // delimit on new whitespace
                if (currentToken) {
                    nextToken();
                }
                break;
            case '\'':
            case '"':
                // begin quoted section
                quoteChar = s[i];
                break;
            default:
                appendToCurrentToken(s[i]);
            }
        }
    }

    // ignore last token if broken quotes/backslash
    if (currentToken && !escaped && !quoteChar) {
        nextToken();
    }

    return args;
}

/* The flags that start `shell` as an interactive login shell. csh and tcsh
 * take -l only as their one and only flag, and refuse -i -l; on a terminal
 * they are interactive without -i.
 */
function loginShellFlags(shell) {
    var name = String(shell || "").replace(/^.*\//, "");
    return (name === "csh" || name === "tcsh") ? ["-l"] : ["-i", "-l"];
}

/* The search engines a browser pane's address field can search with
 * (Settings > Web > Search Engine), by key, in the order offered: each one's
 * name and the address its query is appended to.
 */
var searchEngineKeys = ["duckduckgo", "google", "brave", "bing"];
var searchEngines = {
    "duckduckgo": { name: "DuckDuckGo", url: "https://duckduckgo.com/?q=" },
    "google": { name: "Google", url: "https://www.google.com/search?q=" },
    "brave": { name: "Brave Search", url: "https://search.brave.com/search?q=" },
    "bing": { name: "Bing", url: "https://www.bing.com/search?q=" }
};

/* A browser pane's address for `text` as the person typed it, in its address
 * field or on its start page (BrowserStartPage): as typed when it names its
 * scheme ("https://...", "file:///...", "about:blank"); otherwise http:// for this
 * computer or an IP address ("localhost:3000", "192.168.1.5:8080",
 * "[::1]:5173"), where development servers seldom have a certificate, and
 * https:// for any other host. "" for nothing.
 * Given `searchEngine` (a key of searchEngines), text that names no address
 * is searched for there instead: words with a space between them, or a single
 * word with no dot, colon or slash that is not "localhost" ("hello").
 */
function browserUrl(text, searchEngine) {
    var s = String(text || "").trim();
    if (s === "") return "";
    // A scheme is a word and a colon not followed by a port: "localhost:3000"
    // is a host and its port.
    if (/^[a-z][a-z0-9+.-]*:(?!\d|$)/i.test(s)) return s;
    var engine = searchEngine && searchEngines.hasOwnProperty(searchEngine) ? searchEngines[searchEngine] : null;
    if (engine && (/\s/.test(s) || (!/[.:\/\[]/.test(s) && s.toLowerCase() !== "localhost")))
        return engine.url + encodeURIComponent(s);
    return (isLocalHost(urlHost("http://" + s)) ? "http://" : "https://") + s;
}

/* Whether `text` can be Settings > Web > Home Page: nothing, or an address
 * as browserUrl takes one without a search engine. Words with a space
 * between them are no address.
 */
function browserHomePageValid(text) {
    return !/\s/.test(String(text || "").trim());
}

/* The host `url` names, in lower case: "example.com" for
 * "https://me@Example.com:8080/a", "[::1]" for "http://[::1]:3000"; "" when
 * it names none.
 */
function urlHost(url) {
    var m = /^[a-z][a-z0-9+.-]*:\/\/(?:[^@\/?#]*@)?(\[[^\]\/?#]*\]|[^:\/?#]*)/i.exec(String(url || ""));
    return m ? m[1].toLowerCase() : "";
}

/* A git remote's `url` taken apart, for gitRemoteName and gitRepoName:
 * { host, path }. The host in lower case, without a user, password or port;
 * "" for a remote on this computer, a path or a file:// url. The path
 * without a query or fragment, "/" at its end or ".git". A remote helper's
 * "<transport>::<address>" is read as its address, the transport's name
 * being what git allows one (is_urlschemechar in its url.c).
 */
function gitRemote(url) {
    var u = String(url || "").trim().replace(/^[a-z0-9][a-z0-9+.-]*::/i, ""), host = "", path = u;
    var scheme = /^([a-z][a-z0-9+.-]*):\/\//i.exec(u);
    if (scheme) {
        var rest = u.substring(scheme[0].length).replace(/[?#].*$/, "");
        var slash = rest.indexOf("/");
        var authority = slash < 0 ? rest : rest.substring(0, slash);
        path = slash < 0 ? "" : rest.substring(slash);
        if (scheme[1].toLowerCase() !== "file")
            host = authority.substring(authority.lastIndexOf("@") + 1).replace(/:\d*$/, "");
    } else {
        // scp-like: [user@]host:path, a colon before any slash.
        var colon = u.indexOf(":"), firstSlash = u.indexOf("/");
        if (colon > 0 && (firstSlash < 0 || colon < firstSlash)) {
            host = u.substring(u.lastIndexOf("@", colon) + 1, colon);
            path = u.substring(colon + 1);
        }
    }
    return { host: host.toLowerCase(), path: path.replace(/\/+$/, "").replace(/\.git$/i, "") };
}

/* The repository a git remote's `url` names, as "host/owner/name", as the
 * Dashboard's details show it: "github.com/o/n" for "git@github.com:o/n.git"
 * and for "https://me:pw@GitHub.com:443/o/n/?x#y"; a remote on this computer
 * as its path; "" for none.
 */
function gitRemoteName(url) {
    var remote = gitRemote(url);
    if (remote.host === "") return remote.path;
    var path = remote.path.replace(/^\/+/, "");
    return remote.host + (path !== "" ? "/" + path : "");
}

/* The same repository as "owner/name", as a pane's header shows it: the last
 * two parts of its path, "o/n" for both of those; "" for none.
 */
function gitRepoName(url) {
    return gitRemote(url).path.split("/").filter(function(p) { return p !== ""; }).slice(-2).join("/");
}

/* The web page of a branch, from its repository's `remote` url: on GitHub and
 * Bitbucket (`host`, as fileIO.gitHost has it) only, whose pages are known;
 * "" elsewhere.
 */
function gitBranchPage(remote, host, branch) {
    if (!remote || !branch || (host !== "github" && host !== "bitbucket")) return "";
    var m = /^(?:ssh:\/\/)?(?:[^@\/]+@)?([^:\/]+)[:\/](.+?)(?:\.git)?\/?$/.exec(remote.replace(/^https?:\/\//, ""));
    if (!m) return "";
    var base = "https://" + m[1].replace(/:\d+$/, "") + "/" + m[2];
    return base + (host === "github" ? "/tree/" : "/src/") + encodeURI(branch);
}

/* `url` as a browser's address field shows it: without "https://", "www."
 * and a lone trailing "/", "example.com" for "https://www.example.com/".
 */
function shownUrl(url) {
    return String(url || "").replace(/^https:\/\/(www\.)?/i, "").replace(/^([^\/?#]+)\/$/, "$1");
}

/* The app's help (help.html), as nativewebview.mm serves it: its address,
 * which the #fragment of a section or topic may follow. A browser pane shows
 * it; no web page can go to it (nativewebview.h).
 */
var helpUrl = "crtplus://help/";
function isHelpUrl(url) {
    return String(url || "").replace(/#.*$/, "") === helpUrl;
}

/* The page at `url` as a pane's address field, its card in the tab sidebar and
 * the Dashboard's name it: the bookmarks manager (`bookmarks`) and the help by
 * their names, any other by its address (shownUrl).
 */
function pageLabel(url, bookmarks) {
    return bookmarks ? qsTr("Bookmarks") : isHelpUrl(url) ? qsTr("CRT Plus Help") : shownUrl(url);
}

/* The port `url` names, 0 when it names none. */
function urlPort(url) {
    var m = /^[a-z][a-z0-9+.-]*:\/\/(?:[^@\/?#]*@)?(?:\[[^\]\/?#]*\]|[^:\/?#]*):(\d+)/i.exec(String(url || ""));
    return m ? parseInt(m[1], 10) : 0;
}

/* Whether `host` (urlHost) is this computer or an IP address: the hosts
 * browserUrl gives http://.
 */
function isLocalHost(host) {
    return host === "localhost" || /^\d{1,3}(\.\d{1,3}){3}$/.test(host) || host.charAt(0) === "[";
}

/* The file:// URL of `absPath`, an absolute path, each part percent-encoded,
 * so that spaces, #, ? and % reach macOS intact.
 */
function localFileUrl(absPath) {
    return "file://" + String(absPath).split("/").map(encodeURIComponent).join("/");
}

/* The simulated device the window bar's simulator button opens, from
 * `devices` (SimulatorDevices.devices, sorted by os, then name): `lastUdid`,
 * the one shown last, while it is there; else the first booted one; else, of
 * the handheld ones on the newest system, the first; else none, "".
 */
function pickSimulatorDevice(devices, lastUdid) {
    var list = devices || [];
    var i;
    if (lastUdid) {
        for (i = 0; i < list.length; i++)
            if (list[i].udid === lastUdid) return lastUdid;
    }
    for (i = 0; i < list.length; i++)
        if (list[i].booted) return list[i].udid;
    var newest = null;
    for (i = 0; i < list.length; i++)
        if (list[i].handheld) newest = list[i].os;
    for (i = 0; i < list.length; i++)
        if (list[i].handheld && list[i].os === newest) return list[i].udid;
    return "";
}

/* The width of a screen of `size` to its height, 0 before it is known.
 */
function shapeOf(size) { return size.height > 0 ? size.width / size.height : 0; }

/* The Android virtual device a pane made with none shows, from `devices`
 * (AndroidEmulators.devices): `last`, the one shown last, while it is there;
 * else the first one an emulator runs; else the first; else none, "".
 */
function pickAndroidDevice(devices, last) {
    var list = devices || [];
    var i;
    if (last) {
        for (i = 0; i < list.length; i++)
            if (list[i].name === last) return last;
    }
    for (i = 0; i < list.length; i++)
        if (list[i].running) return list[i].name;
    return list.length > 0 ? list[0].name : "";
}
