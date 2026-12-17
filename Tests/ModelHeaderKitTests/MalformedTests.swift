import Foundation
import Testing
@testable import ModelHeaderKit

/// Hostile and broken inputs: each must give a typed error (or a partial result) quickly, never a crash.
@Suite struct MalformedTests {
    /// Runs `parse` and checks it throws `expected` within one second.
    func rejects(_ expected: ModelHeaderError, _ sourceLocation: SourceLocation = #_sourceLocation,
                 _ parse: () throws -> Any) {
        let start = ContinuousClock.now
        #expect(throws: expected, sourceLocation: sourceLocation) { _ = try parse() }
        #expect(ContinuousClock.now - start < .seconds(1), sourceLocation: sourceLocation)
    }

    func header(version: UInt32 = 3, tensors: UInt64 = 0, kvs: UInt64) -> GGUFBuilder {
        var b = GGUFBuilder(); b.header(version: version, tensorCount: tensors, kvCount: kvs); return b
    }

    @Test func badMagic() {
        var bytes = Fixtures.small(); bytes[0] = UInt8(ascii: "X")
        rejects(.badMagic) { try gguf(bytes) }
        rejects(.unknownFormat) { try summary(bytes) }
    }

    @Test func emptyFile() {
        rejects(.unknownFormat) { try summary([]) }
    }

    @Test func version1Unsupported() {
        rejects(.unsupportedVersion(1)) { try gguf(header(version: 1, kvs: 0).bytes) }
    }

    @Test func futureVersionUnsupported() {
        rejects(.unsupportedVersion(4)) { try gguf(header(version: 4, kvs: 0).bytes) }
    }

    @Test func bigEndianUnsupported() {
        rejects(.bigEndian) { try gguf(header(version: UInt32(3).byteSwapped, kvs: 0).bytes) }
    }

    @Test func ggufTruncatedAtEveryOffset() {
        let full = Fixtures.small()
        #expect((try? gguf(full)) != nil)
        for n in 0..<full.count {
            rejects(.truncated(offset: UInt64(n))) { try gguf(Array(full.prefix(n))) }
        }
    }

    @Test func safetensorsTruncatedAtEveryOffset() {
        let full = SafetensorsBuilder.file(tensors: [("w", "F16", [2, 2])], metadata: ["a": "b"], withData: false)
        #expect((try? SafetensorsReader.read(ByteReader(bytes: full))) != nil)
        for n in 0..<full.count {
            rejects(.truncated(offset: UInt64(n))) { try SafetensorsReader.read(ByteReader(bytes: Array(full.prefix(n)))) }
            #expect(throws: ModelHeaderError.self) { try summary(Array(full.prefix(n))) }
        }
    }

    @Test func stringLengthMax() {
        var b = header(kvs: 1); b.u64(UInt64.max)
        rejects(.stringTooLong(UInt64.max)) { try gguf(b.bytes) }
    }

    @Test func stringLengthJustOverLimit() {
        var b = header(kvs: 1); b.u64(Limits.maxStringLength + 1)
        rejects(.stringTooLong(Limits.maxStringLength + 1)) { try gguf(b.bytes) }
    }

    @Test func longValueStringIsClippedNotFatal() throws {
        // A value over the limit (e.g. a tokenizer JSON embedded as one string) is clipped and marked; the rest still parses.
        let max = Int(Limits.maxStringLength), n = max + 10
        var b = header(kvs: 2)
        b.string("tokenizer.huggingface.json"); b.u32(GGUFValueType.string.rawValue)
        // An "é" straddles the cut, so the kept bytes end in half a character, which is dropped.
        b.u64(UInt64(n)); b.raw([UInt8](repeating: UInt8(ascii: "x"), count: max - 1) + [0xC3, 0xA9] + [UInt8](repeating: 0x79, count: 9))
        b.string("after"); b.u32(GGUFValueType.uint32.rawValue); b.u32(7)
        let f = try gguf(b.bytes)
        let s = try #require(f.metadata[0].value.string)
        #expect(s == String(repeating: "x", count: max - 1) + "… [clipped: \(n) bytes]")
        #expect(f["after"] == .uint32(7))
        // A length past the end of the file is still a structural error.
        var c = header(kvs: 1); c.string("k"); c.u32(GGUFValueType.string.rawValue); c.u64(UInt64.max)
        rejects(.truncated(offset: UInt64(c.bytes.count))) { try gguf(c.bytes) }
    }

    @Test func stringLengthPastEndOfFile() {
        var b = header(kvs: 1); b.u64(100); b.raw(Array("short".utf8))
        rejects(.truncated(offset: UInt64(b.bytes.count))) { try gguf(b.bytes) }
    }

    @Test func arrayCountMax() {
        for itemType in GGUFValueType.allCases {
            var b = header(kvs: 1); b.string("a"); b.u32(GGUFValueType.array.rawValue); b.u32(itemType.rawValue); b.u64(UInt64.max)
            rejects(.truncated(offset: UInt64(b.bytes.count))) { try gguf(b.bytes) }
        }
    }

    @Test func tensorCountMax() {
        rejects(.tooManyTensors(UInt64.max)) { try gguf(header(tensors: UInt64.max, kvs: 0).bytes) }
        rejects(.tooManyTensors(Limits.maxTensorCount + 1)) { try gguf(header(tensors: Limits.maxTensorCount + 1, kvs: 0).bytes) }
    }

    @Test func metadataCountOverLimit() {
        rejects(.tooManyMetadata(UInt64.max)) { try gguf(header(kvs: UInt64.max).bytes) }
        rejects(.tooManyMetadata(Limits.maxMetadataCount + 1)) { try gguf(header(kvs: Limits.maxMetadataCount + 1).bytes) }
    }

    @Test func dimsProductOverflows() {
        var b = header(tensors: 1, kvs: 0)
        b.tensor(GGUFTensorInfo(name: "w", dims: [UInt64(1) << 40, UInt64(1) << 40], type: 0, offset: 0))
        #expect((try? gguf(b.bytes)) != nil)  // the reader keeps the raw dims
        rejects(.countOverflow) { try summary(b.bytes) }
    }

    @Test func parameterSumOverflows() {
        var b = header(tensors: 2, kvs: 0)
        b.tensor(GGUFTensorInfo(name: "a", dims: [UInt64.max], type: 0, offset: 0))
        b.tensor(GGUFTensorInfo(name: "b", dims: [2], type: 0, offset: 0))
        rejects(.countOverflow) { try summary(b.bytes) }
    }

    @Test func tooManyDims() {
        var b = header(tensors: 1, kvs: 0); b.string("w"); b.u32(UInt32.max)
        rejects(.tooManyDims(UInt32.max)) { try gguf(b.bytes) }
    }

    @Test func unknownValueType() {
        var b = header(kvs: 1); b.string("k"); b.u32(13); b.u64(0)
        rejects(.unknownValueType(13)) { try gguf(b.bytes) }
    }

    @Test func arraysNestedTooDeep() {
        var b = header(kvs: 1); b.string("k"); b.u32(GGUFValueType.array.rawValue)
        for _ in 0..<(Limits.maxArrayDepth + 1) { b.u32(GGUFValueType.array.rawValue); b.u64(1) }
        b.raw([UInt8](repeating: 0, count: 64))
        rejects(.nestingTooDeep) { try gguf(b.bytes) }
    }

    @Test func skippedArraysNestedTooDeep() {
        // The deep nesting sits beyond the kept items, so it is reached through the skip path.
        var b = header(kvs: 1); b.string("k"); b.u32(GGUFValueType.array.rawValue)
        b.u32(GGUFValueType.array.rawValue); b.u64(UInt64(Limits.maxArrayItemsKept + 1))
        for _ in 0..<Limits.maxArrayItemsKept { b.u32(GGUFValueType.uint8.rawValue); b.u64(0) }
        for _ in 0..<(Limits.maxArrayDepth + 1) { b.u32(GGUFValueType.array.rawValue); b.u64(1) }
        b.raw([UInt8](repeating: 0, count: 64))
        rejects(.nestingTooDeep) { try gguf(b.bytes) }
    }

    @Test func totalArrayItemsOverLimit() {
        let n = Limits.maxArrayItemsVisited + 1
        var b = header(kvs: 1); b.string("k"); b.u32(GGUFValueType.array.rawValue); b.u32(GGUFValueType.uint8.rawValue); b.u64(n)
        b.raw([UInt8](repeating: 0, count: Int(n)))
        rejects(.tooManyArrayItems) { try gguf(b.bytes) }
    }

    @Test func keptItemsBudgetIsPerFile() throws {
        // 8-wide arrays nested 5 deep: a per-array limit alone would keep 8 + 64 + 512 + 4,096 + 32,768 values.
        func tree(_ d: Int) -> GGUFValue {
            d == 0 ? .array(itemType: .uint8, count: 8, items: (0..<8).map { .uint8(UInt8($0)) })
                : .array(itemType: .array, count: 8, items: (0..<8).map { _ in tree(d - 1) })
        }
        func kept(_ v: GGUFValue) -> UInt64 {
            guard case .array(_, _, let items) = v else { return 0 }
            return items.reduce(UInt64(items.count)) { $0 + kept($1) }
        }
        let f = try gguf(GGUFBuilder.file(metadata: [("k", tree(4)), ("after", .uint32(7))], tensors: [], withData: false))
        #expect(kept(f.metadata[0].value) <= Limits.maxArrayItemsKeptPerFile)
        #expect(f["after"] == .uint32(7))  // the values past the budget were skipped, not lost track of
        guard case .array(_, let count, let items) = f.metadata[0].value else { Issue.record("not an array"); return }
        #expect(count == 8 && items.count == 8)
    }

    @Test func skippedStringsAreCheap() throws {
        // Worst case per byte for the visit limit: empty strings, 8 bytes each, every one a loop iteration.
        let n = 1_000_000
        var b = header(kvs: 1); b.string("k"); b.u32(GGUFValueType.array.rawValue); b.u32(GGUFValueType.string.rawValue); b.u64(UInt64(n))
        b.raw([UInt8](repeating: 0, count: 8 * n))
        let start = ContinuousClock.now
        let f = try gguf(b.bytes)
        let elapsed = ContinuousClock.now - start
        guard case .array(_, let count, _) = f.metadata[0].value else { Issue.record("not an array"); return }
        #expect(count == UInt64(n))
        #expect(elapsed < .seconds(2))  // debug build; a release build takes a few tens of milliseconds
    }

    @Test func stringBudgetExceeded() {
        let per = Int(Limits.maxStringLength)
        let count = Int(Limits.maxTotalStringBytes) / per + 1
        var b = header(kvs: UInt64(count))
        let big = String(repeating: "x", count: per - 2)
        for i in 0..<count { b.string(String(format: "%02d", i % 100)); b.u32(GGUFValueType.string.rawValue); b.string(big) }
        rejects(.stringBudgetExceeded) { try gguf(b.bytes) }
    }

    @Test func invalidUTF8InGGUFStringIsReplaced() throws {
        var b = header(kvs: 1); b.u64(3); b.raw([0x61, 0xFF, 0x62]); b.u32(GGUFValueType.bool.rawValue); b.u8(1)
        let f = try gguf(b.bytes)
        #expect(f.metadata.first?.key == "a\u{FFFD}b")
    }

    @Test func safetensorsLengthLargerThanFile() {
        var b = GGUFBuilder(); b.u64(1_000); b.raw(Array("{}".utf8))
        rejects(.truncated(offset: 10)) { try summary(b.bytes) }
    }

    @Test func safetensorsLengthOverLimit() {
        var b = GGUFBuilder(); b.u64(UInt64.max); b.raw(Array("{}".utf8))
        rejects(.headerTooLarge(UInt64.max)) { try summary(b.bytes) }
        var c = GGUFBuilder(); c.u64(Limits.maxSafetensorsHeader + 1); c.raw(Array("{}".utf8))
        rejects(.headerTooLarge(Limits.maxSafetensorsHeader + 1)) { try summary(c.bytes) }
    }

    @Test func safetensorsHeaderCapIsPreviewSized() {
        // Pinned: above 16 MiB the length alone is rejected, before the header is read or parsed.
        var b = GGUFBuilder(); b.u64((16 << 20) + 1); b.raw(Array("{}".utf8))
        rejects(.headerTooLarge((16 << 20) + 1)) { try summary(b.bytes) }
    }

    @Test func safetensorsMultiMegabyteHeaderReadOnce() throws {
        // 40,000 tensors, a header of about 4 MB: parsed in time, and fetched from the source exactly once.
        let tensors = (0..<40_000).map { (name: "model.layers.\($0 / 64).experts.\($0 % 64).w", dtype: "BF16", shape: [64, 32]) }
        let bytes = SafetensorsBuilder.file(tensors: tensors, withData: false)
        let r = ByteReader(bytes: bytes)
        let start = ContinuousClock.now
        let f = try SafetensorsReader.read(r)
        #expect(ContinuousClock.now - start < .seconds(2))
        #expect(f.tensors.count == 40_000)
        #expect(f.headerSize > 3_000_000)
        #expect(r.bytesFetched <= f.headerSize + 64 * 1024)  // first 64 KiB chunk + one read of the header
    }

    @Test func safetensorsInvalidJSON() {
        rejects(.invalidHeader("not valid JSON")) { try summary(SafetensorsBuilder.file(rawHeader: Array(#"{"a": [1, 2"#.utf8))) }
    }

    @Test func safetensorsInvalidUTF8() {
        rejects(.invalidHeader("not valid UTF-8")) { try summary(SafetensorsBuilder.file(rawHeader: [0x7B, 0x22, 0xC3, 0x28, 0x22, 0x7D])) }
        // Well-formed JSON apart from the bad byte sequence inside a string value.
        rejects(.invalidHeader("not valid UTF-8")) { try summary(SafetensorsBuilder.file(rawHeader: Array(#"{"a":""#.utf8) + [0xC3, 0x28] + Array(#""}"#.utf8))) }
    }

    @Test func safetensorsWrongShapes() {
        for header in [#"{"a":{"dtype":"F32","shape":[-1],"data_offsets":[0,4]}}"#,
                       #"{"a":{"dtype":"F32","shape":[1.5],"data_offsets":[0,4]}}"#,
                       #"{"a":{"dtype":"F32","shape":[true],"data_offsets":[0,4]}}"#,
                       #"{"a":{"dtype":"F32","shape":"2","data_offsets":[0,4]}}"#,
                       #"{"a":{"dtype":7,"shape":[1],"data_offsets":[0,4]}}"#,
                       #"{"a":{"dtype":"F32","shape":[1],"data_offsets":[0]}}"#,
                       #"{"a":5}"#, #"{"__metadata__":{"k":1}}"#, #"{"__metadata__":[]}"#, "[1]"] {
            #expect(throws: ModelHeaderError.self, "\(header)") { try summary(SafetensorsBuilder.file(rawHeader: Array(header.utf8))) }
        }
    }

    @Test func safetensorsShapeOverflow() {
        let h = #"{"a":{"dtype":"F32","shape":[9223372036854775807,4],"data_offsets":[0,4]}}"#
        rejects(.countOverflow) { try summary(SafetensorsBuilder.file(rawHeader: Array(h.utf8))) }
    }

    @Test func safetensorsDeeplyNestedJSON() {
        let h = "{\"a\":" + String(repeating: "[", count: 100_000) + String(repeating: "]", count: 100_000) + "}"
        #expect(throws: ModelHeaderError.self) { try summary(SafetensorsBuilder.file(rawHeader: Array(h.utf8))) }
    }

    @Test func randomBytesNeverCrash() {
        var rng = SplitMix64(seed: 42)
        for i in 0..<2_000 {
            var bytes = (0..<Int(rng.next() % 256)).map { _ in UInt8(truncatingIfNeeded: rng.next()) }
            if i % 2 == 0, bytes.count >= 4 { bytes.replaceSubrange(0..<4, with: Array("GGUF".utf8)) }
            _ = try? summary(bytes)
        }
    }

    @Test func mutatedFixturesNeverCrash() {
        var rng = SplitMix64(seed: 7)
        let bases = [Fixtures.small(), SampleModels.gguf(), SampleModels.safetensors()]
        let start = ContinuousClock.now
        for i in 0..<3_000 {
            var bytes = bases[i % bases.count]
            for _ in 0..<(1 + rng.next() % 4) {
                bytes[Int(rng.next() % UInt64(min(bytes.count, 600)))] = UInt8(truncatingIfNeeded: rng.next())
            }
            _ = try? summary(bytes)
        }
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func memoryStaysSmall() {
        // Every lying length is checked before allocating, so parsing these must not grow the process.
        for itemType in GGUFValueType.allCases {
            var b = header(kvs: 1); b.string("a"); b.u32(GGUFValueType.array.rawValue); b.u32(itemType.rawValue); b.u64(UInt64.max >> 4)
            _ = try? gguf(b.bytes)
        }
        var s = header(kvs: 1); s.u64(Limits.maxStringLength); _ = try? gguf(s.bytes)
        _ = try? gguf(header(tensors: Limits.maxTensorCount, kvs: 0).bytes)
        _ = try? gguf(header(kvs: Limits.maxMetadataCount).bytes)
        var st = GGUFBuilder(); st.u64(Limits.maxSafetensorsHeader); st.raw(Array("{}".utf8)); _ = try? summary(st.bytes)
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        #expect(usage.ru_maxrss < 512 << 20, "peak RSS \(usage.ru_maxrss) bytes")
    }
}

struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
