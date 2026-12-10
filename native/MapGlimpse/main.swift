// map-glimpse: a place on a 3D map (MapKit), in the dark house look.
// Content: {"target": {"place": "..."} | {"lat": 51.5, "lon": -0.1},
//           "label": "...", "pitch": 60, "heading": 0, "distance": 1200,
//           "orbit": false} (validated by Glimpse.Kinds.Map).
// Commands: fly, view, orbit, pin, route, highlight, clear (see MapStage).

import AppKit

struct MapTarget: Decodable {
    let place: String?
    let lat: Double?
    let lon: Double?

    /// From a command's JSON.
    init?(json: Any?) {
        guard let object = json as? [String: Any] else { return nil }
        place = object["place"] as? String
        lat = (object["lat"] as? NSNumber)?.doubleValue
        lon = (object["lon"] as? NSNumber)?.doubleValue
    }
}

struct MapContent: Decodable {
    let target: MapTarget
    let label: String
    let pitch: Double
    let heading: Double
    let distance: Double
    let orbit: Bool
}

GlimpseHost.run(MapContent.self) { content in
    let stage = MapStage(content: content)
    return GlimpseContent(
        view: stage, naturalSize: NSSize(width: 960, height: 600),
        transparent: true, onCommand: stage.handle, menuItems: stage.menuItems
    )
}
