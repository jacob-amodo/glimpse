// DisplayFonts: the house fonts for text in display windows.
//
// Titles and subtitles use Draft Extended, a capitals-only font traced from
// Nebiolo's 1952 Microgramma Extended specimen (source: the Fonts project).
// The file ships in priv/fonts and is registered for the helper process only.

import AppKit
import CoreText

enum DisplayFonts {
    /// PostScript name of the title/subtitle font.
    static let titleFontName = "DraftExtended-Regular"
    private static let titleFontFile = "DraftExtended-Regular.otf"

    /// Registers the bundled fonts for this process; DisplayHost.run calls it.
    /// Returns false if the file is missing or unreadable.
    @discardableResult
    static func register() -> Bool {
        let url = fontsDirectory().appendingPathComponent(titleFontFile)
        var error: Unmanaged<CFError>?
        return CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
    }

    /// The title/subtitle font at `size` points. It has capitals only, so pass
    /// text through `titleText`. Falls back to the bold system font if the
    /// font was not registered.
    static func title(size: CGFloat) -> NSFont {
        NSFont(name: titleFontName, size: size) ?? .systemFont(ofSize: size, weight: .bold)
    }

    /// Text as the title font can draw it: upper case, since it has no lowercase.
    static func titleText(_ text: String) -> String { text.uppercased() }

    /// priv/fonts, found from the helper's own path, priv/native/bin/<helper>.
    private static func fontsDirectory() -> URL {
        let executable = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        return executable.resolvingSymlinksInPath()
            .deletingLastPathComponent()  // bin
            .deletingLastPathComponent()  // native
            .deletingLastPathComponent()  // priv
            .appendingPathComponent("fonts")
    }
}
