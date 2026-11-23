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

// Which simulated devices simulator panes left idle, for Settings >
// Simulator's idle shutdown: one for the app (main.qml). A device is
// counted once a pane uses it (noteUse): shows it anew, boots it, sees its
// screen come up, or sends it a touch, a control or an appearance. One that
// no pane has used for idleMinutes and is booted is idle(), and is no longer
// counted until a pane uses it again, booted or not: one booted again by
// another tool is that tool's. A pane that lets go of a device leaves it
// counted. A device no pane used in this run is never counted: the person
// may be using it from Xcode.
//
// One timer, set for the first device due. When it runs out, the devices
// are looked up once (simulators.refresh(), which asks CoreSimulator in this
// process) to see which of the ones due are booted.
QtObject {
    id: tracker

    /// Minutes a device may go unused before it is idle(); 0 for never.
    /// Changed, every device counted starts its time again.
    property real idleMinutes: 0
    /// The simulated devices (SimulatorDevices): refresh(), and `devices`
    /// with each one's udid and booted.
    property var simulators: null

    /// Booted device `udid` went unused for idleMinutes: shut it down.
    signal idle(string udid)

    // When each device counted was last used, in ms, by its identifier.
    property var _lastUse: ({})
    // Devices whose time ran out, until the devices looked up say which of
    // them are booted (_takeDevices).
    property var _due: []

    /// Device `udid` was used from a simulator pane: its time starts again.
    function noteUse(udid) {
        if (!udid) return
        _lastUse[udid] = Date.now()
        // Set already, the timer runs out no later than this device's
        // time, which only moved on.
        if (!_timer.running) _schedule()
    }

    onIdleMinutesChanged: {
        var now = Date.now()
        for (var i = 0; i < _due.length; i++)
            _lastUse[_due[i]] = now
        _due = []
        for (var id in _lastUse)
            _lastUse[id] = now
        _schedule()
    }

    function _idleMs() {
        return idleMinutes > 0 ? idleMinutes * 60000 : 0
    }

    // The timer, set for the device counted that is due first; stopped when
    // none is, or for never.
    function _schedule() {
        var ms = _idleMs()
        var first = -1
        for (var id in _lastUse)
            if (first < 0 || _lastUse[id] < first) first = _lastUse[id]
        if (ms === 0 || first < 0) {
            _timer.stop()
            return
        }
        // Not less than a moment, should the timer run out a little early.
        _timer.interval = Math.max(250, first + ms - Date.now())
        _timer.restart()
    }

    function _timeUp() {
        var ms = _idleMs()
        if (ms === 0) return
        var now = Date.now()
        var due = []
        for (var id in _lastUse)
            if (now - _lastUse[id] >= ms) due.push(id)
        for (var i = 0; i < due.length; i++)
            delete _lastUse[due[i]]
        if (due.length > 0) {
            _due = _due.concat(due)
            if (simulators) simulators.refresh()
        }
        _schedule()
    }

    // The devices looked up: those due that are booted are idle, unless a
    // pane used one meanwhile, which counts it again.
    function _takeDevices() {
        var due = _due
        _due = []
        if (_idleMs() === 0) return
        var booted = {}
        var list = simulators ? simulators.devices : []
        for (var i = 0; i < list.length; i++)
            if (list[i].booted) booted[list[i].udid] = true
        for (var j = 0; j < due.length; j++)
            if (booted[due[j]] && _lastUse[due[j]] === undefined) idle(due[j])
    }

    property Timer _timer: Timer {
        onTriggered: tracker._timeUp()
    }

    property Connections _devices: Connections {
        target: tracker.simulators
        function onDevicesChanged() {
            if (tracker._due.length > 0) tracker._takeDevices()
        }
    }
}
