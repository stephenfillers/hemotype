// Shared by the native files. Blood makes every decision; these only show state and report input.
#pragma once
#import <AppKit/AppKit.h>
#include <stdbool.h>
#include <stdint.h>
#include "vials.h"

// Codes returned by hemotype_poll. `event_of` in screen.blood reads them.
enum { EV_NONE, EV_TOGGLE, EV_KEEP, EV_QUIT, EV_DISPLAYS, EV_PICK, EV_SHADES, EV_SET = 100 };

// What the panel shows, in the order of `Key` in settings.blood. EV_SET + one of these sets it, up to the
// trial's seconds left. V_SHELF is four places, and V_BLUE how much blue light each look cuts.
enum {
    V_ON, V_LOOK, V_GRAIN, V_MATTE, V_WARMTH, V_DRAIN, V_DIM, V_SHADES, V_SCHEDULED,
    V_DAY_AT, V_EVENING_AT, V_NIGHT_AT, V_DAY_LOOK, V_EVENING_LOOK, V_NIGHT_LOOK,
    V_DITHER, V_DOT, V_STRENGTH, V_SHELF, V_FILMED = V_SHELF + 4, V_SOUNDS, V_TRIAL, V_BLUE, V_COUNT = V_BLUE + VIAL_COUNT
};

// The sheet goes above everything other apps show, even tooltips and dragged icons, and the panel above
// the sheet, so the settings stay clear whatever the look.
enum { SHEET_LEVEL = 501, DRAWER_LEVEL, PANEL_LEVEL };

void hemotype_push(int32_t code, int32_t value);

void hemotype_rejoin(NSWindow *w);  // puts a window back on every workspace
void hemotype_film(bool shown);  // whether screenshots and recordings show the sheet
void hemotype_menu_open(void);
NSView *hemotype_panel_view(void);
NSView *hemotype_case_view(void);
