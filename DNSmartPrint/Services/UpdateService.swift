import AppKit
import CryptoKit
import Foundation

struct ReleaseVersion: Comparable, Sendable {
    let parts: [Int]
    init?(_ text: String) {
        let clean = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let segments = clean.split(separator: ".", omittingEmptySubsequences: false)
        guard segments.count == 3, segments.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        let numbers = segments.compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        parts = numbers
    }
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.parts.lexicographicallyPrecedes(rhs.parts) }
}

struct UpdateRelease: Decodable, Sendable {
    struct Asset: Decodable, Sendable {
        let name: String
        let browserDownloadURL: URL
        enum CodingKeys: String, CodingKey { case name, browserDownloadURL = "browser_download_url" }
    }
    let tagName: String
    let body: String?
    let assets: [Asset]
    enum CodingKeys: String, CodingKey { case tagName = "tag_name", body, assets }

    var version: String { String(tagName.dropFirst()) }
    var package: Asset? { assets.first { $0.name == "DNSmartPrint-\(version)-arm64.zip" } }
    var signature: Asset? { assets.first { $0.name == "DNSmartPrint-\(version)-arm64.zip.sig" } }
}

enum UpdateError: LocalizedError {
    case invalidResponse, invalidRelease, missingKey, invalidSignature, invalidApplication, installationUnavailable, commandFailed
    var errorDescription: String? {
        switch self {
        case .invalidResponse: "Não foi possível consultar o GitHub. Verifique a conexão e tente novamente."
        case .invalidRelease: "O release não contém um pacote compatível com esta versão do Mac."
        case .missingKey: "Esta versão não tem uma chave de atualização configurada."
        case .invalidSignature: "A assinatura do pacote é inválida. A atualização foi interrompida."
        case .invalidApplication: "O aplicativo recebido não corresponde à versão esperada."
        case .installationUnavailable: "Não foi possível preparar a substituição nesta pasta. Mova o aplicativo para uma pasta em que você tenha permissão e tente novamente."
        case .commandFailed: "Não foi possível preparar o pacote de atualização."
        }
    }
}

private final class DownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let report: @Sendable (Double) -> Void
    init(report: @escaping @Sendable (Double) -> Void) { self.report = report }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 { report(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) }
    }
}

struct UpdateService: Sendable {
    private let endpoint = URL(string: "https://api.github.com/repos/diegonunesreis/DNSmartPrint/releases/latest")!

    func latestRelease() async throws -> UpdateRelease {
        #if !arch(arm64)
        throw UpdateError.invalidRelease
        #else
        var request = URLRequest(url: endpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.invalidResponse }
        let release = try JSONDecoder().decode(UpdateRelease.self, from: data)
        guard release.tagName.hasPrefix("v"), ReleaseVersion(release.tagName) != nil,
              release.package != nil, release.signature != nil else { throw UpdateError.invalidRelease }
        return release
        #endif
    }

    func prepare(_ release: UpdateRelease, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let keyString = Bundle.main.object(forInfoDictionaryKey: "UpdatePublicKey") as? String,
              let keyData = Data(base64Encoded: keyString),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else { throw UpdateError.missingKey }
        guard let package = release.package, let signature = release.signature,
              validAsset(package.browserDownloadURL), validAsset(signature.browserDownloadURL) else { throw UpdateError.invalidRelease }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("DNSmartPrint-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        do {
            let delegate = DownloadProgress(report: progress)
            let (download, response) = try await URLSession.shared.download(for: URLRequest(url: package.browserDownloadURL), delegate: delegate)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.invalidResponse }
            let archive = root.appendingPathComponent("update.zip")
            try FileManager.default.moveItem(at: download, to: archive)
            let (signatureData, signatureResponse) = try await URLSession.shared.data(from: signature.browserDownloadURL)
            guard (signatureResponse as? HTTPURLResponse)?.statusCode == 200,
                  key.isValidSignature(signatureData, for: try Data(contentsOf: archive, options: .mappedIfSafe)) else { throw UpdateError.invalidSignature }
            let names = try run("/usr/bin/unzip", ["-Z1", archive.path])
            guard names.split(separator: "\n").allSatisfy({ name in
                !name.hasPrefix("/") && !name.split(separator: "/").contains("..")
            }) else { throw UpdateError.invalidApplication }
            _ = try run("/usr/bin/ditto", ["-x", "-k", archive.path, root.path])
            let app = root.appendingPathComponent("DNSmartPrint.app", isDirectory: true)
            guard let bundle = Bundle(url: app),
                  bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
                  bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == release.version,
                  FileManager.default.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/DNSmartPrint").path)
            else { throw UpdateError.invalidApplication }
            return app
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
    }

    private func validAsset(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "github.com" &&
        url.path.hasPrefix("/diegonunesreis/DNSmartPrint/releases/download/")
    }

    private func run(_ executable: String, _ arguments: [String]) throws -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.commandFailed }
        return String(decoding: output, as: UTF8.self)
    }

    // Stage on the destination volume so the final renames can be rolled back.
    func stageInstallation(app: URL) throws {
        let installed = Bundle.main.bundleURL
        guard installed.pathExtension == "app",
              FileManager.default.isWritableFile(atPath: installed.deletingLastPathComponent().path) else { throw UpdateError.installationUnavailable }
        let staging = installed.deletingLastPathComponent().appendingPathComponent(".DNSmartPrint-update-\(UUID().uuidString)")
        let root = app.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
            let stagedApp = staging.appendingPathComponent("DNSmartPrint.app")
            try FileManager.default.copyItem(at: app, to: stagedApp)
            let helper = root.appendingPathComponent("install.sh")
            try Self.installScript.write(to: helper, atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [helper.path, String(ProcessInfo.processInfo.processIdentifier), installed.path, stagedApp.path, staging.path, root.path]
            try process.run()
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
    }

    private static let installScript = """
    #!/bin/bash
    set -u
    pid="$1"; installed="$2"; staged="$3"; staging="$4"; temporary="$5"
    backup="$staging/previous.app"
    for ((i=0; i<120; i++)); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 1
    done
    if kill -0 "$pid" 2>/dev/null; then
      rm -rf "$staging" "$temporary"
      exit 1
    fi
    if ! mv "$installed" "$backup"; then
      /usr/bin/open "$installed"
      rm -rf "$staging" "$temporary"
      exit 1
    fi
    if mv "$staged" "$installed"; then
      if /usr/bin/open "$installed"; then
        rm -rf "$staging" "$temporary"
        exit 0
      fi
      mv "$installed" "$staged" || exit 1
    fi
    mv "$backup" "$installed" || exit 1
    /usr/bin/open "$installed"
    rm -rf "$staging" "$temporary"
    """
}
