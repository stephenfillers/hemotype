// The menu bar icon and the panel under it. Controls show what Blood last sent through hemotype_sync
// and report changes with hemotype_push. Dragging is handled one event at a time, never in a nested
// loop, so the screen keeps up with the sliders.
//
// Its look is a laboratory: lab.m draws the controls and scene.m the vials.
#import "hemotype.h"
#import "logo.h"
#import "lab.h"
#import "scene.h"

static int32_t g_shown[V_COUNT];
static NSStatusItem *g_item;
static NSPanel *g_window;
static NSView *g_content;

static NSString *const LOOKS[] = {@"Saline", @"Plasma", @"Iodine", @"Venous"};
static NSString *const HOURS[] = {@"Dawn", @"Dusk", @"Night"};
enum { WIDTH = 356, EDGE = 28 };
// From the top: the card's edge, the floor the vials stand on, and the end of the picture. Its tiles cover the vials and their names.
enum { LAB_TOP = 8, LAB_FLOOR = LAB_TOP + 222, LAB_END = LAB_FLOOR + 44, LAB_TILE = LAB_FLOOR - 178 };

// MARK: controls

@interface HemotypeControl : NSView
@property int key;
@property(copy) NSString *label;
- (int)shown;
- (void)report:(int)value;
- (void)refresh;  // the panel's: shows the new values everywhere
@end

// The color of switches and sliders, gray while the look is off.
static NSColor *accent(void) { return g_shown[V_ON] ? lab_fluid(g_shown[V_LOOK]) : rgb(0x9AA2A8); }
// Unlimited shades leave nothing to dither.
static bool dithers(void) { return g_shown[V_SHADES] && g_shown[V_DITHER]; }

@implementation HemotypeControl
- (instancetype)initWithFrame:(NSRect)f key:(int)key label:(NSString *)label {
    if ((self = [super initWithFrame:f])) {
        _key = key;
        _label = [label copy];
        self.accessibilityElement = YES;
        self.accessibilityLabel = label;
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { (void)e; return YES; }
- (int)shown { return g_shown[self.key]; }
- (void)refresh { self.needsDisplay = YES; }
- (void)report:(int)value {
    g_shown[self.key] = value;
    hemotype_push(EV_SET + self.key, value);
    if ([self.superview respondsToSelector:@selector(refresh)]) [(HemotypeControl *)self.superview refresh];
}
@end

static bool g_rendered;  // whether this Mac can draw the 3D vials

// A vial's motion: how far it leans, how steeply its liquid stands, and how fast both change.
typedef struct { double lean, leaning, slope, sloping, ripple, stir; } Motion;

// How each liquid moves: how fast it swings back, how soon it rests, and how easily it ripples.
// Saline is lively, venous blood thick and slow.
static const struct { double swing, rest, ripple; } LIQUID[] = {{190, 1.0, 0.021}, {150, 1.5, 0.016}, {135, 1.8, 0.014}, {80, 3.4, 0.006}};

// Moves a vial on by `step` seconds. It rocks on its base like a stiff spring; the liquid is a slower
// one, thrown about by the rocking, and breaks into ripples as it goes.
static void move_vial(Motion *m, int look, double step) {
    const double part = 1.0 / 480;
    for (; step > 0; step -= part) {
        double dt = MIN(step, part), pull = -420 * m->lean - 7.5 * m->leaning;
        m->leaning += pull * dt;
        m->lean += m->leaning * dt;
        // Liquid stays level while the glass leans, and lags behind when it jerks.
        m->sloping += (-LIQUID[look].swing * (m->slope - 0.9 * m->lean) - LIQUID[look].rest * m->sloping - 1.5 * pull) * dt;
        m->slope = MAX(-0.55, MIN(0.55, m->slope + m->sloping * dt));
        m->ripple += (LIQUID[look].ripple * MIN(fabs(m->sloping), 4) - 1.5 * m->ripple) * dt;
        m->stir += (0.5 + 1.6 * MIN(fabs(m->sloping), 4)) * dt;
    }
}

// The picture of the vials. It moves only while the panel is open.
@interface HemotypeScene : NSView
- (void)shake:(int)vial by:(double)push;
@end
@implementation HemotypeScene {
    Motion _motion[4];
    float _lit[4];
    NSTimer *_clock;
    CFTimeInterval _last, _time;
}
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
- (bool)calm { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }
- (void)follow {
    self.needsDisplay = YES;
    if (_clock || !self.window.visible || self.calm) return;
    _last = CACurrentMediaTime();
    _clock = [NSTimer timerWithTimeInterval:1.0 / 60 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:_clock forMode:NSRunLoopCommonModes];
}
- (void)shake:(int)vial by:(double)push {
    if (self.calm) return;
    Motion *m = &_motion[vial & 3];
    m->leaning = MAX(-2.2, MIN(2.2, m->leaning + push));
    [self follow];
}
- (void)tick {
    if (!self.window.visible || self.calm) { [_clock invalidate]; _clock = nil; }
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CFTimeInterval now = CACurrentMediaTime(), step = _clock ? MIN(now - _last, 0.1) : 0;
    _last = now;
    _time += step;
    Scene s = {.width = NSWidth(self.bounds), .height = NSHeight(self.bounds), .floor = LAB_FLOOR - LAB_TOP,
               .pitch = (WIDTH - 2 * EDGE - 3 * 10) / 4.0 + 10, .samples = _clock ? 2 : 3, .time = 3 + _time, .spread = 1};
    for (int i = 0; i < 4; i++) {
        float want = g_shown[V_ON] && g_shown[V_LOOK] == i;
        // The lamps fade over, like gas catching.
        _lit[i] = _clock ? want + (_lit[i] - want) * exp(-step * 6) : want;
        s.lit[i] = _lit[i];
        if (_clock) move_vial(&_motion[i], i, step); else _motion[i] = (Motion){.stir = _motion[i].stir};
        s.tilt[i] = _motion[i].lean;
        s.stir[i] = 5 + _motion[i].stir;
        s.slope[i] = _motion[i].slope;
        s.ripple[i] = MIN(_motion[i].ripple, 0.02);
    }
    CGImageRef image = scene_render(s, self.window.backingScaleFactor ?: 2);
    g_rendered = image != NULL;
    if (!image) { [self title]; return; }
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *here = [NSAffineTransform transform];
    [here translateXBy:-NSMinX(self.frame) yBy:-NSMinY(self.frame)];
    NSBezierPath *card = lab_card(self.superview.bounds.size, LAB_TOP);
    [card transformUsingAffineTransform:here];
    [card addClip];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(card.bounds, 1, 1) xRadius:23 yRadius:23] addClip];  // inside the rim
    [[[NSImage alloc] initWithCGImage:image size:self.bounds.size] drawInRect:self.bounds fromRect:NSZeroRect
        operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    [NSGraphicsContext restoreGraphicsState];
    CGImageRelease(image);
    [self title];
}
- (void)title {
    lab_text(@"Hemotype", lab_font(17, NSFontWeightSemibold), lab_ink(0.95), NSMakeRect(EDGE - 4, 16, 200, 24), NSTextAlignmentLeft);
}
@end

@interface HemotypeTile : HemotypeControl
@property int look;
@end
@implementation HemotypeTile {
    bool _near;  // the pointer is over it
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *a in self.trackingAreas) [self removeTrackingArea:a];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:self.bounds
        options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways owner:self userInfo:nil]];
}
- (void)shake:(double)push {
    for (NSView *v in self.superview.subviews) {
        if ([v isKindOfClass:HemotypeScene.class]) [(HemotypeScene *)v shake:self.look by:push];
    }
}
// The pointer knocks the vial the way it is going.
- (void)mouseEntered:(NSEvent *)e {
    _near = true;
    self.needsDisplay = YES;
    bool left = [self convertPoint:e.locationInWindow fromView:nil].x < NSMidX(self.bounds);
    [self shake:left ? 1.8 : -1.8];
}
- (void)mouseMoved:(NSEvent *)e { [self shake:MAX(-0.35, MIN(0.35, e.deltaX * 0.03))]; }
- (void)mouseExited:(NSEvent *)e { (void)e; _near = false; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    bool picked = self.shown == self.look;
    if (!g_rendered) lab_plain_vial(NSMakeRect(8, 12, NSWidth(self.bounds) - 16, 156), self.look, picked && g_shown[V_ON]);
    lab_name(NSMakeRect(0, NSHeight(self.bounds) - 24, NSWidth(self.bounds), 22), self.label, picked, _near);
}
- (void)mouseDown:(NSEvent *)e { (void)e; [self report:self.look]; [self shake:1.2]; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityRadioButtonRole; }
- (id)accessibilityValue { return @(self.shown == self.look); }
- (BOOL)accessibilityPerformPress { [self report:self.look]; return YES; }
@end

@interface HemotypeSlider : HemotypeControl
@property int least, most;
@end
// Where a slider's track starts, after its label, and how long it is.
enum { TRACK = 106, RUN = 150 };

@implementation HemotypeSlider
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat w = NSWidth(self.bounds), y = NSHeight(self.bounds) / 2, end = TRACK + RUN;
    CGFloat at = TRACK + 7 + (RUN - 14) * (self.shown - self.least) / (self.most - self.least);
    bool dither = self.key == V_DOT || self.key == V_STRENGTH;
    bool live = !dither || dithers();
    NSString *value = [NSString stringWithFormat:self.key == V_DOT ? @"%d px" : @"%d%%", self.shown];
    lab_text(self.label, lab_font(13, NSFontWeightRegular), lab_ink(live ? 0.95 : 0.35), NSMakeRect(0, 0, TRACK - 4, 2 * y), NSTextAlignmentLeft);
    lab_text(value, lab_font(12, NSFontWeightRegular), lab_ink(live ? 0.6 : 0.3), NSMakeRect(end, 0, w - end, 2 * y), NSTextAlignmentRight);
    lab_track(TRACK, end, at, y, accent(), live);
}
- (void)follow:(NSEvent *)e {
    CGFloat x = [self convertPoint:e.locationInWindow fromView:nil].x;
    CGFloat part = (x - TRACK - 7) / (RUN - 14);
    int v = self.least + (int)lround(MAX(0, MIN(1, part)) * (self.most - self.least));
    if (v != self.shown) [self report:v];
}
- (void)mouseDown:(NSEvent *)e { [self follow:e]; }
- (void)mouseDragged:(NSEvent *)e { [self follow:e]; }
- (void)nudge:(int)by {
    int v = MAX(self.least, MIN(self.most, self.shown + by));
    if (v != self.shown) [self report:v];
}
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilitySliderRole; }
- (id)accessibilityValue { return @(self.shown); }
- (id)accessibilityMinValue { return @(self.least); }
- (id)accessibilityMaxValue { return @(self.most); }
- (BOOL)accessibilityPerformIncrement { [self nudge:self.most > 10 ? 5 : 1]; return YES; }
- (BOOL)accessibilityPerformDecrement { [self nudge:self.most > 10 ? -5 : -1]; return YES; }
@end

@interface HemotypeSwitch : HemotypeControl
@end
@implementation HemotypeSwitch
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat w = NSWidth(self.bounds), h = NSHeight(self.bounds);
    if (self.key != V_ON) lab_text(self.label, lab_font(13, NSFontWeightRegular), lab_ink(0.95), NSMakeRect(0, 0, w - 54, h), NSTextAlignmentLeft);
    lab_switch(NSMakeRect(w - 38, h / 2 - 11, 38, 22), self.shown != 0, accent());
}
- (void)mouseDown:(NSEvent *)e { (void)e; [self report:!self.shown]; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityCheckBoxRole; }
- (id)accessibilityValue { return @(self.shown != 0); }
- (BOOL)accessibilityPerformPress { [self report:!self.shown]; return YES; }
@end

static NSString *clock_text(int minute) {
    int h = minute / 60;
    return [NSString stringWithFormat:@"%d:%02d %@", h % 12 ? h % 12 : 12, minute % 60, h < 12 ? @"am" : @"pm"];
}

// A choice from a menu: a start time, a look, the number of shades or a dither pattern.
@interface HemotypePill : HemotypeControl
@end
@implementation HemotypePill
- (bool)isSchedule { return self.key >= V_DAY_AT && self.key <= V_NIGHT_LOOK; }
// The value of the menu's line `i`, or -1 past the end.
- (int)valueAt:(int)i {
    static const int SHADES[] = {0, 16, 8, 4, 2};
    if (self.key == V_SHADES) return i < 5 ? SHADES[i] : -1;
    if (self.key == V_DITHER) return i < 4 ? i : -1;
    if (self.key <= V_NIGHT_AT) return i < 48 ? i * 30 : -1;
    return i < 4 ? i : -1;
}
- (NSString *)nameOf:(int)v {
    static NSString *const PATTERNS[] = {@"None", @"Dots", @"Woven", @"Engraved lines"};
    if (self.key == V_SHADES) {
        if (v == 0) return @"Unlimited";
        if (v == 16) return @"16, like e-ink";
        return v == 2 ? @"2, pure ink" : [NSString stringWithFormat:@"%d", v];
    }
    if (self.key == V_DITHER) return PATTERNS[v & 3];
    return self.key <= V_NIGHT_AT ? clock_text(v) : LOOKS[v & 3];
}
- (NSString *)choice { return [self nameOf:self.shown]; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    lab_field(self.bounds, self.choice, self.key != V_DITHER || g_shown[V_SHADES]);
}
- (void)choose:(NSMenuItem *)item { [self report:(int)item.tag]; }
- (void)openMenu {
    NSMenu *m = [NSMenu new];
    m.autoenablesItems = NO;
    m.font = lab_font(13, NSFontWeightRegular);
    m.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    NSMenuItem *now = nil;
    for (int i = 0, v; (v = [self valueAt:i]) >= 0; i++) {
        NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:[self nameOf:v]
                                                    action:@selector(choose:) keyEquivalent:@""];
        it.target = self;
        it.tag = v;
        if (v == self.shown) { it.state = NSControlStateValueOn; now = it; }
        [m addItem:it];
    }
    [m popUpMenuPositioningItem:now atLocation:NSMakePoint(0, 0) inView:self];
}
- (void)mouseDown:(NSEvent *)e { (void)e; [self openMenu]; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityPopUpButtonRole; }
- (id)accessibilityValue { return self.choice; }
- (BOOL)accessibilityPerformPress { [self openMenu]; return YES; }
@end

// "Keep this look" during the trial, and "Quit". `key` is the code to send.
@interface HemotypeButton : HemotypeControl
@property bool strong;
@end
@implementation HemotypeButton
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    lab_button(self.bounds, self.label, self.strong);
}
- (void)mouseUp:(NSEvent *)e {
    if (NSPointInRect([self convertPoint:e.locationInWindow fromView:nil], self.bounds)) hemotype_push(self.key, 0);
}
- (void)mouseDown:(NSEvent *)e { (void)e; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityButtonRole; }
- (BOOL)accessibilityPerformPress { hemotype_push(self.key, 0); return YES; }
@end

// MARK: the panel

@interface HemotypePanelView : NSView
@property(strong) HemotypeButton *keep, *quit;
@property CGFloat slidersTop, menusTop, hoursTop, rowsTop;
@end
@implementation HemotypePanelView
- (BOOL)isFlipped { return YES; }

// Adds a slider row at `y` and returns where the next row goes.
- (CGFloat)addSlider:(int)key name:(NSString *)name tip:(NSString *)tip from:(int)least to:(int)most at:(CGFloat)y {
    HemotypeSlider *s = [[HemotypeSlider alloc] initWithFrame:NSMakeRect(EDGE, y, WIDTH - 2 * EDGE, 28) key:key label:name];
    s.least = least;
    s.most = most;
    s.toolTip = tip;
    [self addSubview:s];
    return y + 31;
}

- (void)build {
    const CGFloat high = LAB_END - LAB_TILE - 8;
    CGFloat in = WIDTH - 2 * EDGE, y = LAB_TILE;
    [self addSubview:[[HemotypeScene alloc] initWithFrame:NSMakeRect(4, LAB_TOP, WIDTH - 8, LAB_END - LAB_TOP)]];
    [self addSubview:[[HemotypeSwitch alloc] initWithFrame:NSMakeRect(WIDTH - EDGE - 46, LAB_TOP + 16, 46, 24) key:V_ON label:@"Hemotype"]];

    CGFloat tile = (in - 3 * 10) / 4;
    for (int i = 0; i < 4; i++) {
        HemotypeTile *t = [[HemotypeTile alloc] initWithFrame:NSMakeRect(EDGE + i * (tile + 10), y, tile, high)
                                                  key:V_LOOK label:LOOKS[i]];
        t.look = i;
        [self addSubview:t];
    }
    y += high + 10;
    self.slidersTop = y;
    y += 10;

    const struct { int key; NSString *name, *tip; int most; } sliders[] = {
        {V_GRAIN, @"Speckle", @"Fine random specks over the picture. Dithering keeps white pages nearly clear of them", 100},
        {V_MATTE, @"Soften blacks", @"Fades pure black to charcoal, like printed ink", 100},
        {V_DRAIN, @"Remove color", @"Takes the original color out of your screen. At 100% everything is gray before the tint goes on", 100},
        {V_WARMTH, @"Tint strength", @"How strongly the chosen vial's color stains the screen. At 0% it is plain gray paper", 100},
        {V_DIM, @"Darken", @"Dims the picture without changing your display's brightness", 40},
    };
    for (int i = 0; i < 5; i++) y = [self addSlider:sliders[i].key name:sliders[i].name tip:sliders[i].tip from:0 to:sliders[i].most at:y];
    y += 28;
    const struct { int key; NSString *name, *tip; } menus[] = {
        {V_SHADES, @"Shades of gray", @"How many tones the screen may use. Real e-ink has 16"},
        {V_DITHER, @"Dithering", @"Mixes dots of two shades to suggest the ones in between. Shows most with fewer shades"},
    };
    self.menusTop = y;
    for (int i = 0; i < 2; i++) {
        HemotypePill *p = [[HemotypePill alloc] initWithFrame:NSMakeRect(EDGE + TRACK, y, in - TRACK, 26) key:menus[i].key label:menus[i].name];
        p.toolTip = menus[i].tip;
        [self addSubview:p];
        y += 33;
    }
    y = [self addSlider:V_STRENGTH name:@"Dither strength" tip:@"How boldly the pattern shows. Black text on white stays clean" from:0 to:100 at:y];
    y = [self addSlider:V_DOT name:@"Dither size" tip:@"How big the dots or lines are" from:1 to:8 at:y];
    y += 17;
    self.hoursTop = y;
    y += 12;
    [self addSubview:[[HemotypeSwitch alloc] initWithFrame:NSMakeRect(EDGE, y, in, 24) key:V_SCHEDULED label:@"Change look by time of day"]];
    y += 34;
    self.rowsTop = y;
    for (int i = 0; i < 3; i++) {
        [self addSubview:[[HemotypePill alloc] initWithFrame:NSMakeRect(EDGE + 78, y, 102, 26) key:V_DAY_AT + i
                                                  label:[HOURS[i] stringByAppendingString:@" starts at"]]];
        [self addSubview:[[HemotypePill alloc] initWithFrame:NSMakeRect(EDGE + 188, y, in - 188, 26) key:V_DAY_LOOK + i
                                                  label:[HOURS[i] stringByAppendingString:@" look"]]];
        y += 32;
    }
    self.keep = [[HemotypeButton alloc] initWithFrame:NSMakeRect(EDGE, 0, in - 84, 32) key:EV_KEEP label:@"Keep this look"];
    self.keep.strong = true;
    [self addSubview:self.keep];
    self.quit = [[HemotypeButton alloc] initWithFrame:NSMakeRect(WIDTH - EDGE - 74, 0, 74, 32) key:EV_QUIT label:@"Quit"];
    [self addSubview:self.quit];
    [self fit];
}

// The schedule's times only take up room while the schedule is on.
- (void)fit {
    bool open = g_shown[V_SCHEDULED] != 0;
    CGFloat y = self.rowsTop + (open ? 3 * 32 : 0) + 18, height = y + 32 + 18;
    for (NSView *v in self.subviews) if ([v isKindOfClass:HemotypePill.class] && ((HemotypePill *)v).isSchedule) v.hidden = !open;
    [self.keep setFrameOrigin:NSMakePoint(NSMinX(self.keep.frame), y)];
    [self.quit setFrameOrigin:NSMakePoint(NSMinX(self.quit.frame), y)];
    if (height == NSHeight(self.frame)) return;
    if (!g_window || self.window != g_window) { [self setFrameSize:NSMakeSize(WIDTH, height)]; return; }
    NSRect f = g_window.frame;
    [g_window setFrame:NSMakeRect(NSMinX(f), NSMaxY(f) - height, WIDTH, height) display:YES];
    [g_window invalidateShadow];
}

- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSBezierPath *card = lab_card(self.bounds.size, LAB_TOP);
    lab_case(card);
    lab_rim(card);
    lab_group(WIDTH, self.slidersTop, self.menusTop - 21);
    lab_group(WIDTH, self.menusTop - 11, self.hoursTop - 10);
    lab_group(WIDTH, self.hoursTop, NSMinY(self.keep.frame) - 12);
    NSFont *f = lab_font(13, NSFontWeightRegular);
    NSString *menus[] = {@"Shades of gray", @"Dithering"};
    for (int i = 0; i < 2; i++) lab_text(menus[i], f, lab_ink(0.95), NSMakeRect(EDGE, self.menusTop + i * 33, TRACK, 26), NSTextAlignmentLeft);
    for (int i = 0; g_shown[V_SCHEDULED] && i < 3; i++) {
        lab_text(HOURS[i], f, lab_ink(0.95), NSMakeRect(EDGE, self.rowsTop + i * 32, 74, 26), NSTextAlignmentLeft);
    }
    if (!g_shown[V_TRIAL]) {
        lab_text(@"\u2303\u2325\u2318P turns it on or off", lab_font(12, NSFontWeightRegular), lab_ink(0.6), self.keep.frame, NSTextAlignmentLeft);
    }
}

- (void)refresh {
    [self fit];
    self.keep.hidden = g_shown[V_TRIAL] == 0;
    self.keep.label = [NSString stringWithFormat:@"Keep this look (%d)", g_shown[V_TRIAL]];
    self.needsDisplay = YES;
    for (NSView *v in self.subviews) {
        if ([v isKindOfClass:HemotypeScene.class]) [(HemotypeScene *)v follow]; else v.needsDisplay = YES;
    }
}
@end

NSView *hemotype_panel_view(void) {
    if (!g_content) {
        HemotypePanelView *v = [[HemotypePanelView alloc] initWithFrame:NSMakeRect(0, 0, WIDTH, 100)];
        [v build];
        g_content = v;
    }
    return g_content;
}

@interface HemotypeWindow : NSPanel
@end
@implementation HemotypeWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (void)cancelOperation:(id)sender { (void)sender; [self orderOut:nil]; }
- (void)keyDown:(NSEvent *)e { if (e.keyCode == 53) [self orderOut:nil]; else [super keyDown:e]; }
@end

@interface HemotypeMenu : NSObject
@end
@implementation HemotypeMenu
- (void)clicked:(id)sender {
    (void)sender;
    if (g_window.visible) { [g_window orderOut:nil]; return; }
    NSView *view = hemotype_panel_view();
    if (!g_window) {
        g_window = [[HemotypeWindow alloc] initWithContentRect:view.frame
                                                 styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                   backing:NSBackingStoreBuffered defer:NO];
        g_window.releasedWhenClosed = NO;
        g_window.opaque = NO;
        g_window.backgroundColor = NSColor.clearColor;
        g_window.hasShadow = YES;
        g_window.hidesOnDeactivate = NO;
        g_window.level = PANEL_LEVEL;
        g_window.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
        g_window.contentView = view;
    }
    NSWindow *bar = g_item.button.window;
    NSRect b = bar.frame, room = (bar.screen ?: NSScreen.mainScreen).visibleFrame;
    CGFloat x = MIN(MAX(NSMidX(b) - WIDTH / 2.0, NSMinX(room) + 8), NSMaxX(room) - WIDTH - 8);
    [(HemotypePanelView *)view refresh];
    [g_window setFrameTopLeftPoint:NSMakePoint(x, NSMinY(b) - 1)];
    [g_window makeKeyAndOrderFront:nil];
    [(HemotypePanelView *)view refresh];  // now that it shows, the vials can move
    [g_window invalidateShadow];
}
@end

static NSImage *bar_icon(void) {
    bool on = g_shown[V_ON];
    NSImage *i = [NSImage imageWithSize:NSMakeSize(18, 20) flipped:YES drawingHandler:^BOOL(NSRect r) {
        (void)r;
        draw_bar_logo(on);
        return YES;
    }];
    i.template = YES;
    return i;
}

void hemotype_menu_open(void) {
    static HemotypeMenu *menu;
    menu = [HemotypeMenu new];
    g_item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    g_item.button.image = bar_icon();
    g_item.button.toolTip = @"Hemotype";
    g_item.button.accessibilityLabel = @"Hemotype";
    g_item.button.target = menu;
    g_item.button.action = @selector(clicked:);
    [g_item.button sendActionOn:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown];
    [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown
                                           handler:^(NSEvent *e) { (void)e; [g_window orderOut:nil]; }];
}

void hemotype_sync(const int32_t *values, size_t n) {
    @autoreleasepool {
        if (n != V_COUNT) return;
        bool icon = g_shown[V_ON] != values[V_ON];
        memcpy(g_shown, values, sizeof g_shown);
        if (icon) g_item.button.image = bar_icon();
        if (g_window.visible) [(HemotypePanelView *)g_content refresh];
    }
}
