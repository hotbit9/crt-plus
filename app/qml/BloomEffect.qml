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
import QtQuick
import Qt5Compat.GraphicalEffects

import "utils.js" as Utils

// The bloom of a screen drawn through the terminal's shaders (ShaderTerminal's
// bloomSource): `source`, its picture, blurred. Of a terminal
// (TerminalContainer), and of a Chat View (ChatScreen).
Item {
    id: bloomEffect

    property bool active: false
    /// Made over the frames that follow, not at once.
    property bool asynchronous: true
    property ShaderEffectSource source
    readonly property ShaderEffectSource bloomSource: bloomSourceLoader.item

    anchors.fill: parent

    Loader {
        id: bloomEffectLoader
        active: bloomEffect.active
        asynchronous: bloomEffect.asynchronous
        width: parent.width * appSettings.bloomQuality
        height: parent.height * appSettings.bloomQuality

        sourceComponent: FastBlur {
            radius: Utils.lint(16, 64, appSettings.bloomQuality)
            source: bloomEffect.source
            transparentBorder: true
        }
    }
    Loader {
        id: bloomSourceLoader
        active: bloomEffect.active
        asynchronous: bloomEffect.asynchronous
        sourceComponent: ShaderEffectSource {
            sourceItem: bloomEffectLoader.item
            wrapMode: ShaderEffectSource.Repeat
            hideSource: true
            smooth: true
            visible: false
        }
    }
}
