import Foundation
import Testing
@testable import ModelHeaderKit

@Suite struct GGUFTests {
    let file: GGUFFile
    init() throws { file = try gguf(Fixtures.allTypes()) }

    @Test func headerFields() {
        #expect(file.version == 3)
        #expect(file.metadata.count == Fixtures.allTypesMetadata.count)
        #expect(file.tensors.count == 5)
    }

    @Test func everyScalarTypeRoundTrips() {
        for (key, value) in Fixtures.allTypesMetadata where value.type != .array {
            #expect(file[key] == value, "\(key)")
        }
        #expect(Set(file.metadata.map(\.value.type)) == Set(GGUFValueType.allCases))
    }

    @Test func metadataOrderIsPreserved() {
        #expect(file.metadata.map(\.key) == Fixtures.allTypesMetadata.map(\.0))
    }

    @Test func smallArrayKeptWhole() {
        #expect(file["t.array.int32"] == .array(itemType: .int32, count: 3, items: [.int32(1), .int32(-2), .int32(3)]))
    }

    @Test func nestedArrayRoundTrips() {
        #expect(file["t.array.nested"] == Fixtures.allTypesMetadata.first { $0.0 == "t.array.nested" }!.1)
    }

    @Test func hugeStringArrayIsCountedNotStored() {
        guard case .array(let t, let count, let items) = file["tokenizer.ggml.tokens"] else { Issue.record("missing"); return }
        #expect(t == .string)
        #expect(count == 100_000)
        #expect(items.count == Limits.maxArrayItemsKept)
        #expect(items.first == .string("t0"))
        #expect(items.last == .string("t7"))
    }

    @Test func tensorInfos() {
        #expect(file.tensors[0] == GGUFTensorInfo(name: "token_embd.weight", dims: [512, 1000], type: 12, offset: 0))
        #expect(file.tensors[3].dims == [512])
        #expect(file.tensors.map(\.type) == [12, 8, 12, 0, 14])
        // offsets follow the 32-byte aligned sizes: 512000/256*144 = 288000
        #expect(file.tensors[1].offset == 288_000)
    }

    @Test func parameterCountIsExact() throws {
        let s = try summary(Fixtures.allTypes())
        #expect(s.parameterCount == 512_000 + 262_144 + 131_072 + 512 + 512_000)
        #expect(s.tensorCount == 5)
    }

    @Test func histogramIsExact() throws {
        let s = try summary(Fixtures.allTypes())
        let total = 1_417_728.0
        #expect(s.typeHistogram.map(\.type) == ["Q4_K", "Q6_K", "Q8_0", "F32"])
        #expect(s.typeHistogram.map(\.tensors) == [2, 1, 1, 1])
        #expect(s.typeHistogram.map(\.parameters) == [643_072, 512_000, 262_144, 512])
        #expect(s.typeHistogram[0].share == 643_072 / total)
        #expect(s.typeHistogram.map(\.bitsPerWeight) == [4.5, 6.5625, 8.5, 32])
        let avg = (643_072 * 4.5 + 512_000 * 6.5625 + 262_144 * 8.5 + 512 * 32) / total
        #expect(abs(s.averageBitsPerWeight! - avg) < 1e-12)
    }

    @Test func summaryFields() throws {
        let s = try summary(Fixtures.allTypes())
        #expect(s.format == "GGUF")
        #expect(s.formatVersion == 3)
        #expect(s.name == "All Types")
        #expect(s.architecture == "testarch")
        #expect(s.contextLength == 8192)
        #expect(s.embeddingLength == 512)
        #expect(s.layerCount == 2)
        #expect(s.vocabSize == 100_000)
        #expect(s.tokenizerModel == "gpt2")
        #expect(s.quantization == "Q4_K_M")
        #expect(s.chatTemplate == "{{ messages }}")
        #expect(s.metadata.first { $0.key == "tokenizer.ggml.tokens" }?.type == "array<string>")
    }

    @Test func version2IsAccepted() throws {
        let f = try gguf(GGUFBuilder.file(metadata: [("k", .uint8(1))], tensors: [], version: 2))
        #expect(f.version == 2)
        #expect(f["k"] == .uint8(1))
    }

    @Test func sampleModelReadsFromDisk() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mp-test-\(UUID()).gguf")
        try Data(SampleModels.gguf()).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let s = try ModelSummary.load(contentsOf: url)
        #expect(s.fileName == url.lastPathComponent)
        #expect(s.fileSize == UInt64(SampleModels.gguf().count))
        #expect(s.architecture == "llama")
        #expect(s.parameterCount == 8192 + 256 + 65_536 + 65_536 + 256)
        #expect(s.vocabSize == 32)
        #expect(s.chatTemplate == SampleModels.chatTemplate)
    }

    @Test func unknownTensorTypeIsNamedAndExcludedFromAverage() throws {
        var b = GGUFBuilder()
        b.header(tensorCount: 2, kvCount: 0)
        b.tensor(GGUFTensorInfo(name: "a", dims: [10], type: 99, offset: 0))
        b.tensor(GGUFTensorInfo(name: "b", dims: [10], type: 1, offset: 64))
        let s = try summary(b.bytes)
        #expect(s.typeHistogram.map(\.type).sorted() == ["F16", "type 99"])
        #expect(s.averageBitsPerWeight == 16)
    }

    @Test func fileTypeTable() {
        #expect(ModelSummary.fileTypeName(15) == "Q4_K_M")
        #expect(ModelSummary.fileTypeName(23) == "IQ3_XXS")
        #expect(ModelSummary.fileTypeName(32) == "BF16")
        #expect(ModelSummary.fileTypeName(4) == nil)
    }

    @Test func bitsPerWeightTable() {
        #expect(GGMLType.q4_0.bitsPerWeight == 4.5)
        #expect(GGMLType.q6_K.bitsPerWeight == 6.5625)
        #expect(GGMLType.iq3_xxs.bitsPerWeight == 3.0625)
        #expect(GGMLType.iq4_xs.bitsPerWeight == 4.25)
        #expect(GGMLType.bf16.bitsPerWeight == 16)
        #expect(GGMLType.mxfp4.bitsPerWeight == 4.25)
    }
}
