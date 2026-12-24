# CLAUDE.md

This file guides Claude Code when working in this repository.

## Project purpose

`flutter_photobooth` is a **Flutter port of an existing Python/PySide6 photobooth app** at
`~/PROJECTS/py-photobooth`. All steps (0–27) are built; the
Windows build is untested. Each step had user approval (see **Port progress & design
decisions** below). The Python app is the
**reference implementation**. When behavior is unclear, read the Python source; don't guess.

Theme: a Christmas-themed event photobooth for a kiosk/touchscreen. It captures photos, lets
the guest choose photos and a frame colour, builds a print-ready composite, and sends it to
Canon SELPHY CP1500 printer(s).

## Commands

```bash
flutter pub get
tool/flutter.sh run -d macos  # primary dev target (desktop kiosk); also windows for printing
flutter analyze
tool/flutter.sh test test --timeout 60s
dart format .
```

**On macOS, run builds and tests through `tool/flutter.sh`, Claude included.** It runs flutter
with a fixed `PATH`/`TMPDIR`, so the OpenCV native build cache survives across terminals,
editors and Claude's shell (see "OpenCV build cache" under step 23). `flutter analyze`,
`pub get` and `dart format` don't build native code and need no wrapper.

Lints: `flutter_lints` via `analysis_options.yaml`, which also excludes `build/` and the
platform folders. **Flutter ≥3.47 (Dart `^3.13.0`) is required**: `material_ui` needs 3.47 and
`printing` 5.15 needs 3.41. Developed on **Flutter 3.50.1 / Dart 3.14**.

**Import Material from `package:material_ui/material_ui.dart`, never
`package:flutter/material.dart`.** Material moved out of the Flutter SDK in 3.47, and the old
import is deprecated. `dart fix --apply` migrates stray imports.

## User flow (from the Python app, v0.1)

1. **Title screen**: full-screen background image with a big "START" button.
   Pressing it creates a new session folder and goes to the camera screen with `photosToTake = 4`.
2. **Camera screen**:
   - Live, horizontally **mirrored** preview. The saved photo is **not** mirrored.
   - Counter label "Photos: N / 4" and a big countdown label.
   - First countdown is **10 s**. Later countdowns are **5 s**. **Flutter since 2026-12-19
     (user's decision): every countdown is 10 s, the timer sound starts at 3 s, and a palm
     cuts to 2 s** (`CameraScreen` defaults `nextCountdown`, `timerSoundAt`, `gestureCountdown`).
   - At **4 s remaining**, play `multi-sleigh-bells.wav`.
   - At 0: show "Time's up!", capture a frame, save it, flash white for **300 ms**
     (pause preview updates during the flash), stop the bells, and play `camera-flash_join.wav`.
   - After 4 photos, go to the selection screen. The back button returns to the title screen.
   - The camera starts at app launch and stops on window close. The first **90 frames are skipped**
     to hide the webcam's startup logo.
3. **Selection screen**:
   - Shows the session's photos in a 2×2 grid (4 per page; pagination exists but is hidden).
     Thumbnails are 300×225, aspect-fit.
   - Tapping a photo toggles selection (5 px gold border when selected).
   - Valid selection counts are **2 or 4**.
     - **2 selected** → **horizontal** templates (4 slots, "2 x 2" grid; photos go p1,p2,p1,p2).
     - **4 selected** → **vertical** templates (8 slots, two identical 4-photo strips).
     - Python's rule is `template.num_photos == selected * 2`. This line was backwards in an
       earlier version of this file; it was corrected in step 10.
     - Any other count hides the preview and disables "Next".
   - A row of frame pickers, one per eligible template. The first template is selected by
     default.
     - Python used **40 px plain colour circles**, coloured from the template's pixel at (10,10).
     - **The Flutter port uses 60 px swatch images instead.** See step 8 below.
     - The sampled colour is still used as the fallback.
   - The preview strip (480×640 box) is the **left half** of the full composite.
   - "Start over" goes to the title screen. "Next" goes to the print screen.
4. **Print screen**:
   - Shows the preview strip, a "Number of prints" stepper (starts at 2, min 2, step 2, no max;
     **Flutter since 2026-12-05: 1 / min 1 / step 1, one whole sheet each**),
     plus **Back**, **Print Photo**, and **Start over** buttons.
   - Print saves `final_composite_<YYYYmmdd_HHMMSS>.png` into the session folder with DPI
     preserved (default 300). It then sends it to the printer with `copies = prints / 2`,
     because each 4×6 sheet holds 2 strips that get cut in half. It shows a "Sent to print" popup.
   - Every press of Print creates a **new** composite file.
5. Returning to the title screen resets the session, camera screen, and selection state.

## Compositing algorithm (must match exactly)

**Step 25:** frames can also describe themselves in a `.json` file next to the image (slots,
photo count, preview). Python's frames and rules below still apply to frames without one.

Templates are 300 DPI PNGs in `resources/templates/v0.1/`:
- `Photo Frame Horizontal-0[1-6].png`: **1800×1200**, 4 slots.
- `Photo Frame Vertical-0[1-6].png`: **1200×1800**, 8 slots (two identical 4-photo columns,
  so the sheet is cut into 2 strips).

The type comes from the filename (`horizontal` in the lowercased name gives 4 slots, otherwise 8).
Templates are sorted by path.

Slots are `(x, y, w, h)` in template pixels (`config/load_metadata.py`):

```
Vertical (8):   (50,85,500,333) (50,475,500,333) (50,865,500,333) (50,1255,500,333)
                (650,85,500,333) (650,475,500,333) (650,865,500,333) (650,1255,500,333)
Horizontal (4): (40,40,840,540) (40,620,840,540) (920,40,840,540) (920,620,840,540)
```

For slot `i`, use `photo = selected[i % selected.length]`. Photos are drawn **over** the frame
in their slots, as Python pasted them over the slot pixels. Frame artwork that overlaps a slot
(e.g. the centre snowflake) is covered.

Fit each photo to its slot with cover scaling: `scale = max(slotW/w, slotH/h)`. Resize, then
**center-crop** to exactly `slotW×slotH`. Python used Lanczos to upscale and area interpolation
to downscale. Flutter decodes at reduced size and then draws with `FilterQuality.high`.

Preview strip: the left half (`width ~/ 2`) of the composite (step 25: JSON frames show the
whole sheet by default). Python first rebuilt the composite
from `photos + photos`, but that is identical to the `i % length` rule, so Flutter reuses the one
composite.

Output is PNG at **300 DPI** (the frames' DPI, 6×4 in). Python used the first photo's DPI, which
is 350 on the DSLR and gives the wrong print size.

An optional overlay (an RGBA PNG alpha-blended over live frames and captures) exists in Python
(`ImageProcessor.apply_overlay`), but it is **unused** (overlay path is empty).

## Sessions and files

- On START, a session folder `session_YYYYmmdd_HHMMSS/` is created under the working dir.
- Each capture is saved as `YYYY-mm-dd HHMMSS.ffffff_image.png` inside it.
- The selection screen lists `*.png` in the session folder, excluding names containing
  `preview_strip` or `composite`.
- The preview is written as `preview_strip_<n>photos.png`. Old previews are deleted on entering
  the selection screen.

## Configuration

`.env` in the Python app:
- `CAMERA_INDEX` (default 0)
- `CAMERA_WIDTH` / `CAMERA_HEIGHT` (default 1920×1080, 30 fps)

The Python repo has `list_cameras.py` to find the index. The Flutter equivalent should be a
config file or settings screen.

## Visual style

| Token | Value |
|---|---|
| Primary (red) | **Step 24:** `#A12F35` = oklch(0.48 0.15 22); hover oklch(0.54 …) `#B54245`, pressed oklch(0.41 …) `#8A1522`. Python: `#81151B` |
| Accent (gold) | **Step 24:** `#DEB866` = oklch(0.8 0.11 85), used for text, borders, and selected outlines. Python: `#C9A961` |
| Pine green | **Step 24:** `#095C34` = oklch(0.42 0.1 155), from the tree artwork. **Removed 2026-12-18** (no widget used it; user's decision) |
| Screen background | **Step 24:** warm white `#FDFAF4` = oklch(0.985 0.008 80) + the background image on the title screen. Python: `#FFFFFF` |
| Font | **Step 24: DynaPuff (bundled) everywhere.** Python: Impact (bold) |

The bullets below describe the **Python** shapes. Step 24 (below) changed START and
the countdown to the user's hand-drawn trees; the other widgets keep their Python shapes with
the new colours and font until their artwork arrives.

- **DecorativeButton** (START): solid red fill with **concave (inward) 10 px quarter-circle
  corners**. It has an inner gold 3 px outline inset by 5 px following the same shape, plus gold
  Impact 60 pt centered text. Minimum size is 800×120. Build it in Flutter with a `CustomPainter`.
- Counter/timer labels: Impact 64 px bold, gold text on `#81151B`, 5 px gold border, rounded.
  The timer is circular.
- Regular buttons: red bg, gold text, 3 px gold border, radius 10, padding 20×40.
- Stepper: 80×80 red `-`/`+` buttons (radius 10, 32 px white bold) and a 120×80 read-only
  value box (36 px gold bold, 2 px red border).

Assets to copy from the Python repo (`resources/`): `templates/v0.1/*.png`, `UI Asset/*`,
`sounds/*.wav` (`multi-sleigh-bells.wav`, `camera-flash_join.wav`, plus unused beeps),
and `fonts/`. Register them under `flutter: assets:` / `fonts:` in `pubspec.yaml`.

## Printing

The Python app uses the git submodule `python_parallel_print`
(https://github.com/isaacwkz/python_parallel_print). It is **Windows-only** (pywin32). It finds
every printer whose name contains `"Canon SELPHY CP1500"` and distributes jobs across them. It
auto-rotates landscape images to portrait, and printer page size is about 1200×1800. The UI
currently uses `MockPrinter` (it logs only).

In Flutter, put printing behind an interface (e.g. `PrinterService`) with a mock implementation
and a real one, such as `printing` package or a platform channel. Keep the auto-rotate and
copies semantics.

## Suggested Flutter architecture (mirrors Python structure)

| Python | Flutter suggestion |
|---|---|
| `ui/main_window.py` (QStackedWidget, `navigate_to(name)`, `on_enter`/`on_exit` hooks) | Router or simple screen-state enum, with lifecycle via `initState`/`dispose` or a controller |
| `controllers/camera_controller.py` (OpenCV, 30 ms timer, skip 90 frames) | `camera` / `camera_macos` / `camera_windows` plugin wrapped in a `CameraService` |
| `controllers/session_manager.py` | `SessionService` (folder creation, `savePhoto`, template info, reset) |
| `controllers/image_processor.py` | `CompositeService` using `package:image` (run in an isolate; images are large) |
| `config/load_metadata.py` | Template config (slots + colour sampled at pixel 10,10) |
| `components/countdown_timer.py` | `Timer.periodic` countdown: tick(n) … finished |
| `components/flash_overlay.py` | White overlay shown for 300 ms |
| `components/range_selector.py` | Stepper widget (min/step/optional max) |
| `utils/utils.load_sound_effect` | `audioplayers` / `just_audio` |

## Known quirks in the Python reference (don't port these bugs)

- `pyproject.toml` is stale. `requirements.txt` is the real dependency list (PySide6 6.10,
  opencv, pillow, numpy, python-dotenv).
- `CameraScreen._capture_photo` blocks with a nested `QEventLoop` for 100 ms. Use async delays.
- `SessionManager.photo_count` is never incremented.
- The template-colour row compares the path to an int when adding spacing, so it always adds spacing.
- `print_screen._on_print_clicked` references `output_path` even when there is no session folder.

## Port progress & design decisions

Workflow: one file per step, and the user approves each step before the next. The step table is
at the end of this section. Keep the original step order; the user declined pulling the title
screen forward.

Every step ends with this checklist:
1. `dart format lib test test_preview`
2. `flutter analyze`
3. `tool/flutter.sh test test --timeout 60s`. The whole suite has been green since step 19 (160 tests at step 22e, 172 at step 22g, 180 at 23b, 194 at 23c, 211 at 23e, 223 after the first real-run fixes, 248 at step 24, 266 at step 25, 263 after installing the new frames, 262 with prints = sheets, 270 at step 26a, 290 at 26b, 301 at 26c, 329 at 26d, 336 at 26e, 339 after the corner fix, 340 after the name-dialog fix, 341 after the image-cache fix, 351 with the pack font, 360 at step 27a, 365 at 27b, 371 at 27c, 375 at 27d, 384 with the guest name, 391 with film grain, 431 with print versions and the .m4a sounds, 454 on 2026-12-19, 492 on 2026-12-21, 509 on 2026-12-22, 512 on 2026-12-25).
4. **No preview renders or mock-ups any more (user's request, step 19).** Check visible work by
   running the app with `flutter run -d macos`, which always uses the real camera. The existing
   `test_preview/` renders are kept but no longer extended.
5. Update this section with any decision or change from Python.
6. **If the step changes setup, permissions, file locations, assets or commands, update
   `README.md` too.** It's the human-facing setup guide for build machines and event devices.
   **Theme folders, built-in assets and frame designs are documented in `assets/README.md`**
   (moved there 2026-12-22, user's request).
7. Ask the user to approve.


### Platforms
- Targets are **macOS (dev) + Windows (kiosk) + possibly iPad**.
- **The app has no fake camera**, matching py-photobooth, which only had a `MockPrinter`. The
  fake camera exists **for tests only**, in `test/support/fake_camera.dart` (user's decision,
  step 19).
- Real cameras:
  - `camera` plugin for Windows + iPad.
  - `camera_macos` for macOS.
- **Printing is NOT done by this app** (user's decision, step 22e). The user's separate printer
  code (python_parallel_print behind a small print server) owns the SELPHY queue, the
  round-robin and the rotation. The app only **POSTs the sheet over HTTP**
  (`NetworkPrinterService`), or uses the mock. Don't re-add printer or PDF code.
- Sessions are stored under `path_provider`'s documents dir, not the working dir, because iPad
  has no working dir.

### Layout
- Every screen renders on a **design canvas 1920 wide** scaled with `FittedBox`
  (`lib/widgets/design_canvas.dart`). Python pixel sizes are used as-is in canvas pixels.
- **Taller screens get a taller canvas (user's decision, 2026-12-22):** the height follows the
  screen's shape, 1080–1440 (`DesignCanvas.heightFor`): 16:9 and wider 1080, a 16:10 MacBook
  1200, a 2388×1668 iPad ~1341, 4:3 1440 (taller, e.g. portrait, stops at 1440). The scale is
  the same as before, so text and buttons keep their size; the parts in `Expanded` (camera
  preview, title instructions, template/print previews) take the extra height.
  `DesignCanvas.tallness(context)` (canvas height ÷ 1080, 1 outside a canvas) grows the **look
  tiles**, the **template circles** (70 px on 16:9, up to 120 by the iPad's shape; they wrap to a second line, user's
  choice over scrolling) and the **share GIF + QR** (capped to fit the width); the Look photo grid keeps its
  size (user's choice). Popups keep their own 1920×1080 box.
- **The camera screen shows the pack's `background_screens.png` too (user's request,
  2026-12-22);** before, only the Look, template, print and share screens did.

### Assets (step 0)
- `resources/` from the Python repo was copied to `assets/` and renamed to snake_case:
  - `assets/templates/photo_frame_{horizontal,vertical}_0N.png` (identical to `templates/v0.1/`).
  - `assets/ui/background_solid.png`, `background_transparent.png`, `start_button.png`.
  - `assets/sounds/*.wav` (the hyphens became underscores).
  - `assets/fonts/DynaPuff.ttf`.
- Horizontal/vertical detection still goes by filename (`horizontal` → 4 slots).
- Not copied: the design reference images ("Overall Sample", "Colour Code.JPG") and the `.mp3`
  beep (a `.wav` duplicate exists).
- Package dependencies are added only in the step that needs them.

### Theme & fonts (step 1, `lib/theme/app_theme.dart`)
- **Fonts are named only in `AppFonts`** (step 26: a pack can override the guest font at run
  time, see "Pack font"). `display = 'Impact'`, `fallback = ['DynaPuff']`.
  Widgets use `AppText.*` styles and never hard-code a font name.
- Impact is **not bundled** because it's a licensed system font (macOS/Windows). iPad falls back
  to DynaPuff.
- To switch font: change `AppFonts.display`, register the `.ttf` in `pubspec.yaml` if needed,
  then do a full restart.
- Two hover shades are kept deliberately:
  - Regular buttons: `redHover #B82424` / `redPressed #A01E1E`.
  - DecorativeButton: `decorativeHover #A01E1E` / `decorativePressed #640F14`.
- Sizes that differ from Python:
  - Regular button text is **32 px**. Python left it at the Qt default, which is too small on
    1920×1080.
  - The stepper caption is **24 px** (Qt 18 pt ≈ 24 px).
- `AppText` base style sets `decoration: TextDecoration.none`, so text outside a `Material`
  never shows Flutter's yellow debug underline. This was added during step 3.

### Design canvas (step 2, `lib/widgets/design_canvas.dart`)
- `DesignCanvas(background:, child:)` has three layers:
  - A white fill.
  - An optional background image, **cover-fit across the whole screen**.
  - The child in a 1920×1080 box, contain-scaled and centred.
- On non-16:9 screens (iPad 4:3) the bars show the background image, not empty space. Content is
  never cropped.
- **Differs from Python:** Python stretched the 5334×3264 (≈1.63:1) background to the window,
  which distorted it. Flutter uses cover, so the edges crop slightly and nothing distorts.
- The background is decoded at 2560 px wide (`ResizeImage`) to save memory on iPad.
- Background paths: `AppBackgrounds.solid` / `.transparent`. Python used the solid one on the
  title screen only; other screens are plain white.
- Test: `test/widgets/design_canvas_test.dart` checks the child gets exactly 1920×1080 at 1080p
  and at iPad size.


### DecorativeButton (step 3, `lib/widgets/decorative_button.dart`) — **removed 2026-12-22** (unused since step 24; user's decision)
- `DecorativeButton(label:, onPressed:, minWidth: 800, minHeight: 120)`.
- Geometry matches the Qt `paintEvent`:
  - The red fill is the rect inset 10 px, with a quarter-circle of radius 10 cut at each corner
    (centred on the corner, so the corner is concave).
  - The gold 3 px outline is the same shape inset 15 px.
  - The outer 10 px margin is transparent.
- The button **hugs its minimum size**: `Center(widthFactor: 1, heightFactor: 1)`. Without that
  it would stretch to fill the parent. Text has horizontal padding only, so the height stays 120.
- States:
  - Fill colour: red → `decorativeHover` on hover → `decorativePressed` while pressed.
  - `onPressed: null` means disabled. It renders at 50 % opacity, with no hover/tap. This is new;
    Python never disabled this button.
- Tests: `test/widgets/decorative_button_test.dart` (tap, 800×120 size, disabled).

### ThemedButton (step 4, `lib/widgets/themed_button.dart`)
- `ThemedButton(label:, onPressed:, size: ThemedButtonSize.regular | .compact)`.
- Built on `TextButton` + `ButtonStyle`, so focus, keyboard and semantics come free.
- Look:
  - Red fill, gold text, 3 px gold border, radius 10.
  - Hover is `redHover`, pressed is `redPressed`.
  - There's no ripple (transparent overlay, `NoSplash`), to match Qt.
- Sizes:
  - `regular` = padding 20×40 (`buttons_css`).
  - `compact` = padding 10×20 (the selection-screen override).
- **Margins aren't part of the button.** Python's `margin: 30px` / `5px` become spacing in each
  screen's layout.
- **Differs from Python:** disabled buttons are **dimmed to 50 %**. In Python, the disabled
  "Next" looked identical to the enabled one, because the stylesheet had no `:disabled` rule.
  Guests couldn't tell why it didn't work.
- Tests: `test/widgets/themed_button_test.dart` (tap, state colours, disabled, compact < regular).

### BadgeLabel (step 5, `lib/widgets/badge_label.dart`)
- `BadgeLabel.counter(taken:, total:)` shows "Photos: N / M". It's a rounded rect (radius 20,
  padding 15), matching `counter_css`.
- `BadgeLabel.timer(seconds:)` is a **circle** for numbers. When `seconds` is null it's a
  **pill** reading "Time's up!".
- All badges have a red fill, gold Impact 64 text, and a 5 px gold border. They hug their
  content instead of filling the parent.
- **Differs from Python:** `timer_css` uses `border-radius: 50%`, but Qt stylesheets don't
  support percentage radii, so the Python timer was actually rectangular. The Flutter timer is
  really round.
- Circle sizing: the private `_Square` render box makes the badge square, with side =
  max(natural width, natural height), and `CircleBorder` draws on that. So "3" and "10" come out
  as identical circles.
- Tests: `test/widgets/badge_label_test.dart`. Preview: `build/preview/badge_label.png`.

### StepSelector (step 6, `lib/widgets/step_selector.dart`)
- `StepSelector(value:, onChanged:, min:, max:, step: 2, label:)` lays out "− [value] +" with an
  optional caption above.
- It's **controlled**: the parent screen owns `value`.
  - Python kept the value inside the widget and never reset it, so the next guest inherited the
    previous guest's print count.
  - **Step 21 must reset prints to 2 on every new session.**
- Look matches `range_selector.py`:
  - 80×80 red −/+ buttons (radius 10, white 32 px).
  - A 120×80 read-only value box (`#F5F5F5` fill, 2 px red border, gold 36 px).
  - 20 px gaps, and the caption in `AppText.label`.
- **Differs from Python:**
  - Values are **clamped** to min..max. Python checked the limit *before* adding the step, so it
    could overshoot (max 5, value 4 → 6) or undershoot.
  - The − / + button is **disabled and dimmed** at its limit. In Python it stayed active and did
    nothing.
- The buttons have semantics labels "Decrease" / "Increase", which the tests use.
- Tests: `test/widgets/step_selector_test.dart`. Preview: `build/preview/step_selector.png`.

### FlashOverlay (step 7, `lib/widgets/flash_overlay.dart`)
- Usage: `FlashOverlay(controller: FlashController(), child: <camera preview>)`. After each
  capture, `await controller.flash()`. `controller.isFlashing` and the `onStart` / `onEnd`
  callbacks replace Python's `flash_started` / `flash_finished` signals.
- The overlay is a white layer **on top of** the preview, wrapped in `IgnorePointer`. Python
  swapped the preview pixmap and paused frame updates; Flutter has no need to pause.
- **Differs from Python (deliberately, for the "Smoothen the animations" item below):**
  - The total is still 300 ms, but it's **150 ms full white + 150 ms fade-out**, where Python
    snapped back instantly.
  - `fadeOut: Duration.zero` restores Python's exact behaviour. `hold` and `fadeOut` are both
    configurable.
- Calling `flash()` while a flash is running returns the same in-progress future, so there's
  never a double flash.
- Tests: `test/widgets/flash_overlay_test.dart`. Preview: `build/preview/flash_overlay.png`, a
  filmstrip at before / 0 / 75 / 150 / 225 ms.
- **Testing gotcha (animations):**
  - An animation's clock starts on the first frame *after* it's triggered, so call
    `tester.pump()` immediately after triggering.
  - An animation only completes when strictly *past* its duration.
  - `onEnd`-style code that runs after `await animation` needs one extra `pump()`.
- `renderPreview(..., beforeCapture: (tester) async {...})` lets a preview trigger and advance
  animations before the snapshot. Afterwards the helper runs `pumpAndSettle()`.

### Assets: frame swatches (step 8)
- The 6 frames come in **3 colour pairs with 2 designs each**. At pixel (10,10):

  | Frames | Colour | Hex |
  |---|---|---|
  | 01/02 | navy | `#162D3E` |
  | 03/04 | red | `#82151C` |
  | 05/06 | green | `#083F1F` |

  Odd numbers have stars and lines; even numbers have snowflakes. Plain colour circles can't
  tell the pairs apart.
- **The user chose designer-provided swatch images:**
  - Files are **per orientation**:
    `assets/swatches/swatch_{horizontal|vertical}_0N.png`, **120×120 px**, square. The circle
    mask is applied in code.
  - The path comes from `FrameTemplate.swatchAsset`, introduced in step 10.
- **Horizontal swatches are real.** The user supplied them in step 10 (they first landed in
  `assets/templates/` and were moved).
  - They include **opaque white corners** from the photo slots. The user was told; this is the
    designer's call.
- **Vertical swatches: the user approved the crops as final (22e).** Originally placeholders. Each is a 200×200 crop at x 200–400,
  y 1595–1795 of `photo_frame_vertical_0N.png` (the starburst/snowflake corner below the last
  photo slot), scaled to 120×120. The designer can overwrite them with the same names.
- Cropping the horizontal frames at their centre was tried and rejected: the crop catches the
  white photo slots and looks like a "+".

### SelectableImage + FrameSwatch (step 8, `lib/widgets/selectable_image.dart`)
- `SelectableImage(image:, selected:, onTap:)`:
  - A 300×225 tile with the photo fitted inside (contain), as in Python.
  - When selected, it gets a 5 px gold border drawn on top, so the photo doesn't shift.
  - It decodes at most 600 px wide (`ResizeImage`), because camera photos can be 6000×4000
    (24 MP).
- `FrameSwatch(swatch:, fallbackColor:, selected:, onTap:, diameter: 60)`:
  - A 60 px circle showing the swatch image.
  - When selected, it gets a 5 px gold ring (as in Python).
  - **If the image is missing or broken, it shows the plain `fallbackColor` circle** (the Python
    look). The sampled colour also shows while the image loads.
- The step 8 helper `FrameSwatch.swatchAssetFor(n)` was **removed in step 10**. Use
  `FrameTemplate.swatchAsset` instead.
- Tests: `test/widgets/selectable_image_test.dart`. Preview: `build/preview/selectable_image.png`
  (real photos from `py-photobooth/play2`, with swatch 06 deliberately missing to show the
  fallback). Comparison render from the decision: `build/preview/swatch_comparison.png`.
- **Preview gotcha:**
  - `FileImage` never finishes loading on the widget-test fake clock, even with `runAsync`
    precache, and the run hangs.
  - Use `await tester.runAsync(() => shrunkPhoto(path))` from `preview_helper.dart`, which
    returns a small `MemoryImage`.
  - Run previews with `flutter test test_preview --timeout 90s`, so a hang fails fast.

### CountdownController (step 9, `lib/services/countdown_controller.dart`)
- `CountdownController(onTick:, onFinished:)` with `start(n)`, `stop()`, `remaining`,
  `isRunning`, `isFinished`. It's also a `ChangeNotifier`, so the timer badge can use a
  `ListenableBuilder`.
- **Same timeline as Python:**
  - `onTick(n)` fires immediately, then `n-1 … 1` once a second, then `onFinished` at *n*
    seconds. There's no tick 0.
  - The camera's bells cue on tick 4, which comes 6 s into the 10 s countdown and 1 s into
    the 5 s ones.
- `remaining`:
  - `n … 1` while running.
  - `0` after finishing; the UI shows "Time's up!" (`BadgeLabel.timer(seconds: null)`).
  - `null` when idle or stopped.
- `start()` while running replaces the countdown. `stop()` never calls `onFinished`, and calling
  it when idle does nothing.
- **Python bugs not ported:**
  - Every `start()` emitted a spurious `cancelled`, because the running flag was set before
    `stop()`.
  - `remaining_seconds` never updated.
  - The unused `started` / `cancelled` signals were dropped.
- Tests: `test/services/countdown_controller_test.dart`. They use `testWidgets` +
  `tester.pump(Duration)` to advance timers instantly, so no `fake_async` dependency is needed.
  There's no preview, since it isn't visual.

### Templates (step 10, `lib/config/templates.dart`)
- `PhotoSlot(x, y, width, height)` uses int frame pixels.
- `FrameLayout` enum:
  - `grid2x2`: horizontal, 1800×1200, 4 slots, **2 photos selected**.
  - `strip2x4`: vertical, 1200×1800, 8 slots, **4 photos selected**.
  - The slot tables are copied verbatim from Python, and a test pins them.
  - `FrameLayout.fromFileName` (the "horizontal" rule) and `forSelectionCount(n)` (null unless
    n is 2 or 4).
- `FrameTemplate`: `asset`, `layout`, `designNumber` (trailing digits), `colour` (pixel 10,10),
  `swatchAsset`.
- `TemplateCatalog.load()`:
  - Lists `assets/templates/*.png` from the `AssetManifest`, sorted by path.
  - **Checks each frame's size against its layout** and throws a clear `StateError` otherwise.
    Python silently mis-composited in that case.
  - `forSelectionCount(n)` returns the frames in path order; the first is the default.
- **Every PNG in `assets/templates/` must be a frame** (or a frame's `Name.print.png` print
  version, since 2026-12-17). Put swatches and other images elsewhere, or loading fails. That's how the misplaced swatches were caught.
- Colours are sampled with `dart:ui`'s native decoder, **not the `image` package**. It's faster
  at startup, and no new dependency was needed. `image` is planned for step 12, where
  isolate-based compositing needs it.
- Tests: `test/config/templates_test.dart`:
  - Filename rule, count → layout, the exact slot tables, and slots inside frames.
  - With the real assets: 12 frames, 6 per count, the default, the colours, the swatch paths,
    and that every swatch exists. **(Replaced in step 25: the old frames are no longer
    installed; see "Flexible frame templates".)**
- **Stale test assets gotcha:** after moving or renaming assets, `flutter test` can keep serving
  old files from `build/unit_test_assets/`. Delete that folder; don't run `flutter clean`,
  which would also wipe `build/preview/`.

### SessionService (step 11, `lib/services/session_service.dart`)
- Dependencies added: `path_provider`, `path`.
- `SessionService.inDocuments()` puts sessions in
  `<app documents>/photobooth_sessions/session_YYYYmmdd_HHMMSS/`. The constructor also takes
  `root:` and `clock:` for tests.
- **Where photos land** (bundle id `com.example.flutterPhotobooth`):
  - macOS (sandboxed):
    `~/Library/Containers/com.example.flutterPhotobooth/Data/Documents/photobooth_sessions/`
  - Windows: `%USERPROFILE%\Documents\photobooth_sessions\`
  - iPad: the app's Documents folder. To show it in the Files app, set
    `UIFileSharingEnabled` / `LSSupportsOpeningDocumentsInPlace` later.
- API:
  - `createSession()`, `current`, `reset()`.
  - `savePhoto(bytes, extension: 'jpg')`, `listPhotos()`.
  - `savePreviewStrip(png, n)`, `deletePreviewStrips()`, `saveFinalComposite(png)`.
  - `Session.template` holds the chosen `FrameTemplate`.
- File names match Python:
  - `YYYY-mm-dd HHMMSS.ffffff_image.<ext>`
  - `preview_strip_<n>photos.png`
  - `final_composite_YYYYmmdd_HHMMSS.png`
- **Differs from Python:**
  - **Same-second collisions** add a `_2`, `_3`… suffix to folders and files. Python reused
    the folder (`exist_ok=True`), which mixed two guests' photos.
  - **No session → `StateError`.** Python silently saved to the working directory.
  - **Photos are saved in the camera's format**, so `.jpg` by default and not re-encoded to
    PNG. `listPhotos()` accepts `.jpg`, `.jpeg` and `.png`, excluding names containing
    `preview_strip` or `composite`. It's sorted by name, which is chronological; Python's
    listing order wasn't guaranteed.
  - `reset()` keeps the files on disk, as Python did.
- **Open question (not implemented):** sessions accumulate forever (guest photos, disk space).
  Decide on retention/cleanup before an event.
- Tests: `test/services/session_service_test.dart`. They use a temp dir and a fixed clock, and
  cover naming, collisions, listing filter and order, previews, composites, reset, and no-session
  errors.

### CompositeService (step 12, `lib/services/composite_service.dart`)
- **Uses `dart:ui` (native, engine threads), not the `image` package.** No dependency was
  added; the plan had assumed `image` in an isolate.
  - Pure-Dart decoding of 6000×4000 JPEGs would be slow.
  - `ImageDescriptor` + `instantiateCodec(targetWidth:)` shrinks while decoding, never
    upscaling. `drawImageRect` with `FilterQuality.high` does the final fit.
- API:
  - `compose(template, photoPaths)` returns the full `ui.Image`. The caller disposes it.
  - `previewStrip(composite)` returns the left half.
  - `encodePng(image, dpi: 300)` returns PNG bytes with a pHYs chunk.
  - `coverCrop(source, slot)` is Python's crop maths, as a source rect.
  - `withDpi(png, dpi)` inserts or replaces pHYs (with a hand-rolled CRC32).
  - `clearCache()`.
- Draw order: white background, then the frame, then the photos (over the slots).
- **Caches** decoded frames (by asset) and photos (by path + slot size), so switching frame
  colour on the selection screen doesn't re-decode. Call `clearCache()` when a session ends.
- **Differs from Python:**
  - **Always 300 DPI.** Python used the photo's DPI: 350 from the DSLR, so the 6×4 print was
    tagged as 5.1×3.4 in. Python's `cv.imwrite` test outputs even say 72.
  - The preview strip reuses the composite (see the compositing section above).
  - Resampling is Flutter's high-quality filter instead of Lanczos/area. The test checks the
    crop geometry; the visual result was checked against the Python composites in
    `py-photobooth/play/`.
- **Measured with real 24 MP DSLR photos, in the test environment** (CPU rendering, so a real
  device should be faster):
  - 2 photos, horizontal: ~0.9 s.
  - 4 photos, vertical: ~1.2 s.
  - A colour switch with the decodes cached: ~0.55 s, mostly PNG encoding.
  - So the selection screen should show the preview from the `ui.Image` directly and **only
    encode PNG when printing**.
- Tests: `test/services/composite_service_test.dart`, using synthetic solid-colour photos:
  - Slot order for 2 and 4 photos; frame colour outside the slots.
  - Cover-crop band widths; a small photo upscaled edge to edge; `coverCrop` against Python's
    maths.
  - Preview = left half; pHYs = 11811 px/m; no duplicate pHYs; empty list rejected.
- Preview: `build/preview/composites.png` (prints + strips). The full-resolution outputs
  `build/preview/composite_*.png` are 1800×1200 / 1200×1800 at 300 DPI, and
  `composite_timings.txt` holds the timings.

### SoundService (step 13, `lib/services/sound_service.dart`)
- Dependency added: `audioplayers` (^6.7).
- `SoundService.load()` preloads `assets/sounds/timer.m4a` and
  `shutter.m4a`. Then: `playTimer()` (camera tick 4), `stopTimer({fade})`,
  `playShutter()`, `dispose()`.
- Audio sits behind the `SoundEffect` interface (`AudioplayersSoundEffect` is the real one).
  Tests inject fakes, so no audio device is needed.
- **Never throws.** Load, play and stop failures are logged with `debugPrint`, and a sound that
  fails to load is skipped. A sound problem must never block a capture.
- **Differs from Python (for the "smoothen sounds" item):** `stopBells()` **fades out over
  250 ms** (10 volume steps) instead of cutting off. `fade: Duration.zero` gives Python's hard
  stop. Calling `playTimer()` during a fade cancels it.
- Tests: `test/services/sound_service_test.dart`: asset paths, capture order, the fade, cancel,
  swallowed failures, a failed load being skipped, dispose.

### Build environment (steps 13, 16 and 17)
- The full per-machine setup is written up in **`README.md` → Setup**. Keep it current.
- **No CocoaPods, anywhere.** It can't be installed on the dev Mac: its macOS is
  a "Tier 3" setup for Homebrew, and the Command Line Tools are outdated. **Apple platforms build
  with Swift Package Manager** instead:
  - `flutter config --enable-swift-package-manager` is a per-user global setting, enabled on
    this Mac.
  - `macos/Podfile` and `ios/Podfile` were **deleted**, as were the
    `#include? "Pods/Target Support Files/..."` lines in `macos/Flutter/Flutter-*.xcconfig` and
    `ios/Flutter/{Debug,Release}.xcconfig`. Flutter 3.50 runs CocoaPods while either exists.
    **Don't recreate them, and don't run `pod install`.** `flutter create .` would bring them
    back; delete them again if so.
  - The Xcode projects never had Pods wiring, so `pod deintegrate` isn't needed.
  - Flutter 3.50 reports "All plugins found for macos are Swift Packages".
- **Flutter was upgraded 3.35.4 → 3.50.1 in step 17** (user's decision), for two reasons:
  - `printing` only supports SPM from 5.15.0, which needs Flutter ≥3.41.
  - The published `camera_macos` 0.1.1 needs the `FlutterFramework` SPM package, which only
    newer Flutter generates.
  - Results:
    - The temporary **patched `packages/camera_macos` copy was removed**; we're back on the
      published `camera_macos: ^0.1.1`.
    - Packages were upgraded within their majors, e.g. `camera_avfoundation` 0.11 and
      `path_provider_foundation` 2.6.
    - All 25 Material imports were migrated to `material_ui`.
    - One fragile test was fixed (newer `MaterialApp` adds its own `ColoredBox`es).
    - Previews were re-rendered: 13 of 14 are pixel-identical, and `badge_label` differs only
      in border anti-aliasing (0.03 %).
- **Xcode 15.3 is fine for Flutter 3.50**, which requires 15 and recommends 16. An earlier note
  claiming newer Flutter needs Xcode 16 / macOS 14.5 was **wrong**.
- **Flutter is deprecating Intel Macs** (`flutter doctor` warning on 3.50). A future version will
  need Apple Silicon to build macOS and iOS apps, so an Intel build Mac has a limited
  lifetime.
- **iPad: verified on iPadOS 26 (step 22g),** built on this Mac with **Xcode 16.x**.
  The user has several Xcodes; select with `sudo xcode-select --switch …`. No iOS Simulator
  runtimes are installed.
  - **`camera_avfoundation` 0.11 needs Xcode 16+.** With Xcode 15.3 it fails in
    `DefaultCamera.swift` (`AVCaptureSession` has no `wasInterruptedNotification` /
    `runtimeErrorNotification`; those Swift names are iOS 18 SDK).
  - **Release/profile only.** Xcode 16 installs on iPadOS 26 but can't attach the debugger, so
    debug builds stop with `ptrace(PT_TRACE_ME): Operation not permitted` / "Cannot create a
    FlutterEngine instance in debug mode". Debug and hot reload on the iPad need Xcode 26, which
    needs macOS 15.6+ (Apple Configurator needs 15.7). The user chose not to update the Mac yet.
  - **Stale-build trap:** `flutter run --release` installed the old debug app from
    `build/ios/iphoneos/` instead of `build/ios/Release-iphoneos/`. Fix: `rm -rf build/ios/iphoneos`
    (or `flutter clean`) before a release run.
  - Free Apple ID ("Personal Team") signing: installs expire after 7 days.
  - The `com.example.flutterPhotobooth` bundle id registered fine with the Personal Team.
  - `ios/Flutter/Generated.xcconfig` holds the dart-defines (including `DRIVE_API_KEY`, base64);
    it's git-ignored by `ios/.gitignore`. Keep it that way.
  - Full steps are in README → Event devices → iPad.
- **Verified:** `flutter build macos --debug` succeeds on 3.50.1 with all plugins. The app has the
  `device.camera` entitlement and `NSCameraUsageDescription`. SPM links plugins statically.
- Windows apps are still **built on a Windows PC** (Flutter **≥3.47** + Visual Studio "Desktop
  development with C++"). Copy `build/windows/x64/runner/Release`.
### CameraService + FakeCameraService (step 14; the fake moved to `test/support/fake_camera.dart` in step 19)
- `CameraConfig(index: 0, width: 1920, height: 1080)` replaces Python's `.env` camera
  settings. The real services use it from step 15.
- `CameraService` (abstract):
  - `start()` / `stop()` / `dispose()`.
  - `status` is a `ValueListenable<CameraStatus>`: `CameraIdle` → `CameraStarting` →
    `CameraReady`, or `CameraError(message)`.
  - `capture()` returns `CapturedPhoto(bytes, extension)`. `buildPreview(context)` returns the
    preview widget.
  - Subclasses implement `openDevice()`, `closeDevice()`, `takePicture()` and `buildPreview()`.
- **Warm-up is built into the base class.** `CameraReady` comes only after `warmUp` (3 s by
  default), replacing Python's skip-90-frames logic for every implementation.
- **`start()` never throws.** Failures go to `CameraError`. `capture()` throws
  `CameraException` when the camera isn't ready or the capture fails. The camera screen must
  handle that; Python just returned None, and the flow stalled with no restart.
- `stop()` during warm-up means it never reports ready (a generation counter guards this).
- **Not mirrored.** The preview and captures are raw; the camera screen mirrors the preview,
  as Python did.
- `FakeCameraService(photoPaths: [], warmUp: 500ms)`:
  - **Default:** synthetic 1920×1080 PNGs ("Fake photo N" on a gradient, with corner dots to
    show cropping).
  - **With `photoPaths`:** cycles through those files as-is, e.g. real DSLR JPEGs from
    `py-photobooth/play2`. Personal photos are never bundled as assets.
  - The preview is a coloured panel (or the next file photo) with a static "FAKE CAMERA"
    banner. **It's static on purpose:** a ticking clock keeps timers alive and breaks
    `pumpAndSettle`.
  - A missing photo file reports `CameraError` on start.
- Fake camera text uses `AppFonts`. Text with no font family renders as blocks in previews (the
  test font).
- Tests: `test/services/camera_service_test.dart`: warm-up timing, capture-before-ready, open
  and capture failures, stop during warm-up, synthetic photos, path cycling, the missing file,
  the banner. Preview: `build/preview/fake_camera.png`.

### PluginCameraService (step 15, `lib/services/camera/plugin_camera_service.dart`)
- Dependencies added: `camera` (^0.12) **and `camera_windows` (^0.2.6)**. The `camera` plugin
  only includes Android, iOS and web, so **Windows needs `camera_windows` as a direct
  dependency**, or there's no camera on the kiosk.
- Used for **Windows + iPad**. macOS gets its own service in step 16.
- Windows limitations (no focus, exposure, flash, orientation or frame streams) don't matter.
  Only the preview and still capture are used, as in Python.
- **Camera selection** (`selectCamera`):
  - If `CameraConfig.facing` is set and a camera faces that way, use the first match.
  - Otherwise use `CameraConfig.index`, falling back to 0 when it's out of range.
  - `CameraFacing` was added to `CameraConfig` in this step. **iPad should use
    `facing: front`**, because index 0 is usually the back camera. The app shell (step 22)
    sets that.
- **Resolution** (`presetFor(height)`): the plugin only has presets. 1080 → `veryHigh`
  (1920×1080), >1080 → `ultraHigh`, 720 → `high`, 480 → `medium`. `enableAudio: false`.
- **Capture:** the plugin writes a temp file per shot. We read the bytes and **delete the temp
  file** so iPad storage doesn't fill up. `.jpeg` and extension-less files are reported as `jpg`.
- **Errors:**
  - Init failures dispose the controller and become `CameraError`.
  - Device errors after start (e.g. the webcam unplugged) go through the new protected
    `CameraService.reportError()` (added to the step 14 file) and also become `CameraError`.
- **Preview:** black until ready, then `Center(CameraPreview)`. That's contained and centred,
  like Python's KeepAspectRatio, and not mirrored.
- **iOS `Info.plist`:** added `NSCameraUsageDescription` and `NSMicrophoneUsageDescription`.
  Without them iOS kills the app when it opens the camera.
- **Open decision (step 22):** the iPad's `Info.plist` still allows portrait orientations; the UI
  is a 1920×1080 landscape canvas.
- **The plugin's own `CameraException` clashes with ours.** Always
  `import 'package:camera/camera.dart' hide CameraException;`.
- Tests: `test/services/plugin_camera_service_test.dart` (14). They inject `listCameras` /
  `createController` with a `FakeController extends CameraController` that never touches the
  platform. **Not verified on real hardware yet**; Windows and iPad builds can't run here. Check
  on the first Windows build and iPad install.

### MacosCameraService (step 16, `lib/services/camera/macos_camera_service.dart`)
- Dependency added: `camera_macos` (^0.1.1). The official `camera` plugin has no macOS
  support.
- **The camera is started without the plugin's `CameraMacOSView`.** The service calls the
  plugin's `initialize()` itself and shows the preview with `Texture(textureId)`. So the Mac
  camera opens at app launch like the other services, not when a widget mounts.
- **The plugin's own controller always takes TIFF at max resolution, and Flutter's decoder
  can't read TIFF, so compositing would fail.** We use `MethodChannelCameraMacOS` directly
  (imported from `camera_macos/camera_macos_method_channel.dart`, which isn't exported) to call
  `takePicture(format: jpg, resolution:)`.
- Overridden plugin defaults: `isVideoMirrored: false` (the plugin default is true; the service
  is never mirrored), `enableAudio: false`, `pictureFormat: jpg`, `CameraMacOSMode.photo`.
- `MacCameraBackend` is our seam over the plugin. `CameraMacosBackend` is the real one, and
  tests inject a fake.
- Device = `CameraConfig.index` into the plugin's video devices, falling back to 0 when out of
  range. `facing` is ignored, since Macs report no lens direction.
- `resolutionFor(height)`: 1080 → `veryHigh`, >1080 → `ultraHigh`, 720 → `high`,
  540 → `medium`.
- Preview: black until ready, then `Center(AspectRatio(Texture))`, contained.
- **macOS permissions:**
  - `com.apple.security.device.camera` in both `DebugProfile.entitlements` and
    `Release.entitlements`.
  - `NSCameraUsageDescription` and `NSMicrophoneUsageDescription` in
    `macos/Runner/Info.plist`.
  - The plugin README also asks for `device.audio-input`; it was **left out on purpose (least
    privilege)**. If the camera fails to start on macOS, try adding it.
- Tests: `test/services/macos_camera_service_test.dart` (8) with a fake backend. The app builds
  under SPM, but **the real Mac camera hasn't run yet**; that needs a screen (step 19+).

### PrinterService (step 17) — **SUPERSEDED by step 22e; this code was removed**
- Dependencies added: `printing` (^5.15.1, the first version with SPM, needs Flutter ≥3.41) and
  `pdf` (^3.13).
- **Getting here required the Flutter 3.35 → 3.50 upgrade** (see Build environment).
  `printing` 5.14 was CocoaPods-only on Apple platforms.
- `PrinterService` (abstract): `printers()`, `printSheet(png, prints:, jobName:)`. Static,
  tested helpers:
  - `copiesFor(prints)` = `max(1, prints ÷ 2)`. Python used `int(prints/2)`: each 4×6 sheet
    holds 2 strips.
  - `distribute(copies, printers, startAt:)` spreads copies round-robin. That's Python's
    parallel printing across several SELPHYs.
  - `pngSize(png)` reads the size from the IHDR, with no decode.
  - `rotateToPortrait(png)`: landscape is rotated **90° counter-clockwise**, like PIL
    `rotate(90, expand=True)`. Portrait is returned untouched. It's done with `dart:ui`, so
    tests check it pixel by pixel.
  - `sheetFormat` = 4×6 in (288×432 pt), zero margin.
  - `buildPdf(portraitPng, pages)` makes one page per copy, with the image filling the page.
    The print APIs have no portable copy count.
- `MockPrinterService` logs with `debugPrint` and records `jobs`. Python's `MockPrinter`.
  **It stays the app default until a real SELPHY is verified.**
- `SystemPrinterService(nameFilter: 'Canon SELPHY CP1500', useDriverSettings: false)`:
  - macOS/Windows: uses every **available** printer whose name contains the filter
    (case-insensitive), sorted by name.
  - One job per printer, **in parallel** (`Future.wait`). The round-robin start carries over
    between guests, so the load balances.
  - **iPad can't list printers.** Call `usePrinters([picked])` after `Printing.pickPrinter`, or
    printing throws `PrinterException`.
  - Errors (no matching printer, cancelled job, not a PNG) become `PrinterException`.
  - Uses `Printing.directPrintPdf` (no dialog), `dynamicLayout: false`, `format: sheetFormat`.
  - `useDriverSettings` maps to `usePrinterSettings` (Windows only). It's **the knob for "the
    photos printed slightly outside the boundaries"**: whether our exact 4×6 page or the
    driver's own paper/margin setup is right must be found on the real SELPHY. Also recheck
    the issue now that sheets are correctly 300 DPI (step 12).
- `PrintBackend` is the seam over `Printing.*`. `PrintingPackageBackend` is the real one, and
  tests inject a fake.
- macOS entitlement `com.apple.security.print` was added to both entitlements files (the
  `printing` README requires it).
- Tests: `test/services/printer_service_test.dart` (14):
  - copies, distribution, PNG header reading, CCW rotation (pixels), PDF page count and
    MediaBox;
  - mock rotation;
  - filter/availability, 6 prints → 3 copies over 2 printers, guest rotation, the driver flag,
    no printer, the iPad `usePrinters`, cancel.
  - The PDF writes `/MediaBox[...]` with no space.
- **Not verified on real printers yet.** Needs the Windows kiosk with the SELPHY driver (and
  AirPrint for Mac/iPad).

### TitleScreen (step 18, `lib/screens/title_screen.dart`)
- `TitleScreen(onStart:)` is a `Scaffold` > `DesignCanvas(background: solid)` > 800×120
  DecorativeButton "START", **bottom-centre, with margins 100/0/100/80** (Python's
  `setContentsMargins`).
- **It only reports the tap.** The app shell (step 22) creates the session and navigates, as
  Python's main window did with `create_session_signal`. `onStart: null` disables START (dimmed),
  e.g. while loading.
- Tests: `test/screens/title_screen_test.dart` (tap, background, position 800×120 at
  x-centre 960 and bottom 1000, disabled). **Run `test/screens` from now on**, alongside the
  other unit test folders.
- Previews: `title_screen_1080p.png` and `title_screen_ipad.png` replace the old `title_mock_*`.
  In `widgets_preview_test.dart`, **screen previews go at the end**, after the marker comment.
- At 16:9 the cover-fit background crops about 47 px top and bottom, which **cuts the church
  logo at the top in half**. The current image is 5334×3264, about 1.63:1. On iPad it's fine.
  - **Decision (user): the designer re-exports the background at 16:9.** For example 3840×2160
    (decoded at 2560 px wide) or 1920×1080, overwriting `assets/ui/background_solid.png`.
  - **No code change.** `DesignCanvas` stays cover-fit and centred.
  - On a 4:3 iPad, a 16:9 image will be cropped ~12.5 % at each side, so **important artwork
    must stay inside the central 75 % of the width**.
  - Pending the new asset.

### Backgrounds per screen shape (step 19, `lib/widgets/design_canvas.dart`)
- The user re-exported the backgrounds at 16:9: `assets/ui/background_{solid,transparent}-1920x1080.png`.
  They're actually **3840×2160**, despite the names. The originals are 5334×3264 (1.63:1).
- `AppBackground([BackgroundVariant(asset, aspectRatio), …])`. `DesignCanvas` picks **the
  variant whose ratio is closest to the screen's** (LayoutBuilder), rather than choosing by
  platform:
  - a 16:9 monitor or the Windows kiosk gets the 16:9 export;
  - a 4:3 iPad gets the original (it crops less there);
  - **a 16:10 MacBook (1.60) also gets the original**, because it's closer to 1.63 than to
    1.78.
- `AppBackgrounds.solid` / `.transparent` are `AppBackground`s now, no longer strings. To add a
  ratio, list another variant.
- Tests are in `design_canvas_test.dart`.

### CameraScreen (step 19, `lib/screens/camera_screen.dart`)
- `CameraScreen(camera:, sounds:, onPhoto:, onBack:, onDone:, photosToTake: 4,
  firstCountdown: 10, nextCountdown: 5, timerSoundAt: 4, showCaptureButton: true)`.
- Top bar as in Python: Back | counter | timer | Capture, stretched 1:2:2:1, 160 px high.
  Below: the preview, **mirrored with `Transform.flip`**, inside the `FlashOverlay`.
- The timer badge is hidden while idle and shows "Time's up!" at 0.
- On capture: flash, bells fade, shutter, `onPhoto`, counter +1, wait 300 ms for the flash,
  then the next 5 s countdown or `onDone`.
- **Fixes over Python:**
  - The countdown starts **only when the camera is ready**, and restarts if it becomes ready
    again.
  - A failed **capture** shows "Oops — let's try that again" and retries after 5 s. A failed
    **save** (`onPhoto` throws) shows "Couldn't save that one" and retries too. Python stalled.
  - **Capture cancels the running countdown**. Python's could fire an extra photo.
  - A camera error stops the countdown and bells, and shows "Camera problem — please ask for
    help".
  - No blocking event loop.
- A new screen is built for each visit, so `initState`/`dispose` are Python's
  `on_enter`/`on_exit`. Dispose stops the countdown and the bells (no fade).
- **Saving is the shell's job** (`onPhoto`), which keeps the screen free of file IO and testable.
- Tests: `test/screens/camera_screen_test.dart` (8): full flow, bells/shutter, waits for ready,
  capture retry, save retry, the Capture button, camera error, Back.
- **Test-hang gotcha (cost two hung runs):**
  - `CameraService.start()` creates its warm-up timer only after `openDevice()` completes.
    **Never `await camera.start()` in a widget test without pumping.** Use a loop that pumps
    until it finishes (the `startCamera` helper in the test).
  - A stuck fake-async await **also ignores `--timeout`**. Run long suites in the background
    and read the log.

### App shell, early (steps 19/22, `lib/app.dart`, `lib/main.dart`)
- **Built early so the user can run the app now.** Step 22 extends it rather than starting it.
- `main()`: `SessionService.inDocuments()`, `SoundService().load()`, `createCamera()`, then
  `runApp(PhotoboothApp(...))`.
- `createCamera()` **always returns a real camera**:
  - macOS gives `MacosCameraService`;
  - iOS gives `PluginCameraService(facing: front)`;
  - everything else gives `PluginCameraService` (Windows; Android and web via the plugin).
    Unsupported platforms report "No camera found".
  - The `FAKE_CAMERA` switch existed briefly and was **removed in step 19**; the
    `FakeCameraService` is now test-only.
- `PhotoboothApp` uses a screen enum (`title`, `camera`, `selection`, `print`) and takes
  `catalog:` (loaded in `main` with `TemplateCatalog.load()`) and a shared `composer:`
  (`CompositeService`). Step 20 changes:
  - Camera done: `session.listPhotos()`, then the selection screen.
  - Selection's `buildPreview` = `compose` + `previewStrip`; the composite is disposed and the
    strip returned.
  - Next stores the `Selection` and goes to `print`.
  - Back to title also calls `composer.clearCache()`.
  - It starts the camera at launch and stops/disposes it with the app.
  - START creates the session (disabled while doing so), then goes to Camera.
  - Back or Start over calls `session.reset()` and returns to Title.
  - `onPhoto` calls `session.savePhoto(bytes, extension)`.
- No placeholders left. **The full guest flow runs:** Title → Camera → Selection → Print →
  (Back to Selection | Start Over → Title). The app takes `printer:`.
- **Bug found by the smoke test and fixed:** the shell's `unawaited(camera.stop())` followed by
  `dispose()` made `stop()` set a disposed `ValueNotifier` at app exit. `CameraService` now
  ignores status changes after `dispose()` (`_disposed` + `_set`), and `start()` after dispose
  does nothing. A regression test is in `camera_service_test.dart`.
- `test/widget_test.dart` is now the shell smoke test (it opens on START).
- `flutter build macos --debug` ✓.

### SelectionScreen (step 20, `lib/screens/selection_screen.dart`)
- `SelectionScreen(photoPaths:, catalog:, buildPreview:, onNext:, onStartOver:, imageFor:)`
  returns a `Selection(photos, template)` through `onNext`.
- **Layout as in Python:**
  - Left: the "Preview" heading over a 480×640 strip box.
  - Right: the photos as 300×225 `SelectableImage` tiles, 2 per row (a `Wrap`, so any count
    works).
  - Bottom (170 px): the swatch row and "Select 2 or all 4 photos" (32 px) on the left, Start
    Over and Next (compact, stacked) on the right.
- **Rules as in Python:**
  - Photos are kept **in tap order**; slot `i` gets `photos[i % n]`.
  - 2 photos use the horizontal frames and 4 use the vertical ones, with the **first frame by
    default**. The chosen frame is kept while the count stays valid.
  - Any other count clears the frame and preview and disables Next.
  - **Next is only enabled once the preview is ready.**
- **Differences:**
  - The **preview stays in memory** as a `ui.Image` from `buildPreview`. Python wrote
    `preview_strip_<n>photos.png` only to hand it to the print screen.
    `SessionService.savePreviewStrip` / `deletePreviewStrips` are **unused for now**.
  - The print screen re-composes from the `Selection`; the shared `CompositeService` cache keeps
    that fast.
  - While the count is invalid, the swatches are **dimmed and inactive** (Python's were tappable
    with no effect). They show the 2-photo family, as Python did.
  - **A newer tap supersedes an in-flight preview** (request counter), so a stale image never
    flashes. Superseded and old images are disposed.
  - A preview failure shows "Couldn't make the preview" and keeps Next disabled.
- Tests: `test/screens/selection_screen_test.dart` (7). They inject memory thumbnails
  (`imageFor`) and a fake `buildPreview` returning `toImageSync` images, so there's no file IO
  or async engine work in widget tests.

### PrintScreen (step 21, `lib/screens/print_screen.dart`)
- `PrintScreen(buildSheet:, printSheet:, onBack:, onStartOver:)`. The screen only drives the
  UI; the shell builds and prints the sheet.
- **Layout as in Python:**
  - "Your photo is ready to be printed!" (40 px).
  - A white panel with a 3 px gold top border, holding the strip box (800×640, the **left
    half** of the sheet via `ClipRect`/`OverflowBox`) and `StepSelector` ("Number of prints",
    starts 2, min 2, step 2, no max).
  - Buttons: Back to Selection | Print Photo | Start Over (regular).
- Print → `printSheet(sheet, prints)` → a "Sent to print" dialog with OK (gold-bordered
  `Dialog`). **Every press prints again**, as in Python.
  - **Step 22g:** this popup is now only the fallback when there's nothing to share. Otherwise
    Print hands over to the share screen via `onPrinted` (see step 22g).
- **Fixes over Python:**
  - The count is **2 for every guest** (screen state; Python kept the last count).
  - **Print is disabled while sending** ("Printing…"), so a double tap doesn't double-print.
  - A printer error shows "Couldn't print — please ask for help". Python's
    `_on_print_clicked` could hit an undefined `output_path`.
  - A sheet build failure shows a message and disables Print.
- **Back to Selection keeps the picks.** `SelectionScreen(initialSelection:)` restores the photos
  and frame and rebuilds the preview, as Python's never-rebuilt screen did.
- `saveAndPrint(...)` (public, in `lib/app.dart`): `composer.encodePng(sheet)` (300 DPI) →
  `session.saveFinalComposite(png)` (new file every press, suffixed if in the same second) →
  `printer.printSheet(png, prints:, jobName: <file name>)`.
- **The app uses `MockPrinterService`** (set in `main.dart`) until a real SELPHY is verified.
- Tests:
  - `test/screens/print_screen_test.dart` (7): layout, count, success dialog, repeat prints,
    disabled while printing, error, sheet failure, buttons.
  - `selection_screen_test.dart` got an `initialSelection` test.
  - **`test/services/print_pipeline_test.dart`** runs the **real** services with no UI: fake
    photos → session → compose → `saveAndPrint` → a 1800×1200 PNG at 300 DPI on disk, plus a
    mock job with 3 copies for 6 prints.

### Kiosk mode + release builds (step 22a, user-requested)
- **`lib/services/kiosk_service.dart`** — `KioskService.enter()` / `exit()`:
  - All platforms keep the screen awake with **`wakelock_plus`** (^1.8; it has SPM support).
  - **macOS/Windows:** `MethodChannel('photobooth/kiosk')` → `setFullScreen(bool)`, handled
    natively.
  - **iOS/Android:** `SystemChrome` immersiveSticky + landscape orientations.
  - Never throws (`_guard` logs).
- **On by default in release builds only:** `KioskService.enabledByDefault` =
  `bool.fromEnvironment('KIOSK', defaultValue: kReleaseMode)`. `main()` calls `enter()` after
  `runApp`. `flutter run` stays windowed; `--dart-define=KIOSK=true|false` overrides.
- **`window_manager` was rejected:** it's CocoaPods-only (no Package.swift), which would break
  the SPM build. Full screen is done natively in the runners instead, a few lines each:
  - `macos/Runner/MainFlutterWindow.swift`: the channel toggles native full screen
    (`toggleFullScreen`, deferred with `DispatchQueue.main.async` so it works at launch). It
    adds `.fullScreenPrimary`. The operator quits with ⌘Q.
  - `windows/runner/flutter_window.{h,cpp}`: the channel switches to a borderless window over
    the whole monitor, and back (Raymond Chen's WS_OVERLAPPEDWINDOW / MONITORINFO approach).
    It saves the style and rect for restoring. The operator exits with Alt+F4.
    **Not compiled yet**; it needs the Windows build PC.
- **iOS `Info.plist`:** landscape-only (iPhone and iPad keys), `UIRequiresFullScreen` = true.
  Use Guided Access for a hard lock.
- Tests: `test/services/kiosk_service_test.dart` (mocked channel, fake wakelock): macOS and
  Windows enter/exit, iOS, failures swallowed, off by default in tests.
- **macOS release build verified:**
  - `flutter build macos --release` gives a **universal binary (x86_64 + arm64)**, ~44 MB.
  - It's **ad-hoc signed (no Team ID)**, so other Macs need a one-time Gatekeeper override
    ("Open Anyway" or `xattr -dr com.apple.quarantine`). Notarization needs a paid account.
  - Zip it with `ditto -c -k --sequesterRsrc --keepParent …` (keeps the signature), giving
    `build/dist/Flutter-Photobooth-macOS.zip` (19 MB).
- **Windows deployment needs the VC++ Redistributable (x64)** on the kiosk, plus the whole
  `Release\` folder.
- The README "Event devices" section has the step-by-step deployment per device.

### App name (user's decision)
- The app name and identifiers are decided: "Flutter Photobooth", `flutter_photobooth`,
  `com.example.flutterPhotobooth`.

### GifService (step 22c, user-requested; NEW, py-photobooth had no GIF)
- `lib/services/gif_service.dart`: `const GifService().create(photoPaths, options:)` returns GIF
  bytes. `SessionService.saveGif(bytes)` writes `animation_YYYYmmdd_HHMMSS.gif` (never
  overwrites). `listPhotos()` ignores `.gif`.
- **Wired into the guest flow in 22d** (below).
- `GifOptions`:
  - `width` 640; height follows the first photo's aspect.
  - `frameDelay` 500 ms, stored in 1/100 s and rounded.
  - `boomerang` false (true plays 1→n then n-1→2).
  - `loop` true.
- **Dependency added: `image` (^4.13, pure Dart, so SPM is unaffected).** Flutter's `dart:ui` can
  decode but **can't encode GIF**. Two stages:
  1. Main isolate, `dart:ui`: shrink-on-decode, then **centre-crop every photo to one frame
     size** (GIF frames must match) with `CompositeService.coverCrop`, giving raw RGBA.
  2. **`Isolate.run`**: `img.GifEncoder` (NeuQuant 256 colours, Floyd–Steinberg dither) via the
     static `encodeGif(...)`, which is pure and testable.
- **`image` GIF gotchas:**
  - `GifEncoder` **always writes the NETSCAPE2.0 loop block**; `repeat: -1` becomes a
    65535-loop count, not "play once". For play-once we **strip the 19-byte block**
    (`withoutLoopExtension`).
  - `decodeGif` reports `frameDuration` in **ms**, while the file stores 1/100 s. The tests
    check both (`rawDelays`).
- Measured on the user's real 4 Mac-camera photos (1280×720): **~1.7 s** to make; ~600 KB normal
  and ~900 KB boomerang (the same time, since only 4 distinct frames are quantised).
- Tests: `test/services/gif_service_test.dart` (6): size/order/timing/loop, boomerang order,
  options (width, speed, play once), mixed photo shapes, empty list, `saveGif` naming and
  listing.

### GIF in the guest flow (step 22d, user's decisions; **timing and saving changed in step 27c**, see "Photo looks")
- **All 4 captured photos** (not the selection), made **in the background as soon as the camera
  finishes**, so it's ready by the print screen (~1.7 s while the guest picks photos).
- App shell (`lib/app.dart`):
  - `_toSelection` starts `_gif = makeAndSaveGif(photos:, session: session.current, gifs:,
    sessions:)`. `_toTitle` clears it.
  - Back to Selection and then Next **reuse the same future**; there's no re-encode.
  - `PhotoboothApp(gifs: const GifService())` is injectable.
- **`makeAndSaveGif(...)`** (public, in `lib/app.dart`) never throws:
  - An encoder failure returns `null`.
  - A save failure still returns the bytes, so the GIF is still shown.
  - **It saves into the session the photos came from**, via the new
    `SessionService.saveGif(gif, session:)`. So if the guest taps Start Over (or the next guest
    starts) before it finishes, the GIF still lands in the right folder.
- **Where it's shown: the share screen since step 22g** (22d put it on the print screen, which
  now only has the strip box, **480×640**, and the prints stepper).
  - A spinner shows until the GIF is ready. Then `Image.memory` (key `guest-gif`) plays it;
    Flutter animates GIFs natively.
  - A `null` result hides the panel. No future (feature off) means no panel.
  - **Printing never waits for the GIF.**
- Tests:
  - GIF panel group, now in `share_screen_test.dart` (step 22g): off, spinner → GIF, failure
    hidden. **Don't use `pumpAndSettle` while the GIF spinner is showing**; it animates
    forever.
  - **`test/services/guest_gif_test.dart`** (4, real files): saved in the guest session, the
    Start-Over race, encoder failure → null, no photos or no session → null.
- **QR code via the Google Drive API: done in step 22g** (below).

### Print hand-off to a separate print server (step 22e, user's decision)
- **Why:** the user wants printing to stay in their separate code (python_parallel_print),
  reused for all platforms. Claude had built Flutter-side printing in step 17 (following its own
  `CLAUDE.md` plan) **without asking. Ask before replacing an existing user system.**
- **Removed:**
  - `SystemPrinterService`, `PrintBackend`, `rotateToPortrait`, `buildPdf`, `distribute`,
    `sheetFormat`, `printers()`.
  - The **`printing` and `pdf` packages**.
  - The macOS `com.apple.security.print` entitlement.
  - (Reverted the same day: a brief change making release builds print via the system queue.)
- **`lib/services/printer_service.dart` now has:**
  - `PrinterService.printSheet(png, prints:, jobName:)`, plus the helpers `copiesFor` and
    `pngSize`.
  - `MockPrinterService` (`jobs`).
  - **`NetworkPrinterService(server:)`**. It uses `dart:io` `HttpClient`, with no new
    dependency.
- **HTTP contract** (also in README → "Printing: a separate print server"):
  `POST {server}/print?copies=<sheets>&name=<job>`, with `Content-Type: image/png` and the sheet
  **as composed (not rotated)**. **Changed 2026-12-05 to the user's real server:** a
  `multipart/form-data` POST to `{server}/print` with fields `file` (the PNG, filename
  `<job>.png`) and `copies` (sheets), i.e. `curl -X POST host/print -F "file=@…" -F "copies=2"`.
  `NetworkPrinterService.formBody` builds it by hand (no `http` dependency, fixed boundary
  string); the test parses the form.
- **Prints = sheets (user's decision, 2026-12-05):** the preview shows the whole sheet, so the
  "Number of prints" stepper starts at **1, min 1, step 1**, and `copies` = prints.
  `PrinterService.copiesFor` (Python's `prints ÷ 2`) was removed. Supersedes the step 21
  stepper (2 / min 2 / step 2) and the "copies = prints / 2" rule in the user flow. A 2xx reply means OK; anything else becomes a
  `PrinterException` carrying the server's text. Timeouts: connect 5 s, whole request 30 s.
  "Not reachable" and "did not answer" messages are specific.
- **Build-time choice** (`lib/app.dart`):
  - `--dart-define=PRINTER=mock` is the **default**.
  - `--dart-define=PRINTER=network --dart-define=PRINT_SERVER=http://host:8765` turns the
    print server on (the default server is `http://localhost:8765`).
  - `createPrinter()` and `printerChoice` live in `lib/app.dart`.
- **Permissions:**
  - macOS `com.apple.security.network.client` in both entitlements (the sandbox blocks
    outgoing connections, even to localhost, without it).
  - iOS `NSAppTransportSecurity/NSAllowsLocalNetworking` (plain HTTP to local addresses) and
    `NSLocalNetworkUsageDescription`.
- **Facts about the Python library** (`python_parallel_print/printer.py`):
  - It splits `num_copies` across printers **within one job** (`copies // n`, extras to
    printer 0, 1, …) but **always starts at printer 0**, so 1-sheet jobs all go to printer 0.
    That's the server's behaviour now, not the app's.
  - It draws the image **at raw pixel size, centred on the printable area, with no scaling**.
    That's a likely cause of "printed slightly outside the boundaries" (if the printable area
    is smaller than 1200×1800). Worth raising when the server is set up.
- Tests: `printer_service_test.dart` (rules, mock, and network against a **real local
  `HttpServer`**: path/query/content-type/bytes, server path prefix, 503 message, not
  reachable, timeout, non-PNG). The pipeline test is unchanged (mock).
- **The server side isn't written yet.** The user's separate code needs a small HTTP wrapper
  around `Printer().print_images(path, copies)`. It doesn't belong in this repo.

### Drive upload + share screen (step 22g, user's decisions)
- **Why a backend:** the app must not ship Google credentials (release builds can be unpacked).
  The user's separate repo **`py-drive-uploader`** (`~/PROJECTS/py-drive-uploader`)
  holds them and uploads for the app. Google auth, deployment and the token live there, not here.
  - Signs in with **OAuth as the user's own account** (`token.json`). A service account can't
    upload to a personal Drive (0 storage quota, verified). The scope is `drive.file`.
  - Contract: `POST /folder?name=<session>` → `{folderId, folderUrl}`;
    `POST /upload?name=<file>&folder=<session>` (raw bytes, `Content-Type`) →
    `{id, name, url, folderId, folderUrl}`; errors `{"error": …}`; optional `X-Api-Key`.
    Folders are find-or-create and shared "anyone with the link", so the same session name
    always gives the same folder.
- **`lib/services/drive_upload_service.dart`:** `DriveUploadService` (interface),
  `NetworkDriveUploadService` (`HttpClient`, same style as `NetworkPrinterService`),
  `DriveUploadException`, `DriveFolder`, `DriveFile`. **No mock in `lib/`** (user's decision):
  off means `null`, and tests use fakes.
- **Build settings (`lib/app.dart`), passed in `lib/main.dart`:**
  - `DRIVE_SERVER` (off when empty) and `DRIVE_API_KEY` → `createDriveUploader()`.
  - `GIF` (default `on`; `GIF=off` → `createGifService()` returns `null`, so no GIF is made,
    saved, shown or uploaded).
  - **`--dart-define`s are compiled in.** A missing `DRIVE_API_KEY` sends no header and the server
    answers 401 ("no X-Api-Key header" in its log). After changing defines, fully restart; hot
    reload doesn't pick them up.
- **App shell:** `_toSelection` starts the GIF and `_driveFolder = _shareSession(session, gif)`.
  That requests the session folder (named after the local `session_YYYYmmdd_HHMMSS` folder) and
  uploads the GIF once it's ready, under its saved `animation_*.gif` name (`makeAndSaveGif`
  returns a `GuestGif` record, `(bytes, file)`, with `file` null if saving failed).
  `_printSheet` uploads each saved `final_composite_*.png`
  as soon as it's saved, **before printing** (`saveAndPrint(onSaved:)`), so a failed print, or a
  print version that can't be made, still uploads (user's decision, 2026-12-20). Uploads never throw or block the guest; failures only `debugPrint`.
- **Flow (user's decisions):** Print → **share screen** (`lib/screens/share_screen.dart`,
  `_Screen.share`) instead of the "Sent to print" popup.
  - Heading: "Sent to print!", or "Couldn't print — please ask for help" in red. **A failed print
    still goes to the share screen.**
  - The GIF (800×450) beside a "Scan for your photos" QR code (`qr_flutter`, 360×360, key
    `drive-qr`). Each panel: no future = no panel, spinner while waiting, hidden on `null`.
  - **Done**, or **60 s after opening** (taps no longer restart it: user's decision, 2026-12-20) → `_toTitle`. `onDone` fires once.
    The seconds left show at the top right, level with the heading (user's request, 2026-12-20;
    `CountdownController`, `Key('time-left')`).
  - The GIF and QR were moved off the print screen. Print hands over via `onPrinted(bool)`, so
    there's **one print per visit** to the print screen.
  - **Nothing to share** (`_gif` and `_driveFolder` both `null`): `onPrinted` is `null`, and the
    print screen keeps Python's popup and reprinting.
- **Dependency added: `qr_flutter` (^4.1, pure Dart).**
- Tests:
  - `share_screen_test.dart` (14): heading both ways, Done once, idle timeout and restart, GIF and
    QR panels, and GIF + QR fitting side by side.
  - `print_screen_test.dart`: `onPrinted(true/false)`, plus the popup group for nothing to share.
  - `QrImageView` keeps its data private, so tests check that the QR is shown, not its URL.
- **Open:**
  - **Android release builds need `android.permission.INTERNET`** in
    `android/app/src/main/AndroidManifest.xml` (only debug adds it). This also affects the
    print server.

### Hand-gesture capture (step 23, in progress)
- **User's decisions:**
  - An **open palm** cuts the countdown short to 3 s.
  - `AUTO_COUNTDOWN=on|off`: when off, the screen waits for a palm. It's forced on whenever
    gestures are unavailable.
  - `GESTURE=on|off` is the feature flag (default on). Off means no model and no frame stream.
  - macOS + iPad first. **Windows is pending the user's research**, because `camera_windows`
    has no frame stream. Any camera service that implements `frames()` gets gestures.
- **23a spike (done):**
  - Dependency added: **`hand_detection` ^4.3.2** (MediaPipe models on LiteRT). It pulls in
    `flutter_litert` and **`opencv_dart`** (native assets).
  - **Builds with SPM, and no Podfile came back.** The first `flutter build macos` took about
    13 min (a one-off OpenCV build). The debug `.app` is 246 MB.
  - API notes:
    - `HandDetector.create(enableGestures: true)`.
    - `detectFromMatBytes(bytes, width:, height:, matType:)` takes raw bytes (BGRA =
      `CV_8UC4`). Strip any `bytesPerRow` padding first.
    - `detectFromCameraImage(cameraImage)` takes the `camera` plugin's frames (iPad).
    - Results: `Hand.gesture?.type == GestureType.openPalm`, with a `confidence`.
    - Inference runs in the package's own background isolate.
    - `dispose()`.
- **Release build (23b):**
  - **`imgcodecs` is excluded from OpenCV** in `pubspec.yaml` (`hooks: user_defines: dartcv4:
    exclude_modules`).
  - Why: with `imgcodecs`, OpenCV's CMake build links whatever image libraries the build machine
    has installed (e.g. a single-architecture JPEG 2000 library from a package manager). One
    that's missing an architecture breaks the universal (x86_64 + arm64) macOS release build.
    Excluding the module keeps the build independent of the machine.
  - The app never decodes image files with OpenCV; it uses `detectFromMatBytes`, not
    `detect(bytes)`, which calls `cv.imdecode`. **Don't call `HandDetector.detect` or
    `detectFromFilepath`**: they'd throw a missing-symbol error.
  - **Release size:** the `.app` grew from 44 MB to **114 MB**, and the zip from 19 MB to
    **48 MB**. A release build from a clean native cache takes about 10–15 min.
  - The dev Mac is Intel. Most LiteRT GPU/NPU accelerators are arm64-only, so **inference is
    CPU-only on Intel Macs**: the worst case for lag.
- **Camera frames (23b):**
  - `PreviewFrame(width, height, bytesPerRow, bytes)` is always BGRA and may have row padding.
    It's named so it doesn't clash with `hand_detection`'s own `CameraFrame`.
  - `CameraService.supportsFrames` and `frames()` (base class). Frames flow only while there's
    a listener **and** the camera is ready. They pause on stop or error and resume when it's
    ready again. Cancel stops the native stream. Start/stop failures are logged, never thrown.
  - Subclasses implement `startFrames(onFrame)` / `stopFrames()`. **`stopFrames` must be safe
    after the device has closed**: `stop()` closes the device first, and the status change
    then stops the stream.
  - macOS: `MacCameraBackend.startFrames/stopFrames` →
    `MethodChannelCameraMacOS.startImageStream/stopImageStream`. The plugin draws frames as a
    32-bit little-endian alpha-first bitmap, which is BGRA in memory (**check the colours on the
    first real run**).
  - iOS: `CameraController(imageFormatGroup: bgra8888)`, then `startImageStream`.
    `PluginCameraService.frameFrom` keeps only single-plane BGRA. `streamsFrames` defaults to
    `Platform.isIOS`, so it's false on Windows.
  - Tests: 5 macOS (lazy start, cancel, wait for ready, restart, failures, cancel after
    dispose) and 3 plugin (`frameFrom`, Windows unsupported, iOS start/stop). 180 tests in
    total.
  - **Not measured yet:** the macOS lag with a real camera. That needs a listener, so it's
    done with the user in 23c/23e.
- **Gesture service (23c, `lib/services/gesture_service.dart`):**
  - `GestureService.palms(frames)` gives a `Stream<PalmEvent>`: `PalmProgress(0..1)` for the
    ring (0 = hide it) and `PalmTriggered()`. Cancelling it cancels `frames`, which stops the
    camera stream.
  - `GestureTuning` holds every threshold (user's decisions):
    - `hold` 1 s; `cooldown` 2 s; `minShare` 0.65 ("most checks": ≥ 2/3 of the checks in the last
      `hold`);
    - `minConfidence` **0.5** (was 0.7; the first real run saw a held palm at 0.53–0.56);
      `minHandHeight` 0.15 of the frame;
    - `minInterval` 150 ms (~6 detections/s); `maxDim` 640.
  - `PalmDebouncer` (pure) is a **rolling window ("most checks", user's decision after the
    first real run)**:
    - A run starts at the first sighting. It triggers once it has lasted `hold`, **and**
      ≥ `minShare` of the checks in the last `hold` saw a palm, **and** there were ≥ 3 checks.
    - Misses don't reset it. A whole window with no palm does.
    - Progress = min(time/hold, share/minShare), capped at 0.99 until the trigger.
    - After a trigger, the palm must be gone for a whole window (so a held hand fires once),
      plus the cooldown, **unless re-armed**.
  - **`palms()` returns a `PalmWatch`** (`events` + `rearm()`). `rearm()` = `PalmDebouncer.reset()`
    (clears the window, the hold, the cooldown and the release rule).
  - **User's decisions after the first real run:**
    - **Re-arm at each new photo.** `CameraScreen` calls `rearm()` whenever it starts a
      countdown (`_startCountdown`, retries) and, with `autoStart` off, when it starts waiting
      after a photo. A guest who keeps a palm up can shorten every photo.
    - ~~Later countdowns stay 5 s.~~ **Superseded 2026-12-19:** every countdown is 10 s, the
      sound starts at 3 s and a palm cuts to 2 s (acting only while more than 2 s are left).
      The palm plays the sound itself only when its countdown is shorter than `timerSoundAt`
      (else the countdown's own tick plays it; never twice). Tests: `camera_screen_test.dart`.
    - **Range: `minHandHeight` stays 0.15 (user's decision, 2026-12-19)** after the user found
      a palm doesn't reach very far: the hand must be 15 % of the picture height.
    - The earlier version reset on 2 consecutive misses (300 ms grace). With borderline
      confidence a steady palm kept restarting and never triggered. `hasOpenPalm(hands)` applies the
    confidence and hand-size filter; it uses the box's vertical extent, because boxes can be
    rotated.
  - `HandDetectionGestureService`:
    - `load()` = `HandDetector.create(enableGestures: true, gestureMinConfidence: 0,
      maxDetections: 4)`.
    - **`gestureMinConfidence` must stay 0.** The package reports any top gesture below it as
      `unknown`. Passing 0.7 hid every palm (they scored 0.5–0.65). `hasOpenPalm` applies our
      own threshold.
    - Each frame goes through `prepareCameraFrame` (BGRA, stride from `bytesPerRow`) and then
      `detectFromCameraFrame(maxDim: 640)`. BGR conversion and downscaling happen in the
      package's isolate.
    - Frames are dropped while busy or within `minInterval`.
    - A failed detection is logged once and counts as no palm.
    - Results that arrive after cancel are ignored.
    - The constructor takes `detect:`, `clock:` and `onDispose:` seams for tests.
  - Tests: `test/services/gesture_service_test.dart` (14), covering the debouncer, the filter,
    frame dropping, the 1 s trigger plus cancel, failure, late results and dispose. 194 tests
    in total.
  - **First real run (macOS, Intel, 1280×720 webcam):**
    - Frames arrive at ~25 fps, with ~6 detections/s.
    - **Bug found: camera_macos frames are ARGB, not BGRA.** The plugin redraws each frame
      into an alpha-first `NSBitmapImageRep`; a Swift check showed a red pixel reads
      `255 255 0 0`. The model saw scrambled colours and almost no hands.
    - Fix: `PreviewFrame.order` (`PixelOrder.bgra` / `.argb`; macOS sets `argb`).
      `toCameraFrame` shifts ARGB one byte to RGBA (one copy) and uses the package's
      `rgba2bgr`. Hands were then found at a score of 0.86–0.98.
    - **Debug builds log a summary every 3 s** (`GestureService: N frames, M detections;
      last frame …; hands: <gesture conf, height, score>`), plus `CameraService: preview
      frames on/off`. That's the first thing to read when gestures don't fire.
- **Camera screen (23d, `lib/screens/camera_screen.dart`):**
  - New params:
    - `palms: Stream<PalmEvent>?` (null = no gestures, which is the old behaviour);
    - `autoStart` (default true; **forced true when `palms` is null**);
    - `gestureCountdown` (3).
  - A palm is ignored while capturing, after the last photo, when the camera isn't ready, or
    when the countdown already has 3 s or less left. Otherwise it **starts or cuts the
    countdown to 3 s**.
  - Bells: a 3 s countdown never reaches tick 4. So a palm plays the bells itself, unless the
    countdown had already passed tick 4 (the bells are already playing).
  - `autoStart: false`:
    - nothing counts down by itself (also after each photo, and after a failed
      capture/save);
    - the centre notice shows "Hold up an open hand ✋ to take a photo", appended to any retry
      notice.
  - **Progress ring** (`Key('palm-ring')`): 160 px, bottom-right of the preview, not
    mirrored. A red circle with a gold `CircularProgressIndicator` and an `Icons.back_hand`.
    Hidden at progress 0. Progress is ignored while a palm can't act.
  - The screen subscribes in `initState` and cancels in `dispose`.
  - Tests: 9 more in `camera_screen_test.dart`. **Stream events arrive in a microtask, so pump
    twice after adding one.**
- **Wiring (23e, `lib/app.dart`, `lib/main.dart`):**
  - `gestureChoice` (`GESTURE`, default on) and `autoCountdownChoice` (`AUTO_COUNTDOWN`,
    default on).
  - `createGestureService(camera, {choice, load})` returns null when:
    - the setting is off (**no model load**);
    - `!camera.supportsFrames` (Windows);
    - the load throws.
    It never throws.
  - `main()` awaits the model load before `runApp`.
  - `PhotoboothApp(gestures:, autoCountdown:)`. **START** makes `_palms` once per
    camera-screen visit (`gestures.palms(camera.frames())`, guarded by `supportsFrames`).
    Leaving the screen clears it. App dispose disposes the service.
  - Tests: `test/app_gestures_test.dart` (8): flags, null cases, frames only while the camera
    screen is open, `AUTO_COUNTDOWN=off` through the shell, dispose.
  - **Shell tests that tap START need real IO:** loop `runAsync(short delay)` + `pump` until
    the camera screen shows (`createSession` does several file steps).
  - 211 tests in total.
- **Side effects:**
  - Captures and sharpness are unaffected: photos still come from `takePicture()`.
  - **Lag risk on macOS:** `camera_macos` streams every full-resolution frame (~8 MB at 30 fps)
    over a channel and copies it on the UI isolate. Measure this in 23b with `--profile`. The
    fallback is a native downscaled 5 fps frame tap in the runner.

### Camera selection (after step 23, user's decisions)
- Before this, every platform opened **device index 0** and nothing showed or logged which one.
- **`CameraChoice.pick(devices, config)`** (`camera_service.dart`, pure) applies these rules in
  order:
  1. `CameraConfig.name` (`--dart-define=CAMERA_NAME=…`, case-insensitive substring);
  2. `CameraConfig.index` (now nullable; kept for tests);
  3. **the first external camera** (user: "external camera with priority");
  4. `facing` (iPad: front), else the first built-in camera;
  5. **ignored devices as a last resort.** Ignored means the name contains "imaging edge" or
     "virtual" (user: "ignore Imaging Edge"). They stay selectable by `CAMERA_NAME`.
  6. 0.
- `CameraKind` comes from the name: built-in names contain "built-in", "facetime",
  "integrated" or "internal". On iPad the plugin's lens direction wins (front/back = built-in,
  `external` = external).
- **`camera_windows` reports every camera as `front`**, so on Windows the lens direction is
  ignored (`trustLensDirection` = `!Platform.isWindows`) and names decide.
- macOS: `MacCameraBackend.listVideoDevices()` returns `(id, name)`, with the name from
  `CameraMacOSDevice.localizedName`.
- `CameraService.reportChoice` logs one line (`Camera: 0 … [external] · … → using N <name>`,
  also in release) and sets `deviceName`. **Debug builds** show it as a caption at the top
  left of the camera screen (`Key('camera-name')`).
- Tests: `test/services/camera_choice_test.dart`, plus the macOS/plugin service tests (sample
  lists, a USB webcam, a `CAMERA_NAME` override of an ignored camera, Windows names, iPad USB-C) and the caption
  test.
- **OpenCV build cache:** `hooks_runner` keys each cached native build on the
  **`PATH`, `HOME` and `TMPDIR`** values (`.dart_tool/hooks_runner/dartcv4/*/dependencies.dependencies_hash_file.json`;
  the full command with its env is at the top of each entry's `stdout.txt`).
  - Each build type has its own entry (macOS debug, release, per architecture). An env
    change rebuilds that entry from source: 10–15 min. `flutter test` doesn't wait on it
    (the full suite ran in ~25 s right after a `PATH` change); the rebuilds hit `run`/`build`.
  - Checked on 2026-12-01: `HOME`/`TMPDIR` matched everywhere, but **`PATH` differed between
    the user's terminals (Warp, VS Code), Claude's shell and Xcode** (the macOS app build runs
    the hook inside Xcode, which prepends its own folders to flutter's `PATH`). So builds
    rebuilt OpenCV whenever flutter ran from a different place.
  - **Fix: `tool/flutter.sh`** passes a fixed `PATH` (the flutter folder, `/opt/homebrew/bin`
    if present, `/usr/local/bin` for CMake, the system folders) and `getconf
    DARWIN_USER_TEMP_DIR` as `TMPDIR`. Xcode's prefix is constant, so app builds are stable too.
    MacPorts (`/opt/local`) is left out on purpose.
  - Editors that launch flutter themselves (VS Code's run button) bypass the script and can
    still trigger a rebuild.
- **Prebuilt OpenCV in the repo (2026-12-05, user's request: "link the finished build").**
  - `third_party/opencv-dartcv-4.12.0/` holds OpenCV 4.12.0 `core` + `imgproc` static libs for
    `macos-x64` and `macos-arm64` (36 MB), copied from finished hook builds, plus a wrapper
    `OpenCVConfig.cmake` that picks one by `CMAKE_OSX_ARCHITECTURES`. Its README explains how to
    refresh it.
  - `pubspec.yaml` → `hooks.user_defines.dartcv4.macos.opencv_dir` can point there (**commented out in the
    repo**, since the path is per machine); the hook then only
    compiles dartcv's small wrapper: **a cache miss now costs ~1 min, not 10–15**.
  - **The path must be absolute**: dartcv4 passes it to CMake unchanged, and `find_package`
    ignores a relative `OpenCV_DIR` (tested). On another Mac or checkout, change it or delete the
    `macos:` block. Windows/iPad/Android are unaffected (key is per OS).
  - `OpenCVModules-release.cmake` had file checks removed for libs never built (libwebp, libpng,
    protobuf, quirc).
  - **Changing user_defines does not change the hooks cache id.** An entry left over from a
    from-source build keeps its CMake cache and finds its own stale `install/` OpenCV. Delete
    `.dart_tool/hooks_runner/{dartcv4,shared/dartcv4/build}/<id>` after switching.

### Cuter "three trees" UI (step 24, user-requested)
- **Why:** the event theme is "three trees", and the user wanted the UI cuter. The frames are
  unchanged; this covers the UI only.
- **Process:**
  - Palettes and button ideas were compared on a private page
    (https://claude.ai/artifact/UyeWMb2etuyeZknDAvx7Pp).
  - The user chose **red, gold and green** and **hand-drawn button art**, and **draws the
    artwork themselves**. Missing art uses placeholders (the old widgets in the new colours).
- **Colours (`lib/theme/app_theme.dart`, `lib/theme/oklch.dart`):**
  - Chosen in OKLCH, as the user asked. `oklch(l, c, h)` converts like CSS and lowers chroma to
    fit sRGB.
  - `AppColors` stay `const` hex (widgets use them in const constructors).
    `test/theme/app_theme_test.dart` pins each one to its OKLCH value. Hover and pressed shades
    change only L. Added `AppColors.pine` (removed 2026-12-18).
- **Font:** `AppFonts.display = 'DynaPuff'` (bundled variable font), with no fallback. Variable
  fonts ignore `fontWeight`, so `AppText`'s base style sets `FontVariation('wght', 700)`.
- **Artwork (`assets/ui/buttons/`, registered in `pubspec.yaml`):**
  - The user exports PNGs on a 2388×1668 iPad canvas. **Claude trims the empty transparent
    border** and scales to ~2× the on-screen size. Without trimming, Flutter lays out the whole
    canvas: the art shows small and off-centre, and the invisible margin catches taps.
  - Trimmed with stdlib Python (no PIL on this Mac) to find the alpha bounding box, then
    `sips --cropOffset y x -c h w` and `sips -Z`. Originals are kept outside the repo.
  - No built-in button art is left (`timer_tree.png` was removed on 2026-12-22; without a
    theme's `timer.png` the countdown is the same big outlined seconds on their own).
- **START** replaced `DecorativeButton` on the title screen. Today it is `StartButton`
  (`lib/widgets/start_button.dart`): the code-drawn red ribbon (`RibbonPainter`: notched tails,
  gold inset outline), bottom-centre, 80 px from the bottom; hover 1.03, pressed 0.95 with a
  darker ribbon, disabled 50 %. A theme can replace it with its own picture (see "START from
  the theme").
  - `DecorativeButton` was kept unused until 2026-12-22, then removed with its tests (user's decision).
- **`CameraTimer` (`lib/widgets/camera_timer.dart`; `TreeTimer` until 2026-12-22)** replaces the circle timer on the camera screen. **No "Time's up!" since 2026-12-22 (user's decision):** at 0 the timer hides while the photo is taken; the circle/pill timer badge was removed, `BadgeLabel` is the photo counter only.
  - The tree is **220 high** (user: 160 was too small) in an `OverflowBox`, so it overhangs
    the 160 px top bar into the margin above and the gap below; the preview doesn't move.
    The seconds are written big across the branches (0.5 × the height, cream, thick dark
    outline, slightly fattened for thin pack fonts), so they don't depend on the theme's colours.
    Until 2026-12-20 they sat in a small red, gold-ringed circle (user: more prominent).
  - The number pops (1.25 → 1, 300 ms, `easeOutBack`) on each tick.
  - "Time's up!" still uses `BadgeLabel.timer(seconds: null)`.
- **Backgrounds:** the camera, selection, print and share screens now use
  `AppBackgrounds.transparent` (gold line art with the church logo; user's request). Python left
  them plain white. The title screen keeps `AppBackgrounds.solid`.
  **Removed again on 2026-12-05 (user's request):**
  those four screens are plain warm white (`AppColors.background`) again. `AppBackgrounds.transparent`
  and its PNGs are kept, unused, in case it comes back (one line per screen:
  `background: AppBackgrounds.transparent`).
- **Counter and stepper art (2026-12-05; built-in art removed later, now from theme packs
  only):** with a pack's art,
  - **stepper −/+** are 84×100 (`stepper.png` 252×300), the symbol at `symbolCentre`
    (`Alignment(0, 0.16)`); hover 1.06 / pressed 0.92, disabled 40 %;
  - the **print-count box** is 169×130 (`counter.png` 1089×839), the number written across it
    in `AppText.onArt` (cream, dark brown outline);
  - the **photo counter** (`BadgeLabel.counter`, `BadgeShape.counter`, `counterArtSize`
    260×200) shows "Photos" over "N / 4" and overhangs the 160 px top bar (`OverflowBox`), like
    the timer tree.
  - **Stepper art growing on hover was clipped** (user saw the bauble cut, 2026-12-19): a
    `ButtonStyle.backgroundBuilder` makes buttons default to `Clip.antiAlias`;
    `_StepButton` passes `clipBehavior: Clip.none`.
  - A hand-drawn regular button was tried and reverted the same day: `ThemedButton` is the
    red/gold rounded button (step 4 + step 24 colours).
- **Not checked on screen yet:** the art's size and placement, and DynaPuff at each text size
  (e.g. "Photos: 4 / 4" in the counter). Check with `tool/flutter.sh run -d macos`.

### Flexible frame templates (step 25, user-requested)
- **Why:** the user has new designs ("OCC Christmas Strips", 7 of them) with different slot
  positions, and wants to switch frames in and out without code changes.
- **User's decisions:**
  - **Strips only.** Every frame is a 4×6 sheet cut into 2 strips; printing (copies = prints ÷ 2)
    and the stepper (2, step 2) are unchanged. A "full 4×6 sheet" kind was proposed and dropped.
  - **The designer exports at 1200×1800, 300 DPI.** The fixed 4×6 @ 300 DPI rule stays; frames
    of any other size are rejected. (The first exports were 1066×1600 @ 267 DPI.)
  - **Show the whole sheet as the preview for the new frames.** Their left and right strips have
    different artwork. Old frames keep the left half.
  - **No swatch images for new frames yet**: they show the plain colour circle.
  - **The user moves frames in and out of `assets/templates/` by hand.**
  - Hint text with only 4-photo frames: **"Select the print order of the 4 photos"** (user's
    wording).
- **`lib/config/templates.dart`:**
  - `FrameLayout` is a class now, not an enum. `grid2x2` / `strip2x4` are `static const` (the
    pinned Python tables), listed in `FrameLayout.legacy`; `isLegacy` checks identity.
    `displayText` and the static `forSelectionCount` were dropped.
  - JSON sidecar `<frame name>.json`: `{"photos": n, "slots": [[x,y,w,h], …], "preview":
    "full"|"half"}` (preview optional, default full). `FrameLayout.fromJson(json, size:,
    source:)` validates (object, int photos 1..slots, int slots inside the frame, preview value)
    and throws `FormatException` naming the file.
  - `TemplateCatalog.load()` lists `.png`/`.jpg`/`.jpeg` (and ignores `.json`). With a JSON the
    image must be 1200×1800 or 1800×1200; without one, the Python filename rule and size apply.
    All errors are `StateError`s naming the file.
  - `catalog.selectionCounts` (sorted distinct photo counts). `forSelectionCount` uses
    `layout.photosToSelect`.
  - `FrameTemplate.swatchAsset` is **nullable** (null for JSON frames, so `occ_strips_01` doesn't
    pick up the old `swatch_vertical_01.png`); `FrameSwatch.swatch` is nullable to match.
    `designNumber` is 0 when the name has no trailing number; `FrameTemplate.name` = file name
    without extension (used in the swatch's semantics label then).
- **Preview:** `FrameLayout.previewFull`. The shell's `_buildPreview` returns the composite
  itself when it's set; `PrintScreen(previewFull:)` then shows the whole sheet
  (`RawImage(fit: contain)`, key `print-preview`) instead of the left-half crop. The selection
  screen already contain-fits any preview.
- **Selection screen:** the hint comes from `selectionHint(counts)` (top-level, tested): one
  count *n* → "Select the print order of the *n* photos"; several → "Select 2 or all 4 photos".
  While the count is invalid, the dimmed swatch row shows the **smallest available count's**
  frames (it was hard-coded to 2, which is empty with only 4-photo frames).
- **Slot finder: `tool/find_slots/`**, its **own Dart package** (only `image`). `dart run` in the
  app package would run the native build hooks and start a 10–15 min OpenCV build (it did, and
  was stopped). Usage: `cd tool/find_slots && dart run find_slots <frame> > <frame>.json`. It
  finds near-white (≥240) column bands, then white rows across each band, then exact edges.
  Checked: it reproduces the Python tables exactly on `photo_frame_vertical_01` and
  `photo_frame_horizontal_02`; on the new 1200×1800 designs it finds 8 windows of ~509×341
  (x 45 / 645, y 86 / 459 / 832 / 1205).
- **Installed frames (user's decision):** the 7 designer exports, under the designer's names
  (`assets/templates/OCC-Christmas-Strips-N-<name>-margin5px.jpg`; design 7 ends `-margin.jpg`),
  1200×1800 (their DPI tag says 267; harmless, output is always 300 DPI). Each has a `.json` from
  `find_slots` (8 windows, ~508×342; design 7's are 505 wide). The names have no trailing number,
  so `designNumber` is 0 and swatch labels use the file name. Default frame = design 1 (path order).
  - **Without the JSON these would load silently as the legacy strip** (they're 1200×1800, so
    the size check passes) and photos would miss the windows. Always add the JSON.
  - The earlier staged set in `~/Downloads/designs/app_ready/` was measured on older exports:
    don't use it.
- **The 12 old `photo_frame_*.png` frames were moved out** to `~/Downloads/designs/old_templates/`
  (user: "remove them but put in a temp folder first"); they're also in git history. Moving them
  back works with no code change (legacy rule). With only 4-photo frames, guests can't pick 2
  photos any more and the hint reads "Select the print order of the 4 photos".
  `assets/swatches/` was **kept** (tiny; `selectable_image_test.dart` uses it, and the old frames
  need it if restored).
- Tests: 263 in total. **Tests no longer depend on the installed artwork**, except one group:
  - `test/support/fake_bundle.dart`: `FakeBundle` (manifest + files), `frameImage()` (solid
    PNG/JPG via `image`), and `legacyFrameBundle()` (synthetic `photo_frame_horizontal_01` /
    `vertical_01`). `composite_service_test.dart` and `print_pipeline_test.dart` load the catalog
    and `CompositeService(bundle:)` from it, so the pinned Python layouts stay tested.
  - `templates_test.dart` "installed frames" group checks what's in `assets/templates/`: 7 frames,
    sorted, each with a JSON, non-legacy, 4 photos, 1200×1800, 8 slots, full preview, no swatch;
    counts `[4]`. **Update its numbers when frames are swapped.**
  - Also: JSON parsing, preview, JPG, mixed catalog, every error (FakeBundle);
    `selection_screen_test.dart`: the 4-only hint, swatches while invalid, selecting each JSON
    frame, `selectionHint`; `print_screen_test.dart`: half vs whole sheet;
    `composite_service_test.dart`: a JSON layout composes into its own slots.
- **Slots hand-tuned (2026-12-05, user's request):** in every frame's JSON, slot 1 starts at
  **[41, 84]** and every slot grew by the same amount up/left (top-left moved by slot 1's shift,
  bottom-right kept), so photos cover the white window edges. **Don't regenerate these JSONs
  with `find_slots`**: it would undo this.
- **Not run on screen yet** with the new frames installed: check that the longer hint fits at
  DynaPuff 32 px, and that photos sit in the windows.

### Theme packs + admin screen (step 26, done)
- **Why (user's decisions, 2026-12-09):** re-theme an event without code. Everything
  event-specific lives in **one folder per theme** (`<documents>/photobooth_themes/<pack>/`:
  `theme.json` colours, `background.png`, `frames/`, `buttons/` at exact pixel sizes,
  `sounds/`). Every file optional, missing → built-in. An admin switches packs behind a
  **6-digit PIN** (hold the title screen's top-left corner 3 s). Frames without a JSON get
  slots auto-detected (the `find_slots` code moves into `lib/`) and must be confirmed. The
  choice persists in `photobooth_settings.json`.
- **26a — runtime palette (`lib/theme/app_palette.dart`):**
  - **2026-12-18: `pine` removed everywhere** (`AppColors`, `AppPalette`, `fromBase`,
    `theme.json`, "New theme from built-in"): no widget ever used it. The user removed it from
    their packs; a leftover `"pine"` key is simply not read.
  - `AppPalette(red, redHover, redPressed, gold, pine, background)`; `AppPalette.christmas` =
    the `AppColors` consts; `AppPalette.fromBase(red, gold, pine, background)` derives
    hover/pressed by moving OKLCH lightness +0.06 / −0.07 (`toOklch`, new in
    `lib/theme/oklch.dart`, inverts `oklch`).
  - `PaletteScope` (InheritedWidget) sits above `MaterialApp` in the shell
    (`PhotoboothApp(palette:)`, default christmas). **Widgets read `AppPalette.of(context)`,
    never `AppColors.red/gold/pine/background`**; without a scope (single-widget tests) it
    returns christmas, so old tests need no wrapper.
  - Gold text: `palette.text.heading/label/button/counter/decorativeButton/stepperValue`
    (= `AppText.*` recoloured, cached per palette). `AppText` stays the size/font source.
  - Not themeable (stay in `AppColors`/`AppText`): flash white, `disabledFill`, the white
    stepper glyphs, the text on counter art.
  - `AppTheme.light` was removed; it's `palette.theme` now.
  - Painters take their colours as fields (`RibbonPainter(fill:, outline:)`).
  - Tests: `test/theme/app_palette_test.dart` (round trip, derived shades, scope, widgets
    recolour, switching palettes repaints the START ribbon).
- **26b — theme packs (`lib/config/theme_pack.dart`, `lib/theme/theme_art.dart`):**
  - `ThemeLibrary(root)` / `.inDocuments()` (`<documents>/photobooth_themes/`, created).
    `list()` (folders, sorted, hidden skipped, name from `theme.json`), `load(id)` →
    `LoadedTheme` (id, name, palette, art, catalog, timerSound, shutterSound, **warnings**),
    `loadBuiltIn()`. Null/empty id = built-in; a missing pack or an id with `/` `\` = built-in +
    warning. **Nothing in a pack throws**: every problem is a warning and that item falls back.
  - `theme.json`: `name`, `colours` (or `colors`) `red/gold/background` as `#RRGGBB` (`pine`
    until 2026-12-18)
    (`parseHex`). Shades are derived only when red is given; otherwise the exact built-in
    shades are kept.
  - **Art = `ThemeArt` (title background + `start/timer/counter/stepper` ImageProviders) in a
    `ThemeArtScope`** next to `PaletteScope` (`PhotoboothApp(art:)`); widgets use
    `ThemeArt.of(context)`. The asset constants moved from the widgets to `ThemeArt.*Asset`.
    Pack buttons must be exactly `ThemeArt.sizes` (the built-in sizes; header-only check with
    `ui.ImageDescriptor`, `ThemeLibrary.imageSize`), else warning + built-in.
  - Backgrounds: `background.{png,jpg,jpeg}` + optional `background_4x3.*`, each a
    `BackgroundVariant.file(path, ratio)` with the ratio read from the header.
    `BackgroundVariant.asset` is nullable now; use `.image`.
  - **Frames:** `FrameFiles` (`BundleFrameFiles`, `DirectoryFrameFiles`) in `templates.dart`.
    `TemplateCatalog.load(bundle)` = `loadFrom(BundleFrameFiles(bundle))` (unchanged: throws).
    Packs use `loadFrom(dir, requireJson: true, onSkip: warnings.add)`: **no JSON → skipped**,
    never the filename rule. No usable pack frame → built-in frames + warning.
    `FrameTemplate.files` (null = bundle) tells `CompositeService` where to read the frame;
    `asset` is the full file path for pack frames (also the cache key). `name` splits on `/`
    and `\`.
  - Sounds: `sounds/timer|shutter.{wav,mp3,m4a}`. `SoundService.load(timer:, shutter:)` takes
    asset paths or files (`DeviceFileSource`), disposes earlier sounds (so it can reload on a
    theme switch) and **falls back to the built-in sound** if a file fails.
  - **For now the theme is chosen with `--dart-define=THEME=<folder>`** (`themeChoice`), until
    the settings + admin screen (26c–e). `main` logs `Theme: <name>, N frames, loaded in N ms`
    and each warning.
  - Tests (26b): `test/config/theme_pack_test.dart` (18: built-in, missing pack, list, colours,
    hex, art sizes, backgrounds, frames skip/fallback/compose-from-file, sounds), a sound
    fallback test, a title-screen theme background test.
- **26c — settings (`lib/services/settings_service.dart`):**
  - `<documents>/photobooth_settings.json`: `{"theme": "<pack id>", "pin": {"salt", "sha256"}}`.
    Missing/broken file → defaults (built-in theme, build-time PIN), logged. Unknown keys are
    kept. Saves are atomic (write `.tmp`, then rename).
  - `activeTheme` / `setActiveTheme(id|null)`. `main` uses `THEME` (dart-define) if set, else
    the saved theme.
  - PIN: 6 digits (`isValidPin`). Default from `--dart-define=ADMIN_PIN` (`adminPinChoice` in
    `app.dart`), **`000000` if missing or invalid**. `changePin` stores a salted SHA-256
    (**dependency added: `crypto` ^3.0.6**, already transitive; pure Dart). A 6-digit PIN's hash
    is trivially brute-forced by anyone who can read the file: the hash only keeps the PIN out
    of plain sight.
  - `checkPin` → `PinAccepted` / `PinRejected(triesLeft)` / `PinLocked(remaining)`. 5 wrong in a
    row → 60 s lock (in memory; a right PIN resets the count). `clock:` / `random:` seams.
  - Not yet passed to `PhotoboothApp` (26e).
  - Tests: `test/services/settings_service_test.dart` (11).
- **26d — admin screen (`lib/screens/admin_screen.dart`, `lib/widgets/pin_pad.dart`,
  `lib/config/slot_finder.dart`):**
  - **Slot finder moved into `lib/`** (pure Dart, `image` package): `findSlots`,
    `detectSlotsSync`, `detectSlots` (`Isolate.run`), `slotsJson`. `tool/find_slots` now
    imports that file by relative path (`// ignore: avoid_relative_lib_imports`), so there's one
    copy; the tool still runs standalone (checked on OCC frame 1).
  - `FrameLayout.withBleed(px)` (grows slots, clamped to the frame), `FrameTemplate.withLayout`
    (**both removed 2026-12-17 with edge bleed**, see "Print versions of frames").
    `TemplateCatalog.loadFrom(onSkip:)` now gets `(path, problem)`.
  - `theme_pack.dart`: `FrameOptions` (`theme.json` → `"frames": {"hidden": [...], "default":
    name, "bleed": {name: px}}`, 0–100 px; names = file name without extension), applied in
    `load` (hidden dropped, default first, bleed). All frames off → built-in frames + warning.
    Admin helpers: `frames(id)` → `PackFrame`s (every image: template or problem, hasJson, on,
    isDefault, bleed; template slots are **before** bleed), `frameOptions`, `saveFrameOptions`
    (keeps other keys; refuses to overwrite a broken `theme.json`), `saveSlots(imagePath,
    photos, slots)`, `createFromBuiltIn(name)` (slugged unique folder: frames + JSON —
    **written from the layout for py-photobooth frames, which have none** — background(s),
    buttons, sounds, christmas colours). Writes are atomic. `_packDir` refuses ids with
    separators or a leading dot.
  - `PinPad` (6 dots, never digits; 3×4 keypad; number keys/Backspace/Escape) and
    `showPinPad(context, title, onSubmit)` (onSubmit returns an error string or null).
    `askAdminPin(context, settings)` maps `PinCheck` to messages ("Wrong PIN — N tries left",
    "Too many tries — wait N s").
  - `AdminScreen(library, settings, theme, onApply, onClose, onOpenFolder?, detect, imageFor)`:
    plain Material layout (not the 1920×1080 canvas). Theme list (built-in + packs, thumbnails,
    In use / Use), current warnings, Reload, New theme from built-in, Open themes folder (hidden
    when `onOpenFolder` is null), folder path. Frames card (pack only): thumbnail, status, bleed
    −/+ (0–20), star = first choice, on/off switch, "Slots" (view with bleed / Find again) or
    "Find photo windows" → dialog with numbered outlines (`SlotPainter`), photo count −/+,
    Save slots (rejects non-4×6 sizes). Admin PIN card (warns while the built-in PIN is in use).
    Every change saves, reloads the theme and calls `onApply`.
  - Tests: `slot_finder_test.dart` (6, incl. JPG noise and withBleed), `pin_pad_test.dart` (5),
    `admin_screen_test.dart` (7), more in `theme_pack_test.dart`. **Admin tests do real file
    IO: wait with `pumpUntil` (runAsync loops), and never `pumpAndSettle` while the busy bar
    shows** (it animates until the IO finishes).
- **26e — wiring:**
  - `TitleScreen(onAdmin:)`: an invisible 200×200 `AdminCorner` (`Key('admin-corner')`) in the
    **screen's** top-left corner (a `Stack` over the `DesignCanvas`, so it's the real corner on
    any screen shape). No corner when null.
    - **First version (`LongPressGestureRecognizer`, 3 s) didn't work for the user on the Mac**
      (no feedback; cause not pinned down: trackpad-kind events never start a long press, and a
      hot reload doesn't re-run `main`, so no themes reach the shell). Replaced by raw
      `Listener` events + a `Timer(3 s)` from the press: any pointer kind, wobbles inside the
      corner are fine, leaving it or lifting cancels. A white ring fills from 0.5 s
      (`Key('admin-corner-ring')`); debug builds log `Admin corner: press started / released
      early / left the corner / held 3 s → admin`.
  - Shell (`lib/app.dart`): `PhotoboothApp(themes:, settings:, theme:, kiosk:, openFolder:)`;
    the admin corner exists only when themes + settings + theme are given. `_Screen.admin`;
    `navigatorKey` so the shell can show the PIN dialog. The look lives in state (`_catalog`,
    `_palette`, `_art`, `_theme`); `_applyTheme` reloads the sounds
    (`SoundService.load(bells:, shutter:)`), clears the composite cache and swaps the scopes.
  - `KioskService.openFolder(dir)` / `canOpenFolders` (macOS, Windows) and
    `setPointerVisible(bool)`: the shell shows the pointer while the PIN pad/admin is open,
    only when kiosk mode is on (`kiosk:` is null otherwise).
  - Native `openFolder` on the `photobooth/kiosk` channel: macOS `NSWorkspace.shared.open`
    (**macOS debug build ✓**); Windows `ShellExecuteW(…, L"explore", …)` with a UTF-8 → UTF-16
    conversion (`<shellapi.h>`; **not compiled yet**, needs the Windows PC).
  - iOS `Info.plist`: `UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace` (Files app
    and Finder access to Documents, sessions included).
  - `main`: settings → theme (THEME override) → sounds → `PhotoboothApp(...)`; one
    `KioskService` for kiosk mode and folders.
  - Tests: `test/app_admin_test.dart` (3: corner → PIN → admin → Use → colours + pack bells →
    Close; cancel; no corner without themes), title-corner tests (3 s yes, 2 s no), kiosk
    `openFolder`/pointer tests.
- **Bug found on screen and fixed:** "New theme from built-in" showed the red error screen
  (`TextEditingController was used after being disposed`, then `'_dependents.isEmpty'`): the
  name dialog's controller was disposed when `showDialog` returned, while the field was still
  in the closing animation. The dialog is now `_NameDialog`, which owns and disposes its
  controller. **Never dispose a dialog's controller in `showDialog(...).whenComplete`.** Test:
  "New theme from built-in" in `admin_screen_test.dart` (pumps through the close animation).
- **Bug found on screen and fixed:** a pack image replaced under the same name (e.g. a new
  `background.png`) kept showing the old picture after Reload: Flutter's image cache keys
  `FileImage` by path. `forgetCachedImages()` (`admin_screen.dart`) clears the cache when the
  admin screen opens and on every Use/Reload. Test: "Reload forgets cached images".
- **Pack font (user's decision, 2026-12-09):** `font.ttf` / `font.otf` in the pack root
  replaces DynaPuff on the guest screens; **the admin screen uses the system font**
  (`AppPalette.systemFontTheme`: `AdminScreen` is a StatelessWidget that puts the `Theme`
  **above** its stateful body `_AdminBody`. The first version put it inside the state's
  `build`, so `Theme.of(context)` with the state's context (section titles) and its
  `showDialog`s still got the pack font) and **the PIN pad the
  built-in font** (`palette.withFont(null)`), so a pack font can't make them unreadable.
  - The font travels in the palette: `AppPalette.fontFamily` (null = `AppFonts.display`),
    `withFont`, `font`; `palette.text.*` (now also `stepperButton`, `onArt(size)`) and
    `palette.theme` use it, and it's part of `==`, so `PaletteScope` rebuilds on a font change.
    **Widgets must use `palette.text.*`, not `AppText.*`, or they miss the pack font.**
  - `ThemeLibrary._font` checks the magic bytes (`looksLikeFont`: `OTTO`, `true`, `ttcf`,
    `00 01 00 00`; the engine skips bad font data silently), then registers it with
    `FontLoader` under a **new family name on every load** (`PhotoboothPackFontN`): the engine
    can't unload or replace a font, so a replaced `font.ttf` + Reload needs a fresh name. Each
    load keeps the font in memory until the app quits (acceptable for admin reloads).
    `ThemeLibrary(loadFont:)` is the test seam. Not copied by "New theme from built-in".
  - Tests: `theme_pack_test.dart` font group (6), `app_palette_test.dart` (font styles, system
    theme, widgets take the font), `admin_screen_test.dart` (admin text not in the pack font).
- **Admin colours fixed too (2026-12-18, user's decision):** the admin screen followed the
  pack's `red` (title bar, and Material 3 `ColorScheme.fromSeed` tints everything from it), so a
  light pack red made the white title unreadable. `AdminScreen` now wraps its body in
  `PaletteScope(palette: AppPalette.christmas)` + `Theme(AppPalette.christmas.systemFontTheme)`.
  **`PaletteScope` is an `InheritedTheme`** (`wrap`), so dialogs opened from the admin screen
  (Change PIN, slots, New theme) keep the fixed palette. The guest screens use the pack's
  colours. **The admin PIN pad too (user's request, same day):** `showPinPad` wraps its dialog
  in `PaletteScope(AppPalette.christmas)` (it already used the built-in font), so the corner
  PIN can't be made unreadable either. Test: `pin_pad_test.dart` "keeps the built-in colours". Tests: `admin_screen_test.dart` ("keeps
  the built-in colours with any pack"), `app_admin_test.dart` (reads the shell's outermost
  scope).
- **Not checked on screen yet:** the whole admin flow on the Mac and iPad, Finder opening from
  the sandboxed app, and a real pack's art/background/sound.

### Photo looks (step 27, done)
- **User's decisions (2026-12-10):** colour looks only (no overlay art), built-in presets only,
  one look for the whole session for now (per-photo later), a **separate Look screen between
  the camera and selection** so the GIF can be made with the look, an **admin on/off switch**
  (default from `--dart-define=FILTERS=on|off`), and a Back button from selection to the Look
  screen. The GIF is encoded per look and **saved + uploaded once, at Print**, so only the final
  look's GIF lands on disk/Drive.
- **27a — done:** `lib/config/photo_filters.dart`: `PhotoFilter(id, label, matrix)` with
  `colorFilter`, `byId`, and `presets` = Original, Black & White, Film, Slide Film, Sepia, Warm,
  Cool, Vintage. Built from small matrix helpers (saturation, contrast, gain/offset, mix, chain).
  Film = saturation 0.95 → contrast 0.9 → warm-highlight/cool-shadow gain + offset (lifted
  blacks), plus grain (`FilmGrain`).
  - `CompositeService.compose(..., filters: Map<path, PhotoFilter>)`: the look goes on the
    **photo** paint only; the frame and background never change. Keyed by path, so per-photo is
    a UI-only change later. The decoded-photo cache is unaffected.
  - `GifService.create(..., filter:)`: the look goes on the crop paint before RGBA extraction.
  - Tests: `test/config/photo_filters_test.dart`, a "colour looks" group in
    `composite_service_test.dart`, and a GIF test.
- **27b — done:** `lib/screens/filter_screen.dart`: `FilterScreen(photoPaths:, onNext(PhotoFilter),
  onStartOver, initial:, filters:, imageFor:)` on the design canvas. "Pick your look" (40 px), the
  photos 2×2 at 560×315 each through the current look (`ColorFiltered`, instant), then a row
  of 150×112 look tiles (the first photo through each look, 12 px radius, 5 px gold ring when
  chosen, label 22 px scaled down to fit) and Start Over / Next (compact). Every image is
  decoded at 640 wide, so the grid and the tiles share one decode per photo. Tiles have
  semantics `Look <label>` and keys `look-<id>`; the photos `look-photo-<path>`.
  Tests: `test/screens/filter_screen_test.dart` (5).
- **27c — done (shell wiring):**
  - Flow: camera `onDone` → `_afterCamera` (list photos, make `GuestGifs`, start the Drive
    folder) → `_Screen.look` (`FilterScreen`) when `PhotoboothApp(filters:)` is on, else straight
    to selection with Original. `_chooseLook(look)` starts that look's GIF encode, then selection.
    `--dart-define=FILTERS=off` (`filterChoice`, default on) → `filters: false` in `main`; the
    constructor default is `false`, so older shell tests are unchanged.
  - `SelectionScreen(onBack: ValueChanged<Selection?>?)` adds a **Back** button (beside Start
    Over, above Next) that reports the current picks (null while the count is invalid). The shell
    keeps them in `_selection` and opens the Look screen with the current look; coming back
    restores them through `initialSelection`.
  - The preview and the print sheet are composed with `_lookFor(photos)` (empty map for
    Original).
  - **`lib/services/guest_gifs.dart` replaces `makeAndSaveGif`** (removed from `app.dart`;
    `GuestGif` moved there): `GuestGifs(gifs, photos, session, sessions, drive)`.
    - `encode(look)` is cached per look id.
    - `commit(look)` runs once: it saves into the session the photos came from, then uploads to
      Drive (same file name as before; failures are only logged).
    - The shell commits at the **start of `_printSheet`** (even if the print then fails) and sets
      the share screen's `_gif` to that look's encode. **Start Over before Print now leaves no GIF
      on disk or Drive** (before 27c one was saved anyway).
    - `_shareSession` became `_shareFolder` (folder only; the GIF upload moved into `commit`).
    - The print screen's "nothing to share" check is now `_guestGifs == null && _driveFolder ==
      null`.
  - Tests: `guest_gif_test.dart` ported to `GuestGifs` + a "per look" group (encode once per look,
    commit only the final look, upload once, Start Over saves nothing, the real encoder applies
    the look); `selection_screen_test.dart` (no Back by default; Back reports picks).
    **There's no shell test from camera to the Look screen**: no shell test drives the camera
    through 4 captures yet. Check it on screen.
- **27d — done (admin switch):**
  - `SettingsService.filtersEnabled` / `setFiltersEnabled(bool)` (`"filters": true|false`;
    non-bool → default). `SettingsService(defaultFilters:)` / `inDocuments(defaultFilters:)`;
    `main` passes `filterChoice != 'off'`, so the dart-define is only the default until the admin
    sets it.
  - `AdminScreen`: a **"Guest options"** card (above Admin PIN) with `SwitchListTile`
    `Key('filters-switch')` "Colour looks", saved through `_run`.
  - Shell: `_filtersOn` = `settings?.filtersEnabled ?? widget.filters`, read when the camera
    finishes (so it applies to the next guest) and for selection's Back.
  - README: the guest flow, the GIF timing, the admin option, and the `FILTERS` note.
  - Tests: `settings_service_test.dart` (3), `admin_screen_test.dart` (1). **Not tested in the
    shell** (admin off → the next guest skips the Look screen): same reason as 27c.
- **After the first on-screen look (2026-12-10, user's feedback):**
  - The selection screen's photo tiles showed the plain photos. `SelectionScreen(look:)` /
    `SelectableImage(look:)` now show them through the look (the strip preview already had it).
  - "Film doesn't look grainy enough": **`lib/config/film_grain.dart`** adds grain.
    `FilmGrain.texture` is a 512×768 image of white and black specks (fixed seed, made once with
    `toImageSync`), and `FilmGrain.paint(canvas, rect, strength, seed:)` draws it over a photo
    with normal blending (a tiled overlay took ~150 ms a frame on an Intel Mac). The grain size follows the photo (~320 grains across), so the
    print, the GIF and the screens match. `PhotoFilter.grain` (0 = none) is **0.1 for Film, 0.05 for Slide Film**;
    the other looks have none. The composite seeds the grain per slot and the GIF per frame (so
    it shimmers).
  - `lib/widgets/photo_look.dart`: `PhotoLook(filter, child)` = `ColorFiltered` + a grain
    `CustomPaint` (`Key('film-grain')`), used by the Look screen and the selection tiles.
  - Tests: `film_grain_test.dart` (3), Film grain in the composite and GIF tests, the Look
    screen and selection tile tests, `only Film has grain`.
  - **Slide Film (2026-12-19, added by the user):** `PhotoFilter.slideFilm` (`slide_film`,
    after Film): saturation 1.35, contrast 1.25, slightly less green, grain 0.05.
    Tests: "only the film looks have grain", labels. 8 look tiles still fit on one line
    (8 × 150 + 7 × 16 = 1312 of ~1350 px); a 9th would wrap.
- **User's on-screen checklist (pending)**, run with `tool/flutter.sh run -d macos`:
  - [ ] After the 4th photo, "Pick your look" opens; the 4 photos and 7 tiles fit, labels are readable.
  - [ ] Tapping a tile changes all 4 photos at once; the gold ring moves.
  - [ ] Film looks right (faded, warm highlights / cool shadows, grain at 0.1); the grain
        shows on the Look screen, the selection tiles and preview, the print and the GIF.
  - [ ] The selection screen's photo tiles show the look.
  - [ ] The other looks: B&W, Sepia, Warm, Cool and Vintage are all distinct and pleasant.
  - [ ] Selection: Back / Start Over sit side by side above Next and fit; the preview shows the look and
        the frame keeps its colours.
  - [ ] Back → Look screen keeps the look; Next → selection restores the picked photos and frame.
  - [ ] Print: the sheet and the saved `final_composite_*.png` have the look.
  - [ ] Share: the GIF plays in the chosen look (also after Back + changing the look: the new look).
  - [ ] Session folder: exactly one `animation_*.gif` after printing; none after Start Over
        before printing. With Drive on: only that GIF is uploaded.
  - [ ] Admin → Guest options → Colour looks off → next guest skips the Look screen (no Back on
        selection); on again → it's back, and it survives an app restart.
  - [ ] `--dart-define=FILTERS=off` on a fresh settings file → the switch starts off.

### Guest name for the print server (2026-12-10, user's request)
- **User's decisions:** the print server wants a `name` form field; the name is **required**
  (Print disabled until typed, with every printer, mock included); typed on an **on-screen
  keyboard** (kiosk touchscreens don't reliably show the system keyboard).
- `PrinterService.printSheet(..., name:)`. `NetworkPrinterService.formBody(name:)` adds a `name`
  part after `copies` (CR/LF → space, trimmed; left out when empty). `MockPrinterService.names`
  records them. `saveAndPrint(name:)`.
- `lib/widgets/name_keyboard.dart`: `NameKeyboard(onKey, onDone)`, with QWERTY rows plus `-`,
  `⌫`, Space and Done (100×84 keys in red/gold, `Key('key-<A|space|backspace|done>')`).
  `typeNameKey(current, key)` gives title case after the start/space/hyphen, no leading or
  double breaks, and at most `maxNameLength` = 20.
- `PrintScreen(initialName:, onNameChanged:)`; `printSheet` is now `(sheet, prints, name)`.
  - Under the stepper: "Your name" and a 440×80 box (`Key('name-box')`, "Tap to type"), plus
    a red "Type your name to print" while it's empty.
  - Tapping the box opens a full-canvas overlay **inside the `DesignCanvas`** (`Key('name-entry')`;
    a `Stack` layer, not `showDialog`, so it scales with the 1920×1080 canvas). It shows the
    name with a caret (`Key('name-typed')`) and the keyboard. Done (disabled while empty) closes
    it.
- Shell: `_guestName` survives Back to Selection and is reset in `_toTitle`.
- Tests: `name_keyboard_test.dart` (4), a "guest name" group in `print_screen_test.dart` (3),
  network name field + empty name left out (2), mock names, pipeline.
- **User's on-screen checklist (pending):**
  - [ ] The name box fits under the stepper; the keyboard overlay fits on 1080p and the iPad.
  - [ ] Keys respond on the touchscreen (pressed shade); typing gives title case; ⌫ works.
  - [ ] Print is disabled until a name is typed; the server receives `name` (check its log).
  - [ ] Back to Selection → Next keeps the name; Start Over clears it for the next guest.

### Title-screen instructions (2026-12-10, user's request)
- The user's hand-drawn "how it works" picture (4 panels: poses + open palm, pick your look,
  choose your template, wait for the print / download the GIF) sits **above START**
  (user's choice).
- **Layout rule (user's decision): every theme picture is trimmed; the app only centres and
  scales it.** The title screen has one `TitleScreen.margin` (40) around the picture (canvas
  edges and START) and START at `startBottom` (40; was 80) from the bottom; the picture is
  contain-fitted and centred in that area (1840×800 at 1920×1080, so about 1170×800 for the
  built-in one). No per-picture padding. `assets/README.md` → Themes states the rule for pack authors.
- **The tree art was removed from START (user's request, "so the scale can change"):**
  `ThemeArt.start` is nullable and null in `builtIn`; "New theme from built-in" no longer
  copies it.
  START is now `RibbonButton` (`lib/widgets/ribbon_button.dart`; **renamed `StartButton` / `start_button.dart` on 2026-12-19**): the red ribbon with the gold
  outline and notched tails (`RibbonPainter`) on its own, 640×120, bottom-centre, 80 px from
  the bottom; same hover/press/disabled behaviour. (Since 2026-12-18 a pack's
  `buttons/start.png` replaces it; see "START from the theme".)
- `assets/ui/instructions.png`: trimmed from the 2388×1668 iPad export (original in
  `~/Downloads/instructions.png`) to the drawing + 10 px and scaled to **1800×1230**. The
  panel insides are transparent, so the background shows through.
- `ThemeArt.instructions` (`instructionsAsset`); **a pack's `instructions.{png,jpg,jpeg}` in
  the pack root replaces it** (user's choice), any size; an unreadable one → warning +
  built-in. "New theme from built-in" copies it. A broken image leaves the space empty
  (`errorBuilder`). Semantics: `TitleScreen.instructionsLabel`.
- Tests: title screen (placement, built-in image, label), theme pack (pack override, bad
  file, createFromBuiltIn).
- **Not checked on screen yet:** the size and readability over the background on the Mac and
  the iPad.

### Built-in look without counter / stepper art (2026-12-10, user's request)
- Counter and stepper art come only from themes: `ThemeArt.counter` / `stepper` are
  **nullable** and **null in `ThemeArt.builtIn`**; a pack's `buttons/counter.png` /
  `buttons/stepper.png` (exact sizes) adds them.
- Without art: the photo counter is the plain red/gold rounded badge reading **"Photos: N / 4"**
  (Python's text); the stepper is Python's **80×80 red buttons** (radius 10, white symbol,
  hover/pressed shades, `disabledFill` when disabled) and the **120×80 value box** (`#F5F5F5`,
  2 px red border, gold 36 px). With art, the layouts above apply.
- The built-in drawings were deleted from the repo on 2026-12-18 (user's decision), with
  `ThemeArt.counterAsset` / `stepperAsset`. Widget tests use in-memory images of the pack sizes
  (`frameImage(1089, 839)`, `frameImage(252, 300)`). `assets/ui/buttons/` is empty
  since 2026-12-22.
- Tests: `badge_label_test.dart`, `step_selector_test.dart` (both looks), camera screen
  counter text, theme pack.

### Timer sound starting late (2026-12-10, user confirmed on the Mac)
- On macOS a stopped sound (paused + rewound by audioplayers) started late when played again,
  so on photos 2–4 the countdown voice lagged and the capture cut off its "1". Only the first
  play, from a freshly loaded sound, was on time.
- Fix: `PreparedSoundEffect` (`sound_service.dart`, the default `SoundEffect`) reloads the
  sound in the background after every stop or natural end (`SoundPlayer.unload` = audioplayers
  `release()`, then `prepare`), so every play starts a freshly loaded sound. **`release()` is
  required:** audioplayers_darwin ignores setting the same source again. `SoundPlayer` /
  `AudioplayersSoundPlayer` is the seam; tests: `prepared_sound_effect_test.dart` (7).
- **Check on the Mac:** all four countdowns should sound in time.

### USB webcams + the app's own iPad camera (2026-12-10, user's request)
- **Found on the iPad:** a USB-C webcam was never used. The published `camera_avfoundation`
  (0.11.1, the latest, and `main`) discovers only built-in cameras, and its Dart API can't
  change that (only `create(cameraName)`, settings, and the image stream cross the channel).
- **A patched copy was tried and removed.** It listed the webcam, but the app then closed on
  every camera start: the plugin's per-frame code reads iPad-only sensor data
  (`Int64(exposureDuration.seconds * 1e9)` is NaN for a webcam, so it traps). **The user dislikes
  patching packages** (see memory), so the iPad got its own camera instead.
- **`ios/Runner/PhotoboothCamera.swift` (our native code, registered in `AppDelegate`'s
  `didInitializeImplicitFlutterEngine`, added to `Runner.xcodeproj`)**, written per Apple's
  "prefer an external camera" guidance:
  - `list`: one `AVCaptureDevice.DiscoverySession` with `.external` (iPadOS 17+) and
    `.builtInWideAngleCamera` → `[{id, name, kind: external|front|back}]`; may be empty.
  - `start {id, height}`: permission, then an `AVCaptureSession` with every add checked
    (`canAddInput/canAddOutput`); preset 1080p if supported, else `.high`; BGRA
    `AVCaptureVideoDataOutput`; `AVCapturePhotoOutput` only if supported. Upright via the
    iOS 17 `RotationCoordinator` (else the interface orientation). The preview is a
    `FlutterTexture` with the newest frame. Not mirrored.
  - `takePicture`: the photo output's JPEG, or the newest video frame as JPEG
    (`CIContext.jpegRepresentation`, 0.92) when the camera has no photo output or it fails.
  - Frames (`photobooth/camera/frames`): BGRA, at most ~10/s, one in flight, only while Dart
    listens; **no sensor data is read**; no force-unwraps.
  - Session runtime errors and `AVCaptureDevice.wasDisconnectedNotification` → native
    `error` call → `CameraService.reportError` ("Camera problem"), not a crash.
- **Dart: `lib/services/camera/ios_camera_service.dart`**: `IosCameraBackend` (seam),
  `ChannelIosCameraBackend`, `IosCameraService` (list → `CameraChoice.pick`: `CAMERA_NAME`,
  external, front → start; `Texture` preview like `MacosCameraService`). `createCamera()` uses it
  on iOS; **`PluginCameraService` is now Windows-only in practice** (its iOS frame code stays, unused).
- Type-checked with `swiftc -typecheck` (iOS 18.2 SDK, iOS 15 target, with the bridging
  header). **Verified on the user's iPad with their USB webcam (2026-12-11): "works fine".**
- Tests: `test/services/ios_camera_service_test.dart` (12: choice, empty list, capture, frames,
  errors, the channel mapping).
- Other platforms: **macOS** `camera_macos` already discovers `.externalUnknown`. **Windows**
  `camera_windows` lists every MF video capture device: **check on the first Windows build**.
  **Android** (not a target) only sees USB cameras on devices with external-camera support.
- **Admin "Camera" card (discover / select / restart): planned, not started** (was on hold until
  the webcam worked on the iPad; it now does).

### Print versions of frames (2026-12-17, user's decision)
- **Why:** borderless SELPHY prints overscan, so edges were cut and art ran past the
  perforations. The user now prints through a **different print server** (HTTP API, same
  `NetworkPrinterService` contract; believed not to scale).
- **History:** adjustable print margins (app shrank the printer copy, admin card with mm per
  side, a calibration sheet) were built on 2026-12-12 and **removed entirely** on 2026-12-17
  (user: "remove it all"). The user designs the margins into a second frame file instead.
- **Rule:** `Name.png` (screen) + **`Name.print.png`** (print), any image type, same folder,
  each with **its own JSON** (`Name.print.json`): the windows move, so slots differ.
  `TemplateCatalog.printSuffix`, `isPrintVersion`, `screenName`.
  - `loadFrom` never offers a print file as a frame; it becomes `FrameTemplate.printVersion`
    (`forPrint` = print version or the frame itself). Print versions **always need a JSON**
    (no filename rule) and must match the frame's sheet size, `photosToSelect` and slot count
    (window *i* = same photo).
  - Any problem (orphan, two print versions, mismatch, no JSON) **leaves the frame out too**
    (thrown without `onSkip`; with it, reported for both files): never print the cut-off art.
  - `FrameOptions` (hidden/default) are keyed by the screen name.
  - **Edge bleed removed entirely (2026-12-17, user's decision):** one bleed number can't fit
    both the screen and the shrunk print version. The admin −/+, `FrameOptions.bleed`,
    `PackFrame.bleed`, `FrameLayout/FrameTemplate.withBleed` and `withLayout` are gone; packs
    no longer read `"bleed"` (no special handling for old keys; the user cleans their packs).
    Photos fill exactly each file's JSON windows; a white edge is fixed in that JSON's slots
    (as for the OCC frames). The step 26d notes on bleed are history.
- **Shell:** the print screen still builds and shows the screen sheet. `_printSheet` composes
  `template.printVersion` (same photos + look) when there is one and passes it to
  `saveAndPrint(printSheet:)`, which **saves the screen sheet** (`final_composite_*.png`, Drive /
  QR download) and **prints the print sheet**. `MockPrinterService.pngs` records what was sent.
- **Admin:** `PackFrame.printOf`; print files are listed indented under their frame ("Print
  version of X", status "Printed instead of X"), with Find photo windows / Slots only (no
  on/off or star). `saveSlots` writes `Name.print.json` unchanged.
- Tests: `templates_test.dart` "print versions" group, `theme_pack_test.dart` "print
  versions", `print_pipeline_test.dart` (saved = screen, printed = print),
  `admin_screen_test.dart` (row).
- **Mock prints saved (2026-12-18, user's request):** the mock never wrote the sheet anywhere,
  and the saved `final_composite_*.png` is the screen version, so a print version couldn't be
  checked without a printer. `MockPrinterService(saveInto:)` writes each received sheet as
  `mock_print_<job minus "final_composite_">.png` (suffix `_2`… if taken) into that folder;
  `createPrinter(mockFolder:)`, and `main` passes `() => session.current?.folder`. Save
  failures are only logged. `SessionService.listPhotos` skips `mock_print_*`. Tests:
  `printer_service_test.dart` "MockPrinterService saving" (3), `session_service_test.dart`
  listing.
- **Installed (2026-12-17):** the 7 OCC frames were re-exported as
  `OCC-Christmas-Strips-0N-<name>.jpg`, each with a `.print.jpg` + `.print.json`
  (print slot 1 ≈ [82, 123, 475, 326]). `templates_test.dart` "installed frames" checks each
  has a matching print version.
- **Print slots cover the window trail (2026-12-21, user's request):** a light brown dotted
  trail sits 2–5 px outside each print window, so every `.print.json` slot grew by 6 px on each
  side (slot 1 = [76, 117, 486, 338]). Don't regenerate them with `find_slots` (it finds the
  bare window). The user's extended print versions with 5 / 23 / 35 px margins (in
  `~/Downloads/designs/extended_templates*`) got the same 6 px.
- **Built-in print versions = the 23 px set (2026-12-21, user's request):** the 7
  `assets/templates/*.print.{jpg,json}` were replaced by `extended_templates_23px` (the set the
  `christmas-2026` theme uses; slot 1 = [61, 100, 501, 346]). The screen frames are unchanged.
- **Real printers tested (user, 2026-12-22)** through the print server.

### Gestures + auto countdown as admin switches (2026-12-18, user's request)
- **User's decisions:** both are switches under **Guest options** (like Colour looks), saved in
  `photobooth_settings.json` (`"gestures"`, `"autoCountdown"`); `GESTURE` / `AUTO_COUNTDOWN`
  are only the defaults (`SettingsService(defaultGestures:, defaultAutoCountdown:)`).
  **The model loads when needed:** `main` loads it only if `settings.gesturesEnabled`;
  switching it on in the admin screen calls `PhotoboothApp(loadGestures:)` →
  `_ensureGestures` (busy "Loading the hand model…"; failure → error, stays off). Switching off
  stops using it (not unloaded). Memory: models are ~8.4 MB on disk, est. 20–50 MB loaded
  (not measured).
- **The two are independent (user's correction):** the Capture button is always there, so
  auto countdown off without gestures is valid. `CameraScreen._autoStart` is now
  `autoStart || (palms == null && !showCaptureButton)` (was forced on without palms); the
  waiting hint is the palm hint with gestures, else "Tap Capture to take a photo".
- Shell: `_gestures` (state, loaded later), `_gesturesOn` = `settings?.gesturesEnabled ??
  true`; START makes `_palms` only when on; `autoStart` = `settings?.autoCountdown ??
  widget.autoCountdown`. `AdminScreen(gesturesAvailable: camera.supportsFrames,
  loadGestures:)`: the gestures switch is off + disabled when unavailable.
- Tests: `settings_service_test.dart` (3), `admin_screen_test.dart` group (4),
  `app_gestures_test.dart` (gestures off → no frames; both off → Capture hint),
  `camera_screen_test.dart` (Capture-only waiting; no Capture button → counts down).
- **Checked on screen by the user (2026-12-19):** both Guest options switches work, and
  gestures work (at close range; see the range note in step 23).

### Selection screen titles (2026-12-18, user's request)
- A **"Choose a template"** title (`SelectionScreen.title`, 40 px, like "Pick your look") on
  top. The photo hint (`selectionHint`, e.g. "Select the print order of the 4 photos") moved
  **under the photo grid** (max 900 px wide, scales down only if a wide font wouldn't fit), and
  the line under the swatches is now **"Select a template here"**
  (`SelectionScreen.templateHint`). "Preview" grew to 32 px like the hints. Test: "title on
  top; photo hint under the photos; template hint under the swatches".
- **Two-column frame (2026-12-19, user's request):** both rows (preview + photos, swatches +
  buttons) use `_columns(left:, right:)`: a centred `SelectionScreen.contentWidth` (1310) box
  with a `leftWidth` (480) left column, a `Spacer`, and right-aligned content. So the swatches
  and "Select a template here" are centred under the preview box, and the photo grid, the hint
  and the Back/Start Over/Next buttons all end at the same right edge. Swatch `Wrap`: spacing
  10 (7 × 60 + 6 × 10 = 480, one line), centred, more wrap. The photo hint is right-aligned,
  max `contentWidth − leftWidth − 60`. Widen `contentWidth` for a bigger gap (it replaced the
  user's 200 px spacers; same 200 px gap). Test: "swatches centred under the preview; photos
  and buttons share the right edge".
- **The photo hint is centred under the photo grid** (2026-12-19, user's request; it was
  right-aligned): a `_gridWidth` (630) box with an `OverflowBox` of up to `contentWidth −
  leftWidth − 60`, so a hint wider than the grid overflows equally both sides; scales down
  only if a wide font wouldn't fit.
- **Preview timing log (2026-12-19, debug builds only):** the user found switching templates
  laggy with Film. Each `compose` logs `Compose <frame> [<look>]: N ms = frame, photos (decoded
  / cached), raster (size)`, and `_buildPreview` logs `Preview: <frame> · <look> · N ms`. No
  fix yet (user's decision): measure first. Candidates: compose the preview at 0.5 scale,
  coalesce taps (superseded taps still render today), decode-cache buckets (the photo cache is
  keyed by exact slot size), cheaper grain.

### Start Over, button types and bigger screens (2026-12-20, user's requests)
- **`StartOverBar`** (`lib/widgets/start_over_bar.dart`) wraps the bottom row of the Look,
  selection and print screens: Start Over at the **bottom left** (x = 60), level with the other
  buttons, at most `maxButtonWidth` (335), shrinking for a wider pack font.
  - It **asks first** ("Start over?": Keep going / Start Over; a tap outside = keep going), via
    `showThemedDialog` (`lib/widgets/themed_dialog.dart`, also the print screen's popup).
    **The camera's Back does not ask (user's decision).**
  - Null `onStartOver` = disabled; the print screen does this while printing, so the popup can't
    stay open over the share screen.
- **Two button types (names agreed with the user: *forward* and *back*):** `ThemedButton` is
  forward (red/gold), or `back: true` (Back, Back to Selection, Start Over: background fill, red
  text, 2 px gold border). If the theme's red is too pale for its background (contrast < 2, e.g.
  the user's white `red`), back text is gold. Packs customise each:
  - `theme.json` `"buttons": {"forward"|"back": {"fill", "text", "border", "iconAnimation"}}` →
    `ButtonOverrides` in `AppPalette` (`forwardButton`, `backButton`); unset = the base colours.
  - `buttons/forward.png`, `back.png`, exactly 480×160, drawn at the button's height with
    `centerSlice`: the ends (`ThemeArt.buttonEnd`, 100 px) keep their shape.
  - `buttons/forward_icon.png`, `back_icon.png` (any size) beside the label, also on the START
    ribbon. `IconMotion` (`lib/widgets/icon_motion.dart`): swing / spin / bounce / pulse / none,
    neutral on purpose (user: not always a bell). `"stepper": {"iconAnimation"}` moves the − / +
    art (default none).
  - `TapMotion` plays 600 ms and acts after 400 ms; extra taps are ignored, and the tap is dropped
    if the screen or popup changed meanwhile. `instant: true` (Capture) and the stepper don't wait.
- **No red text on the guest screens' background** (user's decision; their theme's `red` is white):
  "Type your name to print", "Couldn't print" and the chosen look's name are gold like the rest.
- **Easier to tap (user's request):** button text 40 px, padding 36×48 (was 32, 20×40); START
  760×140; plain − / + 100×100, count box 140×100; keyboard keys 120×100; name box 100 high.
- **Bigger buttons and images** (all guest buttons are `ThemedButtonSize.regular` now):
  - Selection: photos 560×315 (were 300×225); the swatches (70 px) and their hint sit **directly
    under the preview** in a 560 px right column (photos ① left, preview + templates ② right, so
    guests read them in order; swapped 2026-12-20, user's idea); the buttons have their own full-width row. The
    preview takes the height left over (at least 600). Supersedes the `contentWidth` / `_columns` layout above.
  - Look: photos 620×349 (were 560×315). The tiles (180×135) are a 2-column panel
    on the right of the photos (user's idea, 2026-12-20; before that a row between the buttons).
    8 looks fit; **more scroll up and down**, with a gold bar left of the tiles while touched.
    Coming back scrolls to the chosen look.
  - Print: the preview fills the panel (600 wide, about 750 high); stepper + name box scaled up together.
  - Share: GIF 1000×562 (was 800×450), QR box 500 (was 360).
- `test/screens/real_font_layout_test.dart` lays these screens out in the real DynaPuff
  (`test/support/app_font.dart`); the default test font is much wider.
- Film's grain is **0.1** now (user's decision; was 0.20; Slide Film's is 0.05 since 2026-12-22, see below); the grain tests'
  thresholds match.
- **Not checked on screen yet.**

### Print count capped at 10 (2026-12-20, user's request)
- `PrintScreen.maxPrints` = 10 sheets per Print press; + is dimmed at the limit.
- The stepper's caption comes from the theme: `"stepperLabel"` in `theme.json` (≤ 60 characters,
  `""` hides it) → `ThemeArt.stepperLabel`, default "Number of prints (1 print = 2 strips)"
  (user's wording).

### GIF without dithering (2026-12-20)
- The user saw discoloured pixels with the Cool look. The GIF had them with every look: the
  default Floyd–Steinberg dithering put ~2.5 % of pixels visibly off-colour. `encodeGif` now uses
  **octree colours and no dithering** (~0.06 %; smaller and faster too). The print sheet was clean.
  Supersedes the NeuQuant / dither note in step 22c.

### Text sizes (2026-12-20, user's decision)
- One size per role, set only in `AppText` (read through `palette.text.*`): `title` **64** (the four
  screen titles), `button` 40 (also popup titles and the share screen's "Your GIF" / "Scan for your photos"), `heading` **32** (section headings, hints),
  `label` 24 (small text, look names). Don't override `fontSize` in a screen. Supersedes the
  title sizes in earlier notes.

### Button labels and no panel line (2026-12-21, user's requests)
- Buttons say where they lead: Look "Next: Choose Template"; selection "Back to Looks" and
  "Next: Print"; print "Back to Templates" (was Back to Selection). (The notes above still call them Next and Back.)
- The gold line under the title on the print and share screens (Python's panel border) is gone, so
  all four screens match; its 33 px went to the preview.

### Print button without a name (2026-12-21, user's request)
- Until a name is typed, the disabled Print button itself reads "Type your name to print" (was a
  line under the name box).

### Screen margins (2026-12-21, user's decision)
- The bottom margin is **20** on the camera, Look, selection, print and share screens. The title
  screen has its own `TitleScreen.startBottom` (40).

### Popup size (2026-12-21, user's request)
- `showThemedDialog` lays its popup out on a 1920×1080 box scaled like `DesignCanvas`. Before, it
  was in raw screen pixels and looked huge on a Mac window or iPad. Its buttons use
  `ThemedButtonSize.compact` (padding 16×32, text 32).

### Camera top bar heights (2026-12-21, user's request)
- Back and Capture are as tall as the plain photo counter (`BadgeLabel.counterHeight`, 132); the
  bar's columns are 2:3:3:2 (Python: 1:2:2:1) so the buttons don't shrink, and the buttons sit at the outer edges. A theme's counter art
  keeps its own size (260×200).

### Preview close-up (2026-12-20, user's request)
- On "Choose a template" and the print screen (user's decision): `CloseUpPreview` puts a
  magnifying glass on the preview; a tap opens `SheetCloseUp` (both in
  `lib/widgets/sheet_close_up.dart`; `leftHalf` for half-sheet frames), a layer inside
  the `DesignCanvas` showing the same full-size `ui.Image` at `SheetCloseUp.scale` (0.75 of print
  size; the user doesn't want 100 %), dragged up and down. A tap anywhere or Close shuts it.
  Chosen over + / − buttons (less effort, fewer controls).

### Select all + button sounds (2026-12-21, user's requests)
- **Select all** (`Key('select-all')`, `SelectionScreen.selectAllLabel`): only when the catalog
  has a single photo count n > 1 (e.g. 4-photo frames only) and at least n photos. Compact
  button at the right end of the hint line under the photos (line 80 high). Picks the first n
  photos **in the order taken**, replacing the picks; select only (no Clear), dimmed while the
  picks already are exactly that. The hint then reads "① Select to rearrange the order of the
  n photos" (`selectionHint`).
- **Button sounds per kind (user's choice: the kinds `theme.json` styles):** a pack's
  `sounds/forward.*`, `back.*`, `stepper.*` (.wav/.mp3/.m4a) → `LoadedTheme.buttonSounds`
  (`Map<ButtonSound, String>`) → `SoundService.load(buttons:)` / `playButton(kind)`. **No
  built-in button sounds**: missing or broken = silent (no warning). Widgets reach them through
  `ButtonSoundScope` (`lib/widgets/button_sound_scope.dart`, in the shell under
  `ThemeArtScope`; none = silent). `TapMotion.tapped(sound:)` plays at the tap, before the
  motion's wait; ignored extra taps are silent. ThemedButton = forward, or back with
  `back: true` (so Start Over and popup buttons too); StartButton = start (own sound since the same day); stepper − / + =
  stepper. The name keyboard and admin screen are silent.
- Tests: `selection_screen_test.dart` (Select all; hints with the user's ①),
  `button_sound_scope_test.dart` (4), `sound_service_test.dart`, `theme_pack_test.dart`.

- **Select sound + smaller Select all (2026-12-21, user's requests):** `ButtonSound.select`
  (`sounds/select.*`) plays on photo tiles, template swatches, look tiles and Select all; picking
  and unpicking sound the same. `ThemedButton(sound:)` overrides the forward/back default.
  **Select all is an icon button (2026-12-22, user's request):** `_SelectAllButton` in
  `selection_screen.dart`, a 72 px square in the forward colours (never the theme's
  `forward.png`) with `Icons.library_add_check`; semantics "Select all". **START has its own
  `ButtonSound.start`** (`sounds/start.*`; user's request), no longer forward. **No haptics:** the iPad has
  no haptic motor, Flutter's haptics do nothing on macOS, and kiosk touchscreens have none.

### START from the theme (2026-12-18, user's decisions)
- A pack's **`buttons/start.png` replaces the ribbon** (the drawing carries the word): any size
  (the trimmed-picture rule; `ThemeArt.sizes` no longer has `start`), loaded by
  `ThemeLibrary._picture` (shared with `instructions.*`; unreadable → warning + ribbon),
  shown by `StartButton(image:)` contain-fitted within `StartButton.imageSize` (800×240),
  same hover/press/disabled; a picture that fails at draw time falls back to the ribbon
  (`errorBuilder`). `Key('start-image')`.
- **`"startLabel"` in `theme.json`** (1–24 chars, trimmed; else warning + START) →
  `ThemeArt.startLabel` (default `ThemeArt.defaultStartLabel` = START): the ribbon's word, and
  the semantics label of a START picture.
- **`RibbonButton` renamed `StartButton`** (`lib/widgets/start_button.dart`, test
  `test/widgets/start_button_test.dart`; user's request, 2026-12-19): it is the whole START
  button, with the ribbon (`RibbonPainter`, same file) as its default look. **A START image is
  drawn as-is: theme colours and font don't apply**; pressing only squishes it (only the
  ribbon darkens).
- **`TreeStartButton` removed** (`lib/widgets/tree_start_button.dart`, the ribbon across the
  three-trees art; the user picked "replaces" instead). `RibbonPainter` moved into
  `start_button.dart`.
- Tests: `theme_pack_test.dart` (START picture any size / unreadable; startLabel values),
  `title_screen_test.dart` ("START from the theme": a pack word; a picture replaces the ribbon,
  stays within 800×240, is tappable, keeps the label for screen readers), `app_palette_test`
  (ribbon recolours, now on `StartButton`).
- **Checked on screen by the user (2026-12-19):** `startLabel` from a pack's `theme.json`.

### Transparent photo windows (2026-12-19, user's request)
- The slot finder (`lib/config/slot_finder.dart`, shared with `tool/find_slots`) accepts
  transparent windows. **A frame with ≥ 1 % see-through pixels (`aNormalized < 0.5`) is judged
  by transparency alone**; only fully opaque frames use the near-white rule. Counting both
  failed on the user's mock (transparent windows on near-white paper: the white background
  merged the column bands → 3 wrong slots). Black/coloured windows are still not found (write
  the JSON by hand). Compositing already handled transparent windows (white background → frame
  → photos). The admin "No photo windows found" message says "white or transparent".
- Tests: `slot_finder_test.dart` (transparent found; transparent on a white background finds
  exactly the windows; black not).
- **`~/Downloads/mock-template.png`** (the user's test frame, outside the repo), re-exported
  with transparent windows: 6 solid 491×323 windows, 2 columns. `mock-template.json` next to
  it is the finder's output (`"photos": 3`; left 94,68 / 91,454 / 85,850; right 667,65 /
  666,454 / 666,854), checked against an exact pixel measurement. (A first JSON, measured
  from the earlier black-window export, was replaced.)
- **Checked on screen by the user (2026-12-19):** the mock template works as a pack frame.

### Pre-existing issue (resolved in step 19)
- The template `test/widget_test.dart` (a broken counter test) was replaced by an app-shell
  smoke test.

| Step | File | Status |
|---|---|---|
| 0 | `pubspec.yaml`, `assets/` | done |
| 1 | `lib/theme/app_theme.dart` | done |
| 2 | `lib/widgets/design_canvas.dart` | done |
| 3 | `lib/widgets/decorative_button.dart` | done (removed 2026-12-22) |
| 4 | `lib/widgets/themed_button.dart` | done |
| 5 | `lib/widgets/badge_label.dart` | done |
| 6 | `lib/widgets/step_selector.dart` | done |
| 7 | `lib/widgets/flash_overlay.dart` | done |
| 8 | `lib/widgets/selectable_image.dart`, `assets/swatches/` | done |
| 9 | `lib/services/countdown_controller.dart` | done |
| 10 | `lib/config/templates.dart` (+ swatches per orientation) | done |
| 11 | `lib/services/session_service.dart` | done |
| 12 | `lib/services/composite_service.dart` | done |
| 13 | `lib/services/sound_service.dart` | done (macOS build ✓ via SPM) |
| 14 | `lib/services/camera/camera_service.dart` | done |
| 15 | `lib/services/camera/plugin_camera_service.dart` | done (needs real Windows/iPad check) |
| 16 | `lib/services/camera/macos_camera_service.dart` | done (builds ✓ on published plugin; real-camera run needs a screen, step 19+) |
| 17 | `lib/services/printer_service.dart` (+ Flutter 3.50 upgrade) | done (real printers tested through the print server, 2026-12-22) |
| 18 | `lib/screens/title_screen.dart` | done |
| 19 | `lib/screens/camera_screen.dart` (+ background variants, early app shell) | done |
| 20 | `lib/screens/selection_screen.dart` (+ fake camera moved to tests) | done |
| 21 | `lib/screens/print_screen.dart` | done |
| 22 | App shell finishing (`lib/app.dart`) — see list below | done (22a–22g) |
| 23 | Hand-gesture capture (23a–23e done; tested on the Mac and the iPad, 2026-12-22; Windows pending) | done (macOS/iPad) |
| 24 | Cuter "three trees" UI: OKLCH colours, DynaPuff, hand-drawn START and timer (see below) | in progress (on-screen check pending) |
| 25 | Flexible frame templates: JSON sidecars, full-sheet preview, slot finder (see above) | done (OCC frames installed; old frames moved out; on-screen check pending) |
| 26 | Theme packs + admin screen (see above) | done (needs an on-screen check; Windows `openFolder` not compiled yet) |
| 27 | Photo looks: colour filters, Look screen, admin switch (see above) | done (27a–d; on-screen check pending) |


**Step 22 candidates.** These are open items collected in earlier steps; the user decides which
to do:
- ~~Printer choice~~ **done (22e):** a network hand-off to the user's separate print server
  (`PRINTER=network`). The server is outside this repo; tested with the real printers (2026-12-22).
- ~~Camera settings~~ **done:** automatic external-first camera choice + `CAMERA_NAME`
  (see "Camera selection"). The resolution is still the `CameraConfig` default (1080).
- ~~Kiosk mode~~ **done (22a)**; the **mouse pointer is hidden in kiosk mode (22e)**, natively
  via `setCursorHidden` on the kiosk channel (macOS `NSCursor.hide/unhide`, balanced; Windows
  the `ShowCursor` counter, restored in `OnDestroy`).
- **iPad:** ~~landscape lock~~ done (22a). The iPad build works (step 22g); it needs
  Xcode 16.
- ~~App identity~~ **decided** (see "App name").
- **Camera recovery:** a way to restart the camera after "Camera problem" (now only Back).
- **Session retention:** photos accumulate forever. Decide on cleanup or privacy.
- ~~GIF in the guest flow~~ **done (22c/22d)**.
- ~~QR code / Google Drive upload~~ **done (22g)**. Android `INTERNET` permission still open.
- GIF style: **normal loop** (user's decision, 22e; boomerang stays off).
- **Verify on real hardware:** the Windows build (camera, kiosk mode). The Mac, the iPad and the
  printers are done.

### Remote capture + admin Connections (2026-12-22, user's decision)
- **Setup:** the Sony a6400 goes over USB to a Mac running **`~/PROJECTS/py-capture-server`**
  (separate project, Poetry + python-gphoto2; `POST /capture` → JPEG, default 2000 px long side;
  `GET /health`; port 8767). The iPad keeps its preview and gestures from its own camera input
  (the HDMI dongle) and gets each photo from the Mac over Wi-Fi (`http://<mac>.local:8767`).
  Measured by the user: ~1.8 s per photo with the lens in MF (AF-S ~0.3 s slower), fine after
  10 min idle, a replugged camera answers 503 once and then reconnects (3.6 s).
- **`lib/services/camera/capture_server.dart`:** `CaptureServer(server, connectTimeout 3 s,
  timeout 6 s)` (`HttpClient`, like `NetworkPrinterService`): `capture()` (non-2xx, non-JPEG,
  unreachable, timeout → `CameraException` with the reason), `health()` (never throws;
  `reached`/`ok`/`camera`/`error`). **`captureWithFallback(server, camera)` starts the server
  capture and the local camera's capture at the same time**; the local photo is used only when
  the server fails, so the fallback is from the same moment. The local photo has a 3 s limit
  (`localWait`); if it fails or times out, a new one is taken, so the screen can't hang on
  "Saving…" (added after the user saw a 503 save nothing on the iPad; cause not found yet). Both
  fail → `CameraException` (the screen's retry).
- **`CameraScreen(takePhoto:, flashFirst:)`:** with `flashFirst` the flash, timer stop and
  shutter happen at the request (the shutter fires then in MF) and `CameraScreen.savingNotice`
  ("Saving your photo…") shows until the photo arrives. Capture/palms stay blocked while
  `_capturing`, so guests can't get ahead of the server.
- **Settings:** `"capture": {"on", "server"}` (`captureOn`, `captureServer`, `setCapture`) and
  `"printer": {"mode": "mock"|"network", "server"}` (`PrinterMode`, `printerMode`,
  `printServer`, `setPrinter`); addresses must be `http(s)://host…` (`isValidAddress`; bad saved
  values → defaults). Defaults: `CAPTURE` (off), `CAPTURE_SERVER`
  (`http://photobooth-mac.local:8767`), `PRINTER`, `PRINT_SERVER`.
- **Shell:** `createPrinter(mode, server, mockFolder:)`; `PhotoboothApp(makePrinter:)` builds the
  printer from settings at each Print (kept while unchanged; without settings, `printer`).
  START reads `captureOn` for that guest.
- **Admin "Connections" card** (`lib/screens/admin_connections.dart`, `ConnectionSettings`):
  camera server switch + address + Save/Test; printer Mock/Print server + address + Save/Test
  (`NetworkPrinterService.checkReachable`: any HTTP answer = reachable); **Drive upload** switch
  + address + API key (obscured, eye toggle) + Save/Test (user's request, same day).
  `NetworkDriveUploadService.check()` posts `/upload` with no name: py-drive-uploader checks the
  key first, so 400 = key accepted, 401 = refused, and nothing is uploaded. Settings
  `"drive": {"on", "server", "apiKey"}` (`driveOn` is never true without a valid server;
  defaults `DRIVE_SERVER` / `DRIVE_API_KEY`, on when a server is built in). The key is plain
  text in `photobooth_settings.json` (visible in the iPad's Files app; user told). Shell:
  `createDriveUploader(server, apiKey)`, `PhotoboothApp(makeDrive:)`, `_drive` read when the
  camera finishes and at Print. Camera choice stays a build setting.
- Tests: `capture_server_test.dart`, `drive_check_test.dart`, `admin_connections_test.dart`,
  `settings_service_test.dart` "connections" + "drive", `camera_screen_test.dart` flashFirst. Full
  suite green (509).
- **HDMI + USB together works (user, 2026-12-23, on the Mac):** a6400 on HDMI (Elgato Cam Link
  4K) and USB PC Remote at once. A session's 4 photos came from USB: 3000×2000 in the session
  folder (the server's `.env` has `MAX_SIZE=3000`), 6000×4000 originals.
  - The HDMI picture goes black for a moment at each shot (the camera's own blackout).
  - Before that, USB control hung once (`[-10] Timeout`, `[-1]`) while the Mac still listed the
    camera; it worked after a camera reset (battery out) and connecting USB, server, then
    HDMI. Cause not known.
  - **Server time limit (2026-12-24):** camera work runs on a background thread; a request gets
    a 503 after `CAPTURE_TIMEOUT` (4.5 s; the app gives up at 6 s), and at once while an earlier
    one is stuck. No shutter for a request already given up on. Checked with a fake camera
    only; the a6400 check is pending.
- **On the iPad (2026-12-23):** a session's photo came from the a6400 through the server
  (3000×2000, camera model in the file). Not confirmed: whether the Cam Link was its preview. Photos are 3:2 unless
  the camera is set to 16:9; the preview is 16:9.

### Theme file names: capitals don't matter (2026-12-24, user's request)
- The iPad's file system is case-sensitive: the user's `background_screens_4x3.PNG` was ignored
  without a warning and the 16:9 picture was shown.
- `lib/config/find_file.dart` (pure Dart): `findFile` / `findFolder` match any capitals; an exact
  name wins. Used for everything in a theme folder (pictures, buttons, sounds, font,
  `theme.json`, `frames/`) and the admin thumbnail. Frames pair with their `.json` and print
  version the same way.
- `BundleFrameFiles.list` skips hidden files: a bundled `.DS_Store` made "New theme from
  built-in" fail.

### Sharper photos on the sheet (2026-12-24, user's request)
- The a6400 originals were sharp; the sheet wasn't: each photo is only ~516×351 px, and the
  engine's decode-then-resample softened it further.
- `lib/services/photo_resize.dart` (pure Dart): `shrinkPhoto` = Lanczos shrink + centre crop to
  the slot's exact size, then a light unsharp mask on brightness (`photoSharpness` 0.5, chosen by
  comparing 0 / 0.5 / 0.8 on an event photo). `CompositeService._photo` decodes at 2× the slot and
  runs it in an isolate (~60 ms a photo in plain Dart); the result is cached as before and drawn
  pixel for pixel. Applies to the preview, the saved sheet and the print version; not the GIF.
  Photos smaller than a slot are drawn as before.
- Checked on real photos with `tool/compose_frames_test.dart`; a real print is pending.

### Film looks from colour tables (2026-12-25, user's request)
- **Order: the usual looks first, the film looks last** (user's decision): Original, Black & White,
  Sepia, Warm, Cool, then five LUT looks: Film (Velvia 100) (replaces Slide Film),
  Film (Kodachrome) (64), Film (Portra 400), Film (Polaroid) (PX-680), Film (Kodak T-Max) (3200 Alt: true blacks;
  "3200 2" looked washed out). The old matrix "Film" and "Vintage" looks are removed (user's decision). 10 looks:
  **8 fit on a 16:9 screen, the last 2 need a scroll (fine, user).**
- `PhotoFilter.lut` (asset) + `strength` (0.8, T-Max 1; user's choice; Velvia 50 was tried first and darkened the booth's photos), `matrix` null.
  `assets/luts/*.png` are level-12 HaldCLUTs (1728×1728) from the RawTherapee collection, **CC
  BY-SA 4.0, credited in README → Credits**. Kodak Ektar 100 is the only one of another size
  (4096, level 16); the shader reads level 12 only.
- `shaders/hald_lut.frag`: a HaldCLUT is one run of pixels (red, then green, then blue), **not a
  12×12 grid of square tiles**; read as tiles, mid grey turns bright green. The 8 nearest entries
  are blended by hand.
- `lib/services/lut_grader.dart`: `LutGrader.grade(image, filter)` returns a recoloured image, or
  null (no LUT, or it failed: logged, and the photo is used as it is). Used by `CompositeService`
  (cached per photo, slot size and look) and `GifService`. `LutImage.of(provider, filter)` does the
  same for `Image` widgets (look grid and tiles, selection photos). `LutGrader.preload()` loads the
  shader and all LUTs right after `runApp` when Colour looks is on (user's decision; ~12 MB each). `PhotoLook` only adds `grain`.
- **T-Max has its own very fine grain** (user's choice): `PhotoFilter.fineGrain` (3 = typical speck
  of 255), drawn in the shader, 516 specks across the photo, faint on whites. The other film looks
  keep `FilmGrain` at 0.05.
- Tests: `test/services/lut_grader_test.dart` (known colours), `photo_filters_test.dart`.
  Tried on screen by the user (2026-12-25, webcam); a real print is pending.

### Test cleanup (2026-12-22, user's request)
- Removed ~32 low-value tests: `DecorativeButton` (widget removed too), the test-only
  `FakeCameraService` group, camera-choice rules repeated per camera service (kept in
  `camera_choice_test.dart`; one wiring test per service stays), the installed-frames group
  (it pinned the current artwork), stale Python timings / print-stepper rules, constant
  re-reads (kiosk/printer/gesture defaults, look labels, `byId`, oklch alpha), and the old
  built-in background-variant tests (one synthetic variant-picking test replaces them).
- **Don't add tests that only re-read a constant, pin the current artwork, or test test
  helpers.**

# To be resolved

- The photos being printed are slightly outside of the boundaries: **frames get a `Name.print.png` version with the margins drawn in (2026-12-17)**; real printers tested by the user (2026-12-22)
- Adding hand gestures to capture (step 23: tested on macOS and the iPad, 2026-12-22, camera included; Windows pending)
- Improving sharpness of the photo: **caused by the video capture card in the current setup (user, 2026-12-19)**, not the app. **Remote capture (2026-12-22)** takes the photo with the tethered camera instead: **working on the Mac and the iPad (2026-12-23)**; see "Remote capture"
- Smoothen the animations/ sounds
