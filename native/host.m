// The parts of Bloodleaf that need AppKit: the sheet over the screen (gray and grain) and the shortcuts.
// All decisions are made in Blood; this file only does as it's told. Main thread only.
#import "bloodleaf.h"
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>
#include <signal.h>
#include <unistd.h>

typedef struct { int32_t code, value; } Report;

static volatile sig_atomic_t g_stop;
static Report g_queue[64];
static uint32_t g_head, g_tail;
static int32_t g_value;
static NSMutableArray<NSPanel *> *g_panels;  // one BloodleafSheet per display
static NSColor *g_pattern;
static NSData *g_dither;
static uint32_t g_dither_side, g_dither_version;

void bloodleaf_push(int32_t code, int32_t value) {
    // A slider reports many values in a row; only the newest matters.
    if (g_tail != g_head && code >= EV_SET && g_queue[(g_tail - 1) % 64].code == code) {
        g_queue[(g_tail - 1) % 64].value = value;
        return;
    }
    if (g_tail - g_head < 64) g_queue[g_tail++ % 64] = (Report){code, value};
}

static void on_signal(int sig) { (void)sig; g_stop = 1; }

static OSStatus on_hotkey(EventHandlerCallRef next, EventRef event, void *ctx) {
    (void)next; (void)ctx;
    EventHotKeyID key;
    if (GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof key,
                          NULL, &key) == noErr) {
        // The low byte is the code and the rest is its value.
        bloodleaf_push((int32_t)(key.id & 0xff), (int32_t)(key.id >> 8));
    }
    return noErr;
}

static NSColor *tile_pattern(const uint8_t *rgba, uint32_t side, CGFloat scale) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL pixelsWide:side pixelsHigh:side bitsPerSample:8
                 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                  colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:side * 4 bitsPerPixel:32];
    if (!rep) return nil;
    memcpy(rep.bitmapData, rgba, (size_t)side * side * 4);
    NSSize size = NSMakeSize(side / scale, side / scale);
    rep.size = size;
    NSImage *image = [[NSImage alloc] initWithSize:size];
    [image addRepresentation:rep];
    return [NSColor colorWithPatternImage:image];
}

// Fills itself with a repeating pattern.
@interface BloodleafPatternView : NSView
@property(strong) NSColor *pattern;
@end
@implementation BloodleafPatternView
- (void)drawRect:(NSRect)dirty {
    [self.pattern set];
    NSRectFillUsingOperation(dirty, NSCompositingOperationSourceOver);
}
@end

// A filter that leaves `keep` (0 to 1) of the color in place, or nil if macOS no longer has it.
static id drain_filter(double keep) {
    Class filter = NSClassFromString(@"CAFilter");
    SEL make = NSSelectorFromString(@"filterWithType:");
    if (![filter respondsToSelector:make]) return nil;
    id (*send)(id, SEL, NSString *) = (id (*)(id, SEL, NSString *))[filter methodForSelector:make];
    id f = send(filter, make, @"colorSaturate");
    [f setValue:@(keep) forKey:@"inputAmount"];
    return f;
}

// A layer that shows whatever is behind the window, for `drain_filter` to work on. The system's own
// grayscale filter can't be used: it runs after the color tables, so it would gray the tint too.
// These classes are undocumented, so their absence is handled.
static CALayer *backdrop_layer(void) {
    Class backdrop = NSClassFromString(@"CABackdropLayer");
    if (!backdrop) return nil;
    CALayer *layer = [backdrop layer];
    [layer setValue:@YES forKey:@"windowServerAware"];
    [layer setValue:@"bloodleaf" forKey:@"groupName"];
    [layer setValue:@1 forKey:@"scale"];
    return layer;
}

@interface BloodleafSheet : NSPanel
@property(strong) NSView *under;
@property(strong) BloodleafPatternView *grain, *dither;
@property uint32_t ditherVersion;
@end
@implementation BloodleafSheet
@end

static BloodleafSheet *make_sheet(NSRect frame) {
    BloodleafSheet *p = [[BloodleafSheet alloc]
        initWithContentRect:frame
                  styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                    backing:NSBackingStoreBuffered
                      defer:NO];
    p.releasedWhenClosed = NO;
    p.opaque = NO;
    p.backgroundColor = NSColor.clearColor;
    p.hasShadow = NO;
    p.hidesOnDeactivate = NO;
    p.ignoresMouseEvents = YES;
    p.sharingType = NSWindowSharingNone;
    p.level = CGWindowLevelForKey(kCGOverlayWindowLevelKey);
    p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                           NSWindowCollectionBehaviorStationary |
                           NSWindowCollectionBehaviorIgnoresCycle |
                           NSWindowCollectionBehaviorFullScreenAuxiliary;
    NSRect inside = NSMakeRect(0, 0, frame.size.width, frame.size.height);
    NSView *content = [[NSView alloc] initWithFrame:inside];
    content.wantsLayer = YES;
    CALayer *layer = backdrop_layer();
    if (layer) {
        p.under = [[NSView alloc] initWithFrame:inside];
        p.under.layer = layer;
        p.under.wantsLayer = YES;
        [content addSubview:p.under];
    }
    p.grain = [[BloodleafPatternView alloc] initWithFrame:inside];
    p.grain.pattern = g_pattern;
    [content addSubview:p.grain];
    p.dither = [[BloodleafPatternView alloc] initWithFrame:inside];  // last, just before the color tables
    [content addSubview:p.dither];
    p.contentView = content;
    [p setFrame:frame display:YES];
    return p;
}

static bool adjust_sheet(BloodleafSheet *p, uint32_t drain, uint32_t grain, float mix) {
    @try {
        if (drain > 0) {
            id f = drain_filter(1.0 - MIN(drain, 100u) / 100.0);
            if (!f || !p.under) return false;
            p.under.layer.filters = @[f];
        }
        p.under.hidden = drain == 0;
        p.grain.alphaValue = MIN(grain, 100u) / 100.0;
        p.grain.hidden = grain == 0;
        if (mix > 0 && p.ditherVersion != g_dither_version) {
            // Exactly one threshold per pixel, whatever the display's density.
            p.dither.pattern = tile_pattern(g_dither.bytes, g_dither_side, p.backingScaleFactor);
            p.dither.needsDisplay = YES;
            p.ditherVersion = g_dither_version;
        }
        p.dither.alphaValue = mix;
        p.dither.hidden = mix <= 0;
        return true;
    } @catch (NSException *e) {
        (void)e;
        return false;
    }
}

static void close_panels(void) {
    for (NSPanel *p in g_panels) [p orderOut:nil];
    [g_panels removeAllObjects];
}

bool bloodleaf_open(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        g_panels = [NSMutableArray array];

        struct sigaction sa = {0};
        sa.sa_handler = on_signal;
        sigaction(SIGINT, &sa, NULL);
        sigaction(SIGTERM, &sa, NULL);
        sigaction(SIGHUP, &sa, NULL);

        [NSNotificationCenter.defaultCenter
            addObserverForName:NSApplicationDidChangeScreenParametersNotification
                        object:nil queue:nil
                    usingBlock:^(NSNotification *n) { (void)n; bloodleaf_push(EV_DISPLAYS, 0); }];
        [NSWorkspace.sharedWorkspace.notificationCenter
            addObserverForName:NSWorkspaceDidWakeNotification
                        object:nil queue:nil
                    usingBlock:^(NSNotification *n) { (void)n; bloodleaf_push(EV_DISPLAYS, 0); }];

        EventTypeSpec spec = {kEventClassKeyboard, kEventHotKeyPressed};
        if (InstallApplicationEventHandler(on_hotkey, 1, &spec, NULL, NULL) != noErr) return false;
        const struct { uint32_t key, code, value; } keys[] = {
            {kVK_ANSI_P, EV_TOGGLE, 0}, {kVK_Return, EV_KEEP, 0}, {kVK_ANSI_Period, EV_QUIT, 0},
            {kVK_ANSI_1, EV_PICK, 0}, {kVK_ANSI_2, EV_PICK, 1}, {kVK_ANSI_3, EV_PICK, 2},
            {kVK_ANSI_4, EV_PICK, 3}, {kVK_ANSI_S, EV_SHADES, 0},
        };
        bool ok = true;
        for (size_t i = 0; i < sizeof keys / sizeof *keys; i++) {
            EventHotKeyRef ref;
            EventHotKeyID key = {.signature = 'blef', .id = keys[i].code | keys[i].value << 8};
            ok &= RegisterEventHotKey(keys[i].key, controlKey | optionKey | cmdKey, key,
                                      GetApplicationEventTarget(), 0, &ref) == noErr;
        }
        if (ok) bloodleaf_menu_open();
        return ok;
    }
}

int32_t bloodleaf_poll(uint32_t ms) {
    @autoreleasepool {
        if (g_stop) return EV_QUIT;
        if (g_head == g_tail) {
            NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny
                                            untilDate:[NSDate dateWithTimeIntervalSinceNow:ms / 1000.0]
                                               inMode:NSDefaultRunLoopMode
                                              dequeue:YES];
            if (e) [NSApp sendEvent:e];
            [NSApp updateWindows];
        }
        if (g_stop) return EV_QUIT;
        g_value = 0;
        if (g_head == g_tail) return EV_NONE;
        Report r = g_queue[g_head++ % 64];
        g_value = r.value;
        return r.code;
    }
}

// The value that came with the code bloodleaf_poll last returned.
int32_t bloodleaf_value(void) { return g_value; }

// SIGALRM's default action ends the process, which works even if the event loop is stuck.
// macOS then drops the overlay and the colour tables by itself.
void bloodleaf_deadman(uint32_t seconds) { alarm(seconds); }

bool bloodleaf_load_grain(const uint8_t *rgba, size_t len, uint32_t side) {
    @autoreleasepool {
        if (side == 0 || len != (size_t)side * side * 4) return false;
        g_pattern = tile_pattern(rgba, side, 2);  // one speck per Retina pixel
        return g_pattern != nil;
    }
}

bool bloodleaf_load_dither(const uint8_t *rgba, size_t len, uint32_t side) {
    @autoreleasepool {
        if (side == 0 || len != (size_t)side * side * 4) return false;
        g_dither = [NSData dataWithBytes:rgba length:len];
        g_dither_side = side;
        g_dither_version++;
        return true;
    }
}

static bool sheets_fit(void) {
    NSArray<NSScreen *> *screens = NSScreen.screens;
    if (g_panels.count != screens.count) return false;
    for (NSUInteger i = 0; i < screens.count; i++) {
        if (!NSEqualRects(g_panels[i].frame, screens[i].frame)) return false;
    }
    return true;
}

bool bloodleaf_cover(uint32_t drain, uint32_t grain, float mix) {
    @autoreleasepool {
        if (!g_panels || !g_pattern || (mix > 0 && !g_dither)) return false;
        // Sheets that still fit are adjusted in place: taking them down would flash color.
        if (!sheets_fit()) {
            close_panels();
            for (NSScreen *screen in NSScreen.screens) [g_panels addObject:make_sheet(screen.frame)];
        }
        for (NSPanel *p in g_panels) {
            if (!adjust_sheet((BloodleafSheet *)p, drain, grain, mix)) { close_panels(); return false; }
            [p orderFrontRegardless];
        }
        return g_panels.count > 0;
    }
}

void bloodleaf_uncover(void) { @autoreleasepool { close_panels(); } }
