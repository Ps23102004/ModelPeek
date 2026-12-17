import Foundation

public struct TypeShare: Codable, Sendable, Equatable {
    public var type: String
    public var tensors: Int
    public var parameters: UInt64
    /// Fraction of all parameters, 0...1.
    public var share: Double
    public var bitsPerWeight: Double?
}

public struct MetadataEntry: Codable, Sendable, Equatable {
    public var key: String
    public var type: String
    public var value: String
}

/// Everything ModelPeek shows about a model file, built from its header only.
public struct ModelSummary: Codable, Sendable {
    public var format: String
    public var formatVersion: UInt32?
    public var fileName: String?
    public var fileSize: UInt64
    public var name: String?
    public var architecture: String?
    public var parameterCount: UInt64
    public var tensorCount: Int
    public var typeHistogram: [TypeShare]
    public var averageBitsPerWeight: Double?
    public var contextLength: UInt64?
    public var embeddingLength: UInt64?
    public var layerCount: UInt64?
    public var vocabSize: UInt64?
    public var tokenizerModel: String?
    public var quantization: String?
    public var chatTemplate: String?
    public var metadata: [MetadataEntry]

    /// Longest metadata value shown in the raw list; the full chat template has its own field.
    public static let maxDisplayValue = 512

    /// Opens the file read-only and parses only its header.
    public static func load(contentsOf url: URL) throws -> ModelSummary {
        let handle: FileHandle
        do { handle = try FileHandle(forReadingFrom: url) } catch { throw ModelHeaderError.io(error.localizedDescription) }
        defer { try? handle.close() }
        return try read(try ByteReader(fileHandle: handle), fileName: url.lastPathComponent)
    }

    /// Detects the format from the first bytes: GGUF magic, or a safetensors length followed by `{`.
    public static func read(_ r: ByteReader, fileName: String? = nil) throws -> ModelSummary {
        let head = try r.bytes(min(9, r.size))
        try r.seek(to: 0)
        if head.starts(with: Array("GGUF".utf8)) {
            return try ModelSummary(gguf: GGUFReader.read(r), fileSize: r.size, fileName: fileName)
        }
        if head.count == 9, head[8] == UInt8(ascii: "{") {
            return try ModelSummary(safetensors: SafetensorsReader.read(r), fileSize: r.size, fileName: fileName)
        }
        throw ModelHeaderError.unknownFormat
    }

    public init(gguf f: GGUFFile, fileSize: UInt64, fileName: String? = nil) throws {
        let arch = f["general.architecture"]?.string
        let (hist, total, avg) = try Self.histogram(f.tensors.map {
            (GGMLType.name($0.type), $0.dims, GGMLType(rawValue: $0.type)?.bitsPerWeight)
        })
        func archInt(_ k: String) -> UInt64? { arch.flatMap { f["\($0).\(k)"]?.integer } }
        var vocab: UInt64? = nil
        if case .array(_, let count, _) = f["tokenizer.ggml.tokens"] { vocab = count }

        format = "GGUF"
        formatVersion = f.version
        self.fileName = fileName
        self.fileSize = fileSize
        name = f["general.name"]?.string
        architecture = arch
        parameterCount = total
        tensorCount = f.tensors.count
        typeHistogram = hist
        averageBitsPerWeight = avg
        contextLength = archInt("context_length")
        embeddingLength = archInt("embedding_length")
        layerCount = archInt("block_count")
        vocabSize = vocab ?? archInt("vocab_size")
        tokenizerModel = f["tokenizer.ggml.model"]?.string
        quantization = f["general.file_type"]?.integer.flatMap(Self.fileTypeName) ?? hist.first?.type
        chatTemplate = f["tokenizer.chat_template"]?.string
        metadata = f.metadata.map { kv in
            let type = if case .array(let t, _, _) = kv.value { "array<\(t.name)>" } else { kv.value.type.name }
            return MetadataEntry(key: kv.key, type: type, value: Self.clip(kv.value.display))
        }
    }

    public init(safetensors f: SafetensorsFile, fileSize: UInt64, fileName: String? = nil) throws {
        let (hist, total, avg) = try Self.histogram(f.tensors.map { ($0.dtype, $0.shape, SafetensorsDType.bits($0.dtype).map(Double.init)) })
        format = "safetensors"
        formatVersion = nil
        self.fileName = fileName
        self.fileSize = fileSize
        name = f.metadata["name"]
        architecture = f.metadata["architecture"]
        parameterCount = total
        tensorCount = f.tensors.count
        typeHistogram = hist
        averageBitsPerWeight = avg
        quantization = hist.first?.type
        metadata = f.metadata.sorted { $0.key < $1.key }.map { MetadataEntry(key: $0.key, type: "string", value: Self.clip($0.value)) }
    }

    /// Parameter count per type, sorted by parameters (descending). Throws on 64-bit overflow.
    static func histogram(_ tensors: [(type: String, dims: [UInt64], bits: Double?)]) throws
        -> ([TypeShare], UInt64, Double?) {
        var byType: [String: (count: Int, params: UInt64, bits: Double?)] = [:]
        var total: UInt64 = 0
        for t in tensors {
            var n: UInt64 = 1
            for d in t.dims {
                let (p, o) = n.multipliedReportingOverflow(by: d)
                guard !o else { throw ModelHeaderError.countOverflow }
                n = p
            }
            let (s, o) = total.addingReportingOverflow(n)
            guard !o else { throw ModelHeaderError.countOverflow }
            total = s
            let e = byType[t.type] ?? (0, 0, t.bits)
            byType[t.type] = (e.count + 1, e.params + n, e.bits)
        }
        let shares = byType.map { k, v in
            TypeShare(type: k, tensors: v.count, parameters: v.params,
                      share: total == 0 ? 0 : Double(v.params) / Double(total), bitsPerWeight: v.bits)
        }.sorted { ($0.parameters, $1.type) > ($1.parameters, $0.type) }
        let known = shares.filter { $0.bitsPerWeight != nil }
        let knownParams = known.reduce(0.0) { $0 + Double($1.parameters) }
        let avg = knownParams > 0 ? known.reduce(0.0) { $0 + Double($1.parameters) * $1.bitsPerWeight! } / knownParams : nil
        return (shares, total, avg)
    }

    static func clip(_ s: String) -> String {
        s.count > maxDisplayValue ? String(s.prefix(maxDisplayValue)) + "…" : s
    }

    /// `general.file_type` (`enum llama_ftype` in llama.h) to its usual label.
    public static func fileTypeName(_ id: UInt64) -> String? {
        let names: [UInt64: String] = [
            0: "F32", 1: "F16", 2: "Q4_0", 3: "Q4_1", 7: "Q8_0", 8: "Q5_0", 9: "Q5_1", 10: "Q2_K",
            11: "Q3_K_S", 12: "Q3_K_M", 13: "Q3_K_L", 14: "Q4_K_S", 15: "Q4_K_M", 16: "Q5_K_S", 17: "Q5_K_M",
            18: "Q6_K", 19: "IQ2_XXS", 20: "IQ2_XS", 21: "Q2_K_S", 22: "IQ3_XS", 23: "IQ3_XXS", 24: "IQ1_S",
            25: "IQ4_NL", 26: "IQ3_S", 27: "IQ3_M", 28: "IQ2_S", 29: "IQ2_M", 30: "IQ4_XS", 31: "IQ1_M",
            32: "BF16", 36: "TQ1_0", 37: "TQ2_0", 38: "MXFP4_MOE", 39: "NVFP4", 40: "Q1_0", 41: "Q2_0", 42: "F8_E4M3",
        ]
        return names[id]
    }
}
