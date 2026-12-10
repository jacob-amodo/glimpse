// email-glimpse: one email, read like the transcript glimpse, with its
// subject, sender and date fixed at the top.
// Content: {"subject": "...", "sender": "Ana" | null, "address": "a@x" | null,
//           "date": ISO 8601 | text | null, "paragraphs": ["..."],
//           "lines": 15, "size": 20.0} (validated by Glimpse.Kinds.Email).

import AppKit

struct EmailContent: Decodable {
    let subject: String
    let sender: String?
    let address: String?
    let date: String?
    let paragraphs: [String]
    let lines: Int
    let size: Double
}

GlimpseHost.run(EmailContent.self) { content in
    let size = CGFloat(content.size)
    let body = GlimpseStepTextView(
        items: content.paragraphs, visibleLines: content.lines, size: size,
        gapBetweenItems: true, start: .filled
    )
    let header = EmailHeaderView(
        subject: content.subject, sender: content.sender, address: content.address,
        date: content.date, size: size
    )
    let view = EmailView(header: header, body: body)
    return GlimpseContent(
        view: GlimpsePanel.frosted(view), naturalSize: view.naturalSize,
        transparent: true, onCommand: body.handle, menuItems: body.menuItems
    )
}
