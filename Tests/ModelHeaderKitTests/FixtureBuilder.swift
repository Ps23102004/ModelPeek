import Foundation
@testable import ModelHeaderKit

/// Test fixtures built in memory.
enum Fixtures {
    /// One key per GGUF value type, a nested array, a 100,000-entry string array and 5 tensors of mixed types.
    static let allTypesMetadata: [(String, GGUFValue)] = [
        ("general.architecture", .string("testarch")),
        ("general.name", .string("All Types")),
        ("t.uint8", .uint8(200)),
        ("t.int8", .int8(-100)),
        ("t.uint16", .uint16(60_000)),
        ("t.int16", .int16(-30_000)),
        ("t.uint32", .uint32(4_000_000_000)),
        ("t.int32", .int32(-2_000_000_000)),
        ("t.float32", .float32(1.5)),
        ("t.bool", .bool(true)),
        ("t.string", .string("héllo ✓")),
        ("t.uint64", .uint64(UInt64.max)),
        ("t.int64", .int64(Int64.min)),
        ("t.float64", .float64(-2.25)),
        ("t.array.int32", .array(itemType: .int32, count: 3, items: [.int32(1), .int32(-2), .int32(3)])),
        ("t.array.nested", .array(itemType: .array, count: 2, items: [
            .array(itemType: .uint8, count: 2, items: [.uint8(1), .uint8(2)]),
            .array(itemType: .string, count: 1, items: [.string("inner")]),
        ])),
        ("testarch.context_length", .uint32(8192)),
        ("testarch.embedding_length", .uint64(512)),
        ("testarch.block_count", .uint32(2)),
        ("tokenizer.ggml.model", .string("gpt2")),
        ("tokenizer.ggml.tokens", .array(itemType: .string, count: 100_000, items: (0..<100_000).map { .string("t\($0)") })),
        ("general.file_type", .uint32(15)),
        ("tokenizer.chat_template", .string("{{ messages }}")),
    ]

    static let allTypesTensors: [(name: String, dims: [UInt64], type: GGMLType)] = [
        ("token_embd.weight", [512, 1000], .q4_K),     // 512,000
        ("blk.0.attn_q.weight", [512, 512], .q8_0),    // 262,144
        ("blk.0.ffn_up.weight", [512, 256], .q4_K),    // 131,072
        ("blk.0.attn_norm.weight", [512], .f32),       // 512
        ("output.weight", [512, 1000], .q6_K),         // 512,000
    ]

    static func allTypes(withData: Bool = false) -> [UInt8] {
        GGUFBuilder.file(metadata: allTypesMetadata, tensors: allTypesTensors, withData: withData)
    }

    static func small() -> [UInt8] {
        GGUFBuilder.file(metadata: [("general.architecture", .string("llama")),
                                    ("a", .array(itemType: .string, count: 2, items: [.string("x"), .string("y")]))],
                         tensors: [("w", [4, 2], .f16)], withData: false)
    }
}

func gguf(_ bytes: [UInt8]) throws -> GGUFFile { try GGUFReader.read(ByteReader(bytes: bytes)) }
func summary(_ bytes: [UInt8]) throws -> ModelSummary { try ModelSummary.read(ByteReader(bytes: bytes)) }
