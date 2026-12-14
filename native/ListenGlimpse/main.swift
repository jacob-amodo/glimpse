// listen-glimpse: the microphone, transcribed live on the Mac (see
// Listener), shown like the transcript glimpse: the phrase being spoken is
// the bottom line, revised as it is heard; finished phrases move up.
// Content: {"locale": "en-GB" | null, "save": "/abs/file.txt" | null,
//           "lines": 15, "size": 20.0}
// Finished phrases are appended to "save" as "[HH:MM:SS] text" lines.
// Commands: GlimpseStepTextView's, and {"cmd": "pause"} / {"cmd": "resume"}.

import AppKit

struct ListenContent: Decodable {
    let locale: String?
    let save: String?
    let lines: Int
    let size: Double
}

runDisclaimed()

/// Appends finished phrases to a file, one timestamped line each.
struct PhraseFile {
    let path: String
    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    func append(_ text: String) {
        let line = "[\(Self.clock.string(from: Date()))] \(text)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        } else {
            FileManager.default.createFile(atPath: path, contents: data)
        }
    }
}

GlimpseHost.run(ListenContent.self) { content in
    let view = GlimpseStepTextView(
        runs: [[GlimpseRun(text: "Listening…")]], visibleLines: content.lines,
        size: CGFloat(content.size), start: .last, quiet: [0]
    )
    let file = content.save.map(PhraseFile.init(path:))
    let listener = Listener()
    var speaking = false  // the last item is the phrase being spoken

    let status = { (text: String) in
        speaking = false
        view.append(runs: [[GlimpseRun(text: text)]], quiet: [0])
    }
    listener.onText = { text, final in
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if speaking {
            view.replaceLast(runs: [GlimpseRun(text: text)])
        } else if !text.isEmpty {
            view.append(runs: [[GlimpseRun(text: text)]])
        }
        speaking = !final && !text.isEmpty
        if final, !text.isEmpty { file?.append(text) }
    }
    Task { @MainActor in
        do {
            try await listener.start(localeID: content.locale, status: status)
        } catch {
            status("Can't listen: \(error.localizedDescription)")
        }
    }

    let onCommand: ([String: Any]) -> Void = { command in
        switch command["cmd"] as? String {
        case "pause":
            listener.pause()
            status("Paused")
        case "resume":
            do {
                try listener.resume()
                status("Listening")
            } catch {
                status("Can't listen: \(error.localizedDescription)")
            }
        default:
            view.handle(command)
        }
    }
    return GlimpseContent(
        view: GlimpsePanel.frosted(view), naturalSize: view.naturalSize,
        transparent: true, onCommand: onCommand, menuItems: view.menuItems
    )
}
