// Draws the app icon at every size macOS asks for, into the .iconset folder given: one vial of blood, half of it
// glass and half of it ink on paper. Both halves are renders of the same vial, icon-dark.png and icon-page.png.
// The last two numbers are how much of the renders' height to show, and where its middle is.
#import <AppKit/AppKit.h>

enum { N = 64 };
static float rank[N * N];
static void ranks(void) {
    static float crowd[N * N]; float ker[13][13]; srand48(1897);
    for (int y = 0; y < 13; y++) for (int x = 0; x < 13; x++) ker[y][x] = expf(-((x-6)*(x-6)+(y-6)*(y-6))/4.5f);
    for (int i = 0; i < N*N; i++) crowd[i] = drand48() * .01;
    for (int k = 0; k < N*N; k++) {
        int b = 0; for (int i = 1; i < N*N; i++) if (crowd[i] < crowd[b]) b = i;
        rank[b] = (k + .5f) / (N*N);
        for (int y = 0; y < 13; y++) for (int x = 0; x < 13; x++) crowd[((b/N+y-6+N)%N)*N + (b%N+x-6+N)%N] += ker[y][x];
        crowd[b] += 1e5;
    }
}
static float ramp(float a, float b, float x) { float t = fminf(1, fmaxf(0, (x-a)/(b-a))); return t*t*(3-2*t); }
// How much darker each pixel is than its surroundings, which finds thin glass edges.
static float *edges(const uint8_t *q, size_t w, size_t h, int reach) {
    float *l = malloc(w*h*4), *t = malloc(w*h*4), *o = malloc(w*h*4);
    for (size_t i = 0; i < w*h; i++) l[i] = (.2126f*q[i*4]+.7152f*q[i*4+1]+.0722f*q[i*4+2])/255;
    for (size_t y = 0; y < h; y++) for (size_t x = 0; x < w; x++) { float s = 0; for (int i = -reach; i <= reach; i++) s += l[y*w + MIN(w-1, (size_t)MAX(0, (long)x+i))]; t[y*w+x] = s/(2*reach+1); }
    for (size_t y = 0; y < h; y++) for (size_t x = 0; x < w; x++) { float s = 0; for (int i = -reach; i <= reach; i++) s += t[MIN(h-1, (size_t)MAX(0, (long)y+i))*w + x]; o[y*w+x] = s/(2*reach+1) - l[y*w+x]; }
    free(l); free(t); return o;
}
static CGContextRef load(NSString *p, size_t *w, size_t *h) {
    NSBitmapImageRep *r = [NSBitmapImageRep imageRepWithData:[NSData dataWithContentsOfFile:p]];
    if (!r) { fprintf(stderr, "can't read %s\n", p.UTF8String); exit(1); }
    *w = r.pixelsWide; *h = r.pixelsHigh;
    CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(NULL, *w, *h, 8, *w*4, cs, kCGImageAlphaPremultipliedLast);
    CGContextSetBlendMode(c, kCGBlendModeCopy);
    CGContextDrawImage(c, CGRectMake(0,0,*w,*h), CGImageCreateCopyWithColorSpace(r.CGImage, cs)); return c;
}
static CGImageRef crop(CGContextRef c, CGFloat side, CGFloat cx, CGFloat cy) {
    return CGImageCreateWithImageInRect(CGBitmapContextCreateImage(c), CGRectMake(round(cx-side/2), round(cy-side/2), side, side)); }
// The vial's outline (its radius at each height) as modelled in night_log.blood, and how the icon's camera sees it.
enum { KNOTS = 9 };
static const float PROFILE[KNOTS][2] = {{.02,.30},{.07,.335},{1.22,.335},{1.28,.330},{1.335,.308},{1.385,.265},{1.42,.215},{1.46,.190},{1.585,.187}};
static const float SEEN = .72f/2.02f*7, AIM = 1.0f;
static float from_glass(float across, float up) {  // the distance to it, in the vial's units
    float best = 9;
    for (int i = 1; i < KNOTS; i++) {
        float ax = PROFILE[i-1][1], ay = PROFILE[i-1][0], dx = PROFILE[i][1]-ax, dy = PROFILE[i][0]-ay;
        float u = fminf(1, fmaxf(0, ((across-ax)*dx+(up-ay)*dy)/(dx*dx+dy*dy))); best = fminf(best, hypotf(across-ax-u*dx, up-ay-u*dy));
    }
    return best;
}
static CGContextRef fit(CGImageRef i, int px) {
    CGContextRef c = CGBitmapContextCreate(NULL, px, px, 8, px*4, CGColorSpaceCreateWithName(kCGColorSpaceSRGB), kCGImageAlphaPremultipliedLast);
    CGContextSetInterpolationQuality(c, kCGInterpolationHigh); CGContextDrawImage(c, CGRectMake(0,0,px,px), i); return c; }
int main(int n, char **v) { @autoreleasepool {
    if (n != 6) return 2;
    size_t w, h, w2, h2; CGContextRef a = load(@(v[1]), &w, &h), b = load(@(v[2]), &w2, &h2); if (w != w2) return 1; ranks();
    CGFloat side = round(atof(v[4])*h), cy = atof(v[5])*h; CGImageRef A = crop(a, side, w/2., cy), B = crop(b, side, w/2., cy);
    const float red[3] = {.47,.030,.040}, ink[3] = {.085,.070,.062}, page[3] = {.855,.815,.725};
    const CGImageRef A0 = A, B0 = B; const CGFloat side0 = side, cy0 = cy;
    for (int base = 16; base <= 512; base *= 2) for (int sc = 1; sc <= 2; sc++) {
        int px = base*sc, t = (int)lround(px*824/1024.), m = (px-t)/2; t = px-2*m;  // the tile, in whole pixels
        // Small icons move in closer, or the vial is too thin to see.
        bool small = px <= 64; side = small ? round(.70*h) : side0; cy = small ? .40*h : cy0;
        A = small ? crop(a, side, w/2., cy) : A0; B = small ? crop(b, side, w/2., cy) : B0;
        int dot = px >= 1024 ? 4 : px >= 512 ? 2 : 1;
        CGContextRef d = fit(A, t), g = fit(B, t); uint8_t *D = CGBitmapContextGetData(d), *G = CGBitmapContextGetData(g);
        float *e = edges(G, t, t, MAX(1, t/90));
        for (int y = 0; y < t; y++) for (int x = 0; x < t; x++) {
            uint8_t *p = D+(y*t+x)*4;
            if (x < t/2) { for (int i = 0; i < 3; i++) p[i] = MIN(255, 255*powf(p[i]/255.f, .86f)); continue; }
            int X = MIN(t-1, t/2+(x-t/2)/dot*dot+dot/2), Y = MIN(t-1, y/dot*dot+dot/2); uint8_t *q = G+(Y*t+X)*4;
            float l = (.2126f*q[0]+.7152f*q[1]+.0722f*q[2])/255, blood = ramp(.10f, .30f, (q[0]-q[1])/255.f);
            l = fminf(1, (l-.02f)*1.30f) - (px > 64 ? 3.6f : 2.2f)*fmaxf(0, e[Y*t+X]-.008f); l = fmaxf(0, fminf(1, l))*(1-.5f*blood);
            float unit = side/h*SEEN/t, across = (X-t/2+.5f)*unit, up = AIM + ((cy/h-.5f)*-1)*SEEN + (t/2-Y)*unit;
            float line = fmaxf(.011f, .8f*dot*unit);
            bool out = across > .335f || (up > 1.27f && across > .30f) || up < 0;
            if (out) l = (1.0f - .07f*hypotf(across-.5f, up-1.6f)) * (1 - .42f*expf(-powf(fmaxf(0, across-.335f)/.26f, 1.4f))*ramp(1.45f, .55f, up)*ramp(-.04f, .42f, up));
            if (!out && !blood && up > 1.15f && up < 1.55f) l = fminf(l, .93f);
            l *= ramp(line*.7f, line*1.5f, from_glass(across, up));
            float st = 4, s = px > 64 ? fminf(st, fmaxf(0, floorf(l*st*1.04f + 1 - rank[(y/dot%N)*N + x/dot%N] - .1f)))/st : l;
            for (int i = 0; i < 3; i++) { float c = ink[i]+(red[i]-ink[i])*blood; c += (page[i]-c)*s; c *= 1-.25f*expf(-(x-t/2)*824.f/t/7); p[i] = 255*fminf(1, c); }
        }
        CGContextRef o = CGBitmapContextCreate(NULL, px, px, 8, px*4, CGColorSpaceCreateWithName(kCGColorSpaceSRGB), kCGImageAlphaPremultipliedLast);
        NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:o flipped:NO];
        CGFloat r = t*185/824.; NSRect T = NSMakeRect(m, m, t, t); NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:T xRadius:r yRadius:r];
        CGContextSaveGState(o); [shape addClip]; CGContextDrawImage(o, T, CGBitmapContextCreateImage(d)); CGContextRestoreGState(o);
        if (px > 64) { CGFloat q = t*9/824.; [shape appendBezierPath:[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(T,q,q) xRadius:r-q yRadius:r-q]]; shape.windingRule = NSWindingRuleEvenOdd;
            [[[NSGradient alloc] initWithColorsAndLocations:[NSColor colorWithSRGBRed:.64 green:.655 blue:.68 alpha:1], 0., [NSColor colorWithSRGBRed:.36 green:.38 blue:.41 alpha:1], .08, [NSColor colorWithSRGBRed:.23 green:.25 blue:.27 alpha:1], .6, [NSColor colorWithSRGBRed:.11 green:.12 blue:.125 alpha:1], 1., nil] drawInBezierPath:shape angle:-90]; }
        NSData *png = [[[NSBitmapImageRep alloc] initWithCGImage:CGBitmapContextCreateImage(o)] representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        if (![png writeToFile:[NSString stringWithFormat:@"%s/icon_%dx%d%s.png", v[3], base, base, sc==2?"@2x":""] atomically:YES]) return 1;
        free(e);
    } } return 0; }
