/*
    Copyright (c) 2026 Alex Fabri
    https://crtplus.fromhelloworld.com
    https://github.com/hotbit9

    This file is part of CRT Plus.

    CRT Plus is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    CRT Plus is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with CRT Plus.  If not, see <http://www.gnu.org/licenses/>.
*/

#ifndef CRT_TAB_MOVE_H
#define CRT_TAB_MOVE_H

#include <cstdint>

// A tab moved for an AI tool: one action more of MSG_TAB_ACTION_REQ and one of
// MSG_BROWSER_REQ. The daemon passes both on unread, as it does every action but
// 0, so they are not in local_protocol.h, which it is built from: a new daemon
// ends all that runs in the old one. An action added there takes neither number.
//
// Args {"to_window_of"?, "position"?}: the target's tab goes to the window that
// holds the tab "to_window_of", into place "position" of its tab bar, counted from
// 1 (left out or past the end, the last), or without "to_window_of" to a window of
// its own. In a window it is in already it changes places there. Its panes go as
// they are, their sessions attached all along. The tab is one TAB_ACTION_SHOW_TAB
// would take, under the same conditions; the window may be anyone's, as for
// TAB_ACTION_RESIZE_WINDOW. No window comes to the front for it, but the person
// goes along with the tab they are in. TAB_ACTION_FAILED also for a window's only
// tab with no window to go to, and while the window it would leave empty has a
// note. Result: {"window_title", "index" (its place there now, from 0), "tabs" (how
// many that window has now), "emptied": bool (the window it left closed, as it was
// the only tab)}.
inline constexpr uint8_t TAB_ACTION_MOVE_TAB = 0x05;

// The same for a tab of browser, simulator, Android or file panes alone, named by
// "tab_id" as PANE_TAB_SHOW has it, and with its "title" in the result.
inline constexpr uint8_t PANE_TAB_MOVE = 0x39;

#endif
