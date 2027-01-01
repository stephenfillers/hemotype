#import "keys.h"
#import <Metal/Metal.h>

// The keys are shapes in space, found by stepping along each ray until it touches one. One unit is a point on
// the screen: x goes right, y up, and z out of the panel, whose surface is z = 0. They are seen a little from above.
static NSString *const SHADER = @R"(
#include <metal_stdlib>
using namespace metal;

struct Key { float4 lamp; float width, height, move, near; int rocker, pale, samples; };
constant float TILT = 0.40, FAR = 60.0;
enum Stuff { PANEL, FRAME, CAP, PIT };

static float hash(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
static float noise(float2 p) {
    float2 c = floor(p), f = p - c;
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(c), hash(c + float2(1, 0)), f.x), mix(hash(c + float2(0, 1)), hash(c + float2(1, 1)), f.x), f.y);
}
static float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
static float smax(float a, float b, float k) { return -smin(-a, -b, k); }
static float slab(float2 p, float2 half_, float r) { float2 q = abs(p) - half_ + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
// A flat shape `d` given the thickness from `low` to `high`, with its edges rounded by `soft`.
static float raise(float d, float z, float low, float high, float soft) {
    float2 q = float2(d, abs(z - (low + high) * 0.5) - (high - low) * 0.5) + soft;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - soft;
}
static float2 key_size(constant Key &k) { return float2(k.width * 0.5 - 4.0, k.height * 0.5 - 5.0); }
constant float TOP = 7.6, TRAVEL = 5.0;
constant float EDGE = 2.1, GAP = 0.8, ROUND = 8.5;  // the frame's width, the gap around the cap, and the outer corners

// A spot in the rocker's own space. It tips about an axis that runs up and down.
static float3 tipped(float3 p, constant Key &k) {
    float a = mix(-0.17, 0.17, k.move), c = cos(a), s = sin(a);
    return float3(c * p.x - s * p.z, p.y, s * p.x + c * p.z);
}

// The distance to the nearest surface, and what it is made of.
static float2 shape(float3 p, constant Key &k) {
    float2 best = float2(p.z, PANEL);
    float2 half_ = key_size(k);
    float hole = slab(p.xy, half_ - EDGE, ROUND - EDGE);
    best.x = max(p.z, -hole);  // the panel is cut out under the key
    float pit = p.z + 4.0;
    if (pit < best.x) best = float2(pit, PIT);
    float frame = smax(raise(slab(p.xy, half_, ROUND), p.z, -4.0, 2.4, 0.55), -hole, 0.45);
    if (frame < best.x) best = float2(frame, FRAME);
    float2 room_ = half_ - EDGE - GAP;
    if (k.rocker) {
        // Two slopes that meet in a soft valley. One end is always down.
        float3 q = tipped(p, k);
        float body = raise(slab(q.xy, room_, ROUND - EDGE - GAP), q.z, -8.0, 14.0, 0.9);
        body = smax(body, (q.z - 2.6 - 0.17 * sqrt(q.x * q.x + 3.0)) * 0.98, 1.1) * 0.9;
        if (body < best.x) best = float2(body, CAP);
        return best;
    }
    // The cap narrows toward its face, which is crowned, so that the light rolls over it.
    float z = p.z + TRAVEL * k.move;
    float draft = 0.10 * max(z - 1.0, 0.0);
    float2 off = min(abs(p.xy) / room_, 1.0);
    float crown = 1.3 * pow(off.y, 2.4) + 0.4 * pow(off.x, 10.0);
    float cap = raise(slab(p.xy, room_ - draft, ROUND - EDGE - GAP - draft), z, -6.0, TOP, 1.0);
    cap = smax(cap, z - (TOP - crown), 1.2) * 0.9;
    if (cap < best.x) best = float2(cap, CAP);
    return best;
}

static float3 facing(float3 p, constant Key &k) {
    const float2 e = float2(0.03, -0.03);
    return normalize(e.xyy * shape(p + e.xyy, k).x + e.yyx * shape(p + e.yyx, k).x + e.yxy * shape(p + e.yxy, k).x + e.xxx * shape(p + e.xxx, k).x);
}

// What the metal mirrors: a wide lamp overhead, a tall one to each side, and a dark room. `blur` widens them.
static float3 room(float3 d, float blur) {
    float3 c = mix(float3(0.010, 0.011, 0.013), float3(0.10, 0.108, 0.12), smoothstep(-0.8, 0.9, d.y));
    c += float3(2.6, 2.7, 2.8) * smoothstep(0.52 - blur, 0.66 + blur, d.y) * smoothstep(1.02 + blur, 0.80 - blur, d.y) * smoothstep(1.0, 0.5, abs(d.x));
    c += float3(1.5, 1.6, 1.75) * smoothstep(0.22 + blur, 0.05, abs(d.x + 0.66)) * smoothstep(-0.7, 0.0, d.y);
    c += float3(0.8, 0.84, 0.9) * smoothstep(0.18 + blur, 0.04, abs(d.x - 0.74)) * smoothstep(-0.7, 0.0, d.y);
    c += float3(0.16, 0.17, 0.185) * smoothstep(0.55 + blur, 0.0, abs(d.y + 0.36));  // the desk below
    c += float3(0.55, 0.57, 0.60) * smoothstep(-0.45, 0.55, d.y) * smoothstep(-0.45, 0.55, d.y);
    return c;
}

static float shadow(float3 p, float3 l, constant Key &k) {
    float lit = 1.0, t = 0.25;
    for (int i = 0; i < 26 && t < 30.0; i++) {
        float d = shape(p + l * t, k).x;
        lit = min(lit, 0.5 + 0.5 * d / (0.13 * t));
        if (lit < 0.0) break;
        t += clamp(d, 0.2, 2.0);
    }
    lit = saturate(lit);
    return lit * lit * (3.0 - 2.0 * lit);
}
static float openness(float3 p, float3 n, constant Key &k) {
    float shut = 0.0, weight = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.55 * i;
        shut += (h - shape(p + n * h, k).x) * weight;
        weight *= 0.68;
    }
    return saturate(1.0 - 0.42 * shut);
}

constant float3 SUN = float3(-0.36, 0.72, 0.593);

// How deep the lettering is cut at a spot on the cap's face: 0 to 1.
static float cut(float2 p, constant Key &k, texture2d<float> letters) {
    constexpr sampler s(filter::linear, address::clamp_to_zero);
    return letters.sample(s, float2(p.x / k.width + 0.5, 0.5 - p.y / k.height)).r;
}

// Wear: a hairline from `a` to `b`, thinner toward its ends, from 0 to 1.
static float hairline(float2 p, float2 a, float2 b, float wide) {
    float2 along = b - a;
    float t = saturate(dot(p - a, along) / dot(along, along));
    return smoothstep(wide, wide * 0.25, length(p - a - along * t)) * sqrt(max(4.0 * t * (1.0 - t), 0.0));
}
// The marks on each button, placed by hand in points from its middle: short scrapes that run one way, and small dings.
static float ding(float2 p, float2 at, float size) { return smoothstep(size, size * 0.3, length((p - at) * float2(1.0, 1.5)) + 0.25 * noise(p * 3.0)); }
static float scuffs(float2 p, float2 h, constant Key &k) {
    float s = 0;
    if (k.rocker) {
        float2 a = float2(h.x - 10.0, -h.y + 7.0);
        s = max(s, 0.75 * hairline(p, a, a + float2(6.5, 1.3), 0.30));
        s = max(s, 0.45 * hairline(p, a + float2(1.5, -1.1), a + float2(5.5, -0.4), 0.24));
        s = max(s, 0.80 * ding(p, float2(-h.x + 6.5, h.y - 6.0), 0.55));
    } else if (k.pale) {
        float2 a = float2(h.x - 21.0, -h.y + 6.6);
        s = max(s, 0.70 * hairline(p, a, a + float2(10.0, 1.1), 0.28));
        s = max(s, 0.40 * hairline(p, a + float2(3.0, 1.3), a + float2(8.0, 1.9), 0.24));
        s = max(s, 0.80 * ding(p, float2(-h.x + 9.0, h.y - 6.4), 0.55));
    } else {
        float2 a = float2(h.x - 24.0, -h.y + 7.4);
        s = max(s, 0.85 * hairline(p, a, a + float2(13.0, 1.6), 0.32));
        s = max(s, 0.45 * hairline(p, a + float2(2.0, -1.2), a + float2(8.0, -0.4), 0.26));
        s = max(s, 0.35 * hairline(p, a + float2(7.0, 2.2), a + float2(14.5, 3.0), 0.24));
        s = max(s, 0.80 * ding(p, float2(-h.x + 8.5, h.y - 7.0), 0.60));
        s = max(s, 0.55 * ding(p, float2(-h.x + 11.0, h.y - 6.0), 0.40));
    }
    return s;
}
// How far the finish has gone from an edge, from 0 to 1: most at two opposite corners, and ragged.
static float rubbed(float2 p, float2 h) {
    float2 q = p / h;
    float corner = max(smoothstep(0.75, 1.9, q.x - q.y), 0.8 * smoothstep(1.1, 1.9, q.y - q.x));
    return smoothstep(0.42, 0.62, 0.55 * corner + 0.55 * noise(p * 0.42 + 11.0) * (0.35 + corner));
}

// The light that leaves a surface at `p` toward the eye. `deep` is false for what is seen in a mirror.
static float3 shade(float3 p, float3 d, float stuff, constant Key &k, texture2d<float> letters, bool deep, thread float3 &n, thread float &gloss) {
    n = facing(p, k);
    gloss = 0.0;
    float3 lamp = k.lamp.rgb * k.lamp.a;
    float clear = openness(p, n, k), sun = deep ? shadow(p + n * 0.05, SUN, k) : 1.0;
    float gain = 1.0 + 0.22 * k.near;
    if (stuff == PIT) return lamp * 0.40;
    float3 tint = float3(0.62, 0.63, 0.65);
    float rough = 0.10, matte = 0.0;
    float3 base = 0;
    if (stuff == FRAME) {
        // Dark satin metal, with a bright line where its edge is cut.
        float brush = (noise(float2(p.x * 0.30, p.y * 9.0)) - 0.5) * smoothstep(0.90, 0.99, n.z), edge = smoothstep(0.90, 0.70, max(abs(n.z), max(abs(n.x), abs(n.y))));
        n = normalize(n + float3(0, brush * 0.05, 0));
        tint = mix(float3(0.22, 0.228, 0.245), float3(0.85, 0.86, 0.88), edge) * (1.0 + 0.12 * brush);
        // Bare metal shows where the finish is knocked off its rim.
        float bare = rubbed(p.xy, key_size(k)) * smoothstep(0.985, 0.90, n.z);
        tint = mix(tint, float3(0.92, 0.91, 0.89), 0.75 * bare);
        rough = 0.20;
    } else if (stuff == CAP) {
        bool face = n.z > 0.72;
        float2 on = k.rocker ? tipped(p, k).xy : p.xy;
        float ink = face ? cut(on, k, letters) : 0.0;
        if (face) {  // the walls of the cut letters
            const float e = 0.22;
            float2 slope = float2(cut(on + float2(e, 0), k, letters) - cut(on - float2(e, 0), k, letters), cut(on + float2(0, e), k, letters) - cut(on - float2(0, e), k, letters));
            n = normalize(n + float3(slope * 0.9, 0));
        }
        float edge = smoothstep(0.90, 0.74, n.z) * smoothstep(0.30, 0.62, n.z) * (1.0 - ink);
        float speck = noise(p.xy * 7.0) - 0.5;
        n = normalize(n + 0.016 * float3(speck, noise(p.yx * 7.0 + 9.0) - 0.5, 0));
        matte = 1.0;
        float2 h = key_size(k);
        float scuff = face ? scuffs(on, h, k) * (1.0 - ink) : 0.0, bare = rubbed(on, h) * edge;
        if (k.pale) {
            base = float3(0.66, 0.67, 0.68);
            base = mix(base, float3(0.025), smoothstep(0.25, 0.8, ink));
            base *= 1.0 - 0.45 * scuff - 0.30 * bare;
            tint = float3(0.045); rough = 0.24;
        } else {
            base = float3(0.0070, 0.0076, 0.0088);
            base = mix(base, float3(0.70, 0.71, 0.72), smoothstep(0.25, 0.8, ink));
            base += float3(0.105, 0.107, 0.110) * scuff + float3(0.10) * bare;
            // Handling has polished it unevenly.
            tint = mix(float3(0.058, 0.060, 0.064) * (0.80 + 0.45 * noise(on * 0.16 + 2.0)), float3(0.15), edge); rough = 0.15;
        }
        if (k.lamp.a > 0.0 && !k.pale) {  // lit letters, and their light on the face around them
            float part = k.rocker ? smoothstep(-1.0, 1.0, on.x) : 1.0;  // only the I lights up
            float lit = smoothstep(0.25, 0.8, ink) * part, halo = 0.0;
            for (int i = 0; i < 12; i++) {
                float a = i * 2.4, r = 0.55 * sqrt(float(i) + 1.0);
                halo += part * cut(on + r * float2(cos(a), sin(a)), k, letters) / 12.0;
            }
            base *= 1.0 - 0.8 * lit * k.lamp.a;
            float3 hot = mix(lamp, float3(k.lamp.a), 0.16);
            float3 glow = hot * 1.9 * lit + lamp * 0.16 * halo * (1.0 - lit);
            float3 r = reflect(d, n);
            return (base * (1.5 * saturate(dot(n, SUN)) * sun + 0.30 * clear) + room(r, rough) * tint * clear) * gain + glow;
        }
    }
    float3 r = reflect(d, n);
    float fresnel = pow(1.0 - saturate(dot(n, -d)), 5.0);
    float3 h = normalize(SUN - d);
    float shine = pow(saturate(dot(n, h)), mix(220.0, 30.0, rough * 4.0)) * mix(3.0, 0.7, rough * 4.0);
    gloss = matte > 0.0 ? 0.0 : 1.0 - 2.5 * rough;
    float3 c = base * (1.5 * saturate(dot(n, SUN)) * sun + 0.30 * clear);
    c += (room(r, rough) * mix(0.45, 1.0, sun) + shine * sun) * mix(tint, float3(1.0), fresnel * 0.5) * clear * (matte > 0.0 ? 1.0 : 0.95);
    // The lamp lights what is near it.
    if (k.lamp.a > 0.0 && stuff == FRAME) {
        float gap = slab(p.xy, key_size(k) - EDGE, ROUND - EDGE);
        c += lamp * 0.38 * exp(-max(gap, 0.0) * 1.7);
    }
    return c * gain;
}

static bool march(float3 o, float3 d, int steps, constant Key &k, thread float3 &p, thread float &stuff) {
    float t = 0.0;
    for (int i = 0; i < steps; i++) {
        p = o + d * t;
        float2 s = shape(p, k);
        if (s.x < 0.004) { stuff = s.y; return true; }
        t += s.x;
        if (t > FAR) return false;
    }
    stuff = shape(p, k).y;
    return true;
}

kernel void render(texture2d<float, access::write> to [[texture(0)]], texture2d<float> letters [[texture(1)]],
                   constant Key &k [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 size = float2(to.get_width(), to.get_height());
    float3 d = float3(0, -sin(TILT), -cos(TILT)), up = float3(0, cos(TILT), -sin(TILT));
    float4 sum = 0;
    const int N = k.samples;
    for (int i = 0; i < N * N; i++) {
        float2 at = (float2(id) + (float2(i % N, i / N) + 0.5) / N) / size - 0.5;
        // The eye looks down, so what stands out from the panel sits lower in the picture, and is brought back.
        float3 o = float3(at.x * k.width, 0, 0) + up * (-at.y * k.height - 1.6) - d * 30.0, p;
        float stuff;
        if (!march(o, d, 90, k, p, stuff)) continue;
        if (stuff == PANEL) {  // see-through, but for the shadow on it
            float dark = 1.0 - (0.35 + 0.65 * shadow(p + float3(0, 0, 0.05), SUN, k)) * openness(p, float3(0, 0, 1), k);
            float edge = min(0.5 - abs(at.x), 0.5 - abs(at.y)) ;
            float fade = smoothstep(0.0, 0.10, edge);
            sum += float4(0, 0, 0, saturate(dark * 1.1) * fade);
            continue;
        }
        float3 n, n2, c;
        float gloss, gloss2;
        c = shade(p, d, stuff, k, letters, true, n, gloss);
        if (gloss > 0.0) {  // polished parts mirror the ones beside them
            float3 r = reflect(d, n), q;
            float other;
            if (march(p + n * 0.15, r, 28, k, q, other) && other != PANEL) {
                float3 seen = shade(q, r, other, k, letters, false, n2, gloss2);
                c = mix(c, seen * 0.7, 0.55 * gloss);
            }
        }
        c = c * (1.0 + c * 0.12) / (1.0 + c);  // highlights roll off like film
        sum += float4(pow(saturate(c * 1.25), 1.0 / 2.2), 1.0);
    }
    to.write(sum / float(N * N), id);
}
)";

typedef struct { float lamp[4]; float width, height, move, near; int rocker, pale, samples, spare; } Uniforms;
static id<MTLCommandQueue> g_queue;
static id<MTLComputePipelineState> g_pipeline;

static bool ready(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        id<MTLDevice> gpu = MTLCreateSystemDefaultDevice();
        NSError *e = nil;
        id<MTLFunction> f = [[gpu newLibraryWithSource:SHADER options:nil error:&e] newFunctionWithName:@"render"];
        if (f) g_pipeline = [gpu newComputePipelineStateWithFunction:f error:&e];
        if (g_pipeline) g_queue = [gpu newCommandQueue];
        else NSLog(@"Hemotype can't draw the keys: %@", e.localizedDescription);
    });
    return g_queue != nil;
}

static id<MTLTexture> texture(MTLPixelFormat format, NSUInteger w, NSUInteger h, MTLTextureUsage use) {
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format width:w height:h mipmapped:NO];
    d.usage = use;
    d.storageMode = MTLStorageModeShared;
    return [g_queue.device newTextureWithDescriptor:d];
}

// The label as a picture, white on black, a little soft so that the cut has sloping walls.
// Without a label it is the I and O of the rocker.
static id<MTLTexture> letters(NSString *label, NSSize size) {
    static NSCache *made;
    if (!made) { made = [NSCache new]; made.countLimit = 40; }
    NSString *name = [NSString stringWithFormat:@"%@ %g %g", label, size.width, size.height];
    id<MTLTexture> t = [made objectForKey:name];
    if (t) return t;
    enum { FINE = 6 };
    NSUInteger w = (NSUInteger)(size.width * FINE), h = (NSUInteger)(size.height * FINE);
    NSMutableData *bytes = [NSMutableData dataWithLength:w * h];
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef c = CGBitmapContextCreate(bytes.mutableBytes, w, h, 8, w, gray, (CGBitmapInfo)kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    CGContextScaleCTM(c, FINE, FINE);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
    if (!label) {
        CGFloat x = size.width / 2, y = size.height / 2, out = size.width * 0.20;
        [NSColor.whiteColor set];
        NSBezierPath *o = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x - out - 3.6, y - 3.6, 7.2, 7.2)];
        o.lineWidth = 1.6;
        [o stroke];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x + out - 0.9, y - 4.6, 1.8, 9.2) xRadius:0.9 yRadius:0.9] fill];
    }
    NSString *text = label.uppercaseString ?: @"";
    CGFloat points = 11.5;
    NSDictionary *look;
    NSSize need;
    do {  // a long name gets smaller letters
        NSFont *f = [NSFont systemFontOfSize:points weight:NSFontWeightSemibold];
        look = @{NSFontAttributeName: f, NSForegroundColorAttributeName: NSColor.whiteColor, NSKernAttributeName: @(points * 0.08)};
        need = [text sizeWithAttributes:look];
        points -= 0.5;
    } while (need.width > size.width - 27 && points > 7);
    [text drawAtPoint:NSMakePoint((size.width - need.width) / 2 + points * 0.04, (size.height - need.height) / 2) withAttributes:look];
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(c);
    t = texture(MTLPixelFormatR8Unorm, w, h, MTLTextureUsageShaderRead);
    [t replaceRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0 withBytes:bytes.bytes bytesPerRow:w];
    [made setObject:t forKey:name];
    return t;
}

static NSImage *render(Key k, NSSize size, CGFloat scale) {
    Uniforms u = {.width = size.width, .height = size.height, .move = k.move, .near = k.near, .rocker = k.rocker, .pale = k.pale, .samples = 3};
    NSColor *lamp = [k.lamp colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    if (lamp) {
        CGFloat part[] = {lamp.redComponent, lamp.greenComponent, lamp.blueComponent};
        for (int i = 0; i < 3; i++) u.lamp[i] = powf(part[i], 2.2);
        u.lamp[3] = lamp.alphaComponent;
    }
    NSUInteger w = (NSUInteger)lround(size.width * scale), h = (NSUInteger)lround(size.height * scale);
    id<MTLTexture> picture = texture(MTLPixelFormatRGBA8Unorm, w, h, MTLTextureUsageShaderWrite);
    id<MTLCommandBuffer> work = [g_queue commandBuffer];
    id<MTLComputeCommandEncoder> pass = [work computeCommandEncoder];
    [pass setComputePipelineState:g_pipeline];
    [pass setTexture:picture atIndex:0];
    [pass setTexture:letters(k.rocker ? nil : k.label ?: @"", size) atIndex:1];
    [pass setBytes:&u length:sizeof u atIndex:0];
    [pass dispatchThreads:MTLSizeMake(w, h, 1) threadsPerThreadgroup:MTLSizeMake(8, 8, 1)];
    [pass endEncoding];
    [work commit];
    [work waitUntilCompleted];
    if (work.status != MTLCommandBufferStatusCompleted) return nil;
    NSMutableData *bytes = [NSMutableData dataWithLength:w * h * 4];
    [picture getBytes:bytes.mutableBytes bytesPerRow:w * 4 fromRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0];
    CGDataProviderRef from = CGDataProviderCreateWithCFData((__bridge CFDataRef)bytes);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef image = CGImageCreate(w, h, 8, 32, w * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrderDefault, from, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(from);
    NSImage *i = [[NSImage alloc] initWithCGImage:image size:size];
    CGImageRelease(image);
    return i;
}

bool key_draw(Key k, NSRect r) {
    if (!ready()) return false;
    // The pictures at rest are kept, so only a moving key costs anything.
    static NSCache *made;
    if (!made) { made = [NSCache new]; made.countLimit = 48; }
    CGFloat scale = MAX(1, MIN(3, fabs(CGContextConvertSizeToDeviceSpace(NSGraphicsContext.currentContext.CGContext, CGSizeMake(1, 1)).width)));
    NSString *name = [NSString stringWithFormat:@"%d %d %@ %@ %.3f %d %@ %g", k.rocker, k.pale, k.label, k.lamp, k.move, k.near, NSStringFromSize(r.size), scale];
    NSImage *i = [made objectForKey:name];
    if (!i) {
        i = render(k, r.size, scale);
        if (!i) return false;
        if (k.move == 0 || k.move == 1 || fabs(k.move - 0.7) < 1e-6) [made setObject:i forKey:name];
    }
    [i drawInRect:r fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    return true;
}

void key_prepare(void) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ @autoreleasepool { ready(); } });
}
