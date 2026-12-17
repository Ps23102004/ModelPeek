import Foundation
import Testing
@testable import ModelHeaderKit

@Suite struct SafetensorsTests {
    static let tensors: [(name: String, dtype: String, shape: [Int])] = [
        ("model.embed_tokens.weight", "BF16", [1000, 64]),
        ("model.layers.0.mlp.up_proj.weight", "F16", [128, 64]),
        ("model.norm.weight", "F32", [64]),
    ]
    static let meta = ["format": "pt", "note": "fixture"]

    func read(_ bytes: [UInt8]) throws -> SafetensorsFile { try SafetensorsReader.read(ByteReader(bytes: bytes)) }

    @Test func metadataAndTensorsExact() throws {
        let f = try read(SafetensorsBuilder.file(tensors: Self.tensors, metadata: Self.meta))
        #expect(f.metadata == Self.meta)
        #expect(f.tensors == [
            SafetensorsTensor(name: "model.embed_tokens.weight", dtype: "BF16", shape: [1000, 64], dataOffsets: [0, 128_000]),
            SafetensorsTensor(name: "model.layers.0.mlp.up_proj.weight", dtype: "F16", shape: [128, 64], dataOffsets: [128_000, 144_384]),
            SafetensorsTensor(name: "model.norm.weight", dtype: "F32", shape: [64], dataOffsets: [144_384, 144_640]),
        ])
    }

    @Test func trailingSpacePaddingAccepted() throws {
        let plain = SafetensorsBuilder.file(tensors: Self.tensors, metadata: Self.meta, withData: false)
        let padded = SafetensorsBuilder.file(tensors: Self.tensors, metadata: Self.meta, padding: 7, withData: false)
        let f = try read(padded)
        #expect(f.headerSize == UInt64(plain.count - 8 + 7))
        #expect(f.tensors == (try read(plain)).tensors)
    }

    @Test func summaryExact() throws {
        let s = try summary(SafetensorsBuilder.file(tensors: Self.tensors, metadata: Self.meta))
        #expect(s.format == "safetensors")
        #expect(s.parameterCount == 64_000 + 8_192 + 64)
        #expect(s.tensorCount == 3)
        #expect(s.typeHistogram.map(\.type) == ["BF16", "F16", "F32"])
        #expect(s.typeHistogram.map(\.parameters) == [64_000, 8_192, 64])
        #expect(s.quantization == "BF16")
        let avg: Double = (72_192.0 * 16 + 64.0 * 32) / 72_256.0
        #expect(s.averageBitsPerWeight == avg)
        #expect(s.metadata == [MetadataEntry(key: "format", type: "string", value: "pt"),
                               MetadataEntry(key: "note", type: "string", value: "fixture")])
    }

    @Test func noMetadataBlock() throws {
        let f = try read(SafetensorsBuilder.file(tensors: [("x", "U8", [3])]))
        #expect(f.metadata.isEmpty)
        #expect(f.tensors.count == 1)
    }

    @Test func emptyHeaderObject() throws {
        let f = try read(SafetensorsBuilder.file(rawHeader: Array("{}".utf8)))
        #expect(f.tensors.isEmpty)
    }

    @Test func scalarTensorHasOneElement() throws {
        let s = try summary(SafetensorsBuilder.file(tensors: [("s", "F32", [])]))
        #expect(s.parameterCount == 1)
    }

    @Test func unknownDTypeKeptButNoBits() throws {
        let s = try summary(SafetensorsBuilder.file(rawHeader: Array(#"{"a":{"dtype":"X9","shape":[2],"data_offsets":[0,2]}}"#.utf8)))
        #expect(s.typeHistogram.first?.type == "X9")
        #expect(s.typeHistogram.first?.bitsPerWeight == nil)
        #expect(s.averageBitsPerWeight == nil)
    }

    @Test func sampleModelFromDisk() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mp-test-\(UUID()).safetensors")
        try Data(SampleModels.safetensors()).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let s = try ModelSummary.load(contentsOf: url)
        #expect(s.format == "safetensors")
        #expect(s.parameterCount == 512 + 256 + 16)
    }
}
