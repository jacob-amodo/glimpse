// transcript-glimpse: a past transcript, read like a teleprompter.
// Content: {"utterances": [{"speaker": "Ana" | null, "text": "..."}],
//           "lines": 15, "size": 20.0} (validated by Glimpse.Kinds.Transcript).

import AppKit

struct Utterance: Decodable {
    let speaker: String?
    let text: String
}

struct TranscriptContent: Decodable {
    let utterances: [Utterance]
    let lines: Int
    let size: Double
}

GlimpseHost.run(TranscriptContent.self) { content in
    let items = content.utterances.map { utterance in
        utterance.speaker.map { "\($0): \(utterance.text)" } ?? utterance.text
    }
    let view = GlimpseStepTextView(items: items, visibleLines: content.lines, size: CGFloat(content.size))
    return GlimpseContent(
        view: GlimpsePanel.frosted(view), naturalSize: view.naturalSize,
        transparent: true, onCommand: view.handle
    )
}
