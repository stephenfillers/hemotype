// The panel's few quiet sounds, off unless asked for.
#pragma once

typedef enum { SOUND_CLICK, SOUND_LATCH, SOUND_THOCK, SOUND_CLINK, SOUND_ROCK, SOUND_COUNT } Sound;

// Each is made this many ways, so that it is never quite the same twice running.
enum { TAKES = 6 };

// Plays one. 1 is its usual loudness and 2 the most.
void sound_play(Sound s, double loud);
// One take of a sound as the bytes of a WAV file.
NSData *sound_wave(Sound s, int take);
