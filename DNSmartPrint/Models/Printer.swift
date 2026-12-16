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
