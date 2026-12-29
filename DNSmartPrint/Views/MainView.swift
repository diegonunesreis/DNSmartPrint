import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct MainView: View {
    @AppStorage("dnsMartPrint.theme") var theme = "dark"
    @State var printers: [Printer] = []
    @State var selectedPrinter = "_LABEL_9X20"
    @State var profiles = ProfileStore.standard.load()
    @State var savedProfiles = ProfileStore.standard.load()
    @State var selectedProfileID: UUID?
    @State var pdfURL: URL?
    @State var imageSourceURL: URL?
    @State var documentDisplayName = ""
    @State var originalDocumentPath: String?
    @State var zplPaperWidthMM: Double?
    @State var zplPaperHeightMM: Double?
    @State var zplPaperSizeSource = ""
    @State var zplSourceURL: URL?
    @State var pdfPageDimensionsMM: CGSize?
    @State var customSheetFormatForPDF = false
    @State var zplColumnsOnSheet = 1
    @State var zplOverprintChoice: Bool?
    @State var pendingOverprintURL: URL?
    @State var textOverprintWarning: ZPLRenderingService.TextOverprintSummary?
    @State var prePrintWarnings: [PrePrintWarning] = []
    @State var isShowingPrePrintReview = false
    @State var pendingPrintIsTest = false
    @State var documentLoadToken = UUID()
    @State var previewURL: URL?
    @State var previewToken = UUID()
    @State var candidatePDFs: [URL] = []
    @State var isShowingPDFChooser = false
    @State var status = "Importe um PDF para começar"
    @State var statusIsError = false
    @State var options: [PrinterOption] = []
    @State var optionsForPrinterID: String?
    @State var copies = 1
    @State var pageSelectionMode = "all"
    @State var pageRangeInput = ""
    @State var currentPage = 0
    @State var history = PrintHistoryStore.standard.load()
    @State var searchText = ""
    @State var selectedHistoryJob: PrintJob?
    @State var profilePendingDeletion: PrintProfile?
    @State var isShowingDiscardConfirmation = false
    @State var isShowingSaveConfirmation = false
    @State var isShowingNewProfileSheet = false
    @State var newProfileNameDraft = ""
    @State var newProfileNameError: String?
    @State var isShowingPreferences = false
    @State var isShowingGrid = true
    @State var zoom = 100.0
    @GestureState var placementDrag = CGSize.zero
    @State var hoveredProfileID: UUID?
    @State var isShowingAdvancedDriver = false
    @State var sliderHapticMilestones: [String: Int] = [:]
    @State var sliderHapticLastTimes: [String: TimeInterval] = [:]
    @State var editingProfileID: UUID?
    @State var profileNameDraft = ""
    @FocusState var isProfileNameFocused: Bool
    let cups = CUPSService(runner: FoundationProcessRunner())

    var printerProfiles: [PrintProfile] { profiles.filter { $0.printerID == selectedPrinter } }
    var savedPrinterProfiles: [PrintProfile] { savedProfiles.filter { $0.printerID == selectedPrinter } }
    var profile: Binding<PrintProfile> {
        Binding(get: { printerProfiles.first(where: { $0.id == selectedProfileID }) ?? printerProfiles.first ?? PrintProfile(name: "Padrão", printerID: selectedPrinter) }, set: { updated in
            guard updated.printerID == selectedPrinter,
                  let i = profiles.firstIndex(where: { $0.id == updated.id && $0.printerID == selectedPrinter }) else { return }
            profiles[i] = updated
        })
    }
    var hasUnsavedProfileChanges: Bool { printerProfiles != savedPrinterProfiles }
    var hasUnsavedChangesForOtherPrinters: Bool {
        let printerIDs = Set(profiles.compactMap(\.printerID) + savedProfiles.compactMap(\.printerID))
        return printerIDs.contains { printerID in
            printerID != selectedPrinter
                && profiles.filter { $0.printerID == printerID } != savedProfiles.filter { $0.printerID == printerID }
        }
    }
    var profileSaveStatusText: String {
        if hasUnsavedProfileChanges { return "Alterações não salvas · \(selectedPrinterName)" }
        if hasUnsavedChangesForOtherPrinters { return "Alterações pendentes em outra impressora" }
        return "Perfis salvos · \(selectedPrinterName)"
    }
    var hasAnyUnsavedProfileChanges: Bool { hasUnsavedProfileChanges || hasUnsavedChangesForOtherPrinters }
    var pdfDocument: PDFDocument? { (previewURL ?? pdfURL).flatMap(PDFDocument.init(url:)) }
    var originalPDFDocument: PDFDocument? { imageSourceURL == nil ? pdfURL.flatMap(PDFDocument.init(url:)) : nil }
    var filteredHistory: [PrintJob] { searchText.isEmpty ? history : history.filter { $0.documentName.localizedCaseInsensitiveContains(searchText) } }
    var isLabelPrinter: Bool {
        guard optionsForPrinterID == selectedPrinter else { return true }
        return options.contains { ["OP_PrintDensity", "OP_PrintSpeed", "OP_LabelGAP"].contains($0.name) }
    }
    var sheetMediaOption: PrinterOption? {
        options.first { ["PageSize", "media"].contains($0.name) }
    }
    var selectedSheetMediaValue: String? {
        guard let option = sheetMediaOption else {
            let saved = profile.wrappedValue.driverOptions["media"]
            return saved.flatMap { PaperMediaFormat.resolve($0) == nil ? nil : $0 } ?? PaperMediaFormat.standardSheetFormats[1].cupsValue
        }
        let saved = profile.wrappedValue.driverOptions[option.name]
        if let saved, option.values.contains(saved) { return saved }
        if let defaultValue = option.defaultValue, option.values.contains(defaultValue) { return defaultValue }
        return option.values.first
    }
    var selectedSheetFormat: PaperMediaFormat {
        if !customSheetFormatForPDF,
           let selectedSheetMediaValue,
           let format = PaperMediaFormat.resolve(selectedSheetMediaValue) {
            if profile.wrappedValue.contentPlacement != nil {
                let landscape = profile.wrappedValue.paperLandscape ?? false
                let short = min(format.widthMM, format.heightMM)
                let long = max(format.widthMM, format.heightMM)
                return PaperMediaFormat(title: format.title, widthMM: landscape ? long : short, heightMM: landscape ? short : long)
            }
            if let pdfPageDimensionsMM, pdfPageDimensionsMM.width > pdfPageDimensionsMM.height, format.widthMM < format.heightMM {
                return PaperMediaFormat(title: format.title, widthMM: format.heightMM, heightMM: format.widthMM)
            }
            return format
        }
        if let pdfPageDimensionsMM {
            let format = PaperMediaFormat.fromDimensions(widthMM: pdfPageDimensionsMM.width, heightMM: pdfPageDimensionsMM.height)
            if pdfPageDimensionsMM.width > pdfPageDimensionsMM.height, format.widthMM < format.heightMM {
                return PaperMediaFormat(title: format.title, widthMM: format.heightMM, heightMM: format.widthMM)
            }
            return format
        }
        return PaperMediaFormat.resolve("A4")!
    }
    var effectivePaperWidthMM: Double { zplPaperWidthMM ?? (isLabelPrinter ? profile.wrappedValue.paperWidthMM : selectedSheetFormat.widthMM) }
    var effectivePaperHeightMM: Double { zplPaperHeightMM ?? (isLabelPrinter ? profile.wrappedValue.paperHeightMM : selectedSheetFormat.heightMM) }
    var effectivePaperSizeSource: String {
        if zplPaperWidthMM != nil { return zplPaperSizeSource }
        return isLabelPrinter ? "Tamanho do perfil de etiquetas" : (sheetMediaOption == nil ? "Tamanho detectado no PDF" : "Formato selecionado no driver")
    }
    var palette: PrintPalette { PrintPalette(isDark: theme != "light") }
    var isDarkTheme: Bool { theme != "light" }
    var selectedPrinterName: String { printers.first(where: { $0.id == selectedPrinter })?.displayName ?? selectedPrinter }
    var columnCount: Int { isLabelPrinter ? (zplPaperWidthMM == nil ? max(1, profile.wrappedValue.columns) : max(1, zplColumnsOnSheet)) : 1 }
    var documentPageCount: Int { max(1, pdfDocument?.pageCount ?? 1) }
    var parsedPageSelection: [Int]? {
        guard pageSelectionMode == "custom" else { return nil }
        return parsePageRange(pageRangeInput, pageCount: documentPageCount)
    }
    var selectedPageIndices: [Int] {
        if pageSelectionMode == "custom" { return parsedPageSelection ?? [] }
        return Array(0..<documentPageCount)
    }
    var isPageSelectionValid: Bool { pageSelectionMode == "all" || parsedPageSelection != nil }
    var selectedPageCount: Int { selectedPageIndices.count }
    var estimatedLabelCount: Int { copies * selectedPageCount * columnCount }
    var printItemTitle: String {
        let count = estimatedLabelCount
        let unit = isLabelPrinter ? (count == 1 ? "etiqueta" : "etiquetas") : (count == 1 ? "folha" : "folhas")
        return "\(count) \(unit)"
    }
    var zplLayoutSignature: String {
        let settings = profile.wrappedValue
        let resolution = settings.driverOptions["Resolution"] ?? ""
        return "\(settings.labelWidthMM)|\(settings.paperHeightMM)|\(settings.columns)|\(settings.columnGapMM)|\(resolution)"
    }
    var textOverprintAlertMessage: String {
        guard let warning = textOverprintWarning else {
            return "O arquivo contém textos repetidos em posições quase iguais."
        }
        let examples = warning.examples.isEmpty ? "" : " Exemplo: “" + warning.examples.joined(separator: "”, “") + "”."
        return "Encontramos \(warning.duplicateCount) comando(s) de texto repetido(s) em posições quase iguais. Isso pode deixar as letras mais grossas ou borradas. Deseja removê-los nesta impressão?\(examples)"
    }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            HStack(spacing: 0) {
                sidebar.frame(width: 240)
                Rectangle().fill(palette.line).frame(width: 1)
                workspace.frame(maxWidth: .infinity, maxHeight: .infinity)
                Rectangle().fill(palette.line).frame(width: 1)
                inspector.frame(width: 320)
            }
        }
        .foregroundStyle(palette.text)
        .background(palette.window)
        .tint(palette.blue)
        .preferredColorScheme(isDarkTheme ? .dark : .light)
        .ignoresSafeArea(.container, edges: .top)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in if let url { Task { @MainActor in importDocumentOrFolder(url) } } }
            return true
        }
        .task { discoverPrinters() }
        .onChange(of: theme) { _ in updatePreview() }
        .onChange(of: profile.wrappedValue) { _ in updatePreview() }
        .onChange(of: optionsForPrinterID) { _ in
            selectSheetMediaForPDF()
            updatePreview()
        }
        .onChange(of: zplLayoutSignature) { _ in if let zplSourceURL { loadDocument(zplSourceURL, overprintChoice: zplOverprintChoice) } }
        .frame(minWidth: 1120, minHeight: 720)
        .confirmationDialog("Excluir perfil?", isPresented: Binding(get: { profilePendingDeletion != nil }, set: { if !$0 { profilePendingDeletion = nil } }), titleVisibility: .visible) {
            Button("Excluir \(profilePendingDeletion?.name ?? "perfil")", role: .destructive) { if let item = profilePendingDeletion { deleteProfile(item) }; profilePendingDeletion = nil }
            Button("Cancelar", role: .cancel) { profilePendingDeletion = nil }
        } message: { Text("O preset será excluído definitivamente desta impressora. Esta ação não pode ser desfeita.") }
        .confirmationDialog("Descartar alterações de \(selectedPrinterName)?", isPresented: $isShowingDiscardConfirmation, titleVisibility: .visible) {
            Button("Descartar alterações desta impressora", role: .destructive) { discardProfileChanges() }
            Button("Continuar editando", role: .cancel) { }
        } message: { Text("Os presets de \(selectedPrinterName) voltarão à última versão salva. Alterações em outras impressoras serão preservadas.") }
        .confirmationDialog("Salvar presets de \(selectedPrinterName)?", isPresented: $isShowingSaveConfirmation, titleVisibility: .visible) {
            Button("Salvar para esta impressora") { saveProfiles() }
            Button("Cancelar", role: .cancel) { }
        } message: { Text("Somente os presets desta impressora serão atualizados. Alterações pendentes em outras impressoras continuarão separadas.") }
        .sheet(isPresented: $isShowingNewProfileSheet) { newProfileSheet }
        .alert("Sobreposição de texto detectada", isPresented: Binding(get: { textOverprintWarning != nil }, set: { if !$0, pendingOverprintURL != nil { resolveTextOverprint(remove: false) } })) {
            Button("Remover sobreposições", action: { resolveTextOverprint(remove: true) })
            Button("Manter como está", role: .cancel, action: { resolveTextOverprint(remove: false) })
        } message: { Text(textOverprintAlertMessage) }
        .confirmationDialog("Revisão antes da impressão", isPresented: $isShowingPrePrintReview, titleVisibility: .visible) {
            Button("Imprimir mesmo assim") {
                let isTest = pendingPrintIsTest
                prePrintWarnings = []
                startPrintDocument(test: isTest)
            }
            Button("Voltar para ajustar", role: .cancel) { prePrintWarnings = [] }
        } message: { Text(prePrintWarnings.map { "\($0.title): \($0.message)" }.joined(separator: "\n\n")) }
        .sheet(isPresented: $isShowingPDFChooser) {
            NavigationStack {
                List(candidatePDFs, id: \.self) { url in
                    Button {
                        isShowingPDFChooser = false
                        loadDocument(url)
                    } label: {
                        HStack {
                            Image(systemName: ["png", "jpg", "jpeg"].contains(url.pathExtension.lowercased()) ? "photo" : (url.pathExtension.lowercased() == "pdf" ? "doc.richtext" : "doc.text"))
                            VStack(alignment: .leading) {
                                Text(url.lastPathComponent)
                                Text(url.deletingLastPathComponent().lastPathComponent).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                .navigationTitle("Arquivos para importar")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { isShowingPDFChooser = false } } }
                .frame(minWidth: 420, minHeight: 320)
            }
        }
        .sheet(item: $selectedHistoryJob) { job in
            VStack(alignment: .leading, spacing: 14) {
                Text(job.documentName).font(.title2)
                LabeledContent("Data", value: job.createdAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Impressora", value: job.printerID)
                LabeledContent("Perfil", value: job.profileName)
                LabeledContent("Páginas / cópias", value: "\(job.pageCount) / \(job.copies)")
                LabeledContent("Trabalho CUPS", value: job.cupsResponse)
                HStack { Spacer(); Button("Fechar") { selectedHistoryJob = nil }; Button("Reimprimir", systemImage: "printer") { selectedHistoryJob = nil; reprint(job) }.buttonStyle(.borderedProminent) }
            }.padding(24).frame(width: 420)
        }
        .sheet(isPresented: $isShowingPreferences) { preferencesSheet }
    }
}
