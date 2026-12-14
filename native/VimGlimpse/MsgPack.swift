// MsgPack: the subset of MessagePack Neovim's RPC uses, encoded and decoded.

import Foundation

/// A MessagePack value.
enum MsgPack: Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int64)
    case float(Double)
    case string(String)
    case binary(Data)
    case array([MsgPack])
    case map([(MsgPack, MsgPack)])
    /// Neovim's handles (buffers, windows, tabpages) are extension types.
    case ext(Int8, Data)

    static func == (a: MsgPack, b: MsgPack) -> Bool {
        switch (a, b) {
        case (.null, .null): return true
        case let (.bool(x), .bool(y)): return x == y
        case let (.int(x), .int(y)): return x == y
        case let (.float(x), .float(y)): return x == y
        case let (.string(x), .string(y)): return x == y
        case let (.binary(x), .binary(y)): return x == y
        case let (.array(x), .array(y)): return x == y
        case let (.map(x), .map(y)): return x.count == y.count && zip(x, y).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        case let (.ext(t, x), .ext(u, y)): return t == u && x == y
        default: return false
        }
    }

    var int: Int? { if case let .int(n) = self { return Int(n) } else { return nil } }
    var string: String? { if case let .string(s) = self { return s } else { return nil } }
    var array: [MsgPack]? { if case let .array(a) = self { return a } else { return nil } }
    var bool: Bool? { if case let .bool(b) = self { return b } else { return nil } }

    /// A map's value for a string key.
    subscript(key: String) -> MsgPack? {
        guard case let .map(pairs) = self else { return nil }
        return pairs.first { $0.0 == .string(key) }?.1
    }
}

// MARK: - Encoding

extension MsgPack {
    var encoded: Data {
        var out = Data()
        encode(into: &out)
        return out
    }

    private func encode(into out: inout Data) {
        switch self {
        case .null: out.append(0xC0)
        case let .bool(b): out.append(b ? 0xC3 : 0xC2)
        case let .int(n): Self.encodeInt(n, into: &out)
        case let .float(d):
            out.append(0xCB)
            Self.bigEndian(d.bitPattern, into: &out)
        case let .string(s):
            let bytes = Data(s.utf8)
            Self.header(bytes.count, fix: 0xA0, fixLimit: 32, codes: (0xD9, 0xDA, 0xDB), into: &out)
            out.append(bytes)
        case let .binary(d):
            Self.header(d.count, fix: nil, fixLimit: 0, codes: (0xC4, 0xC5, 0xC6), into: &out)
            out.append(d)
        case let .array(items):
            Self.header(items.count, fix: 0x90, fixLimit: 16, codes: (nil, 0xDC, 0xDD), into: &out)
            items.forEach { $0.encode(into: &out) }
        case let .map(pairs):
            Self.header(pairs.count, fix: 0x80, fixLimit: 16, codes: (nil, 0xDE, 0xDF), into: &out)
            pairs.forEach { $0.0.encode(into: &out); $0.1.encode(into: &out) }
        case let .ext(type, d):
            Self.header(d.count, fix: nil, fixLimit: 0, codes: (0xC7, 0xC8, 0xC9), into: &out)
            out.append(UInt8(bitPattern: type))
            out.append(d)
        }
    }

    private static func encodeInt(_ n: Int64, into out: inout Data) {
        switch n {
        case 0 ... 127: out.append(UInt8(n))
        case -32 ..< 0: out.append(UInt8(bitPattern: Int8(n)))
        case Int64(Int32.min) ... Int64(Int32.max):
            out.append(0xD2)
            bigEndian(UInt32(bitPattern: Int32(n)), into: &out)
        default:
            out.append(0xD3)
            bigEndian(UInt64(bitPattern: n), into: &out)
        }
    }

    private static func header(_ count: Int, fix: UInt8?, fixLimit: Int, codes: (UInt8?, UInt8, UInt8), into out: inout Data) {
        if let fix, count < fixLimit {
            out.append(fix | UInt8(count))
        } else if let code8 = codes.0, count < 256 {
            out.append(code8)
            out.append(UInt8(count))
        } else if count < 65536 {
            out.append(codes.1)
            bigEndian(UInt16(count), into: &out)
        } else {
            out.append(codes.2)
            bigEndian(UInt32(count), into: &out)
        }
    }

    private static func bigEndian<T: FixedWidthInteger>(_ value: T, into out: inout Data) {
        withUnsafeBytes(of: value.bigEndian) { out.append(contentsOf: $0) }
    }
}

// MARK: - Decoding

/// Decodes MessagePack values from a byte stream that arrives in pieces.
struct MsgPackStream {
    private var bytes: [UInt8] = []
    private var start = 0

    private struct Incomplete: Error {}
    struct Malformed: Error {}

    mutating func append(_ data: Data) {
        if start > 65536 {
            bytes.removeFirst(start)
            start = 0
        }
        bytes.append(contentsOf: data)
    }

    /// The next complete value, or nil until more bytes arrive.
    mutating func next() throws -> MsgPack? {
        var index = start
        do {
            let value = try Self.value(bytes, &index)
            start = index
            return value
        } catch is Incomplete {
            return nil
        }
    }

    private static func take(_ bytes: [UInt8], _ index: inout Int, _ count: Int) throws -> ArraySlice<UInt8> {
        guard index + count <= bytes.count else { throw Incomplete() }
        defer { index += count }
        return bytes[index ..< index + count]
    }

    private static func uint(_ bytes: [UInt8], _ index: inout Int, _ size: Int) throws -> UInt64 {
        try take(bytes, &index, size).reduce(0) { $0 << 8 | UInt64($1) }
    }

    private static func value(_ bytes: [UInt8], _ index: inout Int) throws -> MsgPack {
        let byte = try take(bytes, &index, 1).first!
        switch byte {
        case 0x00 ... 0x7F: return .int(Int64(byte))
        case 0xE0 ... 0xFF: return .int(Int64(Int8(bitPattern: byte)))
        case 0x80 ... 0x8F: return try map(bytes, &index, Int(byte & 0x0F))
        case 0x90 ... 0x9F: return try array(bytes, &index, Int(byte & 0x0F))
        case 0xA0 ... 0xBF: return try string(bytes, &index, Int(byte & 0x1F))
        case 0xC0: return .null
        case 0xC2: return .bool(false)
        case 0xC3: return .bool(true)
        case 0xC4, 0xC5, 0xC6:
            let count = Int(try uint(bytes, &index, 1 << Int(byte - 0xC4)))
            return .binary(Data(try take(bytes, &index, count)))
        case 0xC7, 0xC8, 0xC9:
            let count = Int(try uint(bytes, &index, 1 << Int(byte - 0xC7)))
            let type = Int8(bitPattern: try take(bytes, &index, 1).first!)
            return .ext(type, Data(try take(bytes, &index, count)))
        case 0xCA: return .float(Double(Float(bitPattern: UInt32(try uint(bytes, &index, 4)))))
        case 0xCB: return .float(Double(bitPattern: try uint(bytes, &index, 8)))
        case 0xCC ... 0xCF: return .int(Int64(truncatingIfNeeded: try uint(bytes, &index, 1 << Int(byte - 0xCC))))
        case 0xD0: return .int(Int64(Int8(truncatingIfNeeded: try uint(bytes, &index, 1))))
        case 0xD1: return .int(Int64(Int16(truncatingIfNeeded: try uint(bytes, &index, 2))))
        case 0xD2: return .int(Int64(Int32(truncatingIfNeeded: try uint(bytes, &index, 4))))
        case 0xD3: return .int(Int64(bitPattern: try uint(bytes, &index, 8)))
        case 0xD4 ... 0xD8:
            let type = Int8(bitPattern: try take(bytes, &index, 1).first!)
            return .ext(type, Data(try take(bytes, &index, 1 << Int(byte - 0xD4))))
        case 0xD9, 0xDA, 0xDB:
            return try string(bytes, &index, Int(try uint(bytes, &index, 1 << Int(byte - 0xD9))))
        case 0xDC, 0xDD:
            return try array(bytes, &index, Int(try uint(bytes, &index, byte == 0xDC ? 2 : 4)))
        case 0xDE, 0xDF:
            return try map(bytes, &index, Int(try uint(bytes, &index, byte == 0xDE ? 2 : 4)))
        default: throw Malformed()
        }
    }

    private static func string(_ bytes: [UInt8], _ index: inout Int, _ count: Int) throws -> MsgPack {
        .string(String(decoding: try take(bytes, &index, count), as: UTF8.self))
    }

    private static func array(_ bytes: [UInt8], _ index: inout Int, _ count: Int) throws -> MsgPack {
        var items: [MsgPack] = []
        items.reserveCapacity(count)
        for _ in 0 ..< count { items.append(try value(bytes, &index)) }
        return .array(items)
    }

    private static func map(_ bytes: [UInt8], _ index: inout Int, _ count: Int) throws -> MsgPack {
        var pairs: [(MsgPack, MsgPack)] = []
        for _ in 0 ..< count { pairs.append((try value(bytes, &index), try value(bytes, &index))) }
        return .map(pairs)
    }
}
