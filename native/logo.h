#pragma once
#import <AppKit/AppKit.h>

NSColor *rgb(int hex);

// The logo: a stained-glass leaf in the shape of a drop of blood, its veins the lead between the
// panes. Unlit, the glass is dark. `r` should be about 5 wide to 7 tall, in flipped coordinates.
void draw_logo(NSRect r, bool lit);

// The same leaf as a one-color 18 by 20 point menu bar icon.
void draw_bar_logo(bool lit);
