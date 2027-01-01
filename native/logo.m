#import "logo.h"

NSColor *rgb(int hex) {
    return [NSColor colorWithSRGBRed:(hex >> 16 & 255) / 255.0 green:(hex >> 8 & 255) / 255.0
                                blue:(hex & 255) / 255.0 alpha:1];
}

static void trace(NSBezierPath *p, CGFloat width, NSColor *color) {
    p.lineWidth = width;
    p.lineCapStyle = NSLineCapStyleRound;
    p.lineJoinStyle = NSLineJoinStyleRound;
    [color set];
    [p stroke];
}

void draw_bar_logo(bool lit) {
    NSColor *black = NSColor.blackColor;
    [black set];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(5.25, 1, 7.5, 3.25) xRadius:1 yRadius:1] fill];
    NSBezierPath *glass = [NSBezierPath bezierPath];
    [glass moveToPoint:NSMakePoint(7, 4.2)];
    [glass lineToPoint:NSMakePoint(7, 5.6)];
    [glass curveToPoint:NSMakePoint(4.5, 8.6) controlPoint1:NSMakePoint(7, 6.8) controlPoint2:NSMakePoint(4.5, 7)];
    [glass lineToPoint:NSMakePoint(4.5, 16.6)];
    [glass appendBezierPathWithArcFromPoint:NSMakePoint(4.5, 18.6) toPoint:NSMakePoint(9, 18.6) radius:2];
    [glass appendBezierPathWithArcFromPoint:NSMakePoint(13.5, 18.6) toPoint:NSMakePoint(13.5, 12) radius:2];
    [glass lineToPoint:NSMakePoint(13.5, 8.6)];
    [glass curveToPoint:NSMakePoint(11, 5.6) controlPoint1:NSMakePoint(13.5, 7) controlPoint2:NSMakePoint(11, 6.8)];
    [glass lineToPoint:NSMakePoint(11, 4.2)];
    trace(glass, 1.3, black);
    if (lit) [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(6.1, 11, 5.8, 6) xRadius:0.8 yRadius:0.8] fill];
}
