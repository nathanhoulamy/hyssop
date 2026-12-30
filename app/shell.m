// The little that Blood's ui package cannot do on macOS.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <CoreServices/CoreServices.h>
#include <copyfile.h>
#include <dirent.h>
#include <crt_externs.h>
#include <errno.h>
#include <libproc.h>
#include <mach-o/dyld.h>
#include <poll.h>
#include <sandbox.h>
#include <stdio.h>
#include <sys/clonefile.h>
#include <sys/mount.h>
#include <sys/stat.h>

// The loop waits long for an event while nothing happens: this ends the wait.
void wake_window(void);

// macOS keeps nearly all memory that a process has let go of for its next use, which for an engine was ten times what it needs. With this
// variable it takes it back at once. It is read when a process starts, so we start once more, which takes 6 ms. Info.plist has it for
// the application, and our engines get it from the window.
void shell_return_memory(void) {
    if (getenv("MallocSpaceEfficient")) return;
    setenv("MallocSpaceEfficient", "1", 1);
    char path[PATH_MAX];
    uint32_t size = sizeof path;
    if (_NSGetExecutablePath(path, &size) == 0) execv(path, *_NSGetArgv());
}

// Files that the window has open come along with a new process, such as the store of compiled programs that Metal keeps open
// for writing. The rules of the sandbox say nothing about what is open already.
static void close_files(void) {
    struct proc_fdinfo all[1024];
    int n = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, all, sizeof all) / (int)sizeof *all;
    for (int i = 0; i < n; i++) if (all[i].proc_fd > STDERR_FILENO && all[i].proc_fdtype == PROX_FDTYPE_VNODE) close(all[i].proc_fd);
}

// The engine process gives up what a parser of untrusted files never needs. Called once the document is open: from
// then on it reads the fonts of the system and nothing of the user's.
bool shell_confine(void) {
    close_files();
    char *err = NULL;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    NSString *rules = [NSString stringWithFormat:@"(version 1)(allow default)"
        "(deny file-write*)(deny network*)(deny process-exec)(deny process-fork)(deny mach-lookup)"
        "(deny file-read* (subpath \"/Users\") (subpath \"/Volumes\"))(allow file-read* (subpath \"%@/Library/Fonts\"))", NSHomeDirectory()];
    int r = sandbox_init(rules.UTF8String, 0, &err);
    if (err) sandbox_free_error(err);
#pragma clang diagnostic pop
    return r == 0;
}

bool shell_hears_within(int32_t ms) {
    struct pollfd in = {.fd = STDIN_FILENO, .events = POLLIN};
    return poll(&in, 1, ms) != 0;
}

// The letter that a key writes with Option in the keyboard layout of now, or 0 if it is not one.
uint32_t shell_letter_with_option(uint32_t key, bool shift) {
    NSEvent *e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil
        characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:(unsigned short)key];
    NSString *s = [e charactersByApplyingModifiers:NSEventModifierFlagOption | (shift ? NSEventModifierFlagShift : 0)];
    return s.length == 1 ? [s characterAtIndex:0] : 0;
}

// Copies a file with its permissions, dates and attributes; on APFS the two share their blocks. `as_new` leaves out the permissions
// and dates, so that the copy of a locked file is not locked. Gives the errno, or 0.
int32_t shell_copy_file(const char *from, const char *to, bool as_new) {
    return copyfile(from, to, NULL, as_new ? COPYFILE_DATA | COPYFILE_XATTR | COPYFILE_EXCL : COPYFILE_CLONE | COPYFILE_ACL) == 0 ? 0 : errno;
}

// Sets a document aside as it is now, for an engine that goes on reading it while others write the file anew, and for a copy with what is not
// saved: a clone, which takes no time and no room, or a real copy where the disk has none, as on a USB stick. Gives its path, or nothing.
// ponytail: that is for a file on a network, or a large one on another disk, as a copy would take long. The engine reads the file itself then.
// That has no more pages once others write into it, until the new version is whole, and what is not saved can go nowhere.
static const off_t MOST_COPIED = 50 << 20;
static bool copy_whole(const char *path, const char *to, const struct stat *before) {
    struct statfs disk;
    if (before->st_size > MOST_COPIED || statfs(path, &disk) != 0 || !(disk.f_flags & MNT_LOCAL)) return false;
    struct stat after;
    // it takes a while, in which others may write
    if (copyfile(path, to, NULL, COPYFILE_DATA | COPYFILE_XATTR | COPYFILE_EXCL) == 0 && stat(path, &after) == 0 && after.st_ino == before->st_ino && after.st_size == before->st_size
        && after.st_mtimespec.tv_sec == before->st_mtimespec.tv_sec && after.st_mtimespec.tv_nsec == before->st_mtimespec.tv_nsec) return true;
    unlink(to);
    return false;
}
// Its folder is only for the user and, other than the one for what is temporary, not emptied of what is some days old. The number is that
// of the process: what one has left that is gone, as after a crash, is deleted.
static const char ASIDE[] = "hyssop-open-";
static void forget_the_gone(const char *folder) {
    DIR *all = opendir(folder);
    if (!all) return;
    for (struct dirent *file; (file = readdir(all));) {
        if (strncmp(file->d_name, ASIDE, sizeof ASIDE - 1) != 0) continue;
        int process = atoi(file->d_name + sizeof ASIDE - 1);
        if (process > 0 && kill(process, 0) != 0 && errno == ESRCH) unlinkat(dirfd(all), file->d_name, 0);
    }
    closedir(all);
}
uint64_t shell_set_aside(const char *path, uint8_t *out, size_t cap) {
    static char folder[PATH_MAX];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        size_t n = confstr(_CS_DARWIN_USER_CACHE_DIR, folder, sizeof folder);
        if (n > sizeof folder) folder[0] = 0;
        if (folder[0]) forget_the_gone(folder);
    });
    struct stat now;
    if (!folder[0] || stat(path, &now) != 0) return 0;
    int length;
    @autoreleasepool { length = snprintf((char *)out, cap, "%s%s%d-%s.pdf", folder, ASIDE, getpid(), NSUUID.UUID.UUIDString.UTF8String); }
    if (length <= 0 || (size_t)length >= cap) return 0;
    // one that is only in iCloud has nothing to clone yet
    if ((now.st_flags & SF_DATALESS || clonefile(path, (char *)out, CLONE_NOOWNERCOPY) != 0) && !copy_whole(path, (char *)out, &now)) return 0;
    // the clone of a locked file is locked too, and could not be deleted
    chflags((char *)out, 0);
    return (uint64_t)length;
}

// Tells when the file of a document changes, or comes and goes. It goes by the path, so also when another file takes the place of the old one,
// or another folder that of its folder, and needs no open file. What is written is told once the file is closed, and on a network volume mostly not at all.
enum { QUIET_MS = 250 };
static NSMutableOrderedSet<NSNumber *> *g_stirred;
static void document_stirs(ConstFSEventStreamRef stream, void *tab, size_t n, void *paths, const FSEventStreamEventFlags *flags, const FSEventStreamEventId *ids) {
    static NSMutableDictionary<NSNumber *, NSNumber *> *turns;
    if (!turns) turns = [NSMutableDictionary dictionary];
    if (!g_stirred) g_stirred = [NSMutableOrderedSet orderedSet];
    NSNumber *key = @((uint64_t)tab), *turn = @(turns[key].unsignedLongLongValue + 1);
    turns[key] = turn;
    // who writes it in several steps is waited for
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, QUIET_MS * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (![turns[key] isEqual:turn]) return;
        [turns removeObjectForKey:key];
        [g_stirred addObject:key];
        wake_window();
    });
}
// Gives what ends it, or 0.
uint64_t shell_watch_document(uint64_t tab, const uint8_t *path, size_t n) {
    @autoreleasepool {
        NSString *file = [[NSString alloc] initWithBytes:path length:n encoding:NSUTF8StringEncoding];
        FSEventStreamRef stream = FSEventStreamCreate(NULL, document_stirs, &(FSEventStreamContext){.info = (void *)tab}, (__bridge CFArrayRef)@[file],
            kFSEventStreamEventIdSinceNow, 0.1, kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer);
        if (!stream) return 0;
        FSEventStreamSetDispatchQueue(stream, dispatch_get_main_queue());
        FSEventStreamStart(stream);
        return (uint64_t)stream;
    }
}
void shell_unwatch_document(uint64_t watch) {
    FSEventStreamRef stream = (FSEventStreamRef)watch;
    if (!stream) return;
    FSEventStreamStop(stream);
    FSEventStreamInvalidate(stream);
    FSEventStreamRelease(stream);
}
// The tab of a document whose file has stirred, once for each, or 0.
uint64_t shell_take_stirred_document(void) {
    NSNumber *tab = g_stirred.firstObject;
    if (tab) [g_stirred removeObjectAtIndex:0];
    return tab.unsignedLongLongValue;
}

bool shell_system_is_dark(void) {
    NSAppearanceName best = [NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]];
    return [best isEqualToString:NSAppearanceNameDarkAqua];
}

static NSView *drawn_view(void);
// Hides the three window buttons, unless the title bar is wanted, and keeps the window an ordinary titled one, so tiling window managers
// see it. The window of the settings has its own, as people expect them there.
static bool g_buttons;
static double g_buttons_lower;
static void set_buttons(NSWindow *w) {
    static NSPoint home[3], placed[3];
    // by its class, as it is resized before anything else can be said of it
    if ([w isKindOfClass:NSClassFromString(@"SettingsWindow")]) return;
    bool ours = w == drawn_view().window, hidden = !ours || !g_buttons;
    double lower = w.styleMask & NSWindowStyleMaskFullScreen ? 0 : g_buttons_lower;
    for (NSWindowButton b = NSWindowCloseButton; b <= NSWindowZoomButton; b++) {
        NSButton *v = [w standardWindowButton:b];
        if (v.hidden != hidden) v.hidden = hidden;
        if (hidden) continue;
        // macOS puts it back when it lays out the title bar
        if (!NSEqualPoints(v.frame.origin, placed[b])) home[b] = v.frame.origin;
        placed[b] = NSMakePoint(home[b].x + lower, home[b].y - lower);
        if (!NSEqualPoints(v.frame.origin, placed[b])) [v setFrameOrigin:placed[b]];
    }
}
void shell_hide_buttons(void) {
    // the second comes in each step while the window is resized, before that is seen
    for (NSNotificationName name in @[NSWindowDidUpdateNotification, NSWindowDidResizeNotification])
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) { set_buttons(n.object); }];
}
// Shows them or not, so many points lower than macOS has them, and as many further in.
void shell_show_buttons(bool on, double lower) {
    if (on == g_buttons && lower == g_buttons_lower) return;
    g_buttons = on;
    g_buttons_lower = lower;
    set_buttons(drawn_view().window);
}
// How high the title bar is, in points. In full screen it only comes with the menus, over what is there.
double shell_title_height(void) {
    NSWindow *w = drawn_view().window;
    return !w || (w.styleMask & NSWindowStyleMaskFullScreen) ? 0 : NSHeight(w.contentView.frame) - NSMaxY(w.contentLayoutRect);
}

static void replace_method(Class class, SEL name, id block) {
    method_setImplementation(class_getInstanceMethod(class, name), imp_implementationWithBlock(block));
}

// The pages count as a place to write in, as the toolkit gives them to the input methods. So macOS would look what it could fill in there,
// and keep a process of 13 MB for it. The one field for a password is for that of a file, which nothing here keeps.
void shell_need_no_autofill(void) { [NSUserDefaults.standardUserDefaults registerDefaults:@{@"NSAutoFillHeuristicsEnabled": @NO}]; }

// The menus have the name of the bundle, but the command `hyssop` is a link into it, and then the toolkit takes that of the file.
void shell_tell_name(void) { NSProcessInfo.processInfo.processName = @"Hyssop"; }

// What the toolkit draws the window into with Metal.
static NSView *drawn_view(void) {
    static __weak NSView *drawn;
    if (!drawn) for (NSWindow *w in NSApp.windows) for (NSView *v in w.contentView.subviews) if ([v isMemberOfClass:NSClassFromString(@"UiMetalView")]) drawn = v;
    return drawn;
}
// Nothing shows through the pages, and the system need not mix them with what lies under them. To be called once the window is there.
void shell_hide_ground(void) { drawn_view().layer.opaque = YES; }
// Lets go of the pictures of the window that are not on the screen, two of 21 MB each on a whole screen. The layer drops them with its size,
// and makes new ones when the next frame asks for them, which takes 1 ms. The window server has them too, and only looks at a layer that
// has changed: without that they stayed for up to half a minute, until something else changed it. Nothing is seen of where the only
// layer lies in depth.
void shell_drop_pictures(void) {
    CAMetalLayer *layer = (CAMetalLayer *)drawn_view().layer;
    CGSize size = layer.drawableSize;
    layer.drawableSize = CGSizeMake(size.width, size.height + 1);
    layer.drawableSize = size;
    layer.zPosition = layer.zPosition == 0 ? 0.001 : 0;
}

// The strip and the top of the pages lie in the title bar, where the system now and then takes a press for the start of moving the
// window, also one on a tab. So all of them come to us, and we give back those that are for nothing there. The window can be moved
// by others as before.
static NSEvent *g_press;
@interface NSView (Toolkit)
- (void)pushNonPanelMouseDown:(NSEvent *)e button:(uint32_t)button;
@end
void shell_take_title_bar(void) {
    Class view = NSClassFromString(@"UiMetalView");
    class_addMethod(view, @selector(mouseDownCanMoveWindow), imp_implementationWithBlock(^BOOL(id v) { return NO; }), "B@:");
    // the toolkit's own `mouseDown:` hands each press on to the frame of the window as well, which moves it
    replace_method(view, @selector(mouseDown:), ^(NSView *v, NSEvent *e) {
        g_press = e;
        [v pushNonPanelMouseDown:e button:0];
    });
}
// Whether the left button last went down in the title bar, or in as much of the pages when they begin so many points lower.
bool shell_pressed_title_bar(double lower) { return g_press && g_press.locationInWindow.y + lower >= NSMaxY(g_press.window.contentLayoutRect); }
// Lets this press move the window, or with the second click do what the system is set to do then.
void shell_move_window(void) {
    NSWindow *w = g_press.window;
    if (g_press.clickCount != 2) return [w performWindowDragWithEvent:g_press];
    NSString *wish = [NSUserDefaults.standardUserDefaults stringForKey:@"AppleActionOnDoubleClick"];
    if ((w.styleMask & NSWindowStyleMaskFullScreen) || [wish isEqualToString:@"None"]) return;
    if ([wish isEqualToString:@"Minimize"]) [w miniaturize:nil];
    else [w zoom:nil];
}

// Whether Command is down at this moment. The toolkit tells when it goes down or up, but not while a menu or Mission Control has the keys.
bool shell_command_is_down(void) { return (NSEvent.modifierFlags & NSEventModifierFlagCommand) != 0; }

// For a talk. The system shows the pointer again as soon as it moves.
void shell_hide_pointer(void) { if (NSApp.active) [NSCursor setHiddenUntilMouseMoves:YES]; }
// The screen neither dims nor locks while this is on. The system ends it by itself with the process.
void shell_keep_awake(bool on) {
    static id<NSObject> activity;
    if (on == (activity != nil)) return;
    if (!on) [NSProcessInfo.processInfo endActivity:activity];
    activity = on ? [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiated | NSActivityIdleDisplaySleepDisabled reason:@"Slides are shown"] : nil;
}

// Whether the reader has chosen in the settings of the system that little moves.
bool shell_reduces_motion(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }

// How much two fingers on the trackpad have spread since the last call: 0.1 is a tenth larger. Blood has no event for it.
static double g_spread;
void shell_watch_pinch(void) {
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskMagnify handler:^NSEvent *(NSEvent *e) {
        g_spread += e.magnification;
        return e;
    }];
}
double shell_take_pinch(void) {
    double by = g_spread;
    g_spread = 0;
    return by;
}

// This one comes when macOS turns light or dark.
@interface Appearance : NSObject
@end
@implementation Appearance
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context { wake_window(); }
@end
void shell_watch_appearance(void) {
    static Appearance *watcher;
    watcher = [Appearance new];
    [NSApp addObserver:watcher forKeyPath:@"effectiveAppearance" options:0 context:NULL];
}

// Tells when the file of the keys, a theme or a folder on the way to them is written, comes or goes. What is not there is told by
// the folder where it would be, and a link counts as what it leads to.
static bool g_files_changed;
static void watch_files(NSString *folder) {
    static NSMutableArray<dispatch_source_t> *sources;
    static bool waiting;
    for (dispatch_source_t source in sources) dispatch_source_cancel(source);
    sources = [NSMutableArray array];
    NSString *themes = [folder stringByAppendingPathComponent:@"themes"];
    NSMutableOrderedSet<NSString *> *paths = [NSMutableOrderedSet orderedSetWithObjects:folder, themes, [folder stringByAppendingPathComponent:@"keys"], nil];
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:themes error:nil]) if (paths.count < 200) [paths addObject:[themes stringByAppendingPathComponent:name]];
    for (NSString *path in paths) {
        int fd = -1;
        for (NSString *there = path; (fd = open(there.fileSystemRepresentation, O_EVTONLY | O_CLOEXEC)) < 0 && there.length > 1;) there = there.stringByDeletingLastPathComponent;
        if (fd < 0) continue;
        dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, (uintptr_t)fd, DISPATCH_VNODE_WRITE | DISPATCH_VNODE_DELETE | DISPATCH_VNODE_RENAME, dispatch_get_main_queue());
        dispatch_source_set_event_handler(source, ^{
            if (waiting) return;
            waiting = true;
            // an editor writes in several steps
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                waiting = false;
                watch_files(folder);
                g_files_changed = true;
                wake_window();
            });
        });
        dispatch_source_set_cancel_handler(source, ^{ close(fd); });
        dispatch_resume(source);
        [sources addObject:source];
    }
}
void shell_watch_files(const uint8_t *folder, size_t n) {
    @autoreleasepool { watch_files([[NSString alloc] initWithBytes:folder length:n encoding:NSUTF8StringEncoding]); }
}
// True once after something has changed.
bool shell_take_files_changed(void) {
    bool changed = g_files_changed;
    g_files_changed = false;
    return changed;
}

// Measuring only: when each frame really reached the screen, from Metal.
#define SHOWN_CAP 65536
static double g_shown[SHOWN_CAP];
static _Atomic uint32_t g_shown_n;
void shell_watch_frames(void) {
    Method m = class_getInstanceMethod(CAMetalLayer.class, @selector(nextDrawable));
    id (*orig)(id, SEL) = (id (*)(id, SEL))method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^id(id self) {
        id<CAMetalDrawable> d = orig(self, @selector(nextDrawable));
        [d addPresentedHandler:^(id<MTLDrawable> p) {
            uint32_t i = g_shown_n++;
            if (i < SHOWN_CAP) g_shown[i] = p.presentedTime;
        }];
        return d;
    }));
}
// Whether any of the window can be seen: macOS shows no frames of one that is covered or in another space.
bool shell_visible(void) {
    for (NSWindow *w in NSApp.windows) if (w.occlusionState & NSWindowOcclusionStateVisible) return true;
    return false;
}
// Forgets the frames so far.
void shell_frames_reset(void) { g_shown_n = 0; }
// How many frames there are, and in `out` the seconds between them. A frame that was never shown has the time 0 and counts as -1.
uint64_t shell_frames(double *out, size_t cap) {
    uint32_t n = MIN(g_shown_n, SHOWN_CAP);
    uint64_t k = 0;
    double last = 0;
    for (uint32_t i = 0; i < n && k < cap; i++) {
        double t = g_shown[i];
        if (t == 0) { out[k++] = -1; continue; }
        if (last > 0) out[k++] = t - last;
        last = t;
    }
    return k;
}
// Testing only: a picture of our own to draw a frame into. While the screen is dark, locked or covered the system gives none of its
// own back, and each frame would wait for one up to a second.
@interface Unseen : NSObject
@property id<MTLTexture> texture;
@property (weak) CAMetalLayer *layer;
@end
@implementation Unseen
// the toolkit does so by itself while the window gets another size
- (void)present {}
@end
// Testing only: tells of 60 frames in a second as the screen does, also while that is dark.
@interface Beat : NSObject
@property (weak) id target;
@property SEL action;
@property BOOL paused;
@property CFTimeInterval targetTimestamp;
@property CAFrameRateRange preferredFrameRateRange;
@property NSTimer *timer;
@end
// Its timer runs only while it is not paused, as the real one: otherwise nothing would ever be at rest.
@implementation Beat {
    NSRunLoop *_loop;
    NSRunLoopMode _mode;
}
@synthesize paused = _paused;
- (void)setPaused:(BOOL)paused {
    _paused = paused;
    [self keepTime];
}
- (void)addToRunLoop:(NSRunLoop *)loop forMode:(NSRunLoopMode)mode {
    _loop = loop;
    _mode = mode;
    [self keepTime];
}
- (void)keepTime {
    if (_loop && !_paused && self.timer) return;
    [self invalidate];
    if (!_loop || _paused) return;
    __weak Beat *me = self;
    self.timer = [NSTimer timerWithTimeInterval:1.0 / 60 repeats:YES block:^(NSTimer *t) {
        Beat *beat = me;
        if (!beat) return;
        beat.targetTimestamp = CACurrentMediaTime() + 1.0 / 60;
        id target = beat.target;
        if (target) ((void (*)(id, SEL, id))objc_msgSend)(target, beat.action, beat);
    }];
    [_loop addTimer:self.timer forMode:_mode];
}
- (void)invalidate {
    [self.timer invalidate];
    self.timer = nil;
}
@end
// Testing only: writes each frame to the file of `HYSSOP_CHECK_FILM`: its time in seconds as a double, its width and height as 32 bits
// each, and its pixels as BGRA. A frame that is drawn into the same picture later cannot change it.
static void film(id<MTLCommandBuffer> commands, id<MTLTexture> picture) {
    static FILE *file;
    static dispatch_queue_t writer;
    if (!file) {
        file = fopen(NSProcessInfo.processInfo.environment[@"HYSSOP_CHECK_FILM"].fileSystemRepresentation, "wb");
        writer = dispatch_queue_create("film", DISPATCH_QUEUE_SERIAL);
        atexit_b(^{ dispatch_sync(writer, ^{ fclose(file); }); });
    }
    uint32_t width = (uint32_t)picture.width, height = (uint32_t)picture.height;
    double time = CACurrentMediaTime();
    id<MTLBuffer> pixels = [picture.device newBufferWithLength:4ul * width * height options:MTLResourceStorageModeShared];
    id<MTLBlitCommandEncoder> copy = [commands blitCommandEncoder];
    [copy copyFromTexture:picture sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(width, height, 1)
        toBuffer:pixels destinationOffset:0 destinationBytesPerRow:4ul * width destinationBytesPerImage:pixels.length];
    [copy endEncoding];
    [commands addCompletedHandler:^(id<MTLCommandBuffer> done) {
        dispatch_async(writer, ^{
            fwrite(&time, sizeof time, 1, file);
            fwrite(&width, sizeof width, 1, file);
            fwrite(&height, sizeof height, 1, file);
            fwrite(pixels.contents, 1, pixels.length, file);
        });
    }];
}
static id next_unseen(CAMetalLayer *layer) {
    static char key;
    Unseen *last = objc_getAssociatedObject(layer, &key);
    NSUInteger width = (NSUInteger)layer.drawableSize.width, height = (NSUInteger)layer.drawableSize.height;
    if (last && last.texture.width == width && last.texture.height == height && last.texture.pixelFormat == layer.pixelFormat) return last;
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:layer.pixelFormat width:width height:height mipmapped:NO];
    d.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    d.storageMode = MTLStorageModePrivate;
    Unseen *now = [Unseen new];
    now.texture = [layer.device newTextureWithDescriptor:d];
    now.layer = layer;
    objc_setAssociatedObject(layer, &key, now, OBJC_ASSOCIATION_RETAIN);
    return now.texture ? now : nil;
}

// Testing only: the window has the size of the screen, or of `HYSSOP_CHECK_SIZE`, such as {1000,800}. It opens behind the picture of
// the desktop, and takes neither the keys nor the pointer from whoever is working on this Mac. To be called before it opens.
enum { OUR_MOUSE = 7777 };
static NSEventModifierFlags g_held;
static bool g_still;
static NSArray<NSURL *> *files_to_check(void) {
    NSMutableArray<NSURL *> *files = [NSMutableArray array];
    for (NSString *path in [NSProcessInfo.processInfo.environment[@"HYSSOP_CHECK_FILES"] componentsSeparatedByString:@":"]) [files addObject:[NSURL fileURLWithPath:path]];
    return files;
}
// Files that are pulled over the window, on a pasteboard of their own.
@interface Drop : NSObject
@property NSPasteboard *draggingPasteboard;
@end
@implementation Drop
@end
// What an event of the wheel in our own window says beside what one of Core Graphics can: that has whole points only, and no
// window. Its number in here is in its field for whoever made it.
enum { MOST_WHEELS = 65536 };
static struct { double dx, dy; } g_wheels[MOST_WHEELS];
static NSPoint g_pointer;
static _Atomic int64_t g_wheels_coming;
static int64_t our_wheel(NSEvent *e) {
    int64_t i = e.type == NSEventTypeScrollWheel && e.CGEvent ? CGEventGetIntegerValueField(e.CGEvent, kCGEventSourceUserData) - OUR_MOUSE : -1;
    return i < MOST_WHEELS ? i : -1;
}
static void know_our_wheels(void) {
    NSWindow *(*window)(id, SEL) = (NSWindow *(*)(id, SEL))class_getMethodImplementation(NSEvent.class, @selector(window));
    replace_method(NSEvent.class, @selector(window), ^NSWindow *(NSEvent *e) { return our_wheel(e) >= 0 ? NSApp.windows.firstObject : window(e, @selector(window)); });
    NSPoint (*place)(id, SEL) = (NSPoint (*)(id, SEL))class_getMethodImplementation(NSEvent.class, @selector(locationInWindow));
    replace_method(NSEvent.class, @selector(locationInWindow), ^NSPoint(NSEvent *e) { return our_wheel(e) >= 0 ? g_pointer : place(e, @selector(locationInWindow)); });
    replace_method(NSEvent.class, @selector(scrollingDeltaX), ^CGFloat(NSEvent *e) { int64_t i = our_wheel(e); return i >= 0 ? g_wheels[i].dx : 0; });
    replace_method(NSEvent.class, @selector(scrollingDeltaY), ^CGFloat(NSEvent *e) { int64_t i = our_wheel(e); return i >= 0 ? g_wheels[i].dy : 0; });
}
void shell_stay_unseen(void) {
    know_our_wheels();
    replace_method(CAMetalLayer.class, @selector(nextDrawable), ^id(CAMetalLayer *layer) { return next_unseen(layer); });
    replace_method([[MTLCreateSystemDefaultDevice() newCommandQueue] commandBuffer].class, @selector(presentDrawable:), ^(id commands, Unseen *picture) { if (getenv("HYSSOP_CHECK_FILM")) film(commands, picture.texture); });
    replace_method(NSWindow.class, @selector(displayLinkWithTarget:selector:), ^id(NSWindow *w, id target, SEL action) {
        Beat *beat = [Beat new];
        beat.target = target;
        beat.action = action;
        return beat;
    });
    // the system brings an ordinary application to the front when it starts, whatever its windows are: this one never becomes ordinary
    BOOL (*become)(id, SEL, NSApplicationActivationPolicy) = (BOOL (*)(id, SEL, NSApplicationActivationPolicy))class_getMethodImplementation(NSApplication.class, @selector(setActivationPolicy:));
    replace_method(NSApplication.class, @selector(setActivationPolicy:), ^BOOL(id app, NSApplicationActivationPolicy policy) {
        return become(app, @selector(setActivationPolicy:), NSApplicationActivationPolicyProhibited);
    });
    // in a bundle it is one already, and the toolkit then does not ask for it
    [NSApplication.sharedApplication setActivationPolicy:NSApplicationActivationPolicyProhibited];
    replace_method(NSApplication.class, @selector(activate), ^(id app) {});
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        fprintf(stderr, "a check has taken the keys from whoever works on this Mac: it stops\n");
        exit(3);
    }];
    replace_method(NSApplication.class, @selector(activateIgnoringOtherApps:), ^(id app, BOOL ignoring) {});
    replace_method(NSWindow.class, @selector(makeKeyAndOrderFront:), ^(NSWindow *w, id sender) {
        w.level = CGWindowLevelForKey(kCGDesktopWindowLevelKey) - 1;
        w.collectionBehavior = NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorIgnoresCycle;
        w.ignoresMouseEvents = YES;
        NSSize size = NSSizeFromString(NSProcessInfo.processInfo.environment[@"HYSSOP_CHECK_SIZE"] ?: @"");
        [w setFrame:size.width > 0 ? (NSRect){NSScreen.mainScreen.frame.origin, size} : NSScreen.mainScreen.frame display:NO];
        [w orderFrontRegardless];
    });
    // a question without a window to come over would be seen
    replace_method(NSAlert.class, @selector(runModal), ^NSModalResponse(NSAlert *alert) {
        fprintf(stderr, "a check would show a dialog, \"%s\": it stops\n", alert.messageText.UTF8String);
        exit(3);
    });
    // one over the window is told of, with its text and its buttons
    SEL over = @selector(beginSheetModalForWindow:completionHandler:);
    void (*ask)(id, SEL, NSWindow *, id) = (void (*)(id, SEL, NSWindow *, id))class_getMethodImplementation(NSAlert.class, over);
    replace_method(NSAlert.class, over, ^(NSAlert *alert, NSWindow *window, id then) {
        fprintf(stderr, "asks: %s | %s | %s\n", alert.messageText.UTF8String, alert.informativeText.UTF8String, [[alert.buttons valueForKey:@"title"] componentsJoinedByString:@", "].UTF8String);
        ask(alert, over, window, then);
    });
    // nor does a page open, or the application once more after an update, whose old version goes to no Trash
    replace_method(NSWorkspace.class, @selector(openURL:), ^BOOL(id workspace, NSURL *address) { fprintf(stderr, "opens: %s\n", address.absoluteString.UTF8String); return YES; });
    replace_method(NSWorkspace.class, @selector(openApplicationAtURL:configuration:completionHandler:), ^(id workspace, NSURL *application, id how, void (^then)(NSRunningApplication *, NSError *)) {
        fprintf(stderr, "starts: %s\n", application.path.UTF8String);
        then(nil, nil);
    });
    replace_method(NSFileManager.class, @selector(trashItemAtURL:resultingItemURL:error:), ^BOOL(NSFileManager *files, NSURL *item, NSURL **now, NSError **error) {
        fprintf(stderr, "to the Trash: %s\n", item.lastPathComponent.UTF8String);
        return [files removeItemAtURL:item error:error];
    });
    // the file picker would be seen: it gives the files of `HYSSOP_CHECK_FILES`, such as one.pdf:two.pdf, at once, and so does `f` of `shell_point`
    replace_method(NSOpenPanel.class, @selector(runModal), ^NSModalResponse(NSOpenPanel *panel) { return NSModalResponseOK; });
    replace_method(NSOpenPanel.class, @selector(URLs), ^NSArray<NSURL *> *(NSOpenPanel *panel) { return files_to_check(); });
    // the one for a place takes the first of them, and that for printing saves what `HYSSOP_CHECK_PRINT` says, such as 2-3:/a/b.pdf
    replace_method(NSSavePanel.class, @selector(runModal), ^NSModalResponse(NSSavePanel *panel) { return NSModalResponseOK; });
    replace_method(NSSavePanel.class, @selector(URL), ^NSURL *(NSSavePanel *panel) {
        NSLog(@"offered: %@", panel.nameFieldStringValue);
        return files_to_check().firstObject;
    });
    replace_method(NSPrintPanel.class, @selector(beginSheetUsingPrintInfo:onWindow:completionHandler:), ^(NSPrintPanel *panel, NSPrintInfo *info, NSWindow *window, void (^then)(NSPrintPanelResult)) {
        NSArray<NSString *> *wish = [NSProcessInfo.processInfo.environment[@"HYSSOP_CHECK_PRINT"] componentsSeparatedByString:@":"];
        NSArray<NSString *> *range = [wish.firstObject componentsSeparatedByString:@"-"];
        if (range.count != 2) return then(NSPrintPanelResultCancelled);
        [info.dictionary addEntriesFromDictionary:@{NSPrintAllPages: @NO, NSPrintFirstPage: @(range[0].integerValue), NSPrintLastPage: @(range[1].integerValue), NSPrintJobSavingURL: [NSURL fileURLWithPath:wish[1]]}];
        info.jobDisposition = NSPrintSaveJob;
        then(NSPrintPanelResultPrinted);
    });
    // nor does the Finder come: it is only told of
    replace_method(NSWorkspace.class, @selector(activateFileViewerSelectingURLs:), ^(id workspace, NSArray<NSURL *> *files) { NSLog(@"the Finder shows %@", files.firstObject.lastPathComponent); });
    // nor does the window go anywhere
    replace_method(NSWindow.class, @selector(performWindowDragWithEvent:), ^(NSWindow *w, NSEvent *e) { NSLog(@"the window moves"); });
    replace_method(NSWindow.class, @selector(zoom:), ^(NSWindow *w, id sender) { NSLog(@"the window zooms"); });
    replace_method(NSWindow.class, @selector(miniaturize:), ^(NSWindow *w, id sender) { NSLog(@"the window goes to the Dock"); });
    // another process would show its window: it is only told of
    replace_method(object_getClass(NSTask.class), @selector(launchedTaskWithExecutableURL:arguments:error:terminationHandler:),
        ^NSTask *(id class, NSURL *program, NSArray<NSString *> *arguments, NSError **error, id then) { NSLog(@"another window: %@", [arguments componentsJoinedByString:@" "].lastPathComponent); return [NSTask new]; });
    // the system gives keys only to an application that is in front
    void (*send)(id, SEL, NSEvent *) = (void (*)(id, SEL, NSEvent *))class_getMethodImplementation(NSApplication.class, @selector(sendEvent:));
    replace_method(NSApplication.class, @selector(sendEvent:), ^(id app, NSEvent *e) {
        if (e.type == NSEventTypeKeyDown && e.window) {
            bool cmd = (e.modifierFlags & NSEventModifierFlagCommand) != 0;
            if (!cmd || (![e.window performKeyEquivalent:e] && ![NSApp.mainMenu performKeyEquivalent:e])) [e.window sendEvent:e];
        } else send(app, @selector(sendEvent:), e);
    });
    replace_method(object_getClass(NSEvent.class), @selector(modifierFlags), ^NSEventModifierFlags(id class) { return g_held; });
    replace_method(NSWorkspace.class, @selector(accessibilityDisplayShouldReduceMotion), ^BOOL(id workspace) { return g_still; });
    // an event that is made up cannot say which button it was
    replace_method(NSEvent.class, @selector(buttonNumber), ^NSInteger(NSEvent *e) { return e.type == NSEventTypeOtherMouseDown || e.type == NSEventTypeOtherMouseUp ? 2 : 0; });
    // and the pointer of whoever is working goes over the window all the same
    SEL next = @selector(nextEventMatchingMask:untilDate:inMode:dequeue:);
    NSEvent *(*take)(id, SEL, NSEventMask, NSDate *, NSRunLoopMode, BOOL) = (NSEvent *(*)(id, SEL, NSEventMask, NSDate *, NSRunLoopMode, BOOL))class_getMethodImplementation(NSApplication.class, next);
    replace_method(NSApplication.class, next, ^NSEvent *(id app, NSEventMask mask, NSDate *until, NSRunLoopMode mode, BOOL dequeue) {
        NSEventMask mouse = NSEventMaskLeftMouseDown | NSEventMaskLeftMouseUp | NSEventMaskRightMouseDown | NSEventMaskRightMouseUp
            | NSEventMaskOtherMouseDown | NSEventMaskOtherMouseUp | NSEventMaskMouseMoved | NSEventMaskLeftMouseDragged | NSEventMaskRightMouseDragged | NSEventMaskMouseEntered | NSEventMaskMouseExited;
        NSEvent *e;
        do e = take(app, next, mask, until, mode, dequeue);
        while (e && dequeue && (NSEventMaskFromType(e.type) & mouse) && e.eventNumber != OUR_MOUSE);
        if (dequeue && our_wheel(e) >= 0) g_wheels_coming--;
        return e;
    });
}
// Testing only: a picture of the window that the toolkit has written lacks the views of the system that lie over it.
void shell_complete_picture(const uint8_t *path, size_t n) {
    @autoreleasepool {
        NSString *file = [[NSString alloc] initWithBytes:path length:n encoding:NSUTF8StringEncoding];
        NSBitmapImageRep *from = [NSBitmapImageRep imageRepWithContentsOfFile:file];
        NSView *content = NSApp.windows.firstObject.contentView;
        if (!from) return;
        // one that can be drawn into, which not every file gives
        NSBitmapImageRep *picture = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:from.pixelsWide pixelsHigh:from.pixelsHigh bitsPerSample:8
            samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:picture];
        [from drawInRect:NSMakeRect(0, 0, picture.pixelsWide, picture.pixelsHigh)];
        NSView *question = NSApp.windows.firstObject.attachedSheet.contentView;
        for (NSView *v in question ? [content.subviews arrayByAddingObject:question] : content.subviews) {
            if (v != question && ![v isKindOfClass:NSScrollView.class] && ![v isKindOfClass:NSTextField.class]) continue;
            NSBitmapImageRep *part = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
            [v cacheDisplayInRect:v.bounds toBitmapImageRep:part];
            double scale = picture.pixelsWide / NSWidth(content.bounds);
            NSRect r = v.frame;
            if (content.isFlipped) r.origin.y = NSHeight(content.bounds) - NSMaxY(r);
            if (v == question) r.origin = NSMakePoint(NSMidX(content.bounds) - NSWidth(r) / 2, NSMidY(content.bounds) - NSHeight(r) / 2);
            r = NSMakeRect(r.origin.x * scale, r.origin.y * scale, r.size.width * scale, r.size.height * scale);
            if (v == question) [v.effectiveAppearance performAsCurrentDrawingAppearance:^{
                [NSColor.windowBackgroundColor setFill];
                NSRectFill(r);
            }];
            [part drawInRect:r fromRect:NSZeroRect
                operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:NO hints:nil];
        }
        // nor has it the buttons, which look here as in a window that has the keys
        NSView *bar = [content.window standardWindowButton:NSWindowCloseButton].superview;
        if (g_buttons) {
            replace_method(NSWindow.class, NSSelectorFromString(@"_hasActiveAppearance"), ^BOOL(id w) { return YES; });
            for (NSView *v in bar.subviews) v.needsDisplay = YES;
            NSBitmapImageRep *part = [bar bitmapImageRepForCachingDisplayInRect:bar.bounds];
            [bar cacheDisplayInRect:bar.bounds toBitmapImageRep:part];
            double scale = picture.pixelsWide / NSWidth(content.bounds);
            NSRect r = [bar convertRect:bar.bounds toView:nil];
            [part drawInRect:NSMakeRect(r.origin.x * scale, r.origin.y * scale, r.size.width * scale, r.size.height * scale) fromRect:NSZeroRect
                operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:NO hints:nil];
        }
        [NSGraphicsContext.currentContext flushGraphics];
        [[picture representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file atomically:YES];
    }
}
// The place of a letter on the keyboard that is chosen, as the toolkit asks that one which letter a key with Cmd means.
static unsigned short place_of(unichar key) {
    unichar plain = key == '{' ? '[' : key == '}' ? ']' : (unichar)tolower(key);
    for (unsigned short place = 0; place < 128; place++) {
        NSEvent *e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil
            characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:place];
        if ([[e charactersByApplyingModifiers:0] isEqualToString:[NSString stringWithCharacters:&plain length:1]]) return place;
    }
    return 0;
}
// Testing only: presses a key in our own window, or in the question over it, by the way that a real one comes. 27 is Escape, 4 and 21
// are Control with d and u, 9 is Control with i and U+21E5 is Tab, 17 is Cmd-Q and 31 is Cmd-/. From U+E000 on they are all keys with Cmd, capitals with Shift too, but
// U+E009 is Ctrl-Tab, and the arrows up and down are Cmd with + and -. Those with Cmd go to the menu first, as the system does it.
// U+E100 prints all menus, and those after it choose an item by the number that it has there. From U+E200 on they are only waited for,
// in `Bench.type_next`.
void shell_check_menus(uint32_t number);
void shell_press(uint32_t ch) {
    if (ch >= 0xE100 && ch < 0xE200) return shell_check_menus(ch - 0xE100);
    NSWindow *w = NSApp.windows.firstObject;
    for (NSWindow *one in NSApp.windows) if (one.attachedSheet) w = one.attachedSheet;
    if (ch == 17 || ch == 31) ch = 0xE000 + (ch == 17 ? 'q' : '/');
    if (ch == 0x2191 || ch == 0x2193) ch = 0xE000 + (ch == 0x2193 ? '-' : place_of('+') ? '+' : '=');
    if (ch >= 0xE000 && ch < 0xE080) {
        unichar key = (unichar)(ch - 0xE000);
        bool shift = (key >= 'A' && key <= 'Z') || key == '{' || key == '}', tab = key == '\t';
        NSString *text = [NSString stringWithCharacters:&key length:1];
        NSEvent *e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
            modifierFlags:(tab ? NSEventModifierFlagControl : NSEventModifierFlagCommand) | (shift ? NSEventModifierFlagShift : 0)
            timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil characters:text charactersIgnoringModifiers:text
            isARepeat:NO keyCode:place_of(key)];
        // the toolkit asks the menus itself, but not for a question
        if (!w.sheet || (![w performKeyEquivalent:e] && ![NSApp.mainMenu performKeyEquivalent:e])) [NSApp postEvent:e atStart:NO];
        return;
    }
    bool ctrl = ch < 32 && ch != 27 && ch != 13;
    unichar c = ch == 0x21e5 ? '\t' : (unichar)ch, plain = ctrl ? (unichar)(ch + 96) : c;
    NSEventModifierFlags f = ctrl ? NSEventModifierFlagControl : (ch >= 'A' && ch <= 'Z') || (ch < 128 && strchr("{}+()$:?*#", (int)ch)) ? NSEventModifierFlagShift : 0;
    for (int up = 0; up < 2; up++) {
        NSEvent *e = [NSEvent keyEventWithType:up ? NSEventTypeKeyUp : NSEventTypeKeyDown location:NSZeroPoint modifierFlags:f
            timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil
            characters:[NSString stringWithCharacters:&c length:1] charactersIgnoringModifiers:[NSString stringWithCharacters:&plain length:1]
            isARepeat:NO keyCode:ch == 27 ? 53 : ch == 0x21e5 ? 48 : ch == 13 ? 36 : ch == 127 ? 51 : ch == 4 ? 2 : ch == 6 ? 3 : ch == 2 ? 11 : ch == 0xf72c ? 116 : ch == 0xf72d ? 121 : ch == 0xf700 ? 126 : ch == 0xf701 ? 125 : ch == 10 ? 38 : ch == 11 ? 40 : ch == 14 ? 45 : ch == 16 ? 35 : ch == 21 ? 32 : ch == 22 ? 9 : ch == 15 ? 31 : ch == 9 ? 34 : ch == 7 ? 5 : ch == 0xf704 ? 122 : ch == 0xf70b ? 100 : 0];
        if (!w.sheet) [NSApp postEvent:e atStart:NO];
        else if (!up && ch != 13) [w performKeyEquivalent:e];
        // Enter is for the first button, but only of a window that has the keys
        else if (!up) [w.defaultButtonCell performClick:nil];
    }
}
// Testing only: an event of the wheel or the trackpad in our own window where the mouse last was, `after_ns` from now whatever the
// window does then, and in the order of the calls. The deltas are those of AppKit, points if `precise` and else lines, and the
// phases those of Core Graphics.
void shell_wheel(uint64_t after_ns, double dx, double dy, uint32_t phase, uint32_t momentum, bool precise, bool cmd) {
    static dispatch_queue_t fingers;
    static int64_t count;
    static _Atomic int touches;
    if (!fingers) fingers = dispatch_queue_create("fingers", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INTERACTIVE, 0));
    if (count == MOST_WHEELS) return;
    int64_t i = count++;
    g_wheels_coming++;
    g_wheels[i].dx = dx;
    g_wheels[i].dy = dy;
    uint64_t due = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) + after_ns;
    // fingers that touch again end what fades, as on a trackpad
    if (phase == kCGScrollPhaseBegan || phase == kCGScrollPhaseMayBegin) touches++;
    int touch = touches;
    dispatch_async(fingers, ^{
        uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
        bool over = momentum && touch != touches;
        if (over && momentum != kCGMomentumScrollPhaseEnd) {
            g_wheels_coming--;
            return;
        }
        if (due > now && !over) nanosleep(&(struct timespec){.tv_sec = (due - now) / NSEC_PER_SEC, .tv_nsec = (due - now) % NSEC_PER_SEC}, NULL);
        CGEventRef e = CGEventCreateScrollWheelEvent2(NULL, precise ? kCGScrollEventUnitPixel : kCGScrollEventUnitLine, 2, (int32_t)dy, (int32_t)dx, 0);
        CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, phase);
        CGEventSetIntegerValueField(e, kCGScrollWheelEventMomentumPhase, momentum);
        CGEventSetIntegerValueField(e, kCGEventSourceUserData, OUR_MOUSE + i);
        CGEventSetFlags(e, cmd ? kCGEventFlagMaskCommand : 0);
        [NSApp postEvent:[NSEvent eventWithCGEvent:e] atStart:NO];
        CFRelease(e);
    });
}
// Testing only: the mouse in our own window, in points from its top left: 'd'own, 'm'ove with the button down, 'u'p, 'h'over,
// 'r'ight click, 'c'lick with the middle button, 'f'iles are dropped, and two fingers that s'p'read or 'n'arrow by a tenth. 'C' holds
// Command if `x` is 1 and lets it go if it is 0, 'S' lets it go while something else has the keys, and 'l'eaves the window. 'R' is the
// setting of the system to reduce motion.
static void post_mouse(NSWindow *w, NSEventType t, NSPoint at) {
    // a second press at the same place is that of a double click
    static NSPoint before = {-1, -1};
    bool again = t == NSEventTypeLeftMouseDown && NSEqualPoints(before, at);
    if (t == NSEventTypeLeftMouseDown) before = at;
    [NSApp postEvent:[NSEvent mouseEventWithType:t location:at modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
        windowNumber:w.windowNumber context:nil eventNumber:OUR_MOUSE clickCount:again ? 2 : 1 pressure:1] atStart:NO];
}
void shell_point(uint32_t what, double x, double y) {
    NSWindow *w = NSApp.windows.firstObject;
    NSPoint at = NSMakePoint(x, w.contentView.frame.size.height - y);
    if (what == 'h') g_pointer = at;
    if (what == 'd') post_mouse(w, NSEventTypeLeftMouseDown, at);
    if (what == 'm') post_mouse(w, NSEventTypeLeftMouseDragged, at);
    if (what == 'u') post_mouse(w, NSEventTypeLeftMouseUp, at);
    if (what == 'h') post_mouse(w, NSEventTypeMouseMoved, at);
    if (what == 'r') {
        post_mouse(w, NSEventTypeRightMouseDown, at);
        post_mouse(w, NSEventTypeRightMouseUp, at);
    }
    if (what == 'c') {
        post_mouse(w, NSEventTypeOtherMouseDown, at);
        post_mouse(w, NSEventTypeOtherMouseUp, at);
    }
    if (what == 'f') {
        Drop *drop = [Drop new];
        drop.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
        [drop.draggingPasteboard writeObjects:files_to_check()];
        if ([(id)w.delegate draggingEntered:(id)drop] == NSDragOperationCopy) [(id)w.delegate performDragOperation:(id)drop];
        [drop.draggingPasteboard releaseGlobally];
    }
    if (what == 'R') g_still = x == 1;
    if (what == 'C' || what == 'S') g_held = what == 'C' && x == 1 ? NSEventModifierFlagCommand : 0;
    if (what == 'C') [NSApp postEvent:[NSEvent keyEventWithType:NSEventTypeFlagsChanged location:NSZeroPoint modifierFlags:g_held timestamp:NSProcessInfo.processInfo.systemUptime
        windowNumber:w.windowNumber context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:55] atStart:NO];
    if (what == 'l') [(id<NSWindowDelegate>)w.delegate windowDidResignKey:[NSNotification notificationWithName:NSWindowDidResignKeyNotification object:w]];
    if (what == 'p' || what == 'n') {
        CGEventRef e = CGEventCreate(NULL);
        CGEventSetType(e, 29);
        CGEventSetIntegerValueField(e, 110, 8);
        CGEventSetDoubleValueField(e, 113, what == 'p' ? 0.1 : -0.1);
        [NSApp postEvent:[NSEvent eventWithCGEvent:e] atStart:NO];
        CFRelease(e);
    }
}
// Testing only: whether some of the events of `shell_wheel` are still to reach the window.
bool shell_wheels_coming(void) { return g_wheels_coming > 0; }
// Testing only: the window stands still for so long.
void shell_be_busy(uint32_t ms) { usleep(ms * 1000); }
// Testing only: makes our own window wider or narrower.
void shell_widen(double factor) {
    NSWindow *w = NSApp.windows.firstObject;
    NSRect r = w.frame;
    r.size.width = round(r.size.width * factor);
    [w setFrame:r display:NO];
}
// Measuring only: the most memory that this process or those of the engines have had, in bytes, with what the graphics card holds.
uint64_t shell_most_memory(bool of_engines) {
    pid_t pids[64] = {getpid()};
    int count = of_engines ? proc_listchildpids(getpid(), pids, sizeof pids) : 1;
    uint64_t all = 0;
    for (int i = 0; i < count; i++) {
        struct rusage_info_v4 r;
        if (proc_pid_rusage(pids[i], RUSAGE_INFO_V4, (rusage_info_t *)&r) == 0) all += r.ri_lifetime_max_phys_footprint;
    }
    return all;
}
// Measuring only: what this process has used so far: 0 are instructions, 1 nanoseconds of the processor, 2 how often it woke one, and
// 3 the memory that it has now, in bytes, and 4 that of its engines.
uint64_t shell_used(uint32_t what) {
    struct rusage_info_v4 r;
    if (what == 4) {
        pid_t pids[64];
        uint64_t all = 0;
        for (int i = proc_listchildpids(getpid(), pids, sizeof pids) - 1; i >= 0; i--)
            if (proc_pid_rusage(pids[i], RUSAGE_INFO_V4, (rusage_info_t *)&r) == 0) all += r.ri_phys_footprint;
        return all;
    }
    if (proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&r) != 0) return 0;
    if (what == 0) return r.ri_instructions;
    if (what == 1) return clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID);
    return what == 2 ? r.ri_pkg_idle_wkups + r.ri_interrupt_wkups : r.ri_phys_footprint;
}
// Measuring only: ends a wait of the loop after so long.
void shell_wake_later(uint32_t ms) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, ms * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ wake_window(); });
}
