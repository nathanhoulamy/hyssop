// How documents reach the application: opened from the Finder, dropped on the icon or the window, or chosen in the file picker.
// The window takes them and decides where each of them opens; one in a window of its own starts the application again. And which
// documents there are.
#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#include <crt_externs.h>
#include <mach-o/dyld.h>
#include <sys/stat.h>

// Through a link in the PATH macOS does not see that the program belongs to an application: no name, no icon, and no way to
// open a document. So it starts again from where it is. Does nothing if it was not started through a link.
void shell_leave_link(void) {
    char path[PATH_MAX], real[PATH_MAX];
    uint32_t size = sizeof path;
    struct stat s;
    if (_NSGetExecutablePath(path, &size) != 0 || lstat(path, &s) != 0 || !S_ISLNK(s.st_mode) || !realpath(path, real)) return;
    char **args = *_NSGetArgv();
    args[0] = real;
    execv(real, args);
}

// Whether the Finder or the Dock has started the application, and not somebody in a terminal or a program there.
bool shell_started_by_system(void) { return getppid() == 1; }

static void open_in_new_processes(NSArray<NSURL *> *files) {
    for (NSURL *file in files) {
        // the system cannot start a program outside of an application bundle with a document
        if (!NSBundle.mainBundle.bundleIdentifier) {
            NSError *error;
            if (![NSTask launchedTaskWithExecutableURL:NSBundle.mainBundle.executableURL arguments:@[file.path] error:&error terminationHandler:nil])
                NSLog(@"cannot open %@: %@", file.lastPathComponent, error.localizedDescription);
            continue;
        }
        NSWorkspaceOpenConfiguration *how = [NSWorkspaceOpenConfiguration configuration];
        how.createsNewApplicationInstance = YES;
        [NSWorkspace.sharedWorkspace openURLs:@[file] withApplicationAtURL:NSBundle.mainBundle.bundleURL configuration:how
            completionHandler:^(NSRunningApplication *app, NSError *error) {
                if (error) NSLog(@"cannot open %@: %@", file.lastPathComponent, error.localizedDescription);
            }];
    }
}

// Paths of documents that wait for the window to take them.
static NSMutableArray<NSString *> *g_arrived;

// The loop of the window goes on after an event.
void wake_window(void) {
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0
        windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:YES];
}

void bring_documents(NSArray<NSURL *> *files) {
    if (!g_arrived) g_arrived = [NSMutableArray array];
    for (NSURL *file in files) if (file.fileURL) [g_arrived addObject:file.path];
    wake_window();
}

// Texts with a 0 after each, as many as fit; those are gone then. Without room, the length of all of them.
static uint64_t take(NSMutableArray<NSString *> *from, uint8_t *out, size_t cap) {
    size_t used = 0;
    NSUInteger k = 0;
    for (; k < from.count; k++) {
        const char *bytes = from[k].UTF8String;
        size_t n = strlen(bytes) + 1;
        if (cap > 0 && n > cap - used) break;
        if (cap > 0) memcpy(out + used, bytes, n);
        used += n;
    }
    if (cap > 0) [from removeObjectsInRange:NSMakeRange(0, k)];
    return used;
}
uint64_t shell_take_documents(uint8_t *out, size_t cap) { @autoreleasepool { return take(g_arrived, out, cap); } }

void shell_pick_documents(void) {
    @autoreleasepool {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.allowedContentTypes = @[UTTypePDF];
        panel.allowsMultipleSelection = YES;
        if ([panel runModal] == NSModalResponseOK) bring_documents(panel.URLs);
    }
}

// Where a copy of the document goes: beside it, with ` copy` after its name, unless the reader wants it otherwise. The panel asks
// before another file is written over. Gives the path with a 0 after it, or nothing.
uint64_t shell_pick_place(const uint8_t *document, size_t n, uint8_t *out, size_t cap) {
    @autoreleasepool {
        NSURL *file = [NSURL fileURLWithPath:[[NSString alloc] initWithBytes:document length:n encoding:NSUTF8StringEncoding]];
        NSSavePanel *panel = [NSSavePanel savePanel];
        panel.allowedContentTypes = @[UTTypePDF];
        panel.directoryURL = file.URLByDeletingLastPathComponent;
        panel.nameFieldStringValue = [file.URLByDeletingPathExtension.lastPathComponent stringByAppendingString:@" copy.pdf"];
        return [panel runModal] == NSModalResponseOK ? take([@[panel.URL.path] mutableCopy], out, cap) : 0;
    }
}

@interface Documents : NSObject <NSApplicationDelegate>
@end

@implementation Documents
// Until the toolkit opens the window this is the delegate of the application. The documents it was started with come before
// it has finished launching.
- (void)application:(NSApplication *)app openURLs:(NSArray<NSURL *> *)files { bring_documents(files); }
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    [NSApp stop:nil];
    // the loop looks whether it has to stop only after an event
    wake_window();
}
@end

// The documents that the application was started with, as `shell_take_documents` gives them.
uint64_t shell_first_documents(uint8_t *out, size_t cap) {
    @autoreleasepool {
        // the application does not keep its delegate
        static Documents *documents;
        documents = [Documents new];
        [NSApplication sharedApplication].delegate = documents;
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp run];
        return take(g_arrived, out, cap);
    }
}

// Files can be dropped on the window: it hands them to its delegate, which the toolkit has made.
static NSArray<NSURL *> *dropped(id<NSDraggingInfo> info) {
    return [info.draggingPasteboard readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES,
        NSPasteboardURLReadingContentsConformToTypesKey: @[UTTypePDF.identifier]}];
}
static void accept_drops(NSWindow *window) {
    if (!window.delegate) return;
    [window registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    class_addMethod(object_getClass(window.delegate), @selector(draggingEntered:), imp_implementationWithBlock(^NSDragOperation(id me, id<NSDraggingInfo> info) {
        return dropped(info).count > 0 ? NSDragOperationCopy : NSDragOperationNone;
    }), "Q@:@");
    class_addMethod(object_getClass(window.delegate), @selector(performDragOperation:), imp_implementationWithBlock(^BOOL(id me, id<NSDraggingInfo> info) {
        bring_documents(dropped(info));
        return YES;
    }), "B@:@");
}

// Takes the documents that come from now on. To be called before the window opens: from then on the delegate is that of the toolkit,
// which knows no documents, and AppKit refuses with an alert what comes while nobody takes it. Those that are dropped need the window,
// so this waits for the loop.
void shell_accept_documents(void) {
    class_addMethod(NSClassFromString(@"UiAppDelegate"), @selector(application:openURLs:),
        imp_implementationWithBlock(^(id me, NSApplication *app, NSArray<NSURL *> *files) { bring_documents(files); }), "v@:@@");
    dispatch_async(dispatch_get_main_queue(), ^{ for (NSWindow *w in NSApp.windows) accept_drops(w); });
}

void shell_open_document(const uint8_t *path, size_t n) {
    @autoreleasepool {
        NSString *name = [[NSString alloc] initWithBytes:path length:n encoding:NSUTF8StringEncoding];
        if (name) open_in_new_processes(@[[NSURL fileURLWithPath:name]]);
    }
}

NSInteger recent_since(void);
NSDictionary<NSString *, NSNumber *> *closed_documents(void);

@interface Found : NSObject
@property NSString *path;
// In seconds since 1970, or 0.
@property NSTimeInterval used, changed;
@end
@implementation Found
@end

// The last used first, and then the newest. Spotlight only knows of those that the Finder has opened, so we add when each was closed
// here. What was used before the reader has cleared the recent ones counts as never used.
static NSMutableArray<NSString *> *in_order(NSArray<Found *> *all) {
    NSDictionary<NSString *, NSNumber *> *closed = closed_documents();
    NSInteger since = recent_since();
    for (Found *one in all) {
        one.used = MAX(one.used, closed[one.path].doubleValue);
        if (one.used <= since) one.used = 0;
    }
    NSArray *sorted = [all sortedArrayWithOptions:NSSortStable usingComparator:^(Found *a, Found *b) {
        NSTimeInterval by = a.used != b.used ? b.used - a.used : b.changed - a.changed;
        return by > 0 ? NSOrderedDescending : by < 0 ? NSOrderedAscending : NSOrderedSame;
    }];
    return [[sorted valueForKey:@"path"] mutableCopy];
}

// The paths of all PDFs that Spotlight knows, each with a 0 after it, in that order. Gives their length in `out`; what does not
// fit is left out. It takes a moment, and may be called from any thread.
uint64_t shell_find_documents(uint8_t *out, size_t cap) {
    @autoreleasepool {
        NSMutableArray<Found *> *all = [NSMutableArray array];
        // for pictures and checks: another list than that of whoever works on this Mac, with `:` between the paths, each of which may
        // have `|` and when it was used after it
        NSString *check = NSProcessInfo.processInfo.environment[@"HYSSOP_CHECK_LIST"];
        if (check) {
            for (NSString *said in [check componentsSeparatedByString:@":"]) {
                NSArray<NSString *> *parts = [said componentsSeparatedByString:@"|"];
                Found *one = [Found new];
                one.path = parts[0];
                if (parts.count > 1) one.used = parts[1].doubleValue;
                [all addObject:one];
            }
            return take(in_order(all), out, cap);
        }
        // the dates come with the query, as to ask for them one by one takes long; paths never do
        NSArray *wanted = @[(id)kMDItemLastUsedDate, (id)kMDItemContentModificationDate];
        MDQueryRef query = MDQueryCreate(NULL, CFSTR("kMDItemContentType == 'com.adobe.pdf'"), (__bridge CFArrayRef)wanted, NULL);
        if (!query) return 0;
        CFIndex count = MDQueryExecute(query, kMDQuerySynchronous) ? MDQueryGetResultCount(query) : 0;
        for (CFIndex i = 0; i < count; i++) {
            Found *one = [Found new];
            one.path = CFBridgingRelease(MDItemCopyAttribute((MDItemRef)MDQueryGetResultAtIndex(query, i), kMDItemPath));
            if (!one.path.UTF8String) continue;
            one.used = ((__bridge NSDate *)MDQueryGetAttributeValueOfResultAtIndex(query, kMDItemLastUsedDate, i)).timeIntervalSince1970;
            one.changed = ((__bridge NSDate *)MDQueryGetAttributeValueOfResultAtIndex(query, kMDItemContentModificationDate, i)).timeIntervalSince1970;
            [all addObject:one];
        }
        CFRelease(query);
        return take(in_order(all), out, cap);
    }
}
