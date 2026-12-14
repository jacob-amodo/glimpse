// VimScreen: Neovim's screen as its UI protocol (ext_linegrid) describes it:
// a grid of cells, highlight attributes, colours, the cursor and its shape.

import Foundation

/// One highlight: colours as 0xRRGGBB (nil: the default) and styles.
struct VimHighlight {
    var foreground: Int?
    var background: Int?
    var special: Int?
    var reverse = false
    var bold = false
    var italic = false
    var underline = false
    var undercurl = false
    var strikethrough = false
    /// 0 (opaque) to 100 (transparent), for floating windows.
    var blend = 0

    init() {}

    init(_ attributes: MsgPack) {
        foreground = attributes["foreground"]?.int
        background = attributes["background"]?.int
        special = attributes["special"]?.int
        reverse = attributes["reverse"]?.bool ?? false
        bold = attributes["bold"]?.bool ?? false
        italic = attributes["italic"]?.bool ?? false
        underline = attributes["underline"]?.bool ?? false
        undercurl = attributes["undercurl"]?.bool ?? false
        strikethrough = attributes["strikethrough"]?.bool ?? false
        blend = attributes["blend"]?.int ?? 0
    }
}

/// How the cursor is drawn in a mode.
struct VimCursorShape {
    enum Kind { case block, vertical, horizontal }
    var kind = Kind.block
    /// Percentage of the cell the bar takes.
    var percentage = 100
}

struct VimScreen {
    struct Cell {
        var text = " "
        var highlight = 0
    }

    private(set) var columns = 0
    private(set) var rows = 0
    private(set) var cells: [[Cell]] = []
    private(set) var highlights: [Int: VimHighlight] = [:]
    private(set) var defaultForeground = 0xFFFFFF
    private(set) var defaultBackground = 0x000000
    private(set) var defaultSpecial = 0xFF0000
    private(set) var cursorRow = 0
    private(set) var cursorColumn = 0
    private(set) var cursorShape = VimCursorShape()
    private(set) var busy = false
    private var modeShapes: [VimCursorShape] = []

    func highlight(_ id: Int) -> VimHighlight { highlights[id] ?? VimHighlight() }

    /// Applies one `redraw` notification. True when it ends with `flush`:
    /// time to draw.
    mutating func apply(_ batches: [MsgPack]) -> Bool {
        var flushed = false
        for batch in batches {
            guard let parts = batch.array, let name = parts.first?.string else { continue }
            for case let .array(args) in parts.dropFirst() {
                if name == "flush" { flushed = true } else { apply(name, args) }
            }
        }
        return flushed
    }

    private mutating func apply(_ name: String, _ args: [MsgPack]) {
        switch name {
        case "grid_resize":
            guard args.count >= 3, let width = args[1].int, let height = args[2].int else { return }
            resize(columns: width, rows: height)
        case "default_colors_set":
            if let fg = args.first?.int, fg >= 0 { defaultForeground = fg }
            if args.count > 1, let bg = args[1].int, bg >= 0 { defaultBackground = bg }
            if args.count > 2, let sp = args[2].int, sp >= 0 { defaultSpecial = sp }
        case "hl_attr_define":
            guard args.count >= 2, let id = args[0].int else { return }
            highlights[id] = VimHighlight(args[1])
        case "grid_line":
            line(args)
        case "grid_clear":
            cells = Array(repeating: Array(repeating: Cell(), count: columns), count: rows)
        case "grid_cursor_goto":
            guard args.count >= 3, let row = args[1].int, let column = args[2].int else { return }
            (cursorRow, cursorColumn) = (row, column)
        case "grid_scroll":
            scroll(args.compactMap(\.int))
        case "mode_info_set":
            modeShapes = (args.count > 1 ? args[1].array ?? [] : []).map(Self.shape)
        case "mode_change":
            if args.count > 1, let index = args[1].int, modeShapes.indices.contains(index) {
                cursorShape = modeShapes[index]
            }
        case "busy_start": busy = true
        case "busy_stop": busy = false
        default: break
        }
    }

    private static func shape(_ info: MsgPack) -> VimCursorShape {
        var shape = VimCursorShape()
        switch info["cursor_shape"]?.string {
        case "vertical": shape.kind = .vertical
        case "horizontal": shape.kind = .horizontal
        default: shape.kind = .block
        }
        shape.percentage = info["cell_percentage"]?.int ?? 100
        return shape
    }

    private mutating func resize(columns newColumns: Int, rows newRows: Int) {
        var grid = Array(repeating: Array(repeating: Cell(), count: newColumns), count: newRows)
        for row in 0 ..< min(rows, newRows) {
            for column in 0 ..< min(columns, newColumns) { grid[row][column] = cells[row][column] }
        }
        (cells, columns, rows) = (grid, newColumns, newRows)
        cursorRow = min(cursorRow, max(newRows - 1, 0))
        cursorColumn = min(cursorColumn, max(newColumns - 1, 0))
    }

    /// `[grid, row, col_start, cells, wrap]`; each cell is `[text, hl_id?,
    /// repeat?]`, the highlight carrying over from the cell before.
    private mutating func line(_ args: [MsgPack]) {
        guard args.count >= 4, let row = args[1].int, var column = args[2].int,
              let items = args[3].array, row < rows else { return }
        var highlight = 0
        for case let .array(item) in items {
            guard let text = item.first?.string else { continue }
            if item.count > 1, let id = item[1].int { highlight = id }
            let count = item.count > 2 ? item[2].int ?? 1 : 1
            for _ in 0 ..< count where column < columns {
                cells[row][column] = Cell(text: text, highlight: highlight)
                column += 1
            }
        }
    }

    /// `[grid, top, bot, left, right, rows, cols]`: moves a region up (rows
    /// > 0) or down; Neovim redraws what is uncovered.
    private mutating func scroll(_ n: [Int]) {
        guard n.count >= 6 else { return }
        let (top, bottom, left, right, count) = (n[1], min(n[2], rows), n[3], min(n[4], columns), n[5])
        let order = count > 0 ? Array(top ..< bottom - count) : Array((top - count ..< bottom).reversed())
        for row in order where row + count >= 0 && row + count < rows {
            for column in left ..< right { cells[row][column] = cells[row + count][column] }
        }
    }
}
