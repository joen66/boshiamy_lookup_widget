#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let iconsetDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

let specs: [(name: String, px: Int)] = [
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

func renderIcon(pixels: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    rep.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let s = CGFloat(pixels)
    let margin = s * 0.08
    let cardRect = NSRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let radius = s * 0.21

    // macOS squircle background gradient (deep indigo -> ocean teal)
    let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.14, green: 0.25, blue: 0.62, alpha: 1.0),
        NSColor(calibratedRed: 0.07, green: 0.48, blue: 0.60, alpha: 1.0)
    ])
    gradient?.draw(in: bgPath, angle: -55)

    // Subtle inner keycap rim
    let innerRect = cardRect.insetBy(dx: s * 0.035, dy: s * 0.035)
    let innerPath = NSBezierPath(roundedRect: innerRect, xRadius: radius * 0.82, yRadius: radius * 0.82)
    NSColor.white.withAlphaComponent(0.22).setStroke()
    innerPath.lineWidth = max(1.0, s * 0.014)
    innerPath.stroke()

    // Main「蝦」character
    let glyph = "蝦" as NSString
    let fontSize = s * 0.50
    let font = NSFont(name: "PingFangTC-Semibold", size: fontSize)
        ?? NSFont.systemFont(ofSize: fontSize, weight: .semibold)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.015)
    shadow.shadowBlurRadius = s * 0.03

    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.white,
        .shadow: shadow
    ]
    let textSize = glyph.size(withAttributes: attrs)
    let textOrigin = NSPoint(
        x: (s - textSize.width) / 2.0,
        y: (s - textSize.height) / 2.0 + s * 0.03
    )
    glyph.draw(at: textOrigin, withAttributes: attrs)

    // Small subtle keycap pill at bottom for >= 128px
    if pixels >= 128 {
        let badgeW = s * 0.34
        let badgeH = s * 0.125
        let badgeRect = NSRect(x: (s - badgeW) / 2.0, y: margin + s * 0.065, width: badgeW, height: badgeH)
        let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: badgeH * 0.45, yRadius: badgeH * 0.45)
        NSColor.white.withAlphaComponent(0.2).setFill()
        badgePath.fill()

        let label = "LIU" as NSString
        let labelFont = NSFont.monospacedSystemFont(ofSize: badgeH * 0.62, weight: .bold)
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: labelFont,
            .foregroundColor: NSColor.white.withAlphaComponent(0.95)
        ]
        let lSize = label.size(withAttributes: labelAttrs)
        label.draw(
            at: NSPoint(x: badgeRect.midX - lSize.width / 2.0, y: badgeRect.midY - lSize.height / 2.0),
            withAttributes: labelAttrs
        )
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for spec in specs {
    if let data = renderIcon(pixels: spec.px) {
        try data.write(to: iconsetDir.appendingPathComponent(spec.name))
    }
}
