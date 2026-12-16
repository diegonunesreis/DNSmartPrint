#if SWIFT_PACKAGE
@testable import DNSmartPrint
#endif
import XCTest
import PDFKit
import CoreGraphics
final class PDFLayoutTests: XCTestCase {
    func testRenderedPDFUsesRequestedPhysicalPageSize() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("source.pdf")
        let output = folder.appendingPathComponent("output.pdf")
        try makeFixturePDF(at: source)

        try PDFLayoutService().render(sourceURL: source, outputURL: output, paperWidthMM: 80, paperHeightMM: 25, scalePercent: 100)

        let rendered = try XCTUnwrap(PDFDocument(url: output)?.page(at: 0))
        let bounds = rendered.bounds(for: .mediaBox)
        XCTAssertEqual(bounds.width, 80 * 72 / 25.4, accuracy: 0.1)
        XCTAssertEqual(bounds.height, 25 * 72 / 25.4, accuracy: 0.1)
        XCTAssertEqual(PDFDocument(url: output)?.pageCount, 1)
    }

    func testTestPrintCanRenderOnlyFirstPage() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("two-pages.pdf")
        let output = folder.appendingPathComponent("one-page.pdf")
        try makeFixturePDF(at: source, pageCount: 2)

        try PDFLayoutService().render(sourceURL: source, outputURL: output, paperWidthMM: 80, paperHeightMM: 25, scalePercent: 100, pageIndices: [0])

        XCTAssertEqual(PDFDocument(url: output)?.pageCount, 1)
    }

    private func makeFixturePDF(at url: URL, pageCount: Int = 1) throws {
        let rect = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let consumer = CGDataConsumer(url: url as CFURL) else { throw NSError(domain: "PDFLayoutTests", code: 1) }
        var mediaBox = rect
        guard let context = withUnsafePointer(to: &mediaBox, { CGContext(consumer: consumer, mediaBox: $0, nil) }) else {
            throw NSError(domain: "PDFLayoutTests", code: 1)
        }
        for index in 0..<pageCount {
            context.beginPDFPage(nil)
            context.setFillColor(CGColor(gray: CGFloat(index) * 0.4, alpha: 1))
            context.fill(CGRect(x: 20, y: 20, width: 200, height: 100))
            context.endPDFPage()
        }
        context.closePDF()
    }
}
