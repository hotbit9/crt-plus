// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef CLICKTIMES_H
#define CLICKTIMES_H

class QCoreApplication;

/// Has every TextArea and TextField of `app` hand its text each press of the
/// left button as the Mac gave it, with its time. Left to itself, each keeps
/// a copy of the press, made without a time (QQuickPressHandler, Qt 6.10), to
/// hand its text with the first move or the release. A TextArea's text takes a
/// press timed under the last double click's time and the double-click
/// interval, near where that was, for a triple click's third (the text's
/// top-left corner before any double click, the time 0): a click there would
/// pick the caret's whole paragraph, and a drag from there go on by
/// paragraphs. And either loses its copy to a press held still for the
/// press-and-hold interval: the drag after it would pick nothing. Their
/// pressAndHold, timed on that copy, does not come; no field here takes it.
void keepTextClickTimes(QCoreApplication *app);

#endif // CLICKTIMES_H
