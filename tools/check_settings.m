// Checks the window of the settings without showing it; `check_settings.sh` builds and runs it.
#include "../app/settings.m"
#import <objc/runtime.h>

// the loop of the window, which is not here
void wake_window(void) {}
NSString *own_requirement(void) { return @"this copy"; }

static int g_failed;
static void expect(BOOL good, const char *what) {
    printf("%s: %s\n", good ? "ok" : "FAILED", what);
    g_failed += !good;
}

static void wait_for(BOOL (^there)(void)) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:1];
    while (!there() && end.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
}

// Words that lack the room for all their letters.
static NSString *cut_words(NSView *view) {
    if ([view isKindOfClass:NSTextField.class] && !view.hiddenOrHasHiddenAncestor && NSWidth(view.bounds) + 0.5 < view.intrinsicContentSize.width) return ((NSTextField *)view).stringValue;
    for (NSView *part in view.subviews) { NSString *cut = cut_words(part); if (cut) return cut; }
    return nil;
}

static void draw(NSWindow *window, NSString *file) {
    [window layoutIfNeeded];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
    NSString *cut = cut_words(window.contentView);
    expect(!cut, cut ? [@"no words are cut: " stringByAppendingString:cut].UTF8String : "no words are cut");
    NSView *all = window.contentView.superview;
    NSSize size = all.bounds.size;
    NSBitmapImageRep *picture = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:size.width * 2 pixelsHigh:size.height * 2 bitsPerSample:8
        samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    picture.size = size;
    [all cacheDisplayInRect:all.bounds toBitmapImageRep:picture];
    [[picture representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file atomically:YES];
}

static void write_from_outside(NSArray<NSString *> *words) {
    [[NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/usr/bin/defaults"] arguments:words error:NULL terminationHandler:nil] waitUntilExit];
}

static NSPopUpButton *choice(NSString *key) {
    for (NSPopUpButton *c in g_settings.choices) if ([c.identifier isEqualToString:key]) return c;
    return nil;
}
static NSSwitch *switched(NSString *key) {
    for (NSSwitch *s in g_settings.switches) if ([s.identifier isEqualToString:key]) return s;
    return nil;
}

// Each switch stores what it says, hears of another process, and has a name for VoiceOver.
static void check_switches(NSString *domain) {
    for (NSSwitch *control in g_settings.switches) {
        NSString *key = control.identifier;
        BOOL before = control.state;
        [control performClick:nil];
        BOOL right = control.accessibilityLabel.length > 0 && [stored(key) isEqualToString:before ? @"0" : @"1"];
        write_from_outside(@[@"write", domain, key, @"-bool", before ? @"YES" : @"NO"]);
        wait_for(^{ return (BOOL)(control.state == before); });
        expect(right && control.state == before, [@"the switch is stored and heard: " stringByAppendingString:key].UTF8String);
        [g_store removeObjectForKey:key];
    }
}

// Types into the field as people do, and leaves it by Enter.
static NSString *typed(NumberField *number, NSString *text) {
    [g_settings.window makeFirstResponder:number.field];
    number.field.currentEditor.string = text;
    [number.field.currentEditor doCommandBySelector:@selector(insertNewline:)];
    return stored(number.identifier);
}

static NSEvent *press(NSView *view, BOOL upper) {
    NSRect all = view.bounds;
    NSPoint at = NSMakePoint(NSMidX(all), NSMinY(all) + NSHeight(all) * (upper != view.flipped ? 0.75 : 0.25));
    return [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:[view convertPoint:at toView:nil] modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:view.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
}

static NSUInteger g_buttons;
static void check_number(NSString *domain) {
    NumberField *number = g_settings.numbers[0];
    Arrows *arrows = number.arrows;
    expect([number.field.stringValue isEqualToString:@"12"] && !number.field.currentEditor && [number.field.accessibilityLabel isEqualToString:@"Page spacing"], "the gap is as usual, and its field waits for a click");
    expect([typed(number, @"30") isEqualToString:@"30"] && arrows.integerValue == 30, "a number that is typed is stored");
    expect([typed(number, @"250") isEqualToString:@"100"] && [typed(number, @"-5") isEqualToString:@"0"] && [number.field.stringValue isEqualToString:@"0"], "out of range is the nearest end");
    typed(number, @"40");
    BOOL same = YES;
    for (NSString *wrong in @[@"", @"wide", @"3x", @"nan", @"inf"]) same = same && [typed(number, wrong) isEqualToString:@"40"] && [number.field.stringValue isEqualToString:@"40"];
    expect(same, "what is no number goes back");

    [g_settings.window makeFirstResponder:number.field];
    write_from_outside(@[@"write", domain, @"pageGap", @"55"]);
    wait_for(^{ return (BOOL)(arrows.integerValue == 55); });
    [g_settings.window makeFirstResponder:nil];
    expect([stored(@"pageGap") isEqualToString:@"55"] && [number.field.stringValue isEqualToString:@"55"], "what another process stores is shown, also in the field that has the keys");
    [g_settings.window makeFirstResponder:number.field];
    number.field.currentEditor.string = @"6";
    [g_settings show];
    expect([number.field.currentEditor.string isEqualToString:@"6"], "what is being typed stays");
    [arrows mouseDown:press(arrows, YES)];
    expect([stored(@"pageGap") isEqualToString:@"7"], "an arrow goes on from what was typed");
    [arrows mouseDown:press(arrows, NO)];
    expect([stored(@"pageGap") isEqualToString:@"6"], "and the other one goes back");
    write_from_outside(@[@"write", domain, @"pageGap", @"many"]);
    wait_for(^{ return (BOOL)(arrows.integerValue == 12); });
    expect([number.field.stringValue isEqualToString:@"12"], "what is no number in the store is as usual");

    method_setImplementation(class_getClassMethod(NSEvent.class, @selector(pressedMouseButtons)), imp_implementationWithBlock(^NSUInteger(id class) { return g_buttons; }));
    g_buttons = 1;
    NSDate *began = [NSDate date];
    [arrows mouseDown:press(arrows, YES)];
    expect(began.timeIntervalSinceNow > -0.2 && [stored(@"pageGap") isEqualToString:@"13"], "an arrow that is held gives the loop back at once");
    wait_for(^{ return (BOOL)(arrows.integerValue >= 18); });
    g_buttons = 0;
    NSInteger there = arrows.integerValue;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    expect(there >= 18 && arrows.integerValue == there && [stored(@"pageGap") isEqualToString:@(there).stringValue], "and goes on until it is let go");
    g_buttons = 1;
    [arrows mouseDown:press(arrows, NO)];
    [arrows mouseUp:press(arrows, NO)];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:HELD_SECONDS + 0.1]];
    expect(arrows.integerValue == there - 1, "a short press is one step, also when the button is down again elsewhere");
    [g_store removeObjectForKey:@"pageGap"];
}

static void check_controls(NSString *domain) {
    expect(choice(@"theme").indexOfSelectedItem == 0 && choice(@"lightTheme").indexOfSelectedItem == 0 && switched(@"opensWhereStopped").state, "nothing stored shows the defaults");
    const char *themes = "dDefault\ndGruvbox\nlGruvbox\nlMy Theme";
    shell_offer_themes((const uint8_t *)themes, strlen(themes));
    expect([choice(@"darkTheme").itemTitles isEqualToArray:(@[@"Default", @"Default", @"Gruvbox"])] && choice(@"lightTheme").numberOfItems == 3, "each appearance has its themes to choose from");
    [choice(@"lightTheme") selectItemAtIndex:1];
    [choice(@"lightTheme") sendAction:choice(@"lightTheme").action to:choice(@"lightTheme").target];
    shell_offer_themes((const uint8_t *)themes, strlen(themes));
    write_from_outside(@[@"write", domain, @"darkTheme", @"My Theme"]);
    wait_for(^{ return (BOOL)(choice(@"darkTheme").numberOfItems == 4); });
    expect([choice(@"darkTheme").titleOfSelectedItem isEqualToString:@"My Theme"], "a light theme that is worn in the dark is shown");
    expect([stored(@"lightTheme") isEqualToString:@"Gruvbox"] && choice(@"lightTheme").indexOfSelectedItem == 1 && choice(@"lightTheme").numberOfItems == 3, "a theme is stored by its name, and stays chosen in a new list, once if it is light and dark");
    [choice(@"closing") selectItemAtIndex:1];
    [choice(@"closing") sendAction:choice(@"closing").action to:choice(@"closing").target];
    [switched(@"opensWhereStopped") performClick:nil];
    expect([stored(@"closing") isEqualToString:@"save"] && [stored(@"opensWhereStopped") isEqualToString:@"0"], "a choice and a switch are stored");
    write_from_outside(@[@"write", domain, @"theme", @"dark"]);
    // the row and the appearance do not have to change in the same moment
    wait_for(^{ return (BOOL)(choice(@"theme").indexOfSelectedItem == 2 && [NSApp.appearance.name isEqualToString:NSAppearanceNameDarkAqua]); });
    expect(choice(@"theme").indexOfSelectedItem == 2 && [NSApp.appearance.name isEqualToString:NSAppearanceNameDarkAqua], "what another process stores is shown and worn");
    write_from_outside(@[@"write", domain, @"theme", @"sepia"]);
    wait_for(^{ return (BOOL)(choice(@"theme").indexOfSelectedItem == 0 && NSApp.appearance == nil); });
    expect(choice(@"theme").indexOfSelectedItem == 0 && NSApp.appearance == nil, "a theme that is not known is that of the system");
}

static void check_icons(void) {
    NSString *own = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Icon\r"];
    expect(g_settings.icons[0].state && g_settings.icons.count == [NSBundle.mainBundle pathsForResourcesOfType:@"png" inDirectory:@"icons"].count + 1, "all icons are there, and its own is chosen");
    [g_settings.icons[1] performClick:nil];
    expect([NSFileManager.defaultManager fileExistsAtPath:own] && g_settings.icons[1].state && !g_settings.icons[0].state, "a click changes the icon of the application");
    [NSFileManager.defaultManager removeItemAtPath:own error:NULL];
    keep_icon();
    [g_settings show];
    expect([NSFileManager.defaultManager fileExistsAtPath:own] && g_settings.icons[1].state, "a new copy of the application gets the chosen icon again");
    [NSFileManager.defaultManager removeItemAtPath:own error:NULL];
    NSString *application = NSBundle.mainBundle.bundlePath;
    NSApp.applicationIconImage = [[NSImage alloc] initWithSize:NSMakeSize(1, 1)];
    [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions: @0555} ofItemAtPath:application error:NULL];
    keep_icon();
    expect(![NSFileManager.defaultManager fileExistsAtPath:own] && NSApp.applicationIconImage.size.width > 1 && g_settings.icons[1].state, "in a folder that cannot be written, the Dock shows it");
    [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions: @0755} ofItemAtPath:application error:NULL];
    keep_icon();
    [g_settings.icons[0] performClick:nil];
    expect(![NSFileManager.defaultManager fileExistsAtPath:own] && g_settings.icons[0].state, "the first one brings back its own");
}

// A window that is not shown cannot close, so this only says whether it was asked to.
@interface Asked : NSObject <NSWindowDelegate>
@property int times;
@end
@implementation Asked
- (BOOL)windowShouldClose:(NSWindow *)window { self.times++; return NO; }
@end

// Escape goes to the window as from the loop of the toolkit, and Cmd-W by way of what its menu calls.
static void check_closing(NSWindow *window) {
    Asked *asked = [Asked new];
    window.delegate = asked;
    [window sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:window.windowNumber context:nil
        characters:@"\e" charactersIgnoringModifiers:@"\e" isARepeat:NO keyCode:53]];
    expect(asked.times == 1, "Escape closes it");
    [window performClose:nil];
    expect(asked.times == 2, "Close closes it");
}

static uint32_t answered(NSUInteger button, BOOL never_again, BOOL twice) {
    shell_ask_to_save((const uint8_t *)"a.pdf", 5);
    g_question.suppressionButton.state = never_again;
    if (twice) shell_ask_to_save((const uint8_t *)"a.pdf", 5); else [g_question.buttons[button] performClick:nil];
    wait_for(^{ return (BOOL)(g_question == nil); });
    return shell_take_answer();
}

// What is asked and told comes over a window, which is behind the picture of the desktop here.
static void put_behind_desktop(NSWindow *window) {
    window.level = CGWindowLevelForKey(kCGDesktopWindowLevelKey) - 1;
    [window orderFrontRegardless];
}

static void check_question(void) {
    NSWindow *document = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 600) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    document.contentView.wantsLayer = YES;
    document.releasedWhenClosed = NO;
    put_behind_desktop(document);
    [g_store removeObjectForKey:@"closing"];
    expect(answered(1, YES, NO) == 3 && stored(@"closing").length == 0, "to cancel is not kept, and is asked again");
    expect(answered(2, NO, NO) == 2 && stored(@"closing").length == 0, "not to save is asked again next time");
    expect(answered(2, YES, NO) == 2 && [stored(@"closing") isEqualToString:@"discard"], "unless it was the last time");
    [g_store removeObjectForKey:@"closing"];
    uint32_t meant[] = {4, 5, 3};
    BOOL right = YES;
    for (NSUInteger i = 0; i < 3; i++) {
        shell_ask_about_seal(i == 1);
        [g_question.buttons[i] performClick:nil];
        wait_for(^{ return (BOOL)(g_question == nil); });
        right = right && shell_take_answer() == meant[i];
    }
    expect(right && stored(@"closing").length == 0, "before a save into a signed document: a copy, anyway or not at all, and none is kept");
    uint32_t said[2];
    BOOL kept[2];
    for (NSUInteger i = 0; i < 2; i++) {
        // Not Now first
        shell_explain_access();
        [g_question.buttons[1 - i] performClick:nil];
        wait_for(^{ return (BOOL)(g_question == nil); });
        said[i] = shell_take_answer();
        kept[i] = shell_has_explained_access();
    }
    expect(said[0] == 7 && !kept[0] && said[1] == 6 && kept[1], "the word on access comes again after Not Now, and not after Continue");
    [g_store setObject:@"1" forKey:EXPLAINED];
    expect(!shell_has_explained_access(), "but it does for another build");
    expect(answered(0, YES, YES) == 1 && [stored(@"closing") isEqualToString:@"save"] && shell_take_answer() == 0, "asked twice it saves, and an answer is given once");
}

// This program is its own command line here, and makes the link in the place that the settings look at in the check.
static NSString *link_folder(void) { return [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"bin"]; }
static int answer_as_command_line(void) {
    [NSFileManager.defaultManager createDirectoryAtPath:link_folder() withIntermediateDirectories:YES attributes:nil error:NULL];
    puts("The command is in ~/.local/bin/hyssop.");
    return ![NSFileManager.defaultManager createSymbolicLinkAtPath:[link_folder() stringByAppendingPathComponent:@"hyssop"] withDestinationPath:NSBundle.mainBundle.executablePath error:NULL];
}

static void check_command(void) {
    NSWindow *window = g_settings.window;
    put_behind_desktop(window);
    [g_settings show];
    expect(!g_settings.makeCommand.hidden && g_settings.isCommand.hidden, "the command line tool can be installed");
    [g_settings.makeCommand performClick:nil];
    wait_for(^{ return (BOOL)(window.attachedSheet && g_settings.makeCommand.hidden); });
    expect(window.attachedSheet && g_settings.makeCommand.hidden && !g_settings.isCommand.hidden, "and then it is, and the reader hears where");
    if (window.attachedSheet) [window endSheet:window.attachedSheet];
    [window orderOut:nil];
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc == 2 && !strcmp(argv[1], "install-cli")) return answer_as_command_line();
        g_own_commands = link_folder();
        if (argc != 3) return 2;
        NSString *folder = @(argv[1]), *domain = @(argv[2]);
        [NSApplication sharedApplication].activationPolicy = NSApplicationActivationPolicyProhibited;
        NSMenuItem *first = [NSMenuItem new];
        first.submenu = [NSMenu new];
        NSApp.mainMenu = [NSMenu new];
        [NSApp.mainMenu addItem:first];
        shell_offer_settings((const uint8_t *)argv[2], strlen(argv[2]));
        NSMenuItem *entry = first.submenu.itemArray[0];
        expect(entry.target == g_settings && [entry.keyEquivalent isEqualToString:@","], "the menu of the application has it");
        [g_settings build];
        [g_settings show];
        NSWindow *window = g_settings.window;
        NSTabViewController *tabs = (NSTabViewController *)window.contentViewController;
        for (NSString *theme in @[@"light", @"dark"]) {
            NSApp.appearance = [NSAppearance appearanceNamed:[theme isEqualToString:@"dark"] ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
            for (NSInteger i = 0; i < (NSInteger)tabs.tabViewItems.count; i++) {
                tabs.selectedTabViewItemIndex = i;
                NSString *title = tabs.tabViewItems[i].viewController.title;
                draw(window, [NSString stringWithFormat:@"%@/%@-%@.png", folder, title.lowercaseString, theme]);
                if (![window.title isEqualToString:title]) expect(NO, "the window has the name of its pane");
            }
        }
        NSApp.appearance = nil;
        check_switches(domain);
        check_controls(domain);
        // where the field is
        tabs.selectedTabViewItemIndex = 1;
        check_number(domain);
        check_icons();
        check_closing(window);
        check_question();
        check_command();
        return g_failed > 0;
    }
}
