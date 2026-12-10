// MapStage: the map glimpse's view. A muted dark MapKit map, tilted so
// buildings stand as simple blocks, with rounded corners, a caption in the
// house title font (the place, and what it is showing), and Claude's pins,
// routes and highlighted buildings in the house blue.
//
// Commands (Glimpse.Kinds.Map): {"cmd": "fly", "target", "label", "pitch"?,
// "heading"?, "distance"?}, {"cmd": "view", ...}, {"cmd": "orbit", "speed"},
// {"cmd": "pin", "target", "label"}, {"cmd": "route", "stops", "by": walk |
// cycle | drive} or
// {"cmd": "route", "points"}, {"cmd": "highlight", "target", "label"},
// {"cmd": "clear"}. Dragging pans the map, shift-dragging turns and tilts
// it; a right-drag moves the window. A highlighted building is drawn as a
// translucent blue block over it (MapBuildingsView).
// Places are looked up with MapKit search; one that is not
// found shows "NOT FOUND" in the caption.

import AppKit
import MapKit

final class MapStage: NSView, MKMapViewDelegate, GlimpseMouseTarget {
    static let blue = NSColor(calibratedRed: 0.55, green: 0.78, blue: 1.0, alpha: 1)

    private let map = MKMapView()
    private let caption = MapCaption()
    private let overlay = GlimpseLoadingOverlay()
    private let buildingsView = MapBuildingsView()
    private var shiftDragMonitor: Any?
    private var pitch: Double
    private var heading: Double
    private var distance: Double
    private var orbitSpeed: Double = 0
    private var orbitTimer: Timer?
    /// Route lines drawn under the blue line, darker and wider.
    private var halos: Set<ObjectIdentifier> = []

    init(content: MapContent) {
        pitch = content.pitch
        heading = content.heading
        distance = content.distance
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = GlimpsePanel.cornerRadius
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor

        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        configuration.showsTraffic = false
        map.preferredConfiguration = configuration
        map.appearance = NSAppearance(named: .darkAqua)
        map.showsCompass = false
        map.showsZoomControls = false
        map.showsScale = false
        map.showsPitchControl = false
        map.delegate = self

        buildingsView.map = map
        shiftDragMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            let shift = event.modifierFlags.contains(.shift)
            let window = event.window.map(ObjectIdentifier.init)
            let turned = MainActor.assumeIsolated { () -> Bool in
                guard let self, shift, window != nil, window == self.window.map(ObjectIdentifier.init) else { return false }
                self.turn()
                return true
            }
            return turned ? nil : event
        }

        for view in [map, buildingsView, caption, overlay] as [NSView] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }

        caption.title = content.label
        resolve(content.target) { [weak self] coordinate, name in
            guard let self else { return }
            guard let coordinate else {
                overlay.showMessage("Not found")
                caption.subtitle = "Not found"
                return
            }
            caption.title = content.label
            caption.subtitle = Self.describe(coordinate, name: name, label: content.label)
            map.camera = camera(at: coordinate)
            overlay.dismiss()
            if content.orbit { setOrbit(speed: 6) }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Left-drags pan the map; a right-drag moves the window (GlimpseHost).
    func takesMouse(at point: NSPoint) -> Bool { true }

    // MARK: - Commands

    func handle(_ command: [String: Any]) {
        let number = { (key: String) in (command[key] as? NSNumber)?.doubleValue }
        switch command["cmd"] as? String {
        case "fly":
            guard let target = MapTarget(json: command["target"]) else { return }
            let label = command["label"] as? String ?? ""
            pitch = number("pitch") ?? pitch
            heading = number("heading") ?? heading
            distance = number("distance") ?? distance
            resolve(target) { [weak self] coordinate, name in
                guard let self else { return }
                guard let coordinate else { return notFound(label) }
                caption.title = label
                caption.subtitle = Self.describe(coordinate, name: name, label: label)
                move(to: camera(at: coordinate))
            }
        case "view":
            pitch = number("pitch") ?? pitch
            heading = number("heading") ?? heading
            distance = number("distance") ?? distance
            move(to: camera(at: map.camera.centerCoordinate))
        case "orbit":
            setOrbit(speed: number("speed") ?? 0)
        case "pin":
            guard let target = MapTarget(json: command["target"]) else { return }
            let label = command["label"] as? String ?? ""
            resolve(target) { [weak self] coordinate, _ in
                guard let self else { return }
                guard let coordinate else { return notFound(label) }
                addPin(at: coordinate, label: label)
            }
        case "route":
            if let points = command["points"] as? [[NSNumber]] {
                let coordinates = points.compactMap { pair in
                    pair.count == 2 ? CLLocationCoordinate2D(latitude: pair[0].doubleValue,
                                                             longitude: pair[1].doubleValue) : nil
                }
                showRoute([MKPolyline(coordinates: coordinates, count: coordinates.count)], summary: "Path")
            } else if let stops = command["stops"] as? [Any] {
                route(through: stops.compactMap(MapTarget.init(json:)), by: command["by"] as? String ?? "walk")
            }
        case "highlight":
            guard let target = MapTarget(json: command["target"]) else { return }
            let label = command["label"] as? String ?? ""
            resolve(target) { [weak self] coordinate, _ in
                guard let self else { return }
                guard let coordinate else { return notFound(label) }
                highlight(at: coordinate, label: label)
            }
        case "clear":
            map.removeAnnotations(map.annotations)
            map.removeOverlays(map.overlays)
            halos = []
            buildingsView.buildings = []
        default:
            break
        }
    }

    func menuItems() -> [NSMenuItem] {
        let orbit = NSMenuItem(title: orbitSpeed == 0 ? "Orbit" : "Stop Orbiting",
                               action: #selector(toggleOrbit), keyEquivalent: "")
        orbit.target = self
        return [orbit]
    }

    @objc private func toggleOrbit() { setOrbit(speed: orbitSpeed == 0 ? 6 : 0) }

    // MARK: - Camera

    private func camera(at coordinate: CLLocationCoordinate2D) -> MKMapCamera {
        MKMapCamera(lookingAtCenter: coordinate, fromDistance: distance, pitch: pitch, heading: heading)
    }

    private func move(to camera: MKMapCamera) {
        let orbiting = orbitSpeed
        setOrbit(speed: 0)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 1.6
            context.allowsImplicitAnimation = true
            map.setCamera(camera, animated: true)
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.setOrbit(speed: orbiting) }
        })
    }

    /// Shift-drag: sideways turns the map, up and down tilts it.
    private func turn() {
        var last = NSEvent.mouseLocation
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), next.type == .leftMouseDragged {
            let now = NSEvent.mouseLocation
            let camera = map.camera.copy() as! MKMapCamera
            camera.heading = (camera.heading - (now.x - last.x) * 0.4 + 360).truncatingRemainder(dividingBy: 360)
            camera.pitch = min(max(camera.pitch + (now.y - last.y) * 0.3, 0), 80)
            map.camera = camera
            (heading, pitch, last) = (camera.heading, camera.pitch, now)
        }
    }

    /// Circles the centre at `speed` degrees a second; 0 stops.
    private func setOrbit(speed: Double) {
        orbitSpeed = speed
        orbitTimer?.invalidate()
        orbitTimer = nil
        guard speed != 0 else { return }
        let step = 1.0 / 30
        orbitTimer = Timer.scheduledTimer(withTimeInterval: step, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let camera = self.map.camera.copy() as! MKMapCamera
                camera.heading = (camera.heading + self.orbitSpeed * step).truncatingRemainder(dividingBy: 360)
                self.heading = camera.heading
                self.map.camera = camera
            }
        }
    }

    /// Frames `rect` at the current pitch and heading.
    private func frame(_ rect: MKMapRect) {
        let centre = MKMapPoint(x: rect.midX, y: rect.midY).coordinate
        let metres = MKMetersPerMapPointAtLatitude(centre.latitude) * max(rect.width, rect.height * 1.6)
        distance = min(max(metres * 1.6, 300), 40_000_000)
        move(to: camera(at: centre))
    }

    // MARK: - Places

    /// The coordinate of `target` and the name found for it; nil if not
    /// found. Names are searched with MapKit; if its best match is not the
    /// name asked for (MapKit knows few buildings by name), OpenStreetMap's
    /// search is tried, falling back to MapKit's match.
    private func resolve(_ target: MapTarget, done: @escaping @MainActor (CLLocationCoordinate2D?, String?) -> Void) {
        if let lat = target.lat, let lon = target.lon {
            return done(CLLocationCoordinate2D(latitude: lat, longitude: lon), nil)
        }
        let query = target.place ?? ""
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        MKLocalSearch(request: request).start { response, _ in
            MainActor.assumeIsolated {
                let item = response?.mapItems.first
                let name = item?.name?.lowercased() ?? ""
                if let item, !name.isEmpty, query.lowercased().contains(name) || name.contains(query.lowercased()) {
                    return done(item.location.coordinate, item.name)
                }
                OpenStreetMapSearch.find(query) { found in
                    if let found { done(found.coordinate, found.name) } else { done(item?.location.coordinate, item?.name) }
                }
            }
        }
    }

    private func notFound(_ label: String) {
        caption.subtitle = "Not found: \(label)"
    }

    private static func describe(_ coordinate: CLLocationCoordinate2D, name: String?, label: String) -> String {
        let place = String(format: "%.4f° %@, %.4f° %@",
                           abs(coordinate.latitude), coordinate.latitude < 0 ? "S" : "N",
                           abs(coordinate.longitude), coordinate.longitude < 0 ? "W" : "E")
        if let name, name.lowercased() != label.lowercased() { return "\(name) · \(place)" }
        return place
    }

    private func addPin(at coordinate: CLLocationCoordinate2D, label: String) {
        let pin = MKPointAnnotation()
        pin.coordinate = coordinate
        pin.title = label
        map.addAnnotation(pin)
    }

    // MARK: - Routes

    /// Directions through `stops`, leg by leg.
    private func route(through targets: [MapTarget], by mode: String) {
        var coordinates: [CLLocationCoordinate2D?] = Array(repeating: nil, count: targets.count)
        let group = DispatchGroup()
        for (index, target) in targets.enumerated() {
            group.enter()
            resolve(target) { coordinate, _ in
                coordinates[index] = coordinate
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            let found = coordinates.compactMap { $0 }
            guard found.count == targets.count else { return notFound("a stop") }
            legs(found, by: mode)
        }
    }

    private func legs(_ stops: [CLLocationCoordinate2D], by mode: String) {
        var routes: [MKRoute?] = Array(repeating: nil, count: stops.count - 1)
        let group = DispatchGroup()
        for index in 0..<(stops.count - 1) {
            let request = MKDirections.Request()
            request.source = Self.item(at: stops[index])
            request.destination = Self.item(at: stops[index + 1])
            request.transportType = mode == "drive" ? .automobile : mode == "cycle" ? .cycling : .walking
            group.enter()
            MKDirections(request: request).calculate { response, _ in
                routes[index] = response?.routes.first
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            let found = routes.compactMap { $0 }
            guard found.count == routes.count else { return notFound("a route") }
            for (index, stop) in [stops.first!, stops.last!].enumerated() {
                addPin(at: stop, label: index == 0 ? "Start" : "End")
            }
            let metres = found.reduce(0) { $0 + $1.distance }
            let minutes = Int((found.reduce(0) { $0 + $1.expectedTravelTime } / 60).rounded())
            let summary = String(format: "%.1f km %@ · %d min", metres / 1000, mode, minutes)
            showRoute(found.map(\.polyline), summary: summary)
        }
    }

    private static func item(at coordinate: CLLocationCoordinate2D) -> MKMapItem {
        MKMapItem(location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude), address: nil)
    }

    private func showRoute(_ lines: [MKPolyline], summary: String) {
        var rect = MKMapRect.null
        for line in lines {
            let halo = MKPolyline(points: line.points(), count: line.pointCount)
            halos.insert(ObjectIdentifier(halo))
            map.addOverlay(halo, level: .aboveRoads)
            map.addOverlay(line, level: .aboveRoads)
            rect = rect.union(line.boundingMapRect)
        }
        caption.subtitle = summary
        if !rect.isNull { frame(rect) }
    }

    // MARK: - Buildings

    /// Outlines the building at `coordinate` (its footprint from
    /// OpenStreetMap), or pins the place if there is none.
    private func highlight(at coordinate: CLLocationCoordinate2D, label: String) {
        BuildingFootprint.find(at: coordinate) { [weak self] building in
            guard let self else { return }
            caption.title = label
            if let building {
                buildingsView.buildings.append(building)
                caption.subtitle = "Building highlighted"
            } else {
                addPin(at: coordinate, label: label)
                caption.subtitle = "No building found"
            }
            move(to: camera(at: coordinate))
        }
    }

    // MARK: - MKMapViewDelegate

    nonisolated func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
        MainActor.assumeIsolated { buildingsView.needsDisplay = true }
    }

    nonisolated func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        MainActor.assumeIsolated {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.lineCap = .round
            renderer.lineJoin = .round
            if halos.contains(ObjectIdentifier(line)) {
                renderer.strokeColor = NSColor(white: 0, alpha: 0.55)
                renderer.lineWidth = 9
            } else {
                renderer.strokeColor = Self.blue
                renderer.lineWidth = 5
            }
            return renderer
        }
    }

    nonisolated func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        MainActor.assumeIsolated {
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: MapPinView.identifier) as? MapPinView
                ?? MapPinView(annotation: annotation, reuseIdentifier: MapPinView.identifier)
            view.annotation = annotation
            view.label = annotation.title ?? nil
            return view
        }
    }
}
