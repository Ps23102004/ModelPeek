import Foundation

/// GGUF metadata value type ids (`enum gguf_type` in ggml's gguf.h).
public enum GGUFValueType: UInt32, Sendable, CaseIterable {
    case uint8 = 0, int8, uint16, int16, uint32, int32, float32, bool, string, array, uint64, int64, float64

    /// Encoded size for fixed-size types; nil for string and array.
    var fixedSize: UInt64? {
        switch self {
        case .uint8, .int8, .bool: 1
        case .uint16, .int16: 2
        case .uint32, .int32, .float32: 4
        case .uint64, .int64, .float64: 8
        case .string, .array: nil
        }
    }

    /// Smallest possible encoded size, used to reject array counts the file cannot hold.
    var minSize: UInt64 { fixedSize ?? (self == .string ? 8 : 12) }

    public var name: String { String(describing: self) }
}

public enum GGUFValue: Sendable, Equatable {
    case uint8(UInt8), int8(Int8), uint16(UInt16), int16(Int16), uint32(UInt32), int32(Int32)
    case float32(Float), bool(Bool), string(String), uint64(UInt64), int64(Int64), float64(Double)
    /// `items` holds at most `Limits.maxArrayItemsKept` entries (fewer once the file's
    /// `Limits.maxArrayItemsKeptPerFile` budget is spent); `count` is the real length.
    indirect case array(itemType: GGUFValueType, count: UInt64, items: [GGUFValue])

    public var type: GGUFValueType {
        switch self {
        case .uint8: .uint8
        case .int8: .int8
        case .uint16: .uint16
        case .int16: .int16
        case .uint32: .uint32
        case .int32: .int32
        case .float32: .float32
        case .bool: .bool
        case .string: .string
        case .uint64: .uint64
        case .int64: .int64
        case .float64: .float64
        case .array: .array
        }
    }

    /// Integer value of any integer-typed scalar.
    public var integer: UInt64? {
        switch self {
        case .uint8(let v): UInt64(v)
        case .uint16(let v): UInt64(v)
        case .uint32(let v): UInt64(v)
        case .uint64(let v): v
        case .int8(let v): v >= 0 ? UInt64(v) : nil
        case .int16(let v): v >= 0 ? UInt64(v) : nil
        case .int32(let v): v >= 0 ? UInt64(v) : nil
        case .int64(let v): v >= 0 ? UInt64(v) : nil
        default: nil
        }
    }

    public var string: String? { if case .string(let s) = self { s } else { nil } }

    /// Human-readable rendering for text, JSON and HTML output.
    public var display: String {
        switch self {
        case .uint8(let v): "\(v)"
        case .int8(let v): "\(v)"
        case .uint16(let v): "\(v)"
        case .int16(let v): "\(v)"
        case .uint32(let v): "\(v)"
        case .int32(let v): "\(v)"
        case .uint64(let v): "\(v)"
        case .int64(let v): "\(v)"
        case .float32(let v): "\(v)"
        case .float64(let v): "\(v)"
        case .bool(let v): v ? "true" : "false"
        case .string(let s): s
        case .array(let t, let count, let items):
            "[\(count) × \(t.name)] " + (items.map { $0.type == .string ? "\"\($0.display)\"" : $0.display }
                + (UInt64(items.count) < count ? ["…"] : [])).joined(separator: ", ")
        }
    }
}

public struct GGUFTensorInfo: Sendable, Equatable {
    public var name: String
    public var dims: [UInt64]
    public var type: UInt32
    public var offset: UInt64

    public init(name: String, dims: [UInt64], type: UInt32, offset: UInt64) {
        self.name = name; self.dims = dims; self.type = type; self.offset = offset
    }
}

public struct GGUFFile: Sendable {
    public var version: UInt32
    public var metadata: [(key: String, value: GGUFValue)]
    public var tensors: [GGUFTensorInfo]

    public subscript(key: String) -> GGUFValue? { metadata.first { $0.key == key }?.value }
}

/// ggml tensor type ids (`enum ggml_type`) with block layout from ggml-common.h. Removed ids are omitted.
public enum GGMLType: UInt32, Sendable, CaseIterable {
    case f32 = 0, f16 = 1, q4_0 = 2, q4_1 = 3, q5_0 = 6, q5_1 = 7, q8_0 = 8, q8_1 = 9
    case q2_K = 10, q3_K = 11, q4_K = 12, q5_K = 13, q6_K = 14, q8_K = 15
    case iq2_xxs = 16, iq2_xs = 17, iq3_xxs = 18, iq1_s = 19, iq4_nl = 20, iq3_s = 21, iq2_s = 22, iq4_xs = 23
    case i8 = 24, i16 = 25, i32 = 26, i64 = 27, f64 = 28, iq1_m = 29, bf16 = 30
    case tq1_0 = 34, tq2_0 = 35, mxfp4 = 39, nvfp4 = 40, q1_0 = 41, q2_0 = 42, f8_e4m3 = 43

    /// (elements per block, bytes per block)
    private var layout: (Int, Int) {
        switch self {
        case .f32, .i32: (1, 4)
        case .f16, .bf16, .i16: (1, 2)
        case .i8, .f8_e4m3: (1, 1)
        case .i64, .f64: (1, 8)
        case .q4_0, .iq4_nl: (32, 18)
        case .q4_1: (32, 20)
        case .q5_0: (32, 22)
        case .q5_1: (32, 24)
        case .q8_0: (32, 34)
        case .q8_1: (32, 36)
        case .mxfp4: (32, 17)
        case .nvfp4: (64, 36)
        case .q1_0: (128, 18)
        case .q2_0: (64, 18)
        case .q2_K: (256, 84)
        case .q3_K, .iq3_s: (256, 110)
        case .q4_K: (256, 144)
        case .q5_K: (256, 176)
        case .q6_K: (256, 210)
        case .q8_K: (256, 292)
        case .iq2_xxs, .tq2_0: (256, 66)
        case .iq2_xs: (256, 74)
        case .iq2_s: (256, 82)
        case .iq3_xxs: (256, 98)
        case .iq1_s: (256, 50)
        case .iq1_m: (256, 56)
        case .iq4_xs: (256, 136)
        case .tq1_0: (256, 54)
        }
    }

    public var blockSize: Int { layout.0 }
    public var typeSize: Int { layout.1 }
    public var bitsPerWeight: Double { Double(typeSize * 8) / Double(blockSize) }
    public var name: String { String(describing: self).uppercased() }

    /// Display name for any raw id, including unknown ones.
    public static func name(_ raw: UInt32) -> String { GGMLType(rawValue: raw)?.name ?? "type \(raw)" }
}

/// Parses the GGUF header, metadata and tensor infos. Never reads the tensor data section.
public enum GGUFReader {
    public static func read(_ r: ByteReader) throws -> GGUFFile {
        guard try r.bytes(4) == Array("GGUF".utf8) else { throw ModelHeaderError.badMagic }
        let version = try r.u32()
        switch version {
        case 2, 3: break
        case _ where [2, 3].contains(version.byteSwapped): throw ModelHeaderError.bigEndian
        default: throw ModelHeaderError.unsupportedVersion(version)
        }
        let tensorCount = try r.u64()
        let kvCount = try r.u64()
        guard kvCount <= Limits.maxMetadataCount else { throw ModelHeaderError.tooManyMetadata(kvCount) }
        guard tensorCount <= Limits.maxTensorCount else { throw ModelHeaderError.tooManyTensors(tensorCount) }

        var p = Parser(r: r)
        var metadata: [(key: String, value: GGUFValue)] = []
        for _ in 0..<kvCount {
            let key = try p.string()
            metadata.append((key, try p.value(try p.valueType(), depth: 0)))
        }
        var tensors: [GGUFTensorInfo] = []
        for _ in 0..<tensorCount {
            let name = try p.string()
            let nDims = try r.u32()
            guard nDims <= Limits.maxTensorDims else { throw ModelHeaderError.tooManyDims(nDims) }
            let dims = try (0..<nDims).map { _ in try r.u64() }
            tensors.append(GGUFTensorInfo(name: name, dims: dims, type: try r.u32(), offset: try r.u64()))
        }
        return GGUFFile(version: version, metadata: metadata, tensors: tensors)
    }

    private struct Parser {
        let r: ByteReader
        var stringBytes: UInt64 = 0
        var itemsVisited: UInt64 = 0
        var itemsKept: UInt64 = 0

        /// Keys and tensor names over `maxStringLength` are an error. Values (`clip`) keep their first
        /// `maxStringLength` bytes plus a marker and skip the rest, so one huge value does not sink the preview.
        mutating func string(clip: Bool = false) throws -> String {
            let n = try r.u64()
            guard n <= Limits.maxStringLength || clip else { throw ModelHeaderError.stringTooLong(n) }
            guard n <= r.remaining else { throw ModelHeaderError.truncated(offset: r.size) }
            let kept = min(n, Limits.maxStringLength)
            stringBytes += kept
            guard stringBytes <= Limits.maxTotalStringBytes else { throw ModelHeaderError.stringBudgetExceeded }
            // Invalid UTF-8 is replaced with U+FFFD rather than rejected: the rest of the header is still useful.
            var s = String(decoding: try r.bytes(kept), as: UTF8.self)
            guard kept < n else { return s }
            try r.skip(n - kept)
            if s.last == "\u{FFFD}" { s.removeLast() }  // a character cut in half by the clip
            return s + "… [clipped: \(n) bytes]"
        }

        func valueType() throws -> GGUFValueType {
            let raw = try r.u32()
            guard let t = GGUFValueType(rawValue: raw) else { throw ModelHeaderError.unknownValueType(raw) }
            return t
        }

        mutating func value(_ t: GGUFValueType, depth: Int) throws -> GGUFValue {
            switch t {
            case .uint8: return .uint8(try r.u8())
            case .int8: return .int8(Int8(bitPattern: try r.u8()))
            case .uint16: return .uint16(try r.u16())
            case .int16: return .int16(Int16(bitPattern: try r.u16()))
            case .uint32: return .uint32(try r.u32())
            case .int32: return .int32(Int32(bitPattern: try r.u32()))
            case .float32: return .float32(Float(bitPattern: try r.u32()))
            case .bool: return .bool(try r.u8() != 0)
            case .string: return .string(try string(clip: true))
            case .uint64: return .uint64(try r.u64())
            case .int64: return .int64(Int64(bitPattern: try r.u64()))
            case .float64: return .float64(Double(bitPattern: try r.u64()))
            case .array: return try array(depth: depth + 1)
            }
        }

        mutating func array(depth: Int) throws -> GGUFValue {
            guard depth <= Limits.maxArrayDepth else { throw ModelHeaderError.nestingTooDeep }
            let itemType = try valueType()
            let count = try r.u64()
            // Each item needs at least minSize bytes, so a count the file cannot hold is rejected before looping.
            guard count <= r.remaining / itemType.minSize else { throw ModelHeaderError.truncated(offset: r.size) }
            itemsVisited += count
            guard itemsVisited <= Limits.maxArrayItemsVisited else { throw ModelHeaderError.tooManyArrayItems }
            // Reserved before recursing, so nested arrays draw from what is left of the per-file budget.
            let kept = min(count, UInt64(Limits.maxArrayItemsKept), Limits.maxArrayItemsKeptPerFile - itemsKept)
            itemsKept += kept
            var items: [GGUFValue] = []
            for _ in 0..<kept { items.append(try value(itemType, depth: depth)) }
            let rest = count - kept
            if let size = itemType.fixedSize {
                try r.skip(rest * size)  // cannot overflow: rest * size <= remaining
            } else {
                for _ in 0..<rest { try skip(itemType, depth: depth) }
            }
            return .array(itemType: itemType, count: count, items: items)
        }

        /// Skips a string or array without storing it.
        mutating func skip(_ t: GGUFValueType, depth: Int) throws {
            if t == .string { try r.skip(try r.u64()); return }
            guard depth + 1 <= Limits.maxArrayDepth else { throw ModelHeaderError.nestingTooDeep }
            let itemType = try valueType()
            let count = try r.u64()
            guard count <= r.remaining / itemType.minSize else { throw ModelHeaderError.truncated(offset: r.size) }
            itemsVisited += count
            guard itemsVisited <= Limits.maxArrayItemsVisited else { throw ModelHeaderError.tooManyArrayItems }
            if let size = itemType.fixedSize { try r.skip(count * size) } else {
                for _ in 0..<count { try skip(itemType, depth: depth + 1) }
            }
        }
    }
}
