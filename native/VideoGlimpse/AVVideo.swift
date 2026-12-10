// AVVideo: local files, http(s) video or HLS, and YouTube, through AVPlayer.
// YouTube links are resolved with yt-dlp while the overlay blinks, to
// YouTube's HLS playlist, which AVPlayer streams in small segments. Without
// one, separate video and audio files are joined in a composition; that is
// slow to start, as AVFoundation reads each whole file first, at the speed
// YouTube allows for open-ended requests.

import AppKit
@preconcurrency import AVFoundation

/// A view whose backing layer is the player layer, so it resizes with the view.
private final class PlayerLayerView: NSView {
    let playerLayer = AVPlayerLayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func makeBackingLayer() -> CALayer { playerLayer }
}

/// A result written by a background task and read on the main thread.
private final class Pending<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<Value, Error>?

    var value: Result<Value, Error>? {
        lock.lock()
        defer { lock.unlock() }
        return result
    }

    func finish(_ value: Result<Value, Error>) {
        lock.lock()
        result = value
        lock.unlock()
    }
}

/// Used from the main thread, apart from the background tasks it starts,
/// which only hand results back to the main queue.
final class AVVideo: NSObject, @unchecked Sendable {
    let stage: VideoStage
    private(set) var naturalSize = defaultVideoSize
    private let player = AVPlayer()
    private let loop: Bool
    private var observations: [NSKeyValueObservation] = []
    private var endObserver: NSObjectProtocol?

    init(audio: VideoAudio, loop: Bool) {
        self.loop = loop
        let view = PlayerLayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        let player = self.player
        stage = VideoStage(content: view, audio: audio) { player.volume = $0 }
        super.init()

        let stage = self.stage
        observations.append(view.playerLayer.observe(\.isReadyForDisplay, options: [.new]) { layer, _ in
            if layer.isReadyForDisplay { stage.showVideo() }
        })
    }

    /// Plays a local file or http(s) URL, after loading the asset for up to
    /// 3 s, or 4 s for a file (`required`), which must load in time. An
    /// unplayable asset throws; a loaded one sets the natural size. Both stay
    /// under the daemon's 5 s ready timeout.
    func open(url: URL, required: Bool) throws {
        let asset = AVURLAsset(url: url)
        let check = Pending<NSSize?>()
        Task.detached {
            do {
                check.finish(.success(try await Self.displaySize(of: asset, url: url)))
            } catch {
                check.finish(.failure(error))
            }
        }

        let deadline = Date().addingTimeInterval(required ? 4 : 3)
        while check.value == nil, Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        switch check.value {
        case let .success(size)?:
            naturalSize = size ?? defaultVideoSize
        case let .failure(error as GlimpseError)?:
            throw error
        case let .failure(error)?:
            throw GlimpseError("cannot play \(url.absoluteString): \(error.localizedDescription)")
        case nil:
            if required { throw GlimpseError("timed out reading \(url.path)") }
        }
        play(asset, start: 0)
    }

    /// Resolves a YouTube link with yt-dlp in the background, then plays it
    /// at most `maxHeight` pixels high. The window is already showing its
    /// overlay; failures become a message, saying when an upcoming live starts.
    func openYouTube(url: String, ytdlp: String, start: Int, maxHeight: Int) {
        Task.detached {
            do {
                if let playlist = try? Self.ytdlp(ytdlp, ["-f", "bv*[protocol^=m3u8]/b[protocol^=m3u8]",
                                                          "--print", "manifest_url", url]).first {
                    let asset = AVURLAsset(url: playlist)
                    DispatchQueue.main.async { self.play(asset, start: start, maxHeight: maxHeight) }
                    return
                }
                let height = "[height<=\(maxHeight)]"
                let format = "bv*[vcodec^=avc1]\(height)[ext=mp4]+ba[ext=m4a]/b[vcodec^=avc1]\(height)[acodec!=none]/b"
                let asset = try await Self.asset(for: Self.ytdlp(ytdlp, ["-f", format, "-g", url]))
                DispatchQueue.main.async { self.play(asset, start: start) }
            } catch {
                Self.log("YouTube: \(error)")
                self.stage.showMessage(Self.upcomingMessage(ytdlp, url) ?? "Cannot play")
            }
        }
    }

    /// For a live stream that hasn't started: "Live starts at 17:00" (the
    /// date too if not today), or "Live not started" without a time. Nil
    /// for anything else.
    private static func upcomingMessage(_ ytdlp: String, _ url: String) -> String? {
        guard let (_, output, _) = try? run(ytdlp, ["--ignore-no-formats-error",
                                                    "--print", "%(live_status)s %(release_timestamp)s", url]) else {
            return nil
        }
        let fields = output.split(separator: "\n").last?.split(separator: " ") ?? []
        guard fields.first == "is_upcoming" else { return nil }
        guard fields.count > 1, let seconds = TimeInterval(fields[1]) else { return "Live not started" }

        let start = Date(timeIntervalSince1970: seconds)
        let formatter = DateFormatter()
        formatter.dateFormat = Calendar.current.isDateInToday(start) ? "HH:mm" : "d MMM, HH:mm"
        return "Live starts at \(formatter.string(from: start))"
    }

    /// `maxHeight` caps the variant chosen from an HLS playlist.
    private func play(_ asset: AVAsset, start: Int, maxHeight: Int? = nil) {
        let item = AVPlayerItem(asset: asset)
        if let maxHeight {
            item.preferredMaximumResolution = CGSize(width: 10_000, height: maxHeight)
        }
        let stage = self.stage
        observations.append(item.observe(\.status, options: [.new]) { item, _ in
            if item.status == .failed {
                Self.log(item.error?.localizedDescription ?? "playback failed")
                stage.showMessage("Cannot play")
            }
        })

        player.actionAtItemEnd = loop ? .none : .pause
        player.replaceCurrentItem(with: item)
        if loop {
            endObserver = NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
            ) { [player] _ in
                player.seek(to: .zero)
                player.play()
            }
        }
        if start > 0 {
            player.seek(to: CMTime(seconds: Double(start), preferredTimescale: 600))
        }
        player.play()
    }

    // MARK: - Assets

    /// Display size of the first video track, or nil for audio only.
    private static func displaySize(of asset: AVURLAsset, url: URL) async throws -> NSSize? {
        guard try await asset.load(.isPlayable) else {
            throw GlimpseError("not a playable video: \(url.isFileURL ? url.path : url.absoluteString)")
        }
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { return nil }
        let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
        let shown = size.applying(transform)
        return NSSize(width: abs(shown.width), height: abs(shown.height))
    }

    /// Runs yt-dlp and returns the URLs it prints, one per line: for `-g`,
    /// one stream with video and audio, or a video and an audio stream.
    private static func ytdlp(_ ytdlp: String, _ arguments: [String]) throws -> [URL] {
        let (status, output, errorText) = try run(ytdlp, arguments)
        let urls = output
            .split(separator: "\n")
            .compactMap { URL(string: String($0)) }
            .filter { $0.scheme == "https" || $0.scheme == "http" }
        guard status == 0, !urls.isEmpty else {
            throw GlimpseError("yt-dlp failed: \(errorText.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return urls
    }

    /// Runs yt-dlp: exit status, standard output and standard error.
    private static func run(_ ytdlp: String, _ arguments: [String]) throws -> (Int32, String, String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ytdlp)
        process.arguments = ["--no-warnings", "--no-playlist"] + arguments
        let output = Pipe()
        let errors = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let errorText = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        process.waitUntilExit()
        return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "", errorText)
    }

    /// One stream as is; a video and an audio stream joined in a composition.
    private static func asset(for streams: [URL]) async throws -> AVAsset {
        guard streams.count == 2 else { return AVURLAsset(url: streams[0]) }

        let video = AVURLAsset(url: streams[0])
        let audio = AVURLAsset(url: streams[1])
        guard let videoTrack = try await video.loadTracks(withMediaType: .video).first else {
            throw GlimpseError("no video track")
        }
        let duration = try await video.load(.duration)
        let composition = AVMutableComposition()

        let compositionVideo = composition.addMutableTrack(
            withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        try compositionVideo?.insertTimeRange(
            CMTimeRange(start: .zero, duration: duration), of: videoTrack, at: .zero)
        compositionVideo?.preferredTransform = try await videoTrack.load(.preferredTransform)

        if let audioTrack = try await audio.loadTracks(withMediaType: .audio).first {
            let audioDuration = try await audio.load(.duration)
            let compositionAudio = composition.addMutableTrack(
                withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            try compositionAudio?.insertTimeRange(
                CMTimeRange(start: .zero, duration: CMTimeMinimum(duration, audioDuration)),
                of: audioTrack, at: .zero)
        }
        return composition
    }

    private static func log(_ message: String) {
        FileHandle.standardError.write(Data("video: \(message)\n".utf8))
    }
}
