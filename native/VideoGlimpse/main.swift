// video-glimpse: plays a video, with a blinking LOADING overlay until the
// first frame. Content (validated by Glimpse.Kinds.Video): "type" and its
// fields, plus "audio" ("always" | "hover" | "off"), "volume" (0-1), "loop":
//
//   {"type": "file", "path": "/abs/clip.mp4"}                     AVPlayer
//   {"type": "url", "url": "https://.../index.m3u8"}              AVPlayer
//   {"type": "youtube", "url": "https://www.youtube.com/watch?v=...",
//    "start": 0, "max_height": 720, "ytdlp": "/path/to/yt-dlp"}                      yt-dlp, AVPlayer
//   {"type": "rtsp", "url": "rtsp://...", "ffmpeg": "/path/to/ffmpeg"}
//                                                                  ffmpeg -> JPEG frames
//
// Files and URLs are checked before the window appears, so an unplayable one
// is reported as an error. YouTube and RTSP connect after it appears, behind
// the overlay; a failure then turns the overlay into a steady message.

import AppKit

struct VideoContent: Decodable {
    let type: String
    let path: String?
    let url: String?
    let start: Int?
    let ytdlp: String?
    let ffmpeg: String?
    let audio: String?
    let volume: Float?
    let loop: Bool?
    let maxHeight: Int?

    enum CodingKeys: String, CodingKey {
        case type, path, url, start, ytdlp, ffmpeg, audio, volume, loop
        case maxHeight = "max_height"
    }
}

/// Size before the video's own is known (YouTube, RTSP, slow URLs).
let defaultVideoSize = NSSize(width: 960, height: 540)

/// The player for this window, kept alive for the life of the process.
private var player: AnyObject?

GlimpseHost.run(VideoContent.self) { content in
    let audio = VideoAudio(
        mode: VideoAudio.Mode(rawValue: content.audio ?? "hover") ?? .hover,
        volume: content.volume ?? 0.5
    )
    let loop = content.loop ?? false

    switch (content.type, content.path, content.url, content.ytdlp, content.ffmpeg) {
    case let ("file", path?, _, _, _):
        let video = AVVideo(audio: audio, loop: loop)
        player = video
        try video.open(url: URL(fileURLWithPath: path), required: true)
        return GlimpseContent(view: video.stage, naturalSize: video.naturalSize)

    case let ("url", _, string?, _, _):
        guard let url = URL(string: string) else { throw GlimpseError("bad url: \(string)") }
        let video = AVVideo(audio: audio, loop: loop)
        player = video
        try video.open(url: url, required: false)
        return GlimpseContent(view: video.stage, naturalSize: video.naturalSize)

    case let ("youtube", _, url?, ytdlp?, _):
        let video = AVVideo(audio: audio, loop: loop)
        player = video
        video.openYouTube(url: url, ytdlp: ytdlp, start: content.start ?? 0, maxHeight: content.maxHeight ?? 720)
        return GlimpseContent(view: video.stage, naturalSize: defaultVideoSize)

    case let ("rtsp", _, url?, _, ffmpeg?):
        let video = try RtspVideo(url: url, ffmpeg: ffmpeg)
        player = video
        return GlimpseContent(view: video.stage, naturalSize: defaultVideoSize)

    default:
        throw GlimpseError("unsupported video content: \(content.type)")
    }
}
