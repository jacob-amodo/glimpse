// transcript-glimpse: a past transcript, read like a teleprompter.
// Content: {"utterances": [{"speaker": "Ana" | null, "text": "..."}],
//           "lines": 15, "size": 20.0} (validated by Glimpse.Kinds.Transcript).

import AppKit

struct TranscriptContent: Decodable {
    let utterances: [TranscriptView.Utterance]
    let lines: Int
    let size: Double
}

GlimpseHost.run(TranscriptContent.self) { content in
    let view = TranscriptView(
        utterances: content.utterances, visibleLines: content.lines, size: CGFloat(content.size)
    )
    return GlimpseContent(
        view: view.panel(), naturalSize: view.naturalSize, transparent: true, onCommand: view.handle
    )
}
