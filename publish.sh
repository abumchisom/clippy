#!/bin/bash
# Publishes Clippy as a public open-source GitHub repo (abumchisom/clippy),
# enables GitHub Pages from main:/docs, and creates the v1.0.0 GitHub Release.
set -euo pipefail
cd "$(dirname "$0")"

OWNER="$(gh api user --jq '.login')"
REPO="clippy"

echo "Authenticated as: $OWNER"

# 1. Create public repository if it doesn't exist yet
if ! gh repo view "$OWNER/$REPO" >/dev/null 2>&1; then
  echo "Creating public repository $OWNER/$REPO..."
  gh repo create "$OWNER/$REPO" \
    --public \
    --description "Windows-style multi-format clipboard manager for macOS with 100-item history & up to 10 pinned items. Native Swift/SwiftUI." \
    --homepage "https://${OWNER}.github.io/${REPO}/" \
    --source=. \
    --remote=origin
else
  echo "Repository $OWNER/$REPO already exists."
  if ! git remote get-url origin >/dev/null 2>&1; then
    git remote add origin "https://github.com/$OWNER/$REPO.git"
  fi
fi

# 2. Push main branch and tags
echo "Pushing main branch and tags..."
git push -u origin main
git push origin --tags

# 3. Enable GitHub Pages from branch 'main' and folder '/docs'
echo "Enabling GitHub Pages (main:/docs)..."
gh api -X POST "repos/$OWNER/$REPO/pages" \
  -f "build_type=legacy" \
  -f "source[branch]=main" \
  -f "source[path]=/docs" >/dev/null 2>&1 || \
gh api -X PUT "repos/$OWNER/$REPO/pages" \
  -f "build_type=legacy" \
  -f "source[branch]=main" \
  -f "source[path]=/docs" >/dev/null 2>&1 || true

# Ensure homepage URL is set on repo header
gh repo edit "$OWNER/$REPO" --homepage "https://${OWNER}.github.io/${REPO}/" >/dev/null 2>&1 || true

# 4. Publish GitHub Release v1.0.0 with Universal DMG & ZIP
if ! gh release view v1.0.0 --repo "$OWNER/$REPO" >/dev/null 2>&1; then
  echo "Creating GitHub Release v1.0.0..."
  gh release create v1.0.0 \
    docs/Clippy.dmg \
    docs/Clippy-macOS.zip \
    --repo "$OWNER/$REPO" \
    --title "Clippy v1.0.0 for macOS (Universal)" \
    --notes "Initial open-source release of Clippy for macOS (Universal Apple Silicon + Intel, macOS 14.0+). Download Clippy.dmg or visit https://${OWNER}.github.io/${REPO}/" \
    --latest
fi

echo ""
echo "✅ Published!"
echo "   Repo:         https://github.com/${OWNER}/${REPO}"
echo "   Landing Page: https://${OWNER}.github.io/${REPO}/"
