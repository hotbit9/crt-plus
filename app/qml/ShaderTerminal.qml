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

import QtQuick 2.2

import "utils.js" as Utils

Item {
    id: shaderTerminalRoot
    property QtObject profileSettings

    function dynamicFragmentPath() {
        var rasterMode = profileSettings.rasterization;
        var burnInOn = profileSettings.burnIn > 0 ? 1 : 0;
        var frameOn = profileSettings.frameEnabled ? 1 : 0;
        var chromaOn = profileSettings.chromaColor > 0 ? 1 : 0;
        return "qrc:/shaders/terminal_dynamic_raster" + rasterMode +
               "_burn" + burnInOn +
               "_frame" + frameOn +
               "_chroma" + chromaOn +
               ".frag.qsb";
    }

    function staticFragmentPath() {
        var rgbShiftOn = profileSettings.rgbShift > 0 ? 1 : 0;
        var bloomOn = profileSettings.bloom > 0 ? 1 : 0;
        var curvatureOn = (profileSettings.screenCurvature > 0 || profileSettings.frameSize > 0) ? 1 : 0;
        var shineOn = profileSettings.frameShininess > 0 ? 1 : 0;
        return "qrc:/shaders/terminal_static_rgb" + rgbShiftOn +
               "_bloom" + bloomOn +
               "_curve" + curvatureOn +
               "_shine" + shineOn +
               ".frag.qsb";
    }

    property ShaderEffectSource source
    property BurnInEffect burnInEffect
    property ShaderEffectSource bloomSource

    property color fontColor: profileSettings.fontColor
    property color backgroundColor: profileSettings.backgroundColor

    property real screenCurvature: profileSettings.screenCurvature * appSettings.screenCurvatureSize * terminalWindow.normalizedWindowScale
    property size frameSize: Utils.frameSizePerAxis(profileSettings.frameSize, terminalWindow.normalizedWindowScale, width, height, profileSettings._frameTopBottom)

    property real chromaColor: profileSettings.chromaColor

    property real ambientLight: profileSettings.ambientLight * 0.2

    // How opaque the screen's background is drawn, the text staying as it
    // is: below 1 while the app is not the active one
    // (TerminalWindow.terminalOpacity).
    property real screenOpacity: terminalWindow.terminalOpacity
    // Whether what is under the screen shows through as it fades in or out.
    property bool blending: false
    // Whether parts of the picture may keep their own colors (OwnColors).
    property bool ownColors: false

    property size virtualResolution
    property size marginFraction
    property size screenResolution

    // kterminal's grid is frameGridScale times larger along the longer axis
    // (PreprocessedTerminal.qml), to make up for the frame shrinking it less there.
    // Dividing that out leaves the density what it is for the grid without it.
    property size _frameGridScale: Utils.frameGridScale(profileSettings.frameSize, terminalWindow.normalizedWindowScale, width, height, profileSettings._frameTopBottom)
    property real _screenDensity: Math.min(
        screenResolution.width * _frameGridScale.width / virtualResolution.width,
        screenResolution.height * _frameGridScale.height / virtualResolution.height
    )

    ShaderEffect {
        id: dynamicShader

        property ShaderEffectSource screenBuffer: frameBuffer
        property ShaderEffectSource burnInSource: burnInEffect.effectSource
        property ShaderEffectSource frameSource: terminalFrameLoader.item

        property color fontColor: parent.fontColor
        property color backgroundColor: parent.backgroundColor
        property real screenCurvature: parent.screenCurvature
        property real chromaColor: parent.chromaColor
        property real ambientLight: parent.ambientLight

        property real flickering: profileSettings.flickering
        property real horizontalSync: profileSettings.horizontalSync
        property real horizontalSyncStrength: Utils.lint(0.05, 0.35, horizontalSync)
        property real glowingLine: profileSettings.glowingLine * 0.2

        // Fast burnin properties
        property real burnIn: profileSettings.burnIn
        property real burnInLastUpdate: burnInEffect.lastUpdate
        property real burnInTime: burnInEffect.burnInFadeTime

        property real jitter: profileSettings.jitter
        property size jitterDisplacement: Qt.size(0.007 * jitter, 0.002 * jitter)
        property real staticNoise: profileSettings.staticNoise
        property size scaleNoiseSize: Qt.size((width * 0.75) / (noiseTexture.width * appSettings.windowScaling * profileSettings.totalFontScaling),
                                              (height * 0.75) / (noiseTexture.height * appSettings.windowScaling * profileSettings.totalFontScaling))

        property size virtualResolution: parent.virtualResolution
        property size marginFraction: parent.marginFraction
        property color profileFrameColor: profileSettings.frameColor

        // Rasterization might display oversamping issues if virtual resolution is close to physical display resolution.
        // We progressively disable rasterization from 4x up to 2x resolution.
        property real rasterizationIntensity: Utils.smoothstep(2.0, 4.0, _screenDensity)

        property real time: timeManager ? timeManager.time : 0
        property ShaderEffectSource noiseSource: noiseShaderSource

        property size frameSize: parent.frameSize
        property real frameShininess: profileSettings.frameShininess
        property real bloom: parent.bloomSource ? profileSettings.effectiveBloom * 2.5 : 0
        property real preserveAnsiColors: profileSettings.preserveAnsiColors ? 1.0 : 0.0
        property real screenOpacity: parent.screenOpacity
        property real ownColors: parent.ownColors ? 1.0 : 0.0

        anchors.fill: parent
        blending: parent.blending

        Image {
            id: noiseTexture
            source: "images/allNoise512.png"
            width: 512
            height: 512
            fillMode: Image.Tile
            visible: false
        }
        ShaderEffectSource {
            id: noiseShaderSource
            sourceItem: noiseTexture
            wrapMode: ShaderEffectSource.Repeat
            visible: false
            smooth: true
        }

        vertexShader: "qrc:/shaders/terminal_dynamic.vert.qsb"
        fragmentShader: dynamicFragmentPath()

        onStatusChanged: if (log) console.log(log)
    }

    Loader {
        id: terminalFrameLoader

        active: profileSettings.frameEnabled

        width: staticShader.width
        height: staticShader.height

        sourceComponent: ShaderEffectSource {

            sourceItem: terminalFrame
            hideSource: true
            visible: false
            format: ShaderEffectSource.RGBA

            TerminalFrame {
                id: terminalFrame
                profileSettings: shaderTerminalRoot.profileSettings
                // The text's frame, not one worked out from this item's size: the
                // item is windowScaling times smaller, which made the frame thicker
                // than the gap the text leaves for it.
                frameSize: shaderTerminalRoot.frameSize
                blending: false
                anchors.fill: parent
            }
        }
    }

    ShaderEffect {
        id: staticShader

        width: parent.width * appSettings.windowScaling
        height: parent.height * appSettings.windowScaling

        property ShaderEffectSource source: parent.source
        property ShaderEffectSource bloomSource: parent.bloomSource

        property color fontColor: parent.fontColor
        property color backgroundColor: parent.backgroundColor
        property real bloom: bloomSource ? profileSettings.effectiveBloom * 2.5 : 0

        property real screenCurvature: parent.screenCurvature

        property real chromaColor: profileSettings.chromaColor;

        property real rgbShift: profileSettings.rgbShift * (4.0 / width) * profileSettings.totalFontScaling

        property real screen_brightness: Utils.lint(0.5, 1.5, profileSettings.effectiveBrightness)
        property real frameShininess: profileSettings.frameShininess
        property size frameSize: parent.frameSize
        property real preserveAnsiColors: profileSettings.preserveAnsiColors ? 1.0 : 0.0

        blending: false
        visible: false

        vertexShader: "qrc:/shaders/terminal_static.vert.qsb"
        fragmentShader: staticFragmentPath()

        onStatusChanged: if (log) console.log(log)
    }

    ShaderEffectSource {
        id: frameBuffer
        visible: false
        sourceItem: staticShader
        hideSource: true
    }
}
