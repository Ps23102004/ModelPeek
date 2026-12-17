import Foundation

extension Format {
    /// C0 controls, DEL, C1 controls and bidi override/isolate marks: what no output may pass through raw.
    public static func isControlOrBidi(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x00...0x1F, 0x7F...0x9F, 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069: true
        default: false
        }
    }

    /// Makes a file-derived string safe to print to a terminal: C0 controls (including newline and tab), DEL,
    /// C1 controls and bidi override/isolate marks become visible escapes, so a crafted file cannot move the
    /// cursor, set the window title, write the clipboard or reorder the text around it.
    public static func terminalSafe(_ s: String) -> String {
        var out = ""
        for c in s.unicodeScalars {
            switch c.value {
            case 0x0A: out += "\\n"
            case 0x09: out += "\\t"
            case 0x0D: out += "\\r"
            case 0x1B: out += "\\e"
            case _ where !isControlOrBidi(c): out.unicodeScalars.append(c)
            case 0x00...0xFF: out += String(format: "\\x%02x", c.value)
            default: out += String(format: "\\u{%04x}", c.value)
            }
        }
        return out
    }
}

extension ModelSummary {
    /// Pretty-printed JSON for `modelpeek --json`. JSONEncoder escapes C0 controls; DEL, C1 and bidi marks
    /// (the rest of `Format.isControlOrBidi`) are escaped here the same way. They can only occur inside
    /// strings, so the result decodes to the same value.
    public func json() -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var out = ""
        for c in String(decoding: try! enc.encode(self), as: UTF8.self).unicodeScalars {
            if c != "\n", Format.isControlOrBidi(c) { out += String(format: "\\u%04X", c.value) } else { out.unicodeScalars.append(c) }
        }
        return out
    }
}

/// The CLI's default plain-text summary. Every string from the file goes through `Format.terminalSafe`;
/// the only raw newlines are the ones this renderer adds.
public enum TextRenderer {
    public static func render(_ s: ModelSummary) -> String {
        let safe = Format.terminalSafe
        func opt(_ n: UInt64?) -> String { n.map { "\($0)" } ?? "—" }
        let rows: [(String, String)] = [
            ("format", s.format + (s.formatVersion.map { " v\($0)" } ?? "")),
            ("architecture", s.architecture.map(safe) ?? "—"),
            ("parameters", "\(Format.count(s.parameterCount)) (\(s.parameterCount))"),
            ("quantization", (s.quantization.map(safe) ?? "—") + "  (avg \(Format.bits(s.averageBitsPerWeight)) bits/weight)"),
            ("file size", Format.bytes(s.fileSize)),
            ("context", opt(s.contextLength)),
            ("embedding", opt(s.embeddingLength)),
            ("layers", opt(s.layerCount)),
            ("vocab", opt(s.vocabSize)),
            ("tokenizer", s.tokenizerModel.map(safe) ?? "—"),
            ("tensors", "\(s.tensorCount)"),
        ]
        var out = safe(s.name ?? s.fileName ?? "") + "\n"
        out += rows.map { "  " + $0.0.padding(toLength: 14, withPad: " ", startingAt: 0) + $0.1 }.joined(separator: "\n")
        out += "\n\nTensor types\n"
        for t in s.typeHistogram {
            out += "  " + safe(t.type).padding(toLength: 10, withPad: " ", startingAt: 0)
                + (t.tensors == 1 ? "1 tensor" : "\(t.tensors) tensors").padding(toLength: 14, withPad: " ", startingAt: 0)
                + Format.count(t.parameters).padding(toLength: 10, withPad: " ", startingAt: 0)
                + Format.percent(t.share).padding(toLength: 8, withPad: " ", startingAt: 0)
                + "\(Format.bits(t.bitsPerWeight)) bits/weight\n"
        }
        if let tpl = s.chatTemplate {
            // Split on the file's newlines so the template stays readable; each line is sanitized and indented.
            out += "\nChat template\n"
            for line in tpl.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) { out += "  " + safe(String(line)) + "\n" }
        }
        if !s.metadata.isEmpty {
            out += "\nMetadata (\(s.metadata.count))\n"
            for m in s.metadata { out += "  \(safe(m.key)) [\(safe(m.type))] = \(safe(m.value))\n" }
        }
        return out
    }
}
