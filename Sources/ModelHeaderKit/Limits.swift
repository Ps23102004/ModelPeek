/// Hard limits applied while parsing untrusted headers. Every length or count read from a file is
/// checked against one of these, and against the bytes actually left in the file, before it is used.
public enum Limits {
    /// Longest single string kept from a GGUF file (keys, values, tensor names). Chat templates are far below this.
    public static let maxStringLength: UInt64 = 1 << 20
    /// Total bytes of strings kept from one GGUF file.
    public static let maxTotalStringBytes: UInt64 = 64 << 20
    /// Array items kept per array; the rest are counted and skipped (e.g. a 150,000-entry token list).
    public static let maxArrayItemsKept = 8
    /// Array items visited (kept or skipped) in one file, so a hostile file cannot make us loop for minutes.
    public static let maxArrayItemsVisited: UInt64 = 20_000_000
    /// Nesting depth of arrays inside arrays.
    public static let maxArrayDepth = 8
    /// Metadata key/value pairs in one GGUF file.
    public static let maxMetadataCount: UInt64 = 4_096
    /// Tensors in one file (GGUF or safetensors).
    public static let maxTensorCount: UInt64 = 200_000
    /// Dimensions per GGUF tensor (ggml's GGML_MAX_DIMS).
    public static let maxTensorDims: UInt32 = 4
    /// Size of a safetensors JSON header (the reference implementation uses the same 100 MB cap).
    public static let maxSafetensorsHeader: UInt64 = 100_000_000
}
