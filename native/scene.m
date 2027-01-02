#import "scene.h"
#import <Metal/Metal.h>

// Light is traced through each vial one surface at a time: glass, liquid, air, glass again, bending at
// each. One unit is the distance between two vials; they stand on y = 0.
static NSString *const SHADER = @R"(
#include <metal_stdlib>
using namespace metal;

struct Scene { float width, height, floor, pitch; int kind[4]; int place; float lit[4], wake[4], tilt[4], slope[4], ripple[4], stir[4], flare[4], lift[4]; int samples; float time, spread, shift, down, top, bottom; };

constant float R = 0.33, WALL = 0.034;
constant float3 ROOM = float3(0.051, 0.059, 0.067);
// The liquids, in the order of vials.h. First their color near the glass.
constant float3 GLOWS[12] = {
    float3(0.96, 0.94, 0.86), float3(1.0, 0.60, 0.08), float3(1.0, 0.29, 0.05), float3(0.95, 0.05, 0.08),
    float3(1.0, 0.13, 0.07), float3(1.0, 0.36, 0.52), float3(1.0, 0.74, 0.12), float3(0.24, 0.80, 0.16),
    float3(0.10, 0.36, 1.0), float3(0.36, 0.84, 1.0), float3(0.56, 0.24, 1.0), float3(0.74, 0.79, 0.84),
};
// The same light after a longer way through the liquid.
constant float3 DEEPS[12] = {
    float3(0.60, 0.60, 0.55), float3(0.62, 0.25, 0.01), float3(0.50, 0.07, 0.01), float3(0.30, 0.0, 0.02),
    float3(0.62, 0.02, 0.02), float3(0.66, 0.08, 0.24), float3(0.66, 0.36, 0.02), float3(0.03, 0.30, 0.05),
    float3(0.01, 0.07, 0.52), float3(0.06, 0.34, 0.66), float3(0.20, 0.03, 0.52), float3(0.40, 0.44, 0.48),
};
// How fast each liquid closes up, from clear to thick, and how many bubbles (or flecks) it holds.
constant float THICK[12] = { 1.5, 4.4, 5.5, 8.0, 5.0, 3.4, 4.0, 8.0, 5.0, 2.6, 5.0, 20.0 };
constant int BUBBLES[12] = { 18, 6, 3, 0, 12, 4, 30, 0, 3, 10, 3, 0 };
// How high each one stands. No two neighbors in the case or on the first shelf match, and none is under
// 0.99: the glass is straight from 0.1 to about 1.3, and the liquid is what there is to see.
constant float LEVELS[12] = { 1.14, 1.03, 1.20, 1.10, 1.02, 0.99, 1.17, 1.13, 1.00, 1.18, 1.05, 1.01 };
enum Kind { SALINE, PLASMA, IODINE, VENOUS, ARTERIAL, EOSIN, ICHOR, BILIVERDIN, HEMOCYANIN, LUMINOL, HEMERYTHRIN, MERCURY };
enum Backing { PLACE_ROOM, PLACE_CASE, PLACE_NONE };

// Where a vial stands. The app icon spreads them out to show just one.
static float stand(int i, constant Scene &s) { return (float(i) - 1.5) * s.spread; }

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

// How high the liquid in place `i` stands at rest.
static float level_of(int i, constant Scene &s) { return s.kind[i] < 0 ? 1.08 : LEVELS[s.kind[i]]; }

// How high the liquid stands at a spot: level, tipped by the slosh, rippled, and climbing the glass.
static float surface(float2 p, int i, constant Scene &s) {
    float t = s.time, edge = length(p) / (R - WALL);
    float wave = 0.55 * sin(p.x * 17.0 - t * 15.0) + 0.45 * sin(p.y * 15.0 + p.x * 9.0 + t * 12.0) + 0.5 * sin(length(p) * 24.0 - t * 18.0);
    return level_of(i, s) + s.slope[i] * p.x + 0.3 * s.slope[i] * p.y + s.ripple[i] * wave + (s.kind[i] == MERCURY ? -0.05 : 0.018) * pow(min(edge, 1.0), s.kind[i] == MERCURY ? 4.0 : 9.0);
}

// The color of the vial in place `i`, black if there is none.
static float3 glow_of(int i, constant Scene &s) { return s.kind[i] < 0 ? float3(0) : GLOWS[s.kind[i]]; }

// How bright a vial's own liquid is, whether it glows or is only lit from behind.
static float bright_of(int i, constant Scene &s) { return max(s.lit[i], s.wake[i]); }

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
        float3 to = float3(stand(i, s), clamp(p.y, 0.2, level_of(i, s)), 0) - p;
        float d = length(to);
        c += glow_of(i, s) * s.lit[i] * (0.25 + 0.75 * saturate(dot(n, to / max(d, 1e-3)))) / (1.0 + 5.0 * d * d);
    }
    return c;
}

static float noise(float3 p) {
    float3 c = floor(p), f = p - c;
    f = f * f * (3.0 - 2.0 * f);
    float n[8];
    for (int k = 0; k < 8; k++) n[k] = hash(dot(c + float3(k & 1, k >> 1 & 1, k >> 2), float3(1.0, 57.3, 113.7)));
    return mix(mix(mix(n[0], n[1], f.x), mix(n[2], n[3], f.x), f.y), mix(mix(n[4], n[5], f.x), mix(n[6], n[7], f.x), f.y), f.z);
}

// The case: dark foam, cut to the outline of each vial, which lies half sunk in it. Lit from above.
static float cutout(float2 p) { return smin(smin(outside(p), crimp(p), 0.05), lid(p), 0.05) - 0.022; }
// Closed-cell foam: smooth and matte, with fine pores. 1 is flat; a pore is darker, and lit on its lower lip.
static float pores(float2 p) {
    p *= 38.0;
    float2 c = floor(p);
    float shade = 1.0;
    for (int k = 0; k < 9; k++) {
        float2 at = c + float2(k % 3 - 1, k / 3 - 1);
        float id = dot(at, float2(1.0, 157.0)), size = 0.16 + 0.34 * pow(hash(id + 3.1), 2.0);
        float2 off = p - at - 0.2 - 0.6 * float2(hash(id), hash(id + 7.7));
        float far = length(off) / size;
        shade -= 0.50 * smoothstep(1.0, 0.45, far);
        shade += 0.34 * smoothstep(0.45, 0.0, abs(far - 1.12)) * saturate(-off.y / size);
    }
    return shade;
}

// How strongly a vial's liquid lights a spot `x` from its axis, if it stands `level` high: full beside it, fading with distance. The
// cap and neck give off nothing.
static float near_liquid(float x, float y, float level) {
    float d = length(float2(max(abs(x) - R, 0.0), max(max(y - level + 0.06, 0.10 - y), 0.0)));
    float near = saturate(1.0 - d / 0.46);
    return near * near * near;  // it is gone before the next vial or row
}

static float3 foam(float3 o, float3 d, constant Scene &s) {
    float3 p = o + d * (-o.z / min(d.z, -0.05));
    int i = int(clamp(round(p.x / s.spread + 1.5), 0.0, 3.0));
    float x = p.x - stand(i, s), y = p.y;
    float2 q = float2(abs(x), y);
    float e = cutout(q);
    float3 c = float3(0.118, 0.123, 0.132), own = glow_of(i, s) * near_liquid(x, y, level_of(i, s)), light = 0;
    for (int j = 0; j < 4; j++) {
        if (s.lit[j] > 0.001) light += glow_of(j, s) * s.lit[j] * near_liquid(p.x - stand(j, s), y, level_of(j, s));
    }
    float2 n = normalize(float2((cutout(q + float2(0.004, 0)) - cutout(q - float2(0.004, 0))) * sign(x), cutout(q + float2(0, 0.004)) - cutout(q - float2(0, 0.004))) + 1e-5);
    if (e > 0) {
        float cell = mix(1.0, pores(p.xy), smoothstep(0.0, 0.03, e));
        c *= 1.0 - 0.35 * exp(-e * 30.0);                                  // the foam rounds off into the cut
        c += light * (0.24 + 0.20 * exp(-e * 14.0));
        c *= cell;
        return c + float3(0.17, 0.178, 0.186) * smoothstep(0.022, 0.006, e) * saturate(-n.y * 0.8 + 0.25);  // its lower lip catches the light
    }
    // Inside, the wall curves down to the bottom: the side that faces up is lit, the other in shadow.
    float deep = smoothstep(0.0, -0.26, e);
    float face = mix(saturate(0.30 - 0.75 * n.y), 0.34, deep);
    c *= 0.10 + 0.55 * face * smoothstep(0.0, -0.05, e);
    return c + 0.02 * own + 0.42 * light;
}

static float3 backdrop(float3 o, float3 d, constant Scene &s) {
    if (s.place == PLACE_CASE) return foam(o, d, s);
    if (s.place == PLACE_NONE) return 0;
    float3 wall = o + d * ((-1.5 - o.z) / min(d.z, -0.05));
    float3 c = ROOM;
    for (int i = 0; i < 4; i++) {
        float2 a = float2(wall.x - stand(i, s), wall.y - clamp(wall.y, 0.2, 0.9));
        c += glow_of(i, s) * s.lit[i] * 0.13 * exp(-dot(a, a) * 2.4);
    }
    if (d.y > -0.001) return c;
    float3 p = o - d * (o.y / d.y);
    float3 f = ROOM * (1.0 + 0.7 * exp(-(p.z - 0.6) * (p.z - 0.6) * 0.9));
    for (int i = 0; i < 4; i++) {
        if (s.kind[i] < 0) continue;
        float e = max(length(p.xz - float2(stand(i, s), 0)) - R * 0.9, 0.0);
        f *= 1.0 - 0.72 * exp(-e * 9.0);
        f += glow_of(i, s) * s.lit[i] * (0.24 * exp(-e * 2.8) + 0.34 * exp(-e * 11.0));
        f += glow_of(i, s) * 0.05 * (1.0 - s.lit[i]) * exp(-e * 9.0);
    }
    return mix(f, c, smoothstep(-0.6, -1.5, p.z));
}

// Threads that fold into each other, between 0 and 1. Higher `thin` makes finer ones.
static float swirl(float3 p, float3 size, float fold, float thin, float t) {
    float3 w = float3(noise(p * 3.6 + float3(0, -t * 0.22, 0)), noise(p * 3.6 + float3(7, t * 0.18, 3)), noise(p * 3.6 + float3(2, 9, t * 0.2)));
    return pow(1.0 - abs(2.0 * noise(p * size + fold * w) - 1.0), thin);
}

// How light or dark the liquid is at a spot, around 1. Shaking a vial stirs it.
static float mixture(int i, float3 p, constant Scene &s) {
    float t = s.stir[i];
    switch (s.kind[i]) {
        case PLASMA: return 0.62 + 0.50 * noise(p * 5.0 + float3(0, -t * 0.3, t * 0.2)) + 0.28 * noise(p * 11.0 + float3(t * 0.3, 0, 4));
        case IODINE: return 0.50 + 1.25 * swirl(p, float3(4.0, 2.4, 4.0), 3.4, 5.0, t);
        case VENOUS: return 0.66 + 0.55 * noise(p * float3(2.6, 1.7, 2.6) + float3(0, -t * 0.12, t * 0.07));
        case ARTERIAL: return 0.70 + 0.55 * noise(p * float3(4.5, 2.2, 4.5) + float3(0, -t * 1.1, t * 0.4));
        case EOSIN: return 0.50 + 1.7 * swirl(p + float3(0, t * 0.03, 0), float3(7.0, 1.3, 7.0), 2.4, 9.0, t * 0.7);
        case ICHOR: return 0.72 + 0.5 * noise(p * 3.0 + float3(0, -t * 0.2, t * 0.1));
        case BILIVERDIN: {
            float a = noise(p * 2.8 + float3(0, t * 0.10, 0)), b = noise(p * 7.0 + float3(3, t * 0.14, t * 0.05));
            return 0.38 + 1.15 * a * (0.55 + 0.75 * b);
        }
        case HEMOCYANIN: {
            float a = 0.65 * noise(p * 4.0 + float3(0, -t * 0.14, t * 0.10)) + 0.35 * noise(p * 9.0 + float3(t * 0.12, 0, 5));
            return 0.42 + 1.15 * smoothstep(0.34, 0.72, a);
        }
        case LUMINOL: return (0.66 + 0.5 * noise(p * 5.0 + float3(0, -t * 0.5, t * 0.3))) * (1.0 + 1.6 * s.flare[i]);
        case HEMERYTHRIN: return 0.48 + 1.15 * swirl(p.zyx, float3(3.0, 3.4, 3.0), 4.4, 3.0, t * 0.8);
        default: return 1.0;
    }
}

// The same, over the stretch of a ray that lies in the liquid. What is nearest shows most.
static float clouds(int i, float3 from, float3 d, float t, constant Scene &s) {
    float cloud = 0, sum = 0;
    for (int k = 0; k < 4; k++) {
        float way = (k + 0.5) * min(t, 0.5) / 4.0, weight = exp(-way * THICK[s.kind[i]] * 0.8);
        cloud += weight * mixture(i, from + d * way, s);
        sum += weight;
    }
    return cloud / sum;
}

// The bubbles and flecks on that stretch.
static float3 bubbles(int i, float3 from, float3 d, float t, constant Scene &s) {
    const int kind = s.kind[i];
    float3 color = 0, bright = glow_of(i, s);
    for (int k = 0; k < BUBBLES[kind]; k++) {
        float id = k + kind * 11.0, size = kind == ICHOR ? 0.005 + 0.007 * hash(id) : 0.006 + 0.011 * hash(id) * hash(id + 2.0), a = 6.28 * hash(id + 9.0), wide = 0.08 + 0.15 * hash(id + 1.0);
        float rise = fract(hash(id + 3.0) + (kind == ICHOR ? -0.25 * s.stir[i] : kind == ARTERIAL ? 2.0 * s.time : s.time) * (0.03 + 0.05 * hash(id + 5.0)));
        float3 b = float3(cos(a) * wide, 0.08 + rise * (level_of(i, s) - 0.13), sin(a) * wide);
        float along = dot(b - from, d);
        if (along < 0 || along > t) continue;
        float f = length(from + d * along - b) / size;
        if (kind == ICHOR) {  // leaf gold, which flashes as it turns
            float flash = pow(0.5 + 0.5 * sin(s.stir[i] * (0.8 + 1.6 * hash(id + 7.0)) + 6.28 * hash(id + 4.0)), 4.0);
            color += float3(1.0, 0.86, 0.45) * (0.10 + (0.5 + 0.6 * bright_of(i, s)) * flash) * smoothstep(1.0, 0.5, f);
            continue;
        }
        color += bright * (0.25 + 0.4 * bright_of(i, s)) * smoothstep(1.0, 0.8, f) * smoothstep(0.35, 0.95, f);
    }
    return color;
}

// The light of the liquid, whose color is `body` in even light and `lamp` strong, where `cloud` is its mixture.
static float3 shine_of(int i, float3 body, float weight, float lamp, float cloud, constant Scene &s) {
    float lit = bright_of(i, s), flare = s.kind[i] == LUMINOL ? s.flare[i] : 0.0;
    float3 light = mix(body * cloud, mix(glow_of(i, s), float3(1), 0.4) * weight, lit * 0.55 * smoothstep(0.85, 1.25, lamp * cloud));
    return light * mix(0.42 + 0.5 * flare, 1.18, lit);
}

// What a ray met of the liquid, for a vial at rest: its glass is traced once, and then only the liquid is redone.
struct Wet { float3 from, way, body; float t, weight, lamp, most; };

// Mercury lets no light in: it is a mirror.
static float3 mirror(float3 d, float3 n, int i, constant Scene &s) {
    float3 r = reflect(d, n);
    float band = 0.30 * exp(-pow((atan2(n.x, max(n.z, 0.0) + 1e-3) + 0.15) * 2.6, 2.0));
    float3 c = studio(r) * 0.55 + float3(0.9, 0.95, 1.0) * (band + 0.10 + 0.16 * saturate(r.y));
    return c * mix(0.55, 1.25, bright_of(i, s)) + glow_of(i, s) * s.lit[i] * 0.16;
}

// Wear on a cap and its metal: fine marks, in other places on every vial. 0 to 1.
static float marks(float2 p, int kind) {
    float most = 0;
    for (int k = 0; k < 5; k++) {
        float id = kind * 17.0 + k * 5.0 + 2.0;
        bool cap = k < 3;
        if (hash(id + 4.0) < 0.35) continue;
        float2 at = float2(mix(-0.24, 0.24, hash(id)), cap ? mix(1.88, 2.0, hash(id + 1.0)) : mix(1.70, 1.81, hash(id + 1.0)));
        float a = mix(-0.9, 0.9, hash(id + 2.0)), reach = mix(0.025, 0.075, hash(id + 3.0));
        float2 q = turn(p - at, -a);
        float t = saturate(1.0 - abs(q.x) / reach);
        most = max(most, smoothstep(0.0055, 0.0015, abs(q.y)) * sqrt(t) * mix(0.5, 1.0, hash(id + 1.5)));
    }
    return most;
}

static float3 fitting(float3 p, float3 d, float3 n, int i, float3 mid, constant Scene &s) {
    float2 q = float2(length(p.xz), p.y);
    float3 r = reflect(d, n), glow = spill(p + mid, n, s);
    float fresnel = pow(1.0 - saturate(dot(n, -d)), 5.0);
    if (crimp(q) < 0.002) {  // brushed aluminum: its highlights smear into upright bands
        float a = atan2(n.x, max(n.z, 0.0) + 1e-3);
        float band = 0.16 + 0.62 * exp(-pow((a + 0.62) * 3.4, 2.0)) + 0.34 * exp(-pow((a - 0.25) * 4.2, 2.0)) + 0.40 * exp(-pow((a - 1.05) * 5.0, 2.0));
        band *= 1.0 + 0.05 * sin(p.y * 900.0);
        band *= 1.0 - 0.45 * marks(p.xy, s.kind[i]);
        float3 c = float3(1.12, 1.13, 1.15) * band * mix(1.0, 0.55, smoothstep(0.3, 0.9, abs(n.y)));
        return c * mix(0.45, 1.0, smoothstep(1.655, 1.69, p.y)) + 0.6 * glow;
    }
    // The cap and stopper: matte rubber with a soft sheen.
    float wrap = 0.5 + 0.5 * dot(n, normalize(float3(-0.5, 0.75, 0.55)));
    float3 c = float3(0.20, 0.215, 0.235) * (0.25 + 1.0 * wrap * wrap) + studio(r) * (0.018 + 0.12 * fresnel) + 0.25 * glow;
    if (q.y > 2.0) c += 0.05 * smoothstep(0.006, 0.0, abs(q.x - 0.20)) + 0.035 * step(q.x, 0.20);
    if (p.y > 1.84 && p.z > 0.0) c += 0.15 * marks(p.xy, s.kind[i]);
    return p.y < 1.8 ? c * 0.5 + glow_of(i, s) * s.lit[i] * 0.12 : c;
}

// Follows one ray through vial `i`. With `wet`, the light of the liquid is left out and described there instead.
// `clear` is how much of what is behind still shows. `o` and `d` are in the vial's own frame, `mid` is where it stands.
static float3 vial(float3 o, float3 d, int i, float3 mid, constant Scene &s, thread float &clear, thread Wet *wet) {
    enum Place { ROOM_AIR, GLASS, LIQUID, AIR };
    constexpr float EPS = 0.0008;
    const int kind = s.kind[i];
    float lit = bright_of(i, s);
    clear = 0;
    float3 color = 0, left = 1;
    int place = ROOM_AIR;
    float back = s.tilt[i];
    for (int hop = 0; hop < 11; hop++) {
        // March to the next surface.
        float t = 0;
        int hit = 0;  // 1 outer glass, 2 inner glass, 3 liquid surface, 4 metal or rubber
        for (int k = 0; k < 90; k++) {
            float3 p = o + d * t;
            float2 q = float2(length(p.xz), p.y);
            float e;
            if (place == ROOM_AIR) {
                float a = outside(q), b = solid(q);
                e = min(a, b);
                if (e < EPS) { hit = b < a ? 4 : 1; break; }
                if (p.z < -0.6 || t > 3.0) break;
            } else if (place == GLASS) {
                float a = -outside(q), b = within(q), c = solid(q);
                e = min(min(a, b), c);
                if (e < EPS) { hit = c < EPS ? 4 : a < b ? 1 : 2; break; }
            } else {
                float a = -within(q), b = abs(p.y - surface(p.xz, i, s)) * 0.55, c = plug(q);
                e = min(min(a, b), c);
                if (e < EPS) { hit = c < EPS ? 4 : b < a ? 3 : 2; break; }
            }
            t += max(e, 0.0006);
        }
        float3 from = o;
        o += d * t;
        if (place == LIQUID) {  // light the liquid soaks up, and the light it gives off
            float3 m = (from + o) * 0.5;
            float y = m.y / level_of(i, s);
            float lamp = 0.30 + 0.85 * exp(-y * 2.6) + 0.30 * exp(-abs(1.0 - y) * 7.0);
            // Darker in the middle, where you look through the most of it.
            float core = smoothstep(0.15, 0.62, t);
            float murk = 1.0 - exp(-t * THICK[kind]), weight = left.g * murk;
            float3 body = mix(glow_of(i, s), DEEPS[kind], core * (lit > 0 ? mix(0.9, 0.55, lit) : 0.9)) * lamp * weight;
            if (!wet) color += shine_of(i, body, weight, lamp, clouds(i, from, d, t, s), s) + bubbles(i, from, d, t, s);
            else {
                if (weight > wet->most) { wet->from = from; wet->way = d; wet->t = t; wet->lamp = lamp; wet->most = weight; }  // some rays cross it twice
                wet->body += body;
                wet->weight += weight;
            }
            left *= 1.0 - murk;
        }
        float3 p = o;
        if (hit == 0) {
            o.xy = turn(o.xy, back); d.xy = turn(d.xy, back);
            clear = left.g;
            return color + left * backdrop(o + mid, d, s);
        }
        if (hit == 4) return color + left * fitting(p, d, NORMAL(solid, p), i, mid, s);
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
        if (kind == MERCURY && to == LIQUID) return color + left * mirror(d, dot(n, d) > 0 ? -n : n, i, s);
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
            color += left * mix(glow_of(i, s), float3(0.8), 0.35) * (0.09 + 0.62 * ring) * mix(0.45, 1.0, lit);
            left *= 0.85;
        }
        if (place == ROOM_AIR) color += float3(0.42, 0.46, 0.50) * smoothstep(0.34, 0.06, face) * mix(1.0, 0.5, smoothstep(0.3, 0.0, p.y));
        left *= 1.0 - f;
        place = to;
        d = normalize(bent);
        o = p - n * 0.003;
        if (place == ROOM_AIR) {
            o.xy = turn(o.xy, back); d.xy = turn(d.xy, back);
            clear = left.g;
            // Glass in a dark room is drawn by its lamps, which it bends into view at the edges.
            return color + left * (backdrop(o + mid, d, s) + 0.42 * max(studio(d) - 0.16, 0.0));
        }
    }
    return color + left * (s.place == PLACE_NONE ? float3(0) : ROOM);
}

// Which vials a pass draws, a bit for each place, and where in the picture it starts.
struct Part { uint x, y; int places; };
static int place_at(float x, constant Scene &s) { return int(clamp(round(((x - s.width * 0.5) / s.pitch + s.shift) / s.spread + 1.5), 0.0, 3.0)); }

// Everything seen through one spot of the picture.
static float3 look(float2 at, constant Scene &s, thread float &clear, thread Wet *wet) {
    float3 d = normalize(float3(0, -s.down, -1));
    float3 aim = float3((at.x - s.width * 0.5) / s.pitch + s.shift, (s.floor - at.y) / s.pitch, 0);
    int i = place_at(at.x, s);
    float3 mid = float3(stand(i, s), s.lift[i], 0), o = aim - d * 0.62, c;
    // The vial rocks on its base, so turn the ray the other way instead.
    float3 own = o - mid, way = d;
    own.xy = turn(own.xy, -s.tilt[i]);
    way.xy = turn(way.xy, -s.tilt[i]);
    clear = 1;
    if (s.kind[i] >= 0 && abs(own.x) < 0.36 && own.y > -0.12 && own.y < 2.2) c = vial(own, way, i, mid, s, clear, wet);
    else c = backdrop(o, d, s);
    for (int j = 0; j < 4; j++) {  // bloom
        float2 a = max(abs(turn(aim.xy - float2(stand(j, s), s.lift[j]), -s.tilt[j]) - float2(0, level_of(j, s) * 0.5)) - float2(R, level_of(j, s) * 0.5), 0.0);
        float flare = s.kind[j] == LUMINOL ? 0.6 * s.flare[j] : 0.0;
        c += glow_of(j, s) * max(s.lit[j], flare) * 0.13 * exp(-length(a) * 6.5) * (s.place == PLACE_CASE ? 0.0 : 1.0);
    }
    return c;
}

// Fades the picture into the panel, and rounds its corners.
static float4 finish(float4 all, uint2 id, float2 size, constant Scene &s) {
    float3 c = all.rgb;
    float x = abs((float(id.x) + 0.5) / size.x - 0.5) * 2.0, y = (float(id.y) + 0.5) / size.y;
    if (s.place == PLACE_ROOM) c = mix(c, ROOM, max(smoothstep(0.86, 0.99, y), smoothstep(0.90, 1.0, x)));
    float grain = (fract(sin(dot(float2(id), float2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
    float4 out = s.place == PLACE_NONE ? all : float4(c + grain, 1);
    float2 at = (float2(id) + 0.5) / size * float2(s.width, s.height);
    float round = at.y < s.height * 0.5 ? s.top : s.bottom;
    float2 corner = max(abs(at - float2(s.width, s.height) * 0.5) - float2(s.width, s.height) * 0.5 + round, 0.0);
    if (round > 0) out *= saturate((round - length(corner)) * size.x / s.width + 0.5);
    return out;
}

// The whole picture, or the vials of it that move.
kernel void render(texture2d<float, access::write> to [[texture(0)]], constant Scene &s [[buffer(0)]],
                   constant Part &part [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    id += uint2(part.x, part.y);
    float2 size = float2(to.get_width(), to.get_height()), points = float2(s.width, s.height);
    if (!(part.places >> place_at((float(id.x) + 0.5) / size.x * s.width, s) & 1)) return;
    float4 sum = 0;
    const int N = s.samples;
    for (int k = 0; k < N * N; k++) {
        float clear;
        float3 c = min(look((float2(id) + (float2(k % N, k / N) + 0.5) / N) / size * points, s, clear, nullptr), 1.0);
        sum += float4(c, max(1.0 - clear, max(c.r, max(c.g, c.b))));
    }
    to.write(finish(sum / float(N * N), id, size, s), id);
}

// The vials at rest, without the light of their liquids, and what each pixel sees of those.
kernel void rest(texture2d<float, access::write> dry [[texture(0)]], texture2d<float, access::write> from [[texture(1)]],
                 texture2d<float, access::write> way [[texture(2)]], texture2d<float, access::write> body [[texture(3)]],
                 constant Scene &s [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 size = float2(dry.get_width(), dry.get_height()), points = float2(s.width, s.height);
    Wet all = {};
    float3 sum = 0;
    float part = 0, total = 0;
    const int N = s.samples;
    for (int k = 0; k < N * N; k++) {
        float clear;
        Wet wet = {};
        sum += min(look((float2(id) + (float2(k % N, k / N) + 0.5) / N) / size * points, s, clear, &wet), 1.0);
        if (wet.weight == 0) continue;
        part += 1;
        total += wet.weight;
        all.from += wet.from * wet.weight; all.way += wet.way * wet.weight; all.t += wet.t * wet.weight; all.lamp += wet.lamp * wet.weight;
        all.body += wet.body;
    }
    float n = N * N, one = 1.0 / max(total, 1e-6);
    dry.write(float4(sum / n, part / n), id);
    from.write(float4(all.from * one, all.t * one), id);
    way.write(float4(all.way * one, total / n), id);
    body.write(float4(all.body / n, all.lamp * one), id);
}

// A frame of the vials at rest: the picture above, with their liquids as they are now.
kernel void drift(texture2d<float, access::write> to [[texture(4)]], texture2d<float> dry [[texture(0)]], texture2d<float> from [[texture(1)]],
                  texture2d<float> way [[texture(2)]], texture2d<float> body [[texture(3)]],
                  constant Scene &s [[buffer(0)]], constant Part &part [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float2 size = float2(to.get_width(), to.get_height());
    int i = place_at((float(id.x) + 0.5) / size.x * s.width, s);
    if (!(part.places >> i & 1)) return;
    float4 c = dry.read(id);
    if (c.a > 0) {
        float4 f = from.read(id), w = way.read(id), b = body.read(id);
        float3 d = normalize(w.xyz), light = 0;
        c.rgb += shine_of(i, b.rgb, w.w, b.a, clouds(i, f.xyz, d, f.w, s), s);
        float off = 0.25 * s.width / (size.x * s.pitch);  // bubbles are small, so look at four spots
        if (BUBBLES[s.kind[i]] > 0) for (int k = 0; k < 4; k++) light += bubbles(i, f.xyz + float3(k & 1 ? off : -off, k & 2 ? off : -off, 0), d, f.w, s);
        c.rgb += light * 0.25 * c.a;
    }
    to.write(finish(float4(min(c.rgb, 1.0), 1), id, size, s), id);
}
)";

static id<MTLCommandQueue> g_queue;
static id<MTLComputePipelineState> g_render, g_rest, g_drift;

static bool ready(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        id<MTLDevice> gpu = MTLCreateSystemDefaultDevice();
        NSError *e = nil;
        id<MTLLibrary> code = [gpu newLibraryWithSource:SHADER options:nil error:&e];
        id<MTLComputePipelineState> (^make)(NSString *) = ^id<MTLComputePipelineState>(NSString *name) {
            NSError *bad = nil;
            id<MTLFunction> f = [code newFunctionWithName:name];
            return f ? [gpu newComputePipelineStateWithFunction:f error:&bad] : nil;
        };
        g_render = make(@"render");
        g_rest = make(@"rest");
        g_drift = make(@"drift");
        if (g_render && g_rest && g_drift) g_queue = [gpu newCommandQueue];
        else NSLog(@"Hemotype can't draw the vials: %@", e.localizedDescription);
    });
    return g_queue != nil;
}

// The vials of a picture at rest: what the glass shows, and where each pixel looks into the liquid.
@interface Rest : NSObject { @public Scene of; id<MTLTexture> parts[4]; }
@end
@implementation Rest
@end

typedef struct { uint32_t x, y; int32_t places; } Part;

static void run(id<MTLCommandBuffer> work, id<MTLComputePipelineState> how, Scene s, Part part, id<MTLTexture> to, Rest *rest, NSUInteger w, NSUInteger h) {
    id<MTLComputeCommandEncoder> pass = [work computeCommandEncoder];
    [pass setComputePipelineState:how];
    if (how == g_render) [pass setTexture:to atIndex:0];
    else for (int i = 0; i < 4; i++) [pass setTexture:rest->parts[i] atIndex:i];
    if (how == g_drift) [pass setTexture:to atIndex:4];
    [pass setBytes:&s length:sizeof s atIndex:0];
    [pass setBytes:&part length:sizeof part atIndex:1];
    [pass dispatchThreads:MTLSizeMake(w, h, 1) threadsPerThreadgroup:MTLSizeMake(8, 8, 1)];
    [pass endEncoding];
}

// Draws a picture. `rest` keeps what it can from one to the next; without it, everything is traced.
static id<MTLCommandBuffer> draw_into(id<MTLTexture> picture, Scene s, Rest *rest) {
    id<MTLCommandBuffer> work = [g_queue commandBuffer];
    NSUInteger w = picture.width, h = picture.height;
    Scene still = s;
    still.time = 0;
    int moving = 0;
    bool whole = !rest || s.place == PLACE_NONE;
    for (int i = 0; i < 4; i++) {
        // Under these, what moves is less than a fifth of a pixel.
        bool rests = fabsf(s.tilt[i]) < 0.0008f && fabsf(s.slope[i]) < 0.003f && s.ripple[i] < 0.0004f && s.lift[i] == 0;
        still.tilt[i] = still.slope[i] = still.ripple[i] = still.stir[i] = still.flare[i] = still.lift[i] = 0;
        still.lit[i] = roundf(s.lit[i]);
        if (fabsf(s.lit[i] - still.lit[i]) > 0.003f) whole = true;  // its light is changing, and falls on the others
        if (s.kind[i] < 0) continue;
        if (!rests) moving |= 1 << i;
        if (!rests && s.lit[i] > 0.003f) whole = true;
    }
    if (whole) {
        run(work, g_render, s, (Part){0, 0, 15}, picture, nil, w, h);
        return work;
    }
    if (rest->parts[0].width != w || rest->parts[0].height != h || memcmp(&rest->of, &still, sizeof still)) {
        if (rest->parts[0].width != w || rest->parts[0].height != h) {
            MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float width:w height:h mipmapped:NO];
            d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
            d.storageMode = MTLStorageModePrivate;
            for (int i = 0; i < 4; i++) rest->parts[i] = [g_queue.device newTextureWithDescriptor:d];
        }
        rest->of = still;
        run(work, g_rest, still, (Part){0, 0, 15}, nil, rest, w, h);
    }
    for (int i = 0; i < 4; i++) { s.lit[i] = still.lit[i]; }
    run(work, g_drift, s, (Part){0, 0, 15 & ~moving}, picture, rest, w, h);
    for (int i = 0; i < 4; i++) {
        if (!(moving >> i & 1)) continue;
        // Its column, which for the outer two reaches to the edge. The shader leaves out what belongs to a neighbor.
        double scale = w / s.width, wide = s.spread * s.pitch, left = s.width / 2 + (i - 2 - s.shift / s.spread) * wide;
        NSUInteger from = i == 0 ? 0 : (NSUInteger)MAX(0, floor(left * scale) - 1), to = i == 3 ? w : (NSUInteger)MIN(w, ceil((left + wide) * scale) + 1);
        run(work, g_render, s, (Part){(uint32_t)from, 0, 1 << i}, picture, nil, to - from, h);
    }
    return work;
}

// Counts the frames it still has under way.
@interface SceneLayer : CAMetalLayer
@property(strong) Rest *rest;
@property(atomic) int pending;
@end
@implementation SceneLayer
@end

CAMetalLayer *scene_layer(void) {
    SceneLayer *layer = [SceneLayer layer];
    if (!ready()) return layer;
    layer.rest = [Rest new];
    layer.device = g_queue.device;
    layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    layer.framebufferOnly = NO;  // a compute shader writes it
    layer.opaque = NO;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    layer.colorspace = space;
    CGColorSpaceRelease(space);
    return layer;
}

bool scene_draw(Scene s, CAMetalLayer *on) {
    if (!ready()) return false;
    SceneLayer *layer = (SceneLayer *)on;
    if (layer.pending > 1) return true;
    CGSize size = CGSizeMake(round(s.width * layer.contentsScale), round(s.height * layer.contentsScale));
    if (!CGSizeEqualToSize(layer.drawableSize, size)) layer.drawableSize = size;
    id<CAMetalDrawable> next = [layer nextDrawable];
    if (!next) return true;
    id<MTLCommandBuffer> work = draw_into(next.texture, s, layer.rest);
    @synchronized(layer) { layer.pending++; }
    [work addCompletedHandler:^(id<MTLCommandBuffer> done) { (void)done; @synchronized(layer) { layer.pending--; } }];
    [work presentDrawable:next];
    [work commit];
    return true;
}

void scene_forget(CAMetalLayer *layer) {
    if ([layer isKindOfClass:SceneLayer.class]) ((SceneLayer *)layer).rest = [Rest new];
}

CGImageRef scene_render(Scene s, CGFloat scale) {
    if (!ready()) return NULL;
    NSUInteger w = (NSUInteger)lround(s.width * scale), h = (NSUInteger)lround(s.height * scale);
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:w height:h mipmapped:NO];
    d.usage = MTLTextureUsageShaderWrite;
    d.storageMode = MTLStorageModeShared;
    id<MTLTexture> picture = [g_queue.device newTextureWithDescriptor:d];
    id<MTLCommandBuffer> work = draw_into(picture, s, nil);
    [work commit];
    [work waitUntilCompleted];
    if (work.status != MTLCommandBufferStatusCompleted) return NULL;
    NSMutableData *bytes = [NSMutableData dataWithLength:w * h * 4];
    [picture getBytes:bytes.mutableBytes bytesPerRow:w * 4 fromRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0];
    CGDataProviderRef from = CGDataProviderCreateWithCFData((__bridge CFDataRef)bytes);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef image = CGImageCreate(w, h, 8, 32, w * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrderDefault, from, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(from);
    return image;
}
