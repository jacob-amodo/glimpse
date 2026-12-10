// GlimpsePanel: the slightly translucent dark panel text glimpses sit on.
//
// A blur of what is behind the window, a dark tint so text stays readable
// on light desktops, and rounded corners. Use it with
// `GlimpseContent(transparent: true)`.

import AppKit

enum GlimpsePanel {
    static let cornerRadius: CGFloat = 14

    /// `content` on the panel, filling it.
    static func frosted(_ content: NSView) -> NSView {
        let panel = NSVisualEffectView()
        panel.material = .hudWindow
        panel.blendingMode = .behindWindow
        panel.state = .active
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.maskImage = roundedMask(radius: cornerRadius)

        for view in [Tint(), content] {
            view.frame = panel.bounds
            view.autoresizingMask = [.width, .height]
            panel.addSubview(view)
        }
        return panel
    }

    private final class Tint: NSView {
        override func draw(_ dirtyRect: NSRect) {
            NSColor(white: 0, alpha: 0.45).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius).fill()
        }
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = 2 * radius + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
