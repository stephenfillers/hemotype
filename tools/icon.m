// Draws the app icon at every size macOS asks for, into the .iconset folder given: one vial of venous
// blood, tipped, from the panel's own 3D scene.
#import "scene.h"

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        Scene s = {.width = 824, .height = 824, .floor = 738, .pitch = 332, .samples = 6, .time = 3, .spread = 5, .shift = 7.5 - 0.17, .kind = {-1, -1, -1, 3}, .down = 0.145};
        s.lit[3] = 1;
        s.tilt[3] = 0.17;
        s.slope[3] = 0.20;
        s.ripple[3] = 0.006;
        s.stir[3] = 5;
        CGImageRef picture = scene_render(s, 1);
        if (!picture) return 1;
        NSImage *vial = [[NSImage alloc] initWithCGImage:picture size:NSMakeSize(824, 824)];
        for (int base = 16; base <= 512; base *= 2) {
            for (int scale = 1; scale <= 2; scale++) {
                int px = base * scale;
                NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
                    initWithBitmapDataPlanes:NULL pixelsWide:px pixelsHigh:px bitsPerSample:8 samplesPerPixel:4
                                    hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
                NSGraphicsContext *c = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
                c.imageInterpolation = NSImageInterpolationHigh;
                NSGraphicsContext.currentContext = c;
                CGContextScaleCTM(c.CGContext, px / 1024.0, px / 1024.0);
                NSBezierPath *tile = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(100, 100, 824, 824) xRadius:185 yRadius:185];
                [tile addClip];
                [vial drawInRect:NSMakeRect(100, 100, 824, 824)];
                tile.lineWidth = 5;
                [[NSColor colorWithWhite:1 alpha:0.14] set];
                [tile stroke];
                NSString *name = [NSString stringWithFormat:@"%s/icon_%dx%d%s.png", argv[1], base, base, scale == 2 ? "@2x" : ""];
                if (![[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:name atomically:YES]) return 1;
            }
        }
        CGImageRelease(picture);
    }
    return 0;
}
