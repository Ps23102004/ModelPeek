import Foundation

/// Number formatting shared by the HTML renderer and the CLI.
public enum Format {
    /// 139776 -> "139.8 K", 7_241_732_096 -> "7.24 B"
    public static func count(_ n: UInt64) -> String {
        let units: [(Double, String)] = [(1e12, "T"), (1e9, "B"), (1e6, "M"), (1e3, "K")]
        for (scale, unit) in units where Double(n) >= scale {
            let v = Double(n) / scale
            return String(format: v >= 100 ? "%.0f %@" : v >= 10 ? "%.1f %@" : "%.2f %@", v, unit)
        }
        return "\(n)"
    }

    public static func bytes(_ n: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: n), countStyle: .file)
    }

    public static func bits(_ b: Double?) -> String { b.map { String(format: "%.2f", $0) } ?? "—" }

    public static func percent(_ share: Double) -> String { String(format: "%.1f%%", share * 100) }
}

/// Renders a summary as one self-contained HTML page: inline CSS, no script, no remote resources.
/// Every string that came from the file goes through `escape`.
public enum HTMLRenderer {
    public static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.utf8.count)
        for c in s.unicodeScalars {
            switch c {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.unicodeScalars.append(c)
            }
        }
        return out
    }

    public static func render(_ s: ModelSummary) -> String {
        let title = s.name ?? s.fileName ?? "Model"
        let subtitle = [s.format + (s.formatVersion.map { " v\($0)" } ?? ""), s.architecture, s.quantization]
            .compactMap { $0 }.joined(separator: " · ")
        func opt(_ n: UInt64?) -> String { n.map { "\($0)" } ?? "—" }
        let facts: [(String, String)] = [
            ("Parameters", Format.count(s.parameterCount)),
            ("File size", Format.bytes(s.fileSize)),
            ("Bits per weight", Format.bits(s.averageBitsPerWeight)),
            ("Tensors", "\(s.tensorCount)"),
            ("Context length", opt(s.contextLength)),
            ("Embedding size", opt(s.embeddingLength)),
            ("Layers", opt(s.layerCount)),
            ("Vocab size", opt(s.vocabSize)),
            ("Tokenizer", s.tokenizerModel ?? "—"),
        ]
        var h = head(title)
        h += "<header><h1>\(escape(title))</h1><p class=\"sub\">\(escape(subtitle))</p>"
        if let f = s.fileName, f != title { h += "<p class=\"file\">\(escape(f))</p>" }
        h += "</header>\n<section class=\"facts\">"
        for (k, v) in facts { h += "<div><span>\(k)</span><b>\(escape(v))</b></div>" }
        h += "</section>\n<h2>Tensor types</h2>\n<table><tr><th>Type</th><th>Tensors</th><th>Parameters</th><th>Bits/weight</th><th>Share</th></tr>"
        for t in s.typeHistogram {
            h += "<tr><td>\(escape(t.type))</td><td>\(t.tensors)</td><td>\(Format.count(t.parameters))</td><td>\(Format.bits(t.bitsPerWeight))</td>"
            h += "<td class=\"share\"><i style=\"width:\(String(format: "%.1f", t.share * 100))%\"></i>\(Format.percent(t.share))</td></tr>"
        }
        h += "</table>\n"
        if let tpl = s.chatTemplate {
            h += "<h2>Chat template</h2>\n<pre>\(escape(tpl))</pre>\n"
        }
        if !s.metadata.isEmpty {
            h += "<h2>Metadata (\(s.metadata.count))</h2>\n<table class=\"meta\"><tr><th>Key</th><th>Type</th><th>Value</th></tr>"
            for m in s.metadata { h += "<tr><td>\(escape(m.key))</td><td>\(escape(m.type))</td><td>\(escape(m.value))</td></tr>" }
            h += "</table>\n"
        }
        h += "<footer>Read from the file header only. Tensor data was not loaded.</footer>\n</body></html>\n"
        return h
    }

    public static func renderError(fileName: String, message: String) -> String {
        head(fileName) + "<header><h1>\(escape(fileName))</h1><p class=\"sub\">ModelPeek could not read this file</p></header>\n"
            + "<p class=\"error\">\(escape(message))</p>\n</body></html>\n"
    }

    private static func head(_ title: String) -> String {
        """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><meta name="color-scheme" content="light dark">
        <title>\(escape(title))</title>
        <style>
        :root { --bg: #ffffff; --fg: #1d1d1f; --muted: #6e6e73; --line: #e5e5ea; --card: #f5f5f7; --accent: #0a84ff; }
        @media (prefers-color-scheme: dark) {
          :root { --bg: #1e1e1e; --fg: #f5f5f7; --muted: #a1a1a6; --line: #3a3a3c; --card: #2c2c2e; --accent: #409cff; }
        }
        body { margin: 0; padding: 24px 28px; background: var(--bg); color: var(--fg);
               font: 13px -apple-system, system-ui, sans-serif; }
        h1 { font-size: 22px; margin: 0 0 4px; word-break: break-word; }
        h2 { font-size: 14px; margin: 24px 0 8px; color: var(--muted); text-transform: uppercase; letter-spacing: .04em; }
        .sub { margin: 0; color: var(--muted); font-size: 14px; }
        .file { margin: 2px 0 0; color: var(--muted); font-family: ui-monospace, Menlo, monospace; font-size: 12px; }
        .facts { display: grid; grid-template-columns: repeat(auto-fill, minmax(150px, 1fr)); gap: 8px; margin-top: 18px; }
        .facts div { background: var(--card); border-radius: 8px; padding: 10px 12px; }
        .facts span { display: block; color: var(--muted); font-size: 11px; }
        .facts b { font-size: 16px; font-weight: 600; word-break: break-word; }
        table { border-collapse: collapse; width: 100%; }
        th, td { text-align: left; padding: 5px 8px; border-bottom: 1px solid var(--line); vertical-align: top; }
        th { color: var(--muted); font-weight: 500; }
        td.share { position: relative; min-width: 120px; }
        td.share i { position: absolute; left: 0; top: 3px; bottom: 3px; background: var(--accent); opacity: .22; border-radius: 3px; }
        .meta td { font-family: ui-monospace, Menlo, monospace; font-size: 11px; word-break: break-all; }
        .meta td:first-child, .meta td:nth-child(2) { white-space: nowrap; word-break: normal; }
        pre { background: var(--card); border-radius: 8px; padding: 12px; max-height: 320px; overflow: auto;
              white-space: pre-wrap; word-break: break-word; font: 11px ui-monospace, Menlo, monospace; }
        .error { background: var(--card); border-radius: 8px; padding: 12px; }
        footer { margin-top: 24px; color: var(--muted); font-size: 11px; }
        </style></head><body>

        """
    }
}
