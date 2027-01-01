#import "lab.h"
#import "logo.h"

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
// A domed button, lit from above, in a shallow dish.
static void knob(NSRect r) {
    CGFloat half = NSHeight(r) / 2;
    [NSGraphicsContext saveGraphicsState];
    NSShadow *s = [NSShadow new];
    s.shadowBlurRadius = 4;
    s.shadowOffset = NSMakeSize(0, -1.5);
    s.shadowColor = [NSColor colorWithWhite:0 alpha:0.65];
    [s set];
    fill(r, half, rgb(0xC9CDD0));
    [NSGraphicsContext restoreGraphicsState];
    [[[NSGradient alloc] initWithStartingColor:rgb(0xFFFFFF) endingColor:rgb(0xA9AEB3)] drawInBezierPath:round_rect(r, half) angle:90];
    NSRect dish = NSInsetRect(r, half * 0.24, half * 0.24);
    [[[NSGradient alloc] initWithStartingColor:rgb(0xD3D7DA) endingColor:rgb(0xF6F8F9)] drawInBezierPath:round_rect(dish, NSHeight(dish) / 2) angle:90];
}

// Draws a thin line just inside a rounded shape, fading from `top` to `low`.
static void rim(NSRect r, CGFloat radius, NSColor *top, NSColor *low) {
    [NSGraphicsContext saveGraphicsState];
    NSBezierPath *edge = round_rect(r, radius);
    [edge appendBezierPath:round_rect(NSInsetRect(r, 0.75, 0.75), radius - 0.75)];
    edge.windingRule = NSWindingRuleEvenOdd;
    [edge addClip];
    [[[NSGradient alloc] initWithStartingColor:top endingColor:low] drawInRect:r angle:90];
    [NSGraphicsContext restoreGraphicsState];
}

// The body of a button: dark glass, or pale if it is `strong`. It is lit from above while it is up. Pressed, it
// goes dark and the light is on its lower edge.
static void glass(NSRect r, bool strong, CGFloat down, bool near) {
    r = NSInsetRect(r, 0.5, 0.5);
    CGFloat up = 1 - down, top = (near ? 0.20 : 0.15) * up + 0.03 * down, low = (near ? 0.11 : 0.07) * up + 0.07 * down;
    if (strong) top = (near ? 1 : 0.97) * up + 0.66 * down, low = (near ? 0.84 : 0.78) * up + 0.76 * down;
    [[[NSGradient alloc] initWithStartingColor:lab_ink(top) endingColor:lab_ink(low)] drawInBezierPath:round_rect(r, 10) angle:90];
    if (strong) rim(r, 10, [NSColor colorWithWhite:down > 0.5 ? 0 : 1 alpha:0.5], [NSColor colorWithWhite:down > 0.5 ? 1 : 0 alpha:0.22]);
    else rim(r, 10, lab_ink(0.34 * up + 0.05 * down), lab_ink(0.07 * up + 0.20 * down));
}

void lab_name(NSRect r, NSString *name, CGFloat size, bool picked, CGFloat lit) {
    NSFont *f = lab_font(size, picked ? NSFontWeightSemibold : NSFontWeightMedium);
    CGFloat w = [name sizeWithAttributes:@{NSFontAttributeName: f}].width + 18;
    if (picked) fill(NSMakeRect(NSMidX(r) - w / 2, NSMidY(r) - 10, w, 20), 10, lab_ink(0.92));
    lab_text(name, f, picked ? night() : lab_ink(lit), NSInsetRect(r, -12, 0), NSTextAlignmentCenter);
}

void lab_tape(NSRect r, NSString *name, CGFloat turn, bool bright, bool gone) {
    NSString *text = name.uppercaseString;
    NSFont *font = [NSFont fontWithName:@"DINAlternate-Bold" size:9.5] ?: [NSFont systemFontOfSize:9 weight:NSFontWeightBold];
    NSMutableDictionary *look = [@{NSFontAttributeName: font} mutableCopy];
    const CGFloat gap = 0.9, end = 6;
    CGFloat run = -gap;
    for (NSUInteger i = 0; i < text.length; i++) run += [[text substringWithRange:NSMakeRange(i, 1)] sizeWithAttributes:look].width + gap;
    CGFloat w = run + 2 * end, tall = 14;

    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *t = [NSAffineTransform transform];
    [t translateXBy:NSMidX(r) yBy:NSMidY(r)];
    [t rotateByDegrees:turn];
    [t concat];
    NSRect tape = NSMakeRect(-w / 2, -tall / 2, w, tall);

    // Thin, flat plastic, pressed onto the foam.
    [NSGraphicsContext saveGraphicsState];
    NSShadow *s = [NSShadow new];
    s.shadowBlurRadius = 1.5;
    s.shadowOffset = NSMakeSize(0, -0.75);
    s.shadowColor = [NSColor colorWithWhite:0 alpha:0.8];
    [s set];
    fill(tape, 0.5, rgb(0x0F1011));
    [NSGraphicsContext restoreGraphicsState];
    NSBezierPath *cut = round_rect(NSInsetRect(tape, 0.25, 0.25), 0.25);
    cut.lineWidth = 0.5;
    [lab_ink(0.13) set];
    [cut stroke];
    fill(NSMakeRect(NSMinX(tape), NSMinY(tape), w, 0.5), 0, lab_ink(0.16));  // the light is above

    // The punch turns the plastic white, and leaves a pale haze around each letter. No two hit quite alike.
    CGFloat lit = gone ? 0.34 : bright ? 1 : 0.84, x = NSMinX(tape) + end;
    uint32_t seed = (uint32_t)text.length * 7919 + [text characterAtIndex:0];
    for (NSUInteger i = 0; i < text.length; i++) {
        seed = seed * 1664525 + 1013904223;
        NSString *letter = [text substringWithRange:NSMakeRange(i, 1)];
        NSSize size = [letter sizeWithAttributes:look];
        NSPoint at = NSMakePoint(x, -size.height / 2 + ((seed >> 24 & 15) / 15.0 - 0.5) * 0.5);
        [NSGraphicsContext saveGraphicsState];
        NSShadow *haze = [NSShadow new];
        haze.shadowBlurRadius = 2;
        haze.shadowOffset = NSZeroSize;
        haze.shadowColor = [NSColor colorWithWhite:1 alpha:0.45 * lit];
        [haze set];
        look[NSForegroundColorAttributeName] = [rgb(0xEDEFEE) colorWithAlphaComponent:lit * (0.88 + (seed >> 28) / 15.0 * 0.12)];
        [letter drawAtPoint:at withAttributes:look];
        [NSGraphicsContext restoreGraphicsState];
        x += size.width + gap;
    }
    [NSGraphicsContext restoreGraphicsState];
}

void lab_plain_vial(NSRect r, NSColor *color, bool lit) {
    fill(r, 12, [color colorWithAlphaComponent:lit ? 1 : 0.2]);
}

void lab_track(CGFloat x, CGFloat end, CGFloat at, CGFloat y, NSColor *color, bool live) {
    fill(NSMakeRect(x, y - 2, end - x, 4), 2, lab_ink(live ? 0.15 : 0.08));
    if (live) fill(NSMakeRect(x, y - 2, at - x, 4), 2, color);
    if (live) knob(NSMakeRect(at - 8, y - 8, 16, 16));
    else fill(NSMakeRect(at - 8, y - 8, 16, 16), 8, rgb(0x4A5054));
}

void lab_switch(NSRect r, bool on, NSColor *color) {
    // A channel sunk into the panel, with a lit tube along it when it is on.
    CGFloat half = NSHeight(r) / 2;
    NSBezierPath *channel = round_rect(r, half);
    NSColor *dark = on ? [color blendedColorWithFraction:0.45 ofColor:NSColor.blackColor] : rgb(0x0A0B0D);
    NSColor *pale = on ? [color blendedColorWithFraction:0.10 ofColor:NSColor.whiteColor] : rgb(0x2A2D30);
    [[[NSGradient alloc] initWithColorsAndLocations:dark, 0.0, on ? color : rgb(0x1B1D20), 0.45, pale, 1.0, nil] drawInBezierPath:channel angle:90];
    rim(r, half, [NSColor colorWithWhite:0 alpha:0.55], lab_ink(0.30));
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

void lab_button(NSRect r, NSString *label, bool strong, CGFloat down, bool near) {
    glass(r, strong, down, near);
    lab_text(label, lab_font(13, NSFontWeightMedium), strong ? night() : lab_ink(0.95), r, NSTextAlignmentCenter);
}

NSBezierPath *lab_card(NSSize size, CGFloat top) {
    return round_rect(NSMakeRect(4, top, size.width - 8, size.height - top - 1), 24);
}

void lab_case(NSBezierPath *card) {
    [rgb(0x0D0F11) set];  // ROOM in scene.m, so the picture has no edge
    [card fill];
}

void lab_meter(NSRect r, CGFloat part, NSColor *color) {
    fill(r, NSHeight(r) / 2, lab_ink(0.12));
    if (part > 0) fill(NSMakeRect(NSMinX(r), NSMinY(r), MAX(NSHeight(r), NSWidth(r) * part), NSHeight(r)), NSHeight(r) / 2, color);
}

void lab_group(CGFloat width, CGFloat top, CGFloat bottom) {
    fill(NSMakeRect(14, top, width - 28, bottom - top), 16, lab_ink(0.055));
}

void lab_steel(NSRect r, CGFloat radius, CGFloat bright, bool upright) {
    NSBezierPath *p = round_rect(r, radius);
    NSColor *(^tone)(CGFloat) = ^(CGFloat v) { return [NSColor colorWithSRGBRed:v * bright green:v * bright * 1.015 blue:v * bright * 1.04 alpha:1]; };
    NSGradient *g = [[NSGradient alloc] initWithColorsAndLocations:tone(0.78), 0.0, tone(0.52), 0.18, tone(0.36), 0.5, tone(0.47), 0.82, tone(0.22), 1.0, nil];
    [g drawInBezierPath:p angle:upright ? 0 : 90];
    [NSGraphicsContext saveGraphicsState];
    [p addClip];
    // Brushed along its length.
    uint32_t seed = 7;
    CGFloat across = upright ? NSWidth(r) : NSHeight(r);
    for (CGFloat at = 0; at < across; at += 0.5) {
        seed = seed * 1664525 + 1013904223;
        [[NSColor colorWithWhite:seed >> 31 ? 1 : 0 alpha:0.05 * (seed >> 24 & 127) / 127.0] set];
        NSRectFillUsingOperation(upright ? NSMakeRect(NSMinX(r) + at, NSMinY(r), 0.5, NSHeight(r)) : NSMakeRect(NSMinX(r), NSMinY(r) + at, NSWidth(r), 0.5), NSCompositingOperationSourceOver);
    }
    p.lineWidth = 1;
    [[NSColor colorWithWhite:0 alpha:0.55] set];
    [p stroke];
    [NSGraphicsContext restoreGraphicsState];
}

void lab_recess(NSRect r, CGFloat radius) {
    fill(NSOffsetRect(r, 0, 0.75), radius, lab_ink(0.28));  // its lower edge catches the light
    fill(r, radius, rgb(0x07080A));
}

void lab_key(NSRect r, NSString *label, NSColor *lamp, CGFloat down, bool near, int way) {
    glass(r, false, down, near);
    CGFloat y = NSMidY(r);
    NSRect light = NSMakeRect(NSMinX(r) + 13, y - 3, 6, 6);
    [NSGraphicsContext saveGraphicsState];
    if (lamp) {
        NSShadow *s = [NSShadow new];
        s.shadowBlurRadius = 7;
        s.shadowOffset = NSZeroSize;
        s.shadowColor = lamp;
        [s set];
    }
    fill(light, 3, lamp ?: lab_ink(0.22));
    [NSGraphicsContext restoreGraphicsState];
    lab_text(label, lab_font(13, NSFontWeightMedium), lab_ink(0.95), NSMakeRect(NSMinX(r) + 27, NSMinY(r), NSWidth(r) - 46, NSHeight(r)), NSTextAlignmentLeft);
    CGFloat x = NSMaxX(r) - 15;
    NSBezierPath *v = [NSBezierPath bezierPath];
    [v moveToPoint:NSMakePoint(x - way * 2, y - 4)];
    [v lineToPoint:NSMakePoint(x + way * 2, y)];
    [v lineToPoint:NSMakePoint(x - way * 2, y + 4)];
    v.lineWidth = 1.5;
    v.lineCapStyle = NSLineCapStyleRound;
    v.lineJoinStyle = NSLineJoinStyleRound;
    [lab_ink(near ? 0.8 : 0.5) set];
    [v stroke];
}

void lab_drawer(NSRect r, NSRect plate) {
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:rgb(0x24272B) endingColor:rgb(0x15171A)];
    [g drawInRect:r angle:90];
    [lab_ink(0.22) set];
    NSRectFillUsingOperation(NSMakeRect(NSMinX(r), NSMinY(r), NSWidth(r), 0.75), NSCompositingOperationSourceOver);
    lab_recess(plate, 9);
    fill(NSInsetRect(plate, 0.75, 0.75), 8.5, rgb(0x0F1113));
}

void lab_well(NSRect r, CGFloat radius) {
    NSBezierPath *hole = round_rect(r, radius), *around = [NSBezierPath bezierPathWithRect:NSInsetRect(r, -30, -30)];
    [around appendBezierPath:hole];
    around.windingRule = NSWindingRuleEvenOdd;
    [NSGraphicsContext saveGraphicsState];
    [hole addClip];
    NSShadow *s = [NSShadow new];
    s.shadowBlurRadius = 11;
    s.shadowOffset = NSMakeSize(0, -4);
    s.shadowColor = [NSColor colorWithWhite:0 alpha:0.95];
    [s set];
    [NSColor.blackColor set];
    [around fill];
    [NSGraphicsContext restoreGraphicsState];
    // The lip around it: dark above, and catching the light below.
    [NSGraphicsContext saveGraphicsState];
    NSBezierPath *lip = round_rect(NSInsetRect(r, 0.5, 0.5), radius - 0.5);
    [[NSBezierPath bezierPathWithRect:NSMakeRect(NSMinX(r), NSMaxY(r) - 2, NSWidth(r), 2)] addClip];
    [lab_ink(0.30) set];
    [lip stroke];
    [NSGraphicsContext restoreGraphicsState];
}

void lab_bevel(NSRect r, CGFloat radius) {
    const CGFloat wide = 3.5;
    NSBezierPath *ring = round_rect(r, radius), *face = round_rect(NSInsetRect(r, wide, wide), radius - wide);
    [ring appendBezierPath:face];
    ring.windingRule = NSWindingRuleEvenOdd;
    NSGradient *g = [[NSGradient alloc] initWithColorsAndLocations:rgb(0x7B8086), 0.0, rgb(0x474B50), 0.03, rgb(0x34373B), 0.5, rgb(0x1D1F22), 0.97, rgb(0x141517), 1.0, nil];
    [g drawInBezierPath:ring angle:90];
    face.lineWidth = 1;
    [[NSColor colorWithWhite:0 alpha:0.6] set];
    [face stroke];
    NSBezierPath *edge = round_rect(NSInsetRect(r, 0.25, 0.25), radius - 0.25);
    edge.lineWidth = 0.5;
    [lab_ink(0.28) set];
    [edge stroke];
}

void lab_base(NSRect r, CGFloat radius) {
    NSGradient *g = [[NSGradient alloc] initWithColorsAndLocations:rgb(0x5A5F65), 0.0, rgb(0x3A3E43), 0.04, rgb(0x2C2F33), 0.9, rgb(0x191B1D), 1.0, nil];
    [g drawInBezierPath:round_rect(r, radius) angle:90];
    NSBezierPath *edge = round_rect(NSInsetRect(r, 0.5, 0.5), radius - 0.5);
    [[NSColor colorWithWhite:0 alpha:0.6] set];
    [edge stroke];
    edge = round_rect(NSInsetRect(r, 1.25, 1.25), radius - 1.25);
    edge.lineWidth = 0.5;
    [lab_ink(0.22) set];
    [edge stroke];
}

void lab_slit(NSRect r) {
    fill(NSMakeRect(NSMinX(r), NSMaxY(r), NSWidth(r), 0.75), 0, lab_ink(0.42));
    fill(r, 0, rgb(0x030404));
}
