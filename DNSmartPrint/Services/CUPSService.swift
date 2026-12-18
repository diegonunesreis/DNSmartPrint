import Foundation

public struct CUPSService: Sendable {
    let runner: ProcessRunning
    let lp = URL(fileURLWithPath: "/usr/bin/lp")
    let lpstat = URL(fileURLWithPath: "/usr/bin/lpstat")
    let lpoptions = URL(fileURLWithPath: "/usr/bin/lpoptions")
    let open = URL(fileURLWithPath: "/usr/bin/open")

    public init(runner: ProcessRunning) { self.runner = runner }

    public func printers() throws -> [Printer] {
        let namesResult = try runner.run(lpstat, arguments: ["-e"])
        guard namesResult.status == 0 else { throw CUPSError.command(namesResult.stderr) }
        let names = namesResult.stdout
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("lpstat:") }

        let defaultResult = try? runner.run(lpstat, arguments: ["-d"])
        let defaultName = defaultResult.flatMap { $0.status == 0 ? Self.parseDefaultPrinter($0.stdout) : nil }
        if !names.isEmpty {
            return names.map { name in
                Printer(id: name, displayName: name.replacingOccurrences(of: "_", with: " "), isDefault: name == defaultName)
            }
        }

        // Some CUPS versions do not support `lpstat -e`; use the verbose listing as fallback.
        let verbose = try runner.run(lpstat, arguments: ["-p", "-d"])
        guard verbose.status == 0 else { throw CUPSError.command(verbose.stderr) }
        return Self.parsePrinters(verbose.stdout)
    }

    public func options(for printer: String) throws -> [PrinterOption] {
        let result = try runner.run(lpoptions, arguments: ["-p", printer, "-l"])
        guard result.status == 0 else { throw CUPSError.command(result.stderr) }
        return Self.parseOptions(result.stdout)
    }

    public func openPrintQueue(for printer: String) throws -> PrintQueueOpenResult {
        let queueProxy = try? runner.run(open, arguments: ["-a", "PrinterProxy", "--args", "-P", printer])
        if queueProxy?.status == 0 { return .nativeQueue }

        // PrinterProxy is not installed on many current macOS setups. Fall back
        // to the supported Printers & Scanners pane rather than surfacing a
        // generic launch error.
        let settingsURL = "x-apple.systempreferences:com.apple.Print-Scan-Settings.extension"
        let settings = try runner.run(open, arguments: [settingsURL])
        guard settings.status == 0 else {
            let details = settings.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw CUPSError.command(details.isEmpty ? "Não foi possível abrir as configurações de impressoras do macOS." : details)
        }
        return .printerSettings
    }

    public func printPDF(_ url: URL, printer: String, options: [(String, String)], copies: Int = 1) throws -> String {
        let args = Self.printArguments(url: url, printer: printer, options: options, copies: copies)
        let result = try runner.run(lp, arguments: args)
        guard result.status == 0 else { throw CUPSError.command(result.stderr) }
        return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func printArguments(url: URL, printer: String, options: [(String, String)], copies: Int = 1) -> [String] {
        var arguments = ["-d", printer, "-n", "\(max(1, copies))"]
        for (key, value) in options {
            arguments += ["-o", value.isEmpty ? key : "\(key)=\(value)"]
        }
        arguments.append(url.path)
        return arguments
    }

    public static func parsePrinters(_ text: String) -> [Printer] {
        let lines = text.components(separatedBy: .newlines)
        let defaultName = parseDefaultPrinter(text)
        return lines.compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.lowercased().hasPrefix("printer "), let name = trimmed.split(whereSeparator: \.isWhitespace).dropFirst().first else { return nil }
            let id = String(name)
            return Printer(id: id, displayName: id.replacingOccurrences(of: "_", with: " "), isDefault: id == defaultName)
        }
    }

    static func parseDefaultPrinter(_ text: String) -> String? {
        for line in text.components(separatedBy: .newlines) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[line.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { return name }
        }
        return nil
    }

    public static func parseOptions(_ text: String) -> [PrinterOption] {
        text.components(separatedBy: .newlines).compactMap { line in
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let header = String(line[..<colon])
            let headerParts = header.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            let name = String(headerParts.first ?? "")
            let displayName = headerParts.count > 1 ? String(headerParts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : nil
            let tokens = line[line.index(after: colon)...].split(whereSeparator: \.isWhitespace).map(String.init)
            var defaultValue: String?
            let values = tokens.map { token -> String in
                guard token.hasPrefix("*") else { return token }
                let value = String(token.dropFirst()); defaultValue = value; return value
            }
            return name.isEmpty ? nil : PrinterOption(name: name, displayName: displayName?.isEmpty == false ? displayName : nil, defaultValue: defaultValue, values: values)
        }
    }
}

public enum PrintQueueOpenResult: Sendable {
    case nativeQueue
    case printerSettings
}

public enum CUPSError: Error, Sendable, LocalizedError {
    case command(String)

    public var errorDescription: String? {
        switch self {
        case .command(let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "O comando de impressão falhou sem informar detalhes." : trimmed
        }
    }
}
