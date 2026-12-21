// DrawingView: the views of a manufacture drawing (front, top, right and
// isometric, from priv/scripts/step_views.py) laid out in third-angle
// position at one scale, each labelled, with no sheet border, title block or
// notes. Scroll or pinch zooms about the pointer, drag pans, double-click
// fits again.

import AppKit
import QuartzCore

/// One view's polylines: flat x, y pairs in mm, y up.
struct ProjectedView: Decodable {
    let visible: [[Double]]
    let hidden: [[Double]]

    /// (minX, minY, maxX, maxY) of the visible lines.
    var extent: CGRect {
        var lower = CGPoint(x: Double.infinity, y: .infinity), upper = CGPoint(x: -Double.infinity, y: -.infinity)
        for line in visible {
            for i in stride(from: 0, to: line.count - 1, by: 2) {
                lower = CGPoint(x: min(lower.x, line[i]), y: min(lower.y, line[i + 1]))
                upper = CGPoint(x: max(upper.x, line[i]), y: max(upper.y, line[i + 1]))
            }
        }
        return lower.x.isFinite ? CGRect(x: lower.x, y: lower.y, width: upper.x - lower.x, height: upper.y - lower.y)
            : .zero
    }
}

struct Projection: Decodable {
    let views: [String: ProjectedView]
}

final class DrawingView: NSView, GlimpseMouseTarget {
    private static let order = ["top", "iso", "front", "right"]  // grid, row by row from the top
    private static let labels = ["front": "FRONT", "top": "TOP", "right": "RIGHT", "iso": "ISOMETRIC"]
    private static let guideColour = NSColor(red: 1, green: 0.62, blue: 0.25, alpha: 0.85)
    private let padding: CGFloat = 36

    private var views: [String: ProjectedView] = [:]
    /// Each view's origin on the drawing, in mm: placed views share one
    /// coordinate space, so third-angle alignment holds at any zoom.
    private var origins: [String: CGPoint] = [:]
    private var drawingBounds = CGRect.zero  // mm, labels' room included
    private var labelOffset: CGFloat = 0
    private var showHidden = false
    private var zoom: CGFloat = 1, pan = CGPoint.zero

    // Liveliness: lines drawn in on load, projection guides under the
    // pointer, and an animated camera for focusing a view.
    private var revealStart: CFTimeInterval = 0
    private var pointer: NSPoint?
    private var focused: String?
    private var camera: (from: (CGFloat, CGPoint), to: (CGFloat, CGPoint), start: CFTimeInterval)?
    private var link: CADisplayLink?
    private var downAt: NSPoint?

    nonisolated func takesMouse(at point: NSPoint) -> Bool { true }

    override var isFlipped: Bool { false }

    func show(_ projection: Projection, hidden: Bool) {
        views = projection.views
        showHidden = hidden
        layOut()
        revealStart = CACurrentMediaTime()
        animate()
    }

    func setHidden(_ on: Bool) {
        showHidden = on
        needsDisplay = true
    }

    // MARK: - Layout (mm)

    /// Third angle: top above front, right to the right of front, the
    /// isometric in the remaining corner. Top shares front's x, right shares
    /// front's y; gaps are a fraction of the part's size.
    private func layOut() {
        let front = extent("front"), top = extent("top"), right = extent("right"), iso = extent("iso")
        let gapMM = max(front.width, front.height, right.width, top.height) * 0.28
        let label = gapMM * 0.3  // room under each view for its label
        let leftWidth = max(front.width, top.width), rightWidth = max(right.width, iso.width)
        let lowerHeight = max(front.height, right.height), upperHeight = max(top.height, iso.height)

        // Front's lower-left corner at (0, label).
        origins["front"] = CGPoint(x: -front.minX, y: label - front.minY)
        origins["right"] = CGPoint(x: leftWidth + gapMM - right.minX, y: label - front.minY)
        let upperBase = label + lowerHeight + gapMM + label
        origins["top"] = CGPoint(x: -front.minX, y: upperBase - top.minY)
        origins["iso"] = CGPoint(x: leftWidth + gapMM + (rightWidth - iso.width) / 2 - iso.minX,
                                 y: upperBase + (upperHeight - iso.height) / 2 - iso.minY)
        drawingBounds = CGRect(x: min(0, top.minX - front.minX), y: 0,
                               width: leftWidth + gapMM + rightWidth, height: upperBase + upperHeight)
        labelOffset = label * 0.75
    }

    private func extent(_ name: String) -> CGRect { views[name]?.extent ?? .zero }

    /// A view's lines on the drawing, in mm.
    private func placed(_ name: String) -> CGRect {
        let origin = origins[name] ?? .zero
        return extent(name).offsetBy(dx: origin.x, dy: origin.y)
    }

    private var fit: CGFloat {
        let area = bounds.insetBy(dx: padding, dy: padding)
        guard drawingBounds.width > 0, drawingBounds.height > 0, area.width > 0, area.height > 0 else { return 1 }
        return min(area.width / drawingBounds.width, area.height / drawingBounds.height)
    }

    /// mm on the drawing to points in the view: fitted, then zoomed and panned.
    private var transform: AffineTransform {
        var t = AffineTransform()
        t.translate(x: bounds.midX + pan.x, y: bounds.midY + pan.y)
        t.scale(fit * zoom)
        t.translate(x: -drawingBounds.midX, y: -drawingBounds.midY)
        return t
    }

    /// The view under `point` (in points), if any.
    private func view(at point: NSPoint) -> String? {
        guard var inverse = Optional(transform) else { return nil }
        inverse.invert()
        let mm = inverse.transform(point)
        let slack = max(drawingBounds.width, drawingBounds.height) * 0.03
        return Self.order.first { placed($0).insetBy(dx: -slack, dy: -slack).contains(mm) }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard !views.isEmpty else { return }
        let t = transform
        let reveal = ease(min(1, (CACurrentMediaTime() - revealStart) / 1.6))
        let hovered = pointer.flatMap { view(at: $0) }
        for name in Self.order {
            guard let view = views[name], let origin = origins[name] else { continue }
            let dim = hovered != nil && hovered != name
            if showHidden {
                let hidden = path(view.hidden, upTo: reveal, origin: origin, transform: t)
                hidden.lineWidth = 0.7
                hidden.setLineDash([4, 3], count: 2, phase: 0)
                NSColor(white: 1, alpha: dim ? 0.2 : 0.45).setStroke()
                hidden.stroke()
            }
            let visible = path(view.visible, upTo: reveal, origin: origin, transform: t)
            visible.lineWidth = hovered == name ? 1.5 : 1.2
            visible.lineJoinStyle = .round
            visible.lineCapStyle = .round
            NSColor(white: 1, alpha: dim ? 0.5 : 0.95).setStroke()
            visible.stroke()
            drawLabel(name, origin: origin, transform: t, alpha: reveal * (dim ? 0.35 : hovered == name ? 0.9 : 0.6))
        }
        if reveal >= 1, let pointer, let hovered { drawGuides(from: pointer, in: hovered, transform: t) }
    }

    /// The first `fraction` of the lines, the last one cut part way, so the
    /// drawing traces itself in.
    private func path(_ lines: [[Double]], upTo fraction: Double, origin: CGPoint,
                      transform t: AffineTransform) -> NSBezierPath {
        let path = NSBezierPath()
        let total = Double(lines.count) * fraction
        for (index, line) in lines.enumerated() where line.count >= 4 && Double(index) < total {
            let points = line.count / 2
            let shown = Double(index) + 1 <= total ? points : max(2, Int(Double(points) * (total - Double(index))))
            path.move(to: t.transform(NSPoint(x: line[0] + origin.x, y: line[1] + origin.y)))
            for i in 1..<shown {
                path.line(to: t.transform(NSPoint(x: line[2 * i] + origin.x, y: line[2 * i + 1] + origin.y)))
            }
        }
        return path
    }

    /// The view's name, centred under it, as on the sheet.
    private func drawLabel(_ name: String, origin: CGPoint, transform t: AffineTransform, alpha: CGFloat) {
        let extent = extent(name)
        let anchor = t.transform(NSPoint(x: extent.midX + origin.x, y: extent.minY + origin.y - labelOffset))
        let text = NSAttributedString(string: Self.labels[name] ?? name.uppercased(), attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor(white: 1, alpha: alpha),
            .kern: 1.2,
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: anchor.x - size.width / 2, y: anchor.y - size.height / 2))
    }

    /// Projection lines from the pointer to the same point in the other
    /// views, as a draughtsman would construct them: X runs up and down the
    /// left column, Z across the lower row, and Y turns from the top view to
    /// the right view at a 45° mitre.
    private func drawGuides(from point: NSPoint, in name: String, transform t: AffineTransform) {
        guard name != "iso", let front = origins["front"], let top = origins["top"], let right = origins["right"]
        else { return }
        var inverse = t
        inverse.invert()
        let mm = inverse.transform(point)
        var x: CGFloat?, y: CGFloat?, z: CGFloat?  // model mm
        switch name {
        case "front": (x, z) = (mm.x - front.x, mm.y - front.y)
        case "top": (x, y) = (mm.x - top.x, mm.y - top.y)
        default: (y, z) = (mm.x - right.x, mm.y - right.y)
        }
        let topBox = placed("top"), frontBox = placed("front"), rightBox = placed("right")
        let guides = NSBezierPath()
        let line = { (a: CGPoint, b: CGPoint) in
            guides.move(to: t.transform(a))
            guides.line(to: t.transform(b))
        }
        if let x {
            line(CGPoint(x: x + front.x, y: frontBox.minY), CGPoint(x: x + front.x, y: topBox.maxY))
        }
        if let z {
            line(CGPoint(x: frontBox.minX, y: z + front.y), CGPoint(x: rightBox.maxX, y: z + front.y))
        }
        if let y {
            let mitre = CGPoint(x: y + right.x, y: y + top.y)
            line(CGPoint(x: topBox.minX, y: mitre.y), mitre)
            line(mitre, CGPoint(x: mitre.x, y: rightBox.minY))
        }
        guides.lineWidth = 0.8
        guides.setLineDash([2, 3], count: 2, phase: 0)
        Self.guideColour.setStroke()
        guides.stroke()

        let dot = NSBezierPath(ovalIn: NSRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6))
        Self.guideColour.setFill()
        dot.fill()
    }

    // MARK: - Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways,
                                                               .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        pointer = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        let factor = exp(-event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.01 : 0.1))
        zoom(by: factor, at: convert(event.locationInWindow, from: nil))
    }

    override func magnify(with event: NSEvent) {
        zoom(by: 1 + event.magnification, at: convert(event.locationInWindow, from: nil))
    }

    override func mouseDown(with event: NSEvent) {
        downAt = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        camera = nil
        pan.x += event.deltaX
        pan.y -= event.deltaY
        pointer = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    /// A click on a view flies to it; a click on it again, or off the views,
    /// flies back to the whole drawing.
    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        defer { downAt = nil }
        guard let downAt, hypot(point.x - downAt.x, point.y - downAt.y) < 4 else { return }
        let target = view(at: point)
        focus(target == focused ? nil : target)
    }

    /// Flies to `name`'s view, filling most of the window, or to the whole
    /// drawing for `nil`.
    func focus(_ name: String?) {
        focused = name
        var goal: (CGFloat, CGPoint) = (1, .zero)
        if let name {
            let box = placed(name)
            let scale = min(bounds.width * 0.8 / box.width, bounds.height * 0.8 / box.height)
            goal = (scale / fit, CGPoint(x: -scale * (box.midX - drawingBounds.midX),
                                         y: -scale * (box.midY - drawingBounds.midY)))
        }
        camera = ((zoom, pan), goal, CACurrentMediaTime())
        animate()
    }

    /// Zooms keeping the drawing point under `point` in place.
    private func zoom(by factor: CGFloat, at point: NSPoint) {
        camera = nil
        let next = min(max(zoom * factor, 0.5), 40)
        let applied = next / zoom
        let centre = NSPoint(x: bounds.midX + pan.x, y: bounds.midY + pan.y)
        pan.x += (centre.x - point.x) * (applied - 1)
        pan.y += (centre.y - point.y) * (applied - 1)
        zoom = next
        needsDisplay = true
    }

    // MARK: - Animation

    private func animate() {
        if link == nil {
            let link = displayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        needsDisplay = true
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        if let camera {
            let progress = min(1, (now - camera.start) / 0.55)
            let k = ease(progress)
            zoom = camera.from.0 * pow(camera.to.0 / camera.from.0, k)
            pan = CGPoint(x: camera.from.1.x + (camera.to.1.x - camera.from.1.x) * k,
                          y: camera.from.1.y + (camera.to.1.y - camera.from.1.y) * k)
            if progress >= 1 { self.camera = nil }
        }
        needsDisplay = true
        if camera == nil, now - revealStart > 1.6 {
            link?.invalidate()
            link = nil
        }
    }

    private func ease(_ t: Double) -> Double { t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2 }
}
