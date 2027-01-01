#pragma once
#import <AppKit/AppKit.h>

NSColor *rgb(int hex);

// The gothic panel's emblem: a stained-glass drop of blood, veined like a leaf, its veins the lead
// between the panes. Unlit, the glass is dark. `r` should be about 5 wide to 7 tall, in flipped
// coordinates.
void draw_logo(NSRect r, bool lit);

// The menu bar icon, one color and 18 by 20 points: a vial, full while the look is on.
void draw_bar_logo(bool lit);
