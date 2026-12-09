#!/usr/bin/env bash
# Runs flutter with a fixed environment, so OpenCV's native build is reused.
#
# The OpenCV build (dartcv4, via hand_detection) is cached per PATH, HOME and
# TMPDIR value. Terminals, editors and tools all have different PATHs, and
# each difference means a 10–15 min rebuild from source. This script always
# passes the same short PATH and the user's own temp dir.
#
# Use it in place of `flutter` on macOS, e.g.:
#   tool/flutter.sh run -d macos
#   tool/flutter.sh test test --timeout 60s
#   tool/flutter.sh build macos --release
set -euo pipefail

flutter_cmd="$(command -v flutter || true)"
if [[ -z "$flutter_cmd" ]]; then
  echo "flutter not found on PATH" >&2
  exit 1
fi
# Canonical folder (no trailing slash, symlinks resolved), so it never varies.
flutter_bin="$(cd "$(dirname "$flutter_cmd")" && pwd -P)"

path="$flutter_bin"
# Homebrew on Apple Silicon. /usr/local/bin covers Intel Homebrew and the
# CMake installer. MacPorts (/opt/local) stays out on purpose.
[[ -d /opt/homebrew/bin ]] && path="$path:/opt/homebrew/bin"
path="$path:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

tmp="${TMPDIR:-/tmp}"
if command -v getconf >/dev/null && getconf DARWIN_USER_TEMP_DIR >/dev/null 2>&1; then
  tmp="$(getconf DARWIN_USER_TEMP_DIR)"
fi

# Point dartcv4 at the prebuilt OpenCV in this checkout. dartcv4 passes
# `opencv_dir` to CMake as written, and CMake ignores relative paths there, so
# pubspec.yaml needs an absolute path: resolve it here for wherever the repo
# is, and rewrite the line only when it differs.
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
opencv="$root/third_party/opencv-dartcv-4.12.0"
pubspec="$root/pubspec.yaml"
if [[ -f "$opencv/OpenCVConfig.cmake" ]] &&
  grep -q '^ *opencv_dir: .*opencv-dartcv-' "$pubspec" &&
  ! grep -qF "opencv_dir: $opencv" "$pubspec"; then
  sed -i '' -E "s#^( *opencv_dir: ).*opencv-dartcv-[^ ]*#\\1$opencv#" "$pubspec"
  echo "tool/flutter.sh: opencv_dir → $opencv" >&2
fi

exec env PATH="$path" TMPDIR="$tmp" "$flutter_bin/flutter" "$@"
