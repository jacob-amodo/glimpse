// GlimpseStepTextView: text read upwards, scrolled a whole line at a time.
//
// Items (utterances, paragraphs) are word-wrapped to the view's width, in
// the house title font, upper case. The bottom line is the current one:
// white, at `size`. Above it are the earlier lines, at 88 % of `size`, light
// grey, darker the older they are. Quiet items (an agent's tool calls) are
// smaller and dimmer. Items can be styled runs (GlimpseRun): bold is
// brighter, code is in a monospaced font as written, links are blue and
// underlined, and "\n" ends a line. Clicking a link emits
// `{"event": "open", "url": "..."}`. Scrolling (wheel or trackpad) moves the current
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

    private var items: [[GlimpseRun]]
    private let visibleLines: Int
    private let gapBetweenItems: Bool
    private var start: Start?
    private let currentFont: NSFont
    private let earlierFont: NSFont
    private let quietFont: NSFont
    private let quietLineHeight: CGFloat
    /// Items drawn small and dim.
    private var quiet: Set<Int>
    private let currentLineHeight: CGFloat
    private let earlierLineHeight: CGFloat

    /// Wrapped lines (plain text and runs), the item each belongs to (-1 for
    /// a gap), and the width they were wrapped to.
    private var lines: [String] = []
    private var lineRuns: [[GlimpseRun]] = []
    /// Where links were last drawn.
    private var linkFrames: [(frame: NSRect, url: String)] = []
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

    convenience init(items: [String], visibleLines: Int, size: CGFloat,
                     gapBetweenItems: Bool = false, start: Start = .firstLine) {
        self.init(runs: items.map { [GlimpseRun(text: $0)] }, visibleLines: visibleLines, size: size,
                  gapBetweenItems: gapBetweenItems, start: start)
    }

    init(runs: [[GlimpseRun]], visibleLines: Int, size: CGFloat,
         gapBetweenItems: Bool = false, start: Start = .firstLine, input: Bool = false,
         quiet: Set<Int> = []) {
        hasInput = input
        self.quiet = quiet
        self.items = runs
        self.visibleLines = max(visibleLines, 1)
        self.gapBetweenItems = gapBetweenItems
        self.start = start
        currentFont = GlimpseFonts.title(size: size)
        earlierFont = GlimpseFonts.title(size: (size * 0.88).rounded())
        quietFont = GlimpseFonts.title(size: (size * 0.62).rounded())
        padding = Self.padding(size: size)
        currentLineHeight = (Self.height(of: currentFont) * Self.lineSpacing).rounded()
        earlierLineHeight = (Self.height(of: earlierFont) * Self.lineSpacing).rounded()
        quietLineHeight = (Self.height(of: quietFont) * Self.lineSpacing).rounded()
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
        linkFrames = []
        drawInput()
        guard !lines.isEmpty else { return }

        // Bottom-up, above any input line: the current line, then earlier
        // ones until the top edge.
        var bottom = inputFrame.maxY
        var age = 0
        while current - age >= 0 {
            let line = current - age
            let isQuiet = quiet.contains(lineItem[line])
            let font = isQuiet ? quietFont : age == 0 ? currentFont : earlierFont
            let height = isQuiet ? quietLineHeight : age == 0 ? currentLineHeight : earlierLineHeight
            guard age == 0 || bottom + height <= bounds.height - padding / 2 else { break }
            let white = age == 0 ? 1 : earlierWhite(age: age)
            draw(line: line, font: font, white: isQuiet ? white * 0.55 : white, bottom: bottom, lineHeight: height)
            bottom += height
            age += 1
        }
    }

    private func draw(line index: Int, font: NSFont, white: CGFloat, bottom: CGFloat, lineHeight: CGFloat) {
        let frame = NSRect(x: padding, y: bottom, width: bounds.width - 2 * padding, height: lineHeight)
        drawnLines.append((index, frame))
        if selection?.contains(index) == true {
            NSColor(white: 1, alpha: 0.13).setFill()
            frame.insetBy(dx: -padding / 3, dy: 0).fill()
        }

        // Centre the glyph box vertically in its line; runs share its baseline.
        let origin = NSPoint(x: padding, y: bottom + (lineHeight - Self.height(of: font)) / 2)
        let baseline = origin.y - font.descender
        var x = origin.x
        for run in lineRuns[index] {
            let attributes = self.attributes(run, font: font, white: white)
            let text = Self.shown(run) as NSString
            let runFont = attributes[.font] as! NSFont
            text.draw(at: NSPoint(x: x, y: baseline + runFont.descender), withAttributes: attributes)
            let width = text.size(withAttributes: attributes).width
            if run.style == .link, let url = run.url {
                linkFrames.append((NSRect(x: x, y: bottom, width: width, height: lineHeight), url))
            }
            x += width
        }

        if isMarked(line: index) {
            let radius = (font.capHeight * 0.18).rounded()
            let centre = NSPoint(x: padding / 2, y: baseline + font.capHeight / 2)
            NSColor(white: white, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: centre.x - radius, y: centre.y - radius,
                                        width: 2 * radius, height: 2 * radius)).fill()
        }
    }

    /// The first line of a marked item.
    private func isMarked(line index: Int) -> Bool {
        let item = lineItem[index]
        return item >= 0 && marks.contains(item) && (index == 0 || lineItem[index - 1] != item)
    }

    /// Near white just above the current line, mid grey at the top.
    private func earlierWhite(age: Int) -> CGFloat {
        let oldest = CGFloat(max(visibleLines - 1, 1))
        let fraction = min(CGFloat(age - 1) / max(oldest - 1, 1), 1)
        return 0.82 - 0.34 * fraction
    }

    // MARK: - Styles

    /// A run's text as drawn: code as written, the rest in capitals.
    private static func shown(_ run: GlimpseRun) -> String {
        run.style == .code ? run.text : GlimpseFonts.titleText(run.text)
    }

    private static func runFont(_ run: GlimpseRun, base: NSFont) -> NSFont {
        run.style == .code ? .monospacedSystemFont(ofSize: (base.pointSize * 0.92).rounded(), weight: .medium) : base
    }

    /// How a run is drawn on a line of `font` whose plain text is `white`.
    private func attributes(_ run: GlimpseRun, font: NSFont, white: CGFloat) -> [NSAttributedString.Key: Any] {
        let tinted = { (red: CGFloat, green: CGFloat, blue: CGFloat) in
            NSColor(calibratedRed: red * white, green: green * white, blue: blue * white, alpha: 1)
        }
        var attributes: [NSAttributedString.Key: Any] = [.font: Self.runFont(run, base: font)]
        switch run.style {
        case .plain:
            attributes[.foregroundColor] = NSColor(white: white, alpha: 1)
        case .bold:
            let color = NSColor(white: min(white * 1.15 + 0.05, 1), alpha: 1)
            attributes[.foregroundColor] = color
            attributes[.strokeColor] = color
            attributes[.strokeWidth] = -4.0
        case .code:
            attributes[.foregroundColor] = tinted(0.82, 0.94, 0.86)
        case .link:
            let color = tinted(0.55, 0.78, 1.0)
            attributes[.foregroundColor] = color
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            attributes[.underlineColor] = color.withAlphaComponent(0.6)
        }
        return attributes
    }

    private func width(of run: GlimpseRun, font: NSFont) -> CGFloat {
        (Self.shown(run) as NSString).size(withAttributes: [.font: Self.runFont(run, base: font)]).width
    }

    // MARK: - Wrapping

    private func wrapIfNeeded() {
        let width = bounds.width - 2 * padding
        guard width > 0, width != wrappedWidth else { return }
        let fraction = lines.isEmpty ? 0 : CGFloat(current) / CGFloat(lines.count)
        lines = []
        lineRuns = []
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
                lineRuns.append([])
                lineItem.append(-1)
            }
            let wrapped = wrap(items[index], width: width, font: quiet.contains(index) ? quietFont : currentFont)
            lines += wrapped.map { $0.map(\.text).joined() }
            lineRuns += wrapped
            lineItem += Array(repeating: index, count: wrapped.count)
        }
    }

    /// Adds items at the end; `quietOnes` are indexes into `newItems`. If the
    /// newest line was current, the new newest line becomes current, so a
    /// followed transcript moves along.
    func append(_ newItems: [String], quiet quietOnes: Set<Int> = []) {
        append(runs: newItems.map { [GlimpseRun(text: $0)] }, quiet: quietOnes)
    }

    func append(runs newItems: [[GlimpseRun]], quiet quietOnes: Set<Int> = []) {
        guard !newItems.isEmpty else { return }
        let first = items.count
        items += newItems
        quiet.formUnion(quietOnes.map { first + $0 })
        guard wrappedWidth > 0 else { return }  // wrapped when first drawn
        let wasAtEnd = lines.isEmpty || current >= textLine(from: lines.count - 1, step: -1)
        wrapItems(from: first, width: wrappedWidth)
        if wasAtEnd, !lines.isEmpty { current = textLine(from: lines.count - 1, step: -1) }
        needsDisplay = true
    }

    /// Replaces the last item, for text revised as it arrives (speech being
    /// transcribed). Moves along with it if its last line was current.
    func replaceLast(runs: [GlimpseRun]) {
        guard !items.isEmpty else { return append(runs: [runs]) }
        replace([items.count - 1: runs])
    }

    /// Replaces items by index (relabelling them, say), keeping the current
    /// line in place, or at the end if it was there.
    func replace(_ changes: [Int: [GlimpseRun]]) {
        let changes = changes.filter { items.indices.contains($0.key) }
        guard let first = changes.keys.min() else { return }
        for (index, runs) in changes {
            items[index] = runs
            quiet.remove(index)
        }
        guard wrappedWidth > 0 else { return }
        let wasAtEnd = lines.isEmpty || current >= textLine(from: lines.count - 1, step: -1)
        let currentItem = lines.indices.contains(current) ? lineItem[current] : -1
        // wrapItems adds the gap before the item again.
        let gap = gapBetweenItems && first > 0 ? 1 : 0
        let keep = (lineItem.firstIndex(of: first) ?? lines.count) - gap
        lines.removeSubrange(keep...)
        lineRuns.removeSubrange(keep...)
        lineItem.removeSubrange(keep...)
        wrapItems(from: first, width: wrappedWidth)
        if wasAtEnd, !lines.isEmpty {
            current = textLine(from: lines.count - 1, step: -1)
        } else if currentItem >= first, let line = lineItem.firstIndex(of: currentItem) {
            current = line
        }
        current = min(current, max(lines.count - 1, 0))
        selection = nil
        anchor = nil
        needsDisplay = true
    }

    /// Greedy word wrap, measured in `font` (the current line's, the larger,
    /// for normal items) so a line fits whichever size it is drawn at. "\n"
    /// ends a line; a word wider than the line gets a line of its own.
    private func wrap(_ runs: [GlimpseRun], width: CGFloat, font: NSFont) -> [[GlimpseRun]] {
        var result: [[GlimpseRun]] = []
        for paragraph in Self.paragraphs(runs) {
            var line: [GlimpseRun] = []
            var lineWidth: CGFloat = 0
            for word in Self.words(paragraph) {
                let wordWidth = word.reduce(0) { $0 + self.width(of: $1, font: font) }
                guard let last = line.last else {
                    (line, lineWidth) = (word, wordWidth)
                    continue
                }
                // A space inside a link (or bold, code) keeps its style.
                let space = last.styled(like: word[0])
                    ? GlimpseRun(text: " ", style: last.style, url: last.url) : GlimpseRun(text: " ")
                let spaceWidth = self.width(of: space, font: font)
                if lineWidth + spaceWidth + wordWidth <= width {
                    line += [space] + word
                    lineWidth += spaceWidth + wordWidth
                } else {
                    result.append(Self.merged(line))
                    (line, lineWidth) = (word, wordWidth)
                }
            }
            if !line.isEmpty { result.append(Self.merged(line)) }
        }
        return result
    }

    /// Runs split at "\n".
    private static func paragraphs(_ runs: [GlimpseRun]) -> [[GlimpseRun]] {
        var paragraphs: [[GlimpseRun]] = [[]]
        for run in runs {
            for (index, part) in run.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                if index > 0 { paragraphs.append([]) }
                if !part.isEmpty { paragraphs[paragraphs.count - 1].append(GlimpseRun(text: String(part), style: run.style, url: run.url)) }
            }
        }
        return paragraphs
    }

    /// Words: runs split at spaces; a word can mix styles ("**bold**,").
    private static func words(_ runs: [GlimpseRun]) -> [[GlimpseRun]] {
        var words: [[GlimpseRun]] = []
        var startsWord = true
        for run in runs {
            for (index, part) in run.text.split(separator: " ", omittingEmptySubsequences: false).enumerated() {
                if index > 0 { startsWord = true }
                guard !part.isEmpty else { continue }
                if startsWord { words.append([]) }
                startsWord = false
                words[words.count - 1].append(GlimpseRun(text: String(part), style: run.style, url: run.url))
            }
        }
        return words
    }

    /// Neighbouring runs of the same style joined.
    private static func merged(_ runs: [GlimpseRun]) -> [GlimpseRun] {
        runs.reduce(into: []) { result, run in
            if let last = result.last, last.styled(like: run) {
                result[result.count - 1].text += run.text
            } else {
                result.append(run)
            }
        }
    }

    private func measure(_ text: String, font: NSFont? = nil) -> CGFloat {
        (GlimpseFonts.titleText(text) as NSString).size(withAttributes: [.font: font ?? currentFont]).width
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
        if event.clickCount == 1, let url = link(at: point) {
            GlimpseHost.emit(["event": "open", "url": url])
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

    private func link(at point: NSPoint) -> String? {
        linkFrames.first { $0.frame.contains(point) }?.url
    }

    // A pointing hand over links.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        (link(at: convert(event.locationInWindow, from: nil)) == nil ? NSCursor.arrow : NSCursor.pointingHand).set()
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
        needsDisplay = true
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
        needsDisplay = true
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
