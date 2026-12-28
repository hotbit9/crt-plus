// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef SIMULATORTURN_H
#define SIMULATORTURN_H

/// Of a screen other than a device's primary one, which is drawn as its
/// content is turned (SimulatorView): whether to draw it as turned anew. Its
/// content's turn, its display's -screenProperties -uiOrientation, is read
/// at the attach and at each poll; `read` is the one read now, 0 when none
/// could be, and `last` the one read before, which `read` then becomes.
/// Only a read that differs from the last turns the picture: the home
/// screen stays upright however the device is held, and an app that starts
/// on it turns it later. A turn made here (SimulatorView rotate()) draws the
/// screen as the device is now held and leaves `last` as it was, so a read
/// made before the content has turned with it changes nothing, and the one
/// after it does.
inline bool turnedAnew(unsigned int read, unsigned int &last)
{
    if (read == 0 || read == last)
        return false;
    last = read;
    return true;
}

#endif // SIMULATORTURN_H
