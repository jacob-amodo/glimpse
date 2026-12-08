// VideoStage: the root view of a video window. A black background, the
// player's view filling it, the loading overlay on top until the first
// frame, and the audio rule: sound always, only while the pointer is over
// the window, or never.

import AppKit

/// When the sound plays, and how loud (0 to 1).
struct VideoAudio {
    enum Mode: String { case always, hover, off }

    let mode: Mode
    let volume: Float
}

final class VideoStage: NSView {
    let overlay = GlimpseLoadingOverlay()
    private let audio: VideoAudio
    private let setVolume: (Float) -> Void

    /// `setVolume` is called on the main thread whenever the volume should change.
    init(content: NSView, audio: VideoAudio, setVolume: @escaping (Float) -> Void) {
        self.audio = audio
        self.setVolume = setVolume
        super.init(frame: NSRect(origin: .zero, size: defaultVideoSize))
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor

        for view in [content, overlay] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        setVolume(audio.mode == .always ? audio.volume : 0)

        if audio.mode == .hover {
            addTrackingArea(NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self
            ))
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func mouseEntered(with event: NSEvent) { setVolume(audio.volume) }
    override func mouseExited(with event: NSEvent) { setVolume(0) }

    /// The first frame is on screen: remove the overlay. Safe from any thread.
    nonisolated func showVideo() {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.overlay.dismiss() }
        }
    }

    /// Playback failed or ended: a steady message. Safe from any thread.
    nonisolated func showMessage(_ message: String) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if self.overlay.superview == nil { self.addSubview(self.overlay) }
                self.overlay.frame = self.bounds
                self.overlay.showMessage(message)
            }
        }
    }
}
