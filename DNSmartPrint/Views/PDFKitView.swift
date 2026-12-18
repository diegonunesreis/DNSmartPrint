import SwiftUI
import PDFKit

struct PDFKitView: View {
    let document: PDFDocument
    let pageIndex: Int

    var body: some View {
        Group {
            if let pageImage {
                Image(nsImage: pageImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }
        }
    }

    var pageImage: NSImage? {
        guard let page = document.page(at: pageIndex) else { return nil }
        let bounds = page.bounds(for: .mediaBox)
        let ratio = max(0.01, bounds.width / max(1, bounds.height))
        let size = ratio >= 1 ? NSSize(width: 3000, height: 3000 / ratio) : NSSize(width: 3000 * ratio, height: 3000)
        return page.thumbnail(of: size, for: .mediaBox)
    }
}
