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
import QtQuick.Shapes

import "../utils.js" as Utils

// The mark of where a repository is hosted, "github", "bitbucket" or "git"
// (Utils.gitHostIcons), filled with `color` in a square `width` wide: before
// a branch on a sidebar card and in a pane's header.
Item {
    id: hostIcon
    property string host: "git"
    property color color: "white"
    readonly property var icon: Utils.gitHostIcons[host] || Utils.gitHostIcons["git"]
    height: width
    Shape {
        preferredRendererType: Shape.CurveRenderer
        transformOrigin: Item.TopLeft
        scale: hostIcon.width / hostIcon.icon.size
        ShapePath {
            strokeWidth: -1
            fillColor: hostIcon.color
            fillRule: ShapePath.OddEvenFill
            PathSvg { path: hostIcon.icon.path }
        }
    }
}
