import Foundation
import CoreGraphics
import ImageIO
import Darwin

public struct ZPLRenderingService: Sendable {
    public enum TextStyle: String, CaseIterable, Sendable {
        case original
        case lighter

        public var title: String {
            switch self {
            case .original: return "Original do ZPL"
            case .lighter: return "Mais leve"
            }
        }
    }

    public struct RenderedLabel: Sendable {
        public let pdfData: Data
        public let paperWidthMM: Double
        public let paperHeightMM: Double
        public let columnsOnSheet: Int
    }

    public struct TextOverprintSummary: Sendable {
        public let duplicateCount: Int
        public let examples: [String]
    }

    public enum RenderingError: LocalizedError {
        case invalidZPL
        case fileTooLarge
        case invalidDimensions
        case rendererUnavailable
        case renderingFailed
        case tooManyLabels
        case invalidImage
        case cannotCreatePDF

        public var errorDescription: String? {
            switch self {
            case .invalidZPL: return "O arquivo não parece conter um código ZPL válido."
            case .fileTooLarge: return "O arquivo ZPL excede o limite local de 1 MB."
            case .invalidDimensions: return "Confira a largura e a altura do papel no perfil selecionado."
            case .rendererUnavailable: return "O renderizador ZPL local não está disponível. Reinstale o app."
            case .renderingFailed: return "Não foi possível renderizar este ZPL. Confira se os comandos são compatíveis."
            case .tooManyLabels: return "O arquivo contém mais de 100 etiquetas. Divida o arquivo e tente novamente."
            case .invalidImage: return "O renderizador local produziu uma imagem inválida."
            case .cannotCreatePDF: return "Não foi possível criar a prévia PDF local."
            }
        }
    }

    private struct NativePNG {
        var data: UnsafeMutablePointer<CChar>?
        var len: Int32
    }

    private typealias RenderAll = @convention(c) (
        UnsafeMutablePointer<CChar>?, Int32, Int32, Int32, Int32,
        UnsafeMutablePointer<UnsafeMutableRawPointer?>?, UnsafeMutablePointer<Int32>?
    ) -> Int32
    private typealias FreeMemory = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void

    private final class NativeLibrary: @unchecked Sendable {
        static let shared = NativeLibrary()
        let handle: UnsafeMutableRawPointer?
        let renderAll: RenderAll?
        let free: FreeMemory?

        private init() {
            let candidates = [
                Bundle.main.privateFrameworksURL?.appendingPathComponent("libzpl.dylib"),
                Bundle.main.resourceURL?.appendingPathComponent("libzpl.dylib")
            ].compactMap { $0 }
            let libraryURL = candidates.first { FileManager.default.fileExists(atPath: $0.path) }
            handle = libraryURL.flatMap { dlopen($0.path, RTLD_NOW | RTLD_LOCAL) }
            if let handle {
                renderAll = unsafeBitCast(dlsym(handle, "zpl_render_png_all"), to: RenderAll?.self)
                free = unsafeBitCast(dlsym(handle, "zpl_free"), to: FreeMemory?.self)
            } else {
                renderAll = nil
                free = nil
            }
        }
    }

    public init() {}

    /// Uses a regular sans-serif face for short, explicitly-fonted text fields.
    /// Wrapped fields and barcodes retain their original rendering to avoid changing line breaks.
    public static func applyingTextStyle(_ style: TextStyle, to data: Data) -> Data {
        guard style == .lighter, let source = String(data: data, encoding: .utf8) else { return data }
        let fontPattern = try? NSRegularExpression(pattern: #"(?i)\^A0(?=[NRIB],)"#)
        let chunks = source.components(separatedBy: "^FS")
        let transformed = chunks.map { chunk -> String in
            let uppercased = chunk.uppercased()
            guard uppercased.contains("^FD"), !uppercased.contains("^FB"),
                  let fontPattern,
                  let match = fontPattern.firstMatch(in: chunk, range: NSRange(chunk.startIndex..., in: chunk)),
                  let range = Range(match.range, in: chunk) else { return chunk }
            var result = chunk
            result.replaceSubrange(range, with: "^AZ")
            return result
        }.joined(separator: "^FS")
        return transformed.data(using: .utf8) ?? data
    }

    public func render(sourceURL: URL, sourceData: Data? = nil, fallbackWidthMM: Double, fallbackHeightMM: Double, dpmm: Int, labelWidthMM: Double? = nil, columns: Int = 1, columnGapMM: Double = 0) async throws -> RenderedLabel {
        let zpl = try sourceData ?? Data(contentsOf: sourceURL)
        guard Self.containsZPL(zpl) else { throw RenderingError.invalidZPL }
        guard zpl.count <= 1_000_000 else { throw RenderingError.fileTooLarge }

        let dpi = Self.dpi(for: dpmm)
        let dotsPerMM = Double(dpi) / 25.4
        let dimensions = Self.labelDimensions(in: zpl, fallbackWidthMM: fallbackWidthMM, fallbackHeightMM: fallbackHeightMM, dpmm: dpmm)
        let labelWidth = max(1, labelWidthMM ?? (fallbackWidthMM / Double(max(1, columns))))
        let repeatSingleLabel = Self.shouldRepeatSingleLabel(in: zpl, labelWidthMM: labelWidth, columns: columns, columnGapMM: columnGapMM, dpmm: dpmm)
        let paperWidthMM = repeatSingleLabel ? labelWidth * Double(columns) + columnGapMM * Double(max(0, columns - 1)) : dimensions.width
        let paperHeightMM = dimensions.height
        guard paperWidthMM.isFinite, paperHeightMM.isFinite,
              (1...381).contains(paperWidthMM), (1...381).contains(paperHeightMM) else {
            throw RenderingError.invalidDimensions
        }
        guard let native = NativeLibrary.shared.renderAll, let freeNative = NativeLibrary.shared.free else {
            throw RenderingError.rendererUnavailable
        }

        let declared = Self.declaredDimensions(in: zpl)
        let renderWidthMM = repeatSingleLabel ? labelWidth : paperWidthMM
        let widthDots = declared.width ? 0 : Int32((renderWidthMM * dotsPerMM).rounded())
        let heightDots = declared.height ? 0 : Int32((paperHeightMM * dotsPerMM).rounded())
        var pngsAddress: UnsafeMutableRawPointer?
        var count: Int32 = 0
        let result = zpl.withUnsafeBytes { rawBuffer -> Int32 in
            guard let baseAddress = rawBuffer.baseAddress?.assumingMemoryBound(to: CChar.self) else { return -1 }
            return native(UnsafeMutablePointer(mutating: baseAddress), Int32(rawBuffer.count), Int32(dpi), widthDots, heightDots, &pngsAddress, &count)
        }
        guard result == 0, let pngsAddress, count > 0 else { throw RenderingError.renderingFailed }
        let pngs = pngsAddress.assumingMemoryBound(to: NativePNG.self)
        defer { freeNative(pngsAddress.assumingMemoryBound(to: CChar.self)) }
        guard count <= 100 else { throw RenderingError.tooManyLabels }

        let pageRect = CGRect(x: 0, y: 0, width: paperWidthMM * 72 / 25.4, height: paperHeightMM * 72 / 25.4)
        let labelRectWidth = labelWidth * 72 / 25.4
        let columnStep = (labelWidth + columnGapMM) * 72 / 25.4
        var mediaBox = pageRect
        let mutablePDFData = NSMutableData()
        guard let consumer = CGDataConsumer(data: mutablePDFData as CFMutableData),
              let context = withUnsafePointer(to: &mediaBox, { CGContext(consumer: consumer, mediaBox: $0, nil) }) else {
            throw RenderingError.cannotCreatePDF
        }
        do {
            for index in 0..<Int(count) {
                let item = pngs[index]
                guard let pointer = item.data, item.len > 0 else { throw RenderingError.invalidImage }
                let imageData = Data(bytes: pointer, count: Int(item.len))
                guard let imageSource = CGImageSourceCreateWithData(imageData as CFData, nil),
                      let image = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
                    throw RenderingError.invalidImage
                }
                context.beginPDFPage(nil)
                if repeatSingleLabel {
                    for column in 0..<max(1, columns) {
                        context.draw(image, in: CGRect(x: Double(column) * columnStep, y: 0, width: labelRectWidth, height: pageRect.height))
                    }
                } else {
                    context.draw(image, in: pageRect)
                }
                context.endPDFPage()
            }
            context.closePDF()
        } catch {
            context.closePDF()
            throw error
        }

        let pdfData = mutablePDFData as Data
        guard pdfData.starts(with: Data("%PDF".utf8)) else {
            throw RenderingError.cannotCreatePDF
        }
        return RenderedLabel(pdfData: pdfData, paperWidthMM: paperWidthMM, paperHeightMM: paperHeightMM, columnsOnSheet: Self.columnsOnSheet(in: zpl, labelWidthMM: labelWidth, columns: columns, columnGapMM: columnGapMM, dpmm: dpmm))
    }

    public static func containsZPL(_ data: Data) -> Bool {
        guard let prefix = String(data: data.prefix(4096), encoding: .utf8) else { return false }
        let normalized = prefix.replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        return normalized.hasPrefix("^XA") || normalized.hasPrefix("~XA")
    }

    /// Detects repeated text fields with identical font and payload placed within one printer dot.
    /// The source ZPL remains untouched; callers can offer removal as an explicit choice.
    public static func textOverprintSummary(in data: Data) -> TextOverprintSummary {
        guard let source = String(data: data, encoding: .utf8) else {
            return TextOverprintSummary(duplicateCount: 0, examples: [])
        }
        let ranges = duplicateTextFieldRanges(in: source)
        guard !ranges.isEmpty,
              let regex = try? NSRegularExpression(pattern: #"(?is)\^(FO|FT)\s*(-?\d+)\s*,\s*(-?\d+)(.*?)\^FD(.*?)\^FS"#) else {
            return TextOverprintSummary(duplicateCount: 0, examples: [])
        }
        let nsSource = source as NSString
        var examples: [String] = []
        for range in ranges {
            guard let match = regex.firstMatch(in: source, range: range), match.numberOfRanges > 5 else { continue }
            let value = nsSource.substring(with: match.range(at: 5)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty, !examples.contains(value) { examples.append(value) }
        }
        return TextOverprintSummary(duplicateCount: ranges.count, examples: Array(examples.prefix(3)))
    }

    /// Returns a copy of the ZPL with only near-identical repeated text fields removed.
    public static func removingTextOverprints(from data: Data) -> Data {
        guard let source = String(data: data, encoding: .utf8) else { return data }
        let ranges = duplicateTextFieldRanges(in: source).sorted { $0.location > $1.location }
        guard !ranges.isEmpty else { return data }
        let result = NSMutableString(string: source)
        for range in ranges { result.deleteCharacters(in: range) }
        return (result as String).data(using: .utf8) ?? data
    }

    private static func duplicateTextFieldRanges(in source: String) -> [NSRange] {
        guard let regex = try? NSRegularExpression(pattern: #"(?is)\^(FO|FT)\s*(-?\d+)\s*,\s*(-?\d+)(.*?)\^FD(.*?)\^FS"#) else { return [] }
        let matches = regex.matches(in: source, range: NSRange(source.startIndex..., in: source))
        let nsSource = source as NSString
        var retained: [(range: NSRange, x: Int, y: Int, commands: String, payload: String)] = []
        var duplicates: [NSRange] = []
        for match in matches {
            guard match.numberOfRanges > 5,
                  let x = Int(nsSource.substring(with: match.range(at: 2))),
                  let y = Int(nsSource.substring(with: match.range(at: 3))) else { continue }
            let commands = nsSource.substring(with: match.range(at: 4)).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let payload = nsSource.substring(with: match.range(at: 5)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !payload.isEmpty else { continue }
            let duplicate = retained.contains { prior in
                prior.payload == payload && prior.commands == commands && abs(prior.x - x) <= 1 && abs(prior.y - y) <= 1 && (prior.x != x || prior.y != y)
            }
            if duplicate { duplicates.append(match.range)
            } else { retained.append((match.range, x, y, commands, payload)) }
        }
        return duplicates
    }

    public static func labelDimensions(in data: Data, fallbackWidthMM: Double, fallbackHeightMM: Double, dpmm: Int) -> (width: Double, height: Double) {
        let source = String(decoding: data, as: UTF8.self)
        let widthDots = capture(#"\^PW\s*(\d+)"#, in: source).flatMap(Double.init)
        let heightDots = capture(#"\^LL\s*(\d+)"#, in: source).flatMap(Double.init)
        let density = Double([6, 8, 12, 24].contains(dpmm) ? dpmm : 8)
        let extents = inferredContentExtents(in: source)
        let inferredWidthMM = extents.width / density
        let inferredHeightMM = ceil((extents.height * 1.12) / density / 5) * 5
        let width = widthDots.map { $0 / density } ?? max(fallbackWidthMM, inferredWidthMM)
        let height = heightDots.map { $0 / density } ?? max(fallbackHeightMM, inferredHeightMM)
        return (width, height)
    }

    public static func declaredDimensions(in data: Data) -> (width: Bool, height: Bool) {
        let source = String(decoding: data, as: UTF8.self)
        return (
            capture(#"\^PW\s*(\d+)"#, in: source) != nil,
            capture(#"\^LL\s*(\d+)"#, in: source) != nil
        )
    }

    public static func shouldRepeatSingleLabel(in data: Data, labelWidthMM: Double, columns: Int, columnGapMM: Double, dpmm: Int) -> Bool {
        guard columns > 1, labelWidthMM.isFinite, labelWidthMM > 0 else { return false }
        let source = String(decoding: data, as: UTF8.self)
        let density = Double([6, 8, 12, 24].contains(dpmm) ? dpmm : 8)
        let declaredWidthMM = capture(#"\^PW\s*(\d+)"#, in: source).flatMap(Double.init).map { $0 / density }
        let contentWidthMM = inferredContentExtents(in: source).width / density
        let measuredWidthMM = declaredWidthMM ?? contentWidthMM
        guard measuredWidthMM > 0 else { return false }
        // Leave room for margins and slight text/barcode overhang, while distinguishing a full multi-column ZPL.
        let singleLabelLimit = labelWidthMM + max(2, columnGapMM) + labelWidthMM * 0.5
        return measuredWidthMM <= singleLabelLimit
    }

    public static func columnsOnSheet(in data: Data, labelWidthMM: Double, columns: Int, columnGapMM: Double, dpmm: Int) -> Int {
        guard labelWidthMM.isFinite, labelWidthMM > 0 else { return 1 }
        if shouldRepeatSingleLabel(in: data, labelWidthMM: labelWidthMM, columns: columns, columnGapMM: columnGapMM, dpmm: dpmm) {
            return max(1, columns)
        }
        let source = String(decoding: data, as: UTF8.self)
        let density = Double([6, 8, 12, 24].contains(dpmm) ? dpmm : 8)
        let widthMM = capture(#"\^PW\s*(\d+)"#, in: source).flatMap(Double.init).map { $0 / density }
            ?? inferredContentExtents(in: source).width / density
        let inferred = Int(((widthMM + columnGapMM) / (labelWidthMM + columnGapMM)).rounded())
        return min(8, max(1, inferred))
    }

    private static func dpi(for dpmm: Int) -> Int {
        switch dpmm {
        case 6, 8: return 203
        case 12: return 300
        case 24: return 600
        default: return 203
        }
    }

    private static func inferredContentExtents(in source: String) -> (width: Double, height: Double) {
        var maxX = 0.0
        var maxY = 0.0
        let originRegex = try? NSRegularExpression(pattern: #"\^FO\s*(\d+)\s*,\s*(\d+)"#, options: [.caseInsensitive])
        let origins = originRegex?.matches(in: source, range: NSRange(source.startIndex..., in: source)).compactMap { match -> (Int, Int, Int)? in
            guard let xRange = Range(match.range(at: 1), in: source), let yRange = Range(match.range(at: 2), in: source),
                  let x = Int(source[xRange]), let y = Int(source[yRange]) else { return nil }
            return (x, y, match.range.location)
        } ?? []
        for (x, y, _) in origins {
            maxX = max(maxX, Double(x))
            maxY = max(maxY, Double(y))
        }

        for (index, (x, y, location)) in origins.enumerated() {
            let nextOrigin = origins.dropFirst(index + 1).first?.2 ?? source.utf16.count
            let remaining = nextOrigin - location
            guard remaining > 0 else { continue }
            let nearby = (source as NSString).substring(with: NSRange(location: location, length: remaining))
            if let boxWidth = capture(#"\^GB\s*(\d+)"#, in: nearby).flatMap(Double.init),
               let boxHeight = capture(#"\^GB\s*\d+\s*,\s*(\d+)"#, in: nearby).flatMap(Double.init) {
                maxX = max(maxX, Double(x) + boxWidth)
                maxY = max(maxY, Double(y) + boxHeight)
            }
            if let blockWidth = capture(#"\^FB\s*(\d+)"#, in: nearby).flatMap(Double.init) {
                maxX = max(maxX, Double(x) + blockWidth)
            }
            if let totalBytes = capture(#"\^GFA\s*\d+\s*,\s*(\d+)"#, in: nearby).flatMap(Double.init),
               let bytesPerRow = capture(#"\^GFA\s*\d+\s*,\s*\d+\s*,\s*(\d+)"#, in: nearby).flatMap(Double.init), bytesPerRow > 0 {
                maxX = max(maxX, Double(x) + bytesPerRow * 8)
                maxY = max(maxY, Double(y) + totalBytes / bytesPerRow)
            }
        }
        return (maxX, maxY)
    }

    private static func capture(_ pattern: String, in source: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
              let range = Range(match.range(at: 1), in: source) else { return nil }
        return String(source[range])
    }
}
