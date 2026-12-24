# Designing for the photobooth

How to change the booth's look: **theme folders** (no rebuild needed), the **built-in assets**
in this folder, and **frame designs**. Setup, the admin screen and event devices are in the
[main README](../README.md). Commands below are run from the repository root.

- [Themes](#themes)
  - [Where theme folders go](#where-theme-folders-go)
  - [What a theme folder holds](#what-a-theme-folder-holds)
  - [theme.json](#themejson)
  - [Pictures](#pictures)
  - [Sounds](#sounds)
  - [Font](#font)
  - [When a file is wrong](#when-a-file-is-wrong)
- [Built-in assets](#built-in-assets)
- [Frame designs](#frame-designs)

---

## Themes

A **theme** is one folder holding an event's look. **Every file is optional**; missing ones use
the built-in look. Themes are switched and reloaded in the [admin screen](../README.md#admin-screen).

### Where theme folders go

`photobooth_themes/` (created on first start):

| Platform | Folder |
|---|---|
| macOS | `~/Library/Containers/com.example.flutterPhotobooth/Data/Documents/photobooth_themes/` |
| Windows | `Documents\photobooth_themes\` |
| iPad | The app's Documents folder → `photobooth_themes/` (Files app → On My iPad) |

### What a theme folder holds

```
photobooth_themes/
  wedding-2027/
    theme.json          name, colours, labels, button colours, frame settings
    background.png      title screen
    background_4x3.png
    background_screens.png
    background_screens_4x3.png
    instructions.png    "how it works", above START
    font.ttf
    frames/             frame designs + their .json files
    buttons/            start, timer, counter, stepper, forward, back (+ icons)
    sounds/             timer, shutter, and tap sounds
```

### theme.json

```json
{
  "name": "Wedding",
  "startLabel": "BEGIN",
  "stepperLabel": "How many copies?",
  "colours": {"red": "#1E3A8A", "gold": "#C0C0C0", "background": "#EEF2FF"},
  "buttons": {
    "forward": {"fill": "#1E3A8A", "text": "#FFFFFF", "border": "#C0C0C0", "iconAnimation": "swing"},
    "back":    {"fill": "#EEF2FF", "text": "#1E3A8A", "border": "#C0C0C0"},
    "stepper": {"iconAnimation": "swing"}
  },
  "frames": {"hidden": ["snow"], "default": "pines"}
}
```

| Key | What it does | Default |
|---|---|---|
| `name` | The theme's name in the admin screen | the folder name |
| `startLabel` | The word on the START ribbon, 1–24 characters. With a `buttons/start.png` it's only what screen readers say | `START` |
| `stepperLabel` | Caption above the print-count − / +, up to 60 characters; `""` hides it | `Number of prints (1 print = 2 strips)` |
| `colours.red` | Buttons, badges, the START ribbon, the keyboard; hover and pressed shades derive from it | built-in red |
| `colours.gold` | Text, borders, outlines, selection rings | built-in gold |
| `colours.background` | Screen background and panels | built-in cream |
| `buttons.forward` / `.back` | `fill`, `text`, `border` colours per button type; any left out follow `colours` | — |
| `buttons.*.iconAnimation` | How the button's icon moves when tapped: `swing`, `spin`, `bounce`, `pulse` or `none` | `pulse`; `none` for `stepper` |
| `frames` | Written by the admin screen: `hidden` (frames switched off) and `default` (shown first), by file name without the extension | all on, path order |

- **Forward:** Next, Print Photo, Capture, Done, OK. **Back:** Back, Start Over. START and
  Select all have their own looks.
- Colours are `#RRGGBB`.
- A button with a moving icon acts after 0.4 s; Capture and − / + act at once.
- Labels can hold emoji and symbols (`"★ BEGIN ★"`).

### Pictures

**Pictures are trimmed** to the drawing, with no transparent border; the app only scales and
centres them. Backgrounds are the exception.

**Backgrounds** (PNG or JPG):

| File | Where | Notes |
|---|---|---|
| `background.png` | Title screen, fills it | 16:9, e.g. 3840×2160. Without it: plain `background` colour |
| `background_4x3.png` | Title screen on iPads | Optional; fills the screen, cropping what doesn't fit |
| `background_screens.png` | Camera, look, template, print and share screens | Shown whole, never cropped; see-through areas show the `background` colour. Without it: plain |
| `background_screens_4x3.png` | The same on iPads | Optional. 2880×2012 fills an 11-inch iPad (2388×1668); 4:3 leaves thin strips at the sides |
| `instructions.png` | "How it works", centred above START | Any size, about 2× its on-screen size (e.g. 1800 wide) |

The app uses whichever of the two is closest to the screen's shape. A missing or misnamed `_4x3`
file means the 16:9 one is shown, without a warning.

**Buttons** (`buttons/`, transparent PNG). A wrong *exact* size falls back to the built-in look:

| File | Size | Used for | Without it |
|---|---|---|---|
| `start.png` | any (shown within 800×240) | Replaces the START ribbon, word included; drawn as-is | the red ribbon |
| `timer.png` | exactly 474×720 | Countdown art, e.g. a tree, under the seconds | the seconds alone |
| `counter.png` | exactly 1089×839 | Photo counter and print-count box; text sits in the middle (inset 10 % at the sides, 27 % from the top, 24 % from the bottom) | plain badge / box |
| `stepper.png` | exactly 252×300 | − / + buttons; the symbol is centred 58 % down | plain red buttons |
| `forward.png` | exactly 480×160 | Background of the forward buttons, no words | `buttons.forward` colours |
| `back.png` | exactly 480×160 | Background of the back buttons, no words | `buttons.back` colours |
| `forward_icon.png` | any | Small picture beside the label of START and the forward buttons | none |
| `back_icon.png` | any | The same for the back buttons | none |

`forward.png` / `back.png` are scaled to the button's height, with the label on top in the
type's `text` colour. The left and right 100 px keep their shape; only the middle stretches.

### Sounds

In `sounds/`, as `.m4a`, `.wav` or `.mp3`:

| File | Plays on | Without it |
|---|---|---|
| `timer` | The countdown | built-in sound |
| `shutter` | Each photo | built-in sound |
| `start` | START | silent |
| `forward` | Next, Print Photo, Capture, Done, OK | silent |
| `back` | Back, Start Over | silent |
| `stepper` | − / + print count | silent |
| `select` | Picking or unpicking a photo, template or look; Select all | silent |

### Font

`font.ttf` (or `.otf`) replaces DynaPuff on the guest screens, drawn bold. Sizes are set for
DynaPuff. The admin screen uses the system font; the PIN pad, DynaPuff.

### Frames in a theme

`frames/` holds frame designs, each **with its `.json`** (see [Frame designs](#frame-designs)).
A frame without one is skipped; with no usable frame, the built-in frames are used.

### When a file is wrong

A bad file (unreadable, wrong size, broken JSON) falls back to the built-in version, with a
warning in the admin screen and the log (`Theme warning:`).

---

## Built-in assets

Used when no theme replaces them. A replaced file needs a full app restart.

| Folder | Holds | Notes |
|---|---|---|
| `templates/` | The 7 `OCC-Christmas-Strips-0N-*.jpg` frames (4 photos each), each with its `.json` and a print version (`.print.jpg` + `.print.json`) | **Frames and their `.json` files only**; anything else stops frame loading |
| `swatches/` | Frame-picker circles for the old frames: `swatch_{horizontal,vertical}_0N.png`, 120×120 | Frames without one show the frame's colour |
| `ui/` | `instructions.png` (1800 wide); old background pictures and `start_button.png`, unused | Built-in screens are plain cream |
| `ui/buttons/` | Empty | Built-in buttons: the drawn START ribbon, the rest plain |
| `sounds/` | `timer.m4a`, `shutter.m4a` | No built-in tap sounds |
| `fonts/` | DynaPuff | Drawn bold (weight 700) |

The original frames (`photo_frame_{horizontal,vertical}_0N.png`) are in
`~/Downloads/designs/old_templates/` and work without a `.json`.

---

## Frame designs

### 1. Export the frame

- **1200×1800 (portrait) or 1800×1200 (landscape) pixels**: a 4×6 in sheet at 300 DPI, PNG or
  JPG.
- Photo windows: **plain white** or **transparent** (PNG). Other colours need a hand-written
  `.json`.
- The sheet is cut into 2 strips; the halves may differ.

### 2. Make its `.json`

Use the slot finder (or the admin screen's **Find photo windows**):

```bash
cd tool/find_slots
dart run find_slots ~/path/to/my_frame.jpg > ~/path/to/my_frame.json
```

Result:

```json
{
  "photos": 4,
  "slots": [[45, 86, 509, 341], [45, 459, 509, 341], …]
}
```

| Key | Meaning |
|---|---|
| `photos` | How many photos the guest picks for this frame (the windows in the first column) |
| `slots` | Each window as `[x, y, width, height]` in frame pixels, in print order: left column top to bottom, then the right. Window *i* gets photo *i* mod `photos`, so 8 windows print 4 photos twice, once per strip |
| `preview` | Optional `"half"`: preview only the left strip. Default: the whole sheet |

A white edge around the photos: grow each slot a few pixels.

### 3. Install it

Image and `.json` with the same name (`snow.jpg` + `snow.json`), in a theme's `frames/` (then
**Reload**) or `assets/templates/` (then restart). In `assets/templates/`, a 1200×1800 frame
without a `.json` loads as the old strip layout.

### 4. Check it

Composes real photos into every frame and print version:

```bash
tool/flutter.sh test tool/compose_frames_test.dart \
  --dart-define=FRAMES=assets/templates \
  --dart-define=PHOTOS=/path/to/a/session_folder \
  --dart-define=OUT=build/compose_frames
```

| Setting | Default |
|---|---|
| `FRAMES` | `assets/templates` (point it at a theme's `frames/` to check a theme) |
| `PHOTOS` | The Mac app's newest session |
| `OUT` | `build/compose_frames`: `Name.png` = screen sheet, `Name.print.png` = printed sheet |
| `LOOK` | none; e.g. `film` |

About 30 s for 7 frames.

### Print versions (optional)

`snow.png` → **`snow.print.png`**: the same frame with print margins, same size.

- **Its own `.json`** (`snow.print.json`), with the same photo count and windows in the same
  order.
- Guests see `snow`; the printer gets `snow.print`. The saved sheet and QR download are `snow`.
- Never offered as a frame. A missing or mismatched `.json` leaves the frame out, with a
  warning.

### How frames appear to guests

- Frames are offered for their `photos` count. When every frame takes the same number (e.g. 4),
  the hint reads "① Select to rearrange the order of the 4 photos"; tap order = print order;
  **Select all** picks them in the order taken.
- New frames show as colour circles (the colour at pixel 10,10).
