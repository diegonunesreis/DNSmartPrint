import Foundation

public struct PrintHistoryStore {
    public let fileURL: URL
    public func load() -> [PrintJob] {
        guard let data = try? Data(contentsOf: fileURL), let jobs = try? JSONDecoder().decode([PrintJob].self, from: data) else { return [] }
        return jobs
    }
    public func save(_ jobs: [PrintJob]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Array(jobs.prefix(200))).write(to: fileURL, options: .atomic)
    }
    public static var standard: PrintHistoryStore {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DNSmartPrint")
        return PrintHistoryStore(fileURL: dir.appendingPathComponent("history.json"))
    }
}
