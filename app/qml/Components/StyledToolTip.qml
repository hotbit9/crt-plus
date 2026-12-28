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
import QtQuick.Controls

// The app's tooltip: white on a fill of its own that nothing under it shows
// through, so that it reads the same over a light or a dark bar, or over a
// page, its text drawn as plain text. ToolTip has no textFormat of its own;
// this one lets a tooltip showing untrusted text, such as a tab's title, state
// Text.PlainText where it sets that text (the security tests check for it
// there). The system's own colors are not used: in the dark its fill is a
// quarter of white and its text black.
ToolTip {
    id: tip
    property int textFormat: Text.PlainText
    /// Its text's color, for a contentItem of another kind.
    readonly property color textColor: "#FFFFFF"
    contentItem: Text {
        textFormat: tip.textFormat
        text: tip.text
        color: tip.textColor
    }
    background: Rectangle {
        color: "#3A3C38"
        border.color: "#505350"
        radius: 4
    }
}
