// Speakers: tells voices apart by how they sound, with no speech model.
//
// VoiceTrack measures every 10 ms of audio (timbre as 12 mel-frequency
// cepstral coefficients, and pitch by autocorrelation), keeping voiced frames
// with their time on the analyzer's timeline. A finished phrase's frames
// average into a voice print; Speakers groups prints online: a print close
// enough to a known speaker's average is theirs, otherwise it is a new
// speaker. It is a heuristic: similar voices merge, a voice that changes a
// lot (shouting, laughing) may split.

import Accelerate
import AVFoundation

/// A phrase's voice: mean timbre, and median pitch in octaves if voiced.
struct VoicePrint {
    let timbre: [Float]
    let pitch: Float?
}

/// Voiced frames of the audio heard so far. `add` runs on the audio thread;
/// `print(from:to:)` on any other, so frames are guarded by a lock.
final class VoiceTrack: @unchecked Sendable {
    private struct Frame {
        let time: Double
        let timbre: [Float]
        let pitch: Float?
    }

    private let sampleRate: Double
    private let frameLength: Int
    private let hop: Int
    private let fftLength: Int
    private let window: [Float]
    private let melFilters: [[Float]]
    private let dft: vDSP.DiscreteFourierTransform<Float>?
    private var pending: [Float] = []
    private var pendingStart = 0  // sample index of pending[0]
    private var noiseFloor: Float = 0.002
    private var frames: [Frame] = []
    private let lock = NSLock()

    static let timbreCount = 12
    private static let melCount = 26

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        frameLength = Int(sampleRate * 0.025)
        hop = Int(sampleRate * 0.010)
        var fft = 256
        while fft < frameLength { fft *= 2 }
        fftLength = fft
        window = vDSP.window(ofType: Float.self, usingSequence: .hamming, count: frameLength, isHalfWindow: false)
        melFilters = Self.melFilterBank(bins: fft / 2 + 1, sampleRate: sampleRate, count: Self.melCount)
        dft = try? vDSP.DiscreteFourierTransform(count: fft, direction: .forward, transformType: .complexComplex, ofType: Float.self)
    }

    /// Adds audio that follows what was added before (as fed to the analyzer).
    func add(_ buffer: AVAudioPCMBuffer) {
        pending += Self.samples(buffer)
        var start = 0
        while start + frameLength <= pending.count {
            let frame = Array(pending[start..<start + frameLength])
            let time = Double(pendingStart + start) / sampleRate
            if let measured = measure(frame, at: time) {
                lock.lock()
                frames.append(measured)
                lock.unlock()
            }
            start += hop
        }
        pending.removeFirst(start)
        pendingStart += start
    }

    /// The voice print of the voiced frames from `start` to `end` seconds, or
    /// nil if under a third of a second of them were voiced.
    func print(from start: Double, to end: Double) -> VoicePrint? {
        lock.lock()
        let voiced = frames.filter { $0.time >= start && $0.time < end }
        frames.removeAll { $0.time < start - 30 }  // keep memory bounded
        lock.unlock()
        guard voiced.count >= 30 else { return nil }
        var timbre = [Float](repeating: 0, count: Self.timbreCount)
        for frame in voiced { vDSP.add(timbre, frame.timbre, result: &timbre) }
        timbre = vDSP.divide(timbre, Float(voiced.count))
        let pitches = voiced.compactMap(\.pitch).sorted()
        let pitch = pitches.count >= 10 ? pitches[pitches.count / 2] : nil
        return VoicePrint(timbre: timbre, pitch: pitch)
    }

    // MARK: - One frame

    private func measure(_ frame: [Float], at time: Double) -> Frame? {
        let rms = vDSP.rootMeanSquare(frame)
        // The floor follows quiet quickly and loud slowly.
        noiseFloor = rms < noiseFloor ? rms * 0.5 + noiseFloor * 0.5 : noiseFloor * 1.0005
        noiseFloor = max(noiseFloor, 0.0005)
        guard rms > max(noiseFloor * 3, 0.004), let timbre = timbre(of: frame) else { return nil }
        return Frame(time: time, timbre: timbre, pitch: pitch(of: frame))
    }

    /// Mel-frequency cepstral coefficients 1 to 12.
    private func timbre(of frame: [Float]) -> [Float]? {
        guard let dft else { return nil }
        var real = vDSP.multiply(frame, window) + [Float](repeating: 0, count: fftLength - frameLength)
        real = vDSP.subtract(real, [Float](repeating: vDSP.mean(real), count: fftLength))
        let imaginary = [Float](repeating: 0, count: fftLength)
        let (outReal, outImaginary) = dft.transform(real: real, imaginary: imaginary)
        let bins = fftLength / 2 + 1
        let power = (0..<bins).map { outReal[$0] * outReal[$0] + outImaginary[$0] * outImaginary[$0] }
        let mel = melFilters.map { log(max(vDSP.dot($0, power), 1e-10)) }
        let count = Float(mel.count)
        return (1...Self.timbreCount).map { k in
            var sum: Float = 0
            for (n, value) in mel.enumerated() {
                sum += value * cos(Float.pi * Float(k) * (Float(n) + 0.5) / count)
            }
            return sum
        }
    }

    /// Pitch in octaves above 1 Hz (log2 of Hz), between 70 and 400 Hz, if
    /// the frame is periodic enough.
    private func pitch(of frame: [Float]) -> Float? {
        let energy = vDSP.dot(frame, frame)
        guard energy > 0 else { return nil }
        let shortest = Int(sampleRate / 400), longest = min(Int(sampleRate / 70), frame.count - 1)
        guard shortest < longest else { return nil }
        var best: (lag: Int, score: Float) = (0, 0)
        frame.withUnsafeBufferPointer { samples in
            for lag in shortest...longest {
                let length = frame.count - lag
                var sum: Float = 0
                vDSP_dotpr(samples.baseAddress!, 1, samples.baseAddress! + lag, 1, &sum, vDSP_Length(length))
                let score = sum / energy * Float(frame.count) / Float(length)
                if score > best.score { best = (lag, score) }
            }
        }
        return best.score > 0.5 ? log2(Float(sampleRate) / Float(best.lag)) : nil
    }

    // MARK: - Setup

    private static func melFilterBank(bins: Int, sampleRate: Double, count: Int) -> [[Float]] {
        func mel(_ hz: Double) -> Double { 2595 * log10(1 + hz / 700) }
        func hz(_ mel: Double) -> Double { 700 * (pow(10, mel / 2595) - 1) }
        let low = mel(80), high = mel(min(7600, sampleRate / 2))
        let edges = (0...count + 1).map { hz(low + (high - low) * Double($0) / Double(count + 1)) }
        let binHz = sampleRate / Double((bins - 1) * 2)
        return (0..<count).map { m in
            (0..<bins).map { bin in
                let f = Double(bin) * binHz
                if f <= edges[m] || f >= edges[m + 2] { return 0 }
                return Float(f < edges[m + 1]
                    ? (f - edges[m]) / (edges[m + 1] - edges[m])
                    : (edges[m + 2] - f) / (edges[m + 2] - edges[m + 1]))
            }
        }
    }

    /// The first channel's samples as floats in -1...1.
    static func samples(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let count = Int(buffer.frameLength)
        if let data = buffer.floatChannelData {
            return Array(UnsafeBufferPointer(start: data[0], count: count))
        }
        if let data = buffer.int16ChannelData {
            let stride = buffer.format.isInterleaved ? Int(buffer.format.channelCount) : 1
            return (0..<count).map { Float(data[0][$0 * stride]) / 32768 }
        }
        if let data = buffer.int32ChannelData {
            let stride = buffer.format.isInterleaved ? Int(buffer.format.channelCount) : 1
            return (0..<count).map { Float(data[0][$0 * stride]) / 2_147_483_648 }
        }
        return []
    }
}

/// Speakers met so far, each the running average of their voice prints,
/// numbered from 1 in the order they were first heard.
final class Speakers {
    private struct Speaker {
        var timbre: [Float]
        var pitch: Float?
        var phrases: Int
    }

    private var speakers: [Int: Speaker] = [:]
    private var next = 1
    private var last: Int?
    let most: Int
    /// Prints closer than this to a speaker are theirs (timbre units, with
    /// an octave of pitch counting as `pitchWeight`). Set from macOS voices:
    /// phrases by one voice were 1.3 to 4.6 apart, by different voices 6.6
    /// to 15.
    var threshold: Float = 5.5
    var pitchWeight: Float = 6

    init(most: Int) { self.most = most }

    /// The speaker of a phrase; a phrase too short to judge goes to the
    /// previous speaker.
    func speaker(of print: VoicePrint?) -> Int {
        guard let print else { return last ?? add(nil) }
        let nearest = speakers.min { distance(print, $0.value) < distance(print, $1.value) }
        guard let (id, speaker) = nearest,
              distance(print, speaker) < threshold || speakers.count >= most else {
            last = add(print)
            return last!
        }
        speakers[id] = Self.combined(speaker, Speaker(timbre: print.timbre, pitch: print.pitch, phrases: 1))
        last = id
        return id
    }

    /// Folds speaker `id` into `into`: later phrases in either voice go to
    /// `into`. False if either is unknown.
    func merge(_ id: Int, into: Int) -> Bool {
        guard id != into, let gone = speakers[id], let kept = speakers[into] else { return false }
        speakers[into] = Self.combined(kept, gone)
        speakers[id] = nil
        if last == id { last = into }
        return true
    }

    func distance(_ print: VoicePrint, _ other: VoicePrint) -> Float {
        distance(print, Speaker(timbre: other.timbre, pitch: other.pitch, phrases: 1))
    }

    private func add(_ print: VoicePrint?) -> Int {
        let id = next
        next += 1
        if let print { speakers[id] = Speaker(timbre: print.timbre, pitch: print.pitch, phrases: 1) }
        return id
    }

    private static func combined(_ a: Speaker, _ b: Speaker) -> Speaker {
        let (na, nb) = (Float(a.phrases), Float(b.phrases))
        let timbre = vDSP.divide(vDSP.add(vDSP.multiply(na, a.timbre), vDSP.multiply(nb, b.timbre)), na + nb)
        let pitch: Float? = switch (a.pitch, b.pitch) {
        case let (x?, y?): (x * na + y * nb) / (na + nb)
        case let (x, y): x ?? y
        }
        return Speaker(timbre: timbre, pitch: pitch, phrases: a.phrases + b.phrases)
    }

    private func distance(_ print: VoicePrint, _ speaker: Speaker) -> Float {
        let timbre = sqrt(vDSP.meanSquare(vDSP.subtract(print.timbre, speaker.timbre)))
        guard let a = print.pitch, let b = speaker.pitch else { return timbre }
        return timbre + pitchWeight * abs(a - b)
    }
}
