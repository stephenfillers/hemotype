# Hemotype

![A vial of blood, half of it glass in the dark and half of it ink on paper, beside the name Hemotype](assets/readme/vial.png)

An e-ink screen for your Mac, in the menu bar. Written in [Blood](https://github.com/anomalyco/blood).

![A desktop turned to gray paper by Hemotype, with its panel of four vials and sliders open on the right](assets/readme/hemotype.jpg)

Pick a vial, and the whole screen turns to paper: drained of color, tinted, and printed in a few shades with a
fine pattern of dots. Everything is undone the moment you turn it off.

![The same screen twice: in full color on the left, and as e-ink on the right](assets/readme/before-after.jpg)

## Install

Needs a Mac with Apple silicon and macOS 15 or later.

```sh
brew install --cask stephenfillers/tap/hemotype
```

Without Homebrew, download the zip from the
[latest release](https://github.com/stephenfillers/hemotype/releases/latest), unzip it and drag Hemotype to
Applications. To update, do the same with the newer one.

It uses parts of macOS that Apple doesn't document, so a macOS update could break it. If the screen ever gets
stuck, `hemotype reset` puts it back to normal. Without Homebrew, that's
`/Applications/Hemotype.app/Contents/MacOS/hemotype reset`.

To remove it, with its settings: `brew uninstall --zap --cask hemotype`. Without Homebrew, quit it, then delete
the app and `~/Library/Application Support/Hemotype`.

## First launch

macOS blocks Hemotype the first time, because it isn't signed with a paid Apple developer certificate. To allow it:

1. Open Hemotype from Applications. macOS says it can't check the app. Choose **Done**, not **Move to Trash**.
2. Open **System Settings > Privacy & Security** and scroll down to **Security**.
3. Next to the message about Hemotype, choose **Open Anyway**, and confirm with your password or Touch ID.

macOS may ask again after an update.

Hemotype has no window or Dock icon: look for the vial in the menu bar, and click it. The first time you turn it
on, choose **Keep this look** within 30 seconds, or the screen goes back to normal by itself. That's in case you
can't read it. It only asks once.

## Build it yourself

With Blood 0.0.30 and Apple's Command Line Tools:

```sh
./build.sh           # makes bin/hemotype and bin/Hemotype.app
open bin/Hemotype.app
bin/hemotype help    # trying looks from the terminal
```

`tools/release.sh` runs the tests and makes the zip and the Homebrew recipe in `dist`. It publishes nothing.

Settings are saved in `~/Library/Application Support/Hemotype/settings.json`. The app was called Pulp and
then Bloodleaf; until it has settings of its own, it starts from theirs.

## Vials

Every look is a vial. Four stand on the shelf, where the panel and the number shortcuts reach them, and
the rest wait in the case, a drawer in the panel: press the red button on its side to pop it out, and slide
it back to close it. Click a vial to try it, and drag it to move it.

![Six looks: Plasma is amber, Iodine orange, Venous red, Hemocyanin blue, Biliverdin green and Eosin pink](assets/readme/looks.png)

<img src="assets/readme/case.png" width="600" alt="The panel with the case slid out of its side, holding the other vials in foam">

To add one, put it at the end of `Mode` and its tint in `look.blood`, of `VIALS` in `native/vials.h`, of
the liquids in `native/scene.m`, and in `SLOTS` in `native/panel.m`.

## Shortcuts

Right-click the icon in the menu bar, or the panel, for a menu with the shortcuts and **Quit**. They all
start with ⌃⌥⌘: `P` turns it on or off, `1` to `4` pick a vial from the shelf, `S` limits the shades
of gray or stops limiting them, `Return` keeps a look that is on trial, and `.` quits.

## Screenshots and recordings

Screenshots, recordings and shared screens keep the normal colors, so nobody else sees what Hemotype does to
your screen. To have them show it, choose **Show in Screenshots and Recordings** from the right-click menu.

## Undoing things

Everything Hemotype does ends with its process: quitting, crashing or restarting the Mac all bring the
normal screen back. It changes no system settings, and opens at login only if you choose **Open at Login** from
the right-click menu. Turn that off before deleting Hemotype.

`bin/hemotype reset` stops a running copy, by force if it's stuck.

## How it works

| File | Does |
|---|---|
| `look.blood` | The colours of each look, the shades and the grain |
| `dither.blood` | The dither patterns and the curve that cuts tones into shades |
| `settings.blood` | What the panel can change, saving it, and the schedule |
| `session.blood` | The 30-second trial and what each event does |
| `app.blood` | Running, restoring and resetting |
| `screen.blood` | The `Screen` service and its macOS layer |
| `native/host.m` | The click-through sheet, which does everything to the screen, and the shortcuts |
| `native/panel.m` | The menu bar icon and its panel |
| `native/lab.m` | Drawing the panel's controls |
| `native/keys.m` | Its main buttons, solid keys and a switch rendered with Metal |
| `native/vials.h` | The name, story and motion of every vial |
| `native/scene.m` | The panel's vials, ray traced with Metal |
| `native/logo.m` | Drawing the menu bar icon |
| `tools/make-icon.sh` | Draws the app icon from two renders of a vial, one of them in ink |
| `tools/release.sh` | Makes a release, with `tools/hemotype.rb.in` as the recipe |
| `hemotype_tests.blood` | Tests, run against a fake screen |

Everything happens in the sheet, in this order: it drains the color, adds the speckle, mixes in a faint
pattern of thresholds for the dithering, rounds each pixel to one of a few shades, and tints the result.
The panel sits above the sheet, so it always shows its own colors. So does the pointer.

Limited shades with some color left take three passes, one for each channel; everything else takes one.

The sheet uses undocumented macOS classes, so a macOS update could break it. If they're missing, Hemotype
stops and the screen stays normal.

Built with Blood 0.0.30, which is pre-alpha: newer versions may need code changes.

## License

[MIT](LICENSE)
