// The panel's main buttons: solid keys and a rocker switch, rendered on the GPU like the vials.
#pragma once
#import <AppKit/AppKit.h>

typedef struct {
    bool rocker;     // the switch, otherwise a key
    bool pale;       // an ivory key, otherwise a black one
    NSString *label; // what is cut into the key
    NSColor *lamp;   // the light in it, if it is on
    CGFloat move;    // how far the key is pressed, or the rocker tipped to I, from 0 to 1
    bool near;       // the pointer is over it
} Key;

// Draws it in the middle of `r`, which must leave room for its shadow. False when the Mac can't.
bool key_draw(Key k, NSRect r);
// Gets ready to draw them, in the background, so that the first time is quick too.
void key_prepare(void);
