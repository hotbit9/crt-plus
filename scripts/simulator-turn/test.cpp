// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// turnedAnew (app/simulatorturn.h), as SimulatorView's session uses it: a
// screen attached to, read at the attach and at each poll, and turns made
// here. Reads are -uiOrientation's: 1 upright, 3 its bottom along the right
// edge, 4 along the left, 0 none.
#include "../../app/simulatorturn.h"

#include <cstdio>
#include <string>

namespace {

int failures = 0;
void same(unsigned int got, unsigned int want, const std::string &what)
{
    const bool ok = got == want;
    failures += !ok;
    std::printf("%s  %s", ok ? "ok   " : "FAIL ", what.c_str());
    if (!ok)
        std::printf(": %u, not %u", got, want);
    std::printf("\n");
}

// The session's part: what is drawn (as the reads name it, else what a turn
// made here gave), and the last read.
struct Screen {
    bool primary;
    unsigned int drawn;
    unsigned int last = 0;
    void attach(bool isPrimary, unsigned int read, unsigned int asHeld)
    {
        primary = isPrimary;
        last = 0;
        drawn = !primary && turnedAnew(read, last) ? read : asHeld;
    }
    void poll(unsigned int read)
    {
        if (!primary && turnedAnew(read, last))
            drawn = read;
    }
    void turnHere(unsigned int asHeld) { drawn = asHeld; }
};

} // namespace

int main()
{
    Screen s;
    // ---- the inner screen: home screen upright, then an app turns it
    s.attach(false, 1, 3);
    same(s.drawn, 1, "the home screen, upright as read at the attach");
    s.poll(1);
    same(s.drawn, 1, "read again, the same: as it was");
    s.poll(3);
    same(s.drawn, 3, "an app started, its content turned: drawn turned");
    s.poll(3);
    same(s.drawn, 3, "and stays");
    // ---- a turn made here, read late
    s.turnHere(4);
    same(s.drawn, 4, "turned here: drawn as now held");
    s.poll(3);
    same(s.drawn, 4, "a read made before the content turned: no flicker back");
    s.poll(4);
    same(s.drawn, 4, "the content turned with it");
    s.turnHere(1);
    s.poll(4);
    same(s.drawn, 1, "turned here again, read late again: kept");
    s.poll(1);
    same(s.drawn, 1, "then read so");
    s.poll(0);
    same(s.drawn, 1, "no read: as it was");
    // ---- folded: the cover screen, the primary one
    s.attach(true, 3, 1);
    same(s.drawn, 1, "folded: drawn as the device is held, whatever is read");
    s.poll(4);
    same(s.drawn, 1, "and polls change nothing on the primary screen");
    s.turnHere(3);
    s.poll(1);
    same(s.drawn, 3, "a turn on it stays");
    // ---- unfolded again
    s.attach(false, 1, 4);
    same(s.drawn, 1, "open again: the inner screen as read at the attach");
    s.poll(4);
    same(s.drawn, 4, "and as it turns after");
    // ---- an inner screen that says nothing at the attach
    s.attach(false, 0, 3);
    same(s.drawn, 3, "no read at the attach: as the device is held");
    s.poll(1);
    same(s.drawn, 1, "the first read: drawn as read");
    std::printf(failures ? "FAILED: %d\n" : "PASSED\n", failures);
    return failures ? 1 : 0;
}
