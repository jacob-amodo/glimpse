// drawing-glimpse: a STEP part as the views of its manufacture drawing (see
// DrawingView). Content (validated by Glimpse.Kinds.Drawing):
//   {"path": "/abs/part.step", "hidden": false,
//    "projector": {"uv": "/path/uv", "script": "/path/step_views.py"}}
// The views are projected by the script behind a loading overlay; a failure
// turns the overlay into a steady message.
// Commands: {"cmd": "hidden", "on": true | false},
//           {"cmd": "focus", "view": "front" | "top" | "right" | "iso" | "all"}.

import AppKit

struct DrawingContent: Decodable {
    let path: String
    let hidden: Bool
    let projector: GlimpseOCCT
}

GlimpseHost.run(DrawingContent.self) { content in
    let view = DrawingView()
    let overlay = GlimpseLoadingOverlay(text: "Projecting")
    let stack = NSView()
    stack.addSubview(view)
    stack.addSubview(overlay)

    DispatchQueue.global(qos: .userInitiated).async {
        do {
            let output = try content.projector.run([content.path])
            let projection = try JSONDecoder().decode(Projection.self, from: output)
            DispatchQueue.main.async {
                view.show(projection, hidden: content.hidden)
                overlay.dismiss()
            }
        } catch {
            DispatchQueue.main.async { overlay.showMessage(error.localizedDescription) }
        }
    }

    let onCommand: ([String: Any]) -> Void = { command in
        switch command["cmd"] as? String {
        case "hidden": view.setHidden(command["on"] as? Bool ?? true)
        case "focus":
            let name = command["view"] as? String
            view.focus(name == "all" ? nil : name)
        default: break
        }
    }
    let size = NSSize(width: 860, height: 640)
    stack.frame = NSRect(origin: .zero, size: size)
    for subview in [view, overlay] {
        subview.frame = stack.bounds
        subview.autoresizingMask = [.width, .height]
    }
    return GlimpseContent(
        view: GlimpsePanel.frosted(stack), naturalSize: size, transparent: true, onCommand: onCommand
    )
}
