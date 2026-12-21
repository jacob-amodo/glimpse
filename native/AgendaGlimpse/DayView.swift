// DayView: a day's events on a vertical line. The day is the title, all-day
// events sit under it; each timed event is a dot on the line with its time
// on the left, title on the right and location and people below. Past events
// fade, the current one is lit, a pulsing "now" mark sits on the line on
// today, declined events are struck through and tentative ones have a
// hollow dot. Redraws each minute, so the day moves on by itself.

import AppKit
import QuartzCore

struct AgendaEvent: Decodable {
    let title: String
    let start: String
    let end: String?
    let allDay: Bool
    let people: [String]
    let location: String?
    let status: String?

    enum CodingKeys: String, CodingKey {
        case title, start, end, people, location, status
        case allDay = "all_day"
    }
}

struct AgendaContent: Decodable {
    let date: String
    let events: [AgendaEvent]
}

final class DayView: NSView {
    private static let accent = NSColor(red: 1, green: 0.62, blue: 0.25, alpha: 1)
    private static let padding: CGFloat = 28, lineX: CGFloat = 104, textX: CGFloat = 128
    private static let rowHeight: CGFloat = 64, headerHeight: CGFloat = 58, allDayHeight: CGFloat = 26

    private let day: Date?
    private let allDay: [AgendaEvent]
    private let timed: [(event: AgendaEvent, start: Date, end: Date?)]
    private var focused: Int?  // index into timed
    private let nowDot = CALayer()
    private var timer: Timer?

    init(_ content: AgendaContent) {
        day = DayView.dayFormatter.date(from: content.date)
        allDay = content.events.filter(\.allDay)
        timed = content.events.filter { !$0.allDay }.compactMap { event in
            DayView.instant(event.start).map { (event, $0, event.end.flatMap(DayView.instant)) }
        }
        super.init(frame: .zero)
        wantsLayer = true
        nowDot.backgroundColor = Self.accent.cgColor
        nowDot.bounds = CGRect(x: 0, y: 0, width: 12, height: 12)
        nowDot.cornerRadius = 6
        nowDot.shadowColor = Self.accent.cgColor
        nowDot.shadowOpacity = 0.9
        nowDot.shadowRadius = 6
        nowDot.shadowOffset = .zero
        let pulse = CABasicAnimation(keyPath: "transform.scale")
        pulse.fromValue = 0.75
        pulse.toValue = 1.25
        pulse.duration = 1.1
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        nowDot.add(pulse, forKey: "pulse")
        layer?.addSublayer(nowDot)
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.needsDisplay = true }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    /// Height that shows every event.
    var contentHeight: CGFloat {
        Self.padding * 2 + Self.headerHeight + CGFloat(allDay.count) * Self.allDayHeight
            + (allDay.isEmpty ? 0 : 12) + CGFloat(max(timed.count, 1)) * Self.rowHeight
    }

    /// Highlights the `n`th event in the order shown (1-based, all-day
    /// first) and scrolls it into view; 0 clears.
    func focus(_ n: Int) {
        let index = n - 1 - allDay.count
        focused = timed.indices.contains(index) ? index : nil
        needsDisplay = true
        if let focused {
            scrollToVisible(NSRect(x: 0, y: rowTop(focused) - 20, width: bounds.width, height: Self.rowHeight + 40))
        }
    }

    // MARK: - Drawing

    private var timelineTop: CGFloat {
        Self.padding + Self.headerHeight + CGFloat(allDay.count) * Self.allDayHeight + (allDay.isEmpty ? 0 : 12)
    }

    private func rowTop(_ index: Int) -> CGFloat { timelineTop + CGFloat(index) * Self.rowHeight }

    override func draw(_ dirtyRect: NSRect) {
        let now = Date()
        drawHeader()
        for (i, event) in allDay.enumerated() {
            let y = Self.padding + Self.headerHeight + CGFloat(i) * Self.allDayHeight
            text("ALL DAY", .systemFont(ofSize: 10, weight: .semibold), white: 0.5, kern: 1)
                .draw(at: NSPoint(x: Self.padding, y: y + 3))
            text(event.title, .systemFont(ofSize: 14, weight: .medium), white: 0.9, struck: event.status == "declined")
                .draw(at: NSPoint(x: Self.textX, y: y))
        }
        guard !timed.isEmpty else {
            text("No events", .systemFont(ofSize: 14), white: 0.5).draw(at: NSPoint(x: Self.textX, y: timelineTop))
            nowDot.isHidden = true
            return
        }

        // The line, from the first dot to the last.
        let line = NSBezierPath()
        line.move(to: NSPoint(x: Self.lineX, y: rowTop(0) + 10))
        line.line(to: NSPoint(x: Self.lineX, y: rowTop(timed.count - 1) + 10))
        line.lineWidth = 1.5
        NSColor(white: 1, alpha: 0.25).setStroke()
        line.stroke()

        for (i, item) in timed.enumerated() {
            drawRow(i, item.event, start: item.start, end: item.end, now: now)
        }
        placeNow(now)
    }

    private func drawHeader() {
        let title = day.map { Self.headerFormatter.string(from: $0) } ?? "Today"
        let font = GlimpseFonts.title(size: 20)
        NSAttributedString(string: GlimpseFonts.titleText(title), attributes: [
            .font: font, .foregroundColor: NSColor(white: 1, alpha: 0.95),
        ]).draw(at: NSPoint(x: Self.padding, y: Self.padding))
        let count = timed.count + allDay.count
        text(count == 1 ? "1 event" : "\(count) events", .systemFont(ofSize: 11, weight: .medium), white: 0.5)
            .draw(at: NSPoint(x: Self.padding, y: Self.padding + 30))
    }

    private func drawRow(_ i: Int, _ event: AgendaEvent, start: Date, end: Date?, now: Date) {
        let top = rowTop(i)
        let declined = event.status == "declined"
        let current = start <= now && now < (end ?? start.addingTimeInterval(60))
        let past = (end ?? start) <= now && !current
        let fade: CGFloat = declined ? 0.4 : past ? 0.5 : 1

        if focused == i {
            let box = NSBezierPath(roundedRect: NSRect(x: Self.padding - 10, y: top - 8,
                                                       width: bounds.width - 2 * Self.padding + 20,
                                                       height: Self.rowHeight - 6), xRadius: 10, yRadius: 10)
            NSColor(white: 1, alpha: 0.08).setFill()
            box.fill()
        }

        // Times, right-aligned to the line.
        let startText = text(Self.timeFormatter.string(from: start),
                             .monospacedDigitSystemFont(ofSize: 14, weight: .semibold), white: 0.95 * fade)
        startText.draw(at: NSPoint(x: Self.lineX - 16 - startText.size().width, y: top + 1))
        if let end {
            let endText = text(Self.timeFormatter.string(from: end), .monospacedDigitSystemFont(ofSize: 11, weight: .regular),
                               white: 0.5 * fade)
            endText.draw(at: NSPoint(x: Self.lineX - 16 - endText.size().width, y: top + 21))
        }

        // The dot: filled, hollow for tentative or unanswered, lit when current.
        let radius: CGFloat = current ? 6 : 5
        let dot = NSBezierPath(ovalIn: NSRect(x: Self.lineX - radius, y: top + 10 - radius,
                                              width: radius * 2, height: radius * 2))
        let hollow = event.status == "tentative" || event.status == "needsAction"
        let colour = current ? Self.accent : NSColor(white: 1, alpha: 0.9 * fade)
        if hollow && !current {
            NSColor(white: 0.12, alpha: 1).setFill()
            dot.fill()
            dot.lineWidth = 1.5
            colour.setStroke()
            dot.stroke()
        } else {
            colour.setFill()
            dot.fill()
        }

        // Title and, below it, where and with whom.
        let width = bounds.width - Self.textX - Self.padding
        let title = text(event.title, .systemFont(ofSize: 15, weight: .semibold),
                         white: (current ? 1 : 0.95) * fade, struck: declined)
        title.draw(with: NSRect(x: Self.textX, y: top, width: width, height: 20),
                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        let subtitle = Self.subtitle(event)
        if !subtitle.isEmpty {
            text(subtitle, .systemFont(ofSize: 12), white: 0.6 * fade)
                .draw(with: NSRect(x: Self.textX, y: top + 21, width: width, height: 34),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }

    /// Puts the pulsing dot on the line at now: on the current event, else
    /// between the events either side; hidden on other days.
    private func placeNow(_ now: Date) {
        guard let day, Calendar.current.isDate(day, inSameDayAs: now) else {
            nowDot.isHidden = true
            return
        }
        var y: CGFloat
        if let i = timed.lastIndex(where: { $0.start <= now && now < ($0.end ?? $0.start.addingTimeInterval(60)) }) {
            y = rowTop(i) + 10
        } else if let next = timed.firstIndex(where: { $0.start > now }) {
            y = next == 0 ? rowTop(0) - 18 : rowTop(next) - Self.rowHeight / 2 + 10
        } else {
            y = rowTop(timed.count - 1) + 10 + Self.rowHeight / 2
        }
        if timed.firstIndex(where: { $0.start > now }) == 0 { y = max(y, timelineTop - 8) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        nowDot.isHidden = false
        nowDot.position = CGPoint(x: Self.lineX, y: y)
        CATransaction.commit()
    }

    // MARK: - Text

    private func text(_ string: String, _ font: NSFont, white: CGFloat, kern: CGFloat = 0,
                      struck: Bool = false) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor(white: 1, alpha: white), .kern: kern, .paragraphStyle: style,
        ]
        if struck { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return NSAttributedString(string: string, attributes: attributes)
    }

    /// "Location · Ann, Bob, Cy +2 more".
    private static func subtitle(_ event: AgendaEvent) -> String {
        var parts: [String] = []
        if let location = event.location { parts.append(location) }
        if !event.people.isEmpty {
            let shown = event.people.prefix(4).joined(separator: ", ")
            parts.append(event.people.count > 4 ? "\(shown) +\(event.people.count - 4) more" : shown)
        }
        return parts.joined(separator: "  ·  ")
    }

    // MARK: - Dates

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    private static let headerFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static func instant(_ iso: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: iso) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: iso)
    }
}
