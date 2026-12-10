// transcript-glimpse: a transcript, read like a teleprompter. Also shows
// Claude Code sessions (Glimpse.Kinds.Agent), which start at the end and
// get new utterances as they are written.
// Content: {"utterances": [{"speaker": "Ana" | null, "text": "..."}],
//           "lines": 15, "size": 20.0, "start": "end", "echo_messages": true}
//          (the last two optional; agent sessions set them).
// Commands: GlimpseStepTextView's, and {"cmd": "append", "utterances": [...]}.

import AppKit

struct Utterance: Decodable {
    let speaker: String?
    let text: String
}

struct TranscriptContent: Decodable {
    let utterances: [Utterance]
    let lines: Int
    let size: Double
    let start: String?
    let echoMessages: Bool?

    enum CodingKeys: String, CodingKey {
        case utterances, lines, size, start
        case echoMessages = "echo_messages"
    }
}

func display(speaker: String?, text: String) -> String {
    speaker.map { "\($0): \(text)" } ?? text
}

GlimpseHost.run(TranscriptContent.self) { content in
    let view = GlimpseStepTextView(
        items: content.utterances.map { display(speaker: $0.speaker, text: $0.text) },
        visibleLines: content.lines, size: CGFloat(content.size),
        start: content.start == "end" ? .last : .firstLine
    )
    if content.echoMessages == true { view.echoPrefix = "You: " }
    let onCommand: ([String: Any]) -> Void = { command in
        if command["cmd"] as? String == "append", let new = command["utterances"] as? [[String: Any]] {
            view.append(new.compactMap { utterance in
                (utterance["text"] as? String).map { display(speaker: utterance["speaker"] as? String, text: $0) }
            })
        } else {
            view.handle(command)
        }
    }
    return GlimpseContent(
        view: GlimpsePanel.frosted(view), naturalSize: view.naturalSize,
        transparent: true, onCommand: onCommand, menuItems: view.menuItems
    )
}
