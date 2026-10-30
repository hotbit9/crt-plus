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
import QtQuick


QtObject {
    id: timeManager

    // Activity-driven render gating.
    //
    // This is a SINGLE global object shared by every terminal pane (one per
    // window / tab / split). The `time` uniform it advances, in seconds, drives
    // the continuously-animated CRT effects (flickering, horizontalSync,
    // staticNoise, jitter, glowingLine) and the burn-in decay in the dynamic
    // shader.
    //
    // Each pane registers itself via acquire()/release() while it is shown and
    // needs continuous time (recent terminal activity, an enabled time-animated
    // effect, or an in-progress burn-in fade). `enableTimer` is on iff at least
    // one pane is registered. When all panes quiesce, `time` freezes and the
    // scene graph goes idle.
    //
    // Correctness note: quiescing only freezes `time`. A keystroke echo or any
    // PTY output still repaints `kterminal`, whose live ShaderEffectSource
    // re-captures and re-composites the dynamic shader with the current (frozen)
    // `time` on that very frame — so the paint is never delayed by the timer.
    property int _activeRenderers: 0
    property bool enableTimer: _activeRenderers > 0

    // Per-pane registration. Callers must pair every acquire() with exactly one
    // release(); PreprocessedTerminal gates these on a single boolean edge so
    // they stay balanced.
    function acquire() { _activeRenderers += 1 }
    function release() { if (_activeRenderers > 0) _activeRenderers -= 1 }

    // `time` MUST be monotonically non-decreasing: the burn-in decay
    // (clamp((time - burnInLastUpdate)*rate)) and BurnInEffect's
    // `if (newTime > lastUpdate)` guard break on a backward jump. Each tick adds
    // the time since the previous tick, never negative, so a wall-clock change
    // cannot move it back.
    property real time: 0
    property real _lastTick: 0

    // A plain timer, not a FrameAnimation. A FrameAnimation runs script on the
    // GUI thread on every display refresh (60-120 times a second) for as long as
    // an animated effect is on, and that work competes with input handling when
    // other processes load every core. The effects only need a new `time` every
    // `effectsFrameSkip` frames of a 60 Hz display; under load a late tick is
    // simply skipped rather than queued.
    property var frameDriver: Timer {
        interval: Math.max(1, appSettings.effectsFrameSkip) * 1000 / 60
        repeat: true
        running: timeManager.enableTimer
        onRunningChanged: if (running) timeManager._lastTick = Date.now()
        onTriggered: {
            var now = Date.now()
            // Clamped so a stalled or suspended app resumes with one ordinary
            // step instead of a jump.
            var step = Math.min(Math.max(now - timeManager._lastTick, 0), 250)
            timeManager._lastTick = now
            timeManager.time += step / 1000
        }
    }
}
