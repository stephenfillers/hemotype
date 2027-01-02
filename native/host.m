// The parts of Hemotype that need AppKit: the sheet over the screen and the shortcuts.
// All decisions are made in Blood; this file only does as it's told. Main thread only.
#import "hemotype.h"
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>
#include <signal.h>
#include <unistd.h>

typedef struct { int32_t code, value; } Report;

static volatile sig_atomic_t g_stop;
static Report g_queue[64];
static uint32_t g_head, g_tail;
static int32_t g_value;
static NSMutableArray<NSPanel *> *g_panels;  // one HemotypeSheet per display
static uint32_t g_drain;
static bool g_filmed;  // screenshots and recordings show the sheet
static NSColor *g_pattern;
static NSData *g_dither;
static uint32_t g_dither_side, g_dither_version;

void hemotype_push(int32_t code, int32_t value) {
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
        hemotype_push((int32_t)(key.id & 0xff), (int32_t)(key.id >> 8));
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
@interface HemotypePatternView : NSView
@property(strong) NSColor *pattern;
@end
@implementation HemotypePatternView
- (void)drawRect:(NSRect)dirty {
    [self.pattern set];
    NSRectFillUsingOperation(dirty, NSCompositingOperationSourceOver);
}
@end

// Filters and layers that change what is behind a window. They're undocumented, so their absence is
// handled. The display's colour tables could tint and shade too, but they'd change the panel as well.
static id make_filter(NSString *type) {
    Class filter = NSClassFromString(@"CAFilter");
    SEL make = NSSelectorFromString(@"filterWithType:");
    if (![filter respondsToSelector:make]) return nil;
    return ((id (*)(id, SEL, NSString *))[filter methodForSelector:make])(filter, make, type);
}

// A view that shows whatever is behind it, for filters to work on. Views in one group see the same
// picture, not each other.
static NSView *backdrop_view(NSRect frame, NSString *group) {
    Class backdrop = NSClassFromString(@"CABackdropLayer");
    if (!backdrop) return nil;
    CALayer *layer = [backdrop layer];
    [layer setValue:@YES forKey:@"windowServerAware"];
    [layer setValue:group forKey:@"groupName"];
    [layer setValue:@1 forKey:@"scale"];
    NSView *v = [[NSView alloc] initWithFrame:frame];
    v.layer = layer;
    v.wantsLayer = YES;
    return v;
}

// Five numbers for each of red, green, blue and alpha: how much of each it takes, and what's added.
typedef struct { float m[20]; } Matrix;
static id matrix_filter(Matrix m) {
    id f = make_filter(@"colorMatrix");
    [f setValue:[NSValue valueWithBytes:&m objCType:"{CAColorMatrix=ffffffffffffffffffff}"] forKey:@"inputColorMatrix"];
    return f;
}

// The shades and the tint they end up with: red, green and blue for white, then how far black is raised.
static NSData *g_curve;
static float g_tint[4];  // as shown now, which may be on its way to another

// Turns each gray level into its tinted shade. With `only` from 0 to 2, just that channel's part.
static id shade_filter(int only, CGColorSpaceRef space) {
    const float *curve = g_curve.bytes;
    size_t n = g_curve.length / sizeof *curve;
    NSMutableData *row = [NSMutableData dataWithLength:n * 4];
    uint8_t *to = row.mutableBytes;
    for (size_t i = 0; i < n; i++) {
        for (int c = 0; c < 3; c++) {
            if (only < 0 || only == c) to[4 * i + c] = (uint8_t)lroundf(255 * g_tint[c] * (g_tint[3] + (1 - g_tint[3]) * curve[i]));
        }
        to[4 * i + 3] = 255;
    }
    CGDataProviderRef data = CGDataProviderCreateWithCFData((__bridge CFDataRef)row);
    CGImageRef map = CGImageCreate(n, 1, 8, 32, 4 * n, space, kCGBitmapByteOrderDefault | (CGBitmapInfo)kCGImageAlphaPremultipliedLast, data, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(data);
    id f = map ? make_filter(@"luminanceMap") : nil;
    [f setValue:(__bridge id)map forKey:@"inputColorMap"];
    [f setValue:@1 forKey:@"inputAmount"];
    CGImageRelease(map);
    return f;
}

@interface HemotypeSheet : NSPanel
@property(strong) NSArray<NSView *> *finish;  // the shades and the tint, on top
@property(strong) HemotypePatternView *grain, *dither;
@property uint32_t ditherVersion;
@end
@implementation HemotypeSheet
@end

static HemotypeSheet *make_sheet(NSRect frame) {
    HemotypeSheet *p = [[HemotypeSheet alloc]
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
    p.animationBehavior = NSWindowAnimationBehaviorNone;  // it has its own fade
    p.sharingType = g_filmed ? NSWindowSharingReadOnly : NSWindowSharingNone;
    p.level = SHEET_LEVEL;
    p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                           NSWindowCollectionBehaviorStationary |
                           NSWindowCollectionBehaviorIgnoresCycle |
                           NSWindowCollectionBehaviorFullScreenAuxiliary;
    NSRect inside = NSMakeRect(0, 0, frame.size.width, frame.size.height);
    NSView *content = [[NSView alloc] initWithFrame:inside];
    content.wantsLayer = YES;
    p.grain = [[HemotypePatternView alloc] initWithFrame:inside];
    p.grain.pattern = g_pattern;
    [content addSubview:p.grain];
    p.dither = [[HemotypePatternView alloc] initWithFrame:inside];
    [content addSubview:p.dither];
    NSMutableArray<NSView *> *finish = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        NSView *v = backdrop_view(inside, @"hemotype finish");
        if (!v) break;
        if (i > 0) v.layer.compositingFilter = @"plusL";  // the channels add up
        [content addSubview:v];
        [finish addObject:v];
    }
    p.finish = finish;
    p.contentView = content;
    [p setFrame:frame display:YES];
    return p;
}

// How bright red, green and blue look, for turning color to gray.
static const float GRAY[3] = {0.2126f, 0.7152f, 0.0722f};

// Takes the color out and sets the shades and the tint, in one pass if possible. Each pass copies the whole
// screen, which is a cost to the graphics chip whenever something moves. The speckle and the dither lie under
// this, but they are gray, so taking the color out after them comes to the same.
static bool finish_sheet(HemotypeSheet *p, uint32_t drain) {
    if (p.finish.count != 3) return false;
    CGColorSpaceRef space = (p.screen ?: NSScreen.mainScreen).colorSpace.CGColorSpace;
    bool smooth = g_curve.length == 0, split = !smooth && drain < 100;
    float keep = 1 - MIN(drain, 100u) / 100.0f, mix[3][3];  // what each channel takes of red, green and blue
    for (int c = 0; c < 3; c++) for (int k = 0; k < 3; k++) mix[c][k] = (1 - keep) * GRAY[k] + (c == k ? keep : 0);
    for (int i = 0; i < 3; i++) {
        NSView *v = p.finish[i];
        v.hidden = i > 0 && !split;
        if (v.hidden) continue;
        Matrix m = {{[18] = 1}};
        if (smooth) {
            for (int c = 0; c < 3; c++) {
                for (int k = 0; k < 3; k++) m.m[5 * c + k] = g_tint[c] * (1 - g_tint[3]) * mix[c][k];
                m.m[5 * c + 4] = g_tint[c] * g_tint[3];
            }
        } else {
            for (int c = 0; c < 3; c++) for (int k = 0; k < 3; k++) m.m[5 * c + k] = mix[i][k];  // one channel alone, as a gray
        }
        id first = matrix_filter(m), last = smooth ? nil : shade_filter(split ? i : -1, space);
        if (!first || (!smooth && !last)) return false;
        v.layer.filters = last ? @[first, last] : @[first];
    }
    return true;
}

static bool adjust_sheet(HemotypeSheet *p, uint32_t drain, uint32_t grain, float mix) {
    @try {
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
        return finish_sheet(p, drain);
    } @catch (NSException *e) {
        (void)e;
        return false;
    }
}

void hemotype_film(bool shown) {
    if (shown == g_filmed) return;
    g_filmed = shown;
    for (NSPanel *p in g_panels) p.sharingType = shown ? NSWindowSharingReadOnly : NSWindowSharingNone;
}

// macOS can forget that a hidden window belongs on every workspace. Then it opens out of sight, on the one it was
// last on. Asking for the same behavior again does nothing, so this asks for another first.
void hemotype_rejoin(NSWindow *w) {
    NSWindowCollectionBehavior stays = w.collectionBehavior;
    w.collectionBehavior = NSWindowCollectionBehaviorDefault;
    w.collectionBehavior = stays;
}

// After a change of workspace, brings along any window that was left behind.
static void follow_workspace(void) {
    for (NSWindow *w in NSApp.windows) {
        if (w.visible && !w.onActiveSpace && w.collectionBehavior & NSWindowCollectionBehaviorCanJoinAllSpaces) {
            hemotype_rejoin(w);
            [w orderFrontRegardless];
        }
    }
}

// The sheet fades in and out, and from one tint to the next. Sheets on their way out stay until they can't be seen.
static const double FADE = 0.5;
static NSTimer *g_fader;
static double g_fade_start, g_alpha, g_alpha_from, g_alpha_to;
static float g_tint_from[4], g_tint_to[4];

static void stop_fade(void) {
    [g_fader invalidate];
    g_fader = nil;
}

static void close_panels(void) {
    stop_fade();
    g_alpha = 0;
    for (NSPanel *p in g_panels) [p orderOut:nil];
    [g_panels removeAllObjects];
}

bool hemotype_open(void) {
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
                    usingBlock:^(NSNotification *n) { (void)n; hemotype_push(EV_DISPLAYS, 0); }];
        [NSWorkspace.sharedWorkspace.notificationCenter
            addObserverForName:NSWorkspaceDidWakeNotification
                        object:nil queue:nil
                    usingBlock:^(NSNotification *n) { (void)n; hemotype_push(EV_DISPLAYS, 0); }];

        [NSWorkspace.sharedWorkspace.notificationCenter
            addObserverForName:NSWorkspaceActiveSpaceDidChangeNotification
                        object:nil queue:nil
                    usingBlock:^(NSNotification *n) { (void)n; follow_workspace(); }];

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
        if (ok) hemotype_menu_open();
        return ok;
    }
}

// macOS gives tooltips a fixed level, which would put the panel's own behind it.
static void raise_tooltips(void) {
    for (NSWindow *w in NSApp.windows) {
        if (w.level < PANEL_LEVEL && [w.className containsString:@"ToolTip"]) w.level = PANEL_LEVEL + 1;
    }
}

int32_t hemotype_poll(uint32_t ms) {
    @autoreleasepool {
        if (g_stop) return EV_QUIT;
        if (g_head == g_tail) {
            NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny
                                            untilDate:[NSDate dateWithTimeIntervalSinceNow:ms / 1000.0]
                                               inMode:NSDefaultRunLoopMode
                                              dequeue:YES];
            if (e) [NSApp sendEvent:e];
            [NSApp updateWindows];
            raise_tooltips();
        }
        if (g_stop) return EV_QUIT;
        g_value = 0;
        if (g_head == g_tail) return EV_NONE;
        Report r = g_queue[g_head++ % 64];
        g_value = r.value;
        return r.code;
    }
}

// The value that came with the code hemotype_poll last returned.
int32_t hemotype_value(void) { return g_value; }

// SIGALRM's default action ends the process, which works even if the event loop is stuck.
// macOS then drops the sheet by itself.
void hemotype_deadman(uint32_t seconds) { alarm(seconds); }

bool hemotype_load_grain(const uint8_t *rgba, size_t len, uint32_t side) {
    @autoreleasepool {
        if (side == 0 || len != (size_t)side * side * 4) return false;
        g_pattern = tile_pattern(rgba, side, 2);  // one speck per Retina pixel
        return g_pattern != nil;
    }
}

bool hemotype_load_dither(const uint8_t *rgba, size_t len, uint32_t side) {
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

static void step_fade(void) {
    double t = MIN(1, (CACurrentMediaTime() - g_fade_start) / FADE), part = t * t * (3 - 2 * t);
    g_alpha = g_alpha_from + (g_alpha_to - g_alpha_from) * part;
    bool tinting = memcmp(g_tint, g_tint_to, sizeof g_tint) != 0;
    for (int i = 0; i < 4; i++) g_tint[i] = t < 1 ? g_tint_from[i] + (g_tint_to[i] - g_tint_from[i]) * (float)part : g_tint_to[i];
    [CATransaction begin];
    CATransaction.disableActions = YES;  // or macOS would ease each step again
    for (NSPanel *p in g_panels) {
        p.alphaValue = g_alpha;
        if (tinting) finish_sheet((HemotypeSheet *)p, g_drain);
    }
    [CATransaction commit];
    if (t < 1) return;
    stop_fade();
    if (g_alpha_to == 0) close_panels();
}

// Heads for an opacity and for `g_tint_to`, from wherever they are now.
static void fade_to(double alpha) {
    stop_fade();
    g_fade_start = CACurrentMediaTime();
    g_alpha_from = g_alpha;
    g_alpha_to = alpha;
    memcpy(g_tint_from, g_tint, sizeof g_tint);
    g_fader = [NSTimer timerWithTimeInterval:1 / 120.0 repeats:YES block:^(NSTimer *t) { (void)t; step_fade(); }];
    [NSRunLoop.mainRunLoop addTimer:g_fader forMode:NSRunLoopCommonModes];  // menus and drags don't hold it up
}

bool hemotype_cover(uint32_t drain, uint32_t grain, float mix, const float *curve, size_t levels, const float *tint, size_t parts, bool fade) {
    @autoreleasepool {
        if (parts != 4) return false;
        bool bare = g_panels.count == 0;
        memcpy(g_tint_to, tint, sizeof g_tint_to);
        if (!fade || bare) memcpy(g_tint, tint, sizeof g_tint);  // there is no last tint to come from
        if (!fade) memcpy(g_tint_from, tint, sizeof g_tint_from);
        g_drain = drain;
        g_curve = [NSData dataWithBytes:curve length:levels * sizeof *curve];
        if (!g_panels || !g_pattern || (mix > 0 && !g_dither)) return false;
        // Sheets that still fit are adjusted in place: taking them down would flash color.
        if (!sheets_fit()) {
            double was = g_alpha;
            close_panels();
            g_alpha = was;
            for (NSScreen *screen in NSScreen.screens) [g_panels addObject:make_sheet(screen.frame)];
        }
        for (NSPanel *p in g_panels) {
            if (!adjust_sheet((HemotypeSheet *)p, drain, grain, mix)) { close_panels(); return false; }
            p.alphaValue = fade || g_fader ? g_alpha : 1;
            [p orderFrontRegardless];
        }
        if (fade) fade_to(1);
        else if (!g_fader) g_alpha = 1;
        return g_panels.count > 0;
    }
}

void hemotype_uncover(bool fade) {
    @autoreleasepool {
        if (!fade || g_panels.count == 0) { close_panels(); return; }
        memcpy(g_tint_to, g_tint, sizeof g_tint_to);
        fade_to(0);
    }
}
