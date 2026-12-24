# Flutter Photobooth

A Christmas event photobooth for touchscreens: a Flutter port of the Python/PySide6 app
`py-photobooth`. Targets: **macOS** (development), **Windows** (event kiosk), **iPad**.

> **Status:** tested on macOS and the iPad (camera, hand gestures, the guest flow, themes, admin
> screen), with the tethered camera through the camera server, and on the real
> printers. Untested: the Windows kiosk build (camera, full screen). Design decisions:
> `CLAUDE.md`. Themes and frame designs: [assets/README.md](assets/README.md).

- [Guest flow](#guest-flow)
- [Build settings](#build-settings)
- [Setup](#setup)
- [Event devices](#event-devices)
- [Camera](#camera)
- [Printing](#printing)
- [Where photos are saved](#where-photos-are-saved)
- [Admin screen](#admin-screen)
- [Development](#development)

---

## Guest flow

1. **Title:** START.
2. **Camera:** a 10 s countdown before each of 4 photos (timer sound from 3 s), flash, shutter.
   **Hand gestures** (macOS, iPad): an open palm held ~1 s cuts the countdown to 2 s, with a
   gold ring filling meanwhile. The hand must fill ~15 % of the picture's height.
3. **Pick your look** (optional): Original, Black & White, Sepia, Warm, Cool, then the
   film looks: Velvia 100, Kodachrome, Portra 400, Polaroid, Kodak T-Max. Applies to the photos on
   the print and in the GIF, not the frame.
4. **Choose a template:** photos tapped in print order (or **Select all**: the order taken), a
   frame, and a live preview (tap for a close-up). **Back to Looks** returns to step 3.
5. **Print:** the number of prints (up to 10) and the guest's **name** (on-screen keyboard;
   required; sent to the print server), then Print Photo.
6. **Share:** the guest's animated GIF and a QR code to their photos on Google Drive.
   **Done**, or 60 s, returns to the title.

- **Start Over** (bottom left on steps 3–5) asks first.
- The GIF is made from all 4 photos in the chosen look while the guest chooses, and saved and
  uploaded at Print. Start Over before Print leaves no GIF.
- The final sheet is uploaded when saved, even if printing fails.

## Build settings

Passed as `--dart-define=NAME=value`; a full restart applies them.

| Setting | Default | Effect |
|---|---|---|
| `KIOSK` | `true` in release, `false` in debug | Full screen, screen never sleeps, landscape on iPad |
| `PRINTER` | `mock` | Starting value of the admin's printer choice; `network` sends sheets to `PRINT_SERVER` (see [Printing](#printing)) |
| `PRINT_SERVER` | `http://localhost:8765` | Starting print server address |
| `CAPTURE` | `off` | Starting value of **Take photos with the camera server** (see [Camera server](#camera-server)) |
| `CAPTURE_SERVER` | `http://photobooth-mac.local:8767` | Starting camera server address |
| `DRIVE_SERVER` | empty = off | Starting Drive upload server for the QR code |
| `DRIVE_API_KEY` | none | Starting API key, sent as `X-Api-Key`; missing = the server answers 401 |
| `GIF` | `on` | `off`: no GIF made, saved, shown or uploaded |
| `CAMERA_NAME` | none | Use the first camera whose name contains this |
| `THEME` | none | Theme folder to use, over the saved one |
| `ADMIN_PIN` | `000000` | Admin PIN until changed on the device |
| `GESTURE` | `on` | Starting value of the admin's **Hand gestures** switch; `off` loads no hand model |
| `AUTO_COUNTDOWN` | `on` | Starting value of **Auto countdown**; `off`: each photo starts with a palm or **Capture** |
| `FILTERS` | `on` | Starting value of **Colour looks** |

The switch, printer, camera server and Drive settings only apply until the admin changes them on
that device.

**These values are compiled into the app**, `DRIVE_API_KEY` included: anyone with the built app can
extract them. A build without the key gets it on the device, under Admin → **Connections**.

Example: `tool/flutter.sh run -d macos --dart-define=AUTO_COUNTDOWN=off`

---

## Setup

| To… | You need |
|---|---|
| Build or run the **macOS** app | [Mac build machine](#mac-build-machine-macos--ipad) |
| Build or install the **iPad** app | [Mac build machine](#mac-build-machine-macos--ipad) |
| Build the **Windows** app | [Windows build machine](#windows-build-machine) |
| Run the app at an event | [Event devices](#event-devices) (no developer tools) |

### Mac build machine (macOS + iPad)

1. **Flutter 3.47+** (developed on 3.50): https://docs.flutter.dev/get-started/install/macos.
   Flutter is phasing out Intel Macs for building.
2. **Xcode** from the App Store, then once: `sudo xcodebuild -runFirstLaunch`.
3. **Swift Package Manager** on, once per user (no CocoaPods; the project has no `Podfile`;
   don't run `pod install`):
   ```bash
   flutter config --enable-swift-package-manager
   ```
4. `flutter doctor`: the *Flutter* and *Xcode* lines must pass. "CocoaPods not installed" and
   Android can be ignored.
5. **iPad only:** an Apple ID in Xcode → Settings → Accounts. A free Apple ID's install expires
   after 7 days; a paid account removes the expiry and adds TestFlight.
6. Optional: an iOS Simulator runtime (Xcode → Settings → Platforms, several GB).

### Windows build machine

1. **Flutter 3.47+**: https://docs.flutter.dev/get-started/install/windows.
2. **Visual Studio 2022** (not VS Code) with **"Desktop development with C++"**.
3. **Git.**
4. `flutter doctor`: the *Visual Studio* line must pass.

### Getting it running

```bash
flutter pub get
flutter analyze             # "No issues found!"
tool/flutter.sh run -d macos   # or -d windows, or an iPad id from `flutter devices`
```

- **On a Mac, run flutter through `tool/flutter.sh`.** It fixes `PATH`/`TMPDIR`; plain
  `flutter` from another terminal or editor rebuilds OpenCV from source (10–15 min).
- **OpenCV:** the hand-gesture package builds OpenCV natively on the first build (10–15 min);
  later builds reuse it until `flutter clean`. `third_party/opencv-dartcv-4.12.0/` holds a
  prebuilt copy for macOS (~1 min builds), used when `pubspec.yaml` →
  `hooks: user_defines: dartcv4: macos: opencv_dir:` holds its **absolute path** (commented out
  in the repo).
- The Mac release app is ~114 MB (48 MB zipped).

---

## Event devices

Release builds start in kiosk mode; `flutter run` stays windowed.

| Device | Exit kiosk mode |
|---|---|
| Mac | **⌘Q** (or the menu bar at the top edge) |
| Windows | **Alt+F4** |
| iPad | Swipe up / Home; **Guided Access** locks it |

### Mac (Intel or Apple Silicon, one universal app)

1. Build and zip (`ditto` keeps the signature; Finder's Compress doesn't):
   ```bash
   tool/flutter.sh build macos --release
   ditto -c -k --sequesterRsrc --keepParent \
     "build/macos/Build/Products/Release/flutter_photobooth.app" build/dist/Flutter-Photobooth-macOS.zip
   ```
2. On the event Mac: unzip, move **`flutter_photobooth.app`** to **Applications**.
3. First launch, once per Mac (ad-hoc signed, no Developer ID): **System Settings → Privacy &
   Security → Open Anyway**, or
   `xattr -dr com.apple.quarantine "/Applications/flutter_photobooth.app"`.
4. Allow the **camera** prompt.

### Windows kiosk

**Untested:** not built yet. Check the camera, full screen and Alt+F4 on the first build.

1. On a Windows PC: `flutter build windows --release`.
2. Copy the whole `build\windows\x64\runner\Release\` folder to the kiosk (e.g. `C:\Photobooth\`).
3. Install the **Microsoft Visual C++ Redistributable (x64)** (`vc_redist.x64.exe`) once; without
   it: "VCRUNTIME140.dll was not found".
4. Run **`flutter_photobooth.exe`**; allow camera access (Settings → Privacy & security → Camera →
   "Let desktop apps access your camera").
5. Optional autostart: a shortcut in `shell:startup` (Win+R).

### iPad

Verified on iPadOS 26, built with Xcode 16.x.

1. **Xcode 16+** (Xcode 15 fails: `AVCaptureSession has no member 'wasInterruptedNotification'`):
   ```bash
   xcode-select -p && xcodebuild -version
   sudo xcode-select --switch /Applications/<Xcode 16>.app/Contents/Developer
   ```
2. iPad, once: cable, unlock, **Trust**; **Settings → Privacy & Security → Developer Mode** → on →
   restart → **Turn On**.
3. Signing, once: `ios/Runner.xcworkspace` → **Runner** target → **Signing & Capabilities** →
   **Automatically manage signing** → your **Team**.
4. Install a **release** build:
   ```bash
   rm -rf build/ios/iphoneos
   tool/flutter.sh run --release -d <ipad-id> --dart-define=DRIVE_SERVER=… --dart-define=DRIVE_API_KEY=…
   ```
   - First time: **Settings → General → VPN & Device Management** → trust the profile.
   - Debug builds don't run on iPadOS 26 with Xcode 16 (`ptrace(PT_TRACE_ME): Operation not
     permitted`); debug needs Xcode 26 (macOS 15.6+).
   - Without `rm -rf build/ios/iphoneos`, a leftover debug build can be installed instead. Or
     install directly: `xcrun devicectl device install app --device <ipad-id>
     build/ios/Release-iphoneos/Runner.app`.
   - `<ipad-id>`: from `flutter devices`.
   - `DRIVE_SERVER` must be reachable from the iPad (not `localhost`).
   - Installing over the app keeps its themes, settings and sessions; deleting the app deletes
     them. A new iPad starts empty: copy the theme folder, then set the PIN and **Connections**.
   - GitHub releases can't install on an iPad: the app is signed per device.
5. Allow the camera and local-network prompts.
6. At events: **Guided Access** (Settings → Accessibility → Guided Access, with a passcode); in the
   app, triple-click the top or Home button → Start.

---

## Camera

**Choice at launch:**
1. `CAMERA_NAME`, if set (case-insensitive substring).
2. An external camera (USB webcam, HDMI capture).
3. The built-in camera (iPad: front).
4. Virtual cameras and camera-to-webcam drivers only if nothing else, or by `CAMERA_NAME`.

- The log shows the choice, e.g. `Camera: 0 Logitech BRIO [external] · 1 Built-in Camera
  [builtIn] → using 0 Logitech BRIO`. Debug builds also show the name on the camera screen.
  Mac cameras: `system_profiler SPCameraDataType`.
- The camera opens **once, at launch**: switch it (and any HDMI source) on first, or restart the
  app.

| Platform | Notes |
|---|---|
| Mac | USB webcams work. Refused camera: System Settings → Privacy & Security → Camera |
| iPad | USB-C webcams need **iPadOS 17+**, plugged in before launch (`ios/Runner/PhotoboothCamera.swift`). Unplugging shows "Camera problem" until a restart. Refused camera: Settings → Flutter Photobooth → Camera |
| Windows | Not built yet. Every camera Windows sees should be listed. One app holds the camera at a time (close Teams, Zoom, Camera) |
| Android | Not a target; USB webcams only on devices with external-camera support |

### Camera server

Photos can come from a real camera tethered over USB to a Mac running
py-capture-server (`~/PROJECTS/py-capture-server`, setup in its README), while the
preview and hand gestures stay on the device's own camera (e.g. an HDMI capture dongle):

```
camera ──HDMI──▶ dongle ──▶ iPad (preview, gestures)
   └────USB────▶ Mac: POST /capture → JPEG (2000 px, or MAX_SIZE)
```

- **On:** Admin → **Connections** → **Take photos with the camera server**, with the address
  (`http://<mac-local-hostname>.local:8767`); **Test** shows the camera's name.
- At 0 the flash and shutter play at once, "Saving your photo…" shows until the JPEG arrives
  (~2 s), then the next countdown starts.
- **Fallback:** the preview frame from the same moment is saved when the server fails or takes
  over 6 s; the log says `Remote capture failed: …`.
- The Mac and the device must be on the same Wi-Fi.
- **Connection order:** camera on → USB → start the server (`Camera connected: …`) → HDMI → open
  the app.
- The preview goes black for a moment at each shot: that's the camera taking the photo.
- **Checking the source:** each photo from the camera server logs `Captured …` on the server.
  The session's photos have the server's size (e.g. 3000×2000), not the preview's.
- Camera not answering: see Troubleshooting in the py-capture-server README.

---

## Printing

The app sends each sheet to a separate **print server**, which drives the printers. One print PC
can serve every booth.

```
POST <PRINT_SERVER>/print            (multipart/form-data)
  file   = the 300-DPI sheet PNG as composed: 1800×1200 or 1200×1800, not rotated
           (filename final_composite_<time>.png)
  copies = number of sheets (the guest's "Number of prints")
  name   = the guest's name (UTF-8, one line, ≤ 20 characters)
→ 2xx = accepted; anything else = "Couldn't print"
```

Same as `curl -X POST http://<print-pc>/print -F "file=@sheet.png" -F "copies=2" -F "name=Mary Tan"`.

- **On:** Admin → **Connections** → **Print server** with its address (**Test** checks it
  answers), or `--dart-define=PRINTER=network --dart-define=PRINT_SERVER=http://<print-pc>:8765`
  as the starting value.
- **Mock** (default): prints nothing; logs each job and saves the received sheet as
  `mock_print_<time>.png` in the session folder.
- **Name:** A–Z, space, hyphen, title case ("Mary-Jane Tan"). Print stays disabled until one is
  typed, mock included.
- **Print PC:** printer driver installed, a Windows test page printed, Postcard size (4×6 in /
  100×148 mm), **borderless**.
- **Edges cut off:** give the frame a print version with margins
  ([assets/README.md](assets/README.md#print-versions-optional)). Guests see the frame; the
  printer gets the print version.
- macOS and iPad network permissions are set; the iPad asks once for local-network access.

---

## Where photos are saved

One `session_YYYYmmdd_HHMMSS/` folder per guest: photos, each sheet (`final_composite_*.png`,
300 DPI), the GIF (`animation_*.gif`), and with the mock printer `mock_print_*.png`.

| Platform | Folder |
|---|---|
| macOS | `~/Library/Containers/com.example.flutterPhotobooth/Data/Documents/photobooth_sessions/` |
| Windows | `Documents\photobooth_sessions\` |
| iPad | The app's Documents folder |

Folders are never deleted automatically.

**iPad:** the app's folder (sessions and themes) shows in **Files → On My iPad → Flutter
Photobooth** and in **Finder** on a connected Mac (the iPad → **Files** tab).

---

## Admin screen

**Hold the top-left corner of the START screen for 3 s** (invisible, 200 px; a white ring fills
from 0.5 s), then type the PIN. The mouse pointer shows while it's open, also in kiosk mode.

- **Theme:** the theme folders plus "Christmas (built-in)".
  - **Use** switches the look and keeps it after restarts. Warnings about the theme's files are
    listed at the top.
  - **Reload** picks up new or replaced files.
  - **New theme from built-in** copies the built-in look into a new folder.
  - **Open themes folder** (Mac, Windows) opens `photobooth_themes/`.
- **Frames** (theme folders only):
  - **Find photo windows** finds white or transparent windows, numbered in print order; − / +
    sets the photo count; **Save slots** writes the `.json`.
  - **Slots** shows a frame's windows; **Find again** re-detects them.
  - The switch hides a frame; the star makes it the first frame.
  - Print versions are listed indented under their frame.
- **Guest options** (from the next guest; saved in `photobooth_settings.json`):
  - **Colour looks:** shows or skips "Pick your look".
  - **Hand gestures:** palm control. The first switch-on loads the hand model. Greyed out on
    Windows.
  - **Auto countdown:** off = each photo starts with a palm or **Capture**.
- **Connections** (from the next guest; saved in `photobooth_settings.json`):
  - **Camera server:** on/off and address, **Test** (see [Camera server](#camera-server)).
  - **Printer:** Mock or Print server, the address, **Test**.
  - **Drive upload:** on/off, the server address, the API key (hidden; the eye shows it),
    **Test** (checks the server and the key; uploads nothing). The key is stored as plain text
    in `photobooth_settings.json`, which the iPad's Files app shows: use Guided Access during
    the event.
- **Admin PIN:** 6 digits, changed here (typed twice). A red note shows while the built-in PIN is
  in use. Stored hashed in `photobooth_settings.json`; deleting that file restores the built-in
  PIN and theme. 5 wrong PINs lock the pad for 60 s.
- **Close** returns to START.

The log shows `Theme: <name>, N frames, loaded in … ms` and any warnings. After pulling a new
version, fully restart (hot reload doesn't reload themes).

---

## Development

```bash
dart format lib test test_preview
flutter analyze
tool/flutter.sh test test --timeout 60s
```

- Tests use a fake camera (`test/support/fake_camera.dart`); the app has none.
- Stale assets in tests: delete `build/unit_test_assets/` (not `flutter clean`, which also deletes
  the native build cache and preview renders).
- "CocoaPods not installed": SPM is off (Setup step 3), or a `Podfile` came back (delete
  `macos/Podfile` / `ios/Podfile`).
- Still asks for CocoaPods with no Podfile: delete `#include? "Pods/..."` lines from
  `macos/Flutter/Flutter-*.xcconfig` and `ios/Flutter/{Debug,Release}.xcconfig`.
- "FlutterFramework doesn't exist": Flutter is older than 3.47.

---

## Credits

- **Film looks:** the colour tables in `assets/luts/` come from the
  [RawTherapee Film Simulation Collection](http://rawpedia.rawtherapee.com/Film_Simulation)
  (2015-09-20) by Pat David, Pavlov Dmitry and Michael Ezra, licensed under
  [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The files are renamed, otherwise
  unchanged. Film names are trademarks of their owners, who are not affiliated with this project.

  | Look | File | Original name | Blended |
  |---|---|---|---|
  | Film (Velvia 100) | `fuji_velvia_100.png` | Fuji Velvia 100 Generic | 80 % |
  | Film (Kodachrome) | `kodak_kodachrome_64.png` | Kodak Kodachrome 64 | 80 % |
  | Film (Portra 400) | `kodak_portra_400.png` | Kodak Portra 400 2 | 80 % |
  | Film (Polaroid) | `polaroid_px_680.png` | Polaroid PX-680 2 - | 80 % |
  | Film (Kodak T-Max) | `kodak_tmax_3200.png` | Kodak TMAX 3200 3 Alt | 100 % |
