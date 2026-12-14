// transcript-glimpse: a transcript, read like a teleprompter. Also shows
// Claude Code sessions (Glimpse.Kinds.Agent), which start at the end and
// get new utterances as they are written.
// Content: {"utterances": [{"speaker": "Ana" | null, "text": "...", "tool": true,
//                           "runs": [...]}],
//           "lines": 15, "size": 20.0, "start": "end", "input": true}
//          ("tool", "runs", "start" and "input" optional; agent sessions set
//          them; tool utterances are drawn small and dim; "runs" is the
//          text styled, see GlimpseRun).
// Commands: GlimpseStepTextView's, and {"cmd": "append", "utterances": [...]}.

import AppKit

struct Utterance: Decodable {
    let speaker: String?
    let text: String
    let tool: Bool?
    let runs: [GlimpseRun]?
}

struct TranscriptContent: Decodable {
    let utterances: [Utterance]
    let lines: Int
    let size: Double
    let start: String?
    let input: Bool?
}

/// The speaker's name, then the text (styled, if it has runs).
func display(speaker: String?, text: String, runs: [GlimpseRun]?) -> [GlimpseRun] {
    (speaker.map { [GlimpseRun(text: "\($0): ")] } ?? []) + (runs ?? [GlimpseRun(text: text)])
}

GlimpseHost.run(TranscriptContent.self) { content in
    let view = GlimpseStepTextView(
        runs: content.utterances.map { display(speaker: $0.speaker, text: $0.text, runs: $0.runs) },
        visibleLines: content.lines, size: CGFloat(content.size),
        start: content.start == "end" ? .last : .firstLine,
        input: content.input == true,
        quiet: Set(content.utterances.indices.filter { content.utterances[$0].tool == true })
    )
    if content.input == true { view.echoPrefix = "You: " }
    let onCommand: ([String: Any]) -> Void = { command in
        if command["cmd"] as? String == "append", let new = command["utterances"] as? [[String: Any]] {
            let valid = new.filter { $0["text"] is String }
            view.append(
                runs: valid.map {
                    display(speaker: $0["speaker"] as? String, text: $0["text"] as! String,
                            runs: GlimpseRun.runs(json: $0["runs"]))
                },
                quiet: Set(valid.indices.filter { valid[$0]["tool"] as? Bool == true })
            )
        } else {
            view.handle(command)
        }
    }
    return GlimpseContent(
        view: GlimpsePanel.frosted(view), naturalSize: view.naturalSize,
        transparent: true, onCommand: onCommand, menuItems: view.menuItems
    )
}
