#!/bin/bash
# Builds Clippy.app (including nested ClippyHelper.app 24/7 shortcut daemon).
# Usage:
#   ./build.sh            -> builds native Clippy.app in build/
#   ./build.sh install    -> builds native Clippy.app and installs to /Applications
#   ./build.sh release    -> builds Universal (arm64 + x86_64, macOS 14+) Clippy.app,
#                            docs/Clippy.dmg, docs/Clippy-macOS.zip, and docs/version.json (OTA manifest)
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${CLIPPY_VERSION:-1.2.0}"
BUILD_NUM="${CLIPPY_BUILD:-3}"
NOTES="${CLIPPY_NOTES:-Spotlight-style ⌃⌘V wake-up: Quit Clippy exits immediately with no dialog, and pressing ⌃⌘V wakes Clippy right back up anytime via the lightweight ClippyHelper daemon.}"

APP="build/Clippy.app"
HELPER_APP="$APP/Contents/Helpers/ClippyHelper.app"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$HELPER_APP/Contents/MacOS"

# Generate AppIcon.icns
if [ -f scripts/make_icon.swift ]; then
  swift scripts/make_icon.swift
  iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
  rm -rf build/AppIcon.iconset
fi

if [ "${1:-}" = "release" ]; then
  echo "Compiling Universal binaries v${VERSION} (build ${BUILD_NUM}, arm64 + x86_64 for macOS 14.0+)..."
  swiftc -O -target arm64-apple-macos14.0 Sources/*.swift -o build/Clippy-arm64 &
  P1=$!
  swiftc -O -target x86_64-apple-macos14.0 Sources/*.swift -o build/Clippy-x86_64 &
  P2=$!
  swiftc -O -target arm64-apple-macos14.0 Helper/main.swift Sources/Store.swift -o build/Helper-arm64 &
  P3=$!
  swiftc -O -target x86_64-apple-macos14.0 Helper/main.swift Sources/Store.swift -o build/Helper-x86_64 &
  P4=$!
  wait "$P1" "$P2" "$P3" "$P4"

  lipo -create build/Clippy-arm64 build/Clippy-x86_64 -output "$APP/Contents/MacOS/Clippy"
  lipo -create build/Helper-arm64 build/Helper-x86_64 -output "$HELPER_APP/Contents/MacOS/ClippyHelper"
  rm -f build/Clippy-arm64 build/Clippy-x86_64 build/Helper-arm64 build/Helper-x86_64
else
  ARCH="$(uname -m)"
  swiftc -O -target "${ARCH}-apple-macos14.0" Sources/*.swift -o "$APP/Contents/MacOS/Clippy" &
  P1=$!
  swiftc -O -target "${ARCH}-apple-macos14.0" Helper/main.swift Sources/Store.swift -o "$HELPER_APP/Contents/MacOS/ClippyHelper" &
  P2=$!
  wait "$P1" "$P2"
fi

cat > "$HELPER_APP/Contents/Info.plist" <<HPL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>ClippyHelper</string>
<key>CFBundleExecutable</key><string>ClippyHelper</string>
<key>CFBundleIdentifier</key><string>local.chisom.clippy.helper</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>${VERSION}</string>
<key>CFBundleVersion</key><string>${BUILD_NUM}</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
HPL

cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Clippy</string>
<key>CFBundleDisplayName</key><string>Clippy</string>
<key>CFBundleExecutable</key><string>Clippy</string>
<key>CFBundleIdentifier</key><string>local.chisom.clippy</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>${VERSION}</string>
<key>CFBundleVersion</key><string>${BUILD_NUM}</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
<key>LSUIElement</key><true/>
<key>NSHumanReadableCopyright</key><string>Copyright © 2026 Joseph Chisom Ofonagoro. MIT License.</string>
</dict></plist>
PL

# Sign inner helper first with its own identifier, then outer app
codesign --force --identifier local.chisom.clippy.helper -s - "$HELPER_APP"
codesign --force --identifier local.chisom.clippy -s - "$APP"
echo "Built $APP (v${VERSION}, build ${BUILD_NUM})"

if [ "${1:-}" = "install" ]; then
  if pgrep -x "Clippy" >/dev/null 2>&1; then killall Clippy || true; fi
  if pgrep -x "ClippyHelper" >/dev/null 2>&1; then killall ClippyHelper || true; fi
  sleep 0.4
  rm -rf /Applications/Clippy.app
  cp -R "$APP" /Applications/
  xattr -cr /Applications/Clippy.app 2>/dev/null || true
  echo "Installed to /Applications/Clippy.app"
fi

if [ "${1:-}" = "release" ]; then
  mkdir -p docs
  rm -f docs/Clippy-macOS.zip docs/Clippy.dmg

  # 1) Create ZIP archive preserving resource forks & signatures
  ditto -c -k --sequesterRsrc --keepParent "$APP" docs/Clippy-macOS.zip

  # 2) Compute SHA-256 of Clippy-macOS.zip and write OTA manifest docs/version.json
  SHA256="$(shasum -a 256 docs/Clippy-macOS.zip | awk '{print $1}')"
  cat > docs/version.json <<JSON
{
  "version": "${VERSION}",
  "build": ${BUILD_NUM},
  "zip_url": "https://abumchisom.github.io/clippy/Clippy-macOS.zip",
  "sha256": "${SHA256}",
  "notes": "${NOTES}"
}
JSON

  # 3) Create drag-to-Applications DMG
  DMG_STAGE="build/dmg_stage"
  rm -rf "$DMG_STAGE"
  mkdir -p "$DMG_STAGE"
  cp -R "$APP" "$DMG_STAGE/Clippy.app"
  ln -s /Applications "$DMG_STAGE/Applications"
  hdiutil create -volname "Clippy" -srcfolder "$DMG_STAGE" -ov -format UDZO docs/Clippy.dmg >/dev/null
  rm -rf "$DMG_STAGE"

  echo "Packaged Universal release artifacts + OTA manifest:"
  ls -lh docs/Clippy.dmg docs/Clippy-macOS.zip docs/version.json
  cat docs/version.json
fi
