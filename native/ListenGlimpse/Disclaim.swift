// Makes this helper responsible for its own privacy permissions.
//
// macOS asks the "responsible" process for microphone access: for a helper
// started by the Glimpse daemon that is the daemon (beam.smp), which has no
// usage description, so access would be refused without a prompt. The helper
// therefore runs itself again as a child that disclaims responsibility; the
// child then asks for the microphone under its own name and Info.plist. The
// child inherits stdin and stdout, so it speaks the glimpse protocol
// directly; the parent only waits for it and passes on its exit status.

import Foundation

@_silgen_name("responsibility_spawnattrs_setdisclaim")
private func responsibility_spawnattrs_setdisclaim(
    _ attrs: UnsafeMutablePointer<posix_spawnattr_t?>, _ disclaim: Int32
) -> Int32

private let disclaimedVariable = "GLIMPSE_LISTEN_DISCLAIMED"

/// Returns in the disclaimed child; in the first process, runs the child and
/// exits with its status. If the child can't be started, returns and the
/// helper carries on as it is.
func runDisclaimed() {
    guard ProcessInfo.processInfo.environment[disclaimedVariable] == nil,
          let executable = Bundle.main.executablePath else { return }

    var attrs: posix_spawnattr_t?
    posix_spawnattr_init(&attrs)
    defer { posix_spawnattr_destroy(&attrs) }
    _ = responsibility_spawnattrs_setdisclaim(&attrs, 1)

    let environment = ProcessInfo.processInfo.environment.map { "\($0.key)=\($0.value)" }
        + ["\(disclaimedVariable)=1"]
    let argv = ([executable] + CommandLine.arguments.dropFirst()).map { strdup($0) } + [nil]
    let envp = environment.map { strdup($0) } + [nil]
    var pid: pid_t = 0
    let spawned = posix_spawn(&pid, executable, nil, &attrs, argv, envp)
    argv.forEach { free($0) }
    envp.forEach { free($0) }
    guard spawned == 0 else { return }

    // The daemon stops a helper with SIGTERM: pass it on.
    signal(SIGTERM, SIG_IGN)
    let terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
    terminate.setEventHandler { kill(pid, SIGTERM) }
    terminate.resume()

    var status: Int32 = 0
    while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
    let exited = status & 0x7f == 0
    exit(exited ? (status >> 8) & 0xff : 1)
}
