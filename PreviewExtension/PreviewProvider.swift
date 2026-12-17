import Foundation
import ModelHeaderKit
import QuickLookUI
import UniformTypeIdentifiers

/// Data-based Quick Look preview: parse the header with ModelHeaderKit and return HTML.
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let url = request.fileURL
        return QLPreviewReply(dataOfContentType: .html, contentSize: CGSize(width: 760, height: 860)) { reply in
            let html: String
            do {
                let summary = try ModelSummary.load(contentsOf: url)
                reply.title = summary.name ?? url.lastPathComponent
                html = HTMLRenderer.render(summary)
            } catch {
                html = HTMLRenderer.renderError(fileName: url.lastPathComponent, message: "\(error)")
            }
            return Data(html.utf8)
        }
    }
}
