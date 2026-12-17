import Foundation

/// Errors for every way a header can be malformed. Parsing never traps on file content.
public enum ModelHeaderError: Error, Equatable, CustomStringConvertible {
    case unknownFormat
    case badMagic
    case unsupportedVersion(UInt32)
    case bigEndian
    case truncated(offset: UInt64)
    case stringTooLong(UInt64)
    case stringBudgetExceeded
    case tooManyMetadata(UInt64)
    case tooManyTensors(UInt64)
    case tooManyArrayItems
    case nestingTooDeep
    case unknownValueType(UInt32)
    case tooManyDims(UInt32)
    case countOverflow
    case headerTooLarge(UInt64)
    case invalidHeader(String)
    case io(String)

    public var description: String {
        switch self {
        case .unknownFormat: "not a GGUF or safetensors file"
        case .badMagic: "bad GGUF magic"
        case .unsupportedVersion(let v): "unsupported GGUF version \(v) (only v2 and v3 are supported)"
        case .bigEndian: "big-endian GGUF files are not supported"
        case .truncated(let o): "file is truncated or a length field points past the end (at byte \(o))"
        case .stringTooLong(let n): "key or tensor name length \(n) exceeds the limit of \(Limits.maxStringLength) bytes"
        case .stringBudgetExceeded: "metadata strings exceed \(Limits.maxTotalStringBytes) bytes in total"
        case .tooManyMetadata(let n): "metadata count \(n) exceeds the limit of \(Limits.maxMetadataCount)"
        case .tooManyTensors(let n): "tensor count \(n) exceeds the limit of \(Limits.maxTensorCount)"
        case .tooManyArrayItems: "arrays hold more than \(Limits.maxArrayItemsVisited) items in total"
        case .nestingTooDeep: "arrays nested deeper than \(Limits.maxArrayDepth) levels"
        case .unknownValueType(let t): "unknown GGUF value type \(t)"
        case .tooManyDims(let n): "tensor has \(n) dimensions (max \(Limits.maxTensorDims))"
        case .countOverflow: "tensor shape overflows a 64-bit element count"
        case .headerTooLarge(let n): "safetensors header of \(n) bytes exceeds the limit of \(Limits.maxSafetensorsHeader)"
        case .invalidHeader(let why): "invalid safetensors header: \(why)"
        case .io(let why): "read error: \(why)"
        }
    }
}

/// Bounded, buffered, little-endian reader over a file handle or in-memory bytes.
/// Every read checks the requested size against the bytes left before touching memory.
public final class ByteReader {
    public let size: UInt64
    public private(set) var offset: UInt64 = 0
    private let fetch: (UInt64, Int) throws -> Data
    /// Bytes read from the underlying source so far (tests use it to check nothing is read twice).
    private(set) var bytesFetched: UInt64 = 0
    private var buffer: [UInt8] = []
    private var bufferStart: UInt64 = 0
    private static let chunk = 64 * 1024

    public var remaining: UInt64 { size - offset }

    public init(bytes: [UInt8]) {
        size = UInt64(bytes.count)
        fetch = { off, n in Data(bytes[Int(off)..<Int(off) + n]) }
    }

    public init(data: Data) {
        size = UInt64(data.count)
        fetch = { off, n in data.subdata(in: Int(off)..<Int(off) + n) }
    }

    /// Reads lazily from the handle; only the ranges the parser asks for are read.
    public init(fileHandle: FileHandle) throws {
        do { size = try fileHandle.seekToEnd() } catch { throw ModelHeaderError.io(error.localizedDescription) }
        fetch = { off, n in
            do {
                try fileHandle.seek(toOffset: off)
                let d = try fileHandle.read(upToCount: n) ?? Data()
                guard d.count == n else { throw ModelHeaderError.truncated(offset: off + UInt64(d.count)) }
                return d
            } catch let e as ModelHeaderError { throw e } catch { throw ModelHeaderError.io(error.localizedDescription) }
        }
    }

    /// Returns exactly n bytes or throws `truncated`; n is validated before any allocation.
    public func bytes(_ n: UInt64) throws -> [UInt8] {
        guard n <= remaining else { throw ModelHeaderError.truncated(offset: size) }
        if n >= UInt64(Self.chunk), !buffered(n) { return [UInt8](try data(n)) }
        let start = try advance(n)
        return Array(buffer[start..<start + Int(n)])
    }

    /// Exactly n bytes as `Data`, read straight from the source (no buffering, no extra copy); for large blocks.
    public func data(_ n: UInt64) throws -> Data {
        guard n <= remaining else { throw ModelHeaderError.truncated(offset: size) }
        let out = try load(offset, Int(n))
        offset += n
        return out
    }

    private func load(_ off: UInt64, _ n: Int) throws -> Data {
        bytesFetched += UInt64(n)
        return try fetch(off, n)
    }

    private func buffered(_ n: UInt64) -> Bool { offset >= bufferStart && offset + n <= bufferStart + UInt64(buffer.count) }

    /// For n below the chunk size: makes [offset, offset + n) buffered, moves past it and returns its buffer index.
    private func advance(_ n: UInt64) throws -> Int {
        guard n <= remaining else { throw ModelHeaderError.truncated(offset: size) }
        if !buffered(n) {
            bufferStart = offset
            buffer = [UInt8](try load(offset, Int(min(UInt64(Self.chunk), remaining))))
        }
        let start = Int(offset - bufferStart)
        offset += n
        return start
    }

    public func seek(to position: UInt64) throws {
        guard position <= size else { throw ModelHeaderError.truncated(offset: size) }
        offset = position
    }

    public func skip(_ n: UInt64) throws {
        guard n <= remaining else { throw ModelHeaderError.truncated(offset: size) }
        offset += n
    }

    public func u8() throws -> UInt8 { buffer[try advance(1)] }
    public func u16() throws -> UInt16 { UInt16(truncatingIfNeeded: try le(2)) }
    public func u32() throws -> UInt32 { UInt32(truncatingIfNeeded: try le(4)) }
    public func u64() throws -> UInt64 { try le(8) }

    private func le(_ n: UInt64) throws -> UInt64 {
        // Straight from the buffer: integer reads run once per array item, so they must not allocate.
        let start = try advance(n)
        var v: UInt64 = 0
        for i in (start..<start + Int(n)).reversed() { v = v << 8 | UInt64(buffer[i]) }
        return v
    }
}
