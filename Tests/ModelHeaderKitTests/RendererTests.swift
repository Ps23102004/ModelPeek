import Foundation
import Testing
@testable import ModelHeaderKit

@Suite struct RendererTests {
    static let evil = "<script>alert(1)</script>"

    static func hostileFixture() -> [UInt8] {
        GGUFBuilder.file(metadata: [
            ("general.architecture", .string("llama\"><img src=x onerror=alert(1)>")),
            ("general.name", .string(evil)),
            ("tokenizer.chat_template", .string("{{ x }}" + evil + "<link rel=stylesheet href=//evil>")),
            ("<script>key</script>", .array(itemType: .string, count: 2, items: [.string(evil), .string("<iframe>")])),
        ], tensors: [("w" + evil, [32], .f32)], withData: false)
    }

    @Test func hostileStringsAreEscaped() throws {
        let html = HTMLRenderer.render(try summary(Self.hostileFixture()))
        #expect(!html.contains("<script"))
        #expect(!html.contains("<img"))
        #expect(!html.contains("<link"))
        #expect(!html.contains("<iframe"))
        #expect(!html.contains("http"))
        #expect(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
        #expect(html.contains("&quot;&gt;&lt;img"))
    }

    @Test func chatTemplateInPreBlock() throws {
        let html = HTMLRenderer.render(try summary(SampleModels.gguf()))
        let escaped = HTMLRenderer.escape(SampleModels.chatTemplate)
        #expect(html.contains("<pre>\(escaped)</pre>"))
    }

    @Test func selfContainedPage() throws {
        for bytes in [SampleModels.gguf(), SampleModels.safetensors()] {
            let html = HTMLRenderer.render(try summary(bytes))
            #expect(html.hasPrefix("<!DOCTYPE html>"))
            #expect(html.contains("prefers-color-scheme: dark"))
            for banned in ["http", "<script", "<img", "<link", "src=", "url(", "@import"] {
                #expect(!html.contains(banned), "\(banned)")
            }
        }
    }

    @Test func showsKeyFacts() throws {
        let html = HTMLRenderer.render(try summary(SampleModels.gguf()))
        for fact in ["ModelPeek Demo Tiny", "llama", "Q4_K_M", "140 K", "4096", "Q6_K", "Chat template"] {
            #expect(html.contains(fact), "\(fact)")
        }
    }

    @Test func errorPageEscapes() {
        let html = HTMLRenderer.renderError(fileName: Self.evil + ".gguf", message: Self.evil)
        #expect(!html.contains("<script"))
        #expect(html.contains("could not read"))
    }

    @Test func escapeAllSpecialCharacters() {
        #expect(HTMLRenderer.escape(#"<a href="x">'&'</a>"#) == "&lt;a href=&quot;x&quot;&gt;&#39;&amp;&#39;&lt;/a&gt;")
    }

    @Test func countFormatting() {
        #expect(Format.count(999) == "999")
        #expect(Format.count(139_776) == "140 K")
        #expect(Format.count(7_241_732_096) == "7.24 B")
        #expect(Format.count(35_000_000_000) == "35.0 B")
    }

    @Test func jsonEncodes() throws {
        let data = try JSONEncoder().encode(try summary(SampleModels.gguf()))
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(obj?["parameterCount"] as? Int == 139_776)
        #expect(obj?["architecture"] as? String == "llama")
    }
}
