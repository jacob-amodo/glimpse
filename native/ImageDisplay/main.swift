// image-display: shows one image file, scaled to the window, aspect kept.
// Content: {"path": "/absolute/path.png"} (validated by ClaudeDisplay.Displays.Image).

import AppKit

struct ImageContent: Decodable {
    let path: String
}

DisplayHost.run(ImageContent.self) { content in
    guard let image = NSImage(contentsOfFile: content.path), image.isValid else {
        throw DisplayError("cannot read image: \(content.path)")
    }
    let view = NSImageView(image: image)
    view.imageScaling = .scaleProportionallyUpOrDown
    view.isEditable = false
    view.animates = true
    return DisplayContent(view: view, naturalSize: image.size)
}
