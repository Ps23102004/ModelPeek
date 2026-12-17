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
do { summary = try ModelSummary.load(contentsOf: url) } catch { fail(Format.terminalSafe("\(url.lastPathComponent): \(error)")) }

if flags.contains("--json") {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    print(String(decoding: try! enc.encode(summary), as: UTF8.self))
} else if flags.contains("--html") {
    print(HTMLRenderer.render(summary), terminator: "")
} else {
    print(TextRenderer.render(summary), terminator: "")
}
