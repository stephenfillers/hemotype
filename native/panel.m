// The menu bar drop and the panel under it. Controls show what Blood last sent through pulp_sync
// and report changes with pulp_push. Everything is drawn by hand as a gothic window at night: bone
// lines on oxblood black, with the looks as stained glass.
// Dragging is handled one event at a time, never in a nested
// loop, so the screen keeps up with the sliders.
#import "pulp.h"

static int32_t g_shown[V_COUNT];
static NSStatusItem *g_item;
static NSPanel *g_window;
static NSView *g_content;

static NSString *const LOOKS[] = {@"Bone", @"Plasma", @"Rust", @"Blood"};
// Each look's glass, lit from above: the top color, then the bottom.
static const int GLASS[][2] = {{0xF4ECDC, 0xB9AC94}, {0xF3BC62, 0xA8641C}, {0xDD6A2C, 0x7A2A0E}, {0xF0404A, 0x7E0A12}};
enum { WIDTH = 356, EDGE = 30, PEAK = 15 };
static CGFloat g_peak = WIDTH / 2.0;  // where the card's point sits, under the menu bar icon

static NSColor *rgb(int hex) {
    return [NSColor colorWithSRGBRed:(hex >> 16 & 255) / 255.0 green:(hex >> 8 & 255) / 255.0
                                blue:(hex & 255) / 255.0 alpha:1];
}
static NSColor *bone(CGFloat alpha) { return [rgb(0xEBDFCB) colorWithAlphaComponent:alpha]; }
static NSColor *night(void) { return rgb(0x12070A); }
static NSColor *blood(void) { return rgb(0xA30F19); }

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

// Pulp's mark: a drop drawn as an ogee arch, pierced like tracery. The piercing also makes it a
// pen nib.
static NSBezierPath *mark(NSRect r, bool pierced) {
    CGFloat x = NSMinX(r), y = NSMinY(r), w = NSWidth(r), h = NSHeight(r), mid = x + w / 2;
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(mid, y)];
    [p curveToPoint:NSMakePoint(x + w, y + h * 0.66)
      controlPoint1:NSMakePoint(mid + w * 0.05, y + h * 0.34)
      controlPoint2:NSMakePoint(x + w, y + h * 0.38)];
    [p curveToPoint:NSMakePoint(mid, y + h)
      controlPoint1:NSMakePoint(x + w, y + h * 0.86)
      controlPoint2:NSMakePoint(mid + w * 0.24, y + h * 0.95)];
    [p curveToPoint:NSMakePoint(x, y + h * 0.66)
      controlPoint1:NSMakePoint(mid - w * 0.24, y + h * 0.95)
      controlPoint2:NSMakePoint(x, y + h * 0.86)];
    [p curveToPoint:NSMakePoint(mid, y)
      controlPoint1:NSMakePoint(x, y + h * 0.38)
      controlPoint2:NSMakePoint(mid - w * 0.05, y + h * 0.34)];
    [p closePath];
    if (pierced) {
        [p appendBezierPath:lozenge(mid, y + h * 0.62, w * 0.30, h * 0.24)];
        [p appendBezierPathWithRect:NSMakeRect(mid - w * 0.035, y + h * 0.73, w * 0.07, h * 0.27)];
        p.windingRule = NSWindingRuleEvenOdd;
    }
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

static void rule(CGFloat x, CGFloat y, CGFloat w) {
    CGFloat mid = x + w / 2;
    for (int side = -1; side <= 1; side += 2) {
        // Each arm tapers to nothing, like a pen stroke.
        NSBezierPath *arm = [NSBezierPath bezierPath];
        [arm moveToPoint:NSMakePoint(mid + side * 15, y - 0.8)];
        [arm lineToPoint:NSMakePoint(mid + side * w / 2, y)];
        [arm lineToPoint:NSMakePoint(mid + side * 15, y + 0.8)];
        [bone(0.6) set];
        [arm fill];
        [lozenge(mid + side * 10, y, 4, 4) fill];
    }
    [blood() set];
    NSBezierPath *gem = lozenge(mid, y, 9, 11);
    [gem fill];
    stroke(gem, 1, bone(0.85));
}

// MARK: controls

@interface PulpControl : NSView
@property int key;
@property(copy) NSString *label;
- (int)shown;
- (void)report:(int)value;
@end
@implementation PulpControl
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
- (void)report:(int)value {
    g_shown[self.key] = value;
    pulp_push(EV_SET + self.key, value);
    self.superview.needsDisplay = YES;
    for (NSView *v in self.superview.subviews) v.needsDisplay = YES;
}
@end

@interface PulpTile : PulpControl
@property int look;
@end
@implementation PulpTile
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    bool picked = self.shown == self.look;
    CGFloat w = NSWidth(self.bounds);
    NSRect stone = NSMakeRect(3, 3, w - 6, 98);
    NSRect r = NSInsetRect(stone, 4, 0);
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
    [mark(NSMakeRect(mid - size * 0.19, eye - size * 0.34, size * 0.38, size * 0.66), false) fill];
    if (!picked) {
        [[night() colorWithAlphaComponent:0.58] set];
        NSRectFillUsingOperation(r, NSCompositingOperationSourceOver);
    }
    [NSGraphicsContext restoreGraphicsState];

    stroke(pane, 1, bone(picked ? 0.9 : 0.35));
    stroke(lancet(stone), picked ? 2 : 1, bone(picked ? 1 : 0.4));
    text(self.label, script(14), bone(picked ? 1 : 0.72), NSMakeRect(-6, 105, w + 12, 20), NSTextAlignmentCenter);
    if (picked) {
        [bone(1) set];
        [lozenge(w / 2, 131, 6, 7) fill];
    }
}
- (void)mouseDown:(NSEvent *)e { (void)e; [self report:self.look]; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityRadioButtonRole; }
- (id)accessibilityValue { return @(self.shown == self.look); }
- (BOOL)accessibilityPerformPress { [self report:self.look]; return YES; }
@end

@interface PulpSlider : PulpControl
@property int most;
@end
@implementation PulpSlider
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat w = NSWidth(self.bounds), run = w - 14, at = 7 + run * self.shown / self.most, y = 31;
    text(self.label, book(14), bone(1), NSMakeRect(0, 0, w - 34, 18), NSTextAlignmentLeft);
    text([NSString stringWithFormat:@"%d", self.shown], book(13), bone(0.75),
         NSMakeRect(w - 34, 0, 34, 18), NSTextAlignmentRight);
    [bone(0.35) set];
    NSRectFillUsingOperation(NSMakeRect(3, y - 0.5, w - 6, 1), NSCompositingOperationSourceOver);
    [lozenge(w - 3, y, 5, 5) fill];
    [bone(0.95) set];
    NSRectFill(NSMakeRect(3, y - 1, MAX(0, at - 3), 2));
    [lozenge(3, y, 5, 5) fill];
    NSBezierPath *gem = lozenge(at, y, 13, 20);
    stroke(gem, 5, night());
    [blood() set];
    [gem fill];
    stroke(gem, 1.4, bone(1));
}
- (void)follow:(NSEvent *)e {
    CGFloat x = [self convertPoint:e.locationInWindow fromView:nil].x;
    CGFloat part = (x - 7) / (NSWidth(self.bounds) - 14);
    int v = (int)lround(MAX(0, MIN(1, part)) * self.most);
    if (v != self.shown) [self report:v];
}
- (void)mouseDown:(NSEvent *)e { [self follow:e]; }
- (void)mouseDragged:(NSEvent *)e { [self follow:e]; }
- (void)nudge:(int)by {
    int v = MAX(0, MIN(self.most, self.shown + by));
    if (v != self.shown) [self report:v];
}
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilitySliderRole; }
- (id)accessibilityValue { return @(self.shown); }
- (id)accessibilityMinValue { return @0; }
- (id)accessibilityMaxValue { return @(self.most); }
- (BOOL)accessibilityPerformIncrement { [self nudge:5]; return YES; }
- (BOOL)accessibilityPerformDecrement { [self nudge:-5]; return YES; }
@end

@interface PulpSwitch : PulpControl
@end
@implementation PulpSwitch
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    bool on = self.shown != 0;
    CGFloat w = NSWidth(self.bounds), h = NSHeight(self.bounds), y = h / 2, left = w - 45, right = w - 1;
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

// A schedule choice: a start time, or the look for that part of the day.
@interface PulpPill : PulpControl
@end
@implementation PulpPill
- (bool)isTime { return self.key <= V_NIGHT_AT; }
- (NSString *)choice { return self.isTime ? clock_text(self.shown) : LOOKS[self.shown & 3]; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat w = NSWidth(self.bounds), h = NSHeight(self.bounds);
    bool live = g_shown[V_SCHEDULED];
    stroke(carved(NSInsetRect(self.bounds, 1, 1), 5), 1, bone(live ? 0.5 : 0.25));
    text(self.choice, book(13), bone(live ? 1 : 0.5), NSMakeRect(12, 0, w - 30, h), NSTextAlignmentLeft);
    [bone(live ? 0.8 : 0.4) set];
    [lozenge(w - 14, h / 2, 5, 8) fill];
}
- (void)choose:(NSMenuItem *)item { [self report:(int)item.tag]; }
- (void)openMenu {
    NSMenu *m = [NSMenu new];
    m.autoenablesItems = NO;
    m.font = book(14);
    m.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    int count = self.isTime ? 48 : 4;
    NSMenuItem *now = nil;
    for (int i = 0; i < count; i++) {
        int v = self.isTime ? i * 30 : i;
        NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:self.isTime ? clock_text(v) : LOOKS[i]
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

// "Keep this look" during the trial, and "Quit Pulp". `key` is the code to send.
@interface PulpButton : PulpControl
@property bool strong;
@end
@implementation PulpButton
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSBezierPath *edge = carved(NSInsetRect(self.bounds, 1, 1), 6);
    if (self.strong) { [blood() set]; [edge fill]; }
    stroke(edge, 1.2, bone(self.strong ? 1 : 0.55));
    text(self.label, book(14), bone(1), self.bounds, NSTextAlignmentCenter);
}
- (void)mouseUp:(NSEvent *)e {
    if (NSPointInRect([self convertPoint:e.locationInWindow fromView:nil], self.bounds)) pulp_push(self.key, 0);
}
- (void)mouseDown:(NSEvent *)e { (void)e; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityButtonRole; }
- (BOOL)accessibilityPerformPress { pulp_push(self.key, 0); return YES; }
@end

// MARK: the panel

@interface PulpPanelView : NSView
@property(strong) PulpButton *keep;
@end
@implementation PulpPanelView
- (BOOL)isFlipped { return YES; }

- (void)build {
    CGFloat in = WIDTH - 2 * EDGE, y = PEAK + 103;
    [self addSubview:[[PulpSwitch alloc] initWithFrame:NSMakeRect(WIDTH - EDGE - 46, PEAK + 35, 46, 24) key:V_ON label:@"Pulp"]];

    CGFloat tile = (in - 3 * 10) / 4;
    for (int i = 0; i < 4; i++) {
        PulpTile *t = [[PulpTile alloc] initWithFrame:NSMakeRect(EDGE + i * (tile + 10), y, tile, 138)
                                                  key:V_LOOK label:LOOKS[i]];
        t.look = i;
        [self addSubview:t];
    }
    y += 138 + 12;

    const struct { int key; NSString *name, *tip; int most; } sliders[] = {
        {V_GRAIN, @"Grain", @"The speckle of an e-ink screen", 100},
        {V_MATTE, @"Matte", @"Softens black to charcoal", 100},
        {V_WARMTH, @"Warmth", @"How much of the look's color to use", 100},
        {V_DRAIN, @"Drain color", @"100 is fully gray before the look's color is added", 100},
        {V_DIM, @"Dim", @"Darkens the picture without touching the backlight", 40},
    };
    CGFloat half = (in - 20) / 2;
    for (int i = 0; i < 5; i++) {
        bool wide = i == 4;
        NSRect r = NSMakeRect(EDGE + (i % 2 && !wide ? half + 20 : 0), y + (i / 2) * 52, wide ? in : half, 42);
        PulpSlider *s = [[PulpSlider alloc] initWithFrame:r key:sliders[i].key label:sliders[i].name];
        s.most = sliders[i].most;
        s.toolTip = sliders[i].tip;
        [self addSubview:s];
    }
    y += 3 * 52 + 18;

    PulpSwitch *shades = [[PulpSwitch alloc] initWithFrame:NSMakeRect(EDGE, y, in, 24) key:V_SHADES label:@"16 shades of gray"];
    shades.toolTip = @"Steps photos and gradients like an e-ink panel";
    [self addSubview:shades];
    y += 34;
    [self addSubview:[[PulpSwitch alloc] initWithFrame:NSMakeRect(EDGE, y, in, 24) key:V_SCHEDULED label:@"Change through the day"]];
    y += 34;
    NSString *parts[] = {@"Day", @"Evening", @"Night"};
    for (int i = 0; i < 3; i++) {
        [self addSubview:[[PulpPill alloc] initWithFrame:NSMakeRect(EDGE + 78, y, 102, 26) key:V_DAY_AT + i
                                                  label:[parts[i] stringByAppendingString:@" starts"]]];
        [self addSubview:[[PulpPill alloc] initWithFrame:NSMakeRect(EDGE + 188, y, in - 188, 26) key:V_DAY_LOOK + i
                                                  label:[parts[i] stringByAppendingString:@" look"]]];
        y += 32;
    }
    y += 14;
    self.keep = [[PulpButton alloc] initWithFrame:NSMakeRect(EDGE, y, in - 108, 32) key:EV_KEEP label:@"Keep this look"];
    self.keep.strong = true;
    [self addSubview:self.keep];
    [self addSubview:[[PulpButton alloc] initWithFrame:NSMakeRect(WIDTH - EDGE - 98, y, 98, 32) key:EV_QUIT label:@"Quit Pulp"]];
    [self setFrameSize:NSMakeSize(WIDTH, y + 32 + 28)];
}

// The card: a carved slab that rises to an ogee point under the menu bar icon.
- (NSBezierPath *)card {
    CGFloat w = WIDTH, h = NSHeight(self.bounds), x = g_peak, c = 9;
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(x, 0)];
    [p curveToPoint:NSMakePoint(x + 30, PEAK) controlPoint1:NSMakePoint(x + 3, 10) controlPoint2:NSMakePoint(x + 12, PEAK)];
    [p lineToPoint:NSMakePoint(w - c, PEAK)];
    [p lineToPoint:NSMakePoint(w, PEAK + c)];
    [p lineToPoint:NSMakePoint(w, h - c)];
    [p lineToPoint:NSMakePoint(w - c, h)];
    [p lineToPoint:NSMakePoint(c, h)];
    [p lineToPoint:NSMakePoint(0, h - c)];
    [p lineToPoint:NSMakePoint(0, PEAK + c)];
    [p lineToPoint:NSMakePoint(c, PEAK)];
    [p lineToPoint:NSMakePoint(x - 30, PEAK)];
    [p curveToPoint:NSMakePoint(x, 0) controlPoint1:NSMakePoint(x - 12, PEAK) controlPoint2:NSMakePoint(x - 3, 10)];
    [p closePath];
    return p;
}

- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSBezierPath *card = [self card];
    [night() set];
    [card fill];
    [[[NSGradient alloc] initWithStartingColor:rgb(0x35101A) endingColor:night()]
        drawInBezierPath:card relativeCenterPosition:NSMakePoint(0, -0.55)];
    stroke(card, 1.5, bone(0.55));
    NSRect inner = NSMakeRect(9.5, PEAK + 9.5, WIDTH - 19, NSHeight(self.bounds) - PEAK - 19);
    stroke(carved(inner, 12), 1, bone(0.4));
    [bone(0.7) set];
    for (int i = 0; i < 4; i++) {
        [lozenge(i & 1 ? NSMaxX(inner) - 2.5 : NSMinX(inner) + 2.5, i & 2 ? NSMaxY(inner) - 2.5 : NSMinY(inner) + 2.5, 5, 5) fill];
    }

    NSBezierPath *m = mark(NSMakeRect(EDGE + 8, PEAK + 23, 29, 48), true);
    if (g_shown[V_ON]) { [blood() set]; [m fill]; }
    stroke(m, 1.3, bone(1));
    text(@"Pulp", script(44), bone(1), NSMakeRect(60, PEAK + 11, WIDTH - 120, 52), NSTextAlignmentCenter);
    text(@"\u2303\u2325\u2318P for true color", slant(13), bone(0.78), NSMakeRect(60, PEAK + 66, WIDTH - 120, 18), NSTextAlignmentCenter);
    rule(EDGE, PEAK + 93, WIDTH - 2 * EDGE);

    NSString *parts[] = {@"Day", @"Evening", @"Night"};
    for (NSView *v in self.subviews) {
        int key = [v isKindOfClass:PulpControl.class] ? ((PulpControl *)v).key : -1;
        if ([v isKindOfClass:PulpPill.class] && key <= V_NIGHT_AT) {
            text(parts[key - V_DAY_AT], slant(15), bone(g_shown[V_SCHEDULED] ? 0.9 : 0.5),
                 NSMakeRect(EDGE, NSMinY(v.frame), 74, 26), NSTextAlignmentLeft);
        }
        if ([v isKindOfClass:PulpSwitch.class] && key == V_SHADES) rule(EDGE, NSMinY(v.frame) - 13, WIDTH - 2 * EDGE);
    }
    if (!g_shown[V_TRIAL]) {
        text(@"\u2303\u2325\u2318. to quit", slant(13), bone(0.78), self.keep.frame, NSTextAlignmentLeft);
    }
}

- (void)refresh {
    self.keep.hidden = g_shown[V_TRIAL] == 0;
    self.keep.label = [NSString stringWithFormat:@"Keep this look (%d)", g_shown[V_TRIAL]];
    self.needsDisplay = YES;
    for (NSView *v in self.subviews) v.needsDisplay = YES;
}
@end

NSView *pulp_panel_view(void) {
    if (!g_content) {
        PulpPanelView *v = [[PulpPanelView alloc] initWithFrame:NSMakeRect(0, 0, WIDTH, 100)];
        [v build];
        g_content = v;
    }
    return g_content;
}

@interface PulpWindow : NSPanel
@end
@implementation PulpWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (void)cancelOperation:(id)sender { (void)sender; [self orderOut:nil]; }
- (void)keyDown:(NSEvent *)e { if (e.keyCode == 53) [self orderOut:nil]; else [super keyDown:e]; }
@end

@interface PulpMenu : NSObject
@end
@implementation PulpMenu
- (void)clicked:(id)sender {
    (void)sender;
    if (g_window.visible) { [g_window orderOut:nil]; return; }
    NSView *view = pulp_panel_view();
    if (!g_window) {
        g_window = [[PulpWindow alloc] initWithContentRect:view.frame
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
    g_peak = MIN(MAX(NSMidX(b) - x, 42), WIDTH - 42);
    [g_window setFrameTopLeftPoint:NSMakePoint(x, NSMinY(b) - 1)];
    [(PulpPanelView *)view refresh];
    [g_window makeKeyAndOrderFront:nil];
    [g_window invalidateShadow];
}
@end

static NSImage *bar_icon(void) {
    bool on = g_shown[V_ON];
    NSImage *i = [NSImage imageWithSize:NSMakeSize(18, 20) flipped:YES drawingHandler:^BOOL(NSRect r) {
        (void)r;
        [NSColor.blackColor set];
        if (on) {
            [mark(NSMakeRect(3, 1, 12, 18), true) fill];
        } else {
            NSBezierPath *p = mark(NSMakeRect(3.75, 2, 10.5, 16.5), false);
            p.lineWidth = 1.2;
            [p stroke];
            [lozenge(9, 12.3, 3.2, 4.4) fill];
        }
        return YES;
    }];
    i.template = YES;
    return i;
}

void pulp_menu_open(void) {
    static PulpMenu *menu;
    menu = [PulpMenu new];
    g_item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    g_item.button.image = bar_icon();
    g_item.button.toolTip = @"Pulp";
    g_item.button.accessibilityLabel = @"Pulp";
    g_item.button.target = menu;
    g_item.button.action = @selector(clicked:);
    [g_item.button sendActionOn:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown];
    [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown
                                           handler:^(NSEvent *e) { (void)e; [g_window orderOut:nil]; }];
}

void pulp_sync(const int32_t *values, size_t n) {
    @autoreleasepool {
        if (n != V_COUNT) return;
        bool icon = g_shown[V_ON] != values[V_ON];
        memcpy(g_shown, values, sizeof g_shown);
        if (icon) g_item.button.image = bar_icon();
        if (g_window.visible) [(PulpPanelView *)g_content refresh];
    }
}
