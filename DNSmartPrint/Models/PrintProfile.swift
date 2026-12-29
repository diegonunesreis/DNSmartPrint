import Foundation

public enum PrintScaleMode: String, Codable, CaseIterable, Sendable {
    case fill
    case fit
    case original

    public var title: String {
        switch self {
        case .fill: return "Preencher todo o papel"
        case .fit: return "Ajustar ao papel"
        case .original: return "Tamanho original"
        }
    }
}

/// A box in millimeters, measured from the top left of the physical sheet.
public struct ContentPlacement: Codable, Equatable, Sendable {
    public var widthMM: Double
    public var heightMM: Double
    public var xMM: Double
    public var yMM: Double

    public init(widthMM: Double, heightMM: Double, xMM: Double = 0, yMM: Double = 0) {
        self.widthMM = widthMM; self.heightMM = heightMM
        self.xMM = xMM; self.yMM = yMM
    }
}

public struct PrintProfile: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID = UUID()
    public var name: String
    public var printerID: String?
    /// Width of one label. `paperWidthMM` remains the calculated width of the full media roll.
    public var labelWidthMM: Double = 40
    public var paperHeightMM: Double = 25
    public var columns: Int = 2
    public var columnGapMM: Double = 0
    public var density: Int = 6
    public var speed: Int = 8
    public var gap: Int = 2
    public var scale: Double = 100
    public var horizontalOffset: Int = 0
    public var verticalOffset: Int = 0
    public var manualRotation: Int = 0
    public var centerContent: Bool = true
    public var layoutOffsetXMM: Double = 0
    public var layoutOffsetYMM: Double = 0
    public var driverOptions: [String: String] = [:]
    public var layoutMode: PrintScaleMode? = .fit
    public var contentPlacement: ContentPlacement?
    public var paperLandscape: Bool?
    public var paperWidthMM: Double { labelWidthMM * Double(max(1, columns)) + columnGapMM * Double(max(0, columns - 1)) }

    public init(id: UUID = UUID(), name: String, printerID: String? = nil, labelWidthMM: Double = 40, paperHeightMM: Double = 25, columns: Int = 2, columnGapMM: Double = 0, density: Int = 6, speed: Int = 8, gap: Int = 2, scale: Double = 100, horizontalOffset: Int = 0, verticalOffset: Int = 0, manualRotation: Int = 0, centerContent: Bool = true, layoutOffsetXMM: Double = 0, layoutOffsetYMM: Double = 0, driverOptions: [String: String] = [:], layoutMode: PrintScaleMode? = .fit) {
        self.id = id; self.name = name; self.printerID = printerID; self.labelWidthMM = labelWidthMM; self.paperHeightMM = paperHeightMM; self.columns = max(1, columns); self.columnGapMM = columnGapMM; self.density = density; self.speed = speed; self.gap = gap; self.scale = scale; self.horizontalOffset = horizontalOffset; self.verticalOffset = verticalOffset; self.manualRotation = manualRotation; self.centerContent = centerContent; self.layoutOffsetXMM = layoutOffsetXMM; self.layoutOffsetYMM = layoutOffsetYMM; self.driverOptions = driverOptions; self.layoutMode = layoutMode
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, printerID, labelWidthMM, paperWidthMM, paperHeightMM, columns, columnGapMM
        case density, speed, gap, scale, horizontalOffset, verticalOffset, manualRotation
        case centerContent, layoutOffsetXMM, layoutOffsetYMM, driverOptions, layoutMode, contentPlacement, paperLandscape
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try values.decode(String.self, forKey: .name)
        printerID = try values.decodeIfPresent(String.self, forKey: .printerID)
        paperHeightMM = try values.decodeIfPresent(Double.self, forKey: .paperHeightMM) ?? 25
        if let labelWidth = try values.decodeIfPresent(Double.self, forKey: .labelWidthMM) {
            labelWidthMM = labelWidth
            columns = max(1, try values.decodeIfPresent(Int.self, forKey: .columns) ?? 1)
            columnGapMM = try values.decodeIfPresent(Double.self, forKey: .columnGapMM) ?? 0
        } else {
            // Older profiles stored the full media width and inferred two columns for common 80 mm stock.
            let oldPaperWidth = try values.decodeIfPresent(Double.self, forKey: .paperWidthMM) ?? 80
            columns = paperHeightMM <= 40 && (70...100).contains(oldPaperWidth) ? 2 : 1
            labelWidthMM = oldPaperWidth / Double(columns)
            columnGapMM = 0
        }
        density = try values.decodeIfPresent(Int.self, forKey: .density) ?? 6
        speed = try values.decodeIfPresent(Int.self, forKey: .speed) ?? 8
        gap = try values.decodeIfPresent(Int.self, forKey: .gap) ?? 2
        scale = try values.decodeIfPresent(Double.self, forKey: .scale) ?? 100
        horizontalOffset = try values.decodeIfPresent(Int.self, forKey: .horizontalOffset) ?? 0
        verticalOffset = try values.decodeIfPresent(Int.self, forKey: .verticalOffset) ?? 0
        manualRotation = try values.decodeIfPresent(Int.self, forKey: .manualRotation) ?? 0
        centerContent = try values.decodeIfPresent(Bool.self, forKey: .centerContent) ?? true
        layoutOffsetXMM = try values.decodeIfPresent(Double.self, forKey: .layoutOffsetXMM) ?? 0
        layoutOffsetYMM = try values.decodeIfPresent(Double.self, forKey: .layoutOffsetYMM) ?? 0
        driverOptions = try values.decodeIfPresent([String: String].self, forKey: .driverOptions) ?? [:]
        layoutMode = try values.decodeIfPresent(PrintScaleMode.self, forKey: .layoutMode) ?? .fit
        contentPlacement = try values.decodeIfPresent(ContentPlacement.self, forKey: .contentPlacement)
        paperLandscape = try values.decodeIfPresent(Bool.self, forKey: .paperLandscape)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id); try values.encode(name, forKey: .name); try values.encodeIfPresent(printerID, forKey: .printerID)
        try values.encode(labelWidthMM, forKey: .labelWidthMM); try values.encode(paperWidthMM, forKey: .paperWidthMM)
        try values.encode(paperHeightMM, forKey: .paperHeightMM); try values.encode(columns, forKey: .columns)
        try values.encode(columnGapMM, forKey: .columnGapMM); try values.encode(density, forKey: .density)
        try values.encode(speed, forKey: .speed); try values.encode(gap, forKey: .gap); try values.encode(scale, forKey: .scale)
        try values.encode(horizontalOffset, forKey: .horizontalOffset); try values.encode(verticalOffset, forKey: .verticalOffset)
        try values.encode(manualRotation, forKey: .manualRotation); try values.encode(centerContent, forKey: .centerContent)
        try values.encode(layoutOffsetXMM, forKey: .layoutOffsetXMM); try values.encode(layoutOffsetYMM, forKey: .layoutOffsetYMM)
        try values.encode(driverOptions, forKey: .driverOptions); try values.encodeIfPresent(layoutMode, forKey: .layoutMode)
        try values.encodeIfPresent(contentPlacement, forKey: .contentPlacement)
        try values.encodeIfPresent(paperLandscape, forKey: .paperLandscape)
    }
}

struct ProfileDocument: Codable {
    var schemaVersion = 2
    var profiles: [PrintProfile]
}
