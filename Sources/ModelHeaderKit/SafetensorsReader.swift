import Foundation

public enum SafetensorsDType {
    /// Bits per element for the dtypes in the safetensors spec; nil for unknown names.
    public static func bits(_ dtype: String) -> Int? {
        switch dtype {
        case "F64", "I64", "U64": 64
        case "F32", "I32", "U32": 32
        case "F16", "BF16", "I16", "U16": 16
        case "F8_E4M3", "F8_E5M2", "F8_E8M0", "E8M0", "I8", "U8", "BOOL": 8
        case "F6_E2M3", "F6_E3M2": 6
        case "F4": 4
        default: nil
        }
    }
}

public struct SafetensorsTensor: Sendable, Equatable {
    public var name: String
    public var dtype: String
    public var shape: [UInt64]
    public var dataOffsets: [UInt64]
}

public struct SafetensorsFile: Sendable {
    public var headerSize: UInt64
    public var metadata: [String: String]
    /// Sorted by name.
    public var tensors: [SafetensorsTensor]
}

/// Parses the 8-byte length and the JSON header. Never reads tensor data.
public enum SafetensorsReader {
    public static func read(_ r: ByteReader) throws -> SafetensorsFile {
        let n = try r.u64()
        guard n <= Limits.maxSafetensorsHeader else { throw ModelHeaderError.headerTooLarge(n) }
        // One copy of the header (throws truncated if n is larger than the file), parsed in place. JSONSerialization
        // rejects invalid UTF-8 itself, so the encoding is only checked to name the error.
        let raw = try r.data(n)
        let json: Any
        do { json = try JSONSerialization.jsonObject(with: raw) } catch {
            throw ModelHeaderError.invalidHeader(String(data: raw, encoding: .utf8) == nil ? "not valid UTF-8" : "not valid JSON")
        }
        guard let top = json as? [String: Any] else { throw ModelHeaderError.invalidHeader("top level is not an object") }
        guard UInt64(top.count) <= Limits.maxTensorCount + 1 else { throw ModelHeaderError.tooManyTensors(UInt64(top.count)) }

        var metadata: [String: String] = [:]
        var tensors: [SafetensorsTensor] = []
        for (key, value) in top {
            if key == "__metadata__" {
                guard let m = value as? [String: Any] else { throw ModelHeaderError.invalidHeader("__metadata__ is not an object") }
                for (k, v) in m {
                    guard let s = v as? String else { throw ModelHeaderError.invalidHeader("__metadata__ value for \(k) is not a string") }
                    metadata[k] = s
                }
                continue
            }
            guard let t = value as? [String: Any], let dtype = t["dtype"] as? String,
                  let shape = uints(t["shape"]), let offsets = uints(t["data_offsets"]), offsets.count == 2
            else { throw ModelHeaderError.invalidHeader("tensor \(key) needs dtype, shape and data_offsets") }
            tensors.append(SafetensorsTensor(name: key, dtype: dtype, shape: shape, dataOffsets: offsets))
        }
        return SafetensorsFile(headerSize: n, metadata: metadata, tensors: tensors.sorted { $0.name < $1.name })
    }

    /// A JSON array of non-negative integers, or nil.
    private static func uints(_ v: Any?) -> [UInt64]? {
        guard let a = v as? [Any] else { return nil }
        var out: [UInt64] = []
        for x in a {
            guard let n = x as? NSNumber, CFGetTypeID(n) == CFNumberGetTypeID(), !CFNumberIsFloatType(n),
                  n.int64Value >= 0 else { return nil }
            out.append(UInt64(n.int64Value))
        }
        return out
    }
}
