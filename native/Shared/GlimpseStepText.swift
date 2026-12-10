// GlimpseStepTextView: text read upwards, scrolled a whole line at a time.
//
// Items (utterances, paragraphs) are word-wrapped to the view's width, in
// the house title font, upper case. The bottom line is the current one:
// white, at `size`. Above it are the earlier lines, at 80 % of `size`, grey,
// darker the older they are. Scrolling (wheel or trackpad) moves the current
// line by whole lines: a trackpad swipe one line per line height of travel,
// a mouse wheel one line per notch. With `gapBetweenItems`, a blank line
// separates items and is stepped over, never current. It draws no
// background; put it on a `GlimpsePanel`.
//
// Commands (Glimpse.TextNav), indexes from 0:
// `{"cmd": "goto", "item": i, "marks": [...]}` makes item i's first line the
// current one; `{"cmd": "mark", "items": [...]}`. Marked items get a dot in
// the left margin of their first line.

import AppKit

final class GlimpseStepTextView: NSView {
    /// Where reading starts: the first line alone at the bottom, the first
    /// lines filling the view, or the last line (the newest, when following).
    enum Start { case firstLine, filled, last }

    let padding: CGFloat

    private var items: [String]
    private let visibleLines: Int
    private let gapBetweenItems: Bool
    private var start: Start?
    private let currentFont: NSFont
    private let earlierFont: NSFont
    private let currentLineHeight: CGFloat
    private let earlierLineHeight: CGFloat

    /// Wrapped lines, the item each belongs to (-1 for a gap), and the width
    /// they were wrapped to.
    private var lines: [String] = []
    private var lineItem: [Int] = []
    private var marks: Set<Int> = []
    private var wrappedWidth: CGFloat = -1
    /// Index in `lines` of the bottom (current) line.
    private var current = 0
    /// Trackpad travel not yet turned into whole lines.
    private var pendingDelta: CGFloat = 0

    /// A phrase of ten average words, to size views about ten words wide.
    private static let tenWords = "THE QUICK BROWN FOX JUMPS OVER THE LAZY DOG AGAIN"
    static let lineSpacing: CGFloat = 1.35

    init(items: [String], visibleLines: Int, size: CGFloat,
         gapBetweenItems: Bool = false, start: Start = .firstLine) {
        self.items = items.map(GlimpseFonts.titleText)
        self.visibleLines = max(visibleLines, 1)
        self.gapBetweenItems = gapBetweenItems
        self.start = start
        currentFont = GlimpseFonts.title(size: size)
        earlierFont = GlimpseFonts.title(size: (size * 0.8).rounded())
        padding = Self.padding(size: size)
        currentLineHeight = (Self.height(of: currentFont) * Self.lineSpacing).rounded()
        earlierLineHeight = (Self.height(of: earlierFont) * Self.lineSpacing).rounded()
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// About ten words wide; `visibleLines` lines tall.
    var naturalSize: NSSize {
        NSSize(
            width: Self.naturalWidth(size: currentFont.pointSize),
            height: 2 * padding + currentLineHeight + CGFloat(visibleLines - 1) * earlierLineHeight
        )
    }

    /// The natural width for text whose current line is `size` points.
    static func naturalWidth(size: CGFloat) -> CGFloat {
        let font = GlimpseFonts.title(size: size)
        let width = (tenWords as NSString).size(withAttributes: [.font: font]).width
        return (width + 2 * padding(size: size)).rounded()
    }

    static func padding(size: CGFloat) -> CGFloat { (size * 0.9).rounded() }

    static func height(of font: NSFont) -> CGFloat {
        font.ascender - font.descender + font.leading
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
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
        let origin = NSPoint(x: padding, y: bottom + (lineHeight - Self.height(of: font)) / 2)
        (lines[index] as NSString).draw(at: origin, withAttributes: [.font: font, .foregroundColor: color])

        if isMarked(line: index) {
            let radius = (font.capHeight * 0.18).rounded()
            let centre = NSPoint(x: padding / 2, y: origin.y - font.descender + font.capHeight / 2)
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: centre.x - radius, y: centre.y - radius,
                                        width: 2 * radius, height: 2 * radius)).fill()
        }
    }

    /// The first line of a marked item.
    private func isMarked(line index: Int) -> Bool {
        let item = lineItem[index]
        return item >= 0 && marks.contains(item) && (index == 0 || lineItem[index - 1] != item)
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
        lineItem = []
        wrapItems(from: 0, width: width)
        wrappedWidth = width
        guard !lines.isEmpty else { return }
        switch start {
        case .filled?: current = min(visibleLines - 1, lines.count - 1)
        case .firstLine?: current = 0
        case .last?: current = lines.count - 1
        case nil: current = min(Int((fraction * CGFloat(lines.count)).rounded()), lines.count - 1)
        }
        start = nil
        current = textLine(from: current, step: -1)
    }

    /// Wraps `items[first...]` onto the end of `lines`.
    private func wrapItems(from first: Int, width: CGFloat) {
        for index in first..<items.count {
            if gapBetweenItems, index > 0 {
                lines.append("")
                lineItem.append(-1)
            }
            let wrapped = wrap(items[index], width: width)
            lines += wrapped
            lineItem += Array(repeating: index, count: wrapped.count)
        }
    }

    /// Adds items at the end. If the newest line was current, the new
    /// newest line becomes current, so a followed transcript moves along.
    func append(_ newItems: [String]) {
        guard !newItems.isEmpty else { return }
        let first = items.count
        items += newItems.map(GlimpseFonts.titleText)
        guard wrappedWidth > 0 else { return }  // wrapped when first drawn
        let wasAtEnd = lines.isEmpty || current >= textLine(from: lines.count - 1, step: -1)
        wrapItems(from: first, width: wrappedWidth)
        if wasAtEnd, !lines.isEmpty { current = textLine(from: lines.count - 1, step: -1) }
        needsDisplay = true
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

    private func move(by steps: Int) {
        guard steps != 0, !lines.isEmpty else { return }
        let next = textLine(from: min(max(current + steps, 0), lines.count - 1), step: steps > 0 ? 1 : -1)
        if next != current {
            current = next
            needsDisplay = true
        }
    }

    /// `line`, or the nearest text line from it in the direction of `step`
    /// (the other way at either end): gaps are never current.
    private func textLine(from line: Int, step: Int) -> Int {
        var candidate = line
        while lineItem.indices.contains(candidate), lineItem[candidate] < 0 { candidate += step }
        if lineItem.indices.contains(candidate) { return candidate }
        candidate = line
        while lineItem.indices.contains(candidate), lineItem[candidate] < 0 { candidate -= step }
        return lineItem.indices.contains(candidate) ? candidate : line
    }

    // MARK: - Commands

    func handle(_ command: [String: Any]) {
        wrapIfNeeded()
        switch command["cmd"] as? String {
        case "goto":
            if let marks = command["marks"] as? [Int] { self.marks = Set(marks) }
            if let item = command["item"] as? Int, let line = lineItem.firstIndex(of: item) {
                current = line
            }
        case "mark":
            marks = Set(command["items"] as? [Int] ?? [])
        default:
            return
        }
        needsDisplay = true
    }
}
