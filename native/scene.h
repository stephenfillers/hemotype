// The laboratory's specimen vials, rendered on the GPU as a small 3D scene.
#pragma once
#import <AppKit/AppKit.h>

typedef struct {
    float width, height;  // the picture, in points
    float floor;          // how far down the vials stand
    float pitch;          // the distance between vials; everything scales with it
    float lit[4];         // how brightly each vial glows, 0 to 1
    float tilt[4];        // how far each vial leans, in radians
    float slope[4];       // how steeply its liquid stands against the vial
    float ripple[4];      // how high the waves on it are
    float drained;        // how much color the screen is losing, 0 to 1
    int samples;          // rays per pixel, across and down
    float time;           // seconds, for the slow sway and the bubbles
} Scene;

// Returns NULL when the Mac can't render it. The caller releases the image.
CGImageRef scene_render(Scene s, CGFloat scale) CF_RETURNS_RETAINED;
