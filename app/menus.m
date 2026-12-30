// The menus, which the toolkit begins and this fills. What is in them, what can be done and which keys there are comes from
// `menus.blood`; a choice goes back there. An item has its place in that table, from 1, as its tag.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

void bring_documents(NSArray<NSURL *> *files);
void wake_window(void);
NSArray<NSString *> *recent_documents(NSUInteger most);
void forget_recent_documents(void);

enum { CAN = 1, ON = 2, ANYWHERE = 4, MOST_RECENT = 10 };

static NSMutableArray<NSMenuItem *> *g_items;
static NSData *g_states;
// What was chosen and when, until the window takes it.
static NSMutableArray<NSNumber *> *g_chosen, *g_times;

// Those of the system have tags of their own.
static bool is_ours(NSMenuItem *item) { return item.tag > 0 && (NSUInteger)item.tag <= g_items.count && g_items[item.tag - 1] == item; }

static uint8_t state_of(NSMenuItem *item) { return is_ours(item) && (NSUInteger)item.tag <= g_states.length ? ((const uint8_t *)g_states.bytes)[item.tag - 1] : 0; }

static bool has_question(void) {
    for (NSWindow *w in NSApp.windows) if (w.attachedSheet) return true;
    return false;
}

static bool settings_have_keys(void) { return [NSApp.keyWindow.identifier isEqualToString:@"settings"]; }

static bool closes_tab(NSMenuItem *item) { return [item.keyEquivalent isEqualToString:@"w"]; }

// Whether its key with Cmd is what is asked about, and not a menu that opens.
static bool is_pressed(NSMenuItem *item) {
    NSEvent *e = NSApp.currentEvent;
    return e.type == NSEventTypeKeyDown && item.keyEquivalent.length > 0 && [e.charactersIgnoringModifiers caseInsensitiveCompare:item.keyEquivalent] == NSOrderedSame;
}

@interface Menus : NSObject <NSMenuItemValidation, NSMenuDelegate>
@end
@implementation Menus
// The settings are a window as well, and Cmd-W closes the one that has the keys.
- (void)choose:(NSMenuItem *)item {
    if (closes_tab(item) && settings_have_keys()) return [NSApp.keyWindow performClose:item];
    [g_chosen addObject:@(item.tag)];
    [g_times addObject:@(clock_gettime_nsec_np(CLOCK_UPTIME_RAW))];
    wake_window();
}
- (void)openRecent:(NSMenuItem *)item { bring_documents(@[[NSURL fileURLWithPath:item.representedObject]]); }
- (void)forgetRecent:(NSMenuItem *)item { forget_recent_documents(); }

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    uint8_t state = state_of(item);
    // two names, or a check mark
    NSArray<NSString *> *names = item.representedObject;
    if (item.action == @selector(choose:)) {
        if (names.count == 2) item.title = names[(state & ON) != 0]; else item.state = state & ON ? NSControlStateValueOn : NSControlStateValueOff;
    }
    // while there is a question, it comes first; to close once more answers it
    if (closes_tab(item)) return YES;
    if (has_question()) return NO;
    if (item.action == @selector(openRecent:)) return YES;
    if (item.action == @selector(forgetRecent:)) return item.menu.numberOfItems > 1;
    if (!(state & ANYWHERE) && settings_have_keys()) return NO;
    // the system swallows the key of a grey item. It may follow another key that the window has not seen yet, so that one decides, and
    // says why if there is nothing to do.
    return (state & CAN) || is_pressed(item);
}

// Open Recent, when it is opened. Two files of one name are told apart by their folders.
- (void)menuNeedsUpdate:(NSMenu *)menu {
    [menu removeAllItems];
    NSArray<NSString *> *paths = recent_documents(MOST_RECENT);
    NSCountedSet<NSString *> *names = [NSCountedSet setWithArray:[paths valueForKey:@"lastPathComponent"]];
    for (NSString *path in paths) {
        NSString *name = path.lastPathComponent, *folder = path.stringByDeletingLastPathComponent.lastPathComponent;
        NSMenuItem *item = [menu addItemWithTitle:[names countForObject:name] > 1 ? [NSString stringWithFormat:@"%@ (%@)", name, folder] : name action:@selector(openRecent:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = path;
        item.toolTip = path;
    }
    if (paths.count > 0) [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"Clear Menu" action:@selector(forgetRecent:) keyEquivalent:@""].target = self;
}
// Or it would be made for each key with Cmd.
- (BOOL)menuHasKeyEquivalent:(NSMenu *)menu forEvent:(NSEvent *)e target:(id *)target action:(SEL *)action { return NO; }
@end

// The menus do not keep the object that they call.
static Menus *g_menus;

// Without a title it is that of the application.
static NSMenu *menu_in(NSMenu *menu, NSString *title, NSInteger at) {
    if (title.length == 0) return menu.itemArray.firstObject.submenu;
    for (NSMenuItem *item in menu.itemArray) if ([item.submenu.title isEqualToString:title]) return item.submenu;
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
    item.submenu = [[NSMenu alloc] initWithTitle:title];
    [menu insertItem:item atIndex:MIN(at, menu.numberOfItems)];
    return item.submenu;
}

// One of those that the toolkit has made, or a new one.
static NSMenuItem *made(NSMenu *menu, NSString *title, NSString *selector, NSString *key) {
    if ([selector isEqualToString:@"openRecent:"]) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
        item.submenu = [[NSMenu alloc] initWithTitle:title];
        item.submenu.delegate = g_menus;
        return item;
    }
    NSInteger there = selector.length > 0 ? [menu indexOfItemWithTarget:nil andAction:NSSelectorFromString(selector)] : -1;
    if (there >= 0) {
        NSMenuItem *item = menu.itemArray[there];
        [menu removeItemAtIndex:there];
        return item;
    }
    NSArray<NSString *> *names = [title componentsSeparatedByString:@"|"];
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:names[0] action:selector.length > 0 ? NSSelectorFromString(selector) : @selector(choose:) keyEquivalent:key];
    bool shift = key.length > 0 && ([NSCharacterSet.uppercaseLetterCharacterSet characterIsMember:[key characterAtIndex:0]] || [@"{}" containsString:key]);
    item.keyEquivalentModifierMask = NSEventModifierFlagCommand | (shift ? NSEventModifierFlagShift : 0);
    if (selector.length == 0) {
        item.target = g_menus;
        item.representedObject = names;
    }
    return item;
}

// What the toolkit or the system had in a menu comes after ours, behind one line.
static void part(NSMenu *menu, NSInteger ours) {
    while (menu.numberOfItems > ours && menu.itemArray[ours].separatorItem) [menu removeItemAtIndex:ours];
    if (menu.numberOfItems > ours && !menu.itemArray[ours].hidden && !menu.itemArray[ours].alternate) [menu insertItem:NSMenuItem.separatorItem atIndex:ours];
}

// Fills the menus of the toolkit, which makes them with the window. A line has the menu, the one in it, the title, the key, the
// selector if it is not for us, and whether a line comes before it.
void shell_build_menus(const uint8_t *lines, size_t n) {
    @autoreleasepool {
        g_menus = [Menus new];
        g_items = [NSMutableArray array];
        g_chosen = [NSMutableArray array];
        g_times = [NSMutableArray array];
        // the system lets only one item have a key, and the one of the toolkit to close the window has Cmd-W. The one that the system
        // puts beside it, for all windows, would do the same: each window is a process
        NSMenu *last;
        NSInteger at = 0, menus = 0;
        for (NSMenuItem *item in NSApp.windowsMenu.itemArray) if (item.action == @selector(performClose:) || item.action == NSSelectorFromString(@"closeAll:")) [NSApp.windowsMenu removeItem:item];
        for (NSString *line in [[[NSString alloc] initWithBytes:lines length:n encoding:NSUTF8StringEncoding] componentsSeparatedByString:@"\n"]) {
            NSArray<NSString *> *said = [line componentsSeparatedByString:@"\t"];
            NSMenu *menu = menu_in(NSApp.mainMenu, said[0], menus + 1);
            if (menu != last) {
                if (last) part(last, at);
                last = menu;
                menus++;
                at = 0;
            }
            if (said[5].length > 0) [menu insertItem:NSMenuItem.separatorItem atIndex:at++];
            NSMenuItem *item = made(menu, said[2], said[4], said[3]);
            item.tag = (NSInteger)g_items.count + 1;
            [g_items addObject:item];
            if (said[1].length > 0) {
                NSInteger before = menu.numberOfItems;
                [menu_in(menu, said[1], at) addItem:item];
                at += menu.numberOfItems - before;
            } else [menu insertItem:item atIndex:at++];
            if ([said[0] isEqualToString:@"Help"]) NSApp.helpMenu = menu;
        }
        part(last, at);
        // what the toolkit's own view is asked about, which would allow all of it
        class_addMethod(NSClassFromString(@"UiMetalView"), @selector(validateMenuItem:), imp_implementationWithBlock(^BOOL(NSView<NSUserInterfaceValidations> *view, NSMenuItem *item) {
            return [view validateUserInterfaceItem:item] && !has_question() && (!is_ours(item) || (state_of(item) & CAN));
        }), "B@:@");
    }
}

// What can be chosen from now on, a byte for each item.
void shell_show_menus(const uint8_t *states, size_t n) { @autoreleasepool { g_states = [NSData dataWithBytes:states length:n]; } }

// The key of each item without one of Cmd, on a line of its own. It is only shown, at the end of the item: as its key the system
// would take it from whoever types.
void shell_label_menus(const uint8_t *keys, size_t n) {
    @autoreleasepool {
        NSArray<NSString *> *all = [[[NSString alloc] initWithBytes:keys length:n encoding:NSUTF8StringEncoding] componentsSeparatedByString:@"\n"];
        for (NSUInteger i = 0; i < MIN(all.count, g_items.count); i++) g_items[i].badge = all[i].length > 0 ? [[NSMenuItemBadge alloc] initWithString:all[i]] : nil;
    }
}

// The number of the item that was chosen first, if that was before this time, once.
uint64_t shell_take_choice(uint64_t before) {
    if (g_chosen.count == 0 || g_times[0].unsignedLongLongValue >= before) return 0;
    uint64_t number = g_chosen[0].unsignedLongLongValue;
    [g_chosen removeObjectAtIndex:0];
    [g_times removeObjectAtIndex:0];
    return number;
}

void shell_reveal_file(const uint8_t *path, size_t n) {
    @autoreleasepool {
        NSString *name = [[NSString alloc] initWithBytes:path length:n encoding:NSUTF8StringEncoding];
        if (name) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:name]]];
    }
}

// Testing only: whether an item can be chosen, as the system finds out when its menu opens. A hidden window never has the keys, so
// the one that would be asked is looked for from the text or the view that has them in it.
static bool can_choose(NSMenuItem *item, id *target) {
    id asked = item.target;
    if (!asked) for (NSResponder *r = NSApp.windows.firstObject.firstResponder; r && !asked; r = r.nextResponder) if ([r respondsToSelector:item.action]) asked = r;
    if (target) *target = asked;
    if (!asked || !item.action) return item.hasSubmenu;
    return [asked respondsToSelector:@selector(validateMenuItem:)] ? [asked validateMenuItem:item] : ![asked respondsToSelector:@selector(validateUserInterfaceItem:)] || [asked validateUserInterfaceItem:item];
}
static void tell(NSMenu *menu, NSString *path) {
    if (menu.delegate == g_menus) [g_menus menuNeedsUpdate:menu];
    for (NSMenuItem *item in menu.itemArray) {
        if (item.separatorItem) { fprintf(stderr, "menu %s: -\n", path.UTF8String); continue; }
        bool can = can_choose(item, NULL);
        NSEventModifierFlags f = item.keyEquivalentModifierMask;
        NSString *key = item.keyEquivalent.length == 0 ? @"" : [NSString stringWithFormat:@"%@%@%@%@%@", f & NSEventModifierFlagControl ? @"⌃" : @"", f & NSEventModifierFlagOption ? @"⌥" : @"",
            f & NSEventModifierFlagShift ? @"⇧" : @"", f & NSEventModifierFlagCommand ? @"⌘" : @"", item.keyEquivalent.uppercaseString];
        fprintf(stderr, "menu %s: %ld|%s|%s|%s|%s%s\n", path.UTF8String, (long)item.tag, item.title.UTF8String, key.UTF8String, item.badge.stringValue.UTF8String ?: "", can ? "" : "grey",
            item.state == NSControlStateValueOn ? "on" : "");
        if (item.submenu) tell(item.submenu, [NSString stringWithFormat:@"%@/%@", path, item.title]);
    }
}
// Testing only: prints all menus, or chooses the item with this number, or one of the recent documents from 200 on.
void shell_check_menus(uint32_t number) {
    if (number == 0) {
        for (NSMenuItem *top in NSApp.mainMenu.itemArray) tell(top.submenu, top.submenu.title);
        return;
    }
    NSMenuItem *item;
    id target;
    if (number < 200) item = number <= g_items.count ? g_items[number - 1] : nil;
    else for (NSMenuItem *one in g_items) if (one.submenu.delegate == g_menus) {
        [g_menus menuNeedsUpdate:one.submenu];
        if (number - 200 < one.submenu.itemArray.count) item = one.submenu.itemArray[number - 200];
    }
    if (!item || !can_choose(item, &target)) fprintf(stderr, "that item is grey: %s\n", item.title.UTF8String);
    else [NSApp sendAction:item.action to:target from:item];
}
