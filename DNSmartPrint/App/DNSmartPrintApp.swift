import SwiftUI
import AppKit
import Combine

@MainActor
final class UpdateController: ObservableObject {
    enum Phase {
        case idle, checking, current, available(UpdateRelease), downloading(Double), ready, failed(String)
    }
    @Published var phase: Phase = .idle
    private var task: Task<Void, Never>?
    private let service = UpdateService()
    private var preparedRoot: URL?

    func check() {
        guard task == nil else { return }
        phase = .checking
        task = Task {
            defer { task = nil }
            do {
                let release = try await service.latestRelease()
                guard let latest = ReleaseVersion(release.tagName),
                      let installed = ReleaseVersion(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") else { throw UpdateError.invalidRelease }
                phase = latest > installed ? .available(release) : .current
            } catch { phase = .failed(error.localizedDescription) }
        }
    }

    func checkAutomatically() async -> Bool {
        guard UserDefaults.standard.bool(forKey: "automaticUpdateChecks") else { return false }
        let last = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date
        guard last == nil || Date().timeIntervalSince(last!) >= 86400 else { return false }
        UserDefaults.standard.set(Date(), forKey: "lastUpdateCheck")
        do {
            let release = try await service.latestRelease()
            guard let latest = ReleaseVersion(release.tagName),
                  let installed = ReleaseVersion(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""),
                  latest > installed, case .idle = phase else { return false }
            phase = .available(release)
            return true
        } catch { return false }
    }

    func install(_ release: UpdateRelease) {
        guard task == nil else { return }
        phase = .downloading(0)
        task = Task { [self] in
            defer { task = nil }
            do {
                let app = try await service.prepare(release) { [weak self] progress in
                    Task { @MainActor in
                        if case .downloading = self?.phase { self?.phase = .downloading(progress) }
                    }
                }
                preparedRoot = app.deletingLastPathComponent()
                try Task.checkCancellation()
                try service.stageInstallation(app: app)
                phase = .ready
                NSApp.terminate(nil)
            } catch {
                if let preparedRoot { try? FileManager.default.removeItem(at: preparedRoot) }
                preparedRoot = nil
                phase = .failed(error is CancellationError || (error as? URLError)?.code == .cancelled ? "Download cancelado." : error.localizedDescription)
            }
        }
    }

    func cancel() { task?.cancel() }
}

struct UpdateCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var controller: UpdateController
    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Verificar atualizações…") {
                openWindow(id: "updates")
                controller.check()
            }
        }
    }
}

struct UpdateView: View {
    @ObservedObject var controller: UpdateController
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Atualizações do DN Smart Print").font(.title2.bold())
            switch controller.phase {
            case .idle:
                Button("Verificar atualizações") { controller.check() }
            case .checking:
                ProgressView("Consultando versões…")
            case .current:
                Text("Você já está usando a versão mais recente.")
                Button("Verificar novamente") { controller.check() }
            case .available(let release):
                Text("Nova versão disponível · \(release.version)").font(.headline)
                Text("Versão instalada · \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")")
                    .foregroundStyle(.secondary)
                if let notes = release.body, !notes.isEmpty {
                    ScrollView { Text(notes).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(maxHeight: 180)
                }
                HStack {
                    Button("Atualizar agora") { controller.install(release) }.buttonStyle(.borderedProminent)
                    Button("Agora não") { NSApp.keyWindow?.close() }
                }
            case .downloading(let progress):
                ProgressView(value: progress) { Text("Baixando atualização…") }
                Button("Cancelar") { controller.cancel() }
            case .ready:
                Text("Reabrindo o aplicativo…")
            case .failed(let message):
                Text(message).foregroundStyle(.red)
                Button("Tentar novamente") { controller.check() }
            }
        }
        .padding(24).frame(width: 460, alignment: .leading)
    }
}

private struct MainWindow: View {
    @ObservedObject var controller: UpdateController
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        MainView().task {
            if await controller.checkAutomatically() { openWindow(id: "updates") }
        }
    }
}

@main
struct DNSmartPrintApp: App {
    @StateObject private var updates = UpdateController()
    var body: some Scene {
        WindowGroup("DN Smart Print") { MainWindow(controller: updates) }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 1120, height: 760)
            .commands { UpdateCommands(controller: updates) }
        Window("Atualizações", id: "updates") { UpdateView(controller: updates) }
            .defaultSize(width: 460, height: 300)
    }
}
