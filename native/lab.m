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
// The plain white knob of a slider or a small switch.
static void dot(NSRect r) {
    [NSGraphicsContext saveGraphicsState];
    NSShadow *s = [NSShadow new];
    s.shadowBlurRadius = 4;
    s.shadowOffset = NSMakeSize(0, -1);
    s.shadowColor = [NSColor colorWithWhite:0 alpha:0.5];
    [s set];
    fill(r, NSHeight(r) / 2, rgb(0xF4F6F7));
    [NSGraphicsContext restoreGraphicsState];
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
    if (live) dot(NSMakeRect(at - 8, y - 8, 16, 16));
    else fill(NSMakeRect(at - 8, y - 8, 16, 16), 8, rgb(0x4A5054));
}

void lab_switch(NSRect r, bool on, NSColor *color) {
    fill(r, NSHeight(r) / 2, on ? color : lab_ink(0.18));
    CGFloat d = NSHeight(r) - 4;
    dot(NSMakeRect(on ? NSMaxX(r) - d - 2 : NSMinX(r) + 2, NSMinY(r) + 2, d, d));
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

void lab_button(NSRect r, NSString *label, bool strong, CGFloat down) {
    fill(NSInsetRect(r, 4, 5), 9, strong ? lab_ink(0.95 - 0.25 * down) : lab_ink(0.13 - 0.06 * down));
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

// Red anodized aluminium at a brightness from 0 to 1. Metal tints its own highlights, and only the brightest go pale.
static NSColor *anodized(CGFloat v) {
    static NSGradient *g;
    if (!g) g = [[NSGradient alloc] initWithColorsAndLocations:rgb(0x140103), 0.0, rgb(0x5A060B), 0.25, rgb(0xB0131B), 0.50, rgb(0xEE4A48), 0.74, rgb(0xFFC9C0), 1.0, nil];
    return [g interpolatedColorAtLocation:MAX(0, MIN(1, v))];
}

void lab_eject(NSRect r, bool left) {
    const CGFloat radius = 3, w = NSWidth(r), h = NSHeight(r), x = NSMinX(r), y = NSMinY(r);
    const CGFloat edge = 4, tooth = 3, deep = 0.75;  // how much of the edge shows, and its knurling
    [NSGraphicsContext saveGraphicsState];
    if (!left) {  // the same, turned around
        NSAffineTransform *t = [NSAffineTransform transform];
        [t translateXBy:2 * NSMidX(r) yBy:0];
        [t scaleXBy:-1 yBy:1];
        [t concat];
    }
    // A flat slab. The knurling nicks the outline of its outer edge.
    const int teeth = (int)((h - 2 * radius - 2) / tooth);
    const CGFloat first = NSMidY(r) - teeth * tooth / 2;
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(x + w, y)];
    [p lineToPoint:NSMakePoint(x + radius, y)];
    [p curveToPoint:NSMakePoint(x, y + radius) controlPoint1:NSMakePoint(x + radius * 0.45, y) controlPoint2:NSMakePoint(x, y + radius * 0.45)];
    for (int i = 0; i <= teeth; i++) {
        [p lineToPoint:NSMakePoint(x + deep, first + i * tooth)];
        if (i < teeth) [p lineToPoint:NSMakePoint(x, first + (i + 0.5) * tooth)];
    }
    [p lineToPoint:NSMakePoint(x, y + h - radius)];
    [p curveToPoint:NSMakePoint(x + radius, y + h) controlPoint1:NSMakePoint(x, y + h - radius * 0.45) controlPoint2:NSMakePoint(x + radius * 0.45, y + h)];
    [p lineToPoint:NSMakePoint(x + w, y + h)];
    [p closePath];
    [NSGraphicsContext saveGraphicsState];
    NSShadow *s = [NSShadow new];
    s.shadowBlurRadius = 5;
    s.shadowOffset = NSMakeSize(0, -2);
    s.shadowColor = [NSColor colorWithWhite:0 alpha:0.75];
    [s set];
    [anodized(0.1) set];
    [p fill];
    [NSGraphicsContext restoreGraphicsState];
    [NSGraphicsContext saveGraphicsState];
    [p addClip];
    // The edge turns away from the eye, so it is darker, and its pyramids are seen from the side: narrow, in two rows.
    [[[NSGradient alloc] initWithStartingColor:anodized(0.22) endingColor:anodized(0.10)] drawInRect:r angle:90];
    for (int row = 0; row < 2; row++) for (int i = 0; i <= teeth; i++) {
        CGFloat wide = row ? 2.6 : 2, mid = x + (row ? 2.6 : 0.9), at = first + (i + (row ? 0 : 0.5)) * tooth;
        CGFloat base = (row ? 0.52 : 0.44) - 0.14 * (at - y) / h, half = tooth / 2;
        for (int low = 0; low < 2; low++) {  // the upper side faces the light
            NSBezierPath *f = [NSBezierPath bezierPath];
            [f moveToPoint:NSMakePoint(mid - wide / 2, at)];
            [f lineToPoint:NSMakePoint(mid, at + (low ? half : -half))];
            [f lineToPoint:NSMakePoint(mid + wide / 2, at)];
            [f closePath];
            [anodized(base + (low ? -0.22 : 0.24)) set];
            [f fill];
        }
    }
    // The face: flat, so it mirrors what is around it in broad bands: the lamp above, the dark room, and a little of the desk.
    NSRect face = NSMakeRect(x + edge, y + 1, w, h - 2);
    NSBezierPath *front = round_rect(face, radius - 1);
    [[[NSGradient alloc] initWithColorsAndLocations:anodized(0.60), 0.0, anodized(0.80), 0.16, anodized(0.58), 0.34, anodized(0.38), 0.58, anodized(0.50), 0.80, anodized(0.34), 1.0, nil] drawInBezierPath:front angle:90];
    [NSGraphicsContext saveGraphicsState];
    [front addClip];
    uint32_t grain = 1854;  // brushed along its length
    for (CGFloat i = 0; i < w - edge; i += 0.5) for (CGFloat at = 0; at < h;) {
        grain = grain * 1664525 + 1013904223;
        CGFloat run = 6 + (grain >> 24) / 10.0, tone = ((grain >> 12) & 255) / 255.0 - 0.5;
        fill(NSMakeRect(NSMinX(face) + i, y + at, 0.5, run), 0, [NSColor colorWithWhite:tone > 0 ? 1 : 0 alpha:fabs(tone) * 0.16]);
        at += run;
    }
    [NSGraphicsContext restoreGraphicsState];
    // The bevel around the face is cut after the color, so it is the brightest line on it.
    fill(NSMakeRect(NSMinX(face), y + 2.5, 0.75, h - 5), 0.3, [anodized(0.92) colorWithAlphaComponent:0.85]);
    fill(NSMakeRect(NSMinX(face) + 1, y + 0.75, w, 0.75), 0, [anodized(1) colorWithAlphaComponent:0.85]);
    fill(NSMakeRect(NSMinX(face) + 0.5, y + h - 1.5, w, 1.5), 0, [NSColor colorWithWhite:0 alpha:0.45]);
    [NSGraphicsContext restoreGraphicsState];
    p.lineWidth = 0.5;
    [[NSColor colorWithWhite:0 alpha:0.55] set];
    [p stroke];
    [NSGraphicsContext restoreGraphicsState];
}

void lab_recess(NSRect r, CGFloat radius) {
    fill(NSOffsetRect(r, 0, 0.75), radius, lab_ink(0.28));  // its lower edge catches the light
    fill(r, radius, rgb(0x07080A));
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

// A hairline that thins out toward its ends and bends a little. Its lower lip catches the light.
static void hairline(NSPoint at, CGFloat turn, CGFloat length, CGFloat strength) {
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *t = [NSAffineTransform transform];
    [t translateXBy:at.x yBy:at.y];
    [t rotateByDegrees:turn];
    [t concat];
    for (int lip = 0; lip < 2; lip++) {
        CGFloat y = lip ? 0.5 : 0, bend = MIN(length * 0.03, 0.6), half = length / 2;
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p moveToPoint:NSMakePoint(-half, y)];
        [p curveToPoint:NSMakePoint(half, y) controlPoint1:NSMakePoint(-half * 0.3, y + bend - 0.35) controlPoint2:NSMakePoint(half * 0.4, y + bend - 0.35)];
        [p curveToPoint:NSMakePoint(-half, y) controlPoint1:NSMakePoint(half * 0.4, y + bend + 0.35) controlPoint2:NSMakePoint(-half * 0.3, y + bend + 0.35)];
        [lip ? lab_ink(strength) : [NSColor colorWithWhite:0 alpha:MIN(1, strength * 1.3)] set];
        [p fill];
    }
    [NSGraphicsContext restoreGraphicsState];
}

void lab_scuff(NSPoint at, CGFloat turn, CGFloat length, int lines, CGFloat strength) {
    uint32_t seed = (uint32_t)(at.x * 31 + at.y * 17) + 5;
    for (int i = 0; i < lines; i++) {
        CGFloat r[4];
        for (int k = 0; k < 4; k++) { seed = seed * 1664525 + 1013904223; r[k] = (seed >> 20) / 4095.0; }
        CGFloat part = i ? 0.25 + 0.5 * r[0] : 1;  // one long mark, and shorter ones beside it
        hairline(NSMakePoint(at.x + (i ? (r[1] - 0.5) * length * 0.5 : 0), at.y + (i ? (r[2] - 0.5) * 2.2 * lines : 0)), turn + (i ? (r[3] - 0.5) * 9 : 0), length * part, strength * (i ? 0.45 + 0.4 * r[0] : 1));
    }
}

void lab_rub(NSRect r, CGFloat radius, NSPoint at, CGFloat reach, CGFloat strength) {
    // The bare strip is ragged: wider here and there, and gone at its ends.
    uint32_t seed = (uint32_t)(at.x * 13 + at.y * 29) + 3;
    for (int i = 0; i < 9; i++) {
        seed = seed * 1664525 + 1013904223;
        CGFloat off = ((i + 0.5) / 4.5 - 1) * reach, wide = 0.7 + 1.4 * (seed >> 24) / 255.0, spread = reach * (0.16 + 0.22 * (seed >> 16 & 255) / 255.0);
        CGFloat fade = strength * (1 - fabs(off) / reach);
        NSBezierPath *rim = round_rect(r, radius);
        [rim appendBezierPath:round_rect(NSInsetRect(r, wide, wide), MAX(0, radius - wide))];
        rim.windingRule = NSWindingRuleEvenOdd;
        [NSGraphicsContext saveGraphicsState];
        [rim addClip];
        // Along the rim: to the side on a level edge, up and down on an upright one, and both around a corner.
        bool level = at.x > NSMinX(r) + radius && at.x < NSMaxX(r) - radius, upright = at.y > NSMinY(r) + radius && at.y < NSMaxY(r) - radius;
        CGFloat bend = (at.x < NSMidX(r)) == (at.y < NSMidY(r)) ? -1 : 1;
        NSPoint spot = level ? NSMakePoint(at.x + off, at.y) : upright ? NSMakePoint(at.x, at.y + off) : NSMakePoint(at.x + off * 0.7, at.y + bend * off * 0.7);
        NSGradient *g = [[NSGradient alloc] initWithStartingColor:[rgb(0xC9CDD1) colorWithAlphaComponent:fade] endingColor:[rgb(0xC9CDD1) colorWithAlphaComponent:0]];
        [g drawFromCenter:spot radius:0 toCenter:spot radius:spread + 2 options:0];
        [NSGraphicsContext restoreGraphicsState];
    }
}

void lab_wall(NSRect front, CGFloat radius, NSRect back, CGFloat wider) {
    NSBezierPath *(^ring)(CGFloat) = ^(CGFloat t) {  // the body's outline, `t` of the way back
        CGFloat (^mix)(CGFloat, CGFloat) = ^(CGFloat a, CGFloat b) { return a + (b - a) * t; };
        CGFloat x = mix(NSMinX(front), NSMinX(back)), y = mix(NSMinY(front), NSMinY(back));
        return round_rect(NSMakeRect(x, y, mix(NSMaxX(front), NSMaxX(back)) - x, mix(NSMaxY(front), NSMaxY(back)) - y), mix(radius, wider));
    };
    // Painted from the back to the front, each step a little lighter: it falls away into the dark.
    const int steps = 40;
    for (int i = steps; i >= 0; i--) {
        CGFloat t = i / (CGFloat)steps, v = 0.30 - 0.15 * t;
        if (t < 0.07) v = 0.46;  // the front edge is cut, and catches the light
        NSColor *(^tone)(CGFloat) = ^(CGFloat k) { return [NSColor colorWithSRGBRed:v * k green:v * k * 1.03 blue:v * k * 1.08 alpha:1]; };
        NSGradient *g = [[NSGradient alloc] initWithColorsAndLocations:tone(1.9), 0.0, tone(1.1), 0.04, tone(1.0), 0.5, tone(0.85), 0.95, tone(0.55), 1.0, nil];
        [g drawInBezierPath:ring(t) angle:90];
    }
    // The seam where the two halves of the body meet.
    NSBezierPath *seam = ring(0.62), *lip = ring(0.69);
    seam.lineWidth = 1;
    [[NSColor colorWithWhite:0 alpha:0.7] set];
    [seam stroke];
    lip.lineWidth = 0.5;
    [lab_ink(0.20) set];
    [lip stroke];
    NSBezierPath *end = ring(1);
    end.lineWidth = 1;
    [[NSColor colorWithWhite:0 alpha:0.8] set];
    [end stroke];
}
