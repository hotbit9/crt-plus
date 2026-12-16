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
#pragma once

// A file pane's file explorer (FilePaneView, filepaneview.mm): the folders
// and files under a folder, as a tree, at the pane's left. Objective-C only.

#import <AppKit/AppKit.h>

@class CRTFileExplorer;

/// What the explorer asks of the pane it is in.
@protocol CRTFileExplorerOwner <NSObject>
/// File `path` clicked (or Return on it): shown in the pane, or in a new
/// file pane beside it (`beside`: Command- or Option-click, Open in New
/// Pane).
- (void)explorer:(CRTFileExplorer *)explorer openFile:(NSString *)path beside:(BOOL)beside;
/// The folder at its top is another (the enclosing folder, Choose Folder…).
- (void)explorerRootChanged:(CRTFileExplorer *)explorer;
/// `from`, a file or folder, was renamed `to` in it: the file shown, if it
/// is that one or in it, follows. Both canonical (+canonicalPath:).
- (void)explorer:(CRTFileExplorer *)explorer movedPath:(NSString *)from to:(NSString *)to;
@end

/// The tree, under a bar with the enclosing folder's button and the folder's
/// own (its menu: the folders it is in, Choose Folder…, Show Hidden Files).
/// A folder is listed when it is first opened, and listed again when what is
/// in it changes on disk (FSEvents), so long as it has been listed. Paths are
/// canonical: symbolic links in them resolved, as FSEvents gives them.
@interface CRTFileExplorer : NSView
/// Assign: the pane's host, which outlives it until -tearDown.
@property (nonatomic, assign) id<CRTFileExplorerOwner> owner;
/// The folder at the top, canonical; set, it is listed afresh and watched.
/// A path that is no folder is not taken.
@property (nonatomic, copy) NSString *root;
/// Files starting with a dot or hidden in Finder, and node_modules and
/// DerivedData, listed too.
@property (nonatomic) BOOL showsHidden;
/// Whether the disk is watched: not while it is hidden. Set again, what is
/// listed is listed afresh.
@property (nonatomic) BOOL watching;

/// `path` with its symbolic links resolved, for the part of it that is on
/// disk: a path gone (just renamed, say) keeps the rest as it is.
+ (NSString *)canonicalPath:(NSString *)path;

/// The colours of the pane's text: its text, the tree's background, the
/// rule under the bar, and the selected row's, with the keyboard in the tree
/// (`active`) or not.
- (void)setText:(NSColor *)text background:(NSColor *)background rule:(NSColor *)rule
      selection:(NSColor *)selection activeSelection:(NSColor *)activeSelection;
/// Whether `path` is the root or in it.
- (BOOL)containsPath:(NSString *)path;
/// `path` selected, the folders down to it opened, scrolled to; the
/// selection cleared when it is not in the root.
- (void)revealPath:(NSString *)path;
/// The disk no longer watched and the owner let go: before the pane goes.
- (void)tearDown;
@end
