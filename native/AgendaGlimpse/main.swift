// agenda-glimpse: a day's events on a vertical line (see DayView).
// Content (validated by Glimpse.Kinds.Agenda, parsed by Glimpse.Agenda):
//   {"date": "2026-12-21", "events": [{"title": "...", "start": ISO, "end": ISO | null,
//    "all_day": false, "people": [...], "location": "..." | null, "status": "..." | null}]}
// Commands: {"cmd": "focus", "event": N} (from 1; 0 clears).

import AppKit

GlimpseHost.run(AgendaContent.self) { content in
    let day = DayView(content)
    let width: CGFloat = 520
    let maxHeight = (NSScreen.main?.visibleFrame.height ?? 900) * 0.8
    let size = NSSize(width: width, height: min(day.contentHeight, maxHeight))

    // Scrolls when the day is taller than the window.
    let scroll = NSScrollView(frame: NSRect(origin: .zero, size: size))
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = day.contentHeight > size.height
    scroll.scrollerStyle = .overlay
    scroll.autoresizingMask = [.width, .height]
    day.frame = NSRect(x: 0, y: 0, width: width, height: day.contentHeight)
    day.autoresizingMask = [.width]
    scroll.documentView = day

    let onCommand: ([String: Any]) -> Void = { command in
        if command["cmd"] as? String == "focus" { day.focus(command["event"] as? Int ?? 0) }
    }
    return GlimpseContent(
        view: GlimpsePanel.frosted(scroll), naturalSize: size, transparent: true, onCommand: onCommand
    )
}
