// The settings: the window that `Settings…` opens, and the place where they are kept. What a choice means is decided in
// `preferences.blood`; both sides use the same names for what is stored, and take a value that they do not know for the default.
#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <libproc.h>

void wake_window(void);

static const CGFloat PANE_WIDTH = 480, MARGIN = 20, ROW_HEIGHT = 40, ROW_INSET = 12, NUMBER_WIDTH = 44;
static const NSUInteger ICONS_IN_A_ROW = 5;
// Of an icon with the clear edge that all icons have, a tenth on each side: what is seen of it has some 64 points.
static const CGFloat ICON_SIZE = 80, ICON_EDGE = 0.1;
// How long an arrow is held before it goes on by itself, and from one step to the next.
static const NSTimeInterval HELD_SECONDS = 0.4, STEP_SECONDS = 0.05;

// None until `shell_offer_settings`: then nothing is stored, and everything is as by default.
static NSUserDefaults *g_store;
static NSString *g_domain;

static NSString *stored(NSString *key) { return [[g_store objectForKey:key] description] ?: @""; }

static NSString *text_of(const uint8_t *bytes, size_t n) { return [[NSString alloc] initWithBytes:bytes length:n encoding:NSUTF8StringEncoding]; }

// The length of a text in `out`, or 0 if it does not fit.
static uint64_t put(NSString *text, uint8_t *out, size_t cap) {
    size_t n = [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (n > cap) return 0;
    [text getBytes:out maxLength:cap usedLength:NULL encoding:NSUTF8StringEncoding options:0 range:NSMakeRange(0, text.length) remainingRange:NULL];
    return n;
}

// What is stored as a text, with 1 and 0 for yes and no. It is empty if there is nothing.
uint64_t shell_read_setting(const uint8_t *key, size_t n, uint8_t *out, size_t cap) {
    @autoreleasepool {
        NSString *name = text_of(key, n);
        return name ? put(stored(name), out, cap) : 0;
    }
}

// An empty text removes it.
void shell_write_setting(const uint8_t *key, size_t n, const uint8_t *value, size_t length) {
    @autoreleasepool {
        NSString *name = text_of(key, n);
        if (name) [g_store setObject:length > 0 ? text_of(value, length) : nil forKey:name];
    }
}

// Hands over what was written to the system, for a program that ends at once.
bool shell_settle_settings(void) {
    @autoreleasepool { return [g_store synchronize]; }
}

// The end of the application, whatever its other threads wait for.
void shell_leave(void) {
    shell_settle_settings();
    exit(0);
}

// The names of all that is stored, with a 0 between them.
uint64_t shell_setting_names(uint8_t *out, size_t cap) {
    @autoreleasepool { return g_domain ? put([[g_store persistentDomainForName:g_domain].allKeys componentsJoinedByString:@"\0"], out, cap) : 0; }
}

// Opens a text in the editor of the system, whatever its name ends in.
void shell_edit_text(const uint8_t *path, size_t n) {
    @autoreleasepool {
        NSString *name = text_of(path, n);
        NSURL *editor = [NSWorkspace.sharedWorkspace URLForApplicationToOpenContentType:UTTypePlainText];
        if (!name || !editor) { NSBeep(); return; }
        [NSWorkspace.sharedWorkspace openURLs:@[[NSURL fileURLWithPath:name]] withApplicationAtURL:editor
            configuration:[NSWorkspaceOpenConfiguration configuration] completionHandler:nil];
    }
}

// The documents that were closed last are those with a bookmark, for which `bookmark.blood` says what is stored: the time comes last.
// To forget them keeps where the reader stopped in each, and only says since when they count.
// ponytail: it asks for as many files whether they are there; one on a server that does not answer would keep the menu waiting, and
// the start page, which has a thread of its own for it.
static NSString *const BOOKMARK = @"stopped ", *const FORGOTTEN = @"recentForgotten";
NSArray<NSString *> *recent_documents(NSUInteger most) {
    NSDictionary<NSString *, id> *all = g_domain ? [g_store persistentDomainForName:g_domain] : @{};
    NSInteger since = stored(FORGOTTEN).integerValue;
    NSMutableDictionary<NSString *, NSNumber *> *closed = [NSMutableDictionary dictionary];
    for (NSString *key in all) {
        if (![key hasPrefix:BOOKMARK]) continue;
        NSInteger at = [[all[key] description] componentsSeparatedByString:@" "].lastObject.integerValue;
        if (at > since) closed[[key substringFromIndex:BOOKMARK.length]] = @(at);
    }
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    for (NSString *path in [closed keysSortedByValueUsingComparator:^(NSNumber *a, NSNumber *b) { return [b compare:a]; }])
        if (paths.count < most && [NSFileManager.defaultManager fileExistsAtPath:path]) [paths addObject:path];
    return paths;
}
void forget_recent_documents(void) { [g_store setObject:@((NSInteger)NSDate.date.timeIntervalSince1970) forKey:FORGOTTEN]; }

// The documents that are open, as `bookmark.blood` writes them, all in braces. Before that is their window for as long as it is open:
// its process and when that began, as numbers of processes come again. Both are one entry, so that no window sees half of a change.
static NSString *const TABS = @"openTabs";
static NSString *window_of(pid_t process) {
    struct proc_bsdinfo p;
    if (proc_pidinfo(process, PROC_PIDTBSDINFO, 0, &p, sizeof p) != sizeof p) return @"";
    return [NSString stringWithFormat:@"%d %llu.%06llu ", process, p.pbi_start_tvsec, p.pbi_start_tvusec];
}
void shell_store_tabs(const uint8_t *tabs, size_t n, bool open) {
    @autoreleasepool { [g_store setObject:[open ? window_of(getpid()) : @"" stringByAppendingString:text_of(tabs, n)] forKey:TABS]; }
}
// Whether they are those of no window, as after it has closed.
bool shell_tabs_are_left(void) {
    @autoreleasepool { return g_store && (stored(TABS).length == 0 || [stored(TABS) hasPrefix:@"{"]); }
}
// Whether they are those of a window that is there, and has not crashed.
bool shell_tabs_are_open(void) {
    @autoreleasepool {
        NSString *window = window_of(stored(TABS).intValue);
        return window.length > 0 && [stored(TABS) hasPrefix:window];
    }
}

// What a button has asked for, until it is taken.
static bool g_wants_keys, g_wants_themes;
static bool take(bool *wish) {
    bool wanted = *wish;
    *wish = false;
    return wanted;
}
bool shell_take_wish_for_keys(void) { return take(&g_wants_keys); }
bool shell_take_wish_for_themes(void) { return take(&g_wants_themes); }

void shell_show_folder(const uint8_t *path, size_t n) {
    @autoreleasepool {
        NSString *name = text_of(path, n);
        if (!name || ![NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:name isDirectory:YES]]) NSBeep();
    }
}

// The name of a picture in the folder `icons` of the application is what is stored; the icon that it came with has none.
static NSString *icon_file(NSString *name) { return name.length > 0 ? [NSBundle.mainBundle pathForResource:name ofType:@"png" inDirectory:@"icons"] : nil; }
static NSImage *icon_named(NSString *name) {
    NSString *file = icon_file(name);
    return file ? [[NSImage alloc] initWithContentsOfFile:file] : nil;
}

// The Finder and the Dock keep it, also while the application is closed: macOS puts it in the file `Icon\r` in its folder. If
// that cannot be written, only the Dock shows it, while the application runs. An empty name is the icon that it came with.
static BOOL wear_icon(NSString *name) {
    if (name.length > 0 && !icon_file(name)) return NO;
    [g_store setObject:name.length > 0 ? name : nil forKey:@"icon"];
    NSString *application = NSBundle.mainBundle.bundlePath;
    if ([NSFileManager.defaultManager isWritableFileAtPath:application]) [NSWorkspace.sharedWorkspace setIcon:icon_named(name) forFile:application options:0];
    return YES;
}
bool shell_wear_icon(const uint8_t *name, size_t n) {
    @autoreleasepool { return wear_icon(text_of(name, n)); }
}

// One that a newer copy of the application has no more is none.
static NSString *icon_in_use(void) {
    NSString *name = stored(@"icon");
    return icon_file(name) ? name : @"";
}

// A newer copy of the application comes with its own icon, and gets the one again that was chosen for the copy before.
static void keep_icon(void) {
    NSString *own = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Icon\r"], *name = icon_in_use();
    if (name.length == 0 || [NSFileManager.defaultManager fileExistsAtPath:own]) return;
    wear_icon(name);
    NSApp.applicationIconImage = icon_named(name);
}

static BOOL is_default_reader(void) {
    NSURL *reader = [NSWorkspace.sharedWorkspace URLForApplicationToOpenContentType:UTTypePDF];
    return reader && [[NSBundle bundleWithURL:reader].bundleIdentifier isEqualToString:NSBundle.mainBundle.bundleIdentifier];
}

@interface SettingsWindow : NSWindow
@end
@implementation SettingsWindow
- (void)cancelOperation:(id)sender { [self performClose:sender]; }
// Escape is only sure to get there by way of the bindings of the system.
- (void)keyDown:(NSEvent *)event { [self interpretKeyEvents:@[event]]; }
@end

// The window has the size of its pane, and its top stays where it is. The buttons at the top have room between them.
@interface Panes : NSTabViewController
@end
@implementation Panes
- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    NSMutableArray *all = [NSMutableArray array];
    for (NSToolbarItemIdentifier pane in [super toolbarDefaultItemIdentifiers:toolbar]) [all addObjectsFromArray:all.count ? @[NSToolbarSpaceItemIdentifier, pane] : @[pane]];
    return all;
}
- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return [[super toolbarAllowedItemIdentifiers:toolbar] arrayByAddingObject:NSToolbarSpaceItemIdentifier];
}
- (void)tabView:(NSTabView *)view didSelectTabViewItem:(NSTabViewItem *)item {
    [super tabView:view didSelectTabViewItem:item];
    NSWindow *window = self.view.window;
    NSRect frame = [window frameRectForContentRect:(NSRect){NSZeroPoint, item.viewController.preferredContentSize}];
    frame.origin = NSMakePoint(window.frame.origin.x, NSMaxY(window.frame) - frame.size.height);
    [window setFrame:frame display:YES animate:window.visible];
    // a field with a number would take the keys, and nobody has asked for that
    [window makeFirstResponder:nil];
}
@end

// Whether the terminal has the command, in one of the folders that `install-cli` uses or in that of Homebrew.
static NSString *g_own_commands = @"~/.local/bin";
static BOOL is_command(void) {
    NSString *own = NSBundle.mainBundle.executablePath.stringByResolvingSymlinksInPath;
    for (NSString *folder in @[@"/usr/local/bin", @"/opt/homebrew/bin", g_own_commands.stringByExpandingTildeInPath])
        if ([[folder stringByAppendingPathComponent:@"hyssop"].stringByResolvingSymlinksInPath isEqualToString:own]) return YES;
    return NO;
}

// An icon with its name under it, and the ring of the one that is chosen.
@interface IconButton : NSButton
@end
@implementation IconButton
- (void)drawRect:(NSRect)dirty {
    [super drawRect:dirty];
    if (self.state != NSControlStateValueOn) return;
    NSRect icon = [self.cell imageRectForBounds:self.bounds];
    CGFloat edge = icon.size.width * ICON_EDGE - 4;
    NSBezierPath *ring = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(icon, edge, edge) xRadius:18 yRadius:18];
    ring.lineWidth = 3;
    [NSColor.controlAccentColor setStroke];
    [ring stroke];
}
@end

// AppKit follows a press on the arrows in a loop of its own until it ends, and the pages would stand still as long. So each step is a
// short press for it, and as long as the button is held a timer makes more of them.
@interface Arrows : NSStepper
@property (weak) NSTimer *repeating;
@end
@implementation Arrows
- (void)press:(NSEvent *)down {
    [NSApp postEvent:[NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:down.locationInWindow modifierFlags:0 timestamp:down.timestamp
        windowNumber:down.windowNumber context:nil eventNumber:down.eventNumber clickCount:1 pressure:0] atStart:YES];
    [super mouseDown:down];
}
- (void)mouseDown:(NSEvent *)down {
    // what is typed beside them counts first
    [self.window makeFirstResponder:nil];
    [self press:down];
    [self.repeating invalidate];
    __weak Arrows *me = self;
    NSTimer *timer = [NSTimer timerWithTimeInterval:STEP_SECONDS repeats:YES block:^(NSTimer *t) {
        if (me && (NSEvent.pressedMouseButtons & 1)) [me press:down]; else [t invalidate];
    }];
    timer.fireDate = [NSDate dateWithTimeIntervalSinceNow:HELD_SECONDS];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSDefaultRunLoopMode];
    self.repeating = timer;
}
- (void)mouseUp:(NSEvent *)up { [self.repeating invalidate]; }
@end

// A whole number to type, and the arrows beside it, which know its range and what was last shown.
@interface NumberField : NSStackView
@property NSTextField *field;
@property Arrows *arrows;
@property NSInteger usual;
@end
@implementation NumberField
- (void)setAccessibilityLabel:(NSString *)label { self.field.accessibilityLabel = self.arrows.accessibilityLabel = label; }
@end

static NSTextField *caption(NSString *text) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = [NSFont preferredFontForTextStyle:NSFontTextStyleSubheadline options:@{}];
    label.textColor = NSColor.secondaryLabelColor;
    return label;
}

static NSStackView *column(NSArray<NSView *> *views, CGFloat spacing) {
    NSStackView *stack = [NSStackView stackViewWithViews:views];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = spacing;
    return stack;
}

// What is chosen at the left, with a word about it if there is one, and the control at the right.
static NSView *row(NSString *title, NSString *note, NSView *control) {
    NSTextField *label = [NSTextField labelWithString:title];
    NSView *words = note ? column(@[label, caption(note)], 2) : label;
    NSStackView *row = [NSStackView new];
    [row addView:words inGravity:NSStackViewGravityLeading];
    [row addView:control inGravity:NSStackViewGravityTrailing];
    row.edgeInsets = NSEdgeInsetsMake(0, ROW_INSET, 0, ROW_INSET);
    control.accessibilityLabel = title;
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:ROW_HEIGHT].active = YES;
    [row.heightAnchor constraintGreaterThanOrEqualToAnchor:words.heightAnchor constant:16].active = YES;
    return row;
}

// Rows in a rounded box, with lines between them.
static NSView *group(NSArray<NSView *> *rows) {
    NSBox *box = [NSBox new];
    box.boxType = NSBoxCustom;
    box.titlePosition = NSNoTitle;
    box.cornerRadius = 10;
    box.borderColor = NSColor.separatorColor;
    box.fillColor = NSColor.quinarySystemFillColor;
    NSStackView *stack = column(@[], 0);
    for (NSView *row in rows) {
        if (row != rows[0]) {
            NSBox *line = [NSBox new];
            line.boxType = NSBoxSeparator;
            [stack addArrangedSubview:line];
            [line.widthAnchor constraintEqualToAnchor:stack.widthAnchor constant:-2 * ROW_INSET].active = YES;
            [line.centerXAnchor constraintEqualToAnchor:stack.centerXAnchor].active = YES;
        }
        [stack addArrangedSubview:row];
        [row.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
    }
    [box addSubview:stack];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:box.topAnchor], [stack.bottomAnchor constraintEqualToAnchor:box.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:box.leadingAnchor], [stack.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],
    ]];
    return box;
}

static NSTabViewItem *pane(NSString *title, NSString *symbol, NSArray<NSView *> *groups) {
    NSStackView *stack = column(groups, MARGIN);
    stack.edgeInsets = NSEdgeInsetsMake(MARGIN, MARGIN, MARGIN, MARGIN);
    [stack.widthAnchor constraintEqualToConstant:PANE_WIDTH].active = YES;
    for (NSView *group in groups) [group.widthAnchor constraintEqualToConstant:PANE_WIDTH - 2 * MARGIN].active = YES;
    NSViewController *content = [NSViewController new];
    content.view = stack;
    content.title = title;
    content.preferredContentSize = stack.fittingSize;
    NSTabViewItem *item = [NSTabViewItem tabViewItemWithViewController:content];
    item.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    return item;
}

@interface Settings : NSObject <NSWindowDelegate>
@property NSWindow *window;
// Each has the name of what it changes as its identifier.
@property NSMutableArray<NSPopUpButton *> *choices;
@property NSMutableArray<NSSwitch *> *switches;
@property NSMutableArray<NumberField *> *numbers;
@property NSMutableArray<IconButton *> *icons;
@property NSButton *makeDefault;
@property NSTextField *isDefault;
@property NSButton *makeCommand;
@property NSTextField *isCommand;
@end

// The themes to choose from: `d` or `l` for a dark or a light one, and its name. One that is both is there twice.
static NSArray<NSString *> *g_themes;

@implementation Settings
// The names of what can be chosen, and what is stored for each. The first is the default.
- (NSPopUpButton *)choiceOf:(NSString *)key among:(NSArray<NSString *> *)titles stored:(NSArray<NSString *> *)values {
    NSPopUpButton *choice = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [choice addItemsWithTitles:titles];
    [choice.itemArray enumerateObjectsUsingBlock:^(NSMenuItem *item, NSUInteger i, BOOL *stop) { item.representedObject = values[i]; }];
    choice.identifier = key;
    choice.target = self;
    choice.action = @selector(choose:);
    [self.choices addObject:choice];
    return choice;
}
// Those for the dark or for the light appearance, and the one that is worn, as the command line can put any theme into either.
// None is chosen by an empty name.
- (NSPopUpButton *)themesFor:(NSString *)key { return [self choiceOf:key among:@[] stored:@[]]; }
- (void)listThemes:(NSPopUpButton *)choice {
    [choice removeAllItems];
    NSString *sort = [choice.identifier isEqualToString:@"darkTheme"] ? @"d" : @"l";
    for (NSString *theme in [@[sort] arrayByAddingObjectsFromArray:g_themes ?: @[]]) {
        NSString *name = [theme substringFromIndex:1];
        if (![theme hasPrefix:sort] && (![name isEqualToString:stored(choice.identifier)] || [g_themes containsObject:[sort stringByAppendingString:name]])) continue;
        // not `addItemWithTitle:`, which takes away another one of that name
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:name.length > 0 ? name : @"Default" action:nil keyEquivalent:@""];
        item.representedObject = name;
        [choice.menu addItem:item];
    }
}
- (void)choose:(NSPopUpButton *)choice { [g_store setObject:choice.selectedItem.representedObject forKey:choice.identifier]; }

// The tag of a switch is what it is by default.
- (NSSwitch *)switchOf:(NSString *)key otherwise:(BOOL)on {
    NSSwitch *control = [NSSwitch new];
    control.controlSize = NSControlSizeSmall;
    control.identifier = key;
    control.tag = on;
    control.target = self;
    control.action = @selector(turn:);
    [self.switches addObject:control];
    return control;
}
- (void)turn:(NSSwitch *)control { [g_store setBool:control.state == NSControlStateValueOn forKey:control.identifier]; }

- (NumberField *)numberOf:(NSString *)key from:(NSInteger)least to:(NSInteger)most otherwise:(NSInteger)usual {
    NSTextField *field = [NSTextField textFieldWithString:@""];
    field.alignment = NSTextAlignmentRight;
    [field.widthAnchor constraintEqualToConstant:NUMBER_WIDTH].active = YES;
    field.target = self;
    field.action = @selector(type:);
    [field.cell setSendsActionOnEndEditing:YES];
    Arrows *arrows = [Arrows new];
    arrows.minValue = least;
    arrows.maxValue = most;
    arrows.valueWraps = NO;
    arrows.target = self;
    arrows.action = @selector(step:);
    NumberField *number = [NumberField stackViewWithViews:@[field, arrows]];
    number.spacing = 4;
    [number setHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    number.identifier = key;
    number.field = field;
    number.arrows = arrows;
    number.usual = usual;
    [self.numbers addObject:number];
    return number;
}
// What is out of range is its nearest end, and what is no number goes back to what was there.
- (void)type:(NSTextField *)field {
    NumberField *number = (NumberField *)field.superview;
    NSScanner *scanner = [NSScanner scannerWithString:field.stringValue];
    double typed;
    if ([scanner scanDouble:&typed] && scanner.atEnd) {
        NSInteger before = number.arrows.integerValue;
        number.arrows.integerValue = lround(fmin(fmax(typed, number.arrows.minValue), number.arrows.maxValue));
        if (number.arrows.integerValue != before) [self step:number.arrows];
    }
    field.integerValue = number.arrows.integerValue;
}
- (void)step:(Arrows *)arrows { [g_store setInteger:arrows.integerValue forKey:arrows.superview.identifier]; }
- (void)showNumber:(NumberField *)number {
    // not while another one is being typed
    NSText *typing = number.field.currentEditor;
    if (typing && ![typing.string isEqualToString:@(number.arrows.integerValue).stringValue]) return;
    NSString *said = stored(number.identifier);
    NSInteger n = said.integerValue;
    BOOL good = [said isEqualToString:@(n).stringValue] && n >= number.arrows.minValue && n <= number.arrows.maxValue;
    number.field.integerValue = number.arrows.integerValue = good ? n : number.usual;
}

- (IconButton *)buttonOf:(NSString *)name showing:(NSImage *)image {
    IconButton *button = [IconButton new];
    [button setButtonType:NSButtonTypeRadio];
    image.size = NSMakeSize(ICON_SIZE, ICON_SIZE);
    button.image = button.alternateImage = image;
    button.imagePosition = NSImageAbove;
    button.font = [NSFont preferredFontForTextStyle:NSFontTextStyleSubheadline options:@{}];
    NSString *words = [name stringByReplacingOccurrencesOfString:@"-" withString:@" "];
    button.title = name.length > 0 ? [[words substringToIndex:1].uppercaseString stringByAppendingString:[words substringFromIndex:1]] : @"Default";
    button.identifier = name;
    button.target = self;
    button.action = @selector(chooseIcon:);
    [self.icons addObject:button];
    return button;
}
- (void)chooseIcon:(IconButton *)button {
    if (!wear_icon(button.identifier)) NSBeep();
    [self show];
}
// ponytail: they are all shown at once; some fifty fit on a screen, and more would need to scroll.
- (NSView *)iconGrid {
    [self buttonOf:@"" showing:[NSBundle.mainBundle imageForResource:[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleIconFile"]]];
    NSArray<NSString *> *files = [NSBundle.mainBundle pathsForResourcesOfType:@"png" inDirectory:@"icons"];
    for (NSString *file in [files sortedArrayUsingSelector:@selector(localizedStandardCompare:)])
        [self buttonOf:file.lastPathComponent.stringByDeletingPathExtension showing:[[NSImage alloc] initWithContentsOfFile:file]];
    NSGridView *grid = [NSGridView new];
    for (NSUInteger i = 0; i < self.icons.count; i += ICONS_IN_A_ROW)
        [grid addRowWithViews:[self.icons subarrayWithRange:NSMakeRange(i, MIN(ICONS_IN_A_ROW, self.icons.count - i))]];
    grid.rowSpacing = 10;
    grid.columnSpacing = 0;
    for (NSInteger i = 0; i < grid.numberOfColumns; i++) [grid columnAtIndex:i].width = (PANE_WIDTH - 2 * (MARGIN + ROW_INSET)) / ICONS_IN_A_ROW;
    return grid;
}

- (void)editKeys:(id)sender {
    g_wants_keys = true;
    wake_window();
}
- (void)openThemes:(id)sender {
    g_wants_themes = true;
    wake_window();
}

- (void)becomeDefault:(id)sender {
    [NSWorkspace.sharedWorkspace setDefaultApplicationAtURL:NSBundle.mainBundle.bundleURL toOpenContentType:UTTypePDF completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self show]; });
    }];
}

- (void)installCommand:(id)sender {
    NSTask *task = [NSTask new];
    NSPipe *said = [NSPipe pipe];
    task.executableURL = NSBundle.mainBundle.executableURL;
    task.arguments = @[@"install-cli"];
    task.standardOutput = task.standardError = said;
    task.terminationHandler = ^(NSTask *ended) {
        NSString *text = [[NSString alloc] initWithData:[said.fileHandleForReading readDataToEndOfFile] encoding:NSUTF8StringEncoding];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self show];
            NSAlert *told = [NSAlert new];
            told.messageText = ended.terminationStatus == 0 ? @"The command-line tool is installed" : @"The command-line tool could not be installed";
            told.informativeText = text ?: @"";
            [told beginSheetModalForWindow:self.window completionHandler:nil];
        });
    };
    [task launchAndReturnError:NULL];
}

- (NSTabViewItem *)general {
    NSButton *edit = [NSButton buttonWithTitle:@"Edit…" target:self action:@selector(editKeys:)];
    NSMutableArray<NSView *> *files = [NSMutableArray arrayWithObject:row(@"Keyboard shortcuts", @"Changes apply when you save the file", edit)];
    // the system knows only what is in a bundle as an application
    if (NSBundle.mainBundle.bundleIdentifier) {
        self.makeDefault = [NSButton buttonWithTitle:@"Set as Default…" target:self action:@selector(becomeDefault:)];
        self.isDefault = [NSTextField labelWithString:@"Hyssop"];
        self.isDefault.textColor = NSColor.secondaryLabelColor;
        NSStackView *either = [NSStackView stackViewWithViews:@[self.makeDefault, self.isDefault]];
        [either setHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        [files addObject:row(@"Default PDF reader", nil, either)];
        self.makeCommand = [NSButton buttonWithTitle:@"Install" target:self action:@selector(installCommand:)];
        self.isCommand = [NSTextField labelWithString:@"Installed"];
        self.isCommand.textColor = NSColor.secondaryLabelColor;
        NSStackView *command = [NSStackView stackViewWithViews:@[self.makeCommand, self.isCommand]];
        [command setHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        [files addObject:row(@"Command-line tool", @"Use Hyssop from Terminal and with AI agents", command)];
    }
    return pane(@"General", @"gearshape", @[group(@[
        row(@"Unsaved changes", @"When closing a document with unsaved highlights or notes", [self choiceOf:@"closing" among:@[@"Ask", @"Save", @"Discard"] stored:@[@"ask", @"save", @"discard"]]),
        row(@"Open documents in", nil, [self choiceOf:@"opening" among:@[@"New Tab", @"Current Tab", @"New Window"] stored:@[@"tab", @"replace", @"window"]]),
        row(@"Resume where you left off", @"Reopen documents at the last page you read", [self switchOf:@"opensWhereStopped" otherwise:YES]),
        row(@"Reopen tabs", @"Bring back your open tabs when you start Hyssop", [self switchOf:@"reopensTabs" otherwise:YES]),
    ]), group(files)]);
}

- (NSTabViewItem *)reading {
    return pane(@"Reading", @"book", @[group(@[
        row(@"Highlight current line", @"Show a band behind the line at the cursor", [self switchOf:@"highlightLine" otherwise:NO]),
        row(@"Move between columns", @"Press h at the start of a line or l at the end", [self switchOf:@"crossColumns" otherwise:NO]),
        row(@"Link style", @"For links with a box around them in the PDF", [self choiceOf:@"links" among:@[@"Original", @"Underlined", @"Hidden"] stored:@[@"boxes", @"underline", @"hidden"]]),
        row(@"Page spacing", @"0 to 100 points", [self numberOf:@"pageGap" from:0 to:100 otherwise:12]),
    ])]);
}

- (NSTabViewItem *)appearance {
    NSMutableArray<NSView *> *groups = [NSMutableArray arrayWithArray:@[group(@[
        row(@"Appearance", nil, [self choiceOf:@"theme" among:@[@"System", @"Light", @"Dark"] stored:@[@"system", @"light", @"dark"]]),
        row(@"Light theme", nil, [self themesFor:@"lightTheme"]),
        row(@"Dark theme", nil, [self themesFor:@"darkTheme"]),
        row(@"Custom themes", @"Changes apply when you save a theme file", [NSButton buttonWithTitle:@"Open Folder" target:self action:@selector(openThemes:)]),
    ]), group(@[
        row(@"Show title bar", @"With close, minimize and zoom buttons", [self switchOf:@"titleBar" otherwise:NO]),
        row(@"Tab bar position", @"Shown when two or more tabs are open", [self choiceOf:@"tabs" among:@[@"Top", @"Bottom", @"Left", @"Right"] stored:@[@"top", @"bottom", @"left", @"right"]]),
        row(@"Seamless background", @"Match the background to the page color", [self switchOf:@"seamlessBackground" otherwise:NO]),
    ])]];
    if (NSBundle.mainBundle.bundleIdentifier) {
        NSStackView *icons = column(@[[NSTextField labelWithString:@"App icon"], [self iconGrid]], 6);
        icons.edgeInsets = NSEdgeInsetsMake(ROW_INSET, ROW_INSET, ROW_INSET, ROW_INSET);
        [groups addObject:group(@[icons])];
    }
    return pane(@"Appearance", @"paintpalette", groups);
}

- (void)build {
    self.choices = [NSMutableArray array];
    self.switches = [NSMutableArray array];
    self.numbers = [NSMutableArray array];
    self.icons = [NSMutableArray array];
    NSTabViewController *tabs = [Panes new];
    tabs.tabStyle = NSTabViewControllerTabStyleToolbar;
    tabs.tabViewItems = @[[self general], [self reading], [self appearance]];
    // `shell_hide_buttons` knows it by its class, and leaves it its buttons
    self.window = [SettingsWindow windowWithContentViewController:tabs];
    self.window.styleMask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable;
    self.window.toolbarStyle = NSWindowToolbarStylePreference;
    self.window.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace | NSWindowCollectionBehaviorFullScreenAuxiliary;
    self.window.identifier = @"settings";
    self.window.releasedWhenClosed = NO;
    self.window.delegate = self;
    [self.window center];
}

// Every control says what is stored now.
- (void)show {
    if (!self.window) return;
    for (NSPopUpButton *choice in self.choices) if ([choice.identifier hasSuffix:@"Theme"]) [self listThemes:choice];
    for (NSPopUpButton *choice in self.choices) [choice selectItemAtIndex:MAX([choice indexOfItemWithRepresentedObject:stored(choice.identifier)], 0)];
    for (NSSwitch *control in self.switches) {
        NSString *said = stored(control.identifier);
        control.state = [said isEqualToString:@"1"] || (control.tag && ![said isEqualToString:@"0"]);
    }
    for (NumberField *number in self.numbers) [self showNumber:number];
    NSString *icon = icon_in_use();
    for (IconButton *button in self.icons) button.state = [button.identifier isEqualToString:icon];
    self.isDefault.hidden = !(self.makeDefault.hidden = is_default_reader());
    self.isCommand.hidden = !(self.makeCommand.hidden = is_command());
}

- (void)open:(id)sender {
    if (!self.window) [self build];
    [self show];
    [self.window makeKeyAndOrderFront:nil];
}
- (void)windowDidBecomeKey:(NSNotification *)n { [self show]; }
// What is typed counts also without Enter.
- (void)windowWillClose:(NSNotification *)n { [self.window makeFirstResponder:nil]; }

- (void)wearTheme {
    NSAppearanceName name = @{@"light": NSAppearanceNameAqua, @"dark": NSAppearanceNameDarkAqua}[stored(@"theme")];
    NSApp.appearance = name ? [NSAppearance appearanceNamed:name] : nil;
}

// Something was chosen, here or in the process of another document. What `preferences.blood` reads needs nothing from here.
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    // the loop waits for events, and would only see it with the next one
    wake_window();
    if ([key isEqualToString:TABS]) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([key isEqualToString:@"theme"]) [self wearTheme];
        if ([key isEqualToString:@"icon"]) NSApp.applicationIconImage = icon_named(stored(key));
        [self show];
    });
}
@end

// Neither the menu nor the store keep the object they call.
static Settings *g_settings;

// The settings are read from this domain and written to it from now on.
void shell_use_settings(const uint8_t *domain, size_t n) {
    @autoreleasepool {
        g_domain = text_of(domain, n);
        // the domain of the application itself is no suite
        g_store = [g_domain isEqualToString:NSBundle.mainBundle.bundleIdentifier] ? NSUserDefaults.standardUserDefaults : [[NSUserDefaults alloc] initWithSuiteName:g_domain];
    }
}

// Uses this domain, shows what is in it, and adds the settings to the menu of the application, which the toolkit has made with
// the window.
void shell_offer_settings(const uint8_t *domain, size_t n) {
    @autoreleasepool {
        shell_use_settings(domain, n);
        g_settings = [Settings new];
        for (NSString *key in @[@"closing", @"opening", @"opensWhereStopped", @"reopensTabs", @"theme", @"lightTheme", @"darkTheme", @"links", @"titleBar", @"tabs", @"pageGap", @"seamlessBackground", @"highlightLine", @"crossColumns", @"icon", FORGOTTEN, TABS]) [g_store addObserver:g_settings forKeyPath:key options:0 context:NULL];
        [g_settings wearTheme];
        keep_icon();
        NSMenu *menu = NSApp.mainMenu.itemArray.firstObject.submenu;
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"Settings…" action:@selector(open:) keyEquivalent:@","];
        item.target = g_settings;
        [menu insertItem:item atIndex:0];
        [menu insertItem:[NSMenuItem separatorItem] atIndex:1];
    }
}

// From the menu Help: the command-line tool is in the first pane.
void shell_open_settings(void) {
    @autoreleasepool {
        [g_settings open:nil];
        ((NSTabViewController *)g_settings.window.contentViewController).selectedTabViewItemIndex = 0;
    }
}

// A line for each theme, as in `g_themes`.
void shell_offer_themes(const uint8_t *lines, size_t n) {
    @autoreleasepool {
        g_themes = [text_of(lines, n) componentsSeparatedByString:@"\n"];
        [g_settings show];
    }
}

// The question whether to save what is not saved, before a document is closed, and the one before the first save into a signed
// document. The answers are `ANSWER_SAVE` and the others in `preferences.blood`.
static NSAlert *g_question;
static uint32_t g_answer;

// The build for which the reader has gone on from the word on access. macOS takes each build for another application, as it is signed
// without an identity, and asks again.
static NSString *const EXPLAINED = @"accessExplained";
static NSString *this_build(void) {
    NSDate *made;
    [NSBundle.mainBundle.executableURL getResourceValue:&made forKey:NSURLContentModificationDateKey error:NULL];
    return [NSString stringWithFormat:@"%.0f", made.timeIntervalSince1970];
}
// Outside of its bundle the program asks for no folders, see `ask_for_folders`, and only a check has it explain that.
bool shell_has_explained_access(void) {
    @autoreleasepool {
        if (!NSBundle.mainBundle.bundleIdentifier && !NSProcessInfo.processInfo.environment[@"HYSSOP_CHECK_ACCESS"]) return true;
        return [stored(EXPLAINED) isEqualToString:this_build()];
    }
}
uint32_t shell_take_answer(void) {
    uint32_t answer = g_answer;
    g_answer = 0;
    return answer;
}

// Asked again while it is open, as by a second Cmd-Q, it is answered with its first button. A key that is held down says nothing.
static bool is_asked_again(void) {
    if (!g_question) return false;
    NSEvent *e = NSApp.currentEvent;
    if (e.type != NSEventTypeKeyDown || !e.isARepeat) [g_question.buttons[0] performClick:nil];
    return true;
}

// The window with the documents.
NSWindow *window_to_ask_in(void) {
    for (NSWindow *w in NSApp.windows) if (w.visible && w.contentView.layer && w != g_settings.window) return w;
    return nil;
}

// Shows the question over the window. The buttons mean these answers, in their order.
static void put_question(uint32_t first, uint32_t second, uint32_t third) {
    NSWindow *window = window_to_ask_in();
    void (^answered)(NSModalResponse) = ^(NSModalResponse button) {
        g_answer = button == NSAlertFirstButtonReturn ? first : button == NSAlertSecondButtonReturn ? second : button == NSAlertThirdButtonReturn ? third : 3;
        if ((g_answer == 1 || g_answer == 2) && g_question.suppressionButton.state) [g_store setObject:g_answer == 1 ? @"save" : @"discard" forKey:@"closing"];
        if (g_answer == 6) [g_store setObject:this_build() forKey:EXPLAINED];
        g_question = nil;
        wake_window();
    };
    if (window) [g_question beginSheetModalForWindow:window completionHandler:answered]; else answered([g_question runModal]);
}

void shell_ask_to_save(const uint8_t *document, size_t n) {
    @autoreleasepool {
        if (is_asked_again()) return;
        g_question = [NSAlert new];
        g_question.messageText = [NSString stringWithFormat:@"Do you want to save the changes made to “%@”?", text_of(document, n)];
        g_question.informativeText = @"Your highlights and notes will be lost if you don’t save them.";
        [g_question addButtonWithTitle:@"Save"];
        [g_question addButtonWithTitle:@"Cancel"];
        NSButton *discard = [g_question addButtonWithTitle:@"Don’t Save"];
        discard.hasDestructiveAction = YES;
        discard.keyEquivalent = @"d";
        discard.keyEquivalentModifierMask = NSEventModifierFlagCommand;
        g_question.showsSuppressionButton = YES;
        g_question.suppressionButton.title = @"Don’t ask again";
        put_question(1, 3, 2);
    }
}

// Before macOS asks for one folder after the other. False if another question is there.
bool shell_explain_access(void) {
    @autoreleasepool {
        if (g_question) return false;
        g_question = [NSAlert new];
        g_question.messageText = @"Allow Hyssop to find your PDFs?";
        g_question.informativeText = @"To list the PDFs on your Mac, Hyssop needs access to the folders where you keep them. macOS will ask you about Documents, Downloads, Desktop and iCloud Drive, one at a time.\n\nYou can change this later in System Settings.";
        [g_question addButtonWithTitle:@"Continue"];
        [g_question addButtonWithTitle:@"Not Now"].keyEquivalent = @"\033";
        put_question(6, 7, 7);
        return true;
    }
}
void shell_ask_about_seal(bool certified) {
    @autoreleasepool {
        if (is_asked_again()) return;
        g_question = [NSAlert new];
        g_question.messageText = certified ? @"This PDF is certified." : @"This PDF is signed.";
        g_question.informativeText = certified
            ? @"If you save your highlights and notes, it loses its certification. Saving a copy keeps the original unchanged."
            : @"If you save your highlights and notes, other apps will show that it was changed after signing. Saving a copy keeps the original unchanged.";
        [g_question addButtonWithTitle:@"Save a Copy…"];
        [g_question addButtonWithTitle:@"Save Anyway"].hasDestructiveAction = YES;
        [g_question addButtonWithTitle:@"Cancel"];
        put_question(4, 5, 3);
    }
}
