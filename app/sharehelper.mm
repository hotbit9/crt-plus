// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "sharehelper.h"

#include <QDir>
#include <QFileInfo>
#include <QPointF>
#include <QQuickItem>
#include <QQuickWindow>
#include <QUrl>

#import <AppKit/AppKit.h>

namespace {

// The picker shown last, kept until the next one replaces it: it must outlive
// its menu, which AppKit may leave up after showRelativeToRect: returns.
NSSharingServicePicker *s_picker = nil;

// `path` in the one form both the look on disk and Finder are given: with no
// "." or ".." (a relative path made absolute reads "/cwd/../src/a.c" for a
// compiler's "../src/a.c") and no trailing '/', so the folder itself is the
// item selected. Empty when `path` is not absolute.
QString finderPath(const QString &path)
{
    if (!QDir::isAbsolutePath(path))
        return QString();
    return QDir::cleanPath(path);
}

// The share menu for `items`, below the point (x, y) of `item`. False,
// showing nothing, when the item is not in a shown window.
bool showPicker(NSArray *items, QQuickItem *item, qreal x, qreal y)
{
    if (!item)
        return false;
    QQuickWindow *window = item->window();
    if (!window || !window->isVisible())
        return false;
    // Scene coordinates are the window view's points, origin at the top left;
    // on macOS the window's id is that view, an NSView.
    NSView *view = reinterpret_cast<NSView *>(window->winId());
    if (!view.window)
        return false;
    const QPointF at = item->mapToScene(QPointF(x, y));
    NSRect rect = NSMakeRect(at.x(), at.y(), 1, 1);
    if (!view.isFlipped)
        rect.origin.y = NSHeight(view.bounds) - NSMaxY(rect);
    [s_picker release];
    s_picker = [[NSSharingServicePicker alloc] initWithItems:items];
    // Below the point, whichever way the view's y runs.
    [s_picker showRelativeToRect:rect
                          ofView:view
                   preferredEdge:view.isFlipped ? NSRectEdgeMaxY : NSRectEdgeMinY];
    return true;
}

} // namespace

bool ShareHelper::shareUrl(const QString &url, QQuickItem *item, qreal x, qreal y)
{
    if (!item)
        return false;
    // Encoded here: a page's address as QML has it is QUrl's pretty form, with
    // spaces and other letters NSURL refuses left as they are.
    const QUrl address(url);
    if (!address.isValid() || address.scheme().isEmpty())
        return false;
    NSURL *nsAddress = address.toNSURL();
    if (!nsAddress)
        return false;
    return showPicker(@[nsAddress], item, x, y);
}

bool ShareHelper::shareFile(const QString &path, QQuickItem *item, qreal x, qreal y)
{
    const QString shared = finderPath(path);
    if (shared.isEmpty() || !QFileInfo(shared).isFile())
        return false;
    NSURL *url = [NSURL fileURLWithPath:shared.toNSString()];
    return url && showPicker(@[url], item, x, y);
}

QString ShareHelper::defaultBrowserName() const
{
    NSURL *app = [NSWorkspace.sharedWorkspace
        URLForApplicationToOpenURL:[NSURL URLWithString:@"https://example.com/"]];
    if (!app)
        return QString();
    // Finder's name for it, in the person's language: "Brave Browser", where
    // the bundle's own name is "Brave". Without ".app", which Finder shows
    // when it is set to show every extension.
    NSString *name = [NSFileManager.defaultManager displayNameAtPath:app.path];
    if ([name.pathExtension caseInsensitiveCompare:@"app"] == NSOrderedSame)
        name = name.stringByDeletingPathExtension;
    return QString::fromNSString(name);
}

bool ShareHelper::canShowInFinder(const QString &path) const
{
    const QString shown = finderPath(path);
    return !shown.isEmpty() && QFileInfo::exists(shown);
}

bool ShareHelper::showInFinder(const QString &path)
{
    if (!canShowInFinder(path))
        return false;
    NSURL *url = [NSURL fileURLWithPath:finderPath(path).toNSString()];
    if (!url)
        return false;
    // Brings Finder to the front by itself. Called on the main thread, as
    // everything QML calls is: macOS 26.4 is reported to crash in it when it
    // is called from another, which its documentation allows.
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[url]];
    return true;
}
