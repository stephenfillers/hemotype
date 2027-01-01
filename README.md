# Hemotype

An e-ink screen for your Mac, in the menu bar. Written in Blood. Prototype.

```sh
./build.sh           # makes bin/hemotype and bin/Hemotype.app
open bin/Hemotype.app
bin/hemotype help        # trying looks from the terminal
```

Settings are saved in `~/Library/Application Support/Hemotype/settings.json`. The app was called Pulp and
then Bloodleaf; until it has settings of its own, it starts from theirs.

## Undoing things

Everything Hemotype does ends with its process: quitting, crashing or restarting the Mac all bring the
normal screen back. It changes no system settings and never opens at login.

`bin/hemotype reset` stops a running copy, by force if it's stuck.

## How it works

| File | Does |
|---|---|
| `look.blood` | The colours of each look, the 16 shades and the grain |
| `dither.blood` | The dither patterns and the table that cuts tones into shades |
| `settings.blood` | What the panel can change, saving it, and the schedule |
| `session.blood` | The 30-second trial and what each event does |
| `app.blood` | Running, restoring and resetting |
| `screen.blood` | The `Screen` service and its macOS layer |
| `native/host.m` | The click-through sheet (gray and grain) and the shortcuts |
| `native/panel.m` | The menu bar icon and its panel, with the gothic style |
| `native/lab.m` | The laboratory style |
| `native/scene.m` | The laboratory's vials, ray traced with Metal |
| `native/logo.m` | The menu bar icon and the gothic emblem |
| `tools/make-icon.sh` | Draws the app icon from `native/scene.m` |
| `native/title.h` | The title's outlines, from Cinzel Decorative Bold (SIL Open Font License) |
| `hemotype_tests.blood` | Tests, run against a fake screen |

The order matters: the sheet turns the picture gray, then the display's colour tables tint it. The
Color Filters setting in macOS can't do the graying, because it runs last and would gray the tint.

Dithering works the same way round: the sheet mixes in a faint pattern of thresholds, and the colour
tables then round each pixel to one of a few shades.

The sheet uses undocumented macOS classes, so a macOS update could break it. With Drain
color at 0, Hemotype runs without them.

Built with Blood 0.0.30, which is pre-alpha: newer versions may need code changes.
