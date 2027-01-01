// Every vial in the case, in the order of `Mode` in look.blood. scene.m holds what their liquids look
// like, in the same order.
#pragma once
#import <Foundation/Foundation.h>

enum { VIAL_COUNT = 12 };

typedef struct {
    __unsafe_unretained NSString *name, *lore;
    int accent;                  // the color of the panel's controls while this look is on
    double swing, rest, ripple;  // how fast the liquid swings back, how soon it rests, how easily it ripples
} Vial;

static const Vial VIALS[VIAL_COUNT] = {
    {@"Saline", @"Salt water, as gentle as tears. The nearest thing here to plain paper.", 0xE2D2AA, 190, 1.0, 0.021},
    {@"Plasma", @"What is left of blood without its cells. Warm as lamplight.", 0xFFAE2B, 150, 1.5, 0.016},
    {@"Iodine", @"An old antiseptic that never quite finishes mixing. For evenings.", 0xFF6A2C, 135, 1.8, 0.014},
    {@"Venous", @"Blood on its way back to the heart, dark and slow. For the dead of night.", 0xF02A42, 80, 3.4, 0.006},
    {@"Arterial", @"Blood fresh from the lungs, full of oxygen and in a hurry.", 0xFF4534, 210, 1.1, 0.020},
    {@"Eosin", @"A dye that turns cells pink so they can be seen under a microscope.", 0xFF7FA0, 160, 1.5, 0.016},
    {@"Ichor", @"The golden blood of the Greek gods. Deadly to mortals, they say.", 0xFFD23C, 110, 2.2, 0.011},
    {@"Biliverdin", @"The pigment that gives a few lizards in New Guinea lime-green blood.", 0x67D65A, 75, 3.2, 0.006},
    {@"Hemocyanin", @"Blood that carries oxygen with copper, not iron. Octopuses run on it.", 0x4B8DFF, 125, 1.9, 0.013},
    {@"Luminol", @"Sprayed where blood has been, it glows. Shake it.", 0x7FE4FF, 200, 1.1, 0.021},
    {@"Hemerythrin", @"The violet blood of peanut worms, which live in the sea floor.", 0xB27CFF, 135, 1.8, 0.014},
    {@"Mercury", @"Liquid metal, thirteen times as heavy as water. Look, don't touch.", 0xC9D3DA, 60, 1.3, 0.004},
};
