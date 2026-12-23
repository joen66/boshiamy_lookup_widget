import AppKit

enum AppIconRenderer {
    /// Creates a crisp, native macOS menu bar template icon showing「蝦」in a minimal keycap badge.
    /// Automatically adapts to Light Mode and Dark Mode menu bars.
    @MainActor
    static func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 19, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            // Rounded keycap outline
            let insetRect = rect.insetBy(dx: 1.0, dy: 1.0)
            let path = NSBezierPath(roundedRect: insetRect, xRadius: 4.0, yRadius: 4.0)
            NSColor.black.setStroke()
            path.lineWidth = 1.25
            path.stroke()

            // Centered「蝦」glyph
            let glyph = "蝦" as NSString
            let font = NSFont(name: "PingFangTC-Semibold", size: 11.5)
                ?? NSFont.systemFont(ofSize: 11.5, weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black
            ]
            let textSize = glyph.size(withAttributes: attrs)
            let drawPoint = NSPoint(
                x: (rect.width - textSize.width) / 2.0,
                y: (rect.height - textSize.height) / 2.0 + 0.3
            )
            glyph.draw(at: drawPoint, withAttributes: attrs)
            return true
        }
        image.isTemplate = true
        return image
    }
}
