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

// A tooltip in the tab strip's and the title bar's colours, `dark` or light,
// its text drawn as plain text. ToolTip has no textFormat of its own; this one
// lets a tooltip showing untrusted text, such as a tab's title, state
// Text.PlainText where it sets that text (tests/security/security-qml.py
// checks for it there).
ToolTip {
    id: tip
    property bool dark: false
    property int textFormat: Text.PlainText
    contentItem: Text {
        textFormat: tip.textFormat
        text: tip.text
        color: tip.dark ? "#E0E0E0" : "#333333"
    }
    background: Rectangle {
        color: tip.dark ? "#3A3C38" : "#F5F5F5"
        border.color: tip.dark ? "#505350" : "#CCCCCC"
        radius: 4
    }
}
