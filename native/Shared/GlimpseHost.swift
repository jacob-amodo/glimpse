// GlimpseHost: the window shell every glimpse helper shares.
//
// A helper's main.swift calls `GlimpseHost.run(Content.self) { content in ... }`
// with a closure that builds the view for its decoded content. The host does
// the rest: reads the config line from stdin, opens a borderless window that
// can be dragged and closed from a right-click menu, reports events on stdout
// and obeys commands from stdin. The protocol is documented in
// lib/glimpse/glimpse.ex.

import AppKit
import Foundation

/// What a glimpse gives the host: its view and its natural size in points.
/// A `transparent` glimpse gets a clear, non-opaque window: its view draws
/// its own background, translucent or shaped. `onCommand` receives the
/// stdin commands other than close (a glimpse's actions), on the main thread.
/// `menuItems` adds items above Close in the right-click menu; it is asked
/// each time the menu opens.
struct GlimpseContent {
    let view: NSView
    let naturalSize: NSSize
    var transparent = false
    var onCommand: (([String: Any]) -> Void)?
    var menuItems: (() -> [NSMenuItem])?
}

/// A view that handles some left-drags itself (to select text, say) instead
/// of letting them move the window. `point` is in the view's coordinates.
protocol GlimpseMouseTarget: NSView {
    func takesMouse(at point: NSPoint) -> Bool
}

/// A failure the helper reports to the daemon as an `error` event.
struct GlimpseError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

/// Common window options; see Glimpse.WindowOptions.
struct WindowOptions: Decodable {
    let x: Double?
    let y: Double?
    let width: Double?
    let height: Double?
    let onTop: Bool?
    let title: String?

    enum CodingKeys: String, CodingKey {
        case x, y, width, height, title
        case onTop = "on_top"
    }
}

private struct Config<Content: Decodable>: Decodable {
    let window: WindowOptions
    let content: Content
}

/// Borderless windows can't become key by default; allowing it lets the
/// right-click menu and keyboard work. A left-drag moves the window unless it
/// starts where a `GlimpseMouseTarget` takes the mouse; a right-drag always
/// moves it. A right-click without dragging (or a control-click) shows the
/// window's menu, whatever view is under the mouse, so content views such as
/// web views can't replace it.
private final class GlimpseWindow: NSWindow {
    var makeMenu: (() -> NSMenu)?

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .rightMouseDown {
            if !draggedWindow(from: event), let menu = makeMenu?(), let view = contentView {
                NSMenu.popUpContextMenu(menu, with: event, for: view)
            }
        } else if event.type == .leftMouseDown, event.modifierFlags.contains(.control),
                  let menu = makeMenu?(), let view = contentView {
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        } else if event.type == .leftMouseDown, !targetTakesMouse(event) {
            performDrag(with: event)
        } else {
            super.sendEvent(event)
        }
    }

    /// Follows the mouse until the right button is released, moving the
    /// window once it has moved a few points. True if it moved.
    private func draggedWindow(from event: NSEvent) -> Bool {
        let start = NSEvent.mouseLocation
        let origin = frame.origin
        var moved = false
        while let next = nextEvent(matching: [.rightMouseDragged, .rightMouseUp]), next.type == .rightMouseDragged {
            let now = NSEvent.mouseLocation
            if !moved, hypot(now.x - start.x, now.y - start.y) < 4 { continue }
            moved = true
            setFrameOrigin(NSPoint(x: origin.x + now.x - start.x, y: origin.y + now.y - start.y))
        }
        return moved
    }

    private func targetTakesMouse(_ event: NSEvent) -> Bool {
        guard let content = contentView,
              var view = content.hitTest(content.convert(event.locationInWindow, from: nil))
        else { return false }
        while true {
            if let target = view as? GlimpseMouseTarget {
                return target.takesMouse(at: target.convert(event.locationInWindow, from: nil))
            }
            guard let parent = view.superview else { return false }
            view = parent
        }
    }
}

enum GlimpseHost {
    /// Runs the helper. Never returns: exits when the window closes.
    static func run<Content: Decodable>(
        _ contentType: Content.Type,
        makeContent: (Content) throws -> GlimpseContent
    ) -> Never {
        guard let line = readLine(), let data = line.data(using: .utf8) else {
            fail("no config on stdin")
        }
        let config: Config<Content>
        do {
            config = try JSONDecoder().decode(Config<Content>.self, from: data)
        } catch {
            fail("bad config: \(error)")
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        GlimpseFonts.register()

        let content: GlimpseContent
        do {
            content = try makeContent(config.content)
        } catch let error as GlimpseError {
            fail(error.message)
        } catch {
            fail("\(error)")
        }

        // The primary screen (with the menu bar) anchors coordinates, so they
        // don't depend on which screen has focus.
        guard let screen = NSScreen.screens.first else { fail("no screen") }
        let size = windowSize(config.window, natural: content.naturalSize, screen: screen)
        let origin = windowOrigin(config.window, size: size, screen: screen)

        let window = GlimpseWindow(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.hasShadow = true
        window.backgroundColor = content.transparent ? .clear : .windowBackgroundColor
        window.isOpaque = !content.transparent
        window.level = config.window.onTop == true ? .floating : .normal
        window.title = config.window.title ?? ""
        window.collectionBehavior = [.canJoinAllSpaces]

        window.makeMenu = { menu(adding: content.menuItems?() ?? []) }

        let container = NSView(frame: NSRect(origin: .zero, size: size))
        content.view.frame = container.bounds
        content.view.autoresizingMask = [.width, .height]
        container.addSubview(content.view)
        window.contentView = container
        window.orderFrontRegardless()

        emit(["event": "ready", "frame": topLeftFrame(window.frame, screen: screen)])
        listenForCommands(content.onCommand)
        app.run()
        exit(0)
    }

    // MARK: - Geometry

    /// Requested size; a single given side keeps the aspect ratio; with neither,
    /// the natural size shrunk to fit 80 % of the visible screen.
    private static func windowSize(_ options: WindowOptions, natural: NSSize, screen: NSScreen) -> NSSize {
        let natural = natural.width > 0 && natural.height > 0 ? natural : NSSize(width: 400, height: 300)
        let aspect = natural.width / natural.height
        switch (options.width, options.height) {
        case let (width?, height?):
            return NSSize(width: width, height: height)
        case let (width?, nil):
            return NSSize(width: width, height: (width / aspect).rounded())
        case let (nil, height?):
            return NSSize(width: (height * aspect).rounded(), height: height)
        case (nil, nil):
            let limit = screen.visibleFrame.size
            let scale = min(1, 0.8 * limit.width / natural.width, 0.8 * limit.height / natural.height)
            return NSSize(width: (natural.width * scale).rounded(), height: (natural.height * scale).rounded())
        }
    }

    /// Converts a top-left position on the main screen to AppKit's bottom-left
    /// origin; centres the window when no position was given.
    private static func windowOrigin(_ options: WindowOptions, size: NSSize, screen: NSScreen) -> NSPoint {
        let visible = screen.visibleFrame
        let left = options.x ?? (visible.minX + (visible.width - size.width) / 2).rounded()
        let top = options.y ?? (screen.frame.maxY - visible.maxY + (visible.height - size.height) / 2).rounded()
        return NSPoint(x: left, y: screen.frame.maxY - top - size.height)
    }

    private static func topLeftFrame(_ frame: NSRect, screen: NSScreen) -> [String: Double] {
        [
            "x": frame.minX,
            "y": screen.frame.maxY - frame.maxY,
            "width": frame.width,
            "height": frame.height,
        ]
    }

    // MARK: - Menu and commands

    private static let menuTarget = MenuTarget()

    private final class MenuTarget: NSObject {
        @objc func close(_ sender: Any?) { GlimpseHost.finish(by: "user") }
    }

    /// The glimpse's own items, then Close.
    private static func menu(adding items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        items.forEach(menu.addItem)
        if !items.isEmpty { menu.addItem(.separator()) }
        let item = NSMenuItem(title: "Close", action: #selector(MenuTarget.close(_:)), keyEquivalent: "")
        item.target = menuTarget
        menu.addItem(item)
        return menu
    }

    /// Reads commands on a background thread. End of stdin means the daemon is
    /// gone, so the window closes without reporting.
    private static func listenForCommands(_ onCommand: (([String: Any]) -> Void)?) {
        Thread.detachNewThread {
            while let line = readLine() {
                guard let data = line.data(using: .utf8),
                      let command = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let name = command["cmd"] as? String
                else { continue }
                DispatchQueue.main.async {
                    if name == "close" { finish(by: "command") } else { onCommand?(command) }
                }
            }
            DispatchQueue.main.async { exit(0) }
        }
    }

    // MARK: - Events

    static func finish(by closer: String) -> Never {
        emit(["event": "closed", "by": closer])
        exit(0)
    }

    static func fail(_ message: String) -> Never {
        emit(["event": "error", "message": message])
        exit(1)
    }

    static func emit(_ event: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: event, options: [.sortedKeys]) else { return }
        FileHandle.standardOutput.write(data + Data("\n".utf8))
    }
}
