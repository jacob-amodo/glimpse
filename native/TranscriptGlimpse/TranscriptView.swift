// TranscriptView: transcript lines, read upwards, over a dark frosted panel
// (see `TranscriptView.panel`).
//
// Utterances are word-wrapped to the view's width. The bottom line is the
// current one: white, at `size`. Above it are the earlier lines, at 80 % of
// `size`, grey, darker the older they are. Scrolling (wheel or trackpad)
// moves the current line by whole lines: a trackpad swipe one line per line
// height of travel, a mouse wheel one line per notch. Text is in the house
// title font, upper case.
//
// Commands from the daemon (Glimpse.Kinds.Transcript actions) jump to an
// utterance, making its first line the current one, and mark utterances
// with a dot in the left margin of their first line.

import AppKit

final class TranscriptView: NSView {
    struct Utterance: Decodable {
        let speaker: String?
        let text: String
    }

    private let utterances: [Utterance]
    private let visibleLines: Int
    private let currentFont: NSFont
    private let earlierFont: NSFont
    private let padding: CGFloat
    private let currentLineHeight: CGFloat
    private let earlierLineHeight: CGFloat

    /// Wrapped lines, the utterance each belongs to, and the width they were
    /// wrapped to.
    private var lines: [String] = []
    private var lineUtterance: [Int] = []
    private var marks: Set<Int> = []
    private var wrappedWidth: CGFloat = -1
    /// Index in `lines` of the bottom (current) line.
    private var current = 0
    /// Trackpad travel not yet turned into whole lines.
    private var pendingDelta: CGFloat = 0

    /// A phrase of ten average words, to size the window about ten words wide.
    private static let tenWords = "THE QUICK BROWN FOX JUMPS OVER THE LAZY DOG AGAIN"
    private static let lineSpacing: CGFloat = 1.35
    private static let cornerRadius: CGFloat = 14

    /// The view on a slightly translucent panel: a dark blur of what is
    /// behind the window, with rounded corners. Give the panel to the host.
    func panel() -> NSView {
        let panel = NSVisualEffectView()
        panel.material = .hudWindow
        panel.blendingMode = .behindWindow
        panel.state = .active
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.maskImage = Self.roundedMask(radius: Self.cornerRadius)
        frame = panel.bounds
        autoresizingMask = [.width, .height]
        panel.addSubview(self)
        return panel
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

    init(utterances: [Utterance], visibleLines: Int, size: CGFloat) {
        self.utterances = utterances
        self.visibleLines = max(visibleLines, 1)
        currentFont = GlimpseFonts.title(size: size)
        earlierFont = GlimpseFonts.title(size: (size * 0.8).rounded())
        padding = (size * 0.9).rounded()
        currentLineHeight = (Self.height(of: currentFont) * Self.lineSpacing).rounded()
        earlierLineHeight = (Self.height(of: earlierFont) * Self.lineSpacing).rounded()
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// About ten words wide; `visibleLines` lines tall.
    var naturalSize: NSSize {
        let width = (Self.tenWords as NSString).size(withAttributes: [.font: currentFont]).width
        return NSSize(
            width: (width + 2 * padding).rounded(),
            height: 2 * padding + currentLineHeight + CGFloat(visibleLines - 1) * earlierLineHeight
        )
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        // A dark tint over the blur keeps the text readable on light desktops.
        NSColor(white: 0, alpha: 0.45).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: Self.cornerRadius, yRadius: Self.cornerRadius).fill()

        wrapIfNeeded()
        guard !lines.isEmpty else { return }

        // Bottom-up: the current line, then earlier ones until the top edge.
        var bottom = padding
        draw(line: current, font: currentFont, color: .white, bottom: bottom, lineHeight: currentLineHeight)
        bottom += currentLineHeight
        var age = 1
        while current - age >= 0, bottom + earlierLineHeight <= bounds.height - padding / 2 {
            draw(line: current - age, font: earlierFont, color: earlierColor(age: age),
                 bottom: bottom, lineHeight: earlierLineHeight)
            bottom += earlierLineHeight
            age += 1
        }
    }

    private func draw(line index: Int, font: NSFont, color: NSColor, bottom: CGFloat, lineHeight: CGFloat) {
        // Centre the glyph box vertically in its line.
        let glyphHeight = Self.height(of: font)
        let origin = NSPoint(x: padding, y: bottom + (lineHeight - glyphHeight) / 2)
        (lines[index] as NSString).draw(at: origin, withAttributes: [.font: font, .foregroundColor: color])

        if isMarked(line: index) {
            let radius = (font.capHeight * 0.18).rounded()
            let centre = NSPoint(x: padding / 2, y: origin.y - font.descender + font.capHeight / 2)
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: centre.x - radius, y: centre.y - radius,
                                        width: 2 * radius, height: 2 * radius)).fill()
        }
    }

    /// The first line of a marked utterance.
    private func isMarked(line index: Int) -> Bool {
        let utterance = lineUtterance[index]
        return marks.contains(utterance) && (index == 0 || lineUtterance[index - 1] != utterance)
    }

    /// Light grey just above the current line, dark grey at the top.
    private func earlierColor(age: Int) -> NSColor {
        let oldest = CGFloat(max(visibleLines - 1, 1))
        let fraction = min(CGFloat(age - 1) / max(oldest - 1, 1), 1)
        return NSColor(white: 0.58 - 0.36 * fraction, alpha: 1)
    }

    // MARK: - Wrapping

    private func wrapIfNeeded() {
        let width = bounds.width - 2 * padding
        guard width > 0, width != wrappedWidth else { return }
        let fraction = lines.isEmpty ? 0 : CGFloat(current) / CGFloat(lines.count)
        lines = []
        lineUtterance = []
        for (index, utterance) in utterances.enumerated() {
            let wrapped = wrap(Self.displayText(utterance), width: width)
            lines += wrapped
            lineUtterance += Array(repeating: index, count: wrapped.count)
        }
        wrappedWidth = width
        current = lines.isEmpty ? 0 : min(Int((fraction * CGFloat(lines.count)).rounded()), lines.count - 1)
    }

    /// Greedy word wrap, measured in the current line's (larger) font so a
    /// line fits whichever size it is drawn at. A word wider than the line
    /// gets a line of its own.
    private func wrap(_ text: String, width: CGFloat) -> [String] {
        var result: [String] = []
        var line = ""
        for word in text.split(separator: " ", omittingEmptySubsequences: true) {
            let candidate = line.isEmpty ? String(word) : line + " " + word
            if line.isEmpty || measure(candidate) <= width {
                line = candidate
            } else {
                result.append(line)
                line = String(word)
            }
        }
        if !line.isEmpty { result.append(line) }
        return result
    }

    private func measure(_ text: String) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: currentFont]).width
    }

    private static func displayText(_ utterance: Utterance) -> String {
        let text = utterance.speaker.map { "\($0): \(utterance.text)" } ?? utterance.text
        return GlimpseFonts.titleText(text)
    }

    private static func height(of font: NSFont) -> CGFloat {
        font.ascender - font.descender + font.leading
    }

    // MARK: - Scrolling

    override func scrollWheel(with event: NSEvent) {
        // Content follows the gesture, as in a scroll view: a negative delta
        // brings later lines up.
        if event.hasPreciseScrollingDeltas {
            if event.phase == .began { pendingDelta = 0 }
            pendingDelta += event.scrollingDeltaY
            let steps = Int(pendingDelta / earlierLineHeight)
            pendingDelta -= CGFloat(steps) * earlierLineHeight
            move(by: -steps)
        } else if event.scrollingDeltaY != 0 {
            let notches = max(Int(abs(event.scrollingDeltaY).rounded()), 1)
            move(by: event.scrollingDeltaY < 0 ? notches : -notches)
        }
    }

    // MARK: - Commands

    /// `{"cmd": "goto", "utterance": i, "marks": [...]}` or
    /// `{"cmd": "mark", "utterances": [...]}`, indexes from 0.
    func handle(_ command: [String: Any]) {
        wrapIfNeeded()
        switch command["cmd"] as? String {
        case "goto":
            if let marks = command["marks"] as? [Int] { self.marks = Set(marks) }
            if let utterance = command["utterance"] as? Int,
               let line = lineUtterance.firstIndex(of: utterance) {
                current = line
            }
        case "mark":
            marks = Set(command["utterances"] as? [Int] ?? [])
        default:
            return
        }
        needsDisplay = true
    }

    private func move(by steps: Int) {
        guard steps != 0, !lines.isEmpty else { return }
        let next = min(max(current + steps, 0), lines.count - 1)
        if next != current {
            current = next
            needsDisplay = true
        }
    }
}
