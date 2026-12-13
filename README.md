# Clippy for macOS 📋

**The Windows-style multi-format clipboard manager built natively for macOS.**

Keep up to **100 clipboard items** across **plain text, rich text/HTML, images, and Finder files** simultaneously—and **pin up to 10 items** permanently at the top so they never get pushed out. Summon anywhere with **`⌃⌘V`**.

🌐 **Landing Page & Direct Download:** [https://abumchisom.github.io/clippy/](https://abumchisom.github.io/clippy/)

---

## ✨ Features

- **Multi-Item History (100 Items):** Automatically captures everything you copy (`⌘C`) and persists across restarts.
- **Full Multi-Format Fidelity:** Stores every raw `NSPasteboardItem` representation (plain text, RTF, HTML, PNG/TIFF images, copied files in Finder) so pasting restores the item exactly as copied.
- **Pin Up to 10 Essentials (`📌`):** Lock up to 10 frequently used snippets, links, images, or files to the top. Pinned items are never evicted and survive **Clear history**.
- **Global Floating Panel (`⌃⌘V`) — Always On:** Registers a lightweight user `LaunchAgent` on install so `⌃⌘V` works automatically on every login—and keeps working even if you close the popup (`Esc` / `⌘W`) or hide the menu bar icon (`⚙️` gear menu inside the popup).
- **Password-Manager Safe:** Automatically skips concealed and transient pasteboard items (`org.nspasteboard.ConcealedType`, `TransientType`, 1Password, Keychain).
- **100% Local Data + SHA-256 Verified OTA Updates:** Every copied item stays strictly on your Mac in `~/Library/Application Support/Clippy` (zero telemetry, zero uploads). Clippy checks a static `version.json` manifest on GitHub Pages in the background, verifies the new build's SHA-256 hash via `CryptoKit`, and updates in place while preserving all pins and history. Universal Binary (`arm64` + `x86_64`) for macOS 14.0 Sonoma and newer.

---

## 🚀 Quick Install

### Option 1: 1-Line Terminal Install (Recommended)

Downloads the Universal `Clippy.app`, installs it into `/Applications`, clears macOS Gatekeeper quarantine automatically, and launches it:

```bash
curl -fsSL https://abumchisom.github.io/clippy/install.sh | bash
```

### Option 2: Direct Download (`.dmg` or `.zip`)

1. Download **[Clippy.dmg](https://abumchisom.github.io/clippy/Clippy.dmg)** (or **[Clippy-macOS.zip](https://abumchisom.github.io/clippy/Clippy-macOS.zip)**) from the [Landing Page](https://abumchisom.github.io/clippy/).
2. Open `Clippy.dmg` and drag **Clippy.app** into **Applications**.
3. *First launch note:* Because Clippy is free open-source software signed ad-hoc without a paid Apple Developer ID certificate, right-click **Clippy.app → Open** on first launch (or run `xattr -cr /Applications/Clippy.app`).

### Enabling 1-Click Auto-Paste (Accessibility)

The first time you pick an item from Clippy's popup, macOS prompts for **Accessibility** permission (**System Settings → Privacy & Security → Accessibility → Clippy**). Granting this allows Clippy to press `⌘V` into your active app automatically. Without it, selecting an item still copies it to your clipboard so you can press `⌘V` manually.

---

## 🛠️ Build from Source

Requires macOS 14.0+ with Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/abumchisom/clippy.git
cd clippy

# Build native app bundle in build/Clippy.app
./build.sh

# Build and install directly to /Applications/Clippy.app
./build.sh install

# Build Universal (arm64 + x86_64) release + docs/Clippy.dmg + docs/Clippy-macOS.zip
./build.sh release
```

---

## ⌨️ Shortcuts & Storage

| Shortcut | Action |
| :--- | :--- |
| **`⌃⌘V`** | Show / hide the Clippy floating panel |
| **Type to search** | Filter pinned and recent items live |
| **`↑` / `↓`** | Navigate items |
| **`↩ Return` / Click** | Restore item to clipboard and paste |
| **`Esc`** | Close panel |

Local clipboard data is stored in `~/Library/Application Support/Clippy` and never leaves your Mac.

---

## 📄 License

Open source under the [MIT License](./LICENSE).  
Created by **Joseph Chisom Ofonagoro** ([@abumchisom](https://github.com/abumchisom)).
