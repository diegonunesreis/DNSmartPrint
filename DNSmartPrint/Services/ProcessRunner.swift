import Foundation

public struct ProcessResult: Equatable {
    public let status: Int32
    public let stdout: String
    public let stderr: String
    public init(status: Int32, stdout: String, stderr: String) { self.status = status; self.stdout = stdout; self.stderr = stderr }
}

public protocol ProcessRunning: Sendable {
    func run(_ executable: URL, arguments: [String]) throws -> ProcessResult
}

public struct FoundationProcessRunner: ProcessRunning, Sendable {
    public init() {}
    public func run(_ executable: URL, arguments: [String]) throws -> ProcessResult {
        let process = Process()
        let out = Pipe(), err = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = out
        process.standardError = err
        try process.run()
        let stdout = out.fileHandleForReading.readDataToEndOfFile()
        let stderr = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return ProcessResult(status: process.terminationStatus,
                             stdout: String(decoding: stdout, as: UTF8.self),
                             stderr: String(decoding: stderr, as: UTF8.self))
    }
}
