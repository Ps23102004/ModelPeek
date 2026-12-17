/// Hard limits applied while parsing untrusted headers. Every length or count read from a file is
/// checked against one of these, and against the bytes actually left in the file, before it is used.
public enum Limits {
    /// Longest GGUF key or tensor name (longer is an error), and the bytes kept of a longer value string, which is
    /// clipped and marked instead. Chat templates are far below this.
    public static let maxStringLength: UInt64 = 1 << 20
    /// Total bytes of strings kept from one GGUF file.
    public static let maxTotalStringBytes: UInt64 = 64 << 20
    /// Array items kept per array; the rest are counted and skipped (e.g. a 150,000-entry token list).
    public static let maxArrayItemsKept = 8
    /// Array items kept in one file, nested items included. Without it, 8-wide arrays nested 8 deep would keep
    /// 8 + 8² + … + 8⁸ ≈ 19 M values. 1,024 still shows the first 8 items of 128 top-level arrays.
    public static let maxArrayItemsKeptPerFile: UInt64 = 1_024
    /// Array items visited (kept or skipped) in one file, so a hostile file cannot make us loop for long. By estimate
    /// a real header holds about 1.3 M (tokens, scores, types and merges of a 262 K vocab); 4 M empty strings
    /// take about 0.1 s of CPU in a release build.
    public static let maxArrayItemsVisited: UInt64 = 4_000_000
    /// Nesting depth of arrays inside arrays.
    public static let maxArrayDepth = 8
    /// Metadata key/value pairs in one GGUF file.
    public static let maxMetadataCount: UInt64 = 4_096
    /// Tensors in one file (GGUF or safetensors).
    public static let maxTensorCount: UInt64 = 200_000
    /// Dimensions per GGUF tensor (ggml's GGML_MAX_DIMS).
    public static let maxTensorDims: UInt32 = 4
    /// Size of a safetensors JSON header. The header is held once and parsed into a Foundation object graph, which
    /// costs several times its size (a 16 MB header of 150 K tensors peaks near 110 MB in the CLI), so this is a preview-sized
    /// cap, well below the reference loader's 100 MB. At about 100 bytes per tensor it still fits about 150,000 tensors.
    public static let maxSafetensorsHeader: UInt64 = 16 << 20
}
