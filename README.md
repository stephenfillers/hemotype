# Bloodleaf

An e-ink screen for your Mac, in the menu bar. Written in Blood. Prototype.

```sh
./build.sh           # makes bin/bloodleaf and bin/Bloodleaf.app
open bin/Bloodleaf.app
bin/bloodleaf help        # trying looks from the terminal
```

Settings are saved in `~/Library/Application Support/Bloodleaf/settings.json`.

## Undoing things

Everything Bloodleaf does ends with its process: quitting, crashing or restarting the Mac all bring the
normal screen back. It changes no system settings and never opens at login.

`bin/bloodleaf reset` stops a running copy, by force if it's stuck.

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
| `native/panel.m` | The menu bar icon and its panel |
| `native/logo.m` | The logo; `tools/make-icon.sh` turns it into the app icon |
| `native/title.h` | The title's outlines, from Cinzel Decorative Bold (SIL Open Font License) |
| `bloodleaf_tests.blood` | Tests, run against a fake screen |

The order matters: the sheet turns the picture gray, then the display's colour tables tint it. The
Color Filters setting in macOS can't do the graying, because it runs last and would gray the tint.

Dithering works the same way round: the sheet mixes in a faint pattern of thresholds, and the colour
tables then round each pixel to one of a few shades.

The sheet uses undocumented macOS classes, so a macOS update could break it. With Drain
color at 0, Bloodleaf runs without them.

Built with Blood 0.0.30, which is pre-alpha: newer versions may need code changes.
