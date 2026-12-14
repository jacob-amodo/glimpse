// Nvim: a Neovim child process (`nvim --embed`) and its MessagePack-RPC
// channel on stdin/stdout.

import Foundation

@MainActor
final class Nvim {
    /// Notifications from Neovim (`redraw` above all): method and params.
    var onNotification: ((String, [MsgPack]) -> Void)?
    /// Neovim exited.
    var onExit: (() -> Void)?

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var nextID: Int64 = 1
    private var replies: [Int64: (MsgPack?, MsgPack) -> Void] = [:]

    /// Starts `nvim --embed --listen socket arguments...` in `folder`, with
    /// the usual tool folders on PATH (the daemon's is minimal).
    init(executable: String, socket: String, arguments: [String], folder: URL) throws {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["--embed", "--listen", socket] + arguments
        process.currentDirectoryURL = folder
        var environment = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let extra = ["\(home)/.local/bin", "\(home)/.asdf/shims", "/usr/local/bin"]
        environment["PATH"] = (extra + [environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]).joined(separator: ":")
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.onExit?() } }
        }
        try process.run()
        readMessages()
    }

    /// Calls an API method; `reply` gets (error, result) on the main thread.
    func request(_ method: String, _ params: [MsgPack], reply: ((MsgPack?, MsgPack) -> Void)? = nil) {
        let id = nextID
        nextID += 1
        if let reply { replies[id] = reply }
        send(.array([.int(0), .int(id), .string(method), .array(params)]))
    }

    /// Runs an Ex command; an error shows in Neovim's message line.
    func command(_ command: String) {
        request("nvim_command", [.string(command)]) { [weak self] error, _ in
            guard let error else { return }
            let message = error.array?.last?.string ?? "\(error)"
            self?.request("nvim_echo", [.array([.array([.string(message), .string("ErrorMsg")])]), .bool(true), .map([])])
        }
    }

    private func send(_ message: MsgPack) {
        try? input.fileHandleForWriting.write(contentsOf: message.encoded)
    }

    /// Reads and decodes on a background thread; handles messages on the main thread.
    private func readMessages() {
        let handle = output.fileHandleForReading
        Thread.detachNewThread { [weak self] in
            var stream = MsgPackStream()
            while true {
                let data = handle.availableData
                if data.isEmpty { return }
                stream.append(data)
                var messages: [MsgPack] = []
                while let message = try? stream.next() { messages.append(message) }
                guard !messages.isEmpty else { continue }
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(messages) } }
            }
        }
    }

    private func receive(_ messages: [MsgPack]) {
        for message in messages {
            guard let parts = message.array, let kind = parts.first?.int else { continue }
            switch kind {
            case 0 where parts.count == 4:
                // A request to us (from a plugin's rpcrequest): we serve none.
                send(.array([.int(1), parts[1], .string("glimpse: no such method"), .null]))
            case 1 where parts.count == 4:
                if let id = parts[1].int, let reply = replies.removeValue(forKey: Int64(id)) {
                    reply(parts[2] == .null ? nil : parts[2], parts[3])
                }
            case 2 where parts.count == 3:
                if let method = parts[1].string { onNotification?(method, parts[2].array ?? []) }
            default:
                break
            }
        }
    }
}
