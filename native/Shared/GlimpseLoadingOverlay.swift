// GlimpseLoadingOverlay: covers a glimpse's content while it loads.
//
// A dimmed layer with "LOADING" in the house title font, blinking hard on
// and off (no spinner). The glimpse removes it with `dismiss()` once its
// content is ready, or calls `showMessage(_:)` to replace the blinking text
// with a steady message, such as a failure.

import AppKit
import QuartzCore

final class GlimpseLoadingOverlay: NSView {
    private let textLayer = CATextLayer()
    private static let blinkKey = "blink"

    init(text: String = "Loading") {
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.6).cgColor

        let font = GlimpseFonts.title(size: 26)
        textLayer.font = font
        textLayer.fontSize = font.pointSize
        textLayer.foregroundColor = NSColor.white.cgColor
        textLayer.alignmentMode = .center
        layer?.addSublayer(textLayer)
        setText(text)
        startBlinking()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let height = textLayer.fontSize * 1.4
        textLayer.frame = NSRect(x: 0, y: (bounds.height - height) / 2, width: bounds.width, height: height)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        textLayer.contentsScale = window?.backingScaleFactor ?? 2
    }

    /// Stops blinking and shows `message` steadily.
    func showMessage(_ message: String) {
        textLayer.removeAnimation(forKey: Self.blinkKey)
        setText(message)
    }

    /// Removes the overlay, showing the content.
    func dismiss() {
        textLayer.removeAnimation(forKey: Self.blinkKey)
        removeFromSuperview()
    }

    private func setText(_ text: String) {
        textLayer.string = GlimpseFonts.titleText(text)
    }

    /// On for half a second, off for half a second: a blink, not a fade.
    private func startBlinking() {
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 0]
        blink.keyTimes = [0, 0.5]
        blink.calculationMode = .discrete
        blink.duration = 1
        blink.repeatCount = .infinity
        textLayer.add(blink, forKey: Self.blinkKey)
    }
}
