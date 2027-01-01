#pragma once
#import <AppKit/AppKit.h>

// Shapes shared by the logo and the panel, all in flipped coordinates.
NSColor *rgb(int hex);
NSBezierPath *lancet(NSRect r);

// The logo: a stained-glass window around a drop of blood. Unlit glass is the same window
// at night, with nothing behind it. `r` should be about 5 wide to 7 tall.
void draw_logo(NSRect r, bool lit);

// The same window as a one-color 18 by 20 point menu bar icon.
void draw_bar_logo(bool lit);
