// The map glimpse's parts: its caption, its pins, and building outlines
// from OpenStreetMap.

import AppKit
import MapKit

/// The place, large, in the house title font, and what the map shows under
/// it, over a dark fade at the bottom of the map. Lets the mouse through.
final class MapCaption: NSView {
    var title = "" { didSet { needsDisplay = true } }
    var subtitle = "" { didSet { needsDisplay = true } }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let fade = NSGradient(starting: NSColor(white: 0, alpha: 0.75), ending: NSColor(white: 0, alpha: 0))
        fade?.draw(in: NSRect(x: 0, y: 0, width: bounds.width, height: 130), angle: 90)

        let padding: CGFloat = 22
        let titleFont = GlimpseFonts.title(size: 24)
        let subtitleFont = GlimpseFonts.title(size: 12)
        var y = padding
        if !subtitle.isEmpty {
            (GlimpseFonts.titleText(subtitle) as NSString).draw(
                at: NSPoint(x: padding, y: y),
                withAttributes: [.font: subtitleFont, .foregroundColor: NSColor(white: 0.72, alpha: 1)])
            y += GlimpseStepTextView.height(of: subtitleFont) + 6
        }
        (GlimpseFonts.titleText(title) as NSString).draw(
            at: NSPoint(x: padding, y: y), withAttributes: [.font: titleFont, .foregroundColor: NSColor.white])
    }
}

/// A pin: a white dot ringed in blue, its label beside it in the title font.
final class MapPinView: MKAnnotationView {
    static let identifier = "pin"
    private static let font = GlimpseFonts.title(size: 13)
    private static let dot: CGFloat = 14

    var label: String? { didSet { resize() } }

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        canShowCallout = false
        resize()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    private var labelText: NSString { GlimpseFonts.titleText(label ?? "") as NSString }

    private func resize() {
        let width = labelText.size(withAttributes: [.font: Self.font]).width
        frame.size = NSSize(width: Self.dot + (width > 0 ? 8 + width : 0), height: max(Self.dot, 18))
        // The dot's centre sits on the coordinate.
        centerOffset = CGPoint(x: (frame.width - Self.dot) / 2, y: 0)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let dotRect = NSRect(x: 0, y: (bounds.height - Self.dot) / 2, width: Self.dot, height: Self.dot)
        MapStage.blue.setFill()
        NSBezierPath(ovalIn: dotRect).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: dotRect.insetBy(dx: 3, dy: 3)).fill()

        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.9)
        shadow.shadowBlurRadius = 3
        labelText.draw(
            at: NSPoint(x: Self.dot + 8, y: (bounds.height - GlimpseStepTextView.height(of: Self.font)) / 2),
            withAttributes: [.font: Self.font, .foregroundColor: NSColor.white, .shadow: shadow])
    }
}

/// A building: its outline on the ground and its height in metres.
struct MapBuilding {
    let outline: [CLLocationCoordinate2D]
    let height: Double
}

/// The building at a point, from OpenStreetMap's reverse search (Nominatim):
/// its outline, and its height from its tags (`height`, else 3.2 m a
/// `building:levels`, else 12 m).
enum BuildingFootprint {
    /// nil if there is no building there (or no answer). `done` runs on the
    /// main thread.
    static func find(at coordinate: CLLocationCoordinate2D, done: @escaping @MainActor (MapBuilding?) -> Void) {
        var components = URLComponents(string: "https://nominatim.openstreetmap.org/reverse")!
        components.queryItems = [
            URLQueryItem(name: "lat", value: "\(coordinate.latitude)"),
            URLQueryItem(name: "lon", value: "\(coordinate.longitude)"),
            URLQueryItem(name: "zoom", value: "18"), URLQueryItem(name: "format", value: "jsonv2"),
            URLQueryItem(name: "polygon_geojson", value: "1"), URLQueryItem(name: "extratags", value: "1"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("glimpse-map", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10
        URLSession.shared.dataTask(with: request) { data, _, _ in
            let building = data.flatMap(Self.building(from:))
            DispatchQueue.main.async { done(building) }
        }.resume()
    }

    private static func building(from data: Data) -> MapBuilding? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["category"] as? String == "building",
              let geometry = json["geojson"] as? [String: Any]
        else { return nil }
        let rings: [[[Double]]]?
        switch geometry["type"] as? String {
        case "Polygon": rings = geometry["coordinates"] as? [[[Double]]]
        case "MultiPolygon": rings = (geometry["coordinates"] as? [[[[Double]]]])?.first
        default: rings = nil
        }
        let points = rings?.first?.compactMap { pair in
            pair.count >= 2 ? CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0]) : nil
        } ?? []
        guard points.count >= 3 else { return nil }
        let tags = json["extratags"] as? [String: String] ?? [:]
        let number = { (key: String) in tags[key].flatMap { Double($0.split(separator: " ").first ?? "") } }
        let height = number("height") ?? number("building:levels").map { $0 * 3.2 } ?? 12
        return MapBuilding(outline: points, height: height)
    }
}

/// Highlighted buildings, drawn over the map as translucent blue blocks:
/// walls rise from the outline by the building's height, as seen from the
/// map's camera. Redraw it whenever the camera moves. Lets the mouse through.
final class MapBuildingsView: NSView {
    var buildings: [MapBuilding] = [] { didSet { needsDisplay = true } }
    weak var map: MKMapView?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let map else { return }
        let camera = map.camera
        for building in buildings {
            let ground = building.outline.map { map.convert($0, toPointTo: self) }
            // Points per metre across the view direction, near the building,
            // and how much of a height shows at this tilt.
            let centre = building.outline[0]
            let across = Self.coordinate(from: centre, metres: 10, bearing: camera.heading + 90)
            let (a, b) = (map.convert(centre, toPointTo: self), map.convert(across, toPointTo: self))
            let rise = hypot(b.x - a.x, b.y - a.y) / 10 * building.height * sin(camera.pitch * .pi / 180)
            let roof = ground.map { NSPoint(x: $0.x, y: $0.y + rise) }

            // Walls, farthest (highest on screen) first, then the roof.
            let walls = ground.indices.dropLast().map { i in [ground[i], ground[i + 1], roof[i + 1], roof[i]] }
                .sorted { max($0[0].y, $0[1].y) > max($1[0].y, $1[1].y) }
            for wall in walls { fill(wall, alpha: 0.3) }
            fill(roof, alpha: 0.5)
        }
    }

    private func fill(_ points: [NSPoint], alpha: CGFloat) {
        let path = NSBezierPath()
        path.move(to: points[0])
        points.dropFirst().forEach(path.line(to:))
        path.close()
        MapStage.blue.withAlphaComponent(alpha).setFill()
        path.fill()
        MapStage.blue.setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }

    /// The point `metres` from `start` towards `bearing` (degrees); flat-earth
    /// is fine at this scale.
    private static func coordinate(from start: CLLocationCoordinate2D, metres: Double, bearing: Double) -> CLLocationCoordinate2D {
        let radians = bearing * .pi / 180
        let north = metres * cos(radians) / 111_320
        let east = metres * sin(radians) / (111_320 * cos(start.latitude * .pi / 180))
        return CLLocationCoordinate2D(latitude: start.latitude + north, longitude: start.longitude + east)
    }
}

/// OpenStreetMap's place search (Nominatim), for buildings MapKit does not
/// know by name.
enum OpenStreetMapSearch {
    /// The first match for `query`, with its name (the part before the first
    /// comma); nil if none. `done` runs on the main thread.
    static func find(_ query: String, done: @escaping @MainActor ((coordinate: CLLocationCoordinate2D, name: String)?) -> Void) {
        var components = URLComponents(string: "https://nominatim.openstreetmap.org/search")!
        components.queryItems = [
            URLQueryItem(name: "q", value: query), URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "limit", value: "1"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("glimpse-map", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10
        URLSession.shared.dataTask(with: request) { data, _, _ in
            let first = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]])?.first
            let lat = (first?["lat"] as? String).flatMap(Double.init)
            let lon = (first?["lon"] as? String).flatMap(Double.init)
            let name = (first?["display_name"] as? String)?.components(separatedBy: ",").first ?? query
            DispatchQueue.main.async {
                guard let lat, let lon else { return done(nil) }
                done((CLLocationCoordinate2D(latitude: lat, longitude: lon), name))
            }
        }.resume()
    }
}
