#!/usr/bin/env bash
# Claudeometer — one-command installer.
#
# Builds the trimmed Claude Code usage menu-bar app from source, ad-hoc signs it
# (no Apple Developer account needed), installs it to /Applications, enables
# launch-at-login, and starts it. No Xcode required — uses `swiftc` from the
# macOS Command Line Tools.
#
# Run from a clone:        ./install.sh
# Or straight from GitHub: curl -fsSL https://raw.githubusercontent.com/M-Usman10/Claudeometer/main/install.sh | bash
set -euo pipefail

REPO="https://github.com/M-Usman10/Claudeometer.git"
APP_NAME="Headroom.app"                 # bundle id sh.walls.headroom (kept from upstream)
VERSION="0.3.5-claudeometer"
DEST="/Applications/$APP_NAME"

command -v swiftc >/dev/null 2>&1 || {
  echo "error: swiftc not found. Install the Command Line Tools first:  xcode-select --install" >&2
  exit 1
}

# Build from the current checkout if we're inside it; otherwise clone a throwaway copy.
CLEAN=""
if [ -d "app/Sources/Headroom" ]; then
  SRC="$(pwd)"
elif [ -d "$(dirname "${BASH_SOURCE[0]:-$0}")/app/Sources/Headroom" ]; then
  SRC="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
else
  SRC="$(mktemp -d)/Claudeometer"
  echo "==> Cloning $REPO"
  git clone --depth 1 "$REPO" "$SRC"
  CLEAN="$(dirname "$SRC")"
fi
cd "$SRC/app"

BUILD="$(mktemp -d)"
trap '[ -n "$CLEAN" ] && rm -rf "$CLEAN"; rm -rf "$BUILD"' EXIT

echo "==> Building (universal where the SDK allows, else native arch)…"
SLICES=()
for triple in arm64-apple-macosx13.0 x86_64-apple-macosx13.0; do
  out="$BUILD/Headroom-${triple%%-*}"
  if swiftc -O -target "$triple" -o "$out" Sources/Headroom/*.swift 2>/dev/null; then
    SLICES+=("$out")
  fi
done
[ "${#SLICES[@]}" -gt 0 ] || { echo "error: build failed for all architectures" >&2; exit 1; }

mkdir -p "$BUILD/$APP_NAME/Contents/MacOS" "$BUILD/$APP_NAME/Contents/Resources"
if [ "${#SLICES[@]}" -gt 1 ]; then
  lipo -create "${SLICES[@]}" -output "$BUILD/$APP_NAME/Contents/MacOS/Headroom"
else
  cp "${SLICES[0]}" "$BUILD/$APP_NAME/Contents/MacOS/Headroom"
fi
cp Resources/Headroom.icns "$BUILD/$APP_NAME/Contents/Resources/"
cat > "$BUILD/$APP_NAME/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>sh.walls.headroom</string>
    <key>CFBundleName</key><string>Headroom</string>
    <key>CFBundleExecutable</key><string>Headroom</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>CFBundleIconFile</key><string>Headroom</string>
    <key>NSHumanReadableCopyright</key><string>headroom.walls.sh</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$BUILD/$APP_NAME" >/dev/null 2>&1
echo "==> Built $(lipo -archs "$BUILD/$APP_NAME/Contents/MacOS/Headroom")"

echo "==> Installing to $DEST"
killall Headroom 2>/dev/null && sleep 1 || true
if [ -d "$DEST" ]; then
  BAK="$HOME/Desktop/Headroom.app.bak-$(date +%Y%m%d-%H%M%S)"
  cp -R "$DEST" "$BAK"
  echo "    backed up existing app -> $BAK"
  rm -rf "$DEST"
fi
cp -R "$BUILD/$APP_NAME" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true   # skip the Gatekeeper prompt for a local build

open "$DEST"
echo "==> Done. Claudeometer is live in your menu bar (CC <session %>) and set to launch at login."
