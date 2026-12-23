// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef OPTIONGRIP_H
#define OPTIONGRIP_H

#import <AppKit/AppKit.h>

#include <QVariantList>

class QQuickItem;

// Option-dragging a pane's own edges (SplitPane's edgeGrip) from over a
// native view that covers part of the pane: a browser pane's page
// (NativeWebView's CRTWebView), a file pane's view (FilePaneView's host).
// AppKit gives such a view the presses over it before Qt Quick sees them, and
// Qt's hover need not follow the pointer over it. So the view is told where
// the quarters that have it are and where the pane is drawn (the item's
// optionGripAreas), and there, while Option alone is held and no button is,
// shows the resize cursor for the edge nearest itself, as Qt shows it,
// and hands the left press with Option alone to Qt's view, its drags and
// release with it, leaving the keyboard where it is. Right and other buttons,
// scrolls and gestures stay the view's, as everything is without Option, and
// everywhere while there are no areas. One CRTOptionGrip per view, which it
// calls from its hitTest:, mouseDown:, mouseDragged:, mouseUp:,
// acceptsFirstResponder and viewDidMoveToWindow.

/// The pointer's place, told to the owners of `view`'s tracking areas for
/// moves as AppKit tells them of a move: a WKWebView, whose own object owns
/// them, answers with the page's cursor there. A move sent to the view itself
/// goes on up to Qt's view: WKWebView has no mouseMoved: of its own
/// (measured).
void tellTrackingAreasOfPointer(NSView *view);

/// What a CRTOptionGrip asks of the view it works for.
@protocol CRTOptionGripView <NSObject>
/// The item showing the view, null once it is going; the areas, in the
/// item, where Option alone is the scene's (its optionGripAreas): each a
/// QVariantMap of a "rect" (QRectF), the "pane" (QRectF) where the pane is
/// drawn, which picks the cursor's ways, 1 up and down, 2 left and right, or
/// both (SplitPane._gripZone); and its "dragAxes" while pressed: the way its
/// drag picked once it has, else the cursor's ways where it was pressed, 0
/// for the others.
- (QQuickItem *)gripItem;
- (QVariantList)gripAreas;
/// The view is not hidden, only out of the window (syncNativeFrame).
- (BOOL)gripOffWindow;
/// The resize cursor is gone with the pointer at `point`, in Qt's view, over
/// the view: its own cursor there again.
- (void)gripCursorBack:(NSPoint)point;
@end

@interface CRTOptionGrip : NSObject
/// For `view` (assign), a subview of Qt's view, whose coordinates are the
/// scene's.
- (instancetype)initWithView:(NSView<CRTOptionGripView> *)view;
/// The view is going: its monitor removed, and nothing of it used again.
- (void)detach;

/// Whether `event` is a left press with Option alone held where Option is the
/// scene's, which the scene takes.
- (BOOL)isScenePress:(NSEvent *)event;
/// Whether the pointer, at `point` in Qt's view, is over the view and not
/// over a view above it, such as a window a page opened (CRTWebPopup).
- (BOOL)pointerOverView:(NSPoint)point;
/// The view's hitTest: result `hit` at `point`, in Qt's view, as it should
/// be: the view for a press the scene takes, so that it comes to the view to
/// be handed on; nothing where Option alone is the scene's, no button held,
/// so that a view inside it that checks the view under the pointer before
/// showing its cursor leaves the grip's; `hit` for everything else.
- (NSView *)hitTest:(NSView *)hit at:(NSPoint)point;
/// The view's mouseDown:, mouseDragged: and mouseUp:: YES when the event was
/// handed on to Qt's view, the view's superview, and is not the view's. Set
/// again by each press: one whose release never came, the view taken out of
/// the window meanwhile, hands on nothing of the next.
- (BOOL)handOnDown:(NSEvent *)event;
- (BOOL)handOnDragged:(NSEvent *)event;
- (BOOL)handOnUp:(NSEvent *)event;
/// The cursor once AppKit, Qt and the view are done with the event at hand,
/// which may set theirs: only while it may be the grip's. Also after a
/// change of the area under a pointer that is still.
- (void)cursorSoon;
/// From the view's viewDidMoveToWindow: its monitor, once it has a window.
- (void)viewMovedToWindow;
@end

#endif // OPTIONGRIP_H
