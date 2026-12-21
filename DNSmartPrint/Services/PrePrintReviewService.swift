import Foundation
import PDFKit
import ImageIO
import CoreGraphics

struct PrePrintWarning: Identifiable, Sendable {
    enum Kind: String, Sendable { case clipping, lowResolution, paperMismatch }

    let kind: Kind
    let title: String
    let message: String
    var id: String { kind.rawValue }
}

/// Checks the selected document and layout before a print job is submitted.
/// Warnings are advisory: the user can still choose to print.
struct PrePrintReviewService {
    private let lowResolutionThresholdDPI = 150.0

    func review(
        sourceURL: URL,
        imageURL: URL?,
        isZPL: Bool,
        selectedPages: [Int],
        paperWidthMM: Double,
        paperHeightMM: Double,
        profile: PrintProfile,
        selectedMedia: PaperMediaFormat?
    ) -> [PrePrintWarning] {
        guard let document = PDFDocument(url: sourceURL), !selectedPages.isEmpty else { return [] }
        var warnings: [PrePrintWarning] = []

        if imageURL == nil, !isZPL, let selectedMedia,
           hasPaperMismatch(document: document, pageIndices: selectedPages, media: selectedMedia) {
            let mediaDescription = "\(selectedMedia.title), \(Int(selectedMedia.widthMM.rounded())) × \(Int(selectedMedia.heightMM.rounded())) mm"
            warnings.append(PrePrintWarning(
                kind: .paperMismatch,
                title: "Formato de papel diferente do documento",
                message: "O documento e o papel selecionado (\(mediaDescription)) têm tamanhos diferentes. O conteúdo será redimensionado e pode ficar pequeno ou ser cortado."
            ))
        }

        if let imageURL, let imagePixels = pixelSize(at: imageURL),
           let imagePage = document.page(at: 0) {
            let dpi = effectiveDPI(
                pixelWidth: imagePixels.width,
                pixelHeight: imagePixels.height,
                sourcePage: imagePage,
                paperWidthMM: paperWidthMM,
                paperHeightMM: paperHeightMM,
                profile: profile
            )
            if dpi < lowResolutionThresholdDPI {
                warnings.append(PrePrintWarning(
                    kind: .lowResolution,
                    title: "Resolução efetiva baixa",
                    message: "Esta imagem ficará com aproximadamente \(Int(dpi.rounded())) DPI no tamanho escolhido. Isso pode deixar bordas e textos pixelados. Para melhor definição, use uma imagem com mais pixels ou reduza o tamanho impresso."
                ))
            }
        }

        if hasClippingRisk(
            document: document,
            pageIndices: selectedPages,
            paperWidthMM: paperWidthMM,
            paperHeightMM: paperHeightMM,
            profile: profile
        ) {
            warnings.append(PrePrintWarning(
                kind: .clipping,
                title: "Possível corte do conteúdo",
                message: "Com o dimensionamento, a rotação ou os deslocamentos atuais, parte do conteúdo pode ultrapassar as bordas do papel. Confira a prévia ou ajuste o layout antes de imprimir."
            ))
        }

        return warnings
    }

    private func hasPaperMismatch(document: PDFDocument, pageIndices: [Int], media: PaperMediaFormat) -> Bool {
        pageIndices.contains { index in
            guard let page = document.page(at: index) else { return false }
            let bounds = page.bounds(for: .cropBox)
            guard bounds.width > 0, bounds.height > 0 else { return false }
            let rotated = page.rotation % 180 != 0
            let widthMM = Double((rotated ? bounds.height : bounds.width) * 25.4 / 72)
            let heightMM = Double((rotated ? bounds.width : bounds.height) * 25.4 / 72)
            let matches = dimensionsMatch(widthMM, heightMM, media.widthMM, media.heightMM)
                || dimensionsMatch(widthMM, heightMM, media.heightMM, media.widthMM)
            return !matches
        }
    }

    private func hasClippingRisk(document: PDFDocument, pageIndices: [Int], paperWidthMM: Double, paperHeightMM: Double, profile: PrintProfile) -> Bool {
        let pageWidth = paperWidthMM * 72 / 25.4
        let pageHeight = paperHeightMM * 72 / 25.4
        guard pageWidth > 0, pageHeight > 0 else { return false }
        let manualRotation = ((profile.manualRotation % 360) + 360) % 360
        let quarterTurn = manualRotation % 180 != 0
        let mode = profile.layoutMode ?? .fit

        return pageIndices.contains { index in
            guard let page = document.page(at: index) else { return false }
            let source = page.bounds(for: .cropBox)
            guard source.width > 0, source.height > 0 else { return false }
            let rotatedWidth = quarterTurn ? source.height : source.width
            let rotatedHeight = quarterTurn ? source.width : source.height
            let baseScale: CGFloat
            switch mode {
            case .fill: baseScale = max(pageWidth / rotatedWidth, pageHeight / rotatedHeight)
            case .fit: baseScale = min(pageWidth / rotatedWidth, pageHeight / rotatedHeight)
            case .original: baseScale = 1
            }
            let scale = baseScale * max(0.01, profile.scale / 100)
            let renderedWidth = rotatedWidth * scale
            let renderedHeight = rotatedHeight * scale
            let originX = profile.centerContent ? (pageWidth - renderedWidth) / 2 : 0
            let originY = profile.centerContent ? (pageHeight - renderedHeight) / 2 : 0
            let centerX = originX + profile.layoutOffsetXMM * 72 / 25.4 + renderedWidth / 2
            let centerY = originY + profile.layoutOffsetYMM * 72 / 25.4 + renderedHeight / 2
            // The renderer scales against the post-rotation dimensions and then
            // rotates the page around that same center, so these are its final bounds.
            let boundingWidth = renderedWidth
            let boundingHeight = renderedHeight
            let minX = centerX - boundingWidth / 2
            let maxX = centerX + boundingWidth / 2
            let minY = centerY - boundingHeight / 2
            let maxY = centerY + boundingHeight / 2
            let tolerance = 0.5 * 72 / 25.4
            return minX < -tolerance || minY < -tolerance || maxX > pageWidth + tolerance || maxY > pageHeight + tolerance
        }
    }

    private func effectiveDPI(pixelWidth: Double, pixelHeight: Double, sourcePage: PDFPage, paperWidthMM: Double, paperHeightMM: Double, profile: PrintProfile) -> Double {
        let source = sourcePage.bounds(for: .cropBox)
        let nominalWidthMM = Double(source.width * 25.4 / 72)
        let nominalHeightMM = Double(source.height * 25.4 / 72)
        let quarterTurn = ((profile.manualRotation % 360) + 360) % 180 != 0
        let sourceWidthMM = quarterTurn ? nominalHeightMM : nominalWidthMM
        let sourceHeightMM = quarterTurn ? nominalWidthMM : nominalHeightMM
        let mode = profile.layoutMode ?? .fit
        let widthRatio = paperWidthMM / sourceWidthMM
        let heightRatio = paperHeightMM / sourceHeightMM
        let baseScale: Double
        switch mode {
        case .fill: baseScale = max(widthRatio, heightRatio)
        case .fit: baseScale = min(widthRatio, heightRatio)
        case .original: baseScale = 1
        }
        let scale = baseScale * max(0.01, profile.scale / 100)
        let outputWidthMM = sourceWidthMM * scale
        let outputHeightMM = sourceHeightMM * scale
        let swappedPixels = quarterTurn
        let finalPixelWidth = swappedPixels ? pixelHeight : pixelWidth
        let finalPixelHeight = swappedPixels ? pixelWidth : pixelHeight
        let dpiX = finalPixelWidth / max(0.001, outputWidthMM / 25.4)
        let dpiY = finalPixelHeight / max(0.001, outputHeightMM / 25.4)
        return min(dpiX, dpiY)
    }

    private func pixelSize(at url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let rawWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let rawHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              rawWidth > 0, rawHeight > 0 else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let swapsDimensions = (5...8).contains(orientation)
        let width = swapsDimensions ? rawHeight : rawWidth
        let height = swapsDimensions ? rawWidth : rawHeight
        let maxDimension = min(12_000, max(width, height))
        let factor = maxDimension / max(width, height)
        return CGSize(width: width * factor, height: height * factor)
    }

    private func dimensionsMatch(_ widthA: Double, _ heightA: Double, _ widthB: Double, _ heightB: Double) -> Bool {
        abs(widthA - widthB) <= 2 && abs(heightA - heightB) <= 2
    }
}
