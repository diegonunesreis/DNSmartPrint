import Foundation

public struct ProfileStore {
    public let fileURL: URL
    private static let fallbackProfileID = UUID(uuidString: "2AF77277-3665-4C50-910C-46CC0FCBF7A1")!

    public func load() -> [PrintProfile] {
        guard let data = try? Data(contentsOf: fileURL), let doc = try? JSONDecoder().decode(ProfileDocument.self, from: data) else {
            return [PrintProfile(id: Self.fallbackProfileID, name: "Mercado Livre Full")]
        }
        return doc.profiles
    }
    public func save(_ profiles: [PrintProfile]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(ProfileDocument(profiles: profiles))
        try data.write(to: fileURL, options: .atomic)
    }
    public static var standard: ProfileStore {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DNSmartPrint")
        return ProfileStore(fileURL: root.appendingPathComponent("profiles.json"))
    }
}
