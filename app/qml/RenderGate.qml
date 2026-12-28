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

// Activity-driven render gating, of one screen drawn through the terminal's
// shaders: a pane's terminal (PreprocessedTerminal), and its Chat View
// (ChatScreen).
//
// The global timeManager advances the `time` uniform that drives the
// continuously-animated CRT effects and the burn-in decay. Running it
// forever re-renders the full-screen shader every effects-frame even when
// idle, starving the GUI thread under CPU contention (typing lag). A screen
// registers with timeManager (acquire/release) ONLY while it actually needs
// `time` to keep advancing; otherwise the timer stops and the scene
// graph goes idle.
//
// `time` must keep advancing while ANY of these holds:
//   (1) recent activity — the window after the screen's last paint (painted()),
//       so the echo settles and burn-in can begin decaying;
//   (2) a continuously-time-animated effect is enabled (strength > 0):
//       flickering, horizontalSync, staticNoise, jitter, glowingLine — the
//       only terms in terminal_dynamic.{vert,frag} whose output changes with
//       `time` for identical content;
//   (3) burn-in is still decaying — within burnInFadeDuration after the last
//       paint (so we never quiesce mid-fade and freeze a ghost).
//
// CORRECTNESS: quiescing only freezes `time`. A keystroke echo / any PTY
// output repaints kterminal -> its live ShaderEffectSource re-captures and
// the dynamic shader re-composites with the current (frozen) `time` on that
// same frame, so the paint is NEVER delayed by the gate. The same
// paint re-arms the activity window below, which re-acquires and
// resumes the animation for the burn-in decay that follows. Because an
// enabled animated effect keeps the screen permanently registered (predicate
// term 2), `time` only ever freezes when it is irrelevant to output, so the
// freeze is invisible.
//
// A blinking cursor toggles via update(cursorRect) -> paintEvent ->
// imagePainted every ~0.5-1s; each toggle is an on-demand repaint through
// the live source. It re-arms the short activity window (term 1) so `time`
// ticks briefly then re-quiesces between blinks — NOT a continuous full
// render.
Item {
    id: renderGate

    property QtObject profileSettings
    /// Whether the screen shows. One in a tab that is not showing never needs
    /// `time`, so only shown screens keep the shared timer running.
    property bool shown: true
    /// Its BurnInEffect.
    property BurnInEffect burnInEffect

    /// Re-arm on EVERY real paint: a terminal's imagePainted fires after the
    /// FBO is drawn (keystroke echo, PTY output, scroll, cursor-blink toggle),
    /// so this re-acquires immediately with zero added paint latency.
    function painted() {
        _activityTimer.restart()
        if (profileSettings.burnIn > 0)
            _burnInDecayTimer.restart()
    }

    // (2) any continuously-time-animated effect enabled for this pane.
    readonly property bool hasAnimatedEffect:
        profileSettings.flickering > 0
        || profileSettings.horizontalSync > 0
        || profileSettings.staticNoise > 0
        || profileSettings.jitter > 0
        || profileSettings.glowingLine > 0

    // (1) recent-activity window and (3) burn-in fade window, expressed as
    // the running state of their respective timers.
    property bool activityActive: false
    property bool burnInDecaying: false

    // Combined "this screen needs `time` to keep advancing" predicate.
    readonly property bool renderActive:
        shown && (hasAnimatedEffect || activityActive || burnInDecaying)

    // Register/deregister with the single global timeManager on each edge of
    // renderActive. One acquire is paired with exactly one release.
    property bool _registered: false
    function _sync() {
        if (renderActive === _registered) return
        if (renderActive) timeManager.acquire()
        else timeManager.release()
        _registered = renderActive
    }
    onRenderActiveChanged: _sync()
    Component.onCompleted: _sync()
    Component.onDestruction: { if (_registered) { timeManager.release(); _registered = false } }

    // Short window kept alive (re-armed) after every paint. Long
    // enough to bridge several effectsFrameSkip `time` updates so the echo
    // settles and burn-in starts decaying; short enough that an idle blinking
    // cursor re-quiesces between blinks.
    Timer {
        id: _activityTimer
        interval: 350
        repeat: false
        onRunningChanged: renderGate.activityActive = running
    }

    // Keeps `time` advancing until the burn-in fade fully completes after the
    // last paint. burnInFadeTime = 1 / fadeDurationSeconds (see BurnInEffect),
    // so the fade lasts 1000 / burnInFadeTime ms. A small margin guarantees the
    // final (fully-decayed) frame is rendered past the shader's clamp threshold.
    // Clamped to >= 1ms so the timer never degenerates into the Qt "interval 0 =
    // fire continuously" spin if burnInFadeTime is momentarily huge.
    Timer {
        id: _burnInDecayTimer
        interval: Math.max(1, (1000 / Math.max(renderGate.burnInEffect ? renderGate.burnInEffect.burnInFadeTime : 1, 0.0001)) + 120)
        repeat: false
        onRunningChanged: renderGate.burnInDecaying = running
    }
    // If burn-in is turned off mid-fade, stop holding `time` for a decay that no
    // longer renders (the burn-shader variant is unloaded). Re-arm happens on the
    // next paint once burnIn > 0 again.
    Connections {
        target: renderGate.profileSettings
        function onBurnInChanged() {
            if (renderGate.profileSettings.burnIn <= 0)
                _burnInDecayTimer.stop()
        }
    }
}
