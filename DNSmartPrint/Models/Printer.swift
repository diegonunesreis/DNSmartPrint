import Foundation

public struct Printer: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var displayName: String
    public var isDefault: Bool
    public init(id: String, displayName: String, isDefault: Bool) { self.id = id; self.displayName = displayName; self.isDefault = isDefault }
}

public struct PrinterOption: Identifiable, Codable, Equatable, Sendable {
    public var id: String { name }
    public let name: String
    public var defaultValue: String?
    public var values: [String]
    public init(name: String, defaultValue: String?, values: [String]) { self.name = name; self.defaultValue = defaultValue; self.values = values }
}

/// A physical sheet format represented by a value advertised by the printer driver.
public struct PaperMediaFormat: Equatable, Sendable {
    public let title: String
    public let widthMM: Double
    public let heightMM: Double
    public let cupsValue: String?

    public init(title: String, widthMM: Double, heightMM: Double, cupsValue: String? = nil) {
        self.title = title
        self.widthMM = widthMM
        self.heightMM = heightMM
        self.cupsValue = cupsValue
    }

    public static let standardSheetFormats = [
        PaperMediaFormat(title: "A3", widthMM: 297, heightMM: 420, cupsValue: "iso_a3_297x420mm"),
        PaperMediaFormat(title: "A4", widthMM: 210, heightMM: 297, cupsValue: "iso_a4_210x297mm"),
        PaperMediaFormat(title: "A5", widthMM: 148, heightMM: 210, cupsValue: "iso_a5_148x210mm"),
        PaperMediaFormat(title: "A6", widthMM: 105, heightMM: 148, cupsValue: "iso_a6_105x148mm"),
        PaperMediaFormat(title: "Carta (Letter)", widthMM: 215.9, heightMM: 279.4, cupsValue: "na_letter_8.5x11in"),
        PaperMediaFormat(title: "Ofício (Legal)", widthMM: 215.9, heightMM: 355.6, cupsValue: "na_legal_8.5x14in")
    ]

    public static func resolve(_ value: String) -> PaperMediaFormat? {
        let normalized = value.lowercased().filter { $0.isLetter || $0.isNumber }
        let formats: [(PaperMediaFormat, [String])] = [
            (standardSheetFormats[0], ["a3", "isoa3"]),
            (standardSheetFormats[1], ["a4", "isoa4"]),
            (standardSheetFormats[2], ["a5", "isoa5"]),
            (standardSheetFormats[3], ["a6", "isoa6"]),
            (standardSheetFormats[4], ["letter", "naletter"]),
            (standardSheetFormats[5], ["legal", "nalegal"]),
            (PaperMediaFormat(title: "B5", widthMM: 176, heightMM: 250), ["b5", "isb5", "jisb5"]),
            (PaperMediaFormat(title: "Executivo", widthMM: 184.2, heightMM: 266.7), ["executive", "naexecutive"])
        ]
        if let match = formats.first(where: { _, aliases in aliases.contains { alias in normalized.contains(alias) } }) {
            return match.0
        }

        let patterns = [#"(?i)([0-9]+(?:\.[0-9]+)?)\s*mm\s*x\s*([0-9]+(?:\.[0-9]+)?)\s*mm"#,
                        #"(?i)([0-9]+(?:\.[0-9]+)?)\s*x\s*([0-9]+(?:\.[0-9]+)?)\s*mm"#]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
                  match.numberOfRanges == 3,
                  let widthRange = Range(match.range(at: 1), in: value),
                  let heightRange = Range(match.range(at: 2), in: value),
                  let width = Double(value[widthRange]), let height = Double(value[heightRange]),
                  width > 0, height > 0 else { continue }
            return PaperMediaFormat(title: "Personalizado", widthMM: width, heightMM: height, cupsValue: value)
        }
        return nil
    }

    public static func fromDimensions(widthMM: Double, heightMM: Double, toleranceMM: Double = 1.5) -> PaperMediaFormat {
        let common = standardSheetFormats
        if let match = common.first(where: { format in
            (abs(format.widthMM - widthMM) <= toleranceMM && abs(format.heightMM - heightMM) <= toleranceMM)
                || (abs(format.heightMM - widthMM) <= toleranceMM && abs(format.widthMM - heightMM) <= toleranceMM)
        }) { return match }
        return PaperMediaFormat(title: "Personalizado", widthMM: widthMM, heightMM: heightMM)
    }

    public static func matchingValue(in option: PrinterOption, widthMM: Double, heightMM: Double, toleranceMM: Double = 1.5) -> String? {
        option.values.first { value in
            guard let format = resolve(value) else { return false }
            let direct = abs(format.widthMM - widthMM) <= toleranceMM && abs(format.heightMM - heightMM) <= toleranceMM
            let rotated = abs(format.heightMM - widthMM) <= toleranceMM && abs(format.widthMM - heightMM) <= toleranceMM
            return direct || rotated
        }
    }

    public static func matchingStandardValue(widthMM: Double, heightMM: Double, toleranceMM: Double = 1.5) -> String? {
        standardSheetFormats.first { format in
            (abs(format.widthMM - widthMM) <= toleranceMM && abs(format.heightMM - heightMM) <= toleranceMM)
                || (abs(format.heightMM - widthMM) <= toleranceMM && abs(format.widthMM - heightMM) <= toleranceMM)
        }?.cupsValue
    }
}
