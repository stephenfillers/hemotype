// The menu bar icon and the panel under it. Controls show what Blood last sent through hemotype_sync
// and report changes with hemotype_push. Dragging is handled one event at a time, never in a nested
// loop, so the screen keeps up with the sliders.
//
// There are two styles. In the laboratory (lab.m, scene.m) the looks are vials; in the gothic one they
// are stained-glass windows, drawn here. The controls are the same.
#import "hemotype.h"
#import "logo.h"
#import "lab.h"
#import "scene.h"
#include "title.h"

static int32_t g_shown[V_COUNT];
static NSStatusItem *g_item;
static NSPanel *g_window;
static NSView *g_content;

static NSString *const LOOKS[] = {@"Saline", @"Plasma", @"Iodine", @"Venous"};
// Each look's glass, lit from above: the top color, then the bottom.
static const int GLASS[][2] = {{0xF4ECDC, 0xB9AC94}, {0xF3BC62, 0xA8641C}, {0xDD6A2C, 0x7A2A0E}, {0xF0404A, 0x7E0A12}};
static NSString *const HOURS[] = {@"Dawn", @"Dusk", @"Night"};
enum { WIDTH = 356, EDGE = 28, PEAK = 20 };
// The laboratory style, from the top: the card's edge, the floor the vials stand on, and the end of
// the picture. Its tiles cover the vials and their names.
enum { LAB_TOP = 8, LAB_FLOOR = LAB_TOP + 222, LAB_END = LAB_FLOOR + 44, LAB_TILE = LAB_FLOOR - 178 };
static CGFloat g_peak = WIDTH / 2.0;  // where the card's point sits, under the menu bar icon

static NSColor *bone(CGFloat alpha) { return [rgb(0xEBDFCB) colorWithAlphaComponent:alpha]; }
static NSColor *gold(CGFloat alpha) { return [rgb(0xCDA862) colorWithAlphaComponent:alpha]; }
static NSColor *night(void) { return rgb(0x0B0914); }
static NSColor *blood(void) { return rgb(0xB01020); }

static NSFont *font(NSString *name, CGFloat size) {
    return [NSFont fontWithName:name size:size] ?: [NSFont fontWithName:@"Baskerville" size:size]
        ?: [NSFont systemFontOfSize:size];
}
static NSFont *script(CGFloat size) { return font(@"Luminari-Regular", size); }
static NSFont *book(CGFloat size) { return font(@"HoeflerText-Regular", size); }
static NSFont *slant(CGFloat size) { return font(@"HoeflerText-Italic", size); }

static void text(NSString *s, NSFont *font, NSColor *color, NSRect r, NSTextAlignment align) {
    NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
    p.alignment = align;
    p.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *look = @{NSFontAttributeName: font, NSForegroundColorAttributeName: color,
                           NSParagraphStyleAttributeName: p};
    CGFloat h = [s sizeWithAttributes:look].height;
    [s drawInRect:NSMakeRect(r.origin.x, r.origin.y + (r.size.height - h) / 2, r.size.width, h)
        withAttributes:look];
}

// Shapes, all in flipped coordinates.

static NSBezierPath *lozenge(CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(x, y - h / 2)];
    [p lineToPoint:NSMakePoint(x + w / 2, y)];
    [p lineToPoint:NSMakePoint(x, y + h / 2)];
    [p lineToPoint:NSMakePoint(x - w / 2, y)];
    [p closePath];
    return p;
}

// A pointed window: two arcs, each centered on the opposite side.
static NSBezierPath *lancet(NSRect r) {
    CGFloat x = NSMinX(r), y = NSMinY(r), w = NSWidth(r), spring = y + w * 0.866;
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(x, NSMaxY(r))];
    for (int i = 0; i <= 16; i++) {
        double a = M_PI / 3 * i / 16;
        [p lineToPoint:NSMakePoint(x + w - w * cos(a), spring - w * sin(a))];
    }
    for (int i = 15; i >= 0; i--) {
        double a = M_PI / 3 * i / 16;
        [p lineToPoint:NSMakePoint(x + w * cos(a), spring - w * sin(a))];
    }
    [p lineToPoint:NSMakePoint(NSMaxX(r), NSMaxY(r))];
    [p closePath];
    return p;
}

// A frame whose corners are bitten inwards, like a carved panel.
static NSBezierPath *carved(NSRect r, CGFloat bite) {
    CGFloat a = NSMinX(r), b = NSMinY(r), c = NSMaxX(r), d = NSMaxY(r), k = bite * 0.45;
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(a + bite, b)];
    [p lineToPoint:NSMakePoint(c - bite, b)];
    [p curveToPoint:NSMakePoint(c, b + bite) controlPoint1:NSMakePoint(c - bite, b + bite - k) controlPoint2:NSMakePoint(c - bite + k, b + bite)];
    [p lineToPoint:NSMakePoint(c, d - bite)];
    [p curveToPoint:NSMakePoint(c - bite, d) controlPoint1:NSMakePoint(c - bite + k, d - bite) controlPoint2:NSMakePoint(c - bite, d - bite + k)];
    [p lineToPoint:NSMakePoint(a + bite, d)];
    [p curveToPoint:NSMakePoint(a, d - bite) controlPoint1:NSMakePoint(a + bite, d - bite + k) controlPoint2:NSMakePoint(a + bite - k, d - bite)];
    [p lineToPoint:NSMakePoint(a, b + bite)];
    [p curveToPoint:NSMakePoint(a + bite, b) controlPoint1:NSMakePoint(a + bite - k, b + bite) controlPoint2:NSMakePoint(a + bite, b + bite - k)];
    [p closePath];
    return p;
}

static void stroke(NSBezierPath *p, CGFloat width, NSColor *color) {
    p.lineWidth = width;
    [color set];
    [p stroke];
}

// A section heading between two tapering pen strokes.
static void heading(NSString *s, CGFloat x, CGFloat y, CGFloat w) {
    NSFont *f = script(15);
    CGFloat half = [s sizeWithAttributes:@{NSFontAttributeName: f}].width / 2 + 12, mid = x + w / 2;
    text(s, f, gold(1), NSMakeRect(x, y - 11, w, 22), NSTextAlignmentCenter);
    for (int side = -1; side <= 1; side += 2) {
        NSBezierPath *arm = [NSBezierPath bezierPath];
        [arm moveToPoint:NSMakePoint(mid + side * half, y - 0.8)];
        [arm lineToPoint:NSMakePoint(mid + side * w / 2, y)];
        [arm lineToPoint:NSMakePoint(mid + side * half, y + 0.8)];
        [gold(0.6) set];
        [arm fill];
        [lozenge(mid + side * half, y, 5, 6) fill];
    }
}

// A curled leaf growing from (x, y); `side` is the way it leans.
static NSBezierPath *leaf(CGFloat x, CGFloat y, CGFloat side, CGFloat size) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(x, y + size * 0.5)];
    [p curveToPoint:NSMakePoint(x + side * size, y - size * 0.7)
      controlPoint1:NSMakePoint(x + side * size * 0.7, y + size * 0.5)
      controlPoint2:NSMakePoint(x + side * size * 1.25, y)];
    [p curveToPoint:NSMakePoint(x, y - size * 0.35)
      controlPoint1:NSMakePoint(x + side * size * 0.75, y - size * 0.25)
      controlPoint2:NSMakePoint(x + side * size * 0.4, y - size * 0.1)];
    [p closePath];
    return p;
}

// The flower on top of a spire, its foot at (x, y).
static void finial(CGFloat x, CGFloat y, CGFloat size) {
    NSBezierPath *p = lozenge(x, y - size * 1.5, size * 0.7, size * 1.5);
    [p appendBezierPath:leaf(x, y - size * 0.5, 1, size * 0.75)];
    [p appendBezierPath:leaf(x, y - size * 0.5, -1, size * 0.75)];
    [gold(1) set];
    [p fill];
}

static NSBezierPath *title(const TitleStep *step, size_t count, CGFloat x, CGFloat baseline, CGFloat size) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    CGFloat k = size / 100;
    NSPoint now = {0, 0};
    for (size_t i = 0; i < count; i++) {
        NSPoint a[3];
        for (int j = 0; j < 3; j++) a[j] = NSMakePoint(x + step[i].at[2 * j] * k, baseline + step[i].at[2 * j + 1] * k);
        switch (step[i].kind) {
            case kCGPathElementMoveToPoint: [p moveToPoint:a[0]]; now = a[0]; break;
            case kCGPathElementAddLineToPoint: [p lineToPoint:a[0]]; now = a[0]; break;
            case kCGPathElementAddQuadCurveToPoint:
                [p curveToPoint:a[1]
                  controlPoint1:NSMakePoint(now.x + (a[0].x - now.x) * 2 / 3, now.y + (a[0].y - now.y) * 2 / 3)
                  controlPoint2:NSMakePoint(a[1].x + (a[0].x - a[1].x) * 2 / 3, a[1].y + (a[0].y - a[1].y) * 2 / 3)];
                now = a[1];
                break;
            case kCGPathElementAddCurveToPoint: [p curveToPoint:a[2] controlPoint1:a[0] controlPoint2:a[1]]; now = a[2]; break;
            default: [p closePath];
        }
    }
    return p;
}

// MARK: controls

@interface HemotypeControl : NSView
@property int key;
@property(copy) NSString *label;
- (int)shown;
- (void)report:(int)value;
- (void)refresh;  // the panel's: shows the new values everywhere
@end
// The accent in the laboratory style, gray while the look is off.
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
               .pitch = (WIDTH - 2 * EDGE - 3 * 10) / 4.0 + 10, .drained = g_shown[V_ON] ? g_shown[V_DRAIN] / 100.0 : 0, .samples = _clock ? 2 : 3, .time = 3 + _time, .spread = 1};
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
    if (!lab_style()) return;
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
    if (lab_style()) { 
        if (!g_rendered) lab_plain_vial(NSMakeRect(8, 12, NSWidth(self.bounds) - 16, 156), self.look, picked && g_shown[V_ON]);
        lab_name(NSMakeRect(0, NSHeight(self.bounds) - 24, NSWidth(self.bounds), 22), self.label, picked, _near);
        return;
    }
    CGFloat w = NSWidth(self.bounds);

    NSRect frame = NSMakeRect(3, 3, w - 6, 98);
    [night() set];
    [lancet(frame) fill];
    NSRect r = NSInsetRect(frame, 4, 0);
    r.origin.y += 7;
    r.size.height -= 11;
    NSBezierPath *pane = lancet(r);

    [NSGraphicsContext saveGraphicsState];
    [pane addClip];
    [[[NSGradient alloc] initWithStartingColor:rgb(GLASS[self.look][0]) endingColor:rgb(GLASS[self.look][1])]
        drawInRect:r angle:90];
    // Lead: a diamond lattice over the whole pane, with a round light in the point.
    NSBezierPath *lead = [NSBezierPath bezierPath];
    CGFloat step = NSWidth(r) / 3, mid = NSMidX(r), eye = NSMinY(r) + NSWidth(r) * 0.56;
    for (int i = -12; i < 12; i++) {
        CGFloat x = NSMinX(r) + i * step;
        [lead moveToPoint:NSMakePoint(x, NSMinY(r))];
        [lead lineToPoint:NSMakePoint(x + NSHeight(r) * 0.62, NSMaxY(r))];
        [lead moveToPoint:NSMakePoint(NSMaxX(r) - i * step, NSMinY(r))];
        [lead lineToPoint:NSMakePoint(NSMaxX(r) - i * step - NSHeight(r) * 0.62, NSMaxY(r))];
    }
    stroke(lead, 1.1, [night() colorWithAlphaComponent:0.62]);
    CGFloat size = NSWidth(r) * 0.44;
    NSBezierPath *light = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(mid - size / 2, eye - size / 2, size, size)];
    [rgb(GLASS[self.look][0]) set];
    [light fill];
    stroke(light, 1.6, night());
    [night() set];
    [lozenge(mid, eye, size * 0.34, size * 0.6) fill];
    // Cusps, the points of stone that give the arch its three lobes.
    CGFloat spring = NSMinY(r) + NSWidth(r) * 0.9;
    for (int side = -1; side <= 1; side += 2) {
        CGFloat x = mid + side * NSWidth(r) / 2;
        NSBezierPath *cusp = [NSBezierPath bezierPath];
        [cusp moveToPoint:NSMakePoint(x, spring - 15)];
        [cusp curveToPoint:NSMakePoint(x - side * 11, spring) controlPoint1:NSMakePoint(x - side, spring - 6) controlPoint2:NSMakePoint(x - side * 5, spring - 1)];
        [cusp curveToPoint:NSMakePoint(x, spring + 13) controlPoint1:NSMakePoint(x - side * 5, spring + 1) controlPoint2:NSMakePoint(x - side, spring + 5)];
        [cusp closePath];
        [rgb(0x3A3850) set];
        [cusp fill];
        stroke(cusp, 1, bone(0.8));
    }
    if (!picked) {
        [[night() colorWithAlphaComponent:0.74] set];
        NSRectFillUsingOperation(r, NSCompositingOperationSourceOver);
    }
    [NSGraphicsContext restoreGraphicsState];

    stroke(pane, 1, picked ? gold(1) : bone(0.3));
    stroke(lancet(frame), picked ? 2 : 1, picked ? gold(1) : bone(0.35));
    text(self.label, script(14), bone(picked ? 1 : 0.75), NSMakeRect(-6, 106, w + 12, 20), NSTextAlignmentCenter);
    if (picked) {
        [gold(1) set];
        [lozenge(w / 2, 132, 6, 7) fill];
    }
}
- (void)mouseDown:(NSEvent *)e { (void)e; [self report:self.look]; if (lab_style()) [self shake:1.2]; }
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
    CGFloat fade = live ? 1 : 0.45;
    NSString *value = [NSString stringWithFormat:self.key == V_DOT ? @"%d px" : @"%d%%", self.shown];
    if (lab_style()) {
        lab_text(self.label, lab_font(13, NSFontWeightRegular), lab_ink(live ? 0.95 : 0.35), NSMakeRect(0, 0, TRACK - 4, 2 * y), NSTextAlignmentLeft);
        lab_text(value, lab_font(12, NSFontWeightRegular), lab_ink(live ? 0.6 : 0.3), NSMakeRect(end, 0, w - end, 2 * y), NSTextAlignmentRight);
        lab_track(TRACK, end, at, y, accent(), live);
        return;
    }
    text(self.label, book(14), bone(fade), NSMakeRect(0, 0, TRACK - 6, 2 * y), NSTextAlignmentLeft);
    text(value, book(13), bone(0.8 * fade),
         NSMakeRect(end, 0, w - end, 2 * y), NSTextAlignmentRight);
    [bone(0.35 * fade) set];
    NSRectFillUsingOperation(NSMakeRect(TRACK + 3, y - 0.5, RUN - 6, 1), NSCompositingOperationSourceOver);
    [lozenge(end - 3, y, 5, 5) fill];
    [bone(0.95 * fade) set];
    NSRectFillUsingOperation(NSMakeRect(TRACK + 3, y - 1, at - TRACK - 3, 2), NSCompositingOperationSourceOver);
    [lozenge(TRACK + 3, y, 5, 5) fill];
    NSBezierPath *gem = lozenge(at, y, 12, 19);
    stroke(gem, 5, night());
    [(live ? blood() : night()) set];
    [gem fill];
    stroke(gem, 1.4, bone(fade));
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
    bool on = self.shown != 0;
    CGFloat w = NSWidth(self.bounds), h = NSHeight(self.bounds), y = h / 2, left = w - 45, right = w - 1;
    if (lab_style()) {
        if (self.key != V_ON) lab_text(self.label, lab_font(13, NSFontWeightRegular), lab_ink(0.95), NSMakeRect(0, 0, w - 54, h), NSTextAlignmentLeft);
        lab_switch(NSMakeRect(right - 37, y - 11, 38, 22), on, accent());
        return;
    }
    if (self.key != V_ON) text(self.label, book(14), bone(1), NSMakeRect(0, 0, w - 54, h), NSTextAlignmentLeft);
    NSBezierPath *bar = [NSBezierPath bezierPath];
    [bar moveToPoint:NSMakePoint(left, y)];
    [bar lineToPoint:NSMakePoint(left + 9, y - 9)];
    [bar lineToPoint:NSMakePoint(right - 9, y - 9)];
    [bar lineToPoint:NSMakePoint(right, y)];
    [bar lineToPoint:NSMakePoint(right - 9, y + 9)];
    [bar lineToPoint:NSMakePoint(left + 9, y + 9)];
    [bar closePath];
    if (on) { [blood() set]; [bar fill]; }
    stroke(bar, 1.2, bone(on ? 1 : 0.5));
    NSBezierPath *gem = lozenge(on ? right - 11 : left + 11, y, 13, 13);
    if (on) { [bone(1) set]; [gem fill]; } else stroke(gem, 1.2, bone(0.7));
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

// A choice from a menu: a start time, a look, the number of shades, a dither pattern, or the style.
@interface HemotypePill : HemotypeControl
@end
@implementation HemotypePill
- (bool)isSchedule { return self.key >= V_DAY_AT && self.key <= V_NIGHT_LOOK; }
// The value of the menu's line `i`, or -1 past the end.
- (int)valueAt:(int)i {
    static const int SHADES[] = {0, 16, 8, 4, 2};
    if (self.key == V_SHADES) return i < 5 ? SHADES[i] : -1;
    if (self.key == V_DITHER) return i < 4 ? i : -1;
    if (self.key == V_STYLE) return i < 2 ? i : -1;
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
    if (self.key == V_STYLE) return v ? @"Gothic" : @"Laboratory";
    return self.key <= V_NIGHT_AT ? clock_text(v) : LOOKS[v & 3];
}
- (NSString *)choice { return [self nameOf:self.shown]; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat w = NSWidth(self.bounds), h = NSHeight(self.bounds);
    bool live = self.key != V_DITHER || g_shown[V_SHADES];
    if (lab_style()) { lab_field(self.bounds, self.choice, live); return; }
    stroke(carved(NSInsetRect(self.bounds, 1, 1), 5), 1, bone(live ? 0.5 : 0.25));
    text(self.choice, book(13), bone(live ? 1 : 0.5), NSMakeRect(12, 0, w - 30, h), NSTextAlignmentLeft);
    [bone(live ? 0.8 : 0.4) set];
    [lozenge(w - 14, h / 2, 5, 8) fill];
}
- (void)choose:(NSMenuItem *)item { [self report:(int)item.tag]; }
- (void)openMenu {
    NSMenu *m = [NSMenu new];
    m.autoenablesItems = NO;
    m.font = lab_style() ? lab_font(13, NSFontWeightRegular) : book(14);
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
    if (lab_style()) { lab_button(self.bounds, self.label, self.strong); return; }
    NSBezierPath *edge = carved(NSInsetRect(self.bounds, 1, 1), 6);
    if (self.strong) { [blood() set]; [edge fill]; }
    stroke(edge, 1.2, bone(self.strong ? 1 : 0.55));
    text(self.label, book(14), bone(1), self.bounds, NSTextAlignmentCenter);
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
@property CGFloat slidersTop, menusTop, styleTop, hoursTop, rowsTop;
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
    const bool lab = lab_style();
    const CGFloat high = lab ? LAB_END - LAB_TILE - 8 : 138;
    CGFloat in = WIDTH - 2 * EDGE, y = lab ? LAB_TILE : PEAK + 98;
    if (lab) [self addSubview:[[HemotypeScene alloc] initWithFrame:NSMakeRect(4, LAB_TOP, WIDTH - 8, LAB_END - LAB_TOP)]];
    [self addSubview:[[HemotypeSwitch alloc] initWithFrame:NSMakeRect(WIDTH - EDGE - 46, lab ? LAB_TOP + 16 : PEAK + 34, 46, 24) key:V_ON label:@"Hemotype"]];

    CGFloat tile = (in - 3 * 10) / 4;
    for (int i = 0; i < 4; i++) {
        HemotypeTile *t = [[HemotypeTile alloc] initWithFrame:NSMakeRect(EDGE + i * (tile + 10), y, tile, high)
                                                  key:V_LOOK label:LOOKS[i]];
        t.look = i;
        [self addSubview:t];
    }
    y += lab ? high + 10 : high + 16;
    self.slidersTop = y;
    y += lab ? 10 : 20;

    const struct { int key; NSString *name, *tip; int most; } sliders[] = {
        {V_GRAIN, @"Speckle", @"Fine random specks over the picture. Dithering keeps white pages nearly clear of them", 100},
        {V_MATTE, @"Soften blacks", @"Fades pure black to charcoal, like printed ink", 100},
        {V_DRAIN, @"Remove color", @"Takes the original color out of your screen. At 100% everything is gray before the tint goes on", 100},
        {V_WARMTH, @"Tint strength", @"How strongly the chosen window's color stains the screen. At 0% it is plain gray paper", 100},
        {V_DIM, @"Darken", @"Dims the picture without changing your display's brightness", 40},
    };
    for (int i = 0; i < 5; i++) y = [self addSlider:sliders[i].key name:sliders[i].name tip:sliders[i].tip from:0 to:sliders[i].most at:y];
    y += lab ? 28 : 2;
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
    // The style belongs with the schedule in the laboratory, and above its heading in the gothic one.
    y += lab ? 17 : 2;
    self.hoursTop = y;
    self.styleTop = y += lab ? 11 : 0;
    HemotypePill *style = [[HemotypePill alloc] initWithFrame:NSMakeRect(EDGE + TRACK, y, in - TRACK, 26) key:V_STYLE label:@"Panel style"];
    style.toolTip = @"How this panel looks. It doesn't change your screen";
    [self addSubview:style];
    y += lab ? 36 : 48;
    if (!lab) { self.hoursTop = y; y += 20; }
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
    CGFloat y = self.rowsTop + (open ? 3 * 32 : 0) + (lab_style() ? 18 : 12), height = y + 32 + (lab_style() ? 18 : 24);
    for (NSView *v in self.subviews) if ([v isKindOfClass:HemotypePill.class] && ((HemotypePill *)v).isSchedule) v.hidden = !open;
    [self.keep setFrameOrigin:NSMakePoint(NSMinX(self.keep.frame), y)];
    [self.quit setFrameOrigin:NSMakePoint(NSMinX(self.quit.frame), y)];
    if (height == NSHeight(self.frame)) return;
    if (!g_window || self.window != g_window) { [self setFrameSize:NSMakeSize(WIDTH, height)]; return; }
    NSRect f = g_window.frame;
    [g_window setFrame:NSMakeRect(NSMinX(f), NSMaxY(f) - height, WIDTH, height) display:YES];
    [g_window invalidateShadow];
}

// The card: a slab that rises to a point under the menu bar icon.
- (NSBezierPath *)card {
    CGFloat w = WIDTH, h = NSHeight(self.bounds), x = g_peak, c = 9;
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(x, 9)];
    [p curveToPoint:NSMakePoint(x + 34, PEAK) controlPoint1:NSMakePoint(x + 3, 16) controlPoint2:NSMakePoint(x + 16, PEAK)];
    [p lineToPoint:NSMakePoint(w - 4, PEAK)];
    [p lineToPoint:NSMakePoint(w - 4, h - c)];
    [p lineToPoint:NSMakePoint(w - 4 - c, h)];
    [p lineToPoint:NSMakePoint(4 + c, h)];
    [p lineToPoint:NSMakePoint(4, h - c)];
    [p lineToPoint:NSMakePoint(4, PEAK)];
    [p lineToPoint:NSMakePoint(x - 34, PEAK)];
    [p curveToPoint:NSMakePoint(x, 9) controlPoint1:NSMakePoint(x - 16, PEAK) controlPoint2:NSMakePoint(x - 3, 16)];
    [p closePath];
    return p;
}

- (void)drawLab {
    lab_drained(g_shown[V_ON] ? g_shown[V_DRAIN] / 100.0 : 0);
    NSBezierPath *card = lab_card(self.bounds.size, LAB_TOP);
    lab_case(card);
    lab_rim(card);
    lab_group(WIDTH, self.slidersTop, self.menusTop - 21);
    lab_group(WIDTH, self.menusTop - 11, self.hoursTop - 10);
    lab_group(WIDTH, self.hoursTop, NSMinY(self.keep.frame) - 12);
    NSFont *f = lab_font(13, NSFontWeightRegular);
    NSString *menus[] = {@"Shades of gray", @"Dithering"};
    lab_text(@"Panel style", f, lab_ink(0.95), NSMakeRect(EDGE, self.styleTop, TRACK, 26), NSTextAlignmentLeft);
    for (int i = 0; i < 2; i++) lab_text(menus[i], f, lab_ink(0.95), NSMakeRect(EDGE, self.menusTop + i * 33, TRACK, 26), NSTextAlignmentLeft);
    for (int i = 0; g_shown[V_SCHEDULED] && i < 3; i++) {
        lab_text(HOURS[i], f, lab_ink(0.95), NSMakeRect(EDGE, self.rowsTop + i * 32, 74, 26), NSTextAlignmentLeft);
    }
    if (!g_shown[V_TRIAL]) {
        lab_text(@"\u2303\u2325\u2318P turns it on or off", lab_font(12, NSFontWeightRegular), lab_ink(0.6), self.keep.frame, NSTextAlignmentLeft);
    }
}

- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    if (lab_style()) { [self drawLab]; return; }
    NSBezierPath *card = [self card];
    [night() set];
    [card fill];
    [[[NSGradient alloc] initWithStartingColor:rgb(0x281A3E) endingColor:night()]
        drawInBezierPath:card relativeCenterPosition:NSMakePoint(0, -0.55)];
    stroke(card, 1.5, gold(0.75));
    finial(g_peak, 11, 4.5);

    draw_logo(NSMakeRect(EDGE, PEAK + 17, 41, 58), g_shown[V_ON]);
    // The title, its first letter in red as a scribe would have it.
    CGFloat left = EDGE + 53, size = 188 * 100.0 / TITLE_WIDTH, line = PEAK + 46 + size * 0.35;
    // Once color is drained from the screen the red would only look dim, so the letter turns bone too.
    [(g_shown[V_ON] && g_shown[V_DRAIN] > 50 ? bone(1) : rgb(0xE0303C)) set];
    [title(TITLE_INITIAL, sizeof TITLE_INITIAL / sizeof *TITLE_INITIAL, left, line, size) fill];
    [bone(1) set];
    [title(TITLE_REST, sizeof TITLE_REST / sizeof *TITLE_REST, left, line, size) fill];

    // The chosen window is the lit one: its color spills onto the wall around it.
    for (NSView *v in self.subviews) {
        if (![v isKindOfClass:HemotypeTile.class] || ((HemotypeTile *)v).look != g_shown[V_LOOK]) continue;
        NSColor *light = rgb(GLASS[g_shown[V_LOOK] & 3][0]);
        NSPoint mid = NSMakePoint(NSMidX(v.frame), NSMinY(v.frame) + 54);
        NSGradient *glow = [[NSGradient alloc] initWithColorsAndLocations:
            [light colorWithAlphaComponent:0.62], 0.0, [light colorWithAlphaComponent:0.40], 0.45,
            [light colorWithAlphaComponent:0.12], 0.75, [light colorWithAlphaComponent:0], 1.0, nil];
        [NSGraphicsContext saveGraphicsState];
        [[NSBezierPath bezierPathWithRect:NSInsetRect(self.bounds, 5, PEAK + 1)] addClip];
        NSAffineTransform *tall = [NSAffineTransform transform];
        [tall translateXBy:mid.x yBy:mid.y];
        [tall scaleXBy:0.78 yBy:1];
        [tall concat];
        [glow drawFromCenter:NSZeroPoint radius:0 toCenter:NSZeroPoint radius:82 options:0];
        [NSGraphicsContext restoreGraphicsState];
    }

    CGFloat in = WIDTH - 2 * EDGE;
    heading(@"Alchemy", EDGE, self.slidersTop, in);
    heading(@"Book of Hours", EDGE, self.hoursTop, in);
    NSString *menus[] = {@"Shades of gray", @"Dithering"};
    text(@"Panel style", book(14), bone(1), NSMakeRect(EDGE, self.styleTop, TRACK, 26), NSTextAlignmentLeft);
    for (int i = 0; i < 2; i++) text(menus[i], book(14), bone(1), NSMakeRect(EDGE, self.menusTop + i * 33, TRACK, 26), NSTextAlignmentLeft);
    for (int i = 0; g_shown[V_SCHEDULED] && i < 3; i++) {
        text(HOURS[i], book(14), bone(1), NSMakeRect(EDGE, self.rowsTop + i * 32, 74, 26), NSTextAlignmentLeft);
    }
    if (!g_shown[V_TRIAL]) {
        text(@"\u2303\u2325\u2318P turns it on or off", slant(13), bone(0.8), self.keep.frame, NSTextAlignmentLeft);
    }
}

// Lays everything out again, for the other style.
- (void)rebuild {
    for (NSView *v in self.subviews.copy) [v removeFromSuperview];
    [self build];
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
        // Just under the sheet, so the panel gets the same look as everything else.
        g_window.level = NSPopUpMenuWindowLevel;
        g_window.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
        g_window.contentView = view;
    }
    NSWindow *bar = g_item.button.window;
    NSRect b = bar.frame, room = (bar.screen ?: NSScreen.mainScreen).visibleFrame;
    CGFloat x = MIN(MAX(NSMidX(b) - WIDTH / 2.0, NSMinX(room) + 8), NSMaxX(room) - WIDTH - 8);
    g_peak = MIN(MAX(NSMidX(b) - x, 48), WIDTH - 48);
    [(HemotypePanelView *)view refresh];
    [g_window setFrameTopLeftPoint:NSMakePoint(x, NSMinY(b) - 1)];
    [g_window makeKeyAndOrderFront:nil];
    if (lab_style()) [(HemotypePanelView *)view refresh];  // now that it shows, the vials can move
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
        // Only here, never while a control is still handling the click that asked for it.
        bool lab = values[V_STYLE] == 0, other = lab != lab_style();
        lab_use(lab);
        if (other && g_content) [(HemotypePanelView *)g_content rebuild];
        if (icon) g_item.button.image = bar_icon();
        if (g_window.visible) [(HemotypePanelView *)g_content refresh];
    }
}
