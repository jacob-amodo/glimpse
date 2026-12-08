// image-glimpse: shows one image file, scaled to the window, aspect kept.
// Content: {"path": "/absolute/path.png"} (validated by ClaudeDisplay.Glimpses.Image).

import AppKit

struct ImageContent: Decodable {
    let path: String
}

GlimpseHost.run(ImageContent.self) { content in
    guard let image = NSImage(contentsOfFile: content.path), image.isValid else {
        throw GlimpseError("cannot read image: \(content.path)")
    }
    let view = NSImageView(image: image)
    view.imageScaling = .scaleProportionallyUpOrDown
    view.isEditable = false
    view.animates = true
    return GlimpseContent(view: view, naturalSize: image.size)
}
