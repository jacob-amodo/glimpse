// Listener: the microphone, transcribed by the Speech framework's on-device
// SpeechAnalyzer and SpeechTranscriber (macOS 26 and later).

import AVFoundation
import Speech

struct ListenError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Used from the main thread: `onText` is called there.
final class Listener {
    /// Text heard so far for the current phrase (`final` false, revised as
    /// more is heard), then the phrase as finished (`final` true), with its
    /// voice print if there was enough voice to tell.
    var onText: (_ text: String, _ final: Bool, _ voice: VoicePrint?) -> Void = { _, _, _ in }
    private var track: VoiceTrack?

    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<Void, Never>?

    /// Asks for the microphone, gets the model for `localeID` (the Mac's
    /// language if nil), and starts listening.
    func start(localeID: String?, status: (String) -> Void) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw ListenError("Microphone access is off: allow it for listen-glimpse in "
                + "System Settings › Privacy & Security › Microphone.")
        }
        let wanted = localeID.map { Locale(identifier: $0) } ?? Locale.current
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) else {
            throw ListenError("The Mac's speech model doesn't support \(wanted.identifier).")
        }
        let transcriber = SpeechTranscriber(locale: supported, preset: .progressiveTranscription)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            status("Downloading the speech model for \(supported.identifier)…")
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw ListenError("The speech model has no audio format to listen in.")
        }

        let track = VoiceTrack(sampleRate: format.sampleRate)
        self.track = track
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        self.input = input
        results = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    let voice = result.isFinal
                        ? track.print(from: result.range.start.seconds, to: result.range.end.seconds) : nil
                    DispatchQueue.main.async { self?.onText(text, result.isFinal, voice) }
                }
            } catch {}
        }
        try await analyzer.prepareToAnalyze(in: format)
        try await analyzer.start(inputSequence: stream)
        try startMicrophone(converting: format)
    }

    /// Turns the microphone off; `resume` turns it on again.
    func pause() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    func resume() throws {
        guard let format = analyzerFormat else { return }
        try startMicrophone(converting: format)
    }

    private var analyzerFormat: AVAudioFormat?

    private func startMicrophone(converting format: AVAudioFormat) throws {
        analyzerFormat = format
        let node = engine.inputNode
        let micFormat = node.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: micFormat, to: format) else {
            throw ListenError("Can't convert the microphone's audio for the speech model.")
        }
        let input = self.input
        let track = self.track
        node.removeTap(onBus: 0)
        try node.__installTap(onBus: 0, bufferSize: 4096, format: micFormat, error: ()) { buffer, _ in
            guard let converted = Self.convert(buffer, with: converter, to: format) else { return }
            input?.yield(AnalyzerInput(buffer: converted))
            track?.add(converted)
        }
        engine.prepare()
        try engine.start()
    }

    private static func convert(
        _ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 1
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var given = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if given {
                status.pointee = .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && out.frameLength > 0 ? out : nil
    }
}
