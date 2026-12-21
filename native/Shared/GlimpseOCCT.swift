// GlimpseOCCT: runs a priv/scripts OpenCASCADE script with uv (see
// Glimpse.OCCT), which fetches the cadquery-ocp wheel on first use.

import Foundation

struct GlimpseOCCT: Decodable {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    let uv: String
    let script: String

    /// Runs the script with `arguments` and returns what it printed; throws
    /// its last line of stderr if it fails.
    func run(_ arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: uv)
        process.arguments = ["run", "--no-project", "--quiet", "--python", "3.12", "--with", "cadquery-ocp-novtk",
                             "python", "-I", script] + arguments
        let stdout = Pipe(), stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice
        try process.run()
        // Drain stderr alongside stdout, so neither pipe fills and blocks.
        var errors = Data()
        let drained = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            errors = stderr.fileHandleForReading.readDataToEndOfFile()
            drained.signal()
        }
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        drained.wait()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(data: errors, encoding: .utf8)?
                .split(whereSeparator: \.isNewline).last.map(String.init) ?? "unknown error"
            throw Failure(errorDescription: "Cannot read the STEP file: \(message)")
        }
        return output
    }
}
