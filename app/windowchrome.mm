// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "windowchrome.h"

#include <QWindow>
#import <AppKit/AppKit.h>

// The view setBackdrop() puts behind a window's content, told apart from the
// window's own views by this.
static NSString *const BackdropBlurId = @"CRTPlusBackdropBlur";

// On macOS a window's id is its view. Asking for it creates the native window.
static NSWindow *nativeWindowOf(QWindow *window)
{
    if (!window)
        return nil;
    NSView *view = reinterpret_cast<NSView *>(window->winId());
    return view.window;
}

void WindowChrome::hideTitle(QWindow *window) const
{
    @autoreleasepool {
        NSWindow *nsWindow = nativeWindowOf(window);
        if (nsWindow)
            nsWindow.titleVisibility = NSWindowTitleHidden;
    }
}

void WindowChrome::titleBarDoubleClicked(QWindow *window) const
{
    @autoreleasepool {
        NSWindow *nsWindow = nativeWindowOf(window);
        if (!nsWindow)
            return;
        // "Maximize" and "Fill" both zoom, and so does the default (unset).
        NSString *action = [[NSUserDefaults standardUserDefaults]
                               stringForKey:@"AppleActionOnDoubleClick"];
        if ([action isEqualToString:@"Minimize"])
            [nsWindow miniaturize:nil];
        else if (![action isEqualToString:@"None"])
            [nsWindow zoom:nil];
    }
}

qreal WindowChrome::titleBarHeight() const
{
    const NSRect content = NSMakeRect(0, 0, 100, 100);
    const NSRect frame = [NSWindow frameRectForContentRect:content
                                                 styleMask:(NSWindowStyleMaskTitled
                                                            | NSWindowStyleMaskClosable
                                                            | NSWindowStyleMaskMiniaturizable
                                                            | NSWindowStyleMaskResizable)];
    return NSHeight(frame) - NSHeight(content);
}

static NSView *subviewWithIdentifier(NSView *parent, NSString *identifier)
{
    for (NSView *view in parent.subviews) {
        if ([view.identifier isEqualToString:identifier])
            return view;
    }
    return nil;
}

// Black is the window's background colour, which the view holding the
// content view (and drawing the title bar) fills the window with, under every
// view in it. The blur is a view in that holder, right under the content
// view; the holder keeps it, and it goes with the window. It is found again
// by its identifier, so it is made once per native window.
void WindowChrome::setBackdrop(QWindow *window, const QRectF &blurRect, bool dark,
                               bool underTerminal, const QVariantList &moreRects) const
{
    @autoreleasepool {
        // Never for a window without its native one, gone or not made yet:
        // winId() would make one.
        if (!window || !window->handle())
            return;
        NSView *content = reinterpret_cast<NSView *>(window->winId());
        NSView *holder = content.superview;
        if (!holder)
            return;

        // Again on every call, should anything have set it back.
        NSWindow *nsWindow = content.window;
        if (![nsWindow.backgroundColor isEqual:NSColor.blackColor])
            nsWindow.backgroundColor = NSColor.blackColor;

        NSVisualEffectView *blur =
            (NSVisualEffectView *)subviewWithIdentifier(holder, BackdropBlurId);
        if (!blur) {
            blur = [[NSVisualEffectView alloc] initWithFrame:NSZeroRect];
            blur.identifier = BackdropBlurId;
            blur.blendingMode = NSVisualEffectBlendingModeBehindWindow;
            blur.hidden = YES;
            [holder addSubview:blur positioned:NSWindowBelow relativeTo:content];
            [blur release];
        }

        // The sidebar's material, plainer while the window is not the key
        // one, as macOS's own sidebars are. Under a see-through terminal, the
        // HUD window's, which lays the least grey (or white) of its own over
        // the desktop (dark: 40% against the sidebar's 80%), so that the
        // terminal's background tints the glass, and blurred while the app
        // is inactive.
        const NSVisualEffectMaterial material = underTerminal ? NSVisualEffectMaterialHUDWindow
                                                              : NSVisualEffectMaterialSidebar;
        if (blur.material != material)
            blur.material = material;
        const NSVisualEffectState state = underTerminal ? NSVisualEffectStateActive
                                                        : NSVisualEffectStateFollowsWindowActiveState;
        if (blur.state != state)
            blur.state = state;
        NSAppearanceName appearance = dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua;
        if (![blur.appearance.name isEqualToString:appearance])
            blur.appearance = [NSAppearance appearanceNamed:appearance];
        if (blurRect.isEmpty()) {
            blur.hidden = YES;
        } else {
            // The content view's coordinates are Qt's: from the top left.
            const NSRect rect = NSMakeRect(blurRect.x(), blurRect.y(),
                                           blurRect.width(), blurRect.height());
            // Keeps its top under the title bar and grows with the window's
            // height between two calls, and with its width too when it spans
            // the window.
            const bool fullWidth = blurRect.left() <= 0 && blurRect.right() >= NSWidth(content.bounds);
            blur.autoresizingMask = fullWidth ? NSViewWidthSizable | NSViewHeightSizable
                                              : NSViewHeightSizable | NSViewMaxXMargin;
            blur.frame = [content convertRect:rect toView:holder];
            blur.hidden = NO;
        }

        // A view more for each of `moreRects`, as the blur's when it is the
        // sidebar's, found again by its number; those past them go. Their
        // places change with the panes', and each change sets them again.
        for (int i = 0;; ++i) {
            NSString *identifier = [NSString stringWithFormat:@"%@.%d", BackdropBlurId, i];
            NSVisualEffectView *more =
                (NSVisualEffectView *)subviewWithIdentifier(holder, identifier);
            if (i >= moreRects.size()) {
                if (!more)
                    break;
                [more removeFromSuperview];
                continue;
            }
            if (!more) {
                more = [[NSVisualEffectView alloc] initWithFrame:NSZeroRect];
                more.identifier = identifier;
                more.blendingMode = NSVisualEffectBlendingModeBehindWindow;
                more.material = NSVisualEffectMaterialSidebar;
                more.state = NSVisualEffectStateFollowsWindowActiveState;
                more.autoresizingMask = NSViewNotSizable;
                [holder addSubview:more positioned:NSWindowBelow relativeTo:content];
                [more release];
            }
            if (![more.appearance.name isEqualToString:appearance])
                more.appearance = [NSAppearance appearanceNamed:appearance];
            const QRectF r = moreRects.at(i).toRectF();
            more.frame = [content convertRect:NSMakeRect(r.x(), r.y(), r.width(), r.height())
                                       toView:holder];
            more.hidden = r.isEmpty();
        }
    }
}
