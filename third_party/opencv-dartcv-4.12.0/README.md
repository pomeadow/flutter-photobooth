# Prebuilt OpenCV 4.12.0 for dartcv4 (macOS)

OpenCV `core` + `imgproc` as static libraries, built by `dartcv4` 2.3.3's own
from-source build on the dev Mac and copied here, so macOS builds link it instead
of compiling OpenCV (10–15 min) each time the hooks cache misses.

- `macos-x64/`, `macos-arm64/`: the per-architecture installs.
- `OpenCVConfig.cmake`: picks one by `CMAKE_OSX_ARCHITECTURES` (universal release
  builds run the hook once per architecture).
- Used through `pubspec.yaml` → `hooks.user_defines.dartcv4.macos.opencv_dir`.
  CMake ignores relative paths there, so it is an **absolute path**: on another
  machine or checkout, change it (or delete the `macos:` block to build from source).
- `OpenCVModules-release.cmake` had its file checks removed for libraries that
  were never built (libwebp, libpng, protobuf, quirc: imgcodecs, dnn and
  objdetect are excluded).

Rebuild only if `dartcv4` changes its pinned OpenCV version: delete the `macos:`
block, build once for each architecture, and copy
`.dart_tool/hooks_runner/shared/dartcv4/build/<id>/install` here again.
