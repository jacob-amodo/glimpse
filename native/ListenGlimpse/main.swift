// listen-glimpse: the microphone, transcribed live on the Mac (see
// Listener), shown like the transcript glimpse: the phrase being spoken is
// the bottom line, revised as it is heard; finished phrases move up.
// Content: {"locale": "en-GB" | null, "save": "/abs/file.txt" | null,
//           "speakers": 4, "lines": 15, "size": 20.0}
// With "speakers" over 1, finished phrases are labelled by voice (see
// Speakers), "Speaker N: " until named, telling apart at most that many.
// Finished phrases are kept in "save" as "[HH:MM:SS] Label: text" lines; the
// file is rewritten when speakers are renamed or merged.
// Commands: GlimpseStepTextView's, {"cmd": "pause"}, {"cmd": "resume"},
// {"cmd": "name", "speaker": N, "name": "Ana"} and
// {"cmd": "merge", "speaker": N, "into": M}.

import AppKit

struct ListenContent: Decodable {
    let locale: String?
    let save: String?
    let speakers: Int
    let lines: Int
    let size: Double
}

runDisclaimed()

/// Finished phrases, who said them and where they are in the view.
final class Phrases {
    private struct Phrase {
        let time: String
        var speaker: Int?
        let text: String
        let item: Int
    }

    private var phrases: [Phrase] = []
    private var names: [Int: String] = [:]
    private let save: String?
    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    init(save: String?) { self.save = save }

    func line(_ speaker: Int?, _ text: String) -> String {
        speaker.map { "\(names[$0] ?? "Speaker \($0)"): \(text)" } ?? text
    }

    /// Records a phrase shown as view item `item`, and saves it.
    func add(_ text: String, speaker: Int?, item: Int) {
        let phrase = Phrase(time: Self.clock.string(from: Date()), speaker: speaker, text: text, item: item)
        phrases.append(phrase)
        guard let save, let data = row(phrase).data(using: .utf8) else { return }
        if let handle = FileHandle(forWritingAtPath: save) {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        } else {
            FileManager.default.createFile(atPath: save, contents: data)
        }
    }

    /// Names a speaker; returns the view items to relabel.
    func name(_ speaker: Int, _ name: String) -> [Int: [GlimpseRun]] {
        names[speaker] = name
        return relabelled { $0.speaker == speaker }
    }

    /// Gives `speaker`'s phrases to `into`; returns the view items to relabel.
    func merge(_ speaker: Int, into: Int) -> [Int: [GlimpseRun]] {
        for index in phrases.indices where phrases[index].speaker == speaker {
            phrases[index].speaker = into
        }
        return relabelled { $0.speaker == into }
    }

    private func relabelled(_ changed: (Phrase) -> Bool) -> [Int: [GlimpseRun]] {
        rewrite()
        var items: [Int: [GlimpseRun]] = [:]
        for phrase in phrases where changed(phrase) {
            items[phrase.item] = [GlimpseRun(text: line(phrase.speaker, phrase.text))]
        }
        return items
    }

    private func row(_ phrase: Phrase) -> String { "[\(phrase.time)] \(line(phrase.speaker, phrase.text))\n" }

    private func rewrite() {
        guard let save else { return }
        try? phrases.map(row).joined().write(toFile: save, atomically: true, encoding: .utf8)
    }
}

GlimpseHost.run(ListenContent.self) { content in
    let view = GlimpseStepTextView(
        runs: [[GlimpseRun(text: "Listening…")]], visibleLines: content.lines,
        size: CGFloat(content.size), start: .last, quiet: [0]
    )
    let listener = Listener()
    let speakers = Speakers(most: content.speakers)
    let phrases = Phrases(save: content.save)
    var items = 1  // items in the view
    var speaking = false  // the last item is the phrase being spoken

    let status = { (text: String) in
        speaking = false
        view.append(runs: [[GlimpseRun(text: text)]], quiet: [0])
        items += 1
    }
    listener.onText = { text, final, voice in
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let speaker = final && !text.isEmpty && content.speakers > 1 ? speakers.speaker(of: voice) : nil
        let shown = [GlimpseRun(text: phrases.line(speaker, text))]
        if speaking {
            view.replaceLast(runs: shown)
        } else if !text.isEmpty {
            view.append(runs: [shown])
            items += 1
        }
        speaking = !final && !text.isEmpty
        if final, !text.isEmpty { phrases.add(text, speaker: speaker, item: items - 1) }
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
        case "name":
            if let speaker = command["speaker"] as? Int, let name = command["name"] as? String {
                view.replace(phrases.name(speaker, name))
            }
        case "merge":
            if let speaker = command["speaker"] as? Int, let into = command["into"] as? Int, speaker != into {
                _ = speakers.merge(speaker, into: into)
                view.replace(phrases.merge(speaker, into: into))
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
