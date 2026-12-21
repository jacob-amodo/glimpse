// model-glimpse: a 3D part from an STL or STEP file (see ModelView).
// Content (validated by Glimpse.Kinds.Model):
//   {"path": "/abs/part.step", "name": "part", "format": "stl" | "step",
//    "spin": false, "mesher": {"uv": "/path/uv", "script": "/path/step_mesh.py"}}
// ("mesher" for STEP only). STEP is meshed by the script behind a loading
// overlay; a failure turns the overlay into a steady message.
// Commands: {"cmd": "view", "view": "iso" | "front" | ...},
//           {"cmd": "spin", "on": true | false}.

import AppKit

struct ModelContent: Decodable {
    let path: String
    let name: String
    let format: String
    let spin: Bool
    let mesher: GlimpseOCCT?
}

/// Exact solid properties printed by the STEP script.
struct SolidStats: Decodable {
    let solids: Int
    let volume: Double
    let area: Double
}

/// Meshes a STEP file into a temporary STL; returns it and the solid's stats.
func meshSTEP(_ path: String, with mesher: GlimpseOCCT) throws -> (URL, SolidStats?) {
    let out = FileManager.default.temporaryDirectory
        .appendingPathComponent("glimpse-model-\(ProcessInfo.processInfo.processIdentifier).stl")
    let output = try mesher.run([path, out.path])
    let line = output.split(separator: UInt8(ascii: "\n")).last.map { Data($0) } ?? Data()
    return (out, try? JSONDecoder().decode(SolidStats.self, from: line))
}

GlimpseHost.run(ModelContent.self) { content in
    let view = ModelView(title: content.name)
    let overlay = GlimpseLoadingOverlay(text: content.format == "step" ? "Meshing" : "Loading")
    let stack = NSView()
    stack.addSubview(view)
    stack.addSubview(overlay)
    view.autoresizingMask = [.width, .height]
    overlay.autoresizingMask = [.width, .height]

    DispatchQueue.global(qos: .userInitiated).async {
        do {
            var url = URL(fileURLWithPath: content.path)
            var solid: SolidStats?
            if content.format == "step", let mesher = content.mesher {
                (url, solid) = try meshSTEP(content.path, with: mesher)
            }
            let mesh = try Mesh.read(url)
            if content.format == "step" { try? FileManager.default.removeItem(at: url) }
            DispatchQueue.main.async {
                view.show(mesh, solid: solid.map { ($0.solids, $0.volume, $0.area) })
                view.spin(content.spin)
                overlay.dismiss()
            }
        } catch {
            DispatchQueue.main.async { overlay.showMessage(error.localizedDescription) }
        }
    }

    let onCommand: ([String: Any]) -> Void = { command in
        switch command["cmd"] as? String {
        case "view": view.look(command["view"] as? String ?? "iso")
        case "spin": view.spin(command["on"] as? Bool ?? true)
        default: break
        }
    }
    let size = NSSize(width: 720, height: 540)
    stack.frame = NSRect(origin: .zero, size: size)
    view.frame = stack.bounds
    overlay.frame = stack.bounds
    return GlimpseContent(
        view: GlimpsePanel.frosted(stack), naturalSize: size, transparent: true, onCommand: onCommand
    )
}
