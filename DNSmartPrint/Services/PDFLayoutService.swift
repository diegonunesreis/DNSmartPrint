import Foundation
import PDFKit
import CoreGraphics
import ImageIO

public struct PDFLayoutService: Sendable {
    public init() {}
    enum LayoutError: Error { case unreadablePDF, unreadableImage, cannotCreateOutput }

    public func renderImage(imageURL: URL, outputURL: URL) throws {
        guard let imageSource = CGImageSourceCreateWithURL(imageURL as CFURL, nil) else { throw LayoutError.unreadableImage }
        let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any]
        guard let rawWidth = (properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let rawHeight = (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              rawWidth > 0, rawHeight > 0 else { throw LayoutError.unreadableImage }
        let orientation = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let swapsDimensions = (5...8).contains(orientation)
        let sourceWidth = swapsDimensions ? rawHeight : rawWidth
        let sourceHeight = swapsDimensions ? rawWidth : rawHeight
        // Keep the image's aspect ratio in the source PDF. The layout renderer
        // can then fit or fill it correctly for whichever paper is selected.
        let maxPixelSize = max(1, min(12_000, Int(ceil(max(sourceWidth, sourceHeight)))))
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, thumbnailOptions as CFDictionary) else {
            throw LayoutError.unreadableImage
        }

        // Give the source a 300 dpi nominal size; the final physical size is
        // determined by the selected fit/fill layout, just like an imported PDF.
        let pageRect = CGRect(x: 0, y: 0, width: sourceWidth * 72 / 300, height: sourceHeight * 72 / 300)
        guard let consumer = CGDataConsumer(url: outputURL as CFURL) else { throw LayoutError.cannotCreateOutput }
        var mediaBox = pageRect
        guard let context = withUnsafePointer(to: &mediaBox, { CGContext(consumer: consumer, mediaBox: $0, nil) }) else {
            throw LayoutError.cannotCreateOutput
        }
        defer { context.closePDF() }

        context.beginPDFPage(nil)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(pageRect)
        context.draw(image, in: pageRect)
        context.endPDFPage()
    }

    public static func pageSizeMM(at sourceURL: URL, pageIndex: Int = 0) -> CGSize? {
        guard let document = PDFDocument(url: sourceURL),
              let page = document.page(at: pageIndex) else { return nil }
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let width = bounds.width * 25.4 / 72
        let height = bounds.height * 25.4 / 72
        return page.rotation % 180 == 0
            ? CGSize(width: width, height: height)
            : CGSize(width: height, height: width)
    }

    public func render(sourceURL: URL, outputURL: URL, paperWidthMM: Double, paperHeightMM: Double, scalePercent: Double, rotation: Int = 0, offsetXMM: Double = 0, offsetYMM: Double = 0, centered: Bool = true, layoutMode: PrintScaleMode = .fit, pageIndices: [Int]? = nil) throws {
        guard let document = PDFDocument(url: sourceURL), document.pageCount > 0 else { throw LayoutError.unreadablePDF }
        let pageRect = CGRect(x: 0, y: 0, width: paperWidthMM * 72 / 25.4, height: paperHeightMM * 72 / 25.4)
        guard let consumer = CGDataConsumer(url: outputURL as CFURL) else { throw LayoutError.cannotCreateOutput }
        var defaultMediaBox = pageRect
        guard let context = withUnsafePointer(to: &defaultMediaBox, { CGContext(consumer: consumer, mediaBox: $0, nil) }) else { throw LayoutError.cannotCreateOutput }
        defer { context.closePDF() }
        let angle = CGFloat(((rotation % 360) + 360) % 360) * .pi / 180
        let indices = pageIndices ?? Array(0..<document.pageCount)
        for index in indices where index >= 0 && index < document.pageCount {
            guard let page = document.page(at: index) else { continue }
            context.beginPDFPage(nil)
            context.saveGState()
            let source = page.bounds(for: .cropBox)
            let quarterTurn = rotation % 180 != 0
            let rotatedWidth = quarterTurn ? source.height : source.width
            let rotatedHeight = quarterTurn ? source.width : source.height
            let baseScale: CGFloat
            switch layoutMode {
            case .fill: baseScale = max(pageRect.width / rotatedWidth, pageRect.height / rotatedHeight)
            case .fit: baseScale = min(pageRect.width / rotatedWidth, pageRect.height / rotatedHeight)
            case .original: baseScale = 1
            }
            let fit = baseScale * max(0.01, scalePercent / 100)
            let renderedWidth = rotatedWidth * fit, renderedHeight = rotatedHeight * fit
            let originX = centered ? (pageRect.width - renderedWidth) / 2 : 0
            let originY = centered ? (pageRect.height - renderedHeight) / 2 : 0
            context.translateBy(x: originX + offsetXMM * 72 / 25.4 + renderedWidth / 2, y: originY + offsetYMM * 72 / 25.4 + renderedHeight / 2)
            context.rotate(by: angle)
            context.scaleBy(x: fit, y: fit)
            context.translateBy(x: -source.midX, y: -source.midY)
            page.draw(with: .cropBox, to: context)
            context.restoreGState()
            context.endPDFPage()
        }
    }
}
