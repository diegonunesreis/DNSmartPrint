import Foundation
import PDFKit
import CoreGraphics
import ImageIO

struct PDFPlacementGeometry {
    let bounds: CGRect
    let scale: CGFloat

    static func resolve(source: CGRect, page: CGRect, scalePercent: Double, rotation: Int,
                        offsetXMM: Double, offsetYMM: Double, centered: Bool,
                        mode: PrintScaleMode, placement: ContentPlacement?) -> Self {
        let quarterTurn = rotation % 180 != 0
        let width = quarterTurn ? source.height : source.width
        let height = quarterTurn ? source.width : source.height
        let pointsPerMM = 72.0 / 25.4
        let baseScale: CGFloat
        let center: CGPoint
        if let placement, placement.widthMM > 0, placement.heightMM > 0 {
            let boxWidth = placement.widthMM * pointsPerMM
            let boxHeight = placement.heightMM * pointsPerMM
            baseScale = min(boxWidth / width, boxHeight / height)
            center = CGPoint(x: page.minX + placement.xMM * pointsPerMM + boxWidth / 2,
                             y: page.maxY - placement.yMM * pointsPerMM - boxHeight / 2)
        } else {
            switch mode {
            case .fill: baseScale = max(page.width / width, page.height / height)
            case .fit: baseScale = min(page.width / width, page.height / height)
            case .original: baseScale = 1
            }
            let factor = baseScale * max(0.01, scalePercent / 100)
            center = CGPoint(x: page.minX + (centered ? page.width / 2 : width * factor / 2) + offsetXMM * pointsPerMM,
                             y: page.minY + (centered ? page.height / 2 : height * factor / 2) + offsetYMM * pointsPerMM)
        }
        let scale = baseScale * max(0.01, scalePercent / 100)
        let size = CGSize(width: width * scale, height: height * scale)
        return Self(bounds: CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                                   width: size.width, height: size.height), scale: scale)
    }
}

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

    public func render(sourceURL: URL, outputURL: URL, paperWidthMM: Double, paperHeightMM: Double, scalePercent: Double, rotation: Int = 0, offsetXMM: Double = 0, offsetYMM: Double = 0, centered: Bool = true, layoutMode: PrintScaleMode = .fit, pageIndices: [Int]? = nil, placement: ContentPlacement? = nil, rotateLandscapeForPrinting: Bool = false) throws {
        guard let document = PDFDocument(url: sourceURL), document.pageCount > 0 else { throw LayoutError.unreadablePDF }
        let pageRect = CGRect(x: 0, y: 0, width: paperWidthMM * 72 / 25.4, height: paperHeightMM * 72 / 25.4)
        guard let consumer = CGDataConsumer(url: outputURL as CFURL) else { throw LayoutError.cannotCreateOutput }
        let rotateSheet = rotateLandscapeForPrinting && pageRect.width > pageRect.height
        var defaultMediaBox = rotateSheet
            ? CGRect(x: 0, y: 0, width: pageRect.height, height: pageRect.width) : pageRect
        guard let context = withUnsafePointer(to: &defaultMediaBox, { CGContext(consumer: consumer, mediaBox: $0, nil) }) else { throw LayoutError.cannotCreateOutput }
        defer { context.closePDF() }
        let angle = CGFloat(((rotation % 360) + 360) % 360) * .pi / 180
        let indices = pageIndices ?? Array(0..<document.pageCount)
        for index in indices where index >= 0 && index < document.pageCount {
            guard let page = document.page(at: index) else { continue }
            context.beginPDFPage(nil)
            context.saveGState()
            let source = page.bounds(for: .cropBox)
            guard source.width > 0, source.height > 0 else {
                context.restoreGState(); context.endPDFPage(); continue
            }
            if rotateSheet {
                // Place the landscape layout on a portrait media box. The
                // user can turn the sheet to see the same layout as the preview.
                context.translateBy(x: pageRect.height, y: 0)
                context.rotate(by: .pi / 2)
            }
            let geometry = PDFPlacementGeometry.resolve(source: source, page: pageRect, scalePercent: scalePercent,
                rotation: rotation, offsetXMM: offsetXMM, offsetYMM: offsetYMM, centered: centered,
                mode: layoutMode, placement: placement)
            context.translateBy(x: geometry.bounds.midX, y: geometry.bounds.midY)
            context.rotate(by: angle)
            context.scaleBy(x: geometry.scale, y: geometry.scale)
            context.translateBy(x: -source.midX, y: -source.midY)
            page.draw(with: .cropBox, to: context)
            context.restoreGState()
            context.endPDFPage()
        }
    }
}
