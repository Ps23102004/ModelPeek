import SwiftUI

/// The host app only exists to carry the Quick Look extension and the file type declarations.
@main
struct ModelPeekApp: App {
    var body: some Scene {
        Window("ModelPeek", id: "main") {
            VStack(alignment: .leading, spacing: 12) {
                Text("ModelPeek").font(.largeTitle.bold())
                Text("Quick Look previews for .gguf and .safetensors model files.")
                Text("""
                1. Keep this app in ~/Applications (or /Applications) and open it once.
                2. In System Settings > General > Login Items & Extensions > Quick Look, make sure ModelPeek is on.
                3. In Finder, select a .gguf or .safetensors file and press Space.
                """)
                Text("Only the file header is read. Nothing is sent anywhere. You can quit this app; the preview keeps working.")
                    .foregroundStyle(.secondary)
            }
            .padding(24)
            .frame(width: 520, alignment: .leading)
        }
        .windowResizability(.contentSize)
    }
}
