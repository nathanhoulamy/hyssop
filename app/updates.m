// Updating the application: asking GitHub for the latest release, and putting that into the place of this one. Only the process of the
// window does it, and only after the reader has asked for it in the menu.
//
// There is no identity of Apple, so what proves an update is our own certificate, whose private key only the maintainer has. Until that is
// shown, all that comes from the network is untrusted: neither GitHub nor who holds the account there can make an update. An older version
// is never taken.
#import <AppKit/AppKit.h>
#import <Security/Security.h>
#include "updates_from.h"

void wake_window(void);
NSWindow *window_to_ask_in(void);
void shell_write_setting(const uint8_t *key, size_t n, const uint8_t *value, size_t length);
bool shell_settle_settings(void);

// An image has some 3 MB.
static const NSUInteger MOST_BYTES = 64 << 20;
static const int64_t START_SECONDS = 30;

// MARK: What the reader sees

static NSWindow *g_window;
// What is shown while something takes a moment. Another one or none if the reader has cancelled that.
static NSAlert *g_waiting;
static NSURLSessionTask *g_task;

static void stop_waiting(void) {
    if (g_waiting) [g_window endSheet:g_waiting.window];
    g_waiting = nil;
}

// In the place of what was shown while waiting. The first button does something, and all of them close it.
static NSAlert *ask(NSString *title, NSString *text, NSArray<NSString *> *buttons, NSView *more, void (^first)(void)) {
    stop_waiting();
    NSAlert *alert = [NSAlert new];
    alert.messageText = title;
    alert.informativeText = text;
    alert.accessoryView = more;
    for (NSString *name in buttons) [alert addButtonWithTitle:name];
    if (buttons.count > 1) alert.buttons[1].keyEquivalent = @"\033";
    [alert beginSheetModalForWindow:g_window completionHandler:^(NSModalResponse button) { if (button == NSAlertFirstButtonReturn && first) first(); }];
    return alert;
}
static void tell(NSString *title, NSString *text) { ask(title, text, @[@"OK"], nil, nil); }
static void refuse(NSString *why) { tell(@"The update couldn’t be installed.", why); }

static void wait_for(NSString *title) {
    NSProgressIndicator *bar = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, 0, 230, 20)];
    [bar startAnimation:nil];
    g_waiting = ask(title, @"", @[@"Cancel"], bar, ^{
        g_waiting = nil;
        [g_task cancel];
    });
    g_waiting.buttons[0].keyEquivalent = @"\033";
}

// MARK: The network

// What came, or why nothing did.
typedef void (^Taker)(NSData *data, NSString *trouble);
static NSString *const NO_ANSWER = @"GitHub isn’t giving an answer that Hyssop can use. Try again later.";

@interface Fetch : NSObject <NSURLSessionDataDelegate>
@property NSMutableData *data;
@property NSAlert *waiting;
@property (copy) Taker then;
@end
@implementation Fetch
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveData:(NSData *)part {
    [self.data appendData:part];
    if (self.data.length > MOST_BYTES) [t cancel];
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didCompleteWithError:(NSError *)error {
    if (g_waiting != self.waiting) return;
    bool is_good = ((NSHTTPURLResponse *)t.response).statusCode == 200 && self.data.length <= MOST_BYTES;
    self.then(self.data, error && self.data.length <= MOST_BYTES ? error.localizedDescription : is_good ? nil : NO_ANSWER);
}
@end

// Nothing is kept for the next time, and GitHub learns no more than that it is Hyssop which asks. macOS refuses what is not encrypted.
static void fetch(NSString *address, Taker then) {
    Fetch *f = [Fetch new];
    f.data = [NSMutableData data];
    f.waiting = g_waiting;
    f.then = then;
    NSURLSessionConfiguration *how = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    how.HTTPAdditionalHeaders = @{@"User-Agent": @"Hyssop", @"Accept-Language": @"en"};
    NSURLSession *session = [NSURLSession sessionWithConfiguration:how delegate:f delegateQueue:NSOperationQueue.mainQueue];
    g_task = [session dataTaskWithURL:[NSURL URLWithString:address]];
    [g_task resume];
    [session finishTasksAndInvalidate];
}

// MARK: The new version

static NSString *own_version(void) { return NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"0"; }
static bool is_newer(NSString *version, NSString *than) { return [version compare:than options:NSNumericSearch] == NSOrderedDescending; }

// What macOS knows this application by, its designated requirement: its name and our certificate. For a copy that somebody has built it is the
// checksum of the program, which nothing else has.
NSString *own_requirement(void) {
    SecCodeRef this = NULL;
    SecStaticCodeRef still = NULL;
    SecRequirementRef own = NULL;
    CFStringRef text = NULL;
    if (SecCodeCopySelf(kSecCSDefaultFlags, &this) == errSecSuccess && SecCodeCopyStaticCode(this, kSecCSDefaultFlags, &still) == errSecSuccess
        && SecCodeCopyDesignatedRequirement(still, kSecCSDefaultFlags, &own) == errSecSuccess) SecRequirementCopyString(own, kSecCSDefaultFlags, &text);
    if (this) CFRelease(this);
    if (still) CFRelease(still);
    if (own) CFRelease(own);
    return CFBridgingRelease(text);
}

// Whether a file or an application is whole and signed as this one is.
static bool is_ours(NSString *path) {
    NSString *own = own_requirement();
    SecRequirementRef ours = NULL;
    SecStaticCodeRef other = NULL;
    bool is = own && SecRequirementCreateWithString((__bridge CFStringRef)own, kSecCSDefaultFlags, &ours) == errSecSuccess
        && SecStaticCodeCreateWithPath((__bridge CFURLRef)[NSURL fileURLWithPath:path], kSecCSDefaultFlags, &other) == errSecSuccess
        && SecStaticCodeCheckValidity(other, kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode, ours) == errSecSuccess;
    if (ours) CFRelease(ours);
    if (other) CFRelease(other);
    return is;
}

static NSString *const NOT_OURS = @"The download is damaged, or it isn’t signed by the developer of this copy of Hyssop.";
// Why an application cannot be installed, or nothing. Its version is the one that was signed, whatever GitHub has said.
static NSString *trouble_with(NSString *application) {
    if (!is_ours(application)) return NOT_OURS;
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[application stringByAppendingPathComponent:@"Contents/Info.plist"]];
    if (!is_newer(info[@"CFBundleShortVersionString"], own_version())) return @"The download isn’t newer than the version you have.";
    NSOperatingSystemVersion mac = NSProcessInfo.processInfo.operatingSystemVersion;
    if (is_newer(info[@"LSMinimumSystemVersion"], [NSString stringWithFormat:@"%ld.%ld", mac.majorVersion, mac.minorVersion])) return @"The new version needs a newer version of macOS.";
    return nil;
}

static bool run(NSString *tool, NSArray<NSString *> *arguments) {
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:tool];
    task.arguments = arguments;
    task.standardInput = task.standardOutput = task.standardError = NSFileHandle.fileHandleWithNullDevice;
    if (![task launchAndReturnError:NULL]) return false;
    [task waitUntilExit];
    return task.terminationStatus == 0;
}

// Where it waits: in a folder that is only for the user and on the same disk as this application, so that the two can change their places in one
// step. What is left there after a crash, macOS deletes some day.
static NSString *g_folder;
static NSString *new_one(NSString *folder) { return [folder stringByAppendingPathComponent:NAME_IN_IMAGE]; }

static void forget_new_one(void) {
    if (g_folder) [NSFileManager.defaultManager removeItemAtPath:g_folder error:NULL];
    g_folder = nil;
}

// Takes it out of the image, and says why not, if so. The image is only opened once it is proven to be ours, as reading one is a job for the kernel.
static NSString *unpack(NSData *image, NSString *folder) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSString *file = [folder stringByAppendingPathComponent:@"image.dmg"], *mounted = [folder stringByAppendingPathComponent:@"image"];
    NSString *no_room = @"The download couldn’t be opened. There may not be enough space on your Mac.";
    if (!folder || ![image writeToFile:file atomically:NO] || ![files createDirectoryAtPath:mounted withIntermediateDirectories:NO attributes:nil error:NULL]) return no_room;
    if (!is_ours(file)) return NOT_OURS;
    if (!run(@"/usr/bin/hdiutil", @[@"attach", @"-readonly", @"-nobrowse", @"-noautoopen", @"-mountpoint", mounted, file])) return no_room;
    bool copied = [files copyItemAtPath:new_one(mounted) toPath:new_one(folder) error:NULL];
    run(@"/usr/bin/hdiutil", @[@"detach", @"-force", mounted]);
    return copied ? trouble_with(new_one(folder)) : no_room;
}

// MARK: From the menu to the new version

static bool g_ready, g_goes;

static void install(NSString *version) {
    wait_for([NSString stringWithFormat:@"Downloading Hyssop %@…", version]);
    fetch([NSString stringWithFormat:IMAGE_OF_RELEASE, version], ^(NSData *image, NSString *trouble) {
        if (trouble) return refuse(trouble);
        NSAlert *waiting = g_waiting;
        forget_new_one();
        NSString *folder = g_folder = [NSFileManager.defaultManager URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask appropriateForURL:NSBundle.mainBundle.bundleURL create:YES error:NULL].path;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSString *why = unpack(image, folder);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (g_waiting != waiting) return;
                if (why) return refuse(why);
                // it would start the engines of the new version for its next documents
                if ([NSRunningApplication runningApplicationsWithBundleIdentifier:NSBundle.mainBundle.bundleIdentifier].count > 1) return refuse(@"Close the other Hyssop windows, then try again.");
                stop_waiting();
                g_ready = true;
                wake_window();
            });
        });
    });
}

// Not if macOS runs it from another place than where it is, as it does with what was never moved out of its download, nor in an image.
static bool can_be_replaced(NSString *application) {
    return access(application.fileSystemRepresentation, W_OK) == 0 && access(application.stringByDeletingLastPathComponent.fileSystemRepresentation, W_OK) == 0;
}

static void offer(NSString *version) {
    if (!is_newer(version, own_version())) return tell(@"You’re up to date.", [NSString stringWithFormat:@"You have Hyssop %@. The latest version is %@.", own_version(), version]);
    NSString *title = [NSString stringWithFormat:@"Hyssop %@ is available.", version], *page = [NSString stringWithFormat:PAGE_OF_RELEASE, version];
    if (!can_be_replaced(NSBundle.mainBundle.bundlePath)) {
        ask(title, @"Hyssop can’t update itself where it is. Move it to the Applications folder and try again, or download the new version yourself.", @[@"Open Download Page", @"Cancel"], nil, ^{
            [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:page]];
        });
        return;
    }
    NSTextField *news = [NSTextField labelWithAttributedString:[[NSAttributedString alloc] initWithString:@"What’s New" attributes:@{NSLinkAttributeName: page, NSFontAttributeName: [NSFont systemFontOfSize:NSFont.smallSystemFontSize]}]];
    // or it cannot be clicked
    news.selectable = news.allowsEditingTextAttributes = YES;
    // under the text, which has the width of an alert, and is at its left since macOS 26
    [news setFrameSize:NSMakeSize(220, NSHeight(news.frame))];
    if (@available(macOS 26, *)) news.alignment = NSTextAlignmentNatural; else news.alignment = NSTextAlignmentCenter;
    NSString *text = [NSString stringWithFormat:@"You have %@. Hyssop will quit to install the new version, and open again with your tabs.", own_version()];
    ask(title, text, @[@"Install and Restart", @"Not Now"], news, ^{ install(version); });
}

// The reader has chosen it in the menu.
void shell_check_for_updates(void) {
    @autoreleasepool {
        g_window = window_to_ask_in();
        if (!g_window || g_window.attachedSheet) return NSBeep();
        wait_for(@"Checking for updates…");
        fetch(LATEST_RELEASE, ^(NSData *answer, NSString *trouble) {
            NSDictionary *release = trouble ? nil : [NSJSONSerialization JSONObjectWithData:answer options:0 error:NULL];
            NSString *tag = [release isKindOfClass:NSDictionary.class] ? release[@"tag_name"] : nil;
            if (![tag isKindOfClass:NSString.class] || [tag rangeOfString:@"^v[0-9.]{1,20}$" options:NSRegularExpressionSearch].location == NSNotFound) return tell(@"Hyssop couldn’t check for updates.", trouble ?: NO_ANSWER);
            offer([tag substringFromIndex:1]);
        });
    }
}

// Whether an update waits for the window to close, once.
bool shell_take_update(void) {
    bool ready = g_ready;
    g_ready = false;
    return ready;
}

// The window closes for it.
void shell_go_on_with_update(void) { g_goes = true; }

// The last thing that the process does, when its window and its engines are gone. The two applications change their places in one step, so there
// is a whole one at any moment, and the old one goes to the Trash. Then Hyssop is open again, and tells what has come of it.
void shell_finish_update(void) {
    @autoreleasepool {
        if (g_goes) {
            NSString *here = NSBundle.mainBundle.bundlePath, *new = new_one(g_folder);
            // it has waited while the reader was asked what to save
            bool updated = !trouble_with(new) && renamex_np(new.fileSystemRepresentation, here.fileSystemRepresentation, RENAME_SWAP) == 0;
            if (updated) [NSFileManager.defaultManager trashItemAtURL:[NSURL fileURLWithPath:new] resultingItemURL:nil error:NULL];
            // what `App.bring_back` reads
            const char *name = "restarted", *word = updated ? "updated" : "failed";
            shell_write_setting((const uint8_t *)name, strlen(name), (const uint8_t *)word, strlen(word));
            shell_settle_settings();
            NSWorkspaceOpenConfiguration *how = [NSWorkspaceOpenConfiguration configuration];
            how.createsNewApplicationInstance = YES;
            dispatch_semaphore_t done = dispatch_semaphore_create(0);
            [NSWorkspace.sharedWorkspace openApplicationAtURL:[NSURL fileURLWithPath:here] configuration:how completionHandler:^(NSRunningApplication *app, NSError *error) { dispatch_semaphore_signal(done); }];
            dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, START_SECONDS * NSEC_PER_SEC));
        }
        forget_new_one();
    }
}
