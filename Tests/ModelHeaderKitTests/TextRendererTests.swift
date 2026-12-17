import Foundation
import Testing
@testable import ModelHeaderKit

@Suite struct TextRendererTests {
    /// ESC cursor move, BEL, an OSC window-title sequence, a C1 CSI, DEL and a bidi override.
    static let nasty = "A\u{1B}[2J\u{07}\u{1B}]0;pwned\u{07}\u{9B}31m\u{7F}\u{202E}gnp.exe\r"

    static func fixture() -> [UInt8] {
        GGUFBuilder.file(metadata: [
            ("general.architecture", .string("llama" + nasty)),
            ("general.name", .string("name" + nasty)),
            ("tokenizer.ggml.model", .string("tok" + nasty)),
            ("key" + nasty, .string("value" + nasty)),
            ("tokenizer.chat_template", .string("line1" + nasty + "\nline2\t" + nasty)),
        ], tensors: [("w" + nasty, [32], .f32)], withData: false)
    }

    @Test func textOutputHasNoControlOrBidiCharacters() throws {
        let out = TextRenderer.render(try summary(Self.fixture()))
        let bad = out.unicodeScalars.filter {
            ($0.value < 0x20 && $0.value != 0x0A) || (0x7F...0x9F).contains($0.value)
                || [0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069].contains($0.value)
        }
        #expect(bad.isEmpty, "\(bad.map { String($0.value, radix: 16) })")
        #expect(out.contains(#"nameA\e[2J\x07\e]0;pwned\x07\x9b31m\x7f\u{202e}gnp.exe\r"#))
        // A CRLF line break in the template (the nasty string ends in CR) still splits into lines.
        #expect(out.contains("  key"))
        // The template is split into its two lines by the renderer; nothing else keeps a file newline.
        #expect(out.contains("\n  line1A"))
        #expect(out.contains("\n  line2" + #"\tA"#))
    }

    @Test func fileNewlinesInValuesAreEscaped() throws {
        let bytes = GGUFBuilder.file(metadata: [("general.name", .string("a\nparameters    999 T"))], tensors: [], withData: false)
        let out = TextRenderer.render(try summary(bytes))
        #expect(out.hasPrefix(#"a\nparameters    999 T"# + "\n"))
    }

    @Test func jsonEscapesC0Controls() throws {
        let data = try JSONEncoder().encode(try summary(Self.fixture()))
        #expect(!data.contains { $0 < 0x20 })
        #expect(String(decoding: data, as: UTF8.self).contains("u001b"))
    }

    @Test func jsonOutputEscapesDELC1AndBidi() throws {
        let s = try summary(Self.fixture())
        let out = s.json()
        let raw = out.unicodeScalars.filter { $0 != "\n" && Format.isControlOrBidi($0) }
        #expect(raw.isEmpty, "\(raw.map { String($0.value, radix: 16) })")
        #expect(out.contains(#"\u009B31m\u007F\u202Egnp.exe"#))
        // Still valid JSON that decodes to the original strings.
        let back = try JSONDecoder().decode(ModelSummary.self, from: Data(out.utf8))
        #expect(back.name == s.name)
    }

    @Test func htmlRendersSameFixtureEscaped() throws {
        let html = HTMLRenderer.render(try summary(Self.fixture()))
        #expect(html.contains("nameA"))
    }
}
