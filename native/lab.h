// The laboratory style of the panel: rendered specimen vials (scene.m) over plain dark cards.
// Drawing only; the controls in panel.m do the rest. Every function draws in flipped coordinates.
#pragma once
#import <AppKit/AppKit.h>
#include <stdbool.h>

// Whether the panel is drawn in this style, or the gothic one.
bool lab_style(void);
void lab_use(bool lab);

NSFont *lab_font(CGFloat size, NSFontWeight weight);
NSColor *lab_ink(CGFloat alpha);
// How much color the screen is losing, from 0 to 1. Accents grow paler to match, since without
// color only the brightness tells them apart.
void lab_drained(CGFloat amount);
// The accent that goes with a look.
NSColor *lab_fluid(int look);

void lab_text(NSString *s, NSFont *font, NSColor *color, NSRect r, NSTextAlignment align);
void lab_name(NSRect r, NSString *name, bool picked, bool near);
// A vial without the 3D scene, for a Mac that can't render it.
void lab_plain_vial(NSRect r, int look, bool lit);
// A slider from `x` to `end` with its knob at `at`.
void lab_track(CGFloat x, CGFloat end, CGFloat at, CGFloat y, NSColor *color, bool live);
void lab_switch(NSRect r, bool on, NSColor *color);
void lab_field(NSRect r, NSString *value, bool live);
void lab_button(NSRect r, NSString *label, bool strong);
NSBezierPath *lab_card(NSSize size, CGFloat top);
void lab_case(NSBezierPath *card);
// The hairline around the panel, drawn last.
void lab_rim(NSBezierPath *card);
// A card behind a group of settings.
void lab_group(CGFloat width, CGFloat top, CGFloat bottom);
