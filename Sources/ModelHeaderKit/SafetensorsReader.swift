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
