// DrawingView: the views of a manufacture drawing (front, top, right and
// isometric, from priv/scripts/step_views.py) laid out in third-angle
// position at one scale, each labelled, with no sheet border, title block or
// notes. Scroll or pinch zooms about the pointer, drag pans, double-click
// fits again.

import AppKit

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
    private let padding: CGFloat = 36, gap: CGFloat = 48, labelGap: CGFloat = 12

    private var views: [String: ProjectedView] = [:]
    /// Each view's origin on the drawing, in mm: placed views share one
    /// coordinate space, so third-angle alignment holds at any zoom.
    private var origins: [String: CGPoint] = [:]
    private var drawingBounds = CGRect.zero  // mm, labels' room included
    private var showHidden = false
    private var zoom: CGFloat = 1, pan = CGPoint.zero

    nonisolated func takesMouse(at point: NSPoint) -> Bool { true }

    override var isFlipped: Bool { false }

    func show(_ projection: Projection, hidden: Bool) {
        views = projection.views
        showHidden = hidden
        layOut()
        needsDisplay = true
    }

    func setHidden(_ on: Bool) {
        showHidden = on
        needsDisplay = true
    }

    /// Width over height of the drawing, for the window's natural size.
    var aspect: CGFloat { drawingBounds.height > 0 ? drawingBounds.width / drawingBounds.height : 4 / 3 }

    // MARK: - Layout (mm)

    /// Third angle: top above front, right to the right of front, the
    /// isometric in the remaining corner. Top shares front's x, right shares
    /// front's y; gaps are a fraction of the part's size.
    private func layOut() {
        let extent = { (name: String) in self.views[name]?.extent ?? .zero }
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

    private var labelOffset: CGFloat = 0

    /// mm on the drawing to points in the view: fitted, then zoomed and panned.
    private var transform: AffineTransform {
        let area = bounds.insetBy(dx: padding, dy: padding)
        guard drawingBounds.width > 0, drawingBounds.height > 0, area.width > 0, area.height > 0 else {
            return AffineTransform()
        }
        let fit = min(area.width / drawingBounds.width, area.height / drawingBounds.height)
        let scale = fit * zoom
        var t = AffineTransform()
        t.translate(x: bounds.midX + pan.x, y: bounds.midY + pan.y)
        t.scale(scale)
        t.translate(x: -drawingBounds.midX, y: -drawingBounds.midY)
        return t
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard !views.isEmpty else { return }
        let t = transform
        let ink = NSColor(white: 1, alpha: 0.92)
        for name in Self.order {
            guard let view = views[name], let origin = origins[name] else { continue }
            if showHidden {
                let hidden = path(view.hidden, origin: origin, transform: t)
                hidden.lineWidth = 0.7
                hidden.setLineDash([4, 3], count: 2, phase: 0)
                NSColor(white: 1, alpha: 0.45).setStroke()
                hidden.stroke()
            }
            let visible = path(view.visible, origin: origin, transform: t)
            visible.lineWidth = 1.2
            visible.lineJoinStyle = .round
            visible.lineCapStyle = .round
            ink.setStroke()
            visible.stroke()
            drawLabel(name, view: view, origin: origin, transform: t)
        }
    }

    private func path(_ lines: [[Double]], origin: CGPoint, transform t: AffineTransform) -> NSBezierPath {
        let path = NSBezierPath()
        for line in lines where line.count >= 4 {
            path.move(to: t.transform(NSPoint(x: line[0] + origin.x, y: line[1] + origin.y)))
            for i in stride(from: 2, to: line.count - 1, by: 2) {
                path.line(to: t.transform(NSPoint(x: line[i] + origin.x, y: line[i + 1] + origin.y)))
            }
        }
        return path
    }

    /// The view's name, centred under it, as on the sheet.
    private func drawLabel(_ name: String, view: ProjectedView, origin: CGPoint, transform t: AffineTransform) {
        let extent = view.extent
        let anchor = t.transform(NSPoint(x: extent.midX + origin.x, y: extent.minY + origin.y - labelOffset))
        let text = NSAttributedString(string: Self.labels[name] ?? name.uppercased(), attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor(white: 1, alpha: 0.6),
            .kern: 1.2,
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: anchor.x - size.width / 2, y: anchor.y - size.height / 2))
    }

    // MARK: - Zoom and pan

    override func scrollWheel(with event: NSEvent) {
        let factor = exp(-event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.01 : 0.1))
        zoom(by: factor, at: convert(event.locationInWindow, from: nil))
    }

    override func magnify(with event: NSEvent) {
        zoom(by: 1 + event.magnification, at: convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        pan.x += event.deltaX
        pan.y -= event.deltaY
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if event.clickCount == 2 {
            zoom = 1
            pan = .zero
            needsDisplay = true
        }
    }

    /// Zooms keeping the drawing point under `point` in place.
    private func zoom(by factor: CGFloat, at point: NSPoint) {
        let next = min(max(zoom * factor, 0.5), 40)
        let applied = next / zoom
        let centre = NSPoint(x: bounds.midX + pan.x, y: bounds.midY + pan.y)
        pan.x += (centre.x - point.x) * (applied - 1)
        pan.y += (centre.y - point.y) * (applied - 1)
        zoom = next
        needsDisplay = true
    }
}
