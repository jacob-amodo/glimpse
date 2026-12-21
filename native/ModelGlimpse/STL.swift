// STL: reads binary and ASCII STL into triangles, with the part's stats and
// vertex normals smoothed across gentle edges (so a meshed cylinder looks
// round) but kept sharp across creases.

import Foundation
import simd

struct ModelError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct Mesh {
    /// Three per triangle.
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var lower = SIMD3<Float>(repeating: .infinity)
    var upper = SIMD3<Float>(repeating: -.infinity)
    /// Cubic and square units of the file (mm³, mm²).
    var volume: Double = 0
    var area: Double = 0

    var triangles: Int { positions.count / 3 }
    var size: SIMD3<Float> { upper - lower }
    var centre: SIMD3<Float> { (lower + upper) / 2 }

    /// Reads `url`; triangles of zero area are skipped.
    static func read(_ url: URL) throws -> Mesh {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        var mesh = Mesh()
        if isBinary(data) {
            try mesh.readBinary(data)
        } else {
            try mesh.readASCII(data)
        }
        guard mesh.triangles > 0 else { throw ModelError("No triangles in \(url.lastPathComponent).") }
        mesh.smoothNormals(creaseDegrees: 30)
        return mesh
    }

    private static func isBinary(_ data: Data) -> Bool {
        guard data.count >= 84 else { return false }
        let count = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 80, as: UInt32.self) }
        return data.count == 84 + Int(count) * 50
            || !(String(data: data.prefix(5), encoding: .ascii) ?? "").lowercased().hasPrefix("solid")
    }

    private mutating func readBinary(_ data: Data) throws {
        let count = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 80, as: UInt32.self) })
        guard data.count >= 84 + count * 50 else { throw ModelError("The STL file is cut short.") }
        positions.reserveCapacity(count * 3)
        data.withUnsafeBytes { bytes in
            for index in 0..<count {
                let base = 84 + index * 50 + 12  // skip the stored normal
                let corner = { (k: Int) -> SIMD3<Float> in
                    let offset = base + k * 12
                    return SIMD3(bytes.loadUnaligned(fromByteOffset: offset, as: Float.self),
                                 bytes.loadUnaligned(fromByteOffset: offset + 4, as: Float.self),
                                 bytes.loadUnaligned(fromByteOffset: offset + 8, as: Float.self))
                }
                add(corner(0), corner(1), corner(2))
            }
        }
    }

    private mutating func readASCII(_ data: Data) throws {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) else {
            throw ModelError("The STL file is neither binary nor text.")
        }
        var corners: [SIMD3<Float>] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let words = line.split(separator: " ", omittingEmptySubsequences: true)
            guard words.count == 4, words[0] == "vertex",
                  let x = Float(words[1]), let y = Float(words[2]), let z = Float(words[3]) else { continue }
            corners.append(SIMD3(x, y, z))
            if corners.count == 3 {
                add(corners[0], corners[1], corners[2])
                corners.removeAll(keepingCapacity: true)
            }
        }
    }

    private mutating func add(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
        let cross = simd_cross(b - a, c - a)
        let length = simd_length(cross)
        guard length > 0, length.isFinite else { return }
        positions += [a, b, c]
        let normal = cross / length
        normals += [normal, normal, normal]
        lower = simd_min(lower, simd_min(a, simd_min(b, c)))
        upper = simd_max(upper, simd_max(a, simd_max(b, c)))
        area += Double(length) / 2
        // Signed volume of the tetrahedron to the origin; sums to the volume
        // of a closed mesh.
        volume += Double(simd_dot(a, simd_cross(b, c))) / 6
    }

    /// Each corner's normal becomes the average of the face normals meeting
    /// at its position that are within `creaseDegrees` of its own face.
    private mutating func smoothNormals(creaseDegrees: Float) {
        let scale = 1 / max(simd_length(size) * 1e-5, 1e-9)
        func key(_ p: SIMD3<Float>) -> SIMD3<Int32> {
            SIMD3(Int32(clamping: Int((p.x * scale).rounded())),
                  Int32(clamping: Int((p.y * scale).rounded())),
                  Int32(clamping: Int((p.z * scale).rounded())))
        }
        var corners: [SIMD3<Int32>: [Int]] = [:]
        corners.reserveCapacity(positions.count / 4)
        for (index, position) in positions.enumerated() {
            corners[key(position), default: []].append(index)
        }
        let limit = cos(creaseDegrees * .pi / 180)
        var smoothed = normals
        for indices in corners.values where indices.count > 1 {
            for i in indices {
                let face = normals[i]
                var sum = SIMD3<Float>(repeating: 0)
                for j in indices where simd_dot(face, normals[j]) >= limit { sum += normals[j] }
                smoothed[i] = simd_normalize(sum)
            }
        }
        normals = smoothed
        volume = abs(volume)
    }
}
