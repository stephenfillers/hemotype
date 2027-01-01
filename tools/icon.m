// Draws the app icon at every size macOS asks for, into the .iconset folder given: one vial of venous blood,
// half of it glass from the panel's own 3D scene, and half of it in dots of ink on paper.
#import "scene.h"

enum { TILE = 824, MIDDLE = TILE / 2, EDGE = 100, FINE = 2 };  // in the icon's own 1024 units; FINE pixels to each
static const double PITCH = 470, FLOOR = 1020;  // the vial's size, and where it stands: below the icon's edge
static const int PAPER = 0xCBC6B8, INK = 0x1E1C1A, BLOOD = 0x5A0E12;
static const int BAYER[64] = {0, 32, 8, 40, 2, 34, 10, 42, 48, 16, 56, 24, 50, 18, 58, 26, 12, 44, 4, 36, 14, 46, 6, 38, 60, 28, 52, 20, 62, 30, 54, 22,
                              3, 35, 11, 43, 1, 33, 9, 41, 51, 19, 59, 27, 49, 17, 57, 25, 15, 47, 7, 39, 13, 45, 5, 37, 63, 31, 55, 23, 61, 29, 53, 21};

static double ease(double a, double b, double x) {
    x = MAX(0, MIN(1, (x - a) / (b - a)));
    return x * x * (3 - 2 * x);
}
static double bump(double x, double width) { return exp(-pow(x / width, 2)); }
static double arc(double x) { return sqrt(MAX(0, 1 - x * x)); }

// The drawn vial, in the scene's units: 0 is its foot and its middle. BODY and LID are radii, and ROUND is how
// open a circle looks from a little above.
static const double BODY = 0.335, LID = 0.305, ROUND = 0.11, LEVEL = 1.12;

static double radius(double up) {
    if (up < 0.07) return BODY - 0.07 * (1 - arc((0.07 - up) / 0.07));
    if (up < 1.27) return BODY;
    if (up < 1.44) return BODY - 0.145 * ease(1.27, 1.44, up);
    if (up < 1.60) return 0.19;
    return up < 1.83 ? 0.285 : LID;
}

// How light the drawing is at a point, from 0 to 1, and whether the ink there is blood. `line` is the outline's width.
static double tone(double across, double up, double line, bool *blood) {
    *blood = false;
    double top = 2.0 + LID * ROUND * arc(across / LID), foot = -BODY * ROUND * arc(across / BODY);
    double level = up < 1.5 ? up : up + 0.3 * ROUND * arc(across / 0.3);  // the cap's edges hang down in the middle
    double wide = radius(level);
    if (across < wide && up > foot && up < top) {
        double x = across / wide, shine = bump(x - 0.58, 0.10), rim = ease(1 - 1.25 * line / wide, 1 - 0.9 * line / wide, x);
        if (level > 1.83) {  // the cap
            double face = hypot(across / LID, (up - 2.0) / (LID * ROUND));
            if (face < 1) return face > 0.86 ? 0.10 : face > 0.66 && face < 0.74 ? 0.12 : 0.34;
            return (0.05 + 0.30 * shine) * (1 - rim);
        }
        if (level > 1.60) {  // its metal
            if (level > 1.795 || level < 1.625) return 0.05 * (1 - rim);
            return (0.62 + 0.34 * shine - 0.5 * ease(0.72, 1, x) - 0.25 * ease(0.35, 0, x)) * (1 - rim);
        }
        if (rim > 0.5 || up < foot + line) return 0;
        double surface = hypot(across / BODY, (up - LEVEL) / (BODY * ROUND));
        *blood = surface < 1 || up < LEVEL;
        if (surface < 1) return surface > 0.84 ? 0.10 : 0.52;
        if (up < LEVEL) return 0.05 + 0.50 * shine * ease(0, 0.12, up) * ease(1.1, 1.0, up) + 0.26 * ease(0.5, 0, up) * (1 - 0.6 * x);
        return 0.97 - 0.30 * ease(0.70, 1, x) - (x > 0.52 && x < 0.60 ? 0 : 0.07) - 0.25 * ease(1.52, 1.60, level);
    }
    double shadow = up < 1.5 ? 0.46 * exp(-pow(MAX(0, across - BODY) / 0.20, 1.5)) * ease(1.35, 0.75, up) : 0;
    return shadow < 0.03 ? 1 : 1 - shadow;
}

static NSBitmapImageRep *blank(int px) {
    return [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:px pixelsHigh:px bitsPerSample:8 samplesPerPixel:4
                                                     hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:px * 4 bitsPerPixel:32];
}

static void draw(NSBitmapImageRep *on, void (^what)(void)) {
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext *c = [NSGraphicsContext graphicsContextWithBitmapImageRep:on];
    c.imageInterpolation = NSImageInterpolationHigh;
    NSGraphicsContext.currentContext = c;
    what();
    [NSGraphicsContext restoreGraphicsState];
}

static NSColor *gray(double red, double green, double blue) { return [NSColor colorWithSRGBRed:red / 255 green:green / 255 blue:blue / 255 alpha:1]; }

// Inks the right half. `dot` is the size of a dot, and a whole number of the finished icon's pixels.
static void ink(uint8_t *pixels, double dot) {
    int side = TILE * FINE;
    double line = MAX(dot, 9) / PITCH;
    for (int row = -1; row < TILE / dot + 2; row++) {
        for (int column = 0; column < MIDDLE / dot + 2; column++) {
            double top = row * dot - fmod(EDGE, dot), left = column * dot, light = 0;
            int bloody = 0;
            for (int i = 0; i < 16; i++) {
                bool blood;
                light += tone((left + ((i & 3) + 0.5) * dot / 4) / PITCH, (FLOOR - (top + ((i >> 2) + 0.5) * dot / 4)) / PITCH, line, &blood) / 16;
                bloody += blood;
            }
            bool paper = light > (BAYER[((row + 8) & 7) * 8 + (column & 7)] + 0.5) / 64;
            int color = paper ? PAPER : bloody > 7 ? BLOOD : INK;
            for (int y = (int)MAX(0, lround(top * FINE)); y < MIN(side, lround((top + dot) * FINE)); y++) {
                for (int x = (int)lround((MIDDLE + left) * FINE); x < MIN(side, lround((MIDDLE + left + dot) * FINE)); x++) {
                    double h = (double)x / FINE, v = (double)y / FINE;
                    double shade = paper ? 1.05 - 0.17 * hypot((h - 470) / 500, (v - 250) / 720) : 1 + 0.25 * (1 - v / TILE);
                    uint32_t noise = (uint32_t)(x / FINE) * 374761393u + (uint32_t)(y / FINE) * 668265263u;
                    noise = (noise ^ noise >> 13) * 1274126177u;
                    if (paper) shade += ((noise >> 24) / 255.0 - 0.5) * 0.022;
                    shade *= 1 - 0.28 * exp(-(h - MIDDLE) / 7);  // the paper lies just under the glass
                    uint8_t *p = pixels + (y * side + x) * 4;
                    for (int i = 0; i < 3; i++) p[i] = (uint8_t)MIN(255, (color >> (16 - 8 * i) & 255) * shade);
                    p[3] = 255;
                }
            }
        }
    }
}

static NSBitmapImageRep *icon(NSImage *glass, int px) {
    int pixels = px >= 1024 ? 8 : px >= 512 ? 4 : px >= 128 ? 2 : 1;  // in a dot
    NSRect all = NSMakeRect(0, 0, TILE, TILE), tile = NSMakeRect(EDGE, EDGE, TILE, TILE);
    NSBitmapImageRep *face = blank(TILE * FINE);
    draw(face, ^{ [glass drawInRect:NSMakeRect(0, 0, TILE * FINE, TILE * FINE)]; });
    ink(face.bitmapData, pixels * 1024.0 / px);
    if (px > 64) draw(face, ^{  // the glass's edge, and a metal rim
        CGContextScaleCTM(NSGraphicsContext.currentContext.CGContext, FINE, FINE);
        [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithWhite:1 alpha:0.42] endingColor:[NSColor colorWithWhite:1 alpha:0.10]]
            drawInRect:NSMakeRect(MIDDLE - 1, 0, 1.6, TILE) angle:-90];
        NSBezierPath *rim = [NSBezierPath bezierPathWithRoundedRect:all xRadius:185 yRadius:185];
        [rim appendBezierPath:[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(all, 12, 12) xRadius:173 yRadius:173]];
        rim.windingRule = NSWindingRuleEvenOdd;
        [[[NSGradient alloc] initWithColorsAndLocations:gray(162, 167, 173), 0.0, gray(93, 98, 104), 0.08, gray(60, 64, 68), 0.6, gray(28, 30, 32), 1.0, nil]
            drawInBezierPath:rim angle:-90];
    });
    NSBitmapImageRep *done = blank(px);
    draw(done, ^{
        CGContextScaleCTM(NSGraphicsContext.currentContext.CGContext, px / 1024.0, px / 1024.0);
        [[NSBezierPath bezierPathWithRoundedRect:tile xRadius:185 yRadius:185] addClip];
        [[[NSImage alloc] initWithCGImage:face.CGImage size:all.size] drawInRect:tile];
    });
    return done;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        Scene s = {.width = TILE, .height = TILE, .floor = FLOOR, .pitch = PITCH, .samples = 6, .time = 3, .spread = 5, .shift = 7.5, .kind = {-1, -1, -1, 3}, .down = 0.145};
        s.lit[3] = 1;
        s.stir[3] = 5;
        CGImageRef picture = scene_render(s, 1);
        if (!picture) return 1;
        NSImage *glass = [[NSImage alloc] initWithCGImage:picture size:NSMakeSize(TILE, TILE)];
        for (int base = 16; base <= 512; base *= 2) {
            for (int scale = 1; scale <= 2; scale++) {
                NSString *name = [NSString stringWithFormat:@"%s/icon_%dx%d%s.png", argv[1], base, base, scale == 2 ? "@2x" : ""];
                NSData *png = [icon(glass, base * scale) representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
                if (![png writeToFile:name atomically:YES]) return 1;
            }
        }
        CGImageRelease(picture);
    }
    return 0;
}
