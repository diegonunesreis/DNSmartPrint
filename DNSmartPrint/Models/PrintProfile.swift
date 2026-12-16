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

public struct PrintProfile: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID = UUID()
    public var name: String
    public var paperWidthMM: Double = 80
    public var paperHeightMM: Double = 25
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
    public init(id: UUID = UUID(), name: String, paperWidthMM: Double = 80, paperHeightMM: Double = 25, density: Int = 6, speed: Int = 8, gap: Int = 2, scale: Double = 100, horizontalOffset: Int = 0, verticalOffset: Int = 0, manualRotation: Int = 0, centerContent: Bool = true, layoutOffsetXMM: Double = 0, layoutOffsetYMM: Double = 0, driverOptions: [String: String] = [:], layoutMode: PrintScaleMode? = .fit) {
        self.id = id; self.name = name; self.paperWidthMM = paperWidthMM; self.paperHeightMM = paperHeightMM; self.density = density; self.speed = speed; self.gap = gap; self.scale = scale; self.horizontalOffset = horizontalOffset; self.verticalOffset = verticalOffset; self.manualRotation = manualRotation; self.centerContent = centerContent; self.layoutOffsetXMM = layoutOffsetXMM; self.layoutOffsetYMM = layoutOffsetYMM; self.driverOptions = driverOptions; self.layoutMode = layoutMode
    }
}

struct ProfileDocument: Codable {
    var schemaVersion = 1
    var profiles: [PrintProfile]
}
