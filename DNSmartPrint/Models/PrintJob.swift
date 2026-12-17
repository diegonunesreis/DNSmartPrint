import Foundation

public struct PrintJob: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var createdAt = Date()
    public var documentName: String
    public var printerID: String
    public var profileName: String
    public var copies: Int
    public var pageCount: Int
    /// Zero-based source page indices used for this job; nil means every page (legacy history).
    public var pageIndices: [Int]? = nil
    public var options: [String: String]
    public var cupsResponse: String
    public var sourcePath: String? = nil
    public var paperWidthMM: Double = 80
    public var paperHeightMM: Double = 25
    public var scalePercent: Double = 100
    public var rotation: Int = 0
    public var offsetXMM: Double = 0
    public var offsetYMM: Double = 0
    public var centered: Bool = true
    public var layoutMode: PrintScaleMode? = .fit
    public var zplTextStyle: String? = nil
    public init(id: UUID = UUID(), createdAt: Date = Date(), documentName: String, printerID: String, profileName: String, copies: Int, pageCount: Int, options: [String: String], cupsResponse: String, pageIndices: [Int]? = nil, sourcePath: String? = nil, paperWidthMM: Double = 80, paperHeightMM: Double = 25, scalePercent: Double = 100, rotation: Int = 0, offsetXMM: Double = 0, offsetYMM: Double = 0, centered: Bool = true, layoutMode: PrintScaleMode? = .fit, zplTextStyle: String? = nil) {
        self.id = id; self.createdAt = createdAt; self.documentName = documentName; self.printerID = printerID; self.profileName = profileName; self.copies = copies; self.pageCount = pageCount; self.pageIndices = pageIndices; self.options = options; self.cupsResponse = cupsResponse; self.sourcePath = sourcePath; self.paperWidthMM = paperWidthMM; self.paperHeightMM = paperHeightMM; self.scalePercent = scalePercent; self.rotation = rotation; self.offsetXMM = offsetXMM; self.offsetYMM = offsetYMM; self.centered = centered; self.layoutMode = layoutMode; self.zplTextStyle = zplTextStyle
    }
}
