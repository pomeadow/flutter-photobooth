# Flutter Photobooth

A Christmas-themed event photobooth for touchscreens.
1. A guest presses START.
2. A countdown takes 4 photos.
3. The guest picks 2 or 4 of them and a frame.
4. A 6×4 in print-ready sheet is sent to a Canon SELPHY CP1500.

This is a Flutter port of the Python/PySide6 app `py-photobooth`. Targets: **macOS**
(development), **Windows** (event kiosk), and **iPad**.

> **Status:** in progress. Widgets, frame config, sessions, compositing and sounds are done;
> the camera, printing and screens are still being built. `CLAUDE.md` tracks the step list and
> every design decision.

---

## Setup

There are two kinds of machine:
- **Build machines** compile the app. They need Flutter and the platform toolchain.
- **Event devices** only run the finished app. They need no developer tools.

| You want to… | You need |
|---|---|
| Build or run the **macOS** app | [A Mac build machine](#mac-build-machine-macos--ipad) |
| Build or install the **iPad** app | [A Mac build machine](#mac-build-machine-macos--ipad) (Apple only allows iOS builds on a Mac) |
| Build the **Windows** app | [A Windows build machine](#windows-build-machine) (a Mac can't build Windows apps) |
| Run the app at an event | [Event devices](#event-devices-run-only) |

### Mac build machine (macOS + iPad)

1. **Flutter 3.47 or newer** (developed on 3.50): follow
   https://docs.flutter.dev/get-started/install/macos.
   - **Intel Macs work today, but Flutter is phasing them out**; a future version will need an
     Apple Silicon Mac to build.
2. **Xcode,** from the App Store. Then run, once:
   ```bash
   sudo xcodebuild -runFirstLaunch
   ```
3. **Turn on Swift Package Manager.** This project builds the plugins' native code (audio, file
   paths, camera) with SPM, which is built into Xcode. **CocoaPods is not used or needed.** It's
   one command, per user, once:
   ```bash
   flutter config --enable-swift-package-manager
   ```
   The project has no `Podfile` (and no Pods includes in the `.xcconfig` files) on purpose.
   Don't run `pod install`.
4. Check everything with the command below.
   - The *Flutter* and *Xcode* lines matter. Xcode may still say "CocoaPods not installed";
     ignore that, it isn't used.
   - Android can be ignored.
   ```bash
   flutter doctor
   ```
5. **iPad only.** Sign in with an Apple ID in Xcode → Settings → Accounts.
   - A free Apple ID can install on your own iPad, but the install **expires after 7 days**, so
     reinstall before each event.
   - A paid Apple Developer account removes the expiry and allows TestFlight.
6. **Optional:** to test the iPad layout without an iPad, install an iOS Simulator runtime in
   Xcode → Settings → Platforms (several GB).

### Windows build machine

1. **Flutter 3.47 or newer** (developed on 3.50): follow
   https://docs.flutter.dev/get-started/install/windows.
2. **Visual Studio 2022** (not VS Code), with the **"Desktop development with C++"** workload.
3. **Git.**
4. Check with `flutter doctor`. The *Visual Studio* line must be ✓.

There's no CocoaPods on Windows; plugins build through Visual Studio automatically.

### Every build machine: get the project running

```bash
flutter pub get          # download packages
flutter analyze          # should say "No issues found!"
flutter run -d macos     # or: -d windows, or an iPad device id from `flutter devices`
```

The app always uses the real camera. If none is found, the camera screen says so.

**The first build on a machine is slow (10–15 min).** The hand-gesture
package (`hand_detection`) brings in OpenCV, which is downloaded and built natively once. Later
builds are normal speed. No CocoaPods is needed.

**On the dev Mac, macOS builds link a prebuilt OpenCV** from `third_party/opencv-dartcv-4.12.0/`
(see its README), so they take about a minute. `pubspec.yaml` points to it by **absolute path**
(`hooks: user_defines: dartcv4: macos: opencv_dir:`). On another Mac, change that path to where
the repo is, or delete the `macos:` block to build OpenCV from source.

**On a Mac, run flutter through `tool/flutter.sh`** (e.g. `tool/flutter.sh run -d macos`,
`tool/flutter.sh test test`). The OpenCV build is cached per `PATH`, and every terminal, editor
and tool has a different `PATH`, so plain `flutter` from a new place rebuilds OpenCV from source
(another 10–15 min). The script always runs flutter with the same short `PATH`. After switching
to it, expect one last rebuild per build type (debug, release, tests).

Hand gestures make the Mac release app about **114 MB** (48 MB zipped), up from 44 MB.

**The full guest flow works:**
1. **Title**
2. **Camera:** countdown, 4 photos, flash, sounds. **Hand gestures** (macOS and iPad): an
   open palm held for about 1 s cuts the countdown to 3 s, and a gold ring fills while the
   palm is held.
3. **Selection:** pick 2 or 4 photos and a frame, with a live preview.
4. **Print:** the guest's strip, then Print Photo.
5. **Share:** the guest's **animated GIF** plays, next to a QR code for their photos. The GIF is
   made from the guest's photos in the background after the camera and saved as
   `animation_*.gif`.

Photos land in the session folder (see below).

**Hand-gesture settings** (build-time `--dart-define`s; fully restart after changing them):

| Setting | Default | Effect |
|---|---|---|
| `GESTURE=off` | `on` | No hand model, no camera frame stream: the camera screen works exactly as before. |
| `AUTO_COUNTDOWN=off` | `on` | The camera screen waits ("Hold up an open hand ✋") and a palm starts a 3 s countdown. Ignored when gestures aren't available, so there's always a countdown. |

Gestures need a camera that streams frames: **macOS and iPad yes, Windows not yet**
(`camera_windows` has no frame stream). On Windows, and if the hand model fails to load, the
app runs normally without gestures.

Example: `flutter run -d macos --dart-define=AUTO_COUNTDOWN=off`

### Event devices (run only)

None of these need Flutter, Xcode or Visual Studio. **Release builds start in kiosk mode:**
- **Full screen.**
- **The screen never sleeps.**
- **Landscape on iPad.**

`flutter run` (debug) stays windowed. Override either way with `--dart-define=KIOSK=true|false`.

| Device | How the operator exits kiosk mode |
|---|---|
| Mac | **⌘Q** (or move the mouse to the top edge to show the menu bar) |
| Windows | **Alt+F4** |
| iPad | Swipe up / Home. For a locked kiosk, use **Guided Access** (Settings → Accessibility) |

#### Mac (any Mac: Intel or Apple Silicon, one universal app)

1. **Build it** on the Mac build machine:
   ```bash
   flutter build macos --release
   ditto -c -k --sequesterRsrc --keepParent \
     "build/macos/Build/Products/Release/flutter_photobooth.app" build/dist/Flutter-Photobooth-macOS.zip
   ```
   Use `ditto`, not Finder's "Compress"; it keeps the app's signature intact.
2. **Copy** `Flutter-Photobooth-macOS.zip` to the other Mac (USB stick, AirDrop…), unzip it, and
   move **`flutter_photobooth.app`** to **Applications**.
3. **The first launch is blocked by Gatekeeper.** The app is only ad-hoc signed (no Apple
   Developer ID), so macOS says it "can't be opened". To allow it, either:
   - double-click it once, then go to **System Settings → Privacy & Security → "Open Anyway"**;
     or
   - in Terminal: `xattr -dr com.apple.quarantine "/Applications/flutter_photobooth.app"`.

   You only do this once per Mac. To avoid it entirely you'd need a paid Apple Developer
   account (Developer ID signing + notarization).
4. **On first run**, allow the **camera** prompt. To print for real, add the SELPHY under
   System Settings → Printers.
5. Photos are saved in
   `~/Library/Containers/com.example.flutterPhotobooth/Data/Documents/photobooth_sessions/`.

#### Windows kiosk

1. **Build it on a Windows PC** (see Windows build machine above). A Mac can't build Windows
   apps:
   ```bat
   flutter build windows --release
   ```
2. **Copy the whole `build\windows\x64\runner\Release\` folder** to the kiosk, e.g. to
   `C:\Photobooth\`. The `.exe` needs the DLLs and the `data\` folder next to it.
3. **Install the Microsoft Visual C++ Redistributable (x64)** on the kiosk, once. It's the free
   "vc_redist.x64.exe" from Microsoft. Without it the app won't start ("VCRUNTIME140.dll was not
   found").
4. Run **`flutter_photobooth.exe`**. Allow camera access (Settings → Privacy & security → Camera →
   "Let desktop apps access your camera").
5. **Optional, to start automatically:** put a shortcut to the `.exe` in the Startup folder
   (Win+R → `shell:startup`).
6. Install the SELPHY CP1500 driver (see Printer notes). Photos are saved in
   `Documents\photobooth_sessions\`.

#### iPad

Verified on an **iPadOS 26** iPad, built with Xcode 16.x.

1. **Use Xcode 16 or newer.** The camera plugin doesn't compile with Xcode 15
   (`AVCaptureSession has no member 'wasInterruptedNotification'`). With several Xcodes installed,
   check and switch:
   ```bash
   xcode-select -p && xcodebuild -version
   sudo xcode-select --switch /Applications/<Xcode 16>.app/Contents/Developer
   ```
   If you build from Xcode's ▶ button, open the project in that same Xcode.
2. **On the iPad, once:** connect by cable, unlock, tap **Trust**. Then **Settings → Privacy &
   Security → Developer Mode** → on → restart → unlock → **Turn On**.
3. **Signing, once:** open `ios/Runner.xcworkspace` → blue **Runner** project → **TARGETS:
   Runner** → **Signing & Capabilities** (All) → **Automatically manage signing** → choose your
   **Team** (a free Apple ID shows as "Personal Team").
4. **Install a release build** (`flutter devices` shows the iPad's id; `-d iPad` also works):
   ```bash
   rm -rf build/ios/iphoneos          # see "Stale debug build" below
   flutter run --release -d iPad --dart-define=DRIVE_SERVER=… --dart-define=DRIVE_API_KEY=…
   ```
   The first time, trust your developer profile on the iPad: **Settings → General → VPN & Device
   Management**. Then the app also opens from the home screen.
   - **Debug mode doesn't work on iPadOS 26 from Xcode 16**: the app installs, but stops with
     `ptrace(PT_TRACE_ME): Operation not permitted` / "Cannot create a FlutterEngine instance in
     debug mode", because Xcode 16 can't attach its debugger to iPadOS 26. Use `--release`
     (or `--profile`). Debug and hot reload on the iPad need Xcode 26 (macOS 15.6+).
   - **Stale debug build:** `flutter run --release` installed the leftover *debug* app from
     `build/ios/iphoneos/` (same error as above) instead of the new one in
     `build/ios/Release-iphoneos/`. Deleting `build/ios/iphoneos` fixes it (`flutter clean` also
     works). Or install the release app directly:
     `xcrun devicectl device install app --device <ipad-id> build/ios/Release-iphoneos/Runner.app`.
   - A free Apple ID's install **expires after 7 days**: reinstall before each event. A paid
     Apple Developer account gives 1-year installs and TestFlight.
   - `DRIVE_SERVER` must be reachable from the iPad: the Render URL or the Mac's network IP, not
     `localhost`.
5. Allow the camera and local-network prompts. The app is landscape-only and full screen.
6. **At events, use Guided Access** to lock the iPad into the app: Settings → Accessibility →
   Guided Access → on (set a passcode); open the app and **triple-click the top (or Home)
   button** → Start. Triple-click again and enter the passcode to leave.

**Camera notes**
- **Windows:** any webcam Windows sees works. Close other apps that use the camera (Teams,
  Zoom, the Camera app); only one app can hold it at a time.
- **Mac:** uses the built-in camera (or the first external one, depending on the configured
  index). If the camera was refused, re-enable it in System Settings → Privacy & Security →
  Camera.
- **iPad:** uses the **front** camera, facing the guests. The permission prompt appears the first
  time; if it was declined, re-enable it in Settings → Privacy & Security → Camera.

**Printing: a separate print server (not part of this app)**

The app doesn't talk to printers. Your separate printer code (`python_parallel_print`, which
shares copies round-robin across all connected Canon SELPHY CP1500s and rotates sheets to
portrait) runs as a small **print server**. The app sends it each finished sheet over the
network. One print PC can serve every booth device, or it can run on the same machine.

- **Contract** (the print server's own; the app sends the same request as
  `curl -X POST http://<print-pc>/print -F "file=@sheet.png" -F "copies=2"`):
  ```
  POST <PRINT_SERVER>/print
  Content-Type: multipart/form-data
    file   = the 300-DPI sheet PNG, as composed — 1800×1200 or 1200×1800, not rotated
             (filename final_composite_<time>.png)
    copies = number of sheets

  → reply 2xx (optional text body)  = accepted
  → anything else (text body)        = error, shown to the guest as "Couldn't print"
  ```
  `copies` is the number of **sheets**: the guest's "Number of prints" (1, 2, 3…), since the
  preview shows the whole sheet. The sheet is also saved as
  `final_composite_*.png` in the session folder before sending.
- **Turning it on:** builds use a **mock printer** (logs only) unless built with:
  ```bash
  flutter build windows --release --dart-define=PRINTER=network --dart-define=PRINT_SERVER=http://192.168.1.50:8765
  # PRINT_SERVER is host + port, e.g. http://print-pc:80; default http://localhost:8765
  ```
- **Network permissions** are already set up: macOS has outgoing network, and iPad has
  local-network HTTP. The first time on iPad, allow the "find devices on your local network"
  prompt.
- **On the print PC:** install the Canon driver and print a Windows test page first. In the
  driver's preferences choose Postcard size (4×6 in / 100×148 mm) and **borderless**. Load
  Postcard paper and ink.

---

## Camera

**Which camera the app opens** (decided at launch):
1. `--dart-define=CAMERA_NAME=…`, if set: the first camera whose name contains it
   (case-insensitive), e.g. `CAMERA_NAME=Logitech`.
2. Otherwise **an external camera first** (a USB webcam or HDMI capture dongle).
3. Then the built-in camera (on iPad: the front camera).
4. **Software cameras (virtual cameras and camera-to-webcam drivers) are skipped** unless they
   are the only cameras, or are named with `CAMERA_NAME`.

Every launch logs the choice in the terminal (also in release builds), for example:
`Camera: 0 Logitech BRIO [external] · 1 Built-in Camera [builtIn] → using 0 Logitech BRIO`.
Debug builds also show the camera's name in the top-left corner of the camera screen. To list
a Mac's cameras yourself: `system_profiler SPCameraDataType`.

The app opens the camera **once, at launch**, and keeps it for every guest. Turn the camera
(and any HDMI source) on **before** starting the app; if it was off, restart the app.

## Where photos are saved

Each guest gets a `session_YYYYmmdd_HHMMSS/` folder holding their photos, every printed sheet
(`final_composite_*.png`, 300 DPI) and the animated `animation_*.gif` of the guest's photos.

| Platform | Folder |
|---|---|
| macOS | `~/Library/Containers/com.example.flutterPhotobooth/Data/Documents/photobooth_sessions/` |
| Windows | `Documents\photobooth_sessions\` |
| iPad | The app's Documents folder |

Folders are never deleted automatically. Clear them out between events if disk space or guest
privacy matters.

## Themes (no rebuild needed)

A **theme** is one folder holding an event's look. Copy it next to the session folders, in
`photobooth_themes/`:

| Platform | Folder |
|---|---|
| macOS | `~/Library/Containers/com.example.flutterPhotobooth/Data/Documents/photobooth_themes/` |
| Windows | `Documents\photobooth_themes\` |
| iPad | The app's Documents folder (`photobooth_themes/`) |

The app creates `photobooth_themes/` on first start. Inside it, one folder per theme:

```
photobooth_themes/
  wedding-2027/
    theme.json        {"name": "Wedding", "colours": {"red": "#1E3A8A", "gold": "#C0C0C0", "pine": "#004400", "background": "#EEF2FF"}}
    background.png    title-screen background (PNG or JPG; 16:9, e.g. 3840×2160)
    background_4x3.png   optional, used on 4:3 screens (iPad)
    frames/           frame images + their .json files (see "Adding a frame design")
    buttons/
      start.png       exactly 1600×796   START artwork (the app draws the ribbon + label)
      timer.png       exactly 474×720    countdown tree (number circle on the lower branches)
      counter.png     exactly 1089×839   photo counter and print-count box
      stepper.png     exactly 252×300    − / + buttons (symbol on the ball)
    sounds/
      bells.wav       countdown bells (.mp3 / .m4a also work)
      shutter.wav     capture sound
    font.ttf          guest-screen font (.otf also works)
```

- **Every file is optional.** Anything missing uses the built-in Christmas look.
- `"colours"`: `red` (buttons, badges, ribbon, timer circle), `gold` (text, borders,
  outlines), `pine`, `background` (screen background), as `#RRGGBB`. Hover and pressed shades
  are worked out from `red`. Leave a colour out to keep the built-in one.
- **`font.ttf` / `font.otf`** replaces DynaPuff on every guest screen. One file; text is drawn
  bold (from the file's bold weight if it is a variable font, otherwise made bold
  automatically). Text sizes are tuned for DynaPuff, so check that a wider font still fits the
  START ribbon, the counter house and the selection hint. **The admin screen always uses the
  system font and the PIN pad the built-in font**, so a strange font never locks you out. A
  broken file means the built-in font plus a warning.
- **Button images must be exactly the listed size**: transparent PNG, cropped to the drawing.
  These are the built-in drawings' sizes, so put the parts the app draws on (label, number,
  symbol) in the same places.
- **Frames in a theme need their `.json`.** A frame without one is skipped (never guessed). If
  no frame is usable, the built-in frames are used.
- A bad file (unreadable, wrong size, broken JSON) never stops the app: that item uses the
  built-in version and a `Theme warning:` line is logged.
- The admin screen (below) also stores **frame settings** in `theme.json`:
  `"frames": {"hidden": ["name"], "default": "name", "bleed": {"name": 3}}` (frames switched
  off, the frame shown first, and pixels each photo grows to cover white window edges). Names
  are file names without the extension. It can also find a new frame's photo windows and save
  its `.json`, and copy the built-in look into a new theme folder as a starting point.

### Admin screen

**Press and hold the top-left corner of the START screen for 3 seconds**, then type the admin
PIN. (The corner is invisible, 200 px square, in the screen's real corner.) After half a
second a white ring starts filling in the corner; keep holding until it's full. Touch, mouse
or a trackpad click all work. In kiosk mode the mouse pointer comes back while the admin
screen is open. After pulling a new version, fully restart the app (a hot reload doesn't load
the themes).

- **Theme:** every theme folder plus "Christmas (built-in)". **Use** switches the whole look at
  once (colours, background, buttons, frames, sounds) and remembers it: the app opens with it
  from then on. Warnings about the theme's files are listed at the top.
  - **Reload** picks up files you've just copied in or changed, including a file replaced under
    the same name (e.g. a new `background.png` or `font.ttf`).
  - **New theme from built-in** copies today's look into a new folder: edit its files from
    there.
  - **Open themes folder** (Mac, Windows) opens `photobooth_themes/` in Finder / Explorer. On
    the iPad use the Files app (below).
- **Frames** (for a theme folder): each frame with its status.
  - **Find photo windows** for a new frame without a `.json`: the app finds the white windows,
    shows them numbered in print order, and **Save slots** writes the `.json`. Check that every
    outline covers its window first; choose how many photos the guest picks with − / +.
  - The switch turns a frame on/off for guests; the star makes it the first (preselected) frame.
  - **Edge bleed** − / + grows every photo by that many pixels so it covers the white edge of
    its window.
  - **Slots** shows a frame's windows (bleed included); **Find again** re-detects them.
- **Admin PIN:** Change PIN (type the new one twice). A red note shows while the built-in PIN
  is still in use.
- **Close** returns to the START screen. Changes apply from the next guest.

**iPad:** the app's folder shows in **Files → On My iPad → Flutter Photobooth** (copy theme
folders there from iCloud Drive, AirDrop or a USB stick), and in **Finder** on a Mac with the
iPad plugged in (sidebar → the iPad → **Files** tab). Guests' session photos are visible there
too; use Guided Access during events so guests can't leave the app. (Needs a build from step 26
on; reinstalling over the old app keeps the folder.)

**Developer override:** `--dart-define=THEME=<folder name>` (e.g.
`tool/flutter.sh run -d macos --dart-define=THEME=wedding-2027`) wins over the saved theme.
The log shows `Theme: <name>, N frames, loaded in … ms` and any warnings.

**Admin PIN:** 6 digits. Until it is changed on the device, it is the one built in with
`--dart-define=ADMIN_PIN=123456`, or **`000000`** if none was given: change it on first use.
A changed PIN is stored hashed in `photobooth_settings.json`; deleting that file brings back
the built-in PIN (and the built-in theme). 5 wrong PINs in a row lock the PIN pad for 60 s.

---

## Assets (for designers)

| Folder | Contents | Rules |
|---|---|---|
| `assets/templates/` | Print frames | **Only frames (and their `.json` files) go here.** Every frame is a 4×6 in sheet at 300 DPI, **1200×1800 or 1800×1200**, PNG or JPG. New designs need a `.json` file: see [Adding a frame design](#adding-a-frame-design). Installed now: the 7 `OCC-Christmas-Strips-*.jpg` strips (4 photos each). The original frames (`photo_frame_horizontal_0N.png` / `photo_frame_vertical_0N.png`, moved out to `~/Downloads/designs/old_templates/`) work without a `.json` if put back. **A 1200×1800 frame without a `.json` loads as the old strip layout without any warning**, so always add one. Any other image here, a frame of the wrong size, or a wrong `.json` stops the app loading frames, with a message naming the file. |
| `assets/swatches/` | Frame-picker circles | `swatch_horizontal_0N.png` / `swatch_vertical_0N.png`, **120×120**, square (the app masks them to a circle). The number matches the frame's. A missing swatch falls back to the frame's colour. |
| `assets/ui/buttons/` | Hand-drawn buttons | `start_trees.png` (START: three pines; the app draws the red START ribbon across the trunks) and `timer_tree.png` (countdown; the app puts the number in a red circle on the lower branches). Transparent PNG, **cropped to the drawing** (an export with empty canvas around it shrinks the art on screen; Claude can trim it). About 2× the on-screen size: START shows ~760 px wide, the timer tree 160 px tall. `gift_button.png` (tried as the regular button, reverted: present but unused), `gingerbread.png` (photo counter and print count, text on the wall), `bauble.png` (− / + of the print count). Originals: `~/Downloads/designs/ui_originals/`. |
| `assets/ui/` | Screen backgrounds, buttons | **Backgrounds: 16:9**, ideally 3840×2160 (1920×1080 minimum). Screens fill without distortion, so on a 4:3 iPad about 12.5 % is cropped from each side: keep logos and key artwork inside the **central 75 % of the width**. *(The current `background_solid.png` is 1.63:1 and cuts the top logo on 16:9 screens; a 16:9 re-export is pending.)* |
| `assets/sounds/` | Bells and shutter `.wav` | |
| `assets/fonts/` | DynaPuff | The app's font everywhere (variable font, drawn at weight 700). |

To replace an image, overwrite the file with the same name, then fully restart the app.

### Adding a frame design

1. **Export the frame at 1200×1800 (portrait) or 1800×1200 (landscape) pixels**: 4×6 in at
   300 DPI. PNG or JPG. Paint the photo windows plain white (the photos are drawn over them).
   Each sheet is cut in half into 2 strips; the two halves may have different artwork.
2. **Make its `.json` file** with the slot finder, which finds the white windows:

   ```bash
   cd tool/find_slots
   dart run find_slots ~/path/to/my_frame.jpg > ~/path/to/my_frame.json
   ```

   It's a separate small package so it doesn't start the app's 10–15 min OpenCV build. The
   result looks like this:

   ```json
   {
     "photos": 4,
     "slots": [[45, 86, 509, 341], [45, 459, 509, 341], …]
   }
   ```

   - `photos`: how many photos the guest picks for this frame (the slot finder uses the number of
     windows in the first column). Frames are offered for that count only.
   - `slots`: each window as `[x, y, width, height]` in frame pixels, in print order: the left
     column top to bottom, then the right column. Slot *i* gets photo *i* mod `photos`, so a
     4-photo frame with 8 windows prints the 4 photos twice, once per strip.
   - Optional `"preview": "half"`: show only the left strip as the preview. The default for
     `.json` frames is the **whole sheet**, since the two strips may differ. The original frames
     always show the left half.
3. **Copy both files into `assets/templates/` with the same name**, e.g. `occ_strips_01.jpg` +
   `occ_strips_01.json`. Remove frames you don't want offered.
4. Fully restart the app, pick photos, and check that every photo sits in its window.

On the selection screen the hint follows the frames: with only 4-photo frames it reads
"Select the print order of the 4 photos" (the order of the taps is the print order). New frames
appear as plain colour circles (the colour at pixel 10,10); swatch images for them aren't
supported yet.

---

## Development

```bash
dart format lib test test_preview
flutter analyze
tool/flutter.sh test test --timeout 60s   # all tests (Mac; plain `flutter` elsewhere)
```

- Tests use a fake camera (`test/support/fake_camera.dart`); the app itself doesn't.
- **Assets look stale in tests after renaming or moving files?** Delete `build/unit_test_assets/`.
  Don't run `flutter clean`, which also deletes the preview renders.
- **macOS or iOS build says "CocoaPods not installed"?**
  - SPM isn't switched on (see [Mac build machine](#mac-build-machine-macos--ipad), step 3), or
  - a `Podfile` came back (e.g. after `flutter create .`). Delete `macos/Podfile` /
    `ios/Podfile`.
- **Build still asks for CocoaPods although no Podfile exists?** Check that
  `macos/Flutter/Flutter-*.xcconfig` and `ios/Flutter/{Debug,Release}.xcconfig` don't contain
  `#include? "Pods/..."` lines. Delete those lines if they do.
- **Build says "FlutterFramework doesn't exist"?** Flutter is too old. Upgrade to 3.47+.
