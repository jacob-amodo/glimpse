// VimView: draws a VimScreen on the glimpse panel and sends the user's keys,
// clicks and scrolling to Neovim. The default background is left clear, so
// the panel shows through; other backgrounds are drawn.

import AppKit

@MainActor
final class VimView: NSView, GlimpseMouseTarget {
    static let padding: CGFloat = 14

    private let nvim: Nvim
    private var screen = VimScreen()
    private let font: NSFont
    private let boldFont: NSFont
    private let italicFont: NSFont
    private let boldItalicFont: NSFont
    let cellSize: NSSize
    private var attached = false
    private var scrollRemainder: CGFloat = 0
    private var focused: Bool { window?.isKeyWindow == true && window?.firstResponder === self }

    init(nvim: Nvim, fontSize: CGFloat) {
        self.nvim = nvim
        font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        boldFont = .monospacedSystemFont(ofSize: fontSize, weight: .bold)
        italicFont = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        boldItalicFont = NSFontManager.shared.convert(boldFont, toHaveTrait: .italicFontMask)
        let width = ("M" as NSString).size(withAttributes: [.font: font]).width
        cellSize = NSSize(width: width, height: ceil(font.ascender - font.descender + font.leading) + 3)
        super.init(frame: .zero)
        nvim.onNotification = { [weak self] method, params in
            guard method == "redraw", let self else { return }
            if screen.apply(params) { needsDisplay = true }
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    nonisolated func takesMouse(at point: NSPoint) -> Bool { true }

    /// The window size for `columns` by `rows` cells.
    func size(columns: Int, rows: Int) -> NSSize {
        NSSize(width: CGFloat(columns) * cellSize.width + 2 * Self.padding,
               height: CGFloat(rows) * cellSize.height + 2 * Self.padding)
    }

    private var gridSize: (columns: Int, rows: Int) {
        (max(Int((bounds.width - 2 * Self.padding) / cellSize.width), 20),
         max(Int((bounds.height - 2 * Self.padding) / cellSize.height), 5))
    }

    // MARK: - Attaching and resizing

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, !attached else { return }
        attached = true
        let (columns, rows) = gridSize
        nvim.request("nvim_ui_attach", [.int(Int64(columns)), .int(Int64(rows)),
                                        .map([(.string("ext_linegrid"), .bool(true)), (.string("rgb"), .bool(true))])])
        window.makeFirstResponder(self)
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.needsDisplay = true }
            }
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard attached else { return }
        let (columns, rows) = gridSize
        nvim.request("nvim_ui_try_resize", [.int(Int64(columns)), .int(Int64(rows))])
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        for row in 0 ..< screen.rows {
            drawBackgrounds(row)
            drawText(row)
        }
        drawCursor()
    }

    private func cellRect(_ row: Int, _ column: Int, width: Int = 1) -> NSRect {
        NSRect(x: Self.padding + CGFloat(column) * cellSize.width, y: Self.padding + CGFloat(row) * cellSize.height,
               width: CGFloat(width) * cellSize.width, height: cellSize.height)
    }

    private func colours(_ highlight: VimHighlight) -> (foreground: Int, background: Int?) {
        let foreground = highlight.foreground ?? screen.defaultForeground
        let background = highlight.background
        if highlight.reverse { return (background ?? screen.defaultBackground, foreground) }
        return (foreground, background == screen.defaultBackground ? nil : background)
    }

    private static func color(_ rgb: Int, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                blue: CGFloat(rgb & 0xFF) / 255, alpha: alpha)
    }

    /// Runs of cells sharing a background colour, filled.
    private func drawBackgrounds(_ row: Int) {
        let cells = screen.cells[row]
        var column = 0
        while column < cells.count {
            let highlight = screen.highlight(cells[column].highlight)
            guard let background = colours(highlight).background else { column += 1; continue }
            var end = column + 1
            while end < cells.count, colours(screen.highlight(cells[end].highlight)).background == background { end += 1 }
            Self.color(background, alpha: 1 - CGFloat(highlight.blend) / 100 * 0.6).setFill()
            cellRect(row, column, width: end - column).fill()
            column = end
        }
    }

    /// ASCII runs with one highlight are drawn as one string; other cells
    /// (wide characters, symbols from fallback fonts) one by one, so the grid
    /// stays aligned.
    private func drawText(_ row: Int) {
        let cells = screen.cells[row]
        var column = 0
        while column < cells.count {
            let cell = cells[column]
            if cell.text.isEmpty || cell.text == " " {
                drawDecorations(row, column, 1, screen.highlight(cell.highlight))
                column += 1
                continue
            }
            var end = column + 1
            if cell.text.utf8.count == 1 {
                while end < cells.count, cells[end].highlight == cell.highlight, cells[end].text.utf8.count == 1 { end += 1 }
            }
            let text = cells[column ..< end].map(\.text).joined()
            draw(text, at: row, column, screen.highlight(cell.highlight))
            column = end
        }
    }

    private func attributes(_ highlight: VimHighlight, foreground: Int? = nil) -> [NSAttributedString.Key: Any] {
        let face = highlight.bold ? (highlight.italic ? boldItalicFont : boldFont) : (highlight.italic ? italicFont : font)
        return [.font: face, .foregroundColor: Self.color(foreground ?? colours(highlight).foreground)]
    }

    private func draw(_ text: String, at row: Int, _ column: Int, _ highlight: VimHighlight, foreground: Int? = nil) {
        let rect = cellRect(row, column)
        (text as NSString).draw(at: NSPoint(x: rect.minX, y: rect.minY + 1.5), withAttributes: attributes(highlight, foreground: foreground))
        drawDecorations(row, column, text.count, highlight)
    }

    private func drawDecorations(_ row: Int, _ column: Int, _ width: Int, _ highlight: VimHighlight) {
        guard highlight.underline || highlight.undercurl || highlight.strikethrough else { return }
        let rect = cellRect(row, column, width: width)
        Self.color(highlight.special ?? (highlight.undercurl ? screen.defaultSpecial : colours(highlight).foreground)).setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1
        if highlight.strikethrough {
            path.move(to: NSPoint(x: rect.minX, y: rect.midY))
            path.line(to: NSPoint(x: rect.maxX, y: rect.midY))
        }
        if highlight.underline || highlight.undercurl {
            let y = rect.maxY - 2
            path.move(to: NSPoint(x: rect.minX, y: y))
            if highlight.undercurl {
                var x = rect.minX
                while x < rect.maxX {
                    path.line(to: NSPoint(x: min(x + 2, rect.maxX), y: y + (Int(x) / 2 % 2 == 0 ? -1.5 : 1.5)))
                    x += 2
                }
            } else {
                path.line(to: NSPoint(x: rect.maxX, y: y))
            }
        }
        path.stroke()
    }

    private func drawCursor() {
        let (row, column) = (screen.cursorRow, screen.cursorColumn)
        guard !screen.busy, row < screen.rows, column < screen.columns else { return }
        let cell = screen.cells[row][column]
        let highlight = screen.highlight(cell.highlight)
        let colour = Self.color(colours(highlight).foreground)
        let rect = cellRect(row, column, width: column + 1 < screen.columns && screen.cells[row][column + 1].text.isEmpty ? 2 : 1)
        let shape = screen.cursorShape
        guard focused else {
            colour.setStroke()
            NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5)).stroke()
            return
        }
        colour.setFill()
        switch shape.kind {
        case .vertical:
            NSRect(x: rect.minX, y: rect.minY, width: max(1, rect.width * CGFloat(shape.percentage) / 100), height: rect.height).fill()
        case .horizontal:
            let height = max(1, rect.height * CGFloat(shape.percentage) / 100)
            NSRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height).fill()
        case .block:
            rect.fill()
            if !cell.text.isEmpty, cell.text != " " {
                draw(cell.text, at: row, column, highlight, foreground: colours(highlight).background ?? screen.defaultBackground)
            }
        }
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if flags.contains(.command) {
            if event.charactersIgnoringModifiers == "v", let text = NSPasteboard.general.string(forType: .string) {
                nvim.request("nvim_paste", [.string(text), .bool(true), .int(-1)])
            }
            return
        }
        if let keys = Self.keys(for: event, flags: flags) { nvim.request("nvim_input", [.string(keys)]) }
    }

    private static let named: [Int: String] = [
        NSUpArrowFunctionKey: "Up", NSDownArrowFunctionKey: "Down", NSLeftArrowFunctionKey: "Left",
        NSRightArrowFunctionKey: "Right", NSHomeFunctionKey: "Home", NSEndFunctionKey: "End",
        NSPageUpFunctionKey: "PageUp", NSPageDownFunctionKey: "PageDown", NSDeleteFunctionKey: "Del",
        NSHelpFunctionKey: "Insert", 0x7F: "BS", 0x08: "BS", 0x09: "Tab", 0x19: "Tab", 0x0D: "CR", 0x03: "CR",
        0x1B: "Esc", 0x20: "Space",
    ].merging(Dictionary(uniqueKeysWithValues: (1 ... 12).map { (NSF1FunctionKey + $0 - 1, "F\($0)") })) { a, _ in a }

    /// Vim key notation for a key press: `<C-w>`, `<S-Tab>`, `<lt>`, `é`.
    static func keys(for event: NSEvent, flags: NSEvent.ModifierFlags) -> String? {
        guard let raw = event.charactersIgnoringModifiers?.unicodeScalars.first else { return nil }
        if let name = named[Int(raw.value)], name != "Space" || !flags.isDisjoint(with: [.control, .option]) {
            var prefix = ""
            if flags.contains(.control) { prefix += "C-" }
            if flags.contains(.option) { prefix += "M-" }
            if flags.contains(.shift) { prefix += "S-" }
            return "<\(prefix)\(name)>"
        }
        if flags.contains(.control) {
            let key = event.charactersIgnoringModifiers ?? ""
            return "<C-\(key == "<" ? "lt" : key)>"
        }
        guard let text = event.characters, !text.isEmpty else { return nil }
        return text.replacingOccurrences(of: "<", with: "<lt>")
    }

    // MARK: - Mouse

    private func cell(at event: NSEvent) -> (row: Int, column: Int) {
        let point = convert(event.locationInWindow, from: nil)
        let column = Int((point.x - Self.padding) / cellSize.width)
        let row = Int((point.y - Self.padding) / cellSize.height)
        return (min(max(row, 0), max(screen.rows - 1, 0)), min(max(column, 0), max(screen.columns - 1, 0)))
    }

    private func mouse(_ button: String, _ action: String, _ event: NSEvent) {
        let (row, column) = cell(at: event)
        var modifiers = ""
        if event.modifierFlags.contains(.shift) { modifiers += "S" }
        if event.modifierFlags.contains(.control) { modifiers += "C" }
        if event.modifierFlags.contains(.option) { modifiers += "A" }
        nvim.request("nvim_input_mouse", [.string(button), .string(action), .string(modifiers), .int(0),
                                          .int(Int64(row)), .int(Int64(column))])
    }

    override func mouseDown(with event: NSEvent) {
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        mouse("left", "press", event)
    }

    override func mouseDragged(with event: NSEvent) { mouse("left", "drag", event) }
    override func mouseUp(with event: NSEvent) { mouse("left", "release", event) }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / cellSize.height : event.scrollingDeltaY
        scrollRemainder += delta
        while abs(scrollRemainder) >= 1 {
            mouse("wheel", scrollRemainder > 0 ? "up" : "down", event)
            scrollRemainder -= scrollRemainder > 0 ? 1 : -1
        }
    }
}
