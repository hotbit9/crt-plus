// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "windowchrome.h"

#include <QGuiApplication>
#include <QScreen>
#include <QWindow>
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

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

void WindowChrome::attach(QWindow *window, QWindow *under) const
{
    @autoreleasepool {
        NSWindow *nsWindow = nativeWindowOf(window), *nsUnder = nativeWindowOf(under);
        if (!nsWindow || !nsUnder || nsWindow.parentWindow == nsUnder)
            return;
        // Qt gives it the yellow button's, which would put it in the Dock
        // without the window it belongs to.
        nsWindow.styleMask &= ~NSWindowStyleMaskMiniaturizable;
        nsWindow.collectionBehavior = (nsWindow.collectionBehavior & ~NSWindowCollectionBehaviorFullScreenPrimary)
                                      | NSWindowCollectionBehaviorFullScreenAuxiliary;
        [nsUnder addChildWindow:nsWindow ordered:NSWindowAbove];
    }
}

void WindowChrome::showOverOtherApps(QWindow *window) const
{
    @autoreleasepool {
        NSWindow *nsWindow = nativeWindowOf(window);
        if (nsWindow)
            nsWindow.collectionBehavior |= NSWindowCollectionBehaviorCanJoinAllApplications;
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

QVariantMap WindowChrome::resizeWindow(QWindow *window, int width, int height) const
{
    const auto outcome = [](const char *what) {
        return QVariantMap{{QStringLiteral("outcome"), QString::fromLatin1(what)}};
    };
    if (!window || !window->screen())
        return outcome("gone");
    if (window->windowStates() & Qt::WindowFullScreen)
        return outcome("full screen");
    if (window->windowStates() & Qt::WindowMinimized)
        return outcome("minimized");

    const QRect room = window->screen()->availableGeometry();
    QRect frame = window->geometry();
    const QSize largest = room.size().expandedTo(window->minimumSize());
    frame.setSize(QSize(width, height).boundedTo(largest).expandedTo(window->minimumSize()));
    // The left and top edges are kept on the screen last: the title bar is there.
    frame.moveLeft(qMax(room.left(), qMin(frame.left(), room.right() - frame.width() + 1)));
    frame.moveTop(qMax(room.top(), qMin(frame.top(), room.bottom() - frame.height() + 1)));
    window->setGeometry(frame);

    QVariantMap done = outcome("ok");
    done.insert(QStringLiteral("width"), window->width());
    done.insert(QStringLiteral("height"), window->height());
    return done;
}

QWindow *WindowChrome::windowAt(const QPointF &point) const
{
    @autoreleasepool {
        // AppKit counts up from the bottom of the screen with the menu bar, Qt
        // down from its top.
        const NSPoint at = NSMakePoint(point.x(), NSMaxY(NSScreen.screens.firstObject.frame) - point.y());
        const NSInteger number = [NSWindow windowNumberAtPoint:at belowWindowWithWindowNumber:0];
        for (QWindow *window : QGuiApplication::topLevelWindows()) {
            if (window->handle() && nativeWindowOf(window).windowNumber == number)
                return window;
        }
        return nullptr;
    }
}

QRect WindowChrome::screenRoomAt(const QPointF &point) const
{
    const QScreen *screen = QGuiApplication::screenAt(point.toPoint());
    return (screen ? screen : QGuiApplication::primaryScreen())->availableGeometry();
}

bool WindowChrome::personIsBusy() const
{
    // The hardware's own events: what an AI tool types into a tab is not among them.
    constexpr CFTimeInterval kTypingSeconds = 3;
    return CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateHIDSystemState, kCGEventKeyDown) < kTypingSeconds
        || NSEvent.pressedMouseButtons != 0 || NSApp.modalWindow != nil;
}

static bool plainMenusOn = false;
static IMP popUpContextMenuImp = nullptr;

// AppKit adds AutoFill and Services to a context menu inside
// +[NSMenu popUpContextMenu:withEvent:forView:], the call QCocoaMenu::showPopup
// makes, unless the menu's allowsContextMenuPlugIns is off. Qt keeps the
// NSMenu to itself, so it is turned off there, on the way in; AppKit reads the
// menu's own flag, not an override of its getter.
void WindowChrome::plainMenus(bool on) const
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const SEL popUp = @selector(popUpContextMenu:withEvent:forView:);
        Method method = class_getClassMethod(NSMenu.class, popUp);
        popUpContextMenuImp = method_setImplementation(method, imp_implementationWithBlock(
            ^(id menuClass, NSMenu *menu, NSEvent *event, NSView *view) {
                if (plainMenusOn)
                    menu.allowsContextMenuPlugIns = NO;
                reinterpret_cast<void (*)(id, SEL, NSMenu *, NSEvent *, NSView *)>(popUpContextMenuImp)(
                    menuClass, popUp, menu, event, view);
            }));
    });
    plainMenusOn = on;
}

static NSView *subviewWithIdentifier(NSView *parent, NSString *identifier)
{
    for (NSView *view in parent.subviews) {
        if ([view.identifier isEqualToString:identifier])
            return view;
    }
    return nil;
}

// Black is the window's background color, which the view holding the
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
