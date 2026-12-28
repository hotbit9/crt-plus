.pragma library
// What an AI tool may do to profiles and to how panes look (MSG_PROFILE_REQ),
// as plain functions: the settings it may give and their ranges, profile
// names, what keeps a profile from being removed, and carryOut, which decides
// a request. Nothing here touches a window, a tab or the profile list itself:
// carryOut asks the app for each change (main.qml's _profileEnv).

var SEPARATOR = "----Custom"
var NAME_MAX = 64
// The daemon enforces the same limit (PROFILE_SETTINGS_MAX in local_protocol.h).
var SETTINGS_MAX_BYTES = 8192
// The longest answer the daemon passes on (PROFILE_TEXT_MAX in local_protocol.h).
var ANSWER_MAX_BYTES = 32768
// The most custom profiles there may be for an AI tool to make another.
var CUSTOM_MAX = 100
// Settings marks the default profile by adding a space and this star
// (U+2605) to its name, so no name may hold it.
var STAR = String.fromCharCode(0x2605)

// They run commands, or steer what the auto-answer reads as a prompt: kept
// as the person set them, never given by an AI.
var FORBIDDEN = ["useCustomCommand", "customCommand", "editorCommand",
                 "remoteEditorCommand", "promptCharacters"]
// What ProfileSettings.qml sets them to before any profile is loaded: the
// value each counts as in a profile that does not hold it (a built-in may
// hold none of them).
var COMMAND_DEFAULTS = { "useCustomCommand": false, "customCommand": "", "editorCommand": "",
                         "remoteEditorCommand": "", "promptCharacters": "$, #, %, >" }

// The sounds Chat View prints with, and those of a prompt sent (PrintingSound
// makes them), in the order Settings lists them.
var PRINTING_SOUNDS = ["computer", "teletype", "dotmatrix", "keys", "beeps", "modem"]
var PROMPT_SOUNDS = ["buzz", "typebar", "chirp", "bell", "burst", "none"]

// The ranges the Settings sliders allow (StyledSlider defaults to 0..1).
// windowOpacity has no control in Settings: its floor keeps a window visible.
var KEYS = {
    "brightness": { type: "number", min: 0, max: 1 },
    "contrast": { type: "number", min: 0, max: 1 },
    "margin": { type: "number", min: 0, max: 1 },
    "screenRadius": { type: "number", min: 0, max: 1 },
    "chromaColor": { type: "number", min: 0, max: 1 },
    "saturationColor": { type: "number", min: 0, max: 1 },
    "frameSize": { type: "number", min: 0, max: 1 },
    "frameShininess": { type: "number", min: 0, max: 1 },
    "bloom": { type: "number", min: 0, max: 1 },
    "burnIn": { type: "number", min: 0, max: 1 },
    "staticNoise": { type: "number", min: 0, max: 1 },
    "jitter": { type: "number", min: 0, max: 1 },
    "glowingLine": { type: "number", min: 0, max: 1 },
    "screenCurvature": { type: "number", min: 0, max: 1 },
    "ambientLight": { type: "number", min: 0, max: 1 },
    "flickering": { type: "number", min: 0, max: 1 },
    "horizontalSync": { type: "number", min: 0, max: 1 },
    "rgbShift": { type: "number", min: 0, max: 1 },
    "frameTopBottom": { type: "number", min: 0.05, max: 1 },
    "fontWidth": { type: "number", min: 0.5, max: 1.5 },
    "lineSpacing": { type: "number", min: 0, max: 1 },
    "fontScaling": { type: "number", min: 0.25, max: 2.5 },
    "windowOpacity": { type: "number", min: 0.3, max: 1 },
    "rasterization": { type: "integer", min: 0, max: 4 },
    "cursorShape": { type: "integer", min: 0, max: 2 },
    // Pixels before the pane header's title while the frame is on; -1 is Auto.
    "paneHeaderTitleSpace": { type: "integer", min: 0, max: 80, autoValue: -1 },
    "fontSource": { type: "integer", min: 0, max: 1 },
    "preserveAnsiColors": { type: "boolean" },
    "highImpedance": { type: "boolean" },
    "blinkingCursor": { type: "boolean" },
    "solidFrameColor": { type: "boolean" },
    "flatFrame": { type: "boolean" },
    // Chat View's printing of new replies, and its sound.
    "slowPrinting": { type: "boolean" },
    "slowPrintingSpeed": { type: "integer", min: 10, max: 400 },
    "slowPrintingLongest": { type: "number", min: 1, max: 30 },
    "printingSound": { type: "boolean" },
    "printingSoundVolume": { type: "number", min: 0, max: 1 },
    "printingSoundName": { type: "choice", of: PRINTING_SOUNDS },
    "promptSound": { type: "choice", of: PROMPT_SOUNDS },
    // What Chat View's Now line says while an AI tool thinks, a line each,
    // and while it compacts; "" for the app's own words.
    "thinkingMessages": { type: "lines", most: 20, longest: 80 },
    "compactingMessage": { type: "lines", most: 1, longest: 80 },
    "backgroundColor": { type: "color" },
    "fontColor": { type: "color" },
    "frameColor": { type: "color" },
    // "" makes the pane header's title follow the font color again.
    "paneHeaderTitleColor": { type: "color", fontColorWhenEmpty: true },
    "fontName": { type: "font" },
    "terminalColorScheme": { type: "scheme" },
    "cursorCharacter": { type: "cursor" }
}

// The color schemes qmltermwidget ships (lib/color-schemes).
var SCHEMES = ["BlackOnLightYellow", "BlackOnRandomLight", "BlackOnWhite",
               "BreezeModified", "CupertinoColor", "DarkPastels", "Falcon",
               "GreenOnBlack", "Linux", "Solarized", "SolarizedLight", "Tango",
               "Ubuntu", "WhiteOnBlack", "cool-retro-term"]

var MODERN_RASTERIZATION = 4
var NO_RASTERIZATION = 0

// What ProfileSettings.loadFromString sets these keys to when a profile does
// not hold them. It leaves every other key as the pane has it.
var LOAD_DEFAULTS = { "terminalColorScheme": "cool-retro-term", "preserveAnsiColors": false,
                      "frameTopBottom": 1.0, "solidFrameColor": false, "flatFrame": false,
                      "paneHeaderTitleColor": "", "paneHeaderTitleSpace": -1,
                      "cursorShape": 0, "cursorCharacter": "",
                      "slowPrinting": false, "slowPrintingSpeed": 60, "slowPrintingLongest": 6,
                      "printingSound": false, "printingSoundVolume": 0.7,
                      "printingSoundName": "computer", "promptSound": "buzz",
                      "thinkingMessages": "", "compactingMessage": "" }

// Those of Chat View: its printing, and what its Now line says.
var CHAT_KEYS = ["slowPrinting", "slowPrintingSpeed", "slowPrintingLongest",
                 "printingSound", "printingSoundVolume", "printingSoundName", "promptSound",
                 "thinkingMessages", "compactingMessage"]

/// The CHAT_KEYS of `look` (a profile's settings, or ApplicationSettings), and
/// LOAD_DEFAULTS' for one it does not hold or holds as another type.
function chatOf(look) {
    var out = {}
    CHAT_KEYS.forEach(function(key) {
        out[key] = typeof look[key] === typeof LOAD_DEFAULTS[key] ? look[key] : LOAD_DEFAULTS[key]
    })
    return out
}

// A surrogate without its other half counts as the 3 bytes of U+FFFD.
function _utf8Bytes(text) {
    var n = 0
    for (var i = 0; i < text.length; i++) {
        var c = text.charCodeAt(i)
        if (c < 0x80) n += 1
        else if (c < 0x800) n += 2
        else if (c >= 0xD800 && c <= 0xDBFF && i + 1 < text.length
                 && text.charCodeAt(i + 1) >= 0xDC00 && text.charCodeAt(i + 1) <= 0xDFFF) { n += 4; i++ }
        else n += 3
    }
    return n
}

function _characters(text) {
    return text.replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, "_").length
}

// Control characters, line and paragraph separators, and the bidirectional
// overrides that make a name read differently from what it is.
// Built from a string: the JS engine ends a regex literal at a \u2028.
var CONTROL = new RegExp("[\\u0000-\\u001F\\u007F-\\u009F\\u2028\\u2029\\u202A-\\u202E\\u2066-\\u2069]")

// Unicode category Cf, the format characters: they draw nothing, or change
// how the text around them reads (zero width space U+200B, soft hyphen
// U+00AD, U+FEFF, U+061C, the tag characters...). The list is Qt 6.10's
// QChar::category, as this JS engine has no \p{Cf}. The daemon refuses the
// same list in a new profile name.
var FORMAT_CLASS = "[\\u{00AD}\\u{0600}-\\u{0605}\\u{061C}\\u{06DD}\\u{070F}\\u{0890}-\\u{0891}\\u{08E2}"
                 + "\\u{180E}\\u{200B}-\\u{200F}\\u{202A}-\\u{202E}\\u{2060}-\\u{2064}\\u{2066}-\\u{206F}"
                 + "\\u{FEFF}\\u{FFF9}-\\u{FFFB}\\u{110BD}\\u{110CD}\\u{13430}-\\u{1343F}"
                 + "\\u{1BCA0}-\\u{1BCA3}\\u{1D173}-\\u{1D17A}\\u{E0001}\\u{E0020}-\\u{E007F}]"
var FORMAT = new RegExp(FORMAT_CLASS, "u")
var FORMAT_ALL = new RegExp(FORMAT_CLASS, "gu")
// Marks drawn onto the character before them, so that alone they draw
// nothing: the combining diacritical blocks and the variation selectors.
var MARKS = new RegExp("[\\u{0300}-\\u{036F}\\u{1AB0}-\\u{1AFF}\\u{1DC0}-\\u{1DFF}\\u{20D0}-\\u{20FF}"
                       + "\\u{FE20}-\\u{FE2F}\\u{180B}-\\u{180D}\\u{180F}\\u{FE00}-\\u{FE0F}"
                       + "\\u{E0100}-\\u{E01EF}]", "u")

function _refused(text) { return { ok: false, error: text } }

function _checkValue(key, value) {
    var rule = KEYS[key]
    switch (rule.type) {
    case "number":
    case "integer":
        if (typeof value !== "number" || !isFinite(value))
            return key + " must be a number"
        if (rule.type === "integer" && Math.floor(value) !== value)
            return key + " must be a whole number"
        if (rule.autoValue !== undefined && value === rule.autoValue)
            return ""
        if (value < rule.min || value > rule.max)
            return key + " must be from " + rule.min + " to " + rule.max
                   + (rule.autoValue !== undefined ? ", or " + rule.autoValue + " for Auto" : "")
        return ""
    case "boolean":
        return typeof value === "boolean" ? "" : key + " must be true or false"
    case "color":
        if (rule.fontColorWhenEmpty)
            return typeof value === "string" && (value === "" || /^#[0-9a-fA-F]{6}$/.test(value))
                   ? "" : key + " must be a color written \"#rrggbb\", or \"\" for the font color"
        return typeof value === "string" && /^#[0-9a-fA-F]{6}$/.test(value)
               ? "" : key + " must be a color written \"#rrggbb\""
    case "font":
        return typeof value === "string" && value !== "" ? "" : key + " must be a font name"
    case "scheme":
        return typeof value === "string" && SCHEMES.indexOf(value) >= 0
               ? "" : key + " must be one of: " + SCHEMES.join(", ")
    case "choice":
        return typeof value === "string" && rule.of.indexOf(value) >= 0
               ? "" : key + " must be one of: " + rule.of.join(", ")
    case "lines":
        if (typeof value !== "string") return key + " must be text"
        var lines = value.split("\n")
        if (lines.length > rule.most)
            return key + " must be " + (rule.most === 1 ? "one line" : "at most " + rule.most + " lines, separated by \\n")
        for (var i = 0; i < lines.length; i++)
            if (_characters(lines[i]) > rule.longest || CONTROL.test(lines[i]) || FORMAT.test(lines[i]))
                return key + " must have lines of at most " + rule.longest + " visible characters"
        return ""
    case "cursor":
        if (typeof value !== "string") return key + " must be text"
        if (value === "") return ""
        return _characters(value) === 1 && !CONTROL.test(value) && !/\s/.test(value)
               && !FORMAT.test(value) && !MARKS.test(value)
               ? "" : key + " must be one visible character, or \"\" for the cursor shape"
    }
    return key + " is not a setting"
}

/// Checks the JSON text `text` an AI gave as settings. Returns {ok, values}
/// with the values to set, or {ok: false, error} naming the first key that
/// fails: too long, not a JSON object, a key an AI may never set, an unknown
/// key, a wrong type or a value out of range. All or nothing.
function checkSettings(text) {
    if (typeof text !== "string" || text === "")
        return _refused("settings is empty: give a JSON object of settings")
    if (_utf8Bytes(text) > SETTINGS_MAX_BYTES)
        return _refused("settings is longer than " + SETTINGS_MAX_BYTES + " bytes")
    var parsed
    try {
        parsed = JSON.parse(text)
    } catch (e) {
        return _refused("settings is not valid JSON")
    }
    if (parsed === null || typeof parsed !== "object" || Array.isArray(parsed))
        return _refused("settings must be a JSON object")
    var keys = Object.keys(parsed)
    if (keys.length === 0)
        return _refused("settings names no setting")
    for (var f = 0; f < keys.length; f++)
        if (FORBIDDEN.indexOf(keys[f]) >= 0)
            return _refused(keys[f] + " cannot be set by an AI tool: only how a pane looks can")
    var values = {}
    for (var i = 0; i < keys.length; i++) {
        var key = keys[i]
        if (!KEYS.hasOwnProperty(key))
            return _refused(key + " is not a setting an AI tool can set")
        var problem = _checkValue(key, parsed[key])
        if (problem !== "") return _refused(problem)
        values[key] = KEYS[key].type === "color" ? parsed[key].toLowerCase() : parsed[key]
    }
    return { ok: true, values: values }
}

function _findFont(fonts, name, source) {
    for (var i = 0; i < fonts.length; i++)
        if (fonts[i].name === name && !!fonts[i].isSystemFont === (source === 1))
            return fonts[i]
    return null
}

// Whether look `look` draws its text in its background's color.
function _textHidden(look) {
    return typeof look.fontColor === "string" && typeof look.backgroundColor === "string"
           && look.fontColor.toLowerCase() === look.backgroundColor.toLowerCase()
}

// Why look `after` may not replace `before`, or "": it would hide the text
// `before` shows. A look the person already set that way stays theirs.
function _hidesText(before, after) {
    return _textHidden(after) && !_textHidden(before)
           ? "fontColor and backgroundColor would be the same color, which hides the text" : ""
}

/// `base` (a profile's or a pane's settings, as an object) with `values` from
/// checkSettings on top, kept consistent the way the Settings controls keep
/// it: a flat frame is a solid one, and a bundled font sets the rendering it
/// needs (Modern for a high-resolution font, not Modern for a low one). The
/// text may not end up in its background's color. `fonts`: the fonts the
/// app lists, as {name, isSystemFont, lowResolutionFont}. Returns {ok, look}
/// or {ok: false, error}.
function mergeLook(base, values, fonts) {
    var look = {}
    var k
    for (k in base) look[k] = base[k]
    for (k in values) look[k] = values[k]

    if (values.solidFrameColor === false && values.flatFrame === undefined)
        look.flatFrame = false
    if (look.flatFrame === true && look.solidFrameColor !== true)
        return _refused("flatFrame needs solidFrameColor true")

    if (values.fontName !== undefined || values.fontSource !== undefined
            || values.rasterization !== undefined) {
        var source = look.fontSource === 1 ? 1 : 0
        var font = _findFont(fonts, look.fontName, source)
        if (!font) {
            var sourceText = source === 1 ? "system" : "bundled"
            return values.fontName !== undefined
                ? _refused("fontName \"" + look.fontName + "\" is not a " + sourceText + " font CRT Plus lists")
                : _refused((values.fontSource !== undefined ? "fontSource" : "rasterization")
                           + ": the font \"" + look.fontName + "\" is not a " + sourceText
                           + " font; give a fontName too")
        }
        if (!font.isSystemFont) {
            var modern = look.rasterization === MODERN_RASTERIZATION
            if (modern === !!font.lowResolutionFont) {
                if (values.rasterization !== undefined)
                    return _refused("rasterization " + look.rasterization + " does not suit the font \""
                                    + look.fontName + "\": it needs "
                                    + (font.lowResolutionFont ? "0 to 3" : MODERN_RASTERIZATION))
                look.rasterization = font.lowResolutionFont ? NO_RASTERIZATION : MODERN_RASTERIZATION
            }
        }
    }
    var hidden = _hidesText(base, look)
    if (hidden !== "") return _refused(hidden)
    return { ok: true, look: look }
}

/// The settings an AI may read and set, out of a profile or a pane's look.
function appearanceOf(look) {
    var out = {}
    for (var key in KEYS)
        if (look.hasOwnProperty(key)) out[key] = look[key]
    return out
}

/// What loading profile `profile` (an object) sets of the keys an AI may
/// set, as ProfileSettings.loadFromString does it: the profile's own
/// values, and LOAD_DEFAULTS for the keys it resets when the profile lacks
/// them. A key in neither is left out: loading keeps the pane's value.
function loadedAppearance(profile) {
    var out = {}
    for (var key in KEYS) {
        if (profile.hasOwnProperty(key)) out[key] = profile[key]
        else if (LOAD_DEFAULTS.hasOwnProperty(key)) out[key] = LOAD_DEFAULTS[key]
    }
    return out
}

/// Pane look `paneLook` with profile `profile` (an object) applied by an
/// AI tool: only the profile's appearance (loadedAppearance). Everything
/// else stays as the pane has it, its commands above all, which an AI
/// cannot carry from one profile into a pane, its tab or its window.
/// Returns {ok, look} or {ok: false, error}, as mergeLook does.
function applyLook(paneLook, profile) {
    var look = {}
    var k
    for (k in paneLook) look[k] = paneLook[k]
    var shown = loadedAppearance(profile)
    for (k in shown) look[k] = shown[k]
    var hidden = _hidesText(paneLook, look)
    if (hidden !== "") return _refused(hidden)
    return { ok: true, look: look }
}

/// Whether pane look `paneLook` holds profile `profile`'s (an object) own
/// commands: each FORBIDDEN key as the profile holds it, or at
/// COMMAND_DEFAULTS when it holds none. Only then does an AI apply record
/// the profile as the pane's, since Settings' Update saves a pane's look
/// and commands into the profile the pane records.
function sameCommands(paneLook, profile) {
    for (var i = 0; i < FORBIDDEN.length; i++) {
        var key = FORBIDDEN[i]
        var own = profile.hasOwnProperty(key) ? profile[key] : COMMAND_DEFAULTS[key]
        if (paneLook[key] !== own) return false
    }
    return true
}

/// Whether pane look `a` still shows profile `b`, by the keys an AI may
/// set, as loading `b` would have left them (loadedAppearance): a key `b`
/// does not hold, and loading keeps, cannot differ. Numbers count as equal
/// to four decimals, as profiles store them (appSettings.stringify).
function sameLook(a, b) {
    var shown = loadedAppearance(b)
    for (var key in KEYS) {
        var x = a[key], y = shown[key]
        if (y === undefined) continue
        if (typeof x === "number" && typeof y === "number") {
            if (Math.abs(x - y) > 0.00005) return false
        } else if (typeof x === "string" && typeof y === "string" && KEYS[key].type === "color") {
            if (x.toLowerCase() !== y.toLowerCase()) return false
        } else if (x !== y) {
            return false
        }
    }
    return true
}

/// The name of the profile pane look `look` shows, or null. `index` is the
/// pane's profile index: that profile while the look still matches it
/// (sameLook). A pane with none (-1, as when an AI applied a profile whose
/// commands it does not hold, or its profile was deleted) gets the first
/// profile, in Settings order, whose look it matches.
function profileShown(rows, look, index) {
    var matches = function(i) { return rows[i].obj_string !== "" && sameLook(look, JSON.parse(rows[i].obj_string)) }
    if (index >= 0) return index < rows.length && matches(index) ? rows[index].text : null
    for (var i = 0; i < rows.length; i++)
        if (matches(i)) return rows[i].text
    return null
}

/// `name` the way two names that read the same compare equal: without
/// format characters, trimmed, in one Unicode normal form and case-folded
/// (upper then lower case, which also folds the German sharp s with "ss").
function nameKey(name) {
    return name.replace(FORMAT_ALL, "").trim().normalize("NFD").toUpperCase().toLowerCase().normalize("NFD")
}

/// Why `name` cannot name a profile, or "" when it can. `names` are every
/// row of the profile list, separator included; `except` is the row being
/// renamed (it may keep its own name in another case), else -1. A name may
/// not read like another one (nameKey), nor hold what does not show.
function nameProblem(name, names, except) {
    if (typeof name !== "string" || name.trim() === "") return "the name is empty"
    if (_characters(name) > NAME_MAX) return "the name is longer than " + NAME_MAX + " characters"
    if (CONTROL.test(name)) return "the name holds a control character"
    if (FORMAT.test(name))
        return "the name holds an invisible formatting character (Unicode category Cf), which makes it read like another name"
    if (name.indexOf(STAR) >= 0) return "the name holds the star Settings marks the default profile with"
    if (name !== name.trim()) return "the name starts or ends with white space"
    var key = nameKey(name)
    if (key === nameKey(SEPARATOR)) return "\"" + SEPARATOR + "\" is not a name a profile can have"
    for (var i = 0; i < names.length; i++)
        if (i !== except && nameKey(names[i]) === key)
            return "a profile named \"" + names[i] + "\" already exists"
    return ""
}

/// The row of the profile `name` in `names`: the exact name, else the only
/// one that reads the same (nameKey). -1 for none, or the separator.
function findProfile(names, name) {
    if (typeof name !== "string" || name === "" || name === SEPARATOR) return -1
    var exact = names.indexOf(name)
    if (exact >= 0) return exact
    var key = nameKey(name)
    if (key === "") return -1
    var found = -1
    for (var i = 0; i < names.length; i++) {
        if (names[i] === SEPARATOR || nameKey(names[i]) !== key) continue
        if (found >= 0) return -1
        found = i
    }
    return found
}

/// Where a stored profile index points once row `removed` is gone: the rows
/// after it move up one, and the removed one becomes no profile (-1).
/// Anything that is not an index is left as it is.
function indexAfterRemoval(index, removed) {
    if (typeof index !== "number" || index < 0) return index
    return index > removed ? index - 1 : index === removed ? -1 : index
}

/// The profile list's rows as a saved layout names them, each by its name
/// and whether it is built in: `list` is ApplicationSettings.profilesList.
function profileRows(list) {
    var rows = []
    for (var i = 0; i < list.count; i++) {
        var row = list.get(i)
        rows.push({ text: row.text, builtin: !!row.builtin })
    }
    return rows
}

/// The built-in profiles added since a saved layout names the rows it was
/// saved with (profileRows): one saved without them had a list without these.
var ADDED_BUILTINS = ["Mother Ship 6000"]

/// The rows a layout saved without its own (profileRows) was saved with, the
/// list now `rows`: these without the built-ins added since (ADDED_BUILTINS).
function rowsBefore(rows) {
    return rows.filter(function(row) { return !(row.builtin && ADDED_BUILTINS.indexOf(row.text) >= 0) })
}

/// For each of rows `then`, its row in rows `now`: the one of the same name,
/// built in or not alike, the second of two such the second; -1 for one gone.
function rowsMoved(then, now) {
    var key = function(row) { return (row.builtin ? "b " : "c ") + row.text }
    var seen = {}, out = []
    for (var i = 0; i < then.length; i++) {
        var k = key(then[i]), n = seen[k] = (seen[k] || 0) + 1, found = -1
        for (var j = 0; j < now.length && found < 0; j++)
            if (key(now[j]) === k && --n === 0) found = j
        out.push(found)
    }
    return out
}

/// Every profile index in saved layout `state` (a profileIndex anywhere in
/// it: its tabs', their panes', at any depth) named by its row in the list
/// now, `rows`, when the layout was saved with other rows: its own
/// (state.profiles), or before the layout named them, the list before the
/// built-ins added since (rowsBefore). An index past the rows it was saved
/// with, or of a row gone, becomes no profile (-1). The layout is changed in
/// place; returns whether any index moved.
function remapSavedProfiles(state, rows) {
    var then = Array.isArray(state.profiles) ? state.profiles : rowsBefore(rows)
    var moved = rowsMoved(then, rows), changed = false
    var same = moved.length === rows.length && moved.every(function(to, from) { return to === from })
    if (same) return false
    var visit = function(node) {
        if (!node || typeof node !== "object") return
        if (Array.isArray(node)) { node.forEach(visit); return }
        for (var k in node) {
            if (k === "profileIndex" && typeof node[k] === "number" && node[k] >= 0) {
                var to = node[k] < moved.length ? moved[node[k]] : -1
                if (to !== node[k]) { node[k] = to; changed = true }
            } else {
                visit(node[k])
            }
        }
    }
    visit(state.windows)
    return changed
}

/// What uses profile `index`: `holders` has one entry per window,
/// {window: its own index, tabs: [{row: the tab's index, panes: [each pane's
/// index]}]}. A one-pane tab counts as a tab, each pane of a split tab that
/// chose it as a pane (its tab when only the tab's own index points at it),
/// and a window when only its own index does. Returns {tabs, panes, windows,
/// isDefault}.
function profileUses(holders, index, isDefault) {
    var uses = { tabs: 0, panes: 0, windows: 0, isDefault: !!isDefault }
    for (var w = 0; w < holders.length; w++) {
        var counted = false
        var tabs = holders[w].tabs || []
        for (var t = 0; t < tabs.length; t++) {
            var panes = tabs[t].panes || []
            var hits = 0
            for (var p = 0; p < panes.length; p++)
                if (panes[p] === index) hits++
            if (panes.length > 1 && hits > 0) {
                uses.panes += hits
                counted = true
            } else if (hits > 0 || tabs[t].row === index) {
                uses.tabs++
                counted = true
            }
        }
        if (!counted && holders[w].window === index) uses.windows++
    }
    return uses
}

function isInUse(uses) {
    return uses.isDefault || uses.tabs + uses.panes + uses.windows > 0
}

function _count(n, one, many) { return n + " " + (n === 1 ? one : many) }

/// "2 tabs", "1 tab and 1 pane", "1 tab, 2 panes and 1 window"; "" for none.
function usersPhrase(uses) {
    var parts = []
    if (uses.tabs) parts.push(_count(uses.tabs, "tab", "tabs"))
    if (uses.panes) parts.push(_count(uses.panes, "pane", "panes"))
    if (uses.windows) parts.push(_count(uses.windows, "window", "windows"))
    if (parts.length < 2) return parts.join("")
    return parts.slice(0, -1).join(", ") + " and " + parts[parts.length - 1]
}

/// The answer to an AI whose delete was refused: "2 tabs use it", "it is
/// the default profile", or both.
function usesSentence(uses) {
    var phrase = usersPhrase(uses)
    var users = phrase === "" ? ""
              : phrase + ((uses.tabs + uses.panes + uses.windows === 1) ? " uses it" : " use it")
    if (!uses.isDefault) return users
    return users === "" ? "it is the default profile" : users + ", and it is the default profile"
}

/// Why profile list row `row` ({text, obj_string, builtin}, or null for
/// none) cannot be removed now, or null when it can. {kind: "not custom"}
/// for none, a built-in or the separator; {kind: "restore"} while a session
/// restore waits or runs (`restoreWaiting`), as the layout it restores names
/// profiles by row; {kind: "uses", uses} while profileUses' `uses` says
/// something uses it.
function removalProblem(row, uses, restoreWaiting) {
    if (!row || row.builtin || row.obj_string === "") return { kind: "not custom" }
    if (restoreWaiting) return { kind: "restore" }
    if (uses && isInUse(uses)) return { kind: "uses", uses: uses }
    return null
}

/// The row of `rows` that is still the custom profile named `text` with the
/// settings `objString`: row `hint` when it still is, else the first one
/// that is, else -1. A name alone may also be a built-in's.
function findCustomProfile(rows, text, objString, hint) {
    var same = function(row) {
        return !!row && !row.builtin && row.obj_string !== "" && row.text === text && row.obj_string === objString
    }
    if (hint >= 0 && hint < rows.length && same(rows[hint])) return hint
    for (var i = 0; i < rows.length; i++)
        if (same(rows[i])) return i
    return -1
}

/// The answer to an AI whose delete was refused, from removalProblem.
function removalSentence(problem) {
    if (problem.kind === "uses") return usesSentence(problem.uses)
    if (problem.kind === "restore")
        return "CRT Plus is restoring tabs, or waiting for the person to restore or discard the last session; "
               + "ask again once that is done"
    return "it is not a custom profile"
}

/// The list_profiles answer for `entries`: all of them, or when they do not
/// fit an answer (ANSWER_MAX_BYTES), as many as fit from the first on, with
/// "more", how many were left out, and a note saying why. Whole JSON always.
function listText(entries) {
    var whole = JSON.stringify({ "profiles": entries })
    if (_utf8Bytes(whole) <= ANSWER_MAX_BYTES) return whole
    var note = function(more) {
        return "an answer holds at most " + ANSWER_MAX_BYTES + " bytes: "
               + _count(more, "more profile is", "more profiles are") + " not listed"
    }
    // Room for the entries when every one is left out: the most "more" and
    // its note can take.
    var room = ANSWER_MAX_BYTES - _utf8Bytes(JSON.stringify({ "profiles": [], "more": entries.length,
                                                              "note": note(entries.length) }))
    var shown = []
    for (var i = 0; i < entries.length; i++) {
        var size = _utf8Bytes(JSON.stringify(entries[i])) + (shown.length > 0 ? 1 : 0)
        if (size > room) break
        room -= size
        shown.push(entries[i])
    }
    var more = entries.length - shown.length
    return JSON.stringify({ "profiles": shown, "more": more, "note": note(more) })
}

var CHANGING_OPS = ["apply", "set", "create", "update", "rename", "delete", "default"]

/// Carries out an AI tool's profile request (MSG_PROFILE_REQ) once the
/// daemon has checked it: `op` is "list", "read", "appearance", "apply",
/// "set", "create", "update", "rename", "delete" or "default"; `req` holds
/// {scope, tabId, paneId, paneIds, name, other, settings} as the daemon sent
/// them. `env` is the app (main.qml's _profileEnv): profiles() (the list's
/// rows, {text, obj_string, builtin}), defaultName, mayChange, switchLabel,
/// target(tabId, paneId, scope, paneIds) (an answer when nothing can be
/// reached, else {count, looks, indices, shownLook, shownIndex,
/// apply(looks, indices)}), fonts(), stringify(object), and the changes
/// append(name, text), update(index, text), rename(index, name),
/// remove(index) (null once removed, else why not, from removalProblem) and
/// setDefault(index). Returns the one answer, {status: "ok" | "refused" |
/// "tab changed", text}: a JSON document for an OK list, read or appearance,
/// else a sentence. Nothing changes unless the answer is OK.
function carryOut(op, req, env) {
    var rows = env.profiles()
    var names = rows.map(function(row) { return row.text })
    var ok = function(text) { return { status: "ok", text: text } }
    var refused = function(text) { return { status: "refused", text: text } }
    var notFound = function(n) { return refused("no profile is named \"" + n + "\"; list_profiles lists them") }
    var isDefault = function(n) { return n === env.defaultName }

    if (op === "list") {
        var profiles = []
        for (var l = 0; l < rows.length; l++) {
            if (rows[l].obj_string === "") continue
            profiles.push({ "name": rows[l].text, "builtin": !!rows[l].builtin, "default": isDefault(rows[l].text) })
        }
        return ok(listText(profiles))
    }
    if (op === "read") {
        var readIndex = findProfile(names, req.name)
        if (readIndex < 0) return notFound(req.name)
        var entry = rows[readIndex]
        return ok(JSON.stringify({ "name": entry.text, "builtin": !!entry.builtin, "default": isDefault(entry.text),
                                   "settings": appearanceOf(JSON.parse(entry.obj_string)) }))
    }
    if (op === "appearance") {
        var shown = env.target(req.tabId, req.paneId, req.scope, req.paneIds)
        if (shown.status) return shown
        return ok(JSON.stringify({ "profile": profileShown(rows, shown.shownLook, shown.shownIndex),
                                   "settings": appearanceOf(shown.shownLook) }))
    }
    if (CHANGING_OPS.indexOf(op) < 0) return refused("this CRT Plus does not know that request")
    if (!env.mayChange)
        return refused("AI tools may not change profiles: the person can turn on \"" + env.switchLabel
                       + "\" in CRT Plus Settings > AI")

    var index = op === "create" || op === "set" ? -1 : findProfile(names, req.name)
    if (index < 0 && op !== "create" && op !== "set") return notFound(req.name)
    var checked = null
    if (req.settings !== "" || op === "set" || op === "update") {
        checked = checkSettings(req.settings)
        if (!checked.ok) return refused(checked.error + "; nothing changed")
    }

    if (op === "apply" || op === "set") {
        var target = env.target(req.tabId, req.paneId, req.scope, req.paneIds)
        if (target.status) return target
        var fonts = op === "set" ? env.fonts() : []
        var profile = op === "apply" ? JSON.parse(rows[index].obj_string) : null
        var looks = [], indices = []
        for (var t = 0; t < target.count; t++) {
            var merged = op === "apply" ? applyLook(target.looks[t], profile)
                                        : mergeLook(target.looks[t], checked.values, fonts)
            if (!merged.ok) return refused(merged.error + "; nothing changed")
            looks.push(env.stringify(merged.look))
            // A pane that keeps commands other than the profile's records no
            // profile (-1): Settings' Update would save them into it.
            indices.push(op === "set" ? target.indices[t]
                                      : sameCommands(target.looks[t], profile) ? index : -1)
        }
        target.apply(looks, indices)
        var reach = _count(target.count, "pane", "panes")
        return ok(op === "apply" ? "applied the profile \"" + rows[index].text + "\" to " + reach
                                 : "set " + Object.keys(checked.values).join(", ") + " on " + reach)
    }
    if (op === "create") {
        var custom = rows.filter(function(row) { return !row.builtin && row.obj_string !== "" }).length
        if (custom >= CUSTOM_MAX)
            return refused("there are " + custom + " custom profiles, and AI tools make none past "
                           + CUSTOM_MAX + "; nothing changed")
        var problem = nameProblem(req.name, names, -1)
        if (problem !== "") return refused(problem + "; nothing changed")
        var base
        if (req.other !== "") {
            var copied = findProfile(names, req.other)
            if (copied < 0) return notFound(req.other)
            base = JSON.parse(rows[copied].obj_string)
        } else if (req.scope !== "") {
            var source = env.target(req.tabId, req.paneId, req.scope, req.paneIds)
            if (source.status) return source
            base = source.shownLook
        } else {
            var defaultIndex = names.indexOf(env.defaultName)
            base = JSON.parse(rows[defaultIndex < 0 ? 0 : defaultIndex].obj_string)
        }
        if (checked) {
            var made = mergeLook(base, checked.values, env.fonts())
            if (!made.ok) return refused(made.error + "; nothing changed")
            base = made.look
        }
        env.append(req.name, env.stringify(base))
        return ok("created the profile \"" + req.name + "\"")
    }
    var name = rows[index].text
    if (op === "default") {
        // New tabs would run that command.
        if (JSON.parse(rows[index].obj_string).useCustomCommand === true)
            return refused("\"" + name + "\" runs a command of its own (useCustomCommand), so AI tools "
                           + "cannot make it the default profile; the person can, in CRT Plus Settings > Profiles")
        env.setDefault(index)
        return ok("\"" + name + "\" is now the default profile")
    }
    if (rows[index].builtin)
        return refused("\"" + name + "\" is a built-in profile, which AI tools cannot change; "
                       + "copy it with create_profile and change the copy")
    if (op === "update") {
        var updated = mergeLook(JSON.parse(rows[index].obj_string), checked.values, env.fonts())
        if (!updated.ok) return refused(updated.error + "; nothing changed")
        env.update(index, env.stringify(updated.look))
        return ok("updated the profile \"" + name + "\": " + Object.keys(checked.values).join(", "))
    }
    if (op === "rename") {
        var renameProblem = nameProblem(req.other, names, index)
        if (renameProblem !== "") return refused(renameProblem + "; nothing changed")
        env.rename(index, req.other)
        return ok("renamed the profile \"" + name + "\" to \"" + req.other + "\"")
    }
    var refusal = env.remove(index)
    if (refusal) return refused("\"" + name + "\" was not deleted: " + removalSentence(refusal))
    return ok("deleted the profile \"" + name + "\"")
}
