// Each sound is worked out from scratch: knocks of noise, and the tones that ring in whatever was struck. What it
// is made of is in the tones. Metal has many, which aren't multiples of each other and last; plastic has few and short.
#import <AppKit/AppKit.h>
#include <math.h>
#import "sound.h"

enum { RATE = 44100, RINGS = 12, KNOCKS = 4 };

typedef struct { double at, pitch, loud, fade; } Ring;  // when it starts, in Hz, and how fast it dies, per second
typedef struct { double at, loud, fade, dull; } Knock;  // `dull` is how much of the noise's treble is lost, from 0 to 1
typedef struct { double length; Ring rings[RINGS]; Knock knocks[KNOCKS]; } Recipe;

static const Recipe RECIPES[SOUND_COUNT] = {
    // A heavy rocker tipping over: it lets go, then lands on its contact. Low tones are stopped at once, here and
    // below: left to ring they make a drum of it.
    [SOUND_CLICK] = {0.12, {{0, 1480, 0.20, 150}, {0, 2650, 0.12, 180},
                            {0.022, 310, 0.34, 190}, {0.022, 890, 0.34, 150}, {0.022, 1470, 0.32, 130}, {0.022, 2290, 0.26, 130}, {0.022, 3610, 0.15, 150}},
                     {{0, 0.50, 700, 0.35}, {0.022, 0.95, 480, 0.4}}},
    // A deck's eject key: it bottoms out in its housing, and the catch snaps off its steel plate and settles.
    [SOUND_LATCH] = {0.16, {{0, 210, 0.26, 230}, {0, 940, 0.18, 200}, {0, 1730, 0.12, 220},
                            {0.030, 275, 0.32, 210}, {0.030, 1120, 0.26, 130}, {0.030, 1690, 0.26, 120}, {0.030, 2480, 0.24, 110}, {0.030, 3350, 0.18, 120}, {0.030, 4720, 0.12, 140},
                            {0.047, 1390, 0.14, 160}, {0.047, 2930, 0.12, 170}},
                     {{0, 0.90, 380, 0.7}, {0.030, 1.10, 520, 0.3}, {0.030, 0.90, 200, 0.85}, {0.047, 0.45, 800, 0.35}}},
    // The drawer shutting, like a heavy keyboard's key landing: a dull, dense thud with a short push of weight under it.
    // Many close tones, none of them strong, leave no note to hear; a few clear ones sound like a plastic toy.
    [SOUND_THOCK] = {0.20, {{0.006, 98, 0.55, 48}, {0.006, 151, 0.38, 70}, {0.006, 233, 0.26, 95}, {0.006, 318, 0.20, 115}, {0.006, 407, 0.16, 130}, {0.006, 563, 0.12, 150},
                            {0.006, 742, 0.08, 170}, {0.006, 1085, 0.05, 200}},
                     {{0, 0.12, 900, 0.6}, {0.006, 3.2, 150, 0.9}, {0.006, 0.9, 480, 0.7}, {0.034, 0.7, 320, 0.85}}},
    // Glass set down.
    [SOUND_CLINK] = {0.42, {{0, 2780, 0.26, 17}, {0, 4430, 0.17, 24}, {0, 6910, 0.09, 36}, {0, 2815, 0.12, 15}, {0, 410, 0.16, 70}},
                     {{0, 0.16, 900, 0.3}}},
    // A vial's base coming back down on the shelf.
    [SOUND_ROCK] = {0.14, {{0, 2240, 0.20, 75}, {0, 3560, 0.13, 80}, {0, 5650, 0.05, 110}, {0, 330, 0.18, 120}}, {{0, 0.18, 900, 0.5}}},
};


static double noise(uint32_t *seed) {
    *seed = *seed * 1664525 + 1013904223;
    return *seed / 2147483648.0 - 1;
}

// The recipe as it comes out this time: hit a little harder or softer, and not in quite the same spot, which
// changes how loud each tone is more than how high.
static Recipe vary(Recipe r, uint32_t seed) {
    for (int i = 0; i < 8; i++) noise(&seed);
    double pitch = 1 + 0.025 * noise(&seed), late = 1 + 0.15 * noise(&seed);
    for (int k = 0; k < RINGS; k++) {
        r.rings[k].at *= late;
        r.rings[k].pitch *= pitch * (1 + 0.006 * noise(&seed));
        r.rings[k].loud *= 1 + 0.35 * noise(&seed);
        r.rings[k].fade *= 1 + 0.15 * noise(&seed);
    }
    for (int k = 0; k < KNOCKS; k++) {
        r.knocks[k].at *= late;
        r.knocks[k].loud *= 1 + 0.25 * noise(&seed);
    }
    return r;
}

static double struck(const Recipe *r, double t, double *held, uint32_t *seed) {
    double v = 0;
    for (int k = 0; k < RINGS; k++) {
        Ring g = r->rings[k];
        if (g.loud > 0 && t >= g.at) v += g.loud * sin(2 * M_PI * g.pitch * (t - g.at)) * exp(-g.fade * (t - g.at));
    }
    for (int k = 0; k < KNOCKS; k++) {
        Knock g = r->knocks[k];
        held[k] = g.dull * held[k] + (1 - g.dull) * noise(seed);
        if (g.loud > 0 && t >= g.at) v += g.loud * held[k] * exp(-g.fade * (t - g.at));
    }
    return tanh(v * MIN(1, (r->length - t) / 0.01));  // never cut off
}

NSData *sound_wave(Sound s, int take) {
    uint32_t seed = 1854 + 7919 * (uint32_t)take;
    const Recipe r = vary(RECIPES[s], seed);
    uint32_t n = (uint32_t)(r.length * RATE), bytes = n * 2;
    struct { char riff[4]; uint32_t size; char wave[8]; uint32_t part; uint16_t kind, sides; uint32_t rate, flow; uint16_t block, bits; char data[4]; uint32_t bytes; }
        head = {"RIFF", 36 + bytes, "WAVEfmt ", 16, 1, 1, RATE, RATE * 2, 2, 16, "data", bytes};
    NSMutableData *out = [NSMutableData dataWithBytes:&head length:sizeof head];
    double *all = calloc(n, sizeof *all), held[KNOCKS] = {0};
    if (!all) return nil;
    for (uint32_t i = 0; i < n; i++) all[i] = struck(&r, (double)i / RATE, held, &seed);
    for (uint32_t i = 0; i < n; i++) {
        int16_t level = (int16_t)lround(32767 * 0.9 * all[i]);
        [out appendBytes:&level length:2];
    }
    free(all);
    return out;
}

static const double LOUDEST = 0.35;

void sound_play(Sound s, double loud) {
    static NSSound *made[SOUND_COUNT][TAKES];
    static int last[SOUND_COUNT];
    int i = last[s] = (last[s] + 1 + (int)arc4random_uniform(TAKES - 1)) % TAKES;  // any but the last one
    if (!made[s][i]) made[s][i] = [[NSSound alloc] initWithData:sound_wave(s, i)];
    NSSound *it = made[s][i];
    [it stop];
    it.volume = (float)(LOUDEST * MAX(0, MIN(2, loud)));
    [it play];
}
