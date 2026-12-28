/*******************************************************************************
* Copyright (c) 2026 "Alex Fabri"
* https://crtplus.fromhelloworld.com
* https://github.com/hotbit9/cool-retro-term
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
import QtQuick 2.2
import CoolRetroTerm 1.0

import "ProfileTools.js" as ProfileTools
import "utils.js" as Utils

QtObject {
    id: profileSettings

    property bool _syncing: false

    // RAW PROFILE PROPERTIES (same names/defaults as appSettings)
    property string _backgroundColor: "#000000"
    property string _fontColor: "#ff8100"
    property string _frameColor: "#ffffff"
    // The pane header's title color, "#rrggbb"; empty to follow the Font color.
    property string paneHeaderTitleColor: ""
    // The space before the pane header's title, in pixels, 0 to 80, used while
    // the frame is on; -1 for Auto (SplitPane's _paneHeaderInset).
    property int paneHeaderTitleSpace: -1
    property string terminalColorScheme: "cool-retro-term"
    property bool preserveAnsiColors: false
    property real flickering: 0.1
    property real horizontalSync: 0.08
    property real staticNoise: 0.12
    property real chromaColor: 0.25
    property real saturationColor: 0.25
    property real screenCurvature: 0.3
    property real glowingLine: 0.2
    property real burnIn: 0.25
    property real bloom: 0.55
    property real jitter: 0.2
    property real rgbShift: 0.0
    property real brightness: 0.5
    property real contrast: 0.80
    property bool highImpedance: false
    property real ambientLight: 0.2
    property real windowOpacity: 1.0
    property real _margin: 0.5
    property real _frameSize: 0.2
    property real _frameTopBottom: 1.0  // top/bottom frame thickness, as a share of the left/right one
    property real _screenRadius: 0.2
    property real _frameShininess: 0.2
    property bool solidFrameColor: false  // Use frame color directly instead of mixing with font/background
    property bool flatFrame: false  // Flat solid color without 3D bevel shading
    property bool blinkingCursor: false
    property int cursorShape: 0
    property string cursorCharacter: ""
    property real fontScaling: 1.0
    property bool useCustomCommand: false
    property string customCommand: ""
    property string editorCommand: ""
    property string remoteEditorCommand: ""
    property string promptCharacters: "$, #, %, >"
    // Chat View's new replies printed slowly (RepliesView's printing): at
    // slowPrintingSpeed characters a second for their first lines, then
    // faster and faster, all of a reply in slowPrintingLongest seconds at
    // most; with printingSound, the sound printingSoundName as they print and
    // promptSound for each prompt sent, at printingSoundVolume (0 to 1). Off
    // in a profile that holds none of them.
    property bool slowPrinting: false
    property int slowPrintingSpeed: ProfileTools.LOAD_DEFAULTS.slowPrintingSpeed
    property real slowPrintingLongest: ProfileTools.LOAD_DEFAULTS.slowPrintingLongest
    property bool printingSound: false
    property real printingSoundVolume: ProfileTools.LOAD_DEFAULTS.printingSoundVolume
    property string printingSoundName: ProfileTools.LOAD_DEFAULTS.printingSoundName
    property string promptSound: ProfileTools.LOAD_DEFAULTS.promptSound
    // What Now says in Chat View while the tool thinks, one of these lines
    // for each prompt, and while it compacts; "" for "Thinking…" and
    // "Compacting…".
    property string thinkingMessages: ""
    property string compactingMessage: ""
    readonly property real totalFontScaling: appSettings.baseFontScaling * fontScaling
    property int currentProfileIndex: -1
    // A pane's own frame Size and Screen Radius (0 to 1 each), set by
    // dragging its frame's corners (SplitPane.setPaneFrame); -1 for the
    // profile's (_frameSize, _screenRadius). Not part of the profile: never
    // composed, loaded or synced with Settings, so Settings shows and edits
    // the profile's. Another profile applied to the pane drops both; the
    // profile's Size changed, the Size, and its Radius changed, the Radius
    // (TerminalTabs.remapProfileIndices renumbers the index, keeping both).
    property real paneFrameSize: -1
    property real paneScreenRadius: -1
    readonly property real _shownFrameSize: paneFrameSize >= 0 ? paneFrameSize : _frameSize
    readonly property real _shownScreenRadius: paneScreenRadius >= 0 ? paneScreenRadius : _screenRadius
    on_FrameSizeChanged: paneFrameSize = -1
    on_ScreenRadiusChanged: paneScreenRadius = -1
    onCurrentProfileIndexChanged: {
        paneFrameSize = -1
        paneScreenRadius = -1
    }

    // Font properties aliased to own FontManager
    property alias rasterization: fontManager.rasterization
    property alias fontSource: fontManager.fontSource
    property alias fontName: fontManager.fontName
    property alias fontWidth: fontManager.fontWidth
    property alias lineSpacing: fontManager.lineSpacing

    // COMPUTED PROPERTIES (replicated from ApplicationSettings)
    property string saturatedColor: Utils.saturatedColor(_fontColor, saturationColor)
    readonly property real effectiveBrightness: highImpedance ? Math.min(1.0, brightness + 0.35) : brightness
    readonly property real effectiveBloom: highImpedance ? Math.min(1.0, bloom + 0.3) : bloom
    property color fontColor: Utils.contrasted(_backgroundColor, saturatedColor, contrast)
    property color backgroundColor: Utils.contrasted(saturatedColor, _backgroundColor, contrast)

    property color frameColor: Utils.strToColor(_frameColor)
    // The frame's color as TerminalFrame draws it: the frame color itself
    // when solid, otherwise mixed with the screen's colors.
    readonly property color frameTint: Utils.frameTint(solidFrameColor, frameColor, fontColor,
                                                       backgroundColor, ambientLight)
    // The color of the frame's top edge, for a pane header sitting on it: a
    // bevelled frame lights its top at a third (terminal_frame.frag), and shine
    // lets the black behind the frame through. With no frame, the screen's
    // background darkened.
    readonly property color frameTopColor: {
        if (_shownFrameSize <= 0)
            return Utils.mix(backgroundColor, Qt.rgba(0, 0, 0, 1), 0.5)
        if (flatFrame)
            return frameTint
        return Utils.scaleColor(frameTint, 0.33 * (1.0 - frameShininess * 0.4))
    }

    property real frameShininess: Utils.frameShininessFromSetting(_frameShininess)
    property real frameSize: Utils.frameSizeFromSetting(_shownFrameSize)
    property real screenRadius: Utils.screenRadiusFromSetting(_shownScreenRadius)
    property real margin: Utils.lint(1.0, 40.0, _margin) + (1.0 - Math.SQRT1_2) * screenRadius
    readonly property bool frameEnabled: ambientLight > 0 || _shownFrameSize > 0 || screenCurvature > 0
    // Whether the shaders (ShaderTerminal) draw anything but the colors of
    // what a screen shows: a frame, or an effect. Without, a pane's Chat View
    // is not drawn through them (TerminalContainer.repliesScreened).
    readonly property bool hasEffects: frameEnabled || bloom > 0 || burnIn > 0 || rgbShift > 0
        || flickering > 0 || horizontalSync > 0 || staticNoise > 0 || jitter > 0 || glowingLine > 0
        || (fontManager.rasterization !== ProfileTools.NO_RASTERIZATION
            && fontManager.rasterization !== ProfileTools.MODERN_RASTERIZATION)

    // OWN FONT MANAGER
    property FontManager fontManager: FontManager {
        id: fontManager
        baseFontScaling: appSettings.baseFontScaling
        fontScaling: profileSettings.fontScaling
    }

    signal profileChanged()

    function stringify(obj) {
        var replacer = function (key, val) {
            return val.toFixed ? Number(val.toFixed(4)) : val
        }
        return JSON.stringify(obj, replacer, 2)
    }

    function composeProfileObject() {
        var profile = {
            "backgroundColor": _backgroundColor,
            "fontColor": _fontColor,
            "terminalColorScheme": terminalColorScheme,
            "preserveAnsiColors": preserveAnsiColors,
            "flickering": flickering,
            "horizontalSync": horizontalSync,
            "staticNoise": staticNoise,
            "chromaColor": chromaColor,
            "saturationColor": saturationColor,
            "screenCurvature": screenCurvature,
            "glowingLine": glowingLine,
            "burnIn": burnIn,
            "bloom": bloom,
            "rasterization": rasterization,
            "jitter": jitter,
            "rgbShift": rgbShift,
            "brightness": brightness,
            "contrast": contrast,
            "highImpedance": highImpedance,
            "ambientLight": ambientLight,
            "windowOpacity": windowOpacity,
            "fontName": fontName,
            "fontSource": fontSource,
            "fontWidth": fontWidth,
            "lineSpacing": lineSpacing,
            "margin": _margin,
            "blinkingCursor": blinkingCursor,
            "cursorShape": cursorShape,
            "cursorCharacter": cursorCharacter,
            "frameSize": _frameSize,
            "frameTopBottom": _frameTopBottom,
            "screenRadius": _screenRadius,
            "frameColor": _frameColor,
            "frameShininess": _frameShininess,
            "solidFrameColor": solidFrameColor,
            "flatFrame": flatFrame,
            "paneHeaderTitleColor": paneHeaderTitleColor,
            "paneHeaderTitleSpace": paneHeaderTitleSpace,
            "fontScaling": fontScaling,
            "useCustomCommand": useCustomCommand,
            "customCommand": customCommand,
            "editorCommand": editorCommand,
            "remoteEditorCommand": remoteEditorCommand,
            "promptCharacters": promptCharacters,
            "slowPrinting": slowPrinting,
            "slowPrintingSpeed": slowPrintingSpeed,
            "slowPrintingLongest": slowPrintingLongest,
            "printingSound": printingSound,
            "printingSoundVolume": printingSoundVolume,
            "printingSoundName": printingSoundName,
            "promptSound": promptSound,
            "thinkingMessages": thinkingMessages,
            "compactingMessage": compactingMessage
        }
        return profile
    }

    function composeProfileString() {
        return stringify(composeProfileObject())
    }

    function loadFromString(profileString) {
        if (!profileString || profileString === "") return
        var s = JSON.parse(profileString)

        fontManager.beginBatchUpdate()

        _backgroundColor = s.backgroundColor !== undefined ? s.backgroundColor : _backgroundColor
        _fontColor = s.fontColor !== undefined ? s.fontColor : _fontColor
        terminalColorScheme = s.terminalColorScheme !== undefined ? s.terminalColorScheme : "cool-retro-term"
        preserveAnsiColors = s.preserveAnsiColors !== undefined ? s.preserveAnsiColors : false
        horizontalSync = s.horizontalSync !== undefined ? s.horizontalSync : horizontalSync
        flickering = s.flickering !== undefined ? s.flickering : flickering
        staticNoise = s.staticNoise !== undefined ? s.staticNoise : staticNoise
        chromaColor = s.chromaColor !== undefined ? s.chromaColor : chromaColor
        saturationColor = s.saturationColor !== undefined ? s.saturationColor : saturationColor
        screenCurvature = s.screenCurvature !== undefined ? s.screenCurvature : screenCurvature
        glowingLine = s.glowingLine !== undefined ? s.glowingLine : glowingLine
        burnIn = s.burnIn !== undefined ? s.burnIn : burnIn
        bloom = s.bloom !== undefined ? s.bloom : bloom
        rasterization = s.rasterization !== undefined ? s.rasterization : rasterization
        jitter = s.jitter !== undefined ? s.jitter : jitter
        rgbShift = s.rgbShift !== undefined ? s.rgbShift : rgbShift
        ambientLight = s.ambientLight !== undefined ? s.ambientLight : ambientLight
        contrast = s.contrast !== undefined ? s.contrast : contrast
        brightness = s.brightness !== undefined ? s.brightness : brightness
        highImpedance = s.highImpedance !== undefined ? s.highImpedance : highImpedance
        windowOpacity = s.windowOpacity !== undefined ? s.windowOpacity : windowOpacity
        fontSource = s.fontSource !== undefined ? s.fontSource : fontSource
        fontName = s.fontName !== undefined ? s.fontName : fontName
        fontWidth = s.fontWidth !== undefined ? s.fontWidth : fontWidth
        lineSpacing = s.lineSpacing !== undefined ? s.lineSpacing : lineSpacing
        _margin = s.margin !== undefined ? s.margin : _margin
        _frameSize = s.frameSize !== undefined ? s.frameSize : _frameSize
        _frameTopBottom = s.frameTopBottom !== undefined ? s.frameTopBottom : 1.0
        _screenRadius = s.screenRadius !== undefined ? s.screenRadius : _screenRadius
        _frameColor = s.frameColor !== undefined ? s.frameColor : _frameColor
        _frameShininess = s.frameShininess !== undefined ? s.frameShininess : _frameShininess
        solidFrameColor = s.solidFrameColor !== undefined ? s.solidFrameColor : false
        flatFrame = s.flatFrame !== undefined ? s.flatFrame : false
        paneHeaderTitleColor = s.paneHeaderTitleColor !== undefined ? s.paneHeaderTitleColor : ""
        paneHeaderTitleSpace = s.paneHeaderTitleSpace !== undefined ? s.paneHeaderTitleSpace : -1
        blinkingCursor = s.blinkingCursor !== undefined ? s.blinkingCursor : blinkingCursor
        cursorShape = s.cursorShape !== undefined ? s.cursorShape : 0
        cursorCharacter = s.cursorCharacter !== undefined ? s.cursorCharacter : ""
        fontScaling = s.fontScaling !== undefined ? s.fontScaling : fontScaling
        useCustomCommand = s.useCustomCommand !== undefined ? s.useCustomCommand : useCustomCommand
        customCommand = s.customCommand !== undefined ? s.customCommand : customCommand
        editorCommand = s.editorCommand !== undefined ? s.editorCommand : editorCommand
        remoteEditorCommand = s.remoteEditorCommand !== undefined ? s.remoteEditorCommand : remoteEditorCommand
        promptCharacters = s.promptCharacters !== undefined ? s.promptCharacters : promptCharacters
        _loadPrinting(s)

        fontManager.endBatchUpdate()

        profileChanged()
    }

    // A profile that holds none of them does not print slowly, not even after
    // one that does.
    function _loadPrinting(s) {
        var chat = ProfileTools.chatOf(s)
        for (var key in chat) profileSettings[key] = chat[key]
    }

    function syncFromAppSettings() {
        _syncing = true
        fontManager.beginBatchUpdate()

        _backgroundColor = appSettings._backgroundColor
        _fontColor = appSettings._fontColor
        _frameColor = appSettings._frameColor
        terminalColorScheme = appSettings.terminalColorScheme
        preserveAnsiColors = appSettings.preserveAnsiColors
        flickering = appSettings.flickering
        horizontalSync = appSettings.horizontalSync
        staticNoise = appSettings.staticNoise
        chromaColor = appSettings.chromaColor
        saturationColor = appSettings.saturationColor
        screenCurvature = appSettings.screenCurvature
        glowingLine = appSettings.glowingLine
        burnIn = appSettings.burnIn
        bloom = appSettings.bloom
        jitter = appSettings.jitter
        rgbShift = appSettings.rgbShift
        brightness = appSettings.brightness
        contrast = appSettings.contrast
        highImpedance = appSettings.highImpedance
        ambientLight = appSettings.ambientLight
        windowOpacity = appSettings.windowOpacity
        _margin = appSettings._margin
        _frameSize = appSettings._frameSize
        _frameTopBottom = appSettings._frameTopBottom
        _screenRadius = appSettings._screenRadius
        _frameShininess = appSettings._frameShininess
        solidFrameColor = appSettings.solidFrameColor
        flatFrame = appSettings.flatFrame
        paneHeaderTitleColor = appSettings.paneHeaderTitleColor
        paneHeaderTitleSpace = appSettings.paneHeaderTitleSpace
        blinkingCursor = appSettings.blinkingCursor
        cursorShape = appSettings.cursorShape
        cursorCharacter = appSettings.cursorCharacter
        fontSource = appSettings.fontSource
        fontName = appSettings.fontName
        fontWidth = appSettings.fontWidth
        lineSpacing = appSettings.lineSpacing
        rasterization = appSettings.rasterization
        fontScaling = appSettings.fontScaling
        useCustomCommand = appSettings.useCustomCommand
        customCommand = appSettings.customCommand
        editorCommand = appSettings.editorCommand
        remoteEditorCommand = appSettings.remoteEditorCommand
        promptCharacters = appSettings.promptCharacters
        _loadPrinting(appSettings)
        currentProfileIndex = appSettings.currentProfileIndex

        fontManager.endBatchUpdate()
        _syncing = false
        profileChanged()
    }

    function syncToAppSettings() {
        _syncing = true

        appSettings._backgroundColor = _backgroundColor
        appSettings._fontColor = _fontColor
        appSettings._frameColor = _frameColor
        appSettings.terminalColorScheme = terminalColorScheme
        appSettings.preserveAnsiColors = preserveAnsiColors
        appSettings.flickering = flickering
        appSettings.horizontalSync = horizontalSync
        appSettings.staticNoise = staticNoise
        appSettings.chromaColor = chromaColor
        appSettings.saturationColor = saturationColor
        appSettings.screenCurvature = screenCurvature
        appSettings.glowingLine = glowingLine
        appSettings.burnIn = burnIn
        appSettings.bloom = bloom
        appSettings.jitter = jitter
        appSettings.rgbShift = rgbShift
        appSettings.brightness = brightness
        appSettings.contrast = contrast
        appSettings.highImpedance = highImpedance
        appSettings.ambientLight = ambientLight
        appSettings.windowOpacity = windowOpacity
        appSettings._margin = _margin
        appSettings._frameSize = _frameSize
        appSettings._frameTopBottom = _frameTopBottom
        appSettings._screenRadius = _screenRadius
        appSettings._frameShininess = _frameShininess
        appSettings.solidFrameColor = solidFrameColor
        appSettings.flatFrame = flatFrame
        appSettings.paneHeaderTitleColor = paneHeaderTitleColor
        appSettings.paneHeaderTitleSpace = paneHeaderTitleSpace
        appSettings.blinkingCursor = blinkingCursor
        appSettings.cursorShape = cursorShape
        appSettings.cursorCharacter = cursorCharacter
        appSettings.fontSource = fontSource
        appSettings.fontName = fontName
        appSettings.fontWidth = fontWidth
        appSettings.lineSpacing = lineSpacing
        appSettings.rasterization = rasterization
        appSettings.fontScaling = fontScaling
        appSettings.useCustomCommand = useCustomCommand
        appSettings.customCommand = customCommand
        appSettings.editorCommand = editorCommand
        appSettings.remoteEditorCommand = remoteEditorCommand
        appSettings.promptCharacters = promptCharacters
        appSettings.slowPrinting = slowPrinting
        appSettings.slowPrintingSpeed = slowPrintingSpeed
        appSettings.slowPrintingLongest = slowPrintingLongest
        appSettings.printingSound = printingSound
        appSettings.printingSoundVolume = printingSoundVolume
        appSettings.printingSoundName = printingSoundName
        appSettings.promptSound = promptSound
        appSettings.thinkingMessages = thinkingMessages
        appSettings.compactingMessage = compactingMessage
        appSettings.currentProfileIndex = currentProfileIndex

        appSettings.profileChanged()
        _syncing = false
    }
}
