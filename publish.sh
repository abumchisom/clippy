#!/bin/bash
# Publishes Clippy to the public GitHub repo (abumchisom/clippy),
# ensures GitHub Pages from main:/docs is enabled, and publishes the GitHub Release for current version.
set -euo pipefail
cd "$(dirname "$0")"

OWNER="$(gh api user --jq '.login')"
REPO="clippy"
VERSION="$(python3 -c 'import json; print(json.load(open("docs/version.json"))["version"])' 2>/dev/null || echo "1.1.0")"
TAG="v${VERSION}"

echo "Authenticated as: $OWNER (publishing $TAG)"

# 1. Create public repository if it doesn't exist yet
if ! gh repo view "$OWNER/$REPO" >/dev/null 2>&1; then
  echo "Creating public repository $OWNER/$REPO..."
  gh repo create "$OWNER/$REPO" \
    --public \
    --description "Windows-style multi-format clipboard manager for macOS with 100-item history, up to 10 pinned items, 100% local privacy & OTA updates." \
    --homepage "https://${OWNER}.github.io/${REPO}/" \
    --source=. \
    --remote=origin
else
  echo "Repository $OWNER/$REPO exists."
  if ! git remote get-url origin >/dev/null 2>&1; then
    git remote add origin "https://github.com/$OWNER/$REPO.git"
  fi
fi

# 2. Push main branch and tags
echo "Pushing main branch and tag $TAG..."
git tag -f "$TAG"
git push -u origin main
git push -f origin "$TAG"

# 3. Enable GitHub Pages from branch 'main' and folder '/docs'
echo "Ensuring GitHub Pages (main:/docs) is enabled..."
gh api -X POST "repos/$OWNER/$REPO/pages" \
  -f "build_type=legacy" \
  -f "source[branch]=main" \
  -f "source[path]=/docs" >/dev/null 2>&1 || \
gh api -X PUT "repos/$OWNER/$REPO/pages" \
  -f "build_type=legacy" \
  -f "source[branch]=main" \
  -f "source[path]=/docs" >/dev/null 2>&1 || true

gh repo edit "$OWNER/$REPO" --homepage "https://${OWNER}.github.io/${REPO}/" >/dev/null 2>&1 || true

# 4. Publish or update GitHub Release with Universal DMG, ZIP, and version.json
if ! gh release view "$TAG" --repo "$OWNER/$REPO" >/dev/null 2>&1; then
  echo "Creating GitHub Release $TAG..."
  gh release create "$TAG" \
    docs/Clippy.dmg \
    docs/Clippy-macOS.zip \
    docs/version.json \
    --repo "$OWNER/$REPO" \
    --title "Clippy $TAG for macOS (Universal + OTA)" \
    --notes "Universal macOS release (Apple Silicon + Intel, macOS 14.0+). Includes always-on background LaunchAgent (⌃⌘V stays active even if menu icon is hidden) and 100% local privacy with SHA-256 verified OTA auto-updates." \
    --latest
else
  echo "Updating assets on existing GitHub Release $TAG..."
  gh release upload "$TAG" docs/Clippy.dmg docs/Clippy-macOS.zip docs/version.json --clobber --repo "$OWNER/$REPO"
fi

echo ""
echo "✅ Published $TAG!"
echo "   Repo:         https://github.com/${OWNER}/${REPO}"
echo "   Landing Page: https://${OWNER}.github.io/${REPO}/"
echo "   OTA Manifest: https://${OWNER}.github.io/${REPO}/version.json"
