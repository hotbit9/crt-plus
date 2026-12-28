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
import QtQuick 2.2

// Item `of` drawn again over itself, for a Chat View drawn through the
// terminal's shaders (ChatScreen) in a profile of one phosphor: they draw this
// part in its own colors, not in the profile's (terminal_dynamic.frag,
// ownColors). It takes no input.
ShaderEffect {
    id: ownColors
    property Item of: null
    property ShaderEffectSource source: picture
    // In it, not in the property alone: `of` would then stay in the window its
    // tab leaves for another (TabPane).
    ShaderEffectSource {
        id: picture
        sourceItem: ownColors.of
        visible: false
        smooth: true
    }
    // Its pixels as they are, their alpha with them.
    blending: false
    fragmentShader: "qrc:/shaders/own_colors.frag.qsb"
    onStatusChanged: if (log) console.log(log)
}
