// Draws the app icon at every size macOS asks for, into the .iconset folder given.
#import "logo.h"

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        for (int base = 16; base <= 512; base *= 2) {
            for (int scale = 1; scale <= 2; scale++) {
                int px = base * scale;
                NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
                    initWithBitmapDataPlanes:NULL pixelsWide:px pixelsHigh:px bitsPerSample:8 samplesPerPixel:4
                                    hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
                NSGraphicsContext *c = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
                NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:c.CGContext flipped:YES];
                CGContextTranslateCTM(c.CGContext, 0, px);
                CGContextScaleCTM(c.CGContext, px / 1024.0, -px / 1024.0);
                NSBezierPath *tile = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(100, 100, 824, 824) xRadius:185 yRadius:185];
                [[[NSGradient alloc] initWithStartingColor:rgb(0x3A2658) endingColor:rgb(0x0C0A16)]
                    drawInBezierPath:tile relativeCenterPosition:NSMakePoint(0, -0.1)];
                draw_logo(NSMakeRect(277, 168, 470, 680), true);
                NSString *name = [NSString stringWithFormat:@"%s/icon_%dx%d%s.png", argv[1], base, base, scale == 2 ? "@2x" : ""];
                if (![[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:name atomically:YES]) return 1;
            }
        }
    }
    return 0;
}
