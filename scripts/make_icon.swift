import AppKit

func drawIcon(size: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        img.unlockFocus()
        return img
    }

    let pad = size * 0.08
    let rect = CGRect(x: pad, y: pad, width: size - pad * 2, height: size - pad * 2)
    let radius = rect.width * 0.225

    // Background squircle gradient (deep indigo -> vibrant violet/cyan accent)
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    ctx.saveGState()
    bgPath.addClip()
    let colors = [
        NSColor(calibratedRed: 0.09, green: 0.11, blue: 0.24, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.24, green: 0.22, blue: 0.72, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.06, green: 0.58, blue: 0.78, alpha: 1.0).cgColor
    ] as CFArray
    let locs: [CGFloat] = [0.0, 0.55, 1.0]
    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locs) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.minY),
            end: CGPoint(x: rect.maxX, y: rect.maxY),
            options: []
        )
    }
    ctx.restoreGState()

    // Subtle inner border
    NSColor(calibratedWhite: 1.0, alpha: 0.18).setStroke()
    bgPath.lineWidth = max(1, size * 0.012)
    bgPath.stroke()

    // Clipboard board body
    let boardW = rect.width * 0.54
    let boardH = rect.height * 0.60
    let boardRect = CGRect(
        x: rect.midX - boardW / 2,
        y: rect.midY - boardH / 2 - rect.height * 0.03,
        width: boardW,
        height: boardH
    )
    let boardPath = NSBezierPath(roundedRect: boardRect, xRadius: size * 0.055, yRadius: size * 0.055)
    NSColor(calibratedWhite: 1.0, alpha: 0.96).setFill()
    boardPath.fill()

    // Top clip clasp
    let clipW = boardW * 0.46
    let clipH = boardH * 0.15
    let clipRect = CGRect(
        x: rect.midX - clipW / 2,
        y: boardRect.maxY - clipH * 0.48,
        width: clipW,
        height: clipH
    )
    let clipPath = NSBezierPath(roundedRect: clipRect, xRadius: clipH * 0.45, yRadius: clipH * 0.45)
    NSColor(calibratedRed: 0.16, green: 0.19, blue: 0.36, alpha: 1.0).setFill()
    clipPath.fill()
    NSColor(calibratedWhite: 1.0, alpha: 0.85).setStroke()
    clipPath.lineWidth = max(1, size * 0.012)
    clipPath.stroke()

    // Multi-item lines on the clipboard (pinned orange row + two slate rows)
    let rowH = boardH * 0.115
    let rowGap = boardH * 0.075
    let rowX = boardRect.minX + boardW * 0.13
    let rowW = boardW * 0.74
    let startY = boardRect.maxY - boardH * 0.28

    for idx in 0..<3 {
        let y = startY - CGFloat(idx) * (rowH + rowGap)
        let r = CGRect(x: rowX, y: y, width: idx == 2 ? rowW * 0.72 : rowW, height: rowH)
        let p = NSBezierPath(roundedRect: r, xRadius: rowH * 0.45, yRadius: rowH * 0.45)
        if idx == 0 {
            NSColor(calibratedRed: 0.97, green: 0.52, blue: 0.12, alpha: 1.0).setFill()
        } else if idx == 1 {
            NSColor(calibratedRed: 0.31, green: 0.27, blue: 0.90, alpha: 0.85).setFill()
        } else {
            NSColor(calibratedRed: 0.45, green: 0.50, blue: 0.64, alpha: 0.55).setFill()
        }
        p.fill()
    }

    // Orange pin badge in top-right of clipboard
    let badgeR = size * 0.085
    let badgeCenter = CGPoint(x: boardRect.maxX - size * 0.01, y: boardRect.maxY - size * 0.02)
    let badgeRect = CGRect(x: badgeCenter.x - badgeR, y: badgeCenter.y - badgeR, width: badgeR * 2, height: badgeR * 2)
    let badgePath = NSBezierPath(ovalIn: badgeRect)
    NSColor(calibratedRed: 0.98, green: 0.48, blue: 0.09, alpha: 1.0).setFill()
    badgePath.fill()
    NSColor.white.setStroke()
    badgePath.lineWidth = max(1, size * 0.016)
    badgePath.stroke()

    if let pinSym = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: nil) {
        let cfg = NSImage.SymbolConfiguration(pointSize: badgeR * 0.95, weight: .bold)
        if let configured = pinSym.withSymbolConfiguration(cfg) {
            let tinted = NSImage(size: configured.size)
            tinted.lockFocus()
            configured.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1.0)
            NSColor.white.set()
            NSRect(origin: .zero, size: configured.size).fill(using: .sourceAtop)
            tinted.unlockFocus()
            let drawRect = CGRect(
                x: badgeCenter.x - configured.size.width / 2,
                y: badgeCenter.y - configured.size.height / 2,
                width: configured.size.width,
                height: configured.size.height
            )
            tinted.draw(in: drawRect)
        }
    }

    img.unlockFocus()
    return img
}

func writePNG(_ img: NSImage, to url: URL, pixelSize: Int) throws {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixelSize, height: pixelSize)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    img.draw(in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    NSGraphicsContext.restoreGraphicsState()
    if let data = rep.representation(using: .png, properties: [:]) {
        try data.write(to: url)
    }
}

let fm = FileManager.default
let iconsetURL = URL(fileURLWithPath: "build/AppIcon.iconset")
try? fm.removeItem(at: iconsetURL)
try fm.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let pairs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in pairs {
    let img = drawIcon(size: CGFloat(px))
    try writePNG(img, to: iconsetURL.appendingPathComponent(name), pixelSize: px)
}

let docsAssets = URL(fileURLWithPath: "docs/assets")
try fm.createDirectory(at: docsAssets, withIntermediateDirectories: true)
try writePNG(drawIcon(size: 512), to: docsAssets.appendingPathComponent("icon.png"), pixelSize: 512)
print("Generated iconset and docs/assets/icon.png")
