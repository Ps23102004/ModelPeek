import Foundation
import ModelHeaderKit

let usage = """
usage: modelpeek <file.gguf|file.safetensors> [--json | --html]
       modelpeek make-fixture <out.gguf|out.safetensors>
"""

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data("modelpeek: \(message)\n".utf8))
    exit(code)
}

func text(_ s: ModelSummary) -> String {
    func opt(_ n: UInt64?) -> String { n.map { "\($0)" } ?? "—" }
    var rows: [(String, String)] = [
        ("format", s.format + (s.formatVersion.map { " v\($0)" } ?? "")),
        ("architecture", s.architecture ?? "—"),
        ("parameters", "\(Format.count(s.parameterCount)) (\(s.parameterCount))"),
        ("quantization", (s.quantization ?? "—") + "  (avg \(Format.bits(s.averageBitsPerWeight)) bits/weight)"),
        ("file size", Format.bytes(s.fileSize)),
        ("context", opt(s.contextLength)),
        ("embedding", opt(s.embeddingLength)),
        ("layers", opt(s.layerCount)),
        ("vocab", opt(s.vocabSize)),
        ("tokenizer", s.tokenizerModel ?? "—"),
        ("tensors", "\(s.tensorCount)"),
    ]
    var out = rows.map { "  " + $0.0.padding(toLength: 14, withPad: " ", startingAt: 0) + $0.1 }.joined(separator: "\n")
    out += "\n\nTensor types\n"
    for t in s.typeHistogram {
        out += "  " + t.type.padding(toLength: 10, withPad: " ", startingAt: 0)
            + (t.tensors == 1 ? "1 tensor" : "\(t.tensors) tensors").padding(toLength: 14, withPad: " ", startingAt: 0)
            + Format.count(t.parameters).padding(toLength: 10, withPad: " ", startingAt: 0)
            + Format.percent(t.share).padding(toLength: 8, withPad: " ", startingAt: 0)
            + "\(Format.bits(t.bitsPerWeight)) bits/weight\n"
    }
    if let tpl = s.chatTemplate { out += "\nChat template\n" + tpl.split(separator: "\n", omittingEmptySubsequences: false).map { "  " + $0 }.joined(separator: "\n") + "\n" }
    if !s.metadata.isEmpty {
        out += "\nMetadata (\(s.metadata.count))\n"
        for m in s.metadata { out += "  \(m.key) [\(m.type)] = \(m.value.replacingOccurrences(of: "\n", with: "\\n"))\n" }
    }
    return out
}

var args = Array(CommandLine.arguments.dropFirst())
guard let first = args.first, !["-h", "--help"].contains(first) else { print(usage); exit(args.isEmpty ? 2 : 0) }

if first == "make-fixture" {
    guard args.count == 2 else { fail("make-fixture needs one output path\n\(usage)", code: 2) }
    let url = URL(fileURLWithPath: args[1])
    let bytes: [UInt8]
    switch url.pathExtension.lowercased() {
    case "gguf": bytes = SampleModels.gguf()
    case "safetensors": bytes = SampleModels.safetensors()
    default: fail("make-fixture output must end in .gguf or .safetensors", code: 2)
    }
    do { try Data(bytes).write(to: url, options: .atomic) } catch { fail("\(url.path): \(error.localizedDescription)") }
    print("wrote \(url.path) (\(bytes.count) bytes)")
    exit(0)
}

let flags = Set(args.dropFirst())
guard flags.isSubset(of: ["--json", "--html"]), flags.count <= 1 else { fail("unknown or conflicting options\n\(usage)", code: 2) }
let url = URL(fileURLWithPath: first)
let summary: ModelSummary
do { summary = try ModelSummary.load(contentsOf: url) } catch { fail("\(url.lastPathComponent): \(error)") }

if flags.contains("--json") {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    print(String(decoding: try! enc.encode(summary), as: UTF8.self))
} else if flags.contains("--html") {
    print(HTMLRenderer.render(summary), terminator: "")
} else {
    print((summary.name ?? summary.fileName ?? "") + "\n" + text(summary), terminator: "")
}
