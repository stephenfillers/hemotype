#import "lab.h"
#import "logo.h"

static const int ACCENT[] = {0xE2D2AA, 0xFFAE2B, 0xFF6A2C, 0xF02A42};

bool lab_style(void) {
    static int lab = -1;
    if (lab < 0) {
        const char *s = getenv("BLOODLEAF_STYLE");
        lab = s && !strcmp(s, "lab");
    }
    return lab;
}

static CGFloat g_drained;
void lab_drained(CGFloat amount) { g_drained = amount; }
NSColor *lab_fluid(int look) {
    return [rgb(ACCENT[look & 3]) blendedColorWithFraction:0.7 * g_drained ofColor:rgb(0xF2F0EC)];
}
NSColor *lab_ink(CGFloat alpha) { return [rgb(0xF0F4F6) colorWithAlphaComponent:alpha]; }
// Digits keep one width, so values don't jitter while a slider moves.
NSFont *lab_font(CGFloat size, NSFontWeight weight) { return [NSFont monospacedDigitSystemFontOfSize:size weight:weight]; }

static NSColor *night(void) { return rgb(0x0D0F11); }

static NSBezierPath *round_rect(NSRect r, CGFloat radius) {
    return [NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius];
}
static void fill(NSRect r, CGFloat radius, NSColor *color) {
    [color set];
    [round_rect(r, radius) fill];
}

void lab_text(NSString *s, NSFont *font, NSColor *color, NSRect r, NSTextAlignment align) {
    NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
    p.alignment = align;
    p.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *look = @{NSFontAttributeName: font, NSForegroundColorAttributeName: color, NSParagraphStyleAttributeName: p};
    CGFloat h = [s sizeWithAttributes:look].height;
    [s drawInRect:NSMakeRect(r.origin.x, r.origin.y + (r.size.height - h) / 2, r.size.width, h) withAttributes:look];
}

// A pale knob that floats just above the surface.
static void knob(NSRect r) {
    [NSGraphicsContext saveGraphicsState];
    NSShadow *s = [NSShadow new];
    s.shadowBlurRadius = 4;
    s.shadowOffset = NSMakeSize(0, -1);
    s.shadowColor = [NSColor colorWithWhite:0 alpha:0.5];
    [s set];
    fill(r, NSHeight(r) / 2, rgb(0xF4F6F7));
    [NSGraphicsContext restoreGraphicsState];
}

void lab_name(NSRect r, NSString *name, bool picked, bool near) {
    NSFont *f = lab_font(11.5, picked ? NSFontWeightSemibold : NSFontWeightMedium);
    CGFloat w = [name sizeWithAttributes:@{NSFontAttributeName: f}].width + 18;
    if (picked) fill(NSMakeRect(NSMidX(r) - w / 2, NSMidY(r) - 10, w, 20), 10, lab_ink(0.92));
    lab_text(name, f, picked ? night() : lab_ink(near ? 1 : 0.66), NSInsetRect(r, -6, 0), NSTextAlignmentCenter);
}

void lab_plain_vial(NSRect r, int look, bool lit) {
    fill(r, 12, [rgb(ACCENT[look & 3]) colorWithAlphaComponent:lit ? 1 : 0.2]);
}

void lab_track(CGFloat x, CGFloat end, CGFloat at, CGFloat y, NSColor *color, bool live) {
    fill(NSMakeRect(x, y - 2, end - x, 4), 2, lab_ink(live ? 0.15 : 0.08));
    if (live) fill(NSMakeRect(x, y - 2, at - x, 4), 2, color);
    if (live) knob(NSMakeRect(at - 8, y - 8, 16, 16));
    else fill(NSMakeRect(at - 8, y - 8, 16, 16), 8, rgb(0x4A5054));
}

void lab_switch(NSRect r, bool on, NSColor *color) {
    fill(r, NSHeight(r) / 2, on ? color : lab_ink(0.18));
    CGFloat d = NSHeight(r) - 4;
    knob(NSMakeRect(on ? NSMaxX(r) - d - 2 : NSMinX(r) + 2, NSMinY(r) + 2, d, d));
}

void lab_field(NSRect r, NSString *value, bool live) {
    fill(r, 7, lab_ink(live ? 0.09 : 0.04));
    lab_text(value, lab_font(13, NSFontWeightRegular), lab_ink(live ? 0.95 : 0.35),
             NSMakeRect(NSMinX(r) + 10, NSMinY(r), NSWidth(r) - 28, NSHeight(r)), NSTextAlignmentLeft);
    CGFloat x = NSMaxX(r) - 13, y = NSMidY(r);
    NSBezierPath *v = [NSBezierPath bezierPath];
    for (int side = -1; side <= 1; side += 2) {
        [v moveToPoint:NSMakePoint(x - 2.8, y + side * 2.2)];
        [v lineToPoint:NSMakePoint(x, y + side * 5)];
        [v lineToPoint:NSMakePoint(x + 2.8, y + side * 2.2)];
    }
    v.lineWidth = 1.3;
    v.lineCapStyle = NSLineCapStyleRound;
    v.lineJoinStyle = NSLineJoinStyleRound;
    [lab_ink(live ? 0.5 : 0.2) set];
    [v stroke];
}

void lab_button(NSRect r, NSString *label, bool strong) {
    fill(r, 10, strong ? lab_ink(0.95) : lab_ink(0.10));
    lab_text(label, lab_font(13, NSFontWeightMedium), strong ? night() : lab_ink(0.95), r, NSTextAlignmentCenter);
}

NSBezierPath *lab_card(NSSize size, CGFloat top) {
    return round_rect(NSMakeRect(4, top, size.width - 8, size.height - top - 1), 24);
}

void lab_case(NSBezierPath *card) {
    [rgb(0x0D0F11) set];  // ROOM in scene.m, so the picture has no edge
    [card fill];
}

void lab_group(CGFloat width, CGFloat top, CGFloat bottom) {
    fill(NSMakeRect(14, top, width - 28, bottom - top), 16, lab_ink(0.055));
}

void lab_rim(NSBezierPath *card) {
    [NSGraphicsContext saveGraphicsState];
    [card addClip];
    card.lineWidth = 1.6;
    [lab_ink(0.16) set];
    [card stroke];
    [NSGraphicsContext restoreGraphicsState];
}
