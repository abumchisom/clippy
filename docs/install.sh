#!/bin/bash
# Clippy 1-Line macOS Installer
# Usage: curl -fsSL https://abumchisom.github.io/clippy/install.sh | bash
set -euo pipefail

ZIP_URL="${CLIPPY_ZIP_URL:-https://abumchisom.github.io/clippy/Clippy-macOS.zip}"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "⬇️  Downloading Clippy for macOS..."
curl -fL --progress-bar "$ZIP_URL" -o "$TMP_DIR/Clippy-macOS.zip"

echo "📦 Extracting Clippy.app..."
ditto -x -k "$TMP_DIR/Clippy-macOS.zip" "$TMP_DIR"

if pgrep -x "Clippy" >/dev/null 2>&1; then
  echo "🔄 Stopping running Clippy instance..."
  killall Clippy || true
  sleep 0.4
fi

echo "🚀 Installing to /Applications/Clippy.app..."
rm -rf /Applications/Clippy.app
cp -R "$TMP_DIR/Clippy.app" /Applications/Clippy.app

# Clear Gatekeeper quarantine flag for open-source ad-hoc signed bundle
xattr -cr /Applications/Clippy.app 2>/dev/null || true

# Launching Clippy automatically registers & starts ClippyHelper (24/7 ⌃⌘V daemon)
echo "✅ Launching Clippy..."
open /Applications/Clippy.app

echo ""
echo "🎉 Clippy is installed and ready!"
echo "   Press Control + Command + V (⌃⌘V) anytime—even if you quit Clippy, ⌃⌘V wakes it right up!"
echo "   100% local privacy + automatic OTA updates enabled."
