// Writing a note: a text view of the system over the card that Blood draws, for its lines, its spelling and its input methods. And a field
// for a password in the same way.
#import <AppKit/AppKit.h>

void wake_window(void);

@interface NoteText : NSTextView <NSTextViewDelegate>
@property BOOL changed, finished;
@end

static NSEvent *g_handed_on;
// Cmd-S belongs to the document, and Cmd-1 to Cmd-9 and Ctrl-Tab to the tabs: the field goes, and the key comes again once the page
// has the keys.
static bool hands_on(NSEvent *e) {
    unichar key = e.charactersIgnoringModifiers.length ? [e.charactersIgnoringModifiers characterAtIndex:0] : 0;
    bool cmd = (e.modifierFlags & NSEventModifierFlagCommand) != 0, ctrl = (e.modifierFlags & NSEventModifierFlagControl) != 0;
    if (!(cmd && (key == 's' || (key >= '1' && key <= '9'))) && !(ctrl && e.keyCode == 48)) return false;
    g_handed_on = e;
    return true;
}
static void hand_on(void) {
    if (g_handed_on) [NSApp postEvent:g_handed_on atStart:NO];
    g_handed_on = nil;
}

@implementation NoteText
// Not every change comes with a key: the system corrects words, and writes what is dictated.
- (void)textDidChange:(NSNotification *)n {
    self.changed = YES;
    wake_window();
}
// Return keeps the note, and with Shift or Option it begins a line. Escape keeps it as well: `u` takes it back.
- (BOOL)textView:(NSTextView *)view doCommandBySelector:(SEL)command {
    bool line = (NSApp.currentEvent.modifierFlags & (NSEventModifierFlagShift | NSEventModifierFlagOption)) != 0;
    if (command == @selector(insertNewline:) && line) {
        [self insertNewlineIgnoringFieldEditor:nil];
        return YES;
    }
    if (command != @selector(insertNewline:) && command != @selector(cancelOperation:)) return NO;
    self.finished = YES;
    return YES;
}
// The note is kept then.
- (BOOL)performKeyEquivalent:(NSEvent *)e {
    if (!hands_on(e)) return [super performKeyEquivalent:e];
    self.finished = YES;
    return YES;
}
- (void)keyDown:(NSEvent *)e { if (hands_on(e)) self.finished = YES; else [super keyDown:e]; }
@end

static NSColor *colour(uint32_t rgb) { return [NSColor colorWithSRGBRed:(rgb >> 16 & 255) / 255.0 green:(rgb >> 8 & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1]; }

static NSScrollView *g_scroll;
static NoteText *g_note;
static NSView *g_page; // what had the keys before

void shell_note_begin(const uint8_t *text, size_t n, uint32_t rgb, bool dark, double width) {
    NSWindow *w = NSApp.keyWindow ?: NSApp.windows.firstObject;
    g_page = [w.firstResponder isKindOfClass:NSView.class] ? (NSView *)w.firstResponder : nil;
    g_scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, width, 20)];
    g_scroll.drawsBackground = NO;
    g_scroll.hasVerticalScroller = YES;
    g_scroll.autohidesScrollers = YES;
    g_scroll.scrollerStyle = NSScrollerStyleOverlay;
    g_scroll.appearance = [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    g_scroll.hidden = YES;
    g_note = [[NoteText alloc] initWithFrame:g_scroll.bounds];
    g_note.delegate = g_note;
    g_note.richText = NO;
    g_note.allowsUndo = YES;
    g_note.drawsBackground = NO;
    g_note.textContainerInset = NSZeroSize;
    g_note.textContainer.lineFragmentPadding = 0;
    g_note.autoresizingMask = NSViewWidthSizable;
    g_note.font = [NSFont systemFontOfSize:13];
    g_note.textColor = colour(rgb);
    g_note.string = [[NSString alloc] initWithBytes:text length:n encoding:NSUTF8StringEncoding] ?: @"";
    g_scroll.documentView = g_note;
    [w.contentView addSubview:g_scroll];
}

// How high the text is, in points.
double shell_note_height(void) {
    [g_note.layoutManager ensureLayoutForTextContainer:g_note.textContainer];
    return NSHeight([g_note.layoutManager usedRectForTextContainer:g_note.textContainer]);
}

// Puts a view over a part of the window, in points from the top left.
static void place(NSView *view, double x, double y, double width, double height) {
    NSView *content = view.superview;
    NSRect to = NSMakeRect(x, content.isFlipped ? y : NSHeight(content.bounds) - y - height, width, height);
    if (!NSEqualRects(to, view.frame)) view.frame = to;
    view.hidden = NO;
}
// The same with the keys in it.
void shell_note_place(double x, double y, double width, double height) {
    bool first = g_scroll.hidden;
    place(g_scroll, x, y, width, height);
    if (g_scroll.window.firstResponder != g_note) [g_scroll.window makeFirstResponder:g_note];
    if (!first) return;
    [g_note setSelectedRange:NSMakeRange(g_note.string.length, 0)];
    [g_note scrollRangeToVisible:g_note.selectedRange];
}

// Whether the text is another one than at the last question.
bool shell_note_changed(void) {
    bool changed = g_note.changed;
    g_note.changed = NO;
    return changed;
}

// The length of the text in bytes, which are in `out` if there is room for all.
uint64_t shell_note_text(uint8_t *out, size_t cap) {
    @autoreleasepool {
        NSData *text = [g_note.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES];
        if (text.length <= cap) memcpy(out, text.bytes, text.length);
        return text.length;
    }
}

bool shell_note_finished(void) { return g_note.finished; }

void shell_note_end(void) {
    NSWindow *w = g_scroll.window;
    [g_scroll removeFromSuperview];
    if (g_page.window == w) [w makeFirstResponder:g_page];
    g_scroll = nil;
    g_note = nil;
    g_page = nil;
    hand_on();
}

// ---------------------------------------------------------------- a password

@interface PasswordField : NSSecureTextField <NSTextFieldDelegate>
@end

static PasswordField *g_password;
static uint32_t g_password_key; // Return, Escape, or a tab if a key is handed on, once

@implementation PasswordField
- (BOOL)control:(NSControl *)control textView:(NSTextView *)view doCommandBySelector:(SEL)command {
    if (command == @selector(insertNewline:)) [self end:'\r'];
    else if (command == @selector(cancelOperation:)) [self end:27];
    else if (hands_on(NSApp.currentEvent)) [self end:'\t'];
    // there is no other field to go to
    else return command == @selector(insertTab:) || command == @selector(insertBacktab:);
    return YES;
}
- (BOOL)performKeyEquivalent:(NSEvent *)e {
    if (!hands_on(e)) return [super performKeyEquivalent:e];
    [self end:'\t'];
    return YES;
}
- (void)end:(uint32_t)key {
    g_password_key = key;
    wake_window();
}
@end

// Asks for one in an empty field. What it is about is only said to who cannot see it.
void shell_password_begin(const uint8_t *said, size_t n) {
    NSWindow *w = NSApp.keyWindow ?: NSApp.windows.firstObject;
    g_page = [w.firstResponder isKindOfClass:NSView.class] ? (NSView *)w.firstResponder : nil;
    g_password_key = 0;
    g_password = [[PasswordField alloc] initWithFrame:NSZeroRect];
    g_password.delegate = g_password;
    g_password.bordered = NO;
    g_password.drawsBackground = NO;
    g_password.focusRingType = NSFocusRingTypeNone;
    g_password.usesSingleLineMode = YES;
    g_password.cell.scrollable = YES;
    g_password.font = [NSFont systemFontOfSize:15];
    g_password.accessibilityLabel = [[NSString alloc] initWithBytes:said length:n encoding:NSUTF8StringEncoding];
    g_password.hidden = YES;
    [w.contentView addSubview:g_password];
}

// Puts it over a part of the window, in points from the top left, in the colours of now, with the keys in it.
void shell_password_place(double x, double y, double width, double height, uint32_t rgb, uint32_t dim, bool dark) {
    place(g_password, x, y, width, height);
    g_password.appearance = [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    g_password.textColor = colour(rgb);
    g_password.placeholderAttributedString = [[NSAttributedString alloc] initWithString:@"Password" attributes:@{NSForegroundColorAttributeName: colour(dim), NSFontAttributeName: g_password.font}];
    if (g_password.currentEditor) return;
    [g_password.window makeFirstResponder:g_password];
    ((NSTextView *)g_password.currentEditor).insertionPointColor = colour(rgb);
}

// The key that has ended it, once, or 0.
uint32_t shell_password_key(void) {
    uint32_t key = g_password_key;
    g_password_key = 0;
    return key;
}

// The length of what was typed in bytes, which are in `out` if there is room for all. They are written there and nowhere else.
uint64_t shell_password_take(uint8_t *out, size_t cap) {
    @autoreleasepool {
        NSString *typed = g_password.stringValue;
        NSUInteger length = [typed lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        if (length <= cap) [typed getBytes:out maxLength:cap usedLength:NULL encoding:NSUTF8StringEncoding options:0 range:NSMakeRange(0, typed.length) remainingRange:NULL];
        return length;
    }
}

void shell_password_end(void) {
    NSWindow *w = g_password.window;
    g_password.stringValue = @"";
    if (g_page.window == w) [w makeFirstResponder:g_page];
    [g_password removeFromSuperview];
    g_password = nil;
    g_page = nil;
    hand_on();
}
