// The laboratory's specimen vials, rendered on the GPU as a small 3D scene.
#pragma once
#import <AppKit/AppKit.h>
#import <QuartzCore/CAMetalLayer.h>

// Behind the vials: the dark room, the foam lining of the case, or nothing, for one in the hand.
enum { PLACE_ROOM, PLACE_CASE, PLACE_NONE };

typedef struct {
    float width, height;  // the picture, in points
    float floor;          // how far down the vials stand
    float pitch;          // the distance between vials; everything scales with it
    int kind[4];          // which vial stands in each place (see vials.h), or -1 for none
    int place;            // PLACE_*
    float lit[4];         // how brightly each vial glows, 0 to 1, and lights what is around it
    float wake[4];        // how brightly its liquid shows without that, as if lit from behind, 0 to 1
    float tilt[4];        // how far each vial leans, in radians
    float slope[4];       // how steeply its liquid stands against the vial
    float ripple[4];      // how high the waves on it are
    float stir[4];        // how far its mixing has come; shaking hurries it
    float flare[4];       // how hard it is being shaken, 0 to 1
    float lift[4];        // how far above its place it is
    int samples;          // rays per pixel, across and down
    float time;           // seconds, for the bubbles and waves
    float spread, shift;  // 1 and 0; the app icon spreads the vials out and looks at one
    float down;           // how much the view looks down on them; 0 is straight on
    float top, bottom;    // the radius of the picture's upper and lower corners, in points
} Scene;

// A layer for scene_draw.
CAMetalLayer *scene_layer(void);
// Draws into the layer without waiting for it. Vials at rest cost little: their glass is traced once and kept, and
// only their liquid is redone. False when the Mac can't; a frame that comes before the
// last ones are done is skipped.
bool scene_draw(Scene s, CAMetalLayer *layer);
// Frees what the layer keeps between frames, for when no more are coming soon. The next one is traced anew.
void scene_forget(CAMetalLayer *layer);
// The same picture as an image, for the app icon and tests. Returns NULL when the Mac can't render it.
// The caller releases the image.
CGImageRef scene_render(Scene s, CGFloat scale) CF_RETURNS_RETAINED;
