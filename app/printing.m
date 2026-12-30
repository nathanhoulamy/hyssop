// Printing: the panel of the system over the window, and then a process of our own that puts the pages on paper. That one is as
// confined as the engine, and only there is the PDF read. What it writes goes to the printing system, or where the reader wants it.
#import <AppKit/AppKit.h>
#import <PDFKit/PDFKit.h>
#include <dlfcn.h>
#include <sys/resource.h>
#include <sys/stat.h>

bool shell_confine(void);
enum { MOST_PASSWORD = 512 }; // bytes, as in engine.blood
void wake_window(void);

// ---------------------------------------------------------------- the process that puts pages on paper

static bool g_failed;
static size_t put(void *info, const void *bytes, size_t n) {
    if (fwrite(bytes, 1, n, stdout) != n) g_failed = true;
    return n;
}

// Each page as large as the paper lets it be, which is turned for a wide one, with what is marked on it. The boxes around links are
// left out: they are for the screen, and PDFKit does not tell when a file wants them on paper too.
static void draw_on(CGContextRef out, PDFPage *page, CGSize paper) {
    NSRect box = [page boundsForBox:kPDFDisplayBoxCropBox];
    CGSize size = page.rotation % 180 ? CGSizeMake(NSHeight(box), NSWidth(box)) : box.size;
    CGRect sheet = {.size = size.width > size.height ? CGSizeMake(paper.height, paper.width) : paper};
    double scale = MIN(sheet.size.width / size.width, sheet.size.height / size.height);
    for (PDFAnnotation *a in page.annotations) if ([a.type isEqualToString:@"Link"]) [page removeAnnotation:a];
    CGContextBeginPage(out, &sheet);
    if (isfinite(scale)) {
        CGContextTranslateCTM(out, (sheet.size.width - size.width * scale) / 2, (sheet.size.height - size.height * scale) / 2);
        CGContextScaleCTM(out, scale, scale);
        [page drawWithBox:kPDFDisplayBoxCropBox toContext:out];
    }
    CGContextEndPage(out);
}

// The password that the window gives in the standard input, never in the arguments, which any program can see.
static NSString *read_password(void) {
    char bytes[MOST_PASSWORD + 1];
    size_t length = fread(bytes, 1, sizeof bytes, stdin);
    NSString *password = length <= MOST_PASSWORD ? [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding] : nil;
    memset_s(bytes, sizeof bytes, 0, sizeof bytes);
    return password;
}

// Below PDFKit, which opens nothing with a password that has more than the letters of ASCII, and keeps it. They are in UTF-8 in newer
// files, and in an encoding of PDF in older ones. PDFKit still says that the document is locked then, but has its pages.
// ponytail: that one is taken for Latin 1, which has the letters of western Europe in the same places, but no € or Š: such a file is
// read, but not printed. A table of the others would do it.
static bool unlock(PDFDocument *document, NSString *password) {
    for (NSNumber *encoding in @[@(NSUTF8StringEncoding), @(NSISOLatin1StringEncoding)]) {
        const char *bytes = [password cStringUsingEncoding:encoding.unsignedIntegerValue];
        if (bytes && CGPDFDocumentUnlockWithPassword(document.documentRef, bytes)) return true;
    }
    return false;
}

enum { PAGES_KEPT = 64, MOST_SECONDS = 600 };
// Writes the pages `first` to `last`, counted from 1, as a PDF to the standard output. Text stays text.
bool shell_put_on_paper(const uint8_t *path, size_t n, uint64_t first, uint64_t last, double width, double height) {
    @autoreleasepool {
        // no other process of ours has it
        dlopen("/System/Library/Frameworks/PDFKit.framework/PDFKit", RTLD_NOW);
        NSString *file = [[NSString alloc] initWithBytes:path length:n encoding:NSUTF8StringEncoding];
        NSData *data = file ? [NSData dataWithContentsOfFile:file options:NSDataReadingMappedAlways error:nil] : nil;
        // AppKit looks for the program that it is in, which cannot be read later if it is in a folder of the user
        (void)NSBundle.mainBundle.infoDictionary;
        setrlimit(RLIMIT_CPU, &(struct rlimit){MOST_SECONDS, MOST_SECONDS});
        if (!data || !shell_confine()) return false;
        CGDataConsumerRef pipe = CGDataConsumerCreate(NULL, &(CGDataConsumerCallbacks){put, NULL});
        CGContextRef out = CGPDFContextCreate(pipe, NULL, NULL);
        PDFDocument *document;
        NSString *password;
        for (uint64_t i = first; i <= last; i++) @autoreleasepool {
            // it keeps what it has read of each page, which adds up in a book
            if ((i - first) % PAGES_KEPT == 0) {
                document = [[NSClassFromString(@"PDFDocument") alloc] initWithData:data];
                if (document.isLocked && !password) password = read_password();
                if (document.isLocked && !unlock(document, password)) return false;
            }
            PDFPage *page = i >= 1 && i <= document.pageCount ? [document pageAtIndex:i - 1] : nil;
            if (!page || !CGPDFDocumentAllowsPrinting(document.documentRef)) return false;
            draw_on(out, page, CGSizeMake(MIN(width, height), MAX(width, height)));
        }
        CGPDFContextClose(out);
        return fflush(stdout) == 0 && !g_failed;
    }
}

// ---------------------------------------------------------------- the window

static dispatch_group_t g_printing;
static NSString *g_word;
static NSURL *g_waiting;

// A path for a copy that is there for a while, or nothing: in the folder of the system for this, which only the user can read, and which
// the system empties, should we not come to it.
uint64_t temporary_place(const char *what, uint8_t *out, size_t cap) {
    char folder[PATH_MAX];
    size_t n = confstr(_CS_DARWIN_USER_TEMP_DIR, folder, sizeof folder);
    if (n == 0 || n > sizeof folder) return 0;
    int length = snprintf((char *)out, cap, "%shyssop-%s-%s.pdf", folder, what, NSUUID.UUID.UUIDString.UTF8String);
    return length > 0 && (size_t)length < cap ? (uint64_t)length : 0;
}
uint64_t shell_place_to_print(uint8_t *out, size_t cap) { return temporary_place("print", out, cap); }

// What there is to say about a print, once.
uint64_t shell_take_word_of_print(uint8_t *out, size_t cap) {
    @autoreleasepool {
        NSUInteger used = 0;
        [g_word getBytes:out maxLength:cap usedLength:&used encoding:NSUTF8StringEncoding options:0 range:NSMakeRange(0, g_word.length) remainingRange:NULL];
        g_word = nil;
        return used;
    }
}

static bool put_on_paper(NSURL *copy, NSData *password, NSURL *into, uint64_t first, uint64_t last, NSSize paper) {
    [NSFileManager.defaultManager createFileAtPath:into.path contents:nil attributes:@{NSFilePosixPermissions: @0600}];
    NSTask *task = [NSTask new];
    task.executableURL = NSBundle.mainBundle.executableURL;
    task.arguments = @[@"--on-paper", copy.path, @(first).stringValue, @(last).stringValue, @(paper.width).stringValue, @(paper.height).stringValue];
    task.standardInput = task.standardError = NSFileHandle.fileHandleWithNullDevice;
    if (password.length) {
        // there is room for it in the pipe before anybody reads
        NSPipe *pipe = [NSPipe pipe];
        [pipe.fileHandleForWriting writeData:password error:nil];
        [pipe.fileHandleForWriting closeFile];
        task.standardInput = pipe;
    }
    task.standardOutput = [NSFileHandle fileHandleForWritingToURL:into error:nil];
    if (!task.standardOutput || ![task launchAndReturnError:nil]) return false;
    [task waitUntilExit];
    return task.terminationReason == NSTaskTerminationReasonExit && task.terminationStatus == 0;
}

// As a file, where the reader wants it: there is the old one or the whole new one.
static NSString *save_at(NSURL *place, NSURL *copy, NSData *password, uint64_t first, uint64_t last, NSSize paper) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *beside = [files URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask appropriateForURL:place create:YES error:nil];
    NSURL *made = [beside URLByAppendingPathComponent:@"pages.pdf"];
    NSString *word = @"PDF not saved: the pages could not be prepared";
    if (made && put_on_paper(copy, password, made, first, last, paper)) {
        chmod(made.fileSystemRepresentation, 0644);
        word = rename(made.fileSystemRepresentation, place.fileSystemRepresentation) == 0 ? [NSString stringWithFormat:@"PDF saved to %@", place.path.stringByAbbreviatingWithTildeInPath]
            : [NSString stringWithFormat:@"PDF not saved: %s", strerror(errno)];
    }
    if (beside) [files removeItemAtURL:beside error:nil];
    return word;
}

// To the printing system, which has a copy of its own when this comes back.
static NSString *send_to_printer(NSPrintInfo *info, NSString *name, NSURL *copy, NSData *password, uint64_t first, uint64_t last) {
    PMPrinter printer;
    if (PMSessionGetCurrentPrinter(info.PMPrintSession, &printer) != noErr) return @"Not printed: no printer found";
    // the pages are chosen already
    PMPrintSettings settings = info.PMPrintSettings;
    PMSetPageRange(settings, 1, kPMPrintAllPages);
    PMSetFirstPage(settings, 1, false);
    PMSetLastPage(settings, kPMPrintAllPages, false);
    NSURL *made = [copy.URLByDeletingPathExtension URLByAppendingPathExtension:@"paper.pdf"];
    NSString *word = @"Not printed: the pages could not be prepared";
    if (put_on_paper(copy, password, made, first, last, info.paperSize)) {
        OSStatus status = PMPrinterPrintWithFile(printer, settings, info.PMPageFormat, CFSTR("application/pdf"), (__bridge CFURLRef)made);
        word = status == noErr ? [NSString stringWithFormat:@"Sent %@ to %@", name, (__bridge NSString *)PMPrinterGetName(printer)]
            : [NSString stringWithFormat:@"Not printed: the printing system returned error %d", (int)status];
    }
    [NSFileManager.defaultManager removeItemAtURL:made error:nil];
    return word;
}

static void hand_over(NSPrintInfo *info, NSString *name, NSURL *copy, NSMutableData *password, uint64_t pages) {
    NSDictionary *chosen = info.dictionary;
    bool all = !chosen[NSPrintAllPages] || [chosen[NSPrintAllPages] boolValue];
    uint64_t first = all ? 1 : MAX(1, [chosen[NSPrintFirstPage] unsignedLongLongValue]), last = all ? pages : MIN(pages, [chosen[NSPrintLastPage] unsignedLongLongValue]);
    NSURL *place = chosen[NSPrintJobSavingURL];
    NSPrintJobDispositionValue way = info.jobDisposition;
    dispatch_group_async(g_printing, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *word = [way isEqualToString:NSPrintSpoolJob] ? send_to_printer(info, name, copy, password, first, last)
            : [way isEqualToString:NSPrintSaveJob] && place ? save_at(place, copy, password, first, last, info.paperSize)
            : @"Not printed: only Save as PDF is supported in the PDF menu";
        [NSFileManager.defaultManager removeItemAtURL:copy error:nil];
        [password resetBytesInRange:NSMakeRange(0, password.length)];
        dispatch_async(dispatch_get_main_queue(), ^{
            g_word = word;
            wake_window();
        });
    });
}

// Asks how to print the file, over the window, and does it. The file is deleted then, and its password overwritten, whatever comes of it.
void shell_print(const uint8_t *path, size_t n, const uint8_t *document, size_t m, uint64_t pages, const uint8_t *key, size_t k) {
    @autoreleasepool {
        if (!g_printing) {
            g_printing = dispatch_group_create();
            // what was printed just before the end still gets there, unless the printing system does not answer
            atexit_b(^{
                if (g_waiting) unlink(g_waiting.fileSystemRepresentation);
                dispatch_group_wait(g_printing, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC));
            });
        }
        NSURL *copy = [NSURL fileURLWithPath:[[NSString alloc] initWithBytes:path length:n encoding:NSUTF8StringEncoding]];
        NSString *name = [[NSString alloc] initWithBytes:document length:m encoding:NSUTF8StringEncoding];
        NSMutableData *password = [NSMutableData dataWithBytes:key length:k];
        NSPrintInfo *info = [NSPrintInfo.sharedPrintInfo copy];
        PMPrintSettingsSetJobName(info.PMPrintSettings, (__bridge CFStringRef)name);
        PMSetPageRange(info.PMPrintSettings, 1, (UInt32)pages);
        [info updateFromPMPrintSettings];
        NSPrintPanel *panel = [NSPrintPanel printPanel];
        panel.options = NSPrintPanelShowsCopies | NSPrintPanelShowsPageRange | NSPrintPanelShowsPaperSize;
        NSWindow *window;
        for (NSWindow *w in NSApp.windows) if (w.visible && w.contentView.layer && ![w.identifier isEqualToString:@"settings"]) { window = w; break; }
        g_waiting = copy;
        [panel beginSheetUsingPrintInfo:info onWindow:window ?: NSApp.windows.firstObject completionHandler:^(NSPrintPanelResult result) {
            g_waiting = nil;
            if (result == NSPrintPanelResultPrinted) hand_over(info, name, copy, password, pages);
            else {
                [NSFileManager.defaultManager removeItemAtURL:copy error:nil];
                [password resetBytesInRange:NSMakeRange(0, password.length)];
            }
        }];
    }
}
