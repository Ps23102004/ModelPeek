import Testing
@testable import ModelHeaderKit

@Test func builderWritesGGUFMagic() {
    #expect(Array(SampleModels.gguf().prefix(4)) == Array("GGUF".utf8))
}
