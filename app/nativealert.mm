// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "nativealert.h"
#import <AppKit/AppKit.h>

void NativeAlert::message(const QString &title, const QString &text)
{
    @autoreleasepool {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        alert.alertStyle = NSAlertStyleInformational;
        alert.messageText = title.toNSString();
        alert.informativeText = text.toNSString();
        [alert addButtonWithTitle:@"OK"];
        [alert runModal];
    }
}

bool NativeAlert::confirm(const QString &title, const QString &text,
                           const QString &okLabel)
{
    @autoreleasepool {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        alert.alertStyle = NSAlertStyleWarning;
        alert.messageText = title.toNSString();
        alert.informativeText = text.toNSString();
        [alert addButtonWithTitle:okLabel.toNSString()];
        [alert addButtonWithTitle:@"Cancel"];
        return [alert runModal] == NSAlertFirstButtonReturn;
    }
}

QString NativeAlert::prompt(const QString &title, const QString &label,
                             const QString &defaultValue, bool needsText)
{
    @autoreleasepool {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        alert.alertStyle = NSAlertStyleInformational;
        alert.messageText = title.toNSString();
        alert.informativeText = label.toNSString();
        NSButton *ok = [alert addButtonWithTitle:@"OK"];
        [alert addButtonWithTitle:@"Cancel"];

        NSTextField *input = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 280, 24)] autorelease];
        input.stringValue = defaultValue.toNSString();
        alert.accessoryView = input;

        // OK follows the field as it is typed in: enabled only while it holds
        // more than spaces.
        id textObserver = nil;
        if (needsText) {
            void (^followText)(void) = ^{
                ok.enabled = [input.stringValue stringByTrimmingCharactersInSet:
                                 NSCharacterSet.whitespaceAndNewlineCharacterSet].length > 0;
            };
            followText();
            textObserver = [NSNotificationCenter.defaultCenter
                addObserverForName:NSControlTextDidChangeNotification object:input queue:nil
                        usingBlock:^(NSNotification *) { followText(); }];
        }

        [alert layout];
        [alert.window makeFirstResponder:input];
        [input selectText:nil];

        const NSModalResponse response = [alert runModal];
        if (textObserver)
            [NSNotificationCenter.defaultCenter removeObserver:textObserver];
        if (response == NSAlertFirstButtonReturn)
            return QString::fromNSString(input.stringValue);
        return QString();
    }
}

int NativeAlert::ask(const QString &title, const QString &text,
                     const QString &firstLabel, const QString &secondLabel)
{
    // Never over another modal window, the note editor's among them: the
    // caller asks again later.
    if (_askAlert || NSApp.modalWindow)
        return -1;
    @autoreleasepool {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        alert.alertStyle = NSAlertStyleWarning;
        alert.messageText = title.toNSString();
        alert.informativeText = text.toNSString();
        [alert addButtonWithTitle:firstLabel.toNSString()];
        [alert addButtonWithTitle:secondLabel.toNSString()];
        _askAlert = alert;
        const NSModalResponse response = [alert runModal];
        _askAlert = nullptr;
        if (response == NSAlertFirstButtonReturn)
            return 1;
        if (response == NSAlertSecondButtonReturn)
            return 0;
        return -1;
    }
}

void NativeAlert::closeAsk()
{
    NSAlert *alert = (NSAlert *)_askAlert;
    if (!alert || NSApp.modalWindow != alert.window)
        return;
    [NSApp stopModalWithCode:NSModalResponseAbort];
    // The modal loop stops once it has handled an event, and this call comes
    // from a timer or a socket rather than from one: an empty event is posted
    // for it to handle.
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                        location:NSZeroPoint
                                   modifierFlags:0
                                       timestamp:0
                                    windowNumber:0
                                         context:nil
                                         subtype:0
                                           data1:0
                                           data2:0]
             atStart:YES];
}

// ---------------------------------------------------------------------------
// Note editor
// ---------------------------------------------------------------------------

/// The link destination for a pasted string, or nil when the string is not
/// wholly one link. A pasted sentence that merely CONTAINS a URL is ordinary
/// text and must paste as itself.
///
/// Returns the detector's resolved URL, not the raw text: `www.example.com`
/// resolves to `http://www.example.com` and `alex@example.com` to
/// `mailto:alex@example.com`. Markdown would treat the raw spellings as
/// RELATIVE destinations, so the link would not work anywhere it is read.
static NSString *CRTLinkDestination(NSString *s)
{
    NSString *t = [s stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (t.length == 0 || t.length > 2048) return nil;
    if ([t rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
            .location != NSNotFound) return nil;

    NSError *err = nil;
    NSDataDetector *d = [NSDataDetector dataDetectorWithTypes:NSTextCheckingTypeLink
                                                        error:&err];
    if (!d) return nil;
    NSRange full = NSMakeRange(0, t.length);
    NSTextCheckingResult *m = [d firstMatchInString:t options:0 range:full];
    if (!m || !NSEqualRanges(m.range, full) || !m.URL) return nil;

    NSString *dest = m.URL.absoluteString;
    return dest.length > 0 ? dest : nil;
}

static NSString *CRTMarkdownLink(NSString *text, NSString *destination)
{
    // The label must survive rendering as the literal text the user selected.
    // Backslash first, or the escapes added after it would be escaped in turn.
    // The rest are the CommonMark inline markers: brackets would end the label,
    // and backtick/asterisk/underscore would silently restyle the words.
    NSMutableString *t = [[text mutableCopy] autorelease];
    NSArray<NSString *> *specials = @[@"\\", @"[", @"]", @"`", @"*", @"_"];
    for (NSString *ch in specials) {
        [t replaceOccurrencesOfString:ch
                           withString:[@"\\" stringByAppendingString:ch]
                              options:NSLiteralSearch
                                range:NSMakeRange(0, t.length)];
    }
    // A link label cannot span lines.
    [t replaceOccurrencesOfString:@"\n" withString:@" "
                          options:NSLiteralSearch range:NSMakeRange(0, t.length)];
    [t replaceOccurrencesOfString:@"\t" withString:@" "
                          options:NSLiteralSearch range:NSMakeRange(0, t.length)];

    // Angle brackets are Markdown's way to hold a destination containing
    // parentheses -- but a destination containing an angle bracket cannot use
    // them, so that one is percent-escaped instead. NSURL.absoluteString has
    // already escaped most of this; belt and braces for the rest.
    NSMutableString *u = [[destination mutableCopy] autorelease];
    [u replaceOccurrencesOfString:@"<" withString:@"%3C"
                          options:NSLiteralSearch range:NSMakeRange(0, u.length)];
    [u replaceOccurrencesOfString:@">" withString:@"%3E"
                          options:NSLiteralSearch range:NSMakeRange(0, u.length)];
    NSString *dest = u;
    if ([dest rangeOfString:@"("].location != NSNotFound ||
        [dest rangeOfString:@")"].location != NSNotFound)
        dest = [NSString stringWithFormat:@"<%@>", dest];

    return [NSString stringWithFormat:@"[%@](%@)", t, dest];
}

@interface CRTNoteTextView : NSTextView
@end

@implementation CRTNoteTextView
/// NSTextView binds Escape to `complete:`, so without this the key never
/// reaches the window and Escape does nothing in the one control that always
/// has focus.
- (void)cancelOperation:(id)sender
{
    [self.window performClose:sender];
}

/// Cocoa delivers Cmd-X, Cmd-A and Cmd-Z to a text view only through Edit menu
/// items, and the app's Edit menu has none of them: the editor answers its own
/// editing keys, before the menu bar sees them.
- (BOOL)performKeyEquivalent:(NSEvent *)event
{
    if (self.window.firstResponder != self)
        return [super performKeyEquivalent:event];
    NSEventModifierFlags mods = event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask;
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    SEL action = NULL;
    if (mods == NSEventModifierFlagCommand) {
        if ([key isEqualToString:@"x"]) action = @selector(cut:);
        else if ([key isEqualToString:@"c"]) action = @selector(copy:);
        else if ([key isEqualToString:@"v"]) action = @selector(paste:);
        else if ([key isEqualToString:@"a"]) action = @selector(selectAll:);
        else if ([key isEqualToString:@"z"]) action = @selector(undo:);
    } else if (mods == (NSEventModifierFlagCommand | NSEventModifierFlagShift)) {
        if ([key isEqualToString:@"z"]) action = @selector(redo:);
    }
    if (action && [NSApp sendAction:action to:nil from:self])
        return YES;
    return [super performKeyEquivalent:event];
}

- (void)paste:(id)sender
{
    NSString *clip = [[NSPasteboard generalPasteboard]
                         stringForType:NSPasteboardTypeString];
    NSRange sel = self.selectedRange;
    NSString *dest = (clip.length > 0 && sel.length > 0) ? CRTLinkDestination(clip) : nil;
    if (dest) {
        NSString *selected = [self.string substringWithRange:sel];
        NSString *link = CRTMarkdownLink(selected, dest);
        if ([self shouldChangeTextInRange:sel replacementString:link]) {
            [self.textStorage replaceCharactersInRange:sel withString:link];
            [self didChangeText];
        }
        return;
    }
    // Plain text, never rich: a note is stored as UTF-8 and pasted styling
    // would be silently discarded on the way to the daemon.
    [self pasteAsPlainText:sender];
}
@end

/// A resizable, modal note editor.
///
/// NOT an NSAlert. An alert cannot be resized, cannot remember a size, fixes its
/// buttons, and gives the app icon top billing — and this editor has to do all
/// four differently. It is still modal, so the QML caller keeps its simple
/// synchronous contract.
@interface CRTNoteWindow : NSWindow
@end

@implementation CRTNoteWindow
/// Escape saves and closes, like every other way out of this window. There is no
/// discard: the text is committed by closing, which is why there is no Save
/// button to forget to press.
- (void)cancelOperation:(id)sender { [self performClose:sender]; }
@end

/// One size for every note, remembered across launches: it is a reading
/// preference, not a property of any one note.
static NSString *const CRTNoteFontSizeKey = @"CRTNoteFontSize";
static const CGFloat CRTNoteFontSizeMin = 10;
static const CGFloat CRTNoteFontSizeMax = 28;
static const CGFloat CRTNoteFontSizeDefault = 13;

static CGFloat CRTNoteSavedFontSize()
{
    CGFloat size = [[NSUserDefaults standardUserDefaults] doubleForKey:CRTNoteFontSizeKey];
    if (size < CRTNoteFontSizeMin || size > CRTNoteFontSizeMax)
        size = CRTNoteFontSizeDefault;
    return size;
}

/// How long a copy row says "Copied" before it shows its value again.
static const NSTimeInterval CRTNoteCopiedFeedbackSeconds = 1.5;

/// One row value of the AI session section: drawn as a link, it copies its
/// clipboardText when clicked and says so in place for a moment.
@interface CRTNoteCopyButton : NSButton
@property (copy) NSString *shownText;     // what the row shows between copies
@property (copy) NSString *clipboardText; // what a click puts on the pasteboard
@property (retain) NSFont *valueFont;
- (void)showValue;
- (void)copyAndConfirm;
- (void)cancelFeedback;
@end

@implementation CRTNoteCopyButton
- (void)dealloc
{
    [_shownText release];
    [_clipboardText release];
    [_valueFont release];
    [super dealloc];
}

- (void)resetCursorRects
{
    [self addCursorRect:self.bounds cursor:[NSCursor pointingHandCursor]];
}

- (void)showText:(NSString *)text color:(NSColor *)color
{
    // Long values are cut in the middle: a session ID and a path are both told
    // apart by their ends.
    NSMutableParagraphStyle *para = [[[NSMutableParagraphStyle alloc] init] autorelease];
    para.lineBreakMode = NSLineBreakByTruncatingMiddle;
    para.alignment = NSTextAlignmentNatural;
    self.attributedTitle = [[[NSAttributedString alloc]
        initWithString:text ?: @""
            attributes:@{NSFontAttributeName: self.valueFont ?: [NSFont systemFontOfSize:11],
                         NSForegroundColorAttributeName: color,
                         NSParagraphStyleAttributeName: para}] autorelease];
}

- (void)showValue
{
    [self showText:self.shownText color:[NSColor linkColor]];
}

- (void)copyAndConfirm
{
    NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
    [pasteboard clearContents];
    [pasteboard setString:self.clipboardText ?: @"" forType:NSPasteboardTypeString];

    [self showText:@"Copied" color:[NSColor secondaryLabelColor]];
    // The title change is silent to VoiceOver, which keeps reading the row's
    // own label, so the copy is announced as well.
    NSAccessibilityPostNotificationWithUserInfo(
        NSApp, NSAccessibilityAnnouncementRequestedNotification,
        @{NSAccessibilityAnnouncementKey: @"Copied",
          NSAccessibilityPriorityKey: @(NSAccessibilityPriorityHigh)});

    // Common modes, or the restore would wait for the modal loop to end: the
    // editor runs in NSModalPanelRunLoopMode.
    [self cancelFeedback];
    [self performSelector:@selector(showValue) withObject:nil
               afterDelay:CRTNoteCopiedFeedbackSeconds
                  inModes:@[NSRunLoopCommonModes]];
}

/// The pending restore retains the button; the window's teardown drops it so
/// nothing touches the row after the editor is gone.
- (void)cancelFeedback
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(showValue)
                                               object:nil];
}
@end

/// Also the toolbar's target. It outlives the modal loop, which is all the
/// buttons need; the views it points at are owned by the window, hence assign.
@interface CRTNoteWindowDelegate : NSObject <NSWindowDelegate>
@property (assign) NSTextView *textView;
@property (assign) NSButton *smallerButton;
@property (assign) NSButton *largerButton;
/// The Resume Session choice, or the help's Set Up AI Tools, the window was
/// closed with; nil for Close.
@property (copy) NSString *closeAction;
- (void)applyFontSize:(CGFloat)size;
@end

@implementation CRTNoteWindowDelegate
- (void)dealloc
{
    [_closeAction release];
    [super dealloc];
}

/// The Resume Session choices are menu items, and while this window runs
/// modally AppKit sends a menu item's action only to a target that works when
/// modal. Without this, every choice is silently dropped.
- (BOOL)worksWhenModal
{
    return YES;
}

- (BOOL)windowShouldClose:(NSWindow *)sender
{
    // Leave the window alive so the caller can still read the text out of it;
    // the modal loop ending is what closes the editor.
    [NSApp stopModal];
    return NO;
}

- (void)applyFontSize:(CGFloat)size
{
    size = MIN(MAX(size, CRTNoteFontSizeMin), CRTNoteFontSizeMax);
    // Plain text: setting the view's font restyles everything already typed,
    // and what is typed next.
    self.textView.font = [NSFont systemFontOfSize:size];
    self.smallerButton.enabled = size > CRTNoteFontSizeMin;
    self.largerButton.enabled = size < CRTNoteFontSizeMax;
    [[NSUserDefaults standardUserDefaults] setDouble:size forKey:CRTNoteFontSizeKey];
}

// Each action hands focus back to the text: the toolbar is there to serve
// typing, not to take the cursor away from it.
- (void)smallerFont:(id)sender
{
    [self applyFontSize:self.textView.font.pointSize - 1];
    [self.textView.window makeFirstResponder:self.textView];
}

- (void)largerFont:(id)sender
{
    [self applyFontSize:self.textView.font.pointSize + 1];
    [self.textView.window makeFirstResponder:self.textView];
}

/// The same paste as Cmd-V, so a URL pasted over a selection still becomes a
/// link and rich text still arrives as plain.
- (void)pasteNote:(id)sender
{
    [self.textView.window makeFirstResponder:self.textView];
    [self.textView paste:sender];
}

- (void)copyRowValue:(CRTNoteCopyButton *)sender
{
    [sender copyAndConfirm];
    [self.textView.window makeFirstResponder:self.textView];
}

/// The Resume Session menu, opened beneath its button as a pull-down's is.
- (void)showResumeMenu:(NSButton *)sender
{
    CGFloat below = sender.isFlipped ? NSMaxY(sender.bounds) + 4 : NSMinY(sender.bounds) - 4;
    [sender.menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, below) inView:sender];
}

/// Every resume choice leaves the way Close does, so the note is committed
/// exactly as Close commits it; the caller reads the choice afterwards.
- (void)resumeSession:(NSMenuItem *)sender
{
    self.closeAction = sender.representedObject;
    [self.textView.window performClose:sender];
}

/// What AI tools can do with notes, and the command that sets them up, ready
/// to copy or to run in a new tab. The same words as Settings > AI.
- (void)showAIToolsHelp:(id)sender
{
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    alert.alertStyle = NSAlertStyleInformational;
    alert.messageText = @"Notes for AI Tools";
    alert.informativeText =
        @"Claude Code, Codex, Copilot CLI, Gemini CLI and Antigravity CLI running in a "
        @"CRT Plus tab can read and write the note of that tab and of its window, and "
        @"open another tab to run a task in.\n\n"
        @"To set them up, click Set Up AI Tools, which runs the command below in a new "
        @"tab, or run it once yourself in any CRT Plus tab. Then start or restart the "
        @"AI tool.\n\n"
        @"crtplus install-mcp\n\n"
        @"In the shell, crtplus get, set and append work on the same notes.";
    [alert addButtonWithTitle:@"OK"];
    [alert addButtonWithTitle:@"Copy Command"];
    [alert addButtonWithTitle:@"Set Up AI Tools"];
    const NSModalResponse response = [alert runModal];
    if (response == NSAlertSecondButtonReturn) {
        NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
        [pasteboard clearContents];
        [pasteboard setString:@"crtplus install-mcp" forType:NSPasteboardTypeString];
    } else if (response == NSAlertThirdButtonReturn) {
        // The app opens the tab once this window has gone: it leaves the way
        // Close does, as a resume choice does, and the caller reads the choice
        // afterwards. A tab opened under a modal window could not be typed in.
        self.closeAction = @"setUpAITools";
        [self.textView.window performClose:sender];
        return;
    }
    [self.textView.window makeFirstResponder:self.textView];
}
@end

static NSButton *CRTNoteToolButton(NSString *symbol, NSString *label, id target, SEL action)
{
    NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:label];
    NSButton *button = [NSButton buttonWithImage:image target:target action:action];
    button.bezelStyle = NSBezelStyleToolbar;
    button.toolTip = label;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    return button;
}

/// A row's caption, "Session" or "Folder". VoiceOver skips it: the row's
/// button carries the caption in its own label.
static NSTextField *CRTNoteRowCaption(NSString *text)
{
    NSTextField *caption = [NSTextField labelWithString:text];
    caption.font = [NSFont systemFontOfSize:11];
    caption.textColor = [NSColor secondaryLabelColor];
    caption.translatesAutoresizingMaskIntoConstraints = NO;
    [caption setAccessibilityElement:NO];
    return caption;
}

static CRTNoteCopyButton *CRTNoteCopyValue(NSString *shown, NSString *clipboardText,
                                           NSString *accessibilityLabel, NSFont *font,
                                           id target)
{
    CRTNoteCopyButton *button = [[[CRTNoteCopyButton alloc] initWithFrame:NSZeroRect] autorelease];
    [button setButtonType:NSButtonTypeMomentaryChange];
    button.bordered = NO;
    button.lineBreakMode = NSLineBreakByTruncatingMiddle;
    button.valueFont = font;
    button.shownText = shown;
    button.clipboardText = clipboardText;
    [button showValue];
    button.target = target;
    button.action = @selector(copyRowValue:);
    // The full value, which the row may show cut short.
    button.toolTip = [NSString stringWithFormat:@"Click to copy: %@", clipboardText];
    [button setAccessibilityLabel:accessibilityLabel];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                     forOrientation:NSLayoutConstraintOrientationHorizontal];
    return button;
}

static NSMenuItem *CRTNoteResumeItem(NSString *title, NSString *action, id target)
{
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:title
                                                   action:@selector(resumeSession:)
                                            keyEquivalent:@""] autorelease];
    item.target = target;
    item.representedObject = action;
    return item;
}

/// The AI session section: its heading, its session and folder (each a row that
/// copies on click) and, when the session can be resumed, the Resume Session
/// menu. The rows are handed back so the window's teardown can cancel their
/// pending "Copied" restores.
static NSView *CRTNoteSessionSection(NSString *tool, NSString *title, NSString *sessionId, NSString *folder,
                                     NSString *resumeCommand, id target,
                                     CRTNoteCopyButton **sessionRowOut,
                                     CRTNoteCopyButton **folderRowOut)
{
    NSString *sectionTitle = title.length > 0 ? title : tool.length > 0 ? tool : @"AI Session";
    NSString *sessionName = tool.length > 0
        ? [NSString stringWithFormat:@"%@ session", tool] : @"AI session";

    // One group for VoiceOver, named after the session, so its rows are read
    // in context.
    NSView *section = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
    section.translatesAutoresizingMaskIntoConstraints = NO;
    [section setAccessibilityElement:YES];
    [section setAccessibilityRole:NSAccessibilityGroupRole];
    [section setAccessibilityLabel:sessionName];

    NSImage *glyph = [NSImage imageWithSystemSymbolName:@"sparkles" accessibilityDescription:nil];
    NSImageView *icon = [NSImageView imageViewWithImage:glyph];
    icon.contentTintColor = [NSColor secondaryLabelColor];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    [icon setAccessibilityElement:NO];

    NSTextField *heading = [NSTextField labelWithString:sectionTitle];
    heading.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
    heading.textColor = [NSColor secondaryLabelColor];
    heading.lineBreakMode = NSLineBreakByTruncatingTail;
    heading.maximumNumberOfLines = 1;
    heading.translatesAutoresizingMaskIntoConstraints = NO;
    [heading setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                      forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSTextField *sessionCaption = CRTNoteRowCaption(@"Session");
    CRTNoteCopyButton *sessionRow = CRTNoteCopyValue(
        sessionId, resumeCommand.length > 0 ? resumeCommand : sessionId,
        [NSString stringWithFormat:@"Session %@", sessionId],
        [NSFont monospacedSystemFontOfSize:11 weight:NSFontWeightRegular], target);

    NSTextField *folderCaption = nil;
    CRTNoteCopyButton *folderRow = nil;
    if (folder.length > 0) {
        NSString *shortFolder = [folder stringByAbbreviatingWithTildeInPath];
        folderCaption = CRTNoteRowCaption(@"Folder");
        folderRow = CRTNoteCopyValue(shortFolder, folder,
                                     [NSString stringWithFormat:@"Folder %@", shortFolder],
                                     [NSFont systemFontOfSize:11], target);
    }

    NSButton *resume = nil;
    if (resumeCommand.length > 0) {
        // Drawn as a pull-down, but a plain button over a plain menu, so every
        // choice, the submenu's included, is sent as any menu item's is: to
        // its own target.
        NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"Resume Session"] autorelease];
        [menu addItem:CRTNoteResumeItem(@"On This Session", @"here", target)];
        [menu addItem:CRTNoteResumeItem(@"In New Tab", @"tab", target)];
        NSMenu *paneMenu = [[[NSMenu alloc] initWithTitle:@"In New Pane"] autorelease];
        [paneMenu addItem:CRTNoteResumeItem(@"Right", @"paneRight", target)];
        [paneMenu addItem:CRTNoteResumeItem(@"Down", @"paneDown", target)];
        NSMenuItem *paneItem = [[[NSMenuItem alloc] initWithTitle:@"In New Pane"
                                                           action:NULL
                                                    keyEquivalent:@""] autorelease];
        paneItem.submenu = paneMenu;
        [menu addItem:paneItem];

        resume = [NSButton buttonWithTitle:@"Resume Session" target:target
                                    action:@selector(showResumeMenu:)];
        resume.image = [NSImage imageWithSystemSymbolName:@"chevron.down"
                                 accessibilityDescription:nil];
        resume.imagePosition = NSImageTrailing;
        resume.imageScaling = NSImageScaleProportionallyDown;
        // Also the button's context menu, which gives VoiceOver its Show Menu
        // action as well as Press.
        resume.menu = menu;
        [resume setAccessibilityRole:NSAccessibilityMenuButtonRole];
        resume.toolTip = [NSString stringWithFormat:@"Close the note and resume the %@", sessionName];
        resume.translatesAutoresizingMaskIntoConstraints = NO;
    }

    NSMutableArray<NSView *> *views =
        [NSMutableArray arrayWithObjects:icon, heading, sessionCaption, sessionRow, nil];
    if (folderRow) {
        [views addObject:folderCaption];
        [views addObject:folderRow];
    }
    if (resume) [views addObject:resume];
    for (NSView *v in views)
        [section addSubview:v];

    // The values end short of the menu, or at the section's edge without one.
    NSLayoutXAxisAnchor *valuesEnd = resume ? resume.leadingAnchor : section.trailingAnchor;
    CGFloat valuesGap = resume ? -12 : 0;

    NSMutableArray<NSLayoutConstraint *> *constraints = [NSMutableArray arrayWithArray:@[
        [icon.leadingAnchor constraintEqualToAnchor:section.leadingAnchor],
        [icon.centerYAnchor constraintEqualToAnchor:heading.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:13],
        [icon.heightAnchor constraintEqualToConstant:13],

        [heading.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:5],
        [heading.topAnchor constraintEqualToAnchor:section.topAnchor],
        [heading.trailingAnchor constraintLessThanOrEqualToAnchor:valuesEnd constant:valuesGap],

        [sessionCaption.leadingAnchor constraintEqualToAnchor:section.leadingAnchor],
        [sessionCaption.firstBaselineAnchor constraintEqualToAnchor:sessionRow.firstBaselineAnchor],
        [sessionRow.leadingAnchor constraintEqualToAnchor:sessionCaption.trailingAnchor constant:6],
        [sessionRow.topAnchor constraintEqualToAnchor:heading.bottomAnchor constant:3],
        [sessionRow.trailingAnchor constraintLessThanOrEqualToAnchor:valuesEnd constant:valuesGap],
    ]];
    NSView *lastRow = sessionRow;
    NSView *lastCaption = sessionCaption;
    if (folderRow) {
        [constraints addObjectsFromArray:@[
            [folderCaption.leadingAnchor constraintEqualToAnchor:section.leadingAnchor],
            // One caption column: the wider caption sets the width of both.
            [folderCaption.widthAnchor constraintEqualToAnchor:sessionCaption.widthAnchor],
            [folderCaption.firstBaselineAnchor constraintEqualToAnchor:folderRow.firstBaselineAnchor],
            [folderRow.leadingAnchor constraintEqualToAnchor:folderCaption.trailingAnchor constant:6],
            [folderRow.topAnchor constraintEqualToAnchor:sessionRow.bottomAnchor constant:1],
            [folderRow.trailingAnchor constraintLessThanOrEqualToAnchor:valuesEnd constant:valuesGap],
        ]];
        lastRow = folderRow;
        lastCaption = folderCaption;
    }

    // Tight around the rows, but never shorter than the menu beside them.
    NSLayoutConstraint *hug = [section.bottomAnchor constraintEqualToAnchor:lastRow.bottomAnchor];
    hug.priority = NSLayoutPriorityDefaultHigh;
    [constraints addObjectsFromArray:@[
        hug,
        [section.bottomAnchor constraintGreaterThanOrEqualToAnchor:lastRow.bottomAnchor],
        [section.bottomAnchor constraintGreaterThanOrEqualToAnchor:lastCaption.bottomAnchor],
    ]];
    if (resume) {
        [constraints addObjectsFromArray:@[
            [resume.trailingAnchor constraintEqualToAnchor:section.trailingAnchor],
            [resume.centerYAnchor constraintEqualToAnchor:section.centerYAnchor],
            [resume.topAnchor constraintGreaterThanOrEqualToAnchor:section.topAnchor],
            [section.bottomAnchor constraintGreaterThanOrEqualToAnchor:resume.bottomAnchor],
        ]];
    }
    [NSLayoutConstraint activateConstraints:constraints];

    *sessionRowOut = sessionRow;
    *folderRowOut = folderRow;
    return section;
}

/// The defaults key for one thing a note window remembers (`prefix` says
/// which) per caller-supplied key, which is the note kind: tab notes and
/// window notes each keep their own.
static NSString *CRTNoteDefaultsKey(NSString *prefix, const QString &sizeKey)
{
    return [NSString stringWithFormat:@"%@.%@", prefix,
            sizeKey.isEmpty() ? @"default" : sizeKey.toNSString()];
}

/// Puts the window back where it last closed, as long as its title bar would
/// still be on a screen (a display may have gone since); centred otherwise.
static void CRTPlaceNoteWindow(NSWindow *win, NSString *originKey)
{
    NSString *stored = [[NSUserDefaults standardUserDefaults] stringForKey:originKey];
    if (stored) {
        const NSPoint topLeft = NSPointFromString(stored);
        NSRect frame = win.frame;
        frame.origin = NSMakePoint(topLeft.x, topLeft.y - NSHeight(frame));
        // The title bar is the part of the frame above the content.
        const CGFloat barHeight = NSMaxY(frame) - NSMaxY([win contentRectForFrameRect:frame]);
        const NSRect titleBar = NSMakeRect(NSMinX(frame), NSMaxY(frame) - barHeight,
                                           NSWidth(frame), barHeight);
        // Less 40 pt at each end: a bar with only a sliver at a screen's edge
        // does not count. More than 40 pt of it must be in a screen's visible
        // frame (clear of the menu bar and the Dock), to drag the window by.
        for (NSScreen *screen in NSScreen.screens) {
            if (NSIntersectsRect(NSInsetRect(titleBar, 40, 0), screen.visibleFrame)) {
                [win setFrameTopLeftPoint:topLeft];
                return;
            }
        }
    }
    [win center];
}

QString NativeAlert::promptNote(const QString &title, const QString &label,
                                const QString &defaultValue,
                                const QString &sizeKey,
                                const QString &kind,
                                const QVariantMap &ai)
{
    QString noteText;
    _lastNoteAction.clear();

    const QString aiSessionId = ai.value(QStringLiteral("sessionId")).toString();

    @autoreleasepool {
        // The size each note kind was last given, and where its window was
        // when it last closed: the top left corner, in screen coordinates.
        NSString *sizeDefaultsKey = CRTNoteDefaultsKey(@"CRTNoteWindowSize", sizeKey);
        NSString *originDefaultsKey = CRTNoteDefaultsKey(@"CRTNoteWindowTopLeft", sizeKey);
        NSSize saved = NSSizeFromString([[NSUserDefaults standardUserDefaults]
                                            stringForKey:sizeDefaultsKey] ?: @"");
        if (saved.width < 320 || saved.height < 220) saved = NSMakeSize(520, 380);

        CRTNoteWindow *win = [[CRTNoteWindow alloc]
            initWithContentRect:NSMakeRect(0, 0, saved.width, saved.height)
                      styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                 NSWindowStyleMaskResizable)
                        backing:NSBackingStoreBuffered
                          defer:NO];
        // The title bar says which kind of note first, so windows are told apart
        // in Mission Control and the Window menu.
        win.title = kind.isEmpty()
            ? title.toNSString()
            : [NSString stringWithFormat:@"%@ — %@", kind.toNSString(), title.toNSString()];
        win.releasedWhenClosed = NO;
        win.minSize = NSMakeSize(320, 220);

        CRTNoteWindowDelegate *delegate = [[CRTNoteWindowDelegate alloc] init];
        win.delegate = delegate;

        NSView *content = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
        win.contentView = content;

        // Header: what the note belongs to, named as the tab strip names it,
        // with the kind of note beneath. The app icon sits at the far corner,
        // large enough to read as the app's own mark rather than a stray glyph.
        NSImageView *appIcon = [NSImageView imageViewWithImage:[NSApp applicationIconImage]];
        appIcon.imageScaling = NSImageScaleProportionallyUpOrDown;
        appIcon.translatesAutoresizingMaskIntoConstraints = NO;

        NSImage *glyph = [NSImage imageWithSystemSymbolName:@"note.text"
                                   accessibilityDescription:nil];
        NSImageView *noteIcon = [NSImageView imageViewWithImage:glyph];
        noteIcon.contentTintColor = [NSColor secondaryLabelColor];
        noteIcon.translatesAutoresizingMaskIntoConstraints = NO;

        // A long title truncates rather than pushing the icon out of the window.
        NSTextField *heading = [NSTextField labelWithString:title.toNSString()];
        heading.font = [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
        heading.lineBreakMode = NSLineBreakByTruncatingTail;
        heading.maximumNumberOfLines = 1;
        heading.toolTip = title.toNSString();
        heading.translatesAutoresizingMaskIntoConstraints = NO;
        [heading setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                          forOrientation:NSLayoutConstraintOrientationHorizontal];

        NSTextField *kindLabel = [NSTextField labelWithString:kind.toNSString()];
        kindLabel.font = [NSFont systemFontOfSize:11];
        kindLabel.textColor = [NSColor secondaryLabelColor];
        kindLabel.hidden = kind.isEmpty();
        kindLabel.translatesAutoresizingMaskIntoConstraints = NO;

        NSButton *smaller = CRTNoteToolButton(@"textformat.size.smaller", @"Smaller Text",
                                              delegate, @selector(smallerFont:));
        NSButton *larger = CRTNoteToolButton(@"textformat.size.larger", @"Larger Text",
                                             delegate, @selector(largerFont:));
        NSButton *pasteButton = CRTNoteToolButton(@"doc.on.clipboard", @"Paste",
                                                  delegate, @selector(pasteNote:));

        NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSZeroRect] autorelease];
        scroll.hasVerticalScroller = YES;
        scroll.borderType = NSBezelBorder;
        scroll.autohidesScrollers = YES;
        scroll.translatesAutoresizingMaskIntoConstraints = NO;

        CRTNoteTextView *tv = [[[CRTNoteTextView alloc] initWithFrame:NSZeroRect] autorelease];
        tv.minSize = NSMakeSize(0, 0);
        tv.maxSize = NSMakeSize(FLT_MAX, FLT_MAX);
        tv.verticallyResizable = YES;
        tv.horizontallyResizable = NO;
        tv.autoresizingMask = NSViewWidthSizable;
        tv.textContainer.containerSize = NSMakeSize(FLT_MAX, FLT_MAX);
        tv.textContainer.widthTracksTextView = YES;
        tv.richText = NO;
        tv.allowsUndo = YES;
        // Notes are read back by tools and by remote clients. Smart quotes and
        // dashes would rewrite what the user typed into characters they did not
        // choose.
        tv.automaticQuoteSubstitutionEnabled = NO;
        tv.automaticDashSubstitutionEnabled = NO;
        tv.automaticTextReplacementEnabled = NO;
        tv.string = defaultValue.toNSString();
        scroll.documentView = tv;

        delegate.textView = tv;
        delegate.smallerButton = smaller;
        delegate.largerButton = larger;
        [delegate applyFontSize:CRTNoteSavedFontSize()];

        NSTextField *hint = [NSTextField labelWithString:label.toNSString()];
        hint.font = [NSFont systemFontOfSize:11];
        hint.textColor = [NSColor secondaryLabelColor];
        hint.lineBreakMode = NSLineBreakByWordWrapping;
        hint.maximumNumberOfLines = 3;
        hint.translatesAutoresizingMaskIntoConstraints = NO;
        [hint setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                       forOrientation:NSLayoutConstraintOrientationHorizontal];

        // "Close", not "Save": closing IS saving. A Save button next to an
        // auto-saving editor only invites the question of what Close would do.
        NSButton *closeButton = [NSButton buttonWithTitle:@"Close" target:win
                                                   action:@selector(performClose:)];
        closeButton.keyEquivalent = @"\r";
        closeButton.translatesAutoresizingMaskIntoConstraints = NO;

        // Always on screen, unlike the hint, which a save error replaces: a note
        // is kept as plain text and reaches every paired device, and people
        // paste tokens into notes.
        NSString *privacyText = @"Saved as plain text and shared with paired devices.";
        NSTextField *privacy = [NSTextField labelWithString:privacyText];
        privacy.font = [NSFont systemFontOfSize:11];
        privacy.textColor = [NSColor secondaryLabelColor];
        privacy.lineBreakMode = NSLineBreakByTruncatingTail;
        privacy.maximumNumberOfLines = 1;
        privacy.toolTip = privacyText;
        privacy.translatesAutoresizingMaskIntoConstraints = NO;
        [privacy setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                          forOrientation:NSLayoutConstraintOrientationHorizontal];

        // The standard help button, at the far end of the tools row: how AI tools
        // use notes, and how to set them up.
        NSButton *helpButton = [NSButton buttonWithTitle:@"" target:delegate
                                                  action:@selector(showAIToolsHelp:)];
        helpButton.bezelStyle = NSBezelStyleHelpButton;
        helpButton.toolTip = @"Notes for AI Tools";
        [helpButton setAccessibilityLabel:@"Notes for AI Tools"];
        helpButton.translatesAutoresizingMaskIntoConstraints = NO;

        // The AI session section, between the header and the tools row, only
        // when the caller names a session.
        NSView *sessionSection = nil;
        CRTNoteCopyButton *sessionRow = nil;
        CRTNoteCopyButton *folderRow = nil;
        if (!aiSessionId.isEmpty()) {
            sessionSection = CRTNoteSessionSection(
                ai.value(QStringLiteral("tool")).toString().toNSString(),
                ai.value(QStringLiteral("heading")).toString().toNSString(),
                aiSessionId.toNSString(),
                ai.value(QStringLiteral("folder")).toString().toNSString(),
                ai.value(QStringLiteral("resumeCommand")).toString().toNSString(),
                delegate, &sessionRow, &folderRow);

            // The section takes its height from the text area, so the minimum
            // grows by as much: the smallest window still leaves the text the
            // room it has without a section.
            CGFloat extra = ceil(sessionSection.fittingSize.height) + 8;
            win.minSize = NSMakeSize(320, 220 + extra);
            if (saved.height < 220 + extra)
                [win setContentSize:NSMakeSize(saved.width, 220 + extra)];
        }

        for (NSView *v in @[appIcon, noteIcon, heading, kindLabel, smaller, larger, pasteButton,
                            privacy, helpButton, scroll, hint, closeButton])
            [content addSubview:v];

        if (sessionSection) {
            [content addSubview:sessionSection];
            [NSLayoutConstraint activateConstraints:@[
                [sessionSection.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:12],
                [sessionSection.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-12],
                [sessionSection.topAnchor constraintEqualToAnchor:appIcon.bottomAnchor constant:8],
            ]];
        }
        NSLayoutYAxisAnchor *toolsTop = sessionSection ? sessionSection.bottomAnchor
                                                       : appIcon.bottomAnchor;

        [NSLayoutConstraint activateConstraints:@[
            [appIcon.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-12],
            [appIcon.topAnchor constraintEqualToAnchor:content.topAnchor constant:10],
            [appIcon.widthAnchor constraintEqualToConstant:40],
            [appIcon.heightAnchor constraintEqualToConstant:40],

            [noteIcon.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:12],
            [noteIcon.centerYAnchor constraintEqualToAnchor:heading.centerYAnchor],
            [noteIcon.widthAnchor constraintEqualToConstant:15],
            [noteIcon.heightAnchor constraintEqualToConstant:15],

            [heading.leadingAnchor constraintEqualToAnchor:noteIcon.trailingAnchor constant:6],
            [heading.topAnchor constraintEqualToAnchor:content.topAnchor constant:12],
            [heading.trailingAnchor constraintLessThanOrEqualToAnchor:appIcon.leadingAnchor constant:-12],

            [kindLabel.leadingAnchor constraintEqualToAnchor:heading.leadingAnchor],
            [kindLabel.topAnchor constraintEqualToAnchor:heading.bottomAnchor constant:2],
            [kindLabel.trailingAnchor constraintLessThanOrEqualToAnchor:appIcon.leadingAnchor constant:-12],

            [smaller.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:12],
            [smaller.topAnchor constraintEqualToAnchor:toolsTop constant:8],
            [larger.leadingAnchor constraintEqualToAnchor:smaller.trailingAnchor constant:4],
            [larger.centerYAnchor constraintEqualToAnchor:smaller.centerYAnchor],
            [pasteButton.leadingAnchor constraintEqualToAnchor:larger.trailingAnchor constant:12],
            [pasteButton.centerYAnchor constraintEqualToAnchor:smaller.centerYAnchor],

            [privacy.leadingAnchor constraintEqualToAnchor:pasteButton.trailingAnchor constant:12],
            [privacy.centerYAnchor constraintEqualToAnchor:smaller.centerYAnchor],
            [privacy.trailingAnchor constraintLessThanOrEqualToAnchor:helpButton.leadingAnchor constant:-12],

            [helpButton.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-12],
            [helpButton.centerYAnchor constraintEqualToAnchor:smaller.centerYAnchor],

            [scroll.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:12],
            [scroll.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-12],
            [scroll.topAnchor constraintEqualToAnchor:smaller.bottomAnchor constant:8],

            [hint.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:12],
            [hint.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:8],
            [hint.bottomAnchor constraintLessThanOrEqualToAnchor:content.bottomAnchor constant:-12],
            [hint.centerYAnchor constraintEqualToAnchor:closeButton.centerYAnchor],
            [hint.trailingAnchor constraintLessThanOrEqualToAnchor:closeButton.leadingAnchor constant:-12],

            [closeButton.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-12],
            [closeButton.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:8],
            [closeButton.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-12],
        ]];

        // Placed once its size is final, which the session section may raise.
        CRTPlaceNoteWindow(win, originDefaultsKey);

        // The text area is what the user came here for, so it starts focused.
        [win makeFirstResponder:tv];
        [win makeKeyAndOrderFront:nil];
        // Modal as runModalForWindow: is, but each event is seen before the
        // session handles it. A click in another CRT Plus window, such as the
        // terminal behind, closes the editor as Close does, which saves; the
        // session drops the click itself, so it goes no further, and an event
        // monitor never sees it. A click in another app leaves the editor open,
        // so a link can be copied from there. The help alert runs its own modal
        // loop, so a click in it never reaches this one.
        NSModalSession session = [NSApp beginModalSessionForWindow:win];
        while ([NSApp runModalSession:session] == NSModalResponseContinue) {
            NSEvent *next = [NSApp nextEventMatchingMask:NSEventMaskAny
                                               untilDate:[NSDate dateWithTimeIntervalSinceNow:0.25]
                                                  inMode:NSModalPanelRunLoopMode
                                                 dequeue:NO];
            // A mouse button pressed in another window comes only as this, with
            // no window (subtype 7, the mouse buttons): the window under the
            // pointer says where it was pressed.
            if (!next || next.type != NSEventTypeSystemDefined || next.subtype != 7) continue;
            NSWindow *clicked = [NSApp windowWithWindowNumber:
                [NSWindow windowNumberAtPoint:[NSEvent mouseLocation] belowWindowWithWindowNumber:0]];
            if (!clicked || clicked == win || clicked.parentWindow == win ||
                [clicked isKindOfClass:[NSPanel class]])
                continue;
            [win performClose:nil];
        }
        [NSApp endModalSession:session];

        // Closing commits. There is no discard path by design.
        noteText = QString::fromNSString(tv.string);
        if (delegate.closeAction)
            _lastNoteAction = QString::fromNSString(delegate.closeAction);
        [sessionRow cancelFeedback];
        [folderRow cancelFeedback];

        // The CONTENT size, not the frame: it is fed back into
        // initWithContentRect: next time, and the frame includes the title bar.
        [[NSUserDefaults standardUserDefaults]
            setObject:NSStringFromSize([win contentRectForFrameRect:win.frame].size)
                      forKey:sizeDefaultsKey];
        [[NSUserDefaults standardUserDefaults]
            setObject:NSStringFromPoint(NSMakePoint(NSMinX(win.frame), NSMaxY(win.frame)))
                      forKey:originDefaultsKey];

        win.delegate = nil;
        [win orderOut:nil];
        // No ARC in this target (see the -fobjc-arc absence in app.pro), so the
        // window and its delegate are ours to release; the views are autoreleased
        // and owned by the window. orderOut: only hides it.
        [win release];
        [delegate release];
    }
    return noteText;
}
