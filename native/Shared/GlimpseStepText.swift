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
// Selecting: drag across lines (a click selects one line, a double-click the
// whole item); dragging where there is no text still moves the window. The
// right-click menu sends the selection to Claude as a `send` event:
// `{"event": "send", "text": "...", "items": [i, ...]}`, items from 0, text
// as written (not upper case), items separated by a blank line.
//
// Typing (with `input`, for agent sessions): the last line is an input line
// with a cursor. Click it, type, and Return sends the message to Claude as a
// `message` event: `{"event": "message", "text": "...", "selection": "...",
// "items": [...]}`, with the selected lines, if any, as context. Esc clears
// it and lets go of the keyboard; up and down arrows scroll. With
// `echoPrefix` set, a sent message is also added at the end ("You: ...").
//
// Commands (Glimpse.TextNav), indexes from 0:
// `{"cmd": "goto", "item": i, "marks": [...]}` makes item i's first line the
// current one; `{"cmd": "mark", "items": [...]}`. Marked items get a dot in
// the left margin of their first line.

import AppKit

final class GlimpseStepTextView: NSView, GlimpseMouseTarget {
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
    /// Selected lines, the line a drag started on, and where each visible
    /// line was last drawn.
    private var selection: ClosedRange<Int>?
    private var anchor: Int?
    private var drawnLines: [(line: Int, frame: NSRect)] = []
    /// When "Sent to Claude" stops showing.
    private var sentUntil: Date?
    /// The message being typed, and the blinking cursor.
    private var input = ""
    private var cursorOn = true
    private var blinkTimer: Timer?
    /// Prefix for adding sent messages to the text; nil adds nothing.
    var echoPrefix: String?
    private let hasInput: Bool

    /// A phrase of ten average words, to size views about ten words wide.
    private static let tenWords = "THE QUICK BROWN FOX JUMPS OVER THE LAZY DOG AGAIN"
    static let lineSpacing: CGFloat = 1.35

    init(items: [String], visibleLines: Int, size: CGFloat,
         gapBetweenItems: Bool = false, start: Start = .firstLine, input: Bool = false) {
        hasInput = input
        self.items = items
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

    /// About ten words wide; `visibleLines` lines tall, plus any input line.
    var naturalSize: NSSize {
        NSSize(
            width: Self.naturalWidth(size: currentFont.pointSize),
            height: 2 * padding + currentLineHeight + inputFrame.height
                + CGFloat(visibleLines - 1) * earlierLineHeight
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
        drawnLines = []
        drawSentNotice()
        drawInput()
        guard !lines.isEmpty else { return }

        // Bottom-up, above any input line: the current line, then earlier
        // ones until the top edge.
        var bottom = inputFrame.maxY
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
        let frame = NSRect(x: padding, y: bottom, width: bounds.width - 2 * padding, height: lineHeight)
        drawnLines.append((index, frame))
        if selection?.contains(index) == true {
            NSColor(white: 1, alpha: 0.13).setFill()
            frame.insetBy(dx: -padding / 3, dy: 0).fill()
        }

        // Centre the glyph box vertically in its line.
        let origin = NSPoint(x: padding, y: bottom + (lineHeight - Self.height(of: font)) / 2)
        (GlimpseFonts.titleText(lines[index]) as NSString)
            .draw(at: origin, withAttributes: [.font: font, .foregroundColor: color])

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
        selection = nil
        anchor = nil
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
        items += newItems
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
        (GlimpseFonts.titleText(text) as NSString).size(withAttributes: [.font: currentFont]).width
    }

    // MARK: - Selecting and sending

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func takesMouse(at point: NSPoint) -> Bool {
        inInput(point) || textLine(at: point) != nil
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if inInput(point) {
            focusInput()
            return
        }
        guard let line = textLine(at: point) else { return }
        if event.clickCount >= 2 {
            let item = lineItem[line]
            selection = lineItem.firstIndex(of: item)!...lineItem.lastIndex(of: item)!
            anchor = nil
        } else {
            anchor = line
            selection = line...line
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let anchor, let line = nearestTextLine(to: convert(event.locationInWindow, from: nil)) else { return }
        selection = min(anchor, line)...max(anchor, line)
        needsDisplay = true
    }

    /// Items for the window's right-click menu.
    func menuItems() -> [NSMenuItem] {
        let send = NSMenuItem(title: "Send to Claude", action: #selector(sendSelection), keyEquivalent: "")
        let clear = NSMenuItem(title: "Clear Selection", action: #selector(clearSelection), keyEquivalent: "")
        for item in [send, clear] {
            item.target = self
            item.isEnabled = selection != nil
        }
        return [send, clear]
    }

    @objc private func sendSelection() {
        guard let (text, items) = selectedText() else { return }
        GlimpseHost.emit(["event": "send", "text": text, "items": items])
        selection = nil
        showSent()
    }

    /// The selected lines as written: lines of one item joined with spaces,
    /// items separated by a blank line; and the items they belong to.
    private func selectedText() -> (String, [Int])? {
        guard let selection else { return nil }
        var parts: [(item: Int, lines: [String])] = []
        for line in selection where lineItem[line] >= 0 {
            if parts.last?.item == lineItem[line] {
                parts[parts.count - 1].lines.append(lines[line])
            } else {
                parts.append((lineItem[line], [lines[line]]))
            }
        }
        guard !parts.isEmpty else { return nil }
        return (parts.map { $0.lines.joined(separator: " ") }.joined(separator: "\n\n"), parts.map(\.item))
    }

    private func showSent() {
        sentUntil = Date().addingTimeInterval(1.5)
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in self?.needsDisplay = true }
    }

    // MARK: - Typing

    override var acceptsFirstResponder: Bool { hasInput }

    /// The input line; empty (no height) without `input`.
    private var inputFrame: NSRect {
        NSRect(x: padding, y: padding, width: bounds.width - 2 * padding, height: hasInput ? currentLineHeight : 0)
    }

    private func inInput(_ point: NSPoint) -> Bool {
        hasInput && inputFrame.insetBy(dx: -padding / 2, dy: 0).contains(point)
    }

    private var typing: Bool { window?.isKeyWindow == true && window?.firstResponder === self }

    /// Takes the keyboard: activates the helper and makes this window key.
    private func focusInput() {
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    override func becomeFirstResponder() -> Bool {
        cursorOn = true
        blinkTimer?.invalidate()
        blinkTimer = Timer.scheduledTimer(withTimeInterval: 0.53, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.cursorOn.toggle()
                self.setNeedsDisplay(self.inputFrame.insetBy(dx: -self.padding, dy: 0))
            }
        }
        return true
    }

    override func resignFirstResponder() -> Bool {
        blinkTimer?.invalidate()
        blinkTimer = nil
        needsDisplay = true
        return true
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch event.keyCode {
        case 36, 76: sendMessage()  // Return, Enter
        case 51: if !input.isEmpty { input.removeLast() }  // Delete
        case 53:  // Esc
            input = ""
            window?.makeFirstResponder(nil)
        case 126: move(by: -1)  // Up
        case 125: move(by: 1)  // Down
        default:
            if flags.contains(.command) {
                guard event.charactersIgnoringModifiers == "v",
                      let pasted = NSPasteboard.general.string(forType: .string)
                else { return super.keyDown(with: event) }
                input += pasted.split(whereSeparator: \.isNewline).joined(separator: " ")
            } else if let typed = event.characters, !typed.isEmpty,
                      typed.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
                input += typed
            } else {
                return
            }
        }
        cursorOn = true
        needsDisplay = true
    }

    private func sendMessage() {
        let text = input.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        var event: [String: Any] = ["event": "message", "text": text]
        if let (selected, items) = selectedText() {
            event["selection"] = selected
            event["items"] = items
        }
        GlimpseHost.emit(event)
        input = ""
        selection = nil
        if let echoPrefix { append([echoPrefix + text]) }
        showSent()
    }

    /// The typed text (its end, if it doesn't fit) and the cursor: white and
    /// blinking while typing, faint otherwise.
    private func drawInput() {
        guard hasInput else { return }
        let frame = inputFrame
        let room = frame.width - padding / 2
        var shown = GlimpseFonts.titleText(input)
        while !shown.isEmpty, measure(shown) > room { shown.removeFirst() }

        let origin = NSPoint(x: frame.minX, y: frame.minY + (frame.height - Self.height(of: currentFont)) / 2)
        (shown as NSString).draw(at: origin, withAttributes: [
            .font: currentFont, .foregroundColor: NSColor(white: 0.9, alpha: 1),
        ])
        guard !typing || cursorOn else { return }
        let width = max((currentFont.pointSize * 0.12).rounded(), 2)
        let x = origin.x + measure(shown) + (shown.isEmpty ? 0 : width)
        (typing ? NSColor.white : NSColor(white: 1, alpha: 0.3)).setFill()
        NSRect(x: x, y: origin.y - currentFont.descender - 1, width: width, height: currentFont.capHeight + 2).fill()
    }

    @objc private func clearSelection() {
        selection = nil
        needsDisplay = true
    }

    private func textLine(at point: NSPoint) -> Int? {
        drawnLines.first { $0.frame.insetBy(dx: -padding / 2, dy: 0).contains(point) && lineItem[$0.line] >= 0 }?.line
    }

    private func nearestTextLine(to point: NSPoint) -> Int? {
        drawnLines.filter { lineItem[$0.line] >= 0 }
            .min { abs($0.frame.midY - point.y) < abs($1.frame.midY - point.y) }?.line
    }

    /// "Sent to Claude", small, in the top right corner, for a moment after sending.
    private func drawSentNotice() {
        guard let sentUntil, Date() < sentUntil else { return }
        let font = GlimpseFonts.title(size: (currentFont.pointSize * 0.55).rounded())
        let text = GlimpseFonts.titleText("Sent to Claude") as NSString
        let size = text.size(withAttributes: [.font: font])
        text.draw(at: NSPoint(x: bounds.width - padding - size.width, y: bounds.height - padding / 2 - size.height),
                  withAttributes: [.font: font, .foregroundColor: NSColor(white: 0.75, alpha: 1)])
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
