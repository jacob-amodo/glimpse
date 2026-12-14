// GlimpseRun: a piece of styled text (Glimpse.Markdown's runs):
// `{"text": "...", "style": "bold" | "code" | "link", "url": "..."}`, with
// no style for plain text. "\n" in a run's text ends a line.

import Foundation

struct GlimpseRun: Decodable, Equatable {
    enum Style: String, Decodable { case plain, bold, code, link }

    var text: String
    var style: Style = .plain
    var url: String?

    init(text: String, style: Style = .plain, url: String? = nil) {
        self.text = text
        self.style = style
        self.url = url
    }

    private enum CodingKeys: String, CodingKey { case text, style, url }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = try container.decode(String.self, forKey: .text)
        style = (try? container.decodeIfPresent(Style.self, forKey: .style)) ?? .plain
        url = try container.decodeIfPresent(String.self, forKey: .url)
    }

    /// Runs from decoded JSON (a command's payload); nil if it is not a list.
    static func runs(json: Any?) -> [GlimpseRun]? {
        guard let list = json as? [[String: Any]] else { return nil }
        return list.compactMap { run in
            guard let text = run["text"] as? String else { return nil }
            let style = (run["style"] as? String).flatMap(Style.init(rawValue:)) ?? .plain
            return GlimpseRun(text: text, style: style, url: run["url"] as? String)
        }
    }

    /// The same style and link as `other`.
    func styled(like other: GlimpseRun) -> Bool { style == other.style && url == other.url }
}
