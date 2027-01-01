#import "logo.h"

NSColor *rgb(int hex) {
    return [NSColor colorWithSRGBRed:(hex >> 16 & 255) / 255.0 green:(hex >> 8 & 255) / 255.0
                                blue:(hex & 255) / 255.0 alpha:1];
}

// A pointed window: two arcs, each centered on the opposite side.
NSBezierPath *lancet(NSRect r) {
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

// A drop with a long flared point, like an upturned arch.
static NSBezierPath *drop(NSRect r) {
    CGFloat x = NSMinX(r), y = NSMinY(r), w = NSWidth(r), h = NSHeight(r), mid = x + w / 2;
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(mid, y)];
    for (int side = 1; side >= -1; side -= 2) {
        NSPoint (^at)(CGFloat, CGFloat) = ^(CGFloat a, CGFloat b) { return NSMakePoint(mid + side * a * w, y + b * h); };
        if (side == 1) {
            [p curveToPoint:at(0.5, 0.66) controlPoint1:at(0.05, 0.30) controlPoint2:at(0.5, 0.40)];
            [p curveToPoint:at(0, 1) controlPoint1:at(0.5, 0.87) controlPoint2:at(0.28, 1)];
        } else {
            [p curveToPoint:at(0.5, 0.66) controlPoint1:at(0.28, 1) controlPoint2:at(0.5, 0.87)];
            [p curveToPoint:at(0, 0) controlPoint1:at(0.5, 0.40) controlPoint2:at(0.05, 0.30)];
        }
    }
    [p closePath];
    return p;
}

void draw_logo(NSRect r, bool lit) {
    CGFloat w = NSWidth(r), lead = w * 0.026;
    NSColor *dark = rgb(0x08060F), *gold = rgb(lit ? 0xD9B36A : 0x8E7A58);
    [dark set];
    [lancet(r) fill];
    NSRect glass = NSInsetRect(r, w * 0.085, 0);
    glass.origin.y += w * 0.15;
    glass.size.height -= w * 0.235;
    CGFloat x = NSMidX(r), halo = w * 0.35, y = NSMinY(r) + NSHeight(r) * 0.53, far = NSHeight(r);

    [NSGraphicsContext saveGraphicsState];
    [lancet(glass) addClip];
    // Night sky: shards fanned around the drop, with a ring of firelight closest to it.
    static const int SKY[] = {0x2B3F8F, 0x4A2C86, 0x1E2C6B, 0x6B2F8C, 0x25357C, 0x3A2272};
    static const int HALO[] = {0xC2551F, 0xE39A35, 0xA83A1C, 0xD97F2A};
    enum { RAYS = 12 };
    for (int ring = 0; ring < 2; ring++) {
        for (int i = 0; i < RAYS; i++) {
            double a = 2 * M_PI * (i + 0.5) / RAYS, b = a + 2 * M_PI / RAYS;
            CGFloat reach = ring ? halo : far;
            NSBezierPath *p = [NSBezierPath bezierPath];
            [p moveToPoint:NSMakePoint(x, y)];
            if (ring) {
                [p appendBezierPathWithArcWithCenter:NSMakePoint(x, y) radius:reach startAngle:a * 180 / M_PI endAngle:b * 180 / M_PI];
            } else {
                [p lineToPoint:NSMakePoint(x + reach * cos(a), y + reach * sin(a))];
                [p lineToPoint:NSMakePoint(x + reach * cos(b), y + reach * sin(b))];
            }
            [p closePath];
            [rgb(ring ? HALO[i % 4] : SKY[i % 6]) set];
            [p fill];
            p.lineWidth = lead;
            [dark set];
            [p stroke];
        }
    }
    // The drop, cut into facets that catch the light from the upper left.
    NSRect d = NSMakeRect(x - w * 0.19, y - w * 0.37, w * 0.38, w * 0.62);
    NSBezierPath *edge = drop(d);
    [NSGraphicsContext saveGraphicsState];
    [edge addClip];
    NSPoint heart = {x, NSMinY(d) + NSHeight(d) * 0.62};
    const NSPoint rim[] = {{x, NSMinY(d)}, {NSMaxX(d) + w, heart.y - w * 0.3}, {NSMaxX(d) + w, heart.y + w * 0.55},
                           {x, NSMaxY(d) + w}, {NSMinX(d) - w, heart.y + w * 0.55}, {NSMinX(d) - w, heart.y - w * 0.3}};
    static const int RED[] = {0xD81E2C, 0xA30E1C, 0x6E0712, 0x8E0B18, 0xC81826, 0xFF5B55};
    for (int i = 0; i < 6; i++) {
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p moveToPoint:heart];
        [p lineToPoint:rim[i]];
        [p lineToPoint:rim[(i + 1) % 6]];
        [p closePath];
        [rgb(RED[i]) set];
        [p fill];
        p.lineWidth = lead * 0.7;
        [dark set];
        [p stroke];
    }
    [NSGraphicsContext restoreGraphicsState];
    edge.lineWidth = lead * 1.6;
    [dark set];
    [edge stroke];
    if (!lit) {
        [[dark colorWithAlphaComponent:0.66] set];
        NSRectFillUsingOperation(r, NSCompositingOperationSourceOver);
    }
    [NSGraphicsContext restoreGraphicsState];

    NSBezierPath *inner = lancet(glass), *outer = lancet(NSInsetRect(r, lead / 2, lead / 2));
    inner.lineWidth = lead * 0.8;
    outer.lineWidth = lead * 1.4;
    [gold set];
    [inner stroke];
    [outer stroke];
}

void draw_bar_logo(bool lit) {
    NSBezierPath *frame = lancet(NSMakeRect(lit ? 2 : 2.75, lit ? 0.75 : 1.5, lit ? 14 : 12.5, lit ? 18.25 : 16.75));
    NSBezierPath *heart = drop(NSMakeRect(6, 6, 6, 9.5));
    [NSColor.blackColor set];
    if (lit) {
        // Lit: a solid window with the drop cut out of it.
        [frame appendBezierPath:heart];
        frame.windingRule = NSWindingRuleEvenOdd;
        [frame fill];
    } else {
        frame.lineWidth = 1.4;
        [frame stroke];
        [heart fill];
    }
}
