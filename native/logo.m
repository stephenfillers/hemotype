#import "logo.h"

NSColor *rgb(int hex) {
    return [NSColor colorWithSRGBRed:(hex >> 16 & 255) / 255.0 green:(hex >> 8 & 255) / 255.0
                                blue:(hex & 255) / 255.0 alpha:1];
}

// The leaf: a drop of blood whose point bends like a living tip. All of its parts are laid out in
// `r`, the blade without its stem, and `T` lists where the side veins leave the midrib.
static const CGFloat BEND = 0.10;
static const CGFloat T[] = {0.40, 0.58, 0.76, 0.93};
enum { VEINS = sizeof T / sizeof *T };

static NSPoint in(NSRect r, CGFloat x, CGFloat y) {
    return NSMakePoint(NSMidX(r) + x * NSWidth(r), NSMinY(r) + y * NSHeight(r));
}

static NSBezierPath *blade(NSRect r) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:in(r, BEND, 0)];
    [p curveToPoint:in(r, 0.5, 0.6) controlPoint1:in(r, 0.02 + BEND * 0.5, 0.2) controlPoint2:in(r, 0.5, 0.34)];
    [p curveToPoint:in(r, 0, 1) controlPoint1:in(r, 0.5, 0.84) controlPoint2:in(r, 0.2, 0.95)];
    [p curveToPoint:in(r, -0.5, 0.6) controlPoint1:in(r, -0.2, 0.95) controlPoint2:in(r, -0.5, 0.84)];
    [p curveToPoint:in(r, BEND, 0) controlPoint1:in(r, -0.5, 0.34) controlPoint2:in(r, -0.06 + BEND * 0.2, 0.24)];
    [p closePath];
    return p;
}

static NSBezierPath *midrib(NSRect r) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:in(r, 0, 1)];
    [p curveToPoint:in(r, BEND, 0) controlPoint1:in(r, -0.03, 0.6) controlPoint2:in(r, 0, 0.3)];
    return p;
}

// A side vein leaving the midrib at height `t`, to the right (1) or the left (-1).
static NSBezierPath *vein(NSRect r, CGFloat t, int side) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:in(r, -0.01, t)];
    [p curveToPoint:in(r, side * 0.6, t - 0.27) controlPoint1:in(r, side * 0.2, t - 0.04) controlPoint2:in(r, side * 0.45, t - 0.14)];
    return p;
}

static NSBezierPath *stem(NSRect r) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:in(r, 0, 0.99)];
    [p curveToPoint:in(r, 0.15, 1.11) controlPoint1:in(r, 0, 1.08) controlPoint2:in(r, 0.05, 1.13)];
    return p;
}

static void trace(NSBezierPath *p, CGFloat width, NSColor *color) {
    p.lineWidth = width;
    p.lineCapStyle = NSLineCapStyleRound;
    p.lineJoinStyle = NSLineJoinStyleRound;
    [color set];
    [p stroke];
}

void draw_logo(NSRect box, bool lit) {
    CGFloat edge = NSWidth(box) * 0.05;
    NSRect r = NSMakeRect(NSMinX(box) + edge, NSMinY(box) + edge, NSWidth(box) - 2 * edge, NSHeight(box) * 0.84);
    CGFloat w = NSWidth(r), lead = w * 0.024;
    NSColor *dark = rgb(0x0A0712), *gold = rgb(lit ? 0xD9B36A : 0x8E7A58);
    NSBezierPath *outline = blade(r);
    trace(stem(r), lead * 2.4, gold);

    [NSGraphicsContext saveGraphicsState];
    [outline addClip];
    // Red glass from the tip down, brighter on the left where the light falls.
    static const int LEFT[] = {0xFF7A66, 0xF0404A, 0xD81E2C, 0xB81222, 0x8E0B18};
    static const int RIGHT[] = {0xD81E2C, 0xB81222, 0x9A0D1C, 0x780814, 0x56040D};
    for (int side = 1; side >= -1; side -= 2) {
        [NSGraphicsContext saveGraphicsState];
        if (side < 0) {
            NSBezierPath *half = midrib(r);
            [half lineToPoint:in(r, -2, -1)];
            [half lineToPoint:in(r, -2, 1.5)];
            [half lineToPoint:in(r, 0, 1.5)];
            [half closePath];
            [half addClip];
        }
        const int *glass = side < 0 ? LEFT : RIGHT;
        [rgb(glass[0]) set];
        NSRectFill(NSInsetRect(r, -lead, -lead));
        for (int i = 0; i < VEINS; i++) {
            // Everything below this vein; the next one paints over the rest.
            NSBezierPath *p = vein(r, T[i], side);
            [p lineToPoint:in(r, side, 1.4)];
            [p lineToPoint:in(r, -side * 0.1, 1.4)];
            [p lineToPoint:in(r, -side * 0.1, T[i])];
            [p closePath];
            [rgb(glass[i + 1]) set];
            [p fill];
        }
        [NSGraphicsContext restoreGraphicsState];
    }
    if (!lit) {
        [[dark colorWithAlphaComponent:0.62] set];
        NSRectFillUsingOperation(NSInsetRect(r, -lead, -lead), NSCompositingOperationSourceOver);
    }
    for (int i = 0; i < VEINS; i++) {
        for (int side = -1; side <= 1; side += 2) trace(vein(r, T[i], side), lead, dark);
    }
    trace(midrib(r), lead * 1.5, dark);
    [NSGraphicsContext restoreGraphicsState];
    trace(outline, lead * 2.4, dark);
    trace(blade(NSInsetRect(r, -lead * 1.5, -lead * 1.5)), lead, gold);
}

void draw_bar_logo(bool lit) {
    NSRect r = NSMakeRect(3, 1.5, 12, 14.5);
    NSColor *black = NSColor.blackColor;
    trace(stem(r), 1.5, black);
    if (!lit) {
        trace(blade(NSInsetRect(r, 0.5, 0.5)), 1.3, black);
        NSBezierPath *rib = [NSBezierPath bezierPath];
        [rib moveToPoint:in(r, 0, 1)];
        [rib lineToPoint:in(r, 0, 0.45)];
        trace(rib, 1.2, black);
        return;
    }
    // Lit: a solid leaf with the midrib and one pair of veins cut out. More would blur at this size.
    [black set];
    [blade(r) fill];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext.compositingOperation = NSCompositingOperationDestinationOut;
    NSBezierPath *rib = [NSBezierPath bezierPath];
    [rib moveToPoint:in(r, 0, 0.88)];
    [rib lineToPoint:in(r, 0.01, 0.34)];
    trace(rib, 1.1, black);
    for (int side = -1; side <= 1; side += 2) {
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p moveToPoint:in(r, 0, 0.74)];
        [p lineToPoint:in(r, side * 0.27, 0.53)];
        trace(p, 1.1, black);
    }
    [NSGraphicsContext restoreGraphicsState];
}
