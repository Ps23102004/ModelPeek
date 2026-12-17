import Foundation

/// Writes GGUF and safetensors bytes in memory. Used by the tests, by `modelpeek make-fixture`
/// and by the README demo, so no real model file is ever needed.
public struct GGUFBuilder {
    public private(set) var bytes: [UInt8] = []

    public init() {}

    public mutating func raw(_ b: [UInt8]) { bytes += b }
    public mutating func u8(_ v: UInt8) { bytes.append(v) }
    public mutating func u16(_ v: UInt16) { le(UInt64(v), 2) }
    public mutating func u32(_ v: UInt32) { le(UInt64(v), 4) }
    public mutating func u64(_ v: UInt64) { le(v, 8) }
    public mutating func string(_ s: String) { u64(UInt64(s.utf8.count)); bytes += Array(s.utf8) }

    public mutating func header(version: UInt32 = 3, tensorCount: UInt64, kvCount: UInt64) {
        raw(Array("GGUF".utf8)); u32(version); u64(tensorCount); u64(kvCount)
    }

    public mutating func kv(_ key: String, _ value: GGUFValue) {
        string(key); u32(value.type.rawValue); payload(value)
    }

    public mutating func tensor(_ t: GGUFTensorInfo) {
        string(t.name); u32(UInt32(t.dims.count)); t.dims.forEach { u64($0) }; u32(t.type); u64(t.offset)
    }

    /// Writes a value without its type tag. Arrays are written with all of `items` (`count` is ignored).
    public mutating func payload(_ v: GGUFValue) {
        switch v {
        case .uint8(let x): u8(x)
        case .int8(let x): u8(UInt8(bitPattern: x))
        case .uint16(let x): u16(x)
        case .int16(let x): u16(UInt16(bitPattern: x))
        case .uint32(let x): u32(x)
        case .int32(let x): u32(UInt32(bitPattern: x))
        case .float32(let x): u32(x.bitPattern)
        case .bool(let x): u8(x ? 1 : 0)
        case .string(let s): string(s)
        case .uint64(let x): u64(x)
        case .int64(let x): u64(UInt64(bitPattern: x))
        case .float64(let x): u64(x.bitPattern)
        case .array(let t, _, let items): u32(t.rawValue); u64(UInt64(items.count)); items.forEach { payload($0) }
        }
    }

    /// A complete file: header, metadata, tensor infos and, if `withData`, an aligned zero-filled data section.
    public static func file(metadata: [(String, GGUFValue)], tensors: [(name: String, dims: [UInt64], type: GGMLType)],
                            version: UInt32 = 3, withData: Bool = true) -> [UInt8] {
        var b = GGUFBuilder()
        b.header(version: version, tensorCount: UInt64(tensors.count), kvCount: UInt64(metadata.count))
        metadata.forEach { b.kv($0.0, $0.1) }
        var offset: UInt64 = 0
        var sizes: [UInt64] = []
        for t in tensors {
            let n = t.dims.reduce(1, *)
            let size = n / UInt64(t.type.blockSize) * UInt64(t.type.typeSize)
            b.tensor(GGUFTensorInfo(name: t.name, dims: t.dims, type: t.type.rawValue, offset: offset))
            sizes.append(size)
            offset += (size + 31) / 32 * 32
        }
        guard withData else { return b.bytes }
        b.raw([UInt8](repeating: 0, count: (32 - b.bytes.count % 32) % 32))
        b.raw([UInt8](repeating: 0, count: Int(offset)))
        return b.bytes
    }

    private mutating func le(_ v: UInt64, _ n: Int) { for i in 0..<n { bytes.append(UInt8(truncatingIfNeeded: v >> (8 * i))) } }
}

public enum SafetensorsBuilder {
    /// A complete file. `padding` appends that many spaces to the JSON header (allowed by the format).
    public static func file(tensors: [(name: String, dtype: String, shape: [Int])], metadata: [String: String]? = nil,
                            padding: Int = 0, withData: Bool = true) -> [UInt8] {
        var header: [String: Any] = [:]
        if let metadata { header["__metadata__"] = metadata }
        var offset = 0
        for t in tensors {
            let size = t.shape.reduce(1, *) * max(1, (SafetensorsDType.bits(t.dtype) ?? 8) / 8)
            header[t.name] = ["dtype": t.dtype, "shape": t.shape, "data_offsets": [offset, offset + size]] as [String: Any]
            offset += size
        }
        let json = try! JSONSerialization.data(withJSONObject: header, options: [.sortedKeys])
        return file(rawHeader: [UInt8](json) + [UInt8](repeating: 0x20, count: padding), dataSize: withData ? offset : 0)
    }

    /// A file with an arbitrary header, for malformed-input tests.
    public static func file(rawHeader: [UInt8], dataSize: Int = 0) -> [UInt8] {
        var b = GGUFBuilder()
        b.u64(UInt64(rawHeader.count))
        b.raw(rawHeader)
        b.raw([UInt8](repeating: 0, count: dataSize))
        return b.bytes
    }
}

/// The sample files written by `modelpeek make-fixture`.
public enum SampleModels {
    public static let chatTemplate = """
    {% for message in messages %}<|{{ message['role'] }}|>
    {{ message['content'] }}<|end|>
    {% endfor %}{% if add_generation_prompt %}<|assistant|>
    {% endif %}
    """

    public static func gguf() -> [UInt8] {
        let tokens = ["<unk>", "<s>", "</s>"] + (0..<29).map { "tok\($0)" }
        return GGUFBuilder.file(metadata: [
            ("general.architecture", .string("llama")),
            ("general.name", .string("ModelPeek Demo Tiny")),
            ("general.file_type", .uint32(15)),
            ("general.alignment", .uint32(32)),
            ("llama.context_length", .uint32(4096)),
            ("llama.embedding_length", .uint32(256)),
            ("llama.block_count", .uint32(1)),
            ("llama.attention.head_count", .uint32(4)),
            ("llama.rope.freq_base", .float32(10000)),
            ("tokenizer.ggml.model", .string("llama")),
            ("tokenizer.ggml.tokens", .array(itemType: .string, count: UInt64(tokens.count), items: tokens.map { .string($0) })),
            ("tokenizer.ggml.bos_token_id", .uint32(1)),
            ("tokenizer.ggml.eos_token_id", .uint32(2)),
            ("tokenizer.chat_template", .string(chatTemplate)),
        ], tensors: [
            ("token_embd.weight", [256, 32], .q4_K),
            ("blk.0.attn_norm.weight", [256], .f32),
            ("blk.0.attn_q.weight", [256, 256], .q4_K),
            ("blk.0.ffn_down.weight", [256, 256], .q6_K),
            ("output_norm.weight", [256], .f32),
        ])
    }

    public static func safetensors() -> [UInt8] {
        SafetensorsBuilder.file(tensors: [
            ("model.embed_tokens.weight", "BF16", [32, 16]),
            ("model.layers.0.self_attn.q_proj.weight", "BF16", [16, 16]),
            ("model.norm.weight", "F32", [16]),
        ], metadata: ["format": "pt"])
    }
}
