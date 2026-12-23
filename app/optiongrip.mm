// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "optiongrip.h"

#include <QImage>
#include <QPointF>
#include <QQuickItem>
#include <QRectF>
#include <QVariantMap>

// Whether `flags` hold Option and none of Shift, Control and Command, as
// FileIO::isOptionAlonePressed reads Qt's.
static bool optionAlone(NSEventModifierFlags flags)
{
    return (flags & (NSEventModifierFlagShift | NSEventModifierFlagControl | NSEventModifierFlagOption
                     | NSEventModifierFlagCommand)) == NSEventModifierFlagOption;
}

// Qt's cursor for `axes` (QCocoaCursor::convertCursor), which the pane's
// edge shows over Qt's view: Qt::SizeVerCursor for 1 (up and down),
// Qt::SizeHorCursor for 2 (left and right), Qt::SizeAllCursor for both, the
// image Qt's platform plugin draws it from, with the same hot spot.
static NSCursor *gripCursor(int axes)
{
    if (axes == 3) {
        static NSCursor *all = nil;
        if (!all) {
            const QImage image(QStringLiteral(":/qt-project.org/mac/cursors/images/sizeallcursor.png"));
            CGImageRef cg = image.isNull() ? nullptr : image.toCGImage();
            if (!cg)
                return [NSCursor openHandCursor];
            NSImage *ns = [[NSImage alloc] initWithCGImage:cg size:NSMakeSize(image.width() / image.devicePixelRatio(),
                                                                              image.height() / image.devicePixelRatio())];
            CGImageRelease(cg);
            all = [[NSCursor alloc] initWithImage:ns hotSpot:NSMakePoint(8, 8)];
            [ns release];
        }
        return all;
    }
    if (axes == 2) {
        if (@available(macOS 15, *))
            return [NSCursor frameResizeCursorFromPosition:NSCursorFrameResizePositionLeft
                                              inDirections:NSCursorFrameResizeDirectionsAll];
        return [NSCursor resizeLeftRightCursor];
    }
    if (@available(macOS 15, *))
        return [NSCursor frameResizeCursorFromPosition:NSCursorFrameResizePositionTop
                                          inDirections:NSCursorFrameResizeDirectionsAll];
    return [NSCursor resizeUpDownCursor];
}

// The cursor's ways at `p` in a pane drawn at `pane`, as SplitPane's
// _gripZone has them: 1 up and down by the top or bottom edge, 2 left and
// right by a side, by the nearest; 3, both, further than a quarter of the
// pane's size from every edge.
static int gripZone(const QRectF &pane, const QPointF &p)
{
    const qreal dx = qMin(p.x() - pane.left(), pane.right() - p.x());
    const qreal dy = qMin(p.y() - pane.top(), pane.bottom() - p.y());
    if (dx > pane.width() / 4 && dy > pane.height() / 4)
        return 3;
    return dy <= dx ? 1 : 2;
}

void tellTrackingAreasOfPointer(NSView *view)
{
    NSWindow *window = view.window;
    if (!window)
        return;
    NSEvent *moved = [NSEvent mouseEventWithType:NSEventTypeMouseMoved
                                        location:window.mouseLocationOutsideOfEventStream
                                   modifierFlags:NSEvent.modifierFlags
                                       timestamp:NSProcessInfo.processInfo.systemUptime
                                    windowNumber:window.windowNumber context:nil eventNumber:0
                                      clickCount:0 pressure:0];
    if (!moved)
        return;
    for (NSTrackingArea *area in view.trackingAreas) {
        if ((area.options & NSTrackingMouseMoved) && [area.owner respondsToSelector:@selector(mouseMoved:)])
            [area.owner mouseMoved:moved];
    }
}

@implementation CRTOptionGrip
{
    NSView<CRTOptionGripView> *view;   // assign; nil once detached
    // A press handed on to Qt's view (isScenePress:): its drags and release
    // follow it there; the cursor's ways where it was pressed (inGrip:),
    // shown until its drag picks one (draggedAxes).
    BOOL handingOn;
    int handingAxes;
    // Qt's view, which the press went to (retained while it is handed on):
    // its release goes there even once the view is out of the window.
    NSView *handHost;
    // The resize cursor is the view's (updateCursor).
    BOOL showingGrip;
    id monitor;                        // retained
}

- (instancetype)initWithView:(NSView<CRTOptionGripView> *)theView
{
    self = [super init];
    if (self)
        view = theView;
    return self;
}

- (void)dealloc
{
    [self detach];
    [super dealloc];
}

- (void)detach
{
    [self endHandingOn];
    view = nil;
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    if (monitor) {
        [NSEvent removeMonitor:monitor];
        [monitor release];
        monitor = nil;
    }
}

// The cursor's ways at `point`, in Qt's view, where Option is the scene's
// (gripZone): 1 up and down, 2 left and right, 3 both; 0 where it is the
// view's. Qt's view's coordinates are the scene's, as the view is placed in
// it.
- (int)inGrip:(NSPoint)point
{
    NSView *host = view.superview;
    QQuickItem *item = view ? [view gripItem] : nullptr;
    if (!item || !host)
        return 0;
    const QVariantList areas = [view gripAreas];
    if (areas.isEmpty())
        return 0;
    const QPointF inItem = item->mapFromScene(
        QPointF(point.x, host.isFlipped ? point.y : NSHeight(host.bounds) - point.y));
    for (const QVariant &a : areas) {
        const QVariantMap m = a.toMap();
        if (m.value(QStringLiteral("rect")).toRectF().contains(inItem))
            return gripZone(m.value(QStringLiteral("pane")).toRectF(), inItem);
    }
    return 0;
}

- (BOOL)isScenePress:(NSEvent *)event
{
    return view && event.type == NSEventTypeLeftMouseDown && event.window && event.window == view.window
        && optionAlone(event.modifierFlags)
        && [self inGrip:[view.superview convertPoint:event.locationInWindow fromView:nil]] != 0;
}

// AppKit's own test, which gives Qt's view where the view gives none
// (hitTest:at:).
- (BOOL)pointerOverView:(NSPoint)point
{
    NSView *host = view.superview;
    if (!host || !NSPointInRect([view convertPoint:point fromView:host], view.bounds))
        return NO;
    NSView *hit = [host hitTest:[host convertPoint:point toView:host.superview]];
    return hit == host || [hit isDescendantOf:view];
}

// The cursor's ways with the pointer at `point`, in Qt's view, where
// Option is the scene's (inGrip:); 0 where it is not: Option alone held and
// no button, over the view in the key window.
- (int)optionIsScenesAt:(NSPoint)point
{
    if (!(view && [view gripItem] && view.window.isKeyWindow && !view.hidden && ![view gripOffWindow]
          && optionAlone(NSEvent.modifierFlags) && NSEvent.pressedMouseButtons == 0
          && [self pointerOverView:point]))
        return 0;
    return [self inGrip:point];
}

// A move to keep from everyone (the monitor, viewMovedToWindow): one where
// Option is the scene's. A page answers each move it is told of with its own
// cursor, over the view's, whatever view the pointer is over: WebKit on
// macOS 26 checks no hit view (measured). It is told by WebKit's own object,
// the owner of the view's tracking areas, not through the view, so no
// hitTest: or mouseMoved: of the view's can stop it (measured); the monitor,
// which has the move before AppKit hands it to that owner, can. Qt's view,
// told of the same move, has no use for it there.
- (BOOL)keepsMove:(NSEvent *)event
{
    if (!view || event.type != NSEventTypeMouseMoved || !event.window || event.window != view.window
        || !view.superview)
        return NO;
    return [self optionIsScenesAt:[view.superview convertPoint:event.locationInWindow fromView:nil]] != 0;
}

// The resize cursor while a press is handed on, for the way its drag goes
// (draggedAxes), and where Option is the scene's (optionIsScenesAt:); the
// view's own again once it is not, the pointer over the view
// (gripCursorBack:).
- (void)updateCursor
{
    NSView<CRTOptionGripView> *v = view;
    NSWindow *window = v.window;
    NSView *host = v.superview;
    BOOL over = NO;
    int want = 0;
    NSPoint inHost = NSZeroPoint;
    if (v && [v gripItem] && window && host && !v.hidden && ![v gripOffWindow]) {
        inHost = [host convertPoint:window.mouseLocationOutsideOfEventStream fromView:nil];
        over = [self pointerOverView:inHost];
        // The button too: a release that never came leaves handingOn set
        // until the next press (handOnDown:). Only read here, not cleared:
        // the button may be up already with its mouseUp: still to come,
        // which is the scene's.
        want = handingOn && (NSEvent.pressedMouseButtons & 1) ? [self draggedAxes] : [self optionIsScenesAt:inHost];
    }
    if (want) {
        showingGrip = YES;
        [gripCursor(want) set];
        return;
    }
    if (!showingGrip)
        return;
    showingGrip = NO;
    if (over)
        [v gripCursorBack:inHost];
}

// The cursor's ways for the handed-on press: the way its drag picked, as
// the quarter being dragged tells it ("dragAxes"), once it has; the
// cursor's ways where it was pressed until then.
- (int)draggedAxes
{
    if (view && [view gripItem])
        for (const QVariant &a : [view gripAreas]) {
            const int axes = a.toMap().value(QStringLiteral("dragAxes")).toInt() & 3;
            if (axes)
                return axes;
        }
    return handingAxes;
}

- (void)cursorSoon
{
    if (view && (showingGrip || handingOn || optionAlone(NSEvent.modifierFlags)))
        [self performSelector:@selector(updateCursor) withObject:nil afterDelay:0 inModes:@[NSRunLoopCommonModes]];
}

// Option going down or up and the pointer's moves, wherever the keyboard is
// (flagsChanged: reaches only the first responder), the pointer still or not,
// and AppKit's cursor updates, after which the grip's cursor may be due again
// (cursorSoon); a move where Option is the scene's goes no further
// (keepsMove:). As Option goes down, a page's answer to the move just before
// may still come, over the grip's cursor: that is shown again 50 ms on, the
// answer in by then: it came within 24 ms of its move, 7 ms typically
// (measured, 896 moves). One later still is gone at the next move. The
// handler does not retain this, which removes it as it goes (detach).
- (void)viewMovedToWindow
{
    if (view && !view.window)
        [self endHandingOn];
    if (!view || !view.window || monitor)
        return;
    __block CRTOptionGrip *grip = self;
    monitor = [[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskFlagsChanged | NSEventMaskMouseMoved
                                                             | NSEventMaskCursorUpdate
                                                     handler:^NSEvent *(NSEvent *event) {
        if (!grip->view || ![grip->view gripItem])
            return event;
        [grip cursorSoon];
        if (event.type == NSEventTypeFlagsChanged && optionAlone(event.modifierFlags))
            [grip performSelector:@selector(updateCursor) withObject:nil afterDelay:0.05
                          inModes:@[NSRunLoopCommonModes]];
        return [grip keepsMove:event] ? nil : event;
    }] retain];
}

- (NSView *)hitTest:(NSView *)hit at:(NSPoint)point
{
    if (!hit || [self inGrip:point] == 0)
        return hit;
    NSEvent *event = NSApp.currentEvent;
    if ([self isScenePress:event])
        return view;
    switch (event.type) {
    case NSEventTypeLeftMouseDown:
    case NSEventTypeRightMouseDown:
    case NSEventTypeRightMouseUp:
    case NSEventTypeRightMouseDragged:
    case NSEventTypeOtherMouseDown:
    case NSEventTypeOtherMouseUp:
    case NSEventTypeOtherMouseDragged:
    case NSEventTypeScrollWheel:
    case NSEventTypeMagnify:
    case NSEventTypeSmartMagnify:
    case NSEventTypeRotate:
    case NSEventTypeSwipe:
    case NSEventTypeBeginGesture:
    case NSEventTypeEndGesture:
    case NSEventTypePressure:
    case NSEventTypeQuickLook:
        return hit;
    default:
        break;
    }
    return optionAlone(NSEvent.modifierFlags) && NSEvent.pressedMouseButtons == 0 ? nil : hit;
}

- (BOOL)handOnDown:(NSEvent *)event
{
    handingOn = [self isScenePress:event];
    if (!handingOn)
        return NO;
    handingAxes = [self inGrip:[view.superview convertPoint:event.locationInWindow fromView:nil]];
    [handHost release];
    handHost = [view.superview retain];
    [handHost mouseDown:event];
    [self cursorSoon];
    return YES;
}

- (BOOL)handOnDragged:(NSEvent *)event
{
    if (!handingOn)
        return NO;
    [handHost mouseDragged:event];
    [self cursorSoon];
    return YES;
}

- (BOOL)handOnUp:(NSEvent *)event
{
    if (!handingOn)
        return NO;
    handingOn = NO;
    NSView *host = handHost;
    handHost = nil;
    [host mouseUp:event];
    [host release];
    [self cursorSoon];
    return YES;
}

// The view leaving the window, or going, while a press is handed on: its
// release may never come to it (a pane closed mid-drag), and Qt's view would
// take the button as held until the next press. It is let go there now,
// where the pointer is.
- (void)endHandingOn
{
    if (!handingOn)
        return;
    handingOn = NO;
    NSView *host = handHost;
    handHost = nil;
    NSWindow *window = host.window;
    if (window) {
        NSEvent *up = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp
                                         location:window.mouseLocationOutsideOfEventStream
                                    modifierFlags:NSEvent.modifierFlags
                                        timestamp:NSProcessInfo.processInfo.systemUptime
                                     windowNumber:window.windowNumber context:nil eventNumber:0
                                       clickCount:1 pressure:0];
        if (up)
            [host mouseUp:up];
    }
    [host release];
}
@end
