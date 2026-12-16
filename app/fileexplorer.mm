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
#import "fileexplorer.h"

#include <QCoreApplication>
#include <QSettings>

#import <CoreServices/CoreServices.h>

#include <algorithm>
#include <cerrno>
#include <climits>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>

#include <sys/stat.h>

namespace {

NSString *tr(const char *text)
{
    return QCoreApplication::translate("FileExplorer", text).toNSString();
}

// Whether hidden files are listed, in every pane's explorer, from one to the
// next launch (Show Hidden Files).
const char *const ShowsHiddenSetting = "filePanes/explorerShowsHidden";

constexpr CGFloat BarHeight = 28;
constexpr CGFloat RowHeight = 20;

// Whether the person asked for less motion (System Settings > Accessibility >
// Display > Reduce Motion): then rows come and go, and folders open and
// close, at once.
BOOL reducesMotion()
{
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

// Whether a file is at `to` other than the one at `from`, to be renamed to
// it. Under the same name in another case it is the one at `from` on a disk
// that does not tell case apart, and can be another on one that does. A link
// counts itself, not what it leads to, as rename(2) takes it.
bool takenByAnother(NSString *to, NSString *from)
{
    struct stat there, moving;
    if (::lstat(to.fileSystemRepresentation, &there) != 0)
        return false;
    return [to compare:from options:NSCaseInsensitiveSearch] != NSOrderedSame
        || ::lstat(from.fileSystemRepresentation, &moving) != 0
        || there.st_dev != moving.st_dev || there.st_ino != moving.st_ino;
}

} // namespace

// A file or folder in the tree. The tree owns its nodes (NSOutlineView does
// not retain its items); a folder's are listed (children) once it is opened.
@interface CRTFileNode : NSObject
{
@public
    NSString *path;                       // retained, canonical
    NSString *name;                       // retained
    BOOL directory;                       // a folder, or a link to one
    BOOL expanded;                        // open, as the person left it
    NSMutableArray<CRTFileNode *> *children;   // retained; nil until listed
    NSImage *icon;                        // retained, once drawn
}
@end

@implementation CRTFileNode
- (void)dealloc
{
    [path release];
    [name release];
    [children release];
    [icon release];
    [super dealloc];
}
@end

// FSEvents' context: the stream retains it, and calls back through it to
// the explorer, which -unwatch cuts before the explorer goes.
@interface CRTFileWatchBox : NSObject
{
@public
    CRTFileExplorer *explorer;   // assign
}
@end

@implementation CRTFileWatchBox
@end

// The selected row in the colours of the pane, its text drawn as on any
// other row (not inverted, as on the system's selection).
@interface CRTFileExplorerRow : NSTableRowView
{
@public
    CRTFileExplorer *explorer;   // assign
}
@end

// Return opens the file selected (or a folder); Command-C copies its path.
@interface CRTFileOutline : NSOutlineView
{
@public
    CRTFileExplorer *explorer;   // assign
}
@end

@interface CRTFileExplorer () <NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate>
{
@public
    NSString *_root;
    BOOL _showsHidden;
    BOOL _watching;
    CRTFileNode *rootNode;          // retained
    NSScrollView *scroll;           // retained
    CRTFileOutline *outline;        // retained
    NSView *bar;                    // retained
    NSButton *upButton;             // retained
    NSButton *rootButton;           // retained
    NSMenu *contextMenu;            // retained
    NSColor *textColor;             // retained
    NSColor *backgroundColor;       // retained
    NSColor *ruleColor;             // retained
    NSColor *selectionColor;        // retained
    NSColor *activeSelectionColor;  // retained
    NSFont *font;                   // retained
    FSEventStreamRef stream;
    CRTFileWatchBox *watchBox;      // retained
    BOOL reloading;                 // the tree re-opening what was open
}
- (void)openSelected;
- (void)toggleFolder:(CRTFileNode *)node;
- (void)copySelectedPath;
- (void)diskChangedIn:(NSSet<NSString *> *)folders everything:(BOOL)everything;
@end

@implementation CRTFileExplorerRow
- (void)drawSelectionInRect:(NSRect)dirtyRect
{
    NSColor *tint = self.emphasized ? explorer->activeSelectionColor : explorer->selectionColor;
    if (!tint)
        return;
    [tint setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 4, 0) xRadius:4 yRadius:4] fill];
}

- (NSBackgroundStyle)interiorBackgroundStyle
{
    return NSBackgroundStyleNormal;
}
@end

@implementation CRTFileOutline
- (void)keyDown:(NSEvent *)event
{
    const NSEventModifierFlags mods = event.modifierFlags
        & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption);
    if ((event.keyCode == 36 || event.keyCode == 76) && !mods) {   // Return, Enter
        [explorer openSelected];
        return;
    }
    [super keyDown:event];
}

- (void)copy:(id)sender
{
    [explorer copySelectedPath];
}

// Not every folder in it as well, as Option-clicking a triangle would: the
// home folder's, say, would all be listed at once.
- (void)expandItem:(id)item expandChildren:(BOOL)expandChildren
{
    [super expandItem:item expandChildren:NO];
}

- (void)collapseItem:(id)item collapseChildren:(BOOL)collapseChildren
{
    [super collapseItem:item collapseChildren:NO];
}
@end

// What a folder's change on disk was (FSEvents, on the main queue): the
// folders whose contents changed, or that all must be looked at again.
static void explorerEvents(ConstFSEventStreamRef, void *info, size_t count, void *paths,
                           const FSEventStreamEventFlags flags[], const FSEventStreamEventId[])
{
    CRTFileWatchBox *box = (CRTFileWatchBox *)info;
    CRTFileExplorer *explorer = box ? box->explorer : nil;
    if (!explorer)
        return;
    @autoreleasepool {
        char **list = static_cast<char **>(paths);
        NSMutableSet<NSString *> *folders = [NSMutableSet set];
        BOOL everything = NO;
        const FSEventStreamEventFlags lost = kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged
                                             | kFSEventStreamEventFlagUserDropped
                                             | kFSEventStreamEventFlagKernelDropped;
        for (size_t i = 0; i < count; ++i) {
            if (flags[i] & lost)
                everything = YES;
            NSString *path = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:list[i]
                                                                                       length:strlen(list[i])];
            while (path.length > 1 && [path hasSuffix:@"/"])
                path = [path substringToIndex:path.length - 1];
            if (path.length)
                [folders addObject:path];
        }
        [explorer diskChangedIn:folders everything:everything];
    }
}

@implementation CRTFileExplorer

@synthesize owner;

+ (NSString *)canonicalPath:(NSString *)path
{
    if (!path.length)
        return @"";
    NSString *full = path.stringByExpandingTildeInPath;
    if (!full.absolutePath)
        full = [[NSFileManager defaultManager].currentDirectoryPath stringByAppendingPathComponent:full];
    // Not stringByStandardizingPath: it takes "/private" off again.
    NSString *head = full;
    NSString *rest = @"";
    while (head.length > 0) {
        char resolved[PATH_MAX];
        if (realpath(head.fileSystemRepresentation, resolved)) {
            NSString *real = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:resolved
                                                                                         length:strlen(resolved)];
            return rest.length ? [real stringByAppendingPathComponent:rest] : real;
        }
        if ([head isEqualToString:@"/"])
            break;
        rest = rest.length ? [head.lastPathComponent stringByAppendingPathComponent:rest] : head.lastPathComponent;
        head = head.stringByDeletingLastPathComponent;
    }
    return full;
}

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (!self)
        return nil;
    _showsHidden = QSettings().value(QLatin1String(ShowsHiddenSetting), false).toBool();
    _watching = YES;
    font = [[NSFont systemFontOfSize:12] retain];
    textColor = [[NSColor labelColor] retain];
    self.accessibilityRole = NSAccessibilityGroupRole;
    self.accessibilityLabel = tr("File Explorer");

    bar = [[NSView alloc] initWithFrame:NSZeroRect];
    upButton = [[NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"chevron.up"
                                                    accessibilityDescription:tr("Enclosing Folder")]
                                   target:self
                                   action:@selector(goUp:)] retain];
    upButton.bordered = NO;
    upButton.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:11
                                                                                   weight:NSFontWeightSemibold];
    upButton.toolTip = tr("Enclosing Folder");
    upButton.accessibilityLabel = tr("Enclosing Folder");
    [bar addSubview:upButton];
    rootButton = [[NSButton buttonWithTitle:@"" target:self action:@selector(showRootMenu:)] retain];
    rootButton.bordered = NO;
    rootButton.alignment = NSTextAlignmentLeft;
    rootButton.imagePosition = NSImageLeading;
    rootButton.imageHugsTitle = YES;
    rootButton.cell.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [bar addSubview:rootButton];
    [self addSubview:bar];

    scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.hasVerticalScroller = YES;
    scroll.hasHorizontalScroller = NO;
    scroll.autohidesScrollers = YES;
    scroll.borderType = NSNoBorder;
    scroll.drawsBackground = YES;
    outline = [[CRTFileOutline alloc] initWithFrame:NSZeroRect];
    outline->explorer = self;
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
    column.resizingMask = NSTableColumnAutoresizingMask;
    [outline addTableColumn:column];
    outline.outlineTableColumn = column;
    outline.headerView = nil;
    outline.style = NSTableViewStylePlain;
    outline.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    outline.rowSizeStyle = NSTableViewRowSizeStyleCustom;
    outline.rowHeight = RowHeight;
    outline.intercellSpacing = NSMakeSize(0, 0);
    outline.indentationPerLevel = 12;
    outline.autoresizesOutlineColumn = NO;
    outline.focusRingType = NSFocusRingTypeNone;
    outline.allowsMultipleSelection = NO;
    outline.allowsEmptySelection = YES;
    outline.allowsTypeSelect = YES;
    outline.accessibilityLabel = tr("Files");
    outline.dataSource = self;
    outline.delegate = self;
    outline.target = self;
    outline.action = @selector(rowClicked:);
    // Out to another pane or to Finder, as a copy: Finder would move a file
    // it is offered to move.
    [outline setDraggingSourceOperationMask:NSDragOperationCopy forLocal:YES];
    [outline setDraggingSourceOperationMask:NSDragOperationCopy forLocal:NO];
    contextMenu = [[NSMenu alloc] initWithTitle:@""];
    contextMenu.delegate = self;
    contextMenu.autoenablesItems = NO;
    outline.menu = contextMenu;
    scroll.documentView = outline;
    [self addSubview:scroll];
    [self updateBar];
    return self;
}

- (void)dealloc
{
    [self tearDown];
    [_root release];
    [rootNode release];
    [scroll release];
    [outline release];
    [bar release];
    [upButton release];
    [rootButton release];
    [contextMenu release];
    [textColor release];
    [backgroundColor release];
    [ruleColor release];
    [selectionColor release];
    [activeSelectionColor release];
    [font release];
    [super dealloc];
}

- (void)tearDown
{
    [self unwatch];
    owner = nil;
    outline.dataSource = nil;
    outline.delegate = nil;
    outline.target = nil;
    outline->explorer = nil;
    contextMenu.delegate = nil;
    upButton.target = nil;
    rootButton.target = nil;
}

- (BOOL)isFlipped
{
    return YES;
}

- (BOOL)isOpaque
{
    return YES;
}

// Its last column of pixels is the line between it and the file, as the one
// under the bar: drawn, not layers, so that a frozen pane's picture
// (FilePaneView::setFrozen, cacheDisplayInRect:) has them.
- (void)setFrameSize:(NSSize)size
{
    [super setFrameSize:size];
    const CGFloat w = std::max<CGFloat>(0, size.width - 1), h = size.height;
    bar.frame = NSMakeRect(0, 0, w, BarHeight);
    upButton.frame = NSMakeRect(4, (BarHeight - 22) / 2, 22, 22);
    rootButton.frame = NSMakeRect(28, (BarHeight - 22) / 2, std::max<CGFloat>(0, w - 34), 22);
    scroll.frame = NSMakeRect(0, BarHeight + 1, w, std::max<CGFloat>(0, h - BarHeight - 1));
    [outline sizeLastColumnToFit];
}

- (void)drawRect:(NSRect)dirtyRect
{
    [(backgroundColor ?: [NSColor windowBackgroundColor]) setFill];
    NSRectFill(NSIntersectionRect(dirtyRect, self.bounds));
    [(ruleColor ?: [NSColor separatorColor]) setFill];
    NSRectFill(NSMakeRect(0, BarHeight, NSWidth(self.bounds) - 1, 1));
    NSRectFill(NSMakeRect(NSWidth(self.bounds) - 1, 0, 1, NSHeight(self.bounds)));
}

- (void)setText:(NSColor *)text background:(NSColor *)background rule:(NSColor *)ruleColour
      selection:(NSColor *)selection activeSelection:(NSColor *)activeSelection
{
    [textColor release];
    textColor = [text retain];
    [backgroundColor release];
    backgroundColor = [background retain];
    [ruleColor release];
    ruleColor = [ruleColour retain];
    [selectionColor release];
    selectionColor = [selection retain];
    [activeSelectionColor release];
    activeSelectionColor = [activeSelection retain];
    self.needsDisplay = YES;
    scroll.backgroundColor = background;
    outline.backgroundColor = background;
    upButton.contentTintColor = text;
    [self updateBar];
    [outline enumerateAvailableRowViewsUsingBlock:^(NSTableRowView *rowView, NSInteger) {
        NSTableCellView *cell = [rowView viewAtColumn:0];
        cell.textField.textColor = text;
        rowView.needsDisplay = YES;
    }];
}

// ---- the root ---------------------------------------------------------------

- (NSString *)root
{
    return _root;
}

- (void)setRoot:(NSString *)root
{
    NSString *path = [CRTFileExplorer canonicalPath:root];
    BOOL folder = NO;
    if (!path.length || ![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] || !folder)
        return;
    if ([path isEqualToString:_root])
        return;
    [_root release];
    _root = [path copy];
    // The tree before: let go once the outline has (reloadData).
    [rootNode autorelease];
    rootNode = [[CRTFileNode alloc] init];
    rootNode->path = [path copy];
    rootNode->name = [path.lastPathComponent copy];
    rootNode->directory = YES;
    rootNode->expanded = YES;
    reloading = YES;
    [outline reloadData];
    reloading = NO;
    [outline scrollRowToVisible:0];
    [self updateBar];
    [self watch];
}

- (BOOL)containsPath:(NSString *)path
{
    if (!_root.length || !path.length)
        return NO;
    NSString *real = [CRTFileExplorer canonicalPath:path];
    if ([real isEqualToString:_root] || [_root isEqualToString:@"/"])
        return [real hasPrefix:@"/"];
    return [real hasPrefix:[_root stringByAppendingString:@"/"]];
}

// The person's choice of root: the pane is told (explorerRootChanged:).
- (void)changeRootTo:(NSString *)path
{
    NSString *before = [[_root copy] autorelease];
    self.root = path;
    if (![_root isEqualToString:before])
        [owner explorerRootChanged:self];
}

- (void)updateBar
{
    NSString *name = _root.length ? [[NSFileManager defaultManager] displayNameAtPath:_root] : @"";
    NSColor *colour = textColor ?: [NSColor labelColor];
    rootButton.attributedTitle = [[[NSAttributedString alloc]
        initWithString:name
            attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold],
                         NSForegroundColorAttributeName: colour}] autorelease];
    NSImage *icon = _root.length ? [[[[NSWorkspace sharedWorkspace] iconForFile:_root] copy] autorelease] : nil;
    icon.size = NSMakeSize(16, 16);
    rootButton.image = icon;
    rootButton.toolTip = _root;
    rootButton.accessibilityLabel = [NSString stringWithFormat:tr("Folder: %@"), name];
    upButton.enabled = _root.length > 1;
}

- (void)goUp:(id)sender
{
    if (_root.length > 1)
        [self changeRootTo:_root.stringByDeletingLastPathComponent];
}

// The root's menu: it and the folders it is in, to the disk's top, which one
// chosen makes the root; Choose Folder…; Show Hidden Files.
- (void)showRootMenu:(id)sender
{
    if (!_root.length)
        return;
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    menu.autoenablesItems = NO;
    NSFileManager *files = [NSFileManager defaultManager];
    for (NSString *folder = _root;; folder = folder.stringByDeletingLastPathComponent) {
        NSMenuItem *item = [menu addItemWithTitle:[files displayNameAtPath:folder]
                                           action:@selector(chooseEnclosing:)
                                    keyEquivalent:@""];
        item.target = self;
        item.representedObject = folder;
        NSImage *icon = [[[[NSWorkspace sharedWorkspace] iconForFile:folder] copy] autorelease];
        icon.size = NSMakeSize(16, 16);
        item.image = icon;
        item.state = folder == _root ? NSControlStateValueOn : NSControlStateValueOff;
        if (folder.length <= 1)
            break;
    }
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *choose = [menu addItemWithTitle:tr("Choose Folder…") action:@selector(chooseFolder:) keyEquivalent:@""];
    choose.target = self;
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *hidden = [menu addItemWithTitle:tr("Show Hidden Files") action:@selector(toggleHidden:)
                                  keyEquivalent:@""];
    hidden.target = self;
    hidden.state = _showsHidden ? NSControlStateValueOn : NSControlStateValueOff;
    const CGFloat below = rootButton.isFlipped ? NSHeight(rootButton.bounds) + 4 : -4;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, below) inView:rootButton];
}

- (void)chooseEnclosing:(NSMenuItem *)item
{
    if ([item.representedObject isKindOfClass:[NSString class]])
        [self changeRootTo:item.representedObject];
}

- (void)chooseFolder:(id)sender
{
    // Once the menu is gone: a modal panel inside its action would hold it.
    [self retain];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (owner) {
            NSOpenPanel *panel = [NSOpenPanel openPanel];
            panel.canChooseFiles = NO;
            panel.canChooseDirectories = YES;
            panel.allowsMultipleSelection = NO;
            panel.canCreateDirectories = YES;
            panel.prompt = tr("Choose");
            if (_root.length)
                panel.directoryURL = [NSURL fileURLWithPath:_root isDirectory:YES];
            if ([panel runModal] == NSModalResponseOK && panel.URL.path.length && owner)
                [self changeRootTo:panel.URL.path];
        }
        [self release];
    });
}

- (void)toggleHidden:(id)sender
{
    self.showsHidden = !_showsHidden;
    QSettings().setValue(QLatin1String(ShowsHiddenSetting), bool(_showsHidden));
}

- (BOOL)showsHidden
{
    return _showsHidden;
}

- (void)setShowsHidden:(BOOL)shows
{
    if (shows == _showsHidden)
        return;
    _showsHidden = shows;
    [self refreshAll];
}

// ---- listing ------------------------------------------------------------------

// `folder`'s files and folders, as on disk now, folders first, then by name
// as Finder sorts them; the nodes of `old` kept for those still there, with
// what is open in them.
- (NSMutableArray<CRTFileNode *> *)listed:(CRTFileNode *)folder reusing:(NSArray<CRTFileNode *> *)old
{
    NSMutableDictionary<NSString *, CRTFileNode *> *before = [NSMutableDictionary dictionary];
    for (CRTFileNode *node in old)
        before[node->name] = node;
    NSArray<NSURLResourceKey> *keys = @[NSURLIsDirectoryKey, NSURLIsHiddenKey, NSURLIsSymbolicLinkKey];
    NSArray<NSURL *> *urls = [[NSFileManager defaultManager]
          contentsOfDirectoryAtURL:[NSURL fileURLWithPath:folder->path isDirectory:YES]
        includingPropertiesForKeys:keys
                           options:0
                             error:nil];
    static NSSet<NSString *> *const leftOut = [[NSSet alloc] initWithArray:@[@"node_modules", @"DerivedData"]];
    NSMutableArray<CRTFileNode *> *out = [NSMutableArray arrayWithCapacity:urls.count];
    for (NSURL *url in urls) {
        NSString *name = url.lastPathComponent;
        if (!name.length)
            continue;
        NSDictionary<NSURLResourceKey, id> *values = [url resourceValuesForKeys:keys error:nil];
        // .git and .build start with a dot.
        if (!_showsHidden
            && ([name hasPrefix:@"."] || [values[NSURLIsHiddenKey] boolValue] || [leftOut containsObject:name]))
            continue;
        BOOL directory = [values[NSURLIsDirectoryKey] boolValue];
        if (!directory && [values[NSURLIsSymbolicLinkKey] boolValue]) {
            NSNumber *target = nil;
            [url.URLByResolvingSymlinksInPath getResourceValue:&target forKey:NSURLIsDirectoryKey error:nil];
            directory = target.boolValue;
        }
        CRTFileNode *node = before[name];
        if (!node || node->directory != directory) {
            node = [[[CRTFileNode alloc] init] autorelease];
            node->path = [[folder->path stringByAppendingPathComponent:name] copy];
            node->name = [name copy];
            node->directory = directory;
        }
        [out addObject:node];
    }
    [out sortUsingComparator:^NSComparisonResult(CRTFileNode *a, CRTFileNode *b) {
        if (a->directory != b->directory)
            return a->directory ? NSOrderedAscending : NSOrderedDescending;
        return [a->name localizedStandardCompare:b->name];
    }];
    return out;
}

// `folder` listed again; the nodes it had let go once the outline has.
- (void)relist:(CRTFileNode *)folder
{
    NSMutableArray<CRTFileNode *> *old = folder->children;
    folder->children = [[self listed:folder reusing:old] retain];
    [old autorelease];
}

// `folder` listed again, in the outline: in one in sight, what went fading
// out and what came sliding in, the rest left as it was, open or not and
// where it was scrolled; in a closed one, reloaded.
- (void)refresh:(CRTFileNode *)folder
{
    NSString *selected = [self selectedPath];
    const BOOL open = folder == rootNode || [outline isItemExpanded:folder];
    NSArray<CRTFileNode *> *before = [[folder->children copy] autorelease];
    [self relist:folder];
    reloading = YES;
    if (open && before) {
        // Nodes still there are kept (listed:reusing:), in the same order:
        // both lists are sorted alike.
        NSArray<CRTFileNode *> *after = folder->children;
        NSSet<CRTFileNode *> *kept = [NSSet setWithArray:after];
        NSSet<CRTFileNode *> *had = [NSSet setWithArray:before];
        NSMutableIndexSet *gone = [NSMutableIndexSet indexSet], *added = [NSMutableIndexSet indexSet];
        [before enumerateObjectsUsingBlock:^(CRTFileNode *node, NSUInteger i, BOOL *) {
            if (![kept containsObject:node])
                [gone addIndex:i];
        }];
        [after enumerateObjectsUsingBlock:^(CRTFileNode *node, NSUInteger i, BOOL *) {
            if (![had containsObject:node])
                [added addIndex:i];
        }];
        const BOOL still = reducesMotion();
        id parent = folder == rootNode ? nil : folder;
        [outline beginUpdates];
        if (gone.count)
            [outline removeItemsAtIndexes:gone inParent:parent
                            withAnimation:still ? NSTableViewAnimationEffectNone : NSTableViewAnimationEffectFade];
        if (added.count)
            [outline insertItemsAtIndexes:added inParent:parent
                            withAnimation:still ? NSTableViewAnimationEffectNone : NSTableViewAnimationSlideDown];
        [outline endUpdates];
    } else if (folder == rootNode) {
        [outline reloadData];
    } else {
        [outline reloadItem:folder reloadChildren:YES];
    }
    // A folder in one closed is opened again as that one is opened
    // (outlineViewItemDidExpand:).
    if (open)
        [self reopen:folder];
    reloading = NO;
    [self selectPath:selected];
}

// Every folder listed so far, listed again: the stream lost track of what
// changed, or hidden files are shown or hidden.
- (void)refreshAll
{
    if (!rootNode)
        return;
    NSString *selected = [self selectedPath];
    NSMutableArray<CRTFileNode *> *pending = [NSMutableArray arrayWithObject:rootNode];
    while (pending.count) {
        CRTFileNode *folder = pending.lastObject;
        [pending removeLastObject];
        if (!folder->children)
            continue;
        [self relist:folder];
        for (CRTFileNode *child in folder->children)
            if (child->directory && child->children)
                [pending addObject:child];
    }
    reloading = YES;
    [outline reloadData];
    [self reopen:rootNode];
    reloading = NO;
    [self selectPath:selected];
}

// The folders in `folder` the person left open, open again.
- (void)reopen:(CRTFileNode *)folder
{
    for (CRTFileNode *child in [[folder->children copy] autorelease]) {
        if (!child->directory || !child->expanded)
            continue;
        [outline expandItem:child];
        [self reopen:child];
    }
}

// The node at `path` (canonical) among those listed, or nil.
- (CRTFileNode *)nodeAt:(NSString *)path
{
    if (!rootNode || !path.length)
        return nil;
    if ([path isEqualToString:_root])
        return rootNode;
    NSString *prefix = [_root isEqualToString:@"/"] ? @"/" : [_root stringByAppendingString:@"/"];
    if (![path hasPrefix:prefix])
        return nil;
    CRTFileNode *node = rootNode;
    for (NSString *component in [[path substringFromIndex:prefix.length] componentsSeparatedByString:@"/"]) {
        if (!component.length)
            continue;
        CRTFileNode *found = nil;
        for (CRTFileNode *child in node->children)
            if ([child->name isEqualToString:component]) {
                found = child;
                break;
            }
        if (!found)
            return nil;
        node = found;
    }
    return node;
}

- (void)diskChangedIn:(NSSet<NSString *> *)folders everything:(BOOL)everything
{
    if (!rootNode)
        return;
    if (everything) {
        [self refreshAll];
        return;
    }
    for (NSString *folder in folders) {
        CRTFileNode *node = [self nodeAt:folder];
        if (node && node->directory && node->children)
            [self refresh:node];
    }
}

// ---- watching -----------------------------------------------------------------

- (BOOL)watching
{
    return _watching;
}

- (void)setWatching:(BOOL)watching
{
    if (watching == _watching)
        return;
    _watching = watching;
    if (!watching) {
        [self unwatch];
        return;
    }
    [self refreshAll];   // what changed meanwhile
    [self watch];
}

- (void)watch
{
    [self unwatch];
    if (!_root.length || !_watching)
        return;
    watchBox = [[CRTFileWatchBox alloc] init];
    watchBox->explorer = self;
    FSEventStreamContext context = {0, (void *)watchBox, CFRetain, CFRelease, nullptr};
    stream = FSEventStreamCreate(kCFAllocatorDefault, explorerEvents, &context, (CFArrayRef) @[_root],
                                 kFSEventStreamEventIdSinceNow, 0.3, kFSEventStreamCreateFlagWatchRoot);
    if (!stream)
        return;
    FSEventStreamSetDispatchQueue(stream, dispatch_get_main_queue());
    if (!FSEventStreamStart(stream)) {
        FSEventStreamInvalidate(stream);
        FSEventStreamRelease(stream);
        stream = nullptr;
    }
}

- (void)unwatch
{
    if (watchBox)
        watchBox->explorer = nil;
    [watchBox release];
    watchBox = nil;
    if (stream) {
        FSEventStreamStop(stream);
        FSEventStreamInvalidate(stream);
        FSEventStreamRelease(stream);
        stream = nullptr;
    }
}

// ---- selecting ----------------------------------------------------------------

- (NSString *)selectedPath
{
    const NSInteger row = outline.selectedRow;
    CRTFileNode *node = row >= 0 ? [outline itemAtRow:row] : nil;
    return node ? [[node->path copy] autorelease] : nil;
}

- (void)selectPath:(NSString *)path
{
    CRTFileNode *node = path ? [self nodeAt:path] : nil;
    const NSInteger row = node && node != rootNode ? [outline rowForItem:node] : -1;
    if (row >= 0)
        [outline selectRowIndexes:[NSIndexSet indexSetWithIndex:NSUInteger(row)] byExtendingSelection:NO];
    else
        [outline deselectAll:nil];
}

- (void)revealPath:(NSString *)path
{
    NSString *real = [CRTFileExplorer canonicalPath:path];
    if (!rootNode || ![self containsPath:real] || [real isEqualToString:_root]) {
        [outline deselectAll:nil];
        return;
    }
    NSString *prefix = [_root isEqualToString:@"/"] ? @"/" : [_root stringByAppendingString:@"/"];
    NSArray<NSString *> *components = [[real substringFromIndex:prefix.length] componentsSeparatedByString:@"/"];
    CRTFileNode *node = rootNode;
    for (NSUInteger i = 0; i < components.count; ++i) {
        if (!components[i].length)
            continue;
        if (!node->children)
            [self relist:node];   // not shown yet: the outline asks for it as it opens
        CRTFileNode *found = nil;
        for (CRTFileNode *child in node->children)
            if ([child->name isEqualToString:components[i]]) {
                found = child;
                break;
            }
        if (!found) {   // hidden, or not on disk (yet)
            [outline deselectAll:nil];
            return;
        }
        if (i + 1 < components.count && found->directory) {
            found->expanded = YES;
            [outline expandItem:found];
        }
        node = found;
    }
    const NSInteger row = [outline rowForItem:node];
    if (row < 0)
        return;
    [outline selectRowIndexes:[NSIndexSet indexSetWithIndex:NSUInteger(row)] byExtendingSelection:NO];
    [outline scrollRowToVisible:row];
}

// ---- the outline's data and its rows --------------------------------------------

- (NSInteger)outlineView:(NSOutlineView *)view numberOfChildrenOfItem:(id)item
{
    CRTFileNode *node = item ?: rootNode;
    if (!node || !node->directory)
        return 0;
    if (!node->children)
        [self relist:node];
    return NSInteger(node->children.count);
}

- (id)outlineView:(NSOutlineView *)view child:(NSInteger)index ofItem:(id)item
{
    CRTFileNode *node = item ?: rootNode;
    return index >= 0 && NSUInteger(index) < node->children.count ? node->children[NSUInteger(index)] : nil;
}

- (BOOL)outlineView:(NSOutlineView *)view isItemExpandable:(id)item
{
    return ((CRTFileNode *)item)->directory;
}

- (id<NSPasteboardWriting>)outlineView:(NSOutlineView *)view pasteboardWriterForItem:(id)item
{
    return [NSURL fileURLWithPath:((CRTFileNode *)item)->path];
}

- (NSTableRowView *)outlineView:(NSOutlineView *)view rowViewForItem:(id)item
{
    CRTFileExplorerRow *row = [view makeViewWithIdentifier:@"row" owner:self];
    if (!row) {
        row = [[[CRTFileExplorerRow alloc] initWithFrame:NSZeroRect] autorelease];
        row.identifier = @"row";
    }
    row->explorer = self;
    return row;
}

- (NSView *)outlineView:(NSOutlineView *)view viewForTableColumn:(NSTableColumn *)column item:(id)item
{
    CRTFileNode *node = item;
    NSTableCellView *cell = [view makeViewWithIdentifier:@"file" owner:self];
    if (!cell) {
        cell = [[[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, 100, RowHeight)] autorelease];
        cell.identifier = @"file";
        NSImageView *icon = [[[NSImageView alloc] initWithFrame:NSMakeRect(2, (RowHeight - 16) / 2, 16, 16)]
            autorelease];
        icon.imageScaling = NSImageScaleProportionallyUpOrDown;
        NSTextField *label = [NSTextField labelWithString:@""];
        label.font = font;
        label.lineBreakMode = NSLineBreakByTruncatingMiddle;
        const CGFloat height = std::ceil(font.ascender - font.descender + font.leading) + 2;
        label.frame = NSMakeRect(22, (RowHeight - height) / 2, 76, height);
        label.autoresizingMask = NSViewWidthSizable;
        [cell addSubview:icon];
        [cell addSubview:label];
        cell.imageView = icon;
        cell.textField = label;
    }
    if (!node->icon) {
        node->icon = [[[NSWorkspace sharedWorkspace] iconForFile:node->path] copy];
        node->icon.size = NSMakeSize(16, 16);
    }
    cell.imageView.image = node->icon;
    cell.textField.stringValue = node->name;
    cell.textField.textColor = textColor;
    return cell;
}

- (NSString *)outlineView:(NSOutlineView *)view
    typeSelectStringForTableColumn:(NSTableColumn *)column
                              item:(id)item
{
    return ((CRTFileNode *)item)->name;
}

- (void)outlineViewItemDidExpand:(NSNotification *)note
{
    CRTFileNode *node = note.userInfo[@"NSObject"];
    if (reloading || !node)
        return;
    node->expanded = YES;
    // The folders in it left open, open again.
    reloading = YES;
    [self reopen:node];
    reloading = NO;
}

- (void)outlineViewItemDidCollapse:(NSNotification *)note
{
    CRTFileNode *node = note.userInfo[@"NSObject"];
    if (!reloading && node)
        node->expanded = NO;
}

// ---- opening --------------------------------------------------------------------

// A click: a file shown, beside with Command or Option; a folder opened or
// closed (its triangle is the outline's own).
- (void)rowClicked:(id)sender
{
    const NSInteger row = outline.clickedRow;
    CRTFileNode *node = row >= 0 ? [outline itemAtRow:row] : nil;
    if (!node)
        return;
    NSEvent *event = NSApp.currentEvent;
    // A double click's second: the first opened the file, or the folder.
    if (event.clickCount > 1)
        return;
    if (node->directory) {
        const NSPoint at = [outline convertPoint:event.locationInWindow fromView:nil];
        if (NSPointInRect(at, [outline frameOfOutlineCellAtRow:row]))
            return;
        [self toggleFolder:node];
        return;
    }
    const BOOL beside = (event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagOption)) != 0;
    [owner explorer:self openFile:node->path beside:beside];
}

- (void)openSelected
{
    const NSInteger row = outline.selectedRow;
    CRTFileNode *node = row >= 0 ? [outline itemAtRow:row] : nil;
    if (!node)
        return;
    if (node->directory)
        [self toggleFolder:node];
    else
        [owner explorer:self openFile:node->path beside:NO];
}

// A folder opened or closed by the person: its rows sliding in or out, as
// its triangle's do.
- (void)toggleFolder:(CRTFileNode *)node
{
    NSOutlineView *view = reducesMotion() ? outline : outline.animator;
    [outline isItemExpanded:node] ? [view collapseItem:node] : [view expandItem:node];
}

- (void)copySelectedPath
{
    NSString *path = [self selectedPath];
    if (!path)
        return;
    NSPasteboard *board = [NSPasteboard generalPasteboard];
    [board clearContents];
    [board setString:path forType:NSPasteboardTypeString];
}

// ---- the context menu -------------------------------------------------------------

// For the row right-clicked, or the root under the rows. Its items hold the
// path, not the node: what is on disk may change while the menu is open.
- (void)menuNeedsUpdate:(NSMenu *)menu
{
    [menu removeAllItems];
    const NSInteger row = outline.clickedRow;
    CRTFileNode *node = row >= 0 ? [outline itemAtRow:row] : nil;
    NSString *path = node ? node->path : _root;
    if (!path.length)
        return;
    auto add = [&](NSString *title, SEL action) {
        NSMenuItem *item = [menu addItemWithTitle:title action:action keyEquivalent:@""];
        item.target = self;
        item.representedObject = path;
        return item;
    };
    if (node && !node->directory)
        add(tr("Open in New Pane"), @selector(openInNewPane:));
    add(tr("Reveal in Finder"), @selector(revealInFinder:));
    add(tr("Copy Path"), @selector(copyPath:));
    [menu addItem:[NSMenuItem separatorItem]];
    add(tr("New File…"), @selector(newFile:));
    add(tr("New Folder…"), @selector(newFolder:));
    if (node) {
        [menu addItem:[NSMenuItem separatorItem]];
        add(tr("Rename…"), @selector(rename:));
        add(tr("Move to Trash"), @selector(moveToTrash:));
    }
}

- (void)openInNewPane:(NSMenuItem *)item
{
    [owner explorer:self openFile:item.representedObject beside:YES];
}

- (void)revealInFinder:(NSMenuItem *)item
{
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:item.representedObject]]];
}

- (void)copyPath:(NSMenuItem *)item
{
    NSPasteboard *board = [NSPasteboard generalPasteboard];
    [board clearContents];
    [board setString:item.representedObject forType:NSPasteboardTypeString];
}

// The folder something new goes in: the one right-clicked, or the one the
// file right-clicked is in.
- (NSString *)folderFor:(NSString *)path
{
    BOOL folder = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && folder)
        return path;
    return path.stringByDeletingLastPathComponent;
}

// A name asked for (Go to Line's way: an alert with a field), `initial` in
// the field, its part before the extension selected; nil when cancelled.
// What is typed, as it is: checkedName: says whether it can be used.
- (NSString *)askName:(NSString *)title info:(NSString *)info button:(NSString *)button initial:(NSString *)initial
{
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    alert.messageText = title;
    alert.informativeText = info;
    [alert addButtonWithTitle:button];
    [alert addButtonWithTitle:tr("Cancel")];
    NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 260, 24)] autorelease];
    field.stringValue = initial;
    alert.accessoryView = field;
    alert.window.initialFirstResponder = field;
    // Once the alert is up and its field has the keyboard.
    const NSUInteger base = initial.stringByDeletingPathExtension.length;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSText *editor = field.currentEditor;
        if (editor && base <= field.stringValue.length)
            editor.selectedRange = NSMakeRange(0, base);
    });
    if ([alert runModal] != NSAlertFirstButtonReturn)
        return nil;
    return field.stringValue;
}

// `name` as typed, for a file in a folder: nil, said why, for one that
// cannot be, or nothing typed.
- (NSString *)checkedName:(NSString *)typed
{
    NSString *name = [typed stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet];
    if (!name.length)
        return nil;
    if ([name containsString:@"/"] || [name isEqualToString:@"."] || [name isEqualToString:@".."]) {
        NSString *why = [NSString stringWithFormat:tr("The name “%@” can’t be used. A name can’t contain “/”, "
                                                      "or be “.” or “..”."),
                                                   name];
        [self showError:[NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteInvalidFileNameError
                                        userInfo:@{NSLocalizedDescriptionKey: why}]];
        return nil;
    }
    return name;
}

- (void)showError:(NSError *)error
{
    if (error)
        [[NSAlert alertWithError:error] runModal];
}

// After the menu: a modal alert inside its action would hold it.
- (void)afterMenu:(void (^)(void))act
{
    [self retain];
    void (^copied)(void) = [act copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (owner)
            copied();
        [copied release];
        [self release];
    });
}

// `path` listed in its folder now (the disk's events come later), its folder
// open, and it selected.
- (void)showNew:(NSString *)path
{
    CRTFileNode *folder = [self nodeAt:path.stringByDeletingLastPathComponent];
    if (folder && folder->children)
        [self refresh:folder];
    if (folder && folder != rootNode) {
        folder->expanded = YES;
        [outline expandItem:folder];
    }
    [self revealPath:path];
}

- (void)newFile:(NSMenuItem *)item
{
    NSString *folder = [self folderFor:item.representedObject];
    [self afterMenu:^{
        NSString *name = [self askName:tr("New File")
                                  info:[NSString stringWithFormat:tr("A new file in “%@”, named:"),
                                                                  [[NSFileManager defaultManager] displayNameAtPath:folder]]
                                button:tr("Create")
                               initial:@"untitled.txt"];
        name = name ? [self checkedName:name] : nil;
        if (!name)
            return;
        NSString *path = [folder stringByAppendingPathComponent:name];
        NSError *error = nil;
        if (![[NSData data] writeToFile:path options:NSDataWritingWithoutOverwriting error:&error]) {
            [self showError:error];
            return;
        }
        [self showNew:path];
        [owner explorer:self openFile:path beside:NO];
    }];
}

- (void)newFolder:(NSMenuItem *)item
{
    NSString *folder = [self folderFor:item.representedObject];
    [self afterMenu:^{
        NSString *name = [self askName:tr("New Folder")
                                  info:[NSString stringWithFormat:tr("A new folder in “%@”, named:"),
                                                                  [[NSFileManager defaultManager] displayNameAtPath:folder]]
                                button:tr("Create")
                               initial:tr("untitled folder")];
        name = name ? [self checkedName:name] : nil;
        if (!name)
            return;
        NSString *path = [folder stringByAppendingPathComponent:name];
        NSError *error = nil;
        if (![[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:NO attributes:nil
                                                             error:&error]) {
            [self showError:error];
            return;
        }
        [self showNew:path];
    }];
}

- (void)rename:(NSMenuItem *)item
{
    NSString *from = [[item.representedObject copy] autorelease];
    [self afterMenu:^{
        NSString *name = [self askName:[NSString stringWithFormat:tr("Rename “%@”"), from.lastPathComponent]
                                  info:tr("A new name:")
                                button:tr("Rename")
                               initial:from.lastPathComponent];
        name = name ? [self checkedName:name] : nil;
        if (!name || [name isEqualToString:from.lastPathComponent])
            return;
        NSString *to = [from.stringByDeletingLastPathComponent stringByAppendingPathComponent:name];
        // rename(2) would move over another file of that name.
        NSError *error = nil;
        if (takenByAnother(to, from)) {
            error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteFileExistsError
                                    userInfo:@{NSFilePathErrorKey: to}];
        } else if (::rename(from.fileSystemRepresentation, to.fileSystemRepresentation) != 0) {
            error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:@{NSFilePathErrorKey: from}];
        }
        if (error) {
            [self showError:error];
            return;
        }
        [owner explorer:self movedPath:from to:to];
        [self showNew:to];
    }];
}

- (void)moveToTrash:(NSMenuItem *)item
{
    NSURL *url = [NSURL fileURLWithPath:item.representedObject];
    [self retain];
    [[NSWorkspace sharedWorkspace] recycleURLs:@[url]
                             completionHandler:^(NSDictionary<NSURL *, NSURL *> *, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error && owner)
                [self showError:error];
            [self release];
        });
    }];
}

@end
