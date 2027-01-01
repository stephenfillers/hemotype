# Pulp

An e-ink screen for your Mac, in the menu bar. Written in Blood. Prototype.

```sh
./build.sh           # makes bin/pulp and bin/Pulp.app
open bin/Pulp.app
bin/pulp help        # trying looks from the terminal
```

Settings are saved in `~/Library/Application Support/Pulp/settings.json`.

## Undoing things

Everything Pulp does ends with its process: quitting, crashing or restarting the Mac all bring the
normal screen back. It changes no system settings and never opens at login.

`bin/pulp reset` stops a running copy, by force if it's stuck.

## How it works

| File | Does |
|---|---|
| `look.blood` | The colours of each look, the 16 shades and the grain |
| `settings.blood` | What the panel can change, saving it, and the schedule |
| `session.blood` | The 30-second trial and what each event does |
| `app.blood` | Running, restoring and resetting |
| `screen.blood` | The `Screen` service and its macOS layer |
| `native/host.m` | The click-through sheet (gray and grain) and the shortcuts |
| `native/panel.m` | The menu bar drop and its panel |
| `pulp_tests.blood` | Tests, run against a fake screen |

The order matters: the sheet turns the picture gray, then the display's colour tables tint it. The
Color Filters setting in macOS can't do the graying, because it runs last and would gray the tint.

The sheet uses undocumented macOS classes, so a macOS update could break it. With Drain
color at 0, Pulp runs without them.

Built with Blood 0.0.30, which is pre-alpha: newer versions may need code changes.
