// RtspVideo: RTSP streams, which AVFoundation can't play. ffmpeg connects
// and re-encodes the video as a stream of JPEG frames on its stdout; each
// frame is decoded and shown as the layer's contents. No audio, so the
// audio settings don't apply.

import AppKit
import ImageIO

/// The running ffmpeg, terminated when the helper exits.
private var runningFFmpeg: Process?

final class RtspVideo {
    let stage: VideoStage
    private let frameView = NSView()
    private let process = Process()
    private let errors = Pipe()

    init(url: String, ffmpeg: String) throws {
        frameView.wantsLayer = true
        frameView.layer?.contentsGravity = .resizeAspect
        stage = VideoStage(content: frameView, audio: VideoAudio(mode: .off, volume: 0)) { _ in }

        let frames = Pipe()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.arguments = [
            "-hide_banner", "-loglevel", "error",
            "-rtsp_transport", "tcp",
            "-timeout", "10000000",  // socket timeout, microseconds
            "-i", url,
            "-an", "-f", "image2pipe", "-c:v", "mjpeg", "-q:v", "4", "-",
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = frames
        process.standardError = errors

        let stage = self.stage
        let errors = self.errors
        let reader = FrameReader(layer: frameView.layer, stage: stage)
        process.terminationHandler = { _ in
            let message = String(data: errors.fileHandleForReading.availableData, encoding: .utf8) ?? ""
            FileHandle.standardError.write(Data("video: ffmpeg exited: \(message)".utf8))
            stage.showMessage(reader.sawFrame ? "Stream ended" : "Cannot play")
        }

        do {
            try process.run()
        } catch {
            throw GlimpseError("cannot start ffmpeg at \(ffmpeg): \(error.localizedDescription)")
        }
        runningFFmpeg = process
        atexit { runningFFmpeg?.terminate() }

        let handle = frames.fileHandleForReading
        Thread.detachNewThread { reader.read(handle) }
    }
}

/// Splits ffmpeg's output into JPEG frames and shows the newest one.
private final class FrameReader: @unchecked Sendable {
    private weak var layer: CALayer?
    private let stage: VideoStage
    private let lock = NSLock()
    private var latest: CGImage?
    private var updateQueued = false
    private var seen = false

    init(layer: CALayer?, stage: VideoStage) {
        self.layer = layer
        self.stage = stage
    }

    var sawFrame: Bool {
        lock.lock()
        defer { lock.unlock() }
        return seen
    }

    /// Reads until end of stream. Runs on its own thread.
    func read(_ handle: FileHandle) {
        var buffer = Data()
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { return }
            buffer.append(chunk)
            while let jpeg = Self.nextFrame(&buffer) {
                if let image = Self.decode(jpeg) { show(image) }
            }
        }
    }

    /// Removes and returns the first complete JPEG (SOI ... EOI) in `buffer`.
    /// JPEG data never contains FF D9 except as the end marker, because the
    /// encoder stuffs a zero byte after every FF in the image data.
    private static func nextFrame(_ buffer: inout Data) -> Data? {
        guard let start = buffer.range(of: Data([0xFF, 0xD8])) else {
            buffer.removeAll(keepingCapacity: true)
            return nil
        }
        guard let end = buffer.range(of: Data([0xFF, 0xD9]), in: start.upperBound..<buffer.endIndex) else {
            if start.lowerBound > buffer.startIndex { buffer.removeSubrange(buffer.startIndex..<start.lowerBound) }
            return nil
        }
        let frame = buffer.subdata(in: start.lowerBound..<end.upperBound)
        buffer.removeSubrange(buffer.startIndex..<end.upperBound)
        return frame
    }

    private static func decode(_ jpeg: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Hands the frame to the main thread, dropping frames it hasn't drawn yet.
    private func show(_ image: CGImage) {
        lock.lock()
        latest = image
        let first = !seen
        seen = true
        let queue = !updateQueued
        updateQueued = true
        lock.unlock()

        if first { stage.showVideo() }
        guard queue else { return }
        DispatchQueue.main.async {
            self.lock.lock()
            let image = self.latest
            self.updateQueued = false
            self.lock.unlock()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.layer?.contents = image
            CATransaction.commit()
        }
    }
}
