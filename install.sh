#!/bin/bash
# Builds "MacBit.app" and installs it into /Applications.
# Usage:  ./install.sh            build + install + launch
#         ./install.sh --no-install   just build into ./build
set -euo pipefail
cd "$(dirname "$0")"

if ! xcrun --find swift >/dev/null 2>&1; then
  echo "Swift isn't installed. Run this first, then re-run ./install.sh:"
  echo "    xcode-select --install"
  exit 1
fi

echo "▸ Compiling (first build takes a minute)…"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="build/MacBit.app"
echo "▸ Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/MacBit" "$APP/Contents/MacOS/MacBit"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "▸ Signing (local, ad-hoc)"
codesign --force --deep --sign - "$APP"

if [[ "${1:-}" == "--no-install" ]]; then
  echo "✓ Built: $APP"
  exit 0
fi

DEST="/Applications"
if [[ ! -w "$DEST" ]]; then
  DEST="$HOME/Applications"
  mkdir -p "$DEST"
fi
pkill -x MacBit 2>/dev/null || true
rm -rf "$DEST/MacBit.app"
ditto "$APP" "$DEST/MacBit.app"
echo "✓ Installed to $DEST/MacBit.app"
open "$DEST/MacBit.app"
