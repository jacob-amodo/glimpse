// EmailView: the email header fixed at the top, the body below it.
// EmailHeaderView: the subject in white (up to three lines), then the
// sender (name, then address, dimmer) on the left and the date on the
// right, smaller and grey, over a thin rule.

import AppKit

final class EmailView: NSView {
    private let header: EmailHeaderView
    private let body: GlimpseStepTextView

    init(header: EmailHeaderView, body: GlimpseStepTextView) {
        self.header = header
        self.body = body
        super.init(frame: .zero)
        addSubview(header)
        addSubview(body)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    var naturalSize: NSSize {
        let bodySize = body.naturalSize
        return NSSize(width: bodySize.width, height: header.height(width: bodySize.width) + bodySize.height)
    }

    // The subject wraps to the width, so the header's height follows it.
    override func layout() {
        super.layout()
        let headerHeight = min(header.height(width: bounds.width), bounds.height)
        header.frame = NSRect(x: 0, y: bounds.height - headerHeight, width: bounds.width, height: headerHeight)
        body.frame = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - headerHeight)
    }
}

final class EmailHeaderView: NSView {
    private let subjectFont: NSFont
    private let metaFont: NSFont
    private let padding: CGFloat
    private let subject: String
    private let sender: String
    private let address: String
    private let date: String
    private static let maxSubjectLines = 3

    init(subject: String, sender: String?, address: String?, date: String?, size: CGFloat) {
        subjectFont = GlimpseFonts.title(size: size)
        metaFont = GlimpseFonts.title(size: (size * 0.65).rounded())
        padding = GlimpseStepTextView.padding(size: size)
        self.subject = GlimpseFonts.titleText(subject)
        self.sender = GlimpseFonts.titleText(sender ?? address ?? "")
        self.address = sender == nil ? "" : GlimpseFonts.titleText(address ?? "")
        self.date = GlimpseFonts.titleText(Self.format(date: date))
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Top padding, subject lines, a gap, the sender line, a gap, the rule.
    func height(width: CGFloat) -> CGFloat {
        let subjectLines = CGFloat(subjectLines(width: width).count)
        return padding + subjectLines * lineHeight(subjectFont) + padding / 3
            + lineHeight(metaFont) + padding / 2 + 1
    }

    override func draw(_ dirtyRect: NSRect) {
        let width = bounds.width - 2 * padding
        var top = bounds.height - padding

        for line in subjectLines(width: width + 2 * padding) {
            top -= lineHeight(subjectFont)
            draw(line, font: subjectFont, color: .white, at: NSPoint(x: padding, y: top))
        }
        top -= padding / 3 + lineHeight(metaFont)

        let dateWidth = measure(date, metaFont)
        draw(date, font: metaFont, color: NSColor(white: 0.58, alpha: 1),
             at: NSPoint(x: bounds.width - padding - dateWidth, y: top))

        // Name, then the address if it fits before the date.
        let room = width - dateWidth - padding
        let name = fit(sender, metaFont, room)
        draw(name, font: metaFont, color: NSColor(white: 0.78, alpha: 1), at: NSPoint(x: padding, y: top))
        let addressX = padding + measure(name, metaFont) + padding / 2
        if !address.isEmpty, addressX + measure(address, metaFont) <= padding + room {
            draw(address, font: metaFont, color: NSColor(white: 0.42, alpha: 1), at: NSPoint(x: addressX, y: top))
        }

        NSColor(white: 1, alpha: 0.14).setFill()
        NSRect(x: padding, y: 0, width: width, height: 1).fill()
    }

    // MARK: - Text

    private func subjectLines(width: CGFloat) -> [String] {
        let room = width - 2 * padding
        var lines: [String] = []
        var line = ""
        for word in subject.split(separator: " ") {
            let candidate = line.isEmpty ? String(word) : line + " " + word
            if line.isEmpty || measure(candidate, subjectFont) <= room {
                line = candidate
            } else {
                lines.append(line)
                line = String(word)
            }
        }
        if !line.isEmpty { lines.append(line) }
        guard lines.count > Self.maxSubjectLines else { return lines }
        let kept = Array(lines.prefix(Self.maxSubjectLines))
        return kept.dropLast() + [fit(kept.last! + " …", subjectFont, room)]
    }

    /// `text` cut with an ellipsis to fit `width`.
    private func fit(_ text: String, _ font: NSFont, _ width: CGFloat) -> String {
        guard measure(text, font) > width else { return text }
        var cut = text
        while !cut.isEmpty, measure(cut + "…", font) > width { cut.removeLast() }
        return cut.trimmingCharacters(in: .whitespaces) + "…"
    }

    private func draw(_ text: String, font: NSFont, color: NSColor, at point: NSPoint) {
        (text as NSString).draw(at: point, withAttributes: [.font: font, .foregroundColor: color])
    }

    private func measure(_ text: String, _ font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    private func lineHeight(_ font: NSFont) -> CGFloat {
        (GlimpseStepTextView.height(of: font) * GlimpseStepTextView.lineSpacing).rounded()
    }

    /// An ISO 8601 date in local time, like "10 DEC 2026, 12:11"; anything
    /// else as written.
    private static func format(date: String?) -> String {
        guard let date else { return "" }
        let parser = ISO8601DateFormatter()
        guard let parsed = parser.date(from: date) else { return date }
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM yyyy, HH:mm"
        return formatter.string(from: parsed)
    }
}
