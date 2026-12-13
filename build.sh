#!/bin/bash
# Builds Clippy.app.
# Usage:
#   ./build.sh            -> builds native Clippy.app in build/
#   ./build.sh install    -> builds native Clippy.app and installs to /Applications
#   ./build.sh release    -> builds Universal (arm64 + x86_64, macOS 14+) Clippy.app,
#                            docs/Clippy.dmg, docs/Clippy-macOS.zip, and docs/version.json (OTA manifest)
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${CLIPPY_VERSION:-1.1.0}"
BUILD_NUM="${CLIPPY_BUILD:-2}"
NOTES="${CLIPPY_NOTES:-Always-on background LaunchAgent (⌃⌘V stays active across restarts & when hiding menu icon) plus 100% local privacy with SHA-256 verified OTA auto-updates.}"
APP="build/Clippy.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Generate AppIcon.icns
if [ -f scripts/make_icon.swift ]; then
  swift scripts/make_icon.swift
  iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
  rm -rf build/AppIcon.iconset
fi

if [ "${1:-}" = "release" ]; then
  echo "Compiling Universal binary v${VERSION} (build ${BUILD_NUM}, arm64 + x86_64 for macOS 14.0+)..."
  swiftc -O -target arm64-apple-macos14.0 Sources/*.swift -o build/Clippy-arm64 &
  PID_ARM=$!
  swiftc -O -target x86_64-apple-macos14.0 Sources/*.swift -o build/Clippy-x86_64 &
  PID_X86=$!
  wait "$PID_ARM"
  wait "$PID_X86"
  lipo -create build/Clippy-arm64 build/Clippy-x86_64 -output "$APP/Contents/MacOS/Clippy"
  rm -f build/Clippy-arm64 build/Clippy-x86_64
else
  swiftc -O -target "$(uname -m)-apple-macos14.0" Sources/*.swift -o "$APP/Contents/MacOS/Clippy"
fi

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

codesign --force --deep --identifier local.chisom.clippy -s - "$APP"
echo "Built $APP (v${VERSION}, build ${BUILD_NUM})"

if [ "${1:-}" = "install" ]; then
  if pgrep -x "Clippy" >/dev/null 2>&1; then killall Clippy || true; sleep 0.4; fi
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
