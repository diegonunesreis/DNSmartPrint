import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct MainView: View {
    @AppStorage("dnsMartPrint.theme") private var theme = "dark"
    @State private var printers: [Printer] = []
    @State private var selectedPrinter = "_LABEL_9X20"
    @State private var profiles = ProfileStore.standard.load()
    @State private var savedProfiles = ProfileStore.standard.load()
    @State private var selectedProfileID: UUID?
    @State private var pdfURL: URL?
    @State private var documentDisplayName = ""
    @State private var originalDocumentPath: String?
    @State private var zplPaperWidthMM: Double?
    @State private var zplPaperHeightMM: Double?
    @State private var zplPaperSizeSource = ""
    @State private var zplSourceURL: URL?
    @State private var pdfPageDimensionsMM: CGSize?
    @State private var customSheetFormatForPDF = false
    @State private var zplTextStyle: ZPLRenderingService.TextStyle = .original
    @State private var zplColumnsOnSheet = 1
    @State private var zplOverprintChoice: Bool?
    @State private var pendingOverprintURL: URL?
    @State private var textOverprintWarning: ZPLRenderingService.TextOverprintSummary?
    @State private var documentLoadToken = UUID()
    @State private var previewURL: URL?
    @State private var previewToken = UUID()
    @State private var candidatePDFs: [URL] = []
    @State private var isShowingPDFChooser = false
    @State private var status = "Importe um PDF para começar"
    @State private var statusIsError = false
    @State private var options: [PrinterOption] = []
    @State private var optionsForPrinterID: String?
    @State private var copies = 1
    @State private var pageSelectionMode = "all"
    @State private var pageRangeInput = ""
    @State private var currentPage = 0
    @State private var history = PrintHistoryStore.standard.load()
    @State private var searchText = ""
    @State private var selectedHistoryJob: PrintJob?
    @State private var profilePendingDeletion: PrintProfile?
    @State private var isShowingDiscardConfirmation = false
    @State private var isShowingSaveConfirmation = false
    @State private var isShowingNewProfileSheet = false
    @State private var newProfileNameDraft = ""
    @State private var newProfileNameError: String?
    @State private var isShowingPreferences = false
    @State private var isShowingGrid = true
    @State private var zoom = 100.0
    @State private var hoveredProfileID: UUID?
    @State private var isShowingAdvancedDriver = false
    @State private var editingProfileID: UUID?
    @State private var profileNameDraft = ""
    @FocusState private var isProfileNameFocused: Bool
    private let cups = CUPSService(runner: FoundationProcessRunner())

    private var profile: Binding<PrintProfile> {
        Binding(get: { profiles.first(where: { $0.id == selectedProfileID }) ?? profiles.first ?? PrintProfile(name: "Mercado Livre Full") }, set: { updated in
            guard let i = profiles.firstIndex(where: { $0.id == updated.id }) else { return }
            profiles[i] = updated
        })
    }
    private var hasUnsavedProfileChanges: Bool { profiles != savedProfiles }
    private var pdfDocument: PDFDocument? { (previewURL ?? pdfURL).flatMap(PDFDocument.init(url:)) }
    private var originalPDFDocument: PDFDocument? { pdfURL.flatMap(PDFDocument.init(url:)) }
    private var filteredHistory: [PrintJob] { searchText.isEmpty ? history : history.filter { $0.documentName.localizedCaseInsensitiveContains(searchText) } }
    private var isLabelPrinter: Bool {
        guard optionsForPrinterID == selectedPrinter else { return true }
        return options.contains { ["OP_PrintDensity", "OP_PrintSpeed", "OP_LabelGAP"].contains($0.name) }
    }
    private var sheetMediaOption: PrinterOption? {
        options.first { ["PageSize", "media"].contains($0.name) }
    }
    private var selectedSheetMediaValue: String? {
        guard let option = sheetMediaOption else {
            let saved = profile.wrappedValue.driverOptions["media"]
            return saved.flatMap { PaperMediaFormat.resolve($0) == nil ? nil : $0 } ?? PaperMediaFormat.standardSheetFormats[1].cupsValue
        }
        let saved = profile.wrappedValue.driverOptions[option.name]
        if let saved, option.values.contains(saved) { return saved }
        if let defaultValue = option.defaultValue, option.values.contains(defaultValue) { return defaultValue }
        return option.values.first
    }
    private var selectedSheetFormat: PaperMediaFormat {
        if !customSheetFormatForPDF,
           let selectedSheetMediaValue,
           let format = PaperMediaFormat.resolve(selectedSheetMediaValue) {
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
    private var effectivePaperWidthMM: Double { zplPaperWidthMM ?? (isLabelPrinter ? profile.wrappedValue.paperWidthMM : selectedSheetFormat.widthMM) }
    private var effectivePaperHeightMM: Double { zplPaperHeightMM ?? (isLabelPrinter ? profile.wrappedValue.paperHeightMM : selectedSheetFormat.heightMM) }
    private var effectivePaperSizeSource: String {
        if zplPaperWidthMM != nil { return zplPaperSizeSource }
        return isLabelPrinter ? "Tamanho do perfil de etiquetas" : (sheetMediaOption == nil ? "Tamanho detectado no PDF" : "Formato selecionado no driver")
    }
    private var palette: PrintPalette { PrintPalette(isDark: theme != "light") }
    private var isDarkTheme: Bool { theme != "light" }
    private var selectedPrinterName: String { printers.first(where: { $0.id == selectedPrinter })?.displayName ?? selectedPrinter }
    private var columnCount: Int { isLabelPrinter ? (zplPaperWidthMM == nil ? max(1, profile.wrappedValue.columns) : max(1, zplColumnsOnSheet)) : 1 }
    private var documentPageCount: Int { max(1, pdfDocument?.pageCount ?? 1) }
    private var parsedPageSelection: [Int]? {
        guard pageSelectionMode == "custom" else { return nil }
        return parsePageRange(pageRangeInput, pageCount: documentPageCount)
    }
    private var selectedPageIndices: [Int] {
        if pageSelectionMode == "custom" { return parsedPageSelection ?? [] }
        return Array(0..<documentPageCount)
    }
    private var isPageSelectionValid: Bool { pageSelectionMode == "all" || parsedPageSelection != nil }
    private var selectedPageCount: Int { selectedPageIndices.count }
    private var estimatedLabelCount: Int { copies * selectedPageCount * columnCount }
    private var printItemTitle: String {
        let count = estimatedLabelCount
        let unit = isLabelPrinter ? (count == 1 ? "etiqueta" : "etiquetas") : (count == 1 ? "folha" : "folhas")
        return "\(count) \(unit)"
    }
    private var zplLayoutSignature: String {
        let settings = profile.wrappedValue
        let resolution = settings.driverOptions["Resolution"] ?? ""
        return "\(settings.labelWidthMM)|\(settings.paperHeightMM)|\(settings.columns)|\(settings.columnGapMM)|\(resolution)"
    }
    private var textOverprintAlertMessage: String {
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
        .task { selectedProfileID = selectedProfileID ?? profiles.first?.id; discoverPrinters() }
        .onChange(of: theme) { _ in updatePreview() }
        .onChange(of: profile.wrappedValue) { _ in updatePreview() }
        .onChange(of: optionsForPrinterID) { _ in
            selectSheetMediaForPDF()
            updatePreview()
        }
        .onChange(of: zplLayoutSignature) { _ in if let zplSourceURL { loadDocument(zplSourceURL, overprintChoice: zplOverprintChoice) } }
        .onChange(of: zplTextStyle) { _ in if let zplSourceURL { loadDocument(zplSourceURL, overprintChoice: zplOverprintChoice) } }
        .frame(minWidth: 1120, minHeight: 720)
        .confirmationDialog("Excluir perfil?", isPresented: Binding(get: { profilePendingDeletion != nil }, set: { if !$0 { profilePendingDeletion = nil } }), titleVisibility: .visible) {
            Button("Excluir \(profilePendingDeletion?.name ?? "perfil")", role: .destructive) { if let item = profilePendingDeletion { deleteProfile(item) }; profilePendingDeletion = nil }
            Button("Cancelar", role: .cancel) { profilePendingDeletion = nil }
        } message: { Text("Esta ação remove apenas o perfil e suas configurações salvas.") }
        .confirmationDialog("Descartar alterações não salvas?", isPresented: $isShowingDiscardConfirmation, titleVisibility: .visible) {
            Button("Descartar alterações", role: .destructive) { discardProfileChanges() }
            Button("Continuar editando", role: .cancel) { }
        } message: { Text("Todos os perfis voltarão à última versão salva.") }
        .confirmationDialog("Salvar alterações dos presets?", isPresented: $isShowingSaveConfirmation, titleVisibility: .visible) {
            Button("Salvar alterações") { saveProfiles() }
            Button("Cancelar", role: .cancel) { }
        } message: { Text("Os presets alterados serão atualizados permanentemente.") }
        .sheet(isPresented: $isShowingNewProfileSheet) { newProfileSheet }
        .alert("Sobreposição de texto detectada", isPresented: Binding(get: { textOverprintWarning != nil }, set: { if !$0, pendingOverprintURL != nil { resolveTextOverprint(remove: false) } })) {
            Button("Remover sobreposições", action: { resolveTextOverprint(remove: true) })
            Button("Manter como está", role: .cancel, action: { resolveTextOverprint(remove: false) })
        } message: { Text(textOverprintAlertMessage) }
        .sheet(isPresented: $isShowingPDFChooser) {
            NavigationStack {
                List(candidatePDFs, id: \.self) { url in
                    Button {
                        isShowingPDFChooser = false
                        loadDocument(url)
                    } label: {
                        HStack {
                            Image(systemName: url.pathExtension.lowercased() == "pdf" ? "doc.richtext" : "doc.text")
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

    private var titleBar: some View {
        ZStack {
            palette.sidebar
            Text("DN Smart Print")
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                Spacer()
                Button { theme = isDarkTheme ? "light" : "dark" } label: {
                    Image(systemName: isDarkTheme ? "sun.max" : "moon")
                        .font(.system(size: 14, weight: .regular))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help(isDarkTheme ? "Usar modo claro" : "Usar modo escuro")
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 38)
        .overlay(alignment: .bottom) { palette.line.frame(height: 1) }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(palette.muted)
                TextField("Buscar no histórico", text: $searchText).textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(palette.dim) }.buttonStyle(.plain)
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.line, lineWidth: 1))
            .padding(.bottom, 17)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    sidebarSectionTitle("Impressoras") {
                        iconButton("arrow.clockwise", help: "Atualizar impressoras") { discoverPrinters() }
                    }
                    VStack(spacing: 2) {
                        if printers.isEmpty {
                            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Buscando impressoras…").foregroundStyle(palette.muted) }
                                .font(.system(size: 12)).padding(.horizontal, 9).frame(maxWidth: .infinity, alignment: .leading).frame(height: 36)
                        } else {
                            ForEach(printers) { printer in
                                let selected = printer.id == selectedPrinter
                                Button {
                                    selectedPrinter = printer.id
                                    refreshOptions()
                                } label: {
                                    HStack(spacing: 9) {
                                        Image(systemName: "printer").font(.system(size: 15)).foregroundStyle(selected ? palette.selected : palette.muted).frame(width: 18)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(printer.displayName).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                            if selected { Text("Disponível").font(.system(size: 11)).foregroundStyle(palette.selected) }
                                        }
                                        Spacer(minLength: 2)
                                        if selected { Circle().fill(palette.green).frame(width: 7, height: 7) }
                                    }
                                    .padding(.horizontal, 9).frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: selected ? 50 : 38)
                                    .background(selected ? palette.select : .clear, in: RoundedRectangle(cornerRadius: 7))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(printer.isDefault ? "Impressora padrão do macOS" : printer.displayName)
                            }
                        }
                    }

                    sidebarDivider
                    sidebarSectionTitle("Perfis de impressão") {
                        iconButton("plus", help: "Novo perfil") { createProfile() }
                    }
                    VStack(spacing: 3) {
                        ForEach(profiles) { item in profileRow(item) }
                    }

                    sidebarDivider
                    sidebarSectionTitle("Histórico") {
                        iconButton("trash", help: "Limpar histórico", disabled: history.isEmpty) { history = []; try? PrintHistoryStore.standard.save(history) }
                    }
                    if !filteredHistory.isEmpty {
                        Text("HOJE").font(.system(size: 10, weight: .semibold)).tracking(0.7).foregroundStyle(palette.dim).padding(.horizontal, 8).padding(.top, 1)
                        VStack(spacing: 2) {
                            ForEach(filteredHistory.prefix(30)) { job in
                                Button { selectedHistoryJob = job } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "doc.text").font(.system(size: 14)).foregroundStyle(palette.muted).frame(width: 17)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(job.documentName).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                                            Text("\(job.createdAt.formatted(date: .omitted, time: .shortened)) · \(job.copies) cópia(s)")
                                                .font(.system(size: 10.5)).foregroundStyle(palette.muted).lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 7).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("Ver detalhes e reimprimir")
                            }
                        }
                    } else {
                        Text(searchText.isEmpty ? "Nenhuma impressão registrada" : "Nenhum registro")
                            .font(.system(size: 11)).foregroundStyle(palette.dim).padding(.horizontal, 8).padding(.vertical, 8)
                    }
                    Button { if let last = history.first { reprint(last) } } label: {
                        Label("Repetir última impressão", systemImage: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8).padding(.vertical, 8)
                    }
                    .buttonStyle(.plain).foregroundStyle(history.isEmpty ? palette.dim : palette.muted).disabled(history.isEmpty)
                }
                .padding(.horizontal, 1).padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)

            palette.line.frame(height: 1)
            HStack {
                Button { isShowingPreferences = true } label: {
                    Label("Preferências", systemImage: "gearshape")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(palette.muted)
                }.buttonStyle(.plain)
                Spacer()
                Text("v1.0").font(.system(size: 10)).foregroundStyle(palette.dim)
            }
            .padding(.horizontal, 8).padding(.vertical, 10)
        }
        .padding(.horizontal, 10).padding(.top, 13)
        .background(palette.sidebar)
    }

    private func profileRow(_ item: PrintProfile) -> some View {
        let selected = item.id == selectedProfileID
        return HStack(spacing: 4) {
            Group {
                if editingProfileID == item.id {
                    HStack(spacing: 8) {
                        Image(systemName: "slider.horizontal.3").foregroundStyle(palette.accent)
                        TextField("Nome do perfil", text: $profileNameDraft)
                            .textFieldStyle(.plain).focused($isProfileNameFocused)
                            .onSubmit(commitProfileRename).onExitCommand(perform: cancelProfileRename)
                            .onChange(of: isProfileNameFocused) { focused in if !focused, editingProfileID == item.id { commitProfileRename() } }
                    }.padding(.horizontal, 9).frame(minHeight: 50)
                } else {
                    Button { selectedProfileID = item.id } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "slider.horizontal.3").font(.system(size: 15)).foregroundStyle(selected ? palette.accent : palette.muted).frame(width: 18)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                Text("\(Int(item.labelWidthMM)) × \(Int(item.paperHeightMM)) mm · \(item.columns) \(item.columns == 1 ? "coluna" : "colunas")")
                                    .font(.system(size: 10.5)).foregroundStyle(palette.muted).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            if selected { Image(systemName: "checkmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(palette.selected) }
                        }
                        .padding(.horizontal, 9).frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 52)
                        .background(selected ? palette.surface : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(alignment: .leading) { if selected { RoundedRectangle(cornerRadius: 2).fill(palette.accent).frame(width: 2).padding(.vertical, 3) } }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .simultaneousGesture(TapGesture(count: 2).onEnded { beginProfileRename(item) })
                    .help("Clique duas vezes para renomear")
                }
            }
            if hoveredProfileID == item.id || selected {
                iconButton("trash", help: "Excluir perfil", disabled: profiles.count <= 1) { profilePendingDeletion = item }
                    .accessibilityLabel("Excluir perfil \(item.name)")
            }
        }
        .onHover { hoveredProfileID = $0 ? item.id : (hoveredProfileID == item.id ? nil : hoveredProfileID) }
    }

    private var sidebarDivider: some View {
        palette.line.frame(height: 1).padding(.horizontal, 4).padding(.vertical, 1)
    }

    private func sidebarSectionTitle<Actions: View>(_ title: String, @ViewBuilder actions: () -> Actions) -> some View {
        HStack {
            Text(title.uppercased()).font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(palette.muted)
            Spacer(minLength: 2)
            actions()
        }
        .padding(.horizontal, 4)
    }

    private func iconButton(_ symbol: String, help: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.muted).frame(width: 25, height: 25)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).disabled(disabled).opacity(disabled ? 0.45 : 1)
    }

    private var workspace: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Preparação de impressão").font(.system(size: 21, weight: .bold, design: .default)).tracking(-0.45)
                    Text("Importe, ajuste e imprima suas etiquetas.").font(.system(size: 12)).foregroundStyle(palette.muted)
                }
                Spacer()
            }
            .padding(.bottom, 16)

            HStack(spacing: 8) {
                surfaceButton(action: importDocument) {
                    Label("Importar PDF ou ZPL", systemImage: "plus")
                }
                if !documentDisplayName.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: documentDisplayName.lowercased().hasSuffix(".pdf") ? "doc.richtext" : "doc.text")
                        Text(documentDisplayName).lineLimit(1).truncationMode(.middle)
                    }
                    .font(.system(size: 12)).foregroundStyle(palette.muted).frame(maxWidth: 200, alignment: .leading)
                }
                Spacer(minLength: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Documento").font(.system(size: 10)).foregroundStyle(palette.muted)
                    Text(documentSizeDescription).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                }
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.line, lineWidth: 1))
                .help(effectivePaperSizeSource)
            }
            .padding(.bottom, 12)

            labelCanvas.frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.line, lineWidth: 1))

            HStack(spacing: 7) {
                Button { currentPage = max(0, currentPage - 1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain).foregroundStyle(currentPage > 0 ? palette.muted : palette.dim).disabled(currentPage == 0)
                Text(pdfDocument.map { "Página \(currentPage + 1) de \($0.pageCount)" } ?? "Página 1 de 1")
                    .font(.system(size: 11)).foregroundStyle(palette.muted).monospacedDigit()
                Button { currentPage = min((pdfDocument?.pageCount ?? 1) - 1, currentPage + 1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.plain).foregroundStyle(currentPage + 1 < (pdfDocument?.pageCount ?? 1) ? palette.muted : palette.dim).disabled(currentPage + 1 >= (pdfDocument?.pageCount ?? 1))
                Spacer()
                Text(pdfURL == nil ? "Pré-visualização do documento" : (pdfURL?.pathExtension.uppercased() == "PDF" ? "PDF · prévia" : "ZPL · conversão local"))
                    .font(.system(size: 11)).foregroundStyle(palette.muted)
            }
            .padding(.horizontal, 3).padding(.vertical, 10)

            HStack(spacing: 7) {
                Circle().fill(statusIsError ? palette.red : palette.green).frame(width: 7, height: 7)
                Text(status).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 10)
                Text(selectedPrinter.isEmpty ? "Nenhuma impressora" : "Impressora · \(selectedPrinterName)").lineLimit(1)
            }
            .font(.system(size: 11)).foregroundStyle(statusIsError ? palette.red : palette.muted)
            .padding(.vertical, 9)
            .overlay(alignment: .top) { palette.line.frame(height: 1) }
        }
        .padding(.horizontal, 22).padding(.top, 17).padding(.bottom, 0)
        .background(palette.window)
    }

    private var documentSizeDescription: String {
        guard let page = originalPDFDocument?.page(at: currentPage) else {
            return "\(Int(effectivePaperWidthMM)) × \(Int(effectivePaperHeightMM)) mm"
        }
        let bounds = page.bounds(for: .mediaBox)
        if let pdfURL, let dimensions = PDFLayoutService.pageSizeMM(at: pdfURL, pageIndex: currentPage) {
            return "\(Int(dimensions.width.rounded())) × \(Int(dimensions.height.rounded())) mm"
        }
        return "\(Int((bounds.width * 25.4 / 72).rounded())) × \(Int((bounds.height * 25.4 / 72).rounded())) mm"
    }

    private var labelCanvas: some View {
        GeometryReader { geometry in
            let widthMM = max(1, effectivePaperWidthMM)
            let heightMM = max(1, effectivePaperHeightMM)
            let fit = min((geometry.size.width - 60) / widthMM, (geometry.size.height - 88) / heightMM, 9)
            let scale = max(0.05, fit) * zoom / 100
            let pageWidth = max(25, widthMM * scale)
            let pageHeight = max(25, heightMM * scale)

            ZStack {
                palette.canvas
                if isShowingGrid { canvasGrid }
                if let document = pdfDocument, document.pageCount > 0 {
                    VStack(spacing: 10) {
                        dimensionBracket(widthMM: widthMM, width: pageWidth)
                        PDFKitView(document: document, pageIndex: min(currentPage, document.pageCount - 1))
                            .id(isDarkTheme)
                            .frame(width: pageWidth, height: pageHeight)
                            .background(Color.white)
                            .shadow(color: palette.shadow, radius: 8, x: 0, y: 4)
                            .overlay(Rectangle().stroke(Color.black.opacity(0.12), lineWidth: 0.6))
                        Text(isLabelPrinter
                             ? "\(columnCount) \(columnCount == 1 ? "coluna" : "colunas") · \(Int(widthMM / Double(columnCount))) × \(Int(heightMM)) mm"
                             : "\(selectedSheetFormat.title) · \(Int(widthMM.rounded())) × \(Int(heightMM.rounded())) mm")
                            .font(.system(size: 11)).foregroundStyle(palette.muted).lineLimit(1)
                    }
                    .position(x: geometry.size.width / 2 + 9, y: geometry.size.height / 2 + 8)
                } else {
                    VStack(spacing: 9) {
                        Image(systemName: "doc.viewfinder").font(.system(size: 34, weight: .light)).foregroundStyle(palette.dim)
                        Text("Nenhum documento carregado").font(.system(size: 16, weight: .semibold))
                        Text("Arraste um PDF ou ZPL para cá, ou importe um arquivo.").font(.system(size: 12)).foregroundStyle(palette.muted)
                        surfaceButton(action: importDocument) { Label("Selecionar PDF ou ZPL…", systemImage: "folder") }
                            .padding(.top, 3)
                    }
                    .multilineTextAlignment(.center)
                    .position(x: geometry.size.width / 2 + 9, y: geometry.size.height / 2)
                }

                if isShowingGrid {
                    rulerHorizontal(widthMM: widthMM, canvasWidth: geometry.size.width)
                        .frame(height: 18).frame(maxHeight: .infinity, alignment: .top)
                    rulerVertical(heightMM: heightMM, canvasHeight: geometry.size.height)
                        .frame(width: 18).frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack {
                    HStack {
                        Spacer()
                        iconButton(isShowingGrid ? "grid" : "square.grid.3x3", help: "Alternar grade") { isShowingGrid.toggle() }
                            .padding(5).background(palette.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 6))
                    }
                    Spacer()
                    HStack(spacing: 3) {
                        iconButton("minus", help: "Reduzir zoom") { zoom = max(40, zoom - 10) }
                        Text("\(Int(zoom))%").font(.system(size: 11)).monospacedDigit().frame(width: 44)
                        iconButton("plus", help: "Ampliar zoom") { zoom = min(200, zoom + 10) }
                        iconButton("viewfinder", help: "Ajustar à janela") { zoom = 100 }
                    }
                    .padding(4).background(palette.surface, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.line, lineWidth: 1))
                    .shadow(color: palette.shadow, radius: 4, x: 0, y: 2)
                }
                .padding(.top, 25).padding(.bottom, 11).padding(.horizontal, 10)
            }
        }
    }

    private var canvasGrid: some View {
        Canvas { context, size in
            var path = Path()
            stride(from: 0.0, through: size.width, by: 24).forEach { x in path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)) }
            stride(from: 0.0, through: size.height, by: 24).forEach { y in path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)) }
            context.stroke(path, with: .color(palette.grid), lineWidth: 0.6)
        }
        .allowsHitTesting(false)
    }

    private func dimensionBracket(widthMM: Double, width: Double) -> some View {
        HStack(spacing: 8) {
            Rectangle().fill(palette.dim).frame(height: 1).overlay(alignment: .leading) { Rectangle().fill(palette.dim).frame(width: 1, height: 6) }
            Text("\(Int(widthMM)) mm").font(.system(size: 11)).foregroundStyle(palette.muted)
            Rectangle().fill(palette.dim).frame(height: 1).overlay(alignment: .trailing) { Rectangle().fill(palette.dim).frame(width: 1, height: 6) }
        }
        .frame(width: width)
    }

    private func rulerHorizontal(widthMM: Double, canvasWidth: Double) -> some View {
        let step = widthMM > 120 ? 20 : 10
        let values = Array(stride(from: 0, through: Int(widthMM), by: step))
        return GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                palette.canvas.opacity(0.93)
                Path { path in
                    for x in stride(from: 18.0, through: proxy.size.width, by: 12) {
                        path.move(to: CGPoint(x: x, y: 13)); path.addLine(to: CGPoint(x: x, y: 18))
                    }
                }.stroke(palette.line, lineWidth: 0.6)
                ForEach(values, id: \.self) { value in
                    Text("\(value)").font(.system(size: 9)).foregroundStyle(palette.dim)
                        .position(x: 18 + (proxy.size.width - 22) * CGFloat(value) / max(1, widthMM), y: 7)
                }
            }
            .overlay(alignment: .bottom) { palette.line.frame(height: 1) }
        }
        .padding(.leading, 18).allowsHitTesting(false)
    }

    private func rulerVertical(heightMM: Double, canvasHeight: Double) -> some View {
        let step = heightMM > 80 ? 25 : 10
        let values = Array(stride(from: 0, through: Int(heightMM), by: step))
        return GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                palette.canvas.opacity(0.93)
                Path { path in
                    for y in stride(from: 0.0, through: proxy.size.height, by: 12) {
                        path.move(to: CGPoint(x: 13, y: y)); path.addLine(to: CGPoint(x: 18, y: y))
                    }
                }.stroke(palette.line, lineWidth: 0.6)
                ForEach(values, id: \.self) { value in
                    Text("\(value)").font(.system(size: 9)).foregroundStyle(palette.dim)
                        .position(x: 7, y: 18 + (proxy.size.height - 22) * CGFloat(value) / max(1, heightMM))
                }
            }
            .overlay(alignment: .trailing) { palette.line.frame(width: 1) }
        }
        .padding(.top, 18).allowsHitTesting(false)
    }

    private var inspector: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Configurações").font(.system(size: 14, weight: .semibold))
                Spacer(minLength: 4)
                if hasUnsavedProfileChanges {
                    iconButton("arrow.uturn.backward", help: "Descartar alterações não salvas") {
                        isShowingDiscardConfirmation = true
                    }
                }
                iconButton("arrow.clockwise", help: "Restaurar os padrões originais desta predefinição") { restoreProfileDefaults() }
                HStack(spacing: 0) {
                    Button { isShowingSaveConfirmation = true } label: {
                        Label("Salvar", systemImage: "square.and.arrow.down")
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.leading, 11).padding(.trailing, 9).padding(.vertical, 9)
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasUnsavedProfileChanges)
                    .opacity(hasUnsavedProfileChanges ? 1 : 0.55)
                    Rectangle().fill(Color.white.opacity(0.24)).frame(width: 1, height: 18)
                    Menu {
                        Button("Salvar como novo preset…", systemImage: "plus") { beginCreateProfile() }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 30, height: 36)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton)
                    .buttonStyle(.plain)
                    .help("Criar um novo preset com as configurações atuais")
                }
                .foregroundStyle(Color.white)
                .background(palette.blue, in: RoundedRectangle(cornerRadius: 6))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .help(hasUnsavedProfileChanges ? "Salvar alterações (será pedida confirmação)" : "Criar um novo preset pelo menu")
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .overlay(alignment: .bottom) { palette.line.frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    paperSettings
                    inspectorDivider
                    layoutSettings
                    inspectorDivider
                    printerSettings
                }
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)
            }
            .scrollIndicators(.hidden)

            printDock
        }
        .background(palette.panel)
    }

    private var paperSettings: some View {
        VStack(alignment: .leading, spacing: 9) {
            inspectorSectionTitle("Papel")
            if isLabelPrinter {
                HStack(spacing: 8) {
                    dimensionField("Largura da etiqueta", value: profile.labelWidthMM)
                    dimensionField("Altura", value: profile.paperHeightMM)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Stepper(value: profile.columns, in: 1...4) {
                        Text("Colunas: \(profile.wrappedValue.columns)").font(.system(size: 11)).foregroundStyle(palette.muted)
                    }
                    .controlSize(.small)
                    Stepper(value: profile.columnGapMM, in: 0...20, step: 0.5) {
                        Text("Espaço: \(formatted(profile.wrappedValue.columnGapMM)) mm").font(.system(size: 11)).foregroundStyle(palette.muted)
                    }
                    .controlSize(.small)
                }
                Text("Rolo: \(Int(profile.wrappedValue.paperWidthMM)) × \(Int(profile.wrappedValue.paperHeightMM)) mm · etiqueta: \(Int(profile.wrappedValue.labelWidthMM)) × \(Int(profile.wrappedValue.paperHeightMM)) mm")
                    .font(.system(size: 11)).foregroundStyle(palette.muted).lineLimit(2)
            } else {
                if let mediaOption = sheetMediaOption, !mediaOption.values.isEmpty {
                    Picker("Formato do papel", selection: sheetMediaBinding(for: mediaOption)) {
                        ForEach(mediaOption.values.indices, id: \.self) { index in
                            let value = mediaOption.values[index]
                            Text(paperFormatOptionTitle(value, in: mediaOption, at: index)).tag(value)
                        }
                    }
                    .pickerStyle(.menu)
                    .font(.system(size: 11))
                    .help("Os formatos disponíveis vêm do driver da impressora.")
                } else {
                    Picker("Formato do papel", selection: commonSheetMediaBinding) {
                        ForEach(PaperMediaFormat.standardSheetFormats, id: \.cupsValue) { format in
                            Text("\(format.title) · \(Int(format.widthMM.rounded())) × \(Int(format.heightMM.rounded())) mm")
                                .tag(format.cupsValue ?? "")
                        }
                        if customSheetFormatForPDF {
                            Text("Tamanho original do PDF · Personalizado")
                                .tag("__pdf_custom")
                        }
                    }
                    .pickerStyle(.menu)
                    .font(.system(size: 11))
                    .help("Formatos padrão enviados ao CUPS. O driver pode limitar os tamanhos aceitos.")
                }
                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                    Text("\(selectedSheetFormat.title) · \(Int(effectivePaperWidthMM.rounded())) × \(Int(effectivePaperHeightMM.rounded())) mm")
                        .lineLimit(2)
                }
                .font(.system(size: 11)).foregroundStyle(palette.muted)
                if sheetMediaOption == nil {
                    Text("O driver não publicou os tamanhos aceitos. Os formatos padrão são enviados ao CUPS; um tamanho personalizado segue o tamanho do PDF.")
                        .font(.system(size: 10)).foregroundStyle(palette.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let zplPaperWidthMM, let zplPaperHeightMM {
                Label("Documento: \(Int(zplPaperWidthMM)) × \(Int(zplPaperHeightMM)) mm", systemImage: "info.circle")
                    .font(.system(size: 10.5)).foregroundStyle(palette.muted).lineLimit(2)
            }
            if zplSourceURL != nil {
                Picker("Fonte dos textos curtos", selection: $zplTextStyle) {
                    ForEach(ZPLRenderingService.TextStyle.allCases, id: \.self) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.menu)
                .font(.system(size: 11))
                .help("A fonte mais leve afeta apenas textos curtos sem quebra automática. Códigos de barras e descrições longas permanecem iguais.")
                Text("A prévia será atualizada com esta fonte.")
                    .font(.system(size: 10)).foregroundStyle(palette.dim)
            }
        }
        .padding(.bottom, 13)
    }

    private func dimensionField(_ title: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundStyle(palette.muted)
            HStack(spacing: 3) {
                TextField(title, value: value, format: .number.precision(.fractionLength(0...1)))
                    .textFieldStyle(.plain).font(.system(size: 13)).monospacedDigit()
                    .frame(minWidth: 32).accessibilityLabel(title)
                Text("mm").font(.system(size: 11)).foregroundStyle(palette.dim)
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.line, lineWidth: 1))
        }
    }

    private func sheetMediaBinding(for option: PrinterOption) -> Binding<String> {
        Binding(
            get: { selectedSheetMediaValue ?? "" },
            set: { value in
                var updated = profile.wrappedValue
                updated.driverOptions[option.name] = value
                profile.wrappedValue = updated
                customSheetFormatForPDF = false
            }
        )
    }

    private var commonSheetMediaBinding: Binding<String> {
        Binding(
            get: { customSheetFormatForPDF ? "__pdf_custom" : (selectedSheetMediaValue ?? "iso_a4_210x297mm") },
            set: { value in
                var updated = profile.wrappedValue
                if value == "__pdf_custom" {
                    updated.driverOptions.removeValue(forKey: "media")
                    customSheetFormatForPDF = true
                } else {
                    updated.driverOptions["media"] = value
                    customSheetFormatForPDF = false
                }
                profile.wrappedValue = updated
            }
        )
    }

    private var layoutSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            inspectorSectionTitle("Layout")
            Picker("Dimensionamento", selection: Binding(get: { profile.wrappedValue.layoutMode ?? .fit }, set: { mode in
                var updated = profile.wrappedValue
                updated.layoutMode = mode
                profile.wrappedValue = updated
            })) {
                ForEach(PrintScaleMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
            }
            .pickerStyle(.menu)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.line, lineWidth: 1))

            sliderControl("Escala", value: profile.scale, range: 50...150, step: 1, unit: "%")
            sliderControl("Deslocamento horizontal", value: profile.layoutOffsetXMM, range: -10...10, step: 0.5, unit: "mm")
            sliderControl("Deslocamento vertical", value: profile.layoutOffsetYMM, range: -10...10, step: 0.5, unit: "mm")

            HStack {
                Text("Rotação").font(.system(size: 12)).foregroundStyle(palette.muted)
                Spacer()
                Text("\(profile.wrappedValue.manualRotation)°").font(.system(size: 11)).foregroundStyle(palette.muted).monospacedDigit()
            }
            HStack(spacing: 2) {
                ForEach([0, 90, 180, 270] as [Int], id: \.self) { degrees in
                    let isSelected = profile.wrappedValue.manualRotation == degrees
                    let weight: Font.Weight = isSelected ? .semibold : .regular
                    Button { profile.manualRotation.wrappedValue = degrees } label: {
                        Text("\(degrees)°").font(.system(size: 11, weight: weight))
                            .frame(maxWidth: .infinity).padding(.vertical, 5)
                            .background(isSelected ? palette.hover : .clear, in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain).foregroundStyle(isSelected ? palette.text : palette.muted)
                }
            }
            .padding(2).background(palette.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.line, lineWidth: 1))

            Toggle(isOn: profile.centerContent) {
                Text("Centralizar conteúdo").font(.system(size: 12)).foregroundStyle(palette.muted)
            }
            .toggleStyle(.switch).controlSize(.small)
        }
        .padding(.vertical, 13)
    }

    private var printerSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            inspectorSectionTitle("Impressora")
            if !isLabelPrinter {
                Text("O driver não publicou controles de densidade ou velocidade.")
                    .font(.system(size: 10)).foregroundStyle(palette.dim).fixedSize(horizontal: false, vertical: true)
            }
            if isLabelPrinter {
                if let density = options.first(where: { $0.name == "OP_PrintDensity" }) {
                    optionSlider(density, value: profile.density, fallback: 1...15)
                }
                if let speed = options.first(where: { $0.name == "OP_PrintSpeed" }) {
                    optionSlider(speed, value: profile.speed, fallback: 1...12)
                }
            }

            DisclosureGroup("Opções avançadas do driver", isExpanded: $isShowingAdvancedDriver) {
                VStack(spacing: 7) {
                    if let gap = options.first(where: { $0.name == "OP_LabelGAP" }) { optionPicker(gap, selected: profile.gap) }
                    ForEach(options.filter { !["OP_PrintDensity", "OP_PrintSpeed", "OP_LabelGAP", "PageSize"].contains($0.name) }) { option in
                        if !option.values.isEmpty { dynamicOptionPicker(option) }
                    }
                    Text("\(options.count) opções descobertas no driver").font(.system(size: 10)).foregroundStyle(palette.muted).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 8)
            }
            .font(.system(size: 12)).foregroundStyle(palette.muted)
            .padding(.top, 3)
        }
        .padding(.vertical, 13)
    }

    private var inspectorDivider: some View {
        palette.line.frame(height: 1).padding(.vertical, 1)
    }

    private func inspectorSectionTitle(_ title: String) -> some View {
        Text(title.uppercased()).font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(palette.muted)
    }

    private func sliderControl(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, unit: String) -> some View {
        basicSliderControl(label, value: value, range: range, step: step, unit: unit)
    }

    private func basicSliderControl(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double = 1, unit: String, valueLabel: String? = nil) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 5) {
                Text(label).font(.system(size: 12)).foregroundStyle(palette.muted).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 3)
                Text(valueLabel ?? "\(formatted(value.wrappedValue)) \(unit)").font(.system(size: 11)).foregroundStyle(palette.muted).monospacedDigit().lineLimit(1)
            }
            Slider(value: value, in: range, step: step).controlSize(.small).tint(palette.accent)
        }
    }

    private func optionSlider(_ option: PrinterOption, value: Binding<Int>, fallback: ClosedRange<Int>) -> some View {
        let values = option.values.compactMap(Int.init).sorted()
        let choices = values.isEmpty ? Array(fallback) : values
        let current = value.wrappedValue
        let currentIndex = choices.firstIndex(of: current) ?? choices.enumerated().min(by: { abs($0.element - current) < abs($1.element - current) })?.offset ?? 0
        let position = Binding<Double>(get: { Double(currentIndex) }, set: { index in
            guard !choices.isEmpty else { return }
            value.wrappedValue = choices[min(choices.count - 1, max(0, Int(index.rounded())))]
        })
        let displayedValue = choices.isEmpty ? current : choices[currentIndex]
        return basicSliderControl(
            friendlyOptionName(option),
            value: position,
            range: 0...Double(max(1, choices.count - 1)),
            unit: "",
            valueLabel: "\(displayedValue) / \(choices.last ?? fallback.upperBound)"
        )
            .help("Opção CUPS \(option.name); as escolhas seguem os valores publicados pelo driver.")
    }

    private func formatted(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    private var printDock: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Cópias").font(.system(size: 12)).foregroundStyle(palette.muted)
                Spacer()
                Stepper(value: $copies, in: 1...999) {
                    Text("\(copies)").font(.system(size: 12)).monospacedDigit().frame(width: 48, alignment: .trailing)
                }
                .controlSize(.small)
                .accessibilityLabel("Número de cópias")
            }
            if documentPageCount > 1 {
                HStack {
                    Text("Páginas").font(.system(size: 12)).foregroundStyle(palette.muted)
                    Spacer()
                    Picker("Páginas", selection: $pageSelectionMode) {
                        Text("Todas").tag("all")
                        Text("Personalizadas").tag("custom")
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                }
                if pageSelectionMode == "custom" {
                    TextField("Ex.: 1-5, 8, 11-13", text: $pageRangeInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                    if isPageSelectionValid {
                        Text("\(selectedPageCount) de \(documentPageCount) páginas selecionadas")
                            .font(.system(size: 10)).foregroundStyle(palette.muted)
                    } else {
                        Text("Informe páginas entre 1 e \(documentPageCount), separadas por vírgula.")
                            .font(.system(size: 10)).foregroundStyle(palette.red)
                    }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(printItemTitle)
                    .font(.system(size: 19, weight: .bold)).tracking(-0.4).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Text("\(copies * selectedPageCount) \(copies * selectedPageCount == 1 ? "página" : "páginas")")
                    .font(.system(size: 11)).foregroundStyle(palette.muted).lineLimit(1)
            }
            VStack(spacing: 6) {
                surfaceButton(fullWidth: true, action: { printDocument(test: true) }) {
                    Label("Imprimir teste", systemImage: "testtube.2")
                }
                .disabled(pdfURL == nil || !printers.contains(where: { $0.id == selectedPrinter }) || !isPageSelectionValid)
                surfaceButton(primary: true, fullWidth: true, action: { printDocument(test: false) }) {
                    Label("Imprimir \(printItemTitle)", systemImage: "printer")
                }
                .disabled(pdfURL == nil || !printers.contains(where: { $0.id == selectedPrinter }) || !isPageSelectionValid)
            }
            HStack(spacing: 5) {
                Image(systemName: hasUnsavedProfileChanges ? "circle.fill" : "checkmark")
                    .font(.system(size: hasUnsavedProfileChanges ? 6 : 9, weight: .semibold))
                Text(hasUnsavedProfileChanges ? "Alterações não salvas · salve para manter" : "Perfis salvos")
                    .font(.system(size: 10))
            }
            .foregroundStyle(hasUnsavedProfileChanges ? palette.accent : palette.dim).frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 11)
        .background(palette.panel)
        .overlay(alignment: .top) { palette.line.frame(height: 1) }
    }

    private var newProfileSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Salvar como novo preset").font(.system(size: 17, weight: .semibold))
            Text("O novo preset será criado com as configurações atuais.")
                .font(.system(size: 12)).foregroundStyle(palette.muted)
            TextField("Nome do preset", text: $newProfileNameDraft)
                .textFieldStyle(.roundedBorder)
                .onSubmit(createNamedProfile)
            if let newProfileNameError {
                Text(newProfileNameError).font(.system(size: 11)).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                surfaceButton(action: { isShowingNewProfileSheet = false }) { Text("Cancelar") }
                surfaceButton(primary: true, action: createNamedProfile) { Text("Criar preset") }
                    .disabled(newProfileNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22).frame(width: 380)
        .background(palette.panel)
        .preferredColorScheme(isDarkTheme ? .dark : .light)
    }

    private var preferencesSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("Preferências").font(.system(size: 18, weight: .semibold)); Spacer(); iconButton("xmark", help: "Fechar") { isShowingPreferences = false } }
            Toggle("Exibir grade no canvas", isOn: $isShowingGrid).toggleStyle(.switch)
            Toggle("Modo escuro", isOn: Binding(get: { isDarkTheme }, set: { theme = $0 ? "dark" : "light" })).toggleStyle(.switch)
            Text("A aparência e a grade são aplicadas imediatamente.").font(.system(size: 11)).foregroundStyle(palette.muted)
            HStack { Spacer(); surfaceButton(action: { isShowingPreferences = false }) { Text("Concluir") } }
        }
        .padding(22).frame(width: 360)
        .background(palette.panel)
        .preferredColorScheme(isDarkTheme ? .dark : .light)
    }

    private func createProfile() {
        let newProfile = PrintProfile(name: "Novo perfil \(profiles.count + 1)")
        profiles.append(newProfile)
        selectedProfileID = newProfile.id
    }

    private func beginCreateProfile() {
        newProfileNameDraft = "\(profile.wrappedValue.name) (cópia)"
        newProfileNameError = nil
        isShowingNewProfileSheet = true
    }

    private func createNamedProfile() {
        let name = newProfileNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        guard !(profiles + savedProfiles).contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            newProfileNameError = "Já existe um preset com esse nome."
            return
        }

        var created = profile.wrappedValue
        created.id = UUID()
        created.name = name
        var persistedProfiles = savedProfiles
        persistedProfiles.append(created)
        do {
            try ProfileStore.standard.save(persistedProfiles)
            savedProfiles = persistedProfiles
            profiles.append(created)
            selectedProfileID = created.id
            isShowingNewProfileSheet = false
            newProfileNameError = nil
            status = "Preset \(name) criado e salvo"; statusIsError = false
        } catch {
            newProfileNameError = "Não foi possível salvar o preset: \(error.localizedDescription)"
        }
    }

    private func saveProfiles() {
        do {
            try ProfileStore.standard.save(profiles)
            savedProfiles = profiles
            status = "Perfis salvos"; statusIsError = false
        } catch {
            status = "Falha ao salvar perfis: \(error.localizedDescription)"; statusIsError = true
        }
    }

    private func discardProfileChanges() {
        let previousSelection = selectedProfileID
        profiles = savedProfiles
        if let previousSelection, profiles.contains(where: { $0.id == previousSelection }) {
            selectedProfileID = previousSelection
        } else {
            selectedProfileID = profiles.first?.id
        }
        editingProfileID = nil
        isProfileNameFocused = false
        status = "Alterações descartadas"; statusIsError = false
    }

    private func restoreProfileDefaults() {
        let current = profile.wrappedValue
        profile.wrappedValue = PrintProfile(id: current.id, name: current.name)
        status = "Padrões originais restaurados. Salve para manter as alterações."; statusIsError = false
    }

    private func surfaceButton<Label: View>(primary: Bool = false, fullWidth: Bool = false, action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        Button(action: action) { label().font(.system(size: 12, weight: .medium)).frame(maxWidth: fullWidth ? .infinity : nil).padding(.horizontal, 10).padding(.vertical, primary ? 9 : 7) }
            .buttonStyle(.plain)
            .foregroundStyle(primary ? Color.white : palette.text)
            .background(primary ? palette.blue : palette.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(primary ? .clear : palette.line, lineWidth: 1))
            .opacity(primary ? 1 : 1)
    }

    @ViewBuilder private func optionPicker(_ option: PrinterOption, selected value: Binding<Int>) -> some View {
        Picker(friendlyOptionName(option), selection: value) {
            ForEach(option.values, id: \.self) { Text(friendlyOptionValue($0, for: option)).tag(Int($0) ?? 0) }
        }
        .help("Nome CUPS: \(option.name). Os valores são enviados ao driver sem alteração.")
    }

    private func dynamicOptionPicker(_ option: PrinterOption) -> some View {
        let selection = Binding<String>(get: { profile.wrappedValue.driverOptions[option.name] ?? option.defaultValue ?? option.values.first ?? "" }, set: { profile.wrappedValue.driverOptions[option.name] = $0 })
        return AnyView(Picker(friendlyOptionName(option), selection: selection) {
            ForEach(option.values, id: \.self) { Text(friendlyOptionValue($0, for: option)).tag($0) }
        }.help("Nome CUPS: \(option.name). Os valores são enviados ao driver sem alteração."))
    }

    private func friendlyOptionName(_ option: PrinterOption) -> String {
        if let label = option.displayName, !label.isEmpty, label != option.name {
            return translatedDriverLabel(label)
        }
        return friendlyOptionName(option.name)
    }

    private func friendlyOptionName(_ name: String) -> String {
        let known: [String: String] = [
            "OP_PrintDensity": "Densidade de impressão",
            "OP_PrintSpeed": "Velocidade de impressão",
            "OP_LabelGAP": "Espaçamento entre etiquetas (driver)",
            "ColorModel": "Modo de cor",
            "Resolution": "Resolução",
            "OP_PaperSel": "Seleção de papel (driver)",
            "OP_AfterDo": "Ação após impressão (driver)",
            "OP_CutPage": "Corte de papel (driver)",
            "OP_OFFSet": "Compensação do driver",
            "OP_Rotate": "Rotação do driver",
            "OP_Mirror": "Espelhar impressão (driver)",
            "OP_ReversePhase": "Inversão de fase (driver)",
            "OP_HorizontalOffset": "Deslocamento horizontal (driver)",
            "OP_VerticalOffset": "Deslocamento vertical (driver)",
            "PageSize": "Tamanho do papel"
        ]
        if let label = known[name] { return label }
        let withoutPrefix = name.hasPrefix("OP_") ? String(name.dropFirst(3)) : name
        let separated = withoutPrefix.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
        return separated.prefix(1).uppercased() + separated.dropFirst()
    }

    private func translatedDriverLabel(_ label: String) -> String {
        let key = label.lowercased().filter { $0.isLetter || $0.isNumber }
        let translations: [String: String] = [
            "pagesetup": "Configuração da página", "papersize": "Tamanho do papel",
            "mediatype": "Tipo de papel", "printquality": "Qualidade de impressão",
            "quality": "Qualidade de impressão", "resolution": "Resolução",
            "colorsettings": "Configurações de cor", "colormode": "Modo de cor",
            "inputslot": "Origem do papel", "papersource": "Origem do papel",
            "ink": "Tinta", "inktype": "Tipo de tinta", "duplex": "Impressão frente e verso",
            "copies": "Cópias", "orientation": "Orientação"
        ]
        return translations[key] ?? label
    }

    private func paperFormatOptionTitle(_ value: String, in option: PrinterOption, at index: Int) -> String {
        if let format = PaperMediaFormat.resolve(value) {
            let base = "\(format.title) · \(Int(format.widthMM.rounded())) × \(Int(format.heightMM.rounded())) mm"
            let previousEquivalent = option.values[..<index].contains { previous in
                guard let prior = PaperMediaFormat.resolve(previous) else { return false }
                return abs(prior.widthMM - format.widthMM) < 0.5 && abs(prior.heightMM - format.heightMM) < 0.5 && prior.title == format.title
            }
            let occurrence = option.values[..<index].filter { previous in
                guard let prior = PaperMediaFormat.resolve(previous) else { return false }
                return abs(prior.widthMM - format.widthMM) < 0.5 && abs(prior.heightMM - format.heightMM) < 0.5 && prior.title == format.title
            }.count
            return previousEquivalent ? "\(base) · alternativa \(occurrence + 1)" : base
        }
        let normalized = value.lowercased().filter { $0.isLetter || $0.isNumber }
        if normalized == "customwidthxheight" { return "Tamanho personalizado (definido pelo perfil)" }
        return friendlyOptionValue(value, for: option)
    }

    private func friendlyOptionValue(_ value: String, for option: PrinterOption) -> String {
        let name = option.name
        let normalizedName = "\(name) \(option.displayName ?? "")".lowercased().filter { $0.isLetter || $0.isNumber }
        if normalizedName.contains("mediatype") {
            let known: [String: String] = [
                "stationery": "Papel comum",
                "photographicglossy": "Papel fotográfico brilhante",
                "stationeryinkjet": "Papel comum para jato de tinta",
                "combrotherbp71": "Papel fotográfico Brother BP71",
                "any": "Automático (qualquer tipo)"
            ]
            let normalizedValue = value.lowercased().filter { $0.isLetter || $0.isNumber }
            if let label = known[normalizedValue] { return label }
        }
        if name == "ColorModel", value.caseInsensitiveCompare("Gray") == .orderedSame { return "Tons de cinza" }
        if name == "Resolution", value.lowercased().hasSuffix("dpi") {
            return String(value.dropLast(3)) + " dpi"
        }
        return value
    }

    private func discoverPrinters() {
        let service = cups
        Task.detached(priority: .userInitiated) { [service] in
            do {
                let result = try service.printers()
                await MainActor.run {
                    printers = result
                    if let preferred = result.first(where: { $0.id == selectedPrinter }) ?? result.first(where: \.isDefault) ?? result.first { selectedPrinter = preferred.id; refreshOptions() }
                    status = result.isEmpty ? "Nenhuma impressora CUPS encontrada" : "\(result.count) impressora(s) disponível(is)"
                    statusIsError = result.isEmpty
                }
            } catch { await MainActor.run { status = "Falha ao consultar CUPS: \(error.localizedDescription)"; statusIsError = true } }
        }
    }

    private func refreshOptions() {
        let service = cups, printerID = selectedPrinter
        options = []
        optionsForPrinterID = nil
        Task.detached(priority: .userInitiated) { [service] in
            let result = try? service.options(for: printerID)
            await MainActor.run {
                guard selectedPrinter == printerID else { return }
                options = result ?? []
                optionsForPrinterID = printerID
                selectSheetMediaForPDF()
                updatePreview()
            }
        }
    }

    private func importDocument() {
        let panel = NSOpenPanel()
        let zplType = UTType(filenameExtension: "zpl") ?? .plainText
        panel.allowedContentTypes = [.pdf, zplType, .plainText, .folder]
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        if panel.runModal() == .OK, let url = panel.url { importDocumentOrFolder(url) }
    }

    private func importDocumentOrFolder(_ url: URL) {
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        guard isDirectory else { loadDocument(url); return }
        do {
            let files = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])
            let documents = files.filter { candidate in
                switch candidate.pathExtension.lowercased() {
                case "pdf", "zpl": return true
                case "txt": return (try? ZPLRenderingService.containsZPL(Data(contentsOf: candidate))) ?? false
                default: return false
                }
            }.sorted {
                let firstDate = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let secondDate = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return firstDate > secondDate
            }
            guard !documents.isEmpty else { status = "Nenhum PDF ou ZPL encontrado nessa pasta"; statusIsError = true; return }
            if documents.count == 1 { loadDocument(documents[0]); return }
            candidatePDFs = documents
            isShowingPDFChooser = true
            status = "\(documents.count) arquivos encontrados na pasta"; statusIsError = false
        } catch {
            status = "Não foi possível ler a pasta: \(error.localizedDescription)"; statusIsError = true
        }
    }

    private func loadDocument(_ url: URL, overprintChoice: Bool? = nil) {
        let loadToken = UUID()
        documentLoadToken = loadToken
        previewToken = UUID()
        removeTemporaryZPLPDF()
        if let previewURL { try? FileManager.default.removeItem(at: previewURL) }
        previewURL = nil
        pdfURL = nil
        documentDisplayName = url.lastPathComponent
        originalDocumentPath = url.path
        zplPaperWidthMM = nil
        zplPaperHeightMM = nil
        zplPaperSizeSource = ""
        zplSourceURL = nil
        pdfPageDimensionsMM = nil
        customSheetFormatForPDF = false
        zplOverprintChoice = overprintChoice
        pendingOverprintURL = nil
        textOverprintWarning = nil
        zplColumnsOnSheet = 1
        pageSelectionMode = "all"
        pageRangeInput = ""
        currentPage = 0

        let ext = url.pathExtension.lowercased()
        if ext == "pdf" { loadPDF(url, loadToken: loadToken); return }
        if ext == "zpl" || ext == "txt" {
            guard let data = try? Data(contentsOf: url), ZPLRenderingService.containsZPL(data) else {
                status = "O arquivo de texto selecionado não contém um código ZPL válido."; statusIsError = true; return
            }
            let overprintSummary = ZPLRenderingService.textOverprintSummary(in: data)
            if overprintSummary.duplicateCount > 0, overprintChoice == nil {
                zplSourceURL = url
                pendingOverprintURL = url
                textOverprintWarning = overprintSummary
                status = "Sobreposição de texto detectada; aguardando sua escolha."; statusIsError = false
                return
            }
            let withoutOverprints = overprintChoice == true ? ZPLRenderingService.removingTextOverprints(from: data) : data
            let renderData = ZPLRenderingService.applyingTextStyle(zplTextStyle, to: withoutOverprints)
            let settings = profile.wrappedValue
            let density = zplDensity(for: settings)
            let dimensions = ZPLRenderingService.labelDimensions(in: data, fallbackWidthMM: settings.paperWidthMM, fallbackHeightMM: settings.paperHeightMM, dpmm: density)
            let declared = ZPLRenderingService.declaredDimensions(in: data)
            let repeatsToColumns = ZPLRenderingService.shouldRepeatSingleLabel(in: data, labelWidthMM: settings.labelWidthMM, columns: settings.columns, columnGapMM: settings.columnGapMM, dpmm: density)
            zplPaperWidthMM = repeatsToColumns ? settings.paperWidthMM : dimensions.width
            zplPaperHeightMM = dimensions.height
            zplColumnsOnSheet = ZPLRenderingService.columnsOnSheet(in: data, labelWidthMM: settings.labelWidthMM, columns: settings.columns, columnGapMM: settings.columnGapMM, dpmm: density)
            zplSourceURL = url
            if declared.width && declared.height {
                zplPaperSizeSource = "Dimensões declaradas no ZPL"
            } else if declared.width || declared.height {
                zplPaperSizeSource = "ZPL e perfil selecionado"
            } else if abs(dimensions.width - settings.paperWidthMM) > 0.5 || abs(dimensions.height - settings.paperHeightMM) > 0.5 {
                zplPaperSizeSource = "Estimativa pelo conteúdo do ZPL"
            } else {
                zplPaperSizeSource = "Tamanho do perfil selecionado"
            }
            convertZPL(url, sourceData: renderData, settings: settings, density: density, loadToken: loadToken)
            return
        }
        status = "Formato não suportado. Selecione um PDF ou arquivo ZPL."; statusIsError = true
    }

    private func loadPDF(_ url: URL, loadToken: UUID) {
        guard PDFDocument(url: url) != nil else { status = "Não foi possível abrir este PDF"; statusIsError = true; return }
        guard documentLoadToken == loadToken else { return }
        pdfURL = url
        pdfPageDimensionsMM = PDFLayoutService.pageSizeMM(at: url)
        selectSheetMediaForPDF()
        currentPage = 0; status = "PDF carregado"; statusIsError = false; updatePreview()
    }

    private func selectSheetMediaForPDF() {
        guard !isLabelPrinter, let pdfPageDimensionsMM else {
            customSheetFormatForPDF = false
            return
        }
        guard let option = sheetMediaOption else {
            if let value = PaperMediaFormat.matchingStandardValue(widthMM: pdfPageDimensionsMM.width, heightMM: pdfPageDimensionsMM.height) {
                customSheetFormatForPDF = false
                if profile.wrappedValue.driverOptions["media"] != value {
                    var updated = profile.wrappedValue
                    updated.driverOptions["media"] = value
                    profile.wrappedValue = updated
                }
            } else {
                customSheetFormatForPDF = true
                var updated = profile.wrappedValue
                updated.driverOptions.removeValue(forKey: "media")
                profile.wrappedValue = updated
            }
            return
        }
        guard let value = PaperMediaFormat.matchingValue(in: option, widthMM: pdfPageDimensionsMM.width, heightMM: pdfPageDimensionsMM.height) else {
            customSheetFormatForPDF = false
            return
        }
        customSheetFormatForPDF = false
        guard profile.wrappedValue.driverOptions[option.name] != value else { return }
        var updated = profile.wrappedValue
        updated.driverOptions[option.name] = value
        profile.wrappedValue = updated
    }

    private func resolveTextOverprint(remove: Bool) {
        guard let url = pendingOverprintURL else { return }
        pendingOverprintURL = nil
        textOverprintWarning = nil
        loadDocument(url, overprintChoice: remove)
    }

    private func convertZPL(_ url: URL, sourceData: Data, settings: PrintProfile, density: Int, loadToken: UUID) {
        status = "Convertendo ZPL localmente…"; statusIsError = false
        Task.detached(priority: .userInitiated) {
            do {
                let rendered = try await ZPLRenderingService().render(
                    sourceURL: url,
                    sourceData: sourceData,
                    fallbackWidthMM: settings.paperWidthMM,
                    fallbackHeightMM: settings.paperHeightMM,
                    dpmm: density,
                    labelWidthMM: settings.labelWidthMM,
                    columns: settings.columns,
                    columnGapMM: settings.columnGapMM
                )
                let output = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-zpl-\(UUID().uuidString).pdf")
                try rendered.pdfData.write(to: output, options: .atomic)
                await MainActor.run {
                    guard documentLoadToken == loadToken else { try? FileManager.default.removeItem(at: output); return }
                    pdfURL = output
                    documentDisplayName = url.lastPathComponent
                    originalDocumentPath = url.path
                    zplPaperWidthMM = rendered.paperWidthMM; zplPaperHeightMM = rendered.paperHeightMM
                    zplColumnsOnSheet = rendered.columnsOnSheet
                    currentPage = 0
                    status = "ZPL convertido localmente · \(Int(rendered.paperWidthMM)) × \(Int(rendered.paperHeightMM)) mm"; statusIsError = false
                    updatePreview()
                }
            } catch {
                await MainActor.run {
                    guard documentLoadToken == loadToken else { return }
                    status = "Falha ao converter ZPL: \(error.localizedDescription)"; statusIsError = true
                }
            }
        }
    }

    private func zplDensity(for settings: PrintProfile) -> Int {
        let configured = settings.driverOptions["Resolution"] ?? options.first(where: { $0.name == "Resolution" })?.defaultValue ?? ""
        return zplDensity(from: configured)
    }

    private func zplDensity(from configured: String) -> Int {
        let digits = configured.prefix(while: { $0.isNumber })
        guard let dpi = Int(digits), dpi > 0 else { return 8 }
        if dpi >= 500 { return 24 }
        if dpi >= 250 { return 12 }
        return 8
    }

    private func removeTemporaryZPLPDF() {
        guard let url = pdfURL, url.lastPathComponent.hasPrefix("dn-smart-print-zpl-") else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func updatePreview() {
        guard let source = pdfURL else { previewURL = nil; return }
        let settings = profile.wrappedValue
        let paperWidth = effectivePaperWidthMM
        let paperHeight = effectivePaperHeightMM
        let token = UUID(); previewToken = token
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-preview-\(token.uuidString).pdf")
        Task.detached(priority: .utility) {
            do {
                try PDFLayoutService().render(sourceURL: source, outputURL: output, paperWidthMM: paperWidth, paperHeightMM: paperHeight, scalePercent: settings.scale, rotation: settings.manualRotation, offsetXMM: settings.layoutOffsetXMM, offsetYMM: settings.layoutOffsetYMM, centered: settings.centerContent, layoutMode: settings.layoutMode ?? .fit)
                await MainActor.run {
                    guard previewToken == token else { try? FileManager.default.removeItem(at: output); return }
                    let oldURL = previewURL; previewURL = output
                    if let oldURL { try? FileManager.default.removeItem(at: oldURL) }
                }
            } catch {
                await MainActor.run {
                    guard previewToken == token else { return }
                    status = "Falha ao gerar prévia: \(error.localizedDescription)"; statusIsError = true
                }
            }
        }
    }

    private func parsePageRange(_ input: String, pageCount: Int) -> [Int]? {
        let parts = input.split(separator: ",", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var pages = Set<Int>()
        for part in parts {
            let token = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { return nil }
            let bounds = token.split(separator: "-", omittingEmptySubsequences: false)
            let start: Int
            let end: Int
            if bounds.count == 1, let page = Int(String(bounds[0]).trimmingCharacters(in: .whitespacesAndNewlines)) {
                start = page
                end = page
            } else if bounds.count == 2,
                      let lower = Int(String(bounds[0]).trimmingCharacters(in: .whitespacesAndNewlines)),
                      let upper = Int(String(bounds[1]).trimmingCharacters(in: .whitespacesAndNewlines)) {
                start = lower
                end = upper
            } else {
                return nil
            }
            guard start >= 1, end >= start, end <= pageCount else { return nil }
            pages.formUnion(start...end)
        }
        return pages.isEmpty ? nil : pages.sorted().map { $0 - 1 }
    }

    private func beginProfileRename(_ item: PrintProfile) {
        selectedProfileID = item.id
        editingProfileID = item.id
        profileNameDraft = item.name
        DispatchQueue.main.async { isProfileNameFocused = true }
    }

    private func commitProfileRename() {
        guard let id = editingProfileID, let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        let name = profileNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { profiles[index].name = name }
        editingProfileID = nil
        isProfileNameFocused = false
    }

    private func cancelProfileRename() {
        editingProfileID = nil
        isProfileNameFocused = false
    }

    private func deleteProfile(_ item: PrintProfile) {
        guard profiles.count > 1, let index = profiles.firstIndex(where: { $0.id == item.id }) else { return }
        profiles.remove(at: index)
        if selectedProfileID == item.id { selectedProfileID = profiles[min(index, profiles.count - 1)].id }
    }

    private func reprint(_ job: PrintJob) {
        guard let path = job.sourcePath else { status = "Arquivo original indisponível para reimpressão"; statusIsError = true; return }
        let source = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else { status = "PDF original não está mais neste local"; statusIsError = true; return }
        submit(sourceURL: source, printerID: job.printerID, copies: job.copies, profileName: job.profileName, options: job.options, layout: job)
    }

    private func printDocument(test: Bool) {
        guard let sourceURL = pdfURL, let document = PDFDocument(url: sourceURL) else { return }
        let displayName = documentDisplayName.isEmpty ? sourceURL.lastPathComponent : documentDisplayName
        let sourcePath = originalDocumentPath ?? sourceURL.path
        let printedZPLTextStyle = zplSourceURL == nil ? nil : zplTextStyle.rawValue
        let selected = profile.wrappedValue, printerID = selectedPrinter, count = test ? 1 : copies
        guard isPageSelectionValid, !selectedPageIndices.isEmpty else {
            status = "Revise a seleção de páginas antes de imprimir."; statusIsError = true; return
        }
        let pagesForJob = test ? Array(selectedPageIndices.prefix(1)) : selectedPageIndices
        let service = cups
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-\(UUID().uuidString).pdf")
        let sourceSnapshotURL = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-source-\(UUID().uuidString).pdf")
        do { try FileManager.default.copyItem(at: sourceURL, to: sourceSnapshotURL) }
        catch { status = "Não foi possível preparar uma cópia estável do documento: \(error.localizedDescription)"; statusIsError = true; return }
        let paperWidth = effectivePaperWidthMM
        let paperHeight = effectivePaperHeightMM
        let availableOptionNames = Set(optionsForPrinterID == printerID ? options.map(\.name) : [])
        var values: [(String, String)] = [("fit-to-page", "")]
        if isLabelPrinter || customSheetFormatForPDF {
            values.append(("media", "Custom.\(Int(paperWidth.rounded()))x\(Int(paperHeight.rounded()))mm"))
        } else if let mediaOption = sheetMediaOption, let mediaValue = selectedSheetMediaValue {
            values.append((mediaOption.name, mediaValue))
        } else if let mediaValue = selectedSheetMediaValue {
            values.append(("media", mediaValue))
        }
        let supportedProfileOptions: [(String, String)] = [
            ("OP_PrintSpeed", "\(selected.speed)"),
            ("OP_PrintDensity", "\(selected.density)"),
            ("OP_LabelGAP", "\(selected.gap)"),
            ("OP_HorizontalOffset", "\(selected.horizontalOffset)"),
            ("OP_VerticalOffset", "\(selected.verticalOffset)")
        ]
        values += supportedProfileOptions.filter { availableOptionNames.contains($0.0) }
        let selectedMediaOptionName = sheetMediaOption?.name
        values += selected.driverOptions
            .filter { availableOptionNames.contains($0.key) && $0.key != selectedMediaOptionName && $0.key != "media" }
            .map { ($0.key, $0.value) }
        let pageCount = pagesForJob.count
        status = "Preparando documento…"; statusIsError = false
        Task.detached(priority: .userInitiated) {
            do {
                try PDFLayoutService().render(sourceURL: sourceSnapshotURL, outputURL: outputURL, paperWidthMM: paperWidth, paperHeightMM: paperHeight, scalePercent: selected.scale, rotation: selected.manualRotation, offsetXMM: selected.layoutOffsetXMM, offsetYMM: selected.layoutOffsetYMM, centered: selected.centerContent, layoutMode: selected.layoutMode ?? .fit, pageIndices: pagesForJob)
                let response = try service.printPDF(outputURL, printer: printerID, options: values, copies: count)
                let job = PrintJob(documentName: displayName, printerID: printerID, profileName: selected.name, copies: count, pageCount: pageCount, options: Dictionary(uniqueKeysWithValues: values), cupsResponse: response, pageIndices: pagesForJob, sourcePath: sourcePath, paperWidthMM: paperWidth, paperHeightMM: paperHeight, scalePercent: selected.scale, rotation: selected.manualRotation, offsetXMM: selected.layoutOffsetXMM, offsetYMM: selected.layoutOffsetYMM, centered: selected.centerContent, layoutMode: selected.layoutMode ?? .fit, zplTextStyle: printedZPLTextStyle)
                await MainActor.run {
                    history.insert(job, at: 0); try? PrintHistoryStore.standard.save(history)
                    status = test ? "Impressão de teste enviada · \(response)" : "Trabalho enviado · \(response)"; statusIsError = false
                }
                try? FileManager.default.removeItem(at: outputURL)
                try? FileManager.default.removeItem(at: sourceSnapshotURL)
            } catch {
                try? FileManager.default.removeItem(at: outputURL)
                try? FileManager.default.removeItem(at: sourceSnapshotURL)
                await MainActor.run { status = "Falha na impressão: \(error.localizedDescription)"; statusIsError = true }
            }
        }
    }

    private func submit(sourceURL: URL, printerID: String, copies: Int, profileName: String, options: [String: String], layout: PrintJob) {
        let service = cups
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-reprint-\(UUID().uuidString).pdf")
        let cupOptions = options.map { ($0.key, $0.value) }
        let isZPL = ["zpl", "txt"].contains(sourceURL.pathExtension.lowercased())
        let dpmm = zplDensity(from: options["Resolution"] ?? "")
        status = "Preparando reimpressão…"; statusIsError = false
        Task.detached(priority: .userInitiated) {
            var convertedURL: URL?
            do {
                let layoutSourceURL: URL
                if isZPL {
                    let sourceData = try Data(contentsOf: sourceURL)
                    let textStyle = ZPLRenderingService.TextStyle(rawValue: layout.zplTextStyle ?? "") ?? .original
                    let renderData = ZPLRenderingService.applyingTextStyle(textStyle, to: sourceData)
                    let rendered = try await ZPLRenderingService().render(sourceURL: sourceURL, sourceData: renderData, fallbackWidthMM: layout.paperWidthMM, fallbackHeightMM: layout.paperHeightMM, dpmm: dpmm)
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-reprint-zpl-\(UUID().uuidString).pdf")
                    try rendered.pdfData.write(to: url, options: .atomic)
                    convertedURL = url
                    layoutSourceURL = url
                } else {
                    layoutSourceURL = sourceURL
                }
                try PDFLayoutService().render(sourceURL: layoutSourceURL, outputURL: outputURL, paperWidthMM: layout.paperWidthMM, paperHeightMM: layout.paperHeightMM, scalePercent: layout.scalePercent, rotation: layout.rotation, offsetXMM: layout.offsetXMM, offsetYMM: layout.offsetYMM, centered: layout.centered, layoutMode: layout.layoutMode ?? .fit, pageIndices: layout.pageIndices)
                let response = try service.printPDF(outputURL, printer: printerID, options: cupOptions, copies: copies)
                let repeated = PrintJob(documentName: sourceURL.lastPathComponent, printerID: printerID, profileName: profileName, copies: copies, pageCount: layout.pageCount, options: options, cupsResponse: response, pageIndices: layout.pageIndices, sourcePath: sourceURL.path, paperWidthMM: layout.paperWidthMM, paperHeightMM: layout.paperHeightMM, scalePercent: layout.scalePercent, rotation: layout.rotation, offsetXMM: layout.offsetXMM, offsetYMM: layout.offsetYMM, centered: layout.centered, layoutMode: layout.layoutMode ?? .fit, zplTextStyle: layout.zplTextStyle)
                await MainActor.run { history.insert(repeated, at: 0); try? PrintHistoryStore.standard.save(history); status = "Reimpressão enviada · \(response)"; statusIsError = false }
                try? FileManager.default.removeItem(at: outputURL)
                if let convertedURL { try? FileManager.default.removeItem(at: convertedURL) }
            } catch {
                try? FileManager.default.removeItem(at: outputURL)
                if let convertedURL { try? FileManager.default.removeItem(at: convertedURL) }
                await MainActor.run { status = "Falha na reimpressão: \(error.localizedDescription)"; statusIsError = true }
            }
        }
    }

}

private struct PDFKitView: View {
    let document: PDFDocument
    let pageIndex: Int

    var body: some View {
        Group {
            if let pageImage {
                Image(nsImage: pageImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }
        }
    }

    private var pageImage: NSImage? {
        guard let page = document.page(at: pageIndex) else { return nil }
        let bounds = page.bounds(for: .mediaBox)
        let ratio = max(0.01, bounds.width / max(1, bounds.height))
        let size = ratio >= 1 ? NSSize(width: 3000, height: 3000 / ratio) : NSSize(width: 3000 * ratio, height: 3000)
        return page.thumbnail(of: size, for: .mediaBox)
    }
}

private struct PrintPalette {
    let isDark: Bool
    private func color(_ dark: UInt32, _ light: UInt32) -> Color { Color(hex: isDark ? dark : light) }
    var window: Color { color(0x1E1E21, 0xF5F5F7) }
    var sidebar: Color { color(0x252528, 0xECECF0) }
    var panel: Color { color(0x252528, 0xF6F6F8) }
    var surface: Color { color(0x303034, 0xFFFFFF) }
    var hover: Color { color(0x37373C, 0xE1E1E7) }
    var canvas: Color { color(0x19191C, 0xE4E5E9) }
    var grid: Color { color(0x242428, 0xD6D7DD) }
    var line: Color { color(0x3A3A40, 0xD1D2D9) }
    var text: Color { color(0xF0F0F2, 0x202127) }
    var muted: Color { color(0xA0A0AB, 0x5E606C) }
    var dim: Color { color(0x777783, 0x777985) }
    var accent: Color { color(0x3B90FB, 0x1675E8) }
    var blue: Color { color(0x0879EF, 0x0875E6) }
    var select: Color { color(0x254366, 0xD4E5FF) }
    var selected: Color { color(0xBCD9FF, 0x1354A3) }
    var green: Color { color(0x5BC68B, 0x19844D) }
    var red: Color { color(0xFF5B5F, 0xD8353B) }
    var shadow: Color { color(0x000000, 0x303040).opacity(isDark ? 0.32 : 0.14) }
}

private extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}
