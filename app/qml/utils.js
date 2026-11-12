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

// A colour's luma (ITU-R BT.601), from 0 for black to 1 for white.
function luma(c) {
    return c.r * 0.299 + c.g * 0.587 + c.b * 0.114;
}

// Whether a colour is a dark one, by its luma: light text and glyphs go on it.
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

// A profile's Frame Size and Shininess settings (0 to 1) as the frame
// shaders take them.
function frameSizeFromSetting(size) {
    return size * 0.075;
}

function frameShininessFromSetting(shininess) {
    return shininess * 0.5;
}

// The frame's colour as TerminalFrame draws it: the frame colour itself when
// solid, otherwise mostly the screen's text and background colours,
// darkened, with a little of the frame colour, more of it with Ambient Light.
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

// That frame shrinks the image less along the longer axis than along the shorter
// one. This is how much more terminal grid the longer axis needs (1 on the shorter
// axis) to draw glyphs at the shorter axis's scale on both axes.
function frameGridScale(frameSize, windowScale, width, height, topBottom) {
    var f = frameSizePerAxis(frameSize, windowScale, width, height, topBottom);
    var most = 1 + 2 * Math.max(f.width, f.height);
    return Qt.size(most / (1 + 2 * f.width), most / (1 + 2 * f.height));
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
