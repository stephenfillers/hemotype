#import "scene.h"
#import <Metal/Metal.h>

// Light is traced through each vial one surface at a time: glass, liquid, air, glass again, bending at
// each. One unit is the distance between two vials; they stand on y = 0.
static NSString *const SHADER = @R"(
#include <metal_stdlib>
using namespace metal;

struct Scene { float width, height, floor, pitch; float lit[4], tilt[4], slope[4], ripple[4]; float drained; int samples; float time; };

constant float R = 0.33, WALL = 0.034, LEVEL = 1.02;
constant float3 ROOM = float3(0.051, 0.059, 0.067);
constant float3 GLOW[4] = { float3(1.0, 0.91, 0.74), float3(1.0, 0.60, 0.08), float3(1.0, 0.29, 0.05), float3(0.95, 0.05, 0.08) };
// The same light after a longer way through the liquid.
constant float3 DEEP[4] = { float3(0.66, 0.55, 0.38), float3(0.62, 0.25, 0.01), float3(0.50, 0.07, 0.01), float3(0.30, 0.0, 0.02) };

static float2 turn(float2 p, float a) { float c = cos(a), s = sin(a); return float2(c * p.x - s * p.y, s * p.x + c * p.y); }
static float hash(float n) { return fract(sin(n * 127.1) * 43758.5453); }
static float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
static float box(float2 p, float r, float low, float high, float soft) {
    float2 q = abs(float2(p.x, p.y - (low + high) * 0.5)) - float2(r, (high - low) * 0.5) + soft;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - soft;
}

// A vial is turned on a lathe, so its shapes only need (distance from the axis, height).
static float outside(float2 p) { return smin(box(p, R, 0.0, 1.46, 0.055), box(p, 0.195, 1.2, 1.80, 0.01), 0.13); }
static float within(float2 p) { return smin(box(p, R - WALL, 0.055, 1.43, 0.06), box(p, 0.158, 1.2, 1.80, 0.01), 0.13); }
static float crimp(float2 p) { return min(box(p, 0.285, 1.655, 1.835, 0.012), box(p, 0.293, 1.655, 1.685, 0.012)); }
static float lid(float2 p) { return max(box(p, 0.305, 1.845, 2.03, 0.03), -box(p, 0.20, 2.022, 2.1, 0.004)); }
static float plug(float2 p) { return box(p, 0.152, 1.60, 1.80, 0.01); }
static float solid(float2 p) { return min(min(crimp(p), lid(p)), plug(p)); }

static float3 lathe_normal(float3 p, float2 slope) {
    float r = max(length(p.xz), 1e-4);
    return normalize(float3(p.x / r * slope.x, slope.y, p.z / r * slope.x));
}
#define NORMAL(shape, p) lathe_normal(p, float2(shape(float2(length(p.xz) + 0.001, p.y)) - shape(float2(length(p.xz) - 0.001, p.y)), \
                                                shape(float2(length(p.xz), p.y + 0.001)) - shape(float2(length(p.xz), p.y - 0.001))))

// How high the liquid stands at a spot: level, tipped by the slosh, rippled, and climbing the glass.
static float surface(float2 p, int i, constant Scene &s) {
    float t = s.time, edge = length(p) / (R - WALL);
    float wave = 0.55 * sin(p.x * 17.0 - t * 15.0) + 0.45 * sin(p.y * 15.0 + p.x * 9.0 + t * 12.0) + 0.5 * sin(length(p) * 24.0 - t * 18.0);
    return LEVEL + s.slope[i] * p.x + 0.3 * s.slope[i] * p.y + s.ripple[i] * wave + 0.018 * pow(min(edge, 1.0), 9.0);
}

// What glass and metal reflect: a dark room, a tall softbox each side and a faint ceiling.
static float3 studio(float3 d) {
    float3 c = mix(float3(0.012, 0.014, 0.018), float3(0.20, 0.215, 0.235), smoothstep(-0.1, 1.0, d.y));
    float side = atan2(d.x, abs(d.z) + 0.001);
    float high = smoothstep(-0.75, -0.1, d.y);
    c += float3(2.5, 2.65, 2.8) * smoothstep(0.24, 0.10, abs(side + 0.95)) * high;
    c += float3(1.7, 1.8, 1.95) * smoothstep(0.17, 0.06, abs(side - 1.05)) * high;
    return c;
}

// The colored light that lit vials throw on a point facing `n`.
static float3 spill(float3 p, float3 n, constant Scene &s) {
    float3 c = 0;
    for (int i = 0; i < 4; i++) {
        float3 to = float3(i - 1.5, clamp(p.y, 0.2, LEVEL), 0) - p;
        float d = length(to);
        c += GLOW[i] * s.lit[i] * (0.25 + 0.75 * saturate(dot(n, to / max(d, 1e-3)))) / (1.0 + 5.0 * d * d);
    }
    return c;
}

static float3 backdrop(float3 o, float3 d, constant Scene &s) {
    float3 wall = o + d * ((-1.5 - o.z) / min(d.z, -0.05));
    float3 c = ROOM;
    for (int i = 0; i < 4; i++) {
        float2 a = float2(wall.x - (i - 1.5), wall.y - clamp(wall.y, 0.2, 0.9));
        c += GLOW[i] * s.lit[i] * 0.13 * exp(-dot(a, a) * 2.4);
    }
    if (d.y > -0.001) return c;
    float3 p = o - d * (o.y / d.y);
    float3 f = ROOM * (1.0 + 0.7 * exp(-(p.z - 0.6) * (p.z - 0.6) * 0.9));
    for (int i = 0; i < 4; i++) {
        float e = max(length(p.xz - float2(i - 1.5, 0)) - R * 0.9, 0.0);
        f *= 1.0 - 0.72 * exp(-e * 9.0);
        f += GLOW[i] * s.lit[i] * (0.24 * exp(-e * 2.8) + 0.34 * exp(-e * 11.0));
        f += GLOW[i] * 0.05 * (1.0 - s.lit[i]) * exp(-e * 9.0);
    }
    return mix(f, c, smoothstep(-0.6, -1.5, p.z));
}

// The plant. `part` gets 0 for stem and root, 1 for leaf; `at` the place on the leaf.
static float plant(float3 p, int tank, constant Scene &s, thread float &part, thread float2 &at) {
    float tall = 0.40 + 0.115 * tank, foot = 0.34, time = s.time;
    float3 q = p;
    float up = clamp((q.y - foot) / tall, -0.6, 1.1);
    // It trails behind when the liquid moves.
    q.x += 0.025 * sin(up * 3.0 + tank * 2.1 + time * 0.55) * (0.4 + up) + 0.22 * s.slope[tank] * up * abs(up);
    q.z += 0.02 * cos(up * 2.3 + tank + time * 0.42);
    float best = length(float3(q.x, q.y - clamp(q.y, foot, foot + tall), q.z)) - mix(0.0095, 0.0045, saturate(up));
    part = 0;
    at = 0;
    for (int i = 0; i < 5; i++) {  // roots
        float a = i * 2.4 + tank, deep = 0.13 + 0.09 * hash(i + tank * 7.0);
        float t = clamp((foot - q.y) / deep, 0.0, 1.0);
        float2 o = float2(cos(a), sin(a)) * (0.09 * sqrt(t) + 0.010 * sin(t * 9.0 + i));
        best = min(best, 0.7 * (length(float3(q.x - o.x, q.y - clamp(q.y, foot - deep, foot), q.z - o.y)) - 0.005 * (1.2 - t)));
    }
    int leaves = 5 + 2 * tank;
    for (int i = 0; i < leaves; i++) {
        float k = float(i) / float(leaves - 1);
        float3 l = q - float3(0, foot + tall * (0.14 + 0.86 * k), 0);
        float size = mix(0.25, 0.155, k);
        if (dot(l, l) > (size + 0.1) * (size + 0.1)) { best = min(best, length(l) - size); continue; }
        l.xz = turn(l.xz, i * 2.39996 + tank * 1.3);
        l.xy = turn(l.xy, -(mix(0.62, 1.32, k) + 0.05 * sin(time * 0.6 + i * 1.7)));
        float x = l.x / size, bend = l.y + 0.42 * size * x * x - 0.9 * l.z * l.z / size, inside = clamp(x, 0.0, 1.0);
        float half_width = size * 0.36 * pow(sin(M_PI_F * pow(inside, 0.72)), 0.85);
        float d = (length(float3(max(abs(l.z) - half_width, 0.0), bend, (x - inside) * size)) - 0.003) * 0.62;
        if (d < best) { best = d; part = 1; at = float2(x, l.z / size); }
    }
    return best;
}
static float plant(float3 p, int tank, constant Scene &s) { float a; float2 b; return plant(p, tank, s, a, b); }

static float3 plant_color(float3 p, float3 d, int i, float3 mid, constant Scene &s) {
    float part; float2 at;
    plant(p, i, s, part, at);
    float2 e = float2(0.003, 0);
    float3 m = normalize(float3(plant(p + e.xyy, i, s) - plant(p - e.xyy, i, s), plant(p + e.yxy, i, s) - plant(p - e.yxy, i, s),
                                plant(p + e.yyx, i, s) - plant(p - e.yyx, i, s)) + 1e-6);
    float3 sun = normalize(float3(-0.5, 0.8, 0.45));
    float front = saturate(dot(m, sun)), back = saturate(-dot(m, sun));
    float rib = smoothstep(0.022, 0.006, abs(at.y));
    float vein = smoothstep(0.10, 0.02, abs(fract((at.x - abs(at.y) * 1.3) * 6.5) - 0.5)) * 0.45;
    float3 skin = part > 0.5 ? mix(float3(0.17, 0.38, 0.14), float3(0.50, 0.11, 0.14), max(rib, vein)) : float3(0.38, 0.17, 0.14);
    float3 c = skin * (0.35 + 1.5 * front + 0.75 * back) + skin * 2.0 * spill(p + mid, m, s) * (1.0 - s.lit[i]);
    return c * (1.0 + 0.7 * s.drained * (1.0 - s.lit[i])) + 0.14 * pow(saturate(dot(reflect(d, m), sun)), 18.0);
}

static float3 fitting(float3 p, float3 d, float3 n, int i, float3 mid, constant Scene &s) {
    float2 q = float2(length(p.xz), p.y);
    float3 r = reflect(d, n), glow = spill(p + mid, n, s);
    float fresnel = pow(1.0 - saturate(dot(n, -d)), 5.0);
    if (crimp(q) < 0.002) {  // brushed aluminum: its highlights smear into upright bands
        float a = atan2(n.x, max(n.z, 0.0) + 1e-3);
        float band = 0.16 + 0.62 * exp(-pow((a + 0.62) * 3.4, 2.0)) + 0.34 * exp(-pow((a - 0.25) * 4.2, 2.0)) + 0.40 * exp(-pow((a - 1.05) * 5.0, 2.0));
        band *= 1.0 + 0.05 * sin(p.y * 900.0);
        float3 c = float3(1.12, 1.13, 1.15) * band * mix(1.0, 0.55, smoothstep(0.3, 0.9, abs(n.y)));
        return c * mix(0.45, 1.0, smoothstep(1.655, 1.69, p.y)) + 0.6 * glow;
    }
    // The cap and stopper: matte rubber with a soft sheen.
    float wrap = 0.5 + 0.5 * dot(n, normalize(float3(-0.5, 0.75, 0.55)));
    float3 c = float3(0.20, 0.215, 0.235) * (0.25 + 1.0 * wrap * wrap) + studio(r) * (0.018 + 0.12 * fresnel) + 0.25 * glow;
    if (q.y > 2.0) c += 0.05 * smoothstep(0.006, 0.0, abs(q.x - 0.20)) + 0.035 * step(q.x, 0.20);
    return p.y < 1.8 ? c * 0.5 + GLOW[i] * s.lit[i] * 0.12 : c;
}

// Follows one ray through vial `i`. `o` and `d` are in the vial's own frame, `mid` is where it stands.
static float3 vial(float3 o, float3 d, int i, float3 mid, constant Scene &s) {
    enum Place { ROOM_AIR, GLASS, LIQUID, AIR };
    constexpr float EPS = 0.0008;
    float lit = s.lit[i];
    float3 color = 0, left = 1;
    int place = ROOM_AIR;
    float back = s.tilt[i];
    for (int hop = 0; hop < 11; hop++) {
        // March to the next surface.
        float t = 0;
        int hit = 0;  // 1 outer glass, 2 inner glass, 3 liquid surface, 4 plant, 5 metal or rubber
        for (int k = 0; k < 90; k++) {
            float3 p = o + d * t;
            float2 q = float2(length(p.xz), p.y);
            float e;
            if (place == ROOM_AIR) {
                float a = outside(q), b = solid(q);
                e = min(a, b);
                if (e < EPS) { hit = b < a ? 5 : 1; break; }
                if (p.z < -0.6 || t > 3.0) break;
            } else if (place == GLASS) {
                float a = -outside(q), b = within(q), c = solid(q);
                e = min(min(a, b), c);
                if (e < EPS) { hit = c < EPS ? 5 : a < b ? 1 : 2; break; }
            } else {
                float a = -within(q), b = abs(p.y - surface(p.xz, i, s)) * 0.55, c = plug(q), g = plant(p, i, s);
                e = min(min(a, b), min(c, g));
                if (e < EPS) { hit = g < EPS * 1.3 ? 4 : c < EPS ? 5 : b < a ? 3 : 2; break; }
            }
            t += max(e, 0.0006);
        }
        float3 from = o;
        o += d * t;
        if (place == LIQUID) {  // light the liquid soaks up, and the light it gives off
            float3 m = (from + o) * 0.5;
            float y = m.y / LEVEL;
            float lamp = 0.30 + 0.85 * exp(-y * 2.6) + 0.30 * exp(-abs(1.0 - y) * 7.0);
            float3 w = m * 4.1 + i * 2.0;
            lamp *= 1.0 + 0.15 * sin(w.x * 1.3 + 1.7 * sin(w.y * 1.1 - s.time * 0.25) + 9.0 * s.slope[i]) * sin(w.y * 1.7 + w.z + s.time * 0.2);
            // Darker in the middle, where you look through the most of it.
            float core = smoothstep(0.15, 0.62, t);
            float3 deep = DEEP[i], bright = GLOW[i];
            float grey = dot(bright, float3(0.3, 0.55, 0.15));
            bright = mix(bright, float3(mix(grey, 0.92, lit)), 0.8 * s.drained);
            deep = mix(deep, float3(mix(grey * 0.35, 0.42, lit)), 0.8 * s.drained);
            float3 light = mix(bright, deep, core * (lit > 0 ? mix(0.9, 0.55, lit) : 0.9)) * lamp;
            light = mix(light, mix(bright, float3(1), 0.4), lit * 0.55 * smoothstep(0.85, 1.25, lamp));
            light *= mix(0.42, 1.18, lit);
            float murk = 1.0 - exp(-t * mix(5.5, hit == 4 ? 3.2 : 6.5, lit));
            if (hit == 4) murk *= 0.72;
            color += left * light * murk;
            left *= 1.0 - murk;
            for (int k = 0; k < 6; k++) {  // bubbles
                float id = k + i * 11.0, size = 0.006 + 0.008 * hash(id), a = 6.28 * hash(id + 9.0), wide = 0.08 + 0.15 * hash(id + 1.0);
                float rise = fract(hash(id + 3.0) + s.time * (0.03 + 0.03 * hash(id + 5.0)));
                float3 b = float3(cos(a) * wide, 0.08 + rise * (LEVEL - 0.13), sin(a) * wide);
                float along = dot(b - from, d);
                if (along < 0 || along > t) continue;
                float f = length(from + d * along - b) / size;
                color += bright * (0.25 + 0.4 * lit) * smoothstep(1.0, 0.8, f) * smoothstep(0.35, 0.95, f);
            }
        }
        float3 p = o;
        if (hit == 0) {
            o.xy = turn(o.xy, back); d.xy = turn(d.xy, back);
            return color + left * backdrop(o + mid, d, s);
        }
        if (hit == 4) return color + left * plant_color(p, d, i, mid, s) * (place == LIQUID ? mix(1.0, 0.35, lit) : 1.0);
        if (hit == 5) return color + left * fitting(p, d, NORMAL(solid, p), i, mid, s);
        // Cross the surface: some light reflects, the rest bends.
        float3 n;
        float now = place == GLASS ? 1.5 : place == LIQUID ? 1.34 : 1.0, next;
        int to;
        if (hit == 1) { n = NORMAL(outside, p); to = place == GLASS ? ROOM_AIR : GLASS; }
        else if (hit == 2) { n = NORMAL(within, p); to = place != GLASS ? GLASS : p.y < surface(p.xz, i, s) ? LIQUID : AIR; }
        else {
            float2 e = float2(0.004, 0);
            n = normalize(float3(surface(p.xz - e.xy, i, s) - surface(p.xz + e.xy, i, s), 0.008, surface(p.xz - e.yx, i, s) - surface(p.xz + e.yx, i, s)));
            to = place == LIQUID ? AIR : LIQUID;
        }
        next = to == GLASS ? 1.5 : to == LIQUID ? 1.34 : 1.0;
        if (dot(n, d) > 0) n = -n;
        float face = saturate(dot(n, -d)), base = pow((now - next) / (now + next), 2.0), f = base + (1.0 - base) * pow(1.0 - face, 5.0);
        float3 bent = refract(d, n, now / next), flip = reflect(d, n);
        if (dot(bent, bent) < 0.01) {  // total reflection
            d = flip;
            o = p + n * 0.003;
            continue;
        }
        float3 shine = studio(flip) + 0.5 * spill(p + mid, n, s);
        color += left * f * shine * (hit == 3 ? 1.6 : 1.0);
        if (hit == 3) {  // the liquid's skin catches light, most of all where it meets the glass
            float ring = smoothstep(0.80, 0.97, length(p.xz) / (R - WALL));
            color += left * mix(GLOW[i], float3(0.8), 0.35 + 0.5 * s.drained) * (0.09 + 0.62 * ring) * mix(0.45, 1.0, lit);
            left *= 0.85;
        }
        if (place == ROOM_AIR) color += float3(0.42, 0.46, 0.50) * smoothstep(0.34, 0.06, face) * mix(1.0, 0.5, smoothstep(0.3, 0.0, p.y));
        left *= 1.0 - f;
        place = to;
        d = normalize(bent);
        o = p - n * 0.003;
        if (place == ROOM_AIR) {
            o.xy = turn(o.xy, back); d.xy = turn(d.xy, back);
            // Glass in a dark room is drawn by its lamps, which it bends into view at the edges.
            return color + left * (backdrop(o + mid, d, s) + 0.42 * max(studio(d) - 0.16, 0.0));
        }
    }
    return color + left * ROOM;
}

kernel void render(texture2d<float, access::write> to [[texture(0)]], constant Scene &s [[buffer(0)]],
                   uint2 id [[thread_position_in_grid]]) {
    float2 size = float2(to.get_width(), to.get_height());
    float3 sum = 0, d = normalize(float3(0, -0.145, -1));
    const int N = s.samples;
    for (int k = 0; k < N * N; k++) {
        float2 at = (float2(id) + (float2(k % N, k / N) + 0.5) / N) / size * float2(s.width, s.height);
        float3 aim = float3((at.x - s.width * 0.5) / s.pitch, (s.floor - at.y) / s.pitch, 0);
        int i = int(clamp(round(aim.x + 1.5), 0.0, 3.0));
        float3 mid = float3(i - 1.5, 0, 0), o = aim - d * 0.62, c;
        // The vial rocks on its base, so turn the ray the other way instead.
        float3 own = o - mid, way = d;
        own.xy = turn(own.xy, -s.tilt[i]);
        way.xy = turn(way.xy, -s.tilt[i]);
        if (abs(own.x) < 0.36 && aim.y > -0.12 && aim.y < 2.2) c = vial(own, way, i, mid, s);
        else c = backdrop(o, d, s);
        for (int j = 0; j < 4; j++) {  // bloom
            float2 a = max(abs(aim.xy - float2(j - 1.5, LEVEL * 0.5)) - float2(R, LEVEL * 0.5), 0.0);
            c += GLOW[j] * s.lit[j] * 0.13 * exp(-length(a) * 6.5);
        }
        sum += min(c, 1.0);
    }
    float3 c = sum / float(N * N);
    float x = abs((float(id.x) + 0.5) / size.x - 0.5) * 2.0, y = (float(id.y) + 0.5) / size.y;
    c = mix(c, ROOM, max(smoothstep(0.86, 0.99, y), smoothstep(0.90, 1.0, x)));
    float grain = (fract(sin(dot(float2(id), float2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
    to.write(float4(c + grain, 1), id);
}
)";

CGImageRef scene_render(Scene s, CGFloat scale) {
    static id<MTLCommandQueue> queue;
    static id<MTLComputePipelineState> pipeline;
    static id<MTLTexture> picture;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        id<MTLDevice> gpu = MTLCreateSystemDefaultDevice();
        NSError *e = nil;
        id<MTLLibrary> code = [gpu newLibraryWithSource:SHADER options:nil error:&e];
        id<MTLFunction> f = [code newFunctionWithName:@"render"];
        if (f) pipeline = [gpu newComputePipelineStateWithFunction:f error:&e];
        if (pipeline) queue = [gpu newCommandQueue];
        else NSLog(@"Bloodleaf can't draw the vials: %@", e.localizedDescription);
    });
    if (!queue) return NULL;
    NSUInteger w = (NSUInteger)lround(s.width * scale), h = (NSUInteger)lround(s.height * scale);
    if (!picture || picture.width != w || picture.height != h) {
        MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:w height:h mipmapped:NO];
        d.usage = MTLTextureUsageShaderWrite;
        d.storageMode = MTLStorageModeShared;
        picture = [queue.device newTextureWithDescriptor:d];
    }
    id<MTLCommandBuffer> work = [queue commandBuffer];
    id<MTLComputeCommandEncoder> pass = [work computeCommandEncoder];
    [pass setComputePipelineState:pipeline];
    [pass setTexture:picture atIndex:0];
    [pass setBytes:&s length:sizeof s atIndex:0];
    [pass dispatchThreads:MTLSizeMake(w, h, 1) threadsPerThreadgroup:MTLSizeMake(8, 8, 1)];
    [pass endEncoding];
    [work commit];
    [work waitUntilCompleted];
    if (work.status != MTLCommandBufferStatusCompleted) return NULL;
    NSMutableData *bytes = [NSMutableData dataWithLength:w * h * 4];
    [picture getBytes:bytes.mutableBytes bytesPerRow:w * 4 fromRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0];
    CGDataProviderRef from = CGDataProviderCreateWithCFData((__bridge CFDataRef)bytes);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef image = CGImageCreate(w, h, 8, 32, w * 4, space, kCGImageAlphaNoneSkipLast | kCGBitmapByteOrderDefault, from, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(from);
    return image;
}
