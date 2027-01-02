// The menu bar icon and the panel under it. Controls show what Blood last sent through hemotype_sync
// and report changes with hemotype_push. Dragging is handled one event at a time, never in a nested
// loop, so the screen keeps up with the sliders.
//
// Its look is a laboratory: lab.m draws the controls and scene.m the vials.
#import <dlfcn.h>
#import "hemotype.h"
#import "logo.h"
#import "keys.h"
#import "lab.h"
#import "scene.h"
#import "sound.h"
#import <ServiceManagement/ServiceManagement.h>
#import <QuartzCore/QuartzCore.h>

static int32_t g_shown[V_COUNT];
static NSStatusItem *g_item;
static NSPanel *g_window, *g_case_window;
static NSView *g_content, *g_case;
static bool g_case_open, g_case_left;  // whether it is out, and on which side
static int g_place = 3;       // the place on the shelf that was picked last
static int g_carried = -1;    // the vial in the user's hand

static NSString *const HOURS[] = {@"Dawn", @"Dusk", @"Night"};
enum { WIDTH = 392, EDGE = 28 };
// From the top: the card's edge, the floor the vials stand on, and the end of the picture. Its tiles cover the vials and their names.
enum { LAB_TOP = 22, LAB_FLOOR = LAB_TOP + 230, LAB_END = LAB_FLOOR + 44, LAB_TILE = LAB_FLOOR - 178 };

// The case is a drawer that runs on rails under the panel. From the top: a rail, three rows of slots with
// a name under each, the label of the look that is on, and the other rail. Its front plate is on the side
// away from the panel, and TUCK of it stays under the panel's face. It must be smaller than the panel, to hide there.
enum { CASE_WIDTH = WIDTH - 8, RAIL = 12, FRONT = 16, TUCK = 4, CASE_TOP = RAIL + 9, CASE_ROW = 172, CASE_ABOVE = 5, CASE_BELOW = 13, CASE_FOAM = CASE_ABOVE + 3 * CASE_ROW + CASE_BELOW, CASE_STEP = 84,
       CASE_LABEL = CASE_TOP + CASE_FOAM + 9, LABEL_HEIGHT = 104, CASE_HEIGHT = CASE_LABEL + LABEL_HEIGHT + 9 + RAIL };
enum { CASE_DROP = LAB_TOP + 22 };  // how far below the panel's top it is: in the middle, clear of the round corners when shut
static const int SLOTS[VIAL_COUNT] = {0, 11, 6, 1, 2, 4, 3, 5, 10, 9, 8, 7};
// Where the first tile starts, so that the four are centered.
enum { CASE_EDGE = (CASE_WIDTH - 4 * CASE_STEP) / 2 };

static int vial_at(int i) { return MAX(0, MIN(VIAL_COUNT - 1, i)); }
static NSColor *fluid(int look) { return rgb(VIALS[vial_at(look)].accent); }
// The place on the shelf where a vial stands, or -1 if it's in the case.
static int place_of(int look) {
    for (int i = 0; i < 4; i++) if (g_shown[V_SHELF + i] == look) return i;
    return -1;
}
static bool is_lit(int look) { return g_shown[V_ON] && g_shown[V_LOOK] == look; }
static void refresh_all(void);
static void place_hand(void);
static bool case_out(void);
static bool calm(void);
static void play(Sound s, double loud) { if (g_shown[V_SOUNDS]) sound_play(s, loud); }
static void fit_case(void);
static void toggle_case(void);
static void grab_case(NSEvent *e), pull_case(NSEvent *e), release_case(NSEvent *e);

// MARK: controls

@interface HemotypeControl : NSView
@property int key;
@property double at;  // how far a moving part has come on its way to `goal`, from 0 to 1
@property(copy) NSString *label;
- (int)shown;
- (void)report:(int)value;
- (double)goal;
- (double)moved;
@end

// The color of switches and sliders, gray while the look is off.
static NSColor *accent(void) { return g_shown[V_ON] ? fluid(g_shown[V_LOOK]) : rgb(0x9AA2A8); }
// Unlimited shades leave nothing to dither.
static bool dithers(void) { return g_shown[V_SHADES] && g_shown[V_DITHER]; }

@implementation HemotypeControl { NSTimer *_mover; CFTimeInterval _then; }
- (double)goal { return 0; }
// Where the moving part is now. It starts a move if it isn't where it belongs.
- (double)moved {
    if (self.at < 0 || calm()) self.at = self.goal;  // the first time it is there already
    if (self.at == self.goal || _mover) return self.at;
    _then = CACurrentMediaTime();
    __weak HemotypeControl *me = self;
    _mover = [NSTimer timerWithTimeInterval:1 / 120.0 repeats:YES block:^(NSTimer *t) {
        HemotypeControl *c = me;
        if (!c) { [t invalidate]; return; }
        [c move];
    }];
    [NSRunLoop.mainRunLoop addTimer:_mover forMode:NSRunLoopCommonModes];
    return self.at;
}
- (void)move {
    CFTimeInterval now = CACurrentMediaTime();
    self.at += (self.goal - self.at) * (1 - exp(-(now - _then) * 26));
    _then = now;
    if (fabs(self.at - self.goal) < 0.01) {
        self.at = self.goal;
        [_mover invalidate];
        _mover = nil;
    }
    self.needsDisplay = YES;
}
- (instancetype)initWithFrame:(NSRect)f key:(int)key label:(NSString *)label {
    if ((self = [super initWithFrame:f])) {
        _key = key;
        _at = -1;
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
    hemotype_push(EV_SET + self.key, value);
    refresh_all();
}
@end

static bool g_rendered = true;  // whether this Mac can draw the 3D vials

// A vial's motion: how far it leans, how steeply its liquid stands, how high it is off its base, and how
// fast those change. It belongs to the vial, so it carries on wherever the vial goes.
typedef struct { double lean, leaning, slope, sloping, ripple, stir, lift, falling; float lit, wake; } Motion;
static Motion g_motion[VIAL_COUNT];

static bool calm(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }

// How bright a vial's liquid should be. While Hemotype is on they all show their color, as if lit from behind, and the
// one under the pointer wakes up. Only the one in use glows, which is `lit`. The case holds many, so it is dimmer.
static bool is_near(int look);
static float wake_of(int look) {
    if (!g_shown[V_ON]) return 0;
    if (is_lit(look)) return 1;
    return is_near(look) || look == g_carried ? 0.85 : place_of(look) >= 0 ? 0.48 : 0.32;
}

// Moves a vial on by `step` seconds. It rocks on its base like a stiff spring; the liquid is a slower
// one, thrown about by the rocking, and breaks into ripples as it goes.
static void move_vial(int look, double step) {
    Motion *m = &g_motion[look];
    const Vial *v = &VIALS[look];
    const double part = 1.0 / 480;
    // The lamps fade over, like gas catching.
    m->lit = is_lit(look) + (m->lit - is_lit(look)) * exp(-step * 6);
    float wake = wake_of(look);
    m->wake = wake + (m->wake - wake) * exp(-step * 9);
    if (fabsf(m->wake - wake) < 0.004) m->wake = wake;  // a vial at rest is traced again whenever this changes
    for (; step > 0; step -= part) {
        double dt = MIN(step, part), pull = -420 * m->lean - 7.5 * m->leaning;
        if (look == g_carried) pull = -90 * m->lean - 7.5 * m->leaning;  // held by the cap, it swings wider
        m->leaning += pull * dt;
        double was = m->lean;
        m->lean += m->leaning * dt;
        // It is heard as it rocks back onto its base, if the pointer is still there: passing over the shelf is silent.
        if (was * m->lean < 0 && is_near(look) && look != g_carried && m->lift <= 0 && fabs(m->leaning) > 0.3) play(SOUND_ROCK, 0.3 * fabs(m->leaning));
        if (look == g_carried && fabs(m->lean) > 0.35) { m->lean = copysign(0.35, m->lean); m->leaning = 0; }
        if (m->lift > 0 || m->falling > 0) {
            m->falling -= 16 * dt;
            m->lift += m->falling * dt;
            if (m->lift <= 0) {  // it lands, bounces a little, and the liquid takes the shock
                if (m->falling < -0.8) play(SOUND_CLINK, -m->falling / 2.3);
                m->sloping += (look & 1 ? 1 : -1) * m->falling * 2.2;
                m->lift = 0;
                m->falling = m->falling < -0.8 ? -0.28 * m->falling : 0;
            }
        }
        // Liquid stays level while the glass leans, and lags behind when it jerks.
        m->sloping += (-v->swing * (m->slope - 0.9 * m->lean) - v->rest * m->sloping - 1.5 * pull) * dt;
        m->slope = MAX(-0.55, MIN(0.55, m->slope + m->sloping * dt));
        m->ripple += (v->ripple * MIN(fabs(m->sloping), 4) - 1.5 * m->ripple) * dt;
        m->stir += (0.5 + 1.6 * MIN(fabs(m->sloping), 4)) * dt;
    }
}

// Whether a vial is doing more than drifting.
static bool is_moving(int look) {
    const Motion *m = &g_motion[look];
    // Below this the movement is a fraction of a pixel.
    bool still = fabs(m->leaning) < 0.05 && fabs(m->sloping) < 0.15 && fabs(m->slope) < 0.012 && m->ripple < 0.0015;
    return !still || m->lift > 0 || fabs(m->lit - is_lit(look)) > 0.01 || m->wake != wake_of(look);
}

static void fill_place(Scene *s, int i, int look) {
    s->kind[i] = look;
    if (look < 0) return;
    const Motion *m = &g_motion[look];
    s->lit[i] = m->lit;
    s->wake[i] = m->wake;
    s->tilt[i] = m->lean;
    s->slope[i] = m->slope;
    s->ripple[i] = MIN(m->ripple, 0.02);
    s->stir[i] = 5 + m->stir;
    s->flare[i] = MIN(1, m->ripple / 0.012);
    s->lift[i] = m->lift;
}

// A picture of up to four vials: the shelf, a row of the case, or the one being carried. It moves only
// while there is something to see.
@interface HemotypeScene : NSView
@property int row;  // in the case, or one of these
- (void)follow;
@end
enum { ROW_SHELF = -1, ROW_HAND = -2 };
static const double PITCH = 77.5;  // points to a unit of the scene, in which a vial is 0.66 wide
static const double GRIP = 1.5;  // how high up a vial is held
@implementation HemotypeScene {
    CADisplayLink *_clock;
    CFTimeInterval _last, _time;
    int _ticks;
}
- (instancetype)initWithFrame:(NSRect)f {
    if ((self = [super initWithFrame:f])) self.wantsLayer = YES;
    return self;
}
- (CALayer *)makeBackingLayer { return scene_layer(); }
- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    self.layer.contentsScale = self.window.backingScaleFactor ?: 2;
    [self paint];
}
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
// The vial in place `i`, or -1 if that's empty.
- (int)lookAt:(int)i {
    if (self.row == ROW_HAND) return i == 1 ? g_carried : -1;
    int look = self.row == ROW_SHELF ? g_shown[V_SHELF + i] : SLOTS[4 * self.row + i];
    if (look == g_carried || (self.row >= 0 && place_of(look) >= 0)) return -1;
    return look;
}
- (bool)busy {
    for (int i = 0; i < 4; i++) { int look = [self lookAt:i]; if (look >= 0 && is_moving(look)) return true; }
    return false;
}
// Liquids always drift, on the shelf and in the open case.
- (bool)alive {
    if (!self.window.visible || calm() || (self.row >= 0 && !case_out())) return false;
    if (self.row == ROW_HAND) return g_carried >= 0;
    return true;
}
- (void)follow {
    if (_clock) return;  // the next frame is on its way
    if (self.alive) {
        _last = CACurrentMediaTime();
        _clock = [self displayLinkWithTarget:self selector:@selector(tick)];
        _clock.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
        [_clock addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    [self paint];
}
- (void)tick {
    if (!self.alive) { [_clock invalidate]; _clock = nil; [self paint]; return; }
    if (self.row == ROW_HAND) place_hand();
    // Drifting looks the same at a half or a third of the rate: in the case it is under a pixel a picture.
    int every = self.busy || self.row == ROW_HAND ? 1 : self.row >= 0 ? 3 : 2;
    if (++_ticks % every == 0) [self paint];
}
// Moves the vials on to now and describes the picture.
- (Scene)scene {
    CFTimeInterval now = CACurrentMediaTime(), step = _clock ? MIN(now - _last, 0.1) : 0;
    _last = now;
    _time += step;
    Scene s = {.width = NSWidth(self.bounds), .height = NSHeight(self.bounds), .floor = LAB_FLOOR - LAB_TOP - 1,
               .pitch = PITCH, .samples = _clock ? 2 : 3, .time = 3 + _time, .spread = ((WIDTH - 2 * EDGE - 3 * 10) / 4.0 + 10) / PITCH, .down = 0.145};
    if (self.row == ROW_HAND) {
        s.place = PLACE_NONE;
        s.spread = 4;  // nothing beside it to cut it off
        s.shift = -2;  // onto place 1
    } else if (self.row >= 0) {
        s.place = PLACE_CASE;
        s.pitch = 64;
        s.spread = CASE_STEP / 64.0;
        s.floor = CASE_ROW - 28 + (self.row ? 0 : CASE_ABOVE);
        s.down = 0;  // they lie in the foam
        s.top = self.row == 0 ? 9 : 0;
        s.bottom = self.row == 2 ? 9 : 0;
    } else {
        s.top = 23;  // inside the panel's rim
    }
    for (int i = 0; i < 4; i++) {
        int look = [self lookAt:i];
        if (look >= 0 && _clock) move_vial(look, step);
        if (look >= 0 && (!_clock || self.row >= 0)) g_motion[look] = (Motion){.stir = g_motion[look].stir, .lit = _clock ? g_motion[look].lit : is_lit(look), .wake = _clock ? g_motion[look].wake : wake_of(look)};
        fill_place(&s, i, look);
    }
    if (self.row == ROW_HAND) {  // held by the neck, so that is what stays put and the base swings
        s.shift -= GRIP * sin(s.tilt[1]);
        s.floor = s.height / 2 + GRIP * s.pitch * cos(s.tilt[1]);
    }
    return s;
}
- (void)paint {
    bool could = g_rendered;
    g_rendered = scene_draw(self.scene, (CAMetalLayer *)self.layer);
    if (!self.alive) scene_forget((CAMetalLayer *)self.layer);
    if (g_rendered != could) for (NSView *v in self.superview.subviews) v.needsDisplay = YES;
}
@end

static void each_scene(void (^use)(HemotypeScene *)) {
    for (NSView *home in @[g_content ?: NSNull.null, g_case ?: NSNull.null]) {
        if (![home isKindOfClass:NSView.class]) continue;
        for (NSView *v in home.subviews) if ([v isKindOfClass:HemotypeScene.class]) use((HemotypeScene *)v);
    }
}

static void shake(int look, double push) {
    if (look < 0 || calm()) return;
    Motion *m = &g_motion[look];
    m->leaning = MAX(-1.5, MIN(1.5, m->leaning + push));
    each_scene(^(HemotypeScene *s) { if (s.alive) [s follow]; });
}

// Lets a vial drop into its place on the shelf from just above it. In the case it is held by the foam.
static void drop_vial(int look) {
    if (calm() || place_of(look) < 0) return;
    g_motion[look].lift = 0.16;
    g_motion[look].falling = 0;
}

// Puts a vial in a place on the shelf, and the one that was there wherever it came from.
static void shelve(int look, int place) {
    int was = g_shown[V_SHELF + place], from = place_of(look);
    if (from == place) return;
    if (from >= 0) g_shown[V_SHELF + from] = was;
    g_shown[V_SHELF + place] = look;
    hemotype_push(EV_SET + V_SHELF + place, look);
    drop_vial(look);
    drop_vial(was);
    if (is_lit(look)) g_place = place;
    refresh_all();
}

// The vial in the user's hand floats in a window of its own, over the panel and the case.
static NSPanel *g_hand;
// Without Stationary, a click on the wallpaper can show the desktop and sweep the panel off the screen.
static const NSWindowCollectionBehavior STAYS = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary |
    NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorIgnoresCycle;
static NSPoint g_hand_at;
enum { HAND_WIDTH = 200, HAND_HEIGHT = 264 };

// Moving a window is slow, so it happens once a frame however many times the pointer reports.
static void place_hand(void) {
    [g_hand setFrameOrigin:NSMakePoint(g_hand_at.x - HAND_WIDTH / 2.0, g_hand_at.y - HAND_HEIGHT / 2.0)];
}

static void carry(int look, NSPoint at) {
    if (!g_hand) {
        g_hand = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, HAND_WIDTH, HAND_HEIGHT)
                                            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                              backing:NSBackingStoreBuffered defer:NO];
        g_hand.releasedWhenClosed = NO;
        g_hand.opaque = NO;
        g_hand.backgroundColor = NSColor.clearColor;
        g_hand.hasShadow = NO;
        g_hand.hidesOnDeactivate = NO;
        g_hand.ignoresMouseEvents = YES;
        g_hand.level = PANEL_LEVEL + 1;
        g_hand.collectionBehavior = STAYS;
        HemotypeScene *s = [[HemotypeScene alloc] initWithFrame:NSMakeRect(0, 0, HAND_WIDTH, HAND_HEIGHT)];
        s.row = ROW_HAND;
        g_hand.contentView = s;
    }
    if (g_carried != look) {
        g_carried = look;
        g_hand_at = at;
        refresh_all();
    }
    // Its base trails behind.
    Motion *m = &g_motion[look];
    if (!calm()) m->leaning = MAX(-3, MIN(3, m->leaning - 0.04 * (at.x - g_hand_at.x)));
    g_hand_at = at;
    if (g_hand.visible) return;  // it catches up with the pointer on its next frame
    place_hand();
    hemotype_rejoin(g_hand);
    [g_hand orderFrontRegardless];
    [(HemotypeScene *)g_hand.contentView follow];
}

static void let_go(void) {
    if (g_carried < 0) return;
    drop_vial(g_carried);
    g_carried = -1;
    [g_hand orderOut:nil];
    refresh_all();
}

// One vial's spot: a place on the shelf, or a slot in the case. Click to try the look on, drag to move
// the vial.
@interface HemotypeTile : HemotypeControl
@property int place;  // on the shelf, or -1
@property(nonatomic) int look;
@property bool target;  // a carried vial is over it
@end
static __weak HemotypeTile *g_near;  // the one under the pointer
static bool is_near(int look) { HemotypeTile *t = g_near; return t && t.look == look; }
static void point_at(HemotypeTile *t) {
    g_near = t;
    each_scene(^(HemotypeScene *s) { [s follow]; });
}
// How each label in the case was stuck on: its slant in degrees, and how far it is off the middle. Most are near straight.
static const double SLANT[12][2] = {{-0.4, 0}, {0.5, 1}, {-2.6, -1}, {0.3, 0}, {1.9, 1}, {-0.5, -1}, {0, 0}, {0.6, 0}, {-0.3, 0}, {0.4, 1}, {-1.7, 0}, {2.8, -1}};

@implementation HemotypeTile {
    bool _near;  // the pointer is over it
    NSPoint _from;
}
- (int)look { return self.place >= 0 ? g_shown[V_SHELF + self.place] : _look; }
// A slot whose vial is out on the shelf.
- (bool)empty { return self.place < 0 && place_of(_look) >= 0; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *a in self.trackingAreas) [self removeTrackingArea:a];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:self.bounds
        options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways owner:self userInfo:nil]];
}
- (void)knock:(double)push { if (self.place >= 0 && self.look != g_carried) shake(self.look, push); }
// The pointer knocks a vial on the shelf the way it is going.
- (void)mouseEntered:(NSEvent *)e {
    _near = true;
    self.needsDisplay = YES;
    point_at(self);
    bool left = [self convertPoint:e.locationInWindow fromView:nil].x < NSMidX(self.bounds);
    [self knock:left ? 1.2 : -1.2];
}
- (void)mouseMoved:(NSEvent *)e { [self knock:MAX(-0.23, MIN(0.23, e.deltaX * 0.02))]; }
- (void)mouseExited:(NSEvent *)e {
    (void)e;
    _near = false;
    self.needsDisplay = YES;
    if (g_near == self) point_at(nil);
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    int look = self.look;
    bool shelf = self.place >= 0, picked = g_shown[V_LOOK] == look && !self.empty;
    CGFloat w = NSWidth(self.bounds), h = NSHeight(self.bounds);
    if (!g_rendered && !self.empty && look != g_carried) lab_plain_vial(NSMakeRect(8, 12, w - 16, h - 44), fluid(look), is_lit(look));
    if (self.target) {
        NSBezierPath *ring = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(NSMakeRect(0, 0, w, h - (shelf ? 27 : 24)), 1, 1) xRadius:12 yRadius:12];
        ring.lineWidth = 1.5;
        [[fluid(g_carried) colorWithAlphaComponent:0.9] set];
        [ring stroke];
    }
    if (shelf) lab_name(NSMakeRect(0, h - 24, w, 22), VIALS[look].name, 11.5, picked, _near ? 1 : 0.66);
    else lab_tape(NSMakeRect(SLANT[look % 12][1], h - 22, w, 19), VIALS[look].name, SLANT[look % 12][0], picked || _near, self.empty);
}
- (void)pick {
    if (self.empty) return;
    if (self.place >= 0) g_place = self.place;
    [self report:self.look];
    [self knock:1.2];
}
- (void)mouseDown:(NSEvent *)e { _from = e.locationInWindow; }
// The tile that a carried vial would land on.
- (HemotypeTile *)under:(NSPoint)at {
    for (NSView *home in @[g_content ?: self, g_case ?: self]) {
        if (!home.window.visible) continue;
        for (NSView *v in home.subviews) {
            if (![v isKindOfClass:HemotypeTile.class]) continue;
            NSRect r = [v.window convertRectToScreen:[v convertRect:v.bounds toView:nil]];
            if (NSPointInRect(at, NSInsetRect(r, -4, -4))) return (HemotypeTile *)v;
        }
    }
    return nil;
}
// Where dropping the carried vial on `t` would shelve it, and which vial that is. A vial from the shelf
// can also be dropped on one in the case, to trade them.
- (bool)trade:(HemotypeTile *)t look:(int *)look place:(int *)place {
    if (!t || t == self) return false;
    if (t.place >= 0) { *look = g_carried; *place = t.place; return true; }
    if (self.place < 0 || t.empty) return false;
    *look = t.look;
    *place = self.place;
    return true;
}
- (void)aim:(HemotypeTile *)t {
    int look, place;
    if (![self trade:t look:&look place:&place]) t = nil;
    for (NSView *home in @[g_content ?: self, g_case ?: self]) {
        for (NSView *v in home.subviews) {
            if (![v isKindOfClass:HemotypeTile.class]) continue;
            HemotypeTile *other = (HemotypeTile *)v;
            if (other.target == (other == t)) continue;
            other.target = other == t;
            other.needsDisplay = YES;
            if (other == t) [other knock:1.0];  // it makes way
        }
    }
}
- (void)mouseDragged:(NSEvent *)e {
    if (self.empty) return;
    NSPoint p = e.locationInWindow;
    if (g_carried < 0 && hypot(p.x - _from.x, p.y - _from.y) < 5) return;
    NSPoint at = [self.window convertPointToScreen:p];
    carry(self.look, at);
    [self aim:[self under:at]];
}
- (void)mouseUp:(NSEvent *)e {
    if (g_carried < 0) {
        if (NSPointInRect([self convertPoint:e.locationInWindow fromView:nil], self.bounds)) [self pick];
        return;
    }
    int look, place;
    bool trade = [self trade:[self under:[self.window convertPointToScreen:e.locationInWindow]] look:&look place:&place];
    [self aim:nil];
    let_go();
    if (trade) shelve(look, place);
}
- (NSString *)accessibilityLabel { return VIALS[self.look].name; }
- (NSString *)accessibilityHelp { return self.empty ? @"On the shelf" : VIALS[self.look].lore; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityRadioButtonRole; }
- (id)accessibilityValue { return @(g_shown[V_LOOK] == self.look); }
- (BOOL)accessibilityPerformPress { [self pick]; return YES; }
@end

// A solid key. It does `act`, or reports its key.
@interface HemotypeButton : HemotypeControl
@property bool strong, near, held;  // the pointer is over it, or pressing it
@property(copy) void (^act)(void);
@end
@implementation HemotypeButton
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *a in self.trackingAreas) [self removeTrackingArea:a];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:self.bounds
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways owner:self userInfo:nil]];
}
- (void)viewDidHide { [super viewDidHide]; self.near = self.held = false; }
- (void)mouseEntered:(NSEvent *)e { (void)e; self.near = true; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)e { (void)e; self.near = false; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    Key k = {.label = self.label, .pale = self.strong, .move = self.moved, .near = self.near};
    if (!key_draw(k, self.bounds)) lab_button(self.bounds, self.label, self.strong, k.move);
}
- (double)goal { return self.held; }
- (bool)holds:(NSEvent *)e { return NSPointInRect([self convertPoint:e.locationInWindow fromView:nil], self.bounds); }
- (void)mouseDown:(NSEvent *)e { (void)e; self.held = true; self.needsDisplay = YES; }
- (void)mouseDragged:(NSEvent *)e { self.held = [self holds:e]; self.needsDisplay = YES; }
- (void)mouseUp:(NSEvent *)e {
    self.held = false;
    self.needsDisplay = YES;
    if ([self holds:e]) [self press];
}
- (void)press { if (self.act) self.act(); else hemotype_push(self.key, 0); }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityButtonRole; }
- (NSString *)accessibilityLabel { return self.label; }
- (BOOL)accessibilityPerformPress { [self press]; return YES; }
@end

@interface HemotypeSlider : HemotypeControl
@property int least, most;
@end
// Where a slider's track starts, after its label, and how long it is.
enum { TRACK = 106, RUN = WIDTH - 2 * EDGE - TRACK - 44 };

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
    if (self.key == V_ON) {  // its light comes on as it tips over
        double at = self.moved;
        Key k = {.rocker = true, .lamp = at > 0 ? [fluid(g_shown[V_LOOK]) colorWithAlphaComponent:at * at] : nil, .move = at};
        if (key_draw(k, self.bounds)) return;
    }
    if (self.key != V_ON) lab_text(self.label, lab_font(13, NSFontWeightRegular), lab_ink(0.95), NSMakeRect(0, 0, w - 54, h), NSTextAlignmentLeft);
    lab_switch(NSMakeRect(w - 38, h / 2 - 11, 38, 22), self.shown != 0, accent());
}
- (double)goal { return self.shown != 0; }
- (void)mouseDown:(NSEvent *)e { (void)e; [self report:!self.shown]; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityCheckBoxRole; }
- (id)accessibilityValue { return @(self.shown != 0); }
- (BOOL)accessibilityPerformPress { [self report:!self.shown]; return YES; }
@end

static NSString *clock_text(int minute) {
    int h = minute / 60;
    return [NSString stringWithFormat:@"%d:%02d %@", h % 12 ? h % 12 : 12, minute % 60, h < 12 ? @"am" : @"pm"];
}

// The menu behind a right click, on the panel, the case or the icon in the menu bar: the shortcuts, and Quit.
@interface HemotypeChoices : NSObject
@end
@implementation HemotypeChoices
- (void)choose:(NSMenuItem *)item { hemotype_push((int)item.tag & 255, (int)item.tag >> 8); }
// macOS keeps this choice, not Hemotype, since it can also be changed in System Settings.
- (void)login:(NSMenuItem *)item {
    SMAppService *me = SMAppService.mainAppService;
    NSError *e = nil;
    bool done = item.state == NSControlStateValueOn ? [me unregisterAndReturnError:&e] : [me registerAndReturnError:&e];
    if (!done) NSLog(@"hemotype: couldn't change opening at login: %@", e);
    // It was turned off in System Settings, and only there can it be allowed again.
    if (me.status == SMAppServiceStatusRequiresApproval) [SMAppService openSystemSettingsLoginItems];
}
@end

static NSMenu *choices(void) {
    static HemotypeChoices *target;
    if (!target) target = [HemotypeChoices new];
    NSMenu *m = [NSMenu new];
    m.autoenablesItems = NO;
    m.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    NSMenuItem *(^add)(NSString *, NSString *, int, int) = ^(NSString *title, NSString *key, int code, int value) {
        NSMenuItem *it = [m addItemWithTitle:title action:@selector(choose:) keyEquivalent:key];
        it.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagCommand;
        it.target = target;
        it.tag = code | value << 8;
        return it;
    };
    add(g_shown[V_ON] ? @"Turn Off" : @"Turn On", @"p", EV_TOGGLE, 0);
    if (g_shown[V_TRIAL]) add(@"Keep This Look", @"\r", EV_KEEP, 0);
    add(@"Limit Shades of Gray", @"s", EV_SHADES, 0).state = g_shown[V_SHADES] != 0;
    [m addItem:NSMenuItem.separatorItem];
    for (int i = 0; i < 4; i++) {
        int look = g_shown[V_SHELF + i];
        add(VIALS[look].name, [NSString stringWithFormat:@"%d", i + 1], EV_PICK, i).state = look == g_shown[V_LOOK];
    }
    [m addItem:NSMenuItem.separatorItem];
    add(@"Show in Screenshots and Recordings", @"", EV_SET + V_FILMED, !g_shown[V_FILMED]).state = g_shown[V_FILMED] != 0;
    add(@"Sounds", @"", EV_SET + V_SOUNDS, !g_shown[V_SOUNDS]).state = g_shown[V_SOUNDS] != 0;
    if ([NSBundle.mainBundle.bundlePath hasSuffix:@".app"]) {  // macOS opens apps at login, not bare programs
        NSMenuItem *login = [m addItemWithTitle:@"Open at Login" action:@selector(login:) keyEquivalent:@""];
        login.target = target;
        login.state = SMAppService.mainAppService.status == SMAppServiceStatusEnabled;
    }
    [m addItem:NSMenuItem.separatorItem];
    add(@"Quit Hemotype", @".", EV_QUIT, 0);
    return m;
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
    return i < VIAL_COUNT ? i : -1;
}
- (NSString *)nameOf:(int)v {
    static NSString *const PATTERNS[] = {@"None", @"Dots", @"Woven", @"Engraved lines"};
    if (self.key == V_SHADES) {
        if (v == 0) return @"Unlimited";
        if (v == 16) return @"16, like e-ink";
        return v == 2 ? @"2, pure ink" : [NSString stringWithFormat:@"%d", v];
    }
    if (self.key == V_DITHER) return PATTERNS[v & 3];
    return self.key <= V_NIGHT_AT ? clock_text(v) : VIALS[vial_at(v)].name;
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

// "Keep this look" during the trial, and the case's "Swap". `key` is the code to send, unless
// there's something else to do.
// The app's name, over the picture of the shelf.
@interface HemotypeTitle : NSView
@end
@implementation HemotypeTitle
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    lab_text(@"Hemotype", lab_font(17, NSFontWeightSemibold), lab_ink(0.95), self.bounds, NSTextAlignmentLeft);
}
@end

// MARK: the panel

// The slab's beveled edge, over the picture of the shelf.
@interface HemotypeEdge : NSView
@end
@implementation HemotypeEdge
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSRect r = lab_card(self.bounds.size, LAB_TOP).bounds;
    lab_bevel(r, 24);
    // Worn where it is picked up and set down: two corners, a side and a bit of the top.
    lab_rub(r, 24, NSMakePoint(NSMaxX(r) - 7, NSMaxY(r) - 7), 22, 0.95);
    lab_rub(r, 24, NSMakePoint(NSMinX(r) + 7, NSMinY(r) + 7), 15, 0.85);
    lab_rub(r, 24, NSMakePoint(NSMaxX(r), NSMinY(r) + 262), 28, 0.80);
    lab_rub(r, 24, NSMakePoint(NSMinX(r) + 138, NSMinY(r)), 18, 0.70);
    lab_rub(r, 24, NSMakePoint(NSMinX(r) + 96, NSMaxY(r)), 24, 0.80);
}
@end

// The space inside a group of settings and between groups, and how far apart their rows are.
enum { PAD = 14, GROUP_GAP = 10, SLIDER_STEP = 36, MENU_STEP = 38 };

@interface HemotypePanelView : NSView
@property(strong) HemotypeEdge *edge;
@property(strong) HemotypeButton *keep;
@property(strong) HemotypeTitle *title;
@property CGFloat slidersTop, menusTop, hoursTop, rowsTop;
@end
@implementation HemotypePanelView
- (NSMenu *)menuForEvent:(NSEvent *)e { (void)e; return choices(); }
- (BOOL)isFlipped { return YES; }

// Adds a slider row at `y` and returns where the next row goes.
- (CGFloat)addSlider:(int)key name:(NSString *)name tip:(NSString *)tip from:(int)least to:(int)most at:(CGFloat)y {
    HemotypeSlider *s = [[HemotypeSlider alloc] initWithFrame:NSMakeRect(EDGE, y, WIDTH - 2 * EDGE, 28) key:key label:name];
    s.least = least;
    s.most = most;
    s.toolTip = tip;
    [self addSubview:s];
    return y + SLIDER_STEP;
}

- (void)build {
    const CGFloat high = LAB_END - LAB_TILE - 8;
    CGFloat in = WIDTH - 2 * EDGE, y = LAB_TILE;
    HemotypeScene *scene = [[HemotypeScene alloc] initWithFrame:NSMakeRect(5, LAB_TOP + 1, WIDTH - 10, LAB_END - LAB_TOP - 1)];
    scene.row = ROW_SHELF;
    [self addSubview:scene];
    self.title = [[HemotypeTitle alloc] initWithFrame:NSMakeRect(EDGE, LAB_TOP + 19, 90, 24)];
    [self addSubview:self.title];
    // During the trial, the button that keeps the look stands where the title was.
    self.keep = [[HemotypeButton alloc] initWithFrame:NSMakeRect(EDGE - 10, LAB_TOP + 9, 154, 44) key:EV_KEEP label:@""];
    self.keep.strong = true;
    [self addSubview:self.keep];
    [self addSubview:[[HemotypeSwitch alloc] initWithFrame:NSMakeRect(WIDTH - EDGE + 4 - 68, LAB_TOP + 9, 68, 44) key:V_ON label:@"Hemotype"]];

    CGFloat tile = (in - 3 * 10) / 4;
    for (int i = 0; i < 4; i++) {
        HemotypeTile *t = [[HemotypeTile alloc] initWithFrame:NSMakeRect(EDGE + i * (tile + 10), y, tile, high)
                                                  key:V_LOOK label:@""];
        t.place = i;
        t.toolTip = @"Click to use this look. Drag to move the vial";
        [self addSubview:t];
    }
    y += high + 14;
    self.slidersTop = y;
    y += PAD;

    const struct { int key; NSString *name, *tip; int most; } sliders[] = {
        {V_GRAIN, @"Speckle", @"Fine random specks over the picture. Dithering keeps white pages nearly clear of them", 100},
        {V_MATTE, @"Soften blacks", @"Fades pure black to charcoal, like printed ink", 100},
        {V_DRAIN, @"Remove color", @"Takes the original color out of your screen. At 100% everything is gray before the tint goes on", 100},
        {V_WARMTH, @"Tint strength", @"How strongly the chosen vial's color stains the screen. At 0% it is plain gray paper", 100},
        {V_DIM, @"Darken", @"Dims the picture without changing your display's brightness", 40},
    };
    for (int i = 0; i < 5; i++) y = [self addSlider:sliders[i].key name:sliders[i].name tip:sliders[i].tip from:0 to:sliders[i].most at:y];
    y += 2 * PAD + GROUP_GAP - (SLIDER_STEP - 28);
    const struct { int key; NSString *name, *tip; } menus[] = {
        {V_SHADES, @"Shades of gray", @"How many tones the screen may use. Real e-ink has 16"},
        {V_DITHER, @"Dithering", @"Mixes dots of two shades to suggest the ones in between. Shows most with fewer shades"},
    };
    self.menusTop = y;
    for (int i = 0; i < 2; i++) {
        HemotypePill *p = [[HemotypePill alloc] initWithFrame:NSMakeRect(EDGE + TRACK, y, in - TRACK, 26) key:menus[i].key label:menus[i].name];
        p.toolTip = menus[i].tip;
        [self addSubview:p];
        y += MENU_STEP;
    }
    y = [self addSlider:V_STRENGTH name:@"Dither strength" tip:@"How boldly the pattern shows. Black text on white stays clean" from:0 to:100 at:y];
    y = [self addSlider:V_DOT name:@"Dither size" tip:@"How big the dots or lines are" from:1 to:8 at:y];
    y += PAD + GROUP_GAP - (SLIDER_STEP - 28);
    self.hoursTop = y;
    y += PAD;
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
    self.edge = [[HemotypeEdge alloc] initWithFrame:self.bounds];
    self.edge.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [self addSubview:self.edge];
    [self fit];
}

// The schedule's times only take up room while the schedule is on.
- (void)fit {
    bool open = g_shown[V_SCHEDULED] != 0;
    CGFloat height = self.rowsTop + (open ? 3 * 32 : 0) - 10 + PAD + 12;
    for (NSView *v in self.subviews) if ([v isKindOfClass:HemotypePill.class] && ((HemotypePill *)v).isSchedule) v.hidden = !open;
    if (height == NSHeight(self.frame)) return;
    if (!g_window || self.window != g_window) { [self setFrameSize:NSMakeSize(WIDTH, height)]; return; }
    NSRect f = g_window.frame;
    [g_window setFrame:NSMakeRect(NSMinX(f), NSMaxY(f) - height, WIDTH, height) display:YES];
    [g_window invalidateShadow];
    fit_case();
}

- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSBezierPath *card = lab_card(self.bounds.size, LAB_TOP);
    lab_case(card);
    lab_group(WIDTH, self.slidersTop, self.menusTop - PAD - GROUP_GAP);
    lab_group(WIDTH, self.menusTop - PAD, self.hoursTop - GROUP_GAP);
    lab_group(WIDTH, self.hoursTop, NSHeight(self.bounds) - 12);
    NSFont *f = lab_font(13, NSFontWeightRegular);
    NSString *menus[] = {@"Shades of gray", @"Dithering"};
    for (int i = 0; i < 2; i++) lab_text(menus[i], f, lab_ink(0.95), NSMakeRect(EDGE, self.menusTop + i * MENU_STEP, TRACK, 26), NSTextAlignmentLeft);
    for (int i = 0; g_shown[V_SCHEDULED] && i < 3; i++) {
        lab_text(HOURS[i], f, lab_ink(0.95), NSMakeRect(EDGE, self.rowsTop + i * 32, 74, 26), NSTextAlignmentLeft);
    }
}

- (void)refresh {
    [self fit];
    self.title.hidden = g_shown[V_TRIAL] != 0;
    self.keep.hidden = !self.title.hidden;
    self.keep.label = [NSString stringWithFormat:@"Keep this look %d", g_shown[V_TRIAL]];
    self.needsDisplay = YES;
    for (NSView *v in self.subviews) {
        if ([v isKindOfClass:HemotypeScene.class]) [(HemotypeScene *)v follow]; else if ([v isKindOfClass:HemotypeControl.class]) v.needsDisplay = YES;
    }
}
@end

// MARK: the case

// The foam lies deep in the drawer.
@interface HemotypeWell : NSView
@end
@implementation HemotypeWell
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
- (void)drawRect:(NSRect)dirty { (void)dirty; lab_well(self.bounds, 9); }
@end

@interface HemotypeCaseView : NSView
@property(strong) HemotypeButton *swap;
@end
@implementation HemotypeCaseView { int _says; }  // what the label says
- (NSMenu *)menuForEvent:(NSEvent *)e { (void)e; return choices(); }
- (BOOL)isFlipped { return YES; }
- (void)build {
    for (int row = 0; row < 3; row++) {
        HemotypeScene *s = [[HemotypeScene alloc] initWithFrame:NSMakeRect(18, CASE_TOP + row * CASE_ROW + (row ? CASE_ABOVE : 0), CASE_WIDTH - 36,
                                                                             CASE_ROW + (row == 0 ? CASE_ABOVE : row == 2 ? CASE_BELOW : 0))];
        s.row = row;
        [self addSubview:s];
    }
    [self addSubview:[[HemotypeWell alloc] initWithFrame:NSMakeRect(18, CASE_TOP, CASE_WIDTH - 36, CASE_FOAM)]];
    for (int i = 0; i < VIAL_COUNT; i++) {
        HemotypeTile *t = [[HemotypeTile alloc] initWithFrame:NSMakeRect(CASE_EDGE + (i & 3) * CASE_STEP + 1, CASE_TOP + CASE_ABOVE + (i >> 2) * CASE_ROW + 1, CASE_STEP - 2, CASE_ROW)
                                                          key:V_LOOK label:@""];
        t.place = -1;
        t.look = SLOTS[i];
        t.toolTip = VIALS[SLOTS[i]].lore;
        [self addSubview:t];
    }
    self.swap = [[HemotypeButton alloc] initWithFrame:NSMakeRect(CASE_WIDTH - 26 - 160, CASE_LABEL + 59, 160, 42) key:0 label:@""];
    self.swap.strong = true;
    self.swap.act = ^{ shelve(g_shown[V_LOOK], g_place); };
    [self addSubview:self.swap];
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat front = g_case_left ? 0 : CASE_WIDTH - FRONT;
    // The inner rails run the drawer's whole length, in a dark channel, and end in the front plate.
    [rgb(0x08090B) set];
    NSRectFill(NSMakeRect(0, 2, CASE_WIDTH, CASE_HEIGHT - 4));
    for (int i = 0; i < 2; i++) lab_steel(NSMakeRect(0, (i ? CASE_HEIGHT - RAIL + 3 : 3), CASE_WIDTH, RAIL - 6), 1, 0.62, false);
    lab_drawer(NSMakeRect(0, RAIL, CASE_WIDTH, CASE_HEIGHT - 2 * RAIL), NSMakeRect(18, CASE_LABEL, CASE_WIDTH - 36, LABEL_HEIGHT));
    lab_steel(NSMakeRect(front, 0, FRONT, CASE_HEIGHT), 4, 0.66, true);
    // The front plate is what gets pulled, so it has the most wear: bright at the grip, and knocked at its corners.
    NSRect plate = NSMakeRect(front, 0, FRONT, CASE_HEIGHT);
    CGFloat outer = g_case_left ? front : front + FRONT;
    lab_rub(plate, 4, NSMakePoint(outer, CASE_HEIGHT * 0.47), 64, 0.70);
    lab_rub(plate, 4, NSMakePoint(outer, 62), 18, 0.55);
    lab_rub(plate, 4, NSMakePoint(outer, CASE_HEIGHT - 9), 12, 0.80);
    lab_scuff(NSMakePoint(front + 8, CASE_HEIGHT * 0.45), 82, 40, 4, 0.30);
    lab_scuff(NSMakePoint(front + 7, 150), 64, 13, 2, 0.34);
    lab_scuff(NSMakePoint(front + 9, CASE_HEIGHT - 96), -71, 17, 3, 0.30);
    for (int i = 0; i < 2; i++) lab_recess(NSMakeRect(front + FRONT / 2.0 - 2, i ? CASE_HEIGHT - 16 : 12, 4, 4), 2);  // screws

    int look = vial_at(g_shown[V_LOOK]), cut = g_shown[V_BLUE + look];
    CGFloat left = 32, wide = CASE_WIDTH - 64, top = CASE_LABEL;
    lab_text(VIALS[look].name, lab_font(14, NSFontWeightSemibold), lab_ink(0.95), NSMakeRect(left, top + 8, wide, 20), NSTextAlignmentLeft);
    [VIALS[look].lore drawWithRect:NSMakeRect(left, top + 29, wide, 34) options:NSStringDrawingUsesLineFragmentOrigin
        attributes:@{NSFontAttributeName: lab_font(12, NSFontWeightRegular), NSForegroundColorAttributeName: lab_ink(0.66)} context:nil];
    lab_text([NSString stringWithFormat:@"Cuts %d%% of blue light", cut], lab_font(12, NSFontWeightRegular), lab_ink(0.95), NSMakeRect(left, top + 65, 134, 18), NSTextAlignmentLeft);
    lab_meter(NSMakeRect(left, top + 87, 120, 4), cut / 100.0, fluid(look));
    if (self.swap.hidden) lab_text(@"Drag vials to your shelf", lab_font(12, NSFontWeightRegular), lab_ink(0.55), NSMakeRect(left + 134, top + 65, wide - 134, 18), NSTextAlignmentRight);
}
// The front plate can be pulled and pushed, and a click on it shuts the drawer.
- (BOOL)acceptsFirstMouse:(NSEvent *)e { (void)e; return YES; }
- (void)mouseDown:(NSEvent *)e {
    CGFloat x = [self convertPoint:e.locationInWindow fromView:nil].x;
    if (g_case_left ? x < FRONT : x > CASE_WIDTH - FRONT) grab_case(e);
}
- (void)mouseDragged:(NSEvent *)e { pull_case(e); }
- (void)mouseUp:(NSEvent *)e { release_case(e); }
- (void)refresh {
    self.swap.hidden = place_of(g_shown[V_LOOK]) >= 0;
    self.swap.label = [NSString stringWithFormat:@"Swap with %@", VIALS[vial_at(g_shown[V_SHELF + g_place])].name];
    // Painting the whole drawer is slow enough to see as a vial is picked up, so only a changed label is.
    int says = vial_at(g_shown[V_LOOK]) * 1000 + g_shown[V_BLUE + vial_at(g_shown[V_LOOK])] * 2 + self.swap.hidden;
    if (says != _says) [self setNeedsDisplayInRect:NSMakeRect(18, CASE_LABEL, CASE_WIDTH - 36, LABEL_HEIGHT)];
    _says = says;
    for (NSView *v in self.subviews) {
        if ([v isKindOfClass:HemotypeScene.class]) [(HemotypeScene *)v follow]; else if ([v isKindOfClass:HemotypeControl.class]) v.needsDisplay = YES;
    }
}
@end

NSView *hemotype_case_view(void) {
    if (!g_case) {
        HemotypeCaseView *v = [[HemotypeCaseView alloc] initWithFrame:NSMakeRect(0, 0, CASE_WIDTH, CASE_HEIGHT)];
        v.wantsLayer = YES;
        [v build];
        g_case = v;
    }
    return g_case;
}

static void refresh_all(void) {
    if (g_place < 0 || g_place > 3) g_place = 3;
    int on = place_of(g_shown[V_LOOK]);
    if (on >= 0) g_place = on;
    [(HemotypePanelView *)g_content refresh];
    [(HemotypeCaseView *)g_case refresh];
}

NSView *hemotype_panel_view(void) {
    if (!g_content) {
        HemotypePanelView *v = [[HemotypePanelView alloc] initWithFrame:NSMakeRect(0, 0, WIDTH, 100)];
        v.wantsLayer = YES;
        [v build];
        g_content = v;
    }
    return g_content;
}

// The icon stays lit while the panel is open. Its button puts that out when the mouse is let go, so this looks again then.
static void light_icon(void) {
    [g_item.button highlight:g_window.visible];
    if (NSEvent.pressedMouseButtons) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ light_icon(); });
}

static void hide_case(void);
static void stop_drop(void);

static void close_panel(void) {
    stop_drop();
    let_go();
    g_near = nil;
    hide_case();
    [g_window orderOut:nil];
    each_scene(^(HemotypeScene *v) { scene_forget((CAMetalLayer *)v.layer); });  // their clocks stop with the window
    light_icon();
}

@interface HemotypeWindow : NSPanel
@end
@implementation HemotypeWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (void)cancelOperation:(id)sender { (void)sender; close_panel(); }
- (void)keyDown:(NSEvent *)e { if (e.keyCode == 53) close_panel(); else [super keyDown:e]; }
@end

// The pointer is an arrow over the panel and its drawer. macOS ignores what an app in the background asks of the
// pointer, so the app in front, which still sees it move, could leave its own there, such as the one for resizing.
@interface HemotypePointer : NSObject
@end
@implementation HemotypePointer
- (void)cursorUpdate:(NSEvent *)e { (void)e; [NSCursor.arrowCursor set]; }
- (void)mouseEntered:(NSEvent *)e { (void)e; [NSCursor.arrowCursor set]; }
- (void)mouseExited:(NSEvent *)e { (void)e; }
- (void)mouseMoved:(NSEvent *)e { (void)e; [NSCursor.arrowCursor set]; }
@end

static void keep_arrow(NSView *view) {
    static HemotypePointer *pointer;
    if (!pointer) {
        pointer = [HemotypePointer new];
        int (*connection)(void) = dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
        int (*set)(int, int, CFStringRef, CFTypeRef) = dlsym(RTLD_DEFAULT, "CGSSetConnectionProperty");
        if (connection && set) set(connection(), connection(), CFSTR("SetsCursorInBackground"), kCFBooleanTrue);
    }
    [view addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingCursorUpdate | NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways | NSTrackingInVisibleRect
          owner:pointer userInfo:nil]];
}

static NSPanel *make_window(NSView *view) {
    NSPanel *w = [[HemotypeWindow alloc] initWithContentRect:view.frame
                                                   styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                     backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO;
    w.opaque = NO;
    w.backgroundColor = NSColor.clearColor;
    w.hasShadow = YES;
    w.hidesOnDeactivate = NO;
    w.level = PANEL_LEVEL;
    w.collectionBehavior = STAYS;
    w.animationBehavior = NSWindowAnimationBehaviorNone;  // the panel and the drawer come and go as one
    w.contentView = view;
    keep_arrow(view);
    return w;
}

// The middle rails, which the drawer's own slide along. They come out half as far as it does.
@interface HemotypeRails : NSView
@end
@implementation HemotypeRails
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat w = NSWidth(self.bounds);
    for (int i = 0; i < 2; i++) {
        CGFloat y = i ? CASE_HEIGHT - RAIL + 1 : 1;
        lab_steel(NSMakeRect(0, y, w, RAIL - 2), 2, 1, false);
        // The drawer has worn a track along them.
        lab_scuff(NSMakePoint(w * 0.52, y + 1.9), 0, w * 0.7, 1, 0.5);
        lab_scuff(NSMakePoint(w * (i ? 0.30 : 0.66), y + 7.8), 0, w * 0.3, 1, 0.36);
        for (CGFloat x = 14; x < w - 20; x += 34) lab_recess(NSMakeRect(x, y + 3.5, 14, 3), 1.5);
    }
}
@end

// The shadow that the panel throws on the drawer.
@interface HemotypeShade : NSView
- (void)face;
@end
@implementation HemotypeShade
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
- (CALayer *)makeBackingLayer { return [CAGradientLayer layer]; }  // it stretches without being redrawn
- (void)face {  // the side the drawer is on
    // Black where they touch, then the soft shadow of something thick.
    CAGradientLayer *g = (CAGradientLayer *)self.layer;
    id (^dark)(CGFloat) = ^id(CGFloat a) { return (id)[NSColor colorWithSRGBRed:0 green:0 blue:0 alpha:a].CGColor; };
    g.colors = @[dark(0.95), dark(0.72), dark(0.40), dark(0.14), dark(0)];
    g.locations = @[@0, @0.10, @0.35, @0.68, @1];
    g.startPoint = CGPointMake(g_case_left ? 1 : 0, 0.5);
    g.endPoint = CGPointMake(g_case_left ? 0 : 1, 0.5);
}
@end

// The base under the panel, which shows around its edges. Its view fills the drawer's window.
// The panel is the face of a deep body. From the front: the face, a wall that runs back from it and shows WALL wide, the
// slot the drawer comes out of, and a back plate that shows LEDGE past the face. They are
// as wide on every side, so that all the corners are round about the same point.
enum { ROOM = 60, WALL = 12, LEDGE = WALL + 5, BASE_RADIUS = 24 + LEDGE };  // ROOM is for the shadows
// How far past the face the drawer's front is. Shut, it is level with the slot.
enum { OUT = CASE_WIDTH - TUCK, SHUT = WALL - 1, MIDDLE = 236, SHADE = 48 };
@interface HemotypeBase : NSView
- (NSRect)face;
- (NSRect)wall;  // where the body's wall ends
@end
@implementation HemotypeBase
- (BOOL)isFlipped { return YES; }
// The panel's face.
- (NSRect)face {
    NSRect r = lab_card(NSMakeSize(WIDTH, NSHeight(self.bounds) - 2 * ROOM), LAB_TOP).bounds;
    return NSOffsetRect(r, g_case_left ? ROOM + OUT - 4 : ROOM, ROOM);
}
- (NSRect)wall { return NSInsetRect(self.face, -WALL, -WALL); }
- (NSRect)plate { return NSInsetRect(self.face, -LEDGE, -LEDGE); }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSRect r = self.plate;
    [NSGraphicsContext saveGraphicsState];
    NSShadow *s = [NSShadow new];
    s.shadowBlurRadius = 26;
    s.shadowOffset = NSMakeSize(0, -12);
    s.shadowColor = [NSColor colorWithWhite:0 alpha:0.6];
    [s set];
    [NSColor.blackColor set];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:BASE_RADIUS yRadius:BASE_RADIUS] fill];
    [NSGraphicsContext restoreGraphicsState];
    lab_base(r, BASE_RADIUS);
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:BASE_RADIUS yRadius:BASE_RADIUS] addClip];
    // The slot the drawer comes out of, along the wall.
    lab_recess(NSMakeRect(g_case_left ? NSMinX(self.wall) - 2.5 : NSMaxX(self.wall) - 2.5, ROOM + CASE_DROP - 1, 5, CASE_HEIGHT + 2), 1);
}
// Its shadow takes clicks too, and those are clicks away from the panel.
- (void)mouseDown:(NSEvent *)e {
    if (!NSPointInRect([self convertPoint:e.locationInWindow fromView:nil], self.plate)) close_panel();
}
@end

// The drawer's window reaches under the panel and stays put; its parts move inside it. `g_reach` is how
// far the front plate is past the panel's edge. When shut, the drawer is exactly under the panel.
static HemotypeBase *g_base;

// The body's wall, in front of the drawer.
@interface HemotypeWall : NSView
@end
@implementation HemotypeWall
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return NSPointInRect([self convertPoint:p fromView:self.superview], g_base.wall) ? self : nil; }
- (void)mouseDown:(NSEvent *)e { (void)e; }  // not a click on the drawer behind it
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSShadow *s = [NSShadow new];  // it stands out from the back plate
    s.shadowBlurRadius = 4;
    s.shadowOffset = NSMakeSize(0, -1);
    s.shadowColor = [NSColor colorWithWhite:0 alpha:0.8];
    [NSGraphicsContext saveGraphicsState];
    [s set];
    [[NSBezierPath bezierPathWithRoundedRect:g_base.wall xRadius:24 + WALL yRadius:24 + WALL] fill];
    [NSGraphicsContext restoreGraphicsState];
    lab_wall(g_base.face, 24, g_base.wall, 24 + WALL);
}
@end
static HemotypeWall *g_wall;
static HemotypeRails *g_rails;
static HemotypeShade *g_shade;
static double g_reach = SHUT, g_speed;
static bool g_pulling, g_pulled;  // the front plate or the button is held, and has moved

// The red button on the drawer's front: all that shows of the drawer while it is shut. A click pops it out, and
// the button rides along, to be slid back by.
enum { EJECT_OUT = 12, EJECT_HEIGHT = 62, EJECT_ROOM = 8, EJECT_IN = 8 };  // how far it sticks out, and the view's space for its shadow and behind the plate
@interface HemotypeEject : HemotypeButton
@end
@implementation HemotypeEject
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat in = (g_case_left ? 1 : -1) * 5 * self.moved;
    NSRect r = NSMakeRect(g_case_left ? EJECT_ROOM : 0, EJECT_ROOM, EJECT_OUT + EJECT_IN, EJECT_HEIGHT);
    lab_eject(NSOffsetRect(r, in, 0), g_case_left);
}
// It only gives while the drawer is shut. After that it is a handle.
- (double)goal { return self.held && !g_pulled && !case_out(); }
- (void)mouseDown:(NSEvent *)e { [super mouseDown:e]; grab_case(e); }
- (void)mouseDragged:(NSEvent *)e { pull_case(e); self.needsDisplay = YES; }
- (void)mouseUp:(NSEvent *)e { self.held = false; self.needsDisplay = YES; release_case(e); }
- (void)press { toggle_case(); }
- (id)accessibilityValue { return g_case_open ? @"Open" : @"Shut"; }
@end
static HemotypeEject *g_eject;

static bool case_out(void) { return g_reach > SHUT; }

static void place_case(void) {
    static bool was;
    CGFloat edge = g_case_left ? ROOM + OUT : ROOM + WIDTH - 4, top = ROOM + CASE_DROP;  // the panel's edge, in the window
    double out = (g_reach - SHUT) / (OUT - SHUT);
    void (^put)(NSView *, double, CGFloat) = ^(NSView *v, double reach, CGFloat y) {
        CGFloat x = g_case_left ? edge - reach : edge + reach - NSWidth(v.frame);
        [v setFrameOrigin:NSMakePoint(round(x * 2) / 2, y)];
    };
    put(g_case, g_reach, top);
    // It goes on the drawer's outer end, beside the vials on the shelf.
    CGFloat face = g_case_left ? NSMinX(g_case.frame) - EJECT_OUT - EJECT_ROOM : NSMaxX(g_case.frame) - EJECT_IN;
    [g_eject setFrameOrigin:NSMakePoint(face, ROOM + LAB_FLOOR - 84 - EJECT_HEIGHT / 2 - EJECT_ROOM)];
    put(g_rails, out * OUT * 0.52 - 2, top);
    [g_shade setFrameSize:NSMakeSize(MAX(0, MIN(SHADE, g_reach - WALL)), CASE_HEIGHT)];  // it falls on the drawer only
    put(g_shade, WALL + NSWidth(g_shade.frame), top);
    g_case.layer.shadowOpacity = 0.55 * MIN(1, out * 12);  // none on the base while it is shut
    if (was != case_out()) {
        was = case_out();
        [(HemotypeCaseView *)g_case refresh];  // its liquids start, or stop
    }
}

// Fits the base and the drawer to the panel, which grows and shrinks.
static void fit_case(void) {
    if (!g_case_window) return;
    NSRect panel = g_window.frame;
    [g_case_window setFrame:NSMakeRect(NSMinX(panel) - (g_case_left ? ROOM + OUT - 4 : ROOM), NSMinY(panel) - ROOM,
                                       2 * ROOM + OUT - 4 + WIDTH, NSHeight(panel) + 2 * ROOM) display:NO];
    g_wall.frame = g_base.bounds;
    g_base.needsDisplay = g_wall.needsDisplay = YES;
    place_case();
}

static bool g_ajar;  // it has been far enough out to be heard shutting

// The drawer is heard as it shuts, whether it rolled there or was pushed. The last few points are too slow to see.
static void hear_shut(void) {
    if (g_reach > SHUT + 6) g_ajar = true;
    else if (g_ajar && g_reach < SHUT + 3) { g_ajar = false; play(SOUND_THOCK, 1.7); }
}

// Rolls the drawer to where it belongs, from wherever it is and however fast it is going.
@interface HemotypeRoller : NSObject
@end
@implementation HemotypeRoller {
    CADisplayLink *_clock;
    CFTimeInterval _last;
}
- (void)roll {
    if (calm()) { [self stop]; g_reach = g_case_open ? OUT : SHUT; place_case(); hear_shut(); return; }
    if (_clock) return;
    _last = CACurrentMediaTime();
    _clock = [g_case_window.contentView displayLinkWithTarget:self selector:@selector(tick)];
    [_clock addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)stop { [_clock invalidate]; _clock = nil; g_speed = 0; }
- (void)tick {
    CFTimeInterval now = CACurrentMediaTime(), t = MIN(now - _last, 0.05);
    _last = now;
    // A spring that comes to rest without swinging past.
    const double stiff = g_case_open ? 13 : 16;
    double goal = g_case_open ? OUT : SHUT, off = g_reach - goal, push = g_speed + stiff * off, fade = exp(-stiff * t);
    g_reach = goal + (off + push * t) * fade;
    g_speed = (g_speed - stiff * push * t) * fade;
    bool there = (fabs(g_reach - goal) < 0.3 && fabs(g_speed) < 6) || g_reach > OUT || g_reach < SHUT;  // or it hit the stops
    if (there) { g_reach = MAX(SHUT, MIN(OUT, g_reach)); g_speed = 0; }
    if (there && fabs(g_reach - goal) < 0.3) { g_reach = goal; [self stop]; }
    place_case();
    hear_shut();
}
@end
static HemotypeRoller *g_roller;

// Puts the shut drawer under the panel, on the side with room for it.
static void show_case(void) {
    if (!g_case_window) {
        g_base = [[HemotypeBase alloc] initWithFrame:NSMakeRect(0, 0, 2 * ROOM + OUT + WIDTH, 100)];
        g_base.wantsLayer = YES;
        g_case_window = make_window(g_base);
        g_case_window.level = DRAWER_LEVEL;  // a click on it must not raise it over the panel
        g_case_window.hasShadow = NO;
        NSView *drawer = hemotype_case_view();
        g_rails = [[HemotypeRails alloc] initWithFrame:NSMakeRect(0, 0, MIDDLE, CASE_HEIGHT)];
        g_shade = [[HemotypeShade alloc] initWithFrame:NSMakeRect(0, 0, SHADE, CASE_HEIGHT)];
        g_wall = [[HemotypeWall alloc] initWithFrame:g_base.bounds];
        g_eject = [[HemotypeEject alloc] initWithFrame:NSMakeRect(0, 0, EJECT_ROOM + EJECT_OUT + EJECT_IN, EJECT_HEIGHT + 2 * EJECT_ROOM) key:0 label:@"Vial case"];
        g_eject.toolTip = @"Pops out the drawer with the rest of the vials. Slide it back to close it";
        for (NSView *v in @[g_eject, drawer, g_rails, g_shade, g_wall]) { v.wantsLayer = YES; [g_base addSubview:v]; }
        drawer.shadow = [NSShadow new];
        drawer.layer.shadowRadius = 14;
        drawer.layer.shadowOffset = CGSizeMake(0, -6);
        CGPathRef outline = CGPathCreateWithRect(drawer.bounds, NULL);
        drawer.layer.shadowPath = outline;
        CGPathRelease(outline);
        g_roller = [HemotypeRoller new];
    }
    NSRect panel = g_window.frame, room = (g_window.screen ?: NSScreen.mainScreen).visibleFrame;
    g_case_left = NSMinX(panel) - OUT - EJECT_OUT >= NSMinX(room) || NSMinX(panel) - NSMinX(room) > NSMaxX(room) - NSMaxX(panel);
    [g_shade face];
    g_case.needsDisplay = YES;  // it may have changed sides
    g_eject.needsDisplay = YES;
    fit_case();
    hemotype_rejoin(g_case_window);
    [g_case_window orderWindow:NSWindowBelow relativeTo:g_window.windowNumber];
}

static double g_pull_from, g_pull_x, g_pull_time;

static void hide_case(void) {
    [g_roller stop];
    g_case_open = g_pulling = false;
    g_reach = SHUT;
    g_ajar = false;  // it goes with the panel, without a sound
    if (g_case_window) place_case();
    [g_case_window orderOut:nil];
}

static void move_case(bool open) {
    g_case_open = open;
    refresh_all();
    [g_roller roll];
}

static void toggle_case(void) {
    if (!g_case_window.visible) show_case();
    if (!g_case_open && !case_out()) {  // a spring behind it gives it a kick
        g_speed = 2400;
        play(SOUND_LATCH, 1.7);
    }
    move_case(!g_case_open);
}

// How far out the pointer is.
static double pull_at(NSEvent *e) { return (g_case_left ? -1 : 1) * e.locationInWindow.x; }

static void grab_case(NSEvent *e) {
    [g_roller stop];
    g_pulling = true;
    g_pulled = false;
    g_pull_x = pull_at(e);
    g_pull_from = g_reach - g_pull_x;
    g_pull_time = e.timestamp;
}

static void pull_case(NSEvent *e) {
    if (!g_pulling) return;
    double x = pull_at(e), past = e.timestamp - g_pull_time;
    if (!g_pulled && fabs(x + g_pull_from - g_reach) < 3) return;
    g_pulled = true;
    if (past > 0) g_speed = 0.5 * g_speed + 0.5 * (x - g_pull_x) / past;
    g_pull_x = x;
    g_pull_time = e.timestamp;
    g_reach = MAX(SHUT, MIN(OUT, x + g_pull_from));
    place_case();
    hear_shut();
}

// A click opens or shuts the drawer. A pull lets it roll on to whichever end it was heading for.
static void release_case(NSEvent *e) {
    if (!g_pulling) return;
    g_pulling = false;
    if (!g_pulled) { g_speed = 0; toggle_case(); return; }
    if (e.timestamp - g_pull_time > 0.1) g_speed = 0;  // held still before letting go
    g_speed = MAX(-4000, MIN(4000, g_speed));
    move_case(g_reach + 0.15 * g_speed > OUT / 2.0);
}

// When a click outside the panel last closed it, in seconds since the Mac started.
static double g_left;

// A click anywhere but in the panel closes it. macOS counts the icon as somewhere else too, and may tell of a
// click on it here before or after the icon does, so those are left to the icon.
static void click_away(NSPoint at) {
    if (!g_window.visible || NSPointInRect(at, NSInsetRect(g_item.button.window.frame, 0, -2))) return;
    close_panel();
    g_left = CACurrentMediaTime();
}

static void open_panel(void);

@interface HemotypeMenu : NSObject
@end
@implementation HemotypeMenu
- (void)clicked:(id)sender {
    (void)sender;
    [self pressed:NSApp.currentEvent];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ light_icon(); });  // the button goes out after this
}
- (void)pressed:(NSEvent *)e {
    if (e.type == NSEventTypeRightMouseDown || (e.type == NSEventTypeLeftMouseDown && e.modifierFlags & NSEventModifierFlagControl)) {
        close_panel();
        // The item itself knows where its menu goes, under a menu bar of any height. It has one only for this click,
        // since otherwise every click would open it.
        g_item.menu = choices();
        [g_item.button performClick:nil];  // returns when the menu closes
        g_item.menu = nil;
        light_icon();
        return;
    }
    // On another display the icon is a copy elsewhere, so the same click may have closed the panel just now.
    if (g_window.visible) close_panel();
    else if (CACurrentMediaTime() - g_left > 0.15) open_panel();
}
@end

// The panel drops out of the menu bar, with the drawer behind it, and slows as it arrives. It is solid for most
// of the way, or there would be no movement to see.
static const double DROP = 28, DROP_TIME = 0.28;
static CADisplayLink *g_dropper;
static double g_drop_time, g_drop_last, g_above;  // how far above its place it is now, in whole points, as windows are placed

static void drop_to(double above, double alpha) {
    for (NSWindow *w in @[g_case_window, g_window]) {
        if (above != g_above) [w setFrameOrigin:NSMakePoint(NSMinX(w.frame), NSMinY(w.frame) + above - g_above)];
        if (w.alphaValue != alpha) w.alphaValue = alpha;
    }
    g_above = above;
}

static void stop_drop(void) {
    if (!g_dropper) return;
    [g_dropper invalidate];
    g_dropper = nil;
    drop_to(0, 1);
}

@interface HemotypeDropper : NSObject
@end
@implementation HemotypeDropper
- (void)tick {
    double now = CACurrentMediaTime();
    g_drop_time += MIN(now - g_drop_last, 1 / 60.0);  // the vials' first picture takes a while, and mustn't use it up
    g_drop_last = now;
    double part = g_drop_time / DROP_TIME, left = pow(1 - MIN(1, part), 2.2);
    if (part >= 1) stop_drop();
    else drop_to(round(DROP * left), MIN(1, part * 4));
}
@end

static void start_drop(void) {
    static HemotypeDropper *dropper;
    if (calm()) return;
    if (!dropper) dropper = [HemotypeDropper new];
    g_drop_time = 0;
    g_drop_last = CACurrentMediaTime();
    drop_to(DROP, 0);
    // In step with the screen. A window that can't be seen yet has no clock of its own.
    g_dropper = [(g_window.screen ?: NSScreen.mainScreen) displayLinkWithTarget:dropper selector:@selector(tick)];
    [g_dropper addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

static void open_panel(void) {
    stop_drop();
    NSView *view = hemotype_panel_view();
    if (!g_window) g_window = make_window(view);
    NSWindow *bar = g_item.button.window;
    NSRect b = bar.frame, room = (bar.screen ?: NSScreen.mainScreen).visibleFrame;
    CGFloat x = MIN(MAX(NSMidX(b) - WIDTH / 2.0, NSMinX(room) + LEDGE), NSMaxX(room) - WIDTH - LEDGE);
    [(HemotypePanelView *)view refresh];
    [g_window setFrameTopLeftPoint:NSMakePoint(x, NSMinY(b) - 1)];
    hemotype_rejoin(g_window);
    g_window.alphaValue = calm() ? 1 : 0;  // nothing shows until both are in place
    [g_window makeKeyAndOrderFront:nil];
    show_case();
    start_drop();
    [(HemotypePanelView *)view refresh];  // now that it shows, the vials can move
    [g_window invalidateShadow];
    light_icon();
}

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
    key_prepare();
    g_item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    g_item.button.image = bar_icon();
    g_item.button.toolTip = @"Hemotype. Right-click for shortcuts and Quit";
    g_item.button.accessibilityLabel = @"Hemotype";
    g_item.button.target = menu;
    g_item.button.action = @selector(clicked:);
    [g_item.button sendActionOn:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown];
    [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown
                                           handler:^(NSEvent *e) { (void)e; click_away(NSEvent.mouseLocation); }];
    // Taking the click before the button does keeps the highlight steady. VoiceOver still uses the button's action.
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown handler:^NSEvent *(NSEvent *e) {
        if (!g_item.button.window || e.window != g_item.button.window) return e;
        [menu pressed:e];
        return nil;
    }];
}

static int g_was_on = -1;  // what Blood last sent, or -1 before the saved settings arrive. A control shows its change before that

void hemotype_sync(const int32_t *values, size_t n) {
    @autoreleasepool {
        if (n != V_COUNT) return;
        bool icon = g_was_on != values[V_ON], heard = g_was_on >= 0 && values[V_SOUNDS] && !g_shown[V_SOUNDS];
        g_was_on = values[V_ON];
        memcpy(g_shown, values, sizeof g_shown);
        if (icon) g_item.button.image = bar_icon();
        hemotype_film(g_shown[V_FILMED]);
        if (heard || (icon && g_window.visible)) play(SOUND_CLICK, 1.6);  // the switch tips, or sounds were just turned on
        if (g_window.visible) refresh_all();
    }
}
