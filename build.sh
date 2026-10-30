#!/usr/bin/env bash
# Builds build/MacPulse.app (Release, arm64, macOS 13+) with only the Swift toolchain.
# Usage: ./build.sh [--install]   (--install copies the app to /Applications)
set -euo pipefail

cd "$(dirname "$0")"
APP="build/MacPulse.app"
BIN="$APP/Contents/MacOS/MacPulse"

SDK="$(xcrun --sdk macosx --show-sdk-path)"
FLAGS=(
  -O -wmo -swift-version 6
  -target arm64-apple-macos13.0
  -sdk "$SDK"
  -parse-as-library
  -import-objc-header Sources/MacPulse-Bridging.h
  -Xlinker -dead_strip
)

# Some Command Line Tools installs keep a stale 2023 `swift/module.modulemap` next to the
# current `bridging.modulemap`; both define `SwiftBridging` and break every SwiftUI import.
# Hide the stale file through a VFS overlay instead of modifying the system toolchain.
TOOLCHAIN_INCLUDE="$(dirname "$(xcrun --find swiftc)")/../include/swift"
if [[ -f "$TOOLCHAIN_INCLUDE/module.modulemap" && -f "$TOOLCHAIN_INCLUDE/bridging.modulemap" ]]; then
  mkdir -p build/vfs
  : > build/vfs/empty.modulemap
  TOOLCHAIN_INCLUDE="$(cd "$TOOLCHAIN_INCLUDE" && pwd -P)"
  cat > build/vfs/overlay.yaml <<EOF
{ "version": 0, "case-sensitive": "false", "roots": [ { "type": "directory", "name": "$TOOLCHAIN_INCLUDE",
  "contents": [ { "type": "file", "name": "module.modulemap", "external-contents": "$PWD/build/vfs/empty.modulemap" } ] } ] }
EOF
  FLAGS+=(-vfsoverlay build/vfs/overlay.yaml)
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Resources/Info.plist "$APP/Contents/Info.plist"

echo "Compiling…"
swiftc "${FLAGS[@]}" Sources/*.swift -o "$BIN"
strip -x "$BIN"

# Ad-hoc signature: required on Apple Silicon and by SMAppService (launch at login).
codesign --force --sign - "$APP"

echo "Built $APP ($(du -sh "$APP" | cut -f1))"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x MacPulse 2>/dev/null || true
  rm -rf /Applications/MacPulse.app
  cp -R "$APP" /Applications/
  echo "Installed /Applications/MacPulse.app"
fi
