// The look of the panel: rendered specimen vials (scene.m) over plain dark cards.
// Drawing only; the controls in panel.m do the rest. Every function draws in flipped coordinates.
#pragma once
#import <AppKit/AppKit.h>
#include <stdbool.h>

NSFont *lab_font(CGFloat size, NSFontWeight weight);
NSColor *lab_ink(CGFloat alpha);

void lab_text(NSString *s, NSFont *font, NSColor *color, NSRect r, NSTextAlignment align);
// A vial's name. `lit` from 0 to 1 is how strongly it shows when it isn't picked.
void lab_name(NSRect r, NSString *name, CGFloat size, bool picked, CGFloat lit);
// A strip of black label-maker tape with the name punched into it, stuck on the foam at a slant of `turn` degrees
// around the middle of `r`. The strip is as long as its name. `gone` if the vial is out.
void lab_tape(NSRect r, NSString *name, CGFloat turn, bool bright, bool gone);
// A vial without the 3D scene, for a Mac that can't render it.
void lab_plain_vial(NSRect r, NSColor *color, bool lit);
// A slider from `x` to `end` with its knob at `at`.
void lab_track(CGFloat x, CGFloat end, CGFloat at, CGFloat y, NSColor *color, bool live);
void lab_switch(NSRect r, bool on, NSColor *color);
void lab_field(NSRect r, NSString *value, bool live);
void lab_button(NSRect r, NSString *label, bool strong, CGFloat down, bool near);
NSBezierPath *lab_card(NSSize size, CGFloat top);
void lab_case(NSBezierPath *card);
// The button that opens the case: dark glass with a small light. `lamp` is the light's color, if it is on.
// `down` is how far it is pressed, from 0 to 1, and `way` is the side its arrow points to.
void lab_key(NSRect r, NSString *label, NSColor *lamp, CGFloat down, bool near, int way);
// A bar from empty to `part` full.
void lab_meter(NSRect r, CGFloat part, NSColor *color);
// The case is a steel drawer. A bar of it, lit from above, or from the left if `upright`.
void lab_steel(NSRect r, CGFloat radius, CGFloat bright, bool upright);
// A hole or groove pressed into metal.
void lab_recess(NSRect r, CGFloat radius);
// The drawer's body, with the plate for the label at `plate`.
void lab_drawer(NSRect r, NSRect plate);
// The wall of a well cut into the drawer, over what lies in it.
void lab_well(NSRect r, CGFloat radius);
// The panel is a thick slab: its beveled edge, drawn over everything in it.
void lab_bevel(NSRect r, CGFloat radius);
// The base that the drawer runs on and the panel is fixed over.
void lab_base(NSRect r, CGFloat radius);
// A slit cut across the side of something: dark, with light on its lower lip.
void lab_slit(NSRect r);
// A card behind a group of settings.
void lab_group(CGFloat width, CGFloat top, CGFloat bottom);
