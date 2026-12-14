// vim-glimpse: Neovim in a borderless window. Runs `nvim --embed` and draws
// its screen (VimView); content and actions are documented in
// lib/glimpse/kinds/vim.ex. Commands: {"cmd": "keys", "keys"} types keys,
// {"cmd": "command", "command"} runs an Ex command. Quitting Neovim closes
// the window.

import AppKit

struct VimContent: Decodable {
    let nvim: String
    let file: String
    let line: Int?
    let fontSize: Double
    let socket: String

    enum CodingKeys: String, CodingKey {
        case nvim, file, line, socket
        case fontSize = "font_size"
    }
}

GlimpseHost.run(VimContent.self) { content in
    var isFolder: ObjCBool = false
    let exists = FileManager.default.fileExists(atPath: content.file, isDirectory: &isFolder)
    let file = URL(fileURLWithPath: content.file)
    let folder = exists && isFolder.boolValue ? file : file.deletingLastPathComponent()

    let nvim: Nvim
    do {
        nvim = try MainActor.assumeIsolated {
            try Nvim(executable: content.nvim, socket: content.socket,
                     arguments: (content.line.map { ["+\($0)"] } ?? []) + [content.file], folder: folder)
        }
    } catch {
        throw GlimpseError("could not start nvim: \(error.localizedDescription)")
    }

    return MainActor.assumeIsolated {
        let view = VimView(nvim: nvim, fontSize: content.fontSize)
        nvim.onExit = { GlimpseHost.finish(by: "user") }
        return GlimpseContent(
            view: GlimpsePanel.frosted(view), naturalSize: view.size(columns: 100, rows: 32), transparent: true,
            onCommand: { command in
                MainActor.assumeIsolated {
                    switch command["cmd"] as? String {
                    case "keys": (command["keys"] as? String).map { nvim.request("nvim_input", [.string($0)]) }
                    case "command": (command["command"] as? String).map { nvim.command($0) }
                    default: break
                    }
                }
            }
        )
    }
}
