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
  sleep 0.5
fi

echo "🚀 Installing to /Applications/Clippy.app..."
rm -rf /Applications/Clippy.app
cp -R "$TMP_DIR/Clippy.app" /Applications/Clippy.app

# Clear Gatekeeper quarantine flag for open-source ad-hoc signed bundle
xattr -cr /Applications/Clippy.app 2>/dev/null || true

# Register background LaunchAgent so ⌃⌘V works automatically on every login
PLIST_DIR="$HOME/Library/LaunchAgents"
mkdir -p "$PLIST_DIR"
cat > "$PLIST_DIR/local.chisom.clippy.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>local.chisom.clippy</string>
    <key>ProgramArguments</key>
    <array>
        <string>/Applications/Clippy.app/Contents/MacOS/Clippy</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    <key>ProcessType</key>
    <string>Interactive</string>
</dict>
</plist>
PLIST

echo "✅ Launching Clippy..."
open /Applications/Clippy.app

echo ""
echo "🎉 Clippy is installed, set to run automatically in the background, and active in your menu bar!"
echo "   Press Control + Command + V (⌃⌘V) anytime to open your clipboard."
echo "   100% local privacy + automatic OTA updates enabled."
